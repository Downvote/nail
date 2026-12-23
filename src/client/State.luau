--!strict
-- Client-side store. Holds the last profile the server sent and a predicted
-- copy of the bench, plus signals controllers subscribe to. UI renders from
-- here; nothing in here is trusted by the server.
--
-- There are no runs: the bench is always there (Logic/Run), and the Work tab
-- is the bench itself.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Signal = require(Shared.Signal)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local Stats = require(Shared.Logic.Stats)
local Leaderboard = require(Shared.Logic.Leaderboard)

type Profile = Types.Profile
type RunState = Types.RunState
type HammerData = Types.HammerData
type HammerStats = Types.HammerStats
type RunStats = Types.RunStats
type StrikeOutcome = Types.StrikeOutcome

-- The sidebar's tabs. "work" is the bench itself and "sandbox" your plot;
-- "bag" is the plot's own page (blocks, items, crafting), opened from there.
export type Tab =
	"work"
	| "sandbox"
	| "bag"
	| "hammer"
	| "materials"
	| "potions"
	| "market"
	| "wheel"
	| "stats"
-- Where your character is: at the bench, in the plaza (Server.Systems.Plaza)
-- or out on the sandbox's plots (Server.Systems.Sandbox).
export type Place = "bench" | "plaza" | "plot"

local State = {
	profile = nil :: Profile?,
	tab = "work" :: Tab,
	run = nil :: RunState?, -- predicted; replaced by server state on reconcile
	runStats = nil :: RunStats?, -- what the bench plays with: the equipped hammer
	clientSeq = 0, -- strikes sent this session
	hasStruck = false, -- any strike yet this session (for the tutorial hint)
	-- AUTO is on: the hammer strikes by itself on nails up to its cap
	-- (Run.canAuto), and waits on rarer ones for you.
	auto = false,
	place = "bench" :: Place,
	-- Away from the bench, wherever that is. In the plaza the bench holds
	-- meanwhile; out on the plots AUTO works on.
	outside = false,
	travelling = false, -- fading between two places

	ProfileChanged = Signal.new() :: Signal.Signal<Profile>,
	TabChanged = Signal.new() :: Signal.Signal<Tab>,
	OutsideChanged = Signal.new() :: Signal.Signal<boolean>,
	PlaceChanged = Signal.new() :: Signal.Signal<Place>,
	-- Counts of materials or sandbox items changed without a whole profile
	-- ("PlotStock", or a guess ahead of it)
	StockChanged = Signal.new() :: Signal.Signal<>,
	AutoChanged = Signal.new() :: Signal.Signal<boolean>,
	RunChanged = Signal.new() :: Signal.Signal<RunState?>,
	-- A local strike was predicted: (outcome)
	Struck = Signal.new() :: Signal.Signal<StrikeOutcome>,
	-- The server confirmed a strike outcome (authoritative rewards)
	ServerOutcome = Signal.new() :: Signal.Signal<StrikeOutcome>,
	Notice = Signal.new() :: Signal.Signal<string>,
	-- A nail was lost and can be retried until server time `until`
	-- (materialId, until)
	RetryOffered = Signal.new() :: Signal.Signal<string, number>,
	-- The Daily Wheel stopped: (segment, potionId, count); segment 0: the
	-- server gave no spin
	WheelSpun = Signal.new() :: Signal.Signal<number, string, number>,
	-- A workshop upgrade was just bought: (upgradeId)
	UpgradeBought = Signal.new() :: Signal.Signal<string>,
	-- Tokens were just exchanged for an augment: (augmentId)
	AugmentExchanged = Signal.new() :: Signal.Signal<string>,
	-- What the workshop made while the player was away (Logic/Offline)
	WelcomeBack = Signal.new() :: Signal.Signal<Types.OfflineReport>,
	-- AUTO was pressed by a player who has to join the group first
	AutoLocked = Signal.new() :: Signal.Signal<>,
	-- The leaderboards as the server last sent them (Systems/Leaderboards):
	-- every board's rows, best first; empty until the first comes
	boards = {} :: Leaderboard.Boards,
	BoardsChanged = Signal.new() :: Signal.Signal<>,
	-- The sidebar's right edge and lowest point, in pixels from the
	-- top-left of the screen's safe area (Menu): what sits along the bottom
	-- left (Wallet's potion chips) keeps clear of it.
	navRight = 0,
	navBottom = 0,
	NavMoved = Signal.new() :: Signal.Signal<>,
}

function State.setTab(tab: Tab)
	if State.tab ~= tab then
		State.tab = tab
		State.TabChanged:Fire(tab)
	end
end

function State.setNav(right: number, bottom: number)
	if State.navRight ~= right or State.navBottom ~= bottom then
		State.navRight, State.navBottom = right, bottom
		State.NavMoved:Fire()
	end
end

function State.setPlace(place: Place)
	if State.place == place then
		return
	end
	local was = State.outside
	State.place = place
	State.outside = place ~= "bench"
	State.PlaceChanged:Fire(place)
	if was ~= State.outside then
		State.OutsideChanged:Fire(State.outside)
	end
	-- the tab that shows no page is the place you are at
	if place == "plot" then
		if State.tab == "work" then
			State.setTab("sandbox")
		end
	elseif State.tab == "sandbox" or State.tab == "bag" then
		State.setTab("work")
	end
end

-- The tab with no page open, where you are.
function State.home(): Tab
	return if State.place == "plot" then "sandbox" else "work"
end

-- Out on the plots with no page open: clicks build.
function State.building(): boolean
	return State.place == "plot" and State.tab == "sandbox" and not State.travelling
end

function State.setAuto(on: boolean)
	if State.auto ~= on then
		State.auto = on
		State.AutoChanged:Fire(on)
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

-- What the bench plays with: the equipped hammer, with the potions working
-- and the passes owned (nil before the profile arrives). The server plays
-- with the same (Stats.forProfile).
function State.currentRunStats(): RunStats?
	local profile = State.profile
	return if profile then Stats.forProfile(profile, Workspace:GetServerTimeNow()) else nil
end

-- The camera sits at the bench: the Work tab, in the workshop.
function State.atBench(): boolean
	return State.tab == "work" and not State.outside
end

-- Your clicks strike the nail: at the bench and not fading anywhere.
function State.working(): boolean
	return State.atBench() and not State.travelling
end

return State
