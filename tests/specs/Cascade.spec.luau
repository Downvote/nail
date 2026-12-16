-- A menu page fills in a row at a time from the top, left to right along
-- a row, and the whole cascade ends by its cap however many blocks there
-- are; the eased progress starts quick and settles at one.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Cascade = T.requireSrc("shared/Logic/Cascade")

	local function box(x: number, y: number, w: number?, h: number?)
		return { x0 = x, y0 = y, x1 = x + (w or 100), y1 = y + (h or 80) }
	end

	-- a grid of `cols` x `rows` cards, given in a scrambled order
	local function grid(cols: number, rows: number)
		local boxes = {}
		for r = rows - 1, 0, -1 do
			for c = 0, cols - 1 do
				table.insert(boxes, box(c * 120, r * 100))
			end
		end
		return boxes
	end

	describe("Cascade", function()
		it("orders a page in reading order", function()
			local boxes = { box(300, 0), box(0, 200), box(0, 0), box(150, 200) }
			local rows, cols = Cascade.order(boxes)
			expect(rows[3]).toBe(0)
			expect(cols[3]).toBe(0)
			expect(rows[1]).toBe(0)
			expect(cols[1]).toBe(1)
			expect(rows[2]).toBe(1)
			expect(cols[2]).toBe(0)
			expect(rows[4]).toBe(1)
			expect(cols[4]).toBe(1)
		end)

		it("puts blocks whose tops nearly line up in one row", function()
			-- a title a few pixels lower than the icon beside it
			local boxes = { box(0, 0, 40, 40), box(60, 6, 300, 30), box(0, 300, 400, 40) }
			local rows, cols = Cascade.order(boxes)
			expect(rows[1]).toBe(0)
			expect(rows[2]).toBe(0)
			expect(cols[2]).toBe(1)
			expect(rows[3]).toBe(1)
		end)

		it("shows blocks drawn over one another together", function()
			-- a filter pill over its back, then the next pill along
			local boxes = { box(0, 0, 120, 40), box(1, 0, 118, 40), box(200, 0, 120, 40) }
			local delays = Cascade.delays(boxes)
			expect(delays[1]).toBe(delays[2])
			expect(delays[3]).toBeGreaterThan(delays[1])
		end)

		it("starts at the top left and sweeps down and along as a wave", function()
			local boxes = grid(4, 3)
			local delays = Cascade.delays(boxes)
			local rows, cols = Cascade.order(boxes)
			local first = math.huge
			for i, d in delays do
				first = math.min(first, d)
				for j, e in delays do
					-- later along the same row, or lower in the same column
					local after = (rows[i] == rows[j] and cols[j] > cols[i])
						or (cols[i] == cols[j] and rows[j] > rows[i])
					if after then
						expect(e > d).toBe(true)
					end
				end
			end
			expect(first).toBe(0)
		end)

		it("ends by its cap however many blocks there are", function()
			for _, size in { 1, 4, 12, 40 } do
				local delays = Cascade.delays(grid(size, size))
				local last = 0
				for _, d in delays do
					last = math.max(last, d)
				end
				expect(last <= Cascade.MAX_DELAY + 1e-9).toBe(true)
			end
			-- and a big page really uses the time it has
			local big = Cascade.delays(grid(10, 10))
			local last = 0
			for _, d in big do
				last = math.max(last, d)
			end
			expect(last).toBeNear(Cascade.MAX_DELAY, 1e-9)
		end)

		it("keeps a small page's own steps", function()
			local delays = Cascade.delays({ box(0, 0), box(200, 0), box(0, 300) })
			expect(delays[1]).toBeNear(0, 1e-9)
			expect(delays[2]).toBeNear(Cascade.COL_STEP, 1e-9)
			expect(delays[3]).toBeNear(Cascade.ROW_STEP, 1e-9)
		end)

		it("takes no blocks", function()
			expect(#Cascade.delays({})).toBe(0)
		end)

		it("eases from nothing to all, quick at first", function()
			expect(Cascade.progress(0.1, 0.2, 0.4)).toBe(0)
			expect(Cascade.progress(0.2, 0.2, 0.4)).toBe(0)
			expect(Cascade.progress(0.6, 0.2, 0.4)).toBe(1)
			expect(Cascade.progress(5, 0.2, 0.4)).toBe(1)
			-- a quarter of the way in, well over a quarter shown
			expect(Cascade.progress(0.3, 0.2, 0.4)).toBeGreaterThan(0.5)
			local before = 0
			for i = 0, 20 do
				local p = Cascade.progress(i * 0.03, 0, 0.6)
				expect(p >= before).toBe(true)
				before = p
			end
			expect(Cascade.progress(1, 0, 0)).toBe(1)
		end)
	end)
end
