--!strict
-- Chest rolls. Randomness is injected (`rng` returns [0, 1)) so tests can use
-- a seeded generator; the server passes a Random object's NextNumber.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)

type ChestDef = Types.ChestDef
type MutationDef = Types.MutationDef

export type Rng = () -> number

local Loot = {}

-- Picks one entry by weight. Entries with weight <= 0 are never picked.
function Loot.pickWeighted<T>(entries: { T }, weightOf: (T) -> number, rng: Rng): T?
	local total = 0
	for _, entry in entries do
		total += math.max(0, weightOf(entry))
	end
	if total <= 0 then
		return nil
	end
	local roll = rng() * total
	local last: T? = nil
	for _, entry in entries do
		local w = math.max(0, weightOf(entry))
		if w > 0 then
			last = entry
			if roll < w then
				return entry
			end
			roll -= w
		end
	end
	return last -- float edge case: roll landed exactly on total
end

-- `luck` (from the Fortune upgrade) makes rarer drops weigh more: by
-- nothing for the commonest rarity, up to (1 + luck) for the rarest.
function Loot.rollRarity(chest: ChestDef, rng: Rng, luck: number?): string
	local boost = luck or 0
	local top = #Config.RARITIES - 1
	-- Iterate the ordered rarity list (not the weight map) for determinism.
	local picked = Loot.pickWeighted(Config.RARITIES, function(rarity)
		local weight = chest.rarityWeights[rarity.id] or 0
		return weight * (1 + boost * (rarity.order - 1) / math.max(top, 1))
	end, rng)
	return if picked then picked.id else Config.RARITIES[1].id
end

function Loot.rollTemplate(rarityId: string, rng: Rng): string
	local pool = {}
	for _, template in Config.HAMMERS do
		if template.rarity == rarityId then
			table.insert(pool, template)
		end
	end
	local picked = Loot.pickWeighted(pool, function()
		return 1
	end, rng)
	return if picked then picked.id else Config.STARTER_HAMMER
end

function Loot.rollMutations(chest: ChestDef, rng: Rng): { string }
	local result: { string } = {}
	for _, chance in chest.mutationChances do
		if rng() >= chance then
			break
		end
		local pool: { MutationDef } = {}
		for _, mutation in Config.MUTATIONS do
			if not table.find(result, mutation.id) then
				table.insert(pool, mutation)
			end
		end
		local picked = Loot.pickWeighted(pool, function(mutation)
			return mutation.weight
		end, rng)
		if not picked then
			break
		end
		table.insert(result, picked.id)
	end
	return result
end

-- Returns (templateId, mutationIds) for one chest, or nil for an unknown chest.
function Loot.rollChest(chestId: string, rng: Rng, luck: number?): (string?, { string })
	local chest = Config.CHEST_BY_ID[chestId]
	if not chest then
		return nil, {}
	end
	local rarity = Loot.rollRarity(chest, rng, luck)
	local template = Loot.rollTemplate(rarity, rng)
	local mutations = Loot.rollMutations(chest, rng)
	return template, mutations
end

return Loot
