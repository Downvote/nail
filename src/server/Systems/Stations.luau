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

local BENCH_HEIGHT = 3.4 -- top of the bench (with its plank)
local BLOCK_SIZE = Vector3.new(8, 4, 5)
local STEP_OFFSET = Vector3.new(0, 1, -9.5)
local FLOOR_LENGTH = 2048
local BEAM_Y = 23.5 -- the timber beam across the hall that lanterns hang from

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
		Color = Color3.fromHex("#5E4733"),
		Parent = world,
	})
	makePart({
		Name = "BackWall",
		Size = Vector3.new(FLOOR_LENGTH, 40, 2),
		Position = Vector3.new(midX, 20, -40),
		Material = Enum.Material.Brick,
		Color = Color3.fromHex("#7B4A3A"),
		Parent = world,
	})
	decor({
		Name = "FrontWall",
		Size = Vector3.new(FLOOR_LENGTH, 40, 2),
		Position = Vector3.new(midX, 20, 70),
		Material = Enum.Material.Brick,
		Color = Color3.fromHex("#7B4A3A"),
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
			Color = Color3.fromHex("#7B4A3A"),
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

	-- A timber beam across the hall, in front of the back wall
	decor({
		Name = "Beam",
		Size = Vector3.new(FLOOR_LENGTH, 1.6, 1.4),
		Position = Vector3.new(midX, BEAM_Y + 0.8, -14),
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

-- A proper workbench: thick top, apron, legs, stretchers and a lower shelf,
-- plus a vise and a few props on the top. The front faces the camera (+Z).
-- Returns the apron, which is the station model's PrimaryPart.
local function buildBench(model: Model, origin: Vector3): Part
	local frameColor = Color3.fromHex("#5C3E26")
	local bench = makePart({
		Name = "Bench",
		Size = Vector3.new(11.6, 0.8, 6.6),
		Position = origin + Vector3.new(0, 2.4, 0),
		Material = Enum.Material.Wood,
		Color = frameColor,
		Parent = model,
	})
	makePart({
		Name = "BenchTop",
		Size = Vector3.new(12.6, 0.6, 7.6),
		Position = origin + Vector3.new(0, BENCH_HEIGHT - 0.3, 0),
		Material = Enum.Material.Wood,
		Color = Color3.fromHex("#9A6B42"),
		Parent = model,
	})
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			decor({
				Name = "Leg",
				Size = Vector3.new(0.7, 2, 0.7),
				Position = origin + Vector3.new(sx * 5.4, 1, sz * 2.9),
				Material = Enum.Material.Wood,
				Color = frameColor,
				Parent = model,
			})
		end
		decor({
			Name = "Stretcher",
			Size = Vector3.new(10.1, 0.4, 0.4),
			Position = origin + Vector3.new(0, 0.6, sx * 2.9),
			Material = Enum.Material.Wood,
			Color = frameColor,
			Parent = model,
		})
		decor({
			Name = "Stretcher",
			Size = Vector3.new(0.4, 0.4, 5.1),
			Position = origin + Vector3.new(sx * 5.4, 0.6, 0),
			Material = Enum.Material.Wood,
			Color = frameColor,
			Parent = model,
		})
	end
	decor({
		Name = "LowerShelf",
		Size = Vector3.new(10.1, 0.25, 5.4),
		Position = origin + Vector3.new(0, 0.925, 0),
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromHex("#6E4C30"),
		Parent = model,
	})

	-- A red steel toolbox on the lower shelf
	decor({
		Name = "Toolbox",
		Size = Vector3.new(2.6, 0.8, 1.3),
		Position = origin + Vector3.new(-2.6, 1.45, 1.2),
		Material = Enum.Material.Metal,
		Color = Color3.fromHex("#A8282A"),
		Parent = model,
	})
	prop({
		Name = "ToolboxHandle",
		Size = Vector3.new(1.2, 0.1, 0.16),
		Position = origin + Vector3.new(-2.6, 1.9, 1.2),
		Material = Enum.Material.Metal,
		Color = Color3.fromHex("#2B2B2B"),
		Parent = model,
	})

	-- A cast-iron vise on the front-right corner, its front jaw overhanging
	local castIron = Color3.fromHex("#3E5A47")
	local steel = Color3.fromHex("#B0B6BC")
	decor({
		Name = "ViseBase",
		Size = Vector3.new(1.4, 0.6, 1.4),
		Position = origin + Vector3.new(5.3, 3.7, 3.2),
		Material = Enum.Material.Metal,
		Color = castIron,
		Parent = model,
	})
	decor({
		Name = "ViseRearJaw",
		Size = Vector3.new(1.4, 0.8, 0.4),
		Position = origin + Vector3.new(5.3, 4.4, 3.7),
		Material = Enum.Material.Metal,
		Color = castIron,
		Parent = model,
	})
	decor({
		Name = "ViseFrontJaw",
		Size = Vector3.new(1.4, 1, 0.4),
		Position = origin + Vector3.new(5.3, 4.3, 4.4),
		Material = Enum.Material.Metal,
		Color = castIron,
		Parent = model,
	})
	for _, z in { 3.93, 4.17 } do
		prop({
			Name = "ViseJawPlate",
			Size = Vector3.new(1.3, 0.6, 0.06),
			Position = origin + Vector3.new(5.3, 4.45, z),
			Material = Enum.Material.DiamondPlate,
			Color = Color3.fromHex("#9AA0A6"),
			Parent = model,
		})
	end
	prop({
		Name = "ViseScrew",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.4, 0.22, 0.22),
		CFrame = cylinderAt(origin + Vector3.new(5.3, 4.1, 5.1), AXIS_Z),
		Material = Enum.Material.Metal,
		Color = steel,
		Parent = model,
	})
	prop({
		Name = "ViseHandle",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.6, 0.14, 0.14),
		Position = origin + Vector3.new(5.3, 4.1, 5.75),
		Material = Enum.Material.Metal,
		Color = steel,
		Parent = model,
	})

	-- Left of the block: a steel square and a carpenter's pencil. Props on
	-- the top stay clear of the block (|x| > 4.3).
	local topY = BENCH_HEIGHT + 0.02
	local square = CFrame.new(origin + Vector3.new(-6, topY, 0.9))
		* CFrame.Angles(0, math.rad(20), 0)
	prop({
		Name = "SquareBlade",
		Size = Vector3.new(1.6, 0.04, 0.22),
		CFrame = square * CFrame.new(0.8, 0, 0),
		Material = Enum.Material.Metal,
		Color = Color3.fromHex("#AEB4BA"),
		Parent = model,
	})
	prop({
		Name = "SquareTongue",
		Size = Vector3.new(0.22, 0.04, 1.1),
		CFrame = square * CFrame.new(0.11, 0, 0.66),
		Material = Enum.Material.Metal,
		Color = Color3.fromHex("#AEB4BA"),
		Parent = model,
	})
	prop({
		Name = "Pencil",
		Size = Vector3.new(1.2, 0.12, 0.26),
		CFrame = CFrame.new(origin + Vector3.new(-5.3, BENCH_HEIGHT + 0.06, -1.6))
			* CFrame.Angles(0, math.rad(65), 0),
		Material = Enum.Material.Wood,
		Color = Color3.fromHex("#C8402E"),
		Parent = model,
	})

	-- Right of the block: a little tray of spare nails
	local tray = origin + Vector3.new(5.2, BENCH_HEIGHT, -1.6)
	local trayWood = Color3.fromHex("#A0784A")
	prop({
		Name = "TrayBottom",
		Size = Vector3.new(1.6, 0.08, 1.8),
		Position = tray + Vector3.new(0, 0.04, 0),
		Material = Enum.Material.Wood,
		Color = trayWood,
		Parent = model,
	})
	for _, side in { -1, 1 } do
		prop({
			Name = "TrayWall",
			Size = Vector3.new(1.6, 0.32, 0.08),
			Position = tray + Vector3.new(0, 0.16, side * 0.86),
			Material = Enum.Material.Wood,
			Color = trayWood,
			Parent = model,
		})
		prop({
			Name = "TrayWall",
			Size = Vector3.new(0.08, 0.32, 1.64),
			Position = tray + Vector3.new(side * 0.76, 0.16, 0),
			Material = Enum.Material.Wood,
			Color = trayWood,
			Parent = model,
		})
	end
	for _, spare in { { -0.25, -0.3, 15 }, { 0.15, 0.2, -35 } } do
		prop({
			Name = "SpareNail",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.9, 0.08, 0.08),
			CFrame = CFrame.new(tray + Vector3.new(spare[1], 0.13, spare[2]))
				* CFrame.Angles(0, math.rad(spare[3]), 0),
			Material = Enum.Material.Metal,
			Color = Color3.fromHex("#C9CDD2"),
			Parent = model,
		})
	end

	-- A rubber mat to stand on, and sawdust swept under the bench
	decor({
		Name = "Mat",
		Size = Vector3.new(10, 0.15, 7),
		Position = origin + STEP_OFFSET + Vector3.new(0, -STEP_OFFSET.Y + 0.075, 0),
		Material = materialEnum("Rubber"),
		Color = Color3.fromHex("#1E1E1E"),
		CastShadow = false,
		Parent = model,
	})
	for _, dust in { { -4.6, 4.4, 2.2, 1.4, 25 }, { 3.4, 4.8, 1.6, 1, -15 } } do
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

-- The wall behind each bench: a tool board, a shelf, and a window shared
-- with the bench to the left. Kept within 16 studs either side.
local function buildBackdrop(model: Model, origin: Vector3)
	-- Tool board: plywood on a dark backer that reads as its frame
	decor({
		Name = "ToolBoardBacker",
		Size = Vector3.new(14.6, 9.6, 0.2),
		Position = origin + Vector3.new(0, 12.5, -38.9),
		Material = Enum.Material.Wood,
		Color = Color3.fromHex("#4A3222"),
		Parent = model,
	})
	decor({
		Name = "ToolBoard",
		Size = Vector3.new(14, 9, 0.2),
		Position = origin + Vector3.new(0, 12.5, -38.7),
		Material = Enum.Material.Wood,
		Color = Color3.fromHex("#A9835A"),
		Parent = model,
	})

	local steel = Color3.fromHex("#B8BEC4")
	-- Hand saw
	prop({
		Name = "SawBlade",
		Size = Vector3.new(1.2, 4, 0.04),
		Position = origin + Vector3.new(-4.8, 11.6, -38.55),
		Material = Enum.Material.Metal,
		Color = Color3.fromHex("#C9CDD2"),
		Parent = model,
	})
	prop({
		Name = "SawHandle",
		Size = Vector3.new(1.4, 1.3, 0.25),
		Position = origin + Vector3.new(-4.8, 14.2, -38.5),
		Material = Enum.Material.Wood,
		Color = Color3.fromHex("#7A4A26"),
		Parent = model,
	})
	-- Wrench
	prop({
		Name = "WrenchShaft",
		Size = Vector3.new(0.35, 3.2, 0.12),
		Position = origin + Vector3.new(-2, 12.4, -38.55),
		Material = Enum.Material.Metal,
		Color = Color3.fromHex("#A9AFB5"),
		Parent = model,
	})
	prop({
		Name = "WrenchHead",
		Size = Vector3.new(0.95, 0.55, 0.14),
		Position = origin + Vector3.new(-2, 14.2, -38.55),
		Material = Enum.Material.Metal,
		Color = Color3.fromHex("#A9AFB5"),
		Parent = model,
	})
	-- Screwdrivers
	for i, color in { "#D4462E", "#E3B23C" } do
		local x = -0.2 + i * 0.8
		prop({
			Name = "ScrewdriverHandle",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(1.1, 0.38, 0.38),
			CFrame = cylinderAt(origin + Vector3.new(x, 14.6, -38.45), AXIS_Y),
			Material = Enum.Material.Plastic,
			Color = Color3.fromHex(color),
			Parent = model,
		})
		prop({
			Name = "ScrewdriverShaft",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(1.6, 0.12, 0.12),
			CFrame = cylinderAt(origin + Vector3.new(x, 13.25, -38.45), AXIS_Y),
			Material = Enum.Material.Metal,
			Color = steel,
			Parent = model,
		})
	end
	-- Pliers: two crossed arms with rubber grips
	for _, side in { -1, 1 } do
		local arm = CFrame.new(origin + Vector3.new(2.9, 12.8, -38.55))
			* CFrame.Angles(0, 0, side * math.rad(6))
		prop({
			Name = "PliersArm",
			Size = Vector3.new(0.22, 2.8, 0.12),
			CFrame = arm,
			Material = Enum.Material.Metal,
			Color = steel,
			Parent = model,
		})
		prop({
			Name = "PliersGrip",
			Size = Vector3.new(0.3, 1.5, 0.16),
			CFrame = arm * CFrame.new(0, -0.6, 0.02),
			Material = materialEnum("Rubber"),
			Color = Color3.fromHex("#B03030"),
			Parent = model,
		})
	end

	-- Wall shelf on steel brackets
	decor({
		Name = "Shelf",
		Size = Vector3.new(16, 0.3, 1.8),
		Position = origin + Vector3.new(0, 19.5, -38.1),
		Material = Enum.Material.Wood,
		Color = Color3.fromHex("#7A5434"),
		Parent = model,
	})
	for _, sx in { -1, 1 } do
		prop({
			Name = "Bracket",
			Size = Vector3.new(0.15, 1.2, 0.15),
			Position = origin + Vector3.new(sx * 6, 18.75, -38.92),
			Material = Enum.Material.Metal,
			Color = Color3.fromHex("#3C3C3C"),
			Parent = model,
		})
		prop({
			Name = "Bracket",
			Size = Vector3.new(0.15, 0.15, 1.6),
			Position = origin + Vector3.new(sx * 6, 19.27, -38.2),
			Material = Enum.Material.Metal,
			Color = Color3.fromHex("#3C3C3C"),
			Parent = model,
		})
	end
	local shelfTop = 19.65
	-- Paint cans with paper labels
	for i, label in { "#2F6FBF", "#C8402E", "#E3B23C" } do
		local x = -7 + (i - 1) * 1.05
		prop({
			Name = "PaintCan",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(1.1, 0.95, 0.95),
			CFrame = cylinderAt(origin + Vector3.new(x, shelfTop + 0.55, -38.15), AXIS_Y),
			Material = Enum.Material.Metal,
			Color = Color3.fromHex("#B8BDC2"),
			Parent = model,
		})
		prop({
			Name = "PaintLabel",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.55, 0.97, 0.97),
			CFrame = cylinderAt(origin + Vector3.new(x, shelfTop + 0.5, -38.15), AXIS_Y),
			Material = materialEnum("Cardboard"),
			Color = Color3.fromHex(label),
			Parent = model,
		})
	end
	-- Glass jars of screws with brass lids
	for _, x in { -3.2, -2.3 } do
		prop({
			Name = "Jar",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(1, 0.75, 0.75),
			CFrame = cylinderAt(origin + Vector3.new(x, shelfTop + 0.5, -38.15), AXIS_Y),
			Material = Enum.Material.Glass,
			Color = Color3.fromHex("#DDE8E4"),
			Transparency = 0.35,
			Parent = model,
		})
		prop({
			Name = "JarScrews",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.55, 0.66, 0.66),
			CFrame = cylinderAt(origin + Vector3.new(x, shelfTop + 0.3, -38.15), AXIS_Y),
			Material = Enum.Material.Pebble,
			Color = Color3.fromHex("#8A8F94"),
			Parent = model,
		})
		prop({
			Name = "JarLid",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.12, 0.78, 0.78),
			CFrame = cylinderAt(origin + Vector3.new(x, shelfTop + 1.06, -38.15), AXIS_Y),
			Material = Enum.Material.Metal,
			Color = Color3.fromHex("#9A8A6A"),
			Parent = model,
		})
	end
	-- A slatted crate
	decor({
		Name = "Crate",
		Size = Vector3.new(2.6, 1.6, 1.5),
		Position = origin + Vector3.new(3.2, shelfTop + 0.8, -38.1),
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromHex("#9C7448"),
		Parent = model,
	})
	for _, y in { 0.3, 1.3 } do
		prop({
			Name = "CrateBand",
			Size = Vector3.new(2.64, 0.22, 1.54),
			Position = origin + Vector3.new(3.2, shelfTop + y, -38.1),
			Material = Enum.Material.Wood,
			Color = Color3.fromHex("#6E4C30"),
			Parent = model,
		})
	end

	-- Window on the boundary with the bench to the left: the panes glow dimly
	-- and a surface light throws cool daylight into the room.
	local window = origin + Vector3.new(-17, 18.5, 0)
	local frameWood = Color3.fromHex("#4A3222")
	local panes = decor({
		Name = "WindowPanes",
		Size = Vector3.new(7, 13, 0.1),
		Position = window + Vector3.new(0, 0, -38.85),
		Material = Enum.Material.Neon,
		Color = Color3.fromHex("#EAD9B4"),
		CastShadow = false,
		Parent = model,
	})
	addLight("SurfaceLight", panes, {
		Face = Enum.NormalId.Back, -- +Z: into the room
		Brightness = 2.4,
		Range = 30,
		Angle = 80,
		Color = Color3.fromRGB(255, 238, 205),
		Shadows = false,
	})
	-- An arched top over the window: a glowing half-disc above the head,
	-- in a wooden surround, with the centre mullion running up into it.
	decor({
		Name = "WindowArch",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.1, 7, 7),
		CFrame = cylinderAt(window + Vector3.new(0, 6.5, -38.92), AXIS_Z),
		Material = Enum.Material.Neon,
		Color = Color3.fromHex("#EAD9B4"),
		CastShadow = false,
		Parent = model,
	})
	decor({
		Name = "WindowArchFrame",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.12, 8.2, 8.2),
		CFrame = cylinderAt(window + Vector3.new(0, 6.5, -38.98), AXIS_Z),
		Material = Enum.Material.Wood,
		Color = frameWood,
		CastShadow = false,
		Parent = model,
	})
	prop({
		Name = "WindowMullion",
		Size = Vector3.new(0.22, 3.2, 0.3),
		Position = window + Vector3.new(0, 8.35, -38.7),
		Material = Enum.Material.Wood,
		Color = frameWood,
		Parent = model,
	})
	decor({
		Name = "WindowSill",
		Size = Vector3.new(8.2, 0.45, 1),
		Position = window + Vector3.new(0, -6.72, -38.5),
		Material = Enum.Material.Wood,
		Color = frameWood,
		Parent = model,
	})
	decor({
		Name = "WindowHead",
		Size = Vector3.new(8, 0.5, 0.5),
		Position = window + Vector3.new(0, 6.75, -38.75),
		Material = Enum.Material.Wood,
		Color = frameWood,
		Parent = model,
	})
	for _, sx in { -1, 1 } do
		decor({
			Name = "WindowJamb",
			Size = Vector3.new(0.5, 13.5, 0.5),
			Position = window + Vector3.new(sx * 3.75, 0, -38.75),
			Material = Enum.Material.Wood,
			Color = frameWood,
			Parent = model,
		})
	end
	prop({
		Name = "WindowMullion",
		Size = Vector3.new(0.22, 13, 0.3),
		Position = window + Vector3.new(0, 0, -38.7),
		Material = Enum.Material.Wood,
		Color = frameWood,
		Parent = model,
	})
	for _, dy in { -2.3, 2.3 } do
		prop({
			Name = "WindowMullion",
			Size = Vector3.new(7, 0.22, 0.3),
			Position = window + Vector3.new(0, dy, -38.7),
			Material = Enum.Material.Wood,
			Color = frameWood,
			Parent = model,
		})
	end
end

-- The cozy-forge dressing the camera sees past the bench (the depth of field
-- blurs it): timber posts, hanging lanterns, barrels and crates by the back
-- wall, and a glowing hearth. Kept within 17 studs either side.
local LANTERN_GLOW = Color3.fromHex("#FFB868")
local IRON = Color3.fromHex("#2B2522")
local TIMBER = Color3.fromHex("#4A3222")

local function lantern(model: Model, at: Vector3, beamY: number)
	prop({
		Name = "LanternChain",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(beamY - at.Y - 0.9, 0.12, 0.12),
		CFrame = cylinderAt(Vector3.new(at.X, (beamY + at.Y + 0.9) / 2, at.Z), AXIS_Y),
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
		Brightness = 1.4,
		Range = 14,
		Color = Color3.fromRGB(255, 176, 96),
		Shadows = false,
	})
end

local function barrel(model: Model, at: Vector3)
	decor({
		Name = "Barrel",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(4, 3, 3),
		CFrame = cylinderAt(at + Vector3.new(0, 2, 0), AXIS_Y),
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromHex("#7A4E2C"),
		Parent = model,
	})
	for _, y in { 0.6, 2, 3.4 } do
		prop({
			Name = "BarrelHoop",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.28, 3.12, 3.12),
			CFrame = cylinderAt(at + Vector3.new(0, y, 0), AXIS_Y),
			Material = Enum.Material.Metal,
			Color = IRON,
			Parent = model,
		})
	end
end

local function crate(model: Model, at: Vector3, size: number, turn: number)
	local cf = CFrame.new(at + Vector3.new(0, size / 2, 0)) * CFrame.Angles(0, math.rad(turn), 0)
	decor({
		Name = "Crate",
		Size = Vector3.new(size, size, size),
		CFrame = cf,
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromHex("#A07548"),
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
			Color = Color3.fromHex("#5E3F24"),
			Parent = model,
		})
	end
	prop({
		Name = "CrateBatten",
		Size = Vector3.new(0.3, size * 1.36, 0.1),
		CFrame = cf * CFrame.new(0, 0, size / 2 + 0.03) * CFrame.Angles(0, 0, math.rad(45)),
		Material = Enum.Material.Wood,
		Color = Color3.fromHex("#5E3F24"),
		Parent = model,
	})
end

local function buildCozy(model: Model, origin: Vector3)
	-- Timber posts at the bay's edges (shared with the next bay, which builds
	-- the same post in the same place), with knee braces up to the beam.
	for _, side in { -1, 1 } do
		decor({
			Name = "Post",
			Size = Vector3.new(1.6, 40, 1.6),
			Position = origin + Vector3.new(side * 17, 20, -14),
			Material = Enum.Material.Wood,
			Color = TIMBER,
			Parent = model,
		})
		decor({
			Name = "PostBrace",
			Size = Vector3.new(0.9, 7, 0.9),
			CFrame = CFrame.new(origin + Vector3.new(side * 14.6, 21.4, -14))
				* CFrame.Angles(0, 0, math.rad(side * 45)),
			Material = Enum.Material.Wood,
			Color = TIMBER,
			Parent = model,
		})
	end

	-- Two lanterns hanging from the beam (see buildWorld)
	lantern(model, origin + Vector3.new(-9.5, 18.6, -14), BEAM_Y)
	lantern(model, origin + Vector3.new(9.5, 17.8, -14), BEAM_Y)

	-- Barrels and crates by the back wall
	barrel(model, origin + Vector3.new(-12.2, 0, -35.5))
	barrel(model, origin + Vector3.new(-9.2, 0, -36.2))
	crate(model, origin + Vector3.new(11.5, 0, -35.4), 3.2, 8)
	crate(model, origin + Vector3.new(14.4, 0, -36), 2.6, -6)
	crate(model, origin + Vector3.new(12.2, 3.2, -35.6), 2.4, 20)

	-- The hearth: a brick forge with glowing coals and a hood, throwing a
	-- warm orange light across the back of the bay.
	local hearth = origin + Vector3.new(-12, 0, -24)
	decor({
		Name = "Hearth",
		Size = Vector3.new(5.2, 3.6, 4),
		Position = hearth + Vector3.new(0, 1.8, 0),
		Material = Enum.Material.Brick,
		Color = Color3.fromHex("#6E3B2E"),
		Parent = model,
	})
	local coals = prop({
		Name = "Coals",
		Size = Vector3.new(3.8, 0.4, 2.8),
		Position = hearth + Vector3.new(0, 3.75, 0),
		Material = Enum.Material.Neon,
		Color = Color3.fromHex("#FF6A1E"),
		Parent = model,
	})
	addLight("PointLight", coals, {
		Brightness = 2.2,
		Range = 18,
		Color = Color3.fromRGB(255, 122, 48),
		Shadows = false,
	})
	local fire = Instance.new("Fire")
	fire.Size = 3
	fire.Heat = 6
	fire.Color = Color3.fromHex("#FF8A2A")
	fire.SecondaryColor = Color3.fromHex("#FFD36A")
	fire.Parent = coals
	decor({
		Name = "HearthHood",
		Size = Vector3.new(4.6, 2.4, 3.6),
		Position = hearth + Vector3.new(0, 8.4, 0),
		Material = Enum.Material.Metal,
		Color = Color3.fromHex("#3A302A"),
		Parent = model,
	})
	decor({
		Name = "HearthFlue",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(40, 1.4, 1.4),
		CFrame = cylinderAt(hearth + Vector3.new(0, 29.6, 0), AXIS_Y),
		Material = Enum.Material.Metal,
		Color = Color3.fromHex("#3A302A"),
		Parent = model,
	})
	-- An anvil on a stump beside it
	decor({
		Name = "Stump",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(2.4, 2.4, 2.4),
		CFrame = cylinderAt(hearth + Vector3.new(4.8, 1.2, 1.5), AXIS_Y),
		Material = Enum.Material.Wood,
		Color = Color3.fromHex("#6B4A2E"),
		Parent = model,
	})
	decor({
		Name = "Anvil",
		Size = Vector3.new(2.8, 0.9, 1.1),
		Position = hearth + Vector3.new(4.8, 3.15, 1.5),
		Material = Enum.Material.Metal,
		Color = Color3.fromHex("#3C3C40"),
		Parent = model,
	})
	prop({
		Name = "AnvilWaist",
		Size = Vector3.new(1.4, 0.7, 0.8),
		Position = hearth + Vector3.new(4.8, 2.4, 1.5),
		Material = Enum.Material.Metal,
		Color = Color3.fromHex("#34343A"),
		Parent = model,
	})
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
		Brightness = 7,
		Range = 30,
		Angle = 64,
		Color = Color3.fromRGB(255, 214, 170),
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
		Brightness = 1.3,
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
		Brightness = 0.55,
		Range = 44,
		Color = Color3.fromRGB(255, 232, 205),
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

local function freeStation(): Model
	for _, station in stations do
		if station:GetAttribute("Owner") == 0 then
			return station
		end
	end
	return buildStation(#stations + 1)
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
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
end

function Stations.start()
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
end

return Stations
