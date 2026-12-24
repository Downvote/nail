-- The Daily Wheel: its prizes, spins a day (two with VIP), the rigged first
-- spin, where the wheel stops; and the wheel's own potions (Blessing,
-- Elixir) on the bench.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Wheel = T.requireSrc("shared/Logic/Wheel")
	local Potions = T.requireSrc("shared/Logic/Potions")
	local Stats = T.requireSrc("shared/Logic/Stats")
	local Build = T.requireSrc("shared/Logic/Build")

	local DAY = Config.WHEEL.day
	local NOW = 400 * DAY + 3600 -- 01:00 UTC on day 400
	local VIP = { vip = true }

	describe("the prizes", function()
		it("has weights that add up to 100 and prizes that exist", function()
			local total = 0
			for _, segment in Config.WHEEL.segments do
				total += segment.weight
				expect(Config.POTION_BY_ID[segment.potion] ~= nil).toBe(true)
				expect(segment.count >= 1).toBe(true)
				expect(segment.weight).toBeGreaterThan(0)
			end
			expect(total).toBe(100)
			local sum = 0
			for i = 1, Wheel.COUNT do
				sum += Wheel.chance(i)
			end
			expect(sum).toBeNear(1)
		end)

		it("gives mostly strong potions (Epic and up), all of them its own", function()
			local strong, only = 0, 0
			for i, segment in Config.WHEEL.segments do
				local potion = Config.POTION_BY_ID[segment.potion]
				if potion.tier >= 4 then
					strong += Wheel.chance(i)
				end
				expect(potion.tier >= 3).toBe(true)
				if Potions.wheelOnly(potion) then
					only += Wheel.chance(i)
				end
			end
			expect(strong).toBeGreaterThan(0.6)
			expect(only).toBeNear(1)
		end)

		it("keeps the wheel's own potions out of the market", function()
			for tier = 1, #Config.POTION_TIERS do
				for _, potion in Potions.ofTier(tier) do
					expect(Potions.wheelOnly(potion)).toBe(false)
				end
			end
			expect(Potions.wheelOnly(Config.POTION_BY_ID.blessing6)).toBe(true)
			expect(Potions.wheelOnly(Config.POTION_BY_ID.elixir5)).toBe(true)
			expect(Potions.wheelOnly(Config.POTION_BY_ID.luck6)).toBe(false)
		end)

		-- request: "Make the wheel blessing only x1.2" (it was x1.5), then
		-- "Halve their durations as well" (it was a day)
		it(
			"has the 1% Blessing: final luck x1.2 for 12 hours, stronger than the Legendary one",
			function()
				local first = Config.WHEEL.segments[Wheel.FIRST]
				expect(first.potion).toBe(Config.WHEEL.first)
				expect(first.potion).toBe("blessing6")
				expect(Wheel.chance(Wheel.FIRST)).toBeNear(0.01)
				local blessing = Config.POTION_BY_ID.blessing6
				expect(blessing.strength).toBe(1.2)
				-- (which is no longer on the wheel; those won before still work)
				expect(Config.POTION_BY_ID.blessing5.strength).toBe(1.125)
				expect(Config.POTION_BY_ID.blessing5.strength).toBeLessThan(blessing.strength)
				expect(blessing.minutes).toBe(12 * 60)
				expect(Potions.realTime(blessing.kind)).toBe(true)
				expect(Potions.realTime("luck")).toBe(false)
			end
		)
	end)

	describe("spins a day", function()
		it("gives one spin a day, two with VIP", function()
			local state = Wheel.fresh()
			expect(Wheel.left(state, NOW, nil)).toBe(1)
			expect(Wheel.left(state, NOW, VIP)).toBe(2)
			expect(Wheel.spin(state, NOW, nil, 0.5) ~= nil).toBe(true)
			expect(Wheel.left(state, NOW, nil)).toBe(0)
			local none, why = Wheel.spin(state, NOW + 60, nil, 0.5)
			expect(none).toBe(nil)
			expect(why).toBe("none")
			-- VIP bought later the same day: the second spin is there at once
			expect(Wheel.left(state, NOW, VIP)).toBe(1)
			expect(Wheel.spin(state, NOW + 120, VIP, 0.5) ~= nil).toBe(true)
			expect(Wheel.left(state, NOW, VIP)).toBe(0)
			expect(Wheel.spin(state, NOW + 180, VIP, 0.5)).toBe(nil)
			expect(state.spins).toBe(2)
		end)

		it("starts a new day at 00:00 UTC, without carrying spins over", function()
			local state = Wheel.fresh()
			Wheel.spin(state, NOW, nil, 0.5)
			local midnight = Wheel.nextDay(NOW)
			expect(midnight).toBe(401 * DAY)
			expect(Wheel.left(state, midnight - 1, nil)).toBe(0)
			expect(Wheel.left(state, midnight, nil)).toBe(1)
			-- days missed don't add up
			expect(Wheel.left(state, midnight + 5 * DAY, VIP)).toBe(2)
			Wheel.spin(state, midnight, nil, 0.5)
			expect(state.day).toBe(401)
			expect(state.used).toBe(1)
		end)
	end)

	describe("the draw", function()
		it("lands the first spin ever on the Blessing, whatever the draw", function()
			for _, u in { 0, 0.3, 0.999 } do
				local state = Wheel.fresh()
				expect(Wheel.spin(state, NOW, VIP, u)).toBe(Wheel.FIRST)
				-- the VIP's second spin that day is a fair draw
				expect(Wheel.spin(state, NOW, VIP, u)).toBe(Wheel.segmentFor(u))
			end
		end)

		it("draws by the weights afterwards", function()
			local rng = T.seededRng(7)
			local hits: { [number]: number } = {}
			local N = 50000
			for _ = 1, N do
				local i = Wheel.segmentFor(rng())
				hits[i] = (hits[i] or 0) + 1
			end
			for i = 1, Wheel.COUNT do
				expect((hits[i] or 0) / N).toBeNear(Wheel.chance(i), 0.01)
			end
			expect(Wheel.segmentFor(0)).toBe(1)
			expect(Wheel.segmentFor(0.9999999)).toBe(Wheel.COUNT)
		end)

		it("puts a segment's potions in the inventory", function()
			local held = { comet6 = 1 }
			for i, segment in Config.WHEEL.segments do
				if segment.potion == "comet6" then
					Wheel.give(held, i)
					expect(held.comet6).toBe(1 + segment.count)
				end
			end
			Wheel.give(held, Wheel.FIRST)
			expect(held.blessing6).toBe(1)
		end)
	end)

	describe("turning the wheel", function()
		it("stops with the segment's middle under the pointer", function()
			for i = 1, Wheel.COUNT do
				for _, from in { 0, 37.5, -200, 3725 } do
					local to = Wheel.landing(from, i, 5, 0)
					expect(Wheel.under(to)).toBe(i)
					expect(to - from >= 5 * 360).toBe(true)
					expect(to - from < 6 * 360).toBe(true)
					expect((to + Wheel.angleOf(i)) % 360).toBeNear(0, 1e-6)
				end
				-- off the middle, still inside the segment
				expect(Wheel.under(Wheel.landing(0, i, 5, 0.45))).toBe(i)
				expect(Wheel.under(Wheel.landing(0, i, 5, -0.45))).toBe(i)
			end
		end)

		it("eases past the prize and settles back onto it, never leaving its slice", function()
			local over, settle = 0.12 * Wheel.WIDTH, 0.12
			for i = 1, Wheel.COUNT do
				for _, offset in { -0.32, 0, 0.32 } do
					local from = 37.5 * i
					local to = Wheel.landing(from, i, 4, offset)
					expect(Wheel.turn(from, to, 0, over, settle)).toBe(from)
					expect(Wheel.turn(from, to, 1, over, settle)).toBe(to)
					expect(Wheel.turn(from, to, 1 - settle, over, settle)).toBeNear(to + over, 1e-6)
					local last = from
					for step = 1, 200 do
						local u = step / 200
						local at = Wheel.turn(from, to, u, over, settle)
						expect(at <= to + over + 1e-6).toBe(true)
						if u <= 1 - settle then
							-- forward only until it stops past the prize
							expect(at >= last - 1e-9).toBe(true)
						else
							-- then back, and the prize stays under the pointer
							expect(at <= last + 1e-9).toBe(true)
							expect(Wheel.under(at)).toBe(i)
						end
						last = at
					end
				end
			end
		end)

		it("writes chances as short labels", function()
			expect(Wheel.percent(0.13)).toBe("13%")
			expect(Wheel.percent(0.01)).toBe("1%")
			expect(Wheel.percent(0.005)).toBe("0.5%")
		end)
	end)

	describe("the wheel's potions on the bench", function()
		local template = Build.template(Config.STARTER_BUILD)
		local plain = Stats.withPower(template, template.stats.power)

		it("multiplies the final luck by the Blessing", function()
			local active = {}
			expect(Potions.drink(active, Config.POTION_BY_ID.blessing6, NOW)).toBe(true)
			expect(Potions.drink(active, Config.POTION_BY_ID.luck5, NOW)).toBe(true)
			local b = Potions.boosts(active, NOW + 60, { luck = true })
			expect(b.blessing).toBe(1.2)
			local stats = Stats.withPower(template, template.stats.power, b)
			local without = Potions.boosts({ luck = active.luck }, NOW + 60, { luck = true })
			local base = Stats.withPower(template, template.stats.power, without)
			expect(base.luck).toBeGreaterThan(plain.luck)
			expect(stats.luck).toBeNear(base.luck * 1.2)
			expect(stats.strike).toBeNear(base.strike)
			-- still working near the end of its 12 hours, gone after them
			expect(Potions.boosts(active, NOW + DAY / 2 - 1, nil).blessing).toBe(1.2)
			expect(Potions.boosts(active, NOW + DAY / 2 + 1, nil).blessing).toBe(1)
		end)

		it("stacks the Elixir over the luck and power potions", function()
			local b = Potions.none()
			b.luck, b.power, b.elixir = 3, 2, 2
			local boosted = Stats.withPower(template, template.stats.power, b)
			expect(boosted.luck).toBeNear(plain.luck * 3 * 2)
			expect(boosted.strike).toBeNear(Stats.multiplier(template.stats.power * 2 * 2))
		end)

		it("lets a 12-hour Blessing be drunk, and a second one queued", function()
			local active = {}
			local blessing = Config.POTION_BY_ID.blessing6
			expect(Potions.cap(blessing)).toBe(DAY)
			expect(Potions.drink(active, blessing, NOW)).toBe(true)
			expect(Potions.drink(active, blessing, NOW)).toBe(true)
			expect(active.blessing.ends).toBe(NOW + DAY)
			local ok, why = Potions.drink(active, blessing, NOW)
			expect(ok).toBe(false)
			expect(why).toBe("full")
			-- the weaker Blessing can't take over the 12-hour one
			local ok2, why2 = Potions.drink(active, Config.POTION_BY_ID.blessing5, NOW)
			expect(ok2).toBe(false)
			expect(why2).toBe("stronger")
		end)

		it("shows hours on long clocks and says what the wheel's potions do", function()
			expect(Potions.clock(90)).toBe("1:30")
			expect(Potions.clock(DAY)).toBe("24:00:00")
			expect(Potions.clock(3725)).toBe("1:02:05")
			local text = Potions.describe(Config.POTION_BY_ID.blessing6)
			expect(text:find("x1.2", 1, true) ~= nil).toBe(true)
			expect(text:find("12 h", 1, true) ~= nil).toBe(true)
			expect(#Potions.brief(Config.POTION_BY_ID.blessing6) <= 26).toBe(true)
			expect(#Potions.brief(Config.POTION_BY_ID.elixir5) <= 26).toBe(true)
		end)
	end)
end
