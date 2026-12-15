-- The shop's 3D icons (Client.ShopModels) come from the meshes in
-- Shared.ShopAsset, which tools/shop/upload.py writes from its ledger of
-- what was uploaded: it must name the uploaded model, list the six parts
-- Server.Systems.ShopMeshes and Client.ShopModels look for with the bounds
-- they were exported at, frame each icon round all it shows, and stand in
-- each pack only potions that pack holds.
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Vector3 = roblox.Vector3

local LEDGER = "tools/shop/uploaded.json"
local NAME = "Nail Shop Models"
local PARTS =
	{ "PotionCork", "PotionLiquid", "PotionGlass", "PotionShine", "StarterPack", "ForgerBundle" }
local POTION_PARTS = { "PotionCork", "PotionLiquid", "PotionGlass", "PotionShine" }
-- the order the Robux shop shows Config.STARTER_PACKS in (MarketPage)
local PACKS = { "StarterPack", "ForgerBundle" }

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local ShopAsset = T.requireSrc("shared/ShopAsset")
	local Config = T.requireSrc("shared/Config")
	local entry = serde.decode("json", fs.readFile(LEDGER))[NAME]

	local function vector(v): Vector3
		return Vector3.new(v[1], v[2], v[3])
	end

	local function partNamed(name: string)
		for _, part in ShopAsset.parts do
			if part.name == name then
				return part
			end
		end
		return nil
	end

	local function inside(lo: Vector3, hi: Vector3, view): boolean
		local e = 1e-3
		return lo.X >= view.min.X - e
			and lo.Y >= view.min.Y - e
			and lo.Z >= view.min.Z - e
			and hi.X <= view.max.X + e
			and hi.Y <= view.max.Y + e
			and hi.Z <= view.max.Z + e
	end

	describe("Shared.ShopAsset", function()
		it("names the uploaded model", function()
			assert(entry, "the shop's models weren't uploaded")
			expect(ShopAsset.assetId).toBe(tonumber(entry.assetId))
			expect(entry.file).toBe("shop.fbx")
		end)

		it("lists the six parts the game looks for, with their export bounds", function()
			expect(#ShopAsset.parts).toBe(#PARTS)
			for i, name in PARTS do
				local part = partNamed(name)
				assert(part, `no part named {name}`)
				local mesh = entry.summary.parts[i]
				expect(mesh.name).toBe(ShopAsset.parts[i].name)
				expect(part.triangles).toBe(mesh.triangles)
				-- Roblox imports at most 20,000 triangles a mesh
				expect(part.triangles <= 20000).toBe(true)
				expect((part.min - vector(mesh.min)).Magnitude).toBeLessThan(1e-4)
				expect((part.max - vector(mesh.max)).Magnitude).toBeLessThan(1e-4)
				expect((part.offset - vector(mesh.offset)).Magnitude).toBeLessThan(1e-4)
			end
		end)

		it("stands the potion on its foot at the origin", function()
			for _, name in POTION_PARTS do
				local part = partNamed(name)
				assert(part, name)
				expect(part.offset.Magnitude).toBe(0)
				expect(part.min.Y > -0.05).toBe(true)
			end
			local glass = partNamed("PotionGlass")
			assert(glass, "no PotionGlass")
			expect(math.abs(glass.min.X + glass.max.X)).toBeLessThan(1e-3)
			expect(math.abs(glass.min.Z + glass.max.Z)).toBeLessThan(1e-3)
			expect(glass.min.Y).toBeLessThan(0.1)
		end)

		it("frames each icon round everything it shows", function()
			local potionView = ShopAsset.views.Potion
			assert(potionView, "no view for the potion")
			for _, name in POTION_PARTS do
				local part = partNamed(name)
				assert(part, `no part named {name}`)
				expect(inside(part.min, part.max, potionView)).toBe(true)
			end
			for _, pack in PACKS do
				local view = ShopAsset.views[pack]
				assert(view, `no view for {pack}`)
				local part = partNamed(pack)
				assert(part, `no part named {pack}`)
				expect(inside(part.min - part.offset, part.max - part.offset, view)).toBe(true)
				-- its potions stand inside it too, roughly: each one's foot
				for _, p in ShopAsset.potions[pack] do
					expect(inside(p.at, p.at, view)).toBe(true)
				end
			end
		end)

		it("stands in each pack only potions that pack holds", function()
			expect(#Config.STARTER_PACKS).toBe(#PACKS)
			for i, pack in PACKS do
				local potions = ShopAsset.potions[pack]
				assert(potions and #potions > 0, `no potions stand in {pack}`)
				local holds: { [string]: boolean } = {}
				for id in Config.STARTER_PACKS[i].potions do
					local def = Config.POTION_BY_ID[id]
					assert(def, id)
					holds[def.kind] = true
				end
				for _, p in potions do
					expect(Config.POTION_KIND_BY_ID[p.kind] ~= nil).toBe(true)
					expect(holds[p.kind]).toBe(true)
					expect(p.scale > 0 and p.scale <= 1).toBe(true)
				end
			end
		end)
	end)
end
