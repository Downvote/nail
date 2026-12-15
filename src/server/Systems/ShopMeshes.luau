--!strict
-- Loads the shop's models (Shared.ShopAsset, tools/shop/models.py): a potion
-- in four parts (cork, liquid, glass, shine), the Starter Pack's crate and
-- the Forger's Bundle's chest, uploaded as one Model of MeshParts. Whatever
-- turn and scale the importer gave the model is worked out and undone
-- (Server.Util.ImportFit), and each part goes into
-- ReplicatedStorage.ShopMeshes sized and turned as exported, moved back by
-- its export offset so it stands on its foot at the origin, for every
-- client to clone into its icons (Client.ShopModels). The cork and the
-- packs wear the plaza props' atlas (Shared.PlazaAsset.textureId); the
-- liquid is plain white for the client to tint by kind, and the glass and
-- its shine are see-through.
--
-- If the model can't be loaded, ReplicatedStorage gets a ShopMeshesError
-- attribute saying why, and the icons stay the flat ones.

local AssetService = game:GetService("AssetService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlazaAsset = require(ReplicatedStorage.Shared.PlazaAsset)
local ShopAsset = require(ReplicatedStorage.Shared.ShopAsset)
local ImportFit = require(script.Parent.Parent.Util.ImportFit)

local FOLDER = "ShopMeshes"
local ERROR_ATTRIBUTE = "ShopMeshesError"
local ATTEMPTS = 4

-- How each part looks; anything not listed wears the atlas.
local LOOKS: { [string]: { color: Color3, transparency: number } } = {
	PotionLiquid = { color = Color3.new(1, 1, 1), transparency = 0 },
	PotionGlass = { color = Color3.fromRGB(221, 242, 255), transparency = 0.7 },
	PotionShine = { color = Color3.new(1, 1, 1), transparency = 0.2 },
}

local ShopMeshes = {}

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
	for _, spec in ShopAsset.parts do
		local part = found[spec.name]
		if not part then
			return `the model has no MeshPart named {spec.name}`
		end
		imported[spec.name] = { cframe = part.CFrame, size = part.Size }
	end
	local fit = ImportFit.fit(ShopAsset.parts, imported)
	print(
		`[ShopMeshes] the import turned the model {ImportFit.describe(fit.whole)} and scaled it {string.format(
			"%.4f",
			fit.scale
		)} (miss {string.format("%.4f", fit.miss)})`
	)
	if not fit.square or fit.miss > 0.02 then
		return "the imported meshes don't sit as exported"
	end
	for _, spec in ShopAsset.parts do
		local part = found[spec.name]
		-- whatever the importer hung on the part would cover its own look
		for _, child in part:GetChildren() do
			child:Destroy()
		end
		local cframe, size = ImportFit.place(spec, fit.turns[spec.name])
		local look = LOOKS[spec.name]
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Massless = true
		part.CastShadow = false
		part.Material = Enum.Material.SmoothPlastic
		part.Color = if look then look.color else Color3.new(1, 1, 1)
		part.Transparency = if look then look.transparency else 0
		part.TextureID = if look then "" else PlazaAsset.textureId
		part.Size = size
		part.CFrame = CFrame.new(-spec.offset) * cframe
		part.Parent = folder
	end
	return nil
end

function ShopMeshes.start()
	if ShopAsset.assetId == 0 then
		ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, "not uploaded")
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = FOLDER
	local why = "never tried"
	local backoff = 2
	for attempt = 1, ATTEMPTS do
		local root, err = load(ShopAsset.assetId)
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
		folder.Parent = ReplicatedStorage
		print(`[ShopMeshes] loaded {#folder:GetChildren()} shop meshes`)
	else
		folder:Destroy()
		warn(`[ShopMeshes] couldn't load asset {ShopAsset.assetId}: {why}`)
		ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, why)
	end
end

return ShopMeshes
