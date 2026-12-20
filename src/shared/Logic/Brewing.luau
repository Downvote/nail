--!strict
-- The Cauldron (a workshop upgrade): every market potion has a recipe of
-- two materials and some coins, and brews for a while in real time (on
-- while its player is away). Pure: the server brews with these, the client
-- shows the same recipes and timers.
--
-- A recipe's two ingredients come from its kind's families
-- (Config.BREWING.families) at the rarities its tier lists (bands): the
-- commoner one from the commoner half of what is there, the rarer one
-- from the rarer half, picked by the potion's id so every server agrees.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Materials = require(script.Parent.Materials)

type Profile = Types.Profile
type Perks = Types.Perks
type RecipeDef = Types.RecipeDef
type MaterialDef = Types.MaterialDef

local Brewing = {}

-- A small stable string hash (the same everywhere).
local function hash(text: string): number
	local h = 5381
	for i = 1, #text do
		h = (h * 33 + string.byte(text, i)) % 2147483647
	end
	return h
end

-- The materials in play at these rarities (of `family`, if given),
-- commonest first.
local function inBand(rarities: { string }, family: string?): { MaterialDef }
	local wanted: { [string]: boolean } = {}
	for _, id in rarities do
		wanted[id] = true
	end
	local out = {}
	for _, material in Materials.playable() do
		if
			wanted[Materials.rarity(material).id] and (family == nil or material.family == family)
		then
			table.insert(out, material)
		end
	end
	return out
end

local function pick(
	list: { MaterialDef },
	rarer: boolean,
	salt: string,
	avoid: string?
): MaterialDef?
	local n = #list
	if n == 0 then
		return nil
	end
	local half = math.max(1, math.ceil(n / 2))
	local from = if rarer then n - half + 1 else 1
	local start = hash(salt) % half
	for k = 0, half - 1 do
		local material = list[from + (start + k) % half]
		if material.id ~= avoid then
			return material
		end
	end
	return list[from]
end

local RECIPES: { RecipeDef }? = nil
local BY_ID: { [string]: RecipeDef } = {}

local function build(): { RecipeDef }
	local out: { RecipeDef } = {}
	local spec = Config.BREWING
	for _, potion in Config.POTIONS do
		local kind = Config.POTION_KIND_BY_ID[potion.kind]
		local band = spec.bands[potion.tier]
		if not kind or kind.wheelOnly or not band then
			continue
		end
		local families = (spec.families :: any)[potion.kind] or { "metal", "gem" }
		local commoner = inBand(band, families[1])
		if #commoner == 0 then
			commoner = inBand(band)
		end
		local rarer = inBand(band, families[2])
		if #rarer == 0 then
			rarer = inBand(band)
		end
		local a = pick(commoner, false, potion.id .. ":a")
		local b = pick(rarer, true, potion.id .. ":b", if a then a.id else nil)
		if not a or not b then
			continue
		end
		local recipe: RecipeDef = {
			id = potion.id,
			potion = potion.id,
			ingredients = {
				{ material = a.id, count = spec.counts[1] },
				{ material = b.id, count = spec.counts[2] },
			},
			coins = math.floor(potion.price * spec.fee + 0.5),
			seconds = spec.minutes[potion.tier] * 60,
		}
		table.insert(out, recipe)
		BY_ID[recipe.id] = recipe
	end
	return out
end

-- Every recipe, as the market lists its potions (kind, then tier).
function Brewing.recipes(): { RecipeDef }
	local recipes = RECIPES
	if not recipes then
		recipes = build()
		RECIPES = recipes
	end
	return recipes
end

function Brewing.recipe(id: string): RecipeDef?
	Brewing.recipes()
	return BY_ID[id]
end

-- How long a recipe brews with these perks (the Copper Still halves it).
function Brewing.seconds(recipe: RecipeDef, perks: Perks): number
	return math.max(1, math.floor(recipe.seconds / math.max(1, perks.brewSpeed) + 0.5))
end

-- Copies of each ingredient still missing (all 0: there's enough).
function Brewing.missing(profile: Profile, recipe: RecipeDef): { number }
	local out = {}
	for i, ingredient in recipe.ingredients do
		out[i] = math.max(0, ingredient.count - (profile.materials[ingredient.material] or 0))
	end
	return out
end

-- Why a recipe can't be started now (nil: it can): "locked" (no
-- Cauldron), "slots" (every cauldron busy), "coins" or "materials".
function Brewing.blocker(profile: Profile, recipe: RecipeDef, perks: Perks): string?
	if not perks.brewing then
		return "locked"
	end
	if #profile.brews >= perks.brewSlots then
		return "slots"
	end
	if profile.coins < recipe.coins then
		return "coins"
	end
	for _, n in Brewing.missing(profile, recipe) do
		if n > 0 then
			return "materials"
		end
	end
	return nil
end

-- Starts a brew: takes its coins and materials. Returns whether it began
-- and, if not, why (Brewing.blocker).
function Brewing.start(
	profile: Profile,
	recipeId: string,
	perks: Perks,
	now: number
): (boolean, string?)
	local recipe = Brewing.recipe(recipeId)
	if not recipe then
		return false, "unknown"
	end
	local why = Brewing.blocker(profile, recipe, perks)
	if why then
		return false, why
	end
	profile.coins -= recipe.coins
	for _, ingredient in recipe.ingredients do
		local left = (profile.materials[ingredient.material] or 0) - ingredient.count
		profile.materials[ingredient.material] = if left > 0 then left else nil
	end
	table.insert(profile.brews, { recipe = recipe.id, ends = now + Brewing.seconds(recipe, perks) })
	return true, nil
end

-- How many brews are ready at `now`.
function Brewing.ready(profile: Profile, now: number): number
	local n = 0
	for _, brew in profile.brews do
		if brew.ends <= now then
			n += 1
		end
	end
	return n
end

-- Bottles every ready brew into the potions held. Returns potion id ->
-- how many came out.
function Brewing.collect(profile: Profile, now: number): { [string]: number }
	local out: { [string]: number } = {}
	local still = {}
	for _, brew in profile.brews do
		local recipe = Brewing.recipe(brew.recipe)
		if brew.ends <= now and recipe then
			profile.potions[recipe.potion] = (profile.potions[recipe.potion] or 0) + 1
			out[recipe.potion] = (out[recipe.potion] or 0) + 1
		elseif recipe then
			table.insert(still, brew)
		end
	end
	profile.brews = still
	return out
end

-- The materials the Dowsing Rod makes twice as likely: the chosen
-- recipe's ingredients, if the Rod is owned (nil: none).
function Brewing.boosted(profile: Profile?, perks: Perks): { string }?
	if not profile or not perks.dowsing or not profile.options then
		return nil
	end
	local id = profile.options.dowse
	local recipe = if id then Brewing.recipe(id) else nil
	if not recipe then
		return nil
	end
	local out = {}
	for _, ingredient in recipe.ingredients do
		table.insert(out, ingredient.material)
	end
	return out
end

return Brewing
