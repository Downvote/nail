"""Materials only the hammers wear: the leather wrapped round a grip, and the
rusty iron of the starter hammer. Registered with tools/maps/materials.py's
RECIPES like the slabs' own."""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "maps"))
from materials import metal_weather, recipe  # noqa: E402
from noise import smoothstep  # noqa: E402
from paint import Out, grime, hexc, mix, ramp, wear  # noqa: E402

STRAP = 0.26  # studs of grip per turn of the strap


@recipe("leather")
def leather(s, N):
    """A leather strap wound round the grip (about the hammer's Z axis):
    pebbled grain, the strap's raised overlapping edges, polish where the
    hand holds it, dirt in the seams."""
    p = s.p
    theta = np.arctan2(p[:, 1], p[:, 0]) / (2 * np.pi)
    turn = p[:, 2] / STRAP + theta
    f = turn - np.floor(turn)
    # each turn overlaps the next: a step up along the strap, a soft fall
    step = smoothstep(0.0, 0.08, f) * (1 - smoothstep(0.82, 1.0, f) * 0.6)
    seam = 1 - smoothstep(0.0, 0.05, f) * smoothstep(1.0, 0.92, f)
    d1, _, _, _ = N.cells(p, 0.02, 0.9)
    pebble = d1**2
    tone = N.fbm(p * [3, 3, 0.8], 3)
    col = ramp(0.5 + 0.3 * tone, [(0, "#2E1A12"), (0.5, "#4A2C1C"), (1, "#6A4128")])
    col = col * (1 - 0.18 * pebble)[:, None]
    # polished where hands grip: the strap's raised middle
    shine = smoothstep(0.2, 0.6, step) * smoothstep(-0.2, 0.5, N.fbm(p * [2, 2, 0.6], 3))
    col = mix(col, col * 1.25, shine * 0.4)
    col = mix(col, hexc("#1A0F0A"), seam * 0.6)
    h = 0.006 * step + 0.0012 * (1 - pebble) - 0.004 * seam
    rgh = 0.68 - 0.22 * shine + 0.1 * seam
    g = grime(s, N, 0.3)
    col = mix(col, col * 0.75, g * 0.4)
    w = wear(s, N, 0.02)
    col = mix(col, col * 1.2, w * 0.4)
    return Out(np.clip(col, 0, 1), h, np.clip(rgh, 0.05, 1), np.zeros(len(p)))


@recipe("rust")
def rust(s, N):
    """Old iron gone to rust: pitted scale in patches, the bare metal still
    showing where it's handled and struck."""
    p = s.p
    patch = smoothstep(-0.25, 0.35, N.fbm(N.warp(p, 0.15, 1.2, 2) * 1.6, 4))
    pits, _ = N.specks(p, 0.03, 0.35, 0.6)
    iron = ramp(0.5 + 0.3 * N.fbm(p * 2, 3), [(0, "#3E3A3A"), (1, "#5E5856")])
    scale = ramp(0.5 + 0.5 * N.fbm(p * 9, 3), [(0, "#4A2412"), (0.5, "#7A3A1A"), (1, "#A85A2A")])
    col = mix(iron, scale, patch * 0.9)
    col = mix(col, hexc("#2A140A"), pits * patch * 0.6)
    h = 0.003 * patch * (0.5 + 0.5 * N.fbm(p * 30, 2)) - 0.004 * pits
    rgh = 0.5 + 0.4 * patch
    met = 0.9 * (1 - patch)
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, met, bright=0.2, polish=0.2)
    return Out(col, h, rgh, met)
