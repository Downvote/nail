--!strict
-- The workshop's own progress: buying upgrades and choosing the material
-- runs start on. Prices, levels and what's unlocked come from Config and the
-- server-side profile; the client only says which upgrade or material.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Upgrades = require(Shared.Logic.Upgrades)

local ServerUtil = script.Parent.Parent.Util
local Guard = require(ServerUtil.Guard)
local RateLimit = require(ServerUtil.RateLimit)

local PlayerData = require(script.Parent.PlayerData)

local Workshop = {}

local function notice(player: Player, message: string)
	Net.event("Notice"):FireClient(player, message)
end

local function onBuyUpgrade(player: Player, rawId: unknown)
	if not RateLimit.allow(player, "BuyUpgrade", 4, 8) then
		return
	end
	local id = Guard.id(rawId)
	local def = id and Config.UPGRADE_BY_ID[id]
	local profile = PlayerData.get(player)
	if not id or not def or not profile then
		return
	end
	local level = Upgrades.level(profile.upgrades, id)
	local cost = Upgrades.cost(id, level)
	if not cost then
		notice(player, `{def.name} is maxed out!`)
		return
	end
	if profile.coins < cost then
		notice(player, "Not enough coins!")
		return
	end
	PlayerData.addCoins(player, -cost)
	profile.upgrades[id] = level + 1
	PlayerData.pushProfile(player)
end

local function onSelectMaterial(player: Player, rawIndex: unknown)
	if not RateLimit.allow(player, "SelectMaterial", 4, 6) then
		return
	end
	local index = Guard.integer(rawIndex, #Config.MATERIALS + 1) -- max is exclusive
	local profile = PlayerData.get(player)
	if not index or index < 1 or not profile then
		return
	end
	if index > profile.bestMaterial then
		notice(player, "Reach that material in a run to unlock it!")
		return
	end
	profile.startMaterial = index
	PlayerData.pushProfile(player)
end

function Workshop.init()
	Net.event("BuyUpgrade").OnServerEvent:Connect(onBuyUpgrade)
	Net.event("SelectMaterial").OnServerEvent:Connect(onSelectMaterial)
end

return Workshop
