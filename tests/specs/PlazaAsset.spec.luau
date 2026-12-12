-- The game dresses the plaza in the uploaded meshes from Shared.PlazaAsset,
-- which tools/plaza/upload.py writes from its ledger of what was uploaded:
-- it must say what was uploaded, describe parts the game can place, have a
-- prop for every spot Shared.PlazaData stands one, and dress them all in the
-- plaza atlas (tools/plaza/atlas.png) as it was uploaded.
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Vector3 = roblox.Vector3

local LEDGER = "tools/plaza/uploaded.json"

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local PlazaAsset = T.requireSrc("shared/PlazaAsset")
	local PlazaData = T.requireSrc("shared/PlazaData")
	local ledger = serde.decode("json", fs.readFile(LEDGER))
	local env, props = ledger["Nail Plaza"], ledger["Nail Plaza Props"]

	local function vector(v): Vector3
		return Vector3.new(v[1], v[2], v[3])
	end

	describe("Shared.PlazaAsset", function()
		it("names the uploaded models and the plaza atlas", function()
			expect(PlazaAsset.envAssetId).toBe(tonumber(env.assetId))
			expect(PlazaAsset.propsAssetId).toBe(tonumber(props.assetId))
			local atlas = ledger["Nail Plaza Atlas"]
			assert(atlas, "the plaza atlas wasn't uploaded")
			expect(atlas.file).toBe("atlas.png")
			expect(PlazaAsset.textureId).toBe(`rbxassetid://{atlas.assetId}`)
		end)

		it("lists the uploaded environment meshes, in order, with their bounds", function()
			expect(#PlazaAsset.env).toBe(#env.meshes)
			local names = {}
			for i, part in PlazaAsset.env do
				local mesh = env.meshes[i]
				expect(part.name).toBe(mesh.name)
				expect(names[part.name]).toBe(nil)
				names[part.name] = true
				expect(part.triangles).toBe(mesh.triangles)
				-- Roblox imports at most 20,000 triangles a mesh
				expect(part.triangles <= 20000).toBe(true)
				expect((part.min - vector(mesh.min)).Magnitude).toBeLessThan(1e-4)
				expect((part.max - vector(mesh.max)).Magnitude).toBeLessThan(1e-4)
			end
		end)

		it("keeps the ground's grass, over the terrain grass, in meshes of its own", function()
			-- the game has these cast no shadow (Server.Systems.PlazaAsset), so
			-- the ground the terrain grass's blades take their light from is lit
			local lawns = {}
			for _, part in PlazaAsset.env do
				if string.find(part.name, "^PlazaLawns") then
					table.insert(lawns, part)
					assert(
						part.max.Y < 0.2 and part.min.Y > -12.01,
						`{part.name} isn't on the ground`
					)
				end
			end
			expect(#lawns).toBeGreaterThan(0)
			for i, r in PlazaData.grass do
				local under = false
				for _, part in lawns do
					if
						r.x0 >= part.min.X
						and r.x1 <= part.max.X
						and r.z0 >= part.min.Z
						and r.z1 <= part.max.Z
						and r.top >= part.min.Y - 1e-3
						and r.top <= part.max.Y + 1e-3
					then
						under = true
					end
				end
				assert(under, `grass {i} grows under no lawn mesh`)
			end
		end)

		it("lists every uploaded prop with its bounds and foot", function()
			local count = 0
			for id, prop in PlazaAsset.props do
				count += 1
				expect(prop.name).toBe(`Prop_{id}`)
				expect(prop.triangles <= 20000).toBe(true)
				local found = nil
				for _, entry in props.props do
					if entry.name == prop.name then
						found = entry
					end
				end
				assert(found, `{prop.name} wasn't uploaded`)
				expect((prop.min - vector(found.min)).Magnitude).toBeLessThan(1e-4)
				expect((prop.max - vector(found.max)).Magnitude).toBeLessThan(1e-4)
				expect((prop.offset - vector(found.offset)).Magnitude).toBeLessThan(1e-4)
				local centre = (prop.min + prop.max) / 2 - prop.offset
				if prop.parts then
					-- a tree stands on the foot of its trunk, its roots a
					-- little into the ground
					expect(math.abs(centre.X)).toBeLessThan(1)
					expect(math.abs(centre.Z)).toBeLessThan(1)
					local sink = prop.offset.Y - prop.min.Y
					expect(sink >= -0.01 and sink < 0.4).toBe(true)
				else
					-- the foot is the middle of the prop's base
					expect(math.abs(centre.X)).toBeLessThan(0.01)
					expect(math.abs(centre.Z)).toBeLessThan(0.01)
					expect(math.abs(prop.min.Y - prop.offset.Y)).toBeLessThan(0.01)
				end
			end
			expect(count).toBe(#props.props)
		end)

		it("lists the parts that sway, each with a pivot and a bend", function()
			local swaying = 0
			for id, prop in PlazaAsset.props do
				local found = nil
				for _, entry in props.props do
					if entry.name == prop.name then
						found = entry
					end
				end
				assert(found, `{prop.name} wasn't uploaded`)
				if prop.pivot or prop.bend then
					-- a bush sways whole, about the root its clumps grow
					-- from, close by the middle of its base
					assert(prop.pivot and prop.bend, `{prop.name} has half a sway`)
					expect(prop.bend).toBeGreaterThan(0)
					expect(prop.bend).toBeLessThan(6)
					expect(prop.pivot.Magnitude).toBeLessThan(1)
					swaying += 1
				end
				local parts = prop.parts or {}
				expect(#parts).toBe(#(found.parts or {}))
				for k, part in parts do
					swaying += 1
					expect(part.name).toBe(`Prop_{id}_{k}`)
					expect(part.name).toBe(found.parts[k].name)
					expect(part.triangles).toBe(found.parts[k].triangles)
					expect(part.triangles <= 20000).toBe(true)
					expect(part.bend).toBeGreaterThan(0)
					expect(part.bend).toBeLessThan(6)
					-- it turns about a point near the leaves it carries
					local low = part.min - prop.offset - Vector3.new(2, 4, 2)
					local high = part.max - prop.offset + Vector3.new(2, 2, 2)
					local pivot = part.pivot
					expect(pivot.X >= low.X and pivot.X <= high.X).toBe(true)
					expect(pivot.Y >= low.Y and pivot.Y <= high.Y).toBe(true)
					expect(pivot.Z >= low.Z and pivot.Z <= high.Z).toBe(true)
					expect(pivot.Y).toBeGreaterThan(1)
				end
			end
			expect(swaying).toBeGreaterThan(40)
		end)

		it("has a prop for every spot the plaza stands one", function()
			for _, spot in PlazaData.props do
				assert(PlazaAsset.props[spot.id], `no uploaded prop {spot.id}`)
				expect(spot.scale).toBeGreaterThan(0)
			end
		end)

		it("keeps no per-prop maps: the props wear the atlas", function()
			expect(fs.isDir("assets/plaza")).toBe(false)
			local project = serde.decode("json", fs.readFile("default.project.json"))
			expect(project.tree.ReplicatedStorage.PlazaLooks).toBe(nil)
			for name in ledger do
				expect(string.match(name, "^Nail Plaza Prop_")).toBe(nil)
			end
		end)
	end)
end
