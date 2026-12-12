--!strict
-- The plaza outside the workshops (Shared.PlazaLayout): built once at
-- startup, far behind the benches, from parts, which the meshes
-- Server.Systems.PlazaAsset loads then cover (a part a mesh covers carries
-- a "Cover" attribute, "env" or "prop", and goes invisible once that loads;
-- players still walk on it). A player at their bench may go out
-- ("Travel" "plaza"): their character is let loose in front of their own
-- stall (or at the top of the steps, past the stalls) and walks freely.
-- "Travel" "bench" puts them back on their bench step. The player's
-- "Where" attribute ("bench" or "plaza") says where they are; a run or
-- training can only start from the bench (Server.Systems.Runs, Training).
-- Each stall's name board shows its bench's owner, and its door prompt
-- takes that owner back in (the client asks with "Travel"). The water
-- wears textures (Shared.PlazaAsset.water) tagged "PlazaWater" with how
-- fast each slides ("Slide" down, "Drift" across, studs a second), which
-- the client slides (Client.Controllers.Plaza); spray and mist rise where
-- each fall lands.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)
local PlazaAsset = require(Shared.PlazaAsset)
local PlazaLayout = require(Shared.PlazaLayout)
local RateLimit = require(script.Parent.Parent.Util.RateLimit)
local Stations = require(script.Parent.Stations)
local Runs = require(script.Parent.Runs)
local Training = require(script.Parent.Training)

local Plaza = {}

local ORIGIN = CFrame.new(PlazaLayout.ORIGIN)
local SIGN_PIXELS = 40 -- per stud, on the name boards
local SPARKLE = "rbxasset://textures/particles/sparkles_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local CREAM = Color3.fromHex("#F6EAD6")
local INK = Color3.fromHex("#2A1B14")

local layout = PlazaLayout.build()
local signs: { [number]: TextLabel } = {}

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
local function material(name: string): Enum.Material
	local ok, value = pcall(function()
		return (Enum.Material :: any)[name]
	end)
	return if ok and typeof(value) == "EnumItem"
		then value :: Enum.Material
		else Enum.Material.SmoothPlastic
end

-- The owner's name board: a little figure and the name, cream on the
-- dark wood.
local function nameBoard(part: BasePart, index: number)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "NameBoard"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = SIGN_PIXELS
	gui.LightInfluence = 0.4
	gui.MaxDistance = 220
	local w, h = part.Size.X * SIGN_PIXELS, part.Size.Y * SIGN_PIXELS
	local head = Instance.new("Frame")
	head.Name = "Head"
	head.BackgroundColor3 = CREAM
	head.BorderSizePixel = 0
	head.Size = UDim2.fromOffset(h * 0.3, h * 0.3)
	head.Position = UDim2.fromOffset(h * 0.38, h * 0.14)
	local headCorner = Instance.new("UICorner")
	headCorner.CornerRadius = UDim.new(0.5, 0)
	headCorner.Parent = head
	head.Parent = gui
	local body = Instance.new("Frame")
	body.Name = "Body"
	body.BackgroundColor3 = CREAM
	body.BorderSizePixel = 0
	body.Size = UDim2.fromOffset(h * 0.54, h * 0.3)
	body.Position = UDim2.fromOffset(h * 0.26, h * 0.5)
	local bodyCorner = Instance.new("UICorner")
	bodyCorner.CornerRadius = UDim.new(0.5, 0)
	bodyCorner.Parent = body
	body.Parent = gui
	local label = Instance.new("TextLabel")
	label.Name = "Owner"
	label.BackgroundTransparency = 1
	label.Position = UDim2.fromOffset(h * 0.95, h * 0.1)
	label.Size = UDim2.fromOffset(w - h * 1.1, h * 0.8)
	label.FontFace = Font.new("rbxasset://fonts/families/FredokaOne.json")
	label.TextScaled = true
	label.TextColor3 = CREAM
	label.TextStrokeColor3 = INK
	label.TextStrokeTransparency = 0.4
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Text = "Free workshop"
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = math.floor(h * 0.55)
	limit.Parent = label
	label.Parent = gui
	gui.Parent = part
	signs[index] = label
end

-- The door prompt: only the stall's owner sees it (the client hides the
-- others); it asks to go back in.
local function doorPrompt(part: BasePart, index: number)
	part.Name = "Door"
	part:SetAttribute("Station", `Station{index}`)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Enter"
	prompt.ActionText = "Go in"
	prompt.ObjectText = "Your workshop"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = part
end

-- Slow sparks off a forge's embers (they face the camera, as particles do).
local function embers(part: BasePart)
	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "Sparks"
	sparks.Color = ColorSequence.new(Color3.fromHex("#FFC46A"), Color3.fromHex("#FF6A1E"))
	sparks.LightEmission = 1
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.18),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparks.Transparency = NumberSequence.new(0.1, 1)
	sparks.Lifetime = NumberRange.new(0.8, 1.6)
	sparks.Rate = 6
	sparks.Speed = NumberRange.new(1.5, 3)
	sparks.SpreadAngle = Vector2.new(25, 25)
	sparks.Acceleration = Vector3.new(0, 1, 0)
	sparks.EmissionDirection = Enum.NormalId.Top
	sparks.Parent = part
end

-- The water's look: white on clear textures over the plain blue parts, which
-- the client slides along (Client.Controllers.Plaza, by the "Slide" and
-- "Drift" attributes, studs a second along V and U, on every Texture tagged
-- WATER_TAG): long streaks down each fall's face, flow lines along each
-- run's top, foam on the pools where falls land and faint flow lines on the
-- still ones.
local WATER_TAG = "PlazaWater"
local FACES: { [string]: Enum.NormalId } = {
	["0,0,1"] = Enum.NormalId.Back,
	["0,0,-1"] = Enum.NormalId.Front,
	["1,0,0"] = Enum.NormalId.Right,
	["-1,0,0"] = Enum.NormalId.Left,
}

local function faceOf(flow: Vector3): Enum.NormalId
	local key = `{math.round(flow.X)},{math.round(flow.Y)},{math.round(flow.Z)}`
	return FACES[key] or Enum.NormalId.Back
end

local function waterTexture(
	part: BasePart,
	image: string,
	face: Enum.NormalId,
	tile: Vector2,
	transparency: number,
	slide: number,
	drift: number,
	phase: number?
)
	local texture = Instance.new("Texture")
	texture.Name = "Flow"
	texture.Texture = image
	texture.Face = face
	texture.StudsPerTileU = tile.X
	texture.StudsPerTileV = tile.Y
	texture.Transparency = transparency
	texture:SetAttribute("Slide", slide)
	texture:SetAttribute("Drift", drift)
	if phase then
		texture:SetAttribute("Phase", phase)
	end
	texture:AddTag(WATER_TAG)
	texture.Parent = part
end

-- A texture's offset growing slides it toward its top (seen in Studio: the
-- falls ran upward), so a fall's streaks slide at a negative pace. A
-- stream's part is turned so its Front face looks up and its top runs
-- downstream (Shared.PlazaLayout), so its lines slide at a positive one. A
-- run made of many boxes (the ring's) gives each its own tile and where its
-- lines start (`phase`, "Phase"), so they run on from box to box.
local function water(part: BasePart, kind: string, flow: Vector3?, tile: number?, phase: number?)
	local images = PlazaAsset.water
	if kind == "fall" then
		local face = faceOf(flow or Vector3.zAxis)
		waterTexture(part, images.fall, face, Vector2.new(6, 12), 0.05, -9, 0)
		-- a second, slower layer, offset, so the streaks never march in step
		waterTexture(part, images.fall, face, Vector2.new(9, 18), 0.45, -5, 0)
	elseif kind == "run" then
		local size = tile or 6
		waterTexture(
			part,
			images.run,
			Enum.NormalId.Front,
			Vector2.new(size, size),
			0.15,
			4,
			0,
			phase
		)
	elseif kind == "foam" then
		waterTexture(part, images.foam, Enum.NormalId.Top, Vector2.new(5, 5), 0.05, 0.6, 0.3)
		waterTexture(part, images.foam, Enum.NormalId.Top, Vector2.new(8, 8), 0.4, -0.4, -0.2)
	else
		waterTexture(part, images.run, Enum.NormalId.Top, Vector2.new(10, 10), 0.7, 0.5, 0.2)
	end
end

-- Where a fall lands: white spray thrown up and falling back across its
-- width, and a slow mist rising (round soft puffs, facing the camera as
-- particles do).
local function splash(part: BasePart)
	local width = part.Size.X
	local spray = Instance.new("ParticleEmitter")
	spray.Name = "Spray"
	spray.Texture = SMOKE
	spray.Color = ColorSequence.new(Color3.fromHex("#FFFFFF"), Color3.fromHex("#E4F5FF"))
	spray.LightEmission = 0.25
	spray.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.2),
		NumberSequenceKeypoint.new(1, 3.2),
	})
	spray.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.3),
		NumberSequenceKeypoint.new(0.6, 0.55),
		NumberSequenceKeypoint.new(1, 1),
	})
	spray.Lifetime = NumberRange.new(0.7, 1.4)
	spray.Rate = 4 + 2.5 * width
	spray.Speed = NumberRange.new(3, 6)
	spray.SpreadAngle = Vector2.new(30, 30)
	spray.Acceleration = Vector3.new(0, -7, 0)
	spray.Drag = 0.8
	spray.EmissionDirection = Enum.NormalId.Top
	spray.Shape = Enum.ParticleEmitterShape.Box
	spray.Rotation = NumberRange.new(0, 360)
	spray.RotSpeed = NumberRange.new(-40, 40)
	spray.Parent = part
	local mist = Instance.new("ParticleEmitter")
	mist.Name = "Mist"
	mist.Texture = SMOKE
	mist.Color = ColorSequence.new(Color3.fromHex("#F4FAFF"))
	mist.LightInfluence = 0.6
	mist.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 3),
		NumberSequenceKeypoint.new(1, 8),
	})
	mist.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.25, 0.75),
		NumberSequenceKeypoint.new(1, 1),
	})
	mist.Lifetime = NumberRange.new(2.5, 4)
	mist.Rate = 1 + 0.4 * width
	mist.Speed = NumberRange.new(0.8, 1.6)
	mist.SpreadAngle = Vector2.new(50, 50)
	mist.Acceleration = Vector3.new(0, 0.3, 0)
	mist.EmissionDirection = Enum.NormalId.Top
	mist.Shape = Enum.ParticleEmitterShape.Box
	mist.Rotation = NumberRange.new(0, 360)
	mist.RotSpeed = NumberRange.new(-10, 10)
	mist.Parent = part
end

-- Golden twinkles round the statue's head (they face the camera, as
-- particles do).
local function sparkles(part: BasePart)
	local twinkles = Instance.new("ParticleEmitter")
	twinkles.Name = "Twinkles"
	twinkles.Texture = SPARKLE
	twinkles.Color = ColorSequence.new(Color3.fromHex("#FFF1C2"), Color3.fromHex("#FFC444"))
	twinkles.LightEmission = 1
	twinkles.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.35, 0.8),
		NumberSequenceKeypoint.new(1, 0),
	})
	twinkles.Lifetime = NumberRange.new(0.9, 1.6)
	twinkles.Rate = 4
	twinkles.Speed = NumberRange.new(0.2, 0.6)
	twinkles.SpreadAngle = Vector2.new(180, 180)
	twinkles.Rotation = NumberRange.new(0, 360)
	twinkles.RotSpeed = NumberRange.new(-30, 30)
	twinkles.Parent = part
end

local function make(piece: PlazaLayout.Piece): BasePart
	local part: BasePart
	if piece.shape == "wedge" then
		part = Instance.new("WedgePart")
	else
		local p = Instance.new("Part")
		if piece.shape == "ball" then
			p.Shape = Enum.PartType.Ball
		elseif piece.shape == "cylinder" then
			p.Shape = Enum.PartType.Cylinder
		end
		part = p
	end
	local look = PlazaLayout.LOOKS[piece.look]
	local mat = material(look.material)
	part.Name = piece.name
	part.Anchored = true
	part.Size = piece.size
	part.CFrame = ORIGIN * piece.cf
	part.Material = mat
	part.Color = Color3.fromHex(look.color)
	part.Transparency = if piece.hidden then 1 else look.transparency or 0
	part.Reflectance = look.reflectance or 0
	part.CanCollide = piece.solid
	part.CanQuery = piece.solid or piece.hidden
	part.CanTouch = false
	part.CastShadow = not piece.small and not piece.hidden and mat ~= Enum.Material.Neon
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	if piece.cover then
		part:SetAttribute("Cover", piece.cover)
	end
	local light = piece.light
	if light then
		local point = Instance.new("PointLight")
		point.Range = light.range
		point.Brightness = light.brightness
		point.Color = Color3.fromHex(light.color)
		point.Shadows = false
		point.Parent = part
	end
	return part
end

local function build()
	local plaza = Instance.new("Model")
	plaza.Name = "Plaza"
	local groups: { [string]: Model } = {}
	for _, piece in layout.pieces do
		local group = groups[piece.group]
		if not group then
			group = Instance.new("Model")
			group.Name = piece.group
			group.Parent = plaza
			groups[piece.group] = group
		end
		local part = make(piece)
		local tag = piece.tag
		if tag then
			local kind, index = string.match(tag, "^(%a+):(%d+)$")
			if kind == "sign" then
				nameBoard(part, tonumber(index) :: number)
			elseif kind == "door" then
				doorPrompt(part, tonumber(index) :: number)
			elseif tag == "embers" then
				embers(part)
			elseif tag == "splash" then
				splash(part)
			elseif piece.group == "Water" then
				water(part, tag, piece.flow, piece.tile, piece.phase)
			elseif tag == "sparkles" then
				sparkles(part)
			end
		end
		part.Parent = group
	end
	plaza.Parent = Workspace
end

---------------------------------------------------------------------------
-- Name boards
---------------------------------------------------------------------------
local function showOwner(index: number, station: Instance)
	local label = signs[index]
	if not label then
		return
	end
	local owner = station:GetAttribute("Owner")
	local player = if typeof(owner) == "number" and owner ~= 0
		then Players:GetPlayerByUserId(owner)
		else nil
	label.Text = if player then player.DisplayName else "Free workshop"
end

local function watchOwners()
	local stations = Workspace:WaitForChild("Stations", 30)
	if not stations then
		return
	end
	for index = 1, PlazaLayout.STALLS do
		local station = stations:WaitForChild(`Station{index}`, 30)
		if station then
			station:GetAttributeChangedSignal("Owner"):Connect(function()
				showOwner(index, station)
			end)
			showOwner(index, station)
		end
	end
end

---------------------------------------------------------------------------
-- Travel
---------------------------------------------------------------------------
-- Where a player comes out: in front of their stall, or at the top of the
-- steps if their bench has none.
local function arrival(player: Player): CFrame
	local station = Stations.get(player)
	local index = if station then PlazaLayout.stallOf(station.Name) else nil
	local stall = if index then layout.stalls[index] else nil
	return ORIGIN * (if stall then stall.arrive else layout.entrance)
end

local function goOut(player: Player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if
		not character
		or not root
		or not root:IsA("BasePart")
		or not humanoid
		or humanoid.Health <= 0
	then
		return
	end
	local height = if humanoid.RigType == Enum.HumanoidRigType.R6
		then 3
		else humanoid.HipHeight + root.Size.Y / 2
	character:PivotTo(arrival(player) + Vector3.new(0, height + 0.1, 0))
	root.AssemblyLinearVelocity = Vector3.zero
	root.Anchored = false
	player:SetAttribute("Where", "plaza")
end

local function onTravel(player: Player, to: unknown)
	if not RateLimit.allow(player, "Travel", 1, 3) then
		return
	end
	if to == "plaza" then
		if player:GetAttribute("Where") == "plaza" then
			return
		end
		if Runs.isActive(player) or Training.isTraining(player) then
			Net.event("Notice"):FireClient(player, "Finish at your bench first!")
			return
		end
		goOut(player)
	elseif to == "bench" and player:GetAttribute("Where") == "plaza" then
		Stations.placeAtBench(player)
	end
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
function Plaza.init()
	build()
	Net.event("Travel").OnServerEvent:Connect(onTravel)
end

function Plaza.start()
	watchOwners()
end

return Plaza
