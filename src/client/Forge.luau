--!strict
-- The cozy-forge look shared by every screen: warm dark-wood panels with a
-- brass edge, gold buttons, cream text, and the 3D icons (hammer previews
-- and material blocks). Flat icons are vector line art drawn by Icons.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local BlockLooks = require(Shared.BlockLooks)

local UI = require(script.Parent.UI)
local Sounds = require(script.Parent.Sounds)
local HammerModel = require(script.Parent.HammerModel)
local Icons = require(script.Parent.Icons)

type HammerData = Types.HammerData
type MaterialDef = Types.MaterialDef

local Forge = {}

-- Sampled from the mockup: translucent dusky mauve-brown panels with soft
-- mauve edges, amber buttons with a bright rim, warm pinkish-white text, and
-- a gold edge with an orange glow on whatever is selected.
Forge.C = {
	panelTop = Color3.fromHex("#3F2E31"),
	panelBottom = Color3.fromHex("#2E2124"),
	header = Color3.fromHex("#2A1D20"),
	card = Color3.fromHex("#3E2E31"),
	cardTop = Color3.fromHex("#4A383B"),
	cardDeep = Color3.fromHex("#2C2023"),
	line = Color3.fromHex("#5E4A4D"),
	lineSoft = Color3.fromHex("#54413F"),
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

-- A dark, slightly see-through panel with a soft lighter edge.
function Forge.panel(props: { [string]: any }): Frame
	local frame = UI.new("Frame", {
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.07,
		BorderSizePixel = 0,
	}, {
		UI.cornerPx(14),
		gradient(C.panelTop, C.panelBottom),
		UI.stroke(C.line, 1.5, 0.2),
	}) :: Frame
	for key, value in props do
		if key ~= "Parent" then
			(frame :: any)[key] = value
		end
	end
	frame.Parent = props.Parent
	return frame
end

-- A card inside a panel. Selected cards get a glowing gold edge.
function Forge.card(props: { [string]: any }): Frame
	local frame = UI.new("Frame", {
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
	}, {
		UI.cornerPx(10),
		gradient(C.cardTop, C.card),
		UI.new("UIStroke", {
			Name = "Edge",
			Color = C.lineSoft,
			Thickness = 2,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		}),
	}) :: Frame
	for key, value in props do
		if key ~= "Parent" then
			(frame :: any)[key] = value
		end
	end
	frame.Parent = props.Parent
	return frame
end

-- The soft orange halo round a selected card: a smooth falloff just outside
-- its gold edge, drawn as one-pixel rings, each a little fainter than the one
-- inside it, so the halo shades off pixel by pixel with no visible bands.
local GLOW_WIDTH = 14 -- pixels
local GLOW_INNER = 0.3 -- transparency next to the edge

local function glowRings(card: GuiObject): Frame
	local holder = UI.new("Frame", {
		Name = "SelectGlow",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = card.ZIndex,
		Parent = card,
	}) :: Frame
	local corner = card:FindFirstChildOfClass("UICorner")
	local radius = if corner then corner.CornerRadius.Offset else 10
	for gap = 1, GLOW_WIDTH do
		-- eases out: bright by the edge, a long soft tail
		local t = (gap - 1) / (GLOW_WIDTH - 1)
		local strength = (1 - t) ^ 2.2
		UI.new("Frame", {
			Name = `Ring{gap}`,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.new(1, 2 * gap, 1, 2 * gap),
			BackgroundTransparency = 1,
			ZIndex = card.ZIndex,
			Parent = holder,
		}, {
			UI.cornerPx(radius + gap),
			UI.new("UIStroke", {
				Color = C.selectGlow,
				Thickness = 1,
				Transparency = 1 - (1 - GLOW_INNER) * strength,
				ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			}),
		})
	end
	return holder
end

-- Selected cards get a bright gold edge and a soft orange glow.
function Forge.select(card: GuiObject, selected: boolean)
	local edge = card:FindFirstChild("Edge")
	if edge and edge:IsA("UIStroke") then
		edge.Color = if selected then C.select else C.lineSoft
		edge.Thickness = if selected then 2.5 else 2
	end
	local glow = card:FindFirstChild("SelectGlow")
	if selected and not glow then
		glow = glowRings(card)
	end
	if glow and glow:IsA("Frame") then
		glow.Visible = selected
	end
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
export type ButtonStyle = "gold" | "dark" | "green" | "muted"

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
	local edge = UI.stroke(look.edge, 1.5, 0.05)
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
		TextStrokeColor3 = if style == "dark" then C.ink else Color3.fromHex("#6A3A0E"),
		TextStrokeTransparency = if style == "dark" then 0.55 else 0.55,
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

---------------------------------------------------------------------------
-- Words for things
---------------------------------------------------------------------------
function Forge.rarityColor(rarityId: string): Color3
	local rarity = Config.RARITY_BY_ID[rarityId]
	return if rarity then Color3.fromHex(rarity.color) else C.cream
end

-- How hard a material is to work, and the colour that says so.
function Forge.difficulty(material: MaterialDef): (string, Color3)
	local h = material.hardness
	if h < 2 then
		return "Easy", Color3.fromHex("#B5DE7C")
	elseif h < 5 then
		return "Medium", Color3.fromHex("#A9D3F2")
	elseif h < 14 then
		return "Hard", Color3.fromHex("#EE9BCB")
	elseif h < 35 then
		return "Very Hard", Color3.fromHex("#F07474")
	end
	return "Extreme", Color3.fromHex("#F6BC78")
end

-- "+12%" / "-5%" for a multiplier around 1.
function Forge.delta(mult: number): string
	local pct = math.floor((mult - 1) * 100 + 0.5)
	return if pct >= 0 then `+{pct}%` else `{pct}%`
end

-- Mutation names in their colours, for RichText labels.
function Forge.mutationsRich(hammer: HammerData): string
	local parts = {}
	for _, id in hammer.mutations do
		local mutation = Config.MUTATION_BY_ID[id]
		if mutation then
			table.insert(parts, `<font color="{mutation.color}">{mutation.name}</font>`)
		end
	end
	return table.concat(parts, "  ")
end

export type Attribute = { icon: string, label: string, value: string, mult: number }

-- A hammer's stats the way the details card lists them.
function Forge.attributes(stats: Types.HammerStats): { Attribute }
	return {
		{
			icon = "impact",
			label = "Strike Power",
			value = string.format("%.1fx", stats.power),
			mult = stats.power,
		},
		{
			icon = "target",
			label = "Perfect Window",
			value = Forge.delta(stats.size),
			mult = stats.size,
		},
		{
			icon = "star",
			label = "Combo Bonus",
			value = Forge.delta(stats.combo),
			mult = stats.combo,
		},
		{
			icon = "bolt",
			label = "Swing Speed",
			value = Forge.delta(stats.speed),
			mult = stats.speed,
		},
		{
			icon = "shield",
			label = "Stability",
			value = Forge.delta(stats.stability),
			mult = stats.stability,
		},
		{
			icon = Forge.COIN,
			label = "Coin Bonus",
			value = Forge.delta(stats.coins),
			mult = stats.coins,
		},
	}
end

-- Where the sparkles round a glow sit (position in the glow's square, size).
local SPARKLES = {
	{ 0.12, 0.3, 0.07 },
	{ 0.86, 0.22, 0.05 },
	{ 0.9, 0.7, 0.08 },
	{ 0.2, 0.82, 0.05 },
	{ 0.55, 0.06, 0.04 },
	{ 0.05, 0.58, 0.035 },
}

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
-- gradients (elliptical for the rays, radial for the rest), and a few
-- sparkles. Returns the rays and the glow, to recolour; `zIndex` places it all.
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
	-- the sparkles sit in a square centred on the glow
	local field = UI.new("Frame", {
		Name = "Sparkles",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1.1, 1.1),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundTransparency = 1,
		ZIndex = z,
		Parent = parent,
	})
	for i, spec in SPARKLES do
		Forge.icon("sparkle", {
			Name = `Sparkle{i}`,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(spec[1], spec[2]),
			Size = UDim2.fromScale(spec[3], spec[3]),
			ZIndex = z,
			Color = Color3.fromHex("#FFF3C8"),
			Accent = C.goldText,
			Parent = field,
		})
	end
	return shapes
end

---------------------------------------------------------------------------
-- 3D icons
---------------------------------------------------------------------------
export type Shown = { key: string, viewport: ViewportFrame, preview: HammerModel.Preview }

local function shownKey(hammer: HammerData): string
	local size = Hammers.effectiveSize(Hammers.stats(hammer))
	return hammer.id .. "#" .. HammerModel.key(hammer.template, hammer.mutations, size)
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

-- A block of `material`, `size` studs, turned `yaw` degrees and seen from
-- above the front, lit from the top left.
local function blockIcon(
	material: MaterialDef,
	size: Vector3,
	yaw: number,
	eye: Vector3,
	fov: number,
	aspect: number,
	props: { [string]: any }
): ViewportFrame
	local viewport = UI.new("ViewportFrame", {
		BackgroundTransparency = 1,
		Ambient = Color3.fromRGB(150, 135, 120),
		LightColor = Color3.fromRGB(255, 236, 210),
		LightDirection = Vector3.new(-0.6, -1, -0.5),
	}) :: ViewportFrame
	local block = Instance.new("Part")
	block.Anchored = true
	block.Size = size
	block.CFrame = CFrame.Angles(0, math.rad(yaw), 0)
	-- drawn in its look from the sheet (see Shared.BlockLooks)
	local shown = BlockLooks.forIcon(material)
	block.Color = Color3.fromHex(shown.color)
	local ok, enum = pcall(function()
		return (Enum.Material :: any)[shown.robloxMaterial]
	end)
	block.Material = if ok and enum then enum else Enum.Material.Wood
	block.Parent = viewport
	local camera = Instance.new("Camera")
	camera.FieldOfView = fov
	camera.CFrame = CFrame.lookAt(eye, Vector3.new(0, -0.05, 0))
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	UI.new("UIAspectRatioConstraint", { AspectRatio = aspect, Parent = viewport })
	for key, value in props do
		if key ~= "Parent" then
			(viewport :: any)[key] = value
		end
	end
	viewport.Parent = props.Parent
	return viewport
end

-- A little block of a material, lit from the top left.
function Forge.materialIcon(material: MaterialDef, props: { [string]: any }): ViewportFrame
	return blockIcon(
		material,
		Vector3.new(2.2, 1.1, 1.6),
		32,
		Vector3.new(0, 2.6, 4.6),
		30,
		1.25,
		props
	)
end

-- The mockup's plank card icon: a short thick plank of `material`, its near
-- end at the lower left and its far end up to the right, seen from above.
function Forge.plankIcon(material: MaterialDef, props: { [string]: any }): ViewportFrame
	return blockIcon(
		material,
		Vector3.new(3.4, 0.85, 1.5),
		34,
		Vector3.new(0, 3.6, 4.4),
		34,
		1.15,
		props
	)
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
