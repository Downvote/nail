--!strict
-- The loading screen at join (ReplicatedFirst.LoadingScreen, driven by
-- Client.Controllers.Loader): what it waits for, in parts that load side by
-- side, how far along the bar is and what line it shows. Pure: no Roblox
-- calls.

local Loading = {}

export type Stage = {
	key: string,
	label: string, -- the line under the bar while this part is loading
	weight: number, -- its share of the bar
}

-- The courtyard and the menus' 3D models (the server loads them as the
-- player joins), your bench (the slab and the hammer you hold), and the
-- menus (their images, the bottles, wheel and stall, your materials). Last,
-- once all of that is in and the courtyard stands round your bench, the
-- first frames that draw it: the screen stays until they run smoothly, so
-- the hitch of drawing everything the first time happens behind it.
local STAGES: { Stage } = {
	{ key = "world", label = "Loading the courtyard", weight = 0.3 },
	{ key = "bench", label = "Loading your bench", weight = 0.2 },
	{ key = "menus", label = "Loading the menus", weight = 0.35 },
	{ key = "settle", label = "Getting ready", weight = 0.15 },
}
Loading.STAGES = STAGES

Loading.READY = "Ready"

-- However far it is, the screen goes after this long (seconds since the
-- client started): something that never loads must not keep the game shut.
Loading.GIVE_UP = 45

-- How fast the bar may run toward where loading is (share of the bar per
-- second), so a part that comes in all at once still reads as progress.
Loading.BAR_SPEED = 1.6

local function clamp01(x: number): number
	if x ~= x then
		return 0
	end
	return math.clamp(x, 0, 1)
end

-- How far along loading is (0..1): every stage's share times how far it
-- is (a stage missing from `done` hasn't started).
function Loading.progress(done: { [string]: number }): number
	local total, weights = 0, 0
	for _, stage in Loading.STAGES do
		total += stage.weight * clamp01(done[stage.key] or 0)
		weights += stage.weight
	end
	if weights <= 0 then
		return 1
	end
	return clamp01(total / weights)
end

-- The line under the bar: the first stage not done yet, else READY.
function Loading.status(done: { [string]: number }): string
	for _, stage in Loading.STAGES do
		if clamp01(done[stage.key] or 0) < 1 then
			return stage.label
		end
	end
	return Loading.READY
end

-- Whether every stage is done.
function Loading.finished(done: { [string]: number }): boolean
	return Loading.status(done) == Loading.READY
end

-- The bar's next position, `dt` seconds on: it runs toward `target` at no
-- more than BAR_SPEED and never goes back.
function Loading.bar(shown: number, target: number, dt: number): number
	shown, target = clamp01(shown), clamp01(target)
	if target <= shown then
		return shown
	end
	return math.min(target, shown + Loading.BAR_SPEED * math.max(dt, 0))
end

-- Whether a model folder the server sends (it counts its pieces into the
-- folder's "Expected" attribute before sending it) has all come in: the
-- folder arrives before its pieces do. A failed load (the server's error
-- attribute) counts as done; so does a folder sent without a count.
function Loading.folderIn(expected: number?, have: number, failed: boolean): boolean
	if failed then
		return true
	end
	if expected == nil then
		return have > 0
	end
	return have >= expected
end

-- How far a list of `total` things is when `have` of them are in (nothing
-- to wait for counts as done).
function Loading.share(have: number, total: number): number
	if total <= 0 then
		return 1
	end
	return clamp01(have / total)
end

-- Smooth running before the screen goes: this many frames in a row with
-- no hitch, waiting at most SETTLE_MAX seconds once everything else is in.
Loading.STEADY_FRAMES = 30
Loading.SETTLE_MAX = 8
-- A hitch: a frame longer than HITCH_FACTOR times the usual frame (the
-- median of the frames before it) and longer than HITCH_FLOOR seconds, so
-- a machine that always runs slowly isn't held back for it.
Loading.HITCH_FACTOR = 2.5
Loading.HITCH_FLOOR = 0.05

-- The median of `frames` (seconds), or 0 for none.
function Loading.median(frames: { number }): number
	local n = #frames
	if n == 0 then
		return 0
	end
	local sorted = table.clone(frames)
	table.sort(sorted)
	if n % 2 == 1 then
		return sorted[(n + 1) // 2]
	end
	return (sorted[n // 2] + sorted[n // 2 + 1]) / 2
end

-- Whether a frame of `dt` seconds is a hitch next to the frames before it.
function Loading.hitch(dt: number, before: { number }): boolean
	if dt ~= dt then
		return false
	end
	return dt > math.max(Loading.HITCH_FLOOR, Loading.HITCH_FACTOR * Loading.median(before))
end

-- How far the last part is after `streak` smooth frames in a row.
function Loading.settled(streak: number): number
	return Loading.share(math.max(streak, 0), Loading.STEADY_FRAMES)
end

-- The percentage shown next to the bar (whole numbers, 100 only at the end).
function Loading.percent(shown: number): number
	local p = math.floor(clamp01(shown) * 100)
	if p >= 100 and shown < 1 then
		return 99
	end
	return p
end

return Loading
