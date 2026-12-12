--!strict
-- Loads every boss as painted meshes (Shared.BossMesh): one uploaded Model
-- per boss, every chunk of every part a MeshPart. Whatever turn and scale
-- the importer gave a model is worked out and undone (Server.Util.ImportFit),
-- and each chunk goes into ReplicatedStorage.BossMeshes.<boss> sized and
-- turned so its corners sit where they were exported, in boss space (feet
-- on y = 0, facing -Z), for every client to clone and pose
-- (Client.Controllers.BossController). The texture sets' SurfaceAppearances
-- are built by Rojo into ReplicatedStorage.BossLooks.
--
-- If a model can't be loaded (the place isn't published under the account
-- that uploaded it, say), ReplicatedStorage gets a BossMeshesError attribute
-- saying why, and that boss's fight goes on without the boss on screen.

local AssetService = game:GetService("AssetService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BossMesh = require(ReplicatedStorage.Shared.BossMesh)
local Config = require(ReplicatedStorage.Shared.Config)
local ImportFit = require(script.Parent.Parent.Util.ImportFit)

local FOLDER = "BossMeshes"
local ERROR_ATTRIBUTE = "BossMeshesError"
local ATTEMPTS = 4

local BossMeshes = {}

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

-- A boss's chunks, fitted and placed in boss space, into `into`.
local function prepare(root: Instance, id: string, into: Folder): string?
	local info = BossMesh[id]
	local found: { [string]: MeshPart } = {}
	for _, inst in root:GetDescendants() do
		if inst:IsA("MeshPart") then
			found[inst.Name] = inst
		end
	end
	local specs: { ImportFit.Exported } = {}
	for _, part in info.parts do
		for _, chunk in part.chunks do
			table.insert(specs, { name = chunk.mesh, min = chunk.min, max = chunk.max })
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
		`[BossMeshes] the import turned {id} {ImportFit.describe(fit.whole)} and scaled it {string.format(
			"%.4f",
			fit.scale
		)} (miss {string.format("%.4f", fit.miss)})`
	)
	if not fit.square or fit.miss > 0.02 then
		return "the imported meshes don't sit as exported"
	end
	local folder = Instance.new("Folder")
	folder.Name = id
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
		part.CastShadow = true
		part.Transparency = 0
		part.Material = Enum.Material.SmoothPlastic
		part.Color = Color3.new(1, 1, 1)
		part.TextureID = ""
		part.Size = size
		part.CFrame = cframe
		part.Parent = folder
	end
	folder.Parent = into
	return nil
end

-- One boss, tried a few times: nil once its chunks are in `into`, or why not.
local function loadBoss(id: string, asset: number, into: Folder): string?
	local why = "never tried"
	local backoff = 2
	for attempt = 1, ATTEMPTS do
		local root, err = load(asset)
		if root then
			local ok, bad = pcall(prepare, root, id, into)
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

function BossMeshes.start()
	local folder = Instance.new("Folder")
	folder.Name = FOLDER
	-- clients wait for it; bosses appear in it as they load
	folder.Parent = ReplicatedStorage
	if not Config.BOSSES_ENABLED then
		return -- no boss can come up, so none is loaded
	end
	local problems: { string } = {}
	local main = coroutine.running()
	local waiting = 0
	for id, info in BossMesh do
		if info.assetId == 0 then
			table.insert(problems, `{id} not uploaded`)
			continue
		end
		waiting += 1
		task.spawn(function()
			local why = loadBoss(id, info.assetId, folder)
			if why then
				warn(`[BossMeshes] couldn't load {id} (asset {info.assetId}): {why}`)
				table.insert(problems, `{id}: {why}`)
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
	print(`[BossMeshes] loaded {#folder:GetChildren()} bosses`)
	if #problems > 0 then
		ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, table.concat(problems, "; "))
	end
end

return BossMeshes
