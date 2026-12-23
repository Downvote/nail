--!strict
-- The sandbox's numbers (request: "Make a sandbox. Players can put down
-- materials they break as blocks like in minecraft, and craft functional
-- items ... Players can also upgrade plot size with money").
--
-- One flat field, far from the benches, with a square plot for each player
-- and nothing else on it (request: "Make the world a flat place with just
-- player plots, no need for more decor"). A plot is a grid of cells, each
-- one block. The biggest plot's grid is there from the start and a smaller
-- plot is the middle of it, so growing never moves a block.
--
-- *Calls*: every number here (block size, plot sizes, caps, prices).

local Rules = {}

Rules.CELL = 4 -- studs across a block: a player is a block and a half tall
Rules.MAX = 40 -- cells across the biggest plot
Rules.HEIGHT = 40 -- cells up
Rules.ORIGIN = Vector3.new(0, 0, 6000) -- the field's middle; its cells' floor is at this height
Rules.FIELD = 2000 -- studs across the field
Rules.COLUMNS = 4 -- plots in a row
Rules.PATH = 16 -- studs between two plots at their biggest

-- Plot sizes, bought with gold in order: cells across, the blocks it holds
-- (so a phone can still draw a server full of them) and its price. Prices
-- follow what a slab pays on the climb (Config.COIN_*: 160 at 1 in 1K,
-- 2.5K at 1 in 1M, 40K at 1 in 1B, 630K at 1 in 1T): each size is roughly
-- a few hundred slabs of the stretch it is meant for.
Rules.SIZES = {
	{ side = 12, blocks = 600, price = 0 },
	{ side = 16, blocks = 1000, price = 10e3 },
	{ side = 20, blocks = 1400, price = 100e3 },
	{ side = 24, blocks = 1900, price = 750e3 },
	{ side = 28, blocks = 2400, price = 5e6 },
	{ side = 32, blocks = 3000, price = 40e6 },
	{ side = 36, blocks = 3600, price = 300e6 },
	{ side = 40, blocks = 4500, price = 2.5e9 },
}

Rules.REACH = 44 -- studs from your character to a cell you work on
Rules.SLACK = 12 -- more the server allows, for lag
Rules.BATCH = 25 -- cells one request may touch (the Grand Wand's 5 x 5)
Rules.BAR = 8 -- hotbar slots after the hammer
Rules.CRAFT_MAX = 50 -- of a recipe at once

-- The painter's plain colours, by the id a painted cell keeps ("#" first,
-- so no material or item can share one).
Rules.DYES = {
	{ id = "#white", name = "White", color = "#F4F1EA" },
	{ id = "#silver", name = "Silver", color = "#B4B8BF" },
	{ id = "#grey", name = "Grey", color = "#6A6E78" },
	{ id = "#black", name = "Black", color = "#2B2A31" },
	{ id = "#brown", name = "Brown", color = "#7A4E2E" },
	{ id = "#red", name = "Red", color = "#C93B3B" },
	{ id = "#orange", name = "Orange", color = "#E8842C" },
	{ id = "#yellow", name = "Yellow", color = "#F2C935" },
	{ id = "#lime", name = "Lime", color = "#8CC63E" },
	{ id = "#green", name = "Green", color = "#3E8E41" },
	{ id = "#teal", name = "Teal", color = "#2C9C95" },
	{ id = "#sky", name = "Sky", color = "#5DB9EE" },
	{ id = "#blue", name = "Blue", color = "#3558C8" },
	{ id = "#purple", name = "Purple", color = "#7E45C0" },
	{ id = "#pink", name = "Pink", color = "#EE83B4" },
	{ id = "#cream", name = "Cream", color = "#EFDDB0" },
} :: { { id: string, name: string, color: string } }

Rules.DYE_BY_ID = {} :: { [string]: { id: string, name: string, color: string } }
for _, dye in Rules.DYES do
	Rules.DYE_BY_ID[dye.id] = dye
end

-- The middle of plot `slot`'s floor.
function Rules.centre(slot: number): Vector3
	local pitch = Rules.MAX * Rules.CELL + Rules.PATH
	local column = (slot - 1) % Rules.COLUMNS
	local row = (slot - 1) // Rules.COLUMNS
	-- rows fill from the middle out: 0, 1, -1, 2, -2...
	local out = if row % 2 == 1 then (row + 1) // 2 else -(row // 2)
	return Rules.ORIGIN + Vector3.new((column - (Rules.COLUMNS - 1) / 2) * pitch, 0, out * pitch)
end

-- How many plots fit on the field.
function Rules.slots(): number
	local pitch = Rules.MAX * Rules.CELL + Rules.PATH
	return Rules.COLUMNS * math.floor(Rules.FIELD / pitch)
end

function Rules.size(level: number): { side: number, blocks: number, price: number }
	return Rules.SIZES[math.clamp(math.floor(level), 1, #Rules.SIZES)]
end

return Rules
