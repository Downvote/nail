--!strict
-- Crafting hammers from the stash, as pure decisions both sides share.
-- Breaking a material puts it in the stash (Profile.materials); a hammer is
-- crafted from its recipe, never dropped. A recipe comes from the catalogue
-- alone (Config.CRAFT_*), so it is the same on every server and client:
--
--   * copies of the hammer's own material,
--   * copies of one commoner partner material of its family,
--   * materials of any kind from the rarity below it,
--   * lower hammers, used up (Rare and rarer).
--
-- Commons take only their own material; each rarity up takes more, and the
-- hammers it is made from have recipes of their own. The equipped hammer is
-- never used up; of the rest, plain ones go before starred ones.
--
-- The crafting window lists the recipes you hold the most of first
-- (Crafting.progress, Crafting.ordered), and the ones you hold nothing of
-- apart, greyed out.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Hammers = require(script.Parent.Hammers)

type Profile = Types.Profile
type HammerData = Types.HammerData
type HammerTemplate = Types.HammerTemplate
type MaterialDef = Types.MaterialDef
type CraftNeed = Types.CraftNeed
type Recipe = Types.Recipe

-- Why a hammer can't be crafted: no recipe (the starter, an unknown id),
-- no room on the rack, or something missing.
export type Blocker = "none" | "full" | "short"

local Crafting = {}

local recipes: { [string]: Recipe | false } = {}

local function order(rarityId: string): number
	local rarity = Config.RARITY_BY_ID[rarityId]
	return if rarity then rarity.order else 1
end

-- How far apart two chances are, in decades, with a penalty for a
-- different family (so a recipe keeps to its own family where it can).
local function distance(chance: number, want: number, sameFamily: boolean): number
	return math.abs(math.log10(chance) - math.log10(want)) + (if sameFamily then 0 else 0.6)
end

-- The commoner material nearest `want` (by chance), preferring `family`,
-- and never a boss's (it may never come up).
local function nearestMaterial(
	below: number,
	want: number,
	family: string,
	skip: { [string]: boolean }
): MaterialDef?
	local best: MaterialDef? = nil
	local bestScore = math.huge
	for _, material in Config.MATERIALS do
		if material.chance < below and not material.boss and not skip[material.id] then
			local score = distance(material.chance, want, material.family == family)
			if score < bestScore then
				best, bestScore = material, score
			end
		end
	end
	return best
end

-- The commoner hammer nearest `want`, preferring `family`; never the
-- starter or one whose material is a boss's (it could never be crafted).
local function nearestHammer(
	below: number,
	want: number,
	family: string,
	skip: { [string]: boolean }
): HammerTemplate?
	local best: HammerTemplate? = nil
	local bestScore = math.huge
	for _, template in Config.HAMMERS do
		local material = template.material and Config.MATERIAL_BY_ID[template.material]
		if material and not material.boss and template.chance < below and not skip[template.id] then
			local score = distance(template.chance, want, material.family == family)
			if score < bestScore then
				best, bestScore = template, score
			end
		end
	end
	return best
end

local function build(template: HammerTemplate): Recipe?
	local material = template.material and Config.MATERIAL_BY_ID[template.material]
	if not material then
		return nil
	end
	local o = order(template.rarity)
	local x = material.chance
	local needs: { CraftNeed } = {}
	table.insert(needs, { kind = "material", id = material.id, count = Config.CRAFT_OWN[o] or 1 })

	local partnerCount = Config.CRAFT_PARTNER[o] or 0
	if partnerCount > 0 then
		local partner = nearestMaterial(
			x / 2.5,
			x / Config.CRAFT_PARTNER_RATIO,
			material.family,
			{ [material.id] = true }
		)
		if partner then
			table.insert(needs, { kind = "material", id = partner.id, count = partnerCount })
		end
	end

	local tierCount = Config.CRAFT_TIER[o] or 0
	local below = Config.RARITIES[o - 1]
	if tierCount > 0 and below then
		table.insert(needs, { kind = "tier", id = below.id, count = tierCount })
	end

	local chosen: { [string]: boolean } = { [template.id] = true }
	for j = 1, Config.CRAFT_HAMMERS[o] or 0 do
		local ratio = Config.CRAFT_HAMMER_RATIOS[j]
			or Config.CRAFT_HAMMER_RATIOS[#Config.CRAFT_HAMMER_RATIOS]
		local lower = nearestHammer(x / 2.5, x / ratio, material.family, chosen)
		if lower then
			chosen[lower.id] = true
			table.insert(needs, { kind = "hammer", id = lower.id, count = 1 })
		end
	end
	return { hammer = template.id, needs = needs }
end

-- The recipe for a hammer template, or nil (the starter, an unknown id).
function Crafting.recipe(templateId: string): Recipe?
	local known = recipes[templateId]
	if known == nil then
		local template = Config.HAMMER_BY_ID[templateId]
		known = if template then build(template) or false else false
		recipes[templateId] = known
	end
	return known or nil
end

-- The materials a recipe names one by one (a "tier" need takes others).
local function named(recipe: Recipe): { [string]: boolean }
	local out: { [string]: boolean } = {}
	for _, need in recipe.needs do
		if need.kind == "material" then
			out[need.id] = true
		end
	end
	return out
end

-- The materials of a rarity that a "tier" need can take, commonest first.
local function tierMaterials(rarityId: string, skip: { [string]: boolean }): { MaterialDef }
	local out: { MaterialDef } = {}
	for _, material in Config.MATERIALS do
		local rarity = Config.RARITY_BY_ID[rarityId]
		if rarity and not skip[material.id] then
			local lowest = if rarity.order > 1 then Config.RARITIES[rarity.order - 1].below else 0
			if material.chance >= lowest and material.chance < rarity.below then
				table.insert(out, material)
			end
		end
	end
	return out
end

-- The hammers a "hammer" need can use up, plain ones first: never the
-- equipped one; starred and trained ones last.
local function spareHammers(profile: Profile, templateId: string): { HammerData }
	local equipped = if #profile.hammers > 0 then Hammers.equipped(profile).id else ""
	local out: { HammerData } = {}
	for _, hammer in profile.hammers do
		if hammer.template == templateId and hammer.id ~= equipped then
			table.insert(out, hammer)
		end
	end
	local function cost(h: HammerData): number
		local starred = profile.favorites and profile.favorites[h.id]
		return if starred then 1 else 0
	end
	table.sort(out, function(a, b)
		local ca, cb = cost(a), cost(b)
		if ca ~= cb then
			return ca < cb
		end
		return a.id < b.id
	end)
	return out
end

-- How many of a need the profile has (towards `recipe`).
function Crafting.have(profile: Profile, recipe: Recipe, need: CraftNeed): number
	if need.kind == "material" then
		return (profile.materials or {})[need.id] or 0
	elseif need.kind == "tier" then
		local total = 0
		local stash = profile.materials or {}
		for _, material in tierMaterials(need.id, named(recipe)) do
			total += stash[material.id] or 0
		end
		return total
	end
	return #spareHammers(profile, need.id)
end

-- Whether the profile can craft this hammer now, and if not, why.
function Crafting.check(profile: Profile, templateId: string): (boolean, Blocker)
	local recipe = Crafting.recipe(templateId)
	if not recipe then
		return false, "none"
	end
	for _, need in recipe.needs do
		if Crafting.have(profile, recipe, need) < need.count then
			return false, "short"
		end
	end
	-- the hammers it uses up make room for the one it makes
	local used = 0
	for _, need in recipe.needs do
		if need.kind == "hammer" then
			used += need.count
		end
	end
	if #profile.hammers - used >= Config.MAX_HAMMERS then
		return false, "full"
	end
	return true, "none"
end

-- Every hammer the profile could craft now, as a set of template ids.
function Crafting.craftable(profile: Profile): { [string]: boolean }
	local out: { [string]: boolean } = {}
	for _, template in Config.HAMMERS do
		if Crafting.check(profile, template.id) then
			out[template.id] = true
		end
	end
	return out
end

-- How much of a hammer's recipe the profile holds, from 0 (none of it) to
-- 1 (all of it): every need counts up to what it takes, by the copy, so a
-- recipe of 2 Pine and 10 Oak half held is 6 of 12. Nil for a hammer with
-- no recipe (the starter).
function Crafting.progress(profile: Profile, templateId: string): number?
	local recipe = Crafting.recipe(templateId)
	if not recipe or #recipe.needs == 0 then
		return nil
	end
	local held, total = 0, 0
	for _, need in recipe.needs do
		held += math.min(Crafting.have(profile, recipe, need), need.count)
		total += need.count
	end
	return if total > 0 then held / total else nil
end

-- The crafting window's two lists from `templates`: the hammers you hold
-- some of the recipe for (most held first, the commonest first among
-- equals; the starter, which has no recipe, last), and the ones you hold
-- none of (commonest first).
function Crafting.ordered(
	profile: Profile,
	templates: { HammerTemplate }
): ({ HammerTemplate }, { HammerTemplate })
	local some: { HammerTemplate } = {}
	local none: { HammerTemplate } = {}
	local held: { [string]: number } = {}
	for _, template in templates do
		local progress = Crafting.progress(profile, template.id)
		if progress == 0 then
			table.insert(none, template)
		else
			held[template.id] = progress or -1
			table.insert(some, template)
		end
	end
	local function commoner(a: HammerTemplate, b: HammerTemplate): boolean
		if a.chance ~= b.chance then
			return a.chance < b.chance
		end
		return a.id < b.id
	end
	table.sort(some, function(a, b)
		local ha, hb = held[a.id], held[b.id]
		if ha ~= hb then
			return ha > hb
		end
		return commoner(a, b)
	end)
	table.sort(none, commoner)
	return some, none
end

-- Takes what the recipe needs out of the profile (the stash and the rack).
-- Returns false, changing nothing, when it can't be crafted. The caller
-- puts the new hammer on the rack.
function Crafting.spend(profile: Profile, templateId: string): boolean
	local ok = Crafting.check(profile, templateId)
	local recipe = Crafting.recipe(templateId)
	if not ok or not recipe then
		return false
	end
	local stash = profile.materials
	local function take(id: string, count: number): number
		local has = stash[id] or 0
		local taken = math.min(has, count)
		if has - taken > 0 then
			stash[id] = has - taken
		else
			stash[id] = nil
		end
		return taken
	end
	for _, need in recipe.needs do
		if need.kind == "material" then
			take(need.id, need.count)
		elseif need.kind == "tier" then
			-- the commonest of the rarity go first
			local left = need.count
			for _, material in tierMaterials(need.id, named(recipe)) do
				if left <= 0 then
					break
				end
				left -= take(material.id, left)
			end
		else
			local spare = spareHammers(profile, need.id)
			local ids: { string } = {}
			for i = 1, need.count do
				table.insert(ids, spare[i].id)
				if profile.favorites then
					profile.favorites[spare[i].id] = nil
				end
			end
			local gone: { [string]: boolean } = {}
			for _, id in ids do
				gone[id] = true
			end
			local kept: { HammerData } = {}
			for _, hammer in profile.hammers do
				if not gone[hammer.id] then
					table.insert(kept, hammer)
				end
			end
			table.clear(profile.hammers)
			for _, hammer in kept do
				table.insert(profile.hammers, hammer)
			end
		end
	end
	return true
end

-- Puts a broken material in the stash.
function Crafting.gather(profile: Profile, materialId: string)
	if Config.MATERIAL_BY_ID[materialId] then
		profile.materials[materialId] = (profile.materials[materialId] or 0) + 1
	end
end

-- The materials a boost on this recipe makes twice as likely: the ones it
-- names (its own and its partner; not "any of a rarity", which would be a
-- whole tier). Empty for the starter, which has no recipe.
function Crafting.boostMaterials(templateId: string): { string }
	local recipe = Crafting.recipe(templateId)
	local out: { string } = {}
	if recipe then
		for _, need in recipe.needs do
			if need.kind == "material" then
				table.insert(out, need.id)
			end
		end
	end
	return out
end

-- Every material a "tier" need can take (for the menus), commonest first.
function Crafting.tierMaterials(recipe: Recipe, need: CraftNeed): { MaterialDef }
	return tierMaterials(need.id, named(recipe))
end

return Crafting
