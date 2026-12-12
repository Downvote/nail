--!strict
-- Authoritative nailing runs. The client sends only "I struck at server time
-- t"; the server bounds t by the player's latency, recomputes everything with
-- the shared Run logic, and hands out coins and puts each broken material
-- in the player's stash (hammers are crafted from it, Logic/Crafting). Every random draw comes from the run's seed (see
-- Logic/Rng), which only the server picks.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local Run = require(Shared.Logic.Run)
local Materials = require(Shared.Logic.Materials)
local Rng = require(Shared.Logic.Rng)
local Hammers = require(Shared.Logic.Hammers)
local Training = require(Shared.Logic.Training)
local Crafting = require(Shared.Logic.Crafting)

local ServerUtil = script.Parent.Parent.Util
local Guard = require(ServerUtil.Guard)
local RateLimit = require(ServerUtil.RateLimit)

local PlayerData = require(script.Parent.PlayerData)
local Drops = require(script.Parent.Drops)
local Stations = require(script.Parent.Stations)

type RunState = Types.RunState
type RunStats = Types.RunStats
type HammerData = Types.HammerData
type StrikeOutcome = Types.StrikeOutcome
type RunSummary = Types.RunSummary
type RunRecord = Types.RunRecord

type Session = {
	state: RunState,
	hammer: HammerData,
	stats: RunStats,
	awarded: number, -- whole coins already paid out this run
	previousBest: number,
	gathered: { [string]: number }, -- material id -> copies put in the stash
	craftableBefore: { [string]: boolean }, -- what could be crafted as the run began
}

local Runs = {}

local sessions: { [Player]: Session } = {}
local seeds = Random.new()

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

-- The rarest material in a list of material ids (nil for none).
local function rarestOf(found: { string }): string?
	local best: string? = nil
	local bestChance = 0
	for _, id in found do
		local material = Config.MATERIAL_BY_ID[id]
		if material and material.chance > bestChance then
			best, bestChance = id, material.chance
		end
	end
	return best
end

local function finish(player: Player, session: Session, snapped: boolean, tornOut: boolean)
	if sessions[player] ~= session then
		return
	end
	sessions[player] = nil
	local state = session.state
	state.active = false

	local profile = PlayerData.get(player)
	if profile then
		local record: RunRecord = {
			level = state.level,
			depth = state.totalDepth,
			nails = state.nailsDriven,
			coins = session.awarded,
			rarest = rarestOf(state.found),
			time = os.time(),
		}
		table.insert(profile.history, 1, record)
		while #profile.history > Config.HISTORY_LENGTH do
			table.remove(profile.history)
		end
	end

	-- the hammers this run's materials made craftable, rarest first
	local craftable: { string } = {}
	if profile then
		for id in Crafting.craftable(profile) do
			if not session.craftableBefore[id] then
				table.insert(craftable, id)
			end
		end
		table.sort(craftable, function(a, b)
			return Config.HAMMER_BY_ID[a].chance > Config.HAMMER_BY_ID[b].chance
		end)
	end

	local summary: RunSummary = {
		totalDepth = state.totalDepth,
		nailsDriven = state.nailsDriven,
		level = state.level,
		coinsEarned = session.awarded,
		newBest = state.totalDepth > session.previousBest and state.totalDepth > 0,
		snapped = snapped,
		tornOut = tornOut,
		gathered = session.gathered,
		craftable = craftable,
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

-- Coins, materials and records for what a strike (or a boss's pull) did.
local function reward(player: Player, session: Session, outcome: StrikeOutcome)
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	local state = session.state
	local whole = math.floor(state.coinsEarned)
	if whole > session.awarded then
		PlayerData.addCoins(player, whole - session.awarded)
		session.awarded = whole
	end
	for _, materialId in outcome.found do
		if Drops.fromMaterial(player, materialId) then
			session.gathered[materialId] = (session.gathered[materialId] or 0) + 1
		end
	end
	profile.totalNails += outcome.nailsDriven
	profile.bestLevel = math.max(profile.bestLevel, state.level)
	if state.totalDepth > profile.bestDepth then
		profile.bestDepth = state.totalDepth
		PlayerData.refreshLeaderstats(player)
	end
	if outcome.nailCompleted then
		PlayerData.pushProfile(player)
	end
end

-- Starts a run for a player who has none. Nil without a profile.
local function begin(player: Player): Session?
	local profile = PlayerData.get(player)
	if not profile then
		return nil
	end
	local hammer = Hammers.equipped(profile)
	-- the hammer's level is locked in for the whole run
	local stats = Training.forHammer(hammer)
	local seed = Rng.newSeed(function()
		return seeds:NextNumber()
	end)
	local session: Session = {
		state = Run.new(
			Workspace:GetServerTimeNow(),
			stats,
			seed,
			if profile.boost then Crafting.boostMaterials(profile.boost) else nil
		),
		hammer = hammer,
		stats = stats,
		awarded = 0,
		previousBest = profile.bestDepth,
		gathered = {},
		craftableBefore = Crafting.craftable(profile),
	}
	sessions[player] = session
	profile.runs += 1

	Stations.setHammer(player, hammer)
	Stations.applyRun(player, session.state, nil)
	sendUpdate(player, session, nil, nil)
	return session
end

---------------------------------------------------------------------------
-- Remote handlers
---------------------------------------------------------------------------
local function onStartRun(player: Player)
	if not RateLimit.allow(player, "StartRun", 1, 3) then
		return
	end
	if player:GetAttribute("Where") == "plaza" then
		return -- runs happen at the bench (Server.Systems.Plaza)
	end
	local existing = sessions[player]
	if existing then
		sendUpdate(player, existing, nil, nil) -- already running: resync
		return
	end
	begin(player)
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
	if not session then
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
	reward(player, session, outcome)
	Stations.applyRun(player, state, outcome)
	sendUpdate(player, session, outcome, clientSeq)

	if outcome.snapped then
		finish(player, session, true, false)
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
		finish(player, session, false, false)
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

-- A boss pulling a nail up tears it out if nobody taps in time.
local function onHeartbeat()
	local now = Workspace:GetServerTimeNow()
	for player, session in sessions do
		local state = session.state
		if state.boss and now >= Run.tearOutAt(state) then
			local outcome = Run.expire(state, now, session.stats)
			if outcome then
				Stations.applyRun(player, state, outcome)
				sendUpdate(player, session, outcome, nil)
				if outcome.snapped then
					finish(player, session, true, outcome.tornOut)
				end
			end
		end
	end
end

---------------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------------
function Runs.isActive(player: Player): boolean
	return sessions[player] ~= nil
end

-- QA only (Cheats): make the current nail one of `materialId`, starting a
-- run first if there is none. A boss's material brings its fight.
function Runs.debugForceMaterial(player: Player, materialId: string): boolean
	local material = Config.MATERIAL_BY_ID[materialId]
	if not material or not Materials.inPlay(material) then
		return false -- not a material, or a boss's while bosses are off
	end
	local session = sessions[player] or begin(player)
	if not session then
		return false
	end
	local state = session.state
	local now = Workspace:GetServerTimeNow()
	if state.pausedAt > 0 then
		Run.resume(state, now)
	end
	Run.forceMaterial(state, now, materialId)
	Stations.applyRun(player, state, nil)
	sendUpdate(player, session, nil, nil)
	return true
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

function Runs.start()
	RunService.Heartbeat:Connect(onHeartbeat)
end

return Runs
