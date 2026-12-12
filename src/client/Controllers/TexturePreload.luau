--!strict
-- Loads the paint a run needs before it is shown. The run keeps the next
-- Config.MATERIAL_QUEUE materials rolled ahead (RunState.upcoming): as each
-- joins the queue its slab's maps, and the maps of the hammer it drops, are
-- fetched by content id (Shared.LookMaps), the slab on the bench first and
-- then the queue in order. Fetching by id loads the images whatever
-- ContentProvider makes of a SurfaceAppearance itself. The equipped
-- hammer's maps, and the slabs a fresh run is likely to open on, are
-- fetched as soon as the player joins.
--
-- StationRenderer asks `ready` before the next slab drops in, and holds it
-- back (as long as it can still land before the hammer swings) until its
-- maps have loaded.

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local HammerMesh = require(Shared.HammerMesh)
local LookMaps = require(Shared.LookMaps)
local Hammers = require(Shared.Logic.Hammers)
local Materials = require(Shared.Logic.Materials)
local State = require(script.Parent.Parent.State)

local TexturePreload = {}

-- a fresh run's first slab is at least this likely to be one of these
local OPENING = 0.01

local asked: { [string]: true } = {}

-- Fetches every id not asked for yet, in one go.
local function want(ids: { string }?)
	if not ids then
		return
	end
	local fresh: { string } = {}
	for _, id in ids do
		if not asked[id] then
			asked[id] = true
			table.insert(fresh, id)
		end
	end
	if #fresh == 0 then
		return
	end
	task.spawn(function()
		local ok, err = pcall(function()
			ContentProvider:PreloadAsync(fresh)
		end)
		if not ok then
			warn(`[TexturePreload] {err}`)
		end
	end)
end

local function slabMaps(materialId: string): { string }?
	-- endless levels share their base's look
	return LookMaps.slabs[string.match(materialId, "^([^+]+)") or materialId]
end

local function hammerMaps(templateId: string): { string }?
	local info = HammerMesh.hammers[templateId]
	return if info then LookMaps.hammers[info.atlas] else nil
end

local function bossMaps(materialId: string)
	for _, boss in Config.BOSSES do
		if boss.material == materialId then
			local prefix = `Boss_{boss.id}_`
			for name, ids in LookMaps.bosses do
				if string.sub(name, 1, #prefix) == prefix then
					want(ids)
				end
			end
		end
	end
end

-- A material's slab, then the hammer it drops (and its boss, if it has one).
local function material(materialId: string)
	want(slabMaps(materialId))
	local template = Hammers.forMaterial(materialId)
	if template then
		want(hammerMaps(template.id))
	end
	bossMaps(materialId)
end

-- Whether a material's slab maps have all come in (or failed for good):
-- true for a material with no painted slab.
function TexturePreload.ready(materialId: string): boolean
	local ids = slabMaps(materialId)
	if not ids then
		return true
	end
	want(ids)
	local ok, done = pcall(function()
		for _, id in ids do
			local status = ContentProvider:GetAssetFetchStatus(id)
			if status == Enum.AssetFetchStatus.Loading or status == Enum.AssetFetchStatus.None then
				return false
			end
		end
		return true
	end)
	-- if the status can't be read, never hold a slab back for it
	return not ok or done == true
end

local lastQueue = ""

-- The slab on the bench and the queue behind it, in order.
local function queued()
	local state = State.run
	if not state then
		return
	end
	local upcoming = state.upcoming or {}
	local key = state.material .. "|" .. table.concat(upcoming, ",")
	if key == lastQueue then
		return
	end
	lastQueue = key
	material(state.material)
	for _, id in upcoming do
		material(id)
	end
end

local function equipped()
	local profile = State.profile
	if profile then
		want(hammerMaps(Hammers.equipped(profile).template))
	end
end

-- The slabs a fresh run most likely opens on, likeliest first.
local function opening()
	local list: { { id: string, p: number } } = {}
	for _, m in Materials.list() do
		local p = Materials.odds(m, 1)
		if p >= OPENING then
			table.insert(list, { id = m.id, p = p })
		end
	end
	table.sort(list, function(a, b)
		return a.p > b.p
	end)
	for _, entry in list do
		want(slabMaps(entry.id))
	end
end

function TexturePreload.start()
	State.RunChanged:Connect(queued)
	State.ProfileChanged:Connect(equipped)
	equipped()
	opening()
	queued()
end

return TexturePreload
