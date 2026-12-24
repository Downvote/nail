-- The Daily Wheel's own potions (request: "make potions in the daily wheel
-- all unique potions, some even having special effects. make their
-- durations long, around 3h minimum", then "make the 3h one triple the auto
-- reach, or an additional x2 when stacked with other auto reach effects"):
-- one of a kind on every slice, none of them anywhere else, and what the
-- unusual ones do on the bench, in the market and to other potions.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Potions = T.requireSrc("shared/Logic/Potions")
	local Stats = T.requireSrc("shared/Logic/Stats")
	local Build = T.requireSrc("shared/Logic/Build")
	local Run = T.requireSrc("shared/Logic/Run")
	local Market = T.requireSrc("shared/Logic/Market")
	local Augments = T.requireSrc("shared/Logic/Augments")
	local Materials = T.requireSrc("shared/Logic/Materials")

	local NOW = 1_000_000
	local HOUR = 3600
	local template = Build.template(Config.STARTER_BUILD)

	local function active(...: string)
		local list = {}
		for _, id in { ... } do
			local potion = Config.POTION_BY_ID[id]
			list[potion.kind] = { tier = potion.tier, ends = NOW + potion.minutes * 60 }
		end
		return list
	end
	local function boosts(...: string)
		return Potions.boosts(active(...), NOW + 1, nil)
	end
	local function stats(...: string)
		return Stats.withPower(template, template.stats.power, boosts(...))
	end

	describe("the wheel's slices", function()
		it("each hold one potion of a kind of its own, only from the wheel", function()
			local seen = {}
			for _, segment in Config.WHEEL.segments do
				local potion = Config.POTION_BY_ID[segment.potion]
				expect(seen[potion.kind]).toBe(nil)
				seen[potion.kind] = true
				expect(Potions.wheelOnly(potion)).toBe(true)
				expect(segment.count).toBe(1)
			end
			expect(#Config.WHEEL.segments).toBe(12)
		end)

		it("each last three hours or more", function()
			for _, segment in Config.WHEEL.segments do
				expect(Config.POTION_BY_ID[segment.potion].minutes >= 180).toBe(true)
			end
		end)

		it("each say what they do, and shortly in the wheel's list", function()
			for _, segment in Config.WHEEL.segments do
				local potion = Config.POTION_BY_ID[segment.potion]
				expect(#Potions.effect(potion) > 0).toBe(true)
				expect(Potions.describe(potion):sub(-3)).toBe(" h.")
				expect(#Potions.brief(potion) <= 26).toBe(true)
				-- not just the kind's id, which is what one without words gets
				expect(Potions.brief(potion):sub(1, #potion.kind) == potion.kind).toBe(false)
			end
		end)

		it("never come out of the market or the Potion Pouch", function()
			for tier = 1, #Config.POTION_TIERS do
				for i = 0, 200 do
					local potion = Potions.pick(tier, i / 200)
					if potion then
						expect(Potions.wheelOnly(potion)).toBe(false)
					end
				end
			end
		end)

		it("say it in plain words", function()
			local lines = {
				treasure4 = "1 in 50 slabs pays x50 coins for 4 h.",
				merchant3 = "Market potions cost half for 6 h.",
				elixir5 = "x1.25 luck and power for 3 h.",
				mirror4 = "Every material comes twice for 3 h.",
				hourglass3 = "Potions you drink last twice as long for 6 h.",
				blessing6 = "Final luck x1.2 for 12 h.",
				clockwork4 = "AUTO rarity threshold tripled for 3 h.",
				tide5 = "Each slab is rolled at half your luck or double for 4 h.",
				phoenix4 = "Half of the nails you snap come back for 4 h.",
				quicksilver5 = "Your hits bring the next slab at once for 3 h.",
				token5 = "Augment Tokens count twice for 3 h.",
				comet6 = "Every 50th slab is rolled at x10 luck for 6 h.",
			}
			local count = 0
			for id, line in lines do
				expect(Potions.describe(Config.POTION_BY_ID[id])).toBe(line)
				count += 1
			end
			expect(count).toBe(#Config.WHEEL.segments)
		end)
	end)

	describe("Clockwork", function()
		it("triples AUTO's reach, for three hours", function()
			expect(Config.POTION_BY_ID.clockwork4.minutes).toBe(180)
			expect(stats("clockwork4").autoCapMult).toBe(3)
			expect(Run.autoReach(stats("clockwork4"))).toBeNear(3 * Run.autoReach(stats()))
		end)

		it("adds another x2 to an Auto Reach potion and to Long Arm", function()
			expect(stats("reach3").autoCapMult).toBe(2)
			expect(stats("reach3", "clockwork4").autoCapMult).toBe(4)
			local function worn(...: string)
				return Stats.forProfile(
					{
						hammer = {},
						active = active(...),
						passes = {},
						augment = "longarm",
						augments = { longarm = true },
					} :: any,
					NOW + 1
				)
			end
			expect(worn("clockwork4").autoCapMult).toBeNear(3.5)
			expect(worn("clockwork4", "reach3").autoCapMult).toBeNear(4.5)
		end)
	end)

	describe("Mirror", function()
		it("doubles every material, Twin Finds or not", function()
			expect(stats("mirror4").doubleFind).toBe(1)
			expect(stats("mirror4", "twin5").doubleFind).toBe(1)
			expect(stats().doubleFind).toBe(0)
		end)
	end)

	describe("Hourglass", function()
		it("makes the potions drunk while it works last twice as long", function()
			local list = active("hourglass3")
			local luck = Config.POTION_BY_ID.luck3
			expect(Potions.drink(list, luck, NOW)).toBe(true)
			expect(list.luck.ends).toBe(NOW + 2 * luck.minutes * 60)
			-- and says so, on top of Long Brews
			expect(Potions.longer(list, NOW, "luck")).toBe(2)
			expect(Potions.describe(luck, nil, 2)).toBe("x1.175 luck for 5 min.")
			expect(Potions.seconds(luck, { brew = true }, 2)).toBe(
				2 * Config.PASS_BREW * luck.minutes * 60
			)
		end)

		it("doubles the wheel's others and the room to top them up, not itself", function()
			local list = active("hourglass3")
			local comet = Config.POTION_BY_ID.comet6
			expect(Potions.drink(list, comet, NOW)).toBe(true)
			expect(Potions.drink(list, comet, NOW)).toBe(true)
			expect(list.comet.ends).toBe(NOW + 4 * comet.minutes * 60)
			expect(Potions.longer(list, NOW, "hourglass")).toBe(1)
			local glass = Config.POTION_BY_ID.hourglass3
			expect(Potions.drink(list, glass, NOW)).toBe(true)
			expect(list.hourglass.ends).toBe(NOW + 2 * glass.minutes * 60)
		end)

		it("stops with its own time", function()
			local list = active("hourglass3")
			local late = NOW + 6 * HOUR + 1
			expect(Potions.longer(list, late, "luck")).toBe(1)
			expect(Potions.longer({}, NOW, "luck")).toBe(1)
		end)
	end)

	describe("Merchant", function()
		local function buyer(list, coins: number)
			return {
				coins = coins,
				potions = {},
				passes = {},
				active = list,
				upgrades = {},
			}
		end

		it("halves the market's prices while it works", function()
			expect(Market.discount(buyer(active("merchant3"), 0) :: any, NOW)).toBe(0.5)
			expect(Market.discount(buyer({}, 0) :: any, NOW)).toBe(0)
			expect(Market.discount(buyer(active("merchant3"), 0) :: any, NOW + 7 * HOUR)).toBe(0)
			local offer = Market.offers(Market.rotation(NOW))[1]
			expect(Market.price(offer, 0.5)).toBe(math.floor(offer.price / 2 + 0.5))
		end)

		it("lets a potion be bought for half", function()
			local offer = Market.offers(Market.rotation(NOW))[1]
			local half = Market.price(offer, 0.5)
			local profile = buyer(active("merchant3"), half) :: any
			local off = Market.discount(profile, NOW)
			expect(Market.buy(profile, NOW, 1, offer.potion, off)).toBe(true)
			expect(profile.coins).toBe(0)
		end)
	end)

	describe("Treasure", function()
		it("pays x50 for 1 slab in 50 and the usual for the rest", function()
			local b = boosts("treasure4")
			expect(Market.treasure(b, 0.0199)).toBe(50)
			expect(Market.treasure(b, 0.0201)).toBe(1)
			expect(Market.treasure(b, 0.99)).toBe(1)
			expect(Market.treasure(Potions.none(), 0)).toBe(1)
		end)
	end)

	describe("Phoenix", function()
		it("brings half of the nails lost back", function()
			local b = boosts("phoenix4")
			expect(Potions.saves(b, 0.49)).toBe(true)
			expect(Potions.saves(b, 0.51)).toBe(false)
			expect(Potions.saves(Potions.none(), 0)).toBe(false)
		end)
	end)

	describe("Token", function()
		it("counts every Augment Token twice, and nothing else", function()
			expect(boosts("token5").tokens).toBe(2)
			local profile = { tokens = {} } :: any
			expect(Augments.gather(profile, "tokenbronze", 2)).toBe(true)
			expect(profile.tokens.tokenbronze).toBe(2)
			expect(Augments.gather(profile, "tokenbronze")).toBe(true)
			expect(profile.tokens.tokenbronze).toBe(3)
			expect(Augments.gather(profile, "oak", 2)).toBe(false)
		end)

		it("leaves how often they appear as it is", function()
			local plain, potion = stats(), stats("token5", "comet6", "tide5")
			local a, b = Run.new(NOW, plain, 77), Run.new(NOW, potion, 77)
			local seen = 0
			for level = 1, 4000 do
				local token = Run.tokenAt(77, level)
				if token then
					seen += 1
				end
			end
			expect(seen).toBeGreaterThan(10)
			for _ = 1, 600 do
				local ta, tb = Materials.token(a.material), Materials.token(b.material)
				expect(ta == tb).toBe(true)
				Run.driveNow(a, a.swayStart + 1, plain)
				Run.driveNow(b, b.swayStart + 1, potion)
			end
		end)
	end)

	describe("Tide", function()
		it("rolls each slab at half the luck or double, about as often", function()
			local tide = stats("tide5")
			local high = 0
			for level = 1, 4000 do
				local mult = Run.slabLuck(tide, 91, level)
				expect(mult == 2 or mult == 0.5).toBe(true)
				expect(Run.slabLuck(tide, 91, level)).toBe(mult) -- the same for both sides
				if mult == 2 then
					high += 1
				end
			end
			expect(high / 4000).toBeNear(0.5, 0.03)
			expect(Run.slabLuck(stats(), 91, 1)).toBe(1)
		end)

		it("leaves the hammer's luck and AUTO's reach as they are", function()
			expect(stats("tide5").luck).toBe(stats().luck)
			expect(Run.autoReach(stats("tide5"))).toBe(Run.autoReach(stats()))
		end)
	end)

	describe("Comet", function()
		it("rolls every 50th slab at ten times the luck", function()
			local comet = stats("comet6")
			for level = 1, 500 do
				expect(Run.slabLuck(comet, 5, level)).toBe(if level % 50 == 0 then 10 else 1)
			end
		end)

		it("is what those slabs are made of on the bench", function()
			local comet, plain = stats("comet6"), stats()
			local a, b = Run.new(NOW, comet, 4242), Run.new(NOW, plain, 4242)
			local differ, rarer = 0, 0
			for _ = 1, 3000 do
				if a.material ~= b.material then
					expect(a.level % 50).toBe(0)
					differ += 1
					if Materials.get(a.material).chance > Materials.get(b.material).chance then
						rarer += 1
					end
				end
				-- the same dry spell for both, so pity comes to both alike
				a.pity, b.pity = 0, 0
				Run.driveNow(a, a.swayStart + 1, comet)
				Run.driveNow(b, b.swayStart + 1, plain)
			end
			expect(differ).toBeGreaterThan(30)
			expect(rarer).toBe(differ)
		end)

		it("counts down to the next one", function()
			local comet = stats("comet6")
			local state = Run.new(NOW, comet, 9)
			expect(Run.cometIn(state)).toBe(49)
			for _ = 1, 49 do
				Run.driveNow(state, state.swayStart + 1, comet)
			end
			expect(Run.cometIn(state)).toBe(0)
			Run.driveNow(state, state.swayStart + 1, comet)
			expect(Run.cometIn(state)).toBe(49)
		end)
	end)

	describe("Quicksilver", function()
		-- a Perfect that finishes the nail on the bench
		local function finish(with)
			local state = Run.new(NOW, with, 3)
			Run.forceMaterial(state, NOW, "oak")
			state.depth = 0.99
			local t = Run.nextCentre(state, state.swayStart) :: number
			local outcome = Run.strike(state, t, with, false)
			expect(outcome.nailCompleted).toBe(true)
			return state, outcome, state.swayStart - t
		end

		it("sweeps the slab your own hit breaks off, the next there at once", function()
			local state, outcome, wait = finish(stats("quicksilver5"))
			expect(outcome.quick).toBe(true)
			expect(state.swept).toBe(1)
			expect(wait).toBeNear(Config.QUICK_SWAP, 1e-6)
		end)

		it("isn't there without it", function()
			local state, outcome, wait = finish(stats())
			expect(outcome.quick).toBeFalsy()
			expect(state.swept or 0).toBe(0)
			expect(wait).toBeNear(Config.NAIL_TRANSITION, 1e-6)
		end)
	end)

	describe("nothing working", function()
		it("leaves the bench as it was", function()
			local none = Potions.none()
			for _, field in { "treasure", "phoenix", "mirror", "quicksilver" } do
				expect((none :: any)[field]).toBe(0)
			end
			for _, field in { "clockwork", "tokens", "tide", "comet" } do
				expect((none :: any)[field]).toBe(1)
			end
			local plain = stats()
			for _, field in { "tide", "comet", "quickHits", "autoCapMult" } do
				expect((plain :: any)[field]).toBe(nil)
			end
		end)

		it("keeps the old wheel's potions good for the ones who hold them", function()
			expect(Config.POTION_BY_ID.blessing5.strength).toBe(1.125)
			expect(Config.POTION_BY_ID.elixir5 ~= nil).toBe(true)
			for _, id in { "luck4", "power3", "twin4", "haste5", "luck6", "reach4" } do
				expect(Config.POTION_BY_ID[id] ~= nil).toBe(true)
			end
		end)
	end)

	describe("the time under a potion's chip", function()
		it("stays as short from an hour up as it is under one", function()
			expect(Potions.chipClock(59)).toBe("0:59")
			expect(Potions.chipClock(3599)).toBe("59:59")
			expect(Potions.chipClock(3600)).toBe("1h00")
			expect(Potions.chipClock(9000)).toBe("2h30")
			expect(Potions.chipClock(12 * 3600 - 1)).toBe("11h59")
			-- the longest a potion can hold: a Long Brews Blessing drunk twice
			expect(#Potions.chipClock(99 * 3600)).toBe(5)
		end)
	end)
end
