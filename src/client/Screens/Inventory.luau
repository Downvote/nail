--!strict
-- The Hammers tab, after the Hammer Inventory mockup. Four tabs along the
-- top: Hammers, Materials, Run History and Collection.
--
--   Hammers     Categories on the left (All, Equipped, Favorites, Recent),
--               rarity checkboxes and a material-type dropdown to filter by;
--               a searchable, sortable grid of hammer cards (rarity frame,
--               star, name, "1 in X") in pages; and the selected hammer on
--               the right: its preview, rarity, material and chance, stats,
--               special effect, and Equip / Sell. Ticking rarities also
--               offers to sell every plain hammer of them. Auto-sell for
--               duplicates sits under the filters.
--   Materials   Every material, commonest first: its slab in 3D, "1 in X", and
--               how many times you've broken it ("???" until the first).
--   Run History Your last runs: how far, how deep, coins and the rarest find.
--   Collection  Every hammer there is, found or not, with how many of each
--               rarity you have found; picking one shows it on the right.
--
-- The grid shows a page of cards at a time and reuses them, so paging and
-- filtering only re-point previews; while the tab is hidden a changed profile
-- just marks it out of date.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local Effects = require(Shared.Logic.Effects)
local Format = require(Shared.Logic.Format)
local Selling = require(Shared.Logic.Selling)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Actions = require(Client.Actions)
local Sounds = require(Client.Sounds)
local Collection = require(script.Parent.Collection)

local C = Forge.C

type HammerData = Types.HammerData
type HammerTemplate = Types.HammerTemplate
type Profile = Types.Profile

type SubTab = "hammers" | "materials" | "history" | "collection"
type Category = "all" | "equipped" | "favorites" | "recent"
type Slot = {
	frame: Frame,
	preview: Frame,
	name: TextLabel,
	chance: TextLabel,
	check: Frame,
	id: string?, -- hammer id (or kind stand-in id) it shows
}
type Sort = { label: string, cmp: (HammerData, HammerData) -> boolean }

local Inventory = {}

local RECENT = 15 -- hammers the Recent category holds
local CARD_ASPECT = 1.0 -- preview width / height inside a card
local CREAM = Color3.fromHex("#FFF4EE")
local GOLD_TEXT = C.goldText
local SUBTABS: { { id: SubTab, label: string } } = {
	{ id = "hammers", label = "Hammers" },
	{ id = "materials", label = "Materials" },
	{ id = "history", label = "Run History" },
	{ id = "collection", label = "Collection" },
}
local HEADINGS: { [SubTab]: { string } } = {
	hammers = { "Hammer Inventory", "Browse and manage your hammers." },
	materials = { "Materials", "Everything you can break, and how rare it is." },
	history = { "Run History", `Your last {Config.HISTORY_LENGTH} runs.` },
	collection = { "Collection", "Every hammer you've found." },
}
local FAMILIES: { { id: string?, label: string } } = {
	{ id = nil, label = "All Materials" },
	{ id = "wood", label = "Wood" },
	{ id = "stone", label = "Stone" },
	{ id = "metal", label = "Metal" },
	{ id = "gem", label = "Gems" },
	{ id = "elemental", label = "Elemental" },
	{ id = "organic", label = "Organic" },
	{ id = "cosmic", label = "Cosmic" },
}

local function idNumber(hammer: HammerData): number
	return tonumber(string.match(hammer.id, "%d+")) or 0
end

local function power(hammer: HammerData): number
	return Hammers.stats(hammer).power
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
			local pa, pb = power(a), power(b)
			if pa ~= pb then
				return pa > pb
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

-- what's showing
local sub: SubTab = "hammers"
local category: Category = "all"
local rarityFilter: { [string]: boolean } = {}
local family: string? = nil
local search = ""
local sortIndex = 1
local big = false -- the grid toggle: 4 x 3 bigger cards instead of 5 x 4
local pageIndex = 1
local selected: string? = nil -- hammer id (Hammers) or template id (Collection)
local sellArmed: string? = nil
local bulkArmed = false

local refs: { [string]: any } = {}
local page: Frame? = nil
local slots: { Slot } = {}
local previews: { [string]: Forge.Shown } = {}
local detailShown: Forge.Shown? = nil
local categoryRows: { [Category]: { frame: TextButton, count: TextLabel } } = {}
local rarityRows: { [string]: { box: Frame, tick: Frame, count: TextLabel } } = {}
local subButtons: { [SubTab]: TextButton } = {}
local materialCards: { [string]: { [string]: any } } = {}
local openList: Frame? = nil

local rebuild: () -> ()

---------------------------------------------------------------------------
-- Small parts
---------------------------------------------------------------------------
local function label(props: { [string]: any }): TextLabel
	local defaults: { [string]: any } =
		{ FontFace = Forge.Fonts.body, TextStrokeTransparency = 0.7 }
	for key, value in props do
		defaults[key] = value
	end
	return Forge.text(defaults)
end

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

local function divider(parent: GuiObject, y: number)
	UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, y),
		Size = UDim2.new(0.86, 0, 0, 2),
		BackgroundColor3 = C.line,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		Parent = parent,
	})
end

-- A little rotated gem in a rarity's colour.
local function closeList()
	if openList then
		openList:Destroy()
		openList = nil
	end
end

-- A dropdown: a dark button showing the choice; clicking it lists the
-- options under it, over everything else on the page.
local function dropdown(
	parent: GuiObject,
	props: { [string]: any },
	options: () -> { string },
	onPick: (index: number) -> ()
): TextButton
	local button: TextButton
	button = Forge.button(props, "dark", function()
		if openList then
			closeList()
			return
		end
		local root = page
		if not root then
			return
		end
		local list = options()
		local origin = root.AbsolutePosition
		local at = button.AbsolutePosition
		local size = button.AbsoluteSize
		local rowH = math.max(26, math.floor(size.Y * 0.9))
		local height = rowH * #list + 8
		local y = at.Y - origin.Y + size.Y + 4
		if y + height > root.AbsoluteSize.Y then
			y = at.Y - origin.Y - height - 4 -- no room below: open upward
		end
		local catcher = UI.new("TextButton", {
			Name = "Dropdown",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Text = "",
			ZIndex = 40,
			Parent = root,
		}) :: TextButton
		catcher.Activated:Connect(closeList)
		local box = Forge.panel({
			Position = UDim2.fromOffset(at.X - origin.X, y),
			Size = UDim2.fromOffset(size.X, height),
			ZIndex = 41,
			Parent = catcher,
		})
		for i, text in list do
			local row = UI.new("TextButton", {
				Position = UDim2.fromOffset(4, 4 + (i - 1) * rowH),
				Size = UDim2.new(1, -8, 0, rowH),
				AutoButtonColor = false,
				BackgroundColor3 = C.cardTop,
				BackgroundTransparency = 1,
				Text = "",
				ZIndex = 42,
				Parent = box,
			}, { UI.cornerPx(7) }) :: TextButton
			label({
				Position = UDim2.fromScale(0.06, 0.18),
				Size = UDim2.fromScale(0.9, 0.64),
				Text = text,
				ZIndex = 43,
				Parent = row,
			})
			row.MouseEnter:Connect(function()
				row.BackgroundTransparency = 0.2
			end)
			row.MouseLeave:Connect(function()
				row.BackgroundTransparency = 1
			end)
			row.Activated:Connect(function()
				Sounds.play("click", 1.4)
				closeList()
				onPick(i)
			end)
		end
		openList = catcher
	end)
	local text = button:FindFirstChild("Label")
	if text and text:IsA("TextLabel") then
		text.TextXAlignment = Enum.TextXAlignment.Left
	end
	button.Parent = parent
	return button
end

---------------------------------------------------------------------------
-- Top: the four tabs and the heading
---------------------------------------------------------------------------
local function styleSubTabs()
	for id, button in subButtons do
		local active = id == sub
		local fill = button:FindFirstChildOfClass("UIGradient")
		if fill then
			fill.Color = if active
				then ColorSequence.new(C.goldLight, C.goldDark)
				else ColorSequence.new(Color3.fromHex("#30242A"), Color3.fromHex("#1E161A"))
		end
		local edge = button:FindFirstChildOfClass("UIStroke")
		if edge then
			edge.Color = if active then C.goldEdge else Color3.fromHex("#7E6454")
			edge.Thickness = if active then 2 else 1.5
		end
	end
	local heading = HEADINGS[sub]
	refs.title.Text = heading[1]
	refs.subtitle.Text = heading[2]
end

local function setSub(id: SubTab)
	if sub == id then
		return
	end
	sub = id
	pageIndex = 1
	closeList()
	selected = nil -- a hammer id and a kind id don't mix
	styleSubTabs()
	rebuild()
end

local function buildTop(root: Frame)
	local row = UI.new("Frame", {
		Name = "SubTabs",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.42, -0.012),
		Size = UDim2.fromScale(0.62, 0.075),
		BackgroundTransparency = 1,
		Parent = root,
	})
	UI.new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		Padding = UDim.new(0.012, 0),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = row,
	})
	for i, tab in SUBTABS do
		local button = Forge.button(
			{
				Size = UDim2.fromScale(0.235, 1),
				Text = "",
				LayoutOrder = i,
				Parent = row,
			},
			"tab",
			function()
				setSub(tab.id)
			end
		)
		label({
			Position = UDim2.fromScale(0.05, 0.2),
			Size = UDim2.fromScale(0.9, 0.6),
			TextXAlignment = Enum.TextXAlignment.Center,
			Text = tab.label,
			ZIndex = button.ZIndex + 1,
			Parent = button,
		})
		subButtons[tab.id] = button
	end

	-- the heading: the title and a line under it
	refs.title = Forge.text({
		Position = UDim2.fromScale(0, 0.0),
		Size = UDim2.fromScale(0.4, 0.062),
		FontFace = Forge.Fonts.display,
		TextColor3 = CREAM,
		TextStrokeTransparency = 0.3,
		Text = "",
		Parent = root,
	})
	refs.subtitle = Forge.text({
		Position = UDim2.fromScale(0.002, 0.064),
		Size = UDim2.fromScale(0.4, 0.034),
		FontFace = Forge.Fonts.light,
		TextColor3 = C.muted,
		TextStrokeTransparency = 0.7,
		Text = "",
		Parent = root,
	})
end

---------------------------------------------------------------------------
-- Left: categories, rarities, material type, auto-sell
---------------------------------------------------------------------------
local function setCategory(id: Category)
	category = id
	pageIndex = 1
	rebuild()
end

local function toggleRarity(id: string)
	rarityFilter[id] = if rarityFilter[id] then nil else true
	bulkArmed = false
	pageIndex = 1
	rebuild()
end

local function buildCategories(left: Frame)
	local cats = UI.new("Frame", {
		Name = "Categories",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Parent = left,
	})
	refs.categories = cats
	label({
		Position = UDim2.fromScale(0.1, 0.02),
		Size = UDim2.fromScale(0.8, 0.045),
		TextColor3 = CREAM,
		Text = "Categories",
		Parent = cats,
	})
	local list: { { id: Category, label: string } } = {
		{ id = "all", label = "All Hammers" },
		{ id = "equipped", label = "Equipped" },
		{ id = "favorites", label = "Favorites" },
		{ id = "recent", label = "Recent" },
	}
	for i, item in list do
		local row = UI.new("TextButton", {
			Position = UDim2.fromScale(0.05, 0.075 + (i - 1) * 0.056),
			Size = UDim2.fromScale(0.9, 0.05),
			AutoButtonColor = false,
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 1,
			Text = "",
			Parent = cats,
		}, {
			UI.cornerPx(8),
			UI.new(
				"UIGradient",
				{ Color = ColorSequence.new(C.goldLight, C.goldDark), Rotation = 90 }
			),
		}) :: TextButton
		label({
			Position = UDim2.fromScale(0.06, 0.16),
			Size = UDim2.fromScale(0.64, 0.68),
			FontFace = Forge.Fonts.light,
			TextColor3 = CREAM,
			Text = item.label,
			Parent = row,
		})
		local count = label({
			Position = UDim2.fromScale(0.7, 0.16),
			Size = UDim2.fromScale(0.26, 0.68),
			TextXAlignment = Enum.TextXAlignment.Right,
			FontFace = Forge.Fonts.light,
			TextColor3 = CREAM,
			Text = "0",
			Parent = row,
		})
		row.Activated:Connect(function()
			Sounds.play("click", 1.4)
			setCategory(item.id)
		end)
		categoryRows[item.id] = { frame = row, count = count }
	end
	divider(cats, 0.31)

	label({
		Position = UDim2.fromScale(0.1, 0.325),
		Size = UDim2.fromScale(0.8, 0.045),
		TextColor3 = CREAM,
		Text = "Rarity",
		Parent = cats,
	})
	for i, rarity in Config.RARITIES do
		local color = Color3.fromHex(rarity.color)
		local row = UI.new("TextButton", {
			Position = UDim2.fromScale(0.06, 0.375 + (i - 1) * 0.044),
			Size = UDim2.fromScale(0.88, 0.04),
			BackgroundTransparency = 1,
			Text = "",
			Parent = cats,
		}) :: TextButton
		local box = UI.new("Frame", {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0, 0.5),
			Size = UDim2.fromScale(0.66, 0.66),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			BackgroundColor3 = Color3.fromHex("#241A1C"),
			BorderSizePixel = 0,
			Parent = row,
		}, { UI.cornerPx(4), UI.stroke(C.dim, 1.5, 0.1) }) :: Frame
		-- ticked: a gold square inside the box
		local tick = UI.new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.6, 0.6),
			BackgroundColor3 = C.goldLight,
			BorderSizePixel = 0,
			Visible = false,
			Parent = box,
		}, { UI.cornerPx(2) }) :: Frame
		label({
			Position = UDim2.fromScale(0.16, 0.1),
			Size = UDim2.fromScale(0.6, 0.8),
			TextColor3 = color,
			Text = rarity.id,
			Parent = row,
		})
		local count = label({
			Position = UDim2.fromScale(0.72, 0.1),
			Size = UDim2.fromScale(0.28, 0.8),
			TextXAlignment = Enum.TextXAlignment.Right,
			FontFace = Forge.Fonts.light,
			TextColor3 = CREAM,
			Text = "0",
			Parent = row,
		})
		row.Activated:Connect(function()
			Sounds.play("click", 1.5)
			toggleRarity(rarity.id)
		end)
		rarityRows[rarity.id] = { box = box, tick = tick, count = count }
	end
	-- with rarities ticked: sell every plain hammer of them (two presses)
	local sell, setSellEnabled = Forge.button(
		{
			Position = UDim2.fromScale(0.06, 0.73),
			Size = UDim2.fromScale(0.88, 0.05),
			Text = "",
			Visible = false,
			Parent = cats,
		},
		"dark",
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
		end
	)
	refs.bulkSell = sell
	refs.setBulkSell = setSellEnabled
	divider(cats, 0.79)

	label({
		Position = UDim2.fromScale(0.1, 0.8),
		Size = UDim2.fromScale(0.8, 0.045),
		TextColor3 = CREAM,
		Text = "Material Type",
		Parent = cats,
	})
	refs.familyButton = dropdown(cats, {
		Position = UDim2.fromScale(0.06, 0.85),
		Size = UDim2.fromScale(0.88, 0.055),
		Text = "All Materials",
	}, function()
		local names = {}
		for _, item in FAMILIES do
			table.insert(names, item.label)
		end
		return names
	end, function(index)
		family = FAMILIES[index].id
		refs.familyButton.Text = FAMILIES[index].label
		pageIndex = 1
		rebuild()
	end)

	refs.autoSell = Forge.button(
		{
			Position = UDim2.fromScale(0.06, 0.925),
			Size = UDim2.fromScale(0.88, 0.055),
			Text = "Auto-Sell Dupes: On",
			Parent = cats,
		},
		"green",
		function()
			local profile = State.profile
			if profile then
				local on = not profile.autoSell
				Actions.setAutoSell(on)
				refs.autoSell.Text = if on then "Auto-Sell Dupes: On" else "Auto-Sell Dupes: Off"
			end
		end
	)
end

---------------------------------------------------------------------------
-- Centre: search, sort, the grid and its pages
---------------------------------------------------------------------------
local function choose(id: string)
	if selected ~= id then
		Sounds.play("click", 1.5)
		selected = id
		sellArmed = nil
		rebuild()
	end
end

local function makeSlot(grid: Frame, index: number): Slot
	local frame = UI.new("Frame", {
		Name = `Slot{index}`,
		LayoutOrder = index,
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		Parent = grid,
	}, {
		UI.cornerPx(10),
		UI.new("UIGradient", { Name = "Fill", Rotation = 90 }),
	}) :: Frame
	local preview = UI.new("Frame", {
		Name = "Preview",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.04),
		Size = UDim2.fromScale(0.9, 0.62),
		BackgroundTransparency = 1,
		Parent = frame,
	}) :: Frame
	local name = label({
		Position = UDim2.fromScale(0.04, 0.665),
		Size = UDim2.fromScale(0.92, 0.15),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = CREAM,
		TextStrokeTransparency = 0.4,
		Text = "",
		Parent = frame,
	})
	local chance = label({
		Position = UDim2.fromScale(0.04, 0.82),
		Size = UDim2.fromScale(0.92, 0.13),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.light,
		TextColor3 = CREAM,
		TextStrokeTransparency = 0.5,
		Text = "",
		Parent = frame,
	})
	local slot: Slot
	local pick = hit(frame, function()
		if slot.id then
			choose(slot.id)
		end
	end)
	pick.ZIndex = 1
	-- the equipped hammer's card carries a small gold "Equipped" tag
	local check = UI.new("Frame", {
		Name = "Equipped",
		Position = UDim2.fromScale(0.04, 0.03),
		Size = UDim2.fromScale(0.6, 0.14),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 4,
		Parent = frame,
	}, {
		UI.corner(1),
		UI.new("UIGradient", { Color = ColorSequence.new(C.goldLight, C.goldDark), Rotation = 90 }),
	}) :: Frame
	label({
		Position = UDim2.fromScale(0.08, 0.1),
		Size = UDim2.fromScale(0.84, 0.8),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = Color3.fromHex("#2A1E14"),
		TextStrokeTransparency = 1,
		Text = "Equipped",
		ZIndex = 5,
		Parent = check,
	})
	slot = {
		frame = frame,
		preview = preview,
		name = name,
		chance = chance,
		check = check,
		id = nil,
	}
	return slot
end

local function layoutGrid()
	local grid = refs.grid :: Frame
	for _, slot in slots do
		for _, child in slot.preview:GetChildren() do
			child.Parent = nil -- keep cached previews out of the destroyed card
		end
		slot.frame:Destroy()
	end
	table.clear(slots)
	local columns, rows = if big then 4 else 5, if big then 3 else 4
	local layout = refs.gridLayout :: UIGridLayout
	local pad = 0.014
	layout.CellPadding = UDim2.fromScale(pad, pad * 1.4)
	layout.CellSize =
		UDim2.fromScale((1 - pad * (columns - 1)) / columns, (1 - pad * 1.4 * (rows - 1)) / rows)
	for i = 1, columns * rows do
		table.insert(slots, makeSlot(grid, i))
	end
end

local function perPage(): number
	return if big then 12 else 20
end

local function buildCentre(centre: Frame)
	-- search box
	local searchBox = UI.new("Frame", {
		Position = UDim2.fromScale(0.03, 0.025),
		Size = UDim2.fromScale(0.5, 0.07),
		BackgroundColor3 = Color3.fromHex("#21181A"),
		BorderSizePixel = 0,
		Parent = centre,
	}, { UI.cornerPx(8), UI.stroke(C.line, 1.5, 0.1) })
	local input = UI.new("TextBox", {
		Position = UDim2.fromScale(0.04, 0.15),
		Size = UDim2.fromScale(0.92, 0.7),
		BackgroundTransparency = 1,
		ClearTextOnFocus = false,
		FontFace = Forge.Fonts.light,
		PlaceholderText = "Search hammer or material...",
		PlaceholderColor3 = C.dim,
		Text = "",
		TextColor3 = CREAM,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = searchBox,
	}) :: TextBox
	input:GetPropertyChangedSignal("Text"):Connect(function()
		search = input.Text
		pageIndex = 1
		rebuild()
	end)

	refs.sortButton = dropdown(centre, {
		Position = UDim2.fromScale(0.55, 0.025),
		Size = UDim2.fromScale(0.3, 0.07),
		Text = `Sort: {SORTS[1].label}`,
	}, function()
		local names = {}
		for _, sort in SORTS do
			table.insert(names, sort.label)
		end
		return names
	end, function(index)
		sortIndex = index
		refs.sortButton.Text = `Sort: {SORTS[index].label}`
		pageIndex = 1
		rebuild()
	end)
	-- bigger or smaller cards
	Forge.button(
		{
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(0.97, 0.025),
			Size = UDim2.fromScale(0.1, 0.07),
			Text = "Zoom",
			Parent = centre,
		},
		"dark",
		function()
			big = not big
			pageIndex = 1
			layoutGrid()
			rebuild()
		end
	)
	local grid = UI.new("Frame", {
		Name = "Grid",
		Position = UDim2.fromScale(0.03, 0.115),
		Size = UDim2.fromScale(0.94, 0.77),
		BackgroundTransparency = 1,
		Parent = centre,
	})
	refs.grid = grid
	refs.gridLayout = UI.new("UIGridLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		Parent = grid,
	})
	refs.empty = Forge.text({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Size = UDim2.fromScale(0.8, 0.06),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.light,
		TextColor3 = C.dim,
		TextStrokeTransparency = 1,
		Text = "No hammers match.",
		Visible = false,
		Parent = centre,
	})
	layoutGrid()

	-- pager: Prev 1 / 21 Next
	local function pagerButton(x: number, text: string, step: number)
		Forge.button(
			{
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(x, 0.94),
				Size = UDim2.fromScale(0.1, 0.065),
				Text = text,
				Parent = centre,
			},
			"dark",
			function()
				pageIndex += step
				rebuild()
			end
		)
	end
	pagerButton(0.36, "Prev", -1)
	pagerButton(0.64, "Next", 1)
	refs.pageLabel = label({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.94),
		Size = UDim2.fromScale(0.16, 0.05),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = CREAM,
		Text = "1 / 1",
		Parent = centre,
	})
end

---------------------------------------------------------------------------
-- Right: the selected hammer
---------------------------------------------------------------------------
local function statBox(parent: Frame, index: number): { [string]: any }
	local x = 0.03 + (index - 1) * 0.2425
	local box = UI.new("Frame", {
		Position = UDim2.fromScale(x, 0.32),
		Size = UDim2.fromScale(0.23, 0.6),
		BackgroundTransparency = 1,
		Parent = parent,
	})
	local name = label({
		Position = UDim2.fromScale(0.04, 0.08),
		Size = UDim2.fromScale(0.92, 0.36),
		FontFace = Forge.Fonts.light,
		TextColor3 = C.muted,
		Text = "",
		Parent = box,
	})
	local value = label({
		Position = UDim2.fromScale(0.04, 0.46),
		Size = UDim2.fromScale(0.92, 0.44),
		TextColor3 = CREAM,
		Text = "",
		Parent = box,
	})
	return { name = name, value = value }
end

local function buildDetails(right: Frame)
	-- the title tab on the panel's top edge
	local tab = Forge.panel({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.0),
		Size = UDim2.fromScale(0.66, 0.07),
		ZIndex = 3,
		Parent = right,
	})
	local tabEdge = tab:FindFirstChildOfClass("UIStroke")
	if tabEdge then
		tabEdge.Color = C.goldEdge
		tabEdge.Thickness = 2
	end
	refs.detailTitle = Forge.text({
		Position = UDim2.fromScale(0.05, 0.16),
		Size = UDim2.fromScale(0.9, 0.68),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.display,
		TextColor3 = CREAM,
		TextStrokeTransparency = 0.3,
		Text = "Equipped Hammer",
		ZIndex = 4,
		Parent = tab,
	})

	-- favourite: a starred hammer is kept safe from selling
	refs.detailStar = Forge.button(
		{
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(0.965, 0.06),
			Size = UDim2.fromScale(0.25, 0.045),
			Text = "Favorite",
			Parent = right,
		},
		"dark",
		function()
			local profile = State.profile
			if profile and selected and sub == "hammers" then
				Actions.favorite(selected, not profile.favorites[selected])
			end
		end
	)

	refs.glowHolder = UI.new("Frame", {
		Position = UDim2.fromScale(0.02, 0.06),
		Size = UDim2.fromScale(0.46, 0.38),
		BackgroundTransparency = 1,
		Parent = right,
	})
	refs.detailPreview = UI.new("Frame", {
		Position = UDim2.fromScale(0.02, 0.06),
		Size = UDim2.fromScale(0.46, 0.38),
		BackgroundTransparency = 1,
		ZIndex = 2,
		Parent = right,
	})
	refs.detailName = Forge.text({
		Position = UDim2.fromScale(0.48, 0.12),
		Size = UDim2.fromScale(0.4, 0.065),
		FontFace = Forge.Fonts.display,
		TextColor3 = CREAM,
		TextStrokeTransparency = 0.3,
		Text = "",
		Parent = right,
	})
	refs.detailBadge = Forge.badge({
		Position = UDim2.fromScale(0.5, 0.2),
		Size = UDim2.fromScale(0.34, 0.048),
		Text = "",
		Parent = right,
	}, C.gold)
	local function infoLine(y: number): TextLabel
		return label({
			Position = UDim2.fromScale(0.5, y),
			Size = UDim2.fromScale(0.46, 0.04),
			FontFace = Forge.Fonts.light,
			TextColor3 = CREAM,
			Text = "",
			Parent = right,
		})
	end
	refs.detailMaterial = infoLine(0.27)
	refs.detailChance = infoLine(0.32)
	refs.detailOwned = infoLine(0.37)
	refs.detailDescription = Forge.text({
		Position = UDim2.fromScale(0.05, 0.445),
		Size = UDim2.fromScale(0.9, 0.08),
		FontFace = Forge.Fonts.light,
		TextColor3 = C.muted,
		TextStrokeTransparency = 1,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Text = "",
		Parent = right,
	})
	UI.textLimit(17, 9).Parent = refs.detailDescription

	-- Stats
	local stats = Forge.card({
		Position = UDim2.fromScale(0.04, 0.535),
		Size = UDim2.fromScale(0.92, 0.155),
		Parent = right,
	})
	label({
		Position = UDim2.fromScale(0.04, 0.05),
		Size = UDim2.fromScale(0.5, 0.25),
		FontFace = Forge.Fonts.display,
		TextColor3 = GOLD_TEXT,
		Text = "Stats",
		Parent = stats,
	})
	refs.statBoxes = {}
	for i = 1, 4 do
		refs.statBoxes[i] = statBox(stats, i)
	end

	-- Special Effect
	local effect = Forge.card({
		Position = UDim2.fromScale(0.04, 0.705),
		Size = UDim2.fromScale(0.92, 0.18),
		Parent = right,
	})
	label({
		Position = UDim2.fromScale(0.04, 0.04),
		Size = UDim2.fromScale(0.6, 0.2),
		FontFace = Forge.Fonts.display,
		TextColor3 = GOLD_TEXT,
		Text = "Special Effect",
		Parent = effect,
	})
	refs.effectName = label({
		Position = UDim2.fromScale(0.04, 0.27),
		Size = UDim2.fromScale(0.92, 0.18),
		TextColor3 = GOLD_TEXT,
		Text = "",
		Parent = effect,
	})
	refs.effectText = Forge.text({
		Position = UDim2.fromScale(0.04, 0.47),
		Size = UDim2.fromScale(0.92, 0.48),
		FontFace = Forge.Fonts.light,
		TextColor3 = CREAM,
		TextStrokeTransparency = 1,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Text = "",
		Parent = effect,
	})
	UI.textLimit(16, 8).Parent = refs.effectText

	-- Equip / Sell
	local equip = Forge.button(
		{
			Position = UDim2.fromScale(0.04, 0.905),
			Size = UDim2.fromScale(0.5, 0.075),
			Text = "Equip",
			Parent = right,
		},
		"gold",
		function()
			local profile = State.profile
			if profile and selected and sub == "hammers" and selected ~= profile.equipped then
				Actions.equip(selected)
			end
		end
	)
	refs.equip = equip
	local sell, setSell = Forge.button(
		{
			Position = UDim2.fromScale(0.57, 0.905),
			Size = UDim2.fromScale(0.39, 0.075),
			Text = "Sell",
			Parent = right,
		},
		"dark",
		function()
			local profile = State.profile
			local id = selected
			if not profile or not id or sub ~= "hammers" then
				return
			end
			if sellArmed ~= id then
				sellArmed = id
				rebuild()
				return
			end
			sellArmed = nil
			Actions.scrap(id)
		end
	)
	refs.sell = sell
	refs.setSell = setSell
end

---------------------------------------------------------------------------
-- Materials and Run History
---------------------------------------------------------------------------
local function scroll(parent: Frame): ScrollingFrame
	return UI.new("ScrollingFrame", {
		Position = UDim2.fromScale(0.02, 0.1),
		Size = UDim2.fromScale(0.96, 0.87),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6,
		ScrollBarImageColor3 = C.line,
		Parent = parent,
	}) :: ScrollingFrame
end

-- Material cards: width / height, and the slab's frame across the top
-- (94% of the card's width, half its height).
local MATERIAL_CARD = 1.08
local SLAB_ASPECT = 0.94 * MATERIAL_CARD / 0.5

local function buildMaterials(root: Frame)
	-- a rimmed panel of big cards, five to a row: each material's cube, its
	-- name and how rare it is, tinted by its rarity (Commons by their colour)
	local panel = Forge.panel({
		Name = "Materials",
		Position = UDim2.fromScale(0.02, 0.135),
		Size = UDim2.fromScale(0.96, 0.85),
		Visible = false,
		Parent = root,
	})
	refs.materials = panel
	local list = scroll(panel)
	list.Position = UDim2.fromScale(0.02, 0.035)
	list.Size = UDim2.fromScale(0.97, 0.93)
	UI.new("UIPadding", {
		PaddingTop = UDim.new(0, 4),
		PaddingLeft = UDim.new(0, 4),
		PaddingBottom = UDim.new(0, 8),
		Parent = list,
	})
	local layout = UI.new("UIGridLayout", {
		CellPadding = UDim2.fromOffset(14, 14),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = list,
	}) :: UIGridLayout
	Forge.fitGrid(list, layout, 5, MATERIAL_CARD, 14)
	for i, material in Config.MATERIALS do
		local rarity = Config.HAMMER_BY_ID[material.hammer].rarity
		local base = Color3.fromHex(material.color)
		local card = UI.new("Frame", {
			LayoutOrder = i,
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 0.06,
			BorderSizePixel = 0,
			Parent = list,
		}, {
			UI.cornerPx(12),
			UI.new("UIGradient", { Color = Forge.rarityFill(rarity, base), Rotation = 90 }),
		})
		local slab = Forge.showSlab(material, SLAB_ASPECT, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.04),
			Size = UDim2.fromScale(0.94, 0.5),
			ZIndex = card.ZIndex,
			Parent = card,
		})
		local unknown = label({
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.07),
			Size = UDim2.fromScale(0.5, 0.42),
			TextXAlignment = Enum.TextXAlignment.Center,
			FontFace = Forge.Fonts.display,
			TextColor3 = Color3.fromHex("#D8CCC6"),
			TextStrokeTransparency = 0.5,
			Text = "?",
			Parent = card,
		})
		local name = label({
			Position = UDim2.fromScale(0.04, 0.55),
			Size = UDim2.fromScale(0.92, 0.2),
			TextXAlignment = Enum.TextXAlignment.Center,
			FontFace = Forge.Fonts.title,
			TextColor3 = CREAM,
			TextStrokeTransparency = 0.3,
			Text = "",
			Parent = card,
		})
		local chance = label({
			Position = UDim2.fromScale(0.04, 0.76),
			Size = UDim2.fromScale(0.92, 0.15),
			TextXAlignment = Enum.TextXAlignment.Center,
			FontFace = Forge.Fonts.light,
			TextColor3 = Color3.fromHex("#EADFD8"),
			Text = Format.chance(material.chance),
			Parent = card,
		})
		UI.textLimit(26, 8).Parent = chance
		UI.textLimit(34, 10).Parent = name
		materialCards[material.id] = { swatch = slab, unknown = unknown, name = name }
	end
end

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

local HISTORY_COLUMNS = {
	{ title = "When", x = 0.03, w = 0.15 },
	{ title = "Nail Reached", x = 0.19, w = 0.16 },
	{ title = "Depth", x = 0.36, w = 0.14 },
	{ title = "Coins", x = 0.51, w = 0.13 },
	{ title = "Featured Find", x = 0.65, w = 0.33 },
}

local function buildHistory(root: Frame)
	local panel = Forge.panel({
		Name = "History",
		Position = UDim2.fromScale(0.02, 0.135),
		Size = UDim2.fromScale(0.96, 0.85),
		Visible = false,
		Parent = root,
	})
	refs.history = panel
	for _, column in HISTORY_COLUMNS do
		label({
			Position = UDim2.fromScale(column.x + 0.012, 0.035),
			Size = UDim2.fromScale(column.w, 0.06),
			FontFace = Forge.Fonts.title,
			TextColor3 = GOLD_TEXT,
			TextStrokeTransparency = 0.5,
			Text = column.title,
			Parent = panel,
		})
	end
	local list = scroll(panel)
	list.Position = UDim2.fromScale(0.02, 0.12)
	list.Size = UDim2.fromScale(0.97, 0.85)
	UI.new("UIListLayout", {
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = list,
	})
	refs.historyList = list
	refs.historyEmpty = Forge.text({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Size = UDim2.fromScale(0.8, 0.06),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.light,
		TextColor3 = C.dim,
		TextStrokeTransparency = 1,
		Text = "No runs yet. Your last runs will show here.",
		Parent = panel,
	})
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
function Inventory.build(parent: Frame)
	page = parent
	buildTop(parent)
	local left = Forge.panel({
		Name = "Left",
		Position = UDim2.fromScale(0, 0.12),
		Size = UDim2.fromScale(0.165, 0.88),
		Parent = parent,
	})
	refs.left = left
	buildCategories(left)
	local centre = Forge.panel({
		Name = "Centre",
		Position = UDim2.fromScale(0.175, 0.12),
		Size = UDim2.fromScale(0.47, 0.88),
		Parent = parent,
	})
	refs.centre = centre
	buildCentre(centre)
	local right = Forge.panel({
		Name = "Right",
		Position = UDim2.fromScale(0.655, 0.12),
		Size = UDim2.fromScale(0.345, 0.88),
		Parent = parent,
	})
	refs.right = right
	buildDetails(right)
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
		table.sort(newest, SORTS[4].cmp)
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
		local material = if template.material then Config.MATERIAL_BY_ID[template.material] else nil
		if category == "equipped" and hammer.id ~= profile.equipped then
			continue
		elseif category == "favorites" and not profile.favorites[hammer.id] then
			continue
		elseif recent and not recent[hammer.id] then
			continue
		elseif anyRarity and not rarityFilter[template.rarity] then
			continue
		elseif family and (not material or material.family ~= family) then
			continue
		end
		if query ~= "" then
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

local function styleCard(slot: Slot, template: HammerTemplate, isSelected: boolean)
	local fill = slot.frame:FindFirstChild("Fill") :: UIGradient?
	if fill then
		fill.Color = Forge.rarityFill(template.rarity, Color3.fromHex(template.headColor))
	end
	-- the picked card gets the special gold rim; the rest no border at all
	-- (they sit inside the grid's panel, which has its own)
	if isSelected then
		Forge.glowRim(slot.frame)
	else
		Forge.noRim(slot.frame)
	end
end

local function showPreview(slot: Slot, hammer: HammerData)
	local shown = Forge.reshow(previews[hammer.id], hammer, CARD_ASPECT, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		Parent = slot.preview,
	})
	previews[hammer.id] = shown
end

local function fillGrid(list: { HammerData }, profile: Profile)
	local per = perPage()
	local pages = math.max(1, math.ceil(#list / per))
	pageIndex = math.clamp(pageIndex, 1, pages)
	refs.pageLabel.Text = `{pageIndex} / {pages}`
	refs.empty.Visible = #list == 0
	refs.empty.Text = "No hammers here yet."
	local showing: { [string]: boolean } = {}
	for i, slot in slots do
		local hammer = list[(pageIndex - 1) * per + i]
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
		local isSelected = selected == hammer.id
		styleCard(slot, template, isSelected)
		showPreview(slot, hammer)
		slot.name.Text = template.name
		slot.chance.Text = Format.chance(template.chance)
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
		else `Sell {count} for {Format.number(total)}`
	refs.autoSell.Text = if profile.autoSell then "Auto-Sell Dupes: On" else "Auto-Sell Dupes: Off"
end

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
	local equipped = hammer.id == profile.equipped
	refs.detailTitle.Text = if equipped then "Equipped Hammer" else "Selected Hammer"
	refs.detailName.Text = template.name
	refs.detailBadge.Text = template.rarity
	Forge.styleBadge(refs.detailBadge, color)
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
	refs.detailDescription.Text = template.description

	refs.detailStar.Text = if profile.favorites[hammer.id] then "Unfavorite" else "Favorite"

	detailShown = Forge.reshow(detailShown, hammer, 1.1, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		Parent = refs.detailPreview,
	})
	if refs.glowColor ~= template.rarity then
		refs.glowColor = template.rarity
		for _, child in refs.glowHolder:GetChildren() do
			child:Destroy()
		end
		Forge.glow(refs.glowHolder, color, 1)
	end

	local attributes = Forge.attributes(template.stats)
	for i, box in refs.statBoxes do
		local attribute = attributes[i]
		box.name.Text = attribute.label
		box.value.Text = attribute.value
	end

	local title = Effects.title(template.effects, template.effectName)
	refs.effectName.Text = title or "None"
	local lines = {}
	for _, effect in template.effects do
		table.insert(lines, Effects.describe(effect))
	end
	refs.effectText.Text = if #lines > 0
		then table.concat(lines, " ")
		else "A plain hammer. Rarer hammers have special effects."
	-- Equip / Sell: equipped is the gold button reading "Equipped"
	-- (pressing it does nothing)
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
	for _, material in Config.MATERIALS do
		local card = materialCards[material.id]
		local known = (profile.broken[material.id] or 0) > 0
		card.unknown.Visible = not known
		card.swatch.Visible = known
		card.name.Text = if known then material.name else "???"
	end
end

local function refreshHistory(profile: Profile)
	local list = refs.historyList :: ScrollingFrame
	for _, child in list:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	refs.historyEmpty.Visible = #profile.history == 0
	for i, record in profile.history do
		-- a dark rounded strip per run
		local row = UI.new("Frame", {
			Size = UDim2.new(1, -12, 0, 50),
			BackgroundColor3 = Color3.fromHex("#140E11"),
			BackgroundTransparency = 0.5,
			BorderSizePixel = 0,
			LayoutOrder = i,
			Parent = list,
		}, { UI.cornerPx(10) })
		local rarest = if record.rarest then Config.MATERIAL_BY_ID[record.rarest] else nil
		local template = if rarest then Config.HAMMER_BY_ID[rarest.hammer] else nil
		local values = {
			ago(record.time),
			`Nail {record.level}`,
			Format.depth(record.depth),
			Format.number(record.coins),
		}
		for k = 1, 4 do
			local column = HISTORY_COLUMNS[k]
			label({
				Position = UDim2.new(column.x, 0, 0.22, 0),
				Size = UDim2.new(column.w, 0, 0.56, 0),
				FontFace = Forge.Fonts.body,
				TextColor3 = CREAM,
				TextStrokeTransparency = 0.7,
				Text = values[k],
				Parent = row,
			})
		end
		local find = HISTORY_COLUMNS[5]
		if template then
			-- the run's rarest material's hammer, in its rarity's colour
			local color = Forge.rarityColor(template.rarity)
			label({
				Position = UDim2.new(find.x, 0, 0.22, 0),
				Size = UDim2.new(find.w, 0, 0.56, 0),
				FontFace = Forge.Fonts.body,
				TextColor3 = color:Lerp(Color3.new(1, 1, 1), 0.2),
				TextStrokeTransparency = 0.6,
				Text = template.name,
				Parent = row,
			})
		else
			label({
				Position = UDim2.new(find.x, 0, 0.22, 0),
				Size = UDim2.new(find.w, 0, 0.56, 0),
				FontFace = Forge.Fonts.body,
				TextColor3 = C.dim,
				TextStrokeTransparency = 1,
				Text = "—",
				Parent = row,
			})
		end
	end
end

function rebuild()
	local profile = State.profile
	if not profile or not page then
		return
	end
	local gridMode = sub == "hammers"
	refs.left.Visible = gridMode
	refs.centre.Visible = gridMode
	refs.right.Visible = gridMode
	refs.materials.Visible = sub == "materials"
	refs.history.Visible = sub == "history"
	refs.categories.Visible = sub == "hammers"
	Collection.show(sub == "collection")
	if gridMode then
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

function Inventory.frame(t: number)
	local visible = page ~= nil and page.Visible
	Forge.turn(detailShown, visible and sub == "hammers", t, 0.6, 0.6)
	if visible and sub == "collection" then
		Collection.frame(t)
	end
end

return Inventory
