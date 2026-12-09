-- The game sizes, places, dresses and lights the uploaded courtyard from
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

		it("hangs its lamps inside the courtyard", function()
			expect(#CourtyardAsset.lights).toBe(#model.lights)
			local lo, hi =
				{ math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
			for _, part in CourtyardAsset.parts do
				for k, axis in { "X", "Y", "Z" } do
					lo[k] = math.min(lo[k], part.min[axis])
					hi[k] = math.max(hi[k], part.max[axis])
				end
			end
			for _, light in CourtyardAsset.lights do
				for k, axis in { "X", "Y", "Z" } do
					local v = light.position[axis]
					expect(v > lo[k] and v < hi[k]).toBe(true)
				end
				expect(light.brightness).toBeGreaterThan(0)
				expect(light.range).toBeGreaterThan(0)
			end
		end)
	end)
end
