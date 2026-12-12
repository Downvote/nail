--!strict
-- The Collection tab of the Hammers page, after the mockup: every hammer
-- there is. On the left, All and each rarity with how many of it you have
-- found; on the right a 3 x 3 page of hammer cards, each tinted and rimmed
-- by its rarity. A hammer you haven't found is a "?". Picking a card gives
-- it the gold glow rim and a small tip over it with its name, rarity and
-- chance.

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

type Card = {
	frame: Frame,
	fill: UIGradient,
	preview: Frame,
	unknown: TextLabel,
	template: string?,
}
type FilterRow = { frame: TextButton, name: TextLabel, count: TextLabel }

local C = Forge.C
local CREAM = Color3.fromHex("#FFF4EE")
local PER_PAGE = 9
local CARD_ASPECT = 1.15

local Collection = {}

local root: Frame
local filter: string? = nil -- a rarity id, or nil for All
local pageIndex = 1
local selected: string? = nil -- template id
local profileNow: Profile? = nil
local cards: { Card } = {}
local previews: { [string]: Forge.Shown } = {}
local rows: { [string]: FilterRow } = {}
local refs: { [string]: any } = {}

local refresh: (profile: Profile) -> ()

local function label(props: { [string]: any }): TextLabel
	local defaults: { [string]: any } =
		{ FontFace = Forge.Fonts.body, TextStrokeTransparency = 0.7 }
	for key, value in props do
		defaults[key] = value
	end
	return Forge.text(defaults)
end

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

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
local function filterRow(parent: Frame, key: string, index: number, rarity: string?): FilterRow
	local isAll = rarity == nil
	local color = if rarity then Forge.rarityColor(rarity) else CREAM
	local button = UI.new("TextButton", {
		Name = key,
		Position = UDim2.fromScale(0.05, if isAll then 0.04 else 0.155 + (index - 1) * 0.1),
		Size = UDim2.fromScale(0.9, if isAll then 0.085 else 0.085),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "",
		Parent = parent,
	}, {
		UI.cornerPx(10),
		UI.new("UIGradient", {
			Name = "Fill",
			Color = ColorSequence.new(C.goldLight, C.goldDark),
			Rotation = 90,
		}),
	}) :: TextButton
	button.Activated:Connect(function()
		if filter ~= rarity then
			Sounds.play("click", 1.4)
			filter = rarity
			pageIndex = 1
			redraw()
		end
	end)
	if isAll then
		Forge.icon("chest", {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.05, 0.5),
			Size = UDim2.fromScale(0.62, 0.62),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			ZIndex = button.ZIndex + 1,
			Parent = button,
		})
	else
		-- a little diamond in the rarity's colour
		UI.new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.09, 0.5),
			Size = UDim2.fromScale(0.36, 0.36),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			Rotation = 45,
			BackgroundColor3 = color,
			BorderSizePixel = 0,
			Parent = button,
		}, { UI.cornerPx(2), UI.stroke(color:Lerp(Color3.new(1, 1, 1), 0.55), 1.5, 0) })
	end
	local name = label({
		Position = UDim2.fromScale(0.2, 0.17),
		Size = UDim2.fromScale(0.46, 0.66),
		FontFace = if isAll then Forge.Fonts.title else Forge.Fonts.body,
		TextColor3 = color,
		Text = rarity or "All",
		ZIndex = button.ZIndex + 1,
		Parent = button,
	})
	local count = label({
		Position = UDim2.fromScale(0.64, 0.2),
		Size = UDim2.fromScale(0.32, 0.6),
		TextXAlignment = Enum.TextXAlignment.Right,
		FontFace = Forge.Fonts.light,
		TextColor3 = CREAM,
		Text = "",
		ZIndex = button.ZIndex + 1,
		Parent = button,
	})
	UI.textLimit(if isAll then 26 else 22, 8).Parent = name
	UI.textLimit(20, 8).Parent = count
	return { frame = button, name = name, count = count }
end

local function buildList(parent: Frame)
	local left = Forge.panel({
		Name = "Rarities",
		Size = UDim2.fromScale(0.33, 1),
		Parent = parent,
	})
	rows.all = filterRow(left, "All", 0, nil)
	UI.new("Frame", {
		Position = UDim2.fromScale(0.07, 0.137),
		Size = UDim2.new(0.86, 0, 0, 1),
		BackgroundColor3 = Color3.fromHex("#8A6E5C"),
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		Parent = left,
	})
	for i, rarity in Config.RARITIES do
		rows[rarity.id] = filterRow(left, rarity.id, i, rarity.id)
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

local function buildCard(grid: Frame, index: number): Card
	local frame = UI.new("Frame", {
		Name = `Card{index}`,
		LayoutOrder = index,
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.06,
		BorderSizePixel = 0,
		Parent = grid,
	}, { UI.cornerPx(12) }) :: Frame
	local fill =
		UI.new("UIGradient", { Name = "Fill", Rotation = 90, Parent = frame }) :: UIGradient
	local preview = UI.new("Frame", {
		Name = "Preview",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.92, 0.92),
		BackgroundTransparency = 1,
		Parent = frame,
	}) :: Frame
	local unknown = label({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.6, 0.6),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.display,
		TextColor3 = Color3.fromHex("#8F8086"),
		TextStrokeTransparency = 0.6,
		Text = "?",
		Parent = frame,
	})
	local card: Card = { frame = frame, fill = fill, preview = preview, unknown = unknown }
	local hit = UI.new("TextButton", {
		Name = "Hit",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		ZIndex = frame.ZIndex + 2,
		Parent = frame,
	}) :: TextButton
	hit.Activated:Connect(function()
		pick(card)
	end)
	return card
end

local function buildGrid(parent: Frame)
	local right = Forge.panel({
		Name = "Grid",
		Position = UDim2.fromScale(0.345, 0),
		Size = UDim2.fromScale(0.655, 1),
		Parent = parent,
	})
	local grid = UI.new("Frame", {
		Name = "Cards",
		Position = UDim2.fromScale(0.05, 0.045),
		Size = UDim2.fromScale(0.9, 0.79),
		BackgroundTransparency = 1,
		Parent = right,
	}) :: Frame
	UI.new("UIGridLayout", {
		CellSize = UDim2.fromScale(0.305, 0.3),
		CellPadding = UDim2.fromScale(0.0425, 0.05),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		Parent = grid,
	})
	for i = 1, PER_PAGE do
		table.insert(cards, buildCard(grid, i))
	end
	refs.grid = grid

	-- pager: < 1 / 3 >
	local function pagerButton(x: number, icon: string, step: number)
		local button = Forge.button(
			{
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(x, 0.915),
				Size = UDim2.fromScale(0.15, 0.075),
				Text = "",
				Parent = right,
			},
			"tab",
			function()
				pageIndex += step
				redraw()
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
	pagerButton(0.27, "back", -1)
	pagerButton(0.73, "next", 1)
	refs.pageLabel = label({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.915),
		Size = UDim2.fromScale(0.2, 0.06),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.title,
		TextColor3 = CREAM,
		Text = "1 / 1",
		Parent = right,
	})

	-- the tip over the picked card
	local tip = UI.new("Frame", {
		Name = "Tip",
		AnchorPoint = Vector2.new(0.5, 1),
		Size = UDim2.fromOffset(220, 64),
		BackgroundColor3 = Color3.fromHex("#1A1316"),
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 20,
		Parent = right,
	}, { UI.cornerPx(10), UI.stroke(C.goldEdge, 1.5, 0.1) }) :: Frame
	refs.tip = tip
	refs.tipName = label({
		Position = UDim2.fromScale(0.06, 0.08),
		Size = UDim2.fromScale(0.88, 0.46),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.title,
		TextColor3 = CREAM,
		TextStrokeTransparency = 0.5,
		Text = "",
		ZIndex = 21,
		Parent = tip,
	})
	refs.tipLine = label({
		Position = UDim2.fromScale(0.06, 0.55),
		Size = UDim2.fromScale(0.88, 0.36),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.light,
		TextColor3 = CREAM,
		Text = "",
		ZIndex = 21,
		Parent = tip,
	})
end

function Collection.build(parent: Frame)
	-- kept in the mockup's proportions and centred on wide screens
	root = UI.new("Frame", {
		Name = "Collection",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.135),
		Size = UDim2.fromScale(0.96, 0.85),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = parent,
	}) :: Frame
	UI.new("UIAspectRatioConstraint", { AspectRatio = 1.85, Parent = root })
	buildList(root)
	buildGrid(root)
end

---------------------------------------------------------------------------
-- Showing
---------------------------------------------------------------------------
local function placeTip(card: Card, template: HammerTemplate, known: boolean)
	local tip = refs.tip :: Frame
	local panel = tip.Parent :: Frame
	local at = card.frame.AbsolutePosition - panel.AbsolutePosition
	tip.Position = UDim2.fromOffset(at.X + card.frame.AbsoluteSize.X / 2, at.Y - 6)
	local color = Forge.rarityColor(template.rarity)
	refs.tipName.Text = if known then template.name else "???"
	refs.tipLine.Text = `{template.rarity}  ·  {Format.chance(template.chance)}`
	refs.tipLine.TextColor3 = color:Lerp(Color3.new(1, 1, 1), 0.25)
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
		local fill = row.frame:FindFirstChild("Fill")
		if fill and fill:IsA("UIGradient") then
			fill.Enabled = active
		end
		row.name.TextColor3 = if active
			then Color3.fromHex("#3A230C")
			elseif rarity then Forge.rarityColor(rarity)
			else CREAM
		row.name.TextStrokeTransparency = if active then 1 else 0.7
		row.count.TextColor3 = if active then Color3.fromHex("#3A230C") else CREAM
		row.count.Text = if rarity
			then `({foundBy[rarity] or 0} / {totalBy[rarity] or 0})`
			else `({found} / {total})`
	end

	-- the page of cards
	local list = kinds()
	local pages = math.max(1, math.ceil(#list / PER_PAGE))
	pageIndex = math.clamp(pageIndex, 1, pages)
	refs.pageLabel.Text = `{pageIndex} / {pages}`
	local tipFor: (() -> ())? = nil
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
		local own = Color3.fromHex(template.headColor)
		card.fill.Color = if known
			then Forge.rarityFill(template.rarity, own)
			else ColorSequence.new(Color3.fromHex("#2E2427"), Color3.fromHex("#1F181A"))
		card.unknown.Visible = not known
		if template.id == selected then
			Forge.glowRim(card.frame)
			tipFor = function()
				placeTip(card, template, known)
			end
		elseif known then
			Forge.rarityRim(card.frame, template.rarity)
		else
			if card.frame:GetAttribute("RimKey") ~= "unknown" then
				card.frame:SetAttribute("RimKey", "unknown")
				Forge.rim(card.frame, ColorSequence.new(C.lineSoft), 1.5, 0, 0.2)
				local halo = card.frame:FindFirstChild("Halo")
				if halo then
					halo:Destroy()
				end
			end
		end
		if known then
			local hammer: HammerData = { id = `kind:{template.id}`, template = template.id }
			previews[template.id] = Forge.reshow(previews[template.id], hammer, CARD_ASPECT, {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(1, 1),
				Parent = card.preview,
			})
			showing[template.id] = true
		end
	end
	refs.tip.Visible = false
	if tipFor then
		-- after the layout has placed the cards
		task.defer(tipFor)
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
