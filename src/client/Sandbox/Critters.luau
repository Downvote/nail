--!strict
-- The creatures the sandbox's spawners bring: animals, villagers, stone
-- giants and dragons, built from plain parts. Where each one is comes from
-- the time and the plot alone (Shared.Logic.Critters), so everyone sees
-- them in the same places and nothing is sent.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Models = require(Shared.SandboxModels)
local Plot = require(Shared.Logic.Plot)
local Logic = require(Shared.Logic.Critters)
local World = require(script.Parent.World)

local V = Vector3.new
local touchOnly = UserInputService.TouchEnabled and not UserInputService.MouseEnabled
local MOST = if touchOnly then 24 else 60 -- creatures shown at once
local NEAR = 220 -- studs off a walker still shows
local FAR = 900 -- and a dragon
local EVERY = 0.5 -- seconds between looks at who is near

-- A piece of a creature: `at` from its feet, front to -Z. `limb` swings
-- from `pivot` as it walks, one way or the other; `wing` beats; `lag`
-- follows this many seconds behind (a dragon's neck and tail).
type Bit = {
	size: Vector3,
	at: Vector3,
	look: string,
	shape: string?,
	turn: Vector3?,
	pivot: Vector3?,
	limb: number?,
	wing: number?,
	lag: number?,
}

local function legs(
	x: number,
	front: number,
	back: number,
	tall: number,
	wide: number,
	look: string
): { Bit }
	local out: { Bit } = {}
	for i, spot in { V(-x, 0, front), V(x, 0, front), V(-x, 0, back), V(x, 0, back) } do
		table.insert(out, {
			size = V(wide, tall, wide),
			at = V(spot.X, tall / 2, spot.Z),
			look = look,
			pivot = V(spot.X, tall, spot.Z),
			limb = if i == 1 or i == 4 then 1 else -1,
		})
	end
	return out
end

local function with(bits: { Bit }, more: { Bit }): { Bit }
	for _, bit in more do
		table.insert(bits, bit)
	end
	return bits
end

local function eyes(x: number, y: number, z: number, size: number): { Bit }
	return {
		{ size = V(size, size, 0.08), at = V(-x, y, z), look = "black" },
		{ size = V(size, size, 0.08), at = V(x, y, z), look = "black" },
	}
end

local function hen(): { Bit }
	local out: { Bit } = {
		{ size = V(1.1, 1.1, 1.6), at = V(0, 1.25, 0), look = "white" },
		{ size = V(0.7, 0.9, 0.7), at = V(0, 2.1, -0.75), look = "white" },
		{ size = V(0.4, 0.25, 0.4), at = V(0, 2.05, -1.25), look = "amber" },
		{ size = V(0.2, 0.35, 0.5), at = V(0, 2.7, -0.75), look = "crimson" },
		{ size = V(0.22, 0.3, 0.2), at = V(0, 1.75, -1.15), look = "crimson" },
		{ size = V(0.8, 0.8, 0.3), at = V(0, 1.7, 0.85), look = "white", turn = V(-25, 0, 0) },
	}
	for side = -1, 1, 2 do
		table.insert(out, {
			size = V(0.2, 0.75, 1.1),
			at = V(side * 0.65, 1.3, 0.05),
			look = "paper",
		})
		table.insert(out, {
			size = V(0.18, 0.75, 0.18),
			at = V(side * 0.3, 0.37, 0),
			look = "amber",
			pivot = V(side * 0.3, 0.75, 0),
			limb = side,
		})
	end
	return with(out, eyes(0.36, 2.25, -0.95, 0.14))
end

local function pig(): { Bit }
	return with(
		with({
			{ size = V(1.7, 1.6, 2.7), at = V(0, 1.7, 0.1), look = "pink" },
			{ size = V(1.4, 1.35, 1.1), at = V(0, 1.95, -1.6), look = "pink" },
			{ size = V(0.75, 0.55, 0.25), at = V(0, 1.75, -2.25), look = "#D9689A" },
			{ size = V(0.35, 0.4, 0.15), at = V(-0.5, 2.7, -1.5), look = "#D9689A" },
			{ size = V(0.35, 0.4, 0.15), at = V(0.5, 2.7, -1.5), look = "#D9689A" },
			{ size = V(0.2, 0.2, 0.4), at = V(0, 2.1, 1.6), look = "#D9689A", turn = V(35, 0, 0) },
		}, legs(0.55, -0.8, 0.95, 0.95, 0.5, "#D9689A")),
		eyes(0.45, 2.2, -2.17, 0.18)
	)
end

local function sheep(): { Bit }
	return with(
		with({
			{ size = V(2, 1.8, 2.8), at = V(0, 2.1, 0.1), look = "white" },
			{ size = V(1.1, 0.7, 1), at = V(0, 3.05, -1.3), look = "white" },
			{ size = V(0.95, 1.1, 1), at = V(0, 2.45, -1.75), look = "#5B4A44" },
			{ size = V(0.45, 0.22, 0.3), at = V(-0.68, 2.65, -1.55), look = "#5B4A44" },
			{ size = V(0.45, 0.22, 0.3), at = V(0.68, 2.65, -1.55), look = "#5B4A44" },
			{ size = V(0.6, 0.6, 0.4), at = V(0, 2.4, 1.65), look = "white" },
		}, legs(0.6, -0.8, 0.95, 1.3, 0.4, "#5B4A44")),
		eyes(0.3, 2.65, -2.27, 0.16)
	)
end

local function fox(): { Bit }
	local red = "#D8722F"
	return with(
		with({
			{ size = V(1, 1, 2.2), at = V(0, 1.5, 0.1), look = red },
			{ size = V(1.05, 0.95, 0.9), at = V(0, 2.05, -1.3), look = red },
			{ size = V(0.45, 0.4, 0.6), at = V(0, 1.85, -1.95), look = "white" },
			{ size = V(0.2, 0.18, 0.12), at = V(0, 2, -2.28), look = "black" },
			{ size = V(0.3, 0.5, 0.2), at = V(-0.35, 2.75, -1.2), look = "black" },
			{ size = V(0.3, 0.5, 0.2), at = V(0.35, 2.75, -1.2), look = "black" },
			{ size = V(0.55, 0.55, 1.3), at = V(0, 1.75, 1.7), look = red, turn = V(20, 0, 0) },
			{ size = V(0.45, 0.45, 0.5), at = V(0, 2.05, 2.5), look = "white", turn = V(20, 0, 0) },
		}, legs(0.32, -0.7, 0.9, 1.05, 0.3, "#4A2E22")),
		eyes(0.3, 2.2, -1.77, 0.15)
	)
end

-- a villager's coat and hat by trade: smith, farmer, mage, sailor
local TRADES = {
	{ coat = "#5A4A44", trim = "dark", hat = "dark" },
	{ coat = "green", trim = "amber", hat = "amber" },
	{ coat = "violet", trim = "gold", hat = "violet" },
	{ coat = "navy", trim = "white", hat = "navy" },
}

local function villager(var: number): { Bit }
	local trade = TRADES[var % #TRADES + 1]
	local skin = "#D9A37C"
	local out: { Bit } = {
		{ size = V(1.7, 2.2, 1), at = V(0, 2.9, 0), look = trade.coat },
		{ size = V(1.8, 0.3, 1.1), at = V(0, 2.2, 0), look = trade.trim },
		{ size = V(1.25, 1.25, 1.2), at = V(0, 4.65, 0), look = skin },
		{ size = V(0.28, 0.4, 0.3), at = V(0, 4.5, -0.7), look = "#C58A63" },
		{ size = V(1.9, 0.2, 1.9), at = V(0, 5.3, 0), look = trade.hat },
		{ size = V(1.15, 0.6, 1.15), at = V(0, 5.6, 0), look = trade.hat },
	}
	if var % #TRADES == 2 then
		-- a mage's hat goes up in steps
		table.insert(out, { size = V(0.75, 0.6, 0.75), at = V(0, 6.15, 0.1), look = trade.hat })
		table.insert(out, { size = V(0.4, 0.5, 0.4), at = V(0, 6.65, 0.25), look = trade.trim })
	end
	for side = -1, 1, 2 do
		table.insert(out, {
			size = V(0.7, 1.8, 0.8),
			at = V(side * 0.42, 0.9, 0),
			look = "#4A3A34",
			pivot = V(side * 0.42, 1.8, 0),
			limb = side,
		})
		table.insert(out, {
			size = V(0.55, 1.9, 0.65),
			at = V(side * 1.13, 2.95, 0),
			look = trade.coat,
			pivot = V(side * 1.13, 3.8, 0),
			limb = -side,
		})
		table.insert(out, {
			size = V(0.5, 0.4, 0.55),
			at = V(side * 1.13, 1.85, 0),
			look = skin,
			pivot = V(side * 1.13, 3.8, 0),
			limb = -side,
		})
	end
	return with(out, eyes(0.32, 4.8, -0.6, 0.17))
end

local function golem(var: number): { Bit }
	local rock = ({ "stone", "dark", "gold" })[var % 3 + 1]
	local out: { Bit } = {
		{ size = V(4.4, 3.6, 2.6), at = V(0, 6.2, 0), look = rock },
		{ size = V(3, 1.4, 2), at = V(0, 3.9, 0), look = rock },
		{ size = V(1.9, 1.7, 1.8), at = V(0, 8.7, -0.5), look = rock },
		{ size = V(2.1, 0.4, 0.5), at = V(0, 9.2, -1.3), look = rock },
		{ size = V(0.35, 0.3, 0.1), at = V(-0.45, 8.75, -1.42), look = "hot" },
		{ size = V(0.35, 0.3, 0.1), at = V(0.45, 8.75, -1.42), look = "hot" },
		{ size = V(1.6, 0.35, 1.2), at = V(-1, 8.1, 0.5), look = "leaf" },
		{ size = V(1.2, 0.3, 1), at = V(1.3, 8.1, 0.2), look = "leaf" },
	}
	for side = -1, 1, 2 do
		table.insert(out, {
			size = V(1.3, 3.2, 1.6),
			at = V(side * 0.95, 1.6, 0),
			look = rock,
			pivot = V(side * 0.95, 3.2, 0),
			limb = side,
		})
		table.insert(out, {
			size = V(1.3, 4, 1.4),
			at = V(side * 2.9, 5.4, 0),
			look = rock,
			pivot = V(side * 2.9, 7.4, 0),
			limb = -side,
		})
		table.insert(out, {
			size = V(1.7, 1.4, 1.8),
			at = V(side * 2.9, 3, 0),
			look = rock,
			pivot = V(side * 2.9, 7.4, 0),
			limb = -side,
		})
	end
	return out
end

local function dragon(var: number): { Bit }
	local hide = Models.DRAGONS[var % #Models.DRAGONS + 1]
	local belly = "paper"
	local out: { Bit } = {
		{ size = V(2.4, 2, 3), at = V(0, 0.6, -0.6), look = hide },
		{ size = V(1.6, 1, 2), at = V(0, 0.1, -2.8), look = hide },
		{ size = V(1.4, 0.4, 1.8), at = V(0, -0.6, -2.7), look = belly },
		{ size = V(0.4, 1.4, 0.4), at = V(-0.8, 2, 0.6), look = belly, turn = V(-35, 0, 0) },
		{ size = V(0.4, 1.4, 0.4), at = V(0.8, 2, 0.6), look = belly, turn = V(-35, 0, 0) },
		{ size = V(0.45, 0.45, 0.12), at = V(-0.7, 1, -2.12), look = "hot" },
		{ size = V(0.45, 0.45, 0.12), at = V(0.7, 1, -2.12), look = "hot" },
	}
	-- neck, body and tail, each a little further behind
	local chain = {
		{ 0.13, V(1.7, 1.7, 3.6) },
		{ 0.25, V(2.1, 2.1, 3.8) },
		{ 0.38, V(3.4, 3, 4.4) },
		{ 0.52, V(3.6, 3.2, 4.6) },
		{ 0.66, V(2.8, 2.5, 4.4) },
		{ 0.79, V(2, 1.9, 4.2) },
		{ 0.92, V(1.4, 1.4, 4) },
		{ 1.04, V(0.9, 0.9, 3.8) },
	}
	for i, link in chain do
		local lag, size = link[1] :: number, link[2] :: Vector3
		table.insert(out, { size = size, at = Vector3.zero, look = hide, lag = lag })
		table.insert(out, {
			size = V(0.35, 0.9, 1.3),
			at = V(0, size.Y / 2 + 0.3, 0),
			look = belly,
			lag = lag,
		})
		if i == 3 then
			for side = -1, 1, 2 do
				table.insert(out, {
					size = V(8, 0.3, 4.6),
					at = V(side * 5.4, 1.2, 0.4),
					look = hide,
					lag = lag,
					wing = side,
					pivot = V(side * 1.5, 1.2, 0),
				})
				table.insert(out, {
					size = V(7, 0.25, 3.2),
					at = V(side * 12.4, 1.2, 1),
					look = belly,
					lag = lag,
					wing = side,
					pivot = V(side * 1.5, 1.2, 0),
				})
			end
		end
	end
	table.insert(out, {
		size = V(2.4, 0.3, 2),
		at = V(0, 0, 1.6),
		look = belly,
		lag = 1.1,
		turn = V(0, 45, 0),
	})
	return out
end

local BODIES: { [string]: (number) -> { Bit } } = {
	["@nest"] = function(var)
		return ({ hen, pig, sheep, fox })[var % 4 + 1]()
	end,
	["@villager"] = villager,
	["@golem"] = golem,
	["@dragon"] = dragon,
}

---------------------------------------------------------------------------
-- Showing them
---------------------------------------------------------------------------
type Living = {
	site: World.Site,
	home: number,
	nth: number,
	id: string,
	var: number,
	speed: number,
	flies: boolean,
	bits: { Bit },
	turns: { CFrame }, -- each bit from its creature's feet, at rest
	parts: { BasePart },
	round: number,
	path: { number },
	keep: boolean,
}

local living: { [string]: Living } = {}
local folder: Folder
local sinceLook = math.huge
local parts: { BasePart } = {}
local frames: { CFrame } = {}

local function drop(key: string)
	local one = living[key]
	living[key] = nil
	for _, part in one.parts do
		part:Destroy()
	end
end

local function bring(
	key: string,
	site: World.Site,
	home: number,
	nth: number,
	id: string,
	var: number
)
	local bits = BODIES[id](var)
	local kind = Logic.KINDS[id]
	local made: { BasePart }, turns: { CFrame } = {}, {}
	for i, bit in bits do
		local turn = bit.turn
		local cf = CFrame.new(bit.at)
		if turn then
			cf *= CFrame.Angles(math.rad(turn.X), math.rad(turn.Y), math.rad(turn.Z))
		end
		local part =
			Models.part({ shape = "box", size = bit.size, cf = cf, look = bit.look } :: any)
		part.Name = id
		part.CanCollide = false
		part.CanQuery = false
		if touchOnly then
			part.CastShadow = false
		end
		part.Parent = folder
		made[i], turns[i] = part, cf
	end
	living[key] = {
		site = site,
		home = home,
		nth = nth,
		id = id,
		var = var,
		speed = kind.speed,
		flies = kind.flies == true,
		bits = bits,
		turns = turns,
		parts = made,
		round = -1,
		path = {},
		keep = true,
	}
end

-- Who is near enough to show, nearest first.
local function look(from: Vector3)
	local near: { { site: World.Site, home: number, id: string, far: number } } = {}
	for _, site in World.sites do
		for id, kind in Logic.KINDS do
			for home in World.things(site, id) do
				local far = (site.centre + Plot.offset(home) - from).Magnitude
				if far < (if kind.flies then FAR else NEAR) then
					table.insert(near, { site = site, home = home, id = id, far = far })
				end
			end
		end
	end
	table.sort(near, function(a, b)
		return a.far < b.far
	end)
	for _, one in living do
		one.keep = false
	end
	local count = 0
	for _, entry in near do
		local cell = entry.site.plot.cells[entry.home]
		local many = Logic.KINDS[entry.id].count
		if count + many > MOST then
			break
		end
		count += many
		for nth = 1, many do
			local key = `{entry.site.slot}:{entry.home}:{nth}`
			local one = living[key]
			if one and (one.id ~= entry.id or one.var ~= cell.var or one.site ~= entry.site) then
				drop(key)
				one = nil :: any
			end
			if one then
				one.keep = true
			else
				bring(key, entry.site, entry.home, nth, entry.id, cell.var)
			end
		end
	end
	for key, one in living do
		if not one.keep then
			drop(key)
		end
	end
end

local function add(part: BasePart, cf: CFrame)
	table.insert(parts, part)
	table.insert(frames, cf)
end

local function poseDragon(one: Living, t: number)
	local side = one.site.plot.side
	local base = CFrame.new(one.site.centre)
	local beat = math.sin(t * 4.2 + one.home) * 0.5
	local lastLag, at = -1, CFrame.identity
	for i, bit in one.bits do
		local lag = bit.lag or 0
		if lag ~= lastLag then
			lastLag = lag
			local pose = Logic.flight(one.home, side, t - lag)
			at = base * CFrame.new(pose.position) * CFrame.Angles(0, pose.heading, 0)
		end
		local cf = one.turns[i]
		if bit.wing and bit.pivot then
			cf = CFrame.new(bit.pivot)
				* CFrame.Angles(0, 0, beat * bit.wing)
				* CFrame.new(-bit.pivot)
				* cf
		end
		add(one.parts[i], at * cf)
	end
end

local function poseWalker(one: Living, t: number)
	local round, into = Logic.round(one.home, one.nth, t)
	if round ~= one.round then
		one.round = round
		one.path = Logic.path(one.site.plot, one.home, one.nth, round)
	end
	local rest = Logic.roll(one.home, one.nth, round) * 2 * math.pi
	local pose = Logic.along(one.path, one.speed, into, rest)
	if not pose then
		-- walled in: nowhere to stand
		for _, part in one.parts do
			add(part, CFrame.new(one.site.centre - Vector3.new(0, 60, 0)))
		end
		return
	end
	local at = CFrame.new(one.site.centre + pose.position) * CFrame.Angles(0, pose.heading, 0)
	-- small ones take quicker steps
	local stride = if one.id == "@golem" then 0.75 elseif one.id == "@villager" then 1.4 else 2.6
	local swing = if pose.moving then math.sin(pose.walked * stride) * 0.55 else 0
	if pose.moving then
		at *= CFrame.new(0, math.abs(math.cos(pose.walked * stride)) * 0.12, 0)
	end
	for i, bit in one.bits do
		local cf = one.turns[i]
		if bit.limb and bit.pivot then
			cf = CFrame.new(bit.pivot)
				* CFrame.Angles(swing * bit.limb, 0, 0)
				* CFrame.new(-bit.pivot)
				* cf
		end
		add(one.parts[i], at * cf)
	end
end

local Critters = {}

-- Each frame while on the field.
function Critters.step(dt: number)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	sinceLook += dt
	if sinceLook > EVERY then
		sinceLook = 0
		look(camera.CFrame.Position)
	end
	local t = Workspace:GetServerTimeNow()
	table.clear(parts)
	table.clear(frames)
	for _, one in living do
		if one.flies then
			poseDragon(one, t)
		else
			poseWalker(one, t)
		end
	end
	if #parts > 0 then
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

function Critters.stop()
	for key in living do
		drop(key)
	end
	sinceLook = math.huge
end

function Critters.init()
	folder = Instance.new("Folder")
	folder.Name = "SandboxCritters"
	folder.Parent = Workspace
	-- a spawner tapped or broken shows at once
	World.Edited:Connect(function(_, _)
		sinceLook = math.huge
	end)
	World.Changed:Connect(function(_)
		sinceLook = math.huge
	end)
end

return Critters
