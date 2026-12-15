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
					expect(
						glow.pulse == "breathe" or glow.pulse == "flame" or glow.pulse == "storm"
					).toBe(true)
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
			expect(live("lightning").glow.pulse).toBe("storm")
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
			for _, id in
				{ "crystalbark", "crystalstone", "impactglass", "frostbirch", "icemoonfir" }
			do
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

		it("flashes a storm now and then, not all the time", function()
			local glow = MaterialLive.get("lightning").glow
			local flashes = 0
			for step = 0, 599 do
				-- each chance of a flash, at the top of its flash
				local t = step / MaterialLive.FLASH_RATE + MaterialLive.FLASH_PEAK
				if MaterialLive.level(glow, t, 0.4) >= 0.99 then
					flashes += 1
				end
			end
			expect(flashes).toBeGreaterThan(5)
			expect(flashes < 120).toBe(true)
		end)

		it("eases a storm's flash in and out (request: ease into the flash)", function()
			local flash = MaterialLive.flash
			expect(flash(-0.1)).toBe(0)
			expect(flash(0)).toBe(0)
			expect(flash(MaterialLive.FLASH_PEAK)).toBe(1)
			expect(flash(10)).toBe(0)
			-- up, then down, never a jump: gentle at the start and the end
			local last = 0
			local peaked = false
			for i = 1, 400 do
				local u = i / 400
				local v = flash(u)
				expect(math.abs(v - last) < 0.03).toBe(true)
				if peaked then
					expect(v <= last + 1e-9).toBe(true)
				else
					expect(v >= last - 1e-9).toBe(true)
				end
				if v >= 1 then
					peaked = true
				end
				last = v
			end
			expect(peaked).toBe(true)
			expect(flash(0.005) < 0.01).toBe(true) -- eases in, not a snap on
		end)

		it("never jumps a storm's glow from one frame to the next", function()
			local glow = MaterialLive.get("lightning").glow
			local last = MaterialLive.level(glow, 0, 0.4)
			local biggest = 0
			for frame = 1, 60 * 120 do
				local level = MaterialLive.level(glow, frame / 60, 0.4)
				biggest = math.max(biggest, math.abs(level - last))
				last = level
			end
			expect(biggest < 0.15).toBe(true)
		end)

		it("gives each material its own phase", function()
			expect(MaterialLive.phase("opal") ~= MaterialLive.phase("ruby")).toBe(true)
			local p = MaterialLive.phase("magma")
			expect(p >= 0 and p < 1).toBe(true)
		end)
	end)
end
