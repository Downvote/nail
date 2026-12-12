--!strict
-- The plaza players walk round outside their workshops, laid out after the
-- user's reference: a stone square raised on retaining walls, a golden
-- hammer on a stepped plinth in a paved ring at its middle, six workshop
-- stalls (three a side) with red tiled roofs, name boards, forges, anvils
-- and a plank with a nail, lamps, benches, flower beds and banners, a
-- gate to the north, steps down to a meadow to the south, and cliffs with
-- waterfalls and blocky green and blossom trees all round.
--
-- Pure data: every piece is a box, ball, cylinder or wedge in plaza space
-- (the square's middle at ground level; +Z runs south toward the steps,
-- -Z north to the gate). Server.Systems.Plaza builds them at ORIGIN.
-- As in the courtyard, no two pieces overlap: they meet face to face
-- (tests/specs/PlazaLayout.spec checks), and only round things glow.

local PlazaLayout = {}

-- Far behind the benches, whose cameras look toward -Z.
PlazaLayout.ORIGIN = Vector3.new(0, 0, 900)
-- Benches 1 to STALLS each have a stall here (Station i <-> stall i).
PlazaLayout.STALLS = 6

export type Shape = "box" | "ball" | "cylinder" | "wedge"
export type Look = {
	material: string, -- an Enum.Material name
	color: string,
	transparency: number?,
	reflectance: number?,
}
export type Light = { range: number, brightness: number, color: string }
export type Piece = {
	name: string,
	group: string, -- the model it goes in
	shape: Shape,
	look: string, -- a key of LOOKS
	size: Vector3, -- a cylinder's length is X; a wedge rises along Y, sloping toward -Z
	cf: CFrame,
	solid: boolean, -- players collide with it
	small: boolean, -- too small to be worth a shadow
	hidden: boolean, -- invisible (a prompt's carrier)
	light: Light?,
	-- "sign:<stall>" (the owner's name board), "door:<stall>" (the prompt),
	-- "embers" (a forge's sparks), "foam" (a waterfall's spray)
	tag: string?,
}
export type Stall = {
	frame: CFrame, -- floor centre; -Z faces the square
	arrive: CFrame, -- where its owner stands on coming out, facing the square
}
export type Layout = { pieces: { Piece }, stalls: { Stall }, entrance: CFrame }

PlazaLayout.LOOKS = {
	paving = { material = "Cobblestone", color = "#A2979D" },
	retaining = { material = "Slate", color = "#837B80" },
	ring = { material = "Slate", color = "#C7BEC2" },
	road = { material = "Pavement", color = "#B5ABAF" },
	stallFloor = { material = "Slate", color = "#C99486" },
	wallStone = { material = "Slate", color = "#958D92" },
	plinth = { material = "Slate", color = "#ADA4A9" },
	darkStone = { material = "Slate", color = "#6C6469" },
	brick = { material = "Brick", color = "#A25E4B" },
	timber = { material = "Wood", color = "#8A5A34" },
	darkTimber = { material = "Wood", color = "#5E3E26" },
	plank = { material = "WoodPlanks", color = "#E0A44A" },
	plankLight = { material = "WoodPlanks", color = "#ECB862" },
	roof = { material = "RoofShingles", color = "#B9473A" },
	ridge = { material = "Brick", color = "#8D3329" },
	signBoard = { material = "Wood", color = "#4A3326" },
	gold = { material = "Metal", color = "#F0B63C", reflectance = 0.18 },
	iron = { material = "Metal", color = "#3C3537" },
	banner = { material = "Fabric", color = "#B9302D" },
	bannerTrim = { material = "Fabric", color = "#E9B84A" },
	emblem = { material = "Fabric", color = "#F5EEE4" },
	grass = { material = "Grass", color = "#6DAA45" },
	soil = { material = "Ground", color = "#5B3E2B" },
	bush = { material = "Grass", color = "#4F9A36" },
	leaves = { material = "Grass", color = "#62AE3C" },
	leavesDark = { material = "Grass", color = "#4C9433" },
	blossom = { material = "Grass", color = "#F2A6C9" },
	blossomLight = { material = "Grass", color = "#F8C4DC" },
	trunk = { material = "Wood", color = "#6B4A2E" },
	rock = { material = "Slate", color = "#8A8288" },
	rockDark = { material = "Slate", color = "#746D72" },
	water = { material = "SmoothPlastic", color = "#78C8F0", transparency = 0.2, reflectance = 0.1 },
	flowerRed = { material = "SmoothPlastic", color = "#E5475B" },
	flowerYellow = { material = "SmoothPlastic", color = "#F6D24A" },
	flowerWhite = { material = "SmoothPlastic", color = "#F7F2EA" },
	flowerPink = { material = "SmoothPlastic", color = "#F39AC2" },
	crate = { material = "WoodPlanks", color = "#9A6B3E" },
	-- the only glowing looks, and only ever on balls
	lamp = { material = "Neon", color = "#FFD9A0" },
	stud = { material = "Neon", color = "#FFD27A" },
	ember = { material = "Neon", color = "#FF8A2A" },
	hidden = { material = "SmoothPlastic", color = "#FFFFFF", transparency = 1 },
} :: { [string]: Look }

local V = Vector3.new
local AXIS_Y = CFrame.Angles(0, 0, math.pi / 2) -- a cylinder standing upright

local LAMP_LIGHT: Light = { range = 20, brightness = 1.3, color = "#FFC27A" }
local FLOWERS = { "flowerRed", "flowerYellow", "flowerWhite", "flowerPink" }

---------------------------------------------------------------------------
-- Pieces
---------------------------------------------------------------------------
local pieces: { Piece } = {}
local group = "Ground"

local function add(name: string, shape: Shape, look: string, size: Vector3, cf: CFrame): Piece
	local piece: Piece = {
		name = name,
		group = group,
		shape = shape,
		look = look,
		size = size,
		cf = cf,
		solid = true,
		small = false,
		hidden = false,
	}
	table.insert(pieces, piece)
	return piece
end

-- The block between corners `lo` and `hi` of frame `f` (turned by quarter
-- turns only, so it stays square to the world).
local function box(name: string, look: string, f: CFrame, lo: Vector3, hi: Vector3): Piece
	return add(name, "box", look, hi - lo, f * CFrame.new((lo + hi) / 2))
end

-- Small dressing: walked through, and casting no shadow.
local function trim(name: string, look: string, f: CFrame, lo: Vector3, hi: Vector3): Piece
	local piece = box(name, look, f, lo, hi)
	piece.solid = false
	piece.small = true
	return piece
end

local function ball(name: string, look: string, f: CFrame, centre: Vector3, diameter: number): Piece
	local piece = add(name, "ball", look, V(diameter, diameter, diameter), f * CFrame.new(centre))
	piece.solid = false
	piece.small = true
	return piece
end

-- An upright cylinder at (x, z) of `f`, from height y0 to y1.
local function post(
	name: string,
	look: string,
	f: CFrame,
	x: number,
	z: number,
	y0: number,
	y1: number,
	diameter: number
): Piece
	return add(
		name,
		"cylinder",
		look,
		V(y1 - y0, diameter, diameter),
		f * CFrame.new(x, (y0 + y1) / 2, z) * AXIS_Y
	)
end

-- A right-angled triangular prism `thickness` across, its right angle at
-- `a` and its legs running to `b` (level) and `c` (up), all in `f`.
local function wedge(
	name: string,
	look: string,
	f: CFrame,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	thickness: number
): Piece
	local up = (c - a).Unit
	local back = (a - b).Unit
	return add(
		name,
		"wedge",
		look,
		V(thickness, (c - a).Magnitude, (a - b).Magnitude),
		f * CFrame.fromMatrix((b + c) / 2, up:Cross(back), up, back)
	)
end

---------------------------------------------------------------------------
-- Furniture
---------------------------------------------------------------------------
-- A lamp post standing at (x, y0, z): a stone foot, an iron pole and a
-- lantern whose round glass glows.
local function lamp(x: number, y0: number, z: number)
	local f = CFrame.new(x, y0, z)
	box("LampFoot", "darkStone", f, V(-0.7, 0, -0.7), V(0.7, 0.8, 0.7))
	post("LampPole", "iron", f, 0, 0, 0.8, 8.8, 0.5)
	trim("LampPlate", "iron", f, V(-0.8, 8.8, -0.8), V(0.8, 9.1, 0.8))
	local glass = ball("LampGlass", "lamp", f, V(0, 9.7, 0), 1.2)
	glass.light = LAMP_LIGHT
	for _, corner in { V(-1, 0, -1), V(1, 0, -1), V(-1, 0, 1), V(1, 0, 1) } do
		local c = corner * 0.7
		trim(
			"LampBar",
			"iron",
			f,
			V(c.X - 0.075, 9.1, c.Z - 0.075),
			V(c.X + 0.075, 10.3, c.Z + 0.075)
		)
	end
	trim("LampCap", "iron", f, V(-0.9, 10.3, -0.9), V(0.9, 10.6, 0.9))
	ball("LampFinial", "iron", f, V(0, 10.8, 0), 0.4)
end

-- A park bench in frame `f` (on the ground at its origin, facing -Z).
local function bench(f: CFrame)
	box("BenchSeat", "timber", f, V(-3, 1.4, -0.9), V(3, 1.8, 0.9))
	box("BenchLeg", "darkTimber", f, V(-2.7, 0, -0.7), V(-2.1, 1.4, 0.7))
	box("BenchLeg", "darkTimber", f, V(2.1, 0, -0.7), V(2.7, 1.4, 0.7))
	box("BenchPost", "darkTimber", f, V(-2.7, 0, 0.9), V(-2.2, 3.6, 1.3))
	box("BenchPost", "darkTimber", f, V(2.2, 0, 0.9), V(2.7, 3.6, 1.3))
	box("BenchBack", "timber", f, V(-3, 2.2, 1.3), V(3, 2.6, 1.6))
	box("BenchBack", "timber", f, V(-3, 3.0, 1.3), V(3, 3.4, 1.6))
end

-- A blocky tree standing at (x, y0, z): a square trunk under three tiers
-- of leaves, green or blossom pink.
local function tree(x: number, y0: number, z: number, blossom: boolean, tall: number?)
	local f = CFrame.new(x, y0, z)
	local h = tall or 5
	local main = if blossom then "blossom" else "leaves"
	local top = if blossom then "blossomLight" else "leavesDark"
	box("Trunk", "trunk", f, V(-1, 0, -1), V(1, h, 1))
	local w = if blossom then 4.5 else 4
	local leaves = {
		box("Leaves", main, f, V(-w, h, -w), V(w, h + 4, w)),
		box("Leaves", main, f, V(-w + 1, h + 4, -w + 1), V(w - 1, h + 7, w - 1)),
		box("Leaves", top, f, V(-1.6, h + 7, -1.6), V(1.6, h + 9, 1.6)),
	}
	for _, piece in leaves do
		piece.solid = false
	end
end

-- A flower bush: a little cube of leaves with a round bloom on it.
local function bush(f: CFrame, x: number, y0: number, z: number, k: number)
	trim("Bush", "bush", f, V(x - 0.7, y0, z - 0.7), V(x + 0.7, y0 + 0.8, z + 0.7))
	ball("Bloom", FLOWERS[(k - 1) % #FLOWERS + 1], f, V(x, y0 + 1.1, z), 0.6)
end

-- A banner `w` wide hanging with its top at `top` from a face at depth z
-- (the cloth runs from z to z + dz): red cloth, a gold tail, and a white
-- hammer on the side it faces.
local function banner(f: CFrame, x0: number, x1: number, top: number, z: number, dz: number)
	local z0, z1 = math.min(z, z + dz), math.max(z, z + dz)
	local h = (x1 - x0) * 1.6
	trim("Banner", "banner", f, V(x0, top - h, z0), V(x1, top, z1))
	trim("BannerTail", "bannerTrim", f, V(x0, top - h - 0.6, z0), V(x1, top - h, z1))
	local mid = (x0 + x1) / 2
	local w = (x1 - x0) * 0.25
	local face = if dz > 0 then z1 else z0
	local out = if dz > 0 then 0.05 else -0.05
	local e0, e1 = math.min(face, face + out), math.max(face, face + out)
	trim("Emblem", "emblem", f, V(mid - w, top - h * 0.38, e0), V(mid + w, top - h * 0.26, e1))
	trim(
		"Emblem",
		"emblem",
		f,
		V(mid - 0.15, top - h * 0.75, e0),
		V(mid + 0.15, top - h * 0.38, e1)
	)
end

---------------------------------------------------------------------------
-- The square
---------------------------------------------------------------------------
local ROOT = CFrame.identity
local DISC = 36 -- the paved ring round the plinth
local RING_TOP = 0.2

local function ground()
	group = "Ground"
	box("Meadow", "grass", ROOT, V(-170, -12, -190), V(170, -8, 230))
	box("Platform", "retaining", ROOT, V(-84, -8, -100), V(84, -0.2, 84))
	box("Paving", "paving", ROOT, V(-84, -0.2, -100), V(84, 0, 84))
	-- the ring, and the road through it from the gate to the steps
	post("Ring", "ring", ROOT, 0, 0, 0, RING_TOP, DISC * 2)
	box("Road", "road", ROOT, V(-6, 0, -98.2), V(6, RING_TOP, -DISC))
	box("Road", "road", ROOT, V(-6, 0, DISC), V(6, RING_TOP, 84))
	-- little round lights round the ring and along the road
	for k = 0, 39 do
		local a = (k + 0.5) / 40 * math.pi * 2
		local x, z = math.cos(a) * (DISC - 0.6), math.sin(a) * (DISC - 0.6)
		if math.abs(x) > 7.5 then
			ball("Stud", "stud", ROOT, V(x, RING_TOP + 0.25, z), 0.5)
		end
	end
	for _, side in { -1, 1 } do
		for z = -92, -42, 6 do
			ball("Stud", "stud", ROOT, V(side * 6.5, 0.25, z), 0.5)
		end
		for z = 42, 78, 6 do
			ball("Stud", "stud", ROOT, V(side * 6.5, 0.25, z), 0.5)
		end
	end
end

local function monument()
	group = "Monument"
	local y = RING_TOP
	for _, half in { 13, 10, 7 } do
		box("Step", "plinth", ROOT, V(-half, y, -half), V(half, y + 1.2, half))
		y += 1.2
	end
	box("PedestalFoot", "darkStone", ROOT, V(-3.5, y, -3.5), V(3.5, y + 1, 3.5))
	box("Pedestal", "darkStone", ROOT, V(-3, y + 1, -3), V(3, y + 4.4, 3))
	box("PedestalCap", "gold", ROOT, V(-3.5, y + 4.4, -3.5), V(3.5, y + 5.2, 3.5))
	-- the golden hammer, standing on its grip
	local g = y + 5.2
	post("Pommel", "gold", ROOT, 0, 0, g, g + 0.8, 2.2)
	post("Handle", "gold", ROOT, 0, 0, g + 0.8, g + 10.6, 1.6)
	post("Collar", "gold", ROOT, 0, 0, g + 10.6, g + 11.2, 2.2)
	local h = g + 11.2
	box("Head", "gold", ROOT, V(-3, h, -2.2), V(3, h + 4.4, 2.2))
	box("HeadEnd", "gold", ROOT, V(-5.4, h - 0.3, -2.5), V(-3, h + 4.7, 2.5))
	box("HeadEnd", "gold", ROOT, V(3, h - 0.3, -2.5), V(5.4, h + 4.7, 2.5))
	box("Face", "gold", ROOT, V(-5.8, h + 0.1, -2.1), V(-5.4, h + 4.3, 2.1))
	box("Face", "gold", ROOT, V(5.4, h + 0.1, -2.1), V(5.8, h + 4.3, 2.1))

	-- banners either side, flower beds on the diagonals, benches facing in
	for _, side in { -1, 1 } do
		local x = side * 17
		post("BannerPole", "darkTimber", ROOT, x, 0, RING_TOP, RING_TOP + 12, 0.5)
		ball("PoleTop", "gold", ROOT, V(x, RING_TOP + 12.4, 0), 0.8)
		local inner, outer = x + side * 0.25, x + side * 3.5
		trim(
			"BannerBar",
			"darkTimber",
			ROOT,
			V(math.min(inner, outer), 11.2, -0.15),
			V(math.max(inner, outer), 11.5, 0.15)
		)
		local b0, b1 =
			math.min(x + side * 0.5, x + side * 3.3), math.max(x + side * 0.5, x + side * 3.3)
		trim("Banner", "banner", ROOT, V(b0, 6.7, -0.1), V(b1, 11.2, 0.1))
		trim("BannerTail", "bannerTrim", ROOT, V(b0, 6.1, -0.1), V(b1, 6.7, 0.1))
		local mid = (b0 + b1) / 2
		for _, face in { -1, 1 } do
			local e0, e1 = math.min(face * 0.1, face * 0.15), math.max(face * 0.1, face * 0.15)
			trim("Emblem", "emblem", ROOT, V(mid - 0.7, 9.6, e0), V(mid + 0.7, 10.2, e1))
			trim("Emblem", "emblem", ROOT, V(mid - 0.15, 7.6, e0), V(mid + 0.15, 9.6, e1))
		end

		for _, sz in { -1, 1 } do
			local cx, cz = side * 17, sz * 12
			box(
				"Planter",
				"timber",
				ROOT,
				V(cx - 3, RING_TOP, cz - 3),
				V(cx + 3, RING_TOP + 1.2, cz + 3)
			)
			trim(
				"Soil",
				"soil",
				ROOT,
				V(cx - 2.7, RING_TOP + 1.2, cz - 2.7),
				V(cx + 2.7, RING_TOP + 1.4, cz + 2.7)
			)
			local k = 0
			for i = -1, 1 do
				for j = -1, 1 do
					k += 1
					bush(
						ROOT,
						cx + i * 1.7,
						RING_TOP + 1.4,
						cz + j * 1.7,
						k + (if side > 0 then 1 else 0)
					)
				end
			end
			-- a bench on the ring facing the plinth
			local at = V(side * 25, RING_TOP, sz * 6)
			bench(CFrame.lookAt(at, at - V(side, 0, 0)))
		end
	end
	-- lamps round the ring, clear of the road
	for _, deg in { 30, 60, 120, 150, 210, 240, 300, 330 } do
		local a = math.rad(deg)
		lamp(math.cos(a) * 32.5, RING_TOP, math.sin(a) * 32.5)
	end
	for _, z in { -50, -75, 48, 72 } do
		lamp(-8.5, 0, z)
		lamp(8.5, 0, z)
	end
end

---------------------------------------------------------------------------
-- Stalls
---------------------------------------------------------------------------
-- A workshop stall, 26 across and 20 deep, its floor centre at f's origin
-- and its open front facing -Z: stone back and side walls, timber posts
-- and beams, a red tiled roof, its owner's name board over the way in, a
-- forge with round embers, an anvil, a plank with a nail in it, a big
-- hammer against the wall, crates, a barrel, a banner, a shelf and a lamp.
local function stall(index: number, f: CFrame)
	group = `Stall{index}`
	box("Floor", "stallFloor", f, V(-13, 0, -10), V(13, 0.6, 10))
	box("BackWall", "wallStone", f, V(-13, 0.6, 8.8), V(13, 9.6, 10))
	for _, s in { -1, 1 } do
		local x0, x1 = math.min(s * 12, s * 13), math.max(s * 12, s * 13)
		box("SideWall", "wallStone", f, V(x0, 0.6, -10), V(x1, 3.6, 8.8))
		box("Post", "timber", f, V(x0, 3.6, -10), V(x1, 9.6, -9))
		box("Post", "timber", f, V(x0, 3.6, -0.5), V(x1, 9.6, 0.5))
		box("SideBeam", "timber", f, V(x0, 9.6, -9), V(x1, 10.4, 8.8))
	end
	box("FrontBeam", "timber", f, V(-13, 9.6, -10), V(13, 10.4, -9))
	box("BackBeam", "timber", f, V(-13, 9.6, 8.8), V(13, 10.4, 10))
	-- the roof: two slopes meeting at a ridge over the middle
	wedge("Roof", "roof", f, V(0, 10.4, 0), V(0, 10.4, -11.5), V(0, 15, 0), 28)
	wedge("Roof", "roof", f, V(0, 10.4, 0), V(0, 10.4, 11.5), V(0, 15, 0), 28)
	local ridge = add("Ridge", "cylinder", "ridge", V(28.4, 0.8, 0.8), f * CFrame.new(0, 15.4, 0))
	ridge.small = true
	-- the name board hangs from the front beam
	local sign = box("Sign", "signBoard", f, V(-4.5, 7.4, -10.3), V(4.5, 10.2, -10))
	sign.solid = false
	sign.tag = `sign:{index}`
	local door = box("Door", "hidden", f, V(-3.5, 0.6, -11), V(3.5, 6, -10))
	door.solid = false
	door.hidden = true
	door.tag = `door:{index}`
	-- a fence along the front, open in the middle
	for _, s in { -1, 1 } do
		local edges = { 12, 9.2, 6.4, 3.6 }
		local spans: { { number } } = {}
		for _, e in edges do
			local a, b = s * e, s * (e - 0.4)
			table.insert(spans, { math.min(a, b), math.max(a, b) })
			box("FencePost", "timber", f, V(math.min(a, b), 0.6, -10), V(math.max(a, b), 3.2, -9.6))
		end
		for i = 1, #spans - 1 do
			local p, q = spans[i], spans[i + 1]
			local x0 = math.min(p[2], q[2])
			local x1 = math.max(p[1], q[1])
			for _, y in { 1.5, 2.6 } do
				box("FenceRail", "timber", f, V(x0, y, -9.95), V(x1, y + 0.3, -9.65))
			end
		end
	end
	-- the forge in the back corner, its embers round and glowing
	box("Forge", "brick", f, V(-12, 0.6, 5.2), V(-7.5, 3.8, 8.8))
	trim("Hearth", "iron", f, V(-11.5, 3.8, 5.6), V(-8, 4.2, 8.4))
	local ember = ball("Ember", "ember", f, V(-10.6, 4.65, 7.0), 0.9)
	ember.light = { range = 16, brightness = 2, color = "#FF9A4A" }
	ember.tag = "embers"
	ball("Ember", "ember", f, V(-9.4, 4.6, 6.5), 0.8)
	ball("Ember", "ember", f, V(-9.6, 4.55, 7.8), 0.7)
	box("Hood", "brick", f, V(-12, 6.4, 5.6), V(-7.5, 7.6, 8.8))
	box("Chimney", "brick", f, V(-11, 7.6, 6.6), V(-8.5, 9.6, 8.8))
	-- the anvil on its stump
	post("Stump", "darkTimber", f, -8.5, 1.5, 0.6, 2.2, 1.8)
	box("Anvil", "iron", f, V(-9.8, 2.2, 1.0), V(-7.2, 3.1, 2.0))
	box("AnvilHorn", "iron", f, V(-7.2, 2.5, 1.2), V(-6.4, 3.0, 1.8))
	-- the plank and its nail, as on the bench
	box("Stack", "plank", f, V(-4, 0.6, -4), V(5, 1.8, 0))
	box("Stack", "plank", f, V(-3.5, 1.8, -3.7), V(4.5, 2.6, -0.3))
	box("Plank", "plankLight", f, V(-3, 2.6, -3.4), V(4, 3.2, -0.6))
	post("Nail", "iron", f, 0.5, -2, 3.2, 4.6, 0.36).small = true
	post("NailHead", "iron", f, 0.5, -2, 4.6, 4.85, 1.0).small = true
	-- a big hammer leaning on the back wall, its grip's rim on the floor
	local tilt = math.rad(20)
	local u = V(0, math.cos(tilt), math.sin(tilt))
	local r = 0.4
	local foot = V(8, 0.6 + r * math.sin(tilt), 5.065)
	local top = foot + u * 6.5
	local lean = CFrame.fromMatrix(Vector3.zero, V(1, 0, 0), u)
	add(
		"BigHandle",
		"cylinder",
		"timber",
		V(6.5, 0.8, 0.8),
		f * CFrame.new(foot + u * 3.25) * lean * AXIS_Y
	)
	add("BigHead", "box", "plank", V(3.4, 1.8, 1.8), f * CFrame.new(top + u * 0.9) * lean)
	-- crates and a barrel
	box("Crate", "crate", f, V(9, 0.6, -6), V(11, 2.6, -4))
	box("Crate", "crate", f, V(9.3, 2.6, -5.7), V(10.7, 4.0, -4.3))
	post("Barrel", "darkTimber", f, 10, 1, 0.6, 3.0, 1.8)
	-- on the back wall: a banner, a shelf of pots and a lamp
	banner(f, -1.5, 1.5, 8.5, 8.8, -0.2)
	trim("Shelf", "timber", f, V(3, 5, 8), V(7, 5.3, 8.8))
	for _, x in { 3.6, 4.8, 6.0 } do
		local pot = post("Pot", "brick", f, x, 8.4, 5.3, 6.3, 0.8)
		pot.solid = false
		pot.small = true
	end
	trim("LampBracket", "iron", f, V(-6.15, 7.2, 7.8), V(-5.85, 7.5, 8.8))
	local glow = ball("WallLamp", "lamp", f, V(-6, 6.8, 8.1), 0.8)
	glow.light = { range = 12, brightness = 1, color = "#FFC27A" }
end

local STALL_Z = { -56, 0, 56 }

local function stalls(): { Stall }
	local out: { Stall } = {}
	for row, z in STALL_Z do
		for _, side in { -1, 1 } do
			local index = (row - 1) * 2 + (if side < 0 then 1 else 2)
			local centre = V(side * 64, 0, z)
			local frame = CFrame.lookAt(centre, centre - V(side, 0, 0))
			stall(index, frame)
			out[index] = { frame = frame, arrive = frame * CFrame.new(0, 0, -17) }
		end
	end
	return out
end

---------------------------------------------------------------------------
-- Walls, gate, steps
---------------------------------------------------------------------------
local function walls()
	group = "Walls"
	-- low parapets round the sides and the south edge
	for _, s in { -1, 1 } do
		local x0, x1 = math.min(s * 83, s * 84), math.max(s * 83, s * 84)
		box("Parapet", "wallStone", ROOT, V(x0, 0, -97), V(x1, 3, 84))
		local a0, a1 = math.min(s * 11, s * 83), math.max(s * 11, s * 83)
		box("Parapet", "wallStone", ROOT, V(a0, 0, 83), V(a1, 3, 84))
		-- the north wall, crenellated
		local w0, w1 = math.min(s * 12, s * 84), math.max(s * 12, s * 84)
		box("NorthWall", "wallStone", ROOT, V(w0, 0, -100), V(w1, 12, -97))
		for c = 14, 82, 4 do
			box("Merlon", "wallStone", ROOT, V(s * c - 1, 12, -100), V(s * c + 1, 13.6, -97))
		end
		for _, c in { 30, 55 } do
			banner(ROOT, s * c - 1.5, s * c + 1.5, 11, -97, 0.2)
		end
		-- the gate's towers
		local t0, t1 = math.min(s * 7, s * 12), math.max(s * 7, s * 12)
		box("GateTower", "wallStone", ROOT, V(t0, 0, -100), V(t1, 15, -95))
		banner(ROOT, math.min(s * 8, s * 11), math.max(s * 8, s * 11), 12, -95, 0.2)
		-- the steps' pillars, with round lanterns on them
		local p0, p1 = math.min(s * 8, s * 11), math.max(s * 8, s * 11)
		box("Pillar", "wallStone", ROOT, V(p0, 0, 81), V(p1, 6, 84))
		trim("PillarCap", "darkStone", ROOT, V(p0 - 0.3, 6, 80.7), V(p1 + 0.3, 6.6, 84.3))
		local lantern = ball("Lantern", "lamp", ROOT, V(s * 9.5, 7.3, 82.5), 1.4)
		lantern.light = LAMP_LIGHT
		banner(ROOT, p0 + 0.2, p1 - 0.2, 5.6, 84, 0.2)
		box("StairWall", "wallStone", ROOT, V(p0, -8, 84), V(p1, 0, 98.4))
		lamp(s * 12.5, -8, 97)
	end
	box("Lintel", "wallStone", ROOT, V(-7, 12, -100), V(7, 15, -95))
	box("GateCap", "darkStone", ROOT, V(-13, 15, -100.5), V(13, 16, -94.5))
	wedge("GateRoof", "roof", ROOT, V(0, 16, -97.5), V(0, 16, -94), V(0, 19, -97.5), 28)
	wedge("GateRoof", "roof", ROOT, V(0, 16, -97.5), V(0, 16, -101), V(0, 19, -97.5), 28)
	add("GateRidge", "cylinder", "ridge", V(28.4, 0.8, 0.8), CFrame.new(0, 19.4, -97.5)).small =
		true
	for _, s in { -1, 1 } do
		local d0, d1 = math.min(0, s * 7), math.max(0, s * 7)
		box("GateDoor", "darkTimber", ROOT, V(d0, 0, -98.8), V(d1, 11.6, -98.2))
		for _, y in { 2.5, 8.5 } do
			trim("DoorBand", "iron", ROOT, V(d0 + 0.4, y, -98.2), V(d1 - 0.4, y + 0.5, -98.0))
		end
	end
	-- steps down to the meadow
	for k = 1, 9 do
		box("Step", "road", ROOT, V(-8, -8, 84 + 1.6 * (k - 1)), V(8, -0.8 * k, 84 + 1.6 * k))
	end
	box("Path", "soil", ROOT, V(-6, -8, 98.4), V(6, -7.8, 160))
end

---------------------------------------------------------------------------
-- Lawns, trees, cliffs and waterfalls
---------------------------------------------------------------------------
local function gardens()
	group = "Gardens"
	for _, s in { -1, 1 } do
		local function xs(a: number, b: number): (number, number)
			return math.min(s * a, s * b), math.max(s * a, s * b)
		end
		-- lawns in the north corners and between the stalls, with trees
		local n0, n1 = xs(20, 80)
		box("Lawn", "grass", ROOT, V(n0, 0, -94), V(n1, 0.2, -72))
		tree(s * 30, 0.2, -84, false)
		tree(s * 51, 0.2, -86, s > 0)
		tree(s * 72, 0.2, -82, false)
		local g0, g1 = xs(58, 80)
		for _, z in { -28, 28 } do
			box("Lawn", "grass", ROOT, V(g0, 0, z - 12), V(g1, 0.2, z + 12))
			tree(s * 69, 0.2, z, (z > 0) == (s > 0))
		end
		-- lamps between the stalls' fronts
		lamp(s * 50, 0, -28)
		lamp(s * 50, 0, 28)
		-- flower beds along the south parapet
		local f0, f1 = xs(14, 80)
		box("Lawn", "grass", ROOT, V(f0, 0, 72), V(f1, 0.2, 82))
		local k = 0
		for x = 17, 77, 3 do
			k += 1
			bush(ROOT, s * x, 0.2, 77, k)
		end

		-- trees round the platform, rising over its walls
		for _, z in { -80, -40, 0, 40, 75 } do
			tree(s * 92, -8, z, (z % 80 == 0) == (s > 0), 9)
		end
		-- the meadow south of the steps
		for _, spot in { { 22, 112 }, { 40, 130 }, { 62, 108 }, { 30, 155 }, { 75, 150 } } do
			tree(s * spot[1], -8, spot[2], spot[1] % 2 == (if s > 0 then 0 else 1))
		end

		-- cliffs east and west: two tiers of rock, grassed on top
		local c0, c1 = xs(100, 170)
		local u0, u1 = xs(118, 170)
		local l0, l1 = xs(100, 118)
		box("Cliff", "rock", ROOT, V(c0, -8, -190), V(c1, 22, 230))
		box("Cliff", "rockDark", ROOT, V(u0, 22, -190), V(u1, 40, 230))
		box("CliffGrass", "grass", ROOT, V(l0, 22, -190), V(l1, 23, 230))
		box("CliffGrass", "grass", ROOT, V(u0, 40, -190), V(u1, 41, 230))
		for _, z in { -110, -20, 60, 140 } do
			tree(s * 109, 23, z, z == -20 or z == 140)
		end
		for _, z in { -150, -60, 30, 120, 200 } do
			tree(s * 140, 41, z, z == 30)
		end
		-- a waterfall down each, into a pool
		local w0, w1 = xs(99.4, 100)
		box("Waterfall", "water", ROOT, V(w0, -8, -64), V(w1, 22, -54)).solid = false
		local p0, p1 = xs(90, 99.4)
		local pool = box("Pool", "water", ROOT, V(p0, -8, -66), V(p1, -7.6, -52))
		pool.solid = false
		pool.tag = "foam"
	end
	-- the cliffs north and south
	box("Cliff", "rock", ROOT, V(-100, -8, -190), V(100, 24, -130))
	box("Cliff", "rockDark", ROOT, V(-100, 24, -190), V(100, 42, -148))
	box("CliffGrass", "grass", ROOT, V(-100, 24, -148), V(100, 25, -130))
	box("CliffGrass", "grass", ROOT, V(-100, 42, -190), V(100, 43, -148))
	for _, x in { -80, -35, 0, 35, 80 } do
		tree(x, 25, -139, x == -35 or x == 80, 6)
	end
	for _, x in { -60, 20, 70 } do
		tree(x, 43, -170, x == 20, 6)
	end
	for _, s in { -1, 1 } do
		local w0, w1 = math.min(s * 52, s * 62), math.max(s * 52, s * 62)
		box("Waterfall", "water", ROOT, V(w0, -8, -130), V(w1, 24, -129.4)).solid = false
		local pool = box("Pool", "water", ROOT, V(w0 - 2, -8, -129.4), V(w1 + 2, -7.6, -118))
		pool.solid = false
		pool.tag = "foam"
	end
	box("Cliff", "rock", ROOT, V(-100, -8, 180), V(100, 14, 230))
	box("CliffGrass", "grass", ROOT, V(-100, 14, 180), V(100, 15, 230))
	for _, x in { -70, -25, 25, 70 } do
		tree(x, 15, 195, x == -25 or x == 70)
	end
end

---------------------------------------------------------------------------
local cached: Layout? = nil

-- Every piece, the stalls and the entrance (at the top of the steps), in
-- plaza space. Built once.
function PlazaLayout.build(): Layout
	if cached then
		return cached
	end
	table.clear(pieces)
	ground()
	monument()
	local stallList = stalls()
	walls()
	gardens()
	local at = V(0, RING_TOP, 76)
	local layout: Layout = {
		pieces = table.clone(pieces),
		stalls = stallList,
		entrance = CFrame.lookAt(at, V(0, RING_TOP, 0)),
	}
	cached = layout
	return layout
end

-- The stall index of a station named "Station<i>" (nil past the stalls).
function PlazaLayout.stallOf(stationName: string): number?
	local index = tonumber(string.match(stationName, "^Station(%d+)$"))
	return if index and index >= 1 and index <= PlazaLayout.STALLS then index else nil
end

return PlazaLayout
