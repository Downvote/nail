--!strict
-- How a boss moves: pure, times in, angles out (Client.Controllers.BossController
-- turns them into CFrames; tests/specs check them).
--
-- A boss is rigid parts on a small skeleton (Shared.BossMesh): each part
-- turns about its pivot, relative to its parent. In boss space +Y is up and
-- the boss faces -Z, so its right is +X: a turn about X tips the top of a
-- part back (toward +Z) and swings a hanging arm forward; a turn about Z
-- lifts a right arm (+) or a left arm (-) out to the side.
--
-- Clips:
--   drop       it falls from above and lands ("land")
--   idle       breathing and looking about; loops, and starts and ends at rest
--   signature  its move: a two-fisted slam ("slam") for the walkers, rearing
--              back and striking ("strike") for the serpent, wings spread and
--              a roar ("roar") for the dragon
--   hit        a flinch when the nail is struck
--   leave      it leaps away (the fight lost or abandoned)
-- Every clip but idle starts and ends at rest, so they chain into idle
-- without a jump. Being beaten isn't a clip: its chunks fly apart (`burst`).

export type Kind = "biped" | "serpent" | "dragon"
export type Clip = "drop" | "idle" | "signature" | "hit" | "leave"
export type Event = { at: number, name: string }
export type Pose = {
	root: Vector3, -- the whole boss moved by this much, studs, boss space
	tilt: Vector3, -- and turned by this much about its feet, radians about X, Y, Z
	bones: { [string]: Vector3 }, -- each part's turn about its pivot, radians about X, Y, Z
}

local BossAnim = {}

BossAnim.KIND = {
	golem = "biped",
	treant = "biped",
	guardian = "biped",
	titan = "biped",
	serpent = "serpent",
	dragon = "dragon",
} :: { [string]: Kind }

BossAnim.LENGTH = {
	drop = 1.6,
	idle = 4.8,
	signature = 2.6,
	hit = 0.45,
	leave = 1.2,
} :: { [Clip]: number }

BossAnim.DROP_HEIGHT = 26 -- studs above its spot that a boss falls from
BossAnim.FALL = 0.55 -- seconds a walker falls for
BossAnim.GLIDE = 0.95 -- seconds the dragon glides down for
BossAnim.SIGNATURE_EVERY = 9 -- seconds between signature moves in a fight
BossAnim.GRAVITY = 70 -- studs/s^2 on the pieces of a beaten boss
BossAnim.BURST_TIME = 1.8 -- seconds the pieces fly before they're gone

local TAU = 2 * math.pi

function BossAnim.kind(id: string): Kind
	return BossAnim.KIND[id] or "biped"
end

local function smooth(a: number, b: number, t: number): number
	local x = math.clamp((t - a) / (b - a), 0, 1)
	return x * x * (3 - 2 * x)
end

-- 0 outside a..b, up to 1 at `peak` and back down.
local function bump(a: number, peak: number, b: number, t: number): number
	if t <= a or t >= b then
		return 0
	end
	if t < peak then
		return smooth(a, peak, t)
	end
	return 1 - smooth(peak, b, t)
end

local function v(x: number, y: number, z: number): Vector3
	return Vector3.new(x, y, z)
end

function BossAnim.events(id: string, clip: Clip): { Event }
	local kind = BossAnim.kind(id)
	if clip == "drop" then
		return { { at = if kind == "dragon" then BossAnim.GLIDE else BossAnim.FALL, name = "land" } }
	elseif clip == "signature" then
		if kind == "dragon" then
			return { { at = 0.6, name = "roar" } }
		elseif kind == "serpent" then
			return { { at = 0.9, name = "strike" } }
		end
		return { { at = 0.85, name = "slam" } }
	end
	return {}
end

-- The rest pose: nothing moved.
function BossAnim.rest(): Pose
	return { root = Vector3.zero, tilt = Vector3.zero, bones = {} }
end

---------------------------------------------------------------------------
-- idle: breath (two cycles a loop) and a slow look about (one)
---------------------------------------------------------------------------
local function idle(kind: Kind, t: number): Pose
	local L = BossAnim.LENGTH.idle
	local b = math.sin(TAU * 2 * t / L)
	local sway = math.sin(TAU * t / L)
	if kind == "serpent" then
		return {
			root = v(0, 0.04 * b, 0),
			tilt = Vector3.zero,
			bones = {
				neck = v(0.04 * b, 0, 0.06 * sway),
				neck2 = v(0.05 * b, 0.05 * sway, 0),
				head = v(-0.04 * b, 0.16 * sway, 0),
			},
		}
	elseif kind == "dragon" then
		return {
			root = v(0, 0.08 * b, 0),
			tilt = Vector3.zero,
			bones = {
				body = v(0.02 * b, 0, 0),
				neck = v(0.05 * b, 0.05 * sway, 0),
				head = v(-0.03 * b, 0.12 * sway, 0),
				wing_r = v(0, 0, 0.1 * b),
				wing_l = v(0, 0, -0.1 * b),
				tail = v(0, 0.12 * sway, 0),
				tail2 = v(0, 0.18 * sway, 0),
			},
		}
	end
	return {
		root = v(0, 0.06 * b, 0),
		tilt = Vector3.zero,
		bones = {
			chest = v(0.03 * b, 0.04 * sway, 0),
			head = v(0.02 * b, 0.18 * sway, 0),
			arm_r = v(0.05 * sway, 0, 0.04 * b),
			arm_l = v(-0.05 * sway, 0, -0.04 * b),
			antler_r = v(0, 0, 0.03 * b),
			antler_l = v(0, 0, -0.03 * b),
		},
	}
end

---------------------------------------------------------------------------
-- drop: a fall (or the dragon's glide) and a heavy landing
---------------------------------------------------------------------------
local function drop(kind: Kind, t: number): Pose
	local H = BossAnim.DROP_HEIGHT
	if kind == "dragon" then
		local G = BossAnim.GLIDE
		local x = math.clamp(t / G, 0, 1)
		local fall = (1 - x) * (1 - x)
		local landed = smooth(G - 0.05, G + 0.1, t)
		local flap = math.sin(TAU * t / 0.32) * 0.55 * (1 - landed)
		local L = bump(G, G + 0.15, G + 0.65, t)
		local settle = 1 - smooth(G + 0.3, BossAnim.LENGTH.drop, t)
		return {
			root = v(0, H * 0.7 * fall - 0.35 * L, 9 * fall),
			tilt = v(-0.3 * fall, 0, 0),
			bones = {
				body = v(-0.12 * L, 0, 0),
				neck = v(0.25 * (1 - landed) - 0.2 * L, 0, 0),
				head = v(0.15 * L, 0, 0),
				wing_r = v(0, 0, (flap + 0.3 * (1 - landed)) * settle + 0.35 * L),
				wing_l = v(0, 0, -(flap + 0.3 * (1 - landed)) * settle - 0.35 * L),
				tail = v(0.2 * (1 - landed), 0, 0),
				tail2 = v(0.25 * (1 - landed), 0, 0),
				arm_r = v(-0.5 * (1 - landed), 0, 0),
				arm_l = v(-0.5 * (1 - landed), 0, 0),
			},
		}
	end
	local F = BossAnim.FALL
	local x = math.clamp(t / F, 0, 1)
	local air = 1 - smooth(F - 0.05, F, t)
	local L = bump(F, F + 0.12, F + 0.8, t)
	if kind == "serpent" then
		return {
			root = v(0, H * (1 - x * x) - 0.3 * L, 0),
			tilt = Vector3.zero,
			bones = {
				neck = v(0.2 * air - 0.25 * L, 0, 0),
				neck2 = v(0.15 * air - 0.2 * L, 0, 0),
				head = v(0.2 * L, 0, 0),
			},
		}
	end
	return {
		root = v(0, H * (1 - x * x) - 0.7 * L, 0),
		tilt = Vector3.zero,
		bones = {
			chest = v(-0.25 * L, 0, 0),
			head = v(0.12 * L, 0, 0),
			arm_r = v(0, 0, 0.5 * air + 0.35 * L),
			arm_l = v(0, 0, -0.5 * air - 0.35 * L),
			fist_r = v(0.2 * L, 0, 0),
			fist_l = v(0.2 * L, 0, 0),
			leg_r = v(0.1 * air, 0, 0.12 * L),
			leg_l = v(-0.1 * air, 0, -0.12 * L),
			antler_r = v(0, 0, -0.08 * L),
			antler_l = v(0, 0, 0.08 * L),
		},
	}
end

---------------------------------------------------------------------------
-- signature
---------------------------------------------------------------------------
local function signature(kind: Kind, t: number): Pose
	local back = 1 - smooth(1.9, BossAnim.LENGTH.signature, t)
	if kind == "dragon" then
		local A = smooth(0, 0.5, t) * back
		local hold = smooth(0.55, 0.7, t) * (1 - smooth(1.7, 2.1, t))
		local shake = 0.04 * math.sin(t * 45) * hold
		return {
			root = v(0, 0.3 * A, 0.4 * A),
			tilt = Vector3.zero,
			bones = {
				body = v(0.15 * A, 0, 0),
				neck = v(0.4 * A, 0, shake),
				head = v(-0.3 * A, 0, shake),
				wing_r = v(0, 0, 0.6 * A),
				wing_l = v(0, 0, -0.6 * A),
				arm_r = v(-0.35 * A, 0, 0),
				arm_l = v(-0.35 * A, 0, 0),
				tail = v(0.15 * A, 0, 0),
				tail2 = v(0.2 * A, 0, 0),
			},
		}
	end
	local up = smooth(0, 0.55, t)
	local down = smooth(0.62, 0.85, t)
	local A = up * (1 - down) -- reared back
	local B = down * back -- struck
	local tremble = 0.02 * math.sin(t * 40) * B * (1 - smooth(1.2, 1.6, t))
	if kind == "serpent" then
		return {
			root = v(0, 0, 0),
			tilt = Vector3.zero,
			bones = {
				coil = v(0, 0, tremble),
				-- the strike leans the neck's base in and the upper neck back, so the head
				-- lunges at the camera and stays above the coil
				neck = v(0.35 * A - 0.45 * B, 0, 0),
				neck2 = v(0.3 * A + 0.25 * B, 0, 0),
				head = v(0.25 * A - 0.15 * B, 0, 0),
			},
		}
	end
	return {
		root = v(0, -0.35 * B, 0),
		tilt = Vector3.zero,
		bones = {
			chest = v(0.28 * A - 0.32 * B, 0, tremble),
			head = v(0.3 * A - 0.15 * B, 0, 0),
			arm_r = v(0.4 * A + 1.0 * B, 0, 1.1 * A + 0.2 * B),
			arm_l = v(0.4 * A + 1.0 * B, 0, -1.1 * A - 0.2 * B),
			fist_r = v(0.4 * B, 0, 0),
			fist_l = v(0.4 * B, 0, 0),
			leg_r = v(0, 0, 0.1 * B),
			leg_l = v(0, 0, -0.1 * B),
			antler_r = v(0, 0, 0.1 * A),
			antler_l = v(0, 0, -0.1 * A),
		},
	}
end

---------------------------------------------------------------------------
-- hit: a flinch back
---------------------------------------------------------------------------
local function hit(kind: Kind, t: number): Pose
	local L = BossAnim.LENGTH.hit
	local x = math.clamp(t / L, 0, 1)
	local h = math.sin(math.pi * x) * (1 - x) * 1.8
	if kind == "serpent" then
		return {
			root = v(0, 0, 0.2 * h),
			tilt = Vector3.zero,
			bones = { neck = v(0.15 * h, 0, 0), neck2 = v(0.1 * h, 0, 0), head = v(0.2 * h, 0, 0) },
		}
	elseif kind == "dragon" then
		return {
			root = v(0, 0, 0.25 * h),
			tilt = Vector3.zero,
			bones = {
				body = v(0.1 * h, 0, 0),
				neck = v(0.2 * h, 0, 0),
				wing_r = v(0, 0, 0.2 * h),
				wing_l = v(0, 0, -0.2 * h),
			},
		}
	end
	return {
		root = v(0, 0, 0.25 * h),
		tilt = Vector3.zero,
		bones = {
			chest = v(0.18 * h, 0, 0),
			head = v(0.2 * h, 0, 0),
			arm_r = v(0, 0, 0.15 * h),
			arm_l = v(0, 0, -0.15 * h),
		},
	}
end

---------------------------------------------------------------------------
-- leave: a crouch and a leap up and away (the dragon flies)
---------------------------------------------------------------------------
local function leave(kind: Kind, t: number): Pose
	local crouch = bump(0, 0.25, 0.45, t)
	local j = smooth(0.25, BossAnim.LENGTH.leave, t)
	local H = BossAnim.DROP_HEIGHT
	local root = v(0, -0.5 * crouch + H * j * j, 7 * j)
	if kind == "dragon" then
		local flap = math.sin(TAU * t / 0.3) * 0.6 * smooth(0.1, 0.3, t)
		return {
			root = root,
			tilt = v(0.3 * j, 0, 0),
			bones = { wing_r = v(0, 0, flap), wing_l = v(0, 0, -flap), neck = v(0.3 * j, 0, 0) },
		}
	elseif kind == "serpent" then
		return { root = root, tilt = Vector3.zero, bones = { neck = v(-0.2 * crouch, 0, 0) } }
	end
	return {
		root = root,
		tilt = Vector3.zero,
		bones = {
			chest = v(-0.2 * crouch, 0, 0),
			arm_r = v(0, 0, 0.6 * j),
			arm_l = v(0, 0, -0.6 * j),
		},
	}
end

local CLIPS = {
	drop = drop,
	idle = idle,
	signature = signature,
	hit = hit,
	leave = leave,
} :: { [Clip]: (Kind, number) -> Pose }

-- Boss `id`'s pose `t` seconds into `clip` (idle wraps; the others hold
-- their last pose past their end).
function BossAnim.pose(id: string, clip: Clip, t: number): Pose
	local kind = BossAnim.kind(id)
	local length = BossAnim.LENGTH[clip]
	if clip == "idle" then
		t = t % length
	else
		t = math.clamp(t, 0, length)
	end
	return CLIPS[clip](kind, t)
end

-- Two poses added together (an idle under a flinch, say).
function BossAnim.add(a: Pose, b: Pose): Pose
	local bones = table.clone(a.bones)
	for name, turn in b.bones do
		bones[name] = (bones[name] or Vector3.zero) + turn
	end
	return { root = a.root + b.root, tilt = a.tilt + b.tilt, bones = bones }
end

-- A number in [0, 1) from an integer and a salt, the same every time.
local function hash(i: number, salt: number): number
	local x = math.sin(i * 12.9898 + salt * 78.233) * 43758.5453
	return x - math.floor(x)
end

-- How piece i of a beaten boss flies: its starting velocity (studs/s) and
-- spin (radians/s about X, Y, Z), out from the boss's middle and upward.
function BossAnim.burst(i: number, centre: Vector3, at: Vector3): (Vector3, Vector3)
	local out = at - centre
	out = Vector3.new(out.X, out.Y * 0.4, out.Z)
	if out.Magnitude < 1e-3 then
		out = Vector3.new(hash(i, 1) - 0.5, 0, hash(i, 2) - 0.5)
	end
	local dir = out.Unit
	local speed = 10 + 12 * hash(i, 3)
	local velocity = dir * speed + Vector3.new(0, 14 + 10 * hash(i, 4), 0)
	local spin = Vector3.new(hash(i, 5) - 0.5, hash(i, 6) - 0.5, hash(i, 7) - 0.5) * 14
	return velocity, spin
end

return BossAnim
