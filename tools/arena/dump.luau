-- Every boss arena (src/shared/BossArena.luau) and its curves, as JSON on
-- stdout, for the offline preview (tools/arena/preview.py).
-- Usage (from the repo root): lune run tools/arena/dump
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

-- the shared modules, each given its siblings as already-loaded values
local siblings: { [string]: any } = { Types = {} }
local function load(name: string, inLogic: boolean?): any
	local env = {
		Vector3 = roblox.Vector3,
		Vector2 = roblox.Vector2,
		CFrame = roblox.CFrame,
		Color3 = roblox.Color3,
		-- a Logic module reaches its siblings through its parent's parent
		script = { Parent = if inLogic then { Parent = siblings } else siblings },
		require = function(x: any): any
			return x
		end,
	}
	local path = if inLogic then `src/shared/Logic/{name}.luau` else `src/shared/{name}.luau`
	local value = luau.load(fs.readFile(path), { debugName = name, environment = env })()
	siblings[name] = value
	return value
end
local Config = load("Config")
local BossArena = load("BossArena")
load("BossReach")
local BossSpot = load("BossSpot", true)
local distances = {}
for _, boss in Config.BOSSES do
	distances[boss.id] = BossSpot.distance(boss.id)
end

local function plain(x: any): any
	if typeof(x) == "Vector3" then
		return { x.X, x.Y, x.Z }
	elseif type(x) == "table" then
		local out = {}
		for k, value in x do
			out[k] = plain(value)
		end
		return out
	end
	return x
end

local curves = { strength = {}, flare = {} }
for i = 0, 100 do
	table.insert(curves.strength, BossArena.strength(i / 100))
	table.insert(curves.flare, BossArena.flare(i / 100 * BossArena.FLARE_TIME))
end

print(serde.encode("json", {
	arenas = plain(BossArena.ARENAS),
	textures = BossArena.TEXTURES,
	flare_time = BossArena.FLARE_TIME,
	flare_boost = BossArena.FLARE_BOOST,
	base = BossArena.BASE,
	curves = curves,
	distances = distances,
}))
