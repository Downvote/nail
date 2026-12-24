--!strict
-- Christmas round your own bench (request: "make the workshop christmas
-- themed", "add christmas decor and add snow on top of the roof"): snow on
-- the roofs, the walls and the paving, garlands, strings of lights and
-- the rest (Shared.ChristmasAsset, tools/christmas), a snowy village over
-- the wall, a little snow falling between the roofs and a cooler light. It is up while Logic/Season says it is Christmas and comes down by
-- itself the moment that ends, for everyone at once; the menus are told
-- then too, so the Market's row closes.
--
-- The set comes in two copies (Server.Systems.ChristmasMeshes): `live`,
-- under the place's own light, and `baked`, for the even light
-- CourtyardMesh shows the baked courtyard in (lower graphics, and
-- Automatic). Whichever courtyard is up, the copy that goes with it is too
-- (Logic/Decorations). Its lights are Neon and steady: no lamps, nothing
-- that blinks.

local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local ChristmasAsset = require(ReplicatedStorage.Shared.ChristmasAsset)
local CourtyardAsset = require(ReplicatedStorage.Shared.CourtyardAsset)
local WorkshopAsset = require(ReplicatedStorage.Shared.WorkshopAsset)
local Decorations = require(ReplicatedStorage.Shared.Logic.Decorations)
local Season = require(ReplicatedStorage.Shared.Logic.Season)
local State = require(script.Parent.Parent.State)
local LowGraphics = require(script.Parent.LowGraphics)

local Christmas = {}

local localPlayer = Players.LocalPlayer

local FOLDER = "ChristmasMeshes" -- Server.Systems.ChristmasMeshes'
local MODEL_NAME = "ChristmasSet"
local BACKDROP = WorkshopAsset.backdrops.BackdropFrost
local POLL = 1 -- seconds between looks at the date
local GRADE_FADE = TweenInfo.new(1.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
-- a little cooler, so the snow is white and the lights are warm in it
local GRADE = {
	TintColor = Color3.fromHex("#EEF3FF"),
	Saturation = 0.03,
	Brightness = 0,
	Contrast = 0.02,
}
local PLAIN = {
	TintColor = Color3.new(1, 1, 1),
	Saturation = 0,
	Brightness = 0,
	Contrast = 0,
}

-- where snow falls: between the roofs' eaves, from the bench's far side
-- back (nothing falls in front of the slab), and out past the gate.
-- `at` from the courtyard's origin under the nail. Few, small and faint
-- (request: "make the snow [particles] more subtle"): about 160 flakes in
-- the air, where there were 360.
type Fall = { name: string, at: Vector3, size: Vector3, rate: number, flake: number }
local FALLS: { Fall } = {
	{
		name = "Near",
		at = Vector3.new(0, 13, -10),
		size = Vector3.new(12, 1, 12),
		rate = 3,
		flake = 0.1,
	},
	{
		name = "Far",
		at = Vector3.new(0, 14, -25),
		size = Vector3.new(13, 1, 16),
		rate = 5,
		flake = 0.13,
	},
	{
		name = "Field",
		at = Vector3.new(0, 15, -40),
		size = Vector3.new(34, 1, 12),
		rate = 6,
		flake = 0.17,
	},
}
local FALL_SPEED = 1.3 -- studs a second
local FALL_TIME = 10.5 -- long enough to reach the ground from up there
local FAINT = 0.45 -- how see-through a flake is

local token = 0
local shown: Model? = nil
local shownCopy: string? = nil -- which copy `shown` is
local shownAt: Instance? = nil -- the station it stands at
local wanting: string? = nil -- the station and copy being put up now
local grade: ColorCorrectionEffect? = nil
local gradeOn = false
local gradeTween: Tween? = nil
local painted: ImageLabel? = nil -- the backdrop now showing the village
local plainImage = "" -- what it showed before
local noVillage = false -- its picture didn't load
local was: boolean? = nil

local function station(): Instance?
	local name = localPlayer:GetAttribute("Station")
	if typeof(name) ~= "string" then
		return nil
	end
	local stations = Workspace:FindFirstChild("Stations")
	return if stations then stations:FindFirstChild(name) else nil
end

local function isChristmas(): boolean
	return Season.christmas(Workspace:GetServerTimeNow())
end

local function wantedCopy(): string?
	return Decorations.copy({
		christmas = isChristmas(),
		outside = State.outside,
		courtyard = Workspace:FindFirstChild("CourtyardMesh") ~= nil,
		even = Lighting:GetAttribute(LowGraphics.EVEN_ATTRIBUTE) == true,
	})
end

local function clear()
	if shown then
		shown:Destroy()
		shown = nil
	end
	shownCopy = nil
	shownAt = nil
end

local function buildFall(fall: Fall, origin: CFrame, parent: Instance)
	local box = Instance.new("Part")
	box.Name = `Snow{fall.name}`
	box.Anchored = true
	box.CanCollide = false
	box.CanQuery = false
	box.CanTouch = false
	box.CastShadow = false
	box.Transparency = 1
	box.Size = fall.size
	box.CFrame = origin * CFrame.new(fall.at)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = ChristmasAsset.flake
	emitter.Shape = Enum.ParticleEmitterShape.Box
	emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	emitter.EmissionDirection = Enum.NormalId.Bottom
	emitter.SpreadAngle = Vector2.new(14, 14)
	emitter.Color = ColorSequence.new(Color3.fromHex("#F4F8FF"))
	emitter.LightEmission = 0
	emitter.LightInfluence = 0
	emitter.Rate = fall.rate
	emitter.Lifetime = NumberRange.new(FALL_TIME, FALL_TIME * 1.15)
	emitter.Speed = NumberRange.new(FALL_SPEED * 0.8, FALL_SPEED * 1.15)
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.RotSpeed = NumberRange.new(-12, 12)
	emitter.Size = NumberSequence.new(fall.flake, fall.flake * 0.35)
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.15, FAINT, 0.12),
		NumberSequenceKeypoint.new(0.8, FAINT, 0.12),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Parent = box
	box.Parent = parent
	-- the air is full of it from the start
	task.defer(function()
		pcall(function()
			(emitter :: any):FastForward(math.ceil(FALL_TIME * 60))
		end)
	end)
end

-- The pictures that didn't load, by sheet (still in moderation, usually).
local function fetch(model: Instance): { [string]: boolean }
	local failed: { [string]: boolean } = {}
	pcall(function()
		ContentProvider:PreloadAsync(
			{ model },
			function(content: string, status: Enum.AssetFetchStatus)
				if status == Enum.AssetFetchStatus.Success then
					return
				end
				for sheet, image in ChristmasAsset.pictures do
					if image == content then
						failed[sheet] = true
						warn(`[Christmas] its {sheet} picture didn't load ({status.Name})`)
					end
				end
			end
		)
	end)
	return failed
end

-- Puts `copy` up round `here`. What shows stays until it has loaded.
local function put(folder: Instance, here: Instance, copy: string, mine: number)
	local nail = here:WaitForChild("NailPoint", 30)
	local source = folder:WaitForChild(copy, 30)
	if mine ~= token or not source or not nail or not nail:IsA("BasePart") then
		return
	end
	local failed = fetch(source)
	if mine ~= token then
		return
	end
	local origin = CFrame.new(nail.Position - CourtyardAsset.NAIL)
	local model = source:Clone() :: Model
	model.Name = MODEL_NAME
	model.WorldPivot = CFrame.identity
	model:PivotTo(origin)
	local dim = if copy == "baked" then Decorations.glow(CourtyardAsset.future.exposure) else 1
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") then
			local sheet = part:GetAttribute("Sheet")
			if type(sheet) == "string" and not Decorations.shows(sheet, failed) then
				part:Destroy()
			elseif part.Material == Enum.Material.Neon then
				local c = part.Color
				part.Color = Color3.new(c.R * dim, c.G * dim, c.B * dim)
			elseif part:IsA("MeshPart") and type(sheet) == "string" and failed[sheet] then
				part.TextureID = "" -- plain white snow
			end
		end
	end
	for _, fall in FALLS do
		buildFall(fall, origin, model)
	end
	-- the one showing goes in the same frame as this one comes
	clear()
	model.Parent = Workspace
	shown = model
	shownCopy = copy
	shownAt = here
end

local function setGrade(on: boolean)
	local effect = grade
	if not effect or on == gradeOn then
		return
	end
	gradeOn = on
	if gradeTween then
		gradeTween:Cancel()
	end
	effect.Enabled = true
	local tween = TweenService:Create(effect, GRADE_FADE, if on then GRADE else PLAIN)
	gradeTween = tween
	tween:Play()
end

-- The painted view over the wall behind your bench (Server.Systems.
-- Stations' Backdrop): the snowy village while it is Christmas.
local function setBackdrop(on: boolean)
	local here = station()
	local sheet = if here then here:FindFirstChild("Backdrop") else nil
	local gui = if sheet then sheet:FindFirstChild("Painting") else nil
	local label = if gui then gui:FindFirstChildOfClass("ImageLabel") else nil
	if painted and (not on or painted ~= label) then
		if painted.Parent then
			painted.Image = plainImage
		end
		painted = nil
	end
	if not on or not label or painted == label or noVillage then
		return
	end
	local ok = true
	pcall(function()
		ContentProvider:PreloadAsync({ BACKDROP }, function(_, status: Enum.AssetFetchStatus)
			ok = status == Enum.AssetFetchStatus.Success
		end)
	end)
	noVillage = not ok
	if ok and label.Parent and painted == nil and isChristmas() and station() == here then
		plainImage = label.Image
		label.Image = BACKDROP
		painted = label
	end
end

local function refresh()
	local copy = wantedCopy()
	local here = station()
	-- the server is still loading it, or can't (its ChristmasMeshesError)
	local folder = ReplicatedStorage:FindFirstChild(FOLDER)
	local on = isChristmas()
	setGrade(on and not State.outside)
	task.spawn(setBackdrop, on)
	if not copy or not here or not folder then
		token += 1
		wanting = nil
		clear()
		return
	end
	if shownCopy == copy and shownAt == here then
		token += 1 -- whatever else was on its way isn't wanted any more
		wanting = nil
		return
	end
	local want = `{here:GetFullName()}|{copy}`
	if wanting == want then
		return
	end
	wanting = want
	token += 1
	local mine = token
	if shownAt ~= here then
		clear()
	end
	task.spawn(function()
		put(folder, here, copy, mine)
		if mine == token then
			wanting = nil
		end
	end)
end

-- Looks at the date (and a test's choice, Server.Systems.Season).
local function check()
	local forced = Workspace:GetAttribute("Christmas")
	Season.force(if type(forced) == "boolean" then forced else nil)
	local is = isChristmas()
	if is ~= was then
		local first = was == nil
		was = is
		refresh()
		local profile = State.profile
		if not first and profile then
			State.ProfileChanged:Fire(profile) -- the menus show it over (or on)
		end
	end
end

function Christmas.init()
	local effect = Instance.new("ColorCorrectionEffect")
	effect.Name = "ChristmasGrade"
	effect.Enabled = false
	effect.Parent = Lighting
	grade = effect
	-- before the first menu or bench asks (they go by the date)
	local forced = Workspace:GetAttribute("Christmas")
	Season.force(if type(forced) == "boolean" then forced else nil)
end

function Christmas.start()
	Workspace:GetAttributeChangedSignal("Christmas"):Connect(check)
	localPlayer:GetAttributeChangedSignal("Station"):Connect(refresh)
	State.OutsideChanged:Connect(refresh)
	Lighting:GetAttributeChangedSignal(LowGraphics.EVEN_ATTRIBUTE):Connect(function()
		-- the even light can go off and on again in one frame
		task.defer(refresh)
	end)
	-- the set goes up with the courtyard (and again with its other copy)
	Workspace.ChildAdded:Connect(function(child)
		if child.Name == "CourtyardMesh" then
			task.defer(refresh)
		end
	end)
	Workspace.ChildRemoved:Connect(function(child)
		if child.Name == "CourtyardMesh" then
			task.defer(refresh)
		end
	end)
	ReplicatedStorage.ChildAdded:Connect(function(child)
		if child.Name == FOLDER then
			refresh()
		end
	end)
	check()
	while true do
		task.wait(POLL)
		check()
		if was and not painted then
			setBackdrop(true) -- a bay's painting comes a moment after the bay
		end
	end
end

return Christmas
