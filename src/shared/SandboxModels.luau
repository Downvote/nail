--!strict
-- What each placed thing in the sandbox looks like (Shared.SandboxItems),
-- as plain pieces in the courtyard's painted materials: `pieces` lists them
-- (pure, so tools/sandbox/preview can draw them), `build` makes the parts.
-- Clients build the ones on plots (Client.Sandbox), the server the ships.
--
-- A thing stands on the middle of its cell's floor with its front to -Z.
-- What it shows follows its cell: on or off, its state, its paint; and what
-- is round it (`around`): the sides it joins to (a fence, a wire) and the
-- wall it hangs on (a torch, a lever).
--
-- `role` marks pieces the client moves or lights: "flame" and "glow" when
-- it is on, "spin" and "bob" always, "jet" for running water, "blade" for a
-- fan's, "show" for where a display stand's find turns.

local Rules = require(script.Parent.SandboxRules)
local Config = require(script.Parent.Config)

export type Around = {
	links: { boolean }?, -- joined to: +X, -X, +Z, -Z
	wall: number?, -- quarter turns to face away from the wall behind it
}
export type State = { id: string, on: boolean, var: number, paint: string? }
export type Light = { color: string, range: number, brightness: number }
export type Piece = {
	shape: "box" | "ball" | "tube" | "wedge" | "egg", -- a tube stands along Y
	size: Vector3,
	cf: CFrame,
	look: string,
	role: string?,
	light: Light?,
	paint: boolean?, -- takes the paint
	ghost: boolean?, -- walked through
}

local Models = {}

local C = Rules.CELL
local V = Vector3.new

-- material (Enum.Material), painted variant, colour; `clear` transparency
local LOOKS: { [string]: { material: string, variant: string?, color: string, clear: number? } } = {
	wood = { material = "WoodPlanks", variant = "WoodPlanks", color = "#FFFFFF" },
	trim = { material = "Wood", variant = "WoodGrain", color = "#A08A80" },
	pale = { material = "Wood", variant = "WoodGrain", color = "#FFFFFF" },
	bark = { material = "Wood", variant = "Bark", color = "#FFFFFF" },
	stone = { material = "Slate", variant = "StoneFace", color = "#FFFFFF" },
	brick = { material = "Brick", variant = "StoneBrickLight", color = "#FFFFFF" },
	iron = { material = "Metal", variant = "IronForged", color = "#FFFFFF" },
	dark = { material = "Metal", variant = "IronForged", color = "#8A8794" },
	steel = { material = "Metal", variant = "MetalIron", color = "#FFFFFF" },
	gold = { material = "Metal", color = "#DDA63C" }, -- plain: the painted gold has seams, bamboo on a thin post
	roof = { material = "RoofShingles", variant = "RoofRed", color = "#FFFFFF" },
	cloth = { material = "Fabric", variant = "ClothCream", color = "#FFFFFF" },
	red = { material = "Fabric", variant = "ClothRed", color = "#FFFFFF" },
	leaf = { material = "Grass", variant = "Foliage", color = "#FFFFFF" },
	glass = { material = "Glass", color = "#D4EEF6", clear = 0.6 },
	water = { material = "Glass", color = "#5DB9EE", clear = 0.35 },
	soil = { material = "Slate", color = "#5A3B28" },
	black = { material = "SmoothPlastic", color = "#25232B" },
	white = { material = "SmoothPlastic", color = "#F4F1EA" },
	paper = { material = "SmoothPlastic", color = "#EFDDB0" },
	crimson = { material = "SmoothPlastic", color = "#C24A3E" },
	navy = { material = "SmoothPlastic", color = "#34508F" },
	green = { material = "SmoothPlastic", color = "#4E8B48" },
	pink = { material = "SmoothPlastic", color = "#EE83B4" },
	violet = { material = "SmoothPlastic", color = "#6B4AA0" },
	amber = { material = "SmoothPlastic", color = "#F2B035" },
	sky = { material = "SmoothPlastic", color = "#7CC8EE" },
	fire = { material = "Neon", color = "#FF9A2E" },
	hot = { material = "Neon", color = "#FFD66B" },
	lit = { material = "Neon", color = "#FFE9B0" },
	aqua = { material = "Neon", color = "#58D6E8" },
	mauve = { material = "Neon", color = "#B98AF5" },
	ember = { material = "Neon", color = "#E0543A" },
	unlit = { material = "SmoothPlastic", color = "#8C8168" },
}
Models.LOOKS = LOOKS

local FIRE: Light = { color = "#FFB25A", range = 26, brightness = 1.6 }
local WARM: Light = { color = "#FFE2A8", range = 24, brightness = 1.3 }

---------------------------------------------------------------------------
-- Pieces
---------------------------------------------------------------------------
type Bag = { Piece }

local function put(
	bag: Bag,
	shape: any,
	look: string,
	size: Vector3,
	at: Vector3,
	turn: Vector3?,
	more: { [string]: any }?
): Piece
	local cf = CFrame.new(at)
	if turn then
		cf *= CFrame.Angles(math.rad(turn.X), math.rad(turn.Y), math.rad(turn.Z))
	end
	local piece: any = { shape = shape, size = size, cf = cf, look = look }
	if more then
		for key, value in more do
			piece[key] = value
		end
	end
	table.insert(bag, piece)
	return piece
end

local function box(bag: Bag, look: string, size: Vector3, at: Vector3, turn: Vector3?, more: any?)
	return put(bag, "box", look, size, at, turn, more)
end
-- a round post, `across` wide and `tall`
local function tube(
	bag: Bag,
	look: string,
	across: number,
	tall: number,
	at: Vector3,
	turn: Vector3?,
	more: any?
)
	return put(bag, "tube", look, V(across, tall, across), at, turn, more)
end
local function ball(bag: Bag, look: string, across: number, at: Vector3, more: any?)
	return put(bag, "ball", look, V(across, across, across), at, nil, more)
end

-- Four of something at the corners of a square.
local function corners(x: number, z: number, make: (sx: number, sz: number) -> ())
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			make(sx * x, sz * z)
		end
	end
end

-- Turns the pieces from `first` on about an upright hinge.
local function swing(bag: Bag, first: number, hinge: Vector3, degrees: number)
	local about = CFrame.new(hinge) * CFrame.Angles(0, math.rad(degrees), 0) * CFrame.new(-hinge)
	for i = first, #bag do
		bag[i].cf = about * bag[i].cf
	end
end

local PAINT = { paint = true }
local function painted(more: { [string]: any }): { [string]: any }
	more.paint = true
	return more
end

local make: { [string]: (bag: Bag, state: State, around: Around) -> () } = {}

---------------------------------------------------------------------------
-- Benches
---------------------------------------------------------------------------
make["@table"] = function(bag)
	box(bag, "wood", V(3.5, 2.9, 3.5), V(0, 1.45, 0))
	corners(1.72, 1.72, function(x, z)
		box(bag, "trim", V(0.5, 3.4, 0.5), V(x, 1.7, z))
	end)
	box(bag, "pale", V(4, 0.5, 4), V(0, 3.65, 0))
	-- the grid you craft on
	for _, d in { -1.5, -0.5, 0.5, 1.5 } do
		box(bag, "trim", V(0.1, 0.06, 3.1), V(d, 3.92, 0))
		box(bag, "trim", V(3.1, 0.06, 0.1), V(0, 3.92, d))
	end
	-- a hammer hung on the front, a saw on the side
	box(bag, "bark", V(0.24, 1.7, 0.2), V(-0.7, 1.6, -1.85))
	box(bag, "iron", V(1, 0.45, 0.4), V(-0.7, 2.5, -1.9))
	box(bag, "steel", V(0.1, 0.6, 1.7), V(1.8, 1.7, 0.2))
	box(bag, "bark", V(0.2, 0.8, 0.5), V(1.82, 1.8, -0.9))
end

make["@machine"] = function(bag)
	box(bag, "dark", V(3.8, 2.9, 3.4), V(0, 1.45, 0))
	corners(1.75, 1.55, function(x, z)
		box(bag, "gold", V(0.45, 3.1, 0.45), V(x, 1.55, z))
	end)
	box(bag, "steel", V(4, 0.45, 3.8), V(0, 3.2, 0))
	-- gears on the front
	tube(bag, "gold", 1.7, 0.3, V(-0.6, 1.5, -1.8), V(90, 0, 0), { role = "spin" })
	for i = 0, 3 do
		box(bag, "gold", V(0.35, 2.1, 0.28), V(-0.6, 1.5, -1.8), V(0, 0, i * 45), { role = "spin" })
	end
	tube(bag, "dark", 0.6, 0.4, V(-0.6, 1.5, -1.85), V(90, 0, 0))
	tube(bag, "white", 0.8, 0.2, V(1, 1.9, -1.75), V(90, 0, 0))
	box(bag, "crimson", V(0.08, 0.4, 0.06), V(1.08, 2, -1.88), V(0, 0, -35))
	-- a vice and a lamp on top
	box(bag, "iron", V(1, 0.5, 0.35), V(-1.1, 3.65, -0.4))
	box(bag, "iron", V(1, 0.5, 0.35), V(-1.1, 3.65, 0.3))
	tube(bag, "gold", 0.2, 1.4, V(-1.1, 3.7, -0.8), V(90, 0, 0))
	tube(bag, "dark", 0.22, 0.7, V(1.3, 3.7, 0.9))
	ball(bag, "hot", 0.6, V(1.3, 4.1, 0.9), { light = WARM })
end

make["@startable"] = function(bag)
	box(bag, "stone", V(3.8, 0.5, 3.8), V(0, 0.25, 0))
	tube(bag, "violet", 1.6, 2.2, V(0, 1.6, 0))
	for i = 0, 3 do
		local a = i * 90
		local at = CFrame.Angles(0, math.rad(a), 0) * V(0, 1.6, 1)
		box(bag, "gold", V(0.35, 2.4, 0.35), at, V(0, a, 0))
	end
	box(bag, "violet", V(3.9, 0.5, 3.9), V(0, 2.9, 0))
	box(bag, "gold", V(4, 0.2, 4), V(0, 2.6, 0))
	tube(bag, "black", 3, 0.1, V(0, 3.18, 0))
	tube(bag, "mauve", 2.4, 0.12, V(0, 3.2, 0))
	tube(bag, "black", 2.1, 0.14, V(0, 3.21, 0))
	-- the star over it: two crossed cubes
	for _, turn in { V(45, 0, 35), V(0, 45, 45) } do
		box(bag, "lit", V(0.62, 0.62, 0.62), V(0, 4.3, 0), turn, {
			role = "bob",
			light = if turn.X ~= 0
				then { color = "#C9A6FF", range = 18, brightness = 1.4 }
				else nil,
		})
	end
end

---------------------------------------------------------------------------
-- Light and furniture
---------------------------------------------------------------------------
make["@torch"] = function(bag, _, around)
	local first = #bag + 1
	box(bag, "bark", V(0.42, 2, 0.42), V(0, 1, 0), nil, { ghost = true })
	box(bag, "dark", V(0.56, 0.35, 0.56), V(0, 2.05, 0), nil, { ghost = true })
	ball(bag, "fire", 0.78, V(0, 2.45, 0), { role = "flame", light = FIRE, ghost = true })
	ball(bag, "hot", 0.46, V(0, 2.7, 0), { role = "flame", ghost = true })
	if around.wall then
		-- leaning out from the wall behind it
		local lean = CFrame.new(0, 0.9, 1.75) * CFrame.Angles(math.rad(-24), 0, 0)
		for i = first, #bag do
			bag[i].cf = lean * bag[i].cf
		end
	end
end

make["@lamp"] = function(bag, state)
	box(
		bag,
		if state.on then "lit" else "unlit",
		V(3.4, 3.4, 3.4),
		V(0, 2, 0),
		nil,
		painted({ role = "glow", light = if state.on then WARM else nil })
	)
	corners(1.75, 1.75, function(x, z)
		box(bag, "dark", V(0.5, 4, 0.5), V(x, 2, z))
	end)
	for _, y in { 0.25, 3.75 } do
		for _, d in { -1.75, 1.75 } do
			box(bag, "dark", V(3, 0.5, 0.5), V(0, y, d))
			box(bag, "dark", V(0.5, 0.5, 3), V(d, y, 0))
		end
	end
end

make["@campfire"] = function(bag, state)
	for i = 0, 7 do
		local a = i * 45
		local at = CFrame.Angles(0, math.rad(a), 0) * V(0, 0.3, 1.5)
		box(bag, "stone", V(1, 0.65, 0.75), at, V(0, a, 6))
	end
	for i = 0, 2 do
		tube(bag, "bark", 0.5, 2.5, V(0, 0.65, 0), V(68, i * 60, 0))
	end
	tube(bag, if state.on then "ember" else "black", 1.8, 0.15, V(0, 0.1, 0), nil, { ghost = true })
	if state.on then
		ball(bag, "fire", 1.35, V(0, 1.2, 0), { role = "flame", light = FIRE, ghost = true })
		ball(bag, "fire", 0.9, V(0.35, 1.7, 0.2), { role = "flame", ghost = true })
		ball(bag, "hot", 0.75, V(-0.1, 1.6, -0.25), { role = "flame", ghost = true })
	end
end

make["@chair"] = function(bag)
	corners(1.05, 1.05, function(x, z)
		box(bag, "trim", V(0.35, 1.7, 0.35), V(x, 0.85, z))
	end)
	box(bag, "wood", V(2.6, 0.35, 2.6), V(0, 1.85, 0), nil, PAINT)
	for _, x in { -1.05, 1.05 } do
		box(bag, "trim", V(0.35, 2, 0.35), V(x, 3, 1.05))
	end
	box(bag, "wood", V(1.9, 0.9, 0.25), V(0, 3.3, 1.05), nil, PAINT)
end

make["@desk"] = function(bag)
	corners(1.6, 1.6, function(x, z)
		box(bag, "trim", V(0.45, 2.7, 0.45), V(x, 1.35, z))
	end)
	box(bag, "wood", V(4, 0.4, 4), V(0, 2.9, 0), nil, PAINT)
end

make["@bed"] = function(bag)
	box(bag, "wood", V(3.8, 0.9, 11.6), V(0, 0.95, 0))
	corners(1.7, 5.6, function(x, z)
		box(bag, "trim", V(0.5, 1.9, 0.5), V(x, 0.95, z))
	end)
	box(bag, "wood", V(3.8, 2.4, 0.4), V(0, 1.9, 5.7))
	box(bag, "white", V(3.5, 0.6, 11), V(0, 1.7, 0))
	box(bag, "red", V(3.65, 0.65, 7.6), V(0, 1.72, -1.6), nil, PAINT)
	box(bag, "cloth", V(3.7, 0.7, 0.9), V(0, 1.73, 2.5))
	box(bag, "white", V(2.8, 0.6, 1.7), V(0, 2.2, 4.3), V(8, 0, 0))
end

make["@shelf"] = function(bag)
	box(bag, "wood", V(4, 4, 0.4), V(0, 2, 1.3))
	for _, x in { -1.8, 1.8 } do
		box(bag, "trim", V(0.4, 4, 3), V(x, 2, 0))
	end
	for _, y in { 0.2, 2, 3.8 } do
		box(bag, "pale", V(3.2, 0.4, 2.8), V(0, y, -0.1))
	end
	local covers = { "crimson", "navy", "green", "amber", "violet", "crimson", "navy" }
	for row = 0, 1 do
		for i = 0, 6 do
			local tall = 1 + ((i * 3 + row * 2) % 4) * 0.12
			box(
				bag,
				covers[(i + row * 3) % 7 + 1],
				V(0.38, tall, 1.6),
				V(-1.32 + i * 0.44, 0.4 + row * 1.8 + tall / 2, -0.3)
			)
		end
	end
end

make["@planter"] = function(bag, state)
	box(bag, "wood", V(3.6, 1.4, 3.6), V(0, 0.7, 0))
	corners(1.75, 1.75, function(x, z)
		box(bag, "trim", V(0.45, 1.6, 0.45), V(x, 0.8, z))
	end)
	box(bag, "soil", V(3.2, 0.2, 3.2), V(0, 1.42, 0))
	local bloom = ({ "crimson", "amber", "pink", "white", "violet" })[state.var % 5 + 1]
	for i, at in { V(-0.9, 0, -0.8), V(0.8, 0, -0.5), V(-0.3, 0, 0.7), V(1, 0, 1), V(-1.1, 0, 0.9) } do
		local tall = 1.1 + (i * 7 % 5) * 0.16
		box(bag, "green", V(0.14, tall, 0.14), at + V(0, 1.5 + tall / 2, 0), nil, { ghost = true })
		box(
			bag,
			"green",
			V(0.7, 0.1, 0.25),
			at + V(0.1, 1.9, 0),
			V(0, i * 70, 20),
			{ ghost = true }
		)
		local top = at + V(0, 1.55 + tall, 0)
		if state.var % 5 == 1 then
			-- sunflower: a wide disc and a brown middle
			tube(bag, bloom, 0.95, 0.12, top, V(60, 0, 0), { ghost = true })
			tube(bag, "soil", 0.45, 0.2, top, V(60, 0, 0), { ghost = true })
		elseif state.var % 5 == 0 then
			-- tulip
			tube(bag, bloom, 0.5, 0.6, top, nil, { ghost = true })
		else
			for p = 0, 2 do
				box(
					bag,
					bloom,
					V(0.75, 0.16, 0.28),
					top,
					V(0, p * 60 + i * 20, 0),
					{ ghost = true }
				)
			end
			ball(bag, "amber", 0.26, top + V(0, 0.08, 0), { ghost = true })
		end
	end
end

make["@stand"] = function(bag)
	box(bag, "brick", V(3.4, 0.6, 3.4), V(0, 0.3, 0))
	box(bag, "brick", V(2.4, 1.2, 2.4), V(0, 1.2, 0))
	box(bag, "gold", V(3, 0.35, 3), V(0, 1.95, 0))
	box(bag, "glass", V(2.6, 2.3, 2.6), V(0, 3.2, 0))
	box(bag, "red", V(2.3, 0.1, 2.3), V(0, 2.17, 0))
	box(bag, "white", V(1.3, 1.3, 1.3), V(0, 3.15, 0), nil, { role = "show" })
end

---------------------------------------------------------------------------
-- Doors and switches
---------------------------------------------------------------------------
make["@door"] = function(bag, state)
	local first = #bag + 1
	box(bag, "wood", V(3.9, 7.9, 0.45), V(0, 3.97, 0), nil, PAINT)
	for _, y in { 0.45, 4, 7.5 } do
		box(bag, "trim", V(3.5, 0.6, 0.62), V(0, y, 0))
	end
	for _, y in { 1.5, 6.3 } do
		box(bag, "dark", V(1.7, 0.35, 0.68), V(-1.05, y, 0))
	end
	ball(bag, "gold", 0.42, V(1.45, 3.5, -0.45))
	ball(bag, "gold", 0.42, V(1.45, 3.5, 0.45))
	if state.on then
		swing(bag, first, V(-1.78, 0, 0), 90)
	end
end

make["@gate"] = function(bag, state)
	for _, x in { -1.75, 1.75 } do
		box(bag, "trim", V(0.5, 3.6, 0.5), V(x, 1.8, 0))
	end
	for side = -1, 1, 2 do
		local first = #bag + 1
		for _, y in { 1.1, 2.7 } do
			box(bag, "wood", V(1.45, 0.5, 0.3), V(side * 0.75, y, 0), nil, PAINT)
		end
		box(bag, "wood", V(0.4, 2.1, 0.32), V(side * 0.25, 1.9, 0), nil, PAINT)
		if state.on then
			swing(bag, first, V(side * 1.5, 0, 0), -side * 88)
		end
	end
end

make["@lever"] = function(bag, state, around)
	local first = #bag + 1
	box(bag, "stone", V(1.4, 0.4, 1.9), V(0, 0.2, 0), nil, { ghost = true })
	box(
		bag,
		"bark",
		V(0.3, 1.9, 0.3),
		V(0, 0.95, if state.on then -0.55 else 0.55),
		V(if state.on then -36 else 36, 0, 0),
		{ ghost = true }
	)
	ball(
		bag,
		if state.on then "ember" else "crimson",
		0.55,
		V(0, 1.75, if state.on then -1.1 else 1.1),
		{ ghost = true }
	)
	if around.wall then
		local up = CFrame.new(0, 2, 2) * CFrame.Angles(math.rad(-90), 0, 0)
		for i = first, #bag do
			bag[i].cf = up * bag[i].cf
		end
	end
end

make["@plate"] = function(bag, state)
	box(bag, "dark", V(3.4, 0.14, 3.4), V(0, 0.07, 0), nil, { ghost = true })
	box(bag, "stone", V(3, 0.3, 3), V(0, if state.on then 0.08 else 0.22, 0), nil, { ghost = true })
end

make["@wire"] = function(bag, _, around)
	local links = around.links or {}
	tube(bag, "ember", 0.7, 0.16, V(0, 0.1, 0), nil, { ghost = true })
	for i, way in { V(1, 0, 0), V(-1, 0, 0), V(0, 0, 1), V(0, 0, -1) } do
		if links[i] then
			local size = if way.X ~= 0 then V(2, 0.12, 0.3) else V(0.3, 0.12, 2)
			box(bag, "ember", size, way + V(0, 0.08, 0), nil, { ghost = true })
		end
	end
end

make["@bell"] = function(bag)
	for _, x in { -1.5, 1.5 } do
		box(bag, "trim", V(0.45, 3.8, 0.45), V(x, 1.9, 0))
		box(bag, "trim", V(0.8, 0.4, 1.8), V(x, 0.2, 0))
	end
	box(bag, "trim", V(3.6, 0.45, 0.5), V(0, 3.75, 0))
	tube(bag, "gold", 1.2, 0.9, V(0, 2.95, 0), nil, { role = "ring" })
	tube(bag, "gold", 1.6, 0.6, V(0, 2.3, 0), nil, { role = "ring" })
	tube(bag, "gold", 2, 0.3, V(0, 1.9, 0), nil, { role = "ring" })
	ball(bag, "dark", 0.55, V(0, 1.65, 0), { role = "ring" })
end

-- the note a block is tuned to, from low to high
local TONES =
	{ "#C93B3B", "#E8842C", "#F2C935", "#8CC63E", "#2C9C95", "#5DB9EE", "#3558C8", "#7E45C0" }
Models.TONES = TONES

make["@note"] = function(bag, state)
	box(bag, "wood", V(4, 4, 4), V(0, 2, 0))
	corners(1.85, 1.85, function(x, z)
		box(bag, "trim", V(0.36, 4.06, 0.36), V(x, 2, z))
	end)
	tube(bag, "black", 2.6, 0.12, V(0, 4.02, 0))
	for _, z in { -2.03, 2.03 } do
		tube(bag, "black", 2.2, 0.1, V(0, 2, z), V(90, 0, 0))
	end
	-- a dot a tone: the ones up to its own lit in its colour
	for i = 0, 7 do
		local a = math.rad(i * 45)
		local lit = i <= state.var
		tube(
			bag,
			if lit then TONES[state.var + 1] else "unlit",
			0.34,
			0.1,
			V(math.sin(a) * 0.85, 4.08, -math.cos(a) * 0.85)
		)
	end
end

---------------------------------------------------------------------------
-- Getting about
---------------------------------------------------------------------------
make["@bounce"] = function(bag)
	corners(1.6, 1.6, function(x, z)
		box(bag, "dark", V(0.5, 1.4, 0.5), V(x, 0.7, z))
	end)
	for _, d in { -1.7, 1.7 } do
		box(bag, "steel", V(3.9, 0.4, 0.5), V(0, 1.5, d))
		box(bag, "steel", V(0.5, 0.4, 2.9), V(d, 1.5, 0))
	end
	box(bag, "navy", V(3, 0.2, 3), V(0, 1.55, 0), nil, { role = "bounce" })
	tube(bag, "amber", 1.4, 0.06, V(0, 1.67, 0), nil, { role = "bounce" })
end

-- Two bars meeting in an arrow that points to -Z, lying at height `y`.
local function arrow(bag: Bag, look: string, y: number, z: number, scale: number, role: string?)
	for side = -1, 1, 2 do
		box(
			bag,
			look,
			V(0.45 * scale, 0.06, 1.7 * scale),
			V(side * 0.48 * scale, y, z),
			V(0, side * 45, 0),
			{ role = role }
		)
	end
end

make["@boost"] = function(bag)
	box(bag, "dark", V(4, 0.24, 4), V(0, 0.12, 0))
	box(bag, "steel", V(3.5, 0.1, 3.5), V(0, 0.24, 0))
	for i = 0, 2 do
		arrow(bag, "aqua", 0.32, -0.9 + i * 1.1, 0.9, "chase")
	end
end

make["@belt"] = function(bag)
	box(bag, "black", V(3.3, 0.5, 4), V(0, 0.3, 0))
	for _, x in { -1.8, 1.8 } do
		box(bag, "steel", V(0.4, 0.7, 4), V(x, 0.35, 0))
	end
	for i = 0, 3 do
		box(bag, "dark", V(3.2, 0.08, 0.22), V(0, 0.57, -1.5 + i), nil, { role = "roll" })
	end
	arrow(bag, "amber", 0.62, 0.2, 0.7)
end

make["@elevator"] = function(bag, state)
	box(bag, "steel", V(4, 4, 4), V(0, 2, 0), nil, PAINT)
	corners(1.85, 1.85, function(x, z)
		box(bag, "dark", V(0.4, 4.04, 0.4), V(x, 2, z))
	end)
	tube(bag, "dark", 3.2, 0.1, V(0, 4, 0))
	tube(bag, "aqua", 2.8, 0.12, V(0, 4, 0))
	tube(bag, "black", 2.4, 0.14, V(0, 4, 0))
	arrow(bag, "aqua", 4.08, -0.35, 0.8, nil)
	local _ = state
end

make["@fan"] = function(bag, state)
	box(bag, "dark", V(4, 0.5, 4), V(0, 0.25, 0))
	for _, d in { -1.8, 1.8 } do
		box(bag, "steel", V(4, 0.9, 0.4), V(0, 0.9, d))
		box(bag, "steel", V(0.4, 0.9, 3.2), V(d, 0.9, 0))
	end
	for i = 0, 1 do
		box(bag, "amber", V(3, 0.1, 0.7), V(0, 0.8, 0), V(12, i * 90, 0), {
			role = if state.on then "blade" else nil,
		})
	end
	tube(bag, "gold", 0.8, 0.4, V(0, 0.85, 0))
	for _, d in { -1, 0, 1 } do
		box(bag, "steel", V(0.14, 0.12, 3.4), V(d, 1.28, 0))
	end
end

make["@cannon"] = function(bag)
	box(bag, "wood", V(3, 0.6, 3.6), V(0, 0.9, 0.1))
	for _, x in { -1.6, 1.6 } do
		tube(bag, "trim", 1.8, 0.4, V(x, 0.95, 0.4), V(0, 0, 90))
		tube(bag, "gold", 0.6, 0.5, V(x, 0.95, 0.4), V(0, 0, 90))
	end
	local barrel = V(-48, 0, 0)
	tube(bag, "dark", 2, 3.8, V(0, 3, -0.1), barrel)
	local up = CFrame.Angles(math.rad(-48), 0, 0)
	tube(bag, "gold", 2.3, 0.4, V(0, 3, -0.1) + up * V(0, 1.8, 0), barrel)
	tube(bag, "gold", 2.2, 0.35, V(0, 3, -0.1) + up * V(0, -0.8, 0), barrel)
	tube(bag, "black", 1.6, 0.1, V(0, 3, -0.1) + up * V(0, 1.99, 0), barrel)
end

make["@way"] = function(bag)
	box(bag, "stone", V(3.6, 0.7, 3.6), V(0, 0.35, 0))
	box(bag, "stone", V(2.7, 0.6, 2.7), V(0, 0.95, 0))
	box(bag, "brick", V(1.9, 5, 1.3), V(0, 3.6, 0))
	box(bag, "stone", V(2.3, 0.7, 1.7), V(0, 6.3, 0))
	put(bag, "wedge", "stone", V(1.7, 0.8, 1.15), V(0.58, 7, 0), V(0, -90, 0))
	put(bag, "wedge", "stone", V(1.7, 0.8, 1.15), V(-0.58, 7, 0), V(0, 90, 0))
	tube(bag, "gold", 1.5, 0.2, V(0, 4.6, -0.68), V(90, 0, 0))
	tube(bag, "aqua", 1.1, 0.26, V(0, 4.6, -0.7), V(90, 0, 0), {
		light = { color = "#7FE4F0", range = 16, brightness = 1 },
	})
	tube(bag, "black", 0.5, 0.3, V(0, 4.6, -0.72), V(90, 0, 0))
end

---------------------------------------------------------------------------
-- Shows
---------------------------------------------------------------------------
make["@fountain"] = function(bag, state)
	for i = 0, 7 do
		local a = i * 45
		local at = CFrame.Angles(0, math.rad(a), 0) * V(0, 0.9, 5.2)
		box(bag, "brick", V(4.9, 1.8, 0.9), at, V(0, a, 0))
		local rim = CFrame.Angles(0, math.rad(a), 0) * V(0, 1.95, 5.2)
		box(bag, "stone", V(5.2, 0.35, 1.3), rim, V(0, a, 0))
	end
	tube(bag, "stone", 10.4, 0.4, V(0, 0.2, 0))
	tube(bag, "water", 10, 0.2, V(0, 1.45, 0), nil, { role = "pool", ghost = true })
	tube(bag, "brick", 1.9, 3.4, V(0, 1.7, 0))
	tube(bag, "stone", 4.8, 0.5, V(0, 3.6, 0))
	tube(bag, "stone", 5.2, 0.4, V(0, 3.95, 0))
	tube(bag, "brick", 1.1, 2.2, V(0, 5, 0))
	ball(bag, "gold", 1.2, V(0, 6.4, 0))
	if state.on then
		tube(bag, "water", 4.7, 0.12, V(0, 4.16, 0), nil, { ghost = true })
		tube(bag, "water", 0.5, 1.4, V(0, 7.3, 0), nil, { role = "jet", ghost = true })
		for i = 0, 5 do
			local a = i * 60
			local at = CFrame.Angles(0, math.rad(a), 0) * V(0, 2.75, 2.75)
			box(bag, "water", V(0.8, 2.7, 0.16), at, V(-4, a, 0), { role = "fall", ghost = true })
		end
	end
end

make["@jukebox"] = function(bag, state)
	box(bag, "wood", V(3.8, 3.4, 3.4), V(0, 1.7, 0))
	corners(1.8, 1.6, function(x, z)
		box(bag, "gold", V(0.35, 3.6, 0.35), V(x, 1.8, z))
	end)
	box(bag, "trim", V(4, 0.3, 3.7), V(0, 3.55, 0))
	box(bag, "black", V(2.6, 1.2, 0.2), V(0, 1.2, -1.75))
	for i = 0, 4 do
		box(bag, "gold", V(0.12, 1.1, 0.1), V(-1 + i * 0.5, 1.2, -1.86))
	end
	box(bag, "hot", V(2.6, 0.5, 0.16), V(0, 2.5, -1.76))
	-- 0: quiet, then five songs
	local role = if state.var % 6 > 0 then "spin" else nil
	tube(bag, "black", 2.6, 0.12, V(0, 3.78, 0), nil, { role = role })
	tube(
		bag,
		({ "crimson", "navy", "amber", "green", "violet", "pink" })[state.var % 6 + 1],
		0.9,
		0.14,
		V(0, 3.79, 0),
		nil,
		{ role = role }
	)
	box(bag, "steel", V(0.14, 0.1, 1.5), V(1.1, 3.95, -0.5), V(0, 28, 0))
end

make["@firework"] = function(bag)
	box(bag, "wood", V(3, 0.8, 3), V(0, 0.4, 0))
	for i, at in { V(-0.8, 0, -0.8), V(0.8, 0, -0.8), V(-0.8, 0, 0.8), V(0.8, 0, 0.8) } do
		tube(bag, if i % 2 == 1 then "crimson" else "white", 0.95, 2.4, at + V(0, 2, 0), nil, {
			paint = i % 2 == 1,
		})
		tube(bag, "black", 0.7, 0.1, at + V(0, 3.17, 0))
		tube(bag, "gold", 1.05, 0.2, at + V(0, 1.1, 0))
	end
end

make["@party"] = function(bag, state)
	box(bag, "black", V(4, 3.7, 4), V(0, 1.85, 0))
	for x = 0, 1 do
		for z = 0, 1 do
			box(
				bag,
				if state.on then "aqua" else "unlit",
				V(1.8, 0.3, 1.8),
				V(x * 2 - 1, 3.86, z * 2 - 1),
				nil,
				{ role = if state.on then "disco" else nil }
			)
		end
	end
end

-- 0: sunrise, then noon, sunset and night
make["@dial"] = function(bag, state)
	tube(bag, "stone", 3.8, 0.5, V(0, 0.25, 0))
	tube(bag, "brick", 1.4, 2, V(0, 1.4, 0))
	tube(bag, "stone", 3.4, 0.4, V(0, 2.6, 0))
	tube(bag, "gold", 3, 0.1, V(0, 2.83, 0))
	local spots = { "pink", "hot", "crimson", "navy" }
	for i, look in spots do
		local a = math.rad((i - 1) * 90)
		tube(
			bag,
			look,
			if state.var == i - 1 then 0.85 else 0.45,
			0.16,
			V(math.sin(a) * 1.05, 2.86, -math.cos(a) * 1.05)
		)
	end
	put(bag, "wedge", "gold", V(0.2, 1.3, 1.3), V(0, 3.45, 0), V(0, 180 - state.var * 90, 0))
end

make["@beacon"] = function(bag, state)
	box(bag, "dark", V(4, 0.8, 4), V(0, 0.4, 0))
	corners(1.75, 1.75, function(x, z)
		box(bag, "gold", V(0.5, 3.2, 0.5), V(x, 2.2, z))
	end)
	box(bag, "glass", V(3.2, 2.8, 3.2), V(0, 2.2, 0))
	box(bag, "dark", V(4, 0.4, 4), V(0, 3.8, 0))
	box(
		bag,
		if state.on then "aqua" else "unlit",
		V(1.4, 1.4, 1.4),
		V(0, 2.1, 0),
		V(35, 45, 0),
		painted({
			role = "bob",
			light = if state.on then { color = "#9FE8F5", range = 30, brightness = 1.6 } else nil,
		})
	)
end

-- 0: rain, then snow, petals and clear
make["@weather"] = function(bag, state)
	box(bag, "steel", V(3.6, 2.4, 3.6), V(0, 1.2, 0))
	corners(1.75, 1.75, function(x, z)
		box(bag, "gold", V(0.4, 2.6, 0.4), V(x, 1.3, z))
	end)
	tube(bag, "dark", 2.6, 0.5, V(0, 2.6, 0))
	put(bag, "egg", "glass", V(2.8, 2.6, 2.8), V(0, 3.6, 0))
	local look = ({ "sky", "white", "pink", "hot" })[state.var % 4 + 1]
	if state.var % 4 == 3 then
		ball(bag, "hot", 1, V(0, 3.6, 0), { role = "bob" })
	else
		for i, at in { V(-0.45, 3.7, 0), V(0.4, 3.75, 0.1), V(0, 3.95, -0.05) } do
			ball(bag, "white", 0.85 + i * 0.05, at, { role = "bob" })
		end
		for i = 0, 2 do
			ball(bag, look, 0.2, V(-0.5 + i * 0.5, 3 + i % 2 * 0.2, 0))
		end
	end
	tube(bag, "white", 1.4, 0.2, V(0, 1.3, -1.8), V(90, 0, 0))
	tube(bag, look, 0.9, 0.24, V(0, 1.3, -1.82), V(90, 0, 0))
end

make["@gravity"] = function(bag, state)
	box(bag, "dark", V(4, 0.6, 4), V(0, 0.3, 0))
	corners(1.6, 1.6, function(x, z)
		box(bag, "violet", V(0.6, 2.6, 0.6), V(x, 1.9, z), V(z * 6, 0, -x * 6))
	end)
	ball(bag, if state.on then "mauve" else "violet", 1.7, V(0, 2.4, 0), {
		role = "bob",
		light = if state.on then { color = "#B98AF5", range = 20, brightness = 1.4 } else nil,
	})
	for i = 0, 1 do
		for k = 0, 7 do
			local a = k * 45
			local ring = CFrame.new(0, 2.4, 0)
				* CFrame.Angles(math.rad(25 - i * 60), 0, math.rad(20 + i * 35))
				* CFrame.Angles(0, math.rad(a), 0)
				* CFrame.new(0, 0, 1.45 + i * 0.25)
			local piece = box(bag, "gold", V(1.35, 0.16, 0.2), V(0, 0, 0), nil, { role = "spin" })
			piece.cf = ring
		end
	end
end

make["@star"] = function(bag, state)
	tube(bag, "dark", 9, 0.6, V(0, 0.3, 0))
	tube(bag, "gold", 9.4, 0.3, V(0, 0.6, 0))
	tube(bag, "black", 8.4, 0.2, V(0, 0.72, 0))
	corners(3.6, 3.6, function(x, z)
		box(bag, "gold", V(0.7, 2.6, 0.7), V(x * 0.8, 1.6, z * 0.8), V(-z * 5, 0, x * 5))
	end)
	if state.on then
		ball(bag, "hot", 3.4, V(0, 6, 0), {
			role = "sun",
			light = { color = "#FFD98A", range = 60, brightness = 3 },
		})
		ball(bag, "navy", 0.9, V(3.4, 6, 0), { role = "planet" })
		ball(bag, "crimson", 0.65, V(0, 6, 4.3), { role = "planet" })
		ball(bag, "green", 0.8, V(-5.1, 6, 0), { role = "planet" })
	else
		ball(bag, "unlit", 1.4, V(0, 6, 0), { role = "sun" })
	end
end

---------------------------------------------------------------------------
-- Spawners
---------------------------------------------------------------------------
make["@nest"] = function(bag)
	box(bag, "wood", V(3.8, 0.7, 3.8), V(0, 0.35, 0))
	for i = 0, 7 do
		local a = i * 45
		local at = CFrame.Angles(0, math.rad(a), 0) * V(0, 1, 1.35)
		box(bag, "bark", V(1.35, 0.75, 0.6), at, V(10, a, 5))
	end
	tube(bag, "amber", 2.4, 0.3, V(0, 0.8, 0))
	for i, at in { V(-0.4, 1.15, 0.2), V(0.45, 1.15, 0.1), V(0, 1.15, -0.45) } do
		put(bag, "egg", ({ "white", "paper", "sky" })[i], V(0.65, 0.9, 0.65), at)
	end
end

local function spawner(bag: Bag, body: string, trim: string, glow: string)
	box(bag, body, V(3.8, 0.7, 3.8), V(0, 0.35, 0))
	box(bag, body, V(3.8, 0.5, 3.8), V(0, 3.7, 0))
	corners(1.65, 1.65, function(x, z)
		box(bag, trim, V(0.5, 2.8, 0.5), V(x, 2.1, z))
	end)
	for _, d in { -0.6, 0.6 } do
		for _, s in { -1.65, 1.65 } do
			box(bag, trim, V(0.2, 2.8, 0.2), V(d, 2.1, s))
			box(bag, trim, V(0.2, 2.8, 0.2), V(s, 2.1, d))
		end
	end
	tube(bag, glow, 1.9, 0.16, V(0, 0.76, 0), nil, {
		light = { color = LOOKS[glow].color, range = 12, brightness = 0.9 },
	})
end

make["@villager"] = function(bag, state)
	spawner(bag, "brick", "trim", "hot")
	-- the trade: smith, farmer, mage or sailor, by the hat inside
	local hat = ({ "dark", "amber", "violet", "navy" })[state.var % 4 + 1]
	box(bag, "paper", V(0.8, 0.8, 0.8), V(0, 1.9, 0), nil, { role = "spin" })
	tube(bag, hat, 1.2, 0.14, V(0, 2.35, 0), nil, { role = "spin" })
	tube(bag, hat, 0.75, 0.5, V(0, 2.6, 0), nil, { role = "spin" })
end

make["@golem"] = function(bag, state)
	spawner(bag, "stone", "dark", "ember")
	local rock = ({ "stone", "dark", "gold" })[state.var % 3 + 1]
	box(bag, rock, V(0.9, 0.9, 0.6), V(0, 1.75, 0), nil, { role = "spin" })
	box(bag, rock, V(0.55, 0.5, 0.5), V(0, 2.45, 0), nil, { role = "spin" })
end

-- red, green, blue and gold
Models.DRAGONS = { "#B8403A", "#4A8C4E", "#3E63B8", "#E0AE3C" }

make["@dragon"] = function(bag, state)
	spawner(bag, "violet", "gold", "mauve")
	put(
		bag,
		"egg",
		({ "crimson", "green", "navy", "amber" })[state.var % 4 + 1],
		V(1.3, 1.8, 1.3),
		V(0, 1.8, 0),
		nil,
		{ role = "bob" }
	)
end

---------------------------------------------------------------------------
-- Ships: their middle over the cell, bow to -Z
---------------------------------------------------------------------------
-- Half a pointed bow lying flat: `side` 1 for the right half.
local function bow(
	bag: Bag,
	look: string,
	side: number,
	wide: number,
	tall: number,
	long: number,
	at: Vector3
)
	local piece = put(bag, "wedge", look, V(tall, wide, long), at)
	piece.cf = CFrame.fromMatrix(
		at + V(side * wide / 2, 0, -long / 2),
		V(0, -side, 0),
		V(side, 0, 0),
		V(0, 0, 1)
	)
end

type Hull = {
	wide: number,
	long: number, -- without the bow
	bow: number,
	deck: number, -- the deck's height
	rail: number, -- up from the deck
	look: string,
	trim: string,
}

-- A boat's body: keel, hull stepped out to the deck, rails and a bow.
local function hull(bag: Bag, h: Hull)
	local back = h.bow / 2 -- everything sits forward of the middle by half its bow
	local steps = { { 0.45, 0, 0.35 }, { 0.75, 0.35, 0.4 }, { 1, 0.75, 0.25 } }
	for _, step in steps do
		local wide, tall = h.wide * step[1], h.deck * step[3]
		local y = h.deck * step[2] + tall / 2
		box(bag, h.look, V(wide, tall, h.long), V(0, y, back))
		for side = -1, 1, 2 do
			bow(bag, h.look, side, wide / 2, tall, h.bow * step[1], V(0, y, back - h.long / 2))
		end
	end
	for side = -1, 1, 2 do
		local x = side * (h.wide / 2 - 0.25)
		box(bag, h.trim, V(0.5, h.rail * 0.3, h.long), V(x, h.deck + h.rail * 0.85, back))
		for i = 0, math.floor(h.long / 4) do
			local z = back - h.long / 2 + 0.3 + i * (h.long - 0.6) / math.floor(h.long / 4)
			box(bag, h.trim, V(0.45, h.rail * 0.8, 0.45), V(x, h.deck + h.rail * 0.4, z))
		end
		-- the bow's rails, meeting at its tip
		local reach = math.sqrt((h.wide / 2) ^ 2 + h.bow ^ 2)
		box(
			bag,
			h.trim,
			V(0.5, h.rail * 0.3, reach),
			V(side * h.wide / 4, h.deck + h.rail * 0.85, back - h.long / 2 - h.bow / 2),
			V(0, side * math.deg(math.atan2(h.wide / 2, h.bow)), 0)
		)
	end
	box(bag, h.trim, V(h.wide, h.rail, 0.5), V(0, h.deck + h.rail / 2, back + h.long / 2 - 0.25))
end

-- A square sail on its yards, bellied out forward.
local function sail(
	bag: Bag,
	look: string,
	wide: number,
	tall: number,
	at: Vector3,
	paint: boolean?
)
	for i = -1, 1 do
		box(
			bag,
			look,
			V(wide, tall / 3 + 0.15, 0.25),
			at + V(0, i * tall / 3, if i == 0 then -0.95 else -0.5),
			V(i * 22, 0, 0),
			{ paint = paint }
		)
	end
	for _, y in { -tall / 2, tall / 2 } do
		tube(bag, "trim", 0.4, wide + 1, at + V(0, y, 0), V(0, 0, 90))
	end
end

local function engine(bag: Bag, at: Vector3, size: number, glow: string)
	tube(bag, "dark", size, size * 1.6, at, V(90, 0, 0))
	tube(bag, "gold", size * 1.15, size * 0.25, at + V(0, 0, -size * 0.6), V(90, 0, 0))
	tube(
		bag,
		glow,
		size * 0.75,
		size * 0.2,
		at + V(0, 0, size * 0.75),
		V(90, 0, 0),
		{ role = "engine" }
	)
end

local function helm(bag: Bag, at: Vector3)
	box(bag, "trim", V(0.6, 2, 0.6), at + V(0, 1, 0))
	tube(bag, "wood", 1.8, 0.2, at + V(0, 2.4, 0.4), V(75, 0, 0))
	for i = 0, 2 do
		box(bag, "gold", V(0.16, 0.16, 2.3), at + V(0, 2.42, 0.42), V(-15, 0, 0) + V(0, i * 60, 0))
	end
end

make["@skiff"] = function(bag)
	hull(
		bag,
		{ wide = 7, long = 11, bow = 6, deck = 1.8, rail = 1.4, look = "wood", trim = "trim" }
	)
	helm(bag, V(0, 1.8, -0.6))
	box(bag, "wood", V(3.4, 0.4, 1.8), V(0, 2.8, 5.6))
	box(bag, "wood", V(3.4, 1.8, 0.35), V(0, 3.7, 6.5))
	for side = -1, 1, 2 do
		engine(bag, V(side * 4, 1.6, 5.5), 1.6, "aqua")
	end
	tube(bag, "gold", 0.3, 1.6, V(0, 3, -7.6))
	ball(bag, "hot", 0.7, V(0, 4, -7.6), { light = WARM })
end

make["@skyship"] = function(bag)
	hull(bag, { wide = 13, long = 20, bow = 11, deck = 4, rail = 2, look = "wood", trim = "trim" })
	-- the raised stern with the wheel on it
	box(bag, "wood", V(12.6, 2.6, 6), V(0, 5.3, 12.3))
	for i = 0, 2 do
		box(bag, "pale", V(3, 0.65 * (i + 1), 0.8), V(-3.8, 4 + 0.33 * (i + 1), 6.8 + i * 0.8))
	end
	helm(bag, V(0, 6.6, 10.4))
	box(bag, "trim", V(12.6, 1.8, 0.5), V(0, 7.5, 15.2))
	-- two masts
	tube(bag, "bark", 1.1, 17, V(0, 12, 1))
	sail(bag, "cloth", 13, 7, V(0, 13.5, 0), true)
	tube(bag, "bark", 0.9, 12, V(0, 9.6, -7))
	sail(bag, "cloth", 9, 5, V(0, 11.5, -7.8), true)
	box(bag, "red", V(3.4, 1.5, 0.15), V(1.8, 19.4, 1), V(0, 8, 0), PAINT)
	tube(bag, "trim", 2.8, 1, V(0, 18, 1))
	for side = -1, 1, 2 do
		-- fins that hold it up
		box(bag, "red", V(5.4, 0.3, 6), V(side * 8.6, 3, 5), V(0, side * -14, side * 12), PAINT)
		box(bag, "gold", V(5.6, 0.45, 0.45), V(side * 8.6, 3.1, 2.1), V(0, side * -14, side * 12))
		engine(bag, V(side * 4, 1.8, 16.2), 2, "aqua")
		ball(bag, "hot", 1, V(side * 6, 8.9, 15.2), { light = if side == 1 then WARM else nil })
	end
	tube(bag, "gold", 0.6, 5, V(0, 5.6, -16.5), V(-70, 0, 0))
end

make["@airship"] = function(bag)
	hull(
		bag,
		{ wide = 16, long = 28, bow = 14, deck = 5, rail = 2.2, look = "steel", trim = "gold" }
	)
	-- the balloon and its bands
	put(bag, "egg", "red", V(24, 15, 50), V(0, 20.5, 0), nil, PAINT)
	for _, z in { -14, 0, 14 } do
		local across = 24.6 * math.sqrt(1 - (z / 25) ^ 2)
		local tall = 15.4 * math.sqrt(1 - (z / 25) ^ 2)
		put(bag, "egg", "gold", V(across, tall, 1.4), V(0, 20.5, z))
	end
	put(bag, "egg", "gold", V(7, 5, 7), V(0, 20.5, -23))
	for side = -1, 1, 2 do
		for _, z in { -8, 4, 16 } do
			tube(bag, "dark", 0.4, 10, V(side * 7.4, 10.4, z), V(0, 0, side * 6))
		end
		-- tail fins
		box(bag, "red", V(7, 0.6, 7), V(side * 7, 20.5, 21), V(0, side * -20, 0), PAINT)
		-- engines on arms, with propellers
		box(bag, "dark", V(5, 0.7, 1.4), V(side * 10, 5, 12))
		engine(bag, V(side * 12.4, 5, 12), 3, "fire")
		for i = 0, 1 do
			box(
				bag,
				"gold",
				V(0.6, 6, 0.2),
				V(side * 12.4, 5, 8.6),
				V(0, 0, i * 90),
				{ role = "prop" }
			)
		end
		ball(bag, "hot", 1.2, V(side * 7.6, 8.4, -6), { light = if side == 1 then WARM else nil })
	end
	box(bag, "red", V(0.6, 7, 7), V(0, 26, 21), V(-20, 0, 0), PAINT)
	-- the bridge
	box(bag, "steel", V(9, 4.2, 7), V(0, 7.1, 15.5))
	box(bag, "glass", V(9.2, 1.8, 5), V(0, 7.7, 14.8))
	box(bag, "gold", V(9.6, 0.5, 7.6), V(0, 9.4, 15.5))
	helm(bag, V(0, 5, 7.4))
	for side = -1, 1, 2 do
		for _, z in { -4, 2 } do
			tube(bag, "dark", 1.3, 4, V(side * 7.4, 6, z), V(0, 0, side * 80))
			tube(bag, "gold", 1.6, 0.4, V(side * 9.2, 6.3, z), V(0, 0, side * 80))
		end
	end
end

export type Ship = { hull: Vector3, seat: Vector3, speed: number, turn: number }
-- each ship's body (what steers and is as heavy as it all), where its
-- driver stands, how fast it goes and how quickly it comes round
Models.SHIPS = {
	["@skiff"] = { hull = V(7, 3, 17), seat = V(0, 3.2, 1.4), speed = 46, turn = 3 },
	["@skyship"] = { hull = V(13, 6, 31), seat = V(0, 8, 12.4), speed = 64, turn = 1.8 },
	["@airship"] = { hull = V(16, 7, 42), seat = V(0, 6.4, 9.4), speed = 90, turn = 1.4 },
} :: { [string]: Ship }

---------------------------------------------------------------------------
-- What is held and worn
---------------------------------------------------------------------------
make["@painter"] = function(bag)
	box(bag, "bark", V(0.5, 2.4, 0.5), V(0, 1.2, 0))
	box(bag, "steel", V(0.3, 0.9, 0.3), V(0, 2.7, 0))
	box(bag, "steel", V(2.5, 0.3, 0.3), V(0, 3.1, 0))
	tube(bag, "sky", 1.1, 2.2, V(0, 3.6, 0), V(0, 0, 90), PAINT)
end

local function wand(bag: Bag, tip: string, trim: string, size: number)
	box(bag, "bark", V(0.4, 3.2, 0.4), V(0, 1.6, 0))
	box(bag, trim, V(0.6, 0.3, 0.6), V(0, 0.4, 0))
	box(bag, trim, V(0.7, 0.35, 0.7), V(0, 3.1, 0))
	box(bag, tip, V(size, size, size), V(0, 3.4 + size * 0.7, 0), V(35, 45, 0))
end
make["@wand"] = function(bag)
	wand(bag, "aqua", "steel", 0.9)
end
make["@grandwand"] = function(bag)
	wand(bag, "mauve", "gold", 1.2)
	for i = 0, 3 do
		local a = i * 90 + 45
		local at = CFrame.Angles(0, math.rad(a), 0) * V(0, 3.9, 0.95)
		box(bag, "gold", V(0.22, 1.5, 0.22), at, V(-16, a, 0))
	end
end

-- worn on the back: its middle at the back's, facing -Z as you do
make["@glider"] = function(bag)
	for side = -1, 1, 2 do
		box(bag, "red", V(4.6, 0.12, 2.6), V(side * 2.3, 2, 0.8), V(0, side * 14, side * 10))
		box(bag, "trim", V(4.8, 0.2, 0.25), V(side * 2.3, 2, -0.4), V(0, side * 14, side * 10))
	end
	box(bag, "trim", V(0.3, 0.3, 3), V(0, 1.7, 0.8))
end
make["@jetpack"] = function(bag)
	for side = -1, 1, 2 do
		tube(bag, "steel", 0.9, 1.9, V(side * 0.5, 1.5, 0))
		ball(bag, "crimson", 0.9, V(side * 0.5, 2.45, 0))
		tube(bag, "dark", 0.7, 0.4, V(side * 0.5, 0.4, 0))
		tube(bag, "fire", 0.5, 0.1, V(side * 0.5, 0.18, 0), nil, { role = "engine" })
	end
	box(bag, "gold", V(1.2, 0.5, 0.6), V(0, 1.6, 0))
end

---------------------------------------------------------------------------
-- Shapes, for when their meshes (Shared.SandboxSkin) aren't loaded
---------------------------------------------------------------------------
make["@half"] = function(bag)
	box(bag, "wood", V(C, C / 2, C), V(0, C / 4, 0), nil, PAINT)
end
make["@stairs"] = function(bag)
	box(bag, "wood", V(C, C / 2, C), V(0, C / 4, 0), nil, PAINT)
	box(bag, "wood", V(C, C / 2, C / 2), V(0, C * 3 / 4, C / 4), nil, PAINT)
end
make["@fence"] = function(bag, _, around)
	box(bag, "wood", V(1, C, 1), V(0, C / 2, 0), nil, PAINT)
	local links = around.links or {}
	for i, way in { V(1, 0, 0), V(-1, 0, 0), V(0, 0, 1), V(0, 0, -1) } do
		if links[i] then
			for _, y in { 1.5, 3.1 } do
				local size = if way.X ~= 0 then V(1.5, 0.6, 0.4) else V(0.4, 0.6, 1.5)
				box(bag, "wood", size, way * 1.25 + V(0, y, 0), nil, PAINT)
			end
		end
	end
end
make["@ladder"] = function(bag)
	for _, x in { -1.4, 1.4 } do
		box(bag, "wood", V(0.4, C, 0.4), V(x, C / 2, 1.7), nil, PAINT)
	end
	for i = 0, 3 do
		box(bag, "wood", V(2.6, 0.35, 0.3), V(0, 0.5 + i, 1.7), nil, PAINT)
	end
end
-- the crafted blocks, plain
for id, look in
	{
		["@planks"] = "wood",
		["@bricks"] = "brick",
		["@plating"] = "steel",
		["@cloth"] = "cloth",
		["@glass"] = "glass",
		["@tiles"] = "roof",
	}
do
	make[id] = function(bag)
		box(bag, look, V(C, C, C), V(0, C / 2, 0), nil, PAINT)
	end
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
-- What paint makes a thing: a dye's colour or a material's.
function Models.paintColor(paint: string): string
	local dye = Rules.DYE_BY_ID[paint]
	if dye then
		return dye.color
	end
	local material = Config.MATERIAL_BY_ID[paint]
	return if material then material.color else "#FFFFFF"
end

function Models.has(id: string): boolean
	return make[id] ~= nil
end

local FRESH: State = { id = "", on = true, var = 0 }

-- The pieces of an item as its cell has it (nil: as it is shown on a card).
function Models.pieces(id: string, state: State?, around: Around?): { Piece }
	local bag: Bag = {}
	local maker = make[id]
	if maker then
		maker(bag, state or FRESH, around or {})
	end
	return bag
end

local function material(name: string): Enum.Material
	return (Enum.Material :: any)[name]
end

-- Dresses one piece as a part, placed from the thing's foot.
function Models.part(piece: Piece, paint: string?): BasePart
	local part: BasePart
	if piece.shape == "wedge" then
		part = Instance.new("WedgePart")
	else
		part = Instance.new("Part")
	end
	part.Anchored = true
	part.CanTouch = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Size = piece.size
	part.CFrame = piece.cf
	if piece.shape == "ball" then
		(part :: Part).Shape = Enum.PartType.Ball
	elseif piece.shape == "tube" then
		-- a cylinder lies along its X: stood up
		(part :: Part).Shape = Enum.PartType.Cylinder
		part.Size = V(piece.size.Y, piece.size.X, piece.size.Z)
		part.CFrame = piece.cf * CFrame.Angles(0, 0, math.pi / 2)
	elseif piece.shape == "egg" then
		part.CanCollide = false -- its box is far bigger than it
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = part
	end
	local look = LOOKS[piece.look] or { material = "SmoothPlastic", color = piece.look }
	part.Material = material(look.material)
	part.Color = Color3.fromHex(look.color)
	part.Transparency = look.clear or 0
	if look.variant then
		part.MaterialVariant = look.variant
	end
	if paint and piece.paint then
		part.MaterialVariant = ""
		part.Color = Color3.fromHex(Models.paintColor(paint))
	end
	part.CastShadow = look.material ~= "Neon" and not look.clear
	if piece.ghost or piece.role == "show" then
		part.CanCollide = false
	end
	if piece.role then
		part:SetAttribute("Role", piece.role)
	end
	local light = piece.light
	if light then
		local lamp = Instance.new("PointLight")
		lamp.Color = if paint and piece.paint
			then Color3.fromHex(Models.paintColor(paint))
			else Color3.fromHex(light.color)
		lamp.Range = light.range
		lamp.Brightness = light.brightness
		lamp.Shadows = false
		lamp.Parent = part
	end
	return part
end

-- A thing as a Model, its foot at the origin.
function Models.build(id: string, state: State?, around: Around?): Model
	local model = Instance.new("Model")
	model.Name = id
	for i, piece in Models.pieces(id, state, around) do
		local part = Models.part(piece, if state then state.paint else nil)
		part.Name = `P{i}`
		part.Parent = model
	end
	return model
end

-- Where you sit on a thing, from its foot, facing its front.
function Models.seat(id: string): CFrame
	if id == "@bed" then
		return CFrame.new(0, 2.3, 1) * CFrame.Angles(math.rad(80), 0, 0)
	end
	return CFrame.new(0, 2.2, 0)
end

return Models
