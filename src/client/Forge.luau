--!strict
-- The cozy-forge look shared by every screen: warm dark-wood panels with a
-- brass edge, gold buttons, cream text, and the 3D previews (hammers, and
-- each material's slab). Flat icons are vector line art drawn by Icons.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local TextService = game:GetService("TextService")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local Format = require(Shared.Logic.Format)
local BlockLooks = require(Shared.BlockLooks)
local CubeSkin = require(Shared.CubeSkin)
local TextureIds = require(Shared.TextureIds)
local TokenAsset = require(Shared.TokenAsset)
local SkinLook = require(Shared.Logic.SkinLook)

local UI = require(script.Parent.UI)
local Motion = require(script.Parent.Motion)
local HammerModel = require(script.Parent.HammerModel)
local TexturePreload = require(script.Parent.Controllers.TexturePreload)
local Icons = require(script.Parent.Icons)
local Skin = require(script.Parent.Skin)

type HammerData = Types.HammerData

local Forge = {}

-- Sampled from the mockup: translucent dusky mauve-brown panels with soft
-- mauve edges, amber buttons with a bright rim, warm pinkish-white text, and
-- a gold edge with an orange glow on whatever is selected.
Forge.C = {
	panelTop = Color3.fromHex("#35282D"),
	panelBottom = Color3.fromHex("#241A1F"),
	header = Color3.fromHex("#2A1D20"),
	card = Color3.fromHex("#3E2E31"),
	cardTop = Color3.fromHex("#4A383B"),
	cardDeep = Color3.fromHex("#2C2023"),
	line = Color3.fromHex("#5E4A4D"),
	lineSoft = Color3.fromHex("#6A5552"),
	cream = Color3.fromHex("#FFF4EE"),
	muted = Color3.fromHex("#E2CDCA"),
	dim = Color3.fromHex("#AE9A9D"),
	gold = Color3.fromHex("#E0963A"),
	goldLight = Color3.fromHex("#F0AC4C"),
	goldDark = Color3.fromHex("#C07427"),
	goldEdge = Color3.fromHex("#F3BE64"),
	goldText = Color3.fromHex("#F9D266"), -- gold lettering and accents
	select = Color3.fromHex("#F7D271"),
	selectGlow = Color3.fromHex("#EC8E2A"),
	green = Color3.fromHex("#6AA02E"),
	greenDark = Color3.fromHex("#4C8022"),
	red = Color3.fromHex("#E0573E"),
	ink = Color3.fromHex("#1B1214"),
}
local C = Forge.C

-- The currency's icon name (see Icons).
Forge.COIN = "coin"

-- The mockup's lettering: a bold condensed sans for titles, labels and
-- buttons, a lighter weight for descriptions, and a round heavy face for the
-- combo count. Set these as FontFace (Font would drop the weight).
local CONDENSED = "rbxasset://fonts/families/RobotoCondensed.json"
Forge.Fonts = {
	title = Font.new(CONDENSED, Enum.FontWeight.Bold),
	body = Font.new(CONDENSED, Enum.FontWeight.Bold),
	light = Font.new(CONDENSED, Enum.FontWeight.Regular),
	display = Font.new("rbxasset://fonts/families/FredokaOne.json", Enum.FontWeight.Regular),
}

---------------------------------------------------------------------------
-- Text
---------------------------------------------------------------------------
-- Cream text with a soft dark outline, left-aligned by default.
function Forge.text(props: { [string]: any }): TextLabel
	local defaults: { [string]: any } = {
		FontFace = Forge.Fonts.title,
		TextColor3 = C.cream,
		TextStrokeColor3 = C.ink,
		TextStrokeTransparency = 0.65,
		TextXAlignment = Enum.TextXAlignment.Left,
	}
	for key, value in props do
		defaults[key] = value
	end
	return UI.label(defaults)
end

-- Display text, like the mockup's slanted combo count: a round heavy face
-- with a gradient fill (top to bottom), a thin dark outline and a hard drop
-- shadow beneath, all scaling with the text.
--
-- The text and its shadow sit in a holder frame that takes the placement
-- props (position, size, rotation, parent...); pop or show the holder. Set
-- Text and TextTransparency on the returned label: the shadow and outlines
-- follow. Recolour it with Forge.setFancyFill.
export type FancyStyle = {
	fill: ColorSequence,
	outline: Color3,
	shadow: Color3,
	outlineScale: number?, -- outline thickness, as a share of the text height
	shadowOffset: Vector2?, -- the shadow's offset, in text heights
}

local HOLDER_PROPS = {
	Name = true,
	AnchorPoint = true,
	Position = true,
	Size = true,
	Rotation = true,
	Visible = true,
	LayoutOrder = true,
	Parent = true,
}

Forge.FANCY_INK = Color3.fromHex("#2A1A10")
Forge.FANCY_SHADE = Color3.fromHex("#1C1009")

-- A fill for display text in `color`: a pale top, the colour itself, then a
-- deeper foot (like the mockup's gold "x4").
function Forge.fancyFill(color: Color3): ColorSequence
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, color:Lerp(Color3.new(1, 1, 1), 0.6)),
		ColorSequenceKeypoint.new(0.45, color),
		ColorSequenceKeypoint.new(1, color:Lerp(Color3.new(0, 0, 0), 0.12)),
	})
end

function Forge.fancyText(props: { [string]: any }, style: FancyStyle): TextLabel
	local zIndex = props.ZIndex or 1
	local holderProps: { [string]: any } =
		{ Name = "Fancy", BackgroundTransparency = 1, ZIndex = zIndex }
	local textProps: { [string]: any } = {
		FontFace = Forge.Fonts.display,
		TextScaled = true,
		TextStrokeTransparency = 1,
		Size = UDim2.fromScale(1, 1),
	}
	for key, value in props do
		if HOLDER_PROPS[key] then
			holderProps[key] = value
		else
			textProps[key] = value
		end
	end
	local holder = UI.new("Frame", holderProps) :: Frame

	local shadowProps = table.clone(textProps)
	shadowProps.Name = "Shadow"
	shadowProps.TextColor3 = style.shadow
	shadowProps.ZIndex = zIndex
	shadowProps.Parent = holder
	local shadow = Forge.text(shadowProps)
	local labelProps = table.clone(textProps)
	labelProps.Name = "Text"
	labelProps.TextColor3 = Color3.new(1, 1, 1)
	labelProps.ZIndex = zIndex + 1
	labelProps.Parent = holder
	local label = Forge.text(labelProps)
	UI.new("UIGradient", { Name = "Fill", Color = style.fill, Rotation = 90, Parent = label })
	local function stroke(parent: TextLabel, color: Color3): UIStroke
		return UI.new("UIStroke", {
			Color = color,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
			LineJoinMode = Enum.LineJoinMode.Round,
			Transparency = parent.TextTransparency,
			Parent = parent,
		}) :: UIStroke
	end
	local outline = stroke(label, style.outline)
	local shadowLine = stroke(shadow, style.shadow)

	local offset = style.shadowOffset or Vector2.new(-0.02, 0.07)
	local function restyle()
		local h = if label.TextBounds.Y > 0 then label.TextBounds.Y else label.AbsoluteSize.Y
		local thickness = math.max(1, h * (style.outlineScale or 0.055))
		outline.Thickness = thickness
		shadowLine.Thickness = thickness
		shadow.Position = label.Position + UDim2.fromOffset(h * offset.X, h * offset.Y)
	end
	label:GetPropertyChangedSignal("Text"):Connect(function()
		shadow.Text = label.Text
	end)
	label:GetPropertyChangedSignal("TextTransparency"):Connect(function()
		local t = label.TextTransparency
		shadow.TextTransparency = t
		outline.Transparency = t
		shadowLine.Transparency = t
	end)
	label:GetPropertyChangedSignal("TextBounds"):Connect(restyle)
	restyle()
	return label
end

-- Gives a Forge.fancyText label a new fill.
function Forge.setFancyFill(label: TextLabel, fill: ColorSequence)
	local gradient = label:FindFirstChild("Fill")
	if gradient and gradient:IsA("UIGradient") then
		gradient.Color = fill
	end
end

---------------------------------------------------------------------------
-- Icons
---------------------------------------------------------------------------
-- The icons' gold (stars, luck, specialties): bright yellow at the top
-- fading to orange, with a pale rim, like the reference star.
Forge.ICON_GOLD = Color3.fromHex("#FFB52E")

-- Props that style the drawing rather than place the box.
local ICON_STYLE = { Color = true, Accent = true, Weight = true }

local function drawIcon(box: Frame, name: string)
	local style: { [string]: any } = {
		Name = "Glyph",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		ZIndex = box.ZIndex,
		Parent = box,
	}
	local color = box:GetAttribute("IconColor")
	local accent = box:GetAttribute("IconAccent")
	local weight = box:GetAttribute("IconWeight")
	if typeof(color) == "Color3" then
		style.Color = color
	end
	if typeof(accent) == "Color3" then
		style.Accent = accent
	end
	if typeof(weight) == "number" then
		style.Weight = weight
	end
	Icons.new(name, style)
	box:SetAttribute("Icon", name)
end

-- A vector icon (see Icons) drawn square and centred in the box `props`
-- describes. Color, Accent and Weight style the drawing; every other prop
-- belongs to the box.
function Forge.icon(name: string, props: { [string]: any }): Frame
	local boxProps: { [string]: any } = { Name = "Icon", BackgroundTransparency = 1 }
	for key, value in props do
		if not ICON_STYLE[key] then
			boxProps[key] = value
		end
	end
	local box = UI.new("Frame", boxProps) :: Frame
	box:SetAttribute("IconColor", props.Color)
	box:SetAttribute("IconAccent", props.Accent)
	box:SetAttribute("IconWeight", props.Weight)
	drawIcon(box, name)
	return box
end

-- Shows icon `name` in a Forge.icon box, keeping its colours.
function Forge.setIcon(box: Frame, name: string)
	if box:GetAttribute("Icon") == name then
		return
	end
	local old = box:FindFirstChild("Glyph")
	if old then
		old:Destroy()
	end
	drawIcon(box, name)
end

-- Restyles a Forge.icon box's drawing.
function Forge.recolorIcon(box: Frame, color: Color3, accent: Color3?)
	box:SetAttribute("IconColor", color)
	box:SetAttribute("IconAccent", accent)
	local glyph = box:FindFirstChild("Glyph")
	if glyph and glyph:IsA("Frame") then
		Icons.recolor(glyph, color, accent)
	end
end

export type TextIconOptions = {
	-- "before" (the default) or "after" the text
	side: ("before" | "after")?,
	-- fixed colours; without Color the icon takes the text's colour
	Color: Color3?,
	Accent: Color3?,
	-- keep the icon's own colours (a gold coin) instead
	natural: boolean?,
}

-- The gap between a text icon and its text, as a share of the icon's size.
local TEXT_ICON_GAP = 0.3

-- Lays out a label's text icon: as tall as a line of its text, just before
-- or after the text, with the label padded on that side so the text still
-- fits and centred text stays centred with its icon.
local function placeTextIcon(label: TextLabel, padding: UIPadding)
	local icon = label:FindFirstChild("TextIcon")
	local baseLeft = label:GetAttribute("IconPadLeft")
	local baseRight = label:GetAttribute("IconPadRight")
	if typeof(baseLeft) ~= "UDim" or typeof(baseRight) ~= "UDim" then
		return
	end
	local bounds = label.TextBounds
	local size = 0
	local after = false
	if icon and icon:IsA("Frame") and label.Text ~= "" then
		size = math.floor(bounds.Y * 0.92 + 0.5)
		after = icon:GetAttribute("Side") == "after"
	end
	local room = if size > 0 then size + math.floor(size * TEXT_ICON_GAP + 0.5) else 0
	local left = if after then baseLeft else UDim.new(baseLeft.Scale, baseLeft.Offset + room)
	local right = if after then UDim.new(baseRight.Scale, baseRight.Offset + room) else baseRight
	if padding.PaddingLeft ~= left then
		padding.PaddingLeft = left
	end
	if padding.PaddingRight ~= right then
		padding.PaddingRight = right
	end
	if not (icon and icon:IsA("Frame")) then
		return
	end
	icon.Visible = size > 0
	-- the text's edges in the padded content box
	local align = label.TextXAlignment
	local edge: UDim
	if align == Enum.TextXAlignment.Left then
		edge = if after then UDim.new(0, bounds.X) else UDim.new(0, 0)
	elseif align == Enum.TextXAlignment.Right then
		edge = if after then UDim.new(1, 0) else UDim.new(1, -bounds.X)
	else
		edge = UDim.new(0.5, if after then bounds.X / 2 else -bounds.X / 2)
	end
	local gap = room - size
	icon.AnchorPoint = Vector2.new(if after then 0 else 1, 0.5)
	icon.Position = UDim2.new(edge.Scale, edge.Offset + (if after then gap else -gap), 0.5, 0)
	icon.Size = UDim2.fromOffset(size, size)
end

-- Puts icon `name` beside a label's text (nil takes it away), and keeps it
-- there as the text changes.
function Forge.textIcon(label: TextLabel, name: string?, opts: TextIconOptions?)
	local side = opts and opts.side or "before"
	local old = label:FindFirstChild("TextIcon")
	if old and name and old:GetAttribute("Icon") == name and old:GetAttribute("Side") == side then
		return
	end
	if old then
		old:Destroy()
	end
	local padding: UIPadding = label:FindFirstChildOfClass("UIPadding")
		or UI.new("UIPadding", { Parent = label })
	if label:GetAttribute("IconPadLeft") == nil then
		-- the label's own padding, before any room for an icon
		label:SetAttribute("IconPadLeft", padding.PaddingLeft)
		label:SetAttribute("IconPadRight", padding.PaddingRight)
		local function place()
			placeTextIcon(label, padding)
		end
		label:GetPropertyChangedSignal("TextBounds"):Connect(place)
		label:GetPropertyChangedSignal("Text"):Connect(place)
		label:GetPropertyChangedSignal("TextColor3"):Connect(function()
			local icon = label:FindFirstChild("TextIcon")
			if icon and icon:IsA("Frame") and icon:GetAttribute("FollowText") then
				Forge.recolorIcon(icon, label.TextColor3)
			end
		end)
	end
	if name then
		local fixed = opts and (opts.Color or opts.natural)
		local follow = not fixed
		local icon = Forge.icon(name, {
			Name = "TextIcon",
			Size = UDim2.fromOffset(0, 0),
			ZIndex = label.ZIndex,
			Color = if follow then label.TextColor3 else opts and opts.Color,
			Accent = opts and opts.Accent,
			Parent = label,
		})
		icon:SetAttribute("Side", side)
		icon:SetAttribute("FollowText", follow)
	end
	placeTextIcon(label, padding)
end

-- Icon colours on the bright buttons, matching their lettering (the icon's
-- soft shadow keeps it apart from the gold); dark buttons' icons take the
-- text's cream.
local BUTTON_ICON: { [string]: { Color: Color3 } } = {
	gold = { Color = Color3.fromHex("#FFF8EC") },
	green = { Color = Color3.new(1, 1, 1) },
}

-- Forge.textIcon for a Forge.button (its text is drawn by a child label).
function Forge.buttonIcon(button: TextButton, name: string?, opts: TextIconOptions?)
	local label = button:FindFirstChild("Label")
	if not (label and label:IsA("TextLabel")) then
		return
	end
	local look = BUTTON_ICON[button:GetAttribute("ButtonStyle") :: string]
	if look and not (opts and opts.Color) then
		Forge.textIcon(label, name, {
			side = opts and opts.side,
			Color = look.Color,
		})
	else
		Forge.textIcon(label, name, opts)
	end
end

---------------------------------------------------------------------------
-- Panels and cards
---------------------------------------------------------------------------
local function gradient(top: Color3, bottom: Color3): UIGradient
	return UI.new("UIGradient", {
		Color = ColorSequence.new(top, bottom),
		Rotation = 90,
	})
end

---------------------------------------------------------------------------
-- Rims: the mockups' panels have a thin gold-tan rim with a soft shine
-- that travels slowly round them; featured panels (Run Complete) a bright
-- glowing gold one, and rare cards one in their rarity's colour.
---------------------------------------------------------------------------
local function kp(t: number, hex: string): ColorSequenceKeypoint
	return ColorSequenceKeypoint.new(t, Color3.fromHex(hex))
end

-- A stroke's colour along its gradient: dull, rising to one bright glint.
local function glint(base: Color3, bright: Color3, dark: Color3): ColorSequence
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, dark),
		ColorSequenceKeypoint.new(0.3, base),
		ColorSequenceKeypoint.new(0.46, bright),
		ColorSequenceKeypoint.new(0.54, bright),
		ColorSequenceKeypoint.new(0.7, base),
		ColorSequenceKeypoint.new(1, dark),
	})
end

Forge.RIM_SOFT =
	glint(Color3.fromHex("#9E7C62"), Color3.fromHex("#F2D7A6"), Color3.fromHex("#6E5446"))
Forge.RIM_GOLD =
	glint(Color3.fromHex("#E0A445"), Color3.fromHex("#FFF6CF"), Color3.fromHex("#A4661F"))
Forge.RIM_RAINBOW = ColorSequence.new({
	kp(0, "#FF9AD5"),
	kp(0.17, "#FFD27A"),
	kp(0.34, "#A8FF9A"),
	kp(0.5, "#8AE6FF"),
	kp(0.67, "#B59BFF"),
	kp(0.84, "#FF9AD5"),
	kp(1, "#FFD27A"),
})

-- Gradients turning round, so the bright part of their colours runs round
-- the rim they colour: degrees a second, and where each started. Weak keys:
-- a rim that is destroyed drops out.
local spinning: { [UIGradient]: { speed: number, phase: number } } = setmetatable(
	{},
	{ __mode = "k" }
) :: any

function Forge.spin(g: UIGradient, speed: number)
	spinning[g] = { speed = speed, phase = math.random() * 360 }
end

-- Turns every rim; Menu calls it every frame with the clock.
function Forge.animate(now: number)
	for g, spin in spinning do
		g.Rotation = (spin.phase + now * spin.speed) % 360
	end
end

-- Gives `frame` (or recolours) its rim: a stroke on its border coloured by
-- a turning gradient. Returns the stroke.
function Forge.rim(
	frame: GuiObject,
	colors: ColorSequence,
	thickness: number?,
	speed: number?,
	transparency: number?
): UIStroke
	local stroke = frame:FindFirstChild("Rim")
	if not (stroke and stroke:IsA("UIStroke")) then
		for _, other in frame:GetChildren() do
			if other:IsA("UIStroke") then
				other:Destroy()
			end
		end
		stroke = UI.new("UIStroke", {
			Name = "Rim",
			Color = Color3.new(1, 1, 1),
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			Parent = frame,
		})
		local g = UI.new("UIGradient", { Parent = stroke }) :: UIGradient
		Forge.spin(g, speed or 22)
	end
	local s = stroke :: UIStroke
	s.Thickness = thickness or 1.5
	s.Transparency = transparency or 0
	local g = s:FindFirstChildOfClass("UIGradient")
	if g then
		g.Color = colors
		local spin = spinning[g]
		if spin and speed then
			spin.speed = speed
		end
	end
	return s
end

-- A soft glow just outside a frame's edge, in `color`: one-pixel rings,
-- each fainter than the last. Returns its holder (hide it to turn it off).
local function haloRings(frame: GuiObject, color: Color3, width: number, inner: number): Frame
	local holder = UI.new("Frame", {
		Name = "Halo",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = frame.ZIndex,
		Parent = frame,
	}) :: Frame
	local corner = frame:FindFirstChildOfClass("UICorner")
	local radius = if corner then corner.CornerRadius.Offset else 10
	for gap = 1, width do
		local t = (gap - 1) / math.max(1, width - 1)
		local strength = (1 - t) ^ 2
		UI.new("Frame", {
			Name = `Ring{gap}`,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.new(1, 2 * gap, 1, 2 * gap),
			BackgroundTransparency = 1,
			ZIndex = frame.ZIndex,
			Parent = holder,
		}, {
			UI.cornerPx(radius + gap),
			UI.new("UIStroke", {
				Color = color,
				Thickness = 1,
				Transparency = 1 - (1 - inner) * strength,
				ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			}),
		})
	end
	return holder
end

-- The special rim: a bright gold (or `colors`) rim with its glint running
-- round fast, and a glow outside it in `glow`.
function Forge.glowRim(frame: GuiObject, colors: ColorSequence?, glow: Color3?, width: number?)
	if frame:GetAttribute("RimKey") == "glow" then
		return -- already has it: don't rebuild the glow
	end
	frame:SetAttribute("RimKey", "glow")
	Forge.rim(frame, colors or Forge.RIM_GOLD, 2.5, 60)
	local old = frame:FindFirstChild("Halo")
	if old then
		old:Destroy()
	end
	haloRings(frame, glow or Color3.fromHex("#F2A43A"), width or 12, 0.45)
end

-- Takes any rim, border and glow off `frame`: cards inside a panel have no
-- border of their own unless picked (Forge.glowRim).
function Forge.noRim(frame: GuiObject)
	if frame:GetAttribute("RimKey") == "none" then
		return
	end
	frame:SetAttribute("RimKey", "none")
	for _, child in frame:GetChildren() do
		if child:IsA("UIStroke") or child.Name == "Halo" then
			child:Destroy()
		end
	end
end

local function isTextOutline(stroke: UIStroke): boolean
	local parent = stroke.Parent
	return stroke.ApplyStrokeMode == Enum.ApplyStrokeMode.Contextual
		and parent ~= nil
		and (parent:IsA("TextLabel") or parent:IsA("TextButton") or parent:IsA("TextBox"))
end

-- No borders inside borders: inside every bordered panel under `root`
-- (Forge.panel, Forge.darkPanel), strips the borders of everything it holds
-- (cards, boxes, buttons, pills, bars), keeping only the panel's own. The
-- outlines on text stay, and so does the glowing rim of a picked card.
function Forge.flatten(root: Instance)
	local panels: { Instance } = {}
	if root:GetAttribute("Bordered") == true then
		table.insert(panels, root)
	end
	for _, d in root:GetDescendants() do
		if d:GetAttribute("Bordered") == true then
			table.insert(panels, d)
		end
	end
	for _, panel in panels do
		for _, d in panel:GetDescendants() do
			if d:IsA("UIStroke") and d.Parent ~= panel and not isTextOutline(d) then
				local holder = d.Parent
				local picked = holder ~= nil and holder:GetAttribute("RimKey") == "glow"
				local inGlow = d:FindFirstAncestor("Halo") or d:FindFirstAncestor("SelectGlow")
				if not picked and not inGlow then
					d:Destroy()
				end
			end
		end
	end
end

-- The rarity a rarity id is worn like: a loop's (Config.LOOP_*,
-- "Transcendent Common") wears its base's colours and styles ("Common").
local function lookOf(rarityId: string): string
	local rarity = Config.RARITY_BY_ID[rarityId]
	return if rarity and rarity.base then rarity.base else rarityId
end
Forge.rarityLook = lookOf

-- A card's fill for a rarity: dark, tinted toward the rarity's colour, or
-- for Common toward `own` (the material's colour), as the mockups do.
function Forge.rarityFill(rarityId: string, own: Color3?): ColorSequence
	rarityId = lookOf(rarityId)
	local color = if rarityId == "Common" and own then own else Forge.rarityColor(rarityId)
	return ColorSequence.new(
		color:Lerp(Color3.fromHex("#2A1F24"), 0.66),
		color:Lerp(Color3.fromHex("#1A1316"), 0.82)
	)
end

-- A dark, see-through panel with a thin gold-tan rim, its shine turning.
function Forge.panel(props: { [string]: any }): Frame
	local frame = UI.new("Frame", {
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.12,
		BorderSizePixel = 0,
	}, {
		UI.cornerPx(14),
		gradient(C.panelTop, C.panelBottom),
	}) :: Frame
	Forge.rim(frame, Forge.RIM_SOFT, 1.5, 14, 0.1)
	frame:SetAttribute("Bordered", true)
	for key, value in props do
		if key ~= "Parent" then
			(frame :: any)[key] = value
		end
	end
	frame.Parent = props.Parent
	return frame
end

-- A card inside a panel: a slightly lighter fill, no border of its own.
function Forge.card(props: { [string]: any }): Frame
	local frame = UI.new("Frame", {
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.18,
		BorderSizePixel = 0,
	}, {
		UI.cornerPx(10),
		gradient(Color3.fromHex("#3B2D32"), Color3.fromHex("#2A1F24")),
	}) :: Frame
	for key, value in props do
		if key ~= "Parent" then
			(frame :: any)[key] = value
		end
	end
	frame.Parent = props.Parent
	return frame
end

-- The Training mockup's charcoal panels: near-black with a pale grey rim
-- (one border only, never one inside another).
Forge.INK = Color3.fromHex("#141012")
Forge.CHARCOAL = Color3.fromHex("#252123")

function Forge.darkPanel(props: { [string]: any }, radius: number?): Frame
	local r = radius or 18
	local frame = UI.new("Frame", {
		BackgroundColor3 = Forge.CHARCOAL,
		BackgroundTransparency = 0.03,
		BorderSizePixel = 0,
	}, {
		UI.cornerPx(r),
		UI.new("UIStroke", {
			Color = Color3.fromHex("#5B5557"),
			Thickness = 2.5,
			Transparency = 0.1,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		}),
	}) :: Frame
	frame:SetAttribute("Bordered", true)
	for key, value in props do
		if key ~= "Parent" then
			(frame :: any)[key] = value
		end
	end
	frame.Parent = props.Parent
	return frame
end

-- A panel's title bar: an optional back button, an icon, the title, and a
-- slot on the right for counts. Returns (bar, right slot).
function Forge.header(
	parent: GuiObject,
	opts: {
		title: string,
		icon: string?,
		height: number?,
		onBack: (() -> ())?,
		onClose: (() -> ())?,
	}
): (Frame, Frame)
	local height = opts.height or 0.11
	local bar = UI.new("Frame", {
		Name = "Header",
		Size = UDim2.fromScale(1, height),
		BackgroundColor3 = C.header,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		Parent = parent,
	}, { UI.cornerPx(14) }) :: Frame
	-- a soft line under the title bar
	UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1),
		Size = UDim2.new(1, 0, 0, 2),
		BackgroundColor3 = C.line,
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
		Parent = bar,
	})
	local x = 0.025
	if opts.onBack then
		Forge.squareButton(bar, "back", UDim2.fromScale(x, 0.5), opts.onBack)
		x += 0.085
	end
	if opts.icon then
		Forge.icon(opts.icon, {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(x, 0.5),
			Size = UDim2.fromScale(0.07, 0.7),
			Parent = bar,
		})
		x += 0.08
	end
	Forge.text({
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(x, 0.5),
		Size = UDim2.fromScale(0.6, 0.56),
		Text = opts.title,
		Parent = bar,
	})
	if opts.onClose then
		Forge.squareButton(bar, "close", UDim2.fromScale(0.975 - 0.07, 0.5), opts.onClose)
	end
	local right = UI.new("Frame", {
		Name = "Right",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(if opts.onClose then 0.89 else 0.975, 0.5),
		Size = UDim2.fromScale(0.4, 0.66),
		BackgroundTransparency = 1,
		Parent = bar,
	}) :: Frame
	return bar, right
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------
export type ButtonStyle = "gold" | "dark" | "green" | "muted" | "yellow" | "tab"

local STYLES: { [string]: { top: Color3, bottom: Color3, edge: Color3, text: Color3 } } = {
	gold = {
		top = C.goldLight,
		bottom = C.goldDark,
		edge = C.goldEdge,
		text = Color3.fromHex("#FFF8EC"),
	},
	dark = {
		top = Color3.fromHex("#4E3A3E"),
		bottom = Color3.fromHex("#382A2D"),
		edge = Color3.fromHex("#6A5558"),
		text = C.cream,
	},
	-- a status rather than an action (the mockup's grey "Owned")
	muted = {
		top = Color3.fromHex("#7C6468"),
		bottom = Color3.fromHex("#644F53"),
		edge = Color3.fromHex("#8C7478"),
		text = Color3.fromHex("#F6E6E6"),
	},
	-- the Training mockup's big Start button and active tab: bright yellow
	-- with a thick dark outline and white lettering
	yellow = {
		top = Color3.fromHex("#FFE35A"),
		bottom = Color3.fromHex("#F7B51E"),
		edge = Color3.fromHex("#2A1E14"),
		text = Color3.fromHex("#FFFDF4"),
	},
	-- the mockups' tab pills: near-black with a thin tan rim
	tab = {
		top = Color3.fromHex("#30242A"),
		bottom = Color3.fromHex("#1E161A"),
		edge = Color3.fromHex("#7E6454"),
		text = C.cream,
	},
	green = {
		top = Color3.fromHex("#78B03A"),
		bottom = C.greenDark,
		edge = Color3.fromHex("#9CCF62"),
		text = Color3.fromHex("#F8FFE8"),
	},
}

-- A gradient button with a press squash and a click. Returns the button,
-- and a function to enable/disable it (disabled buttons go grey).
-- A UIGradient tints its parent's text as well as its background, so the
-- button's own text is hidden and a child label (which the gradient does not
-- touch) draws whatever is set as the button's Text.
local DISABLED_TEXT = Color3.fromHex("#D9D0C6")

function Forge.button(
	props: { [string]: any },
	style: ButtonStyle,
	onClick: () -> ()
): (TextButton, (enabled: boolean) -> ())
	local look = STYLES[style]
	local fill = gradient(look.top, look.bottom)
	local edge = UI.stroke(look.edge, if style == "yellow" then 3 else 1.5, 0.05)
	local scale = UI.new("UIScale") :: UIScale
	local button = UI.new("TextButton", {
		AutoButtonColor = false,
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		TextTransparency = 1,
		TextStrokeTransparency = 1,
		Text = "",
	}, { UI.cornerPx(9), fill, edge, scale }) :: TextButton
	button:SetAttribute("ButtonStyle", style)
	local label = Forge.text({
		Name = "Label",
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = look.text,
		TextStrokeColor3 = if style == "dark" or style == "tab"
			then C.ink
			elseif style == "yellow" then Color3.fromHex("#2A1E14")
			else Color3.fromHex("#6A3A0E"),
		TextStrokeTransparency = if style == "yellow" then 0 else 0.55,
		Parent = button,
	})
	UI.textLimit(30, 8).Parent = label
	UI.new("UIPadding", {
		PaddingTop = UDim.new(0.14, 0),
		PaddingBottom = UDim.new(0.14, 0),
		PaddingLeft = UDim.new(0.06, 0),
		PaddingRight = UDim.new(0.06, 0),
		Parent = label,
	})
	button:GetPropertyChangedSignal("Text"):Connect(function()
		label.Text = button.Text
	end)
	for key, value in props do
		if key ~= "Parent" then
			(button :: any)[key] = value
		end
	end
	label.Text = button.Text

	local enabled = true
	button.MouseEnter:Connect(function()
		if enabled then
			TweenService:Create(scale, UI.Tweens.fast, { Scale = 1.04 }):Play()
		end
	end)
	button.MouseLeave:Connect(function()
		TweenService:Create(scale, UI.Tweens.fast, { Scale = 1 }):Play()
	end)
	button.MouseButton1Down:Connect(function()
		if enabled then
			TweenService:Create(scale, UI.Tweens.fast, { Scale = 0.93 }):Play()
		end
	end)
	button.MouseButton1Up:Connect(function()
		TweenService:Create(scale, UI.Tweens.pop, { Scale = 1 }):Play()
	end)
	button.Activated:Connect(function()
		if enabled then
			onClick()
		end
	end)
	Motion.button(button)
	button.Parent = props.Parent

	return button,
		function(value: boolean)
			enabled = value
			button.Active = value
			fill.Color = if value
				then ColorSequence.new(look.top, look.bottom)
				else ColorSequence.new(Color3.fromHex("#6B6157"), Color3.fromHex("#423A33"))
			edge.Color = if value then look.edge else Color3.fromHex("#2E2924")
			label.TextColor3 = if value then look.text else DISABLED_TEXT
			label.TextTransparency = if value then 0 else 0.25
		end
end

-- A small square button showing an icon ("back", "close", "plus").
function Forge.squareButton(
	parent: GuiObject,
	icon: string,
	position: UDim2,
	onClick: () -> ()
): TextButton
	local button = Forge.button({
		AnchorPoint = Vector2.new(0, 0.5),
		Position = position,
		Size = UDim2.fromScale(0.07, 0.7),
		Text = "",
		Parent = parent,
	}, "dark", onClick)
	UI.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = button })
	Forge.icon(icon, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.56, 0.56),
		ZIndex = button.ZIndex + 1,
		Color = C.cream,
		Parent = button,
	})
	return button
end

-- A rounded label filled with `color`, for badges like "RARE" or "Lv. 2"
-- (the mockup's gold RARE tag: a solid fill, a lighter rim, pale text).
function Forge.badge(props: { [string]: any }, color: Color3): TextLabel
	local defaults: { [string]: any } = {
		BackgroundColor3 = color:Lerp(Color3.new(0, 0, 0), 0.22),
		BackgroundTransparency = 0,
		TextColor3 = color:Lerp(Color3.new(1, 1, 1), 0.6),
		FontFace = Forge.Fonts.title,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 0.7,
	}
	for key, value in props do
		defaults[key] = value
	end
	local label = Forge.text(defaults)
	UI.cornerPx(7).Parent = label
	UI.stroke(color:Lerp(Color3.new(1, 1, 1), 0.2), 1.5, 0.1).Parent = label
	UI.padding(0.08).Parent = label
	return label
end

-- Recolours a Forge.badge (a rarity tag that changes with the hammer shown).
function Forge.styleBadge(label: TextLabel, color: Color3)
	label.BackgroundColor3 = color:Lerp(Color3.new(0, 0, 0), 0.22)
	label.TextColor3 = color:Lerp(Color3.new(1, 1, 1), 0.6)
	local edge = label:FindFirstChildOfClass("UIStroke")
	if edge then
		edge.Color = color:Lerp(Color3.new(1, 1, 1), 0.2)
	end
end

-- The rarity tag of the mockups: a pill with rounded ends in the rarity's
-- colour, lit from the top, with white lettering. It is as wide
-- as its word: give it a height (Size Y) and a position. Transcendent's tag
-- is violet in the mockups (its pink is for text and rims). The pale
-- rarities' tags are a deeper shade of their colour, so the white word
-- still reads on them.
local TAG_COLOR: { [string]: Color3 } = {
	Transcendent = Color3.fromHex("#9C62EA"),
	Celestial = Color3.fromHex("#3F94D8"),
	Eternal = Color3.fromHex("#B8962E"),
	Primordial = Color3.fromHex("#2E9E5A"),
	Absolute = Color3.fromHex("#6FA81E"),
	Omnipotent = Color3.fromHex("#8A7CC8"),
	Ineffable = Color3.fromHex("#1E9EC0"),
	Boundless = Color3.fromHex("#C8900A"),
	Paradox = Color3.fromHex("#7A64D8"),
	Beyond = Color3.fromHex("#1FA844"),
	Unbound = Color3.fromHex("#4FA800"),
	Timeless = Color3.fromHex("#9A7638"),
	Skyborne = Color3.fromHex("#4F82C0"),
	Radiant = Color3.fromHex("#B8A800"),
	Mirrored = Color3.fromHex("#7A8AA0"),
	Elder = Color3.fromHex("#6E8212"),
	Genesis = Color3.fromHex("#D8606A"),
	Apex = Color3.fromHex("#00A88A"),
	Encore = Color3.fromHex("#A8861E"),
	Afterglow = Color3.fromHex("#6A4C93"),
	Epilogue = Color3.fromHex("#0077B6"),
	Evermore = Color3.fromHex("#13786C"),
	Omega = Color3.fromHex("#8A6AA8"),
}

local function tagColor(rarityId: string): Color3
	rarityId = lookOf(rarityId)
	return TAG_COLOR[rarityId] or Forge.rarityColor(rarityId)
end

function Forge.styleRarityTag(tag: GuiObject, rarityId: string)
	local color = tagColor(rarityId)
	local label = tag:FindFirstChild("Label")
	if label and label:IsA("TextLabel") then
		label.Text = rarityId
		label.TextStrokeColor3 = color:Lerp(Color3.new(0, 0, 0), 0.6)
	end
	local fill = tag:FindFirstChild("Fill")
	if fill and fill:IsA("UIGradient") then
		fill.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, color:Lerp(Color3.new(1, 1, 1), 0.22)),
			ColorSequenceKeypoint.new(0.55, color),
			ColorSequenceKeypoint.new(1, color:Lerp(Color3.new(0, 0, 0), 0.18)),
		})
	end
end

-- The pill is a frame carrying the gradient, with the word on a label of its
-- own: a UIGradient tints its parent's text too, and would wash it out.
function Forge.rarityTag(props: { [string]: any }, rarityId: string): Frame
	local tag = UI.new("Frame", {
		Name = "RarityTag",
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
	}, {
		UI.new("UICorner", { CornerRadius = UDim.new(1, 0) }),
		UI.new("UIGradient", { Name = "Fill", Rotation = 90 }),
	}) :: Frame
	local pad = UI.new("UIPadding", { Parent = tag }) :: UIPadding
	local label = UI.new("TextLabel", {
		Name = "Label",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		BackgroundTransparency = 1,
		FontFace = Forge.Fonts.title,
		TextColor3 = Color3.new(1, 1, 1),
		TextStrokeTransparency = 0.35,
		TextScaled = false,
		TextSize = 14,
		Text = rarityId,
		Parent = tag,
	}) :: TextLabel
	for key, value in props do
		if key ~= "Parent" then
			(tag :: any)[key] = value
		end
	end
	-- lettering and the ends' room follow the tag's height
	local function fit()
		local h = tag.AbsoluteSize.Y
		if h > 0 then
			label.TextSize = math.max(8, math.floor(h * 0.66))
			pad.PaddingLeft = UDim.new(0, math.floor(h * 0.55))
			pad.PaddingRight = UDim.new(0, math.floor(h * 0.55))
		end
	end
	tag:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	Forge.styleRarityTag(tag, rarityId)
	tag.Parent = props.Parent
	fit()
	return tag
end

-- The mockups' NEW! ribbon: a red banner tipped over a card's corner, its
-- left end folded back behind it, white lettering with a dark outline.
function Forge.ribbon(props: { [string]: any }, text: string, color: Color3?): Frame
	local red = color or Color3.fromHex("#E8443A")
	local holder = UI.new("Frame", { Name = "Ribbon", BackgroundTransparency = 1 }) :: Frame
	for key, value in props do
		if key ~= "Parent" then
			(holder :: any)[key] = value
		end
	end
	local z = holder.ZIndex
	-- the fold: a dark square half under the banner's lower left end
	UI.new("Frame", {
		Name = "Fold",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.035, 0.86),
		Size = UDim2.fromScale(0.42, 0.42),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Rotation = 45,
		BackgroundColor3 = red:Lerp(Color3.new(0, 0, 0), 0.5),
		BorderSizePixel = 0,
		ZIndex = z,
		Parent = holder,
	}, { UI.cornerPx(2) })
	local body = UI.new("Frame", {
		Name = "Body",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = z + 1,
		Parent = holder,
	}, {
		UI.cornerPx(4),
		UI.new("UIGradient", {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, red:Lerp(Color3.new(1, 1, 1), 0.18)),
				ColorSequenceKeypoint.new(0.5, red),
				ColorSequenceKeypoint.new(1, red:Lerp(Color3.new(0, 0, 0), 0.22)),
			}),
			Rotation = 90,
		}),
		UI.new("UIStroke", {
			Color = red:Lerp(Color3.new(0, 0, 0), 0.62),
			Thickness = 2,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		}),
	})
	-- a thin light line along the top edge
	UI.new("Frame", {
		Name = "Shine",
		Position = UDim2.fromScale(0.04, 0.08),
		Size = UDim2.new(0.92, 0, 0, 2),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.55,
		BorderSizePixel = 0,
		ZIndex = z + 2,
		Parent = body,
	}, { UI.corner(1) })
	Forge.fancyText({
		Name = "Label",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromScale(0.84, 0.78),
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = text,
		ZIndex = z + 3,
		Parent = holder,
	}, {
		fill = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromHex("#FFF1E6")),
		outline = Color3.fromHex("#4A0F0A"),
		shadow = Color3.fromHex("#2A0705"),
		outlineScale = 0.1,
		shadowOffset = Vector2.new(0, 0.06),
	})
	holder.Parent = props.Parent
	return holder
end

---------------------------------------------------------------------------
-- Words for things
---------------------------------------------------------------------------
function Forge.rarityColor(rarityId: string): Color3
	local rarity = Config.RARITY_BY_ID[rarityId]
	return if rarity then Color3.fromHex(rarity.color) else C.cream
end

-- "+12%" / "-5%" for a multiplier around 1.
function Forge.delta(mult: number): string
	local pct = math.floor((mult - 1) * 100 + 0.5)
	return if pct >= 0 then `+{pct}%` else `{pct}%`
end

export type Attribute = { icon: string, label: string, value: string }

-- A hammer's stats the way the details panel lists them (the reference's
-- Power, Luck and Combo Gain). Luck is the bench's on every nail while the
-- hammer is equipped.
function Forge.attributes(stats: Types.HammerStats): { Attribute }
	return {
		{
			icon = "impact",
			label = "Power",
			value = `+{Format.number(stats.power, stats.powerDecades)}`,
		},
		{ icon = "clover", label = "Luck", value = Format.times(stats.luck, stats.luckDecades) },
		{
			icon = "sparkle",
			label = "Combo Gain",
			value = `+{math.floor(stats.comboGain * 100 + 0.5)}%`,
		},
	}
end

-- Transparency from the middle of a glow out to its rim: a smooth,
-- roughly Gaussian falloff (radial and elliptical gradients use it).
local function softFalloff(peak: number): NumberSequence
	local points = {}
	for i = 0, 10 do
		local r = i / 10
		local strength = math.exp(-4.5 * r * r) * (1 - r ^ 6)
		table.insert(points, NumberSequenceKeypoint.new(r, 1 - (1 - peak) * strength))
	end
	return NumberSequence.new(points)
end
Forge.softFalloff = softFalloff

-- The radiant glow behind a hero image (the mockup's golden hammer): a
-- sunburst of soft rays, a soft round glow and a pale hot core, all real
-- gradients (elliptical for the rays, radial for the rest), with no
-- sparkles round it. Returns the rays and the glow, to recolour; `zIndex`
-- places it all.
function Forge.glow(parent: GuiObject, color: Color3, zIndex: number?): { Frame }
	local z = zIndex or parent.ZIndex
	local shapes = {}
	for i = 1, 12 do
		local ray = UI.new("Frame", {
			Name = `Ray{i}`,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(if i % 2 == 0 then 1.35 else 1.05, 0.08),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			Rotation = (i - 1) * 15 + 7,
			BackgroundColor3 = color,
			BorderSizePixel = 0,
			ZIndex = z,
			Parent = parent,
		}, {
			UI.new("UIGradient", {
				Type = Enum.GradientType.Elliptical,
				Transparency = softFalloff(if i % 2 == 0 then 0.45 else 0.55),
			}),
		}) :: Frame
		table.insert(shapes, ray)
	end
	local halo = UI.new("Frame", {
		Name = "Glow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1.15, 1.15),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		ZIndex = z,
		Parent = parent,
	}, {
		UI.new("UIGradient", { Type = Enum.GradientType.Radial, Transparency = softFalloff(0.3) }),
	}) :: Frame
	table.insert(shapes, halo)
	UI.new("Frame", {
		Name = "Core",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.5, 0.5),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = Color3.fromHex("#FFF3C8"),
		BorderSizePixel = 0,
		ZIndex = z,
		Parent = parent,
	}, {
		UI.new("UIGradient", { Type = Enum.GradientType.Radial, Transparency = softFalloff(0.45) }),
	})
	return shapes
end

---------------------------------------------------------------------------
-- 3D icons
---------------------------------------------------------------------------
-- A hammer shown in a ViewportFrame, and the looks it wears. A newer hammer
-- waits unseen (`waiting`) until its looks are in, or until `waitUntil`,
-- the one before it staying (request: "the hammer is white for awhile when
-- switching materials").
export type Shown = {
	key: string,
	viewport: ViewportFrame,
	preview: HammerModel.Preview,
	looks: { TexturePreload.Look },
	waiting: Shown?,
	waitUntil: number,
}

-- seconds a new preview waits for its paint before it shows all the same
local PREVIEW_WAIT = 5

local function shownKey(hammer: HammerData): string
	return hammer.id .. "#" .. HammerModel.key(Hammers.template(hammer).id, Hammers.size(hammer))
end

-- A ViewportFrame showing `hammer`, held to `aspect`, not parented yet.
local function makeShown(hammer: HammerData, aspect: number, props: { [string]: any }): Shown
	local viewport, preview = HammerModel.preview(hammer, aspect)
	UI.new("UIAspectRatioConstraint", { AspectRatio = aspect, Parent = viewport })
	for key, value in props do
		if key ~= "Parent" then
			(viewport :: any)[key] = value
		end
	end
	return {
		key = shownKey(hammer),
		viewport = viewport,
		preview = preview,
		looks = TexturePreload.looksOf(preview.built.parts),
		waiting = nil,
		waitUntil = 0,
	}
end

-- A ViewportFrame showing `hammer`, held to `aspect` (width / height).
function Forge.showHammer(hammer: HammerData, aspect: number, props: { [string]: any }): Shown
	local shown = makeShown(hammer, aspect, props)
	shown.viewport.Parent = props.Parent
	return shown
end

-- Shows `fresh` in `current`'s place (`current` keeps being the handle).
local function swapIn(current: Shown, fresh: Shown)
	local parent = current.viewport.Parent
	current.viewport:Destroy()
	fresh.viewport.Parent = parent
	current.key = fresh.key
	current.viewport = fresh.viewport
	current.preview = fresh.preview
	current.looks = fresh.looks
	current.waiting = nil
end

local function dropWaiting(current: Shown)
	local waiting = current.waiting
	if waiting then
		waiting.viewport:Destroy()
		current.waiting = nil
	end
end

-- A ViewportFrame showing only `slot`'s piece of `hammer` (the Hammer page's
-- pictures of its three parts), held to `aspect` (width / height).
function Forge.showPart(
	hammer: HammerData,
	slot: string,
	aspect: number,
	props: { [string]: any }
): ViewportFrame
	local viewport = HammerModel.partPreview(hammer, slot, aspect)
	UI.new("UIAspectRatioConstraint", { AspectRatio = aspect, Parent = viewport })
	for key, value in props do
		(viewport :: any)[key] = value
	end
	return viewport
end

-- Keeps `current` if it still shows `hammer`, else replaces it: at once
-- if the new hammer's looks are in, else once they are (Forge.turn).
function Forge.reshow(
	current: Shown?,
	hammer: HammerData,
	aspect: number,
	props: { [string]: any }
): Shown
	if not current then
		return Forge.showHammer(hammer, aspect, props)
	end
	if props.Parent then
		current.viewport.Parent = props.Parent
	end
	local key = shownKey(hammer)
	if current.key == key then
		dropWaiting(current) -- back to the hammer still shown
		return current
	end
	local waiting = current.waiting
	if waiting and waiting.key == key then
		return current
	end
	dropWaiting(current)
	local fresh = makeShown(hammer, aspect, props)
	if TexturePreload.looksIn(fresh.looks) then
		swapIn(current, fresh)
	else
		current.waiting = fresh
		current.waitUntil = os.clock() + PREVIEW_WAIT
	end
	return current
end

-- Swings a preview gently back and forth.
function Forge.turn(shown: Shown?, visible: boolean, t: number, rate: number, swing: number)
	local waiting = shown and shown.waiting
	if
		shown
		and waiting
		and (os.clock() >= shown.waitUntil or TexturePreload.looksIn(waiting.looks))
	then
		swapIn(shown, waiting)
	end
	if shown and visible and shown.viewport.Parent then
		HammerModel.animate(shown.preview, t, math.sin(t * rate) * swing)
	end
end

---------------------------------------------------------------------------
-- Material cubes
---------------------------------------------------------------------------
-- Each material as a rounded cube in its own cube maps (Shared.CubeSkin:
-- each face its own square of the material's slab, the details centred, the
-- edges worn), seen from above its front right corner (request: "For
-- materials in uis like hammer and material tabs, show them as bevelled
-- cubes instead of slabs").
local CUBE_SIDE = 2
local CUBE_VIEW = CFrame.Angles(0, math.rad(38), 0) * CFrame.Angles(math.rad(-30), 0, 0)
local CUBE_FOV = 22

local function cubeModel(material: Types.MaterialDef): Model
	local model = Instance.new("Model")
	model.Name = "Cube"
	-- the painted mesh where it's loaded
	local skin, offset = CubeSkin.make(material.id, CUBE_SIDE)
	if skin then
		skin.CFrame = offset
		skin.Parent = model
		return model
	end
	-- else a plain cube in the material's colour and Roblox material
	local look = BlockLooks.look(material)
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Size = Vector3.one * CUBE_SIDE
	part.CFrame = CFrame.identity
	part.Material = BlockLooks.materialEnum(look.material)
	part.Color = look.color
	part.Reflectance = look.reflectance
	part.Parent = model
	return model
end

-- Points `camera` along CUBE_VIEW at a box of `size` round the origin, close
-- enough that the box fills a frame of `aspect` (width / height).
local function frameBox(camera: Camera, size: Vector3, aspect: number)
	local right, up, look = CUBE_VIEW.RightVector, CUBE_VIEW.UpVector, CUBE_VIEW.LookVector
	local minX, maxX, minY, maxY, near = math.huge, -math.huge, math.huge, -math.huge, -math.huge
	for _, sx in { -1, 1 } do
		for _, sy in { -1, 1 } do
			for _, sz in { -1, 1 } do
				local corner = Vector3.new(sx * size.X, sy * size.Y, sz * size.Z) / 2
				local x, y = corner:Dot(right), corner:Dot(up)
				minX, maxX = math.min(minX, x), math.max(maxX, x)
				minY, maxY = math.min(minY, y), math.max(maxY, y)
				near = math.max(near, -corner:Dot(look))
			end
		end
	end
	local tanHalf = math.tan(math.rad(CUBE_FOV / 2))
	local halfW, halfH = (maxX - minX) / 2, (maxY - minY) / 2
	local distance = math.max(halfH / tanHalf, halfW / (tanHalf * math.max(aspect, 0.1))) * 1.1
		+ near
	local center = right * (minX + maxX) / 2 + up * (minY + maxY) / 2
	camera.FieldOfView = CUBE_FOV
	camera.CFrame = CUBE_VIEW + (center - look * distance)
end

-- A ViewportFrame showing `material`'s cube, held to `aspect` (width /
-- height), in the box `props` describes.
function Forge.showCube(
	material: Types.MaterialDef,
	aspect: number,
	props: { [string]: any }
): ViewportFrame
	local viewport = Instance.new("ViewportFrame")
	viewport.Name = "Cube"
	viewport.BackgroundTransparency = 1
	viewport.Ambient = Color3.fromRGB(150, 140, 134)
	viewport.LightColor = Color3.fromRGB(255, 243, 226)
	viewport.LightDirection = Vector3.new(-0.45, -1, -0.6)
	local camera = Instance.new("Camera")
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	frameBox(camera, Vector3.one * CUBE_SIDE, aspect)
	cubeModel(material).Parent = viewport
	UI.new("UIAspectRatioConstraint", { AspectRatio = aspect, Parent = viewport })
	for key, value in props do
		if key ~= "Parent" then
			(viewport :: any)[key] = value
		end
	end
	viewport.Parent = props.Parent
	return viewport
end

-- The red "!" that says something new waits behind a tab or a pill,
-- `share` of `parent`'s height across, its middle at `at`; hidden until its
-- owner shows it.
function Forge.dot(parent: GuiObject, at: UDim2, share: number): Frame
	local frame = UI.new("Frame", {
		Name = "Badge",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = at,
		Size = UDim2.fromScale(share, share),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = Color3.fromHex("#E23B3B"),
		Visible = false,
		ZIndex = 8,
		Parent = parent,
	}, { UI.corner(1), UI.stroke(Color3.new(1, 1, 1), 2, 0), UI.new("UIScale") }) :: Frame
	Forge.text({
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.display,
		Text = "!",
		ZIndex = 9,
		Parent = frame,
	})
	return frame
end

-- The picture of an augment token or an augment (by id: Config.EVERY_TOKEN,
-- Config.EVERY_AUGMENT), a cell of the sheets drawn for them
-- (Shared.TokenAsset.pictures), in the box `props` describes. `showPicture`
-- changes which one it shows.
function Forge.showPicture(label: ImageLabel, id: string)
	local sheet = TokenAsset.pictures
	local n = table.find(sheet.order, id)
	label.Visible = n ~= nil
	if n then
		local cells = sheet.side * sheet.side
		local at = (n - 1) % cells
		label.Image = sheet.images[(n - 1) // cells + 1]
		label.ImageRectOffset = Vector2.new(at % sheet.side, at // sheet.side) * sheet.cell
	end
end

function Forge.picture(id: string, props: { [string]: any }): ImageLabel
	local sheet = TokenAsset.pictures
	local label = Instance.new("ImageLabel")
	label.Name = "Picture"
	label.BackgroundTransparency = 1
	label.ImageRectSize = Vector2.one * sheet.cell
	label.ScaleType = Enum.ScaleType.Fit
	for key, value in props do
		if key ~= "Parent" then
			(label :: any)[key] = value
		end
	end
	Forge.showPicture(label, id)
	label.Parent = props.Parent
	return label
end

-- Each turning cube's own resting place (a turn mid-way must not become
-- its rest).
local cubeRest: { [Model]: CFrame } = setmetatable({}, { __mode = "k" }) :: any

-- One eased turn of the cube in `holder` (a Kit.slab box) about its
-- upright, as a card it sits on comes under the mouse (the mockups' M3c;
-- request: "Polish everything even further, with more flavour to it").
function Forge.turnCube(holder: Instance)
	local view = holder:FindFirstChild("Cube")
	local found = if view then view:FindFirstChild("Cube") else nil
	if not (view and found and found:IsA("Model")) then
		return
	end
	local model: Model = found
	local rest = cubeRest[model]
	if not rest then
		rest = model:GetPivot()
		cubeRest[model] = rest
	end
	Motion.spin(view, function(angle: number)
		if model.Parent then
			model:PivotTo(rest * CFrame.Angles(0, angle, 0))
		end
	end, 1.2)
end

-- Grid cells sized in pixels to fit `columns` across `frame` (scale sizes
-- inside an auto-sized canvas would feed back into the canvas).
function Forge.fitGrid(
	frame: GuiObject,
	layout: UIGridLayout,
	columns: number,
	aspect: number,
	pad: number
)
	local function size()
		local width = frame.AbsoluteSize.X - 12 -- room for the scroll bar
		local cell = math.max(40, math.floor((width - pad * (columns - 1)) / columns))
		layout.CellSize = UDim2.fromOffset(cell, math.floor(cell / aspect))
	end
	frame:GetPropertyChangedSignal("AbsoluteSize"):Connect(size)
	size()
end

---------------------------------------------------------------------------
-- The menus' look, after the UI references: dark brown panels with a
-- glowing gold rim, round lettering with dark outlines, gold pills and
-- the flat icons cut out of the references (Icons). Layouts are measured
-- in pixels on the 1672 x 941 reference screens: Forge.at turns a box
-- measured there into Scale sizes, and strokes, corners and glows (which
-- Roblox sizes in pixels) follow the screen through Forge.setScale.
---------------------------------------------------------------------------
Forge.REF = Vector2.new(1672, 941)

-- The rounded lettering of the references (titles, labels, numbers) and a
-- softer face for subtitles and descriptions.
Forge.Fonts.round = Font.new("rbxasset://fonts/families/FredokaOne.json", Enum.FontWeight.Regular)
Forge.Fonts.soft = Font.new("rbxasset://fonts/families/Nunito.json", Enum.FontWeight.Bold)
Forge.Fonts.softHeavy = Font.new("rbxasset://fonts/families/Nunito.json", Enum.FontWeight.ExtraBold)

Forge.REF_C = {
	cream = Color3.fromHex("#FFF8EE"),
	sub = Color3.fromHex("#F0E2D6"),
	muted = Color3.fromHex("#C8B4AC"),
	gold = Color3.fromHex("#FFD24A"),
	goldText = Color3.fromHex("#FFD040"),
	coinText = Color3.fromHex("#F8E46A"),
	outline = Color3.fromHex("#22140C"),
	shadow = Color3.fromHex("#140B07"),
	goldOutline = Color3.fromHex("#4A2A06"),
	panelTop = Color3.fromHex("#33201F"),
	panelBottom = Color3.fromHex("#291B1A"),
	rim = Color3.fromHex("#B8784C"),
}
local RC = Forge.REF_C

export type Rect = { x0: number, y0: number, x1: number, y1: number }

function Forge.rect(x0: number, y0: number, x1: number, y1: number): Rect
	return { x0 = x0, y0 = y0, x1 = x1, y1 = y1 }
end

-- The whole reference screen.
Forge.SCREEN = Forge.rect(0, 0, 1672, 941)

-- The menu's sidebar down the left edge (Menu), in reference pixels on a
-- screen 941 high: its margin from the edge (none: its tabs are joined to
-- the edge) and how wide a tab showing its word is. The pages stand right
-- of it, and the HUD keeps its top-left lines clear of it.
Forge.SIDEBAR_MARGIN = 0
Forge.SIDEBAR_WIDTH = 226
-- The pages' stage (Menu) is centred on this height of the reference
-- screen, so its middle sits above the bottom-edge chips.
Forge.CONTENT_BOTTOM = 834

-- Where the sidebar ends, in pixels from the left, on a screen this high.
function Forge.sidebarRight(screenHeight: number): number
	return (Forge.SIDEBAR_MARGIN + Forge.SIDEBAR_WIDTH) * screenHeight / Forge.SCREEN.y1
end

-- Position and Size for the reference box (x0, y0)-(x1, y1), inside a
-- parent that covers the reference box `parent`.
function Forge.at(parent: Rect, x0: number, y0: number, x1: number, y1: number): (UDim2, UDim2)
	local w, h = parent.x1 - parent.x0, parent.y1 - parent.y0
	return UDim2.fromScale((x0 - parent.x0) / w, (y0 - parent.y0) / h),
		UDim2.fromScale((x1 - x0) / w, (y1 - y0) / h)
end

-- Props placing a GUI at a reference box (merged into `props`).
function Forge.box(
	parent: Rect,
	x0: number,
	y0: number,
	x1: number,
	y1: number,
	props: { [string]: any }?
): { [string]: any }
	local out: { [string]: any } = if props then table.clone(props) else {}
	out.Position, out.Size = Forge.at(parent, x0, y0, x1, y1)
	return out
end

-- Pixel sizes that follow the screen: reference pixels times Forge.k (the
-- screen's height over the reference's). Weak keys: destroyed ones drop out.
Forge.k = 1
-- The smallest lettering, in points, however small the screen. A phone
-- draws the menus at about 0.4 of a computer's size, which took their
-- small lines down to 7 pt (request: "Fix all 3", the first being menu
-- text too small on phones). 11 pt is Apple's smallest recommended size
-- (a call). Lines on a computer are bigger than this already.
Forge.TEXT_FLOOR = 11
-- Forge.k as a function, for Client.Skin
function Forge.scale(): number
	return Forge.k
end
local scaledStrokes: { [UIStroke]: number } = setmetatable({}, { __mode = "k" }) :: any
local scaledCorners: { [UICorner]: number } = setmetatable({}, { __mode = "k" }) :: any
local scaledRings: { [GuiObject]: number } = setmetatable({}, { __mode = "k" }) :: any
local scaledShifts: { [GuiObject]: Vector2 } = setmetatable({}, { __mode = "k" }) :: any
local scaledCaps: { [UITextSizeConstraint]: number } = setmetatable({}, { __mode = "k" }) :: any
local scaledSlices: { [ImageLabel]: number } = setmetatable({}, { __mode = "k" }) :: any
local scaledSizes: { [TextLabel]: { size: number, min: number } } = setmetatable(
	{},
	{ __mode = "k" }
) :: any

-- A label from Forge.textSize at its size, a pixel smaller at a time while
-- its text does not fit, down to its floor.
local function fitText(label: TextLabel)
	local want = scaledSizes[label]
	if not want then
		return
	end
	local floor = math.max(Forge.TEXT_FLOOR, math.floor(want.min * Forge.k))
	label.TextSize = math.max(floor, math.floor(want.size * Forge.k))
	while not label.TextFits and label.TextSize > floor do
		label.TextSize -= 1
	end
end

local function ringSize(frame: GuiObject, gap: number)
	local px = 2 * gap * Forge.k
	frame.Size = UDim2.new(1, px, 1, px)
end

-- Sets the screen scale and resizes every scaled stroke, corner and glow.
function Forge.setScale(k: number)
	if math.abs(k - Forge.k) < 1e-3 then
		return
	end
	Forge.k = k
	for stroke, base in scaledStrokes do
		stroke.Thickness = base * k
	end
	for corner, base in scaledCorners do
		corner.CornerRadius = UDim.new(0, base * k)
	end
	for ring, gap in scaledRings do
		ringSize(ring, gap)
	end
	for gui, shift in scaledShifts do
		gui.Position = UDim2.fromOffset(shift.X * k, shift.Y * k)
	end
	for image, ratio in scaledSlices do
		image.SliceScale = ratio * k
	end
	for cap, size in scaledCaps do
		cap.MaxTextSize = math.max(Forge.TEXT_FLOOR, math.floor(size * k))
	end
	for label in scaledSizes do
		fitText(label)
	end
end

-- Caps a scaled label's lettering at `size` reference pixels, so a short
-- line in a box made for several reads at the size the longer ones do.
function Forge.textCap(label: TextLabel, size: number): UITextSizeConstraint
	local cap = UI.new("UITextSizeConstraint", {
		MaxTextSize = math.max(Forge.TEXT_FLOOR, math.floor(size * Forge.k)),
		MinTextSize = Forge.TEXT_FLOOR,
		Parent = label,
	}) :: UITextSizeConstraint
	scaledCaps[cap] = size
	return cap
end

-- The floor a fitted label's size constraint holds it at (its own minimum
-- if that was higher), for when wrapOk lets it go and takes it back.
local floorMins: { [UITextSizeConstraint]: number } = setmetatable({}, { __mode = "k" }) :: any
local wrapWatched: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local wrapQueued: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local wrapRounds: { [Instance]: number } = setmetatable({}, { __mode = "k" }) :: any
local wrapHeights: { [string]: number } = {}
local wrapHeightCount = 0

-- How tall `content` comes out at `size` in `font`, wrapped to `width`
-- pixels (remembered; a guess if TextService can't say).
local function wrappedHeight(content: string, font: Font, size: number, width: number): number
	local key = `{font.Family}|{font.Weight.Value}|{font.Style.Value}|{size}|{width}|{content}`
	local known = wrapHeights[key]
	if known then
		return known
	end
	local params = Instance.new("GetTextBoundsParams")
	params.Text = content
	params.Font = font
	params.Size = size
	params.Width = width
	local ok, bounds = pcall(function()
		return TextService:GetTextBoundsAsync(params)
	end)
	local height = if ok and bounds.Y > 0
		then bounds.Y
		else math.ceil((utf8.len(content) or #content) * size * 0.6 / math.max(width, 1)) * size
	if wrapHeightCount > 4000 then
		table.clear(wrapHeights)
		wrapHeightCount = 0
	end
	wrapHeights[key] = height
	wrapHeightCount += 1
	return height
end

-- A fitted label held at the floor whose line is longer than its box at
-- that size wraps, and Roblox leaves out every line after the first that
-- runs past the box's foot: a phone showed "LUCK" without its value and
-- AUTO's "up to 1 in" without the number (request: "Luck dosent show on
-- mobile, and the auto threshold dosent either, it just says "1 in"").
-- So while the floor would cut a line, it steps aside and Roblox draws
-- the text smaller and whole; where the text fits at the floor, it holds.
local function wrapOk(text: TextLabel)
	wrapQueued[text] = nil
	local round = (wrapRounds[text] or 0) + 1
	wrapRounds[text] = round
	local cap = text:FindFirstChildOfClass("UITextSizeConstraint")
	local floor = if cap then floorMins[cap] else nil
	if not (cap and floor and text.TextScaled) then
		return
	end
	local box = text.AbsoluteSize
	local padding = text:FindFirstChildOfClass("UIPadding")
	local width, height = box.X, box.Y
	if padding then
		width -= padding.PaddingLeft.Scale * box.X + padding.PaddingLeft.Offset
		width -= padding.PaddingRight.Scale * box.X + padding.PaddingRight.Offset
		height -= padding.PaddingTop.Scale * box.Y + padding.PaddingTop.Offset
		height -= padding.PaddingBottom.Scale * box.Y + padding.PaddingBottom.Offset
	end
	local content = text.ContentText
	if width <= 0 or height <= 0 or content == "" then
		return -- not laid out yet, or nothing to cut
	end
	local needed = wrappedHeight(content, text.FontFace, floor, math.floor(width))
	if wrapRounds[text] ~= round or not cap.Parent then
		return -- the text or box changed while it measured: a later round decides
	end
	-- lines at the floor, against the lines its box holds (the first always shows)
	local lineHeight = floor * math.max(text.LineHeight, 0.5)
	local lines = math.max(1, math.floor(needed / floor + 0.5))
	local room = math.max(1, math.floor(height / lineHeight + 0.01))
	cap.MinTextSize = if lines > room then 1 else floor
end

-- wrapOk once the text or box settles: at once for new text, a moment
-- later for a box that's still moving (a card's hover lift).
local function queueWrap(text: TextLabel, wait: number)
	if wrapQueued[text] then
		return
	end
	wrapQueued[text] = true
	if wait > 0 then
		task.delay(wait, wrapOk, text)
	else
		task.defer(wrapOk, text)
	end
end

local function watchWrap(text: TextLabel)
	queueWrap(text, 0)
	if wrapWatched[text] then
		return
	end
	wrapWatched[text] = true
	text:GetPropertyChangedSignal("Text"):Connect(function()
		queueWrap(text, 0)
	end)
	text:GetPropertyChangedSignal("FontFace"):Connect(function()
		queueWrap(text, 0)
	end)
	text:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		queueWrap(text, 0.1)
	end)
end

-- Holds one text object's lettering at Forge.TEXT_FLOOR or above: a
-- fitted one (TextScaled) through its size constraint, where that cuts no
-- line (wrapOk), one of a set size through that size.
local function floorOne(object: Instance)
	if not (object:IsA("TextLabel") or object:IsA("TextButton") or object:IsA("TextBox")) then
		return
	end
	local text = object :: TextLabel
	local floor = Forge.TEXT_FLOOR
	if text.TextScaled then
		local cap = text:FindFirstChildOfClass("UITextSizeConstraint")
		if cap then
			floorMins[cap] = math.max(floorMins[cap] or cap.MinTextSize, floor)
			cap.MinTextSize = floorMins[cap]
			cap.MaxTextSize = math.max(cap.MaxTextSize, floor)
		else
			cap = UI.new(
				"UITextSizeConstraint",
				{ MinTextSize = floor, MaxTextSize = 100, Parent = text }
			) :: UITextSizeConstraint
			floorMins[cap] = floor
		end
		watchWrap(text)
	elseif text.TextSize < floor then
		text.TextSize = floor
	end
end

local floored: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any

-- floorOne, and again whenever its set size is changed.
local function watchFloor(object: Instance)
	floorOne(object)
	if floored[object] then
		return
	end
	if object:IsA("TextLabel") or object:IsA("TextButton") or object:IsA("TextBox") then
		floored[object] = true
		object:GetPropertyChangedSignal("TextSize"):Connect(function()
			if not object.TextScaled and object.TextSize < Forge.TEXT_FLOOR then
				object.TextSize = Forge.TEXT_FLOOR
			end
		end)
	end
end

-- Holds all the lettering under `root` at Forge.TEXT_FLOOR or above, and
-- whatever is added under it later (cards a list makes, lines a page
-- writes).
function Forge.floorText(root: Instance)
	for _, object in root:GetDescendants() do
		watchFloor(object)
	end
	root.DescendantAdded:Connect(function(object)
		-- once whoever made it has given it its own size constraint
		task.defer(watchFloor, object)
	end)
end

-- Sets a label's lettering to `size` reference pixels, following the
-- screen, smaller only as far as its text needs to fit its box, and never
-- below `min` (default: six tenths of `size`): for sentences that wrap (a
-- material's description), where Roblox's own fitting can shrink a short one
-- far below the box's size. Fitted again when the text, the box or the
-- screen's scale changes.
function Forge.textSize(label: TextLabel, size: number, min: number?)
	label.TextScaled = false
	local first = scaledSizes[label] == nil
	scaledSizes[label] = { size = size, min = min or math.floor(size * 0.6) }
	fitText(label)
	if first then
		label:GetPropertyChangedSignal("Text"):Connect(function()
			fitText(label)
		end)
		label:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			fitText(label)
		end)
	end
end

-- A nine-slice image whose corners are `corner` reference pixels on screen,
-- following its size; `native` is the corner's size in the image's own
-- pixels.
function Forge.slice(image: ImageLabel, corner: number, native: number)
	scaledSlices[image] = corner / native
	image.SliceScale = corner / native * Forge.k
end

-- Sets a scaled stroke's thickness, in reference pixels.
function Forge.restroke(stroke: UIStroke, thickness: number)
	scaledStrokes[stroke] = thickness
	stroke.Thickness = thickness * Forge.k
end

-- A frame filling `frame` but `gap` reference pixels in from its edge, with
-- corners of `radius`.
function Forge.inside(frame: GuiObject, gap: number, radius: number): Frame
	local f = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = frame.ZIndex,
		Parent = frame,
	}) :: Frame
	scaledRings[f] = -gap
	ringSize(f, -gap)
	Forge.corner(f, radius)
	return f
end

-- Moves `gui` (a full-size layer) `x`, `y` reference pixels off its place.
function Forge.shift(gui: GuiObject, x: number, y: number)
	scaledShifts[gui] = Vector2.new(x, y)
	gui.Position = UDim2.fromOffset(x * Forge.k, y * Forge.k)
end

-- A UIStroke `thickness` reference pixels thick. On text (`text`), it
-- outlines the lettering; otherwise it runs round the border.
function Forge.stroke(
	parent: Instance,
	color: Color3,
	thickness: number,
	transparency: number?,
	text: boolean?
): UIStroke
	local stroke = UI.new("UIStroke", {
		Color = color,
		Thickness = thickness * Forge.k,
		Transparency = transparency or 0,
		LineJoinMode = Enum.LineJoinMode.Round,
		ApplyStrokeMode = if text
			then Enum.ApplyStrokeMode.Contextual
			else Enum.ApplyStrokeMode.Border,
		Parent = parent,
	}) :: UIStroke
	scaledStrokes[stroke] = thickness
	return stroke
end

-- A UICorner of `radius` reference pixels.
function Forge.corner(parent: Instance, radius: number): UICorner
	local corner = UI.new(
		"UICorner",
		{ CornerRadius = UDim.new(0, radius * Forge.k), Parent = parent }
	) :: UICorner
	scaledCorners[corner] = radius
	return corner
end

-- A soft glow just outside `frame`'s edge: `width` one-pixel rings, each
-- fainter than the last, starting at `strength` (0..1). Returns its holder.
function Forge.halo(
	frame: GuiObject,
	color: Color3,
	width: number,
	strength: number,
	radius: number
): Frame
	local holder = UI.new("Frame", {
		Name = "Halo",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = frame.ZIndex,
		Parent = frame,
	}) :: Frame
	for gap = 1, width do
		local t = (gap - 1) / math.max(1, width - 1)
		local ring = UI.new("Frame", {
			Name = `Ring{gap}`,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			BackgroundTransparency = 1,
			ZIndex = frame.ZIndex,
			Parent = holder,
		}) :: Frame
		scaledRings[ring] = gap
		ringSize(ring, gap)
		Forge.corner(ring, radius + gap)
		Forge.stroke(ring, color, 1, 1 - strength * (1 - t) ^ 1.6)
	end
	return holder
end

-- Lettering: the round face, scaled to its box, cream with a dark outline
-- `outline` reference pixels thick (0 for none).
function Forge.label(props: { [string]: any }, outline: number?, outlineColor: Color3?): TextLabel
	local defaults: { [string]: any } = {
		BackgroundTransparency = 1,
		FontFace = Forge.Fonts.round,
		TextColor3 = RC.cream,
		TextScaled = true,
		TextStrokeTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
	}
	for key, value in props do
		if key ~= "Parent" then
			defaults[key] = value
		end
	end
	local label = UI.new("TextLabel", defaults) :: TextLabel
	local width = if outline == nil then 2 else outline
	if width > 0 then
		Forge.stroke(label, outlineColor or RC.outline, width, 0, true)
	end
	label.Parent = props.Parent
	return label
end

-- Display lettering in layers, like the references' titles and big
-- numbers: a dark shadow `shadow` reference pixels down, optionally a
-- coloured extrusion (`extrude`, `depth` pixels down) and on top the
-- lettering in the `fill` gradient, all outlined `outline` pixels thick.
-- The layers sit in a holder that takes the placement props; set Text on the
-- returned label and the other layers follow.
local DISPLAY_ZOOM = 3
export type DisplayStyle = {
	fill: ColorSequence?,
	outline: number,
	outlineColor: Color3?,
	extrude: Color3?,
	depth: number?,
	shadow: number?,
	shadowTransparency: number?,
}

function Forge.display(props: { [string]: any }, style: DisplayStyle): TextLabel
	local holderProps: { [string]: any } = { Name = "Display", BackgroundTransparency = 1 }
	local textProps: { [string]: any } = { Size = UDim2.fromScale(1, 1) }
	for key, value in props do
		if HOLDER_PROPS[key] or key == "ZIndex" then
			holderProps[key] = value
		else
			textProps[key] = value
		end
	end
	local holder = UI.new("Frame", holderProps) :: Frame
	local z = holder.ZIndex
	-- Roblox scales text no bigger than 100 pixels: draw it at a third of
	-- the size and zoom it (its strokes and shifts zoom with it)
	local zoom = UI.new("Frame", {
		Name = "Zoom",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1 / DISPLAY_ZOOM, 1 / DISPLAY_ZOOM),
		BackgroundTransparency = 1,
		ZIndex = z,
		Parent = holder,
	}, { UI.new("UIScale", { Scale = DISPLAY_ZOOM }) }) :: Frame
	local outline = style.outline / DISPLAY_ZOOM
	local outlineColor = style.outlineColor or RC.outline
	local layers: { TextLabel } = {}
	local function layer(
		name: string,
		color: Color3,
		line: Color3,
		transparency: number,
		dy: number,
		zi: number
	)
		local p = table.clone(textProps)
		p.Name = name
		p.TextColor3 = color
		p.TextTransparency = transparency
		p.ZIndex = zi
		p.Parent = zoom
		local l = Forge.label(p, outline, line)
		local stroke = l:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Transparency = transparency
		end
		Forge.shift(l, 0, dy / DISPLAY_ZOOM)
		table.insert(layers, l)
	end
	if style.shadow and style.shadow > 0 then
		local t = style.shadowTransparency or 0.35
		layer("Shadow", RC.shadow, RC.shadow, t, style.shadow + (style.depth or 0), z)
	end
	if style.extrude then
		layer("Extrude", style.extrude, outlineColor, 0, style.depth or 4, z)
	end
	textProps.Name = "Text"
	textProps.ZIndex = z + 1
	textProps.TextColor3 = if style.fill then Color3.new(1, 1, 1) else textProps.TextColor3
	textProps.Parent = zoom
	local label = Forge.label(textProps, outline, outlineColor)
	if style.fill then
		UI.new("UIGradient", { Name = "Fill", Color = style.fill, Rotation = 90, Parent = label })
	end
	local function follow()
		for _, l in layers do
			l.Text = label.Text
		end
	end
	label:GetPropertyChangedSignal("Text"):Connect(follow)
	follow()
	return label
end

-- A big title: cream lettering with a dark outline over its dropped shadow.
function Forge.title(props: { [string]: any }, outline: number?, drop: number?): TextLabel
	return Forge.display(props, { outline = outline or 2.5, shadow = drop or 3 })
end

-- A gold rim's colour down the frame: near white along the top and the
-- bottom, warm gold down the sides.
Forge.RIM_PANEL = ColorSequence.new({
	kp(0, "#FFFCEB"),
	kp(0.03, "#FFE7B5"),
	kp(0.12, "#F2B577"),
	kp(0.5, "#DE935B"),
	kp(0.88, "#EDB070"),
	kp(0.97, "#FFE3A0"),
	kp(1, "#FFF4CF"),
})
-- the Training panels' brighter, oranger rim
Forge.RIM_HOT = ColorSequence.new({
	kp(0, "#FFFFF0"),
	kp(0.04, "#FFE4A8"),
	kp(0.14, "#FFB84E"),
	kp(0.86, "#FBAA3C"),
	kp(0.96, "#FEE07A"),
	kp(1, "#FFFBE6"),
})
Forge.RIM_BRIGHT = ColorSequence.new({
	kp(0, "#FFF6C8"),
	kp(0.5, "#FFD45A"),
	kp(1, "#FFE58A"),
})

-- The menus' soft dark box (Menu's backdrop) behind something on the
-- bench screen instead of a dark pill: the UiShadeRound image, a white disc
-- solid out to 40% of its radius and fading to nothing at its rim, drawn
-- nine-slice so its middle is evenly dark and only its edges fade. Its
-- solid middle reaches into the corners, so the box reads as a rounded
-- rectangle with a soft edge, not a blurred square (request: "Make the
-- featherboxes have rounded corners"; UiShade, which fades from its very
-- middle, still makes the menu's full-width box and the drop shadows). It goes inside `target`, under its other
-- children (whose own background should be clear), reaching `pad` of the
-- target's height past it on every side, fading out over `feather` of its
-- height from its rim, `strength` dark in its middle (0..1); it follows
-- the target's size. Roblox can't blur just part of the screen, so unlike
-- the menus' it has no blur behind it.
--
-- Every featherbox's fade is SHADE_BLUR (twice) as wide as its `feather`
-- alone would make it (request: "Make the featherbox blur radius
-- bigger"). The box stays the size `pad` gives it and the fade reaches
-- further in, so the soft edge starts closer to the middle (request:
-- "Still, make the featherboxes as big as they were, just start the
-- blurring closer to the center"). A fade can't be wider than half the
-- box, so a short box's top and bottom fade from its middle line.
Forge.SHADE_COLOR = Color3.fromHex("#0B0503")
local SHADE_NATIVE = 128 -- the fade's corner in UiShadeRound's own px
local SHADE_BLUR = 2
-- the bench screen's luck (Hud)
Forge.HUD_SHADE = { pad = 0.45, feather = 0.7, strength = 0.62 }

function Forge.shade(target: GuiObject, pad: number, feather: number, strength: number): ImageLabel
	local image = UI.new("ImageLabel", {
		Name = "Shade",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Image = TextureIds.UiShadeRound or TextureIds.UiShade or "",
		ImageColor3 = Forge.SHADE_COLOR,
		ImageTransparency = 1 - strength,
		ScaleType = Enum.ScaleType.Slice,
		-- selene: allow(undefined_variable) -- Roblox's Rect, missing from selene's std
		SliceCenter = Rect.new(127, 127, 129, 129),
		ZIndex = 0,
		Parent = target,
	}) :: ImageLabel
	local function fit()
		local size = target.AbsoluteSize
		local m = pad * size.Y
		local w, h = size.X + 2 * m, size.Y + 2 * m
		image.Size = UDim2.new(1, 2 * m, 1, 2 * m)
		-- the fade's corners can't be wider than half the box
		local corner = math.min(SHADE_BLUR * feather * size.Y, w / 2, h / 2)
		image.SliceScale = math.max(corner, 1) / SHADE_NATIVE
	end
	target:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	fit()
	return image
end

-- Gives `frame` a rim in `colors` (top to bottom), `thickness` reference
-- pixels thick. Returns the stroke.
function Forge.goldRim(frame: GuiObject, colors: ColorSequence, thickness: number): UIStroke
	local stroke = Forge.stroke(frame, Color3.new(1, 1, 1), thickness)
	stroke.Name = "Rim"
	UI.new("UIGradient", { Color = colors, Rotation = 90, Parent = stroke })
	return stroke
end

-- A warm light just inside `frame`'s edge: `width` one-pixel rings from
-- `from` pixels in, each fainter than the last.
function Forge.innerGlow(
	frame: GuiObject,
	color: Color3,
	width: number,
	strength: number,
	radius: number,
	from: number
): Frame
	local holder = UI.new("Frame", {
		Name = "InnerGlow",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = frame.ZIndex,
		Parent = frame,
	}) :: Frame
	for i = 1, width do
		local t = (i - 1) / math.max(1, width - 1)
		local gap = from + i
		local ring = UI.new("Frame", {
			Name = `Ring{i}`,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			BackgroundTransparency = 1,
			ZIndex = frame.ZIndex,
			Parent = holder,
		}) :: Frame
		scaledRings[ring] = -gap
		ringSize(ring, -gap)
		Forge.corner(ring, math.max(0, radius - gap))
		Forge.stroke(ring, color, 1, 1 - strength * (1 - t) ^ 1.4)
	end
	return holder
end

-- How a panel looks: its rim's colours and thickness, the glow inside it
-- (0 for none) and its fill, top to bottom.
export type PanelLook = {
	rim: ColorSequence?,
	rimWidth: number?,
	inner: number?,
	top: Color3?,
	bottom: Color3?,
}

-- The references' panel: dark brown, a little see-through, round corners,
-- a glowing gold rim and a faint warm glow inside and out.
function Forge.goldPanel(props: { [string]: any }, radius: number?, look: PanelLook?): Frame
	local r = radius or 26
	local l: PanelLook = look or {}
	local frame = UI.new("Frame", {
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
	}) :: Frame
	UI.new("UIGradient", {
		Color = ColorSequence.new(l.top or RC.panelTop, l.bottom or RC.panelBottom),
		Rotation = 90,
		Parent = frame,
	})
	Forge.corner(frame, r)
	for key, value in props do
		if key ~= "Parent" then
			(frame :: any)[key] = value
		end
	end
	local rimWidth = l.rimWidth or 1.5
	Forge.goldRim(frame, l.rim or Forge.RIM_PANEL, rimWidth)
	local inner = l.inner or 0.08
	if inner > 0 then
		Forge.innerGlow(frame, Color3.fromHex("#C8742F"), 9, inner, r, 0)
	end
	Forge.halo(frame, Color3.fromHex("#F0A048"), 5, 0.3, r)
	frame.Parent = props.Parent
	return frame
end

-- A box inside a panel: a darker or lighter fill and a thin rim of its own.
function Forge.inset(
	props: { [string]: any },
	fill: Color3,
	rim: Color3,
	radius: number?,
	rimThickness: number?
): Frame
	local frame = UI.new("Frame", {
		BackgroundColor3 = fill,
		BorderSizePixel = 0,
	}) :: Frame
	for key, value in props do
		if key ~= "Parent" then
			(frame :: any)[key] = value
		end
	end
	Forge.corner(frame, radius or 12)
	local stroke = Forge.stroke(frame, rim, rimThickness or 2)
	stroke.Name = "Rim"
	frame.Parent = props.Parent
	return frame
end

-- The references' buttons and tabs.
export type PillStyle =
	"gold"
	| "dark"
	| "grey"
	| "green"
	| "tab"
	| "yolk"
	| "beige"
	| "chip"
	| "side"
type PillLook = {
	top: Color3,
	mid: Color3?,
	bottom: Color3,
	rim: ColorSequence,
	rimWidth: number,
	text: Color3,
	outline: Color3,
	glow: Color3?,
	see: number?, -- how see-through its fill is (a slider's back)
}

local function seq(top: string, bottom: string): ColorSequence
	return ColorSequence.new(Color3.fromHex(top), Color3.fromHex(bottom))
end

local PILLS: { [string]: PillLook } = {
	gold = {
		top = Color3.fromHex("#FDD03C"),
		mid = Color3.fromHex("#F9B527"),
		bottom = Color3.fromHex("#E38A0C"),
		rim = ColorSequence.new({ kp(0, "#FFF4A0"), kp(0.5, "#FFD040"), kp(1, "#FFF07A") }),
		rimWidth = 2.5,
		-- the references' gold buttons: dark brown lettering, no outline
		text = Color3.fromHex("#3F2207"),
		outline = Color3.fromHex("#FFD24A"),
	},
	dark = {
		top = Color3.fromHex("#3F2C2C"),
		bottom = Color3.fromHex("#1E1517"),
		rim = seq("#946450", "#7A4E3E"),
		rimWidth = 1,
		text = Color3.fromHex("#FFF6EA"),
		outline = RC.outline,
	},
	tab = {
		top = Color3.fromHex("#3D2A2A"),
		bottom = Color3.fromHex("#1D1416"),
		rim = seq("#8E5F4C", "#7A4E3E"),
		rimWidth = 1,
		text = Color3.fromHex("#FFF6EA"),
		outline = RC.outline,
	},
	-- the newer references' open tab and ready button: flat yellow, dark
	-- lettering with no outline to speak of
	yolk = {
		top = Color3.fromHex("#FFDA5A"),
		mid = Color3.fromHex("#FFC93A"),
		bottom = Color3.fromHex("#F2AE22"),
		rim = ColorSequence.new({ kp(0, "#FFF0A8"), kp(0.5, "#FFD24A"), kp(1, "#E89A18") }),
		rimWidth = 1,
		text = Color3.fromHex("#3A2208"),
		outline = Color3.fromHex("#FFD24A"),
	},
	-- the Materials reference's filter pills and the Build reference's Auto
	-- Add: warm brown, a lighter rim, cream lettering
	chip = {
		top = Color3.fromHex("#53322C"),
		bottom = Color3.fromHex("#472824"),
		rim = seq("#80574D", "#5E3A33"),
		rimWidth = 1,
		text = Color3.fromHex("#FFF6EA"),
		outline = RC.outline,
	},
	-- the sidebar's closed tabs: dark and a little see-through, a soft gold
	-- rim, cream lettering
	side = {
		top = Color3.fromHex("#3A2119"),
		bottom = Color3.fromHex("#25140F"),
		rim = seq("#B98446", "#A8763F"),
		rimWidth = 1,
		text = Color3.fromHex("#FFF6EA"),
		outline = RC.outline,
		see = 0.18,
	},
	-- a button not ready yet (the references' Combine before its parts)
	beige = {
		top = Color3.fromHex("#B49C88"),
		bottom = Color3.fromHex("#9C8472"),
		rim = seq("#D6C2AE", "#A8907C"),
		rimWidth = 1,
		text = Color3.fromHex("#F6EADC"),
		outline = Color3.fromHex("#9C8472"),
	},
	grey = {
		top = Color3.fromHex("#76625D"),
		bottom = Color3.fromHex("#4F403E"),
		rim = seq("#A08C84", "#7A6762"),
		rimWidth = 1,
		text = Color3.fromHex("#FFF6EA"),
		outline = RC.outline,
	},
	green = {
		top = Color3.fromHex("#7CC23E"),
		mid = Color3.fromHex("#5BA52A"),
		bottom = Color3.fromHex("#3E8418"),
		rim = ColorSequence.new({ kp(0, "#D8FF9A"), kp(0.5, "#9CE050"), kp(1, "#C8F880") }),
		rimWidth = 2.5,
		text = Color3.fromHex("#FFFFF6"),
		outline = Color3.fromHex("#14300A"),
		glow = Color3.fromHex("#7CD040"),
	},
}

local function pillFill(look: PillLook): ColorSequence
	if look.mid then
		return ColorSequence.new({
			ColorSequenceKeypoint.new(0, look.top),
			ColorSequenceKeypoint.new(0.45, look.mid),
			ColorSequenceKeypoint.new(1, look.bottom),
		})
	end
	return ColorSequence.new(look.top, look.bottom)
end

-- Restyles a Forge.pill (a tab turning active, say).
function Forge.stylePill(button: GuiObject, style: PillStyle)
	if button:GetAttribute("PillStyle") == style then
		return
	end
	button:SetAttribute("PillStyle", style)
	local look = PILLS[style]
	local fill = button:FindFirstChild("Fill")
	if fill and fill:IsA("UIGradient") then
		fill.Color = pillFill(look)
	end
	-- a painted plate (SkinLook) carries its own rim and gloss
	local plated = SkinLook.SKINS[SkinLook.FOR_STYLE[style]].plate ~= nil
		and not button:GetAttribute("Unfaced")
	local rim = button:FindFirstChild("Rim")
	if rim and rim:IsA("UIStroke") then
		rim.Transparency = if plated then 1 elseif style == "yolk" then 0.58 else 0.82
		rim.Thickness = look.rimWidth * Forge.k
		scaledStrokes[rim] = look.rimWidth
		local g = rim:FindFirstChildOfClass("UIGradient")
		if g then
			g.Color = look.rim
		end
	end
	local halo = button:FindFirstChild("Halo")
	if halo then
		halo:Destroy()
	end
	-- a plate has its own painted rim: no glow ring round it (request: "the
	-- robux buttons seem to have a border that dosent match")
	if look.glow and not plated then
		local corner = button:FindFirstChildOfClass("UICorner")
		local radius = scaledCorners[corner :: UICorner] or 12
		Forge.halo(button, look.glow, 6, 0.55, radius)
	end
	local label = button:FindFirstChild("Label")
	if label and label:IsA("TextLabel") then
		label.TextColor3 = look.text
		local stroke = label:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Transparency = if style == "yolk" or style == "gold" then 1 else 0.65
			stroke.Color = look.outline
		end
	end
	-- the face it wears (the mockups' M1): wood, brass, green glaze or
	-- bleached wood; a slider's button gives its face to the back under it
	if not button:GetAttribute("Unfaced") then
		Skin.apply(button, SkinLook.FOR_STYLE[style], Forge.scale)
	end
end

-- A button in the references' style, with a press squash and a click. Its
-- word is a child "Label" (set it with the button's Text, which this keeps
-- hidden); `radius` is in reference pixels. Returns the button and a
-- function to enable or disable it.
function Forge.pill(
	props: { [string]: any },
	style: PillStyle,
	onClick: (() -> ())?,
	radius: number?
): (TextButton, (enabled: boolean) -> ())
	local scale = UI.new("UIScale") :: UIScale
	local button = UI.new("TextButton", {
		AutoButtonColor = false,
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		TextTransparency = 1,
		TextStrokeTransparency = 1,
		Text = "",
	}, { scale }) :: TextButton
	UI.new("UIGradient", { Name = "Fill", Rotation = 90, Parent = button })
	Forge.corner(button, radius or 12)
	Forge.goldRim(button, PILLS[style].rim, PILLS[style].rimWidth)
	local label = Forge.label({
		Name = "Label",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.88, 0.56),
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 2,
		Parent = button,
	}, 2)
	button:GetPropertyChangedSignal("Text"):Connect(function()
		label.Text = button.Text
	end)
	for key, value in props do
		if key ~= "Parent" then
			(button :: any)[key] = value
		end
	end
	label.Text = button.Text
	label.ZIndex = button.ZIndex + 1
	Forge.stylePill(button, style)

	local enabled = true
	button.MouseEnter:Connect(function()
		if enabled then
			TweenService:Create(scale, UI.Tweens.fast, { Scale = 1.022 }):Play()
		end
	end)
	button.MouseLeave:Connect(function()
		TweenService:Create(scale, UI.Tweens.fast, { Scale = 1 }):Play()
	end)
	button.MouseButton1Down:Connect(function()
		if enabled then
			TweenService:Create(scale, UI.Tweens.fast, { Scale = 0.94 }):Play()
		end
	end)
	button.MouseButton1Up:Connect(function()
		TweenService:Create(scale, UI.Tweens.pop, { Scale = 1 }):Play()
	end)
	button.Activated:Connect(function()
		if enabled and onClick then
			onClick()
		end
	end)
	Motion.button(button)
	button.Parent = props.Parent
	return button,
		function(value: boolean)
			enabled = value
			button.Active = value
			label.TextTransparency = if value then 0 else 0.3
		end
end

-- The smallest a button is to a finger, in points: Apple asks 44, Google
-- 48 dp (request: "Fix all 3", the second being buttons too small to tap
-- on a phone; 44 is a call).
Forge.TAP_MIN = 44

-- Lets a finger hit `button` anywhere in a box at least Forge.TAP_MIN
-- points each way round its middle, calling `onTap`: an invisible button
-- behind it (under it, so the button keeps its own presses), as big as
-- the button and no smaller than that. It follows the button's size.
-- `button` may be a search box too, `onTap` then putting the cursor in it.
function Forge.reach(button: GuiObject, onTap: () -> ()): TextButton
	local reach = UI.new("TextButton", {
		Name = button.Name .. "Reach",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundTransparency = 1,
		Text = "",
		TextTransparency = 1,
		AutoButtonColor = false,
		Selectable = false,
		ZIndex = math.max(1, button.ZIndex - 1),
		Parent = button.Parent,
	}) :: TextButton
	local function fit()
		local p, size, a = button.Position, button.Size, button.AnchorPoint
		local abs = button.AbsoluteSize
		local padX = math.max(0, Forge.TAP_MIN - abs.X)
		local padY = math.max(0, Forge.TAP_MIN - abs.Y)
		reach.Position = UDim2.new(
			p.X.Scale + (0.5 - a.X) * size.X.Scale,
			p.X.Offset + (0.5 - a.X) * size.X.Offset,
			p.Y.Scale + (0.5 - a.Y) * size.Y.Scale,
			p.Y.Offset + (0.5 - a.Y) * size.Y.Offset
		)
		reach.Size =
			UDim2.new(size.X.Scale, size.X.Offset + padX, size.Y.Scale, size.Y.Offset + padY)
	end
	button:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	fit()
	reach.Visible = button.Visible
	button:GetPropertyChangedSignal("Visible"):Connect(function()
		reach.Visible = button.Visible
	end)
	reach.Activated:Connect(function()
		-- a button switched off keeps its taps; a search box takes them all
		if button.Active or not button:IsA("GuiButton") then
			onTap()
		end
	end)
	return reach
end

-- A highlight that slides from button to button in a row (the open tab, the
-- picked filter), easing in and out, instead of jumping. Each button's own
-- fill and rim give way to a back in `back`'s look, under the highlight in
-- `front`'s look; the buttons keep only their words and icons, over it.
-- Corners of `radius` reference px, or round ends when nil. The buttons
-- stand side by side in one parent and keep their places.
export type Slider = {
	-- moves the highlight to `button` (at once when `instant`), then calls
	-- `arrived` about when it gets there, unless another select came since
	select: (button: GuiObject, instant: boolean?, arrived: (() -> ())?) -> (),
}

function Forge.slider(
	buttons: { GuiObject },
	back: PillStyle,
	front: PillStyle,
	radius: number?
): Slider
	local parent = buttons[1].Parent
	local z = buttons[1].ZIndex
	local backLook, frontLook = PILLS[back], PILLS[front]
	local function shape(frame: GuiObject)
		if radius then
			Forge.corner(frame, radius)
		else
			UI.corner(0.5).Parent = frame
		end
	end
	for _, button in buttons do
		local holder = UI.new("Frame", {
			Name = `{button.Name}Back`,
			AnchorPoint = button.AnchorPoint,
			Position = button.Position,
			Size = button.Size,
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = backLook.see or 0,
			BorderSizePixel = 0,
			ZIndex = z - 2,
			Parent = parent,
		}) :: Frame
		UI.new(
			"UIGradient",
			{ Name = "Fill", Color = pillFill(backLook), Rotation = 90, Parent = holder }
		)
		-- the pieces fade in where they are as a page opens: the highlight
		-- goes to where its button is, and must find it there
		Motion.still(holder)
		Motion.still(button)
		shape(holder)
		Forge.goldRim(holder, backLook.rim, backLook.rimWidth).Transparency = if SkinLook.SKINS[SkinLook.FOR_STYLE[back]].plate
			then 1
			else 0.82
		Skin.apply(holder, SkinLook.FOR_STYLE[back], Forge.scale, {
			display = SkinLook.BACK_DISPLAY,
			seed = `{parent and parent.Name or ""}/{button.Name}`,
		})
		button.BackgroundTransparency = 1
		-- the button keeps only its word and icon over the back and the
		-- highlight: its own face goes
		button:SetAttribute("Unfaced", true)
		Skin.remove(button)
		local rim = button:FindFirstChild("Rim")
		if rim and rim:IsA("UIStroke") then
			rim.Enabled = false
		end
		-- the back squashes with its button
		local scale = button:FindFirstChildOfClass("UIScale")
		if scale then
			local backScale = UI.new("UIScale", { Parent = holder }) :: UIScale
			scale:GetPropertyChangedSignal("Scale"):Connect(function()
				backScale.Scale = scale.Scale
			end)
		end
	end
	local light = UI.new("Frame", {
		Name = "Highlight",
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = z - 1,
		Parent = parent,
	}) :: Frame
	UI.new(
		"UIGradient",
		{ Name = "Fill", Color = pillFill(frontLook), Rotation = 90, Parent = light }
	)
	shape(light)
	Forge.goldRim(light, frontLook.rim, frontLook.rimWidth).Transparency = if SkinLook.SKINS[SkinLook.FOR_STYLE[front]].plate
		then 1
		else 0.62
	Skin.apply(light, SkinLook.FOR_STYLE[front], Forge.scale)
	local lightScale = UI.new("UIScale", { Parent = light }) :: UIScale
	Motion.still(light)

	local tween: Tween? = nil
	local follow: RBXScriptConnection? = nil
	local token = 0
	local function select(button: GuiObject, instant: boolean?, arrived: (() -> ())?)
		token += 1
		local mine = token
		if tween then
			tween:Cancel()
			tween = nil
		end
		-- the highlight squashes with the button it is on
		if follow then
			follow:Disconnect()
			follow = nil
		end
		lightScale.Scale = 1
		local scale = button:FindFirstChildOfClass("UIScale")
		if scale then
			follow = scale:GetPropertyChangedSignal("Scale"):Connect(function()
				lightScale.Scale = scale.Scale
			end)
		end
		light.AnchorPoint = button.AnchorPoint
		if instant or not light.Visible then
			light.Position, light.Size = button.Position, button.Size
			light.Visible = true
			if arrived then
				arrived()
			end
			return
		end
		local t = TweenService:Create(
			light,
			UI.Tweens.slide,
			{ Position = button.Position, Size = button.Size }
		)
		tween = t
		t:Play()
		if arrived then
			-- the word goes dark as the highlight comes under it
			task.delay(UI.SLIDE_TIME * 0.55, function()
				if token == mine then
					arrived()
				end
			end)
		end
	end
	return { select = select }
end

-- A flat icon (Icons) in a square box at a reference box.
function Forge.refIcon(
	name: string,
	parent: Rect,
	x0: number,
	y0: number,
	x1: number,
	y1: number,
	props: { [string]: any }?
): Frame
	local p = Forge.box(parent, x0, y0, x1, y1, props)
	p.Name = p.Name or "Icon"
	return Forge.icon(name, p)
end

-- The gold rule under a heading: a line from x0 to x1 at y (reference
-- pixels, in `parent`) fading out at its far ends, broken in the middle by
-- a gold hammer at `mid`. `look` sizes it as each reference draws it: the
-- hammer's width, the gap either side of its centre and the line's
-- thickness.
export type RuleLook = { icon: number?, gap: number?, thick: number? }

function Forge.rule(
	parent: GuiObject,
	box: Rect,
	x0: number,
	x1: number,
	y: number,
	mid: number?,
	look: RuleLook?
)
	local icon = (look and look.icon) or 36
	local gap = (look and look.gap) or 36
	local half = ((look and look.thick) or 4) / 2
	local function segment(a: number, b: number, fadeLeft: boolean, fadeRight: boolean)
		local line = UI.new(
			"Frame",
			Forge.box(box, a, y - half, b, y + half, {
				Name = "Rule",
				BackgroundColor3 = Color3.fromHex("#F2BE52"),
				BorderSizePixel = 0,
				Parent = parent,
			})
		)
		Forge.corner(line, half)
		UI.new("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, if fadeLeft then 1 else 0),
				NumberSequenceKeypoint.new(0.25, 0),
				NumberSequenceKeypoint.new(0.75, 0),
				NumberSequenceKeypoint.new(1, if fadeRight then 1 else 0),
			}),
			Parent = line,
		})
	end
	if mid then
		segment(x0, mid - gap, true, false)
		segment(mid + gap, x1, false, true)
		local r = icon / 2
		Forge.refIcon(
			"hammer",
			box,
			mid - r,
			y - r,
			mid + r,
			y + r,
			{ Color = Forge.ICON_GOLD, Parent = parent }
		)
	else
		segment(x0, x1, true, true)
	end
end

-- A sub-page's heading: a round badge, the title and a line under it, and
-- the gold rule out to the right. `at` holds reference pixels in `box`.
export type HeadingSpec = {
	badge: string,
	badgeBox: { number }, -- x0, y0, x1, y1
	title: string,
	titleBox: { number },
	subtitle: string,
	subtitleBox: { number },
	rule: { number }, -- x0, x1, y, middle
	ruleLook: RuleLook?,
}

function Forge.heading(parent: GuiObject, box: Rect, spec: HeadingSpec): (TextLabel, TextLabel)
	local b = spec.badgeBox
	Forge.refIcon(spec.badge, box, b[1], b[2], b[3], b[4], { Parent = parent })
	local t = spec.titleBox
	local title = Forge.title(
		Forge.box(box, t[1], t[2], t[3], t[4], {
			Text = spec.title,
			Parent = parent,
		}),
		2.5,
		3
	)
	local s = spec.subtitleBox
	local subtitle = Forge.label(
		Forge.box(box, s[1], s[2], s[3], s[4], {
			FontFace = Forge.Fonts.soft,
			TextColor3 = RC.sub,
			Text = spec.subtitle,
			Parent = parent,
		}),
		1.5
	)
	local r = spec.rule
	Forge.rule(parent, box, r[1], r[2], r[3], r[4], spec.ruleLook)
	return title, subtitle
end

-- A rarity's little gem icon.
function Forge.gem(rarityId: string): string
	return "gem" .. lookOf(rarityId)
end

-- A rarity's colour for lettering on the dark panels (the references'
-- brighter tones).
local RARITY_TEXT: { [string]: string } = {
	Common = "#D8D0D2",
	Uncommon = "#7CE04A",
	Rare = "#4AAEFF",
	Epic = "#C478FF",
	Legendary = "#FFC438",
	Mythic = "#FF4F7A",
	Cosmic = "#B26BFF",
	Ethereal = "#7FEADA",
	Divine = "#FFE27A",
	Transcendent = "#FFB4EC",
	Astral = "#8E9CFF",
	Celestial = "#9ADCFF",
	Exalted = "#FF9A6A",
	Eternal = "#F6EBC4",
	Primordial = "#6AE894",
	Infinite = "#FF7ADC",
	Absolute = "#CCFF5A",
	Omnipotent = "#FFFFFF",
	Sovereign = "#FF7A5A",
	Ineffable = "#6AEAFF",
	Boundless = "#FFD04A",
	Paradox = "#C8BAFF",
	Unwritten = "#6A8EFF",
	Singular = "#FF6AB4",
	Beyond = "#5AFF84",
	Unbound = "#9AFF4A",
	Timeless = "#E0BE84",
	Skyborne = "#A8CCF4",
	Abyssal = "#6A86FF",
	Colossal = "#FF9A3A",
	Radiant = "#FFF45A",
	Mirrored = "#DCE4F0",
	Elder = "#B8D040",
	Genesis = "#FFB8B8",
	Worldforged = "#FF6A3A",
	Starforged = "#C07AFF",
	Eclipse = "#F05AE8",
	Apex = "#4AFFDC",
	Ultimate = "#FF5A74",
	Encore = "#E8C860",
	Afterglow = "#B89AE0",
	Epilogue = "#5AB4F0",
	Evermore = "#4ED8C4",
	Omega = "#EEE0FA",
}
function Forge.rarityText(rarityId: string): Color3
	rarityId = lookOf(rarityId)
	local hex = RARITY_TEXT[rarityId]
	return if hex then Color3.fromHex(hex) else Forge.rarityColor(rarityId)
end

-- A card's fill for a rarity, as the references tint them: the rarity's
-- colour darkened, lighter at the top.
function Forge.cardFill(rarityId: string, own: Color3?): ColorSequence
	rarityId = lookOf(rarityId)
	local color = if rarityId == "Common" and own then own else Forge.rarityColor(rarityId)
	local black = Color3.new(0, 0, 0)
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, color:Lerp(black, 0.44)),
		ColorSequenceKeypoint.new(0.5, color:Lerp(black, 0.6)),
		ColorSequenceKeypoint.new(1, color:Lerp(black, 0.72)),
	})
end

return Forge
