--!strict
-- Chests and hammers: opening, buying, equipping and scrapping. Every handler
-- validates its arguments and checks the server-side profile; prices, drop
-- tables and scrap values come from Config, never from the client.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local Loot = require(Shared.Logic.Loot)
local Hammers = require(Shared.Logic.Hammers)

local ServerUtil = script.Parent.Parent.Util
local Guard = require(ServerUtil.Guard)
local RateLimit = require(ServerUtil.RateLimit)

local PlayerData = require(script.Parent.PlayerData)
local Stations = require(script.Parent.Stations)
local Runs = require(script.Parent.Runs)

type Profile = Types.Profile
type HammerData = Types.HammerData

local Inventory = {}

local rng = Random.new()
local function nextNumber(): number
	return rng:NextNumber()
end

local function notice(player: Player, message: string)
	Net.event("Notice"):FireClient(player, message)
end

local function findHammer(profile: Profile, hammerId: string): (HammerData?, number?)
	for i, hammer in profile.hammers do
		if hammer.id == hammerId then
			return hammer, i
		end
	end
	return nil, nil
end

-- Adds a hammer to the profile (no checks beyond rack space). Returns it.
function Inventory.grantHammer(player: Player, templateId: string, mutations: { string }): HammerData?
	local profile = PlayerData.get(player)
	if not profile or #profile.hammers >= Config.MAX_HAMMERS then
		return nil
	end
	if not Config.HAMMER_BY_ID[templateId] then
		return nil
	end
	local hammer: HammerData = {
		id = `h{profile.nextHammerId}`,
		template = templateId,
		mutations = mutations,
	}
	profile.nextHammerId += 1
	table.insert(profile.hammers, hammer)
	PlayerData.pushProfile(player)
	return hammer
end

function Inventory.grantChest(player: Player, chestId: string, count: number)
	local profile = PlayerData.get(player)
	if not profile or not Config.CHEST_BY_ID[chestId] then
		return
	end
	profile.chests[chestId] = (profile.chests[chestId] or 0) + count
	PlayerData.pushProfile(player)
end

---------------------------------------------------------------------------
-- Remote handlers
---------------------------------------------------------------------------
local function onOpenChest(player: Player, rawChestId: unknown)
	if not RateLimit.allow(player, "OpenChest", 3, 4) then
		return
	end
	local chestId = Guard.id(rawChestId)
	if not chestId or not Config.CHEST_BY_ID[chestId] then
		return
	end
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	local owned = profile.chests[chestId] or 0
	if owned <= 0 then
		return
	end
	if #profile.hammers >= Config.MAX_HAMMERS then
		notice(player, "Your hammer rack is full! Scrap some hammers first.")
		return
	end

	local templateId, mutations = Loot.rollChest(chestId, nextNumber)
	if not templateId then
		return
	end
	profile.chests[chestId] = if owned > 1 then owned - 1 else nil
	local hammer = Inventory.grantHammer(player, templateId, mutations)
	if not hammer then
		profile.chests[chestId] = owned -- give the chest back
		return
	end
	Net.event("ChestRevealed"):FireClient(player, { chest = chestId, hammer = hammer })
end

local function onBuyChest(player: Player, rawChestId: unknown)
	if not RateLimit.allow(player, "BuyChest", 3, 4) then
		return
	end
	local chestId = Guard.id(rawChestId)
	local chest = chestId and Config.CHEST_BY_ID[chestId]
	if not chestId or not chest then
		return
	end
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	if profile.coins < chest.price then
		notice(player, "Not enough coins!")
		return
	end
	PlayerData.addCoins(player, -chest.price)
	Inventory.grantChest(player, chestId, 1)
end

local function onEquip(player: Player, rawHammerId: unknown)
	if not RateLimit.allow(player, "Equip", 4, 6) then
		return
	end
	local hammerId = Guard.id(rawHammerId)
	local profile = PlayerData.get(player)
	if not hammerId or not profile then
		return
	end
	if Runs.isActive(player) then
		notice(player, "Finish your run before switching hammers.")
		return
	end
	local hammer = findHammer(profile, hammerId)
	if not hammer then
		return
	end
	profile.equipped = hammer.id
	Stations.setHammer(player, hammer)
	PlayerData.pushProfile(player)
end

local function onScrap(player: Player, rawHammerId: unknown)
	if not RateLimit.allow(player, "Scrap", 6, 8) then
		return
	end
	local hammerId = Guard.id(rawHammerId)
	local profile = PlayerData.get(player)
	if not hammerId or not profile then
		return
	end
	local hammer, index = findHammer(profile, hammerId)
	if not hammer or not index then
		return
	end
	if hammer.id == profile.equipped or #profile.hammers <= 1 then
		notice(player, "You can't scrap your equipped hammer.")
		return
	end
	table.remove(profile.hammers, index)
	PlayerData.addCoins(player, Hammers.scrapValue(hammer))
	PlayerData.pushProfile(player)
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
function Inventory.init()
	Net.event("OpenChest").OnServerEvent:Connect(onOpenChest)
	Net.event("BuyChest").OnServerEvent:Connect(onBuyChest)
	Net.event("Equip").OnServerEvent:Connect(onEquip)
	Net.event("Scrap").OnServerEvent:Connect(onScrap)

	-- Show each player's equipped hammer on their bench once they load.
	PlayerData.Loaded:Connect(function(player, profile)
		for _, hammer in profile.hammers do
			if hammer.id == profile.equipped then
				Stations.setHammer(player, hammer)
			end
		end
	end)
end

return Inventory
