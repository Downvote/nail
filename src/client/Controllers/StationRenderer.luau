--!strict
-- Draws every bench's nail and swinging hammer locally. Other players'
-- benches render from replicated attributes; your own bench renders from the
-- predicted run so strikes feel instant.
--
-- Hammer rig: the handle comes back from the head toward the camera and off
-- to the right, to a grip point in front of the plank, as if the camera were
-- the player holding it. The hammer sways left/right; raised, it hangs out
-- toward the camera, and a strike rotates it about the grip so the head
-- chops in and down onto the nail.

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Run = require(Shared.Logic.Run)
local Materials = require(Shared.Logic.Materials)
local Bevel = require(Shared.Bevel)
local State = require(script.Parent.Parent.State)
local HammerModel = require(script.Parent.Parent.HammerModel)
local Surface = require(script.Parent.Parent.Surface)
local RunController = require(script.Parent.RunController)
local Sounds = require(script.Parent.Parent.Sounds)

type StrikeOutcome = Types.StrikeOutcome
type MaterialDef = Types.MaterialDef

local HANDLE_LENGTH = 6
local HOVER = 1.5 -- raised gap above the nail head
-- The handle comes back from the head off to the right and a little toward
-- the camera, turned this far from pointing straight at the camera, as if in
-- the player's own hand.
local HANDLE_YAW = math.rad(80)
-- Raised, the hammer is cocked back like the mockup's: the head tipped this
-- far over toward the nail, face down and to the left, the handle falling
-- away steeply to the lower right. The tip grows with the handle's lift and
-- is gone when the face lands flat (see headTilt).
local REST_PHI = math.asin(HOVER / HANDLE_LENGTH)
local REST_TILT = math.rad(34)
local TO_HEAD = Vector3.new(-math.sin(HANDLE_YAW), 0, -math.cos(HANDLE_YAW)) -- level, grip to head
local HAMMER_SIDE = Vector3.new(TO_HEAD.Z, 0, -TO_HEAD.X)
-- A short, chunky forged nail: a square shank turned corner-on to the camera,
-- a flared neck and a wide flat head. Only the look: the strike contact
-- radius is Config.NAIL_HEAD_RADIUS. The nail is drawn shorter than the logic's
-- Config.NAIL_EXPOSED (NAIL_LOOK of it) and leans further to make up for it, so
-- its head is still exactly where the logic says (see nailLean).
local NAIL_LOOK = 0.55
local SHAFT_LENGTH = Config.NAIL_EXPOSED * NAIL_LOOK + 0.5
local SHAFT_WIDTH = 0.4
local NECK_RADIUS = 0.3
local NECK_THICKNESS = 0.12
local HEAD_RADIUS = 0.47
local HEAD_THICKNESS = 0.2
local STUB = 0.3 -- what's left standing of a snapped nail
local SHANK_TURN = CFrame.Angles(math.pi / 4, 0, 0)
local NAIL_COLOR = Color3.fromHex("#8E959E")
local NAIL_SHINE = 0.15 -- bright steel: a little of the sky in it
-- The swing. The hammer lifts a touch, then drives down accelerating hard,
-- overshoots into what it hits and springs back, holds a beat and rises.
-- "Power" (0..1, how full the combo bar was) makes all of it harder: a
-- quicker, heavier swing, a deeper overshoot, more sparks, a bigger flash,
-- a shock ring and a stronger camera kick.
local DOWN_TIME = { 0.085, 0.06 } -- at power 0 and power 1
local WINDUP = { 1.0, 1.6 } -- back-ease strength: how far it lifts first
local OVERSHOOT = { 0.04, 0.085 } -- radians past the target (about 6x in studs)
local SETTLE_TIME = { 0.1, 0.15 } -- overshoot, spring back, hold
local UP_TIME = 0.24
local SPRING_RATE = 71 -- first dip of the overshoot peaks ~22 ms after impact
local SPRING_DAMP = 22
local MAX_RINGS = 4 -- shock rings alive at once per bench
local BLEND_TIME = 0.3
-- Finishing a nail: it sits flush, the block splits in half, the halves fall
-- open and fade, then the next block and nail drop in.
local FLUSH_TIME = 0.35
local SPLIT_OPEN_TIME = 0.45
local SPLIT_FADE_TIME = 0.35
local SPLIT_ANGLE = math.rad(28) -- the plank's halves kick up where it broke
local NEXT_BLOCK_DELAY = 0.45 -- after the split
local DROP_TIME = 0.35
local DROP_HEIGHT = 6
-- Training: the hammer works a practice nail by itself, a blow at a time as
-- the server ticks. Each blow drives it a step; once flush it pops out and a
-- fresh one goes in.
local TRAIN_STRENGTH = 1 + 0.4 * Config.COMBO_BONUS -- swings at 40% power
local TRAIN_RESET_DELAY = 0.5 -- after the flush blow lands

-- Impacts
local SPARK_COLORS = ColorSequence.new(Color3.fromHex("#FFF1C9"), Color3.fromHex("#FF7A1F"))
local SPARKLE = "rbxasset://textures/particles/sparkles_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local FLASH_TIME = 0.09
local MAX_CHIPS = 70 -- loose debris pieces alive at once, across all benches
local CHIP_LIFE = 1.4
-- Where the nail enters the block, every blow that drives it squeezes out a
-- spurt: a jet of grit and dust to each side, leaning out low and a little
-- toward the camera, and a few splinters that skip across the plank.
-- Smear frames: see-through copies of the head (and a fan of the handle)
-- strung back along the arc the head just swept, so a fast blow reads as a
-- streak. Each copy shows where the head was a moment earlier; copies only
-- show once they are clear of the head, so slow moves leave none.
local SMEAR_COPIES = 6
local SMEAR_SPAN = 0.05 -- seconds of the swing the streak covers
local SMEAR_FRONT = 0.3 -- transparency of the newest copy
local SMEAR_BACK = 0.85 -- and of the oldest
local SMEAR_CLEAR = 0.1 -- studs apart before a copy starts to show
local SMEAR_FULL = 0.5 -- studs apart for a copy to show fully

local SPURT_LEAN = math.rad(58) -- from straight up
local SPURT_TOWARD_CAMERA = math.rad(14)

type Visual = {
	active: boolean,
	depth: number,
	bend: number,
	swayStart: number,
	swayPeriod: number,
	swaySlowAt: number,
	pausedAt: number,
	materialIndex: number,
	snapped: boolean,
}

-- The mockup's impact star: tapered golden rays round a soft glow, behind
-- the nail head. See popStar.
type Star = {
	anchor: Part,
	gui: BillboardGui,
	holder: Frame, -- turns the whole star
	pieces: { Frame }, -- the glow and the blades, faded together
	start: number, -- os.clock() of the last pop
	across: number, -- studs, at full size
}

type Slam = {
	start: number,
	x: number, -- sway units
	fromX: number, -- where the hammer was drawn when the swing began
	fromPhi: number, -- (a quick follow-up strike starts from mid-swing)
	quality: string,
	impacted: boolean,
	isLocal: boolean,
	snapped: boolean,
	completed: boolean, -- this strike finished the nail
	training: boolean, -- a practice blow (softer sound and camera)
	power: number, -- 0..1
	downTime: number,
	windup: number,
	overshoot: number,
	settleTime: number,
}

-- A chamfered box drawn locally, matching the server's bevelled plank (see
-- Shared.Bevel): its pieces, each relative to the box's centre.
type Bevelled = { parts: { BasePart }, offsets: { CFrame } }

type SplitHalf = {
	box: Bevelled,
	side: number, -- -1 left, +1 right
	hinge: CFrame, -- bottom outer edge it falls open around
	offset: CFrame, -- the half relative to its hinge
}

type Split = {
	start: number,
	halves: { SplitHalf },
}

type Jet = {
	at: Attachment,
	grit: ParticleEmitter,
	dust: ParticleEmitter,
}

type Smear = {
	heads: { Part },
	handles: { Part },
	parts: { BasePart }, -- heads then handles, for BulkMoveTo
	cframes: { CFrame },
	headCenter: CFrame, -- the head copy in hammer space
	handleCenter: CFrame,
	shown: boolean,
}

type View = {
	station: Model,
	nailPoint: BasePart,
	folder: Folder,
	shaft: Part,
	neck: Part,
	head: Part,
	fx: Attachment, -- sparks and the flash, at the point of impact
	groundFx: Attachment, -- dust, where something meets the block
	sparks: ParticleEmitter,
	dust: ParticleEmitter,
	jets: { Jet }, -- the spurt where the nail enters the block
	flash: PointLight,
	flashAt: number,
	flashPower: number, -- peak brightness of the current flash
	rings: number, -- shock rings alive
	star: Star?, -- the impact star (built on the first clean hit)
	hammer: HammerModel.Built?,
	hammerKey: string,
	smear: Smear?,
	faceOffset: number, -- head centre to striking face
	slam: Slam?,
	lastPhi: number,
	lastSeq: number,
	-- finishing a nail: the real block hides while client halves split open
	-- and a copy of the next block drops in
	block: BasePart?,
	blockShown: boolean,
	board: BasePart?, -- the plank under the block
	base: BasePart?, -- and the wide one under that
	-- close-up detail (your own bench only; see Surface)
	blockDecor: { SurfaceGui },
	decorMaterial: number, -- the material it was drawn for (0: none)
	boardDecor: { SurfaceGui },
	baseDecor: { SurfaceGui },
	splitAt: number,
	splitMaterial: number,
	split: Split?,
	dropBlock: Bevelled?,
	lastMaterial: number,
	-- what the nail showed last frame, and what to keep showing until impact
	shownDepth: number,
	shownBend: number,
	heldDepth: number,
	heldBend: number,
	holdUntil: number,
	flushUntil: number,
	dropStart: number,
	snapShown: boolean,
	-- smooth hammer jumps when the sway is re-timed (run start, new nail, run
	-- end, server correction): the jump fades out, the motion is never delayed
	swayKey: string,
	blendOffset: number,
	blendStart: number,
	lastX: number,
	-- the hammer's pivot height follows the nail head (negative until the first frame)
	gripY: number,
	lastNow: number,
	-- training: the practice nail's depth, and when a flush one gets replaced
	lastTrainSeq: number,
	trainDepth: number,
	trainResetAt: number,
}

local StationRenderer = {}

local localPlayer = Players.LocalPlayer
local views: { [Model]: View } = {}
local visualsFolder: Folder
local liveChips = 0

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function materialEnum(name: string): Enum.Material
	local ok, item = pcall(function()
		return (Enum.Material :: any)[name]
	end)
	return if ok and item then item else Enum.Material.SmoothPlastic
end

local function visualPart(props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for key, value in props do
		(p :: any)[key] = value
	end
	return p
end

local function isMine(station: Model): boolean
	return localPlayer:GetAttribute("Station") == station.Name
end

local function attr<T>(station: Model, name: string, default: T): T
	local value = station:GetAttribute(name)
	if value == nil then
		return default
	end
	return value :: any
end

local function easeIn(x: number): number
	return x * x
end

-- Ease in with a wind-up: dips below 0 first, then accelerates hard and
-- arrives at 1 moving fast (`c` sets the dip and the final speed).
local function backIn(x: number, c: number): number
	return (c + 1) * x * x * x - c * x * x
end

local function lerp(range: { number }, t: number): number
	return range[1] + (range[2] - range[1]) * t
end

-- How hard a strike lands, 0..1, from its strength (1 + bar fill x bonus).
local function powerOf(strength: number): number
	return math.clamp((strength - 1) / Config.COMBO_BONUS, 0, 1)
end

local function smooth(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

---------------------------------------------------------------------------
-- State for a view this frame
---------------------------------------------------------------------------
local function readVisual(view: View): Visual
	local station = view.station
	local run = State.run
	if isMine(station) and run and (State.mode == "run" or State.mode == "starting") then
		return {
			active = run.active,
			depth = run.depth,
			bend = run.bend,
			swayStart = run.swayStart,
			swayPeriod = run.swayPeriod,
			swaySlowAt = run.swaySlowAt,
			pausedAt = run.pausedAt,
			materialIndex = run.materialIndex,
			snapped = not run.active and math.abs(run.bend) >= 1,
		}
	end
	if attr(station, "Training", false) then
		return {
			active = false, -- the hammer hovers over the nail between blows
			depth = view.trainDepth,
			bend = 0,
			swayStart = 0,
			swayPeriod = 2.6,
			swaySlowAt = 0,
			pausedAt = 0,
			materialIndex = view.lastMaterial,
			snapped = false,
		}
	end
	return {
		active = attr(station, "Active", false),
		depth = attr(station, "Depth", 0),
		bend = attr(station, "Bend", 0),
		swayStart = attr(station, "SwayStart", 0),
		swayPeriod = attr(station, "SwayPeriod", 2.6),
		swaySlowAt = attr(station, "SwaySlowAt", 0),
		pausedAt = attr(station, "PausedAt", 0),
		materialIndex = attr(station, "MaterialIndex", 1),
		snapped = attr(station, "Snapped", false),
	}
end

-- Hammer position (sway units) ignoring any slam in progress.
local function swayX(visual: Visual, t: number): number
	if not visual.active then
		return 0
	end
	return Run.swayOffset(visual :: any, t)
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
-- The smear copies for `built`: a block the size of its head and a thin
-- one down its handle, per copy, all hidden until a swing.
local function buildSmear(view: View, built: HammerModel.Built)
	local old = view.smear
	if old then
		for _, part in old.parts do
			part:Destroy()
		end
	end
	local body = built.body
	local back = math.max(body.x1, -built.faceOffset + 0.4)
	local length = back + built.faceOffset
	local across = 2 * math.max(body.hy, body.hz, built.radius * 0.85)
	local color = built.core.Color:Lerp(Color3.new(1, 1, 1), 0.2)
	local smear: Smear = {
		heads = {},
		handles = {},
		parts = {},
		cframes = {},
		headCenter = CFrame.new((back - built.faceOffset) / 2, 0, 0),
		handleCenter = CFrame.new(0, 0, HANDLE_LENGTH * 0.45),
		shown = false,
	}
	for _ = 1, SMEAR_COPIES do
		local head = visualPart({
			Name = "SmearHead",
			Size = Vector3.new(length, across, across),
			Material = Enum.Material.SmoothPlastic,
			Color = color,
			Transparency = 1,
			CastShadow = false,
			Parent = view.folder,
		})
		table.insert(smear.heads, head)
	end
	for _ = 1, SMEAR_COPIES do
		local handle = visualPart({
			Name = "SmearHandle",
			Size = Vector3.new(0.3, 0.3, HANDLE_LENGTH * 0.9),
			Material = Enum.Material.SmoothPlastic,
			Color = built.handleColor,
			Transparency = 1,
			CastShadow = false,
			Parent = view.folder,
		})
		table.insert(smear.handles, handle)
	end
	for _, part in smear.heads do
		table.insert(smear.parts, part)
		table.insert(smear.cframes, CFrame.identity)
	end
	for _, part in smear.handles do
		table.insert(smear.parts, part)
		table.insert(smear.cframes, CFrame.identity)
	end
	view.smear = smear
end

local function buildHammer(view: View)
	local station = view.station
	local templateId = attr(station, "HammerTemplate", Config.STARTER_HAMMER)
	local mutationsCsv = attr(station, "HammerMutations", "")
	local size = math.clamp(attr(station, "HammerSize", 1), 0.5, Config.MAX_EFFECTIVE_SIZE)
	local mine = isMine(station)
	local key = `{templateId}|{mutationsCsv}|{size}|{HammerModel.hasLibrary(templateId)}|{mine}`
	if key == view.hammerKey and view.hammer then
		return
	end
	view.hammerKey = key
	if view.hammer then
		view.hammer.model:Destroy()
	end

	local mutations = if mutationsCsv == "" then {} else string.split(mutationsCsv, ",")
	local built = HammerModel.build(templateId, mutations, size, false, mine)
	local body = built.body

	-- Swift hammers leave a pale streak through the air.
	if table.find(mutations, "swift") then
		local a0 = HammerModel.attach(built, "SwiftTrailA", Vector3.new(-built.faceOffset, 0, 0))
		local a1 = HammerModel.attach(built, "SwiftTrailB", Vector3.new(body.x1, 0, 0))
		local trail = Instance.new("Trail")
		trail.Name = "SwiftTrail"
		trail.Attachment0 = a0
		trail.Attachment1 = a1
		trail.Color = ColorSequence.new(Color3.fromHex("#BDE9FF"))
		trail.Lifetime = 0.16
		trail.LightEmission = 1
		trail.LightInfluence = 0
		trail.MinLength = 0.05
		trail.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.55),
			NumberSequenceKeypoint.new(1, 1),
		})
		trail.Parent = built.core
	end

	built.model.Parent = view.folder
	view.hammer = built
	view.faceOffset = built.faceOffset
	buildSmear(view, built)
end

-- Hot sparks (steel on steel) and a lit dust puff (whatever the block is made of).
local function makeEmitters(
	fx: Attachment,
	groundFx: Attachment
): (ParticleEmitter, ParticleEmitter, PointLight)
	local sparks = Instance.new("ParticleEmitter")
	sparks.Enabled = false
	sparks.Texture = SPARKLE
	sparks.Color = SPARK_COLORS
	sparks.LightEmission = 1
	sparks.LightInfluence = 0
	sparks.Lifetime = NumberRange.new(0.18, 0.45)
	sparks.Speed = NumberRange.new(10, 24)
	sparks.SpreadAngle = Vector2.new(80, 80)
	sparks.EmissionDirection = Enum.NormalId.Top
	sparks.Acceleration = Vector3.new(0, -60, 0)
	sparks.Drag = 2.5
	sparks.Orientation = Enum.ParticleOrientation.VelocityParallel
	sparks.Squash = NumberSequence.new(1.6) -- streaks
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.16),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparks.Parent = fx

	local dust = Instance.new("ParticleEmitter")
	dust.Enabled = false
	dust.Texture = SMOKE
	dust.LightInfluence = 1 -- lit by the workshop lamps
	dust.Lifetime = NumberRange.new(0.6, 1.2)
	dust.Speed = NumberRange.new(2.5, 6)
	dust.SpreadAngle = Vector2.new(70, 70)
	dust.EmissionDirection = Enum.NormalId.Top
	dust.Acceleration = Vector3.new(0, 1.5, 0)
	dust.Drag = 3.5
	dust.Rotation = NumberRange.new(0, 360)
	dust.RotSpeed = NumberRange.new(-40, 40)
	dust.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.45),
		NumberSequenceKeypoint.new(1, 1),
	})
	dust.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.4),
		NumberSequenceKeypoint.new(1, 1.6),
	})
	dust.Parent = groundFx

	local flash = Instance.new("PointLight")
	flash.Color = Color3.fromHex("#FFD9A0")
	flash.Range = 9
	flash.Brightness = 0
	flash.Shadows = false
	flash.Enabled = false
	flash.Parent = fx
	return sparks, dust, flash
end

-- The spurt at the nail's base. Each side gets fine grit that arcs out and
-- drops back onto the plank, and dust thrown out low that slows and hangs.
local function makeJets(base: Vector3): { Jet }
	local jets: { Jet } = {}
	for _, side in { -1, 1 } do
		local at = Instance.new("Attachment")
		at.Name = "SpurtFx"
		at.CFrame = CFrame.new(base + Vector3.new(0, 0.05, 0))
			* CFrame.Angles(SPURT_TOWARD_CAMERA, 0, -side * SPURT_LEAN)
		at.Parent = Workspace.Terrain

		local grit = Instance.new("ParticleEmitter")
		grit.Enabled = false
		grit.Texture = SPARKLE
		grit.LightEmission = 0
		grit.LightInfluence = 1
		grit.Lifetime = NumberRange.new(0.25, 0.5)
		grit.Speed = NumberRange.new(7, 15)
		grit.SpreadAngle = Vector2.new(24, 24)
		grit.EmissionDirection = Enum.NormalId.Top
		grit.Acceleration = Vector3.new(0, -32, 0)
		grit.Drag = 1.5
		grit.Orientation = Enum.ParticleOrientation.VelocityParallel
		grit.Squash = NumberSequence.new(0.9)
		grit.ZOffset = 0.3 -- keeps grit skimming the plank from sinking into it
		grit.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.14),
			NumberSequenceKeypoint.new(0.75, 0.1),
			NumberSequenceKeypoint.new(1, 0),
		})
		grit.Parent = at

		local dust = Instance.new("ParticleEmitter")
		dust.Enabled = false
		dust.Texture = SMOKE
		dust.LightInfluence = 1
		dust.Lifetime = NumberRange.new(0.5, 1)
		dust.Speed = NumberRange.new(4, 9)
		dust.SpreadAngle = Vector2.new(22, 22)
		dust.EmissionDirection = Enum.NormalId.Top
		dust.Acceleration = Vector3.new(0, 1.2, 0)
		dust.Drag = 6 -- bursts out, then hangs
		dust.Rotation = NumberRange.new(0, 360)
		dust.RotSpeed = NumberRange.new(-60, 60)
		dust.ZOffset = 0.3
		dust.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.5),
			NumberSequenceKeypoint.new(1, 1),
		})
		dust.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.25),
			NumberSequenceKeypoint.new(1, 1.2),
		})
		dust.Parent = at
		table.insert(jets, { at = at, grit = grit, dust = dust })
	end
	return jets
end

-- Defined with the per-frame code; addStation's strike listener needs it.
local startSlam: (
	view: View,
	x: number,
	quality: string,
	snapped: boolean,
	isLocal: boolean,
	strength: number,
	completed: boolean,
	training: boolean?
) -> ()

local function addStation(station: Instance)
	if not station:IsA("Model") or views[station] then
		return
	end
	local nailPoint = station:WaitForChild("NailPoint", 10)
	if not nailPoint or not nailPoint:IsA("BasePart") then
		return
	end

	local folder = Instance.new("Folder")
	folder.Name = station.Name
	folder.Parent = visualsFolder

	local shaft = visualPart({
		Name = "NailShaft",
		Size = Vector3.new(SHAFT_LENGTH, SHAFT_WIDTH, SHAFT_WIDTH),
		Material = Enum.Material.Metal,
		Color = NAIL_COLOR,
		Reflectance = NAIL_SHINE,
		Parent = folder,
	})
	local neck = visualPart({
		Name = "NailNeck",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(NECK_THICKNESS, 2 * NECK_RADIUS, 2 * NECK_RADIUS),
		Material = Enum.Material.Metal,
		Color = NAIL_COLOR,
		Reflectance = NAIL_SHINE,
		Parent = folder,
	})
	local head = visualPart({
		Name = "NailHead",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(HEAD_THICKNESS, 2 * HEAD_RADIUS, 2 * HEAD_RADIUS),
		Material = Enum.Material.Metal,
		Color = NAIL_COLOR,
		Reflectance = NAIL_SHINE,
		Parent = folder,
	})

	local fx = Instance.new("Attachment")
	fx.Name = "ImpactFx"
	fx.Parent = Workspace.Terrain
	local groundFx = Instance.new("Attachment")
	groundFx.Name = "GroundFx"
	groundFx.WorldPosition = nailPoint.Position
	groundFx.Parent = Workspace.Terrain
	local sparks, dust, flash = makeEmitters(fx, groundFx)
	local block = station:FindFirstChild("Block")
	local blockPart = if block and block:IsA("BasePart") then block else nil
	local board = station:FindFirstChild("BenchTop")
	local boardPart = if board and board:IsA("BasePart") then board else nil
	local base = station:FindFirstChild("BenchBase")
	local basePart = if base and base:IsA("BasePart") then base else nil

	local view: View = {
		station = station,
		nailPoint = nailPoint,
		folder = folder,
		shaft = shaft,
		neck = neck,
		head = head,
		fx = fx,
		groundFx = groundFx,
		sparks = sparks,
		dust = dust,
		jets = makeJets(nailPoint.Position),
		flash = flash,
		flashAt = 0,
		flashPower = 7,
		rings = 0,
		star = nil,
		hammer = nil,
		hammerKey = "",
		faceOffset = 1.3,
		slam = nil,
		lastPhi = REST_PHI,
		lastSeq = attr(station, "StrikeSeq", 0),
		block = blockPart,
		splitAt = 0,
		splitMaterial = 1,
		split = nil,
		dropBlock = nil,
		lastMaterial = attr(station, "MaterialIndex", 1),
		shownDepth = 0,
		shownBend = 0,
		heldDepth = 0,
		heldBend = 0,
		holdUntil = 0,
		flushUntil = 0,
		dropStart = 0,
		snapShown = false,
		swayKey = "",
		blendOffset = 0,
		blendStart = 0,
		lastX = 0,
		gripY = -1,
		lastNow = 0,
		lastTrainSeq = attr(station, "TrainSeq", 0),
		trainDepth = 0,
		trainResetAt = 0,
		smear = nil,
		blockShown = true,
		board = boardPart,
		base = basePart,
		blockDecor = {},
		decorMaterial = 0,
		boardDecor = {},
		baseDecor = {},
	}
	views[station] = view
	buildHammer(view)

	-- Other players' strikes arrive as a ticking StrikeSeq attribute.
	station:GetAttributeChangedSignal("StrikeSeq"):Connect(function()
		local seq = attr(station, "StrikeSeq", 0)
		if seq <= view.lastSeq then
			view.lastSeq = seq -- reset after the bench was freed
			return
		end
		view.lastSeq = seq
		if isMine(station) then
			return -- already played from the local prediction
		end
		startSlam(
			view,
			attr(station, "StrikeX", 0),
			attr(station, "StrikeQuality", "Good"),
			attr(station, "Snapped", false),
			false,
			attr(station, "StrikeStrength", 1),
			attr(station, "StrikeCompleted", false)
		)
	end)
	-- Training blows arrive as a ticking TrainSeq attribute (yours too: the
	-- server keeps the training clock).
	station:GetAttributeChangedSignal("TrainSeq"):Connect(function()
		local seq = attr(station, "TrainSeq", 0)
		if seq <= view.lastTrainSeq or not attr(station, "Training", false) then
			view.lastTrainSeq = seq
			return
		end
		view.lastTrainSeq = seq
		if view.trainResetAt > 0 then -- a flush nail still waiting to be swapped
			view.trainResetAt = 0
			view.trainDepth = 0
		end
		view.trainDepth = math.min(1, view.trainDepth + 1 / Config.TRAIN_BLOWS_PER_NAIL)
		local mine = isMine(station)
		startSlam(view, 0, "Perfect", false, mine, TRAIN_STRENGTH, false, true)
		if mine then
			Sounds.play("whoosh", 1.1)
		end
		if view.trainDepth >= 1 - 1e-6 then
			view.trainResetAt = view.holdUntil + TRAIN_RESET_DELAY
		end
	end)
	station:GetAttributeChangedSignal("Training"):Connect(function()
		-- a fresh practice nail each session
		view.trainDepth = 0
		view.trainResetAt = 0
	end)
	for _, name in { "HammerTemplate", "HammerMutations", "HammerSize" } do
		station:GetAttributeChangedSignal(name):Connect(function()
			buildHammer(view)
		end)
	end

	-- Your own name sign would sit over your HUD.
	if isMine(station) then
		local sign = nailPoint:FindFirstChild("Sign")
		if sign and sign:IsA("BillboardGui") then
			sign.Enabled = false
		end
	end
end

local function removeStation(station: Instance)
	local view = views[station :: Model]
	if view then
		Surface.clear(view.blockDecor)
		Surface.clear(view.boardDecor)
		Surface.clear(view.baseDecor)
		view.folder:Destroy()
		view.fx:Destroy()
		view.groundFx:Destroy()
		for _, jet in view.jets do
			jet.at:Destroy()
		end
		views[station :: Model] = nil
	end
end

---------------------------------------------------------------------------
-- Effects
---------------------------------------------------------------------------
-- What the visible block is made of (the old one until it has split).
local function shownMaterial(view: View): MaterialDef
	local index = if view.splitAt > 0 or view.split then view.splitMaterial else view.lastMaterial
	return Materials.get(index)
end

-- A blow landing: the hammer face's tink on the nail head over the knock of
-- the block it's going into.
local function strikeSound(material: MaterialDef, pitch: number, volume: number)
	Sounds.play("tink", pitch * 1.1, volume)
	Sounds.play(Sounds.hitCue(material.impact), pitch, volume)
end

local function dustColor(material: MaterialDef): Color3
	return Color3.fromHex(material.color):Lerp(Color3.fromHex("#D8CFC2"), 0.45)
end

-- One loose chip of the block's material, bouncing off the bench. Capped so
-- fast clicking can't pile them up; false once the cap is reached.
local function launchChip(
	position: Vector3,
	material: MaterialDef,
	size: Vector3,
	velocity: Vector3
): boolean
	if liveChips >= MAX_CHIPS then
		return false
	end
	liveChips += 1
	local chip = Instance.new("Part")
	chip.Name = "Chip"
	chip.Size = size
	chip.Material = materialEnum(material.robloxMaterial)
	chip.Color = Color3.fromHex(material.color):Lerp(Color3.new(0, 0, 0), math.random() * 0.3)
	chip.CanQuery = false
	chip.CanTouch = false
	chip.CastShadow = false
	chip.TopSurface = Enum.SurfaceType.Smooth
	chip.BottomSurface = Enum.SurfaceType.Smooth
	chip.CFrame = CFrame.new(position)
		* CFrame.Angles(math.random() * 6.28, math.random() * 6.28, math.random() * 6.28)
	chip.Parent = visualsFolder
	chip.AssemblyLinearVelocity = velocity
	chip.AssemblyAngularVelocity = Vector3.new(
		math.random() - 0.5,
		math.random() - 0.5,
		math.random() - 0.5
	) * 40
	task.delay(CHIP_LIFE, function()
		chip:Destroy()
		liveChips -= 1
	end)
	return true
end

-- Chips knocked up off the block by a blow that missed the nail.
local function spawnChips(position: Vector3, material: MaterialDef, count: number, speed: number)
	for _ = 1, count do
		local size = 0.1 + math.random() * 0.16
		local direction = Vector3.new(
			math.random() - 0.5,
			0.7 + math.random() * 0.6,
			(math.random() - 0.35) * 0.9
		).Unit
		local velocity = direction * speed * (0.6 + math.random() * 0.7)
		if
			not launchChip(
				position,
				material,
				Vector3.new(size * (1 + math.random()), size * 0.5, size),
				velocity
			)
		then
			return
		end
	end
end

-- What a driven nail squeezes out beside it: long slivers of wood, thin flat
-- shavings of metal, little shards of crystal, grit of stone.
local function splinterSize(impact: string): Vector3
	local s = 0.08 + math.random() * 0.08
	if impact == "wood" then
		return Vector3.new(s * (3 + 2 * math.random()), s * 0.4, s * 0.6)
	elseif impact == "metal" then
		return Vector3.new(s * (2.5 + math.random()), s * 0.3, s * 0.9)
	elseif impact == "crystal" then
		return Vector3.new(s * 1.6, s * 0.7, s * 0.7)
	end
	return Vector3.new(s, s * 0.8, s)
end

local function puff(view: View, position: Vector3, material: MaterialDef, count: number)
	view.groundFx.WorldPosition = position
	view.dust.Color = ColorSequence.new(dustColor(material))
	view.dust:Emit(count)
end

-- Steel on steel when the hammer meets the nail; when it misses, the block
-- takes the blow (chips and dust, or sparks off a metal block).
local function burst(view: View, position: Vector3, quality: string, power: number)
	local material = shownMaterial(view)
	if quality ~= "Miss" then
		view.fx.WorldPosition = position
		local count = if quality == "Perfect"
			then 18 + 26 * power
			elseif quality == "Good" then 10 + 12 * power
			else 6
		view.sparks:Emit(math.floor(count))
		view.flashAt = os.clock()
		view.flashPower = 5 + 9 * power
		view.flash.Enabled = true
		-- the nail pushing in shakes dust out of the block
		if quality ~= "Off" then
			local dust = if quality == "Perfect" then 5 else 3
			puff(view, view.nailPoint.Position, material, math.floor(dust * (1 + 1.5 * power)))
		end
		return
	end
	if material.impact == "metal" then
		view.fx.WorldPosition = position
		view.sparks:Emit(math.floor(12 + 12 * power))
		view.flashAt = os.clock()
		view.flashPower = 5 + 6 * power
		view.flash.Enabled = true
	else
		local chips = if material.impact == "wood" then 6 else 4
		spawnChips(position, material, math.floor(chips * (1 + power)), 16 + 8 * power)
	end
	puff(view, position, material, math.floor(8 * (1 + power)))
end

-- The nail driving in squeezes the block out around it: grit and dust jet out
-- low on both sides and a few splinters skip across the plank. It grows with
-- how far the blow drives the nail, how hard it lands, and is biggest for the
-- blow that finishes the nail.
local function spurt(view: View, quality: string, power: number, completed: boolean)
	local drive = (Config.QUALITY_DEPTH :: any)[quality] :: number? or 0
	if drive <= 0 then
		return
	end
	local amount = drive * (1 + 1.5 * power) * (if completed then 1.6 else 1)
	local material = shownMaterial(view)
	local color = Color3.fromHex(material.color)
	local shiny = material.impact == "metal" or material.impact == "crystal"
	local bright = if shiny
		then color:Lerp(Color3.new(1, 1, 1), 0.55)
		else color:Lerp(Color3.fromHex("#F2DFC0"), 0.35) -- fresh sawdust is pale
	local gritColor = ColorSequence.new(bright, color:Lerp(Color3.new(0, 0, 0), 0.25))
	local glint = if material.impact == "crystal"
		then 0.7
		elseif material.impact == "metal" then 0.35
		else 0
	local dustColorSeq = ColorSequence.new(dustColor(material))
	local dustCount = math.floor((1 + 3 * amount) * (if shiny then 0.4 else 1))
	for _, jet in view.jets do
		jet.grit.Color = gritColor
		jet.grit.LightEmission = glint
		jet.grit:Emit(math.floor(4 + 9 * amount))
		if dustCount > 0 then
			jet.dust.Color = dustColorSeq
			jet.dust:Emit(dustCount)
		end
	end

	local base = view.nailPoint.Position
	for _ = 1, math.floor(0.5 + 2 * amount) do
		local side = if math.random() < 0.5 then -1 else 1
		local out = Vector3.new(
			side * (0.8 + math.random() * 0.4),
			0.35 + math.random() * 0.5,
			(math.random() - 0.2) * 0.6
		).Unit
		local velocity = out * (8 + 6 * power) * (0.7 + math.random() * 0.6)
		-- starts just clear of the shaft, so it never pops out of the nail
		local from = base + Vector3.new(side * 0.4, 0.15, 0)
		if not launchChip(from, material, splinterSize(material.impact), velocity) then
			return
		end
	end
end

-- The plank's whole size, chamfer and edge wear (the server's Block part is
-- the core of a bevelled box; its trim is inside it).
local function blockShape(block: BasePart): (Vector3, number, number)
	local full = block:GetAttribute("FullSize")
	local chamfer = block:GetAttribute("Chamfer")
	local wear = block:GetAttribute("Wear")
	return if typeof(full) == "Vector3" then full else block.Size,
		if type(chamfer) == "number" then chamfer else 0,
		if type(wear) == "number" then wear else Bevel.PLANK_WEAR
end

-- A ring of air and dust bursting out along the block from a hard hit: a
-- soft-edged ring drawn as a real radial gradient on the plank's top, clear
-- in the middle and brightest just inside its rim. It's drawn on a sheet
-- over the plank's flat top, so it stops at the plank's edges instead of
-- hanging in the air past them.
local RING_PIXELS = 40 -- per stud, on the sheet
local RING_FADE = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.4, 0.98),
	NumberSequenceKeypoint.new(0.62, 0.86),
	NumberSequenceKeypoint.new(0.76, 0.5),
	NumberSequenceKeypoint.new(0.85, 0.16),
	NumberSequenceKeypoint.new(0.9, 0.08),
	NumberSequenceKeypoint.new(0.94, 0.3),
	NumberSequenceKeypoint.new(0.97, 0.7),
	NumberSequenceKeypoint.new(1, 1),
})

local function shockRing(view: View, position: Vector3, power: number)
	local block = view.block
	if view.rings >= MAX_RINGS or not block then
		return
	end
	view.rings += 1
	local material = shownMaterial(view)
	local size, chamfer = blockShape(block)
	local reach = 3 + 5 * power
	local depth = math.max(0.4, size.Z - 2 * chamfer)
	local sheet = visualPart({
		Name = "ShockRing",
		Size = Vector3.new(reach + 0.4, 0.05, depth),
		CFrame = CFrame.new(position.X, position.Y, block.Position.Z),
		Transparency = 1,
		CastShadow = false,
		Parent = view.folder,
	})
	local hot = material.impact == "metal" or material.impact == "crystal"
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Top
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = RING_PIXELS
	gui.LightInfluence = 0
	gui.Brightness = if hot then 2.4 else 1.4 -- a little over 1, so bloom catches it
	gui.ClipsDescendants = true
	gui.Parent = sheet
	local start = 0.6 * RING_PIXELS
	local ring = Instance.new("Frame")
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5 + (position.Z - block.Position.Z) / depth)
	ring.Size = UDim2.fromOffset(start, start)
	ring.BackgroundColor3 = if hot
		then Color3.fromHex("#FFE3B0")
		else dustColor(material):Lerp(Color3.new(1, 1, 1), 0.5)
	ring.BackgroundTransparency = 0.05
	ring.BorderSizePixel = 0
	local gradient = Instance.new("UIGradient")
	gradient.Type = Enum.GradientType.Radial
	gradient.Transparency = RING_FADE
	gradient.Parent = ring
	ring.Parent = gui
	local full = reach * RING_PIXELS
	local info = TweenInfo.new(0.2 + 0.12 * power, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(ring, info, {
		Size = UDim2.fromOffset(full, full),
		BackgroundTransparency = 1,
	}):Play()
	task.delay(info.Time + 0.05, function()
		sheet:Destroy()
		view.rings -= 1
	end)
end

local function flingNailTop(view: View, bend: number)
	local direction = if bend >= 0 then 1 else -1
	local head = view.head:Clone()
	local neck = view.neck:Clone()
	for _, part in { head, neck } do
		part.Anchored = false
		part.CanCollide = true
		part.Parent = visualsFolder
	end
	local neckWeld = Instance.new("WeldConstraint")
	neckWeld.Part0 = head
	neckWeld.Part1 = neck
	neckWeld.Parent = head
	head.AssemblyLinearVelocity = Vector3.new(direction * 16, 26, 8)
	head.AssemblyAngularVelocity =
		Vector3.new(math.random(-20, 20), math.random(-20, 20), math.random(-20, 20))
	Debris:AddItem(head, 3)
	Debris:AddItem(neck, 3)

	local piece = visualPart({
		Name = "NailPiece",
		Size = Vector3.new(0.8, SHAFT_WIDTH, SHAFT_WIDTH),
		Material = Enum.Material.Metal,
		Color = NAIL_COLOR,
		CFrame = view.head.CFrame * CFrame.new(-0.6, 0, 0) * SHANK_TURN,
		Parent = visualsFolder,
	})
	piece.Anchored = false
	piece.CanCollide = true
	piece.AssemblyLinearVelocity = Vector3.new(direction * 12, 20, 6)
	piece.AssemblyAngularVelocity = Vector3.new(0, 0, direction * -25)
	Debris:AddItem(piece, 3)
end

-- The driven nail pops out of the split block, spinning.
local function popNail(view: View)
	local shaft = view.shaft:Clone()
	local neck = view.neck:Clone()
	local head = view.head:Clone()
	for _, part in { shaft, neck, head } do
		part.Anchored = false
		part.CanCollide = true
		part.Parent = visualsFolder
		if part ~= shaft then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = shaft
			weld.Part1 = part
			weld.Parent = shaft
		end
	end
	shaft.AssemblyLinearVelocity = Vector3.new((math.random() - 0.5) * 6, 34, 7)
	shaft.AssemblyAngularVelocity = Vector3.new(0, 0, (math.random() - 0.5) * 30)
	Debris:AddItem(shaft, 3)
	Debris:AddItem(neck, 3)
	Debris:AddItem(head, 3)
end

local function buildBevelled(
	name: string,
	size: Vector3,
	chamfer: number,
	wear: number,
	material: Enum.Material,
	color: Color3,
	parent: Instance
): Bevelled
	local box: Bevelled = { parts = {}, offsets = {} }
	for _, piece in Bevel.pieces(size, "X", chamfer) do
		local part: BasePart = if piece.className == "WedgePart"
			then Instance.new("WedgePart")
			else Instance.new("Part")
		part.Name = name
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Size = piece.size
		part.Material = material
		part.Color = if piece.kind == "edge" then Bevel.worn(color, wear) else color
		part.Parent = parent
		table.insert(box.parts, part)
		table.insert(box.offsets, piece.offset)
	end
	return box
end

local function placeBevelled(box: Bevelled, cf: CFrame, transparency: number?)
	for i, part in box.parts do
		part.CFrame = cf * box.offsets[i]
		if transparency then
			part.Transparency = transparency
		end
	end
end

local function destroyBevelled(box: Bevelled)
	for _, part in box.parts do
		part:Destroy()
	end
end

-- The part carrying a bevelled box's front face: the slab on its +Z side
-- (the server's boxes keep their slabs and edges inside the core).
local function frontSlab(core: BasePart): BasePart
	for _, trim in core:GetChildren() do
		if
			trim:IsA("Part")
			and trim:GetAttribute("Edge") ~= true
			and core.CFrame:PointToObjectSpace(trim.Position).Z > 0.01
		then
			return trim
		end
	end
	return core
end

-- Seeds the detail by material, so a block always looks the same and the
-- copy that drops in matches the real one it turns into.
local function decorSeed(materialIndex: number): number
	return 7919 * materialIndex + 17
end

-- Keeps the close-up detail on your own bench's block and planks.
local function refreshDecor(view: View)
	local mine = isMine(view.station)
	local block = view.block
	local want = if mine and block then view.lastMaterial else 0
	if want ~= view.decorMaterial then
		Surface.clear(view.blockDecor)
		view.decorMaterial = want
		if block and want > 0 then
			view.blockDecor =
				Surface.block(block, frontSlab(block), Materials.get(want), decorSeed(want))
			Surface.setShown(view.blockDecor, view.blockShown)
		end
	end
	local board = view.board
	if mine and board and #view.boardDecor == 0 then
		view.boardDecor = Surface.board(board, frontSlab(board), board.Color, 101)
	elseif not mine and #view.boardDecor > 0 then
		Surface.clear(view.boardDecor)
	end
	local base = view.base
	if mine and base and #view.baseDecor == 0 then
		view.baseDecor = Surface.board(base, frontSlab(base), base.Color, 211)
	elseif not mine and #view.baseDecor > 0 then
		Surface.clear(view.baseDecor)
	end
end

local function setBlockShown(view: View, shown: boolean)
	view.blockShown = shown
	Surface.setShown(view.blockDecor, shown)
	local block = view.block
	if block then
		-- local only: hides this client's view of the server's block
		local modifier = if shown then 0 else 1
		block.LocalTransparencyModifier = modifier
		block.CanCollide = shown
		for _, trim in block:GetChildren() do
			if trim:IsA("BasePart") then
				trim.LocalTransparencyModifier = modifier
			end
		end
	end
end

local function clearSplit(view: View)
	local split = view.split
	if split then
		for _, half in split.halves do
			destroyBevelled(half.box)
		end
		view.split = nil
	end
end

-- Swap the real block for two halves of the finished material, crack them
-- apart and throw the nail out.
local function splitBlock(view: View, now: number)
	local block = view.block
	if not block then
		return
	end
	clearSplit(view)
	local material = Materials.get(view.splitMaterial)
	local size, chamfer, wear = blockShape(block)
	local base = block.CFrame
	local halves: { SplitHalf } = {}
	for _, side in { -1, 1 } do
		local cf = base * CFrame.new(side * size.X / 4, 0, 0)
		local box = buildBevelled(
			if side < 0 then "LeftHalf" else "RightHalf",
			Vector3.new(size.X / 2 - 0.04, size.Y, size.Z),
			chamfer,
			wear,
			materialEnum(material.robloxMaterial),
			Color3.fromHex(material.color),
			view.folder
		)
		placeBevelled(box, cf)
		local hinge = base * CFrame.new(side * size.X / 2, -size.Y / 2, 0)
		table.insert(
			halves,
			{ box = box, side = side, hinge = hinge, offset = hinge:ToObjectSpace(cf) }
		)
	end
	view.split = { start = now, halves = halves }
	setBlockShown(view, false)

	popNail(view)
	local crack = view.nailPoint.Position - Vector3.new(0, size.Y * 0.3, 0)
	if material.impact == "metal" then
		view.fx.WorldPosition = crack
		view.sparks:Emit(24)
	else
		spawnChips(crack, material, 14, 20)
	end
	puff(view, crack, material, 26)
	if isMine(view.station) then
		Sounds.play("snap", 0.75)
		Sounds.play(Sounds.hitCue(material.impact), 0.8)
		Sounds.play("thump", 0.85)
		RunController.addShake(0.4)
	end
end

-- Halves fall open around their bottom outer edges, then slide off and fade.
local function animateSplit(view: View, now: number)
	local split = view.split
	if not split then
		return
	end
	local elapsed = now - split.start
	local fade = math.clamp((elapsed - SPLIT_OPEN_TIME) / SPLIT_FADE_TIME, 0, 1)
	if fade >= 1 then
		clearSplit(view)
		return
	end
	local angle = SPLIT_ANGLE * easeIn(math.clamp(elapsed / SPLIT_OPEN_TIME, 0, 1))
	for _, half in split.halves do
		local drift = CFrame.new(half.side * 1.5 * fade, -1.2 * fade, 0)
		placeBevelled(
			half.box,
			drift * half.hinge * CFrame.Angles(0, 0, -half.side * angle) * half.offset,
			fade
		)
	end
end

-- The next block (a stand-in until it lands, then the real one shows again).
local function poseDropBlock(view: View, dropOffset: number)
	local block = view.block
	if not block then
		return
	end
	local stand = view.dropBlock
	if not stand then
		local material = Materials.get(view.lastMaterial)
		local size, chamfer, wear = blockShape(block)
		stand = buildBevelled(
			"NextBlock",
			size,
			chamfer,
			wear,
			materialEnum(material.robloxMaterial),
			Color3.fromHex(material.color),
			view.folder
		)
		view.dropBlock = stand
		if isMine(view.station) then
			-- the same detail as the real block it turns into (it goes with the parts)
			local parts = stand.parts
			Surface.block(parts[1], parts[3] or parts[1], material, decorSeed(view.lastMaterial))
		end
	end
	placeBevelled(stand :: Bevelled, block.CFrame + Vector3.new(0, dropOffset, 0))
end

local function landBlock(view: View)
	if view.dropBlock then
		destroyBevelled(view.dropBlock)
		view.dropBlock = nil
	end
	setBlockShown(view, true)
	local block = view.block
	if block then
		puff(
			view,
			block.Position - Vector3.new(0, blockShape(block).Y / 2, 0),
			Materials.get(view.lastMaterial),
			14
		)
	end
	if isMine(view.station) then
		Sounds.play("thump", 1.1, 0.7)
		Sounds.play(Sounds.hitCue(Materials.get(view.lastMaterial).impact), 0.9, 0.6)
		RunController.addShake(0.15)
	end
end

---------------------------------------------------------------------------
-- Per-frame update
---------------------------------------------------------------------------
-- How much of the nail shows and how far it leans. It's drawn NAIL_LOOK as
-- long as the logic's nail, so it leans further to put its head the same
-- distance sideways (Run.headOffset): sin(drawn tilt) = sin(tilt) / NAIL_LOOK.
local function nailLean(depth: number, bend: number, snapped: boolean): (number, number)
	local exposed = Config.NAIL_EXPOSED * NAIL_LOOK * (1 - math.clamp(depth, 0, 1))
	if snapped then
		exposed = math.min(exposed, STUB) -- a jagged stub
	end
	local lean = math.sin(math.clamp(bend, -1, 1) * Config.MAX_TILT) / NAIL_LOOK
	return exposed, math.asin(math.clamp(lean, -0.9, 0.9))
end

local function poseNail(
	view: View,
	depth: number,
	bend: number,
	snapped: boolean,
	dropOffset: number,
	hidden: boolean
)
	local P = view.nailPoint.Position + Vector3.new(0, dropOffset, 0)
	local exposed, tilt = nailLean(depth, bend, snapped)
	local up = Vector3.new(math.sin(tilt), math.cos(tilt), 0)
	local orient = CFrame.Angles(0, 0, -tilt) * CFrame.Angles(0, 0, math.pi / 2)
	view.shaft.CFrame = CFrame.new(P + up * (exposed - SHAFT_LENGTH / 2)) * orient * SHANK_TURN
	view.neck.CFrame = CFrame.new(P + up * (exposed + NECK_THICKNESS / 2)) * orient
	view.head.CFrame = CFrame.new(P + up * (exposed + NECK_THICKNESS + HEAD_THICKNESS / 2)) * orient
	local headGone = snapped or hidden
	view.head.Transparency = if headGone then 1 else 0
	view.neck.Transparency = if headGone then 1 else 0
	view.shaft.Transparency = if hidden then 1 else 0
end

-- Height of the nail head's top above the block, as poseNail draws it.
local function nailTopY(depth: number, bend: number, snapped: boolean): number
	local exposed, tilt = nailLean(depth, bend, snapped)
	if snapped then
		return exposed * math.cos(tilt)
	end
	return (exposed + NECK_THICKNESS + HEAD_THICKNESS) * math.cos(tilt)
end

-- The head's tip for a handle lift of phi: REST_TILT at rest, scaling down to
-- none as the face comes down flat, and just phi below level (a miss onto
-- the block), so the extra tip never swings the face past flat.
local function headTilt(phi: number): number
	return if phi > 0 then phi * REST_TILT / REST_PHI else phi
end

-- phi is the handle's angle above level, pivoting on a grip HANDLE_LENGTH back
-- along the handle (see HANDLE_YAW). The grip slides along that line as the
-- hammer rises, so the head always travels straight up and down over the nail
-- line (z = 0) instead of landing in front of or behind the nail.
local function hammerFrame(view: View, xStuds: number, phi: number): CFrame
	local lift = view.gripY + HANDLE_LENGTH * math.sin(phi)
	local head = view.nailPoint.Position + Vector3.new(xStuds, lift, 0)
	-- hammer space: X from the face to the back of the head, Y across it,
	-- Z down the handle toward the grip
	local tilt = headTilt(phi)
	local c, s = math.cos(tilt), math.sin(tilt)
	local headAxis = Vector3.new(-TO_HEAD.X * s, c, -TO_HEAD.Z * s)
	return CFrame.fromMatrix(head, headAxis, HAMMER_SIDE)
end

local function poseHammer(view: View, xStuds: number, phi: number, t: number)
	local built = view.hammer
	if built then
		HammerModel.pose(built, hammerFrame(view, xStuds, phi), t)
	end
end

-- Where a slam has the hammer `elapsed` seconds in: (x in sway units, phi).
-- `xRest` is where the sway would have it, for the lift back up.
local function slamPose(
	slam: Slam,
	elapsed: number,
	phiImpact: number,
	phiReady: number,
	xRest: number
): (number, number)
	local downTime, settleTime = slam.downTime, slam.settleTime
	if elapsed <= 0 then
		return slam.fromX, slam.fromPhi
	elseif elapsed < downTime then
		local p = elapsed / downTime
		return slam.fromX + (slam.x - slam.fromX) * easeIn(p),
			slam.fromPhi + (phiImpact - slam.fromPhi) * backIn(p, slam.windup)
	elseif elapsed < downTime + settleTime then
		-- drives on past the target, springs back, settles
		local tau = elapsed - downTime
		return slam.x,
			phiImpact - slam.overshoot * math.exp(-SPRING_DAMP * tau) * math.sin(SPRING_RATE * tau)
	end
	local up = smooth(math.clamp((elapsed - downTime - settleTime) / UP_TIME, 0, 1))
	return slam.x + (xRest - slam.x) * up, phiImpact + (phiReady - phiImpact) * up
end

local function hideSmear(smear: Smear)
	if smear.shown then
		smear.shown = false
		for _, part in smear.parts do
			part.Transparency = 1
		end
	end
end

-- Lays the smear copies back along the swing from where the head is now.
local function updateSmear(
	view: View,
	slam: Slam,
	elapsed: number,
	phiImpact: number,
	phiReady: number,
	xRest: number,
	now: CFrame
)
	local smear = view.smear
	if not smear then
		return
	end
	local headNow = (now * smear.headCenter).Position
	local any = false
	for k = 1, SMEAR_COPIES do
		local at = elapsed - SMEAR_SPAN * k / SMEAR_COPIES
		local x, phi = slamPose(slam, at, phiImpact, phiReady, xRest)
		local frame = hammerFrame(view, x * Config.SWAY_HALF_WIDTH, phi)
		local headCf = frame * smear.headCenter
		smear.cframes[k] = headCf
		smear.cframes[SMEAR_COPIES + k] = frame * smear.handleCenter
		-- older copies are fainter; copies still on top of the head don't show
		local gap = (headCf.Position - headNow).Magnitude
		local clear = math.clamp((gap - SMEAR_CLEAR) / (SMEAR_FULL - SMEAR_CLEAR), 0, 1)
		local base = SMEAR_FRONT + (SMEAR_BACK - SMEAR_FRONT) * (k - 1) / (SMEAR_COPIES - 1)
		local alpha = if at < 0 then 1 else 1 - (1 - base) * clear
		smear.heads[k].Transparency = alpha
		smear.handles[k].Transparency = 1 - (1 - alpha) * 0.45
		any = any or alpha < 1
	end
	if any then
		smear.shown = true
		Workspace:BulkMoveTo(smear.parts, smear.cframes, Enum.BulkMoveMode.FireCFrameChanged)
	else
		hideSmear(smear)
	end
end

-- Handle angle that puts the hammer face at height `surfaceY` above the block.
local function impactPhi(view: View, surfaceY: number): number
	local centerY = surfaceY + view.faceOffset
	return math.asin(math.clamp((centerY - view.gripY) / HANDLE_LENGTH, -1, 1))
end

-- The moment a swing lands: sparks or dust, a snapped nail flying, sounds.
-- The impact star: rays from the nail head, long and short in turn, each a
-- rounded blade that fades from white-gold at the middle to orange at its
-- tip (a wide short blade under a thin long one, so it tapers), round a soft
-- radial glow. It sits just behind the nail, so the nail stands in front of
-- it and the plank's top cuts it off below, as in the mockup.
local STAR_RAYS = 16
local STAR_BEHIND = 0.6 -- studs behind the nail head
local STAR_STUDS = { Good = 3.4, Perfect = 4.6 } -- across, at power 0
local STAR_GROW = 0.45 -- extra size at full power (fraction)
local STAR_POP = 0.09 -- seconds to open out from STAR_FROM of its size
local STAR_FROM = 0.45
local STAR_HOLD = 0.07 -- then it holds a moment
local STAR_FADE = 0.26 -- and fades
-- Each ray is three blades from the centre (length, width): a short wide one,
-- a middle one and a long thin one. Each fades out toward its own tip, so
-- together they make a spike that narrows to a point, like the mockup's.
local STAR_TAPER = { { 0.4, 0.13 }, { 0.7, 0.075 }, { 1, 0.034 } }
local RAY_FADE = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.5, 0.2),
	NumberSequenceKeypoint.new(1, 1),
})
local RAY_COLOR = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromHex("#FFFDF2")),
	ColorSequenceKeypoint.new(0.35, Color3.fromHex("#FFE47C")),
	ColorSequenceKeypoint.new(1, Color3.fromHex("#FF9A2A")),
})
local GLOW_FADE = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.05),
	NumberSequenceKeypoint.new(0.45, 0.45),
	NumberSequenceKeypoint.new(1, 1),
})

local function starBlade(holder: Frame, angle: number, length: number, width: number): Frame
	local a = math.rad(angle)
	local blade = Instance.new("Frame")
	blade.AnchorPoint = Vector2.new(0.5, 0.5)
	blade.Position = UDim2.fromScale(0.5 + math.cos(a) * length / 2, 0.5 + math.sin(a) * length / 2)
	blade.Size = UDim2.fromScale(length, width)
	blade.Rotation = angle
	blade.BackgroundColor3 = Color3.new(1, 1, 1)
	blade.BorderSizePixel = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = blade
	local gradient = Instance.new("UIGradient")
	gradient.Color = RAY_COLOR
	gradient.Transparency = RAY_FADE
	gradient.Parent = blade
	blade.Parent = holder
	return blade
end

local function buildStar(view: View): Star
	local anchor = visualPart({
		Name = "ImpactStar",
		Size = Vector3.new(0.2, 0.2, 0.2),
		Transparency = 1,
		CastShadow = false,
		Parent = view.folder,
	})
	local gui = Instance.new("BillboardGui")
	gui.Adornee = anchor
	gui.Size = UDim2.fromScale(4, 4) -- studs
	gui.LightInfluence = 0
	gui.Brightness = 1.6 -- a little over 1, so bloom catches it
	gui.AlwaysOnTop = false
	gui.Enabled = false
	gui.Parent = anchor
	-- (no CanvasGroup: they are known to glitch inside BillboardGuis, so the
	-- pieces are faded one by one, see updateStar)
	local holder = Instance.new("Frame")
	holder.Size = UDim2.fromScale(1, 1)
	holder.BackgroundTransparency = 1
	holder.Parent = gui
	local glow = Instance.new("Frame")
	glow.AnchorPoint = Vector2.new(0.5, 0.5)
	glow.Position = UDim2.fromScale(0.5, 0.5)
	glow.Size = UDim2.fromScale(0.62, 0.62)
	glow.BackgroundColor3 = Color3.fromHex("#FFE8A0")
	glow.BorderSizePixel = 0
	local glowGradient = Instance.new("UIGradient")
	glowGradient.Type = Enum.GradientType.Radial
	glowGradient.Transparency = GLOW_FADE
	glowGradient.Parent = glow
	glow.Parent = holder
	local pieces = { glow }
	local rng = Random.new(view.nailPoint.Position.X * 13)
	for i = 0, STAR_RAYS - 1 do
		local long = i % 2 == 0
		local angle = 360 * i / STAR_RAYS + rng:NextNumber(-5, 5)
		local length = (if long then 0.5 else 0.3) * rng:NextNumber(0.85, 1)
		for _, blade in STAR_TAPER do
			local width = blade[2] * (if long then 1 else 0.82)
			table.insert(pieces, starBlade(holder, angle, length * blade[1], width))
		end
	end
	return { anchor = anchor, gui = gui, holder = holder, pieces = pieces, start = 0, across = 0 }
end

-- Pops the star out behind the nail head and fades it: bigger for a Perfect
-- than a Good, and bigger again the harder the hit (and for the last blow
-- on a nail). It turns a little each time, so no two look the same.
local function popStar(view: View, quality: string, power: number, completed: boolean)
	local across = (STAR_STUDS :: any)[quality] :: number?
	if not across then
		return
	end
	local star = view.star
	if not star then
		star = buildStar(view)
		view.star = star
	end
	star.across = across * (1 + STAR_GROW * power) * (if completed then 1.25 else 1)
	star.start = os.clock()
	star.anchor.CFrame = CFrame.new(view.head.Position + Vector3.new(0, 0, -STAR_BEHIND))
	star.holder.Rotation = math.random() * 360 / STAR_RAYS
	star.gui.Enabled = true
end

-- Each frame while a star shows: open it out, hold, fade it, then hide it.
local function updateStar(view: View, now: number)
	local star = view.star
	if not star or not star.gui.Enabled then
		return
	end
	local t = now - star.start
	if t >= STAR_POP + STAR_HOLD + STAR_FADE then
		star.gui.Enabled = false
		return
	end
	local open = math.clamp(t / STAR_POP, 0, 1)
	local size = star.across * (STAR_FROM + (1 - STAR_FROM) * (1 - (1 - open) ^ 2))
	star.gui.Size = UDim2.fromScale(size, size)
	local fade = math.clamp((t - STAR_POP - STAR_HOLD) / STAR_FADE, 0, 1) ^ 2
	for _, piece in star.pieces do
		piece.BackgroundTransparency = fade
	end
end

local function playImpact(view: View, slam: Slam, bend: number)
	slam.impacted = true
	local P = view.nailPoint.Position
	local power = slam.power
	-- a miss comes down on the block beside the nail
	local impactPoint = if slam.quality == "Miss"
		then P + Vector3.new(slam.x * Config.SWAY_HALF_WIDTH, 0, 0)
		else view.head.Position
	burst(view, impactPoint, slam.quality, power)
	if slam.quality ~= "Miss" and not slam.snapped then
		spurt(view, slam.quality, power, slam.completed)
	end
	local clean = slam.quality == "Perfect" or slam.quality == "Good"
	if clean and not slam.snapped then
		popStar(view, slam.quality, power, slam.completed)
	end
	if (clean and power > 0.2) or slam.completed then
		shockRing(view, Vector3.new(impactPoint.X, P.Y + 0.03, P.Z), power)
	end
	if slam.snapped and not view.snapShown then
		view.snapShown = true
		flingNailTop(view, bend)
	end
	local material = shownMaterial(view)
	if slam.isLocal and slam.training then
		RunController.addShake(0.05)
		strikeSound(material, 1, 0.75)
	elseif slam.isLocal then
		RunController.impact(slam.quality, power, slam.snapped, slam.completed)
		if slam.snapped then
			Sounds.play("tink", 0.9)
			Sounds.play("snap", 1)
		elseif slam.quality == "Perfect" then
			strikeSound(material, 1.05 - 0.1 * power, 1)
			Sounds.play("perfect", 1 + 0.15 * power)
		elseif slam.quality == "Miss" then
			-- straight into the block beside the nail
			Sounds.play(Sounds.hitCue(material.impact), 0.8)
		else
			strikeSound(material, 0.95, 0.9)
		end
		if power > 0.5 and not slam.snapped then
			Sounds.play("thump", 1, power) -- a deep thud under hard hits
		end
	end
end

-- There's no cooldown, so a swing can start while the last one is still
-- moving: it starts from wherever the hammer is, and a swing that hadn't
-- landed yet lands now.
function startSlam(
	view: View,
	x: number,
	quality: string,
	snapped: boolean,
	isLocal: boolean,
	strength: number,
	completed: boolean,
	training: boolean?
)
	local now = os.clock()
	local previous = view.slam
	if previous and not previous.impacted then
		playImpact(view, previous, view.shownBend)
	end
	local power = powerOf(strength)
	local downTime = lerp(DOWN_TIME, power)
	view.heldDepth, view.heldBend, view.holdUntil = view.shownDepth, view.shownBend, now + downTime
	view.slam = {
		start = now,
		x = x,
		fromX = view.lastX,
		fromPhi = view.lastPhi,
		quality = quality,
		impacted = false,
		isLocal = isLocal,
		snapped = snapped,
		completed = completed,
		training = training == true,
		power = power,
		downTime = downTime,
		windup = lerp(WINDUP, power),
		overshoot = lerp(OVERSHOOT, power),
		settleTime = lerp(SETTLE_TIME, power),
	}
end

local function updateView(view: View, now: number, serverNow: number)
	local visual = readVisual(view)
	local dt = if view.lastNow > 0 then math.min(now - view.lastNow, 0.1) else 0
	view.lastNow = now

	-- Nail finished (new material): sits flush, the block splits, then the
	-- next block and nail drop in.
	if visual.materialIndex ~= view.lastMaterial then
		if visual.materialIndex > view.lastMaterial and visual.active then
			view.splitMaterial = view.lastMaterial
			view.splitAt = math.max(now, view.holdUntil) + FLUSH_TIME
			view.flushUntil = view.splitAt
			view.dropStart = view.splitAt + NEXT_BLOCK_DELAY
		end
		view.lastMaterial = visual.materialIndex
	end
	refreshDecor(view)
	if view.splitAt > 0 and now >= view.splitAt then
		view.splitAt = 0
		splitBlock(view, now)
	end
	animateSplit(view, now)

	-- A flush practice nail pops out and a fresh one goes in.
	if view.trainResetAt > 0 and now >= view.trainResetAt then
		view.trainResetAt = 0
		view.trainDepth = 0
		popNail(view)
		visual = readVisual(view)
	end

	-- Nail
	local depth, bend = visual.depth, visual.bend
	if now < view.holdUntil then
		depth, bend = view.heldDepth, view.heldBend
	elseif now < view.flushUntil then
		depth, bend = 1, view.heldBend * 0.3
	end
	local dropOffset = 0
	local nailHidden = false
	if view.dropStart > 0 and now >= view.flushUntil then
		local k = (now - view.dropStart) / DROP_TIME
		if k < 0 then
			nailHidden = true -- between the split and the next block
		elseif k < 1 then
			dropOffset = DROP_HEIGHT * (1 - smooth(k))
			poseDropBlock(view, dropOffset)
		else
			view.dropStart = 0
			landBlock(view)
		end
	end

	local slam = view.slam
	local snappedNow = visual.snapped and not (slam and not slam.impacted)
	poseNail(view, depth, bend, snappedNow, dropOffset, nailHidden)
	view.shownDepth, view.shownBend = depth, bend
	if not visual.snapped then
		view.snapShown = false
	end

	-- Keep the pivot level with the nail head, so a hit lands with the handle
	-- flat and the raised hammer hovers the same distance above any depth.
	local nailTop = nailTopY(depth, bend, snappedNow)
	local gripTarget = nailTop + view.faceOffset
	if view.gripY < 0 then
		view.gripY = gripTarget
	else
		view.gripY += (gripTarget - view.gripY) * (1 - math.exp(-dt * 10))
	end

	-- Hammer sway, with a short blend whenever the sway restarts
	local swayKey = `{visual.active}|{visual.swayStart}|{visual.swayPeriod}`
	local rawX = swayX(visual, serverNow)
	if swayKey ~= view.swayKey then
		view.swayKey = swayKey
		view.blendOffset = view.lastX - rawX -- ~0 for a combo speed change
		view.blendStart = now
	end
	local blend = (now - view.blendStart) / BLEND_TIME
	local x = if blend < 1 then rawX + view.blendOffset * (1 - smooth(blend)) else rawX

	updateStar(view, now)

	-- The impact flash dies away fast.
	local flashLeft = 1 - (now - view.flashAt) / FLASH_TIME
	if flashLeft > 0 then
		view.flash.Brightness = view.flashPower * flashLeft
	elseif view.flash.Enabled then
		view.flash.Enabled = false
	end

	local phiReady = REST_PHI
	if not visual.active then
		phiReady += 0.012 * math.sin(now * 2 + view.nailPoint.Position.X)
	end
	local phi = phiReady

	local smearing = false
	if slam then
		local elapsed = now - slam.start
		local downTime = slam.downTime
		-- A hit lands on the nail as currently shown (so the hammer follows it
		-- down when it's driven in). A miss comes all the way down onto the
		-- block beside the nail.
		local phiImpact = impactPhi(view, if slam.quality == "Miss" then 0 else nailTop)
		local xRest = x
		if elapsed < downTime + slam.settleTime + UP_TIME then
			x, phi = slamPose(slam, elapsed, phiImpact, phiReady, xRest)
			if elapsed < downTime + SMEAR_SPAN then
				smearing = true
				local frame = hammerFrame(view, x * Config.SWAY_HALF_WIDTH, phi)
				updateSmear(view, slam, elapsed, phiImpact, phiReady, xRest, frame)
			end
		else
			view.slam = nil
		end

		if not slam.impacted and elapsed >= downTime then
			playImpact(view, slam, visual.bend)
		end
	end
	if not smearing and view.smear then
		hideSmear(view.smear)
	end

	view.lastX = x
	view.lastPhi = phi
	poseHammer(view, x * Config.SWAY_HALF_WIDTH, phi, now)
end

---------------------------------------------------------------------------
-- Local strikes (predicted)
---------------------------------------------------------------------------
local function onLocalStrike(outcome: StrikeOutcome)
	for station, view in views do
		if isMine(station) then
			startSlam(
				view,
				outcome.hammerX,
				outcome.quality,
				outcome.snapped,
				true,
				outcome.strength,
				outcome.nailCompleted
			)
			Sounds.play("whoosh", 1.2)
		end
	end
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
function StationRenderer.init()
	visualsFolder = Instance.new("Folder")
	visualsFolder.Name = "ClientBenchVisuals"
	visualsFolder.Parent = Workspace
	State.Struck:Connect(onLocalStrike)
	-- A hammer's Creator Store model has arrived: swap it onto the benches.
	HammerModel.LibraryChanged:Connect(function()
		for _, view in views do
			buildHammer(view)
		end
	end)
	-- Your bench changed: only your own hammer carries close-up detail.
	localPlayer:GetAttributeChangedSignal("Station"):Connect(function()
		for _, view in views do
			buildHammer(view)
		end
	end)
end

function StationRenderer.start()
	local stations = Workspace:WaitForChild("Stations")
	for _, station in stations:GetChildren() do
		task.spawn(addStation, station)
	end
	stations.ChildAdded:Connect(addStation)
	stations.ChildRemoved:Connect(removeStation)

	RunService.RenderStepped:Connect(function()
		local now = os.clock()
		local serverNow = Workspace:GetServerTimeNow()
		for _, view in views do
			updateView(view, now, serverNow)
		end
	end)
end

return StationRenderer
