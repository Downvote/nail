--!strict
-- The Stats page's leaderboards (request: "Make a new tab, stats, with a
-- subtab for leaderboard for Slabs Broken, Best Material, Best Hammer"):
-- what each board ranks a player by, and that score as the one whole
-- number an OrderedDataStore keeps for them.
--   slabs     every slab broken (the profile's `broken` counts, summed)
--   material  the rarest material broken: its rarity first, then which
--             material it is, so the board can name it
--   hammer    the rarest hammer built (the hammer's rarity, Build.chance,
--             first; then its three parts, so the board can name it)
-- Every score only grows, so a store keeps the highest one written.
-- A material's place in the catalogue (Config.MATERIALS) names it inside a
-- score. If the catalogue changes, a stored score can name the wrong
-- material. Decoding checks that the material's own rarity matches the
-- score's, and shows the rarity alone when it doesn't. Pure: the server
-- writes and reads the boards with these, the Stats page shows them.
-- A place takes 10 bits, which held the whole catalogue until it passed
-- 1,023 materials (request: "Make much more materials up to 1 in 100B").
-- *Call*: scores already stored keep their meaning, so the layout stays;
-- the materials past place 1,023 share a place with one of the first
-- (place 1,024 with place 1, and so on), always a far commoner one, and
-- the rarity the score starts with tells the two apart.
-- Past place 1,239 (request: "make it up to 1 in 100 trillion") that rule
-- ran out of far commoner partners, so *call*: the first 1,239 keep the
-- places they always had, and each material after them takes the
-- commonest place still holding only one material, at least SHARE times
-- commoner than itself.
-- Past 1 in 100 trillion (request: "Make more materials to 1 in 1
-- quadrillion with recolors") the single places ran out too, so *call*:
-- the materials left over take a third seat in a place holding two, the
-- one whose rarer material is commonest, again at least SHARE times
-- commoner than themselves. Every material placed before keeps its place
-- (but the boss-only Titan Obsidian, which no one can break while bosses
-- are off); a place holds three materials at most, each pair SHARE apart.
-- The loops (request: "after 1 in 1 quadrillion, make the track of
-- materials start over, but with Transcendent x"; Config.LOOP_*): a loop
-- material is written in its base material's place, and the score's rarity
-- says which loop. Two materials sharing a place are 4 to 14.7 decades
-- apart, never a whole number of loops (15 decades each), so no reading is
-- ambiguous. A rarity now reaches 1 in 10^300, still a whole number a store
-- keeps exactly (about 3.3 x 10^15 at most, under 2^53).
-- *Call*: a hammer's score has no room to say which loop each of its three
-- parts was in (it would take 15 more bits; about one is spare), only how
-- many loops in all (from its rarity). The board shows the hammer's rarity
-- exactly and its parts' looks (each loop wears its base's), and splits the
-- loops evenly among the parts for their names, any extra to the socket,
-- then the head.
-- Endless loops (request: "Make loops endless"; Config.LOOP_MAX, ten
-- million loops): scores go by decades (Config.decades), which hold past
-- what a number does. The material board's score stays exact to the last
-- loop (about 1.5 x 10^15 at most, under 2^53). The hammer board's has 23
-- bits for its rarity, exact to 1 in 10^800 (EXACT_DECADES; every score
-- stored before keeps its meaning), so *call*: past that its steps widen
-- evenly in log terms (HAMMER_STEPS) up to the last loop's rarest hammer.
-- It names the hammer while a step is narrower than a third of a loop
-- (to about 1 in 10^160,000), then shows the rarity alone.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Build = require(script.Parent.Build)
local Parts = require(script.Parent.Parts)

type Profile = Types.Profile
type BuildParts = Types.BuildParts

export type BoardId = "slabs" | "material" | "hammer"
export type BoardDef = { id: BoardId, label: string }

-- One row as the server sends it: a player, their name and their score.
export type Row = { userId: number, name: string, value: number }

-- Every board's rows, best first.
export type Boards = { [string]: { Row } }

-- What a score says, ready to show.
export type Shown = {
	value: number, -- the score
	chance: number?, -- the material's or hammer's 1 in chance (math.huge past what a number holds)
	decades: number?, -- and as decades (Config.decades), however rare
	material: string?, -- the material it names (material board)
	parts: BuildParts?, -- the hammer it names (hammer board)
}

local Leaderboard = {}

Leaderboard.BOARDS = table.freeze({
	table.freeze({ id = "slabs", label = "Slabs Broken" }),
	table.freeze({ id = "material", label = "Best Material" }),
	table.freeze({ id = "hammer", label = "Best Hammer" }),
}) :: { BoardDef }

-- rows a board keeps and shows
Leaderboard.SIZE = 50

-- steps a score takes for every tenfold rarer (a rarity to 4 decimals of
-- its decades: close rarities still rank apart)
Leaderboard.LEVEL = 10000

-- a material's place in a score takes 10 bits (0: none)
local SLOT = 1024
-- materials that kept the places they had before 1 in 100 trillion
local KEPT = 1239
-- how much commoner a place's first material must be to share it, past KEPT
Leaderboard.SHARE = 1e4
local PARTS = SLOT * SLOT * SLOT

-- the place each material is written with, the materials each place
-- can stand for (one to three), and each material's place in the
-- catalogue (to break ties)
local indexOf: { [string]: number } = {}
local byIndex: { [number]: { string } } = {}
local placeOf: { [string]: number } = {}
local function put(id: string, slot: number)
	indexOf[id] = slot
	local list = byIndex[slot] or {}
	table.insert(list, id)
	byIndex[slot] = list
end
for i, material in Config.MATERIALS do
	placeOf[material.id] = i
	if i < SLOT then
		put(material.id, i)
	elseif i <= KEPT then
		put(material.id, i - (SLOT - 1))
	end
end
-- the places holding one material, commonest first
local open: { number } = {}
for slot = 1, SLOT - 1 do
	local list = byIndex[slot]
	if list and #list == 1 then
		table.insert(open, slot)
	end
end
-- the rarest material's chance in a place
local function rarest(slot: number): number
	local most = 0
	for _, id in byIndex[slot] do
		local material = Parts.parse(id)
		most = math.max(most, if material then material.chance else math.huge)
	end
	return most
end
local alone = rarest
table.sort(open, function(a: number, b: number): boolean
	local ca, cb = alone(a), alone(b)
	if ca ~= cb then
		return ca < cb
	end
	return a < b
end)
local nextOpen = 1
local left: { any } = {}
for i = KEPT + 1, #Config.MATERIALS do
	local material = Config.MATERIALS[i]
	-- the commonest open place far enough below it (the materials past
	-- KEPT come commonest first, so no place is passed over and missed)
	local slot = open[nextOpen]
	if slot and material.chance / alone(slot) >= Leaderboard.SHARE then
		nextOpen += 1
		put(material.id, slot)
	else
		table.insert(left, material)
	end
end
-- the places holding two, the one whose rarer material is commonest first
local pairs2: { number } = {}
for slot = 1, SLOT - 1 do
	local list = byIndex[slot]
	if list and #list == 2 then
		table.insert(pairs2, slot)
	end
end
table.sort(pairs2, function(a: number, b: number): boolean
	local ca, cb = rarest(a), rarest(b)
	if ca ~= cb then
		return ca < cb
	end
	return a < b
end)
local nextPair = 1
for _, material in left do
	local slot = pairs2[nextPair]
	if slot and material.chance / rarest(slot) >= Leaderboard.SHARE then
		nextPair += 1
		put(material.id, slot)
	end
end

local NONE: { string } = table.freeze({})

local function candidates(slot: number): { string }
	return byIndex[slot] or NONE
end

local function count(value: unknown): number
	if type(value) ~= "number" or value ~= value or value < 0 or value == math.huge then
		return 0
	end
	return math.floor(value)
end

function Leaderboard.isBoard(id: unknown): boolean
	return id == "slabs" or id == "material" or id == "hammer"
end

-- Every slab the profile broke.
function Leaderboard.slabs(profile: Profile): number
	local total = 0
	for _, n in profile.broken or {} do
		total += count(n)
	end
	return total
end

-- The rarest material the profile broke (the first in the catalogue among
-- equally rare ones); nil before any.
function Leaderboard.bestMaterial(profile: Profile): string?
	local best: string? = nil
	local bestDecades, bestIndex = -1, math.huge
	for id, n in profile.broken or {} do
		local material = Parts.parse(id)
		if material and count(n) > 0 then
			local index = placeOf[material.base or material.id] or math.huge
			if
				material.decades > bestDecades
				or (material.decades == bestDecades and index < bestIndex)
			then
				best, bestDecades, bestIndex = material.id, material.decades, index
			end
		end
	end
	return best
end

-- The rarest a score can say, as decades (the loops' rarest).
Leaderboard.TOP_DECADES = Config.LOOP_TOP_DECADES

-- A rarity `decades` decades rare (Config.decades) as a score's steps: 0
-- for 1 in 1, LEVEL for 1 in 10.
function Leaderboard.levelOf(decades: number): number
	if type(decades) ~= "number" or decades ~= decades or decades <= 0 then
		return 0
	end
	return math.floor(math.min(decades, Leaderboard.TOP_DECADES) * Leaderboard.LEVEL + 0.5)
end

-- The same for 1 in `chance` (`decades` when that is math.huge).
function Leaderboard.level(chance: number, decades: number?): number
	if type(chance) ~= "number" or chance ~= chance or chance <= 1 then
		return 0
	end
	return Leaderboard.levelOf(Config.decadesOr(chance, decades))
end

-- The place a material is written with: its base's for a loop material.
local function slotOf(material: Types.MaterialDef): number
	return indexOf[material.base or material.id] or 0
end

-- The base material `id` in the loop that puts it `decades` decades rarer
-- than 1 in 1 (nil when none does).
local DECADES_PER_LOOP = Config.LOOP_DECADES
local function loopFor(id: string, decades: number): number?
	local base = Parts.parse(id)
	if not base or base.loop then
		return nil
	end
	local loop = math.floor((decades - base.decades) / DECADES_PER_LOOP + 0.5)
	if loop < 0 or loop > Config.LOOP_MAX or (loop > 0 and base.boss) then
		return nil
	end
	return loop
end

-- A base material's id in loop `loop`.
local function inLoop(id: string, loop: number): string
	return if loop > 0 then `{id}+{loop}` else id
end

-- The rarity `level` steps stand for (to the score's rounding; math.huge
-- past what a number holds).
function Leaderboard.chanceOf(level: number): number
	return 10 ^ (level / Leaderboard.LEVEL)
end

-- A material as the material board's score; 0 for none.
function Leaderboard.encodeMaterial(id: string?): number
	local material = Parts.parse(id)
	if not material then
		return 0
	end
	-- a level of at least 1, so a 1 in 1 material still scores
	return (Leaderboard.levelOf(material.decades) + 1) * SLOT + slotOf(material)
end

-- The material board's score as the material it names (nil when it no
-- longer names one), its rarity and that as decades. A place names a base
-- material; the score's rarity, which loop of it.
function Leaderboard.decodeMaterial(value: number): (string?, number, number)
	value = count(value)
	local level = math.floor(value / SLOT) - 1
	local decades = level / Leaderboard.LEVEL
	for _, id in candidates(value % SLOT) do
		local loop = loopFor(id, decades)
		local material = if loop then Parts.parse(inLoop(id, loop)) else nil
		if material and Leaderboard.levelOf(material.decades) == level then
			return material.id, material.chance, material.decades
		end
	end
	local shown = math.max(level, 0)
	return nil, Leaderboard.chanceOf(shown), shown / Leaderboard.LEVEL
end

-- The hammer board's rarity steps: LEVEL a decade to EXACT_DECADES, then
-- HAMMER_STEPS steps for every tenfold of its decades, up to the last
-- loop's rarest hammer (its score's 23 bits allow HAMMER_TOP).
local EXACT_DECADES = 800
local EXACT_LEVEL = EXACT_DECADES * Leaderboard.LEVEL
local HAMMER_TOP = math.floor((2 ^ 53 - 1) / PARTS) - 2
local HAMMER_STEPS =
	math.floor((HAMMER_TOP - EXACT_LEVEL) / math.log10(Leaderboard.TOP_DECADES / EXACT_DECADES))
Leaderboard.HAMMER_TOP = HAMMER_TOP

-- A hammer `decades` decades rare as the hammer board's steps.
function Leaderboard.hammerLevel(decades: number): number
	if decades ~= decades or decades <= EXACT_DECADES then
		return Leaderboard.levelOf(decades)
	end
	local level = EXACT_LEVEL + math.floor(HAMMER_STEPS * math.log10(decades / EXACT_DECADES) + 0.5)
	return math.min(level, HAMMER_TOP)
end

-- The decades a hammer board level stands for (to its rounding).
function Leaderboard.hammerDecades(level: number): number
	if level <= EXACT_LEVEL then
		return level / Leaderboard.LEVEL
	end
	return EXACT_DECADES * 10 ^ ((level - EXACT_LEVEL) / HAMMER_STEPS)
end

-- A hammer as the hammer board's score.
function Leaderboard.encodeHammer(parts: BuildParts): number
	if not Build.valid(parts) then
		return 0
	end
	local slots = 0
	for _, key in { parts.head, parts.handle, parts.socket } do
		local material = Parts.parse(key)
		slots = slots * SLOT + (if material then slotOf(material) else 0)
	end
	return (Leaderboard.hammerLevel(Build.decades(parts)) + 1) * PARTS + slots
end

-- Three base parts with `loops` loops among them, split evenly (any extra
-- to the socket, then the head); nil when a part can't take its share.
local function spread(head: string, handle: string, socket: string, loops: number): BuildParts?
	if loops < 0 or loops > 3 * Config.LOOP_MAX then
		return nil
	end
	local even = loops // 3
	local extra = loops - 3 * even
	local shares = {
		head = even + (if extra >= 2 then 1 else 0),
		handle = even,
		socket = even + (if extra >= 1 then 1 else 0),
	}
	local parts: BuildParts = {
		head = inLoop(head, shares.head),
		handle = inLoop(handle, shares.handle),
		socket = inLoop(socket, shares.socket),
	}
	if not Build.valid(parts) then
		return nil
	end
	return parts
end

-- The hammer board's score as the hammer it names (nil when it no longer
-- names one), its rarity and that as decades.
function Leaderboard.decodeHammer(value: number): (BuildParts?, number, number)
	value = count(value)
	local level = math.floor(value / PARTS) - 1
	local slots = value % PARTS
	-- every reading of the three places (at most 27) whose rarity is
	-- the score's, with as many loops among the parts as that rarity says
	local decades = 3 * Leaderboard.hammerDecades(level)
	for _, head in candidates(math.floor(slots / (SLOT * SLOT)) % SLOT) do
		for _, handle in candidates(math.floor(slots / SLOT) % SLOT) do
			for _, socket in candidates(slots % SLOT) do
				local base = 0
				for _, id in { head, handle, socket } do
					base += Parts.decades(id)
				end
				local loops = math.floor((decades - base) / DECADES_PER_LOOP + 0.5)
				local parts = spread(head, handle, socket, loops)
				local rare = if parts then Build.decades(parts) else 0
				if parts and Leaderboard.hammerLevel(rare) == level then
					return parts, Build.chance(parts), rare
				end
			end
		end
	end
	local shown = Leaderboard.hammerDecades(math.max(level, 0))
	return nil, 10 ^ shown, shown
end

-- The rarest hammer the profile has built: the one it noted
-- (`bestHammer`), or the one it holds when that is rarer.
function Leaderboard.bestHammer(profile: Profile): BuildParts
	local now = Build.parts(profile.hammer or {})
	local noted = if type(profile.bestHammer) == "string"
		then Build.fromId(Build.PREFIX .. profile.bestHammer)
		else nil
	if noted and Build.decades(noted) > Build.decades(now) then
		return noted
	end
	return now
end

-- Notes the hammer held as the best built when it is (after a Combine).
function Leaderboard.note(profile: Profile)
	profile.bestHammer = Build.key(Leaderboard.bestHammer(profile))
end

-- The profile's score on a board.
function Leaderboard.score(profile: Profile, board: BoardId): number
	if board == "slabs" then
		return Leaderboard.slabs(profile)
	elseif board == "material" then
		return Leaderboard.encodeMaterial(Leaderboard.bestMaterial(profile))
	end
	return Leaderboard.encodeHammer(Leaderboard.bestHammer(profile))
end

-- What a score on a board says.
function Leaderboard.shown(board: BoardId, value: number): Shown
	if board == "material" then
		local id, chance, decades = Leaderboard.decodeMaterial(value)
		return { value = value, chance = chance, decades = decades, material = id }
	elseif board == "hammer" then
		local parts, chance, decades = Leaderboard.decodeHammer(value)
		return { value = value, chance = chance, decades = decades, parts = parts }
	end
	return { value = count(value) }
end

-- A board's rows with the live scores of players in the server put in
-- (the store's can be a minute or two old): theirs replace the store's
-- where higher, and join it where missing; best first, SIZE at most.
-- Equal scores keep the lower user id first.
function Leaderboard.merge(stored: { Row }, live: { Row }): { Row }
	local byUser: { [number]: Row } = {}
	for _, row in stored do
		byUser[row.userId] = { userId = row.userId, name = row.name, value = row.value }
	end
	for _, row in live do
		local had = byUser[row.userId]
		if row.value > 0 and (not had or row.value > had.value) then
			byUser[row.userId] = { userId = row.userId, name = row.name, value = row.value }
		elseif had and row.name ~= "" then
			had.name = row.name
		end
	end
	local rows: { Row } = {}
	for _, row in byUser do
		if row.value > 0 then
			table.insert(rows, row)
		end
	end
	table.sort(rows, function(a: Row, b: Row): boolean
		if a.value ~= b.value then
			return a.value > b.value
		end
		return a.userId < b.userId
	end)
	while #rows > Leaderboard.SIZE do
		table.remove(rows)
	end
	return rows
end

-- A player's place on a board's rows (1 first), or nil when not on it.
function Leaderboard.rank(rows: { Row }, userId: number): number?
	for i, row in rows do
		if row.userId == userId then
			return i
		end
	end
	return nil
end

return Leaderboard
