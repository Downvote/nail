--!strict
-- Granting and opening chests and hammers. Shared by the chest menu
-- (Inventory) and the end of a run (Runs opens every chest the run found).
-- Rolls happen here on the server; nothing about a result comes from the
-- client. None of these push the profile: the caller does, once.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Loot = require(Shared.Logic.Loot)
local Upgrades = require(Shared.Logic.Upgrades)

local PlayerData = require(script.Parent.PlayerData)

type HammerData = Types.HammerData
type ChestReveal = Types.ChestReveal

-- Why a chest didn't open: "none" (not owned), "full" (the hammer rack is
-- full), "roll" (the roll failed; the chest is kept).
export type OpenFailure = "none" | "full" | "roll"

local Chests = {}

local rng = Random.new()
local function nextNumber(): number
	return rng:NextNumber()
end

-- Adds a hammer to the rack. Returns nil if the rack is full or the template
-- doesn't exist.
function Chests.grantHammer(player: Player, templateId: string, mutations: { string }): HammerData?
	local profile = PlayerData.get(player)
	if not profile or #profile.hammers >= Config.MAX_HAMMERS then
		return nil
	end
	if not Config.HAMMER_BY_ID[templateId] then
		return nil
	end
	local hammer: HammerData = {
		id = `h{profile.nextHammerId}`,
		template = templateId,
		mutations = mutations,
	}
	profile.nextHammerId += 1
	table.insert(profile.hammers, hammer)
	return hammer
end

function Chests.grant(player: Player, chestId: string, count: number)
	local profile = PlayerData.get(player)
	if not profile or not Config.CHEST_BY_ID[chestId] or count <= 0 then
		return
	end
	profile.chests[chestId] = (profile.chests[chestId] or 0) + count
end

-- Opens one of the player's chests into a random hammer.
function Chests.open(player: Player, chestId: string): (ChestReveal?, OpenFailure?)
	local profile = PlayerData.get(player)
	if not profile or not Config.CHEST_BY_ID[chestId] then
		return nil, "none"
	end
	local owned = profile.chests[chestId] or 0
	if owned <= 0 then
		return nil, "none"
	end
	if #profile.hammers >= Config.MAX_HAMMERS then
		return nil, "full"
	end
	local templateId, mutations =
		Loot.rollChest(chestId, nextNumber, Upgrades.luck(profile.upgrades))
	if not templateId then
		return nil, "roll"
	end
	local hammer = Chests.grantHammer(player, templateId, mutations)
	if not hammer then
		return nil, "roll"
	end
	profile.chests[chestId] = if owned > 1 then owned - 1 else nil
	return { chest = chestId, hammer = hammer }, nil
end

return Chests
