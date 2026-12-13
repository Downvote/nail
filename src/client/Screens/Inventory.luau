--!strict
-- The two sidebar pages for the player's one hammer and its parts, in the
-- look of the old Hammers screen's reference: a back button and a banner
-- along the top (the menu draws the coin pill), dark brown panels below.
--
--   Hammer     Head (Power) + Handle (Control) + Socket (Luck & Ability)
--              on the left, with Remove (the picked slot's part back into
--              your materials) and Auto Add (Build.autoFit: the best parts
--              you have). In the middle, the hammer as it is: its name,
--              stars, a turning preview, Power / Control / Luck and its
--              ability, with what the ability does. On the right, your
--              materials, best first for the slot picked; tapping one puts
--              it in that slot (the part that was there goes back) and
--              moves on to the next empty slot.
--   Materials  Your materials, rarest first, on the left. On the right,
--              the picked one: its slab, rarity, how many you have, what it
--              gives as a head, a handle and a socket, what its ability
--              does, and a button to put it in the hammer.
--
-- Everything is placed in the reference's pixels (Forge.box on the
-- 1672 x 941 screen). The grids draw only the cards in view (a few pooled
-- ones re-pointed as they scroll), so hundreds of materials cost no more
-- than a page of them. While no page shows, a changed profile waits until
-- one opens. Every change goes to the server (Actions.fit); the page shows
-- the hammer when the server's profile comes back.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local Effects = require(Shared.Logic.Effects)
local Format = require(Shared.Logic.Format)
local Materials = require(Shared.Logic.Materials)
local Build = require(Shared.Logic.Build)
local Parts = require(Shared.Logic.Parts)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Actions = require(Client.Actions)
local Sounds = require(Client.Sounds)

type HammerData = Types.HammerData
type Profile = Types.Profile
type Slot = Types.Slot
type Rect = Forge.Rect

export type Page = "hammer" | "materials"
type Card = {
	frame: Frame,
	rim: UIStroke,
	slab: Frame,
	name: TextLabel,
	stat: TextLabel,
	count: TextLabel,
	index: number?,
	material: string?, -- whose slab is showing
}
-- a scrolling grid of material cards
type Grid = {
	scroll: ScrollingFrame,
	rect: Rect, -- the scroll's box, reference px
	columns: number,
	cardW: number,
	cardH: number,
	gap: number,
	cards: { Card },
	keys: { string },
	onPick: (key: string) -> (),
	slot: () -> Slot?, -- the slot whose stat the cards show
	picked: () -> string?, -- the card ringed in gold
	compare: boolean, -- show which beat the hammer's part in that slot
}
-- the hammer's card: name, stars, preview, stats and ability
type Detail = {
	name: TextLabel,
	stars: { Frame },
	preview: Frame,
	statValues: { TextLabel },
	abilityValue: TextLabel,
	abilityText: TextLabel,
	shown: Forge.Shown?,
}
type SlotView = {
	button: TextButton,
	icon: Frame,
	plus: Frame,
	slab: Frame,
	part: TextLabel,
	label: TextLabel,
	rim: UIStroke,
	material: string?,
}

local Inventory = {}

local SCREEN = Forge.SCREEN
local RC = Forge.REF_C
local CREAM = RC.cream
local MUTED = Color3.fromHex("#C9AE9C")
local GOLD_TEXT = Color3.fromHex("#FFD24A")
local BETTER = Color3.fromHex("#9BE07A")
local PEACH = Color3.fromHex("#E9C3AD")
local PANEL_TOP = Color3.fromHex("#3B2624")
local PANEL_BOTTOM = Color3.fromHex("#321F1E")
local INSET = Color3.fromHex("#2A1A19")
local INSET_RIM = Color3.fromHex("#574038")

-- Where the panels stand on each page (reference px). Materials: a list on
-- the left and a card on the right; Hammer: three panels across.
local LIST_PANEL = Forge.rect(27, 123, 1156, 885)
local CARD_PANEL = Forge.rect(1176, 123, 1660, 885)
local SLOTS_PANEL = Forge.rect(27, 135, 710, 872)
local HAMMER_PANEL = Forge.rect(730, 123, 1214, 885)
local PICK_PANEL = Forge.rect(1234, 135, 1660, 872)

-- The hammer card is laid out in the box it had beside the old lists, and
-- the slots in theirs; both are moved into place once built.
local CENTRE = Forge.rect(471, 123, 955, 885)
local RIGHT = Forge.rect(977, 135, 1660, 872)

-- a material card, in its own box (cards of other sizes scale it)
local CARD = Forge.rect(0, 0, 200, 172)
local STARS_MAX = 8

local SLOTS: { { slot: Slot, x0: number, icon: string, stat: string } } = {
	{ slot = "head", x0 = 1028, icon = "partHead", stat = "Power" },
	{ slot = "handle", x0 = 1236, icon = "partHandle", stat = "Control" },
	{ slot = "socket", x0 = 1445, icon = "partSocket", stat = "Luck & Ability" },
}
local SLOT_ICONS: { [Slot]: string } =
	{ head = "partHead", handle = "partHandle", socket = "partSocket" }
local SLOT_W = 164
local SLOT_Y0, SLOT_Y1 = 337, 537

-- the slot a material goes in when no slot is picked: its specialty's
local SPECIALTY_SLOT: { [string]: Slot } = {
	power = "head",
	control = "handle",
	luck = "socket",
	ability = "socket",
}

-- what's showing
local current: Page? = nil
local activeSlot: Slot? = nil -- the slot the picker is choosing for
local matSelected: string? = nil -- a stash key

local roots: { [Page]: Frame } = {}
local refs: { [string]: any } = {}
local slotViews: { [Slot]: SlotView } = {}
local grids: { [string]: Grid } = {}
local details: { [string]: Detail } = {}

local rebuild: () -> ()

---------------------------------------------------------------------------
-- Small parts
---------------------------------------------------------------------------
local function word(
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

local function box(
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

-- Places a frame built for one reference box at another.
local function moveTo(frame: GuiObject, rect: Rect)
	frame.Position, frame.Size = Forge.at(SCREEN, rect.x0, rect.y0, rect.x1, rect.y1)
end

-- The reference's panels: flat dark brown, a thin peach rim, no glow. The
-- lists go without the rim ("remove the outermost border for the leftmost
-- tab and the rightmost tab"); the cards keep it.
local function panel(
	parent: GuiObject,
	rect: Rect,
	name: string,
	radius: number?,
	rimless: boolean?
): Frame
	local frame = Forge.inset(
		Forge.box(SCREEN, rect.x0, rect.y0, rect.x1, rect.y1, {
			Name = name,
			BackgroundColor3 = Color3.new(1, 1, 1),
			Parent = parent,
		}),
		Color3.new(1, 1, 1),
		PEACH,
		radius or 30,
		3
	)
	UI.new("UIGradient", {
		Color = ColorSequence.new(PANEL_TOP, PANEL_BOTTOM),
		Rotation = 90,
		Parent = frame,
	})
	local rim = frame:FindFirstChild("Rim")
	if rimless and rim then
		rim:Destroy()
	end
	return frame
end

-- A darker box inside a panel, with a soft rim.
local function inset(parent: GuiObject, rect: Rect, at: Rect, name: string, radius: number): Frame
	return Forge.inset(
		Forge.box(rect, at.x0, at.y0, at.x1, at.y1, {
			Name = name,
			BackgroundColor3 = INSET,
			Parent = parent,
		}),
		INSET,
		INSET_RIM,
		radius,
		2
	)
end

local function icon(
	name: string,
	parent: GuiObject,
	rect: Rect,
	x0: number,
	y0: number,
	x1: number,
	y1: number,
	color: Color3
): Frame
	return Forge.refIcon(name, rect, x0, y0, x1, y1, {
		Color = color,
		ZIndex = parent.ZIndex + 1,
		Parent = parent,
	})
end

-- An invisible button over the whole of `parent`.
local function hit(parent: GuiObject, onClick: () -> ()): TextButton
	local button = UI.new("TextButton", {
		Name = "Hit",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		ZIndex = parent.ZIndex + 2,
		Parent = parent,
	}) :: TextButton
	button.Activated:Connect(onClick)
	return button
end

-- A pill with an icon at its left and its word beside it, at `at` in `rect`.
local function iconPill(
	parent: GuiObject,
	rect: Rect,
	at: Rect,
	text: string,
	iconName: string,
	style: Forge.PillStyle,
	onClick: () -> ()
): (TextButton, Frame, (boolean) -> ())
	local button, setEnabled = Forge.pill(
		Forge.box(rect, at.x0, at.y0, at.x1, at.y1, {
			Name = text,
			Text = text,
			ZIndex = parent.ZIndex + 1,
			Parent = parent,
		}),
		style,
		onClick,
		18
	)
	local label = button:FindFirstChild("Label") :: TextLabel
	label.AnchorPoint = Vector2.new(0, 0.5)
	label.Position = UDim2.fromScale(0.44, 0.5)
	label.Size = UDim2.fromScale(0.52, 0.5)
	label.TextXAlignment = Enum.TextXAlignment.Left
	local glyph = Forge.icon(iconName, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(0.4, 0.5),
		Size = UDim2.fromScale(0.82, 0.82),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Color = CREAM,
		ZIndex = button.ZIndex + 1,
		Parent = button,
	})
	return button, glyph, setEnabled
end

-- Restyles a pill and its icon (dark on yellow).
local function stylePill(button: TextButton, glyph: Frame?, style: Forge.PillStyle)
	Forge.stylePill(button, style)
	if glyph then
		Forge.recolorIcon(glyph, if style == "yolk" then Color3.fromHex("#3A2208") else CREAM)
	end
end

-- Stars in a row, as many as `count`, sized to fit `width` reference px.
local function setStars(
	stars: { Frame },
	count: number,
	rect: Rect,
	x0: number,
	y0: number,
	width: number
)
	local size = math.min(34, width / math.max(count, 1))
	for i, star in stars do
		star.Visible = i <= count
		if i <= count then
			local x = x0 + (i - 1) * size
			star.Position, star.Size = Forge.at(rect, x, y0, x + size * 0.94, y0 + size * 0.94)
		end
	end
end

local function makeStars(parent: GuiObject, rect: Rect, z: number): { Frame }
	local stars = {}
	for i = 1, STARS_MAX do
		stars[i] = Forge.icon("star", {
			Name = `Star{i}`,
			Position = Forge.at(rect, rect.x0, rect.y0, rect.x0 + 1, rect.y0 + 1),
			Color = Forge.ICON_GOLD,
			ZIndex = z,
			Visible = false,
			Parent = parent,
		})
	end
	return stars
end

-- What's in a slot of the player's hammer (nil: empty).
local function inSlot(profile: Profile, slot: Slot): string?
	local key = (profile.hammer :: any)[slot]
	return if Parts.valid(key) then key else nil
end

-- How many of `key` the stash holds (the hammer's own parts are not in it).
local function available(profile: Profile, key: string): number
	return (profile.materials or {})[key] or 0
end

-- What a part gives in a slot, in words ("Power 12", "Luck x2.0 + Ability").
local function slotStat(key: string, slot: Slot): string
	if slot == "head" then
		return `Power {Format.number(Parts.power(key))}`
	elseif slot == "handle" then
		return `Control {Format.times(Parts.control(key))}`
	end
	local text = `Luck {Format.times(Parts.luck(key))}`
	return if #Parts.effects(key) > 0 then text .. " + Ability" else text
end

-- A socket part's ability, by name, or nil.
local function abilityOf(key: string): string?
	local material = Parts.parse(key)
	if not material then
		return nil
	end
	return Effects.title(Parts.effects(key), material.effectName)
end

-- What abilities do, in sentences (Effects.describe), one to a line.
local function describeAll(effects: { Types.EffectDef }): string
	local lines = {}
	for _, effect in effects do
		local line = Effects.describe(effect)
		if line ~= "" then
			table.insert(lines, line)
		end
	end
	return table.concat(lines, "\n")
end

local function nameColor(key: string): Color3
	local _, mutation = Parts.parse(key)
	return if mutation then Color3.fromHex(mutation.color):Lerp(CREAM, 0.25) else CREAM
end

-- "x1.4" as the hammer card writes it: "1.4×"
local function timesSign(x: number): string
	return (string.gsub(Format.times(x), "^x(.*)$", "%1×"))
end

local function rarityName(id: string): string
	return string.upper(string.sub(id, 1, 1)) .. string.sub(id, 2)
end

-- The slot a material goes in by itself: its specialty's, or for an
-- all-rounder the first empty one (else the head).
local function slotFor(profile: Profile, key: string): Slot
	local material = Parts.parse(key)
	local special = material and SPECIALTY_SLOT[material.specialty]
	if special then
		return special
	end
	for _, s in Parts.SLOTS do
		if not inSlot(profile, s) then
			return s
		end
	end
	return "head"
end

---------------------------------------------------------------------------
-- Top: back, the banner
---------------------------------------------------------------------------
local function buildTop(root: Frame, title: string, iconName: string)
	local back = Forge.inset(
		Forge.box(SCREEN, 25, 15, 115, 90, {
			Name = "Back",
			BackgroundColor3 = Color3.fromHex("#2C1C1B"),
			Parent = root,
		}),
		Color3.fromHex("#2C1C1B"),
		Color3.fromHex("#6A4C44"),
		20,
		2.5
	)
	icon("arrowBack", back, Forge.rect(25, 15, 115, 90), 46, 28, 94, 77, CREAM)
	hit(back, function()
		Sounds.play("click", 1.3)
		State.setTab("work")
	end)

	-- the banner: a dark ribbon whose right end comes to a point
	local tip = box(root, SCREEN, 478, 25, 532, 79, {
		Name = "BannerTip",
		BackgroundColor3 = Color3.fromHex("#2E1D1C"),
		BackgroundTransparency = 0,
		Rotation = 45,
	})
	Forge.corner(tip, 6)
	Forge.stroke(tip, Color3.fromHex("#4E3530"), 2)
	local bannerRect = Forge.rect(138, 15, 505, 90)
	local banner = box(root, SCREEN, 138, 15, 505, 90, {
		Name = "Banner",
		BackgroundColor3 = Color3.fromHex("#2E1D1C"),
		BackgroundTransparency = 0,
		ZIndex = 2,
	})
	Forge.corner(banner, 8)
	icon(iconName, banner, bannerRect, 168, 22, 232, 84, CREAM)
	word(banner, bannerRect, 250, 24, 480, 80, {
		Text = title,
		ZIndex = 3,
	}, 2.5)
end

---------------------------------------------------------------------------
-- The hammer's card: name, stars, preview, stats, and its ability with
-- what it does
---------------------------------------------------------------------------
local STAT_ROWS: { { icon: string, label: string, y0: number } } = {
	{ icon = "hammer", label = "Power", y0 = 534 },
	{ icon = "crosshair", label = "Control", y0 = 590 },
	{ icon = "clover", label = "Luck", y0 = 646 },
}

local function buildDetail(root: Frame, at: Rect): Detail
	local centre = panel(root, CENTRE, "Card", 34)
	local name = Forge.title(
		Forge.box(CENTRE, 492, 138, 934, 196, {
			Text = "",
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 3,
			Parent = centre,
		}),
		2.5,
		3
	)
	local stars = makeStars(centre, CENTRE, 3)
	-- the preview's frame: darker, with a soft rim
	local frameRect = Forge.rect(505, 236, 918, 518)
	local frame = Forge.inset(
		Forge.box(CENTRE, frameRect.x0, frameRect.y0, frameRect.x1, frameRect.y1, {
			Name = "PreviewFrame",
			BackgroundColor3 = Color3.fromHex("#2B1B1A"),
			Parent = centre,
		}),
		Color3.fromHex("#2B1B1A"),
		Color3.fromHex("#3E2A27"),
		44,
		2
	)
	local preview = box(frame, frameRect, 520, 240, 903, 514, {
		Name = "Preview",
		ZIndex = 2,
	})

	local statsRect = Forge.rect(503, 528, 920, 698)
	local stats = inset(centre, CENTRE, statsRect, "Stats", 22)
	local statValues = {}
	for i, spec in STAT_ROWS do
		local y0 = spec.y0
		icon(spec.icon, stats, statsRect, 536, y0 + 6, 580, y0 + 50, CREAM)
		word(stats, statsRect, 604, y0 + 10, 780, y0 + 46, { Text = spec.label, ZIndex = 3 }, 2)
		statValues[i] = word(stats, statsRect, 760, y0 + 10, 896, y0 + 46, {
			Text = "",
			TextColor3 = GOLD_TEXT,
			TextXAlignment = Enum.TextXAlignment.Right,
			ZIndex = 3,
		}, 2)
		if i < #STAT_ROWS then
			box(stats, statsRect, 528, y0 + 55, 896, y0 + 57, {
				Name = "Divider",
				BackgroundColor3 = Color3.fromHex("#4A3430"),
				BackgroundTransparency = 0,
			})
		end
	end

	-- the ability: its name, and under it what it does
	local abilityRect = Forge.rect(503, 708, 920, 868)
	local ability = inset(centre, CENTRE, abilityRect, "Ability", 22)
	icon("spark4", ability, abilityRect, 530, 716, 570, 756, Forge.ICON_GOLD)
	word(ability, abilityRect, 584, 720, 690, 752, { Text = "Ability", ZIndex = 3 }, 2)
	local abilityValue = word(ability, abilityRect, 690, 720, 900, 752, {
		Text = "–",
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 3,
	}, 2)
	local abilityText = word(ability, abilityRect, 528, 762, 898, 858, {
		Name = "Does",
		Text = "",
		TextColor3 = PEACH,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		FontFace = Forge.Fonts.softHeavy,
		ZIndex = 3,
	}, 0)
	Forge.textCap(abilityText, 22)
	moveTo(centre, at)
	return {
		name = name,
		stars = stars,
		preview = preview,
		statValues = statValues,
		abilityValue = abilityValue,
		abilityText = abilityText,
	}
end

-- Shows `hammer` on a card.
local function showOnCard(detail: Detail, hammer: HammerData)
	local template = Hammers.template(hammer)
	detail.name.Text = template.name
	local order = Hammers.rarityOrder(hammer)
	local starW = math.min(34, 260 / order)
	setStars(detail.stars, order, CENTRE, 713 - starW * order / 2, 199, starW * order)
	detail.shown = Forge.reshow(detail.shown, hammer, 1.14, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 3,
		Parent = detail.preview,
	})
	local stats = template.stats
	detail.statValues[1].Text = Format.number(stats.power)
	detail.statValues[2].Text = timesSign(stats.control)
	detail.statValues[3].Text = timesSign(stats.luck)
	local title = Effects.title(template.effects, template.effectName)
	detail.abilityValue.Text = title or "None"
	detail.abilityText.Text = if title
		then describeAll(template.effects)
		else "Put a material with an ability in the Socket to give your hammer one."
end

---------------------------------------------------------------------------
-- Material cards
---------------------------------------------------------------------------
local function makeCard(grid: Grid, index: number): Card
	local frame = UI.new("Frame", {
		Name = `Card{index}`,
		BackgroundColor3 = INSET,
		BorderSizePixel = 0,
		Visible = false,
		Parent = grid.scroll,
	}) :: Frame
	Forge.corner(frame, 18)
	local rim = Forge.stroke(frame, INSET_RIM, 2)
	local slab = box(frame, CARD, 22, 6, 178, 104, { Name = "Slab" })
	local name = word(frame, CARD, 10, 106, 190, 132, {
		Name = "Name",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 2,
	}, 1.8)
	local stat = word(frame, CARD, 10, 134, 190, 156, {
		Name = "Stat",
		Text = "",
		TextColor3 = MUTED,
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.softHeavy,
		ZIndex = 2,
	}, 1.2)
	local count = word(frame, CARD, 136, 8, 192, 34, {
		Name = "Count",
		Text = "",
		TextColor3 = GOLD_TEXT,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 3,
	}, 1.8)
	local card: Card
	hit(frame, function()
		local key = card.index and grid.keys[card.index]
		if key then
			grid.onPick(key)
		end
	end)
	card = { frame = frame, rim = rim, slab = slab, name = name, stat = stat, count = count }
	return card
end

-- A scrolling grid of material cards at `at` in `rect`, `columns` across.
local function makeGrid(
	parent: GuiObject,
	rect: Rect,
	at: Rect,
	columns: number,
	cardW: number,
	gap: number,
	onPick: (key: string) -> (),
	slot: () -> Slot?,
	picked: () -> string?
): Grid
	local scroll = UI.new(
		"ScrollingFrame",
		Forge.box(rect, at.x0, at.y0, at.x1, at.y1, {
			Name = "Grid",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 6,
			ScrollBarImageColor3 = Color3.fromHex("#8A6A5A"),
			ScrollingDirection = Enum.ScrollingDirection.Y,
			CanvasSize = UDim2.new(),
			ClipsDescendants = true,
			Parent = parent,
		})
	) :: ScrollingFrame
	local cardH = cardW * (CARD.y1 - CARD.y0) / (CARD.x1 - CARD.x0)
	local grid: Grid = {
		scroll = scroll,
		rect = at,
		columns = columns,
		cardW = cardW,
		cardH = cardH,
		gap = gap,
		cards = {},
		keys = {},
		onPick = onPick,
		slot = slot,
		picked = picked,
		compare = false,
	}
	local rowsInView = math.ceil((at.y1 - at.y0) / (cardH + gap)) + 1
	for i = 1, rowsInView * columns do
		grid.cards[i] = makeCard(grid, i)
	end
	local function layout()
		Inventory.layoutGrid(grid)
	end
	scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(layout)
	scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
	return grid
end

-- Points a grid's pooled cards at the stash keys in view.
function Inventory.layoutGrid(grid: Grid)
	local profile = State.profile
	if not profile then
		return
	end
	local scroll, rect = grid.scroll, grid.rect
	local k = scroll.AbsoluteSize.Y / (rect.y1 - rect.y0)
	if k <= 0 then
		return
	end
	local columns, cardW, cardH, gap = grid.columns, grid.cardW, grid.cardH, grid.gap
	local stepY = (cardH + gap) * k
	scroll.CanvasSize = UDim2.fromOffset(0, math.ceil(#grid.keys / columns) * stepY + 8 * k)
	local firstRow = math.max(0, math.floor(scroll.CanvasPosition.Y / stepY))
	local left = ((rect.x1 - rect.x0) - columns * cardW - (columns - 1) * gap) / 2
	local slot = grid.slot()
	local picked = grid.picked()
	for i, card in grid.cards do
		local index = firstRow * columns + i
		local key = grid.keys[index]
		card.index = if key then index else nil
		card.frame.Visible = key ~= nil
		if not key then
			continue
		end
		local column = (index - 1) % columns
		local row = (index - 1) // columns
		card.frame.Position =
			UDim2.fromOffset((left + column * (cardW + gap)) * k, row * stepY + 4 * k)
		card.frame.Size = UDim2.fromOffset(cardW * k, cardH * k)
		local material, mutation = Parts.parse(key)
		if not material then
			continue
		end
		if card.material ~= material.id then
			card.material = material.id
			for _, child in card.slab:GetChildren() do
				child:Destroy()
			end
			Forge.showSlab(material, 1.6, {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(1, 1),
				ZIndex = card.frame.ZIndex + 1,
				Parent = card.slab,
			})
		end
		card.name.Text = Parts.name(key)
		card.name.TextColor3 = nameColor(key)
		local spare = available(profile, key)
		card.count.Text = `x{Format.number(math.max(0, spare))}`
		card.frame.BackgroundTransparency = if spare > 0 then 0 else 0.45
		if key == picked then
			card.rim.Color = GOLD_TEXT
			card.rim.Transparency = 0
			Forge.restroke(card.rim, 3.5)
		else
			local rarity = Materials.rarityOf(Parts.chance(key)).id
			card.rim.Color = if mutation
				then Color3.fromHex(mutation.color)
				else Forge.rarityText(rarity)
			card.rim.Transparency = 0.25
			Forge.restroke(card.rim, 2)
		end
		card.stat.Text = if slot
			then slotStat(key, slot)
			else `{Parts.STAT_NAMES[material.specialty]} specialist`
		-- on the picker: green where it beats what the slot has now
		card.stat.TextColor3 = if slot and grid.compare
			then (if Parts.score(key, slot)
					> Parts.score(Build.parts(profile.hammer)[slot], slot)
				then BETTER
				else MUTED)
			else MUTED
	end
end

---------------------------------------------------------------------------
-- Hammer: the slots, Remove, Auto Add, and the picker
---------------------------------------------------------------------------
-- The first empty slot after `slot`, going round, or nil when all are full.
local function nextEmpty(profile: Profile, slot: Slot): Slot?
	local at = table.find(Parts.SLOTS, slot) or 1
	for step = 1, #Parts.SLOTS do
		local s = Parts.SLOTS[(at + step - 1) % #Parts.SLOTS + 1]
		if not inSlot(profile, s) then
			return s
		end
	end
	return nil
end

-- Whether Auto Add would change the hammer (Build.autoPicks).
local function autoChanges(profile: Profile): boolean
	local picks = Build.autoPicks(profile)
	for _, slot in Parts.SLOTS do
		if inSlot(profile, slot) ~= (picks :: any)[slot] then
			return true
		end
	end
	return false
end

-- Picker: a material tapped goes in the slot being filled (or its own),
-- the part that was there going back; then the picker moves on to the next
-- empty slot, if there is one.
local function pickMaterial(key: string)
	local profile = State.profile
	if not profile then
		return
	end
	local slot = activeSlot or slotFor(profile, key)
	if available(profile, key) <= 0 or inSlot(profile, slot) == key then
		Sounds.play("click", 0.8)
		return
	end
	Sounds.play("click", 1.6)
	Actions.fit(slot, key)
	local after = nextEmpty(profile, slot)
	if after and after ~= slot then
		activeSlot = after
		grids.picker.scroll.CanvasPosition = Vector2.zero
	end
	rebuild()
end

local function buildSlot(
	parent: GuiObject,
	rect: Rect,
	spec: { slot: Slot, x0: number, icon: string, stat: string }
)
	local x0 = spec.x0
	local slotRect = Forge.rect(x0, SLOT_Y0, x0 + SLOT_W, SLOT_Y1)
	local button = UI.new(
		"TextButton",
		Forge.box(rect, slotRect.x0, slotRect.y0, slotRect.x1, slotRect.y1, {
			Name = spec.slot,
			AutoButtonColor = false,
			BackgroundColor3 = INSET,
			BorderSizePixel = 0,
			Text = "",
			ZIndex = parent.ZIndex + 1,
			Parent = parent,
		})
	) :: TextButton
	Forge.corner(button, 24)
	local rim = Forge.stroke(button, Color3.fromHex("#D3B09A"), 2.5)
	word(button, slotRect, x0 + 10, 350, x0 + SLOT_W - 10, 378, {
		Text = Parts.SLOT_NAMES[spec.slot],
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = button.ZIndex + 1,
	}, 2)
	local glyph =
		icon(spec.icon, button, slotRect, x0 + 38, 398, x0 + 126, 486, Color3.fromHex("#D8B8A0"))
	local plus = icon("plus", button, slotRect, x0 + 110, 482, x0 + 150, 522, CREAM)
	local slab = box(button, slotRect, x0 + 14, 384, x0 + SLOT_W - 14, 494, {
		Name = "Slab",
		ZIndex = button.ZIndex + 1,
	})
	local part = word(button, slotRect, x0 + 8, 496, x0 + SLOT_W - 8, 528, {
		Name = "Part",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
		ZIndex = button.ZIndex + 2,
	}, 1.8)
	local label = word(parent, rect, x0 - 18, 552, x0 + SLOT_W + 18, 586, {
		Name = `{spec.slot}Stat`,
		Text = spec.stat,
		TextColor3 = MUTED,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = parent.ZIndex + 1,
	}, 1.5)
	button.Activated:Connect(function()
		Sounds.play("click", 1.5)
		if activeSlot ~= spec.slot then
			activeSlot = spec.slot
			grids.picker.scroll.CanvasPosition = Vector2.zero
		end
		rebuild()
	end)
	slotViews[spec.slot] = {
		button = button,
		icon = glyph,
		plus = plus,
		slab = slab,
		part = part,
		label = label,
		rim = rim,
	}
end

local function buildSlots(root: Frame)
	local slotsPanel = panel(root, RIGHT, "Slots", 34, true)
	word(slotsPanel, RIGHT, 1004, 160, 1633, 212, {
		Name = "Heading",
		Text = "Head + Handle + Socket",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 2,
	}, 2.2)
	word(slotsPanel, RIGHT, 1004, 220, 1633, 256, {
		Name = "Hint",
		Text = "Tap a slot, then a material on the right to put it in",
		TextColor3 = MUTED,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 2,
	}, 1.5)
	local frameRect = Forge.rect(997, 283, 1640, 637)
	local slotsFrame = Forge.inset(
		Forge.box(RIGHT, frameRect.x0, frameRect.y0, frameRect.x1, frameRect.y1, {
			Name = "Slots",
			BackgroundColor3 = Color3.fromHex("#2F1E1D"),
			Parent = slotsPanel,
		}),
		Color3.fromHex("#2F1E1D"),
		PEACH,
		30,
		3
	)
	for _, spec in SLOTS do
		buildSlot(slotsFrame, frameRect, spec)
	end
	for _, x in { 1213, 1422 } do
		icon("plus", slotsFrame, frameRect, x - 19, 419, x + 19, 457, CREAM)
	end
	-- Remove: the picked slot's part back into your materials
	local remove, removeIcon, setRemove = iconPill(
		slotsPanel,
		RIGHT,
		Forge.rect(1045, 683, 1592, 781),
		"Remove",
		"cubes",
		"beige",
		function()
			local profile = State.profile
			local slot = activeSlot
			if profile and slot and inSlot(profile, slot) then
				Sounds.play("click", 1.2)
				Actions.fit(slot, nil)
			end
		end
	)
	refs.remove, refs.removeIcon, refs.setRemove = remove, removeIcon, setRemove
	local auto, autoIcon, setAuto = iconPill(
		slotsPanel,
		RIGHT,
		Forge.rect(1045, 797, 1592, 853),
		"Auto Add",
		"spark4",
		"tab",
		function()
			local profile = State.profile
			if profile and autoChanges(profile) then
				Sounds.play("click", 1.6)
				Actions.autoFit()
			else
				Sounds.play("click", 0.8)
			end
		end
	)
	refs.auto, refs.autoIcon, refs.setAuto = auto, autoIcon, setAuto
	Forge.recolorIcon(autoIcon, Forge.ICON_GOLD)
	moveTo(slotsPanel, SLOTS_PANEL)
end

local function buildPicker(root: Frame)
	local rect = PICK_PANEL
	local pickPanel = panel(root, rect, "Picker", 34, true)
	refs.pickCaption = word(pickPanel, rect, 1252, 150, 1644, 190, {
		Name = "Caption",
		Text = "",
		TextColor3 = MUTED,
		TextXAlignment = Enum.TextXAlignment.Center,
	}, 1.6)
	grids.picker = makeGrid(
		pickPanel,
		rect,
		Forge.rect(1244, 200, 1650, 860),
		2,
		190,
		12,
		pickMaterial,
		function()
			return activeSlot
		end,
		function()
			return nil
		end
	)
	grids.picker.compare = true
	refs.pickEmpty = word(pickPanel, rect, 1254, 420, 1640, 520, {
		Name = "Empty",
		Text = "No materials yet: break some at the bench.",
		TextColor3 = MUTED,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		Visible = false,
	}, 1.5)
end

---------------------------------------------------------------------------
-- Materials: the stash and the picked material
---------------------------------------------------------------------------
local function pickStash(key: string)
	if matSelected ~= key then
		Sounds.play("click", 1.5)
		matSelected = key
		rebuild()
	end
end

-- Puts the picked material in the hammer, in the slot it is best in (the
-- part that was there goes back), and goes to the Hammer page.
local function putInHammer()
	local profile = State.profile
	local key = matSelected
	if not profile or not key then
		return
	end
	local slot = slotFor(profile, key)
	if available(profile, key) <= 0 or inSlot(profile, slot) == key then
		Sounds.play("click", 0.8)
		return
	end
	Sounds.play("click", 1.6)
	Actions.fit(slot, key)
	activeSlot = slot
	State.setTab("hammer")
end

local MAT_ROWS: { { slot: Slot, y0: number } } = {
	{ slot = "head", y0 = 538 },
	{ slot = "handle", y0 = 592 },
	{ slot = "socket", y0 = 646 },
}

local function buildStash(root: Frame)
	local rect = LIST_PANEL
	local left = panel(root, rect, "Stash", 34, true)
	word(left, rect, 56, 148, 760, 192, {
		Name = "Caption",
		Text = "Your materials, rarest first",
		TextColor3 = MUTED,
	}, 1.8)
	refs.kindCount = word(left, rect, 780, 148, 1132, 192, {
		Name = "Count",
		Text = "",
		TextColor3 = MUTED,
		TextXAlignment = Enum.TextXAlignment.Right,
	}, 1.8)
	grids.stash = makeGrid(
		left,
		rect,
		Forge.rect(40, 206, 1143, 872),
		5,
		200,
		14,
		pickStash,
		function()
			return nil
		end,
		function()
			return matSelected
		end
	)
	refs.stashEmpty = word(left, rect, 140, 440, 1043, 500, {
		Name = "Empty",
		Text = "No materials yet: break some at the bench.",
		TextColor3 = MUTED,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		Visible = false,
	}, 1.5)
end

local function buildMaterialCard(root: Frame)
	local rect = CARD_PANEL
	local card = panel(root, rect, "Material", 34)
	refs.matName = Forge.title(
		Forge.box(rect, 1196, 140, 1640, 196, {
			Text = "",
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 3,
			Parent = card,
		}),
		2.5,
		3
	)
	refs.matRarity = word(card, rect, 1196, 198, 1640, 232, {
		Name = "Rarity",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 3,
	}, 1.8)
	local slabRect = Forge.rect(1206, 242, 1630, 452)
	local slabFrame = Forge.inset(
		Forge.box(rect, slabRect.x0, slabRect.y0, slabRect.x1, slabRect.y1, {
			Name = "SlabFrame",
			BackgroundColor3 = Color3.fromHex("#2B1B1A"),
			Parent = card,
		}),
		Color3.fromHex("#2B1B1A"),
		Color3.fromHex("#3E2A27"),
		40,
		2
	)
	refs.matSlab = box(slabFrame, slabRect, 1226, 250, 1610, 444, { Name = "Slab", ZIndex = 2 })
	refs.matCount = word(card, rect, 1196, 458, 1640, 490, {
		Name = "Count",
		Text = "",
		TextColor3 = GOLD_TEXT,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 3,
	}, 2)
	refs.matSpecialty = word(card, rect, 1196, 494, 1640, 522, {
		Name = "Specialty",
		Text = "",
		TextColor3 = MUTED,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 3,
	}, 1.5)
	local statsRect = Forge.rect(1206, 530, 1630, 698)
	local stats = inset(card, rect, statsRect, "Stats", 22)
	refs.matValues = {}
	for i, spec in MAT_ROWS do
		local y0 = spec.y0
		icon(SLOT_ICONS[spec.slot], stats, statsRect, 1232, y0 + 4, 1276, y0 + 48, CREAM)
		word(stats, statsRect, 1292, y0 + 8, 1420, y0 + 44, {
			Text = Parts.SLOT_NAMES[spec.slot],
			ZIndex = 3,
		}, 2)
		refs.matValues[i] = word(stats, statsRect, 1400, y0 + 8, 1608, y0 + 44, {
			Text = "",
			TextXAlignment = Enum.TextXAlignment.Right,
			ZIndex = 3,
		}, 2)
		if i < #MAT_ROWS then
			box(stats, statsRect, 1226, y0 + 51, 1610, y0 + 53, {
				Name = "Divider",
				BackgroundColor3 = Color3.fromHex("#4A3430"),
				BackgroundTransparency = 0,
			})
		end
	end
	-- its ability as a socket: the name, and what it does
	refs.matAbility = word(card, rect, 1206, 704, 1630, 736, {
		Name = "Ability",
		Text = "",
		TextColor3 = GOLD_TEXT,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 3,
	}, 2)
	refs.matAbilityText = word(card, rect, 1216, 738, 1620, 816, {
		Name = "Does",
		Text = "",
		TextColor3 = PEACH,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
		FontFace = Forge.Fonts.softHeavy,
		ZIndex = 3,
	}, 0)
	Forge.textCap(refs.matAbilityText, 21)
	local use, useIcon, setUse = iconPill(
		card,
		rect,
		Forge.rect(1236, 822, 1600, 872),
		"Put in Hammer",
		"hammer",
		"yolk",
		putInHammer
	)
	refs.use, refs.useIcon, refs.setUse = use, useIcon, setUse
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
function Inventory.build(pages: { [Page]: Frame })
	roots = pages
	buildTop(pages.hammer, "Hammer", "hammer")
	buildSlots(pages.hammer)
	details.hammer = buildDetail(pages.hammer, HAMMER_PANEL)
	buildPicker(pages.hammer)

	buildTop(pages.materials, "Materials", "cubes")
	buildStash(pages.materials)
	buildMaterialCard(pages.materials)
end

---------------------------------------------------------------------------
-- Refreshing
---------------------------------------------------------------------------
local function refreshHammer(profile: Profile)
	for _, spec in SLOTS do
		local view = slotViews[spec.slot]
		local key = inSlot(profile, spec.slot)
		local material = if key then Parts.parse(key) else nil
		view.icon.Visible = material == nil
		view.plus.Visible = material == nil
		view.part.Visible = material ~= nil
		view.slab.Visible = material ~= nil
		if key and material then
			view.part.Text = Parts.name(key)
			view.part.TextColor3 = nameColor(key)
			view.label.Text = slotStat(key, spec.slot)
			view.label.TextColor3 = CREAM
			if view.material ~= material.id then
				view.material = material.id
				for _, child in view.slab:GetChildren() do
					child:Destroy()
				end
				Forge.showSlab(material, 1.4, {
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.5, 0.5),
					Size = UDim2.fromScale(1, 1),
					ZIndex = view.button.ZIndex + 1,
					Parent = view.slab,
				})
			end
		else
			-- empty: it works as the starter's part, so say what that gives
			local bare = (Config.STARTER_BUILD :: any)[spec.slot] :: string
			view.label.Text = `Empty: {slotStat(bare, spec.slot)}`
			view.label.TextColor3 = MUTED
		end
		view.rim.Color = if activeSlot == spec.slot then GOLD_TEXT else Color3.fromHex("#D3B09A")
	end

	local slot = activeSlot
	local removable = slot ~= nil and inSlot(profile, slot) ~= nil
	stylePill(refs.remove, refs.removeIcon, if removable then "yolk" else "beige")
	refs.setRemove(removable)
	refs.remove.Text = if slot then `Remove {Parts.SLOT_NAMES[slot]}` else "Remove"
	local auto = autoChanges(profile)
	stylePill(refs.auto, refs.autoIcon, "tab")
	Forge.recolorIcon(refs.autoIcon, Forge.ICON_GOLD)
	refs.setAuto(auto)

	showOnCard(details.hammer, Hammers.equipped(profile))

	local picker = grids.picker
	picker.keys = Parts.sorted(profile.materials or {}, slot)
	refs.pickEmpty.Visible = #picker.keys == 0
	refs.pickCaption.Text = if slot
		then `{Parts.SLOT_NAMES[slot]}: best {string.lower(
			SLOTS[table.find(Parts.SLOTS, slot) or 1].stat
		)} first`
		else "Tap one to put it in its best slot"
	Inventory.layoutGrid(picker)
end

local function refreshMaterials(profile: Profile)
	local stash = grids.stash
	stash.keys = Parts.sorted(profile.materials or {}, nil)
	refs.stashEmpty.Visible = #stash.keys == 0
	refs.kindCount.Text = if #stash.keys == 1 then "1 kind" else `{#stash.keys} kinds`
	if not (matSelected and table.find(stash.keys, matSelected)) then
		matSelected = stash.keys[1]
	end
	Inventory.layoutGrid(stash)

	local key = matSelected
	local material = if key then Parts.parse(key) else nil
	refs.use.Visible = material ~= nil
	refs.matCount.Visible = material ~= nil
	refs.matSpecialty.Visible = material ~= nil
	refs.matRarity.Visible = material ~= nil
	refs.matAbility.Visible = false
	refs.matAbilityText.Visible = false
	if not (key and material) then
		refs.matName.Text = "No materials yet"
		refs.matName.TextColor3 = CREAM
		refs.matSlab:ClearAllChildren()
		refs.matShowing = nil
		for _, value in refs.matValues do
			value.Text = "–"
			value.TextColor3 = CREAM
		end
		return
	end
	refs.matName.Text = Parts.name(key)
	refs.matName.TextColor3 = nameColor(key)
	local chance = Parts.chance(key)
	local rarity = Materials.rarityOf(chance)
	refs.matRarity.Text = `{rarityName(rarity.id)} · {Format.chance(chance)}`
	refs.matRarity.TextColor3 = Forge.rarityText(rarity.id)
	if refs.matShowing ~= material.id then
		refs.matShowing = material.id
		refs.matSlab:ClearAllChildren()
		Forge.showSlab(material, 1.6, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 1),
			ZIndex = 3,
			Parent = refs.matSlab,
		})
	end
	local spare = available(profile, key)
	local fitted = 0
	for _, s in Parts.SLOTS do
		if inSlot(profile, s) == key then
			fitted += 1
		end
	end
	refs.matCount.Text = if fitted > 0
		then `You have x{Format.number(math.max(0, spare))} (+{fitted} in your hammer)`
		else `You have x{Format.number(math.max(0, spare))}`
	local best = SPECIALTY_SLOT[material.specialty]
	refs.matSpecialty.Text = if best
		then `Best as a {Parts.SLOT_NAMES[best]} ({Parts.STAT_NAMES[material.specialty]})`
		else "Good in any slot"
	for i, spec in MAT_ROWS do
		local value = refs.matValues[i] :: TextLabel
		value.Text = slotStat(key, spec.slot)
		value.TextColor3 = if best == nil or best == spec.slot then GOLD_TEXT else CREAM
	end
	local ability = abilityOf(key)
	refs.matAbility.Visible = true
	refs.matAbilityText.Visible = true
	if ability then
		refs.matAbility.Text = `Socket ability: {ability}`
		refs.matAbility.TextColor3 = GOLD_TEXT
		refs.matAbilityText.Text = describeAll(Parts.effects(key))
	else
		refs.matAbility.Text = "No ability"
		refs.matAbility.TextColor3 = MUTED
		refs.matAbilityText.Text = ""
	end
	local slot = slotFor(profile, key)
	local can = spare > 0 and inSlot(profile, slot) ~= key
	refs.use.Text = if inSlot(profile, slot) == key
		then `In your {Parts.SLOT_NAMES[slot]}`
		else `Put in {Parts.SLOT_NAMES[slot]}`
	refs.setUse(can)
	stylePill(refs.use, refs.useIcon, if can then "yolk" else "beige")
end

function rebuild()
	local profile = State.profile
	local page = current
	if not profile or not page then
		return
	end
	if page == "hammer" then
		refreshHammer(profile)
	else
		refreshMaterials(profile)
	end
end

-- Lists are cheap to re-point, but there is no point while no page shows
-- (at the bench, every finished nail pushes the profile): it catches up
-- when one opens.
function Inventory.refresh()
	local page = current
	local root = if page then roots[page] else nil
	if root and root.Visible then
		rebuild()
	end
end

-- One of the pages opens (it isn't visible yet, so this rebuilds directly).
function Inventory.opened(page: Page)
	current = page
	local profile = State.profile
	if page == "hammer" and profile then
		activeSlot = activeSlot or nextEmpty(profile, "socket") or "head"
		grids.picker.scroll.CanvasPosition = Vector2.zero
	end
	rebuild()
end

function Inventory.frame(t: number)
	local hammer = roots.hammer
	Forge.turn(
		details.hammer and details.hammer.shown,
		hammer ~= nil and hammer.Visible,
		t,
		0.6,
		0.6
	)
end

return Inventory
