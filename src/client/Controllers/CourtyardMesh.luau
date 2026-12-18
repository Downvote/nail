--!strict
-- The courtyard round your own bench, as real 3D meshes.
--
-- The smithy, the hall, the yard and the gate are built whole in 3D
-- (tools/courtyard) and textured from one atlas cut from the stylized
-- texture sheet. They were uploaded as ordinary MeshParts
-- (Shared.CourtyardAsset), which the server loads into
-- ReplicatedStorage.CourtyardModel (Server.Systems.CourtyardAsset). This
-- clones that model round your own bench once its meshes and texture have
-- loaded, and then hides that bay's server-built stand-in scenery (its
-- "Courtyard" model) and puts out its lamps on this client. If the model
-- never comes or anything in it doesn't load, the stand-in stays.
--
-- How it is lit is the model's Light attribute (Config.COURTYARD_LIGHT,
-- Server.Systems.CourtyardAsset):
--
-- "future": the meshes carry no light of their own, and the place's own
-- light (Technology Future: the sun and its shadows, the sky, the
-- Atmosphere) lights them like everything else. The forge and the eight
-- lanterns are real lights at the strength the scene gives them, every
-- one casting shadows (hangLights), the forge's wavering.
--
-- "baked": the courtyard's light (sky, sun, lamps, forge) is baked into
-- its corner colours, fitted to the painted reference
-- (tools/courtyard/bake.py), and divided by an exposure so it fits in a
-- colour. While it shows, the scene's own light goes even so it adds
-- nothing of its own: no sun, no sky light, the same ambient everywhere,
-- and that exposure put back. The bench, the plank, the hammer and you
-- stand in that same even light, about as bright as the painting has
-- them. The lanterns and the forge give real light over their bake, a
-- little dimmer. The brighter exposure also brightens whatever glows by
-- itself; the painted backdrop is dimmed to match. All of it is put back
-- when the courtyard goes, and the scene's own light comes back while
-- you're out in the plaza (State.outside).
--
-- Either way a warm key light over the bench (in place of the bench's fill
-- and rim lights) gives the plank, the hammer and you their shape.
--
-- At low graphics the lamps and the key light dim by Lighting's LampScale
-- (Client.Controllers.LowGraphics): Roblox then lights them the coarse way,
-- which reaches much further and brighter.

local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local CourtyardAsset = require(ReplicatedStorage.Shared.CourtyardAsset)
local State = require(script.Parent.Parent.State)
local LowGraphics = require(script.Parent.LowGraphics)

local CourtyardMesh = {}

local localPlayer = Players.LocalPlayer
local shown: Model? = nil
local hidden: { [Instance]: boolean } = {}
local token = 0
-- the refresh whose courtyard is in place, or kept out for good (the
-- stand-in showing): the loading screen waits for it
local builtFor = -1
-- what the even light changed, to put back
local savedLighting: { [string]: any } = {}
local dimmed: { [SurfaceGui]: number } = {}
-- whether the courtyard showing is lit live (its Light attribute)
local live = false

local MODEL_NAME = "CourtyardModel"
local ERROR_ATTRIBUTE = "CourtyardModelError"
-- After this long waiting for the server to load the model, say so (and
-- keep waiting: the server always ends with the model or an error).
local MODEL_WAIT = 60

-- how much brighter the scene is drawn: the exposure the baked colours
-- were divided by (in stops)
local STOPS = math.log(CourtyardAsset.light.exposure, 2)
-- The key light over the bench: up in front and to the left, as the
-- painting lights the plank, and warm as its sun. It reaches little past
-- the bench, so the baked floor round it stays as baked.
local KEY_FROM = Vector3.new(-4, 7.5, 8) -- from the nail point
local KEY_COLOR = Color3.fromHex("#FFE2B8")
local KEY_BRIGHTNESS = 1
local KEY_RANGE = 16
local KEY_ANGLE = 50
-- the bench's own lights (Server.Systems.Stations), put out while the key
-- light is on
local BENCH_LIGHTS = { "FillLight", "RimLight" }
-- The courtyard's lanterns and forge give real light
-- (Shared.CourtyardAsset.lights), so they light the courtyard (live), you,
-- the bench and anything that moves past them. Over a bake, at this share
-- of the brightness the bake was made with: the even light draws them a
-- stop brighter, and the walls round them already carry their bake.
local LAMP_GAIN = 0.75
-- The forge's fire: its light wavers by about this share, slowly with a
-- quicker flutter on top.
local FORGE_FLICKER = 0.2
local flicker: RBXScriptConnection? = nil
-- the lamps and key light hung, each with its brightness before
-- LowGraphics' dimming
local lamps: { [Light]: number } = {}
local lampScale = 1

-- Hangs `light` at `brightness`, dimmed as low graphics ask.
local function lamp(light: Light, brightness: number)
	lamps[light] = brightness
	light.Brightness = brightness * lampScale
end

local function dimLamps()
	lampScale = LowGraphics.lampScale()
	for light, brightness in lamps do
		light.Brightness = brightness * lampScale
	end
end

-- Lighting's properties by name
local lighting = Lighting :: any

local function evenLight()
	if next(savedLighting) then
		return -- already on
	end
	local even: { [string]: any } = {
		Brightness = 0,
		Ambient = Color3.new(1, 1, 1),
		OutdoorAmbient = Color3.new(1, 1, 1),
		EnvironmentDiffuseScale = 0,
		-- reflections keep the brightness they had
		EnvironmentSpecularScale = Lighting.EnvironmentSpecularScale
			/ CourtyardAsset.light.exposure,
		ExposureCompensation = Lighting.ExposureCompensation + STOPS,
	}
	for key, value in even do
		savedLighting[key] = lighting[key]
		lighting[key] = value
	end
	-- the slabs and hammers on the bench dim to match (Client.Controllers.BenchTone)
	Lighting:SetAttribute("BenchGain", Config.BENCH_TONE.gain)
end

-- Lighting as the project sets it (for the plaza, and when the courtyard goes).
local function plainLight()
	for key, value in savedLighting do
		lighting[key] = value
	end
	table.clear(savedLighting)
	Lighting:SetAttribute("BenchGain", nil)
end

local function restoreLighting()
	plainLight()
	for gui, brightness in dimmed do
		gui.Brightness = brightness
	end
	table.clear(dimmed)
end

local function clear()
	restoreLighting()
	live = false
	if flicker then
		flicker:Disconnect()
		flicker = nil
	end
	table.clear(lamps)
	for inst in hidden do
		if inst:IsA("BasePart") or inst:IsA("Decal") then
			inst.LocalTransparencyModifier = 0
		elseif inst:IsA("SurfaceGui") or inst:IsA("Light") then
			inst.Enabled = true
		end
	end
	table.clear(hidden)
	if shown then
		shown:Destroy()
		shown = nil
	end
end

-- Hides the stand-in scenery on this client only (the mesh has its lamps
-- baked into it); its collisions stay.
local function hideStandIn(station: Instance)
	local standIn = station:FindFirstChild("Courtyard")
	if not standIn then
		return
	end
	for _, inst in standIn:GetDescendants() do
		if inst:IsA("BasePart") or inst:IsA("Decal") then
			inst.LocalTransparencyModifier = 1
			hidden[inst] = true
		elseif (inst:IsA("SurfaceGui") or inst:IsA("Light")) and inst.Enabled then
			inst.Enabled = false
			hidden[inst] = true
		end
	end
end

-- The bench's lights give way to the key light, hung in the courtyard
-- model (so it goes with it), and the painted backdrop is dimmed by the
-- exposure it is brightened by.
local function lightBench(station: Instance, model: Model, nail: BasePart)
	for _, name in BENCH_LIGHTS do
		local holder = station:FindFirstChild(name)
		if holder then
			for _, light in holder:GetDescendants() do
				if light:IsA("Light") and light.Enabled then
					light.Enabled = false
					hidden[light] = true
				end
			end
		end
	end
	local key = Instance.new("Part")
	key.Name = "BenchKey"
	key.Size = Vector3.new(0.2, 0.2, 0.2)
	key.Transparency = 1
	key.Anchored = true
	key.CanCollide = false
	key.CanQuery = false
	key.CanTouch = false
	key.CastShadow = false
	key.CFrame = CFrame.lookAt(nail.Position + KEY_FROM, nail.Position)
	local spot = Instance.new("SpotLight")
	spot.Face = Enum.NormalId.Front
	spot.Color = KEY_COLOR
	lamp(spot, KEY_BRIGHTNESS)
	spot.Range = KEY_RANGE
	spot.Angle = KEY_ANGLE
	spot.Shadows = true
	spot.Parent = key
	key.Parent = model
	local sheet = station:FindFirstChild("Backdrop")
	local painting = if sheet then sheet:FindFirstChild("Painting") else nil
	if not live and painting and painting:IsA("SurfaceGui") then
		dimmed[painting] = painting.Brightness
		painting.Brightness /= CourtyardAsset.light.exposure
	end
end

-- A PointLight at each lantern and at the forge, hung in the courtyard
-- model (so they go with it). Lit live, they are the courtyard's only
-- lamplight: full strength, and each casts shadows (a lantern's glass is
-- fire-and-glass, which casts none, so its light gets out). Over a bake
-- only the forge's casts shadows, the lanterns' being baked in.
local function hangLights(model: Model, origin: Vector3)
	local forges: { PointLight } = {}
	local forgeBrightness = 0
	for _, spec in CourtyardAsset.lights do
		local holder = Instance.new("Part")
		holder.Name = if spec.kind == "forge" then "ForgeLight" else "LanternLight"
		holder.Size = Vector3.new(0.2, 0.2, 0.2)
		holder.Transparency = 1
		holder.Anchored = true
		holder.CanCollide = false
		holder.CanQuery = false
		holder.CanTouch = false
		holder.CastShadow = false
		holder.Position = origin + spec.position
		local light = Instance.new("PointLight")
		local brightness = spec.brightness * (if live then 1 else LAMP_GAIN)
		light.Color = spec.color
		lamp(light, brightness)
		light.Range = spec.range
		light.Shadows = live or spec.kind == "forge"
		light.Parent = holder
		holder.Parent = model
		if spec.kind == "forge" then
			table.insert(forges, light)
			forgeBrightness = brightness
		end
	end
	if #forges == 0 then
		return
	end
	flicker = RunService.Heartbeat:Connect(function()
		local t = os.clock()
		local wave = math.noise(t * 1.3, 0.37) + 0.5 * math.noise(t * 6.1, 4.71)
		local brightness = forgeBrightness * lampScale * (1 + FORGE_FLICKER * wave)
		for _, light in forges do
			light.Brightness = brightness
		end
	end)
end

-- In Studio, a failure also shows on screen for a while: the output
-- window is easy to miss, and the usual cause is which account the place
-- belongs to.
local function notice(reason: string)
	if not RunService:IsStudio() then
		return
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "CourtyardMeshNotice"
	gui.DisplayOrder = 100
	gui.ResetOnSpawn = false
	local label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Position = UDim2.new(0.5, 0, 0, 8)
	label.Size = UDim2.new(0.6, 0, 0, 0)
	label.AutomaticSize = Enum.AutomaticSize.Y
	label.BackgroundColor3 = Color3.fromRGB(60, 20, 20)
	label.BackgroundTransparency = 0.15
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextWrapped = true
	label.TextSize = 16
	label.Font = Enum.Font.GothamMedium
	label.Text = "Studio only: the courtyard meshes didn't load, so the part-built courtyard is showing. "
		.. `Roblox only loads asset {CourtyardAsset.assetId} for its owner's experiences: `
		.. "publish the place under the account that uploaded it, or play while signed in as it.\n"
		.. reason
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 8)
	pad.PaddingBottom = UDim.new(0, 8)
	pad.PaddingLeft = UDim.new(0, 10)
	pad.PaddingRight = UDim.new(0, 10)
	pad.Parent = label
	label.Parent = gui
	gui.Parent = localPlayer:WaitForChild("PlayerGui")
	task.delay(30, function()
		gui:Destroy()
	end)
end

-- The server's copy of the model, or why there is none. Gives up early
-- (with neither) once this player's bench changes.
local function source(mine: number): (Model?, string?)
	local slow = os.clock() + MODEL_WAIT
	while mine == token do
		local model = ReplicatedStorage:FindFirstChild(MODEL_NAME)
		if model and model:IsA("Model") then
			return model, nil
		end
		local err = ReplicatedStorage:GetAttribute(ERROR_ATTRIBUTE)
		if typeof(err) == "string" then
			return nil, `the server couldn't load it: {err}`
		end
		if os.clock() > slow then
			warn(`[CourtyardMesh] still waiting for the server to load the courtyard`)
			slow = math.huge
		end
		task.wait(0.5)
	end
	return nil, nil
end

local function fail(reason: string)
	warn(`[CourtyardMesh] kept the stand-in scenery: {reason}`)
	notice(reason)
end

local function build(station: Instance, mine: number): boolean
	local nail = station:WaitForChild("NailPoint", 30)
	if not nail or not nail:IsA("BasePart") or mine ~= token then
		return false
	end
	local model, why = source(mine)
	if mine ~= token then
		return false
	elseif not model then
		fail(why or "no model")
		return false
	end
	-- every mesh and the texture load before any is shown (an asset still in
	-- moderation loads as nothing)
	local failed: { string } = {}
	local ok, err = pcall(function()
		ContentProvider:PreloadAsync(
			{ model },
			function(content: string, status: Enum.AssetFetchStatus)
				if status ~= Enum.AssetFetchStatus.Success then
					table.insert(failed, `{content} ({status.Name})`)
				end
			end
		)
	end)
	if mine ~= token then
		return false
	end
	if not ok then
		fail(`loading its meshes failed: {err}`)
		return false
	elseif #failed > 0 then
		fail(
			`these didn't load (an image still in moderation fails too): {table.concat(failed, ", ")}`
		)
		return false
	end
	-- the parts sit round the world origin as if it were the bench's
	debug.profilebegin("CourtyardMesh.place")
	local copy = model:Clone()
	copy.Name = "CourtyardMesh"
	copy.WorldPivot = CFrame.identity
	copy:PivotTo(CFrame.new(nail.Position - CourtyardAsset.NAIL))
	copy.Parent = Workspace
	debug.profileend()
	shown = copy
	live = copy:GetAttribute("Light") == "future"
	hideStandIn(station)
	lightBench(station, copy, nail)
	hangLights(copy, nail.Position - CourtyardAsset.NAIL)
	if not State.outside and not live then
		evenLight()
	end
	print(`[CourtyardMesh] showing the courtyard round {station.Name}`)
	return true
end

local function refresh()
	token += 1
	local mine = token
	clear()
	local name = localPlayer:GetAttribute("Station")
	if typeof(name) ~= "string" then
		return
	end
	task.spawn(function()
		local stations = Workspace:WaitForChild("Stations", 30)
		local station = if stations then stations:WaitForChild(name, 30) else nil
		if station and mine == token then
			build(station, mine)
		end
		if mine == token then
			builtFor = mine
		end
	end)
end

-- Whether the courtyard round your bench has been put in place (or the
-- stand-in kept for good). The loading screen waits for it, and then for
-- the first frames that draw it (Client.Controllers.Loader).
function CourtyardMesh.settled(): boolean
	return token > 0 and builtFor == token
end

function CourtyardMesh.start()
	localPlayer:GetAttributeChangedSignal("Station"):Connect(refresh)
	Lighting:GetAttributeChangedSignal(LowGraphics.LAMP_ATTRIBUTE):Connect(dimLamps)
	dimLamps()
	-- the plaza is lit by the plain sky; the bench gets its even light back
	State.OutsideChanged:Connect(function(outside: boolean)
		if outside then
			plainLight()
		elseif shown and not live then
			evenLight()
		end
	end)
	refresh()
end

return CourtyardMesh
