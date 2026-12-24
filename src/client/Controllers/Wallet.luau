--!strict
-- The bench's money and potions, beside the HUD (Hud):
--   * your coins flush in the top-right corner of the screen, on every
--     tab, on the references' dark coin pill;
--   * along the bottom from the bottom-left corner (the luck is in the
--     bottom-right one: Hud), a bottle for each potion working with its
--     time left under it in big lettering, bare on the scene as the work
--     reference draws them.
--     Too many to fit before STRIKE wrap onto a row above. Under the
--     mouse (or a tap) a chip says which potion it is, what it does and
--     how long it has left (Client.Tooltip). Before them the augment you
--     wear (Logic/Augments), its picture and what it does the same way;
--   * when a nail is lost (Systems/Runs: "RetryOffer"), a card at the
--     right asking whether to retry it: with a retry credit that covers
--     it, or for Robux (the one 9 R$ revive, Config.RETRY_PRODUCTS). It goes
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
local Types = require(Shared.Types)
local Format = require(Shared.Logic.Format)
local Augments = require(Shared.Logic.Augments)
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
local Actions = require(Client.Actions)
local Motion = require(Client.Motion)
local Tooltip = require(Client.Tooltip)
local BannerStyles = require(Client.BannerStyles)

local Wallet = {}

local CHIP_GAP = 8
-- Under the open sidebar (a phone at the bench), the chips shrink to fit
-- between its swallowtail and the row's foot, this far below the tips;
-- below this size (in shares of a reference chip) they go beside it instead.
local UNDER_GAP = 4
local UNDER_MIN = 0.3
-- STRIKE as Hud sizes it, centred on the screen: 0.24 of the screen's
-- width wide, 0.126 of its height tall, 3.35 times as wide as tall, at most
-- 450 by 132. The chips stop short of its left edge. (They used to stop at
-- an older reference's edge, 348.5 of its pixels left of the middle, which
-- left a phone room for only two chips beside the open sidebar.)
local HUD_STRIKE = { w = 0.24, h = 0.126, aspect = 3.35, maxW = 450, maxH = 132 }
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
-- where the chips go (set by place): the first one's left edge, how far
-- the row sits off the bottom, their size, how far apart they start, and
-- how many fit in a row
local chipX, chipLift, chipW, chipH, chipPitch, chipCols = 0, 0, 1, 1, 1, 1
type PotionChip = { frame: Frame, icon: Frame, glow: Frame, time: TextLabel }
local chips: { [string]: PotionChip } = {}
type AugmentChip = { frame: Frame, picture: ImageLabel, time: TextLabel, id: string }
local augmentChip: AugmentChip? = nil -- the augment worn, before the potions
local retry: Frame
local retryRefs: { [string]: any } = {}
local groupCard: Frame
local offer: { material: string, untilTime: number }? = nil

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
local function buildCoins()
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
	-- the chips are placed one by one (arrange, below): along the bottom
	-- edge from the left, then on rows above
	chipRow = UI.new("Frame", {
		Name = "Potions",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Parent = bench,
	})
end

-- Puts the chip showing `index`-th (from 1) in its place: along the
-- bottom edge from the left, a row above once a row is full.
local function arrange(frame: Frame, index: number)
	local col = (index - 1) % chipCols
	local row = (index - 1) // chipCols
	frame.Position = UDim2.new(0, chipX + col * chipPitch, 1, -chipLift - row * (chipH + CHIP_GAP))
end

-- Sizes and places the coins and the chips from the screen's height, in
-- the references' whole-screen pixels: the coins in the top-right corner,
-- the chips along the bottom from the bottom-left corner to just short of
-- STRIKE (a bottle about 66 tall, its time under it, 80 apart, the row's
-- foot 36 above the screen's bottom edge).
local function place()
	local size = gui.AbsoluteSize
	-- the whole screen's height (the top bar's inset included), as the
	-- references are whole screens
	local k = (size.Y + gui.AbsolutePosition.Y) / 941
	coinsPill.Size = UDim2.fromOffset(COIN_PILL.w * k, COIN_PILL.h * k)
	coinsPill.Position = UDim2.new(1, -COIN_PILL.right * k, 0, COIN_PILL.top * k)
	coinIcon.Position = UDim2.new(0, COIN_PILL.h * k * 0.5 + 4 * k, 0.5, 0)
	-- a chip is a finger's width at least (Forge.TAP_MIN), its bottle and
	-- time growing with it, on a phone (request: "Fix all 3", the second
	-- being buttons too small to tap)
	local chipK = math.max(k, Forge.TAP_MIN / 72)
	chipW, chipH = 72 * chipK, 104 * chipK
	chipX, chipLift = 24 * k, 36 * k
	chipPitch = chipW + CHIP_GAP
	-- where the sidebar hangs down past the chips' tops (a phone, its
	-- banner open at the bench: request "make the sidebar expanded even
	-- when in work screen on mobile/tablet"), they go under it, smaller,
	-- in the room between its swallowtail and the row's foot (request:
	-- "Make the rarity bar smaller, and the potions under the sidebar,
	-- you can make them smaller too"). They still start a finger's width
	-- apart, so each time has room and a tap finds its chip. Too little
	-- room under it, and they start right of it as before.
	if State.navBottom > size.Y - chipLift - chipH then
		local underK = (size.Y - chipLift - State.navBottom - UNDER_GAP) / 104
		if underK >= UNDER_MIN then
			chipK = math.min(chipK, underK)
			chipW, chipH = 72 * chipK, 104 * chipK
			chipPitch = math.max(chipW + CHIP_GAP, Forge.TAP_MIN)
		else
			chipX = math.max(chipX, State.navRight + CHIP_GAP)
		end
	end
	-- the whole screen's height stands in for Hud's (which leaves out the
	-- top bar), so STRIKE comes out a touch wider than it is, never narrower
	local tall = size.Y + gui.AbsolutePosition.Y
	local strikeW = math.min(
		HUD_STRIKE.w * size.X,
		HUD_STRIKE.aspect * HUD_STRIKE.h * tall,
		HUD_STRIKE.maxW,
		HUD_STRIKE.aspect * HUD_STRIKE.maxH
	)
	local strikeLeft = size.X / 2 - strikeW / 2
	chipCols =
		math.max(1, math.floor((strikeLeft - 2 * CHIP_GAP - chipX - chipW + chipPitch) / chipPitch))
	local function fit(frame: Frame, time: TextLabel)
		frame.Size = UDim2.fromOffset(chipW, chipH)
		-- the time under it may be wider than a small chip ("1:59:59")
		time.Size = UDim2.new(0, math.max(1.3 * chipW, chipPitch), 0.31, 0)
	end
	for _, chip in chips do
		fit(chip.frame, chip.time)
	end
	if augmentChip then
		fit(augmentChip.frame, augmentChip.time)
	end
end

-- What a chip's tooltip says (request: "Do 1-8", the second): the potion
-- working, in its tier's colour, what it does and how long it has left.
-- Nothing once it has run out.
local function chipTip(kind: string): Tooltip.Content?
	local profile = State.profile
	if not profile then
		return nil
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
	local line = `{Potions.effect(potion)}, {Potions.clock(entry.ends - now)} left.`
	-- a Comet Potion says when its next slab comes
	local run = State.run
	if kind == "comet" and run then
		local to = Run.cometIn(run)
		line ..= if to == 0 then " This slab is one." else ` Next in {to}.`
	end
	return {
		title = potion.name,
		color = Color3.fromHex(Config.POTION_TIERS[potion.tier].color),
		line = line,
	}
end

-- The big cream lettering under a chip.
local function chipTime(frame: Frame): TextLabel
	return Forge.label({
		Name = "Time",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1),
		Size = UDim2.fromScale(1.3, 0.31),
		FontFace = Forge.Fonts.round,
		TextColor3 = Color3.fromHex("#FBEFD2"),
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "",
		ZIndex = 3,
		Parent = frame,
	}, 2.2)
end

-- A chip for a potion kind: its bottle in a faint glow of its colour, its
-- time under it in big cream lettering.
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
		Position = UDim2.fromScale(0.5, 0.33),
		Size = UDim2.fromScale(1, 1),
		SizeConstraint = Enum.SizeConstraint.RelativeXX,
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Parent = frame,
	}, {
		UI.corner(0.5),
		UI.new("UIGradient", {
			Type = Enum.GradientType.Radial,
			Transparency = Forge.softFalloff(0.8),
		}),
	}) :: Frame
	local icon = Forge.icon("potion", {
		Name = "Icon",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.32),
		-- the bottle model fills about two thirds of its box
		Size = UDim2.fromScale(1.15, 1.15),
		SizeConstraint = Enum.SizeConstraint.RelativeXX,
		Color = GLASS,
		Accent = color,
		ZIndex = 2,
		Parent = frame,
	})
	ShopModels.potion(icon, kind) -- its kind's 3D bottle once the meshes are in
	local time = chipTime(frame)
	Tooltip.attach(frame, function(): Tooltip.Content?
		return chipTip(kind)
	end)
	local chip = { frame = frame, icon = icon, glow = glow, time = time }
	chips[kind] = chip
	place()
	return chip
end

-- What was on a lost nail: a material, or an augment token.
local function lostSlab(id: string): Types.MaterialDef?
	return Config.MATERIAL_BY_ID[id] or Config.TOKEN_BY_ID[id]
end

-- What the augment worn has under its picture: how full the Potion Pouch
-- is, how far Santa's Sack is to its next present, what the Snowball
-- multiplies coins by now; nothing for the others.
local function augmentCount(def: Types.AugmentDef): string
	local profile = State.profile
	local run = State.run
	if def.effect.pouch and profile then
		return `{profile.pouch}/{def.effect.pouch}`
	elseif def.effect.sack and profile then
		return `{profile.sack}/{def.effect.sack}`
	elseif def.effect.snowball and run then
		return `x{string.format("%.2f", Run.snowball(run))}`
	end
	return ""
end

-- What its tooltip says: what it does, and with Twelve Days when its next
-- slab comes, as a Comet Potion's does.
local function augmentLine(def: Types.AugmentDef): string
	local run = State.run
	local to = if def.effect.giftEvery and run then Run.giftIn(run) else nil
	if not to then
		return def.blurb
	end
	return def.blurb .. if to == 0 then " This slab is one." else ` Next in {to}.`
end

-- The chip of the augment worn (Logic/Augments), first in the row: its
-- picture, and a tooltip with what it does.
local function showAugment(index: number): boolean
	local profile = State.profile
	local def = if profile then Augments.equipped(profile) else nil
	local chip = augmentChip
	if not def then
		if chip then
			chip.frame.Visible = false
		end
		return false
	end
	if not chip then
		local frame = UI.new("Frame", {
			Name = "Augment",
			AnchorPoint = Vector2.new(0, 1),
			BackgroundTransparency = 1,
			Parent = chipRow,
		}) :: Frame
		local made: AugmentChip = {
			frame = frame,
			picture = Forge.picture(def.id, {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.35),
				Size = UDim2.fromScale(0.9, 0.9),
				SizeConstraint = Enum.SizeConstraint.RelativeXX,
				ZIndex = 2,
				Parent = frame,
			}),
			time = chipTime(frame),
			id = def.id,
		}
		Tooltip.attach(frame, function(): Tooltip.Content?
			local now = State.profile
			local worn = if now then Augments.equipped(now) else nil
			if not worn then
				return nil
			end
			return {
				title = worn.name,
				color = Color3.fromHex(BannerStyles.tokens[worn.tier].spark),
				line = augmentLine(worn),
			}
		end)
		augmentChip = made
		chip = made
		place()
	end
	if chip.id ~= def.id then
		chip.id = def.id
		Forge.showPicture(chip.picture, def.id)
	end
	chip.time.Text = augmentCount(def)
	chip.frame.Visible = true
	arrange(chip.frame, index)
	return true
end

-- A plain dark rounded box with no rim or glow, like the hover tooltips
-- (request: "for boxes like these, remove the borders").
local function card(name: string, scaleX: number, aspect: number, maxX: number): Frame
	local frame = UI.new("Frame", {
		Name = name,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(0.975, 0.56),
		Size = UDim2.fromScale(scaleX, scaleX),
		SizeConstraint = Enum.SizeConstraint.RelativeXX,
		BackgroundColor3 = Color3.fromHex("#24140E"),
		BackgroundTransparency = 0.06,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 5,
		Parent = bench,
	}) :: Frame
	Forge.corner(frame, 22)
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
			local material = lostSlab(current.material)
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
	local material = lostSlab(materialId)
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
	local tier = if material.token then BannerStyles.tokens[material.token] else nil
	retryRefs.name.TextColor3 =
		Color3.fromHex(if tier then tier.spark else Materials.rarity(material).color)
	retryRefs.chance.Text = Format.chance(material.chance, material.decades)
	groupCard.Visible = false
	retry.Visible = true
	UI.pop(retry, 0.8)
end

local function layout()
	gui.Enabled = State.place ~= "plaza"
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

	-- the augment worn, then the potions working, soonest to end first
	local order = if showAugment(1) then 1 else 0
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
		chip.time.Text = Potions.chipClock(w.ends - now)
		seen[w.kind] = true
	end
	for kind, chip in chips do
		if not seen[kind] then
			chip.frame.Visible = false
		end
	end

	-- the retry card: its time, and what its button does
	local current = offer
	if current and retry.Visible then
		local left = current.untilTime - now
		if left <= 0 then
			offer = nil
			retry.Visible = false
		else
			retryRefs.time.Text = `{math.ceil(left)}s`
			local material = lostSlab(current.material)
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
	Forge.floorText(gui) -- no lettering under 11 pt, on a phone too
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
	State.NavMoved:Connect(place)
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
