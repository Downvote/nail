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

local WALL_BRICK = Color3.fromHex("#66545E")

local Stations = {}

local folder: Folder
local stations: { Model } = {}
local byPlayer: { [Player]: Model } = {}

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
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

-- The hall is fully enclosed, so it's lit by each bench's lamps, the
-- windows and a warm ambient (see Lighting in default.project.json).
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
		Size = Vector3.new(FLOOR_LENGTH, 40, 2),
		Position = Vector3.new(midX, 20, -40),
		Material = Enum.Material.Brick,
		Color = WALL_BRICK,
		Parent = world,
	})
	decor({
		Name = "FrontWall",
		Size = Vector3.new(FLOOR_LENGTH, 40, 2),
		Position = Vector3.new(midX, 20, 70),
		Material = Enum.Material.Brick,
		Color = WALL_BRICK,
		Parent = world,
	})
	decor({
		Name = "Roof",
		Size = Vector3.new(FLOOR_LENGTH, 2, 114),
		Position = Vector3.new(midX, 41, 15),
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromHex("#3A2A1E"),
		Parent = world,
	})
	for _, x in { startX - 1, startX + FLOOR_LENGTH + 1 } do
		decor({
			Name = "EndWall",
			Size = Vector3.new(2, 42, 114),
			Position = Vector3.new(x, 21, 15),
			Material = Enum.Material.Brick,
			Color = WALL_BRICK,
			Parent = world,
		})
	end

	-- Wainscoting along the back wall: dark panelling, a baseboard and a
	-- chair rail, with brick above.
	decor({
		Name = "Wainscot",
		Size = Vector3.new(FLOOR_LENGTH, 6.4, 0.3),
		Position = Vector3.new(midX, 3.2, -38.85),
		Material = Enum.Material.Wood,
		Color = Color3.fromHex("#4A3222"),
		Parent = world,
	})
	decor({
		Name = "Baseboard",
		Size = Vector3.new(FLOOR_LENGTH, 0.8, 0.5),
		Position = Vector3.new(midX, 0.4, -38.75),
		Material = Enum.Material.Wood,
		Color = Color3.fromHex("#3A2618"),
		Parent = world,
	})
	decor({
		Name = "ChairRail",
		Size = Vector3.new(FLOOR_LENGTH, 0.45, 0.6),
		Position = Vector3.new(midX, 6.6, -38.7),
		Material = Enum.Material.Wood,
		Color = Color3.fromHex("#5C3E26"),
		Parent = world,
	})

	-- Timber beams across the hall: one along the top of the shot, carried
	-- by the bay posts, and a higher one nearer the back wall
	decor({
		Name = "Beam",
		Size = Vector3.new(FLOOR_LENGTH, 1.8, 1.6),
		Position = Vector3.new(midX, BEAM_Y, BEAM_Z),
		Material = Enum.Material.Wood,
		Color = Color3.fromHex("#4A3222"),
		Parent = world,
	})
	decor({
		Name = "Beam",
		Size = Vector3.new(FLOOR_LENGTH, 1.8, 1.6),
		Position = Vector3.new(midX, BEAM_Y + 6, -27),
		Material = Enum.Material.Wood,
		Color = Color3.fromHex("#4A3222"),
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
		block.Material = materialEnum(material.robloxMaterial)
		block.Color = Color3.fromHex(material.color)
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
	makePart({
		Name = "BenchTop",
		Size = Vector3.new(17, BOARD_THICKNESS, 6.6),
		Position = origin + Vector3.new(0, BENCH_HEIGHT - BOARD_THICKNESS / 2, BOARD_Z),
		Material = Enum.Material.Wood,
		Color = Color3.fromHex("#B4855A"),
		Parent = model,
	})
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
		decor({
			Name = "Stretcher",
			Size = Vector3.new(0.4, 0.4, 4.6),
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

	-- A rubber mat where the player stands (behind the camera), and sawdust
	-- swept round the trestle
	decor({
		Name = "Mat",
		Size = Vector3.new(10, 0.15, 7),
		Position = origin + STEP_OFFSET + Vector3.new(0, -STEP_OFFSET.Y + 0.075, 0),
		Material = materialEnum("Rubber"),
		Color = Color3.fromHex("#1E1E1E"),
		CastShadow = false,
		Parent = model,
	})
	for _, dust in { { -9.6, -1.8, 2.2, 1.4, 25 }, { 9.4, -2.6, 1.6, 1, -15 } } do
		prop({
			Name = "Sawdust",
			Size = Vector3.new(dust[3], 0.06, dust[4]),
			CFrame = CFrame.new(origin + Vector3.new(dust[1], 0.03, dust[2]))
				* CFrame.Angles(0, math.rad(dust[5]), 0),
			Material = Enum.Material.Sand,
			Color = Color3.fromHex("#D9BE8C"),
			Parent = model,
		})
	end
	return bench
end

-- The back wall of each bay: two tall arched windows of cool daylight with
-- timber pilasters between them. Windows come every 17 studs (two to a
-- 34-stud bay), so neighbouring bays carry the rhythm on across the hall.
local WALL_Z = -38.6 -- just in front of the back wall's panelling
-- x along the bay, sill height, width, and height of the straight sides
-- below the arch: a tall window above the bench and a lower, smaller one
local WINDOWS = {
	{ x = -2, sill = 9, width = 8.4, height = 11 },
	{ x = 15, sill = 2.6, width = 6, height = 6 },
}
local PILASTER_XS = { -10.5, 6.5 }
local DAYLIGHT = Color3.fromHex("#3A5294")
local TIMBER = Color3.fromHex("#4A3222")
local IRON = Color3.fromHex("#2B2522")

local function archedWindow(
	model: Model,
	origin: Vector3,
	x: number,
	sill: number,
	w: number,
	h: number
)
	local base = origin + Vector3.new(x, sill, WALL_Z)
	local spring = base + Vector3.new(0, h, 0) -- where the arch starts
	local panes = decor({
		Name = "WindowPanes",
		Size = Vector3.new(w, h, 0.1),
		Position = base + Vector3.new(0, h / 2, 0),
		Material = Enum.Material.Neon,
		Color = DAYLIGHT,
		CastShadow = false,
		Parent = model,
	})
	addLight("SurfaceLight", panes, {
		Face = Enum.NormalId.Back, -- +Z: into the room
		Brightness = 2.6,
		Range = 40,
		Angle = 110,
		Color = Color3.fromRGB(150, 176, 255),
		Shadows = false,
	})
	-- The arch: a glowing disc whose lower half hides behind the panes, in a
	-- wider wooden disc that reads as its surround.
	decor({
		Name = "WindowArch",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.1, w, w),
		CFrame = cylinderAt(spring + Vector3.new(0, 0, -0.06), AXIS_Z),
		Material = Enum.Material.Neon,
		Color = DAYLIGHT,
		CastShadow = false,
		Parent = model,
	})
	decor({
		Name = "WindowArchFrame",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.1, w + 1.2, w + 1.2),
		CFrame = cylinderAt(spring + Vector3.new(0, 0, -0.12), AXIS_Z),
		Material = Enum.Material.Wood,
		Color = TIMBER,
		CastShadow = false,
		Parent = model,
	})
	for _, sx in { -1, 1 } do
		decor({
			Name = "WindowJamb",
			Size = Vector3.new(0.5, h + 0.4, 0.5),
			Position = base + Vector3.new(sx * (w / 2 + 0.1), h / 2, 0.15),
			Material = Enum.Material.Wood,
			Color = TIMBER,
			Parent = model,
		})
		-- spokes in the arch
		prop({
			Name = "WindowMullion",
			Size = Vector3.new(w / 2, 0.22, 0.3),
			CFrame = CFrame.new(spring + Vector3.new(0, 0, 0.15))
				* CFrame.Angles(0, 0, math.rad(90 - sx * 45))
				* CFrame.new(w / 4, 0, 0),
			Material = Enum.Material.Wood,
			Color = TIMBER,
			Parent = model,
		})
	end
	decor({
		Name = "WindowSill",
		Size = Vector3.new(w + 1.4, 0.45, 1),
		Position = base + Vector3.new(0, -0.22, 0.4),
		Material = Enum.Material.Wood,
		Color = TIMBER,
		Parent = model,
	})
	prop({
		Name = "WindowMullion",
		Size = Vector3.new(0.22, h + w / 2, 0.3),
		Position = base + Vector3.new(0, (h + w / 2) / 2, 0.15),
		Material = Enum.Material.Wood,
		Color = TIMBER,
		Parent = model,
	})
	for _, y in { h / 3, 2 * h / 3, h } do
		prop({
			Name = "WindowTransom",
			Size = Vector3.new(w, if y == h then 0.32 else 0.22, 0.3),
			Position = base + Vector3.new(0, y, 0.15),
			Material = Enum.Material.Wood,
			Color = TIMBER,
			Parent = model,
		})
	end
end

local function buildBackdrop(model: Model, origin: Vector3)
	for _, window in WINDOWS do
		archedWindow(model, origin, window.x, window.sill, window.width, window.height)
	end
	for _, x in PILASTER_XS do
		decor({
			Name = "Pilaster",
			Size = Vector3.new(1.6, 40, 0.9),
			Position = origin + Vector3.new(x, 20, WALL_Z + 0.45),
			Material = Enum.Material.Wood,
			Color = TIMBER,
			Parent = model,
		})
	end
end

-- Haze: faint glowing sheets in the middle of the bay, behind the bench, so
-- the hall fades into the windows' cool lilac-blue while the plank, the
-- lanterns at the sides and the dark beams up top stay warm. Each layer is
-- narrower and shorter than the last, so the haze thickens toward the
-- middle, and the depth of field softens their edges.
local HAZE = Color3.fromHex("#A496C8")
local HAZE_TRANSPARENCY = 0.92
local HAZE_LAYERS =
	{ { width = 32, height = 16 }, { width = 22, height = 13 }, { width = 13, height = 10 } }

local function buildHaze(model: Model, origin: Vector3)
	for _, z in { -18, -28 } do
		for _, layer in HAZE_LAYERS do
			prop({
				Name = "Haze",
				Size = Vector3.new(layer.width, layer.height, 0.05),
				Position = origin + Vector3.new(-2, 1 + layer.height / 2, z),
				Material = Enum.Material.Neon,
				Color = HAZE,
				Transparency = HAZE_TRANSPARENCY,
				Parent = model,
			})
		end
	end
end

-- The workshop floor the camera sees past the plank, softened by the depth of
-- field: timber posts carrying the beam, lanterns, work tables and crates.
local LANTERN_GLOW = Color3.fromHex("#F7A85A")

-- A lantern hanging from `topY` by a short chain.
local function lantern(model: Model, at: Vector3, topY: number)
	prop({
		Name = "LanternChain",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(topY - at.Y - 0.9, 0.12, 0.12),
		CFrame = cylinderAt(Vector3.new(at.X, (topY + at.Y + 0.9) / 2, at.Z), AXIS_Y),
		Material = Enum.Material.Metal,
		Color = IRON,
		Parent = model,
	})
	prop({
		Name = "LanternCap",
		Size = Vector3.new(1.15, 0.3, 1.15),
		Position = at + Vector3.new(0, 0.8, 0),
		Material = Enum.Material.Metal,
		Color = IRON,
		Parent = model,
	})
	prop({
		Name = "LanternBase",
		Size = Vector3.new(1.05, 0.22, 1.05),
		Position = at + Vector3.new(0, -0.72, 0),
		Material = Enum.Material.Metal,
		Color = IRON,
		Parent = model,
	})
	local glass = prop({
		Name = "LanternGlass",
		Size = Vector3.new(0.8, 1.25, 0.8),
		Position = at,
		Material = Enum.Material.Neon,
		Color = LANTERN_GLOW,
		Transparency = 0.1,
		Parent = model,
	})
	for _, corner in
		{
			Vector3.new(-1, 0, -1),
			Vector3.new(1, 0, -1),
			Vector3.new(-1, 0, 1),
			Vector3.new(1, 0, 1),
		}
	do
		prop({
			Name = "LanternBar",
			Size = Vector3.new(0.12, 1.35, 0.12),
			Position = at + corner * 0.44,
			Material = Enum.Material.Metal,
			Color = IRON,
			Parent = model,
		})
	end
	addLight("PointLight", glass, {
		Brightness = 1.1,
		Range = 16,
		Color = Color3.fromRGB(255, 160, 110),
		Shadows = false,
	})
end

local function crate(model: Model, at: Vector3, size: number, turn: number)
	local cf = CFrame.new(at + Vector3.new(0, size / 2, 0)) * CFrame.Angles(0, math.rad(turn), 0)
	decor({
		Name = "Crate",
		Size = Vector3.new(size, size, size),
		CFrame = cf,
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromHex("#B08050"),
		Parent = model,
	})
	-- dark battens round the edges of the front face
	for _, edge in { { 0, 1 }, { 0, -1 }, { 1, 0 }, { -1, 0 } } do
		local horizontal = edge[2] ~= 0
		prop({
			Name = "CrateBatten",
			Size = if horizontal
				then Vector3.new(size + 0.04, 0.3, 0.1)
				else Vector3.new(0.3, size + 0.04, 0.1),
			CFrame = cf * CFrame.new(
				edge[1] * (size / 2 - 0.15),
				edge[2] * (size / 2 - 0.15),
				size / 2 + 0.03
			),
			Material = Enum.Material.Wood,
			Color = Color3.fromHex("#6E4A2A"),
			Parent = model,
		})
	end
end

-- A heavy work table: a thick top on four legs.
local function workTable(model: Model, at: Vector3, width: number, depth: number, height: number)
	decor({
		Name = "TableTop",
		Size = Vector3.new(width, 0.7, depth),
		Position = at + Vector3.new(0, height - 0.35, 0),
		Material = Enum.Material.Wood,
		Color = Color3.fromHex("#8A5E3A"),
		Parent = model,
	})
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			decor({
				Name = "TableLeg",
				Size = Vector3.new(0.6, height - 0.7, 0.6),
				Position = at + Vector3.new(
					sx * (width / 2 - 0.5),
					(height - 0.7) / 2,
					sz * (depth / 2 - 0.4)
				),
				Material = Enum.Material.Wood,
				Color = TIMBER,
				Parent = model,
			})
		end
	end
end

-- A small oil lamp standing on a table.
local function tableLamp(model: Model, at: Vector3)
	prop({
		Name = "LampFoot",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.3, 0.8, 0.8),
		CFrame = cylinderAt(at + Vector3.new(0, 0.15, 0), AXIS_Y),
		Material = Enum.Material.Metal,
		Color = IRON,
		Parent = model,
	})
	local flame = prop({
		Name = "LampGlass",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(0.7, 0.7, 0.7),
		Position = at + Vector3.new(0, 0.65, 0),
		Material = Enum.Material.Neon,
		Color = LANTERN_GLOW,
		Transparency = 0.15,
		Parent = model,
	})
	addLight("PointLight", flame, {
		Brightness = 1.2,
		Range = 9,
		Color = Color3.fromRGB(255, 150, 70),
		Shadows = false,
	})
end

local function buildCozy(model: Model, origin: Vector3)
	-- Timber posts at the bay's edges (shared with the next bay, which builds
	-- the same post in the same place), braced up to the beam (see buildWorld)
	for _, side in { -1, 1 } do
		decor({
			Name = "Post",
			Size = Vector3.new(1.6, 40, 1.6),
			Position = origin + Vector3.new(side * 17, 20, BEAM_Z),
			Material = Enum.Material.Wood,
			Color = TIMBER,
			Parent = model,
		})
		decor({
			Name = "PostBrace",
			Size = Vector3.new(0.9, 5, 0.9),
			CFrame = CFrame.new(origin + Vector3.new(side * 15.2, BEAM_Y - 2.2, BEAM_Z))
				* CFrame.Angles(0, 0, math.rad(side * 45)),
			Material = Enum.Material.Wood,
			Color = TIMBER,
			Parent = model,
		})
		-- a lantern on an iron arm off the front of each post
		local arm = origin + Vector3.new(side * 17, 9.4, BEAM_Z + 1.5)
		prop({
			Name = "LanternArm",
			Size = Vector3.new(0.2, 0.2, 2.2),
			Position = arm,
			Material = Enum.Material.Metal,
			Color = IRON,
			Parent = model,
		})
		lantern(model, origin + Vector3.new(side * 17, 7.4, BEAM_Z + 2.4), 9.4)
	end

	-- Work tables with crates on them behind the bench, each with a little
	-- lamp: warm pools of light inside the cool haze
	workTable(model, origin + Vector3.new(-8.5, 0, -21), 9, 3.4, 3.4)
	tableLamp(model, origin + Vector3.new(-5.6, 3.4, -21.4))
	tableLamp(model, origin + Vector3.new(5.2, 3.4, -20.4))
	crate(model, origin + Vector3.new(-11, 3.4, -21), 2, 8)
	crate(model, origin + Vector3.new(-8.6, 3.4, -21.2), 1.6, -10)
	workTable(model, origin + Vector3.new(9, 0, -20), 10, 3.4, 3.4)
	crate(model, origin + Vector3.new(6.8, 3.4, -20), 2.2, -6)
	crate(model, origin + Vector3.new(11.6, 3.4, -20.3), 1.8, 14)

	-- A long table down the left with crates stacked on it
	workTable(model, origin + Vector3.new(-15, 0, -13), 9, 3.6, 3.6)
	crate(model, origin + Vector3.new(-17, 3.6, -13.2), 2.4, 6)
	crate(model, origin + Vector3.new(-14.2, 3.6, -12.8), 1.8, -12)
	crate(model, origin + Vector3.new(-16.8, 6, -13.3), 1.7, 18)

	-- Crates stacked on the floor to the right of the bench
	crate(model, origin + Vector3.new(13.6, 0, -7), 2.8, -8)
	crate(model, origin + Vector3.new(13.4, 2.8, -7.2), 2, 10)
	crate(model, origin + Vector3.new(16, 0, -4.4), 2.2, 16)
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
		CFrame = cylinderAt(lamp + Vector3.new(0, 0.5, 0), AXIS_Y),
		Material = Enum.Material.Metal,
		Color = Color3.fromHex("#2F3A33"),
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
	makePart({
		Name = "Block",
		Size = BLOCK_SIZE,
		Position = origin + Vector3.new(0, BENCH_HEIGHT + BLOCK_SIZE.Y / 2, 0),
		Parent = model,
	})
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
	buildBackdrop(model, origin)
	buildHaze(model, origin)
	buildCozy(model, origin)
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
	title.Font = Enum.Font.FredokaOne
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
	subtitle.Font = Enum.Font.GothamBold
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
-- benches see the hall carry on past them.
local endBays: { [number]: Model } = {}

local function buildEndBay(index: number)
	if endBays[index] then
		return
	end
	local model = Instance.new("Model")
	model.Name = `EndBay{index}`
	local origin = Vector3.new((index - 1) * Config.STATION_SPACING, 0, 0)
	buildBackdrop(model, origin)
	buildHaze(model, origin)
	buildCozy(model, origin)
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
