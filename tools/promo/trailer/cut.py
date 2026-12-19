#!/usr/bin/env python3
"""The trailer's cut: which shot plays when, and for the bench shots which
moment of which take (shoot.py's TAKES) each video frame shows.

    python3 cut.py <frames dir>   -> <frames dir>/plan.json for shoot.py

A bench shot plays its take in real time, except a `slow` stretch (take
seconds a..b played at `speed`): the in-between frames are real moments
of the take, posed and rendered, not blended.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

FPS = 30

# kind "bench": take t0..t1; kind "ui": a menu moment; "end": the end card
# (edit.py lays the captions, the menu frames and the transitions over these)
SHOTS = [
    # the hammering first: three Perfects drive the oak nail, the block bursts, gold drops in
    {"name": "open", "kind": "bench", "take": "A", "t0": 0.0, "t1": 3.5},
    # up the rarities: each last blow, the burst, the next block landing
    {"name": "gold", "kind": "bench", "take": "A", "t0": 4.64, "t1": 5.94},
    {"name": "amethyst", "kind": "bench", "take": "A", "t0": 7.24, "t1": 8.54},
    {"name": "emerald", "kind": "bench", "take": "A", "t0": 9.84, "t1": 11.14},
    # the forge: the Hammer page, Combine, the new hammer
    {"name": "forge", "kind": "ui", "dur": 2.4},
    # the new hammer on diamond; a Mythic drops in
    {"name": "new", "kind": "bench", "take": "B", "t0": 0.15, "t1": 2.6},
    # the daily wheel: the spin's start, then its win
    {"name": "wheel", "kind": "ui", "dur": 1.8},
    # the Mythic's last blow in slow motion, the burst, a Divine lands
    {"name": "divine", "kind": "bench", "take": "B", "t0": 3.55, "t1": 5.9,
     "slow": (3.80, 4.00, 0.25)},
    {"name": "end", "kind": "end", "dur": 2.5},
]


def shot_length(s: dict) -> float:
    if s["kind"] != "bench":
        return s["dur"]
    n = s["t1"] - s["t0"]
    if "slow" in s:
        a, b, speed = s["slow"]
        n += (b - a) * (1 / speed - 1)
    return n


def take_time(s: dict, v: float) -> float:
    """The take's time v seconds into a bench shot."""
    t = s["t0"] + v
    if "slow" in s:
        a, b, speed = s["slow"]
        if t > a:
            stretched = (b - a) / speed
            if v - (a - s["t0"]) < stretched:
                return a + (v - (a - s["t0"])) * speed
            return b + (v - (a - s["t0"]) - stretched)
    return t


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
    # stills behind the menus and the end card (no effects)
    for take, t in (("A", 3.6), ("B", 5.9)):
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
