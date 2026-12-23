--!strict
-- The material on the block, shown at the top of the bench after the
-- "Rarity Banner Designs" reference: a pill holding the slab, the
-- material's name and its odds ("✦ 1 in 2,500"), coloured by its rarity
-- (BannerStyles), no ornaments. It sits on the menus' soft dark featherbox
-- (Forge.shade) instead of a bordered pill (request: "Could the top rarity
-- box be featherboxed instead of a bordered box?"): no rim, no edge, no
-- backing behind the odds. The rarity's rim colours now tint the odds'
-- lettering instead, so the rarity still reads at a glance.
--
-- When the next nail brings a new material, the banner drops in from above;
-- the same material again only gives a small pop. A rarer find (Epic and up)
-- lands with a soft round glow behind it, and each rarity keeps the sound
-- the old reveal had. It shows at the bench only, and not for a boss's
-- material (the boss makes its own entrance, BossHud).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Materials = require(Shared.Logic.Materials)
local Format = require(Shared.Logic.Format)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)
local BannerStyles = require(Client.BannerStyles)
local LiveLook = require(Client.LiveLook)

type RunState = Types.RunState
type MaterialDef = Types.MaterialDef
type Style = BannerStyles.Style

local L = BannerStyles.LAYOUT
local FONT = Forge.Fonts.round
-- The banner is drawn at 1 banner pixel per screen pixel on a screen this
-- tall, and scaled with the screen's height (within limits). On a phone it
-- follows the screen down as far as the name's lettering can go before it
-- would read under Forge.TEXT_FLOOR (request: "Make the rarity bar
-- smaller"); it used to stop at 0.55, a third bigger than a phone's
-- height gives.
local REF_HEIGHT = 880
local MIN_SCALE, MAX_SCALE = Forge.TEXT_FLOOR / L.nameSize, 1.6
local TOP = 30 -- banner pixels from the top of the screen to the pill
local OFF = -(TOP + L.height + 90) -- where it waits, out of sight above
local TEXT_INK = Color3.fromHex("#1A0E10")
local TEXT_SHADE = Color3.fromHex("#12080A")
-- the featherbox behind it, in shares of the bar's height (Forge.shade):
-- a little darker than the HUD's luck box, as the sky behind it is bright
local SHADE = { pad = 0.4, feather = 0.72, strength = 0.74 }

local DROP = TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local LIFT = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
local GLOW_IN = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local GLOW_OUT = TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

-- What's showing: its frame, the material, the bits that move while it
-- sits there, and the token of the latest change (a stale one gives way).
type Shown = {
	root: Frame,
	-- the featherbox and the rarer finds' glow, behind the banner and kept
	-- over its place in screen pixels (outside the banner's UIScale, which
	-- would scale the featherbox's offsets twice)
	back: Frame,
	scale: UIScale,
	materialId: string,
	order: number,
	offset: NumberValue, -- banner pixels above where it rests
	pop: NumberValue, -- a size on top of the screen's, for a pop
	spark: GuiObject,
}

local RarityBanner = {}

local gui: ScreenGui
local shown: Shown? = nil
local token = 0
local shownKey = "" -- level|material last shown
local widths: { [string]: number } = {}

local function scaleNow(): number
	local camera = Workspace.CurrentCamera
	local height = if camera then camera.ViewportSize.Y else REF_HEIGHT
	return math.clamp(height / REF_HEIGHT, MIN_SCALE, MAX_SCALE)
end

-- How wide `text` is in the banner's lettering at `size` (cached; a guess
-- if TextService can't say).
local function measure(text: string, size: number): number
	local key = `{size}|{text}`
	local known = widths[key]
	if known then
		return known
	end
	local params = Instance.new("GetTextBoundsParams")
	params.Text = text
	params.Font = FONT
	params.Size = size
	params.Width = 4000
	local ok, bounds = pcall(function()
		return TextService:GetTextBoundsAsync(params)
	end)
	local width = if ok and bounds.X > 0 then bounds.X else #text * size * 0.58
	widths[key] = width
	return width
end

local function hex(color: string): Color3
	return Color3.fromHex(color)
end

local function sequence(colors: { string }): ColorSequence
	if #colors == 1 then
		return ColorSequence.new(hex(colors[1]))
	end
	local keys = {}
	for i, color in colors do
		table.insert(keys, ColorSequenceKeypoint.new((i - 1) / (#colors - 1), hex(color)))
	end
	return ColorSequence.new(keys)
end

-- Lettering with the banner's dark outline and a shadow under it.
local function letters(
	parent: GuiObject,
	text: string,
	size: number,
	color: Color3,
	x: number,
	width: number,
	tint: UIGradient?
)
	local function label(
		name: string,
		dy: number,
		fill: Color3,
		alpha: number,
		z: number
	): TextLabel
		return UI.new("TextLabel", {
			Name = name,
			Position = UDim2.fromOffset(x, dy),
			Size = UDim2.fromOffset(width + 6, L.height),
			BackgroundTransparency = 1,
			FontFace = FONT,
			Text = text,
			TextSize = size,
			TextColor3 = fill,
			TextTransparency = alpha,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Center,
			ZIndex = z,
			Parent = parent,
		}, {
			UI.new("UIStroke", {
				Color = TEXT_INK,
				Thickness = L.textStroke,
				Transparency = math.max(alpha, 0.15),
				ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
			}),
		}) :: TextLabel
	end
	label("Shadow", L.textShadow, TEXT_SHADE, 0.45, 8)
	local text = label("Text", 0, color, 0, 9)
	if tint then
		tint.Parent = text
	end
end

-- Builds the banner for `material` (its layout is BannerStyles.LAYOUT).
local function build(material: MaterialDef): Shown
	local rarity = Materials.rarity(material)
	-- a loop's rarity (Config.LOOP_*) wears its base's style
	local style: Style = BannerStyles.styles[Materials.rarityLook(rarity).id]
		or BannerStyles.styles.Common
	-- an augment token goes by its tier instead
	local token = if material.token then BannerStyles.tokens[material.token] else nil
	style = token or style
	local chanceText = Format.chance(material.chance, material.decades)
	local nameW = measure(material.name, L.nameSize)
	local chanceW = measure(chanceText, L.chanceSize)
	local H = L.height
	local W = L.padLeft
		+ L.slabW
		+ L.slabGap
		+ nameW
		+ L.nameGap
		+ L.chancePadLeft
		+ L.sparkSize
		+ L.sparkGap
		+ chanceW
		+ L.chancePadRight
		+ L.padRight

	-- behind it, in screen pixels: the featherbox (and a rarer find's glow)
	local back = UI.new("Frame", {
		Name = "BannerBack",
		AnchorPoint = Vector2.new(0.5, 0),
		BackgroundTransparency = 1,
		ZIndex = 1,
		Parent = gui,
	}) :: Frame
	local shade = Forge.shade(back, SHADE.pad, SHADE.feather, SHADE.strength)
	shade.ZIndex = 2
	local root = UI.new("Frame", {
		Name = "Banner",
		AnchorPoint = Vector2.new(0.5, 0),
		Size = UDim2.fromOffset(W, H),
		BackgroundTransparency = 1,
		ZIndex = 2,
		Parent = gui,
	}) :: Frame
	local scale = UI.new("UIScale", { Parent = root }) :: UIScale

	-- the slab and the name
	local x = L.padLeft
	if token then
		-- its own picture: a token has no cube
		Forge.picture(material.id, {
			Name = "Token",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(x + L.slabW / 2, H / 2),
			Size = UDim2.fromOffset(L.tokenSide, L.tokenSide),
			ZIndex = 7,
			Parent = root,
		})
	else
		local slab = Forge.showCube(material, L.slabW / L.slabH, {
			Position = UDim2.fromOffset(x, (H - L.slabH) / 2),
			Size = UDim2.fromOffset(L.slabW, L.slabH),
			ZIndex = 7,
			Parent = root,
		})
		slab.Name = "Slab"
		LiveLook.scan(slab)
	end
	x += L.slabW + L.slabGap
	letters(root, material.name, L.nameSize, hex(style.name), x, nameW)
	x += nameW + L.nameGap

	-- the odds, lettered in the rarity's rim colours
	local sparkX, sparkY = x + L.chancePadLeft, (H - L.sparkSize) / 2
	-- the menus' four-point star, in the rarity's colour
	local spark = Forge.icon("spark4", {
		Name = "Spark",
		Position = UDim2.fromOffset(sparkX, sparkY),
		Size = UDim2.fromOffset(L.sparkSize, L.sparkSize),
		Color = hex(style.spark),
		ZIndex = 8,
		Parent = root,
	})
	UI.new("UIScale", { Parent = spark })
	letters(
		root,
		chanceText,
		L.chanceSize,
		Color3.new(1, 1, 1),
		sparkX + L.sparkSize + L.sparkGap,
		chanceW,
		UI.new("UIGradient", { Color = sequence(style.rim), Rotation = style.rimAngle }) :: UIGradient
	)

	local offset = Instance.new("NumberValue")
	offset.Value = OFF
	local pop = Instance.new("NumberValue")
	pop.Value = 1
	return {
		root = root,
		back = back,
		scale = scale,
		materialId = material.id,
		-- sounds and bursts: a loop's rarity (Config.LOOP_*) is at least as
		-- grand as the base track's rarest
		order = if token then token.order else math.min(rarity.order, #Config.RARITIES),
		offset = offset,
		pop = pop,
		spark = spark,
	}
end

local function place(banner: Shown, s: number)
	local width = gui.AbsoluteSize.X
	if width > 0 then
		s = math.min(s, width * 0.56 / math.max(1, banner.root.Size.X.Offset))
	end
	local size = s * banner.pop.Value
	banner.scale.Scale = size
	local position = UDim2.new(0.5, 0, 0, (TOP + banner.offset.Value) * s)
	banner.root.Position = position
	-- the UIScale grows the banner from its anchor, its top middle
	banner.back.Position = position
	banner.back.Size = UDim2.fromOffset(banner.root.Size.X.Offset * size, L.height * size)
end

-- Sends a banner up out of sight, then away.
local function lift(banner: Shown)
	local tween = TweenService:Create(banner.offset, LIFT, { Value = OFF })
	tween.Completed:Connect(function()
		banner.root:Destroy()
		banner.back:Destroy()
		banner.offset:Destroy()
		banner.pop:Destroy()
	end)
	tween:Play()
	-- it keeps being placed by onFrame until it's gone
	task.spawn(function()
		while banner.root.Parent do
			place(banner, scaleNow())
			RunService.RenderStepped:Wait()
		end
	end)
end

-- A soft round glow behind a rarer find as it lands.
local function burst(banner: Shown, color: Color3)
	-- under the featherbox, in the back frame: sized by its width
	local glow = UI.new("Frame", {
		Name = "Burst",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.7, 0.7),
		SizeConstraint = Enum.SizeConstraint.RelativeXX,
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		ZIndex = 1,
		Parent = banner.back,
	}, {
		UI.new("UICorner", { CornerRadius = UDim.new(1, 0) }),
		UI.new(
			"UIGradient",
			{ Type = Enum.GradientType.Radial, Transparency = Forge.softFalloff(0.35) }
		),
	})
	local grow = TweenService:Create(glow, GLOW_IN, {
		BackgroundTransparency = 0,
		Size = UDim2.fromScale(1.25, 1.25),
	})
	grow.Completed:Connect(function()
		local fade = TweenService:Create(glow, GLOW_OUT, { BackgroundTransparency = 1 })
		fade.Completed:Connect(function()
			glow:Destroy()
		end)
		fade:Play()
	end)
	grow:Play()
end

local function playSound(order: number)
	if order >= 7 then
		Sounds.play("perfect", 0.7)
		Sounds.play("reward", 0.8)
	elseif order >= 5 then
		Sounds.play("reward", 1)
	elseif order >= 3 then
		Sounds.play("perfect", 1.1)
	else
		Sounds.play("click", 1.2)
	end
end

local function hide()
	token += 1
	local old = shown
	shown = nil
	if old then
		lift(old)
	end
end

local function show(material: MaterialDef)
	token += 1
	local mine = token
	local current = shown
	if current and current.materialId == material.id then
		-- the same material again: a small pop to say it's a new nail
		current.pop.Value = 1.08
		TweenService:Create(current.pop, UI.Tweens.pop, { Value = 1 }):Play()
		playSound(current.order)
		return
	end
	-- measuring the lettering can wait on the font: do it before anything
	-- moves, and give way if something newer came meanwhile
	measure(material.name, L.nameSize)
	measure(Format.chance(material.chance, material.decades), L.chanceSize)
	if mine ~= token then
		return
	end
	if shown then
		lift(shown :: Shown)
	end
	local banner = build(material)
	shown = banner
	place(banner, scaleNow())
	TweenService:Create(banner.offset, DROP, { Value = 0 }):Play()
	playSound(banner.order)
	if banner.order >= 4 then
		local tier = if material.token then BannerStyles.tokens[material.token] else nil
		burst(banner, Color3.fromHex(if tier then tier.spark else Materials.rarity(material).color))
	end
end

local function onRunChanged(run: RunState?)
	if not run or not run.active then
		return
	end
	local key = `{run.level}|{run.material}`
	if key == shownKey then
		return
	end
	shownKey = key
	local material = Materials.get(run.material)
	if material.boss then
		hide()
	else
		task.spawn(show, material)
	end
end

-- Each frame: keep it placed and sized, and the sparkle breathing on the
-- rarer ones.
local function onFrame()
	local banner = shown
	if not banner or not gui.Enabled then
		return
	end
	place(banner, scaleNow())
	local t = os.clock()
	local spark = banner.spark
	if banner.order >= 2 then
		local sparkScale = spark:FindFirstChildOfClass("UIScale")
		if sparkScale then
			sparkScale.Scale = 1 + 0.08 * math.sin(t * 3)
		end
		spark.Rotation = 6 * math.sin(t * 1.5)
	end
end

local function onPlaceChanged()
	gui.Enabled = State.atBench()
	if gui.Enabled then
		onRunChanged(State.run)
	end
end

function RarityBanner.init()
	gui = UI.screen("RarityBanner", 6)
	-- the top bar's buttons sit in its corners: the banner may use its middle
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	State.RunChanged:Connect(function(run)
		if State.atBench() then
			onRunChanged(run)
		end
	end)
	State.TabChanged:Connect(onPlaceChanged)
	State.OutsideChanged:Connect(onPlaceChanged)
end

function RarityBanner.start()
	onPlaceChanged()
	RunService.RenderStepped:Connect(onFrame)
end

return RarityBanner
