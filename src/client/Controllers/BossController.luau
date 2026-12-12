--!strict
-- The boss itself. While a station's "Boss" attribute names a boss, it
-- stands right behind the bench, facing the camera, as close as its moves
-- let it (Shared.Logic.BossSpot):
--   arriving  it drops from above and lands with a thud and dust (the
--             dragon glides down), then shows off its signature move
--   fighting  it breathes and looks about, does its signature move every
--             BossAnim.SIGNATURE_EVERY seconds, and flinches at every strike
--   beaten    the strike that drives a nail home bursts it into its chunks,
--             which fly up and out and fade
--   gone      if the fight ends any other way it leaps away
-- Its meshes come from ReplicatedStorage.BossMeshes (Server.Systems.BossMeshes)
-- and its texture sets from ReplicatedStorage.BossLooks; the poses from
-- Shared.BossAnim. Without its meshes (not uploaded, or not loaded) the
-- fight goes on without it on screen.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local BossMesh = require(Shared.BossMesh)
local BossAnim = require(Shared.BossAnim)
local BossSpot = require(Shared.Logic.BossSpot)

local Client = script.Parent.Parent
local Sounds = require(Client.Sounds)
local RunController = require(script.Parent.RunController)
local BossArena = require(script.Parent.BossArena)

type Clip = BossAnim.Clip
type Pose = BossAnim.Pose

local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local MESH_WAIT = 15 -- seconds to wait for a boss's meshes to arrive
local LEAVE_GRACE = 0.3 -- a cleared Boss waits this long for the strike that won it
local DUST = {
	golem = Color3.fromRGB(150, 146, 140),
	treant = Color3.fromRGB(128, 116, 88),
	guardian = Color3.fromRGB(140, 138, 136),
	titan = Color3.fromRGB(70, 60, 70),
	serpent = Color3.fromRGB(170, 150, 200),
	dragon = Color3.fromRGB(120, 80, 70),
} :: { [string]: Color3 }

type Bone = {
	name: string,
	parent: Bone?,
	pivot: CFrame,
	unpivot: CFrame,
	world: CFrame,
}

type Piece = {
	part: BasePart,
	bone: Bone,
	rest: CFrame,
	velocity: Vector3,
	spin: Vector3, -- radians a second about X, Y, Z
	angle: Vector3, -- turned so far since the burst
	turned: CFrame,
	at: Vector3,
}

type Glow = { light: PointLight, base: number }

type Rig = {
	id: string,
	station: Model,
	model: Model,
	bones: { Bone },
	byName: { [string]: Bone },
	pieces: { Piece },
	parts: { BasePart },
	frames: { CFrame },
	glows: { Glow },
	feet: Attachment,
	dust: ParticleEmitter,
	origin: CFrame,
	height: number,
	clip: Clip,
	clipStart: number,
	fired: { [string]: boolean },
	nextSignature: number,
	hitStart: number,
	state: "fighting" | "leaving" | "dying",
	endAt: number,
	burstStart: number,
	leaveAt: number?,
}

type Watch = {
	sync: () -> (),
	connections: { RBXScriptConnection },
	after: number, -- the last boss is still bursting or leaving until then
}

local BossController = {}

local localPlayer = Players.LocalPlayer
local rigs: { [Model]: Rig } = {}
local fading: { Rig } = {} -- beaten or gone, still on screen
local watches: { [Model]: Watch } = {}
local events: { [string]: { [string]: { BossAnim.Event } } } = {}
local leaving: { Model } = {} -- reused every frame
local folder: Folder

local function attr<T>(station: Model, name: string, default: T): T
	local value = station:GetAttribute(name)
	if value == nil then
		return default
	end
	return value :: any
end

local function isMine(station: Model): boolean
	return localPlayer:GetAttribute("Station") == station.Name
end

-- Where a boss stands for this station: right behind the bench, on the
-- ground, facing +Z (the camera).
local function spot(station: Model, id: string, exclude: { Instance }): CFrame?
	local point = station:FindFirstChild("NailPoint")
	if not point or not point:IsA("BasePart") then
		return nil
	end
	local at = point.Position + Vector3.new(0, 0, -BossSpot.distance(id))
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude
	params.IgnoreWater = true
	-- from a little above the nail's height, so no roof or beam overhead is taken for the ground
	local hit = Workspace:Raycast(at + Vector3.new(0, 8, 0), Vector3.new(0, -30, 0), params)
	local y = if hit then hit.Position.Y else point.Position.Y - 3
	return CFrame.new(at.X, y, at.Z) * CFrame.Angles(0, math.pi, 0)
end

local function makeDust(rig: Rig, colour: Color3)
	local dust = Instance.new("ParticleEmitter")
	dust.Name = "Dust"
	dust.Texture = SMOKE
	dust.Enabled = false
	dust.Color = ColorSequence.new(colour)
	dust.LightEmission = 0
	dust.LightInfluence = 1
	dust.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.2),
		NumberSequenceKeypoint.new(1, 4.5),
	})
	dust.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(1, 1),
	})
	dust.Lifetime = NumberRange.new(0.8, 1.4)
	dust.Speed = NumberRange.new(6, 12)
	dust.SpreadAngle = Vector2.new(80, 10)
	dust.Acceleration = Vector3.new(0, 2, 0)
	dust.Drag = 3
	dust.Rotation = NumberRange.new(0, 360)
	dust.RotSpeed = NumberRange.new(-40, 40)
	dust.EmissionDirection = Enum.NormalId.Top
	dust.Parent = rig.feet
	rig.dust = dust
end

-- Every bone's place for `pose`, parents first.
local function solve(rig: Rig, pose: Pose)
	for _, bone in rig.bones do
		local turn = pose.bones[bone.name]
		local own = if turn
			then bone.pivot * CFrame.Angles(turn.X, turn.Y, turn.Z) * bone.unpivot
			else CFrame.identity
		bone.world = if bone.parent then bone.parent.world * own else own
	end
end

local function place(rig: Rig, pose: Pose)
	solve(rig, pose)
	local root = rig.origin
		* CFrame.new(pose.root)
		* CFrame.Angles(pose.tilt.X, pose.tilt.Y, pose.tilt.Z)
	for i, piece in rig.pieces do
		rig.frames[i] = root * piece.bone.world * piece.rest
	end
	Workspace:BulkMoveTo(rig.parts, rig.frames, Enum.BulkMoveMode.FireCFrameChanged)
end

local function build(station: Model, id: string): Rig?
	local info = BossMesh[id]
	local meshes = ReplicatedStorage:FindFirstChild("BossMeshes")
	local source = meshes and meshes:FindFirstChild(id)
	if not info or not source then
		return nil
	end
	local looks = ReplicatedStorage:FindFirstChild("BossLooks")
	local model = Instance.new("Model")
	model.Name = `Boss_{id}`
	local origin = spot(station, id, { model, folder })
	if not origin then
		model:Destroy()
		return nil
	end

	local bones: { Bone } = {}
	local byName: { [string]: Bone } = {}
	for _, part in info.parts do
		local bone: Bone = {
			name = part.name,
			parent = nil,
			pivot = CFrame.new(part.pivot),
			unpivot = CFrame.new(-part.pivot),
			world = CFrame.identity,
		}
		byName[part.name] = bone
	end
	-- parents before children
	local placed: { [string]: boolean } = {}
	for _ = 1, #info.parts do
		for _, part in info.parts do
			if not placed[part.name] and (not part.parent or placed[part.parent]) then
				local bone = byName[part.name]
				bone.parent = if part.parent then byName[part.parent] else nil
				table.insert(bones, bone)
				placed[part.name] = true
			end
		end
	end

	local pieces: { Piece } = {}
	local parts: { BasePart } = {}
	local firstChunk: { [string]: BasePart } = {}
	for _, part in info.parts do
		for _, chunk in part.chunks do
			local template = source:FindFirstChild(chunk.mesh)
			if not template or not template:IsA("BasePart") then
				continue
			end
			local copy = template:Clone()
			local look = looks and looks:FindFirstChild(chunk.look)
			if look and look:IsA("SurfaceAppearance") then
				look:Clone().Parent = copy
			elseif copy:IsA("MeshPart") and info.colorMaps[chunk.look] then
				copy.TextureID = info.colorMaps[chunk.look] -- at least its colours
			end
			copy.Parent = model
			table.insert(pieces, {
				part = copy,
				bone = byName[part.name],
				rest = template.CFrame,
				velocity = Vector3.zero,
				spin = Vector3.zero,
				angle = Vector3.zero,
				turned = CFrame.identity,
				at = Vector3.zero,
			})
			table.insert(parts, copy)
			firstChunk[part.name] = firstChunk[part.name] or copy
		end
	end
	if #pieces == 0 then
		model:Destroy()
		return nil
	end

	local feetPart = Instance.new("Part")
	feetPart.Name = "Feet"
	feetPart.Anchored = true
	feetPart.CanCollide = false
	feetPart.CanQuery = false
	feetPart.CanTouch = false
	feetPart.Transparency = 1
	feetPart.Size = Vector3.new(1, 1, 1)
	feetPart.CFrame = origin
	feetPart.Parent = model
	local feet = Instance.new("Attachment")
	feet.Parent = feetPart

	-- the glow's lights, each on its part's first chunk
	local glows: { Glow } = {}
	for _, spec in info.lights do
		local host = firstChunk[spec.part]
		if not host then
			continue
		end
		-- the chunk still sits at its rest place in boss space
		local att = Instance.new("Attachment")
		att.CFrame = host.CFrame:Inverse() * CFrame.new(spec.position)
		att.Parent = host
		local light = Instance.new("PointLight")
		light.Color = info.tint
		light.Range = 8
		light.Brightness = 1.2
		light.Shadows = false
		light.Parent = att
		table.insert(glows, { light = light, base = 1.2 })
	end

	local rig: Rig = {
		id = id,
		station = station,
		model = model,
		bones = bones,
		byName = byName,
		pieces = pieces,
		parts = parts,
		frames = table.create(#parts, CFrame.identity),
		glows = glows,
		feet = feet,
		dust = nil :: any,
		origin = origin,
		height = info.max.Y - info.min.Y,
		clip = "drop",
		clipStart = os.clock(),
		fired = {},
		nextSignature = math.huge,
		hitStart = -math.huge,
		state = "fighting",
		endAt = math.huge,
		burstStart = 0,
		leaveAt = nil,
	}
	makeDust(rig, DUST[id] or Color3.fromRGB(140, 135, 128))
	model.Parent = folder -- BulkMoveTo moves only parts in the Workspace
	place(rig, BossAnim.pose(id, "drop", 0))
	return rig
end

local function play(rig: Rig, clip: Clip, now: number)
	rig.clip = clip
	rig.clipStart = now
	rig.fired = {}
	if clip == "signature" and isMine(rig.station) then
		BossArena.flare() -- the courtyard flares with it
	end
end

local function shake(rig: Rig, amount: number)
	if isMine(rig.station) then
		RunController.addShake(amount)
	end
end

local function onEvent(rig: Rig, name: string)
	if
		isMine(rig.station)
		and (name == "land" or name == "slam" or name == "strike" or name == "roar")
	then
		BossArena.pulse()
	end
	if name == "land" or name == "slam" or name == "strike" then
		rig.dust:Emit(if name == "land" then 40 else 24)
		Sounds.play("thump", if name == "land" then 0.55 else 0.7, 1.4)
		shake(rig, if name == "land" then 1.0 else 0.6)
	elseif name == "roar" then
		Sounds.play("thump", 0.4, 1.2)
		shake(rig, 0.7)
	end
end

-- Beaten: every chunk flies off from where it is now.
local function burst(rig: Rig, now: number)
	rig.state = "dying"
	rig.burstStart = now
	rig.endAt = now + BossAnim.BURST_TIME
	local centre = rig.origin.Position + Vector3.new(0, rig.height * 0.5, 0)
	for i, piece in rig.pieces do
		local cf = rig.frames[i]
		local velocity, spin = BossAnim.burst(i, centre, cf.Position)
		piece.velocity = velocity
		piece.spin = spin
		piece.angle = Vector3.zero
		piece.turned = cf.Rotation
		piece.at = cf.Position
	end
	for _, glow in rig.glows do
		glow.light.Brightness = 6
		glow.light.Range = 14
	end
	rig.dust:Emit(60)
	if isMine(rig.station) then
		BossArena.finish(true)
	end
	Sounds.play("hitStone", 0.6, 1.4)
	Sounds.play("thump", 0.5, 1.5)
	shake(rig, 1.4)
end

local function leave(rig: Rig, now: number)
	rig.state = "leaving"
	play(rig, "leave", now)
	rig.endAt = now + BossAnim.LENGTH.leave
	rig.dust:Emit(16)
	if isMine(rig.station) then
		BossArena.finish(false)
	end
	Sounds.play("whoosh", 0.6, 1.2)
end

-- Off the station (bursting or leaving, set up first): the next boss may come.
local function retire(station: Model)
	local rig = rigs[station]
	if not rig then
		return
	end
	rigs[station] = nil
	table.insert(fading, rig)
	local watch = watches[station]
	if watch then
		watch.after = rig.endAt
		watch.sync()
	end
end

local function eventsOf(id: string, clip: Clip): { BossAnim.Event }
	local byClip = events[id]
	if not byClip then
		byClip = {}
		events[id] = byClip
	end
	local list = byClip[clip]
	if not list then
		list = BossAnim.events(id, clip)
		byClip[clip] = list
	end
	return list
end

local function update(rig: Rig, now: number, dt: number): boolean
	if rig.state == "dying" then
		local t = now - rig.burstStart
		local fade = math.clamp((t - (BossAnim.BURST_TIME - 0.6)) / 0.6, 0, 1)
		local floor = rig.origin.Position.Y + 0.3
		for i, piece in rig.pieces do
			local velocity = piece.velocity - Vector3.new(0, BossAnim.GRAVITY * dt, 0)
			local at = piece.at + velocity * dt
			if at.Y < floor then -- the pieces bounce and tumble on the ground, not through it
				at = Vector3.new(at.X, floor, at.Z)
				velocity = Vector3.new(velocity.X * 0.6, -velocity.Y * 0.3, velocity.Z * 0.6)
				piece.spin *= 0.6
			end
			piece.velocity, piece.at = velocity, at
			piece.angle += piece.spin * dt
			local a = piece.angle
			rig.frames[i] = CFrame.new(at) * CFrame.Angles(a.X, a.Y, a.Z) * piece.turned
			if fade > 0 then
				piece.part.Transparency = fade
			end
		end
		Workspace:BulkMoveTo(rig.parts, rig.frames, Enum.BulkMoveMode.FireCFrameChanged)
		for _, glow in rig.glows do
			glow.light.Brightness = 6 * math.exp(-t * 4)
		end
		return now < rig.endAt
	end

	local t = now - rig.clipStart
	for _, e in eventsOf(rig.id, rig.clip) do
		if t >= e.at and not rig.fired[e.name] then
			rig.fired[e.name] = true
			onEvent(rig, e.name)
		end
	end
	if rig.state == "fighting" then
		if rig.clip == "drop" and t >= BossAnim.LENGTH.drop then
			play(rig, "idle", now)
			rig.nextSignature = now + 0.4 -- shows off as soon as it's down
		elseif rig.clip == "signature" and t >= BossAnim.LENGTH.signature then
			play(rig, "idle", now)
		elseif rig.clip == "idle" and now >= rig.nextSignature then
			play(rig, "signature", now)
			rig.nextSignature = now + BossAnim.LENGTH.signature + BossAnim.SIGNATURE_EVERY
		end
	end
	t = now - rig.clipStart
	local pose = BossAnim.pose(rig.id, rig.clip, t)
	local sinceHit = now - rig.hitStart
	if sinceHit < BossAnim.LENGTH.hit and rig.clip ~= "drop" and rig.state == "fighting" then
		pose = BossAnim.add(pose, BossAnim.pose(rig.id, "hit", sinceHit))
	end
	place(rig, pose)
	-- the glow swells while it shows off
	local swell = if rig.clip == "signature"
		then math.sin(math.clamp(t / BossAnim.LENGTH.signature, 0, 1) * math.pi)
		else 0
	for _, glow in rig.glows do
		glow.light.Brightness = glow.base * (1 + 1.5 * swell)
	end
	if rig.state == "leaving" then
		return now < rig.endAt
	end
	return true
end

-- A boss's meshes, once all of its chunks have arrived (or MESH_WAIT has passed).
local function waitForMeshes(id: string)
	local info = BossMesh[id]
	local meshes = ReplicatedStorage:WaitForChild("BossMeshes", MESH_WAIT)
	local source = meshes and meshes:WaitForChild(id, MESH_WAIT)
	if not info or not source then
		return
	end
	local want = 0
	for _, part in info.parts do
		want += #part.chunks
	end
	local deadline = os.clock() + MESH_WAIT
	while #source:GetChildren() < want and os.clock() < deadline do
		task.wait(0.2)
	end
end

local function watch(station: Model)
	if watches[station] then
		return
	end
	local lastSeq = attr(station, "StrikeSeq", 0)
	local building = false
	local pending = false
	local record: Watch

	local function sync()
		if watches[station] ~= record then
			return -- the station is gone
		end
		local id = attr(station, "Boss", "")
		local rig = rigs[station]
		if rig then
			if rig.id == id then
				rig.leaveAt = nil -- cleared and back within the grace
			elseif rig.state == "fighting" and not rig.leaveAt then
				-- cleared or replaced: the strike that won it may be a moment behind,
				-- and the next boss comes once this one has burst or gone (retire)
				rig.leaveAt = os.clock() + LEAVE_GRACE
			end
			return
		end
		if id == "" or not BossMesh[id] or building then
			return
		end
		local wait = record.after - os.clock()
		if wait > 0 then
			if not pending then
				pending = true
				task.delay(wait, function()
					pending = false
					sync()
				end)
			end
			return
		end
		building = true
		task.spawn(function()
			waitForMeshes(id)
			building = false
			if watches[station] ~= record or rigs[station] then
				return
			end
			if attr(station, "Boss", "") ~= id then
				sync() -- it changed while the meshes came
				return
			end
			local made = build(station, id)
			if made then
				rigs[station] = made
				if isMine(station) then
					-- the courtyard round your bench turns the boss's way
					local o = made.origin.Position
					BossArena.begin(id, station, Vector3.new(o.X, o.Y, o.Z + BossSpot.distance(id)))
				end
			end
		end)
	end

	local function onStrike()
		local seq = attr(station, "StrikeSeq", 0)
		if seq <= lastSeq then
			lastSeq = seq
			return
		end
		lastSeq = seq
		local rig = rigs[station]
		if not rig or rig.state ~= "fighting" then
			return
		end
		local now = os.clock()
		if attr(station, "StrikeBossWon", false) then
			burst(rig, now)
			retire(station)
		elseif
			attr(station, "StrikeQuality", "") ~= "Miss" and not attr(station, "Snapped", false)
		then
			rig.hitStart = now
		end
	end

	record = { sync = sync, connections = {}, after = 0 }
	watches[station] = record
	table.insert(record.connections, station:GetAttributeChangedSignal("Boss"):Connect(sync))
	table.insert(
		record.connections,
		station:GetAttributeChangedSignal("StrikeSeq"):Connect(onStrike)
	)
	sync()
end

local function unwatch(station: Model)
	local record = watches[station]
	if record then
		watches[station] = nil
		for _, connection in record.connections do
			connection:Disconnect()
		end
	end
	local rig = rigs[station]
	if rig then
		rigs[station] = nil
		rig.model:Destroy()
		if isMine(station) then
			BossArena.finish(false)
		end
	end
end

function BossController.init()
	folder = Instance.new("Folder")
	folder.Name = "Bosses"
	folder.Parent = Workspace
end

function BossController.start()
	local stations = Workspace:WaitForChild("Stations")
	for _, station in stations:GetChildren() do
		if station:IsA("Model") then
			watch(station)
		end
	end
	stations.ChildAdded:Connect(function(child: Instance)
		if child:IsA("Model") then
			watch(child)
		end
	end)
	stations.ChildRemoved:Connect(function(child: Instance)
		if child:IsA("Model") then
			unwatch(child)
		end
	end)
	-- meshes that arrive after a fight began (a slow load): bring its boss in
	task.spawn(function()
		local meshes = ReplicatedStorage:WaitForChild("BossMeshes")
		meshes.ChildAdded:Connect(function()
			for _, record in watches do
				record.sync()
			end
		end)
	end)

	local last = os.clock()
	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		local dt = math.min(now - last, 0.1)
		last = now
		for station, rig in rigs do
			if rig.leaveAt and now >= rig.leaveAt and rig.state == "fighting" then
				table.insert(leaving, station)
			end
		end
		for _, station in leaving do -- out of the loop: retiring may bring in the next boss
			local rig = rigs[station]
			if rig then
				rig.leaveAt = nil
				leave(rig, now)
				retire(station)
			end
		end
		table.clear(leaving)
		for _, rig in rigs do
			update(rig, now, dt)
		end
		for i = #fading, 1, -1 do
			local rig = fading[i]
			if not update(rig, now, dt) then
				table.remove(fading, i)
				rig.model:Destroy()
			end
		end
	end)
end

return BossController
