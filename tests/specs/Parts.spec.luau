-- Hammer parts: what each material gives in each slot, its specialty and
-- the mutations it breaks with.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Parts = T.requireSrc("shared/Logic/Parts")

	describe("luck", function()
		-- nails a 1-in-X hammer takes, on average, to find anything as rare as itself
		local function nails(chance: number): number
			return chance / Config.hammerLuck(chance)
		end

		-- what it was before luck went up (request: "buff luck more, so that
		-- you get rarer materials than what your socket is about 5% of the
		-- time")
		local function oldLuck(chance: number): number
			local d = math.max(math.log10(math.max(1, chance)), 1)
			return math.max(1, chance / (8 * d ^ 1.3 * 1.5 ^ (d - 1)))
		end

		it(
			"finds something as rare as itself one nail in about 29 from 1 in 100 to 1 in 500,000",
			function()
				-- request: "rebalance the luck from 1 to 1m such that the
				-- upgrades fit in, but players still take as long as before
				-- to go from 1 to 1m in terms of material rarity" (was 1 in 20;
				-- 1 in 31 until the Socket Lens took the Cauldron's place)
				local most = 1 / Config.LUCK_RARER_SHARE
				expect(Config.LUCK_RARER_SHARE).toBeNear(0.034, 1e-9)
				expect(most).toBeNear(1 / 0.034, 1e-9)
				expect(Config.LUCK_SHARE_KNEE).toBe(500000)
				expect(nails(10)).toBeNear(8, 0.01)
				local prev = nails(10)
				for d = 1, 8, 0.25 do
					local n = nails(10 ^ d)
					expect(n >= prev - 1e-9).toBe(true)
					prev = n
				end
				expect(nails(90) < most).toBe(true)
				for d = 2, math.log10(500000), 0.25 do
					expect(nails(10 ^ d)).toBeNear(most, 1e-6)
				end
				expect(nails(500000)).toBeNear(most, 1e-6)
			end
		)

		it(
			"then about one in 33 at 1 in a million, one in 200 at 1 in 100 million, and one in 1,000 from 1 in a trillion on",
			function()
				-- request: "the 5% luck buff should stop at around 500k. it drops
				-- to around 3% at 1m, and then falls more after 1m"
				expect(Config.luckShare(500000)).toBeNear(0.034, 1e-9)
				expect(Config.luckShare(1e6)).toBeNear(0.03, 1e-9)
				expect(nails(1e6)).toBeNear(1 / 0.03, 1e-6)
				-- request: "how about it scaling to 0.5% at 1 in 100m, and then
				-- staying there?" (was: 5.5 times less a decade, 0.022% at 1 in
				-- 3 billion; then that fall stopped at 1% from 1 in 4.4 million)
				expect(Config.LUCK_SHARE_FLOOR).toBeNear(0.005, 1e-9)
				expect(Config.LUCK_SHARE_FLOOR_AT).toBe(1e8)
				-- evenly in decades from 3% to 0.5%: the same factor each decade
				local perDecade = (0.03 / 0.005) ^ 0.5
				expect(Config.luckShare(1e6) / Config.luckShare(1e7)).toBeNear(perDecade, 1e-6)
				expect(Config.luckShare(1e7) / Config.luckShare(1e8)).toBeNear(perDecade, 1e-6)
				expect(Config.luckShare(1e7)).toBeNear(0.03 / perDecade, 1e-9)
				expect(Config.luckShare(9e7) > 0.005).toBe(true)
				expect(Config.luckShare(1e8)).toBeNear(0.005, 1e-12)
				expect(nails(1e8)).toBeNear(200, 1e-6)
				-- request: "Make it be lowered to 0.1% at 1 trillion" (was:
				-- 0.5% from 1 in 100 million to the top); evenly in decades
				-- from 0.5% to 0.1%, then 0.1% to the top
				expect(Config.LUCK_SHARE_TRILLION).toBeNear(0.001, 1e-12)
				expect(Config.LUCK_SHARE_TRILLION_AT).toBe(1e12)
				local lateDecade = (0.005 / 0.001) ^ 0.25
				for d = 8, 11 do
					expect(Config.luckShare(10 ^ d) / Config.luckShare(10 ^ (d + 1))).toBeNear(
						lateDecade,
						1e-6
					)
				end
				expect(Config.luckShare(1e11) > 0.001).toBe(true)
				for _, c in { 1e12, 4e12, 1e13, 3e13, 1e14, 1e15 } do
					expect(Config.luckShare(c)).toBeNear(0.001, 1e-12)
					expect(nails(c)).toBeNear(1000, 1e-6)
				end
				local prev = Config.luckShare(500000)
				for d = math.log10(500000), 15, 0.1 do
					local share = Config.luckShare(10 ^ d)
					expect(share <= prev + 1e-12).toBe(true)
					expect(share >= 0.001 - 1e-12).toBe(true)
					prev = share
				end
			end
		)

		it("never gives less luck than it used to", function()
			for d = 0, 8, 0.1 do
				local chance = 10 ^ d
				expect(Config.hammerLuck(chance) >= oldLuck(chance) - 1e-9).toBe(true)
			end
			-- and far more for a rare socket
			expect(Config.hammerLuck(1e5) / oldLuck(1e5) > 10).toBe(true)
			expect(Config.hammerLuck(1e6) / oldLuck(1e6) > 15).toBe(true)
		end)

		it(
			"makes a luck socket turn up something rarer than itself about 3.4% of the time to 1 in 500,000, about 3% at 1 in a million, then less, about 0.5% at 1 in 100 million and 0.1% from 1 in a trillion on",
			function()
				local Materials = T.requireSrc("shared/Logic/Materials")
				local knee, three, past = 0, 0, 0
				local pastSum, pastLow, trillion = 0, 0, 0
				local playable = Materials.playable()
				-- the rarest has nothing rarer to turn up
				local top = playable[#playable].chance
				for _, socket in playable do
					if
						socket.specialty == "luck"
						and socket.chance >= 120
						and socket.chance < top
						and not socket.boss
					then
						local luck = Parts.luck(socket.id)
						-- and the loops past the base track (Config.LOOP_*)
						local rarer =
							math.min(1, luck / Config.loopChance(Config.LOOP_TRACK[1].chance, 1))
						for _, material in Materials.playable() do
							if material.chance > socket.chance then
								rarer += Materials.odds(material, luck)
							end
						end
						local c = socket.chance
						if c <= 500000 then
							expect(rarer > 0.026 and rarer < 0.037).toBe(true)
							knee += 1
						elseif c >= 800000 and c <= 1250000 then
							expect(rarer > 0.022 and rarer < 0.036).toBe(true)
							three += 1
						elseif c >= 2000000 then
							expect(rarer < 0.03).toBe(true)
							past += 1
							if c >= 1e8 then
								-- 0.5% at 1 in 100 million, falling to 0.1% at 1 in a
								-- trillion and staying there (Config.luckShare)
								pastSum += 1
								local share = Config.luckShare(c)
								if rarer > share * 0.6 and rarer < share * 1.4 then
									pastLow += 1
								else
									print(`    {socket.id} 1 in {c}: {rarer}`)
								end
								if c >= 1e12 then
									trillion += 1
									expect(rarer > 0.0006 and rarer < 0.0014).toBe(true)
								end
							end
						end
					end
				end
				expect(knee > 70).toBe(true)
				expect(three > 3).toBe(true)
				expect(past > 20).toBe(true)
				expect(pastSum > 5 and pastLow == pastSum).toBe(true)
				expect(trillion > 5).toBe(true)
			end
		)

		it("is the material's hammer's luck, and a luck socket's", function()
			for _, material in Config.MATERIALS do
				local hammer = Config.HAMMER_BY_ID[material.hammer]
				-- (both rounded for display)
				local luck = math.max(1, Config.hammerLuck(material.chance))
				expect(hammer.stats.luck).toBeNear(luck, luck * 0.05 + 0.05)
				if material.specialty == "luck" then
					expect(Parts.luck(material.id)).toBeNear(luck, luck * 0.05 + 0.05)
				end
			end
		end)
	end)

	describe("stash keys", function()
		it("name a material", function()
			local oak = Parts.parse("oak")
			expect(oak and oak.id).toBe("oak")
			expect(Parts.name("oak")).toBe("Oak")
		end)

		it("reject anything else", function()
			for _, bad in
				{
					"nope",
					"oak:gilded",
					"oak:nope",
					"oak:",
					":gilded",
					"",
					5,
					nil,
					{},
					string.rep("a", 80),
				}
			do
				expect(Parts.valid(bad)).toBe(false)
			end
		end)

		it("are as rare as their material", function()
			expect(Parts.chance("oak")).toBe(Config.MATERIAL_BY_ID.oak.chance)
		end)
	end)

	describe("specialties", function()
		it("give every material one, most of them a single stat", function()
			local count: { [string]: number } = {}
			for _, material in Config.MATERIALS do
				local s = material.specialty
				expect(s == "power" or s == "control" or s == "luck" or s == "all").toBe(true)
				count[s] = (count[s] or 0) + 1
				if s == "all" then
					expect(material.boss ~= nil).toBe(true)
				end
			end
			for _, s in { "power", "control", "luck" } do
				expect(count[s]).toBeGreaterThan(#Config.MATERIALS / 4)
			end
			expect(count.all).toBeLessThan(10)
		end)

		it("spread each family over at least three stats", function()
			local seen: { [string]: { [string]: boolean } } = {}
			for _, material in Config.MATERIALS do
				seen[material.family] = seen[material.family] or {}
				seen[material.family][material.specialty] = true
			end
			for _, stats in seen do
				local n = 0
				for s in stats do
					if s ~= "all" then
						n += 1
					end
				end
				expect(n >= 3).toBe(true)
			end
		end)

		it("make a specialist as good in its slot as the material's own hammer was", function()
			for _, material in Config.MATERIALS do
				local own = Config.HAMMER_BY_ID[material.hammer]
				if material.specialty == "power" or material.specialty == "all" then
					expect(Parts.power(material.id)).toBe(own.stats.power)
				end
				if material.specialty == "luck" or material.specialty == "all" then
					expect(Parts.luck(material.id)).toBe(own.stats.luck)
				end
			end
		end)

		it("give PART_OFF of the rest", function()
			local iron = Config.MATERIAL_BY_ID.iron -- power
			expect(iron.specialty).toBe("power")
			local full = Parts.baseControl(iron.chance) - 1
			expect(Parts.control("iron") - 1).toBeNear(full * Config.PART_OFF, 0.006)
			local bamboo = Config.MATERIAL_BY_ID.bamboo -- control
			expect(bamboo.specialty).toBe("control")
			expect(Parts.power("bamboo")).toBeNear(
				Parts.basePower(bamboo.chance) * Config.PART_OFF,
				1
			)
			expect(Parts.control("bamboo")).toBeNear(Parts.baseControl(bamboo.chance), 0.006)
		end)

		it("give a handle a tenth wider windows per tenfold of power, with no cap", function()
			for _, chance in { 1, 10, 1e3, 1e6, 1e8 } do
				local power = Parts.basePower(chance)
				expect(Parts.baseControl(chance)).toBeNear(
					1 + Config.CONTROL_SCALE * math.log10(1 + power / 10)
				)
			end
			-- far less than power once widened the windows by
			expect(Config.CONTROL_SCALE).toBeLessThan(Config.WINDOW_SCALE)
			-- the base track's rarest handle stays under power's cap
			local track = Config.LOOP_TRACK
			expect(Parts.baseControl(track[#track].chance)).toBeLessThan(Config.WINDOW_MAX)
			-- no cap (request: "Make loops endless"): it keeps growing through
			-- the loops, past what a number holds too
			local function handle(loop: number): number
				return Parts.control(`{track[#track].id}+{loop}`)
			end
			expect(handle(19)).toBeGreaterThan(handle(1))
			expect(handle(21)).toBeGreaterThan(handle(19))
			expect(handle(1000)).toBeGreaterThan(handle(21))
			expect(handle(Config.LOOP_MAX)).toBeGreaterThan(handle(1000))
			expect(handle(Config.LOOP_MAX) < math.huge).toBe(true)
			-- past a number, the same curve as by its chance (to the rounding)
			local at = Config.loopChance(track[1].chance, 20)
			expect(at < math.huge).toBe(true)
			expect(Config.controlAtDecades(math.log10(at))).toBeNear(Config.controlAt(at), 1e-6)
			local best = 1
			for _, material in Config.MATERIALS do
				if material.specialty == "control" then
					best = math.max(best, Parts.control(material.id))
				end
			end
			expect(best).toBeGreaterThan(1.4)
		end)

		it("keep every part's stats in range, rarer specialists better", function()
			local last: { [string]: number } = {}
			for _, material in Config.MATERIALS do
				local id = material.id
				expect(Parts.power(id)).toBeGreaterThan(0)
				expect(Parts.control(id) >= 1 and Parts.control(id) < math.huge).toBe(true)
				expect(Parts.luck(id) >= 1).toBe(true)
				local s = material.specialty
				local value = if s == "power"
					then Parts.power(id)
					elseif s == "control" then Parts.control(id)
					elseif s == "luck" then Parts.luck(id)
					else nil
				if value then
					expect(value >= (last[s] or 0)).toBe(true)
					last[s] = value
				end
			end
		end)
	end)

	describe("the socket", function()
		it("is worth its luck alone", function()
			for _, key in { "birch", "oak", "nebula", "gold", "iron", "jade" } do
				expect(Parts.score(key, "socket")).toBe(Parts.luck(key))
			end
		end)

		it("is a luck specialist's best slot, as the starter's is", function()
			expect(Config.MATERIAL_BY_ID.birch.specialty).toBe("luck")
			expect(Config.STARTER_BUILD.socket).toBe("birch")
		end)
	end)

	describe("mutations", function()
		it("are gone: no mutated parts and nothing to roll them", function()
			expect((Config :: any).MUTATIONS).toBe(nil)
			expect((Config :: any).MUTATION_BY_ID).toBe(nil)
			expect((Parts :: any).rollMutation).toBe(nil)
			expect((Parts :: any).key).toBe(nil)
			expect(Parts.valid("iron:tempered")).toBe(false)
			-- nor a Mutagen potion to make them likelier
			expect(Config.POTION_KIND_BY_ID.mutagen).toBe(nil)
			for _, segment in Config.WHEEL.segments do
				expect(string.match(segment.potion, "^mutagen") == nil).toBe(true)
			end
		end)
	end)

	describe("sorting the stash", function()
		it("puts the best for a slot first, and skips empty and unknown keys", function()
			local stash = { oak = 2, iron = 1, ["iron:tempered"] = 1, gold = 3, nope = 4, ruby = 0 }
			local heads = Parts.sorted(stash, "head")
			expect(#heads).toBe(3)
			for i = 2, #heads do
				expect(Parts.power(heads[i - 1]) >= Parts.power(heads[i])).toBe(true)
			end
			local sockets = Parts.sorted(stash, "socket")
			expect(sockets[1]).toBe("gold")
			local rarest = Parts.sorted(stash)
			expect(rarest[1]).toBe("gold")
		end)
	end)
end
