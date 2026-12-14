--!strict
-- What breaking a material gives: the material itself, into the stash
-- (Profile.materials), to put in the hammer (Logic/Build), sometimes with
-- a mutation (Logic/Parts, Config.MUTATIONS); and a count in the
-- collection. A Gilded hammer sometimes gives a break's material twice
-- (`doubles`, `again`). Hammers never drop: `grant` sets the hammer's parts
-- for QA.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Build = require(Shared.Logic.Build)
local Parts = require(Shared.Logic.Parts)

local PlayerData = require(script.Parent.PlayerData)

type BuildParts = Types.BuildParts
type MutationDef = Types.MutationDef

local Drops = {}

-- Mutations are drawn here, not from the bench's seed: nothing on the
-- client predicts them.
local mutationDraws = Random.new()
-- Gilded's draws, likewise
local doubleDraws = Random.new()

-- A mutation draw, `mutagen` times as likely to come up (Mutagen potions).
local function roll(mutagen: number?): MutationDef?
	return Parts.rollMutation(mutationDraws:NextNumber() / math.max(1, mutagen or 1))
end

-- QA: the hammer gets these parts outright (nothing spent; the parts it had
-- are not returned). False for unknown parts or a player without a profile.
function Drops.grant(player: Player, parts: BuildParts): boolean
	local profile = PlayerData.get(player)
	if not profile or not Build.valid(parts) then
		return false
	end
	profile.hammer = { head = parts.head, handle = parts.handle, socket = parts.socket }
	profile.found = Build.cleanFound(profile.found, profile.hammer)
	return true
end

-- A material was broken: count it and put it in the stash, mutated if the
-- draw says so (`mutagen` times as often with a Mutagen potion). Returns the stash key it went in as and its mutation (nil,
-- nil for an unknown material or a player without a profile).
function Drops.fromMaterial(
	player: Player,
	materialId: string,
	mutagen: number?
): (string?, MutationDef?)
	local profile = PlayerData.get(player)
	local material = Config.MATERIAL_BY_ID[materialId]
	if not profile or not material then
		return nil, nil
	end
	profile.broken[materialId] = (profile.broken[materialId] or 0) + 1
	profile.rarest = math.max(profile.rarest, material.chance)
	local mutation = roll(mutagen)
	local key = Parts.key(material.id, if mutation then mutation.id else nil)
	Build.gather(profile, key)
	return key, mutation
end

-- Whether Gilded gives this break's material twice (`chance` 0..1).
function Drops.doubles(chance: number): boolean
	return chance > 0 and doubleDraws:NextNumber() < chance
end

-- Gilded's second one: into the stash, with its own mutation draw, but not
-- counted as another break.
function Drops.again(player: Player, materialId: string, mutagen: number?): (string?, MutationDef?)
	local profile = PlayerData.get(player)
	local material = Config.MATERIAL_BY_ID[materialId]
	if not profile or not material then
		return nil, nil
	end
	local mutation = roll(mutagen)
	local key = Parts.key(material.id, if mutation then mutation.id else nil)
	Build.gather(profile, key)
	return key, mutation
end

return Drops
