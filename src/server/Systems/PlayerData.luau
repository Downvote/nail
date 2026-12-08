--!strict
-- Player profiles: session-locked DataStore persistence.
--
-- Gameplay code never touches DataStores. It reads and mutates the in-memory
-- profile from PlayerData.get(), then calls pushProfile/addCoins so the client
-- sees the change. This module owns loading, autosaving, releasing and the
-- session lock that stops two servers from writing one player's data.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Signal = require(Shared.Signal)
local Types = require(Shared.Types)

type Profile = Types.Profile
type HammerData = Types.HammerData

local STORE_NAME = "NailProfiles_v1"
local LOCK_STALE_SECONDS = Config.AUTOSAVE_INTERVAL * 3
local LOAD_ATTEMPTS = 6

type Session = {
	profile: Profile,
	persistent: boolean, -- false when running without DataStore access (Studio)
	saving: boolean,
	released: boolean,
	nextAutosave: number,
	coinsValue: IntValue,
	bestValue: IntValue,
}

local PlayerData = {}

-- Fires once a player's profile is ready: (player, profile)
PlayerData.Loaded = Signal.new() :: Signal.Signal<Player, Profile>

local sessions: { [Player]: Session } = {}
local store: DataStore? = nil

---------------------------------------------------------------------------
-- Profile shape
---------------------------------------------------------------------------
local function defaultProfile(): Profile
	return {
		version = Config.PROFILE_VERSION,
		coins = 0,
		hammers = { { id = "h1", template = Config.STARTER_HAMMER, mutations = {} } },
		equipped = "h1",
		chests = { Wooden = 1 }, -- a first chest to open
		nextHammerId = 2,
		bestDepth = 0,
		bestMaterial = 1,
		totalNails = 0,
		runs = 0,
	}
end
PlayerData.defaultProfile = defaultProfile

-- version N -> N + 1. Add a step whenever the saved shape changes.
local MIGRATIONS: { [number]: (any) -> any } = {}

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
	profile.bestMaterial = math.max(1, math.floor(nonNegative(raw.bestMaterial, 1)))
	profile.totalNails = math.floor(nonNegative(raw.totalNails, 0))
	profile.runs = math.floor(nonNegative(raw.runs, 0))

	if type(raw.hammers) == "table" then
		local hammers: { HammerData } = {}
		local seen: { [string]: boolean } = {}
		for _, h in raw.hammers do
			if type(h) == "table" and type(h.id) == "string" and type(h.template) == "string" and not seen[h.id] then
				local mutations: { string } = {}
				if type(h.mutations) == "table" then
					for _, m in h.mutations do
						if type(m) == "string" then
							table.insert(mutations, m)
						end
					end
				end
				seen[h.id] = true
				table.insert(hammers, { id = h.id, template = h.template, mutations = mutations })
			end
		end
		if #hammers > 0 then
			profile.hammers = hammers
		end
	end

	if type(raw.chests) == "table" then
		local chests: { [string]: number } = {}
		for id, count in raw.chests do
			if type(id) == "string" and Config.CHEST_BY_ID[id] then
				local n = math.floor(nonNegative(count, 0))
				if n > 0 then
					chests[id] = n
				end
			end
		end
		profile.chests = chests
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

	return profile
end

---------------------------------------------------------------------------
-- DataStore access
---------------------------------------------------------------------------
local function keyFor(userId: number): string
	return `u_{userId}`
end

local function lockIsForeignAndFresh(lock: any): boolean
	return type(lock) == "table"
		and lock.jobId ~= game.JobId
		and type(lock.time) == "number"
		and os.time() - lock.time < LOCK_STALE_SECONDS
end

type ClaimStatus = "ok" | "locked" | "error" | "left" | "nostore"

-- Load the profile and take the session lock in one atomic UpdateAsync.
local function claim(player: Player): (ClaimStatus, Profile?)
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
				if stored and lockIsForeignAndFresh(stored.lock) then
					lockedElsewhere = true
					return nil -- abort: another server still owns this profile
				end
				local profile = sanitize(migrate(stored and stored.data))
				claimed = profile
				return { data = profile, lock = { jobId = game.JobId, time = os.time() } }
			end)
		end)

		if ok and claimed then
			return "ok", claimed
		end
		if ok and lockedElsewhere then
			status = "locked"
		else
			status = "error"
			warn(`[PlayerData] load attempt {attempt}/{LOAD_ATTEMPTS} for {player.UserId} failed: {err}`)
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

local function write(userId: number, profile: Profile, release: boolean): boolean
	local dataStore = store
	if not dataStore then
		return false
	end
	local key = keyFor(userId)
	local delaySeconds = 1
	for attempt = 1, 4 do
		local ok, err = pcall(function()
			dataStore:UpdateAsync(key, function(old: any)
				local stored = if type(old) == "table" then old else nil
				if stored and type(stored.lock) == "table" and stored.lock.jobId ~= game.JobId then
					-- Another server owns this profile now. Never overwrite it.
					return nil
				end
				return {
					data = profile,
					lock = if release then nil else { jobId = game.JobId, time = os.time() },
				}
			end)
		end)
		if ok then
			return true
		end
		warn(`[PlayerData] save attempt {attempt} for {userId} failed: {err}`)
		if attempt < 4 then
			task.wait(delaySeconds)
			delaySeconds *= 2
		end
	end
	return false
end

-- Saves are serialized per player. A release save is final: the session
-- accepts no more changes once it starts.
local function saveSession(player: Player, session: Session, release: boolean)
	if session.released then
		return
	end
	if release then
		session.released = true
	end
	while session.saving do
		task.wait(0.1)
	end
	if not session.persistent then
		return
	end
	session.saving = true
	write(player.UserId, session.profile, release)
	session.saving = false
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

local function startSession(player: Player, profile: Profile, persistent: boolean)
	local coinsValue, bestValue = makeLeaderstats(player)
	coinsValue.Value = profile.coins
	bestValue.Value = math.floor(profile.bestDepth)
	local session: Session = {
		profile = profile,
		persistent = persistent,
		saving = false,
		released = false,
		nextAutosave = os.clock() + Config.AUTOSAVE_INTERVAL + player.UserId % 17,
		coinsValue = coinsValue,
		bestValue = bestValue,
	}
	sessions[player] = session
	Net.event("Profile"):FireClient(player, profile)
	PlayerData.Loaded:Fire(player, profile)
end

local loading: { [Player]: boolean } = {}

local function loadPlayer(player: Player)
	local status, profile = claim(player)

	if status == "ok" and profile then
		if player.Parent == nil then
			write(player.UserId, profile, true) -- left while loading: release
			return
		end
		startSession(player, profile, true)
	elseif status == "left" then
		return
	elseif RunService:IsStudio() then
		warn("[PlayerData] DataStores unavailable in Studio; progress won't save this session."
			.. " Enable 'Studio Access to API Services' to test saving.")
		startSession(player, defaultProfile(), false)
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
	if not session or session.released then
		return nil
	end
	return session.profile
end

function PlayerData.pushProfile(player: Player)
	local session = sessions[player]
	if session and not session.released then
		session.bestValue.Value = math.floor(session.profile.bestDepth)
		Net.event("Profile"):FireClient(player, session.profile)
	end
end

function PlayerData.addCoins(player: Player, amount: number)
	local session = sessions[player]
	if not session or session.released then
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
	if session and not session.released then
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
		local pending = 0
		for player, session in sessions do
			pending += 1
			task.spawn(function()
				saveSession(player, session, true)
				pending -= 1
			end)
		end
		local deadline = os.clock() + (if RunService:IsStudio() then 5 else 25)
		while pending > 0 and os.clock() < deadline do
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
			if not session.released and not session.saving and now >= session.nextAutosave then
				session.nextAutosave = now + Config.AUTOSAVE_INTERVAL
				task.spawn(saveSession, player, session, false)
			end
		end
	end
end

return PlayerData
