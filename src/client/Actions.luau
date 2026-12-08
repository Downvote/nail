--!strict
-- Requests the client can make. These only ask; the server decides.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local State = require(script.Parent.State)

local Actions = {}

function Actions.startRun()
	if State.mode == "run" or State.mode == "starting" or not State.profile then
		return
	end
	State.run = nil -- the last run's nail shouldn't linger while we wait
	State.setMode("starting")
	Net.event("StartRun"):FireServer()
	task.delay(4, function()
		if State.mode == "starting" then
			State.setMode("menu") -- no answer; let them try again
		end
	end)
end

function Actions.endRun()
	if State.mode == "run" then
		Net.event("EndRun"):FireServer()
	end
end

function Actions.openChest(chestId: string)
	Net.event("OpenChest"):FireServer(chestId)
end

function Actions.buyChest(chestId: string)
	Net.event("BuyChest"):FireServer(chestId)
end

function Actions.equip(hammerId: string)
	Net.event("Equip"):FireServer(hammerId)
end

function Actions.scrap(hammerId: string)
	Net.event("Scrap"):FireServer(hammerId)
end

function Actions.buyUpgrade(upgradeId: string)
	Net.event("BuyUpgrade"):FireServer(upgradeId)
end

-- Which material runs start on (any the player has reached).
function Actions.selectMaterial(index: number)
	Net.event("SelectMaterial"):FireServer(index)
end

return Actions
