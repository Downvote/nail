--!strict
-- The Materials page, after its reference: one big sheet with a peach rim.
-- Along the top, the cubes and the title (from the sheet's left, no
-- sprig), a rule, and how
-- many kinds you have; under it the filter pills (All, Head, Handle,
-- Socket: the slot a material is best in, all-rounders in every one) and a
-- search box. On the left your materials, rarest first, as raised cards:
-- the slab, the name, its chance, how many you hold and what it gives in
-- its best slot. On the right the one picked: its slab in a soft round
-- glow of its rarity's colour (as a picked card's), its name and chance, its best slot and specialty,
-- its main stat, its ability with what it does, and what it gives in the
-- other two slots.
--
-- Built in the reference's own pixels (1672 x 941), then moved up a little
-- so the sheet sits in the middle of the menu's stage.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Types = require(Shared.Types)
local Format = require(Shared.Logic.Format)
local Parts = require(Shared.Logic.Parts)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)
local Kit = require(script.Parent.Kit)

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
local filterSlider: Forge.Slider
local onChange: () -> () = function() end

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

local function pick(key: string)
	if selected ~= key then
		Sounds.play("click", 1.5)
		selected = key
		onChange()
	end
end

---------------------------------------------------------------------------
-- The header, the filters and the search box
---------------------------------------------------------------------------
local function buildHeader(sheet: Frame)
	refs.titleIcon = Kit.icon("cubes", sheet, SHEET, 70, 50, 150, 128, Color3.fromHex("#FFF3E8"))
	refs.title = Forge.display(
		Forge.box(SHEET, 176, 57, 494, 121, {
			Name = "Title",
			Text = "Materials",
			TextColor3 = CREAM,
			ZIndex = 3,
			Parent = sheet,
		}),
		{ outline = 0, shadow = 3, shadowTransparency = 0.45 }
	)
	Kit.rule(sheet, SHEET, 60, 560, 140)

	-- how many kinds you have, quietly beside the filters
	refs.kindsIcon = Kit.icon("layers", sheet, SHEET, 726, 168, 762, 204, PEACH)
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
		Forge.box(searchRect, 1120, 168, 1590, 202, {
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
	local card: Kit.Card
	Kit.hit(body, function()
		local key = card.index and grid.keys[card.index]
		if key then
			pick(key)
		end
	end)
	card = {
		holder = holder,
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
	card.name.TextColor3 = Kit.nameColor(key)
	card.chance.Text = Format.chance(Parts.chance(key))
	card.chance.TextColor3 = Kit.rarityText(key)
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
	Forge.restroke(rim, if picked then 3.5 else 2)
	card.halo.Visible = picked
	card.glow.Visible = picked
	if picked then
		card.glow.BackgroundColor3 = Kit.rarityText(key)
	end
end

---------------------------------------------------------------------------
-- The picked material
---------------------------------------------------------------------------
local DETAIL = rect(1036, 222, 1620, 880)
local OTHER_ROWS = { 662, 754 }

-- The picked material, standing on the scene as the reference's does: no
-- panel round it, gold rules between its parts.
local function buildDetail(sheet: Frame)
	local R = DETAIL
	local panel = Kit.box(sheet, SHEET, R.x0, R.y0, R.x1, R.y1, { Name = "Detail", ZIndex = 2 })
	refs.detail = panel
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

	-- its ability, and what it does
	local abilityRect = rect(1050, 498, 1606, 602)
	local ability =
		Kit.box(panel, R, abilityRect.x0, abilityRect.y0, abilityRect.x1, abilityRect.y1, {
			Name = "Ability",
			ZIndex = 3,
		})
	refs.abilityBox = ability
	Kit.icon("spark4", ability, abilityRect, 1072, 506, 1114, 548, Forge.ICON_GOLD)
	refs.abilityName = Kit.word(ability, abilityRect, 1130, 509, 1600, 544, {
		Text = "",
		TextColor3 = GOLD,
		ZIndex = 4,
	}, 1.8)
	refs.abilityText = Kit.word(ability, abilityRect, 1130, 549, 1600, 600, {
		Name = "Does",
		Text = "",
		TextColor3 = PEACH,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		FontFace = Forge.Fonts.soft,
		ZIndex = 4,
	}, 1)
	Forge.textSize(refs.abilityText, 25)
	Kit.rule(panel, R, 1050, 1606, 614)

	-- what it gives in its other two slots
	Kit.word(panel, R, 1060, 624, 1400, 654, {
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

local SHOWN_WITH_ONE = { "slabGlow", "rarity", "slotTag", "specialtyTag", "statBox", "abilityBox" }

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
	refs.name.TextColor3 = Kit.titleColor(key)
	refs.rarity.Text = `{rarityId} · {Format.chance(Parts.chance(key))}`
	refs.rarity.TextColor3 = tone

	local best = Kit.bestSlot(key)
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

	local ability = Kit.ability(key)
	refs.abilityName.Text = if ability then `Ability — {ability}` else "No Ability"
	refs.abilityText.Text = if ability
		then Kit.describe(Parts.effects(key))
		else material.description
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
	grid = Kit.grid(sheet, SHEET, rect(60, 226, 1012, 882), {
		columns = 4,
		cardW = 221,
		cardH = 200,
		gapX = 15,
		gapY = 16,
		top = 10,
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
	-- soft dark patches behind the lettering, as the references paint them,
	-- each fitted to what it backs
	Kit.shadeFit(sheet, { refs.titleIcon, refs.title }, 0.7, 48)
	Kit.shadeFit(sheet, { refs.kindsIcon, refs.kinds }, 0.65, 30)
	local column: { GuiObject } = {
		refs.slab,
		refs.name,
		refs.rarity,
		refs.statBox,
		refs.abilityBox,
		refs.slotTag,
		refs.empty,
	}
	for _, row in refs.others do
		table.insert(column, row.holder)
	end
	Kit.shadeFit(sheet, column, 0.7, 56)
	Kit.moveTo(sheet, PLACE)
end

function MaterialsPage.refresh(profile: Profile)
	local all = Parts.sorted(profile.materials or {}, nil)
	refs.kinds.Text = if #all == 1 then "1 kind" else `{#all} kinds`
	local keys = {}
	for _, key in all do
		if matches(key) then
			table.insert(keys, key)
		end
	end
	grid.keys = keys
	refs.listEmpty.Visible = #keys == 0
	refs.listEmpty.Text = if #all == 0
		then "No materials yet: break some at the bench."
		else "No materials match."
	if not (selected and table.find(keys, selected)) then
		selected = keys[1]
	end
	Kit.layout(grid)
	showDetail()
end

-- The page opens: the list from the top.
function MaterialsPage.opened()
	grid.scroll.CanvasPosition = Vector2.zero
end

return MaterialsPage
