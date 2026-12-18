-- The market stall and the Robux Shop's packs and passes in 3D
-- (Client.StallModels) come from the meshes in Shared.StallAsset, which
-- tools/stall/upload.py writes from its ledger of what was uploaded: it
-- must name the uploaded model and its three atlases, list every part
-- Server.Systems.StallMeshes looks for with the bounds it was exported at
-- and an atlas it has, give every thing the pages show a view of its own
-- parts framed to its picture's box, and stand in each pack only potions
-- that pack holds.
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Vector3 = roblox.Vector3

local LEDGER = "tools/stall/uploaded.json"
local NAME = "Nail Stall Models"
local ATLASES =
	{ stall = "Nail Stall Atlas", packs = "Nail Packs Atlas", passes = "Nail Passes Atlas" }
-- what the Market page shows (Screens.MarketPage), with its picture's box
-- in the reference's pixels (width, height)
local SHOWN = {
	StallAwning = { 1248, 100 },
	StallShelf = { 1300, 164 },
	PackStarter = { 266, 244 },
	PackBundle = { 292, 245 },
	PassVip = { 152, 112 },
	PassMoney = { 106, 116 },
	PassBrew = { 108, 118 },
	PassStock = { 204, 136 },
}
-- each pack's model, in Config.STARTER_PACKS's order
local PACKS = { "PackStarter", "PackBundle" }

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local StallAsset = T.requireSrc("shared/StallAsset")
	local ShopAsset = T.requireSrc("shared/ShopAsset")
	local Config = T.requireSrc("shared/Config")
	local ledger = serde.decode("json", fs.readFile(LEDGER))
	local entry = ledger[NAME]

	local function vector(v): Vector3
		return Vector3.new(v[1], v[2], v[3])
	end

	local function partNamed(name: string)
		for _, part in StallAsset.parts do
			if part.name == name then
				return part
			end
		end
		return nil
	end

	describe("Shared.StallAsset", function()
		it("names the uploaded model and its three atlases", function()
			assert(entry, "the stall's models weren't uploaded")
			expect(StallAsset.assetId).toBe(tonumber(entry.assetId))
			expect(entry.file).toBe("stall.fbx")
			for group, name in ATLASES do
				local atlas = ledger[name]
				assert(atlas, `the {group} atlas wasn't uploaded`)
				expect(atlas.file).toBe(`{group}_atlas.png`)
				expect(StallAsset.textures[group]).toBe(`rbxassetid://{atlas.assetId}`)
			end
		end)

		it("lists every uploaded part with its export bounds and an atlas it has", function()
			expect(#StallAsset.parts).toBe(#entry.summary.parts)
			for i, mesh in entry.summary.parts do
				local part = StallAsset.parts[i]
				expect(part.name).toBe(mesh.name)
				expect(part.atlas).toBe(mesh.atlas)
				expect(StallAsset.textures[part.atlas] ~= nil).toBe(true)
				expect(part.triangles).toBe(mesh.triangles)
				-- Roblox imports at most 20,000 triangles a mesh
				expect(part.triangles <= 20000).toBe(true)
				expect((part.min - vector(mesh.min)).Magnitude).toBeLessThan(1e-4)
				expect((part.max - vector(mesh.max)).Magnitude).toBeLessThan(1e-4)
				expect((part.offset - vector(mesh.offset)).Magnitude).toBeLessThan(1e-4)
				-- only glass is see-through, and never wholly
				local glass = string.sub(part.name, -5) == "Glass"
				expect(part.transparency > 0).toBe(glass)
				expect(part.transparency < 1).toBe(true)
			end
		end)

		it("frames everything the Market page shows to its picture's box", function()
			for key, size in SHOWN do
				local view = StallAsset.views[key]
				assert(view, `no view of {key}`)
				expect(#view.parts > 0).toBe(true)
				for _, name in view.parts do
					local part = partNamed(name)
					assert(part, `{key}'s part {name} isn't listed`)
					-- seen from in front of it, looking at it
					local middle = (part.min + part.max) / 2 - part.offset
					expect((view.eye - middle).Z).toBeGreaterThan(0)
				end
				expect(math.abs(view.aspect - size[1] / size[2])).toBeLessThan(1e-3)
				expect(view.fov > 0 and view.fov < 90).toBe(true)
			end
			-- and every view is of something the page shows
			for key in StallAsset.views do
				expect(SHOWN[key] ~= nil).toBe(true)
			end
		end)

		it("stands in each pack only potions that pack holds", function()
			expect(#Config.STARTER_PACKS).toBe(#PACKS)
			for i, key in PACKS do
				local potions = StallAsset.potions[key]
				assert(potions and #potions > 0, `no potions stand in {key}`)
				local holds: { [string]: boolean } = {}
				for id in Config.STARTER_PACKS[i].potions do
					local def = Config.POTION_BY_ID[id]
					assert(def, id)
					holds[def.kind] = true
				end
				for _, p in potions do
					expect(ShopAsset.kinds[p.kind] ~= nil).toBe(true)
					expect(holds[p.kind]).toBe(true)
					expect(p.scale > 0 and p.scale <= 1).toBe(true)
				end
			end
			-- nothing else holds potions
			for key in StallAsset.potions do
				expect(key == PACKS[1] or key == PACKS[2]).toBe(true)
			end
		end)
	end)
end
