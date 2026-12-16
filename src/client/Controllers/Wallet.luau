--!strict
-- The bench's money and potions, beside the HUD (Hud):
--   * your coins flush in the top-right corner of the screen, on every
--     tab, on the menus' soft dark box (Forge.shade) rather than a pill;
--   * along the bottom edge from the bottom-left corner (the luck is in
--     the bottom-right one: Hud), a round chip for each potion working,
--     with its time left (and one for a Fortune still to come), on the
--     same soft dark box.
--     Too many to fit before STRIKE wrap onto a row above. Under the
--     mouse (or a tap) a chip says which potion it is, what it does and
--     how long it has left (Client.Tooltip);
--   * when a nail is lost (Systems/Runs: "RetryOffer"), a card at the
--     right asking whether to retry it: with a retry credit that covers
--     it, or for Robux (its rarity's band, Config.RETRY_PRODUCTS). It goes
--     when its time is up, or when the server says the nail is back;
--   * when AUTO is pressed before joining the group (Config.GROUP_ID), a
--     card asking to join it, with Roblox's own join prompt behind it.
-- Shown with the bench screen (the Work tab, at the bench); on the other
-- tabs only the coins show.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Format = require(Shared.Logic.Format)
local Market = require(Shared.Logic.Market)
local Materials = require(Shared.Logic.Materials)
local Potions = require(Shared.Logic.Potions)
local Run = require(Shared.Logic.Run)
local Tally = require(Shared.Logic.Tally)
local TextureIds = require(Shared.TextureIds)

local Client = script.Parent.Parent
local State = require(Client.State)
local UI = require(Client.UI)
local Forge = require(Client.Forge)
local ShopModels = require(Client.ShopModels)
local Sounds = require(Client.Sounds)
local Actions = require(Client.Actions)
local Motion = require(Client.Motion)
local Tooltip = require(Client.Tooltip)

local Wallet = {}

-- the luck pill's size (Hud): this wide a share of the screen, at most
-- this many pixels, this wide for its height
local PILL_SHARE, PILL_MAX, PILL_ASPECT = 0.16, 250, 3.7
local CHIP_GAP = 8
-- STRIKE's width (Hud: this share of the screen, at most this many
-- pixels, centred), which the chips stop short of
local STRIKE_SHARE, STRIKE_MAX = 0.24, 450
local GLASS = Color3.fromHex("#F4E9F0")
-- The coin pill, after the references: in their whole-screen pixels
-- (1672 x 941, scaled by the screen's height) this wide and tall, this far
-- in from the top-right corner; its colours.
local COIN_PILL = {
	w = 232,
	h = 64,
	right = 22,
	top = 12,
	fill = Color3.fromHex("#1D1E25"),
	see = 0.12,
	rim = Color3.fromHex("#5E4652"),
	rimSee = 0.35,
	ink = Color3.fromHex("#FBF1DC"),
	outline = Color3.fromHex("#1A1410"),
}

local gui: ScreenGui
local bench: Frame -- what shows only at the bench: the chips and the cards
local coinsPill: Frame
local coinsValue: TextLabel
local coinIcon: ImageLabel
-- the coins counting toward what you have (nil: not shown yet), the
-- total last seen, and when the count last moved
local shownCoins: number? = nil
local seenCoins = 0
local coinsClock = os.clock()
-- a gain makes the coin spring from this much bigger
local COIN_BOUNCE = 1.3
local chipRow: Frame
local chipCover: Frame -- as big as the chips showing, for their dark box
local chipCount = -1
-- where the chips go (set by place): the first one's left edge, their
-- size, and how many fit in a row
local chipX, chipW, chipH, chipCols = 0, 1, 1, 1
type PotionChip = { frame: Frame, icon: Frame, glow: Frame, time: TextLabel }
local chips: { [string]: PotionChip } = {}
local retry: Frame
local retryRefs: { [string]: any } = {}
local groupCard: Frame
local offer: { material: string, untilTime: number }? = nil

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
local function buildCoins()
	local shade = Forge.HUD_SHADE
	-- the references' coin pill: a dark rounded bar with a soft rim, a
	-- shiny gold coin at its left and a big cream number
	coinsPill = UI.new("Frame", {
		Name = "Coins",
		AnchorPoint = Vector2.new(1, 0),
		BackgroundColor3 = COIN_PILL.fill,
		BackgroundTransparency = COIN_PILL.see,
		BorderSizePixel = 0,
		Parent = gui,
	}, {
		UI.new("UICorner", { CornerRadius = UDim.new(0.5, 0) }),
		UI.new("UIStroke", {
			Color = COIN_PILL.rim,
			Transparency = COIN_PILL.rimSee,
			Thickness = 2,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		}),
	}) :: Frame
	coinIcon = UI.new("ImageLabel", {
		Name = "Coin",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		BackgroundTransparency = 1,
		Image = TextureIds.RefIconCoin or "",
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Size = UDim2.fromScale(0.78, 0.78),
		ZIndex = 2,
		Parent = coinsPill,
	}) :: ImageLabel
	coinsValue = Forge.label({
		Name = "Value",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(0.93, 0.5),
		Size = UDim2.fromScale(0.68, 0.6),
		TextColor3 = COIN_PILL.ink,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "0",
		ZIndex = 2,
		Parent = coinsPill,
	}, 2, COIN_PILL.outline)
	chipCover = UI.new("Frame", {
		Name = "PotionsShade",
		AnchorPoint = Vector2.new(0, 1),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = bench,
	}) :: Frame
	Forge.shade(chipCover, shade.pad * 0.6, shade.feather * 0.6, shade.strength)
	-- the chips are placed one by one (arrange, below): along the bottom
	-- edge from the left, then on rows above
	chipRow = UI.new("Frame", {
		Name = "Potions",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Parent = bench,
	})
end

-- The chips' dark box: over the rows of chips showing, none without any.
local function fitCover(count: number)
	if count == chipCount then
		return
	end
	chipCount = count
	local across = math.min(count, chipCols)
	local rows = math.ceil(count / chipCols)
	chipCover.Visible = count > 0
	chipCover.Size = UDim2.fromOffset(
		math.max(across * chipW + (across - 1) * CHIP_GAP, 1),
		math.max(rows * chipH + (rows - 1) * CHIP_GAP, 1)
	)
end

-- Puts the chip showing `index`-th (from 1) in its place: along the
-- bottom edge from the left, a row above once a row is full.
local function arrange(frame: Frame, index: number)
	local col = (index - 1) % chipCols
	local row = (index - 1) // chipCols
	frame.Position = UDim2.new(0, chipX + col * (chipW + CHIP_GAP), 1, -row * (chipH + CHIP_GAP))
end

-- Sizes and places the coins and the chips from the screen's size, as the
-- luck pill is sized: the coins flush in the top-right corner, the chips
-- along the bottom edge from the bottom-left corner to just short of
-- STRIKE.
local function place()
	local size = gui.AbsoluteSize
	local width = math.min(size.X * PILL_SHARE, PILL_MAX)
	local height = width / PILL_ASPECT
	local k = size.Y / 941
	coinsPill.Size = UDim2.fromOffset(COIN_PILL.w * k, COIN_PILL.h * k)
	coinsPill.Position = UDim2.new(1, -COIN_PILL.right * k, 0, COIN_PILL.top * k)
	coinIcon.Position = UDim2.new(0, COIN_PILL.h * k * 0.5 + 4 * k, 0.5, 0)
	chipW, chipH = height * 1.1, height * 1.45
	chipX = CHIP_GAP
	local strikeLeft = size.X / 2 - math.min(size.X * STRIKE_SHARE, STRIKE_MAX) / 2
	chipCols =
		math.max(1, math.floor((strikeLeft - 2 * CHIP_GAP - chipX + CHIP_GAP) / (chipW + CHIP_GAP)))
	chipCover.Position = UDim2.new(0, chipX, 1, 0)
	for _, chip in chips do
		chip.frame.Size = UDim2.fromOffset(chipW, chipH)
	end
	local count = chipCount
	chipCount = -1
	fitCover(math.max(count, 0))
end

-- What a chip's tooltip says (request: "Do 1-8", the second): the potion
-- working, in its tier's colour, what it does and how long it has left;
-- for Fortune, how many finds it still has. Nothing once it has run out.
local function chipTip(kind: string): Tooltip.Content?
	local profile = State.profile
	if not profile then
		return nil
	end
	if kind == "fortune" then
		local run = State.run
		local left = if run then Run.fortuneLeft(run) else 0
		if left <= 0 then
			return nil
		end
		local def = Config.POTION_KIND_BY_ID.fortune
		return {
			title = "Fortune",
			color = if def then Color3.fromHex(def.color) else nil,
			line = if left == 1
				then "Massively increased luck for your next material."
				else `Massively increased luck for your next {left} materials.`,
		}
	end
	local now = Workspace:GetServerTimeNow()
	local entry = profile.active[kind]
	if not entry or entry.ends <= now then
		return nil
	end
	local potion = Config.POTION_BY_ID[`{kind}{entry.tier}`]
	if not potion then
		return nil
	end
	return {
		title = potion.name,
		color = Color3.fromHex(Config.POTION_TIERS[potion.tier].color),
		line = `{Potions.effect(potion)}, {Potions.clock(entry.ends - now)} left.`,
	}
end

-- A chip for a potion kind: the flask in a round glow of its colour, its
-- time under it.
local function chipFor(kind: string): PotionChip
	local existing = chips[kind]
	if existing then
		return existing
	end
	local def = Config.POTION_KIND_BY_ID[kind]
	local color = if def then Color3.fromHex(def.color) else GLASS
	local frame = UI.new("Frame", {
		Name = kind,
		AnchorPoint = Vector2.new(0, 1),
		BackgroundTransparency = 1,
		Parent = chipRow,
	}) :: Frame
	local glow = UI.new("Frame", {
		Name = "Glow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.36),
		Size = UDim2.fromScale(1, 1),
		SizeConstraint = Enum.SizeConstraint.RelativeXX,
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Parent = frame,
	}, {
		UI.corner(0.5),
		UI.new("UIGradient", {
			Type = Enum.GradientType.Radial,
			Transparency = Forge.softFalloff(0.55),
		}),
	}) :: Frame
	local icon = Forge.icon(if kind == "fortune" then "star" else "potion", {
		Name = "Icon",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.36),
		Size = UDim2.fromScale(0.72, 0.72),
		SizeConstraint = Enum.SizeConstraint.RelativeXX,
		Color = if kind == "fortune" then color else GLASS,
		Accent = color,
		ZIndex = 2,
		Parent = frame,
	})
	if kind ~= "fortune" then
		ShopModels.potion(icon, kind) -- its kind's 3D bottle once the meshes are in
	end
	local time = Forge.label({
		Name = "Time",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.96),
		Size = UDim2.fromScale(1.2, 0.3),
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "",
		ZIndex = 3,
		Parent = frame,
	}, 1.6)
	Tooltip.attach(frame, function(): Tooltip.Content?
		return chipTip(kind)
	end)
	local chip = { frame = frame, icon = icon, glow = glow, time = time }
	chips[kind] = chip
	place()
	return chip
end

local function card(name: string, scaleX: number, aspect: number, maxX: number): Frame
	local frame = Forge.goldPanel({
		Name = name,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(0.975, 0.56),
		Size = UDim2.fromScale(scaleX, scaleX),
		SizeConstraint = Enum.SizeConstraint.RelativeXX,
		Visible = false,
		ZIndex = 5,
		Parent = bench,
	}, 22)
	UI.new("UIAspectRatioConstraint", { AspectRatio = aspect, Parent = frame })
	UI.new("UISizeConstraint", { MaxSize = Vector2.new(maxX, maxX / aspect), Parent = frame })
	return frame
end

-- A centred line of a card between heights y0 and y1 (shares of its
-- height), `width` of its width (a title stays clear of the close button).
local function text(
	parent: GuiObject,
	y0: number,
	y1: number,
	props: { [string]: any },
	width: number?
): TextLabel
	props.AnchorPoint = Vector2.new(0.5, 0)
	props.Position = UDim2.fromScale(0.5, y0)
	props.Size = UDim2.fromScale(width or 0.86, y1 - y0)
	props.TextXAlignment = Enum.TextXAlignment.Center
	props.ZIndex = 7
	props.Parent = parent
	return Forge.label(props, 1.8)
end

local function closeButton(parent: GuiObject, onClick: () -> ())
	local button = UI.new("TextButton", {
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.97, 0.05),
		Size = UDim2.fromScale(0.13, 0.13),
		SizeConstraint = Enum.SizeConstraint.RelativeXX,
		BackgroundTransparency = 1,
		Text = "",
		ZIndex = 8,
		Parent = parent,
	}) :: TextButton
	Forge.icon("close", {
		Size = UDim2.fromScale(1, 1),
		Color = Color3.fromHex("#E8BBA8"),
		ZIndex = 8,
		Parent = button,
	})
	button.Activated:Connect(function()
		Sounds.play("click", 0.9)
		onClick()
	end)
end

local function buildRetry()
	retry = card("Retry", 0.2, 1.45, 320)
	retryRefs.title =
		text(retry, 0.08, 0.24, { Text = "Retry the nail?", TextColor3 = Forge.REF_C.cream }, 0.64)
	retryRefs.name = text(retry, 0.27, 0.44, { Text = "", FontFace = Forge.Fonts.display })
	retryRefs.chance =
		text(retry, 0.45, 0.57, { Text = "", TextColor3 = Color3.fromHex("#E8BBA8") })
	local button, _ = Forge.pill(
		{
			Name = "Retry",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.62),
			Size = UDim2.fromScale(0.78, 0.22),
			Text = "Retry",
			ZIndex = 7,
			Parent = retry,
		},
		"green",
		function()
			local profile = State.profile
			local current = offer
			if not profile or not current then
				return
			end
			local material = Config.MATERIAL_BY_ID[current.material]
			if material and Market.retryCredit(profile.retries, material.chance) then
				Actions.useRetry()
			else
				Actions.buyRobux("retry", "")
			end
		end,
		20
	)
	retryRefs.button = button
	retryRefs.time = text(retry, 0.86, 0.97, { Text = "", TextColor3 = Color3.fromHex("#C49E90") })
	closeButton(retry, function()
		offer = nil
		retry.Visible = false
	end)
end

local function buildGroup()
	groupCard = card("JoinGroup", 0.22, 1.5, 340)
	text(groupCard, 0.1, 0.3, {
		Text = "Join to use AUTO",
		TextColor3 = Forge.REF_C.cream,
	}, 0.66)
	text(groupCard, 0.32, 0.56, {
		Text = "Join the group and AUTO is yours, free.",
		TextColor3 = Color3.fromHex("#E8BBA8"),
		FontFace = Forge.Fonts.soft,
		TextWrapped = true,
	})
	local joining = false
	Forge.pill(
		{
			Name = "Join",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.64),
			Size = UDim2.fromScale(0.74, 0.24),
			Text = "Join Group",
			ZIndex = 7,
			Parent = groupCard,
		},
		"green",
		function()
			if joining then
				return
			end
			joining = true
			task.spawn(function()
				local member = Actions.joinGroup()
				joining = false
				if member then
					groupCard.Visible = false
					Actions.setAuto(true)
				end
			end)
		end,
		20
	)
	closeButton(groupCard, function()
		groupCard.Visible = false
	end)
end

---------------------------------------------------------------------------
-- Updates
---------------------------------------------------------------------------
local function showRetry(materialId: string, untilTime: number)
	local material = Config.MATERIAL_BY_ID[materialId]
	if not material then
		return
	end
	if untilTime <= Workspace:GetServerTimeNow() then
		-- it came back (or can't any more): nothing more to offer
		offer = nil
		retry.Visible = false
		return
	end
	offer = { material = materialId, untilTime = untilTime }
	retryRefs.name.Text = material.name
	retryRefs.name.TextColor3 = Color3.fromHex(Materials.rarity(material).color)
	retryRefs.chance.Text = Format.chance(material.chance)
	groupCard.Visible = false
	retry.Visible = true
	UI.pop(retry, 0.8)
end

local function layout()
	gui.Enabled = not State.outside
	bench.Visible = State.tab == "work"
	place()
end

-- `full`: also the timers and chips (ten times a second is plenty for
-- them); the coins count every frame so the count-up runs smoothly.
local function onFrame(full: boolean)
	if not gui.Enabled then
		return
	end
	local profile = State.profile
	coinsPill.Visible = profile ~= nil
	if not profile then
		return
	end
	local now = Workspace:GetServerTimeNow()
	-- the coins count up (or down) to what you have instead of jumping,
	-- and the coin springs as a gain comes in
	local clock = os.clock()
	local dt = math.min(clock - coinsClock, 0.1)
	coinsClock = clock
	local target = profile.coins
	local shown = shownCoins
	if shown == nil then
		shown = target
	else
		if target > seenCoins then
			Motion.bounce(coinIcon, COIN_BOUNCE)
			if State.atBench() then
				UI.pop(coinsValue, 1.12)
			end
		end
		shown = Tally.step(shown, target, dt)
	end
	shownCoins = shown
	seenCoins = target
	local coinsText = Format.number(Tally.shown(shown, target))
	if coinsValue.Text ~= coinsText then
		coinsValue.Text = coinsText
	end
	if not full then
		return
	end

	-- the potions working, soonest to end first; then a Fortune to come
	local order = 0
	local seen: { [string]: boolean } = {}
	local working = {}
	for kind, entry in profile.active do
		if entry.ends > now then
			table.insert(working, { kind = kind, ends = entry.ends })
		end
	end
	table.sort(working, function(a, b)
		return a.ends < b.ends
	end)
	for _, w in working do
		local chip = chipFor(w.kind)
		order += 1
		arrange(chip.frame, order)
		chip.frame.Visible = true
		chip.time.Text = Potions.clock(w.ends - now)
		seen[w.kind] = true
	end
	local run = State.run
	local fortuneLeft = if run then Run.fortuneLeft(run) else 0
	if fortuneLeft > 0 then
		local chip = chipFor("fortune")
		order += 1
		arrange(chip.frame, order)
		chip.frame.Visible = true
		chip.time.Text = `{fortuneLeft} next`
		seen.fortune = true
	end
	for kind, chip in chips do
		if not seen[kind] then
			chip.frame.Visible = false
		end
	end
	fitCover(order)

	-- the retry card: its time, and what its button does
	local current = offer
	if current and retry.Visible then
		local left = current.untilTime - now
		if left <= 0 then
			offer = nil
			retry.Visible = false
		else
			retryRefs.time.Text = `{math.ceil(left)}s`
			local material = Config.MATERIAL_BY_ID[current.material]
			local credit = material and Market.retryCredit(profile.retries, material.chance)
			local label = if credit
				then `Use Retry ({profile.retries[credit]})`
				elseif material then `Retry · R$ {Market.retryProduct(material.chance).robux}`
				else "Retry"
			if retryRefs.button.Text ~= label then
				retryRefs.button.Text = label
			end
		end
	end
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
function Wallet.init()
	gui = UI.screen("Wallet", 6)
	-- the whole screen bar the notches (not kept below Roblox's top bar),
	-- so the coins sit right in the top-right corner
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	bench = UI.new("Frame", {
		Name = "Bench",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Parent = gui,
	}) :: Frame
	buildCoins()
	buildRetry()
	buildGroup()
	Forge.flatten(gui)
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
	place()
	State.TabChanged:Connect(layout)
	State.OutsideChanged:Connect(layout)
	State.RetryOffered:Connect(showRetry)
	State.AutoLocked:Connect(function()
		retry.Visible = false
		groupCard.Visible = true
		UI.pop(groupCard, 0.8)
	end)
end

function Wallet.start()
	layout()
	local nextTick = 0
	RunService.Heartbeat:Connect(function()
		local t = os.clock()
		local full = t >= nextTick
		if full then
			nextTick = t + 0.1
		end
		onFrame(full)
	end)
end

return Wallet
