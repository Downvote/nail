-- The texture ids the client loads ahead (tools/lookmaps.py): every
-- material's slab has its maps listed, and every painted hammer's atlas.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local LookMaps = T.requireSrc("shared/LookMaps")
	local Config = T.requireSrc("shared/Config")
	local HammerMesh = T.requireSrc("shared/HammerMesh")

	local function valid(ids: { string }?): boolean
		if not ids or #ids == 0 then
			return false
		end
		for _, id in ids do
			if not string.match(id, "^rbxassetid://%d+$") then
				return false
			end
		end
		return true
	end

	describe("LookMaps", function()
		it("lists every material's slab maps", function()
			for _, material in Config.MATERIALS do
				expect(valid(LookMaps.slabs[material.id])).toBe(true)
			end
		end)

		it("lists the atlas of every painted hammer", function()
			for _, info in HammerMesh.hammers do
				expect(valid(LookMaps.hammers[info.atlas])).toBe(true)
			end
		end)
	end)
end
