--!strict
-- The Crafting and No Ingredients tabs of the Hammers page, after the
-- Collection reference: every hammer there is, split in two. Crafting lists
-- the hammers you hold some of the recipe for, the ones you hold the most
-- of first (Crafting.ordered), each card marked with how much of it you
-- hold; No Ingredients lists the rest, greyed out, commonest first. On the
-- left, All and each rarity with how many of it you have found (picking one
-- filters the cards); on the right a 3 x 3 page of hammer cards, each
-- tinted by its rarity (Commons by their own colour). A hammer you haven't
-- found is its dark silhouette on a grey card. A card marks how many you
-- own, and Craft when its recipe is in your stash; the boosted recipe's
-- card is marked x2. Picking a card
-- gives it a gold glow rim and turns the left panel into its recipe
-- (Logic/Crafting): what it takes, what you have of each, the Craft button
-- and Boost, which makes the materials it names twice as likely on the bench (one
-- recipe at a time); Back (or picking it again) returns to the rarities.
--
-- Everything is placed in the reference's pixels (Forge.box on the
-- 1672 x 941 screen), like the rest of the Hammers page.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Format = require(Shared.Logic.Format)
local Crafting = require(Shared.Logic.Crafting)

local Client = script.Parent.Parent
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)
local Actions = require(Client.Actions)

type HammerData = Types.HammerData
type HammerTemplate = Types.HammerTemplate
type Profile = Types.Profile
type Rect = Forge.Rect

type Card = {
	frame: Frame,
	fill: UIGradient,
	rim: UIStroke,
	glow: Frame,
	preview: Frame,
	rect: Rect,
	ready: Frame,
	owned: Frame,
	ownedCount: TextLabel,
	boosted: Frame,
	held: Frame,
	heldText: TextLabel,
	template: string?,
}
type NeedRow = {
	frame: Frame,
	swatch: Frame,
	icon: Frame?,
	name: TextLabel,
	count: TextLabel,
}
type FilterRow = {
	frame: TextButton,
	rim: UIStroke,
	name: TextLabel,
	count: TextLabel,
	color: Color3,
}

local SCREEN = Forge.SCREEN
local RC = Forge.REF_C
local PER_PAGE = 9
local DARK_INK = Color3.fromHex("#2E1A08")
local WHITE = Color3.new(1, 1, 1)

-- the two panels, the cards and the pager, in the reference's pixels
local LEFT = Forge.rect(160, 193, 627, 802)
local RIGHT = Forge.rect(652, 193, 1510, 802)
local CARD_X = { { 691, 938 }, { 957, 1205 }, { 1224, 1472 } }
local CARD_Y = { { 222, 372 }, { 390, 540 }, { 557, 708 } }
local ROW_Y0 = 320 -- the first rarity row's centre
local ROW_STEP = 55.1
-- the reference's panels: a hot gold rim with a warm glow inside
local LOOK: Forge.PanelLook = { rim = Forge.RIM_HOT, rimWidth = 3, inner = 0.45 }
local ACTIVE_ROW = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromHex("#FDCB34")),
	ColorSequenceKeypoint.new(0.5, Color3.fromHex("#F9B021")),
	ColorSequenceKeypoint.new(1, Color3.fromHex("#EE9410")),
})
local UNKNOWN_FILL = ColorSequence.new(Color3.fromHex("#575050"), Color3.fromHex("#3D3737"))
-- No Ingredients' cards: a flat grey card, the model dimmed grey on it
local GREY_FILL = ColorSequence.new(Color3.fromHex("#6A6464"), Color3.fromHex("#4A4545"))
local GREY_MODEL = Color3.fromHex("#9A9696")
local HAVE = Color3.fromHex("#9BE36A") -- a need you have enough of
local SHORT = Color3.fromHex("#FF8A70") -- one you don't
local NEED_ROWS = 6 -- own material, partner, a rarity, three hammers
local NEED_Y0 = 318 -- the first need's centre
local NEED_STEP = 58

local Collection = {}

-- Which list the window shows: the recipes you hold some of (Crafting), or
-- none of (No Ingredients).
export type Mode = "some" | "none"

local root: Frame? = nil
local mode: Mode = "some"
local filter: string? = nil -- a rarity id, or nil for All
local pageIndex = 1
local selected: string? = nil -- template id
local profileNow: Profile? = nil
local cards: { Card } = {}
local previews: { [string]: Forge.Shown } = {}
local rows: { [string]: FilterRow } = {}
local needRows: { NeedRow } = {}
local refs: { [string]: any } = {}

local refresh: (profile: Profile) -> ()

local function redraw()
	if profileNow then
		refresh(profileNow)
	end
end

-- The hammers on show: every kind, or one rarity's, in this tab's list
-- and order.
local function kinds(profile: Profile): { HammerTemplate }
	local list: { HammerTemplate } = {}
	for _, template in Config.HAMMERS do
		if not filter or template.rarity == filter then
			table.insert(list, template)
		end
	end
	local some, none = Crafting.ordered(profile, list)
	return if mode == "none" then none else some
end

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

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
local function setFilter(rarity: string?)
	if filter ~= rarity then
		Sounds.play("click", 1.4)
		filter = rarity
		pageIndex = 1
		selected = nil
		redraw()
	end
end

-- A row of the list: All (`rarity` nil) or a rarity, centred at y.
local function filterRow(panel: Frame, y: number, rarity: string?): FilterRow
	local isAll = rarity == nil
	local half = if isAll then 30 else 26
	local rowRect = Forge.rect(187, y - half, 603, y + half)
	local button = UI.new(
		"TextButton",
		Forge.box(LEFT, rowRect.x0, rowRect.y0, rowRect.x1, rowRect.y1, {
			Name = rarity or "All",
			AutoButtonColor = false,
			BackgroundColor3 = WHITE,
			BackgroundTransparency = 1,
			Text = "",
			Parent = panel,
		})
	) :: TextButton
	UI.new("UIGradient", { Name = "Fill", Color = ACTIVE_ROW, Rotation = 90, Parent = button })
	Forge.corner(button, 12)
	local rim = Forge.goldRim(button, Forge.RIM_BRIGHT, 2)
	rim.Enabled = false
	-- (the reference letters Common in cream, the rest in their colours)
	local color = if rarity and rarity ~= "Common" then Forge.rarityText(rarity) else RC.cream
	if rarity then
		Forge.refIcon(
			Forge.gem(rarity),
			rowRect,
			211,
			y - 19,
			249,
			y + 19,
			{ ZIndex = 2, Parent = button }
		)
	else
		Forge.refIcon(
			"chestWhite",
			rowRect,
			207,
			y - 22,
			253,
			y + 22,
			{ ZIndex = 2, Parent = button }
		)
	end
	local name = word(button, rowRect, if isAll then 270 else 276, y - 14, 470, y + 14, {
		Name = "Name",
		TextColor3 = color,
		Text = rarity or "All",
		ZIndex = 2,
	}, 2)
	local count = word(button, rowRect, 450, y - 14, 588, y + 14, {
		Name = "Count",
		TextXAlignment = Enum.TextXAlignment.Right,
		FontFace = if isAll then Forge.Fonts.round else Forge.Fonts.soft,
		Text = "",
		ZIndex = 2,
	}, 0)
	button.Activated:Connect(function()
		setFilter(rarity)
	end)
	return { frame = button, rim = rim, name = name, count = count, color = color }
end

local function buildList(holder: Frame)
	local panel = Forge.goldPanel(
		Forge.box(
			SCREEN,
			LEFT.x0,
			LEFT.y0,
			LEFT.x1,
			LEFT.y1,
			{ Name = "Rarities", Parent = holder }
		),
		24,
		LOOK
	)
	refs.list = panel
	rows.all = filterRow(panel, 252, nil)
	for i, rarity in Config.RARITIES do
		local y = ROW_Y0 + (i - 1) * ROW_STEP
		rows[rarity.id] = filterRow(panel, y, rarity.id)
		-- a thin line under each rarity
		UI.new(
			"Frame",
			Forge.box(LEFT, 200, y + 27.5, 590, y + 29, {
				Name = "Divider",
				BackgroundColor3 = Color3.fromHex("#6E564C"),
				BackgroundTransparency = 0.35,
				BorderSizePixel = 0,
				Parent = panel,
			})
		)
	end
end

-- The recipe of the picked hammer, in the left panel's place: its name,
-- rarity and chance, a row for each thing it takes (what you have of it
-- over what it needs), the Craft button and Back.
local function buildRecipe(holder: Frame)
	local panel = Forge.goldPanel(
		Forge.box(
			SCREEN,
			LEFT.x0,
			LEFT.y0,
			LEFT.x1,
			LEFT.y1,
			{ Name = "Recipe", Visible = false, Parent = holder }
		),
		24,
		LOOK
	)
	refs.recipe = panel
	refs.recipeName = word(panel, LEFT, 190, 210, 600, 250, {
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.round,
		Text = "",
	}, 2.5)
	refs.recipeLine = word(panel, LEFT, 190, 252, 600, 278, {
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.softHeavy,
		Text = "",
	}, 1.5)
	UI.new(
		"Frame",
		Forge.box(LEFT, 200, 287, 590, 288.5, {
			Name = "Divider",
			BackgroundColor3 = Color3.fromHex("#6E564C"),
			BackgroundTransparency = 0.35,
			BorderSizePixel = 0,
			Parent = panel,
		})
	)
	for i = 1, NEED_ROWS do
		local y = NEED_Y0 + (i - 1) * NEED_STEP
		local rowRect = Forge.rect(190, y - 24, 600, y + 24)
		local frame = Forge.inset(
			Forge.box(LEFT, rowRect.x0, rowRect.y0, rowRect.x1, rowRect.y1, {
				Name = `Need{i}`,
				Visible = false,
				Parent = panel,
			}),
			Color3.fromHex("#2A1C1C"),
			Color3.fromHex("#6E564C"),
			12,
			1.5
		)
		-- a swatch of the material's colour (a gem for "any of a rarity", a
		-- hammer for a hammer)
		local swatch = UI.new(
			"Frame",
			Forge.box(rowRect, 202, y - 15, 232, y + 15, {
				Name = "Swatch",
				BackgroundColor3 = WHITE,
				BorderSizePixel = 0,
				ZIndex = frame.ZIndex + 1,
				Parent = frame,
			})
		) :: Frame
		Forge.corner(swatch, 7)
		Forge.stroke(swatch, Color3.fromHex("#1A1010"), 1.5, 0.2)
		local name = word(frame, rowRect, 244, y - 14, 482, y + 14, {
			Name = "Name",
			Text = "",
			TextColor3 = RC.cream,
			ZIndex = frame.ZIndex + 1,
		}, 1.5)
		local count = word(frame, rowRect, 470, y - 14, 588, y + 14, {
			Name = "Count",
			TextXAlignment = Enum.TextXAlignment.Right,
			FontFace = Forge.Fonts.round,
			Text = "",
			ZIndex = frame.ZIndex + 1,
		}, 1.5)
		table.insert(needRows, { frame = frame, swatch = swatch, name = name, count = count })
	end
	local craftRect = Forge.rect(205, 674, 585, 734)
	local craft, setCraft = Forge.pill(
		Forge.box(LEFT, craftRect.x0, craftRect.y0, craftRect.x1, craftRect.y1, {
			Name = "Craft",
			Text = "Craft",
			Parent = panel,
		}),
		"green",
		function()
			local id = selected
			if id and profileNow and Crafting.check(profileNow, id) then
				Actions.craft(id)
			end
		end,
		16
	)
	refs.craft = craft
	refs.setCraft = setCraft
	local backRect = Forge.rect(205, 746, 345, 790)
	Forge.pill(
		Forge.box(LEFT, backRect.x0, backRect.y0, backRect.x1, backRect.y1, {
			Name = "Back",
			Text = "Back",
			Parent = panel,
		}),
		"tab",
		function()
			selected = nil
			redraw()
		end,
		12
	)
	refs.recipeNote = word(panel, LEFT, 200, 640, 590, 666, {
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.soft,
		TextColor3 = Color3.fromHex("#D8CCC6"),
		Text = "",
	}, 1)
	-- Boost: this recipe's materials twice as likely on the bench (one at a time;
	-- pressing it on the boosted recipe takes the boost off)
	local boostRect = Forge.rect(360, 746, 585, 790)
	refs.boost = Forge.pill(
		Forge.box(LEFT, boostRect.x0, boostRect.y0, boostRect.x1, boostRect.y1, {
			Name = "Boost",
			Text = "Boost x2",
			Parent = panel,
		}),
		"gold",
		function()
			local id = selected
			local profile = profileNow
			if id and profile then
				Actions.boost(if profile.boost == id then nil else id)
			end
		end,
		12
	)
end

local function pick(card: Card)
	local id = card.template
	if not id then
		return
	end
	Sounds.play("click", 1.5)
	selected = if selected == id then nil else id
	redraw()
end

local function buildCard(panel: Frame, index: number): Card
	local cx = CARD_X[(index - 1) % 3 + 1]
	local cy = CARD_Y[(index - 1) // 3 + 1]
	local rect = Forge.rect(cx[1], cy[1], cx[2], cy[2])
	local frame = UI.new(
		"Frame",
		Forge.box(RIGHT, rect.x0, rect.y0, rect.x1, rect.y1, {
			Name = `Card{index}`,
			BackgroundColor3 = WHITE,
			BorderSizePixel = 0,
			Parent = panel,
		})
	) :: Frame
	local fill =
		UI.new("UIGradient", { Name = "Fill", Rotation = 90, Parent = frame }) :: UIGradient
	Forge.corner(frame, 12)
	local rim = Forge.stroke(frame, WHITE, 1.5, 0.55)
	-- the picked card's glow (shown on it alone)
	local glow = Forge.halo(frame, Color3.fromHex("#F7A020"), 8, 0.6, 12)
	glow.Visible = false
	local preview = UI.new(
		"Frame",
		Forge.box(rect, rect.x0 + 24, rect.y0 + 6, rect.x1 - 24, rect.y1 - 6, {
			Name = "Preview",
			BackgroundTransparency = 1,
			ZIndex = frame.ZIndex + 1,
			Parent = frame,
		})
	) :: Frame
	-- Craft, top left, when its recipe is in the stash; how many you own,
	-- top right
	local ready = Forge.inset(
		Forge.box(rect, rect.x0 + 8, rect.y0 + 8, rect.x0 + 92, rect.y0 + 40, {
			Name = "Ready",
			Visible = false,
			ZIndex = frame.ZIndex + 2,
			Parent = frame,
		}),
		Color3.fromHex("#3E8A2A"),
		Color3.fromHex("#B8F088"),
		10,
		2
	)
	Forge.label({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.86, 0.68),
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "Craft",
		ZIndex = ready.ZIndex + 1,
		Parent = ready,
	}, 1.5)
	local owned = Forge.inset(
		Forge.box(rect, rect.x1 - 70, rect.y0 + 8, rect.x1 - 8, rect.y0 + 40, {
			Name = "Owned",
			Visible = false,
			ZIndex = frame.ZIndex + 2,
			Parent = frame,
		}),
		Color3.fromHex("#2A1A16"),
		Color3.fromHex("#F2B544"),
		10,
		2
	)
	local ownedCount = Forge.label({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.8, 0.66),
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "x1",
		ZIndex = owned.ZIndex + 1,
		Parent = owned,
	}, 1.5)
	-- x2, bottom left, on the boosted recipe
	local boosted = Forge.inset(
		Forge.box(rect, rect.x0 + 8, rect.y1 - 40, rect.x0 + 64, rect.y1 - 8, {
			Name = "Boosted",
			Visible = false,
			ZIndex = frame.ZIndex + 2,
			Parent = frame,
		}),
		Color3.fromHex("#8A5A12"),
		Color3.fromHex("#FFD650"),
		10,
		2
	)
	Forge.label({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.8, 0.66),
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "x2",
		ZIndex = boosted.ZIndex + 1,
		Parent = boosted,
	}, 1.5)
	-- how much of the recipe you hold, bottom right (Crafting only)
	local held = Forge.inset(
		Forge.box(rect, rect.x1 - 82, rect.y1 - 40, rect.x1 - 8, rect.y1 - 8, {
			Name = "Held",
			Visible = false,
			ZIndex = frame.ZIndex + 2,
			Parent = frame,
		}),
		Color3.fromHex("#2A1A16"),
		Color3.fromHex("#9BE36A"),
		10,
		2
	)
	local heldText = Forge.label({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.82, 0.66),
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "0%",
		ZIndex = held.ZIndex + 1,
		Parent = held,
	}, 1.5)
	local card: Card = {
		frame = frame,
		fill = fill,
		rim = rim,
		glow = glow,
		preview = preview,
		rect = rect,
		ready = ready,
		owned = owned,
		ownedCount = ownedCount,
		boosted = boosted,
		held = held,
		heldText = heldText,
	}
	local hit = UI.new("TextButton", {
		Name = "Hit",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		ZIndex = frame.ZIndex + 3,
		Parent = frame,
	}) :: TextButton
	hit.Activated:Connect(function()
		pick(card)
	end)
	return card
end

local function buildGrid(holder: Frame)
	local panel = Forge.goldPanel(
		Forge.box(
			SCREEN,
			RIGHT.x0,
			RIGHT.y0,
			RIGHT.x1,
			RIGHT.y1,
			{ Name = "Grid", Parent = holder }
		),
		24,
		LOOK
	)
	for i = 1, PER_PAGE do
		table.insert(cards, buildCard(panel, i))
	end

	-- the pager: < 1 / 6 >
	local function pager(x0: number, icon: string, step: number)
		local r = Forge.rect(x0, 730, x0 + 110, 780)
		local button = Forge.pill(
			Forge.box(RIGHT, r.x0, r.y0, r.x1, r.y1, { Name = icon, Text = "", Parent = panel }),
			"tab",
			function()
				pageIndex += step
				selected = nil
				redraw()
			end,
			10
		)
		Forge.refIcon(icon, r, x0 + 37, 737, x0 + 73, 773, {
			ZIndex = button.ZIndex + 1,
			Parent = button,
		})
	end
	pager(862, "arrowLeft", -1)
	pager(1188, "arrowRight", 1)
	-- when the tab has nothing to show
	refs.empty = Forge.label(
		Forge.box(RIGHT, 700, 420, 1462, 470, {
			Name = "Empty",
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = RC.cream,
			Text = "",
			Visible = false,
			Parent = panel,
		}),
		2
	)
	refs.pageLabel = Forge.title(
		Forge.box(RIGHT, 990, 735, 1176, 772, {
			TextXAlignment = Enum.TextXAlignment.Center,
			Text = "1 / 1",
			Parent = panel,
		}),
		2.5,
		3
	)
end

function Collection.build(parent: Frame)
	local holder = UI.new("Frame", {
		Name = "Collection",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = parent,
	}) :: Frame
	root = holder
	buildList(holder)
	buildRecipe(holder)
	buildGrid(holder)
end

---------------------------------------------------------------------------
-- Showing
---------------------------------------------------------------------------
-- The picked hammer's recipe, in the left panel.
local function showRecipe(template: HammerTemplate, profile: Profile)
	refs.recipeName.Text = template.name
	refs.recipeLine.Text = `{template.rarity}  ·  {Format.chance(template.chance)}`
	refs.recipeLine.TextColor3 = Forge.rarityText(template.rarity)
	local recipe = Crafting.recipe(template.id)
	local needs = if recipe then recipe.needs else {}
	local boosted = profile.boost == template.id
	for i, row in needRows do
		local need = needs[i]
		row.frame.Visible = need ~= nil
		if row.icon then
			row.icon:Destroy()
			row.icon = nil
		end
		if not (need and recipe) then
			continue
		end
		local have = Crafting.have(profile, recipe, need)
		local enough = have >= need.count
		row.count.Text = `{Format.number(have)} / {Format.number(need.count)}`
		row.count.TextColor3 = if enough then HAVE else SHORT
		local y = NEED_Y0 + (i - 1) * NEED_STEP
		local rowRect = Forge.rect(190, y - 24, 600, y + 24)
		if need.kind == "material" then
			local material = Config.MATERIAL_BY_ID[need.id]
			row.name.Text = if boosted then `{material.name}  x2` else material.name
			row.swatch.BackgroundTransparency = 0
			row.swatch.BackgroundColor3 = Color3.fromHex(material.color)
		elseif need.kind == "tier" then
			row.name.Text = `Any {need.id} material`
			row.swatch.BackgroundTransparency = 1
			row.icon = Forge.refIcon(Forge.gem(need.id), rowRect, 200, y - 17, 234, y + 17, {
				ZIndex = row.frame.ZIndex + 2,
				Parent = row.frame,
			})
		else
			local lower = Config.HAMMER_BY_ID[need.id]
			row.name.Text = lower.name
			row.swatch.BackgroundTransparency = 0
			row.swatch.BackgroundColor3 = Color3.fromHex(lower.headColor)
			row.icon = Forge.refIcon("hammer", rowRect, 203, y - 13, 231, y + 13, {
				ZIndex = row.frame.ZIndex + 2,
				Parent = row.frame,
			})
		end
	end
	local ok, why = Crafting.check(profile, template.id)
	refs.setCraft(ok)
	Forge.stylePill(refs.craft, if ok then "green" else "grey")
	refs.recipeNote.Text = if not recipe
		then "Your first hammer"
		elseif why == "full" then "Your rack is full"
		elseif ok then "Ready to craft"
		else "Break more materials"
	refs.craft.Visible = recipe ~= nil
	refs.boost.Visible = recipe ~= nil
	Forge.stylePill(refs.boost, if boosted then "green" else "gold")
	refs.boost.Text = if boosted then "Boosted x2" else "Boost x2"
end

function refresh(profile: Profile)
	profileNow = profile
	-- the list: found of each
	local found, total = 0, 0
	local foundBy: { [string]: number } = {}
	local totalBy: { [string]: number } = {}
	for _, template in Config.HAMMERS do
		total += 1
		totalBy[template.rarity] = (totalBy[template.rarity] or 0) + 1
		if profile.found[template.id] then
			found += 1
			foundBy[template.rarity] = (foundBy[template.rarity] or 0) + 1
		end
	end
	for key, row in rows do
		local rarity = if key == "all" then nil else key
		local active = filter == rarity
		row.frame.BackgroundTransparency = if active then 0 else 1
		row.rim.Enabled = active
		-- on the gold: cream words, the count in dark ink
		row.name.TextColor3 = if active then RC.cream else row.color
		row.count.TextColor3 = if active then DARK_INK else RC.cream
		row.count.Text = if rarity
			then `({foundBy[rarity] or 0} / {totalBy[rarity] or 0})`
			else `({found} / {total})`
	end

	-- the page of cards
	local list = kinds(profile)
	refs.empty.Visible = #list == 0
	refs.empty.Text = if mode == "none"
		then "You hold something toward every one of these."
		else "Break materials to start a recipe."
	local pages = math.max(1, math.ceil(#list / PER_PAGE))
	pageIndex = math.clamp(pageIndex, 1, pages)
	refs.pageLabel.Text = `{pageIndex} / {pages}`
	local owned: { [string]: number } = {}
	for _, hammer in profile.hammers do
		owned[hammer.template] = (owned[hammer.template] or 0) + 1
	end
	local showing: { [string]: boolean } = {}
	for i, card in cards do
		local template = list[(pageIndex - 1) * PER_PAGE + i]
		for _, child in card.preview:GetChildren() do
			child.Parent = nil
		end
		card.template = if template then template.id else nil
		card.frame.Visible = template ~= nil
		if not template then
			continue
		end
		local known = profile.found[template.id] == true
		local picked = template.id == selected
		local grey = mode == "none"
		card.fill.Color = if not known
			then UNKNOWN_FILL
			elseif grey then GREY_FILL
			else Forge.cardFill(template.rarity, Color3.fromHex(template.headColor))
		-- a thin rim in the card's own tone (gold on the picked one)
		card.rim.Color = if picked
			then Color3.fromHex("#FFD650")
			elseif grey then Color3.fromHex("#8C8282")
			elseif known then Forge.rarityText(template.rarity):Lerp(
				Color3.fromHex(template.headColor),
				if template.rarity == "Common" then 0.6 else 0
			)
			else Color3.fromHex("#8C8282")
		card.rim.Transparency = if picked then 0 else 0.55
		Forge.restroke(card.rim, if picked then 3 else 1.5)
		card.glow.Visible = picked
		local ready = Crafting.check(profile, template.id)
		card.ready.Visible = ready
		local progress = Crafting.progress(profile, template.id)
		card.held.Visible = not grey and not ready and progress ~= nil
		card.heldText.Text = `{math.floor((progress or 0) * 100)}%`
		card.owned.Visible = (owned[template.id] or 0) > 0
		card.ownedCount.Text = `x{owned[template.id] or 0}`
		card.boosted.Visible = profile.boost == template.id
		-- every kind shows its model; one not yet found, as a dark silhouette
		local hammer: HammerData = { id = `kind:{template.id}`, template = template.id }
		local shown = Forge.reshow(previews[template.id], hammer, 199 / 138, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 1),
			ZIndex = card.preview.ZIndex,
			Parent = card.preview,
		})
		shown.viewport.ImageColor3 = if not known
			then Color3.new(0, 0, 0)
			elseif grey then GREY_MODEL
			else WHITE
		shown.viewport.ImageTransparency = if not known then 0.3 elseif grey then 0.35 else 0
		previews[template.id] = shown
		showing[template.id] = true
	end
	-- the left panel: the picked hammer's recipe, or the rarities
	local template = if selected then Config.HAMMER_BY_ID[selected] else nil
	refs.recipe.Visible = template ~= nil
	refs.list.Visible = template == nil
	if template then
		showRecipe(template, profile)
	end
	-- only the page's previews are kept
	for id, shown in previews do
		if not showing[id] then
			shown.viewport:Destroy()
			previews[id] = nil
		end
	end
end

function Collection.refresh(profile: Profile)
	refresh(profile)
end

-- Shows the window (or hides it), as Crafting ("some") or No Ingredients
-- ("none"). Switching tabs starts the list over.
function Collection.show(visible: boolean, which: Mode?)
	if root then
		root.Visible = visible
	end
	local want = which or mode
	if want ~= mode then
		mode = want
		pageIndex = 1
		selected = nil
	end
end

function Collection.frame(t: number)
	if not (root and root.Visible) then
		return
	end
	for _, shown in previews do
		Forge.turn(shown, true, t, 0.5, 0.35)
	end
end

return Collection
