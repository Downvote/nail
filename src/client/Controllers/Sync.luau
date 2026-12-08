--!strict
-- Feeds server messages into State and reconciles the predicted run.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local Training = require(Shared.Logic.Training)
local State = require(script.Parent.Parent.State)

local Sync = {}

-- After a run ends, the summary waits long enough for the last hit (and a
-- snapped nail flying off) to play out on screen.
local SUMMARY_DELAY_SNAPPED = 1.3
local SUMMARY_DELAY_ENDED = 0.4
local endedCount = 0

function Sync.init()
	Net.event("Profile").OnClientEvent:Connect(function(profile: Types.Profile)
		State.profile = profile
		State.coins = profile.coins
		State.ProfileChanged:Fire(profile)
		State.CoinsChanged:Fire(profile.coins)
	end)

	Net.event("Coins").OnClientEvent:Connect(function(coins: number)
		State.coins = coins
		State.CoinsChanged:Fire(coins)
	end)

	Net.event("RunUpdate").OnClientEvent:Connect(function(update: Types.RunUpdate)
		-- Adopt the server's state unless newer predicted strikes are still in
		-- flight (they'll be confirmed by a later update).
		local seq = update.clientSeq
		if seq == nil or seq >= State.clientSeq then
			State.run = update.state
			if update.state.active and State.mode ~= "run" then
				local hammer = State.equippedHammer()
				local profile = State.profile
				State.runStats = if hammer
					then Training.apply(Hammers.stats(hammer), profile and profile.power)
					else nil
				State.setMode("run")
			end
			State.RunChanged:Fire(State.run)
		end
		if update.outcome then
			State.ServerOutcome:Fire(update.outcome)
		end
	end)

	Net.event("RunEnded").OnClientEvent:Connect(function(summary: Types.RunSummary)
		local run = State.run
		if run then
			run.active = false
		end
		State.lastSummary = summary
		State.RunEnded:Fire(summary)

		endedCount += 1
		local mine = endedCount
		local delaySeconds = if summary.snapped then SUMMARY_DELAY_SNAPPED else SUMMARY_DELAY_ENDED
		task.delay(delaySeconds, function()
			if endedCount == mine and (State.mode == "run" or State.mode == "starting") then
				State.setMode("summary")
			end
		end)
	end)

	Net.event("ChestRevealed").OnClientEvent:Connect(function(reveal: Types.ChestReveal)
		State.ChestRevealed:Fire(reveal)
	end)

	Net.event("Notice").OnClientEvent:Connect(function(message: string)
		State.Notice:Fire(message)
	end)

	Net.event("Training").OnClientEvent:Connect(function(update: Types.TrainingUpdate)
		local profile = State.profile
		if profile then
			profile.power = update.power
		end
		if update.gain then
			State.TrainBlow:Fire(update.gain, update.power)
		end
		State.PowerChanged:Fire(update.power)
		-- Only the player starts training (Actions.startTraining); news that it
		-- stopped (refused, or the bench was taken) puts the menu back.
		if not update.training and State.mode == "train" then
			State.setMode("menu")
		end
	end)
end

function Sync.start()
	Net.event("RequestSync"):FireServer()
end

return Sync
