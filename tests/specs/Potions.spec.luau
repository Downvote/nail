-- Potions: the catalogue by tier, drinking and stacking, what they add to
-- the bench and Fortune's luck. (Potion packs are gone.)
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Potions = T.requireSrc("shared/Logic/Potions")
	local Materials = T.requireSrc("shared/Logic/Materials")
	local Stats = T.requireSrc("shared/Logic/Stats")
	local Build = T.requireSrc("shared/Logic/Build")

	local NOW = 10000

	describe("the catalogue", function()
		it("has the simple kinds at every tier, stronger and longer the higher", function()
			for _, kind in { "luck", "power" } do
				local last = 0
				local lastMinutes = 0
				for tier = 1, #Config.POTION_TIERS do
					local potion = Config.POTION_BY_ID[`{kind}{tier}`]
					assert(potion, `no {kind}{tier}`)
					expect(potion.strength).toBeGreaterThan(last)
					expect(potion.minutes >= lastMinutes).toBe(true)
					last, lastMinutes = potion.strength, potion.minutes
				end
			end
		end)

		it("makes the strongest Luck Potion x1.5 (x2 halved over x1)", function()
			expect(Config.POTION_BY_ID.luck6.strength).toBe(1.5)
			for _, potion in Config.POTIONS do
				if potion.kind == "luck" then
					expect(potion.strength <= 1.5).toBe(true)
				end
			end
		end)

		-- request: "Remove control potions. Make the wheel blessing only
		-- x1.2. Halve potion effects. Triple the shop refresh cooldown. Make
		-- luck potions appear 1/5 as often", "Make them cost 3 times as much
		-- as well", "Halve their durations as well, unless it is 1 min"
		-- and "Remove steady hand potions", "Remove instant drive"
		it("has no Control, Overdrive, Steady Hand or Instant Drive potions anywhere", function()
			for _, gone in { "control", "overdrive", "steady", "instant" } do
				expect(Config.POTION_KIND_BY_ID[gone]).toBe(nil)
				for _, potion in Config.POTIONS do
					expect(potion.kind ~= gone).toBe(true)
				end
				expect((Potions.none() :: any)[gone]).toBe(nil)
			end
			for _, pack in Config.STARTER_PACKS do
				for id in pack.potions do
					expect(Config.POTION_BY_ID[id] ~= nil).toBe(true)
				end
			end
			for _, segment in Config.WHEEL.segments do
				expect(Config.POTION_BY_ID[segment.potion] ~= nil).toBe(true)
			end
		end)

		it("makes the Mythic Blessing x1.2 for 12 hours", function()
			local blessing = Config.POTION_BY_ID.blessing6
			expect(blessing.strength).toBe(1.2)
			expect(blessing.minutes).toBe(720)
			expect(Config.WHEEL.first).toBe("blessing6")
		end)

		it("halves the boosts and the times, and triples the prices", function()
			-- the old { strength, minutes } of a few, and the tier prices
			local old = {
				luck6 = { 2, 10 },
				power6 = { 6, 10 },
				midas2 = { 1.5, 4 },
				haste6 = { 1.5, 6 },
				elixir5 = { 2, 15 },
				blessing5 = { 1.25, 120 },
			}
			for id, was in old do
				local potion = Config.POTION_BY_ID[id]
				expect(potion.strength - 1).toBeNear((was[1] - 1) / 2, 1e-9)
				expect(potion.minutes).toBeNear(was[2] / 2, 1e-9)
			end
			expect(Config.POTION_BY_ID.twin6.strength).toBe(0.5)
			expect(Config.POTION_BY_ID.twin6.minutes).toBe(3)
			expect(Config.POTION_BY_ID.fortune6.strength).toBeNear(0.485, 1e-9)
			expect(Config.POTION_BY_ID.fortune6.minutes).toBe(3) -- materials, not minutes
			local prices = { 450, 1800, 7500, 30000, 120000, 450000 }
			for i, tier in Config.POTION_TIERS do
				expect(tier.price).toBe(prices[i])
			end
			expect(Config.POTION_BY_ID.luck1.price).toBe(450)
			expect(Config.MARKET.rotation).toBe(1800)
		end)

		it("draws Luck seldom: 1/9.75 of each other in the market", function()
			local luck3 = Config.POTION_BY_ID.luck3
			expect(Potions.weight(luck3)).toBeNear(1 / 9.75, 1e-12)
			expect(Potions.weight(Config.POTION_BY_ID.power3)).toBe(1)
			expect(Potions.weight(Config.POTION_BY_ID.reach3)).toBe(1)
			-- the Commons are Luck, Power and Auto Reach: Luck takes 1/20.5
			-- of the market's draws of them
			local luck = 0
			local n = 20500
			for i = 0, n - 1 do
				local potion = Potions.pick(1, (i + 0.5) / n) :: any
				if potion.kind == "luck" then
					luck += 1
				end
			end
			expect(luck).toBe(1000)
			expect((Potions.pick(1, 1) :: any).kind).toBe("reach")
		end)

		it(
			"has no Lucky Forge; VIP gives x1.2 luck (request: remove lucky forge, vip x1.2)",
			function()
				expect(Config.PASS_BY_ID.luck).toBe(nil)
				expect(#Config.PASSES).toBe(4)
				expect(Potions.boosts(nil, 0, { luck = true }).luck).toBe(1)
				expect(Potions.boosts(nil, 0, { vip = true }).luck).toBeNear(1.2)
				expect(Potions.boosts(nil, 0, {}).luck).toBe(1)
			end
		)

		it("has Auto Reach at every tier: x2 AUTO reach, the rarer the longer", function()
			-- request: "Add a potion that doubles auto threshold by 2, with
			-- variants across tiers including common, tiers affecting
			-- duration instead"
			local last = 0
			for tier = 1, #Config.POTION_TIERS do
				local potion = Config.POTION_BY_ID[`reach{tier}`]
				expect(potion ~= nil).toBe(true)
				expect(potion.strength).toBe(2)
				expect(potion.minutes > last).toBe(true)
				last = potion.minutes
				expect(Potions.wheelOnly(potion)).toBe(false)
				expect(Potions.atOnce(potion)).toBe(false)
			end
			expect(Config.POTION_BY_ID.reach1.minutes).toBe(2)
			expect(Config.POTION_BY_ID.reach6.minutes).toBe(20)
			expect(Config.POTION_BY_ID.reach1.price).toBe(Config.POTION_TIERS[1].price)
			expect(Config.POTION_BY_ID.reach1.name).toBe("Common Auto Reach Potion")
			expect(Potions.brief(Config.POTION_BY_ID.reach1)).toBe("x2 AUTO threshold · 2 min")
			expect(Potions.describe(Config.POTION_BY_ID.reach6)).toBe(
				"AUTO rarity threshold doubled for 20 min."
			)
			-- its own colour (a potion icon finds its kind by colour)
			for _, kind in Config.POTION_KINDS do
				if kind.id ~= "reach" then
					expect(kind.color ~= Config.POTION_KIND_BY_ID.reach.color).toBe(true)
				end
			end
		end)

		it("keeps the unusual kinds for the higher tiers", function()
			local first: { [string]: number } = {}
			for _, potion in Config.POTIONS do
				first[potion.kind] = math.min(first[potion.kind] or math.huge, potion.tier)
			end
			for _, kind in { "sledge", "fortune", "haste", "twin" } do
				expect(first[kind] >= 3).toBe(true)
			end
			expect(first.fortune).toBe(5)
		end)

		it("makes rarer tiers rarer in the market, scarcer and dearer", function()
			for i = 2, #Config.POTION_TIERS do
				local a, b = Config.POTION_TIERS[i - 1], Config.POTION_TIERS[i]
				expect(b.weight).toBeLessThan(a.weight)
				expect(b.stock <= a.stock).toBe(true)
				expect(b.price).toBeGreaterThan(a.price)
			end
			for _, potion in Config.POTIONS do
				expect(Potions.describe(potion) ~= "").toBe(true)
				expect(potion.price).toBeGreaterThan(0)
			end
		end)

		it("says what a timed potion does without its time, as its line starts", function()
			for _, potion in Config.POTIONS do
				local effect = Potions.effect(potion)
				if potion.kind == "fortune" then
					expect(effect).toBe("")
				else
					expect(effect ~= "").toBe(true)
					local line = Potions.describe(potion)
					expect(string.sub(line, 1, #effect + 5)).toBe(`{effect} for `)
				end
			end
			expect(Potions.effect(Config.POTION_BY_ID.reach6)).toBe("AUTO rarity threshold doubled")
		end)

		it("has a short line for every potion, short enough for a list row", function()
			for _, potion in Config.POTIONS do
				local brief = Potions.brief(potion)
				expect(brief ~= "" and brief ~= potion.kind).toBe(true)
				-- in characters: the "·" is one narrow glyph (two bytes)
				expect((utf8.len(brief) or math.huge) <= 26).toBe(true)
			end
			expect(Potions.brief(Config.POTION_BY_ID.luck3)).toBe("x1.175 luck · 2.5 min")
			expect(Potions.brief(Config.POTION_BY_ID.luck3, { brew = true })).toBe(
				"x1.175 luck · 3.75 min"
			)
			expect(Potions.brief(Config.POTION_BY_ID.haste3, { brew = true })).toBe(
				"x1.075 faster · 2.25 min"
			)
			expect(Potions.brief(Config.POTION_BY_ID.luck4, { brew = true })).toBe(
				"x1.25 luck · 4.5 min"
			)
			expect(Potions.brief(Config.POTION_BY_ID.fortune5)).toBe("next material luckier")
			expect(Potions.brief(Config.POTION_BY_ID.fortune6)).toBe("next 3 materials luckier")
			expect(Potions.brief(Config.POTION_BY_ID.twin4)).toBe("12.5% duplicates · 2 min")
		end)

		-- request: "For auto reach: AUTO rarity threshold doubled for x min /
		-- For midas: x coins for y min. / Haste: Hammer moves x faster for y
		-- min. / Twin finds: x chance to duplicate materials for y min / ...
		-- / Sledge: AUTO breaks materials in one hit for x min / Legendary
		-- Elixir: x1.5 luck and power for y min / Fortune: Massively
		-- increased luck for your next material / next 3 materials / ... /
		-- For blessing: Final luck x for y."
		it("says what each potion does in the words asked for", function()
			local function line(id: string): string
				return Potions.describe(Config.POTION_BY_ID[id])
			end
			expect(line("luck3")).toBe("x1.175 luck for 2.5 min.")
			expect(line("power4")).toBe("x2 power for 3 min.")
			expect(line("reach1")).toBe("AUTO rarity threshold doubled for 2 min.")
			expect(line("midas2")).toBe("x1.25 coins for 2 min.")
			expect(line("haste3")).toBe("Hammer moves x1.075 faster for 1.5 min.")
			expect(line("twin4")).toBe("12.5% chance to duplicate materials for 2 min.")
			expect(line("twin6")).toBe("50% chance to duplicate materials for 3 min.")
			expect(line("sledge5")).toBe("AUTO breaks materials in one hit for 1 min.")
			expect(line("elixir5")).toBe("x1.5 luck and power for 7.5 min.")
			expect(line("fortune5")).toBe("Massively increased luck for your next material.")
			expect(line("fortune6")).toBe("Massively increased luck for your next 3 materials.")
			expect(line("blessing6")).toBe("Final luck x1.2 for 12 h.")
			expect(line("blessing5")).toBe("Final luck x1.125 for 1 h.")
			expect(Potions.describe(Config.POTION_BY_ID.reach1, { brew = true })).toBe(
				`AUTO rarity threshold doubled for {2 * Config.PASS_BREW} min.`
			)
		end)
	end)

	describe("drinking", function()
		it("works for its minutes, then stops", function()
			local active = {}
			local potion = Config.POTION_BY_ID.luck2
			expect(Potions.drink(active, potion, NOW)).toBe(true)
			expect(active.luck.ends).toBe(NOW + potion.minutes * 60)
			expect(Potions.boosts(active, NOW + 1).luck).toBe(potion.strength)
			expect(Potions.boosts(active, NOW + potion.minutes * 60 + 1).luck).toBe(1)
			expect(Potions.prune(active, NOW + potion.minutes * 60 + 1)).toBe(true)
			expect(active.luck).toBe(nil)
		end)

		it(
			"adds the time of the same tier, takes over for a stronger one, refuses a weaker",
			function()
				local active = {}
				local two, three = Config.POTION_BY_ID.power2, Config.POTION_BY_ID.power3
				Potions.drink(active, two, NOW)
				Potions.drink(active, two, NOW)
				expect(active.power.ends).toBe(NOW + 2 * two.minutes * 60)
				expect(Potions.drink(active, three, NOW)).toBe(true)
				expect(active.power.tier).toBe(3)
				-- the weaker time left is kept at its worth in the stronger one's
				local kept = 2
					* two.minutes
					* 60
					* (two.price / two.minutes)
					/ (three.price / three.minutes)
				expect(active.power.ends).toBeNear(NOW + kept + three.minutes * 60, 1e-6)
				expect(kept).toBeLessThan(2 * two.minutes * 60)
				local ok, why = Potions.drink(active, two, NOW)
				expect(ok).toBe(false)
				expect(why).toBe("stronger")
				-- a weaker one is fine once the stronger stops
				expect(Potions.drink(active, two, active.power.ends + 1)).toBe(true)
			end
		)

		it("adds an Auto Reach potion's time whatever its tier, keeping the rarer", function()
			local active = {}
			local common, mythic = Config.POTION_BY_ID.reach1, Config.POTION_BY_ID.reach6
			expect(Potions.drink(active, mythic, NOW)).toBe(true)
			-- a Common one while a Mythic works: as strong, so its time adds on
			expect(Potions.drink(active, common, NOW)).toBe(true)
			expect(active.reach.tier).toBe(6)
			expect(active.reach.ends).toBe(NOW + (mythic.minutes + common.minutes) * 60)
			-- and the other way round: the Mythic's whole time adds on
			local other = {}
			Potions.drink(other, common, NOW)
			expect(Potions.drink(other, mythic, NOW)).toBe(true)
			expect(other.reach.tier).toBe(6)
			expect(other.reach.ends).toBe(NOW + (mythic.minutes + common.minutes) * 60)
			-- the cap still holds
			local full = {}
			local drunk = 0
			while Potions.drink(full, mythic, NOW) do
				drunk += 1
			end
			expect(drunk).toBe(math.floor(Potions.cap(mythic) / (mythic.minutes * 60)))
			expect(Potions.boosts(active, NOW + 60).reach).toBe(2)
			expect(Potions.boosts(active, active.reach.ends + 1).reach).toBe(1)
		end)

		it("can't turn a pile of cheap potions into a long strong one", function()
			local active = {}
			local common, mythic = Config.POTION_BY_ID.luck1, Config.POTION_BY_ID.luck6
			local drunk = 0
			while Potions.drink(active, common, NOW) do
				drunk += 1
			end
			expect(drunk).toBeGreaterThan(10)
			expect(active.luck.ends - NOW).toBeGreaterThan(50 * 60)
			expect(Potions.drink(active, mythic, NOW)).toBe(true)
			-- an hour of Common Luck is worth well under a minute of Mythic
			expect(active.luck.ends - NOW).toBeLessThan(mythic.minutes * 60 + 60)
			expect(active.luck.ends - NOW).toBeGreaterThan(mythic.minutes * 60)
		end)

		it("never runs past the cap, and lasts longer with Long Brews", function()
			local active = {}
			local potion = Config.POTION_BY_ID.luck6
			local fits = math.floor(Config.POTION_MAX_MINUTES / potion.minutes)
			for _ = 1, fits do
				expect(Potions.drink(active, potion, NOW)).toBe(true)
			end
			local ok, why = Potions.drink(active, potion, NOW)
			expect(ok).toBe(false)
			expect(why).toBe("full")
			expect(Potions.seconds(potion, { brew = true })).toBe(
				potion.minutes * 60 * Config.PASS_BREW
			)
		end)

		it("drinks Fortune at once, not as a timed potion", function()
			local ok, why = Potions.drink({}, Config.POTION_BY_ID.fortune5, NOW)
			expect(ok).toBe(false)
			expect(why).toBe("atOnce")
			for kind in Config.POTION_AT_ONCE do
				expect(kind).toBe("fortune")
			end
		end)

		it("works each kind together, with the passes on top", function()
			local active = {}
			for _, id in
				{
					"luck3",
					"power2",
					"midas3",
					"haste3",
					"twin4",
					"reach4",
					"sledge5",
				}
			do
				expect(Potions.drink(active, Config.POTION_BY_ID[id], NOW)).toBe(true)
			end
			local b = Potions.boosts(active, NOW + 1, { money = true, vip = true })
			expect(b.luck).toBeNear(Config.POTION_BY_ID.luck3.strength * Config.PASS_VIP_LUCK)
			expect(b.coins).toBeNear(Config.POTION_BY_ID.midas3.strength * Config.PASS_MONEY)
			expect(b.power).toBe(Config.POTION_BY_ID.power2.strength)
			expect(b.reach).toBe(2)
			expect(b.sledge).toBe(1)
			expect((b :: any).mutagen).toBe(nil)
		end)
	end)

	describe("on the bench", function()
		local template = Build.template(Config.STARTER_BUILD)
		local plain = Stats.withPower(template, template.stats.power)

		it("multiplies luck and power, not the windows; plain stats are as before", function()
			local b = Potions.none()
			b.luck, b.power = 2, 3
			local boosted = Stats.withPower(template, template.stats.power, b)
			expect(boosted.luck).toBeNear(plain.luck * 2)
			expect(boosted.strike).toBeNear(Stats.multiplier(template.stats.power * 3))
			expect(boosted.window).toBeNear(plain.window)
			expect(plain.swayMult).toBe(nil)
			expect(plain.autoCapMult).toBe(nil)
			expect(plain.autoOneShot).toBe(nil)
		end)

		it("passes the unusual kinds on as flags", function()
			local b = Potions.none()
			b.haste, b.reach, b.sledge, b.twin = 1.25, 2, 1, 0.5
			local boosted = Stats.withPower(template, template.stats.power, b)
			expect(boosted.swayMult).toBe(1.25)
			expect(boosted.autoCapMult).toBe(2)
			expect(boosted.autoOneShot).toBe(true)
			expect(boosted.doubleFind).toBeNear(1 - (1 - plain.doubleFind) * 0.5)
		end)

		it("reads a profile's potions at the time asked", function()
			local profile = {
				hammer = {},
				active = { luck = { tier = 3, ends = NOW + 60 } },
				passes = {},
			}
			local during = Stats.forProfile(profile :: any, NOW)
			local after = Stats.forProfile(profile :: any, NOW + 61)
			expect(during.luck).toBeNear(after.luck * Config.POTION_BY_ID.luck3.strength)
		end)
	end)

	describe("Fortune", function()
		it("finds a material rarer than the socket's a share of the time", function()
			for _, socket in { Config.MATERIAL_BY_ID.birch, Config.MATERIAL_BY_ID.ruby } do
				local share = Config.POTION_BY_ID.fortune5.strength
				local luck = Potions.fortuneLuck(socket.chance, share)
				local above = 0
				local n = 20000
				for i = 1, n do
					local u = (i - 0.5) / n
					if Materials.roll(luck, u).chance > socket.chance then
						above += 1
					end
				end
				expect(above / n).toBeNear(share, 0.01)
			end
		end)
	end)

	-- request: "Remove potion packs and the ability to buy them"
	describe("no potion packs", function()
		it("sells no pack and keeps none in the catalogue", function()
			local config = Config :: any
			expect(config.PACKS).toBe(nil)
			expect(config.PACK_PRODUCTS).toBe(nil)
			expect(config.PACK_BY_ID).toBe(nil)
			expect(config.PACK_PRODUCT_BY_ID).toBe(nil)
			expect((Potions :: any).fromPack).toBe(nil)
			expect((Potions :: any).packOdds).toBe(nil)
			for _, kind in Config.POTION_KINDS do
				expect((kind :: any).pack).toBe(nil)
			end
		end)

		it("fills the bundles with Power potions where their packs were", function()
			local starter = Config.STARTER_PACK_BY_ID.starter :: any
			local forger = Config.STARTER_PACK_BY_ID.forger :: any
			expect(starter.packs).toBe(nil)
			expect(forger.packs).toBe(nil)
			expect(starter.potions.power2).toBe(3)
			expect(forger.potions.power3).toBe(3)
			for _, def in Config.STARTER_PACKS do
				for id, n in def.potions do
					expect(Config.POTION_BY_ID[id]).toBeTruthy()
					expect(n).toBeGreaterThan(0)
				end
			end
		end)
	end)
end
