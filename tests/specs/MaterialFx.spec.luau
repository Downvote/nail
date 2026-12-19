-- Material effects: every entry names a real material and a known effect,
-- every effect's numbers make a valid ParticleEmitter and its sprite is
-- uploaded, and they stay subtle (few layers, low rates, plain materials bare).
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local MaterialFx = T.requireSrc("shared/MaterialFx")
	local Config = T.requireSrc("shared/Config")
	local TextureIds = T.requireSrc("shared/TextureIds")

	local function isHex(s: any): boolean
		return type(s) == "string" and string.match(s, "^#%x%x%x%x%x%x$") ~= nil
	end

	describe("the switch", function()
		it("is off: no material makes particles", function()
			expect(MaterialFx.ON).toBe(false)
		end)
	end)

	describe("the table", function()
		it("names only real materials", function()
			for id in MaterialFx.BY_ID do
				expect(Config.MATERIAL_BY_ID[id] ~= nil).toBe(true)
			end
		end)

		it("gives each at most two layers of known kinds, in hex colours", function()
			for _, layers in MaterialFx.BY_ID do
				expect(#layers >= 1 and #layers <= 2).toBe(true)
				for _, layer in layers do
					expect(MaterialFx.KINDS[layer.kind] ~= nil).toBe(true)
					expect(isHex(layer.color)).toBe(true)
					expect(layer.color2 == nil or isHex(layer.color2)).toBe(true)
					local k = layer.rate or 1
					expect(k > 0 and k <= 1.5).toBe(true)
				end
			end
		end)

		it("has the examples asked for", function()
			local function has(id: string, kind: string): boolean
				for _, layer in MaterialFx.layers(id) do
					if layer.kind == kind then
						return true
					end
				end
				return false
			end
			expect(has("molten", "flames")).toBe(true)
			expect(has("emerald", "mist")).toBe(true)
			expect(has("mosswood", "motes")).toBe(true)
			expect(has("verdant", "motes")).toBe(true)
		end)

		it("leaves plain materials bare", function()
			for _, id in { "oak", "pine", "stone", "granite", "iron", "steel", "brick", "leather" } do
				expect(#MaterialFx.layers(id)).toBe(0)
			end
		end)

		it("is a part of the catalogue, not all of it", function()
			local n = 0
			for _ in MaterialFx.BY_ID do
				n += 1
			end
			expect(n).toBeGreaterThan(60)
			expect(n).toBeLessThan(#Config.MATERIALS)
		end)
	end)

	describe("the kinds", function()
		local function validCurve(curve: { { number } }, lo: number, hi: number): boolean
			if #curve < 1 or #curve > 20 then
				return false
			end
			if curve[1][1] ~= 0 or curve[#curve][1] ~= 1 then
				return false
			end
			for i, p in curve do
				if p[2] < lo or p[2] > hi then
					return false
				end
				if i > 1 and p[1] <= curve[i - 1][1] then
					return false
				end
			end
			return true
		end

		it("make valid emitters with uploaded sprites", function()
			for _, preset in MaterialFx.KINDS do
				expect(type(TextureIds[preset.texture])).toBe("string")
				expect(validCurve(preset.size, 0, 3)).toBe(true)
				expect(validCurve(preset.transparency, 0, 1)).toBe(true)
				expect(preset.lifetime[1] > 0 and preset.lifetime[1] <= preset.lifetime[2]).toBe(
					true
				)
				expect(preset.lifetime[2] <= 6).toBe(true) -- MaterialAura's LONGEST
				expect(preset.speed[1] >= 0 and preset.speed[1] <= preset.speed[2]).toBe(true)
				expect(preset.rotation[1] <= preset.rotation[2]).toBe(true)
				expect(preset.spin[1] <= preset.spin[2]).toBe(true)
				expect(preset.light >= 0 and preset.light <= 1).toBe(true)
				expect(#preset.accel).toBe(3)
				expect(preset.field == "top" or preset.field == "around" or preset.field == "skin").toBe(
					true
				)
			end
		end)

		it("stay subtle: few particles a second off a whole slab", function()
			for _, layers in MaterialFx.BY_ID do
				local total = 0
				for _, layer in layers do
					total += MaterialFx.KINDS[layer.kind].rate * (layer.rate or 1)
				end
				expect(total <= 24).toBe(true)
			end
		end)

		it("glows only from round sprites, never streaks", function()
			-- the flame tongue is the one long shape, and it rises upright
			for name, preset in MaterialFx.KINDS do
				if preset.light >= 0.5 then
					local ok = preset.texture == "FxDot"
						or preset.texture == "FxTwinkle"
						or preset.texture == "FxFlake"
						or preset.texture == "FxFlame"
					if not ok then
						print(name)
					end
					expect(ok).toBe(true)
				end
			end
		end)
	end)

	describe("scale", function()
		it("leaves a slab on the bench as it is", function()
			local slab = MaterialFx.SLAB
			local size, rate = MaterialFx.scale(slab[1], slab[2], slab[3])
			expect(size).toBeNear(1, 1e-9)
			expect(rate).toBeNear(1, 1e-9)
		end)

		it("shrinks small parts, but never to nothing", function()
			local size, rate = MaterialFx.scale(0.6, 0.3, 0.3)
			expect(size).toBeNear(0.3, 1e-9)
			expect(rate).toBeNear(0.25, 1e-9)
			local s2, r2 = MaterialFx.scale(2, 0.8, 0.8)
			expect(s2 > size and s2 < 1).toBe(true)
			expect(r2 > rate and r2 < 1).toBe(true)
		end)
	end)
end
