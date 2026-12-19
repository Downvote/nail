-- Live materials: shifting colour, faint glow, drifting overlays and
-- see-through slabs land where they suit (fire glows, opal shifts, ghosts and
-- gems are see-through, plain woods, stones and metals stay as painted),
-- their numbers stay in range and subtle, and every overlay is uploaded.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local MaterialLive = T.requireSrc("shared/MaterialLive")
	local Config = T.requireSrc("shared/Config")
	local TextureIds = T.requireSrc("shared/TextureIds")

	local function isHex(s: any): boolean
		return type(s) == "string" and string.match(s, "^#%x%x%x%x%x%x$") ~= nil
	end

	describe("the table", function()
		it("names only real materials", function()
			for id in MaterialLive.BY_ID do
				expect(Config.MATERIAL_BY_ID[id] ~= nil).toBe(true)
			end
		end)

		it("keeps every number in range", function()
			for _, live in MaterialLive.BY_ID do
				local shift = live.shift
				if shift then
					expect(#shift.colors >= 2).toBe(true)
					for _, c in shift.colors do
						expect(isHex(c)).toBe(true)
					end
					expect(shift.depth > 0 and shift.depth <= 0.4).toBe(true)
					expect(shift.period >= 6 and shift.period <= 20).toBe(true)
				end
				local glow = live.glow
				if glow then
					expect(isHex(glow.color)).toBe(true)
					expect(glow.strength > 0 and glow.strength <= 1).toBe(true)
					expect(glow.period > 0).toBe(true)
					expect(glow.pulse == "breathe" or glow.pulse == "flame").toBe(true)
				end
				local flow = live.flow
				if flow then
					expect(TextureIds[flow.texture] ~= nil).toBe(true)
					expect(isHex(flow.color)).toBe(true)
					expect(flow.opacity > 0 and flow.opacity <= 0.6).toBe(true)
					expect(flow.speed > 0 and flow.speed <= 0.5).toBe(true)
					expect(flow.studs > 0).toBe(true)
					expect(flow.span > 0 and flow.span <= 1).toBe(true)
				end
				local clear = live.clear
				if clear then
					expect(clear > 0 and clear <= 0.36).toBe(true)
				end
			end
		end)
	end)

	describe("where it lands", function()
		it("has the kinds asked for on the obvious materials", function()
			local function live(id: string)
				local found = MaterialLive.get(id)
				expect(found ~= nil).toBe(true)
				return found
			end
			expect(live("opal").shift ~= nil).toBe(true)
			expect(live("aurorastone").shift ~= nil).toBe(true)
			expect(live("magma").glow ~= nil).toBe(true)
			expect(live("magma").glow.pulse).toBe("flame")
			expect(live("magma").flow.texture).toBe("LiveBlobs")
			expect(live("nebula").flow ~= nil).toBe(true)
			expect(live("stardust").flow.texture).toBe("LiveSpecks")
			expect(live("fogbank").flow.texture).toBe("LiveCloud")
			expect(live("diamond").clear ~= nil).toBe(true)
			expect(live("ruby").clear ~= nil).toBe(true)
			expect(live("ice").clear ~= nil).toBe(true)
			expect(live("ghostiron").clear ~= nil).toBe(true)
		end)

		it("leaves plain materials as painted", function()
			for _, id in
				{
					"oak",
					"pine",
					"stone",
					"granite",
					"iron",
					"steel",
					"brick",
					"leather",
					"marble",
					"gold",
				}
			do
				expect(MaterialLive.get(id) == nil).toBe(true)
			end
		end)

		it("keeps solid things solid", function()
			for _, id in
				{
					"jade",
					"malachite",
					"lapislazuli",
					"opal",
					"permafrost",
					"hourglasssand",
					"solsticestone",
				}
			do
				local found = MaterialLive.get(id)
				expect(found == nil or found.clear == nil).toBe(true)
			end
			-- woods and stones with glassy words in their names
			for _, id in { "crystalbark", "crystalstone", "impactglass", "icemoonfir" } do
				local found = MaterialLive.get(id)
				expect(found == nil or found.clear == nil).toBe(true)
			end
		end)

		it("doesn't light what only sounds bright", function()
			for _, id in { "starlingplume", "starshiphull", "sunkenbronze" } do
				local found = MaterialLive.get(id)
				expect(found == nil or found.glow == nil).toBe(true)
			end
		end)

		it("is a large part of the catalogue, not all of it", function()
			local counts = MaterialLive.counts()
			expect(counts.any).toBeGreaterThan(300)
			expect(counts.any < #Config.MATERIALS).toBe(true)
			expect(counts.glow).toBeGreaterThan(150)
			expect(counts.shift).toBeGreaterThan(100)
			expect(counts.flow).toBeGreaterThan(80)
			expect(counts.clear).toBeGreaterThan(80)
		end)

		it("gives rarer materials more", function()
			-- a common gem and a far rarer one see-through by the same rule
			expect(MaterialLive.get("idealdiamond").clear > MaterialLive.get("diamond").clear).toBe(
				true
			)
		end)
	end)

	describe("over time", function()
		it("tints only toward the hue, never darker than its depth allows", function()
			for _, live in MaterialLive.BY_ID do
				local shift = live.shift
				if shift then
					for step = 0, 40 do
						local r, g, b = MaterialLive.tint(shift, step * 0.73, 0.2)
						local top = math.max(r, g, b)
						expect(math.abs(top - 1) < 1e-6).toBe(true)
						expect(math.min(r, g, b) >= 1 - shift.depth - 1e-6).toBe(true)
					end
				end
			end
		end)

		it("comes round again after a whole period", function()
			local shift = MaterialLive.get("opal").shift
			local r1, g1, b1 = MaterialLive.tint(shift, 3, 0.5)
			local r2, g2, b2 = MaterialLive.tint(shift, 3 + shift.period, 0.5)
			expect(math.abs(r1 - r2) + math.abs(g1 - g2) + math.abs(b1 - b2) < 1e-6).toBe(true)
		end)

		it("keeps a glow between dim and full", function()
			for _, live in MaterialLive.BY_ID do
				local glow = live.glow
				if glow then
					for step = 0, 60 do
						local level = MaterialLive.level(glow, step * 0.37, 0.3)
						expect(level >= 0.5 and level <= 1).toBe(true)
					end
				end
			end
		end)

		it("never flickers: a glow moves slowly (request: some materials flicker)", function()
			-- Client.LiveLook redraws 20 times a second; between two of its
			-- steps no glow (fire's included) may change by more than 0.02
			for id, live in MaterialLive.BY_ID do
				local glow = live.glow
				if glow then
					local phase = MaterialLive.phase(id)
					local last = MaterialLive.level(glow, 0, phase)
					for step = 1, 600 do
						local level = MaterialLive.level(glow, step / 20, phase)
						if math.abs(level - last) > 0.02 then
							error(`{id} ({glow.pulse}) jumps {math.abs(level - last)} in 1/20 s`)
						end
						last = level
					end
				end
			end
		end)

		it("lays no glow film over a see-through material", function()
			-- a film the same size and place as a see-through part is a second
			-- see-through part on top of it, which Roblox may draw in either
			-- order from frame to frame
			local films, clearGlows = 0, 0
			for _, live in MaterialLive.BY_ID do
				if live.glow and live.clear then
					clearGlows += 1
					expect(MaterialLive.film(live)).toBe(false)
				elseif live.glow then
					films += 1
					expect(MaterialLive.film(live)).toBe(true)
				else
					expect(MaterialLive.film(live)).toBe(false)
				end
			end
			expect(clearGlows > 50).toBe(true)
			expect(films > 150).toBe(true)
			local flame = MaterialLive.get("flamecrystal")
			expect(flame.glow ~= nil and flame.clear ~= nil).toBe(true)
			expect(MaterialLive.film(flame)).toBe(false)
		end)

		it(
			"gives no storm or lightning material a glow (request: remove the storm effect)",
			function()
				-- the 20 still in the game that had a storm's hum and flashes
				for _, id in
					{
						"fulgurite",
						"thunderegg",
						"stormstone",
						"thunderstone",
						"lightning",
						"stormore",
						"stormrock",
						"lightningore",
						"thunderoak",
						"tempestglass",
						"thunderorb",
						"pulsarpine",
						"ionstorm",
						"pulsar",
						"magnetar",
						"spiritspark",
						"boltforgediron",
						"primalspark",
						"eyeofthestorm",
						"bottledlightning",
					}
				do
					expect(Config.MATERIAL_BY_ID[id] ~= nil).toBe(true)
					local live = MaterialLive.get(id)
					expect(live == nil or live.glow == nil).toBe(true)
				end
			end
		)

		it("gives each material its own phase", function()
			expect(MaterialLive.phase("opal") ~= MaterialLive.phase("ruby")).toBe(true)
			local p = MaterialLive.phase("magma")
			expect(p >= 0 and p < 1).toBe(true)
		end)
	end)
end
