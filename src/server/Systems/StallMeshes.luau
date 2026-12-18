--!strict
-- Loads the market stall and the Robux Shop's packs and passes
-- (Shared.StallAsset, tools/stall/models.py): the awning, the shelf, the
-- Starter Pack's crate, the Forger's Bundle's chest, the crown, the
-- hourglass, the flask and the little stall, uploaded as one Model of
-- MeshParts. Whatever turn and scale the importer gave the model is worked
-- out and undone (Server.Util.ImportFit), and each part goes into
-- ReplicatedStorage.StallMeshes sized and turned as exported, moved back by
-- its export offset so its thing stands on its foot at the origin, for
-- every client to clone into the pages (Client.StallModels). Each part
-- wears its own atlas (StallAsset.textures[part.atlas]); the glass parts
-- are see-through by their `transparency`.
--
-- If the model can't be loaded, ReplicatedStorage gets a StallMeshesError
-- attribute saying why, and the pages keep their pictures.

local AssetService = game:GetService("AssetService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local StallAsset = require(ReplicatedStorage.Shared.StallAsset)
local ImportFit = require(script.Parent.Parent.Util.ImportFit)

local FOLDER = "StallMeshes"
local ERROR_ATTRIBUTE = "StallMeshesError"
local ATTEMPTS = 4

local StallMeshes = {}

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
	for _, spec in StallAsset.parts do
		local part = found[spec.name]
		if not part then
			return `the model has no MeshPart named {spec.name}`
		end
		imported[spec.name] = { cframe = part.CFrame, size = part.Size }
	end
	local fit = ImportFit.fit(StallAsset.parts, imported)
	print(
		`[StallMeshes] the import turned the model {ImportFit.describe(fit.whole)} and scaled it {string.format(
			"%.4f",
			fit.scale
		)} (miss {string.format("%.4f", fit.miss)})`
	)
	if not fit.square or fit.miss > 0.02 then
		return "the imported meshes don't sit as exported"
	end
	for _, spec in StallAsset.parts do
		local texture = StallAsset.textures[spec.atlas]
		if not texture then
			return `no atlas named {spec.atlas} for {spec.name}`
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
		part.CastShadow = false
		part.Material = Enum.Material.SmoothPlastic
		part.Color = Color3.new(1, 1, 1)
		part.Transparency = spec.transparency
		part.TextureID = texture
		part.Size = size
		part.CFrame = CFrame.new(-spec.offset) * cframe
		part.Parent = folder
	end
	return nil
end

function StallMeshes.start()
	if StallAsset.assetId == 0 then
		ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, "not uploaded")
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = FOLDER
	local why = "never tried"
	local backoff = 2
	for attempt = 1, ATTEMPTS do
		local root, err = load(StallAsset.assetId)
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
		-- clients count its pieces in (Client.Controllers.Loader): it
		-- arrives before they do
		folder:SetAttribute("Expected", #folder:GetDescendants())
		folder.Parent = ReplicatedStorage
		print(`[StallMeshes] loaded {#folder:GetChildren()} stall meshes`)
	else
		folder:Destroy()
		warn(`[StallMeshes] couldn't load asset {StallAsset.assetId}: {why}`)
		ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, why)
	end
end

return StallMeshes
