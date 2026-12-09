--!strict
-- The workshop and its nailing stations. Every player gets their own bench:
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

local BENCH_HEIGHT = 3.4 -- top of the board the plank lies on
local BOARD_THICKNESS = 1.2
local BOARD_Z = -0.5 -- the board sits a little back; its front edge shows under the plank
local BLOCK_SIZE = Vector3.new(15, 1.6, 3.4) -- the plank the nail goes into
-- The player stands behind the camera, which looks over the plank from the
-- front, so the hammer seems to be in their own hand.
local STEP_OFFSET = Vector3.new(0, 1, 19)
local FLOOR_LENGTH = 2048
local BEAM_Y = 14.4 -- the timber beam across the top of the shot
local BEAM_Z = -12
local BEAM_DEPTH = 1.8 -- the beams' height
local BACK_BEAM_Y = BEAM_Y + 6 -- a higher beam nearer the back wall
local BACK_BEAM_Z = -27
local ROOF_Y = 40 -- underside of the roof
local POST_X = 17 -- each bay's timber posts stand at x = ±POST_X

local WALL_BRICK = Color3.fromHex("#66545E")

local Stations = {}

local folder: Folder
local stations: { Model } = {}
local byPlayer: { [Player]: Model } = {}

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
-- Nothing in the hall interpenetrates: parts meet face to face (a pot sits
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

local function cylinderAt(position: Vector3, axis: CFrame): CFrame
	return CFrame.new(position) * axis
end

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
type Look = { material: Enum.Material, color: Color3 }

local function look(material: Enum.Material, hex: string): Look
	return { material = material, color = Color3.fromHex(hex) }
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
	w.CanCollide = false
	w.CanQuery = false
	w.CanTouch = false
	w.Parent = model
	return w
end

local TIMBER = Color3.fromHex("#4A3222")
local DAYLIGHT = Color3.fromHex("#3A5294")
local LANTERN_GLOW = Color3.fromHex("#F7A85A")

local TIMBER_LOOK = look(Enum.Material.Wood, "#4A3222")
local DARK_WOOD = look(Enum.Material.Wood, "#3A2618")
local RAIL_WOOD = look(Enum.Material.Wood, "#5C3E26")
local BATTEN_WOOD = look(Enum.Material.Wood, "#6E4A2A")
local TABLE_WOOD = look(Enum.Material.Wood, "#8A5E3A")
local CRATE_WOOD = look(Enum.Material.WoodPlanks, "#B08050")
local FRESH_WOOD = look(Enum.Material.Wood, "#C79C68")
local SEASONED_WOOD = look(Enum.Material.Wood, "#9E7147")
local HANDLE_WOOD = look(Enum.Material.Wood, "#8C5A32")
local STUMP_WOOD = look(Enum.Material.Wood, "#6A4830")
local IRON_LOOK = look(Enum.Material.Metal, "#2B2522")
local STEEL = look(Enum.Material.Metal, "#8E9196")
local SHEET_IRON = look(Enum.Material.CorrodedMetal, "#3E3532")
local STONE = look(Enum.Material.Slate, "#5E585C")
local WHETSTONE = look(Enum.Material.Sandstone, "#6C6660")
local FORGE_BRICK = look(Enum.Material.Brick, "#5A3A32")
local COAL = look(Enum.Material.Slate, "#1C1818")
local EMBERS = look(Enum.Material.Neon, "#FF6A1E")
local ROPE = look(Enum.Material.Fabric, "#A88A5C")
local SACKCLOTH = look(Enum.Material.Fabric, "#B39A6C")
local LEATHER = look(materialEnum("Leather"), "#5A3826")
local SAWDUST = look(Enum.Material.Sand, "#D9BE8C")
local SHAVINGS = look(Enum.Material.Wood, "#E2C08E")
local WATER = look(Enum.Material.SmoothPlastic, "#34444E")
local DAYLIGHT_LOOK: Look = { material = Enum.Material.Neon, color = DAYLIGHT }
local GLOW_LOOK: Look = { material = Enum.Material.Neon, color = LANTERN_GLOW }
-- jars and tins on the shelves
local POTS: { Look } = {
	look(Enum.Material.SmoothPlastic, "#9A6A2E"),
	look(Enum.Material.Metal, "#7C776C"),
	look(Enum.Material.SmoothPlastic, "#55704E"),
	look(Enum.Material.Metal, "#7A3A2E"),
	look(Enum.Material.SmoothPlastic, "#C8B48A"),
}

-- The hall is fully enclosed, so it's lit by each bench's lamps, the
-- windows and a warm ambient (see Lighting in default.project.json). The
-- shell is shared; each bay dresses its own stretch of it.
local function buildWorld()
	local world = Instance.new("Folder")
	world.Name = "Workshop"

	local startX = -60
	local midX = startX + FLOOR_LENGTH / 2
	makePart({
		Name = "Floor",
		Size = Vector3.new(FLOOR_LENGTH, 1, 140),
		Position = Vector3.new(midX, -0.5, 0),
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromHex("#7A5638"),
		Parent = world,
	})
	makePart({
		Name = "BackWall",
		Size = Vector3.new(FLOOR_LENGTH, ROOF_Y, 2),
		Position = Vector3.new(midX, ROOF_Y / 2, -40),
		Material = Enum.Material.Brick,
		Color = WALL_BRICK,
		Parent = world,
	})
	decor({
		Name = "FrontWall",
		Size = Vector3.new(FLOOR_LENGTH, ROOF_Y, 2),
		Position = Vector3.new(midX, ROOF_Y / 2, 70),
		Material = Enum.Material.Brick,
		Color = WALL_BRICK,
		Parent = world,
	})
	decor({
		Name = "Roof",
		Size = Vector3.new(FLOOR_LENGTH, 2, 114),
		Position = Vector3.new(midX, ROOF_Y + 1, 15),
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromHex("#3A2A1E"),
		Parent = world,
	})
	for _, x in { startX - 1, startX + FLOOR_LENGTH + 1 } do
		decor({
			Name = "EndWall",
			Size = Vector3.new(2, ROOF_Y + 2, 114),
			Position = Vector3.new(x, (ROOF_Y + 2) / 2, 15),
			Material = Enum.Material.Brick,
			Color = WALL_BRICK,
			Parent = world,
		})
	end

	-- Timber beams across the hall: one along the top of the shot and a
	-- higher one nearer the back wall, each resting on the bays' posts.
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

-- The plank lies on a thick board on a low trestle. The front faces the
-- camera (+Z). Returns the trestle's apron, the station model's PrimaryPart.
local function buildBench(model: Model, origin: Vector3): Part
	local frameColor = Color3.fromHex("#5C3E26")
	local underBoard = BENCH_HEIGHT - BOARD_THICKNESS
	bevelled({
		Name = "BenchTop",
		Size = Vector3.new(17, BOARD_THICKNESS, 6.6),
		Position = origin + Vector3.new(0, BENCH_HEIGHT - BOARD_THICKNESS / 2, BOARD_Z),
		Material = Enum.Material.Wood,
		Color = Color3.fromHex("#B4855A"),
		Parent = model,
	}, 0.15, 0.22)
	local bench = makePart({
		Name = "Bench",
		Size = Vector3.new(15.4, 0.8, 5.6),
		Position = origin + Vector3.new(0, underBoard - 0.4, BOARD_Z),
		Material = Enum.Material.Wood,
		Color = frameColor,
		Parent = model,
	})
	local legHeight = underBoard - 0.8
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			decor({
				Name = "Leg",
				Size = Vector3.new(0.8, legHeight, 0.8),
				Position = origin + Vector3.new(sx * 7, legHeight / 2, BOARD_Z + sz * 2.3),
				Material = Enum.Material.Wood,
				Color = frameColor,
				Parent = model,
			})
		end
		-- between each end's legs
		decor({
			Name = "Stretcher",
			Size = Vector3.new(0.4, 0.4, 3.8),
			Position = origin + Vector3.new(sx * 7, 0.45, BOARD_Z),
			Material = Enum.Material.Wood,
			Color = frameColor,
			Parent = model,
		})
	end
	decor({
		Name = "Stretcher",
		Size = Vector3.new(13.6, 0.4, 0.4),
		Position = origin + Vector3.new(0, 0.45, BOARD_Z),
		Material = Enum.Material.Wood,
		Color = frameColor,
		Parent = model,
	})

	-- A rubber mat round the step where the player stands (behind the
	-- camera), and sawdust and shavings swept round the trestle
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
	for _, dust in { { -9.6, -1.8, 2.2, 1.4, 25 }, { 9.4, -2.6, 1.6, 1, -15 } } do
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
			{ -10.2, 0.06, -1.6, 30 },
			{ -9.4, 0.06, -2.3, -50 },
			{ -8.9, 0.06, -1.3, 80 },
			{ -10.9, 0, -3.4, 10 },
			{ -8.0, 0, -4.4, -30 },
			{ 9.1, 0.06, -2.5, 60 },
			{ 9.8, 0.06, -2.9, -20 },
			{ 10.6, 0, -1.2, 45 },
			{ 8.2, 0, -4.6, -70 },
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
	return bench
end

---------------------------------------------------------------------------
-- The hall's timber frame
---------------------------------------------------------------------------
-- A post on a stone pad, carrying the beam at height `beamY`: it stops under
-- the beam and carries on above it to the roof.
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
		V(0.8, ROOF_Y, 0.8)
	)
end

-- A diagonal brace in the corner between the post at side * POST_X and the
-- front beam, its ends cut to sit flat on both.
local function brace(model: Model, origin: Vector3, side: number)
	local run, width = 3.4, 0.9
	local w = width / 2
	local corner = origin + V(side * (POST_X - 0.8), BEAM_Y - BEAM_DEPTH / 2, BEAM_Z)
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
local function postLantern(model: Model, origin: Vector3, x: number)
	local face = CFrame.new(origin + V(x, 0, BEAM_Z + 0.8)) -- the post's front face
	span(model, "LanternBracket", IRON_LOOK, face, V(-0.3, 8.9, 0), V(0.3, 9.9, 0.1), true)
	span(model, "LanternArm", IRON_LOOK, face, V(-0.1, 9.3, 0.1), V(0.1, 9.5, 2.0), true)
	local lamp = face * CFrame.new(0, 7.4, 1.6) -- the middle of the glass
	rod(model, "LanternChain", IRON_LOOK, lamp * CFrame.new(0, 1.525, 0) * AXIS_Y, 0.75, 0.12, true)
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

-- The posts at the bay's left edge (a bay's right-hand posts are its
-- neighbour's left ones), braced up to the front beam, with a lantern.
local function buildFrame(model: Model, origin: Vector3, rightEnd: boolean)
	local sides = if rightEnd then { -1, 1 } else { -1 }
	for _, side in sides do
		post(model, origin, side * POST_X, BEAM_Z, BEAM_Y)
		post(model, origin, side * POST_X, BACK_BEAM_Z, BACK_BEAM_Y)
		postLantern(model, origin, side * POST_X)
	end
	brace(model, origin, -1)
	brace(model, origin, 1)
end

---------------------------------------------------------------------------
-- The back wall
---------------------------------------------------------------------------
-- Each bay's stretch of the back wall: panelling with a chair rail, timber
-- pilasters, and two tall arched windows of cool daylight. Windows come
-- every 17 studs (two to a 34-stud bay), so neighbouring bays carry the
-- rhythm on across the hall.
local WALL_FACE = -39 -- the brick's front face
local WAINSCOT_TOP = 6.4
local RAIL_TOP = 6.85 -- top of the chair rail along the panelling
local PILASTER_XS = { -10.5, 6.5 }

type Window = { x: number, sill: number, width: number, height: number }
-- x along the bay, sill height, width, and height of the straight sides
-- below the arch: a tall window above the bench and a smaller one whose sill
-- rests on the chair rail
local WINDOWS: { Window } = {
	{ x = -2, sill = 9, width = 8.4, height = 11 },
	{ x = 15, sill = RAIL_TOP + 0.45, width = 6, height = 5.5 },
}

local function buildPanelling(model: Model, origin: Vector3)
	local frame = CFrame.new(origin)
	local edges = { -POST_X }
	for _, x in PILASTER_XS do
		span(
			model,
			"Pilaster",
			TIMBER_LOOK,
			frame,
			V(x - 0.8, 0, WALL_FACE),
			V(x + 0.8, ROOF_Y, WALL_FACE + 0.9)
		)
		table.insert(edges, x - 0.8)
		table.insert(edges, x + 0.8)
	end
	table.insert(edges, POST_X)
	local panel = look(Enum.Material.Wood, "#4A3222")
	local batten = look(Enum.Material.Wood, "#55392A")
	for i = 1, #edges, 2 do
		local a, b = edges[i], edges[i + 1]
		span(
			model,
			"Wainscot",
			panel,
			frame,
			V(a, 0, WALL_FACE),
			V(b, WAINSCOT_TOP, WALL_FACE + 0.3)
		)
		span(
			model,
			"Baseboard",
			DARK_WOOD,
			frame,
			V(a, 0, WALL_FACE + 0.3),
			V(b, 0.8, WALL_FACE + 0.55)
		)
		span(
			model,
			"ChairRail",
			RAIL_WOOD,
			frame,
			V(a, WAINSCOT_TOP, WALL_FACE),
			V(b, RAIL_TOP, WALL_FACE + 0.6)
		)
		local panels = math.floor((b - a) / 2.4)
		for k = 1, panels - 1 do
			local x = a + (b - a) * k / panels
			span(
				model,
				"PanelBatten",
				batten,
				frame,
				V(x - 0.15, 0.8, WALL_FACE + 0.3),
				V(x + 0.15, WAINSCOT_TOP, WALL_FACE + 0.4),
				true
			)
		end
	end
end

-- Built out from the brick in thin layers: the arch's wooden surround, the
-- arch's glass, the panes, then the glazing bars and jambs.
local function archedWindow(model: Model, origin: Vector3, window: Window)
	local r = window.width / 2
	local h = window.height
	local frame = CFrame.new(origin + V(window.x, window.sill, WALL_FACE))
	rod(
		model,
		"WindowArchFrame",
		TIMBER_LOOK,
		frame * CFrame.new(0, h, 0.05) * AXIS_Z,
		0.1,
		2 * r + 1.2,
		true
	)
	rod(
		model,
		"WindowArch",
		DAYLIGHT_LOOK,
		frame * CFrame.new(0, h, 0.15) * AXIS_Z,
		0.1,
		2 * r,
		true
	)
	local panes =
		span(model, "WindowPanes", DAYLIGHT_LOOK, frame, V(-r, 0, 0.2), V(r, h, 0.3), true)
	addLight("SurfaceLight", panes, {
		Face = Enum.NormalId.Back, -- +Z: into the room
		Brightness = 2.6,
		Range = 40,
		Angle = 110,
		Color = Color3.fromRGB(150, 176, 255),
		Shadows = false,
	})
	span(model, "WindowSill", TIMBER_LOOK, frame, V(-r - 0.7, -0.45, 0), V(r + 0.7, 0, 1))
	for _, sx in { -1, 1 } do
		local x0 = if sx < 0 then -r - 0.6 else r
		span(model, "WindowJamb", TIMBER_LOOK, frame, V(x0, 0, 0.1), V(x0 + 0.6, h, 0.45))
		-- spokes in the arch
		local inner, outer = 0.36, r - 0.05
		piece(
			model,
			"WindowMullion",
			TIMBER_LOOK,
			V(outer - inner, 0.22, 0.15),
			frame
				* CFrame.new(0, h, 0.375)
				* CFrame.Angles(0, 0, math.rad(90 - sx * 45))
				* CFrame.new((inner + outer) / 2, 0, 0),
			true
		)
	end
	span(model, "WindowMullion", TIMBER_LOOK, frame, V(-0.11, 0, 0.3), V(0.11, h + r, 0.45), true)
	for _, y in { h / 3, 2 * h / 3, h } do
		local t = if y == h then 0.16 else 0.11
		span(
			model,
			"WindowTransom",
			TIMBER_LOOK,
			frame,
			V(-r, y - t, 0.3),
			V(-0.11, y + t, 0.45),
			true
		)
		span(
			model,
			"WindowTransom",
			TIMBER_LOOK,
			frame,
			V(0.11, y - t, 0.3),
			V(r, y + t, 0.45),
			true
		)
	end
end

-- A smith's hearth against the wall, glowing coals in a brick rim, under a
-- sheet-iron hood whose flue runs up the wall; bellows beside it.
local function forge(model: Model, origin: Vector3)
	local frame = CFrame.new(origin + V(-13.3, 0, WALL_FACE + 0.55)) -- the hearth's back
	span(model, "ForgeHearth", FORGE_BRICK, frame, V(-1.8, 0, 0), V(1.8, 2.5, 2.8))
	span(model, "ForgeAshPit", COAL, frame, V(-1, 0.5, 2.8), V(1, 1.6, 2.85), true)
	span(model, "ForgeRim", FORGE_BRICK, frame, V(-1.8, 2.5, 0), V(1.8, 2.9, 0.4))
	span(model, "ForgeRim", FORGE_BRICK, frame, V(-1.8, 2.5, 2.4), V(1.8, 2.7, 2.8))
	span(model, "ForgeRim", FORGE_BRICK, frame, V(-1.8, 2.5, 0.4), V(-1.4, 2.9, 2.4))
	span(model, "ForgeRim", FORGE_BRICK, frame, V(1.4, 2.5, 0.4), V(1.8, 2.9, 2.4))
	local fire = span(model, "ForgeFire", EMBERS, frame, V(-1.4, 2.5, 0.4), V(1.4, 2.78, 2.4), true)
	addLight("PointLight", fire, {
		Brightness = 1.4,
		Range = 10,
		Color = Color3.fromRGB(255, 120, 50),
		Shadows = false,
	})
	for _, lump in
		{ { -0.9, 0.9 }, { -0.2, 1.5 }, { 0.6, 0.8 }, { 0.9, 1.9 }, { -0.8, 1.95 }, { 0.2, 2.1 } }
	do
		ball(model, "Coal", COAL, frame, V(lump[1], 2.95, lump[2]), 0.34)
	end
	span(model, "ForgeHood", SHEET_IRON, frame, V(-1.9, 5.6, 0.05), V(1.9, 6.2, 2.65))
	span(model, "ForgeHood", SHEET_IRON, frame, V(-1.5, 6.2, 0.05), V(1.5, 7.4, 2.25))
	span(model, "ForgeHood", SHEET_IRON, frame, V(-1, 7.4, 0.05), V(1, 8.6, 1.45))
	span(model, "ForgeFlue", FORGE_BRICK, frame, V(-0.8, 8.6, -0.55), V(0.8, ROOF_Y, 1.05))

	local bellows = CFrame.new(origin + V(-16.05, 0, WALL_FACE + 0.55))
	span(model, "BellowsStand", DARK_WOOD, bellows, V(-0.75, 0, 0.3), V(0.75, 1.1, 2.3))
	span(model, "Bellows", TIMBER_LOOK, bellows, V(-0.7, 1.1, 0.35), V(0.7, 1.2, 2.25), true)
	span(model, "Bellows", LEATHER, bellows, V(-0.62, 1.2, 0.45), V(0.62, 1.6, 2.15), true)
	span(model, "Bellows", TIMBER_LOOK, bellows, V(-0.7, 1.6, 0.35), V(0.7, 1.7, 2.25), true)
	rod(model, "BellowsNozzle", IRON_LOOK, bellows * CFrame.new(0.785, 1.4, 1.3), 0.33, 0.2, true)
	span(model, "BellowsHandle", HANDLE_WOOD, bellows, V(-0.08, 1.7, 0.6), V(0.08, 1.84, 2.7), true)
end

-- Shelves of jars, tins and boxes on the strip of wall left of the big window.
local function wallShelves(model: Model, origin: Vector3, index: number)
	local frame = CFrame.new(origin + V(-8.3, 0, WALL_FACE))
	local stock = {
		{ { "jar", -0.8, 0.5, 0.7 }, { "box", 0, 0.7, 0.5 }, { "jar", 0.8, 0.45, 0.5 } },
		{
			{ "jar", -0.85, 0.4, 0.45 },
			{ "jar", -0.35, 0.4, 0.6 },
			{ "jar", 0.3, 0.55, 0.8 },
			{ "box", 0.85, 0.5, 0.35 },
		},
		{ { "jar", -0.7, 0.7, 0.75 }, { "jar", 0.05, 0.4, 0.6 }, { "box", 0.75, 0.6, 0.4 } },
	}
	for i, y in { 8.0, 10.1, 12.2 } do
		span(model, "Shelf", SEASONED_WOOD, frame, V(-1.25, y, 0), V(1.25, y + 0.15, 1), true)
		for _, x in { -1.05, 0.9 } do
			span(
				model,
				"ShelfBracket",
				DARK_WOOD,
				frame,
				V(x, y - 0.5, 0),
				V(x + 0.15, y, 0.6),
				true
			)
		end
		local top = y + 0.15
		for k, item in stock[i] do
			local kind, x, width, height =
				item[1] :: string, item[2] :: number, item[3] :: number, item[4] :: number
			local lk = POTS[(index + i + k) % #POTS + 1]
			if kind == "jar" then
				drum(model, "Jar", lk, frame, x, 0.5, top, top + height, width, true)
			else
				span(
					model,
					"Box",
					CRATE_WOOD,
					frame,
					V(x - width / 2, top, 0.2),
					V(x + width / 2, top + height, 0.8),
					true
				)
			end
		end
	end
end

-- A coil of rope and a two-man saw hanging right of the big window.
local function wallHangings(model: Model, origin: Vector3)
	local frame = CFrame.new(origin + V(0, 0, WALL_FACE))
	rod(model, "RopeCoil", ROPE, frame * CFrame.new(4.8, 10.6, 0.175) * AXIS_Z, 0.35, 1.5, true)
	rod(model, "RopeCoil", DARK_WOOD, frame * CFrame.new(4.8, 10.6, 0.36) * AXIS_Z, 0.02, 0.6, true)
	span(model, "Saw", STEEL, frame, V(3.15, 8.4, 0), V(3.6, 12.4, 0.04), true)
	drum(model, "SawHandle", HANDLE_WOOD, frame, 3.375, 0.09, 12.4, 12.95, 0.18, true)
	drum(model, "SawHandle", HANDLE_WOOD, frame, 3.375, 0.09, 7.85, 8.4, 0.18, true)
end

-- A framed pegboard of hand tools on the wall right of the right pilaster.
local function toolWall(model: Model, origin: Vector3, index: number)
	local frame = CFrame.new(origin + V(0, 0, WALL_FACE))
	span(
		model,
		"Pegboard",
		look(Enum.Material.Wood, "#6B4A30"),
		frame,
		V(7.6, 7.4, 0),
		V(11, 12.8, 0.15),
		true
	)
	span(model, "PegboardFrame", DARK_WOOD, frame, V(7.4, 12.8, 0), V(11.2, 13, 0.2), true)
	span(model, "PegboardFrame", DARK_WOOD, frame, V(7.4, 7.2, 0), V(11.2, 7.4, 0.2), true)
	span(model, "PegboardFrame", DARK_WOOD, frame, V(7.4, 7.4, 0), V(7.6, 12.8, 0.2), true)
	span(model, "PegboardFrame", DARK_WOOD, frame, V(11, 7.4, 0), V(11.2, 12.8, 0.2), true)
	local board = 0.15 -- tools hang on the board's face
	local function tool(
		name: string,
		lk: Look,
		x0: number,
		y0: number,
		x1: number,
		y1: number,
		depth: number
	)
		span(model, name, lk, frame, V(x0, y0, board), V(x1, y1, board + depth), true)
	end
	-- a hand saw
	tool("Saw", STEEL, 7.85, 11.6, 9.85, 12.3, 0.04)
	tool("SawHandle", HANDLE_WOOD, 9.85, 11.5, 10.5, 12.4, 0.13)
	-- a square
	tool("Square", STEEL, 7.8, 7.7, 7.95, 9.4, 0.03)
	tool("Square", STEEL, 7.95, 7.7, 9.1, 7.85, 0.03)
	-- hammers
	local hammerXs = if index % 2 == 0 then { 8.46, 9.25 } else { 9.25, 8.46 }
	for k, x in hammerXs do
		local head = if k == 1 then 0.3 else 0.26
		tool("HammerHandle", HANDLE_WOOD, x - 0.06, 9.3, x + 0.06, 10.6, 0.1)
		tool("HammerHead", IRON_LOOK, x - head, 10.6, x + head, 10.84, 0.16)
	end
	-- a spanner
	tool("Spanner", STEEL, 9.95, 9.3, 10.05, 10.5, 0.06)
	tool("Spanner", STEEL, 9.85, 9.1, 10.15, 9.3, 0.06)
	tool("Spanner", STEEL, 9.85, 10.5, 10.15, 10.7, 0.06)
	-- chisels
	for _, x in { 10.45, 10.75 } do
		tool("ChiselHandle", HANDLE_WOOD, x - 0.06, 10.4, x + 0.06, 10.9, 0.12)
		tool("Chisel", STEEL, x - 0.04, 9.7, x + 0.04, 10.4, 0.05)
	end
	-- a mallet
	tool("Mallet", SEASONED_WOOD, 9.4, 8.3, 10.2, 8.75, 0.35)
	tool("MalletHandle", HANDLE_WOOD, 9.74, 7.6, 9.86, 8.3, 0.12)
end

-- A rack of seasoning timber under the tool wall: three uprights with arms,
-- boards and a pole stacked on the arms.
local function lumberRack(model: Model, origin: Vector3, index: number)
	local frame = CFrame.new(origin + V(0, 0, WALL_FACE + 0.55)) -- in front of the baseboard
	for _, x in { 8.15, 12.15, 16.15 } do
		span(model, "RackUpright", TIMBER_LOOK, frame, V(x - 0.25, 0, 0), V(x + 0.25, 6.2, 0.5))
		for _, y in { 1.4, 3.2, 5 } do
			span(
				model,
				"RackArm",
				IRON_LOOK,
				frame,
				V(x - 0.2, y - 0.3, 0.5),
				V(x + 0.2, y, 2.4),
				true
			)
		end
	end
	local short = (index % 3) * 0.6
	local boards = {
		-- x0, x1, bottom, thickness, back or front row
		{ 7.6, 16.7, 1.4, 0.3, 0 },
		{ 7.7, 16.6, 1.4, 0.3, 1 },
		{ 7.9, 16.2 - short, 1.7, 0.3, 1 },
		{ 7.8, 16.5, 3.2, 0.3, 0 },
		{ 8, 16, 5, 0.3, 0 },
		{ 7.8, 14.8 + short, 5, 0.25, 1 },
	}
	for k, b in boards do
		local z0 = if b[5] == 0 then 0.5 else 1.4
		local lk = if k % 2 == 0 then FRESH_WOOD else SEASONED_WOOD
		span(model, "Lumber", lk, frame, V(b[1], b[3], z0), V(b[2], b[3] + b[4], z0 + 0.85))
	end
	rod(model, "Lumber", SEASONED_WOOD, frame * CFrame.new(12.1, 3.425, 1.82), 8.8, 0.45)
end

local function buildBackdrop(model: Model, origin: Vector3, index: number)
	buildPanelling(model, origin)
	for _, window in WINDOWS do
		archedWindow(model, origin, window)
	end
	forge(model, origin)
	wallShelves(model, origin, index)
	wallHangings(model, origin)
	toolWall(model, origin, index)
	lumberRack(model, origin, index)
end

---------------------------------------------------------------------------
-- Workshop furniture
---------------------------------------------------------------------------
-- The workshop floor the camera sees past the plank, softened by the depth of
-- field: work tables with warm lamps, a carpenter's bench, crates, barrels
-- and sacks, a grindstone, an anvil by the forge.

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
local function chainHoist(model: Model, top: Vector3)
	local frame = CFrame.new(top)
	span(model, "HoistPlate", IRON_LOOK, frame, V(-0.25, -0.2, -0.25), V(0.25, 0, 0.25), true)
	local y = -0.2
	for k = 1, 6 do
		local size = if k % 2 == 0 then V(0.28, 0.42, 0.1) else V(0.1, 0.42, 0.28)
		piece(model, "HoistChain", IRON_LOOK, size, frame * CFrame.new(0, y - 0.21, 0), true)
		y -= 0.42
	end
	span(model, "HoistBlock", TIMBER_LOOK, frame, V(-0.35, y - 0.9, -0.22), V(0.35, y, 0.22), true)
	rod(
		model,
		"HoistSheave",
		IRON_LOOK,
		frame * CFrame.new(0, y - 0.45, 0.25) * AXIS_Z,
		0.06,
		0.55,
		true
	)
	y -= 0.9
	span(model, "HoistHook", IRON_LOOK, frame, V(-0.06, y - 0.4, -0.06), V(0.06, y, 0.06), true)
	y -= 0.4
	span(model, "HoistHook", IRON_LOOK, frame, V(-0.06, y - 0.12, -0.06), V(0.3, y, 0.06), true)
	span(model, "HoistHook", IRON_LOOK, frame, V(0.18, y, -0.06), V(0.3, y + 0.2, 0.06), true)
end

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

local function buildCozy(model: Model, origin: Vector3, index: number, rightEnd: boolean)
	local variant = index % 3
	buildFrame(model, origin, rightEnd)
	broom(model, origin, -POST_X + 0.6)
	chainHoist(model, origin + V(-6.6, BEAM_Y - BEAM_DEPTH / 2, BEAM_Z))

	-- Work tables behind the bench, each with a little lamp: warm pools of
	-- light inside the cool haze. The left one is kept low so the forge
	-- behind it shows.
	local left = workTable(model, origin + V(-8.5, 0, -21), 9, 3.4, 3.4, false)
	tableLamp(model, origin + V(-5.6, 3.4, -21.4))
	toolTote(model, left * CFrame.new(-2.5, 0, -0.3) * CFrame.Angles(0, math.rad(4), 0))
	handPlane(model, left * CFrame.new(0.4, 0, 0.8) * CFrame.Angles(0, math.rad(-12), 0))
	drum(model, "RopeCoil", ROPE, left, 1.0, -0.6, 0, 0.3, 1.2, true)
	drum(model, "Tin", POTS[2], left, 3.9, 1.0, 0, 0.55, 0.5, true)
	drum(model, "Jar", POTS[(index % #POTS) + 1], left, 2.2, 0.9, 0, 0.6, 0.45, true)
	sack(model, placed(origin + V(-10.6, 0, -21), 10))
	if variant ~= 2 then
		sack(model, placed(origin + V(-7.8, 0, -21.1), -15))
	end

	local right = workTable(model, origin + V(9, 0, -20), 10, 3.4, 3.4, true)
	tableLamp(model, origin + V(5.2, 3.4, -20.4))
	vise(model, right * CFrame.new(-1.6, 0, 1.7))
	boardStack(model, right * CFrame.new(0.75, 0, -1.05), 2.9, 2)
	if variant == 1 then
		toolTote(model, right * CFrame.new(3.4, 0, -0.5) * CFrame.Angles(0, math.rad(-8), 0))
	else
		crate(model, origin + V(12.6, 3.4, -20.4), 1.9, 10 - variant * 6, -1)
	end
	drum(model, "Tin", POTS[4], right, 0.6, 0.6, 0, 0.6, 0.5, true)
	drum(model, "Jar", POTS[1], right, 1.4, 0.8, 0, 0.7, 0.45, true)
	toolChest(model, right * CFrame.new(-2.5, -2.4, -0.6))
	bucket(model, right * CFrame.new(2.5, -2.4, 0))

	-- A carpenter's bench down the left: a vise, a plane and shavings on
	-- top, crates stacked at its end, boards and a tote on its shelf
	local bench = workTable(model, origin + V(-12, 0, -13), 8, 3, 3.6, true)
	vise(model, bench * CFrame.new(2.7, 0, 1.5))
	handPlane(model, bench * CFrame.new(0.4, 0, 0.6) * CFrame.Angles(0, math.rad(15), 0))
	mallet(model, bench * CFrame.new(-0.1, 0, -0.9) * CFrame.Angles(0, math.rad(-20), 0))
	shavingsOn(
		model,
		bench,
		{ { 1.4, 0.75, 20 }, { 1.9, 0.2, -40 }, { 1.3, -0.1, 70 }, { 2.0, 0.95, 5 } }
	)
	crate(model, origin + V(-14.6, 3.6, -13), 2.2, 6, 1)
	crate(model, origin + V(-14.5, 5.8, -13.1), 1.6, -10 + variant * 8, 1)
	boardStack(model, bench * CFrame.new(-1.2, -2.6, -0.6), 3.8, 2)
	toolTote(model, bench * CFrame.new(2, -2.6, 0.3))

	-- The smithing corner by the forge: anvil and quench tub
	anvil(model, placed(origin + V(-12.2, 0, -31.6), -8))
	barrel(model, CFrame.new(origin + V(-9, 0, -35.6)), 1.5, 0.7)

	-- Sawhorses in front of the timber rack
	sawhorses(model, placed(origin + V(11.6, 0, -30.6), 0))

	-- To the right of the bench: a grindstone, crates, a barrel, a sack and
	-- a bucket
	grindstone(model, placed(origin + V(10.9, 0, -10.4), 90))
	crate(model, origin + V(13.6, 0, -7), 2.8, -8, -1)
	crate(model, origin + V(13.4, 2.8, -7.2), 2, 10 - variant * 5, -1)
	crate(model, origin + V(15.3, 0, -3.6), 2.2, 16, -1)
	barrel(model, CFrame.new(origin + V(12.9, 0, -11.8)), 3, 1)
	sack(model, placed(origin + V(10.6, 0, -6.6), 20))
	bucket(model, CFrame.new(origin + V(11.6, 0, -2.4)))
end

-- Four lights per bench. The key is a pendant lamp just out of shot whose
-- spot casts the hammer's shadow and is by far the brightest, so the hammer,
-- nail and block stand out; fill, rim and a soft room light are shadowless.
local function buildLights(model: Model, origin: Vector3)
	local nail = origin + Vector3.new(0, BENCH_HEIGHT + BLOCK_SIZE.Y, 0)

	local lamp = origin + Vector3.new(0, 20.5, 3)
	prop({
		Name = "LampShade",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.9, 2.2, 2.2),
		CFrame = cylinderAt(lamp + Vector3.new(0, 0.75, 0), AXIS_Y),
		Material = Enum.Material.Metal,
		Color = Color3.fromHex("#2F3A33"),
		Parent = model,
	})
	prop({
		Name = "LampCord",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(ROOF_Y - lamp.Y - 1.2, 0.08, 0.08),
		CFrame = cylinderAt(Vector3.new(lamp.X, (ROOF_Y + lamp.Y + 1.2) / 2, lamp.Z), AXIS_Y),
		Material = Enum.Material.Fabric,
		Color = Color3.fromHex("#1E1A18"),
		Parent = model,
	})
	prop({
		Name = "LampBulb",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(0.6, 0.6, 0.6),
		Position = lamp,
		Material = Enum.Material.Neon,
		Color = Color3.fromHex("#FFE2B8"),
		Parent = model,
	})
	local key = prop({
		Name = "KeyLight",
		Size = Vector3.new(0.2, 0.2, 0.2),
		CFrame = CFrame.lookAt(lamp - Vector3.new(0, 0.2, 0), nail),
		Transparency = 1,
		Parent = model,
	})
	addLight("SpotLight", key, {
		Face = Enum.NormalId.Front,
		Brightness = 5.0,
		Range = 30,
		Angle = 64,
		Color = Color3.fromRGB(255, 205, 168),
		Shadows = true,
	})

	local fill = prop({
		Name = "FillLight",
		Size = Vector3.new(0.2, 0.2, 0.2),
		Position = origin + Vector3.new(0, 12, 9),
		Transparency = 1,
		Parent = model,
	})
	addLight("PointLight", fill, {
		Brightness = 0.3,
		Range = 18,
		Color = Color3.fromRGB(255, 236, 215),
		Shadows = false,
	})

	local rim = prop({
		Name = "RimLight",
		Size = Vector3.new(0.2, 0.2, 0.2),
		CFrame = CFrame.lookAt(origin + Vector3.new(-9, 16, -9), nail + Vector3.new(0, 1, 0)),
		Transparency = 1,
		Parent = model,
	})
	addLight("SpotLight", rim, {
		Face = Enum.NormalId.Front,
		Brightness = 1.5,
		Range = 26,
		Angle = 50,
		Color = Color3.fromRGB(190, 210, 255),
		Shadows = false,
	})

	-- Soft light over the whole bay, so the walls and shelves read without
	-- competing with the lamp's pool on the bench.
	local room = prop({
		Name = "RoomLight",
		Size = Vector3.new(0.2, 0.2, 0.2),
		Position = origin + Vector3.new(0, 30, -14),
		Transparency = 1,
		Parent = model,
	})
	addLight("PointLight", room, {
		Brightness = 0.4,
		Range = 44,
		Color = Color3.fromRGB(235, 215, 200),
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
	}, Bevel.chamfer(BLOCK_SIZE, "X", 0.16, 0.03, 0.2), Bevel.PLANK_WEAR)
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
