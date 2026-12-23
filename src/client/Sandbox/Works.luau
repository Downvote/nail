--!strict
-- What the sandbox's things do for whoever is near them: pads that throw
-- and speed you up, lifts, fans, cannons, wings and jets, bells, note
-- blocks and jukeboxes, and everything that turns, bobs or flickers.
--
-- The server only says what is on, what was poked ("PlotPoke") and what
-- everyone wears ("Wears"); your own body is moved here, on your client,
-- as Roblox has it.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)
local Playlist = require(Shared.Playlist)
local Rules = require(Shared.SandboxRules)
local Items = require(Shared.SandboxItems)
local Models = require(Shared.SandboxModels)
local Signal = require(Shared.Signal)
local Plot = require(Shared.Logic.Plot)
local Client = script.Parent.Parent
local State = require(Client.State)
local Sounds = require(Client.Sounds)
local Music = require(Client.Controllers.Music)
local World = require(script.Parent.World)

local CELL = Rules.CELL
-- studs a second
local WALK = 16
local BOOST = 38
local BOUNCE = 118
local FAN = 46
local FAN_CELLS = 12
local GLIDE_FALL = -7
local GLIDE_SPEED = 44
local JET = 34
local JET_SPEED = 30
local CANNON = 135
local BOOST_SECONDS = 2.5
local WIRE_SECONDS = 0.12 -- a signal takes this long for each wire
local HEARD = 130 -- studs a bell carries
local ANIMATE = 150 -- studs off things still move
-- at once, the nearest: things that move, lights, rockets, and sounds
-- starting in a tenth of a second (*calls*)
local touchOnly = UserInputService.TouchEnabled and not UserInputService.MouseEnabled
local MOVE_MOST = if touchOnly then 120 else 300
local LIGHTS = if touchOnly then 14 else 40
local ROCKETS = if touchOnly then 4 else 8
local ROCKET_SEEN = 420 -- studs
local SOUNDS = 6
local SONG_HEARD = 110
-- over a plot with a Gravity Core: this share of the pull, and jumps this
-- many times as high
local LIGHT = 0.3
local LEAP = 2.6

local Works = {
	-- what the lift you stand on can do: the hotbar shows a button for each
	lift = { up = false, down = false },
	LiftChanged = Signal.new() :: Signal.Signal<>,
}

local localPlayer = Players.LocalPlayer
local folder: Folder

---------------------------------------------------------------------------
-- Your body
---------------------------------------------------------------------------
local function body(): (BasePart?, Humanoid?)
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then
		return root, humanoid
	end
	return nil, nil
end

-- From the floor to the middle of the body.
local function height(root: BasePart, humanoid: Humanoid): number
	return if humanoid.RigType == Enum.HumanoidRigType.R6
		then 3
		else humanoid.HipHeight + root.Size.Y / 2
end
Works.height = height
Works.body = body

-- Throws the body with a velocity, out of its walk.
local function launch(root: BasePart, humanoid: Humanoid, velocity: Vector3)
	humanoid:ChangeState(Enum.HumanoidStateType.Freefall)
	root.AssemblyLinearVelocity = velocity
end

local jumpHeld = false
local jumpFresh = false -- pressed since the last frame's effects
local airSince = 0
local gliding = false
local jetting = false
local boostUntil = 0
local lastPad = 0
local plateSent: { [string]: number } = {}
local standing: { site: World.Site, home: number }? = nil -- the lift under you

local function volumeAt(at: Vector3): number
	local camera = Workspace.CurrentCamera
	local far = if camera then (camera.CFrame.Position - at).Magnitude else HEARD
	return math.clamp(1 - far / HEARD, 0, 1) ^ 1.5
end

local soundsAt, soundsNow = 0, 0
local function playAt(name: string, at: Vector3, pitch: number?, volume: number?, exact: boolean?)
	local loud = volumeAt(at) * (volume or 1)
	if loud <= 0.02 then
		return
	end
	local now = os.clock()
	if now - soundsAt > 0.1 then
		soundsAt, soundsNow = now, 0
	end
	soundsNow += 1
	if soundsNow <= SOUNDS then
		Sounds.play(name, pitch, loud, exact)
	end
end

local function setLift(up: boolean, down: boolean)
	local lift = Works.lift
	if lift.up ~= up or lift.down ~= down then
		lift.up, lift.down = up, down
		Works.LiftChanged:Fire()
	end
end

-- Rides the lift you stand on to the next one up (1) or down (-1).
function Works.ride(dir: number)
	local on = standing
	local root, humanoid = body()
	if not on or not root or not humanoid then
		return
	end
	local to = Plot.nextElevator(on.site.plot, on.home, dir)
	if not to then
		return
	end
	local middle = on.site.centre + Plot.offset(on.home)
	local from = root.Position - middle
	local at = on.site.centre
		+ Plot.offset(to)
		+ Vector3.new(from.X, CELL / 2 + height(root, humanoid) + 0.1, from.Z)
	root.CFrame = CFrame.new(at) * root.CFrame.Rotation
	root.AssemblyLinearVelocity = Vector3.zero
	humanoid.Jump = false
	jumpFresh = false
	playAt("whoosh", at, if dir > 0 then 1.3 else 1.05, 0.7)
end

-- Puts your body in a cannon's mouth and fires it.
function Works.fire(site: World.Site, home: number)
	local cell = site.plot.cells[home]
	local root, humanoid = body()
	if not cell or not root or not humanoid or humanoid.SeatPart then
		return
	end
	local foot = World.foot(site, home, cell.rot)
	local barrel = foot.Rotation * CFrame.Angles(math.rad(-48), 0, 0)
	local way = barrel.UpVector
	root.CFrame = CFrame.lookAlong(
		foot * Vector3.new(0, 3, -0.1) + way * 4.5,
		Vector3.new(way.X, 0, way.Z).Unit
	)
	launch(root, humanoid, way * CANNON)
end

-- Sets you down on top of a waystone, or over whatever stands on it.
function Works.warp(site: World.Site, home: number)
	local root, humanoid = body()
	if not root or not humanoid or not site.plot.cells[home] then
		return
	end
	humanoid.Sit = false
	local at: number? = Plot.step(home, 0, 1, 0)
	-- the first two clear cells above it
	while at and not (Plot.free(site.plot, at) and Plot.free(site.plot, Plot.step(at, 0, 1, 0))) do
		at = Plot.step(at, 0, 1, 0)
	end
	local to = at or home
	root.CFrame = CFrame.new(
		site.centre + Plot.offset(to) + Vector3.new(0, height(root, humanoid) - CELL / 2 + 0.2, 0)
	) * root.CFrame.Rotation
	root.AssemblyLinearVelocity = Vector3.zero
	Sounds.play("whoosh", 0.8, 0.8)
end

-- A fan blowing straight up under a point: how many studs down it is.
local function fanUnder(site: World.Site, at: number): number?
	local down: number? = at
	for i = 0, FAN_CELLS do
		if not down then
			return nil
		end
		local cell = Plot.get(site.plot, down)
		if cell then
			if cell.id == "@fan" then
				return if cell.on then i * CELL else nil
			elseif not Plot.free(site.plot, down) then
				return nil
			end
		end
		down = Plot.step(down, 0, -1, 0)
	end
	return nil
end

local function touchPlate(site: World.Site, home: number)
	local key = `{site.slot}:{home}`
	local now = os.clock()
	if now - (plateSent[key] or 0) > 0.6 then
		plateSent[key] = now
		Net.event("PlotUse"):FireServer(site.slot, home)
	end
end

-- What is under your feet and in the air round you, each physics step.
local function onFoot(dt: number)
	local root, humanoid = body()
	if not root or not humanoid then
		return
	end
	local now = os.clock()
	local seated = humanoid.SeatPart ~= nil
	local inAir = humanoid.FloorMaterial == Enum.Material.Air and not seated
	if not inAir then
		airSince = now
	end
	local pressed = jumpFresh
	jumpFresh = false
	local feet = root.Position - Vector3.new(0, height(root, humanoid), 0)
	-- thin things (a pad, a plate) share the cell your feet are in; whole
	-- blocks are under it
	local site, at = World.at(feet + Vector3.new(0, 0.15, 0))
	local thing, home: number? = nil, nil
	if site and at then
		thing, home = Plot.get(site.plot, at)
	end
	local below, belowHome: number? = nil, nil
	if site then
		local under = Plot.at(feet - Vector3.new(0, 0.4, 0) - site.centre)
		if under then
			below, belowHome = Plot.get(site.plot, under)
		end
	end

	standing = nil
	if not seated and site then
		if thing and home then
			if
				thing.id == "@bounce"
				and root.AssemblyLinearVelocity.Y < 12
				and now - lastPad > 0.2
			then
				lastPad = now
				gliding = false
				launch(
					root,
					humanoid,
					Vector3.new(
						root.AssemblyLinearVelocity.X,
						BOUNCE,
						root.AssemblyLinearVelocity.Z
					)
				)
				playAt("thump", feet, 1.7, 0.8)
			elseif thing.id == "@boost" then
				if now > boostUntil - BOOST_SECONDS + 0.4 then
					playAt("whoosh", feet, 1.2, 0.5)
				end
				boostUntil = now + BOOST_SECONDS
			elseif thing.id == "@plate" and not thing.on and not inAir then
				touchPlate(site, home)
			end
		end
		if below and belowHome and below.id == "@elevator" then
			standing = { site = site, home = belowHome }
		end
	end
	local on = standing
	if on then
		setLift(
			Plot.nextElevator(on.site.plot, on.home, 1) ~= nil,
			Plot.nextElevator(on.site.plot, on.home, -1) ~= nil
		)
		if pressed and Works.lift.up then
			Works.ride(1)
		end
	else
		setLift(false, false)
	end

	humanoid.WalkSpeed = if now < boostUntil then BOOST else WALK
	if seated then
		gliding, jetting = false, false
		return
	end

	-- up a fan's column
	if site and at then
		local down = fanUnder(site, at)
		if down then
			-- easing to a stop near the top, so you hover there
			local lift = FAN * math.clamp((FAN_CELLS * CELL - down) / 14, 0.05, 1)
			local v = root.AssemblyLinearVelocity
			if not inAir then
				humanoid:ChangeState(Enum.HumanoidStateType.Freefall)
			end
			root.AssemblyLinearVelocity =
				Vector3.new(v.X, v.Y + (lift - v.Y) * math.min(1, dt * 6), v.Z)
			gliding = false
			return
		end
	end

	-- wings and jets
	local wears = localPlayer:GetAttribute("Wears")
	local aloft = inAir and now - airSince > 0.22
	jetting = wears == "@jetpack" and jumpHeld and aloft
	if wears == "@glider" and aloft then
		if pressed then
			gliding = not gliding
			playAt("whoosh", root.Position, 0.9, 0.5)
		end
	else
		gliding = false
	end
	if jetting or gliding then
		local v = root.AssemblyLinearVelocity
		local move = humanoid.MoveDirection
		local speed = if jetting then JET_SPEED else GLIDE_SPEED
		local way = move * speed
		if gliding and move.Magnitude < 0.1 then
			local look = root.CFrame.LookVector
			way = Vector3.new(look.X, 0, look.Z) * speed * 0.55
		end
		local ease = math.min(1, dt * 3)
		local y = if jetting
			then v.Y + (JET - v.Y) * math.min(1, dt * 4)
			else math.max(v.Y, GLIDE_FALL)
		root.AssemblyLinearVelocity =
			Vector3.new(v.X + (way.X - v.X) * ease, y, v.Z + (way.Z - v.Z) * ease)
	end
end

-- Whether jump is held, on any device: Roblox's own controls write it to
-- the Humanoid each frame, and this reads it straight after them.
local function readJump()
	local _, humanoid = body()
	local held = humanoid ~= nil and humanoid.Jump
	if held and not jumpHeld then
		jumpFresh = true
	end
	jumpHeld = held
end

---------------------------------------------------------------------------
-- Things that move
---------------------------------------------------------------------------
type Moving = { drawn: World.Drawn, home: number, far: number }
local moving: { Moving } = {}
local sincePick = math.huge
local rung: { [World.Drawn]: number } = {} -- bells swinging, since when

local lights: { Moving } = {}

local function nearer(a: Moving, b: Moving): boolean
	return a.far < b.far
end

-- What moves and what lights up: the nearest of each.
local function pickMoving(from: Vector3)
	table.clear(moving)
	table.clear(lights)
	for _, site in World.sites do
		if site.folder then
			for _, homes in site.things do
				for home in homes do
					local drawn = site.drawn[home]
					if drawn and (drawn.movers or drawn.light) then
						local far = (drawn.foot.Position - from).Magnitude
						local entry = { drawn = drawn, home = home, far = far }
						if drawn.movers and far < ANIMATE then
							table.insert(moving, entry)
						end
						if drawn.light then
							table.insert(lights, entry)
						end
					end
				end
			end
		end
	end
	if #moving > MOVE_MOST then
		table.sort(moving, nearer)
		for i = #moving, MOVE_MOST + 1, -1 do
			moving[i] = nil
		end
	end
	World.litFrom = from
	World.lit = math.huge
	if #lights > LIGHTS then
		table.sort(lights, nearer)
		World.lit = lights[LIGHTS].far
	end
	for i, entry in lights do
		local light = entry.drawn.light
		if light and light.Enabled ~= (i <= LIGHTS) then
			light.Enabled = i <= LIGHTS
		end
	end
end

local parts: { BasePart } = {}
local frames: { CFrame } = {}
local tones: { [number]: Color3 } = {}
for i, hex in Models.TONES do
	tones[i] = Color3.fromHex(hex)
end

local function animate(t: number)
	table.clear(parts)
	table.clear(frames)
	local beat = math.floor(t * 2)
	for _, entry in moving do
		local drawn, home = entry.drawn, entry.home
		local foot = drawn.foot
		for _, mover in drawn.movers or {} do
			local role, base = mover.role, mover.base
			local to: CFrame? = nil
			if role == "spin" or role == "show" then
				to = foot * CFrame.Angles(0, t * 1.3, 0) * foot:ToObjectSpace(base)
			elseif role == "bob" then
				to = base + Vector3.new(0, 0.22 * math.sin(t * 2 + home + mover.nth), 0)
			elseif role == "blade" then
				to = foot * CFrame.Angles(0, t * 14, 0) * foot:ToObjectSpace(base)
			elseif role == "flame" then
				to = base
					+ Vector3.new(
						0.05 * math.sin(t * 7 + home + mover.nth * 2),
						0.1 * math.sin(t * 9 + home * 3 + mover.nth),
						0.05 * math.cos(t * 6 + mover.nth)
					)
			elseif role == "jet" or role == "fall" then
				to = base + Vector3.new(0, 0.12 * math.sin(t * 9 + mover.nth * 1.7), 0)
			elseif role == "roll" then
				-- the slats are a stud apart: each slides to where the next was
				to = base + foot.LookVector * ((t * 3) % 1 - 0.5)
			elseif role == "sun" then
				to = base * CFrame.Angles(0, t * 0.4, 0)
			elseif role == "planet" then
				local hub = foot * CFrame.new(0, 6, 0)
				to = hub
					* CFrame.Angles(0, t * (1.4 - mover.nth % 3 * 0.35), 0)
					* hub:ToObjectSpace(base)
			elseif role == "ring" then
				local since = rung[drawn]
				if since then
					local age = t - since
					local swing = 0.5 * math.sin(age * 9) * math.max(0, 1 - age / 1.8)
					local hub = foot * CFrame.new(0, 3.75, 0)
					to = hub * CFrame.Angles(swing, 0, 0) * hub:ToObjectSpace(base)
					if age > 1.8 then
						rung[drawn] = nil
					end
				end
			elseif role == "chase" then
				mover.part.Transparency = 0.65 * ((mover.nth // 2 * 0.33 + t * 1.6) % 1)
			elseif role == "disco" then
				mover.part.Color = tones[(beat * 3 + mover.nth * 5 + home) % #tones + 1]
			end
			if to then
				table.insert(parts, mover.part)
				table.insert(frames, to)
			end
		end
	end
	if #parts > 0 then
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

---------------------------------------------------------------------------
-- Beams: a beacon's is seen from every plot, drawn or not
---------------------------------------------------------------------------
local beams: { [string]: BasePart } = {}
-- plots whose beacons changed, by slot (one lever may switch many)
local dirtyBeams: { [number]: boolean } = {}

local function beamsOf(slot: number)
	local site = World.sites[slot]
	local want: { [string]: boolean } = {}
	if site then
		for home in World.things(site, "@beacon") do
			local cell = site.plot.cells[home]
			if cell and cell.on then
				local key = `{site.slot}:{home}`
				want[key] = true
				local beam = beams[key]
				if not beam then
					local made = Instance.new("Part")
					made.Name = "Beam"
					made.Shape = Enum.PartType.Cylinder
					made.Material = Enum.Material.Neon
					made.Transparency = 0.6
					made.Anchored = true
					made.CanCollide = false
					made.CanQuery = false
					made.CanTouch = false
					made.CastShadow = false
					made.Size = Vector3.new(500, 1.3, 1.3)
					made.CFrame = CFrame.new(
						site.centre + Plot.offset(home) + Vector3.new(0, 250, 0)
					) * CFrame.Angles(0, 0, math.pi / 2)
					made.Parent = folder
					beams[key] = made
					beam = made
				end
				if beam then
					beam.Color = Color3.fromHex(
						if cell.paint then Models.paintColor(cell.paint) else "#9FE8F5"
					)
				end
			end
		end
	end
	for key, beam in beams do
		if string.match(key, "^%d+") == tostring(slot) and not want[key] then
			beams[key] = nil
			beam:Destroy()
		end
	end
end

---------------------------------------------------------------------------
-- Pokes: bells, notes, cannons, fireworks
---------------------------------------------------------------------------
-- semitones up from the lowest note: a major scale
local SCALE = { 0, 2, 4, 5, 7, 9, 11, 12 }

local function dot(at: Vector3, size: number, color: Color3): Part
	local part = Instance.new("Part")
	part.Shape = Enum.PartType.Ball
	part.Size = Vector3.one * size
	part.Position = at
	part.Color = color
	part.Material = Enum.Material.Neon
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Parent = folder
	return part
end

local rockets = 0

-- A rocket up from the box, then a ball of sparks falling.
local function firework(site: World.Site, home: number, cell: Plot.Cell)
	local from = site.centre + Plot.offset(home) + Vector3.new(0, 2, 0)
	local camera = Workspace.CurrentCamera
	if
		rockets >= ROCKETS
		or not camera
		or (camera.CFrame.Position - from).Magnitude > ROCKET_SEEN
	then
		return
	end
	rockets += 1
	local random = Random.new()
	local color = if cell.paint
		then Color3.fromHex(Models.paintColor(cell.paint))
		else tones[random:NextInteger(1, #tones)]
	local top = from
		+ Vector3.new(random:NextNumber(-8, 8), random:NextNumber(70, 95), random:NextNumber(-8, 8))
	playAt("whoosh", from, 1.5, 0.8)
	task.spawn(function()
		local rocket = dot(from, 0.9, Color3.fromHex("#FFE9B0"))
		local clock = 0
		while clock < 1 do
			clock += task.wait()
			rocket.Position = from:Lerp(top, 1 - (1 - math.min(clock, 1)) ^ 2)
		end
		rocket:Destroy()
		playAt("thump", top, 1.1, 1)
		playAt("perfect", top, 1.4, 0.5)
		local sparks: { { part: Part, way: Vector3 } } = {}
		for i = 1, 34 do
			-- evenly over a ball
			local y = 1 - 2 * (i - 0.5) / 34
			local ring, angle = math.sqrt(1 - y * y), i * 2.39996
			local way = Vector3.new(math.cos(angle) * ring, y, math.sin(angle) * ring)
			local tint = if i % 3 == 0 then Color3.fromHex("#FFF3DC") else color
			table.insert(sparks, { part = dot(top, 1.1, tint), way = way * 26 })
		end
		clock = 0
		while clock < 1.7 do
			clock += task.wait()
			local out = 1 - math.exp(-clock * 2.4)
			for _, spark in sparks do
				spark.part.Position = top + spark.way * out - Vector3.new(0, 7 * clock * clock, 0)
				spark.part.Transparency = math.clamp((clock - 0.8) / 0.9, 0, 1)
			end
		end
		for _, spark in sparks do
			spark.part:Destroy()
		end
		rockets -= 1
	end)
end

local function poked(site: World.Site, home: number)
	local cell = site.plot.cells[home]
	if not cell then
		return
	end
	local at = site.centre + Plot.offset(home)
	if cell.id == "@note" then
		playAt("perfect", at, 0.7 * 2 ^ (SCALE[cell.var % #SCALE + 1] / 12), 1.4, true)
	elseif cell.id == "@bell" then
		playAt("bell", at, 0.9, 1.2)
		local drawn = site.drawn[home]
		if drawn then
			rung[drawn] = Workspace:GetServerTimeNow()
		end
	elseif cell.id == "@cannon" then
		playAt("thump", at, 0.55, 1.3)
		playAt("hitStone", at, 0.6, 0.6)
	elseif cell.id == "@firework" then
		firework(site, home, cell)
	end
end

local function onPoke(slot: unknown, list: unknown)
	local site = if type(slot) == "number" then World.sites[slot] else nil
	if not site or type(list) ~= "table" or State.place ~= "plot" then
		return
	end
	local values = list :: { number }
	for i = 1, #values - 1, 2 do
		local home, wires = values[i], values[i + 1]
		if wires > 0 then
			task.delay(wires * WIRE_SECONDS, poked, site, home)
		else
			poked(site, home)
		end
	end
end

---------------------------------------------------------------------------
-- Jukeboxes: the nearest one playing, louder as you come near
---------------------------------------------------------------------------
local song: { sound: Sound, home: number, slot: number, track: number }? = nil
-- one song for each turn of the box after "off"
local SONGS = { 7, 11, 1, 14, 5 }

local function stopSong()
	if song then
		song.sound.Parent:Destroy()
		song = nil
		Music.duck(false)
	end
end

local function tendSong(from: Vector3)
	local best: { site: World.Site, home: number, var: number }? = nil
	local bestFar = SONG_HEARD
	for _, site in World.sites do
		for home in World.things(site, "@jukebox") do
			local cell = site.plot.cells[home]
			local far = (site.centre + Plot.offset(home) - from).Magnitude
			if cell and cell.var > 0 and far < bestFar then
				best, bestFar = { site = site, home = home, var = cell.var }, far
			end
		end
	end
	if not best then
		stopSong()
		return
	end
	local track = SONGS[(best.var - 1) % #SONGS + 1]
	if song and song.home == best.home and song.slot == best.site.slot and song.track == track then
		return
	end
	stopSong()
	local at = Instance.new("Part")
	at.Name = "Song"
	at.Size = Vector3.one
	at.Transparency = 1
	at.Anchored = true
	at.CanCollide = false
	at.CanQuery = false
	at.CanTouch = false
	at.Position = best.site.centre + Plot.offset(best.home)
	local sound = Instance.new("Sound")
	sound.SoundId = `rbxassetid://{Playlist.TRACKS[track].id}`
	sound.Looped = true
	sound.Volume = 0.55
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = 24
	sound.RollOffMaxDistance = SONG_HEARD + 10
	sound.Parent = at
	at.Parent = folder
	sound:Play()
	song = { sound = sound, home = best.home, slot = best.site.slot, track = track }
	Music.duck(true)
end

---------------------------------------------------------------------------
-- What people wear
---------------------------------------------------------------------------
type Worn = { id: string, model: Model, flames: { BasePart } }
local worn: { [Player]: Worn } = {}
-- from the middle of the upper body
local FITS: { [string]: CFrame } = {
	["@glider"] = CFrame.new(0, -0.4, 0.3),
	["@jetpack"] = CFrame.new(0, -1.5, 1),
}

local function strip(player: Player)
	local was = worn[player]
	if was then
		was.model:Destroy()
		worn[player] = nil
	end
end

local function dress(player: Player)
	local id = player:GetAttribute("Wears")
	local want = if State.place == "plot"
			and player:GetAttribute("Where") == "plot"
			and type(id) == "string"
			and FITS[id] ~= nil
		then id
		else nil
	local was = worn[player]
	if was and was.id == want then
		return
	end
	strip(player)
	if not want then
		return
	end
	local model = Models.build(want)
	local flames: { BasePart } = {}
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			if part:GetAttribute("Role") == "engine" then
				table.insert(flames, part)
			end
		end
	end
	model.WorldPivot = CFrame.identity
	model.Parent = folder
	worn[player] = { id = want, model = model, flames = flames }
end

local function poseWorn()
	for player, piece in worn do
		local character = player.Character
		local torso = character
			and (character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso"))
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if torso and torso:IsA("BasePart") and root and root:IsA("BasePart") then
			local cf = torso.CFrame * FITS[piece.id]
			if piece.id == "@glider" then
				-- the wings open in the air and hang down your back on foot
				local open = if player == localPlayer
					then gliding
					else math.abs(root.AssemblyLinearVelocity.Y) > 4
				if not open then
					cf = torso.CFrame * CFrame.new(0, 1.6, 0.2) * CFrame.Angles(math.rad(100), 0, 0)
				end
			end
			piece.model:PivotTo(cf)
			local thrust = if player == localPlayer
				then jetting
				else root.AssemblyLinearVelocity.Y > 5
			for _, flame in piece.flames do
				flame.Transparency = if thrust then 0 else 1
			end
		end
	end
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
local sinceSlow = 0
local wasOut = false

-- A Gravity Core on the plot you are over lightens you (each client pulls
-- its own body, so nobody else feels it).
local pull = Workspace.Gravity
local light: Humanoid? = nil
local jumpWas = 0
local function setLight(humanoid: Humanoid?)
	if light == humanoid then
		return
	end
	local was = light
	if was and was.Parent then
		was.JumpHeight = jumpWas
	end
	light = humanoid
	if humanoid then
		jumpWas = humanoid.JumpHeight
		humanoid.JumpHeight = jumpWas * LEAP
	end
	Workspace.Gravity = if humanoid then pull * LIGHT else pull
end

local function tendGravity()
	local root, humanoid = body()
	local site = if root then World.siteNear(root.Position) else nil
	if site and humanoid then
		for home in World.things(site, "@gravity") do
			local cell = site.plot.cells[home]
			if cell and cell.on then
				setLight(humanoid)
				return
			end
		end
	end
	setLight(nil)
end

local function leave()
	stopSong()
	setLight(nil)
	setLift(false, false)
	standing = nil
	gliding, jetting = false, false
	boostUntil = 0
	table.clear(moving)
	table.clear(lights)
	table.clear(rung)
	for player in worn do
		strip(player)
	end
	local _, humanoid = body()
	if humanoid then
		humanoid.WalkSpeed = WALK
	end
end

-- Each physics step while on the field (Controllers.Sandbox).
function Works.step(dt: number)
	wasOut = true
	onFoot(dt)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local from = camera.CFrame.Position
	for slot in dirtyBeams do
		dirtyBeams[slot] = nil
		beamsOf(slot)
	end
	sincePick += dt
	if sincePick > 0.4 then
		sincePick = 0
		pickMoving(from)
		tendGravity()
	end
	sinceSlow += dt
	if sinceSlow > 0.5 then
		sinceSlow = 0
		tendSong(from)
		for _, player in Players:GetPlayers() do
			dress(player)
		end
	end
	animate(Workspace:GetServerTimeNow())
end

function Works.stop()
	if wasOut then
		wasOut = false
		leave()
	end
end

function Works.init()
	folder = Instance.new("Folder")
	folder.Name = "SandboxWorks"
	folder.Parent = Workspace
	World.Changed:Connect(function(site)
		dirtyBeams[site.slot] = true
		sincePick = math.huge
	end)
	World.Edited:Connect(function(site, home)
		dirtyBeams[site.slot] = true
		local cell = site.plot.cells[home]
		if cell == nil or Items.isItem(cell.id) then
			sincePick = math.huge
		end
	end)
	Net.event("PlotPoke").OnClientEvent:Connect(onPoke)
	Players.PlayerRemoving:Connect(strip)
	RunService:BindToRenderStep("SandboxJump", Enum.RenderPriority.Input.Value + 1, function()
		if State.place == "plot" then
			readJump()
		end
	end)
	RunService:BindToRenderStep("SandboxWorn", Enum.RenderPriority.Character.Value + 1, function()
		if next(worn) then
			poseWorn()
		end
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if
			not processed
			and State.building()
			and (input.KeyCode == Enum.KeyCode.C or input.KeyCode == Enum.KeyCode.DPadDown)
		then
			Works.ride(-1)
		end
	end)
end

return Works
