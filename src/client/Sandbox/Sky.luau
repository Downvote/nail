--!strict
-- The sky over the plots: a clear afternoon, unless the plot you are on
-- has a Sky Dial (sunrise, noon, sunset, night) or a Weather Machine
-- (rain, snow, petals). Each player sees the sky of the plot they stand
-- on. Going back to the bench puts its own light back.
--
-- Rain and the rest are a small pool of parts falling round the camera,
-- over the plot only, and stop at whatever they land on.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Rules = require(Shared.SandboxRules)
local Client = script.Parent.Parent
local LowGraphics = require(Client.Controllers.LowGraphics)
local World = require(script.Parent.World)

local Sky = {}

local touchOnly = UserInputService.TouchEnabled and not UserInputService.MouseEnabled

type Look = {
	clock: number,
	sun: number, -- of the slider's brightness
	outdoor: Color3, -- what the slider's outdoor ambient is multiplied by
	ambient: Color3,
	air: Color3,
	decay: Color3,
	density: number,
	haze: number,
}

-- the place's own light (default.project.json), as this module first loads
local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
local HOME = {
	clock = Lighting.ClockTime,
	ambient = Lighting.Ambient,
	air = if atmosphere then atmosphere.Color else Color3.new(1, 1, 1),
	decay = if atmosphere then atmosphere.Decay else Color3.new(1, 1, 1),
	density = if atmosphere then atmosphere.Density else 0,
	haze = if atmosphere then atmosphere.Haze else 0,
}

local WHITE = Color3.new(1, 1, 1)
-- @dial's states, noon being what a plot without one has
local LOOKS: { Look } = {
	{ -- sunrise
		clock = 6.6,
		sun = 0.75,
		outdoor = Color3.fromRGB(255, 214, 205),
		ambient = Color3.fromRGB(78, 62, 78),
		air = Color3.fromRGB(255, 200, 168),
		decay = Color3.fromRGB(214, 128, 140),
		density = 0.3,
		haze = 1.4,
	},
	{ -- noon
		clock = 14,
		sun = 0.9,
		outdoor = WHITE,
		ambient = HOME.ambient,
		air = Color3.fromRGB(199, 214, 235),
		decay = Color3.fromRGB(120, 150, 210),
		density = 0.28,
		haze = 0.6,
	},
	{ -- sunset
		clock = 17.6,
		sun = 0.8,
		outdoor = Color3.fromRGB(255, 190, 170),
		ambient = Color3.fromRGB(84, 58, 70),
		air = Color3.fromRGB(255, 170, 120),
		decay = Color3.fromRGB(190, 84, 104),
		density = 0.32,
		haze = 1.8,
	},
	{ -- night
		clock = 0,
		sun = 0.3,
		outdoor = Color3.fromRGB(92, 104, 158),
		ambient = Color3.fromRGB(34, 36, 60),
		air = Color3.fromRGB(70, 84, 130),
		decay = Color3.fromRGB(26, 30, 60),
		density = 0.24,
		haze = 0.2,
	},
}
local GREY = Color3.fromRGB(150, 156, 170)
local EASE = 1.6 -- how fast one sky turns into another

local now: Look? = nil
local site: World.Site? = nil
local sinceLook = math.huge

-- Its state on the plot under you; the first by cell when there are several.
local function stateOf(id: string, none: number): number
	local on = site
	if not on then
		return none
	end
	local first: number? = nil
	for home in World.things(on, id) do
		if not first or home < first then
			first = home
		end
	end
	local cell = if first then on.plot.cells[first] else nil
	return if cell then cell.var else none
end

---------------------------------------------------------------------------
-- What falls
---------------------------------------------------------------------------
type Fall = {
	size: Vector3,
	color: Color3,
	clear: number,
	speed: number,
	sway: number,
	turns: boolean,
}
local FALLS: { [number]: Fall } = {
	[0] = {
		size = Vector3.new(0.07, 2.4, 0.07),
		color = Color3.fromHex("#BFD9F2"),
		clear = 0.45,
		speed = 95,
		sway = 0,
		turns = false,
	},
	[1] = {
		size = Vector3.one * 0.26,
		color = Color3.fromHex("#FFFFFF"),
		clear = 0.05,
		speed = 9,
		sway = 1.1,
		turns = true,
	},
	[2] = {
		size = Vector3.new(0.42, 0.05, 0.3),
		color = Color3.fromHex("#F7A8C8"),
		clear = 0,
		speed = 7,
		sway = 1.8,
		turns = true,
	},
}
local DROPS = if touchOnly then 70 else 150
local ROUND = 60 -- studs from the camera they fall within
local OVER = 42 -- studs over it they start

type Drop = { part: Part, x: number, y: number, z: number, floor: number, seed: number }
local drops: { Drop } = {}
local parts: { BasePart } = {}
local frames: { CFrame } = {}
local falling: number? = nil
local folder: Folder
local random = Random.new()

local function dropAt(drop: Drop, eye: Vector3, on: World.Site, anywhere: boolean)
	local half = on.plot.side * Rules.CELL / 2
	local function pick(middle: number, about: number): number
		local low = math.max(middle - half, about - ROUND)
		local high = math.min(middle + half, about + ROUND)
		return if high > low then random:NextNumber(low, high) else middle
	end
	drop.x = pick(on.centre.X, eye.X)
	drop.z = pick(on.centre.Z, eye.Z)
	local top = eye.Y + OVER
	local hit = World.raycast(Vector3.new(drop.x, top, drop.z), Vector3.new(0, -OVER * 3, 0))
	drop.floor = if hit then hit.Position.Y else eye.Y - OVER
	drop.y = if anywhere then random:NextNumber(math.min(drop.floor, top), top) else top
end

local function stopFall()
	if falling then
		falling = nil
		folder:ClearAllChildren()
		table.clear(drops)
		table.clear(parts)
		table.clear(frames)
	end
end

local function startFall(kind: number, eye: Vector3, on: World.Site)
	stopFall()
	falling = kind
	local fall = FALLS[kind]
	for i = 1, DROPS do
		local part = Instance.new("Part")
		part.Name = "Drop"
		part.Size = fall.size
		part.Color = fall.color
		part.Transparency = fall.clear
		part.Material = Enum.Material.SmoothPlastic
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Parent = folder
		local drop = { part = part, x = 0, y = 0, z = 0, floor = 0, seed = random:NextNumber(0, 6) }
		dropAt(drop, eye, on, true)
		drops[i] = drop
		parts[i] = part
	end
end

local function tendFall(dt: number, eye: Vector3)
	local on = site
	local kind = stateOf("@weather", 3)
	if not on or not FALLS[kind] then
		stopFall()
		return
	end
	if falling ~= kind then
		startFall(kind, eye, on)
	end
	local fall = FALLS[kind]
	local t = os.clock()
	for i, drop in drops do
		drop.y -= fall.speed * dt
		if drop.y < drop.floor then
			dropAt(drop, eye, on, false)
		end
		local at = Vector3.new(
			drop.x + fall.sway * math.sin(t * 1.3 + drop.seed),
			drop.y,
			drop.z + fall.sway * math.cos(t * 1.1 + drop.seed * 2)
		)
		frames[i] = if fall.turns
			then CFrame.new(at) * CFrame.Angles(t + drop.seed, drop.seed, t * 0.7)
			else CFrame.new(at)
	end
	Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
end

---------------------------------------------------------------------------
-- The light
---------------------------------------------------------------------------
local function mixed(a: Look, b: Look, k: number): Look
	-- the short way round the clock
	local hours = (b.clock - a.clock + 12) % 24 - 12
	return {
		clock = (a.clock + hours * k) % 24,
		sun = a.sun + (b.sun - a.sun) * k,
		outdoor = a.outdoor:Lerp(b.outdoor, k),
		ambient = a.ambient:Lerp(b.ambient, k),
		air = a.air:Lerp(b.air, k),
		decay = a.decay:Lerp(b.decay, k),
		density = a.density + (b.density - a.density) * k,
		haze = a.haze + (b.haze - a.haze) * k,
	}
end

local function wanted(): Look
	local look = LOOKS[stateOf("@dial", 1) % #LOOKS + 1]
	local weather = stateOf("@weather", 3)
	if weather == 0 or weather == 1 then
		-- overcast
		look = table.clone(look)
		look.sun *= 0.55
		look.air = look.air:Lerp(GREY, 0.6)
		look.density += 0.1
		look.haze += 1.2
	end
	return look
end

local function show(look: Look)
	local sun, outdoor = LowGraphics.light(0.4)
	Lighting.ClockTime = look.clock
	Lighting.Brightness = sun * look.sun
	Lighting.OutdoorAmbient = Color3.new(
		outdoor.R * look.outdoor.R,
		outdoor.G * look.outdoor.G,
		outdoor.B * look.outdoor.B
	)
	Lighting.Ambient = look.ambient
	if atmosphere then
		atmosphere.Color = look.air
		atmosphere.Decay = look.decay
		atmosphere.Density = look.density
		atmosphere.Haze = look.haze
	end
end

-- Each frame while on the field.
function Sky.step(dt: number)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local eye = camera.CFrame.Position
	sinceLook += dt
	if sinceLook > 0.4 then
		sinceLook = 0
		site = World.at(eye, Rules.CELL * 3)
	end
	local want = wanted()
	now = if now then mixed(now, want, 1 - math.exp(-EASE * dt)) else want
	show(now :: Look)
	tendFall(dt, eye)
end

-- Back to the light the place has. Runs before the bench's own light goes
-- back on (State.PlaceChanged fires before OutsideChanged).
function Sky.stop()
	if not now then
		return
	end
	now = nil
	site = nil
	sinceLook = math.huge
	stopFall()
	Lighting.ClockTime = HOME.clock
	Lighting.Ambient = HOME.ambient
	Lighting.Brightness, Lighting.OutdoorAmbient = LowGraphics.light()
	if atmosphere then
		atmosphere.Color = HOME.air
		atmosphere.Decay = HOME.decay
		atmosphere.Density = HOME.density
		atmosphere.Haze = HOME.haze
	end
end

function Sky.init()
	folder = Instance.new("Folder")
	folder.Name = "SandboxWeather"
	folder.Parent = Workspace
end

return Sky
