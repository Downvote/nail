--!strict
-- Loads the pieces built hammers are put together from (Shared.SocketMesh):
-- the sockets, one per kind of material, and the handles cut short to go
-- under another hammer's head, uploaded as one Model of MeshParts. Whatever
-- turn and scale the importer gave the model is worked out and undone
-- (Server.Util.ImportFit), and each part goes into
-- ReplicatedStorage.SocketMeshes sized and turned as exported, moved back
-- by its export offset: a socket with its top centre at the origin (+Z
-- down), a trimmed handle in its hammer's space, for every client to clone
-- (Client.HammerModel). The fittings' SurfaceAppearances are built by Rojo
-- into ReplicatedStorage.SocketLooks.
--
-- If the model can't be loaded, ReplicatedStorage gets a SocketMeshesError
-- attribute saying why, and built hammers go together without sockets,
-- each handle uncut.

local AssetService = game:GetService("AssetService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local SocketMesh = require(ReplicatedStorage.Shared.SocketMesh)
local ImportFit = require(script.Parent.Parent.Util.ImportFit)

local FOLDER = "SocketMeshes"
local ERROR_ATTRIBUTE = "SocketMeshesError"
local ATTEMPTS = 4

local SocketMeshes = {}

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
	for _, spec in SocketMesh.parts do
		local part = found[spec.name]
		if not part then
			return `the model has no MeshPart named {spec.name}`
		end
		imported[spec.name] = { cframe = part.CFrame, size = part.Size }
	end
	local fit = ImportFit.fit(SocketMesh.parts, imported)
	print(
		`[SocketMeshes] the import turned the model {ImportFit.describe(fit.whole)} and scaled it {string.format(
			"%.4f",
			fit.scale
		)} (miss {string.format("%.4f", fit.miss)})`
	)
	if not fit.square or fit.miss > 0.02 then
		return "the imported meshes don't sit as exported"
	end
	for _, spec in SocketMesh.parts do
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
		part.CastShadow = true
		part.Transparency = 0
		part.Material = Enum.Material.SmoothPlastic
		part.Color = Color3.new(1, 1, 1)
		part.TextureID = ""
		part.Size = size
		part.CFrame = CFrame.new(-spec.offset) * cframe
		part.Parent = folder
	end
	return nil
end

function SocketMeshes.start()
	if Config.BASIC_HAMMER then
		return -- every hammer is the basic hammer, worn in slab looks
	end
	if SocketMesh.assetId == 0 then
		ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, "not uploaded")
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = FOLDER
	local why = "never tried"
	local backoff = 2
	for attempt = 1, ATTEMPTS do
		local root, err = load(SocketMesh.assetId)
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
		print(`[SocketMeshes] loaded {#folder:GetChildren()} socket and trimmed-handle meshes`)
	else
		folder:Destroy()
		warn(`[SocketMeshes] couldn't load asset {SocketMesh.assetId}: {why}`)
		ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, why)
	end
end

return SocketMeshes
