--!strict
-- The smithy courtyard and its nailing stations. Every player gets their own bench:
-- a block of the current material with a nail on top. The server owns the
-- block and publishes run state as attributes; each client draws the nail
-- and the swinging hammer locally from those attributes (smooth sway, cheap
-- replication, and late joiners see everything for free).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Materials = require(Shared.Logic.Materials)
local Hammers = require(Shared.Logic.Hammers)
local Format = require(Shared.Logic.Format)
local Types = require(Shared.Types)
local Bevel = require(Shared.Bevel)
local BlockLooks = require(Shared.BlockLooks)
local Textures = require(Shared.Textures)
local PlayerData = require(script.Parent.PlayerData)

type RunState = Types.RunState
type StrikeOutcome = Types.StrikeOutcome
type HammerData = Types.HammerData

-- As the render has it: the plank being nailed lies on a stack of three
-- more on the flagstones, each a little wider than the one on it. The plank
-- is short enough that the hammer and nail are big beside it, and long
-- enough that the hammer's whole sway stays over it. Width, height, depth
-- and x offset of each, from the ground up.
local STACK: { { number } } = {
	{ 9.2, 0.8, 3.9, 0.15 },
	{ 8.8, 0.72, 3.6, 0.05 },
	{ 8.45, 0.48, 3.35, 0 },
}
local BENCH_HEIGHT = 2.0 -- top of the stack the plank lies on
local BLOCK_SIZE = Vector3.new(8.2, 0.42, 3.2) -- the plank the nail goes into
-- The player stands behind the camera, which looks over the plank from the
-- front, so the hammer seems to be in their own hand.
local STEP_OFFSET = Vector3.new(0, 1, 19)
local FLOOR_LENGTH = 2048

local Stations = {}

local folder: Folder
local stations: { Model } = {}
local byPlayer: { [Player]: Model } = {}

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
-- Nothing in the yard interpenetrates: parts meet face to face (a pot sits
-- exactly on its shelf, a post stops at the beam it carries), so no two
-- faces share a plane and flicker.
local function makePart(props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for key, value in props do
		(p :: any)[key] = value
	end
	return p
end

-- A box with its edges along X chamfered by `c` (see Shared.Bevel). The
-- part made from `props` keeps its name and becomes the core; the slabs and
-- the edges go inside it as "Trim" parts with the same material, the edges
-- lighter, worn by `wear`. The whole box's size is kept in "FullSize", and
-- the chamfer in "Chamfer".
local function bevelled(props: { [string]: any }, c: number, wear: number): Part
	local size: Vector3 = props.Size
	local pieces = Bevel.pieces(size, "X", c)
	local core = makePart(props)
	core.Size = pieces[1].size
	core:SetAttribute("FullSize", size)
	core:SetAttribute("Chamfer", c)
	core:SetAttribute("Wear", wear)
	for k = 2, #pieces do
		local piece = pieces[k]
		local trim: BasePart = if piece.className == "WedgePart"
			then Instance.new("WedgePart")
			else Instance.new("Part")
		trim.Name = "Trim"
		trim.Anchored = true
		trim.CanCollide = core.CanCollide
		trim.CanQuery = false
		trim.CanTouch = false
		trim.TopSurface = Enum.SurfaceType.Smooth
		trim.BottomSurface = Enum.SurfaceType.Smooth
		trim.Size = piece.size
		trim.CFrame = core.CFrame * piece.offset
		trim.Material = core.Material
		trim.Color = if piece.kind == "edge" then Bevel.worn(core.Color, wear) else core.Color
		trim:SetAttribute("Edge", piece.kind == "edge")
		trim.Parent = core
	end
	return core
end

-- Newer materials fall back to an older look on clients that lack them.
local MATERIAL_FALLBACK: { [string]: string } = {
	Rubber = "Plastic",
	Leather = "Fabric",
	Cardboard = "Fabric",
	Plaster = "SmoothPlastic",
	RoofShingles = "Slate",
	LeafyGrass = "Grass",
}

local function materialEnum(name: string): Enum.Material
	local ok, item = pcall(function()
		return (Enum.Material :: any)[name]
	end)
	if ok and item then
		return item
	end
	local fallback = MATERIAL_FALLBACK[name]
	return if fallback then materialEnum(fallback) else Enum.Material.SmoothPlastic
end

-- Scenery: never hit by raycasts or touch events.
local function decor(props: { [string]: any }): Part
	local p = makePart(props)
	p.CanQuery = false
	p.CanTouch = false
	return p
end

-- Small props: no collision, and too small to be worth a shadow.
local function prop(props: { [string]: any }): Part
	local p = decor(props)
	p.CanCollide = false
	p.CastShadow = false
	return p
end

local AXIS_Y = CFrame.Angles(0, 0, math.pi / 2) -- a cylinder standing upright
local AXIS_Z = CFrame.Angles(0, math.pi / 2, 0) -- a cylinder pointing at the camera

local function addLight(className: string, parent: Instance, props: { [string]: any }): Light
	local light = Instance.new(className) :: Light
	for key, value in props do
		(light :: any)[key] = value
	end
	light.Parent = parent
	return light
end

-- The workshop's dressing is built from a few kinds of piece, each given a
-- look (material and colour). Dressing never collides and is never queried
-- or touched; small pieces cast no shadow.
-- reflectance: how much of the sky a surface mirrors (0: none), for wet
-- or polished stone and bright steel
-- A part's look: material and colour, and optionally a painted texture
-- (Shared.Textures) with its shade, used once the texture is installed.
type Look = {
	material: Enum.Material,
	color: Color3,
	reflectance: number?,
	texture: string?,
	shade: number?,
}

local function look(material: Enum.Material, hex: string, reflectance: number?): Look
	return { material = material, color = Color3.fromHex(hex), reflectance = reflectance }
end

local V = Vector3.new

local function piece(
	model: Instance,
	name: string,
	lk: Look,
	size: Vector3,
	cf: CFrame,
	small: boolean?
): Part
	local p = makePart({
		Name = name,
		Size = size,
		CFrame = cf,
		Material = lk.material,
		Color = lk.color,
		Reflectance = lk.reflectance or 0,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = not small,
	})
	if lk.texture then
		Textures.skin(p, lk.texture, lk.shade)
	end
	p.Parent = model
	return p
end

-- The block filling the box between corners `lo` and `hi` of `frame`.
local function span(
	model: Instance,
	name: string,
	lk: Look,
	frame: CFrame,
	lo: Vector3,
	hi: Vector3,
	small: boolean?
): Part
	return piece(model, name, lk, hi - lo, frame * CFrame.new((lo + hi) / 2), small)
end

-- An invisible sheet `size` big at `cf` carrying decal `name` on `face`,
-- for marks that lie across many parts (soot, dirt). Only made once the
-- decal's image is uploaded.
local function decalSheet(
	model: Instance,
	cf: CFrame,
	size: Vector3,
	face: Enum.NormalId,
	name: string,
	transparency: number?
)
	if not Textures.uploaded(name) then
		return
	end
	local sheet = Instance.new("Part")
	sheet.Name = name
	sheet.Anchored = true
	sheet.CanCollide = false
	sheet.CanQuery = false
	sheet.CanTouch = false
	sheet.CastShadow = false
	sheet.Transparency = 1
	sheet.Size = size
	sheet.CFrame = cf
	sheet.Parent = model
	Textures.decal(sheet, face, name, transparency)
end

-- A cylinder `length` long on the X axis of `cf`.
local function rod(
	model: Instance,
	name: string,
	lk: Look,
	cf: CFrame,
	length: number,
	diameter: number,
	small: boolean?
): Part
	local p = piece(model, name, lk, V(length, diameter, diameter), cf, small)
	p.Shape = Enum.PartType.Cylinder
	return p
end

-- An upright cylinder at (x, z) of `frame`, from height y0 to y1.
local function drum(
	model: Instance,
	name: string,
	lk: Look,
	frame: CFrame,
	x: number,
	z: number,
	y0: number,
	y1: number,
	diameter: number,
	small: boolean?
): Part
	return rod(
		model,
		name,
		lk,
		frame * CFrame.new(x, (y0 + y1) / 2, z) * AXIS_Y,
		y1 - y0,
		diameter,
		small
	)
end

local function ball(
	model: Instance,
	name: string,
	lk: Look,
	frame: CFrame,
	at: Vector3,
	diameter: number
): Part
	local p = piece(model, name, lk, V(diameter, diameter, diameter), frame * CFrame.new(at), true)
	p.Shape = Enum.PartType.Ball
	return p
end

-- A right-angled triangular prism `thickness` deep, with its right angle at
-- `a` and its legs running to `b` and `c` (world positions).
local function wedge(
	model: Instance,
	name: string,
	lk: Look,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	thickness: number
): WedgePart
	local up = (c - a).Unit
	local back = (a - b).Unit
	local w = Instance.new("WedgePart")
	w.Name = name
	w.Anchored = true
	w.Size = V(thickness, (c - a).Magnitude, (a - b).Magnitude)
	w.CFrame = CFrame.fromMatrix((b + c) / 2, up:Cross(back), up, back)
	w.Material = lk.material
	w.Color = lk.color
	w.Reflectance = lk.reflectance or 0
	w.CanCollide = false
	w.CanQuery = false
	w.CanTouch = false
	if lk.texture then
		Textures.skin(w, lk.texture, lk.shade)
	end
	w.Parent = model
	return w
end

local LANTERN_GLOW = Color3.fromHex("#F7A85A")

local IRON_LOOK = look(Enum.Material.Metal, "#2B2522", 0.04)
local SAWDUST = look(Enum.Material.Sand, "#D9BE8C")
local SHAVINGS = look(Enum.Material.Wood, "#E2C08E")
local GLOW_LOOK: Look = { material = Enum.Material.Neon, color = LANTERN_GLOW }
-- The benches stand in a smithy courtyard on a summer afternoon, lit by the
-- high sun and the sky (see Lighting in default.project.json). The ground is
-- shared; each bay builds its own courtyard round its bench.
local function buildWorld()
	local world = Instance.new("Folder")
	world.Name = "Courtyard"

	local startX = -60
	local midX = startX + FLOOR_LENGTH / 2
	-- Stone ground. Its top sits just under the flagstones each bay lays,
	-- so it shows as the joints between them, and as the plain ground
	-- beyond the paving.
	makePart({
		Name = "Floor",
		Size = Vector3.new(FLOOR_LENGTH, 1, 220),
		Position = Vector3.new(midX, -0.6, -60),
		Material = Enum.Material.Slate,
		Color = Color3.fromHex("#574850"),
		Parent = world,
	})

	-- Spawn on the first bench's step; players are moved to their own bench.
	local spawn = Instance.new("SpawnLocation")
	spawn.Anchored = true
	spawn.Size = Vector3.new(6, 1, 6)
	spawn.Position = STEP_OFFSET + Vector3.new(0, 1.6, 0)
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.Duration = 0
	spawn.Neutral = true
	spawn.Parent = world

	world.Parent = Workspace
end

local function setBlockMaterial(station: Model, materialIndex: number)
	local block = station:FindFirstChild("Block")
	if block and block:IsA("BasePart") then
		-- the material's look from the sheet: colour, finish and inset
		-- detail (seams, courses, cracks), see Shared.BlockLooks
		BlockLooks.apply(block, Materials.get(materialIndex))
	end
end

local function setSign(station: Model, title: string, subtitle: string)
	local sign = station:FindFirstChild("Sign", true)
	if not sign then
		return
	end
	local titleLabel = sign:FindFirstChild("Title")
	local subLabel = sign:FindFirstChild("Subtitle")
	if titleLabel and titleLabel:IsA("TextLabel") then
		titleLabel.Text = title
	end
	if subLabel and subLabel:IsA("TextLabel") then
		subLabel.Text = subtitle
	end
end

local function resetAttributes(station: Model)
	station:SetAttribute("Owner", 0)
	station:SetAttribute("Active", false)
	station:SetAttribute("MaterialIndex", 1)
	station:SetAttribute("Depth", 0)
	station:SetAttribute("Bend", 0)
	station:SetAttribute("SwayStart", 0)
	station:SetAttribute("SwayPeriod", Materials.get(1).swayPeriod)
	station:SetAttribute("SwaySlowAt", 0)
	station:SetAttribute("StrikeX", 0)
	station:SetAttribute("StrikeQuality", "")
	station:SetAttribute("StrikeStrength", 1)
	station:SetAttribute("StrikeCompleted", false)
	station:SetAttribute("StrikeSeq", 0)
	station:SetAttribute("Snapped", false)
	station:SetAttribute("HammerTemplate", Config.STARTER_HAMMER)
	station:SetAttribute("HammerMutations", "")
	station:SetAttribute("HammerSize", 1)
end

-- The plank lies on a stack of thick, ever wider planks laid straight on
-- the flagstones, an offcut pushed in beside the bottom one. The front faces the camera
-- (+Z). Returns the middle plank, the station model's PrimaryPart.
local function buildBench(model: Model, origin: Vector3): Part
	local board: Part
	local y = 0
	for k, layer in STACK do
		local size = Vector3.new(layer[1], layer[2], layer[3])
		board = bevelled({
			Name = if k == #STACK then "BenchTop" else "BenchBase",
			Size = size,
			Position = origin + Vector3.new(layer[4], y + size.Y / 2, 0),
			Material = Enum.Material.Wood,
			Color = Color3.fromHex(if k % 2 == 0 then "#B87444" else "#A8683E"),
			Parent = model,
		}, 0.1, 0.22)
		local shade = if k % 2 == 0 then 0.95 else 0.88
		Textures.skin(board, "WoodGrain", shade)
		for _, trim in board:GetChildren() do
			if trim:IsA("BasePart") then
				Textures.skin(trim, "WoodGrain", shade * 1.05)
			end
		end
		y += size.Y
	end
	local bottom = STACK[1]
	bevelled({
		Name = "Offcut",
		Size = Vector3.new(0.7, 0.55, 1.2),
		Position = origin + Vector3.new(bottom[4] + bottom[1] / 2 + 0.45, 0.275, 1.1),
		Material = Enum.Material.Wood,
		Color = Color3.fromHex("#B8824F"),
		Parent = model,
	}, 0.06, 0.2)

	local here = CFrame.new(origin)
	local step = STEP_OFFSET - Vector3.new(0, STEP_OFFSET.Y, 0)
	local mat = look(materialEnum("Rubber"), "#1E1E1E")
	for _, strip in
		{
			{ V(-5, 0, -3.5), V(5, 0.15, -2.5) },
			{ V(-5, 0, 2.5), V(5, 0.15, 3.5) },
			{ V(-5, 0, -2.5), V(-4, 0.15, 2.5) },
			{ V(4, 0, -2.5), V(5, 0.15, 2.5) },
		}
	do
		span(model, "Mat", mat, here, step + strip[1], step + strip[2], true)
	end
	for _, dust in { { -6.9, 1.1, 1.6, 1, 25 }, { 7.4, 0.6, 1.3, 0.8, -15 } } do
		local patch = here
			* CFrame.new(dust[1], 0, dust[2])
			* CFrame.Angles(0, math.rad(dust[5]), 0)
		span(
			model,
			"Sawdust",
			SAWDUST,
			patch,
			V(-dust[3] / 2, 0, -dust[4] / 2),
			V(dust[3] / 2, 0.06, dust[4] / 2),
			true
		)
	end
	-- curls of shaving: on the sawdust and loose on the floor
	for _, curl in
		{
			{ -7.2, 0.06, 1.2, 30 },
			{ -6.6, 0.06, 0.8, -50 },
			{ -6.2, 0, 2.6, 80 },
			{ 7.3, 0.06, 0.7, 60 },
			{ 7.9, 0, 1.9, -20 },
			{ 6.6, 0, -2.6, 45 },
		}
	do
		rod(
			model,
			"Shaving",
			SHAVINGS,
			here
				* CFrame.new(curl[1], curl[2] + 0.11, curl[3])
				* CFrame.Angles(0, math.rad(curl[4]), 0),
			0.34,
			0.22,
			true
		)
	end
	return board
end

---------------------------------------------------------------------------
-- Lanterns
---------------------------------------------------------------------------
-- A lantern with its glass centred at `lamp`: an iron cap (its top 1.15
-- above the middle of the glass) and base, corner bars and a warm light.
local function lantern(model: Instance, lamp: CFrame, size: number?)
	local k = size or 1
	local function box(name: string, lk: Look, lo: Vector3, hi: Vector3): Part
		return span(model, name, lk, lamp, lo * k, hi * k, true)
	end
	box("LanternCap", IRON_LOOK, V(-0.3, 0.95, -0.3), V(0.3, 1.15, 0.3))
	box("LanternCap", IRON_LOOK, V(-0.575, 0.65, -0.575), V(0.575, 0.95, 0.575))
	box("LanternBase", IRON_LOOK, V(-0.52, -0.85, -0.52), V(0.52, -0.65, 0.52))
	local glass = box("LanternGlass", GLOW_LOOK, V(-0.4, -0.65, -0.4), V(0.4, 0.65, 0.4))
	glass.Transparency = 0.1
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			local x0, z0 = if sx < 0 then -0.52 else 0.4, if sz < 0 then -0.52 else 0.4
			box("LanternBar", IRON_LOOK, V(x0, -0.65, z0), V(x0 + 0.12, 0.65, z0 + 0.12))
		end
	end
	addLight("PointLight", glass, {
		Brightness = 2.2,
		Range = 16,
		Color = Color3.fromRGB(255, 160, 110),
		Shadows = false,
	})
end

---------------------------------------------------------------------------
-- Clouds
---------------------------------------------------------------------------
-- Stylized clouds: flat-bottomed heaps of smooth puffs, a little blue
-- underneath, hanging in the sky over the fields.
local CLOUD_TOP = look(Enum.Material.SmoothPlastic, "#FFFFFF")
local CLOUD_UNDER = look(Enum.Material.SmoothPlastic, "#E6EAFF")
-- x, y (fractions of the width), diameter (fraction of the width)
local CLOUD_PUFFS = {
	{ -0.36, 0, 0.3, false },
	{ -0.13, -0.02, 0.36, false },
	{ 0.12, -0.01, 0.34, false },
	{ 0.36, 0.01, 0.28, false },
	{ -0.2, 0.15, 0.4, true },
	{ 0.1, 0.18, 0.44, true },
	{ -0.03, 0.3, 0.34, true },
	{ 0.3, 0.12, 0.3, true },
}

local function cloud(model: Model, centre: Vector3, width: number)
	local frame = CFrame.new(centre)
	for _, puff in CLOUD_PUFFS do
		ball(
			model,
			"Cloud",
			if puff[4] then CLOUD_TOP else CLOUD_UNDER,
			frame,
			V(puff[1] * width, puff[2] * width, 0),
			puff[3] * width
		)
	end
end

---------------------------------------------------------------------------
-- The smithy courtyard (the clay render's kit)
---------------------------------------------------------------------------
local STONE_TONES: { Look } = {
	{ material = Enum.Material.Slate, color = Color3.fromHex("#927C93"), texture = "StoneFace" },
	{
		material = Enum.Material.Slate,
		color = Color3.fromHex("#86708A"),
		texture = "StoneFace",
		shade = 0.93,
	},
	{
		material = Enum.Material.Slate,
		color = Color3.fromHex("#9E889C"),
		texture = "StoneFace",
		shade = 1.0,
	},
	{
		material = Enum.Material.Slate,
		color = Color3.fromHex("#8A748C"),
		texture = "StoneFace",
		shade = 0.88,
	},
}
local MORTAR = look(Enum.Material.Slate, "#5C4A5E")
local BANNER_CLOTH = look(Enum.Material.Fabric, "#A63A3C")
local BANNER_MARK = look(Enum.Material.SmoothPlastic, "#F2E4D4")
local HEARTH = look(Enum.Material.SmoothPlastic, "#3A2420")
local EMBERS = look(Enum.Material.Neon, "#E8602A")
local FLAME = look(Enum.Material.Neon, "#FFB040")
-- Stonework as the sheet draws it: chunky blocks in a few greys, each
-- course's joints offset from the one below, over a darker core that shows
-- as mortar in the joints. Fills the box from `lo` to `hi` of `frame`; the
-- blocks dress its front (+Z) and the sides in `sides` (-1 for -X, 1 for
-- +X), SKIN deep. `course` is the blocks' height.
local SKIN = 0.14
local JOINT = 0.07
local function masonry(
	model: Instance,
	frame: CFrame,
	lo: Vector3,
	hi: Vector3,
	course: number,
	sides: { number },
	seed: number
)
	local rng = Random.new(seed)
	local x0 = lo.X + (if table.find(sides, -1) then SKIN else 0)
	local x1 = hi.X - (if table.find(sides, 1) then SKIN else 0)
	span(model, "Masonry", MORTAR, frame, V(x0, lo.Y, lo.Z), V(x1, hi.Y, hi.Z - SKIN))
	local rows = math.max(1, math.round((hi.Y - lo.Y) / course))
	local h = (hi.Y - lo.Y) / rows
	-- the cuts between one course's blocks along a run from a0 to a1
	local function cuts(a0: number, a1: number, k: number): { number }
		local length = a1 - a0
		local n = math.max(1, math.round(length / (course * 2)))
		local at = { a0 }
		local shift = if k % 2 == 0 then 0 else 0.5
		for i = 1, n do
			local t = (i - shift) / n
			if t > 0.1 and t < 0.9 then
				table.insert(at, a0 + t * length)
			end
		end
		table.insert(at, a1)
		return at
	end
	local function tone(): Look
		return STONE_TONES[rng:NextInteger(1, #STONE_TONES)]
	end
	for k = 1, rows do
		local y0 = lo.Y + (k - 1) * h
		local y1 = lo.Y + k * h - (if k < rows then JOINT else 0)
		local front = cuts(lo.X, hi.X, k)
		for i = 1, #front - 1 do
			local b0 = front[i] + (if i > 1 then JOINT / 2 else 0)
			local b1 = front[i + 1] - (if i < #front - 1 then JOINT / 2 else 0)
			span(model, "Stone", tone(), frame, V(b0, y0, hi.Z - SKIN), V(b1, y1, hi.Z))
		end
		for _, side in sides do
			local xa = if side < 0 then lo.X else hi.X - SKIN
			local run = cuts(lo.Z, hi.Z - SKIN, k + 1)
			for i = 1, #run - 1 do
				local b0 = run[i] + (if i > 1 then JOINT / 2 else 0)
				local b1 = run[i + 1] - (if i < #run - 1 then JOINT / 2 else 0)
				span(model, "Stone", tone(), frame, V(xa, y0, b0), V(xa + SKIN, y1, b1))
			end
		end
	end
end

-- A diagonal knee brace in the corner where a post's face meets the
-- underside of a beam. `corner` is that corner (world), `inward` the
-- horizontal direction along the beam away from the post, `out` the
-- direction the brace's faces look; its ends are cut to sit flat on both.
local function knee(
	model: Instance,
	lk: Look,
	corner: Vector3,
	inward: Vector3,
	run: number,
	width: number
)
	local w = width / 2
	local along = (inward + V(0, 1, 0)).Unit
	local across = (-inward + V(0, 1, 0)).Unit
	local foot = corner - V(0, run, 0)
	local function at(t: number, s: number): Vector3
		return foot + along * t + across * s
	end
	local diagonal = run * math.sqrt(2)
	piece(
		model,
		"KneeBrace",
		lk,
		V(diagonal - width, width, width),
		CFrame.fromMatrix(at(diagonal / 2, 0), along, across, along:Cross(across))
	)
	wedge(model, "KneeBrace", lk, at(w, -w), at(w, w), at(-w, -w), width)
	local top = diagonal - w
	wedge(model, "KneeBrace", lk, at(top, -w), at(top, w), at(top + width, -w), width)
end

-- A fire glowing in an arched mouth on a stone face. `frame` is the middle
-- of the mouth's foot on the face, +Z out of it: a dark hearth with a bed of
-- embers and flames, under a ring of stone voussoirs on stone jambs.
local function fireMouth(model: Instance, frame: CFrame, width: number, height: number)
	local r = width / 2
	local spring = height - r -- where the arch starts
	-- the dark mouth, a little proud of the face: square below the spring,
	-- round above it
	span(model, "Hearth", HEARTH, frame, V(-r, 0, 0.03), V(r, spring, 0.06))
	rod(model, "Hearth", HEARTH, frame * CFrame.new(0, spring, 0.015) * AXIS_Z, 0.03, width)
	-- jambs and the ring of voussoirs, each block cut no wider than the
	-- ring's inside allows so neighbours never meet
	local ring = math.max(0.45, r * 0.45)
	for _, sx in { -1, 1 } do
		local a, b = sx * r, sx * (r + ring)
		span(
			model,
			"Stone",
			STONE_TONES[3],
			frame,
			V(math.min(a, b), 0, 0),
			V(math.max(a, b), spring, 0.22)
		)
	end
	local count = 7
	local blockWidth = 2 * r * math.tan(math.pi / count / 2) - JOINT
	for i = 1, count do
		local angle = math.pi * (i - 0.5) / count
		local mid = r + ring / 2
		piece(
			model,
			"Stone",
			STONE_TONES[(i % #STONE_TONES) + 1],
			V(ring, blockWidth, 0.22),
			frame
				* CFrame.new(mid * math.cos(angle), spring + mid * math.sin(angle), 0.11)
				* CFrame.Angles(0, 0, angle),
			true
		)
	end
	-- the fire: a glowing bed of embers and three tongues of flame
	local bed =
		span(model, "Embers", EMBERS, frame, V(-r * 0.75, 0, 0.06), V(r * 0.75, 0.28, 0.5), true)
	addLight("PointLight", bed, {
		Brightness = 2.6,
		Range = 12,
		Color = Color3.fromRGB(255, 140, 70),
		Shadows = false,
	})
	for k, f in { { -0.42, 0.55, 0.62 }, { 0.02, 0.85, 0.82 }, { 0.44, 0.5, 0.58 } } do
		local x, h, w = f[1] * r, f[2] * height * 0.6, f[3] * r * 0.5
		local z = if k == 2 then 0.18 else 0.38
		local base = frame:PointToWorldSpace(V(x, 0.28, z))
		local top = frame:PointToWorldSpace(V(x, 0.28 + h, z))
		local side = frame:VectorToWorldSpace(V(w, 0, 0))
		local lk = if k == 2 then FLAME else EMBERS
		wedge(model, "Flame", lk, base, base - side, top, 0.18)
		wedge(model, "Flame", lk, base, base + side, top, 0.18)
	end
end

-- A red banner with a white anvil and hammer, hanging on a rod in front of
-- a beam: `frame` is the middle of the rod, the cloth hanging down from it,
-- facing +Z.
local function banner(model: Instance, frame: CFrame, width: number, height: number)
	local hw = width / 2
	rod(model, "BannerRod", IRON_LOOK, frame * CFrame.new(0, 0, 0.06), width + 0.5, 0.12, true)
	if Textures.uploaded("BannerAnvil") then
		-- the painted pennant, about 300 by 500 of its 512-pixel square
		decalSheet(
			model,
			frame * CFrame.new(0, -height / 2 - 0.03, -0.02),
			V(width * 512 / 300, height * 512 / 500, 0.02),
			Enum.NormalId.Back,
			"BannerAnvil"
		)
		return
	end
	local tail = width * 0.45
	span(model, "Banner", BANNER_CLOTH, frame, V(-hw, -height + tail, -0.04), V(hw, -0.06, 0), true)
	local a = frame:PointToWorldSpace(V(0, -height + tail, -0.02))
	local tip = frame:PointToWorldSpace(V(0, -height, -0.02))
	for _, sx in { -1, 1 } do
		wedge(
			model,
			"Banner",
			BANNER_CLOTH,
			a,
			frame:PointToWorldSpace(V(sx * hw, -height + tail, -0.02)),
			tip,
			0.04
		)
	end
	-- the anvil and hammer, sewn on
	local mark = frame * CFrame.new(0, -height * 0.5, 0.015)
	local u = width / 2.2
	span(
		model,
		"BannerMark",
		BANNER_MARK,
		mark,
		V(-0.62 * u, -0.05 * u, -0.015),
		V(0.5 * u, 0.2 * u, 0.015),
		true
	)
	span(
		model,
		"BannerMark",
		BANNER_MARK,
		mark,
		V(-0.2 * u, -0.38 * u, -0.015),
		V(0.16 * u, -0.05 * u, 0.015),
		true
	)
	span(
		model,
		"BannerMark",
		BANNER_MARK,
		mark,
		V(-0.42 * u, -0.56 * u, -0.015),
		V(0.38 * u, -0.38 * u, 0.015),
		true
	)
	span(
		model,
		"BannerMark",
		BANNER_MARK,
		mark,
		V(-0.12 * u, 0.32 * u, -0.015),
		V(0.36 * u, 0.5 * u, 0.015),
		true
	)
	span(
		model,
		"BannerMark",
		BANNER_MARK,
		mark,
		V(0.08 * u, 0.2 * u, -0.015),
		V(0.16 * u, 0.32 * u, 0.015),
		true
	)
	span(
		model,
		"BannerMark",
		BANNER_MARK,
		mark,
		V(0.36 * u, 0.4 * u, -0.015),
		V(0.8 * u, 0.46 * u, 0.015),
		true
	)
end

---------------------------------------------------------------------------
-- The courtyard (the clay render the scene is copied from)
---------------------------------------------------------------------------
-- The camera looks over the plank down the middle of a paved smithy
-- courtyard toward a timber gate in its low back wall, with round trees
-- and far hills beyond it. On the left is an open smithy: a stone forge
-- with a fire, an anvil on a chunky block, a tool rack, jars on a shelf
-- under a window, a red banner and lanterns. On the right is an open hall
-- with crates, a barrel and a lantern. Places were read off the picture's
-- floor contacts with the camera fitted to it (see RunController), so each
-- thing lands where the picture has it. Everything is chunky and lightly
-- chamfered like the render, and painted with the texture set (see
-- Shared.Textures). A bay keeps within COURT_HALF of its middle.
local COURT_HALF = 32
local COURT_BACK = -34 -- the back wall's curb
local COURT_FRONT = 16 -- the paving's front edge, behind the player

local function painted(
	material: Enum.Material,
	hex: string,
	texture: string,
	shade: number?,
	reflectance: number?
): Look
	return {
		material = material,
		color = Color3.fromHex(hex),
		reflectance = reflectance,
		texture = texture,
		shade = shade,
	}
end

local C_TIMBER = painted(Enum.Material.Wood, "#B06C3E", "WoodGrain")
local C_BEAM = painted(Enum.Material.Wood, "#9C5E36", "WoodGrain", 0.9)
local C_BOARDS = painted(Enum.Material.WoodPlanks, "#8A5434", "WoodPlanks", 0.8)
local C_CRATE = painted(Enum.Material.WoodPlanks, "#C27444", "WoodGrain")
local C_BATTEN = painted(Enum.Material.Wood, "#9A5632", "WoodGrain", 0.82)
local C_STUMP = painted(Enum.Material.Wood, "#C47447", "WoodGrain", 0.95)
local C_RACK = painted(Enum.Material.Wood, "#A9673C", "WoodGrain", 0.92)
local C_IRON = painted(Enum.Material.Metal, "#4E4654", "IronForged", 1, 0.04)
local C_IRON_DARK = painted(Enum.Material.Metal, "#3A3440", "IronForged", 0.8, 0.03)
local C_HOOP = painted(Enum.Material.Metal, "#3F3A46", "MetalDark", 0.9, 0.03)
local C_STAVE = painted(Enum.Material.Wood, "#A85E36", "WoodGrain", 0.9)
local C_WALL = painted(Enum.Material.Slate, "#8A7088", "StoneBrick")
local C_GRASS = painted(Enum.Material.Grass, "#7E9A62", "Grass", 0.85)
local C_TRUNK = painted(Enum.Material.Wood, "#7A4E34", "Bark")
local C_LEAVES: { Look } = {
	painted(Enum.Material.Grass, "#5E9A3E", "Foliage"),
	painted(Enum.Material.Grass, "#6CAA46", "Foliage", 0.95),
	painted(Enum.Material.Grass, "#4E8A38", "Foliage", 0.85),
}
local C_HILLS: { Look } = {
	look(Enum.Material.SmoothPlastic, "#9A9CC6"),
	look(Enum.Material.SmoothPlastic, "#8C8EBC"),
	look(Enum.Material.SmoothPlastic, "#A7A6CE"),
}
local C_FLAGS: { Look } = {
	painted(Enum.Material.Slate, "#A88494", "StoneFace", 1, 0.03),
	painted(Enum.Material.Slate, "#9C7A8A", "StoneFace", 0.94, 0.03),
	painted(Enum.Material.Slate, "#B08C9A", "StoneFace", 0.97, 0.03),
	painted(Enum.Material.Slate, "#977585", "StoneFace", 0.9, 0.03),
}
local C_JAR: { Look } = {
	look(Enum.Material.Glass, "#5C7FB8", 0.1),
	look(Enum.Material.Glass, "#7E5C9A", 0.1),
	look(Enum.Material.Glass, "#B8783C", 0.1),
	look(Enum.Material.Glass, "#6A9A60", 0.1),
}

-- A box of `size` at `cf` with the edges along `axis` cut off by `c`, as
-- the render's chunky blocks are (see Shared.Bevel); the cut edges a little
-- lighter, as if worn.
local function chamfered(
	model: Instance,
	name: string,
	lk: Look,
	cf: CFrame,
	size: Vector3,
	axis: Bevel.Axis,
	c: number,
	small: boolean?
)
	for k, pc in Bevel.pieces(size, axis, c) do
		local p: BasePart
		if pc.className == "WedgePart" then
			local w = Instance.new("WedgePart")
			w.Anchored = true
			w.CanCollide = false
			w.CanQuery = false
			w.CanTouch = false
			w.CastShadow = not small
			w.Size = pc.size
			w.CFrame = cf * pc.offset
			w.Parent = model
			p = w
		else
			p = piece(model, name, lk, pc.size, cf * pc.offset, small)
		end
		p.Name = if k == 1 then name else name .. "Edge"
		p.Material = lk.material
		p.Color = if pc.kind == "edge"
			then lk.color:Lerp(Color3.new(1, 0.93, 0.85), 0.1)
			else lk.color
		p.Reflectance = lk.reflectance or 0
		if lk.texture then
			Textures.skin(p, lk.texture, (lk.shade or 1) * (if pc.kind == "edge" then 1.06 else 1))
		end
	end
end

-- The same, from corner `lo` to `hi` of `frame`.
local function chamferSpan(
	model: Instance,
	name: string,
	lk: Look,
	frame: CFrame,
	lo: Vector3,
	hi: Vector3,
	axis: Bevel.Axis,
	c: number,
	small: boolean?
)
	chamfered(model, name, lk, frame * CFrame.new((lo + hi) / 2), hi - lo, axis, c, small)
end

-- A timber post with its edges chamfered, from y0 to y1 at (x, z) of `frame`.
local function timberPost(
	model: Instance,
	frame: CFrame,
	x: number,
	z: number,
	y0: number,
	y1: number,
	width: number
)
	local w = width / 2
	chamferSpan(model, "Post", C_TIMBER, frame, V(x - w, y0, z - w), V(x + w, y1, z + w), "Y", 0.14)
end

-- A beam between two points at the same height, `width` wide and `depth`
-- deep (its top at the points' height), edges along its length chamfered.
local function beamBetween(
	model: Instance,
	lk: Look,
	a: Vector3,
	b: Vector3,
	width: number,
	depth: number
)
	local length = (b - a).Magnitude
	local mid = (a + b) / 2 - V(0, depth / 2, 0)
	local cf = CFrame.lookAt(mid, mid + (b - a)) * CFrame.Angles(0, math.pi / 2, 0)
	chamfered(model, "Beam", lk, cf, V(length, depth, width), "X", 0.12)
end

-- A stone pier of stacked chunky blocks from the ground to `top`, centred
-- at (x, z) of `frame`, `half` its half-width; each course a little in.
local function stonePier(
	model: Instance,
	frame: CFrame,
	x: number,
	z: number,
	half: number,
	top: number,
	seed: number
)
	local rng = Random.new(seed)
	local courses = math.max(1, math.round(top / 0.8))
	local h = top / courses
	for k = 0, courses - 1 do
		local inset = (courses - 1 - k) * 0 + k * 0.05
		local hw = half - inset
		chamferSpan(
			model,
			"Pier",
			STONE_TONES[rng:NextInteger(1, #STONE_TONES)],
			frame,
			V(x - hw, k * h, z - hw),
			V(x + hw, (k + 1) * h - 0.04, z + hw),
			"Y",
			0.12
		)
		if k < courses - 1 then
			span(
				model,
				"PierBed",
				MORTAR,
				frame,
				V(x - hw + 0.12, (k + 1) * h - 0.04, z - hw + 0.12),
				V(x + hw - 0.12, (k + 1) * h, z + hw - 0.12),
				true
			)
		end
	end
end

-- An octagonal block (Bevel along Y), `width` by `depth`, from y0 to y1
-- at `at` of `frame`.
local function octagon(
	model: Instance,
	name: string,
	lk: Look,
	frame: CFrame,
	at: Vector3,
	width: number,
	depth: number,
	y0: number,
	y1: number,
	small: boolean?
)
	chamfered(
		model,
		name,
		lk,
		frame * CFrame.new(at.X, (y0 + y1) / 2, at.Z),
		V(width, y1 - y0, depth),
		"Y",
		math.min(width, depth) * 0.29,
		small
	)
end

-- A crate as the render draws them: a box framed by battens on its front
-- and its `side` (±1) face, each framed panel crossed by an X. `frame` is
-- the middle of its foot, front +Z.
local function boxCrate(
	model: Instance,
	frame: CFrame,
	w: number,
	h: number,
	d: number,
	side: number
)
	local hw, hd = w / 2, d / 2
	local b = math.clamp(math.min(w, h) * 0.11, 0.18, 0.3) -- batten width
	local t = 0.1 -- batten thickness
	span(model, "Crate", C_CRATE, frame, V(-hw, 0, -hd), V(hw, h, hd))
	local function panel(face: CFrame, pw: number, ph: number)
		-- the frame round the face, then an X across what it leaves
		span(model, "CrateBatten", C_BATTEN, face, V(-pw / 2, 0, 0), V(pw / 2, b, t), true)
		span(model, "CrateBatten", C_BATTEN, face, V(-pw / 2, ph - b, 0), V(pw / 2, ph, t), true)
		span(
			model,
			"CrateBatten",
			C_BATTEN,
			face,
			V(-pw / 2, b, 0),
			V(-pw / 2 + b, ph - b, t),
			true
		)
		span(model, "CrateBatten", C_BATTEN, face, V(pw / 2 - b, b, 0), V(pw / 2, ph - b, t), true)
		local iw, ih = pw - 2 * b, ph - 2 * b
		local angle = math.atan2(ih, iw)
		-- as long as fits inside the frame without poking into it
		local bw = b * 0.85
		local c, s = math.cos(angle), math.sin(angle)
		local length = math.min((iw - bw * s) / c, (ih - bw * c) / s) - 0.02
		for k, sign in { 1, -1 } do
			piece(
				model,
				"CrateBatten",
				C_BATTEN,
				V(length, bw, t),
				face
					* CFrame.new(0, ph / 2, t / 2 + (k - 1) * t)
					* CFrame.Angles(0, 0, sign * angle),
				true
			)
		end
	end
	panel(frame * CFrame.new(0, 0, hd), w, h)
	panel(frame * CFrame.new(side * hw, 0, 0) * CFrame.Angles(0, side * math.pi / 2, 0), d, h)
	-- the lid's rim
	span(model, "CrateLid", C_BATTEN, frame, V(-hw, h, -hd), V(hw, h + 0.08, hd), true)
end

-- A barrel of eight-sided staves in rings, iron-hooped, as in the render.
local function polyBarrel(model: Instance, frame: CFrame, height: number, diameter: number)
	local rings = {
		{ 0, 0.12, 0.86, false },
		{ 0.12, 0.2, 0.94, true },
		{ 0.2, 0.42, 0.95, false },
		{ 0.42, 0.58, 1, false },
		{ 0.58, 0.8, 0.95, false },
		{ 0.8, 0.88, 0.94, true },
		{ 0.88, 1, 0.86, false },
	}
	for k, ring in rings do
		local hoop = ring[4] :: boolean
		local d = diameter * (ring[3] :: number) + (if hoop then 0.06 else 0) + (k % 2) * 0.002
		octagon(
			model,
			if hoop then "BarrelHoop" else "Barrel",
			if hoop then C_HOOP else C_STAVE,
			frame,
			V(0, 0, 0),
			d,
			d,
			(ring[1] :: number) * height,
			(ring[2] :: number) * height,
			hoop
		)
	end
	octagon(
		model,
		"BarrelLid",
		C_BATTEN,
		frame,
		V(0, 0, 0),
		diameter * 0.74,
		diameter * 0.74,
		height,
		height + 0.05,
		true
	)
end

-- The anvil on its chunky eight-sided block of wood, horn to +X. `frame`
-- is the middle of the block's foot.
local function anvilBlock(model: Instance, frame: CFrame, blockHeight: number)
	octagon(model, "AnvilBlock", C_STUMP, frame, V(0, 0, 0), 4, 3, 0, blockHeight)
	local top = frame * CFrame.new(0, blockHeight, 0)
	for _, foot in { { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } } do
		chamferSpan(
			model,
			"AnvilFoot",
			C_IRON_DARK,
			top,
			V(foot[1] * 0.95 - 0.32, 0, foot[2] * 0.55 - 0.26),
			V(foot[1] * 0.95 + 0.32, 0.24, foot[2] * 0.55 + 0.26),
			"Y",
			0.08,
			true
		)
	end
	chamferSpan(model, "Anvil", C_IRON, top, V(-1.25, 0.24, -0.78), V(1.25, 0.52, 0.78), "Y", 0.18)
	chamferSpan(model, "Anvil", C_IRON, top, V(-0.6, 0.52, -0.44), V(0.6, 1.0, 0.44), "Y", 0.12)
	chamferSpan(model, "Anvil", C_IRON, top, V(-1.45, 1.0, -0.6), V(1.15, 1.42, 0.6), "X", 0.1)
	-- the horn tapering off the face's +X end in three chamfered steps
	for _, step in
		{
			{ 1.15, 1.6, 1.0, 1.42, 0.42 },
			{ 1.6, 2.05, 1.08, 1.38, 0.28 },
			{ 2.05, 2.5, 1.16, 1.34, 0.15 },
		}
	do
		chamferSpan(
			model,
			"AnvilHorn",
			C_IRON,
			top,
			V(step[1], step[3], -step[5]),
			V(step[2], step[4], step[5]),
			"X",
			math.min(step[4] - step[3], 2 * step[5]) * 0.3,
			true
		)
	end
	-- the heel past the face's other end
	chamferSpan(
		model,
		"AnvilHeel",
		C_IRON,
		top,
		V(-1.85, 1.12, -0.35),
		V(-1.45, 1.42, 0.35),
		"X",
		0.06,
		true
	)
end

-- A free-standing tool rack: two uprights on feet, three rails, hammers
-- hanging from the top rail and more laid on it, chisels and files stood
-- on the bottom rail. `frame` is the middle of its foot, front +Z.
local function standRack(model: Instance, frame: CFrame, w: number, h: number)
	local hw = w / 2
	for _, x in { -hw, hw - 0.3 } do
		span(model, "RackFoot", C_RACK, frame, V(x - 0.05, 0, -0.65), V(x + 0.35, 0.2, 0.65))
		span(model, "RackUpright", C_RACK, frame, V(x, 0.2, -0.15), V(x + 0.3, h, 0.15))
		span(
			model,
			"RackCap",
			C_IRON_DARK,
			frame,
			V(x - 0.04, h, -0.19),
			V(x + 0.34, h + 0.12, 0.19),
			true
		)
	end
	local rails = { { 0.35, 0.6 }, { h * 0.42, h * 0.42 + 0.22 }, { h - 0.62, h - 0.32 } }
	for _, rail in rails do
		span(
			model,
			"RackRail",
			C_RACK,
			frame,
			V(-hw + 0.3, rail[1], -0.15),
			V(hw - 0.3, rail[2], 0.15)
		)
	end
	-- iron bolts where the rails meet the uprights
	for _, x in { -hw + 0.15, hw - 0.15 } do
		for _, rail in rails do
			span(
				model,
				"RackBolt",
				C_IRON_DARK,
				frame,
				V(x - 0.06, (rail[1] + rail[2]) / 2 - 0.06, 0.15),
				V(x + 0.06, (rail[1] + rail[2]) / 2 + 0.06, 0.2),
				true
			)
		end
	end
	-- hammers hanging head-up in front of the top rail
	local top = rails[3]
	for k, x in { -0.8, 0, 0.75 } do
		local len = 1.25 + (k % 2) * 0.2
		span(
			model,
			"RackHandle",
			C_STUMP,
			frame,
			V(x - 0.07, top[1] - len + 0.25, 0.15),
			V(x + 0.07, top[2] + 0.05, 0.29),
			true
		)
		span(
			model,
			"RackHammer",
			C_IRON,
			frame,
			V(x - 0.32, top[2] + 0.05, 0.08),
			V(x + 0.32, top[2] + 0.36, 0.36),
			true
		)
	end
	-- heads laid along the top of the uprights' rail
	for _, x in { -hw + 0.55, hw - 0.75 } do
		span(
			model,
			"RackHammer",
			C_IRON,
			frame,
			V(x - 0.26, h + 0.12, -0.15),
			V(x + 0.26, h + 0.42, 0.15),
			true
		)
	end
	-- chisels and files stood on the bottom rail, leaning on the middle one
	for k, x in { -0.75, -0.2, 0.35, 0.85 } do
		local tall = 0.9 + (k % 3) * 0.12
		span(
			model,
			"RackTool",
			if k % 2 == 0 then C_IRON else C_STUMP,
			frame,
			V(x - 0.1, rails[1][2], 0.15),
			V(x + 0.1, rails[1][2] + tall, 0.33),
			true
		)
	end
end

-- A lantern on a wall bracket: an iron arm out from a face along +X of
-- `mount` (the point on the face, the arm's root), a triangular gusset
-- under it, and the lantern hanging `drop` below the arm's end on a hook,
-- `size` its scale.
local function bracketLantern(
	model: Instance,
	mount: CFrame,
	reach: number,
	drop: number,
	size: number
)
	span(model, "BracketPlate", C_IRON_DARK, mount, V(0, -0.45, -0.18), V(0.1, 0.35, 0.18), true)
	span(model, "BracketArm", C_IRON_DARK, mount, V(0.1, 0.05, -0.07), V(reach, 0.19, 0.07), true)
	wedge(
		model,
		"BracketGusset",
		C_IRON_DARK,
		(mount * V(0.1, 0.05, 0)),
		(mount * V(0.1 + reach * 0.5, 0.05, 0)),
		(mount * V(0.1, -0.45, 0)),
		0.06
	)
	span(
		model,
		"BracketHook",
		C_IRON_DARK,
		mount,
		V(reach - 0.14, 0.05 - drop, -0.05),
		V(reach - 0.04, 0.05, 0.05),
		true
	)
	lantern(model, mount * CFrame.new(reach - 0.09, 0.05 - drop - 1.15 * size, 0), size)
end

-- The forge: a stone oven with an arched mouth over a hearth ledge, its
-- fire and coals glowing inside, then a stepped breast and a flue up into
-- the roof. `frame` is the middle of its front foot, +Z out of the mouth.
local function forge(model: Instance, frame: CFrame, top: number, seed: number)
	local back = frame * CFrame.new(0, 0, -3.4)
	masonry(model, back, V(-2.7, 0, 0), V(2.7, 6.1, 3.4), 0.76, { -1, 1 }, seed)
	masonry(model, back, V(-2.4, 6.1, 0.3), V(2.4, 7.6, 3.0), 0.75, { -1, 1 }, seed + 1)
	masonry(model, back, V(-1.5, 7.85, 0.8), V(1.5, top, 2.4), 0.9, { -1, 1 }, seed + 2)
	-- the hearth ledge the fire sits back from, at waist height
	chamferSpan(
		model,
		"ForgeLedge",
		STONE_TONES[3],
		frame,
		V(-2.8, 2.05, 0.03),
		V(2.8, 2.45, 0.73),
		"X",
		0.1
	)
	fireMouth(model, frame * CFrame.new(0, 2.45, 0), 3.0, 2.5)
	-- soot licked up the face from the mouth
	decalSheet(
		model,
		frame * CFrame.new(0, 5.6, 0.1),
		V(3.6, 3.4, 0.02),
		Enum.NormalId.Back,
		"DecalSoot",
		0.15
	)
	-- a soot-dark cap slab over the breast
	chamferSpan(
		model,
		"ForgeHood",
		STONE_TONES[4],
		back,
		V(-2.55, 7.6, 0.15),
		V(2.55, 7.85, 3.15),
		"X",
		0.08
	)
end

-- Jars and pots on a shelf board on brackets, its back against a wall;
-- `frame` is the middle of the board's back edge on top.
local function jarShelf(model: Instance, frame: CFrame, width: number, seed: number)
	local rng = Random.new(seed)
	local hw = width / 2
	span(model, "Shelf", C_RACK, frame, V(-hw, -0.16, 0), V(hw, 0, 0.75))
	for _, x in { -hw + 0.5, hw - 0.6 } do
		span(model, "ShelfBracket", C_IRON_DARK, frame, V(x, -0.7, 0), V(x + 0.1, -0.16, 0.5), true)
	end
	local x = -hw + 0.35
	while x < hw - 0.5 do
		local d = rng:NextNumber(0.38, 0.62)
		local tall = rng:NextNumber(0.45, 0.95)
		drum(
			model,
			"Jar",
			C_JAR[rng:NextInteger(1, #C_JAR)],
			frame,
			x + d / 2,
			0.38,
			0,
			tall,
			d,
			true
		)
		drum(model, "JarLid", C_BATTEN, frame, x + d / 2, 0.38, tall, tall + 0.08, d * 0.55, true)
		x += d + rng:NextNumber(0.12, 0.3)
	end
end

-- A round, lumpy stylized tree: a trunk and a few big leaf balls.
local function roundTree(model: Instance, at: Vector3, height: number, spread: number, seed: number)
	local rng = Random.new(seed)
	local frame = CFrame.new(at)
	drum(model, "Trunk", C_TRUNK, frame, 0, 0, 0, height * 0.55, spread * 0.12)
	local puffs = {
		{ 0, 0.62, 0, 0.62 },
		{ -0.32, 0.5, 0.1, 0.48 },
		{ 0.33, 0.52, -0.05, 0.5 },
		{ -0.12, 0.8, -0.1, 0.5 },
		{ 0.18, 0.76, 0.15, 0.44 },
	}
	for k, p in puffs do
		local s = spread * p[4] * rng:NextNumber(0.92, 1.08)
		ball(
			model,
			"Leaves",
			C_LEAVES[(k + seed) % #C_LEAVES + 1],
			frame,
			V(p[1] * spread, p[2] * height, p[3] * spread + k * 0.01),
			s
		)
	end
end

-- The courtyard's paving: staggered rows of big flagstones over the
-- grout, each a slightly different size and tone, from x0 to x1 and z0
-- (front) back to z1.
local function courtPaving(
	model: Instance,
	frame: CFrame,
	x0: number,
	x1: number,
	z0: number,
	z1: number,
	seed: number
)
	local rng = Random.new(seed)
	local z = z0
	local row = 0
	while z > z1 + 0.5 do
		local depth = math.min(rng:NextNumber(3.1, 3.9), z - z1)
		local x = x0 - (if row % 2 == 0 then 0 else 1.9)
		while x < x1 do
			local xa = math.max(x, x0)
			local xb = math.min(x + rng:NextNumber(3.0, 4.6), x1)
			if xb - xa > 0.6 then
				span(
					model,
					"Flagstone",
					C_FLAGS[rng:NextInteger(1, #C_FLAGS)],
					frame,
					V(xa + 0.08, -0.1, z - depth + 0.08),
					V(xb - 0.08, 0, z - 0.08),
					true
				)
			end
			x = xb
		end
		z -= depth
		row += 1
	end
	-- scuffed dirt and grit where people work, under the forge and anvil
	for k, spot in { { -12.5, -11.5, 5.5 }, { -9.5, -16.5, 4 }, { 9.5, -15, 5 }, { -1, -24, 4.5 } } do
		decalSheet(
			model,
			frame
				* CFrame.new(spot[1], 0.02, spot[2])
				* CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0),
			V(spot[3], 0.02, spot[3]),
			Enum.NormalId.Top,
			if k % 2 == 0 then "DecalRubble" else "DecalDirt",
			0.1
		)
	end
end

-- A lean-to roof over one side of the courtyard: rafters from a purlin
-- over the courtyard edge (x = edge, height `low`) up to the outer wall
-- (x = outer, height `high`), boards on them and clay tiles on top, from
-- z = z0 back to z1. `side` is -1 for the left side, 1 for the right.
local function leanRoof(
	model: Instance,
	frame: CFrame,
	edge: number,
	outer: number,
	low: number,
	high: number,
	z0: number,
	z1: number
)
	local a = V(edge, low, 0)
	local b = V(outer, high, 0)
	local run = b - a
	local length = run.Magnitude
	local tilt = math.atan2(run.Y, math.abs(run.X))
	local dir = if run.X < 0 then -1 else 1
	local function slab(
		name: string,
		lk: Look,
		lift: number,
		thick: number,
		za: number,
		zb: number,
		small: boolean?
	)
		local mid = (a + b) / 2
			+ V(-dir * math.sin(tilt) * lift, math.cos(tilt) * lift, (za + zb) / 2)
		piece(
			model,
			name,
			lk,
			V(length + 1.2, thick, zb - za),
			frame * CFrame.new(mid) * CFrame.Angles(0, 0, dir * tilt),
			small
		)
	end
	local z = z0
	while z - 0.5 > z1 do
		slab("Rafter", C_BEAM, 0.4, 0.6, z - 0.5, z)
		z -= 2.6
	end
	slab("RoofBoards", C_BOARDS, 0.82, 0.24, z1 - 0.6, z0 + 0.6)
	slab(
		"RoofTiles",
		painted(materialEnum("RoofShingles"), "#B5523E", "RoofRed"),
		1.1,
		0.32,
		z1 - 0.8,
		z0 + 0.8
	)
end

-- The open smithy on the left of the courtyard (the render's left half).
local function leftSmithy(model: Instance, f: CFrame, index: number)
	local seed = index * 29
	local edge = -6.9 -- the courtyard-side posts' line
	local inner = -15.8 -- the inner posts' line
	local outer = -26.5 -- the outer wall
	local backZ = -24.4 -- the back wall's front face
	local plate, tie = 6.6, 7.4 -- the eaves plate's top, the tie beams' top

	-- courtyard posts on tall stone piers, inner posts on low footings
	stonePier(model, f, edge, -17.5, 0.95, 2.4, seed + 1)
	stonePier(model, f, edge, -22.6, 0.85, 1.95, seed + 2)
	timberPost(model, f, edge, -17.5, 2.4, plate - 0.8, 1.2)
	timberPost(model, f, edge, -22.6, 1.95, plate - 0.8, 1.2)
	for _, z in { -6, -17.9 } do
		stonePier(model, f, inner, z, 0.8, 0.9, seed + 3)
		timberPost(model, f, inner, z, 0.9, plate, 1.2)
	end

	-- the eaves plate along the courtyard edge, tie beams across on it
	beamBetween(model, C_BEAM, f * V(edge, plate, -25.6), f * V(edge, plate, -4.6), 1.0, 0.8)
	for _, z in { -6, -17.9, backZ - 0.6 } do
		beamBetween(model, C_BEAM, f * V(outer, tie, z), f * V(edge + 0.9, tie, z), 1.0, 0.8)
	end
	-- the purlin the rafters rest on, along the courtyard edge
	beamBetween(
		model,
		C_BEAM,
		f * V(edge - 0.2, tie + 0.6, -25.6),
		f * V(edge - 0.2, tie + 0.6, -4.6),
		0.8,
		0.6
	)
	-- knee braces from the courtyard posts up to the plate
	for _, brace in { { -17.5, 1 }, { -17.5, -1 }, { -22.6, 1 } } do
		knee(
			model,
			C_BEAM,
			f * V(edge, plate - 0.8, brace[1] + brace[2] * 0.6),
			V(0, 0, brace[2]),
			1.6,
			0.5
		)
	end
	knee(model, C_BEAM, f * V(inner - 0.6, plate, -17.9), V(-1, 0, 0), 1.8, 0.5)
	leanRoof(model, f, edge - 0.2, outer, tie + 0.6, tie + 6.4, -4.2, -25.8)

	-- the back wall with a small window, the outer wall
	local w0, w1, sill, head = -13.9, -11.9, 4.0, plate - 0.25
	local wall = f * CFrame.new(0, 0, backZ - 1)
	masonry(model, wall, V(outer, 0, 0), V(w0, plate, 1), 0.8, {}, seed + 4)
	masonry(model, wall, V(w1, 0, 0), V(edge - 0.6, plate, 1), 0.8, {}, seed + 5)
	masonry(model, wall, V(w0, 0, 0), V(w1, sill - 0.2, 1), 0.8, {}, seed + 6)
	span(model, "WindowSill", C_BEAM, wall, V(w0, sill - 0.2, 0.2), V(w1, sill, 1.06))
	span(model, "WindowHead", C_BEAM, wall, V(w0, head, 0.2), V(w1, head + 0.25, 1.06))
	span(
		model,
		"WindowBar",
		C_BEAM,
		wall,
		V((w0 + w1) / 2 - 0.08, sill, 0.4),
		V((w0 + w1) / 2 + 0.08, head, 0.6),
		true
	)
	span(model, "OuterWall", C_WALL, f, V(outer - 1, 0, -26), V(outer, tie + 5.9, -3))
	-- boards filling the gable over the back wall's tie beam
	wedge(
		model,
		"Gable",
		C_BOARDS,
		f * V(outer, tie, backZ - 0.4),
		f * V(edge - 0.7, tie, backZ - 0.4),
		f * V(outer, tie + 5.9, backZ - 0.4),
		0.3
	)

	-- the forge against the outer side, a stone counter beside it
	forge(model, f * CFrame.new(-17.6, 0, -13), 10.5, seed + 8)
	masonry(
		model,
		f * CFrame.new(0, 0, -16.4),
		V(-14.7, 0, 0),
		V(-11.8, 2.1, 2.4),
		0.7,
		{ 1 },
		seed + 9
	)
	chamferSpan(
		model,
		"CounterTop",
		STONE_TONES[2],
		f,
		V(-14.8, 2.1, -16.5),
		V(-11.6, 2.4, -13.85),
		"X",
		0.1
	)

	-- the anvil on its block, the crate before the forge, the tool rack
	anvilBlock(model, f * CFrame.new(-11.45, 0, -9.8) * CFrame.Angles(0, math.rad(-4), 0), 1.5)
	boxCrate(model, f * CFrame.new(-15.8, 0, -10.6), 3.0, 2.15, 2.6, 1)
	standRack(model, f * CFrame.new(-9.3, 0, -14.4), 3.4, 3.8)
	jarShelf(model, f * CFrame.new(-12.0, 3.6, backZ), 4.4, seed + 10)

	-- the banner on the tie beam over the rack, lanterns
	banner(model, f * CFrame.new(-8.6, 6.75, -17.35), 1.7, 3.1)
	bracketLantern(model, f * CFrame.new(inner + 0.6, 6.2, -17.9), 1.7, 0.15, 1.1)
	bracketLantern(model, f * CFrame.new(edge + 0.6, 5.4, -22.6), 1.0, 0.1, 0.75)
	-- one hung on a chain from the roof further in
	local hang = f * CFrame.new(-20.4, 5.4, -21.5)
	rod(model, "LanternChain", C_IRON_DARK, hang * CFrame.new(0, 4.1, 0) * AXIS_Y, 6.1, 0.08, true)
	lantern(model, hang, 0.9)
end

-- The open hall on the right of the courtyard (the render's right half).
local function rightHall(model: Instance, f: CFrame, index: number)
	local seed = index * 31
	local edge = 6.6
	local inner = 17.7
	local outer = 27.5
	local backZ = -25.2
	local plate, tie = 6.6, 7.4
	local turn = CFrame.Angles(0, math.pi, 0)

	stonePier(model, f, edge, -19.8, 0.95, 2.3, seed + 1)
	timberPost(model, f, edge, -19.8, 2.3, plate - 0.8, 1.2)
	stonePier(model, f, edge, backZ + 0.8, 0.8, 1.2, seed + 2)
	timberPost(model, f, edge, backZ + 0.8, 1.2, plate - 0.8, 1.2)
	for _, z in { -6, -13.1 } do
		stonePier(model, f, inner, z, 0.85, 1.0, seed + 3)
		timberPost(model, f, inner, z, 1.0, plate, 1.3)
	end
	beamBetween(model, C_BEAM, f * V(edge, plate, -26.4), f * V(edge, plate, -4.6), 1.0, 0.8)
	for _, z in { -6, -13.1, backZ - 0.6 } do
		beamBetween(model, C_BEAM, f * V(edge - 0.9, tie, z), f * V(outer, tie, z), 1.0, 0.8)
	end
	beamBetween(
		model,
		C_BEAM,
		f * V(edge + 0.2, tie + 0.6, -26.4),
		f * V(edge + 0.2, tie + 0.6, -4.6),
		0.8,
		0.6
	)
	for _, brace in { { -19.8, 1 }, { -19.8, -1 } } do
		knee(
			model,
			C_BEAM,
			f * V(edge, plate - 0.8, brace[1] + brace[2] * 0.6),
			V(0, 0, brace[2]),
			1.6,
			0.5
		)
	end
	knee(model, C_BEAM, f * V(inner + 0.65, plate, -13.1), V(1, 0, 0), 1.8, 0.5)
	leanRoof(model, f, edge + 0.2, outer, tie + 0.6, tie + 6.0, -4.2, -26.6)

	local wall = f * CFrame.new(0, 0, backZ - 1)
	masonry(model, wall, V(edge + 0.6, 0, 0), V(outer, plate, 1), 0.8, {}, seed + 4)
	wedge(
		model,
		"Gable",
		C_BOARDS,
		f * V(outer, tie, backZ - 0.4),
		f * V(edge + 0.7, tie, backZ - 0.4),
		f * V(outer, tie + 5.5, backZ - 0.4),
		0.3
	)
	span(model, "OuterWall", C_WALL, f, V(outer, 0, -26.6), V(outer + 1, tie + 5.5, -3))

	-- crates, a barrel and stone blocks along the hall's courtyard side
	local big = f * CFrame.new(9.6, 0, -13.2)
	boxCrate(model, big, 3.4, 2.25, 2.6, -1)
	boxCrate(
		model,
		big * CFrame.new(0.4, 2.33, -0.3) * CFrame.Angles(0, math.rad(6), 0),
		1.9,
		0.95,
		1.6,
		-1
	)
	polyBarrel(model, f * CFrame.new(11.9, 0, -10.6), 2.3, 2.25)
	chamferSpan(
		model,
		"Block",
		STONE_TONES[1],
		f,
		V(13.4, 0, -11.2),
		V(15.0, 0.75, -9.6),
		"Y",
		0.14
	)
	chamferSpan(
		model,
		"Block",
		STONE_TONES[3],
		f,
		V(13.7, 0.75, -11.0),
		V(14.7, 1.3, -10.0),
		"Y",
		0.1,
		true
	)
	boxCrate(model, f * CFrame.new(12.6, 0, -16.8), 2.6, 2.0, 2.2, -1)
	for k = 0, 2 do
		chamferSpan(
			model,
			"Block",
			STONE_TONES[k % 4 + 1],
			f,
			V(7.6, k * 0.8, -21.6),
			V(9.6, k * 0.8 + 0.76, -20.2),
			"Y",
			0.12
		)
	end

	-- lanterns: one on the inner post toward the courtyard, one by the gate
	bracketLantern(model, f * CFrame.new(inner - 0.65, 6.2, -13.1) * turn, 1.6, 0.15, 1.1)
	bracketLantern(model, f * CFrame.new(edge - 0.6, 5.4, -19.8) * turn, 1.0, 0.1, 0.75)
end

-- The low back wall with its timber gate, and what stands before it.
local function backGate(model: Instance, f: CFrame, index: number)
	local rng = Random.new(index * 37 + 1)
	-- the curb of chunky stones across the bay
	local x = -COURT_HALF
	while x < COURT_HALF do
		local x1 = math.min(x + rng:NextNumber(2.2, 3.4), COURT_HALF)
		chamferSpan(
			model,
			"Curb",
			STONE_TONES[rng:NextInteger(1, #STONE_TONES)],
			f,
			V(x + 0.05, 0, COURT_BACK - 0.9),
			V(x1 - 0.05, 0.5, COURT_BACK),
			"X",
			0.1,
			true
		)
		x = x1
	end
	-- the gate: two posts on plinths, a lintel braced to them, a beam on top
	local gz = -33.0
	local posts = { -4.0, 5.8 }
	for _, px in posts do
		chamferSpan(
			model,
			"Plinth",
			STONE_TONES[2],
			f,
			V(px - 0.8, 0, gz - 0.8),
			V(px + 0.8, 0.5, gz + 0.8),
			"Y",
			0.12
		)
		timberPost(model, f, px, gz, 0.5, 5.85, 1.1)
		for _, side in { -1, 1 } do
			knee(model, C_BEAM, f * V(px + side * 0.55, 5.85, gz), V(side, 0, 0), 1.4, 0.45)
		end
	end
	beamBetween(model, C_BEAM, f * V(-5.4, 6.5, gz), f * V(7.2, 6.5, gz), 1.0, 0.65)
	beamBetween(model, C_TIMBER, f * V(-6.6, 7.9, gz), f * V(8.4, 7.9, gz), 1.2, 1.4)
	-- crates in the courtyard before the gate, a table and a stack of blocks
	boxCrate(model, f * CFrame.new(-3.15, 0, -19.3), 2.3, 1.5, 1.7, 1)
	boxCrate(
		model,
		f * CFrame.new(-3.5, 1.58, -19.5) * CFrame.Angles(0, math.rad(-8), 0),
		1.1,
		0.7,
		1.0,
		1
	)
	boxCrate(model, f * CFrame.new(4.4, 0, -18.2), 2.3, 1.55, 1.7, -1)
	span(model, "Table", C_RACK, f, V(2.5, 1.2, -31.8), V(5.0, 1.45, -30.6))
	for _, leg in { 2.6, 4.7 } do
		span(model, "TableLeg", C_RACK, f, V(leg, 0, -31.6), V(leg + 0.25, 1.2, -30.8))
	end
	for k = 0, 2 do
		chamferSpan(
			model,
			"Block",
			STONE_TONES[(k + 1) % 4 + 1],
			f,
			V(-2.5 + k * 0.05, k * 0.6, -31.8),
			V(-1.4 - k * 0.05, k * 0.6 + 0.56, -30.8),
			"Y",
			0.08,
			true
		)
	end
end

-- Beyond the gate: a low stone parapet hiding the ground past it, big round
-- trees, far fields and hills under white clouds.
local function beyondWall(model: Instance, f: CFrame, index: number)
	local rng = Random.new(index * 41 + 5)
	span(model, "Field", C_GRASS, f, V(-COURT_HALF, -0.1, -170), V(COURT_HALF, 0, COURT_BACK - 0.9))
	local x = -COURT_HALF
	while x < COURT_HALF do
		local x1 = math.min(x + rng:NextNumber(2.6, 4), COURT_HALF)
		chamferSpan(
			model,
			"Parapet",
			STONE_TONES[rng:NextInteger(1, #STONE_TONES)],
			f,
			V(x + 0.06, 0, -44.2),
			V(x1 - 0.06, rng:NextNumber(1.25, 1.6), -43),
			"X",
			0.14,
			true
		)
		x = x1
	end
	local trees = {
		{ -6.0, -58, 14, 11 },
		{ 9.0, -60, 13, 10.5 },
		{ -19, -52, 13, 10 },
		{ 22, -54, 14, 10.5 },
		{ -13, -84, 16, 12 },
		{ 17, -90, 17, 13 },
	}
	for k, t in trees do
		roundTree(model, f * V(t[1], 0, t[2]), t[3], t[4], index * 7 + k)
	end
	for k, h in { { -40, 70, 7 }, { 4, 90, 5 }, { 46, 76, 8 } } do
		rod(
			model,
			"Hill",
			C_HILLS[k],
			f * CFrame.new(h[1], h[3] - h[2] / 2, -140 - k * 3 - index % 2) * AXIS_Z,
			24 - k * 2,
			h[2]
		)
	end
	cloud(model, f * V(-3, 19, -84), 11)
	cloud(model, f * V(13, 17.5, -88), 8)
end

local function dressCourtyard(model: Model, origin: Vector3, index: number)
	local f = CFrame.new(origin)
	courtPaving(model, f, -COURT_HALF, COURT_HALF, COURT_FRONT, COURT_BACK - 0.9, index * 17 + 3)
	leftSmithy(model, f, index)
	rightHall(model, f, index)
	backGate(model, f, index)
	beyondWall(model, f, index)
end

-- Builds the courtyard round a bench. A failure here is logged and leaves
-- the scenery unfinished, never the bench or the floor missing.
local function buildCourtyard(model: Model, origin: Vector3, index: number)
	local ok, err = pcall(dressCourtyard, model, origin, index)
	if not ok then
		warn(`[Stations] courtyard {index} failed to build: {err}`)
	end
end

-- The sun does most of the lighting (see Lighting in default.project.json):
-- low behind the camera's left shoulder, it lights the planks and throws the
-- hammer's shadow. A warm fill from the front keeps the planks' faces
-- glowing, and a rim from behind picks out the hammer's edges.
local function buildLights(model: Model, origin: Vector3)
	local nail = origin + Vector3.new(0, BENCH_HEIGHT + BLOCK_SIZE.Y, 0)
	local fill = prop({
		Name = "FillLight",
		Size = Vector3.new(0.2, 0.2, 0.2),
		CFrame = CFrame.lookAt(origin + Vector3.new(-5, 9, 11), nail),
		Transparency = 1,
		Parent = model,
	})
	addLight("SpotLight", fill, {
		Face = Enum.NormalId.Front,
		Brightness = 1.4,
		Range = 24,
		Angle = 70,
		Color = Color3.fromRGB(255, 214, 170),
		Shadows = false,
	})
	local rim = prop({
		Name = "RimLight",
		Size = Vector3.new(0.2, 0.2, 0.2),
		CFrame = CFrame.lookAt(origin + Vector3.new(7, 7, -9), nail + Vector3.new(0, 1.5, 0)),
		Transparency = 1,
		Parent = model,
	})
	addLight("SpotLight", rim, {
		Face = Enum.NormalId.Front,
		Brightness = 1.6,
		Range = 22,
		Angle = 55,
		Color = Color3.fromRGB(255, 196, 150),
		Shadows = false,
	})
end

local function buildStation(index: number): Model
	local origin = Vector3.new((index - 1) * Config.STATION_SPACING, 0, 0)

	local model = Instance.new("Model")
	model.Name = `Station{index}`

	local bench = buildBench(model, origin)
	bevelled({
		Name = "Block",
		Size = BLOCK_SIZE,
		Position = origin + Vector3.new(0, BENCH_HEIGHT + BLOCK_SIZE.Y / 2, 0),
		Parent = model,
	}, Bevel.chamfer(BLOCK_SIZE, "X", 0.13, 0.03, 0.28), Bevel.PLANK_WEAR)
	local nailPoint = makePart({
		Name = "NailPoint",
		Size = Vector3.new(0.2, 0.2, 0.2),
		Position = origin + Vector3.new(0, BENCH_HEIGHT + BLOCK_SIZE.Y, 0),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		Parent = model,
	})
	makePart({
		Name = "Step",
		Size = Vector3.new(8, 2, 5),
		Position = origin + STEP_OFFSET,
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromHex("#6E4C30"),
		Parent = model,
	})
	buildCourtyard(model, origin, index)
	buildLights(model, origin)

	-- Floating name sign
	local sign = Instance.new("BillboardGui")
	sign.Name = "Sign"
	sign.Size = UDim2.fromScale(9, 2.4)
	sign.StudsOffset = Vector3.new(0, 9.5, 0)
	sign.MaxDistance = 160
	sign.LightInfluence = 0
	sign.Parent = nailPoint
	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.BackgroundTransparency = 1
	title.Size = UDim2.fromScale(1, 0.6)
	title.FontFace =
		Font.new("rbxasset://fonts/families/RobotoCondensed.json", Enum.FontWeight.Bold)
	title.TextScaled = true
	title.TextColor3 = Color3.new(1, 1, 1)
	title.TextStrokeTransparency = 0.3
	title.Text = "Free bench"
	title.Parent = sign
	local subtitle = Instance.new("TextLabel")
	subtitle.Name = "Subtitle"
	subtitle.BackgroundTransparency = 1
	subtitle.Position = UDim2.fromScale(0, 0.6)
	subtitle.Size = UDim2.fromScale(1, 0.4)
	subtitle.FontFace =
		Font.new("rbxasset://fonts/families/RobotoCondensed.json", Enum.FontWeight.Bold)
	subtitle.TextScaled = true
	subtitle.TextColor3 = Color3.fromHex("#FFD27A")
	subtitle.TextStrokeTransparency = 0.4
	subtitle.Text = ""
	subtitle.Parent = sign

	model.PrimaryPart = bench
	resetAttributes(model)
	setBlockMaterial(model, 1)
	model.Parent = folder
	table.insert(stations, model)
	return model
end

-- Scenery-only bays either side of the benches, so the cameras at the end
-- benches see the hall carry on past them. Each bay builds the posts at its
-- left edge; the bay at the right end of the hall builds its right ones too.
local endBays: { [number]: Model } = {}

local function buildEndBay(index: number)
	if endBays[index] then
		return
	end
	local model = Instance.new("Model")
	model.Name = `EndBay{index}`
	local origin = Vector3.new((index - 1) * Config.STATION_SPACING, 0, 0)
	buildCourtyard(model, origin, index)
	model.Parent = folder
	endBays[index] = model
end

local function freeStation(): Model
	for _, station in stations do
		if station:GetAttribute("Owner") == 0 then
			return station
		end
	end
	-- Every bench is taken: build another where the end bay stood.
	local index = #stations + 1
	local bay = endBays[index]
	if bay then
		bay:Destroy()
		endBays[index] = nil
	end
	local station = buildStation(index)
	buildEndBay(index + 1)
	return station
end

---------------------------------------------------------------------------
-- Players
---------------------------------------------------------------------------
local function placeCharacter(player: Player, character: Model)
	local station = byPlayer[player]
	if not station then
		return
	end
	local root = character:WaitForChild("HumanoidRootPart", 10)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not humanoid or byPlayer[player] ~= station then
		return
	end
	local step = station:FindFirstChild("Step") :: BasePart
	local nailPoint = station:FindFirstChild("NailPoint") :: BasePart
	local rootHeight = if humanoid.RigType == Enum.HumanoidRigType.R6
		then 3
		else humanoid.HipHeight + root.Size.Y / 2
	local stand = step.Position + Vector3.new(0, step.Size.Y / 2 + rootHeight, 0)
	local facing = Vector3.new(nailPoint.Position.X, stand.Y, nailPoint.Position.Z)
	character:PivotTo(CFrame.lookAt(stand, facing))
	root.Anchored = true -- the bench is the whole game; stay put
end

local function onPlayerAdded(player: Player)
	if byPlayer[player] then
		return
	end
	local station = freeStation()
	station:SetAttribute("Owner", player.UserId)
	byPlayer[player] = station
	player:SetAttribute("Station", station.Name)
	setSign(station, player.DisplayName, "")
	-- The profile may have loaded before the bench was assigned.
	local profile = PlayerData.get(player)
	if profile then
		Stations.setHammer(player, Hammers.equipped(profile))
	end

	player.CharacterAdded:Connect(function(character)
		placeCharacter(player, character)
	end)
	if player.Character then
		task.spawn(placeCharacter, player, player.Character)
	end
end

local function onPlayerRemoving(player: Player)
	local station = byPlayer[player]
	byPlayer[player] = nil
	if station then
		resetAttributes(station)
		setBlockMaterial(station, 1)
		setSign(station, "Free bench", "")
	end
end

---------------------------------------------------------------------------
-- Public API (used by Runs and Inventory)
---------------------------------------------------------------------------
function Stations.get(player: Player): Model?
	return byPlayer[player]
end

function Stations.applyRun(player: Player, state: RunState, outcome: StrikeOutcome?)
	local station = byPlayer[player]
	if not station then
		return
	end
	if station:GetAttribute("MaterialIndex") ~= state.materialIndex then
		setBlockMaterial(station, state.materialIndex)
	end
	station:SetAttribute("Active", state.active)
	station:SetAttribute("MaterialIndex", state.materialIndex)
	station:SetAttribute("Depth", state.depth)
	station:SetAttribute("Bend", state.bend)
	station:SetAttribute("SwayStart", state.swayStart)
	station:SetAttribute("SwayPeriod", state.swayPeriod)
	station:SetAttribute("SwaySlowAt", state.swaySlowAt)
	station:SetAttribute("PausedAt", state.pausedAt)
	if outcome then
		station:SetAttribute("Snapped", outcome.snapped)
		station:SetAttribute("StrikeX", outcome.hammerX)
		station:SetAttribute("StrikeQuality", outcome.quality)
		station:SetAttribute("StrikeStrength", outcome.strength)
		station:SetAttribute("StrikeCompleted", outcome.nailCompleted)
		-- last, so clients see the fields above when the counter ticks
		station:SetAttribute("StrikeSeq", ((station:GetAttribute("StrikeSeq") :: number?) or 0) + 1)
	else
		station:SetAttribute("Snapped", false)
	end
	local material = Materials.get(state.materialIndex)
	setSign(station, player.DisplayName, `{material.name} · {Format.percent(state.depth)}`)
end

function Stations.resetRun(player: Player)
	local station = byPlayer[player]
	if not station then
		return
	end
	station:SetAttribute("Active", false)
	station:SetAttribute("MaterialIndex", 1)
	station:SetAttribute("Depth", 0)
	station:SetAttribute("Bend", 0)
	station:SetAttribute("Snapped", false)
	setBlockMaterial(station, 1)
	setSign(station, player.DisplayName, "")
end

function Stations.setHammer(player: Player, hammer: HammerData)
	local station = byPlayer[player]
	if not station then
		return
	end
	station:SetAttribute("HammerTemplate", hammer.template)
	station:SetAttribute("HammerMutations", table.concat(hammer.mutations, ","))
	station:SetAttribute("HammerSize", Hammers.effectiveSize(Hammers.stats(hammer)))
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
function Stations.init()
	buildWorld()
	folder = Instance.new("Folder")
	folder.Name = "Stations"
	folder.Parent = Workspace
	for i = 1, Config.STATION_COUNT do
		buildStation(i)
	end
	buildEndBay(0)
	buildEndBay(Config.STATION_COUNT + 1)
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
end

function Stations.start()
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
end

return Stations
