-- Each material's hammer part shapes (src/shared/Logic/HammerForms.luau),
-- as JSON on stdout: { id: [head, handle, socket] }, for the hammer part
-- maps (tools/slabs/meshy_looks.py bakes each material's wear on its own
-- shapes).
-- Usage (from the repo root): lune run tools/slabs/forms_dump > FILE
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local serde = require("@lune/serde")

-- the shared modules, each given its siblings as already-loaded values
local siblings: { [string]: any } = { Types = {} }
local function load(name: string, inLogic: boolean?): any
	local env = {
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
load("Config")
local Materials = load("Materials", true)
local HammerForms = load("HammerForms", true)

local out = {}
for _, m in Materials.list() do
	out[m.id] = { HammerForms.head(m), HammerForms.handle(m), HammerForms.socket(m) }
end
print(serde.encode("json", out, false))
