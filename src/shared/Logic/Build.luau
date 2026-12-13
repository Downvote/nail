--!strict
-- Building hammers from the stash: three parts (Logic/Parts), one each for
-- the head (power), the handle (control) and the socket (luck and
-- ability). Everything about a built hammer comes from its parts: its
-- stats, name, rarity and look (Client.HammerModel draws the head of the
-- head material's hammer, the handle of the handle material's and a socket
-- of the socket material). Pure: the server builds with it, the forge
-- screen previews with the same functions.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Materials = require(script.Parent.Materials)
local Parts = require(script.Parent.Parts)

type BuildParts = Types.BuildParts
type HammerTemplate = Types.HammerTemplate
type HammerData = Types.HammerData
type Profile = Types.Profile
type Slot = Types.Slot

-- Why a build can't be made.
export type Blocker = "invalid" | "full" | "short" | nil

-- Auto Add's picks: a part for each slot it could fill.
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

-- "Ruby Hammer", "Gilded Ruby Hammer"; a material's own hammer's name when
-- one plain material fills every slot.
function Build.name(parts: BuildParts): string
	local head, mutation = Parts.parse(parts.head)
	if not head then
		return "Hammer"
	end
	if parts.head == parts.handle and parts.head == parts.socket and not mutation then
		local own = Config.HAMMER_BY_ID[head.hammer]
		if own then
			return own.name
		end
	end
	return if mutation then `{mutation.name} {head.name} Hammer` else `{head.name} Hammer`
end

-- "Ruby head, Oak handle, Jade socket."
function Build.describe(parts: BuildParts): string
	return `{Parts.name(parts.head)} head, {Parts.name(parts.handle)} handle, {Parts.name(
		parts.socket
	)} socket.`
end

-- How rare the build is: the parts' rarities, averaged on a log scale.
function Build.chance(parts: BuildParts): number
	local decades = math.log10(Parts.chance(parts.head))
		+ math.log10(Parts.chance(parts.handle))
		+ math.log10(Parts.chance(parts.socket))
	-- to 9 significant figures, so three of one material are exactly its chance
	local c = 10 ^ (decades / 3)
	local scale = 10 ^ (math.floor(math.log10(c)) - 8)
	return math.max(1, math.floor(c / scale + 0.5) * scale)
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
	local socket = Parts.parse(parts.socket) :: Types.MaterialDef
	local chance = Build.chance(parts)
	local power = Parts.power(parts.head)
	local headLook = Config.HAMMER_BY_ID[head.hammer]
	local handleLook = Config.HAMMER_BY_ID[handle.hammer]
	local template: HammerTemplate = {
		id = Build.PREFIX .. key,
		name = Build.name(parts),
		description = Build.describe(parts),
		material = head.id,
		chance = chance,
		rarity = Materials.rarityOf(chance).id,
		stats = {
			power = power,
			control = Parts.control(parts.handle),
			luck = Parts.luck(parts.socket),
			comboGain = math.floor(Config.HAMMER_COMBO_GAIN * math.log10(chance) * 100 + 0.5) / 100,
		},
		effects = Parts.effects(parts.socket),
		effectName = socket.effectName,
		headColor = if headLook then headLook.headColor else head.color,
		handleColor = if handleLook then handleLook.handleColor else handle.color,
		parts = table.clone(parts),
		rank = math.max(1, (power / Config.HAMMER_POWER) ^ (1 / Config.HAMMER_POWER_EXP)),
	}
	cache[key] = deepFreeze(template)
	return template
end

-- How many of each key the parts take.
local function needs(parts: BuildParts): { [string]: number }
	local out: { [string]: number } = {}
	for _, slot in Parts.SLOTS do
		local key: string = (parts :: any)[slot]
		out[key] = (out[key] or 0) + 1
	end
	return out
end

-- Whether the profile can build this: true, or false and why.
function Build.check(profile: Profile, parts: BuildParts): (boolean, Blocker)
	if not Build.valid(parts) then
		return false, "invalid"
	end
	if #profile.hammers >= Config.MAX_HAMMERS then
		return false, "full"
	end
	local stash = profile.materials or {}
	for key, count in needs(parts) do
		if (stash[key] or 0) < count then
			return false, "short"
		end
	end
	return true, nil
end

-- Builds it: the parts come out of the stash and the hammer goes on the
-- rack. The new hammer, or nil (and nothing spent) if it can't be built.
function Build.make(profile: Profile, parts: BuildParts): HammerData?
	if not Build.check(profile, parts) then
		return nil
	end
	for key, count in needs(parts) do
		local left = profile.materials[key] - count
		profile.materials[key] = if left > 0 then left else nil
	end
	local hammer: HammerData = {
		id = `h{profile.nextHammerId}`,
		head = parts.head,
		handle = parts.handle,
		socket = parts.socket,
	}
	profile.nextHammerId += 1
	table.insert(profile.hammers, hammer)
	return hammer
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

-- Auto Add: the best parts in the stash for each slot, each slot getting
-- the best left for it. A part that is best in two slots goes where it
-- matters more: every order of filling the slots is tried, and the one
-- whose picks come nearest each slot's best wins (the first order, head
-- first, on a tie). A slot is left empty when nothing is left for it.
function Build.autoAdd(stash: { [string]: number }): Picks
	local best: { [Slot]: number } = { head = 0, handle = 0, socket = 0 }
	local ranked: { [Slot]: { string } } = {}
	for _, slot in Parts.SLOTS do
		ranked[slot] = Parts.sorted(stash, slot)
		local top = ranked[slot][1]
		best[slot] = if top then Parts.score(top, slot) else 0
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
					if best[slot] > 0 then
						total += Parts.score(key, slot) / best[slot]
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
