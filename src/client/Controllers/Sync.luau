--!strict
-- Feeds server messages into State and reconciles the predicted run.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local State = require(script.Parent.Parent.State)

local Sync = {}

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
				State.runStats = if hammer then Hammers.stats(hammer) else nil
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
		State.setMode("summary")
		State.RunEnded:Fire(summary)
	end)

	Net.event("ChestRevealed").OnClientEvent:Connect(function(reveal: Types.ChestReveal)
		State.ChestRevealed:Fire(reveal)
	end)

	Net.event("Notice").OnClientEvent:Connect(function(message: string)
		State.Notice:Fire(message)
	end)
end

function Sync.start()
	Net.event("RequestSync"):FireServer()
end

return Sync
