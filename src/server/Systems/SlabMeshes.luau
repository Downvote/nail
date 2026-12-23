--!strict
-- Loads the block the nail goes into as painted meshes (Shared.SlabAsset):
-- the whole block and the two halves it splits into, uploaded as a Model of
-- MeshParts. Whatever turn and scale the importer gave them is worked out
-- and undone (Server.Util.ImportFit), and each goes, sized and turned to put
-- its corners where they were exported round the whole block's centre, into
-- ReplicatedStorage[SlabSkin.MESHES] for the server's blocks
-- (Shared.BlockLooks) and every client's halves and stand-ins
-- (Client.Controllers.StationRenderer, Client.Forge) to clone. Each
-- material's maps are a SurfaceAppearance Rojo built into
-- ReplicatedStorage[SlabSkin.LOOKS]. The augment tokens' round meshes
-- (Shared.TokenAsset) come the same way, as a second model, into
-- ReplicatedStorage[SlabSkin.TOKEN_MESHES].
--
-- Blocks dressed before the meshes arrive are dressed again once they do.
-- If they can't be loaded (the place isn't published under the account
-- that uploaded them, say), ReplicatedStorage gets a SlabMeshesError (or
-- TokenMeshesError) attribute saying why, and every block (or token) keeps
-- its part-built look.

local AssetService = game:GetService("AssetService")
local CollectionService = game:GetService("CollectionService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BlockLooks = require(ReplicatedStorage.Shared.BlockLooks)
local Materials = require(ReplicatedStorage.Shared.Logic.Materials)
local SlabAsset = require(ReplicatedStorage.Shared.SlabAsset)
local SlabSkin = require(ReplicatedStorage.Shared.SlabSkin)
local TokenAsset = require(ReplicatedStorage.Shared.TokenAsset)
local ImportFit = require(script.Parent.Parent.Util.ImportFit)

local ATTEMPTS = 4

-- A model of meshes to load: where its parts go, and the attribute that
-- says why they couldn't be.
type Source = {
	assetId: number,
	parts: { ImportFit.Exported },
	folder: string,
	failed: string,
	slack: number, -- ImportFit.fit's: how much better a turned-over fit must be
}

local SOURCES: { Source } = {
	{
		assetId = SlabAsset.assetId,
		parts = SlabAsset.parts :: any,
		folder = SlabSkin.MESHES,
		failed = SlabSkin.MESHES_ERROR,
		slack = 0,
	},
	{
		assetId = TokenAsset.assetId,
		parts = TokenAsset.parts :: any,
		folder = SlabSkin.TOKEN_MESHES,
		failed = SlabSkin.TOKEN_MESHES_ERROR,
		-- a disc measures the same upside down
		slack = 1e-3,
	},
}

local SlabMeshes = {}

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

local function prepare(source: Source, root: Instance): (Folder?, string?)
	local found: { [string]: MeshPart } = {}
	for _, inst in root:GetDescendants() do
		if inst:IsA("MeshPart") then
			found[inst.Name] = inst
		end
	end
	local imported: { [string]: ImportFit.Imported } = {}
	for _, spec in source.parts do
		local part = found[spec.name]
		if not part then
			return nil, `the model has no MeshPart named {spec.name}`
		end
		imported[spec.name] = { cframe = part.CFrame, size = part.Size }
	end
	local fit = ImportFit.fit(source.parts, imported, source.slack)
	print(
		`[SlabMeshes] the import turned {source.folder} {ImportFit.describe(fit.whole)} and scaled it {string.format(
			"%.4f",
			fit.scale
		)} (miss {string.format("%.4f", fit.miss)})`
	)
	if not fit.square or fit.miss > 0.02 then
		return nil, "the imported meshes don't sit as exported"
	end
	local folder = Instance.new("Folder")
	folder.Name = source.folder
	for _, spec in source.parts do
		local part = found[spec.name]
		-- whatever the importer hung on it would cover the paint
		for _, child in part:GetChildren() do
			child:Destroy()
		end
		local cframe, size = ImportFit.place(spec, fit.turns[spec.name])
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Transparency = 0
		part.Material = Enum.Material.SmoothPlastic
		part.Color = Color3.new(1, 1, 1)
		part.TextureID = ""
		part.Size = size
		part.CFrame = cframe
		part.Parent = folder
	end
	return folder, nil
end

-- Dress every block again, now that it can wear its mesh.
local function redress()
	for _, block in CollectionService:GetTagged(BlockLooks.TAG) do
		local id = block:GetAttribute("LookMaterial")
		if block:IsA("BasePart") and type(id) == "string" and Materials.known(id) then
			BlockLooks.apply(block, Materials.get(id))
		end
	end
end

local function bring(source: Source)
	if source.assetId == 0 then
		ReplicatedStorage:SetAttribute(source.failed, "not uploaded")
		return
	end
	local why = "never tried"
	local backoff = 2
	for attempt = 1, ATTEMPTS do
		local root, err = load(source.assetId)
		if root then
			local ok, folder, bad = pcall(prepare, source, root)
			root:Destroy()
			if not ok then
				bad = `preparing it failed: {folder}`
				folder = nil
			end
			if folder then
				-- clients count its pieces in (Client.Controllers.Loader): it
				-- arrives before they do
				folder:SetAttribute("Expected", #folder:GetDescendants())
				folder.Parent = ReplicatedStorage
				print(`[SlabMeshes] loaded {source.folder} ({#source.parts})`)
				redress()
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
	warn(`[SlabMeshes] couldn't load asset {source.assetId}: {why}`)
	ReplicatedStorage:SetAttribute(source.failed, why)
end

function SlabMeshes.start()
	for _, source in SOURCES do
		task.spawn(bring, source)
	end
end

return SlabMeshes
