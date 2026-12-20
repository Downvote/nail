--!strict
-- Feeds server messages into State and reconciles the predicted bench.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local State = require(script.Parent.Parent.State)

local Sync = {}

function Sync.init()
	Net.event("Profile").OnClientEvent:Connect(function(profile: Types.Profile)
		State.profile = profile
		-- the bench swings whatever is equipped (the server does the same)
		State.runStats = State.currentRunStats()
		State.ProfileChanged:Fire(profile)
	end)

	Net.event("RunUpdate").OnClientEvent:Connect(function(update: Types.RunUpdate)
		-- Adopt the server's state unless newer predicted strikes are still in
		-- flight (they'll be confirmed by a later update).
		local seq = update.clientSeq
		if seq == nil or seq >= State.clientSeq then
			State.run = update.state
			if not State.runStats then
				State.runStats = State.currentRunStats()
			end
			State.RunChanged:Fire(State.run)
		end
		if update.outcome then
			State.ServerOutcome:Fire(update.outcome)
		end
	end)

	Net.event("Notice").OnClientEvent:Connect(function(message: string)
		State.Notice:Fire(message)
	end)

	Net.event("Leaderboards").OnClientEvent:Connect(function(boards: unknown)
		if type(boards) == "table" then
			State.boards = boards :: any
			State.BoardsChanged:Fire()
		end
	end)

	Net.event("RetryOffer").OnClientEvent:Connect(function(materialId: string, untilTime: number)
		State.RetryOffered:Fire(materialId, untilTime)
	end)

	Net.event("WheelSpun").OnClientEvent
		:Connect(function(segment: number, potionId: string, count: number)
			State.WheelSpun:Fire(segment, potionId, count)
		end)

	Net.event("UpgradeBought").OnClientEvent:Connect(function(id: unknown)
		if type(id) == "string" then
			State.UpgradeBought:Fire(id)
		end
	end)

	Net.event("WelcomeBack").OnClientEvent:Connect(function(report: unknown)
		if type(report) == "table" then
			State.WelcomeBack:Fire(report :: any)
		end
	end)

	Net.event("BrewsBottled").OnClientEvent:Connect(function(potions: unknown)
		if type(potions) == "table" then
			State.BrewsBottled:Fire(potions :: any)
		end
	end)
end

function Sync.start()
	Net.event("RequestSync"):FireServer()
end

return Sync
