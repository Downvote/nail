--!strict
-- The first-join tutorial, server side: the client says it was finished or
-- skipped (TutorialDone) and the profile remembers, so it never shows
-- again. Nothing else rides on it, so the client's word is enough. Its
-- build step asks for its three materials (TutorialGift): given once ever,
-- and only while the tutorial isn't done (profile.tutorialGift).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)
local Build = require(Shared.Logic.Build)
local Logic = require(Shared.Logic.Tutorial)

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

local function onTutorialGift(player: Player)
	if not RateLimit.allow(player, "TutorialGift", 0.2, 2) then
		return
	end
	local profile = PlayerData.get(player)
	if not profile or profile.tutorialDone or profile.tutorialGift then
		return
	end
	profile.tutorialGift = true
	for _, key in Logic.GIFT do
		Build.gather(profile, key)
	end
	PlayerData.pushProfile(player)
end

function Tutorial.init()
	Net.event("TutorialDone").OnServerEvent:Connect(onTutorialDone)
	Net.event("TutorialGift").OnServerEvent:Connect(onTutorialGift)
end

return Tutorial
