#!/usr/bin/env python3
"""The trailer's cut: which shot plays when, and for the bench shots which
moment of which take (shoot.py's TAKES) each video frame shows.

    python3 cut.py <frames dir>   -> <frames dir>/plan.json for shoot.py

A bench shot plays its take in real time, except its `slow` stretches
(take seconds a..b played at `speed`): the in-between frames are real
moments of the take, posed and rendered, not blended.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

FPS = 30

# kind "bench": take t0..t1; kind "ui": a menu moment (edit.py lays the
# captions, the menu frames and the transitions over these). The daily wheel
# and the end card (the icon and name) were cut (request: "remove the daily
# wheel part, and for the ending part with the icon and name"): the video
# ends on the snapped Halo Nebula nail's block splitting.
SHOTS = [
    # the hammering first: a Perfect, a Good and an off-centre blow that
    # leans the oak nail over, a Perfect drives it home, the block bursts,
    # gold drops in (request: "Show good and off center hits in the first
    # part")
    {"name": "open", "kind": "bench", "take": "C", "t0": 0.0, "t1": 4.5},
    # up the rarities: each last blow, the burst, the next block landing
    {"name": "gold", "kind": "bench", "take": "A", "t0": 4.64, "t1": 5.94},
    {"name": "amethyst", "kind": "bench", "take": "A", "t0": 7.24, "t1": 8.54},
    {"name": "emerald", "kind": "bench", "take": "A", "t0": 9.84, "t1": 11.14},
    # the forge: the Hammer page, Combine, the new hammer
    {"name": "forge", "kind": "ui", "dur": 2.4},
    # the new hammer on diamond; a Mythic drops in
    {"name": "new", "kind": "bench", "take": "B", "t0": 0.15, "t1": 2.6},
    # the Mythic's last blow in slow motion, the burst, Halo Nebula lands; two
    # off-centre blows bend it over and the third snaps it (slowed too), the
    # stub stands, the block splits (request: "For the last portion, make
    # the player snap the final nail")
    {"name": "divine", "kind": "bench", "take": "D", "t0": 3.55, "t1": 9.05,
     "slow": [(3.80, 4.00, 0.25), (7.40, 7.62, 0.35)]},
]


def slows(s: dict) -> list:
    """A bench shot's slow stretches (a, b, speed), in order."""
    return [tuple(x) for x in s.get("slow", [])]


def shot_length(s: dict) -> float:
    if s["kind"] != "bench":
        return s["dur"]
    n = s["t1"] - s["t0"]
    for a, b, speed in slows(s):
        n += (b - a) * (1 / speed - 1)
    return n


def take_time(s: dict, v: float) -> float:
    """The take's time v seconds into a bench shot."""
    t, left = s["t0"], v
    for a, b, speed in slows(s):
        if t + left <= a:
            return t + left
        left -= a - t
        stretched = (b - a) / speed
        if left < stretched:
            return a + left * speed
        left -= stretched
        t = b
    return t + left


def timeline():
    """Every shot with its start and end in the video."""
    at = 0.0
    out = []
    for s in SHOTS:
        n = shot_length(s)
        out.append({**s, "start": at, "end": at + n})
        at += n
    return out


def frames():
    """(frame index, shot, seconds into the shot) for every video frame."""
    tl = timeline()
    total = tl[-1]["end"]
    n = int(round(total * FPS))
    for i in range(n):
        v = i / FPS
        for s in tl:
            if s["start"] <= v + 1e-9 < s["end"]:
                yield i, s, v - s["start"]
                break


def bench_name(take: str, t: float) -> str:
    return f"{take}_{int(round(t * 1000)):05d}.png"


def plan(out_dir: Path) -> list:
    seen = {}
    for _, s, v in frames():
        if s["kind"] != "bench":
            continue
        t = take_time(s, v)
        name = bench_name(s["take"], t)
        seen[name] = {"take": s["take"], "t": round(t, 4), "out": str(out_dir / name)}
    # the still behind the menus (no effects)
    for take, t in (("A", 3.6),):
        name = "still_" + bench_name(take, t)
        seen[name] = {"take": take, "t": t, "out": str(out_dir / name), "fx": False}
    return list(seen.values())


if __name__ == "__main__":
    d = Path(sys.argv[1])
    d.mkdir(parents=True, exist_ok=True)
    p = plan(d)
    # stills first, so the menus can be composed while the rest render
    p.sort(key=lambda f: (not Path(f["out"]).name.startswith("still_"), f["out"]))
    (d / "plan.json").write_text(json.dumps(p, indent=1))
    tl = timeline()
    for s in tl:
        print(f"{s['start']:6.2f} {s['end']:6.2f} {s['name']}")
    print(len(p), "bench frames;", round(tl[-1]["end"], 2), "s")
