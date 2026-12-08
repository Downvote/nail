--!strict
-- The cozy-forge look shared by every screen: warm dark-wood panels with a
-- brass edge, gold buttons, cream text, and the 3D icons (hammer previews
-- and material blocks). Icons that would be drawings in the art are emoji,
-- which Roblox draws in colour.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)

local UI = require(script.Parent.UI)
local Sounds = require(script.Parent.Sounds)
local HammerModel = require(script.Parent.HammerModel)

type HammerData = Types.HammerData
type MaterialDef = Types.MaterialDef

local Forge = {}

Forge.C = {
	panelTop = Color3.fromHex("#3B2C21"),
	panelBottom = Color3.fromHex("#241A13"),
	header = Color3.fromHex("#1E1510"),
	card = Color3.fromHex("#2B2018"),
	cardTop = Color3.fromHex("#3A2B20"),
	cardDeep = Color3.fromHex("#1A130E"),
	line = Color3.fromHex("#7A5A3C"),
	lineSoft = Color3.fromHex("#4E3A29"),
	cream = Color3.fromHex("#F7E9D0"),
	muted = Color3.fromHex("#C4AE8E"),
	dim = Color3.fromHex("#8E7A60"),
	gold = Color3.fromHex("#F5B93F"),
	goldLight = Color3.fromHex("#FFDA7A"),
	goldDark = Color3.fromHex("#C27E1C"),
	goldEdge = Color3.fromHex("#8A5412"),
	green = Color3.fromHex("#6CC24A"),
	greenDark = Color3.fromHex("#3B8A27"),
	red = Color3.fromHex("#E0573E"),
	ink = Color3.fromHex("#120D09"),
}
local C = Forge.C

Forge.COIN = "💰"

Forge.Fonts = {
	title = Enum.Font.FredokaOne,
	body = Enum.Font.GothamBold,
	light = Enum.Font.GothamMedium,
}

---------------------------------------------------------------------------
-- Text
---------------------------------------------------------------------------
-- Cream text with a soft dark outline, left-aligned by default.
function Forge.text(props: { [string]: any }): TextLabel
	local defaults: { [string]: any } = {
		Font = Forge.Fonts.title,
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

function Forge.icon(emoji: string, props: { [string]: any }): TextLabel
	local defaults: { [string]: any } = {
		Text = emoji,
		Font = Forge.Fonts.body,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 1,
	}
	for key, value in props do
		defaults[key] = value
	end
	return UI.label(defaults)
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

-- A dark wooden panel with a brass edge.
function Forge.panel(props: { [string]: any }): Frame
	local frame = UI.new("Frame", {
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.03,
		BorderSizePixel = 0,
	}, {
		UI.cornerPx(14),
		gradient(C.panelTop, C.panelBottom),
		UI.stroke(C.line, 2, 0.15),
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

function Forge.select(card: GuiObject, selected: boolean)
	local edge = card:FindFirstChild("Edge")
	if edge and edge:IsA("UIStroke") then
		edge.Color = if selected then C.gold else C.lineSoft
		edge.Thickness = if selected then 3 else 2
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
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		Parent = parent,
	}, { UI.cornerPx(14) }) :: Frame
	-- a brass line under the title bar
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
		Forge.squareButton(bar, "‹", UDim2.fromScale(x, 0.5), opts.onBack)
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
		Forge.squareButton(bar, "✕", UDim2.fromScale(0.975 - 0.07, 0.5), opts.onClose)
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
export type ButtonStyle = "gold" | "dark" | "green"

local STYLES: { [string]: { top: Color3, bottom: Color3, edge: Color3, text: Color3 } } = {
	gold = { top = C.goldLight, bottom = C.goldDark, edge = C.goldEdge, text = Color3.new(1, 1, 1) },
	dark = {
		top = Color3.fromHex("#4A3829"),
		bottom = Color3.fromHex("#2E2219"),
		edge = C.lineSoft,
		text = C.cream,
	},
	green = {
		top = Color3.fromHex("#8EDB5C"),
		bottom = C.greenDark,
		edge = Color3.fromHex("#2C6A1C"),
		text = Color3.new(1, 1, 1),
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
	local edge = UI.stroke(look.edge, 2, 0)
	local scale = UI.new("UIScale") :: UIScale
	local button = UI.new("TextButton", {
		AutoButtonColor = false,
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		TextTransparency = 1,
		TextStrokeTransparency = 1,
		Text = "",
	}, { UI.cornerPx(9), fill, edge, scale }) :: TextButton
	local label = Forge.text({
		Name = "Label",
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = look.text,
		TextStrokeColor3 = if style == "dark" then C.ink else Color3.fromHex("#5A3208"),
		TextStrokeTransparency = if style == "dark" then 0.55 else 0.35,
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

-- A small square button ("‹", "✕", "+").
function Forge.squareButton(
	parent: GuiObject,
	glyph: string,
	position: UDim2,
	onClick: () -> ()
): TextButton
	local button = Forge.button({
		AnchorPoint = Vector2.new(0, 0.5),
		Position = position,
		Size = UDim2.fromScale(0.07, 0.7),
		Text = glyph,
		Parent = parent,
	}, "dark", onClick)
	UI.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = button })
	return button
end

-- A rounded label with an edge, for badges like "RARE" or "Lv. 2".
function Forge.badge(props: { [string]: any }, color: Color3): TextLabel
	local defaults: { [string]: any } = {
		BackgroundColor3 = color:Lerp(C.ink, 0.6),
		BackgroundTransparency = 0.1,
		TextColor3 = color,
		Font = Forge.Fonts.title,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 0.7,
	}
	for key, value in props do
		defaults[key] = value
	end
	local label = Forge.text(defaults)
	UI.cornerPx(7).Parent = label
	UI.stroke(color, 2, 0.2).Parent = label
	UI.padding(0.08).Parent = label
	return label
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
		return "Easy", Color3.fromHex("#8EDB5C")
	elseif h < 5 then
		return "Medium", Color3.fromHex("#F5D04A")
	elseif h < 14 then
		return "Hard", Color3.fromHex("#FF9F3C")
	elseif h < 35 then
		return "Very Hard", Color3.fromHex("#FF6A4D")
	end
	return "Extreme", Color3.fromHex("#C77DFF")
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
			icon = "💥",
			label = "Strike Power",
			value = string.format("%.1fx", stats.power),
			mult = stats.power,
		},
		{
			icon = "🎯",
			label = "Perfect Window",
			value = Forge.delta(stats.size),
			mult = stats.size,
		},
		{
			icon = "⭐",
			label = "Combo Bonus",
			value = Forge.delta(stats.combo),
			mult = stats.combo,
		},
		{
			icon = "⚡",
			label = "Swing Speed",
			value = Forge.delta(stats.speed),
			mult = stats.speed,
		},
		{
			icon = "🛡️",
			label = "Stability",
			value = Forge.delta(stats.stability),
			mult = stats.stability,
		},
		{
			icon = "💰",
			label = "Coin Bonus",
			value = Forge.delta(stats.coins),
			mult = stats.coins,
		},
	}
end

-- A soft round glow behind a hero image: three stacked discs.
function Forge.glow(parent: GuiObject, color: Color3): { Frame }
	local discs = {}
	for i, spec in { { 1, 0.86 }, { 0.72, 0.78 }, { 0.46, 0.7 } } do
		local disc = UI.new("Frame", {
			Name = `Glow{i}`,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(spec[1], spec[1]),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			BackgroundColor3 = color,
			BackgroundTransparency = spec[2],
			BorderSizePixel = 0,
			Parent = parent,
		}, { UI.corner(1) }) :: Frame
		table.insert(discs, disc)
	end
	return discs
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

-- A little block of a material, lit from the top left.
function Forge.materialIcon(material: MaterialDef, props: { [string]: any }): ViewportFrame
	local viewport = UI.new("ViewportFrame", {
		BackgroundTransparency = 1,
		Ambient = Color3.fromRGB(150, 135, 120),
		LightColor = Color3.fromRGB(255, 236, 210),
		LightDirection = Vector3.new(-0.6, -1, -0.5),
	}) :: ViewportFrame
	local block = Instance.new("Part")
	block.Anchored = true
	block.Size = Vector3.new(2.2, 1.1, 1.6)
	block.CFrame = CFrame.Angles(0, math.rad(32), 0)
	block.Color = Color3.fromHex(material.color)
	local ok, enum = pcall(function()
		return (Enum.Material :: any)[material.robloxMaterial]
	end)
	block.Material = if ok and enum then enum else Enum.Material.Wood
	block.Parent = viewport
	local camera = Instance.new("Camera")
	camera.FieldOfView = 30
	camera.CFrame = CFrame.lookAt(Vector3.new(0, 2.6, 4.6), Vector3.new(0, -0.05, 0))
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	UI.new("UIAspectRatioConstraint", { AspectRatio = 1.25, Parent = viewport })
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
