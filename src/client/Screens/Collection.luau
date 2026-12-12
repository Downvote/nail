--!strict
-- The Collection tab of the Hammers page, after its reference: every hammer
-- there is. On the left, All and each rarity with how many of it you have
-- found (picking one filters the cards); on the right a 3 x 3 page of
-- hammer cards, commonest first, each tinted by its rarity (Commons by
-- their own colour). A hammer you haven't found is its dark silhouette on a
-- grey card. Picking a card gives it a gold glow rim and a tip with its
-- name, rarity and chance.
--
-- Everything is placed in the reference's pixels (Forge.box on the
-- 1672 x 941 screen), like the rest of the Hammers page.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Format = require(Shared.Logic.Format)

local Client = script.Parent.Parent
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Sounds = require(Client.Sounds)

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
	template: string?,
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

local Collection = {}

local root: Frame? = nil
local filter: string? = nil -- a rarity id, or nil for All
local pageIndex = 1
local selected: string? = nil -- template id
local profileNow: Profile? = nil
local cards: { Card } = {}
local previews: { [string]: Forge.Shown } = {}
local rows: { [string]: FilterRow } = {}
local refs: { [string]: any } = {}

local refresh: (profile: Profile) -> ()

local function redraw()
	if profileNow then
		refresh(profileNow)
	end
end

-- The hammers on show: every kind, or one rarity's, commonest first.
local function kinds(): { HammerTemplate }
	local list: { HammerTemplate } = {}
	for _, template in Config.HAMMERS do
		if not filter or template.rarity == filter then
			table.insert(list, template)
		end
	end
	table.sort(list, function(a, b)
		if a.chance ~= b.chance then
			return a.chance < b.chance
		end
		return a.id < b.id
	end)
	return list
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
	local card: Card =
		{ frame = frame, fill = fill, rim = rim, glow = glow, preview = preview, rect = rect }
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
	refs.pageLabel = Forge.title(
		Forge.box(RIGHT, 990, 735, 1176, 772, {
			TextXAlignment = Enum.TextXAlignment.Center,
			Text = "1 / 1",
			Parent = panel,
		}),
		2.5,
		3
	)

	-- the tip by the picked card
	local tip = Forge.inset(
		Forge.box(
			SCREEN,
			0,
			0,
			280,
			66,
			{ Name = "Tip", Visible = false, ZIndex = 20, Parent = holder }
		),
		Color3.fromHex("#1C1315"),
		Color3.fromHex("#E8A848"),
		12,
		2
	)
	refs.tip = tip
	local tipRect = Forge.rect(0, 0, 280, 66)
	refs.tipName = word(tip, tipRect, 14, 7, 266, 36, {
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "",
		ZIndex = 21,
	}, 2)
	refs.tipLine = word(tip, tipRect, 14, 38, 266, 59, {
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.softHeavy,
		Text = "",
		ZIndex = 21,
	}, 1)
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
	buildGrid(holder)
end

---------------------------------------------------------------------------
-- Showing
---------------------------------------------------------------------------
-- The tip over the picked card (under it, for the top row).
local function placeTip(card: Card, template: HammerTemplate, known: boolean)
	local tip = refs.tip :: Frame
	local r = card.rect
	local cx = (r.x0 + r.x1) / 2
	local top = if r.y0 < 300 then r.y1 + 8 else r.y0 - 74
	tip.Position, tip.Size = Forge.at(SCREEN, cx - 140, top, cx + 140, top + 66)
	refs.tipName.Text = if known then template.name else "???"
	refs.tipLine.Text = `{template.rarity}  ·  {Format.chance(template.chance)}`
	refs.tipLine.TextColor3 = Forge.rarityText(template.rarity)
	tip.Visible = true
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
	local list = kinds()
	local pages = math.max(1, math.ceil(#list / PER_PAGE))
	pageIndex = math.clamp(pageIndex, 1, pages)
	refs.pageLabel.Text = `{pageIndex} / {pages}`
	refs.tip.Visible = false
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
		card.fill.Color = if known
			then Forge.cardFill(template.rarity, Color3.fromHex(template.headColor))
			else UNKNOWN_FILL
		-- a thin rim in the card's own tone (gold on the picked one)
		card.rim.Color = if picked
			then Color3.fromHex("#FFD650")
			elseif known then Forge.rarityText(template.rarity):Lerp(
				Color3.fromHex(template.headColor),
				if template.rarity == "Common" then 0.6 else 0
			)
			else Color3.fromHex("#8C8282")
		card.rim.Transparency = if picked then 0 else 0.55
		Forge.restroke(card.rim, if picked then 3 else 1.5)
		card.glow.Visible = picked
		if picked then
			placeTip(card, template, known)
		end
		-- every kind shows its model; one not yet found, as a dark silhouette
		local hammer: HammerData = { id = `kind:{template.id}`, template = template.id }
		local shown = Forge.reshow(previews[template.id], hammer, 199 / 138, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 1),
			ZIndex = card.preview.ZIndex,
			Parent = card.preview,
		})
		shown.viewport.ImageColor3 = if known then WHITE else Color3.new(0, 0, 0)
		shown.viewport.ImageTransparency = if known then 0 else 0.3
		previews[template.id] = shown
		showing[template.id] = true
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

function Collection.show(visible: boolean)
	if root then
		root.Visible = visible
	end
	if not visible and refs.tip then
		refs.tip.Visible = false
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
