--!strict
-- Your workshop's upgrades, round your own bench.
--
-- Props: every upgrade you own that has a model (Config.UPGRADES' `prop`)
-- stands in your courtyard where tools/workshop/props.py placed it
-- (Shared.WorkshopAsset.props: `at` from the courtyard's origin under the
-- nail, turned `yaw` about Y), cloned from ReplicatedStorage.WorkshopMeshes
-- (Server.Systems.WorkshopMeshes). Its lamps (braziers, brews, the forge
-- heart, the orrery...) are real PointLights, dimmed at low graphics like
-- the courtyard's own (Client.Controllers.LowGraphics) and casting no
-- shadows: the courtyard's nine lamps already do. A prop bought while you
-- watch grows into place.
--
-- Themes: the shrine upgrades unlock forge themes (Config.THEMES), and the
-- one chosen (Logic/Upgrades.theme) swaps the painted view over the wall
-- behind your bench for the theme's (WorkshopAsset.backdrops) and grades
-- the scene in its colours (a ColorCorrectionEffect, ThemeGrade, on top of
-- the game's own grade). The grade lifts while you're out in the plaza.
-- A backdrop that doesn't load (still in moderation) leaves the plain one.

local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local CourtyardAsset = require(ReplicatedStorage.Shared.CourtyardAsset)
local WorkshopAsset = require(ReplicatedStorage.Shared.WorkshopAsset)
local Upgrades = require(ReplicatedStorage.Shared.Logic.Upgrades)
local Types = require(ReplicatedStorage.Shared.Types)
local State = require(script.Parent.Parent.State)
local LowGraphics = require(script.Parent.LowGraphics)

type Profile = Types.Profile

local Workshop = {}

local localPlayer = Players.LocalPlayer

local MODEL_NAME = "WorkshopProps"
local GROW = TweenInfo.new(0.6, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local GRADE_FADE = TweenInfo.new(1.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)

local token = 0
local shown: Model? = nil
local shownFor = "" -- the station and props `shown` was built for
local building = "" -- the station and props being put up now
local placed: { [string]: boolean } = {} -- the props in `shown`
-- the lamps hung, each with its brightness before low graphics' dimming
local lamps: { [PointLight]: number } = {}

local grade: ColorCorrectionEffect? = nil
local gradeTween: Tween? = nil
local themeShown: string? = nil
local paintingLabel: ImageLabel? = nil
local plainImage: string? = nil -- the stock backdrop, to put back
local backdropToken = 0

-- The props this profile owns, by id, and a key naming them all.
local function ownedProps(profile: Profile?): ({ [string]: boolean }, string)
	local out: { [string]: boolean } = {}
	local names: { string } = {}
	if profile then
		for _, def in Config.UPGRADES do
			local prop = def.prop
			if prop and WorkshopAsset.props[prop] and Upgrades.owned(profile, def.id) then
				out[prop] = true
				table.insert(names, prop)
			end
		end
	end
	table.sort(names)
	return out, table.concat(names, ",")
end

local function station(): Instance?
	local name = localPlayer:GetAttribute("Station")
	if typeof(name) ~= "string" then
		return nil
	end
	local stations = Workspace:FindFirstChild("Stations")
	return if stations then stations:FindFirstChild(name) else nil
end

local function dimLamps()
	local scale = LowGraphics.lampScale()
	for light, brightness in lamps do
		light.Brightness = brightness * scale
	end
end

local function clearProps()
	if shown then
		shown:Destroy()
		shown = nil
	end
	shownFor = ""
	table.clear(placed)
	table.clear(lamps)
end

-- Grows a just-bought prop into place from its foot.
local function grow(model: Model)
	local value = Instance.new("NumberValue")
	value.Value = 0.05
	model:ScaleTo(0.05)
	value.Changed:Connect(function(v: number)
		if model.Parent then
			model:ScaleTo(math.max(0.05, v))
		end
	end)
	local tween = TweenService:Create(value, GROW, { Value = 1 })
	tween.Completed:Connect(function()
		if model.Parent then
			model:ScaleTo(1)
		end
		value:Destroy()
	end)
	tween:Play()
end

local function placeProp(id: string, folder: Instance, origin: CFrame, into: Model): Model?
	local spec = WorkshopAsset.props[id]
	local template = folder:FindFirstChild(id)
	if not spec or not template or not template:IsA("Model") then
		return nil
	end
	local copy = template:Clone()
	copy.WorldPivot = CFrame.identity
	local at = origin * CFrame.new(spec.at) * CFrame.Angles(0, math.rad(spec.yaw), 0)
	copy:PivotTo(at)
	local scale = LowGraphics.lampScale()
	for i, li in spec.lights do
		local holder = Instance.new("Part")
		holder.Name = `Lamp{i}`
		holder.Size = Vector3.new(0.2, 0.2, 0.2)
		holder.Transparency = 1
		holder.Anchored = true
		holder.CanCollide = false
		holder.CanQuery = false
		holder.CanTouch = false
		holder.CastShadow = false
		holder.CFrame = at * CFrame.new(li.at)
		local light = Instance.new("PointLight")
		light.Color = li.color
		light.Range = li.range
		light.Shadows = false
		light.Brightness = li.brightness * scale
		lamps[light] = li.brightness
		light.Parent = holder
		holder.Parent = copy
	end
	copy.Parent = into
	return copy
end

local function refreshProps()
	local profile = State.profile
	local here = station()
	local owned, key = ownedProps(profile)
	if not here or key == "" then
		token += 1
		building = ""
		clearProps()
		return
	end
	local want = `{here.Name}|{key}`
	if want == shownFor or want == building then
		return
	end
	building = want
	token += 1
	local mine = token
	task.spawn(function()
		local folder = ReplicatedStorage:WaitForChild("WorkshopMeshes", 120)
		local nail = here:WaitForChild("NailPoint", 30)
		if mine ~= token then
			return
		elseif not folder or not nail or not nail:IsA("BasePart") then
			building = "" -- the next profile change tries again
			return
		end
		local origin = CFrame.new(nail.Position - CourtyardAsset.NAIL)
		local sameBay = shown ~= nil and string.split(shownFor, "|")[1] == here.Name
		if not sameBay then
			clearProps()
		end
		local model = shown
		if not model then
			model = Instance.new("Model")
			model.Name = MODEL_NAME
			model.Parent = Workspace
			shown = model
		end
		assert(model)
		-- props sold back or no longer owned go; new ones come
		for id in placed do
			if not owned[id] then
				local old = model:FindFirstChild(id)
				if old then
					for _, light in old:GetDescendants() do
						if light:IsA("PointLight") then
							lamps[light] = nil
						end
					end
					old:Destroy()
				end
				placed[id] = nil
			end
		end
		local firstBuild = not sameBay
		for id in owned do
			if not placed[id] then
				local copy = placeProp(id, folder, origin, model)
				if copy then
					placed[id] = true
					if not firstBuild then
						grow(copy)
					end
				end
			end
		end
		shownFor = want
		building = ""
	end)
end

-- the painted view behind your bench (Server.Systems.Stations' Backdrop)
local function painting(): ImageLabel?
	local here = station()
	local sheet = if here then here:FindFirstChild("Backdrop") else nil
	local gui = if sheet then sheet:FindFirstChild("Painting") else nil
	local label = if gui then gui:FindFirstChildOfClass("ImageLabel") else nil
	return label
end

local function setGrade(theme: any?)
	local effect = grade
	if not effect then
		return
	end
	if gradeTween then
		gradeTween:Cancel()
	end
	local on = theme ~= nil and not State.outside
	local goal = if on
		then {
			TintColor = Color3.fromHex(theme.tint),
			Saturation = theme.saturation,
			Brightness = theme.brightness,
			Contrast = theme.contrast,
		}
		else {
			TintColor = Color3.new(1, 1, 1),
			Saturation = 0,
			Brightness = 0,
			Contrast = 0,
		}
	effect.Enabled = true
	local tween = TweenService:Create(effect, GRADE_FADE, goal)
	gradeTween = tween
	tween:Play()
end

local function setBackdrop(theme: any?)
	backdropToken += 1
	local mine = backdropToken
	task.spawn(function()
		-- a bay's painting comes a moment after the bay
		local label = painting()
		local waited = 0
		while not label and waited < 30 and mine == backdropToken do
			task.wait(0.5)
			waited += 0.5
			label = painting()
		end
		if not label or mine ~= backdropToken then
			return
		end
		if paintingLabel ~= label then
			paintingLabel = label
			plainImage = label.Image
		end
		local image = if theme then WorkshopAsset.backdrops[theme.backdrop] else nil
		if not image then
			if plainImage then
				label.Image = plainImage
			end
			return
		end
		local failed = false
		pcall(function()
			ContentProvider:PreloadAsync({ image }, function(_, status: Enum.AssetFetchStatus)
				if status ~= Enum.AssetFetchStatus.Success then
					failed = true
				end
			end)
		end)
		if mine ~= backdropToken or not label.Parent then
			return
		end
		if failed then
			warn(
				`[Workshop] the {theme.id} backdrop didn't load (still in moderation?): keeping the plain one`
			)
			return
		end
		label.Image = image
	end)
end

local function refreshTheme(force: boolean?)
	local id = Upgrades.theme(State.profile)
	if id == themeShown and not force then
		return
	end
	themeShown = id
	local theme = if id then (Config.THEME_BY_ID :: any)[id] else nil
	setGrade(theme)
	setBackdrop(theme)
end

function Workshop.init()
	local effect = Instance.new("ColorCorrectionEffect")
	effect.Name = "ThemeGrade"
	effect.Enabled = false
	effect.Parent = Lighting
	grade = effect
end

function Workshop.start()
	State.ProfileChanged:Connect(function()
		refreshProps()
		refreshTheme()
	end)
	localPlayer:GetAttributeChangedSignal("Station"):Connect(function()
		clearProps()
		paintingLabel = nil
		refreshProps()
		refreshTheme(true)
	end)
	State.OutsideChanged:Connect(function()
		local id = Upgrades.theme(State.profile)
		setGrade(if id then (Config.THEME_BY_ID :: any)[id] else nil)
	end)
	Lighting:GetAttributeChangedSignal(LowGraphics.LAMP_ATTRIBUTE):Connect(dimLamps)
	LowGraphics.onChange(dimLamps)
	refreshProps()
	refreshTheme(true)
end

return Workshop
