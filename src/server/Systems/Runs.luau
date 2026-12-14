--!strict
-- Authoritative benches. There are no runs: each player's bench starts when
-- their profile loads and is always there to strike. The client sends only
-- "I struck at server time t" (and whether AUTO struck); the server bounds t
-- by the player's latency, recomputes everything with the shared Run logic,
-- puts each broken material in the player's stash (hammers are built from
-- it, Logic/Build), twice when Gilded comes up. Every random draw at the bench
-- comes from its seed (see Logic/Rng), which only the server picks; a
-- material's mutation is drawn apart from it (Drops).
--
-- A bench is held (Run.pause: the hammer and a boss stand still) while its
-- player is out in the plaza, and carries on when they're back.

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
local Parts = require(Shared.Logic.Parts)
local Stats = require(Shared.Logic.Stats)
local Potions = require(Shared.Logic.Potions)
local Market = require(Shared.Logic.Market)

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
type Profile = Types.Profile

type Session = {
	state: RunState,
	hammer: HammerData,
	stats: RunStats,
	-- the last nail lost, while it can still be retried (Runs.retry)
	-- the nail lost last (`heldAt`: while a Robux prompt for its retry is open)
	lost: { material: string, at: number, heldAt: number? }?,
	-- Fortune nails owed by an earlier session that couldn't start yet (a
	-- boss on the bench): they start once it's gone
	owedFortune: { luck: number, nails: number, drawn: { string }? }?,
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
	-- the Fortune nails still owed go in the profile, with what those already
	-- rolled came out as, so a session that ends before them hands them on
	-- to the next as they are (leaving can't roll them again)
	local profile = PlayerData.get(player)
	if profile then
		local owed = session.owedFortune
		if
			owed
			and Run.fortune(
				session.state,
				session.stats,
				Workspace:GetServerTimeNow(),
				owed.luck,
				owed.nails,
				owed.drawn
			)
		then
			session.owedFortune = nil
			owed = nil
		end
		local left = Run.fortuneLeft(session.state)
		profile.fortune = if owed
			then owed
			elseif left > 0 then {
				luck = session.state.fortuneLuck or 0,
				nails = left,
				drawn = Run.fortuneDrawn(session.state),
			}
			else nil
	end
	Net.event("RunUpdate"):FireClient(player, {
		state = session.state,
		outcome = outcome,
		clientSeq = clientSeq,
	})
end

-- The equipped hammer and the stats the bench plays it with, potions and
-- passes included.
local function equippedStats(profile: Profile): (HammerData, RunStats)
	return Hammers.equipped(profile), Stats.forProfile(profile, Workspace:GetServerTimeNow())
end

-- Materials and totals for what a strike (or a boss's pull) did.
local function reward(player: Player, session: Session, outcome: StrikeOutcome)
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	local boosts = Potions.boosts(profile.active, Workspace:GetServerTimeNow(), profile.passes)
	local paid = false
	for _, materialId in outcome.found do
		local material = Config.MATERIAL_BY_ID[materialId]
		local key, mutation = Drops.fromMaterial(player, materialId, boosts.mutagen)
		if key and material then
			profile.coins += Market.pay(material.chance, boosts.coins)
			paid = true
		end
		if key and mutation then
			Net.event("Notice")
				:FireClient(player, `{Parts.name(key)}! A mutated material, in your stash`)
			PlayerData.pushProfile(player)
		end
		-- Gilded: sometimes the material comes twice
		if key and Drops.doubles(session.stats.doubleFind) then
			local again, mutated = Drops.again(player, materialId, boosts.mutagen)
			if again and material then
				profile.coins += Market.pay(material.chance, boosts.coins)
			end
			if again and mutated then
				Net.event("Notice")
					:FireClient(player, `{Parts.name(again)}! A mutated material, in your stash`)
			end
			PlayerData.pushProfile(player)
		end
	end
	profile.totalDepth += outcome.depthGained * Config.NAIL_LENGTH_MM
	if outcome.nailsDriven > 0 then
		profile.totalNails += outcome.nailsDriven
		PlayerData.refreshLeaderstats(player)
		PlayerData.pushProfile(player)
	elseif paid then
		PlayerData.pushProfile(player)
	end
	-- A nail lost: it can be retried for a while (Systems/Store)
	local lostId = session.state.lostMaterial
	if outcome.snapped and lostId then
		local lost = Config.MATERIAL_BY_ID[lostId]
		if lost and not lost.boss and lost.chance >= Config.RETRY_MIN_CHANCE then
			local now = Workspace:GetServerTimeNow()
			session.lost = { material = lostId, at = now }
			Net.event("RetryOffer"):FireClient(player, lostId, now + Config.RETRY_WINDOW)
		end
	end
end

-- The player's bench, made the first time it's needed. Nil without a profile.
local function ensure(player: Player): Session?
	local existing = sessions[player]
	if existing then
		return existing
	end
	local profile = PlayerData.get(player)
	if not profile then
		return nil
	end
	local hammer, stats = equippedStats(profile)
	local seed = Rng.newSeed(function()
		return seeds:NextNumber()
	end)
	local now = Workspace:GetServerTimeNow()
	local session: Session = {
		state = Run.new(now, stats, seed),
		hammer = hammer,
		stats = stats,
	}
	sessions[player] = session
	-- Fortune nails a past session didn't get to come next (sendUpdate
	-- starts them, now or once a boss on the bench is gone)
	session.owedFortune = profile.fortune
	if player:GetAttribute("Where") == "plaza" then
		Run.pause(session.state, now)
	end
	Stations.setHammer(player, hammer)
	Stations.applyRun(player, session.state, nil)
	sendUpdate(player, session, nil, nil)
	return session
end

-- Out in the plaza holds the bench; back on the bench step lets it go.
local function setHeld(player: Player, held: boolean)
	local session = sessions[player]
	if not session then
		return
	end
	local now = Workspace:GetServerTimeNow()
	local changed = if held then Run.pause(session.state, now) else Run.resume(session.state, now)
	if changed then
		Stations.applyRun(player, session.state, nil)
		sendUpdate(player, session, nil, nil)
	end
end

---------------------------------------------------------------------------
-- Remote handlers
---------------------------------------------------------------------------
local function onStrike(player: Player, rawTime: unknown, rawSeq: unknown, rawAuto: unknown)
	-- No cooldown, so allow fast clicking (Run.canStrike still needs a tiny gap)
	if not RateLimit.allow(player, "Strike", 20, 10) then
		return
	end
	local clientTime = Guard.finiteNumber(rawTime)
	if clientTime == nil then
		return
	end
	local clientSeq = Guard.integer(rawSeq, 2 ^ 31)
	local auto = rawAuto == true

	local session = ensure(player)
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

	-- AUTO only hammers nails up to the hammer's cap (Run.canAuto), and
	-- only for members of the group once there is one (Systems/Shop).
	local autoBlocked = auto
		and (
			not Run.canAuto(state, session.stats)
			or (Config.GROUP_ID ~= 0 and player:GetAttribute("InGroup") ~= true)
		)
	if not Run.canStrike(state, t) or autoBlocked then
		sendUpdate(player, session, nil, clientSeq) -- roll back the client's prediction
		return
	end

	local outcome = Run.strike(state, t, session.stats, auto)
	reward(player, session, outcome)
	Stations.applyRun(player, state, outcome)
	sendUpdate(player, session, outcome, clientSeq)
end

local function onRequestSync(player: Player)
	if not RateLimit.allow(player, "RequestSync", 0.5, 3) then
		return
	end
	local profile = PlayerData.get(player)
	if profile then
		PlayerData.pushProfile(player)
	end
	local existing = sessions[player]
	if existing then
		sendUpdate(player, existing, nil, nil)
	else
		ensure(player) -- sends its first state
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
				reward(player, session, outcome)
				Stations.applyRun(player, state, outcome)
				sendUpdate(player, session, outcome, nil)
			end
		end
	end
end

---------------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------------

-- The equipped hammer changed: the bench swings it from now on (Run.equip).
function Runs.refresh(player: Player)
	local profile = PlayerData.get(player)
	local session = sessions[player]
	if not profile or not session then
		return
	end
	session.hammer, session.stats = equippedStats(profile)
	Run.equip(session.state, session.stats, Workspace:GetServerTimeNow())
	Stations.setHammer(player, session.hammer)
	sendUpdate(player, session, nil, nil)
end

-- Fortune (Logic/Potions): the next `count` nails rolled with luck enough
-- to come out rarer than the hammer's socket nearly always. False, and
-- why, when it can't start now.
function Runs.fortune(player: Player, share: number, count: number): (boolean, string?)
	local profile = PlayerData.get(player)
	local session = ensure(player)
	if not profile or not session then
		return false, "bench"
	end
	if session.owedFortune then
		return false, "pending"
	end
	local socket = Parts.parse(Hammers.equipped(profile).socket)
	local luck = Potions.fortuneLuck(if socket then socket.chance else 1, share)
	if not Run.fortune(session.state, session.stats, Workspace:GetServerTimeNow(), luck, count) then
		return false, if session.state.boss then "boss" else "pending"
	end
	Stations.applyRun(player, session.state, nil)
	sendUpdate(player, session, nil, nil)
	return true, nil
end

-- Instant Drive: the nail on the bench, and the next ones up to `count`,
-- driven home now with what they'd give. The nails driven (0 in a boss
-- fight or while held).
function Runs.driveNow(player: Player, count: number): number
	local session = ensure(player)
	if not session then
		return 0
	end
	local driven = 0
	for _ = 1, count do
		local t = Workspace:GetServerTimeNow()
		local outcome = Run.driveNow(session.state, t, session.stats)
		if not outcome then
			break
		end
		driven += 1
		reward(player, session, outcome)
		Stations.applyRun(player, session.state, outcome)
		sendUpdate(player, session, outcome, nil)
	end
	return driven
end

-- A retry's Robux prompt holds its nail this long at most (it is normally
-- let go as soon as the prompt closes).
local PROMPT_HOLD = 120

-- The nail lost last, if it can still be retried (Config.RETRY_WINDOW, or
-- while a prompt to buy its retry is open).
function Runs.lastLost(player: Player): string?
	local session = sessions[player]
	local lost = session and session.lost
	if not lost then
		return nil
	end
	local now = Workspace:GetServerTimeNow()
	if lost.heldAt and now - lost.heldAt <= PROMPT_HOLD then
		return lost.material
	end
	if now - lost.at <= Config.RETRY_WINDOW then
		return lost.material
	end
	return nil
end

-- Holds the lost `materialId` while a prompt to buy its retry is open, or
-- lets it go again with a fresh window (and card) when the prompt closes
-- without the retry.
function Runs.holdLost(player: Player, materialId: string, hold: boolean)
	local session = sessions[player]
	local lost = session and session.lost
	if not lost or lost.material ~= materialId then
		return
	end
	local now = Workspace:GetServerTimeNow()
	if hold then
		lost.heldAt = now
	elseif lost.heldAt then
		lost.heldAt = nil
		lost.at = now
		Net.event("RetryOffer"):FireClient(player, materialId, now + Config.RETRY_WINDOW)
	end
end

-- A retry spent: the nail lost last goes on the bench again. False when
-- there's none to retry (Runs.lastLost) or it can't come back now.
function Runs.retry(player: Player): boolean
	local session = sessions[player]
	local materialId = Runs.lastLost(player)
	if not session or not materialId then
		return false
	end
	if not Run.retry(session.state, Workspace:GetServerTimeNow(), materialId) then
		return false
	end
	session.lost = nil
	Stations.applyRun(player, session.state, nil)
	sendUpdate(player, session, nil, nil)
	return true
end

-- QA only (Cheats): make the current nail one of `materialId`. A boss's
-- material brings its fight.
function Runs.debugForceMaterial(player: Player, materialId: string): boolean
	local material = Config.MATERIAL_BY_ID[materialId]
	if not material or not Materials.inPlay(material) then
		return false -- not a material, or a boss's while bosses are off
	end
	local session = ensure(player)
	if not session then
		return false
	end
	local state = session.state
	Run.forceMaterial(state, Workspace:GetServerTimeNow(), materialId)
	Stations.applyRun(player, state, nil)
	sendUpdate(player, session, nil, nil)
	return true
end

-- QA only (Cheats): a fresh bench, as if the player had just joined.
function Runs.debugReset(player: Player)
	sessions[player] = nil
	ensure(player)
end

function Runs.init()
	Net.event("Strike").OnServerEvent:Connect(onStrike)
	Net.event("RequestSync").OnServerEvent:Connect(onRequestSync)
	PlayerData.Loaded:Connect(function(player: Player, _profile: Profile)
		ensure(player)
	end)
	-- Plaza and Stations set "Where" as the player goes out and comes back.
	local function watch(player: Player)
		player:GetAttributeChangedSignal("Where"):Connect(function()
			setHeld(player, player:GetAttribute("Where") == "plaza")
		end)
	end
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerAdded:Connect(watch)
	Players.PlayerRemoving:Connect(function(player)
		sessions[player] = nil
	end)
end

function Runs.start()
	RunService.Heartbeat:Connect(onHeartbeat)
end

return Runs
