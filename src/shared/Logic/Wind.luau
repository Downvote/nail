--!strict
-- The wind in the plaza: how far its plants (tagged by
-- Server.Systems.PlazaAsset, swayed by Client.Controllers.Wind) bend at a
-- time and a place. It blows one way across the plaza; gusts roll across
-- it with the wind, so neighbours bend together and a gust can be seen
-- coming; each plant swings back and forth at its own pace round its lean,
-- and flutters a little sideways. Everything here is pure: a plant's turn
-- is worked out from the time, where it is rooted and how far it bends in
-- a full gust.

local Wind = {}

Wind.DIRECTION = Vector3.new(0.6, 0, -0.8) -- the way it blows (unit, level): from the meadow toward the gate
Wind.GUST_SPEED = 16 -- studs a second the gust fronts travel
Wind.GUST_LENGTH = 110 -- studs from one gust front to the next
Wind.CALM = 0.35 -- the wind's strength between gusts, against 1 in a full gust

-- turning about LEAN tips a plant's top downwind
local LEAN = Vector3.new(0, 1, 0):Cross(Wind.DIRECTION)
local TAU = 2 * math.pi

-- A plant's own pace, from where it is rooted: a number in [0, 2pi).
function Wind.seed(x: number, z: number): number
	local h = math.sin(x * 12.9898 + z * 78.233) * 43758.5453
	return (h - math.floor(h)) * TAU
end

-- How strong the wind is at (x, z) at time t: CALM to 1, gusts rolling
-- downwind at GUST_SPEED, every other one a little weaker.
function Wind.strength(t: number, x: number, z: number): number
	local along = x * Wind.DIRECTION.X + z * Wind.DIRECTION.Z
	local phase = (along - Wind.GUST_SPEED * t) / Wind.GUST_LENGTH * TAU
	local front = 0.5 + 0.5 * math.sin(phase)
	front = front * front * (3 - 2 * front) -- linger in the lulls, peak in the gusts
	local swell = 0.75 + 0.25 * math.sin(phase * 0.5 + 1.3)
	return Wind.CALM + (1 - Wind.CALM) * front * swell
end

-- A plant's tilt in radians at time t, rooted at (x, z), bending `bend`
-- degrees in a full gust: its lean downwind (swinging round half its
-- strength) and its sway across the wind.
function Wind.tilt(t: number, x: number, z: number, bend: number, seed: number): (number, number)
	local most = math.rad(bend) * Wind.strength(t, x, z)
	local swing = 0.7 * math.sin(t * 2.2 + seed) + 0.3 * math.sin(t * 3.9 + seed * 1.7)
	local lean = most * (0.5 + 0.5 * swing)
	local across = most * 0.3 * math.sin(t * 1.7 + seed * 2.3)
	return lean, across
end

-- Where a part resting at `base` stands at time t, turned about `pivot`
-- (in the world) as the wind bends it.
function Wind.sway(base: CFrame, pivot: Vector3, bend: number, seed: number, t: number): CFrame
	local lean, across = Wind.tilt(t, pivot.X, pivot.Z, bend, seed)
	local turn = CFrame.fromAxisAngle(LEAN, lean) * CFrame.fromAxisAngle(Wind.DIRECTION, across)
	return CFrame.new(pivot) * turn * CFrame.new(-pivot) * base
end

return Wind
