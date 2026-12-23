--!strict
-- Loads the sandbox's block shapes (Shared.SandboxAsset, made by
-- tools/sandbox/block.py): plain cubes, half blocks, stairs and posts, each
-- once per place on a sheet of tiles. The importer's turn and scale are
-- worked out and undone (Server.Util.ImportFit), and each goes into
-- ReplicatedStorage[SandboxSkin.MESHES] standing where it sits round its
-- cell's middle, for clients to clone (Shared.SandboxSkin).
--
-- If they can't be loaded, ReplicatedStorage gets a SandboxMeshesError
-- attribute saying why and blocks stay plain coloured parts.

local AssetService = game:GetService("AssetService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local SandboxAsset = require(ReplicatedStorage.Shared.SandboxAsset)
local SandboxSkin = require(ReplicatedStorage.Shared.SandboxSkin)
local ImportFit = require(script.Parent.Parent.Util.ImportFit)

local ATTEMPTS = 4

local SandboxMeshes = {}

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
	for _, spec in SandboxAsset.parts do
		local part = found[spec.name]
		if not part then
			return nil, `the model has no MeshPart named {spec.name}`
		end
		imported[spec.name] = { cframe = part.CFrame, size = part.Size }
	end
	local fit = ImportFit.fit(SandboxAsset.parts, imported)
	print(
		`[SandboxMeshes] the import turned the model {ImportFit.describe(fit.whole)} and scaled it {string.format(
			"%.4f",
			fit.scale
		)} (miss {string.format("%.4f", fit.miss)})`
	)
	if not fit.square or fit.miss > 0.02 then
		return nil, "the imported meshes don't sit as exported"
	end
	local folder = Instance.new("Folder")
	folder.Name = SandboxSkin.MESHES
	for _, spec in SandboxAsset.parts do
		local part = found[spec.name]
		for _, child in part:GetChildren() do
			child:Destroy()
		end
		local cframe, size = ImportFit.place(spec, fit.turns[spec.name])
		part.Anchored = true
		part.CanTouch = false
		part.CanCollide = true
		part.Transparency = 0
		part.Material = Enum.Material.SmoothPlastic
		part.Color = Color3.new(1, 1, 1)
		part.TextureID = ""
		part.Size = size
		-- exported in a row of its own; stood in its cell instead
		part.CFrame = CFrame.new(spec.offset) * cframe.Rotation
		part.Parent = folder
	end
	return folder, nil
end

function SandboxMeshes.start()
	if not Config.SANDBOX_ENABLED then
		return
	end
	if SandboxAsset.assetId == 0 then
		ReplicatedStorage:SetAttribute(SandboxSkin.MESHES_ERROR, "not uploaded")
		return
	end
	local why = "never tried"
	local backoff = 2
	for attempt = 1, ATTEMPTS do
		local root, err = load(SandboxAsset.assetId)
		if root then
			local ok, folder, bad = pcall(prepare, root)
			root:Destroy()
			if not ok then
				bad = `preparing it failed: {folder}`
				folder = nil
			end
			if folder then
				folder:SetAttribute("Expected", #folder:GetChildren())
				folder.Parent = ReplicatedStorage
				print(`[SandboxMeshes] loaded the block shapes ({#SandboxAsset.parts})`)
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
	warn(`[SandboxMeshes] couldn't load asset {SandboxAsset.assetId}: {why}`)
	ReplicatedStorage:SetAttribute(SandboxSkin.MESHES_ERROR, why)
end

return SandboxMeshes
