--!strict
-- Fetches the paint a run is likely to need before it needs it, so a new
-- slab drops in already painted. A SurfaceAppearance's maps are only
-- downloaded the first time something wears it; without this a rare
-- material showed its plain colour for a moment after it dropped.
--
-- While a run goes on, every material at least LIKELY to be the next one
-- (Shared.Logic.Materials.odds, at the luck the next nail is rolled with)
-- has its slab's look fetched, and the look of the hammer it can drop; a
-- boss's look when its fight is that likely. The equipped hammer's look is
-- fetched at once. Each look is fetched once.

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local HammerMesh = require(Shared.HammerMesh)
local SlabSkin = require(Shared.SlabSkin)
local Hammers = require(Shared.Logic.Hammers)
local Materials = require(Shared.Logic.Materials)
local Run = require(Shared.Logic.Run)
local State = require(script.Parent.Parent.State)

local TexturePreload = {}

-- a material at least this likely to be next is fetched ahead
local LIKELY = 0.01
-- at most this many materials ahead at a time
local MOST = 16
-- how often the odds are looked at again, at most (seconds)
local EVERY = 1

local fetched: { [Instance]: true } = {}

local function fetch(looks: { Instance })
	local fresh: { Instance } = {}
	for _, look in looks do
		if not fetched[look] then
			fetched[look] = true
			table.insert(fresh, look)
		end
	end
	if #fresh > 0 then
		task.spawn(function()
			local ok, err = pcall(function()
				ContentProvider:PreloadAsync(fresh)
			end)
			if not ok then
				warn(`[TexturePreload] {err}`)
			end
		end)
	end
end

local function hammerLook(templateId: string): Instance?
	local info = HammerMesh.hammers[templateId]
	local looks = ReplicatedStorage:FindFirstChild("HammerLooks")
	return if info and looks then looks:FindFirstChild(info.atlas) else nil
end

local function bossLooks(materialId: string, into: { Instance })
	local looks = ReplicatedStorage:FindFirstChild("BossLooks")
	if not looks then
		return
	end
	for _, boss in Config.BOSSES do
		if boss.material == materialId then
			local prefix = `Boss_{boss.id}_`
			for _, look in looks:GetChildren() do
				if string.sub(look.Name, 1, #prefix) == prefix then
					table.insert(into, look)
				end
			end
		end
	end
end

-- The materials likeliest to be next at `luck`, likeliest first.
local function likely(luck: number): { string }
	local found: { { id: string, p: number } } = {}
	for _, material in Materials.list() do
		local p = Materials.odds(material, luck)
		if p >= LIKELY then
			table.insert(found, { id = material.id, p = p })
		end
	end
	table.sort(found, function(a, b)
		return a.p > b.p
	end)
	local ids = {}
	for i = 1, math.min(#found, MOST) do
		ids[i] = found[i].id
	end
	return ids
end

local function ahead()
	local state, stats = State.run, State.runStats
	if not state or not stats then
		return
	end
	local t = Workspace:GetServerTimeNow()
	-- the next nail is rolled after this one breaks, a little luckier
	local luck = Run.luck(state, stats, t) + Config.LUCK_PER_BREAK * stats.luck
	local looks: { Instance } = {}
	for _, id in likely(luck) do
		local slab = SlabSkin.look(id)
		if slab then
			table.insert(looks, slab)
		end
		local template = Hammers.forMaterial(id)
		local hammer = template and hammerLook(template.id)
		if hammer then
			table.insert(looks, hammer)
		end
		bossLooks(id, looks)
	end
	-- and the one on the bench now
	local current = SlabSkin.look(state.material)
	if current then
		table.insert(looks, current)
	end
	fetch(looks)
end

local function equipped()
	local profile = State.profile
	if not profile then
		return
	end
	local look = hammerLook(Hammers.equipped(profile).template)
	if look then
		fetch({ look })
	end
end

function TexturePreload.start()
	local last = -math.huge
	local pending = false
	State.RunChanged:Connect(function()
		local now = os.clock()
		if now - last >= EVERY then
			last = now
			ahead()
		elseif not pending then
			pending = true
			task.delay(EVERY, function()
				pending = false
				last = os.clock()
				ahead()
			end)
		end
	end)
	State.ProfileChanged:Connect(equipped)
	equipped()
	ahead()
end

return TexturePreload
