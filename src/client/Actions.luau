--!strict
-- Requests the client can make. These only ask; the server decides.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Net = require(ReplicatedStorage.Shared.Net)
local Run = require(ReplicatedStorage.Shared.Logic.Run)
local State = require(script.Parent.State)

local Actions = {}

-- From the menu, or straight from a run's summary (AGAIN!). Not while
-- training or in a run.
function Actions.startRun()
	local mode = State.mode
	if (mode ~= "menu" and mode ~= "summary") or not State.profile then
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

-- Pause, or carry on. Predicted at once (the hammer stops, or starts again
-- from the left); the server's answer replaces the prediction.
function Actions.setPaused(paused: boolean)
	local run = State.run
	if State.mode ~= "run" or not run or not run.active then
		return
	end
	local now = Workspace:GetServerTimeNow()
	local changed = if paused then Run.pause(run, now) else Run.resume(run, now)
	if changed then
		Net.event("PauseRun"):FireServer(paused)
		State.RunChanged:Fire(run)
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

-- Sell one hammer (the remote is still called Scrap).
function Actions.scrap(hammerId: string)
	Net.event("Scrap"):FireServer(hammerId)
end

-- Sell every plain, unequipped hammer of a rarity.
function Actions.sellRarity(rarityId: string)
	Net.event("SellRarity"):FireServer(rarityId)
end

-- Turn selling duplicates as chests open on or off. The switch shows the
-- new setting at once (Collection), but the profile only changes when the
-- server's copy arrives.
function Actions.setAutoSell(on: boolean)
	Net.event("SetAutoSell"):FireServer(on)
end

-- Training: the camera goes to the bench at once and the server starts the
-- blows. If the server says no (or later says training stopped), Sync puts
-- the menu back.
function Actions.startTraining()
	if State.mode ~= "menu" or not State.profile then
		return
	end
	State.setMode("train")
	Net.event("Train"):FireServer(true)
end

function Actions.stopTraining()
	if State.mode == "train" then
		State.setMode("menu")
	end
	Net.event("Train"):FireServer(false)
end

-- Which material runs start on (any the player has reached).
function Actions.selectMaterial(index: number)
	Net.event("SelectMaterial"):FireServer(index)
end

return Actions
