--!strict
-- A sandbox plot's grid (Shared.SandboxRules): which cell holds what, what
-- may go where, and the text it is saved and sent as. The server owns the
-- real one; clients keep a copy to draw and to guess ahead with.
--
-- A cell's index counts x, then z, then y over the biggest plot's grid, so
-- it means the same cell whatever size the plot is. A thing bigger than a
-- block is kept in one cell, its own (the middle of its lowest layer), and
-- `filled` points every cell it covers there.

local Shared = script.Parent.Parent
local Config = require(Shared.Config)
local Rules = require(Shared.SandboxRules)
local Items = require(Shared.SandboxItems)

export type Cell = {
	id: string, -- a material's id, or an item's ("@door")
	rot: number, -- quarter turns, 0..3: which way its front faces
	on: boolean,
	var: number, -- 0..7
	paint: string?, -- a material's id or a dye's ("#red")
}
export type Plot = {
	side: number,
	cells: { [number]: Cell },
	filled: { [number]: number },
	count: number,
}

local Plot = {}

local MAX, HEIGHT, CELL = Rules.MAX, Rules.HEIGHT, Rules.CELL
local LAYER = MAX * MAX
Plot.CELLS = LAYER * HEIGHT

function Plot.new(side: number): Plot
	return { side = side, cells = {}, filled = {}, count = 0 }
end

---------------------------------------------------------------------------
-- Cells
---------------------------------------------------------------------------
function Plot.index(x: number, y: number, z: number): number
	return x + z * MAX + y * LAYER
end

function Plot.xyz(index: number): (number, number, number)
	return index % MAX, index // LAYER, (index // MAX) % MAX
end

function Plot.inside(side: number, x: number, y: number, z: number): boolean
	local low = (MAX - side) // 2
	return x >= low and x < low + side and z >= low and z < low + side and y >= 0 and y < HEIGHT
end

-- The middle of a cell, from the middle of the plot's floor.
function Plot.offset(index: number): Vector3
	local x, y, z = Plot.xyz(index)
	return Vector3.new((x + 0.5 - MAX / 2) * CELL, (y + 0.5) * CELL, (z + 0.5 - MAX / 2) * CELL)
end

-- The cell a point is in (from the middle of the plot's floor); nil off
-- the biggest grid.
function Plot.at(point: Vector3): number?
	local x = math.floor(point.X / CELL + MAX / 2)
	local y = math.floor(point.Y / CELL)
	local z = math.floor(point.Z / CELL + MAX / 2)
	if x < 0 or x >= MAX or z < 0 or z >= MAX or y < 0 or y >= HEIGHT then
		return nil
	end
	return Plot.index(x, y, z)
end

-- The cell `dx, dy, dz` along from one; nil off the biggest grid.
function Plot.step(index: number, dx: number, dy: number, dz: number): number?
	local x, y, z = Plot.xyz(index)
	x, y, z = x + dx, y + dy, z + dz
	if x < 0 or x >= MAX or z < 0 or z >= MAX or y < 0 or y >= HEIGHT then
		return nil
	end
	return Plot.index(x, y, z)
end

Plot.SIDES = {
	{ 1, 0, 0 },
	{ -1, 0, 0 },
	{ 0, 1, 0 },
	{ 0, -1, 0 },
	{ 0, 0, 1 },
	{ 0, 0, -1 },
}

---------------------------------------------------------------------------
-- What goes in a cell
---------------------------------------------------------------------------
-- Whether an id can be put down: a known material, or an item that isn't
-- held or worn.
function Plot.placeable(id: any): boolean
	if type(id) ~= "string" then
		return false
	end
	if Items.isItem(id) then
		local item = Items.get(id)
		return item ~= nil and item.kind ~= "tool" and item.kind ~= "worn"
	end
	return Config.MATERIAL_BY_ID[id] ~= nil
end

function Plot.sizeOf(id: string): Vector3
	local item = Items.get(id)
	return if item then item.size else Vector3.one
end

-- Whether it fills its cell to every edge, so what is behind it is hidden.
function Plot.opaque(id: string): boolean
	local item = Items.get(id)
	return item == nil or (item.kind == "block" and not item.clear)
end

-- Whether a look can be painted on it.
function Plot.paintable(id: string): boolean
	local item = Items.get(id)
	return item == nil or item.paint == true
end

-- The cells a thing covers from its own cell, turned `rot` quarter turns;
-- nil where it would leave the grid.
function Plot.covers(id: string, index: number, rot: number): { number }?
	local size = Plot.sizeOf(id)
	local w, d = size.X, size.Z
	if rot % 2 == 1 then
		w, d = d, w
	end
	local out: { number } = {}
	for y = 0, size.Y - 1 do
		for z = -(d - 1) / 2, (d - 1) / 2 do
			for x = -(w - 1) / 2, (w - 1) / 2 do
				local cell = Plot.step(index, x, y, z)
				if not cell then
					return nil
				end
				table.insert(out, cell)
			end
		end
	end
	return out
end

-- The thing covering a cell, and the cell it is kept in.
function Plot.get(plot: Plot, index: number): (Cell?, number?)
	local home = plot.filled[index]
	if not home then
		return nil, nil
	end
	return plot.cells[home], home
end

-- Whether something could rest there: on the floor, or against a thing
-- already there.
local function supported(plot: Plot, cells: { number }): boolean
	for _, cell in cells do
		if cell < LAYER then
			return true
		end
		for _, side in Plot.SIDES do
			local near = Plot.step(cell, side[1], side[2], side[3])
			if near and plot.filled[near] then
				return true
			end
		end
	end
	return false
end

-- Whether a thing may go down there: nil if so, else why not (a line for
-- the player).
function Plot.refusal(plot: Plot, id: string, index: number, rot: number, cap: number): string?
	if not Plot.placeable(id) then
		return "That can't be put down"
	end
	if plot.count >= cap then
		return `Your plot is full ({cap} blocks)`
	end
	local cells = Plot.covers(id, index, rot)
	if not cells then
		return "Outside your plot"
	end
	for _, cell in cells do
		if not Plot.inside(plot.side, Plot.xyz(cell)) then
			return "Outside your plot"
		end
		if plot.filled[cell] then
			return "No room there"
		end
	end
	if not supported(plot, cells) then
		return "It needs something to rest on"
	end
	return nil
end

-- Puts a cell's thing in, whatever was checked before; false (and nothing
-- done) if any cell it covers is taken or off the plot.
function Plot.put(plot: Plot, index: number, cell: Cell): boolean
	local cells = Plot.covers(cell.id, index, cell.rot)
	if not cells then
		return false
	end
	for _, at in cells do
		if plot.filled[at] or not Plot.inside(plot.side, Plot.xyz(at)) then
			return false
		end
	end
	for _, at in cells do
		plot.filled[at] = index
	end
	plot.cells[index] = cell
	plot.count += 1
	return true
end

-- A new thing as it goes down.
function Plot.fresh(id: string, rot: number): Cell
	local item = Items.get(id)
	return { id = id, rot = rot % 4, on = item ~= nil and item.starts == true, var = 0 }
end

-- Takes out the thing covering a cell: what it was, and its own cell.
function Plot.take(plot: Plot, index: number): (Cell?, number?)
	local cell, home = Plot.get(plot, index)
	if not cell or not home then
		return nil, nil
	end
	for _, at in Plot.covers(cell.id, home, cell.rot) or {} do
		if plot.filled[at] == home then
			plot.filled[at] = nil
		end
	end
	plot.cells[home] = nil
	plot.count -= 1
	return cell, home
end

-- Whether a cell is shut in on all six sides, so it needn't be drawn. The
-- floor hides what stands on it from below.
function Plot.buried(plot: Plot, index: number): boolean
	for _, side in Plot.SIDES do
		if side[2] ~= -1 or index >= LAYER then
			local near = Plot.step(index, side[1], side[2], side[3])
			local cell = if near then Plot.get(plot, near) else nil
			if not cell or not Plot.opaque(cell.id) then
				return false
			end
		end
	end
	return true
end

-- Whether a player fits standing in a cell: it and the one above are free
-- (what you walk through counts as free).
local PASSABLE: { [string]: boolean } = {
	["@torch"] = true,
	["@wire"] = true,
	["@plate"] = true,
	["@lever"] = true,
}
function Plot.free(plot: Plot, index: number?): boolean
	if not index then
		return true -- over the top of the grid
	end
	local cell = Plot.get(plot, index)
	return cell == nil or PASSABLE[cell.id] == true
end

function Plot.standing(plot: Plot, index: number): boolean
	return Plot.free(plot, index) and Plot.free(plot, Plot.step(index, 0, 1, 0))
end

-- The next elevator straight above (`dir` 1) or below (-1) the one at
-- `index` that has room to stand on it; nil without one.
function Plot.nextElevator(plot: Plot, index: number, dir: number): number?
	local at = Plot.step(index, 0, dir, 0)
	while at do
		local cell = plot.cells[at]
		if cell and cell.id == "@elevator" then
			local over = Plot.step(at, 0, 1, 0)
			if not over or Plot.standing(plot, over) then
				return at
			end
		end
		at = Plot.step(at, 0, dir, 0)
	end
	return nil
end

---------------------------------------------------------------------------
-- As text: "1|id,id,...|body", the body 8 characters a thing: its cell
-- (3), its id's place in the list (2), its paint's (2, 0 for none) and its
-- turn, switch and state (1)
---------------------------------------------------------------------------
local DIGITS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
local VALUE: { [number]: number } = {}
for i = 1, #DIGITS do
	VALUE[string.byte(DIGITS, i)] = i - 1
end

local function digits(n: number, places: number): string
	local out = ""
	for _ = 1, places do
		local d = n % 64
		out = string.sub(DIGITS, d + 1, d + 1) .. out
		n = n // 64
	end
	return out
end

local function number(text: string, from: number, places: number): number?
	local n = 0
	for i = from, from + places - 1 do
		local byte = string.byte(text, i)
		local value = if byte then VALUE[byte] else nil
		if not value then
			return nil
		end
		n = n * 64 + value
	end
	return n
end

-- A cell's turn, switch and state as one number below 64, and back.
function Plot.flags(cell: Cell): number
	return cell.rot % 4 + (if cell.on then 4 else 0) + math.clamp(cell.var, 0, 7) * 8
end

function Plot.cell(id: string, flags: number, paint: string?): Cell
	local item = Items.get(id)
	return {
		id = id,
		rot = flags % 4,
		on = (flags // 4) % 2 == 1,
		var = (flags // 8) % math.max(if item then item.states or 1 else 1, 1),
		paint = if paint and Plot.paintable(id) and Plot.look(paint) then paint else nil,
	}
end

function Plot.encode(plot: Plot): string
	local ids: { string } = {}
	local placeOf: { [string]: number } = {}
	local function place(id: string): number
		local at = placeOf[id]
		if not at then
			table.insert(ids, id)
			at = #ids
			placeOf[id] = at
		end
		return at
	end
	local order: { number } = {}
	for index in plot.cells do
		table.insert(order, index)
	end
	table.sort(order)
	local body = table.create(#order)
	for i, index in order do
		local cell = plot.cells[index]
		body[i] = digits(index, 3)
			.. digits(place(cell.id), 2)
			.. digits(if cell.paint then place(cell.paint) else 0, 2)
			.. digits(Plot.flags(cell), 1)
	end
	return `1|{table.concat(ids, ",")}|{table.concat(body)}`
end

-- The plot a text holds, on a plot `side` across. Things that don't fit it
-- (a size taken away, two in one cell) are left out and counted in the
-- second result, for the server to give back; so are items this server
-- doesn't know, which a newer one may (materials no longer in the game are
-- dropped). The third is false for a text that isn't a plot's at all.
function Plot.decode(text: any, side: number): (Plot, { [string]: number }, boolean)
	local plot = Plot.new(side)
	local spilled: { [string]: number } = {}
	if type(text) ~= "string" then
		return plot, spilled, false
	end
	local list, body = string.match(text, "^1|([^|]*)|([%w%-_]*)$")
	if not list or not body then
		return plot, spilled, text == ""
	end
	local ids: { string } = if list == "" then {} else string.split(list, ",")
	for from = 1, #body - 7, 8 do
		local index = number(body, from, 3)
		local id = ids[number(body, from + 3, 2) or 0]
		local paint = ids[number(body, from + 5, 2) or 0]
		local flags = number(body, from + 7, 1)
		if index and flags and Plot.placeable(id) then
			local cell = Plot.cell(id, flags, paint)
			if index >= Plot.CELLS or not Plot.put(plot, index, cell) then
				spilled[id] = (spilled[id] or 0) + 1
			end
		elseif id and Items.sound(id) then
			spilled[id] = (spilled[id] or 0) + 1
		end
	end
	return plot, spilled, true
end

-- Whether an id is a look the painter can give: a dye or a material.
function Plot.look(id: any): boolean
	return type(id) == "string"
		and (
			Rules.DYE_BY_ID[id] ~= nil
			or (not Items.isItem(id) and Config.MATERIAL_BY_ID[id] ~= nil)
		)
end

---------------------------------------------------------------------------
-- What a wand works on
---------------------------------------------------------------------------
-- The cells a wand of `reach` covers round `index`: a row across the way
-- you face for a reach of 3 (up the wall if you look along it), a square
-- in the plane of the face you point at for a bigger one. `nx, ny, nz` is
-- that face's way out; `right` whether "across" runs along x.
function Plot.brush(
	index: number,
	reach: number,
	nx: number,
	ny: number,
	_nz: number,
	right: boolean
): { number }
	local out: { number } = { index }
	if reach <= 1 then
		return out
	end
	local half = (reach - 1) // 2
	local across: { number }, along: { number }
	if ny ~= 0 then
		across = if right then { 1, 0, 0 } else { 0, 0, 1 }
		along = if right then { 0, 0, 1 } else { 1, 0, 0 }
	elseif nx ~= 0 then
		across, along = { 0, 0, 1 }, { 0, 1, 0 }
	else
		across, along = { 1, 0, 0 }, { 0, 1, 0 }
	end
	local deep = if reach > 3 then half else 0
	for a = -half, half do
		for b = -deep, deep do
			if a ~= 0 or b ~= 0 then
				local cell = Plot.step(
					index,
					across[1] * a + along[1] * b,
					across[2] * a + along[2] * b,
					across[3] * a + along[3] * b
				)
				if cell then
					table.insert(out, cell)
				end
			end
		end
	end
	return out
end

return Plot
