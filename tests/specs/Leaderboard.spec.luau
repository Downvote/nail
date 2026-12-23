-- The Stats page's leaderboards: what each board ranks by, and the one
-- whole number a score is stored as.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Build = T.requireSrc("shared/Logic/Build")
	local Leaderboard = T.requireSrc("shared/Logic/Leaderboard")

	-- the commonest and the rarest materials in the catalogue
	local sorted = table.clone(Config.MATERIALS)
	table.sort(sorted, function(a, b)
		return a.chance < b.chance
	end)
	local common, rare = sorted[1], sorted[#sorted]
	local middle = sorted[math.floor(#sorted / 2)]

	local function profile(broken: { [string]: number }, hammer: any?): any
		return { broken = broken, hammer = hammer or {}, bestHammer = nil }
	end

	describe("the boards", function()
		it("are Slabs Broken, Best Material and Best Hammer, in that order", function()
			expect(#Leaderboard.BOARDS).toBe(3)
			expect(Leaderboard.BOARDS[1].label).toBe("Slabs Broken")
			expect(Leaderboard.BOARDS[2].label).toBe("Best Material")
			expect(Leaderboard.BOARDS[3].label).toBe("Best Hammer")
			for _, board in Leaderboard.BOARDS do
				expect(Leaderboard.isBoard(board.id)).toBeTruthy()
			end
			expect(Leaderboard.isBoard("coins")).toBeFalsy()
		end)

		it(
			"fit every material's place in a score, sharing past 1,023 with far commoner ones",
			function()
				-- every material has a place, three at most share one, and
				-- the first 1,239 keep the places they always had
				local byPlace: { [number]: { any } } = {}
				for i, material in Config.MATERIALS do
					local place = Leaderboard.encodeMaterial(material.id) % 1024
					expect(place > 0 and place < 1024).toBeTruthy()
					if i < 1024 then
						expect(place).toBe(i)
					elseif i <= 1239 then
						expect(place).toBe(i - 1023)
					end
					local list = byPlace[place] or {}
					table.insert(list, material)
					byPlace[place] = list
				end
				local threes = 0
				for _, list in byPlace do
					expect(#list <= 3).toBeTruthy()
					if #list == 3 then
						threes += 1
					end
					-- every pair at least ten thousand times apart (the
					-- first 1,239's pairs: a hundred thousand)
					for x = 1, #list do
						for y = x + 1, #list do
							local a, b = list[x].chance, list[y].chance
							expect(math.max(a, b) / math.min(a, b) >= Leaderboard.SHARE).toBeTruthy()
						end
					end
				end
				-- the materials past 1 in 100 trillion needed third seats
				-- (request: "Make more materials to 1 in 1 quadrillion")
				expect(threes > 0).toBeTruthy()
			end
		)
	end)

	describe("slabs broken", function()
		it("adds up every material's breaks and ignores junk", function()
			expect(Leaderboard.slabs(profile({}))).toBe(0)
			local p = profile({ [common.id] = 12, [rare.id] = 3, bad = -4, nan = 0 / 0 })
			expect(Leaderboard.slabs(p)).toBe(15)
			expect(Leaderboard.score(p, "slabs")).toBe(15)
		end)
	end)

	describe("best material", function()
		it("is the rarest material broken", function()
			expect(Leaderboard.bestMaterial(profile({}))).toBe(nil)
			local p = profile({ [common.id] = 40, [middle.id] = 1 })
			expect(Leaderboard.bestMaterial(p)).toBe(middle.id)
			p.broken[rare.id] = 1
			expect(Leaderboard.bestMaterial(p)).toBe(rare.id)
		end)

		it("ignores materials broken no times and unknown ids", function()
			local p = profile({ [rare.id] = 0, [common.id] = 2, nothing = 9 })
			expect(Leaderboard.bestMaterial(p)).toBe(common.id)
		end)

		it("round-trips every material through its score", function()
			for _, material in Config.MATERIALS do
				local value = Leaderboard.encodeMaterial(material.id)
				local id, chance = Leaderboard.decodeMaterial(value)
				expect(id).toBe(material.id)
				expect(chance).toBe(material.chance)
			end
		end)

		it("ranks a rarer material higher", function()
			for i = 2, #sorted do
				local a, b = sorted[i - 1], sorted[i]
				if b.chance > a.chance then
					expect(Leaderboard.encodeMaterial(b.id)).toBeGreaterThan(
						Leaderboard.encodeMaterial(a.id)
					)
				end
			end
		end)

		it("still scores the commonest material and none at all is 0", function()
			expect(Leaderboard.encodeMaterial(common.id)).toBeGreaterThan(0)
			expect(Leaderboard.encodeMaterial(nil)).toBe(0)
			expect(Leaderboard.encodeMaterial("nothing")).toBe(0)
		end)

		it("shows only the rarity when the score names another material", function()
			-- a score whose level is the rare material's but whose place
			-- holds the common one (the catalogue moved under it)
			local index = 0
			for i, material in Config.MATERIALS do
				if material.id == common.id then
					index = i
				end
			end
			local value = (Leaderboard.level(rare.chance) + 1) * 1024 + index
			local id, chance = Leaderboard.decodeMaterial(value)
			expect(id).toBe(nil)
			expect(chance / rare.chance).toBeNear(1, 0.001)
		end)
	end)

	describe("best hammer", function()
		it("round-trips hammers of the rarest materials through their scores", function()
			local top = {}
			for i = #sorted, math.max(1, #sorted - 59), -1 do
				table.insert(top, sorted[i].id)
			end
			for k = 1, #top - 2 do
				local parts =
					{ head = top[k], handle = top[k + 1], socket = top[(k * 7) % #top + 1] }
				local back, chance = Leaderboard.decodeHammer(Leaderboard.encodeHammer(parts))
				expect(back ~= nil).toBeTruthy()
				local got = back :: any
				expect(got.head).toBe(parts.head)
				expect(got.handle).toBe(parts.handle)
				expect(got.socket).toBe(parts.socket)
				expect(chance).toBe(Build.chance(parts))
			end
		end)

		it("round-trips a hammer through its score", function()
			local parts = { head = rare.id, handle = middle.id, socket = common.id }
			local value = Leaderboard.encodeHammer(parts)
			local back, chance = Leaderboard.decodeHammer(value)
			expect(back ~= nil).toBeTruthy()
			local got = back :: any
			expect(got.head).toBe(rare.id)
			expect(got.handle).toBe(middle.id)
			expect(got.socket).toBe(common.id)
			expect(chance).toBe(Build.chance(parts))
		end)

		it("fits a score in a double exactly", function()
			local value =
				Leaderboard.encodeHammer({ head = rare.id, handle = rare.id, socket = rare.id })
			expect(value).toBeLessThan(2 ^ 53)
			expect(value % 1).toBe(0)
		end)

		it("ranks a rarer hammer higher", function()
			local low = Leaderboard.encodeHammer({
				head = common.id,
				handle = common.id,
				socket = common.id,
			})
			local high =
				Leaderboard.encodeHammer({ head = rare.id, handle = common.id, socket = common.id })
			expect(high).toBeGreaterThan(low)
		end)

		it("is the starter build with nothing built", function()
			local best = Leaderboard.bestHammer(profile({}))
			expect(Build.key(best)).toBe(Build.key(Config.STARTER_BUILD))
		end)

		it("keeps the rarest built when a commoner one goes in", function()
			local p = profile({}, { head = rare.id, handle = rare.id, socket = rare.id })
			Leaderboard.note(p)
			expect(p.bestHammer).toBe(`{rare.id}|{rare.id}|{rare.id}`)
			p.hammer = { head = common.id, handle = common.id, socket = common.id }
			Leaderboard.note(p)
			expect(p.bestHammer).toBe(`{rare.id}|{rare.id}|{rare.id}`)
			expect(Leaderboard.bestHammer(p).head).toBe(rare.id)
		end)

		it("takes the hammer held when it is rarer than the one noted", function()
			local p = profile({}, { head = rare.id, handle = rare.id, socket = rare.id })
			p.bestHammer = `{common.id}|{common.id}|{common.id}`
			expect(Leaderboard.bestHammer(p).head).toBe(rare.id)
		end)

		it("ignores a noted hammer that names no materials", function()
			local p = profile({})
			p.bestHammer = "nothing|at|all"
			expect(Build.key(Leaderboard.bestHammer(p))).toBe(Build.key(Config.STARTER_BUILD))
		end)
	end)

	describe("merging the live scores in", function()
		local function row(userId: number, name: string, value: number): any
			return { userId = userId, name = name, value = value }
		end

		it("puts the higher score first and the lower user id first on a tie", function()
			local rows = Leaderboard.merge({ row(3, "c", 5), row(1, "a", 9) }, { row(2, "b", 5) })
			expect(#rows).toBe(3)
			expect(rows[1].userId).toBe(1)
			expect(rows[2].userId).toBe(2)
			expect(rows[3].userId).toBe(3)
		end)

		it("lets a live score replace a stored one only when higher", function()
			local rows = Leaderboard.merge({ row(1, "a", 9) }, { row(1, "a2", 12) })
			expect(rows[1].value).toBe(12)
			expect(rows[1].name).toBe("a2")
			rows = Leaderboard.merge({ row(1, "a", 9) }, { row(1, "a2", 4) })
			expect(rows[1].value).toBe(9)
			expect(rows[1].name).toBe("a2")
		end)

		it("leaves out players with nothing yet and keeps SIZE rows", function()
			local live = {}
			for i = 1, Leaderboard.SIZE + 10 do
				table.insert(live, row(i, `p{i}`, i))
			end
			table.insert(live, row(999, "zero", 0))
			local rows = Leaderboard.merge({}, live)
			expect(#rows).toBe(Leaderboard.SIZE)
			expect(rows[1].userId).toBe(Leaderboard.SIZE + 10)
			expect(Leaderboard.rank(rows, 999)).toBe(nil)
			expect(Leaderboard.rank(rows, Leaderboard.SIZE + 10)).toBe(1)
		end)
	end)
end
