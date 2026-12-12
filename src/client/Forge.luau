--!strict
-- The cozy-forge look shared by every screen: warm dark-wood panels with a
-- brass edge, gold buttons, cream text, and the 3D previews (hammers, and
-- each material's slab). Flat icons are vector line art drawn by Icons.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local Format = require(Shared.Logic.Format)
local Bevel = require(Shared.Bevel)
local BlockLooks = require(Shared.BlockLooks)
local SlabSkin = require(Shared.SlabSkin)

local UI = require(script.Parent.UI)
local Sounds = require(script.Parent.Sounds)
local HammerModel = require(script.Parent.HammerModel)
local Icons = require(script.Parent.Icons)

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

-- Icon colours that read on the bright buttons (light lines and fills
-- wash out on gold); dark buttons' icons take the text's cream.
local BUTTON_ICON: { [string]: { Color: Color3, Accent: Color3 } } = {
	gold = { Color = Color3.fromHex("#FFF8EC"), Accent = Color3.fromHex("#8A4E16") },
	green = { Color = Color3.new(1, 1, 1), Accent = Color3.fromHex("#2C6A1C") },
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
			Accent = look.Accent,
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

-- A card's fill for a rarity: dark, tinted toward the rarity's colour, or
-- for Common toward `own` (the material's colour), as the mockups do.
function Forge.rarityFill(rarityId: string, own: Color3?): ColorSequence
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
			Sounds.play("click", 1.3)
			onClick()
		end
	end)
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
-- is violet in the mockups (its pink is for text and rims).
local TAG_COLOR: { [string]: Color3 } = { Transcendent = Color3.fromHex("#9C62EA") }

local function tagColor(rarityId: string): Color3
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

-- A hammer's stats the way the details panel lists them (the mockup's
-- Power, Luck, Combo Speed and Combo Gain).
function Forge.attributes(stats: Types.HammerStats): { Attribute }
	return {
		{ icon = "impact", label = "Power", value = `+{Format.number(stats.power)}` },
		{ icon = "clover", label = "Luck", value = Format.luck(stats.luck) },
		{
			icon = "bolt",
			label = "Combo Speed",
			value = `+{math.floor(stats.comboSpeed * 100 + 0.5)}%`,
		},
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
export type Shown = { key: string, viewport: ViewportFrame, preview: HammerModel.Preview }

local function shownKey(hammer: HammerData): string
	return hammer.id .. "#" .. HammerModel.key(hammer.template, Hammers.size(hammer))
end

-- A ViewportFrame showing `hammer`, held to `aspect` (width / height).
function Forge.showHammer(hammer: HammerData, aspect: number, props: { [string]: any }): Shown
	local viewport, preview = HammerModel.preview(hammer, aspect)
	UI.new("UIAspectRatioConstraint", { AspectRatio = aspect, Parent = viewport })
	for key, value in props do
		if key ~= "Parent" then
			(viewport :: any)[key] = value
		end
	end
	viewport.Parent = props.Parent
	return { key = shownKey(hammer), viewport = viewport, preview = preview }
end

-- Keeps `current` if it still shows `hammer`, else replaces it.
function Forge.reshow(
	current: Shown?,
	hammer: HammerData,
	aspect: number,
	props: { [string]: any }
): Shown
	if current and current.key == shownKey(hammer) then
		if props.Parent then
			current.viewport.Parent = props.Parent
		end
		return current
	end
	if current then
		current.viewport:Destroy()
	end
	return Forge.showHammer(hammer, aspect, props)
end

-- Swings a preview gently back and forth.
function Forge.turn(shown: Shown?, visible: boolean, t: number, rate: number, swing: number)
	if shown and visible and shown.viewport.Parent then
		HammerModel.animate(shown.preview, t, math.sin(t * rate) * swing)
	end
end

---------------------------------------------------------------------------
-- Material slabs
---------------------------------------------------------------------------
-- The block the nail goes into, built as Stations builds it (the same size
-- and chamfer, dressed by BlockLooks), seen from above its front right
-- corner: the menus show each material as the real slab, not an icon.
local SLAB_CHAMFER = Bevel.chamfer(BlockLooks.SIZE, "X", 0.13, 0.03, 0.28)
local SLAB_VIEW = CFrame.Angles(0, math.rad(24), 0) * CFrame.Angles(math.rad(-34), 0, 0)
local SLAB_FOV = 24

local function slabModel(material: Types.MaterialDef): Model
	local model = Instance.new("Model")
	model.Name = "Slab"
	-- the painted mesh (Shared.SlabSkin) where it's loaded
	local skin, offset = SlabSkin.make("Block", material.id, BlockLooks.SIZE)
	if skin then
		skin.CFrame = offset
		skin.Parent = model
		return model
	end
	local look = BlockLooks.look(material)
	local faceMaterial = BlockLooks.materialEnum(look.material)
	local edgeMaterial = BlockLooks.materialEnum(look.edgeMaterial)
	for _, piece in Bevel.pieces(BlockLooks.SIZE, "X", SLAB_CHAMFER) do
		local part: BasePart = if piece.className == "WedgePart"
			then Instance.new("WedgePart")
			else Instance.new("Part")
		local edge = piece.kind == "edge"
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Size = piece.size
		part.CFrame = piece.offset
		part.Material = if edge then edgeMaterial else faceMaterial
		part.Color = if edge then look.edge else look.color
		part.Reflectance = look.reflectance
		part.Parent = model
	end
	for _, detail in BlockLooks.details(material, BlockLooks.SIZE, SLAB_CHAMFER) do
		local part = BlockLooks.newPart(detail)
		part.CFrame = detail.offset
		part.Parent = model
	end
	return model
end

-- Points `camera` along SLAB_VIEW at a box of `size` round the origin, close
-- enough that the box fills a frame of `aspect` (width / height).
local function frameSlab(camera: Camera, size: Vector3, aspect: number)
	local right, up, look = SLAB_VIEW.RightVector, SLAB_VIEW.UpVector, SLAB_VIEW.LookVector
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
	local tanHalf = math.tan(math.rad(SLAB_FOV / 2))
	local halfW, halfH = (maxX - minX) / 2, (maxY - minY) / 2
	local distance = math.max(halfH / tanHalf, halfW / (tanHalf * math.max(aspect, 0.1))) * 1.1
		+ near
	local center = right * (minX + maxX) / 2 + up * (minY + maxY) / 2
	camera.FieldOfView = SLAB_FOV
	camera.CFrame = SLAB_VIEW + (center - look * distance)
end

-- A ViewportFrame showing `material`'s slab, held to `aspect` (width /
-- height), in the box `props` describes.
function Forge.showSlab(
	material: Types.MaterialDef,
	aspect: number,
	props: { [string]: any }
): ViewportFrame
	local viewport = Instance.new("ViewportFrame")
	viewport.Name = "Slab"
	viewport.BackgroundTransparency = 1
	viewport.Ambient = Color3.fromRGB(150, 140, 134)
	viewport.LightColor = Color3.fromRGB(255, 243, 226)
	viewport.LightDirection = Vector3.new(-0.45, -1, -0.6)
	local camera = Instance.new("Camera")
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	frameSlab(camera, BlockLooks.SIZE, aspect)
	slabModel(material).Parent = viewport
	UI.new("UIAspectRatioConstraint", { AspectRatio = aspect, Parent = viewport })
	for key, value in props do
		if key ~= "Parent" then
			(viewport :: any)[key] = value
		end
	end
	viewport.Parent = props.Parent
	return viewport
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

return Forge
