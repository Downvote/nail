--!strict
-- Where each icon sits in the icon atlas (written by tools/icons/icons.cjs;
-- edit through it): a 1024 x 1024 image of square cells, each a rect
-- { x, y, size } in pixels. A drawn glyph (`glyph`) has a base cell and,
-- for a second colour, an accent cell drawn over it in the icon's accent
-- colour; its cell holds the 24-unit icon in 28 units, so it is drawn
-- GLYPH_SCALE bigger. The rest are icons cut out of the UI references.
-- A fixed icon keeps its own colours; the others are tinted.
-- The image is Shared.TextureIds.IconAtlas; without it the vector icons
-- (IconData) are drawn instead, a cut-out icon its `fallback` vector in
-- `color` and `accentColor` (hex).

export type Rect = { x: number, y: number, size: number }
export type Entry = {
	base: Rect,
	accent: Rect?,
	fixed: boolean?,
	glyph: boolean?,
	fallback: string?,
	color: string?,
	accentColor: string?,
}

local IconAtlas = {
	SIZE = 1024,
	GLYPH_SCALE = 28 / 24,
	icons = {
		hammer = {
			base = { x = 130, y = 0, size = 112 },
			accent = { x = 244, y = 0, size = 112 },
			glyph = true,
		},
		nail = {
			base = { x = 358, y = 0, size = 112 },
			accent = { x = 472, y = 0, size = 112 },
			glyph = true,
		},
		profile = {
			base = { x = 586, y = 0, size = 112 },
			accent = { x = 700, y = 0, size = 112 },
			glyph = true,
		},
		clover = {
			base = { x = 814, y = 0, size = 112 },
			accent = { x = 0, y = 130, size = 112 },
			glyph = true,
		},
		cubes = {
			base = { x = 114, y = 130, size = 112 },
			accent = { x = 228, y = 130, size = 112 },
			glyph = true,
		},
		anvil = {
			base = { x = 342, y = 130, size = 112 },
			accent = { x = 456, y = 130, size = 112 },
			glyph = true,
		},
		partHead = {
			base = { x = 570, y = 130, size = 112 },
			accent = { x = 684, y = 130, size = 112 },
			glyph = true,
		},
		partHandle = {
			base = { x = 798, y = 130, size = 112 },
			accent = { x = 912, y = 130, size = 112 },
			glyph = true,
		},
		partSocket = {
			base = { x = 0, y = 244, size = 112 },
			accent = { x = 114, y = 244, size = 112 },
			glyph = true,
		},
		crosshair = {
			base = { x = 228, y = 244, size = 112 },
			accent = { x = 342, y = 244, size = 112 },
			glyph = true,
		},
		spark4 = {
			base = { x = 456, y = 244, size = 112 },
			accent = { x = 570, y = 244, size = 112 },
			glyph = true,
		},
		star = {
			base = { x = 684, y = 244, size = 112 },
			accent = { x = 798, y = 244, size = 112 },
			glyph = true,
		},
		lock = {
			base = { x = 912, y = 244, size = 112 },
			accent = { x = 0, y = 358, size = 112 },
			glyph = true,
		},
		close = {
			base = { x = 114, y = 358, size = 112 },
			accent = { x = 228, y = 358, size = 112 },
			glyph = true,
		},
		back = {
			base = { x = 342, y = 358, size = 112 },
			accent = { x = 456, y = 358, size = 112 },
			glyph = true,
		},
		down = {
			base = { x = 570, y = 358, size = 112 },
			accent = { x = 684, y = 358, size = 112 },
			glyph = true,
		},
		plus = {
			base = { x = 798, y = 358, size = 112 },
			accent = { x = 912, y = 358, size = 112 },
			glyph = true,
		},
		arrowBack = {
			base = { x = 0, y = 472, size = 112 },
			accent = { x = 114, y = 472, size = 112 },
			glyph = true,
		},
		mouse = {
			base = { x = 228, y = 472, size = 112 },
			accent = { x = 342, y = 472, size = 112 },
			glyph = true,
		},
		tap = {
			base = { x = 456, y = 472, size = 112 },
			accent = { x = 570, y = 472, size = 112 },
			glyph = true,
		},
		flag = {
			base = { x = 684, y = 472, size = 112 },
			accent = { x = 798, y = 472, size = 112 },
			glyph = true,
		},
		home = {
			base = { x = 912, y = 472, size = 112 },
			accent = { x = 0, y = 586, size = 112 },
			glyph = true,
		},
		impact = {
			base = { x = 114, y = 586, size = 112 },
			accent = { x = 228, y = 586, size = 112 },
			glyph = true,
		},
		target = {
			base = { x = 342, y = 586, size = 112 },
			accent = { x = 456, y = 586, size = 112 },
			glyph = true,
		},
		sparkle = {
			base = { x = 570, y = 586, size = 112 },
			accent = { x = 684, y = 586, size = 112 },
			glyph = true,
		},
		layers = {
			base = { x = 798, y = 586, size = 112 },
			accent = { x = 912, y = 586, size = 112 },
			glyph = true,
		},
		sprig = {
			base = { x = 0, y = 700, size = 112 },
			accent = { x = 114, y = 700, size = 112 },
			glyph = true,
		},
		potion = {
			base = { x = 228, y = 700, size = 112 },
			accent = { x = 342, y = 700, size = 112 },
			glyph = true,
		},
		stall = {
			base = { x = 456, y = 700, size = 112 },
			accent = { x = 570, y = 700, size = 112 },
			glyph = true,
		},
		wheel = {
			base = { x = 684, y = 700, size = 112 },
			accent = { x = 798, y = 700, size = 112 },
			glyph = true,
		},
		podium = {
			base = { x = 912, y = 700, size = 112 },
			accent = { x = 0, y = 814, size = 112 },
			glyph = true,
		},
		search = {
			base = { x = 114, y = 814, size = 112 },
			accent = { x = 228, y = 814, size = 112 },
			glyph = true,
		},
		arrowDown = {
			base = { x = 342, y = 814, size = 112 },
			fixed = true,
			fallback = "arrowdown",
			color = "#F5B93F",
			accentColor = "#F5B93F",
		},
		badgeProfile = {
			base = { x = 456, y = 814, size = 112 },
			fixed = true,
			fallback = "profile",
			color = "#FFE2A0",
			accentColor = "#F5B93F",
		},
		checkGreen = {
			base = { x = 0, y = 928, size = 80 },
			fixed = true,
			fallback = "check",
			color = "#6CCB3A",
			accentColor = "#6CCB3A",
		},
		chestGold = {
			base = { x = 570, y = 814, size = 112 },
			fixed = true,
			fallback = "chest",
			color = "#FFE2A0",
			accentColor = "#F0AC4C",
		},
		coin = { base = { x = 0, y = 0, size = 128 }, fixed = true, fallback = "coin" },
		hammerFind = { base = { x = 82, y = 928, size = 80 }, fallback = "hammer" },
		hammerGold = {
			base = { x = 684, y = 814, size = 112 },
			fixed = true,
			fallback = "hammer",
			color = "#FFE2A0",
			accentColor = "#F5B93F",
		},
		sparkleGold = {
			base = { x = 798, y = 814, size = 112 },
			fixed = true,
			fallback = "sparkle",
			color = "#F5C93F",
			accentColor = "#FFF0A0",
		},
		starBig = {
			base = { x = 912, y = 814, size = 112 },
			fixed = true,
			fallback = "star",
			color = "#F5B93F",
			accentColor = "#F5B93F",
		},
	} :: { [string]: Entry },
}

return IconAtlas
