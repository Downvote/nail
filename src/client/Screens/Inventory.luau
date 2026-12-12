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
--   Materials   Every material, commonest first: its swatch, "1 in X", and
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
	star: TextButton,
	starIcon: Frame,
	check: Frame,
	id: string?, -- hammer id (or kind stand-in id) it shows
}
type Sort = { label: string, cmp: (HammerData, HammerData) -> boolean }

local Inventory = {}

local RECENT = 15 -- hammers the Recent category holds
local CARD_ASPECT = 1.0 -- preview width / height inside a card
local CREAM = Color3.fromHex("#FFF4EE")
local GOLD_TEXT = C.goldText
local SUBTABS: { { id: SubTab, label: string, icon: string } } = {
	{ id = "hammers", label = "Hammers", icon = "hammer" },
	{ id = "materials", label = "Materials", icon = "block" },
	{ id = "history", label = "Run History", icon = "clock" },
	{ id = "collection", label = "Collection", icon = "chest" },
}
local HEADINGS: { [SubTab]: { string } } = {
	hammers = { "Hammer Inventory", "Browse and manage your hammers." },
	materials = { "Materials", "Everything you can break, and how rare it is." },
	history = { "Run History", `Your last {Config.HISTORY_LENGTH} runs.` },
	collection = { "Collection", "Every hammer there is to find." },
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
local function gem(parent: GuiObject, color: Color3, props: { [string]: any }): Frame
	local frame = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Rotation = 45,
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Parent = parent,
	}, {
		UI.cornerPx(3),
		UI.stroke(color:Lerp(Color3.new(1, 1, 1), 0.55), 1.5, 0),
	}) :: Frame
	for key, value in props do
		(frame :: any)[key] = value
	end
	return frame
end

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
	Forge.icon("down", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(0.96, 0.5),
		Size = UDim2.fromScale(0.46, 0.46),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		ZIndex = button.ZIndex + 1,
		Parent = button,
	})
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
				else ColorSequence.new(Color3.fromHex("#4E3A3E"), Color3.fromHex("#382A2D"))
		end
		local edge = button:FindFirstChildOfClass("UIStroke")
		if edge then
			edge.Color = if active then C.goldEdge else Color3.fromHex("#6A5558")
		end
		Forge.select(button, active)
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
			"dark",
			function()
				setSub(tab.id)
			end
		)
		Forge.icon(tab.icon, {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.07, 0.5),
			Size = UDim2.fromScale(0.62, 0.62),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			ZIndex = button.ZIndex + 1,
			Parent = button,
		})
		label({
			Position = UDim2.fromScale(0.3, 0.2),
			Size = UDim2.fromScale(0.66, 0.6),
			Text = tab.label,
			ZIndex = button.ZIndex + 1,
			Parent = button,
		})
		subButtons[tab.id] = button
	end

	-- the heading: a gold hammer badge, the title and a line under it
	local badge = UI.new("Frame", {
		Position = UDim2.fromScale(0, 0.0),
		Size = UDim2.fromScale(0.105, 0.105),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = Color3.fromHex("#3A2A26"),
		BorderSizePixel = 0,
		Parent = root,
	}, { UI.corner(1), UI.stroke(C.goldEdge, 2.5, 0) })
	Forge.icon("hammer", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.66, 0.66),
		Color = Color3.fromHex("#FFF0C8"),
		Accent = C.goldLight,
		Parent = badge,
	})
	refs.title = Forge.text({
		Position = UDim2.fromScale(0.075, 0.0),
		Size = UDim2.fromScale(0.4, 0.062),
		FontFace = Forge.Fonts.display,
		TextColor3 = CREAM,
		TextStrokeTransparency = 0.3,
		Text = "",
		Parent = root,
	})
	refs.subtitle = Forge.text({
		Position = UDim2.fromScale(0.076, 0.064),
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
	local list: { { id: Category, label: string, icon: string } } = {
		{ id = "all", label = "All Hammers", icon = "hammer" },
		{ id = "equipped", label = "Equipped", icon = "check" },
		{ id = "favorites", label = "Favorites", icon = "star" },
		{ id = "recent", label = "Recent", icon = "clock" },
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
			UI.new("UIStroke", {
				Color = C.goldEdge,
				Thickness = 1.5,
				Transparency = 1,
				ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			}),
		}) :: TextButton
		Forge.icon(item.icon, {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.04, 0.5),
			Size = UDim2.fromScale(0.7, 0.7),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			Parent = row,
		})
		label({
			Position = UDim2.fromScale(0.22, 0.16),
			Size = UDim2.fromScale(0.56, 0.68),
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
		local tick = Forge.icon("check", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1.1, 1.1),
			Visible = false,
			Parent = box,
		})
		gem(
			row,
			color,
			{ Position = UDim2.fromScale(0.2, 0.5), Size = UDim2.fromScale(0.46, 0.46) }
		)
		label({
			Position = UDim2.fromScale(0.28, 0.1),
			Size = UDim2.fromScale(0.52, 0.8),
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

-- Collection's left side: how much of each rarity you have found.
local function buildProgress(left: Frame)
	local frame = UI.new("Frame", {
		Name = "Progress",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = left,
	})
	refs.progress = frame
	label({
		Position = UDim2.fromScale(0.1, 0.02),
		Size = UDim2.fromScale(0.8, 0.045),
		TextColor3 = CREAM,
		Text = "Found",
		Parent = frame,
	})
	refs.foundTotal = Forge.text({
		Position = UDim2.fromScale(0.1, 0.075),
		Size = UDim2.fromScale(0.8, 0.075),
		FontFace = Forge.Fonts.display,
		TextColor3 = GOLD_TEXT,
		Text = "",
		Parent = frame,
	})
	local track = UI.new("Frame", {
		Position = UDim2.fromScale(0.1, 0.165),
		Size = UDim2.fromScale(0.8, 0.025),
		BackgroundColor3 = Color3.fromHex("#1E1517"),
		BorderSizePixel = 0,
		Parent = frame,
	}, { UI.corner(1) })
	refs.foundBar = UI.new("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = C.goldLight,
		BorderSizePixel = 0,
		Parent = track,
	}, { UI.corner(1) })
	divider(frame, 0.22)
	refs.foundRows = {}
	for i, rarity in Config.RARITIES do
		local color = Color3.fromHex(rarity.color)
		local row = UI.new("Frame", {
			Position = UDim2.fromScale(0.06, 0.24 + (i - 1) * 0.06),
			Size = UDim2.fromScale(0.88, 0.05),
			BackgroundTransparency = 1,
			Parent = frame,
		})
		gem(row, color, { Position = UDim2.fromScale(0.06, 0.5), Size = UDim2.fromScale(0.5, 0.5) })
		label({
			Position = UDim2.fromScale(0.16, 0.1),
			Size = UDim2.fromScale(0.56, 0.8),
			TextColor3 = color,
			Text = rarity.id,
			Parent = row,
		})
		refs.foundRows[rarity.id] = label({
			Position = UDim2.fromScale(0.62, 0.1),
			Size = UDim2.fromScale(0.38, 0.8),
			TextXAlignment = Enum.TextXAlignment.Right,
			FontFace = Forge.Fonts.light,
			TextColor3 = CREAM,
			Text = "",
			Parent = row,
		})
	end
	local note = Forge.text({
		Position = UDim2.fromScale(0.08, 0.74),
		Size = UDim2.fromScale(0.84, 0.2),
		FontFace = Forge.Fonts.light,
		TextColor3 = C.dim,
		TextStrokeTransparency = 1,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Text = "Break a material to find its hammer. Luckier hammers find rarer ones.",
		Parent = frame,
	})
	UI.textLimit(16, 8).Parent = note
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
		UI.new("UIStroke", {
			Name = "Edge",
			Color = C.lineSoft,
			Thickness = 2,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		}),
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
			choose(if sub == "collection" then string.sub(slot.id, 6) else slot.id)
		end
	end)
	pick.ZIndex = 1
	local star = UI.new("TextButton", {
		Name = "Star",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.97, 0.03),
		Size = UDim2.fromScale(0.2, 0.2),
		SizeConstraint = Enum.SizeConstraint.RelativeXX,
		BackgroundTransparency = 1,
		Text = "",
		ZIndex = 4,
		Parent = frame,
	}) :: TextButton
	local starIcon = Forge.icon("star", {
		Size = UDim2.fromScale(1, 1),
		ZIndex = 4,
		Parent = star,
	})
	star.Activated:Connect(function()
		local profile = State.profile
		local id = slot.id
		if profile and id and sub == "hammers" then
			Sounds.play("click", 1.6)
			Actions.favorite(id, not profile.favorites[id])
		end
	end)
	local check = Forge.icon("check", {
		Position = UDim2.fromScale(0.04, 0.04),
		Size = UDim2.fromScale(0.18, 0.18),
		SizeConstraint = Enum.SizeConstraint.RelativeXX,
		Visible = false,
		ZIndex = 4,
		Parent = frame,
	})
	slot = {
		frame = frame,
		preview = preview,
		name = name,
		chance = chance,
		star = star,
		starIcon = starIcon,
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
	Forge.icon("search", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.03, 0.5),
		Size = UDim2.fromScale(0.62, 0.62),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Parent = searchBox,
	})
	local input = UI.new("TextBox", {
		Position = UDim2.fromScale(0.15, 0.15),
		Size = UDim2.fromScale(0.82, 0.7),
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
		Position = UDim2.fromScale(0.555, 0.025),
		Size = UDim2.fromScale(0.33, 0.07),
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
	local toggle = Forge.button(
		{
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(0.97, 0.025),
			Size = UDim2.fromScale(0.07, 0.07),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			Text = "",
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
	UI.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = toggle })
	Forge.icon("grid", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.62, 0.62),
		ZIndex = toggle.ZIndex + 1,
		Parent = toggle,
	})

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

	-- pager: < 1 / 21 >
	local function pagerButton(x: number, icon: string, step: number)
		local button = Forge.button(
			{
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(x, 0.94),
				Size = UDim2.fromScale(0.1, 0.065),
				Text = "",
				Parent = centre,
			},
			"dark",
			function()
				pageIndex += step
				rebuild()
			end
		)
		Forge.icon(icon, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.62, 0.62),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			ZIndex = button.ZIndex + 1,
			Parent = button,
		})
	end
	pagerButton(0.36, "back", -1)
	pagerButton(0.64, "next", 1)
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
	local icon = Forge.icon("impact", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromScale(0.6, 0.6),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Parent = box,
	})
	local name = label({
		Position = UDim2.fromScale(0.34, 0.08),
		Size = UDim2.fromScale(0.66, 0.36),
		FontFace = Forge.Fonts.light,
		TextColor3 = C.muted,
		Text = "",
		Parent = box,
	})
	local value = label({
		Position = UDim2.fromScale(0.34, 0.46),
		Size = UDim2.fromScale(0.66, 0.44),
		TextColor3 = CREAM,
		Text = "",
		Parent = box,
	})
	return { icon = icon, name = name, value = value }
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
	Forge.icon("star", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.07, 0.5),
		Size = UDim2.fromScale(0.66, 0.66),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		ZIndex = 4,
		Parent = tab,
	})
	refs.detailTitle = Forge.text({
		Position = UDim2.fromScale(0.2, 0.16),
		Size = UDim2.fromScale(0.75, 0.68),
		FontFace = Forge.Fonts.display,
		TextColor3 = CREAM,
		TextStrokeTransparency = 0.3,
		Text = "Equipped Hammer",
		ZIndex = 4,
		Parent = tab,
	})

	refs.detailStar = UI.new("TextButton", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.965, 0.065),
		Size = UDim2.fromScale(0.1, 0.1),
		SizeConstraint = Enum.SizeConstraint.RelativeXX,
		BackgroundColor3 = Color3.fromHex("#3A2A2D"),
		AutoButtonColor = false,
		Text = "",
		Parent = right,
	}, { UI.cornerPx(8), UI.stroke(C.line, 1.5, 0.1) })
	refs.detailStarIcon = Forge.icon("star", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.72, 0.72),
		Parent = refs.detailStar,
	})
	refs.detailStar.Activated:Connect(function()
		local profile = State.profile
		if profile and selected and sub == "hammers" then
			Sounds.play("click", 1.6)
			Actions.favorite(selected, not profile.favorites[selected])
		end
	end)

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
	local function infoLine(y: number, icon: string): TextLabel
		Forge.icon(icon, {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.5, y + 0.02),
			Size = UDim2.fromScale(0.04, 0.04),
			SizeConstraint = Enum.SizeConstraint.RelativeXX,
			Parent = right,
		})
		return label({
			Position = UDim2.fromScale(0.56, y),
			Size = UDim2.fromScale(0.42, 0.04),
			FontFace = Forge.Fonts.light,
			TextColor3 = CREAM,
			Text = "",
			Parent = right,
		})
	end
	refs.detailMaterial = infoLine(0.27, "block")
	refs.detailChance = infoLine(0.32, "clock")
	refs.detailOwned = infoLine(0.37, "hammers")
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
	refs.effectIconBox = UI.new("Frame", {
		Position = UDim2.fromScale(0.04, 0.3),
		Size = UDim2.fromScale(0.62, 0.62),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = Color3.fromHex("#2A1E22"),
		BorderSizePixel = 0,
		Parent = effect,
	}, { UI.cornerPx(8), UI.stroke(C.line, 1.5, 0.1) })
	refs.effectIcon = Forge.icon("sparkle", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.78, 0.78),
		Parent = refs.effectIconBox,
	})
	refs.effectName = label({
		Position = UDim2.fromScale(0.25, 0.27),
		Size = UDim2.fromScale(0.72, 0.18),
		TextColor3 = GOLD_TEXT,
		Text = "",
		Parent = effect,
	})
	refs.effectText = Forge.text({
		Position = UDim2.fromScale(0.25, 0.47),
		Size = UDim2.fromScale(0.72, 0.48),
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
	Forge.buttonIcon(sell, Forge.COIN, { natural = true })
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

local function buildMaterials(root: Frame)
	local panel = Forge.panel({
		Name = "Materials",
		Position = UDim2.fromScale(0, 0.12),
		Size = UDim2.fromScale(1, 0.88),
		Visible = false,
		Parent = root,
	})
	refs.materials = panel
	refs.materialCount = label({
		Position = UDim2.fromScale(0.025, 0.02),
		Size = UDim2.fromScale(0.5, 0.06),
		TextColor3 = CREAM,
		Text = "",
		Parent = panel,
	})
	local list = scroll(panel)
	UI.new(
		"UIPadding",
		{ PaddingTop = UDim.new(0, 4), PaddingLeft = UDim.new(0, 4), Parent = list }
	)
	local layout = UI.new("UIGridLayout", {
		CellPadding = UDim2.fromOffset(10, 10),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = list,
	}) :: UIGridLayout
	Forge.fitGrid(list, layout, 7, 0.82, 10)
	for i, material in Config.MATERIALS do
		local rarity = Config.RARITY_BY_ID[Config.HAMMER_BY_ID[material.hammer].rarity]
		local color = Color3.fromHex(rarity.color)
		local card = UI.new("Frame", {
			LayoutOrder = i,
			BackgroundColor3 = Color3.new(1, 1, 1),
			BorderSizePixel = 0,
			Parent = list,
		}, {
			UI.cornerPx(10),
			UI.new("UIGradient", {
				Color = ColorSequence.new(
					color:Lerp(Color3.fromHex("#2C2023"), 0.72),
					color:Lerp(Color3.fromHex("#1C1416"), 0.86)
				),
				Rotation = 90,
			}),
			UI.stroke(color:Lerp(Color3.new(1, 1, 1), 0.1), 2, 0.1),
		})
		local base = Color3.fromHex(material.color)
		local accent = if material.accent
			then Color3.fromHex(material.accent)
			else base:Lerp(Color3.new(1, 1, 1), 0.35)
		local swatch = UI.new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.07),
			Size = UDim2.fromScale(0.62, 0.62),
			SizeConstraint = Enum.SizeConstraint.RelativeXX,
			BackgroundColor3 = Color3.new(1, 1, 1),
			BorderSizePixel = 0,
			Parent = card,
		}, {
			UI.cornerPx(8),
			UI.new("UIGradient", {
				Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, base:Lerp(Color3.new(1, 1, 1), 0.25)),
					ColorSequenceKeypoint.new(0.55, base),
					ColorSequenceKeypoint.new(1, base:Lerp(Color3.new(0, 0, 0), 0.35)),
				}),
				Rotation = 60,
			}),
			UI.stroke(accent, 2.5, 0),
		})
		local unknown = label({
			Size = UDim2.fromScale(1, 1),
			TextXAlignment = Enum.TextXAlignment.Center,
			FontFace = Forge.Fonts.display,
			TextColor3 = C.dim,
			Text = "?",
			Parent = swatch,
		})
		UI.padding(0.2).Parent = unknown
		if material.boss then
			Forge.badge({
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.fromScale(0.98, 0.03),
				Size = UDim2.fromScale(0.36, 0.11),
				Text = "BOSS",
				ZIndex = 3,
				Parent = card,
			}, C.red)
		end
		local name = label({
			Position = UDim2.fromScale(0.04, 0.6),
			Size = UDim2.fromScale(0.92, 0.12),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = CREAM,
			Text = "",
			Parent = card,
		})
		label({
			Position = UDim2.fromScale(0.04, 0.72),
			Size = UDim2.fromScale(0.92, 0.1),
			TextXAlignment = Enum.TextXAlignment.Center,
			FontFace = Forge.Fonts.light,
			TextColor3 = color,
			Text = Format.chance(material.chance),
			Parent = card,
		})
		local broken = label({
			Position = UDim2.fromScale(0.04, 0.84),
			Size = UDim2.fromScale(0.92, 0.1),
			TextXAlignment = Enum.TextXAlignment.Center,
			FontFace = Forge.Fonts.light,
			TextColor3 = C.dim,
			Text = "",
			Parent = card,
		})
		materialCards[material.id] =
			{ swatch = swatch, unknown = unknown, name = name, broken = broken }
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
	{ title = "When", x = 0.03, w = 0.12 },
	{ title = "Nail Reached", x = 0.16, w = 0.14 },
	{ title = "Depth", x = 0.31, w = 0.13 },
	{ title = "Nails", x = 0.45, w = 0.1 },
	{ title = "Coins", x = 0.56, w = 0.12 },
	{ title = "Rarest Find", x = 0.69, w = 0.29 },
}

local function buildHistory(root: Frame)
	local panel = Forge.panel({
		Name = "History",
		Position = UDim2.fromScale(0, 0.12),
		Size = UDim2.fromScale(1, 0.88),
		Visible = false,
		Parent = root,
	})
	refs.history = panel
	for _, column in HISTORY_COLUMNS do
		label({
			Position = UDim2.fromScale(column.x + 0.01, 0.025),
			Size = UDim2.fromScale(column.w, 0.05),
			TextColor3 = GOLD_TEXT,
			Text = column.title,
			Parent = panel,
		})
	end
	local list = scroll(panel)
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
	buildProgress(left)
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
	styleSubTabs()
end

---------------------------------------------------------------------------
-- Refreshing
---------------------------------------------------------------------------
local function standIn(templateId: string): HammerData
	return { id = `kind:{templateId}`, template = templateId }
end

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

-- Every kind for the Collection, as stand-ins, searched and sorted.
local function visibleKinds(): { HammerData }
	local query = string.lower(search)
	local list: { HammerData } = {}
	for _, template in Config.HAMMERS do
		local material = if template.material then Config.MATERIAL_BY_ID[template.material] else nil
		if family and (not material or material.family ~= family) then
			continue
		end
		if query ~= "" then
			local hay =
				string.lower(template.name .. " " .. (if material then material.name else ""))
			if not string.find(hay, query, 1, true) then
				continue
			end
		end
		table.insert(list, standIn(template.id))
	end
	table.sort(list, SORTS[sortIndex].cmp)
	return list
end

local function styleCard(slot: Slot, template: HammerTemplate, known: boolean, isSelected: boolean)
	local color = Forge.rarityColor(template.rarity)
	local fill = slot.frame:FindFirstChild("Fill") :: UIGradient?
	if fill then
		fill.Color = if known
			then ColorSequence.new(
				color:Lerp(Color3.fromHex("#2C2023"), 0.55),
				color:Lerp(Color3.fromHex("#1C1416"), 0.8)
			)
			else ColorSequence.new(Color3.fromHex("#2E2427"), Color3.fromHex("#1F181A"))
	end
	local edge = slot.frame:FindFirstChild("Edge") :: UIStroke?
	if edge then
		edge.Color = if isSelected
			then C.select
			elseif known then color:Lerp(Color3.new(1, 1, 1), 0.15)
			else C.lineSoft
		edge.Thickness = if isSelected then 3 else 2
	end
	Forge.select(slot.frame, isSelected)
end

local function showPreview(slot: Slot, hammer: HammerData, known: boolean)
	local shown = Forge.reshow(previews[hammer.id], hammer, CARD_ASPECT, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		Parent = slot.preview,
	})
	shown.viewport.ImageColor3 = if known then Color3.new(1, 1, 1) else Color3.new(0, 0, 0)
	shown.viewport.ImageTransparency = if known then 0 else 0.35
	previews[hammer.id] = shown
end

local function fillGrid(list: { HammerData }, profile: Profile)
	local per = perPage()
	local pages = math.max(1, math.ceil(#list / per))
	pageIndex = math.clamp(pageIndex, 1, pages)
	refs.pageLabel.Text = `{pageIndex} / {pages}`
	refs.empty.Visible = #list == 0
	refs.empty.Text = if sub == "collection" then "No hammers match." else "No hammers here yet."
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
		local kind = sub == "collection"
		local known = not kind or profile.found[template.id] == true
		local isSelected = if kind then selected == template.id else selected == hammer.id
		styleCard(slot, template, known, isSelected)
		showPreview(slot, hammer, known)
		slot.name.Text = if known then template.name else "???"
		slot.chance.Text = Format.chance(template.chance)
		local starred = not kind and profile.favorites[hammer.id] == true
		slot.star.Visible = not kind
		Forge.recolorIcon(
			slot.starIcon,
			if starred then Color3.fromHex("#C27E1C") else Color3.fromHex("#8C7A7D"),
			if starred then Color3.fromHex("#F5B93F") else Color3.fromHex("#4A3B3E")
		)
		slot.check.Visible = not kind and hammer.id == profile.equipped
	end
	-- previews of hammers that are gone for good
	local owned: { [string]: boolean } = {}
	for _, hammer in profile.hammers do
		owned[hammer.id] = true
	end
	for id, shown in previews do
		if not showing[id] and not owned[id] and string.sub(id, 1, 5) ~= "kind:" then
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
		local edge = row.frame:FindFirstChildOfClass("UIStroke")
		if edge then
			edge.Transparency = if active then 0 else 1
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
		else `Sell {count} for {Format.number(total)}`
	refs.autoSell.Text = if profile.autoSell then "Auto-Sell Dupes: On" else "Auto-Sell Dupes: Off"

	-- Collection progress
	local found, foundBy, totalBy = 0, {} :: { [string]: number }, {} :: { [string]: number }
	for _, template in Config.HAMMERS do
		totalBy[template.rarity] = (totalBy[template.rarity] or 0) + 1
		if profile.found[template.id] then
			found += 1
			foundBy[template.rarity] = (foundBy[template.rarity] or 0) + 1
		end
	end
	refs.foundTotal.Text = `{found} / {#Config.HAMMERS}`
	refs.foundBar.Size = UDim2.fromScale(found / math.max(1, #Config.HAMMERS), 1)
	for id, row in refs.foundRows do
		row.Text = `{foundBy[id] or 0} / {totalBy[id] or 0}`
	end
end

local function refreshDetails(profile: Profile)
	local hammer: HammerData? = nil
	local known = true
	if sub == "collection" then
		local templateId = selected or refs.firstKind
		if templateId and Config.HAMMER_BY_ID[templateId] then
			hammer = standIn(templateId)
			known = profile.found[templateId] == true
		end
	else
		for _, owned in profile.hammers do
			if owned.id == selected then
				hammer = owned
			end
		end
		if not hammer then
			hammer = Hammers.equipped(profile)
			selected = hammer.id
		end
	end
	if not hammer then
		return
	end
	local template = Hammers.template(hammer)
	local color = Forge.rarityColor(template.rarity)
	local equipped = sub == "hammers" and hammer.id == profile.equipped
	refs.detailTitle.Text = if sub == "collection"
		then "Collection"
		elseif equipped then "Equipped Hammer"
		else "Selected Hammer"
	refs.detailName.Text = if known then template.name else "???"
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
	refs.detailDescription.Text = if known
		then template.description
		elseif material then `Break {material.name} to find this hammer.`
		else ""

	local starred = sub == "hammers" and profile.favorites[hammer.id] == true
	refs.detailStar.Visible = sub == "hammers"
	Forge.recolorIcon(
		refs.detailStarIcon,
		if starred then Color3.fromHex("#C27E1C") else Color3.fromHex("#8C7A7D"),
		if starred then Color3.fromHex("#F5B93F") else Color3.fromHex("#4A3B3E")
	)

	detailShown = Forge.reshow(detailShown, hammer, 1.1, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		Parent = refs.detailPreview,
	})
	detailShown.viewport.ImageColor3 = if known then Color3.new(1, 1, 1) else Color3.new(0, 0, 0)
	detailShown.viewport.ImageTransparency = if known then 0 else 0.35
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
		Forge.setIcon(box.icon, attribute.icon)
		box.name.Text = attribute.label
		box.value.Text = if known then attribute.value else "???"
	end

	local title = Effects.title(template.effects, template.effectName)
	refs.effectName.Text = if not known then "???" else title or "None"
	local lines = {}
	for _, effect in template.effects do
		table.insert(lines, Effects.describe(effect))
	end
	refs.effectText.Text = if not known
		then "Find this hammer to learn its effect."
		elseif #lines > 0 then table.concat(lines, " ")
		else "A plain hammer. Rarer hammers have special effects."
	Forge.recolorIcon(
		refs.effectIcon,
		if title then color else C.dim,
		if title then GOLD_TEXT else C.dim
	)

	-- Equip / Sell
	local inHammers = sub == "hammers"
	refs.equip.Visible = inHammers
	refs.sell.Visible = inHammers
	if inHammers then
		-- equipped: the gold button with a tick, as in the mockup (pressing it
		-- does nothing)
		refs.equip.Text = if equipped then "Equipped" else "Equip"
		Forge.buttonIcon(refs.equip, if equipped then "check" else nil)
		local locked = profile.favorites[hammer.id] == true
		local value = Hammers.scrapValue(hammer)
		refs.setSell(not equipped and not locked)
		refs.sell.Text = if locked
			then "Starred"
			elseif sellArmed == hammer.id then `Sure? {Format.number(value)}`
			else `Sell {Format.number(value)}`
	end
end

local function refreshMaterials(profile: Profile)
	local seen = 0
	for _, material in Config.MATERIALS do
		local card = materialCards[material.id]
		local times = profile.broken[material.id] or 0
		local known = times > 0
		if known then
			seen += 1
		end
		card.unknown.Visible = not known
		card.swatch.BackgroundTransparency = if known then 0 else 0.75
		card.name.Text = if known then material.name else "???"
		card.broken.Text = if known then `Broken ×{Format.grouped(times)}` else "Not found yet"
	end
	refs.materialCount.Text = `Discovered {seen} / {#Config.MATERIALS}`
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
		local row = Forge.card({
			Size = UDim2.new(1, -10, 0, 46),
			LayoutOrder = i,
			Parent = list,
		})
		local rarest = if record.rarest then Config.MATERIAL_BY_ID[record.rarest] else nil
		local rarestText = "-"
		local rarestColor = CREAM
		if rarest then
			local template = Config.HAMMER_BY_ID[rarest.hammer]
			rarestColor = if template then Forge.rarityColor(template.rarity) else CREAM
			rarestText = `{rarest.name}  ·  {Format.chance(rarest.chance)}`
		end
		local values = {
			ago(record.time),
			`Nail {record.level}`,
			Format.depth(record.depth),
			Format.grouped(record.nails),
			Format.number(record.coins),
			rarestText,
		}
		for k, column in HISTORY_COLUMNS do
			label({
				Position = UDim2.new(column.x, 0, 0.2, 0),
				Size = UDim2.new(column.w, 0, 0.6, 0),
				FontFace = if k == 6 then Forge.Fonts.body else Forge.Fonts.light,
				TextColor3 = if k == 6 then rarestColor else CREAM,
				Text = values[k],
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
	local gridMode = sub == "hammers" or sub == "collection"
	refs.left.Visible = gridMode
	refs.centre.Visible = gridMode
	refs.right.Visible = gridMode
	refs.materials.Visible = sub == "materials"
	refs.history.Visible = sub == "history"
	refs.categories.Visible = sub == "hammers"
	refs.progress.Visible = sub == "collection"
	if gridMode then
		refreshLeft(profile)
		local list = if sub == "collection" then visibleKinds() else visibleHammers(profile)
		refs.firstKind = if list[1] then list[1].template else "rusty"
		fillGrid(list, profile)
		refreshDetails(profile)
	elseif sub == "materials" then
		refreshMaterials(profile)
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
	Forge.turn(detailShown, visible, t, 0.6, 0.6)
end

return Inventory
