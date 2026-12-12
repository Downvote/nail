--!strict
-- Dresses the plaza (Server.Systems.Plaza) in its meshes (Shared.PlazaAsset):
-- the ground, walls, stalls, gate and cliffs (tools/plaza/build.py), which
-- wear the workshop's texture atlas, and the props Meshy made
-- (tools/plaza/meshy_props.py), each in its own maps (the SurfaceAppearance
-- of its name in ReplicatedStorage.PlazaLooks), cloned to every spot
-- Shared.PlazaData stands one. Whatever turn Roblox's importer gave the
-- parts is worked out and undone (Server.Util.ImportFit), so each mesh lands
-- where it was exported. Once a model is in, the plain parts it covers (their
-- "Cover" attribute) go invisible; players still walk on them, never on the
-- meshes. The plaza is lit by the sky, so the meshes cast shadows.
--
-- Roblox loads the models only if the experience's owner may use them:
-- publish under the account that uploaded them (Studio signed in as that
-- account also works). A model that can't be loaded leaves the plain parts
-- it would cover, and Workspace.Plaza gets an attribute saying why
-- (EnvMeshError or PropMeshError).

local AssetService = game:GetService("AssetService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local PlazaAsset = require(Shared.PlazaAsset)
local PlazaData = require(Shared.PlazaData)
local PlazaLayout = require(Shared.PlazaLayout)
local ImportFit = require(script.Parent.Parent.Util.ImportFit)

local ORIGIN = CFrame.new(PlazaLayout.ORIGIN)
local LOOKS = "PlazaLooks"
local ATTEMPTS = 4

local PlazaAssetSystem = {}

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

local function meshPartsOf(root: Instance): { MeshPart }
	local found: { MeshPart } = {}
	for _, inst in root:GetDescendants() do
		if inst:IsA("MeshPart") then
			table.insert(found, inst)
		end
	end
	return found
end

-- The uploaded parts by their spec. Roblox names each MeshPart after its
-- mesh in the FBX; should it not, the parts are told apart by their
-- proportions, which import may scale and turn but keeps.
local function match(
	meshParts: { MeshPart },
	specs: { ImportFit.Exported }
): ({ [string]: MeshPart }?, string?)
	if #meshParts ~= #specs then
		return nil, `expected {#specs} MeshParts, found {#meshParts}`
	end
	local found: { [string]: MeshPart } = {}
	for _, part in meshParts do
		found[part.Name] = part
	end
	local named = true
	for _, spec in specs do
		named = named and found[spec.name] ~= nil
	end
	if named then
		return found, nil
	end
	table.clear(found)
	local taken: { [MeshPart]: boolean } = {}
	for _, spec in specs do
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
	warn("[PlazaAsset] the uploaded parts were renamed; matched them by shape")
	return found, nil
end

-- How the importer turned the parts, so each can be put back as exported.
local function fitOf(
	what: string,
	specs: { ImportFit.Exported },
	found: { [string]: MeshPart }
): ImportFit.Fit
	local imported: { [string]: ImportFit.Imported } = {}
	for _, spec in specs do
		local part = found[spec.name]
		imported[spec.name] = { cframe = part.CFrame, size = part.Size }
	end
	local fit = ImportFit.fit(specs, imported)
	print(
		`[PlazaAsset] the import turned the {what} {ImportFit.describe(fit.whole)} and scaled it {string.format(
			"%.4f",
			fit.scale
		)} (miss {string.format("%.4f", fit.miss)})`
	)
	if not fit.square or fit.miss > 0.02 then
		warn(`[PlazaAsset] the imported {what} don't sit as exported; they may look wrong`)
	end
	return fit
end

-- Shown, never collided with, and casting shadows.
local function dress(part: MeshPart)
	-- whatever the importer hung on the part would cover its own look
	for _, child in part:GetChildren() do
		child:Destroy()
	end
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = true
	part.Transparency = 0
	part.Material = Enum.Material.SmoothPlastic
	part.Color = Color3.new(1, 1, 1)
end

-- The ground, walls, stalls, gate and cliffs, in the workshop's atlas.
local function placeEnv(root: Instance, into: Instance): string?
	local found, err = match(meshPartsOf(root), PlazaAsset.env)
	if not found then
		return err
	end
	local fit = fitOf("environment", PlazaAsset.env, found)
	local model = Instance.new("Model")
	model.Name = "Meshes"
	for _, spec in PlazaAsset.env do
		local part = found[spec.name]
		dress(part)
		part.TextureID = PlazaAsset.textureId
		local cframe, size = ImportFit.place(spec, fit.turns[spec.name])
		part.Name = spec.name
		part.Size = size
		part.CFrame = ORIGIN * cframe
		part.Parent = model
	end
	model.Parent = into
	return nil
end

-- Every prop, each in its own maps, wherever the plaza stands one: its
-- mesh's middle sits where it did over its foot, scaled with the prop.
local function placeProps(root: Instance, into: Instance): string?
	local specs: { PlazaAsset.Prop } = {}
	for _, spec in PlazaAsset.props do
		table.insert(specs, spec)
	end
	table.sort(specs, function(a, b)
		return a.name < b.name
	end)
	local found, err = match(meshPartsOf(root), specs)
	if not found then
		return err
	end
	local fit = fitOf("props", specs, found)
	local looks = ReplicatedStorage:FindFirstChild(LOOKS)
	for _, spec in specs do
		local part = found[spec.name]
		dress(part)
		part.Name = spec.name
		local look = looks and looks:FindFirstChild(spec.name)
		if look and look:IsA("SurfaceAppearance") then
			look:Clone().Parent = part
		else
			warn(`[PlazaAsset] no {LOOKS}.{spec.name}; that prop shows untextured`)
		end
	end
	local model = Instance.new("Model")
	model.Name = "Props"
	for _, prop in PlazaData.props do
		local spec = PlazaAsset.props[prop.id]
		if not spec then
			warn(`[PlazaAsset] no uploaded prop {prop.id}`)
			continue
		end
		local turn = fit.turns[spec.name]
		local _, size = ImportFit.place(spec, turn)
		local centre = (spec.min + spec.max) / 2 - spec.offset
		local part = found[spec.name]:Clone()
		part.Size = size * prop.scale
		part.CFrame = ORIGIN * prop.cf * CFrame.new(centre * prop.scale) * turn
		part.Parent = model
	end
	model.Parent = into
	return nil
end

-- The plain parts a model covers go invisible; players still walk on them.
local function uncover(plaza: Instance, kind: string)
	for _, inst in plaza:GetDescendants() do
		if inst:IsA("BasePart") and inst:GetAttribute("Cover") == kind then
			inst.Transparency = 1
			inst.CastShadow = false
		end
	end
end

local function bring(
	plaza: Instance,
	kind: string,
	id: number,
	place: (Instance, Instance) -> string?,
	errorAttribute: string
)
	local why = "never tried"
	local backoff = 2
	for attempt = 1, ATTEMPTS do
		local root, err = load(id)
		if root then
			local ok, bad = pcall(place, root, plaza)
			root:Destroy()
			if ok and not bad then
				uncover(plaza, kind)
				print(`[PlazaAsset] dressed the plaza in its {kind} meshes`)
				return
			end
			-- a model of the wrong shape won't come right by asking again
			why = if ok then bad or "unreadable" else `placing it failed: {bad}`
			break
		end
		why = err or "nothing came back"
		if attempt < ATTEMPTS then
			task.wait(backoff)
			backoff *= 2
		end
	end
	warn(`[PlazaAsset] couldn't load asset {id}: {why}; the plaza keeps its plain parts`)
	plaza:SetAttribute(errorAttribute, why)
end

function PlazaAssetSystem.start()
	local plaza = Workspace:WaitForChild("Plaza", 30)
	if not plaza then
		warn("[PlazaAsset] no Workspace.Plaza to dress")
		return
	end
	task.spawn(bring, plaza, "env", PlazaAsset.envAssetId, placeEnv, "EnvMeshError")
	bring(plaza, "prop", PlazaAsset.propsAssetId, placeProps, "PropMeshError")
end

return PlazaAssetSystem
