--!strict
-- The menus' small touches of life, as plain numbers (Client.Flourish and
-- the pages draw them): embers rising behind an open menu and the warm
-- glow breathing at the screen's edges; the hammer floating on its page
-- over its shadow; the sparks of a burst; a material card turning over;
-- the wheel's bulbs twinkling while it waits. Request: "Polish everything
-- even further, with more flavour to it" (after the mockups' M3 to M5).
--
-- Everything here is a function of time (and an index), the same on every
-- run: a frame shows where each thing is now, nothing is carried over.

local Flourish = {}

local TAU = 2 * math.pi

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function clamp01(x: number): number
	return math.clamp(x, 0, 1)
end

-- How far through [a, b] time t is (0 before, 1 after).
function Flourish.seg(t: number, a: number, b: number): number
	if b <= a then
		return if t >= b then 1 else 0
	end
	return clamp01((t - a) / (b - a))
end
local seg = Flourish.seg

-- Easings: out cubic, in quadratic, in-out cubic, and out with a small
-- overshoot (a pop).
function Flourish.easeOut(t: number): number
	return 1 - (1 - t) ^ 3
end
function Flourish.easeIn(t: number): number
	return t * t
end
function Flourish.easeInOut(t: number): number
	return if t < 0.5 then 4 * t ^ 3 else 1 - (-2 * t + 2) ^ 3 / 2
end
function Flourish.easeBack(t: number): number
	local c = 1.70158
	return 1 + (c + 1) * (t - 1) ^ 3 + c * (t - 1) ^ 2
end

-- A number in [0, 1) from whole numbers: the same each time it is asked.
function Flourish.hash(a: number, b: number?): number
	local x = math.sin(a * 127.1 + (b or 0) * 311.7) * 43758.5453
	return x - math.floor(x)
end
local hash = Flourish.hash

---------------------------------------------------------------------------
-- Embers and the warm edges behind an open menu (the mockups' M5)
---------------------------------------------------------------------------
-- `count` embers, each living `life` seconds (between the two) before it
-- starts again somewhere else; it starts `from` down the screen (shares
-- of its height), rises `rise` of the screen's height in a life, sways
-- `sway` of its width either way, and is `size` of its height across.
Flourish.EMBERS = {
	count = 34,
	life = { 3.4, 6.4 },
	from = { 0.55, 1.04 },
	rise = { 0.16, 0.36 },
	sway = { 0.004, 0.012 },
	size = { 0.018, 0.034 },
	-- at most this much shows (embers stay soft behind the page)
	strength = 0.8,
}

export type Ember = { x: number, y: number, size: number, alpha: number }

-- Ember i (1..count) at time t: where it is (x across, y down, shares of
-- the screen), its size (share of the screen's height) and how much of it
-- shows (0..1). It fades in as it rises and out before it ends, and
-- flickers a little.
function Flourish.ember(i: number, t: number): Ember
	local E = Flourish.EMBERS
	local life = lerp(E.life[1], E.life[2], hash(i, 1))
	local q = t / life + hash(i, 2)
	local cycle = math.floor(q)
	local u = q - cycle
	local x0 = hash(i * 13 + cycle * 7, 3)
	local y0 = lerp(E.from[1], E.from[2], hash(i * 17 + cycle * 5, 4))
	local rise = lerp(E.rise[1], E.rise[2], hash(i, 5))
	local sway = lerp(E.sway[1], E.sway[2], hash(i, 6))
	local wobble = 0.25 + 0.4 * hash(i, 7)
	local flicker = 0.75 + 0.25 * math.sin(t * (6 + i % 5) + i)
	return {
		x = x0 + sway * math.sin(TAU * wobble * u * life + i),
		y = y0 - rise * u,
		size = lerp(E.size[1], E.size[2], hash(i, 8)),
		alpha = E.strength * clamp01(math.sin(math.pi * u) * 1.2 * flicker),
	}
end

-- How strongly the warm glow shows at the left, bottom and right edges at
-- time t (0..1 each): a slow, uneven breath like a fire's.
function Flourish.edges(t: number): (number, number, number)
	local breath = 0.8
		+ 0.12 * math.sin(TAU * t / 3)
		+ 0.06 * math.sin(TAU * t / 1.5 + 1)
		+ 0.04 * math.sin(TAU * t / 0.75 + 2)
	local left = clamp01(breath)
	local bottom = clamp01(0.85 + 0.15 * math.sin(TAU * t / 2 + 0.6) * breath)
	local right = clamp01(0.7 + 0.3 * math.sin(TAU * t / 3 + 2.1))
	return left, bottom, right
end

---------------------------------------------------------------------------
-- The hammer floating on its page (the mockups' M3b)
---------------------------------------------------------------------------
-- It rises and sinks `lift` (a share of its box's height) every `period`
-- seconds and tips `tilt` degrees either way, a little behind; its shadow
-- on the floor tightens by `shadow` and fades by `fade` as it rises.
Flourish.FLOAT = { period = 3, lift = 0.016, tilt = 1.5, shadow = 0.1, fade = 0.18 }

-- At time t: how far up it is (share of its box's height; + is up), its
-- tilt (degrees), and its shadow's scale and how much of it shows.
function Flourish.float(t: number): (number, number, number, number)
	local F = Flourish.FLOAT
	local w = TAU * t / F.period
	local up = math.sin(w)
	return F.lift * up,
		F.tilt * math.sin(w + 0.8),
		1 - F.shadow * up * 0.5 - F.shadow * 0.5,
		1 - F.fade * (0.5 + 0.5 * up)
end

---------------------------------------------------------------------------
-- A burst of sparks (Combine, a wheel prize)
---------------------------------------------------------------------------
export type Spark = { vx: number, vy: number, life: number, size: number }

-- Spark k of a burst: its speed across and up (shares of the screen's
-- height a second; - is up), how long it lives and its size (share of the
-- screen's height). They fan out upwards, `spread` radians either side.
function Flourish.spark(k: number, seed: number, spread: number?): Spark
	local fan = spread or 1.3
	local heading = -math.pi / 2 + (hash(k, seed + 1) - 0.5) * 2 * fan
	local speed = lerp(0.24, 0.62, hash(k, seed + 2))
	return {
		vx = math.cos(heading) * speed,
		vy = math.sin(heading) * speed,
		life = lerp(0.55, 1.1, hash(k, seed + 3)),
		size = lerp(0.004, 0.009, hash(k, seed + 4)),
	}
end

-- Where a spark is `u` seconds after the burst (shares of the screen's
-- height from where it started; down is +), falling under `gravity`, and
-- how much of it shows (none once its life is out).
Flourish.GRAVITY = 1.4
function Flourish.sparkAt(s: Spark, u: number): (number, number, number)
	if u < 0 or u > s.life then
		return 0, 0, 0
	end
	local x = s.vx * u
	local y = s.vy * u + 0.5 * Flourish.GRAVITY * u * u
	return x, y, 1 - (u / s.life) ^ 2
end

---------------------------------------------------------------------------
-- A new hammer dropping in after Combine (the mockups' M4a)
---------------------------------------------------------------------------
-- It falls `fall` of its box's height in `time` seconds, then bounces up
-- `bounce` and settles over `settle` seconds, squashing to `squash` as it
-- lands.
Flourish.DROP = { fall = 1.2, time = 0.38, bounce = 0.06, settle = 0.42, squash = 0.93 }

-- `t` seconds after it starts falling: how far above its place it is
-- (share of its box's height), and its height's scale; done once settled.
function Flourish.drop(t: number): (number, number, boolean)
	local D = Flourish.DROP
	if t < D.time then
		return D.fall * (1 - Flourish.easeIn(seg(t, 0, D.time))), 1, false
	end
	local u = seg(t, D.time, D.time + D.settle)
	local up = D.bounce * math.sin(math.pi * u) * (1 - u)
	local squash = if t < D.time + 0.1 then lerp(D.squash, 1, seg(t, D.time, D.time + 0.1)) else 1
	return up, squash, u >= 1
end

---------------------------------------------------------------------------
-- A material card turning over to show a new find (the mockups' M4c)
---------------------------------------------------------------------------
-- The card's wooden back shakes a little, then turns away (its width
-- going to nothing), showing the card, which grows a touch and pops back.
Flourish.FLIP = { shake = 0.42, turn = 0.28, pop = 0.36 }

-- `t` seconds in: the back's width (share of the card's; 0 is gone), its
-- tilt (degrees), and the card's scale; done once it has popped back.
function Flourish.flip(t: number): (number, number, number, boolean)
	local F = Flourish.FLIP
	local turnAt, popAt = F.shake, F.shake + F.turn
	local tilt = if t < turnAt then 2.2 * math.sin(t * 38) * seg(t, 0.04, turnAt - 0.04) else 0
	local back = 1 - Flourish.easeIn(seg(t, turnAt, popAt))
	local scale = if t < popAt
		then 1 + 0.06 * seg(t, turnAt, popAt)
		else lerp(1.06, 1, Flourish.easeBack(seg(t, popAt, popAt + F.pop)))
	return back, tilt, scale, t >= popAt + F.pop
end

---------------------------------------------------------------------------
-- The wheel's bulbs while it waits
---------------------------------------------------------------------------
-- A slow wave of light runs round the rim, one turn every `period`
-- seconds, each bulb between `low` and `high`.
Flourish.TWINKLE = { period = 3.2, low = 0.24, high = 0.55 }

-- How bright bulb j of n is at time t while the wheel waits (0..1).
function Flourish.twinkle(j: number, n: number, t: number): number
	local T = Flourish.TWINKLE
	local wave = 0.5 + 0.5 * math.cos(TAU * (t / T.period - (j - 1) / math.max(n, 1)))
	return lerp(T.low, T.high, wave ^ 3)
end

return Flourish
