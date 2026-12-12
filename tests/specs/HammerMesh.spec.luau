-- The painted hammer meshes: one for every hammer, each a head and a handle
-- exported round its own origin, measured as the head really is.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local HammerMesh = T.requireSrc("shared/HammerMesh")
	local Config = T.requireSrc("shared/Config")
	local HammerAssets = T.requireSrc("shared/HammerAssets")

	local parts = {}
	for _, part in HammerMesh.parts do
		parts[part.name] = part
	end

	describe("HammerMesh", function()
		it("has a head and a handle for every hammer", function()
			for _, template in Config.HAMMERS do
				local info = HammerMesh.hammers[template.id]
				expect(info ~= nil).toBe(true)
				expect(parts[info.head] ~= nil).toBe(true)
				expect(parts[info.handle] ~= nil).toBe(true)
			end
		end)

		it("measures each head as it was exported", function()
			for _, info in HammerMesh.hammers do
				local head = parts[info.head]
				local lo = head.min - info.origin
				local hi = head.max - info.origin
				-- the striking face is the head's front
				expect(math.abs(lo.X - info.face) < 0.02).toBe(true)
				-- the head is round the origin, the handle goes through it
				expect(lo.X < 0 and hi.X > 0 and lo.Z < 0 and hi.Z > 0).toBe(true)
				expect(info.radius >= 0.3 and info.radius < 1.2).toBe(true)
				expect(info.body.x0 < info.body.x1).toBe(true)
			end
		end)

		it("ends every handle at the grip", function()
			for _, info in HammerMesh.hammers do
				local handle = parts[info.handle]
				local bottom = handle.max.Z - info.origin.Z
				expect(math.abs(bottom - HammerAssets.GRIP_END) < 0.1).toBe(true)
			end
		end)

		it("has every atlas's colour map once uploaded", function()
			for _, info in HammerMesh.hammers do
				local head = parts[info.head]
				if HammerMesh.assetIds[head.model] ~= 0 then
					expect(HammerMesh.colorMaps[info.atlas] ~= nil).toBe(true)
				end
			end
		end)

		it("keeps a hammer's head and handle in one model", function()
			for _, info in HammerMesh.hammers do
				local head, handle = parts[info.head], parts[info.handle]
				expect(head.model).toBe(handle.model)
				expect(HammerMesh.assetIds[head.model] ~= nil).toBe(true)
			end
		end)
	end)
end
