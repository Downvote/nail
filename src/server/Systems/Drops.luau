--!strict
-- What breaking a material gives: the material itself, into the stash
-- (Profile.materials), to put in the hammer (Logic/Build); and a count in
-- the collection. A Twin potion sometimes gives a break's material twice
-- (`doubles`, `again`). Hammers never drop: `grant` sets the hammer's parts
-- for QA.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Build = require(Shared.Logic.Build)

local PlayerData = require(script.Parent.PlayerData)

type BuildParts = Types.BuildParts

local Drops = {}

-- Twin's draws are made here, not from the bench's seed: nothing on the
-- client predicts them.
local doubleDraws = Random.new()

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

-- A material was broken: count it and put it in the stash. Returns the
-- stash key it went in as (nil for an unknown material or a player without
-- a profile).
function Drops.fromMaterial(player: Player, materialId: string): string?
	local profile = PlayerData.get(player)
	local material = Config.MATERIAL_BY_ID[materialId]
	if not profile or not material then
		return nil
	end
	profile.broken[materialId] = (profile.broken[materialId] or 0) + 1
	-- kept as a number a save can hold (the loops pass what one does)
	profile.rarest = math.max(profile.rarest, math.min(material.chance, 1e308))
	Build.gather(profile, material.id)
	return material.id
end

-- Whether a Twin potion gives this break's material twice (`chance` 0..1).
function Drops.doubles(chance: number): boolean
	return chance > 0 and doubleDraws:NextNumber() < chance
end

-- Twin's second one: into the stash, but not counted as another break.
function Drops.again(player: Player, materialId: string): string?
	local profile = PlayerData.get(player)
	local material = Config.MATERIAL_BY_ID[materialId]
	if not profile or not material then
		return nil
	end
	Build.gather(profile, material.id)
	return material.id
end

return Drops
