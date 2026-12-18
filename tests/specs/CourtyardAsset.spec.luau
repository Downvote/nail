-- The game sizes, places and dresses the uploaded courtyard from
-- Shared.CourtyardAsset, which tools/courtyard/upload.py writes from its
-- ledger of what was uploaded: it must say what was uploaded, and describe
-- parts the game can place.
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Vector3 = roblox.Vector3

local LEDGER = "tools/courtyard/uploaded.json"

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local CourtyardAsset = T.requireSrc("shared/CourtyardAsset")
	local ledger = serde.decode("json", fs.readFile(LEDGER))
	local model, atlas = ledger["Nail Courtyard"], ledger["Nail Courtyard Atlas"]
	local future = ledger["Nail Courtyard (Future look)"]

	describe("Shared.CourtyardAsset", function()
		it("names the uploaded model and texture atlas", function()
			expect(CourtyardAsset.assetId).toBe(tonumber(model.assetId))
			expect(CourtyardAsset.textureId).toBe(`rbxassetid://{atlas.assetId}`)
		end)

		it("sits the nail where the bench puts it", function()
			-- Server.Systems.Stations: the plank's top, 2 + 0.42 over the origin
			expect((CourtyardAsset.NAIL - Vector3.new(0, 2.42, 0)).Magnitude).toBeNear(0, 1e-6)
		end)

		it("lists the uploaded meshes, in order, with their bounds", function()
			expect(#CourtyardAsset.parts).toBe(#model.meshes)
			for i, part in CourtyardAsset.parts do
				local mesh = model.meshes[i]
				expect(part.name).toBe(mesh.name)
				expect(part.triangles).toBe(mesh.triangles)
				expect(part.kind).toBe(mesh.kind)
				local lo = Vector3.new(mesh.min[1], mesh.min[2], mesh.min[3])
				local hi = Vector3.new(mesh.max[1], mesh.max[2], mesh.max[3])
				expect((part.min - lo).Magnitude).toBeLessThan(1e-4)
				expect((part.max - hi).Magnitude).toBeLessThan(1e-4)
			end
		end)

		it("has parts the game can place", function()
			local names = {}
			for _, part in CourtyardAsset.parts do
				expect(names[part.name]).toBe(nil)
				names[part.name] = true
				-- Roblox imports at most 20,000 triangles a mesh
				expect(part.triangles).toBeGreaterThan(0)
				expect(part.triangles <= 20000).toBe(true)
				local size = part.max - part.min
				expect(math.min(size.X, size.Y, size.Z) >= 0).toBe(true)
				expect(math.max(size.X, size.Y, size.Z)).toBeGreaterThan(0.1)
				-- a glowing part needs its colour; a solid one wears the atlas
				expect(part.kind == "Glow" or part.kind == "Solid").toBe(true)
				expect(part.glow ~= nil).toBe(part.kind == "Glow")
			end
		end)

		it("carries the exposure its light was baked with", function()
			expect(CourtyardAsset.light.exposure).toBe(model.light.exposure)
			-- the game puts it back with ExposureCompensation, which goes up to
			-- 5 stops
			expect(CourtyardAsset.light.exposure >= 1).toBe(true)
			expect(CourtyardAsset.light.exposure <= 32).toBe(true)
		end)
	end)

	-- the look of the highest graphics' light baked in, for lower graphics
	-- (tools/courtyard/future.py, Client.Controllers.CourtyardMesh)
	describe("Shared.CourtyardAsset.future", function()
		local baked = CourtyardAsset.future

		it("names the uploaded model, or 0 before one is", function()
			if future then
				expect(baked.assetId).toBe(tonumber(future.assetId))
			else
				expect(baked.assetId).toBe(0)
			end
		end)

		it("lists the uploaded meshes, in order, with their bounds", function()
			local meshes = if future then future.meshes else {}
			expect(#baked.parts).toBe(#meshes)
			for i, part in baked.parts do
				local mesh = meshes[i]
				expect(part.name).toBe(mesh.name)
				expect(part.triangles).toBe(mesh.triangles)
				expect(part.kind).toBe(mesh.kind)
				local lo = Vector3.new(mesh.min[1], mesh.min[2], mesh.min[3])
				local hi = Vector3.new(mesh.max[1], mesh.max[2], mesh.max[3])
				expect((part.min - lo).Magnitude).toBeLessThan(1e-4)
				expect((part.max - hi).Magnitude).toBeLessThan(1e-4)
			end
		end)

		it("has parts the game can place", function()
			local names = {}
			for _, part in baked.parts do
				expect(names[part.name]).toBe(nil)
				names[part.name] = true
				expect(part.triangles).toBeGreaterThan(0)
				expect(part.triangles <= 20000).toBe(true)
				expect(part.kind == "Glow" or part.kind == "Solid").toBe(true)
				expect(part.glow ~= nil).toBe(part.kind == "Glow")
			end
		end)

		it("carries the light it was baked for", function()
			if not future then
				return
			end
			expect(baked.exposure).toBe(future.light.exposure)
			expect(baked.exposure >= 1 and baked.exposure <= 32).toBe(true)
			expect(baked.bench).toBeNear(future.light.bench, 1e-6)
			-- the bench is dimmed by bench / exposure, at most to nothing
			expect(baked.bench).toBeGreaterThan(0)
			local sun = future.light.sun
			expect((baked.sun - Vector3.new(sun[1], sun[2], sun[3])).Magnitude).toBeLessThan(1e-4)
			expect(baked.sun.Magnitude).toBeNear(1, 1e-3)
			expect(baked.sun.Y).toBeGreaterThan(0)
		end)
	end)
end
