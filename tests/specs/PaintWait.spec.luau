-- Holding things on your bench back until their paint is in: the block
-- there when you join waits up to its own deadline, however the sway
-- stands, while the next block after a split waits only as long as it can
-- still land before the hammer swings; a new hammer goes on once it is the
-- final one and painted, or at its deadline whatever.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local PaintWait = T.requireSrc("shared/Logic/PaintWait")

	describe("PaintWait", function()
		it("lets the next block wait only until it can still land before the swing", function()
			-- swinging in 2 s, a 0.5 s fall: it must go by 1.5 s from now
			expect(PaintWait.latestDrop(10, 0, 2, 0.5)).toBe(11.5)
		end)

		it("lets the block there when you join wait until its own deadline", function()
			-- the sway has long started when you join: the swing gives it no time
			expect(PaintWait.latestDrop(10, 20, -30, 0.5)).toBe(20)
			expect(PaintWait.latestDrop(10, 20, -30, 0.5) > 10).toBe(true)
		end)

		it("puts a painted final hammer on at once", function()
			expect(PaintWait.hammerGoes(true, true, 10, 20)).toBe(true)
		end)

		it("keeps an unpainted hammer back until its deadline", function()
			expect(PaintWait.hammerGoes(true, false, 10, 20)).toBe(false)
			expect(PaintWait.hammerGoes(true, false, 20, 20)).toBe(true)
		end)

		it("keeps a stand-in hammer back until its deadline, painted or not", function()
			expect(PaintWait.hammerGoes(false, true, 10, 20)).toBe(false)
			expect(PaintWait.hammerGoes(false, true, 21, 20)).toBe(true)
		end)

		-- a material's paint, as the client sees it at join and after
		local function paint(over: { [string]: boolean }?)
			local p = {
				fetched = true, -- its images are in
				look = true, -- its SurfaceAppearance has replicated
				loaded = true, -- the place has finished replicating
				meshes = true, -- the slab meshes are here
				meshesFailed = false, -- the server couldn't load them
				warmed = true, -- worn on a drawn speck long enough
			}
			for k, v in over or {} do
				(p :: any)[k] = v
			end
			return p
		end

		it("counts paint in once its images are in and it has been drawn", function()
			expect(PaintWait.paintIn(paint())).toBe(true)
			expect(PaintWait.paintIn(paint({ fetched = false }))).toBe(false)
			expect(PaintWait.paintIn(paint({ warmed = false }))).toBe(false)
		end)

		it("waits for a look still replicating at join, not just its images", function()
			-- the bug: a look not here yet counted as "nothing to wear"
			expect(PaintWait.paintIn(paint({ look = false, loaded = false }))).toBe(false)
			-- once the place has loaded, a missing look is never coming
			expect(PaintWait.paintIn(paint({ look = false, loaded = true }))).toBe(true)
		end)

		it("waits for the slab meshes the server is still loading", function()
			expect(PaintWait.paintIn(paint({ meshes = false }))).toBe(false)
			-- unless the server couldn't load them: nothing to wear then
			expect(PaintWait.paintIn(paint({ meshes = false, meshesFailed = true }))).toBe(true)
		end)

		it("shows your block once the server's block wears its paint", function()
			-- the server still dresses the block as the bench's idle material,
			-- or in its part-built look while the meshes load
			expect(PaintWait.benchShows(true, "oak", "ruby", true)).toBe(false)
			expect(PaintWait.benchShows(true, nil, "ruby", true)).toBe(false)
			expect(PaintWait.benchShows(true, "ruby", "ruby", true)).toBe(true)
			-- endless levels wear their base's look
			expect(PaintWait.benchShows(true, "ruby", "ruby+3", true)).toBe(true)
			-- no paint in: not yet, whatever it wears
			expect(PaintWait.benchShows(false, "ruby", "ruby", true)).toBe(false)
			-- no skin coming (no meshes, no look): the paint check is all
			expect(PaintWait.benchShows(true, nil, "ruby", false)).toBe(true)
		end)
	end)
end
