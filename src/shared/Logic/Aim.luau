--!strict
-- Where something goes when a player points at a block and builds: the
-- cells, and which way the thing faces. Pure, so the ghost shown before a
-- click and the click agree, and specs can check it.

local Shared = script.Parent.Parent
local Items = require(Shared.SandboxItems)
local Plot = require(script.Parent.Plot)

local Aim = {}

-- The quarter turn whose front points nearest the way (x, z). Turn 0's
-- front looks to -Z, and each turn after it a quarter clockwise from above.
function Aim.turn(x: number, z: number): number
	if math.abs(x) > math.abs(z) then
		return if x > 0 then 1 else 3
	end
	return if z > 0 then 2 else 0
end

-- The turn of a thing put down by someone looking along (lookX, lookZ):
-- its front back at them, or the way they look (`away`); on a wall it
-- hangs from, straight out of the wall. (nx, nz) is the way out of the
-- face pointed at, 0, 0 for a floor; `extra` quarter turns are the
-- player's own.
function Aim.facing(
	id: string,
	lookX: number,
	lookZ: number,
	nx: number,
	nz: number,
	extra: number
): number
	local item = Items.get(id)
	if item and item.hangs and (nx ~= 0 or nz ~= 0) then
		return Aim.turn(nx, nz)
	end
	local turn = if item and item.away then Aim.turn(lookX, lookZ) else Aim.turn(-lookX, -lookZ)
	return (turn + extra) % 4
end

-- The cell a thing is kept in when it goes against the face (nx, ny, nz)
-- of what fills the cell next to `cell` (the empty one pointed into): a
-- big thing is moved out from a wall, or down from a ceiling, by the half
-- of it that would be inside.
function Aim.home(
	id: string,
	cell: number,
	rot: number,
	nx: number,
	ny: number,
	nz: number
): number?
	local size = Plot.sizeOf(id)
	local w, d = size.X, size.Z
	if rot % 2 == 1 then
		w, d = d, w
	end
	return Plot.step(cell, nx * (w - 1) / 2, if ny < 0 then -(size.Y - 1) else 0, nz * (d - 1) / 2)
end

-- The way out of the face a ray comes in by, of the box from `low` to
-- `high`: one of the six sides. From inside the box, back the way it came.
function Aim.face(
	from: Vector3,
	way: Vector3,
	low: Vector3,
	high: Vector3
): (number, number, number)
	local best, axis, side = -math.huge, 0, 0
	local f = { from.X, from.Y, from.Z }
	local w = { way.X, way.Y, way.Z }
	local a = { low.X, low.Y, low.Z }
	local b = { high.X, high.Y, high.Z }
	for i = 1, 3 do
		if math.abs(w[i]) > 1e-6 then
			-- where it meets this axis's near face
			local near = if w[i] > 0 then a[i] else b[i]
			local at = (near - f[i]) / w[i]
			if at > best then
				best, axis, side = at, i, if w[i] > 0 then -1 else 1
			end
		end
	end
	if best < 0 then
		axis = 1
		for i = 2, 3 do
			if math.abs(w[i]) > math.abs(w[axis]) then
				axis = i
			end
		end
		side = if w[axis] > 0 then -1 else 1
	end
	return if axis == 1 then side else 0,
		if axis == 2 then side else 0,
		if axis == 3 then side else 0
end

-- Which of `cells` a thing may go in, in an order each can go down in
-- (one may rest on another of them), and why the first of them couldn't.
function Aim.fits(
	plot: Plot.Plot,
	id: string,
	cells: { number },
	rot: number,
	cap: number,
	most: number
): ({ number }, string?)
	local out: { number } = {}
	local why = Plot.refusal(plot, id, cells[1], rot, cap)
	if #cells == 1 then
		return if why or most < 1 then out else { cells[1] }, why
	end
	-- tried on the plot itself, then taken back out
	local left = table.clone(cells)
	local moved = true
	while moved and #out < most do
		moved = false
		for i = #left, 1, -1 do
			if #out < most and not Plot.refusal(plot, id, left[i], rot, cap) then
				Plot.put(plot, left[i], Plot.fresh(id, rot))
				table.insert(out, left[i])
				table.remove(left, i)
				moved = true
			end
		end
	end
	for _, cell in out do
		Plot.take(plot, cell)
	end
	return out, why
end

-- The widest reach among the wands a player has: 1 without one.
function Aim.reach(items: { [string]: number }): number
	local reach = 1
	for _, item in Items.LIST do
		if item.reach and (items[item.id] or 0) > 0 then
			reach = math.max(reach, item.reach)
		end
	end
	return reach
end

-- How many cells one request may touch with that reach.
function Aim.batch(reach: number): number
	return if reach > 3 then reach * reach else math.max(reach, 1)
end

return Aim
