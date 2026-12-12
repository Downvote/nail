--!strict
-- The hammers materials give. Every material broken gives its own hammer.
-- A kind the player already owns is sold on sight when auto-sell is on, or
-- when the rack is full; a kind they have never owned always joins the rack.
-- Breaking a material also counts it in the collection.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local Selling = require(Shared.Logic.Selling)

local PlayerData = require(script.Parent.PlayerData)

type HammerData = Types.HammerData
type HammerDrop = Types.HammerDrop

local Drops = {}

local SOLD_ID = "sold" -- a sold drop's id matches nothing on the rack

-- Puts a hammer of `templateId` on the rack (no room check). Nil for an
-- unknown kind or a player without a profile.
function Drops.grant(player: Player, templateId: string): HammerData?
	local profile = PlayerData.get(player)
	if not profile or not Config.HAMMER_BY_ID[templateId] then
		return nil
	end
	local hammer: HammerData =
		{ id = `h{profile.nextHammerId}`, template = templateId, level = 1, exp = 0 }
	profile.nextHammerId += 1
	table.insert(profile.hammers, hammer)
	profile.found[templateId] = true
	return hammer
end

local function owns(player: Player, templateId: string): boolean
	local profile = PlayerData.get(player)
	if not profile then
		return false
	end
	for _, hammer in profile.hammers do
		if hammer.template == templateId then
			return true
		end
	end
	return false
end

-- A material was broken: count it and hand out its hammer. The second value
-- is true when the drop was sold only because the rack was full.
function Drops.fromMaterial(player: Player, materialId: string): (HammerDrop?, boolean)
	local profile = PlayerData.get(player)
	local material = Config.MATERIAL_BY_ID[materialId]
	if not profile or not material then
		return nil, false
	end
	profile.broken[materialId] = (profile.broken[materialId] or 0) + 1
	profile.rarest = math.max(profile.rarest, material.chance)

	local templateId = material.hammer
	if not Config.HAMMER_BY_ID[templateId] then
		return nil, false
	end
	local new = not profile.found[templateId]
	local full = #profile.hammers >= Config.MAX_HAMMERS
	local duplicate = owns(player, templateId)
	if duplicate and (Selling.isAutoSold(profile, templateId) or full) then
		local hammer: HammerData = { id = SOLD_ID, template = templateId, level = 1, exp = 0 }
		local value = Hammers.scrapValue(hammer)
		profile.found[templateId] = true
		PlayerData.addCoins(player, value)
		return { material = materialId, hammer = hammer, sold = value, new = new },
			full and not profile.autoSell
	end
	local hammer = Drops.grant(player, templateId)
	if not hammer then
		return nil, false
	end
	return { material = materialId, hammer = hammer, new = new }, false
end

return Drops
