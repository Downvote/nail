--!strict
-- The Materials page, after its reference: one big sheet with a peach rim.
-- No title (the sidebar's tab says where you are): along the top how many
-- kinds you have (no Sort pill: request "Remove the sort by button in
-- materials"; always rarest first), then the filter pills (All, Head, Handle,
-- Socket: the slot a material is best in, all-rounders in every one) and a
-- search box. On the left your materials, rarest first, as raised cards:
-- the slab, the name, its chance, how many you hold and what it gives in
-- its best slot. On the right the one picked: its slab in a soft round
-- glow of its rarity's colour (as a picked card's), its name and chance, its best slot and specialty,
-- its main stat, and what it gives in the other two slots (no
-- description: request "remove the description of all materials").
--
-- Built in the reference's own pixels (1672 x 941), then moved up a little
-- so the sheet sits in the middle of the menu's stage.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local Types = require(Shared.Types)
local Format = require(Shared.Logic.Format)
local Parts = require(Shared.Logic.Parts)
local Float = require(Shared.Logic.Flourish)
local TextureIds = require(Shared.TextureIds)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)
local Motion = require(Client.Motion)
local CardAura = require(Client.CardAura)
local Flourish = require(Client.Flourish)
local Kit = require(script.Parent.Kit)
local HammerPage = require(script.Parent.HammerPage)

type Profile = Types.Profile
type Slot = Types.Slot
type Rect = Forge.Rect

local MaterialsPage = {}

local rect = Forge.rect
local CREAM, PEACH, MUTED, GOLD = Kit.CREAM, Kit.PEACH, Kit.MUTED, Kit.GOLD

-- the sheet where the reference has it, and where it stands on the stage
local SHEET = rect(38, 30, 1635, 898)
local PLACE = rect(38, -17, 1635, 851)
-- a material card in its own box
local CARD = rect(0, 0, 221, 200)

export type Filter = "all" | Slot
local FILTERS: { { id: Filter, text: string, icon: string?, x0: number, x1: number } } = {
	{ id = "all", text = "All", x0 = 67, x1 = 191 },
	{ id = "head", text = "Head", icon = "hammer", x0 = 205, x1 = 360 },
	{ id = "handle", text = "Handle", icon = "partHandle", x0 = 374, x1 = 528 },
	{ id = "socket", text = "Socket", icon = "partSocket", x0 = 541, x1 = 696 },
}
local FILTER_Y0, FILTER_Y1 = 158, 212

-- what's showing
local filter: Filter = "all"
local query = ""
local selected: string? = nil

local refs: { [string]: any } = {}
local pills: { [Filter]: { button: TextButton, glyph: Frame? } } = {}
local grid: Kit.Grid
-- every card's aura, for the breath (CardAura.step)
local auras: { CardAura.Parts } = {}
local filterSlider: Forge.Slider
local onChange: () -> () = function() end

-- New finds (the mockups' M4c): the cards of parts found since the page
-- last opened start face down, their wooden backs shaking, then turn over
-- one after another and pop, a ring swelling off them, and wear NEW until
-- the page opens again.
local FLIP_MAX = 8 -- at most this many cards turn over on one opening
local FLIP_WAIT = 0.5 -- seconds after the page opens (its cards dealt in)
local FLIP_GAP = 0.16 -- seconds between one card turning and the next
local fresh: { [string]: boolean } = {}
local flipAt: { [string]: number } = {} -- when each face-down card turns
local flipping = false -- fresh finds still to be given their turns

---------------------------------------------------------------------------
-- Which materials show
---------------------------------------------------------------------------
local function matches(key: string): boolean
	local material = Parts.parse(key)
	if not material then
		return false
	end
	if filter ~= "all" then
		local best = Kit.SPECIALTY_SLOT[material.specialty]
		if best and best ~= filter then
			return false
		end
	end
	if query ~= "" then
		return string.find(string.lower(Parts.name(key)), query, 1, true) ~= nil
	end
	return true
end

-- a changed list deals its cards in again, and the picked material's
-- panel its parts, quicker than a page opening
local REDEAL: Motion.ShowOptions = { maxDelay = 0.2, duration = 0.3 }
local RESHOW: Motion.ShowOptions = { rise = 0.012, maxDelay = 0.1, duration = 0.26 }

local function pick(key: string)
	if selected ~= key then
		Sounds.play("stoneTap", 1.05)
		selected = key
		onChange()
		Motion.cascade(refs.detail, RESHOW)
	end
end

---------------------------------------------------------------------------
-- The header, the filters and the search box
---------------------------------------------------------------------------
local function buildHeader(sheet: Frame)
	-- how many kinds you have, quietly beside the filters
	Kit.icon("layers", sheet, SHEET, 726, 168, 762, 204, PEACH)
	refs.kinds = Kit.word(sheet, SHEET, 774, 170, 1004, 202, {
		Name = "Kinds",
		Text = "",
		TextColor3 = PEACH,
		ZIndex = 4,
	}, 1.4)
end

-- The yellow slides to the picked filter (easing in and out); its word
-- goes dark as it arrives, the others' cream at once.
local function styleFilters()
	for _, spec in FILTERS do
		if spec.id ~= filter then
			local pill = pills[spec.id]
			Kit.restyle(pill.button, pill.glyph, "chip")
		end
	end
	local picked = pills[filter]
	filterSlider.select(picked.button, false, function()
		Kit.restyle(picked.button, picked.glyph, "yolk")
	end)
end

local function buildFilters(sheet: Frame)
	for _, spec in FILTERS do
		local at = rect(spec.x0, FILTER_Y0, spec.x1, FILTER_Y1)
		local iconAt = if spec.icon then rect(spec.x0 + 24, 167, spec.x0 + 60, 203) else nil
		local textAt = if spec.icon then rect(spec.x0 + 72, 170, spec.x1 - 12, 201) else nil
		local button, glyph = Kit.pill(sheet, SHEET, at, spec.text, "chip", function()
			if filter ~= spec.id then
				filter = spec.id
				grid.scroll.CanvasPosition = Vector2.zero
				styleFilters()
				onChange()
				Motion.cascade(grid.scroll, REDEAL)
			end
		end, 27, spec.icon, iconAt, textAt)
		local label = button:FindFirstChild("Label") :: TextLabel
		if not spec.icon then
			label.Size = UDim2.fromScale(0.6, 0.58)
		end
		pills[spec.id] = { button = button, glyph = glyph }
	end
	local ordered = {}
	for _, spec in FILTERS do
		table.insert(ordered, pills[spec.id].button :: GuiObject)
	end
	filterSlider = Forge.slider(ordered, "chip", "yolk", 27)
	styleFilters()

	-- search, over the picked material: a darker box with a gold rim, the
	-- magnifier and a placeholder
	local searchRect = rect(1050, 157, 1606, 213)
	local search = Forge.inset(
		Forge.box(SHEET, searchRect.x0, searchRect.y0, searchRect.x1, searchRect.y1, {
			Name = "Search",
			BackgroundColor3 = Color3.fromHex("#2B1714"),
			ZIndex = 3,
			Parent = sheet,
		}),
		Color3.fromHex("#2B1714"),
		Kit.RULE,
		28,
		2
	)
	search.BackgroundTransparency = 0.25
	Kit.icon("search", search, searchRect, 1072, 169, 1106, 203, Color3.fromHex("#EBD6CA"))
	local box = UI.new(
		"TextBox",
		Forge.box(searchRect, 1120, 168, 1540, 202, {
			Name = "Query",
			BackgroundTransparency = 1,
			ClearTextOnFocus = false,
			FontFace = Forge.Fonts.soft,
			PlaceholderText = "Search materials...",
			PlaceholderColor3 = Color3.fromHex("#C7A597"),
			Text = "",
			TextColor3 = CREAM,
			TextScaled = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 4,
			Parent = search,
		})
	) :: TextBox
	Forge.textCap(box :: any, 25)
	box:GetPropertyChangedSignal("Text"):Connect(function()
		local text = string.lower((string.gsub(box.Text, "^%s*(.-)%s*$", "%1")))
		if text ~= query then
			query = text
			grid.scroll.CanvasPosition = Vector2.zero
			onChange()
		end
	end)
	refs.search = box
	local clear = UI.new(
		"TextButton",
		Forge.box(searchRect, 1545, 157, 1604, 213, {
			Name = "Clear",
			BackgroundTransparency = 1,
			Text = "",
			ZIndex = 6,
			Visible = false,
			Parent = search,
		})
	)
	Kit.icon("close", clear, rect(0, 0, 60, 56), 16, 14, 44, 42, Kit.PEACH)
	clear.Activated:Connect(function()
		box.Text = ""
	end)
	box:GetPropertyChangedSignal("Text"):Connect(function()
		clear.Visible = box.Text ~= ""
	end)
end

---------------------------------------------------------------------------
-- The cards
---------------------------------------------------------------------------
local function makeCard(scroll: ScrollingFrame, index: number): Kit.Card
	local holder = UI.new("Frame", {
		Name = `Card{index}`,
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 2,
		Parent = scroll,
	}) :: Frame
	local body, rim = Kit.raise(holder, 24)
	-- its rarity, felt: glows, rim, wash (the mockups' M2)
	local slabPos, slabSize = Forge.at(CARD, 24, -12, 197, 106)
	local aura = CardAura.make(holder, body, { Position = slabPos, Size = slabSize }, 24)
	table.insert(auras, aura)
	local halo = Forge.halo(body, Kit.SELECT_GLOW, 7, 0.6, 24)
	halo.Visible = false
	local glow = Kit.glow(body, CARD, rect(25, -12, 196, 108), CREAM, 0.5, 2)
	glow.Visible = false
	local slab = Kit.box(body, CARD, 38, 4, 183, 90, { Name = "Slab", ZIndex = 3 })
	local name = Kit.word(body, CARD, 8, 88, 213, 116, {
		Name = "Name",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 1.7)
	local chance = Kit.word(body, CARD, 8, 119, 213, 146, {
		Name = "Chance",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 1.7)
	local count = Kit.word(body, CARD, 150, 8, 210, 32, {
		Name = "Count",
		Text = "",
		TextColor3 = GOLD,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 4,
	}, 1.5)
	local strip = Kit.box(body, CARD, 18, 152, 203, 190, {
		Name = "Strip",
		BackgroundColor3 = Color3.fromHex("#40241E"),
		BackgroundTransparency = 0,
		ZIndex = 3,
	})
	Forge.corner(strip, 13)
	local stat = Kit.word(body, CARD, 22, 157, 199, 185, {
		Name = "Stat",
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, 1.4)
	-- a new find's NEW tag, and its back while it lies face down (beside
	-- the body, which hides while the card turns over)
	local newTag = Kit.box(body, CARD, 10, 10, 96, 40, {
		Name = "New",
		BackgroundColor3 = GOLD,
		BackgroundTransparency = 0,
		Visible = false,
		ZIndex = 6,
	})
	Forge.corner(newTag, 11)
	Kit.word(newTag, rect(10, 10, 96, 40), 16, 15, 90, 36, {
		Text = "NEW!",
		TextColor3 = Kit.INK,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 7,
	}, 0)
	local back = UI.new("ImageLabel", {
		Name = "Back",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromHex("#3A2016"),
		BackgroundTransparency = 0,
		Image = TextureIds.UiWoodDark,
		ScaleType = Enum.ScaleType.Crop,
		Visible = false,
		ZIndex = 8,
		Parent = holder,
	}) :: ImageLabel
	Forge.corner(back, 24)
	Forge.stroke(back, GOLD, 2, 0.25)
	Kit.icon("star", back, CARD, 78, 68, 143, 133, GOLD).ZIndex = 9
	local card: Kit.Card
	local hit = Kit.hit(body, function()
		local key = card.index and grid.keys[card.index]
		if key then
			pick(key)
		end
	end)
	-- the card lifts under the mouse, its cube grows a little and turns
	-- once (the mockups' M3c)
	Motion.card(holder, hit, {
		icon = slab,
		onEnter = function()
			Forge.turnCube(slab)
		end,
	})
	card = {
		holder = holder,
		body = body,
		back = back,
		newTag = newTag,
		aura = aura,
		rim = rim,
		halo = halo,
		glow = glow,
		slab = slab,
		name = name,
		chance = chance,
		count = count,
		stat = stat,
	}
	return card
end

local function fillCard(card: Kit.Card, key: string)
	local profile = State.profile
	Kit.slab(card.slab, key, 1.7)
	card.name.Text = Parts.name(key)
	card.name.TextColor3 = Kit.CREAM
	card.chance.Text = Format.chance(Parts.chance(key))
	card.chance.TextColor3 = Kit.rarityText(key)
	CardAura.set(card.aura, Kit.rarity(key))
	local held = if profile then (profile.materials or {})[key] or 0 else 0
	card.count.Text = `×{Format.number(held)}`
	local iconName, statName, value = Kit.stat(key, Kit.bestSlot(key))
	card.stat.Text = `{statName} {value}`
	Forge.textIcon(card.stat, iconName, { Color = CREAM })
	local picked = key == selected
	local rim = card.rim :: UIStroke
	local gradient = rim:FindFirstChildOfClass("UIGradient")
	if gradient then
		gradient.Enabled = not picked
	end
	rim.Color = if picked then Kit.SELECT else Color3.new(1, 1, 1)
	rim.Transparency = if picked then 0 else 0.86
	Forge.restroke(rim, if picked then 3 else 1)
	card.halo.Visible = picked
	card.glow.Visible = picked
	if picked then
		card.glow.BackgroundColor3 = Kit.rarityText(key)
	end
	-- face down until its turn comes; NEW once it has turned over
	local down = flipAt[key] ~= nil
	card.back.Visible = down
	card.body.Visible = not down
	card.newTag.Visible = fresh[key] == true and not down
end

-- The face-down cards turning over, every frame while any is left.
local function stepFlips()
	if next(flipAt) == nil then
		return
	end
	local now = Motion.clock()
	local F = Float.FLIP
	for _, card in grid.cards do
		local key = card.index and grid.keys[card.index]
		local at = key and flipAt[key]
		if key and at and card.holder.Visible then
			local since = math.max(now - at, 0)
			local width, tilt = Float.flip(since)
			local back = card.back :: ImageLabel
			-- it shakes on its spot (moved, not turned: turned frames would
			-- show past the list's edge), then narrows to its edge; the face
			-- pops up once it has gone
			back.Position = UDim2.new(0.5, tilt * 1.6, 0.5, 0)
			back.Size = UDim2.fromScale(width, 1)
			if since >= F.shake + F.turn then
				flipAt[key] = nil
				back.Visible = false
				back.Position = UDim2.fromScale(0.5, 0.5)
				back.Size = UDim2.fromScale(1, 1)
				card.body.Visible = true
				card.newTag.Visible = true
				Motion.bounce(card.body, 1.07)
				Motion.bounce(card.newTag, 1.3)
				Flourish.ring(card.holder, Kit.rarityText(key), 24)
				Sounds.play("stoneTap", 1.2 + 0.1 * math.random())
			end
		end
	end
end

---------------------------------------------------------------------------
-- The picked material
---------------------------------------------------------------------------
local DETAIL = rect(1036, 222, 1620, 880)
local OTHER_ROWS = { 536, 628 }

-- The picked material, standing on the scene as the reference's does: no
-- panel round it, gold rules between its parts.
local function buildDetail(sheet: Frame)
	local R = DETAIL
	local panel = Kit.box(sheet, SHEET, R.x0, R.y0, R.x1, R.y1, { Name = "Detail", ZIndex = 2 })
	refs.detail = panel
	refs.tryPart = Kit.pill(
		panel,
		R,
		rect(1090, 757, 1566, 839),
		"Preview on hammer",
		"yolk",
		function()
			local key = selected
			if not key or not State.profile then
				return
			end
			local slot = if filter == "all" then Kit.bestSlot(key) else filter
			State.setTab("hammer")
			HammerPage.inspect(slot, key)
		end,
		25
	)
	-- the slab in a soft round glow of its rarity's colour, as a picked
	-- card's (the glow wraps the slab as the card's wraps its slab)
	refs.slabGlow = Kit.glow(panel, R, rect(1034, 212, 1292, 420), CREAM, 0.5, 3)
	refs.slab = Kit.box(panel, R, 1052, 238, 1274, 394, { Name = "Slab", ZIndex = 5 })

	refs.name = Kit.word(panel, R, 1283, 236, 1608, 290, {
		Name = "Name",
		Text = "",
		ZIndex = 5,
	}, 2.2)
	refs.rarity = Kit.word(panel, R, 1284, 292, 1604, 324, {
		Name = "Rarity",
		Text = "",
		ZIndex = 5,
	}, 1.8)
	-- the slot it is best in (tinted its rarity's colour) and its specialty
	refs.slotTag, refs.slotIcon, refs.slotWord = Kit.tag(
		panel,
		R,
		rect(1283, 336, 1437, 386),
		Color3.fromHex("#5A3550"),
		Color3.fromHex("#7A4F70"),
		25,
		"partSocket",
		rect(1300, 344, 1338, 378),
		rect(1346, 344, 1426, 378)
	)
	refs.specialtyTag, refs.specialtyIcon, refs.specialtyWord = Kit.tag(
		panel,
		R,
		rect(1447, 336, 1597, 386),
		Color3.fromHex("#4C2D28"),
		Kit.RULE,
		25,
		"spark4",
		rect(1462, 344, 1498, 378),
		rect(1506, 344, 1588, 378)
	)
	Kit.rule(panel, R, 1050, 1606, 410)

	-- its main stat
	local statRect = rect(1050, 420, 1606, 476)
	local stat = Kit.box(panel, R, statRect.x0, statRect.y0, statRect.x1, statRect.y1, {
		Name = "Stat",
		ZIndex = 3,
	})
	refs.statBox = stat
	refs.statIcon = Kit.icon("clover", stat, statRect, 1074, 425, 1120, 471)
	refs.statName = Kit.word(stat, statRect, 1144, 428, 1360, 467, { Text = "", ZIndex = 4 }, 2)
	refs.statValue = Kit.word(stat, statRect, 1380, 426, 1594, 469, {
		Text = "",
		TextColor3 = GOLD,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 4,
	}, 2)
	Kit.rule(panel, R, 1050, 1606, 488)

	-- what it gives in its other two slots (straight under the stat: no
	-- description between them)
	Kit.word(panel, R, 1060, 498, 1400, 528, {
		Name = "OtherCaption",
		Text = "In Other Slots",
		TextColor3 = MUTED,
		ZIndex = 4,
	}, 1.2)
	refs.others = {}
	for i, y0 in OTHER_ROWS do
		local rowRect = rect(1050, y0, 1606, y0 + 82)
		local row = Kit.box(panel, R, rowRect.x0, rowRect.y0, rowRect.x1, rowRect.y1, {
			Name = `Other{i}`,
			ZIndex = 3,
		})
		Kit.rule(row, rowRect, 1050, 1606, y0 + 87)
		refs.others[i] = {
			holder = row,
			icon = Kit.icon("hammer", row, rowRect, 1072, y0 + 18, 1120, y0 + 66),
			title = Kit.word(
				row,
				rowRect,
				1140,
				y0 + 11,
				1600,
				y0 + 43,
				{ Text = "", ZIndex = 4 },
				1.8
			),
			text = Kit.word(row, rowRect, 1140, y0 + 46, 1600, y0 + 72, {
				Text = "",
				TextColor3 = PEACH,
				FontFace = Forge.Fonts.soft,
				ZIndex = 4,
			}, 1),
		}
	end
	refs.empty = Kit.word(panel, R, 1070, 420, 1586, 520, {
		Name = "Empty",
		Text = "Break materials at the bench and they show here.",
		TextColor3 = MUTED,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
		ZIndex = 4,
	}, 0)
	Forge.textSize(refs.empty, 28)
end

local SHOWN_WITH_ONE = { "slabGlow", "rarity", "slotTag", "specialtyTag", "statBox" }

local function showDetail()
	local key = selected
	local material = if key then Parts.parse(key) else nil
	local shown = key ~= nil and material ~= nil
	for _, name in SHOWN_WITH_ONE do
		refs[name].Visible = shown
	end
	for _, row in refs.others do
		row.holder.Visible = shown
	end
	refs.empty.Visible = not shown
	if not (key and material) then
		refs.name.Text = "No materials yet"
		refs.name.TextColor3 = CREAM
		Kit.slab(refs.slab, nil, 1.3)
		return
	end
	local rarityId = Kit.rarity(key)
	local tone = Kit.rarityText(key)
	local dark = Color3.fromHex("#2A1512")
	refs.slabGlow.BackgroundColor3 = tone
	Kit.slab(refs.slab, key, 1.32, true)

	refs.name.Text = Parts.name(key)
	refs.name.TextColor3 = Kit.rarityText(key)
	refs.rarity.Text = `{rarityId} · {Format.chance(Parts.chance(key))}`
	refs.rarity.TextColor3 = tone

	local best = Kit.bestSlot(key)
	local slotForPreview = if filter == "all" then best else filter
	refs.tryPart.Text = `View in {Parts.SLOT_NAMES[slotForPreview]} slot`
	refs.slotWord.Text = Parts.SLOT_NAMES[best]
	Forge.setIcon(refs.slotIcon, Kit.SLOT_ICON[best])
	refs.slotTag.BackgroundColor3 = tone:Lerp(dark, 0.62)
	local slotRim = refs.slotTag:FindFirstChild("Rim") :: UIStroke?
	if slotRim then
		slotRim.Color = tone:Lerp(dark, 0.3)
	end
	local specialty = Kit.SPECIALTY[material.specialty] or Kit.SPECIALTY.all
	refs.specialtyWord.Text = specialty.text
	Forge.setIcon(refs.specialtyIcon, specialty.icon)
	Forge.recolorIcon(refs.specialtyIcon, Forge.ICON_GOLD)

	local iconName, statName, _, value = Kit.stat(key, best)
	Forge.setIcon(refs.statIcon, iconName)
	refs.statName.Text = statName
	refs.statValue.Text = value

	local others = {}
	for _, slot in Parts.SLOTS do
		if slot ~= best then
			table.insert(others, slot)
		end
	end
	for i, row in refs.others do
		local slot = others[i] :: Slot
		local _, name, value2 = Kit.stat(key, slot)
		Forge.setIcon(row.icon, Kit.SLOT_ICON[slot])
		row.title.Text = `As a {Parts.SLOT_NAMES[slot]} · {name} {value2}`
		row.text.Text = Kit.SLOT_DOES[slot]
	end
end

---------------------------------------------------------------------------
-- Building and refreshing
---------------------------------------------------------------------------
function MaterialsPage.build(root: Frame, changed: () -> ())
	onChange = changed
	local sheet = Kit.sheet(root, SHEET)
	buildHeader(sheet)
	buildFilters(sheet)
	-- the grid reaches past the cards so the rare cards' outer glow isn't cut off
	grid = Kit.grid(sheet, SHEET, rect(46, 226, 1026, 882), {
		columns = 4,
		cardW = 221,
		cardH = 200,
		gapX = 15,
		gapY = 16,
		top = 24,
		make = makeCard,
		fill = fillCard,
	})
	refs.listEmpty = Kit.word(sheet, SHEET, 90, 470, 990, 530, {
		Name = "ListEmpty",
		Text = "",
		TextColor3 = MUTED,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
		ZIndex = 4,
	}, 0)
	Forge.textSize(refs.listEmpty, 28)
	buildDetail(sheet)
	Kit.moveTo(sheet, PLACE)
	-- the rarest cards breathe while the page shows
	RunService.Heartbeat:Connect(function()
		if root.Visible and sheet.Visible then
			CardAura.step(auras, os.clock())
			stepFlips()
		end
	end)
end

function MaterialsPage.refresh(profile: Profile)
	local all = Parts.sorted(profile.materials or {}, nil)

	local keys = {}
	for _, key in all do
		if matches(key) then
			table.insert(keys, key)
		end
	end
	refs.kinds.Text = if #keys == #all then `{#all} types` else `{#keys} of {#all}`
	refs.detail.Visible = #keys > 0
	grid.keys = keys
	refs.listEmpty.Visible = #keys == 0
	refs.listEmpty.Text = if #all == 0
		then "Finish a nail at the bench to collect a material."
		else "No matches. Clear the search or choose All."
	if not (selected and table.find(keys, selected)) then
		selected = keys[1]
	end
	-- the page just opened on new finds: the first few lie face down and
	-- turn over in reading order
	if flipping then
		flipping = false
		local n = 0
		for _, key in keys do
			if fresh[key] and n < FLIP_MAX then
				flipAt[key] = Motion.clock() + FLIP_WAIT + n * FLIP_GAP
				n += 1
			end
		end
	end
	Kit.layout(grid)
	showDetail()
end

-- The page opens: the list from the top; `found` (parts found since it
-- last opened) turn over and wear NEW.
function MaterialsPage.opened(found: { [string]: boolean }?)
	grid.scroll.CanvasPosition = Vector2.zero
	fresh = found or {}
	table.clear(flipAt)
	flipping = next(fresh) ~= nil
end

return MaterialsPage
