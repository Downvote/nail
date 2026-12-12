--!strict
-- Where each icon sits in the icon atlas (written by tools/icons/icons.cjs;
-- edit through it). `base` and `accent` are cell indices in a grid of
-- 10 x 10 cells of 102 px; the accent cell, if any, is drawn over the
-- base in the icon's accent colour. A fixed icon keeps its own colours.
-- The image is Shared.TextureIds.IconAtlas; without it the vector icons
-- (IconData) are drawn instead.

export type Entry = { base: number, accent: number?, fixed: boolean? }

local IconAtlas = {
	CELL = 102,
	COLUMNS = 10,
	-- the cells hold the 24-unit icon in 28 units: drawn this much bigger
	SCALE = 28 / 24,
	icons = {
		coin = { base = 0, fixed = true },
		hammer = { base = 1, accent = 2 },
		hammers = { base = 3, accent = 4 },
		profile = { base = 5 },
		train = { base = 6, accent = 7 },
		power = { base = 8 },
		impact = { base = 9, accent = 10 },
		target = { base = 11, accent = 12 },
		star = { base = 13 },
		bolt = { base = 14 },
		shield = { base = 15, accent = 16 },
		chest = { base = 17, accent = 18 },
		lock = { base = 19, accent = 20 },
		check = { base = 21 },
		close = { base = 22 },
		ruler = { base = 23 },
		nail = { base = 24, accent = 25 },
		flag = { base = 26, accent = 27 },
		search = { base = 28, accent = 29 },
		tap = { base = 30 },
		back = { base = 31 },
		next = { base = 32 },
		down = { base = 33 },
		plus = { base = 34 },
		play = { base = 35 },
		stop = { base = 36 },
		pause = { base = 37 },
		sparkle = { base = 38, accent = 39 },
		mouse = { base = 40, accent = 41 },
		home = { base = 42, accent = 43 },
		bars = { base = 44 },
		clover = { base = 45, accent = 46 },
		clock = { base = 47, accent = 48 },
		grid = { base = 49 },
		block = { base = 50, accent = 51 },
		cube = { base = 52, accent = 53 },
		cubes = { base = 54, accent = 55 },
		arrowdown = { base = 56 },
		material = { base = 57, accent = 58 },
	} :: { [string]: Entry },
}

return IconAtlas
