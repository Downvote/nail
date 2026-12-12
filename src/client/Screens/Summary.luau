--!strict
-- The end-of-run screen, after the Run Complete mockup: the title, the
-- best hammer the run gave (its preview in a rarity glow, NEW! if it is the
-- first of its kind, its material, rarity, odds and unique effect), how the
-- run went, and along the bottom every hammer the run's materials gave,
-- one card a kind with xN for copies, filtered All / New / Duplicates.
-- Duplicates that auto-sell sold on sight, and drops a full rack couldn't
-- take, are noted under the strip.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local Effects = require(Shared.Logic.Effects)
local Format = require(Shared.Logic.Format)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local Actions = require(Client.Actions)
local Sounds = require(Client.Sounds)

type HammerDrop = Types.HammerDrop
type HammerData = Types.HammerData
type Filter = "all" | "new" | "dupes"
-- One card in the strip: a kind, how many came, and whether it was new.
type Kind = { hammer: HammerData, count: number, new: boolean, dupes: number }

local C = Forge.C
local CREAM = Color3.fromHex("#FFF4EE")
local GOLD_FILL = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromHex("#FFF3B0")),
	ColorSequenceKeypoint.new(0.5, Color3.fromHex("#FFC83D")),
	ColorSequenceKeypoint.new(1, Color3.fromHex("#E98B1A")),
})
local NEW_RED = Color3.fromHex("#E4483A")
local CARD_ASPECT = 0.8

local Summary = {}

local root: Frame
local refs: { [string]: any } = {}
local kinds: { Kind } = {}
local cards: { Frame } = {}
local featuredShown: Forge.Shown? = nil
local filter: Filter = "all"
local token = 0

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
local function label(props: { [string]: any }): TextLabel
	local defaults: { [string]: any } =
		{ FontFace = Forge.Fonts.body, TextStrokeTransparency = 0.6 }
	for key, value in props do
		defaults[key] = value
	end
	return Forge.text(defaults)
end

-- A slanted red NEW! tag.
local function newTag(parent: GuiObject, props: { [string]: any }): TextLabel
	local defaults: { [string]: any } = {
		Rotation = -8,
		Text = "NEW!",
		ZIndex = 6,
		Parent = parent,
	}
	for key, value in props do
		defaults[key] = value
	end
	local tag = Forge.badge(defaults, NEW_RED)
	tag.TextColor3 = CREAM
	tag.FontFace = Forge.Fonts.display
	return tag
end

local function buildTitle()
	local title = Forge.fancyText({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.01),
		Size = UDim2.fromScale(0.5, 0.11),
		Text = "Run Complete",
		Parent = root,
	}, {
		fill = GOLD_FILL,
		outline = Color3.fromHex("#3A1E0C"),
		shadow = Color3.fromHex("#1C0E06"),
		outlineScale = 0.065,
	})
	refs.title = title
	refs.subtitle = Forge.text({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.12),
		Size = UDim2.fromScale(0.5, 0.045),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.title,
		TextColor3 = CREAM,
		TextStrokeTransparency = 0.3,
		Text = "Materials & Hammers Obtained",
		Parent = root,
	})
	for side = -1, 1, 2 do
		Forge.icon("sparkle", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5 + side * 0.25, 0.075),
			Size = UDim2.fromScale(0.06, 0.06),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			Color = Color3.fromHex("#FFE9A6"),
			Accent = Color3.fromHex("#FFC83D"),
			Parent = root,
		})
	end
	Forge.icon("hammer", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.185, 0.07),
		Size = UDim2.fromScale(0.1, 0.1),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Rotation = -20,
		Color = Color3.fromHex("#FFF0C8"),
		Accent = C.goldLight,
		Parent = root,
	})
end

local function buildFeatured()
	-- the hammer itself, in a rarity glow on a round plinth
	local stage = UI.new("Frame", {
		Name = "Stage",
		Position = UDim2.fromScale(0.04, 0.17),
		Size = UDim2.fromScale(0.5, 0.49),
		BackgroundTransparency = 1,
		Parent = root,
	})
	refs.glowHolder = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.9, 1),
		BackgroundTransparency = 1,
		Parent = stage,
	})
	UI.new("Frame", {
		Name = "Plinth",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.88),
		Size = UDim2.fromScale(0.5, 0.12),
		BackgroundColor3 = Color3.fromHex("#2E2326"),
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		Parent = stage,
	}, { UI.corner(1), UI.stroke(C.goldEdge, 2, 0.35) })
	refs.preview = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.48),
		Size = UDim2.fromScale(0.9, 0.95),
		BackgroundTransparency = 1,
		ZIndex = 2,
		Parent = stage,
	})
	refs.stage = stage

	-- the words on the right
	local info = UI.new("Frame", {
		Name = "Info",
		Position = UDim2.fromScale(0.55, 0.19),
		Size = UDim2.fromScale(0.41, 0.47),
		BackgroundTransparency = 1,
		Parent = root,
	})
	refs.info = info
	refs.newTag = newTag(info, {
		Position = UDim2.fromScale(0.02, 0.0),
		Size = UDim2.fromScale(0.17, 0.09),
	})
	refs.name = Forge.text({
		Position = UDim2.fromScale(0.02, 0.09),
		Size = UDim2.fromScale(0.96, 0.12),
		FontFace = Forge.Fonts.display,
		TextColor3 = CREAM,
		TextStrokeTransparency = 0.25,
		Text = "",
		Parent = info,
	})
	refs.material = label({
		Position = UDim2.fromScale(0.02, 0.22),
		Size = UDim2.fromScale(0.96, 0.065),
		FontFace = Forge.Fonts.light,
		TextColor3 = C.muted,
		Text = "",
		Parent = info,
	})
	refs.rarity = Forge.badge({
		Position = UDim2.fromScale(0.02, 0.31),
		Size = UDim2.fromScale(0.3, 0.085),
		Text = "",
		Parent = info,
	}, C.gold)
	refs.odds = label({
		Position = UDim2.fromScale(0.36, 0.315),
		Size = UDim2.fromScale(0.62, 0.075),
		TextColor3 = CREAM,
		Text = "",
		Parent = info,
	})

	local effect = Forge.card({
		Position = UDim2.fromScale(0.0, 0.43),
		Size = UDim2.fromScale(1, 0.34),
		Parent = info,
	})
	label({
		Position = UDim2.fromScale(0.04, 0.05),
		Size = UDim2.fromScale(0.6, 0.2),
		FontFace = Forge.Fonts.display,
		TextColor3 = CREAM,
		Text = "Unique Effect",
		Parent = effect,
	})
	local iconBox = UI.new("Frame", {
		Position = UDim2.fromScale(0.04, 0.32),
		Size = UDim2.fromScale(0.58, 0.58),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = Color3.fromHex("#2A1E22"),
		BorderSizePixel = 0,
		Parent = effect,
	}, { UI.cornerPx(8), UI.stroke(C.line, 1.5, 0.1) })
	refs.effectIcon = Forge.icon("sparkle", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.8, 0.8),
		Parent = iconBox,
	})
	refs.effectName = label({
		Position = UDim2.fromScale(0.25, 0.3),
		Size = UDim2.fromScale(0.72, 0.2),
		TextColor3 = C.goldText,
		Text = "",
		Parent = effect,
	})
	refs.effectText = Forge.text({
		Position = UDim2.fromScale(0.25, 0.52),
		Size = UDim2.fromScale(0.72, 0.42),
		FontFace = Forge.Fonts.light,
		TextColor3 = CREAM,
		TextStrokeTransparency = 1,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Text = "",
		Parent = effect,
	})
	UI.textLimit(17, 8).Parent = refs.effectText

	-- how the run went
	refs.runLine = label({
		Position = UDim2.fromScale(0.0, 0.8),
		Size = UDim2.fromScale(1, 0.08),
		TextColor3 = CREAM,
		RichText = true,
		Text = "",
		Parent = info,
	})
	refs.best = Forge.badge({
		Position = UDim2.fromScale(0.0, 0.9),
		Size = UDim2.fromScale(0.3, 0.08),
		Text = "NEW BEST!",
		Parent = info,
	}, C.gold)
	refs.ending = Forge.badge({
		Position = UDim2.fromScale(0.33, 0.9),
		Size = UDim2.fromScale(0.36, 0.08),
		Text = "",
		Parent = info,
	}, NEW_RED)

	refs.nothing = Forge.text({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.29, 0.42),
		Size = UDim2.fromScale(0.44, 0.05),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.title,
		TextColor3 = C.muted,
		TextStrokeTransparency = 0.5,
		Text = "No materials broken this run.",
		Parent = root,
	})
end

local function styleFilters()
	for id, button in refs.filters do
		local active = id == filter
		local fill = button:FindFirstChildOfClass("UIGradient")
		if fill then
			fill.Color = if active
				then ColorSequence.new(C.goldLight, C.goldDark)
				else ColorSequence.new(Color3.fromHex("#4E3A3E"), Color3.fromHex("#382A2D"))
		end
		Forge.select(button, active)
	end
end

local fillStrip: (animate: boolean) -> ()

local function buildStrip()
	local strip = Forge.panel({
		Name = "Obtained",
		Position = UDim2.fromScale(0.02, 0.675),
		Size = UDim2.fromScale(0.96, 0.235),
		Parent = root,
	})
	Forge.icon("hammers", {
		Position = UDim2.fromScale(0.015, 0.04),
		Size = UDim2.fromScale(0.16, 0.16),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Parent = strip,
	})
	refs.count = label({
		Position = UDim2.fromScale(0.05, 0.04),
		Size = UDim2.fromScale(0.4, 0.16),
		TextColor3 = CREAM,
		Text = "Hammers Obtained",
		Parent = strip,
	})
	refs.filters = {}
	local list: { { id: Filter, x: number } } = {
		{ id = "all", x = 0.53 },
		{ id = "new", x = 0.67 },
		{ id = "dupes", x = 0.81 },
	}
	for _, item in list do
		refs.filters[item.id] = Forge.button(
			{
				Position = UDim2.fromScale(item.x, 0.03),
				Size = UDim2.fromScale(0.13, 0.17),
				Text = "",
				Parent = strip,
			},
			"dark",
			function()
				filter = item.id
				styleFilters()
				fillStrip(false)
			end
		)
	end
	refs.filters.all.Text = "All"
	local row = UI.new("ScrollingFrame", {
		Position = UDim2.fromScale(0.01, 0.25),
		Size = UDim2.fromScale(0.98, 0.72),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		ScrollingDirection = Enum.ScrollingDirection.X,
		ScrollBarThickness = 5,
		ScrollBarImageColor3 = C.line,
		Parent = strip,
	}, {
		UI.new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			Padding = UDim.new(0, 10),
			SortOrder = Enum.SortOrder.LayoutOrder,
			VerticalAlignment = Enum.VerticalAlignment.Center,
		}),
		UI.new("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6) }),
	}) :: ScrollingFrame
	refs.row = row
	refs.note = label({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.98, 1.01),
		Size = UDim2.fromScale(0.6, 0.12),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = C.goldText,
		Text = "",
		Parent = strip,
	})
	refs.empty = Forge.text({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.6),
		Size = UDim2.fromScale(0.8, 0.18),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.light,
		TextColor3 = C.dim,
		TextStrokeTransparency = 1,
		Text = "",
		Parent = strip,
	})
end

local function buildButtons()
	local again = Forge.button(
		{
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.925),
			Size = UDim2.fromScale(0.22, 0.068),
			Text = "Again!",
			Parent = root,
		},
		"yellow",
		function()
			-- the summary closes once the mode moves on (Menu.onModeChanged), so a
			-- refused start leaves it up rather than an empty screen
			Actions.startRun()
		end
	)
	Forge.buttonIcon(again, "play")
	local hammers = Forge.button(
		{
			AnchorPoint = Vector2.new(0, 0),
			Position = UDim2.fromScale(0.62, 0.925),
			Size = UDim2.fromScale(0.16, 0.068),
			Text = "Hammers",
			Parent = root,
		},
		"dark",
		function()
			State.setTab("hammers")
			State.setMode("menu")
		end
	)
	Forge.buttonIcon(hammers, "hammer")
	Forge.button(
		{
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(0.38, 0.925),
			Size = UDim2.fromScale(0.16, 0.068),
			Text = "Continue",
			Parent = root,
		},
		"dark",
		function()
			State.setTab("work")
			State.setMode("menu")
		end
	)
end

function Summary.build(gui: ScreenGui)
	root = UI.new("Frame", {
		Name = "Summary",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.96, 0.96),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 20,
		Parent = gui,
	})
	UI.new("UISizeConstraint", { MaxSize = Vector2.new(1280, 820), Parent = root })
	-- a soft dark wash so the words read over the blurred yard
	UI.new("Frame", {
		Name = "Wash",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1.2, 1.2),
		BackgroundColor3 = Color3.fromHex("#120C0E"),
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		Parent = root,
	})
	buildTitle()
	buildFeatured()
	buildStrip()
	buildButtons()
end

---------------------------------------------------------------------------
-- Showing
---------------------------------------------------------------------------
local function card(kind: Kind, order: number): Frame
	local template = Hammers.template(kind.hammer)
	local color = Forge.rarityColor(template.rarity)
	local frame = UI.new("Frame", {
		LayoutOrder = order,
		Size = UDim2.fromScale(CARD_ASPECT * 0.95, 0.95),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
	}, {
		UI.cornerPx(10),
		UI.new("UIGradient", {
			Color = ColorSequence.new(
				color:Lerp(Color3.fromHex("#2C2023"), 0.55),
				color:Lerp(Color3.fromHex("#1C1416"), 0.8)
			),
			Rotation = 90,
		}),
		UI.stroke(color:Lerp(Color3.new(1, 1, 1), 0.15), 2, 0),
	}) :: Frame
	Forge.showHammer(kind.hammer, 1, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.03),
		Size = UDim2.fromScale(0.92, 0.6),
		Parent = frame,
	})
	label({
		Position = UDim2.fromScale(0.04, 0.64),
		Size = UDim2.fromScale(0.92, 0.17),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		TextColor3 = CREAM,
		Text = template.name,
		Parent = frame,
	})
	label({
		Position = UDim2.fromScale(0.04, 0.82),
		Size = UDim2.fromScale(0.92, 0.12),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Forge.Fonts.light,
		TextColor3 = CREAM,
		Text = Format.chance(template.chance),
		Parent = frame,
	})
	if kind.new and filter ~= "dupes" then
		newTag(frame, {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1.02, -0.03),
			Size = UDim2.fromScale(0.5, 0.13),
		})
	end
	local copies = if filter == "dupes" then kind.dupes elseif filter == "new" then 1 else kind.count
	if copies > 1 then
		label({
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.fromScale(0.96, 0.63),
			Size = UDim2.fromScale(0.4, 0.14),
			TextXAlignment = Enum.TextXAlignment.Right,
			FontFace = Forge.Fonts.display,
			TextColor3 = CREAM,
			TextStrokeTransparency = 0.2,
			Text = `×{copies}`,
			ZIndex = 4,
			Parent = frame,
		})
	end
	return frame
end

function fillStrip(animate: boolean)
	for _, old in cards do
		old:Destroy()
	end
	table.clear(cards)
	token += 1
	local mine = token
	local shown = 0
	for _, kind in kinds do
		local include = filter == "all"
			or (filter == "new" and kind.new)
			or (filter == "dupes" and kind.dupes > 0)
		if not include then
			continue
		end
		shown += 1
		local frame = card(kind, shown)
		table.insert(cards, frame)
		if animate then
			local index = shown
			task.delay(0.5 + (index - 1) * 0.1, function()
				if mine ~= token or not root.Visible then
					return
				end
				frame.Parent = refs.row
				UI.pop(frame, 1.2)
				if index <= 10 then
					Sounds.play("coin", 1 + index * 0.05)
				end
			end)
		else
			frame.Parent = refs.row
		end
	end
	refs.empty.Visible = shown == 0
	refs.empty.Text = if #kinds == 0
		then "Break a material to get its hammer."
		elseif filter == "new" then "Nothing new this time."
		else "No duplicates this time."
end

-- Groups the drops into kinds, rarest first.
local function group(drops: { HammerDrop }): { Kind }
	local byTemplate: { [string]: Kind } = {}
	local list: { Kind } = {}
	for _, drop in drops do
		local kind = byTemplate[drop.hammer.template]
		if not kind then
			kind = { hammer = drop.hammer, count = 0, new = false, dupes = 0 }
			byTemplate[drop.hammer.template] = kind
			table.insert(list, kind)
		end
		kind.count += 1
		if drop.new then
			kind.new = true
		else
			kind.dupes += 1
		end
	end
	table.sort(list, function(a, b)
		return Hammers.compare(a.hammer, b.hammer)
	end)
	return list
end

local function showFeatured(kind: Kind?)
	local has = kind ~= nil
	refs.info.Visible = has
	refs.stage.Visible = has
	refs.nothing.Visible = not has
	if featuredShown then
		featuredShown.viewport:Destroy()
		featuredShown = nil
	end
	for _, child in refs.glowHolder:GetChildren() do
		child:Destroy()
	end
	if not kind then
		return
	end
	local template = Hammers.template(kind.hammer)
	local color = Forge.rarityColor(template.rarity)
	featuredShown = Forge.showHammer(kind.hammer, 1.1, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		Parent = refs.preview,
	})
	Forge.glow(refs.glowHolder, color, 1)
	refs.newTag.Visible = kind.new
	refs.name.Text = template.name
	refs.name.TextColor3 = if template.rarity == "Common"
		then CREAM
		else color:Lerp(Color3.new(1, 1, 1), 0.35)
	local material = if template.material then Config.MATERIAL_BY_ID[template.material] else nil
	refs.material.Text = `Material: {if material then material.name else "None"}`
	refs.rarity.Text = template.rarity
	Forge.styleBadge(refs.rarity, color)
	refs.odds.Text = Format.chance(template.chance)
	local title = Effects.title(template.effects, template.effectName)
	local lines = {}
	for _, effect in template.effects do
		table.insert(lines, Effects.describe(effect))
	end
	refs.effectName.Text = title or "None"
	refs.effectText.Text = if #lines > 0
		then table.concat(lines, " ")
		else "A plain hammer. Rarer materials give hammers with special effects."
	Forge.recolorIcon(
		refs.effectIcon,
		if title then color else C.dim,
		if title then C.goldText else C.dim
	)
	UI.pop(refs.stage, 0.6)
	UI.pop(refs.info, 0.85)
	if kind.new then
		local scale = refs.newTag:FindFirstChildOfClass("UIScale")
			or UI.new("UIScale", { Parent = refs.newTag })
		scale.Scale = 1.6
		TweenService:Create(scale, UI.Tweens.pop, { Scale = 1 }):Play()
	end
end

function Summary.show(summary: Types.RunSummary)
	local drops = summary.drops or {}
	kinds = group(drops)
	filter = "all"
	styleFilters()

	-- the featured hammer: the rarest new one, else the rarest of all
	local featured: Kind? = nil
	for _, kind in kinds do
		if kind.new then
			featured = kind
			break
		end
	end
	featured = featured or kinds[1]
	showFeatured(featured)

	local newCount, dupeCount, soldCount, soldTotal = 0, 0, 0, 0
	for _, drop in drops do
		if drop.new then
			newCount += 1
		else
			dupeCount += 1
		end
		local sold = drop.sold
		if sold then
			soldCount += 1
			soldTotal += sold
		end
	end
	refs.count.Text = `Hammers Obtained ({#drops})`
	refs.filters.new.Text = `New ({newCount})`
	refs.filters.dupes.Text = `Duplicates ({dupeCount})`

	refs.subtitle.Text = if summary.tornOut
		then "The boss tore the nail out!"
		elseif summary.snapped then "Your nail snapped!"
		else "Materials & Hammers Obtained"
	refs.runLine.Text = `Nail <font color="#F9D266">{summary.level}</font>  ·  `
		.. `<font color="#F9D266">{Format.depth(summary.totalDepth)}</font> deep  ·  `
		.. `<font color="#F9D266">+{Format.number(summary.coinsEarned)}</font> coins`
	refs.best.Visible = summary.newBest
	refs.ending.Visible = summary.snapped or summary.tornOut
	refs.ending.Text = if summary.tornOut then "TORN OUT" else "SNAPPED"

	local kept = summary.kept or 0
	local notes = {}
	if soldCount > 0 then
		table.insert(
			notes,
			`{soldCount} duplicate{if soldCount == 1 then "" else "s"} sold +{Format.number(
				soldTotal
			)}`
		)
	end
	if kept > 0 then
		table.insert(notes, `Rack full: {kept} sold`)
	end
	refs.note.Text = table.concat(notes, "   ·   ")

	UI.show(root, true)
	fillStrip(true)
	if featured and featured.new then
		Sounds.play("reward", 1.1)
	elseif summary.newBest then
		Sounds.play("reward", 1.3)
	end
end

function Summary.hide()
	token += 1
	if root then
		root.Visible = false
	end
end

function Summary.frame(t: number)
	if root and root.Visible then
		Forge.turn(featuredShown, true, t, 0.7, 0.55)
	end
end

return Summary
