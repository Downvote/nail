-- The loading screen at join: the bar is the weighted share of its parts,
-- the line names the first part still loading, the bar never runs back,
-- and a model folder counts as in once all its pieces are (or it failed).
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Loading = T.requireSrc("shared/Logic/Loading")

	describe("Loading", function()
		it("gives the stages' weights a total of one", function()
			local sum = 0
			for _, stage in Loading.STAGES do
				expect(stage.weight > 0).toBe(true)
				sum += stage.weight
			end
			expect(sum).toBeNear(1, 1e-9)
		end)

		it("starts at nothing and ends at all", function()
			expect(Loading.progress({})).toBe(0)
			local all = {}
			for _, stage in Loading.STAGES do
				all[stage.key] = 1
			end
			expect(Loading.progress(all)).toBeNear(1, 1e-9)
			expect(Loading.finished(all)).toBe(true)
			expect(Loading.status(all)).toBe(Loading.READY)
		end)

		it("weights each stage by its share", function()
			local first = Loading.STAGES[1]
			expect(Loading.progress({ [first.key] = 1 })).toBeNear(first.weight, 1e-9)
			expect(Loading.progress({ [first.key] = 0.5 })).toBeNear(first.weight / 2, 1e-9)
		end)

		it("ignores bad numbers", function()
			local first = Loading.STAGES[1]
			expect(Loading.progress({ [first.key] = 0 / 0 })).toBe(0)
			expect(Loading.progress({ [first.key] = 5 })).toBeNear(first.weight, 1e-9)
			expect(Loading.progress({ [first.key] = -2 })).toBe(0)
		end)

		it("names the first stage still loading", function()
			local a, b = Loading.STAGES[1], Loading.STAGES[2]
			expect(Loading.status({})).toBe(a.label)
			expect(Loading.status({ [a.key] = 1 })).toBe(b.label)
			-- a later stage done first doesn't skip an earlier one
			expect(Loading.status({ [b.key] = 1 })).toBe(a.label)
			expect(Loading.finished({ [a.key] = 1 })).toBe(false)
		end)

		it("runs the bar toward its target, no faster than its speed", function()
			expect(Loading.bar(0, 1, 0.1)).toBeNear(Loading.BAR_SPEED * 0.1, 1e-9)
			expect(Loading.bar(0, 0.05, 1)).toBeNear(0.05, 1e-9)
			expect(Loading.bar(0.2, 0.3, 0)).toBeNear(0.2, 1e-9)
		end)

		it("never runs the bar back", function()
			expect(Loading.bar(0.6, 0.4, 0.5)).toBeNear(0.6, 1e-9)
			expect(Loading.bar(0.6, 0 / 0, 0.5)).toBeNear(0.6, 1e-9)
			expect(Loading.bar(0.6, 0.9, -1)).toBeNear(0.6, 1e-9)
		end)

		it("waits for every piece of a model folder", function()
			expect(Loading.folderIn(10, 3, false)).toBe(false)
			expect(Loading.folderIn(10, 10, false)).toBe(true)
			expect(Loading.folderIn(10, 12, false)).toBe(true)
		end)

		it("counts a failed load as done", function()
			expect(Loading.folderIn(10, 0, true)).toBe(true)
			expect(Loading.folderIn(nil, 0, true)).toBe(true)
		end)

		it("takes a folder with no count once it has something in it", function()
			expect(Loading.folderIn(nil, 0, false)).toBe(false)
			expect(Loading.folderIn(nil, 1, false)).toBe(true)
		end)

		it("shares out a list, nothing to wait for being done", function()
			expect(Loading.share(0, 0)).toBe(1)
			expect(Loading.share(1, 4)).toBeNear(0.25, 1e-9)
			expect(Loading.share(9, 4)).toBe(1)
		end)

		it("shows 100% only at the very end", function()
			expect(Loading.percent(0)).toBe(0)
			expect(Loading.percent(0.5)).toBe(50)
			expect(Loading.percent(0.9999)).toBe(99)
			expect(Loading.percent(1)).toBe(100)
		end)

		it("gives up after a while however far it is", function()
			expect(Loading.GIVE_UP > 10).toBe(true)
			expect(Loading.GIVE_UP <= 60).toBe(true)
		end)
	end)
end
