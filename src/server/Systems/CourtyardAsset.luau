--!strict
-- Loads the courtyard: the smithy, the hall, the yard and the gate built
-- whole in 3D (tools/courtyard) and uploaded as a Model of MeshParts plus a
-- texture atlas (Shared.CourtyardAsset). Whatever turn and scale Roblox's
-- importer gave the parts is worked out and undone (Server.Util.ImportFit),
-- so each part is sized and placed to put its mesh's corners back where
-- they were exported, round the bench's origin. Solid parts wear the atlas.
-- Under Config.COURTYARD_LIGHT "future" the model is the one uploaded
-- without its bake (CourtyardAsset.plainAssetId): the place's own light,
-- the sun's shadows (its parts cast them) and the lamps and forge,
-- which the client hangs real lights at. Under "baked" (or while the plain model isn't
-- uploaded), the sky, the sun and the lamps are baked into the corner
-- colours (tools/courtyard/bake.py), so the courtyard casts no shadows.
-- Glowing parts (fire, lantern glass) are Neon in their colour. The result
-- goes to ReplicatedStorage.CourtyardModel, its Light attribute saying
-- which ("future" or "baked"), for every client to clone round its own
-- bench (Client.Controllers.CourtyardMesh), which also sets the light it
-- is meant for.
--
-- Roblox loads the model only if the experience's owner may use it: publish
-- under the account that uploaded it (Studio signed in as that account
-- also works). If it can't be loaded, ReplicatedStorage gets a
-- CourtyardModelError attribute saying why, and clients keep the
-- part-built courtyard.

local AssetService = game:GetService("AssetService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local CourtyardAsset = require(ReplicatedStorage.Shared.CourtyardAsset)
local ImportFit = require(script.Parent.Parent.Util.ImportFit)

local MODEL_NAME = "CourtyardModel"
local ERROR_ATTRIBUTE = "CourtyardModelError"
local ATTEMPTS = 4

local CourtyardAssetSystem = {}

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

-- The uploaded parts by their spec. Roblox names each MeshPart after its
-- mesh in the FBX; should it not, the parts are told apart by their
-- proportions, which import may scale and turn but keeps.
local function match(meshParts: { MeshPart }): ({ [string]: MeshPart }?, string?)
	if #meshParts ~= #CourtyardAsset.parts then
		return nil, `expected {#CourtyardAsset.parts} MeshParts, found {#meshParts}`
	end
	local found: { [string]: MeshPart } = {}
	for _, spec in CourtyardAsset.parts do
		for _, part in meshParts do
			if part.Name == spec.name then
				found[spec.name] = part
			end
		end
	end
	local named = 0
	for _ in found do
		named += 1
	end
	if named == #CourtyardAsset.parts then
		return found, nil
	end
	table.clear(found)
	local taken: { [MeshPart]: boolean } = {}
	for _, spec in CourtyardAsset.parts do
		local want = ImportFit.shape(spec.max - spec.min)
		local best: MeshPart? = nil
		local bestMiss = math.huge
		for _, part in meshParts do
			local miss = (ImportFit.shape(ImportFit.extents(part.CFrame, part.Size)) - want).Magnitude
			if not taken[part] and miss < bestMiss then
				best, bestMiss = part, miss
			end
		end
		if not best or bestMiss > 0.01 then
			return nil, `no uploaded part has the shape of {spec.name}`
		end
		taken[best] = true
		found[spec.name] = best
	end
	warn("[CourtyardAsset] the uploaded parts were renamed; matched them by shape")
	return found, nil
end

local function prepare(root: Instance, live: boolean): (Model?, string?)
	local meshParts: { MeshPart } = {}
	for _, inst in root:GetDescendants() do
		if inst:IsA("MeshPart") then
			table.insert(meshParts, inst)
		end
	end
	local found, err = match(meshParts)
	if not found then
		return nil, err
	end
	-- the importer may have turned, scaled and moved the parts: work out how,
	-- so each can be put back where it was exported (Server.Util.ImportFit)
	local imported: { [string]: ImportFit.Imported } = {}
	for _, spec in CourtyardAsset.parts do
		local part = found[spec.name]
		imported[spec.name] = { cframe = part.CFrame, size = part.Size }
		print(
			`[CourtyardAsset] imported {spec.name}: size {part.Size}, at {part.CFrame.Position}, turned {ImportFit.describe(
				part.CFrame
			)}`
		)
	end
	local fit = ImportFit.fit(CourtyardAsset.parts, imported)
	print(
		`[CourtyardAsset] the import turned the model {ImportFit.describe(fit.whole)} and scaled it {string.format(
			"%.4f",
			fit.scale
		)} (miss {string.format("%.4f", fit.miss)})`
	)
	if not fit.square then
		warn(
			"[CourtyardAsset] an imported part isn't square to the axes; the courtyard may look wrong"
		)
	end
	if fit.miss > 0.02 then
		warn(
			"[CourtyardAsset] the imported parts don't sit as exported; the courtyard may look wrong"
		)
	end
	local model = Instance.new("Model")
	model.Name = MODEL_NAME
	for _, spec in CourtyardAsset.parts do
		local part = found[spec.name]
		-- whatever the importer hung on the part (a SurfaceAppearance) would
		-- cover the atlas
		for _, child in part:GetChildren() do
			child:Destroy()
		end
		local cframe, size = ImportFit.place(spec, fit.turns[spec.name])
		part.Name = spec.name
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Transparency = 0
		-- under the live light it casts the sun's and the lamps' shadows;
		-- baked, its shadows are in its colours. Fire and glass never do (a
		-- lantern's light sits inside its glass).
		part.CastShadow = live and spec.kind ~= "Glow"
		if spec.kind == "Glow" then
			-- its corners are greys that shade it within its colour
			part.Material = Enum.Material.Neon
			part.Color = spec.glow or Color3.new(1, 1, 1)
			part.TextureID = ""
		else
			-- the atlas carries the colour; the corners' baked light tints it
			part.Material = Enum.Material.SmoothPlastic
			part.Color = Color3.new(1, 1, 1)
			part.TextureID = CourtyardAsset.textureId
		end
		part.Size = size
		part.CFrame = cframe
		part.Parent = model
	end
	model.WorldPivot = CFrame.identity
	model:SetAttribute("Light", if live then "future" else "baked")
	return model, nil
end

function CourtyardAssetSystem.start()
	local live = Config.COURTYARD_LIGHT == "future" and CourtyardAsset.plainAssetId ~= 0
	local id = if live then CourtyardAsset.plainAssetId else CourtyardAsset.assetId
	local why = "never tried"
	local backoff = 2
	for attempt = 1, ATTEMPTS do
		local root, err = load(id)
		if root then
			local ok, model, bad = pcall(prepare, root, live)
			root:Destroy()
			if not ok then
				bad = `preparing it failed: {model}`
				model = nil
			end
			if model then
				-- clients count its pieces in (Client.Controllers.Loader): it
				-- arrives before they do
				model:SetAttribute("Expected", #model:GetDescendants())
				model.Parent = ReplicatedStorage
				print(`[CourtyardAsset] loaded the courtyard ({#CourtyardAsset.parts} meshes)`)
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
	warn(`[CourtyardAsset] couldn't load asset {id}: {why}`)
	ReplicatedStorage:SetAttribute(ERROR_ATTRIBUTE, why)
end

return CourtyardAssetSystem
