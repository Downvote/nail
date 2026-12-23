--!strict
-- Sandbox crafting (Shared.SandboxItems): what a recipe would use up, what
-- is missing, and making it. A need for "any wood, 1 in 1K or rarer" takes
-- the commonest slabs that will do, so rare ones are never spent on what a
-- common one covers. Pure: the server's profile, or the client's copy of
-- it to show what would happen.

local Shared = script.Parent.Parent
local Config = require(Shared.Config)
local Items = require(Shared.SandboxItems)

type Item = Items.Item
type Need = Items.Need
type Counts = { [string]: number }

-- One need of a recipe against a stash: how many there are that would do,
-- how many are wanted, and which would go.
export type Line = { need: Need, have: number, want: number, uses: Counts }

local Crafting = {}

-- Rarest last; ties by id, so the server and the client pick alike.
local function commoner(a: string, b: string): boolean
	local x, y = Config.MATERIAL_BY_ID[a], Config.MATERIAL_BY_ID[b]
	if x.chance ~= y.chance then
		return x.chance < y.chance
	end
	local p, q = x.decades or 0, y.decades or 0
	if p ~= q then
		return p < q
	end
	return a < b
end

-- The stash's materials by family, commonest first ("" holds them all).
function Crafting.sorted(materials: Counts): { [string]: { string } }
	local out: { [string]: { string } } = { [""] = {} }
	for id, count in materials do
		local material = Config.MATERIAL_BY_ID[id]
		if material and count > 0 then
			table.insert(out[""], id)
			local family = material.family
			local list = out[family]
			if not list then
				list = {}
				out[family] = list
			end
			table.insert(list, id)
		end
	end
	for _, list in out do
		table.sort(list, commoner)
	end
	return out
end

-- The order needs are served in: the rarest asked for first (a family's
-- before anything's among equals), so a loose need never takes what a
-- strict one wants. `families` puts every family's need before anything's
-- instead, tried when the first way comes up short.
local function order(needs: { Need }, families: boolean): { number }
	local out: { number } = {}
	for i in needs do
		table.insert(out, i)
	end
	table.sort(out, function(a, b)
		local x, y = needs[a], needs[b]
		local fx, fy = if x.family then 0 else 1, if y.family then 0 else 1
		if families and fx ~= fy then
			return fx < fy
		end
		if x.chance ~= y.chance then
			return x.chance > y.chance
		end
		if fx ~= fy then
			return fx < fy
		end
		return a < b
	end)
	return out
end

-- Each need of `item`, made `times` over, against a stash (`sorted`:
-- Crafting.sorted of it, to save doing it again), in the recipe's order.
local function share(
	item: Item,
	times: number,
	materials: Counts,
	items: Counts,
	lists: { [string]: { string } },
	families: boolean
): { Line }
	local out: { Line } = {}
	local spent: Counts = {}
	for _, i in order(item.needs, families) do
		local need = item.needs[i]
		local line: Line = { need = need, have = 0, want = need.count * times, uses = {} }
		out[i] = line
		if need.item then
			line.have = items[need.item] or 0
			line.uses[need.item] = math.min(line.have, line.want)
		else
			local left = line.want
			for _, id in lists[need.family or ""] or {} do
				if Config.MATERIAL_BY_ID[id].chance >= need.chance then
					local free = (materials[id] or 0) - (spent[id] or 0)
					if free > 0 then
						line.have += free
						local take = math.min(free, left)
						if take > 0 then
							left -= take
							spent[id] = (spent[id] or 0) + take
							line.uses[id] = take
						end
					end
				end
			end
		end
	end
	return out
end

function Crafting.lines(
	item: Item,
	times: number,
	materials: Counts,
	items: Counts,
	sorted: { [string]: { string } }?
): { Line }
	local lists = sorted or Crafting.sorted(materials)
	local lines = share(item, times, materials, items, lists, false)
	if not Crafting.enough(lines) then
		local other = share(item, times, materials, items, lists, true)
		if Crafting.enough(other) then
			return other
		end
	end
	return lines
end

function Crafting.enough(lines: { Line }): boolean
	for _, line in lines do
		if line.have < line.want then
			return false
		end
	end
	return true
end

-- Whether the bench an item needs is among `benches` (the ones standing on
-- the plot).
function Crafting.benchReady(item: Item, benches: { [string]: boolean }): boolean
	return item.bench == nil or benches[item.bench] == true
end

-- The benches on a plot.
function Crafting.benches(cells: { [number]: { id: string } }): { [string]: boolean }
	local out: { [string]: boolean } = {}
	for _, cell in cells do
		if
			cell.id == Items.BENCHES[1]
			or cell.id == Items.BENCHES[2]
			or cell.id == Items.BENCHES[3]
		then
			out[cell.id] = true
		end
	end
	return out
end

-- Makes `item` `times` over: takes what it uses and adds what it makes.
-- Nil when done, else why not (a line for the player).
function Crafting.make(
	item: Item,
	times: number,
	materials: Counts,
	items: Counts,
	benches: { [string]: boolean }
): (string?, { Line }?)
	if not Crafting.benchReady(item, benches) then
		local bench = Items.get(item.bench or "")
		return `Put a {if bench then bench.name else "bench"} on your plot first`, nil
	end
	local lines = Crafting.lines(item, times, materials, items)
	if not Crafting.enough(lines) then
		return "You're missing something for that", nil
	end
	for _, line in lines do
		local from = if line.need.item then items else materials
		for id, count in line.uses do
			local left = (from[id] or 0) - count
			from[id] = if left > 0 then left else nil
		end
	end
	items[item.id] = (items[item.id] or 0) + item.makes * times
	return nil, lines
end

return Crafting
