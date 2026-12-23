--!strict
-- Everything the sandbox crafts (request: "craft functional items. The
-- first is a crafting table, and more functional items with recipes
-- containing materials up to 1 in a quadrillion. Examples ... torches,
-- doors, elevators, npc spawners, fountains, ships, block painters").
--
-- Ids start with "@", so none can be mistaken for a material's. A recipe
-- asks for any materials of a family at least so rare ("any wood, 1 in 1K
-- or rarer"), never for one named material: finds are random, and one
-- certain 1-in-a-billion slab may never come. It may ask for other items
-- too. What each does lives in Client.Sandbox; what it looks like in
-- Shared.SandboxModels; the server's part in Server.Systems.Sandbox.
--
-- The ideas follow Minecraft and its popular mods (mechanics only: names
-- and looks are this game's): jump-to-ride elevators, builders' wands,
-- waystones, gliders and jetpacks, chiselled and painted blocks, wired
-- switches, weather and gravity machines, ships that fly.
--
-- *Calls*: the list, the recipes and the three benches they need.

export type Need = {
	family: string?, -- nil: any family
	chance: number, -- at least 1 in this
	item: string?, -- an item instead of materials
	count: number,
}
export type Item = {
	id: string,
	name: string,
	does: string, -- one line, for its card
	-- "block": a whole cube; "shape": part of one; "gadget": a placed thing
	-- with a model; "tool": held in the hotbar; "worn": put on
	kind: "block" | "shape" | "gadget" | "tool" | "worn",
	size: Vector3, -- cells it fills; width and depth odd, round its own cell
	bench: string?, -- the bench it is made at (nil: by hand)
	makes: number,
	needs: { Need },
	-- what a tap on it does: "toggle" flips `on`; "cycle" steps `var`
	-- through `states`; "poke" happens once and leaves nothing; "bench",
	-- "way", "sit" and "ship" open a page, a list, a seat or a deck
	use: string?,
	states: number?,
	wired: boolean?, -- levers, plates and wire switch it
	switch: boolean?, -- it is one
	clear: boolean?, -- seen through: blocks behind it are still drawn
	paint: boolean?, -- the painter works on it
	reach: number?, -- a wand: cells along each side of what it places
	starts: boolean?, -- on when put down
	away: boolean?, -- its front looks the way you do, not back at you
	hangs: boolean?, -- on a wall it was put against, its front away from it
}

local Items = {}

local ONE = Vector3.one

local function any(count: number, chance: number): Need
	return { count = count, chance = chance }
end
local function of(family: string): (number, number?) -> Need
	return function(count: number, chance: number?): Need
		return { family = family, count = count, chance = chance or 1 }
	end
end
local wood, stone, metal, gem, organic, elemental, cosmic =
	of("wood"), of("stone"), of("metal"), of("gem"), of("organic"), of("elemental"), of("cosmic")
local function item(id: string, count: number): Need
	return { item = id, count = count, chance = 1 }
end

local K, M, B, T, Q = 1e3, 1e6, 1e9, 1e12, 1e15

-- The three benches, each made at the one before.
Items.HAND = "hand"
local TABLE, MACHINE, STAR = "@table", "@machine", "@startable"
Items.BENCHES = { TABLE, MACHINE, STAR }

local list: { Item } = {}
local function add(entry: {
	id: string,
	name: string,
	does: string,
	kind: any,
	size: Vector3?,
	bench: string?,
	makes: number?,
	needs: { Need },
	use: string?,
	states: number?,
	wired: boolean?,
	switch: boolean?,
	clear: boolean?,
	paint: boolean?,
	reach: number?,
	starts: boolean?,
	away: boolean?,
	hangs: boolean?,
})
	local made = entry :: any
	made.size = entry.size or ONE
	made.makes = entry.makes or 1
	table.insert(list, made)
end

---------------------------------------------------------------------------
-- By hand
---------------------------------------------------------------------------
add({
	id = TABLE,
	name = "Crafting Table",
	does = "Tap it to craft. Everything starts here.",
	kind = "gadget",
	needs = { wood(4) },
	use = "bench",
})

---------------------------------------------------------------------------
-- At the Crafting Table
---------------------------------------------------------------------------
add({
	id = "@planks",
	name = "Planks",
	does = "Any wood becomes the same planks.",
	kind = "block",
	bench = TABLE,
	makes = 8,
	needs = { wood(2) },
	paint = true,
})
add({
	id = "@bricks",
	name = "Stone Bricks",
	does = "Any stone becomes the same bricks.",
	kind = "block",
	bench = TABLE,
	makes = 8,
	needs = { stone(2) },
	paint = true,
})
add({
	id = "@tiles",
	name = "Roof Tiles",
	does = "Red tiles for roofs.",
	kind = "block",
	bench = TABLE,
	makes = 8,
	needs = { stone(2, 10) },
	paint = true,
})
add({
	id = "@plating",
	name = "Metal Plating",
	does = "Any metal becomes the same plates.",
	kind = "block",
	bench = TABLE,
	makes = 8,
	needs = { metal(2) },
	paint = true,
})
add({
	id = "@cloth",
	name = "Cloth",
	does = "Soft, and easy to paint.",
	kind = "block",
	bench = TABLE,
	makes = 8,
	needs = { organic(2) },
	paint = true,
})
add({
	id = "@glass",
	name = "Glass",
	does = "See-through. Paint it for stained glass.",
	kind = "block",
	bench = TABLE,
	makes = 8,
	needs = { gem(1) },
	clear = true,
	paint = true,
})
add({
	id = "@half",
	name = "Half Block",
	does = "Half as tall as a block.",
	kind = "shape",
	bench = TABLE,
	makes = 6,
	needs = { item("@planks", 3) },
	clear = true,
	paint = true,
})
add({
	id = "@stairs",
	name = "Stairs",
	does = "They climb away from you.",
	kind = "shape",
	bench = TABLE,
	makes = 6,
	needs = { item("@planks", 5) },
	clear = true,
	paint = true,
})
add({
	id = "@fence",
	name = "Fence",
	does = "Joins up with whatever is beside it.",
	kind = "shape",
	bench = TABLE,
	makes = 6,
	needs = { item("@planks", 3) },
	clear = true,
	paint = true,
})
add({
	id = "@ladder",
	name = "Ladder",
	does = "Walk into it to climb.",
	kind = "shape",
	bench = TABLE,
	makes = 6,
	hangs = true,
	needs = { item("@planks", 2) },
	clear = true,
	paint = true,
})
add({
	id = "@torch",
	name = "Torch",
	does = "Lights up the dark.",
	kind = "gadget",
	bench = TABLE,
	makes = 4,
	hangs = true,
	needs = { wood(1), organic(1) },
})
add({
	id = "@door",
	name = "Door",
	does = "Tap to open and close.",
	kind = "gadget",
	size = Vector3.new(1, 2, 1),
	bench = TABLE,
	needs = { item("@planks", 4), metal(1) },
	use = "toggle",
	wired = true,
	paint = true,
})
add({
	id = "@gate",
	name = "Fence Gate",
	does = "A gate for a fence. Tap to open.",
	kind = "gadget",
	bench = TABLE,
	needs = { item("@planks", 3), metal(1) },
	use = "toggle",
	wired = true,
	paint = true,
})
add({
	id = "@chair",
	name = "Chair",
	does = "Tap to sit down.",
	kind = "gadget",
	bench = TABLE,
	needs = { item("@planks", 2) },
	use = "sit",
	paint = true,
})
add({
	id = "@desk",
	name = "Dining Table",
	does = "Put them side by side for a long one.",
	kind = "gadget",
	bench = TABLE,
	needs = { item("@planks", 3) },
	paint = true,
})
add({
	id = "@bed",
	name = "Bed",
	does = "Tap to rest. Paint it any colour.",
	kind = "gadget",
	size = Vector3.new(1, 1, 3),
	bench = TABLE,
	needs = { item("@planks", 3), item("@cloth", 3) },
	use = "sit",
	paint = true,
})
add({
	id = "@shelf",
	name = "Bookshelf",
	does = "Full of forge manuals.",
	kind = "gadget",
	bench = TABLE,
	needs = { item("@planks", 4), organic(1, 10) },
})
add({
	id = "@planter",
	name = "Flower Box",
	does = "Tap for another flower.",
	kind = "gadget",
	bench = TABLE,
	makes = 2,
	needs = { item("@planks", 1), organic(1, 10) },
	use = "cycle",
	states = 5,
})
add({
	id = "@campfire",
	name = "Campfire",
	does = "Tap to light it or put it out.",
	kind = "gadget",
	bench = TABLE,
	needs = { wood(3), stone(2, 10) },
	use = "toggle",
	wired = true,
	starts = true,
})
add({
	id = "@lever",
	name = "Lever",
	does = "Switches what touches it, or is wired to it.",
	kind = "gadget",
	bench = TABLE,
	hangs = true,
	needs = { wood(1, 10), stone(1, 10) },
	use = "toggle",
	switch = true,
})
add({
	id = "@plate",
	name = "Pressure Plate",
	does = "A lever you step on. Lets go after 3 seconds.",
	kind = "gadget",
	bench = TABLE,
	needs = { stone(2, 100) },
	switch = true,
})
add({
	id = "@wire",
	name = "Spark Wire",
	does = "Carries a switch's signal from block to block.",
	kind = "gadget",
	bench = TABLE,
	makes = 8,
	needs = { metal(1, 100) },
})
add({
	id = "@lamp",
	name = "Lamp",
	does = "A glowing block. Paint it, wire it, tap it.",
	kind = "gadget",
	bench = TABLE,
	makes = 2,
	needs = { item("@glass", 2), elemental(1, 100) },
	use = "toggle",
	wired = true,
	paint = true,
	starts = true,
})
add({
	id = "@bell",
	name = "Bell",
	does = "Tap to ring it.",
	kind = "gadget",
	bench = TABLE,
	needs = { metal(3, 100) },
	use = "poke",
	wired = true,
})
add({
	id = "@note",
	name = "Note Block",
	does = "Tap to tune it. Wire a row up to play a tune.",
	kind = "gadget",
	bench = TABLE,
	needs = { item("@planks", 4), metal(1, 100) },
	use = "cycle",
	states = 8,
	wired = true,
})
add({
	id = "@bounce",
	name = "Bounce Pad",
	does = "Throws you high into the air.",
	kind = "gadget",
	bench = TABLE,
	needs = { organic(3, 100), metal(1, 100) },
})
add({
	id = "@painter",
	name = "Block Painter",
	does = "Paint blocks in any colour, or any material you've found. Free to use.",
	kind = "tool",
	bench = TABLE,
	needs = { wood(2, 100), organic(2, 100), gem(1, 100) },
})
add({
	id = "@stand",
	name = "Display Stand",
	does = "Shows off your rarest find. Paint it to pick another.",
	kind = "gadget",
	bench = TABLE,
	needs = { stone(3, K), item("@glass", 1) },
	paint = true,
})
add({
	id = "@nest",
	name = "Critter Nest",
	does = "Spawns animals. Tap to change which.",
	kind = "gadget",
	bench = TABLE,
	needs = { item("@planks", 4), organic(3, K) },
	use = "cycle",
	states = 4,
})
add({
	id = "@boost",
	name = "Speed Pad",
	does = "Run over it to run faster.",
	kind = "gadget",
	bench = TABLE,
	makes = 2,
	away = true,
	needs = { metal(2, K), elemental(1, K) },
})
add({
	id = "@fountain",
	name = "Fountain",
	does = "Running water. Tap to turn it on or off.",
	kind = "gadget",
	size = Vector3.new(3, 2, 3),
	bench = TABLE,
	needs = { stone(6, K), gem(1, K), elemental(1, K) },
	use = "toggle",
	wired = true,
	starts = true,
})
add({
	id = "@elevator",
	name = "Elevator",
	does = "Stand on one and jump to ride to the next one above.",
	kind = "gadget",
	bench = TABLE,
	makes = 2,
	needs = { metal(4, 10 * K), gem(1, 10 * K) },
	paint = true,
})
add({
	id = MACHINE,
	name = "Machine Bench",
	does = "The second bench: machines, wands and your first ship.",
	kind = "gadget",
	bench = TABLE,
	needs = { item("@plating", 8), metal(4, 100 * K), stone(2, 100 * K) },
	use = "bench",
})

---------------------------------------------------------------------------
-- At the Machine Bench
---------------------------------------------------------------------------
add({
	id = "@belt",
	name = "Conveyor Belt",
	does = "Carries whoever stands on it.",
	kind = "gadget",
	bench = MACHINE,
	makes = 4,
	away = true,
	needs = { metal(1, 100 * K), organic(1, 100 * K) },
})
add({
	id = "@jukebox",
	name = "Jukebox",
	does = "Tap for the next song.",
	kind = "gadget",
	bench = MACHINE,
	needs = { wood(4, 100 * K), gem(1, 100 * K) },
	use = "cycle",
	states = 6,
})
add({
	id = "@wand",
	name = "Builder's Wand",
	does = "Place and break three blocks at once, in a row.",
	kind = "tool",
	bench = MACHINE,
	needs = { wood(2, M), gem(1, M) },
	reach = 3,
})
add({
	id = "@fan",
	name = "Updraft Fan",
	does = "Blows you up as far as 12 blocks.",
	kind = "gadget",
	bench = MACHINE,
	needs = { metal(3, M), elemental(1, M) },
	use = "toggle",
	wired = true,
	starts = true,
})
add({
	id = "@skiff",
	name = "Hover Skiff",
	does = "A small ship. Tap to board; it goes where you look.",
	kind = "gadget",
	size = Vector3.new(3, 2, 5),
	bench = MACHINE,
	away = true,
	needs = { wood(6, M), metal(2, M), elemental(1, M) },
	use = "ship",
})
add({
	id = "@cannon",
	name = "Launch Cannon",
	does = "Tap to be fired the way it points.",
	kind = "gadget",
	size = Vector3.new(1, 2, 1),
	bench = MACHINE,
	away = true,
	needs = { metal(5, M), elemental(2, M) },
	use = "poke",
})
add({
	id = "@villager",
	name = "Villager Spawner",
	does = "Two villagers move in. Tap to change their trade.",
	kind = "gadget",
	bench = MACHINE,
	needs = { stone(3, 10 * M), organic(3, 10 * M) },
	use = "cycle",
	states = 4,
})
add({
	id = "@glider",
	name = "Glider",
	does = "Wear it, then jump in the air to glide.",
	kind = "worn",
	bench = MACHINE,
	needs = { organic(3, 10 * M), wood(2, 10 * M) },
})
add({
	id = "@firework",
	name = "Firework Launcher",
	does = "Tap to set one off.",
	kind = "gadget",
	bench = MACHINE,
	needs = { elemental(3, 10 * M), organic(1, 10 * M) },
	use = "poke",
	wired = true,
	paint = true,
})
add({
	id = "@dial",
	name = "Sky Dial",
	does = "Sets the time of day over your plot.",
	kind = "gadget",
	bench = MACHINE,
	needs = { stone(3, 10 * M), cosmic(1, 10 * M) },
	use = "cycle",
	states = 4,
})
add({
	id = "@way",
	name = "Waystone",
	does = "Tap to travel to any other waystone, on anyone's plot.",
	kind = "gadget",
	size = Vector3.new(1, 2, 1),
	bench = MACHINE,
	makes = 2,
	needs = { stone(4, 100 * M), cosmic(1, 100 * M) },
	use = "way",
})
add({
	id = "@party",
	name = "Party Floor",
	does = "Lights that change colour to a beat.",
	kind = "gadget",
	bench = MACHINE,
	makes = 4,
	needs = { gem(2, 100 * M) },
	use = "toggle",
	wired = true,
	starts = true,
})
add({
	id = "@golem",
	name = "Golem Spawner",
	does = "A stone giant walks your plot.",
	kind = "gadget",
	bench = MACHINE,
	needs = { stone(6, 100 * M), metal(2, 100 * M) },
	use = "cycle",
	states = 3,
})
add({
	id = STAR,
	name = "Star Table",
	does = "The last bench, for the rarest finds of all.",
	kind = "gadget",
	bench = MACHINE,
	needs = { gem(4, B), metal(4, B), cosmic(1, B) },
	use = "bench",
})

---------------------------------------------------------------------------
-- At the Star Table
---------------------------------------------------------------------------
add({
	id = "@skyship",
	name = "Sky Ship",
	does = "Sails, a deck and room for friends.",
	kind = "gadget",
	size = Vector3.new(5, 5, 9),
	bench = STAR,
	away = true,
	needs = { wood(8, 10 * B), organic(4, 10 * B), metal(2, 10 * B) },
	use = "ship",
})
add({
	id = "@grandwand",
	name = "Grand Wand",
	does = "Place and break a whole wall or floor at once, 5 by 5.",
	kind = "tool",
	bench = STAR,
	needs = { wood(3, 100 * B), gem(2, 100 * B) },
	reach = 5,
})
add({
	id = "@beacon",
	name = "Beacon",
	does = "A beam into the sky, seen from every plot.",
	kind = "gadget",
	bench = STAR,
	needs = { gem(5, 100 * B), item("@glass", 8) },
	use = "toggle",
	wired = true,
	paint = true,
	starts = true,
})
add({
	id = "@weather",
	name = "Weather Machine",
	does = "Tap for rain, snow, petals or clear skies.",
	kind = "gadget",
	bench = STAR,
	needs = { elemental(4, T), metal(2, T) },
	use = "cycle",
	states = 4,
})
add({
	id = "@jetpack",
	name = "Jetpack",
	does = "Wear it, then hold jump to fly.",
	kind = "worn",
	bench = STAR,
	needs = { metal(5, 10 * T), elemental(3, 10 * T) },
})
add({
	id = "@gravity",
	name = "Gravity Core",
	does = "Low gravity over your whole plot.",
	kind = "gadget",
	bench = STAR,
	needs = { stone(4, 10 * T), cosmic(3, 10 * T) },
	use = "toggle",
	wired = true,
	starts = true,
})
add({
	id = "@dragon",
	name = "Dragon Spawner",
	does = "A dragon circles over your plot. Tap to change its colour.",
	kind = "gadget",
	bench = STAR,
	needs = { organic(5, 100 * T), elemental(3, 100 * T) },
	use = "cycle",
	states = 4,
})
add({
	id = "@airship",
	name = "Titan Airship",
	does = "The biggest and fastest ship there is.",
	kind = "gadget",
	size = Vector3.new(7, 7, 13),
	bench = STAR,
	away = true,
	needs = { metal(8, 100 * T), wood(6, 100 * T), gem(3, 100 * T) },
	use = "ship",
})
add({
	id = "@star",
	name = "Pocket Star",
	does = "A tiny sun with planets of its own. It takes a 1 in 1 quadrillion find.",
	kind = "gadget",
	size = Vector3.new(3, 3, 3),
	bench = STAR,
	needs = { any(1, Q), cosmic(5, 100 * T), gem(5, 100 * T) },
	use = "toggle",
	wired = true,
	starts = true,
})

Items.LIST = list
Items.BY_ID = {} :: { [string]: Item }
for _, entry in list do
	Items.BY_ID[entry.id] = entry
end

-- Whether an id is an item's (a material's never starts so).
function Items.isItem(id: string): boolean
	return string.sub(id, 1, 1) == "@"
end

-- Whether an id could be an item's, of this version or a later one.
function Items.sound(id: string): boolean
	return #id <= 32 and string.match(id, "^@%w+$") ~= nil
end

function Items.get(id: string): Item?
	return Items.BY_ID[id]
end

return Items
