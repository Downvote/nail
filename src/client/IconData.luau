--!strict
-- Geometry for the vector icon set. Pure Luau (no Roblox globals or services)
-- so Lune can load it for previews; Icons.luau turns it into Path2D strokes
-- and Frame fills.
--
-- Icons are authored on a 24x24 grid (like Lucide) as items drawn in order:
--   S(cmds, width?, role?)  a stroke along SVG-style path commands: M L H V C Q A
--                           Z (upper case absolute, lower case relative), plus
--                           "O" cx cy r a0 a1, a circular arc (degrees,
--                           clockwise from east).
--   F(shape, role?, alpha?) a filled Frame: rect, circ, bar (capsule) or box
--                           (rotated rect).
--   rot / move / flip / zoom  transform a group of items.
-- Roles pick the colour: "line" (the icon colour; also "main" fills),
-- "accent" (the accent colour) and "shine" (the accent lifted toward white).
--
-- IconData.get(name) compiles an icon into what Roblox draws, in grid units:
--   path  open Path2D control points {x, y, lx, ly, rx, ry}. Tangents are
--         offsets from the point: the segment from A to B is the cubic Bezier
--         A, A + A.right, B + B.left, B, as Path2D builds it. Closed shapes
--         repeat their first point instead of relying on Path2D.Closed.
--   dot   a round cap or join: Path2D draws butt caps and bevel joins, so a
--         circle as wide as the stroke sits on every path end and sharp corner.
--   rect  a Frame: centre, size, corner radius, rotation (degrees clockwise,
--         about the centre) and transparency.
-- Shapes on a higher layer draw over lower ones.

local IconData = {}

export type Role = "line" | "accent" | "shine"

export type ControlPoint = { x: number, y: number, lx: number, ly: number, rx: number, ry: number }

export type PathShape = {
	kind: "path",
	role: Role,
	layer: number,
	width: number,
	points: { ControlPoint },
}

export type DotShape = {
	kind: "dot",
	role: Role,
	layer: number,
	width: number,
	x: number,
	y: number,
}

export type RectShape = {
	kind: "rect",
	role: Role,
	layer: number,
	x: number,
	y: number,
	w: number,
	h: number,
	radius: number,
	rotation: number,
	alpha: number,
}

export type Shape = PathShape | DotShape | RectShape

export type Icon = {
	name: string,
	line: string, -- default line colour (hex)
	accent: string, -- default accent colour (hex)
	shapes: { Shape },
}

IconData.GRID = 24
IconData.STROKE = 2 -- default stroke width in grid units
IconData.SHINE = 0.5 -- how far "shine" lifts the accent toward white
IconData.MAX_POINTS = 50 -- Path2D:SetControlPoints warns above 50

-- The cozy-forge palette.
local CREAM = "#F7E9D0"
local GOLD = "#F5B93F"
local GOLD_DARK = "#C27E1C"
local GREEN = "#6CC24A"
local WOOD = "#3B2C21"

IconData.DEFAULT_LINE = CREAM
IconData.DEFAULT_ACCENT = GOLD

---------------------------------------------------------------------------
-- Geometry
---------------------------------------------------------------------------
type Seg = { number } -- cubic Bezier: x0, y0, x1, y1, x2, y2, x3, y3

type PathItem = {
	kind: "path",
	role: Role,
	width: number,
	closed: boolean,
	segs: { Seg },
}

type RectItem = {
	kind: "rect",
	role: Role,
	alpha: number,
	x: number,
	y: number,
	w: number,
	h: number,
	radius: number,
	rotation: number,
}

type Item = PathItem | RectItem
type Items = { Item }

local W = IconData.STROKE
local EPS = 1e-6

local function lineSeg(x0: number, y0: number, x1: number, y1: number): Seg
	-- Zero tangents: P1 = P0 and P2 = P3, a straight segment.
	return { x0, y0, x0, y0, x1, y1, x1, y1 }
end

-- Appends the cubic pieces of an elliptical arc (centre cx, cy; radii rx, ry;
-- x-axis rotation phi) from angle t0 to t1 (radians, clockwise in y-down).
local function arcPieces(
	segs: { Seg },
	cx: number,
	cy: number,
	rx: number,
	ry: number,
	phi: number,
	t0: number,
	t1: number
)
	local cosP, sinP = math.cos(phi), math.sin(phi)
	local function map(u: number, v: number): (number, number)
		return cx + cosP * rx * u - sinP * ry * v, cy + sinP * rx * u + cosP * ry * v
	end
	local sweep = t1 - t0
	local n = math.max(1, math.ceil(math.abs(sweep) / (math.pi / 2) - 1e-9))
	local step = sweep / n
	local k = 4 / 3 * math.tan(step / 4)
	for i = 0, n - 1 do
		local a = t0 + i * step
		local b = a + step
		local ca, sa, cb, sb = math.cos(a), math.sin(a), math.cos(b), math.sin(b)
		local x0, y0 = map(ca, sa)
		local x1, y1 = map(ca - k * sa, sa + k * ca)
		local x2, y2 = map(cb + k * sb, sb - k * cb)
		local x3, y3 = map(cb, sb)
		table.insert(segs, { x0, y0, x1, y1, x2, y2, x3, y3 })
	end
end

-- SVG arc (endpoint form, SVG spec F.6.5) from (x1, y1) to (x2, y2).
local function svgArc(
	segs: { Seg },
	x1: number,
	y1: number,
	rxIn: number,
	ryIn: number,
	phiDeg: number,
	large: number,
	sweep: number,
	x2: number,
	y2: number
)
	local rx, ry = math.abs(rxIn), math.abs(ryIn)
	if rx < EPS or ry < EPS then
		table.insert(segs, lineSeg(x1, y1, x2, y2))
		return
	end
	local phi = math.rad(phiDeg)
	local cosP, sinP = math.cos(phi), math.sin(phi)
	local dx, dy = (x1 - x2) / 2, (y1 - y2) / 2
	local xp = cosP * dx + sinP * dy
	local yp = -sinP * dx + cosP * dy
	local lambda = (xp * xp) / (rx * rx) + (yp * yp) / (ry * ry)
	if lambda > 1 then
		local s = math.sqrt(lambda)
		rx, ry = rx * s, ry * s
	end
	local num = rx * rx * ry * ry - rx * rx * yp * yp - ry * ry * xp * xp
	local den = rx * rx * yp * yp + ry * ry * xp * xp
	local coef = math.sqrt(math.max(0, num / den))
	if (large ~= 0) == (sweep ~= 0) then
		coef = -coef
	end
	local cxp = coef * rx * yp / ry
	local cyp = -coef * ry * xp / rx
	local cx = cosP * cxp - sinP * cyp + (x1 + x2) / 2
	local cy = sinP * cxp + cosP * cyp + (y1 + y2) / 2
	local ux, uy = (xp - cxp) / rx, (yp - cyp) / ry
	local vx, vy = (-xp - cxp) / rx, (-yp - cyp) / ry
	local t0 = math.atan2(uy, ux)
	local dt = math.atan2(ux * vy - uy * vx, ux * vx + uy * vy)
	if sweep == 0 and dt > 0 then
		dt -= 2 * math.pi
	elseif sweep ~= 0 and dt < 0 then
		dt += 2 * math.pi
	end
	local first = #segs + 1
	arcPieces(segs, cx, cy, rx, ry, phi, t0, t0 + dt)
	-- Pin the exact endpoints so the arc joins its neighbours exactly.
	local a, b = segs[first], segs[#segs]
	a[1], a[2] = x1, y1
	b[7], b[8] = x2, y2
end

type Sub = { segs: { Seg }, closed: boolean }

-- Parses SVG-style commands into subpaths of cubic segments.
local function parse(cmds: { any }): { Sub }
	local subs: { Sub } = {}
	local state = { x = 0, y = 0, sx = 0, sy = 0, open = false }
	local current: { Seg } = {}
	local i = 1
	local cmd = "M"

	local function num(): number
		local v = cmds[i]
		if type(v) ~= "number" then
			error(`IconData: expected a number at {i} after "{cmd}", got {tostring(v)}`)
		end
		i += 1
		return v
	end
	local function begin()
		if not state.open then
			current = {}
			table.insert(subs, { segs = current, closed = false })
			state.sx, state.sy = state.x, state.y
			state.open = true
		end
	end
	local function push(seg: Seg)
		local dx, dy = seg[7] - seg[1], seg[8] - seg[2]
		local bend = math.abs(seg[3] - seg[1])
			+ math.abs(seg[4] - seg[2])
			+ math.abs(seg[5] - seg[7])
		bend += math.abs(seg[6] - seg[8])
		if dx * dx + dy * dy < EPS and bend < EPS then
			return -- skip zero-length segments
		end
		begin()
		table.insert(current, seg)
		state.x, state.y = seg[7], seg[8]
	end
	local function lineTo(x: number, y: number)
		push(lineSeg(state.x, state.y, x, y))
	end

	while i <= #cmds do
		local v = cmds[i]
		if type(v) == "string" then
			cmd = v
			i += 1
		end
		local upper = string.upper(cmd)
		local rel = cmd ~= upper
		local ox = if rel then state.x else 0
		local oy = if rel then state.y else 0
		if upper == "M" then
			state.x, state.y = ox + num(), oy + num()
			state.open = false
			cmd = if rel then "l" else "L"
		elseif upper == "L" then
			local x = ox + num()
			lineTo(x, oy + num())
		elseif upper == "H" then
			lineTo(ox + num(), state.y)
		elseif upper == "V" then
			lineTo(state.x, oy + num())
		elseif upper == "C" then
			local x1 = ox + num()
			local y1 = oy + num()
			local x2 = ox + num()
			local y2 = oy + num()
			local x3 = ox + num()
			local y3 = oy + num()
			push({ state.x, state.y, x1, y1, x2, y2, x3, y3 })
		elseif upper == "Q" then
			local qx = ox + num()
			local qy = oy + num()
			local x3 = ox + num()
			local y3 = oy + num()
			local x0, y0 = state.x, state.y
			push({
				x0,
				y0,
				x0 + (qx - x0) * 2 / 3,
				y0 + (qy - y0) * 2 / 3,
				x3 + (qx - x3) * 2 / 3,
				y3 + (qy - y3) * 2 / 3,
				x3,
				y3,
			})
		elseif upper == "A" then
			local rx = num()
			local ry = num()
			local phi = num()
			local large = num()
			local sweep = num()
			local x2 = ox + num()
			local y2 = oy + num()
			local pieces: { Seg } = {}
			svgArc(pieces, state.x, state.y, rx, ry, phi, large, sweep, x2, y2)
			for _, seg in pieces do
				push(seg)
			end
		elseif upper == "O" then
			-- Circular arc by centre: cx cy r a0 a1. Starts a subpath at the arc's
			-- start (or draws a line to it) like a pen that is already down.
			local cx = num()
			local cy = num()
			local r = num()
			local a0 = math.rad(num())
			local a1 = math.rad(num())
			local pieces: { Seg } = {}
			arcPieces(pieces, cx, cy, r, r, 0, a0, a1)
			local sx, sy = pieces[1][1], pieces[1][2]
			if state.open then
				lineTo(sx, sy)
			else
				state.x, state.y = sx, sy
			end
			for _, seg in pieces do
				push(seg)
			end
		elseif upper == "Z" then
			if state.open then
				lineTo(state.sx, state.sy)
				subs[#subs].closed = true
			end
			state.x, state.y = state.sx, state.sy
			state.open = false
		else
			error(`IconData: unknown path command "{cmd}"`)
		end
	end
	return subs
end

---------------------------------------------------------------------------
-- Authoring helpers
---------------------------------------------------------------------------
-- Splits an SVG-style path string into commands and numbers.
local function tokens(d: string): { any }
	local out: { any } = {}
	for cmd, args in string.gmatch(d, "(%a)([^%a]*)") do
		table.insert(out, cmd)
		for n in string.gmatch(args, "[%-%+]?%d*%.?%d+") do
			table.insert(out, tonumber(n))
		end
	end
	return out
end

local function S(d: string, width: number?, role: Role?): Items
	local items: Items = {}
	for _, sub in parse(tokens(d)) do
		local item: PathItem = {
			kind = "path",
			role = role or "line",
			width = width or W,
			closed = sub.closed,
			segs = sub.segs,
		}
		table.insert(items, item)
	end
	return items
end

type Shape0 = { x: number, y: number, w: number, h: number, radius: number, rotation: number }

-- Top-left based rect with corner radius r.
local function rect(x: number, y: number, w: number, h: number, r: number?): Shape0
	return { x = x + w / 2, y = y + h / 2, w = w, h = h, radius = r or 0, rotation = 0 }
end

local function circ(cx: number, cy: number, r: number): Shape0
	return { x = cx, y = cy, w = 2 * r, h = 2 * r, radius = r, rotation = 0 }
end

-- Centre based rect rotated by deg (clockwise).
local function box(cx: number, cy: number, w: number, h: number, deg: number, r: number?): Shape0
	return { x = cx, y = cy, w = w, h = h, radius = r or 0, rotation = deg }
end

-- Capsule from (x1, y1) to (x2, y2): like a stroke of width w with round caps.
local function bar(x1: number, y1: number, x2: number, y2: number, w: number): Shape0
	local dx, dy = x2 - x1, y2 - y1
	local len = math.sqrt(dx * dx + dy * dy)
	return {
		x = (x1 + x2) / 2,
		y = (y1 + y2) / 2,
		w = len + w,
		h = w,
		radius = w / 2,
		rotation = math.deg(math.atan2(dy, dx)),
	}
end

local function F(shape: Shape0, role: Role?, alpha: number?): Items
	local item: RectItem = {
		kind = "rect",
		role = role or "accent",
		alpha = alpha or 0,
		x = shape.x,
		y = shape.y,
		w = shape.w,
		h = shape.h,
		radius = shape.radius,
		rotation = shape.rotation,
	}
	return { item }
end

-- Path command helpers (they return SVG-style path strings).
local function fmt(n: number): string
	return string.format("%.4g", n)
end

local function circle(cx: number, cy: number, r: number): string
	local a = `A {fmt(r)} {fmt(r)} 0 0 1`
	return `M {fmt(cx + r)} {fmt(cy)} {a} {fmt(cx)} {fmt(cy + r)} {a} {fmt(cx - r)} {fmt(cy)} `
		.. `{a} {fmt(cx)} {fmt(cy - r)} {a} {fmt(cx + r)} {fmt(cy)} Z`
end

local function rrect(x: number, y: number, w: number, h: number, r: number): string
	r = math.min(r, w / 2, h / 2)
	local x1, y1, x2, y2 = fmt(x), fmt(y), fmt(x + w), fmt(y + h)
	if r < EPS then
		return `M {x1} {y1} H {x2} V {y2} H {x1} Z`
	end
	local a = `A {fmt(r)} {fmt(r)} 0 0 1`
	return `M {fmt(x + r)} {y1} H {fmt(x + w - r)} {a} {x2} {fmt(y + r)} V {fmt(y + h - r)} `
		.. `{a} {fmt(x + w - r)} {y2} H {fmt(x + r)} {a} {x1} {fmt(y + h - r)} V {fmt(y + r)} `
		.. `{a} {fmt(x + r)} {y1} Z`
end

-- Closed polygon through flat {x1, y1, x2, y2, ...}.
local function poly(pts: { number }): string
	local parts = { "M" }
	for k = 1, #pts, 2 do
		if k > 1 then
			table.insert(parts, "L")
		end
		table.insert(parts, `{fmt(pts[k])} {fmt(pts[k + 1])}`)
	end
	table.insert(parts, "Z")
	return table.concat(parts, " ")
end

-- A regular star (or burst) polygon, clockwise from angle a0 (degrees).
local function starPts(
	cx: number,
	cy: number,
	spikes: number,
	ro: number,
	ri: number,
	a0: number
): { number }
	local pts: { number } = {}
	for k = 0, spikes * 2 - 1 do
		local a = math.rad(a0 + k * 180 / spikes)
		local r = if k % 2 == 0 then ro else ri
		table.insert(pts, cx + r * math.cos(a))
		table.insert(pts, cy + r * math.sin(a))
	end
	return pts
end

-- Group transforms: x' = a x + c y + e, y' = b x + d y + f. Stroke widths are
-- kept so every icon has the same weight; fill sizes scale.
local function transform(
	items: Items,
	a: number,
	b: number,
	c: number,
	d: number,
	e: number,
	f: number
): Items
	local out: Items = {}
	local scale = math.sqrt(math.abs(a * d - b * c))
	for _, it in items do
		if it.kind == "path" then
			local segs: { Seg } = {}
			for _, s in it.segs do
				local t: Seg = {}
				for k = 1, 7, 2 do
					t[k] = a * s[k] + c * s[k + 1] + e
					t[k + 1] = b * s[k] + d * s[k + 1] + f
				end
				table.insert(segs, t)
			end
			local p: PathItem =
				{ kind = "path", role = it.role, width = it.width, closed = it.closed, segs = segs }
			table.insert(out, p)
		else
			local ur = math.rad(it.rotation)
			local ux, uy = math.cos(ur), math.sin(ur)
			local r: RectItem = {
				kind = "rect",
				role = it.role,
				alpha = it.alpha,
				x = a * it.x + c * it.y + e,
				y = b * it.x + d * it.y + f,
				w = it.w * scale,
				h = it.h * scale,
				radius = it.radius * scale,
				rotation = math.deg(math.atan2(b * ux + d * uy, a * ux + c * uy)),
			}
			table.insert(out, r)
		end
	end
	return out
end

local function rot(deg: number, cx: number, cy: number, items: Items): Items
	local r = math.rad(deg)
	local cs, sn = math.cos(r), math.sin(r)
	return transform(items, cs, sn, -sn, cs, cx - cs * cx + sn * cy, cy - sn * cx - cs * cy)
end

local function move(dx: number, dy: number, items: Items): Items
	return transform(items, 1, 0, 0, 1, dx, dy)
end

local function flip(cx: number, items: Items): Items
	return transform(items, -1, 0, 0, 1, 2 * cx, 0)
end

local function zoom(s: number, cx: number, cy: number, items: Items): Items
	return transform(items, s, 0, 0, s, cx - s * cx, cy - s * cy)
end

local function join(...: Items): Items
	local out: Items = {}
	for _, list in { ... } do
		for _, it in list do
			table.insert(out, it)
		end
	end
	return out
end

---------------------------------------------------------------------------
-- Icons
---------------------------------------------------------------------------
type Def = { line: string?, accent: string?, build: () -> Items }

local DEFS: { [string]: Def } = {}

IconData.NAMES = {
	"coin",
	"hammer",
	"hammers",
	"material",
	"profile",
	"train",
	"power",
	"impact",
	"target",
	"star",
	"bolt",
	"shield",
	"chest",
	"lock",
	"check",
	"close",
	"ruler",
	"nail",
	"flag",
	"search",
	"tap",
	"back",
	"down",
	"plus",
	"play",
	"stop",
	"sparkle",
	"mouse",
	"pause",
	"home",
	"bars",
	"clover",
	"clock",
	"grid",
	"next",
	"block",
	"cube",
	"cubes",
	"arrowdown",
	"layers",
	"sprig",
	"potion",
	"stall",
	"wheel",
	"podium",
	"rings",
	"through",
	"crown",
	"retry",
	"robux",
}

DEFS.coin = {
	line = GOLD_DARK,
	accent = GOLD,
	build = function()
		return join(
			F(circ(12, 12, 9.5)),
			S(circle(12, 12, 9)),
			S(circle(12, 12, 5.5), 1.75),
			S("O 12 12 7.25 200 250", 1.25, "shine")
		)
	end,
}

-- An upright claw hammer (head at the top, claw on the left), tilted by callers.
local HAMMER_HEAD = "M 9 3.25 H 17.5 Q 18.75 3.25 18.75 4.5 V 7.75 Q 18.75 9 17.5 9 H 9 "
	.. "C 7.5 9 6 9.75 4.5 11.25 C 4.25 8.25 6.25 3.25 9 3.25 Z"

local function hammerUpright(): Items
	return join(
		F(rect(11, 9, 2, 12.75)),
		F(rect(9.75, 4.25, 8, 3.75)),
		F(circ(8.75, 6.1, 1.9)),
		F(bar(8.5, 6.4, 6, 7.75, 2.2)),
		S("M 10.25 9 V 20.75 A 1.75 1.75 0 0 0 13.75 20.75 V 9"),
		S(HAMMER_HEAD)
	)
end

DEFS.hammer = {
	build = function()
		return move(-1.3, 0.6, rot(45, 12, 12, hammerUpright()))
	end,
}

DEFS.hammers = {
	build = function()
		local left = rot(
			-45,
			12,
			12,
			join(
				F(rect(11.125, 8.5, 1.75, 12.25)),
				F(rect(9.5, 4, 5, 3)),
				S("M 10.375 8 V 19.875 A 1.625 1.625 0 0 0 13.625 19.875 V 8"),
				S(rrect(8.5, 3, 7, 5, 1.25))
			)
		)
		return join(left, flip(12, left))
	end,
}

-- Fills a triangle with a right angle at its apex (x, y), 45 degree sides and
-- height h: a diamond (a square turned 45 degrees) for the top half, two for
-- the side wedges, and a bar along the base. What is left is under the outline.
local function rightTriangleFill(x: number, y: number, h: number): Items
	local a = h / 2
	local b = h / 4
	local s2 = math.sqrt(2)
	local reach = h - 3.6
	return join(
		F(box(x, y + a, a * s2, a * s2, 45)),
		F(box(x - a, y + a + b, b * s2, b * s2, 45)),
		F(box(x + a, y + a + b, b * s2, b * s2, 45)),
		F(bar(x - reach, y + h - 1.7, x + reach, y + h - 1.7, 1.4))
	)
end

DEFS.material = {
	build = function()
		return join(
			rightTriangleFill(12, 2.5, 5),
			rightTriangleFill(12, 5.5, 7),
			rightTriangleFill(12, 9, 8.5),
			F(rect(11, 17, 2, 4)),
			S(poly({
				12,
				2.5,
				17,
				7.5,
				14,
				7.5,
				19,
				12.5,
				15.5,
				12.5,
				20.5,
				17.5,
				13.75,
				17.5,
				13.75,
				21.5,
				10.25,
				21.5,
				10.25,
				17.5,
				3.5,
				17.5,
				8.5,
				12.5,
				5,
				12.5,
				10,
				7.5,
				7,
				7.5,
			}))
		)
	end,
}

DEFS.profile = {
	build = function()
		return join(
			F(circ(12, 8, 4.25)),
			F(rect(4.5, 15, 15, 6, 4.5)),
			F(rect(4.5, 18, 15, 3)),
			S(circle(12, 8, 4.25)),
			S("M 4.5 21 V 19.5 A 4.5 4.5 0 0 1 9 15 H 15 A 4.5 4.5 0 0 1 19.5 19.5 V 21 Z")
		)
	end,
}

DEFS.train = {
	build = function()
		return zoom(
			0.92,
			12,
			12,
			(
				join(
					S("M 7 12 H 17", 2.5),
					F(rect(5, 6, 3.5, 12)),
					F(rect(15.5, 6, 3.5, 12)),
					F(rect(2, 8.5, 3, 7)),
					F(rect(19, 8.5, 3, 7)),
					S(rrect(5, 6, 3.5, 12, 1.25)),
					S(rrect(15.5, 6, 3.5, 12, 1.25)),
					S(rrect(2, 8.5, 3, 7, 1)),
					S(rrect(19, 8.5, 3, 7, 1))
				)
			)
		)
	end,
}

-- A flexed arm: shoulder cut on the left, bicep bulge, forearm rising from the
-- elbow to a round fist that is wider than the wrist.
DEFS.power = {
	build = function()
		return move(
			0.4,
			0.9,
			zoom(
				0.95,
				12,
				12,
				join(
					F(rect(4, 12.5, 15.25, 7)),
					F(circ(8.5, 12.1, 3.2)),
					F(circ(6, 12.4, 2)),
					F(circ(6.6, 10.9, 1.6)),
					F(circ(11.1, 10.7, 1.2)),
					F(rect(14.75, 9.5, 4.5, 7)),
					F(box(16.4, 9.1, 3.6, 3.6, 0)),
					F(circ(16, 5.25, 2.6)),
					F(bar(13.4, 5.25, 14, 7.25, 1.8)),
					S(
						"M 3 20.5 V 13.5 C 3 10 5.5 8 8.5 8 C 11 8 12.75 9.5 13.25 11.75 "
							.. "C 13.5 10.5 13.75 9.5 13.75 8.75 C 12.25 8.25 11.75 6.75 12 5.25 "
							.. "C 12.25 3 14 1.75 16 1.75 C 18.25 1.75 19.75 3.25 19.75 5.25 "
							.. "C 19.75 6.75 19.25 7.75 18.5 8.5 C 19.5 10 20.25 12 20.25 15 "
							.. "C 20.25 18.5 18.25 20.5 15.5 20.5 H 3 Z"
					),
					S("M 13.25 11.75 C 12.75 13 11.75 13.75 10.5 14", 1.5)
				)
			)
		)
	end,
}

DEFS.impact = {
	build = function()
		local items = F(circ(12, 12, 5.5))
		for k = 0, 7 do
			local a = math.rad(-90 + 11.25 + k * 45)
			items = join(items, F(bar(12, 12, 12 + 6 * math.cos(a), 12 + 6 * math.sin(a), 3)))
		end
		return zoom(
			0.92,
			12,
			12,
			(join(items, S(poly(starPts(12, 12, 8, 10.5, 5.5, -90 + 11.25)))))
		)
	end,
}

DEFS.target = {
	build = function()
		return join(
			F(circ(12, 12, 5)),
			S(circle(12, 12, 9)),
			S(circle(12, 12, 5)),
			F(circ(12, 12, 1.75), "line")
		)
	end,
}

DEFS.star = {
	line = GOLD_DARK,
	accent = GOLD,
	build = function()
		local cx, cy = 12, 12.6
		local items = F(circ(cx, cy, 4.3))
		for k = 0, 4 do
			local deg = -90 + 72 * k
			local a = math.rad(deg)
			items =
				join(items, F(box(cx + 5.8 * math.cos(a), cy + 5.8 * math.sin(a), 4.6, 2.6, deg)))
		end
		return join(items, S(poly(starPts(cx, cy, 5, 10, 4.6, -90))))
	end,
}

DEFS.bolt = {
	build = function()
		return zoom(
			0.93,
			12,
			12,
			(
				join(
					F(bar(11.4, 6.3, 8.9, 11.4, 2.4)),
					F(box(12, 12, 9.5, 2.6, -3)),
					F(bar(12.6, 17.6, 15.1, 12.6, 2.4)),
					S(poly({ 4.5, 13.5, 13.5, 2, 11.5, 10, 19.5, 10, 10.5, 22, 12.5, 14 }))
				)
			)
		)
	end,
}

DEFS.shield = {
	build = function()
		local d = 6.1 * math.sqrt(2)
		return join(
			F(rect(5.5, 5.5, 13, 8)),
			F(box(12, 13.5, d, d, 45)),
			F(bar(8.6, 5.1, 15.4, 5.1, 2)),
			F(circ(12, 4.4, 1.2)),
			S(
				"M 12 2.5 C 14.5 4.25 17 5 19.5 5 V 13.5 L 12 21 L 4.5 13.5 V 5 C 7 5 9.5 4.25 12 2.5 Z"
			)
		)
	end,
}

DEFS.chest = {
	build = function()
		return join(
			F(rect(4, 9, 16, 10.5)),
			F(rect(4, 4.5, 16, 6.5, 3.5)),
			S(
				"M 3 10 C 3 6 5.5 3.5 9 3.5 H 15 C 18.5 3.5 21 6 21 10 V 18.5 Q 21 20.5 19 20.5 H 5 Q 3 20.5 3 18.5 Z"
			),
			S("M 3 10.5 H 21"),
			F(rect(10, 8.25, 4, 5, 1), "line"),
			F(circ(12, 10.4, 0.85))
		)
	end,
}

DEFS.lock = {
	line = CREAM,
	accent = WOOD,
	build = function()
		return join(
			S("M 7.5 11 V 7.5 A 4.5 4.5 0 0 1 16.5 7.5 V 11", 2.5),
			F(rect(4, 10, 16, 12, 2.5), "line"),
			F(circ(12, 15, 1.75)),
			F(bar(12, 15, 12, 18, 1.5))
		)
	end,
}

DEFS.check = {
	line = CREAM,
	accent = GREEN,
	build = function()
		return join(F(circ(12, 12, 10)), S("M 7.5 12.5 L 10.5 15.5 L 16.5 9", 2.5))
	end,
}

DEFS.close = {
	build = function()
		return S("M 6 6 L 18 18 M 18 6 L 6 18", 2.5)
	end,
}

DEFS.ruler = {
	build = function()
		return rot(
			-45,
			12,
			12,
			join(
				F(rect(2, 8, 20, 8)),
				S(rrect(2, 8, 20, 8, 1.5)),
				S("M 6 8 V 11 M 10 8 V 12.5 M 14 8 V 11 M 18 8 V 12.5", 1.75)
			)
		)
	end,
}

DEFS.nail = {
	build = function()
		return move(
			-2.35,
			1.55,
			zoom(
				0.95,
				14.37,
				10.43,
				rot(
					35,
					12,
					12,
					join(
						F(bar(12, 7, 12, 16, 1.5)),
						F(rect(6.5, 3.5, 11, 1.5)),
						S("M 10.25 6 V 16 L 12 21.5 L 13.75 16 V 6"),
						S(rrect(5.5, 2.5, 13, 3.5, 1.5))
					)
				)
			)
		)
	end,
}

DEFS.flag = {
	build = function()
		local items = F(rect(5, 3.5, 15, 10))
		for row = 0, 1 do
			for col = 0, 2 do
				if (row + col) % 2 == 0 then
					items = join(items, F(rect(5 + col * 5, 3.5 + row * 5, 5, 5), "line"))
				end
			end
		end
		return move(-0.5, -0.5, (join(items, S(rrect(5, 3.5, 15, 10, 1)), S("M 5 3.5 V 21.5"))))
	end,
}

-- three slabs stacked (the Materials kinds pill)
DEFS.layers = {
	build = function()
		return join(
			S("M 12 3.5 L 20.5 8 L 12 12.5 L 3.5 8 Z", 2),
			S("M 3.5 12 L 12 16.5 L 20.5 12", 2),
			S("M 3.5 16 L 12 20.5 L 20.5 16", 2)
		)
	end,
}

-- a stem with three leaves (beside the Materials title)
DEFS.sprig = {
	build = function()
		return join(
			S("M 5 21.5 C 8.5 18 11.5 14.5 13 9.5", 1.75),
			F(box(6.5, 12.5, 7.5, 3.6, 43, 1.8)),
			F(box(13, 7, 7.5, 3.6, -84, 1.8)),
			F(box(17.6, 14.2, 7, 3.4, -24, 1.7))
		)
	end,
}

DEFS.search = {
	build = function()
		return move(
			-0.45,
			-0.45,
			(
				join(
					S(circle(10.5, 10.5, 6.5), 2.25),
					S("M 15.5 15.5 L 20.5 20.5", 3),
					S("O 10.5 10.5 3.75 195 265", 1.75, "shine")
				)
			)
		)
	end,
}

DEFS.tap = {
	build = function()
		return move(
			-0.15,
			0.25,
			zoom(
				0.93,
				12,
				12,
				(
					join(
						F(bar(10, 6.5, 10, 13, 2.2)),
						F(rect(8.75, 11, 9.75, 9.5)),
						F(bar(6.4, 15.3, 9.6, 18.4, 2.1)),
						F(circ(9.25, 15, 1.25)),
						F(circ(11.4, 11.6, 1.2)),
						S(
							"M 8 6 A 2 2 0 0 1 12 6 V 10.5 H 17 A 2.5 2.5 0 0 1 19.5 13 V 17 C 19.5 19.5 17.5 21.5 15 21.5 "
								.. "H 11.5 C 9.75 21.5 8.75 20.75 7.75 19.5 L 5.25 16.25 C 4.5 15.25 4.75 13.5 6.25 13.5 "
								.. "C 7 13.5 7.5 14 8 14.5 Z"
						),
						S("M 14.75 10.75 V 13 M 17.25 11 V 13", 1.5),
						S("O 10 6 4.25 205 335", 1.75)
					)
				)
			)
		)
	end,
}

DEFS.back = {
	build = function()
		return S("M 15 5 L 8 12 L 15 19", 2.5)
	end,
}

DEFS.down = {
	build = function()
		return S("M 5 9 L 12 16 L 19 9", 2.5)
	end,
}

DEFS.plus = {
	build = function()
		return S("M 12 5 V 19 M 5 12 H 19", 2.5)
	end,
}

DEFS.play = {
	build = function()
		return join(
			F(circ(11.4, 12, 3.3)),
			F(bar(9.2, 7, 9.2, 17, 2)),
			F(bar(9.54, 8.02, 14.97, 11.41, 1.8)),
			F(bar(9.54, 15.98, 14.97, 12.59, 1.8)),
			F(bar(12, 12, 16.3, 12, 2.4)),
			S(poly({ 7.5, 4.5, 19.5, 12, 7.5, 19.5 }))
		)
	end,
}

DEFS.stop = {
	build = function()
		return join(F(rect(5.5, 5.5, 13, 13, 3)), S(rrect(5.5, 5.5, 13, 13, 3)))
	end,
}

-- A four-point sparkle: concave sides pinched toward the centre.
local function spark(cx: number, cy: number, r: number): string
	local k = r * 0.12
	local function p(x: number, y: number): string
		return `{fmt(cx + x)} {fmt(cy + y)}`
	end
	return `M {p(0, -r)} C {p(k, -k)} {p(k, -k)} {p(r, 0)} C {p(k, k)} {p(k, k)} {p(0, r)} `
		.. `C {p(-k, k)} {p(-k, k)} {p(-r, 0)} C {p(-k, -k)} {p(-k, -k)} {p(0, -r)} Z`
end

DEFS.sparkle = {
	build = function()
		return zoom(
			0.94,
			12,
			12,
			(
				join(
					F(box(10.5, 13.5, 4.5, 4.5, 45)),
					F(bar(10.5, 7, 10.5, 20, 2)),
					F(bar(4, 13.5, 17, 13.5, 2)),
					S(spark(10.5, 13.5, 8.5)),
					S(spark(18.5, 5.5, 3.5), 1.75),
					F(circ(18.5, 5.5, 0.8), "line")
				)
			)
		)
	end,
}

-- A mouse, as on the mockup's STRIKE button: a rounded body split into two
-- buttons, with the palm below them filled in (a straight strip under the
-- split, then a rounded one for the bottom; the outline covers their edges).
DEFS.mouse = {
	accent = "#C9B6BC",
	build = function()
		return join(
			F(rect(6.25, 10.4, 11.5, 6)),
			F(rect(6.25, 10.4, 11.5, 11.1, 5.75)),
			S(rrect(6.25, 2.5, 11.5, 19, 5.75)),
			S("M 12 2.5 V 10.4 M 6.25 10.4 H 17.75")
		)
	end,
}

-- Two upright bars, as on the mockup's round pause button.
DEFS.pause = {
	build = function()
		return join(
			F(rect(7.4, 6.2, 3.3, 11.6, 0.7), "line"),
			F(rect(13.3, 6.2, 3.3, 11.6, 0.7), "line")
		)
	end,
}

DEFS.home = {
	build = function()
		return join(
			F(rect(6.5, 11, 11, 9.5)),
			F(rect(10.1, 14.4, 3.8, 6.1), "line"),
			S("M 2.75 11.75 L 12 3.75 L 21.25 11.75", 2.5),
			S("M 6 10 V 20.5 H 18 V 10", 2.25)
		)
	end,
}

DEFS.bars = {
	build = function()
		return join(
			F(rect(3.5, 13, 4.5, 7.5, 1)),
			F(rect(9.75, 8.5, 4.5, 12, 1)),
			F(rect(16, 3.5, 4.5, 17, 1)),
			S(rrect(3.5, 13, 4.5, 7.5, 1), 1.5),
			S(rrect(9.75, 8.5, 4.5, 12, 1), 1.5),
			S(rrect(16, 3.5, 4.5, 17, 1), 1.5)
		)
	end,
}

DEFS.clover = {
	line = "#3E7F26",
	accent = GREEN,
	build = function()
		return join(
			S("M 12 12 C 12.4 15.5 13.5 18.5 16.5 21", 2),
			F(circ(8.6, 8.4, 3.7)),
			F(circ(15.4, 8.4, 3.7)),
			F(circ(8.6, 14.2, 3.7)),
			F(circ(15.4, 14.2, 3.7))
		)
	end,
}

DEFS.clock = {
	build = function()
		return join(
			F(circ(12, 12, 8.5), "accent", 0.55),
			S(circle(12, 12, 8.5), 2.25),
			S("M 12 7 V 12 L 15.5 14.25", 2)
		)
	end,
}

-- a round flask with a cork: the liquid in the accent, a shine on the glass
DEFS.potion = {
	build = function()
		return join(
			F(circ(12, 15.2, 6.3), "line", 0.75),
			F(circ(12, 16.4, 4.7), "accent"),
			F(rect(10.6, 5, 2.8, 5), "line", 0.75),
			F(rect(9.6, 2, 4.8, 2.6, 0.8), "line"),
			S("M 10.5 4.6 V 9.1 A 6.6 6.6 0 1 0 13.5 9.1 V 4.6"),
			S("O 12 15.2 4.4 205 250", 1.4, "shine")
		)
	end,
}

-- a market stall: a striped awning with a scalloped edge over a counter
DEFS.stall = {
	accent = "#E8553F",
	build = function()
		return join(
			F(rect(3, 3.5, 18, 5.5, 1.2), "line"),
			F(rect(6.6, 3.5, 3.6, 5.5), "accent"),
			F(rect(13.8, 3.5, 3.6, 5.5), "accent"),
			F(circ(4.8, 9, 1.8), "line"),
			F(circ(8.4, 9, 1.8), "accent"),
			F(circ(12, 9, 1.8), "line"),
			F(circ(15.6, 9, 1.8), "accent"),
			F(circ(19.2, 9, 1.8), "line"),
			F(bar(5, 11, 5, 15, 1.6)),
			F(bar(19, 11, 19, 15, 1.6)),
			F(rect(3, 14.5, 18, 6, 1.2), "line")
		)
	end,
}

-- a prize wheel: eight spokes on a filled disc, a hub, a pointer on top
DEFS.wheel = {
	accent = "#E8553F",
	build = function()
		local cx, cy = 12, 13
		local items = F(circ(cx, cy, 8.4), "accent", 0.85)
		for k = 0, 3 do
			items = join(items, F(box(cx, cy, 16.4, 1.5, 45 * k)))
		end
		return join(
			items,
			S(circle(cx, cy, 8.4), 2.2),
			F(circ(cx, cy, 2.4), "line"),
			F(box(12, 3.4, 3.6, 3.6, 45, 0.6), "line")
		)
	end,
}

-- the Stats tab: a winners' podium, the middle step tallest, a star over it
DEFS.podium = {
	accent = GOLD,
	build = function()
		return join(
			F(rect(2.4, 13.6, 6.2, 8.2, 1.2), "line"),
			F(rect(8.4, 9.8, 7.2, 12, 1.2)),
			F(rect(15.4, 15.8, 6.2, 6, 1.2), "line"),
			F(circ(12, 5.6, 2)),
			S(poly(starPts(12, 5.4, 5, 4.3, 2, -90)), 1.4)
		)
	end,
}

-- the Rings tab: the end of a cut log, its bark and two growth rings, a
-- dark pith and one short crack in from the bark
DEFS.rings = {
	accent = "#C88A4A",
	build = function()
		return join(
			F(circ(12, 12, 9.2), "accent"),
			S(circle(12, 12, 9.4), 2.6),
			S("O 12 12 5.6 -60 250", 1.8),
			F(circ(12, 12, 2.1), "line"),
			S("M 18.4 5.6 L 15.4 8.6", 1.8)
		)
	end,
}

-- two arrowheads down, one after the other: a blow going on through
-- (Follow-Through)
DEFS.through = {
	build = function()
		return S("M 5.5 5 L 12 11 L 18.5 5 M 5.5 13 L 12 19 L 18.5 13", 2.75)
	end,
}

-- a crown: three points with a gem on each, over a band
DEFS.crown = {
	line = GOLD_DARK,
	accent = GOLD,
	build = function()
		return join(
			F(rect(5.4, 11, 13.2, 6.5), "accent"),
			S("M 4.6 17.5 L 3.6 8 L 8.6 12 L 12 5.6 L 15.4 12 L 20.4 8 L 19.4 17.5 Z", 2),
			F(rect(4.4, 17, 15.2, 3.4, 1), "line"),
			F(circ(3.6, 7.4, 1.7), "line"),
			F(circ(12, 5, 1.7), "line"),
			F(circ(20.4, 7.4, 1.7), "line")
		)
	end,
}

-- a round arrow going clockwise, its head at the top right: a lost nail
-- brought back (the Robux Shop's retry credits)
DEFS.retry = {
	build = function()
		return join(
			S("O 12 12.4 7.2 20 300", 2.6),
			S("M 15.15 1.75 L 16.99 6.96 L 11.55 7.98", 2.6)
		)
	end,
}

-- Robux: a hexagon ring round a small rounded square (on the Robux buttons)
DEFS.robux = {
	build = function()
		return join(
			S(poly({ 12, 3.4, 19.45, 7.7, 19.45, 16.3, 12, 20.6, 4.55, 16.3, 4.55, 7.7 }), 2.4),
			F(box(12, 12, 6.4, 6.4, 0, 1.4), "line")
		)
	end,
}

DEFS.grid = {
	build = function()
		return join(
			F(rect(3.5, 3.5, 7.5, 7.5, 1.5), "line"),
			F(rect(13, 3.5, 7.5, 7.5, 1.5), "line"),
			F(rect(3.5, 13, 7.5, 7.5, 1.5), "line"),
			F(rect(13, 13, 7.5, 7.5, 1.5), "line")
		)
	end,
}

-- a slab of material seen from the front, its lit top in the accent's shine
DEFS.block = {
	build = function()
		return join(
			F(rect(3.5, 6, 17, 13.5, 2)),
			F(rect(3.5, 4.5, 17, 4.5, 1.5), "shine"),
			S(rrect(3.5, 4.5, 17, 15, 2)),
			S("M 3.5 9 H 20.5", 1.75),
			S("M 9 13 L 11 14.5 M 14 12 L 16.5 13", 1.5)
		)
	end,
}

-- a block seen from above a corner, a glint of the accent on its top
local CUBE = "M 12 3 L 20 7.5 V 16.5 L 12 21 L 4 16.5 V 7.5 Z"
local function cube(): Items
	return join(
		S("M 7.5 7.5 L 12 5 L 16.5 7.5", 1.5, "accent"),
		S(CUBE, 2),
		S("M 4 7.5 L 12 12 L 20 7.5 M 12 12 V 21", 1.75)
	)
end

DEFS.cube = {
	build = cube,
}

DEFS.cubes = {
	build = function()
		return join(
			move(-4.4, 3.6, zoom(0.55, 12, 12, cube())),
			move(4.4, 3.6, zoom(0.55, 12, 12, cube())),
			move(0, -3.8, zoom(0.55, 12, 12, cube()))
		)
	end,
}

DEFS.arrowdown = {
	build = function()
		return S("M 12 4 V 19 M 6 13.5 L 12 19.5 L 18 13.5", 2.5)
	end,
}

DEFS.next = {
	build = function()
		return S("M 9 5 L 16 12 L 9 19", 2.5)
	end,
}

---------------------------------------------------------------------------
-- Compilation
---------------------------------------------------------------------------
local function startDir(s: Seg): (number, number)
	local dx, dy = s[3] - s[1], s[4] - s[2]
	if dx * dx + dy * dy < EPS then
		dx, dy = s[5] - s[1], s[6] - s[2]
	end
	if dx * dx + dy * dy < EPS then
		dx, dy = s[7] - s[1], s[8] - s[2]
	end
	return dx, dy
end

local function endDir(s: Seg): (number, number)
	local dx, dy = s[7] - s[5], s[8] - s[6]
	if dx * dx + dy * dy < EPS then
		dx, dy = s[7] - s[3], s[8] - s[4]
	end
	if dx * dx + dy * dy < EPS then
		dx, dy = s[7] - s[1], s[8] - s[2]
	end
	return dx, dy
end

-- True when the direction changes enough that a bevel join would show.
local function isCorner(ax: number, ay: number, bx: number, by: number): boolean
	local la = math.sqrt(ax * ax + ay * ay)
	local lb = math.sqrt(bx * bx + by * by)
	if la < EPS or lb < EPS then
		return true
	end
	return (ax * bx + ay * by) / (la * lb) < math.cos(math.rad(8))
end

local function compile(name: string, def: Def): Icon
	local shapes: { Shape } = {}
	local layer = 0
	local lastRole: Role? = nil
	for _, it in def.build() do
		if it.role ~= lastRole then
			layer += 1
			lastRole = it.role
		end
		if it.kind == "path" then
			local segs = it.segs
			local n = #segs
			if n == 0 then
				continue
			end
			if n + 1 > IconData.MAX_POINTS then
				error(`IconData: {name} has a path with {n + 1} points (max {IconData.MAX_POINTS})`)
			end
			local points: { ControlPoint } = {}
			for k = 1, n + 1 do
				local prev = segs[k - 1]
				local nextSeg = segs[k]
				local x, y
				if nextSeg then
					x, y = nextSeg[1], nextSeg[2]
				else
					x, y = prev[7], prev[8]
				end
				table.insert(points, {
					x = x,
					y = y,
					lx = if prev then prev[5] - prev[7] else 0,
					ly = if prev then prev[6] - prev[8] else 0,
					rx = if nextSeg then nextSeg[3] - nextSeg[1] else 0,
					ry = if nextSeg then nextSeg[4] - nextSeg[2] else 0,
				})
			end
			local path: PathShape =
				{ kind = "path", role = it.role, layer = layer, width = it.width, points = points }
			table.insert(shapes, path)

			local function dot(x: number, y: number)
				local d: DotShape =
					{ kind = "dot", role = it.role, layer = layer, width = it.width, x = x, y = y }
				table.insert(shapes, d)
			end
			-- Open ends get round caps. A closed path is still an open Path2D that
			-- returns to its start, so its seam gets a dot too (it hides any notch
			-- where the two butt ends meet).
			dot(segs[1][1], segs[1][2])
			if not it.closed then
				dot(segs[n][7], segs[n][8])
			end
			-- Sharp corners get round joins.
			for k = 1, n - 1 do
				local ax, ay = endDir(segs[k])
				local bx, by = startDir(segs[k + 1])
				if isCorner(ax, ay, bx, by) then
					dot(segs[k][7], segs[k][8])
				end
			end
		else
			local r: RectShape = {
				kind = "rect",
				role = it.role,
				layer = layer,
				x = it.x,
				y = it.y,
				w = it.w,
				h = it.h,
				radius = math.min(it.radius, it.w / 2, it.h / 2),
				rotation = it.rotation,
				alpha = it.alpha,
			}
			table.insert(shapes, r)
		end
	end
	return {
		name = name,
		line = def.line or IconData.DEFAULT_LINE,
		accent = def.accent or IconData.DEFAULT_ACCENT,
		shapes = shapes,
	}
end

local cache: { [string]: Icon } = {}

-- The compiled icon, or nil for an unknown name.
function IconData.get(name: string): Icon?
	local hit = cache[name]
	if hit then
		return hit
	end
	local def = DEFS[name]
	if not def then
		return nil
	end
	local icon = compile(name, def)
	cache[name] = icon
	return icon
end

function IconData.has(name: string): boolean
	return DEFS[name] ~= nil
end

return IconData
