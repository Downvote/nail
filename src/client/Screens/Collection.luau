--!strict
-- The Hammers tab. On the left, the collection: every hammer you own, then a
-- dark "???" card for each kind you have never found. The chest shop and the
-- Sell Hammers view (the auto-sell switch, and selling a whole rarity) each
-- swap in for the grid. On the right, the selected hammer's details: a big
-- glowing preview, its attributes, EQUIP HAMMER and Sell.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local Format = require(Shared.Logic.Format)
local Selling = require(Shared.Logic.Selling)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Actions = require(Client.Actions)
local Sounds = require(Client.Sounds)

type HammerData = Types.HammerData
type RarityDef = Types.RarityDef

local C = Forge.C

local CARD_ASPECT = 0.74 -- grid card width / height
local PREVIEW_W, PREVIEW_H = 0.9, 0.4 -- the card's preview, as a share of the card
local PREVIEW_ASPECT = CARD_ASPECT * PREVIEW_W / PREVIEW_H
local DETAIL_ASPECT = 1.6
local GOOD = Color3.fromHex("#9BE07A")
local BAD = Color3.fromHex("#FF8A6A")

type Sort = "Power" | "Rarity" | "Newest"
local SORTS: { Sort } = { "Power", "Rarity", "Newest" }

type AttributeRow = { icon: Frame, label: TextLabel, value: TextLabel }
type ChestRow = { owned: TextLabel, setOpen: (boolean) -> (), setBuy: (boolean) -> () }
type SellRow = {
	count: TextLabel,
	coins: TextLabel,
	button: TextButton,
	setSell: (boolean) -> (),
}

-- What the left panel shows: the owned grid, the chest shop, or selling.
type View = "hammers" | "chests" | "sell"

local Collection = {}

local refs: { [string]: any } = {}
local page: Frame? = nil
local sortBy: Sort = "Power"
local selected: string? = nil
local scrapArmed: string? = nil
local cardShown: { [string]: Forge.Shown } = {} -- previews kept per hammer id
local cards: { [string]: Frame } = {} -- the grid's cards by hammer id
local dirty = true -- the grid is out of date (it's only rebuilt while on screen)
local showSelected: () -> () -- defined with the details card below
local lockedShown: { [string]: Forge.Shown } = {} -- silhouettes per template id
local detailShown: Forge.Shown? = nil
local attributeRows: { AttributeRow } = {}
local chestRows: { [string]: ChestRow } = {}
local sellRows: { [string]: SellRow } = {} -- by rarity id
local refreshSell: () -> () -- defined with the other refreshers below
local view: View = "hammers"
local bulkArmed: string? = nil -- the rarity whose SELL is waiting for "Sure?"
local bulkToken = 0
-- The auto-sell switch shows a click at once; this guess stands until the
-- server's profile agrees, or for a few seconds if no answer comes.
local autoSellGuess: boolean? = nil
local guessToken = 0

---------------------------------------------------------------------------
-- Sorting
---------------------------------------------------------------------------
local function serial(hammer: HammerData): number
	return tonumber(string.match(hammer.id, "%d+") or "") or 0
end

local function sorted(list: { HammerData }): { HammerData }
	local out = table.clone(list)
	if sortBy == "Power" then
		table.sort(out, function(a, b)
			local pa, pb = Hammers.stats(a).power, Hammers.stats(b).power
			if pa ~= pb then
				return pa > pb
			end
			return Hammers.compare(a, b)
		end)
	elseif sortBy == "Newest" then
		table.sort(out, function(a, b)
			return serial(a) > serial(b)
		end)
	else
		table.sort(out, Hammers.compare)
	end
	return out
end

local function chestOddsRich(chestId: string): string
	local chest = Config.CHEST_BY_ID[chestId]
	local total = 0
	for _, w in chest.rarityWeights do
		total += w
	end
	local parts = {}
	for _, rarity in Config.RARITIES do
		local w = chest.rarityWeights[rarity.id]
		if w then
			table.insert(
				parts,
				`<font color="{rarity.color}">{rarity.id} {Format.percent(w / total)}</font>`
			)
		end
	end
	local mutate = chest.mutationChances[1] or 0
	table.insert(parts, `<font color="#9DFFF0">Mutation {Format.percent(mutate)}</font>`)
	return table.concat(parts, "  ·  ")
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
local function scrollList(parent: GuiObject, visible: boolean): ScrollingFrame
	return UI.new("ScrollingFrame", {
		Position = UDim2.fromScale(0.03, 0.22),
		Size = UDim2.fromScale(0.94, 0.755),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6,
		ScrollBarImageColor3 = C.line,
		Visible = visible,
		Parent = parent,
	})
end

-- Shows one of the three views. The Sell and Chests buttons open theirs, and
-- read "Hammers" (back to the grid) while it's open.
local function setView(target: View)
	view = target
	refs.grid.Visible = target == "hammers"
	refs.chests.Visible = target == "chests"
	refs.sell.Visible = target == "sell"
	refs.rowTitle.Text = if target == "chests"
		then "Chest Shop"
		elseif target == "sell" then "Sell Hammers"
		else "Owned Hammers"
	refs.rack.Visible = target ~= "chests"
	refs.sortButton.Visible = target == "hammers"
	refs.chestsButton.Text = if target == "chests" then "Hammers" else "Chests"
	Forge.buttonIcon(refs.chestsButton, if target == "chests" then "hammer" else "chest")
	refs.sellButton.Text = if target == "sell" then "Hammers" else "Sell"
	if target == "sell" then
		Forge.buttonIcon(refs.sellButton, "hammer")
	else
		Forge.buttonIcon(refs.sellButton, Forge.COIN, { natural = true })
	end
	if bulkArmed then
		bulkArmed = nil
		refreshSell()
	end
end

local function buildChestShop(list: ScrollingFrame)
	UI.new("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 8),
		Parent = list,
	})
	-- Rows are sized in pixels from the list's width (an aspect constraint on
	-- a zero-height row would collapse it).
	local rows: { Frame } = {}
	local function sizeRows()
		local width = math.max(0, list.AbsoluteSize.X - 12)
		for _, row in rows do
			row.Size = UDim2.new(1, -12, 0, math.floor(width / 5.4))
		end
	end
	list:GetPropertyChangedSignal("AbsoluteSize"):Connect(sizeRows)

	for _, chest in Config.CHESTS do
		local color = UI.hex(chest.color)
		local row = Forge.card({
			Name = chest.id,
			Size = UDim2.new(1, -12, 0, 70),
			LayoutOrder = chest.order,
			Parent = list,
		})
		table.insert(rows, row)
		local box = UI.new("Frame", {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.02, 0.5),
			Size = UDim2.fromScale(0.78, 0.78),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			BackgroundColor3 = color:Lerp(C.ink, 0.5),
			Parent = row,
		}, { UI.cornerPx(8), UI.stroke(color, 2, 0.1) })
		Forge.icon("chest", {
			Position = UDim2.fromScale(0.12, 0.12),
			Size = UDim2.fromScale(0.76, 0.76),
			Color = C.cream,
			Accent = color,
			Parent = box,
		})
		Forge.text({
			Position = UDim2.fromScale(0.16, 0.1),
			Size = UDim2.fromScale(0.4, 0.4),
			TextColor3 = color,
			Text = chest.name,
			Parent = row,
		})
		Forge.text({
			Position = UDim2.fromScale(0.16, 0.56),
			Size = UDim2.fromScale(0.52, 0.3),
			FontFace = Forge.Fonts.light,
			TextColor3 = C.muted,
			TextStrokeTransparency = 1,
			RichText = true,
			Text = chestOddsRich(chest.id),
			Parent = row,
		})
		local owned = Forge.text({
			Position = UDim2.fromScale(0.57, 0.12),
			Size = UDim2.fromScale(0.11, 0.4),
			TextXAlignment = Enum.TextXAlignment.Center,
			Text = "x0",
			Parent = row,
		})
		local _, setOpen = Forge.button(
			{
				Position = UDim2.fromScale(0.695, 0.18),
				Size = UDim2.fromScale(0.135, 0.64),
				Text = "OPEN",
				Parent = row,
			},
			"green",
			function()
				Actions.openChest(chest.id)
			end
		)
		local buy, setBuy = Forge.button(
			{
				Position = UDim2.fromScale(0.845, 0.18),
				Size = UDim2.fromScale(0.14, 0.64),
				Text = Format.number(chest.price),
				Parent = row,
			},
			"gold",
			function()
				Actions.buyChest(chest.id)
			end
		)
		Forge.buttonIcon(buy, Forge.COIN, { natural = true })
		chestRows[chest.id] = { owned = owned, setOpen = setOpen, setBuy = setBuy }
	end
	sizeRows()
end

local function shownAutoSell(profile: Types.Profile): boolean
	return if autoSellGuess ~= nil then autoSellGuess else profile.autoSell
end

local function toggleAutoSell()
	local profile = State.profile
	if not profile then
		return
	end
	local on = not shownAutoSell(profile)
	autoSellGuess = on
	guessToken += 1
	local mine = guessToken
	refreshSell()
	Actions.setAutoSell(on)
	task.delay(3, function()
		if guessToken == mine and autoSellGuess ~= nil then
			autoSellGuess = nil -- no answer (refused?): show the profile's setting
			refreshSell()
		end
	end)
end

-- Sells a rarity's plain, unequipped hammers. Rare and up ask twice.
local function sellRarity(rarity: RarityDef)
	local profile = State.profile
	if not profile or #Selling.planRarity(profile, rarity.id).ids == 0 then
		return
	end
	if rarity.order >= Config.SELL_CONFIRM_ORDER and bulkArmed ~= rarity.id then
		bulkArmed = rarity.id
		bulkToken += 1
		local mine = bulkToken
		refreshSell()
		task.delay(2.5, function()
			if bulkToken == mine and bulkArmed == rarity.id then
				bulkArmed = nil
				refreshSell()
			end
		end)
		return
	end
	bulkArmed = nil
	refreshSell()
	Actions.sellRarity(rarity.id)
end

-- A row's square icon box, like the chest shop's.
local function iconBox(row: Frame, color: Color3, icon: string, iconColors: { [string]: any })
	local box = UI.new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.02, 0.5),
		Size = UDim2.fromScale(0.76, 0.76),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = color:Lerp(C.ink, 0.5),
		Parent = row,
	}, { UI.cornerPx(8), UI.stroke(color, 2, 0.1) })
	local props: { [string]: any } = {
		Position = UDim2.fromScale(0.12, 0.12),
		Size = UDim2.fromScale(0.76, 0.76),
		Parent = box,
	}
	for key, value in iconColors do
		props[key] = value
	end
	Forge.icon(icon, props)
end

-- The Sell Hammers view: the auto-sell switch, a row per rarity with what
-- selling it would take, and a reminder of what is never bulk-sold.
local function buildSellView(list: ScrollingFrame)
	UI.new("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 8),
		Parent = list,
	})
	-- Sized in pixels from the list's width, as in the chest shop: width / ratio.
	local sized: { { frame: GuiObject, ratio: number } } = {}
	local function sizeRows()
		local width = math.max(0, list.AbsoluteSize.X - 12)
		for _, entry in sized do
			entry.frame.Size = UDim2.new(1, -12, 0, math.floor(width / entry.ratio))
		end
	end
	list:GetPropertyChangedSignal("AbsoluteSize"):Connect(sizeRows)

	local auto = Forge.card({
		Name = "AutoSell",
		Size = UDim2.new(1, -12, 0, 90),
		LayoutOrder = 0,
		Parent = list,
	})
	table.insert(sized, { frame = auto, ratio = 6.4 })
	iconBox(auto, C.gold, Forge.COIN, {})
	Forge.text({
		Position = UDim2.fromScale(0.165, 0.12),
		Size = UDim2.fromScale(0.54, 0.38),
		Text = "Auto-sell duplicates",
		Parent = auto,
	})
	local explain = Forge.text({
		Position = UDim2.fromScale(0.165, 0.54),
		Size = UDim2.fromScale(0.56, 0.36),
		FontFace = Forge.Fonts.light,
		TextColor3 = C.muted,
		TextStrokeTransparency = 1,
		TextWrapped = true,
		Text = "New copies of hammers you own are sold at once. Mutated hammers are always kept.",
		Parent = auto,
	})
	UI.textLimit(18, 8).Parent = explain
	-- the switch: a green ON or a dark OFF in the same place
	local on = Forge.button({
		Position = UDim2.fromScale(0.75, 0.22),
		Size = UDim2.fromScale(0.22, 0.56),
		Text = "ON",
		Parent = auto,
	}, "green", toggleAutoSell)
	Forge.buttonIcon(on, "check")
	local off = Forge.button({
		Position = UDim2.fromScale(0.75, 0.22),
		Size = UDim2.fromScale(0.22, 0.56),
		Text = "OFF",
		Visible = false,
		Parent = auto,
	}, "dark", toggleAutoSell)
	refs.autoOn = on
	refs.autoOff = off

	for _, rarity in Config.RARITIES do
		local color = UI.hex(rarity.color)
		local row = Forge.card({
			Name = rarity.id,
			Size = UDim2.new(1, -12, 0, 70),
			LayoutOrder = rarity.order,
			Parent = list,
		})
		table.insert(sized, { frame = row, ratio = 9 })
		iconBox(row, color, "hammer", { Color = C.cream, Accent = color })
		Forge.text({
			Position = UDim2.fromScale(0.13, 0.1),
			Size = UDim2.fromScale(0.3, 0.46),
			TextColor3 = color,
			Text = rarity.id,
			Parent = row,
		})
		local count = Forge.text({
			Position = UDim2.fromScale(0.13, 0.58),
			Size = UDim2.fromScale(0.3, 0.3),
			FontFace = Forge.Fonts.body,
			TextColor3 = C.muted,
			TextStrokeTransparency = 1,
			Text = "",
			Parent = row,
		})
		local coins = Forge.text({
			Position = UDim2.fromScale(0.43, 0.28),
			Size = UDim2.fromScale(0.26, 0.44),
			TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = C.goldText,
			Text = "",
			Parent = row,
		})
		Forge.textIcon(coins, Forge.COIN, { side = "after", natural = true })
		local button, setSell = Forge.button(
			{
				Position = UDim2.fromScale(0.72, 0.16),
				Size = UDim2.fromScale(0.26, 0.68),
				Text = "SELL",
				Parent = row,
			},
			"gold",
			function()
				sellRarity(rarity)
			end
		)
		sellRows[rarity.id] = { count = count, coins = coins, button = button, setSell = setSell }
	end

	local footer = Forge.text({
		Name = "Footer",
		Size = UDim2.new(1, -12, 0, 24),
		LayoutOrder = #Config.RARITIES + 1,
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.light,
		TextColor3 = C.dim,
		TextStrokeTransparency = 1,
		Text = "Your equipped hammer and mutated hammers are never bulk-sold.",
		Parent = list,
	})
	UI.textLimit(18, 8).Parent = footer
	table.insert(sized, { frame = footer, ratio = 26 })
	sizeRows()
end

local function buildCollection(parent: Frame)
	local panel = Forge.panel({ Size = UDim2.fromScale(0.6, 1), Parent = parent })
	local _, right = Forge.header(panel, {
		title = "Hammer Collection",
		icon = "hammer",
		onBack = function()
			State.setTab("work")
		end,
	})
	refs.count = Forge.text({
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Right,
		RichText = true,
		Text = "",
		Parent = right,
	})

	-- "Owned Hammers" 12/100 ... [Sell] [Chests] [Sort: Power v]
	local row = UI.new("Frame", {
		Position = UDim2.fromScale(0.03, 0.135),
		Size = UDim2.fromScale(0.94, 0.065),
		BackgroundTransparency = 1,
		Parent = panel,
	})
	refs.rowTitle = Forge.text({
		Position = UDim2.fromScale(0, 0.1),
		Size = UDim2.fromScale(0.25, 0.8),
		Text = "Owned Hammers",
		Parent = row,
	})
	refs.rack = Forge.text({
		Position = UDim2.fromScale(0.26, 0.25),
		Size = UDim2.fromScale(0.09, 0.55),
		FontFace = Forge.Fonts.body,
		TextColor3 = C.dim,
		TextStrokeTransparency = 1,
		Text = "",
		Parent = row,
	})
	local sellButton = Forge.button(
		{
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(0.53, 0),
			Size = UDim2.fromScale(0.17, 1),
			Text = "Sell",
			Parent = row,
		},
		"dark",
		function()
			setView(if view == "sell" then "hammers" else "sell")
		end
	)
	Forge.buttonIcon(sellButton, Forge.COIN, { natural = true })
	refs.sellButton = sellButton
	local chestsButton = Forge.button(
		{
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(0.715, 0),
			Size = UDim2.fromScale(0.17, 1),
			Text = "Chests",
			Parent = row,
		},
		"gold",
		function()
			setView(if view == "chests" then "hammers" else "chests")
		end
	)
	Forge.buttonIcon(chestsButton, "chest")
	refs.chestsButton = chestsButton
	-- unopened chests
	local badge = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.97, 0.08),
		Size = UDim2.fromScale(0.62, 0.62),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = C.red,
		Visible = false,
		ZIndex = 3,
		Parent = chestsButton,
	}, { UI.corner(1), UI.stroke(C.ink, 1.5, 0.2) })
	refs.chestBadge = badge
	refs.chestBadgeText = Forge.text({
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.body,
		Text = "",
		ZIndex = 4,
		Parent = badge,
	})
	refs.sortButton = Forge.button(
		{
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.fromScale(0.27, 1),
			Text = "Sort: Power",
			Parent = row,
		},
		"dark",
		function()
			local index = table.find(SORTS, sortBy) or 1
			sortBy = SORTS[index % #SORTS + 1]
			Collection.refresh()
		end
	)
	Forge.buttonIcon(refs.sortButton, "down", { side = "after" })

	local grid = scrollList(panel, true)
	UI.new(
		"UIPadding",
		{ PaddingTop = UDim.new(0, 3), PaddingLeft = UDim.new(0, 3), Parent = grid }
	)
	local layout = UI.new("UIGridLayout", {
		CellPadding = UDim2.fromOffset(10, 10),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = grid,
	}) :: UIGridLayout
	Forge.fitGrid(grid, layout, 4, CARD_ASPECT, 10)
	refs.grid = grid

	local chests = scrollList(panel, false)
	buildChestShop(chests)
	refs.chests = chests

	local sell = scrollList(panel, false)
	buildSellView(sell)
	refs.sell = sell
end

local function buildDetails(parent: Frame)
	local panel = Forge.panel({
		Position = UDim2.fromScale(0.62, 0),
		Size = UDim2.fromScale(0.38, 1),
		Parent = parent,
	})
	local _, right = Forge.header(panel, { title = "Details", icon = "search" })
	refs.badge = Forge.badge({
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromScale(0.7, 0.9),
		Text = "",
		Parent = right,
	}, C.gold)

	local body = UI.new("Frame", {
		Position = UDim2.fromScale(0, 0.11),
		Size = UDim2.fromScale(1, 0.89),
		BackgroundTransparency = 1,
		Parent = panel,
	})
	refs.detailBody = body
	local function y(v: number): number -- panel-relative heights into the body
		return (v - 0.11) / 0.89
	end
	local function h(v: number): number
		return v / 0.89
	end

	local stage = UI.new("Frame", {
		Position = UDim2.fromScale(0.05, y(0.125)),
		Size = UDim2.fromScale(0.9, h(0.27)),
		BackgroundTransparency = 1,
		Parent = body,
	})
	refs.stage = stage
	refs.glow = Forge.glow(stage, C.gold)

	refs.name = Forge.text({
		Position = UDim2.fromScale(0.05, y(0.41)),
		Size = UDim2.fromScale(0.9, h(0.06)),
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "",
		Parent = body,
	})
	refs.description = Forge.text({
		Position = UDim2.fromScale(0.08, y(0.475)),
		Size = UDim2.fromScale(0.84, h(0.07)),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.light,
		TextColor3 = C.muted,
		TextStrokeTransparency = 1,
		TextWrapped = true,
		Text = "",
		Parent = body,
	})
	UI.textLimit(17, 8).Parent = refs.description
	refs.mutations = Forge.text({
		Position = UDim2.fromScale(0.05, y(0.55)),
		Size = UDim2.fromScale(0.9, h(0.035)),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.body,
		RichText = true,
		Text = "",
		Parent = body,
	})

	Forge.text({
		Position = UDim2.fromScale(0.06, y(0.598)),
		Size = UDim2.fromScale(0.5, h(0.04)),
		TextColor3 = C.goldLight,
		Text = "Attributes",
		Parent = body,
	})
	UI.new("Frame", { -- the rule under the heading
		Position = UDim2.fromScale(0.06, y(0.64)),
		Size = UDim2.new(0.88, 0, 0, 1),
		BackgroundColor3 = C.line,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		Parent = body,
	})
	local list = UI.new("Frame", {
		Position = UDim2.fromScale(0.05, y(0.645)),
		Size = UDim2.fromScale(0.9, h(0.225)),
		BackgroundTransparency = 1,
		Parent = body,
	}, {
		UI.new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	for i = 1, 6 do
		local row = UI.new("Frame", {
			Size = UDim2.fromScale(1, 1 / 6),
			BackgroundTransparency = 1,
			LayoutOrder = i,
			Parent = list,
		})
		table.insert(attributeRows, {
			icon = Forge.icon("impact", {
				Position = UDim2.fromScale(0.02, 0.15),
				Size = UDim2.fromScale(0.09, 0.7),
				Parent = row,
			}),
			label = Forge.text({
				Position = UDim2.fromScale(0.13, 0.18),
				Size = UDim2.fromScale(0.55, 0.64),
				FontFace = Forge.Fonts.body,
				TextStrokeTransparency = 1,
				Text = "",
				Parent = row,
			}),
			value = Forge.text({
				Position = UDim2.fromScale(0.62, 0.15),
				Size = UDim2.fromScale(0.35, 0.7),
				TextXAlignment = Enum.TextXAlignment.Right,
				Text = "",
				Parent = row,
			}),
		})
	end

	local equip, setEquip = Forge.button(
		{
			Position = UDim2.fromScale(0.05, y(0.89)),
			Size = UDim2.fromScale(0.6, h(0.085)),
			Text = "EQUIP HAMMER",
			Parent = body,
		},
		"gold",
		function()
			if selected then
				Actions.equip(selected)
			end
		end
	)
	refs.equip = equip
	refs.setEquip = setEquip
	local scrap, setScrap = Forge.button(
		{
			Position = UDim2.fromScale(0.67, y(0.89)),
			Size = UDim2.fromScale(0.28, h(0.085)),
			Text = "Sell",
			Parent = body,
		},
		"dark",
		function()
			local id = selected
			local profile = State.profile
			if not id or not profile then
				return
			end
			for _, hammer in profile.hammers do
				if hammer.id == id then
					-- Rare-and-up or mutated hammers need a second click.
					local precious = Hammers.rarityOrder(hammer) >= Config.SELL_CONFIRM_ORDER
						or #hammer.mutations > 0
					if precious and scrapArmed ~= id then
						scrapArmed = id
						showSelected()
						task.delay(2.5, function()
							if scrapArmed == id then
								scrapArmed = nil
								showSelected()
							end
						end)
						return
					end
					scrapArmed = nil
					selected = nil
					Actions.scrap(id)
					return
				end
			end
		end
	)
	refs.scrap = scrap
	refs.setScrap = setScrap
end

function Collection.build(parent: Frame)
	page = parent
	buildCollection(parent)
	buildDetails(parent)
end

---------------------------------------------------------------------------
-- Cards
---------------------------------------------------------------------------
local function choose(id: string)
	if selected ~= id then
		Sounds.play("click", 1.5)
		local before = selected and cards[selected]
		if before then
			Forge.select(before, false)
		end
		selected = id
		scrapArmed = nil
		local card = cards[id]
		if card then
			Forge.select(card, true)
		end
		showSelected()
	end
end

local function cardButton(card: Frame, onClick: () -> ())
	local hit = UI.new("TextButton", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		Parent = card,
	}) :: TextButton
	hit.Activated:Connect(onClick)
end

local function previewProps(card: Frame): { [string]: any }
	return {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.165),
		Size = UDim2.fromScale(PREVIEW_W, PREVIEW_H),
		Parent = card,
	}
end

-- A card's rarity line, on a dark band under the hammer.
local function rarityBand(card: Frame, richText: string)
	local band = UI.new("Frame", {
		Name = "RarityBand",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.585),
		Size = UDim2.fromScale(0.8, 0.09),
		BackgroundColor3 = C.cardDeep,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		Parent = card,
	}, { UI.corner(0.5) })
	Forge.text({
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.body,
		RichText = true,
		Text = richText,
		Parent = band,
	})
end

local function ownedCard(hammer: HammerData, order: number, equipped: boolean, isSelected: boolean)
	local template = Hammers.template(hammer)
	local rarity = Config.RARITY_BY_ID[template.rarity]
	local card = Forge.card({ Name = hammer.id, LayoutOrder = order, Parent = refs.grid })
	Forge.select(card, isSelected)
	cards[hammer.id] = card
	cardButton(card, function()
		choose(hammer.id)
	end)

	Forge.text({
		Position = UDim2.fromScale(0.06, 0.035),
		Size = UDim2.fromScale(0.88, 0.12),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.body,
		Text = template.name,
		Parent = card,
	})
	cardShown[hammer.id] =
		Forge.reshow(cardShown[hammer.id], hammer, PREVIEW_ASPECT, previewProps(card))

	local line = if rarity
		then `<font color="{rarity.color}">{string.upper(rarity.id)}</font>`
		else string.upper(template.rarity)
	local first = hammer.mutations[1] and Config.MUTATION_BY_ID[hammer.mutations[1]]
	if first then
		local more = if #hammer.mutations > 1 then ` +{#hammer.mutations - 1}` else ""
		line ..= ` · <font color="{first.color}">{first.name}{more}</font>`
	end
	rarityBand(card, line)
	Forge.text({
		Position = UDim2.fromScale(0.05, 0.68),
		Size = UDim2.fromScale(0.9, 0.08),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.light,
		TextStrokeTransparency = 1,
		Text = `{string.format("%.1fx", Hammers.stats(hammer).power)} Power`,
		Parent = card,
	})
	-- the hammer's status; EQUIP HAMMER in the details pane equips it
	local equipButton = Forge.button(
		{
			Position = UDim2.fromScale(0.08, 0.8),
			Size = UDim2.fromScale(0.84, 0.15),
			Text = if equipped then "Equipped" else "Owned",
			ZIndex = 2,
			Parent = card,
		},
		if equipped then "green" else "muted",
		function()
			choose(hammer.id)
		end
	)
	if equipped then
		Forge.buttonIcon(equipButton, "check")
	end
end

local function lockedCard(templateId: string, order: number)
	local card = Forge.card({
		Name = `locked_{templateId}`,
		LayoutOrder = order,
		BackgroundTransparency = 0.3,
		Parent = refs.grid,
	})
	Forge.text({
		Position = UDim2.fromScale(0.06, 0.035),
		Size = UDim2.fromScale(0.88, 0.12),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = C.dim,
		Text = "???",
		Parent = card,
	})
	local stand: HammerData = { id = `locked_{templateId}`, template = templateId, mutations = {} }
	local shown = Forge.reshow(lockedShown[templateId], stand, PREVIEW_ASPECT, previewProps(card))
	shown.viewport.ImageColor3 = Color3.new(0, 0, 0)
	shown.viewport.ImageTransparency = 0.3
	lockedShown[templateId] = shown
	-- as in the mockup: LOCKED where the rarity goes, ??? where the power goes
	rarityBand(card, `<font color="#{C.dim:ToHex()}">LOCKED</font>`)
	Forge.text({
		Position = UDim2.fromScale(0.05, 0.68),
		Size = UDim2.fromScale(0.9, 0.08),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.body,
		TextColor3 = C.dim,
		TextStrokeTransparency = 1,
		Text = "???",
		Parent = card,
	})
end

---------------------------------------------------------------------------
-- Refreshing
---------------------------------------------------------------------------
local function refreshChests()
	local profile = State.profile
	local unopened = 0
	for _, chest in Config.CHESTS do
		local row = chestRows[chest.id]
		local count = if profile then profile.chests[chest.id] or 0 else 0
		unopened += count
		row.owned.Text = `x{count}`
		row.setOpen(count > 0)
		row.setBuy(State.coins >= chest.price)
	end
	refs.chestBadge.Visible = unopened > 0
	refs.chestBadgeText.Text = if unopened > 99 then "99+" else tostring(unopened)
end

-- The Sell Hammers view: the switch, and what each rarity would sell.
refreshSell = function()
	local profile = State.profile
	if not profile or not refs.sell then
		return
	end
	if autoSellGuess ~= nil and profile.autoSell == autoSellGuess then
		autoSellGuess = nil -- the server agrees
	end
	local on = shownAutoSell(profile)
	refs.autoOn.Visible = on
	refs.autoOff.Visible = not on
	for _, rarity in Config.RARITIES do
		local row = sellRows[rarity.id]
		local plan = Selling.planRarity(profile, rarity.id)
		local count = #plan.ids
		if count == 0 and bulkArmed == rarity.id then
			bulkArmed = nil
		end
		local value = Format.number(plan.total)
		row.count.Text = if count == 0
			then "None to sell"
			elseif count == 1 then "1 hammer"
			else `{count} hammers`
		row.coins.Text = if count == 0 then "" else `+{value}`
		row.button.Text = if bulkArmed == rarity.id then `Sure? +{value}` else "SELL"
		row.setSell(count > 0)
	end
end

local function refreshDetails(hammer: HammerData?)
	refs.detailBody.Visible = hammer ~= nil
	refs.badge.Visible = hammer ~= nil
	local profile = State.profile
	if not hammer or not profile then
		return
	end
	local template = Hammers.template(hammer)
	local color = Forge.rarityColor(template.rarity)
	local badge: TextLabel = refs.badge
	badge.Text = string.upper(template.rarity)
	Forge.styleBadge(badge, color)
	for _, disc in refs.glow :: { Frame } do
		disc.BackgroundColor3 = color
	end
	detailShown = Forge.reshow(detailShown, hammer, DETAIL_ASPECT, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
		Parent = refs.stage,
	})

	refs.name.Text = template.name
	refs.description.Text = template.description
	refs.mutations.Text = if #hammer.mutations > 0
		then Forge.mutationsRich(hammer)
		else `<font color="#AE9A9D">No mutations</font>`
	for i, attribute in Forge.attributes(Hammers.stats(hammer)) do
		local row = attributeRows[i]
		Forge.setIcon(row.icon, attribute.icon)
		row.label.Text = attribute.label
		row.value.Text = attribute.value
		row.value.TextColor3 = if attribute.mult > 1.001
			then GOOD
			elseif attribute.mult < 0.999 then BAD
			else C.cream
	end

	local isEquipped = hammer.id == profile.equipped
	refs.equip.Text = if isEquipped then "EQUIPPED" else "EQUIP HAMMER"
	Forge.buttonIcon(refs.equip, if isEquipped then "check" else nil)
	refs.setEquip(not isEquipped)
	if isEquipped then
		refs.scrap.Text = "Sell"
		refs.setScrap(false)
	else
		local value = Format.number(Hammers.scrapValue(hammer))
		refs.scrap.Text = if scrapArmed == hammer.id then `Sure? +{value}` else `Sell +{value}`
		refs.setScrap(true)
	end
end

showSelected = function()
	local profile = State.profile
	local hammer: HammerData? = nil
	if profile then
		for _, h in profile.hammers do
			if h.id == selected then
				hammer = h
			end
		end
	end
	refreshDetails(hammer)
end

local function rebuild()
	local profile = State.profile
	if not profile or not refs.grid then
		return
	end
	dirty = false
	table.clear(cards)
	-- Keep the cached previews out of the cards about to be destroyed.
	for _, shown in cardShown do
		shown.viewport.Parent = nil
	end
	for _, shown in lockedShown do
		shown.viewport.Parent = nil
	end
	for _, child in refs.grid:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	local owned: { [string]: boolean } = {}
	for _, hammer in profile.hammers do
		owned[hammer.id] = true
	end
	-- Kinds ever found count, even once sold; only kinds never found get a
	-- "???" card (a found kind you no longer own gets none).
	local kinds = profile.found
	if not selected or not owned[selected] then
		selected = profile.equipped
	end

	local list = sorted(profile.hammers)
	local current: HammerData? = nil
	for i, hammer in list do
		ownedCard(hammer, i, hammer.id == profile.equipped, hammer.id == selected)
		if hammer.id == selected then
			current = hammer
		end
	end
	local found = 0
	for i, template in Config.HAMMERS do
		if kinds[template.id] then
			found += 1
		else
			lockedCard(template.id, #list + i)
		end
	end

	-- Drop previews of hammers that are gone, and silhouettes now found.
	for id, shown in cardShown do
		if not owned[id] then
			shown.viewport:Destroy()
			cardShown[id] = nil
		end
	end
	for id, shown in lockedShown do
		if kinds[id] then
			shown.viewport:Destroy()
			lockedShown[id] = nil
		end
	end

	refs.count.Text = `{found} / {#Config.HAMMERS}`
	Forge.textIcon(refs.count, "star", { side = "after", natural = true })
	refs.rack.Text = `{#profile.hammers}/{Config.MAX_HAMMERS}`
	refs.sortButton.Text = `Sort: {sortBy}`
	refreshChests()
	refreshSell()
	refreshDetails(current)
end

-- Rebuilding ~100 cards is not free, so while the tab is hidden (say, in a
-- run, when every finished nail pushes the profile) it just marks the grid
-- out of date and rebuilds when the tab opens.
function Collection.refresh()
	if page and page.Visible then
		rebuild()
	else
		dirty = true
		if refs.grid then
			refreshChests()
		end
	end
end

-- Coins changed: only the chest shop's buy buttons care.
function Collection.refreshCoins()
	if refs.grid then
		refreshChests()
	end
end

function Collection.opened()
	setView("hammers")
	if dirty then
		rebuild() -- the page isn't visible yet, so rebuild directly
	end
end

function Collection.openChests()
	setView("chests")
end

function Collection.frame(t: number)
	Forge.turn(detailShown, page ~= nil and page.Visible, t, 0.6, 0.6)
end

return Collection
