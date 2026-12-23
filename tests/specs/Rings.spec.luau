--!nonstrict
-- Growth Rings (Logic/Rings): the endless tree, its points, layouts and
-- inlays, what it all does, and the three knots at the bench (Logic/Run).
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Rings = T.requireSrc("shared/Logic/Rings")
	local Run = T.requireSrc("shared/Logic/Run")
	local Stats = T.requireSrc("shared/Logic/Stats")
	local Materials = T.requireSrc("shared/Logic/Materials")
	local SET = Config.RINGS

	-- the commonest material at least `decades` rare
	local function rare(decades)
		for _, m in Config.MATERIALS do
			if m.decades >= decades and not m.boss then
				return m
			end
		end
		error("none")
	end
	local function ofFamily(family)
		for _, m in Config.MATERIALS do
			if m.family == family and not m.boss then
				return m
			end
		end
		error("none")
	end
	local function profile(decades, stash)
		return {
			broken = { [rare(decades).id] = 1 },
			materials = stash or {},
			hammer = {},
			active = {},
			passes = {},
			upgrades = {},
			options = { quickSwap = true, autoSocket = true, theme = "" },
		}
	end
	-- the first slot of a ring with a node of this kind (and branch or knot)
	local function find(ring, kind, want)
		for slot = 1, Rings.around(ring) do
			local node = Rings.node(ring, slot)
			if node.kind == kind and (not want or node.branch == want or node.knot == want) then
				return slot
			end
		end
		return nil
	end
	-- buys the way out to a place, straight inward from it
	local function reachTo(p, ring, slot)
		local path = { { ring, slot } }
		while path[1][1] > 1 do
			for _, at in Rings.touching(path[1][1], path[1][2]) do
				if at[1] == path[1][1] - 1 then
					table.insert(path, 1, at)
					break
				end
			end
		end
		for _, at in path do
			if not Rings.has(Rings.current(p), at[1], at[2]) then
				expect(Rings.buy(p, at[1], at[2])).toBe(true)
			end
		end
	end

	describe("Growth Rings: the tree", function()
		it("has 7, 14, then 21 nodes a ring, for as many rings as you like", function()
			expect(Rings.around(1)).toBe(7)
			expect(Rings.around(2)).toBe(14)
			expect(Rings.around(3)).toBe(21)
			expect(Rings.around(1000)).toBe(21)
			expect(Rings.node(1000, 21).ring).toBe(1000)
		end)

		it("touches both ways, and every place reaches the pith", function()
			for ring = 1, 8 do
				for slot = 1, Rings.around(ring) do
					local inward = ring == 1
					for _, at in Rings.touching(ring, slot) do
						expect(Rings.exists(at[1], at[2])).toBe(true)
						inward = inward or at[1] == ring - 1
						local back = false
						for _, b in Rings.touching(at[1], at[2]) do
							back = back or (b[1] == ring and b[2] == slot)
						end
						expect(back).toBe(true)
					end
					expect(inward).toBe(true)
				end
			end
		end)

		it("has the three knots on every third ring, a version stronger each", function()
			for ring = 1, 30 do
				local seen, n = {}, 0
				for slot = 1, Rings.around(ring) do
					local node = Rings.node(ring, slot)
					if node.kind == "knot" then
						n += 1
						seen[node.knot] = true
						expect(node.version).toBe(ring / 3)
					end
				end
				expect(n).toBe(if ring % 3 == 0 then 3 else 0)
				if n > 0 then
					expect(seen.follow and seen.glass and seen.slabs).toBe(true)
				end
			end
		end)

		it("has inlays from the second ring on, in every branch", function()
			expect(find(1, "inlay")).toBe(nil)
			for branch = 1, 7 do
				local n = 0
				for ring = 2, 4 do
					n += if find(ring, "inlay", branch) then 1 else 0
				end
				expect(n).toBeGreaterThan(0)
			end
		end)

		it("reads ids, and nothing that isn't one", function()
			local ring, slot = Rings.parse("3.21")
			expect(ring).toBe(3)
			expect(slot).toBe(21)
			for _, bad in { "3.22", "0.1", "1.0", "1.8", "x", "1.5.2", "-1.2", 5, {}, "99999999.1" } do
				expect(Rings.parse(bad)).toBe(nil)
			end
		end)
	end)

	describe("Growth Rings: points", function()
		it("gives one for each decade of the rarest material broken", function()
			expect(Rings.points({ broken = {} })).toBe(0)
			expect(Rings.points(profile(1))).toBe(1)
			expect(Rings.points(profile(9))).toBe(9)
			local top = Config.LOOP_TRACK[#Config.LOOP_TRACK]
			expect(Rings.points({ broken = { [top.id] = 1 } })).toBe(15)
		end)

		it("keeps giving them past what a number holds", function()
			local top = Config.LOOP_TRACK[#Config.LOOP_TRACK]
			expect(Rings.points({ broken = { [top.id .. "+1"] = 1 } })).toBe(30)
			expect(Rings.points({ broken = { [top.id .. "+40"] = 1 } })).toBe(615)
			expect(Rings.points({ broken = { [top.id .. "+5000"] = 1 } })).toBe(SET.points)
		end)

		it("never covers a whole ring in one trip round the track", function()
			expect(Rings.around(3)).toBeGreaterThan(Config.LOOP_DECADES)
		end)
	end)

	describe("Growth Rings: buying", function()
		it("starts at the pith and only grows from what is owned", function()
			local p = profile(9)
			expect(select(2, Rings.buy(p, 2, 1))).toBe("apart")
			expect(Rings.buy(p, 1, 1)).toBe(true)
			expect(select(2, Rings.buy(p, 1, 1))).toBe("owned")
			expect(Rings.buy(p, 2, 1)).toBe(true)
			expect(select(2, Rings.buy(p, 3, 12))).toBe("apart")
			expect(select(2, Rings.buy(p, 3, 99))).toBe("unknown")
			expect(Rings.left(p)).toBe(7)
		end)

		it("stops when the points run out", function()
			local p = profile(1)
			expect(Rings.buy(p, 1, 3)).toBe(true)
			expect(select(2, Rings.buy(p, 1, 4))).toBe("points")
		end)

		it("gives a node back unless others hang on it", function()
			local p = profile(9)
			Rings.buy(p, 1, 1)
			Rings.buy(p, 2, 1)
			expect(select(2, Rings.take(p, 1, 1))).toBe("holds")
			expect(Rings.take(p, 2, 1)).toBe(true)
			expect(Rings.take(p, 1, 1)).toBe(true)
			expect(Rings.left(p)).toBe(9)
			expect(#Rings.current(p).nodes).toBe(0)
		end)
	end)

	describe("Growth Rings: inlays", function()
		it("takes the material out of the stash and gives it back", function()
			local gem = ofFamily("gem").id
			local p = profile(9, { [gem] = 2 })
			local slot = find(2, "inlay")
			reachTo(p, 2, slot)
			expect(Rings.inlay(p, 2, slot, gem)).toBe(true)
			expect(p.materials[gem]).toBe(1)
			expect(select(2, Rings.inlay(p, 2, slot, gem))).toBe("same")
			expect(Rings.inlay(p, 2, slot, nil)).toBe(true)
			expect(p.materials[gem]).toBe(2)
			expect(Rings.inlay(p, 2, slot, gem)).toBe(true)
			expect(Rings.take(p, 2, slot)).toBe(true)
			expect(p.materials[gem]).toBe(2)
		end)

		it("refuses what the stash doesn't hold and nodes that aren't inlays", function()
			local p = profile(9)
			local slot = find(2, "inlay")
			reachTo(p, 2, slot)
			expect(select(2, Rings.inlay(p, 2, slot, ofFamily("gem").id))).toBe("short")
			expect(select(2, Rings.inlay(p, 2, slot, "nonsense"))).toBe("short")
			expect(select(2, Rings.inlay(p, 1, 1, ofFamily("gem").id))).toBe("unknown")
		end)

		it("counts toward the material's own family, more the rarer it is", function()
			local common, scarce = Config.MATERIALS[1], rare(14)
			expect(Rings.worth(scarce.id)).toBeGreaterThan(Rings.worth(common.id))
			expect(Rings.worth(scarce.id)).toBeNear(4, 0.05)
			local loop = Config.LOOP_TRACK[1].id .. "+1000"
			expect(Rings.worth(loop)).toBeGreaterThan(Rings.worth(scarce.id))
			expect(Rings.worth(loop)).toBeLessThan(20)
			local gem = ofFamily("gem").id
			local p = profile(9, { [gem] = 1 })
			local slot = find(2, "inlay", 1) or find(2, "inlay")
			reachTo(p, 2, slot)
			Rings.inlay(p, 2, slot, gem)
			local at = Rings.strengths(Rings.current(p))[Rings.branchOf("gem")]
			expect(at).toBeNear(Rings.worth(gem), 1e-9)
		end)
	end)

	describe("Growth Rings: layouts", function()
		it("keeps each one, sharing one stash", function()
			local gem = ofFamily("gem").id
			local p = profile(9, { [gem] = 1 })
			local slot = find(2, "inlay")
			reachTo(p, 2, slot)
			Rings.inlay(p, 2, slot, gem)
			expect(p.materials[gem]).toBe(nil)
			expect(Rings.switch(p, 2)).toBe(true)
			expect(p.materials[gem]).toBe(1)
			expect(Rings.left(p)).toBe(9)
			-- the same piece in the second layout
			reachTo(p, 2, slot)
			Rings.inlay(p, 2, slot, gem)
			expect(Rings.switch(p, 1)).toBe(true)
			expect(p.materials[gem]).toBe(nil)
			expect(Rings.current(p).inlays[Rings.id(2, slot)]).toBe(gem)
			expect(Rings.switch(p, 1)).toBe(false)
			expect(Rings.switch(p, 4)).toBe(false)
		end)

		it("leaves an inlay empty when its material is gone", function()
			local gem = ofFamily("gem").id
			local p = profile(9, { [gem] = 1 })
			local slot = find(2, "inlay")
			reachTo(p, 2, slot)
			Rings.inlay(p, 2, slot, gem)
			Rings.switch(p, 2)
			p.materials[gem] = nil -- (went into the hammer)
			Rings.switch(p, 1)
			expect(Rings.current(p).inlays[Rings.id(2, slot)]).toBe(nil)
			expect(p.materials[gem]).toBe(nil)
		end)

		it("clears for free, every inlay back in the stash", function()
			local gem = ofFamily("gem").id
			local p = profile(9, { [gem] = 1 })
			local slot = find(2, "inlay")
			reachTo(p, 2, slot)
			Rings.inlay(p, 2, slot, gem)
			expect(Rings.reset(p)).toBe(true)
			expect(p.materials[gem]).toBe(1)
			expect(Rings.left(p)).toBe(9)
			expect(Rings.reset(p)).toBe(false)
		end)

		it("never makes or loses a material, whatever is done", function()
			local ids = {}
			for i = 1, 6 do
				ids[i] = Config.MATERIALS[i * 7].id
			end
			local stash = {}
			for _, id in ids do
				stash[id] = 3
			end
			local p = profile(14, stash)
			local seed = 12345
			local function draw(n)
				seed = (seed * 1103515245 + 12345) % 2147483648
				return seed % n + 1
			end
			for _ = 1, 4000 do
				local ring = draw(4)
				local slot = draw(Rings.around(ring))
				local what = draw(12)
				if what <= 5 then
					Rings.buy(p, ring, slot)
				elseif what <= 7 then
					Rings.take(p, ring, slot)
				elseif what <= 10 then
					Rings.inlay(p, ring, slot, if draw(4) == 1 then nil else ids[draw(6)])
				elseif what == 11 then
					Rings.switch(p, draw(3))
				elseif draw(20) == 1 then
					Rings.reset(p)
				end
			end
			for _, id in ids do
				local n = p.materials[id] or 0
				for _, inlaid in Rings.current(p).inlays do
					n += if inlaid == id then 1 else 0
				end
				expect(n).toBe(3)
			end
			for _, layout in p.rings.layouts do
				expect(Rings.spent(layout) <= 14).toBe(true)
			end
		end)
	end)

	describe("Growth Rings: what it does", function()
		it("has no luck in it", function()
			for _, branch in SET.branches do
				expect(branch.effect ~= "luck").toBe(true)
			end
			local p = profile(14)
			local before = Stats.forProfile(p, 0)
			local n = 0
			for ring = 1, 3 do
				for slot = 1, Rings.around(ring) do
					n += if Rings.buy(p, ring, slot) then 1 else 0
				end
			end
			expect(n).toBe(14)
			local after = Stats.forProfile(p, 0)
			expect(after.luck).toBe(before.luck)
			expect(after.strike).toBe(before.strike)
			expect(after.window).toBe(before.window)
		end)

		it("levels off: a share never passes its most", function()
			for i, branch in SET.branches do
				local last = Rings.effectAt(i, 0)
				expect(last).toBe(if branch.share then 0 else 1)
				for _, s in { 1, 5, 20, 100, 6000 } do
					local x = Rings.effectAt(i, s)
					expect(x).toBeGreaterThan(last)
					last = x
				end
				if branch.share then
					expect(last).toBeLessThan(branch.share)
				else
					expect(last).toBeLessThan(7)
				end
			end
		end)

		it("reaches the bench's stats", function()
			local p = profile(9)
			local before = Stats.forProfile(p, 0)
			for slot = 1, 7 do
				Rings.buy(p, 1, slot)
			end
			local s = Stats.forProfile(p, 0)
			expect(s.comboMult).toBeGreaterThan(1)
			expect(s.comboKeep).toBeGreaterThan(0)
			expect(s.bendMult).toBeLessThan(1)
			expect(s.autoCapMult).toBeGreaterThan(1)
			expect(s.doubleFind).toBeGreaterThan(before.doubleFind)
			expect(Stats.perks(p).coins).toBeGreaterThan(1)
			expect(s.pityLimit <= before.pityLimit).toBe(true)
			expect(s.follow).toBe(nil)
			expect(s.pityStep).toBe(nil)
		end)

		it("turns a knot on when it is bought and off by hand", function()
			local p = profile(14)
			reachTo(p, 3, find(3, "knot", "glass"))
			expect(Rings.current(p).knots.glass).toBe(true)
			expect(Stats.forProfile(p, 0).glass).toBe(2)
			expect(Rings.setKnot(p, "glass", false)).toBe(true)
			expect(Stats.forProfile(p, 0).glass).toBe(nil)
			expect(select(2, Rings.setKnot(p, "glass", false))).toBe("same")
			expect(select(2, Rings.setKnot(p, "slabs", true))).toBe("unowned")
			expect(select(2, Rings.setKnot(p, "nonsense", true))).toBe("unowned")
			Rings.take(p, 3, find(3, "knot", "glass"))
			expect(Rings.current(p).knots.glass).toBe(nil)
		end)

		it("counts the strongest version of a knot", function()
			for _, knot in SET.knots do
				expect(Rings.knotValue(knot.id, 1)).toBe(knot.value)
				expect(Rings.knotValue(knot.id, 2)).toBeNear(
					math.min(knot.most, knot.value + knot.grow),
					1e-9
				)
				expect(Rings.knotValue(knot.id, 500)).toBe(knot.most)
				local does, costs = Rings.knotText(knot.id, 3)
				expect(#does > 0 and #costs > 0).toBe(true)
			end
		end)
	end)

	describe("Growth Rings: saves", function()
		it("keeps a good one as it is", function()
			local gem = ofFamily("gem").id
			local p = profile(9, { [gem] = 1 })
			local slot = find(2, "inlay")
			reachTo(p, 2, slot)
			Rings.inlay(p, 2, slot, gem)
			Rings.switch(p, 3)
			reachTo(p, 3, find(3, "knot", "follow"))
			local clean, back = Rings.clean(p.rings, 9)
			expect(#back).toBe(0)
			expect(clean.at).toBe(3)
			for i, layout in clean.layouts do
				expect(table.concat(layout.nodes, ",")).toBe(
					table.concat(p.rings.layouts[i].nodes, ",")
				)
			end
			expect(clean.layouts[1].inlays[Rings.id(2, slot)]).toBe(gem)
			expect(clean.layouts[3].knots.follow).toBe(true)
		end)

		it("drops loose nodes, what is over the points and bad data", function()
			local gem = ofFamily("gem").id
			local slot = find(2, "inlay")
			local clean, back = Rings.clean({
				at = 1,
				layouts = {
					{
						-- nothing in ring 1 to hold ring 2
						nodes = { 0, bit32.lshift(1, slot - 1) },
						inlays = { [Rings.id(2, slot)] = gem, ["9.9"] = gem, [4] = gem },
						knots = { glass = true },
					},
					{ nodes = { 127, 16383, 2097151 }, inlays = "x" },
					{ nodes = { -1, 0 / 0, "7" }, inlays = {}, knots = 3 },
				},
			}, 10)
			expect(Rings.spent(clean.layouts[1])).toBe(0)
			expect(#back).toBe(3) -- it was out of the stash: it goes back
			expect(next(clean.layouts[1].knots)).toBe(nil)
			expect(Rings.spent(clean.layouts[2])).toBe(10)
			expect(Rings.spent(clean.layouts[3])).toBe(0)
			for _, bad in { "x", 5, { at = 9, layouts = 3 }, {} } do
				expect(Rings.clean(bad, 10).at).toBe(1)
			end
			expect(Rings.clean(nil, 10).at).toBe(1)
		end)
	end)

	-----------------------------------------------------------------------
	-- At the bench
	-----------------------------------------------------------------------
	local function stats(over)
		local s = {
			strike = 10,
			window = 1,
			luck = 4,
			rank = 1000,
			handleRank = 1000,
			comboGain = 0,
			doubleFind = 0,
			socket = 1000,
			pityLimit = 40,
			oneBlow = true,
			quickSwap = true,
		}
		for k, v in over or {} do
			s[k] = v
		end
		return s
	end
	-- a strike right over the head, or `off` sway units to the side
	local function centre(state)
		return Run.nextCentre(state, state.swayStart)
	end
	local function hitOff(state, s)
		local _, good, contact = Run.windows(s, Run.nail(state))
		local want = Run.headOffset(state.depth, state.bend) + (good + contact) / 2
		local phase = math.acos(-want) / (2 * math.pi)
		return state.swayStart + phase * state.swayPeriod
	end

	describe("Knots: Follow-Through", function()
		it("puts the leftover force in the next nail, which comes at once", function()
			local s = stats({ follow = 0.5 })
			local state = Run.new(0, s, 7)
			state.material = Config.MATERIALS[1].id
			state.comboFill = 1
			local t = centre(state)
			local out = Run.strike(state, t, s)
			expect(out.quality).toBe("Perfect")
			expect(out.nailCompleted).toBe(true)
			expect(out.quick).toBe(true)
			expect(out.carried).toBe(state.depth)
			expect(state.depth).toBeGreaterThan(0)
			expect(state.depth <= SET.followMost).toBe(true)
			expect(state.swayStart).toBeNear(t + Config.QUICK_SWAP, 1e-9)
		end)

		it("leaves nothing from a blow with none to spare", function()
			local s = stats({ follow = 6 })
			local state = Run.new(0, s, 7)
			state.material = Config.MATERIALS[1].id
			local out = Run.strike(state, centre(state), s)
			expect(out.nailCompleted).toBe(true)
			-- (with no combo a common slab takes the blow and no more)
			expect(out.carried).toBeNear(0, 1e-6)
		end)

		it("goes into the other slab after a swap", function()
			local s = stats({ follow = 1, slabs = 2, pityStep = 0.5 })
			local state = Run.new(0, s, 7)
			state.material = Config.MATERIALS[1].id
			state.comboFill = 1
			Run.strike(state, centre(state), s)
			local before, first = state.depth, state.material
			expect(before).toBeGreaterThan(0)
			expect(Run.swap(state, s, state.swayStart)).toBe(true)
			expect(state.depth).toBeGreaterThan(0)
			expect(Run.swap(state, s, state.swayStart)).toBe(true)
			expect(state.material).toBe(first)
			expect(state.depth).toBeNear(before, 1e-9)
		end)

		it("leaves nothing from a hit that didn't finish one", function()
			local s = stats({ follow = 1, strike = 0.001, rank = 1 })
			local state = Run.new(0, s, 7)
			state.material = rare(6).id
			local out = Run.strike(state, centre(state), s)
			expect(out.nailCompleted).toBe(false)
			expect(out.carried).toBe(nil)
		end)

		it("switches AUTO off", function()
			local state = Run.new(0, stats(), 7)
			state.material = Config.MATERIALS[1].id
			expect(Run.canAuto(state, stats())).toBe(true)
			expect(Run.canAuto(state, stats({ follow = 0.5 }))).toBe(false)
		end)
	end)

	describe("Knots: Glass Nail", function()
		it("drives Perfects deeper and snaps on one off-center hit", function()
			local s = stats({ strike = 1, rank = 1 })
			local g = stats({ strike = 1, rank = 1, glass = 2 })
			local a, b = Run.new(0, s, 7), Run.new(0, g, 7)
			a.material, b.material = rare(3).id, rare(3).id
			local da = Run.strike(a, centre(a), s).depthGained
			local db = Run.strike(b, centre(b), g).depthGained
			expect(da).toBeGreaterThan(0)
			expect(db).toBeNear(da * 2, 1e-9)
			a, b = Run.new(0, s, 7), Run.new(0, g, 7)
			local oa = Run.strike(a, hitOff(a, s), s)
			local ob = Run.strike(b, hitOff(b, g), g)
			expect(oa.quality).toBe("Off")
			expect(oa.snapped).toBe(false)
			expect(ob.quality).toBe("Off")
			expect(ob.snapped).toBe(true)
			expect(Run.offSnap(s)).toBe(Config.OFF_SNAP)
		end)
	end)

	describe("Knots: Two Slabs", function()
		local s = stats({ slabs = 2, pityStep = 0.5 })

		it("offers a second slab each nail, never rarer than the socket", function()
			local state = Run.new(0, s, 7)
			local better, n = 0, 0
			for _ = 1, 400 do
				if state.other then
					local m = Materials.get(state.other)
					expect(m.chance <= 1000).toBe(true)
					n += 1
					better += if m.chance > Materials.get(state.material).chance then 1 else 0
				end
				expect(#state.others).toBe(#state.upcoming)
				Run.driveNow(state, state.swayStart, s)
			end
			expect(n > 390).toBe(true)
			-- (twice the luck: rarer than the first about two times in three)
			expect(better / n).toBeGreaterThan(0.5)
		end)

		it("swaps until the first hit, and back", function()
			local state = Run.new(0, s, 7)
			Run.driveNow(state, state.swayStart, s)
			local first, other = state.material, state.other
			local level = state.level
			local t = state.swayStart + 0.5
			expect(Run.swap(state, s, t)).toBe(true)
			expect(state.material).toBe(other)
			expect(state.other).toBe(first)
			expect(state.level).toBe(level)
			expect(state.swayStart).toBeNear(t + Config.QUICK_SWAP, 1e-9)
			expect(Run.swap(state, s, t)).toBe(true)
			expect(state.material).toBe(first)
			state.material = rare(5).id -- (one hit won't finish it)
			Run.strike(state, centre(state), s)
			expect(Run.swap(state, s, state.swayStart + 9)).toBe(false)
		end)

		it("is the same for the server and the prediction", function()
			local a, b = Run.new(0, s, 99), Run.new(0, s, 99)
			for i = 1, 60 do
				if i % 3 == 0 then
					Run.swap(a, s, a.swayStart)
					Run.swap(b, s, b.swayStart)
				end
				Run.driveNow(a, a.swayStart, s)
				b = Run.clone(b)
				Run.driveNow(b, b.swayStart, s)
				expect(a.material).toBe(b.material)
				expect(a.other).toBe(b.other)
			end
		end)

		it("finds nothing past the socket more often", function()
			local function past(st)
				local state = Run.new(0, st, 4242)
				local n = 0
				for _ = 1, 3000 do
					-- the rarer of the two each time
					local other = state.other and Materials.get(state.other)
					if other and other.chance > Materials.get(state.material).chance then
						Run.swap(state, st, state.swayStart)
					end
					n += if Materials.get(state.material).chance > 1000 then 1 else 0
					Run.driveNow(state, state.swayStart, st)
				end
				return n
			end
			local none = { pityLimit = 1e9 }
			local plain = past(stats(none))
			local two = past(stats({ pityLimit = 1e9, slabs = 2, pityStep = 0.5 }))
			expect(plain).toBeGreaterThan(0)
			expect(two).toBe(plain)
		end)

		it("makes pity take twice as long", function()
			local function owed(st)
				local state = Run.new(0, st, 5)
				local n = 0
				while Materials.get(state.material).chance <= 1000 do
					Run.driveNow(state, state.swayStart, st)
					n += 1
				end
				return n
			end
			local low = { luck = 1, pityLimit = 21 }
			expect(owed(stats(low))).toBe(20)
			low.slabs, low.pityStep = 2, 0.5
			expect(owed(stats(low))).toBe(40)
		end)

		it("goes away when the knot is switched off", function()
			local state = Run.new(0, s, 7)
			Run.driveNow(state, state.swayStart, s)
			expect(state.other ~= nil).toBe(true)
			Run.equip(state, stats(), 5)
			expect(state.other).toBe(nil)
			expect(state.others).toBe(nil)
		end)

		it("works past what a number holds", function()
			local top = Config.LOOP_TRACK[#Config.LOOP_TRACK].id
			local socket = Config.MATERIAL_BY_ID[top .. "+40"]
			local far = stats({
				slabs = 2,
				socket = math.huge,
				socketDecades = socket.decades,
				luck = math.huge,
				luckDecades = socket.decades - 3,
				strike = math.huge,
				strikeDecades = 300,
				rank = math.huge,
				rankDecades = socket.decades,
				handleRank = math.huge,
				handleDecades = socket.decades,
			})
			local state = Run.new(0, far, 3)
			for _ = 1, 200 do
				if state.other then
					local d = Materials.get(state.other).decades
					expect(d <= socket.decades + 1e-6).toBe(true)
					expect(d >= socket.decades - 3 - 0.1).toBe(true)
				end
				Run.driveNow(state, state.swayStart, far)
			end
		end)
	end)

	describe("Words", function()
		it("says what a branch gives, and nothing with nothing in it", function()
			for i = 1, #Config.RINGS.branches do
				expect(Rings.effectText(i, 0)).toBe("0%")
				expect(Rings.effectText(i, 3) ~= "0%").toBe(true)
			end
			expect(string.sub(Rings.effectText(1, 1), 1, 1)).toBe("+")
			expect(string.sub(Rings.effectText(2, 1), 1, 1)).toBe("-")
		end)

		it("says what more strength adds, less the more there is", function()
			local function size(text: string): number
				return tonumber(string.match(text, "[%d%.]+")) :: number
			end
			for i = 1, #Config.RINGS.branches do
				local first, later = Rings.gainText(i, 0, 4), Rings.gainText(i, 30, 4)
				expect(size(first)).toBeGreaterThan(size(later))
				local sign = string.sub(first, 1, 1)
				expect(sign == "+" or sign == "-").toBe(true)
			end
			-- from nothing it is the whole effect
			expect(Rings.gainText(1, 0, 4)).toBe(Rings.effectText(1, 4))
		end)
	end)

	describe("Branches at the bench", function()
		it("fills the combo faster and keeps part of it after a miss", function()
			local s = stats({ comboMult = 1.5, comboKeep = 0.4, strike = 0.01, rank = 1 })
			local state = Run.new(0, s, 7)
			state.material = rare(5).id
			Run.strike(state, centre(state), s)
			expect(state.comboFill).toBeNear(Config.COMBO_GAIN.Perfect * 1.5, 1e-9)
			state.comboCount = 10
			local fill = state.comboFill
			local out = Run.strike(state, state.swayStart + state.swayPeriod * 3, s)
			expect(out.quality).toBe("Miss")
			expect(state.comboFill).toBeNear(fill * 0.4, 1e-9)
			expect(state.comboCount).toBe(4)
		end)

		it("bends a nail less", function()
			local a, b = stats({ rank = 1 }), stats({ rank = 1, bendMult = 0.6 })
			local x, y = Run.new(0, a, 7), Run.new(0, b, 7)
			local bx = Run.strike(x, hitOff(x, a), a).bendDelta
			local by = Run.strike(y, hitOff(y, b), b).bendDelta
			expect(by).toBeNear(bx * 0.6, 1e-9)
		end)
	end)
end
