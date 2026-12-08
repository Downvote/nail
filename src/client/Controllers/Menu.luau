--!strict
-- Everything outside a run: the main panel, the run summary, the chest shop
-- and chest opening reveal, and the hammer rack (equip / scrap).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local Materials = require(Shared.Logic.Materials)
local Format = require(Shared.Logic.Format)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Actions = require(Client.Actions)
local Sounds = require(Client.Sounds)
local HammerModel = require(Client.HammerModel)

type HammerData = Types.HammerData
type Profile = Types.Profile
type ChestReveal = Types.ChestReveal

-- A 3D hammer preview on screen, and the hammer and model it shows.
type Shown = { key: string, viewport: ViewportFrame, preview: HammerModel.Preview }

local STAT_LABELS: { { key: string, label: string } } = {
	{ key = "power", label = "Power" },
	{ key = "size", label = "Size" },
	{ key = "speed", label = "Swing speed" },
	{ key = "combo", label = "Combo" },
	{ key = "stability", label = "Stability" },
	{ key = "coins", label = "Coins" },
}

local Menu = {}

local gui: ScreenGui
local mainPanel: Frame
local summaryPanel: Frame
local chestsPanel: Frame
local hammersPanel: Frame
local revealOverlay: Frame
local refs: { [string]: any } = {}
local chestRows: { [string]: { owned: TextLabel, setOpen: (boolean) -> (), setBuy: (boolean) -> () } } =
	{}
local selectedHammer: string? = nil
local scrapArmed: string? = nil
local revealQueue: { ChestReveal } = {}
local revealing = false

-- 3D previews. Rack previews are kept per hammer id, so reselecting a card
-- does not rebuild every model; the three larger ones turn slowly.
local rackShown: { [string]: Shown } = {}
local mainShown: Shown? = nil
local detailShown: Shown? = nil
local revealShown: Shown? = nil

---------------------------------------------------------------------------
-- Small builders
---------------------------------------------------------------------------
local function rarityColor(rarityId: string): Color3
	local rarity = Config.RARITY_BY_ID[rarityId]
	return if rarity then UI.hex(rarity.color) else UI.Colors.muted
end

-- Changes when the hammer or anything its model depends on changes.
local function shownKey(hammer: HammerData): string
	local size = Hammers.effectiveSize(Hammers.stats(hammer))
	return hammer.id .. "#" .. HammerModel.key(hammer.template, hammer.mutations, size)
end

-- A ViewportFrame showing `hammer`, held to `aspect` (width / height) so the
-- framing always fits.
local function showHammer(hammer: HammerData, aspect: number, props: { [string]: any }): Shown
	local viewport, preview = HammerModel.preview(hammer, aspect)
	viewport.Name = "Preview"
	UI.new("UIAspectRatioConstraint", { AspectRatio = aspect, Parent = viewport })
	for key, value in props do
		(viewport :: any)[key] = value
	end
	return { key = shownKey(hammer), viewport = viewport, preview = preview }
end

-- Keeps `current` if it still shows `hammer`, else replaces it.
local function reshow(
	current: Shown?,
	hammer: HammerData,
	aspect: number,
	props: { [string]: any }
): Shown
	if current and current.key == shownKey(hammer) then
		return current
	end
	if current then
		current.viewport:Destroy()
	end
	return showHammer(hammer, aspect, props)
end

local function panel(name: string, size: UDim2, maxSize: Vector2): Frame
	return UI.new("Frame", {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = size,
		BackgroundColor3 = UI.Colors.panel,
		BackgroundTransparency = 0.04,
		Visible = false,
		Parent = gui,
	}, {
		UI.corner(0.05),
		UI.stroke(Color3.new(0, 0, 0), 3, 0.15),
		UI.new("UISizeConstraint", { MaxSize = maxSize }),
	})
end

local function panelTitle(parent: Frame, text: string): TextLabel
	return UI.label({
		Name = "Title",
		Position = UDim2.fromScale(0.04, 0.025),
		Size = UDim2.fromScale(0.7, 0.085),
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = UI.Fonts.title,
		TextColor3 = UI.Colors.gold,
		TextStrokeTransparency = 0.3,
		Text = text,
		Parent = parent,
	})
end

local function closeButton(parent: Frame, onClose: () -> ())
	local button = UI.button({
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.97, 0.025),
		Size = UDim2.fromScale(0.085, 0.085),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = Color3.fromHex("#B23A3A"),
		Text = "X",
		Parent = parent,
	}, onClose)
	return button
end

local function hammerSummary(hammer: HammerData): string
	local s = Hammers.stats(hammer)
	return `PWR {Format.mult(s.power)}  ·  SIZE {Format.mult(s.size)}  ·  SPD {Format.mult(
		s.speed
	)}  ·  COMBO {Format.mult(s.combo)}`
end

local function mutationsRich(hammer: HammerData): string
	if #hammer.mutations == 0 then
		return "No mutations"
	end
	local parts = {}
	for _, id in hammer.mutations do
		local mutation = Config.MUTATION_BY_ID[id]
		if mutation then
			table.insert(parts, `<font color="{mutation.color}">{mutation.name}</font>`)
		end
	end
	return table.concat(parts, "  ")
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
-- Main panel
---------------------------------------------------------------------------
local function buildMain()
	mainPanel = UI.new("Frame", {
		Name = "Main",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.04, 0.52),
		Size = UDim2.fromScale(0.3, 0.76),
		BackgroundColor3 = UI.Colors.panel,
		BackgroundTransparency = 0.08,
		Parent = gui,
	}, {
		UI.corner(0.06),
		UI.stroke(Color3.new(0, 0, 0), 3, 0.2),
		UI.new("UISizeConstraint", { MaxSize = Vector2.new(440, 660) }),
	})
	local inner = UI.new("Frame", {
		Position = UDim2.fromScale(0.06, 0.04),
		Size = UDim2.fromScale(0.88, 0.92),
		BackgroundTransparency = 1,
		Parent = mainPanel,
	})

	UI.label({
		Size = UDim2.fromScale(1, 0.14),
		Font = UI.Fonts.title,
		TextColor3 = UI.Colors.gold,
		TextStrokeTransparency = 0.1,
		Text = "NAIL IT!",
		Parent = inner,
	})
	UI.label({
		Position = UDim2.fromScale(0, 0.14),
		Size = UDim2.fromScale(1, 0.05),
		TextColor3 = UI.Colors.muted,
		Font = UI.Fonts.light,
		Text = "Time the swing. Drive the nail. Don't let it snap.",
		Parent = inner,
	})

	-- Stats
	local stats = UI.new("Frame", {
		Position = UDim2.fromScale(0, 0.22),
		Size = UDim2.fromScale(1, 0.13),
		BackgroundColor3 = UI.Colors.panelLight,
		Parent = inner,
	}, { UI.corner(0.2) })
	local statValues: { TextLabel } = {}
	for i, caption in { "BEST RUN", "FURTHEST", "NAILS" } do
		local x = (i - 1) / 3
		table.insert(
			statValues,
			UI.label({
				Position = UDim2.fromScale(x + 0.02, 0.12),
				Size = UDim2.fromScale(0.3, 0.5),
				Font = UI.Fonts.title,
				Text = "-",
				Parent = stats,
			})
		)
		UI.label({
			Position = UDim2.fromScale(x + 0.02, 0.62),
			Size = UDim2.fromScale(0.3, 0.26),
			TextColor3 = UI.Colors.muted,
			Text = caption,
			Parent = stats,
		})
	end

	-- Equipped hammer card
	local card = UI.new("Frame", {
		Position = UDim2.fromScale(0, 0.38),
		Size = UDim2.fromScale(1, 0.22),
		BackgroundColor3 = UI.Colors.panelLight,
		Parent = inner,
	}, { UI.corner(0.15) })
	local cardStroke = UI.stroke(UI.Colors.muted, 3, 0)
	cardStroke.Parent = card
	UI.label({
		Position = UDim2.fromScale(0.05, 0.06),
		Size = UDim2.fromScale(0.6, 0.18),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = UI.Colors.muted,
		Text = "EQUIPPED",
		Parent = card,
	})
	local cardName = UI.label({
		Position = UDim2.fromScale(0.05, 0.24),
		Size = UDim2.fromScale(0.6, 0.3),
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = UI.Fonts.title,
		Text = "",
		Parent = card,
	})
	local cardMutations = UI.label({
		Position = UDim2.fromScale(0.05, 0.55),
		Size = UDim2.fromScale(0.6, 0.18),
		TextXAlignment = Enum.TextXAlignment.Left,
		RichText = true,
		Text = "",
		Parent = card,
	})
	local cardStats = UI.label({
		Position = UDim2.fromScale(0.05, 0.76),
		Size = UDim2.fromScale(0.6, 0.16),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = UI.Colors.muted,
		Font = UI.Fonts.light,
		Text = "",
		Parent = card,
	})

	local startButton, setStartEnabled = UI.button({
		Name = "Start",
		Position = UDim2.fromScale(0, 0.64),
		Size = UDim2.fromScale(1, 0.16),
		BackgroundColor3 = UI.Colors.green,
		Text = "LOADING...",
		Parent = inner,
	}, Actions.startRun)
	setStartEnabled(false)

	local hammersButton = UI.button({
		Position = UDim2.fromScale(0, 0.84),
		Size = UDim2.fromScale(0.485, 0.14),
		BackgroundColor3 = UI.Colors.blue,
		Text = "HAMMERS",
		Parent = inner,
	}, function()
		Menu.openHammers()
	end)
	local _ = hammersButton
	local chestsButton = UI.button({
		Position = UDim2.fromScale(0.515, 0.84),
		Size = UDim2.fromScale(0.485, 0.14),
		BackgroundColor3 = UI.Colors.orange,
		Text = "CHESTS",
		Parent = inner,
	}, function()
		Menu.openChests()
	end)
	local badge = UI.new("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.95, 0.1),
		Size = UDim2.fromScale(0.5, 0.5),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = UI.Colors.red,
		Font = UI.Fonts.title,
		TextScaled = true,
		TextColor3 = UI.Colors.text,
		Text = "0",
		Visible = false,
		ZIndex = 3,
		Parent = chestsButton,
	}, { UI.corner(1), UI.stroke(Color3.new(0, 0, 0), 2, 0.2) })

	refs.statValues = statValues
	refs.cardName = cardName
	refs.cardMutations = cardMutations
	refs.cardStats = cardStats
	refs.cardStroke = cardStroke
	refs.card = card
	refs.startButton = startButton
	refs.setStartEnabled = setStartEnabled
	refs.chestBadge = badge
end

local function buildCoins()
	local coins = UI.new("Frame", {
		Name = "Coins",
		Position = UDim2.fromScale(0.02, 0.025), -- top-left: the player list owns the top-right
		Size = UDim2.fromScale(0.15, 0.05),
		BackgroundColor3 = UI.Colors.ink,
		BackgroundTransparency = 0.15,
		Parent = gui,
	}, {
		UI.corner(0.5),
		UI.stroke(Color3.new(0, 0, 0), 2, 0.3),
		UI.new("UISizeConstraint", { MaxSize = Vector2.new(260, 54) }),
	})
	UI.new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.05, 0.5),
		Size = UDim2.fromScale(0.7, 0.7),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = UI.Colors.gold,
		Parent = coins,
	}, { UI.corner(1), UI.stroke(Color3.fromHex("#B8860B"), 2, 0) })
	refs.coinsLabel = UI.label({
		Position = UDim2.fromScale(0.3, 0.12),
		Size = UDim2.fromScale(0.64, 0.76),
		TextXAlignment = Enum.TextXAlignment.Right,
		Font = UI.Fonts.title,
		Text = "0",
		Parent = coins,
	})

	refs.notice = UI.label({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.04),
		Size = UDim2.fromScale(0.5, 0.045),
		Font = UI.Fonts.title,
		TextColor3 = UI.Colors.orange,
		TextStrokeTransparency = 0.2,
		TextTransparency = 1,
		ZIndex = 20,
		Parent = gui,
	})
end

local MAIN_ASPECT = 1.2

local function refreshMain()
	local profile = State.profile
	if not profile then
		return
	end
	local values: { TextLabel } = refs.statValues
	values[1].Text = Format.depth(profile.bestDepth)
	values[2].Text = Materials.get(profile.bestMaterial).name
	values[3].Text = Format.number(profile.totalNails)

	local hammer = State.equippedHammer()
	if hammer then
		local template = Hammers.template(hammer)
		local color = rarityColor(template.rarity)
		refs.cardName.Text = template.name
		refs.cardName.TextColor3 = color
		refs.cardStroke.Color = color
		refs.cardMutations.Text =
			`<font color="{Config.RARITY_BY_ID[template.rarity].color}">{template.rarity}</font>  ·  {mutationsRich(
				hammer
			)}`
		refs.cardStats.Text = hammerSummary(hammer)
		mainShown = reshow(mainShown, hammer, MAIN_ASPECT, {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(0.98, 0.5),
			Size = UDim2.fromScale(0.36, 0.92),
			Parent = refs.card,
		})
	end

	refs.startButton.Text = "START"
	refs.setStartEnabled(true)
	local unopened = State.unopenedChests()
	refs.chestBadge.Visible = unopened > 0
	refs.chestBadge.Text = if unopened > 99 then "99+" else tostring(unopened)
end

---------------------------------------------------------------------------
-- Summary
---------------------------------------------------------------------------
local summaryToken = 0

local function foundRowHeight(list: ScrollingFrame): number
	return math.clamp(math.floor((list.AbsoluteSize.X - 12) / 7), 40, 64)
end

local function buildSummary()
	summaryPanel = panel("Summary", UDim2.fromScale(0.4, 0.88), Vector2.new(540, 820))
	refs.summaryHeader = UI.label({
		Position = UDim2.fromScale(0.05, 0.025),
		Size = UDim2.fromScale(0.9, 0.08),
		Font = UI.Fonts.title,
		TextColor3 = UI.Colors.red,
		TextStrokeTransparency = 0.1,
		Text = "SNAPPED!",
		Parent = summaryPanel,
	})
	refs.summaryBest = UI.label({
		Position = UDim2.fromScale(0.05, 0.105),
		Size = UDim2.fromScale(0.9, 0.04),
		Font = UI.Fonts.title,
		TextColor3 = UI.Colors.gold,
		Text = "NEW BEST!",
		Parent = summaryPanel,
	})
	local rows = UI.new("Frame", {
		Position = UDim2.fromScale(0.07, 0.16),
		Size = UDim2.fromScale(0.86, 0.28),
		BackgroundTransparency = 1,
		Parent = summaryPanel,
	}, {
		UI.new("UIListLayout", {
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0.03, 0),
		}),
	})
	local values: { [string]: TextLabel } = {}
	for i, key in { "Depth driven", "Nails driven", "Reached", "Coins earned", "Chests found" } do
		local row = UI.new("Frame", {
			Size = UDim2.fromScale(1, 0.17),
			BackgroundTransparency = 1,
			LayoutOrder = i,
			Parent = rows,
		})
		UI.label({
			Size = UDim2.fromScale(0.45, 1),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = UI.Colors.muted,
			Text = key,
			Parent = row,
		})
		values[key] = UI.label({
			Position = UDim2.fromScale(0.45, 0),
			Size = UDim2.fromScale(0.55, 1),
			TextXAlignment = Enum.TextXAlignment.Right,
			Font = UI.Fonts.title,
			RichText = true,
			Text = "",
			Parent = row,
		})
	end
	refs.summaryValues = values

	-- The run's chests open by themselves; this lists what came out.
	refs.foundTitle = UI.label({
		Position = UDim2.fromScale(0.07, 0.46),
		Size = UDim2.fromScale(0.5, 0.04),
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = UI.Fonts.title,
		TextColor3 = UI.Colors.gold,
		TextStrokeTransparency = 0.3,
		Text = "HAMMERS FOUND",
		Parent = summaryPanel,
	})
	refs.foundNote = UI.label({
		Position = UDim2.fromScale(0.5, 0.465),
		Size = UDim2.fromScale(0.43, 0.03),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = UI.Colors.red,
		Text = "",
		Parent = summaryPanel,
	})
	local list = UI.new("ScrollingFrame", {
		Position = UDim2.fromScale(0.05, 0.51),
		Size = UDim2.fromScale(0.9, 0.27),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.75,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6,
		Parent = summaryPanel,
	}, {
		UI.corner(0.06),
		UI.new("UIListLayout", {
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 6),
		}),
		UI.new("UIPadding", {
			PaddingTop = UDim.new(0, 6),
			PaddingBottom = UDim.new(0, 6),
			PaddingLeft = UDim.new(0, 6),
		}),
	})
	refs.foundList = list
	-- Rows are sized in pixels from the list's width (see the chest list).
	local foundRows: { Frame } = {}
	list:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		local height = foundRowHeight(list)
		for _, row in foundRows do
			row.Size = UDim2.new(1, -12, 0, height)
		end
	end)
	refs.foundRows = foundRows
	refs.foundEmpty = UI.label({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.645),
		Size = UDim2.fromScale(0.8, 0.045),
		TextColor3 = UI.Colors.muted,
		Text = "No chests this run. Reach a milestone to find one!",
		Parent = summaryPanel,
	})

	UI.button({
		Position = UDim2.fromScale(0.07, 0.8),
		Size = UDim2.fromScale(0.86, 0.085),
		BackgroundColor3 = UI.Colors.green,
		Text = "AGAIN!",
		Parent = summaryPanel,
	}, function()
		summaryPanel.Visible = false
		Actions.startRun()
	end)
	UI.button({
		Position = UDim2.fromScale(0.07, 0.9),
		Size = UDim2.fromScale(0.42, 0.072),
		BackgroundColor3 = Color3.fromHex("#7A5BD6"),
		Text = "HAMMERS",
		Parent = summaryPanel,
	}, function()
		State.setMode("menu")
		Menu.openHammers()
	end)
	UI.button({
		Position = UDim2.fromScale(0.51, 0.9),
		Size = UDim2.fromScale(0.42, 0.072),
		BackgroundColor3 = Color3.fromHex("#5A5466"),
		Text = "MENU",
		Parent = summaryPanel,
	}, function()
		State.setMode("menu")
	end)
end

-- One line in the summary's found list: the hammer, its rarity and
-- mutations, and the chest it came out of.
local FOUND_ASPECT = 1.75

local function foundRow(reveal: ChestReveal, order: number, height: number): Frame
	local hammer = reveal.hammer
	local template = Hammers.template(hammer)
	local color = rarityColor(template.rarity)
	local chest = Config.CHEST_BY_ID[reveal.chest]
	local rarity = Config.RARITY_BY_ID[template.rarity]
	local rarityText = if rarity
		then `<font color="{rarity.color}">{rarity.id}</font>`
		else template.rarity
	local details = `{rarityText}  ·  {mutationsRich(hammer)}`
	local row = UI.new("Frame", {
		Name = hammer.id,
		Size = UDim2.new(1, -12, 0, height),
		BackgroundColor3 = UI.Colors.panelLight,
		LayoutOrder = order,
	}, {
		UI.corner(0.2),
		UI.stroke(color, 2, 0.25),
	})
	showHammer(hammer, FOUND_ASPECT, {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.01, 0.5),
		Size = UDim2.fromScale(FOUND_ASPECT * 0.94, 0.94),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Parent = row,
	})
	UI.label({
		Position = UDim2.fromScale(0.26, 0.08),
		Size = UDim2.fromScale(0.44, 0.5),
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = UI.Fonts.title,
		TextColor3 = color,
		TextStrokeTransparency = 0.4,
		Text = template.name,
		Parent = row,
	})
	UI.label({
		Position = UDim2.fromScale(0.26, 0.58),
		Size = UDim2.fromScale(0.72, 0.32),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = UI.Colors.muted,
		RichText = true,
		Text = details,
		Parent = row,
	})
	UI.label({
		Position = UDim2.fromScale(0.7, 0.1),
		Size = UDim2.fromScale(0.28, 0.4),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = if chest then UI.hex(chest.color) else UI.Colors.muted,
		Text = if chest then chest.name else reveal.chest,
		Parent = row,
	})
	return row
end

local function showSummary(summary: Types.RunSummary)
	local snapped = summary.snapped
	refs.summaryHeader.Text = if snapped then "SNAPPED!" else "RUN OVER"
	refs.summaryHeader.TextColor3 = if snapped then UI.Colors.red else UI.Colors.text
	refs.summaryBest.Visible = summary.newBest

	local counts: { [string]: number } = {}
	for _, chestId in summary.chestsEarned do
		counts[chestId] = (counts[chestId] or 0) + 1
	end
	local chestParts = {}
	for _, chest in Config.CHESTS do
		local n = counts[chest.id]
		if n then
			table.insert(chestParts, `<font color="{chest.color}">{chest.id} x{n}</font>`)
		end
	end

	local values: { [string]: TextLabel } = refs.summaryValues
	values["Depth driven"].Text = Format.depth(summary.totalDepth)
	values["Nails driven"].Text = tostring(summary.nailsDriven)
	values["Reached"].Text = Materials.get(summary.materialIndex).name
	values["Coins earned"].Text =
		`<font color="#FFC93C">+{Format.number(summary.coinsEarned)}</font>`
	values["Chests found"].Text = if #chestParts > 0 then table.concat(chestParts, "  ") else "none"

	-- Hammers from the run's chests, best first.
	local found = table.clone(summary.hammersFound or {})
	table.sort(found, function(a, b)
		return Hammers.compare(a.hammer, b.hammer)
	end)
	local list: ScrollingFrame = refs.foundList
	local foundRows: { Frame } = refs.foundRows
	for _, row in foundRows do
		row:Destroy()
	end
	table.clear(foundRows)
	summaryToken += 1
	local token = summaryToken
	local kept = summary.chestsKept or 0
	refs.foundTitle.Text = if #found > 0 then `HAMMERS FOUND ({#found})` else "HAMMERS FOUND"
	refs.foundNote.Text = if kept > 0
		then `Rack full: {kept} chest{if kept == 1 then "" else "s"} kept`
		else ""
	refs.foundEmpty.Text = if kept > 0
		then "Your hammer rack is full! Scrap some to open the rest."
		else "No chests this run. Reach a milestone to find one!"
	refs.foundEmpty.Visible = #found == 0

	UI.show(summaryPanel, true)
	for i, reveal in found do
		-- rows land one after another, best first
		task.delay(0.25 + (i - 1) * 0.12, function()
			if token ~= summaryToken then
				return
			end
			local row = foundRow(reveal, i, foundRowHeight(list))
			table.insert(foundRows, row)
			row.Parent = list
			UI.pop(row, 1.15)
			if i <= 8 then
				Sounds.play("reward", 1 + i * 0.06)
			end
		end)
	end
	if summary.newBest then
		Sounds.play("reward", 1.3)
	end
end

---------------------------------------------------------------------------
-- Chests
---------------------------------------------------------------------------
local function buildChests()
	chestsPanel = panel("Chests", UDim2.fromScale(0.56, 0.72), Vector2.new(820, 640))
	panelTitle(chestsPanel, "CHESTS")
	closeButton(chestsPanel, function()
		chestsPanel.Visible = false
	end)

	local list = UI.new("ScrollingFrame", {
		Position = UDim2.fromScale(0.03, 0.14),
		Size = UDim2.fromScale(0.94, 0.83),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6,
		Parent = chestsPanel,
	}, {
		UI.new("UIListLayout", {
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 8),
		}),
	})

	-- Rows keep a fixed shape, sized in pixels from the list's width (an
	-- aspect constraint on a zero-height row collapses it to nothing).
	local rows: { Frame } = {}
	local function sizeRows()
		local width = math.max(0, list.AbsoluteSize.X - 10)
		for _, row in rows do
			row.Size = UDim2.new(1, -10, 0, math.floor(width / 6.2))
		end
	end
	list:GetPropertyChangedSignal("AbsoluteSize"):Connect(sizeRows)

	for _, chest in Config.CHESTS do
		local color = UI.hex(chest.color)
		local row = UI.new("Frame", {
			Name = chest.id,
			Size = UDim2.new(1, -10, 0, 60),
			BackgroundColor3 = UI.Colors.panelLight,
			LayoutOrder = chest.order,
			Parent = list,
		}, {
			UI.corner(0.2),
			UI.stroke(color, 2, 0.3),
		})
		table.insert(rows, row)
		UI.new("Frame", {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.02, 0.5),
			Size = UDim2.fromScale(0.72, 0.72),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			BackgroundColor3 = color,
			Parent = row,
		}, {
			UI.corner(0.2),
			UI.stroke(Color3.new(0, 0, 0), 2, 0.2),
			UI.new("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.42),
				Size = UDim2.fromScale(1, 0.1),
				BackgroundColor3 = color:Lerp(Color3.new(0, 0, 0), 0.45),
				BorderSizePixel = 0,
			}),
		})
		UI.label({
			Position = UDim2.fromScale(0.16, 0.1),
			Size = UDim2.fromScale(0.42, 0.42),
			TextXAlignment = Enum.TextXAlignment.Left,
			Font = UI.Fonts.title,
			TextColor3 = color,
			TextStrokeTransparency = 0.4,
			Text = chest.name,
			Parent = row,
		})
		UI.label({
			Position = UDim2.fromScale(0.16, 0.56),
			Size = UDim2.fromScale(0.52, 0.3),
			TextXAlignment = Enum.TextXAlignment.Left,
			RichText = true,
			Font = UI.Fonts.light,
			Text = chestOddsRich(chest.id),
			Parent = row,
		})
		local owned = UI.label({
			Position = UDim2.fromScale(0.58, 0.1),
			Size = UDim2.fromScale(0.12, 0.42),
			Font = UI.Fonts.title,
			Text = "x0",
			Parent = row,
		})
		local _, setOpen = UI.button({
			Position = UDim2.fromScale(0.71, 0.14),
			Size = UDim2.fromScale(0.13, 0.72),
			BackgroundColor3 = UI.Colors.green,
			Text = "OPEN",
			Parent = row,
		}, function()
			Actions.openChest(chest.id)
		end)
		local _, setBuy = UI.button({
			Position = UDim2.fromScale(0.855, 0.14),
			Size = UDim2.fromScale(0.13, 0.72),
			BackgroundColor3 = Color3.fromHex("#C9961A"),
			Text = `BUY {Format.number(chest.price)}`,
			Parent = row,
		}, function()
			Actions.buyChest(chest.id)
		end)
		chestRows[chest.id] = { owned = owned, setOpen = setOpen, setBuy = setBuy }
	end
	sizeRows()
end

local function refreshChests()
	local profile = State.profile
	for _, chest in Config.CHESTS do
		local row = chestRows[chest.id]
		local count = if profile then profile.chests[chest.id] or 0 else 0
		row.owned.Text = `x{count}`
		row.setOpen(count > 0)
		row.setBuy(State.coins >= chest.price)
	end
end

function Menu.openChests()
	hammersPanel.Visible = false
	refreshChests()
	UI.show(chestsPanel, true)
end

---------------------------------------------------------------------------
-- Hammers
---------------------------------------------------------------------------
local refreshHammers: () -> ()

local function buildHammers()
	hammersPanel = panel("Hammers", UDim2.fromScale(0.72, 0.78), Vector2.new(1040, 700))
	refs.hammersTitle = panelTitle(hammersPanel, "HAMMERS")
	closeButton(hammersPanel, function()
		hammersPanel.Visible = false
	end)

	local grid = UI.new("ScrollingFrame", {
		Position = UDim2.fromScale(0.03, 0.13),
		Size = UDim2.fromScale(0.57, 0.84),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6,
		Parent = hammersPanel,
	})
	-- Cells are sized in pixels: scale sizes inside an auto-sized canvas
	-- feed back into the canvas height.
	local CELL_PAD = 8
	local layout = UI.new("UIGridLayout", {
		CellSize = UDim2.fromOffset(120, 150),
		CellPadding = UDim2.fromOffset(CELL_PAD, CELL_PAD),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = grid,
	})
	local function sizeCells()
		local width = grid.AbsoluteSize.X - 10 -- leave room for the scroll bar
		local cell = math.max(48, math.floor((width - CELL_PAD * 3) / 4))
		layout.CellSize = UDim2.fromOffset(cell, math.floor(cell * 1.25))
	end
	grid:GetPropertyChangedSignal("AbsoluteSize"):Connect(sizeCells)
	sizeCells()
	refs.grid = grid

	local details = UI.new("Frame", {
		Position = UDim2.fromScale(0.62, 0.13),
		Size = UDim2.fromScale(0.35, 0.84),
		BackgroundColor3 = UI.Colors.panelLight,
		Parent = hammersPanel,
	}, { UI.corner(0.06) })
	refs.details = details
	refs.detailName = UI.label({
		Position = UDim2.fromScale(0.06, 0.02),
		Size = UDim2.fromScale(0.88, 0.075),
		Font = UI.Fonts.title,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextStrokeTransparency = 0.4,
		Text = "",
		Parent = details,
	})
	refs.detailRarity = UI.label({
		Position = UDim2.fromScale(0.06, 0.095),
		Size = UDim2.fromScale(0.88, 0.04),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
		Parent = details,
	})
	-- (the turning preview sits between 0.14 and 0.34)
	refs.detailMutations = UI.label({
		Position = UDim2.fromScale(0.06, 0.35),
		Size = UDim2.fromScale(0.88, 0.08),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		RichText = true,
		TextWrapped = true,
		Text = "",
		Parent = details,
	})
	local statLines: { TextLabel } = {}
	for i = 1, #STAT_LABELS do
		table.insert(
			statLines,
			UI.label({
				Position = UDim2.fromScale(0.06, 0.44 + (i - 1) * 0.047),
				Size = UDim2.fromScale(0.88, 0.042),
				TextXAlignment = Enum.TextXAlignment.Left,
				RichText = true,
				Font = UI.Fonts.light,
				Text = "",
				Parent = details,
			})
		)
	end
	refs.statLines = statLines

	local equipButton, setEquip = UI.button({
		Position = UDim2.fromScale(0.06, 0.73),
		Size = UDim2.fromScale(0.88, 0.11),
		BackgroundColor3 = UI.Colors.green,
		Text = "EQUIP",
		Parent = details,
	}, function()
		if selectedHammer then
			Actions.equip(selectedHammer)
		end
	end)
	local scrapButton, setScrap = UI.button({
		Position = UDim2.fromScale(0.06, 0.86),
		Size = UDim2.fromScale(0.88, 0.1),
		BackgroundColor3 = Color3.fromHex("#8C3A3A"),
		Text = "SCRAP",
		Parent = details,
	}, function()
		local id = selectedHammer
		local profile = State.profile
		if not id or not profile then
			return
		end
		for _, hammer in profile.hammers do
			if hammer.id == id then
				-- Rare-and-up or mutated hammers need a second click.
				local precious = Hammers.rarityOrder(hammer) >= 3 or #hammer.mutations > 0
				if precious and scrapArmed ~= id then
					scrapArmed = id
					refreshHammers()
					task.delay(2.5, function()
						if scrapArmed == id then
							scrapArmed = nil
							refreshHammers()
						end
					end)
					return
				end
				scrapArmed = nil
				Actions.scrap(id)
				selectedHammer = nil
				return
			end
		end
	end)
	refs.equipButton = equipButton
	refs.setEquip = setEquip
	refs.scrapButton = scrapButton
	refs.setScrap = setScrap
end

-- Rack cells are 1 : 1.25; the preview takes 0.94 x 0.52 of one.
local RACK_ASPECT = 0.94 / (0.52 * 1.25)
local DETAIL_ASPECT = 2.6

local function hammerCard(hammer: HammerData, order: number, equipped: boolean, selected: boolean)
	local template = Hammers.template(hammer)
	local color = rarityColor(template.rarity)
	local card = UI.new("TextButton", {
		Name = hammer.id,
		AutoButtonColor = false,
		Text = "",
		BackgroundColor3 = color:Lerp(UI.Colors.ink, 0.62),
		LayoutOrder = order,
		Parent = refs.grid,
	}, {
		UI.corner(0.12),
		UI.stroke(if selected then Color3.new(1, 1, 1) else color, if selected then 4 else 2, 0),
	})
	local shown = rackShown[hammer.id]
	if not shown or shown.key ~= shownKey(hammer) then
		if shown then
			shown.viewport:Destroy()
		end
		shown = showHammer(hammer, RACK_ASPECT, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.2),
			Size = UDim2.fromScale(0.94, 0.52),
		})
		rackShown[hammer.id] = shown
	end
	assert(shown, "rack preview")
	shown.viewport.Parent = card
	UI.label({
		Position = UDim2.fromScale(0.06, 0.04),
		Size = UDim2.fromScale(0.88, 0.17),
		TextColor3 = color,
		Font = UI.Fonts.title,
		TextStrokeTransparency = 0.4,
		Text = template.name,
		Parent = card,
	})
	local first = hammer.mutations[1] and Config.MUTATION_BY_ID[hammer.mutations[1]]
	UI.label({
		Position = UDim2.fromScale(0.06, 0.72),
		Size = UDim2.fromScale(0.88, 0.12),
		TextColor3 = if first then UI.hex(first.color) else UI.Colors.muted,
		Text = if first
			then (if #hammer.mutations > 1
				then `{first.name} +{#hammer.mutations - 1}`
				else first.name)
			else template.rarity,
		Parent = card,
	})
	if equipped then
		UI.label({
			Position = UDim2.fromScale(0.06, 0.86),
			Size = UDim2.fromScale(0.88, 0.1),
			TextColor3 = UI.Colors.gold,
			Text = "EQUIPPED",
			Parent = card,
		})
	end
	card.Activated:Connect(function()
		Sounds.play("click", 1.5)
		selectedHammer = hammer.id
		scrapArmed = nil
		refreshHammers()
	end)
end

refreshHammers = function()
	local profile = State.profile
	if not profile then
		return
	end
	-- Keep the cached previews out of the cards about to be destroyed.
	for _, shown in rackShown do
		shown.viewport.Parent = nil
	end
	for _, child in refs.grid:GetChildren() do
		if child:IsA("TextButton") then
			child:Destroy()
		end
	end

	local sorted = table.clone(profile.hammers)
	table.sort(sorted, Hammers.compare)
	local stillOwned = false
	for _, hammer in profile.hammers do
		if hammer.id == selectedHammer then
			stillOwned = true
		end
	end
	if not stillOwned then
		selectedHammer = profile.equipped
	end

	local selected: HammerData? = nil
	for i, hammer in sorted do
		hammerCard(hammer, i, hammer.id == profile.equipped, hammer.id == selectedHammer)
		if hammer.id == selectedHammer then
			selected = hammer
		end
	end
	refs.hammersTitle.Text = `HAMMERS ({#profile.hammers}/{Config.MAX_HAMMERS})`
	-- Drop previews of hammers that were scrapped.
	local owned: { [string]: boolean } = {}
	for _, hammer in profile.hammers do
		owned[hammer.id] = true
	end
	for id, shown in rackShown do
		if not owned[id] then
			shown.viewport:Destroy()
			rackShown[id] = nil
		end
	end

	if not selected then
		return
	end
	local template = Hammers.template(selected)
	local stats = Hammers.stats(selected)
	refs.detailName.Text = template.name
	refs.detailName.TextColor3 = rarityColor(template.rarity)
	refs.detailRarity.Text = template.rarity
	refs.detailRarity.TextColor3 = rarityColor(template.rarity)
	detailShown = reshow(detailShown, selected, DETAIL_ASPECT, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.14),
		Size = UDim2.fromScale(0.94, 0.2),
		Parent = refs.details,
	})

	local mutationLines = {}
	for _, id in selected.mutations do
		local mutation = Config.MUTATION_BY_ID[id]
		if mutation then
			table.insert(
				mutationLines,
				`<font color="{mutation.color}">{mutation.name}</font> {mutation.description}`
			)
		end
	end
	refs.detailMutations.Text = if #mutationLines > 0
		then table.concat(mutationLines, "\n")
		else "No mutations"

	for i, entry in STAT_LABELS do
		local value = (stats :: any)[entry.key] :: number
		local color = if value > 1.001
			then "#8CF28C"
			elseif value < 0.999 then "#FF8A7A"
			else "#FFF7EA"
		local extra = if entry.key == "speed"
			then ` <font color="#B9AFA3">({string.format("%.1fs", Hammers.comboGrace(stats))} combo hold)</font>`
			else ""
		refs.statLines[i].Text =
			`{entry.label}  <font color="{color}">{Format.mult(value)}</font>{extra}`
	end

	local isEquipped = selected.id == profile.equipped
	refs.equipButton.Text = if isEquipped then "EQUIPPED" else "EQUIP"
	refs.setEquip(not isEquipped)
	if isEquipped then
		refs.scrapButton.Text = "SCRAP"
		refs.setScrap(false)
	else
		local value = Format.number(Hammers.scrapValue(selected))
		refs.scrapButton.Text = if scrapArmed == selected.id
			then `SURE? +{value}`
			else `SCRAP +{value}`
		refs.setScrap(true)
	end
end

function Menu.openHammers()
	chestsPanel.Visible = false
	refreshHammers()
	UI.show(hammersPanel, true)
end

---------------------------------------------------------------------------
-- Chest reveal
---------------------------------------------------------------------------
local function buildReveal()
	revealOverlay = UI.new("Frame", {
		Name = "Reveal",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.35,
		Active = true,
		Visible = false,
		ZIndex = 50,
		Parent = gui,
	})
	refs.revealChest = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.22, 0.22),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		ZIndex = 51,
		Parent = revealOverlay,
	}, { UI.corner(0.15), UI.stroke(Color3.new(0, 0, 0), 4, 0), UI.new("UIScale") })
	UI.label({
		Size = UDim2.fromScale(1, 1),
		Font = UI.Fonts.title,
		Text = "?",
		TextStrokeTransparency = 0,
		ZIndex = 52,
		Parent = refs.revealChest,
	})

	local card = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.36, 0.76),
		BackgroundColor3 = UI.Colors.panel,
		Visible = false,
		ZIndex = 51,
		Parent = revealOverlay,
	}, {
		UI.corner(0.06),
		UI.new("UISizeConstraint", { MaxSize = Vector2.new(520, 720) }),
	})
	refs.revealCard = card
	refs.revealStroke = UI.stroke(UI.Colors.gold, 5, 0)
	refs.revealStroke.Parent = card
	refs.revealRarity = UI.label({
		Position = UDim2.fromScale(0.05, 0.035),
		Size = UDim2.fromScale(0.9, 0.06),
		Font = UI.Fonts.title,
		ZIndex = 52,
		Parent = card,
	})
	refs.revealName = UI.label({
		Position = UDim2.fromScale(0.05, 0.095),
		Size = UDim2.fromScale(0.9, 0.1),
		Font = UI.Fonts.title,
		TextStrokeTransparency = 0.2,
		ZIndex = 52,
		Parent = card,
	})
	-- A lit stage for the turning hammer, tinted by rarity.
	local stage = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.2),
		Size = UDim2.fromScale(0.9, 0.37),
		BackgroundColor3 = UI.Colors.panelLight,
		ZIndex = 52,
		Parent = card,
	}, {
		UI.corner(0.08),
		UI.new("UIGradient", {
			Rotation = 90,
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.55),
				NumberSequenceKeypoint.new(0.6, 0.1),
				NumberSequenceKeypoint.new(1, 0),
			}),
		}),
	})
	refs.revealStage = stage
	refs.revealMutations = UI.label({
		Position = UDim2.fromScale(0.05, 0.585),
		Size = UDim2.fromScale(0.9, 0.12),
		RichText = true,
		TextWrapped = true,
		ZIndex = 52,
		Parent = card,
	})
	refs.revealStats = UI.label({
		Position = UDim2.fromScale(0.05, 0.715),
		Size = UDim2.fromScale(0.9, 0.12),
		RichText = true,
		TextWrapped = true,
		Font = UI.Fonts.light,
		ZIndex = 52,
		Parent = card,
	})
	local equip = UI.button({
		Position = UDim2.fromScale(0.06, 0.855),
		Size = UDim2.fromScale(0.42, 0.11),
		BackgroundColor3 = UI.Colors.blue,
		Text = "EQUIP",
		ZIndex = 52,
		Parent = card,
	}, function()
		local reveal = refs.currentReveal
		if reveal then
			Actions.equip(reveal.hammer.id)
		end
		Menu.nextReveal()
	end)
	local _ = equip
	UI.button({
		Position = UDim2.fromScale(0.52, 0.855),
		Size = UDim2.fromScale(0.42, 0.11),
		BackgroundColor3 = UI.Colors.green,
		Text = "NICE!",
		ZIndex = 52,
		Parent = card,
	}, function()
		Menu.nextReveal()
	end)
end

local REVEAL_ASPECT = 1.6

local function playReveal(reveal: ChestReveal)
	revealing = true
	refs.currentReveal = reveal
	local chest = Config.CHEST_BY_ID[reveal.chest]
	local hammer = reveal.hammer
	local template = Hammers.template(hammer)
	local color = rarityColor(template.rarity)

	revealOverlay.Visible = true
	local box: Frame = refs.revealChest
	local card: Frame = refs.revealCard
	card.Visible = false
	box.Visible = true
	box.BackgroundColor3 = if chest then UI.hex(chest.color) else UI.Colors.gold
	box.Rotation = 0
	local scale = box:FindFirstChildOfClass("UIScale") :: UIScale
	scale.Scale = 0.6

	-- Anticipation: grow and shake, then burst open
	TweenService:Create(
		scale,
		TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{ Scale = 1.15 }
	):Play()
	for i = 1, 8 do
		box.Rotation = if i % 2 == 0 then -8 - i else 8 + i
		task.wait(0.1)
	end
	box.Rotation = 0
	box.Visible = false

	refs.revealRarity.Text = string.upper(template.rarity)
	refs.revealRarity.TextColor3 = color
	refs.revealName.Text = template.name
	refs.revealName.TextColor3 = color
	refs.revealStroke.Color = color
	refs.revealMutations.Text = if #hammer.mutations > 0
		then "MUTATED!\n" .. mutationsRich(hammer)
		else `<font color="#B9AFA3">No mutations</font>`
	refs.revealStats.Text = hammerSummary(hammer)
	local stage: Frame = refs.revealStage
	stage.BackgroundColor3 = color:Lerp(UI.Colors.ink, 0.55)
	if revealShown then
		revealShown.viewport:Destroy()
	end
	revealShown = showHammer(hammer, REVEAL_ASPECT, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.98, 0.96),
		ZIndex = 53,
		Parent = stage,
	})
	card.Visible = true
	UI.pop(card, 0.5)
	Sounds.play("reward", 0.8 + 0.1 * Hammers.rarityOrder(hammer))
	if #hammer.mutations > 0 then
		Sounds.play("perfect", 1.5)
	end
end

function Menu.nextReveal()
	local reveal = table.remove(revealQueue, 1)
	if reveal then
		task.spawn(playReveal, reveal)
	else
		revealing = false
		refs.currentReveal = nil
		revealOverlay.Visible = false
		if revealShown then
			revealShown.viewport:Destroy()
			revealShown = nil
		end
	end
end

local function onChestRevealed(reveal: ChestReveal)
	table.insert(revealQueue, reveal)
	if not revealing then
		Menu.nextReveal()
	end
end

---------------------------------------------------------------------------
-- Mode / data wiring
---------------------------------------------------------------------------
local function onModeChanged(mode: State.Mode)
	local inRun = mode == "run" or mode == "starting"
	gui.Enabled = not inRun
	if inRun then
		chestsPanel.Visible = false
		hammersPanel.Visible = false
		summaryPanel.Visible = false
	end
	mainPanel.Visible = mode == "menu"
	if mode == "summary" and State.lastSummary then
		showSummary(State.lastSummary)
	else
		summaryPanel.Visible = false
	end
end

local function onProfileChanged()
	refreshMain()
	if chestsPanel.Visible then
		refreshChests()
	end
	if hammersPanel.Visible then
		refreshHammers()
	end
end

local noticeToken = 0
local function onNotice(message: string)
	noticeToken += 1
	local mine = noticeToken
	local label: TextLabel = refs.notice
	label.Text = message
	label.TextTransparency = 0
	label.TextStrokeTransparency = 0.2
	UI.pop(label, 1.2)
	task.delay(2.5, function()
		if noticeToken == mine then
			TweenService
				:Create(
					label,
					UI.Tweens.smooth,
					{ TextTransparency = 1, TextStrokeTransparency = 1 }
				)
				:Play()
		end
	end)
end

function Menu.init()
	gui = UI.screen("Menu", 10)
	buildMain()
	buildCoins()
	buildSummary()
	buildChests()
	buildHammers()
	buildReveal()

	State.ModeChanged:Connect(onModeChanged)
	State.ProfileChanged:Connect(onProfileChanged)
	-- A hammer's Creator Store model has arrived: redraw the previews.
	HammerModel.LibraryChanged:Connect(function()
		if State.profile then
			onProfileChanged()
		end
	end)
	State.CoinsChanged:Connect(function(coins)
		refs.coinsLabel.Text = Format.number(coins)
		if chestsPanel.Visible then
			refreshChests()
		end
	end)
	State.ChestRevealed:Connect(onChestRevealed)
	State.Notice:Connect(onNotice)
end

-- Swings a large preview gently back and forth while it is on screen.
local function turn(shown: Shown?, visible: boolean, t: number, rate: number, swing: number)
	if shown and visible then
		HammerModel.animate(shown.preview, t, math.sin(t * rate) * swing)
	end
end

function Menu.start()
	onModeChanged(State.mode)
	if State.profile then
		onProfileChanged()
	end
	RunService.Heartbeat:Connect(function()
		if not gui.Enabled then
			return
		end
		local t = os.clock()
		turn(mainShown, mainPanel.Visible, t, 0.5, 0.45)
		turn(detailShown, hammersPanel.Visible, t, 0.6, 0.6)
		turn(revealShown, revealOverlay.Visible, t, 0.8, 0.7)
	end)
end

return Menu
