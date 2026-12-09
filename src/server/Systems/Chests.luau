--!strict
-- Granting and opening chests and hammers. Shared by the chest menu
-- (Inventory) and the end of a run (Runs opens every chest the run found).
-- Rolls happen here on the server; nothing about a result comes from the
-- client. None of these push the profile: the caller does, once.
--
-- With auto-sell on, a plain copy of a kind the player already owns is sold
-- as its chest opens (see Logic/Selling): it never joins the rack, the coins
-- are paid here, and the reveal says what it sold for.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Loot = require(Shared.Logic.Loot)
local Hammers = require(Shared.Logic.Hammers)
local Selling = require(Shared.Logic.Selling)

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

-- The id a sold reveal's hammer carries. Real ids are h<number>, so it
-- never matches a hammer in the profile.
local SOLD_ID = "sold"

-- Adds a hammer to the rack (never sold, whatever auto-sell says) and marks
-- its kind found. Returns nil if the rack is full or the template doesn't
-- exist.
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
	profile.found[templateId] = true
	return hammer
end

function Chests.grant(player: Player, chestId: string, count: number)
	local profile = PlayerData.get(player)
	if not profile or not Config.CHEST_BY_ID[chestId] or count <= 0 then
		return
	end
	profile.chests[chestId] = (profile.chests[chestId] or 0) + count
end

-- Opens one of the player's chests into a random hammer: onto the rack, or
-- sold on the spot if it's a duplicate auto-sell takes. A full rack opens
-- nothing, even a chest whose hammer would have been sold.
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
	local templateId, mutations = Loot.rollChest(chestId, nextNumber)
	if not templateId or not Config.HAMMER_BY_ID[templateId] then
		return nil, "roll"
	end

	local reveal: ChestReveal
	if Selling.isAutoSold(profile, templateId, mutations) then
		local hammer: HammerData = { id = SOLD_ID, template = templateId, mutations = mutations }
		local value = Hammers.scrapValue(hammer)
		profile.found[templateId] = true
		PlayerData.addCoins(player, value)
		reveal = { chest = chestId, hammer = hammer, sold = value }
	else
		local hammer = Chests.grantHammer(player, templateId, mutations)
		if not hammer then
			return nil, "roll"
		end
		reveal = { chest = chestId, hammer = hammer }
	end
	profile.chests[chestId] = if owned > 1 then owned - 1 else nil
	return reveal, nil
end

return Chests
