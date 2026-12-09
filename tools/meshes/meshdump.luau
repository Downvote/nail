-- Builds the courtyard's triangles with tools/meshes/lib/Courtyard.luau and
-- writes them as a flat binary: per triangle 9 float32 positions, 3 float32
-- normal, 9 float32 colours (one per corner), and a uint8 group index
-- (1 = Surfaces, 2 = Lines).
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local process = require("@lune/process")
local LIB = "tools/meshes/lib"
local loaded = {}
local function load(path)
	if loaded[path] then return loaded[path] end
	local src = fs.readFile(path .. ".luau")
	local dir = path:match("^(.*)/[^/]+$")
	local scriptObj = { Parent = setmetatable({}, { __index = function(_, k) return { __path = dir .. "/" .. k } end }) }
	local chunk = luau.load(src, { debugName = path, environment = {
		script = scriptObj,
		require = function(t) return load(t.__path) end,
		Vector3 = roblox.Vector3, Vector2 = roblox.Vector2, Color3 = roblox.Color3, CFrame = roblox.CFrame, buffer = buffer, bit32 = bit32, table = table, string = string, math = math, assert = assert,
	} })
	loaded[path] = chunk()
	return loaded[path]
end
local Courtyard = load(LIB .. "/Courtyard")
local dataPath = process.args[1] or (LIB .. "/CourtyardMesh")
local t0 = os.clock()
local scene = Courtyard.decode(load(dataPath))
local t1 = os.clock()
local data = Courtyard.build(scene)
print(string.format("decode %.2fs build %.2fs", t1 - t0, os.clock() - t1))
local parts = {}
local gi = 0
local names = {}
for _, key in data.order do
	gi += 1
	table.insert(names, key)
	local g = data.groups[key]
	for t = 1, #g.normals do
		local b = (t - 1) * 3
		local buf = buffer.create(21 * 4 + 1)
		local o = 0
		for k = 1, 3 do
			local p = g.positions[b + k]
			buffer.writef32(buf, o, p.X); buffer.writef32(buf, o + 4, p.Y); buffer.writef32(buf, o + 8, p.Z); o += 12
		end
		local n = g.normals[t]
		buffer.writef32(buf, o, n.X); buffer.writef32(buf, o + 4, n.Y); buffer.writef32(buf, o + 8, n.Z); o += 12
		for k = 1, 3 do
			local c = g.colors[b + k]
			buffer.writef32(buf, o, c.R); buffer.writef32(buf, o + 4, c.G); buffer.writef32(buf, o + 8, c.B); o += 12
		end
		buffer.writeu8(buf, o, gi)
		table.insert(parts, buffer.tostring(buf))
	end
end
fs.writeFile(process.args[2] or "tris.bin", table.concat(parts))
print(#parts, "triangles", table.concat(names, ","))
