-- The shop's 3D icons (Client.ShopModels) come from the meshes in
-- Shared.ShopAsset, which tools/shop/upload.py writes from its ledger of
-- what was uploaded: it must name the uploaded model and the potion atlas,
-- list the parts Server.Systems.ShopMeshes and Client.ShopModels look for
-- (three for each potion kind, one for each pack) with the bounds they were
-- exported at, give every kind in Config its own bottle standing on its
-- foot, frame each icon round all it shows, and stand in each pack only
-- potions that pack holds.
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Vector3 = roblox.Vector3

local LEDGER = "tools/shop/uploaded.json"
local NAME = "Nail Shop Models"
local ATLAS_NAME = "Nail Potion Atlas"
-- each potion kind's parts, after its capitalised id
local PIECES = { "Body", "Glass", "Shine" }
-- the order the Robux shop shows Config.STARTER_PACKS in (MarketPage)
local PACKS = { "StarterPack", "ForgerBundle" }
-- kinds removed from Config after the model was uploaded (request: "Remove
-- fortune potions"): their bottles stay in the model, unused, rather than
-- upload it again for that alone
local RETIRED = { "fortune" }

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local ShopAsset = T.requireSrc("shared/ShopAsset")
	local Config = T.requireSrc("shared/Config")
	local ledger = serde.decode("json", fs.readFile(LEDGER))
	local entry = ledger[NAME]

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

	local function partsOf(id: string): { string }
		local stem = string.upper(string.sub(id, 1, 1)) .. string.sub(id, 2)
		local names = {}
		for _, piece in PIECES do
			table.insert(names, stem .. piece)
		end
		return names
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
		it("names the uploaded model and the potion atlas", function()
			assert(entry, "the shop's models weren't uploaded")
			expect(ShopAsset.assetId).toBe(tonumber(entry.assetId))
			expect(entry.file).toBe("shop.fbx")
			local atlas = ledger[ATLAS_NAME]
			assert(atlas, "the potion atlas wasn't uploaded")
			expect(atlas.file).toBe("potion_atlas.png")
			expect(ShopAsset.textureId).toBe(`rbxassetid://{atlas.assetId}`)
		end)

		it(
			"lists three parts for every potion kind and one per pack, with their export bounds",
			function()
				local names = {}
				for _, def in Config.POTION_KINDS do
					for _, name in partsOf(def.id) do
						table.insert(names, name)
					end
				end
				for _, id in RETIRED do
					expect(Config.POTION_KIND_BY_ID[id]).toBe(nil)
					for _, name in partsOf(id) do
						table.insert(names, name)
					end
				end
				for _, pack in PACKS do
					table.insert(names, pack)
				end
				expect(#ShopAsset.parts).toBe(#names)
				expect(#entry.summary.parts).toBe(#names)
				-- the module lists the parts in the order they were uploaded
				for i, mesh in entry.summary.parts do
					expect(mesh.name).toBe(ShopAsset.parts[i].name)
				end
				for _, name in names do
					local part = partNamed(name)
					assert(part, `no part named {name}`)
					local mesh
					for _, m in entry.summary.parts do
						if m.name == name then
							mesh = m
						end
					end
					assert(mesh, `{name} wasn't uploaded`)
					expect(part.triangles).toBe(mesh.triangles)
					-- Roblox imports at most 20,000 triangles a mesh
					expect(part.triangles <= 20000).toBe(true)
					expect((part.min - vector(mesh.min)).Magnitude).toBeLessThan(1e-4)
					expect((part.max - vector(mesh.max)).Magnitude).toBeLessThan(1e-4)
					expect((part.offset - vector(mesh.offset)).Magnitude).toBeLessThan(1e-4)
				end
			end
		)

		it("gives every potion kind its own bottle, standing on its foot", function()
			local count = 0
			for _ in ShopAsset.kinds do
				count += 1
			end
			-- and no other: Control's and Overdrive's went with the potions
			expect(count).toBe(#Config.POTION_KINDS)
			expect(ShopAsset.kinds.control).toBe(nil)
			expect(ShopAsset.kinds.overdrive).toBe(nil)
			expect(ShopAsset.kinds.steady).toBe(nil)
			expect(ShopAsset.kinds.instant).toBe(nil)
			for _, def in Config.POTION_KINDS do
				local kind = ShopAsset.kinds[def.id]
				assert(kind, `no bottle for {def.id}`)
				local want = partsOf(def.id)
				expect(#kind.parts).toBe(#want)
				for i, name in want do
					expect(kind.parts[i]).toBe(name)
					local part = partNamed(name)
					assert(part, `no part named {name}`)
					-- the camera fits the kind's bounds: every part is inside
					expect(inside(part.min - part.offset, part.max - part.offset, kind)).toBe(true)
				end
				-- its foot at the origin, the bottle centred across
				expect(math.abs(kind.min.Y)).toBeLessThan(0.05)
				expect(math.abs(kind.min.X + kind.max.X)).toBeLessThan(1e-3)
				expect(kind.max.Y).toBeGreaterThan(1)
			end
		end)

		it("frames each pack round everything it shows", function()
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
					expect(ShopAsset.kinds[p.kind] ~= nil).toBe(true)
					expect(holds[p.kind]).toBe(true)
					expect(p.scale > 0 and p.scale <= 1).toBe(true)
				end
			end
		end)
	end)
end
