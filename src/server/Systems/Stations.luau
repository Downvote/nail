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

-- As the render has it: the plank being nailed lies on a thick slab on a
-- thicker one on the flagstones, each a little wider than the one on it. The plank
-- is short enough that the hammer and nail are big beside it, and long
-- enough that the hammer's whole sway stays over it. Width, height, depth
-- and x offset of each, from the ground up.
local STACK: { { number } } = {
	{ 9.0, 1.2, 3.9, 0.1 },
	{ 8.6, 0.8, 3.6, 0 },
}
local BENCH_HEIGHT = 2.0 -- top of the stack the plank lies on
-- The plank the nail goes into, sized and set back so its edges fall on the
-- reference render's plank outlines from the bench camera (see
-- Client.Controllers.RunController). The nail stays at z = 0, a little in
-- front of the plank's middle, as in the render; the stack goes with it.
local BLOCK_SIZE = BlockLooks.SIZE
local BLOCK_Z = -0.4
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

local function setBlockMaterial(station: Model, materialId: string)
	local block = station:FindFirstChild("Block")
	if block and block:IsA("BasePart") then
		-- the material's look from the sheet: colour, finish and inset
		-- detail (seams, courses, cracks), see Shared.BlockLooks
		BlockLooks.apply(block, Materials.get(materialId))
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
	station:SetAttribute("Level", 1)
	station:SetAttribute("Material", Config.MATERIALS[1].id)
	station:SetAttribute("Boss", "")
	station:SetAttribute("Depth", 0)
	station:SetAttribute("Bend", 0)
	station:SetAttribute("SwayStart", 0)
	station:SetAttribute("SwayPeriod", Config.NAIL.swayPeriod)
	station:SetAttribute("SwaySlowAt", 0)
	station:SetAttribute("Rank", 1)
	station:SetAttribute("StrikeX", 0)
	station:SetAttribute("StrikeQuality", "")
	station:SetAttribute("StrikeStrength", 1)
	station:SetAttribute("StrikeCompleted", false)
	station:SetAttribute("StrikeBossWon", false)
	station:SetAttribute("StrikeNail", 1)
	station:SetAttribute("StrikeSeq", 0)
	station:SetAttribute("Snapped", false)
	station:SetAttribute("HammerTemplate", Config.STARTER_HAMMER)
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
			Position = origin + Vector3.new(layer[4], y + size.Y / 2, BLOCK_Z),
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
local C_PLANK = painted(Enum.Material.Wood, "#9A5C36", "WoodGrain", 0.86)
local C_PLANK_DARK = painted(Enum.Material.Wood, "#8C5232", "WoodGrain", 0.8)
local C_CRATE = painted(Enum.Material.WoodPlanks, "#C27444", "WoodGrain")
local C_BATTEN = painted(Enum.Material.Wood, "#9A5632", "WoodGrain", 0.82)
local C_STUMP = painted(Enum.Material.Wood, "#C47447", "WoodGrain", 0.95)
local C_RACK = painted(Enum.Material.Wood, "#A9673C", "WoodGrain", 0.92)
local C_IRON = painted(Enum.Material.Metal, "#4E4654", "IronForged", 1, 0.04)
local C_IRON_DARK = painted(Enum.Material.Metal, "#3A3440", "IronForged", 0.8, 0.03)
local C_HOOP = painted(Enum.Material.Metal, "#3F3A46", "MetalDark", 0.9, 0.03)
local C_STAVE = painted(Enum.Material.Wood, "#A85E36", "WoodGrain", 0.9)
local C_GRASS = painted(Enum.Material.Grass, "#7E9A62", "Grass", 0.85)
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
-- and its `side` (±1) face, each framed panel crossed by an X; a front much
-- wider than it is tall is split into two panels. `frame` is the middle of
-- its foot, front +Z.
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
	if w > h * 1.6 then
		panel(frame * CFrame.new(-w / 4, 0, hd), w / 2, h)
		panel(frame * CFrame.new(w / 4, 0, hd), w / 2, h)
	else
		panel(frame * CFrame.new(0, 0, hd), w, h)
	end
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

-- The anvil on its block, horn to +X: the block a squat box of thick
-- upright staves round a core, as the sheet draws it, `w` by `d` and `h`
-- tall. `frame` is the middle of the block's foot.
local function anvilBlock(
	model: Instance,
	frame: CFrame,
	w: number,
	d: number,
	h: number,
	seed: number
)
	local rng = Random.new(seed)
	local hw, hd = w / 2, d / 2
	local t = 0.16 -- the staves' thickness
	local gap = 0.05
	span(model, "AnvilBlock", C_STUMP, frame, V(-hw + t, 0, -hd + t), V(hw - t, h, hd - t))
	-- staves along a face from a0 to a1, `place` turning (a0, a1, top) into
	-- the stave's corners
	local function staves(
		a0: number,
		a1: number,
		place: (number, number, number) -> (Vector3, Vector3)
	)
		local n = math.max(2, math.round((a1 - a0) / 0.75))
		local step = (a1 - a0) / n
		for i = 0, n - 1 do
			local lo, hi = place(
				a0 + i * step + (if i > 0 then gap / 2 else 0),
				a0 + (i + 1) * step - (if i < n - 1 then gap / 2 else 0),
				h - rng:NextNumber(0, 0.07)
			)
			local lk = if i % 2 == 0 then C_STUMP else C_STAVE
			chamferSpan(model, "AnvilStave", lk, frame, lo, hi, "Y", 0.04, true)
		end
	end
	staves(-hw, hw, function(a, b, top)
		return V(a, 0, hd - t), V(b, top, hd)
	end)
	staves(-hw, hw, function(a, b, top)
		return V(a, 0, -hd), V(b, top, -hd + t)
	end)
	for _, sx in { -1, 1 } do
		staves(-hd + t, hd - t, function(a, b, top)
			local x0 = if sx < 0 then -hw else hw - t
			return V(x0, 0, a), V(x0 + t, top, b)
		end)
	end
	local top = frame * CFrame.new(0, h, 0)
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
	for k, x in { -0.29 * w, -0.1 * w, 0.1 * w, 0.29 * w } do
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
	for k, x in { -0.195 * w, 0, 0.195 * w } do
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
	-- the lamp hangs clear of the wall plate: its wide cap is 0.575 * size
	-- either side of the hook
	reach = math.max(reach, 0.22 + 0.575 * size)
	span(model, "BracketPlate", C_IRON_DARK, mount, V(0, -0.45, -0.18), V(0.1, 0.35, 0.18), true)
	span(model, "BracketArm", C_IRON_DARK, mount, V(0.1, 0.05, -0.07), V(reach, 0.19, 0.07), true)
	-- a gusset under the arm, as big as it can be without meeting the
	-- lamp's narrow top cap or its wide one
	local narrow = reach - 0.19 - 0.3 * size + drop
	local wide = reach - 0.19 - 0.575 * size + drop + 0.2 * size
	local g = math.min(reach * 0.5, 0.5, narrow - 0.04, wide - 0.04)
	if g > 0.08 then
		wedge(
			model,
			"BracketGusset",
			C_IRON_DARK,
			(mount * V(0.1, 0.05, 0)),
			(mount * V(0.1 + g, 0.05, 0)),
			(mount * V(0.1, 0.05 - g, 0)),
			0.06
		)
	end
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

-- A fire in a round-arched mouth on a stone face, as the sheet draws the
-- forge's: a dark hearth recess under a ring of big voussoirs on stone
-- jambs, a bed of embers with flames licking up, and a heap of coal lumps
-- at the front. `frame` is the middle of the mouth's foot on the face (the
-- hearth ledge's top), +Z out of it; `ring` is the voussoirs' depth.
local COAL = look(Enum.Material.Slate, "#4A4048")
local function archMouth(
	model: Instance,
	frame: CFrame,
	width: number,
	height: number,
	ring: number
)
	local r = width / 2
	local spring = height - r -- where the arch starts
	-- the dark recess, a little proud of the face: square below the spring,
	-- round above it
	span(model, "Hearth", HEARTH, frame, V(-r, 0, 0.03), V(r, spring, 0.06))
	rod(model, "Hearth", HEARTH, frame * CFrame.new(0, spring, 0.015) * AXIS_Z, 0.03, width)
	-- jambs of two blocks each, then the ring of voussoirs, each block cut
	-- no wider than the ring's inside allows so neighbours never meet
	local depth = 0.35
	for _, sx in { -1, 1 } do
		local a, b = sx * r, sx * (r + ring)
		local lo, hi = math.min(a, b), math.max(a, b)
		span(
			model,
			"Stone",
			STONE_TONES[3],
			frame,
			V(lo, 0, 0),
			V(hi, spring * 0.5 - JOINT / 2, depth)
		)
		span(
			model,
			"Stone",
			STONE_TONES[1],
			frame,
			V(lo, spring * 0.5 + JOINT / 2, 0),
			V(hi, spring, depth)
		)
	end
	local count = 9
	local blockWidth = 2 * r * math.tan(math.pi / count / 2) - JOINT
	for i = 1, count do
		local angle = math.pi * (i - 0.5) / count
		local mid = r + ring / 2
		piece(
			model,
			"Stone",
			STONE_TONES[(i % #STONE_TONES) + 1],
			V(ring, blockWidth, depth),
			frame
				* CFrame.new(mid * math.cos(angle), spring + mid * math.sin(angle), depth / 2)
				* CFrame.Angles(0, 0, angle)
		)
	end
	-- the fire: a glowing bed of embers at the back, three tongues of flame
	-- over it, and lumps of coal heaped in front
	local bed =
		span(model, "Embers", EMBERS, frame, V(-r * 0.8, 0, 0.06), V(r * 0.8, 0.3, 0.19), true)
	addLight("PointLight", bed, {
		Brightness = 2.6,
		Range = 12,
		Color = Color3.fromRGB(255, 140, 70),
		Shadows = false,
	})
	for k, fl in { { -0.45, 0.5, 0.6 }, { 0.02, 0.8, 0.8 }, { 0.46, 0.45, 0.55 } } do
		local x, h, w = fl[1] * r, fl[2] * height, fl[3] * r * 0.5
		local z = if k == 2 then 0.09 else 0.16
		local base = frame:PointToWorldSpace(V(x, 0.3, z))
		local top = frame:PointToWorldSpace(V(x, 0.3 + h, z))
		local side = frame:VectorToWorldSpace(V(w, 0, 0))
		local lk = if k == 2 then FLAME else EMBERS
		wedge(model, "Flame", lk, base, base - side, top, 0.06)
		wedge(model, "Flame", lk, base, base + side, top, 0.06)
	end
	for k, lump in { { -0.95, 0.5, 12 }, { -0.3, 0.6, -9 }, { 0.38, 0.55, 20 }, { 1.0, 0.45, -14 } } do
		local s = lump[2] * r * 0.62
		local tall = s * (0.8 + 0.1 * (k % 2))
		chamfered(
			model,
			"Coal",
			COAL,
			frame
				* CFrame.new(lump[1] * r * 0.72, tall / 2, 0.56)
				* CFrame.Angles(0, math.rad(lump[3]), 0),
			V(s, tall, s),
			"Y",
			s * 0.3,
			true
		)
	end
end

-- The forge as the sheet draws it: a squat stone oven with a big round
-- arch round its mouth, a hearth ledge across its front with the fire and
-- coals on it, and a square stack of blocks rising from its back up
-- through the loft. `frame` is the middle of its front face at the foot,
-- +Z out of the mouth.
-- The oven runs from FORGE_LEFT to FORGE_RIGHT of the mouth's middle; the
-- stack, FORGE_STACK either side of FORGE_STACK_X, rises flush with its front
-- so the loft's girder can butt into it.
local FORGE_LEFT, FORGE_RIGHT, FORGE_DEPTH, FORGE_HEIGHT = -4.6, 3.2, 4.0, 6.2
local FORGE_STACK, FORGE_STACK_X = 2.1, -2.4
local FORGE_STACK_BACK = -3.6
local FORGE_LEDGE = 2.25 -- the hearth ledge's top
local function forge(model: Instance, frame: CFrame, seed: number)
	local x0, x1 = FORGE_LEFT, FORGE_RIGHT
	masonry(model, frame, V(x0, 0, -FORGE_DEPTH), V(x1, FORGE_HEIGHT, 0), 0.78, { -1, 1 }, seed)
	-- a soot-dark cap over the oven, the stack standing on it
	chamferSpan(
		model,
		"ForgeHood",
		STONE_TONES[4],
		frame,
		V(x0 + 0.15, FORGE_HEIGHT, -FORGE_DEPTH + 0.15),
		V(x1 - 0.15, FORGE_HEIGHT + 0.45, -0.15),
		"X",
		0.15
	)
	masonry(
		model,
		frame,
		V(FORGE_STACK_X - FORGE_STACK, FORGE_HEIGHT + 0.45, FORGE_STACK_BACK),
		V(FORGE_STACK_X + FORGE_STACK, 15.2, 0),
		0.9,
		{ -1, 1 },
		seed + 1
	)
	chamferSpan(
		model,
		"ForgeCap",
		STONE_TONES[2],
		frame,
		V(FORGE_STACK_X - FORGE_STACK - 0.2, 15.2, FORGE_STACK_BACK - 0.2),
		V(FORGE_STACK_X + FORGE_STACK + 0.2, 15.6, 0.2),
		"Y",
		0.12
	)
	-- the hearth ledge the fire sits on, at waist height, standing off the
	-- face by the hearth disc's thickness (the disc dips below its top)
	chamferSpan(
		model,
		"ForgeLedge",
		STONE_TONES[3],
		frame,
		V(x0 - 0.1, FORGE_LEDGE - 0.4, 0.03),
		V(x1 + 0.1, FORGE_LEDGE, 0.9),
		"X",
		0.1
	)
	archMouth(model, frame * CFrame.new(0, FORGE_LEDGE, 0), 3.2, 3.0, 1.1)
	-- soot licked up the face from the mouth
	decalSheet(
		model,
		frame * CFrame.new(0, 5.4, 0.4),
		V(4.6, 2.6, 0.02),
		Enum.NormalId.Back,
		"DecalSoot",
		0.2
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

-- The painted backdrop past the courtyard: sky, clouds, round trees and a
-- far village on one big upright sheet facing the camera, shown unlit so it
-- reads as distance rather than as a lit wall. Its image is Backdrop in
-- Shared.TextureIds; the sheet is there (bare) until that is uploaded.
-- The sheet is wide enough to fill a bench camera's view, far wider than a
-- bay, so it lies in the same plane as its neighbours' and overlaps them:
-- shown together they would fight over every pixel and flicker. So every
-- painting is built switched off, and each client turns on only the one
-- behind its own bench (Client.Controllers.Backdrop).
local BACKDROP_Z = -78
local BACKDROP_FOOT = -6 -- its bottom edge, below the ground so no gap shows
local BACKDROP_SIZE = Vector2.new(184, 69)
local function backdrop(model: Instance, foot: CFrame)
	local sheet = Instance.new("Part")
	sheet.Name = "Backdrop"
	sheet.Anchored = true
	sheet.CanCollide = false
	sheet.CanQuery = false
	sheet.CanTouch = false
	sheet.CastShadow = false
	sheet.Transparency = 1
	sheet.Size = Vector3.new(BACKDROP_SIZE.X, BACKDROP_SIZE.Y, 0.2)
	sheet.CFrame = foot * CFrame.new(0, BACKDROP_SIZE.Y / 2, 0)
	sheet.Parent = model
	local image = Textures.image("Backdrop")
	if not image then
		return
	end
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Painting"
	gui.Face = Enum.NormalId.Back -- +Z, toward the camera
	gui.Enabled = false -- see above
	gui.LightInfluence = 0
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 8
	gui.Parent = sheet
	local label = Instance.new("ImageLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Image = image
	label.Parent = gui
end

-- Storey heights of the timber frames either side, read off the render's
-- beams with the camera fitted to it: the ground posts carry girders, the
-- girders joists and (on the left) a boarded loft, and upper posts on the
-- girders carry a plate.
local GIRDER_LO, GIRDER_HI = 7.4, 8.1
local JOIST_HI = 8.7
local FLOOR_HI = 8.95
local PLATE_LO, PLATE_HI = 11.6, 12.3

-- A girder along X from x0 to x1 at depth z of `frame`, its top at `top`.
local function girderX(model: Instance, f: CFrame, x0: number, x1: number, z: number, top: number)
	beamBetween(model, C_BEAM, f * V(x0, top, z), f * V(x1, top, z), 0.9, 0.7)
end

-- The same along Z, from z0 to z1 at x.
local function girderZ(model: Instance, f: CFrame, x: number, z0: number, z1: number, top: number)
	beamBetween(model, C_BEAM, f * V(x, top, z0), f * V(x, top, z1), 0.9, 0.7)
end

-- A loft's floor: boards across the joists from x0 to x1 and z0 (front)
-- back to z1, lying on JOIST_HI, broken round `holes` ({x0, x1, z0, z1},
-- x0 < x1, z0 < z1) where a stack or a post comes up through it.
local function loftBoards(
	model: Instance,
	f: CFrame,
	x0: number,
	x1: number,
	z0: number,
	z1: number,
	holes: { { number } },
	seed: number
)
	local rng = Random.new(seed)
	local z = z0
	while z > z1 + 0.05 do
		local back = math.max(z - rng:NextNumber(0.9, 1.2), z1)
		local runs = { { x0, x1 } }
		for _, hole in holes do
			if hole[3] < z and hole[4] > back then
				local kept = {}
				for _, run in runs do
					if hole[1] < run[2] and hole[2] > run[1] then
						table.insert(kept, { run[1], hole[1] })
						table.insert(kept, { hole[2], run[2] })
					else
						table.insert(kept, run)
					end
				end
				runs = kept
			end
		end
		for _, run in runs do
			if run[2] - run[1] > 0.3 then
				span(
					model,
					"LoftBoard",
					if rng:NextNumber() < 0.5 then C_PLANK else C_PLANK_DARK,
					f,
					V(run[1], JOIST_HI, back + 0.03),
					V(run[2], FLOOR_HI, z - 0.03),
					true
				)
			end
		end
		z = back
	end
end

-- A stack of chunky stone blocks `courses` high, each course `course` tall
-- and one or two blocks across `w` by `d`, a little in from the one under
-- it, standing on the ground at (x, z) of `frame`.
local function blockStack(
	model: Instance,
	f: CFrame,
	x: number,
	z: number,
	w: number,
	d: number,
	courses: number,
	course: number,
	seed: number
)
	local rng = Random.new(seed)
	for k = 0, courses - 1 do
		local inset = k * 0.06
		local x0, x1 = x - w / 2 + inset, x + w / 2 - inset
		local z0, z1 = z - d / 2 + inset, z + d / 2 - inset
		local y0, y1 = k * course, (k + 1) * course
		local tone = function(): Look
			return STONE_TONES[rng:NextInteger(1, #STONE_TONES)]
		end
		if x1 - x0 > 1.6 and rng:NextNumber() < 0.75 then
			local cut = x0 + (x1 - x0) * rng:NextNumber(0.38, 0.62)
			chamferSpan(model, "Block", tone(), f, V(x0, y0, z0), V(cut - 0.03, y1, z1), "Y", 0.1)
			chamferSpan(model, "Block", tone(), f, V(cut + 0.03, y0, z0), V(x1, y1, z1), "Y", 0.1)
		else
			chamferSpan(model, "Block", tone(), f, V(x0, y0, z0), V(x1, y1, z1), "Y", 0.1)
		end
	end
end

-- The open smithy on the left of the courtyard (the render's left half): a
-- two-storey timber frame on stone plinths with a boarded loft over the
-- ground floor, the forge against the outer side with its stack up
-- through the loft, the anvil and a crate before it, and a tool rack and a
-- shelf of bottles against the back wall under a window.
local function leftSmithy(model: Instance, f: CFrame, index: number)
	local seed = index * 29
	local edge = -6.9 -- the courtyard side
	local outer = -27.5 -- the outer wall's face
	local front, mid = -12.45, -19.8 -- the two frames' lines
	local backZ = -23.6 -- the back wall's face
	local p1, p2, b1 = -12.3, -7.8, -12.6 -- the front post, the corner post, the back post

	-- ground posts on stone plinths, the girders on them
	stonePier(model, f, p1, front, 0.95, 2.8, seed + 1)
	timberPost(model, f, p1, front, 2.8, GIRDER_LO, 1.5)
	stonePier(model, f, p2, mid, 1.05, 2.4, seed + 2)
	timberPost(model, f, p2, mid, 2.4, GIRDER_LO, 1.4)
	stonePier(model, f, b1, mid, 0.55, 0.5, seed + 3)
	timberPost(model, f, b1, mid, 0.5, GIRDER_LO, 0.8)
	-- the front girder butts into the forge's stack from either side
	local fx, fz = -17.4, -12.0 -- the forge's mouth, middle of its foot
	local s0 = fx + FORGE_STACK_X - FORGE_STACK
	local s1 = fx + FORGE_STACK_X + FORGE_STACK
	girderX(model, f, outer, s0, front, GIRDER_HI)
	girderX(model, f, s1, -9.3, front, GIRDER_HI)
	girderX(model, f, outer, edge, mid, GIRDER_HI)
	knee(model, C_BEAM, f * V(p1 - 0.75, GIRDER_LO, front), V(-1, 0, 0), 0.9, 0.45)
	knee(model, C_BEAM, f * V(p2 - 0.7, GIRDER_LO, mid), V(-1, 0, 0), 1.4, 0.45)

	-- joists across the girders onto the back wall, the loft's boards on them
	for _, x in { -25.9, -22.4, -15.9, -13.8, -10.0 } do
		beamBetween(
			model,
			C_BEAM,
			f * V(x, JOIST_HI, backZ - 1),
			f * V(x, JOIST_HI, -11.2),
			0.7,
			0.6
		)
	end
	loftBoards(model, f, outer, -8.9, -11.2, backZ - 1, {
		{ s0 - 0.05, s1 + 0.05, fz + FORGE_STACK_BACK - 0.05, fz + 0.05 },
		{ p1 - 0.8, p1 + 0.8, front - 0.8, front + 0.8 },
	}, seed + 11)

	-- the upper storey: posts on the girders, a plate on them, open to the sky
	timberPost(model, f, p1, front, GIRDER_HI, PLATE_LO, 1.5)
	timberPost(model, f, p2, mid, GIRDER_HI, PLATE_LO, 1.4)
	girderX(model, f, outer, s0, front, PLATE_HI)
	girderX(model, f, s1, edge, front, PLATE_HI)
	girderX(model, f, outer, edge, mid, PLATE_HI)
	for _, brace in { { p1 - 0.75, front, -1 }, { p1 + 0.75, front, 1 }, { p2 - 0.7, mid, -1 } } do
		knee(model, C_BEAM, f * V(brace[1], PLATE_LO, brace[2]), V(brace[3], 0, 0), 1.4, 0.45)
	end

	-- the back wall with a window over the bottle shelf, the outer wall
	local w0, w1, sill, head = -13.5, -11.1, 4.0, 6.5
	local wall = f * CFrame.new(0, 0, backZ - 1)
	masonry(model, wall, V(outer, 0, 0), V(w0, GIRDER_HI, 1), 0.8, {}, seed + 4)
	masonry(model, wall, V(w1, 0, 0), V(edge, GIRDER_HI, 1), 0.8, { 1 }, seed + 5)
	masonry(model, wall, V(w0, 0, 0), V(w1, sill, 1), 0.8, {}, seed + 6)
	masonry(model, wall, V(w0, head, 0), V(w1, GIRDER_HI, 1), 0.6, {}, seed + 7)
	span(
		model,
		"WindowBar",
		C_BEAM,
		wall,
		V((w0 + w1) / 2 - 0.08, sill, 0.4),
		V((w0 + w1) / 2 + 0.08, head, 0.6),
		true
	)
	span(model, "OuterWall", STONE_TONES[2], f, V(outer - 1, 0, backZ - 1), V(outer, PLATE_LO, -6))

	-- the forge against the outer side, a crate before it, the anvil
	forge(model, f * CFrame.new(fx, 0, fz), seed + 8)
	boxCrate(model, f * CFrame.new(-16.8, 0, -9.95), 3.6, 2.2, 2.2, 1)
	anvilBlock(
		model,
		f * CFrame.new(-11.8, 0, -9.55) * CFrame.Angles(0, math.rad(-4), 0),
		3.8,
		2.2,
		1.5,
		seed + 9
	)

	-- the tool rack and the shelf of bottles under the window
	standRack(model, f * CFrame.new(-11.3, 0, -18.5), 4.4, 3.2)
	jarShelf(model, f * CFrame.new((w0 + w1) / 2, sill, backZ), 4.2, seed + 10)

	-- the banner hung before the girder on two straps, lanterns
	local flag = f * CFrame.new(-8.95, 7.9, -18.9)
	banner(model, flag, 1.7, 3.1)
	for _, x in { -0.75, 0.75 } do
		span(
			model,
			"BannerStrap",
			IRON_LOOK,
			flag,
			V(x - 0.05, -0.05, -0.45),
			V(x + 0.05, 0.05, -0.04),
			true
		)
	end
	bracketLantern(model, f * CFrame.new(p1 + 0.75, 7.0, front), 0.8, 0.1, 0.95)
	-- one hung on a chain from the loft further in
	local hang = f * CFrame.new(-18.9, 5.1, -21.0)
	local capTop = 5.1 + 1.15 * 0.9
	rod(
		model,
		"LanternChain",
		C_IRON_DARK,
		f * CFrame.new(-18.9, (capTop + JOIST_HI) / 2, -21.0) * AXIS_Y,
		JOIST_HI - capTop,
		0.08,
		true
	)
	lantern(model, hang, 0.9)
end

-- The open hall on the right of the courtyard (the render's right half),
-- the same frame without the loft: posts on plinths, girders, upper posts
-- and a plate, open to the sky over a low back wall, with crates, a barrel
-- and stacks of blocks under it.
local function rightHall(model: Instance, f: CFrame, index: number)
	local seed = index * 31
	local edge = 7.4 -- the courtyard-side posts' line
	local outer = 28.5
	local front, mid = -12.5, -21.0
	local q1z = -24.0 -- the courtyard-side post at the back
	local q2, q3 = 16.0, 16.7 -- the inner posts on the front and middle lines
	local backZ = -25.6
	local turn = CFrame.Angles(0, math.pi, 0)

	stonePier(model, f, edge, front, 0.9, 2.0, seed + 1)
	timberPost(model, f, edge, front, 2.0, GIRDER_LO, 1.4)
	stonePier(model, f, edge, q1z, 0.9, 2.4, seed + 2)
	timberPost(model, f, edge, q1z, 2.4, GIRDER_LO, 1.4)
	stonePier(model, f, q2, front, 1.15, 1.75, seed + 3)
	timberPost(model, f, q2, front, 1.75, GIRDER_LO, 1.3)
	stonePier(model, f, q3, mid, 0.85, 1.6, seed + 4)
	timberPost(model, f, q3, mid, 1.6, GIRDER_LO, 1.2)
	girderZ(model, f, edge, -25.0, -10.8, GIRDER_HI)
	girderX(model, f, edge + 0.45, outer, front, GIRDER_HI)
	girderX(model, f, edge + 0.45, outer, mid, GIRDER_HI)
	knee(model, C_BEAM, f * V(edge, GIRDER_LO, q1z + 0.7), V(0, 0, 1), 1.4, 0.45)
	knee(model, C_BEAM, f * V(edge, GIRDER_LO, front - 0.7), V(0, 0, -1), 1.4, 0.45)
	knee(model, C_BEAM, f * V(q2 + 0.65, GIRDER_LO, front), V(1, 0, 0), 1.4, 0.45)
	knee(model, C_BEAM, f * V(q3 - 0.6, GIRDER_LO, mid), V(-1, 0, 0), 1.4, 0.45)
	knee(model, C_BEAM, f * V(q3 + 0.6, GIRDER_LO, mid), V(1, 0, 0), 1.4, 0.45)

	-- the upper storey
	timberPost(model, f, edge, front, GIRDER_HI, PLATE_LO, 1.4)
	timberPost(model, f, edge, q1z, GIRDER_HI, PLATE_LO, 1.4)
	timberPost(model, f, q2, front, GIRDER_HI, PLATE_LO, 1.3)
	timberPost(model, f, q3, mid, GIRDER_HI, PLATE_LO, 1.2)
	girderZ(model, f, edge, -25.0, -10.8, PLATE_HI)
	girderX(model, f, edge + 0.45, outer, front, PLATE_HI)
	girderX(model, f, edge + 0.45, outer, mid, PLATE_HI)
	knee(model, C_BEAM, f * V(q2 + 0.65, PLATE_LO, front), V(1, 0, 0), 2.4, 0.5)
	knee(model, C_BEAM, f * V(q2 - 0.65, PLATE_LO, front), V(-1, 0, 0), 1.4, 0.45)
	knee(model, C_BEAM, f * V(q3 - 0.6, PLATE_LO, mid), V(-1, 0, 0), 1.4, 0.45)
	knee(model, C_BEAM, f * V(edge, PLATE_LO, q1z + 0.7), V(0, 0, 1), 1.4, 0.45)

	-- the low back wall
	local wall = f * CFrame.new(0, 0, backZ - 1)
	masonry(model, wall, V(edge - 0.9, 0, 0), V(outer + 1.5, 4.9, 1), 0.82, { -1 }, seed + 5)

	-- a wide crate, a barrel and the stacks of blocks behind them
	boxCrate(model, f * CFrame.new(10.65, 0, -15.9), 3.9, 2.1, 2.4, -1)
	polyBarrel(model, f * CFrame.new(12.55, 0, -10.8), 2.45, 2.7)
	blockStack(model, f, 9.4, -20.0, 2.6, 1.8, 3, 0.95, seed + 6)
	blockStack(model, f, 13.0, -21.8, 2.4, 1.6, 3, 0.9, seed + 7)
	blockStack(model, f, 19.6, -14.6, 2.4, 1.6, 2, 0.85, seed + 8)
	blockStack(model, f, 21.5, -21.5, 3.0, 1.8, 3, 0.9, seed + 9)

	-- lanterns on the posts' courtyard sides
	bracketLantern(model, f * CFrame.new(q2 - 0.65, 7.0, front) * turn, 0.65, 0.1, 1.0)
	bracketLantern(model, f * CFrame.new(edge - 0.7, 7.0, q1z) * turn, 0.9, 0.1, 0.9)
end

-- The low back wall across the courtyard with its timber gate, and the
-- crates and stacks of blocks before it.
local function backGate(model: Instance, f: CFrame, index: number)
	local rng = Random.new(index * 37 + 1)
	-- the wall of chunky stones across the bay
	local x = -COURT_HALF
	while x < COURT_HALF do
		local x1 = x + rng:NextNumber(2.2, 3.4)
		if x1 > COURT_HALF - 1 then
			x1 = COURT_HALF -- the last stone takes up the rest, never a sliver
		end
		chamferSpan(
			model,
			"BackWall",
			STONE_TONES[rng:NextInteger(1, #STONE_TONES)],
			f,
			V(x + 0.05, 0, COURT_BACK - 0.9),
			V(x1 - 0.05, rng:NextNumber(1.1, 1.3), COURT_BACK),
			"X",
			0.12,
			true
		)
		x = x1
	end
	-- the gate: two posts braced to a lintel, between two taller posts
	-- carrying the beam over it
	local gz = -33.0
	for _, px in { -4.0, 5.8 } do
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
		timberPost(model, f, px, gz, 0.5, 6.3, 1.1)
		for _, side in { -1, 1 } do
			knee(model, C_BEAM, f * V(px + side * 0.55, 6.3, gz), V(side, 0, 0), 1.0, 0.45)
		end
	end
	beamBetween(model, C_BEAM, f * V(-5.4, 7.2, gz), f * V(7.2, 7.2, gz), 1.0, 0.9)
	local outerL, outerR = -7.9, 9.5
	for _, px in { outerL, outerR } do
		stonePier(model, f, px, gz, 0.85, 1.6, index * 37 + (if px < 0 then 7 else 8))
		timberPost(model, f, px, gz, 1.6, 12.0, 1.3)
		chamferSpan(
			model,
			"PostCap",
			C_BEAM,
			f,
			V(px - 0.8, 12.0, gz - 0.8),
			V(px + 0.8, 12.4, gz + 0.8),
			"Y",
			0.1
		)
		-- a short beam out from its outer side on a brace, toward the halls
		local out = if px < 0 then -1 else 1
		local face = px + out * 0.65
		beamBetween(
			model,
			C_BEAM,
			f * V(face, 11.0, gz),
			f * V(face + out * 3.5, 11.0, gz),
			0.8,
			0.7
		)
		knee(model, C_BEAM, f * V(face, 10.3, gz), V(out, 0, 0), 1.2, 0.45)
	end
	beamBetween(
		model,
		C_TIMBER,
		f * V(outerL + 0.65, 8.3, gz),
		f * V(outerR - 0.65, 8.3, gz),
		1.2,
		1.1
	)
	bracketLantern(model, f * CFrame.new(outerL + 0.65, 6.3, gz), 1.0, 0.1, 0.85)

	-- crates before the gate, stacks of blocks behind them
	boxCrate(model, f * CFrame.new(-3.3, 0, -19.95), 2.4, 1.7, 2.1, 1)
	boxCrate(model, f * CFrame.new(5.0, 0, -19.2), 2.4, 1.65, 2.2, -1)
	blockStack(model, f, -5.6, -22.8, 3.2, 1.6, 3, 0.83, index * 37 + 2)
	blockStack(model, f, -1.05, -22.6, 0.8, 0.8, 3, 0.8, index * 37 + 3)
	blockStack(model, f, 5.0, -22.8, 2.8, 1.6, 3, 0.83, index * 37 + 4)
	blockStack(model, f, 1.8, -30.4, 1.6, 1.2, 2, 0.7, index * 37 + 5)
	blockStack(model, f, -1.9, -31.0, 1.2, 1.0, 2, 0.7, index * 37 + 6)
end

-- Beyond the gate: the ground out to a low far parapet, then the painted
-- backdrop of trees, a village and clouds under the sky (see Backdrop).
local function beyondWall(model: Instance, f: CFrame, index: number)
	local rng = Random.new(index * 41 + 5)
	span(model, "Field", C_GRASS, f, V(-COURT_HALF, -0.1, -80), V(COURT_HALF, 0, COURT_BACK - 0.9))
	local x = -COURT_HALF
	while x < COURT_HALF do
		local x1 = x + rng:NextNumber(2.6, 4)
		if x1 > COURT_HALF - 1 then
			x1 = COURT_HALF -- the last stone takes up the rest, never a sliver
		end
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
end

-- The scenery goes in its own model, "Courtyard". It is the stand-in for the
-- 3D mesh courtyard the bench's player puts up round the bench
-- (Client.Controllers.CourtyardMesh), which hides this model on that client
-- only, so collisions stay and other players still see it. The backdrop
-- stays a direct child of the station: Client.Controllers.Backdrop looks
-- for it there.
local function dressCourtyard(model: Model, origin: Vector3, index: number)
	local f = CFrame.new(origin)
	local court = Instance.new("Model")
	court.Name = "Courtyard"
	court.Parent = model
	courtPaving(court, f, -COURT_HALF, COURT_HALF, COURT_FRONT, COURT_BACK - 0.9, index * 17 + 3)
	leftSmithy(court, f, index)
	rightHall(court, f, index)
	backGate(court, f, index)
	beyondWall(court, f, index)
	backdrop(model, f * CFrame.new(0, BACKDROP_FOOT, BACKDROP_Z))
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
		Position = origin + Vector3.new(0, BENCH_HEIGHT + BLOCK_SIZE.Y / 2, BLOCK_Z),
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
	setBlockMaterial(model, Config.MATERIALS[1].id)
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
	root.Anchored = true -- at the bench, stay put (the plaza lets them walk: Server.Systems.Plaza)
	player:SetAttribute("Where", "bench")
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
		setBlockMaterial(station, Config.MATERIALS[1].id)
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
	if station:GetAttribute("Material") ~= state.material then
		setBlockMaterial(station, state.material)
	end
	local boss = state.boss
	station:SetAttribute("Active", state.active)
	station:SetAttribute("Level", state.level)
	station:SetAttribute("Material", state.material)
	station:SetAttribute("Boss", if boss then boss.id else "")
	-- in a boss fight, the deepest nail stands for the fight's progress
	local depth, bend = state.depth, state.bend
	if boss then
		depth, bend = 0, 0
		for _, nail in boss.nails do
			if nail.depth >= depth then
				depth, bend = nail.depth, nail.bend
			end
		end
	end
	station:SetAttribute("Depth", depth)
	station:SetAttribute("Bend", bend)
	station:SetAttribute("SwayStart", state.swayStart)
	station:SetAttribute("SwayPeriod", state.swayPeriod)
	station:SetAttribute("SwaySlowAt", state.swaySlowAt)
	station:SetAttribute("Rank", state.rank or 1)
	station:SetAttribute("PausedAt", state.pausedAt)
	if outcome then
		station:SetAttribute("Snapped", outcome.snapped)
		station:SetAttribute("StrikeX", outcome.hammerX)
		station:SetAttribute("StrikeQuality", outcome.quality)
		station:SetAttribute("StrikeStrength", outcome.strength)
		station:SetAttribute("StrikeCompleted", outcome.nailCompleted)
		-- the strike that beat a boss (a boss also arrives on a completing strike)
		station:SetAttribute("StrikeBossWon", outcome.bossWon)
		station:SetAttribute("StrikeNail", outcome.nail)
		-- last, so clients see the fields above when the counter ticks
		station:SetAttribute("StrikeSeq", ((station:GetAttribute("StrikeSeq") :: number?) or 0) + 1)
	else
		station:SetAttribute("Snapped", false)
	end
	local material = Materials.get(state.material)
	setSign(station, player.DisplayName, `{material.name} · {Format.percent(depth)}`)
end

function Stations.resetRun(player: Player)
	local station = byPlayer[player]
	if not station then
		return
	end
	station:SetAttribute("Active", false)
	station:SetAttribute("Level", 1)
	station:SetAttribute("Material", Config.MATERIALS[1].id)
	station:SetAttribute("Boss", "")
	station:SetAttribute("Depth", 0)
	station:SetAttribute("Bend", 0)
	station:SetAttribute("Snapped", false)
	setBlockMaterial(station, Config.MATERIALS[1].id)
	setSign(station, player.DisplayName, "")
end

-- Back on the bench step from the plaza (a fresh character always starts there).
function Stations.placeAtBench(player: Player)
	local character = player.Character
	if character then
		task.spawn(placeCharacter, player, character)
	end
end

function Stations.setHammer(player: Player, hammer: HammerData)
	local station = byPlayer[player]
	if not station then
		return
	end
	station:SetAttribute("HammerTemplate", hammer.template)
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
