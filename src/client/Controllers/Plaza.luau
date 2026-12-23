--!strict
-- Out in the plaza (Server.Systems.Plaza): turns the server's "Where"
-- attribute into State.place; while in the plaza, the air is the bench's: the
-- same lilac haze, thick enough that the mountains fade before their tops,
-- the same soft blur on what's far (pushed out past where you walk), the
-- same bloom and grade, and motes and haze drifting round you; the camera
-- can't pull back far enough to see over the mountains; the touch
-- thumbstick is back; the water's streaks, flow lines and foam slide; only
-- your own stall's door prompt shows, and it takes you back in; and
-- everyone walking the plaza carries their equipped hammer slung across
-- their back.

local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Client = script.Parent.Parent
local State = require(Client.State)
local Actions = require(Client.Actions)
local HammerModel = require(Client.HammerModel)
local LiveLook = require(Client.LiveLook)

local Plaza = {}

-- The carried hammer: drawn small, head up behind the right shoulder and
-- the grip down by the left hip, flat against the back. In the torso's
-- space (right +X, up +Y, back +Z), the hammer's head runs along
-- SLING's X, out of the back along its Y and down the handle along its Z.
local CARRY_SIZE = 0.5
local SLING = CFrame.fromMatrix(Vector3.zero, Vector3.new(0.866, -0.5, 0), Vector3.new(0, 0, 1))
local CHECK_EVERY = 0.25 -- seconds between looking for hammers to add, swap or drop
local FIRST_PERSON = 1.6 -- studs from the camera to the head: hide your own hammer

-- Outside: the bench's air (default.project.json's Lighting, which the bench
-- uses as set), denser, so the mountains fade into it; and its far blur.
local AIR: { [string]: any } = {
	Density = 0.36,
	Offset = 0.12,
	Haze = 1.6,
	Glare = 0.35,
	Color = Color3.new(0.8, 0.72, 0.86),
	Decay = Color3.new(0.55, 0.5, 0.8),
}
local BLUR: { [string]: any } = {
	FocusDistance = 28,
	InFocusRadius = 40,
	FarIntensity = 0.35,
	NearIntensity = 0,
}
local MAX_ZOOM = 40 -- studs: never far enough back to see over the mountains
local WATER_TAG = "PlazaWater" -- textures the server put on the water (Server.Systems.Plaza)
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local SPARKLE = "rbxasset://textures/particles/sparkles_main.dds"
local AIR_BOX = Vector3.new(70, 18, 70) -- where the motes and haze fill round you
local AIR_EVERY = 0.5 -- seconds between moving their box to you

type Carried = {
	built: HammerModel.Built,
	template: string,
	depth: number, -- how far it reaches toward the back, from its head centre
	hidden: boolean,
}

local localPlayer = Players.LocalPlayer
local carried: { [Player]: Carried } = {}
local folder: Folder
local sinceCheck = 0
-- what the outside air changed, to put back
local saved: { [Instance]: { [string]: any } } = {}
local savedZoom: number? = nil
local airPart: BasePart? = nil
local sinceAir = 0
local flowing: { Texture } = {}

local function inPlaza(player: Player): boolean
	return player:GetAttribute("Where") == "plaza"
end

---------------------------------------------------------------------------
-- Inside or out
---------------------------------------------------------------------------
-- Sets an instance's properties, remembering what they were (once).
local function set(inst: Instance?, values: { [string]: any })
	if not inst then
		return
	end
	local before = saved[inst] or {}
	saved[inst] = before
	local props = inst :: any
	for key, value in values do
		if before[key] == nil then
			before[key] = props[key]
		end
		props[key] = value
	end
end

local function restore()
	for inst, values in saved do
		local props = inst :: any
		for key, value in values do
			props[key] = value
		end
	end
	table.clear(saved)
end

-- Motes catching the light and slow lilac haze, filling a box round you
-- (left where they are when the box moves on: they're in the world).
local function buildAir()
	local part = Instance.new("Part")
	part.Name = "PlazaAir"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 1
	part.Size = AIR_BOX
	part.Parent = folder
	local motes = Instance.new("ParticleEmitter")
	motes.Name = "Motes"
	motes.Texture = SPARKLE
	motes.Color = ColorSequence.new(Color3.fromHex("#FFE2B8"), Color3.fromHex("#FFF4DA"))
	motes.LightEmission = 0.5
	motes.LightInfluence = 0
	motes.Size = NumberSequence.new(0.1)
	motes.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.3, 0.65),
		NumberSequenceKeypoint.new(0.7, 0.65),
		NumberSequenceKeypoint.new(1, 1),
	})
	motes.Lifetime = NumberRange.new(7, 11)
	motes.Rate = 14
	motes.Speed = NumberRange.new(0.15, 0.5)
	motes.SpreadAngle = Vector2.new(180, 180)
	motes.Acceleration = Vector3.new(0.05, 0.02, -0.04)
	motes.Drag = 0.1
	motes.Shape = Enum.ParticleEmitterShape.Box
	motes.Parent = part
	local haze = Instance.new("ParticleEmitter")
	haze.Name = "Haze"
	haze.Texture = SMOKE
	haze.Color = ColorSequence.new(Color3.fromHex("#D9C6E8"))
	haze.LightInfluence = 0.4
	haze.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 12),
		NumberSequenceKeypoint.new(1, 20),
	})
	haze.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.4, 0.88),
		NumberSequenceKeypoint.new(1, 1),
	})
	haze.Lifetime = NumberRange.new(12, 18)
	haze.Rate = 1.2
	haze.Speed = NumberRange.new(0.3, 0.7)
	haze.SpreadAngle = Vector2.new(180, 20)
	haze.Rotation = NumberRange.new(0, 360)
	haze.RotSpeed = NumberRange.new(-4, 4)
	haze.Shape = Enum.ParticleEmitterShape.Box
	haze.Parent = part
	airPart = part
end

local function setAir(on: boolean)
	local part = airPart
	if not part then
		return
	end
	for _, emitter in part:GetChildren() do
		if emitter:IsA("ParticleEmitter") then
			emitter.Enabled = on
			if not on then
				emitter:Clear()
			end
		end
	end
end

local function onPlaceChanged(place: State.Place)
	local plaza = place == "plaza"
	local dof = Lighting:FindFirstChildOfClass("DepthOfFieldEffect")
	if plaza then
		set(Lighting:FindFirstChildOfClass("Atmosphere"), AIR)
		set(dof, BLUR)
		savedZoom = savedZoom or localPlayer.CameraMaxZoomDistance
		localPlayer.CameraMaxZoomDistance = math.min(localPlayer.CameraMaxZoomDistance, MAX_ZOOM)
	else
		restore()
		if savedZoom then
			localPlayer.CameraMaxZoomDistance = savedZoom
			savedZoom = nil
		end
	end
	if dof then
		dof.Enabled = place ~= "plot" -- you look far across the plots
	end
	setAir(plaza)
	sinceAir = AIR_EVERY
	-- the bench needs no thumbstick or jump button; anywhere else does
	pcall(function()
		GuiService.TouchControlsEnabled = place ~= "bench"
	end)
end

---------------------------------------------------------------------------
-- Water
---------------------------------------------------------------------------
local function watchWater()
	local function add(inst: Instance)
		if inst:IsA("Texture") then
			table.insert(flowing, inst)
		end
	end
	for _, inst in CollectionService:GetTagged(WATER_TAG) do
		add(inst)
	end
	CollectionService:GetInstanceAddedSignal(WATER_TAG):Connect(add)
	CollectionService:GetInstanceRemovedSignal(WATER_TAG):Connect(function(inst: Instance)
		local i = table.find(flowing, inst :: any)
		if i then
			table.remove(flowing, i)
		end
	end)
end

-- Each texture slides on at its own pace, wrapping round its tile, from
-- where its lines start ("Phase": the ring's boxes each start where the last
-- one's lines ended).
local function slideWater()
	local t = os.clock()
	for _, texture in flowing do
		local slide = texture:GetAttribute("Slide")
		local drift = texture:GetAttribute("Drift")
		local phase = texture:GetAttribute("Phase")
		if typeof(slide) == "number" and slide ~= 0 then
			local from = if typeof(phase) == "number" then phase else 0
			texture.OffsetStudsV = (from + t * slide) % texture.StudsPerTileV
		end
		if typeof(drift) == "number" and drift ~= 0 then
			texture.OffsetStudsU = (t * drift) % texture.StudsPerTileU
		end
	end
end

---------------------------------------------------------------------------
-- Door prompts
---------------------------------------------------------------------------
local function isMine(prompt: ProximityPrompt): boolean
	local door = prompt.Parent
	return door ~= nil and door:GetAttribute("Station") == localPlayer:GetAttribute("Station")
end

local function showPrompts(plaza: Instance)
	for _, inst in plaza:GetDescendants() do
		if inst:IsA("ProximityPrompt") then
			inst.Enabled = isMine(inst)
		end
	end
end

local function watchPrompts()
	local plaza = Workspace:WaitForChild("Plaza", 60)
	if not plaza then
		return
	end
	showPrompts(plaza)
	localPlayer:GetAttributeChangedSignal("Station"):Connect(function()
		showPrompts(plaza)
	end)
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		if prompt:IsDescendantOf(plaza) and isMine(prompt) then
			Actions.goHome()
		end
	end)
end

---------------------------------------------------------------------------
-- Carried hammers
---------------------------------------------------------------------------
-- The hammer on a player's bench (the one they have equipped).
local function templateOf(player: Player): string?
	local name = player:GetAttribute("Station")
	local stations = Workspace:FindFirstChild("Stations")
	local station = if stations and typeof(name) == "string"
		then stations:FindFirstChild(name)
		else nil
	local template = if station then station:GetAttribute("HammerTemplate") else nil
	return if typeof(template) == "string" then template else nil
end

-- How far the hammer reaches along its -Y (toward the back it lies on).
local function depthOf(built: HammerModel.Built): number
	local deepest = 0.15
	for i, part in built.parts do
		if part.Transparency < 0.95 then
			local cf = built.offsets[i]
			local h = part.Size / 2
			local reach = math.abs(cf.RightVector.Y) * h.X
				+ math.abs(cf.UpVector.Y) * h.Y
				+ math.abs(cf.LookVector.Y) * h.Z
			deepest = math.max(deepest, reach - cf.Position.Y)
		end
	end
	return deepest
end

local function drop(player: Player)
	local c = carried[player]
	if c then
		c.built.model:Destroy()
		carried[player] = nil
	end
end

local function refresh(player: Player)
	local template = if inPlaza(player) then templateOf(player) else nil
	local c = carried[player]
	if c and c.template == template then
		return
	end
	drop(player)
	if not template then
		return
	end
	local built = HammerModel.build(template, CARRY_SIZE, true)
	for _, part in built.parts do
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Massless = true
	end
	built.model.Name = `Carried{player.UserId}`
	built.model.Parent = folder
	carried[player] = { built = built, template = template, depth = depthOf(built), hidden = false }
end

local function setHidden(c: Carried, hidden: boolean)
	if c.hidden == hidden then
		return
	end
	c.hidden = hidden
	local modifier = if hidden then 1 else 0
	for _, part in c.built.parts do
		part.LocalTransparencyModifier = modifier
		LiveLook.hide(part, modifier)
	end
end

local function poseAll()
	local t = os.clock()
	local camera = Workspace.CurrentCamera
	for player, c in carried do
		local character = player.Character
		local torso = if character
			then character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
			else nil
		if torso and torso:IsA("BasePart") then
			local s = torso.Size
			local at = torso.CFrame
				* CFrame.new(s.X * 0.3, s.Y * 0.5 + 0.35, s.Z * 0.5 + c.depth + 0.05)
				* SLING
			HammerModel.pose(c.built, at, t)
			if player == localPlayer and camera then
				setHidden(c, (camera.CFrame.Position - at.Position).Magnitude < FIRST_PERSON)
			end
		end
	end
end

local function onHeartbeat(dt: number)
	if State.place == "plaza" then
		slideWater()
		sinceAir += dt
		local camera = Workspace.CurrentCamera
		if sinceAir >= AIR_EVERY and airPart and camera then
			sinceAir = 0
			airPart.CFrame = CFrame.new(camera.CFrame.Position)
		end
	end
	sinceCheck += dt
	if sinceCheck < CHECK_EVERY then
		return
	end
	sinceCheck = 0
	for _, player in Players:GetPlayers() do
		refresh(player)
	end
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
function Plaza.init()
	folder = Instance.new("Folder")
	folder.Name = "CarriedHammers"
	folder.Parent = Workspace
	buildAir()
	State.PlaceChanged:Connect(onPlaceChanged)
	localPlayer:GetAttributeChangedSignal("Where"):Connect(function()
		-- a respawn always starts at the bench
		State.setPlace(Actions.where())
	end)
	Players.PlayerRemoving:Connect(drop)
end

function Plaza.start()
	State.setPlace(Actions.where())
	onPlaceChanged(State.place)
	if not Config.PLAZA_ENABLED then
		return
	end
	task.spawn(watchPrompts)
	watchWater()
	RunService.Heartbeat:Connect(onHeartbeat)
	-- after the characters have moved, before the frame is drawn
	RunService:BindToRenderStep("CarryHammers", Enum.RenderPriority.Character.Value + 1, poseAll)
end

return Plaza
