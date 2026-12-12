--!strict
-- The end-of-run screen, after the Run Complete mockup, kept uncluttered:
-- the title and how the run ended, the best hammer the run gave turning in
-- a rarity glow inside a gold ring (NEW! if it is the first of its kind),
-- a card with its name, rarity and unique effect over the run's nail, depth
-- and coins, and the three buttons on a tray along the bottom. The rest of
-- the run's hammers are in the Hammers tab (Recent).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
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

local C = Forge.C
local CREAM = Color3.fromHex("#FFF4EE")
local GOLD_FILL = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromHex("#FFF3B0")),
	ColorSequenceKeypoint.new(0.5, Color3.fromHex("#FFC83D")),
	ColorSequenceKeypoint.new(1, Color3.fromHex("#E98B1A")),
})
local NEW_RED = Color3.fromHex("#E4483A")
local LINE_GOLD = Color3.fromHex("#E8B45A")

local Summary = {}

local root: Frame
local refs: { [string]: any } = {}
local featuredShown: Forge.Shown? = nil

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

-- A fine gold line that fades out toward `fade` (0 or 1), ending in a
-- little diamond at the other end.
local function flourish(x: number, y: number, width: number, fade: number)
	local line = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(x, y),
		Size = UDim2.new(width, 0, 0, 2),
		BackgroundColor3 = LINE_GOLD,
		BorderSizePixel = 0,
		Parent = root,
	}, {
		UI.new("UIGradient", {
			Transparency = if fade == 0 then NumberSequence.new(1, 0) else NumberSequence.new(0, 1),
		}),
	})
	UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(if fade == 0 then 1 else 0, 0.5),
		Size = UDim2.fromOffset(8, 8),
		Rotation = 45,
		BackgroundColor3 = LINE_GOLD,
		BorderSizePixel = 0,
		Parent = line,
	})
end

local function buildTitle()
	refs.title = Forge.fancyText({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.015),
		Size = UDim2.fromScale(0.46, 0.115),
		Text = "Run Complete",
		Parent = root,
	}, {
		fill = GOLD_FILL,
		outline = Color3.fromHex("#3A1E0C"),
		shadow = Color3.fromHex("#1C0E06"),
		outlineScale = 0.065,
	})
	Forge.icon("hammer", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.235, 0.07),
		Size = UDim2.fromScale(0.095, 0.095),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Color = Color3.fromHex("#FFE2A0"),
		Accent = C.goldLight,
		Parent = root,
	})
	Forge.icon("sparkle", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.765, 0.075),
		Size = UDim2.fromScale(0.05, 0.05),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Color = Color3.fromHex("#FFE9A6"),
		Accent = Color3.fromHex("#FFC83D"),
		Parent = root,
	})
	refs.subtitle = Forge.text({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.128),
		Size = UDim2.fromScale(0.26, 0.048),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = Font.new(
			"rbxasset://fonts/families/RobotoCondensed.json",
			Enum.FontWeight.Bold,
			Enum.FontStyle.Italic
		),
		TextColor3 = CREAM,
		TextStrokeTransparency = 0.35,
		Text = "",
		Parent = root,
	})
	flourish(0.31, 0.152, 0.1, 0)
	flourish(0.69, 0.152, 0.1, 1)
end

local function buildStage()
	-- the hammer, turning in a rarity glow inside a gold ring
	local stage = UI.new("Frame", {
		Name = "Stage",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.29, 0.485),
		Size = UDim2.fromScale(0.56, 0.56),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundTransparency = 1,
		Parent = root,
	})
	refs.glowHolder = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Parent = stage,
	})
	local ring = UI.new("Frame", {
		Name = "Ring",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.92, 0.92),
		BackgroundTransparency = 1,
		Parent = stage,
	}, { UI.corner(1) })
	-- the ring's glint runs round it: the animated special rim
	Forge.rim(ring, Forge.RIM_GOLD, 2, 45, 0.25)
	refs.ring = ring
	refs.preview = UI.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.95, 0.95),
		BackgroundTransparency = 1,
		ZIndex = 2,
		Parent = stage,
	})
	for _, spot in
		{ { 0.1, 0.12, 0.09 }, { 0.86, 0.2, 0.08 }, { 0.06, 0.62, 0.07 }, { 0.92, 0.66, 0.09 } }
	do
		Forge.icon("sparkle", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(spot[1], spot[2]),
			Size = UDim2.fromScale(spot[3], spot[3]),
			Color = Color3.fromHex("#FFF1C2"),
			Accent = Color3.fromHex("#FFD36A"),
			ZIndex = 3,
			Parent = stage,
		})
	end
	refs.stage = stage
end

local function statItem(parent: GuiObject, x: number, icon: string): TextLabel
	Forge.icon(icon, {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(x, 0.5),
		Size = UDim2.fromScale(0.7, 0.7),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Color = if icon == Forge.COIN then nil else Color3.fromHex("#FFE2A0"),
		Accent = if icon == Forge.COIN then nil else C.goldLight,
		Parent = parent,
	})
	return label({
		Position = UDim2.fromScale(x + 0.085, 0.12),
		Size = UDim2.fromScale(0.22, 0.76),
		FontFace = Forge.Fonts.title,
		TextColor3 = CREAM,
		TextStrokeTransparency = 0.5,
		Text = "",
		Parent = parent,
	})
end

local function buildCard()
	local card = Forge.panel({
		Name = "Card",
		Position = UDim2.fromScale(0.535, 0.245),
		Size = UDim2.fromScale(0.41, 0.52),
		Parent = root,
	})
	Forge.rim(card, Forge.RIM_GOLD, 2, 30, 0.2)
	refs.card = card
	local tag = Forge.badge({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.1, 0.0),
		Size = UDim2.fromScale(0.2, 0.11),
		Rotation = -8,
		Text = "NEW!",
		ZIndex = 6,
		Parent = card,
	}, NEW_RED)
	tag.TextColor3 = CREAM
	tag.FontFace = Forge.Fonts.display
	refs.newTag = tag
	refs.name = Forge.text({
		Position = UDim2.fromScale(0.07, 0.09),
		Size = UDim2.fromScale(0.86, 0.15),
		FontFace = Forge.Fonts.display,
		TextColor3 = CREAM,
		TextStrokeTransparency = 0.25,
		Text = "",
		Parent = card,
	})
	refs.rarity = Forge.badge({
		Position = UDim2.fromScale(0.07, 0.27),
		Size = UDim2.fromScale(0.3, 0.09),
		Text = "",
		Parent = card,
	}, C.gold)

	local effect = Forge.card({
		Position = UDim2.fromScale(0.07, 0.41),
		Size = UDim2.fromScale(0.86, 0.3),
		Parent = card,
	})
	local iconBox = UI.new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.035, 0.5),
		Size = UDim2.fromScale(0.74, 0.74),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundColor3 = Color3.fromHex("#241A1E"),
		BorderSizePixel = 0,
		Parent = effect,
	}, { UI.cornerPx(8), UI.stroke(C.line, 1.5, 0.1) })
	refs.effectIcon = Forge.icon("sparkle", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.78, 0.78),
		Parent = iconBox,
	})
	refs.effectName = label({
		Position = UDim2.fromScale(0.27, 0.12),
		Size = UDim2.fromScale(0.7, 0.32),
		FontFace = Forge.Fonts.title,
		TextColor3 = C.goldText,
		Text = "",
		Parent = effect,
	})
	refs.effectText = Forge.text({
		Position = UDim2.fromScale(0.27, 0.46),
		Size = UDim2.fromScale(0.7, 0.46),
		FontFace = Forge.Fonts.light,
		TextColor3 = CREAM,
		TextStrokeTransparency = 1,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Text = "",
		Parent = effect,
	})
	UI.textLimit(18, 8).Parent = refs.effectText

	UI.new("Frame", {
		Position = UDim2.fromScale(0.05, 0.775),
		Size = UDim2.new(0.9, 0, 0, 1),
		BackgroundColor3 = Color3.fromHex("#8A6E5C"),
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
		Parent = card,
	})
	local stats = UI.new("Frame", {
		Position = UDim2.fromScale(0.07, 0.81),
		Size = UDim2.fromScale(0.86, 0.13),
		BackgroundTransparency = 1,
		Parent = card,
	})
	refs.nail = statItem(stats, 0.0, "hammer")
	refs.depth = statItem(stats, 0.34, "arrowdown")
	refs.coins = statItem(stats, 0.68, Forge.COIN)
	refs.coins.TextColor3 = C.goldText
end

local function buildTray()
	-- a long rounded tray along the bottom with a gold rim
	local tray = Forge.panel({
		Name = "Tray",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.82),
		Size = UDim2.fromScale(0.86, 0.15),
		Parent = root,
	})
	local corner = tray:FindFirstChildOfClass("UICorner")
	if corner then
		corner.CornerRadius = UDim.new(0.5, 0)
	end
	Forge.rim(tray, Forge.RIM_GOLD, 2, 30, 0.15)
	local again = Forge.button(
		{
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.27, 0.6),
			Text = "Again!",
			Parent = tray,
		},
		"yellow",
		function()
			-- the summary closes once the mode moves on (Menu.onModeChanged), so a
			-- refused start leaves it up rather than an empty screen
			Actions.startRun()
		end
	)
	Forge.buttonIcon(again, "play")
	Forge.button(
		{
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(0.345, 0.5),
			Size = UDim2.fromScale(0.21, 0.5),
			Text = "Continue",
			Parent = tray,
		},
		"tab",
		function()
			State.setTab("work")
			State.setMode("menu")
		end
	)
	local hammers = Forge.button(
		{
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.655, 0.5),
			Size = UDim2.fromScale(0.21, 0.5),
			Text = "Hammers",
			Parent = tray,
		},
		"tab",
		function()
			State.setTab("hammers")
			State.setMode("menu")
		end
	)
	Forge.buttonIcon(hammers, "hammer")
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
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
		Parent = root,
	})
	buildTitle()
	buildStage()
	buildCard()
	buildTray()
end

---------------------------------------------------------------------------
-- Showing
---------------------------------------------------------------------------
-- The hammer to feature: the rarest new kind, else the rarest of all,
-- else (nothing broke) the one you swung.
local function pick(drops: { HammerDrop }): (HammerData?, boolean)
	local best: HammerData? = nil
	local bestNew: HammerData? = nil
	for _, drop in drops do
		if not best or Hammers.compare(drop.hammer, best) then
			best = drop.hammer
		end
		if drop.new and (not bestNew or Hammers.compare(drop.hammer, bestNew)) then
			bestNew = drop.hammer
		end
	end
	if bestNew then
		return bestNew, true
	elseif best then
		return best, false
	end
	local profile = State.profile
	return if profile then Hammers.equipped(profile) else nil, false
end

-- The first sentence of a description: the card keeps it short.
local function firstSentence(text: string): string
	local stop = string.find(text, "%. ")
	return if stop then string.sub(text, 1, stop) else text
end

local function showFeatured(hammer: HammerData?, new: boolean)
	refs.stage.Visible = hammer ~= nil
	refs.card.Visible = hammer ~= nil
	if featuredShown then
		featuredShown.viewport:Destroy()
		featuredShown = nil
	end
	for _, child in refs.glowHolder:GetChildren() do
		child:Destroy()
	end
	if not hammer then
		return
	end
	local template = Hammers.template(hammer)
	local color = Forge.rarityColor(template.rarity)
	featuredShown = Forge.showHammer(hammer, 1.1, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		Parent = refs.preview,
	})
	Forge.glow(refs.glowHolder, color, 1)
	refs.newTag.Visible = new
	refs.name.Text = template.name
	refs.rarity.Text = template.rarity
	Forge.styleBadge(refs.rarity, color)
	local title = Effects.title(template.effects, template.effectName)
	local first = template.effects[1]
	refs.effectName.Text = title or "No special effect"
	refs.effectText.Text = if first
		then firstSentence(Effects.describe(first))
		else "Rarer materials give hammers with special effects."
	Forge.recolorIcon(
		refs.effectIcon,
		if title then color else C.dim,
		if title then C.goldText else C.dim
	)
	UI.pop(refs.stage, 0.6)
	UI.pop(refs.card, 0.85)
	if new then
		local scale = refs.newTag:FindFirstChildOfClass("UIScale")
			or UI.new("UIScale", { Parent = refs.newTag })
		scale.Scale = 1.6
		TweenService:Create(scale, UI.Tweens.pop, { Scale = 1 }):Play()
	end
end

function Summary.show(summary: Types.RunSummary)
	local featured, new = pick(summary.drops or {})
	showFeatured(featured, new)
	refs.subtitle.Text = if summary.tornOut
		then "The boss tore the nail out!"
		elseif summary.snapped then "Your nail snapped!"
		elseif summary.newBest then "A new best!"
		else "Well hammered!"
	refs.nail.Text = `Nail {summary.level}`
	refs.depth.Text = Format.depth(summary.totalDepth)
	refs.coins.Text = `+{Format.number(summary.coinsEarned)}`
	UI.show(root, true)
	if new then
		Sounds.play("reward", 1.1)
	elseif summary.newBest then
		Sounds.play("reward", 1.3)
	end
end

function Summary.hide()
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
