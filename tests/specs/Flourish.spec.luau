-- The menus' touches of life as numbers (request: "Polish everything even
-- further, with more flavour to it"): embers, warm edges, the floating
-- hammer, sparks, the hammer dropping in, a card turning over and
-- the wheel's bulbs.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Flourish = T.requireSrc("shared/Logic/Flourish")

	describe("Flourish.hash", function()
		it("is the same each time and stays in [0, 1)", function()
			for i = 1, 200 do
				local a = Flourish.hash(i, 3)
				expect(a).toBe(Flourish.hash(i, 3))
				expect(a >= 0 and a < 1).toBe(true)
			end
		end)
	end)

	describe("Flourish.ember", function()
		it("stays on the screen's width and in its lower part", function()
			for i = 1, Flourish.EMBERS.count do
				for t = 0, 20, 0.37 do
					local e = Flourish.ember(i, t)
					expect(e.x > -0.02 and e.x < 1.02).toBe(true)
					expect(e.y > 0.15 and e.y < 1.06).toBe(true)
					expect(e.alpha >= 0 and e.alpha <= Flourish.EMBERS.strength).toBe(true)
					expect(e.size >= Flourish.EMBERS.size[1] and e.size <= Flourish.EMBERS.size[2]).toBe(
						true
					)
				end
			end
		end)

		it("rises over its life and starts again somewhere else", function()
			-- ember 3, sampled finely: y falls steadily, then jumps back down
			local last = Flourish.ember(3, 0)
			local rises, jumps = 0, 0
			for t = 0.02, 14, 0.02 do
				local e = Flourish.ember(3, t)
				if e.y < last.y then
					rises += 1
				elseif e.y > last.y + 0.05 then
					jumps += 1
				end
				last = e
			end
			expect(rises > 600).toBe(true)
			expect(jumps >= 2).toBe(true)
		end)

		it("is faint as it starts and as it ends", function()
			-- just after a restart (a jump down) it hardly shows
			local last = Flourish.ember(5, 0)
			for t = 0.01, 12, 0.01 do
				local e = Flourish.ember(5, t)
				if e.y > last.y + 0.05 then
					expect(e.alpha < 0.1).toBe(true)
					expect(last.alpha < 0.1).toBe(true)
				end
				last = e
			end
		end)
	end)

	describe("Flourish.edges", function()
		it("breathes but never goes out", function()
			local lo, hi = 1, 0
			for t = 0, 12, 0.05 do
				local l, b, r = Flourish.edges(t)
				for _, v in { l, b, r } do
					expect(v >= 0.35 and v <= 1).toBe(true)
				end
				lo, hi = math.min(lo, l), math.max(hi, l)
			end
			expect(hi - lo > 0.2).toBe(true)
		end)
	end)

	describe("Flourish.float", function()
		it("rises and sinks a little, its shadow tighter and fainter when high", function()
			local F = Flourish.FLOAT
			local up, _, shadow, fade = Flourish.float(F.period / 4) -- top
			local down, _, shadowLow, fadeLow = Flourish.float(F.period * 3 / 4) -- bottom
			expect(math.abs(up - F.lift) < 1e-9).toBe(true)
			expect(math.abs(down + F.lift) < 1e-9).toBe(true)
			expect(shadow < shadowLow).toBe(true)
			expect(fade < fadeLow).toBe(true)
			expect(math.abs(shadowLow - 1) < 1e-9).toBe(true)
			for t = 0, 6, 0.1 do
				local _, tilt = Flourish.float(t)
				expect(math.abs(tilt) <= F.tilt + 1e-9).toBe(true)
			end
		end)
	end)

	describe("Flourish.spark", function()
		it("flies upwards first, then falls and goes out", function()
			for k = 1, 30 do
				local s = Flourish.spark(k, 11)
				expect(s.vy < 0).toBe(true)
				local _, y0 = Flourish.sparkAt(s, 0.05)
				expect(y0 < 0).toBe(true)
				local _, _, gone = Flourish.sparkAt(s, s.life + 0.01)
				expect(gone).toBe(0)
				local _, _, early = Flourish.sparkAt(s, 0)
				expect(early).toBe(1)
			end
		end)

		it("fans either way", function()
			local left, right = 0, 0
			for k = 1, 40 do
				local s = Flourish.spark(k, 3)
				if s.vx < 0 then
					left += 1
				else
					right += 1
				end
			end
			expect(left >= 8 and right >= 8).toBe(true)
		end)
	end)

	describe("Flourish.drop", function()
		it("falls from above, lands, bounces and settles in place", function()
			local D = Flourish.DROP
			local high = Flourish.drop(0)
			expect(math.abs(high - D.fall) < 1e-9).toBe(true)
			local _, squash = Flourish.drop(D.time + 0.01)
			expect(squash < 1).toBe(true)
			local mid = Flourish.drop(D.time + D.settle / 3)
			expect(mid > 0 and mid <= D.bounce).toBe(true)
			local rest, scale, done = Flourish.drop(D.time + D.settle + 0.01)
			expect(math.abs(rest) < 1e-9).toBe(true)
			expect(scale).toBe(1)
			expect(done).toBe(true)
		end)
	end)

	describe("Flourish.flip", function()
		it("shakes the back, turns it away, then pops the card back to its size", function()
			local F = Flourish.FLIP
			local back0 = Flourish.flip(0.1)
			expect(back0).toBe(1)
			local _, tilt = Flourish.flip(F.shake / 2)
			expect(tilt ~= 0).toBe(true)
			local gone = Flourish.flip(F.shake + F.turn + 0.01)
			expect(gone).toBe(0)
			local _, _, scale, done = Flourish.flip(F.shake + F.turn + F.pop + 0.01)
			expect(math.abs(scale - 1) < 1e-9).toBe(true)
			expect(done).toBe(true)
		end)
	end)

	describe("Flourish.twinkle", function()
		it("runs a wave round the rim between its low and high", function()
			local T2 = Flourish.TWINKLE
			local n = 24
			local best, bestAt = -1, 0
			for j = 1, n do
				local v = Flourish.twinkle(j, n, 0)
				expect(v >= T2.low - 1e-9 and v <= T2.high + 1e-9).toBe(true)
				if v > best then
					best, bestAt = v, j
				end
			end
			expect(bestAt).toBe(1)
			-- a quarter turn later the brightest bulb is a quarter way round
			local best2, bestAt2 = -1, 0
			for j = 1, n do
				local v = Flourish.twinkle(j, n, T2.period / 4)
				if v > best2 then
					best2, bestAt2 = v, j
				end
			end
			expect(bestAt2).toBe(1 + n / 4)
		end)
	end)
end
