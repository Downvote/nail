--!strict
-- Augments, server side: exchanging tokens for one and equipping one
-- (Logic/Augments; Config.AUGMENTS). The client only asks; what is held,
-- what it costs and what is owned are the server's. Tokens themselves come
-- off the bench (Systems/Runs).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local AugmentLogic = require(Shared.Logic.Augments)

local ServerUtil = script.Parent.Parent.Util
local Guard = require(ServerUtil.Guard)
local RateLimit = require(ServerUtil.RateLimit)

local PlayerData = require(script.Parent.PlayerData)
local Runs = require(script.Parent.Runs)

local Augments = {}

local WHY_NOT: { [string]: string } = {
	owned = "You already have that augment",
	tokens = "Not enough tokens",
	season = "Christmas is over: that augment can't be had any more",
}

local function onExchange(player: Player, rawId: unknown)
	if not RateLimit.allow(player, "ExchangeAugment", 2, 4) then
		return
	end
	local id = Guard.id(rawId, 24)
	local profile = PlayerData.get(player)
	if not id or not profile or not AugmentLogic.get(id) then
		return
	end
	local ok, why = AugmentLogic.exchange(profile, id, Workspace:GetServerTimeNow())
	if not ok then
		Net.event("Notice")
			:FireClient(player, WHY_NOT[why or ""] or "That can't be exchanged right now")
		return
	end
	-- the first augment goes straight on
	if profile.augment == id then
		Runs.refresh(player)
	end
	PlayerData.pushProfile(player)
	Net.event("AugmentExchanged"):FireClient(player, id)
end

-- "" takes the augment worn off.
local function onEquip(player: Player, rawId: unknown)
	if not RateLimit.allow(player, "EquipAugment", 4, 8) then
		return
	end
	local id = if rawId == "" then "" else Guard.id(rawId, 24)
	local profile = PlayerData.get(player)
	if not id or not profile then
		return
	end
	if AugmentLogic.equip(profile, id) then
		Runs.refresh(player)
		PlayerData.pushProfile(player)
	end
end

function Augments.init()
	Net.event("ExchangeAugment").OnServerEvent:Connect(onExchange)
	Net.event("EquipAugment").OnServerEvent:Connect(onEquip)
end

-- Every augment's id fits the remote's id guard.
for _, def in Config.EVERY_AUGMENT do
	assert(#def.id <= 24, `augment id too long: {def.id}`)
end

return Augments
