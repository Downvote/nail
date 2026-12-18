--!strict
-- Loads every hammer as painted meshes (Shared.HammerMesh): each hammer's
-- head and handle, uploaded side by side in a few Models of MeshParts.
-- Whatever turn and scale the importer gave each model is worked out and
-- undone (Server.Util.ImportFit), and each part goes into
-- ReplicatedStorage[HammerMesh folder] sized and turned so its corners sit
-- where they were exported, moved by its hammer's origin into hammer space
-- (the middle of the head at the origin, +Z down the handle), for every
-- client to clone (Client.HammerModel). The atlases' SurfaceAppearances are
-- built by Rojo into ReplicatedStorage.HammerLooks.
--
-- If a model can't be loaded (the place isn't published under the
-- account that uploaded it, say), ReplicatedStorage gets a
-- HammerMeshesError attribute saying why, and that model's hammers keep
-- their part-built designs.

local AssetService = game:GetService("AssetService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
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

-- Model k's parts, fitted and placed in hammer space, into `folder`.
local function prepare(root: Instance, k: number, folder: Folder): string?
	local found: { [string]: MeshPart } = {}
	for _, inst in root:GetDescendants() do
		if inst:IsA("MeshPart") then
			found[inst.Name] = inst
		end
	end
	local specs: { HammerMesh.Part } = {}
	for _, spec in HammerMesh.parts do
		if spec.model == k then
			table.insert(specs, spec)
		end
	end
	local imported: { [string]: ImportFit.Imported } = {}
	for _, spec in specs do
		local part = found[spec.name]
		if not part then
			return `the model has no MeshPart named {spec.name}`
		end
		imported[spec.name] = { cframe = part.CFrame, size = part.Size }
	end
	local fit = ImportFit.fit(specs, imported)
	print(
		`[HammerMeshes] the import turned model {k} {ImportFit.describe(fit.whole)} and scaled it {string.format(
			"%.4f",
			fit.scale
		)} (miss {string.format("%.4f", fit.miss)})`
	)
	if not fit.square or fit.miss > 0.02 then
		return "the imported meshes don't sit as exported"
	end
	-- each part's hammer, for its origin
	local origin: { [string]: Vector3 } = {}
	for _, info in HammerMesh.hammers do
		origin[info.head] = info.origin
		origin[info.handle] = info.origin
	end
	for _, spec in specs do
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
	return nil
end

-- One model, tried a few times: nil once its parts are in `folder`, or
-- why they aren't.
local function loadModel(k: number, id: number, folder: Folder): string?
	local why = "never tried"
	local backoff = 2
	for attempt = 1, ATTEMPTS do
		local root, err = load(id)
		if root then
			local ok, bad = pcall(prepare, root, k, folder)
			root:Destroy()
			if not ok then
				return `preparing it failed: {bad}`
			end
			return bad
		end
		why = err or "nothing came back"
		if attempt < ATTEMPTS then
			task.wait(backoff)
			backoff *= 2
		end
	end
	return why
end

function HammerMeshes.start()
	if Config.BASIC_HAMMER then
		return -- every hammer is the basic hammer, worn in slab looks
	end
	local folder = Instance.new("Folder")
	folder.Name = FOLDER
	local problems: { string } = {}
	-- the models load side by side; this thread waits for the last
	local main = coroutine.running()
	local waiting = 0
	for k, id in HammerMesh.assetIds do
		if id == 0 then
			table.insert(problems, `model {k} not uploaded`)
			continue
		end
		waiting += 1
		task.spawn(function()
			local why = loadModel(k, id, folder)
			if why then
				warn(`[HammerMeshes] couldn't load model {k} (asset {id}): {why}`)
				table.insert(problems, `model {k}: {why}`)
			end
			waiting -= 1
			if waiting == 0 and coroutine.status(main) == "suspended" then
				task.spawn(main)
			end
		end)
	end
	if waiting > 0 then
		coroutine.yield()
	end
	local loaded = #folder:GetChildren()
	if loaded > 0 then
		-- clients count its pieces in (Client.Controllers.Loader): it
		-- arrives before they do
		folder:SetAttribute("Expected", #folder:GetDescendants())
		folder.Parent = ReplicatedStorage
		print(`[HammerMeshes] loaded {loaded} of {#HammerMesh.parts} hammer meshes`)
	else
		folder:Destroy()
	end
	if #problems > 0 then
		ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, table.concat(problems, "; "))
	end
end

return HammerMeshes
