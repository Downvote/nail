--!strict
-- The smithy street and its nailing stations. Every player gets their own bench:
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
local PlayerData = require(script.Parent.PlayerData)

type RunState = Types.RunState
type StrikeOutcome = Types.StrikeOutcome
type HammerData = Types.HammerData

-- Like the mockup: the plank being nailed lies on a pile of two more planks
-- on the flagstones, the bottom one the widest. The plank is short enough
-- that the hammer and nail are big beside it, and long enough that the
-- hammer's whole sway stays over it.
local BASE_SIZE = Vector3.new(10.8, 0.95, 3.9) -- the bottom plank
local BASE_X = 0.45 -- it pokes out further on the right
local MIDDLE_SIZE = Vector3.new(9.9, 0.75, 3.3) -- the plank between
local MIDDLE_X = 0.1
local BENCH_HEIGHT = BASE_SIZE.Y + MIDDLE_SIZE.Y -- top of the pile the plank lies on
local BLOCK_SIZE = Vector3.new(9.6, 0.72, 3.2) -- the plank the nail goes into
-- The player stands behind the camera, which looks over the plank from the
-- front, so the hammer seems to be in their own hand.
local STEP_OFFSET = Vector3.new(0, 1, 19)
local FLOOR_LENGTH = 2048
local BEAM_Y = 14.4 -- the timber beam across the top of the shot
local BEAM_Z = -12
local BEAM_DEPTH = 1.8 -- the beams' height
-- The front beam's posts either side of each bench: the right one closer in,
-- where the mockup has it (a third of the way in from the right edge of the
-- shot's last fifth), the left one at the frame's edge.
local LEFT_POST_X = -14
local RIGHT_POST_X = 11.8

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

-- Recolours a bevelled box and its trim.
local function setBevelledLook(core: BasePart, material: Enum.Material, color: Color3)
	local wear = core:GetAttribute("Wear")
	core.Material = material
	core.Color = color
	for _, trim in core:GetChildren() do
		if trim:IsA("BasePart") then
			trim.Material = material
			trim.Color = if trim:GetAttribute("Edge") and type(wear) == "number"
				then Bevel.worn(color, wear)
				else color
		end
	end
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
type Look = { material: Enum.Material, color: Color3, reflectance: number? }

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
	w.Parent = model
	return w
end

local TIMBER = Color3.fromHex("#6A442E")
local LANTERN_GLOW = Color3.fromHex("#F7A85A")

local TIMBER_LOOK = look(Enum.Material.Wood, "#6A442E")
local DARK_WOOD = look(Enum.Material.Wood, "#3A2618")
local BATTEN_WOOD = look(Enum.Material.Wood, "#6E4A2A")
local TABLE_WOOD = look(Enum.Material.Wood, "#8A5E3A")
local CRATE_WOOD = look(Enum.Material.WoodPlanks, "#B08050")
local FRESH_WOOD = look(Enum.Material.Wood, "#C79C68")
local SEASONED_WOOD = look(Enum.Material.Wood, "#9E7147")
local HANDLE_WOOD = look(Enum.Material.Wood, "#8C5A32")
local STUMP_WOOD = look(Enum.Material.Wood, "#6A4830")
local IRON_LOOK = look(Enum.Material.Metal, "#2B2522", 0.04)
local STEEL = look(Enum.Material.Metal, "#8E9196", 0.08)
local STONE = look(Enum.Material.Slate, "#5E585C")
local WHETSTONE = look(Enum.Material.Sandstone, "#6C6660")
local ROPE = look(Enum.Material.Fabric, "#A88A5C")
local SACKCLOTH = look(Enum.Material.Fabric, "#B39A6C")
local LEATHER = look(materialEnum("Leather"), "#5A3826")
local SAWDUST = look(Enum.Material.Sand, "#D9BE8C")
local SHAVINGS = look(Enum.Material.Wood, "#E2C08E")
local WATER = look(Enum.Material.SmoothPlastic, "#34444E")
local GLOW_LOOK: Look = { material = Enum.Material.Neon, color = LANTERN_GLOW }
-- jars and tins on the shelves
local POTS: { Look } = {
	look(Enum.Material.SmoothPlastic, "#9A6A2E"),
	look(Enum.Material.Metal, "#7C776C"),
	look(Enum.Material.SmoothPlastic, "#55704E"),
	look(Enum.Material.Metal, "#7A3A2E"),
	look(Enum.Material.SmoothPlastic, "#C8B48A"),
}

-- The benches stand in a smithy street on a summer afternoon, lit by the
-- high sun and the sky (see Lighting in default.project.json). The ground and
-- the long beam are shared; each bay dresses its own stretch of the street.
local function buildWorld()
	local world = Instance.new("Folder")
	world.Name = "Yard"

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

	-- A timber beam along the street over the top of the shot, resting on
	-- the bays' front posts.
	decor({
		Name = "Beam",
		Size = Vector3.new(FLOOR_LENGTH, BEAM_DEPTH, 1.6),
		Position = Vector3.new(midX, BEAM_Y, BEAM_Z),
		Material = Enum.Material.Wood,
		Color = TIMBER,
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
		local material = Materials.get(materialIndex)
		setBevelledLook(
			block,
			materialEnum(material.robloxMaterial),
			Color3.fromHex(material.color)
		)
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

-- The plank lies on a pile of two wider planks laid straight on the
-- flagstones, an offcut pushed in at the right. The front faces the camera
-- (+Z). Returns the middle plank, the station model's PrimaryPart.
local function buildBench(model: Model, origin: Vector3): Part
	bevelled({
		Name = "BenchBase",
		Size = BASE_SIZE,
		Position = origin + Vector3.new(BASE_X, BASE_SIZE.Y / 2, 0),
		Material = Enum.Material.Wood,
		Color = Color3.fromHex("#A26C42"),
		Parent = model,
	}, 0.12, 0.22)
	local board = bevelled({
		Name = "BenchTop",
		Size = MIDDLE_SIZE,
		Position = origin + Vector3.new(MIDDLE_X, BASE_SIZE.Y + MIDDLE_SIZE.Y / 2, 0),
		Material = Enum.Material.Wood,
		Color = Color3.fromHex("#B27A4A"),
		Parent = model,
	}, 0.1, 0.22)
	-- an offcut pushed in beside the middle plank, on the bottom one
	local offcutX = MIDDLE_X + MIDDLE_SIZE.X / 2
	bevelled({
		Name = "Offcut",
		Size = Vector3.new(0.7, 0.55, 1.2),
		Position = origin + Vector3.new(offcutX + 0.35, BASE_SIZE.Y + 0.275, 0.85),
		Material = Enum.Material.Wood,
		Color = Color3.fromHex("#B8824F"),
		Parent = model,
	}, 0.06, 0.2)

	-- A rubber mat round the step where the player stands (behind the
	-- camera), and sawdust and shavings swept round the pile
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
-- The street's timber frame
---------------------------------------------------------------------------
-- A post on a stone pad, carrying the beam at height `beamY`: it stops under
-- the beam and carries on a little way above it.
local function post(model: Model, origin: Vector3, x: number, z: number, beamY: number)
	local frame = CFrame.new(origin + V(x, 0, z))
	span(model, "PostPad", STONE, frame, V(-1.1, 0, -1.1), V(1.1, 0.4, 1.1))
	span(model, "Post", TIMBER_LOOK, frame, V(-0.8, 0.4, -0.8), V(0.8, beamY - BEAM_DEPTH / 2, 0.8))
	span(
		model,
		"Post",
		TIMBER_LOOK,
		frame,
		V(-0.8, beamY + BEAM_DEPTH / 2, -0.8),
		V(0.8, beamY + BEAM_DEPTH / 2 + 2.5, 0.8)
	)
end

-- A diagonal brace in the corner between the post at x and the front beam,
-- on the post's inner side (side = -1 for the left post), its ends cut to
-- sit flat on both.
local function brace(model: Model, origin: Vector3, x: number, side: number)
	local run, width = 3.4, 0.9
	local w = width / 2
	local corner = origin + V(x - side * 0.8, BEAM_Y - BEAM_DEPTH / 2, BEAM_Z)
	local along = V(-side, 1, 0).Unit
	local across = V(side, 1, 0).Unit
	local foot = corner - V(0, run, 0)
	local function at(t: number, s: number): Vector3
		return foot + along * t + across * s
	end
	local diagonal = run * math.sqrt(2)
	piece(
		model,
		"PostBrace",
		TIMBER_LOOK,
		V(diagonal - width, width, width),
		CFrame.fromMatrix(at(diagonal / 2, 0), along, across, along:Cross(across))
	)
	wedge(model, "PostBrace", TIMBER_LOOK, at(w, -w), at(w, w), at(-w, -w), width)
	local top = diagonal - w
	wedge(model, "PostBrace", TIMBER_LOOK, at(top, -w), at(top, w), at(top + width, -w), width)
end

-- A lantern hanging from an iron arm off the front of the post at x.
-- A lantern with its glass centred at `lamp`: an iron cap (its top 1.15
-- above the middle of the glass) and base, corner bars and a warm light.
local function lantern(model: Model, lamp: CFrame)
	span(model, "LanternCap", IRON_LOOK, lamp, V(-0.3, 0.95, -0.3), V(0.3, 1.15, 0.3), true)
	span(model, "LanternCap", IRON_LOOK, lamp, V(-0.575, 0.65, -0.575), V(0.575, 0.95, 0.575), true)
	span(model, "LanternBase", IRON_LOOK, lamp, V(-0.52, -0.85, -0.52), V(0.52, -0.65, 0.52), true)
	local glass =
		span(model, "LanternGlass", GLOW_LOOK, lamp, V(-0.4, -0.65, -0.4), V(0.4, 0.65, 0.4), true)
	glass.Transparency = 0.1
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			local x0, z0 = if sx < 0 then -0.52 else 0.4, if sz < 0 then -0.52 else 0.4
			span(
				model,
				"LanternBar",
				IRON_LOOK,
				lamp,
				V(x0, -0.65, z0),
				V(x0 + 0.12, 0.65, z0 + 0.12),
				true
			)
		end
	end
	addLight("PointLight", glass, {
		Brightness = 2.2,
		Range = 16,
		Color = Color3.fromRGB(255, 160, 110),
		Shadows = false,
	})
end

-- A lantern hanging from an iron arm off the outer face of the right post at
-- x, out toward the edge of the shot (as on the mockup's right).
local function postLantern(model: Model, origin: Vector3, x: number)
	local face = CFrame.new(origin + V(x + 0.8, 0, BEAM_Z + 0.4)) -- the post's outer face
	span(model, "LanternBracket", IRON_LOOK, face, V(0, 8.1, -0.3), V(0.1, 9.1, 0.3), true)
	span(model, "LanternArm", IRON_LOOK, face, V(0.1, 8.5, -0.1), V(1.3, 8.7, 0.1), true)
	local lamp = face * CFrame.new(1, 6.1, 0) -- the middle of the glass
	-- the chain from the lantern's cap (1.15 above the glass's middle) to the arm
	rod(model, "LanternChain", IRON_LOOK, lamp * CFrame.new(0, 1.775, 0) * AXIS_Y, 1.25, 0.12, true)
	lantern(model, lamp)
end

-- A lantern hanging on a chain `drop` long from the underside of the front
-- beam at x.
local function hangingLantern(model: Model, origin: Vector3, x: number, drop: number)
	local frame = CFrame.new(origin + V(x, BEAM_Y - BEAM_DEPTH / 2, BEAM_Z))
	span(model, "LanternHook", IRON_LOOK, frame, V(-0.2, -0.15, -0.2), V(0.2, 0, 0.2), true)
	local y = -0.15
	for k = 1, math.max(1, math.floor(drop / 0.4)) do
		local size = if k % 2 == 0 then V(0.22, 0.4, 0.08) else V(0.08, 0.4, 0.22)
		piece(model, "LanternChain", IRON_LOOK, size, frame * CFrame.new(0, y - 0.2, 0), true)
		y -= 0.4
	end
	lantern(model, frame * CFrame.new(0, y - 1.15, 0))
end

-- Each bay's own pair of posts carrying the front beam: the left one braced
-- up to it, the right one with a lantern.
local function buildFrame(model: Model, origin: Vector3)
	for _, side in { -1, 1 } do
		local x = if side < 0 then LEFT_POST_X else RIGHT_POST_X
		post(model, origin, x, BEAM_Z, BEAM_Y)
		-- a lantern on the right post only: on the left, the one hanging
		-- from the beam lights the way (the right post's brace is the knee
		-- brace under its tie beam, see streetSides)
		if side > 0 then
			postLantern(model, origin, x)
		else
			brace(model, origin, x, side)
		end
	end
end

---------------------------------------------------------------------------
-- The paving
---------------------------------------------------------------------------
-- Each bay paves its stretch of the street with flagstones, up to the fence
-- (see beyondFence).
local FLAG_TONES: { Look } = {
	look(Enum.Material.Slate, "#4C353D", 0.05),
	look(Enum.Material.Slate, "#453038", 0.06),
	look(Enum.Material.Slate, "#533A41", 0.04),
	look(Enum.Material.Slate, "#402C34", 0.07),
	look(Enum.Material.Slate, "#573E41", 0.05),
}
local FLAG_FRONT, FLAG_BACK = 13, -39 -- the paved stretch's z, front to back
local FLAG_ROW = 2.9 -- depth of each row of flagstones
-- where the last row ends, its rows being whole
local FLAG_BACK_EDGE = FLAG_FRONT - FLAG_ROW * math.ceil((FLAG_FRONT - FLAG_BACK) / FLAG_ROW)
local FLAG_LENGTH = 3.4 -- typical length along a row
local FLAG_JOINT = 0.12
local FLAG_THICKNESS = 0.1 -- they lie on the ground, their tops at y = 0

-- Staggered rows of flagstones across the bay, each a slightly different
-- length and tone.
local function flagstones(model: Model, origin: Vector3, index: number)
	local rng = Random.new(index * 131 + 7)
	local half = Config.STATION_SPACING / 2
	local frame = CFrame.new(origin)
	local row = 0
	local z = FLAG_FRONT
	while z > FLAG_BACK do
		local z1 = z - FLAG_ROW
		local x = -half - (if row % 2 == 0 then 0 else FLAG_LENGTH / 2)
		while x < half do
			local x1 = math.min(x + FLAG_LENGTH * rng:NextNumber(0.75, 1.3), half)
			local x0 = math.max(x, -half)
			if x1 - x0 > 0.5 then
				local j = FLAG_JOINT / 2
				span(
					model,
					"Flagstone",
					FLAG_TONES[rng:NextInteger(1, #FLAG_TONES)],
					frame,
					V(x0 + j, -FLAG_THICKNESS, z1 + j),
					V(x1 - j, 0, z - j),
					true
				)
			end
			x = x1
		end
		z = z1
		row += 1
	end
end

-- Stylized clouds: flat-bottomed heaps of smooth puffs, a little blue
-- underneath, hanging in the sky over the village.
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
-- Workshop furniture
---------------------------------------------------------------------------
-- What the camera sees past the plank, softened by the depth of field:
-- benches with vises and lamps, crates, barrels and sacks, a grindstone, an
-- anvil, a hand cart (see the smithy street below for the buildings).

-- `turn` degrees about the vertical at `at`.
local function placed(at: Vector3, turn: number): CFrame
	return CFrame.new(at) * CFrame.Angles(0, math.rad(turn), 0)
end

-- A crate with dark battens framing its front and one side (`side` = ±1).
local function crate(model: Model, at: Vector3, size: number, turn: number, side: number)
	local frame = placed(at, turn)
	local h = size / 2
	span(model, "Crate", CRATE_WOOD, frame, V(-h, 0, -h), V(h, size, h))
	local x0 = if side < 0 then -h - 0.1 else h
	for _, y in { 0, size - 0.3 } do
		span(model, "CrateBatten", BATTEN_WOOD, frame, V(-h, y, h), V(h, y + 0.3, h + 0.1), true)
		span(model, "CrateBatten", BATTEN_WOOD, frame, V(x0, y, -h), V(x0 + 0.1, y + 0.3, h), true)
	end
	for _, x in { -h, h - 0.3 } do
		span(
			model,
			"CrateBatten",
			BATTEN_WOOD,
			frame,
			V(x, 0.3, h),
			V(x + 0.3, size - 0.3, h + 0.1),
			true
		)
	end
	for _, z in { -h, h - 0.3 } do
		span(
			model,
			"CrateBatten",
			BATTEN_WOOD,
			frame,
			V(x0, 0.3, z),
			V(x0 + 0.1, size - 0.3, z + 0.3),
			true
		)
	end
	-- a diagonal batten across each framed panel, its ends kept inside it
	local panel = size - 0.6
	local t = math.min(0.26, panel * 0.2)
	local length = panel * math.sqrt(2) - t - 0.1
	local tilt = CFrame.Angles(0, 0, math.pi / 4)
	piece(
		model,
		"CrateBatten",
		BATTEN_WOOD,
		V(length, t, 0.1),
		frame * CFrame.new(0, size / 2, h + 0.05) * tilt,
		true
	)
	piece(
		model,
		"CrateBatten",
		BATTEN_WOOD,
		V(0.1, t, length),
		frame * CFrame.new(x0 + 0.05, size / 2, 0) * CFrame.Angles(math.pi / 4, 0, 0),
		true
	)
end

-- A heavy work table: a thick top on four legs, and rails carrying a low
-- shelf if `shelf`. Returns the frame of the top's surface.
local function workTable(
	model: Model,
	at: Vector3,
	width: number,
	depth: number,
	height: number,
	shelf: boolean
): CFrame
	local frame = CFrame.new(at)
	local hw, hd = width / 2, depth / 2
	local under = height - 0.7
	span(model, "TableTop", TABLE_WOOD, frame, V(-hw, under, -hd), V(hw, height, hd))
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			local x, z = sx * (hw - 0.5), sz * (hd - 0.4)
			span(
				model,
				"TableLeg",
				TIMBER_LOOK,
				frame,
				V(x - 0.3, 0, z - 0.3),
				V(x + 0.3, under, z + 0.3)
			)
		end
	end
	if shelf then
		local inner = hw - 0.8
		for _, sz in { -1, 1 } do
			local z = sz * (hd - 0.4)
			span(
				model,
				"TableRail",
				TIMBER_LOOK,
				frame,
				V(-inner, 0.55, z - 0.15),
				V(inner, 0.85, z + 0.15),
				true
			)
		end
		span(
			model,
			"TableShelf",
			SEASONED_WOOD,
			frame,
			V(-inner, 0.85, 0.25 - hd),
			V(inner, 1, hd - 0.25)
		)
	end
	return frame * CFrame.new(0, height, 0)
end

-- A small oil lamp standing on a table.
local function tableLamp(model: Model, at: Vector3)
	local frame = CFrame.new(at)
	drum(model, "LampFoot", IRON_LOOK, frame, 0, 0, 0, 0.15, 0.8, true)
	drum(model, "LampFoot", IRON_LOOK, frame, 0, 0, 0.15, 0.3, 0.3, true)
	local flame = ball(model, "LampGlass", GLOW_LOOK, frame, V(0, 0.65, 0), 0.7)
	flame.Transparency = 0.15
	drum(model, "LampCap", IRON_LOOK, frame, 0, 0, 1, 1.1, 0.3, true)
	addLight("PointLight", flame, {
		Brightness = 1.2,
		Range = 9,
		Color = Color3.fromRGB(255, 150, 70),
		Shadows = false,
	})
end

-- An open carpenter's tool tote with a handle and a few tools inside.
local function toolTote(model: Model, frame: CFrame)
	span(model, "ToolTote", SEASONED_WOOD, frame, V(-1.1, 0, -0.45), V(1.1, 0.1, 0.45), true)
	for _, sz in { -1, 1 } do
		local z0 = if sz < 0 then -0.45 else 0.37
		span(
			model,
			"ToolTote",
			SEASONED_WOOD,
			frame,
			V(-1.02, 0.1, z0),
			V(1.02, 0.55, z0 + 0.08),
			true
		)
	end
	for _, sx in { -1, 1 } do
		local x0 = if sx < 0 then -1.1 else 1.02
		span(
			model,
			"ToolTote",
			SEASONED_WOOD,
			frame,
			V(x0, 0.1, -0.45),
			V(x0 + 0.08, 1, 0.45),
			true
		)
	end
	rod(model, "ToolToteHandle", HANDLE_WOOD, frame * CFrame.new(0, 0.88, 0), 2.04, 0.1, true)
	span(model, "Rasp", STEEL, frame, V(-0.85, 0.1, -0.28), V(0.15, 0.22, -0.12), true)
	span(model, "ChiselRoll", LEATHER, frame, V(-0.6, 0.1, 0.02), V(0.55, 0.32, 0.3), true)
	span(model, "HammerHead", IRON_LOOK, frame, V(0.45, 0.1, -0.32), V(0.65, 0.62, -0.08), true)
end

-- A hand plane lying on a bench.
local function handPlane(model: Model, frame: CFrame)
	span(model, "Plane", IRON_LOOK, frame, V(-0.55, 0, -0.18), V(0.55, 0.3, 0.18), true)
	span(model, "PlaneTote", HANDLE_WOOD, frame, V(0.15, 0.3, -0.06), V(0.45, 0.6, 0.06), true)
	ball(model, "PlaneKnob", HANDLE_WOOD, frame, V(-0.35, 0.4, 0), 0.2)
end

-- A wooden mallet lying on its side.
local function mallet(model: Model, frame: CFrame)
	span(model, "Mallet", SEASONED_WOOD, frame, V(-0.3, 0, -0.2), V(0.3, 0.4, 0.2), true)
	rod(model, "MalletHandle", HANDLE_WOOD, frame * CFrame.new(0.75, 0.07, 0), 0.9, 0.14, true)
end

-- A bench vise clamped at the front edge of a table top; `frame` sits on
-- the top's front edge, +Z out over the edge.
local function vise(model: Model, frame: CFrame)
	span(model, "Vise", IRON_LOOK, frame, V(-0.35, 0, -0.7), V(0.35, 0.15, -0.05), true)
	span(model, "Vise", IRON_LOOK, frame, V(-0.3, 0.15, -0.55), V(0.3, 0.75, -0.15), true)
	span(model, "Vise", STEEL, frame, V(-0.1, 0.15, -0.15), V(0.1, 0.32, 0.25), true)
	span(model, "Vise", IRON_LOOK, frame, V(-0.3, -0.25, 0.25), V(0.3, 0.75, 0.5), true)
	rod(model, "ViseScrew", STEEL, frame * CFrame.new(0, 0.35, 0.75) * AXIS_Z, 0.5, 0.12, true)
	rod(model, "ViseHandle", STEEL, frame * CFrame.new(0, 0.35, 1.035), 0.8, 0.07, true)
end

-- A short stack of boards lying flat.
local function boardStack(model: Model, frame: CFrame, length: number, count: number)
	for k = 1, count do
		local inset = (k - 1) * 0.2
		local lk = if k % 2 == 0 then FRESH_WOOD else SEASONED_WOOD
		span(
			model,
			"Board",
			lk,
			frame,
			V(-length / 2 + inset, (k - 1) * 0.22, -0.45 + inset / 2),
			V(length / 2 - inset / 2, k * 0.22, 0.45 - inset / 2),
			true
		)
	end
end

-- An anvil on a tree stump, a hammer left on its face.
local function anvil(model: Model, frame: CFrame)
	drum(model, "AnvilStump", STUMP_WOOD, frame, 0, 0, 0, 1.5, 1.8)
	span(model, "Anvil", IRON_LOOK, frame, V(-0.7, 1.5, -0.45), V(0.7, 1.85, 0.45))
	span(model, "Anvil", IRON_LOOK, frame, V(-0.4, 1.85, -0.3), V(0.4, 2.35, 0.3))
	span(model, "Anvil", IRON_LOOK, frame, V(-1, 2.35, -0.4), V(1, 2.8, 0.4))
	rod(model, "AnvilHorn", IRON_LOOK, frame * CFrame.new(1.4, 2.59, 0), 0.8, 0.42)
	rod(model, "AnvilHorn", IRON_LOOK, frame * CFrame.new(2, 2.59, 0), 0.4, 0.24, true)
	span(model, "HammerHead", IRON_LOOK, frame, V(-0.62, 2.8, -0.25), V(-0.4, 3.02, 0.25), true)
	rod(model, "HammerHandle", HANDLE_WOOD, frame * CFrame.new(0.05, 2.87, 0), 0.9, 0.14, true)
end

-- A barrel of staves bound by iron hoops, built up in rings.
local function barrel(model: Model, frame: CFrame, height: number, radius: number)
	local rings = {
		{ 0, 0.07, 0.88, false },
		{ 0.07, 0.12, 0.92, true },
		{ 0.12, 0.33, 0.95, false },
		{ 0.33, 0.38, 0.99, true },
		{ 0.38, 0.62, 1, false },
		{ 0.62, 0.67, 0.99, true },
		{ 0.67, 0.88, 0.95, false },
		{ 0.88, 0.93, 0.92, true },
		{ 0.93, 1, 0.88, false },
	}
	for _, ring in rings do
		local hoop = ring[4] :: boolean
		drum(
			model,
			if hoop then "BarrelHoop" else "Barrel",
			if hoop then IRON_LOOK else BATTEN_WOOD,
			frame,
			0,
			0,
			(ring[1] :: number) * height,
			(ring[2] :: number) * height,
			2 * radius * (ring[3] :: number),
			hoop
		)
	end
	drum(model, "BarrelLid", DARK_WOOD, frame, 0, 0, height, height + 0.04, 1.6 * radius, true)
end

-- A tied sack of meal or charcoal.
local function sack(model: Model, frame: CFrame)
	span(model, "Sack", SACKCLOTH, frame, V(-0.75, 0, -0.5), V(0.75, 1.2, 0.5))
	span(model, "Sack", SACKCLOTH, frame, V(-0.55, 1.2, -0.36), V(0.55, 1.45, 0.36), true)
	drum(model, "SackNeck", SACKCLOTH, frame, 0, 0, 1.45, 1.75, 0.36, true)
	span(model, "Sack", SACKCLOTH, frame, V(-0.22, 1.75, -0.16), V(0.22, 1.9, 0.16), true)
end

-- A wooden bucket with an iron band and handle.
local function bucket(model: Model, frame: CFrame)
	drum(model, "Bucket", IRON_LOOK, frame, 0, 0, 0, 0.12, 1, true)
	drum(model, "Bucket", BATTEN_WOOD, frame, 0, 0, 0.12, 0.95, 1.06, true)
	drum(model, "Bucket", IRON_LOOK, frame, 0, 0, 0.95, 1.07, 1.12, true)
	drum(model, "Bucket", BATTEN_WOOD, frame, 0, 0, 1.07, 1.2, 1.1, true)
	for _, sx in { -1, 1 } do
		local x0 = if sx < 0 then -0.61 else 0.55
		span(
			model,
			"BucketLug",
			IRON_LOOK,
			frame,
			V(x0, 1.07, -0.05),
			V(x0 + 0.06, 1.46, 0.05),
			true
		)
	end
	rod(model, "BucketHandle", IRON_LOOK, frame * CFrame.new(0, 1.5, 0), 1.22, 0.08, true)
end

-- A grindstone on a trestle stand over a water trough, with a crank. The
-- wheel turns on the stand's X axis.
local function grindstone(model: Model, frame: CFrame)
	rod(model, "Grindstone", WHETSTONE, frame * CFrame.new(0, 2.1, 0), 0.45, 2.4)
	for _, sx in { -1, 1 } do
		rod(
			model,
			"GrindstoneAxle",
			IRON_LOOK,
			frame * CFrame.new(sx * 0.4875, 2.1, 0),
			0.525,
			0.18,
			true
		)
		local x0 = if sx < 0 then -1 else 0.75
		for _, sz in { -1, 1 } do
			span(
				model,
				"GrindstoneLeg",
				TIMBER_LOOK,
				frame,
				V(x0, 0, sz * 0.7 - 0.125),
				V(x0 + 0.25, 2, sz * 0.7 + 0.125)
			)
		end
		span(
			model,
			"GrindstoneRail",
			TIMBER_LOOK,
			frame,
			V(x0, 2, -0.825),
			V(x0 + 0.25, 2.3, 0.825)
		)
		local z0 = if sx < 0 then -0.825 else 0.575
		span(
			model,
			"GrindstoneRail",
			TIMBER_LOOK,
			frame,
			V(-0.75, 0.35, z0),
			V(0.75, 0.55, z0 + 0.25),
			true
		)
	end
	span(model, "GrindstoneTrough", DARK_WOOD, frame, V(-0.5, 0, -0.5), V(0.5, 0.7, 0.5), true)
	span(model, "GrindstoneWater", WATER, frame, V(-0.42, 0.7, -0.42), V(0.42, 0.72, 0.42), true)
	span(model, "GrindstoneCrank", IRON_LOOK, frame, V(1, 1.6, -0.08), V(1.12, 2.25, 0.08), true)
	rod(model, "GrindstoneCrank", HANDLE_WOOD, frame * CFrame.new(1.31, 1.68, 0), 0.38, 0.12, true)
end

-- A chain and pulley block hanging from the underside of a beam at `top`.
-- A broom leaning on the front face of the post at x.
local function broom(model: Model, origin: Vector3, x: number)
	local lean, length, radius = math.rad(9), 5.4, 0.08
	local face = BEAM_Z + 0.8 -- the post's front face
	-- the handle's top rim just touches the post; its foot rests on the head
	local footZ = face + radius * math.cos(lean) + length * math.sin(lean)
	local head = CFrame.new(origin + V(x, 0, footZ))
	span(
		model,
		"BroomHead",
		look(Enum.Material.Fabric, "#9C8456"),
		head,
		V(-0.5, 0, -0.175),
		V(0.5, 0.5, 0.175),
		true
	)
	span(model, "BroomHead", HANDLE_WOOD, head, V(-0.5, 0.5, -0.15), V(0.5, 0.65, 0.15), true)
	local axis = V(0, math.cos(lean), -math.sin(lean))
	local foot = origin + V(x, 0.65 + radius * math.sin(lean), footZ)
	rod(
		model,
		"BroomHandle",
		HANDLE_WOOD,
		CFrame.fromMatrix(foot + axis * (length / 2), axis, V(1, 0, 0):Cross(axis), V(1, 0, 0)),
		length,
		2 * radius,
		true
	)
end

-- A pair of sawhorses with a board across them.
local function sawhorses(model: Model, frame: CFrame)
	local splay = math.rad(12)
	local legLength = (2.05 - 0.25 * math.sin(splay)) / math.cos(splay)
	for _, x in { -2, 2 } do
		span(
			model,
			"Sawhorse",
			SEASONED_WOOD,
			frame,
			V(x - 0.3, 2.05, -1.1),
			V(x + 0.3, 2.4, 1.1),
			true
		)
		for _, sx in { -1, 1 } do
			for _, sz in { -1, 1 } do
				-- splayed outward along x, the top just clear of the leg opposite
				local cx = x
					+ sx * (0.01 + 0.125 * math.cos(splay) + legLength * math.sin(splay) / 2)
				piece(
					model,
					"SawhorseLeg",
					SEASONED_WOOD,
					V(0.25, legLength, 0.25),
					frame * CFrame.new(cx, 1.025, sz * 0.8) * CFrame.Angles(0, 0, sx * splay),
					true
				)
			end
		end
	end
	span(model, "Board", FRESH_WOOD, frame, V(-3.4, 2.4, -0.5), V(3.4, 2.65, 0.4))
	span(model, "Saw", STEEL, frame, V(-1.2, 2.65, 0.05), V(0.6, 2.68, 0.38), true)
	span(model, "SawHandle", HANDLE_WOOD, frame, V(0.6, 2.65, 0.02), V(1.1, 2.77, 0.38), true)
end

-- A tool chest with a row of drawers.
local function toolChest(model: Model, frame: CFrame)
	span(
		model,
		"ToolChest",
		look(Enum.Material.Wood, "#6E3A2A"),
		frame,
		V(-1.3, 0, -0.8),
		V(1.3, 1.6, 0.8)
	)
	for k, y in { 0.15, 0.6, 1.05 } do
		span(
			model,
			"ToolChestDrawer",
			look(Enum.Material.Wood, "#80462F"),
			frame,
			V(-1.15, y, 0.8),
			V(1.15, y + 0.4, 0.85),
			true
		)
		ball(
			model,
			"ToolChestKnob",
			if k == 2 then STEEL else IRON_LOOK,
			frame,
			V(0, y + 0.2, 0.91),
			0.12
		)
	end
end

-- Curls of shaving on a bench top.
local function shavingsOn(model: Model, frame: CFrame, curls: { { number } })
	for _, curl in curls do
		rod(
			model,
			"Shaving",
			SHAVINGS,
			frame * CFrame.new(curl[1], 0.11, curl[2]) * CFrame.Angles(0, math.rad(curl[3]), 0),
			0.34,
			0.22,
			true
		)
	end
end

---------------------------------------------------------------------------
-- The smithy street (the reference sheet's kit)
---------------------------------------------------------------------------
-- Each bay is a stretch of a smithy street seen past the plank: an
-- open-fronted timber smithy with a forge on the left, an open pavilion over
-- a workbench on the right, and beyond a rail fence another pavilion, a
-- stone furnace tower, pines and clouds. Warm orange-brown timber stands on
-- grey-mauve stone footings under red clay and blue-grey slate roofs, in the
-- sheet's palette. A bay keeps within 17 studs of its middle, so the
-- buildings of neighbouring bays never meet.
local KIT_TIMBER = look(Enum.Material.Wood, "#8C5A38")
local KIT_BEAM = look(Enum.Material.Wood, "#7A4B2F")
local KIT_BOARDS = look(Enum.Material.WoodPlanks, "#7E5242")
local KIT_RIDGE = look(Enum.Material.Wood, "#9C6439")
local STONE_TONES: { Look } = {
	look(Enum.Material.Slate, "#968C9A"),
	look(Enum.Material.Slate, "#8A8090"),
	look(Enum.Material.Slate, "#A0979F"),
	look(Enum.Material.Slate, "#8F8592"),
}
local MORTAR = look(Enum.Material.Slate, "#625A68")
local CLAY_ROOF: { Look } = {
	look(materialEnum("RoofShingles"), "#A9553A"),
	look(materialEnum("RoofShingles"), "#9C4C35"),
}
local SLATE_ROOF: { Look } = {
	look(materialEnum("RoofShingles"), "#6E6A86"),
	look(materialEnum("RoofShingles"), "#65617C"),
}
local BANNER_CLOTH = look(Enum.Material.Fabric, "#A63A3C")
local BANNER_MARK = look(Enum.Material.SmoothPlastic, "#F2E4D4")
local HEARTH = look(Enum.Material.SmoothPlastic, "#3A2420")
local EMBERS = look(Enum.Material.Neon, "#E8602A")
local FLAME = look(Enum.Material.Neon, "#FFB040")
local SKY_PANE = look(Enum.Material.SmoothPlastic, "#8DC3EC")
local GRASS = look(Enum.Material.Grass, "#5F8C3C")
local PINE_TONES: { Look } = {
	look(Enum.Material.SmoothPlastic, "#3E6A3E"),
	look(Enum.Material.SmoothPlastic, "#4C7C42"),
	look(Enum.Material.SmoothPlastic, "#5E8E46"),
}
local PINE_TRUNK = look(Enum.Material.Wood, "#6F4535")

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

-- A post's footing: two stacked stone blocks, the lower one wider by
-- `flare` (0.12 if not given), with their top at `top`, under the post
-- standing at (x, z) of `frame`.
local function footing(
	model: Instance,
	frame: CFrame,
	x: number,
	z: number,
	half: number,
	top: number,
	flare: number?
)
	local base = half + (flare or 0.12)
	span(
		model,
		"Footing",
		STONE_TONES[1],
		frame,
		V(x - base, 0, z - base),
		V(x + base, top * 0.55, z + base)
	)
	span(
		model,
		"Footing",
		STONE_TONES[3],
		frame,
		V(x - half, top * 0.55, z - half),
		V(x + half, top, z + half)
	)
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

-- A gabled roof whose ridge runs along Z, over side plates whose outer top
-- edges are at x = ±hw, height `eave`; the ridge beam's top is at `ridge`.
-- The roof runs from z = `back` to `front` and on past them and the eaves
-- by `overhang`: boards underneath (what the camera sees from inside), tile
-- rows of alternating tone on top, barge boards along the front gable.
local function gableRoof(
	model: Instance,
	frame: CFrame,
	hw: number,
	eave: number,
	ridge: number,
	front: number,
	back: number,
	overhang: number,
	tiles: { Look }
)
	local board, tile = 0.22, 0.24
	local slope = math.atan2(ridge - 0.25 - eave, hw)
	local c, s = math.cos(slope), math.sin(slope)
	local z0, z1 = back - overhang, front + overhang
	span(model, "RidgeBeam", KIT_RIDGE, frame, V(-0.35, ridge - 0.8, z0), V(0.35, ridge, z1))
	for _, side in { -1, 1 } do
		-- `u` runs up the slope from the eave, `n` out of the roof
		local u = V(-side * c, s, 0)
		local n = V(side * s, c, 0)
		local eaveAt = V(side * hw, eave, 0)
		local s0 = -overhang / c
		local s1 = (hw - 0.37) / c
		local function slab(
			name: string,
			lk: Look,
			a: number,
			b: number,
			d0: number,
			d1: number,
			zf: number
		)
			local centre = eaveAt + u * ((a + b) / 2) + n * ((d0 + d1) / 2)
			local cf = CFrame.fromMatrix(V(centre.X, centre.Y, (z0 + zf) / 2), u, n)
			piece(model, name, lk, V(b - a, d1 - d0, zf - z0), frame * cf)
		end
		slab("RoofBoards", KIT_BOARDS, s0, s1, 0, board, z1)
		-- four rows of tiles from the eave up
		local rows = 4
		for k = 1, rows do
			-- (a little apart, and in from the boards' ends)
			local a = s0 + (s1 - s0) * (k - 1) / rows + 0.03
			local b = s0 + (s1 - s0) * k / rows - 0.03
			slab("RoofTiles", tiles[(k % #tiles) + 1], a, b, board, board + tile, z1)
		end
		-- the barge board under the front edge
		local function barge()
			local top = s1 - 0.6 -- clear of the ridge beam
			local centre = eaveAt + u * ((s0 + top) / 2) - n * 0.25
			local cf = CFrame.fromMatrix(V(centre.X, centre.Y, z1 - 0.25), u, n)
			piece(model, "BargeBoard", KIT_RIDGE, V(top - s0, 0.5, 0.5), frame * cf)
		end
		barge()
	end
end

-- A red banner with a white anvil and hammer, hanging on a rod in front of
-- a beam: `frame` is the middle of the rod, the cloth hanging down from it,
-- facing +Z.
local function banner(model: Instance, frame: CFrame, width: number, height: number)
	local hw = width / 2
	rod(model, "BannerRod", IRON_LOOK, frame * CFrame.new(0, 0, 0.06), width + 0.5, 0.12, true)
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

-- A tool rack on a wall: two uprights and a rail, with hammers and tongs
-- hanging from it. `frame` is the middle of its foot against the wall, +Z
-- out of the wall.
local function toolRack(model: Instance, frame: CFrame, width: number, height: number)
	local hw = width / 2
	for _, sx in { -1, 1 } do
		span(
			model,
			"RackUpright",
			KIT_TIMBER,
			frame,
			V(sx * hw - 0.15, 0, 0),
			V(sx * hw + 0.15, height, 0.3),
			true
		)
	end
	local railY = height - 0.5
	span(
		model,
		"RackRail",
		KIT_BEAM,
		frame,
		V(-hw + 0.15, railY - 0.25, 0.05),
		V(hw - 0.15, railY, 0.3),
		true
	)
	span(
		model,
		"RackRail",
		KIT_BEAM,
		frame,
		V(-hw + 0.15, 0.6, 0.05),
		V(hw - 0.15, 0.85, 0.3),
		true
	)
	local n = math.max(2, math.floor(width / 0.55))
	for i = 1, n do
		local x = -hw + 0.15 + (width - 0.3) * (i - 0.5) / n
		local hang = railY - 0.25
		if i % 3 == 0 then
			-- tongs: two thin iron legs
			span(
				model,
				"Tongs",
				IRON_LOOK,
				frame,
				V(x - 0.1, hang - 1.6, 0.36),
				V(x - 0.04, hang, 0.42),
				true
			)
			span(
				model,
				"Tongs",
				IRON_LOOK,
				frame,
				V(x + 0.04, hang - 1.6, 0.36),
				V(x + 0.1, hang, 0.42),
				true
			)
		else
			-- a hammer hanging head down
			local length = if i % 2 == 0 then 1.5 else 1.2
			span(
				model,
				"RackHandle",
				HANDLE_WOOD,
				frame,
				V(x - 0.06, hang - length, 0.36),
				V(x + 0.06, hang, 0.48),
				true
			)
			span(
				model,
				"RackHammer",
				IRON_LOOK,
				frame,
				V(x - 0.22, hang - length - 0.26, 0.31),
				V(x + 0.22, hang - length, 0.53),
				true
			)
		end
	end
end

-- Shelves on a wall: boards on brackets with jars, tins and a small crate.
-- `frame` is the middle of the lowest shelf's back edge against the wall.
local function wallShelves(
	model: Instance,
	frame: CFrame,
	width: number,
	levels: number,
	seed: number
)
	local rng = Random.new(seed)
	local hw = width / 2
	for level = 0, levels - 1 do
		local y = level * 1.7
		span(model, "Shelf", SEASONED_WOOD, frame, V(-hw, y - 0.15, 0), V(hw, y, 0.9), true)
		for _, sx in { -0.8, 0.8 } do
			span(
				model,
				"ShelfBracket",
				KIT_BEAM,
				frame,
				V(sx * hw - 0.08, y - 0.55, 0),
				V(sx * hw + 0.08, y - 0.15, 0.5),
				true
			)
		end
		local x = -hw + 0.35
		while x < hw - 0.5 do
			local d = rng:NextNumber(0.35, 0.5)
			local hgt = rng:NextNumber(0.45, 0.75)
			drum(
				model,
				"Jar",
				POTS[rng:NextInteger(1, #POTS)],
				frame,
				x + d / 2,
				0.45,
				y,
				y + hgt,
				d,
				true
			)
			x += d + rng:NextNumber(0.12, 0.4)
		end
	end
end

-- A hand cart on two wheels, its handles to -X and a leg propping it level.
local function handCart(model: Instance, frame: CFrame)
	span(model, "CartBed", KIT_BOARDS, frame, V(-1.3, 1.0, -0.8), V(1.3, 1.25, 0.8))
	for _, sz in { -1, 1 } do
		local z0 = if sz < 0 then -0.8 else 0.68
		span(model, "CartSide", KIT_TIMBER, frame, V(-1.3, 1.25, z0), V(1.3, 1.75, z0 + 0.12), true)
		rod(model, "CartWheel", KIT_BEAM, frame * CFrame.new(0.3, 0.8, sz * 1.0) * AXIS_Z, 0.2, 1.6)
		rod(
			model,
			"CartHub",
			IRON_LOOK,
			frame * CFrame.new(0.3, 0.8, sz * 1.14) * AXIS_Z,
			0.08,
			0.36,
			true
		)
		rod(
			model,
			"CartHandle",
			KIT_TIMBER,
			frame * CFrame.new(-1.95, 1.12, sz * 0.6),
			1.3,
			0.14,
			true
		)
	end
	span(model, "CartSide", KIT_TIMBER, frame, V(1.18, 1.25, -0.68), V(1.3, 1.75, 0.68), true)
	rod(model, "CartAxle", IRON_LOOK, frame * CFrame.new(0.3, 0.8, 0) * AXIS_Z, 1.8, 0.16, true)
	span(model, "CartLeg", KIT_TIMBER, frame, V(-1.15, 0, -0.1), V(-0.95, 1.0, 0.1), true)
end

-- A lantern post: an upright on a stone footing with an arm (toward +X)
-- and a lantern hanging from it.
local function lanternPost(model: Instance, frame: CFrame)
	footing(model, frame, 0, 0, 0.35, 0.5)
	span(model, "LanternPost", KIT_TIMBER, frame, V(-0.22, 0.5, -0.22), V(0.22, 6.4, 0.22))
	span(model, "LanternArm", KIT_TIMBER, frame, V(0.22, 5.9, -0.15), V(1.6, 6.2, 0.15))
	local lamp = frame * CFrame.new(1.2, 4.1, 0)
	rod(model, "LanternChain", IRON_LOOK, lamp * CFrame.new(0, 1.475, 0) * AXIS_Y, 0.65, 0.1, true)
	lantern(model, lamp)
end

-- A rail fence along +X from x = 0 to `length` of `frame`: posts every few
-- studs and two rails on their fronts.
local function fence(model: Instance, frame: CFrame, length: number)
	local n = math.max(1, math.round(length / 3.2))
	for i = 0, n do
		local x = math.clamp(length * i / n, 0.25, length - 0.25)
		span(model, "FencePost", KIT_TIMBER, frame, V(x - 0.25, 0, -0.25), V(x + 0.25, 2.3, 0.25))
	end
	for _, y in { 0.8, 1.6 } do
		span(model, "FenceRail", KIT_BEAM, frame, V(0, y, 0.25), V(length, y + 0.32, 0.45))
	end
end

-- A pine: tiers of needles round a trunk, each tier a ring of six fins
-- that meet at the trunk (so they cross there) and fan out to a point.
local function pine(model: Instance, at: Vector3, height: number, spread: number, seed: number)
	local rng = Random.new(seed)
	local base = height * 0.16
	drum(model, "PineTrunk", PINE_TRUNK, CFrame.new(at), 0, 0, 0, base, spread * 0.22)
	local tiers = 3
	for t = 1, tiers do
		local y0 = base + height * 0.24 * (t - 1)
		local y1 = y0 + height * (0.44 - 0.04 * t)
		local r = spread * (1 - 0.24 * (t - 1))
		local lk = PINE_TONES[math.min(t, #PINE_TONES)]
		local turn = rng:NextNumber(0, math.pi / 4)
		local thickness = 2 * r * math.tan(math.pi / 6)
		local a = at + V(0, y0, 0)
		local c = at + V(0, y1, 0)
		for k = 0, 5 do
			local angle = turn + k * math.pi / 3
			wedge(
				model,
				"Pine",
				lk,
				a,
				a + V(math.cos(angle), 0, math.sin(angle)) * r,
				c,
				thickness
			)
		end
	end
end

-- Boards filling a gable end above its tie beam, from z0 to z1 of `frame`,
-- up under the roof (see gableRoof) to the ridge beam.
local function gableInfill(
	model: Instance,
	frame: CFrame,
	hw: number,
	eave: number,
	ridge: number,
	z0: number,
	z1: number
)
	local z = (z0 + z1) / 2
	local a = frame:PointToWorldSpace(V(0, eave, z))
	local c = frame:PointToWorldSpace(V(0, ridge - 0.8, z))
	for _, sx in { -1, 1 } do
		wedge(
			model,
			"GableBoards",
			KIT_BOARDS,
			a,
			frame:PointToWorldSpace(V(sx * hw, eave, z)),
			c,
			z1 - z0
		)
	end
end

-- The smithy: timber on stone footings, gable to the street, a banner on
-- its front tie beam. Inside, a stone forge with a fire against the back
-- wall, a tool rack and shelves, a bench with a vise along the left wall,
-- and an anvil on its stump. The left wall is boarded over a stone base;
-- the right side is open. `frame` is the middle of the front post line's
-- front face at ground level, facing +Z.
local SMITHY_HW, SMITHY_DEPTH = 4.9, 10.6
local SMITHY_EAVE, SMITHY_RIDGE = 9.6, 14.6
local function smithy(model: Instance, frame: CFrame, index: number)
	local hw, d = SMITHY_HW, SMITHY_DEPTH
	local plate = SMITHY_EAVE - 0.8
	local xs = { -hw + 0.4, hw - 0.4 } -- the posts' middles
	for _, x in xs do
		for _, z in { -0.4, -d / 2, -d + 0.4 } do
			-- posts against a wall stand on footings no wider than they are
			local walled = x < 0 or z < -d / 2 - 1
			footing(
				model,
				frame,
				x,
				z,
				if walled then 0.4 else 0.52,
				0.8,
				if walled then 0 else nil
			)
			span(
				model,
				"Post",
				KIT_TIMBER,
				frame,
				V(x - 0.4, 0.8, z - 0.4),
				V(x + 0.4, plate, z + 0.4)
			)
		end
	end
	-- the tie beams front and back over the posts, the side plates between
	span(model, "TieBeam", KIT_BEAM, frame, V(-hw, plate, -0.8), V(hw, SMITHY_EAVE, 0))
	span(model, "TieBeam", KIT_BEAM, frame, V(-hw, plate, -d), V(hw, SMITHY_EAVE, -d + 0.8))
	for _, x in xs do
		span(
			model,
			"Plate",
			KIT_BEAM,
			frame,
			V(x - 0.4, plate, -d + 0.8),
			V(x + 0.4, SMITHY_EAVE, -0.8)
		)
	end
	-- the front truss: a king post up to the ridge, knee braces at the posts
	span(
		model,
		"KingPost",
		KIT_BEAM,
		frame,
		V(-0.3, SMITHY_EAVE, -0.6),
		V(0.3, SMITHY_RIDGE - 0.8, 0)
	)
	for i, x in xs do
		local inward = if i == 1 then V(1, 0, 0) else V(-1, 0, 0)
		local corner = frame:PointToWorldSpace(V(x + inward.X * 0.4, plate, -0.4))
		knee(model, KIT_TIMBER, corner, frame:VectorToWorldSpace(inward), 1.6, 0.5)
	end
	gableRoof(model, frame, hw, SMITHY_EAVE, SMITHY_RIDGE, 0, -d, 0.7, CLAY_ROOF)
	banner(model, frame * CFrame.new(0, plate + 0.4, 0.1), 2.3, 3.4)

	-- the back wall: stone to shoulder height, boards above with a window
	local back = frame * CFrame.new(0, 0, -d + 0.2)
	masonry(model, back, V(-hw + 0.8, 0, 0), V(hw - 0.8, 3, 0.4), 0.75, {}, index * 7 + 1)
	local w0, w1 = -3.6, -1.2 -- the window, left of the forge's flue
	span(model, "WallBoards", KIT_BOARDS, back, V(-hw + 0.8, 3, 0.04), V(w0, plate, 0.36))
	span(model, "WallBoards", KIT_BOARDS, back, V(w1, 3, 0.04), V(hw - 0.8, plate, 0.36))
	span(model, "WallBoards", KIT_BOARDS, back, V(w0, 3, 0.04), V(w1, 4.4, 0.36))
	span(model, "WallBoards", KIT_BOARDS, back, V(w0, 7.4, 0.04), V(w1, plate, 0.36))
	span(model, "Window", SKY_PANE, back, V(w0, 4.4, 0.12), V(w1, 7.4, 0.2))
	span(
		model,
		"WindowBar",
		KIT_BEAM,
		back,
		V((w0 + w1) / 2 - 0.08, 4.4, 0.2),
		V((w0 + w1) / 2 + 0.08, 7.4, 0.32),
		true
	)
	span(
		model,
		"WindowBar",
		KIT_BEAM,
		back,
		V(w0, 5.82, 0.2),
		V((w0 + w1) / 2 - 0.08, 5.98, 0.32),
		true
	)
	span(
		model,
		"WindowBar",
		KIT_BEAM,
		back,
		V((w0 + w1) / 2 + 0.08, 5.82, 0.2),
		V(w1, 5.98, 0.32),
		true
	)
	gableInfill(model, frame, hw, SMITHY_EAVE, SMITHY_RIDGE, -d, -d + 0.4)

	-- the left wall, the same, between the posts
	local left = frame * CFrame.new(-hw + 0.2, 0, 0) * CFrame.Angles(0, math.pi / 2, 0)
	for _, seg in { { 0.8, d / 2 - 0.4 }, { d / 2 + 0.4, d - 0.8 } } do
		masonry(
			model,
			left,
			V(seg[1], 0, -0.2),
			V(seg[2], 2.6, 0.2),
			0.65,
			{},
			index * 7 + math.floor(seg[1] * 10)
		)
		span(model, "WallBoards", KIT_BOARDS, left, V(seg[1], 2.6, -0.16), V(seg[2], plate, 0.16))
	end

	-- the forge against the back wall: a stone oven with its fire at waist
	-- height over a hearth ledge, then its hood and flue
	local forge = frame * CFrame.new(1.4, 0, -d + 0.6)
	masonry(model, forge, V(-1.9, 0, 0), V(1.9, 4.4, 2.4), 0.73, { -1, 1 }, index * 7 + 3)
	masonry(model, forge, V(-1.5, 4.4, 0), V(1.5, 5.6, 1.9), 0.6, { -1, 1 }, index * 7 + 4)
	masonry(model, forge, V(-0.9, 5.6, 0), V(0.9, plate - 0.8, 1.3), 0.8, { -1, 1 }, index * 7 + 5)
	fireMouth(model, forge * CFrame.new(0, 1.5, 2.4), 1.8, 2.1)
	span(model, "ForgeLedge", STONE_TONES[2], forge, V(-1.9, 0, 2.4), V(1.9, 1.5, 2.9))

	-- shelves over the bench on the left wall, a tool rack further back
	local wall = CFrame.Angles(0, math.pi / 2, 0)
	wallShelves(model, frame * CFrame.new(-hw + 0.4, 5, -2.9) * wall, 3.2, 2, index * 5)
	toolRack(model, frame * CFrame.new(-hw + 0.4, 3.2, -7.75) * wall, 2.6, 3)

	-- along the left wall, a bench with a vise and tools; an anvil by the
	-- forge; a barrel of quench water and crates by the door
	local bench =
		workTable(model, frame:PointToWorldSpace(V(-hw + 2.2, 0, -3.9)), 2.6, 4.6, 3.2, true)
	vise(model, bench * CFrame.new(1.3, 0, 1.3) * CFrame.Angles(0, math.pi / 2, 0))
	mallet(model, bench * CFrame.new(-0.2, 0, -0.9) * CFrame.Angles(0, math.rad(70), 0))
	handPlane(model, bench * CFrame.new(0.1, 0, 0.8) * CFrame.Angles(0, math.rad(100), 0))
	shavingsOn(model, bench, { { -0.9, 1.9, 20 }, { -0.3, 2.1, -40 }, { -0.8, -1.8, 75 } })
	toolTote(model, bench * CFrame.new(0, -2.2, -0.6) * CFrame.Angles(0, math.pi / 2, 0))
	anvil(model, frame * CFrame.new(-0.3, 0, -4.6) * CFrame.Angles(0, math.rad(70), 0))
	barrel(model, frame * CFrame.new(3.4, 0, -3), 2.2, 0.75)
	crate(model, frame:PointToWorldSpace(V(-2.6, 0, -8.7)), 1.6, 8, 1)
end

-- An open pavilion: four posts on stone footings under a gabled slate roof,
-- tie beams front and back, knee braces at the front. `frame` is the middle
-- of the front post line's front face at ground level, facing +Z.
local function pavilion(
	model: Instance,
	frame: CFrame,
	hw: number,
	d: number,
	eave: number,
	ridge: number
)
	local plate = eave - 0.7
	local xs = { -hw + 0.35, hw - 0.35 }
	for _, x in xs do
		for _, z in { -0.35, -d + 0.35 } do
			footing(model, frame, x, z, 0.5, 0.9)
			span(
				model,
				"Post",
				KIT_TIMBER,
				frame,
				V(x - 0.35, 0.9, z - 0.35),
				V(x + 0.35, plate, z + 0.35)
			)
		end
		span(model, "Plate", KIT_BEAM, frame, V(x - 0.35, plate, -d + 0.7), V(x + 0.35, eave, -0.7))
	end
	span(model, "TieBeam", KIT_BEAM, frame, V(-hw, plate, -0.7), V(hw, eave, 0))
	span(model, "TieBeam", KIT_BEAM, frame, V(-hw, plate, -d), V(hw, eave, -d + 0.7))
	span(model, "KingPost", KIT_BEAM, frame, V(-0.26, eave, -0.55), V(0.26, ridge - 0.8, 0))
	for i, x in xs do
		local inward = if i == 1 then V(1, 0, 0) else V(-1, 0, 0)
		local corner = frame:PointToWorldSpace(V(x + inward.X * 0.35, plate, -0.35))
		knee(model, KIT_TIMBER, corner, frame:VectorToWorldSpace(inward), 1.3, 0.42)
	end
	gableRoof(model, frame, hw, eave, ridge, 0, -d, 0.6, SLATE_ROOF)
end

-- The stone furnace tower: a broad base with a fire in its arched mouth,
-- stepping in to a chimney with vents and a cap. `frame` is the middle of
-- its foot, its front to +Z; the camera sees the front and the left side.
local function furnaceTower(model: Instance, frame: CFrame, seed: number)
	local steps = { { 2.4, 0, 5.2 }, { 1.95, 5.2, 9.6 }, { 1.5, 9.6, 13.4 }, { 1.05, 13.4, 17.2 } }
	for k, step in steps do
		local h = step[1]
		masonry(model, frame, V(-h, step[2], -h), V(h, step[3], h), 0.85, { -1 }, seed * 11 + k)
	end
	fireMouth(model, frame * CFrame.new(0, 0, 2.4), 1.9, 2.6)
	for _, x in { -0.45, 0.45 } do
		span(model, "Vent", HEARTH, frame, V(x - 0.18, 15.2, 1.05), V(x + 0.18, 16.5, 1.09), true)
	end
	span(model, "ChimneyCap", STONE_TONES[3], frame, V(-1.3, 17.2, -1.3), V(1.3, 17.6, 1.3))
end

-- The bay's left and right sides near the camera: the smithy on the left
-- (its front just behind the front beam's left post), the pavilion over the
-- workbench on the right, and the right post's tie beam reaching in on its
-- knee brace.
local TIE_Y = 10.9 -- the right tie beam's top
local SMITHY_AT = V(-11.3, 0, -14.6)
local PAVILION_AT = V(12.1, 0, -15.4)
local function streetSides(model: Model, origin: Vector3, index: number)
	smithy(model, CFrame.new(origin + SMITHY_AT), index)
	pavilion(model, CFrame.new(origin + PAVILION_AT), 4.3, 9.4, 7.6, 11.6)
	local base = CFrame.new(origin)
	span(
		model,
		"TieBeam",
		TIMBER_LOOK,
		base,
		V(6, TIE_Y - 0.9, BEAM_Z - 0.5),
		V(RIGHT_POST_X - 0.8, TIE_Y, BEAM_Z + 0.5)
	)
	knee(
		model,
		TIMBER_LOOK,
		origin + V(RIGHT_POST_X - 0.8, TIE_Y - 0.9, BEAM_Z),
		V(-1, 0, 0),
		2.6,
		0.6
	)
end

-- Past the fence: a pavilion with a workbench on the left, the furnace
-- tower in the gap over the nail, pines behind, grass underfoot.
local GROUND_BACK = -110
local function beyondFence(model: Model, origin: Vector3, index: number)
	local base = CFrame.new(origin)
	local half = Config.STATION_SPACING / 2
	span(
		model,
		"Grass",
		GRASS,
		base,
		V(-half, -FLAG_THICKNESS, GROUND_BACK),
		V(half, 0, FLAG_BACK_EDGE)
	)
	-- the fence, with stone gate pillars and a lantern post either side of
	-- the gap in the middle
	local fenceZ = FLAG_BACK_EDGE - 0.8
	fence(model, CFrame.new(origin + V(-half, 0, fenceZ)), half - 3.2)
	fence(model, CFrame.new(origin + V(3.2, 0, fenceZ)), half - 3.2)
	for _, sx in { -1, 1 } do
		local pillar = CFrame.new(origin + V(sx * 2.6, 0, fenceZ))
		masonry(model, pillar, V(-0.6, 0, -0.6), V(0.6, 2.8, 0.6), 0.7, { -sx }, index * 3 + sx)
		span(model, "PillarCap", STONE_TONES[3], pillar, V(-0.75, 2.8, -0.75), V(0.75, 3.15, 0.75))
		local stand = CFrame.new(origin + V(sx * 4.6, 0, fenceZ + 1.6))
		lanternPost(model, if sx < 0 then stand else stand * CFrame.Angles(0, math.pi, 0))
	end

	-- the far pavilion, with a bench and barrels under it
	local far = CFrame.new(origin + V(-7.4, 0, -47.5))
	pavilion(model, far, 3.6, 6.2, 6.2, 9.4)
	local bench = workTable(model, (far * CFrame.new(0, 0, -3.6)).Position, 4.6, 2.2, 3.2, false)
	boardStack(model, bench * CFrame.new(-0.6, 0, 0), 2.6, 2)
	drum(model, "RopeCoil", ROPE, bench, 1.5, 0, 0, 0.3, 1, true)
	barrel(model, far * CFrame.new(2.4, 0, -1.6), 2.4, 0.7)
	crate(model, (far * CFrame.new(-1.8, 0, -1.6)).Position, 1.5, 10, 1)

	furnaceTower(model, CFrame.new(origin + V(4.4, 0, -58)), index)

	-- pines, the near ones at the sides, taller ones far behind
	local rng = Random.new(index * 53 + 11)
	for k, p in
		{
			{ -14.2, -60, 15 },
			{ 12.6, -50, 13 },
			{ -2.6, -78, 19 },
			{ 11.4, -74, 21 },
			{ -10, -94, 23 },
		}
	do
		pine(
			model,
			origin + V(p[1] + rng:NextNumber(-0.8, 0.8), 0, p[2] + rng:NextNumber(-1.5, 1.5)),
			p[3] * rng:NextNumber(0.92, 1.08),
			p[3] * 0.26,
			index * 17 + k
		)
	end
end

local function buildBackdrop(model: Model, origin: Vector3, index: number)
	flagstones(model, origin, index)
	beyondFence(model, origin, index)
	-- white clouds in the gap of sky over the nail
	cloud(model, origin + V(1, 25, -80), 15)
	if index % 2 == 0 then
		cloud(model, origin + V(-11, 29, -104), 11)
	end
end

local function buildCozy(model: Model, origin: Vector3, index: number)
	local variant = index % 3
	buildFrame(model, origin)
	streetSides(model, origin, index)
	broom(model, origin, LEFT_POST_X + 0.6)
	hangingLantern(model, origin, -3.5, 4.2)

	-- The workbench under the pavilion on the right: a lamp, a vise and
	-- boards on top, a tool chest and a bucket on its shelf; a grindstone
	-- in front of it
	local right = workTable(model, origin + V(12.1, 0, -22.3), 6, 3, 3.4, true)
	tableLamp(model, origin + V(9.8, 3.4, -22.7))
	vise(model, right * CFrame.new(-1.2, 0, 1.5))
	boardStack(model, right * CFrame.new(1.2, 0, -0.8), 2.6, 2)
	drum(model, "Tin", POTS[4], right, 2.4, 0.6, 0, 0.6, 0.5, true)
	drum(model, "Jar", POTS[1], right, 1.6, 0.7, 0, 0.7, 0.45, true)
	toolChest(model, right * CFrame.new(-0.8, -2.4, -0.4))
	bucket(model, right * CFrame.new(1.6, -2.4, 0))
	grindstone(model, placed(origin + V(10.2, 0, -18.6), 90))

	-- Crates, a barrel and a sack about the street either side of the bench
	crate(model, origin + V(7.2, 0, -10.5), 2.4, -8, -1)
	crate(model, origin + V(7.0, 2.4, -10.7), 1.7, 10 - variant * 5, -1)
	crate(model, origin + V(14.6, 0, -18.8), 2.2, 14, -1)
	crate(model, origin + V(14.4, 0, -8.6), 2.2, -18, -1)
	barrel(model, CFrame.new(origin + V(4.4, 0, -15.4)), 2.6, 0.95)
	sack(model, placed(origin + V(9.6, 0, -7.4), 20))
	crate(model, origin + V(-6.4, 0, -9.4), 2.4, 12, 1)
	crate(model, origin + V(-9.2, 0, -6.7), 2, -6, 1)
	if variant ~= 2 then
		sack(model, placed(origin + V(-4.4, 0, -11.6), -15))
	end

	-- Further back: an anvil and a quench tub, a hand cart, sawhorses
	anvil(model, placed(origin + V(-4.6, 0, -31), -8))
	barrel(model, CFrame.new(origin + V(-1.4, 0, -33.6)), 1.5, 0.7)
	handCart(model, placed(origin + V(4.6, 0, -31.5), 200 + variant * 15))
	sawhorses(model, placed(origin + V(12.6, 0, -33), 0))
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
	buildBackdrop(model, origin, index)
	buildCozy(model, origin, index)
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
	buildBackdrop(model, origin, index)
	buildCozy(model, origin, index)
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
