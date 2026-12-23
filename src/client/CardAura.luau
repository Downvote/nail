--!strict
-- A material card's rarity, felt (the mockups' M2; Shared.Logic.RarityAura
-- has the numbers): a soft glow of the rarity's colour behind the slab, a
-- rim just inside the card's edge, a wash rising from its foot, a glow
-- round the whole card (UiGlowRing: hollow, so the see-through card isn't
-- tinted), and for the rarest a breath and a rim whose hue sways. Cards
-- are reused as a grid scrolls: CardAura.set restyles one for another
-- material.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local RarityAura = require(Shared.Logic.RarityAura)
local TextureIds = require(Shared.TextureIds)

local Forge = require(script.Parent.Forge)
local UI = require(script.Parent.UI)

local CardAura = {}

export type Parts = {
	outer: ImageLabel,
	slabGlow: Frame,
	slabGradient: UIGradient,
	wash: Frame,
	washGradient: UIGradient,
	rim: UIStroke,
	rimGradient: UIGradient,
	aura: RarityAura.Aura?,
	colors: { Color3 },
	phase: number,
}

-- the glow round the card reaches this far past it (reference px); the
-- ring image's glow is 64 of its own px
local REACH = 25
local RING_NATIVE = 64
-- the rim's hue is recoloured this often (s)
local DRIFT_STEP = 1 / 15

local count = 0

-- The aura's pieces on a card: `holder` holds the card's shadow and
-- `body` (corners of `radius`); `slabAt` places the slab's glow in the
-- body (Position, Size).
function CardAura.make(holder: Frame, body: Frame, slabAt: { [string]: any }, radius: number): Parts
	count += 1
	local around = Forge.inside(holder, -REACH, radius + REACH)
	around.Name = "AuraAround"
	around.ZIndex = 0
	local outer = UI.new("ImageLabel", {
		Name = "Glow",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Image = TextureIds.UiGlowRing or "",
		ImageTransparency = 1,
		ScaleType = Enum.ScaleType.Slice,
		-- selene: allow(undefined_variable) -- Roblox's Rect, missing from selene's std
		SliceCenter = Rect.new(127, 127, 129, 129),
		ZIndex = 0,
		Visible = false,
		Parent = around,
	}) :: ImageLabel
	Forge.slice(outer, REACH, RING_NATIVE)

	local slabGlow = UI.new("Frame", {
		Name = "AuraSlab",
		Position = slabAt.Position,
		Size = slabAt.Size,
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 2,
		Parent = body,
	}) :: Frame
	local slabGradient = UI.new("UIGradient", {
		Type = Enum.GradientType.Elliptical,
		Parent = slabGlow,
	}) :: UIGradient

	local wash = UI.new("Frame", {
		Name = "AuraWash",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 2,
		Parent = body,
	}) :: Frame
	Forge.corner(wash, radius)
	local washGradient = UI.new("UIGradient", { Rotation = 90, Parent = wash }) :: UIGradient

	-- the rim: a stroke round a frame its own width in from the card's edge,
	-- so it sits just inside it
	local inner = Forge.inside(body, 2.2, radius - 2.2)
	inner.Name = "AuraRim"
	inner.ZIndex = 5
	local rim = Forge.stroke(inner, Color3.new(1, 1, 1), 1.6, 1)
	rim.Name = "AuraStroke"
	local rimGradient = UI.new("UIGradient", { Rotation = 45, Parent = rim }) :: UIGradient

	return {
		outer = outer,
		slabGlow = slabGlow,
		slabGradient = slabGradient,
		wash = wash,
		washGradient = washGradient,
		rim = rim,
		rimGradient = rimGradient,
		aura = nil,
		colors = {},
		-- each card breathes a little after the one before
		phase = count * 0.7,
	}
end

local function sequence(colors: { Color3 }): ColorSequence
	if #colors == 1 then
		return ColorSequence.new(colors[1])
	end
	local keys = {}
	for i, c in colors do
		keys[i] = ColorSequenceKeypoint.new((i - 1) / (#colors - 1), c)
	end
	return ColorSequence.new(keys)
end

-- Shows `rarityId`'s aura on the card (none for nil).
function CardAura.set(parts: Parts, rarityId: string?)
	-- a loop's rarity (Config.LOOP_*) wears its base's aura
	local look = if rarityId then Config.RARITY_BY_ID[rarityId] else nil
	if look and look.base then
		rarityId = look.base
	end
	local aura = if rarityId then RarityAura.of(Config.RARITIES, rarityId) else nil
	parts.aura = aura
	if not aura then
		parts.outer.Visible = false
		parts.slabGlow.Visible = false
		parts.wash.Visible = false
		parts.rim.Enabled = false
		return
	end
	local color = Color3.fromHex(aura.color)
	parts.outer.Visible = aura.outer ~= nil
	parts.outer.ImageColor3 = color
	parts.outer.ImageTransparency = 1 - (aura.outer or 0)

	parts.slabGlow.Visible = aura.slabGlow ~= nil
	parts.slabGlow.BackgroundColor3 = color
	parts.slabGlow.BackgroundTransparency = 0
	parts.slabGradient.Transparency = Forge.softFalloff(1 - (aura.slabGlow or 0))

	parts.wash.Visible = aura.wash ~= nil
	parts.wash.BackgroundColor3 = color
	local foot = 1 - (aura.wash or 0)
	parts.washGradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(1 - aura.washTop, 1),
		NumberSequenceKeypoint.new(1, foot),
	})

	local colors = {}
	for i, hex in aura.rimColors or {} do
		colors[i] = Color3.fromHex(hex)
	end
	parts.colors = colors
	parts.rim.Enabled = #colors > 0
	if #colors > 0 then
		Forge.restroke(parts.rim, aura.rimWidth)
		parts.rim.Transparency = 1 - aura.rimAlpha
		parts.rimGradient.Color = sequence(colors)
	end
end

local function toned(colors: { Color3 }, degrees: number, bright: number): { Color3 }
	local out = table.create(#colors)
	for i, c in colors do
		local h, s, v = c:ToHSV()
		local shifted = Color3.fromHSV((h + degrees / 360) % 1, s, v)
		out[i] = Color3.new(
			math.min(1, shifted.R * bright),
			math.min(1, shifted.G * bright),
			math.min(1, shifted.B * bright)
		)
	end
	return out
end

local lastDrift = 0

-- Breathes the rarest cards' glows and sways their rims' hue at time `t`
-- (s). Call it every frame the cards show.
function CardAura.step(list: { Parts }, t: number)
	local drift = t - lastDrift >= DRIFT_STEP
	if drift then
		lastDrift = t
	end
	for _, parts in list do
		local aura = parts.aura
		if aura and aura.pulse then
			local p = RarityAura.breath(aura, t, parts.phase)
			local outer, slab = RarityAura.glows(aura, p)
			parts.outer.ImageTransparency = 1 - (aura.outer or 0) * outer
			parts.slabGlow.BackgroundTransparency = 1 - slab
			if drift and aura.level >= 6 and #parts.colors > 0 then
				local shift, bright = RarityAura.tone(aura, t, parts.phase, p)
				parts.rimGradient.Color = sequence(toned(parts.colors, shift, bright))
			end
		end
	end
end

return CardAura
