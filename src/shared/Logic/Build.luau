--!strict
-- The player's one hammer, built from three parts (Logic/Parts), one each
-- for the head (power), the handle (control) and the socket (luck).
-- Everything about a hammer comes from its parts: its stats,
-- name, rarity and look (Client.HammerModel draws the head of the head
-- material's hammer, the handle of the handle material's and a socket of
-- the socket material). A part goes into the hammer out of the stash and
-- back into the stash when it comes out; an empty slot works as the
-- starter build's part. The Hammer page drafts a set of parts and
-- Combine makes the hammer those (`set`): its old parts go back into the
-- stash and the new ones come out. Pure: the server sets parts with it,
-- the Hammer page previews with the same functions.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Materials = require(script.Parent.Materials)
local Parts = require(script.Parent.Parts)

type BuildParts = Types.BuildParts
type HammerTemplate = Types.HammerTemplate
type HammerData = Types.HammerData
type Profile = Types.Profile
type Slot = Types.Slot
type Loadout = Types.Loadout

-- Why the hammer can't become a set of picks (Build.canSet).
export type SetBlocker = "invalid" | "short" | "same" | nil

-- A part for each slot (Auto Add's, or the Hammer page's draft); a slot
-- without one is empty.
export type Picks = { head: string?, handle: string?, socket: string? }

local Build = {}

Build.PREFIX = "b:"

-- "head|handle|socket"
function Build.key(parts: BuildParts): string
	return `{parts.head}|{parts.handle}|{parts.socket}`
end

-- A template id names a build ("b:" and its key): its parts, or nil.
function Build.fromId(id: string): BuildParts?
	if string.sub(id, 1, #Build.PREFIX) ~= Build.PREFIX then
		return nil
	end
	local head, handle, socket =
		string.match(string.sub(id, #Build.PREFIX + 1), "^([^|]+)|([^|]+)|([^|]+)$")
	if not head or not handle or not socket then
		return nil
	end
	local parts: BuildParts = { head = head, handle = handle, socket = socket }
	return if Build.valid(parts) then parts else nil
end

function Build.valid(parts: BuildParts): boolean
	return Parts.valid(parts.head) and Parts.valid(parts.handle) and Parts.valid(parts.socket)
end

-- A hammer's parts.
function Build.of(data: HammerData): BuildParts
	return { head = data.head, handle = data.handle, socket = data.socket }
end

-- The parts of a hammer made from one material's own (template) hammer:
-- that material in every slot; the starter build for any other.
function Build.fromTemplate(templateId: string): BuildParts
	local template = Config.HAMMER_BY_ID[templateId]
	local material = template and template.material
	if material and Config.MATERIAL_BY_ID[material] then
		return { head = material, handle = material, socket = material }
	end
	return table.clone(Config.STARTER_BUILD)
end

-- "Ruby Hammer"; a material's own hammer's name when one material fills
-- every slot.
function Build.name(parts: BuildParts): string
	local head = Parts.parse(parts.head)
	if not head then
		return "Hammer"
	end
	if parts.head == parts.handle and parts.head == parts.socket then
		-- a loop material's (Config.LOOP_*) is its base's under the loop's word
		local own = Config.HAMMER_BY_ID[head.hammer]
		if own then
			return if head.loop then `{Config.loopWord(head.loop)} {own.name}` else own.name
		end
	end
	return `{head.name} Hammer`
end

-- "Ruby head, Oak handle, Jade socket."
function Build.describe(parts: BuildParts): string
	return `{Parts.name(parts.head)} head, {Parts.name(parts.handle)} handle, {Parts.name(
		parts.socket
	)} socket.`
end

-- How rare the build is: the parts' rarities, averaged on a log scale
-- (math.huge past what a number holds: Build.decades).
function Build.chance(parts: BuildParts): number
	local decades = math.log10(Parts.chance(parts.head))
		+ math.log10(Parts.chance(parts.handle))
		+ math.log10(Parts.chance(parts.socket))
	-- to 9 significant figures, so three of one material are exactly its chance
	local c = 10 ^ (decades / 3)
	if c == math.huge then
		return math.huge
	end
	local scale = 10 ^ (math.floor(math.log10(c)) - 8)
	return math.max(1, math.floor(c / scale + 0.5) * scale)
end

-- The same as decades (log10 of it), however rare.
function Build.decades(parts: BuildParts): number
	local chance = Build.chance(parts)
	if chance < math.huge then
		return Config.decades(chance)
	end
	return (Parts.decades(parts.head) + Parts.decades(parts.handle) + Parts.decades(parts.socket))
		/ 3
end

local function deepFreeze<T>(t: T): T
	for _, v in t :: any do
		if type(v) == "table" and not table.isfrozen(v) then
			deepFreeze(v)
		end
	end
	if not table.isfrozen(t :: any) then
		table.freeze(t :: any)
	end
	return t
end

local cache: { [string]: HammerTemplate } = {}

-- What a build is, as a template: everything the bench and the menus read.
-- Built once per build and kept (frozen).
function Build.template(parts: BuildParts): HammerTemplate
	if not Build.valid(parts) then
		parts = Config.STARTER_BUILD
	end
	local key = Build.key(parts)
	local cached = cache[key]
	if cached then
		return cached
	end
	local head = Parts.parse(parts.head) :: Types.MaterialDef
	local handle = Parts.parse(parts.handle) :: Types.MaterialDef
	local chance = Build.chance(parts)
	local decades = Build.decades(parts)
	local power = Parts.power(parts.head)
	local powerDecades = Parts.powerDecades(parts.head)
	local headLook = Config.HAMMER_BY_ID[head.hammer]
	local handleLook = Config.HAMMER_BY_ID[handle.hammer]
	-- the rarity the head's power strikes like: power = HAMMER_POWER *
	-- rank ^ HAMMER_POWER_EXP
	local rank = math.max(1, (power / Config.HAMMER_POWER) ^ (1 / Config.HAMMER_POWER_EXP))
	local rankDecades = if rank < math.huge
		then Config.decades(rank)
		else math.max(
			0,
			(powerDecades - math.log10(Config.HAMMER_POWER)) / Config.HAMMER_POWER_EXP
		)
	local template: HammerTemplate = {
		id = Build.PREFIX .. key,
		name = Build.name(parts),
		description = Build.describe(parts),
		material = head.id,
		chance = chance,
		rarity = Materials.rarityOf(chance, decades).id,
		stats = {
			power = power,
			control = Parts.control(parts.handle),
			luck = Parts.luck(parts.socket),
			comboGain = math.floor(
				Config.HAMMER_COMBO_GAIN
						* (if chance < math.huge then math.log10(chance) else decades)
						* 100
					+ 0.5
			) / 100,
			-- past what a number holds (the loops), how big power and luck are
			powerDecades = powerDecades,
			luckDecades = Parts.luckDecades(parts.socket),
		},
		headColor = if headLook then headLook.headColor else head.color,
		handleColor = if handleLook then handleLook.handleColor else handle.color,
		parts = table.clone(parts),
		rank = rank,
		-- the handle material's rarity, to time rarer nails against
		handleRank = math.max(1, handle.chance),
		decades = decades,
		rankDecades = rankDecades,
		handleDecades = handle.decades,
	}
	cache[key] = deepFreeze(template)
	return template
end

-- The id the player's hammer goes by.
Build.MAIN_ID = "main"

-- The hammer's parts: each slot's, or the starter build's where it is empty
-- (or holds something that is no part).
function Build.parts(loadout: Loadout): BuildParts
	local out = table.clone(Config.STARTER_BUILD)
	for _, slot in Parts.SLOTS do
		local key = (loadout :: any)[slot]
		if Parts.valid(key) then
			(out :: any)[slot] = key
		end
	end
	return out
end

-- The player's hammer, to draw and swing.
function Build.main(profile: Profile): HammerData
	local parts = Build.parts(profile.hammer)
	return { id = Build.MAIN_ID, head = parts.head, handle = parts.handle, socket = parts.socket }
end

local function toStash(profile: Profile, key: string)
	profile.materials[key] = (profile.materials[key] or 0) + 1
end

local function fromStash(profile: Profile, key: string)
	local left = profile.materials[key] - 1
	profile.materials[key] = if left > 0 then left else nil
end

-- Every part the player has: the stash's and the hammer's own, by key.
function Build.pool(profile: Profile): { [string]: number }
	local pool = table.clone(profile.materials or {})
	for _, slot in Parts.SLOTS do
		local key = (profile.hammer :: any)[slot]
		if Parts.valid(key) then
			pool[key] = (pool[key] or 0) + 1
		end
	end
	return pool
end

-- Whether the hammer can become `picks` (a slot without a pick empty): true,
-- or false and why. A pick that is no part is "invalid"; more of a part
-- than the stash and the hammer hold between them is "short"; picks the
-- hammer already has are "same".
function Build.canSet(profile: Profile, picks: Picks): (boolean, SetBlocker)
	local need: { [string]: number } = {}
	local same = true
	for _, slot in Parts.SLOTS do
		local key = (picks :: any)[slot]
		if key ~= nil then
			if not Parts.valid(key) then
				return false, "invalid"
			end
			need[key] = (need[key] or 0) + 1
		end
		local current = (profile.hammer :: any)[slot]
		if (if Parts.valid(current) then current else nil) ~= key then
			same = false
		end
	end
	local pool = Build.pool(profile)
	for key, count in need do
		if (pool[key] or 0) < count then
			return false, "short"
		end
	end
	if same then
		return false, "same"
	end
	return true, nil
end

-- The hammer becomes `picks` (the Hammer page's Combine): its parts go back
-- into the stash, then each pick comes out of it. False (and nothing
-- changed) when it can't (Build.canSet).
function Build.set(profile: Profile, picks: Picks): boolean
	if not Build.canSet(profile, picks) then
		return false
	end
	local hammer = profile.hammer :: any
	for _, slot in Parts.SLOTS do
		local key = hammer[slot]
		if Parts.valid(key) then
			toStash(profile, key)
		end
		hammer[slot] = nil
	end
	for _, slot in Parts.SLOTS do
		local key = (picks :: any)[slot]
		if key then
			fromStash(profile, key)
			hammer[slot] = key
		end
	end
	return true
end

-- What Auto Add would put in each slot: the best of the stash and the parts
-- already in (Build.autoAdd over both), leaving a slot empty where nothing
-- beats the starter's part there.
function Build.autoPicks(profile: Profile): Picks
	local picks = Build.autoAdd(Build.pool(profile))
	for _, slot in Parts.SLOTS do
		local key = (picks :: any)[slot]
		local bare = (Config.STARTER_BUILD :: any)[slot]
		if key and Parts.score(key, slot) <= Parts.score(bare, slot) then
			(picks :: any)[slot] = nil
		end
	end
	return picks
end

-- Whether Auto Add would put a part into the hammer that isn't in it now
-- (the Hammer tab's "!", request: "add a notification dot next to hammer
-- if auto add can add a new material"): a slot it would fill, or fill
-- with another part. A slot it would only empty doesn't count.
function Build.canImprove(profile: Profile): boolean
	local picks = Build.autoPicks(profile)
	for _, slot in Parts.SLOTS do
		local key = (picks :: any)[slot]
		if key ~= nil and key ~= (profile.hammer :: any)[slot] then
			return true
		end
	end
	return false
end

-- From the days of a rack of hammers (profile v8): the equipped one
-- (else the first) becomes the player's hammer, and every other hammer
-- comes apart, its parts going into the stash. Only real parts count.
function Build.unrack(
	hammers: { HammerData },
	equipped: string?,
	stash: { [string]: number }
): Loadout
	local keep = hammers[1]
	for _, hammer in hammers do
		if hammer.id == equipped then
			keep = hammer
			break
		end
	end
	local loadout: Loadout = {}
	for _, hammer in hammers do
		for _, slot in Parts.SLOTS do
			local key = (hammer :: any)[slot]
			if Parts.valid(key) then
				if hammer == keep then
					(loadout :: any)[slot] = key
				else
					stash[key] = (stash[key] or 0) + 1
				end
			end
		end
	end
	return loadout
end

-- The parts (stash keys) a profile has found, rebuilt from stored data of
-- any shape: real parts only, plus every part in the hammer.
function Build.cleanFound(raw: unknown, loadout: Loadout): { [string]: boolean }
	local found: { [string]: boolean } = {}
	if type(raw) == "table" then
		for key, value in raw :: any do
			if value == true and Parts.valid(key) then
				found[key] = true
			end
		end
	end
	for _, slot in Parts.SLOTS do
		local key = (loadout :: any)[slot]
		if Parts.valid(key) then
			found[key] = true
		end
	end
	return found
end

-- A part into the stash (a material broken).
function Build.gather(profile: Profile, key: string)
	if Parts.valid(key) then
		profile.materials[key] = (profile.materials[key] or 0) + 1
		profile.found[key] = true
	end
end

local ORDERS: { { Slot } } = {
	{ "head", "handle", "socket" },
	{ "head", "socket", "handle" },
	{ "handle", "head", "socket" },
	{ "handle", "socket", "head" },
	{ "socket", "head", "handle" },
	{ "socket", "handle", "head" },
}

-- The best parts in a stash for each slot, each slot getting
-- the best left for it. A part that is best in two slots goes where it
-- matters more: every order of filling the slots is tried, and the one
-- whose picks come nearest each slot's best wins (the first order, head
-- first, on a tie). A slot is left empty when nothing is left for it.
function Build.autoAdd(stash: { [string]: number }): Picks
	local best: { [Slot]: string? } = {}
	local ranked: { [Slot]: { string } } = {}
	for _, slot in Parts.SLOTS do
		ranked[slot] = Parts.sorted(stash, slot)
		best[slot] = ranked[slot][1]
	end
	local chosen: Picks = {}
	local chosenScore = -1
	for _, order in ORDERS do
		local left: { [string]: number } = {}
		local picks: Picks = {}
		local total = 0
		for _, slot in order do
			for _, key in ranked[slot] do
				local have = left[key] or stash[key] or 0
				if have > 0 then
					left[key] = have - 1
					(picks :: any)[slot] = key
					local top = best[slot]
					if top then
						total += Parts.ratio(key, top, slot)
					end
					break
				end
			end
		end
		if total > chosenScore + 1e-9 then
			chosen, chosenScore = picks, total
		end
	end
	return chosen
end

return Build
