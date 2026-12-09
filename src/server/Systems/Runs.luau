--!strict
-- Authoritative nailing runs. The client sends only "I struck at server time
-- t"; the server bounds t by the player's latency, recomputes everything with
-- the shared Run logic, and hands out coins and chests itself.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local Run = require(Shared.Logic.Run)
local Hammers = require(Shared.Logic.Hammers)
local Training = require(Shared.Logic.Training)

local ServerUtil = script.Parent.Parent.Util
local Guard = require(ServerUtil.Guard)
local RateLimit = require(ServerUtil.RateLimit)

local PlayerData = require(script.Parent.PlayerData)
local Chests = require(script.Parent.Chests)
local Stations = require(script.Parent.Stations)

type RunState = Types.RunState
type HammerStats = Types.HammerStats
type HammerData = Types.HammerData
type StrikeOutcome = Types.StrikeOutcome
type RunSummary = Types.RunSummary
type ChestReveal = Types.ChestReveal

type Session = {
	state: RunState,
	hammer: HammerData,
	stats: HammerStats,
	awarded: number, -- whole coins already paid out this run
	previousBest: number,
}

local Runs = {}

local sessions: { [Player]: Session } = {}

local function sendUpdate(
	player: Player,
	session: Session,
	outcome: StrikeOutcome?,
	clientSeq: number?
)
	Net.event("RunUpdate"):FireClient(player, {
		state = session.state,
		outcome = outcome,
		clientSeq = clientSeq,
	})
end

local function finish(player: Player, session: Session, snapped: boolean)
	if sessions[player] ~= session then
		return
	end
	sessions[player] = nil
	local state = session.state
	state.active = false

	-- Open every chest the run found. Any that don't fit on a full rack stay
	-- in the chest inventory for later. Duplicates auto-sell takes are paid
	-- for as they open and listed with what they sold for.
	local found: { ChestReveal } = {}
	local kept = 0
	for _, chestId in state.chestsEarned do
		local reveal, failure = Chests.open(player, chestId)
		if reveal then
			table.insert(found, reveal)
		elseif failure ~= "none" then
			kept += 1
		end
	end

	local summary: RunSummary = {
		totalDepth = state.totalDepth,
		nailsDriven = state.nailsDriven,
		materialIndex = state.materialIndex,
		coinsEarned = session.awarded,
		chestsEarned = state.chestsEarned,
		newBest = state.totalDepth > session.previousBest and state.totalDepth > 0,
		snapped = snapped,
		hammersFound = found,
		chestsKept = kept,
	}
	Net.event("RunEnded"):FireClient(player, summary)
	PlayerData.pushProfile(player)

	-- Leave the snapped nail on show for a moment, then tidy the bench.
	task.delay(2.5, function()
		if player.Parent and not sessions[player] then
			Stations.resetRun(player)
		end
	end)
end

---------------------------------------------------------------------------
-- Remote handlers
---------------------------------------------------------------------------
local function onStartRun(player: Player)
	if not RateLimit.allow(player, "StartRun", 1, 3) then
		return
	end
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	local existing = sessions[player]
	if existing then
		sendUpdate(player, existing, nil, nil) -- already running: resync
		return
	end

	local hammer = Hammers.equipped(profile)
	-- trained power is locked in for the whole run
	local stats = Training.apply(Hammers.stats(hammer), profile.power)
	local startMaterial =
		math.clamp(profile.startMaterial, 1, math.min(profile.bestMaterial, #Config.MATERIALS))
	local session: Session = {
		state = Run.new(Workspace:GetServerTimeNow(), stats, startMaterial),
		hammer = hammer,
		stats = stats,
		awarded = 0,
		previousBest = profile.bestDepth,
	}
	sessions[player] = session
	profile.runs += 1

	Stations.setHammer(player, hammer)
	Stations.applyRun(player, session.state, nil)
	sendUpdate(player, session, nil, nil)
end

local function onStrike(player: Player, rawTime: unknown, rawSeq: unknown)
	-- No cooldown, so allow fast clicking (Run.canStrike still needs a tiny gap)
	if not RateLimit.allow(player, "Strike", 20, 10) then
		return
	end
	local clientTime = Guard.finiteNumber(rawTime)
	if clientTime == nil then
		return
	end
	local clientSeq = Guard.integer(rawSeq, 2 ^ 31)

	local session = sessions[player]
	local profile = PlayerData.get(player)
	if not session or not profile then
		return
	end
	local state = session.state

	-- The client stamps its strike with its synced server clock. Accept that
	-- stamp only within the player's latency budget, so a lagging player is
	-- judged on what they saw and nobody can pick a time from the past.
	local now = Workspace:GetServerTimeNow()
	local maxLag = math.clamp(
		Config.STRIKE_LAG_BASE + player:GetNetworkPing() * Config.STRIKE_LAG_PING_SHARE,
		Config.STRIKE_LAG_BASE,
		Config.STRIKE_LAG_MAX
	)
	local t = math.clamp(clientTime, now - maxLag, now + Config.STRIKE_FUTURE_TOLERANCE)

	if not Run.canStrike(state, t) then
		sendUpdate(player, session, nil, clientSeq) -- roll back the client's prediction
		return
	end

	local outcome = Run.strike(state, t, session.stats)

	-- Rewards
	local whole = math.floor(state.coinsEarned)
	if whole > session.awarded then
		PlayerData.addCoins(player, whole - session.awarded)
		session.awarded = whole
	end
	for _, chestId in outcome.chests do
		profile.chests[chestId] = (profile.chests[chestId] or 0) + 1
	end
	if outcome.nailCompleted then
		profile.totalNails += 1
	end
	profile.bestMaterial = math.max(profile.bestMaterial, state.materialIndex)
	if state.totalDepth > profile.bestDepth then
		profile.bestDepth = state.totalDepth
		PlayerData.refreshLeaderstats(player)
	end
	if #outcome.chests > 0 or outcome.nailCompleted then
		PlayerData.pushProfile(player)
	end

	Stations.applyRun(player, state, outcome)
	sendUpdate(player, session, outcome, clientSeq)

	if outcome.snapped then
		finish(player, session, true)
	end
end

local function onEndRun(player: Player)
	if not RateLimit.allow(player, "EndRun", 1, 3) then
		return
	end
	local session = sessions[player]
	if session then
		session.state.active = false
		Stations.applyRun(player, session.state, nil)
		finish(player, session, false)
	end
end

-- Pause or carry on. The run's clock stands still while paused (see
-- Run.pause); carrying on starts the hammer again from the far left.
local function onPauseRun(player: Player, rawPaused: unknown)
	if not RateLimit.allow(player, "PauseRun", 2, 4) then
		return
	end
	if typeof(rawPaused) ~= "boolean" then
		return
	end
	local session = sessions[player]
	if not session then
		return
	end
	local now = Workspace:GetServerTimeNow()
	local changed = if rawPaused
		then Run.pause(session.state, now)
		else Run.resume(session.state, now)
	if changed then
		Stations.applyRun(player, session.state, nil)
	end
	sendUpdate(player, session, nil, nil)
end

local function onRequestSync(player: Player)
	if not RateLimit.allow(player, "RequestSync", 0.5, 3) then
		return
	end
	local profile = PlayerData.get(player)
	if profile then
		PlayerData.pushProfile(player)
		Net.event("Coins"):FireClient(player, profile.coins)
	end
	local session = sessions[player]
	if session then
		sendUpdate(player, session, nil, nil)
	end
end

---------------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------------
function Runs.isActive(player: Player): boolean
	return sessions[player] ~= nil
end

-- QA only (Cheats): jump the current run to a material.
function Runs.debugSetMaterial(player: Player, materialIndex: number)
	local session = sessions[player]
	if not session then
		return
	end
	local state = session.state
	state.materialIndex = math.max(1, math.floor(materialIndex))
	state.depth = 0
	state.bend = 0
	state.milestonesHit = 0
	state.comboTime = Workspace:GetServerTimeNow() + 1
	Run.retimeSway(state, state.comboTime, 0)
	Stations.applyRun(player, state, nil)
	sendUpdate(player, session, nil, nil)
end

function Runs.init()
	Net.event("StartRun").OnServerEvent:Connect(onStartRun)
	Net.event("Strike").OnServerEvent:Connect(onStrike)
	Net.event("EndRun").OnServerEvent:Connect(onEndRun)
	Net.event("PauseRun").OnServerEvent:Connect(onPauseRun)
	Net.event("RequestSync").OnServerEvent:Connect(onRequestSync)
	Players.PlayerRemoving:Connect(function(player)
		sessions[player] = nil
	end)
end

return Runs
