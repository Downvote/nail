--!strict
-- Where a sandbox spawner's creatures are at a moment: worked out from the
-- time and the plot alone, so nothing about them is ever sent and every
-- client shows them in the same places.
--
-- A walker has a spot beside its spawner. Every ROUND seconds it picks a
-- way to go, walks as far as the ground lets it (one block up or down at a
-- time, never through a block or off the plot), looks about, and walks
-- back. A dragon flies rings round the plot.

local Shared = script.Parent.Parent
local Rules = require(Shared.SandboxRules)
local Plot = require(script.Parent.Plot)

local Critters = {}

Critters.ROUND = 11 -- seconds out and back
Critters.RANGE = 5 -- cells it wanders
local CELL = Rules.CELL

-- What each spawner makes: how many, how fast they walk (studs a second)
-- and how many cells tall they are.
export type Kind = { count: number, speed: number, tall: number, flies: boolean? }
Critters.KINDS = {
	["@nest"] = { count = 3, speed = 5, tall = 1 },
	["@villager"] = { count = 2, speed = 5.5, tall = 2 },
	["@golem"] = { count = 1, speed = 4.5, tall = 3 },
	["@dragon"] = { count = 1, speed = 30, tall = 1, flies = true },
} :: { [string]: Kind }

-- 0..1, always the same for the same three numbers.
local function roll(a: number, b: number, c: number): number
	local h = bit32.bxor((a * 73856093) % 4294967296, (b * 19349663) % 4294967296)
	h = bit32.bxor(h, (c * 83492791) % 4294967296)
	h = bit32.bxor(h, bit32.rshift(h, 13))
	h = (h % 65536 * 15731 + 789221) % 2147483648
	h = bit32.bxor(h, bit32.rshift(h, 15))
	return (h % 1000003) / 1000003
end
Critters.roll = roll

-- Whether something `tall` cells high can stand in a cell.
local function stands(plot: Plot.Plot, index: number, tall: number): boolean
	if not Plot.inside(plot.side, Plot.xyz(index)) then
		return false
	end
	for up = 0, tall - 1 do
		if not Plot.free(plot, Plot.step(index, 0, up, 0)) then
			return false
		end
	end
	local under = Plot.step(index, 0, -1, 0)
	return under == nil or not Plot.free(plot, under)
end

-- The cell it steps to going `dx, dz` from one: level, else one up, else
-- one down; nil where it can't.
local function pace(plot: Plot.Plot, index: number, dx: number, dz: number, tall: number): number?
	for _, dy in { 0, 1, -1 } do
		local cell = Plot.step(index, dx, dy, dz)
		if cell and stands(plot, cell, tall) then
			-- up a step its head needs the room over where it stands now
			if dy ~= 1 or Plot.free(plot, Plot.step(index, 0, tall, 0)) then
				return cell
			end
		end
	end
	return nil
end

-- Where it stands by its spawner: beside it, else on top of it.
function Critters.spot(plot: Plot.Plot, home: number, n: number, tall: number): number?
	local ways = { { 1, 0 }, { 0, 1 }, { -1, 0 }, { 0, -1 } }
	for i = 0, 3 do
		local way = ways[(n + i) % 4 + 1]
		local cell = pace(plot, home, way[1], way[2], tall)
		if cell then
			return cell
		end
	end
	local over = Plot.step(home, 0, 1, 0)
	return if over and stands(plot, over, tall) then over else nil
end

-- The cells creature `n` of the spawner at `home` walks in round `round`,
-- its spot first.
function Critters.path(plot: Plot.Plot, home: number, n: number, round: number): { number }
	local cell = Plot.get(plot, home)
	local kind = if cell then Critters.KINDS[cell.id] else nil
	if not kind then
		return {}
	end
	local at = Critters.spot(plot, home, n, kind.tall)
	if not at then
		return {}
	end
	local out = { at }
	local angle = roll(home + 1, n + 1, round) * 2 * math.pi
	local far = 1 + roll(round, home + 7, n + 3) * (Critters.RANGE - 1)
	-- one cell along x or z at a time, whichever keeps nearer the line
	local gx, gz = math.cos(angle) * far, math.sin(angle) * far
	local sx, sz = if gx < 0 then -1 else 1, if gz < 0 then -1 else 1
	local nx, nz = math.floor(math.abs(gx) + 0.5), math.floor(math.abs(gz) + 0.5)
	local x, z = 0, 0
	-- no further than there is time to walk back from
	local most = math.floor((Critters.ROUND - 2) / 2 * kind.speed / CELL)
	while (x < nx or z < nz) and #out <= most do
		local alongX = z >= nz
			or (x < nx and (x + 1) / math.max(nx, 1) <= (z + 1) / math.max(nz, 1))
		local next = pace(plot, at, if alongX then sx else 0, if alongX then 0 else sz, kind.tall)
		if not next then
			break
		end
		if alongX then
			x += 1
		else
			z += 1
		end
		at = next
		table.insert(out, at)
	end
	return out
end

export type Pose = {
	position: Vector3, -- its feet (a dragon's middle), from the middle of the plot's floor
	heading: number, -- radians about up; 0 faces -Z
	moving: boolean,
	walked: number, -- studs walked this round, for its legs
}

-- Which round creature `n` is in at time `t`, and how far into it.
function Critters.round(home: number, n: number, t: number): (number, number)
	local late = roll(home + 3, n + 5, 11) * Critters.ROUND
	local round = math.floor((t + late) / Critters.ROUND)
	return round, (t + late) - round * Critters.ROUND
end

local function foot(index: number): Vector3
	return Plot.offset(index) - Vector3.new(0, CELL / 2, 0)
end

-- Where it is `into` seconds into a round along `path` (Critters.path).
function Critters.along(path: { number }, speed: number, into: number, rest: number): Pose?
	local first = path[1]
	if not first then
		return nil
	end
	local steps = #path - 1
	local each = CELL / speed
	local walk = steps * each
	local pause = Critters.ROUND - 2 * walk
	local along, back, moving = 0, false, false
	if into < walk then
		along, moving = into / each, true
	elseif into < walk + pause * 0.6 then
		along = steps
	elseif into < 2 * walk + pause * 0.6 then
		along, back, moving = steps - (into - walk - pause * 0.6) / each, true, true
	else
		along, back = 0, true
	end
	if steps == 0 then
		return { position = foot(first), heading = rest, moving = false, walked = 0 }
	end
	local i = math.clamp(math.floor(along), 0, steps - 1)
	local a, b = foot(path[i + 1]), foot(path[i + 2])
	local k = along - i
	-- a step up or down is a short hop halfway across
	local flat = a:Lerp(b, k)
	local hop = math.clamp((k - 0.35) / 0.3, 0, 1)
	local y = a.Y + (b.Y - a.Y) * hop
	local way = if back then a - b else b - a
	return {
		position = Vector3.new(flat.X, y, flat.Z),
		heading = math.atan2(-way.X, -way.Z),
		moving = moving,
		walked = along * CELL,
	}
end

-- A dragon's place at time `t`: a ring round the plot, over its corners,
-- rising and dipping.
function Critters.flight(home: number, side: number, t: number): Pose
	local radius = side * CELL * 0.6 + 14
	local turn = Critters.KINDS["@dragon"].speed / radius
	local angle = t * turn + roll(home, 2, 3) * 2 * math.pi
	local high = 46 + side * 0.6 + 7 * math.sin(t * 0.35)
	return {
		position = Vector3.new(math.cos(angle) * radius, high, math.sin(angle) * radius),
		heading = -angle - math.pi,
		moving = true,
		walked = t * 8,
	}
end

return Critters
