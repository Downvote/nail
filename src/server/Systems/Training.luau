--!strict
-- Training. While a player trains, their equipped hammer works a practice
-- nail on their bench by itself, one blow every TRAIN_INTERVAL seconds, and
-- every blow adds power to their profile (more with a better hammer).
-- The server keeps the clock and does the sums. The client only asks to
-- start or stop, and every client animates the blows from the bench's
-- TrainSeq attribute.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Hammers = require(Shared.Logic.Hammers)
local TrainingLogic = require(Shared.Logic.Training)

local RateLimit = require(script.Parent.Parent.Util.RateLimit)

local PlayerData = require(script.Parent.PlayerData)
local Stations = require(script.Parent.Stations)
local Runs = require(script.Parent.Runs)

type Session = {
	station: Model, -- kept so the bench can be tidied even after the player has gone
	nextBlow: number, -- os.clock()
	seq: number,
}

local Training = {}

local sessions: { [Player]: Session } = {}

local function send(player: Player, training: boolean, gain: number?)
	local profile = PlayerData.get(player)
	Net.event("Training"):FireClient(player, {
		training = training,
		power = if profile then profile.power else 0,
		gain = gain,
	})
end

local function stop(player: Player)
	local session = sessions[player]
	if not session then
		return
	end
	sessions[player] = nil
	session.station:SetAttribute("Training", false)
	if player.Parent then
		send(player, false, nil)
		PlayerData.pushProfile(player)
	end
end

local function start(player: Player)
	if sessions[player] then
		send(player, true, nil) -- already training: just resync
		return
	end
	local profile = PlayerData.get(player)
	local station = Stations.get(player)
	if not profile or not station then
		send(player, false, nil)
		return
	end
	if Runs.isActive(player) then
		Net.event("Notice"):FireClient(player, "Finish your run first!")
		send(player, false, nil)
		return
	end
	-- a clean bench with the equipped hammer on it
	Stations.resetRun(player)
	Stations.setHammer(player, Hammers.equipped(profile))
	local seq = station:GetAttribute("TrainSeq")
	sessions[player] = {
		station = station,
		nextBlow = os.clock() + Config.TRAIN_FIRST_DELAY,
		seq = if type(seq) == "number" then seq else 0,
	}
	station:SetAttribute("Training", true)
	send(player, true, nil)
end

local function blow(player: Player, session: Session)
	local profile = PlayerData.get(player)
	if not profile or Runs.isActive(player) then
		stop(player)
		return
	end
	-- the hammer's own stats: trained power never feeds back into training
	local gain = TrainingLogic.gainPerBlow(Hammers.stats(Hammers.equipped(profile)))
	profile.power += gain
	session.seq += 1
	session.station:SetAttribute("TrainSeq", session.seq)
	send(player, true, gain)
end

local function onTrain(player: Player, on: unknown)
	if not RateLimit.allow(player, "Train", 2, 4) then
		return
	end
	if typeof(on) ~= "boolean" then
		return
	end
	if on then
		start(player)
	else
		stop(player)
	end
end

function Training.isTraining(player: Player): boolean
	return sessions[player] ~= nil
end

function Training.init()
	Net.event("Train").OnServerEvent:Connect(onTrain)
	Players.PlayerRemoving:Connect(stop)
end

function Training.start()
	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		for player, session in sessions do
			if now >= session.nextBlow then
				session.nextBlow += Config.TRAIN_INTERVAL
				if session.nextBlow < now then
					session.nextBlow = now + Config.TRAIN_INTERVAL -- the server stalled: no catch-up burst
				end
				blow(player, session)
			end
		end
	end)
end

return Training
