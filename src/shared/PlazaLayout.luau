--!strict
-- The plaza players walk round outside their workshops, laid out after the
-- user's reference (tools/plaza/build.py, which writes Shared.PlazaData): a
-- wide cobbled square raised on a stone platform, a golden hammer statue on
-- a stepped plinth in a ring edged with glowing light tiles at its middle,
-- curved planters round it, twelve workshop stalls (two columns of three a
-- side) with red tiled roofs, name boards, forges, anvils, tool racks,
-- workbenches, shelves, crates and big hammers; slab walks and lanes between
-- them edged with lit stone curbs, lawn beds of hedges, trees and flowers,
-- benches, lamps and bunting; a gatehouse to the north and a valley beyond
-- it down to a lake under waterfalls; a ramp down to a blossom meadow with a
-- pond to the south; tiered cliffs with waterfalls, and mountains all round
-- that hide the outside and keep everyone in.
--
-- Its look is meshes: the ground, walls, stalls, gate and cliffs as one model
-- and the props as another, all wearing the plaza atlas cut from the user's
-- asset sheets (Shared.PlazaAsset; Server.Systems.PlazaAsset loads them). Here
-- is what the game builds from parts (Server.Systems.Plaza), in plaza space
-- (the ring's middle at ground level; +Z runs south toward the ramp, -Z north
-- to the gate), at ORIGIN:
--   what players walk on and bump into, shown in a plain look only until the
--     meshes that cover it load (`cover`: "env" the environment, "prop" the
--     props), and invisible walls round the edge;
--   the round lamps, studs and embers that glow, the flat light tiles laid
--     across the ring's band, and their lights;
--   the water: falls down faces, runs across tops and pools, which the game
--     dresses in sliding white streaks, flow lines and foam, and spray
--     where each fall lands;
--   each stall's name board and door prompt, and the forges' sparks and the
--     statue's twinkles.
-- No two shown pieces overlap: they meet face to face
-- (tests/specs/PlazaLayout.spec checks), and only round things and the
-- ring's flat light tiles glow.

local PlazaData = require(script.Parent.PlazaData)

local PlazaLayout = {}

-- Far behind the benches, whose cameras look toward -Z.
PlazaLayout.ORIGIN = Vector3.new(0, 0, 900)
-- Benches 1 to STALLS each have a stall here (Station i <-> stall i).
PlazaLayout.STALLS = 12

export type Shape = "box" | "ball" | "cylinder" | "wedge"
export type Cover = "env" | "prop"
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
	hidden: boolean, -- invisible (a wall round the edge, a prompt's or emitter's carrier)
	cover: Cover?, -- shown only until these meshes load
	light: Light?,
	-- "sign:<stall>" (the owner's name board), "door:<stall>" (the prompt),
	-- "embers" (a forge's sparks), "sparkles" (twinkles round the statue's
	-- head), "splash" (spray and mist where a fall lands, across the piece's
	-- X); water: "fall" (down a face), "run" (across a top), "pool", "foam"
	-- (a pool where a fall lands)
	tag: string?,
	-- water: the way a fall's face looks, or a run flows (level, unit)
	flow: Vector3?,
	-- a run made of many boxes (the ring's): studs before its flow lines
	-- repeat, and how far along them this box starts, so they run on unbroken
	tile: number?,
	phase: number?,
}
export type Stall = {
	frame: CFrame, -- floor centre; -Z faces the square
	arrive: CFrame, -- where its owner stands on coming out, facing the square
}
export type Layout = { pieces: { Piece }, stalls: { Stall }, entrance: CFrame }

-- What a piece looks like before the meshes covering it load, close to them.
PlazaLayout.LOOKS = {
	paving = { material = "Cobblestone", color = "#A2979D" },
	ring = { material = "Slate", color = "#C7BEC2" },
	road = { material = "Pavement", color = "#B5ABAF" },
	stallFloor = { material = "Slate", color = "#C99486" },
	wallStone = { material = "Slate", color = "#958D92" },
	plinth = { material = "Slate", color = "#ADA4A9" },
	rock = { material = "Slate", color = "#8F8695" },
	brick = { material = "Brick", color = "#A25E4B" },
	timber = { material = "Wood", color = "#8A5A34" },
	darkTimber = { material = "Wood", color = "#5E3E26" },
	plank = { material = "WoodPlanks", color = "#E0A44A" },
	crate = { material = "WoodPlanks", color = "#9A6B3E" },
	signBoard = { material = "Wood", color = "#4A3326" },
	iron = { material = "Metal", color = "#3C3537" },
	grass = { material = "Grass", color = "#6DAA45" },
	soil = { material = "Ground", color = "#5B3E2B" },
	trunk = { material = "Wood", color = "#6B4A2E" },
	water = {
		material = "SmoothPlastic",
		color = "#78C8F0",
		transparency = 0.25,
		reflectance = 0.1,
	},
	-- the only glowing looks: on balls, and lightTile on the ring's flat tiles
	lamp = { material = "Neon", color = "#FFD9A0" },
	lightTile = { material = "Neon", color = "#FFE2A6" },
	ember = { material = "Neon", color = "#FF8A2A" },
	violet = { material = "Neon", color = "#C9A0FF" },
	hidden = { material = "SmoothPlastic", color = "#FFFFFF", transparency = 1 },
} :: { [string]: Look }

local SHAPES: { [string]: Shape } =
	{ box = "box", ball = "ball", cylinder = "cylinder", wedge = "wedge" }
local COVERS: { [string]: Cover } = { env = "env", prop = "prop" }
-- each kind of water's part name
local WATER: { [string]: string } = { fall = "Waterfall", run = "Stream", pool = "Pool" }

-- A stream lying flat as a part turned so its Front face looks up and its
-- Y runs downstream: a texture on that face is upright toward the way the
-- water flows, as on any side face, so the game slides it downstream (a
-- texture on a Top face has no "up" to go by). `size` and `cf` are the
-- stream's box as built (level, `way` along X or Z).
local function streamFrame(size: Vector3, cf: CFrame, way: Vector3): (Vector3, CFrame)
	local down = Vector3.new(0, -1, 0)
	local right = way:Cross(down)
	local frame = CFrame.fromMatrix(cf.Position, right, way, down)
	-- The box may be turned (the ring's run water is), so ask which of its own
	-- sides the water runs along rather than which world axis.
	local alongX = math.abs(cf.RightVector:Dot(way)) > 0.5
	local across = if alongX then size.Z else size.X
	local along = if alongX then size.X else size.Z
	return Vector3.new(across, along, size.Y), frame
end
local CARRIER = Vector3.new(1, 0.2, 1) -- an emitter's invisible part

-- A part's name from its look: "wallStone" -> "WallStone".
local function nameOf(look: string): string
	return string.upper(string.sub(look, 1, 1)) .. string.sub(look, 2)
end

local cached: Layout? = nil

-- Every piece, the stalls and the entrance (at the top of the ramp), in
-- plaza space. Built once.
function PlazaLayout.build(): Layout
	if cached then
		return cached
	end
	local pieces: { Piece } = {}
	local function add(piece: Piece)
		table.insert(pieces, piece)
	end

	for _, c in PlazaData.colliders do
		local shape = SHAPES[c.shape]
		assert(shape, `PlazaData: a collider has no shape {c.shape}`)
		local hidden = c.look == "hidden"
		add({
			name = if hidden then "Edge" else nameOf(c.look),
			group = if hidden then "Edges" elseif c.cover == "prop" then "Props" else "Ground",
			shape = shape,
			look = c.look,
			size = c.size,
			cf = c.cf,
			solid = true,
			small = false,
			hidden = hidden,
			cover = if hidden then nil else COVERS[c.cover],
		})
	end
	for _, g in PlazaData.glows do
		local hidden = g.look == "hidden"
		add({
			name = if hidden then "Light" else "Glow",
			group = "Lights",
			shape = "ball",
			look = g.look,
			size = Vector3.one * g.d,
			cf = CFrame.new(g.at),
			solid = false,
			small = true,
			hidden = hidden,
			light = g.light,
		})
	end
	for _, t in PlazaData.tiles do
		add({
			name = "LightTile",
			group = "Lights",
			shape = "box",
			look = t.look,
			size = t.size,
			cf = t.cf,
			solid = false,
			small = true,
			hidden = false,
			light = t.light,
		})
	end
	for _, w in PlazaData.water do
		local kind = WATER[w.kind]
		assert(kind, `PlazaData: water of no kind {w.kind}`)
		local size, cf = w.size, w.cf
		if w.kind == "run" then
			size, cf = streamFrame(w.size, w.cf, w.way)
		end
		add({
			name = kind,
			group = "Water",
			shape = "box",
			look = "water",
			size = size,
			cf = cf,
			solid = false,
			small = true,
			hidden = false,
			tag = if w.kind == "pool" and w.foam then "foam" else w.kind,
			flow = if w.kind == "pool" then nil else w.way,
			tile = w.tile,
			phase = w.phase,
		})
	end
	for _, s in PlazaData.splashes do
		add({
			name = "Splash",
			group = "Water",
			shape = "box",
			look = "hidden",
			size = Vector3.new(s.width, 0.4, 1.6),
			cf = CFrame.new(s.at),
			solid = false,
			small = true,
			hidden = true,
			tag = "splash",
		})
	end
	local stalls: { Stall } = {}
	for i, s in PlazaData.stalls do
		-- the owner's name hangs on the board's Front, toward the square; the
		-- board itself gives way to the sign prop once that loads
		add({
			name = "NameBoard",
			group = "Stalls",
			shape = "box",
			look = "signBoard",
			size = s.sign.size,
			cf = s.sign.cf,
			solid = false,
			small = true,
			hidden = false,
			cover = "prop",
			tag = `sign:{i}`,
		})
		add({
			name = "Door",
			group = "Stalls",
			shape = "box",
			look = "hidden",
			size = s.door.size,
			cf = s.door.cf,
			solid = false,
			small = true,
			hidden = true,
			tag = `door:{i}`,
		})
		stalls[i] = { frame = s.frame, arrive = s.arrive }
	end
	for _, at in PlazaData.embers do
		add({
			name = "Embers",
			group = "Lights",
			shape = "box",
			look = "hidden",
			size = CARRIER,
			cf = CFrame.new(at),
			solid = false,
			small = true,
			hidden = true,
			tag = "embers",
		})
	end
	for _, at in PlazaData.sparkles do
		add({
			name = "Sparkles",
			group = "Lights",
			shape = "box",
			look = "hidden",
			size = Vector3.new(3, 3, 3),
			cf = CFrame.new(at),
			solid = false,
			small = true,
			hidden = true,
			tag = "sparkles",
		})
	end

	local layout: Layout = {
		pieces = pieces,
		stalls = stalls,
		entrance = PlazaData.entrance,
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
