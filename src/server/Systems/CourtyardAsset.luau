--!strict
-- Loads the traced courtyard: the reference courtyard cut along every one of
-- its white outlines (tools/meshes) and uploaded as a Model of
-- vertex-coloured MeshParts (Shared.CourtyardAsset). Each part is sized
-- and placed from the bounds it was uploaded with, round the bench's origin,
-- and the result goes to ReplicatedStorage.CourtyardModel for every client
-- to clone round its own bench (Client.Controllers.CourtyardMesh).
--
-- Roblox loads the model only if the experience's owner may use it: publish
-- under the account that uploaded it (Studio signed in as that account
-- also works). If it can't be loaded, ReplicatedStorage gets a
-- CourtyardModelError attribute saying why, and clients keep the
-- part-built courtyard.

local AssetService = game:GetService("AssetService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CourtyardAsset = require(ReplicatedStorage.Shared.CourtyardAsset)

local MODEL_NAME = "CourtyardModel"
local ERROR_ATTRIBUTE = "CourtyardModelError"
local ATTEMPTS = 4

local CourtyardAssetSystem = {}

local function load(id: number): (Instance?, string?)
	local ok, result = pcall(function()
		return (AssetService :: any):LoadAssetAsync(id)
	end)
	if ok and typeof(result) == "Instance" then
		return result, nil
	end
	local insertOk, inserted = pcall(function()
		return InsertService:LoadAsset(id)
	end)
	if insertOk and typeof(inserted) == "Instance" then
		return inserted, nil
	end
	return nil, `{result} / {inserted}`
end

-- The uploaded parts by their spec. Roblox names each MeshPart after its
-- mesh in the FBX; should it not, the parts are told apart by their shape,
-- which import scales but keeps.
local function match(meshParts: { MeshPart }): ({ [string]: MeshPart }?, string?)
	if #meshParts ~= #CourtyardAsset.parts then
		return nil, `expected {#CourtyardAsset.parts} MeshParts, found {#meshParts}`
	end
	local found: { [string]: MeshPart } = {}
	for _, spec in CourtyardAsset.parts do
		for _, part in meshParts do
			if part.Name == spec.name then
				found[spec.name] = part
			end
		end
	end
	local named = 0
	for _ in found do
		named += 1
	end
	if named == #CourtyardAsset.parts then
		return found, nil
	end
	table.clear(found)
	local taken: { [MeshPart]: boolean } = {}
	for _, spec in CourtyardAsset.parts do
		local want = (spec.max - spec.min).Unit
		local best: MeshPart? = nil
		local bestMiss = math.huge
		for _, part in meshParts do
			local miss = (part.Size.Unit - want).Magnitude
			if not taken[part] and miss < bestMiss then
				best, bestMiss = part, miss
			end
		end
		if not best or bestMiss > 0.01 then
			return nil, `no uploaded part has the shape of {spec.name}`
		end
		taken[best] = true
		found[spec.name] = best
	end
	warn("[CourtyardAsset] the uploaded parts were renamed; matched them by shape")
	return found, nil
end

local function prepare(root: Instance): (Model?, string?)
	local meshParts: { MeshPart } = {}
	for _, inst in root:GetDescendants() do
		if inst:IsA("MeshPart") then
			table.insert(meshParts, inst)
		end
	end
	local found, err = match(meshParts)
	if not found then
		return nil, err
	end
	local model = Instance.new("Model")
	model.Name = MODEL_NAME
	for _, spec in CourtyardAsset.parts do
		local part = found[spec.name]
		-- nothing may cover the vertex colours, which the part's colour
		-- multiplies: keep it white
		for _, child in part:GetChildren() do
			child:Destroy()
		end
		part.Name = spec.name
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Material = Enum.Material.SmoothPlastic
		part.Color = Color3.new(1, 1, 1)
		part.Transparency = 0
		part.Size = spec.max - spec.min
		part.CFrame = CFrame.new((spec.min + spec.max) / 2)
		part.Parent = model
	end
	model.WorldPivot = CFrame.identity
	return model, nil
end

function CourtyardAssetSystem.start()
	local why = "never tried"
	local backoff = 2
	for attempt = 1, ATTEMPTS do
		local root, err = load(CourtyardAsset.assetId)
		if root then
			local ok, model, bad = pcall(prepare, root)
			root:Destroy()
			if not ok then
				bad = `preparing it failed: {model}`
				model = nil
			end
			if model then
				model.Parent = ReplicatedStorage
				print(`[CourtyardAsset] loaded the traced courtyard ({#CourtyardAsset.parts} meshes)`)
				return
			end
			-- a model of the wrong shape won't come right by asking again
			why = bad or "unreadable"
			break
		end
		why = err or "nothing came back"
		if attempt < ATTEMPTS then
			task.wait(backoff)
			backoff *= 2
		end
	end
	warn(`[CourtyardAsset] couldn't load asset {CourtyardAsset.assetId}: {why}`)
	ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, why)
end

return CourtyardAssetSystem
