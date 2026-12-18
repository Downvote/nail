--!strict
-- The first-join tutorial, server side: the client says it was finished or
-- skipped (TutorialDone) and the profile remembers, so it never shows
-- again. Nothing else rides on it, so the client's word is enough.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)

local ServerUtil = script.Parent.Parent.Util
local RateLimit = require(ServerUtil.RateLimit)

local PlayerData = require(script.Parent.PlayerData)

local Tutorial = {}

local function onTutorialDone(player: Player)
	if not RateLimit.allow(player, "TutorialDone", 0.2, 2) then
		return
	end
	local profile = PlayerData.get(player)
	if not profile or profile.tutorialDone then
		return
	end
	profile.tutorialDone = true
	PlayerData.pushProfile(player)
end

function Tutorial.init()
	Net.event("TutorialDone").OnServerEvent:Connect(onTutorialDone)
end

return Tutorial
