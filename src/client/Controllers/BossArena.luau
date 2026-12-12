--!strict
-- The courtyard while you fight a boss (Shared.BossArena): the dragon's
-- fire, the serpent's pink mist, the golem's dust and so on, built round
-- your own bench only (the boss controller calls in for your station).
--   begin   the boss lands: the arena comes in over BossArena.RISE
--   fight   it grows as the nails go in (the station's "Depth"), each layer
--           joining from its own point, the lights flicker and the colour
--           grade and haze lean the boss's way
--   flare   its signature move throws out a burst and swells it all
--   pulse   a landing, slam or strike throws out a smaller burst
--   finish  beaten (a last burst) or gone: it dies away over BossArena.FADE,
--           and its parts go once the last particles have
--
-- Particle textures are the painted ones in Shared.ArenaTexture, or
-- built-in stand-ins until they are uploaded. Every particle faces the
-- camera: soft dots and flames, never streaks.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Arenas = require(Shared.BossArena)
local ArenaTexture = require(Shared.ArenaTexture)

type Layer = Arenas.Layer
type Arena = Arenas.Arena

local FALLBACK: { [string]: string } = {
	flame = "rbxasset://textures/particles/fire_main.dds",
	puff = "rbxasset://textures/particles/smoke_main.dds",
	mist = "rbxasset://textures/particles/smoke_main.dds",
	dot = "rbxasset://textures/particles/sparkles_main.dds",
	shard = "rbxasset://textures/particles/sparkles_main.dds",
	leaf = "rbxasset://textures/particles/smoke_main.dds",
	flake = "rbxasset://textures/particles/smoke_main.dds",
	pebble = "rbxasset://textures/particles/smoke_main.dds",
}
local LAYOUT = {
	["2x2"] = Enum.ParticleFlipbookLayout.Grid2x2,
	["4x4"] = Enum.ParticleFlipbookLayout.Grid4x4,
}
local SETTLE = 0.5 -- seconds the strength takes to follow the fight
local WHITE = Color3.new(1, 1, 1)

-- An eddy: one of a layer's emitters, its push turning slowly round.
type Eddy = {
	emitter: ParticleEmitter,
	rate: number, -- its share of the layer's rate
	turn: number,
	bob: number,
	phase: number,
}
type Live = { layer: Layer, eddies: { Eddy }, share: number }
type Glow = { light: PointLight, phase: number, brightness: number, flicker: number }
type State = {
	arena: Arena,
	station: Model,
	folder: Folder,
	layers: { Live },
	glows: { Glow },
	start: number,
	flareStart: number,
	strength: number,
	endStart: number?,
	endFrom: number,
	goneAt: number,
	tint: Color3,
	haze: Color3,
}

local BossArena = {}

local current: State? = nil
local fading: { State } = {}
local grade: ColorCorrectionEffect
local atmosphere: Atmosphere? = nil
local savedHaze: { color: Color3, decay: Color3 }? = nil

local function sequence(values: { number }, jitter: number): NumberSequence
	local keys = {}
	for i, value in values do
		local t = if #values == 1 then 0 else (i - 1) / (#values - 1)
		table.insert(keys, NumberSequenceKeypoint.new(t, value, jitter))
	end
	if #values == 1 then
		table.insert(keys, NumberSequenceKeypoint.new(1, values[1], jitter))
	end
	return NumberSequence.new(keys)
end

local function colours(hexes: { string }): ColorSequence
	if #hexes == 1 then
		return ColorSequence.new(Color3.fromHex(hexes[1]))
	end
	local keys = {}
	for i, hex in hexes do
		table.insert(keys, ColorSequenceKeypoint.new((i - 1) / (#hexes - 1), Color3.fromHex(hex)))
	end
	return ColorSequence.new(keys)
end

-- Fade in, hold, fade out; fireflies blink on and off as they go.
local function transparency(layer: Layer): NumberSequence
	local clear = 1 - layer.opacity
	if layer.blink then
		local keys = { NumberSequenceKeypoint.new(0, 1) }
		local beats = { 0.08, 0.2, 0.3, 0.45, 0.55, 0.72, 0.82, 0.94 }
		for i, t in beats do
			table.insert(keys, NumberSequenceKeypoint.new(t, if i % 2 == 1 then clear else 1))
		end
		table.insert(keys, NumberSequenceKeypoint.new(1, 1))
		return NumberSequence.new(keys)
	end
	local fadeIn = math.max(layer.fadeIn, 0.01)
	local fadeOut = math.max(layer.fadeOut, 0.01)
	return NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(fadeIn, clear),
		NumberSequenceKeypoint.new(1 - fadeOut, clear),
		NumberSequenceKeypoint.new(1, 1),
	})
end

local function anchor(parent: Instance, name: string, size: Vector3, at: Vector3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = size
	part.CFrame = CFrame.new(at)
	part.Parent = parent
	return part
end

local function emitter(layer: Layer, parent: Part): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	local painted = ArenaTexture[layer.texture]
	e.Texture = painted or FALLBACK[layer.texture]
	local layout = LAYOUT[Arenas.TEXTURES[layer.texture]]
	if painted and layout and layer.fps then
		e.FlipbookLayout = layout
		e.FlipbookMode = Enum.ParticleFlipbookMode.Loop
		e.FlipbookFramerate = NumberRange.new(layer.fps[1], layer.fps[2])
		e.FlipbookStartRandom = true
	end
	e.Shape = Enum.ParticleEmitterShape.Box
	e.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	if layer.direction == "down" then
		e.EmissionDirection = Enum.NormalId.Bottom
	else
		e.EmissionDirection = Enum.NormalId.Top
	end
	local spread = if layer.direction == "any" then 180 else layer.spread
	e.SpreadAngle = Vector2.new(spread, spread)
	e.Color = colours(layer.colors)
	e.Size = sequence(layer.sizes, layer.sizeJitter)
	e.Transparency = transparency(layer)
	e.LightEmission = layer.glow
	e.LightInfluence = layer.lit
	e.Brightness = layer.brightness
	e.Lifetime = NumberRange.new(layer.lifetime[1], layer.lifetime[2])
	e.Speed = NumberRange.new(layer.speed[1], layer.speed[2])
	e.Acceleration = layer.acceleration
	e.Drag = layer.drag
	e.Rotation = NumberRange.new(0, 360)
	e.RotSpeed = NumberRange.new(-layer.spin, layer.spin)
	e.Rate = 0
	e.Parent = parent
	return e
end

local function build(id: string, station: Model, base: Vector3): State?
	local arena = Arenas.ARENAS[id]
	if not arena then
		return nil
	end
	local folder = Instance.new("Folder")
	folder.Name = "BossArena"
	local rng = Random.new()
	local layers: { Live } = {}
	for _, layer in arena.layers do
		local box = anchor(folder, layer.name, layer.size, base + layer.offset)
		local count = if layer.swirl > 0 then 2 else 1
		local eddies: { Eddy } = {}
		for i = 1, count do
			table.insert(eddies, {
				emitter = emitter(layer, box),
				rate = layer.rate / count,
				turn = (if i % 2 == 0 then -1 else 1) * rng:NextNumber(0.2, 0.5),
				bob = rng:NextNumber(0.25, 0.5),
				phase = rng:NextNumber(0, 2 * math.pi),
			})
		end
		table.insert(layers, { layer = layer, eddies = eddies, share = 0 })
	end
	local glows: { Glow } = {}
	for i, spec in arena.lights do
		local holder = anchor(folder, `Light{i}`, Vector3.new(0.2, 0.2, 0.2), base + spec.offset)
		local light = Instance.new("PointLight")
		light.Color = Color3.fromHex(spec.color)
		light.Range = spec.range
		light.Brightness = 0
		light.Shadows = false
		light.Parent = holder
		table.insert(glows, {
			light = light,
			phase = rng:NextNumber(0, 2 * math.pi),
			brightness = spec.brightness,
			flicker = spec.flicker,
		})
	end
	folder.Parent = Workspace
	local now = os.clock()
	return {
		arena = arena,
		station = station,
		folder = folder,
		layers = layers,
		glows = glows,
		start = now,
		flareStart = -math.huge,
		strength = 0,
		endStart = nil,
		endFrom = 0,
		goneAt = math.huge,
		tint = Color3.fromHex(arena.grade.tint),
		haze = Color3.fromHex(arena.grade.haze),
	}
end

-- Throws out `share` of every layer's flare, at least a little of the
-- layers still to come.
local function burst(state: State, share: number)
	for _, live in state.layers do
		local n = live.layer.flare * share * math.max(live.share, 0.4) / #live.eddies
		local whole = math.floor(n + 0.5)
		if whole > 0 then
			for _, eddy in live.eddies do
				eddy.emitter:Emit(whole)
			end
		end
	end
end

local function finish(state: State, now: number)
	if state.endStart then
		return
	end
	state.endStart = now
	state.endFrom = state.strength
	local longest = 0
	for _, live in state.layers do
		longest = math.max(longest, live.layer.lifetime[2])
	end
	state.goneAt = now + Arenas.FADE + longest
	table.insert(fading, state)
end

-- The boss has landed round your bench: `base` is the ground under the nail.
function BossArena.begin(id: string, station: Model, base: Vector3)
	local now = os.clock()
	if current then
		finish(current, now)
		current = nil
	end
	current = build(id, station, base)
	if current and atmosphere and not savedHaze then
		savedHaze = { color = atmosphere.Color, decay = atmosphere.Decay }
	end
end

-- Its signature move.
function BossArena.flare()
	local state = current
	if state and not state.endStart then
		state.flareStart = os.clock()
		burst(state, 1)
	end
end

-- A landing, slam or strike.
function BossArena.pulse()
	local state = current
	if state and not state.endStart then
		burst(state, Arenas.PULSE)
	end
end

-- The fight is over: `won` throws out a last burst as the boss breaks apart.
function BossArena.finish(won: boolean)
	local state = current
	if not state then
		return
	end
	current = nil
	local now = os.clock()
	if won then
		state.flareStart = now
		burst(state, 1)
	end
	finish(state, now)
end

local function strengthOf(state: State, now: number, dt: number): number
	if state.endStart then
		return state.endFrom * Arenas.fade(now - state.endStart)
	end
	local depth = state.station:GetAttribute("Depth")
	local target = Arenas.strength(if typeof(depth) == "number" then depth else 0)
		* Arenas.ramp(now - state.start)
	return state.strength + (target - state.strength) * (1 - math.exp(-dt / SETTLE))
end

local function step(state: State, now: number, dt: number)
	state.strength = strengthOf(state, now, dt)
	local strong =
		math.min(1, state.strength + Arenas.FLARE_BOOST * Arenas.flare(now - state.flareStart))
	for _, live in state.layers do
		local share = Arenas.share(live.layer.from, strong)
		if math.abs(share - live.share) > 0.005 or (share == 0 and live.share ~= 0) then
			live.share = share
			for _, eddy in live.eddies do
				eddy.emitter.Rate = eddy.rate * share
			end
		end
		local swirl = live.layer.swirl
		if swirl > 0 then
			for _, eddy in live.eddies do
				local angle = eddy.phase + now * eddy.turn
				eddy.emitter.Acceleration = live.layer.acceleration
					+ Vector3.new(
						math.cos(angle) * swirl,
						math.sin(eddy.phase + now * eddy.bob) * swirl * 0.5,
						math.sin(angle) * swirl
					)
			end
		end
	end
	for _, glow in state.glows do
		local p = glow.phase
		local wave = 0.5 + 0.3 * math.sin(now * 11 + p) + 0.2 * math.sin(now * 6.3 + 2 * p)
		glow.light.Brightness = glow.brightness * strong * (1 - glow.flicker * wave)
	end
end

-- The colour grade and haze follow the newest arena (it fades as it does).
local function shade(state: State?, now: number)
	if not state then
		if not grade.Enabled and not savedHaze then
			return
		end
		grade.Enabled = false
		if atmosphere and savedHaze then
			atmosphere.Color = savedHaze.color
			atmosphere.Decay = savedHaze.decay
			savedHaze = nil
		end
		return
	end
	local g = state.arena.grade
	local k = math.clamp(state.strength + 0.2 * Arenas.flare(now - state.flareStart), 0, 1)
	grade.Enabled = true
	grade.TintColor = WHITE:Lerp(state.tint, k)
	grade.Saturation = g.saturation * k
	grade.Contrast = g.contrast * k
	grade.Brightness = g.brightness * k
	if atmosphere and savedHaze then
		local lean = g.hazeAmount * k
		atmosphere.Color = savedHaze.color:Lerp(state.haze, lean)
		atmosphere.Decay = savedHaze.decay:Lerp(state.haze, lean * 0.6)
	end
end

function BossArena.init()
	grade = Instance.new("ColorCorrectionEffect")
	grade.Name = "BossGrade"
	grade.Enabled = false
	grade.Parent = Lighting
	atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
end

function BossArena.start()
	local last = os.clock()
	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		local dt = math.min(now - last, 0.1)
		last = now
		local newest = current
		if current then
			step(current, now, dt)
		end
		for i = #fading, 1, -1 do
			local state = fading[i]
			if now >= state.goneAt then
				table.remove(fading, i)
				state.folder:Destroy()
			else
				step(state, now, dt)
				if not newest then
					newest = state
				end
			end
		end
		shade(newest, now)
	end)
end

return BossArena
