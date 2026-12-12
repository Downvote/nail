-- Boss arenas: every boss has one, every layer is well formed, nothing is
-- put between the camera and the nails, the particle counts stay modest,
-- and the strength, share, flare, ramp and fade curves behave.
local roblox = require("@lune/roblox")
local Vector3 = roblox.Vector3

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local BossArena = T.requireSrc("shared/BossArena")
	local Config = T.requireSrc("shared/Config")

	local function hex(s: string): boolean
		return string.match(s, "^#%x%x%x%x%x%x$") ~= nil
	end

	-- the room a layer's particles take up: its box, and for anything that
	-- falls, everything below it down to the ground
	local function reach(l): (Vector3, Vector3)
		local lo = l.offset - l.size / 2
		local hi = l.offset + l.size / 2
		if l.direction == "down" or l.acceleration.Y < 0 then
			lo = Vector3.new(lo.X, 0, lo.Z)
		end
		return lo, hi
	end

	local function overlaps(alo: Vector3, ahi: Vector3, blo: Vector3, bhi: Vector3): boolean
		return alo.X < bhi.X
			and ahi.X > blo.X
			and alo.Y < bhi.Y
			and ahi.Y > blo.Y
			and alo.Z < bhi.Z
			and ahi.Z > blo.Z
	end

	describe("arenas", function()
		it("exist for every boss", function()
			for _, boss in Config.BOSSES do
				expect(BossArena.ARENAS[boss.id] ~= nil).toBe(true)
			end
		end)

		it("have well-formed layers", function()
			for _, arena in BossArena.ARENAS do
				expect(#arena.layers > 0).toBe(true)
				local names = {}
				for _, l in arena.layers do
					expect(names[l.name] == nil).toBe(true)
					names[l.name] = true
					expect(BossArena.TEXTURES[l.texture] ~= nil).toBe(true)
					expect(#l.colors >= 1).toBe(true)
					for _, c in l.colors do
						expect(hex(c)).toBe(true)
					end
					expect(#l.sizes >= 2).toBe(true)
					for _, s in l.sizes do
						expect(s > 0).toBe(true)
					end
					expect(l.sizeJitter >= 0 and l.sizeJitter < l.sizes[1]).toBe(true)
					expect(l.opacity > 0 and l.opacity <= 1).toBe(true)
					expect(l.fadeIn >= 0 and l.fadeOut >= 0 and l.fadeIn + l.fadeOut < 1).toBe(true)
					expect(l.rate > 0).toBe(true)
					expect(l.lifetime[1] > 0 and l.lifetime[1] <= l.lifetime[2]).toBe(true)
					expect(l.speed[1] >= 0 and l.speed[1] <= l.speed[2]).toBe(true)
					expect(l.from >= 0 and l.from < 1).toBe(true)
					expect(l.flare >= 0).toBe(true)
					expect(l.glow >= 0 and l.glow <= 1 and l.lit >= 0 and l.lit <= 1).toBe(true)
					local flipbook = BossArena.TEXTURES[l.texture] ~= "1x1"
					expect((l.fps ~= nil) == flipbook).toBe(true)
				end
			end
		end)

		it("keep clear of the view of the nails", function()
			local s = BossArena.SIGHTLINE
			for id, arena in BossArena.ARENAS do
				for _, l in arena.layers do
					local lo, hi = reach(l)
					if overlaps(lo, hi, s.min, s.max) then
						error(`{id}.{l.name} is in the way of the nails`)
					end
				end
				for _, light in arena.lights do
					expect(light.offset.Z < s.min.Z or math.abs(light.offset.X) > s.max.X).toBe(
						true
					)
				end
			end
		end)

		it("stay on the paving, between the walls", function()
			for id, arena in BossArena.ARENAS do
				for _, l in arena.layers do
					local lo, hi = reach(l)
					if lo.X < -8 or hi.X > 8 or lo.Z < -20 or lo.Y < 0 then
						error(`{id}.{l.name} reaches past the courtyard`)
					end
				end
			end
		end)

		it("keep a modest number of particles in the air", function()
			for id, arena in BossArena.ARENAS do
				local total = 0
				for _, l in arena.layers do
					total += BossArena.load(l)
				end
				if total > 450 then
					error(`{id} keeps {total} particles up`)
				end
				expect(#arena.lights <= 3).toBe(true)
				for _, light in arena.lights do
					expect(hex(light.color)).toBe(true)
					expect(light.range > 0 and light.range <= 20).toBe(true)
					expect(light.flicker >= 0 and light.flicker < 1).toBe(true)
				end
			end
		end)

		it("have a gentle colour grade", function()
			for _, arena in BossArena.ARENAS do
				local g = arena.grade
				expect(hex(g.tint) and hex(g.haze)).toBe(true)
				expect(math.abs(g.saturation) <= 0.25 and math.abs(g.contrast) <= 0.25).toBe(true)
				expect(math.abs(g.brightness) <= 0.1).toBe(true)
				expect(g.hazeAmount >= 0 and g.hazeAmount <= 1).toBe(true)
			end
		end)
	end)

	describe("strength", function()
		it("runs from BASE at the starting depth to 1 at home", function()
			expect(BossArena.strength(0)).toBe(BossArena.BASE)
			expect(BossArena.strength(Config.BOSS_START_DEPTH)).toBe(BossArena.BASE)
			expect(BossArena.strength(1)).toBe(1)
			local last = 0
			for i = 0, 20 do
				local s = BossArena.strength(i / 20)
				expect(s >= last).toBe(true)
				last = s
			end
		end)

		it("brings each layer in from its own point", function()
			expect(BossArena.share(0.5, 0.4)).toBe(0)
			expect(BossArena.share(0.5, 0.5)).toBe(0)
			expect(BossArena.share(0.5, 0.75)).toBe(0.5)
			expect(BossArena.share(0.5, 1)).toBe(1)
			expect(BossArena.share(0, 0.3)).toBe(0.3)
		end)

		it("flares up fast and dies away", function()
			expect(BossArena.flare(-0.1)).toBe(0)
			expect(BossArena.flare(0)).toBe(0)
			expect(BossArena.flare(0.25)).toBe(1)
			expect(BossArena.flare(BossArena.FLARE_TIME)).toBe(0)
			local last = 1
			for i = 1, 20 do
				local f = BossArena.flare(0.25 + i / 20 * (BossArena.FLARE_TIME - 0.25))
				expect(f <= last and f >= 0).toBe(true)
				last = f
			end
		end)

		it("comes in and dies away smoothly", function()
			expect(BossArena.ramp(0)).toBe(0)
			expect(BossArena.ramp(BossArena.RISE)).toBe(1)
			expect(BossArena.fade(0)).toBe(1)
			expect(BossArena.fade(BossArena.FADE)).toBe(0)
		end)
	end)
end
