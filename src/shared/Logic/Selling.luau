--!strict
-- Selling hammers for coins, as pure decisions both sides share: which newly
-- rolled hammers are sold on sight as duplicates, what selling a whole rarity
-- takes, and the kinds a player has found (selling a hammer never takes its
-- kind out of the collection). The server acts on these; the Hammers tab
-- previews with the same functions. Prices are Hammers.scrapValue.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Hammers = require(script.Parent.Hammers)

type Profile = Types.Profile
type HammerData = Types.HammerData

-- What a sale takes: the hammers' ids, and the coins they bring.
export type SalePlan = { ids: { string }, total: number }

local Selling = {}

-- Whether a hammer just rolled from a chest is sold on sight instead of
-- going on the rack: auto-sell is on, it has no mutations, and the player
-- already owns one of its kind (mutated or not). Mutated hammers are kept.
function Selling.isAutoSold(profile: Profile, templateId: string, mutations: { string }): boolean
	if not profile.autoSell or #mutations > 0 then
		return false
	end
	for _, hammer in profile.hammers do
		if hammer.template == templateId then
			return true
		end
	end
	return false
end

-- Every hammer of `rarityId` that selling the rarity would take, and what
-- they bring. Never the equipped hammer, and never a mutated one (those are
-- sold one at a time). An unknown rarity sells nothing.
function Selling.planRarity(profile: Profile, rarityId: string): SalePlan
	local plan: SalePlan = { ids = {}, total = 0 }
	if not Config.RARITY_BY_ID[rarityId] or #profile.hammers == 0 then
		return plan
	end
	local equipped = Hammers.equipped(profile).id
	for _, hammer in profile.hammers do
		if
			hammer.id ~= equipped
			and #hammer.mutations == 0
			and Hammers.template(hammer).rarity == rarityId
		then
			table.insert(plan.ids, hammer.id)
			plan.total += Hammers.scrapValue(hammer)
		end
	end
	return plan
end

-- Takes the hammers with these ids off the rack, keeping the rest in order.
-- Returns how many went.
function Selling.removeHammers(profile: Profile, ids: { string }): number
	local selling: { [string]: boolean } = {}
	for _, id in ids do
		selling[id] = true
	end
	local hammers = profile.hammers
	local count = #hammers
	local kept = 0
	for i = 1, count do
		local hammer = hammers[i]
		if not selling[hammer.id] then
			kept += 1
			hammers[kept] = hammer
		end
	end
	for i = count, kept + 1, -1 do
		hammers[i] = nil
	end
	return count - kept
end

-- The kinds a profile has found, rebuilt from stored data of any shape:
-- known template ids only, plus the kind of every hammer on the rack.
function Selling.cleanFound(raw: unknown, hammers: { HammerData }): { [string]: boolean }
	local found: { [string]: boolean } = {}
	if type(raw) == "table" then
		for id, value in raw :: any do
			if type(id) == "string" and value == true and Config.HAMMER_BY_ID[id] then
				found[id] = true
			end
		end
	end
	for _, hammer in hammers do
		if Config.HAMMER_BY_ID[hammer.template] then
			found[hammer.template] = true
		end
	end
	return found
end

return Selling
