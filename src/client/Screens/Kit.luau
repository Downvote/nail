--!strict
-- What the Materials and Hammer pages (and the Hammer page's material
-- picker) share, after their references: the big sheet a page sits on,
-- raised boxes (a material card, the ability box) with a top-lit rim and a
-- shadow under them, darker wells (a stat row), pills with an icon before
-- their word, a soft round glow, and a scrolling grid of cards that draws
-- only the cards in view (a few pooled ones, re-pointed as it scrolls), so
-- hundreds of materials cost no more than a page of them. Everything is
-- placed in reference pixels (Forge.box on the 1672 x 941 screen).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Types = require(Shared.Types)
local Effects = require(Shared.Logic.Effects)
local Format = require(Shared.Logic.Format)
local Materials = require(Shared.Logic.Materials)
local Parts = require(Shared.Logic.Parts)

local Client = script.Parent.Parent
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local LiveLook = require(Client.LiveLook)

type Rect = Forge.Rect
type Slot = Types.Slot

local Kit = {}

local RC = Forge.REF_C
local SCREEN = Forge.SCREEN
local WHITE = Color3.new(1, 1, 1)

Kit.SCREEN = SCREEN
Kit.CREAM = RC.cream
Kit.PEACH = Color3.fromHex("#E8BBA8") -- subtitles and what things do
Kit.MUTED = Color3.fromHex("#C49E90") -- captions, empty slots, a placeholder
Kit.GOLD = Color3.fromHex("#FFCF45") -- values
Kit.INK = Color3.fromHex("#3A2208") -- lettering and icons on yellow
Kit.LINE = Color3.fromHex("#5B3B34") -- rules and dividers
Kit.SELECT = Color3.fromHex("#FFD86A") -- the picked card's rim
Kit.SELECT_GLOW = Color3.fromHex("#F2A23A")

-- The icon each slot and each stat goes by (the references': a hammer for
-- the head and power, a stick for the handle, a ring for the socket).
Kit.SLOT_ICON = table.freeze({
	head = "hammer",
	handle = "partHandle",
	socket = "partSocket",
}) :: { [Slot]: string }
Kit.SLOT_STAT_ICON = table.freeze({
	head = "hammer",
	handle = "crosshair",
	socket = "clover",
}) :: { [Slot]: string }
-- a material's specialty: the slot it is best in, and how its pill reads
Kit.SPECIALTY_SLOT = table.freeze({
	power = "head",
	control = "handle",
	luck = "socket",
	ability = "socket",
}) :: { [string]: Slot }
Kit.SPECIALTY = table.freeze({
	power = { text = "Power", icon = "hammer" },
	control = { text = "Control", icon = "crosshair" },
	luck = { text = "Luck", icon = "clover" },
	ability = { text = "Utility", icon = "spark4" },
	all = { text = "All-round", icon = "star" },
}) :: { [string]: { text: string, icon: string } }
-- what each slot does, in a line
Kit.SLOT_DOES = table.freeze({
	head = "The head sets power: how deep each hit drives.",
	handle = "The handle sets control; nails rarer than it are harder to time.",
	socket = "The socket sets luck and gives the hammer its ability.",
}) :: { [Slot]: string }

---------------------------------------------------------------------------
-- Words
---------------------------------------------------------------------------
-- "x1.4" as the references write it: "×1.4"
function Kit.times(x: number): string
	return (string.gsub(Format.times(x), "^x", "×"))
end

-- The slot a part is best in: its specialty's (an all-rounder: the head).
function Kit.bestSlot(key: string): Slot
	local material = Parts.parse(key)
	return material and Kit.SPECIALTY_SLOT[material.specialty] or "head"
end

-- What a part gives in a slot: the stat's icon, its name, and the value as
-- a material card writes it ("+80", "×1.2") and as the hammer does ("80").
function Kit.stat(key: string, slot: Slot): (string, string, string, string)
	if slot == "head" then
		local power = Format.number(Parts.power(key))
		return Kit.SLOT_STAT_ICON.head, "Power", "+" .. power, power
	elseif slot == "handle" then
		local control = Kit.times(Parts.control(key))
		return Kit.SLOT_STAT_ICON.handle, "Control", control, control
	end
	local luck = Kit.times(Parts.luck(key))
	return Kit.SLOT_STAT_ICON.socket, "Luck", luck, luck
end

-- What abilities do, in sentences (Effects.describe), one to a line.
function Kit.describe(effects: { Types.EffectDef }): string
	local lines = {}
	for _, effect in effects do
		local line = Effects.describe(effect)
		if line ~= "" then
			table.insert(lines, line)
		end
	end
	return table.concat(lines, "\n")
end

-- A part's ability, by name, or nil.
function Kit.ability(key: string): string?
	local material = Parts.parse(key)
	if not material then
		return nil
	end
	return Effects.title(Parts.effects(key), material.effectName)
end

-- A part's rarity id.
function Kit.rarity(key: string): string
	return Materials.rarityOf(Parts.chance(key)).id
end

-- A rarity's colour for lettering.
function Kit.rarityText(key: string): Color3
	return Forge.rarityText(Kit.rarity(key))
end

-- A part's name colour on a card: cream, or a mutation's own colour.
function Kit.nameColor(key: string): Color3
	local _, mutation = Parts.parse(key)
	return if mutation then Color3.fromHex(mutation.color):Lerp(Kit.CREAM, 0.25) else Kit.CREAM
end

-- A part's name colour as a title: its mutation's colour, else its rarity's.
function Kit.titleColor(key: string): Color3
	local _, mutation = Parts.parse(key)
	return if mutation
		then Color3.fromHex(mutation.color):Lerp(Kit.CREAM, 0.15)
		else Kit.rarityText(key)
end

-- A colour as rich text wants it.
function Kit.hex(color: Color3): string
	return "#" .. color:ToHex()
end

---------------------------------------------------------------------------
-- Placing
---------------------------------------------------------------------------
-- Lettering at a reference box: the round face, cream, outlined
-- `outline` reference pixels.
function Kit.word(
	parent: GuiObject,
	rect: Rect,
	x0: number,
	y0: number,
	x1: number,
	y1: number,
	props: { [string]: any },
	outline: number?
): TextLabel
	props.Parent = parent
	return Forge.label(Forge.box(rect, x0, y0, x1, y1, props), outline)
end

-- A plain frame at a reference box (see-through unless props say).
function Kit.box(
	parent: GuiObject,
	rect: Rect,
	x0: number,
	y0: number,
	x1: number,
	y1: number,
	props: { [string]: any }?
): Frame
	local p = Forge.box(rect, x0, y0, x1, y1, props)
	if p.BackgroundTransparency == nil then
		p.BackgroundTransparency = 1
	end
	p.BorderSizePixel = 0
	p.Parent = parent
	return UI.new("Frame", p) :: Frame
end

-- A flat line (a rule or a divider) filling a reference box.
function Kit.line(
	parent: GuiObject,
	rect: Rect,
	x0: number,
	y0: number,
	x1: number,
	y1: number,
	color: Color3?
): Frame
	local line = Kit.box(parent, rect, x0, y0, x1, y1, {
		Name = "Line",
		BackgroundColor3 = color or Kit.LINE,
		BackgroundTransparency = 0,
	})
	Forge.corner(line, 2)
	return line
end

-- An icon at a reference box.
function Kit.icon(
	name: string,
	parent: GuiObject,
	rect: Rect,
	x0: number,
	y0: number,
	x1: number,
	y1: number,
	color: Color3?
): Frame
	return Forge.refIcon(name, rect, x0, y0, x1, y1, {
		Color = color or Kit.CREAM,
		ZIndex = 3,
		Parent = parent,
	})
end

-- An invisible button over the whole of `parent`.
function Kit.hit(parent: GuiObject, onClick: () -> ()): TextButton
	local button = UI.new("TextButton", {
		Name = "Hit",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		ZIndex = 20,
		Parent = parent,
	}) :: TextButton
	button.Activated:Connect(onClick)
	return button
end

-- Places a frame built for one reference box at another.
function Kit.moveTo(frame: GuiObject, rect: Rect)
	frame.Position, frame.Size = Forge.at(SCREEN, rect.x0, rect.y0, rect.x1, rect.y1)
end

---------------------------------------------------------------------------
-- Looks
---------------------------------------------------------------------------
local function kp(t: number, hex: string): ColorSequenceKeypoint
	return ColorSequenceKeypoint.new(t, Color3.fromHex(hex))
end

-- The sheets a page sits on. Materials: deep brown, a little lighter at
-- the top, a peach rim with a thin dark line inside it. Build: a lighter,
-- warmer brown with a soft rim of its own colour.
export type SheetLook = "materials" | "build"
local SHEETS = {
	materials = {
		fill = ColorSequence.new({ kp(0, "#3E2420"), kp(0.45, "#331D19"), kp(1, "#321C18") }),
		rim = ColorSequence.new({ kp(0, "#FFC9B2"), kp(0.5, "#FDAE84"), kp(1, "#F6A47C") }),
		inner = Color3.fromHex("#4C2416"),
		radius = 52,
	},
	build = {
		fill = ColorSequence.new({ kp(0, "#50332E"), kp(1, "#3F2925") }),
		rim = ColorSequence.new({ kp(0, "#86625B"), kp(1, "#6A4642") }),
		inner = nil :: Color3?,
		radius = 42,
	},
}

-- A page's sheet at `at` (reference px on the screen).
function Kit.sheet(parent: GuiObject, at: Rect, look: SheetLook, radius: number?): Frame
	local spec = SHEETS[look]
	local r = radius or spec.radius
	local frame = UI.new(
		"Frame",
		Forge.box(SCREEN, at.x0, at.y0, at.x1, at.y1, {
			Name = "Sheet",
			BackgroundColor3 = WHITE,
			BorderSizePixel = 0,
			Parent = parent,
		})
	) :: Frame
	UI.new("UIGradient", { Name = "Fill", Color = spec.fill, Rotation = 90, Parent = frame })
	Forge.corner(frame, r)
	Forge.goldRim(frame, spec.rim, 3)
	if spec.inner then
		local inside = Forge.inside(frame, 1.5, r - 1.5)
		inside.Name = "InnerLine"
		Forge.stroke(inside, spec.inner, 1.5)
	end
	-- a soft dark edge outside, as the sheet lifts off the blurred scene
	Forge.halo(frame, Color3.fromHex("#160805"), 8, 0.3, r)
	return frame
end

-- How a raised box looks: its fill and its rim, top to bottom.
export type RaisedLook = { fill: ColorSequence, rim: ColorSequence }
Kit.CARD = {
	fill = ColorSequence.new({ kp(0, "#512F2A"), kp(0.5, "#4A2B25"), kp(1, "#452620") }),
	rim = ColorSequence.new({
		kp(0, "#7C5148"),
		kp(0.12, "#643C35"),
		kp(0.85, "#5A342F"),
		kp(1, "#5E3C38"),
	}),
} :: RaisedLook
-- the Materials detail panel: a touch lighter and redder
Kit.PANEL = {
	fill = ColorSequence.new({ kp(0, "#4B2B28"), kp(0.5, "#43251F"), kp(1, "#3F221E") }),
	rim = ColorSequence.new({ kp(0, "#6C4740"), kp(0.1, "#56332D"), kp(1, "#4A2B26") }),
} :: RaisedLook
-- the Build sheet's slot cards and boxes, lighter on its lighter brown
Kit.BUILD = {
	fill = ColorSequence.new({ kp(0, "#583A34"), kp(1, "#4C312C") }),
	rim = ColorSequence.new({ kp(0, "#7A5850"), kp(0.15, "#664740"), kp(1, "#5A3D37") }),
} :: RaisedLook

-- Makes `holder` (a see-through frame) a raised box: a shadow under it and
-- the box over it. Returns the box (put its contents in it) and its rim.
function Kit.raise(holder: Frame, radius: number, look: RaisedLook?): (Frame, UIStroke)
	local l = look or Kit.CARD
	local shadow = UI.new("Frame", {
		Name = "Shadow",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromHex("#250E0A"),
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		ZIndex = 1,
		Parent = holder,
	}) :: Frame
	Forge.corner(shadow, radius)
	Forge.shift(shadow, 0, 6)
	local body = UI.new("Frame", {
		Name = "Body",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		ZIndex = 2,
		Parent = holder,
	}) :: Frame
	UI.new("UIGradient", { Name = "Fill", Color = l.fill, Rotation = 90, Parent = body })
	Forge.corner(body, radius)
	local rim = Forge.goldRim(body, l.rim, 2)
	return body, rim
end

-- A raised box at a reference box. Returns its holder and the box.
function Kit.raised(
	parent: GuiObject,
	rect: Rect,
	at: Rect,
	radius: number,
	name: string,
	look: RaisedLook?
): (Frame, Frame, UIStroke)
	local holder = Kit.box(parent, rect, at.x0, at.y0, at.x1, at.y1, { Name = name })
	local body, rim = Kit.raise(holder, radius, look)
	return holder, body, rim
end

-- A darker box sunk into a panel (a stat row).
function Kit.well(parent: GuiObject, rect: Rect, at: Rect, radius: number, name: string): Frame
	local frame = Forge.inset(
		Forge.box(rect, at.x0, at.y0, at.x1, at.y1, {
			Name = name,
			BackgroundColor3 = WHITE,
			Parent = parent,
		}),
		WHITE,
		Color3.fromHex("#5A3730"),
		radius,
		2
	)
	UI.new("UIGradient", {
		Color = ColorSequence.new(Color3.fromHex("#361C18"), Color3.fromHex("#3A1F1B")),
		Rotation = 90,
		Parent = frame,
	})
	return frame
end

-- A soft round glow of `color` filling a reference box, `strength` (0..1)
-- at its middle (round things may glow; nothing else does).
function Kit.glow(
	parent: GuiObject,
	rect: Rect,
	at: Rect,
	color: Color3,
	strength: number,
	z: number?
): Frame
	local glow = Kit.box(parent, rect, at.x0, at.y0, at.x1, at.y1, {
		Name = "Glow",
		BackgroundColor3 = color,
		BackgroundTransparency = 0,
		ZIndex = z or 1,
	})
	UI.new("UIGradient", {
		Type = Enum.GradientType.Radial,
		Transparency = Forge.softFalloff(1 - strength),
		Parent = glow,
	})
	return glow
end

-- A pill with an icon before its word, each at its own reference box in
-- `rect` (the references place them by hand). Returns the button, its
-- icon and the switch that enables it.
function Kit.pill(
	parent: GuiObject,
	rect: Rect,
	at: Rect,
	text: string,
	style: Forge.PillStyle,
	onClick: (() -> ())?,
	radius: number,
	iconName: string?,
	iconAt: Rect?,
	textAt: Rect?
): (TextButton, Frame?, (boolean) -> ())
	local button, setEnabled = Forge.pill(
		Forge.box(rect, at.x0, at.y0, at.x1, at.y1, {
			Name = text,
			Text = text,
			ZIndex = 3,
			Parent = parent,
		}),
		style,
		onClick,
		radius
	)
	local label = button:FindFirstChild("Label") :: TextLabel
	if textAt then
		label.AnchorPoint = Vector2.zero
		label.Position, label.Size = Forge.at(at, textAt.x0, textAt.y0, textAt.x1, textAt.y1)
		label.TextXAlignment = Enum.TextXAlignment.Left
	end
	local glyph: Frame? = nil
	if iconName and iconAt then
		local position, size = Forge.at(at, iconAt.x0, iconAt.y0, iconAt.x1, iconAt.y1)
		glyph = Forge.icon(iconName, {
			Name = "PillIcon",
			Position = position,
			Size = size,
			Color = if style == "yolk" then Kit.INK else Kit.CREAM,
			ZIndex = label.ZIndex,
			Parent = button,
		})
	end
	return button, glyph, setEnabled
end

-- Restyles a Kit.pill and its icon (dark on yellow, `iconColor` or cream
-- on the rest).
function Kit.restyle(button: TextButton, glyph: Frame?, style: Forge.PillStyle, iconColor: Color3?)
	Forge.stylePill(button, style)
	if glyph then
		Forge.recolorIcon(glyph, if style == "yolk" then Kit.INK else iconColor or Kit.CREAM)
	end
end

-- A plain (not pressable) pill: a fill, a rim, and an icon and a word at
-- their reference boxes. Returns the pill, its icon and its word.
function Kit.tag(
	parent: GuiObject,
	rect: Rect,
	at: Rect,
	fill: Color3,
	rim: Color3,
	radius: number,
	iconName: string,
	iconAt: Rect,
	textAt: Rect
): (Frame, Frame, TextLabel)
	local frame = Forge.inset(
		Forge.box(rect, at.x0, at.y0, at.x1, at.y1, {
			Name = "Tag",
			BackgroundColor3 = fill,
			ZIndex = 3,
			Parent = parent,
		}),
		fill,
		rim,
		radius,
		2
	)
	local glyph = Kit.icon(iconName, frame, at, iconAt.x0, iconAt.y0, iconAt.x1, iconAt.y1)
	local word = Kit.word(frame, at, textAt.x0, textAt.y0, textAt.x1, textAt.y1, {
		Text = "",
		ZIndex = 4,
	}, 1.6)
	return frame, glyph, word
end

---------------------------------------------------------------------------
-- Material cubes (in the holders the slabs had)
---------------------------------------------------------------------------
-- Shows a part's material as its cube (Forge.showCube) filling `holder`,
-- unless it already does; nil clears it.
-- `live`: its material's glow, overlays and drifting colour show too
-- (Client.LiveLook; for the big previews, not a grid's many cards).
function Kit.slab(holder: Frame, key: string?, aspect: number, live: boolean?)
	local material = if key then Parts.parse(key) else nil
	local id = if material then material.id else ""
	if holder:GetAttribute("Slab") == id then
		return
	end
	holder:SetAttribute("Slab", id)
	holder:ClearAllChildren()
	if material then
		local viewport = Forge.showCube(material, aspect, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 1),
			ZIndex = holder.ZIndex,
			Parent = holder,
		})
		if live then
			LiveLook.scan(viewport)
		end
	end
end

---------------------------------------------------------------------------
-- A scrolling grid of cards
---------------------------------------------------------------------------
-- A pooled card: a holder the grid places, and whatever its `make` built.
export type Card = { holder: Frame, index: number?, [string]: any }
export type GridSpec = {
	columns: number,
	cardW: number,
	cardH: number,
	gapX: number,
	gapY: number,
	top: number, -- room above the first row (reference px)
	make: (scroll: ScrollingFrame, index: number) -> Card,
	fill: (card: Card, key: string) -> (),
}
export type Grid = {
	scroll: ScrollingFrame,
	rect: Rect, -- the scroll's box, reference px
	spec: GridSpec,
	cards: { Card },
	keys: { string },
}

-- A grid of cards at `at` in `rect`.
function Kit.grid(parent: GuiObject, rect: Rect, at: Rect, spec: GridSpec): Grid
	local scroll = UI.new(
		"ScrollingFrame",
		Forge.box(rect, at.x0, at.y0, at.x1, at.y1, {
			Name = "Grid",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 6,
			ScrollBarImageColor3 = Color3.fromHex("#8A6050"),
			ScrollingDirection = Enum.ScrollingDirection.Y,
			CanvasSize = UDim2.new(),
			ClipsDescendants = true,
			ZIndex = 3,
			Parent = parent,
		})
	) :: ScrollingFrame
	local grid: Grid = { scroll = scroll, rect = at, spec = spec, cards = {}, keys = {} }
	local rows = math.ceil((at.y1 - at.y0) / (spec.cardH + spec.gapY)) + 1
	for i = 1, rows * spec.columns do
		grid.cards[i] = spec.make(scroll, i)
	end
	local function layout()
		Kit.layout(grid)
	end
	scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(layout)
	scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
	return grid
end

-- Points a grid's pooled cards at the keys in view.
function Kit.layout(grid: Grid)
	local scroll, rect, spec = grid.scroll, grid.rect, grid.spec
	local k = scroll.AbsoluteSize.Y / (rect.y1 - rect.y0)
	if k <= 0 then
		return
	end
	local columns = spec.columns
	local stepX, stepY = spec.cardW + spec.gapX, (spec.cardH + spec.gapY) * k
	local rows = math.ceil(#grid.keys / columns)
	scroll.CanvasSize = UDim2.fromOffset(0, (spec.top + spec.gapY) * k + rows * stepY)
	local firstRow = math.max(0, math.floor(scroll.CanvasPosition.Y / stepY))
	local left = ((rect.x1 - rect.x0) - columns * spec.cardW - (columns - 1) * spec.gapX) / 2
	for i, card in grid.cards do
		local index = firstRow * columns + i
		local key = grid.keys[index]
		card.index = if key then index else nil
		card.holder.Visible = key ~= nil
		if key then
			local column = (index - 1) % columns
			local row = (index - 1) // columns
			card.holder.Position =
				UDim2.fromOffset((left + column * stepX) * k, spec.top * k + row * stepY)
			card.holder.Size = UDim2.fromOffset(spec.cardW * k, spec.cardH * k)
			spec.fill(card, key)
		end
	end
end

return Kit
