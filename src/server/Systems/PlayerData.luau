--!strict
-- Player profiles: session-locked DataStore persistence.
--
-- Gameplay code never touches DataStores. It reads and mutates the in-memory
-- profile from PlayerData.get(), then calls pushProfile/addCoins so the client
-- sees the change. This module owns loading, autosaving, releasing and the
-- session lock that stops two servers from writing one player's data.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Signal = require(Shared.Signal)
local Types = require(Shared.Types)
local Selling = require(Shared.Logic.Selling)
local Levels = require(Shared.Logic.Levels)
local Crafting = require(Shared.Logic.Crafting)

type Profile = Types.Profile
type HammerData = Types.HammerData

local STORE_NAME = "NailProfiles_v1"
-- A live session refreshes its lock on every autosave. A lock older than this
-- belongs to a server that died without releasing it.
local LOCK_STALE_SECONDS = Config.AUTOSAVE_INTERVAL + 30
local LOAD_ATTEMPTS = 8 -- about 40 s of backoff while another server releases

type Session = {
	profile: Profile,
	lockId: string,
	persistent: boolean, -- false without DataStore access (Studio) or after losing the lock
	saving: boolean,
	releasing: boolean, -- set when the final save starts; no more changes accepted
	releaseDone: boolean,
	nextAutosave: number,
	coinsValue: IntValue,
	bestValue: IntValue,
}

local PlayerData = {}

-- Fires once a player's profile is ready: (player, profile)
PlayerData.Loaded = Signal.new() :: Signal.Signal<Player, Profile>

local sessions: { [Player]: Session } = {}
local loading: { [Player]: boolean } = {}
local store: DataStore? = nil
local closing = false

---------------------------------------------------------------------------
-- Profile shape
---------------------------------------------------------------------------
local function defaultProfile(): Profile
	return {
		version = Config.PROFILE_VERSION,
		coins = 0,
		hammers = { { id = "h1", template = Config.STARTER_HAMMER, level = 1, exp = 0 } },
		equipped = "h1",
		favorites = {},
		nextHammerId = 2,
		bestDepth = 0,
		bestLevel = 1,
		rarest = 0,
		totalNails = 0,
		runs = 0,
		found = { [Config.STARTER_HAMMER] = true },
		broken = {},
		materials = {},
		history = {},
	}
end
PlayerData.defaultProfile = defaultProfile

-- version N -> N + 1. Add a step whenever the saved shape changes.
local MIGRATIONS: { [number]: (any) -> any } = {
	-- v2: workshop upgrades, and a chosen material to start runs on (no
	-- longer read: runs always start on the first material, and sanitize
	-- drops the field)
	[1] = function(raw)
		raw.upgrades = {}
		raw.startMaterial = 1
		return raw
	end,
	-- v3: workshop upgrades are gone (training replaced them). Refund every
	-- coin spent on them, at the prices they had, and start trained power at 0.
	[2] = function(raw)
		local prices: { [string]: { number } } = {
			precision = { 150, 1.5 },
			strength = { 100, 1.5 },
			technique = { 100, 1.5 },
			fortune = { 75, 1.55 },
			efficiency = { 75, 1.5 },
		}
		local refund = 0
		if type(raw.upgrades) == "table" then
			for id, price in prices do
				local level = raw.upgrades[id]
				if type(level) == "number" and level == level then
					for bought = 0, math.clamp(math.floor(level), 0, 15) - 1 do
						refund += math.floor(price[1] * price[2] ^ bought + 0.5)
					end
				end
			end
		end
		raw.upgrades = nil
		if type(raw.coins) == "number" and raw.coins == raw.coins then
			raw.coins += refund
		end
		raw.power = 0
		return raw
	end,
	-- v4: duplicates sell as chests open (on to start with), and the
	-- collection remembers every kind found, starting with the kinds owned.
	[3] = function(raw)
		raw.autoSell = true
		local found: { [string]: boolean } = {}
		if type(raw.hammers) == "table" then
			for _, h in raw.hammers do
				if type(h) == "table" and type(h.template) == "string" then
					found[h.template] = true
				end
			end
		end
		raw.found = found
		return raw
	end,
	-- v5: every material is rolled by luck and gives its own hammer; chests
	-- and mutations are gone. The old hammers no longer exist, so each one
	-- (but a starter) is sold at what it fetched then, unopened chests are
	-- refunded at their price, and the player starts over with the starter.
	-- The furthest material reached becomes the furthest level.
	[4] = function(raw)
		local scrap: { [string]: number } = {
			claw = 10,
			mallet = 30,
			peen = 30,
			sledge = 100,
			framer = 100,
			thunder = 350,
			feather = 350,
			titan = 1200,
			clockwork = 1200,
			starforged = 5000,
			void = 5000,
		}
		local chestPrice: { [string]: number } = {
			Wooden = 200,
			Iron = 900,
			Gold = 4000,
			Diamond = 16000,
			Cosmic = 60000,
		}
		local refund = 0
		if type(raw.hammers) == "table" then
			for _, h in raw.hammers do
				if type(h) == "table" and type(h.template) == "string" then
					local mutations = if type(h.mutations) == "table"
						then math.min(#h.mutations, 10)
						else 0
					refund += math.floor((scrap[h.template] or 0) * (1 + 0.5 * mutations))
				end
			end
		end
		if type(raw.chests) == "table" then
			for id, count in raw.chests do
				if type(id) == "string" and type(count) == "number" and count == count then
					refund += (chestPrice[id] or 0) * math.clamp(math.floor(count), 0, 10000)
				end
			end
		end
		if type(raw.coins) == "number" and raw.coins == raw.coins then
			raw.coins += refund
		else
			raw.coins = refund
		end
		raw.hammers = nil
		raw.equipped = nil
		raw.chests = nil
		raw.found = nil
		raw.bestLevel = raw.bestMaterial
		raw.bestMaterial = nil
		return raw
	end,
	-- v6: training levels hammers instead of the player. Every hammer
	-- starts at level 1, and the power trained so far becomes EXP (one for
	-- each point) on the equipped hammer, which is the one that earned it.
	[5] = function(raw)
		if type(raw.hammers) ~= "table" then
			raw.power = nil
			return raw
		end
		local equipped = nil
		for _, h in raw.hammers do
			if type(h) == "table" then
				h.level = 1
				h.exp = 0
				if equipped == nil or h.id == raw.equipped then
					equipped = h
				end
			end
		end
		local power = raw.power
		if equipped and type(power) == "number" and power == power and power > 0 then
			local exp = math.min(power, Levels.total(Config.LEVEL_MAX))
			equipped.level, equipped.exp = Levels.add(1, 0, exp)
		end
		raw.power = nil
		return raw
	end,
}

local function migrate(raw: any): any
	if type(raw) ~= "table" then
		return raw
	end
	local version = if type(raw.version) == "number" then raw.version else 1
	while version < Config.PROFILE_VERSION do
		local step = MIGRATIONS[version]
		if not step then
			error(`missing profile migration from v{version}`)
		end
		raw = step(raw)
		version += 1
		raw.version = version
	end
	return raw
end

local function nonNegative(value: any, fallback: number): number
	if type(value) == "number" and value == value and value >= 0 and value < math.huge then
		return value
	end
	return fallback
end

-- Rebuild a profile from stored data, keeping only well-formed fields.
local function sanitize(raw: any): Profile
	local profile = defaultProfile()
	if type(raw) ~= "table" then
		return profile
	end

	profile.coins = math.floor(nonNegative(raw.coins, 0))
	profile.bestDepth = nonNegative(raw.bestDepth, 0)
	profile.bestLevel = math.max(1, math.floor(nonNegative(raw.bestLevel, 1)))
	profile.rarest = nonNegative(raw.rarest, 0)
	profile.totalNails = math.floor(nonNegative(raw.totalNails, 0))
	profile.runs = math.floor(nonNegative(raw.runs, 0))

	if type(raw.hammers) == "table" then
		local hammers: { HammerData } = {}
		local seen: { [string]: boolean } = {}
		for _, h in raw.hammers do
			if
				type(h) == "table"
				and type(h.id) == "string"
				and type(h.template) == "string"
				and Config.HAMMER_BY_ID[h.template]
				and not seen[h.id]
			then
				seen[h.id] = true
				local level = Levels.clean(h.level)
				table.insert(hammers, {
					id = h.id,
					template = h.template,
					level = level,
					exp = Levels.cleanExp(level, h.exp),
				})
			end
		end
		if #hammers > 0 then
			profile.hammers = hammers
		end
	end

	-- Hammer ids must stay unique: never hand out an id that's already used.
	local nextId = math.floor(nonNegative(raw.nextHammerId, 2))
	for _, h in profile.hammers do
		local n = tonumber(h.id:match("^h(%d+)$"))
		if n and n >= nextId then
			nextId = n + 1
		end
	end
	profile.nextHammerId = nextId

	profile.equipped = profile.hammers[1].id
	if type(raw.equipped) == "string" then
		for _, h in profile.hammers do
			if h.id == raw.equipped then
				profile.equipped = h.id
			end
		end
	end

	-- known kinds only, plus every kind on the rack
	profile.found = Selling.cleanFound(raw.found, profile.hammers)

	-- stars only on hammers that are still on the rack
	if type(raw.favorites) == "table" then
		for _, h in profile.hammers do
			if raw.favorites[h.id] == true then
				profile.favorites[h.id] = true
			end
		end
	end

	if type(raw.broken) == "table" then
		for id, count in raw.broken do
			if type(id) == "string" and Config.MATERIAL_BY_ID[id] then
				local n = math.floor(nonNegative(count, 0))
				if n > 0 then
					profile.broken[id] = n
				end
			end
		end
	end

	-- the stash: known materials only, whole positive counts
	if type(raw.materials) == "table" then
		for id, count in raw.materials do
			if type(id) == "string" and Config.MATERIAL_BY_ID[id] then
				local n = math.floor(nonNegative(count, 0))
				if n > 0 then
					profile.materials[id] = n
				end
			end
		end
	end

	-- the boosted recipe: a hammer that has one
	if type(raw.boost) == "string" and Config.HAMMER_BY_ID[raw.boost] then
		if Crafting.recipe(raw.boost) then
			profile.boost = raw.boost
		end
	end

	if type(raw.history) == "table" then
		for _, r in raw.history do
			if type(r) == "table" and #profile.history < Config.HISTORY_LENGTH then
				local rarest = if type(r.rarest) == "string"
						and Config.MATERIAL_BY_ID[r.rarest]
					then r.rarest
					else nil
				table.insert(profile.history, {
					level = math.max(1, math.floor(nonNegative(r.level, 1))),
					depth = nonNegative(r.depth, 0),
					nails = math.floor(nonNegative(r.nails, 0)),
					coins = math.floor(nonNegative(r.coins, 0)),
					rarest = rarest,
					time = math.floor(nonNegative(r.time, 0)),
				})
			end
		end
	end

	return profile
end

---------------------------------------------------------------------------
-- DataStore access
---------------------------------------------------------------------------
-- Stored value: { data = Profile, lock = { id, time, studio }? }
-- Every session gets its own lock id, so even a quick rejoin on the same
-- server can't be confused with the session that is still releasing.

local function keyFor(userId: number): string
	return `u_{userId}`
end

local function lockBlocksClaim(lock: any, lockId: string): boolean
	if type(lock) ~= "table" or lock.id == lockId then
		return false
	end
	if RunService:IsStudio() and lock.studio == true then
		return false -- a stopped playtest never released; take it over
	end
	return type(lock.time) == "number" and os.time() - lock.time < LOCK_STALE_SECONDS
end

local function newLock(lockId: string)
	return { id = lockId, time = os.time(), studio = RunService:IsStudio() }
end

type ClaimStatus = "ok" | "locked" | "error" | "left" | "nostore"

-- Load the profile and take the session lock in one atomic UpdateAsync.
local function claim(player: Player, lockId: string): (ClaimStatus, Profile?)
	local dataStore = store
	if not dataStore then
		return "nostore", nil
	end

	local key = keyFor(player.UserId)
	local delaySeconds = 1
	local status: ClaimStatus = "error"
	for attempt = 1, LOAD_ATTEMPTS do
		local lockedElsewhere = false
		local claimed: Profile? = nil
		local ok, err = pcall(function()
			dataStore:UpdateAsync(key, function(old: any)
				-- may run more than once; never yield in here
				lockedElsewhere = false
				claimed = nil
				local stored = if type(old) == "table" then old else nil
				if stored and lockBlocksClaim(stored.lock, lockId) then
					lockedElsewhere = true
					return nil -- abort: another session still owns this profile
				end
				local profile = sanitize(migrate(stored and stored.data))
				claimed = profile
				return { data = profile, lock = newLock(lockId) }
			end)
		end)

		if ok and claimed then
			return "ok", claimed
		end
		if ok and lockedElsewhere then
			status = "locked"
		else
			status = "error"
			warn(
				`[PlayerData] load attempt {attempt}/{LOAD_ATTEMPTS} for {player.UserId} failed: {err}`
			)
			if RunService:IsStudio() then
				return "error", nil -- usually "API services disabled"; don't stall playtests
			end
		end

		if player.Parent == nil then
			return "left", nil
		end
		if attempt < LOAD_ATTEMPTS then
			task.wait(delaySeconds)
			delaySeconds = math.min(delaySeconds * 2, 8)
		end
	end
	return status, nil
end

-- "lost": the stored lock isn't ours any more, so nothing was written.
type WriteResult = "ok" | "lost" | "failed"

local function write(
	userId: number,
	profile: Profile,
	lockId: string,
	release: boolean
): WriteResult
	local dataStore = store
	if not dataStore then
		return "failed"
	end
	local key = keyFor(userId)
	local delaySeconds = 1
	for attempt = 1, 4 do
		local lost = false
		local ok, err = pcall(function()
			dataStore:UpdateAsync(key, function(old: any)
				lost = false
				local stored = if type(old) == "table" then old else nil
				local lock = stored and stored.lock
				if type(lock) ~= "table" or lock.id ~= lockId then
					-- Another session took this profile over. Never overwrite it.
					lost = true
					return nil
				end
				return { data = profile, lock = if release then nil else newLock(lockId) }
			end)
		end)
		if ok then
			return if lost then "lost" else "ok"
		end
		warn(`[PlayerData] save attempt {attempt} for {userId} failed: {err}`)
		if attempt < 4 then
			task.wait(delaySeconds)
			delaySeconds *= 2
		end
	end
	return "failed"
end

-- Saves are serialized per session. A release save is final: the session
-- accepts no more changes once it starts, and any later release request
-- waits for that first one to finish.
local function saveSession(player: Player, session: Session, release: boolean)
	if session.releasing then
		if release then
			while not session.releaseDone do
				task.wait(0.1)
			end
		end
		return
	end
	if release then
		session.releasing = true
	end
	while session.saving do
		task.wait(0.1)
	end
	if session.persistent then
		session.saving = true
		local result = write(player.UserId, session.profile, session.lockId, release)
		session.saving = false
		if result == "lost" then
			warn(`[PlayerData] {player.UserId}: session lock lost; this session stops saving`)
			session.persistent = false
			if not release and player.Parent then
				player:Kick("Your data was opened on another server. Please rejoin.")
			end
		end
	end
	if release then
		session.releaseDone = true
	end
end

---------------------------------------------------------------------------
-- Sessions
---------------------------------------------------------------------------
local function makeLeaderstats(player: Player): (IntValue, IntValue)
	local folder = Instance.new("Folder")
	folder.Name = "leaderstats"
	local coins = Instance.new("IntValue")
	coins.Name = "Coins"
	coins.Parent = folder
	local best = Instance.new("IntValue")
	best.Name = "Best mm"
	best.Parent = folder
	folder.Parent = player
	return coins, best
end

local function startSession(player: Player, profile: Profile, lockId: string, persistent: boolean)
	local coinsValue, bestValue = makeLeaderstats(player)
	coinsValue.Value = profile.coins
	bestValue.Value = math.floor(profile.bestDepth)
	local session: Session = {
		profile = profile,
		lockId = lockId,
		persistent = persistent,
		saving = false,
		releasing = false,
		releaseDone = false,
		-- first autosave lands somewhere in the first interval, spreading players out
		nextAutosave = os.clock()
			+ Config.AUTOSAVE_INTERVAL * (0.3 + 0.7 * (player.UserId % 97) / 97),
		coinsValue = coinsValue,
		bestValue = bestValue,
	}
	sessions[player] = session
	Net.event("Profile"):FireClient(player, profile)
	PlayerData.Loaded:Fire(player, profile)
end

local function loadPlayer(player: Player)
	local lockId = HttpService:GenerateGUID(false)
	local status, profile = claim(player, lockId)

	if status == "ok" and profile then
		if player.Parent == nil or closing then
			write(player.UserId, profile, lockId, true) -- left while loading: release
			return
		end
		startSession(player, profile, lockId, true)
	elseif status == "left" then
		return
	elseif RunService:IsStudio() then
		warn(
			"[PlayerData] DataStores unavailable in Studio; progress won't save this session."
				.. " Enable 'Studio Access to API Services' to test saving."
		)
		startSession(player, defaultProfile(), lockId, false)
	elseif status == "locked" then
		player:Kick("Your data is still saving from another server. Please rejoin in a moment.")
	else
		player:Kick("Couldn't load your data. Please rejoin.")
	end
end

local function onPlayerAdded(player: Player)
	if loading[player] or sessions[player] then
		return
	end
	loading[player] = true
	local ok, err = pcall(loadPlayer, player)
	loading[player] = nil
	if not ok then
		warn(`[PlayerData] load error for {player.UserId}: {err}`)
		if player.Parent and not sessions[player] then
			player:Kick("Couldn't load your data. Please rejoin.")
		end
	end
end

local function onPlayerRemoving(player: Player)
	local session = sessions[player]
	if session then
		saveSession(player, session, true)
		sessions[player] = nil
	end
end

---------------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------------

-- The live profile, or nil if not loaded (or already being released).
function PlayerData.get(player: Player): Profile?
	local session = sessions[player]
	if not session or session.releasing then
		return nil
	end
	return session.profile
end

function PlayerData.pushProfile(player: Player)
	local session = sessions[player]
	if session and not session.releasing then
		session.bestValue.Value = math.floor(session.profile.bestDepth)
		Net.event("Profile"):FireClient(player, session.profile)
	end
end

function PlayerData.addCoins(player: Player, amount: number)
	local session = sessions[player]
	if not session or session.releasing then
		return
	end
	local profile = session.profile
	profile.coins = math.max(0, math.floor(profile.coins + amount))
	session.coinsValue.Value = profile.coins
	Net.event("Coins"):FireClient(player, profile.coins)
end

function PlayerData.refreshLeaderstats(player: Player)
	local session = sessions[player]
	if session then
		session.coinsValue.Value = session.profile.coins
		session.bestValue.Value = math.floor(session.profile.bestDepth)
	end
end

-- QA only (Cheats): wipe to a fresh profile, keeping the session.
function PlayerData.reset(player: Player)
	local session = sessions[player]
	if session and not session.releasing then
		session.profile = defaultProfile()
		PlayerData.refreshLeaderstats(player)
		Net.event("Profile"):FireClient(player, session.profile)
		Net.event("Coins"):FireClient(player, session.profile.coins)
	end
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
function PlayerData.init()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	else
		warn(`[PlayerData] DataStore unavailable: {result}`)
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)

	game:BindToClose(function()
		closing = true
		local deadline = os.clock() + (if RunService:IsStudio() then 5 else 25)
		local started: { [Session]: boolean } = {}
		-- Keep sweeping: a player still loading gets a session (or releases) later.
		while os.clock() < deadline do
			local allDone = next(loading) == nil
			for player, session in sessions do
				if not started[session] then
					started[session] = true
					task.spawn(saveSession, player, session, true)
				end
				if not session.releaseDone then
					allDone = false
				end
			end
			if allDone then
				break
			end
			task.wait(0.1)
		end
	end)
end

function PlayerData.start()
	-- Players who joined before init ran (Play Solo can do this)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	-- Staggered autosave
	while true do
		task.wait(1)
		local now = os.clock()
		for player, session in sessions do
			if not session.releasing and not session.saving and now >= session.nextAutosave then
				session.nextAutosave = now + Config.AUTOSAVE_INTERVAL
				task.spawn(saveSession, player, session, false)
			end
		end
	end
end

return PlayerData
