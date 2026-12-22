-- Slabs, hammers and socket fittings wear every map they were painted with:
-- colour, normal and roughness (metal where any of it is metal, a glow mask
-- where it glows). Only the colour maps were made lighter and calmer
-- (tools/maps/style.py); for a while the looks wore their colour alone, with
-- one shared matte roughness image, and that was undone.
local fs = require("@lune/fs")
local serde = require("@lune/serde")

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect

	local FOLDERS = { "assets/slabs", "assets/hammers", "assets/sockets" }

	local function looks(): { { file: string, props: { [string]: any } } }
		local out = {}
		for _, folder in FOLDERS do
			for _, name in fs.readDir(folder) do
				if name:match("%.model%.json$") then
					local model = serde.decode("json", fs.readFile(`{folder}/{name}`))
					if model.className == "SurfaceAppearance" then
						table.insert(out, { file = `{folder}/{name}`, props = model.properties })
					end
				end
			end
		end
		return out
	end

	describe("looks", function()
		it("are found in every folder", function()
			local seen = {}
			for _, look in looks() do
				seen[look.file:match("^(assets/%a+)/")] = true
			end
			for _, folder in FOLDERS do
				expect(seen[folder]).toBe(true)
			end
		end)

		it("wear a colour, a normal and a roughness map", function()
			for _, look in looks() do
				expect(type(look.props.ColorMap)).toBe("string")
				expect(type(look.props.NormalMap)).toBe("string")
				expect(type(look.props.RoughnessMap)).toBe("string")
			end
		end)

		it("give each slab its own roughness, not one shared image", function()
			-- a recolour wears its base's roughness unchanged, and an image
			-- with the same bytes is uploaded once (tools/slabs/upload.py
			-- same_image), so a base and its recolours share one; nothing
			-- else may (tools/slabs/derived.json: recolour -> base)
			local derived = serde.decode("json", fs.readFile("tools/slabs/derived.json"))
			local function root(id: string): string
				local seen = {}
				while derived[id] and not seen[id] do
					seen[id] = true
					id = derived[id]
				end
				return id
			end
			local owner, slabs = {}, 0
			for _, look in looks() do
				local id = look.file:match("^assets/slabs/(%w+)%.model%.json$")
				if id then
					slabs += 1
					local map = look.props.RoughnessMap
					local first = owner[map]
					if first == nil then
						owner[map] = root(id)
					else
						expect(first).toBe(root(id))
					end
				end
			end
			expect(slabs > 0).toBe(true)
		end)

		it("glow only with a mask, a tint and a strength together", function()
			for _, look in looks() do
				local p = look.props
				local any = p.EmissiveMaskContent ~= nil
					or p.EmissiveStrength ~= nil
					or p.EmissiveTint ~= nil
				local all = p.EmissiveMaskContent ~= nil
					and p.EmissiveStrength ~= nil
					and p.EmissiveTint ~= nil
				expect(any == all).toBe(true)
			end
		end)
	end)
end
