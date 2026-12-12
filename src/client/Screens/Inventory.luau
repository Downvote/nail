--!strict
-- The Hammers tab, after its four reference screens. Four tabs along the
-- top (Hammers, Materials, Run History, Crafting), each page with its
-- heading (a round badge, the title, a line under it and the gold rule).
--
--   Hammers     Categories on the left (All Hammers, Equipped, Favorites,
--               Recent, with counts), rarity checkboxes with counts and a
--               Craft Hammers button; a searchable, sortable 4 x 4 grid of
--               hammer cards (rarity tint, star, name, "1 in X") in pages;
--               and the picked hammer on the right: its preview and level,
--               rarity, material, chance and copies owned, stats, special
--               effect, and Equip / Sell. Ticking rarities also offers to
--               sell every plain hammer of them (under the grid).
--   Materials   Every material, commonest first, five to a row: its slab in
--               3D, its name, "1 in X" ("???" until you break one) and
--               how many are in your stash.
--   Run History Your last runs: when, how far, how deep, coins, the find.
--   Crafting    Every hammer there is and its recipe (Screens/Collection).
--
-- Everything is placed in the references' pixels (Forge.box on the
-- 1672 x 941 screen); the tab strip and headings move a little between the
-- pages, as the references draw them. The grid reuses its cards, so paging
-- and filtering only re-point previews; while the tab is hidden a changed
-- profile waits until it opens.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local Effects = require(Shared.Logic.Effects)
local Format = require(Shared.Logic.Format)
local Materials = require(Shared.Logic.Materials)
local Selling = require(Shared.Logic.Selling)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Actions = require(Client.Actions)
local Sounds = require(Client.Sounds)
local Collection = require(script.Parent.Collection)

type HammerData = Types.HammerData
type Profile = Types.Profile
type Rect = Forge.Rect

type SubTab = "hammers" | "materials" | "history" | "collection"
type Category = "all" | "equipped" | "favorites" | "recent"
type Slot = {
	frame: Frame,
	fill: UIGradient,
	rim: UIStroke,
	preview: Frame,
	name: TextLabel,
	chance: TextLabel,
	star: TextButton,
	starIcon: Frame,
	check: Frame,
	id: string?, -- the hammer it shows
}
type Sort = { label: string, cmp: (HammerData, HammerData) -> boolean }
type Tabs = { y: { number }, x: { { number } } }

local Inventory = {}

local SCREEN = Forge.SCREEN
local RC = Forge.REF_C
local RECENT = 15 -- hammers the Recent category holds
local PER_PAGE = 16
local CREAM = RC.cream
local DARK_INK = Color3.fromHex("#3A2208")

local SUBTABS: { { id: SubTab, label: string, icon: string } } = {
	{ id = "hammers", label = "Hammers", icon = "tabHammer" },
	{ id = "materials", label = "Materials", icon = "tabCubes" },
	{ id = "history", label = "Run History", icon = "tabClock" },
	{ id = "collection", label = "Crafting", icon = "tabChest" },
}
-- where each page's reference draws the four tabs
local TABS_AT: { [SubTab]: Tabs } = {
	hammers = { y = { 18, 77 }, x = { { 260, 531 }, { 542, 815 }, { 828, 1106 }, { 1117, 1410 } } },
	materials = {
		y = { 15, 78 },
		x = { { 259, 543 }, { 556, 836 }, { 850, 1132 }, { 1145, 1433 } },
	},
	history = { y = { 18, 79 }, x = { { 251, 533 }, { 545, 825 }, { 838, 1123 }, { 1134, 1419 } } },
	collection = {
		y = { 13, 71 },
		x = { { 242, 500 }, { 515, 782 }, { 797, 1081 }, { 1096, 1373 } },
	},
}
local HEADINGS: { [SubTab]: Forge.HeadingSpec } = {
	hammers = {
		badge = "badgeAnvil",
		badgeBox = { 55, 75, 140, 155 },
		title = "Hammer Inventory",
		titleBox = { 158, 87, 640, 134 },
		subtitle = "Browse and manage your hammers.",
		subtitleBox = { 163, 135, 640, 155 },
		rule = { 575, 1085, 122.5, 833 },
		ruleLook = { icon = 36.5, gap = 35, thick = 4 },
	},
	materials = {
		badge = "badgeCubes",
		badgeBox = { 59, 96, 147, 184 },
		title = "Materials",
		titleBox = { 164, 87.5, 580, 145.5 },
		subtitle = "Everything you can break, and how rare it is.",
		subtitleBox = { 167, 151, 760, 174 },
		rule = { 515, 1195, 132.5, 854 },
		ruleLook = { icon = 43, gap = 41, thick = 5 },
	},
	history = {
		badge = "badgeClock",
		badgeBox = { 61, 108, 154, 201 },
		title = "Run History",
		titleBox = { 182, 101.5, 580, 160.5 },
		subtitle = `Your last {Config.HISTORY_LENGTH} runs.`,
		subtitleBox = { 183, 161.5, 560, 189.5 },
		rule = { 505, 1165, 151.5, 835 },
		ruleLook = { icon = 50.5, gap = 43, thick = 6 },
	},
	collection = {
		badge = "badgeCube",
		badgeBox = { 94, 94, 183, 183 },
		title = "Crafting",
		titleBox = { 209, 84.5, 580, 141.5 },
		subtitle = "Craft hammers from the materials you break.",
		subtitleBox = { 210, 141.5, 640, 166.5 },
		rule = { 465, 1325, 126.5, 836 },
		ruleLook = { icon = 42, gap = 39, thick = 4 },
	},
}

-- the Hammers page's three panels
local LEFT = Forge.rect(28, 176, 345, 834)
local CENTRE = Forge.rect(360, 176, 1080, 834)
local RIGHT = Forge.rect(1092, 177, 1650, 830)
-- the grid's cards: four columns and four rows
local CARD_X = { 381, 555, 729, 903 }
local CARD_W = 164
local CARD_Y = { 256, 389, 522, 655 }
local CARD_H = 123

local function idNumber(hammer: HammerData): number
	return tonumber(string.match(hammer.id, "%d+")) or 0
end

local SORTS: { Sort } = {
	{ label = "Rarity (High → Low)", cmp = Hammers.compare },
	{
		label = "Rarity (Low → High)",
		cmp = function(a, b)
			return Hammers.compare(b, a)
		end,
	},
	{
		label = "Power (High → Low)",
		cmp = function(a, b)
			local pa, pb = Hammers.power(a), Hammers.power(b)
			if pa ~= pb then
				return pa > pb
			end
			return Hammers.compare(a, b)
		end,
	},
	{
		label = "Level (High → Low)",
		cmp = function(a, b)
			local la, lb = Hammers.level(a), Hammers.level(b)
			if la ~= lb then
				return la > lb
			end
			return Hammers.compare(a, b)
		end,
	},
	{
		label = "Newest First",
		cmp = function(a, b)
			local na, nb = idNumber(a), idNumber(b)
			if na ~= nb then
				return na > nb
			end
			return Hammers.compare(a, b)
		end,
	},
	{
		label = "Name (A → Z)",
		cmp = function(a, b)
			local ta, tb = Hammers.template(a).name, Hammers.template(b).name
			if ta ~= tb then
				return ta < tb
			end
			return a.id < b.id
		end,
	},
}
local NEWEST = 5 -- the sort Recent uses

-- what's showing
local sub: SubTab = "hammers"
local category: Category = "all"
local rarityFilter: { [string]: boolean } = {}
local search = ""
local sortIndex = 1
local pageIndex = 1
local selected: string? = nil -- hammer id
local sellArmed: string? = nil
local bulkArmed = false

local refs: { [string]: any } = {}
local page: Frame? = nil
local slots: { Slot } = {}
local previews: { [string]: Forge.Shown } = {}
local detailShown: Forge.Shown? = nil
local categoryRows: { [Category]: { frame: TextButton, count: TextLabel, name: TextLabel } } = {}
local rarityRows: { [string]: { tick: Frame, box: Frame, count: TextLabel } } = {}
local subButtons: { [SubTab]: TextButton } = {}
local subPages: { [SubTab]: GuiObject } = {}
local headings: { [SubTab]: Frame } = {}
local materialCards: { [string]: { [string]: any } } = {}
local statColumns: { { icon: Frame, name: TextLabel, value: TextLabel } } = {}
local openList: GuiObject? = nil
local subListeners: { () -> () } = {}

local rebuild: () -> ()

---------------------------------------------------------------------------
-- Small parts
---------------------------------------------------------------------------
-- Lettering at a reference box inside `rect`.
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

-- A plain frame at a reference box inside `rect`.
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

-- An invisible button over the whole of `parent`.
local function hit(parent: GuiObject, onClick: () -> ()): TextButton
	local button = UI.new("TextButton", {
		Name = "Hit",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		ZIndex = parent.ZIndex + 3,
		Parent = parent,
	}) :: TextButton
	button.Activated:Connect(onClick)
	return button
end

-- A thin line across a panel at y, fading at its ends.
local function divider(parent: GuiObject, rect: Rect, x0: number, x1: number, y: number)
	local line = box(parent, rect, x0, y - 1, x1, y + 1, {
		Name = "Divider",
		BackgroundColor3 = Color3.fromHex("#8C6A50"),
		BackgroundTransparency = 0.2,
	})
	UI.new("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.6),
			NumberSequenceKeypoint.new(0.15, 0),
			NumberSequenceKeypoint.new(0.85, 0),
			NumberSequenceKeypoint.new(1, 0.6),
		}),
		Parent = line,
	})
end

-- "Celestial Ore Hammer" -> "Celestial Ore\nHammer", as the cards set it.
local function twoLines(name: string): string
	local head = string.match(name, "^(.-) Hammer$")
	return if head then `{head}\nHammer` else name
end

local function closeList()
	if openList then
		openList:Destroy()
		openList = nil
	end
end

---------------------------------------------------------------------------
-- Top: the four tabs and the headings
---------------------------------------------------------------------------
local function styleSubTabs()
	local at = TABS_AT[sub]
	for i, tab in SUBTABS do
		local button = subButtons[tab.id]
		local x = at.x[i]
		button.Position, button.Size = Forge.at(SCREEN, x[1], at.y[1], x[2], at.y[2])
		Forge.stylePill(button, if tab.id == sub then "gold" else "tab")
	end
	for id, heading in headings do
		heading.Visible = id == sub
	end
end

local function setSub(id: SubTab)
	if sub == id then
		return
	end
	sub = id
	pageIndex = 1
	closeList()
	styleSubTabs()
	rebuild()
	for _, fn in subListeners do
		fn()
	end
end

local function buildTop(root: Frame)
	for _, tab in SUBTABS do
		local button = Forge.pill(
			{
				Name = tab.id,
				Text = tab.label,
				ZIndex = 2,
				Parent = root,
			},
			"tab",
			function()
				setSub(tab.id)
			end,
			12
		)
		local label = button:FindFirstChild("Label") :: TextLabel
		label.AnchorPoint = Vector2.new(0.5, 0.5)
		label.Position = UDim2.fromScale(0.625, 0.5)
		label.Size = UDim2.fromScale(0.62, 0.5)
		Forge.icon(tab.icon, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.22, 0.5),
			Size = UDim2.fromScale(0.95, 0.95),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			ZIndex = button.ZIndex + 1,
			Parent = button,
		})
		subButtons[tab.id] = button
	end
	for id, spec in HEADINGS do
		local holder = UI.new("Frame", {
			Name = `Heading_{id}`,
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Visible = false,
			Parent = root,
		}) :: Frame
		Forge.heading(holder, SCREEN, spec)
		headings[id] = holder
	end
end

---------------------------------------------------------------------------
-- Hammers: the left panel
---------------------------------------------------------------------------
local function setCategory(id: Category)
	if category ~= id then
		Sounds.play("click", 1.4)
		category = id
		pageIndex = 1
		rebuild()
	end
end

local function toggleRarity(id: string)
	Sounds.play("click", 1.4)
	rarityFilter[id] = if rarityFilter[id] then nil else true
	bulkArmed = false
	pageIndex = 1
	rebuild()
end

local CATEGORY_ROWS: { { id: Category, label: string, icon: string, y: number } } = {
	{ id = "all", label = "All Hammers", icon = "tabHammer", y = 261.5 },
	{ id = "equipped", label = "Equipped", icon = "checkGreen", y = 303 },
	{ id = "favorites", label = "Favorites", icon = "starGold", y = 340 },
	{ id = "recent", label = "Recent", icon = "clockGold", y = 376.5 },
}

local function buildLeft(root: Frame)
	local panel = Forge.goldPanel(
		Forge.box(SCREEN, LEFT.x0, LEFT.y0, LEFT.x1, LEFT.y1, { Name = "Left", Parent = root }),
		24
	)
	Forge.refIcon("tag", LEFT, 54, 190, 100, 236, { Parent = panel })
	word(panel, LEFT, 113, 195, 330, 227, { Text = "Categories" }, 2)

	for _, row in CATEGORY_ROWS do
		local y = row.y
		local rowRect = Forge.rect(43, y - 20.5, 329, y + 20.5)
		local button = UI.new(
			"TextButton",
			Forge.box(LEFT, rowRect.x0, rowRect.y0, rowRect.x1, rowRect.y1, {
				Name = row.id,
				AutoButtonColor = false,
				BackgroundColor3 = Color3.new(1, 1, 1),
				BackgroundTransparency = 1,
				Text = "",
				Parent = panel,
			})
		) :: TextButton
		UI.new("UIGradient", { Name = "Fill", Rotation = 90, Parent = button })
		Forge.corner(button, 10)
		Forge.goldRim(button, Forge.RIM_BRIGHT, 2).Enabled = false
		Forge.refIcon(row.icon, rowRect, 56, y - 17, 92, y + 17, { ZIndex = 2, Parent = button })
		local name = word(button, rowRect, 106, y - 12.5, 260, y + 12.5, {
			Name = "Name",
			Text = row.label,
			ZIndex = 2,
		}, 1.5)
		local count = word(button, rowRect, 250, y - 12.5, 314, y + 12.5, {
			Name = "Count",
			TextXAlignment = Enum.TextXAlignment.Right,
			Text = "0",
			ZIndex = 2,
		}, 1.5)
		button.Activated:Connect(function()
			setCategory(row.id)
		end)
		categoryRows[row.id] = { frame = button, count = count, name = name }
	end
	divider(panel, LEFT, 51, 322, 407)

	Forge.refIcon("layers", LEFT, 54, 412, 100, 458, { Parent = panel })
	word(panel, LEFT, 113, 420, 330, 452, { Text = "Rarity" }, 2)
	for i, rarity in Config.RARITIES do
		local y = 475 + (i - 1) * 30.6
		local rowRect = Forge.rect(50, y - 15, 330, y + 15)
		local button = UI.new(
			"TextButton",
			Forge.box(LEFT, rowRect.x0, rowRect.y0, rowRect.x1, rowRect.y1, {
				Name = rarity.id,
				BackgroundTransparency = 1,
				Text = "",
				Parent = panel,
			})
		) :: TextButton
		local check = Forge.inset(
			Forge.box(rowRect, 58, y - 11.5, 81, y + 11.5, { Name = "Box", Parent = button }),
			Color3.fromHex("#1C1314"),
			Color3.fromHex("#6A5450"),
			4,
			1.5
		)
		local tick = UI.new("Frame", {
			Name = "Tick",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Color3.fromHex("#F7B92E"),
			BorderSizePixel = 0,
			Visible = false,
			Parent = check,
		}) :: Frame
		Forge.corner(tick, 4)
		Forge.icon("check", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.86, 0.86),
			Color = DARK_INK,
			Accent = DARK_INK,
			Parent = tick,
		})
		Forge.refIcon(Forge.gem(rarity.id), rowRect, 98, y - 13, 124, y + 13, { Parent = button })
		word(button, rowRect, 138, y - 12, 300, y + 12, {
			TextColor3 = Forge.rarityText(rarity.id),
			Text = rarity.id,
		}, 1.5)
		local count = word(button, rowRect, 280, y - 12, 318, y + 12, {
			TextXAlignment = Enum.TextXAlignment.Right,
			Text = "0",
		}, 1.5)
		button.Activated:Connect(function()
			toggleRarity(rarity.id)
		end)
		rarityRows[rarity.id] = { tick = tick, box = check, count = count }
	end
	divider(panel, LEFT, 51, 322, 722)

	-- hammers come from crafting: a way there
	local craftRect = Forge.rect(43, 745, 331, 808)
	local craft = Forge.pill(
		Forge.box(LEFT, craftRect.x0, craftRect.y0, craftRect.x1, craftRect.y1, {
			Name = "Craft",
			Text = "Craft Hammers",
			Parent = panel,
		}),
		"green",
		function()
			setSub("collection")
		end,
		16
	)
	local label = craft:FindFirstChild("Label") :: TextLabel
	label.AnchorPoint = Vector2.new(0, 0.5)
	label.Position = UDim2.fromScale((112 - 43) / 288, 0.5)
	label.Size = UDim2.fromScale((322 - 112) / 288, 27 / 63)
	label.TextXAlignment = Enum.TextXAlignment.Left
	Forge.refIcon("crossedHammers", craftRect, 57, 755, 102, 800, {
		ZIndex = craft.ZIndex + 1,
		Parent = craft,
	})
end

---------------------------------------------------------------------------
-- Hammers: the grid
---------------------------------------------------------------------------
local function choose(id: string)
	if selected ~= id then
		Sounds.play("click", 1.5)
		selected = id
		sellArmed = nil
		rebuild()
	end
end

local function makeSlot(panel: Frame, index: number): Slot
	local column = (index - 1) % 4 + 1
	local row = (index - 1) // 4 + 1
	local x0, y0 = CARD_X[column], CARD_Y[row]
	local card = Forge.rect(x0, y0, x0 + CARD_W, y0 + CARD_H)
	local frame = UI.new(
		"Frame",
		Forge.box(CENTRE, card.x0, card.y0, card.x1, card.y1, {
			Name = `Card{index}`,
			BackgroundColor3 = Color3.new(1, 1, 1),
			BorderSizePixel = 0,
			Parent = panel,
		})
	) :: Frame
	local fill =
		UI.new("UIGradient", { Name = "Fill", Rotation = 90, Parent = frame }) :: UIGradient
	Forge.corner(frame, 12)
	local rim = Forge.stroke(frame, Color3.new(1, 1, 1), 1.5, 0.55)
	rim.Name = "Rim"
	-- the picked card's glow (shown on it alone)
	local glow = Forge.halo(frame, Color3.fromHex("#F7A020"), 8, 0.6, 12)
	glow.Name = "Picked"
	local preview =
		box(frame, card, x0 + 24, y0 - 1, x0 + CARD_W - 24, y0 + 70, { Name = "Preview" })
	local name = word(frame, card, x0 + 6, y0 + 63, x0 + CARD_W - 6, y0 + 103, {
		Name = "Name",
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		Text = "",
		ZIndex = 2,
	}, 1.5)
	local chance = word(frame, card, x0 + 8, y0 + 105, x0 + CARD_W - 8, y0 + 125, {
		Name = "Chance",
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "",
		ZIndex = 2,
	}, 1.2)
	local slot: Slot
	hit(frame, function()
		if slot.id then
			choose(slot.id)
		end
	end)
	local star = UI.new(
		"TextButton",
		Forge.box(card, x0 + 120, y0 + 5, x0 + 160, y0 + 41, {
			Name = "Star",
			BackgroundTransparency = 1,
			Text = "",
			ZIndex = frame.ZIndex + 4,
			Parent = frame,
		})
	) :: TextButton
	local starIcon = Forge.icon("starOutline", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.82, 0.82),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		ZIndex = star.ZIndex,
		Parent = star,
	})
	star.Activated:Connect(function()
		local profile = State.profile
		local id = slot.id
		if profile and id then
			Sounds.play("click", 1.6)
			Actions.favorite(id, not profile.favorites[id])
		end
	end)
	local check = Forge.refIcon("checkGreen", card, x0 + 9, y0 + 7, x0 + 42, y0 + 40, {
		ZIndex = 3,
		Visible = false,
		Parent = frame,
	})
	slot = {
		frame = frame,
		fill = fill,
		rim = rim,
		preview = preview,
		name = name,
		chance = chance,
		star = star,
		starIcon = starIcon,
		check = check,
	}
	return slot
end

-- The sort's list of choices, opened under its button.
local function openSorts()
	if openList then
		closeList()
		return
	end
	local root = page
	local button = refs.sort :: TextButton
	if not root then
		return
	end
	local catcher = UI.new("TextButton", {
		Name = "SortList",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		ZIndex = 40,
		Parent = root,
	}) :: TextButton
	catcher.Activated:Connect(closeList)
	local rowH = 40
	local list = Forge.rect(742, 242, 1063, 242 + 10 + rowH * #SORTS)
	local panel = Forge.goldPanel(
		Forge.box(SCREEN, list.x0, list.y0, list.x1, list.y1, { ZIndex = 41, Parent = catcher }),
		12,
		{ inner = 0 }
	)
	for i, sort in SORTS do
		local y0 = list.y0 + 5 + (i - 1) * rowH
		local rowRect = Forge.rect(list.x0 + 6, y0, list.x1 - 6, y0 + rowH)
		local row = UI.new(
			"TextButton",
			Forge.box(list, rowRect.x0, rowRect.y0, rowRect.x1, rowRect.y1, {
				AutoButtonColor = false,
				BackgroundColor3 = Color3.fromHex("#5A3E36"),
				BackgroundTransparency = if i == sortIndex then 0.3 else 1,
				Text = "",
				ZIndex = 42,
				Parent = panel,
			})
		) :: TextButton
		Forge.corner(row, 8)
		word(row, rowRect, list.x0 + 20, y0 + 7, list.x1 - 20, y0 + rowH - 7, {
			FontFace = Forge.Fonts.soft,
			Text = sort.label,
			ZIndex = 43,
		}, 1)
		row.MouseEnter:Connect(function()
			row.BackgroundTransparency = 0.15
		end)
		row.MouseLeave:Connect(function()
			row.BackgroundTransparency = if i == sortIndex then 0.3 else 1
		end)
		row.Activated:Connect(function()
			Sounds.play("click", 1.4)
			closeList()
			sortIndex = i
			pageIndex = 1
			button.Text = `Sort: {sort.label}`
			rebuild()
		end)
	end
	openList = catcher
end

local function buildCentre(root: Frame)
	local panel = Forge.goldPanel(
		Forge.box(
			SCREEN,
			CENTRE.x0,
			CENTRE.y0,
			CENTRE.x1,
			CENTRE.y1,
			{ Name = "Centre", Parent = root }
		),
		24
	)
	-- search
	local searchRect = Forge.rect(379, 191, 721, 238)
	local searchBox = Forge.inset(
		Forge.box(CENTRE, searchRect.x0, searchRect.y0, searchRect.x1, searchRect.y1, {
			Name = "Search",
			Parent = panel,
		}),
		Color3.fromHex("#1B1314"),
		Color3.fromHex("#6A4C40"),
		12,
		1.5
	)
	Forge.refIcon("search", searchRect, 392, 200, 422, 230, { Parent = searchBox })
	local input = UI.new(
		"TextBox",
		Forge.box(searchRect, 444, 200, 708, 229, {
			Name = "Input",
			BackgroundTransparency = 1,
			ClearTextOnFocus = false,
			FontFace = Forge.Fonts.soft,
			PlaceholderText = "Search hammer...",
			PlaceholderColor3 = Color3.fromHex("#CDBDB2"),
			Text = "",
			TextColor3 = CREAM,
			TextScaled = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = searchBox,
		})
	) :: TextBox
	input:GetPropertyChangedSignal("Text"):Connect(function()
		if search ~= input.Text then
			search = input.Text
			pageIndex = 1
			rebuild()
		end
	end)
	-- sort
	local sortRect = Forge.rect(742, 191, 1063, 238)
	local sort = Forge.pill(
		Forge.box(CENTRE, sortRect.x0, sortRect.y0, sortRect.x1, sortRect.y1, {
			Name = "Sort",
			Text = `Sort: {SORTS[sortIndex].label}`,
			Parent = panel,
		}),
		"tab",
		openSorts,
		12
	)
	local sortLabel = sort:FindFirstChild("Label") :: TextLabel
	sortLabel.FontFace = Forge.Fonts.soft
	sortLabel.AnchorPoint = Vector2.new(0, 0.5)
	sortLabel.Position = UDim2.fromScale((761 - 742) / 321, 0.5)
	sortLabel.Size = UDim2.fromScale((1016 - 761) / 321, 28 / 47)
	sortLabel.TextXAlignment = Enum.TextXAlignment.Left
	Forge.refIcon("chevronDown", sortRect, 1024, 203, 1050, 227, {
		ZIndex = sort.ZIndex + 1,
		Parent = sort,
	})
	refs.sort = sort

	for i = 1, PER_PAGE do
		table.insert(slots, makeSlot(panel, i))
	end
	refs.empty = word(panel, CENTRE, 400, 470, 1040, 510, {
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = RC.muted,
		Text = "No hammers here yet.",
		Visible = false,
	}, 1)

	-- the pager
	local function pager(x0: number, icon: string, step: number)
		local r = Forge.rect(x0, 787, x0 + 63, 823)
		local button = Forge.pill(
			Forge.box(CENTRE, r.x0, r.y0, r.x1, r.y1, { Name = icon, Text = "", Parent = panel }),
			"tab",
			function()
				closeList()
				pageIndex += step
				rebuild()
			end,
			9
		)
		Forge.refIcon(icon, r, x0 + 19, 791, x0 + 44, 819, {
			ZIndex = button.ZIndex + 1,
			Parent = button,
		})
	end
	pager(585, "arrowLeft", -1)
	pager(805, "arrowRight", 1)
	refs.pageLabel = word(panel, CENTRE, 660, 790.5, 795, 820.5, {
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "1 / 1",
	}, 2)

	-- with rarities ticked: sell every plain hammer of them (two presses)
	local bulk, setBulk = Forge.pill(
		Forge.box(CENTRE, 880, 787, 1062, 823, {
			Name = "BulkSell",
			Text = "",
			Visible = false,
			Parent = panel,
		}),
		"grey",
		function()
			local profile = State.profile
			if not profile then
				return
			end
			if not bulkArmed then
				bulkArmed = true
				rebuild()
				return
			end
			bulkArmed = false
			for id in rarityFilter do
				if #Selling.planRarity(profile, id).ids > 0 then
					Actions.sellRarity(id)
				end
			end
			rebuild()
		end,
		9
	)
	refs.bulkSell = bulk
	refs.setBulkSell = setBulk
end

---------------------------------------------------------------------------
-- Hammers: the picked hammer
---------------------------------------------------------------------------
-- three columns across the reference's four (Combo Speed is gone)
local STAT_ICONS = { "statPower", "statLuck", "statGain" }
local STAT_NAMES = { "Power", "Luck", "Combo\nGain" }
local STAT_COLUMNS: { { icon: { number }, center: number } } = {
	{ icon = { 1126, 485, 1163, 524 }, center = 1215 },
	{ icon = { 1297, 486, 1332, 521 }, center = 1386 },
	{ icon = { 1467, 483, 1506, 522 }, center = 1558 },
}

-- A small gold tag over a section ("Stats", "Special Effect").
local function goldTag(parent: Frame, x0: number, y0: number, x1: number, y1: number, text: string)
	local tag = box(parent, RIGHT, x0, y0, x1, y1, {
		Name = text,
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0,
		ZIndex = 2,
	})
	UI.new("UIGradient", {
		Color = ColorSequence.new(Color3.fromHex("#FFD650"), Color3.fromHex("#F2A21C")),
		Rotation = 90,
		Parent = tag,
	})
	Forge.corner(tag, 10)
	Forge.goldRim(tag, Forge.RIM_BRIGHT, 1.5)
	Forge.label({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromScale(0.88, 0.8),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = DARK_INK,
		Text = text,
		ZIndex = 3,
		Parent = tag,
	}, 0)
end

local function buildRight(root: Frame)
	local panel = Forge.goldPanel(
		Forge.box(SCREEN, RIGHT.x0, RIGHT.y0, RIGHT.x1, RIGHT.y1, { Name = "Right", Parent = root }),
		24
	)
	-- the banner over the panel's top edge, with pointed ends
	local bannerRect = Forge.rect(1186, 145, 1557, 197)
	for i, x in { bannerRect.x0 + 3, bannerRect.x1 - 3 } do
		local tip = UI.new(
			"Frame",
			Forge.box(SCREEN, x - 13, 158, x + 13, 184, {
				Name = "Tip",
				Rotation = 45,
				BackgroundColor3 = Color3.fromHex("#2C1C1A"),
				BorderSizePixel = 0,
				ZIndex = 3,
				Parent = root,
			})
		) :: Frame
		Forge.corner(tip, 4)
		Forge.stroke(tip, Color3.fromHex("#E8A848"), 2)
		-- and a gold dot in its point
		local dot = if i == 1 then x - 9 else x + 9
		Forge.corner(
			UI.new(
				"Frame",
				Forge.box(SCREEN, dot - 3.5, 167.5, dot + 3.5, 174.5, {
					Name = "Dot",
					Rotation = 45,
					BackgroundColor3 = Color3.fromHex("#F6C04E"),
					BorderSizePixel = 0,
					ZIndex = 4,
					Parent = root,
				})
			),
			1
		)
	end
	local banner = Forge.inset(
		Forge.box(SCREEN, bannerRect.x0, bannerRect.y0, bannerRect.x1, bannerRect.y1, {
			Name = "Banner",
			ZIndex = 4,
			Parent = root,
		}),
		Color3.fromHex("#2C1C1A"),
		Color3.fromHex("#E8A848"),
		10,
		2
	)
	Forge.refIcon("starGold", bannerRect, 1208, 153, 1250, 190, { ZIndex = 5, Parent = banner })
	refs.detailTitle = word(banner, bannerRect, 1264, 155, 1540, 186, {
		Text = "Equipped Hammer",
		ZIndex = 5,
	}, 2)

	-- the hammer in a burst of light
	refs.glowHolder = box(panel, RIGHT, 1097, 165, 1367, 435, { Name = "Glow" })
	refs.detailPreview = box(panel, RIGHT, 1100, 196, 1350, 432, { Name = "Preview", ZIndex = 2 })
	-- its level, in a small dark tag under it
	local levelTag = Forge.inset(
		Forge.box(RIGHT, 1118, 396, 1196, 426, { Name = "Level", ZIndex = 3, Parent = panel }),
		Color3.fromHex("#1E1413"),
		Color3.fromHex("#C8873E"),
		10,
		1.5
	)
	refs.detailLevel = Forge.label({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.84, 0.72),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = RC.goldText,
		Text = "Lv 1",
		ZIndex = 4,
		Parent = levelTag,
	}, 1.5)

	refs.detailName = Forge.title(
		Forge.box(RIGHT, 1300, 219, 1624, 266, {
			TextXAlignment = Enum.TextXAlignment.Right,
			Text = "",
			ZIndex = 3,
			Parent = panel,
		}),
		2.5,
		3
	)
	-- the rarity pill
	local pill = box(panel, RIGHT, 1381, 276, 1588, 316, {
		Name = "Rarity",
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0,
		ZIndex = 2,
	})
	refs.rarityFill = UI.new("UIGradient", { Rotation = 90, Parent = pill })
	Forge.corner(pill, 20)
	refs.rarityRim = Forge.goldRim(pill, Forge.RIM_BRIGHT, 2)
	Forge.halo(pill, Color3.fromHex("#F7A020"), 6, 0.5, 20)
	refs.detailRarity = Forge.label({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.86, 0.72),
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "",
		ZIndex = 3,
		Parent = pill,
	}, 2)
	-- material, chance and copies owned
	local function info(icon: string, y: number): TextLabel
		Forge.refIcon(icon, RIGHT, 1380, y - 15, 1412, y + 15, { Parent = panel })
		return word(
			panel,
			RIGHT,
			1424,
			y - 12,
			1645,
			y + 12,
			{ FontFace = Forge.Fonts.softHeavy, Text = "" },
			1
		)
	end
	refs.detailMaterial = info("material", 344)
	refs.detailChance = info("chance", 376)
	refs.detailOwned = info("owned", 407)

	-- the stats
	goldTag(panel, 1115, 438, 1220, 467, "Stats")
	box(panel, RIGHT, 1232, 450, 1622, 452, {
		BackgroundColor3 = Color3.fromHex("#8C6A50"),
		BackgroundTransparency = 0.2,
	})
	for i, column in STAT_COLUMNS do
		local b = column.icon
		local icon = Forge.refIcon(STAT_ICONS[i], RIGHT, b[1], b[2], b[3], b[4], { Parent = panel })
		local c = column.center
		local twoRow = i >= 3
		local name = word(
			panel,
			RIGHT,
			c - 52,
			if twoRow then 471 else 482,
			c + 52,
			if twoRow then 507 else 500,
			{
				TextXAlignment = Enum.TextXAlignment.Center,
				TextWrapped = twoRow,
				FontFace = Forge.Fonts.softHeavy,
				Text = STAT_NAMES[i],
			},
			1
		)
		local value = word(panel, RIGHT, c - 56, 507, c + 56, 534, {
			TextXAlignment = Enum.TextXAlignment.Center,
			Text = "",
		}, 2)
		table.insert(statColumns, { icon = icon, name = name, value = value })
	end
	for _, x in { 1281, 1451 } do
		box(panel, RIGHT, x - 1, 470, x + 1, 535, {
			BackgroundColor3 = Color3.fromHex("#7A5A48"),
			BackgroundTransparency = 0,
		})
	end
	divider(panel, RIGHT, 1112, 1626, 551)

	-- the special effect
	local effectRect = Forge.rect(1122, 577, 1622, 699)
	local effect = Forge.inset(
		Forge.box(RIGHT, effectRect.x0, effectRect.y0, effectRect.x1, effectRect.y1, {
			Name = "Effect",
			Parent = panel,
		}),
		Color3.fromHex("#2A1B19"),
		Color3.fromHex("#6E4C3C"),
		14,
		1.5
	)
	goldTag(panel, 1115, 568, 1307, 598, "Special Effect")
	local squareRect = Forge.rect(1141, 610, 1220, 684)
	local square = Forge.inset(
		Forge.box(effectRect, squareRect.x0, squareRect.y0, squareRect.x1, squareRect.y1, {
			Name = "Icon",
			Parent = effect,
		}),
		Color3.fromHex("#1A1111"),
		Color3.fromHex("#3A2826"),
		10,
		1
	)
	refs.effectIcon =
		Forge.refIcon("effectSparkle", squareRect, 1155, 620, 1206, 674, { Parent = square })
	refs.effectName = word(effect, effectRect, 1240, 605, 1610, 637, {
		TextColor3 = RC.goldText,
		Text = "",
	}, 1.5)
	refs.effectText = word(effect, effectRect, 1241, 636, 1612, 686, {
		FontFace = Forge.Fonts.soft,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		LineHeight = 1.3,
		Text = "",
	}, 1)

	-- Equip / Sell
	local equip = Forge.pill(
		Forge.box(
			RIGHT,
			1118,
			730,
			1366,
			797,
			{ Name = "Equip", Text = "Equipped", Parent = panel }
		),
		"gold",
		function()
			local profile = State.profile
			if profile and selected and selected ~= profile.equipped then
				Actions.equip(selected)
			end
		end,
		16
	)
	local equipLabel = equip:FindFirstChild("Label") :: TextLabel
	equipLabel.Size = UDim2.fromScale(0.8, 31 / 67)
	refs.equip = equip
	local sellRect = Forge.rect(1385, 730, 1626, 797)
	local sell, setSell = Forge.pill(
		Forge.box(RIGHT, sellRect.x0, sellRect.y0, sellRect.x1, sellRect.y1, {
			Name = "Sell",
			Text = "Sell",
			Parent = panel,
		}),
		"grey",
		function()
			local profile = State.profile
			local id = selected
			if not profile or not id then
				return
			end
			if sellArmed ~= id then
				sellArmed = id
				rebuild()
				return
			end
			sellArmed = nil
			Actions.scrap(id)
		end,
		16
	)
	local sellLabel = sell:FindFirstChild("Label") :: TextLabel
	sellLabel.AnchorPoint = Vector2.new(0, 0.5)
	sellLabel.Position = UDim2.fromScale((1471 - 1385) / 241, 0.5)
	sellLabel.Size = UDim2.fromScale((1615 - 1471) / 241, 31 / 67)
	sellLabel.TextXAlignment = Enum.TextXAlignment.Left
	Forge.refIcon(Forge.COIN, sellRect, 1425, 746, 1461, 782, {
		ZIndex = sell.ZIndex + 1,
		Parent = sell,
	})
	refs.sell = sell
	refs.setSell = setSell
end

---------------------------------------------------------------------------
-- Materials
---------------------------------------------------------------------------
local MAT_PANEL = Forge.rect(52, 196, 1620, 808)
local MAT_LIST = Forge.rect(60, 212, 1612, 794) -- the scrolling area
local MAT_X = { 92, 393, 694, 994, 1294 }
local MAT_W = 287
local MAT_H = 267
local MAT_STEP = 284 -- one row of cards and the gap under it
local MAT_TOP = 226 - MAT_LIST.y0

local function buildMaterials(root: Frame)
	local holder = UI.new("Frame", {
		Name = "Materials",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = root,
	}) :: Frame
	subPages.materials = holder
	local panel = Forge.goldPanel(
		Forge.box(SCREEN, MAT_PANEL.x0, MAT_PANEL.y0, MAT_PANEL.x1, MAT_PANEL.y1, {
			Name = "Panel",
			Parent = holder,
		}),
		30
	)
	local shown = Materials.playable() -- no boss materials while bosses are off
	local rows = math.ceil(#shown / 5)
	local viewH = MAT_LIST.y1 - MAT_LIST.y0
	local canvasH = math.max(viewH, MAT_TOP + rows * MAT_STEP)
	local list = UI.new(
		"ScrollingFrame",
		Forge.box(MAT_PANEL, MAT_LIST.x0, MAT_LIST.y0, MAT_LIST.x1, MAT_LIST.y1, {
			Name = "List",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			CanvasSize = UDim2.fromScale(0, canvasH / viewH),
			ScrollBarThickness = 5,
			ScrollBarImageColor3 = Color3.fromHex("#E8A848"),
			ScrollBarImageTransparency = 0.2,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			Parent = panel,
		})
	) :: ScrollingFrame
	-- cards placed on the canvas in reference pixels
	local canvas = Forge.rect(MAT_LIST.x0, MAT_LIST.y0, MAT_LIST.x1, MAT_LIST.y0 + canvasH)
	for i, material in shown do
		local x0 = MAT_X[(i - 1) % 5 + 1]
		local y0 = MAT_LIST.y0 + MAT_TOP + ((i - 1) // 5) * MAT_STEP
		local r = Forge.rect(x0, y0, x0 + MAT_W, y0 + MAT_H)
		local rarity = Config.HAMMER_BY_ID[material.hammer].rarity
		local card = box(list, canvas, r.x0, r.y0, r.x1, r.y1, {
			Name = material.id,
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 0,
		})
		UI.new("UIGradient", {
			Color = Forge.cardFill(rarity, Color3.fromHex(material.color)),
			Rotation = 90,
			Parent = card,
		})
		Forge.corner(card, 18)
		-- a warm rim with a soft glow inside it, in the rarity's tone
		local warm = Forge.rarityText(rarity):Lerp(Color3.fromHex("#EC9038"), 0.85)
		Forge.stroke(card, warm, 2, 0.1)
		for _, band in { { 2, 2, 0.45 }, { 5, 3, 0.7 }, { 9, 4, 0.88 } } do
			Forge.stroke(Forge.inside(card, band[1], 18 - band[1]), warm, band[2], band[3])
		end
		local slab = Forge.showSlab(
			material,
			(MAT_W - 44) / 134,
			Forge.box(r, x0 + 22, y0 + 18, x0 + MAT_W - 22, y0 + 152, {
				ZIndex = card.ZIndex,
				Parent = card,
			})
		)
		local unknown = word(card, r, x0 + 60, y0 + 30, x0 + MAT_W - 60, y0 + 140, {
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = Color3.fromHex("#D8CCC6"),
			Text = "?",
		}, 3)
		local name = Forge.title(
			Forge.box(r, x0 + 10, y0 + 152, x0 + MAT_W - 10, y0 + 190, {
				TextXAlignment = Enum.TextXAlignment.Center,
				Text = material.name,
				Parent = card,
			}),
			2.5,
			2
		)
		local pill = Forge.inset(
			Forge.box(r, x0 + 61, y0 + 201, x0 + 238, y0 + 246, { Name = "Chance", Parent = card }),
			Color3.fromHex("#2A1A16"),
			Color3.fromHex("#F2B544"),
			22,
			2.5
		)
		Forge.label({
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.86, 0.64),
			TextXAlignment = Enum.TextXAlignment.Center,
			Text = Format.chance(material.chance),
			Parent = pill,
		}, 2)
		-- how many are in the stash, top right
		local stash = Forge.inset(
			Forge.box(r, x0 + MAT_W - 92, y0 + 12, x0 + MAT_W - 12, y0 + 50, {
				Name = "Stash",
				Visible = false,
				ZIndex = card.ZIndex + 2,
				Parent = card,
			}),
			Color3.fromHex("#2A1A16"),
			Color3.fromHex("#86CC5E"),
			14,
			2
		)
		local stashCount = Forge.label({
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.82, 0.66),
			TextXAlignment = Enum.TextXAlignment.Center,
			Text = "x0",
			ZIndex = stash.ZIndex + 1,
			Parent = stash,
		}, 2)
		materialCards[material.id] = {
			swatch = slab,
			unknown = unknown,
			name = name,
			stash = stash,
			stashCount = stashCount,
		}
	end
end

---------------------------------------------------------------------------
-- Run History
---------------------------------------------------------------------------
local HIS_PANEL = Forge.rect(58, 218, 1615, 808)
local HIS_LIST = Forge.rect(80, 316, 1594, 796)
local HIS_ROW = 70
local HIS_STEP = 80
local HIS_COLUMNS: { { label: string, center: number } } = {
	{ label = "When", center = 200 },
	{ label = "Nail Reached", center = 528 },
	{ label = "Depth", center = 771 },
	{ label = "Coins", center = 1025 },
	{ label = "Featured Find", center = 1348 },
}

local function ago(time: number): string
	local seconds = math.max(0, os.time() - time)
	if seconds < 60 then
		return "just now"
	elseif seconds < 3600 then
		return `{math.floor(seconds / 60)}m ago`
	elseif seconds < 86400 then
		return `{math.floor(seconds / 3600)}h ago`
	end
	return `{math.floor(seconds / 86400)}d ago`
end

local function buildHistory(root: Frame)
	local holder = UI.new("Frame", {
		Name = "History",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = root,
	}) :: Frame
	subPages.history = holder
	local panel = Forge.goldPanel(
		Forge.box(SCREEN, HIS_PANEL.x0, HIS_PANEL.y0, HIS_PANEL.x1, HIS_PANEL.y1, {
			Name = "Panel",
			Parent = holder,
		}),
		30
	)
	local headerRect = Forge.rect(88, 242, 1585, 306)
	local header = Forge.inset(
		Forge.box(HIS_PANEL, headerRect.x0, headerRect.y0, headerRect.x1, headerRect.y1, {
			Name = "Header",
			Parent = panel,
		}),
		Color3.new(1, 1, 1),
		Color3.fromHex("#6E5048"),
		12,
		1.5
	)
	UI.new("UIGradient", {
		Color = ColorSequence.new(Color3.fromHex("#4A3430"), Color3.fromHex("#382624")),
		Rotation = 90,
		Parent = header,
	})
	for _, column in HIS_COLUMNS do
		local c = column.center
		word(header, headerRect, c - 140, 254, c + 140, 292, {
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = RC.goldText,
			Text = column.label,
		}, 2)
	end
	refs.historyList = UI.new(
		"ScrollingFrame",
		Forge.box(HIS_PANEL, HIS_LIST.x0, HIS_LIST.y0, HIS_LIST.x1, HIS_LIST.y1, {
			Name = "List",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			CanvasSize = UDim2.fromScale(0, 1),
			ScrollBarThickness = 5,
			ScrollBarImageColor3 = Color3.fromHex("#E8A848"),
			ScrollBarImageTransparency = 0.2,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			Parent = panel,
		})
	)
	refs.historyEmpty = word(panel, HIS_PANEL, 300, 500, 1370, 545, {
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = RC.muted,
		Text = "No runs yet. Your runs show up here.",
		Visible = false,
	}, 1)
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
function Inventory.build(parent: Frame)
	page = parent
	buildTop(parent)
	local hammers = UI.new("Frame", {
		Name = "Hammers",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Parent = parent,
	}) :: Frame
	subPages.hammers = hammers
	buildLeft(hammers)
	buildCentre(hammers)
	buildRight(hammers)
	buildMaterials(parent)
	buildHistory(parent)
	Collection.build(parent)
	styleSubTabs()
end

---------------------------------------------------------------------------
-- Refreshing
---------------------------------------------------------------------------
-- The owned hammers the left-hand filters, the search and the sort let
-- through, in order.
local function visibleHammers(profile: Profile): { HammerData }
	local recent: { [string]: boolean }? = nil
	if category == "recent" then
		local newest = table.clone(profile.hammers)
		table.sort(newest, SORTS[NEWEST].cmp)
		local set = {}
		for i = 1, math.min(RECENT, #newest) do
			set[newest[i].id] = true
		end
		recent = set
	end
	local anyRarity = next(rarityFilter) ~= nil
	local query = string.lower(search)
	local list: { HammerData } = {}
	for _, hammer in profile.hammers do
		local template = Hammers.template(hammer)
		if category == "equipped" and hammer.id ~= profile.equipped then
			continue
		elseif category == "favorites" and not profile.favorites[hammer.id] then
			continue
		elseif recent and not recent[hammer.id] then
			continue
		elseif anyRarity and not rarityFilter[template.rarity] then
			continue
		end
		if query ~= "" then
			local material = if template.material
				then Config.MATERIAL_BY_ID[template.material]
				else nil
			local hay =
				string.lower(template.name .. " " .. (if material then material.name else ""))
			if not string.find(hay, query, 1, true) then
				continue
			end
		end
		table.insert(list, hammer)
	end
	table.sort(list, SORTS[sortIndex].cmp)
	return list
end

local function fillGrid(list: { HammerData }, profile: Profile)
	local pages = math.max(1, math.ceil(#list / PER_PAGE))
	pageIndex = math.clamp(pageIndex, 1, pages)
	refs.pageLabel.Text = `{pageIndex} / {pages}`
	refs.empty.Visible = #list == 0
	local showing: { [string]: boolean } = {}
	for i, slot in slots do
		local hammer = list[(pageIndex - 1) * PER_PAGE + i]
		for _, child in slot.preview:GetChildren() do
			child.Parent = nil
		end
		if not hammer then
			slot.frame.Visible = false
			slot.id = nil
			continue
		end
		slot.frame.Visible = true
		slot.id = hammer.id
		showing[hammer.id] = true
		local template = Hammers.template(hammer)
		local picked = selected == hammer.id
		slot.fill.Color = Forge.cardFill(template.rarity, Color3.fromHex(template.headColor))
		-- the picked card: a bright gold rim in a glow; the rest a faint
		-- edge of their own colour
		slot.rim.Color = if picked
			then Color3.fromHex("#FFD650")
			else Forge.rarityColor(template.rarity)
		Forge.restroke(slot.rim, if picked then 3 else 1.5)
		slot.rim.Transparency = if picked then 0 else 0.55
		local glow = slot.frame:FindFirstChild("Picked")
		if glow and glow:IsA("Frame") then
			glow.Visible = picked
		end
		previews[hammer.id] = Forge.reshow(previews[hammer.id], hammer, 1.6, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 1),
			Parent = slot.preview,
		})
		slot.name.Text = twoLines(template.name)
		slot.chance.Text = Format.chance(template.chance)
		local starred = profile.favorites[hammer.id] == true
		Forge.setIcon(slot.starIcon, if starred then "starCard" else "starOutline")
		slot.check.Visible = hammer.id == profile.equipped
	end
	-- previews of hammers that are gone for good
	local owned: { [string]: boolean } = {}
	for _, hammer in profile.hammers do
		owned[hammer.id] = true
	end
	for id, shown in previews do
		if not showing[id] and not owned[id] then
			shown.viewport:Destroy()
			previews[id] = nil
		end
	end
end

local ACTIVE_ROW = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromHex("#FDD03C")),
	ColorSequenceKeypoint.new(0.45, Color3.fromHex("#F9B527")),
	ColorSequenceKeypoint.new(1, Color3.fromHex("#E38A0C")),
})

local function refreshLeft(profile: Profile)
	local favorites = 0
	for _, hammer in profile.hammers do
		if profile.favorites[hammer.id] then
			favorites += 1
		end
	end
	local counts: { [Category]: number } = {
		all = #profile.hammers,
		equipped = 1,
		favorites = favorites,
		recent = math.min(RECENT, #profile.hammers),
	}
	for id, row in categoryRows do
		local active = id == category
		row.frame.BackgroundTransparency = if active then 0 else 1
		local fill = row.frame:FindFirstChild("Fill")
		if fill and fill:IsA("UIGradient") then
			fill.Color = ACTIVE_ROW
		end
		local rim = row.frame:FindFirstChild("Rim")
		if rim and rim:IsA("UIStroke") then
			rim.Enabled = active
		end
		for _, label in { row.name, row.count } do
			local stroke = label:FindFirstChildOfClass("UIStroke")
			if stroke then
				stroke.Color = if active then DARK_INK else RC.outline
			end
		end
		row.count.Text = Format.grouped(counts[id])
	end
	local byRarity: { [string]: number } = {}
	for _, hammer in profile.hammers do
		local rarity = Hammers.template(hammer).rarity
		byRarity[rarity] = (byRarity[rarity] or 0) + 1
	end
	for id, row in rarityRows do
		row.count.Text = tostring(byRarity[id] or 0)
		row.tick.Visible = rarityFilter[id] == true
	end
	-- selling the ticked rarities
	local total, count = 0, 0
	for id in rarityFilter do
		local plan = Selling.planRarity(profile, id)
		total += plan.total
		count += #plan.ids
	end
	refs.bulkSell.Visible = next(rarityFilter) ~= nil
	refs.setBulkSell(count > 0)
	refs.bulkSell.Text = if count == 0
		then "Nothing to sell"
		elseif bulkArmed then `Sure? +{Format.number(total)}`
		else `Sell {count}: {Format.number(total)}`
end

-- the rarity pill's fill for the reference's Legendary; the rest take
-- their rarity's colour
local LEGENDARY_PILL = ColorSequence.new(Color3.fromHex("#FFD650"), Color3.fromHex("#F2A21C"))

local function refreshDetails(profile: Profile)
	local hammer: HammerData? = nil
	for _, owned in profile.hammers do
		if owned.id == selected then
			hammer = owned
		end
	end
	if not hammer then
		hammer = Hammers.equipped(profile)
		selected = hammer.id
	end
	assert(hammer, "the equipped hammer")
	local template = Hammers.template(hammer)
	local color = Forge.rarityColor(template.rarity)
	local white, black = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
	local equipped = hammer.id == profile.equipped
	refs.detailTitle.Text = if equipped then "Equipped Hammer" else "Selected Hammer"
	refs.detailName.Text = template.name
	refs.detailLevel.Text = Forge.levelText(hammer)
	refs.detailRarity.Text = template.rarity
	local legendary = template.rarity == "Legendary"
	refs.rarityFill.Color = if legendary
		then LEGENDARY_PILL
		else ColorSequence.new(color:Lerp(white, 0.2), color:Lerp(black, 0.15))
	local rimGradient = refs.rarityRim:FindFirstChildOfClass("UIGradient")
	if rimGradient then
		rimGradient.Color = if legendary
			then Forge.RIM_BRIGHT
			else ColorSequence.new(color:Lerp(white, 0.6), color:Lerp(white, 0.3))
	end
	local material = if template.material then Config.MATERIAL_BY_ID[template.material] else nil
	refs.detailMaterial.Text = `Material: {if material then material.name else "None"}`
	refs.detailChance.Text = `Chance: {Format.chance(template.chance)}`
	local copies = 0
	for _, owned in profile.hammers do
		if owned.template == template.id then
			copies += 1
		end
	end
	refs.detailOwned.Text = `Owned: {copies}`

	detailShown = Forge.reshow(detailShown, hammer, 1.04, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
		Parent = refs.detailPreview,
	})
	if refs.glowColor ~= template.rarity then
		refs.glowColor = template.rarity
		for _, child in refs.glowHolder:GetChildren() do
			child:Destroy()
		end
		-- the reference's strong warm gold burst (two glows deep), tinted a
		-- little by the rarity
		local burst = Color3.fromHex("#FFB52A"):Lerp(color, 0.15)
		Forge.glow(refs.glowHolder, burst, 1)
		Forge.glow(refs.glowHolder, burst, 1)
	end

	local attributes = Forge.attributes(template.stats, (Hammers.level(hammer)))
	for i, column in statColumns do
		column.value.Text = attributes[i].value
	end

	local title = Effects.title(template.effects, template.effectName)
	refs.effectName.Text = title or "No Special Effect"
	local lines = {}
	for _, effect in template.effects do
		table.insert(lines, Effects.describe(effect))
	end
	refs.effectText.Text = if #lines > 0
		then table.concat(lines, " ")
		else "A plain hammer. Rarer hammers have special effects."
	refs.effectIcon.Visible = title ~= nil

	-- Equip / Sell: the equipped one's button just says so
	refs.equip.Text = if equipped then "Equipped" else "Equip"
	local locked = profile.favorites[hammer.id] == true
	local value = Hammers.scrapValue(hammer)
	refs.setSell(not equipped and not locked)
	refs.sell.Text = if locked
		then "Starred"
		elseif sellArmed == hammer.id then `Sure? {Format.number(value)}`
		else `Sell {Format.number(value)}`
end

local function refreshMaterials(profile: Profile)
	for _, material in Materials.playable() do
		local card = materialCards[material.id]
		local known = (profile.broken[material.id] or 0) > 0
		card.unknown.Visible = not known
		card.swatch.Visible = known
		card.name.Text = if known then material.name else "???"
		local count = (profile.materials or {})[material.id] or 0
		card.stash.Visible = count > 0
		card.stashCount.Text = `x{Format.number(count)}`
	end
end

local function refreshHistory(profile: Profile)
	local list = refs.historyList :: ScrollingFrame
	for _, child in list:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	local runs = #profile.history
	refs.historyEmpty.Visible = runs == 0
	local viewH = HIS_LIST.y1 - HIS_LIST.y0
	local canvasH = math.max(viewH, 12 + runs * HIS_STEP)
	list.CanvasSize = UDim2.fromScale(0, canvasH / viewH)
	local canvas = Forge.rect(HIS_LIST.x0, HIS_LIST.y0, HIS_LIST.x1, HIS_LIST.y0 + canvasH)
	for i, record in profile.history do
		local y0 = HIS_LIST.y0 + 6 + (i - 1) * HIS_STEP
		local y = y0 + HIS_ROW / 2
		local r = Forge.rect(88, y0, 1585, y0 + HIS_ROW)
		local row = Forge.inset(
			Forge.box(canvas, r.x0, r.y0, r.x1, r.y1, { Name = `Run{i}`, Parent = list }),
			Color3.fromHex("#2A1B19"),
			Color3.fromHex("#6A4A3E"),
			14,
			1.5
		)
		Forge.refIcon("clockRow", r, 122, y - 20, 162, y + 20, { Parent = row })
		local function cell(x0: number, x1: number, text: string, center: boolean?, color: Color3?)
			word(row, r, x0, y - 17, x1, y + 17, {
				TextXAlignment = if center
					then Enum.TextXAlignment.Center
					else Enum.TextXAlignment.Left,
				TextColor3 = color or CREAM,
				Text = text,
			}, 1.5)
		end
		cell(188, 380, ago(record.time))
		cell(410, 585, `Nail {record.level}`, true)
		cell(706, 900, Format.depth(record.depth))
		Forge.refIcon(Forge.COIN, r, 936, y - 19, 974, y + 19, { Parent = row })
		cell(993, 1160, Format.number(record.coins))
		local rarest = if record.rarest then Config.MATERIAL_BY_ID[record.rarest] else nil
		local template = if rarest then Config.HAMMER_BY_ID[rarest.hammer] else nil
		if template then
			-- the run's rarest material's hammer, in its rarity's colour
			local tint = Forge.rarityText(template.rarity)
			Forge.refIcon(
				"hammerFind",
				r,
				1180,
				y - 21,
				1222,
				y + 21,
				{ Color = tint, Parent = row }
			)
			cell(1250, 1580, template.name, false, tint)
		else
			box(row, r, 1186, y - 1.5, 1215, y + 1.5, {
				BackgroundColor3 = CREAM,
				BackgroundTransparency = 0,
			})
		end
	end
end

function rebuild()
	local profile = State.profile
	if not profile or not page then
		return
	end
	for id, holder in subPages do
		holder.Visible = id == sub
	end
	Collection.show(sub == "collection")
	if sub == "hammers" then
		refreshLeft(profile)
		fillGrid(visibleHammers(profile), profile)
		refreshDetails(profile)
	elseif sub == "materials" then
		refreshMaterials(profile)
	elseif sub == "collection" then
		Collection.refresh(profile)
	else
		refreshHistory(profile)
	end
end

-- Pages of cards are cheap to re-point, but there is no point while the tab
-- is hidden (say, in a run, when every finished nail pushes the profile):
-- it catches up when it opens.
function Inventory.refresh()
	if page and page.Visible then
		rebuild()
	end
end

-- Coins changed: nothing here shows them.
function Inventory.refreshCoins() end

function Inventory.opened()
	closeList()
	sellArmed = nil
	bulkArmed = false
	rebuild() -- the page isn't visible yet, so rebuild directly
end

-- The sub-page showing ("hammers", "materials", "history", "collection").
function Inventory.sub(): string
	return sub
end

-- Calls `fn` whenever the sub-page changes (the menu restyles its bars).
function Inventory.onSubChanged(fn: () -> ())
	table.insert(subListeners, fn)
end

function Inventory.frame(t: number)
	local visible = page ~= nil and page.Visible
	Forge.turn(detailShown, visible and sub == "hammers", t, 0.6, 0.6)
	if visible and sub == "collection" then
		Collection.frame(t)
	end
end

return Inventory
