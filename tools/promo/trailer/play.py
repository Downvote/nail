#!/usr/bin/env python3
"""The bench's timeline for the trailer, by the game's own rules.

A take is a hammer and a run of materials, each with the depth its nail is
at after each strike. Every strike is a Perfect, thrown as the swaying
hammer crosses over the nail, as soon as the block is down. The take is
stepped at 600 Hz with the client's rules, so any frame or sub-frame can be
posed and every effect starts when the game starts it:

  Client.Controllers.StationRenderer
    startSlam / slamPose      the swing: DOWN_TIME, WINDUP (backIn),
                              OVERSHOOT and the spring, SETTLE_TIME, UP_TIME
    updateView                gripY easing (rate 10), the hold until the blow
                              lands, the flush (FLUSH_TIME), the split, the
                              drop (DROP_HEIGHT, DROP_GRAVITY, DROP_HOPS) after
                              NEXT_BLOCK_DELAY, the clear offset (CLEAR_LEAD,
                              CLEAR_IN / CLEAR_OUT)
    playImpact / splitBlock / touchDown   which effects fire, and when
  Client.Controllers.RunController   shake, zoom punch, combo zoom
  Shared.Logic.Run              sway (-cos of the phase), retimeSway keeping
                                the phase, swaySpeed from the streak,
                                combo fill (COMBO_GAIN.Perfect) and power

    take = Take("granite,oak,amethyst", [("oak", [0.34, 0.68, 1.0]), ...],
                streak=4, fill=0.42)
    take.spec(t) -> scene.py frame spec;  take.camera(t);  take.events
"""
from __future__ import annotations

import math
from dataclasses import dataclass, field

import numpy as np

STEP = 1 / 600
HANDLE_LENGTH = 6.0
HOVER = 1.25
REST_PHI = math.asin(HOVER / HANDLE_LENGTH)
FACE_OFFSET = 1.2
# StationRenderer
DOWN_TIME, WINDUP, OVERSHOOT, SETTLE_TIME = (0.085, 0.06), (1.0, 1.6), (0.04, 0.085), (0.1, 0.15)
UP_TIME = 0.24
SPRING_RATE, SPRING_DAMP = 71.0, 22.0
FLUSH_TIME, NEXT_BLOCK_DELAY, CLEAR_LEAD = 0.35, 0.3, 0.15
CLEAR_IN, CLEAR_OUT = 12.0, 7.0
DROP_HEIGHT, DROP_GRAVITY, DROP_HOPS = 6.0, 90.0, (0.16, 0.045)
GRIP_RATE = 10.0
SMEAR_COPIES, SMEAR_SPAN = 6, 0.05
LATENCY = 0.03  # the server's new level reaches the client this long after the strike
# Run / Config
BASE_PERIOD = 2.6
COMBO_SWAY_STEP, COMBO_SWAY_MAX = 0.1, 1.5
COMBO_GAIN = 0.14
# RunController
COMBO_ZOOM = 4.0
SHAKE_DECAY, PUNCH_DECAY, ZOOM_RATE = 14.0, 11.0, 3.0
SPLIT_SHAKE, LAND_SHAKE = 0.4, 0.22
# nail (stage.py's NAIL_EXPOSED, NECK + HEAD_T)
NAIL_EXPOSED = 3.4 * 0.55

MATERIALS = {
    # id: (name, 1 in, rarity, colour, impact)
    "oak": ("Oak", 4, "Common", "#A5603A", "wood"),
    "gold": ("Gold", 60, "Uncommon", "#F2B33A", "metal"),
    "amethyst": ("Amethyst", 75, "Uncommon", "#9A5CD6", "crystal"),
    "emerald": ("Emerald", 150, "Rare", "#2FBF6A", "crystal"),
    "sapphire": ("Sapphire", 250, "Rare", "#2F62E0", "crystal"),
    "diamond": ("Diamond", 1100, "Epic", "#E8F4FF", "crystal"),
    "supernova": ("Supernova", 510_000, "Mythic", "#FF7A30", "crystal"),
    "halonebula": ("Halo Nebula", 24_800_000, "Divine", "#DE78AE", "crystal"),
}

# every hammer part colour the takes use (Config)
MATERIAL_COLOURS = {k: v[3] for k, v in MATERIALS.items()} | {"granite": "#7C7282"}


def lerp(r, t):
    return r[0] + (r[1] - r[0]) * t


def back_in(x, c):
    return (c + 1) * x ** 3 - c * x ** 2


def smooth(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


def drop_offset(t: float):
    """dropOffsetAt: (height, touched, resting)."""
    fall = math.sqrt(2 * DROP_HEIGHT / DROP_GRAVITY)
    if t < fall:
        return DROP_HEIGHT - DROP_GRAVITY * t * t / 2, False, False
    t -= fall
    for hop in DROP_HOPS:
        rise = math.sqrt(2 * hop / DROP_GRAVITY)
        if t < 2 * rise:
            return DROP_GRAVITY * rise * t - DROP_GRAVITY * t * t / 2, True, False
        t -= 2 * rise
    return 0.0, True, True


@dataclass
class Slam:
    start: float
    x: float
    from_x: float
    from_phi: float
    power: float
    completed: bool
    down: float = 0.0
    windup: float = 0.0
    overshoot: float = 0.0
    settle: float = 0.0
    impacted: bool = False

    def __post_init__(self):
        p = self.power
        self.down, self.windup = lerp(DOWN_TIME, p), lerp(WINDUP, p)
        self.overshoot, self.settle = lerp(OVERSHOOT, p), lerp(SETTLE_TIME, p)

    def pose(self, elapsed, phi_impact, phi_ready, x_rest):
        if elapsed <= 0:
            return self.from_x, self.from_phi
        if elapsed < self.down:
            p = elapsed / self.down
            return (self.from_x + (self.x - self.from_x) * p * p,
                    self.from_phi + (phi_impact - self.from_phi) * back_in(p, self.windup))
        if elapsed < self.down + self.settle:
            tau = elapsed - self.down
            return self.x, phi_impact - self.overshoot * math.exp(-SPRING_DAMP * tau) * math.sin(SPRING_RATE * tau)
        up = smooth((elapsed - self.down - self.settle) / UP_TIME)
        return self.x + (x_rest - self.x) * up, phi_impact + (phi_ready - phi_impact) * up


@dataclass
class Take:
    hammer: str
    run: list  # [(material, [depth after each strike]), ...]
    streak: int = 4
    fill: float = 0.42
    lead: float = 0.35  # seconds of sway before the first strike's crossing
    tail: float = 2.0  # seconds kept after the last block lands
    nail_top0: float = 0.32  # scene.NAIL_TOP0
    events: list = field(default_factory=list)

    def __post_init__(self):
        self._simulate()

    # ---------------------------------------------------------------- sim
    def _simulate(self):
        n_top0 = self.nail_top0

        def nail_top(depth):
            return NAIL_EXPOSED * (1 - min(max(depth, 0), 1)) + n_top0

        streak, fill = self.streak, self.fill
        period = BASE_PERIOD / min(1 + streak * COMBO_SWAY_STEP, COMBO_SWAY_MAX)
        # start so the first centre crossing (phase 0.25) comes `lead` in
        phase = 0.25 - self.lead / period
        t = 0.0
        last_x, last_phi = -math.cos(2 * math.pi * phase), REST_PHI
        grip = nail_top(0) + FACE_OFFSET
        clear, clear_since = 0.0, -1.0
        slam: Slam | None = None
        hold_until, held_depth = -1.0, 0.0
        split_at, flush_until, drop_start, landed = 0.0, -1.0, 0.0, True
        drop_touched = True
        pending_split = None  # (material, seed) of the block to burst at split_at
        shake = punch = zoom = 0.0
        mi, si = 0, 0  # material index, strike index within it
        material = self.run[0][0]
        server_depth = 0.0
        shown_material = material  # the block on the bench (the old one while held)
        splits: list = []  # (material, start, seed)
        pops: list = []  # (start, seed)
        recs = []
        prev_phase = phase
        done_at = None
        seed = 7
        while True:
            # --- a strike as the hammer crosses the nail, once the block is down
            crossed = math.floor((phase - 0.25) * 2) != math.floor((prev_phase - 0.25) * 2)
            ready = landed and split_at == 0 and drop_start == 0 and mi < len(self.run) and bool(self.run[mi][1])
            if crossed and ready and t > 0.05 and (slam is None or t - slam.start > 0.3):
                depths = self.run[mi][1]
                new_depth = depths[si]
                completed = si == len(depths) - 1
                x_hit = -math.cos(2 * math.pi * phase)
                slam = Slam(t, x_hit, last_x, last_phi, fill, completed)
                self.events.append({"kind": "strike", "t": t, "power": fill, "completed": completed,
                                    "material": material, "combo": streak + 1, "x": x_hit})
                hold_until, held_depth = t + slam.down, server_depth if si > 0 else 0.0
                fill = min(1.0, fill + COMBO_GAIN)
                streak += 1
                period = BASE_PERIOD / min(1 + streak * COMBO_SWAY_STEP, COMBO_SWAY_MAX)
                server_depth = new_depth
                si += 1
                if completed:
                    noticed = t + LATENCY
                    split_at = max(noticed, hold_until) + FLUSH_TIME
                    flush_until = split_at
                    clear_since = noticed
                    drop_start = split_at + NEXT_BLOCK_DELAY
                    pending_split = (material, seed)
                    seed += 1
                    mi += 1
                    si = 0
                    if mi < len(self.run):
                        material = self.run[mi][0]
                        self.events.append({"kind": "banner", "t": noticed, "material": material})
                    server_depth = 0.0
            # --- the burst
            if split_at > 0 and t >= split_at:
                m, sd = pending_split
                splits.append((m, t, sd))
                pops.append((t, sd))
                self.events.append({"kind": "split", "t": t, "material": m, "seed": sd})
                shake = max(shake, SPLIT_SHAKE)
                split_at = 0.0
                if mi < len(self.run):
                    landed = False
                    drop_touched = False
                    shown_material = None
                else:
                    shown_material = None
                    drop_start = 0.0
                    done_at = t
            # --- depth as shown
            if t < hold_until:
                depth = held_depth
            elif t < flush_until:
                depth = 1.0
            else:
                depth = server_depth
            # --- the drop
            drop = 0.0
            nail_hidden = False
            if drop_start > 0 and t >= flush_until:
                dt_ = t - drop_start
                if dt_ < 0:
                    nail_hidden = True
                else:
                    shown_material = self.run[mi][0]
                    drop, touched, resting = drop_offset(dt_)
                    if touched and not drop_touched:
                        drop_touched = True
                        self.events.append({"kind": "land", "t": t, "material": shown_material})
                        shake = max(shake, LAND_SHAKE)
                    if resting:
                        drop_start = 0.0
                        landed = True
                        drop = 0.0
            # --- grip, clear, sway, swing
            target = nail_top(depth) + FACE_OFFSET
            grip += (target - grip) * (1 - math.exp(-STEP * GRIP_RATE))
            clearing = (split_at > 0 and t >= split_at - CLEAR_LEAD) or (split_at == 0 and drop_start > 0)
            struck_since = slam is not None and slam.start > clear_since
            if struck_since:
                clearing = False
            rate = CLEAR_IN if clearing else (4 * CLEAR_IN if struck_since else CLEAR_OUT)
            clear += ((1.0 if clearing else 0.0) - clear) * (1 - math.exp(-STEP * rate))
            x = -math.cos(2 * math.pi * phase)
            phi = REST_PHI
            smear = None
            if slam is not None:
                elapsed = t - slam.start
                if elapsed < slam.down + slam.settle + UP_TIME:
                    top = nail_top(depth)
                    phi_impact = math.asin(min(max((top + FACE_OFFSET - grip) / HANDLE_LENGTH, -1), 1))
                    smear = (slam, elapsed, phi_impact, x)
                    x, phi = slam.pose(elapsed, phi_impact, REST_PHI, x)
                if not slam.impacted and elapsed >= slam.down:
                    slam.impacted = True
                    p = slam.power
                    self.events.append({"kind": "impact", "t": t, "power": p, "completed": slam.completed,
                                        "material": shown_material or material, "depth": depth})
                    shake = max(shake, (0.32 if slam.completed else 0.1) * (1 + 1.6 * p))
                    punch = max(punch, 1 + 4 * p + (2 if slam.completed else 0))
                if elapsed >= slam.down + slam.settle + UP_TIME:
                    slam = None
            last_x, last_phi = x, phi
            zoom += (fill * COMBO_ZOOM - zoom) * (1 - math.exp(-STEP * ZOOM_RATE))
            live_splits = [(m, t - s, sd) for (m, s, sd) in splits if 0 <= t - s < 1.7]
            live_pops = [(t - s, sd) for (s, sd) in pops if 0 <= t - s < 1.2]
            recs.append((t, x, phi, grip, clear, depth, drop, nail_hidden, shown_material,
                         live_splits, live_pops, shake, punch, zoom, streak, fill, smear))
            # --- advance
            shake *= math.exp(-STEP * SHAKE_DECAY)
            punch *= math.exp(-STEP * PUNCH_DECAY)
            prev_phase = phase
            phase += STEP / period
            t += STEP
            idle = mi >= len(self.run) or not self.run[mi][1]  # nothing left to strike
            if done_at is None and idle and landed and split_at == 0 and drop_start == 0:
                done_at = t
            if done_at is not None and t > done_at + self.tail:
                break
            if t > 120:
                raise RuntimeError("take never finished")
        self.recs = recs
        self.duration = recs[-1][0]

    # ------------------------------------------------------------- queries
    def at(self, t: float):
        i = int(round(t / STEP))
        return self.recs[min(max(i, 0), len(self.recs) - 1)]

    def spec(self, t: float) -> dict:
        (_, x, phi, grip, clear, depth, drop, hidden, mat, splits, pops, *_r) = self.at(t)
        spec = {"slab": None if hidden else mat, "drop": drop, "depth": depth, "nail": not hidden,
                "hammer": self.hammer, "x": x * 3.2, "phi": phi, "grip": grip, "clear": clear}
        if splits:
            spec["split"] = splits[-1]
        if pops:
            spec["pop"] = pops[-1]
        return spec

    def camera(self, t: float) -> dict:
        r = self.at(t)
        return {"shake": r[11], "punch": r[12], "zoom": r[13], "combo": r[14], "fill": r[15]}

    def hammer_speed(self, t: float, dt: float = 1 / 120) -> float:
        """How fast the hammer head moves (studs/s), to pick motion-blurred frames."""
        a, b = self.at(t - dt), self.at(t)
        dx = (b[1] - a[1]) * 3.2
        dphi = (b[2] - a[2]) * HANDLE_LENGTH
        return math.hypot(dx, dphi) / dt

    def smear(self, t: float):
        """updateSmear's copies: for k = 1..SMEAR_COPIES, where the swing was
        SMEAR_SPAN * k / SMEAR_COPIES ago, (k, x studs, phi), or [] when no
        slam is under way (copies from before the slam started don't show)."""
        info = self.at(t)[16]
        if info is None:
            return []
        slam, elapsed, phi_impact, x_rest = info
        out = []
        for k in range(1, SMEAR_COPIES + 1):
            at = elapsed - SMEAR_SPAN * k / SMEAR_COPIES
            if at < 0:
                continue
            x, phi = slam.pose(at, phi_impact, REST_PHI, x_rest)
            out.append((k, x * 3.2, phi))
        return out

    def times(self, kind: str):
        return [e["t"] for e in self.events if e["kind"] == kind]


if __name__ == "__main__":
    tk = Take("granite,oak,amethyst", [("oak", [0.34, 0.68, 1.0]), ("gold", [0.5, 1.0])])
    for e in tk.events:
        print(f"{e['t']:6.3f} {e['kind']:7s} {e.get('material', '')} {e.get('power', '')}")
    print("duration", round(tk.duration, 3))
    for t in np.arange(0, 1.2, 0.05):
        s = tk.spec(t)
        print(f"t={t:.2f} x={s['x']:+.2f} phi={s['phi']:+.3f} depth={s['depth']:.2f} grip={s['grip']:.2f}")
