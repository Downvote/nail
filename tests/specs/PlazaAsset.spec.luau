-- The game dresses the plaza in the uploaded meshes from Shared.PlazaAsset,
-- which tools/plaza/upload.py writes from its ledger of what was uploaded:
-- it must say what was uploaded, describe parts the game can place, have a
-- prop for every spot Shared.PlazaData stands one, and a SurfaceAppearance
-- (assets/plaza, built into ReplicatedStorage.PlazaLooks) for every prop.
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Vector3 = roblox.Vector3

local LEDGER = "tools/plaza/uploaded.json"
local ATLAS_LEDGER = "tools/courtyard/uploaded.json"
local LOOKS = "assets/plaza"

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
		it("names the uploaded models and the workshop's atlas", function()
			expect(PlazaAsset.envAssetId).toBe(tonumber(env.assetId))
			expect(PlazaAsset.propsAssetId).toBe(tonumber(props.assetId))
			local atlas = serde.decode("json", fs.readFile(ATLAS_LEDGER))["Nail Courtyard Atlas"]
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
				-- the foot is the middle of the prop's base
				local centre = (prop.min + prop.max) / 2 - prop.offset
				expect(math.abs(centre.X)).toBeLessThan(0.01)
				expect(math.abs(centre.Z)).toBeLessThan(0.01)
				expect(math.abs(prop.min.Y - prop.offset.Y)).toBeLessThan(0.01)
			end
			expect(count).toBe(#props.props)
		end)

		it("has a prop for every spot the plaza stands one", function()
			for _, spot in PlazaData.props do
				assert(PlazaAsset.props[spot.id], `no uploaded prop {spot.id}`)
				expect(spot.scale).toBeGreaterThan(0)
			end
		end)

		it("has every prop's maps as a SurfaceAppearance", function()
			for _, prop in PlazaAsset.props do
				local path = `{LOOKS}/{prop.name}.model.json`
				assert(fs.isFile(path), `no {path}`)
				local look = serde.decode("json", fs.readFile(path))
				expect(look.className).toBe("SurfaceAppearance")
				for _, map in { "ColorMap", "NormalMap", "RoughnessMap" } do
					local id = look.properties[map]
					assert(
						typeof(id) == "string" and string.match(id, "^rbxassetid://%d+$"),
						`{prop.name} has no {map}`
					)
				end
			end
		end)
	end)
end
