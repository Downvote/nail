--!strict
-- Close-up detail for the bench's centrepieces, drawn with UI on SurfaceGuis
-- laid over a part's faces: soft painted bands of grain, board seams and
-- the odd knot on wood; speckle, pits and cracks on stone; brushed lines, scratches and
-- bolts on metal; veins and glints on crystal; rust, pits and scuffs on a
-- hammer head; and soft contact shading where faces meet. Blobs and shading
-- are real gradients (radial, elliptical or linear UIGradients), lines are
-- crisp. A seeded random lays it all out, so a material always looks the
-- same.
--
-- Client only, and only on your own bench: it's a lot of small instances.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)

type MaterialDef = Types.MaterialDef

local Surface = {}

local PIXELS = 48 -- per stud

type Canvas = { gui: SurfaceGui, w: number, h: number, rng: Random }

-- The size in studs of `part`'s `face`, as (across, up) on its SurfaceGui.
local function faceSize(part: BasePart, face: Enum.NormalId): (number, number)
	local s = part.Size
	if face == Enum.NormalId.Top or face == Enum.NormalId.Bottom then
		return s.X, s.Z
	elseif face == Enum.NormalId.Left or face == Enum.NormalId.Right then
		return s.Z, s.Y
	end
	return s.X, s.Y
end

local function canvas(part: BasePart, face: Enum.NormalId, seed: number): Canvas
	local w, h = faceSize(part, face)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Detail"
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = PIXELS
	gui.LightInfluence = 1
	gui.ClipsDescendants = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = part
	return { gui = gui, w = w * PIXELS, h = h * PIXELS, rng = Random.new(seed) }
end

local function frame(c: Canvas, x: number, y: number, w: number, h: number, z: number?): Frame
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromOffset(x, y)
	f.Size = UDim2.fromOffset(w, h)
	f.BorderSizePixel = 0
	f.ZIndex = z or 1
	f.Parent = c.gui
	return f
end

local function gradient(
	parent: GuiObject,
	kind: Enum.GradientType,
	fade: NumberSequence,
	rotation: number?
)
	local g = Instance.new("UIGradient")
	g.Type = kind
	g.Transparency = fade
	g.Rotation = rotation or 0
	g.Parent = parent
end

-- Transparency out from the middle of a blob: a soft, roughly Gaussian
-- falloff from `peak`.
local falloffs: { [number]: NumberSequence } = {}
local function falloff(peak: number): NumberSequence
	local key = math.floor(peak * 100 + 0.5)
	local cached = falloffs[key]
	if cached then
		return cached
	end
	local points = {}
	for i = 0, 8 do
		local r = i / 8
		local strength = math.exp(-3.5 * r * r) * (1 - r ^ 4)
		table.insert(points, NumberSequenceKeypoint.new(r, 1 - (1 - peak) * strength))
	end
	local made = NumberSequence.new(points)
	falloffs[key] = made
	return made
end

-- A ring: clear inside, `peak` near the rim, clear at the rim.
local function ringFade(peak: number): NumberSequence
	return NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.55, 1),
		NumberSequenceKeypoint.new(0.78, peak),
		NumberSequenceKeypoint.new(0.86, peak),
		NumberSequenceKeypoint.new(1, 1),
	})
end

-- A line that fades in and out along its length.
local function fadeAlong(peak: number): NumberSequence
	return NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.2, peak),
		NumberSequenceKeypoint.new(0.8, peak),
		NumberSequenceKeypoint.new(1, 1),
	})
end

local function line(
	c: Canvas,
	x0: number,
	y0: number,
	x1: number,
	y1: number,
	thickness: number,
	color: Color3,
	transparency: number,
	soft: boolean?
): Frame
	local dx, dy = x1 - x0, y1 - y0
	local f = frame(c, (x0 + x1) / 2, (y0 + y1) / 2, math.sqrt(dx * dx + dy * dy), thickness, 2)
	f.Rotation = math.deg(math.atan2(dy, dx))
	f.BackgroundColor3 = color
	if soft then
		f.BackgroundTransparency = 0
		gradient(f, Enum.GradientType.Linear, fadeAlong(transparency))
	else
		f.BackgroundTransparency = transparency
	end
	return f
end

local function blob(
	c: Canvas,
	x: number,
	y: number,
	w: number,
	h: number,
	color: Color3,
	peak: number,
	rotation: number?
): Frame
	local f = frame(c, x, y, w, h, 1)
	f.Rotation = rotation or 0
	f.BackgroundColor3 = color
	f.BackgroundTransparency = 0
	gradient(
		f,
		if w == h then Enum.GradientType.Radial else Enum.GradientType.Elliptical,
		falloff(peak)
	)
	return f
end

local function ring(
	c: Canvas,
	x: number,
	y: number,
	w: number,
	h: number,
	color: Color3,
	peak: number
)
	local f = frame(c, x, y, w, h, 1)
	f.BackgroundColor3 = color
	f.BackgroundTransparency = 0
	gradient(
		f,
		if w == h then Enum.GradientType.Radial else Enum.GradientType.Elliptical,
		ringFade(peak)
	)
end

-- Shading across the whole face: `fade` runs from the top of the canvas to
-- the bottom (rotation 90) or from left to right (rotation 0).
local function shade(c: Canvas, color: Color3, fade: NumberSequence, rotation: number)
	local f = frame(c, c.w / 2, c.h / 2, c.w, c.h, 3)
	f.BackgroundColor3 = color
	f.BackgroundTransparency = 0
	gradient(f, Enum.GradientType.Linear, fade, rotation)
end

-- Darker toward the bottom edge, where the face meets what it sits on.
local CONTACT = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.5, 1),
	NumberSequenceKeypoint.new(1, 0.35),
})

-- A jagged crack from (x, y), wandering along `angle` (radians), with a
-- couple of short branches.
local function crack(
	c: Canvas,
	x: number,
	y: number,
	angle: number,
	length: number,
	color: Color3,
	transparency: number
)
	local rng = c.rng
	local steps = math.max(3, math.floor(length / 14))
	local step = length / steps
	for k = 1, steps do
		angle += rng:NextNumber(-0.5, 0.5)
		local nx, ny = x + math.cos(angle) * step, y + math.sin(angle) * step
		local width = 2.2 * (1 - 0.6 * k / steps)
		line(c, x, y, nx, ny, width, color, transparency)
		if k > 1 and rng:NextNumber() < 0.3 then
			local side = angle
				+ (if rng:NextNumber() < 0.5 then 1 else -1) * rng:NextNumber(0.6, 1.1)
			line(
				c,
				nx,
				ny,
				nx + math.cos(side) * step * 0.6,
				ny + math.sin(side) * step * 0.6,
				1.1,
				color,
				transparency + 0.1
			)
		end
		x, y = nx, ny
	end
end

local function lighter(color: Color3, amount: number): Color3
	return color:Lerp(Color3.new(1, 1, 1), amount)
end

local function darker(color: Color3, amount: number): Color3
	return color:Lerp(Color3.new(0, 0, 0), amount)
end

---------------------------------------------------------------------------
-- Wood
---------------------------------------------------------------------------
-- Warm darks: wood shadows go toward a reddish umber, not grey.
local UMBER = Color3.fromHex("#5C2E14")
local HONEY = Color3.fromHex("#FFD9A0")

local function woodDark(base: Color3, amount: number): Color3
	return base:Lerp(UMBER, amount)
end

local function woodLight(base: Color3, amount: number): Color3
	return base:Lerp(HONEY, amount)
end

-- Broad, soft streaks of lighter and darker wood running along the board,
-- like loose strokes of paint.
local function bands(c: Canvas, base: Color3, count: number)
	local rng = c.rng
	for _ = 1, count do
		local length = rng:NextNumber(0.3, 0.8) * c.w
		local x = rng:NextNumber(0.1, 0.9) * c.w
		local y = rng:NextNumber(0.05, 0.95) * c.h
		local tall = rng:NextNumber(0.05, 0.16) * c.h + 4
		local color = if rng:NextNumber() < 0.55 then woodDark(base, 0.35) else woodLight(base, 0.4)
		blob(c, x, y, length, tall, color, rng:NextNumber(0.72, 0.86))
	end
end

-- Fine streaks of grain along the board, soft at both ends.
local function grain(c: Canvas, base: Color3, count: number)
	local rng = c.rng
	for _ = 1, count do
		local y = rng:NextNumber(0.04, 0.96) * c.h
		local length = rng:NextNumber(0.2, 0.6) * c.w
		local x = rng:NextNumber(0, c.w - length)
		local dark = rng:NextNumber() < 0.6
		local color = if dark then woodDark(base, 0.45) else woodLight(base, 0.45)
		local tilt = rng:NextNumber(-0.01, 0.01) * length
		line(
			c,
			x,
			y,
			x + length,
			y + tilt,
			rng:NextNumber(1.2, 2.6),
			color,
			rng:NextNumber(0.7, 0.86),
			true
		)
	end
end

-- A long, shallow check along the grain: a soft dark line with a catch of
-- light under it, fading in and out.
local function check(c: Canvas, base: Color3, x: number, y: number, length: number)
	local rng = c.rng
	local tilt = rng:NextNumber(-0.015, 0.015) * length
	line(c, x, y, x + length, y + tilt, 2, woodDark(base, 0.6), 0.5, true)
	line(c, x, y + 2.2, x + length, y + 2.2 + tilt, 1.2, woodLight(base, 0.5), 0.65, true)
end

-- Lengthwise joints between boards at the given heights (0..1), each a dark
-- groove with a catch of light on its lower lip, and each board a shade
-- apart from the next.
local function seams(c: Canvas, base: Color3, at: { number })
	local rng = c.rng
	local edges = { 0 }
	for _, v in at do
		table.insert(edges, v)
	end
	table.insert(edges, 1)
	for k = 1, #edges - 1 do
		local y0, y1 = edges[k] * c.h, edges[k + 1] * c.h
		local tint = if rng:NextNumber() < 0.5 then woodDark(base, 0.25) else woodLight(base, 0.25)
		local band = frame(c, c.w / 2, (y0 + y1) / 2, c.w, y1 - y0, 1)
		band.BackgroundColor3 = tint
		band.BackgroundTransparency = rng:NextNumber(0.8, 0.9)
	end
	for _, v in at do
		local y = v * c.h
		-- a soft shadowed groove, then the lit lip of the next board
		local groove = frame(c, c.w / 2, y, c.w, 7, 2)
		groove.BackgroundColor3 = woodDark(base, 0.65)
		groove.BackgroundTransparency = 0
		gradient(
			groove,
			Enum.GradientType.Linear,
			NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.45, 0.35),
				NumberSequenceKeypoint.new(0.6, 0.45),
				NumberSequenceKeypoint.new(1, 1),
			}),
			90
		)
		line(c, 0, y + 3.5, c.w, y + 3.5, 1.4, woodLight(base, 0.55), 0.5)
	end
	-- a butt joint or two, where one board ends and the next begins
	for k = 1, #edges - 1 do
		if rng:NextNumber() < 0.6 then
			local x = rng:NextNumber(0.12, 0.88) * c.w
			if math.abs(x - c.w / 2) > 50 then
				line(
					c,
					x,
					edges[k] * c.h + 2,
					x + rng:NextNumber(-2, 2),
					edges[k + 1] * c.h - 2,
					2.5,
					woodDark(base, 0.6),
					0.45
				)
			end
		end
	end
end

local function knots(c: Canvas, base: Color3, count: number)
	local rng = c.rng
	for _ = 1, count do
		local x = rng:NextNumber(0.06, 0.94) * c.w
		if math.abs(x - c.w / 2) < 60 then
			x += 140
		end
		local y = rng:NextNumber(0.2, 0.8) * c.h
		local w = rng:NextNumber(14, 26)
		local h = w * rng:NextNumber(0.45, 0.65)
		ring(c, x, y, w * 2.6, h * 2.2, woodDark(base, 0.4), 0.76)
		blob(c, x, y, w, h, woodDark(base, 0.55), 0.45)
	end
end

-- Old nail holes, each a soft rusty stain, kept clear of the nail.
local function nailHoles(c: Canvas, base: Color3, count: number)
	local rng = c.rng
	for _ = 1, count do
		local x = rng:NextNumber(0.05, 0.95) * c.w
		if math.abs(x - c.w / 2) < 70 then
			x = c.w / 2 + (if x < c.w / 2 then -1 else 1) * rng:NextNumber(90, 200)
		end
		local y = rng:NextNumber(0.15, 0.85) * c.h
		blob(c, x, y, 16, 16, Color3.fromHex("#7A4422"), 0.8)
		blob(c, x, y, 6, 6, woodDark(base, 0.75), 0.4)
	end
end

-- Hammer dents round where the nail goes in, from blows that missed.
local function dents(c: Canvas, base: Color3, count: number)
	local rng = c.rng
	for _ = 1, count do
		local x = c.w / 2 + rng:NextNumber(-150, 150)
		local y = rng:NextNumber(0.25, 0.75) * c.h
		local d = rng:NextNumber(18, 34)
		blob(c, x, y, d, d * rng:NextNumber(0.7, 1), woodDark(base, 0.4), 0.82)
	end
end

-- The plank's top: two boards' worth, with the seam toward the back.
local function woodTop(c: Canvas, base: Color3, rng: Random, holes: number)
	bands(c, base, 10)
	seams(c, base, { rng:NextNumber(0.3, 0.36) })
	grain(c, base, 22)
	knots(c, base, 1)
	nailHoles(c, base, holes)
	dents(c, base, 3)
end

local function woodFront(c: Canvas, base: Color3, rng: Random)
	bands(c, base, 7)
	grain(c, base, 16)
	check(
		c,
		base,
		rng:NextNumber(0.08, 0.3) * c.w,
		rng:NextNumber(0.3, 0.45) * c.h,
		rng:NextNumber(0.25, 0.4) * c.w
	)
	-- the edges a touch darker, worn by hands
	shade(
		c,
		woodDark(base, 0.5),
		NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.7),
			NumberSequenceKeypoint.new(0.08, 1),
			NumberSequenceKeypoint.new(0.92, 1),
			NumberSequenceKeypoint.new(1, 0.7),
		}),
		0
	)
	shade(c, UMBER, CONTACT, 90)
end

---------------------------------------------------------------------------
-- Stone, metal and crystal
---------------------------------------------------------------------------
local function speckle(c: Canvas, base: Color3, count: number)
	local rng = c.rng
	for _ = 1, count do
		local d = rng:NextNumber(2, 5)
		local color = if rng:NextNumber() < 0.6 then darker(base, 0.5) else lighter(base, 0.4)
		local dot = frame(c, rng:NextNumber() * c.w, rng:NextNumber() * c.h, d, d, 1)
		dot.BackgroundColor3 = color
		dot.BackgroundTransparency = rng:NextNumber(0.45, 0.8)
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = dot
	end
end

local function pits(c: Canvas, base: Color3, count: number)
	local rng = c.rng
	for _ = 1, count do
		local d = rng:NextNumber(6, 14)
		blob(
			c,
			rng:NextNumber() * c.w,
			rng:NextNumber() * c.h,
			d,
			d * rng:NextNumber(0.7, 1),
			darker(base, 0.6),
			0.35
		)
	end
end

local function stoneFace(c: Canvas, base: Color3, rng: Random, front: boolean)
	speckle(c, base, if front then 50 else 90)
	pits(c, base, if front then 6 else 12)
	-- chipped edges: dark bites along the long edges
	for _ = 1, 6 do
		local x = rng:NextNumber(0.03, 0.97) * c.w
		local y = if rng:NextNumber() < 0.5 then 0 else c.h
		blob(c, x, y, rng:NextNumber(20, 40), rng:NextNumber(10, 18), darker(base, 0.5), 0.45)
	end
	crack(
		c,
		rng:NextNumber(0.15, 0.35) * c.w,
		rng:NextNumber(0.2, 0.8) * c.h,
		rng:NextNumber(-0.4, 0.4),
		rng:NextNumber(0.18, 0.3) * c.w,
		darker(base, 0.7),
		0.2
	)
	crack(
		c,
		rng:NextNumber(0.65, 0.85) * c.w,
		rng:NextNumber(0.2, 0.8) * c.h,
		math.pi + rng:NextNumber(-0.4, 0.4),
		rng:NextNumber(0.12, 0.22) * c.w,
		darker(base, 0.7),
		0.25
	)
	if front then
		shade(c, Color3.new(0, 0, 0), CONTACT, 90)
	else
		dents(c, base, 3)
	end
end

-- Hex bolt heads: a dark rim, a lit dome.
local function bolt(c: Canvas, x: number, y: number, d: number, base: Color3)
	blob(c, x, y + d * 0.12, d * 1.5, d * 1.5, Color3.new(0, 0, 0), 0.55)
	local head = frame(c, x, y, d, d, 2)
	head.BackgroundColor3 = darker(base, 0.25)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = head
	local g = Instance.new("UIGradient")
	g.Type = Enum.GradientType.Radial
	g.Offset = Vector2.new(-0.18, -0.2)
	g.Color = ColorSequence.new(lighter(base, 0.75), darker(base, 0.35))
	g.Parent = head
end

local function metalFace(c: Canvas, base: Color3, rng: Random, front: boolean)
	-- brushed: fine lines along the length
	for _ = 1, if front then 22 else 40 do
		local y = rng:NextNumber() * c.h
		local length = rng:NextNumber(0.3, 0.9) * c.w
		local x = rng:NextNumber(0, c.w - length)
		local color = if rng:NextNumber() < 0.5 then lighter(base, 0.5) else darker(base, 0.4)
		line(c, x, y, x + length, y, 1, color, rng:NextNumber(0.7, 0.88), true)
	end
	-- scratches
	for _ = 1, 10 do
		local x, y = rng:NextNumber() * c.w, rng:NextNumber() * c.h
		local angle = rng:NextNumber(-0.6, 0.6)
			+ (if rng:NextNumber() < 0.5 then 0 else math.pi / 2)
		local length = rng:NextNumber(18, 70)
		line(
			c,
			x,
			y,
			x + math.cos(angle) * length,
			y + math.sin(angle) * length,
			1,
			lighter(base, 0.65),
			0.45,
			true
		)
	end
	-- bolts near the ends
	local inset = 0.06 * c.w
	local d = math.min(16, c.h * 0.22)
	for _, x in { inset, c.w - inset } do
		if front then
			bolt(c, x, c.h / 2, d, base)
		else
			bolt(c, x, c.h * 0.3, d, base)
			bolt(c, x, c.h * 0.7, d, base)
		end
	end
	if front then
		shade(c, Color3.new(0, 0, 0), CONTACT, 90)
	else
		dents(c, base, 3)
	end
end

local function crystalFace(c: Canvas, base: Color3, rng: Random, front: boolean)
	-- facets: broad soft bands of light at a slant
	for _ = 1, 4 do
		local band = frame(c, rng:NextNumber() * c.w, c.h / 2, rng:NextNumber(40, 90), c.h * 2.2, 1)
		band.Rotation = rng:NextNumber(25, 40)
		band.BackgroundColor3 = lighter(base, 0.6)
		gradient(
			band,
			Enum.GradientType.Linear,
			NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.5, 0.8),
				NumberSequenceKeypoint.new(1, 1),
			})
		)
	end
	-- glowing veins
	for _ = 1, 3 do
		crack(
			c,
			rng:NextNumber(0.05, 0.6) * c.w,
			rng:NextNumber(0.2, 0.8) * c.h,
			rng:NextNumber(-0.6, 0.6),
			rng:NextNumber(0.15, 0.3) * c.w,
			lighter(base, 0.7),
			0.35
		)
	end
	-- glints
	for _ = 1, if front then 8 else 14 do
		local d = rng:NextNumber(4, 9)
		blob(c, rng:NextNumber() * c.w, rng:NextNumber() * c.h, d, d, Color3.new(1, 1, 1), 0.15)
	end
	if front then
		shade(c, Color3.new(0, 0, 0), CONTACT, 90)
	end
end

---------------------------------------------------------------------------
-- Public
---------------------------------------------------------------------------
-- Detail on the block the nail goes into: `top` carries its top face (Top)
-- and `front` its front face (Back, facing the camera).
function Surface.block(
	top: BasePart,
	front: BasePart,
	material: MaterialDef,
	seed: number
): { SurfaceGui }
	local base = Color3.fromHex(material.color)
	local topCanvas = canvas(top, Enum.NormalId.Top, seed)
	local frontCanvas = canvas(front, Enum.NormalId.Back, seed + 1)
	local impact = material.impact
	if impact == "wood" then
		woodTop(topCanvas, base, topCanvas.rng, 6)
		woodFront(frontCanvas, base, frontCanvas.rng)
	elseif impact == "stone" then
		stoneFace(topCanvas, base, topCanvas.rng, false)
		stoneFace(frontCanvas, base, frontCanvas.rng, true)
	elseif impact == "metal" then
		metalFace(topCanvas, base, topCanvas.rng, false)
		metalFace(frontCanvas, base, frontCanvas.rng, true)
	else
		crystalFace(topCanvas, base, topCanvas.rng, false)
		crystalFace(frontCanvas, base, frontCanvas.rng, true)
	end
	return { topCanvas.gui, frontCanvas.gui }
end

-- Detail on a plank under the block: painted grain, a seam and a nail hole
-- or two on top, a long shallow check on its front.
function Surface.board(top: BasePart, front: BasePart, color: Color3, seed: number): { SurfaceGui }
	local topCanvas = canvas(top, Enum.NormalId.Top, seed)
	woodTop(topCanvas, color, topCanvas.rng, 10)
	local frontCanvas = canvas(front, Enum.NormalId.Back, seed + 1)
	local rng = frontCanvas.rng
	bands(frontCanvas, color, 8)
	grain(frontCanvas, color, 18)
	check(
		frontCanvas,
		color,
		rng:NextNumber(0.5, 0.65) * frontCanvas.w,
		rng:NextNumber(0.4, 0.6) * frontCanvas.h,
		rng:NextNumber(0.2, 0.3) * frontCanvas.w
	)
	knots(frontCanvas, color, 1)
	-- shade under the plank above at the top, contact at the bottom
	shade(
		frontCanvas,
		UMBER,
		NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.45),
			NumberSequenceKeypoint.new(0.25, 1),
			NumberSequenceKeypoint.new(0.55, 1),
			NumberSequenceKeypoint.new(1, 0.3),
		}),
		90
	)
	return { topCanvas.gui, frontCanvas.gui }
end

-- Wear on a flat side of a hammer head: patches of rust, pits, grime and
-- bright scratches.
function Surface.headSide(part: BasePart, face: Enum.NormalId, seed: number): SurfaceGui
	local c = canvas(part, face, seed)
	local rng = c.rng
	local base = part.Color
	local rust = Color3.fromHex("#7A4326")
	for _ = 1, rng:NextInteger(2, 4) do
		local w = rng:NextNumber(0.2, 0.45) * c.w
		blob(
			c,
			rng:NextNumber() * c.w,
			rng:NextNumber() * c.h,
			w,
			w * rng:NextNumber(0.4, 0.8),
			rust,
			rng:NextNumber(0.5, 0.7),
			rng:NextNumber(-20, 20)
		)
	end
	for _ = 1, 14 do
		local d = rng:NextNumber(2, 5)
		blob(c, rng:NextNumber() * c.w, rng:NextNumber() * c.h, d, d, Color3.new(0, 0, 0), 0.3)
	end
	for _ = 1, 6 do
		local x, y = rng:NextNumber() * c.w, rng:NextNumber() * c.h
		local angle = rng:NextNumber(-0.5, 0.5)
		local length = rng:NextNumber(0.1, 0.35) * c.w
		line(
			c,
			x,
			y,
			x + math.cos(angle) * length,
			y + math.sin(angle) * length,
			1,
			lighter(base, 0.7),
			0.4,
			true
		)
	end
	return c.gui
end

-- The striking face: polished bright in the middle, a ring of scuffs, and
-- criss-cross scratches.
function Surface.strikingFace(part: BasePart, face: Enum.NormalId, seed: number): SurfaceGui
	local c = canvas(part, face, seed)
	local rng = c.rng
	local base = part.Color
	local d = math.min(c.w, c.h)
	blob(c, c.w / 2, c.h / 2, d * 0.9, d * 0.9, lighter(base, 0.7), 0.55)
	ring(c, c.w / 2, c.h / 2, d * 0.95, d * 0.95, darker(base, 0.5), 0.6)
	for _ = 1, 9 do
		local x, y =
			c.w / 2 + rng:NextNumber(-0.3, 0.3) * d, c.h / 2 + rng:NextNumber(-0.3, 0.3) * d
		local angle = rng:NextNumber(0, math.pi)
		local length = rng:NextNumber(0.15, 0.4) * d
		line(
			c,
			x,
			y,
			x + math.cos(angle) * length,
			y + math.sin(angle) * length,
			1,
			lighter(base, 0.8),
			0.35,
			true
		)
	end
	return c.gui
end

function Surface.setShown(guis: { SurfaceGui }, shown: boolean)
	for _, gui in guis do
		gui.Enabled = shown
	end
end

function Surface.clear(guis: { SurfaceGui })
	for _, gui in guis do
		gui:Destroy()
	end
	table.clear(guis)
end

return Surface
