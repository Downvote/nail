-- The workshop's upgrade props and the forge themes' backdrops
-- (Client.Controllers.Workshop) come from Shared.WorkshopAsset, which
-- tools/workshop/upload.py writes from its ledger of what was uploaded: it
-- must name the uploaded model, its atlas and the six backdrops, list every
-- part Server.Systems.WorkshopMeshes looks for under a prop it has, and
-- have a model and a place for every prop an upgrade puts in the workshop
-- and a backdrop for every theme.
local fs = require("@lune/fs")
local serde = require("@lune/serde")

local LEDGER = "tools/workshop/uploaded.json"
local NAME = "Nail Workshop Props"
local ATLAS = "Nail Workshop Atlas"

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local WorkshopAsset = T.requireSrc("shared/WorkshopAsset")
	local Config = T.requireSrc("shared/Config")
	local ledger = serde.decode("json", fs.readFile(LEDGER))

	describe("Shared.WorkshopAsset", function()
		it("names the uploaded model, its atlas and the backdrops", function()
			local entry = ledger[NAME]
			assert(entry, "the workshop's props weren't uploaded")
			expect(WorkshopAsset.assetId).toBe(tonumber(entry.assetId))
			expect(WorkshopAsset.texture).toBe(`rbxassetid://{ledger[ATLAS].assetId}`)
			for key, image in WorkshopAsset.backdrops do
				expect(image).toBe(`rbxassetid://{ledger["Nail " .. key].assetId}`)
			end
		end)

		-- request: "permanant upgrades in your workshop, like an anvil,
		-- cauldron, statue, etc. that appear in your workshop when you buy
		-- them"
		it("has a model and a place for every prop an upgrade puts in the workshop", function()
			local props = 0
			for _, def in Config.UPGRADES do
				if def.prop then
					props += 1
					local prop = WorkshopAsset.props[def.prop]
					assert(prop, `{def.id}'s prop {def.prop} has no model`)
					assert(#prop.parts > 0, `{def.prop} has no parts`)
				end
			end
			expect(props >= 20).toBe(true)
		end)

		it("puts every part under a prop that lists it, with sane bounds", function()
			local listed: { [string]: string } = {}
			for id, prop in WorkshopAsset.props do
				for _, name in prop.parts do
					listed[name] = id
				end
			end
			local seen: { [string]: boolean } = {}
			for _, part in WorkshopAsset.parts do
				assert(not seen[part.name], `two parts named {part.name}`)
				seen[part.name] = true
				expect(listed[part.name]).toBe(part.prop)
				assert(
					part.kind == "Solid" or part.kind == "Glass" or part.kind == "Glow",
					`{part.name}: {part.kind}`
				)
				if part.kind == "Glow" then
					assert(part.glow ~= nil, `{part.name} glows no colour`)
				end
				if part.kind == "Glass" then
					expect(part.transparency > 0).toBe(true)
				end
				for _, axis in { "X", "Y", "Z" } do
					expect((part.max :: any)[axis] >= (part.min :: any)[axis]).toBe(true)
				end
			end
			for name in listed do
				assert(seen[name], `{name} is listed but has no part`)
			end
		end)

		-- request: "change the background to different locations, like a
		-- volcano"
		it("has a backdrop for every forge theme", function()
			for _, theme in Config.THEMES do
				assert(WorkshopAsset.backdrops[theme.backdrop], `{theme.id} has no backdrop`)
			end
		end)

		it("stands every prop inside the courtyard, clear of the bench", function()
			for id, prop in WorkshopAsset.props do
				local at = prop.at
				assert(
					math.abs(at.X) < 20 and at.Z < 14 and at.Z > -34,
					`{id} stands outside the courtyard`
				)
				-- the bench's stone spans x ±5.1, z -3.1 to 2.3 round the nail
				local onBench = math.abs(at.X) < 4.3 and at.Z > -2.4 and at.Z < 1.6
				assert(not onBench, `{id} stands on the bench`)
			end
		end)
	end)
end
