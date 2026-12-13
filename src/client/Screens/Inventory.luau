--!strict
-- The three sidebar pages for hammers and their parts, in the look of the
-- old Hammers screen's reference: a back button and a banner along the top
-- (the menu draws the coin pill), dark brown panels below.
--
--   Hammers    Owned / All on the left, two rows across. Owned lists your
--              hammers, the equipped one first then rarest first, each row
--              its 3D preview, name and rarity in stars; the picked row is
--              gold and offers Equip and Sell. A locked "???" row at the end
--              leads to Build. All lists every material's own hammer (three
--              of it), "???" until you have broken that material. On the
--              right, the picked hammer: its name, stars, a turning preview,
--              Power / Control / Luck and its Ability.
--   Build      Head (Power) + Handle (Control) + Socket (Luck & Ability),
--              Combine and Auto Add (Build.autoAdd: the best of the stash)
--              on the left. In the middle, the hammer they would make (what
--              each chosen part gives, until all three are in). On the
--              right, the stash to pick from, best first for the slot being
--              filled; tapping a material puts it in that slot (or, with no
--              slot picked, the slot it specialises in) and moves on to the
--              next empty slot.
--   Materials  Your stash, rarest first, on the left. On the right, the
--              picked material: its slab, rarity, how many you have, what it
--              gives as a head, a handle and a socket, and Use in Build.
--
-- Everything is placed in the reference's pixels (Forge.box on the
-- 1672 x 941 screen). The lists draw only the rows and cards in view (a few
-- pooled ones re-pointed as they scroll), so a stash or a catalogue of
-- hundreds costs no more than a page of them. While no page shows, a
-- changed profile waits until one opens.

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

export type Page = "hammers" | "build" | "materials"
type ListMode = "owned" | "all"
-- one entry of the hammer list
type Entry = {
	hammer: HammerData?, -- nil: a locked "???" row
	owned: boolean,
}
type Row = {
	frame: Frame,
	fill: UIGradient,
	rim: UIStroke,
	preview: Frame,
	name: TextLabel,
	stars: { Frame },
	lock: Frame,
	check: Frame,
	equip: TextButton,
	sell: TextButton,
	setSell: (boolean) -> (),
	index: number?, -- into the list it shows
	shown: Forge.Shown?,
}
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
}
-- a hammer's card: name, stars, preview, stats and ability
type Detail = {
	name: TextLabel,
	stars: { Frame },
	preview: Frame,
	tag: TextLabel,
	hint: TextLabel,
	statValues: { TextLabel },
	abilityValue: TextLabel,
	shown: Forge.Shown?,
	equip: TextButton?, -- Build's card: equips the hammer just built
	setEquip: ((boolean) -> ())?,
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
local PEACH = Color3.fromHex("#E9C3AD")
local PANEL_TOP = Color3.fromHex("#3B2624")
local PANEL_BOTTOM = Color3.fromHex("#321F1E")
local INSET = Color3.fromHex("#2A1A19")
local INSET_RIM = Color3.fromHex("#574038")
local TROUGH = Color3.fromHex("#241617")
local TROUGH_RIM = Color3.fromHex("#3E2A28")

-- Where the panels stand on each page (reference px). A list on the left
-- and a card on the right, or, on Build, three panels across.
local LIST_PANEL = Forge.rect(27, 123, 1156, 885)
local CARD_PANEL = Forge.rect(1176, 123, 1660, 885)
local SLOTS_PANEL = Forge.rect(27, 135, 710, 872)
local DRAFT_PANEL = Forge.rect(730, 123, 1214, 885)
local PICK_PANEL = Forge.rect(1234, 135, 1660, 872)

-- The hammer card is laid out in the box it had beside the old lists, and
-- the slots in theirs; both are moved into place once built.
local CENTRE = Forge.rect(471, 123, 955, 885)
local RIGHT = Forge.rect(977, 135, 1660, 872)

-- the hammer list: two rows across
local ROW_SCROLL = Forge.rect(40, 236, 1143, 872)
local ROW_W, ROW_H = 525, 120
local ROW_STEP = 139
local ROW_COLUMNS = 2
local ROW_GAP = 25
local ROW = Forge.rect(0, 0, ROW_W, ROW_H) -- a row, in its own box
local ROW_POOL = 14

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
local listMode: ListMode = "owned"
local selected: string? = nil -- a hammer id, or "all:<material>"
local picks: Build.Picks = {}
local activeSlot: Slot? = nil -- the slot the picker is choosing for
local sellArmed: string? = nil
local matSelected: string? = nil -- a stash key
-- The hammer Combine just made: Build's card shows it, with Equip, until
-- the next part goes in a slot. Until the server's profile has it, the
-- rack as it was and the parts sent (to tell the new hammer apart).
local justBuilt: string? = nil
local pendingBuild: { before: { [string]: boolean }, parts: Types.BuildParts }? = nil

local roots: { [Page]: Frame } = {}
local refs: { [string]: any } = {}
local rows: { Row } = {}
local slotViews: { [Slot]: SlotView } = {}
local entries: { Entry } = {}
local grids: { [string]: Grid } = {}
local details: { [string]: Detail } = {}
local listButtons: { [ListMode]: TextButton } = {}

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

-- A material's own hammer (three of it), as a hammer to preview.
local function ownHammer(materialId: string): HammerData
	return { id = `all:{materialId}`, head = materialId, handle = materialId, socket = materialId }
end

local function profileHammer(profile: Profile, id: string?): HammerData?
	if not id then
		return nil
	end
	for _, hammer in profile.hammers do
		if hammer.id == id then
			return hammer
		end
	end
	return nil
end

-- The hammer the three picks would make, or nil until all are chosen.
local function draft(): HammerData?
	if picks.head and picks.handle and picks.socket then
		local parts = { head = picks.head, handle = picks.handle, socket = picks.socket }
		if Build.valid(parts) then
			return { id = "draft", head = parts.head, handle = parts.handle, socket = parts.socket }
		end
	end
	return nil
end

-- How many of `key` are left for `slot`: the stash's, less what the other
-- slots already take (all of them, with no slot).
local function available(profile: Profile, key: string, slot: Slot?): number
	local have = (profile.materials or {})[key] or 0
	for _, s in Parts.SLOTS do
		if s ~= slot and (picks :: any)[s] == key then
			have -= 1
		end
	end
	return have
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
-- all-rounder the first empty one.
local function slotFor(key: string): Slot
	local material = Parts.parse(key)
	local special = material and SPECIALTY_SLOT[material.specialty]
	if special then
		return special
	end
	for _, s in Parts.SLOTS do
		if not (picks :: any)[s] then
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
-- A hammer's card (Hammers: the picked one; Build: the one you'd make)
---------------------------------------------------------------------------
local STAT_ROWS: { { icon: string, label: string, y0: number } } = {
	{ icon = "hammer", label = "Power", y0 = 592 },
	{ icon = "crosshair", label = "Control", y0 = 650 },
	{ icon = "clover", label = "Luck", y0 = 708 },
}

local function buildDetail(root: Frame, at: Rect, tagText: string, withEquip: boolean?): Detail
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
	local frameRect = Forge.rect(505, 236, 918, 580)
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
	local preview = box(frame, frameRect, 520, 240, 903, 576, {
		Name = "Preview",
		ZIndex = 2,
	})
	local tag = word(frame, frameRect, 525, 250, 898, 278, {
		Name = "Tag",
		Text = tagText,
		TextColor3 = GOLD_TEXT,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
		ZIndex = 4,
	}, 2)
	local hint = word(frame, frameRect, 540, 380, 883, 440, {
		Name = "Hint",
		Text = "",
		TextColor3 = MUTED,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		Visible = false,
		ZIndex = 4,
	}, 1.5)
	-- Build's card: Equip, over the foot of the preview, for the hammer
	-- just built
	local equip: TextButton?, setEquip: ((boolean) -> ())? = nil, nil
	if withEquip then
		equip, setEquip = Forge.pill(
			Forge.box(frameRect, 603, 512, 823, 566, {
				Name = "Equip",
				Text = "Equip",
				ZIndex = 6,
				Visible = false,
				Parent = frame,
			}),
			"yolk",
			function()
				local id = justBuilt
				local profile = State.profile
				if id and profile and profile.equipped ~= id then
					Actions.equip(id)
				end
			end,
			16
		)
	end

	local statsRect = Forge.rect(503, 585, 920, 768)
	local stats = inset(centre, CENTRE, statsRect, "Stats", 22)
	local statValues = {}
	for i, spec in STAT_ROWS do
		local y0 = spec.y0
		icon(spec.icon, stats, statsRect, 536, y0 + 8, 584, y0 + 52, CREAM)
		word(stats, statsRect, 608, y0 + 12, 780, y0 + 48, { Text = spec.label, ZIndex = 3 }, 2)
		statValues[i] = word(stats, statsRect, 760, y0 + 12, 896, y0 + 48, {
			Text = "",
			TextColor3 = GOLD_TEXT,
			TextXAlignment = Enum.TextXAlignment.Right,
			ZIndex = 3,
		}, 2)
		if i < #STAT_ROWS then
			box(stats, statsRect, 528, y0 + 57, 896, y0 + 59, {
				Name = "Divider",
				BackgroundColor3 = Color3.fromHex("#4A3430"),
				BackgroundTransparency = 0,
			})
		end
	end

	local abilityRect = Forge.rect(503, 786, 920, 860)
	local ability = inset(centre, CENTRE, abilityRect, "Ability", 22)
	icon("spark4", ability, abilityRect, 536, 801, 580, 845, Forge.ICON_GOLD)
	word(ability, abilityRect, 598, 806, 700, 840, { Text = "Ability", ZIndex = 3 }, 2)
	local abilityValue = word(ability, abilityRect, 690, 806, 900, 840, {
		Text = "–",
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 3,
	}, 2)
	moveTo(centre, at)
	return {
		name = name,
		stars = stars,
		preview = preview,
		tag = tag,
		hint = hint,
		statValues = statValues,
		abilityValue = abilityValue,
		equip = equip,
		setEquip = setEquip,
	}
end

-- Shows `hammer` on a card.
local function showOnCard(detail: Detail, hammer: HammerData)
	local template = Hammers.template(hammer)
	detail.name.Text = template.name
	detail.hint.Visible = false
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
	detail.abilityValue.Text = Effects.title(template.effects, template.effectName) or "–"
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
		local spare = available(profile, key, slot)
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
	end
end

---------------------------------------------------------------------------
-- Hammers: the list
---------------------------------------------------------------------------
local function setListMode(mode: ListMode)
	if listMode ~= mode then
		Sounds.play("click", 1.4)
		listMode = mode
		sellArmed = nil
		local list = refs.list :: ScrollingFrame
		list.CanvasPosition = Vector2.zero
		rebuild()
	end
end

local function choose(id: string)
	if selected ~= id then
		Sounds.play("click", 1.5)
		selected = id
		sellArmed = nil
		rebuild()
	end
end

local function makeRow(list: ScrollingFrame, index: number): Row
	local frame = UI.new("Frame", {
		Name = `Row{index}`,
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		Visible = false,
		Parent = list,
	}) :: Frame
	local fill =
		UI.new("UIGradient", { Name = "Fill", Rotation = 90, Parent = frame }) :: UIGradient
	Forge.corner(frame, 18)
	local rim = Forge.stroke(frame, Color3.fromHex("#4A3330"), 2)
	local preview = box(frame, ROW, 7, 6, 129, 114, { Name = "Preview" })
	local name = word(frame, ROW, 141, 24, ROW_W - 112, 62, {
		Name = "Name",
		Text = "",
		ZIndex = 2,
	}, 2.2)
	local stars = makeStars(frame, ROW, 2)
	local lock = Forge.refIcon("lock", ROW, 29, 26, 97, 94, {
		Color = Color3.fromHex("#8A7A76"),
		ZIndex = 2,
		Visible = false,
		Parent = frame,
	})
	local check = Forge.refIcon("checkGreen", ROW, ROW_W - 52, 14, ROW_W - 12, 54, {
		ZIndex = 3,
		Visible = false,
		Parent = frame,
	})
	local row: Row
	hit(frame, function()
		local entry = row.index and entries[row.index]
		if not entry then
			return
		end
		if entry.hammer then
			choose(entry.hammer.id)
		else
			-- the locked row: build another
			Sounds.play("click", 1.4)
			State.setTab("build")
		end
	end)
	local equip = Forge.pill(
		Forge.box(ROW, ROW_W - 100, 14, ROW_W - 8, 56, {
			Name = "Equip",
			Text = "Equip",
			ZIndex = 5,
			Visible = false,
			Parent = frame,
		}),
		"yolk",
		function()
			local entry = row.index and entries[row.index]
			if entry and entry.hammer and entry.owned then
				Actions.equip(entry.hammer.id)
			end
		end,
		12
	)
	local sell, setSell = Forge.pill(
		Forge.box(ROW, ROW_W - 100, 64, ROW_W - 8, 106, {
			Name = "Sell",
			Text = "Sell",
			ZIndex = 5,
			Visible = false,
			Parent = frame,
		}),
		"tab",
		function()
			local entry = row.index and entries[row.index]
			local hammer = entry and entry.hammer
			if not (entry and hammer and entry.owned) then
				return
			end
			if sellArmed == hammer.id then
				sellArmed = nil
				Actions.scrap(hammer.id)
			else
				sellArmed = hammer.id
				rebuild()
			end
		end,
		12
	)
	row = {
		frame = frame,
		fill = fill,
		rim = rim,
		preview = preview,
		name = name,
		stars = stars,
		lock = lock,
		check = check,
		equip = equip,
		sell = sell,
		setSell = setSell,
	}
	return row
end

local PICKED_ROW = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromHex("#A06E2C")),
	ColorSequenceKeypoint.new(1, Color3.fromHex("#6C4318")),
})
local PLAIN_ROW = ColorSequence.new(Color3.fromHex("#2E1E1D"), Color3.fromHex("#271817"))

local function buildHammerList(root: Frame)
	local rect = LIST_PANEL
	local left = panel(root, rect, "List", 34, true)
	-- Owned / All
	local troughRect = Forge.rect(47, 144, 432, 213)
	local trough = Forge.inset(
		Forge.box(rect, troughRect.x0, troughRect.y0, troughRect.x1, troughRect.y1, {
			Name = "Trough",
			BackgroundColor3 = TROUGH,
			Parent = left,
		}),
		TROUGH,
		TROUGH_RIM,
		22,
		1.5
	)
	for _, spec in
		{
			{ mode = "owned" :: ListMode, label = "Owned", x0 = 61, x1 = 243 },
			{ mode = "all" :: ListMode, label = "All", x0 = 254, x1 = 427 },
		}
	do
		listButtons[spec.mode] = Forge.pill(
			Forge.box(troughRect, spec.x0, 150, spec.x1, 207, {
				Name = spec.label,
				Text = spec.label,
				ZIndex = trough.ZIndex + 1,
				Parent = trough,
			}),
			"tab",
			function()
				setListMode(spec.mode)
			end,
			18
		)
	end
	refs.hammerCount = word(left, rect, 640, 156, 1136, 202, {
		Name = "Count",
		Text = "",
		TextColor3 = MUTED,
		TextXAlignment = Enum.TextXAlignment.Right,
	}, 1.8)

	local list = UI.new(
		"ScrollingFrame",
		Forge.box(rect, ROW_SCROLL.x0, ROW_SCROLL.y0, ROW_SCROLL.x1, ROW_SCROLL.y1, {
			Name = "Rows",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 6,
			ScrollBarImageColor3 = Color3.fromHex("#8A6A5A"),
			ScrollingDirection = Enum.ScrollingDirection.Y,
			CanvasSize = UDim2.new(),
			ClipsDescendants = true,
			Parent = left,
		})
	) :: ScrollingFrame
	refs.list = list
	for i = 1, ROW_POOL do
		rows[i] = makeRow(list, i)
	end
	list:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
		Inventory.layoutRows()
	end)
	list:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		Inventory.layoutRows()
	end)
end

---------------------------------------------------------------------------
-- Build: the slots, Combine, Auto Add, and the picker
---------------------------------------------------------------------------
-- The first empty slot after `slot`, going round, or nil when all are full.
local function nextEmpty(slot: Slot): Slot?
	local at = table.find(Parts.SLOTS, slot) or 1
	for step = 1, #Parts.SLOTS do
		local s = Parts.SLOTS[(at + step - 1) % #Parts.SLOTS + 1]
		if not (picks :: any)[s] then
			return s
		end
	end
	return nil
end

-- Picker: a material tapped goes in the slot being filled (or its own),
-- then the picker moves on to the next empty slot.
local function pickMaterial(key: string)
	local profile = State.profile
	if not profile then
		return
	end
	local slot = activeSlot or slotFor(key)
	if available(profile, key, slot) <= 0 then
		Sounds.play("click", 0.8)
		return
	end
	Sounds.play("click", 1.6);
	(picks :: any)[slot] = key
	activeSlot = nextEmpty(slot)
	grids.picker.scroll.CanvasPosition = Vector2.zero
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
		-- a second tap on the slot being filled takes its part out
		if activeSlot == spec.slot and (picks :: any)[spec.slot] then
			(picks :: any)[spec.slot] = nil
		end
		activeSlot = spec.slot
		grids.picker.scroll.CanvasPosition = Vector2.zero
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
		Text = "Tap a slot, then pick its part on the right",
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
	local combine, combineIcon, setCombine = iconPill(
		slotsPanel,
		RIGHT,
		Forge.rect(1045, 683, 1592, 781),
		"Combine",
		"anvil",
		"beige",
		function()
			local profile = State.profile
			local parts = draft()
			if not profile or not parts then
				return
			end
			local ok = Build.check(
				profile,
				{ head = parts.head, handle = parts.handle, socket = parts.socket }
			)
			if ok then
				Sounds.play("click", 1.2)
				local before = {}
				for _, hammer in profile.hammers do
					before[hammer.id] = true
				end
				pendingBuild = {
					before = before,
					parts = { head = parts.head, handle = parts.handle, socket = parts.socket },
				}
				justBuilt = nil
				Actions.build(parts.head, parts.handle, parts.socket)
				picks = {}
				activeSlot = "head"
				rebuild()
			end
		end
	)
	refs.combine, refs.combineIcon, refs.setCombine = combine, combineIcon, setCombine
	local _, autoIcon = iconPill(
		slotsPanel,
		RIGHT,
		Forge.rect(1045, 797, 1592, 853),
		"Auto Add",
		"spark4",
		"tab",
		function()
			local profile = State.profile
			if not profile then
				return
			end
			local best = Build.autoAdd(profile.materials or {})
			if best.head or best.handle or best.socket then
				Sounds.play("click", 1.6)
				picks = best
				activeSlot = nil
				rebuild()
			else
				Sounds.play("click", 0.8)
			end
		end
	)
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
	refs.pickEmpty = word(pickPanel, rect, 1254, 420, 1640, 520, {
		Name = "Empty",
		Text = "Nothing in your stash yet: break some materials at the bench.",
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

-- Puts the picked material in its slot on Build, and goes there.
local function useInBuild()
	local profile = State.profile
	local key = matSelected
	if not profile or not key then
		return
	end
	local slot = slotFor(key)
	if available(profile, key, slot) <= 0 then
		Sounds.play("click", 0.8)
		return
	end
	Sounds.play("click", 1.6);
	(picks :: any)[slot] = key
	activeSlot = nextEmpty(slot)
	State.setTab("build")
end

local MAT_ROWS: { { slot: Slot, y0: number } } = {
	{ slot = "head", y0 = 610 },
	{ slot = "handle", y0 = 666 },
	{ slot = "socket", y0 = 722 },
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
		Text = "Nothing in your stash yet: break some materials at the bench.",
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
	local slabRect = Forge.rect(1206, 245, 1630, 505)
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
	refs.matSlab = box(slabFrame, slabRect, 1226, 255, 1610, 495, { Name = "Slab", ZIndex = 2 })
	refs.matCount = word(card, rect, 1196, 515, 1640, 552, {
		Name = "Count",
		Text = "",
		TextColor3 = GOLD_TEXT,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 3,
	}, 2)
	refs.matSpecialty = word(card, rect, 1196, 556, 1640, 590, {
		Name = "Specialty",
		Text = "",
		TextColor3 = MUTED,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 3,
	}, 1.5)
	local statsRect = Forge.rect(1206, 600, 1630, 778)
	local stats = inset(card, rect, statsRect, "Stats", 22)
	refs.matValues = {}
	for i, spec in MAT_ROWS do
		local y0 = spec.y0
		icon(SLOT_ICONS[spec.slot], stats, statsRect, 1232, y0 + 6, 1280, y0 + 50, CREAM)
		word(stats, statsRect, 1296, y0 + 10, 1420, y0 + 46, {
			Text = Parts.SLOT_NAMES[spec.slot],
			ZIndex = 3,
		}, 2)
		refs.matValues[i] = word(stats, statsRect, 1400, y0 + 10, 1608, y0 + 46, {
			Text = "",
			TextXAlignment = Enum.TextXAlignment.Right,
			ZIndex = 3,
		}, 2)
		if i < #MAT_ROWS then
			box(stats, statsRect, 1226, y0 + 54, 1610, y0 + 56, {
				Name = "Divider",
				BackgroundColor3 = Color3.fromHex("#4A3430"),
				BackgroundTransparency = 0,
			})
		end
	end
	refs.matAbility = word(card, rect, 1196, 784, 1640, 814, {
		Name = "Ability",
		Text = "",
		TextColor3 = MUTED,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 3,
	}, 1.5)
	local use, useIcon, setUse = iconPill(
		card,
		rect,
		Forge.rect(1236, 822, 1600, 872),
		"Use in Build",
		"anvil",
		"yolk",
		useInBuild
	)
	refs.use, refs.useIcon, refs.setUse = use, useIcon, setUse
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
function Inventory.build(pages: { [Page]: Frame })
	roots = pages
	buildTop(pages.hammers, "Hammers", "hammer")
	buildHammerList(pages.hammers)
	details.hammer = buildDetail(pages.hammers, CARD_PANEL, "")

	buildTop(pages.build, "Build", "anvil")
	buildSlots(pages.build)
	details.draft = buildDetail(pages.build, DRAFT_PANEL, "Combine to make", true)
	buildPicker(pages.build)

	buildTop(pages.materials, "Materials", "cubes")
	buildStash(pages.materials)
	buildMaterialCard(pages.materials)
end

---------------------------------------------------------------------------
-- Refreshing
---------------------------------------------------------------------------
local function listEntries(profile: Profile): { Entry }
	local out: { Entry } = {}
	if listMode == "owned" then
		local owned = table.clone(profile.hammers)
		table.sort(owned, function(a, b)
			local ea, eb = a.id == profile.equipped, b.id == profile.equipped
			if ea ~= eb then
				return ea
			end
			return Hammers.compare(a, b)
		end)
		for _, hammer in owned do
			table.insert(out, { hammer = hammer, owned = true })
		end
		table.insert(out, { hammer = nil, owned = false })
	else
		for _, material in Materials.playable() do
			local known = (profile.broken[material.id] or 0) > 0
			table.insert(
				out,
				{ hammer = if known then ownHammer(material.id) else nil, owned = false }
			)
		end
	end
	return out
end

-- Points the pooled rows at the entries in view.
function Inventory.layoutRows()
	local list = refs.list :: ScrollingFrame?
	local profile = State.profile
	if not list or not profile then
		return
	end
	local k = list.AbsoluteSize.Y / (ROW_SCROLL.y1 - ROW_SCROLL.y0)
	if k <= 0 then
		return
	end
	local step, height = ROW_STEP * k, ROW_H * k
	local lines = math.ceil(#entries / ROW_COLUMNS)
	list.CanvasSize = UDim2.fromOffset(0, lines * step + 10 * k)
	local firstLine = math.max(0, math.floor(list.CanvasPosition.Y / step))
	local left = (
		(ROW_SCROLL.x1 - ROW_SCROLL.x0)
		- ROW_COLUMNS * ROW_W
		- (ROW_COLUMNS - 1) * ROW_GAP
	) / 2
	for i, row in rows do
		local index = firstLine * ROW_COLUMNS + i
		local entry = entries[index]
		row.index = if entry then index else nil
		row.frame.Visible = entry ~= nil
		if not entry then
			continue
		end
		local column = (index - 1) % ROW_COLUMNS
		local line = (index - 1) // ROW_COLUMNS
		row.frame.Position =
			UDim2.fromOffset((left + column * (ROW_W + ROW_GAP)) * k, line * step + 4 * k)
		row.frame.Size = UDim2.fromOffset(ROW_W * k, height)
		local hammer = entry.hammer
		local picked = hammer ~= nil and hammer.id == selected
		row.fill.Color = if picked then PICKED_ROW else PLAIN_ROW
		row.rim.Color = if picked then Color3.fromHex("#FFC93C") else Color3.fromHex("#4A3330")
		Forge.restroke(row.rim, if picked then 3.5 else 2)
		row.lock.Visible = hammer == nil
		row.preview.Visible = hammer ~= nil
		local equipped = hammer ~= nil and entry.owned and hammer.id == profile.equipped
		row.check.Visible = equipped and not picked
		local showButtons = picked and entry.owned
		row.equip.Visible = showButtons
		row.sell.Visible = showButtons
		if not hammer then
			row.name.Text = "???"
			row.name.TextColor3 = MUTED
			setStars(row.stars, 0, ROW, 143, 66, 120)
			if row.shown then
				row.shown.viewport.Parent = nil
			end
			continue
		end
		local template = Hammers.template(hammer)
		row.name.Text = template.name
		row.name.TextColor3 = CREAM
		setStars(
			row.stars,
			Hammers.rarityOrder(hammer),
			ROW,
			143,
			66,
			if showButtons then ROW_W - 255 else ROW_W - 160
		)
		row.shown = Forge.reshow(row.shown, hammer, 1.13, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 1),
			ZIndex = row.frame.ZIndex + 1,
			Parent = row.preview,
		})
		if showButtons then
			row.equip.Text = if equipped then "On" else "Equip"
			local locked = profile.favorites[hammer.id] == true
			row.setSell(not equipped and not locked)
			row.sell.Text = if sellArmed == hammer.id
				then `+{Format.number(Hammers.scrapValue(hammer))}?`
				else "Sell"
		end
	end
end

local function refreshHammers(profile: Profile)
	for mode, button in listButtons do
		Forge.stylePill(button, if mode == listMode then "yolk" else "tab")
	end
	refs.hammerCount.Text = `{#profile.hammers} / {Config.MAX_HAMMERS} hammers`
	entries = listEntries(profile)
	local hammer: HammerData? = nil
	if selected and string.sub(selected, 1, 4) == "all:" then
		local id = string.sub(selected, 5)
		hammer = if Config.MATERIAL_BY_ID[id] then ownHammer(id) else nil
	else
		hammer = profileHammer(profile, selected)
	end
	if not hammer then
		hammer = Hammers.equipped(profile)
		selected = hammer.id
	end
	assert(hammer, "a hammer to show")
	showOnCard(details.hammer, hammer)
	Inventory.layoutRows()
end

-- The Build page's card: the hammer the picks make, or what each chosen
-- part gives until all three are in; with no picks, right after Combine,
-- the hammer just built and a button to equip it.
local function refreshDraft(profile: Profile)
	local detail = details.draft
	local planned = draft()
	local built = if planned then nil else profileHammer(profile, justBuilt)
	local equip, setEquip = detail.equip, detail.setEquip
	if equip then
		equip.Visible = built ~= nil
	end
	detail.tag.Visible = planned ~= nil or built ~= nil
	if planned then
		detail.tag.Text = "Combine to make"
		showOnCard(detail, planned)
		return
	end
	if built then
		detail.tag.Text = "Just built!"
		showOnCard(detail, built)
		if equip and setEquip then
			local on = profile.equipped == built.id
			equip.Text = if on then "Equipped" else "Equip"
			Forge.stylePill(equip, if on then "beige" else "yolk")
			setEquip(not on)
		end
		return
	end
	detail.name.Text = "Your new hammer"
	setStars(detail.stars, 0, CENTRE, 713, 199, 0)
	if detail.shown then
		detail.shown.viewport.Parent = nil
	end
	detail.hint.Visible = true
	detail.hint.Text = "Fill the Head, Handle and Socket to see it"
	local head, handle, socket = picks.head, picks.handle, picks.socket
	detail.statValues[1].Text = if head then Format.number(Parts.power(head)) else "–"
	detail.statValues[2].Text = if handle then timesSign(Parts.control(handle)) else "–"
	detail.statValues[3].Text = if socket then timesSign(Parts.luck(socket)) else "–"
	detail.abilityValue.Text = (if socket then abilityOf(socket) else nil) or "–"
end

local function refreshBuild(profile: Profile)
	-- the server's profile has the hammer Combine asked for: it is the new
	-- one made of the parts sent
	local pending = pendingBuild
	if pending then
		for _, hammer in profile.hammers do
			local p = pending.parts
			if
				not pending.before[hammer.id]
				and hammer.head == p.head
				and hammer.handle == p.handle
				and hammer.socket == p.socket
			then
				justBuilt = hammer.id
				pendingBuild = nil
				break
			end
		end
	end
	for _, spec in SLOTS do
		local view = slotViews[spec.slot]
		local key = (picks :: any)[spec.slot] :: string?
		-- a pick the stash no longer holds enough of drops out
		if key and available(profile, key, spec.slot) <= 0 then
			(picks :: any)[spec.slot] = nil
			key = nil
		end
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
			view.label.Text = spec.stat
			view.label.TextColor3 = MUTED
		end
		view.rim.Color = if activeSlot == spec.slot then GOLD_TEXT else Color3.fromHex("#D3B09A")
	end
	local parts = draft()
	local ok, why = false, nil :: Build.Blocker
	if parts then
		ok, why = Build.check(
			profile,
			{ head = parts.head, handle = parts.handle, socket = parts.socket }
		)
	end
	stylePill(refs.combine, refs.combineIcon, if ok then "yolk" else "beige")
	refs.setCombine(ok)
	refs.combine.Text = if ok
		then "Combine"
		elseif why == "full" then "Hammers full"
		elseif why == "short" then "Not enough"
		else "Combine"
	-- a new hammer started: the one just built steps aside
	if picks.head or picks.handle or picks.socket then
		justBuilt = nil
	end
	refreshDraft(profile)

	local picker = grids.picker
	picker.keys = Parts.sorted(profile.materials or {}, activeSlot)
	refs.pickEmpty.Visible = #picker.keys == 0
	refs.pickCaption.Text = if activeSlot
		then `{Parts.SLOT_NAMES[activeSlot]}: best {string.lower(
			SLOTS[table.find(Parts.SLOTS, activeSlot) or 1].stat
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
	local spare = available(profile, key, nil)
	refs.matCount.Text = `You have x{Format.number(math.max(0, spare))}`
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
	refs.matAbility.Visible = ability ~= nil
	refs.matAbility.Text = if ability then `As a socket: {ability}` else ""
	local can = spare > 0
	refs.setUse(can)
	stylePill(refs.use, refs.useIcon, if can then "yolk" else "beige")
end

function rebuild()
	local profile = State.profile
	local page = current
	if not profile or not page then
		return
	end
	if page == "hammers" then
		refreshHammers(profile)
	elseif page == "build" then
		refreshBuild(profile)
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
	sellArmed = nil
	-- the just-built hammer's Equip is for right after Combine: leaving
	-- Build puts it away
	if page ~= "build" then
		justBuilt = nil
	end
	if page == "build" then
		activeSlot = activeSlot or nextEmpty("socket")
		grids.picker.scroll.CanvasPosition = Vector2.zero
	end
	rebuild()
end

function Inventory.frame(t: number)
	local hammers, build = roots.hammers, roots.build
	Forge.turn(
		details.hammer and details.hammer.shown,
		hammers ~= nil and hammers.Visible,
		t,
		0.6,
		0.6
	)
	Forge.turn(details.draft and details.draft.shown, build ~= nil and build.Visible, t, 0.6, 0.6)
end

return Inventory
