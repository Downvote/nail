--!strict
-- The market and potions, server side. Coins (earned by breaking
-- materials, Systems/Runs) buy potions from the rotating market
-- (Logic/Market); potions held are drunk here (Logic/Potions) and potion
-- packs opened.
--
-- Timed potions only work while their player plays: every second the
-- profile's `lastSeen` is brought up to date, and when the profile loads
-- again the potions' clocks move on past the time away (PlayerData).
-- Potions that run out are dropped here and the bench plays on without
-- them (Runs.refresh).
--
-- The group gate for AUTO lives here too: with Config.GROUP_ID set, the
-- "InGroup" attribute says whether the player is a member (Runs refuses
-- AUTO strikes without it), looked up at join and again on request.

local GroupService = game:GetService("GroupService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local Market = require(Shared.Logic.Market)
local Potions = require(Shared.Logic.Potions)

local ServerUtil = script.Parent.Parent.Util
local Guard = require(ServerUtil.Guard)
local RateLimit = require(ServerUtil.RateLimit)

local PlayerData = require(script.Parent.PlayerData)
local Runs = require(script.Parent.Runs)

type Profile = Types.Profile
type PotionDef = Types.PotionDef

local Shop = {}

local packDraws = Random.new()

local function notice(player: Player, message: string)
	Net.event("Notice"):FireClient(player, message)
end

local function take(held: { [string]: number }, id: string)
	local n = (held[id] or 0) - 1
	held[id] = if n > 0 then n else nil
end

---------------------------------------------------------------------------
-- Potions
---------------------------------------------------------------------------

-- Drinks one of the player's `potion`: what it does starts now. False when
-- it can't be drunk now (the player is told why); the potion is kept.
function Shop.drink(player: Player, potion: PotionDef): boolean
	local profile = PlayerData.get(player)
	if not profile or (profile.potions[potion.id] or 0) < 1 then
		return false
	end
	if potion.kind == "fortune" then
		local ok, why = Runs.fortune(player, potion.strength, potion.minutes)
		if not ok then
			notice(
				player,
				if why == "pending"
					then "A Fortune potion is still working on the nails ahead"
					else "Fortune can't be drunk right now"
			)
			return false
		end
	elseif potion.kind == "instant" then
		-- taken first: the nails it drives push the profile as they go
		take(profile.potions, potion.id)
		if Runs.driveNow(player, potion.strength) == 0 then
			profile.potions[potion.id] = (profile.potions[potion.id] or 0) + 1
			notice(player, "No nail to drive right now")
			return false
		end
		PlayerData.pushProfile(player)
		return true
	else
		local ok, why =
			Potions.drink(profile.active, potion, Workspace:GetServerTimeNow(), profile.passes)
		if not ok then
			notice(
				player,
				if why == "stronger"
					then "A stronger potion of that kind is already working"
					else `That potion can't run past {Config.POTION_MAX_MINUTES} minutes`
			)
			return false
		end
		Runs.refresh(player)
	end
	take(profile.potions, potion.id)
	PlayerData.pushProfile(player)
	return true
end

-- Opens one of the player's potion packs: a potion drawn by the pack's
-- odds. The potion, or nil without such a pack.
function Shop.openPack(player: Player, packId: string): PotionDef?
	local profile = PlayerData.get(player)
	local pack = Config.PACK_BY_ID[packId]
	if not profile or not pack or (profile.packs[packId] or 0) < 1 then
		return nil
	end
	take(profile.packs, packId)
	local potion = Potions.fromPack(pack, packDraws:NextNumber(), packDraws:NextNumber())
	profile.potions[potion.id] = (profile.potions[potion.id] or 0) + 1
	PlayerData.pushProfile(player)
	Net.event("PackOpened"):FireClient(player, packId, potion.id)
	return potion
end

---------------------------------------------------------------------------
-- The group gate for AUTO
---------------------------------------------------------------------------

local lastLookup: { [Player]: number } = {}

-- Asks Roblox whether the player is in the group and sets "InGroup". Not
-- the cached Player:IsInGroup: a player who joins mid-game must count.
local function lookUpGroup(player: Player)
	if Config.GROUP_ID == 0 then
		player:SetAttribute("InGroup", true)
		return
	end
	local ok, groups = pcall(function()
		return GroupService:GetGroupsAsync(player.UserId)
	end)
	if not ok or type(groups) ~= "table" then
		return -- keeps what it was; the player can ask again
	end
	local member = false
	for _, group in groups do
		if type(group) == "table" and group.Id == Config.GROUP_ID then
			member = true
			break
		end
	end
	if player.Parent then
		player:SetAttribute("InGroup", member)
	end
end

---------------------------------------------------------------------------
-- Remote handlers
---------------------------------------------------------------------------

local function onBuyPotion(player: Player, rawSlot: unknown, rawPotion: unknown)
	if not RateLimit.allow(player, "BuyPotion", 4, 8) then
		return
	end
	local slot = Guard.integer(rawSlot, Config.MARKET.slots + 1)
	local potion = Potions.get(rawPotion) -- the potion the player saw there
	local profile = PlayerData.get(player)
	if not slot or slot < 1 or not potion or not profile then
		return
	end
	local ok, why = Market.buy(profile, Workspace:GetServerTimeNow(), slot, potion.id)
	if ok then
		PlayerData.pushProfile(player)
	elseif why == "coins" then
		notice(player, "Not enough coins")
	elseif why == "stock" then
		notice(player, "Sold out until the market restocks")
	elseif why == "changed" then
		notice(player, "The market just restocked; nothing was bought")
	end
end

local function onDrinkPotion(player: Player, rawId: unknown)
	if not RateLimit.allow(player, "DrinkPotion", 3, 6) then
		return
	end
	local potion = Potions.get(rawId)
	if potion then
		Shop.drink(player, potion)
	end
end

local function onOpenPack(player: Player, rawId: unknown)
	if not RateLimit.allow(player, "OpenPack", 3, 6) then
		return
	end
	local id = Guard.id(rawId)
	if id then
		Shop.openPack(player, id)
	end
end

local function onCheckGroup(player: Player)
	-- GroupService has its own limits; a few looks a minute is plenty
	if not RateLimit.allow(player, "CheckGroup", 0.2, 2) then
		return
	end
	local now = os.clock()
	if lastLookup[player] and now - lastLookup[player] < 3 then
		return
	end
	lastLookup[player] = now
	lookUpGroup(player)
end

-- Every second: potions that ran out stop, and lastSeen keeps up.
local function tick()
	local now = Workspace:GetServerTimeNow()
	for _, player in Players:GetPlayers() do
		local profile = PlayerData.get(player)
		if profile then
			profile.lastSeen = now
			if Potions.prune(profile.active, now) then
				Runs.refresh(player)
				PlayerData.pushProfile(player)
			end
		end
	end
end

function Shop.init()
	Net.event("BuyPotion").OnServerEvent:Connect(onBuyPotion)
	Net.event("DrinkPotion").OnServerEvent:Connect(onDrinkPotion)
	Net.event("OpenPack").OnServerEvent:Connect(onOpenPack)
	Net.event("CheckGroup").OnServerEvent:Connect(onCheckGroup)
	for _, player in Players:GetPlayers() do
		task.spawn(lookUpGroup, player)
	end
	Players.PlayerAdded:Connect(lookUpGroup)
	Players.PlayerRemoving:Connect(function(player)
		lastLookup[player] = nil
	end)
end

function Shop.start()
	while true do
		task.wait(1)
		tick()
	end
end

return Shop
