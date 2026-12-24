-- Christmas (request: "make snow tokens. these tokens come in 1 in 200, and
-- can be exchanged for a new row of limited auguments. balance the row in a
-- way that the first requires a few, second a lot, and the last a challenge
-- to get"): the season has an end; while it lasts one slab in 200 is a Snow
-- Token, without moving any other token; and its three augments can only be
-- exchanged for until then, but keep working after it.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Augments = T.requireSrc("shared/Logic/Augments")
	local Build = T.requireSrc("shared/Logic/Build")
	local Materials = T.requireSrc("shared/Logic/Materials")
	local Rng = T.requireSrc("shared/Logic/Rng")
	local Run = T.requireSrc("shared/Logic/Run")
	local Season = T.requireSrc("shared/Logic/Season")
	local Stats = T.requireSrc("shared/Logic/Stats")
	local TokenAsset = T.requireSrc("shared/TokenAsset")
	local BannerStyles = T.requireSrc("client/BannerStyles")

	local ENDS = Config.CHRISTMAS_ENDS
	local DURING, AFTER = ENDS - 86400, ENDS + 1
	local SNOW = Config.SNOW_TOKEN.id

	local function profile(tokens: any?): any
		return {
			tokens = tokens or {},
			augments = {},
			augment = nil,
			pouch = 0,
			sack = 0,
			active = {},
			passes = {},
			upgrades = {},
			hammer = {},
		}
	end

	local function stats(augment: string?, snow: boolean?): any
		local s =
			Stats.withAugment(Stats.forTemplate(Build.template(Config.STARTER_BUILD)), augment)
		s.snow = snow
		return s
	end

	local function strikeAt(state: any, s: any, off: number)
		local t = math.max(state.swayStart, state.lastStrike + 0.05) + 0.001
		for _ = 1, 40000 do
			local at = Run.swayOffset(state, t) - Run.headOffset(state.depth, state.bend)
			if math.abs(at - off) < 0.01 and Run.canStrike(state, t) then
				return Run.strike(state, t, s, false)
			end
			t += 0.0005
		end
		error("no such moment")
	end

	-- breaks the slab on the bench (an easy one) and says what happened
	local function breakOne(state: any, s: any): any
		Run.forceMaterial(state, state.swayStart, Config.MATERIALS[1].id)
		for _ = 1, 40 do
			local out = strikeAt(state, s, 0)
			if out.nailCompleted then
				return out
			end
		end
		error("never broke")
	end

	local function snapOne(state: any, s: any)
		Run.forceMaterial(state, state.swayStart, Config.MATERIALS[1].id)
		state.nailOffs = Config.OFF_SNAP - 1
		local _, good, contact = Run.windows(s, Run.nail(state))
		local out = strikeAt(state, s, (good + contact) / 2)
		expect(out.snapped).toBe(true)
	end

	describe("the season", function()
		it("runs until its end and says how long is left", function()
			expect(Season.christmas(DURING)).toBe(true)
			expect(Season.christmas(ENDS)).toBe(false)
			expect(Season.christmas(AFTER)).toBe(false)
			expect(Season.left(DURING)).toBe(86400)
			expect(Season.left(AFTER)).toBe(0)
		end)

		it("can be turned on and off for a test, whatever the date", function()
			Season.force(true)
			expect(Season.christmas(AFTER)).toBe(true)
			expect(Season.left(AFTER)).toBe(0)
			Season.force(false)
			expect(Season.christmas(DURING)).toBe(false)
			Season.force(nil)
			expect(Season.christmas(DURING)).toBe(true)
		end)

		it("tells the time left in days, then hours, then minutes", function()
			expect(Season.clock(12 * 86400 + 5)).toBe("12 days")
			expect(Season.clock(2 * 86400)).toBe("2 days")
			expect(Season.clock(2 * 86400 - 1)).toBe("47 hours")
			expect(Season.clock(3600 * 2)).toBe("2 hours")
			expect(Season.clock(3600 * 2 - 1)).toBe("119 minutes")
			expect(Season.clock(61)).toBe("1 minute")
			expect(Season.clock(20)).toBe("1 minute")
		end)
	end)

	describe("the Snow Token", function()
		it("is 1 in 200, a token and not a material", function()
			local token = Config.SNOW_TOKEN
			expect(token.chance).toBe(200)
			expect(token.token).toBe("Snow")
			expect(Config.TOKEN_BY_ID[SNOW]).toBe(token)
			expect(Materials.get(SNOW)).toBe(token)
			expect(Materials.exists(SNOW)).toBe(false)
			expect(table.find(Config.TOKENS, token)).toBe(nil)
			expect(#Config.EVERY_TOKEN).toBe(#Config.TOKENS + 1)
		end)

		it("has a mesh, its halves, a paint, a picture and a banner", function()
			local names = {}
			for _, part in TokenAsset.parts do
				names[part.name] = true
			end
			for _, half in { "", "Left", "Right" } do
				expect(names[`TokenSnow{half}`]).toBe(true)
			end
			expect(TokenAsset.colorMaps[SNOW] ~= nil).toBe(true)
			expect(TokenAsset.dips[SNOW] ~= nil).toBe(true)
			expect(table.find(TokenAsset.pictures.order, SNOW) ~= nil).toBe(true)
			expect(BannerStyles.tokens.Snow ~= nil).toBe(true)
		end)

		it("comes up once in 200 slabs in the season, and never moves another token", function()
			local slabs, snow, seen = 200000, 0, 0
			for level = 1, slabs do
				local plain = Run.tokenAt(777, level)
				local festive = Run.tokenAt(777, level, true)
				if plain then
					expect(festive).toBe(plain)
					seen += 1
				elseif festive then
					expect(festive.id).toBe(SNOW)
					snow += 1
				end
			end
			expect(snow).toBeNear(1000, 130) -- four deviations
			expect(seen > 2000).toBe(true)
		end)

		it("is on the bench while it is Christmas, and gone after", function()
			local p = profile()
			expect(Stats.forProfile(p, DURING).snow).toBe(true)
			expect(Stats.forProfile(p, AFTER).snow).toBe(nil)
			local s = stats()
			local state = Run.new(1000, s, 777)
			local level = 1
			while Run.tokenAt(777, level) or not Run.tokenAt(777, level, true) do
				level += 1
			end
			state.level = level
			expect(Run.rollMaterial(state, stats(nil, true), 1000)).toBe(SNOW)
			expect(Run.rollMaterial(state, s, 1000) ~= SNOW).toBe(true)
		end)
	end)

	describe("the limited augments", function()
		it("are three, for Snow Tokens alone: a few, a lot, and a challenge", function()
			local costs = {}
			for _, def in Config.SNOW_AUGMENTS do
				expect(def.tier).toBe("Snow")
				expect(Config.AUGMENT_BY_ID[def.id]).toBe(def)
				expect(table.find(Config.AUGMENTS, def)).toBe(nil)
				expect(table.find(TokenAsset.pictures.order, def.id) ~= nil).toBe(true)
				local kinds = 0
				for id, count in def.cost do
					kinds += 1
					expect(id).toBe(SNOW)
					table.insert(costs, count)
				end
				expect(kinds).toBe(1)
			end
			expect(table.concat(costs, " ")).toBe("5 40 150")
			expect(#Config.EVERY_AUGMENT).toBe(#Config.AUGMENTS + 3)
		end)

		it("can be exchanged for in the season only", function()
			local p = profile({ [SNOW] = 45 })
			expect(Augments.open(Config.AUGMENTS[1], AFTER)).toBe(true)
			expect(Augments.open(Config.AUGMENT_BY_ID.snowball, DURING)).toBe(true)
			expect(Augments.open(Config.AUGMENT_BY_ID.snowball, AFTER)).toBe(false)
			expect(Augments.ready(p, DURING).snowball).toBe(true)
			expect(Augments.ready(p, DURING).sack).toBe(true)
			expect(Augments.ready(p, DURING).twelvedays).toBe(nil)
			expect(next(Augments.ready(p, AFTER))).toBe(nil)
			local ok, why = Augments.exchange(p, "snowball", AFTER)
			expect(ok).toBe(false)
			expect(why).toBe("season")
			expect(p.tokens[SNOW]).toBe(45)
			expect((Augments.exchange(p, "snowball", DURING))).toBe(true)
			expect(p.tokens[SNOW]).toBe(40)
			-- it is the player's for good: worn, taken off and put on after it
			expect(Augments.equipped(p).id).toBe("snowball")
			expect(Augments.equip(p, "")).toBe(true)
			expect(Augments.equip(p, "snowball")).toBe(true)
			expect(Stats.forProfile(p, AFTER).augment).toBe("snowball")
		end)
	end)

	describe("the row in the Market", function()
		local function ids(p: any, now: number): string
			local out = {}
			for _, def in Augments.limited(p, now) do
				table.insert(out, def.id)
			end
			return table.concat(out, " ")
		end

		it("lists all three in the season, cheapest first", function()
			expect(ids(profile(), DURING)).toBe("snowball sack twelvedays")
		end)

		it("lists only your own once it is over", function()
			local p = profile({ [SNOW] = 500 })
			expect(ids(p, AFTER)).toBe("")
			p.augments.sack = true
			expect(ids(p, AFTER)).toBe("sack")
			expect(ids(p, DURING)).toBe("snowball sack twelvedays")
		end)
	end)

	describe("Snowball", function()
		it("pays 2% more for each slab in a row, up to double", function()
			local s = stats("snowball")
			local state = Run.new(1000, s, 4242)
			for n = 1, 55 do
				expect(breakOne(state, s).snowball).toBeNear(math.min(2, 1 + 0.02 * n), 1e-9)
			end
			expect(Run.snowball(state)).toBe(2)
		end)

		it("starts again when a slab is lost, but not on a miss", function()
			local s = stats("snowball")
			local state = Run.new(1000, s, 4242)
			for _ = 1, 5 do
				breakOne(state, s)
			end
			expect(strikeAt(state, s, -0.98).quality).toBe("Miss")
			expect(Run.snowball(state)).toBeNear(1.1, 1e-9)
			snapOne(state, s)
			expect(Run.snowball(state)).toBe(1)
			expect(breakOne(state, s).snowball).toBeNear(1.02, 1e-9)
		end)

		it("starts again when it is taken off, and counts nothing for others", function()
			local s, plain = stats("snowball"), stats()
			local state = Run.new(1000, s, 4242)
			breakOne(state, s)
			Run.equip(state, plain, state.swayStart)
			expect(breakOne(state, plain).snowball).toBe(nil)
			Run.equip(state, s, state.swayStart)
			expect(breakOne(state, s).snowball).toBe(nil) -- on from the next slab
			expect(breakOne(state, s).snowball).toBeNear(1.02, 1e-9)
		end)
	end)

	describe("Santa's Sack", function()
		it("has a present every 50 slabs, counted while it is worn", function()
			local p = profile()
			expect(Augments.fillSack(p, 60)).toBe(0)
			p.augments = { sack = true, pouch = true }
			p.augment = "sack"
			expect(Augments.fillSack(p, 49)).toBe(0)
			expect(Augments.fillSack(p, 1)).toBe(1)
			expect(Augments.fillSack(p, 120)).toBe(2)
			expect(p.sack).toBe(20)
			expect(Augments.fillPouch(p, 100)).toBe(0) -- not the pouch's
			p.augment = "pouch"
			expect(Augments.fillSack(p, 100)).toBe(0)
			expect(Augments.fillPouch(p, 100)).toBe(1)
			expect(p.sack).toBe(20)
		end)

		it("holds a token 1 time in 5, else a potion or coins alike", function()
			local seen = { token = 0, potion = 0, coins = 0 }
			for i = 1, 1000 do
				seen[Augments.present((i - 0.5) / 1000)] += 1
			end
			expect(seen.token).toBe(200)
			expect(seen.potion).toBe(400)
			expect(seen.coins).toBe(400)
		end)

		it("holds Snow Tokens in the season, bronze ones after", function()
			expect(Augments.presentToken(DURING)).toBe(SNOW)
			expect(Augments.presentToken(AFTER)).toBe("tokenbronze")
		end)
	end)

	describe("Twelve Days", function()
		it("rolls every 12th slab at 12 times the luck, and says when", function()
			local s, plain = stats("twelvedays"), stats()
			for level = 1, 48 do
				expect(Run.slabLuck(s, 5, level)).toBe(if level % 12 == 0 then 12 else 1)
				expect(Run.slabLuck(plain, 5, level)).toBe(1)
			end
			local state = Run.new(1000, s, 5)
			expect(Run.giftIn(state)).toBe(11)
			state.level = 12
			expect(Run.giftIn(state)).toBe(0)
			state.level = 13
			expect(Run.giftIn(state)).toBe(11)
			state.retries = 1 -- a slab bought back had its roll already
			expect(Run.giftIn(state)).toBe(0)
		end)

		it("finds a little under what Second Look does", function()
			local lucky, look, plain = stats("twelvedays"), stats("secondlook"), stats()
			local state = Run.new(1000, plain, 99)
			local rare = { 0, 0, 0 }
			for level = 1, 120000 do
				state.level = level
				if
					not Materials.token(state.material)
					and Rng.unit(99, Rng.TOKEN, level) > 0.02
				then
					for i, s in { plain, lucky, look } do
						if Materials.get(Run.rollMaterial(state, s, 1000)).chance >= 300 then
							rare[i] += 1
						end
					end
				end
			end
			expect(rare[2] / rare[1]).toBeNear(23 / 12, 0.25)
			expect(rare[3] / rare[1]).toBeNear(2, 0.25)
		end)
	end)
end
