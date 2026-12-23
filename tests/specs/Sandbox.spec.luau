-- The sandbox's pure logic: plot sizes, the grid and its text, the item
-- catalogue and its recipes, crafting, switches and spawned creatures.
local roblox = require("@lune/roblox")
local Vector3 = roblox.Vector3

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Rules = T.requireSrc("shared/SandboxRules")
	local Items = T.requireSrc("shared/SandboxItems")
	local Plot = T.requireSrc("shared/Logic/Plot")
	local Crafting = T.requireSrc("shared/Logic/Crafting")
	local Wiring = T.requireSrc("shared/Logic/Wiring")
	local Critters = T.requireSrc("shared/Logic/Critters")
	local Aim = T.requireSrc("shared/Logic/Aim")
	local Skin = T.requireSrc("shared/SandboxSkin")
	local Models = T.requireSrc("shared/SandboxModels")

	local MID = Rules.MAX // 2
	local function at(x: number, y: number, z: number): number
		return Plot.index(MID + x, y, MID + z)
	end
	local function lay(plot: any, id: string, index: number, rot: number?): boolean
		return Plot.put(plot, index, Plot.fresh(id, rot or 0))
	end

	describe("switched off", function()
		it("is how the game ships, for now", function()
			expect(Config.SANDBOX_ENABLED).toBe(false)
			-- both answer "Travel": never both on
			expect(Config.SANDBOX_ENABLED and Config.PLAZA_ENABLED).toBe(false)
		end)
	end)

	describe("plot sizes", function()
		it("start free and grow, each dearer than the last", function()
			expect(Rules.SIZES[1].price).toBe(0)
			for i = 2, #Rules.SIZES do
				local a, b = Rules.SIZES[i - 1], Rules.SIZES[i]
				expect(b.side).toBeGreaterThan(a.side)
				expect(b.blocks).toBeGreaterThan(a.blocks)
				expect(b.price).toBeGreaterThan(a.price)
			end
			expect(Rules.SIZES[#Rules.SIZES].side).toBe(Rules.MAX)
		end)
		it("have a whole border of cells each side of the middle", function()
			for _, size in Rules.SIZES do
				expect((Rules.MAX - size.side) % 2).toBe(0)
			end
		end)
		it("never overlap on the field, and all fit on it", function()
			local seen = {}
			for slot = 1, Rules.slots() do
				local c = Rules.centre(slot) - Rules.ORIGIN
				local half = Rules.MAX * Rules.CELL / 2
				expect(math.abs(c.X) + half <= Rules.FIELD / 2).toBe(true)
				expect(math.abs(c.Z) + half <= Rules.FIELD / 2).toBe(true)
				local key = `{c.X},{c.Z}`
				expect(seen[key]).toBeFalsy()
				seen[key] = true
			end
			expect(Rules.slots()).toBeGreaterThan(12)
		end)
	end)

	describe("the grid", function()
		it("counts cells there and back", function()
			for _, index in { 0, 1, Rules.MAX, 12345, Plot.CELLS - 1 } do
				expect(Plot.index(Plot.xyz(index))).toBe(index)
				expect(Plot.at(Plot.offset(index))).toBe(index)
			end
			expect(Plot.at(Vector3.new(0, -1, 0))).toBe(nil)
			expect(Plot.at(Vector3.new(500, 1, 0))).toBe(nil)
		end)
		it("keeps what was built where it was when the plot grows", function()
			local small = Plot.new(12)
			expect(lay(small, "oak", at(-6, 0, -6))).toBe(true)
			local grown = Plot.decode(Plot.encode(small), 40)
			expect(grown.cells[at(-6, 0, -6)].id).toBe("oak")
		end)
		it("takes blocks on the floor or against another, not in the air", function()
			local plot = Plot.new(12)
			expect(Plot.refusal(plot, "oak", at(0, 0, 0), 0, 9)).toBe(nil)
			expect(Plot.refusal(plot, "oak", at(0, 1, 0), 0, 9)).toBeTruthy()
			lay(plot, "oak", at(0, 0, 0))
			expect(Plot.refusal(plot, "oak", at(0, 1, 0), 0, 9)).toBe(nil)
			expect(Plot.refusal(plot, "oak", at(0, 0, 0), 0, 9)).toBeTruthy()
		end)
		it("refuses what is off the plot, unknown, held in the hand or over the cap", function()
			local plot = Plot.new(12)
			expect(Plot.refusal(plot, "oak", at(6, 0, 0), 0, 9)).toBeTruthy()
			expect(Plot.refusal(plot, "oak", at(5, 0, 0), 0, 9)).toBe(nil)
			expect(Plot.refusal(plot, "nonsense", at(0, 0, 0), 0, 9)).toBeTruthy()
			expect(Plot.refusal(plot, "@painter", at(0, 0, 0), 0, 9)).toBeTruthy()
			expect(Plot.refusal(plot, "oak", at(0, 0, 0), 0, 0)).toBeTruthy()
		end)
		it("fits big things by every cell they cover, whichever way they face", function()
			local plot = Plot.new(12)
			expect(lay(plot, "@bed", at(0, 0, 0), 1)).toBe(true)
			expect(plot.filled[at(1, 0, 0)]).toBe(at(0, 0, 0))
			expect(plot.filled[at(-1, 0, 0)]).toBe(at(0, 0, 0))
			expect(plot.filled[at(0, 0, 1)]).toBe(nil)
			expect(lay(plot, "oak", at(1, 0, 0))).toBe(false)
			expect(Plot.refusal(plot, "@bed", at(5, 0, 3), 1, 9)).toBeTruthy()
			local cell, home = Plot.take(plot, at(1, 0, 0))
			expect(cell.id).toBe("@bed")
			expect(home).toBe(at(0, 0, 0))
			expect(next(plot.filled)).toBe(nil)
			expect(plot.count).toBe(0)
		end)
		it("hides a block only when whole blocks shut it in", function()
			local plot = Plot.new(12)
			for x = -1, 1 do
				for z = -1, 1 do
					for y = 0, 1 do
						lay(plot, "oak", at(x, y, z))
					end
				end
			end
			expect(Plot.buried(plot, at(0, 0, 0))).toBe(true)
			expect(Plot.buried(plot, at(0, 1, 0))).toBe(false)
			Plot.take(plot, at(0, 1, 0))
			lay(plot, "@glass", at(0, 1, 0))
			expect(Plot.buried(plot, at(0, 0, 0))).toBe(false)
		end)
	end)

	describe("saving", function()
		it("comes back the same", function()
			local plot = Plot.new(20)
			lay(plot, "oak", at(0, 0, 0))
			lay(plot, "oak", at(0, 1, 0))
			lay(plot, "thefinalfinalnail+3", at(1, 0, 0))
			lay(plot, "@door", at(3, 0, 3), 3)
			plot.cells[at(3, 0, 3)].on = true
			plot.cells[at(3, 0, 3)].paint = "#red"
			lay(plot, "@note", at(5, 0, 3), 2)
			plot.cells[at(5, 0, 3)].var = 7
			plot.cells[at(0, 0, 0)].paint = "ruby"
			local text = Plot.encode(plot)
			local back, spilled = Plot.decode(text, 20)
			expect(back.count).toBe(5)
			expect(next(spilled)).toBe(nil)
			expect(Plot.encode(back)).toBe(text)
			local door = back.cells[at(3, 0, 3)]
			expect(door.rot).toBe(3)
			expect(door.on).toBe(true)
			expect(door.paint).toBe("#red")
			expect(back.filled[at(3, 1, 3)]).toBe(at(3, 0, 3))
			expect(back.cells[at(5, 0, 3)].var).toBe(7)
			expect(back.cells[at(0, 0, 0)].paint).toBe("ruby")
		end)
		it("gives back what no longer fits and drops what no longer exists", function()
			local plot = Plot.new(20)
			lay(plot, "oak", at(0, 0, 0))
			lay(plot, "oak", at(9, 0, 9))
			local back, spilled = Plot.decode(Plot.encode(plot), 12)
			expect(back.count).toBe(1)
			expect(spilled.oak).toBe(1)
			local gone = string.gsub(Plot.encode(plot), "oak", "nothere")
			local none, over = Plot.decode(gone, 20)
			expect(none.count).toBe(0)
			expect(next(over)).toBe(nil)
		end)
		it("gives back items only a newer version knows", function()
			local plot = Plot.new(12)
			lay(plot, "@torch", at(0, 0, 0))
			lay(plot, "@torch", at(2, 0, 0))
			local later = string.gsub(Plot.encode(plot), "@torch", "@notyetmade")
			local back, spilled, read = Plot.decode(later, 12)
			expect(back.count).toBe(0)
			expect(spilled["@notyetmade"]).toBe(2)
			expect(read).toBe(true)
			expect(Items.sound("@torch")).toBe(true)
			expect(Items.sound("torch")).toBe(false)
			expect(Items.sound("@a|b")).toBe(false)
			expect(Items.sound("@" .. string.rep("a", 40))).toBe(false)
			for _, item in Items.LIST do
				expect(Items.sound(item.id)).toBe(true)
			end
		end)
		it("tells an empty text from one it can't read", function()
			local _, _, empty = Plot.decode("", 12)
			local _, _, bare = Plot.decode(Plot.encode(Plot.new(12)), 12)
			local _, _, newer = Plot.decode("2|oak|AAAABAAA", 12)
			local _, _, junk = Plot.decode(7, 12)
			expect(empty).toBe(true)
			expect(bare).toBe(true)
			expect(newer).toBe(false)
			expect(junk).toBe(false)
		end)
		it("makes an empty plot of anything else", function()
			for _, bad in { "", "1|", "1|oak|AA", "2|oak|AAAABAAA", 7, false, "1|oak|!!!!!!!!" } do
				expect(Plot.decode(bad, 12).count).toBe(0)
			end
		end)
		it("keeps a full plot small", function()
			local plot = Plot.new(40)
			local n = 0
			for index = 0, Rules.SIZES[#Rules.SIZES].blocks - 1 do
				if lay(plot, Config.MATERIALS[index % 200 + 1].id, index) then
					n += 1
				end
			end
			expect(n).toBe(Rules.SIZES[#Rules.SIZES].blocks)
			expect(#Plot.encode(plot)).toBeLessThan(60000)
		end)
	end)

	describe("the items", function()
		it("start with a crafting table made by hand, and only that", function()
			expect(Items.LIST[1].id).toBe("@table")
			for _, item in Items.LIST do
				expect(item.bench == nil).toBe(item.id == "@table")
			end
		end)
		it("have ids no material shares, sizes that turn and a line that fits", function()
			local seen = {}
			for _, item in Items.LIST do
				expect(Items.isItem(item.id)).toBe(true)
				expect(string.match(item.id, "^@[a-z]+$")).toBe(item.id)
				expect(seen[item.id]).toBeFalsy()
				seen[item.id] = true
				expect(item.size.X % 2).toBe(1)
				expect(item.size.Z % 2).toBe(1)
				expect(#item.does).toBeLessThan(80)
				expect(#item.name).toBeLessThan(20)
				expect(item.states == nil or item.states <= 8).toBe(true)
			end
			for _, material in Config.MATERIALS do
				expect(Items.isItem(material.id)).toBe(false)
			end
		end)
		it("can all be made: known items, families with materials that rare", function()
			for _, item in Items.LIST do
				expect(#item.needs).toBeGreaterThan(0)
				for _, need in item.needs do
					expect(need.count).toBeGreaterThan(0)
					if need.item then
						expect(Items.get(need.item) ~= nil).toBe(true)
					else
						local found = false
						for _, material in Config.MATERIALS do
							if
								material.chance >= need.chance
								and (need.family == nil or material.family == need.family)
							then
								found = true
								break
							end
						end
						expect(found).toBe(true)
					end
				end
			end
		end)
		it("never need themselves or a later bench's work", function()
			local rank = { ["@table"] = 1, ["@machine"] = 2, ["@startable"] = 3 }
			local function level(item: any): number
				return if item.bench then rank[item.bench] else 0
			end
			for _, item in Items.LIST do
				for _, need in item.needs do
					if need.item then
						expect(need.item ~= item.id).toBe(true)
						expect(level(Items.get(need.item)) <= level(item)).toBe(true)
					end
				end
			end
		end)
		it("reach from any slab up to 1 in 1 quadrillion", function()
			local rarest = 0
			for _, item in Items.LIST do
				for _, need in item.needs do
					rarest = math.max(rarest, need.chance)
				end
			end
			expect(rarest).toBe(1e15)
		end)
		it("have everything the request named", function()
			for _, id in
				{
					"@table",
					"@torch",
					"@door",
					"@elevator",
					"@nest",
					"@villager",
					"@fountain",
					"@skiff",
					"@skyship",
					"@painter",
				}
			do
				expect(Items.get(id) ~= nil).toBe(true)
			end
		end)
	end)

	describe("crafting", function()
		local function need(count: number, chance: number, family: string?): any
			return { count = count, chance = chance, family = family }
		end
		it("spends the commonest slabs that will do", function()
			local stash = { oak = 1, balsa = 2, pine = 3 }
			local item: any = { id = "@x", needs = { need(4, 1, "wood") }, makes = 1 }
			local lines = Crafting.lines(item, 1, stash, {})
			expect(Crafting.enough(lines)).toBe(true)
			expect(lines[1].uses.balsa).toBe(2)
			expect(lines[1].uses.pine).toBe(2)
			expect(lines[1].uses.oak).toBe(nil)
			expect(lines[1].have).toBe(6)
		end)
		it("counts only what is rare enough and of the family", function()
			local item: any = { id = "@x", needs = { need(1, 4, "wood") }, makes = 1 }
			expect(Crafting.enough(Crafting.lines(item, 1, { pine = 9, granite = 9 }, {}))).toBe(
				false
			)
			expect(Crafting.enough(Crafting.lines(item, 1, { oak = 1 }, {}))).toBe(true)
		end)
		it("keeps a strict need's slab from a loose one", function()
			-- one oak for "wood, 1 in 4", the pine for "anything"
			local item: any = { id = "@x", needs = { need(1, 1), need(1, 4, "wood") }, makes = 1 }
			local lines = Crafting.lines(item, 1, { oak = 1, granite = 1 }, {})
			expect(Crafting.enough(lines)).toBe(true)
			expect(lines[1].uses.granite).toBe(1)
			expect(lines[2].uses.oak).toBe(1)
			-- and one slab never serves two needs
			expect(Crafting.enough(Crafting.lines(item, 1, { oak = 1 }, {}))).toBe(false)
		end)
		it("makes a table by hand, then planks at the table", function()
			local stash, held = { oak = 7 }, {}
			local planks = Items.get("@planks")
			expect(Crafting.make(planks, 1, stash, held, {})).toBeTruthy()
			expect(Crafting.make(Items.get("@table"), 1, stash, held, {})).toBe(nil)
			expect(stash.oak).toBe(3)
			expect(held["@table"]).toBe(1)
			expect(Crafting.make(planks, 1, stash, held, { ["@table"] = true })).toBe(nil)
			expect(held["@planks"]).toBe(8)
			expect(stash.oak).toBe(1)
			-- short: nothing is taken
			expect(Crafting.make(planks, 1, stash, held, { ["@table"] = true })).toBeTruthy()
			expect(stash.oak).toBe(1)
			expect(held["@planks"]).toBe(8)
		end)
		it("takes a loop's material for a quadrillion need", function()
			local star = Items.get("@star")
			local stash = { ["thefinalfinalnail+2"] = 1 }
			local lines = Crafting.lines(star, 1, stash, {})
			expect(lines[1].have).toBe(1)
		end)
		it("knows the benches standing on a plot", function()
			local plot = Plot.new(12)
			lay(plot, "@table", at(0, 0, 0))
			local benches = Crafting.benches(plot.cells)
			expect(benches["@table"]).toBe(true)
			expect(benches["@machine"]).toBe(nil)
		end)
	end)

	describe("switches", function()
		it("work what touches them and what wire leads to", function()
			local plot = Plot.new(12)
			lay(plot, "@lever", at(0, 0, 0))
			lay(plot, "@lamp", at(1, 0, 0))
			for z = 1, 3 do
				lay(plot, "@wire", at(0, 0, z))
			end
			lay(plot, "@door", at(0, 0, 4))
			lay(plot, "@lamp", at(4, 0, 4)) -- touching nothing
			lay(plot, "oak", at(-1, 0, 0))
			local targets = Wiring.targets(plot, at(0, 0, 0))
			expect(#targets).toBe(2)
			local ids = {}
			for _, home in targets do
				ids[plot.cells[home].id] = true
			end
			expect(ids["@lamp"]).toBe(true)
			expect(ids["@door"]).toBe(true)
		end)
	end)

	describe("elevators", function()
		it("lead to the next one in the column with room to stand", function()
			local plot = Plot.new(12)
			lay(plot, "@elevator", at(0, 0, 0))
			for y = 1, 9 do
				lay(plot, "oak", at(1, y, 0))
			end
			lay(plot, "@elevator", at(0, 4, 0))
			lay(plot, "@elevator", at(0, 8, 0))
			expect(Plot.nextElevator(plot, at(0, 0, 0), 1)).toBe(at(0, 4, 0))
			expect(Plot.nextElevator(plot, at(0, 8, 0), -1)).toBe(at(0, 4, 0))
			expect(Plot.nextElevator(plot, at(0, 8, 0), 1)).toBe(nil)
			lay(plot, "oak", at(0, 5, 0))
			expect(Plot.nextElevator(plot, at(0, 0, 0), 1)).toBe(at(0, 8, 0))
		end)
	end)

	describe("wands", function()
		it("lay three across the way you face, or five by five", function()
			expect(#Plot.brush(at(0, 0, 0), 1, 0, 1, 0, true)).toBe(1)
			local row = Plot.brush(at(0, 0, 0), 3, 0, 1, 0, true)
			expect(#row).toBe(3)
			expect(table.find(row, at(1, 0, 0)) ~= nil).toBe(true)
			local wall = Plot.brush(at(0, 5, 0), 5, 0, 0, -1, true)
			expect(#wall).toBe(25)
			expect(#wall <= Rules.BATCH).toBe(true)
			expect(table.find(wall, at(2, 7, 0)) ~= nil).toBe(true)
			expect(table.find(wall, at(0, 5, 1))).toBe(nil)
		end)
	end)

	describe("creatures", function()
		it("walk only where there is floor and room, and come back", function()
			local plot = Plot.new(16)
			lay(plot, "@nest", at(0, 0, 0))
			for i = 1, 40 do
				lay(plot, "oak", at((i * 7) % 15 - 7, 0, (i * 11) % 15 - 7))
			end
			local moved = false
			for n = 1, 3 do
				for round = 1, 60 do
					local path = Critters.path(plot, at(0, 0, 0), n, round)
					expect(#path).toBeGreaterThan(0)
					moved = moved or #path > 1
					for i, cell in path do
						expect(Plot.free(plot, cell)).toBe(true)
						expect(Plot.inside(plot.side, Plot.xyz(cell))).toBe(true)
						if i > 1 then
							local a, b = Plot.offset(path[i - 1]), Plot.offset(cell)
							expect(math.abs(a.X - b.X) + math.abs(a.Z - b.Z)).toBe(Rules.CELL)
							expect(math.abs(a.Y - b.Y) <= Rules.CELL).toBe(true)
						end
					end
					local from = Critters.along(path, 5, 0, 0)
					local last = Critters.along(path, 5, Critters.ROUND - 1e-6, 0)
					expect((from.position - last.position).Magnitude).toBeLessThan(0.1)
				end
			end
			expect(moved).toBe(true)
		end)
		it("have time to walk out and back in a round", function()
			for _, kind in Critters.KINDS do
				if not kind.flies then
					-- the longest path: RANGE out on the slant, rounded up
					local steps = math.ceil(Critters.RANGE * math.sqrt(2)) + 1
					expect(2 * steps * Rules.CELL / kind.speed).toBeLessThan(Critters.ROUND * 1.6)
				end
			end
		end)
		it("are the same for everyone", function()
			local a, into = Critters.round(77, 1, 12345.6)
			local b, again = Critters.round(77, 1, 12345.6)
			expect(a).toBe(b)
			expect(into).toBe(again)
			expect(into >= 0 and into < Critters.ROUND).toBe(true)
		end)
	end)

	describe("aiming", function()
		it("turns a thing's front to you, or the way you look", function()
			-- a chair looks back at whoever puts it down; a cannon points away
			expect(Items.get("@cannon").away).toBeTruthy()
			for _, way in { { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } } do
				local x, z = way[1], way[2]
				local toMe = Aim.facing("@chair", x, z, 0, 0, 0)
				local away = Aim.facing("@cannon", x, z, 0, 0, 0)
				expect(away).toBe(Aim.turn(x, z))
				expect((toMe + 2) % 4).toBe(away)
				expect(Aim.facing("@chair", x, z, 0, 0, 3)).toBe((toMe + 3) % 4)
			end
		end)

		it("hangs a torch out from the wall it is put on, whatever you turned", function()
			expect(Items.get("@torch").hangs).toBeTruthy()
			expect(Aim.facing("@torch", 0.7, -0.7, 0, 1, 2)).toBe(Aim.turn(0, 1))
			expect(Aim.facing("@torch", 0.7, -0.7, -1, 0, 1)).toBe(Aim.turn(-1, 0))
		end)

		it("keeps big things out of the wall or ceiling they go against", function()
			for _, item in Items.LIST do
				if item.kind ~= "tool" and item.kind ~= "worn" then
					for rot = 0, 3 do
						for _, n in
							{
								{ 1, 0, 0 },
								{ -1, 0, 0 },
								{ 0, 0, 1 },
								{ 0, 0, -1 },
								{ 0, -1, 0 },
								{ 0, 1, 0 },
							}
						do
							local cell = at(0, 12, 0)
							local home = Aim.home(item.id, cell, rot, n[1], n[2], n[3])
							expect(home).toBeTruthy()
							local cells = Plot.covers(item.id, home :: number, rot)
							local touches = false
							local px, py, pz = Plot.xyz(cell)
							for _, c in cells :: { number } do
								local x, y, z = Plot.xyz(c)
								-- never past the face it stands against
								expect((x - px) * n[1] + (y - py) * n[2] + (z - pz) * n[3] >= 0).toBeTruthy()
								touches = touches or c == cell
							end
							expect(touches).toBeTruthy()
						end
					end
				end
			end
		end)

		it("finds the face a ray comes in by", function()
			local low, high = Vector3.new(0, 0, 0), Vector3.new(4, 4, 4)
			local function face(from: Vector3, to: Vector3): string
				return table.concat({ Aim.face(from, to - from, low, high) }, ",")
			end
			local mid = Vector3.new(2, 2, 2)
			expect(face(Vector3.new(2, 10, 2), mid)).toBe("0,1,0")
			expect(face(Vector3.new(2, -9, 2), mid)).toBe("0,-1,0")
			expect(face(Vector3.new(12, 3, 2), mid)).toBe("1,0,0")
			expect(face(Vector3.new(-12, 3, 2), mid)).toBe("-1,0,0")
			expect(face(Vector3.new(2, 3, 12), mid)).toBe("0,0,1")
			expect(face(Vector3.new(2, 3, -12), mid)).toBe("0,0,-1")
			-- from inside it: back the way it came
			expect(face(mid, Vector3.new(2, 9, 2))).toBe("0,-1,0")
		end)

		it("lays a wand's cells in an order each can rest in, and leaves the plot alone", function()
			local plot = Plot.new(12)
			local column = { at(0, 2, 0), at(0, 1, 0), at(0, 0, 0) }
			local out = Aim.fits(plot, "oak", column, 0, 600, 25)
			expect(#out).toBe(3)
			expect(plot.count).toBe(0)
			for _, cell in out do
				expect(lay(plot, "oak", cell)).toBeTruthy()
			end
			-- no more than you hold
			expect(#Aim.fits(Plot.new(12), "oak", { at(0, 0, 0), at(1, 0, 0) }, 0, 600, 1)).toBe(1)
			-- one in the air: why not
			local none, why = Aim.fits(Plot.new(12), "oak", { at(0, 5, 0) }, 0, 600, 25)
			expect(#none).toBe(0)
			expect(type(why)).toBe("string")
		end)

		it("reaches as wide as the best wand owned, within one request", function()
			expect(Aim.reach({})).toBe(1)
			expect(Aim.reach({ ["@wand"] = 1 })).toBe(3)
			expect(Aim.reach({ ["@wand"] = 1, ["@grandwand"] = 1 })).toBe(5)
			expect(Aim.reach({ ["@grandwand"] = 0 })).toBe(1)
			for _, reach in { 1, 3, 5 } do
				expect(Aim.batch(reach) <= Rules.BATCH).toBeTruthy()
			end
		end)
	end)

	describe("what players see", function()
		it("fits every recipe on the page: at most four needs", function()
			for _, item in Items.LIST do
				expect(#item.needs >= 1 and #item.needs <= 4).toBeTruthy()
			end
		end)

		it("has a seamless tile for every material, pattern and dye", function()
			local bare = {}
			local function check(look: string)
				local image, place = Skin.spot(look)
				if not image or image == "" or not place then
					table.insert(bare, look)
				end
			end
			for _, material in Config.MATERIALS do
				check(Skin.look(material.id))
			end
			for _, dye in Rules.DYES do
				check(Skin.look("oak", dye.id))
				for _, item in Items.LIST do
					if Skin.shape(item.id) and item.kind ~= "tool" and item.kind ~= "worn" then
						check(Skin.look(item.id))
						check(Skin.look(item.id, dye.id))
					end
				end
			end
			expect(table.concat(bare, " ")).toBe("")
			-- an endless level wears its base's tile
			expect(Skin.look("oak+3")).toBe("oak")
		end)

		it("has a model for everything that isn't a plain block", function()
			for _, item in Items.LIST do
				local shaped = Skin.shape(item.id) ~= nil
					and item.kind ~= "tool"
					and item.kind ~= "worn"
				expect(shaped or Models.has(item.id)).toBeTruthy()
			end
		end)
	end)
end
