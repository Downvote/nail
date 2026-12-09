--!strict
-- Dust in the workshop air, kept faint. Motes drift through the light: warm
-- ones over the bench and round the table lamps, cool ones in the daylight
-- from the back windows. Slow clouds of haze hang between the bench and the
-- back of the room, and every light back there blooms into a soft
-- out-of-focus disc. Every mote sets off its own way, and each layer is split
-- into a few eddies that curl slowly in different directions, so the air
-- never drifts all one way.
--
-- Client only, and built only around your own bench (the others are off
-- screen), so it follows you to another bench.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local SPARKLE = "rbxasset://textures/particles/sparkles_main.dds"

type Layer = {
	name: string,
	offset: Vector3, -- centre of the box it fills, from the nail point
	size: Vector3,
	texture: string,
	color: Color3,
	particleSize: number,
	sizeJitter: number, -- each particle's size varies by up to this
	opacity: number, -- at full strength, between fading in and out
	rate: number,
	lifetime: NumberRange,
	speed: NumberRange,
	glow: number, -- LightEmission
	lit: number, -- LightInfluence
	drag: number,
	spin: number, -- most degrees a second a particle turns
	eddies: number, -- emitters the layer is split into, each curling its own way
	swirl: number, -- how hard each eddy pushes (studs/s^2)
}

local LAYERS: { Layer } = {
	-- in focus, catching the lamp over the bench
	{
		name = "BenchMotes",
		offset = Vector3.new(0, 3.5, -1),
		size = Vector3.new(22, 8, 9),
		texture = SPARKLE,
		color = Color3.fromHex("#FFE2B8"),
		particleSize = 0.07,
		sizeJitter = 0.025,
		opacity = 0.3,
		rate = 4,
		lifetime = NumberRange.new(7, 11),
		speed = NumberRange.new(0.15, 0.5),
		glow = 0.5,
		lit = 0,
		drag = 0.1,
		spin = 0,
		eddies = 3,
		swirl = 0.07,
	},
	-- round the two table lamps at the back
	{
		name = "LampMotesLeft",
		offset = Vector3.new(-5.6, 0.5, -21.4),
		size = Vector3.new(7, 6, 6),
		texture = SPARKLE,
		color = Color3.fromHex("#FFC27A"),
		particleSize = 0.12,
		sizeJitter = 0.04,
		opacity = 0.3,
		rate = 2,
		lifetime = NumberRange.new(6, 9),
		speed = NumberRange.new(0.15, 0.45),
		glow = 0.5,
		lit = 0,
		drag = 0.1,
		spin = 0,
		eddies = 3,
		swirl = 0.06,
	},
	{
		name = "LampMotesRight",
		offset = Vector3.new(5.2, 0.5, -20.4),
		size = Vector3.new(7, 6, 6),
		texture = SPARKLE,
		color = Color3.fromHex("#FFC27A"),
		particleSize = 0.12,
		sizeJitter = 0.04,
		opacity = 0.3,
		rate = 2,
		lifetime = NumberRange.new(6, 9),
		speed = NumberRange.new(0.15, 0.45),
		glow = 0.5,
		lit = 0,
		drag = 0.1,
		spin = 0,
		eddies = 3,
		swirl = 0.06,
	},
	-- in the daylight falling in from the back windows (out of focus, so a
	-- little larger: they read as soft glints)
	{
		name = "WindowMotes",
		offset = Vector3.new(-2, 5, -28),
		size = Vector3.new(26, 16, 18),
		texture = SPARKLE,
		color = Color3.fromHex("#D6E0FF"),
		particleSize = 0.14,
		sizeJitter = 0.05,
		opacity = 0.25,
		rate = 6,
		lifetime = NumberRange.new(9, 14),
		speed = NumberRange.new(0.15, 0.5),
		glow = 0.5,
		lit = 0,
		drag = 0.1,
		spin = 0,
		eddies = 3,
		swirl = 0.08,
	},
	-- a veil of haze between the bench and the back of the room, washing the
	-- background out the way a long lens does
	{
		name = "HazeVeil",
		offset = Vector3.new(0, 3, -13),
		size = Vector3.new(40, 7, 8),
		texture = SMOKE,
		color = Color3.fromHex("#B8AEE2"),
		particleSize = 9,
		sizeJitter = 2,
		opacity = 0.07,
		rate = 1.4,
		lifetime = NumberRange.new(14, 20),
		speed = NumberRange.new(0.15, 0.4),
		glow = 0.35,
		lit = 0.4,
		drag = 0.05,
		spin = 4,
		eddies = 2,
		swirl = 0.03,
	},
	-- soft, round clouds of haze, kept clear of the floor
	{
		name = "Haze",
		offset = Vector3.new(-2, 4, -25),
		size = Vector3.new(34, 6, 14),
		texture = SMOKE,
		color = Color3.fromHex("#B4A8E0"),
		particleSize = 10,
		sizeJitter = 2.5,
		opacity = 0.12,
		rate = 1.6,
		lifetime = NumberRange.new(14, 20),
		speed = NumberRange.new(0.2, 0.5),
		glow = 0.4,
		lit = 0.4,
		drag = 0.05,
		spin = 5,
		eddies = 2,
		swirl = 0.03,
	},
}

-- Out-of-focus lights. A long lens turns every small light behind the subject
-- into a big soft glow; the engine's depth of field only smears them, so each
-- lamp, lantern and hearth at the back of the room gets one, drawn with a
-- radial gradient: an even middle that melts away toward the edge. Each glow
-- sits a little in front of its light (toward the bench camera), so the table
-- or wall it stands on doesn't cut it in half.
type Bokeh = {
	size: number, -- studs across
	color: Color3,
	clear: number, -- transparency in the middle
	brightness: number,
}

local BOKEH: { [string]: Bokeh } = {
	LampGlass = { size = 2.4, color = Color3.fromHex("#FFB765"), clear = 0.45, brightness = 2.2 },
	LanternGlass = { size = 2.2, color = Color3.fromHex("#FFA968"), clear = 0.5, brightness = 2 },
	ForgeFire = { size = 2.8, color = Color3.fromHex("#FF8A3D"), clear = 0.55, brightness = 1.8 },
}
local BOKEH_REACH = 50 -- studs either side of your bench
local BOKEH_PULL = 2.5 -- studs each glow is drawn toward the camera
local BENCH_EYE = Vector3.new(0, 6.15, 17.2) -- the run camera, from the nail point

local function discFade(clear: number): NumberSequence
	return NumberSequence.new({
		NumberSequenceKeypoint.new(0, clear),
		NumberSequenceKeypoint.new(0.4, clear + (1 - clear) * 0.08),
		NumberSequenceKeypoint.new(0.75, clear + (1 - clear) * 0.55),
		NumberSequenceKeypoint.new(1, 1),
	})
end

local function bokehDisc(anchor: BasePart, at: Vector3, style: Bokeh)
	local gui = Instance.new("BillboardGui")
	gui.Name = "Bokeh"
	gui.Size = UDim2.fromScale(style.size, style.size)
	gui.StudsOffsetWorldSpace = at - anchor.Position
	gui.LightInfluence = 0
	gui.Brightness = style.brightness
	gui.AlwaysOnTop = false
	gui.ClipsDescendants = false
	local disc = Instance.new("Frame")
	disc.Size = UDim2.fromScale(1, 1)
	disc.BorderSizePixel = 0
	disc.BackgroundColor3 = style.color
	disc.Parent = gui
	local gradient = Instance.new("UIGradient")
	gradient.Type = Enum.GradientType.Radial
	gradient.Transparency = discFade(style.clear)
	gradient.Parent = disc
	gui.Parent = anchor
end

local function buildBokeh(parent: Folder, origin: Vector3)
	local stations = Workspace:FindFirstChild("Stations")
	if not stations then
		return
	end
	local anchor = Instance.new("Part")
	anchor.Name = "Bokeh"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.CFrame = CFrame.new(origin)
	local eye = origin + BENCH_EYE
	for _, part in stations:GetDescendants() do
		local style = BOKEH[part.Name]
		if not style or not part:IsA("BasePart") then
			continue
		end
		local centre = part.Position
		local offset = centre - origin
		-- only lights behind the bench, near enough to be on screen
		if math.abs(offset.X) > BOKEH_REACH or offset.Z > -4 then
			continue
		end
		bokehDisc(anchor, centre + (eye - centre).Unit * BOKEH_PULL, style)
	end
	anchor.Parent = parent
end

-- An eddy: its push turns round and round (some clockwise, some not) and bobs
-- up and down, each at its own pace.
type Live = {
	emitter: ParticleEmitter,
	swirl: number,
	turn: number, -- radians per second the push turns through
	bob: number, -- radians per second of the up-and-down
	phase: number,
}

local Ambience = {}

local localPlayer = Players.LocalPlayer
local folder: Folder? = nil
local live: { Live } = {}
local buildToken = 0

local function buildLayer(parent: Folder, origin: Vector3, layer: Layer): ParticleEmitter
	local box = Instance.new("Part")
	box.Name = layer.name
	box.Anchored = true
	box.CanCollide = false
	box.CanQuery = false
	box.CanTouch = false
	box.CastShadow = false
	box.Transparency = 1
	box.Size = layer.size
	box.CFrame = CFrame.new(origin + layer.offset)

	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = layer.texture
	emitter.Shape = Enum.ParticleEmitterShape.Box
	emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	emitter.EmissionDirection = Enum.NormalId.Top
	emitter.SpreadAngle = Vector2.new(180, 180) -- any way at all
	emitter.Color = ColorSequence.new(layer.color)
	emitter.LightEmission = layer.glow
	emitter.LightInfluence = layer.lit
	emitter.Rate = layer.rate / layer.eddies
	emitter.Lifetime = layer.lifetime
	emitter.Speed = layer.speed
	emitter.Drag = layer.drag
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.RotSpeed = NumberRange.new(-layer.spin, layer.spin)
	local size, jitter = layer.particleSize, layer.sizeJitter
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, size, jitter),
		NumberSequenceKeypoint.new(1, size, jitter),
	})
	-- fade in, hold, fade out; motes vary a little in brightness, as if some
	-- were catching more light than others
	local clear = 1 - layer.opacity
	local vary = math.min(clear, layer.opacity) * 0.5
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.25, clear, vary),
		NumberSequenceKeypoint.new(0.75, clear, vary),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Parent = box
	box.Parent = parent
	return emitter
end

local function clear()
	if folder then
		folder:Destroy()
		folder = nil
	end
	table.clear(live)
end

local function build(origin: Vector3)
	clear()
	local newFolder = Instance.new("Folder")
	newFolder.Name = "Ambience"
	newFolder.Parent = Workspace
	folder = newFolder
	buildBokeh(newFolder, origin)
	local rng = Random.new()
	for _, layer in LAYERS do
		local lifetime = layer.lifetime
		-- start with the air already full rather than filling up over seconds
		local count = math.floor(layer.rate / layer.eddies * (lifetime.Min + lifetime.Max) / 2)
		for i = 1, layer.eddies do
			local emitter = buildLayer(newFolder, origin, layer)
			local direction = if i % 2 == 0 then -1 else 1
			table.insert(live, {
				emitter = emitter,
				swirl = layer.swirl,
				turn = direction * rng:NextNumber(0.15, 0.4),
				bob = rng:NextNumber(0.2, 0.45),
				phase = rng:NextNumber(0, 2 * math.pi),
			})
			task.defer(function()
				if emitter.Parent then
					emitter:Emit(count)
				end
			end)
		end
	end
end

local function rebuild()
	buildToken += 1
	local token = buildToken
	clear()
	local name = localPlayer:GetAttribute("Station")
	if typeof(name) ~= "string" then
		return
	end
	task.spawn(function()
		-- the whole hall has to be here before its lights can be found
		if not game:IsLoaded() then
			game.Loaded:Wait()
		end
		local stations = Workspace:WaitForChild("Stations", 30)
		local station = if stations then stations:WaitForChild(name, 30) else nil
		local nailPoint = if station then station:WaitForChild("NailPoint", 30) else nil
		if token ~= buildToken or not nailPoint or not nailPoint:IsA("BasePart") then
			return
		end
		build(nailPoint.Position)
	end)
end

function Ambience.start()
	localPlayer:GetAttributeChangedSignal("Station"):Connect(rebuild)
	rebuild()

	-- Each eddy's push turns slowly round, so its motes curl one way while the
	-- next eddy's curl another.
	RunService.Heartbeat:Connect(function()
		if #live == 0 then
			return
		end
		local t = os.clock()
		for _, item in live do
			local angle = item.phase + t * item.turn
			item.emitter.Acceleration = Vector3.new(
				math.cos(angle) * item.swirl,
				math.sin(item.phase + t * item.bob) * item.swirl * 0.5,
				math.sin(angle) * item.swirl
			)
		end
	end)
end

return Ambience
