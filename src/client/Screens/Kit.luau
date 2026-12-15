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
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Effects = require(Shared.Logic.Effects)
local Format = require(Shared.Logic.Format)
local Materials = require(Shared.Logic.Materials)
local Parts = require(Shared.Logic.Parts)
local TextureIds = require(Shared.TextureIds)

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
Kit.RULE = Color3.fromHex("#D9A54E") -- gold rules under titles and between parts
Kit.RULE_BRIGHT = Color3.fromHex("#FFD36A") -- a rule's diamond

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
	local line = Kit.box(parent, rect, x0, y - 1.25, x1, y + 1.25, {
		Name = "Rule",
		BackgroundColor3 = Kit.RULE,
		BackgroundTransparency = 0,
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

-- A gold rule: the faded line with a small gold diamond at its middle (or
-- at `diamondX`), under a title and between the parts of a column, as the
-- references draw them.
function Kit.rule(
	parent: GuiObject,
	rect: Rect,
	x0: number,
	x1: number,
	y: number,
	diamondX: number?,
	z: number?
): Frame
	local line = Kit.fade(parent, rect, x0, x1, y, z)
	local cx = diamondX or (x0 + x1) / 2
	local diamond = Kit.box(parent, rect, cx - 7, y - 7, cx + 7, y + 7, {
		Name = "Diamond",
		BackgroundColor3 = Kit.RULE_BRIGHT,
		BackgroundTransparency = 0,
		Rotation = 45,
		ZIndex = (z or 3) + 1,
	})
	Forge.corner(diamond, 2)
	return line
end

-- How a raised box looks: its fill and its rim, top to bottom.
export type RaisedLook = { fill: ColorSequence, rim: ColorSequence }
Kit.CARD = {
	fill = ColorSequence.new({ kp(0, "#4A2A22"), kp(0.5, "#3E231C"), kp(1, "#361E18") }),
	rim = ColorSequence.new({
		kp(0, "#E0AD62"),
		kp(0.15, "#B98446"),
		kp(0.85, "#94653A"),
		kp(1, "#A8763F"),
	}),
} :: RaisedLook
-- the Build page's slot cards and boxes: the same, a touch warmer
Kit.BUILD = {
	fill = ColorSequence.new({ kp(0, "#4E2E25"), kp(1, "#3B221C") }),
	rim = ColorSequence.new({ kp(0, "#E3B067"), kp(0.15, "#BC8748"), kp(1, "#99683B") }),
} :: RaisedLook
-- How see-through a raised box is: the blurred scene shows faintly through
-- it, as through the references' cards.
local RAISED_SEE = 0.2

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
	Forge.shift(shadow, 0, 6)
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

-- A soft dark patch behind lettering and the parts that matter, as the
-- references paint them: evenly dark in the middle, fading to nothing at
-- its edges (a white nine-slice disc, tinted), so it has no edge or corner
-- of its own. It sits under everything else in `parent` (ZIndex 0).
Kit.SHADE = Color3.fromHex("#0B0503")

-- How much the UIScales on `gui` and above it (to its ScreenGui) enlarge it.
local function scaleAbove(gui: Instance): number
	local s = 1
	local node: Instance? = gui
	while node and not node:IsA("LayerCollector") do
		local scale = node:FindFirstChildOfClass("UIScale")
		if scale then
			s *= scale.Scale
		end
		node = node.Parent
	end
	return s
end

-- Where a label's text is drawn on screen (not its box): its TextBounds
-- placed by its alignment inside its padding; first nil when it has no text.
local function textArea(label: TextLabel | TextBox): (number?, number, number, number)
	if label.Text == "" then
		return nil, 0, 0, 0
	end
	local pos, size = label.AbsolutePosition, label.AbsoluteSize
	local x0, y0, w, h = pos.X, pos.Y, size.X, size.Y
	local s = scaleAbove(label)
	local padding = label:FindFirstChildOfClass("UIPadding")
	if padding then
		local function inset(u: UDim, along: number): number
			return u.Scale * along + u.Offset * s
		end
		local left, right = inset(padding.PaddingLeft, w), inset(padding.PaddingRight, w)
		local top, bottom = inset(padding.PaddingTop, h), inset(padding.PaddingBottom, h)
		x0, y0, w, h = x0 + left, y0 + top, w - left - right, h - top - bottom
	end
	local bounds = label.TextBounds
	local bw, bh = bounds.X, bounds.Y
	-- under a UIScale (Forge.display zooms its text 3x) TextBounds may be
	-- unscaled: text that fits its box can't be taller than the box was
	-- before scaling, so a height within that is scaled up here
	if s ~= 1 and bh <= h / s * 1.05 + 1 then
		bw, bh = bw * s, bh * s
	end
	bw, bh = math.min(bw, w), math.min(bh, h)
	if bw <= 0 or bh <= 0 then
		return nil, 0, 0, 0
	end
	local xAlign, yAlign = label.TextXAlignment, label.TextYAlignment
	local tx = if xAlign == Enum.TextXAlignment.Left
		then x0
		elseif xAlign == Enum.TextXAlignment.Right then x0 + w - bw
		else x0 + (w - bw) / 2
	local ty = if yAlign == Enum.TextYAlignment.Top
		then y0
		elseif yAlign == Enum.TextYAlignment.Bottom then y0 + h - bh
		else y0 + (h - bh) / 2
	return tx, ty, tx + bw, ty + bh
end

-- Lettering counts by its drawn text; a button by its whole box (its pill).
local function isText(gui: Instance): boolean
	return gui:IsA("TextLabel") or gui:IsA("TextBox")
end

-- A bare frame draws nothing itself: it counts by what is in it. An icon's
-- box (Forge.icon) counts whole: its glyph fills it.
local function isBare(gui: Instance): boolean
	return gui.ClassName == "Frame"
		and (gui :: Frame).BackgroundTransparency >= 1
		and gui:GetAttribute("Icon") == nil
end

-- A soft dark patch that hugs `items` (GuiObjects under `parent`): it
-- covers what they show (a label's drawn text and any icon beside it, the
-- rows of a scrolling list that are in view, what a bare frame holds, any
-- other item's box: a button counts whole) and `pad` reference px more
-- each side. It fades
-- out over `feather` reference px from its rim (1.4 pads unless given),
-- so the fade's soft tail lies in the pad and everything it backs is
-- still at least about 80% as dark as its middle. It refits whenever an
-- item moves, resizes, shows, hides or changes its text; with nothing
-- shown it hides. `strength` is how dark its middle is (0..1).
function Kit.shadeFit(
	parent: GuiObject,
	items: { GuiObject },
	strength: number?,
	pad: number?,
	feather: number?
): ImageLabel
	local margin = pad or 40
	local soft = feather or margin * 1.4
	local shade = UI.new("ImageLabel", {
		Name = "Shade",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Image = TextureIds.UiShade or "",
		ImageColor3 = Kit.SHADE,
		ImageTransparency = 1 - (strength or 0.5),
		ScaleType = Enum.ScaleType.Slice,
		-- selene: allow(undefined_variable) -- Roblox's Rect, missing from selene's std
		SliceCenter = Rect.new(127, 127, 129, 129),
		Visible = false,
		ZIndex = 0,
		Parent = parent,
	}) :: ImageLabel
	Forge.slice(shade, soft, 128)

	-- shown: it and everything between it and `parent` are visible
	local function shown(item: GuiObject): boolean
		local node: Instance? = item
		while node and node ~= parent do
			if node:IsA("GuiObject") and not node.Visible then
				return false
			end
			node = node.Parent
		end
		return node == parent
	end

	local queued = false
	local function fit()
		queued = false
		local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
		local added = 0
		local function add(a: number, b: number, c: number, d: number)
			x0, y0, x1, y1 = math.min(x0, a), math.min(y0, b), math.max(x1, c), math.max(y1, d)
			added += 1
		end
		local function addBox(gui: GuiObject)
			local pos, size = gui.AbsolutePosition, gui.AbsoluteSize
			if size.X > 0 and size.Y > 0 then
				add(pos.X, pos.Y, pos.X + size.X, pos.Y + size.Y)
			end
		end
		local function measure(gui: GuiObject)
			if gui:IsA("ScrollingFrame") then
				local pos, size = gui.AbsolutePosition, gui.AbsoluteSize
				for _, row in gui:GetChildren() do
					if row:IsA("GuiObject") and row.Visible then
						local rp, rs = row.AbsolutePosition, row.AbsoluteSize
						local a, b = math.max(rp.X, pos.X), math.max(rp.Y, pos.Y)
						local c = math.min(rp.X + rs.X, pos.X + size.X)
						local d = math.min(rp.Y + rs.Y, pos.Y + size.Y)
						if c > a and d > b then
							add(a, b, c, d)
						end
					end
				end
			elseif isText(gui) then
				local a, b, c, d = textArea(gui :: TextLabel)
				if a then
					add(a, b, c, d)
				end
				local icon = gui:FindFirstChild("TextIcon")
				if icon and icon:IsA("GuiObject") and icon.Visible then
					addBox(icon)
				end
			elseif isBare(gui) then
				local before = added
				for _, child in gui:GetChildren() do
					if child:IsA("GuiObject") and child.Visible and child.Name ~= "Shade" then
						measure(child)
					end
				end
				-- nothing measurable inside (an icon drawn some other way):
				-- its own box
				if added == before then
					addBox(gui)
				end
			else
				addBox(gui)
			end
		end
		for _, item in items do
			if shown(item) then
				measure(item)
			end
		end
		local pos, size = parent.AbsolutePosition, parent.AbsoluteSize
		if x1 <= x0 or y1 <= y0 or size.X < 1 or size.Y < 1 then
			shade.Visible = false
			return
		end
		local m = margin * Forge.k
		local w, h = x1 - x0 + 2 * m, y1 - y0 + 2 * m
		shade.Position = UDim2.fromScale((x0 - m - pos.X) / size.X, (y0 - m - pos.Y) / size.Y)
		shade.Size = UDim2.fromScale(w / size.X, h / size.Y)
		-- the fade's corners can't be wider than half the patch
		Forge.slice(shade, math.min(soft * Forge.k, w / 2, h / 2) / Forge.k, 128)
		shade.Visible = true
	end
	local function queue()
		if not queued then
			queued = true
			task.defer(fit)
		end
	end

	-- every signal belongs to the page these live in: they go with it
	local watched: { [Instance]: boolean } = {}
	local function watch(gui: Instance, props: { string })
		for _, prop in props do
			gui:GetPropertyChangedSignal(prop):Connect(queue)
		end
	end
	watch(parent, { "AbsolutePosition", "AbsoluteSize" })
	local function watchItem(gui: GuiObject)
		watch(gui, { "AbsolutePosition", "AbsoluteSize", "Visible" })
		if isText(gui) then
			watch(gui, { "Text", "TextBounds" })
		elseif gui:IsA("ScrollingFrame") then
			watch(gui, { "CanvasPosition" })
			for _, row in gui:GetChildren() do
				if row:IsA("GuiObject") then
					watch(row, { "Visible", "AbsolutePosition", "AbsoluteSize" })
				end
			end
		elseif isBare(gui) then
			for _, child in gui:GetChildren() do
				if child:IsA("GuiObject") and child.Name ~= "Shade" then
					watchItem(child)
				end
			end
		end
	end
	for _, item in items do
		watchItem(item)
		local node = item.Parent
		while node and node ~= parent do
			if node:IsA("GuiObject") and not watched[node] then
				watched[node] = true
				watch(node, { "Visible" })
			end
			node = node.Parent
		end
	end
	queue()
	return shade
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

-- A flask at a reference box, its liquid `accent`.
function Kit.potionIcon(parent: GuiObject, r: Rect, at: Rect, accent: Color3): Frame
	return Forge.refIcon("potion", r, at.x0, at.y0, at.x1, at.y1, {
		Color = Kit.GLASS,
		Accent = accent,
		ZIndex = 4,
		Parent = parent,
	})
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

-- A small pill for a tier's (or a pack's) word, in its colour, as the
-- references mark a potion's rarity. Paint it with Kit.paintTag.
function Kit.tierTag(parent: GuiObject, r: Rect, at: Rect): (Frame, TextLabel)
	local frame = Forge.inset(
		Forge.box(r, at.x0, at.y0, at.x1, at.y1, {
			Name = "TierTag",
			BackgroundColor3 = WHITE,
			ZIndex = 4,
			Parent = parent,
		}),
		WHITE,
		WHITE,
		(at.y1 - at.y0) / 2,
		2
	)
	local word = Kit.word(frame, at, at.x0 + 10, at.y0 + 6, at.x1 - 10, at.y1 - 6, {
		Name = "Word",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 5,
	}, 1.2)
	return frame, word
end

function Kit.paintTag(frame: Frame, word: TextLabel, text: string, color: Color3)
	frame.BackgroundColor3 = color:Lerp(Color3.fromHex("#1E0E0A"), 0.62)
	local rim = frame:FindFirstChild("Rim")
	if rim and rim:IsA("UIStroke") then
		rim.Color = color
	end
	word.Text = text
	word.TextColor3 = color:Lerp(WHITE, 0.3)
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
