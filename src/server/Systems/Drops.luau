--!strict
-- What breaking a material gives: the material itself, into the stash
-- (Profile.materials), to build hammers from (Logic/Build), sometimes with
-- a mutation (Logic/Parts, Config.MUTATIONS); and a count in the
-- collection. Hammers never drop: `grant` puts a built one on the rack for
-- QA.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Build = require(Shared.Logic.Build)
local Parts = require(Shared.Logic.Parts)
local Selling = require(Shared.Logic.Selling)

local PlayerData = require(script.Parent.PlayerData)

type HammerData = Types.HammerData
type BuildParts = Types.BuildParts
type MutationDef = Types.MutationDef

local Drops = {}

-- Mutations are drawn here, not from the bench's seed: nothing on the
-- client predicts them.
local mutationDraws = Random.new()

-- Puts a hammer of these parts on the rack (no room check, nothing spent).
-- Nil for unknown parts or a player without a profile.
function Drops.grant(player: Player, parts: BuildParts): HammerData?
	local profile = PlayerData.get(player)
	if not profile or not Build.valid(parts) then
		return nil
	end
	local hammer: HammerData = {
		id = `h{profile.nextHammerId}`,
		head = parts.head,
		handle = parts.handle,
		socket = parts.socket,
	}
	profile.nextHammerId += 1
	table.insert(profile.hammers, hammer)
	profile.found = Selling.cleanFound(profile.found, profile.hammers)
	return hammer
end

-- A material was broken: count it and put it in the stash, mutated if the
-- draw says so. Returns the stash key it went in as and its mutation (nil,
-- nil for an unknown material or a player without a profile).
function Drops.fromMaterial(player: Player, materialId: string): (string?, MutationDef?)
	local profile = PlayerData.get(player)
	local material = Config.MATERIAL_BY_ID[materialId]
	if not profile or not material then
		return nil, nil
	end
	profile.broken[materialId] = (profile.broken[materialId] or 0) + 1
	profile.rarest = math.max(profile.rarest, material.chance)
	local mutation = Parts.rollMutation(mutationDraws:NextNumber())
	local key = Parts.key(material.id, if mutation then mutation.id else nil)
	Build.gather(profile, key)
	return key, mutation
end

return Drops
