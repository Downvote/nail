--!strict
-- The Daily Wheel (Config.WHEEL). Pure: the server spins with these, and
-- the client shows (and turns the wheel to) the same.
--
-- Every wheel day (from 00:00 UTC) a player has Config.WHEEL.spins spins,
-- or vipSpins with the VIP pass; spins not used that day are gone. A spin
-- lands on a segment drawn by the segments' weights and gives its potions.
-- A player's first spin ever lands on Config.WHEEL.first's segment (the 1%
-- Mythic Blessing): the server, not the draw, decides it.
--
-- Angles are degrees clockwise from the top, where the pointer is.
-- Segment i covers [(i - 1) * width, i * width) on the wheel; turned by
-- `rotation` degrees clockwise, the wheel shows angle a at a + rotation.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)

type WheelState = Types.WheelState
type WheelSegment = Types.WheelSegment

local Wheel = {}

local SEGMENTS: { WheelSegment } = Config.WHEEL.segments

local TOTAL = 0
for _, segment in SEGMENTS do
	TOTAL += segment.weight
end

-- The segment the first spin lands on.
local FIRST = 1
for i, segment in SEGMENTS do
	if segment.potion == Config.WHEEL.first then
		FIRST = i
		break
	end
end

Wheel.COUNT = #SEGMENTS
Wheel.FIRST = FIRST
-- one segment's share of the circle, in degrees
Wheel.WIDTH = 360 / math.max(1, #SEGMENTS)

function Wheel.fresh(): WheelState
	return { day = 0, used = 0, spins = 0 }
end

-- The wheel day at server time `now` (days since 1970, UTC).
function Wheel.day(now: number): number
	return math.floor(now / Config.WHEEL.day)
end

-- When the next wheel day starts.
function Wheel.nextDay(now: number): number
	return (Wheel.day(now) + 1) * Config.WHEEL.day
end

-- Spins a day: more with the VIP pass, and `extra` more (the Fortune
-- Wheel upgrade).
function Wheel.allowance(passes: { [string]: boolean }?, extra: number?): number
	local base = if passes and passes.vip then Config.WHEEL.vipSpins else Config.WHEEL.spins
	return base + math.max(0, math.floor(extra or 0))
end

-- Spins left today.
function Wheel.left(
	state: WheelState,
	now: number,
	passes: { [string]: boolean }?,
	extra: number?
): number
	local used = if state.day == Wheel.day(now) then state.used else 0
	return math.max(0, Wheel.allowance(passes, extra) - used)
end

-- A segment's chance, 0..1.
function Wheel.chance(index: number): number
	local segment = SEGMENTS[index]
	return if segment and TOTAL > 0 then segment.weight / TOTAL else 0
end

-- The segment a draw u in [0, 1) lands on, by the weights.
function Wheel.segmentFor(u: number): number
	local acc = 0
	for i, segment in SEGMENTS do
		acc += segment.weight / TOTAL
		if u < acc then
			return i
		end
	end
	return #SEGMENTS
end

-- Spins the wheel for a player at `now` with a draw u in [0, 1): the
-- segment it lands on, the tally moved on. Nil and "none" with no spins
-- left today.
function Wheel.spin(
	state: WheelState,
	now: number,
	passes: { [string]: boolean }?,
	u: number,
	extra: number?
): (number?, string?)
	if Wheel.left(state, now, passes, extra) < 1 then
		return nil, "none"
	end
	local today = Wheel.day(now)
	if state.day ~= today then
		state.day = today
		state.used = 0
	end
	local index = if state.spins == 0 then FIRST else Wheel.segmentFor(u)
	state.used += 1
	state.spins += 1
	return index, nil
end

-- Puts a segment's potions into `held` (potion id -> count).
function Wheel.give(held: { [string]: number }, index: number)
	local segment = SEGMENTS[index]
	if segment then
		held[segment.potion] = (held[segment.potion] or 0) + segment.count
	end
end

-- The middle of segment `index`, on the wheel.
function Wheel.angleOf(index: number): number
	return (index - 0.5) * Wheel.WIDTH
end

-- The segment under the pointer with the wheel turned by `rotation`.
function Wheel.under(rotation: number): number
	local a = -rotation % 360
	return math.clamp(math.floor(a / Wheel.WIDTH) + 1, 1, #SEGMENTS)
end

-- Where to turn the wheel to, from `from`, to land on segment `index`
-- after `turns` whole turns, `offset` (-0.5..0.5 of a segment) off its
-- middle: always forward, and at least `turns` turns.
function Wheel.landing(from: number, index: number, turns: number, offset: number?): number
	local aim = -(Wheel.angleOf(index) + math.clamp(offset or 0, -0.45, 0.45) * Wheel.WIDTH)
	local ahead = (aim - from) % 360
	return from + turns * 360 + ahead
end

-- Where a landing from `from` to `to` has the wheel at `u` (0..1) of its
-- time: easing out (quartic) to `over` degrees past `to` by `1 - settle`
-- of the time, then settling back onto `to`, as if the pointer caught the
-- last peg. `over` must stay inside the prize's slice: with a landing
-- offset of at most 0.32 of a slice, up to 0.12 of a slice is safe.
function Wheel.turn(from: number, to: number, u: number, over: number, settle: number): number
	local main = 1 - settle
	if u <= 0 then
		return from
	elseif u < main then
		local e = 1 - (1 - u / main) ^ 4
		return from + (to + over - from) * e
	elseif u >= 1 then
		return to
	end
	local back = (u - main) / settle
	return to + over * 0.5 * (1 + math.cos(math.pi * back))
end

-- A chance as a percentage for a label: "13%", "1%", "0.5%".
function Wheel.percent(p: number): string
	local pct = p * 100
	if pct >= 1 and math.abs(pct - math.floor(pct + 0.5)) < 1e-9 then
		return string.format("%d%%", math.floor(pct + 0.5))
	end
	return if pct >= 10
		then string.format("%d%%", math.floor(pct + 0.5))
		else string.format("%.1f%%", pct)
end

return Wheel
