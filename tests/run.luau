-- Lune test runner for the pure game logic in src/shared.
-- Usage (from the repo root): lune run tests/run
--
-- Roblox modules use `require(script.Parent.X)`. This runner loads them with a
-- fake `script` whose Parent/children map onto the src/ folder, so the real
-- module code runs unchanged outside Roblox.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local ROOT = "src"
if not fs.isDir(ROOT) then
	error("run from the repository root: lune run tests/run")
end

---------------------------------------------------------------------------
-- Fake instance tree + require
---------------------------------------------------------------------------
local PATH = {} -- private key holding an instance's filesystem path
local loaded: { [string]: any } = {}
local makeInstance: (path: string) -> any
local fakeRequire: (target: any) -> any
local FAKE_GAME: any

local function parentOf(path: string): string
	return (path:match("^(.*)/[^/]+$") or path)
end

local function nameOf(path: string): string
	return (path:match("([^/]+)$") or path)
end

-- Index src/ up front: fs calls yield, and metamethods can't.
-- instancePath (no extension) -> module file, or true for a plain folder
local tree: { [string]: string | boolean } = {}
local function scan(dir: string)
	tree[dir] = true
	for _, entry in fs.readDir(dir) do
		local full = `{dir}/{entry}`
		if fs.isDir(full) then
			scan(full)
		elseif entry:match("%.luau$") then
			local stem = entry:gsub("%.luau$", ""):gsub("%.server$", ""):gsub("%.client$", "")
			if stem == "init" then
				tree[dir] = full
			else
				tree[`{dir}/{stem}`] = full
			end
		end
	end
end
scan(ROOT)

local function resolveFile(path: string): string?
	local entry = tree[path]
	return if type(entry) == "string" then entry else nil
end

makeInstance = function(path: string)
	return setmetatable({ [PATH] = path }, {
		__index = function(_, key)
			if key == "Parent" then
				return makeInstance(parentOf(path))
			elseif key == "Name" then
				return nameOf(path)
			end
			local child = `{path}/{key}`
			if tree[child] ~= nil then
				return makeInstance(child)
			end
			error(`{key} is not a valid member of {path}`, 2)
		end,
		__tostring = function()
			return path
		end,
	})
end

-- Services, as shared modules see them outside Roblox: empty (nothing
-- loaded into ReplicatedStorage), and tags go nowhere.
local FAKE_SERVICE = {
	FindFirstChild = function()
		return nil
	end,
	AddTag = function() end,
	HasTag = function()
		return false
	end,
}
FAKE_GAME = {
	GetService = function()
		return FAKE_SERVICE
	end,
}

fakeRequire = function(target: any)
	if type(target) == "string" then
		return require(target)
	end
	local path = type(target) == "table" and rawget(target, PATH)
	assert(path, "require() expects a fake instance")
	local file = resolveFile(path)
	assert(file, `no module at {path}`)
	if loaded[file] ~= nil then
		return loaded[file]
	end
	local source = fs.readFile(file)
	local chunk = luau.load(source, {
		debugName = file,
		environment = {
			script = makeInstance(path),
			require = fakeRequire,
			-- the Roblox datatypes some shared modules build with
			Vector3 = roblox.Vector3,
			Vector2 = roblox.Vector2,
			CFrame = roblox.CFrame,
			Color3 = roblox.Color3,
			game = FAKE_GAME,
		},
	})
	local result = chunk()
	loaded[file] = result
	return result
end

-- Resolve "shared/Logic/Run" -> module under src/
local function requireSrc(relative: string): any
	return fakeRequire(makeInstance(`{ROOT}/{relative}`))
end

---------------------------------------------------------------------------
-- Tiny test framework
---------------------------------------------------------------------------
local passed, failed = 0, 0
local failures: { string } = {}
local currentSuite = ""

local function describe(name: string, fn: () -> ())
	local previous = currentSuite
	currentSuite = if previous == "" then name else `{previous} > {name}`
	fn()
	currentSuite = previous
end

local function it(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if ok then
		passed += 1
	else
		failed += 1
		table.insert(failures, `{currentSuite} > {name}\n    {err}`)
	end
end

local function fmt(v: any): string
	if type(v) == "string" then
		return `"{v}"`
	end
	return tostring(v)
end

local function expect(actual: any)
	return {
		toBe = function(expected: any)
			if actual ~= expected then
				error(`expected {fmt(expected)}, got {fmt(actual)}`, 2)
			end
		end,
		toBeNear = function(expected: number, tolerance: number?)
			local tol = tolerance or 1e-6
			if type(actual) ~= "number" or math.abs(actual - expected) > tol then
				error(`expected {fmt(expected)} (+/-{tol}), got {fmt(actual)}`, 2)
			end
		end,
		toBeGreaterThan = function(expected: number)
			if not (actual > expected) then
				error(`expected > {fmt(expected)}, got {fmt(actual)}`, 2)
			end
		end,
		toBeLessThan = function(expected: number)
			if not (actual < expected) then
				error(`expected < {fmt(expected)}, got {fmt(actual)}`, 2)
			end
		end,
		toBeTruthy = function()
			if not actual then
				error(`expected truthy, got {fmt(actual)}`, 2)
			end
		end,
		toBeFalsy = function()
			if actual then
				error(`expected falsy, got {fmt(actual)}`, 2)
			end
		end,
	}
end

-- Deterministic RNG (Park-Miller): exact in double precision.
local function seededRng(seed: number): () -> number
	local state = seed % 2147483647
	if state <= 0 then
		state += 2147483646
	end
	return function()
		state = (state * 16807) % 2147483647
		return (state - 1) / 2147483646
	end
end

local T = {
	describe = describe,
	it = it,
	expect = expect,
	requireSrc = requireSrc,
	seededRng = seededRng,
}

---------------------------------------------------------------------------
-- Run every *.spec.luau in tests/specs (or only those whose names are
-- given: lune run tests/run Materials Loops)
---------------------------------------------------------------------------
local only: { [string]: boolean }? = nil
if #process.args > 0 then
	only = {}
	for _, name in process.args do
		(only :: { [string]: boolean })[name] = true
	end
end
local specFiles = fs.readDir("tests/specs")
table.sort(specFiles)
for _, fileName in specFiles do
	local specName = fileName:gsub("%.spec%.luau$", "")
	if
		fileName:match("%.spec%.luau$")
		and (only == nil or (only :: { [string]: boolean })[specName])
	then
		local source = fs.readFile(`tests/specs/{fileName}`)
		local chunk = luau.load(source, { debugName = fileName })
		local spec = chunk()
		describe(fileName:gsub("%.spec%.luau$", ""), function()
			spec(T)
		end)
	end
end

print(`\n{passed} passed, {failed} failed`)
for _, failure in failures do
	print(`  FAIL {failure}`)
end
if failed > 0 then
	process.exit(1)
end
