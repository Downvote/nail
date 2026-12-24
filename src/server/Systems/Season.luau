--!strict
-- Christmas, server side (Logic/Season, Config.CHRISTMAS_ENDS): the moment
-- it ends (or a test turns it on or off, /christmas), every bench goes on
-- with or without Snow Tokens, and every client is told, so the
-- decorations come down and the Market's row closes without a rejoin.
--
-- Clients go by the date themselves; only a test's choice has to be sent:
-- Workspace's Christmas attribute, true or false, nil when it goes by the
-- date (Client.Controllers.Christmas).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Season = require(ReplicatedStorage.Shared.Logic.Season)

local PlayerData = require(script.Parent.PlayerData)
local Runs = require(script.Parent.Runs)

local SeasonSystem = {}

local was: boolean? = nil

-- Every bench again, if it became Christmas or stopped being it.
local function check()
	local is = Season.christmas(Workspace:GetServerTimeNow())
	if is == was then
		return
	end
	local first = was == nil
	was = is
	if first then
		return -- the benches start out right
	end
	for _, player in Players:GetPlayers() do
		if PlayerData.get(player) then
			Runs.refresh(player)
			PlayerData.pushProfile(player)
		end
	end
end

-- QA only (Cheats): on or off whatever the date, nil by the date again.
function SeasonSystem.force(on: boolean?)
	Season.force(on)
	Workspace:SetAttribute("Christmas", on)
	check()
end

function SeasonSystem.start()
	check()
	while true do
		task.wait(1)
		check()
	end
end

return SeasonSystem
