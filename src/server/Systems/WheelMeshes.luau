--!strict
-- Loads the Daily Wheel's model (Shared.WheelAsset, tools/wheel/wheel.py):
-- the turning face, the bulb ring, the bulbs, the stand and the pointer,
-- uploaded as one Model of MeshParts. Whatever turn and scale the importer
-- gave the model is worked out and undone (Server.Util.ImportFit), and each
-- part goes into ReplicatedStorage.WheelMeshes where it was exported (the
-- hub on the origin, the front toward +Z), wearing the wheel atlas, for
-- the wheel page to clone into its ViewportFrame (Screens.WheelPage).
--
-- If the model can't be loaded, ReplicatedStorage gets a WheelMeshesError
-- attribute saying why, and the page keeps its flat wheel.

local AssetService = game:GetService("AssetService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WheelAsset = require(ReplicatedStorage.Shared.WheelAsset)
local ImportFit = require(script.Parent.Parent.Util.ImportFit)

local FOLDER = "WheelMeshes"
local ERROR_ATTRIBUTE = "WheelMeshesError"
local ATTEMPTS = 4

local WheelMeshes = {}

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
	for _, spec in WheelAsset.parts do
		local part = found[spec.name]
		if not part then
			return `the model has no MeshPart named {spec.name}`
		end
		imported[spec.name] = { cframe = part.CFrame, size = part.Size }
	end
	local fit = ImportFit.fit(WheelAsset.parts, imported)
	print(
		`[WheelMeshes] the import turned the model {ImportFit.describe(fit.whole)} and scaled it {string.format(
			"%.4f",
			fit.scale
		)} (miss {string.format("%.4f", fit.miss)})`
	)
	if not fit.square or fit.miss > 0.02 then
		return "the imported meshes don't sit as exported"
	end
	for _, spec in WheelAsset.parts do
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
		part.Transparency = 0
		part.TextureID = WheelAsset.textureId
		part.Size = size
		part.CFrame = CFrame.new(-spec.offset) * cframe
		part.Parent = folder
	end
	return nil
end

function WheelMeshes.start()
	if WheelAsset.assetId == 0 then
		ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, "not uploaded")
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = FOLDER
	local why = "never tried"
	local backoff = 2
	for attempt = 1, ATTEMPTS do
		local root, err = load(WheelAsset.assetId)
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
		print(`[WheelMeshes] loaded {#folder:GetChildren()} wheel meshes`)
	else
		folder:Destroy()
		warn(`[WheelMeshes] couldn't load asset {WheelAsset.assetId}: {why}`)
		ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, why)
	end
end

return WheelMeshes
