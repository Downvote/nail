--!strict
-- What the Materials and Hammer pages (and the Hammer page's material
-- picker) share, after their references: the big sheet a page sits on,
-- raised boxes (a material card, a slot card) with a top-lit rim and a
-- shadow under them, darker wells (a stat row), pills with an icon before
-- their word, a soft round glow, and a scrolling grid of cards that draws
-- only the cards in view (a few pooled ones, re-pointed as it scrolls), so
-- hundreds of materials cost no more than a page of them. Everything is
-- placed in reference pixels (Forge.box on the 1672 x 941 screen).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Format = require(Shared.Logic.Format)
local Materials = require(Shared.Logic.Materials)
local Parts = require(Shared.Logic.Parts)

local Client = script.Parent.Parent
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local LiveLook = require(Client.LiveLook)
local ShopModels = require(Client.ShopModels)

type Rect = Forge.Rect
type Slot = Types.Slot

local Kit = {}

local RC = Forge.REF_C
local SCREEN = Forge.SCREEN
local WHITE = Color3.new(1, 1, 1)

Kit.SCREEN = SCREEN
Kit.CREAM = RC.cream
Kit.PEACH = Color3.fromHex("#F4ECE0") -- subtitles and what things do (the references: a warm white)
Kit.MUTED = Color3.fromHex("#CBBFB6") -- captions, empty slots, a placeholder
Kit.GOLD = Color3.fromHex("#FFCF45") -- values
Kit.INK = Color3.fromHex("#3A2208") -- lettering and icons on yellow
Kit.LINE = Color3.fromHex("#5B3B34") -- rules and dividers
Kit.SELECT = Color3.fromHex("#FFD86A") -- the picked card's rim
Kit.SELECT_GLOW = Color3.fromHex("#F2A23A")
Kit.RULE = Color3.fromHex("#D9A54E") -- gold rules under titles and between parts
Kit.RULE_BRIGHT = Color3.fromHex("#FFD36A") -- bright gold (the wheel's pegs, sparkles)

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
}) :: { [string]: Slot }
Kit.SPECIALTY = table.freeze({
	power = { text = "Power", icon = "hammer" },
	control = { text = "Control", icon = "crosshair" },
	luck = { text = "Luck", icon = "clover" },
	all = { text = "All-round", icon = "star" },
}) :: { [string]: { text: string, icon: string } }
-- what each slot does, in a line
Kit.SLOT_DOES = table.freeze({
	head = "More power drives the nail deeper.",
	handle = "More control widens the timing window.",
	socket = "More luck helps you find rarer materials.",
}) :: { [Slot]: string }

---------------------------------------------------------------------------
-- Words
---------------------------------------------------------------------------
-- "x1.4" as the references write it: "×1.4" (`decades`: how big when x
-- is math.huge, past what a number holds)
function Kit.times(x: number, decades: number?): string
	return (string.gsub(Format.times(x, decades), "^x", "×"))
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
		local power = Format.number(Parts.power(key), Parts.powerDecades(key))
		return Kit.SLOT_STAT_ICON.head, "Power", "+" .. power, power
	elseif slot == "handle" then
		local control = Kit.times(Parts.control(key))
		return Kit.SLOT_STAT_ICON.handle, "Control", control, control
	end
	local luck = Kit.times(Parts.luck(key), Parts.luckDecades(key))
	return Kit.SLOT_STAT_ICON.socket, "Luck", luck, luck
end

-- A part's rarity id.
function Kit.rarity(key: string): string
	return Materials.rarityOf(Parts.chance(key), Parts.decades(key)).id
end

-- A rarity's colour for lettering.
function Kit.rarityText(key: string): Color3
	return Forge.rarityText(Kit.rarity(key))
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
	if not props.FontFace and y1 - y0 <= 36 then
		props.FontFace = Forge.Fonts.softHeavy
	end
	return Forge.label(Forge.box(rect, x0, y0, x1, y1, props), (outline or 2) * 0.42)
end

-- A box measured on the seven UI references (whole-screen pixels, 1672 x
-- 941) in a page's own pixels: the page's sheet `sheet` is moved to
-- `place` on the stage, and on a 16:9 screen the stage starts right of the
-- sidebar and is centred on Forge.CONTENT_BOTTOM (Menu). Other shapes of
-- screen move the stage, and the box with it.
function Kit.fromScreen(
	place: Rect,
	sheet: Rect,
	x0: number,
	y0: number,
	x1: number,
	y1: number
): Rect
	local W, H = SCREEN.x1, SCREEN.y1
	local s = (W - Forge.SIDEBAR_WIDTH) / W
	local top = H / 2 - Forge.CONTENT_BOTTOM / 2 * s
	local kx = (sheet.x1 - sheet.x0) / (place.x1 - place.x0)
	local ky = (sheet.y1 - sheet.y0) / (place.y1 - place.y0)
	local function x(v: number): number
		return sheet.x0 + ((v - Forge.SIDEBAR_WIDTH) / s - place.x0) * kx
	end
	local function y(v: number): number
		return sheet.y0 + ((v - top) / s - place.y0) * ky
	end
	return Forge.rect(x(x0), y(y0), x(x1), y(y1))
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
	local wash = UI.new("Frame", {
		Name = "Focus",
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		BorderSizePixel = 0,
		Parent = button,
	}, { UI.corner(0.11) })
	local function tint(alpha: number)
		game:GetService("TweenService")
			:Create(wash, UI.Tweens.fast, { BackgroundTransparency = alpha })
			:Play()
	end
	-- a card or row with its own hover (Client.Motion marks it) is lit by
	-- that under the mouse; the wash still shows a gamepad's selection
	local function mouse(alpha: number)
		if not button:GetAttribute("MotionHover") then
			tint(alpha)
		end
	end
	button.MouseEnter:Connect(function()
		mouse(0.91)
	end)
	button.SelectionGained:Connect(function()
		tint(0.88)
	end)
	button.SelectionLost:Connect(function()
		tint(1)
	end)
	button.MouseLeave:Connect(function()
		mouse(1)
	end)
	button.MouseButton1Down:Connect(function()
		mouse(0.81)
	end)
	button.MouseButton1Up:Connect(function()
		mouse(1)
	end)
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

-- A page's ground at `at` (reference px on the screen). It has no fill,
-- rim or edge: the page's parts stand straight on the blurred, darkened
-- scene (Menu's dim), as the references have them, with no box round the
-- page. It is still the frame the page is built in.
function Kit.sheet(parent: GuiObject, at: Rect): Frame
	return UI.new(
		"Frame",
		Forge.box(SCREEN, at.x0, at.y0, at.x1, at.y1, {
			Name = "Sheet",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Parent = parent,
		})
	) :: Frame
end

-- A thin gold line from x0 to x1 at height y (reference px in `rect`),
-- faded out at both ends: between rows.
function Kit.fade(
	parent: GuiObject,
	rect: Rect,
	x0: number,
	x1: number,
	y: number,
	z: number?
): Frame
	local line = Kit.box(parent, rect, x0, y - 0.9, x1, y + 0.9, {
		Name = "Rule",
		BackgroundColor3 = Kit.RULE,
		BackgroundTransparency = 0.52,
		ZIndex = z or 3,
	})
	UI.new("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.18, 0.2),
			NumberSequenceKeypoint.new(0.82, 0.2),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Parent = line,
	})
	return line
end

-- A gold rule: the faded line, under a title and between the parts of a
-- column. No diamond at its middle (request: "Remove the diamond dot in
-- menu seperators").
function Kit.rule(
	parent: GuiObject,
	rect: Rect,
	x0: number,
	x1: number,
	y: number,
	z: number?
): Frame
	return Kit.fade(parent, rect, x0, x1, y, z)
end

-- How a raised box looks: its fill and its rim, top to bottom.
export type RaisedLook = { fill: ColorSequence, rim: ColorSequence }
-- The references' cards are dark navy slate with a slate-blue rim, lit
-- along the top and bottom edges (measured on the materials reference:
-- top rim about #668ABD, sides #42526C, bottom #7088AD).
Kit.CARD = {
	fill = ColorSequence.new({ kp(0, "#212635"), kp(0.5, "#1B1F2A"), kp(1, "#171A24") }),
	rim = ColorSequence.new({
		kp(0, "#6E90C4"),
		kp(0.18, "#4D6084"),
		kp(0.82, "#4A5C80"),
		kp(1, "#7690BA"),
	}),
} :: RaisedLook
-- the Build page's slot cards and boxes: the same, a touch warmer
Kit.BUILD = {
	fill = ColorSequence.new({ kp(0, "#4E2E25"), kp(1, "#3B221C") }),
	rim = ColorSequence.new({ kp(0, "#E3B067"), kp(0.15, "#BC8748"), kp(1, "#99683B") }),
} :: RaisedLook
-- How see-through a raised box is: the references' cards hardly let the
-- scene through.
local RAISED_SEE = 0.1

-- Makes `holder` (a see-through frame) a raised box: a shadow under it and
-- the box over it. Returns the box (put its contents in it) and its rim.
function Kit.raise(holder: Frame, radius: number, look: RaisedLook?): (Frame, UIStroke)
	local l = look or Kit.CARD
	local shadow = UI.new("Frame", {
		Name = "Shadow",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromHex("#120604"),
		BackgroundTransparency = 0.6,
		BorderSizePixel = 0,
		ZIndex = 1,
		Parent = holder,
	}) :: Frame
	Forge.corner(shadow, radius)
	shadow.BackgroundTransparency = 0.83
	Forge.shift(shadow, 0, 3)
	local body = UI.new("Frame", {
		Name = "Body",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = WHITE,
		BackgroundTransparency = RAISED_SEE,
		BorderSizePixel = 0,
		ZIndex = 2,
		Parent = holder,
	}) :: Frame
	UI.new("UIGradient", { Name = "Fill", Color = l.fill, Rotation = 90, Parent = body })
	Forge.corner(body, radius)
	local rim = Forge.goldRim(body, l.rim, 1)
	rim.Transparency = 0.83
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
-- Potions (the Market and Potions pages)
---------------------------------------------------------------------------
Kit.GLASS = Color3.fromHex("#F4E9F0") -- a flask's glass

function Kit.tierColor(tier: number): Color3
	return Color3.fromHex(Config.POTION_TIERS[tier].color)
end

function Kit.kindColor(kind: string): Color3
	local def = Config.POTION_KIND_BY_ID[kind]
	return if def then Color3.fromHex(def.color) else Kit.CREAM
end

-- "Luck Potion" (the tier shows apart)
function Kit.shortName(potion: Types.PotionDef): string
	local kind = Config.POTION_KIND_BY_ID[potion.kind]
	return `{if kind then kind.name else potion.kind} Potion`
end

-- A potion of `kind` at a reference box: that kind's 3D bottle
-- (Client.ShopModels) once the meshes are in, a flask drawn in its colour
-- until then. Without a kind it stays a cream flask until Kit.potionKind
-- gives it one.
function Kit.potionIcon(parent: GuiObject, r: Rect, at: Rect, kind: string?): Frame
	local box = Forge.refIcon("potion", r, at.x0, at.y0, at.x1, at.y1, {
		Color = Kit.GLASS,
		Accent = if kind then Kit.kindColor(kind) else Kit.CREAM,
		ZIndex = 4,
		Parent = parent,
	})
	ShopModels.potion(box, kind)
	return box
end

-- Shows potion kind `kind` in a Kit.potionIcon: its bottle, or the drawn
-- flask in its colour.
function Kit.potionKind(icon: Frame, kind: string)
	Forge.recolorIcon(icon, Kit.GLASS, Kit.kindColor(kind))
	ShopModels.setKind(icon, kind)
end

-- Soft lettering `size` reference px high (what a thing does), wrapped.
function Kit.soft(
	parent: GuiObject,
	r: Rect,
	at: Rect,
	size: number,
	props: { [string]: any }
): TextLabel
	props.FontFace = Forge.Fonts.soft
	if props.TextWrapped == nil then
		props.TextWrapped = true
	end
	props.TextColor3 = props.TextColor3 or Kit.PEACH
	props.ZIndex = props.ZIndex or 4
	local label = Kit.word(parent, r, at.x0, at.y0, at.x1, at.y1, props, 1)
	Forge.textSize(label, size)
	return label
end

---------------------------------------------------------------------------
-- Material cubes (in the holders the slabs had)
---------------------------------------------------------------------------
-- Shows a part's material as its cube (Forge.showCube) filling `holder`,
-- unless it already does; nil clears it.
-- `live`: its material's glow, overlays and drifting colour show too
-- (Client.LiveLook). Grid cards ask for it too: a re-pointed card's old
-- viewport goes with ClearAllChildren, and LiveLook drops a look whose
-- part has left and rests one whose viewport is off screen.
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
	-- fewer, bigger cards on a phone (a compact page, Kit.COMPACT), so
	-- names held at the text floor (Forge.TEXT_FLOOR) still fit a card
	compactColumns: number?,
	make: (scroll: ScrollingFrame, index: number) -> Card,
	fill: (card: Card, key: string) -> (),
}
export type Grid = {
	scroll: ScrollingFrame,
	rect: Rect, -- the scroll's box, reference px
	parent: Rect, -- the box of what it sits in, reference px
	spec: GridSpec,
	cards: { Card },
	keys: { string },
}

-- Below this scale a page is compact (a phone: 0.39 on a 390 pt tall
-- one; an iPad's is 0.61). Request "Fix all 3"; the 0.5 is a call.
Kit.COMPACT = 0.5

-- A grid's columns and card cell (reference px) at scale `k`: on a compact
-- page a grid with compactColumns shows that many, each card grown so the
-- row still spans the grid.
function Kit.cells(spec: GridSpec, k: number): (number, number, number, number, number)
	local compact = spec.compactColumns
	if compact and k > 0 and k < Kit.COMPACT then
		local grow = spec.columns / compact
		return compact, spec.cardW * grow, spec.cardH * grow, spec.gapX * grow, spec.gapY * grow
	end
	return spec.columns, spec.cardW, spec.cardH, spec.gapX, spec.gapY
end

-- Every grid, so a tall screen can lengthen them all (Kit.setSpare).
local grids: { Grid } = {}
-- How far (reference px) a grid may run on below where it ends on a screen
-- of the references' shape: the height a tall screen (an iPad) has spare
-- under the pages (Menu).
local spare = 0

-- The page `scroll` is on, as the stage holds it (Menu).
local function pageOf(scroll: Instance): GuiObject?
	local node: Instance? = scroll
	while node and node.Parent do
		if node.Parent.Name == "Stage" and node:IsA("GuiObject") then
			return node
		end
		node = node.Parent
	end
	return nil
end

-- Calls `apply(true)` while `object`'s page is compact (a phone, under
-- Kit.COMPACT) and `apply(false)` while it isn't: once its size is known,
-- then each time a turn or a resize crosses the line. `object` must already
-- sit on a page (Menu builds the pages on the stage first).
function Kit.whenCompact(object: Instance, apply: (boolean) -> ())
	local page = pageOf(object)
	if not page then
		return
	end
	local last: boolean? = nil
	local function check()
		local height = page.AbsoluteSize.Y
		if height <= 0 then
			return
		end
		local now = height / Forge.SCREEN.y1 < Kit.COMPACT
		if now ~= last then
			last = now
			apply(now)
		end
	end
	page:GetPropertyChangedSignal("AbsoluteSize"):Connect(check)
	check()
end

-- A grid's box with the spare height added, less however far its page
-- was moved down to stay centred (a page with no list is).
local function stretch(grid: Grid)
	local at, parent = grid.rect, grid.parent
	local page = pageOf(grid.scroll)
	local moved = if page then page.Position.Y.Scale * Forge.SCREEN.y1 else 0
	local extra = math.max(spare - moved, 0)
	local w, h = parent.x1 - parent.x0, parent.y1 - parent.y0
	grid.scroll.Size = UDim2.fromScale((at.x1 - at.x0) / w, (at.y1 - at.y0 + extra) / h)
end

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
	local grid: Grid =
		{ scroll = scroll, rect = at, parent = rect, spec = spec, cards = {}, keys = {} }
	local rows = math.ceil((at.y1 - at.y0) / (spec.cardH + spec.gapY)) + 1
	for i = 1, rows * spec.columns do
		grid.cards[i] = spec.make(scroll, i)
	end
	table.insert(grids, grid)
	stretch(grid)
	local previous = -1
	local function layout()
		previous = -1
		Kit.layout(grid)
	end
	scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
		-- cards keep the size the grid's width gives them (a lengthened
		-- grid shows more rows, not bigger cards)
		local k = scroll.AbsoluteSize.X / (at.x1 - at.x0)
		local _, _, cardH, _, gapY = Kit.cells(spec, k)
		local step = k * (cardH + gapY)
		if step <= 0 then
			return
		end
		local row = math.floor(scroll.CanvasPosition.Y / step)
		if row ~= previous then
			previous = row
			Kit.layout(grid)
		end
	end)
	scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
	return grid
end

-- Lets every grid run on `extra` reference px below where it ends (a
-- tall screen's spare height; 0 on a screen of the references' shape).
-- Call once the pages are where they stand.
function Kit.setSpare(extra: number)
	spare = math.max(extra, 0)
	for _, grid in grids do
		stretch(grid)
	end
end

-- Points a grid's pooled cards at the keys in view.
function Kit.layout(grid: Grid)
	local scroll, rect, spec = grid.scroll, grid.rect, grid.spec
	local k = scroll.AbsoluteSize.X / (rect.x1 - rect.x0)
	if k <= 0 then
		return
	end
	local columns, cardW, cardH, gapX, gapY = Kit.cells(spec, k)
	local stepX, stepY = cardW + gapX, (cardH + gapY) * k
	-- enough pooled cards for every row a lengthened grid shows
	local need = (math.ceil(scroll.AbsoluteSize.Y / stepY) + 1) * columns
	if #grid.cards < need then
		while #grid.cards < need do
			local i = #grid.cards + 1
			grid.cards[i] = spec.make(scroll, i)
			Forge.flatten(grid.cards[i].holder)
		end
		-- the new cards lose their inner borders as the first ones did
		-- (Menu flattens the whole menu once it is built)
		local node: Instance? = scroll
		while node do
			if node:GetAttribute("Bordered") == true then
				Forge.flatten(node)
				break
			end
			node = node.Parent
		end
	end
	local rows = math.ceil(#grid.keys / columns)
	scroll.CanvasSize = UDim2.fromOffset(0, (spec.top + gapY) * k + rows * stepY)
	local firstRow = math.max(0, math.floor(scroll.CanvasPosition.Y / stepY))
	local left = ((rect.x1 - rect.x0) - columns * cardW - (columns - 1) * gapX) / 2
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
			card.holder.Size = UDim2.fromOffset(cardW * k, cardH * k)
			spec.fill(card, key)
		end
	end
end

return Kit
