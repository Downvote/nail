--!strict
-- Client-side store. Holds the last profile the server sent and a predicted
-- copy of the run, plus signals controllers subscribe to. UI renders from
-- here; nothing in here is trusted by the server.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Signal = require(Shared.Signal)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)

type Profile = Types.Profile
type RunState = Types.RunState
type HammerData = Types.HammerData
type HammerStats = Types.HammerStats
type StrikeOutcome = Types.StrikeOutcome
type RunSummary = Types.RunSummary
type ChestReveal = Types.ChestReveal

export type Mode = "menu" | "starting" | "run" | "summary"

local State = {
	profile = nil :: Profile?,
	coins = 0,
	mode = "menu" :: Mode,
	run = nil :: RunState?, -- predicted; replaced by server state on reconcile
	runStats = nil :: HammerStats?, -- stats of the hammer the run started with
	clientSeq = 0, -- strikes sent this session
	lastSummary = nil :: RunSummary?,
	hasStruck = false, -- any strike yet this session (for the tutorial hint)

	ProfileChanged = Signal.new() :: Signal.Signal<Profile>,
	CoinsChanged = Signal.new() :: Signal.Signal<number>,
	ModeChanged = Signal.new() :: Signal.Signal<Mode>,
	RunChanged = Signal.new() :: Signal.Signal<RunState?>,
	-- A local strike was predicted: (outcome, cooldownSeconds)
	Struck = Signal.new() :: Signal.Signal<StrikeOutcome, number>,
	-- The server confirmed a strike outcome (authoritative rewards)
	ServerOutcome = Signal.new() :: Signal.Signal<StrikeOutcome>,
	RunEnded = Signal.new() :: Signal.Signal<RunSummary>,
	ChestRevealed = Signal.new() :: Signal.Signal<ChestReveal>,
	Notice = Signal.new() :: Signal.Signal<string>,
}

function State.setMode(mode: Mode)
	if State.mode ~= mode then
		State.mode = mode
		State.ModeChanged:Fire(mode)
	end
end

function State.equippedHammer(): HammerData?
	local profile = State.profile
	if not profile then
		return nil
	end
	for _, hammer in profile.hammers do
		if hammer.id == profile.equipped then
			return hammer
		end
	end
	return profile.hammers[1]
end

function State.equippedStats(): HammerStats?
	local hammer = State.equippedHammer()
	return if hammer then Hammers.stats(hammer) else nil
end

function State.unopenedChests(): number
	local total = 0
	local profile = State.profile
	if profile then
		for _, count in profile.chests do
			total += count
		end
	end
	return total
end

return State
