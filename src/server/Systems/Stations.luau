--!strict
-- The timber yard and its nailing stations. Every player gets their own bench:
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
local BACK_BEAM_Y = BEAM_Y + 6 -- a higher beam further back
local BACK_BEAM_Z = -27
-- The front beam's posts either side of each bench: the right one closer in,
-- where the mockup has it (a third of the way in from the right edge of the
-- shot's last fifth), the left one at the frame's edge.
local LEFT_POST_X = -14
local RIGHT_POST_X = 11.8
local POST_X = 17 -- the back beam's posts, shared between neighbouring bays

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

local TIMBER = Color3.fromHex("#4A3222")
local LANTERN_GLOW = Color3.fromHex("#F7A85A")

local TIMBER_LOOK = look(Enum.Material.Wood, "#4A3222")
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

-- The benches stand in an open timber yard on a summer afternoon, lit by the
-- low sun and the sky (see Lighting in default.project.json). The ground and
-- the long beams are shared; each bay dresses its own stretch of the yard.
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

	-- Timber beams along the yard: one along the top of the shot and a
	-- higher one further back, each resting on the bays' posts.
	decor({
		Name = "Beam",
		Size = Vector3.new(FLOOR_LENGTH, BEAM_DEPTH, 1.6),
		Position = Vector3.new(midX, BEAM_Y, BEAM_Z),
		Material = Enum.Material.Wood,
		Color = TIMBER,
		Parent = world,
	})
	decor({
		Name = "Beam",
		Size = Vector3.new(FLOOR_LENGTH, BEAM_DEPTH, 1.6),
		Position = Vector3.new(midX, BACK_BEAM_Y, BACK_BEAM_Z),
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
-- The yard's timber frame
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

-- Each bay's own pair of posts carrying the front beam, braced up to it and
-- each with a lantern; and the back beam's posts at its left edge (a bay's
-- right-hand back post is its neighbour's left one).
local function buildFrame(model: Model, origin: Vector3, rightEnd: boolean)
	for _, side in { -1, 1 } do
		local x = if side < 0 then LEFT_POST_X else RIGHT_POST_X
		post(model, origin, x, BEAM_Z, BEAM_Y)
		-- a lantern on the right post only: on the left, the one hanging
		-- from the beam lights the stall
		-- (the right post's brace is the knee brace under its tie beam, see
		-- streetSides)
		if side > 0 then
			postLantern(model, origin, x)
		else
			brace(model, origin, x, side)
		end
	end
	for _, side in if rightEnd then { -1, 1 } else { -1 } do
		post(model, origin, side * POST_X, BACK_BEAM_Z, BACK_BEAM_Y)
	end
end

---------------------------------------------------------------------------
-- The yard and the village beyond it
---------------------------------------------------------------------------
-- Each bay paves its stretch of the yard with flagstones. Past the yard, a
-- row of timber-framed houses (a tower now and then) and trees stand far
-- enough back to fade into the lilac haze.
local FLAG_TONES: { Look } = {
	look(Enum.Material.Slate, "#4C353D", 0.05),
	look(Enum.Material.Slate, "#453038", 0.06),
	look(Enum.Material.Slate, "#533A41", 0.04),
	look(Enum.Material.Slate, "#402C34", 0.07),
	look(Enum.Material.Slate, "#573E41", 0.05),
}
local FLAG_FRONT, FLAG_BACK = 13, -47 -- the paved stretch's z, front to back
local FLAG_ROW = 2.9 -- depth of each row of flagstones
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

-- The village down the street: warm, dusky mauve plaster under dark
-- timbers and roofs, as the mockup paints it.
local HOUSE_WALLS = { "#8E6C7C", "#806274", "#977484" }
local HOUSE_ROOFS = { "#4A3448", "#3F2C42", "#56394C" }
local HOUSE_TIMBER = look(Enum.Material.Wood, "#3A2834")
local HOUSE_WINDOW = look(Enum.Material.SmoothPlastic, "#4A3A50")
local HOUSE_LIT = look(Enum.Material.Neon, "#E8A860")

-- A timber-framed house facing the yard (+Z) from `base` (the middle of its
-- footprint, on the ground): plastered walls with dark timbers and windows
-- on the front, and a steep gabled roof with its gable to the yard.
local function house(
	model: Model,
	base: CFrame,
	width: number,
	depth: number,
	wallH: number,
	roofH: number,
	k: number
)
	local walls = look(materialEnum("Plaster"), HOUSE_WALLS[(k % #HOUSE_WALLS) + 1])
	local roof = look(materialEnum("RoofShingles"), HOUSE_ROOFS[(k % #HOUSE_ROOFS) + 1])
	local hw, hd = width / 2, depth / 2
	span(model, "HouseWall", walls, base, V(-hw, 0, -hd), V(hw, wallH, hd))
	-- the gable: the attic under the roof, in two halves back to back
	for _, sx in { -1, 1 } do
		wedge(
			model,
			"HouseGable",
			walls,
			(base * CFrame.new(0, wallH, 0)).Position,
			(base * CFrame.new(sx * hw, wallH, 0)).Position,
			(base * CFrame.new(0, wallH + roofH, 0)).Position,
			depth
		)
	end
	-- the roof: a slab on each slope, lying on the gable, out past the eaves
	local slope = math.sqrt(hw * hw + roofH * roofH)
	for _, sx in { -1, 1 } do
		local down = (base:VectorToWorldSpace(V(sx * hw, -roofH, 0))).Unit
		local out = (base:VectorToWorldSpace(V(sx * roofH, hw, 0))).Unit
		local mid = (base * CFrame.new(sx * hw / 2, wallH + roofH / 2, 0)).Position
		piece(
			model,
			"HouseRoof",
			roof,
			V(slope + 0.9, 0.45, depth + 1.4),
			CFrame.fromMatrix(mid + down * 0.45 + out * 0.225, down, out)
		)
	end
	-- timbers across the front: corner posts (stopping short of the roof
	-- slabs over the eaves), a sill, a rail between the floors and a plate
	-- under the gable, then windows (one lit) and a door
	local front = base * CFrame.new(0, 0, hd)
	local t = 0.4
	for _, sx in { -1, 1 } do
		span(
			model,
			"HouseTimber",
			HOUSE_TIMBER,
			front,
			V(sx * hw - t / 2, 0, 0),
			V(sx * hw + t / 2, wallH - 0.4, 0.15),
			true
		)
	end
	local rail = math.min(wallH * 0.48, 5.5)
	for _, y in { 0, rail, wallH - t } do
		span(
			model,
			"HouseTimber",
			HOUSE_TIMBER,
			front,
			V(-hw + t / 2, y, 0),
			V(hw - t / 2, y + t, 0.15),
			true
		)
	end
	for _, sx in { -1, 1 } do
		local x = sx * hw * 0.42
		local lit = (k + sx) % 3 == 0
		span(
			model,
			"HouseWindow",
			if lit then HOUSE_LIT else HOUSE_WINDOW,
			front,
			V(x - 0.8, rail + t + 1.2, 0),
			V(x + 0.8, rail + t + 3.2, 0.08),
			true
		)
	end
	span(
		model,
		"HouseDoor",
		HOUSE_TIMBER,
		front,
		V(-0.9, t, 0),
		V(0.9, math.min(rail - 0.3, 4.6), 0.12),
		true
	)
end

-- Stylized trees: smooth, untextured puffs of foliage in hazy blue-violet
-- greens, a lighter crown on top.
local TREE_BARK = look(Enum.Material.SmoothPlastic, "#4A3A48")
local TREE_LEAVES: { { Look } } = {
	{
		look(Enum.Material.SmoothPlastic, "#566080"),
		look(Enum.Material.SmoothPlastic, "#646E8E"),
	},
	{
		look(Enum.Material.SmoothPlastic, "#4E5A78"),
		look(Enum.Material.SmoothPlastic, "#5E6A88"),
	},
}
-- each puff: x, height (fraction of the tree's), z, diameter (fraction of
-- the spread), and whether it's the lighter crown
local TREE_PUFFS = {
	{ 0, 0.6, 0.1, 1.05, false },
	{ -0.55, 0.58, 0.2, 0.72, false },
	{ 0.58, 0.6, 0, 0.7, false },
	{ -0.3, 0.76, -0.1, 0.8, false },
	{ 0.32, 0.78, 0.15, 0.76, false },
	{ -0.08, 0.9, 0, 0.72, true },
	{ 0.36, 0.92, -0.2, 0.5, true },
}

-- A round, lumpy tree, its trunk standing on the ground at `at`.
local function tree(model: Model, at: Vector3, height: number, spread: number, k: number)
	local frame = CFrame.new(at)
	drum(model, "TreeTrunk", TREE_BARK, frame, 0, 0, 0, height * 0.55, 0.9)
	local tones = TREE_LEAVES[(k % #TREE_LEAVES) + 1]
	for _, puff in TREE_PUFFS do
		ball(
			model,
			"TreeLeaves",
			if puff[5] then tones[2] else tones[1],
			frame,
			V(puff[1] * spread, puff[2] * height, puff[3] * spread),
			puff[4] * spread * 1.3
		)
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

-- The street's sides close to the camera, as in the mockup: timber all
-- round the top of the shot with only the middle open to the sky.
--   * left: a post at the stall's corner carries an eave beam back down the
--     street, and the timbered front of a loft rises over the stall's roof;
--   * right: the front post's tie beam reaches in toward the middle on a
--     knee brace, with another loft behind it.
local EAVE_X, EAVE_Y, EAVE_Z = -5.5, 11, -14 -- the left eave post (its top)
local LOFT_WALL = look(materialEnum("Plaster"), "#74565E")
local LOFT_BOARDS = look(Enum.Material.WoodPlanks, "#5A3E2E")
local TIE_Y = 10.9 -- the right tie beam's top

-- A loft's front, facing the camera: the middle of its foot at `frame`
-- (front face on the frame's +Z), plastered between dark rails and studs
-- (the studs set between the rails, so nothing crosses) over a band of
-- boards, with a window or a corner-to-corner brace in each bay.
local function loftFront(
	model: Model,
	frame: CFrame,
	width: number,
	bottom: number,
	top: number,
	k: number
)
	local hw, t = width / 2, 0.45
	span(model, "LoftWall", LOFT_WALL, frame, V(-hw, bottom, -0.6), V(hw, top, 0))
	span(model, "LoftBoards", LOFT_BOARDS, frame, V(-hw, bottom, 0), V(hw, bottom + 2.2, 0.2), true)
	local rails = { bottom + 2.2, bottom + 6.6, top - t }
	for _, y in rails do
		span(model, "LoftTimber", TIMBER_LOOK, frame, V(-hw, y, 0), V(hw, y + t, 0.3), true)
	end
	local bays = math.max(2, math.floor(width / 3.4))
	for i = 0, bays do
		local x = math.clamp(-hw + width * i / bays, -hw + t / 2, hw - t / 2)
		for r = 1, #rails - 1 do
			span(
				model,
				"LoftTimber",
				TIMBER_LOOK,
				frame,
				V(x - t / 2, rails[r] + t, 0),
				V(x + t / 2, rails[r + 1], 0.3),
				true
			)
		end
	end
	for i = 0, bays - 1 do
		local x0 = math.max(-hw + width * i / bays + t / 2, -hw + t)
		local x1 = math.min(-hw + width * (i + 1) / bays - t / 2, hw - t)
		local y0, y1 = rails[1] + t, rails[2]
		if (i + k) % 2 == 1 then
			local lit = (i + k) % 3 == 0
			local mid = (x0 + x1) / 2
			span(
				model,
				"LoftWindow",
				if lit then HOUSE_LIT else HOUSE_WINDOW,
				frame,
				V(mid - 0.75, y0 + 1, 0),
				V(mid + 0.75, y1 - 1, 0.1),
				true
			)
		else
			-- a brace across the bay, corner to corner, its ends held in from
			-- the corners far enough that its edges clear the stud and rail
			local a = frame * Vector3.new(x0, y0, 0.15)
			local b = frame * Vector3.new(x1, y1, 0.15)
			local along = (b - a).Unit
			local slope = (y1 - y0) / (x1 - x0)
			local inset = t / 2 * math.max(slope, 1 / slope) + 0.05
			piece(
				model,
				"LoftTimber",
				TIMBER_LOOK,
				V((b - a).Magnitude - 2 * inset, t, 0.25),
				CFrame.fromMatrix(
					(a + b) / 2,
					along,
					frame:VectorToWorldSpace(V(0, 0, 1)):Cross(along)
				),
				true
			)
		end
	end
end

local function streetSides(model: Model, origin: Vector3, index: number)
	local base = CFrame.new(origin)
	-- left: the eave post and its beam, and the loft over the stall
	local foot = CFrame.new(origin + V(EAVE_X, 0, EAVE_Z))
	span(model, "PostPad", STONE, foot, V(-0.7, 0, -0.7), V(0.7, 0.35, 0.7))
	span(model, "Post", TIMBER_LOOK, foot, V(-0.45, 0.35, -0.45), V(0.45, EAVE_Y - 0.8, 0.45))
	span(
		model,
		"EaveBeam",
		TIMBER_LOOK,
		base,
		V(EAVE_X - 0.5, EAVE_Y - 0.8, EAVE_Z - 7.5),
		V(EAVE_X + 0.5, EAVE_Y, EAVE_Z + 16)
	)
	loftFront(model, CFrame.new(origin + V(-12, 0, -21.8)), 14.4, 10.6, 21, index)
	-- right: the tie beam and its knee brace, and the loft behind them on
	-- two posts
	span(
		model,
		"TieBeam",
		TIMBER_LOOK,
		base,
		V(6, TIE_Y - 0.9, BEAM_Z - 0.5),
		V(RIGHT_POST_X - 0.8, TIE_Y, BEAM_Z + 0.5)
	)
	local low = origin + V(RIGHT_POST_X - 0.8, TIE_Y - 3.5, BEAM_Z)
	local high = origin + V(RIGHT_POST_X - 3.4, TIE_Y - 0.9, BEAM_Z)
	local along = (high - low).Unit
	piece(
		model,
		"KneeBrace",
		TIMBER_LOOK,
		V((high - low).Magnitude, 0.6, 0.6),
		CFrame.fromMatrix((low + high) / 2, along, V(0, 0, 1):Cross(along))
	)
	-- (kept short of x = 17: past that is the next bay's stall)
	local loft = CFrame.new(origin + V(14.2, 0, -13))
	loftFront(model, loft, 5.6, 6, 21, index + 1)
	for _, x in { -2.4, 2.4 } do
		span(model, "Post", TIMBER_LOOK, loft, V(x - 0.4, 0, -1), V(x + 0.4, 6, -0.2))
	end
end

-- Three houses to a bay, staggered back and forth (the middle one now and
-- then a tower), with trees in front of the gaps.
local function village(model: Model, origin: Vector3, index: number)
	local rng = Random.new(index * 977 + 3)
	-- as in the mockup: a gabled house left of the nail, a tall house in
	-- the middle of the sky gap, and another house to the right
	for k, slot in { { -6, -55 }, { 2, -65 }, { 11.3, -58 } } do
		local tower = k == 2
		local width = if tower then 6.6 else rng:NextNumber(8, 9)
		local depth = if tower then 6.6 else rng:NextNumber(8, 10)
		local wallH = if tower then rng:NextNumber(15, 16.5) else rng:NextNumber(9, 12.5)
		local roofH = if tower then 6.5 else width * rng:NextNumber(0.45, 0.6)
		local at = V(
			slot[1] + rng:NextNumber(-0.3, 0.3),
			-FLAG_THICKNESS,
			slot[2] + rng:NextNumber(-2.5, 2.5)
		)
		house(model, CFrame.new(origin + at), width, depth, wallH, roofH, index + k)
	end
	-- the tree just right of the nail is always there; the other comes and goes
	for k, x in { 6.2, -16.6 } do
		if k == 1 or (index + k) % 3 ~= 0 then
			tree(
				model,
				origin + V(x + rng:NextNumber(-0.6, 0.6), -FLAG_THICKNESS, -48.5),
				rng:NextNumber(11, 15),
				rng:NextNumber(4, 5),
				index + k
			)
		end
	end
end

local function buildBackdrop(model: Model, origin: Vector3, index: number)
	flagstones(model, origin, index)
	village(model, origin, index)
	-- one white cloud in the gap of sky over the nail
	cloud(model, origin + V(1, 25, -80), 15)
end

---------------------------------------------------------------------------
-- Workshop furniture
---------------------------------------------------------------------------
-- The yard the camera sees past the plank, softened by the depth of field: a
-- lean-to stall with a carpenter's bench, a work table with a warm lamp,
-- crates, barrels and sacks, a grindstone, an anvil.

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

-- A lean-to stall down the left of the yard, centred on `frame`: four posts
-- under a plank roof sloping down to the front, and a rack of shelves along
-- the back with crates, pots and a lamp on them.
local STALL_HALF_WIDTH = 4.8
local STALL_FRONT, STALL_BACK = 3.6, -2.6 -- the posts' z from the centre
local function stall(model: Model, frame: CFrame, index: number)
	local hw, front, back = STALL_HALF_WIDTH, STALL_FRONT, STALL_BACK
	local frontTop, backTop = 9.6, 10.6 -- where the roof's underside meets the posts
	for _, sx in { -1, 1 } do
		span(
			model,
			"StallPost",
			TIMBER_LOOK,
			frame,
			V(sx * hw - 0.3, 0, front - 0.3),
			V(sx * hw + 0.3, frontTop - 0.06, front + 0.3)
		)
		span(
			model,
			"StallPost",
			TIMBER_LOOK,
			frame,
			V(sx * hw - 0.3, 0, back - 0.3),
			V(sx * hw + 0.3, backTop - 0.06, back + 0.3)
		)
	end
	-- the roof: one slab of boards, out past the posts all round
	local run = front - back
	local fall = backTop - frontTop
	local up = V(0, run, fall).Unit
	local centre = (frame * CFrame.new(0, (frontTop + backTop) / 2, (front + back) / 2)).Position
	piece(
		model,
		"StallRoof",
		look(Enum.Material.WoodPlanks, "#7A5236"),
		V(2 * hw + 1.4, 0.3, math.sqrt(run * run + fall * fall) + 1.4),
		CFrame.fromMatrix(
			centre + frame:VectorToWorldSpace(up) * 0.15,
			frame:VectorToWorldSpace(V(1, 0, 0)),
			frame:VectorToWorldSpace(up)
		)
	)
	-- the rack: a back board between the back posts, up to the roof so the
	-- stall reads dark inside, and two shelves on it
	span(
		model,
		"StallBack",
		DARK_WOOD,
		frame,
		V(-hw + 0.3, 0, back - 0.15),
		V(hw - 0.3, backTop - 0.1, back + 0.15)
	)
	local shelfFront = back + 1.75
	for _, y in { 3.2, 6.4 } do
		span(
			model,
			"StallShelf",
			SEASONED_WOOD,
			frame,
			V(-hw + 0.3, y - 0.2, back + 0.15),
			V(hw - 0.3, y, shelfFront)
		)
	end
	local mid = (back + 0.15 + shelfFront) / 2
	crate(model, (frame * CFrame.new(-3.2, 3.2, mid)).Position, 1.4, 6, 1)
	crate(model, (frame * CFrame.new(-1.6, 3.2, mid)).Position, 1.2, -8, 1)
	drum(model, "Jar", POTS[(index % #POTS) + 1], frame, 0.6, mid, 3.2, 3.9, 0.55, true)
	drum(model, "Tin", POTS[2], frame, 1.5, mid, 3.2, 3.75, 0.5, true)
	crate(model, (frame * CFrame.new(3.3, 3.2, mid)).Position, 1.3, 12, -1)
	drum(model, "Jar", POTS[1], frame, -3.4, mid, 6.4, 7.1, 0.5, true)
	drum(model, "Jar", POTS[3], frame, -2.6, mid, 6.4, 6.95, 0.45, true)
	crate(model, (frame * CFrame.new(-0.6, 6.4, mid)).Position, 1.1, -4, 1)
	tableLamp(model, (frame * CFrame.new(1.6, 6.4, mid)).Position)
	drum(model, "RopeCoil", ROPE, frame, 3.3, mid, 6.4, 6.7, 1.1, true)
end

local function buildCozy(model: Model, origin: Vector3, index: number, rightEnd: boolean)
	local variant = index % 3
	buildFrame(model, origin, rightEnd)
	streetSides(model, origin, index)
	broom(model, origin, LEFT_POST_X + 0.6)
	hangingLantern(model, origin, -3.5, 4.2)

	-- The stall down the left, with the carpenter's bench under its roof:
	-- a vise, a plane and shavings on top, boards and a tote on its shelf
	local stallFrame = CFrame.new(origin + V(-12.6, 0, -18))
	stall(model, stallFrame, index)
	local bench = workTable(model, origin + V(-13.6, 0, -16.6), 6, 3, 3.6, true)
	vise(model, bench * CFrame.new(2.1, 0, 1.5))
	handPlane(model, bench * CFrame.new(0.2, 0, 0.6) * CFrame.Angles(0, math.rad(15), 0))
	mallet(model, bench * CFrame.new(-0.6, 0, -0.9) * CFrame.Angles(0, math.rad(-20), 0))
	shavingsOn(
		model,
		bench,
		{ { 1.0, 0.75, 20 }, { 1.5, 0.2, -40 }, { 0.9, -0.1, 70 }, { 1.35, 0.95, 5 } }
	)
	crate(model, origin + V(-15.6, 3.6, -16.8), 1.6, -10 + variant * 8, 1)
	boardStack(model, bench * CFrame.new(-0.6, -2.6, -0.6), 3, 2)
	toolTote(model, bench * CFrame.new(1.4, -2.6, 0.3))

	-- A work table at the back with a lamp, a vise and boards, a tool chest
	-- and a bucket under it
	local right = workTable(model, origin + V(8.4, 0, -25), 9, 3.4, 3.4, true)
	tableLamp(model, origin + V(5.2, 3.4, -25.4))
	vise(model, right * CFrame.new(-1.2, 0, 1.7))
	boardStack(model, right * CFrame.new(1.2, 0, -1.05), 2.9, 2)
	drum(model, "Tin", POTS[4], right, 3.1, 0.6, 0, 0.6, 0.5, true)
	drum(model, "Jar", POTS[1], right, 3.8, 0.8, 0, 0.7, 0.45, true)
	toolChest(model, right * CFrame.new(-2.3, -2.4, -0.6))
	bucket(model, right * CFrame.new(2.4, -2.4, 0))

	-- Crates, a barrel and a sack about the yard either side of the bench
	crate(model, origin + V(7.2, 0, -10.5), 2.4, -8, -1)
	crate(model, origin + V(7.0, 2.4, -10.7), 1.7, 10 - variant * 5, -1)
	crate(model, origin + V(10.8, 0, -16.8), 2.6, 14, -1)
	crate(model, origin + V(14.4, 0, -8.6), 2.2, -18, -1)
	barrel(model, CFrame.new(origin + V(4.4, 0, -15.4)), 2.6, 0.95)
	sack(model, placed(origin + V(9.6, 0, -7.4), 20))
	crate(model, origin + V(-6.4, 0, -9.4), 2.4, 12, 1)
	crate(model, origin + V(-9.2, 0, -6.7), 2, -6, 1)
	if variant ~= 2 then
		sack(model, placed(origin + V(-4.4, 0, -11.6), -15))
	end

	-- Further back: an anvil and a quench tub, a grindstone, sawhorses
	anvil(model, placed(origin + V(-4.6, 0, -31), -8))
	barrel(model, CFrame.new(origin + V(-1.4, 0, -33.6)), 1.5, 0.7)
	grindstone(model, placed(origin + V(13.6, 0, -20.6), 90))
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
	buildCozy(model, origin, index, false)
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
	buildCozy(model, origin, index, index > 0)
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
