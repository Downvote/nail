--!strict
-- Loads the paint the bench needs before it is shown. The bench keeps the next
-- Config.MATERIAL_QUEUE materials rolled ahead (RunState.upcoming).
--
-- Fetching a look's images (ContentProvider) is not enough: a
-- SurfaceAppearance comes in only once something wearing it is drawn, and
-- until then its part shows bare. So every look about to be needed is worn
-- by a warm part: a speck of the slab mesh just in front of the camera, in
-- the corner of the view, too small and too faint to see but drawn every
-- frame. Warm looks: the slab on the bench and the queue behind it, the
-- hammers those materials drop, the equipped hammer, the parts you have
-- that you're likeliest to put on it, and the slabs a fresh bench is
-- likeliest to open on. A look no longer wanted stays worn a while
-- (WARM_KEEP) before its speck goes.
--
-- Hammer parts (request: "could you preload hammer parts of materials so
-- that the hammer doesn't need to be textureless for a while after
-- switching parts?"): the looks your rarest OWNED_WARM parts wear on the
-- hammer stay worn all the time, and the next OWNED_FETCH have their
-- images fetched; a part the Hammer tab asks for (TexturePreload.want: one
-- looked at in the chooser, or put in the draft) is worn at once and kept
-- worn for PICKED_KEEP seconds after.
--
-- The queue's hammer parts (request: "can hammer models/textures also be
-- preloaded when the player preloads the 5 materials ahead?"): each
-- material on the bench and in the queue also wears the look its parts
-- take on the hammer, on the very shapes it gives them (HammerForms: the
-- head, the cup, the shaft, the collar and the grip), so a part it drops
-- shows painted and in shape the moment it goes on.
--
-- The images are also fetched by content id (Shared.LookMaps), the slab on
-- the bench first and then the queue in order, and the equipped hammer's
-- materials' cubes for the Hammer tab.
--
-- StationRenderer asks `ready` before the next slab drops in, and holds it
-- back (as long as it can still land before the hammer swings) until its
-- images are in and its warm part has been drawn for WARM_SETTLE seconds.
-- It asks the same of the slab on your bench when you join, and of the
-- looks a new hammer of yours wears, before showing them.

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local HammerMesh = require(Shared.HammerMesh)
local LookMaps = require(Shared.LookMaps)
local SlabSkin = require(Shared.SlabSkin)
local TokenAsset = require(Shared.TokenAsset)
local Parts = require(Shared.Logic.Parts)
local PaintWait = require(Shared.Logic.PaintWait)
local Hammers = require(Shared.Logic.Hammers)
local HammerForms = require(Shared.Logic.HammerForms)
local Build = require(Shared.Logic.Build)
local Materials = require(Shared.Logic.Materials)
local Sounds = require(script.Parent.Parent.Sounds)
local State = require(script.Parent.Parent.State)

local TexturePreload = {}

-- a fresh bench's first slab is at least this likely to be one of these...
local OPENING = 0.01
-- ...and only this many of them are kept worn
local OPENING_WARM = 8

-- the tokens' and augments' pictures (a find's banner, the Market)
local TOKEN_PICTURES = { TokenAsset.pictures.image }

local HAMMER_LOOKS = "HammerLooks"
local WARM_FOLDER = "PaintWarm"
local WARM_SIZE = 0.002 -- studs: a pixel or two at WARM_AHEAD
local WARM_AHEAD = 1 -- studs in front of the camera
local WARM_CORNER = 0.85 -- how far toward the bottom-left corner of the view
local WARM_TRANSPARENCY = 0.98
local WARM_SETTLE = 0.35 -- seconds a look is drawn before a slab in it drops
local WARM_KEEP = 30 -- seconds a look no longer wanted stays worn
local REFRESH = 2 -- seconds between checks for looks still to wear
-- the parts you have, rarest first: this many kept worn, this many more
-- with their images fetched
local OWNED_WARM = 16
local OWNED_FETCH = 64
-- a part the Hammer tab asked for stays worn this long (seconds)
local PICKED_KEEP = 120

---------------------------------------------------------------------------
-- Fetching images by id
---------------------------------------------------------------------------

local asked: { [string]: true } = {}

-- Fetches every id not asked for yet, in one go.
local function fetch(ids: { string }?)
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

local function baseId(materialId: string): string
	-- endless levels share their base's look
	return string.match(materialId, "^([^+]+)") or materialId
end

local function slabMaps(materialId: string): { string }?
	return LookMaps.slabs[baseId(materialId)]
end

-- a material's cube in the menus (Shared.CubeSkin)
local function cubeMaps(materialId: string): { string }?
	return LookMaps.cubes[baseId(materialId)]
end

-- Whether all of a list of images has come in (or failed for good).
local function fetched(ids: { string }): boolean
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

---------------------------------------------------------------------------
-- Warm parts
---------------------------------------------------------------------------

type Warm = {
	part: MeshPart,
	since: number, -- when it was first drawn (0: not yet)
	wanted: number, -- when it was last wanted
}

local warm: { [string]: Warm } = {}
local folder: Folder? = nil
local wantedNow: { [string]: true } = {}

local function warmFolder(): Folder?
	local camera = Workspace.CurrentCamera
	if not camera then
		return nil
	end
	local f = folder
	if not f or not f.Parent then
		local made = Instance.new("Folder")
		made.Name = WARM_FOLDER
		folder = made
		f = made
	end
	assert(f, "warm folder")
	if f.Parent ~= camera then
		f.Parent = camera
	end
	return f
end

-- Wears `look` on a warm part under `key`, or marks it wanted again. The
-- part is a speck of `mesh` (a slab's by default), so the mesh comes in too.
local function wear(key: string, look: SurfaceAppearance?, mesh: MeshPart?)
	wantedNow[key] = true
	local now = os.clock()
	local entry = warm[key]
	if entry then
		entry.wanted = now
		return
	end
	local template = mesh or SlabSkin.template("Block")
	local parent = warmFolder()
	if not look or not template or not parent then
		return -- tried again on the next refresh
	end
	local part = template:Clone()
	part.Name = key
	part.Size = Vector3.one * WARM_SIZE
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = WARM_TRANSPARENCY
	part.TextureID = ""
	for _, child in part:GetChildren() do
		if child:IsA("SurfaceAppearance") then
			child:Destroy()
		end
	end
	look:Clone().Parent = part
	part.Parent = parent
	warm[key] = { part = part, since = 0, wanted = now }
end

local function slabKey(materialId: string): string
	return "slab:" .. baseId(materialId)
end

local function wearSlab(materialId: string)
	-- on its own mesh: a token's isn't the block
	wear(slabKey(materialId), SlabSkin.look(materialId), SlabSkin.template("Block", materialId))
end

-- The basic hammer's own look for a material, if it has one (Client.HammerModel).
local function partKey(materialId: string): string
	return "part:" .. baseId(materialId)
end

local function wearPart(materialId: string)
	local look = SlabSkin.partLook(materialId)
	if look then
		fetch(LookMaps.parts[baseId(materialId)])
		wear(partKey(materialId), look)
	end
end

-- What a hammer part in `materialId` wears (Client.HammerModel's basic
-- hammer): its look of the hammer's own on the worn meshes, its slab look
-- where a part has none; its cube shows in the Hammer tab. `full` wears
-- both looks, else only the one it mostly wears (the other's images are
-- fetched).
local function hammerPart(materialId: string, full: boolean)
	fetch(cubeMaps(materialId))
	fetch(slabMaps(materialId))
	local own = SlabSkin.partLook(materialId) ~= nil
	if own then
		wearPart(materialId)
	end
	if full or not own then
		wearSlab(materialId)
	end
end

-- The basic hammer's pieces, the slot whose material each is in, and the
-- name of its mesh on the hammer's own layout (Client.HammerModel).
local PIECES: { { name: string, slot: HammerForms.Slot, worn: string } } = {
	{ name = "HammerHead", slot = "head", worn = "WornHead" },
	{ name = "HammerCup", slot = "socket", worn = "WornCup" },
	{ name = "HammerShaft", slot = "handle", worn = "WornShaft" },
	{ name = "HammerCollar", slot = "socket", worn = "WornCollar" },
	{ name = "HammerGrip", slot = "socket", worn = "WornGrip" },
}

-- Every piece of the hammer in `materialId`, in the shape the material
-- gives it, wearing what it wears there: its look of the hammer's own on
-- the worn mesh, else its slab look on the plain one. Pieces whose mesh
-- isn't in yet are tried again on the next refresh.
local function wearForms(materialId: string)
	local mat = Materials.get(materialId)
	local folder = ReplicatedStorage:FindFirstChild(SlabSkin.MESHES)
	if not mat or not folder then
		return
	end
	local own = SlabSkin.partLook(materialId)
	local look = own or SlabSkin.look(materialId)
	if not look then
		return
	end
	for _, piece in PIECES do
		local form = HammerForms.form(mat, piece.slot)
		local name = if own then piece.worn .. form else piece.name .. form
		local mesh = folder:FindFirstChild(name)
		if not (mesh and mesh:IsA("MeshPart")) then
			-- the basic shape, while the form's mesh isn't uploaded
			name = if own then piece.worn else piece.name
			mesh = folder:FindFirstChild(name)
		end
		if mesh and mesh:IsA("MeshPart") then
			wear(`form:{name}:{baseId(materialId)}`, look, mesh)
		end
	end
end

-- A material the bench is about to drop: its hammer parts' images, and
-- its looks worn on the shapes its parts take.
local function queuePart(materialId: string)
	fetch(LookMaps.parts[baseId(materialId)])
	fetch(cubeMaps(materialId))
	wearForms(materialId)
end

-- parts the Hammer tab asked for, by material, and when
local picked: { [string]: number } = {}

local function wearHammer(templateId: string)
	local info = HammerMesh.hammers[templateId]
	if not info then
		return
	end
	local looks = ReplicatedStorage:FindFirstChild(HAMMER_LOOKS)
	local look = looks and looks:FindFirstChild(info.atlas)
	wear("hammer:" .. info.atlas, if look and look:IsA("SurfaceAppearance") then look else nil)
end

-- Keeps every warm part just in front of the camera, low in the left
-- corner, and notes when each was first drawn.
local function place()
	local camera = Workspace.CurrentCamera
	if not camera or not next(warm) then
		return
	end
	local half = math.tan(math.rad(camera.FieldOfView) / 2) * WARM_AHEAD
	local viewport = camera.ViewportSize
	local aspect = if viewport.Y > 0 then viewport.X / viewport.Y else 1
	local at = camera.CFrame
		* CFrame.new(-WARM_CORNER * half * aspect, -WARM_CORNER * half, -WARM_AHEAD)
	local now = os.clock()
	for _, entry in warm do
		entry.part.CFrame = at
		if entry.since == 0 then
			entry.since = now
		end
	end
end

-- Lets go of looks no longer wanted for WARM_KEEP seconds.
local function expire()
	local now = os.clock()
	for key, entry in warm do
		if not wantedNow[key] and now - entry.wanted > WARM_KEEP then
			entry.part:Destroy()
			warm[key] = nil
		end
	end
end

---------------------------------------------------------------------------
-- What to load
---------------------------------------------------------------------------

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
					fetch(ids)
				end
			end
		end
	end
end

-- A material's slab and the sound of a blow into it, then the hammer it
-- drops (and its boss, if it has one).
local function material(materialId: string)
	fetch(slabMaps(materialId))
	wearSlab(materialId)
	Sounds.warm(Materials.get(materialId))
	if Config.TOKEN_BY_ID[materialId] then
		return -- no hammer is made of a token
	end
	local template = Hammers.forMaterial(materialId)
	if Config.BASIC_HAMMER then
		queuePart(materialId)
	elseif template then
		fetch(hammerMaps(template.id))
		wearHammer(template.id)
	end
	bossMaps(materialId)
end

-- The slabs a fresh bench most likely opens on, likeliest first.
local openingList: { string } = {}
do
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
		table.insert(openingList, entry.id)
	end
end

-- Everything wanted now: the nail, the bench's slab and queue, then the equipped
-- hammer, then the likeliest opening slabs.
local function refresh()
	table.clear(wantedNow)
	fetch(LookMaps.nail.NailLook) -- on the bench all the time
	fetch(TOKEN_PICTURES)
	local state = State.run
	if state then
		material(state.material)
		for _, id in state.upcoming or {} do
			material(id)
		end
	end
	local profile = State.profile
	if profile then
		local equipped = Hammers.equipped(profile)
		if Config.BASIC_HAMMER then
			-- the basic hammer wears its three materials' slab looks (Client.HammerModel)
			for _, slot in { equipped.head, equipped.handle, equipped.socket } do
				local mat = Parts.parse(slot)
				if mat then
					fetch(slabMaps(mat.id))
					wearSlab(mat.id)
					wearPart(mat.id)
					fetch(cubeMaps(mat.id)) -- its cube in the Hammer tab
				end
			end
		else
			for _, slot in { equipped.head, equipped.handle } do
				local mat = Parts.parse(slot)
				if mat then
					fetch(hammerMaps(mat.hammer))
					wearHammer(mat.hammer)
					fetch(cubeMaps(mat.id)) -- its cube in the Hammer tab
				end
			end
			local socket = Parts.parse(equipped.socket)
			if socket then
				fetch(slabMaps(socket.id))
				fetch(cubeMaps(socket.id))
			end
		end
	end
	if profile and Config.BASIC_HAMMER then
		-- the parts you have, rarest first: what you'd likeliest put on
		for n, key in Parts.sorted(Build.pool(profile)) do
			if n > OWNED_WARM + OWNED_FETCH then
				break
			end
			local mat = Parts.parse(key)
			if mat then
				if n <= OWNED_WARM then
					hammerPart(mat.id, false)
				else
					fetch(cubeMaps(mat.id))
					fetch(slabMaps(mat.id))
					fetch(LookMaps.parts[baseId(mat.id)])
				end
			end
		end
	end
	local now = os.clock()
	for id, at in picked do
		if now - at > PICKED_KEEP then
			picked[id] = nil
		else
			hammerPart(id, true)
		end
	end
	for n, id in openingList do
		fetch(slabMaps(id))
		if n <= OPENING_WARM then
			wearSlab(id)
		end
	end
end

-- The Hammer tab is about to show parts `keys` (looked at in the chooser,
-- or put in the draft): wear their looks now, and keep them worn a while.
function TexturePreload.want(keys: { string })
	local now = os.clock()
	for _, key in keys do
		local mat = Parts.parse(key)
		if mat then
			picked[mat.id] = now
			hammerPart(mat.id, true)
		end
	end
end

-- Whether a warm part has been drawn long enough for its look to be in.
local function settled(entry: Warm?): boolean
	return entry ~= nil and entry.since > 0 and os.clock() - entry.since >= WARM_SETTLE
end

-- Whether a material's slab can be shown without showing bare
-- (Shared.Logic.PaintWait.paintIn): its images are in (or failed for good)
-- and its look has been worn on a drawn speck for a moment. A look or the
-- meshes still on their way at join are waited for. True for a material
-- with no painted slab.
function TexturePreload.ready(materialId: string): boolean
	local ids = slabMaps(materialId)
	if not ids then
		return true
	end
	fetch(ids)
	local look = SlabSkin.look(materialId)
	local template = SlabSkin.template("Block", materialId)
	local entry: Warm? = nil
	if look and template then
		wearSlab(materialId)
		entry = warm[slabKey(materialId)]
	end
	return PaintWait.paintIn({
		fetched = fetched(ids),
		look = look ~= nil,
		loaded = game:IsLoaded(),
		meshes = template ~= nil,
		meshesFailed = SlabSkin.failed(materialId),
		warmed = settled(entry),
	})
end

-- The same for the look of the hammer's own a material has
-- (SlabSkin.partLook): its own images, its own warm part.
local function partReady(materialId: string): boolean
	local look = SlabSkin.partLook(materialId)
	if not look then
		return TexturePreload.ready(materialId)
	end
	local ids = LookMaps.parts[baseId(materialId)]
	fetch(ids)
	local template = SlabSkin.template("Block")
	if template then
		wear(partKey(materialId), look)
	end
	return PaintWait.paintIn({
		fetched = ids == nil or fetched(ids),
		look = true,
		loaded = game:IsLoaded(),
		meshes = template ~= nil,
		meshesFailed = ReplicatedStorage:GetAttribute(SlabSkin.MESHES_ERROR) ~= nil,
		warmed = settled(warm[partKey(materialId)]),
	})
end

-- A look a hammer part wears: a material's slab look, or its look of the
-- hammer's own.
export type Look = { id: string, own: boolean }

-- The looks the parts of a hammer (Client.HammerModel) wear, each once.
function TexturePreload.looksOf(parts: { BasePart }): { Look }
	local looks: { Look } = {}
	local seen: { [string]: true } = {}
	for _, part in parts do
		local id = part:GetAttribute("ToneSlab")
		if type(id) == "string" then
			local own = part:GetAttribute("OwnLook") == true
			local key = (if own then "part:" else "slab:") .. id
			if not seen[key] then
				seen[key] = true
				table.insert(looks, { id = id, own = own })
			end
		end
	end
	return looks
end

-- Whether every look in `looks` has its paint in.
function TexturePreload.looksIn(looks: { Look }): boolean
	for _, look in looks do
		if not (if look.own then partReady(look.id) else TexturePreload.ready(look.id)) then
			return false
		end
	end
	return true
end

-- Whether your bench can be seen at join: the block's material and the
-- held hammer's looks have their paint in. False until your save and your
-- bench have come. The loading screen waits for it
-- (Client.Controllers.Loader).
function TexturePreload.benchReady(): boolean
	local state, profile = State.run, State.profile
	if not state or not profile then
		return false
	end
	if not TexturePreload.ready(state.material) then
		return false
	end
	if Config.BASIC_HAMMER then
		local equipped = Hammers.equipped(profile)
		for _, slot in { equipped.head, equipped.handle, equipped.socket } do
			local mat = Parts.parse(slot)
			if mat and not partReady(mat.id) then
				return false
			end
		end
	end
	return true
end

function TexturePreload.start()
	State.RunChanged:Connect(refresh)
	State.ProfileChanged:Connect(refresh)
	RunService:BindToRenderStep(WARM_FOLDER, Enum.RenderPriority.Camera.Value + 1, place)
	refresh()
	task.spawn(function()
		while true do
			task.wait(REFRESH)
			refresh()
			expire()
		end
	end)
end

return TexturePreload
