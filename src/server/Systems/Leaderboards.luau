--!strict
-- The Stats page's leaderboards (Logic/Leaderboard): Slabs Broken, Best
-- Material and Best Hammer, across every server. Each board is an
-- OrderedDataStore keyed by user id, holding the player's score (one whole
-- number, Leaderboard.score). Scores only grow, so a write keeps the
-- higher of the stored score and the new one (UpdateAsync).
--   Writing: a player's changed scores at most every WRITE_EVERY seconds,
--   and once more when they leave or the server closes. Studio never
--   writes (*call*), so test profiles and cheats stay off the real boards.
--   Reading: every READ_EVERY seconds, each board's top Leaderboard.SIZE.
--   The names are looked up once per server and kept.
--   Sending: every board's rows, with the live scores of the players in
--   this server merged in (Leaderboard.merge), to everyone after each
--   read and to a player once their profile loads.
-- Without DataStore access (Studio without API access, or the service
-- failing) the boards hold this server's players only. Every DataStore
-- call is pcall'd and skipped when its request budget is spent.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local Leaderboard = require(Shared.Logic.Leaderboard)

local PlayerData = require(script.Parent.PlayerData)

type Profile = Types.Profile
type Row = Leaderboard.Row

local Leaderboards = {}

local STORE_PREFIX = "NailBoard_v1_" -- the boards' stores: NailBoard_v1_slabs, ...
local WRITE_EVERY = 120 -- seconds between a player's writes
local READ_EVERY = 60 -- seconds between reads of the boards
local TICK = 5 -- seconds between looks at the players' scores

type Tracked = {
	userId: number,
	name: string,
	scores: { [string]: number }, -- board -> the live score
	written: { [string]: number }, -- board -> the score last written
	nextWrite: number, -- os.clock() of the next write
}

local stores: { [string]: OrderedDataStore } = {}
local stored: { [string]: { Row } } = {} -- board -> the rows last read
local names: { [number]: string } = {}
local tracked: { [Player]: Tracked } = {}
local writing = not RunService:IsStudio()

local function hasBudget(kind: Enum.DataStoreRequestType): boolean
	local ok, left = pcall(function()
		return DataStoreService:GetRequestBudgetForRequestType(kind)
	end)
	return ok and left > 0
end

-- The player's scores now, from their profile.
local function scoresOf(profile: Profile): { [string]: number }
	Leaderboard.note(profile)
	local scores = {}
	for _, board in Leaderboard.BOARDS do
		scores[board.id] = Leaderboard.score(profile, board.id)
	end
	return scores
end

-- Writes `value` as the player's score on `board` unless the stored one is
-- as high. True once stored.
local function write(userId: number, board: string, value: number): boolean
	local store = stores[board]
	if not writing or not store or value <= 0 then
		return false
	end
	if not hasBudget(Enum.DataStoreRequestType.SetIncrementSortedAsync) then
		return false
	end
	local ok, err = pcall(function()
		store:UpdateAsync(tostring(userId), function(old: any): any
			if type(old) == "number" and old >= value then
				return nil
			end
			return value
		end)
	end)
	if not ok then
		warn(`[Leaderboards] writing {board} failed: {err}`)
	end
	return ok
end

-- Writes every score of the player's that changed since its last write.
local function flush(entry: Tracked)
	for board, value in entry.scores do
		if value > (entry.written[board] or 0) and write(entry.userId, board, value) then
			entry.written[board] = value
		end
	end
end

local function nameOf(userId: number): string
	local known = names[userId]
	if known then
		return known
	end
	local player = Players:GetPlayerByUserId(userId)
	if player then
		names[userId] = player.Name
		return player.Name
	end
	local ok, name = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	if ok and type(name) == "string" then
		names[userId] = name
		return name
	end
	return ""
end

-- A board's top rows from its store, or nil when it can't be read.
local function read(board: string): { Row }?
	local store = stores[board]
	if not store or not hasBudget(Enum.DataStoreRequestType.GetSortedAsync) then
		return nil
	end
	local ok, result = pcall(function()
		return store:GetSortedAsync(false, Leaderboard.SIZE):GetCurrentPage()
	end)
	if not ok then
		warn(`[Leaderboards] reading {board} failed: {result}`)
		return nil
	end
	local rows: { Row } = {}
	for _, item in result :: { any } do
		local userId = tonumber(item.key)
		local value = item.value
		if userId and type(value) == "number" and value > 0 then
			table.insert(rows, { userId = userId, name = nameOf(userId), value = value })
		end
	end
	return rows
end

-- Every board: the stored rows with this server's live scores in.
local function current(): Leaderboard.Boards
	local boards: Leaderboard.Boards = {}
	for _, board in Leaderboard.BOARDS do
		local live: { Row } = {}
		for _, entry in tracked do
			table.insert(live, {
				userId = entry.userId,
				name = entry.name,
				value = entry.scores[board.id] or 0,
			})
		end
		boards[board.id] = Leaderboard.merge(stored[board.id] or {}, live)
	end
	return boards
end

local function track(player: Player, profile: Profile)
	local scores = scoresOf(profile)
	tracked[player] = {
		userId = player.UserId,
		name = player.Name,
		scores = scores,
		-- a session's first write comes after its first WRITE_EVERY
		written = {},
		nextWrite = os.clock() + WRITE_EVERY * (0.5 + 0.5 * (player.UserId % 61) / 61),
	}
	names[player.UserId] = player.Name
	Net.event("Leaderboards"):FireClient(player, current())
end

-- Every TICK: each player's scores from their profile, and the writes due.
local function tick()
	local now = os.clock()
	for player, entry in tracked do
		local profile = PlayerData.get(player)
		if profile then
			entry.scores = scoresOf(profile)
		end
		if now >= entry.nextWrite then
			entry.nextWrite = now + WRITE_EVERY
			task.spawn(flush, entry)
		end
	end
end

local function refresh()
	for _, board in Leaderboard.BOARDS do
		local rows = read(board.id)
		if rows then
			stored[board.id] = rows
		end
	end
	Net.event("Leaderboards"):FireAllClients(current())
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
function Leaderboards.init()
	for _, board in Leaderboard.BOARDS do
		local ok, result = pcall(function()
			return DataStoreService:GetOrderedDataStore(STORE_PREFIX .. board.id)
		end)
		if ok then
			stores[board.id] = result
		else
			warn(`[Leaderboards] no store for {board.id}: {result}`)
		end
	end

	PlayerData.Loaded:Connect(track)
	Players.PlayerRemoving:Connect(function(player: Player)
		local entry = tracked[player]
		tracked[player] = nil
		if entry then
			local profile = PlayerData.get(player)
			if profile then
				entry.scores = scoresOf(profile)
			end
			task.spawn(flush, entry)
		end
	end)
	game:BindToClose(function()
		local left = 0
		for _, entry in tracked do
			left += 1
			task.spawn(function()
				flush(entry)
				left -= 1
			end)
		end
		local deadline = os.clock() + (if RunService:IsStudio() then 2 else 20)
		while left > 0 and os.clock() < deadline do
			task.wait(0.1)
		end
	end)
end

function Leaderboards.start()
	-- players who loaded before init ran
	for _, player in Players:GetPlayers() do
		local profile = PlayerData.get(player)
		if profile and not tracked[player] then
			track(player, profile)
		end
	end
	task.spawn(function()
		while true do
			refresh()
			task.wait(READ_EVERY)
		end
	end)
	while true do
		task.wait(TICK)
		tick()
	end
end

return Leaderboards
