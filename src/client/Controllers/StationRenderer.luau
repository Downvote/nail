--!strict
-- Draws every bench's nail and swinging hammer locally. Other players'
-- benches render from replicated attributes; your own bench renders from the
-- predicted run so strikes feel instant.
--
-- Hammer rig: the handle points away from the camera to a grip point behind
-- the nail. The hammer sways left/right; a strike rotates it about the grip
-- so the head comes straight down onto the nail.

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)
local Run = require(Shared.Logic.Run)
local State = require(script.Parent.Parent.State)
local Sounds = require(script.Parent.Parent.Sounds)

type StrikeOutcome = Types.StrikeOutcome

local HANDLE_LENGTH = 6
local HOVER = 2.6 -- raised gap above the nail head
local SHAFT_LENGTH = Config.NAIL_EXPOSED + 0.5
local HEAD_THICKNESS = 0.2
local NAIL_COLOR = Color3.fromHex("#C9CDD2")
local DOWN_TIME, HOLD_TIME, UP_TIME = 0.07, 0.06, 0.24
local SLAM_TOTAL = DOWN_TIME + HOLD_TIME + UP_TIME
local BLEND_TIME = 0.3
local FLUSH_TIME = 0.45 -- a finished nail sits flush this long before the next drops in
local DROP_HEIGHT = 6

local QUALITY_COLORS: { [string]: Color3 } = {
	Perfect = Color3.fromHex("#FFD54A"),
	Good = Color3.fromHex("#B8F28C"),
	Off = Color3.fromHex("#FF8A3D"),
	Miss = Color3.fromHex("#A89880"),
}

type Visual = {
	active: boolean,
	depth: number,
	bend: number,
	swayStart: number,
	swayPeriod: number,
	swaySlowAt: number,
	materialIndex: number,
	snapped: boolean,
}

type Slam = {
	start: number,
	x: number, -- sway units
	quality: string,
	scale: number,
	impacted: boolean,
	isLocal: boolean,
	snapped: boolean,
}

type View = {
	station: Model,
	nailPoint: BasePart,
	folder: Folder,
	shaft: Part,
	head: Part,
	fx: Attachment,
	sparks: ParticleEmitter,
	dust: ParticleEmitter,
	hammer: Model?,
	hammerHead: Part?,
	hammerHandle: Part?,
	hammerKey: string,
	headHeight: number,
	slam: Slam?,
	lastSeq: number,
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
}

local StationRenderer = {}

local localPlayer = Players.LocalPlayer
local views: { [Model]: View } = {}
local visualsFolder: Folder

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
			materialIndex = run.materialIndex,
			snapped = not run.active and math.abs(run.bend) >= 1,
		}
	end
	return {
		active = attr(station, "Active", false),
		depth = attr(station, "Depth", 0),
		bend = attr(station, "Bend", 0),
		swayStart = attr(station, "SwayStart", 0),
		swayPeriod = attr(station, "SwayPeriod", 2.6),
		swaySlowAt = attr(station, "SwaySlowAt", 0),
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
local function buildHammer(view: View)
	local station = view.station
	local templateId = attr(station, "HammerTemplate", Config.STARTER_HAMMER)
	local mutationsCsv = attr(station, "HammerMutations", "")
	local size = math.clamp(attr(station, "HammerSize", 1), 0.5, Config.MAX_EFFECTIVE_SIZE)
	local key = `{templateId}|{mutationsCsv}|{size}`
	if key == view.hammerKey and view.hammer then
		return
	end
	view.hammerKey = key
	if view.hammer then
		view.hammer:Destroy()
	end

	local template = Config.HAMMER_BY_ID[templateId] or Config.HAMMER_BY_ID[Config.STARTER_HAMMER]
	local faceDiameter = 2 * Config.HAMMER_FACE_HALF * size
	local headHeight = 1.4 * math.sqrt(size)

	local model = Instance.new("Model")
	model.Name = "Hammer"
	local head = visualPart({
		Name = "Head",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(headHeight, faceDiameter, faceDiameter),
		Material = materialEnum(template.headMaterial),
		Color = Color3.fromHex(template.headColor),
		Parent = model,
	})
	local handle = visualPart({
		Name = "Handle",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(HANDLE_LENGTH, 0.42, 0.42),
		Material = Enum.Material.Wood,
		Color = Color3.fromHex(template.handleColor),
		Parent = model,
	})

	-- Mutated hammers glitter in their first mutation's colour.
	local firstMutation = string.split(mutationsCsv, ",")[1]
	local mutation = firstMutation and Config.MUTATION_BY_ID[firstMutation]
	if mutation then
		local glitter = Instance.new("ParticleEmitter")
		glitter.Color = ColorSequence.new(Color3.fromHex(mutation.color))
		glitter.LightEmission = 1
		glitter.Rate = 8
		glitter.Lifetime = NumberRange.new(0.5, 0.9)
		glitter.Speed = NumberRange.new(0.5, 1.5)
		glitter.SpreadAngle = Vector2.new(180, 180)
		glitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.25),
			NumberSequenceKeypoint.new(1, 0),
		})
		glitter.Parent = head
	end

	model.Parent = view.folder
	view.hammer = model
	view.hammerHead = head
	view.hammerHandle = handle
	view.headHeight = headHeight
end

local function makeEmitters(parent: Attachment): (ParticleEmitter, ParticleEmitter)
	local sparks = Instance.new("ParticleEmitter")
	sparks.Enabled = false
	sparks.LightEmission = 1
	sparks.Lifetime = NumberRange.new(0.2, 0.45)
	sparks.Speed = NumberRange.new(12, 22)
	sparks.SpreadAngle = Vector2.new(75, 75)
	sparks.EmissionDirection = Enum.NormalId.Top
	sparks.Acceleration = Vector3.new(0, -45, 0)
	sparks.Drag = 2
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.3),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparks.Parent = parent

	local dust = Instance.new("ParticleEmitter")
	dust.Enabled = false
	dust.Lifetime = NumberRange.new(0.5, 0.9)
	dust.Speed = NumberRange.new(3, 7)
	dust.SpreadAngle = Vector2.new(180, 30)
	dust.EmissionDirection = Enum.NormalId.Top
	dust.Acceleration = Vector3.new(0, 3, 0)
	dust.Drag = 3
	dust.Color = ColorSequence.new(Color3.fromHex("#BFAE95"))
	dust.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(1, 1),
	})
	dust.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.5),
		NumberSequenceKeypoint.new(1, 1.4),
	})
	dust.Parent = parent
	return sparks, dust
end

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
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(SHAFT_LENGTH, 0.28, 0.28),
		Material = Enum.Material.Metal,
		Color = NAIL_COLOR,
		Parent = folder,
	})
	local head = visualPart({
		Name = "NailHead",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(HEAD_THICKNESS, 2 * Config.NAIL_HEAD_RADIUS, 2 * Config.NAIL_HEAD_RADIUS),
		Material = Enum.Material.Metal,
		Color = NAIL_COLOR,
		Parent = folder,
	})

	local fx = Instance.new("Attachment")
	fx.Name = "ImpactFx"
	fx.Parent = Workspace.Terrain
	local sparks, dust = makeEmitters(fx)

	local view: View = {
		station = station,
		nailPoint = nailPoint,
		folder = folder,
		shaft = shaft,
		head = head,
		fx = fx,
		sparks = sparks,
		dust = dust,
		hammer = nil,
		hammerHead = nil,
		hammerHandle = nil,
		hammerKey = "",
		headHeight = 1.4,
		slam = nil,
		lastSeq = attr(station, "StrikeSeq", 0),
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
		local now = os.clock()
		view.heldDepth, view.heldBend, view.holdUntil = view.shownDepth, view.shownBend, now + DOWN_TIME
		view.slam = {
			start = now,
			x = attr(station, "StrikeX", 0),
			quality = attr(station, "StrikeQuality", "Good"),
			scale = 1,
			impacted = false,
			isLocal = false,
			snapped = attr(station, "Snapped", false),
		}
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
		view.folder:Destroy()
		view.fx:Destroy()
		views[station :: Model] = nil
	end
end

---------------------------------------------------------------------------
-- Effects
---------------------------------------------------------------------------
local function burst(view: View, position: Vector3, quality: string, strength: number)
	view.fx.WorldPosition = position
	local color = QUALITY_COLORS[quality] or QUALITY_COLORS.Good
	view.sparks.Color = ColorSequence.new(color)
	if quality == "Perfect" then
		view.sparks:Emit(math.floor(14 + 6 * strength))
	elseif quality == "Good" then
		view.sparks:Emit(8)
	elseif quality == "Off" then
		view.sparks:Emit(6)
		view.dust:Emit(4)
	else
		view.dust:Emit(8)
	end
end

local function flingNailTop(view: View, bend: number)
	local direction = if bend >= 0 then 1 else -1
	local head = view.head:Clone()
	head.Anchored = false
	head.CanCollide = true
	head.Parent = visualsFolder
	head.AssemblyLinearVelocity = Vector3.new(direction * 16, 26, 8)
	head.AssemblyAngularVelocity = Vector3.new(math.random(-20, 20), math.random(-20, 20), math.random(-20, 20))
	Debris:AddItem(head, 3)

	local piece = visualPart({
		Name = "NailPiece",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.4, 0.28, 0.28),
		Material = Enum.Material.Metal,
		Color = NAIL_COLOR,
		CFrame = view.head.CFrame * CFrame.new(-0.8, 0, 0),
		Parent = visualsFolder,
	})
	piece.Anchored = false
	piece.CanCollide = true
	piece.AssemblyLinearVelocity = Vector3.new(direction * 12, 20, 6)
	piece.AssemblyAngularVelocity = Vector3.new(0, 0, direction * -25)
	Debris:AddItem(piece, 3)
end

---------------------------------------------------------------------------
-- Per-frame update
---------------------------------------------------------------------------
local function poseNail(view: View, depth: number, bend: number, snapped: boolean, dropOffset: number)
	local P = view.nailPoint.Position + Vector3.new(0, dropOffset, 0)
	local tilt = math.clamp(bend, -1, 1) * Config.MAX_TILT
	local exposed = Config.NAIL_EXPOSED * (1 - math.clamp(depth, 0, 1))
	if snapped then
		exposed = math.min(exposed, 0.35) -- a jagged stub
	end
	local up = Vector3.new(math.sin(tilt), math.cos(tilt), 0)
	local orient = CFrame.Angles(0, 0, -tilt) * CFrame.Angles(0, 0, math.pi / 2)
	view.shaft.CFrame = CFrame.new(P + up * (exposed - SHAFT_LENGTH / 2)) * orient
	view.head.CFrame = CFrame.new(P + up * (exposed + HEAD_THICKNESS / 2)) * orient
	view.head.Transparency = if snapped then 1 else 0
end

-- Height of the nail head's top above the block, as poseNail draws it.
local function nailTopY(depth: number, bend: number, snapped: boolean): number
	local tilt = math.clamp(bend, -1, 1) * Config.MAX_TILT
	local exposed = Config.NAIL_EXPOSED * (1 - math.clamp(depth, 0, 1))
	if snapped then
		return math.min(exposed, 0.35) * math.cos(tilt)
	end
	return (exposed + HEAD_THICKNESS) * math.cos(tilt)
end

-- phi is the handle's angle above level. The grip slides toward the player as
-- the hammer rises, so the head always travels straight up and down over the
-- nail line (z = 0) instead of landing behind the nail.
local function poseHammer(view: View, xStuds: number, phi: number)
	local head, handle = view.hammerHead, view.hammerHandle
	if not head or not handle then
		return
	end
	local P = view.nailPoint.Position
	local grip = P + Vector3.new(xStuds, view.gripY, -HANDLE_LENGTH * math.cos(phi))
	local along = Vector3.new(0, math.sin(phi), math.cos(phi))
	local headAxis = Vector3.new(0, math.cos(phi), -math.sin(phi))
	head.CFrame = CFrame.fromMatrix(grip + along * HANDLE_LENGTH, headAxis, Vector3.xAxis)
	handle.CFrame = CFrame.fromMatrix(grip + along * (HANDLE_LENGTH / 2), along, Vector3.xAxis)
end

-- Handle angle that puts the hammer face at height `surfaceY` above the block.
local function impactPhi(view: View, surfaceY: number): number
	local centerY = surfaceY + view.headHeight / 2
	return math.asin(math.clamp((centerY - view.gripY) / HANDLE_LENGTH, -1, 1))
end

local function updateView(view: View, now: number, serverNow: number)
	local visual = readVisual(view)
	local dt = if view.lastNow > 0 then math.min(now - view.lastNow, 0.1) else 0
	view.lastNow = now

	-- New material: show the finished nail flush, then drop a fresh one in.
	if visual.materialIndex ~= view.lastMaterial then
		if visual.materialIndex > view.lastMaterial and visual.active then
			view.flushUntil = math.max(now, view.holdUntil) + FLUSH_TIME
			view.dropStart = view.flushUntil
		end
		view.lastMaterial = visual.materialIndex
	end

	-- Nail
	local depth, bend = visual.depth, visual.bend
	if now < view.holdUntil then
		depth, bend = view.heldDepth, view.heldBend
	elseif now < view.flushUntil then
		depth, bend = 1, view.heldBend * 0.3
	end
	local dropOffset = 0
	if view.dropStart > 0 and now >= view.flushUntil then
		local k = (now - view.dropStart) / 0.35
		if k < 1 then
			dropOffset = DROP_HEIGHT * (1 - smooth(k))
		else
			view.dropStart = 0
		end
	elseif view.dropStart > 0 then
		dropOffset = 0
	end

	local slam = view.slam
	local snappedNow = visual.snapped and not (slam and not slam.impacted)
	poseNail(view, depth, bend, snappedNow, dropOffset)
	view.shownDepth, view.shownBend = depth, bend
	if not visual.snapped then
		view.snapShown = false
	end

	-- Keep the pivot level with the nail head, so a hit lands with the handle
	-- flat and the raised hammer hovers the same distance above any depth.
	local nailTop = nailTopY(depth, bend, snappedNow)
	local gripTarget = nailTop + view.headHeight / 2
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

	local phiReady = math.asin(HOVER / HANDLE_LENGTH)
	if not visual.active then
		phiReady += 0.03 * math.sin(now * 2 + view.nailPoint.Position.X)
	end
	local phi = phiReady

	if slam then
		local elapsed = (now - slam.start) / slam.scale
		-- A hit lands on the nail as currently shown (so the hammer follows it
		-- down when it's driven in). A miss stops level with the nail head,
		-- beside it, rather than swinging through a bent nail into the block.
		local phiImpact = if slam.quality == "Miss" then 0 else impactPhi(view, nailTop)
		local p: number
		if elapsed < DOWN_TIME then
			p = easeIn(elapsed / DOWN_TIME)
			x = slam.x
		elseif elapsed < DOWN_TIME + HOLD_TIME then
			p = 1
			x = slam.x
		elseif elapsed < SLAM_TOTAL then
			local up = (elapsed - DOWN_TIME - HOLD_TIME) / UP_TIME
			p = 1 - smooth(up)
			x = slam.x + (x - slam.x) * smooth(up)
		else
			p = 0
			view.slam = nil
		end
		phi = phiReady + (phiImpact - phiReady) * p

		if not slam.impacted and elapsed >= DOWN_TIME then
			slam.impacted = true
			local P = view.nailPoint.Position
			local impactPoint = if slam.quality == "Miss"
				then P + Vector3.new(slam.x * Config.SWAY_HALF_WIDTH, nailTop, 0)
				else view.head.Position
			burst(view, impactPoint, slam.quality, 1)
			if slam.snapped and not view.snapShown then
				view.snapShown = true
				flingNailTop(view, visual.bend)
			end
			if slam.isLocal then
				if slam.snapped then
					Sounds.play("snap", 0.6)
				elseif slam.quality == "Perfect" then
					Sounds.play("hit", 1.1)
					Sounds.play("perfect", 1.2)
				elseif slam.quality == "Miss" then
					Sounds.play("hit", 0.7)
				else
					Sounds.play("hit", 0.95)
				end
			end
		end
	end

	view.lastX = x
	poseHammer(view, x * Config.SWAY_HALF_WIDTH, phi)
end

---------------------------------------------------------------------------
-- Local strikes (predicted)
---------------------------------------------------------------------------
local function onLocalStrike(outcome: StrikeOutcome, cooldown: number)
	for station, view in views do
		if isMine(station) then
			local now = os.clock()
			local scale = math.clamp(cooldown / (SLAM_TOTAL + 0.05), 0.6, 1)
			view.heldDepth, view.heldBend, view.holdUntil = view.shownDepth, view.shownBend, now + DOWN_TIME * scale
			view.slam = {
				start = now,
				x = outcome.hammerX,
				quality = outcome.quality,
				scale = scale,
				impacted = false,
				isLocal = true,
				snapped = outcome.snapped,
			}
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
