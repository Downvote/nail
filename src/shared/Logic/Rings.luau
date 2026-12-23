--!strict
-- Growth Rings (Config.RINGS): an endless skill tree drawn as the end of a
-- cut log. You start at the pith and grow outward, one node at a time,
-- each touching the pith or a node you own.
--
-- The tree is a rule, not a list: Rings.node says what stands at any place
-- of any ring, so there is no last ring. Each ring has the seven branches
-- (one for each material family) side by side, one node of each in ring 1,
-- two in ring 2 and three from ring 3 on. A node is one of three kinds:
--   grain  counts 1 toward its branch's effect
--   inlay  holds a spare material, counting toward that material's family
--   knot   changes how you play (every third ring; a version stronger each
--          time), once switched on
-- A point comes with each decade the rarest material broken is rare
-- (Rings.points): one a tenfold, whatever the loop.
--
-- A layout is what is owned, inlaid and switched on. There are a few,
-- each spending the same points, and changing or clearing one is free.
-- The inlays of the layout in use are out of the stash and go back into it
-- when they come out; another layout only remembers what it had, and gets
-- back what the stash still holds. So no material is ever in two places.
--
-- Pure: the server changes a profile with these, and the page and the
-- bench's prediction read the same numbers.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Parts = require(script.Parent.Parts)

type Profile = Types.Profile
type Perks = Types.Perks
type RingLayout = Types.RingLayout
type RingsState = Types.RingsState

local SET = Config.RINGS
local BRANCHES = #SET.branches

local Rings = {}

export type Kind = "grain" | "inlay" | "knot"
export type Node = {
	ring: number,
	slot: number, -- 1.. round the ring, clockwise from the top
	branch: number, -- Config.RINGS.branches
	place: number, -- 1.. across its branch
	kind: Kind,
	knot: string?, -- a knot's id
	version: number?, -- and how strong it is
}
export type Branch = {
	family: string,
	name: string,
	effect: string,
	does: string,
	times: number?,
	share: number?,
}
export type Knot = { id: string, name: string, value: number, grow: number, most: number }
export type Effects = {
	combo: number, -- times as fast
	bend: number, -- of what it was
	reach: number, -- times as far
	twin: number, -- chance
	keep: number, -- share kept
	pity: number, -- of the wait
	coins: number, -- times as much
}

local KNOT_BY_ID: { [string]: Knot } = {}
for _, knot in SET.knots do
	KNOT_BY_ID[knot.id] = knot
end
local BRANCH_OF: { [string]: number } = {}
for i, branch in SET.branches do
	BRANCH_OF[branch.family] = i
end

function Rings.knot(id: string): Knot?
	return KNOT_BY_ID[id]
end

function Rings.branch(i: number): Branch
	return SET.branches[i] :: any
end

function Rings.branchOf(family: string): number?
	return BRANCH_OF[family]
end

---------------------------------------------------------------------------
-- The tree
---------------------------------------------------------------------------
-- How many nodes a branch has across a ring.
function Rings.across(ring: number): number
	return math.min(ring, SET.wide)
end

-- How many nodes go round a ring.
function Rings.around(ring: number): number
	return BRANCHES * Rings.across(ring)
end

-- Whether a ring and slot are a place in the tree (points count to
-- Config.RINGS.points, so no path reaches further out).
function Rings.exists(ring: unknown, slot: unknown): boolean
	return type(ring) == "number"
		and type(slot) == "number"
		and ring % 1 == 0
		and slot % 1 == 0
		and ring >= 1
		and ring <= SET.points
		and slot >= 1
		and slot <= Rings.around(ring)
end

-- Which knot (1..) stands in a branch of a knot ring, if any. Each version
-- moves three branches on, so the next one lies off another way.
local function knotIn(ring: number, branch: number): (number?, number)
	local version = ring // SET.knotEvery
	if ring % SET.knotEvery ~= 0 then
		return nil, version
	end
	for k in SET.knots do
		if ((k - 1) * 2 + (version - 1) * 3) % BRANCHES + 1 == branch then
			return k, version
		end
	end
	return nil, version
end

-- What stands at a place of the tree (Rings.exists must hold).
function Rings.node(ring: number, slot: number): Node
	local across = Rings.across(ring)
	local branch = (slot - 1) // across + 1
	local place = (slot - 1) % across + 1
	local node: Node = { ring = ring, slot = slot, branch = branch, place = place, kind = "grain" }
	if place == (across + 1) // 2 then
		local k, version = knotIn(ring, branch)
		if k then
			node.kind = "knot"
			node.knot = SET.knots[k].id
			node.version = version
			return node
		end
	end
	-- one inlay in every three places, not in ring 1
	if ring > 1 and (ring + branch + place) % 3 == 0 then
		node.kind = "inlay"
	end
	return node
end

function Rings.id(ring: number, slot: number): string
	return `{ring}.{slot}`
end

-- An id's ring and slot; nil for anything that names no place.
function Rings.parse(id: unknown): (number?, number?)
	if type(id) ~= "string" or #id > 12 then
		return nil, nil
	end
	local a, b = string.match(id, "^(%d+)%.(%d+)$")
	local ring, slot = tonumber(a), tonumber(b)
	if Rings.exists(ring, slot) then
		return ring, slot
	end
	return nil, nil
end

-- The places a place touches: beside it on its ring, and those its arc
-- meets on the rings inside and outside.
function Rings.touching(ring: number, slot: number): { { number } }
	local out: { { number } } = {}
	local n = Rings.around(ring)
	table.insert(out, { ring, if slot == 1 then n else slot - 1 })
	table.insert(out, { ring, if slot == n then 1 else slot + 1 })
	for _, other in { ring - 1, ring + 1 } do
		if other < 1 or other > SET.points then
			continue
		end
		local m = Rings.around(other)
		-- its arc is ((slot - 1) / n, slot / n) of the way round: the other
		-- ring's places j with ((j - 1) / m, j / m) meeting it
		local from = (slot - 1) * m // n + 1
		local to = (slot * m - 1) // n + 1
		for j = from, to do
			table.insert(out, { other, j })
		end
	end
	return out
end

-- Where a node sits, as a share of the way round clockwise from the top
-- (its branch 1 straddles the top).
function Rings.turn(ring: number, slot: number): number
	return ((slot - 0.5) / Rings.around(ring) - 0.5 / BRANCHES) % 1
end

---------------------------------------------------------------------------
-- Layouts
---------------------------------------------------------------------------
function Rings.freshLayout(): RingLayout
	return { nodes = {}, inlays = {}, knots = {} }
end

function Rings.fresh(): RingsState
	local layouts = {}
	for i = 1, SET.layouts do
		layouts[i] = Rings.freshLayout()
	end
	return { at = 1, layouts = layouts }
end

local EMPTY = Rings.freshLayout()

-- The layout in use (an empty one for a profile without any).
function Rings.current(profile: Profile?): RingLayout
	local rings = profile and profile.rings
	return rings and rings.layouts[rings.at] or EMPTY
end

function Rings.has(layout: RingLayout, ring: number, slot: number): boolean
	return bit32.btest(layout.nodes[ring] or 0, bit32.lshift(1, slot - 1))
end

local function set(layout: RingLayout, ring: number, slot: number, on: boolean)
	-- (rings between are never left out: a path goes through every one)
	while #layout.nodes < ring do
		table.insert(layout.nodes, 0)
	end
	local bit = bit32.lshift(1, slot - 1)
	layout.nodes[ring] = if on
		then bit32.bor(layout.nodes[ring], bit)
		else bit32.band(layout.nodes[ring], bit32.bnot(bit))
	while #layout.nodes > 0 and layout.nodes[#layout.nodes] == 0 do
		table.remove(layout.nodes)
	end
end

-- Calls `visit` on every node owned, ring by ring outward.
local function each(layout: RingLayout, visit: (ring: number, slot: number) -> ())
	for ring, mask in layout.nodes do
		if mask ~= 0 then
			for slot = 1, Rings.around(ring) do
				if bit32.btest(mask, bit32.lshift(1, slot - 1)) then
					visit(ring, slot)
				end
			end
		end
	end
end

-- Points a layout has spent (a node costs one).
function Rings.spent(layout: RingLayout): number
	local n = 0
	each(layout, function()
		n += 1
	end)
	return n
end

-- Points a profile has altogether: one a decade of the rarest material it
-- has broken (1 in 10: one, 1 in a quadrillion: 15, and on through the
-- loops). By the breaks, since Profile.rarest stops where a number does.
function Rings.points(profile: Profile): number
	local best = 0
	for id, n in profile.broken or {} do
		if n > 0 then
			local material = Config.MATERIAL_BY_ID[id]
			if material and material.decades > best then
				best = material.decades
			end
		end
	end
	return math.min(math.floor(best + 1e-9), SET.points)
end

-- Points left to spend in the layout in use.
function Rings.left(profile: Profile): number
	return math.max(0, Rings.points(profile) - Rings.spent(Rings.current(profile)))
end

-- Whether a place touches the pith or a node owned.
function Rings.open(layout: RingLayout, ring: number, slot: number): boolean
	if ring == 1 then
		return true
	end
	for _, at in Rings.touching(ring, slot) do
		if Rings.has(layout, at[1], at[2]) then
			return true
		end
	end
	return false
end

-- The nodes owned that a path of nodes owned joins to the pith.
local function joined(layout: RingLayout): { [string]: boolean }
	local seen: { [string]: boolean } = {}
	local queue: { { number } } = {}
	for slot = 1, Rings.around(1) do
		if Rings.has(layout, 1, slot) then
			seen[Rings.id(1, slot)] = true
			table.insert(queue, { 1, slot })
		end
	end
	local i = 1
	while queue[i] do
		for _, at in Rings.touching(queue[i][1], queue[i][2]) do
			local id = Rings.id(at[1], at[2])
			if not seen[id] and Rings.has(layout, at[1], at[2]) then
				seen[id] = true
				table.insert(queue, at)
			end
		end
		i += 1
	end
	return seen
end

local function count(t: { [string]: boolean }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

-- Each knot owned and the strongest version of it.
function Rings.knots(layout: RingLayout): { [string]: number }
	local out: { [string]: number } = {}
	for ring = SET.knotEvery, #layout.nodes, SET.knotEvery do
		if layout.nodes[ring] ~= 0 then
			for slot = 1, Rings.around(ring) do
				if Rings.has(layout, ring, slot) then
					local node = Rings.node(ring, slot)
					if node.knot then
						out[node.knot] = math.max(out[node.knot] or 0, node.version or 1)
					end
				end
			end
		end
	end
	return out
end

-- How many of a layout's knots are on (and owned).
function Rings.knotsOn(layout: RingLayout): number
	local n = 0
	for id in Rings.knots(layout) do
		if layout.knots[id] then
			n += 1
		end
	end
	return n
end

-- A knot's strength at a version: version 1's, `grow` more each doubling.
function Rings.knotValue(id: string, version: number): number
	local knot = KNOT_BY_ID[id]
	return math.min(knot.most, knot.value + knot.grow * math.log(math.max(version, 1), 2))
end

---------------------------------------------------------------------------
-- Changing a layout
---------------------------------------------------------------------------
-- The profile's rings, made the first time they're needed.
local function own(profile: Profile): RingsState
	local rings = profile.rings
	if rings then
		return rings
	end
	local new = Rings.fresh()
	profile.rings = new
	return new
end

local function toStash(profile: Profile, material: string)
	profile.materials[material] = (profile.materials[material] or 0) + 1
end

-- One of `material` out of the stash; false when it holds none.
local function fromStash(profile: Profile, material: string): boolean
	local held = profile.materials[material] or 0
	if held < 1 then
		return false
	end
	profile.materials[material] = if held > 1 then held - 1 else nil
	return true
end

-- Whether a node can be bought now, and if not why: "owned", "apart" (it
-- touches nothing owned) or "points".
function Rings.canBuy(profile: Profile, ring: number, slot: number): (boolean, string?)
	local layout = Rings.current(profile)
	if Rings.has(layout, ring, slot) then
		return false, "owned"
	elseif not Rings.open(layout, ring, slot) then
		return false, "apart"
	elseif Rings.left(profile) < 1 then
		return false, "points"
	end
	return true, nil
end

-- Buys a node. A knot goes on at once while there is room for it.
function Rings.buy(profile: Profile, ring: number, slot: number): (boolean, string?)
	if not Rings.exists(ring, slot) then
		return false, "unknown"
	end
	local ok, why = Rings.canBuy(profile, ring, slot)
	if not ok then
		return false, why
	end
	local rings = own(profile)
	local layout = rings.layouts[rings.at]
	local knot = Rings.node(ring, slot).knot
	local new = knot ~= nil and Rings.knots(layout)[knot] == nil
	if new and Rings.knotsOn(layout) < SET.active then
		layout.knots[knot :: string] = true
	end
	set(layout, ring, slot, true)
	return true, nil
end

-- Whether a node can be given back: it is owned, and what is left still
-- joins up to the pith ("holds" when it doesn't).
function Rings.canTake(layout: RingLayout, ring: number, slot: number): (boolean, string?)
	if not Rings.has(layout, ring, slot) then
		return false, "unowned"
	end
	local without: RingLayout =
		{ nodes = table.clone(layout.nodes), inlays = layout.inlays, knots = layout.knots }
	set(without, ring, slot, false)
	if count(joined(without)) ~= Rings.spent(without) then
		return false, "holds"
	end
	return true, nil
end

-- Gives a node's point back, and its inlay to the stash.
function Rings.take(profile: Profile, ring: number, slot: number): (boolean, string?)
	local layout = Rings.current(profile)
	if not Rings.exists(ring, slot) then
		return false, "unknown"
	end
	local ok, why = Rings.canTake(layout, ring, slot)
	if not ok then
		return false, why
	end
	local id = Rings.id(ring, slot)
	local inlaid = layout.inlays[id]
	if inlaid then
		layout.inlays[id] = nil
		toStash(profile, inlaid)
	end
	set(layout, ring, slot, false)
	local knot = Rings.node(ring, slot).knot
	if knot and not Rings.knots(layout)[knot] then
		layout.knots[knot] = nil
	end
	return true, nil
end

-- Sets a material from the stash in an inlay (nil: empties it). What was
-- there goes back into the stash.
function Rings.inlay(
	profile: Profile,
	ring: number,
	slot: number,
	material: string?
): (boolean, string?)
	local layout = Rings.current(profile)
	if not Rings.exists(ring, slot) or Rings.node(ring, slot).kind ~= "inlay" then
		return false, "unknown"
	elseif not Rings.has(layout, ring, slot) then
		return false, "unowned"
	end
	local id = Rings.id(ring, slot)
	local before = layout.inlays[id]
	if before == material then
		return false, "same"
	end
	if material and (not Parts.valid(material) or not fromStash(profile, material)) then
		return false, "short"
	end
	if before then
		toStash(profile, before)
	end
	layout.inlays[id] = material
	return true, nil
end

-- Switches a knot owned on or off: "full" when too many are on.
function Rings.setKnot(profile: Profile, id: string, on: boolean): (boolean, string?)
	local layout = Rings.current(profile)
	if not KNOT_BY_ID[id] or not Rings.knots(layout)[id] then
		return false, "unowned"
	elseif (layout.knots[id] == true) == on then
		return false, "same"
	elseif on and Rings.knotsOn(layout) >= SET.active then
		return false, "full"
	end
	layout.knots[id] = if on then true else nil
	return true, nil
end

-- The layout in use's inlays go into the stash (what it had stays noted).
local function put(profile: Profile, layout: RingLayout)
	for _, material in layout.inlays do
		toStash(profile, material)
	end
end

-- Changes to another layout: this one's inlays go back into the stash, and
-- the other's come out of it, those it still holds.
function Rings.switch(profile: Profile, at: number): boolean
	local rings = own(profile)
	local layout = rings.layouts[at]
	if at == rings.at or not layout then
		return false
	end
	put(profile, rings.layouts[rings.at])
	rings.at = at
	-- in the tree's order, so the inner sockets are filled first
	local wanted = layout.inlays
	layout.inlays = {}
	each(layout, function(ring, slot)
		local id = Rings.id(ring, slot)
		local material = wanted[id]
		if material and fromStash(profile, material) then
			layout.inlays[id] = material
		end
	end)
	return true
end

-- Clears the layout in use: every point back, every inlay in the stash.
function Rings.reset(profile: Profile): boolean
	local layout = Rings.current(profile)
	if #layout.nodes == 0 then
		return false
	end
	put(profile, layout)
	local rings = own(profile)
	rings.layouts[rings.at] = Rings.freshLayout()
	return true
end

---------------------------------------------------------------------------
-- What it all does
---------------------------------------------------------------------------
-- What a material counts for in an inlay: 1 for the commonest, 2 at 1 in
-- 100, 4 at 1 in 10^14, 5 at 1 in 10^30: one more each time it is twice
-- the decades rare.
function Rings.worth(material: string): number
	local def = Parts.parse(material)
	return if def then math.log(2 + math.max(def.decades, 0), 2) else 0
end

-- What each branch has: its plain nodes, and every inlay of its family.
function Rings.strengths(layout: RingLayout): { number }
	local out = table.create(BRANCHES, 0)
	each(layout, function(ring, slot)
		local node = Rings.node(ring, slot)
		if node.kind == "grain" then
			out[node.branch] += 1
		elseif node.kind == "inlay" then
			local def = Parts.parse(layout.inlays[Rings.id(ring, slot)])
			local branch = def and BRANCH_OF[def.family]
			if def and branch then
				out[branch] += Rings.worth(def.id)
			end
		end
	end)
	return out
end

-- A branch's effect at a strength: the part of it a `share` gives (0 to
-- its `most`), or how many times a `times` makes it.
function Rings.effectAt(branch: number, strength: number): number
	local def = Rings.branch(branch)
	if def.share then
		return def.share * strength / (strength + SET.half)
	end
	return 1 + (def.times or 0) * math.log(1 + strength / 4, 2)
end

function Rings.effects(layout: RingLayout): Effects
	local at: { [string]: number } = {}
	for i, strength in Rings.strengths(layout) do
		at[Rings.branch(i).effect] = Rings.effectAt(i, strength)
	end
	return {
		combo = at.combo,
		bend = 1 - at.bend,
		reach = at.reach,
		twin = at.twin,
		keep = at.keep,
		pity = 1 - at.pity,
		coins = at.coins,
	}
end

-- Adds the layout in use to a profile's perks (Logic/Upgrades.perks), and
-- returns them.
function Rings.apply(perks: Perks, profile: Profile?): Perks
	local layout = Rings.current(profile)
	if #layout.nodes == 0 then
		return perks
	end
	local e = Rings.effects(layout)
	perks.coins *= e.coins
	perks.twin += e.twin
	perks.pity *= e.pity
	perks.reach = if e.reach > 1 then e.reach else nil
	perks.comboMult = if e.combo > 1 then e.combo else nil
	perks.comboKeep = if e.keep > 0 then e.keep else nil
	perks.bendMult = if e.bend < 1 then e.bend else nil
	for id, version in Rings.knots(layout) do
		if layout.knots[id] then
			(perks :: any)[id] = Rings.knotValue(id, version)
		end
	end
	return perks
end

---------------------------------------------------------------------------
-- Words
---------------------------------------------------------------------------
local function percent(x: number): string
	local p = x * 100
	return if p > 0 and p < 10 then `{math.floor(p * 10 + 0.5) / 10}%` else `{math.floor(p + 0.5)}%`
end

-- A branch's effect at a strength, short: "+12%", "-8%".
function Rings.effectText(branch: number, strength: number): string
	local effect = Rings.branch(branch).effect
	local x = Rings.effectAt(branch, strength)
	if strength <= 0 then
		return "0%"
	elseif effect == "bend" or effect == "pity" then
		return "-" .. percent(x)
	elseif effect == "twin" or effect == "keep" then
		return percent(x)
	end
	return "+" .. percent(x - 1)
end

-- What `more` strength would add to a branch that has `strength`, in the
-- same words: "+3.2%", "-1.4%".
function Rings.gainText(branch: number, strength: number, more: number): string
	local effect = Rings.branch(branch).effect
	local x = Rings.effectAt(branch, strength + more) - Rings.effectAt(branch, strength)
	return (if effect == "bend" or effect == "pity" then "-" else "+") .. percent(x)
end

-- What a knot does at a version, and what it costs you.
function Rings.knotText(id: string, version: number): (string, string)
	local x = Rings.knotValue(id, version)
	if id == "follow" then
		return `A blow's leftover force hits the next nail ×{math.floor(x * 10 + 0.5) / 10}, and it drops in at once.`,
			"AUTO is off."
	elseif id == "glass" then
		return `Perfect hits drive ×{math.floor(x * 10 + 0.5) / 10} as deep.`,
			"One off-center hit snaps the nail."
	end
	return `Before the first hit, swap your slab for a second one: rolled with ×{math.floor(
		x * 10 + 0.5
	) / 10} luck, never rarer than your socket.`,
		`Your sure rare find takes ×{SET.pity} as long.`
end

---------------------------------------------------------------------------
-- Saves
---------------------------------------------------------------------------
-- A profile's rings rebuilt from stored data of any shape: real nodes that
-- join up to the pith, no more than `points` of them, real materials in
-- inlays owned, knots owned. Second: the materials that were inlaid in the
-- layout in use and can't stay, to go back into the stash.
function Rings.clean(raw: unknown, points: number): (RingsState, { string })
	local out = Rings.fresh()
	local back: { string } = {}
	if type(raw) ~= "table" then
		return out, back
	end
	local r = raw :: any
	if type(r.at) == "number" and out.layouts[r.at] then
		out.at = r.at
	end
	for i, layout in out.layouts do
		local from = if type(r.layouts) == "table" then r.layouts[i] else nil
		if type(from) ~= "table" then
			continue
		end
		if type(from.nodes) == "table" then
			for ring = 1, SET.points do
				local mask = from.nodes[ring]
				if type(mask) ~= "number" or mask ~= mask or mask < 0 or mask >= 2 ^ 31 then
					break
				end
				layout.nodes[ring] =
					bit32.band(math.floor(mask), bit32.lshift(1, Rings.around(ring)) - 1)
			end
		end
		-- the outermost go first when there are more than the points
		local over = Rings.spent(layout) - points
		for ring = #layout.nodes, 1, -1 do
			for slot = Rings.around(ring), 1, -1 do
				if over > 0 and Rings.has(layout, ring, slot) then
					layout.nodes[ring] =
						bit32.band(layout.nodes[ring], bit32.bnot(bit32.lshift(1, slot - 1)))
					over -= 1
				end
			end
		end
		local kept = joined(layout)
		local whole = Rings.freshLayout()
		each(layout, function(ring, slot)
			if kept[Rings.id(ring, slot)] then
				set(whole, ring, slot, true)
			end
		end)
		layout.nodes = whole.nodes
		if type(from.inlays) == "table" then
			for id, material in from.inlays do
				if type(material) ~= "string" or not Parts.valid(material) then
					continue
				end
				local ring, slot = Rings.parse(id)
				if
					ring
					and slot
					and Rings.has(layout, ring, slot)
					and Rings.node(ring, slot).kind == "inlay"
				then
					layout.inlays[id] = material
				elseif i == out.at then
					table.insert(back, material)
				end
			end
		end
		if type(from.knots) == "table" then
			for id in Rings.knots(layout) do
				if from.knots[id] == true and Rings.knotsOn(layout) < SET.active then
					layout.knots[id] = true
				end
			end
		end
	end
	return out, back
end

return Rings
