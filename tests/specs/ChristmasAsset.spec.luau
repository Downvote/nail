-- The courtyard's Christmas set (request: "make the workshop christmas
-- themed", "add christmas decor and add snow on top of the roof") comes
-- from Shared.ChristmasAsset, which tools/christmas/upload.py writes from
-- its ledger of what was uploaded: it must name the uploaded model and its
-- pictures, have both copies of every solid mesh, and keep the bench, the
-- slab and the walk in front of the camera clear.
local fs = require("@lune/fs")
local serde = require("@lune/serde")

local LEDGER = "tools/christmas/uploaded.json"

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local ChristmasAsset = T.requireSrc("shared/ChristmasAsset")
	local ledger = serde.decode("json", fs.readFile(LEDGER))

	local function named(name: string): any
		for _, part in ChristmasAsset.parts do
			if part.name == name then
				return part
			end
		end
		return nil
	end

	describe("Shared.ChristmasAsset", function()
		it("names the uploaded model and its pictures", function()
			expect(ChristmasAsset.assetId).toBe(tonumber(ledger["Nail Christmas Set"].assetId))
			for key, image in ChristmasAsset.pictures do
				expect(image).toBe(`rbxassetid://{ledger["Nail Christmas " .. key].assetId}`)
			end
			expect(ChristmasAsset.flake).toBe(
				`rbxassetid://{ledger["Nail Christmas Flake"].assetId}`
			)
		end)

		it("has snow on the roofs and the decorations", function()
			for _, name in { "SnowRoofs", "SnowCaps", "SnowGround", "Props", "Bows", "Garland" } do
				assert(named(name), `no {name}`)
			end
			-- the roofs' snow lies on the roofs, over both halls
			local roofs = named("SnowRoofs")
			expect(roofs.max.Y > 15).toBe(true)
			expect(roofs.min.X < -12 and roofs.max.X > 12).toBe(true)
		end)

		-- request: "remove the candycanes, snowman, christmas tree"
		it("has no tree with its star, and nothing as tall as the snowman was", function()
			for _, name in { "Tree", "TreeBaked", "Star" } do
				expect(named(name)).toBe(nil)
			end
			expect(named("Props").max.Y < 4.5).toBe(true)
		end)

		it("has a copy for the live light and one for the even light", function()
			for _, part in ChristmasAsset.parts do
				if part.kind == "Glow" then
					assert(part.glow, `{part.name} glows no colour`)
					expect(part.look).toBe("both")
				else
					expect(part.kind).toBe("Solid")
					assert(ChristmasAsset.pictures[part.sheet], `{part.name} wears no picture`)
					if part.look == "live" then
						local other = named(part.name .. "Baked")
						assert(other, `{part.name} has no baked copy`)
						expect(other.look).toBe("baked")
						expect(other.triangles).toBe(part.triangles)
						expect((other.min - part.min).Magnitude < 0.001).toBe(true)
						expect((other.max - part.max).Magnitude < 0.001).toBe(true)
					else
						expect(part.look).toBe("baked")
					end
				end
			end
		end)

		it("keeps every mesh under Roblox's triangle limit", function()
			for _, part in ChristmasAsset.parts do
				assert(part.triangles < 20000, `{part.name} has {part.triangles}`)
			end
		end)
	end)
end
