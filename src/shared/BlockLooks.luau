--!strict
-- What the block the nail goes into looks like, material by material, after
-- the work orders sheet: Wood (orange-brown planks), Stone (stacked
-- grey-mauve blocks), Iron (smooth dark grey), Steel (lighter, brushed),
-- Obsidian (black with glowing purple cracks) and Mythril (bright blue
-- crystal with glowing facet lines). Each material on the ladder wears one
-- of these in a shade of its own, so neighbours on the ladder still tell
-- apart; the block keeps its size and shape.
--
-- A look is the faces' material, colour and shine, a colour (and material)
-- for the chamfered edges, and small detail laid on the top and front faces:
-- plank seams and butt joints, mortar joints, brushed streaks, scratches,
-- cracks, facet lines. Every detail is a thin slab sunk EMBED studs into the
-- block with its face standing a little off the block's face (at least
-- 0.02 studs, a different height for each kind, so no two faces share a
-- plane), kept inside the flat of its face, and none lies in the lane along
-- the top where the hammer and the nail work.
--
-- The server dresses the real block (BlockLooks.apply). The client builds
-- the same detail on the halves of a block that splits and on the next block
-- dropping in (BlockLooks.details and BlockLooks.cut), colours chips and dust
-- from the look, and paints close-up detail on your own bench in the look's
-- colours (BlockLooks.forPaint).

local Types = require(script.Parent.Types)

type MaterialDef = Types.MaterialDef

export type Family = "wood" | "stone" | "iron" | "steel" | "obsidian" | "mythril"

export type Look = {
	id: string, -- the ladder material it is for (endless levels share their base's)
	family: Family,
	material: string, -- Enum.Material name for the faces
	color: Color3,
	edgeMaterial: string, -- and for the chamfered edges
	edge: Color3,
	reflectance: number,
	paint: Color3, -- the colour close-up painted detail is drawn in
}

export type Detail = {
	name: string,
	size: Vector3,
	offset: CFrame, -- from the centre of the whole block
	color: Color3,
	material: string, -- Enum.Material name
	reflectance: number,
	straight: boolean, -- runs square to the block (so it can be cut where the block splits)
}

local BlockLooks = {}

-- The detail parts live in a folder of this name under the block.
BlockLooks.FOLDER = "Look"

-- Top-face detail keeps at least this far from the block's long centre line:
-- the nail goes in there and the hammer comes down all along it.
BlockLooks.LANE = 0.55

-- How far detail is sunk into the block behind it, and how far each kind
-- stands off the face (no two kinds the same, so where they cross no faces
-- share a plane).
local EMBED = 0.03
local LIFT = {
	streak = 0.02,
	seam = 0.025,
	joint = 0.03,
	crack = 0.025,
	branch = 0.03,
}
local MARGIN = 0.035 -- kept clear of the edges of a face's flat

---------------------------------------------------------------------------
-- The looks
---------------------------------------------------------------------------
type Style = {
	family: Family,
	material: string,
	color: string,
	reflectance: number?,
	paint: string?,
}

-- Wood: balsa, pine and oak, pale honey to deep orange-brown. Stone: brick,
-- concrete and granite, warm clay-mauve to dark mauve-grey. Steel is the
-- sheet's lighter brushed grey; titanium its smooth dark Iron, cooled a touch
-- toward blue. Obsidian and adamantite (the sheet's Mythril) are glassy.
local STYLES: { [string]: Style } = {
	balsa = { family = "wood", material = "Wood", color = "#E2AA6C" },
	pine = { family = "wood", material = "Wood", color = "#CF8548" },
	oak = { family = "wood", material = "Wood", color = "#A5603A" },
	brick = { family = "stone", material = "Slate", color = "#A7807F" },
	concrete = { family = "stone", material = "Concrete", color = "#A39AA4" },
	granite = { family = "stone", material = "Granite", color = "#7C7282" },
	steel = { family = "steel", material = "Metal", color = "#A7ABB5", reflectance = 0.16 },
	titanium = { family = "iron", material = "Metal", color = "#5E626E", reflectance = 0.1 },
	obsidian = {
		family = "obsidian",
		material = "Glass",
		color = "#1B1524",
		reflectance = 0.12,
		paint = "#5A3488",
	},
	adamantite = {
		family = "mythril",
		material = "Glass",
		color = "#3A8EF0",
		reflectance = 0.14,
	},
}

-- How each stone is laid: courses down the front, and how long its stones
-- run (and how unevenly). Brick in two courses of short bricks, concrete in
-- long cast blocks, granite in big rough-cut ones.
type Coursing = { courses: number, step: number, jitter: number }
local COURSING: { [string]: Coursing } = {
	brick = { courses = 2, step = 1.6, jitter = 0.1 },
	concrete = { courses = 1, step = 2.4, jitter = 0.05 },
	granite = { courses = 1, step = 1.45, jitter = 0.3 },
}
local DEFAULT_COURSING: Coursing = { courses = 2, step = 1.6, jitter = 0.1 }

-- A material the ladder doesn't list falls back on its kind of impact.
local FALLBACK: { [string]: Family } = {
	wood = "wood",
	stone = "stone",
	metal = "steel",
	crystal = "mythril",
}

local WHITE = Color3.new(1, 1, 1)
local UMBER = Color3.fromHex("#40200E") -- wood's darks go reddish, not grey
local MORTAR = Color3.fromHex("#2A2027")
local PALE = Color3.fromHex("#FFF1F4") -- a lit stone lip
local HONEY = Color3.fromHex("#FFE4BC") -- worn wood
local CRACK_GLOW = Color3.fromHex("#9C3CF0") -- obsidian's cracks (they glow)
local FACET_GLOW = Color3.fromHex("#8FD6FF") -- mythril's facet lines (they glow)

local function baseId(material: MaterialDef): string
	return string.match(material.id, "^([^+]+)") or material.id
end

local looks: { [string]: Look } = {}

-- A material past the old ladder dresses in the look of its kind, in its
-- own colour: dark metals as iron, light ones as steel; light gems and
-- magic as crystal, dark ones as obsidian (with their glow as the paint).
local function fallbackStyle(material: MaterialDef): Style
	local color = Color3.fromHex(material.color)
	local light = 0.3 * color.R + 0.59 * color.G + 0.11 * color.B > 0.42
	local kind = material.family
	local family: Family
	if kind == "wood" then
		family = "wood"
	elseif kind == "stone" or kind == "organic" then
		family = if material.impact == "crystal" and not light then "obsidian" else "stone"
	elseif kind == "metal" then
		family = if light then "steel" else "iron"
	else
		family = if light then "mythril" else "obsidian"
	end
	local glassy = family == "mythril" or family == "obsidian"
	return {
		family = family or FALLBACK[material.impact] or "stone",
		material = if glassy then "Glass" else material.robloxMaterial,
		color = material.color,
		reflectance = if family == "steel" or family == "iron"
			then 0.12
			elseif glassy then 0.12
			else nil,
		paint = material.accent,
	}
end

function BlockLooks.look(material: MaterialDef): Look
	local id = baseId(material)
	local cached = looks[id]
	if cached then
		return cached
	end
	local style: Style = STYLES[id] or fallbackStyle(material)
	local color = Color3.fromHex(style.color)
	local family = style.family
	local edge, edgeMaterial = color, style.material
	if family == "wood" then
		edge = color:Lerp(HONEY, 0.3)
	elseif family == "stone" then
		edge = color:Lerp(PALE, 0.28)
	elseif family == "steel" then
		edge = color:Lerp(WHITE, 0.45)
	elseif family == "iron" then
		edge = color:Lerp(Color3.fromHex("#E4E8F2"), 0.5) -- polished bright
	elseif family == "obsidian" then
		edge = Color3.fromHex("#3A2B52") -- a purple sheen
	else
		edge = Color3.fromHex("#55B4FF") -- the crystal's edges glow
		edgeMaterial = "Neon"
	end
	local look: Look = {
		id = id,
		family = family,
		material = style.material,
		color = color,
		edgeMaterial = edgeMaterial,
		edge = edge,
		reflectance = style.reflectance or 0,
		paint = if style.paint then Color3.fromHex(style.paint) else color,
	}
	table.freeze(look)
	looks[id] = look
	return look
end

-- A copy of `material` carrying its look's colour and Enum.Material name,
-- for anything that draws a block from a MaterialDef (the plank card's icon).
local iconDefs: { [string]: MaterialDef } = {}
function BlockLooks.forIcon(material: MaterialDef): MaterialDef
	local cached = iconDefs[material.id]
	if cached then
		return cached
	end
	local look = BlockLooks.look(material)
	local def = table.clone(material)
	def.color = look.color:ToHex()
	def.robloxMaterial = look.material
	table.freeze(def)
	iconDefs[material.id] = def
	return def
end

-- The same, in the colour close-up painted detail is drawn in (Surface).
local paintDefs: { [string]: MaterialDef } = {}
function BlockLooks.forPaint(material: MaterialDef): MaterialDef
	local cached = paintDefs[material.id]
	if cached then
		return cached
	end
	local look = BlockLooks.look(material)
	local def = table.clone(material)
	def.color = look.paint:ToHex()
	def.robloxMaterial = look.material
	table.freeze(def)
	paintDefs[material.id] = def
	return def
end

---------------------------------------------------------------------------
-- Detail
---------------------------------------------------------------------------
-- A small seeded random (Park-Miller), so a material's detail always comes
-- out the same, on the server and on every client.
local function seeded(text: string): () -> number
	local state = 7
	for i = 1, #text do
		state = (state * 31 + string.byte(text, i)) % 2147483647
	end
	if state <= 0 then
		state += 2147483646
	end
	return function()
		state = (state * 16807) % 2147483647
		return (state - 1) / 2147483646
	end
end

type Builder = {
	list: { Detail },
	-- the flat of each face, as half extents
	hx: number, -- along the block
	hy: number, -- the block's half height (top face at +hy)
	hz: number, -- the block's half depth (front face at +hz)
	topZ: number, -- top face flat: |z| up to this
	frontY: number, -- front face flat: |y| up to this
	random: (lo: number, hi: number) -> number,
}

-- Every corner of a `length` x `width` strip centred at (u, v) and turned
-- `angle` (radians) inside |u| <= maxU, |v| <= maxV, and (if minV is given)
-- |v| >= minV.
local function fits(
	u: number,
	v: number,
	length: number,
	width: number,
	angle: number,
	maxU: number,
	maxV: number,
	minV: number?
): boolean
	local c, s = math.cos(angle), math.sin(angle)
	for _, a in { -1, 1 } do
		for _, b in { -1, 1 } do
			local cu = u + a * c * length / 2 - b * s * width / 2
			local cv = v + a * s * length / 2 + b * c * width / 2
			if math.abs(cu) > maxU + 1e-6 or math.abs(cv) > maxV + 1e-6 then
				return false
			end
			if minV and math.abs(cv) < minV - 1e-6 then
				return false
			end
		end
	end
	return true
end

local function push(
	b: Builder,
	name: string,
	size: Vector3,
	offset: CFrame,
	color: Color3,
	material: string,
	straight: boolean
)
	table.insert(b.list, {
		name = name,
		size = size,
		offset = offset,
		color = color,
		material = material,
		reflectance = 0,
		straight = straight,
	})
end

-- A strip on the top face from (x0, z0) to (x1, z1), `width` across, out of
-- the hammer's lane. Dropped if any of it would leave the face's flat.
local function onTop(
	b: Builder,
	name: string,
	x0: number,
	z0: number,
	x1: number,
	z1: number,
	width: number,
	lift: number,
	color: Color3,
	material: string
)
	local dx, dz = x1 - x0, z1 - z0
	local length = math.sqrt(dx * dx + dz * dz)
	local x, z = (x0 + x1) / 2, (z0 + z1) / 2
	local angle = math.atan2(dz, dx)
	if not fits(x, z, length, width, angle, b.hx - MARGIN, b.topZ - MARGIN, BlockLooks.LANE) then
		return
	end
	local place = CFrame.new(x, b.hy + (lift - EMBED) / 2, z)
	local size = Vector3.new(length, lift + EMBED, width)
	local straight = true
	if dx == 0 then
		size = Vector3.new(width, lift + EMBED, length)
	elseif dz ~= 0 then
		-- turned about Y, so its own X runs from (x0, z0) to (x1, z1)
		place *= CFrame.Angles(0, -angle, 0)
		straight = false
	end
	push(b, name, size, place, color, material, straight)
end

-- A strip on the front face from (x0, y0) to (x1, y1).
local function onFront(
	b: Builder,
	name: string,
	x0: number,
	y0: number,
	x1: number,
	y1: number,
	width: number,
	lift: number,
	color: Color3,
	material: string
)
	local dx, dy = x1 - x0, y1 - y0
	local length = math.sqrt(dx * dx + dy * dy)
	local x, y = (x0 + x1) / 2, (y0 + y1) / 2
	local angle = math.atan2(dy, dx)
	if not fits(x, y, length, width, angle, b.hx - MARGIN, b.frontY - MARGIN) then
		return
	end
	local place = CFrame.new(x, y, b.hz + (lift - EMBED) / 2)
	local size = Vector3.new(length, width, lift + EMBED)
	local straight = true
	if dx == 0 then
		size = Vector3.new(width, length, lift + EMBED)
	elseif dy ~= 0 then
		place *= CFrame.Angles(0, 0, angle)
		straight = false
	end
	push(b, name, size, place, color, material, straight)
end

-- A jagged line through `points` ({u, v} pairs) on the top or front face,
-- each leg a strip run on past its ends by half its width so the legs
-- overlap at the bends; legs alternate between two heights there, so no
-- faces share a plane.
local function jagged(
	b: Builder,
	face: "top" | "front",
	name: string,
	points: { { number } },
	width: number,
	color: Color3,
	material: string
)
	for k = 1, #points - 1 do
		local p, q = points[k], points[k + 1]
		local du, dv = q[1] - p[1], q[2] - p[2]
		local length = math.sqrt(du * du + dv * dv)
		local eu, ev = du / length * width / 2, dv / length * width / 2
		-- the first leg starts and the last one ends exactly at the line's ends
		local u0, v0 = p[1], p[2]
		if k > 1 then
			u0, v0 = u0 - eu, v0 - ev
		end
		local u1, v1 = q[1], q[2]
		if k < #points - 1 then
			u1, v1 = u1 + eu, v1 + ev
		end
		local lift = if k % 2 == 0 then LIFT.branch else LIFT.crack
		if face == "top" then
			onTop(b, name, u0, v0, u1, v1, width, lift, color, material)
		else
			onFront(b, name, u0, v0, u1, v1, width, lift, color, material)
		end
	end
end

-- The top's outer boards / courses run from |z| = inner (the lane's edge)
-- out to |z| = outer, at the back and at the front.
local function bands(b: Builder): (number, number)
	return BlockLooks.LANE, b.topZ - MARGIN
end

-- Head joints every `step` (give or take `jitter`) along a course, starting
-- from `from`, none within 0.3 of the middle (where the block splits).
local function joints(b: Builder, from: number, step: number, jitter: number): { number }
	local hx = b.hx - MARGIN - 0.15
	local list = {}
	local x = from - step * math.ceil((from + hx) / step)
	while x <= hx do
		if x >= -hx then
			local at = x + b.random(-jitter, jitter)
			if math.abs(at) < 0.3 then
				at = if at < 0 then -0.3 else 0.3
			end
			table.insert(list, at)
		end
		x += step
	end
	return list
end

-- Wood: three boards across the top (the hammer works the middle one) and
-- two laminations down the front, the joints dark, with a faint grain.
local function wood(b: Builder, look: Look)
	local seam = look.color:Lerp(UMBER, 0.62)
	local grain = look.color:Lerp(UMBER, 0.22)
	local hx = b.hx - MARGIN
	local inner, outer = bands(b)
	local seamWidth = 0.05
	for _, side in { -1, 1 } do
		local z = side * (inner + seamWidth / 2)
		onTop(b, "Seam", -hx, z, hx, z, seamWidth, LIFT.seam, seam, "Wood")
	end
	-- butt joints across the outer boards, out of step back and front
	for _, row in { { -1, -0.6, 0.35 }, { 1, -0.27, 0.71 } } do
		local side = row[1]
		for k = 2, 3 do
			local x = row[k] * b.hx + b.random(-0.15, 0.15)
			onTop(
				b,
				"Joint",
				x,
				side * (inner + 0.02),
				x,
				side * outer,
				0.04,
				LIFT.joint,
				seam,
				"Wood"
			)
		end
	end
	-- the front: two laminations, butt-jointed out of step
	local top = b.frontY - MARGIN
	onFront(b, "Seam", -hx, 0, hx, 0, 0.04, LIFT.seam, seam, "Wood")
	for _, row in { { 1, -0.75, 0.46 }, { -1, -0.23, 0.83 } } do
		local side = row[1]
		for k = 2, 3 do
			local x = row[k] * b.hx + b.random(-0.12, 0.12)
			onFront(b, "Joint", x, side * 0.01, x, side * top, 0.035, LIFT.joint, seam, "Wood")
		end
	end
	-- grain: a couple of faint long streaks in each lamination
	for _, f in { 0.36, 0.72, -0.4, -0.74 } do
		local length = b.random(0.28, 0.5) * 2 * hx
		local x0 = b.random(-hx, hx - length)
		local v = f * top
		onFront(b, "Grain", x0, v, x0 + length, v, 0.016, LIFT.streak, grain, "Wood")
	end
end

-- Stone: courses down the front and three along the top, laid in running
-- bond, the mortar dark, with a lit lip under a bed joint on the front.
local function stone(b: Builder, look: Look)
	local lay = COURSING[look.id] or DEFAULT_COURSING
	local step, jitter = lay.step, lay.jitter
	local mortar = look.color:Lerp(MORTAR, 0.58)
	local lip = look.color:Lerp(PALE, 0.3)
	local hx = b.hx - MARGIN
	local top = b.frontY - MARGIN
	local bed = 0.045
	if lay.courses >= 2 then
		onFront(b, "Mortar", -hx, 0, hx, 0, bed, LIFT.seam, mortar, "SmoothPlastic")
		local under = -bed / 2 - 0.008
		onFront(b, "Lip", -hx, under, hx, under, 0.022, LIFT.streak, lip, "SmoothPlastic")
		-- head joints, one course out of step with the other
		for _, course in { { 1, 0.4 }, { -1, 0.4 + step / 2 } } do
			local side = course[1]
			for _, x in joints(b, course[2], step, jitter) do
				onFront(
					b,
					"Mortar",
					x,
					side * 0.01,
					x,
					side * top,
					bed,
					LIFT.joint,
					mortar,
					"SmoothPlastic"
				)
			end
		end
	else
		for _, x in joints(b, 0.55, step, jitter) do
			onFront(b, "Mortar", x, top, x, -top, bed, LIFT.joint, mortar, "SmoothPlastic")
		end
	end
	-- the top: bed joints either side of the hammer's lane, head joints in
	-- the outer courses, out of step with each other
	local inner, outer = bands(b)
	for _, course in { { -1, 0.4 + step / 2 }, { 1, 0.4 } } do
		local side = course[1]
		local z = side * (inner + bed / 2)
		onTop(b, "Mortar", -hx, z, hx, z, bed, LIFT.seam, mortar, "SmoothPlastic")
		for _, x in joints(b, course[2], step, jitter) do
			onTop(
				b,
				"Mortar",
				x,
				side * (inner + 0.02),
				x,
				side * outer,
				bed,
				LIFT.joint,
				mortar,
				"SmoothPlastic"
			)
		end
	end
end

-- Steel: brushed, fine streaks running the length, a shade lighter or
-- darker than the plate.
local function steel(b: Builder, look: Look)
	local light = look.color:Lerp(WHITE, 0.32)
	local dark = look.color:Lerp(Color3.fromHex("#3A3E48"), 0.28)
	local hx = b.hx - MARGIN
	local top = b.frontY - MARGIN
	local count = 0
	local function streak(face: "top" | "front", v: number)
		count += 1
		local length = b.random(0.25, 0.6) * 2 * hx
		local x0 = b.random(-hx, hx - length)
		local width = b.random(0.012, 0.022)
		local color = if count % 2 == 0 then dark else light
		if face == "top" then
			onTop(b, "Streak", x0, v, x0 + length, v, width, LIFT.streak, color, "Metal")
		else
			onFront(b, "Streak", x0, v, x0 + length, v, width, LIFT.streak, color, "Metal")
		end
	end
	for _, f in { -0.85, -0.58, -0.3, 0.02, 0.3, 0.57, 0.84 } do
		streak("front", f * top)
	end
	local inner, outer = bands(b)
	for _, side in { -1, 1 } do
		for _, f in { 0.15, 0.5, 0.85 } do
			streak("top", side * (inner + 0.02 + f * (outer - inner - 0.04)))
		end
	end
end

-- Iron: smooth and plain, a few fine bright scratches.
local function iron(b: Builder, look: Look)
	local scratch = look.color:Lerp(WHITE, 0.4)
	local top = b.frontY - MARGIN
	-- (where along, where up, angle) on the front
	for _, spot in
		{ { -0.62, 0.3, 0.16 }, { -0.31, -0.35, -0.2 }, { 0.42, 0.1, 0.22 }, { 0.78, -0.3, -0.12 } }
	do
		local x, y = spot[1] * b.hx, spot[2] * top
		local angle = spot[3] + b.random(-0.05, 0.05)
		local half = b.random(0.22, 0.38)
		local dx, dy = math.cos(angle) * half, math.sin(angle) * half
		onFront(b, "Scratch", x - dx, y - dy, x + dx, y + dy, 0.014, LIFT.streak, scratch, "Metal")
	end
	-- and on the top's outer bands
	local inner, outer = bands(b)
	local mid = (inner + outer) / 2
	for _, spot in { { -0.45, -1, 0.5 }, { 0.2, -1, -0.3 }, { -0.12, 1, 0.25 }, { 0.6, 1, -0.6 } } do
		local x, z = spot[1] * b.hx, spot[2] * mid
		local angle = spot[3] + b.random(-0.1, 0.1)
		local half = b.random(0.18, 0.28)
		local dx, dz = math.cos(angle) * half, math.sin(angle) * half
		onTop(b, "Scratch", x - dx, z - dz, x + dx, z + dz, 0.014, LIFT.streak, scratch, "Metal")
	end
end

-- Obsidian: long jagged cracks glowing purple, slanting down across the
-- front and running along the outer bands of the top, a few with a branch.
local function obsidian(b: Builder, _look: Look)
	local width = 0.032
	local top = b.frontY - MARGIN - width
	-- (where it starts along the block, which way it runs)
	for _, spec in { { -0.86, 1 }, { -0.28, -1 }, { 0.2, 1 }, { 0.86, -1 } } do
		local x, run = spec[1] * b.hx, spec[2]
		local points: { { number } } = {}
		local legs = 4
		for k = 0, legs do
			local v = top - 2 * top * k / legs
			table.insert(points, { x, v })
			-- mostly onward, now and then doubling back a little
			x += run * b.random(-0.12, 0.5)
		end
		jagged(b, "front", "Crack", points, width, CRACK_GLOW, "Neon")
		local from = points[3]
		local to = { from[1] + run * 0.55, from[2] + top * 0.85 }
		jagged(b, "front", "Crack", { from, to }, width * 0.75, CRACK_GLOW, "Neon")
	end
	-- the top: zigzags along each outer band
	local inner, outer = bands(b)
	local near, far = inner + 0.06, outer - 0.04
	for _, spec in { { -0.92, -1 }, { 0.12, -1 }, { -0.62, 1 }, { 0.42, 1 } } do
		local x, side = spec[1] * b.hx, spec[2]
		local points: { { number } } = {}
		for k = 0, 4 do
			local across = if k % 2 == 0 then b.random(0, 0.35) else b.random(0.65, 1)
			table.insert(points, { x, side * (near + (far - near) * across) })
			x += b.random(0.35, 0.6)
		end
		jagged(b, "top", "Crack", points, width, CRACK_GLOW, "Neon")
	end
end

-- Mythril: straight facet lines meeting in long triangles, glowing.
local function mythril(b: Builder, _look: Look)
	local width = 0.026
	local top = b.frontY - MARGIN - width
	-- (where along, lean) on the front
	for _, spec in
		{
			{ -0.86, 0.3 },
			{ -0.52, -0.42 },
			{ -0.3, 0.5 },
			{ 0.36, -0.35 },
			{ 0.6, 0.4 },
			{ 0.88, -0.3 },
		}
	do
		local x, lean = spec[1] * b.hx, spec[2]
		onFront(b, "Facet", x - lean, top, x + lean, -top, width, LIFT.crack, FACET_GLOW, "Neon")
	end
	local inner, outer = bands(b)
	inner += width
	outer -= width
	for _, side in { -1, 1 } do
		for _, spec in { { -0.62, 0.7 }, { -0.2, -0.5 }, { 0.45, 0.8 } } do
			local x, lean = spec[1] * b.hx, spec[2]
			onTop(
				b,
				"Facet",
				x - lean,
				side * inner,
				x + lean,
				side * outer,
				width,
				LIFT.crack,
				FACET_GLOW,
				"Neon"
			)
		end
		local z = side * (inner + (outer - inner) * 0.6)
		onTop(b, "Facet", -b.hx * 0.8, z, -b.hx * 0.35, z, width, LIFT.branch, FACET_GLOW, "Neon")
		onTop(b, "Facet", b.hx * 0.15, z, b.hx * 0.7, z, width, LIFT.branch, FACET_GLOW, "Neon")
	end
end

local DECOR: { [Family]: (Builder, Look) -> () } = {
	wood = wood,
	stone = stone,
	steel = steel,
	iron = iron,
	obsidian = obsidian,
	mythril = mythril,
}

-- The detail for a block of `material`, `size` studs (the whole box) with
-- its long edges chamfered by `chamfer`. Offsets are from the box's centre.
function BlockLooks.details(material: MaterialDef, size: Vector3, chamfer: number): { Detail }
	local look = BlockLooks.look(material)
	local rng = seeded(look.id)
	local b: Builder = {
		list = {},
		hx = size.X / 2,
		hy = size.Y / 2,
		hz = size.Z / 2,
		topZ = size.Z / 2 - chamfer,
		frontY = size.Y / 2 - chamfer,
		random = function(lo: number, hi: number): number
			return lo + (hi - lo) * rng()
		end,
	}
	DECOR[look.family](b, look)
	return b.list
end

-- The part of `details` that lies between x = `lo` and x = `hi` along the
-- block: straight pieces are trimmed to it, turned ones kept only if they
-- lie wholly inside (for the halves of a block that splits).
function BlockLooks.cut(details: { Detail }, lo: number, hi: number): { Detail }
	local kept: { Detail } = {}
	for _, detail in details do
		local at = detail.offset.Position
		if detail.straight then
			local x0 = math.max(lo, at.X - detail.size.X / 2)
			local x1 = math.min(hi, at.X + detail.size.X / 2)
			if x1 - x0 > 0.02 then
				local trimmed = table.clone(detail)
				trimmed.size = Vector3.new(x1 - x0, detail.size.Y, detail.size.Z)
				trimmed.offset = CFrame.new((x0 + x1) / 2, at.Y, at.Z)
				table.insert(kept, trimmed)
			end
		else
			local spread = math.abs(detail.offset.XVector.X) * detail.size.X / 2
				+ math.abs(detail.offset.YVector.X) * detail.size.Y / 2
				+ math.abs(detail.offset.ZVector.X) * detail.size.Z / 2
			if at.X - spread >= lo and at.X + spread <= hi then
				table.insert(kept, detail)
			end
		end
	end
	return kept
end

---------------------------------------------------------------------------
-- Instances
---------------------------------------------------------------------------
local function materialEnum(name: string): Enum.Material
	local ok, item = pcall(function()
		return (Enum.Material :: any)[name]
	end)
	return if ok and item then item else Enum.Material.SmoothPlastic
end
BlockLooks.materialEnum = materialEnum

-- A part for one piece of detail (not yet placed or parented).
function BlockLooks.newPart(detail: Detail): Part
	local part = Instance.new("Part")
	part.Name = detail.name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Size = detail.size
	part.Material = materialEnum(detail.material)
	part.Color = detail.color
	part.Reflectance = detail.reflectance
	return part
end

-- Dresses a block (a chamfered box from Stations: the core part, its "Trim"
-- slabs and edges as children, the whole box's size in "FullSize" and the
-- chamfer in "Chamfer") in `material`'s look: its faces and edges, then the
-- detail, in a folder named BlockLooks.FOLDER under it. Safe to call again:
-- the faces are simply set, and the detail is rebuilt only when it changes.
function BlockLooks.apply(block: BasePart, material: MaterialDef)
	local look = BlockLooks.look(material)
	local faceMaterial = materialEnum(look.material)
	local edgeMaterial = materialEnum(look.edgeMaterial)
	block.Material = faceMaterial
	block.Color = look.color
	block.Reflectance = look.reflectance
	for _, trim in block:GetChildren() do
		if trim:IsA("BasePart") then
			local edge = trim:GetAttribute("Edge") == true
			trim.Material = if edge then edgeMaterial else faceMaterial
			trim.Color = if edge then look.edge else look.color
			trim.Reflectance = look.reflectance
		end
	end

	local full = block:GetAttribute("FullSize")
	local chamfer = block:GetAttribute("Chamfer")
	local size: Vector3 = if typeof(full) == "Vector3" then full else block.Size
	local cut: number = if type(chamfer) == "number" then chamfer else 0
	local key = `{look.id}|{size}|{cut}`
	local folder = block:FindFirstChild(BlockLooks.FOLDER)
	if folder and block:GetAttribute("LookKey") == key then
		return
	end
	if folder then
		folder:Destroy()
	end
	local fresh = Instance.new("Folder")
	fresh.Name = BlockLooks.FOLDER
	local base = block.CFrame
	for _, detail in BlockLooks.details(material, size, cut) do
		local part = BlockLooks.newPart(detail)
		part.CFrame = base * detail.offset
		part.Parent = fresh
	end
	fresh.Parent = block
	block:SetAttribute("LookKey", key)
end

return BlockLooks
