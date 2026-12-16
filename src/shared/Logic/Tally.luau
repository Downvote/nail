--!strict
-- A number that counts toward its new value instead of snapping to it (the
-- coins pill): quick when far away, never slower than `minRate` a second,
-- and never past the target. A jump far bigger than what is shown (the
-- first profile, a huge win) still lands within about half a second.
--
-- Pure: numbers in, numbers out.

local Tally = {}

-- how quickly the gap closes (per second, as an exponential rate)
Tally.RATE = 8
-- the slowest it counts, in units a second
Tally.MIN_RATE = 24

-- The value `dt` seconds on from `shown`, counting toward `target`.
function Tally.step(
	shown: number,
	target: number,
	dt: number,
	rate: number?,
	minRate: number?
): number
	local gap = target - shown
	if gap == 0 or dt <= 0 then
		return if gap == 0 then target else shown
	end
	local close = math.abs(gap) * (1 - math.exp(-(rate or Tally.RATE) * dt))
	local move = math.max(close, (minRate or Tally.MIN_RATE) * dt)
	if move >= math.abs(gap) then
		return target
	end
	return shown + (if gap > 0 then move else -move)
end

-- The whole number to show for a counting value: rounded toward where it
-- came from, so a count up never shows the target before it gets there.
function Tally.shown(value: number, target: number): number
	if value == target then
		return target
	end
	return if target > value then math.floor(value) else math.ceil(value)
end

return Tally
