--!strict
-- Chests and hammers: opening, buying, equipping and selling (one hammer, a
-- whole rarity, and the auto-sell switch). Every handler validates its
-- arguments and checks the server-side profile; prices, drop tables and sell
-- values come from Config, never from the client. Opening itself lives in
-- Chests, which Runs also uses. Players see "Sell"; the one-hammer remote is
-- still called Scrap.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local Selling = require(Shared.Logic.Selling)
local Format = require(Shared.Logic.Format)

local ServerUtil = script.Parent.Parent.Util
local Guard = require(ServerUtil.Guard)
local RateLimit = require(ServerUtil.RateLimit)

local PlayerData = require(script.Parent.PlayerData)
local Chests = require(script.Parent.Chests)
local Stations = require(script.Parent.Stations)
local Runs = require(script.Parent.Runs)

type Profile = Types.Profile
type HammerData = Types.HammerData

local Inventory = {}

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

-- Adds a hammer to the profile (no checks beyond rack space, and never
-- auto-sold). Returns it.
function Inventory.grantHammer(
	player: Player,
	templateId: string,
	mutations: { string }
): HammerData?
	local hammer = Chests.grantHammer(player, templateId, mutations)
	if hammer then
		PlayerData.pushProfile(player)
	end
	return hammer
end

function Inventory.grantChest(player: Player, chestId: string, count: number)
	Chests.grant(player, chestId, count)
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
	local reveal, failure = Chests.open(player, chestId)
	if failure == "full" then
		notice(player, "Your hammer rack is full! Sell some hammers first.")
	end
	if not reveal then
		return
	end
	PlayerData.pushProfile(player)
	Net.event("ChestRevealed"):FireClient(player, reveal)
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
		notice(player, "You can't sell your equipped hammer.")
		return
	end
	table.remove(profile.hammers, index)
	PlayerData.addCoins(player, Hammers.scrapValue(hammer))
	PlayerData.pushProfile(player)
end

-- Sells every hammer of one rarity except the equipped one and mutated ones
-- (Selling.planRarity decides, from the server's profile).
local function onSellRarity(player: Player, rawRarityId: unknown)
	if not RateLimit.allow(player, "SellRarity", 1, 3) then
		return
	end
	local rarityId = Guard.id(rawRarityId)
	local rarity = if rarityId then Config.RARITY_BY_ID[rarityId] else nil
	local profile = PlayerData.get(player)
	if not rarity or not profile then
		return
	end
	local plan = Selling.planRarity(profile, rarity.id)
	if #plan.ids == 0 then
		notice(player, `No {rarity.id} hammers to sell`)
		return
	end
	local sold = Selling.removeHammers(profile, plan.ids)
	PlayerData.addCoins(player, plan.total)
	PlayerData.pushProfile(player)
	local noun = if sold == 1 then "hammer" else "hammers"
	notice(player, `Sold {sold} {rarity.id} {noun} for {Format.number(plan.total)} coins`)
end

local function onSetAutoSell(player: Player, rawOn: unknown)
	if not RateLimit.allow(player, "SetAutoSell", 2, 4) then
		return
	end
	if typeof(rawOn) ~= "boolean" then
		return
	end
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	profile.autoSell = rawOn == true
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
	Net.event("SellRarity").OnServerEvent:Connect(onSellRarity)
	Net.event("SetAutoSell").OnServerEvent:Connect(onSetAutoSell)

	-- Show each player's equipped hammer on their bench once they load.
	PlayerData.Loaded:Connect(function(player, profile)
		Stations.setHammer(player, Hammers.equipped(profile))
	end)
end

return Inventory
