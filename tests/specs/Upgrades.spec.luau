-- Workshop upgrades: the catalogue and its stages, perks, paying with
-- coins and materials, what they do at the bench (Anvil, Slab Chute,
-- Socket Lens, shrines), and what the bench earns while its player is
-- away. (The Cauldron and its brewing are gone: the Socket Lens took its
-- place.)
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Upgrades = T.requireSrc("shared/Logic/Upgrades")
	local Offline = T.requireSrc("shared/Logic/Offline")
	local Materials = T.requireSrc("shared/Logic/Materials")
	local Stats = T.requireSrc("shared/Logic/Stats")
	local Run = T.requireSrc("shared/Logic/Run")
	local Market = T.requireSrc("shared/Logic/Market")
	local Potions = T.requireSrc("shared/Logic/Potions")
	local Wheel = T.requireSrc("shared/Logic/Wheel")

	local NOW = 1.7e9

	-- The upgrades are switched off in the game (Config.UPGRADES_ENABLED);
	-- these specs cover them as they'd be switched back on, then check
	-- what switching them off does (the last describe), and put the
	-- switch back.
	local wasEnabled = Upgrades.enabled
	Upgrades.enabled = true

	local function profile(coins: number?, stash: { [string]: number }?, owned: { string }?): any
		local upgrades = {}
		for _, id in owned or {} do
			upgrades[id] = true
		end
		return {
			coins = coins or 0,
			materials = stash or {},
			found = {},
			potions = {},
			passes = {},
			active = {},
			upgrades = upgrades,
			options = {},
		}
	end

	-- the commonest playable materials of a rarity (and family)
	local function of(rarity: string, family: string?): { any }
		local out = {}
		for _, m in Materials.playable() do
			if Materials.rarity(m).id == rarity and (family == nil or m.family == family) then
				table.insert(out, m)
			end
		end
		return out
	end

	local function statsFor(templateId: string, perks: any?)
		local template = Config.HAMMER_BY_ID[templateId]
		return Stats.withPower(template, template.stats.power, nil, perks)
	end

	describe("the catalogue", function()
		it("has unique ids, known rarities and families, and needs that exist", function()
			local seen = {}
			local families = {
				wood = true,
				stone = true,
				metal = true,
				gem = true,
				elemental = true,
				organic = true,
				cosmic = true,
			}
			for _, def in Config.UPGRADES do
				expect(seen[def.id]).toBe(nil)
				seen[def.id] = true
				expect(#def.blurb > 0).toBe(true)
				expect(def.coins > 0).toBe(true)
				expect(#def.lots > 0).toBe(true)
				for _, lot in def.lots do
					expect(Config.RARITY_BY_ID[lot.rarity] ~= nil).toBe(true)
					expect(lot.family == nil or families[lot.family] == true).toBe(true)
					expect(lot.count > 0).toBe(true)
					-- something in play can pay it
					local any = false
					for _, m in Materials.playable() do
						if Upgrades.fits(lot, m.id) then
							any = true
							break
						end
					end
					expect(any).toBe(true)
				end
				for _, need in def.needs or {} do
					expect(Config.UPGRADE_BY_ID[need] ~= nil).toBe(true)
					-- needed ones come no later
					expect(Config.UPGRADE_BY_ID[need].stage <= def.stage).toBe(true)
				end
				if def.theme then
					expect(Config.THEME_BY_ID[def.theme] ~= nil).toBe(true)
				end
			end
		end)

		-- request: "balance them in a way that allows for all of these
		-- upgrades are something to work to in every single stage of
		-- gameplay, and not all in one shot"
		it("has upgrades at every stage, dearer stage by stage", function()
			local count, least, most = {}, {}, {}
			for _, def in Config.UPGRADES do
				count[def.stage] = (count[def.stage] or 0) + 1
				least[def.stage] = math.min(least[def.stage] or math.huge, def.coins)
				most[def.stage] = math.max(most[def.stage] or 0, def.coins)
			end
			for stage = 1, #Config.UPGRADE_STAGES do
				expect((count[stage] or 0) >= 2).toBe(true)
				if stage > 1 then
					expect(least[stage] > most[stage - 1]).toBe(true)
				end
			end
		end)

		it("lists them by stage", function()
			local last = 0
			for _, def in Upgrades.list() do
				expect(def.stage >= last).toBe(true)
				last = def.stage
			end
			expect(#Upgrades.list()).toBe(#Config.UPGRADES)
		end)

		-- request: "some major ones that increase luck permanantly also
		-- alter the whole color scheme of your forge or change the
		-- background to different locations, like a volcano"
		it("gives every theme a shrine that raises luck, a volcano among them", function()
			for _, theme in Config.THEMES do
				local shrine
				for _, def in Config.UPGRADES do
					if def.theme == theme.id then
						shrine = def
					end
				end
				assert(shrine, `no shrine for {theme.id}`)
				expect((shrine.effect.luck or 1) > 1).toBe(true)
			end
			expect(Config.THEME_BY_ID.volcano ~= nil).toBe(true)
		end)

		it("has the asked-for upgrades", function()
			local want = {
				oneBlow = false,
				quickSwap = false,
				autoSocket = false,
				offlineCoins = false,
				offlineMaterials = false,
			}
			for _, def in Config.UPGRADES do
				for key in want do
					if (def.effect :: any)[key] then
						want[key] = true
					end
				end
			end
			for key, found in want do
				assert(found, `no upgrade gives {key}`)
			end
		end)

		-- request: "Remove cauldron. Instead, put the upgrade that lets
		-- you auto up to the socket rarity in its place"
		it("has no Cauldron, and the Socket Lens in its place", function()
			for _, id in { "cauldron", "dowsing", "still", "cauldron2", "cauldron3" } do
				expect(Config.UPGRADE_BY_ID[id]).toBe(nil)
			end
			for _, def in Config.UPGRADES do
				for key in def.effect :: any do
					expect(string.find(key, "brew") == nil and key ~= "dowsing").toBe(true)
				end
			end
			local lens = Config.UPGRADE_BY_ID.lens
			expect(lens.effect.autoSocket).toBe(true)
			expect(lens.stage).toBe(3)
			expect(lens.coins).toBe(150000)
			-- the first of its stage, as the Cauldron was
			for _, def in Config.UPGRADES do
				if def.stage == 3 then
					expect(def.coins >= lens.coins).toBe(true)
				end
			end
			expect(Config.UPGRADE_BY_ID.orrery.stage).toBe(9)
			expect((Config :: any).BREWING).toBe(nil)
			expect(Config.PROFILE_VERSION).toBe(20)
		end)
	end)

	describe("perks", function()
		it("are none with nothing bought", function()
			local perks = Upgrades.perks(profile())
			expect(perks.luck).toBe(1)
			expect(perks.coins).toBe(1)
			expect(perks.oneBlow).toBe(false)
			-- the Slab Chute's quick swap is everyone's now
			expect(perks.quickSwap).toBe(true)
			expect(perks.potionMinutes).toBe(Config.POTION_MAX_MINUTES)
			expect(perks.offlineHours).toBe(Config.OFFLINE.hours)
		end)

		it("multiply luck and coins, take the highest cap", function()
			local all = {}
			for _, def in Config.UPGRADES do
				table.insert(all, def.id)
			end
			local perks = Upgrades.perks(profile(0, {}, all))
			local luck, coins = 1, 1
			for _, def in Config.UPGRADES do
				luck *= def.effect.luck or 1
				coins *= def.effect.coins or 1
			end
			expect(perks.luck).toBeNear(luck, 1e-9)
			expect(perks.coins).toBeNear(coins, 1e-9)
			expect(perks.offlineHours).toBe(24)
			expect(perks.potionMinutes).toBe(90)
			expect(perks.oneBlow and perks.quickSwap and perks.autoSocket).toBe(true)
		end)

		it("let the Chute and Lens be switched off", function()
			local p = profile(0, {}, { "anvil", "chute", "lens" })
			expect(Upgrades.perks(p).quickSwap).toBe(true)
			p.options.quickSwap = false
			p.options.autoSocket = false
			local perks = Upgrades.perks(p)
			expect(perks.quickSwap).toBe(false)
			expect(perks.autoSocket).toBe(false)
		end)
	end)

	describe("paying", function()
		local stone = of("Common", "stone")
		local anvil = Config.UPGRADE_BY_ID.anvil
		local need = anvil.lots[1].count

		it("takes spare copies first, commonest first, and keeps the collection", function()
			local a, b = stone[1], stone[2]
			local stash = { [a.id] = need, [b.id] = 3 }
			local p = profile(anvil.coins, stash)
			p.found[a.id] = true
			p.found[b.id] = true
			local plan = Upgrades.plan(p, anvil)
			expect(plan.ok).toBe(true)
			-- one of each kept while spares cover it
			expect(plan.take[a.id]).toBe(need - 1)
			expect(plan.take[b.id]).toBe(1)
			local ok = Upgrades.buy(p, "anvil")
			expect(ok).toBe(true)
			expect(p.coins).toBe(0)
			expect(p.materials[a.id]).toBe(1)
			expect(p.materials[b.id]).toBe(2)
			expect(p.found[a.id]).toBe(true)
			expect(Upgrades.owned(p, "anvil")).toBe(true)
		end)

		it("lets rarer materials pay a commoner lot, and says what's short", function()
			local rare = of("Rare", "stone")[1]
			local p = profile(anvil.coins, { [rare.id] = need - 2 })
			local plan = Upgrades.plan(p, anvil)
			expect(plan.ok).toBe(false)
			expect(plan.short[1]).toBe(2)
			p.materials[rare.id] = need
			expect(Upgrades.plan(p, anvil).ok).toBe(true)
			-- not another family
			local wood = of("Rare", "wood")[1]
			expect(Upgrades.fits(anvil.lots[1], wood.id)).toBe(false)
		end)

		it("pays family lots before any-family ones", function()
			local def = {
				id = "test",
				name = "Test",
				blurb = "x",
				stage = 1,
				coins = 1,
				lots = {
					{ rarity = "Uncommon", count = 2 },
					{ rarity = "Uncommon", family = "metal", count = 2 },
				},
				effect = {},
			}
			local metal = of("Uncommon", "metal")
			local wood = of("Uncommon", "wood")
			local p = profile(1, { [metal[1].id] = 2, [wood[1].id] = 2 })
			local plan = Upgrades.plan(p, def)
			expect(plan.ok).toBe(true)
			expect(plan.take[metal[1].id]).toBe(2)
			expect(plan.take[wood[1].id]).toBe(2)
		end)

		it("refuses what is owned, locked, unaffordable or short", function()
			local p = profile(0, {}, { "anvil" })
			expect(select(2, Upgrades.buy(p, "anvil"))).toBe("owned")
			expect(select(2, Upgrades.buy(profile(1e12), "chute"))).toBe("locked")
			expect(select(2, Upgrades.buy(profile(0), "anvil"))).toBe("coins")
			expect(select(2, Upgrades.buy(profile(1e12), "anvil"))).toBe("materials")
			expect(select(2, Upgrades.buy(profile(1e12), "nothing"))).toBe("unknown")
		end)

		it("shows a new shrine's theme at once, and only owned themes", function()
			local p = profile(1e12, {})
			for _, lot in Config.UPGRADE_BY_ID.brazier.lots do
				p.materials[of(lot.rarity, lot.family)[1].id] = lot.count + 5
			end
			expect(Upgrades.buy(p, "brazier")).toBe(true)
			expect(Upgrades.theme(p)).toBe("ember")
			p.options.theme = "volcano"
			expect(Upgrades.theme(p)).toBe(nil)
		end)
	end)

	describe("at the bench", function()
		it("lets no blow drive more than half a nail without the Anvil", function()
			local template = Config.HAMMER_BY_ID.titanobsidian
			local bare = Stats.withPower(template, template.stats.power * 1e6)
			bare.rank = 1
			bare.strike *= 1e4
			local s = Run.new(NOW, bare, 9)
			s.boss = nil
			s.material = "balsa"
			local out = Run.strike(s, s.swayStart + s.swayPeriod / 4, bare)
			expect(out.depthGained).toBeNear(Config.HALF_BLOW, 1e-9)
			expect(out.nailCompleted).toBe(false)
			local perks = Upgrades.perks(profile(0, {}, { "anvil" }))
			local anvil = Stats.withPower(template, template.stats.power * 1e6, nil, perks)
			anvil.rank = 1
			anvil.strike *= 1e4
			local t = Run.new(NOW, anvil, 9)
			t.boss = nil
			t.material = "balsa"
			local done = Run.strike(t, t.swayStart + t.swayPeriod / 4, anvil)
			expect(done.nailCompleted).toBe(true)
		end)

		it("swaps a slab AUTO breaks at once with the Chute", function()
			local perks = Upgrades.perks(profile(0, {}, { "anvil", "chute" }))
			local template = Config.HAMMER_BY_ID.titanobsidian
			local stats = Stats.withPower(template, template.stats.power * 1e6, nil, perks)
			stats.rank = 1
			stats.strike *= 1e4
			local s = Run.new(NOW, stats, 11)
			s.boss = nil
			s.material = "balsa"
			local at = s.swayStart + s.swayPeriod / 4
			local level = s.level
			local out = Run.strike(s, at, stats, true)
			expect(out.nailCompleted).toBe(true)
			expect(out.quick).toBe(true)
			expect(s.swayStart - at).toBeNear(Config.QUICK_SWAP, 1e-6)
			-- the bench is told which slab went down the chute (no fall for the next)
			expect(s.swept).toBe(level)
			expect(s.level > level).toBe(true)
			-- struck by hand it takes its usual breather
			local h = Run.new(NOW, stats, 11)
			h.boss = nil
			h.material = "balsa"
			local hand = Run.strike(h, at, stats, false)
			expect(hand.quick).toBe(nil)
			expect(h.swept).toBe(nil)
			expect(h.swayStart - at).toBeNear(Config.NAIL_TRANSITION, 1e-6)
		end)

		it("lets AUTO reach the socket's rarity with the Lens", function()
			local stats = statsFor("rusty")
			stats.socket = 1e7
			local reach = Run.autoReach(stats)
			expect(reach < 1e7).toBe(true)
			stats.autoSocket = true
			expect(Run.autoReach(stats)).toBe(1e7)
		end)

		it("multiplies the final luck with the shrines, and adds Twin", function()
			local perks = Upgrades.perks(profile(0, {}, { "brazier", "altar", "crucible" }))
			local bare = statsFor("rusty")
			local with = statsFor("rusty", perks)
			expect(with.luck).toBeNear(bare.luck * 1.04 * 1.05, 1e-6)
			expect(with.doubleFind).toBeNear(bare.doubleFind + 0.05, 1e-9)
		end)

		it("comes sooner with the Horseshoe", function()
			local template = Config.HAMMER_BY_ID.rusty
			local bare = statsFor("rusty")
			if bare.pityLimit then
				local perks = Upgrades.perks(profile(0, {}, { "horseshoe" }))
				local with = Stats.withPower(template, template.stats.power, nil, perks)
				expect(with.pityLimit < bare.pityLimit).toBe(true)
			end
		end)
	end)

	describe("the market, wheel and potions", function()
		it("takes the Scales' discount off the price", function()
			local offer = { slot = 1, potion = "luck1", stock = 1, price = 1000 }
			expect(Market.price(offer)).toBe(1000)
			expect(Market.price(offer, 0.15)).toBe(850)
		end)

		it("gives the Fortune Wheel's spin", function()
			expect(Wheel.allowance({}, 1)).toBe(Config.WHEEL.spins + 1)
			expect(Wheel.allowance({ vip = true }, 1)).toBe(Config.WHEEL.vipSpins + 1)
		end)

		it("lets potions stack to the Shelf's minutes", function()
			local potion = Config.POTION_BY_ID.luck1
			expect(Potions.cap(potion, nil)).toBe(Config.POTION_MAX_MINUTES * 60)
			expect(Potions.cap(potion, nil, 90)).toBe(90 * 60)
		end)
	end)

	describe("while away", function()
		local seed = 777
		local function draw(): number
			seed = (seed * 16807) % 2147483647
			return seed / 2147483647
		end

		it("rolls just as Materials.roll does", function()
			for _, luck in { 1, 7, 300, 5e4, 9e5 } do
				for _, socket in { nil :: number?, 40, 3e4, 1e6, 2e8 } do
					for _ = 1, 300 do
						local u = draw() ^ 3
						expect(Offline.roll(luck, u, socket).id).toBe(
							Materials.roll(luck, u, socket).id
						)
					end
				end
			end
		end)

		it("earns nothing without the Strongbox or Apprentice, or for a short absence", function()
			local none = Upgrades.perks(profile())
			expect(Offline.gains(3600, none, 100, 1e3, 1, draw)).toBe(nil)
			local box = Upgrades.perks(profile(0, {}, { "strongbox" }))
			expect(Offline.gains(Config.OFFLINE.least - 1, box, 100, 1e3, 1, draw)).toBe(nil)
		end)

		it(
			"works a nail every OFFLINE.every seconds, up to its hours, only within AUTO's reach",
			function()
				local box = Upgrades.perks(profile(0, {}, { "strongbox" }))
				local luck, reach = 1000, 5000
				local report = Offline.gains(100 * 3600, box, luck, reach, 1, draw) :: any
				expect(report.seconds).toBe(Config.OFFLINE.hours * 3600)
				local total = Config.OFFLINE.hours * 3600 / Config.OFFLINE.every
				-- about AUTO_SHARE of them lie in reach (the cap is at 1 - AUTO_SHARE)
				expect(report.nails / total).toBeNear(1 - luck / reach, 0.05)
				expect(report.coins > 0).toBe(true)
				expect(next(report.materials)).toBe(nil)
				-- the Apprentice keeps them, none past AUTO's reach
				local both = Upgrades.perks(profile(0, {}, { "strongbox", "apprentice" }))
				local kept = Offline.gains(3600, both, luck, reach, 1, draw) :: any
				local n = 0
				for id, copies in kept.materials do
					expect(Materials.get(id).chance <= reach).toBe(true)
					n += copies
				end
				expect(n).toBe(kept.nails)
				-- the Bellows double the nails, the Lantern the hours
				local fast = Upgrades.perks(profile(0, {}, { "strongbox", "bellows", "lantern" }))
				expect(Offline.every(fast)).toBe(Config.OFFLINE.every / 2)
				expect(Offline.counted(100 * 3600, fast)).toBe(12 * 3600)
			end
		)
	end)

	describe("switched off", function()
		Upgrades.enabled = false
		local all = {}
		for _, def in Config.UPGRADES do
			table.insert(all, def.id)
		end

		it("is how the game ships", function()
			expect(Config.UPGRADES_ENABLED).toBe(false)
			expect(wasEnabled).toBe(false)
		end)

		it("gives everyone the quick swap and the one blow, and nothing else", function()
			for _, p in { profile(), profile(0, {}, all) } do
				local perks = Upgrades.perks(p)
				expect(perks.quickSwap).toBe(true)
				expect(perks.oneBlow).toBe(true)
				expect(perks.autoSocket).toBe(false)
				expect(perks.luck).toBe(1)
				expect(perks.coins).toBe(1)
				expect(perks.twin).toBe(0)
				expect(perks.offlineCoins or perks.offlineMaterials).toBe(false)
				expect(perks.potionMinutes).toBe(Config.POTION_MAX_MINUTES)
				expect(perks.spins).toBe(0)
			end
			expect(Upgrades.perks(nil).quickSwap).toBe(true)
		end)

		it("keeps what was bought on the profile but none of it is in force", function()
			local p = profile(0, {}, all)
			for _, id in all do
				expect(p.upgrades[id]).toBe(true)
				expect(Upgrades.owned(p, id)).toBe(false)
			end
			expect(Upgrades.theme(p)).toBe(nil)
			expect(#Upgrades.themes(p)).toBe(0)
		end)

		it("refuses every purchase", function()
			local p = profile(1e15, {}, {})
			for _, def in Config.UPGRADES do
				expect(Upgrades.blocker(p, def)).toBe("off")
			end
		end)

		it("lets a blow drive a nail all the way, as before there were upgrades", function()
			local template = Config.HAMMER_BY_ID[Config.STARTER_HAMMER]
			local stats =
				Stats.withPower(template, template.stats.power, nil, Upgrades.perks(profile()))
			expect(stats.oneBlow).toBe(true)
			expect(stats.quickSwap).toBe(true)
		end)

		Upgrades.enabled = wasEnabled
	end)
end
