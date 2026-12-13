-- Slabs, hammers and socket fittings wear their light painted into their
-- colour, as the workspace's parts do (tools/maps/style.py): each look is a
-- colour map (and a glow mask, where it glows) with one shared, plain matte
-- roughness image, and no normal or metal map.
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

	describe("painted looks", function()
		it("are found in every folder", function()
			local seen = {}
			for _, look in looks() do
				seen[look.file:match("^(assets/%a+)/")] = true
			end
			for _, folder in FOLDERS do
				expect(seen[folder]).toBe(true)
			end
		end)

		it("wear a colour map and no normal or metal map", function()
			for _, look in looks() do
				expect(type(look.props.ColorMap)).toBe("string")
				expect(look.props.NormalMap).toBe(nil)
				expect(look.props.MetalnessMap).toBe(nil)
			end
		end)

		it("all share one matte roughness image", function()
			local matte: string? = nil
			for _, look in looks() do
				local rough = look.props.RoughnessMap
				expect(type(rough)).toBe("string")
				matte = matte or rough
				expect(rough).toBe(matte)
			end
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
