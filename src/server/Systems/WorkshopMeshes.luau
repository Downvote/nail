--!strict
-- Loads the workshop's upgrade props (Shared.WorkshopAsset,
-- tools/workshop/props.py): the anvil, the cauldrons, the statue, the forge
-- heart and the rest, uploaded as one Model of MeshParts. Whatever turn and
-- scale the importer gave the model is worked out and undone
-- (Server.Util.ImportFit), and each prop's parts go into a Model named by
-- the prop in ReplicatedStorage.WorkshopMeshes, sized and turned as
-- exported and moved back by their export offset so the prop stands on its
-- foot at the origin. Client.Controllers.Workshop clones the props you own
-- round your own bench.
--
-- Solid parts wear the atlas; Glass parts wear it see-through by their
-- `transparency`; Glow parts (fire, brews, eyes, gems) wear no texture and
-- shine Neon in their glow colour.
--
-- If the model can't be loaded, ReplicatedStorage gets a
-- WorkshopMeshesError attribute saying why, and no props show.

local AssetService = game:GetService("AssetService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local WorkshopAsset = require(ReplicatedStorage.Shared.WorkshopAsset)
local ImportFit = require(script.Parent.Parent.Util.ImportFit)

local FOLDER = "WorkshopMeshes"
local ERROR_ATTRIBUTE = "WorkshopMeshesError"
local ATTEMPTS = 4

local WorkshopMeshes = {}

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

local function prepare(root: Instance, folder: Folder): string?
	local found: { [string]: MeshPart } = {}
	for _, inst in root:GetDescendants() do
		if inst:IsA("MeshPart") then
			found[inst.Name] = inst
		end
	end
	local imported: { [string]: ImportFit.Imported } = {}
	for _, spec in WorkshopAsset.parts do
		local part = found[spec.name]
		if not part then
			return `the model has no MeshPart named {spec.name}`
		end
		imported[spec.name] = { cframe = part.CFrame, size = part.Size }
	end
	local fit = ImportFit.fit(WorkshopAsset.parts, imported)
	print(
		`[WorkshopMeshes] the import turned the model {ImportFit.describe(fit.whole)} and scaled it {string.format(
			"%.4f",
			fit.scale
		)} (miss {string.format("%.4f", fit.miss)})`
	)
	if not fit.square or fit.miss > 0.02 then
		return "the imported meshes don't sit as exported"
	end
	local models: { [string]: Model } = {}
	for id in WorkshopAsset.props do
		local model = Instance.new("Model")
		model.Name = id
		model.WorldPivot = CFrame.identity
		models[id] = model
	end
	for _, spec in WorkshopAsset.parts do
		local model = models[spec.prop]
		if not model then
			return `{spec.name} belongs to no prop ({spec.prop})`
		end
		local part = found[spec.name]
		-- whatever the importer hung on the part would cover its own look
		for _, child in part:GetChildren() do
			child:Destroy()
		end
		local cframe, size = ImportFit.place(spec, fit.turns[spec.name])
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Massless = true
		part.Size = size
		part.CFrame = CFrame.new(-spec.offset) * cframe
		if spec.kind == "Glow" then
			part.Material = Enum.Material.Neon
			part.Color = spec.glow or Color3.new(1, 1, 1)
			part.TextureID = ""
			part.CastShadow = false
		else
			part.Material = Enum.Material.SmoothPlastic
			part.Color = Color3.new(1, 1, 1)
			part.TextureID = WorkshopAsset.texture
			part.Transparency = spec.transparency
			part.CastShadow = spec.kind == "Solid"
		end
		part.Parent = model
	end
	for _, model in models do
		model.Parent = folder
	end
	return nil
end

function WorkshopMeshes.start()
	-- no props while the upgrades are off (Config.UPGRADES_ENABLED)
	if not Config.UPGRADES_ENABLED then
		ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, "upgrades are off")
		return
	end
	if WorkshopAsset.assetId == 0 then
		ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, "not uploaded")
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = FOLDER
	local why = "never tried"
	local backoff = 2
	for attempt = 1, ATTEMPTS do
		local root, err = load(WorkshopAsset.assetId)
		if root then
			local ok, bad = pcall(prepare, root, folder)
			root:Destroy()
			why = if ok then bad or "" else `preparing it failed: {bad}`
			break
		end
		why = err or "nothing came back"
		if attempt < ATTEMPTS then
			task.wait(backoff)
			backoff *= 2
		end
	end
	if why == "" then
		folder:SetAttribute("Expected", #folder:GetDescendants())
		folder.Parent = ReplicatedStorage
		print(`[WorkshopMeshes] loaded {#folder:GetChildren()} workshop props`)
	else
		folder:Destroy()
		warn(`[WorkshopMeshes] couldn't load asset {WorkshopAsset.assetId}: {why}`)
		ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, why)
	end
end

return WorkshopMeshes
