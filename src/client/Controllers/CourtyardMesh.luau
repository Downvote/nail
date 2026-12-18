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
-- "futureBaked" (low graphics, Config.COURTYARD_LOW_BAKE): the look of
-- "future" at the highest graphics baked into a copy's corner colours
-- (tools/courtyard/future.py, Shared.CourtyardAsset.future), shown in the
-- same even light as "baked", brighter by that copy's exposure. Lower
-- graphics draw no shadows and light lamps the coarse way, so the live
-- light can't look like the highest graphics there; this does. Its lamps'
-- and forge's light is baked in too, so none are hung. The looks on the
-- bench dim to the light the sun and sky give the paving round it
-- (Lighting's BenchScale, Client.Controllers.BenchTone), and the key light
-- is drawn at its strength under the live light. This client shows it
-- when Client.Controllers.LowGraphics says so (below Config.LOW_GRAPHICS
-- .none with the slider set by hand, and on Automatic),
-- and the live one if that copy can't be loaded (in Studio it says why on
-- screen). Moving the slider across puts the other copy up: the one
-- showing stays until the other has loaded, so the stand-in never shows in
-- between. In Studio it warns when the sun isn't where the copy was baked
-- for, and a line at the bottom left says how the courtyard is lit
-- (Config.STUDIO_LIGHT_STATUS).
--
-- Either way a warm key light over the bench (in place of the bench's fill
-- and rim lights) gives the plank, the hammer and you their shape.
--
-- At low graphics the lamps and the key light dim by Lighting's LampScale
-- (Client.Controllers.LowGraphics): Roblox then lights them the coarse way,
-- which reaches much further and brighter. There they cast no shadows and
-- the forge doesn't waver (LowGraphics.lightShadows): drawn the coarse
-- way, a shadow jumps in blocks a few studs across with every sway of the
-- hammer, and a wavering lamp re-lights its blocks every frame.

local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local CourtyardAsset = require(ReplicatedStorage.Shared.CourtyardAsset)
local State = require(script.Parent.Parent.State)
local BenchTone = require(script.Parent.BenchTone)
local StudioCount = require(script.Parent.Parent.StudioCount)
local MotionLog = require(script.Parent.Parent.MotionLog)
local LowGraphics = require(script.Parent.LowGraphics)
local BakeRules = require(ReplicatedStorage.Shared.Logic.LowGraphics)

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
-- how the courtyard showing is lit (its Light attribute: "future",
-- "baked", "futureBaked"; "" with none showing), and whether that is live
local look = ""
local live = false
-- the copy with the highest graphics' light baked in failed to load here:
-- the live copy shows from then on (bakedWhy says why)
local bakedBroken = false
local bakedWhy = ""
-- while a courtyard is being loaded to replace the one showing (or none):
-- whether it is the copy with the highest graphics' light baked in
local loadingBaked: boolean? = nil

local MODEL_NAME = "CourtyardModel"
local ERROR_ATTRIBUTE = "CourtyardModelError"
-- the copy with the highest graphics' light baked in (Server.Systems.CourtyardAsset)
local BAKED_NAME = "CourtyardBakedModel"
local BAKED_ERROR = "CourtyardBakedModelError"
-- how far (degrees) the sun may be from where that copy was baked for
-- before Studio says so
local SUN_SLACK = 5
-- After this long waiting for the server to load the model, say so (and
-- keep waiting: the server always ends with the model or an error).
local MODEL_WAIT = 60

-- How much brighter the scene is drawn: the exposure the showing copy's
-- colours were divided by.
local function exposure(): number
	return if look == "futureBaked"
		then CourtyardAsset.future.exposure
		else CourtyardAsset.light.exposure
end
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
-- LowGraphics' dimming, and those that cast shadows where Roblox draws
-- them finely
local lamps: { [Light]: number } = {}
local shadowed: { [Light]: boolean } = {}
local lampScale = 1
-- whether Roblox draws lamps' shadows finely here (LowGraphics.lightShadows)
local fine = true

-- Hangs `light` at `brightness`, dimmed as low graphics ask, casting
-- shadows if `shadows` and they are drawn finely.
local function lamp(light: Light, brightness: number, shadows: boolean)
	lamps[light] = brightness
	shadowed[light] = shadows
	light.Brightness = brightness * lampScale
	light.Shadows = shadows and fine
end

local function dimLamps()
	lampScale = LowGraphics.lampScale()
	fine = LowGraphics.lightShadows()
	for light, brightness in lamps do
		light.Brightness = brightness * lampScale
		light.Shadows = shadowed[light] == true and fine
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
		EnvironmentSpecularScale = Lighting.EnvironmentSpecularScale / exposure(),
		ExposureCompensation = Lighting.ExposureCompensation + math.log(exposure(), 2),
	}
	for key, value in even do
		savedLighting[key] = lighting[key]
		lighting[key] = value
	end
	Lighting:SetAttribute(LowGraphics.EVEN_ATTRIBUTE, true)
	-- the slabs and hammers on the bench dim to match (Client.Controllers.BenchTone)
	if look == "futureBaked" then
		Lighting:SetAttribute(
			BenchTone.SCALE_ATTRIBUTE,
			math.clamp(BakeRules.benchLight(CourtyardAsset.future.bench) / exposure(), 0, 1)
		)
	else
		Lighting:SetAttribute(BenchTone.GAIN_ATTRIBUTE, Config.BENCH_TONE.gain)
	end
end

-- Lighting as the project sets it (for the plaza, and when the courtyard goes).
local function plainLight()
	for key, value in savedLighting do
		lighting[key] = value
	end
	table.clear(savedLighting)
	Lighting:SetAttribute(BenchTone.GAIN_ATTRIBUTE, nil)
	Lighting:SetAttribute(BenchTone.SCALE_ATTRIBUTE, nil)
	Lighting:SetAttribute(LowGraphics.EVEN_ATTRIBUTE, nil)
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
	look = ""
	live = false
	if flicker then
		flicker:Disconnect()
		flicker = nil
	end
	table.clear(lamps)
	table.clear(shadowed)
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
	-- over the Future bake, at its live strength once the exposure is put back
	lamp(spot, KEY_BRIGHTNESS / (if look == "futureBaked" then exposure() else 1), true)
	spot.Range = KEY_RANGE
	spot.Angle = KEY_ANGLE
	spot.Parent = key
	key.Parent = model
	local sheet = station:FindFirstChild("Backdrop")
	local painting = if sheet then sheet:FindFirstChild("Painting") else nil
	if not live and painting and painting:IsA("SurfaceGui") then
		dimmed[painting] = painting.Brightness
		painting.Brightness /= exposure()
	end
end

-- A PointLight at each lantern and at the forge, hung in the courtyard
-- model (so they go with it). Lit live, they are the courtyard's only
-- lamplight: full strength, and each casts shadows (a lantern's glass is
-- fire-and-glass, which casts none, so its light gets out). Over a bake
-- only the forge's casts shadows, the lanterns' being baked in. At low
-- graphics none does (dimLamps).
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
		lamp(light, brightness, live or spec.kind == "forge")
		light.Range = spec.range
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
		if not fine then
			return -- steady at low graphics (dimLamps set it)
		end
		local t = os.clock()
		local wave = math.noise(t * 1.3, 0.37) + 0.5 * math.noise(t * 6.1, 4.71)
		local brightness = forgeBrightness * lampScale * (1 + FORGE_FLICKER * wave)
		for _, light in forges do
			light.Brightness = brightness
		end
	end)
end

-- the notices on screen in Studio, one under another
local noticeList: Frame? = nil

-- In Studio, shows `text` on screen for a while: the output window is
-- easy to miss.
local function onScreen(text: string)
	if not RunService:IsStudio() then
		return
	end
	local list = noticeList
	if not list or not list.Parent then
		local gui = Instance.new("ScreenGui")
		gui.Name = "CourtyardMeshNotice"
		gui.DisplayOrder = 100
		gui.ResetOnSpawn = false
		local frame = Instance.new("Frame")
		frame.AnchorPoint = Vector2.new(0.5, 0)
		frame.Position = UDim2.new(0.5, 0, 0, 8)
		frame.Size = UDim2.new(0.6, 0, 0, 0)
		frame.AutomaticSize = Enum.AutomaticSize.Y
		frame.BackgroundTransparency = 1
		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 6)
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Parent = frame
		frame.Parent = gui
		gui.Parent = localPlayer:WaitForChild("PlayerGui")
		noticeList = frame
		list = frame
	end
	assert(list)
	local label = Instance.new("TextLabel")
	label.LayoutOrder = #list:GetChildren()
	label.Size = UDim2.new(1, 0, 0, 0)
	label.AutomaticSize = Enum.AutomaticSize.Y
	label.BackgroundColor3 = Color3.fromRGB(60, 20, 20)
	label.BackgroundTransparency = 0.15
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextWrapped = true
	label.TextSize = 16
	label.Font = Enum.Font.GothamMedium
	label.Text = text
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 8)
	pad.PaddingBottom = UDim.new(0, 8)
	pad.PaddingLeft = UDim.new(0, 10)
	pad.PaddingRight = UDim.new(0, 10)
	pad.Parent = label
	label.Parent = list
	task.delay(30, function()
		label:Destroy()
	end)
end

-- A failure to load, on screen in Studio: the usual cause is which account
-- the place belongs to.
local function notice(reason: string)
	onScreen(
		"Studio only: the courtyard meshes didn't load, so the part-built courtyard is showing. "
			.. `Roblox only loads asset {CourtyardAsset.assetId} for its owner's experiences: `
			.. "publish the place under the account that uploaded it, or play while signed in as it.\n"
			.. reason
	)
end

-- In Studio, a line at the bottom left saying how the courtyard is lit
-- now (Config.STUDIO_LIGHT_STATUS): a screenshot then says which case it is.
local statusLabel: TextLabel? = nil
local function statusText(): string
	local copy = if look == "futureBaked"
		then "baked look"
		elseif look == "future" then "live light"
		elseif look == "baked" then "painted bake"
		else "part-built stand-in"
	if loadingBaked ~= nil then
		copy ..= `, loading the {if loadingBaked then "baked" else "live"} copy`
	end
	local serverError = ReplicatedStorage:GetAttribute(BAKED_ERROR)
	if bakedBroken then
		copy ..= ` (the baked copy didn't load: {bakedWhy})`
	elseif type(serverError) == "string" then
		copy ..= ` (the server couldn't load the baked copy: {serverError})`
	end
	local level = LowGraphics.level()
	local graphics = if level <= 0 then "Automatic" else `{level} (set by hand)`
	local scale = Lighting:GetAttribute(BenchTone.SCALE_ATTRIBUTE)
	local gain = Lighting:GetAttribute(BenchTone.GAIN_ATTRIBUTE)
	local bench = if type(scale) == "number"
		then string.format("dimmed x%.2f", scale)
		elseif type(gain) == "number" then string.format("gain %.2f", gain)
		else "not dimmed"
	return string.format(
		"Studio · courtyard: %s · graphics: %s · bench looks %s (%d looks) · lamps x%.2f\n"
			.. "since joining: %s\n"
			.. "in view: %s",
		copy,
		graphics,
		bench,
		BenchTone.count(),
		LowGraphics.lampScale(),
		StudioCount.text({ "lighting", "hammer", "courtyard" }),
		-- what moved across the view or came into it (Client.Controllers.StudioWatch)
		MotionLog.text(os.clock())
	)
end

local function showStatus()
	local label = statusLabel
	if not label or not label.Parent then
		local gui = Instance.new("ScreenGui")
		gui.Name = "CourtyardStatus"
		gui.DisplayOrder = 100
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true
		local made = Instance.new("TextLabel")
		made.AnchorPoint = Vector2.new(0, 1)
		made.Position = UDim2.new(0, 6, 1, -6)
		made.Size = UDim2.new(0.7, 0, 0, 0)
		made.AutomaticSize = Enum.AutomaticSize.Y
		made.BackgroundColor3 = Color3.new(0, 0, 0)
		made.BackgroundTransparency = 0.35
		made.TextColor3 = Color3.new(1, 1, 1)
		made.TextXAlignment = Enum.TextXAlignment.Left
		made.TextWrapped = true
		made.TextSize = 13
		made.Font = Enum.Font.GothamMedium
		local pad = Instance.new("UIPadding")
		pad.PaddingTop = UDim.new(0, 3)
		pad.PaddingBottom = UDim.new(0, 3)
		pad.PaddingLeft = UDim.new(0, 6)
		pad.PaddingRight = UDim.new(0, 6)
		pad.Parent = made
		made.Parent = gui
		gui.Parent = localPlayer:WaitForChild("PlayerGui")
		statusLabel = made
		label = made
	end
	assert(label)
	label.Text = statusText()
end

-- Whether the server loads the copy with the highest graphics' light baked
-- in (Server.Systems.CourtyardAsset asks the same).
local function bakeOffered(): boolean
	return BakeRules.bakeOffered()
end

-- Whether this client shows that copy: offered, wanted at this graphics
-- level, and not failed to load, on the server or here.
local function wantBaked(): boolean
	return bakeOffered()
		and LowGraphics.bakedLook()
		and ReplicatedStorage:GetAttribute(BAKED_ERROR) == nil
		and not bakedBroken
end

-- In Studio, says so if the sun isn't where the baked copy has it (the
-- place's ClockTime or GeographicLatitude changed, or Roblox puts the sun
-- elsewhere than tools/courtyard/future.py reckons), with the direction to
-- bake it again for.
local function checkSun()
	if not RunService:IsStudio() or not bakeOffered() then
		return
	end
	local now = Lighting:GetSunDirection()
	local baked = CourtyardAsset.future.sun
	local angle = math.deg(math.acos(math.clamp(now.Unit:Dot(baked.Unit), -1, 1)))
	if angle <= SUN_SLACK then
		return
	end
	local text = `the sun is {math.floor(angle + 0.5)} degrees from where the low-graphics courtyard has it. `
		.. "Bake it again with python3 tools/courtyard/future.py WORKDIR future.fbx --sun "
		.. string.format("%.4f,%.4f,%.4f", now.X, now.Y, now.Z)
		.. " and upload it (tools/courtyard/upload.py --future)."
	warn(`[CourtyardMesh] {text}`)
	onScreen(`Studio only: {text}`)
end

-- The copy this client shows (its name in ReplicatedStorage, and the
-- attribute set there if it fails to load): the Loader fetches its meshes.
function CourtyardMesh.wanted(): (string, string)
	if wantBaked() then
		return BAKED_NAME, BAKED_ERROR
	end
	return MODEL_NAME, ERROR_ATTRIBUTE
end

-- The server's copy of the model this client shows, or why there is none.
-- Gives up early (with neither) once this player's bench changes.
local function source(mine: number): (Model?, string?)
	local slow = os.clock() + MODEL_WAIT
	while mine == token do
		local name, errorAttribute = CourtyardMesh.wanted()
		local model = ReplicatedStorage:FindFirstChild(name)
		if model and model:IsA("Model") then
			return model, nil
		end
		local err = ReplicatedStorage:GetAttribute(errorAttribute)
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

-- No courtyard shows: the stand-in scenery comes back, and Studio says why.
local function fail(reason: string)
	clear()
	warn(`[CourtyardMesh] kept the stand-in scenery: {reason}`)
	notice(reason)
end

-- Why the copy with the highest graphics' light baked in isn't the one
-- showing although this graphics level wants it, or nil.
local function bakedMissing(): string?
	if look == "futureBaked" or not bakeOffered() or not LowGraphics.bakedLook() then
		return nil
	end
	if bakedBroken then
		return bakedWhy
	end
	local err = ReplicatedStorage:GetAttribute(BAKED_ERROR)
	return if typeof(err) == "string" then `the server couldn't load it: {err}` else nil
end

local refresh: () -> ()

-- Puts up the courtyard this client wants round `station`. The one showing
-- (if any) stays until this one has loaded.
local function build(station: Instance, mine: number): boolean
	local nail = station:WaitForChild("NailPoint", 30)
	if mine ~= token then
		return false
	elseif not nail or not nail:IsA("BasePart") then
		clear()
		warn(`[CourtyardMesh] kept the stand-in scenery: {station.Name} has no NailPoint`)
		return false
	end
	local model, why = source(mine)
	if mine ~= token then
		return false
	elseif not model then
		fail(why or "no model")
		return false
	end
	StudioCount.bump("courtyard", model.Name) -- Studio's status line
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
	if not ok or #failed > 0 then
		local why = if not ok
			then `loading its meshes failed: {err}`
			else `these didn't load (an image still in moderation fails too): {table.concat(
				failed,
				", "
			)}`
		if model.Name == BAKED_NAME then
			-- the live copy may still load: show that for good instead (and
			-- say why once it shows)
			bakedBroken = true
			bakedWhy = why
			refresh()
		else
			fail(why)
		end
		return false
	end
	-- the courtyard showing goes only now, in the same frame as this one
	-- comes, so the stand-in never shows in between
	clear()
	-- the parts sit round the world origin as if it were the bench's
	debug.profilebegin("CourtyardMesh.place")
	local copy = model:Clone()
	copy.Name = "CourtyardMesh"
	copy.WorldPivot = CFrame.identity
	copy:PivotTo(CFrame.new(nail.Position - CourtyardAsset.NAIL))
	copy.Parent = Workspace
	debug.profileend()
	shown = copy
	local light = copy:GetAttribute("Light")
	look = if type(light) == "string" then light else "baked"
	live = look == "future"
	hideStandIn(station)
	lightBench(station, copy, nail)
	if look ~= "futureBaked" then
		hangLights(copy, nail.Position - CourtyardAsset.NAIL)
	end
	if not State.outside and not live then
		evenLight()
	end
	print(
		`[CourtyardMesh] showing the courtyard round {station.Name} ({look}, graphics level {LowGraphics.level()})`
	)
	local missing = bakedMissing()
	if missing then
		warn(
			`[CourtyardMesh] the low-graphics courtyard didn't load, showing the live one: {missing}`
		)
		onScreen(
			`Studio only: the low-graphics courtyard didn't load, so the live one shows. {missing}`
		)
	end
	-- the slider moved across while this copy loaded: the other one goes up
	if bakeOffered() and wantBaked() ~= (look == "futureBaked") then
		refresh()
	end
	return true
end

function refresh()
	token += 1
	local mine = token
	local name = localPlayer:GetAttribute("Station")
	if typeof(name) ~= "string" then
		loadingBaked = nil
		clear()
		return
	end
	-- what shows stays until its replacement has loaded (build)
	loadingBaked = wantBaked()
	task.spawn(function()
		local stations = Workspace:WaitForChild("Stations", 30)
		local station = if stations then stations:WaitForChild(name, 30) else nil
		if mine ~= token then
			return
		end
		if station then
			build(station, mine)
		else
			clear()
		end
		if mine == token then
			builtFor = mine
			loadingBaked = nil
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
	-- the slider moved: lamp shadows on or off, and if it moved across, the
	-- other copy goes up (unless it is already loading)
	LowGraphics.onChange(function()
		dimLamps()
		if not bakeOffered() then
			return
		end
		local have = if loadingBaked ~= nil
			then loadingBaked
			elseif shown then look == "futureBaked"
			else nil
		if have ~= nil and wantBaked() ~= have then
			refresh()
		end
	end)
	checkSun()
	if RunService:IsStudio() and Config.STUDIO_LIGHT_STATUS then
		-- every change to the Lighting service, for the status line: if the
		-- light changes every few seconds, the count climbs and the last one
		-- is always just now
		Lighting.Changed:Connect(function(property: string)
			StudioCount.bump("lighting", property)
		end)
		Lighting.AttributeChanged:Connect(function(attribute: string)
			StudioCount.bump("lighting", attribute)
		end)
		task.spawn(function()
			while true do
				showStatus()
				task.wait(0.5)
			end
		end)
	end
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
