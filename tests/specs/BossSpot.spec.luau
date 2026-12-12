-- Where a boss stands: right behind the bench, but never so close that its
-- fight carries it into the bench or over the nails.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local BossSpot = T.requireSrc("shared/Logic/BossSpot")
	local BossReach = T.requireSrc("shared/BossReach")
	local Config = T.requireSrc("shared/Config")

	describe("BossSpot", function()
		it("has a measured reach for every boss", function()
			for _, boss in Config.BOSSES do
				expect(BossReach.bosses[boss.id] ~= nil).toBe(true)
			end
		end)

		it("keeps every boss clear of the bench through its whole fight", function()
			for _, boss in Config.BOSSES do
				local reach = BossReach.bosses[boss.id]
				local d = BossSpot.distance(boss.id)
				expect(d - reach.low).toBeGreaterThan(Config.BOSS_CLEAR.low - 1e-9)
				expect(d - reach.high).toBeGreaterThan(Config.BOSS_CLEAR.high - 1e-9)
			end
		end)

		it("stands most bosses closer than the old spot, none further", function()
			local closer = 0
			for _, boss in Config.BOSSES do
				local d = BossSpot.distance(boss.id)
				expect(d).toBeLessThan(Config.BOSS_DISTANCE + 0.1)
				if d < Config.BOSS_DISTANCE - 1 then
					closer += 1
				end
			end
			expect(closer).toBeGreaterThan(#Config.BOSSES - 2)
		end)

		it("falls back to the old spot for a boss it has no measure of", function()
			expect(BossSpot.distance("nobody")).toBe(Config.BOSS_DISTANCE)
		end)
	end)
end
