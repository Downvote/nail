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

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CourtyardAsset = require(ReplicatedStorage.Shared.CourtyardAsset)

local CourtyardMesh = {}

local localPlayer = Players.LocalPlayer
local shown: Model? = nil
local hidden: { [Instance]: boolean } = {}
local token = 0

local MODEL_NAME = "CourtyardModel"
local ERROR_ATTRIBUTE = "CourtyardModelError"
-- After this long waiting for the server to load the model, say so (and
-- keep waiting: the server always ends with the model or an error).
local MODEL_WAIT = 60

local function clear()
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

-- Hides the stand-in scenery on this client only (the mesh has its own
-- lamps); its collisions stay.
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
	local copy = model:Clone()
	copy.Name = "CourtyardMesh"
	copy.WorldPivot = CFrame.identity
	copy:PivotTo(CFrame.new(nail.Position - CourtyardAsset.NAIL))
	copy.Parent = Workspace
	shown = copy
	hideStandIn(station)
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
	end)
end

function CourtyardMesh.start()
	localPlayer:GetAttributeChangedSignal("Station"):Connect(refresh)
	refresh()
end

return CourtyardMesh
