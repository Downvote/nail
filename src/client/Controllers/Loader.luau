--!strict
-- Drives the loading screen at join (ReplicatedFirst.LoadingScreen). Three
-- parts load side by side (Shared.Logic.Loading):
--   world  the 3D models the server loads as you join (the courtyard, the
--          slab meshes, the shop bottles and packs, the stall, the wheel, at
--          Christmas its decorations):
--          each folder once all its pieces have come (the server counts
--          them into its "Expected" attribute) or its load failed, then
--          its meshes and textures fetched
--   bench  your save and your bench, the block's paint and the held
--          hammer's looks (Client.Controllers.TexturePreload)
--   menus  every screen's images (all pages are built at init), the UI
--          sprites, and the cubes of the parts you own, rarest first
--   settle once all that is in and the courtyard stands round your bench
--          (Client.Controllers.CourtyardMesh), Loading.STEADY_FRAMES
--          frames in a row with no hitch: the first frames that draw it all
--          are the slow ones, and they run behind the screen
-- It reports to the screen through attributes on the local Player
-- (LoadProgress, LoadStatus, LoadDone) and gives up after
-- Loading.GIVE_UP seconds whatever is still out. For a minute after the
-- screen goes it notes any frame that still hitches, in the output.

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local LookMaps = require(Shared.LookMaps)
local SlabSkin = require(Shared.SlabSkin)
local TextureIds = require(Shared.TextureIds)
local Build = require(Shared.Logic.Build)
local Loading = require(Shared.Logic.Loading)
local Parts = require(Shared.Logic.Parts)
local State = require(script.Parent.Parent.State)
local CourtyardMesh = require(script.Parent.CourtyardMesh)
local TexturePreload = require(script.Parent.TexturePreload)

local Loader = {}

local player = Players.LocalPlayer

-- The server's model folders (Server.Systems.*Meshes, CourtyardAsset) and
-- the attribute each sets on ReplicatedStorage when its load fails. The
-- courtyard is whichever copy this client shows (CourtyardMesh.wanted:
-- live, or with Future's look baked in at low graphics), added when the
-- loading starts.
type Source = { name: string, failed: string }
local SOURCES: { Source } = {
	{ name = SlabSkin.MESHES, failed = SlabSkin.MESHES_ERROR },
	{ name = SlabSkin.TOKEN_MESHES, failed = SlabSkin.TOKEN_MESHES_ERROR },
	{ name = "ShopMeshes", failed = "ShopMeshesError" },
	{ name = "StallMeshes", failed = "StallMeshesError" },
	{ name = "WheelMeshes", failed = "WheelMeshesError" },
	-- the Christmas set; when it isn't Christmas its "failed" says so at once
	{ name = "ChristmasMeshes", failed = "ChristmasMeshesError" },
}
if not Config.BASIC_HAMMER then
	-- with the basic hammer on, the server loads neither
	table.insert(SOURCES, { name = "HammerMeshes", failed = "HammerMeshesError" })
	table.insert(SOURCES, { name = "SocketMeshes", failed = "SocketMeshesError" })
end

local OWNED_CUBES = 24 -- the parts you own whose cubes the menus show first
local PROFILE_WAIT = 15 -- seconds the menus wait for your save before going on without it
local CHUNK = 6 -- things fetched per PreloadAsync call (each call is one step of the bar)
local POLL = 0.1 -- seconds between checks on what has come
local RECENT = 60 -- frames kept to judge a hitch by
local WATCH_AFTER = 60 -- seconds after the screen goes that hitches are noted
local HITCH_NOTES = 8 -- at most this many noted

local done: { [string]: number } = {}
local deadline = math.huge -- past it nothing is waited for any longer (Loading.GIVE_UP)

local function waiting(): boolean
	task.wait(POLL)
	return os.clock() < deadline
end

local function preload(items: { any })
	local ok, err = pcall(function()
		ContentProvider:PreloadAsync(items)
	end)
	if not ok then
		warn(`[Loader] {err}`)
	end
end

-- The source's folder once all of it has come, or nil (with whether its
-- load failed, so there is nothing to wait for).
local function arrived(source: Source): (Instance?, boolean)
	if ReplicatedStorage:GetAttribute(source.failed) ~= nil then
		return ReplicatedStorage:FindFirstChild(source.name), true
	end
	local folder = ReplicatedStorage:FindFirstChild(source.name)
	if not folder then
		return nil, false
	end
	local expected = folder:GetAttribute("Expected")
	local count = if type(expected) == "number" then expected else nil
	if Loading.folderIn(count, #folder:GetDescendants(), false) then
		return folder, false
	end
	return nil, false
end

local function loadWorld()
	local courtyard, courtyardFailed = CourtyardMesh.wanted()
	table.insert(SOURCES, 1, { name = courtyard, failed = courtyardFailed })
	local total = #SOURCES
	local finished = 0
	for _, source in SOURCES do
		task.spawn(function()
			local folder, failed = arrived(source)
			while not folder and not failed and waiting() do
				folder, failed = arrived(source)
			end
			if folder then
				preload({ folder })
			end
			finished += 1
			done.world = Loading.share(finished, total)
		end)
	end
	done.world = Loading.share(0, total)
end

local function loadBench()
	done.bench = 0
	while not (State.profile and State.run) and waiting() do
	end
	done.bench = 0.4 -- your save and bench are here; their paint is next
	while not TexturePreload.benchReady() and waiting() do
	end
	done.bench = 1
end

-- The cube maps of the parts you own, rarest first (what the Hammer and
-- Materials tabs show at the top).
local function ownedCubes(): { string }
	local ids: { string } = {}
	local profile = State.profile
	if not profile then
		return ids
	end
	for n, key in Parts.sorted(Build.pool(profile)) do
		if n > OWNED_CUBES then
			break
		end
		local mat = Parts.parse(key)
		local maps = if mat then LookMaps.cubes[string.match(mat.id, "^([^+]+)") or mat.id] else nil
		for _, id in maps or {} do
			table.insert(ids, id)
		end
	end
	return ids
end

local function loadMenus()
	done.menus = 0
	-- your save first (its parts' cubes), but not for ever
	local profileBy = os.clock() + PROFILE_WAIT
	while not State.profile and os.clock() < profileBy and waiting() do
	end
	local items: { any } = {}
	for _, gui in player:WaitForChild("PlayerGui"):GetChildren() do
		if gui:IsA("ScreenGui") and gui.Name ~= "Loading" then
			table.insert(items, gui)
		end
	end
	for key, id in TextureIds do
		if string.sub(key, 1, 3) == "Ref" then -- the UI sprites
			table.insert(items, id)
		end
	end
	for _, id in ownedCubes() do
		table.insert(items, id)
	end
	local steps = math.ceil(#items / CHUNK)
	for step = 1, steps do
		local chunk =
			table.move(items, (step - 1) * CHUNK + 1, math.min(step * CHUNK, #items), 1, {})
		preload(chunk)
		done.menus = Loading.share(step, steps)
	end
	done.menus = 1
end

-- Whether everything but the settling is in, and the courtyard is up.
local function restIn(): boolean
	for _, stage in Loading.STAGES do
		if stage.key ~= "settle" and (done[stage.key] or 0) < 1 then
			return false
		end
	end
	return CourtyardMesh.settled()
end

-- The recent frames' lengths, oldest first, RECENT at most.
local recent: { number } = {}
local function remember(dt: number)
	table.insert(recent, dt)
	if #recent > RECENT then
		table.remove(recent, 1)
	end
end

-- For a while after the screen goes: say in the output when a frame still
-- hitches, so a slow moment after loading can be found (MicroProfiler
-- labels such as CourtyardMesh.place say what ran).
local function watchHitches()
	local since = os.clock()
	local noted = 0
	local watch: RBXScriptConnection
	watch = RunService.Heartbeat:Connect(function(dt)
		local age = os.clock() - since
		if Loading.hitch(dt, recent) then
			noted += 1
			warn(
				string.format(
					"[Loader] a %.2f s frame %.1f s after the loading screen went (usual: %.3f s)",
					dt,
					age,
					Loading.median(recent)
				)
			)
		end
		remember(dt)
		if age >= WATCH_AFTER or noted >= HITCH_NOTES then
			watch:Disconnect()
		end
	end)
end

function Loader.start()
	local started = os.clock()
	deadline = started + Loading.GIVE_UP
	local shown = 0
	local streak = 0
	local settleFrom = 0 -- when everything else was in (0: not yet)
	done.settle = 0
	task.spawn(loadWorld)
	task.spawn(loadBench)
	task.spawn(loadMenus)
	local beat: RBXScriptConnection
	beat = RunService.Heartbeat:Connect(function(dt)
		local now = os.clock()
		if settleFrom == 0 and restIn() then
			settleFrom = now
			streak = 0
		end
		if settleFrom > 0 then
			streak = if Loading.hitch(dt, recent) then 0 else streak + 1
			local waited = now - settleFrom >= Loading.SETTLE_MAX
			done.settle = if waited then 1 else Loading.settled(streak)
		end
		remember(dt)
		local over = now - started >= Loading.GIVE_UP
		local target = if over then 1 else Loading.progress(done)
		shown = Loading.bar(shown, target, dt)
		player:SetAttribute("LoadProgress", shown)
		player:SetAttribute("LoadStatus", if over then Loading.READY else Loading.status(done))
		if (over or Loading.finished(done)) and shown >= 1 then
			beat:Disconnect()
			if over and not Loading.finished(done) then
				warn(`[Loader] gave up waiting: {Loading.status(done)}`)
			end
			player:SetAttribute("LoadDone", true)
			watchHitches()
		end
	end)
end

return Loader
