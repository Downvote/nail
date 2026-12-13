--!strict
-- The Hammers tab, after its reference: a back button and the "Hammers"
-- banner along the top (the menu draws the coin pill), and three panels.
--
--   Left    Owned / All. Owned lists your hammers, the equipped one first
--           then rarest first, each row its 3D preview, name and rarity in
--           stars; the picked row is gold and offers Equip and Sell. A
--           locked "???" row at the end leads to building another. All
--           lists every material's own hammer (three of it), "???" until
--           you have broken that material.
--   Centre  The picked hammer (or, once Head, Handle and Socket are all
--           chosen, the hammer they would make): its name, stars, a
--           turning preview, Power / Control / Luck and its Ability.
--   Right   Build / Materials. Build has the three slots, Head (Power) +
--           Handle (Control) + Socket (Luck & Ability), Combine, and Auto
--           Add, which fills them with the best of the stash
--           (Build.autoAdd). Tapping a slot opens Materials sorted best
--           for that slot; tapping a material there puts it in that slot
--           (or, with no slot picked, the slot it specialises in).
--
-- Everything is placed in the reference's pixels (Forge.box on the
-- 1672 x 941 screen). Both lists draw only the rows in view (a few pooled
-- rows re-pointed as they scroll), so a stash or a catalogue of hundreds
-- costs no more than a page of them. While the tab is hidden a changed
-- profile waits until it opens.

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

type ListMode = "owned" | "all"
type RightTab = "build" | "materials"
-- one entry of the left list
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
local DARK_INK = Color3.fromHex("#3A2208")
local MUTED = Color3.fromHex("#C9AE9C")
local GOLD_TEXT = Color3.fromHex("#FFD24A")
local PEACH = Color3.fromHex("#E9C3AD")
local PANEL_TOP = Color3.fromHex("#3B2624")
local PANEL_BOTTOM = Color3.fromHex("#321F1E")
local INSET = Color3.fromHex("#2A1A19")
local INSET_RIM = Color3.fromHex("#574038")

-- the reference's boxes
local LEFT = Forge.rect(27, 123, 452, 885)
local CENTRE = Forge.rect(471, 123, 955, 885)
local RIGHT = Forge.rect(977, 135, 1660, 872)
local LIST = Forge.rect(40, 236, 440, 872) -- the scrolling rows
local ROW_X0, ROW_X1 = 47, 430
local ROW_H = 120
local ROW_STEP = 139
local ROW = Forge.rect(ROW_X0, 0, ROW_X1, ROW_H) -- a row, in its own box
local ROW_POOL = 7
local GRID = Forge.rect(997, 290, 1640, 860) -- the materials' scrolling cards
local CARD_W, CARD_H = 200, 172
local CARD_GAP = 14
local CARD_COLUMNS = 3
local CARD = Forge.rect(0, 0, CARD_W, CARD_H)
local CARD_POOL = 15
local STARS_MAX = 8

local SLOTS: { { slot: Slot, x0: number, icon: string, stat: string } } = {
	{ slot = "head", x0 = 1028, icon = "partHead", stat = "Power" },
	{ slot = "handle", x0 = 1236, icon = "partHandle", stat = "Control" },
	{ slot = "socket", x0 = 1445, icon = "partSocket", stat = "Luck & Ability" },
}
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
local listMode: ListMode = "owned"
local rightTab: RightTab = "build"
local selected: string? = nil -- a hammer id, or "all:<material>"
local picks: Build.Picks = {}
local activeSlot: Slot? = nil -- the slot Materials is choosing for
local sellArmed: string? = nil

local refs: { [string]: any } = {}
local page: Frame? = nil
local rows: { Row } = {}
local cards: { Card } = {}
local slotViews: { [Slot]: SlotView } = {}
local entries: { Entry } = {}
local stashKeys: { string } = {}
local detailShown: Forge.Shown? = nil
local listButtons: { [ListMode]: TextButton } = {}
local tabButtons: { [RightTab]: TextButton } = {}
local tabIcons: { [RightTab]: Frame } = {}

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

-- The reference's panels: flat dark brown, a thin peach rim, no glow. The
-- side panels go without the rim ("remove the outermost border for the
-- leftmost tab and the rightmost tab"); only the centre keeps it.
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

local function icon(
	name: string,
	parent: GuiObject,
	rect: Rect,
	x0: number,
	y0: number,
	x1: number,
	y1: number,
	color: Color3,
	accent: Color3?
): Frame
	return Forge.refIcon(name, rect, x0, y0, x1, y1, {
		Color = color,
		Accent = accent or color,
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

-- A pill with an icon at its left and its word beside it.
local function iconPill(
	parent: GuiObject,
	rect: Rect,
	text: string,
	iconName: string,
	style: Forge.PillStyle,
	onClick: () -> ()
): (TextButton, Frame, (boolean) -> ())
	local button, setEnabled = Forge.pill(
		Forge.box(SCREEN, rect.x0, rect.y0, rect.x1, rect.y1, {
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
		Accent = CREAM,
		ZIndex = button.ZIndex + 1,
		Parent = button,
	})
	return button, glyph, setEnabled
end

-- Recolours a pill's icon to suit its style (dark on yellow).
local function inkFor(style: Forge.PillStyle): Color3
	return if style == "yolk" then DARK_INK else CREAM
end

local function stylePill(button: TextButton, glyph: Frame?, style: Forge.PillStyle)
	Forge.stylePill(button, style)
	if glyph then
		local ink = inkFor(style)
		Forge.recolorIcon(glyph, ink, ink)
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
			Color = GOLD_TEXT,
			Accent = GOLD_TEXT,
			ZIndex = z,
			Visible = false,
			Parent = parent,
		})
	end
	return stars
end

local function rarityOrder(hammer: HammerData): number
	return Hammers.rarityOrder(hammer)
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
-- slots already take.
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

local function nameColor(key: string): Color3
	local _, mutation = Parts.parse(key)
	return if mutation then Color3.fromHex(mutation.color):Lerp(CREAM, 0.25) else CREAM
end

---------------------------------------------------------------------------
-- Top: back, the banner
---------------------------------------------------------------------------
local function buildTop(root: Frame)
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
	local banner = box(root, SCREEN, 138, 15, 505, 90, {
		Name = "Banner",
		BackgroundColor3 = Color3.fromHex("#2E1D1C"),
		BackgroundTransparency = 0,
		ZIndex = 2,
	})
	Forge.corner(banner, 8)
	icon("hammer", banner, Forge.rect(138, 15, 505, 90), 168, 22, 232, 84, CREAM, CREAM)
	word(banner, Forge.rect(138, 15, 505, 90), 250, 24, 480, 80, {
		Text = "Hammers",
		ZIndex = 3,
	}, 2.5)
end

---------------------------------------------------------------------------
-- Left: Owned / All and the rows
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
	local preview = box(frame, ROW, 54, 6, 176, 114, { Name = "Preview" })
	local name = word(frame, ROW, 188, 24, 424, 62, {
		Name = "Name",
		Text = "",
		ZIndex = 2,
	}, 2.2)
	local stars = makeStars(frame, ROW, 2)
	local lock = Forge.refIcon("lock", ROW, 76, 26, 144, 94, {
		Color = Color3.fromHex("#8A7A76"),
		Accent = Color3.fromHex("#8A7A76"),
		ZIndex = 2,
		Visible = false,
		Parent = frame,
	})
	local check = Forge.refIcon("checkGreen", ROW, 378, 14, 418, 54, {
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
			rightTab = "build"
			rebuild()
		end
	end)
	local equip = Forge.pill(
		Forge.box(ROW, 330, 14, 422, 56, {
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
		Forge.box(ROW, 330, 64, 422, 106, {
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

local function buildLeft(root: Frame)
	local left = panel(root, LEFT, "Left", 34, true)
	-- Owned / All
	local trough = Forge.inset(
		Forge.box(LEFT, 47, 144, 432, 213, {
			Name = "Trough",
			BackgroundColor3 = Color3.fromHex("#241617"),
			Parent = left,
		}),
		Color3.fromHex("#241617"),
		Color3.fromHex("#3E2A28"),
		22,
		1.5
	)
	local troughRect = Forge.rect(47, 144, 432, 213)
	for _, spec in
		{
			{ mode = "owned" :: ListMode, label = "Owned", x0 = 61, x1 = 243 },
			{
				mode = "all" :: ListMode,
				label = "All",
				x0 = 254,
				x1 = 427,
			},
		}
	do
		local button = Forge.pill(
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
		listButtons[spec.mode] = button
	end

	local list = UI.new(
		"ScrollingFrame",
		Forge.box(LEFT, LIST.x0, LIST.y0, LIST.x1, LIST.y1, {
			Name = "List",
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
-- Centre: the picked hammer
---------------------------------------------------------------------------
local STAT_ROWS: { { icon: string, label: string, y0: number } } = {
	{ icon = "hammer", label = "Power", y0 = 592 },
	{ icon = "crosshair", label = "Control", y0 = 650 },
	{ icon = "clover", label = "Luck", y0 = 708 },
}

local function buildCentre(root: Frame)
	local centre = panel(root, CENTRE, "Centre", 34)
	refs.detailName = Forge.title(
		Forge.box(CENTRE, 492, 138, 934, 196, {
			Text = "",
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 3,
			Parent = centre,
		}),
		2.5,
		3
	)
	refs.detailStars = makeStars(centre, CENTRE, 3)
	-- the preview's frame: darker, with a soft rim
	local frame = Forge.inset(
		Forge.box(CENTRE, 505, 236, 918, 580, {
			Name = "PreviewFrame",
			BackgroundColor3 = Color3.fromHex("#2B1B1A"),
			Parent = centre,
		}),
		Color3.fromHex("#2B1B1A"),
		Color3.fromHex("#3E2A27"),
		44,
		2
	)
	refs.detailPreview = box(frame, Forge.rect(505, 236, 918, 580), 520, 240, 903, 576, {
		Name = "Preview",
		ZIndex = 2,
	})
	refs.draftTag = word(frame, Forge.rect(505, 236, 918, 580), 525, 250, 898, 278, {
		Name = "DraftTag",
		Text = "Combine to make",
		TextColor3 = GOLD_TEXT,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
		ZIndex = 4,
	}, 2)

	local statsRect = Forge.rect(503, 585, 920, 768)
	local stats = Forge.inset(
		Forge.box(CENTRE, statsRect.x0, statsRect.y0, statsRect.x1, statsRect.y1, {
			Name = "Stats",
			BackgroundColor3 = INSET,
			Parent = centre,
		}),
		INSET,
		INSET_RIM,
		22,
		2
	)
	refs.statValues = {}
	for i, spec in STAT_ROWS do
		local y0 = spec.y0
		icon(spec.icon, stats, statsRect, 536, y0 + 8, 584, y0 + 52, CREAM, CREAM)
		word(stats, statsRect, 608, y0 + 12, 780, y0 + 48, { Text = spec.label, ZIndex = 3 }, 2)
		refs.statValues[i] = word(stats, statsRect, 760, y0 + 12, 896, y0 + 48, {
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
	local ability = Forge.inset(
		Forge.box(CENTRE, abilityRect.x0, abilityRect.y0, abilityRect.x1, abilityRect.y1, {
			Name = "Ability",
			BackgroundColor3 = INSET,
			Parent = centre,
		}),
		INSET,
		INSET_RIM,
		22,
		2
	)
	icon("spark4", ability, abilityRect, 536, 801, 580, 845, GOLD_TEXT)
	word(ability, abilityRect, 598, 806, 700, 840, { Text = "Ability", ZIndex = 3 }, 2)
	refs.abilityValue = word(ability, abilityRect, 690, 806, 900, 840, {
		Text = "–",
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 3,
	}, 2)
end

---------------------------------------------------------------------------
-- Right: Build / Materials
---------------------------------------------------------------------------
local function setRightTab(tab: RightTab)
	if rightTab ~= tab then
		rightTab = tab
		if tab == "build" then
			activeSlot = nil
		end
		local grid = refs.grid :: ScrollingFrame
		grid.CanvasPosition = Vector2.zero
		rebuild()
	end
end

-- Puts `key` in `slot` (or takes the slot's part out, with nil).
local function put(slot: Slot, key: string?)
	(picks :: any)[slot] = key
	rebuild()
end

local function pickMaterial(key: string)
	local profile = State.profile
	if not profile then
		return
	end
	local slot = activeSlot
	if not slot then
		local material = Parts.parse(key)
		local special = material and SPECIALTY_SLOT[material.specialty]
		if special then
			slot = special
		else
			-- an all-rounder: the first empty slot
			for _, s in Parts.SLOTS do
				if not (picks :: any)[s] then
					slot = s
					break
				end
			end
			slot = slot or "head"
		end
	end
	assert(slot, "a slot")
	if available(profile, key, slot) <= 0 then
		Sounds.play("click", 0.8)
		return
	end
	Sounds.play("click", 1.6)
	activeSlot = nil
	rightTab = "build"
	put(slot, key)
end

local function makeCard(grid: ScrollingFrame, index: number): Card
	local frame = UI.new("Frame", {
		Name = `Card{index}`,
		BackgroundColor3 = INSET,
		BorderSizePixel = 0,
		Visible = false,
		Parent = grid,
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
		local key = card.index and stashKeys[card.index]
		if key then
			pickMaterial(key)
		end
	end)
	card = { frame = frame, rim = rim, slab = slab, name = name, stat = stat, count = count }
	return card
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
	local glyph = icon(
		spec.icon,
		button,
		slotRect,
		x0 + 38,
		398,
		x0 + 126,
		486,
		Color3.fromHex("#D8B8A0"),
		Color3.fromHex("#C8A890")
	)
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
		activeSlot = spec.slot
		rightTab = "materials"
		local grid = refs.grid :: ScrollingFrame
		grid.CanvasPosition = Vector2.zero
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

local function buildRight(root: Frame)
	local right = panel(root, RIGHT, "Right", 34, true)
	local trough = Forge.inset(
		Forge.box(RIGHT, 997, 149, 1640, 236, {
			Name = "Trough",
			BackgroundColor3 = Color3.fromHex("#241617"),
			Parent = right,
		}),
		Color3.fromHex("#241617"),
		Color3.fromHex("#3E2A28"),
		24,
		1.5
	)
	local troughRect = Forge.rect(997, 149, 1640, 236)
	local function tab(id: RightTab, label: string, iconName: string, x0: number, x1: number)
		local button, glyph = iconPill(
			trough,
			Forge.rect(x0, 155, x1, 229),
			label,
			iconName,
			"tab",
			function()
				Sounds.play("click", 1.4)
				setRightTab(id)
			end
		)
		-- placed in the trough
		button.Position, button.Size = Forge.at(troughRect, x0, 155, x1, 229)
		tabButtons[id] = button
		tabIcons[id] = glyph
	end
	tab("build", "Build", "hammer", 1005, 1307)
	tab("materials", "Materials", "cubes", 1325, 1632)

	-- Build: the slots, Combine and Auto Add
	local buildPage = UI.new("Frame", {
		Name = "BuildPage",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Parent = right,
	}) :: Frame
	refs.buildPage = buildPage
	local frameRect = Forge.rect(997, 283, 1640, 637)
	local slotsFrame = Forge.inset(
		Forge.box(RIGHT, frameRect.x0, frameRect.y0, frameRect.x1, frameRect.y1, {
			Name = "Slots",
			BackgroundColor3 = Color3.fromHex("#2F1E1D"),
			Parent = buildPage,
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
		buildPage,
		Forge.rect(1045, 683, 1592, 781),
		"Combine",
		"hammer",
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
				Actions.build(parts.head, parts.handle, parts.socket)
				picks = {}
				rebuild()
			end
		end
	)
	combine.Position, combine.Size = Forge.at(RIGHT, 1045, 683, 1592, 781)
	refs.combine, refs.combineIcon, refs.setCombine = combine, combineIcon, setCombine
	local auto, autoIcon = iconPill(
		buildPage,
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
				rebuild()
			else
				Sounds.play("click", 0.8)
			end
		end
	)
	auto.Position, auto.Size = Forge.at(RIGHT, 1045, 797, 1592, 853)
	Forge.recolorIcon(autoIcon, GOLD_TEXT, GOLD_TEXT)
	refs.auto = auto

	-- Materials: what the stash holds, best for the slot being chosen
	local matPage = UI.new("Frame", {
		Name = "MaterialsPage",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = right,
	}) :: Frame
	refs.materialsPage = matPage
	refs.caption = word(matPage, RIGHT, 1004, 246, 1520, 280, {
		Name = "Caption",
		Text = "",
		TextColor3 = MUTED,
	}, 1.8)
	Forge.pill(
		Forge.box(RIGHT, 1530, 244, 1636, 282, {
			Name = "Done",
			Text = "Back",
			Parent = matPage,
		}),
		"tab",
		function()
			setRightTab("build")
		end,
		12
	)
	local grid = UI.new(
		"ScrollingFrame",
		Forge.box(RIGHT, GRID.x0, GRID.y0, GRID.x1, GRID.y1, {
			Name = "Grid",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 6,
			ScrollBarImageColor3 = Color3.fromHex("#8A6A5A"),
			ScrollingDirection = Enum.ScrollingDirection.Y,
			CanvasSize = UDim2.new(),
			ClipsDescendants = true,
			Parent = matPage,
		})
	) :: ScrollingFrame
	refs.grid = grid
	refs.empty = word(matPage, RIGHT, 1010, 420, 1630, 470, {
		Name = "Empty",
		Text = "Nothing in your stash yet: break some materials at the bench.",
		TextColor3 = MUTED,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		Visible = false,
	}, 1.5)
	for i = 1, CARD_POOL do
		cards[i] = makeCard(grid, i)
	end
	grid:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
		Inventory.layoutCards()
	end)
	grid:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		Inventory.layoutCards()
	end)
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
function Inventory.build(parent: Frame)
	page = parent
	buildTop(parent)
	buildLeft(parent)
	buildCentre(parent)
	buildRight(parent)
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
	local k = list.AbsoluteSize.Y / (LIST.y1 - LIST.y0)
	if k <= 0 then
		return
	end
	local step, height = ROW_STEP * k, ROW_H * k
	list.CanvasSize = UDim2.fromOffset(0, #entries * step + 10 * k)
	local first = math.max(1, math.floor(list.CanvasPosition.Y / step) + 1)
	for i, row in rows do
		local index = first + i - 1
		local entry = entries[index]
		row.index = if entry then index else nil
		row.frame.Visible = entry ~= nil
		if not entry then
			continue
		end
		row.frame.Position = UDim2.fromOffset((ROW_X0 - LIST.x0) * k, (index - 1) * step + 4 * k)
		row.frame.Size = UDim2.fromOffset((ROW_X1 - ROW_X0) * k, height)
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
			setStars(row.stars, 0, ROW, 190, 66, 120)
			if row.shown then
				row.shown.viewport.Parent = nil
			end
			continue
		end
		local template = Hammers.template(hammer)
		row.name.Text = template.name
		row.name.TextColor3 = CREAM
		setStars(row.stars, rarityOrder(hammer), ROW, 190, 66, if showButtons then 132 else 220)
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

-- Points the pooled material cards at the stash keys in view.
function Inventory.layoutCards()
	local grid = refs.grid :: ScrollingFrame?
	local profile = State.profile
	if not grid or not profile then
		return
	end
	local k = grid.AbsoluteSize.Y / (GRID.y1 - GRID.y0)
	if k <= 0 then
		return
	end
	local stepY = (CARD_H + CARD_GAP) * k
	local rowsTotal = math.ceil(#stashKeys / CARD_COLUMNS)
	grid.CanvasSize = UDim2.fromOffset(0, rowsTotal * stepY + 8 * k)
	local firstRow = math.max(0, math.floor(grid.CanvasPosition.Y / stepY))
	local left = ((GRID.x1 - GRID.x0) - CARD_COLUMNS * CARD_W - (CARD_COLUMNS - 1) * CARD_GAP) / 2
	for i, card in cards do
		local index = firstRow * CARD_COLUMNS + i
		local key = stashKeys[index]
		card.index = if key then index else nil
		card.frame.Visible = key ~= nil
		if not key then
			continue
		end
		local column = (index - 1) % CARD_COLUMNS
		local row = (index - 1) // CARD_COLUMNS
		card.frame.Position =
			UDim2.fromOffset((left + column * (CARD_W + CARD_GAP)) * k, row * stepY + 4 * k)
		card.frame.Size = UDim2.fromOffset(CARD_W * k, CARD_H * k)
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
		local spare = available(profile, key, activeSlot)
		card.count.Text = `x{Format.number(math.max(0, spare))}`
		card.frame.BackgroundTransparency = if spare > 0 then 0 else 0.45
		local rarity = Materials.rarityOf(Parts.chance(key)).id
		card.rim.Color = if mutation
			then Color3.fromHex(mutation.color)
			else Forge.rarityText(rarity)
		card.rim.Transparency = 0.25
		if activeSlot then
			card.stat.Text = slotStat(key, activeSlot)
		else
			card.stat.Text = `{Parts.STAT_NAMES[material.specialty]} specialist`
		end
	end
end

local function refreshTabs()
	for mode, button in listButtons do
		Forge.stylePill(button, if mode == listMode then "yolk" else "tab")
	end
	for tab, button in tabButtons do
		stylePill(button, tabIcons[tab], if tab == rightTab then "yolk" else "tab")
	end
end

local function refreshDetails(profile: Profile)
	local planned = draft()
	local hammer: HammerData? = planned
	if not hammer then
		if selected and string.sub(selected, 1, 4) == "all:" then
			local id = string.sub(selected, 5)
			hammer = if Config.MATERIAL_BY_ID[id] then ownHammer(id) else nil
		else
			hammer = profileHammer(profile, selected)
		end
	end
	if not hammer then
		hammer = Hammers.equipped(profile)
		selected = hammer.id
	end
	assert(hammer, "a hammer to show")
	local template = Hammers.template(hammer)
	refs.detailName.Text = template.name
	refs.draftTag.Visible = planned ~= nil
	local order = rarityOrder(hammer)
	local starW = math.min(34, 260 / order)
	setStars(refs.detailStars, order, CENTRE, 713 - starW * order / 2, 199, starW * order)
	detailShown = Forge.reshow(detailShown, hammer, 1.14, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 3,
		Parent = refs.detailPreview,
	})
	local stats = template.stats
	refs.statValues[1].Text = Format.number(stats.power)
	refs.statValues[2].Text = (string.gsub(Format.times(stats.control), "^x(.*)$", "%1×"))
	refs.statValues[3].Text = (string.gsub(Format.times(stats.luck), "^x(.*)$", "%1×"))
	local title = Effects.title(template.effects, template.effectName)
	refs.abilityValue.Text = title or "–"
end

local function refreshBuild(profile: Profile)
	refs.buildPage.Visible = rightTab == "build"
	refs.materialsPage.Visible = rightTab == "materials"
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

	if rightTab == "materials" then
		stashKeys = Parts.sorted(profile.materials or {}, activeSlot)
		refs.empty.Visible = #stashKeys == 0
		refs.caption.Text = if activeSlot
			then `{Parts.SLOT_NAMES[activeSlot]}: best {string.lower(
				SLOTS[table.find(Parts.SLOTS, activeSlot) or 1].stat
			)} first`
			else "Your materials, rarest first: tap one to add it"
		Inventory.layoutCards()
	end
end

function rebuild()
	local profile = State.profile
	if not profile or not page then
		return
	end
	refreshTabs()
	entries = listEntries(profile)
	refreshDetails(profile)
	Inventory.layoutRows()
	refreshBuild(profile)
end

-- Rows are cheap to re-point, but there is no point while the tab is
-- hidden (at the bench, every finished nail pushes the profile): it
-- catches up when it opens.
function Inventory.refresh()
	if page and page.Visible then
		rebuild()
	end
end

-- Coins changed: nothing here shows them (the menu's coin pill does).
function Inventory.refreshCoins() end

function Inventory.opened()
	sellArmed = nil
	activeSlot = nil
	rightTab = "build"
	rebuild() -- the page isn't visible yet, so rebuild directly
end

-- The page showing: the Hammers tab has one now.
function Inventory.sub(): string
	return "hammers"
end

-- Calls `fn` whenever the page changes (the menu restyles its bars).
-- The screen has one page now, so its sub-tab never changes and the
-- listener never fires; kept for Menu's call.
function Inventory.onSubChanged(_fn: () -> ()) end

function Inventory.frame(t: number)
	local visible = page ~= nil and page.Visible
	Forge.turn(detailShown, visible, t, 0.6, 0.6)
end

return Inventory
