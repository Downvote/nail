--!strict
-- The player's one hammer: Combine makes its parts the ones the Hammer
-- page drafted (from the stash and the hammer's own), the old ones going
-- back into the stash. Every handler
-- validates its arguments and checks the server-side profile; what goes in
-- and what comes out is decided by the shared logic (Logic/Build), never
-- by the client. Putting broken materials in the stash lives in Drops,
-- which Runs also uses.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local Build = require(Shared.Logic.Build)
local Leaderboard = require(Shared.Logic.Leaderboard)

local ServerUtil = script.Parent.Parent.Util
local Guard = require(ServerUtil.Guard)
local RateLimit = require(ServerUtil.RateLimit)

local PlayerData = require(script.Parent.PlayerData)
local Drops = require(script.Parent.Drops)
local Stations = require(script.Parent.Stations)
local Runs = require(script.Parent.Runs)

type BuildParts = Types.BuildParts

local Inventory = {}

local function notice(player: Player, message: string)
	Net.event("Notice"):FireClient(player, message)
end

-- The hammer changed: the bench shows it and swings it from the next
-- strike, and the client gets the profile.
local function changed(player: Player)
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	-- the Best Hammer board's: kept if it is the rarest built yet
	Leaderboard.note(profile)
	Stations.setHammer(player, Hammers.equipped(profile))
	Runs.refresh(player)
	PlayerData.pushProfile(player)
end

-- QA: the hammer gets these parts outright.
function Inventory.grantHammer(player: Player, parts: BuildParts): boolean
	local ok = Drops.grant(player, parts)
	if ok then
		changed(player)
	end
	return ok
end

-- A remote's part: "" for an empty slot, else a stash key; nil when it
-- is neither.
local function pick(raw: unknown): (boolean, string?)
	if raw == "" then
		return true, nil
	end
	local key = Guard.id(raw, 64)
	return key ~= nil, key
end

-- Combine (head, handle, socket): the hammer's parts become these, its old
-- parts going back into the stash first.
local function onCombine(player: Player, rawHead: unknown, rawHandle: unknown, rawSocket: unknown)
	if not RateLimit.allow(player, "Combine", 3, 6) then
		return
	end
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	local okHead, head = pick(rawHead)
	local okHandle, handle = pick(rawHandle)
	local okSocket, socket = pick(rawSocket)
	if not (okHead and okHandle and okSocket) then
		return
	end
	local picks: Build.Picks = { head = head, handle = handle, socket = socket }
	local ok, why = Build.canSet(profile, picks)
	if not ok then
		if why == "short" then
			notice(player, "You don't have those materials any more.")
			PlayerData.pushProfile(player)
		end
		return
	end
	Build.set(profile, picks)
	changed(player)
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
function Inventory.init()
	Net.event("Combine").OnServerEvent:Connect(onCombine)

	-- Show each player's hammer on their bench once they load.
	PlayerData.Loaded:Connect(function(player, profile)
		Stations.setHammer(player, Hammers.equipped(profile))
	end)
end

return Inventory
