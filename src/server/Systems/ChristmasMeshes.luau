--!strict
-- Loads the courtyard's Christmas set (Shared.ChristmasAsset,
-- tools/christmas): snow on the roofs, walls and paving, the tree, the
-- garlands and lights, the snowman and the rest, uploaded as one Model of
-- MeshParts in the courtyard's own frame. Whatever turn and scale the
-- importer gave the model is worked out and undone (Server.Util.ImportFit),
-- and the parts go into ReplicatedStorage.ChristmasMeshes as two Models,
-- `live` and `baked`: the same set for the place's own light and for the
-- even light CourtyardMesh shows the baked courtyard in. The bulbs and the
-- star are in both. Client.Controllers.Christmas puts up the one that goes
-- with your courtyard.
--
-- It loads only once it is Christmas (Logic/Season): at the start, or when
-- a test turns it on. Until then, and if it can't be loaded,
-- ReplicatedStorage's ChristmasMeshesError attribute says why there is no
-- set.

local AssetService = game:GetService("AssetService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local ChristmasAsset = require(ReplicatedStorage.Shared.ChristmasAsset)
local Season = require(ReplicatedStorage.Shared.Logic.Season)
local ImportFit = require(script.Parent.Parent.Util.ImportFit)

local FOLDER = "ChristmasMeshes"
local ERROR_ATTRIBUTE = "ChristmasMeshesError"
local ATTEMPTS = 4

local ChristmasMeshes = {}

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
	for _, spec in ChristmasAsset.parts do
		local part = found[spec.name]
		if not part then
			return `the model has no MeshPart named {spec.name}`
		end
		imported[spec.name] = { cframe = part.CFrame, size = part.Size }
	end
	local fit = ImportFit.fit(ChristmasAsset.parts, imported)
	print(
		`[ChristmasMeshes] the import turned the model {ImportFit.describe(fit.whole)} and scaled it {string.format(
			"%.4f",
			fit.scale
		)} (miss {string.format("%.4f", fit.miss)})`
	)
	if not fit.square or fit.miss > 0.02 then
		return "the imported meshes don't sit as exported"
	end
	local copies: { [string]: Model } = {}
	for _, name in { "live", "baked" } do
		local model = Instance.new("Model")
		model.Name = name
		model.WorldPivot = CFrame.identity
		copies[name] = model
	end
	for _, spec in ChristmasAsset.parts do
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
		part.CFrame = cframe
		if spec.kind == "Glow" then
			part.Material = Enum.Material.Neon
			part.Color = spec.glow or Color3.new(1, 1, 1)
			part.TextureID = ""
			part.CastShadow = false
		else
			part.Material = Enum.Material.SmoothPlastic
			part.Color = Color3.new(1, 1, 1)
			part.TextureID = ChristmasAsset.pictures[spec.sheet]
			part.CastShadow = spec.look == "live"
		end
		part:SetAttribute("Sheet", spec.sheet)
		if spec.look == "both" then
			part:Clone().Parent = copies.baked
			part.Parent = copies.live
		else
			part.Parent = copies[spec.look]
		end
	end
	for _, model in copies do
		model.Parent = folder
	end
	return nil
end

local function put()
	local folder = Instance.new("Folder")
	folder.Name = FOLDER
	local why = "never tried"
	local backoff = 2
	for attempt = 1, ATTEMPTS do
		local root, err = load(ChristmasAsset.assetId)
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
		ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, nil)
		print("[ChristmasMeshes] loaded the courtyard's Christmas set")
	else
		folder:Destroy()
		warn(`[ChristmasMeshes] couldn't load asset {ChristmasAsset.assetId}: {why}`)
		ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, why)
	end
end

function ChristmasMeshes.start()
	if ChristmasAsset.assetId == 0 then
		ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, "not uploaded")
		return
	end
	if not Season.christmas(Workspace:GetServerTimeNow()) then
		ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, "it isn't Christmas")
		-- a test may still turn it on (Systems/Season)
		repeat
			Workspace:GetAttributeChangedSignal("Christmas"):Wait()
		until Season.christmas(Workspace:GetServerTimeNow())
	end
	put()
end

return ChristmasMeshes
