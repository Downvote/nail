--!strict
-- Client-side store. Holds the last profile the server sent and a predicted
-- copy of the run, plus signals controllers subscribe to. UI renders from
-- here; nothing in here is trusted by the server.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Signal = require(Shared.Signal)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local Training = require(Shared.Logic.Training)

type Profile = Types.Profile
type RunState = Types.RunState
type HammerData = Types.HammerData
type HammerStats = Types.HammerStats
type RunStats = Types.RunStats
type StrikeOutcome = Types.StrikeOutcome
type RunSummary = Types.RunSummary

-- "train": the hammer is working a practice nail on its own (see Actions.startTraining)
export type Mode = "menu" | "starting" | "run" | "summary" | "train"
-- The bottom bar's tabs. "work" is the bench itself.
export type Tab = "work" | "hammers" | "train" | "profile"

local State = {
	profile = nil :: Profile?,
	coins = 0,
	mode = "menu" :: Mode,
	tab = "work" :: Tab,
	-- An overlay is up over the bench (the run summary)
	overlay = false,
	run = nil :: RunState?, -- predicted; replaced by server state on reconcile
	runStats = nil :: RunStats?, -- what the run plays with (hammer and power, as it started)
	clientSeq = 0, -- strikes sent this session
	lastSummary = nil :: RunSummary?,
	hasStruck = false, -- any strike yet this session (for the tutorial hint)

	ProfileChanged = Signal.new() :: Signal.Signal<Profile>,
	CoinsChanged = Signal.new() :: Signal.Signal<number>,
	ModeChanged = Signal.new() :: Signal.Signal<Mode>,
	TabChanged = Signal.new() :: Signal.Signal<Tab>,
	OverlayChanged = Signal.new() :: Signal.Signal<boolean>,
	RunChanged = Signal.new() :: Signal.Signal<RunState?>,
	-- A local strike was predicted: (outcome)
	Struck = Signal.new() :: Signal.Signal<StrikeOutcome>,
	-- The server confirmed a strike outcome (authoritative rewards)
	ServerOutcome = Signal.new() :: Signal.Signal<StrikeOutcome>,
	RunEnded = Signal.new() :: Signal.Signal<RunSummary>,
	Notice = Signal.new() :: Signal.Signal<string>,
	-- Trained power changed: (power)
	PowerChanged = Signal.new() :: Signal.Signal<number>,
	-- A training blow landed on the server: (power it earned, power now)
	TrainBlow = Signal.new() :: Signal.Signal<number, number>,
}

function State.setMode(mode: Mode)
	if State.mode ~= mode then
		State.mode = mode
		State.ModeChanged:Fire(mode)
	end
end

function State.setTab(tab: Tab)
	if State.tab ~= tab then
		State.tab = tab
		State.TabChanged:Fire(tab)
	end
end

function State.setOverlay(shown: boolean)
	if State.overlay ~= shown then
		State.overlay = shown
		State.OverlayChanged:Fire(shown)
	end
end

function State.equippedHammer(): HammerData?
	local profile = State.profile
	return if profile then Hammers.equipped(profile) else nil
end

function State.equippedStats(): HammerStats?
	local hammer = State.equippedHammer()
	return if hammer then Hammers.stats(hammer) else nil
end

-- What a run started now would play with: the equipped hammer and the
-- player's power (nil before the profile arrives).
function State.currentRunStats(): RunStats?
	local hammer = State.equippedHammer()
	local profile = State.profile
	if not hammer or not profile then
		return nil
	end
	return Training.runStats(Hammers.template(hammer), profile.power)
end

-- The player's trained power (0 before the profile arrives).
function State.power(): number
	local profile = State.profile
	return if profile then profile.power else 0
end

-- True while the camera should sit at the bench (a run, or training).
function State.atBench(): boolean
	local mode = State.mode
	return mode == "run" or mode == "starting" or mode == "train"
end

return State
