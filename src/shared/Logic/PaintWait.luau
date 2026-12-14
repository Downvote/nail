--!strict
-- How long things on your bench wait, unseen, for their paint
-- (Client.Controllers.TexturePreload) before they show
-- (Client.Controllers.StationRenderer). Drawn before its images are in, a
-- painted part shows bare white, and under the yard's light on the bench
-- that blooms.

local PaintWait = {}

-- The latest moment a block waiting for its paint may start to fall. The
-- block there when you join waits until `openingUntil` (0: it isn't that
-- block); the next block after a split only as long as it can still land,
-- `dropTime` seconds after it starts, before the hammer swings, `swayIn`
-- seconds from `now`.
function PaintWait.latestDrop(
	now: number,
	openingUntil: number,
	swayIn: number,
	dropTime: number
): number
	if openingUntil > 0 then
		return openingUntil
	end
	return now + swayIn - dropTime
end

-- Whether a new hammer waiting for its paint goes on the bench now: once it
-- is the final one (not a stand-in while the basic hammer's meshes come)
-- and its paint is in, or at its deadline whatever.
function PaintWait.hammerGoes(
	final: boolean,
	painted: boolean,
	now: number,
	deadline: number
): boolean
	return (final and painted) or now >= deadline
end

return PaintWait
