--!strict
-- Choosing the material runs start on. What's unlocked comes from the
-- server-side profile; the client only says which material.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local ServerUtil = script.Parent.Parent.Util
local Guard = require(ServerUtil.Guard)
local RateLimit = require(ServerUtil.RateLimit)

local PlayerData = require(script.Parent.PlayerData)

local Workshop = {}

local function notice(player: Player, message: string)
	Net.event("Notice"):FireClient(player, message)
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
	Net.event("SelectMaterial").OnServerEvent:Connect(onSelectMaterial)
end

return Workshop
