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
-- The bottom bar's tabs. "work" is the bench itself.
export type Tab = "work" | "hammers" | "materials" | "upgrades" | "profile"

local State = {
	profile = nil :: Profile?,
	coins = 0,
	mode = "menu" :: Mode,
	tab = "work" :: Tab,
	-- An overlay is up over the bench (run summary, chest opening)
	overlay = false,
	run = nil :: RunState?, -- predicted; replaced by server state on reconcile
	runStats = nil :: HammerStats?, -- stats of the hammer the run started with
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
	ChestRevealed = Signal.new() :: Signal.Signal<ChestReveal>,
	Notice = Signal.new() :: Signal.Signal<string>,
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
