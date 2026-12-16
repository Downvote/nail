-- Money and the market: what breaks pay, the rotating offers, stock and
-- buying.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Market = T.requireSrc("shared/Logic/Market")

	local function profile(coins: number): any
		return { coins = coins, potions = {}, passes = {}, market = { rotation = -1, bought = {} } }
	end

	describe("money", function()
		it("pays more for rarer materials", function()
			expect(Market.pay(1)).toBe(Config.COIN_BASE)
			expect(Market.pay(100)).toBe(math.floor(Config.COIN_BASE * 100 ^ Config.COIN_EXP + 0.5))
			expect(Market.pay(1e6)).toBeGreaterThan(Market.pay(1e4))
			expect(Market.pay(100, 2)).toBe(
				math.floor(Config.COIN_BASE * 100 ^ Config.COIN_EXP * 2 + 0.5)
			)
		end)
	end)

	describe("the market", function()
		it("offers four potions a restock (request: 4 potions per refresh)", function()
			expect(Config.MARKET.slots).toBe(4)
			expect(#Market.offers(Market.rotation(1.7e9))).toBe(4)
		end)

		it("is the same for everyone in a rotation and changes between them", function()
			local now = 1.7e9
			local r = Market.rotation(now)
			expect(Market.rotation(Market.endsAt(r) - 0.01)).toBe(r)
			expect(Market.rotation(Market.endsAt(r))).toBe(r + 1)
			local a, b = Market.offers(r), Market.offers(r)
			expect(#a).toBe(Config.MARKET.slots)
			for i, offer in a do
				expect(offer.potion).toBe(b[i].potion)
				expect(offer.slot).toBe(i)
			end
			local differs = false
			for k = 1, 5 do
				local other = Market.offers(r + k)
				for i, offer in other do
					if offer.potion ~= a[i].potion then
						differs = true
					end
				end
			end
			expect(differs).toBe(true)
		end)

		it("never offers the same potion twice, commonest first", function()
			for r = 1000, 1200 do
				local seen = {}
				local lastTier = 0
				for _, offer in Market.offers(r) do
					expect(seen[offer.potion]).toBe(nil)
					seen[offer.potion] = true
					local tier = Config.POTION_BY_ID[offer.potion].tier
					expect(tier >= lastTier).toBe(true)
					lastTier = tier
					expect(offer.stock).toBe(Config.POTION_TIERS[tier].stock)
					expect(offer.price).toBe(Config.POTION_BY_ID[offer.potion].price)
				end
			end
		end)

		-- With Luck seldom, Power and Auto Reach are the only regular
		-- Commons, so a slot they can't fill goes up a tier
		-- (Config.MARKET.tries); the rarest tiers stay as rare as they were.
		it("stocks the rarer tiers less often, Epic and up no more than before", function()
			local count = {}
			local luck, all = 0, 0
			local n = 3000
			for r = 1, n do
				for _, offer in Market.offers(r) do
					local potion = Config.POTION_BY_ID[offer.potion]
					count[potion.tier] = (count[potion.tier] or 0) + 1
					all += 1
					if potion.kind == "luck" then
						luck += 1
					end
				end
			end
			expect(all).toBe(n * Config.MARKET.slots)
			for tier = 4, #Config.POTION_TIERS do
				expect((count[tier] or 0)).toBeLessThan(count[tier - 1])
			end
			expect(count[4]).toBeLessThan(count[1])
			expect((count[6] or 0)).toBeGreaterThan(0)
			-- Epic, Legendary and Mythic a restock: at most what they were
			-- (0.74, 0.34, 0.12) before Control went
			expect(count[4] / n <= 0.75).toBe(true)
			expect(count[5] / n <= 0.35).toBe(true)
			expect((count[6] or 0) / n <= 0.13).toBe(true)
			-- request: "Make luck potions appear 1/5 as often" (23.7% of the
			-- offers were Luck)
			expect(luck / all > 0.04 and luck / all < 0.055).toBe(true)
		end)

		it("sells up to the stock for coins, and restocks next rotation", function()
			local now = 1.7e9
			local r = Market.rotation(now)
			local offer = Market.offers(r)[1]
			local p = profile(offer.price * (offer.stock + 2))
			for _ = 1, offer.stock do
				expect(Market.buy(p, now, 1)).toBe(true)
			end
			local ok, why = Market.buy(p, now, 1)
			expect(ok).toBe(false)
			expect(why).toBe("stock")
			expect(p.potions[offer.potion]).toBe(offer.stock)
			expect(p.coins).toBe(offer.price * 2)
			-- the next rotation's offers are on sale afresh
			local later = Market.endsAt(r) + 1
			local next1 = Market.offers(r + 1)[1]
			p.coins = next1.price
			expect(Market.buy(p, later, 1)).toBe(true)
			expect(Market.bought(p, r + 1, 1)).toBe(1)
		end)

		it("refuses without the coins, or a slot that isn't there", function()
			local now = 1.7e9
			local offer = Market.offers(Market.rotation(now))[1]
			local p = profile(offer.price - 1)
			local ok, why = Market.buy(p, now, 1)
			expect(ok).toBe(false)
			expect(why).toBe("coins")
			expect(p.coins).toBe(offer.price - 1)
			local ok2, why2 = Market.buy(p, now, 99)
			expect(ok2).toBe(false)
			expect(why2).toBe("slot")
		end)

		it("buys nothing if the slot's potion changed since the buyer saw it", function()
			local now = 1.7e9
			local r = Market.rotation(now)
			local offer = Market.offers(r)[1]
			local nextOffer = Market.offers(r + 1)[1]
			local p = profile(10 ^ 9)
			expect(Market.buy(p, now, 1, offer.potion)).toBe(true)
			if nextOffer.potion ~= offer.potion then
				local coins = p.coins
				local ok, why = Market.buy(p, Market.endsAt(r) + 1, 1, offer.potion)
				expect(ok).toBe(false)
				expect(why).toBe("changed")
				expect(p.coins).toBe(coins)
			end
		end)

		it("doubles every offer's stock with the Big Market pass", function()
			local now = 1.7e9
			local r = Market.rotation(now)
			local offer = Market.offers(r)[1]
			local p = profile(0)
			expect(Market.left(p, r, offer)).toBe(offer.stock)
			p.passes.stock = true
			expect(Market.left(p, r, offer)).toBe(offer.stock * Config.PASS_STOCK)
		end)
	end)

	describe("retries", function()
		it("sells a lost nail's retry in its rarity's band", function()
			local bands = Config.RETRY_PRODUCTS
			expect(Market.retryProduct(Config.RETRY_MIN_CHANCE).id).toBe(bands[1].id)
			expect(Market.retryProduct(bands[1].below - 1).id).toBe(bands[1].id)
			expect(Market.retryProduct(bands[1].below).id).toBe(bands[2].id)
			expect(Market.retryProduct(1e8).id).toBe(bands[#bands].id)
			-- rarer bands cost more
			for i = 2, #bands do
				expect(bands[i].robux).toBeGreaterThan(bands[i - 1].robux)
			end
		end)

		it("spends the cheapest credit that covers the nail", function()
			local bands = Config.RETRY_PRODUCTS
			local commonest, rarest = bands[1], bands[#bands]
			-- no credits
			expect(Market.retryCredit({}, 50)).toBe(nil)
			-- a credit for rarer nails covers a commoner one
			expect(Market.retryCredit({ [rarest.id] = 1 }, 50)).toBe(rarest.id)
			-- the cheapest that covers comes first
			expect(Market.retryCredit({ [commonest.id] = 2, [rarest.id] = 1 }, 50)).toBe(
				commonest.id
			)
			-- a credit for commoner nails doesn't cover a rarer one
			expect(Market.retryCredit({ [commonest.id] = 5 }, 1e7)).toBe(nil)
			expect(Market.retryCredit({ [commonest.id] = 5, [rarest.id] = 1 }, 1e7)).toBe(rarest.id)
		end)
	end)
end
