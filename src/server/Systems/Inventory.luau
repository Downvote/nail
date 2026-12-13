--!strict
-- The player's one hammer: putting parts from the stash into its slots and
-- taking them out again (back into the stash), and Auto Add. Every handler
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
local Parts = require(Shared.Logic.Parts)

local ServerUtil = script.Parent.Parent.Util
local Guard = require(ServerUtil.Guard)
local RateLimit = require(ServerUtil.RateLimit)

local PlayerData = require(script.Parent.PlayerData)
local Drops = require(script.Parent.Drops)
local Stations = require(script.Parent.Stations)
local Runs = require(script.Parent.Runs)

type BuildParts = Types.BuildParts
type Slot = Types.Slot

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

-- (slot, key): key from the stash into the slot, the part that was there
-- back into the stash; (slot, nil or ""): the slot's part back into the
-- stash.
local function onFit(player: Player, rawSlot: unknown, rawKey: unknown)
	if not RateLimit.allow(player, "Fit", 6, 10) then
		return
	end
	local slotName = Guard.id(rawSlot, 16)
	local profile = PlayerData.get(player)
	if not slotName or not profile or not table.find(Parts.SLOTS, slotName :: any) then
		return
	end
	local slot = slotName :: Slot
	local key: string? = nil
	if rawKey ~= nil and rawKey ~= "" then
		key = Guard.id(rawKey, 64)
		if not key then
			return
		end
	end
	local ok, why = Build.canFit(profile, slot, key)
	if not ok then
		if why == "short" then
			notice(player, "You don't have that material any more.")
		end
		return
	end
	Build.fit(profile, slot, key)
	changed(player)
end

-- Auto Add: the best of the stash and the hammer's own parts in each slot.
local function onAutoFit(player: Player)
	if not RateLimit.allow(player, "AutoFit", 2, 4) then
		return
	end
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	if Build.autoFit(profile) then
		changed(player)
	else
		notice(player, "Your hammer already has your best parts.")
	end
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
function Inventory.init()
	Net.event("Fit").OnServerEvent:Connect(onFit)
	Net.event("AutoFit").OnServerEvent:Connect(onAutoFit)

	-- Show each player's hammer on their bench once they load.
	PlayerData.Loaded:Connect(function(player, profile)
		Stations.setHammer(player, Hammers.equipped(profile))
	end)
end

return Inventory
