--!strict
-- The workshop's upgrades, server side: buying them (Logic/Upgrades), the
-- switches and choices they give (the Chute, the Lens, the forge's theme,
-- the Dowsing Rod's recipe), the Cauldron's brews (Logic/Brewing) and what
-- the Strongbox and Apprentice made while the player was away
-- (Logic/Offline). The client only asks; every price, material and time is
-- the server's.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local UpgradeLogic = require(Shared.Logic.Upgrades)
local Brewing = require(Shared.Logic.Brewing)
local Offline = require(Shared.Logic.Offline)
local Stats = require(Shared.Logic.Stats)
local Run = require(Shared.Logic.Run)
local Potions = require(Shared.Logic.Potions)

local ServerUtil = script.Parent.Parent.Util
local Guard = require(ServerUtil.Guard)
local RateLimit = require(ServerUtil.RateLimit)

local PlayerData = require(script.Parent.PlayerData)
local Runs = require(script.Parent.Runs)
local Drops = require(script.Parent.Drops)

type Profile = Types.Profile

local Upgrades = {}

local draws = Random.new()

local function notice(player: Player, message: string)
	Net.event("Notice"):FireClient(player, message)
end

local WHY_NOT: { [string]: string } = {
	owned = "You already have that",
	locked = "Buy the upgrade it builds on first",
	coins = "Not enough coins",
	materials = "Not enough materials",
}

---------------------------------------------------------------------------
-- Remote handlers
---------------------------------------------------------------------------

local function onBuyUpgrade(player: Player, rawId: unknown)
	if not RateLimit.allow(player, "BuyUpgrade", 2, 4) then
		return
	end
	local id = Guard.id(rawId, 24)
	local profile = PlayerData.get(player)
	if not id or not profile or not UpgradeLogic.get(id) then
		return
	end
	local ok, why = UpgradeLogic.buy(profile, id)
	if not ok then
		notice(player, WHY_NOT[why or ""] or "That can't be bought right now")
		return
	end
	-- luck, AUTO, a blow's depth and the rest change at the bench at once
	Runs.refresh(player)
	PlayerData.pushProfile(player)
	Net.event("UpgradeBought"):FireClient(player, id)
end

-- (key, value): "quickSwap" / "autoSocket" take a boolean; "theme" a theme
-- the player owns, or "" for the plain courtyard; "dowse" a recipe, or ""
-- for none.
local function onSetOption(player: Player, rawKey: unknown, rawValue: unknown)
	if not RateLimit.allow(player, "SetOption", 4, 8) then
		return
	end
	local profile = PlayerData.get(player)
	local key = Guard.id(rawKey, 16)
	if not profile or not key then
		return
	end
	local options = profile.options
	local perks = UpgradeLogic.perks(profile)
	if key == "quickSwap" or key == "autoSocket" then
		if typeof(rawValue) ~= "boolean" then
			return
		end
		-- only an upgrade's owner has its switch (perks.quickSwap is the
		-- switch as set, so ask whether the upgrade is owned instead)
		local needs = if key == "quickSwap" then "chute" else "lens"
		if not UpgradeLogic.owned(profile, needs) then
			return
		end
		-- stored as false only: on is the default (Upgrades.switch)
		options[key] = if rawValue then nil else false
		Runs.refresh(player)
	elseif key == "theme" then
		if rawValue == "" then
			options.theme = nil
		else
			local theme = Guard.id(rawValue, 24)
			if not theme or not table.find(UpgradeLogic.themes(profile), theme) then
				return
			end
			options.theme = theme
		end
	elseif key == "dowse" then
		if not perks.dowsing then
			return
		end
		if rawValue == "" then
			options.dowse = nil
		else
			local recipeId = Guard.id(rawValue, 32)
			if not recipeId or not Brewing.recipe(recipeId) then
				return
			end
			options.dowse = recipeId
		end
		Runs.refresh(player)
	else
		return
	end
	PlayerData.pushProfile(player)
end

local BREW_WHY: { [string]: string } = {
	locked = "Build the Cauldron first",
	slots = "Every cauldron is busy",
	coins = "Not enough coins",
	materials = "Not enough ingredients",
}

local function onStartBrew(player: Player, rawId: unknown)
	if not RateLimit.allow(player, "StartBrew", 2, 4) then
		return
	end
	local id = Guard.id(rawId, 32)
	local profile = PlayerData.get(player)
	if not id or not profile or not Brewing.recipe(id) then
		return
	end
	local ok, why =
		Brewing.start(profile, id, UpgradeLogic.perks(profile), Workspace:GetServerTimeNow())
	if not ok then
		notice(player, BREW_WHY[why or ""] or "That can't be brewed right now")
		return
	end
	PlayerData.pushProfile(player)
end

local function onCollectBrews(player: Player)
	if not RateLimit.allow(player, "CollectBrews", 2, 4) then
		return
	end
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	local got = Brewing.collect(profile, Workspace:GetServerTimeNow())
	if next(got) == nil then
		return
	end
	PlayerData.pushProfile(player)
	Net.event("BrewsBottled"):FireClient(player, got)
end

---------------------------------------------------------------------------
-- Away
---------------------------------------------------------------------------

-- What the workshop made while the player was away: the Strongbox's coins,
-- the Apprentice's materials. Rolled with the hammer's own luck (with the
-- passes and shrines, not potions), and only nails within AUTO's reach.
local function welcomeBack(player: Player, profile: Profile, away: number)
	if away <= 0 then
		return
	end
	local perks = UpgradeLogic.perks(profile)
	if not perks.offlineCoins and not perks.offlineMaterials then
		return
	end
	local now = Workspace:GetServerTimeNow()
	local stats = Stats.idle(profile, now)
	local coinMult = Potions.boosts({}, now, profile.passes).coins * perks.coins
	local report = Offline.gains(away, perks, stats.luck, Run.autoReach(stats), coinMult, function()
		-- (0, 1]: a draw of exactly 0 would mean infinite rarity
		return 1 - draws:NextNumber()
	end)
	if not report or report.nails < 1 then
		return
	end
	profile.coins += report.coins
	for materialId, n in report.materials do
		for _ = 1, n do
			Drops.fromMaterial(player, materialId)
		end
	end
	PlayerData.pushProfile(player)
	Net.event("WelcomeBack"):FireClient(player, report)
end

function Upgrades.init()
	Net.event("BuyUpgrade").OnServerEvent:Connect(onBuyUpgrade)
	Net.event("SetOption").OnServerEvent:Connect(onSetOption)
	Net.event("StartBrew").OnServerEvent:Connect(onStartBrew)
	Net.event("CollectBrews").OnServerEvent:Connect(onCollectBrews)
	PlayerData.Loaded:Connect(function(player: Player, profile: Profile)
		-- after the bench is up (Runs), so the client's first frames aren't
		-- held up by the rolls
		task.defer(function()
			if PlayerData.get(player) == profile then
				welcomeBack(player, profile, PlayerData.takeAway(player))
			end
		end)
	end)
end

-- QA only (Cheats): the welcome back for `seconds` away, as if just joined.
function Upgrades.debugAway(player: Player, seconds: number)
	local profile = PlayerData.get(player)
	if profile then
		welcomeBack(player, profile, seconds)
	end
end

-- QA only (Cheats): every brew in the cauldrons finishes now.
function Upgrades.debugFinishBrews(player: Player)
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	local now = Workspace:GetServerTimeNow()
	for _, brew in profile.brews do
		brew.ends = math.min(brew.ends, now)
	end
	PlayerData.pushProfile(player)
end

-- Every upgrade's id fits the remote's id guard.
for _, def in Config.UPGRADES do
	assert(#def.id <= 24, `upgrade id too long: {def.id}`)
end

return Upgrades
