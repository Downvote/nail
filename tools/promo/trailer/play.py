#!/usr/bin/env python3
"""The bench's timeline for the trailer, by the game's own rules.

A take is a hammer and a run of materials, each with its strikes. A
strike given as a number is a Perfect that leaves the nail that deep,
thrown as the swaying hammer crosses over the nail's head, as soon as the
block is down. A strike given as a dict is thrown off the head:

    {"q": "Good", "off": 0.24, "d": 0.5}    # 0.24 sway units right of the head
    {"q": "Off", "off": 0.07, "snap": True}  # the third Off: the nail snaps

"off" is the hammer's distance from the head when it comes down (Run's
offset, in sway units), "d" the depth after (not for a snap). The take
checks each against the game's rules (Run.windows for its hammer and the
material, WINDOWS here) and fails if the quality or the snap doesn't come
out as written. The bend each glancing blow puts in, the lean it shows, the
Off count and the snap follow Run.strikeNail; a snapped nail stands as a
stub for LOST_HOLD, its head and a length of shank fly off
(flingNailTop), and the block splits without the nail popping out.

The take is stepped at 600 Hz with the client's rules, so any frame or
sub-frame can be posed and every effect starts when the game starts it:

  Client.Controllers.StationRenderer
    startSlam / slamPose      the swing: DOWN_TIME, WINDUP (backIn),
                              OVERSHOOT and the spring, SETTLE_TIME, UP_TIME
    updateView                gripY easing (rate 10), the hold until the blow
                              lands, the flush (FLUSH_TIME), the split, the
                              drop (DROP_HEIGHT, DROP_GRAVITY, DROP_HOPS) after
                              NEXT_BLOCK_DELAY, the clear offset (CLEAR_LEAD,
                              CLEAR_IN / CLEAR_OUT)
    playImpact / splitBlock / touchDown   which effects fire, and when
    nailLean / poseNail / nailTopY / flingNailTop   the bent nail, the stub
  Client.Controllers.RunController   shake, zoom punch, combo zoom
  Shared.Logic.Run              sway (-cos of the phase), retimeSway keeping
                                the phase, swaySpeed from the streak,
                                combo fill (COMBO_GAIN) and power,
                                headOffset, strikeNail's bend and snap,
                                loseNail (the combo goes with the nail)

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
# Run.strikeNail / Config
QUALITY_DEPTH = {"Perfect": 1.0, "Good": 0.6, "Off": 0.25}
COMBO_GAINS = {"Perfect": COMBO_GAIN, "Good": 0.06, "Off": 0.03}
COMBO_BONUS = 2.0  # strength = 1 + fill * COMBO_BONUS
BEND_PER_OFFSET, BEND_PER_GAP, BEND_FACTOR = 2.0, 1.4, 0.70  # bendFactor: every material the takes use
PERFECT_STRAIGHTEN = 0.1
OFF_SNAP = 3
CONTACT = 0.422  # past this the hammer misses the nail
MAX_TILT = math.radians(35)
NAIL_LENGTH, SWAY_HALF_WIDTH = 3.4, 3.2  # Config.NAIL_EXPOSED (the logic's nail), SWAY_HALF_WIDTH
SNAP_BREATHER = 1.2
# StationRenderer
NAIL_LOOK = 0.55
STUB = 0.3  # what's left standing of a snapped nail
LOST_HOLD = FLUSH_TIME + 0.75 * SNAP_BREATHER
FLING_LIFE = 3.0  # Debris:AddItem(piece, 3)
SNAP_SHAKE = 0.45
QUALITY_SHAKE = {"Perfect": 0.1, "Good": 0.07, "Off": 0.1}

# Run.windows (perfect, good) and Run.past for the takes' hammers, from the
# game's own logic (a Lune spec printing them; contact is CONTACT for all)
WINDOWS = {
    "granite,oak,amethyst": {
        "oak": (0.153, 0.291, 0.00), "gold": (0.087, 0.164, 0.55), "amethyst": (0.082, 0.155, 0.64),
        "emerald": (0.068, 0.129, 0.91), "sapphire": (0.059, 0.113, 1.12), "diamond": (0.040, 0.076, 1.73),
        "supernova": (0.017, 0.031, 4.35), "halonebula": (0.017, 0.031, 6.40)},
    "diamond,sapphire,diamond": {
        "oak": (0.169, 0.322, 0.00), "gold": (0.146, 0.277, 0.00), "amethyst": (0.144, 0.273, 0.00),
        "emerald": (0.138, 0.263, 0.00), "sapphire": (0.135, 0.256, 0.00), "diamond": (0.103, 0.196, 0.00),
        "supernova": (0.020, 0.039, 2.26), "halonebula": (0.018, 0.035, 4.30)},
}

MATERIALS = {
    # id: (name, 1 in, rarity, colour, impact)
    "oak": ("Oak", 4, "Common", "#A5603A", "wood"),
    "gold": ("Gold", 60, "Uncommon", "#F2B33A", "metal"),
    "amethyst": ("Amethyst", 75, "Uncommon", "#9A5CD6", "crystal"),
    "emerald": ("Emerald", 150, "Rare", "#2FBF6A", "crystal"),
    "sapphire": ("Sapphire", 250, "Rare", "#2F62E0", "crystal"),
    "diamond": ("Diamond", 1100, "Epic", "#E8F4FF", "crystal"),
    "supernova": ("Supernova", 510_000, "Mythic", "#FF7A30", "crystal"),
    "halonebula": ("Halo Nebula", 58_900_000, "Exalted", "#DE78AE", "crystal"),
}

# every hammer part colour the takes use (Config)
MATERIAL_COLOURS = {k: v[3] for k, v in MATERIALS.items()} | {"granite": "#7C7282"}


def lerp(r, t):
    return r[0] + (r[1] - r[0]) * t


def sign(x: float) -> float:
    return 1.0 if x > 0 else (-1.0 if x < 0 else 0.0)


def nail_lean(depth: float, bend: float, snapped: bool = False):
    """StationRenderer.nailLean: (exposed studs, drawn tilt in radians)."""
    exposed = NAIL_EXPOSED * (1 - min(max(depth, 0.0), 1.0))
    if snapped:
        exposed = min(exposed, STUB)
    lean = math.sin(min(max(bend, -1.0), 1.0) * MAX_TILT) / NAIL_LOOK
    return exposed, math.asin(min(max(lean, -0.9), 0.9))


def head_offset(depth: float, bend: float) -> float:
    """Run.headOffset: the head's x, in sway units."""
    exposed = NAIL_LENGTH * (1 - min(max(depth, 0.0), 1.0))
    return math.sin(min(max(bend, -1.0), 1.0) * MAX_TILT) * exposed / SWAY_HALF_WIDTH


def classify(distance: float, perfect: float, good: float) -> str:
    if distance <= perfect:
        return "Perfect"
    if distance <= good:
        return "Good"
    return "Off" if distance <= CONTACT else "Miss"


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
    quality: str = "Perfect"
    snapped: bool = False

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

        def nail_top(depth, bend=0.0, snapped=False):
            """nailTopY: the head's top (a stub's top) over the nail point."""
            if bend == 0.0 and not snapped:
                return NAIL_EXPOSED * (1 - min(max(depth, 0), 1)) + n_top0
            exposed, tilt = nail_lean(depth, bend, snapped)
            return (exposed if snapped else exposed + n_top0) * math.cos(tilt)

        windows = WINDOWS.get(self.hammer, {})

        streak, fill = self.streak, self.fill
        period = BASE_PERIOD / min(1 + streak * COMBO_SWAY_STEP, COMBO_SWAY_MAX)
        # start so the first centre crossing (phase 0.25) comes `lead` in
        phase = 0.25 - self.lead / period
        t = 0.0
        last_x, last_phi = -math.cos(2 * math.pi * phase), REST_PHI
        grip = nail_top(0) + FACE_OFFSET
        clear, clear_since = 0.0, -1.0
        slam: Slam | None = None
        hold_until, held_depth, held_bend = -1.0, 0.0, 0.0
        server_bend, offs, lost_hold = 0.0, 0, False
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
        flings: list = []  # (start, direction, depth, bend, seed): a snapped nail's top flying off
        recs = []
        prev_phase = phase
        done_at = None
        seed = 7
        while True:
            # --- a strike as the hammer crosses its mark, once the block is down
            ready = landed and split_at == 0 and drop_start == 0 and mi < len(self.run) and bool(self.run[mi][1])
            strike, mark = None, 0.0
            if ready:
                strike = self.run[mi][1][si]
                if not isinstance(strike, dict):
                    strike = {"q": "Perfect", "off": 0.0, "d": float(strike)}
                # where the hammer must be: over the head, plus the strike's offset
                mark = head_offset(server_depth, server_bend) + strike.get("off", 0.0)
            if mark == 0.0:  # over the middle: the sway's centre crossings
                crossed = math.floor((phase - 0.25) * 2) != math.floor((prev_phase - 0.25) * 2)
            else:
                crossed = (-math.cos(2 * math.pi * phase) - mark) * (-math.cos(2 * math.pi * prev_phase) - mark) <= 0
            if crossed and ready and t > 0.05 and (slam is None or t - slam.start > 0.3):
                x_hit = -math.cos(2 * math.pi * phase)
                # Run.strikeNail: the quality, the bend, the Off count, the snap
                offset = x_hit - head_offset(server_depth, server_bend)
                perfect, good, past = windows[material]
                quality = classify(abs(offset), perfect, good)
                if quality != strike["q"]:
                    raise ValueError(f"{material} strike {si + 1}: {quality}, not {strike['q']} "
                                     f"(off {offset:+.3f}; perfect {perfect}, good {good})")
                strength = 1 + fill * COMBO_BONUS
                if quality == "Perfect":
                    bend_delta = -sign(server_bend) * min(abs(server_bend), PERFECT_STRAIGHTEN)
                else:
                    bend_delta = (sign(offset) * (abs(offset) - perfect) * BEND_PER_OFFSET * BEND_FACTOR
                                  * BEND_PER_GAP ** past * (0.75 + 0.25 * strength))
                new_bend = server_bend + bend_delta
                offs += quality == "Off"
                snapping = abs(new_bend) >= 1 or offs >= OFF_SNAP
                if snapping != bool(strike.get("snap")):
                    raise ValueError(f"{material} strike {si + 1}: snap {snapping} (bend {new_bend:+.2f}, offs {offs})")
                new_depth = server_depth if snapping else strike["d"]
                completed = not snapping and new_depth >= 1 - 1e-9
                slam = Slam(t, x_hit, last_x, last_phi, fill, completed)
                slam.quality, slam.snapped = quality, snapping
                self.events.append({"kind": "strike", "t": t, "power": fill, "completed": completed,
                                    "material": material, "combo": 0 if snapping else streak + 1, "x": x_hit,
                                    "quality": quality, "offs": offs, "snapped": snapping,
                                    "bend": server_bend if snapping else new_bend})
                hold_until, held_depth = t + slam.down, server_depth if si > 0 else 0.0
                held_bend = server_bend
                if snapping:  # loseNail: the combo goes with the nail
                    fill, streak = 0.0, 0
                else:
                    fill = min(1.0, fill + COMBO_GAINS[quality])
                    streak += 1
                period = BASE_PERIOD / min(1 + streak * COMBO_SWAY_STEP, COMBO_SWAY_MAX)
                server_depth, server_bend = new_depth, new_bend
                si += 1
                if snapping:
                    noticed = t + LATENCY
                    split_at = max(noticed, hold_until) + LOST_HOLD
                    flush_until = split_at
                    clear_since = noticed
                    drop_start = split_at + NEXT_BLOCK_DELAY
                    pending_split = (material, seed, True)
                    lost_hold = True
                    seed += 1
                    mi += 1
                    si = 0
                    if mi < len(self.run):
                        material = self.run[mi][0]
                        self.events.append({"kind": "banner", "t": noticed, "material": material})
                    server_depth, server_bend, offs = 0.0, 0.0, 0
                elif completed:
                    lost_hold = False
                    noticed = t + LATENCY
                    split_at = max(noticed, hold_until) + FLUSH_TIME
                    flush_until = split_at
                    clear_since = noticed
                    drop_start = split_at + NEXT_BLOCK_DELAY
                    pending_split = (material, seed, False)
                    seed += 1
                    mi += 1
                    si = 0
                    if mi < len(self.run):
                        material = self.run[mi][0]
                        self.events.append({"kind": "banner", "t": noticed, "material": material})
                    server_depth, server_bend, offs = 0.0, 0.0, 0
            # --- the burst (a snapped nail's stub doesn't pop out)
            if split_at > 0 and t >= split_at:
                m, sd, lost = pending_split
                splits.append((m, t, sd))
                if not lost:
                    pops.append((t, sd))
                self.events.append({"kind": "split", "t": t, "material": m, "seed": sd, "lost": lost})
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
            # --- depth and bend as shown; a lost nail stands as a stub
            stub = lost_hold and t < flush_until
            if t < hold_until or stub:
                depth, bend = held_depth, held_bend
            elif t < flush_until:
                depth, bend = 1.0, held_bend * 0.3
            else:
                depth, bend = server_depth, server_bend
            snapped_now = stub and (slam is None or slam.impacted)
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
            target = nail_top(depth, bend, snapped_now) + FACE_OFFSET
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
                    top = nail_top(depth, bend, snapped_now)
                    phi_impact = math.asin(min(max((top + FACE_OFFSET - grip) / HANDLE_LENGTH, -1), 1))
                    smear = (slam, elapsed, phi_impact, x)
                    x, phi = slam.pose(elapsed, phi_impact, REST_PHI, x)
                if not slam.impacted and elapsed >= slam.down:
                    slam.impacted = True
                    p = slam.power
                    self.events.append({"kind": "impact", "t": t, "power": p, "completed": slam.completed,
                                        "material": shown_material or material, "depth": depth,
                                        "quality": slam.quality, "snapped": slam.snapped, "bend": bend})
                    if slam.snapped:
                        # flingNailTop(view, visual.bend): the logic's nail is the next one by
                        # now, straight, so the top always flies off to the right
                        flings.append((t, 1.0, depth, bend, seed))
                        amount = SNAP_SHAKE
                    else:
                        amount = 0.32 if slam.completed else QUALITY_SHAKE[slam.quality]
                    shake = max(shake, amount * (1 + 1.6 * p))
                    punch = max(punch, 1 + 4 * p + (2 if slam.completed else 0))
                if elapsed >= slam.down + slam.settle + UP_TIME:
                    slam = None
            last_x, last_phi = x, phi
            zoom += (fill * COMBO_ZOOM - zoom) * (1 - math.exp(-STEP * ZOOM_RATE))
            live_splits = [(m, t - s, sd) for (m, s, sd) in splits if 0 <= t - s < 1.7]
            live_pops = [(t - s, sd) for (s, sd) in pops if 0 <= t - s < 1.2]
            live_flings = [(t - s, *rest) for (s, *rest) in flings if 0 <= t - s < FLING_LIFE]
            recs.append((t, x, phi, grip, clear, depth, drop, nail_hidden, shown_material,
                         live_splits, live_pops, shake, punch, zoom, streak, fill, smear,
                         bend, snapped_now, live_flings))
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
        r = self.at(t)
        (_, x, phi, grip, clear, depth, drop, hidden, mat, splits, pops) = r[:11]
        bend, snapped, flings = r[17:20]
        spec = {"slab": None if hidden else mat, "drop": drop, "depth": depth, "nail": not hidden,
                "hammer": self.hammer, "x": x * 3.2, "phi": phi, "grip": grip, "clear": clear}
        if bend:
            spec["bend"] = bend
        if snapped:
            spec["snapped"] = True
        if splits:
            spec["split"] = splits[-1]
        if pops:
            spec["pop"] = pops[-1]
        if flings:
            spec["fling"] = flings[-1]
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
