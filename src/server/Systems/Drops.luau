--!strict
-- What breaking a material gives: the material itself, into the stash
-- (Profile.materials), to craft hammers from (Logic/Crafting); and a count
-- in the collection. Hammers never drop: `grant` puts one on the rack for
-- crafting and QA.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Crafting = require(Shared.Logic.Crafting)

local PlayerData = require(script.Parent.PlayerData)

type HammerData = Types.HammerData

local Drops = {}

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

-- A material was broken: count it and put it in the stash. False for an
-- unknown material or a player without a profile.
function Drops.fromMaterial(player: Player, materialId: string): boolean
	local profile = PlayerData.get(player)
	local material = Config.MATERIAL_BY_ID[materialId]
	if not profile or not material then
		return false
	end
	profile.broken[materialId] = (profile.broken[materialId] or 0) + 1
	profile.rarest = math.max(profile.rarest, material.chance)
	Crafting.gather(profile, materialId)
	return true
end

return Drops
