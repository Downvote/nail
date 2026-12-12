--!strict
-- Loads every hammer as painted meshes (Shared.HammerMesh): each hammer's
-- head and handle, uploaded side by side as one Model of MeshParts.
-- Whatever turn and scale the importer gave them is worked out and undone
-- (Server.Util.ImportFit), and each goes into
-- ReplicatedStorage[HammerMesh folder] sized and turned so its corners sit
-- where they were exported, moved by its hammer's origin into hammer space
-- (the middle of the head at the origin, +Z down the handle), for every
-- client to clone (Client.HammerModel). The atlases' SurfaceAppearances are
-- built by Rojo into ReplicatedStorage.HammerLooks.
--
-- If the model can't be loaded (the place isn't published under the
-- account that uploaded it, say), ReplicatedStorage gets a
-- HammerMeshesError attribute saying why, and hammers keep their
-- part-built designs.

local AssetService = game:GetService("AssetService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HammerMesh = require(ReplicatedStorage.Shared.HammerMesh)
local ImportFit = require(script.Parent.Parent.Util.ImportFit)

local FOLDER = "HammerMeshes"
local ERROR_ATTRIBUTE = "HammerMeshesError"
local ATTEMPTS = 4

local HammerMeshes = {}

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

local function prepare(root: Instance): (Folder?, string?)
	local found: { [string]: MeshPart } = {}
	for _, inst in root:GetDescendants() do
		if inst:IsA("MeshPart") then
			found[inst.Name] = inst
		end
	end
	local imported: { [string]: ImportFit.Imported } = {}
	for _, spec in HammerMesh.parts do
		local part = found[spec.name]
		if not part then
			return nil, `the model has no MeshPart named {spec.name}`
		end
		imported[spec.name] = { cframe = part.CFrame, size = part.Size }
	end
	local fit = ImportFit.fit(HammerMesh.parts, imported)
	print(
		`[HammerMeshes] the import turned the model {ImportFit.describe(fit.whole)} and scaled it {string.format(
			"%.4f",
			fit.scale
		)} (miss {string.format("%.4f", fit.miss)})`
	)
	if not fit.square or fit.miss > 0.02 then
		return nil, "the imported meshes don't sit as exported"
	end
	-- each part's hammer, for its origin
	local origin: { [string]: Vector3 } = {}
	for _, info in HammerMesh.hammers do
		origin[info.head] = info.origin
		origin[info.handle] = info.origin
	end
	local folder = Instance.new("Folder")
	folder.Name = FOLDER
	for _, spec in HammerMesh.parts do
		local part = found[spec.name]
		for _, child in part:GetChildren() do
			child:Destroy()
		end
		local cframe, size = ImportFit.place(spec, fit.turns[spec.name])
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Massless = true
		part.Transparency = 0
		part.Material = Enum.Material.SmoothPlastic
		part.Color = Color3.new(1, 1, 1)
		part.TextureID = ""
		part.Size = size
		part.CFrame = CFrame.new(-(origin[spec.name] or Vector3.zero)) * cframe
		part.Parent = folder
	end
	return folder, nil
end

function HammerMeshes.start()
	if HammerMesh.assetId == 0 then
		ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, "not uploaded")
		return
	end
	local why = "never tried"
	local backoff = 2
	for attempt = 1, ATTEMPTS do
		local root, err = load(HammerMesh.assetId)
		if root then
			local ok, folder, bad = pcall(prepare, root)
			root:Destroy()
			if not ok then
				bad = `preparing it failed: {folder}`
				folder = nil
			end
			if folder then
				folder.Parent = ReplicatedStorage
				print(`[HammerMeshes] loaded the hammer meshes ({#HammerMesh.parts})`)
				return
			end
			why = bad or "unreadable"
			break
		end
		why = err or "nothing came back"
		if attempt < ATTEMPTS then
			task.wait(backoff)
			backoff *= 2
		end
	end
	warn(`[HammerMeshes] couldn't load asset {HammerMesh.assetId}: {why}`)
	ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, why)
end

return HammerMeshes
