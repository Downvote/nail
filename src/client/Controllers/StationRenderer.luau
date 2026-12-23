--!strict
-- Draws every bench's nail and swinging hammer locally. Other players'
-- benches render from replicated attributes; your own bench renders from the
-- predicted bench so strikes feel instant.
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
local Boss = require(Shared.Logic.Boss)
local PaintWait = require(Shared.Logic.PaintWait)
local Bevel = require(Shared.Bevel)
local BlockLooks = require(Shared.BlockLooks)
local SlabSkin = require(Shared.SlabSkin)
local MaterialLive = require(Shared.MaterialLive)
local State = require(script.Parent.Parent.State)
local HammerModel = require(script.Parent.Parent.HammerModel)
local LiveLook = require(script.Parent.Parent.LiveLook)
local Surface = require(script.Parent.Parent.Surface)
local MaterialAura = require(script.Parent.Parent.MaterialAura)
local RunController = require(script.Parent.RunController)
local Ambience = require(script.Parent.Ambience)
local TexturePreload = require(script.Parent.TexturePreload)
local BenchSounds = require(script.Parent.Parent.Sounds)

-- AUTO works on while you are out on your plot: the bench isn't heard there
local Sounds = {}
function Sounds.play(name: string, pitch: number?, volume: number?)
	if not State.outside then
		BenchSounds.play(name, pitch, volume)
	end
end
function Sounds.hit(material: Types.MaterialDef, pitch: number?, volume: number?)
	if not State.outside then
		BenchSounds.hit(material, pitch, volume)
	end
end

type StrikeOutcome = Types.StrikeOutcome
type MaterialDef = Types.MaterialDef
type Detail = BlockLooks.Detail

local HANDLE_LENGTH = 6
local HOVER = 1.25 -- raised gap above the nail head
-- The handle comes back from the head off to the right and a little toward
-- the camera, turned this far from pointing straight at the camera, as if in
-- the player's own hand.
local HANDLE_YAW = math.rad(72)
-- Raised, the hammer is cocked back like the render's: the head tipped this
-- far over toward the nail, face down and to the left, the handle falling
-- away steeply to the lower right. The tip grows with the handle's lift and
-- is gone when the face lands flat (see headTilt).
local REST_PHI = math.asin(HOVER / HANDLE_LENGTH)
local REST_TILT = math.rad(34)
local TO_HEAD = Vector3.new(-math.sin(HANDLE_YAW), 0, -math.cos(HANDLE_YAW)) -- level, grip to head
local HAMMER_SIDE = Vector3.new(TO_HEAD.Z, 0, -TO_HEAD.X)
-- The hammer's turn with its head tipped `tilt` toward the nail. Hammer
-- space: X from the face to the back of the head, Y across it, Z down the
-- handle toward the grip.
local function hammerTurn(tilt: number): CFrame
	local c, s = math.cos(tilt), math.sin(tilt)
	return CFrame.fromMatrix(
		Vector3.zero,
		Vector3.new(-TO_HEAD.X * s, c, -TO_HEAD.Z * s),
		HAMMER_SIDE
	)
end
-- Out of the way of the slabs: from just before a finished block bursts
-- until the next one has landed, the hammer is drawn back toward the camera,
-- clear of the plank's front by CLEAR_MARGIN, so neither the halves (which
-- drift toward the camera as they fly) nor the block dropping in pass
-- through it, and lowered a little (CLEAR_SINK as far as it comes back) so
-- it stays about where it was on screen. Then it goes back over the new nail.
local CLEAR_LEAD = 0.15 -- seconds before the burst it starts back
local CLEAR_MARGIN = 0.8 -- studs between the plank's front and the hammer's back
local CLEAR_SINK = 0.2 -- studs down per stud drawn back
local CLEAR_IN, CLEAR_OUT = 12, 7 -- easing rates (1/s) out of the way and back
-- A short, chunky steel nail, as on the sheet: a faceted octagonal head (a
-- flat top facet, a bright bevelled rim, upright sides and an underside
-- tapering in to the shank) on a square shank turned corner-on to the camera
-- that tapers down its length to a pyramid point (see nailPieces). Only the
-- look: the strike contact radius is Config.NAIL_HEAD_RADIUS. The nail is
-- drawn shorter than the logic's Config.NAIL_EXPOSED (NAIL_LOOK of it) and
-- leans further to make up for it, so its head is still exactly where the
-- logic says (see nailLean).
local NAIL_LOOK = 0.55
local SHAFT_LENGTH = Config.NAIL_EXPOSED * NAIL_LOOK + 0.5
local NECK_THICKNESS = 0.12 -- the head's underside
local HEAD_THICKNESS = 0.2 -- its sides and bevelled rim
local HEAD_CENTER = NECK_THICKNESS + HEAD_THICKNESS / 2 -- up the nail from the shank's top
local HEAD_FLATS = 0.9 -- the head's octagon, across flats
local HEAD_SIDES = 0.11 -- how tall its upright sides are
local TOP_FLATS = 0.62 -- the flat top facet, across flats
local NECK_FLATS = 0.6 -- where the underside meets the shank, across flats
local SHANK_TOP = 0.4 -- the shank's side under the head
local SHANK_TIP = 0.3 -- and where the point begins
local POINT_LENGTH = 0.32
local STUB = 0.3 -- what's left standing of a snapped nail
-- Mid-grey steel, a shade darker than the light courtyard behind it so it
-- stands out.
local NAIL_COLOR = Color3.fromHex("#71757F")
local NAIL_LIGHT = Color3.fromHex("#9FA4B0") -- the rim and top facet catch the light
local NAIL_DARK = Color3.fromHex("#53575F") -- the underside doesn't
local NAIL_SHINE = 0.1 -- a glint of the sky, not enough to wash it out
local NAIL_OVERLAP = 0.004 -- pieces run this far into their neighbours, so no faces coincide
local POINT_PLATE = 0.02 -- the point's faces are plates this thick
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
-- Finishing a nail: it sits flush, then the block bursts into two halves
-- that fly apart and tumble off the bench under real physics, and the next
-- block and nail fall in, speeding up all the way down, and land with a
-- thump, a couple of little bounces and dust puffing out from under them.
local FLUSH_TIME = 0.35
local SPLIT_LIFE = 1.7 -- how long the halves tumble before they're gone
local SPLIT_FADE_TIME = 0.45 -- the last of which they fade over
local SPLIT_GRAVITY = 0.55 -- the share of the world's gravity the halves feel, so they arc rather than drop
local SPLIT_OUT = { 9, 13 } -- studs/s each half flies out along the plank
local SPLIT_UP = { 13, 18 } -- and up
local SPLIT_TOWARD = { -1, 2 } -- and toward the camera (no faster, so they stay behind the drawn-back hammer, CLEAR_MARGIN)
local SPLIT_SPIN = { 7, 12 } -- rad/s it tips over, broken end up
local NEXT_BLOCK_DELAY = 0.3 -- after the split
-- The Domino augment's second slab: how much faster it goes up than the one
-- it stood on (studs/s), and how long after that one it is heard (seconds).
local DOMINO_KICK = 5
local DOMINO_BEAT = 0.09
-- The Slab Chute's sweep (AUTO with the chute on). The broken halves don't
-- fly off under physics here, where the next slab is there at once and they
-- caught on it or piled up on the bench (request: "the old slab parts
-- disappearing instead of getting stuck"): they slide apart, tip, shrink
-- and fade where they are. The next slab pops in with a flash and dust.
local SWEEP_TIME = 0.32 -- the halves are gone after this
local SWEEP_OUT = 1.3 -- studs each half slides out along the plank
local SWEEP_TILT = 0.45 -- radians it tips, broken end up
local APPEAR_TIME = 0.26 -- the next slab grows to full size over this
local APPEAR_FROM = 0.72 -- its size as it starts (its foot stays on the plank)
local APPEAR_FLASH = 0.22 -- its white flash fades over this
local APPEAR_WHITE = Color3.fromHex("#FFF4DC")
-- On your own bench the block there when you join, and each new hammer, wait
-- unseen for their paint (Client.Controllers.TexturePreload) at most this
-- long: drawn before its images are in, a painted part shows bare white,
-- and under the yard's light on the bench (BenchTone's gain) that blooms.
local PAINT_WAIT = 10
local DROP_HEIGHT = 6
local DROP_GRAVITY = 90 -- studs/s²: a quick fall that speeds up all the way down
local DROP_HOPS = { 0.16, 0.045 } -- the little bounces after it lands, in studs
-- A lost nail (snapped, or torn out) stands as a jagged stub this long
-- after the blow, then its block splits like a finished one's and the next
-- material drops in: most of the extra breather the logic gives it
-- (Config.SNAP_BREATHER), so the next block still lands before the swing.
local LOST_HOLD = FLUSH_TIME + 0.75 * Config.SNAP_BREATHER

-- Impacts
local SPARK_COLORS = ColorSequence.new(Color3.fromHex("#FFF1C9"), Color3.fromHex("#FF7A1F"))
local SPARKLE = "rbxasset://textures/particles/sparkles_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local FLASH_TIME = 0.09
-- A blow that misses the nail throws up a soft grey puff where it lands, the
-- sheet's Miss Dust (whatever the block is made of).
local MISS_DUST = ColorSequence.new(Color3.fromHex("#CDBABD"), Color3.fromHex("#9F8C93"))
-- A Perfect hit sets golden four-point twinkles (Ambience's) popping round
-- the nail head, the sheet's Perfect Sparkle: where each sits from the head
-- (studs, in the camera's plane, a little toward it), how many studs across
-- it swells, and how long after the hit it starts. They keep below the
-- hammer's handle, and mostly right of the head.
type SparkleSpot = { offset: Vector3, size: number, delay: number }
local SPARKLE_SPOTS: { SparkleSpot } = {
	{ offset = Vector3.new(1.15, 0.6, 0.5), size = 0.8, delay = 0 },
	{ offset = Vector3.new(-0.55, -0.3, 0.5), size = 0.45, delay = 0.015 },
	{ offset = Vector3.new(0.6, 0.15, 0.55), size = 0.25, delay = 0.025 },
	{ offset = Vector3.new(1.75, 0, 0.45), size = 0.35, delay = 0.035 },
	{ offset = Vector3.new(2, 0.9, 0.45), size = 0.3, delay = 0.045 },
}
local SPARKLE_LIFE = 0.2 -- each one's swell and fade
local SPARKLE_GLOW = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.45),
	NumberSequenceKeypoint.new(0.5, 0.8),
	NumberSequenceKeypoint.new(1, 1),
})
local MAX_CHIPS = 70 -- loose debris pieces alive at once, across all benches
local CHIP_LIFE = 1.4
-- Where the nail enters the block, every blow that drives it squeezes out a
-- spurt: a jet of grit and dust to each side, leaning out low and a little
-- toward the camera, and a few splinters that skip across the plank.
-- Bench hammers are drawn this much darker than in the menus: in the sunlit
-- yard, under the scene's grade, their pale metals and woods washed out
-- against the light courtyard behind them.
local HAMMER_SHADE = 0.7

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
	pausedAt: number,
	level: number, -- the nail being driven (finishing or losing one moves this on)
	lost: number, -- the last nail lost (0: none)
	swept: number, -- the last slab the Slab Chute swept off (0: none)
	material: string,
	boss: Types.BossState?, -- your own fight, when there is one
}

-- A boss fight's other two nails (the bench's own nail is the middle one),
-- and what marks the nail to hit: the whole nail lit up (a Highlight over
-- every piece of it, with a light at its head), pulsing on a target and a
-- flash per nail while a pattern shows.
type SideNail = {
	model: Model, -- the nail's pieces, together so one Highlight covers them
	parts: { BasePart },
	offsets: { CFrame },
	cframes: { CFrame },
	head: { BasePart },
	shank: { BasePart },
	frame: CFrame,
	shown: number,
}
type BossRig = {
	sides: { [number]: SideNail }, -- nails 1 and 3
	glows: { Part },
	lights: { PointLight },
	highlights: { Highlight }, -- one over each whole nail
	lit: { number }, -- each glow's brightness last frame (0..1)
	tops: { number }, -- each head's top above the block, as last drawn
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
	body: BasePart, -- the plain box it rides on, welded, tumbling under physics
}

type Split = {
	start: number,
	halves: { SplitHalf },
}

-- One piece the Slab Chute sweeps away: anchored, posed each frame.
type SweepPiece = {
	box: Bevelled,
	sizes: { Vector3 }, -- each part's full size
	floors: { number }, -- and the clearness it starts at
	from: CFrame,
	side: number, -- -1 the left half, 1 the right, 0 the nail
}

type Sweep = {
	start: number,
	pieces: { SweepPiece },
}

type Jet = {
	at: Attachment,
	grit: ParticleEmitter,
	dust: ParticleEmitter,
}

-- The Perfect sparkle's twinkles round one bench's nail (built on its first
-- Perfect and reused).
type Twinkle = {
	gui: BillboardGui,
	holder: Frame,
	scale: UIScale, -- its swell
	spot: SparkleSpot,
	spin: number, -- degrees it turns over its life
}

type Sparkles = {
	anchor: Part, -- at the nail head when they popped
	twinkles: { Twinkle },
	start: number, -- os.clock() of the last pop (0: none showing)
}

-- One piece of the nail, in nail space (see nailPieces).
type NailPiece = {
	className: "Part" | "WedgePart",
	cylinder: boolean,
	size: Vector3,
	offset: CFrame,
	color: Color3,
	head: boolean, -- part of the head (it flies off when the nail snaps)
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

type DebrisChip = {
	part: BasePart,
	under: number, -- it hides once less of the nail than this stands out (the head is over it)
	shown: boolean,
}
type Debris = { material: string, chips: { DebrisChip } }

type View = {
	station: Model,
	nailPoint: BasePart,
	folder: Folder,
	-- the nail's pieces, posed together each frame from one nail frame
	nailModel: Model, -- holds nailParts, so a boss fight can light the whole nail
	nailParts: { BasePart },
	nailOffsets: { CFrame },
	nailCFrames: { CFrame },
	nailHead: { BasePart },
	nailShank: { BasePart },
	nailFrame: CFrame, -- where the nail was last drawn (the shank's top, along the nail)
	nailShown: number, -- 2 whole, 1 head gone, 0 hidden (-1 before the first frame)
	boss: BossRig?, -- built while your own bench fights a boss
	bossStruck: number, -- the boss nail the last blow came down on
	fx: Attachment, -- sparks and the flash, at the point of impact
	groundFx: Attachment, -- dust, where something meets the block
	missFx: Attachment, -- where a missed blow landed
	landFx: Attachment, -- moved round the edges of a block landing
	sparks: ParticleEmitter,
	dust: ParticleEmitter,
	missDust: ParticleEmitter,
	landDust: ParticleEmitter,
	jets: { Jet }, -- the spurt where the nail enters the block
	flash: PointLight,
	flashAt: number,
	flashPower: number, -- peak brightness of the current flash
	rings: number, -- shock rings alive
	star: Star?, -- the impact star (built on the first clean hit)
	sparkles: Sparkles?, -- the Perfect sparkle (built on the first Perfect)
	hammer: HammerModel.Built?,
	hammerKey: string,
	-- your own bench's next hammer, built but unseen until its paint is in
	-- (the one before it stays meanwhile)
	nextHammer: HammerModel.Built?,
	nextLooks: { TexturePreload.Look }, -- the looks it wears (Client.HammerModel's basic hammer)
	nextFinal: boolean, -- false while it is a stand-in for the basic hammer
	nextUntil: number, -- when it shows all the same
	smear: Smear?,
	faceOffset: number, -- head centre to striking face
	slam: Slam?,
	lastPhi: number,
	lastSeq: number,
	-- finishing a nail: the real block hides (the server has already dressed
	-- it as the next material) while a copy of the finished one stands in,
	-- bursts into halves, and a copy of the next block drops in
	block: BasePart?,
	blockConn: RBXScriptConnection?, -- keeps detail the server adds hidden with it
	blockShown: boolean,
	board: BasePart?, -- the plank under the block
	base: BasePart?, -- and the wide one under that
	-- close-up detail (your own bench only; see Surface)
	blockDecor: { SurfaceGui },
	decorMaterial: string, -- the material it was drawn for ("": none)
	-- the material's own small effects round the resting block (MaterialFx)
	aura: MaterialAura.Aura?,
	auraMaterial: string, -- the material they're for ("": none)
	auraBlock: BasePart?, -- and the block they were placed from
	boardDecor: { SurfaceGui },
	baseDecor: { SurfaceGui },
	splitAt: number,
	splitMaterial: string,
	splits: { Split }, -- halves still tumbling (a new pair can burst before the last is gone)
	sweeps: { Sweep }, -- halves the Slab Chute is still sweeping away
	appear: Model?, -- holds the next slab while it pops in (Slab Chute)
	appearGlow: Highlight?, -- its flash
	appearSizes: { Vector3 }, -- its parts' full sizes
	holdBlock: Bevelled?, -- the finished block, standing in until it splits
	dropBlock: Bevelled?,
	dropLanded: boolean, -- the next block has touched down (it may still bounce)
	quickDrop: boolean, -- the Slab Chute swept the last one off: the next block is there at once
	lastMaterial: string,
	lastLevel: number,
	-- what the nail showed last frame, and what to keep showing until impact
	shownDepth: number,
	shownBend: number,
	heldDepth: number,
	heldBend: number,
	holdUntil: number,
	flushUntil: number,
	dropStart: number,
	dropGo: boolean, -- the next block has started to fall (its paint is in, or it can't wait)
	-- the block there when you joined: whether it has been checked yet, and
	-- while it waits for its paint, when it drops in all the same (0: not waiting)
	openingMaterial: string,
	openingUntil: number,
	snapShown: boolean,
	domino: string?, -- the slab a Domino broke along with the finished one (until they split)
	lostHold: boolean, -- the block standing in is a lost nail's: its stub shows until it splits
	-- smooth hammer jumps when the sway is re-timed (a new nail, the bench
	-- held, a server correction): the jump fades out, the motion is never
	-- delayed
	swayKey: string,
	blendOffset: number,
	blendStart: number,
	lastX: number,
	-- the ring of debris round where the nail goes in (your own bench only)
	debris: Debris?,
	-- the hammer's pivot height follows the nail head (negative until the first frame)
	gripY: number,
	lastNow: number,
	-- drawn back out of the slabs' way (CLEAR_*): how far its parts reach
	-- back from the head's centre at rest, how far drawn back it is (0..1),
	-- since when, and the offset that makes
	hammerReach: number,
	clear: number,
	clearSince: number,
	clearOffset: Vector3,
}

local StationRenderer = {}

local localPlayer = Players.LocalPlayer
local views: { [Model]: View } = {}
local visualsFolder: Folder
local liveChips = 0

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local materialEnum = BlockLooks.materialEnum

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
	if isMine(station) and run then
		return {
			active = run.active,
			depth = run.depth,
			bend = run.bend,
			swayStart = run.swayStart,
			swayPeriod = run.swayPeriod,
			pausedAt = run.pausedAt,
			level = run.level,
			lost = run.lost,
			swept = run.swept or 0,
			material = run.material,
			boss = run.boss,
		}
	end
	return {
		active = attr(station, "Active", false),
		depth = attr(station, "Depth", 0),
		bend = attr(station, "Bend", 0),
		swayStart = attr(station, "SwayStart", 0),
		swayPeriod = attr(station, "SwayPeriod", 2.6),
		pausedAt = attr(station, "PausedAt", 0),
		level = attr(station, "Level", 1),
		lost = attr(station, "Lost", 0),
		swept = attr(station, "Swept", 0),
		material = attr(station, "Material", Config.MATERIALS[1].id),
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
-- The nail's pieces in nail space: Y up the nail from where the shank meets
-- the head's underside, Z toward the camera. The shank is a square core
-- with a long thin wedge on each face, thickest under the head, so it
-- tapers; its point is a pyramid, each face two right-angled plates either
-- side of its middle line. The head's underside and its bevelled rim are
-- each a round core ringed by eight wedges, one on each of the octagon's
-- sides (each as wide as its side is halfway up, so where neighbours meet
-- they miss or overlap by a hair); its upright sides are an octagonal prism.
-- Its top is NECK_THICKNESS + HEAD_THICKNESS up, as nailTopY says.
local function nailPieces(): { NailPiece }
	local pieces: { NailPiece } = {}
	local function add(
		className: "Part" | "WedgePart",
		size: Vector3,
		offset: CFrame,
		color: Color3,
		head: boolean,
		cylinder: boolean?
	)
		table.insert(pieces, {
			className = className,
			cylinder = cylinder == true,
			size = size,
			offset = offset,
			color = color,
			head = head,
		})
	end
	local eps = NAIL_OVERLAP
	local up = Vector3.yAxis
	local side = math.tan(math.pi / 8) -- an octagon's side over its width across flats

	-- The shank. A WedgePart thins toward its +Y and stands on its +Z face:
	-- here +Y runs down the nail and +Z points in.
	local body = SHAFT_LENGTH - POINT_LENGTH
	local thick = (SHANK_TOP - SHANK_TIP) / 2
	add(
		"Part",
		Vector3.new(SHANK_TIP, body + eps, SHANK_TIP),
		CFrame.new(0, (eps - body) / 2, 0) * CFrame.Angles(0, math.pi / 4, 0),
		NAIL_COLOR,
		false
	)
	for j = 0, 3 do
		local a = math.pi / 4 + j * math.pi / 2
		local out = Vector3.new(math.sin(a), 0, math.cos(a))
		local centre = out * (SHANK_TIP / 2 + thick / 2 - eps) + up * (eps - (body + eps) / 2)
		add(
			"WedgePart",
			Vector3.new((SHANK_TOP + SHANK_TIP) / 2, body + eps, thick),
			CFrame.fromMatrix(centre, up:Cross(out), -up, -out),
			NAIL_COLOR,
			false
		)
	end
	-- The point. A WedgePart's right angle is at its (-Y, +Z) edge: put it on
	-- the middle of the face's base, +Y up the slant to the tip, -Z out to a
	-- corner of the base, and its outer face on the pyramid's face.
	local half = SHANK_TIP / 2
	local apex = -up * SHAFT_LENGTH
	for j = 0, 3 do
		local a = math.pi / 4 + j * math.pi / 2
		local out = Vector3.new(math.sin(a), 0, math.cos(a))
		local along = up:Cross(out)
		local mid = out * half - up * body
		local slant = apex - mid
		local ey = slant.Unit
		local normal = ey:Cross(along).Unit
		if normal:Dot(out) < 0 then
			normal = -normal
		end
		for _, toward in { -1, 1 } do
			local ez = -along * toward
			local ex = ey:Cross(ez)
			local outward = if ex:Dot(normal) > 0 then 1 else -1
			local hx, hy, hz = POINT_PLATE / 2, slant.Magnitude / 2, half / 2
			local centre = mid - ex * (outward * hx) + ey * hy - ez * hz
			add(
				"WedgePart",
				Vector3.new(POINT_PLATE, 2 * hy, 2 * hz),
				CFrame.fromMatrix(centre, ex, ey, ez),
				NAIL_COLOR,
				false
			)
		end
	end

	-- The head's underside, sloping in from its sides to the shank.
	local drop = (HEAD_FLATS - NECK_FLATS) / 2
	add(
		"Part",
		Vector3.new(NECK_THICKNESS + eps, NECK_FLATS, NECK_FLATS),
		CFrame.new(0, (NECK_THICKNESS + eps) / 2, 0) * CFrame.Angles(0, 0, math.pi / 2),
		NAIL_DARK,
		true,
		true
	)
	for k = 0, 7 do
		local a = k * math.pi / 4
		local out = Vector3.new(math.sin(a), 0, math.cos(a))
		local centre = out * (NECK_FLATS / 2 + drop / 2 - eps) + up * ((NECK_THICKNESS + eps) / 2)
		add(
			"WedgePart",
			Vector3.new((HEAD_FLATS + NECK_FLATS) / 2 * side, NECK_THICKNESS + eps, drop),
			CFrame.fromMatrix(centre, up:Cross(out), -up, -out),
			NAIL_DARK,
			true
		)
	end
	-- Its upright sides: a box chamfered along Y into a regular octagon, a
	-- flat facing the camera.
	local sidesAt = CFrame.new(0, NECK_THICKNESS + HEAD_SIDES / 2, 0)
	for _, piece in
		Bevel.pieces(
			Vector3.new(HEAD_FLATS, HEAD_SIDES, HEAD_FLATS),
			"Y",
			HEAD_FLATS / (2 + math.sqrt(2))
		)
	do
		add(piece.className, piece.size, sidesAt * piece.offset, NAIL_COLOR, true)
	end
	-- The bevelled rim, sloping up and in to the flat top facet (the round
	-- core's top). These wedges thin upward: +Y up the nail, +Z in.
	local rise = HEAD_THICKNESS - HEAD_SIDES
	local from = NECK_THICKNESS + HEAD_SIDES - eps
	add(
		"Part",
		Vector3.new(rise + eps, TOP_FLATS, TOP_FLATS),
		CFrame.new(0, from + (rise + eps) / 2, 0) * CFrame.Angles(0, 0, math.pi / 2),
		NAIL_LIGHT,
		true,
		true
	)
	local rim = (HEAD_FLATS - TOP_FLATS) / 2
	for k = 0, 7 do
		local a = k * math.pi / 4
		local out = Vector3.new(math.sin(a), 0, math.cos(a))
		local centre = out * (TOP_FLATS / 2 + rim / 2 - eps) + up * (from + (rise + eps) / 2)
		add(
			"WedgePart",
			Vector3.new((HEAD_FLATS + TOP_FLATS) / 2 * side, rise + eps, rim),
			CFrame.fromMatrix(centre, -up:Cross(out), up, -out),
			NAIL_LIGHT,
			true
		)
	end
	return pieces
end

local NAIL = nailPieces()

local function nailPart(piece: NailPiece, parent: Instance): BasePart
	local part: BasePart = if piece.className == "WedgePart"
		then Instance.new("WedgePart")
		else Instance.new("Part")
	if piece.cylinder then
		(part :: Part).Shape = Enum.PartType.Cylinder
	end
	part.Name = if piece.head then "NailHead" else "NailShank"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Size = piece.size
	part.Material = Enum.Material.Metal
	part.Color = piece.color
	part.Reflectance = NAIL_SHINE
	part.Parent = parent
	return part
end

-- The painted nail (tools/slabs/nail.py): its head and shank as MeshParts,
-- uploaded with the block's and placed by Server.Systems.SlabMeshes in the
-- nail's own frame (Y up from the shank's top, as nailPieces), wearing
-- ReplicatedStorage.NailLook. Once they are there they take the part-built
-- pieces' place (same arrays, so everything that moves or hides the nail
-- moves or hides them); until then, or without them, the pieces stay.
local NAIL_MESHES = { { name = "NailHead", head = true }, { name = "NailShank", head = false } }

local function wearNailMeshes(view: View): boolean
	local folder = ReplicatedStorage:FindFirstChild(SlabSkin.MESHES)
	local look = ReplicatedStorage:FindFirstChild("NailLook")
	if not folder or not look or not look:IsA("SurfaceAppearance") then
		return false
	end
	local sources: { MeshPart } = {}
	for _, spec in NAIL_MESHES do
		local source = folder:FindFirstChild(spec.name)
		if not source or not source:IsA("MeshPart") then
			return false
		end
		table.insert(sources, source)
	end
	for _, part in view.nailParts do
		part:Destroy()
	end
	table.clear(view.nailParts)
	table.clear(view.nailOffsets)
	table.clear(view.nailCFrames)
	table.clear(view.nailHead)
	table.clear(view.nailShank)
	for i, spec in NAIL_MESHES do
		local source = sources[i]
		local part = source:Clone()
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = true
		look:Clone().Parent = part
		part:SetAttribute("ToneNail", true) -- Client.Controllers.BenchTone
		part.Parent = view.nailModel
		table.insert(view.nailParts, part)
		table.insert(view.nailOffsets, source.CFrame)
		table.insert(view.nailCFrames, source.CFrame)
		table.insert(if spec.head then view.nailHead else view.nailShank, part)
	end
	view.nailShown = -1 -- posed and shown afresh on the next frame
	return true
end

-- The middle of the nail head, as the nail was last drawn (in a boss
-- fight, the nail the last blow came down on).
local function nailHeadPosition(view: View): Vector3
	local rig = view.boss
	local side = if rig then rig.sides[view.bossStruck] else nil
	local frame = if side then side.frame else view.nailFrame
	return frame * Vector3.new(0, HEAD_CENTER, 0)
end

-- How far `built` reaches back (away from the camera, -Z) from its head's
-- centre as it rests: what drawing it back out of the slabs' way must clear.
local function restReach(built: HammerModel.Built): number
	local rest = hammerTurn(REST_TILT)
	local reach = 0
	for i, part in built.parts do
		if part.Transparency < 0.95 then
			local cf = rest * built.offsets[i]
			local h = part.Size / 2
			local back = math.abs(cf.XVector.Z) * h.X
				+ math.abs(cf.YVector.Z) * h.Y
				+ math.abs(cf.ZVector.Z) * h.Z
				- cf.Position.Z
			reach = math.max(reach, back)
		end
	end
	return reach
end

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

-- Whether the block on `view`'s bench can be seen yet: the material's
-- paint is in, and the server's block wears it (Shared.Logic.PaintWait).
local function blockPainted(view: View): boolean
	local material = view.lastMaterial
	local block = view.block
	local skin = if block then SlabSkin.worn(block) else nil
	local worn = if skin then skin:GetAttribute("SkinMaterial") else nil
	return PaintWait.benchShows(
		TexturePreload.ready(material),
		if type(worn) == "string" then worn else nil,
		material,
		SlabSkin.ready(material)
	)
end

-- Puts `built` on the bench in place of the hammer there.
local function installHammer(view: View, built: HammerModel.Built)
	if view.hammer then
		view.hammer.model:Destroy()
	end
	built.model.Parent = view.folder
	view.hammer = built
	view.faceOffset = built.faceOffset
	view.hammerReach = restReach(built)
	buildSmear(view, built)
end

local function dropNextHammer(view: View)
	local pending = view.nextHammer
	if pending then
		pending.model:Destroy()
		view.nextHammer = nil
	end
end

-- Your own bench's next hammer goes on once its paint is in and (with the
-- basic hammer on) it is the basic hammer, or once it has waited PAINT_WAIT.
local function settleHammer(view: View, now: number)
	local pending = view.nextHammer
	if
		pending
		and PaintWait.hammerGoes(
			view.nextFinal,
			TexturePreload.looksIn(view.nextLooks),
			now,
			view.nextUntil
		)
	then
		view.nextHammer = nil
		installHammer(view, pending)
	end
end

local function buildHammer(view: View)
	local station = view.station
	local templateId = attr(station, "HammerTemplate", Config.STARTER_HAMMER)
	local size = HammerModel.sizeOf(templateId)
	local mine = isMine(station)
	local source = HammerModel.key(templateId, size)
	local key = `{source}|{mine}`
	if key == view.hammerKey and (view.hammer or view.nextHammer) then
		return
	end
	view.hammerKey = key
	-- a hammer still waiting keeps its deadline when a newer one replaces it
	local deadline = if view.nextHammer then view.nextUntil else os.clock() + PAINT_WAIT
	dropNextHammer(view)

	local built = HammerModel.build(templateId, size, false, mine)
	-- darker than in the menus, so it stands out from the pale yard behind
	-- it (glows and colour-cycling bands keep their own colours). It casts
	-- no shadow (request: "there is a constant shadow that flashes across
	-- the screen"): it sways all the time and swings at every strike, so
	-- its shadow from the sun and the key light swept over the bench and
	-- the yard behind it without a pause.
	for _, part in built.model:GetDescendants() do
		if part:IsA("BasePart") then
			part.CastShadow = false
		end
		if
			part:IsA("BasePart")
			and part.Material ~= Enum.Material.Neon
			and not table.find(built.rainbow, part)
		then
			local c = part.Color
			part.Color = Color3.new(c.R * HAMMER_SHADE, c.G * HAMMER_SHADE, c.B * HAMMER_SHADE)
		end
	end

	-- on your own bench, it waits unseen for its paint (or, before the basic
	-- hammer's meshes are here, for them), the hammer before it staying
	if mine then
		view.nextHammer = built
		view.nextLooks = TexturePreload.looksOf(built.parts)
		view.nextFinal = not Config.BASIC_HAMMER or string.find(source, "|basic", 1, true) ~= nil
		view.nextUntil = deadline
		settleHammer(view, os.clock())
		return
	end
	installHammer(view, built)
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

-- The Miss Dust: a soft grey puff cloud that billows out where a missed blow
-- lands, swells a little and thins away.
local function makeMissDust(): (Attachment, ParticleEmitter)
	local at = Instance.new("Attachment")
	at.Name = "MissFx"
	at.Parent = Workspace.Terrain
	local puff = Instance.new("ParticleEmitter")
	puff.Enabled = false
	puff.Texture = SMOKE
	puff.Color = MISS_DUST
	puff.LightEmission = 0.1
	puff.LightInfluence = 0.45 -- a little lit by the lamps, but stays pale
	puff.Lifetime = NumberRange.new(0.55, 0.9)
	puff.Speed = NumberRange.new(1.5, 4)
	puff.SpreadAngle = Vector2.new(80, 80)
	puff.EmissionDirection = Enum.NormalId.Top
	puff.Acceleration = Vector3.new(0, 1.2, 0)
	puff.Drag = 5 -- bursts out, then hangs
	puff.Rotation = NumberRange.new(0, 360)
	puff.RotSpeed = NumberRange.new(-35, 35)
	puff.ZOffset = 0.6 -- clear of the block it billows off
	puff.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.55, 0.2),
		NumberSequenceKeypoint.new(0.4, 1.3, 0.35),
		NumberSequenceKeypoint.new(1, 1.8, 0.4),
	})
	puff.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(0.5, 0.45),
		NumberSequenceKeypoint.new(1, 1),
	})
	puff.Parent = at
	return at, puff
end

-- The dust a block throws out from under itself as it lands: low puffs that
-- shoot out sideways along the bench, slow, hang and thin away. One
-- emitter, moved round the block's edges as it emits.
local function makeLandDust(): (Attachment, ParticleEmitter)
	local at = Instance.new("Attachment")
	at.Name = "LandFx"
	at.Parent = Workspace.Terrain
	local dust = Instance.new("ParticleEmitter")
	dust.Enabled = false
	dust.Texture = SMOKE
	dust.LightInfluence = 1
	dust.Lifetime = NumberRange.new(0.6, 1.2)
	dust.Speed = NumberRange.new(5, 11)
	dust.SpreadAngle = Vector2.new(35, 12) -- fans out sideways, stays low
	dust.EmissionDirection = Enum.NormalId.Front
	dust.Acceleration = Vector3.new(0, 1.8, 0)
	dust.Drag = 6 -- bursts out, then hangs
	dust.Rotation = NumberRange.new(0, 360)
	dust.RotSpeed = NumberRange.new(-50, 50)
	dust.ZOffset = 0.3
	dust.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.3, 0.1),
		NumberSequenceKeypoint.new(0.35, 1, 0.2),
		NumberSequenceKeypoint.new(1, 1.7, 0.3),
	})
	dust.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.3),
		NumberSequenceKeypoint.new(0.5, 0.5),
		NumberSequenceKeypoint.new(1, 1),
	})
	dust.Parent = at
	return at, dust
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
	completed: boolean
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

	local nailModel = Instance.new("Model")
	nailModel.Name = "Nail"
	nailModel.Parent = folder
	local nailParts: { BasePart } = {}
	local nailOffsets: { CFrame } = {}
	local nailCFrames: { CFrame } = {}
	local nailHead: { BasePart } = {}
	local nailShank: { BasePart } = {}
	for _, piece in NAIL do
		local part = nailPart(piece, nailModel)
		table.insert(nailParts, part)
		table.insert(nailOffsets, piece.offset)
		table.insert(nailCFrames, piece.offset)
		table.insert(if piece.head then nailHead else nailShank, part)
	end

	local fx = Instance.new("Attachment")
	fx.Name = "ImpactFx"
	fx.Parent = Workspace.Terrain
	local groundFx = Instance.new("Attachment")
	groundFx.Name = "GroundFx"
	groundFx.WorldPosition = nailPoint.Position
	groundFx.Parent = Workspace.Terrain
	local sparks, dust, flash = makeEmitters(fx, groundFx)
	local missFx, missDust = makeMissDust()
	local landFx, landDust = makeLandDust()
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
		nailModel = nailModel,
		nailParts = nailParts,
		nailOffsets = nailOffsets,
		nailCFrames = nailCFrames,
		nailHead = nailHead,
		nailShank = nailShank,
		nailFrame = CFrame.new(nailPoint.Position),
		nailShown = -1,
		boss = nil,
		bossStruck = 2,
		fx = fx,
		groundFx = groundFx,
		missFx = missFx,
		landFx = landFx,
		sparks = sparks,
		dust = dust,
		missDust = missDust,
		landDust = landDust,
		jets = makeJets(nailPoint.Position),
		flash = flash,
		flashAt = 0,
		flashPower = 7,
		rings = 0,
		star = nil,
		sparkles = nil,
		hammer = nil,
		hammerKey = "",
		nextHammer = nil,
		nextLooks = {},
		nextFinal = false,
		nextUntil = 0,
		faceOffset = 1.3,
		slam = nil,
		lastPhi = REST_PHI,
		lastSeq = attr(station, "StrikeSeq", 0),
		block = blockPart,
		blockConn = nil,
		splitAt = 0,
		splitMaterial = Config.MATERIALS[1].id,
		splits = {},
		sweeps = {},
		appear = nil,
		appearGlow = nil,
		appearSizes = {},
		holdBlock = nil,
		dropBlock = nil,
		dropLanded = false,
		quickDrop = false,
		lastMaterial = attr(station, "Material", Config.MATERIALS[1].id),
		lastLevel = attr(station, "Level", 1),
		shownDepth = 0,
		shownBend = 0,
		heldDepth = 0,
		heldBend = 0,
		holdUntil = 0,
		flushUntil = 0,
		dropStart = 0,
		dropGo = false,
		openingMaterial = "",
		openingUntil = 0,
		snapShown = false,
		lostHold = false,
		swayKey = "",
		blendOffset = 0,
		blendStart = 0,
		lastX = 0,
		gripY = -1,
		lastNow = 0,
		hammerReach = 0,
		clear = 0,
		clearSince = 0,
		clearOffset = Vector3.zero,
		smear = nil,
		blockShown = true,
		debris = nil,
		board = boardPart,
		base = basePart,
		blockDecor = {},
		decorMaterial = "",
		aura = nil,
		auraMaterial = "",
		auraBlock = nil,
		boardDecor = {},
		baseDecor = {},
	}
	views[station] = view
	buildHammer(view)
	if not wearNailMeshes(view) then
		task.spawn(function()
			-- the server loads the meshes once, a moment after it starts; the
			-- folder's parts can reach this client a moment after the folder
			local meshes = ReplicatedStorage:WaitForChild(SlabSkin.MESHES, 120)
			if not meshes then
				return
			end
			for _, spec in NAIL_MESHES do
				meshes:WaitForChild(spec.name, 30)
			end
			if views[station] == view then
				wearNailMeshes(view)
			end
		end)
	end

	-- The server re-dresses the block as soon as its material changes, which
	-- can be while this client still has it hidden (a block splitting): keep
	-- new detail hidden with it until it shows again.
	if blockPart then
		view.blockConn = blockPart.DescendantAdded:Connect(function(added: Instance)
			if not view.blockShown and added:IsA("BasePart") then
				added.LocalTransparencyModifier = 1
			end
		end)
	end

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
	station:GetAttributeChangedSignal("HammerTemplate"):Connect(function()
		buildHammer(view)
	end)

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
		view.aura = nil -- its emission boxes live in the folder
		dropNextHammer(view) -- not in the folder yet
		view.folder:Destroy()
		view.fx:Destroy()
		view.groundFx:Destroy()
		view.missFx:Destroy()
		view.landFx:Destroy()
		if view.blockConn then
			view.blockConn:Disconnect()
		end
		for _, jet in view.jets do
			jet.at:Destroy()
		end
		views[station :: Model] = nil
	end
end

---------------------------------------------------------------------------
-- Effects
---------------------------------------------------------------------------
-- What the block on the bench is made of (the finished one until it has
-- split; after that the next one, dropping in or landed).
local function shownMaterial(view: View): MaterialDef
	return Materials.get(if view.splitAt > 0 then view.splitMaterial else view.lastMaterial)
end

-- How far below its top that block's face is at the nail.
local function faceDip(view: View): number
	return SlabSkin.dip(if view.splitAt > 0 then view.splitMaterial else view.lastMaterial)
end

-- A blow landing: only the sound of hammering into the block's material
-- (request: "make it such that hammering in only plays the sound of
-- hammering into the material"). The anvil tink on the nail head that went
-- over it, the swing's whoosh and the wooden thud under hard hits are gone:
-- each was the same for every material, and as the quickest to start they
-- came first, with the material's own hit after them.
local function strikeSound(material: MaterialDef, pitch: number, volume: number)
	Sounds.hit(material, pitch, volume)
end

local function dustColor(material: MaterialDef): Color3
	return BlockLooks.look(material).color:Lerp(Color3.fromHex("#D8CFC2"), 0.45)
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
	local look = BlockLooks.look(material)
	local chip = Instance.new("Part")
	chip.Name = "Chip"
	chip.Size = size
	chip.Material = materialEnum(look.material)
	chip.Color = look.color:Lerp(Color3.new(0, 0, 0), math.random() * 0.3)
	chip.Reflectance = look.reflectance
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
-- takes the blow (chips, or sparks off a metal block) and throws up the grey
-- Miss Dust.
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
	view.missFx.WorldPosition = position + Vector3.new(0, 0.15, 0)
	view.missDust:Emit(math.floor(7 + 5 * power))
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
	local color = BlockLooks.look(material).color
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

-- A seed per material, so its detail comes out the same every time.
local function decorSeed(materialId: string): number
	local h = 17
	for i = 1, #materialId do
		h = (h * 31 + string.byte(materialId, i)) % 1000003
	end
	return h
end

-- Debris round the nail: where it goes in, the plank is crushed up round it
-- in a heap of lumps of its own material, piled highest against the shank
-- and lower further out, there from the first blow. Wood breaks into chunky
-- splinters, metal into flattened shavings, crystal into upright shards and
-- stone into rubble. The lumps sit partly sunk into the plank, tipped
-- down and away from the nail like the side of a mound, and overlap so the
-- ring reads as one rough heap from the low bench camera. They are the
-- plank's own colour and material, most a touch brighter to make up for
-- tipping away from the light: a darker or richer tone reads as another
-- colour once the scene's grade has pushed it (warm woods and brick go
-- orange). It's close-up detail, so only on your own bench.
type DebrisRing = {
	count: number,
	radius: number, -- studs from the nail's axis
	spread: number, -- how far either way a lump strays from it
	size: { number }, -- a lump's size range
	lean: number, -- how far it tips down away from the nail, in radians
}
local DEBRIS_RINGS: { DebrisRing } = {
	{ count = 10, radius = 0.28, spread = 0.03, size = { 0.17, 0.22 }, lean = 0.3 }, -- hard against the shank
	{ count = 13, radius = 0.38, spread = 0.04, size = { 0.13, 0.17 }, lean = 0.22 },
	{ count = 14, radius = 0.48, spread = 0.04, size = { 0.08, 0.12 }, lean = 0.15 }, -- a scatter round the edge
}
local DEBRIS_CLEAR = 0.2 -- studs from the nail's axis a lump stops at (it may tuck behind the shank's corners)
local DEBRIS_SINK = { 0.1, 0.45 } -- how much of a lump's height is buried in the plank
local DEBRIS_TWIST = 0.5 -- most a lump turns off lying straight round the ring, in radians
local DEBRIS_ROLL = 0.2 -- and rocks to one side
local DEBRIS_BRIGHTER = 0.75 -- the share of lumps a touch brighter than the plank (the rest a touch darker)
-- how far out the neck and the head reach (the corners of their octagons)
local NECK_REACH = NECK_FLATS / 2 / math.cos(math.pi / 8)
local HEAD_REACH = HEAD_FLATS / 2 / math.cos(math.pi / 8)

-- A lump's size: x runs round the ring, y up, z out from the nail.
local function debrisSize(impact: string, s: number, rng: Random): Vector3
	if impact == "wood" then
		return Vector3.new(s * (1.2 + 0.4 * rng:NextNumber()), s * 0.7, s * 0.75)
	elseif impact == "metal" then
		return Vector3.new(s * 1.2, s * 0.45, s * 1.0)
	elseif impact == "crystal" then
		return Vector3.new(s * 0.7, s * 1.2, s * 0.6)
	end
	return Vector3.new(s, s * 0.8, s * 0.9)
end

local function clearDebris(view: View)
	local debris = view.debris
	if debris then
		for _, chip in debris.chips do
			chip.part:Destroy()
		end
		view.debris = nil
	end
end

-- How far a box of this size, turned like this, reaches along a direction.
local function boxReach(turn: CFrame, size: Vector3, along: Vector3): number
	return (
		math.abs(turn.XVector:Dot(along)) * size.X
		+ math.abs(turn.YVector:Dot(along)) * size.Y
		+ math.abs(turn.ZVector:Dot(along)) * size.Z
	) / 2
end

local function buildDebris(view: View, materialId: string): Debris
	local material = Materials.get(materialId)
	local look = BlockLooks.look(material)
	local base = look.color
	local up = Vector3.yAxis
	local top = view.nailPoint.Position
	local rng = Random.new(decorSeed(materialId))

	local chips: { DebrisChip } = {}
	for _, ring in DEBRIS_RINGS do
		local step = 2 * math.pi / ring.count
		local turn = rng:NextNumber() * step
		for k = 0, ring.count - 1 do
			local angle = turn + (k + (rng:NextNumber() - 0.5) * 0.4) * step
			local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
			local s = ring.size[1] + rng:NextNumber() * (ring.size[2] - ring.size[1])
			local size = debrisSize(material.impact, s, rng)
			-- lying round the ring (x along it, z out from the nail), turned
			-- a little off it, tipped down away from the nail and rocked
			local tip = ring.lean
				* (0.6 + 0.8 * rng:NextNumber())
				* (if material.impact == "metal" then 1.3 else 1)
			local twist = (rng:NextNumber() * 2 - 1) * DEBRIS_TWIST
			local roll = (rng:NextNumber() * 2 - 1) * DEBRIS_ROLL
			local orient = CFrame.fromMatrix(Vector3.zero, up:Cross(out), up, out)
				* CFrame.Angles(0, twist, 0)
				* CFrame.Angles(tip, 0, 0)
				* CFrame.Angles(0, 0, roll)
			local high = boxReach(orient, size, up)
			local inward = boxReach(orient, size, out)
			local radius = math.max(
				ring.radius + (rng:NextNumber() * 2 - 1) * ring.spread,
				DEBRIS_CLEAR + inward
			)
			local sink = DEBRIS_SINK[1] + rng:NextNumber() * (DEBRIS_SINK[2] - DEBRIS_SINK[1])
			local rise = high * (1 - 2 * sink) -- its centre, over the plank's top
			local peak = rise + high

			local part = Instance.new("Part")
			part.Name = "Debris"
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false -- shadowed lumps go darker, and so a different colour
			part.TopSurface = Enum.SurfaceType.Smooth
			part.BottomSurface = Enum.SurfaceType.Smooth
			part.Size = size
			part.Material = materialEnum(look.material)
			-- brightened or darkened, not mixed with another colour, so its hue holds
			local bright = if rng:NextNumber() < DEBRIS_BRIGHTER
				then 1.04 + rng:NextNumber() * 0.12
				else 1 - rng:NextNumber() * 0.06
			part.Color = Color3.new(
				math.min(1, base.R * bright),
				math.min(1, base.G * bright),
				math.min(1, base.B * bright)
			)
			part.Reflectance = look.reflectance
			part.Transparency = 1
			part.CFrame = CFrame.new(top + out * radius + up * rise) * orient
			part.Parent = view.folder

			-- the nail coming down flush would push its neck, then its head,
			-- into the lumps nearest it: those go under it
			local near = radius - inward
			local under = -1
			if near < NECK_REACH then
				under = peak
			elseif near < HEAD_REACH then
				under = peak - NECK_THICKNESS
			end
			table.insert(chips, { part = part, under = under, shown = false })
		end
	end
	return { material = materialId, chips = chips }
end

-- Shows the heap whenever the nail is in the plank, apart from the lumps
-- the head has come down over (exposed is how much of the nail stands out).
local function updateDebris(view: View, exposed: number, hidden: boolean)
	if not isMine(view.station) then
		clearDebris(view)
		return
	end
	local materialId = shownMaterial(view).id
	local debris = view.debris
	if not debris or debris.material ~= materialId then
		clearDebris(view)
		debris = buildDebris(view, materialId)
		view.debris = debris
	end
	for _, chip in debris.chips do
		local shows = not hidden and exposed >= chip.under
		if shows ~= chip.shown then
			chip.shown = shows
			chip.part.Transparency = if shows then 0 else 1
		end
	end
end

-- The plank's whole size and chamfer (the server's Block part is the core
-- of a bevelled box; its trim is inside it).
local function blockShape(block: BasePart): (Vector3, number)
	local full = block:GetAttribute("FullSize")
	local chamfer = block:GetAttribute("Chamfer")
	return if typeof(full) == "Vector3" then full else block.Size,
		if type(chamfer) == "number" then chamfer else 0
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
	if material.token then
		reach = math.min(reach, depth) -- a round slab: inside its rim
	end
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

-- Loose copies of some of the nail's pieces, welded to the first so they
-- tumble as one; only that one collides. They go in a few seconds. Like
-- everything that flies off when a nail snaps or a block splits, they cast
-- no shadow (request: "there is a flickering shadow that appears every few
-- seconds across all graphics"): under the sun a piece a few studs up
-- throws its shadow well away from it, and it flicked across the bench and
-- the yard at every break.
local function looseNail(parts: { BasePart }): BasePart
	local root = parts[1]:Clone()
	root.Anchored = false
	root.CanCollide = true
	root.CastShadow = false
	root.Parent = visualsFolder
	Debris:AddItem(root, 3)
	for i = 2, #parts do
		local copy = parts[i]:Clone()
		copy.Anchored = false
		copy.Massless = true
		copy.CastShadow = false
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = root
		weld.Part1 = copy
		weld.Parent = copy
		copy.Parent = visualsFolder
		Debris:AddItem(copy, 3)
	end
	return root
end

local function flingNailTop(view: View, bend: number)
	local direction = if bend >= 0 then 1 else -1
	local head = looseNail(view.nailHead)
	head.AssemblyLinearVelocity = Vector3.new(direction * 16, 26, 8)
	head.AssemblyAngularVelocity =
		Vector3.new(math.random(-20, 20), math.random(-20, 20), math.random(-20, 20))

	-- and a length of the shank, corner-on like the nail's
	local piece = visualPart({
		Name = "NailPiece",
		Size = Vector3.new(SHANK_TOP * 0.9, 0.8, SHANK_TOP * 0.9),
		Material = Enum.Material.Metal,
		Color = NAIL_COLOR,
		Reflectance = NAIL_SHINE,
		CastShadow = false, -- (see looseNail)
		CFrame = view.nailFrame
			* CFrame.new(0, HEAD_CENTER - 0.6, 0)
			* CFrame.Angles(0, math.pi / 4, 0),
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
	local nail = looseNail(view.nailParts)
	nail.AssemblyLinearVelocity = Vector3.new((math.random() - 0.5) * 6, 34, 7)
	nail.AssemblyAngularVelocity = Vector3.new(0, 0, (math.random() - 0.5) * 30)
	-- it starts inside the halves bursting apart: let it clear them first
	nail.CanCollide = false
	task.delay(0.15, function()
		if nail.Parent then
			nail.CanCollide = true
		end
	end)
end

-- A chamfered box dressed as the server dresses its block (BlockLooks.apply):
-- the material's look on its faces and worn edges, and `details` (each
-- relative to the box's centre) as pieces of their own.
local function buildBevelled(
	name: string,
	size: Vector3,
	chamfer: number,
	material: MaterialDef,
	details: { Detail },
	parent: Instance
): Bevelled
	local look = BlockLooks.look(material)
	local faceMaterial = materialEnum(look.material)
	local edgeMaterial = materialEnum(look.edgeMaterial)
	local box: Bevelled = { parts = {}, offsets = {} }
	for _, piece in Bevel.pieces(size, "X", chamfer) do
		local part: BasePart = if piece.className == "WedgePart"
			then Instance.new("WedgePart")
			else Instance.new("Part")
		local edge = piece.kind == "edge"
		part.Name = name
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Size = piece.size
		part.Material = if edge then edgeMaterial else faceMaterial
		part.Color = if edge then look.edge else look.color
		part.Reflectance = look.reflectance
		part.Parent = parent
		table.insert(box.parts, part)
		table.insert(box.offsets, piece.offset)
	end
	for _, detail in details do
		local part = BlockLooks.newPart(detail)
		part.Parent = parent
		table.insert(box.parts, part)
		table.insert(box.offsets, detail.offset)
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

-- A slab of this material is see-through (Shared.MaterialLive).
local function seeThrough(materialId: string): boolean
	local live = MaterialLive.get(materialId)
	return live ~= nil and (live.clear or 0) > 0
end

-- Seeds the detail by material, so a block always looks the same and the
-- copy that drops in matches the real one it turns into.
-- Keeps the close-up detail on your own bench's block and planks.
local function refreshDecor(view: View)
	local mine = isMine(view.station)
	local block = view.block
	-- a block worn as its painted mesh has its detail painted on already
	local want = if mine and block and not SlabSkin.worn(block) then view.lastMaterial else ""
	if want ~= view.decorMaterial then
		Surface.clear(view.blockDecor)
		view.decorMaterial = want
		if block and want ~= "" then
			local paint = BlockLooks.forPaint(Materials.get(want))
			view.blockDecor = Surface.block(block, frontSlab(block), paint, decorSeed(want))
			Surface.setShown(view.blockDecor, view.blockShown)
		end
	end
	-- under the wooden tray (Server.Systems.BenchTray) the top stone isn't
	-- drawn, nor is its detail
	local board = view.board
	local trayed = board ~= nil and board:GetAttribute("UnderTray") == true
	if mine and board and not trayed and #view.boardDecor == 0 then
		view.boardDecor = Surface.board(board, frontSlab(board), board.Color, 101)
	elseif (not mine or trayed) and #view.boardDecor > 0 then
		Surface.clear(view.boardDecor)
	end
	-- The plank's top detail (its nail holes, joints and seam) is drawn on a
	-- SurfaceGui, and Roblox orders a SurfaceGui against a see-through part
	-- as a whole, not pixel by pixel: under a see-through slab it flips
	-- between showing through the slab and showing over it (request: "this
	-- part flickers, below the material"). The slab covers nearly all of the
	-- plank's top, so that detail goes while a see-through slab, or the
	-- halves of one, is on the bench.
	local top = view.boardDecor[1]
	if top then
		local oldOnBench = view.splitAt > 0 or #view.splits > 0
		local hide = seeThrough(view.lastMaterial)
			or (oldOnBench and seeThrough(view.splitMaterial))
		if top.Enabled == hide then
			top.Enabled = not hide
		end
	end
	local base = view.base
	if mine and base and #view.baseDecor == 0 then
		view.baseDecor = Surface.board(base, frontSlab(base), base.Color, 211)
	elseif not mine and #view.baseDecor > 0 then
		Surface.clear(view.baseDecor)
	end
end

-- The block's material effects follow its material: on a change the old
-- ones stop (their last particles drift away) and the new ones wait for the
-- block to show. Every bench's block has them, not only your own.
local function refreshAura(view: View)
	local block = view.block
	local want = if block then view.lastMaterial else ""
	if want == view.auraMaterial and block == view.auraBlock then
		return
	end
	MaterialAura.retire(view.aura)
	view.aura = nil
	view.auraMaterial = want
	view.auraBlock = block
	if block and want ~= "" then
		local aura = MaterialAura.onSlab(block, want, view.folder)
		MaterialAura.setEnabled(aura, view.blockShown)
		view.aura = aura
	end
end

local function setBlockShown(view: View, shown: boolean)
	view.blockShown = shown
	Surface.setShown(view.blockDecor, shown)
	MaterialAura.setEnabled(view.aura, shown)
	local block = view.block
	if block then
		-- local only: hides this client's view of the server's block, and
		-- takes it (and its trim) out of the way of the halves flying off
		local modifier = if shown then 0 else 1
		block.LocalTransparencyModifier = modifier
		block.CanCollide = shown
		-- its trim, and its look's detail (BlockLooks.FOLDER)
		for _, piece in block:GetDescendants() do
			if piece:IsA("BasePart") then
				piece.LocalTransparencyModifier = modifier
				LiveLook.hide(piece, modifier)
				if piece.Name == "Trim" then
					piece.CanCollide = shown
				end
			end
		end
	end
end

-- A block of a material as its painted mesh (Shared.SlabSkin): the whole
-- block, or one half of it, as a box of one part placed from `centre` (the
-- box's centre, from the whole block's); nil while the meshes aren't there.
local function buildSkinned(
	name: string,
	kind: SlabSkin.Kind,
	materialId: string,
	size: Vector3,
	centre: CFrame,
	parent: Instance
): Bevelled?
	local part, offset = SlabSkin.make(kind, materialId, size)
	if not part then
		return nil
	end
	part.Name = name
	part.Parent = parent
	return { parts = { part }, offsets = { centre:Inverse() * offset } }
end

-- A whole block of a material, drawn locally with the same look and detail
-- (and close-up paint, on your own bench) as the real one.
local function buildWholeBlock(view: View, name: string, materialId: string): Bevelled?
	local block = view.block
	if not block then
		return nil
	end
	local material = Materials.get(materialId)
	local size, chamfer = blockShape(block)
	size = SlabSkin.sized(materialId, size)
	local skinned = buildSkinned(name, "Block", materialId, size, CFrame.identity, view.folder)
	if skinned then
		placeBevelled(skinned, block.CFrame)
		return skinned
	end
	local box = buildBevelled(
		name,
		size,
		chamfer,
		material,
		BlockLooks.details(material, size, chamfer),
		view.folder
	)
	if isMine(view.station) then
		-- the same detail as the real block (it goes with the parts)
		local parts = box.parts
		Surface.block(
			parts[1],
			parts[3] or parts[1],
			BlockLooks.forPaint(material),
			decorSeed(materialId)
		)
	end
	placeBevelled(box, block.CFrame)
	return box
end

local function clearHold(view: View)
	if view.holdBlock then
		destroyBevelled(view.holdBlock)
		view.holdBlock = nil
	end
end

local function clearDrop(view: View)
	if view.dropBlock then
		destroyBevelled(view.dropBlock)
		view.dropBlock = nil
	end
	if view.appearGlow then
		view.appearGlow.Enabled = false
	end
end

-- The nail is finished, and the server has already dressed the real block
-- as the next material: hide it at once and stand a copy of the finished
-- block in its place until it splits.
local function holdFinishedBlock(view: View, materialId: string)
	clearHold(view)
	clearDrop(view) -- a block still dropping in is finished already
	view.dropStart = 0
	view.openingUntil = 0
	view.holdBlock = buildWholeBlock(view, "FinishedBlock", materialId)
	setBlockShown(view, false)
end

local function clearSplit(split: Split)
	for _, half in split.halves do
		destroyBevelled(half.box)
		half.body:Destroy()
	end
end

local function within(range: { number }): number
	return range[1] + math.random() * (range[2] - range[1])
end

-- One half of the finished block (side -1 left, 1 right), placed where it
-- sits in the whole: the box, where it is, and its size.
local function buildHalf(
	view: View,
	side: number,
	material: MaterialDef,
	size: Vector3,
	chamfer: number,
	all: { Detail },
	base: CFrame
): (Bevelled, CFrame, Vector3)
	local centre = side * size.X / 4
	local cf = base * CFrame.new(centre, 0, 0)
	-- each half keeps its side's detail, trimmed short of its ends (the
	-- half runs 0.02 to size.X / 2 - 0.02 out from the middle)
	local inner, outer = 0.04, size.X / 2 - 0.04
	local details =
		BlockLooks.cut(all, if side < 0 then -outer else inner, if side < 0 then -inner else outer)
	for i, detail in details do
		local moved = table.clone(detail)
		moved.offset = CFrame.new(-centre, 0, 0) * detail.offset
		details[i] = moved
	end
	local halfSize = Vector3.new(size.X / 2 - 0.04, size.Y, size.Z)
	local name = if side < 0 then "LeftHalf" else "RightHalf"
	-- the painted halves, broken faces and all, where the meshes are
	-- loaded; else the part-built half in its look
	local box = buildSkinned(
		name,
		if side < 0 then "BlockLeft" else "BlockRight",
		material.id,
		size,
		CFrame.new(centre, 0, 0),
		view.folder
	) or buildBevelled(name, halfSize, chamfer, material, details, view.folder)
	placeBevelled(box, cf)
	return box, cf, halfSize
end

-- Two halves of a slab of `material`, `lift` studs over the bench's block,
-- burst apart: each flies out along the plank and up, tipping over broken
-- end first, and tumbles off the bench under physics.
local function burstHalves(
	view: View,
	block: BasePart,
	material: MaterialDef,
	lift: number,
	now: number
)
	local size, chamfer = blockShape(block)
	-- as long as the material's slab (SlabSkin.sized): its halves, their
	-- bodies and where they burst from
	size = SlabSkin.sized(material.id, size)
	local base = block.CFrame + Vector3.new(0, lift, 0)
	local all = BlockLooks.details(material, size, chamfer)
	local halves: { SplitHalf } = {}
	for _, side in { -1, 1 } do
		local box, cf, halfSize = buildHalf(view, side, material, size, chamfer, all, base)

		-- an unseen plain box carries the half through the air, its pieces
		-- welded on, so it tumbles and lands as one
		local body = visualPart({
			Name = "HalfBody",
			Size = halfSize,
			CFrame = cf,
			Transparency = 1,
			Parent = view.folder,
		})
		for _, part in box.parts do
			part.Massless = true
			part.Anchored = false
			part.CastShadow = false -- flying, it would sweep one over the yard (looseNail)
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = body
			weld.Part1 = part
			weld.Parent = part
		end
		body.CanCollide = true
		body.Anchored = false
		-- lighter than the world's gravity, so it arcs up and away
		local hold = Instance.new("Attachment")
		hold.Parent = body
		local float = Instance.new("VectorForce")
		float.Attachment0 = hold
		float.RelativeTo = Enum.ActuatorRelativeTo.World
		float.ApplyAtCenterOfMass = true
		float.Force = Vector3.new(0, body:GetMass() * Workspace.Gravity * (1 - SPLIT_GRAVITY), 0)
		float.Parent = body
		body.AssemblyLinearVelocity = base.XVector * side * within(SPLIT_OUT)
			-- one that starts higher stays above the pair under it
			+ Vector3.yAxis * (within(SPLIT_UP) + (if lift > 0 then DOMINO_KICK else 0))
			+ base.ZVector * within(SPLIT_TOWARD)
		body.AssemblyAngularVelocity = base.ZVector * -side * within(SPLIT_SPIN)
			+ Vector3.new(math.random() - 0.5, math.random() - 0.5, 0) * 4
		table.insert(halves, { box = box, body = body })
	end
	table.insert(view.splits, { start = now, halves = halves })
end

-- The slab a Domino broke with the one before it (StrikeOutcome.domino):
-- it stands on the first one's back as that breaks, and goes with it.
local function takeDomino(view: View): MaterialDef?
	local id = view.domino
	view.domino = nil
	return if id then Materials.get(id) else nil
end

-- A Domino's second slab cracks a beat after the first.
local function dominoCrack(view: View, material: MaterialDef, at: Vector3, volume: number)
	puff(view, at, material, 16)
	if isMine(view.station) then
		task.delay(DOMINO_BEAT, function()
			Sounds.play("snap", 0.95, volume)
			Sounds.hit(material, 0.85, volume)
		end)
	end
end

-- Swap the finished block for its two halves, bursting apart. The nail
-- pops out (a lost one's stub goes with them).
local function splitBlock(view: View, now: number)
	local block = view.block
	if not block then
		return
	end
	clearHold(view)
	local material = Materials.get(view.splitMaterial)
	local size = blockShape(block)
	burstHalves(view, block, material, 0, now)
	setBlockShown(view, false)

	if not view.lostHold then
		popNail(view) -- (a lost nail's stub just goes with the halves)
	end
	local crack = view.nailPoint.Position - Vector3.new(0, size.Y * 0.3, 0)
	local second = takeDomino(view)
	if second then
		burstHalves(view, block, second, size.Y, now)
		dominoCrack(view, second, crack + Vector3.new(0, size.Y, 0), 0.8)
	end
	if material.impact == "metal" then
		view.fx.WorldPosition = crack
		view.sparks:Emit(24)
	else
		spawnChips(crack, material, 14, 20)
	end
	puff(view, crack, material, 26)
	if isMine(view.station) then
		Sounds.play("snap", 0.75)
		Sounds.hit(material, 0.8)
		Sounds.play("thump", 0.85)
		RunController.addShake(0.4)
	end
end

-- Places a box scaled by `s` about its centre, its glow shell with it.
local function poseScaled(box: Bevelled, sizes: { Vector3 }, cf: CFrame, s: number)
	for i, part in box.parts do
		local size = sizes[i] * s
		part.Size = size
		local offset = box.offsets[i]
		part.CFrame = cf * (offset.Rotation + offset.Position * s)
		local shell = part:FindFirstChild(LiveLook.SHELL)
		if shell and shell:IsA("BasePart") then
			-- as LiveLook.shell grows it
			local grow = math.clamp(math.min(size.X, size.Y, size.Z) * 0.08, 0.015, 0.05)
			shell.Size = size + Vector3.one * grow
		end
	end
end

local function sweepPiece(box: Bevelled, from: CFrame, side: number): SweepPiece
	local sizes, floors = {}, {}
	for i, part in box.parts do
		part.CastShadow = false -- (see looseNail)
		sizes[i] = part.Size
		floors[i] = math.max(LiveLook.floor(part), part.Transparency)
	end
	return { box = box, sizes = sizes, floors = floors, from = from, side = side }
end

-- The Slab Chute's sweep: the finished block becomes its two halves, which
-- slide apart, tip, shrink and fade where they are (animateSweeps), with
-- the flush nail rising out of them, and a puff of dust where it broke.
local function sweepBlock(view: View, now: number)
	local block = view.block
	if not block then
		return
	end
	clearHold(view)
	local material = Materials.get(view.splitMaterial)
	local whole, chamfer = blockShape(block)
	local pieces: { SweepPiece } = {}
	local function halve(slab: MaterialDef, lift: number)
		local size = SlabSkin.sized(slab.id, whole)
		local base = block.CFrame + Vector3.new(0, lift, 0)
		local all = BlockLooks.details(slab, size, chamfer)
		for _, side in { -1, 1 } do
			local box, cf = buildHalf(view, side, slab, size, chamfer, all, base)
			table.insert(pieces, sweepPiece(box, cf, side))
		end
	end
	halve(material, 0)
	local second = takeDomino(view)
	if second then
		halve(second, whole.Y)
	end
	-- anchored copies of the nail, as it stands now
	local parts = view.nailParts
	if #parts > 0 then
		local root = parts[1].CFrame
		local nail: Bevelled = { parts = {}, offsets = {} }
		for _, part in parts do
			local copy = part:Clone()
			copy:ClearAllChildren()
			copy.Anchored = true
			copy.CanCollide = false
			copy.CanQuery = false
			copy.CanTouch = false
			copy.Parent = view.folder
			table.insert(nail.parts, copy)
			table.insert(nail.offsets, root:ToObjectSpace(part.CFrame))
		end
		table.insert(pieces, sweepPiece(nail, root, 0))
	end
	table.insert(view.sweeps, { start = now, pieces = pieces })
	setBlockShown(view, false)

	local crack = view.nailPoint.Position - Vector3.new(0, whole.Y * 0.3, 0)
	puff(view, crack, material, 18)
	if second then
		dominoCrack(view, second, crack + Vector3.new(0, whole.Y, 0), 0.45)
	end
	if isMine(view.station) then
		-- softer than a split: AUTO with the chute sweeps one every second or so
		Sounds.play("snap", 1.1, 0.45)
		Sounds.hit(material, 0.9, 0.5)
		RunController.addShake(0.12)
	end
end

local function clearSweep(sweep: Sweep)
	for _, piece in sweep.pieces do
		destroyBevelled(piece.box)
	end
end

-- Slides, tips, shrinks and fades the swept pieces; clears them once gone.
local function animateSweeps(view: View, now: number)
	local sweeps = view.sweeps
	for i = #sweeps, 1, -1 do
		local sweep = sweeps[i]
		local t = (now - sweep.start) / SWEEP_TIME
		if t >= 1 then
			clearSweep(sweep)
			table.remove(sweeps, i)
		else
			local out = 1 - (1 - t) ^ 3 -- fast, then easing off
			local shrink = 1 - 0.6 * t * t
			local fade = math.clamp((t - 0.15) / 0.85, 0, 1)
			fade = fade * fade * (3 - 2 * fade)
			for _, piece in sweep.pieces do
				local cf = if piece.side == 0
					then piece.from + Vector3.new(0, 0.8 * out, 0)
					else piece.from * CFrame.new(
						piece.side * SWEEP_OUT * out,
						0.3 * math.sin(math.pi * t),
						0
					) * CFrame.Angles(0, 0, -piece.side * SWEEP_TILT * out)
				poseScaled(piece.box, piece.sizes, cf, shrink)
				for k, part in piece.box.parts do
					local floor = piece.floors[k]
					part.Transparency = floor + (1 - floor) * fade
				end
			end
		end
	end
end

-- The halves tumble on their own; this only fades them out and clears them.
local function animateSplit(view: View, now: number)
	local splits = view.splits
	for i = #splits, 1, -1 do
		local split = splits[i]
		local elapsed = now - split.start
		if elapsed >= SPLIT_LIFE then
			clearSplit(split)
			table.remove(splits, i)
		else
			local fade =
				math.clamp((elapsed - (SPLIT_LIFE - SPLIT_FADE_TIME)) / SPLIT_FADE_TIME, 0, 1)
			if fade > 0 then
				for _, half in split.halves do
					for _, part in half.box.parts do
						-- from a see-through material's own clearness up
						local base = LiveLook.floor(part)
						part.Transparency = base + (1 - base) * fade
					end
				end
			end
		end
	end
end

-- How long the next block takes from starting to fall to coming to rest.
local DROP_TIME = (function()
	local total = math.sqrt(2 * DROP_HEIGHT / DROP_GRAVITY)
	for _, hop in DROP_HOPS do
		total += 2 * math.sqrt(2 * hop / DROP_GRAVITY)
	end
	return total
end)()

-- How high the next block is `t` seconds after it starts to fall: dropped
-- from DROP_HEIGHT, it speeds up all the way down, then bounces a little.
-- Also whether it has touched down yet, and whether it has come to rest.
local function dropOffsetAt(t: number): (number, boolean, boolean)
	local fall = math.sqrt(2 * DROP_HEIGHT / DROP_GRAVITY)
	if t < fall then
		return DROP_HEIGHT - DROP_GRAVITY * t * t / 2, false, false
	end
	t -= fall
	for _, hop in DROP_HOPS do
		local rise = math.sqrt(2 * hop / DROP_GRAVITY) -- time up to the top of the hop
		if t < 2 * rise then
			local speed = DROP_GRAVITY * rise
			return speed * t - DROP_GRAVITY * t * t / 2, true, false
		end
		t -= 2 * rise
	end
	return 0, true, true
end

-- The next block (a stand-in until it comes to rest, then the real one
-- shows again).
local function poseDropBlock(view: View, dropOffset: number)
	local block = view.block
	if not block then
		return
	end
	local stand = view.dropBlock
	if not stand then
		stand = buildWholeBlock(view, "NextBlock", view.lastMaterial)
		view.dropBlock = stand
		-- falling from DROP_HEIGHT, its shadow would slide in over the
		-- bench ahead of it (looseNail); the real block, shown once it
		-- lands, casts the one it rests on
		if stand then
			for _, part in stand.parts do
				part.CastShadow = false
			end
		end
	end
	if stand then
		placeBevelled(stand, block.CFrame + Vector3.new(0, dropOffset, 0))
	end
end

-- Dust shoots out from under every edge of the block as it lands.
local function landingDust(view: View, material: MaterialDef)
	local block = view.block
	if not block then
		return
	end
	local size = SlabSkin.sized(material.id, blockShape(block))
	local bottom = block.CFrame * CFrame.new(0, -size.Y / 2 + 0.06, 0)
	view.landDust.Color = ColorSequence.new(dustColor(material))
	local function emitAt(x: number, z: number, out: Vector3, count: number)
		local at = bottom * Vector3.new(x, 0, z)
		local outward = bottom:VectorToWorldSpace(out)
		view.landFx.WorldCFrame = CFrame.lookAt(at, at + outward)
		view.landDust:Emit(count)
	end
	-- along the front and back, then the ends
	for k = 0, 6 do
		local x = (k / 6 - 0.5) * (size.X - 0.4)
		emitAt(x, size.Z / 2, Vector3.zAxis, 3)
		emitAt(x, -size.Z / 2, -Vector3.zAxis, 2)
	end
	for _, side in { -1, 1 } do
		for k = 0, 1 do
			local z = (k - 0.5) * size.Z * 0.5
			emitAt(side * size.X / 2, z, Vector3.xAxis * side, 3)
		end
	end
end

-- The moment it touches down: a thump, a shake and the dust.
local function touchDown(view: View)
	local material = Materials.get(view.lastMaterial)
	landingDust(view, material)
	if isMine(view.station) then
		Sounds.play("thump", 1.1, 0.8)
		Sounds.hit(material, 0.9, 0.6)
		RunController.addShake(0.22)
	end
end

-- The Slab Chute's next slab popping in, `t` seconds in: a stand-in grows
-- from APPEAR_FROM to full size (a touch over, then back), its foot on the
-- plank, under a white flash that fades. Returns how far its top is from
-- where it will rest, for the nail.
local function poseAppear(view: View, t: number): number
	local block = view.block
	if not block then
		return 0
	end
	local stand = view.dropBlock
	local holder = view.appear
	if not holder then
		holder = Instance.new("Model")
		holder.Name = "Appearing"
		holder.Parent = view.folder
		view.appear = holder
	end
	local glow = view.appearGlow
	if not glow then
		glow = Instance.new("Highlight")
		glow.Name = "AppearFlash"
		glow.FillColor = APPEAR_WHITE
		glow.OutlineColor = APPEAR_WHITE
		glow.DepthMode = Enum.HighlightDepthMode.Occluded
		glow.Enabled = false
		glow.Adornee = holder
		glow.Parent = holder
		view.appearGlow = glow
	end
	if not stand then
		stand = buildWholeBlock(view, "NextBlock", view.lastMaterial)
		view.dropBlock = stand
		if stand then
			for i, part in stand.parts do
				part.CastShadow = false -- (see poseDropBlock)
				part.Parent = holder
				view.appearSizes[i] = part.Size
			end
		end
	end
	if not stand then
		return 0
	end
	local u = math.clamp(t / APPEAR_TIME, 0, 1)
	-- back out: past full size, then settling to it
	local c = 1.9
	local back = 1 + (c + 1) * (u - 1) ^ 3 + c * (u - 1) ^ 2
	local s = APPEAR_FROM + (1 - APPEAR_FROM) * back
	local height = SlabSkin.sized(view.lastMaterial, blockShape(block)).Y
	local drop = -(1 - s) * height
	poseScaled(stand, view.appearSizes, block.CFrame * CFrame.new(0, drop / 2, 0), s)
	local flash = math.clamp(t / APPEAR_FLASH, 0, 1)
	glow.Enabled = flash < 1
	glow.FillTransparency = 0.15 + 0.85 * flash
	glow.OutlineTransparency = 0.35 + 0.65 * flash
	return drop
end

-- The moment it starts to pop in: a light flash and the dust.
local function popIn(view: View)
	local material = Materials.get(view.lastMaterial)
	landingDust(view, material)
	local block = view.block
	if block then
		puff(view, block.Position, material, 10)
		view.fx.WorldPosition = block.Position + Vector3.new(0, block.Size.Y / 2 + 0.3, 0)
	end
	view.flashAt = os.clock()
	view.flashPower = 7
	view.flash.Enabled = true
	if isMine(view.station) then
		Sounds.play("thump", 1.3, 0.4)
	end
end

-- Once it has stopped bouncing the real block shows again.
local function landBlock(view: View)
	clearDrop(view)
	setBlockShown(view, true)
end

---------------------------------------------------------------------------
-- Per-frame update
---------------------------------------------------------------------------
-- How much of the nail shows and how far it leans. It's drawn NAIL_LOOK as
-- long as the logic's nail, so it leans further to put its head the same
-- distance sideways (Run.headOffset): sin(drawn tilt) = sin(tilt) / NAIL_LOOK.
-- Driven home it goes on down to `dip` below the slab's top, where a token's
-- dished face is (SlabSkin.dip).
local function nailLean(
	depth: number,
	bend: number,
	snapped: boolean,
	dip: number?
): (number, number)
	local driven = math.clamp(depth, 0, 1)
	local exposed = Config.NAIL_EXPOSED * NAIL_LOOK * (1 - driven) - (dip or 0) * driven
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
	local exposed, tilt = nailLean(depth, bend, snapped, faceDip(view))
	local up = Vector3.new(math.sin(tilt), math.cos(tilt), 0)
	-- nail space (see nailPieces): Y up the nail from the shank's top
	local frame = CFrame.new(P + up * exposed) * CFrame.Angles(0, 0, -tilt)
	if frame ~= view.nailFrame or view.nailShown < 0 then
		view.nailFrame = frame
		local cframes, offsets = view.nailCFrames, view.nailOffsets
		for i = 1, #cframes do
			cframes[i] = frame * offsets[i]
		end
		Workspace:BulkMoveTo(view.nailParts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end
	local shown = if hidden then 0 elseif snapped then 1 else 2
	if shown ~= view.nailShown then
		view.nailShown = shown
		for _, part in view.nailHead do
			part.Transparency = if shown == 2 then 0 else 1
		end
		for _, part in view.nailShank do
			part.Transparency = if shown == 0 then 1 else 0
		end
	end
end

---------------------------------------------------------------------------
-- Boss fights (your own bench)
---------------------------------------------------------------------------
local GLOW_SIZE = 0.95 -- studs across the disc under a marked head
local GLOW_GOLD = Color3.fromHex("#FFD45A")
-- The marked nail, whole: its fill at full strength (transparency) and how
-- far a target's light pulses down from full, how fast.
local MARK_FILL = 0.25
local MARK_PULSE = 0.3
local MARK_PULSE_HZ = 2.2

local function buildBossRig(view: View, boss: Types.BossState): BossRig
	local def = Boss.def(boss)
	local sides: { [number]: SideNail } = {}
	for _, i in { 1, 3 } do
		local model = Instance.new("Model")
		model.Name = `BossNail{i}`
		model.Parent = view.folder
		local side: SideNail = {
			model = model,
			parts = {},
			offsets = {},
			cframes = {},
			head = {},
			shank = {},
			frame = view.nailFrame,
			shown = -1,
		}
		for _, piece in NAIL do
			local part = nailPart(piece, model)
			table.insert(side.parts, part)
			table.insert(side.offsets, piece.offset)
			table.insert(side.cframes, piece.offset)
			table.insert(if piece.head then side.head else side.shank, part)
		end
		sides[i] = side
	end
	local glows: { Part } = {}
	local lights: { PointLight } = {}
	local highlights: { Highlight } = {}
	local tint = Color3.fromHex(def.glow)
	for i = 1, Boss.NAILS do
		-- the whole nail, lit: a bright fill in the boss's colour and a pale
		-- gold rim round it (hidden behind the hammer like the nail itself)
		local mark = Instance.new("Highlight")
		mark.Name = `BossMark{i}`
		mark.Adornee = if i == 2 then view.nailModel else (sides[i] :: SideNail).model
		mark.DepthMode = Enum.HighlightDepthMode.Occluded
		mark.FillColor = tint:Lerp(GLOW_GOLD, 0.45)
		mark.OutlineColor = GLOW_GOLD:Lerp(Color3.new(1, 1, 1), 0.45)
		mark.FillTransparency = 1
		mark.OutlineTransparency = 1
		mark.Enabled = false
		mark.Parent = view.folder
		table.insert(highlights, mark)
		local glow = visualPart({
			Name = `BossGlow{i}`,
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.03, GLOW_SIZE, GLOW_SIZE),
			Material = Enum.Material.Neon,
			Color = tint:Lerp(GLOW_GOLD, 0.5),
			Transparency = 1,
			CastShadow = false,
			Parent = view.folder,
		})
		local light = Instance.new("PointLight")
		light.Color = tint:Lerp(GLOW_GOLD, 0.3)
		light.Range = 6
		light.Brightness = 0
		light.Shadows = false
		light.Parent = glow
		table.insert(glows, glow)
		table.insert(lights, light)
	end
	return {
		sides = sides,
		glows = glows,
		lights = lights,
		highlights = highlights,
		lit = { 0, 0, 0 },
		tops = { 0, 0, 0 },
	}
end

local function clearBossRig(view: View)
	local rig = view.boss
	if not rig then
		return
	end
	for _, side in rig.sides do
		side.model:Destroy()
	end
	for _, glow in rig.glows do
		glow:Destroy()
	end
	for _, mark in rig.highlights do
		mark:Destroy()
	end
	view.boss = nil
	view.bossStruck = 2
end

local function poseSide(side: SideNail, P: Vector3, depth: number, bend: number, hidden: boolean)
	local exposed, tilt = nailLean(depth, bend, false)
	local up = Vector3.new(math.sin(tilt), math.cos(tilt), 0)
	local frame = CFrame.new(P + up * exposed) * CFrame.Angles(0, 0, -tilt)
	if frame ~= side.frame or side.shown < 0 then
		side.frame = frame
		for i = 1, #side.cframes do
			side.cframes[i] = frame * side.offsets[i]
		end
		Workspace:BulkMoveTo(side.parts, side.cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end
	local shown = if hidden then 0 else 2
	if shown ~= side.shown then
		side.shown = shown
		for _, part in side.parts do
			part.Transparency = if shown == 2 then 0 else 1
		end
	end
end

-- Where boss nail i stands on the block.
local function bossNailPoint(view: View, i: number): Vector3
	return view.nailPoint.Position + Vector3.new(Boss.nailX(i) * Config.SWAY_HALF_WIDTH, 0, 0)
end

-- Poses the fight's nails and glows for this frame. Returns the middle
-- nail's depth and bend (the bench's own nail draws it), or nil outside a
-- fight.
local function updateBoss(
	view: View,
	visual: Visual,
	serverNow: number,
	dt: number,
	dropOffset: number,
	hidden: boolean
): (number?, number?)
	local boss = visual.boss
	if not boss then
		if view.boss then
			clearBossRig(view)
		end
		return nil, nil
	end
	local rig = view.boss
	if not rig then
		rig = buildBossRig(view, boss)
		view.boss = rig
	end
	local c = Run.clock(visual :: any, serverNow)
	local kind = Boss.phaseKind(boss)
	local flash = if kind == "pattern" then Boss.flashAt(boss, c) else nil
	local swinging = visual.active and serverNow >= visual.swayStart
	for i = 1, Boss.NAILS do
		local depth = math.clamp(Boss.depthAt(boss, i, c), 0, 1)
		local bend = boss.nails[i].bend
		local P = bossNailPoint(view, i) + Vector3.new(0, dropOffset, 0)
		local side = rig.sides[i]
		if side then
			poseSide(side, P, depth, bend, hidden)
		end
		-- the glow: the target while one is set, each nail as it flashes
		local want = 0
		if not hidden and visual.active then
			if kind == "pattern" then
				want = if flash == i then 1 else 0
			elseif swinging or serverNow >= visual.swayStart - 1 then
				want = if boss.target == i then 1 else 0
			end
		end
		local lit = rig.lit[i]
		lit += (want - lit) * (1 - math.exp(-dt * (if want > lit then 30 else 8)))
		rig.lit[i] = lit
		local exposed, tilt = nailLean(depth, bend, false)
		local top = P + Vector3.new(math.sin(tilt), math.cos(tilt), 0) * exposed
		rig.tops[i] = (exposed + NECK_THICKNESS + HEAD_THICKNESS) * math.cos(tilt)
		local glow = rig.glows[i]
		glow.CFrame = CFrame.new(top + Vector3.new(0, 0.01, 0)) * CFrame.Angles(0, 0, math.pi / 2)
		glow.Transparency = 1 - 0.75 * lit
		-- a held target breathes so it stays eye-catching; a flash is a flash
		local pulse = if kind == "pattern"
			then 1
			else 1 - MARK_PULSE * (0.5 + 0.5 * math.sin(c * MARK_PULSE_HZ * 2 * math.pi))
		local shine = lit * pulse
		rig.lights[i].Brightness = 4 * shine
		local mark = rig.highlights[i]
		mark.Enabled = lit > 0.02
		mark.FillTransparency = 1 - (1 - MARK_FILL) * shine
		mark.OutlineTransparency = 1 - shine
	end
	local middle = boss.nails[2]
	return math.clamp(Boss.depthAt(boss, 2, c), 0, 1), middle.bend
end

-- Height of the nail head's top above the block, as poseNail draws it.
local function nailTopY(depth: number, bend: number, snapped: boolean, dip: number): number
	local exposed, tilt = nailLean(depth, bend, snapped, dip)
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
	local head = view.nailPoint.Position + Vector3.new(xStuds, lift, 0) + view.clearOffset
	return CFrame.new(head) * hammerTurn(headTilt(phi))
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
-- A quick flash: about a sixth of a second from first light to gone.
local STAR_POP = 0.035 -- seconds to open out from STAR_FROM of its size
local STAR_FROM = 0.45
local STAR_HOLD = 0.03 -- then it holds a moment
local STAR_FADE = 0.1 -- and fades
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
	star.anchor.CFrame = CFrame.new(nailHeadPosition(view) + Vector3.new(0, 0, -STAR_BEHIND))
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

-- The Perfect sparkle's twinkles, hidden until a Perfect pops them.
local function buildSparkles(view: View): Sparkles
	local anchor = visualPart({
		Name = "PerfectSparkle",
		Size = Vector3.new(0.2, 0.2, 0.2),
		Transparency = 1,
		CastShadow = false,
		Parent = view.folder,
	})
	local twinkles: { Twinkle } = {}
	for _, spot in SPARKLE_SPOTS do
		local gui = Instance.new("BillboardGui")
		gui.Name = "Twinkle"
		gui.Adornee = anchor
		gui.StudsOffsetWorldSpace = spot.offset
		gui.Size = UDim2.fromScale(spot.size, spot.size) -- studs
		gui.LightInfluence = 0
		gui.Brightness = 1.6 -- a little over 1, so bloom catches it
		gui.Enabled = false
		local holder = Instance.new("Frame")
		holder.AnchorPoint = Vector2.new(0.5, 0.5)
		holder.Position = UDim2.fromScale(0.5, 0.5)
		holder.Size = UDim2.fromScale(1, 1)
		holder.BackgroundTransparency = 1
		local scale = Instance.new("UIScale")
		scale.Scale = 0
		scale.Parent = holder
		local glow = Instance.new("Frame")
		glow.AnchorPoint = Vector2.new(0.5, 0.5)
		glow.Position = UDim2.fromScale(0.5, 0.5)
		glow.Size = UDim2.fromScale(0.6, 0.6)
		glow.BackgroundColor3 = Color3.fromHex("#FFE8A0")
		glow.BorderSizePixel = 0
		local glowGradient = Instance.new("UIGradient")
		glowGradient.Type = Enum.GradientType.Radial
		glowGradient.Transparency = SPARKLE_GLOW
		glowGradient.Parent = glow
		glow.Parent = holder
		Ambience.drawTwinkle(holder)
		holder.Parent = gui
		gui.Parent = anchor
		table.insert(twinkles, { gui = gui, holder = holder, scale = scale, spot = spot, spin = 0 })
	end
	return { anchor = anchor, twinkles = twinkles, start = 0 }
end

-- A Perfect pops the twinkles round the nail head, one after another: bigger
-- the harder the hit, and bigger again for the blow that finishes the nail.
local function popSparkles(view: View, power: number, completed: boolean)
	local sparkles = view.sparkles
	if not sparkles then
		sparkles = buildSparkles(view)
		view.sparkles = sparkles
	end
	local scale = 1 + 0.4 * power + (if completed then 0.2 else 0)
	sparkles.start = os.clock()
	sparkles.anchor.CFrame = CFrame.new(nailHeadPosition(view))
	for _, twinkle in sparkles.twinkles do
		local across = twinkle.spot.size * scale
		twinkle.gui.Size = UDim2.fromScale(across, across)
		twinkle.spin = (if math.random() < 0.5 then -1 else 1) * (40 + 50 * math.random())
		twinkle.scale.Scale = 0
		twinkle.gui.Enabled = true
	end
end

-- Each frame while they show: each swells quickly to full size, then shrinks
-- away turning, and hides.
local function updateSparkles(view: View, now: number)
	local sparkles = view.sparkles
	if not sparkles or sparkles.start == 0 then
		return
	end
	local showing = false
	for _, twinkle in sparkles.twinkles do
		local t = (now - sparkles.start - twinkle.spot.delay) / SPARKLE_LIFE
		if t < 0 then
			showing = true
		elseif t < 1 then
			showing = true
			twinkle.scale.Scale = if t < 0.25
				then 1 - (1 - t / 0.25) ^ 2
				else 1 - smooth((t - 0.25) / 0.75)
			twinkle.holder.Rotation = twinkle.spin * t
		elseif twinkle.gui.Enabled then
			twinkle.gui.Enabled = false
		end
	end
	if not showing then
		sparkles.start = 0
	end
end

local function playImpact(view: View, slam: Slam, bend: number)
	slam.impacted = true
	local P = view.nailPoint.Position
	local power = slam.power
	-- a miss comes down on the block beside the nail
	local impactPoint = if slam.quality == "Miss"
		then P + Vector3.new(slam.x * Config.SWAY_HALF_WIDTH, 0, 0)
		else nailHeadPosition(view)
	burst(view, impactPoint, slam.quality, power)
	if slam.quality ~= "Miss" and not slam.snapped then
		spurt(view, slam.quality, power, slam.completed)
	end
	local clean = slam.quality == "Perfect" or slam.quality == "Good"
	if clean and not slam.snapped then
		popStar(view, slam.quality, power, slam.completed)
		if slam.quality == "Perfect" then
			popSparkles(view, power, slam.completed)
		end
	end
	if (clean and power > 0.2) or slam.completed then
		shockRing(view, Vector3.new(impactPoint.X, P.Y + 0.03, P.Z), power)
	end
	if slam.snapped and not view.snapShown then
		view.snapShown = true
		flingNailTop(view, bend)
	end
	local material = shownMaterial(view)
	if slam.isLocal then
		RunController.impact(slam.quality, power, slam.snapped, slam.completed)
		if slam.snapped then
			strikeSound(material, 0.9, 0.9)
			Sounds.play("snap", 1) -- the nail breaking, not the blow
		elseif slam.quality == "Perfect" then
			strikeSound(material, 1.05 - 0.1 * power, 1)
			Sounds.play("perfect", 1 + 0.15 * power)
		elseif slam.quality == "Miss" then
			-- straight into the block beside the nail
			Sounds.hit(material, 0.8)
		else
			strikeSound(material, 0.95, 0.9)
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
	completed: boolean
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
	-- next block and nail drop in. A lost nail stands as a stub a while
	-- longer first, and its block splits the same way: the next material
	-- comes all the same.
	if visual.level ~= view.lastLevel or visual.material ~= view.lastMaterial then
		if visual.level > view.lastLevel and visual.active then
			local lost = visual.lost == view.lastLevel
			-- the Slab Chute: the slab splits the moment the hammer lands
			-- and the next is there at once, no flush, no fall
			local swept = not lost and visual.swept == view.lastLevel
			view.splitMaterial = if view.splitAt > 0 then view.splitMaterial else view.lastMaterial
			holdFinishedBlock(view, view.splitMaterial)
			view.lostHold = lost
			view.splitAt = math.max(now, view.holdUntil)
				+ (if lost then LOST_HOLD elseif swept then 0 else FLUSH_TIME)
			view.flushUntil = view.splitAt
			view.clearSince = now
			view.dropStart = view.splitAt + (if swept then 0 else NEXT_BLOCK_DELAY)
			view.quickDrop = swept
			view.dropGo = false
			view.dropLanded = false
			view.openingMaterial = visual.material -- its drop waits as is
		end
		view.lastLevel = visual.level
		view.lastMaterial = visual.material
	end
	-- The block on your bench when you join was never held back for its
	-- paint, as each next one is: if its paint isn't in yet it goes unseen
	-- and drops in once it is, like the next block after a split. The bench
	-- is yours before your save is loaded, still on the first material, so
	-- the check runs again when your own material comes, and its wait
	-- starts over then.
	if view.openingMaterial ~= view.lastMaterial and isMine(view.station) then
		view.openingMaterial = view.lastMaterial
		local dropping = view.splitAt == 0 and view.dropStart > 0
		if dropping then
			clearDrop(view) -- the copy dropping in is the old material
		end
		if view.splitAt == 0 and (dropping or view.blockShown) and not blockPainted(view) then
			view.dropStart = now
			view.dropGo = false
			view.dropLanded = false
			view.openingUntil = now + PAINT_WAIT
			setBlockShown(view, false)
		end
	end
	settleHammer(view, now)
	refreshDecor(view)
	refreshAura(view)
	if view.splitAt > 0 and now >= view.splitAt then
		view.splitAt = 0
		if view.quickDrop then
			sweepBlock(view, now)
		else
			splitBlock(view, now)
		end
	end
	animateSplit(view, now)
	animateSweeps(view, now)

	-- Nail
	local depth, bend = visual.depth, visual.bend
	local stub = view.lostHold and now < view.flushUntil
	if now < view.holdUntil or stub then
		depth, bend = view.heldDepth, view.heldBend
	elseif now < view.flushUntil then
		depth, bend = 1, view.heldBend * 0.3
	end
	local dropOffset = 0
	local nailHidden = false
	if view.dropStart > 0 and now >= view.flushUntil then
		-- On your own bench the next block waits, unseen, for its paint to
		-- load, for as long as it can still land before the hammer swings.
		if not view.dropGo and now >= view.dropStart then
			-- the block there when you joined waits up to PAINT_WAIT
			local latest = PaintWait.latestDrop(
				now,
				view.openingUntil,
				visual.swayStart - serverNow,
				DROP_TIME
			)
			if not isMine(view.station) or now >= latest or blockPainted(view) then
				view.dropGo = true
				view.dropStart = now
				view.openingUntil = 0
			end
		end
		local t = now - view.dropStart
		if t < 0 or not view.dropGo then
			nailHidden = true -- between the split and the next block
		else
			local offset, touched, resting = dropOffsetAt(t)
			if view.quickDrop then
				-- the Slab Chute: no fall, it pops in where it rests
				touched, resting = true, t >= APPEAR_TIME
			end
			if touched and not view.dropLanded then
				view.dropLanded = true
				if view.quickDrop then
					popIn(view)
				else
					touchDown(view)
				end
			end
			if resting then
				view.dropStart = 0
				landBlock(view)
			elseif view.quickDrop then
				dropOffset = poseAppear(view, t)
			else
				dropOffset = offset
				poseDropBlock(view, dropOffset)
			end
		end
	end

	-- In a boss fight the bench's own nail is the middle of three.
	local bossDepth, bossBend = updateBoss(view, visual, serverNow, dt, dropOffset, nailHidden)
	if bossDepth and bossBend and now >= view.holdUntil and now >= view.flushUntil then
		depth, bend = bossDepth, bossBend
	end

	local slam = view.slam
	local snappedNow = stub and not (slam and not slam.impacted)
	poseNail(view, depth, bend, snappedNow, dropOffset, nailHidden)
	updateDebris(
		view,
		(nailLean(depth, bend, snappedNow)),
		-- the finished block's stand-in counts: the heap stays round the flush nail
		nailHidden or dropOffset ~= 0 or not (view.blockShown or view.holdBlock ~= nil)
	)
	view.shownDepth, view.shownBend = depth, bend
	if not stub then
		view.snapShown = false
	end

	-- Keep the pivot level with the nail head, so a hit lands with the handle
	-- flat and the raised hammer hovers the same distance above any depth.
	local nailTop = nailTopY(depth, bend, snappedNow, faceDip(view))
	local rig = view.boss
	if rig then
		-- the hammer hovers over the tallest of the fight's nails
		nailTop = math.max(nailTop, rig.tops[1], rig.tops[3])
	end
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
	updateSparkles(view, now)

	-- The impact flash dies away fast.
	local flashLeft = 1 - (now - view.flashAt) / FLASH_TIME
	if flashLeft > 0 then
		view.flash.Brightness = view.flashPower * flashLeft
	elseif view.flash.Enabled then
		view.flash.Enabled = false
	end

	-- Out of the slabs' way: from just before the burst until the next block
	-- has landed (a swing started since comes straight back for the nail).
	local clearing = if view.splitAt > 0
		then now >= view.splitAt - CLEAR_LEAD
		else view.dropStart > 0
	local struckSince = slam ~= nil and slam.start > view.clearSince
	if struckSince then
		clearing = false
	end
	local rate = if clearing then CLEAR_IN elseif struckSince then 4 * CLEAR_IN else CLEAR_OUT
	view.clear += ((if clearing then 1 else 0) - view.clear) * (1 - math.exp(-dt * rate))
	if view.clear < 0.001 and not clearing then
		view.clear = 0
		view.clearOffset = Vector3.zero
	else
		local block = view.block
		local front = if block
			then block.Position.Z + blockShape(block).Z / 2 - view.nailPoint.Position.Z
			else 0
		local pull = math.max(0, front + CLEAR_MARGIN + view.hammerReach)
		view.clearOffset = Vector3.new(0, -CLEAR_SINK * pull, pull) * smooth(view.clear)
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
		local struckTop = if rig then rig.tops[view.bossStruck] else nailTop
		local phiImpact = impactPhi(view, if slam.quality == "Miss" then 0 else struckTop)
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
			if view.boss then
				view.bossStruck = outcome.nail
			end
			if outcome.nailCompleted then
				view.domino = outcome.domino
			end
			startSlam(
				view,
				outcome.hammerX,
				outcome.quality,
				outcome.snapped,
				true,
				outcome.strength,
				outcome.nailCompleted
			)
		end
	end
end

-- Where your own nail's head is, as last drawn; nil while the nail isn't
-- standing whole (between nails) or your bench isn't drawn yet. The
-- tutorial's hit ring sits on it (Client.Controllers.Tutorial).
function StationRenderer.myNailHead(): Vector3?
	for station, view in views do
		if isMine(station) then
			return if view.nailShown == 2 and not view.boss then nailHeadPosition(view) else nil
		end
	end
	return nil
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
