"""Stone Golem (the user's "Stone Golem, Boss Asset Reference" sheet).

A hulking heap of chiselled grey-violet stone: a broad chest with an amber
diamond set in it, a small helmeted head sunk between boulder shoulders,
eyes glowing under the brow, long arms ending in fists of piled boulders,
short thick legs, and an arch of wedge stones rising behind the head.

The mesh is the sheet's clay render lifted into 3D (tools/bosses/lift.py:
every facet a flat polygon bounded by the render's white lines), cut into
parts by the outlines below and closed into solids (liftparts.py). Outlines
and pivots are in pixels of the clay crop (ref/golem.json "clay" box).

Stands 10 studs to the top of the arch as modelled.
"""

from __future__ import annotations

import numpy as np

import liftparts as lp
from rig import Boss, Region
from materials import stone_weather
from noise import hash01, smoothstep
from paint import Out, mix, ramp

STONE, DARK, CORE, EYE = 0, 1, 2, 3


def _ones(s, v=1.0):
    return np.full(len(s), float(v))


def stone(s, N):
    """Grey-violet stone: broad mottling, a tone of its own for each block,
    fine grain, chipped and worn at the edges, dirt in the hollows, and moss
    on what faces up."""
    p = s.p
    _, _, ids, _ = N.cells(p, 0.5, 0.9)  # big patches: one block's stone against the next
    tone = hash01(ids, N.seed) - 0.5
    t = 0.5 + 0.28 * N.fbm(p * 0.9, 4) + 0.18 * tone + 0.08 * N.fbm(p * 6, 3)
    col = ramp(t, [(0, "#5E5A68"), (0.45, "#827D8C"), (0.8, "#A29DAA"), (1, "#B9B4BF")])
    h = 0.0022 * N.fbm(p * 7, 4) + 0.0012 * N.fbm(p * 22, 2)
    rgh = 0.86 + 0.06 * N.fbm(p * 3, 2)
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#B4AFBA", chip=0.07, reach=0.08, dirt=0.3)
    up = np.clip(s.n[:, 1], 0, 1)
    moss = smoothstep(0.55, 0.85, up) * smoothstep(0.1, 0.45, N.fbm(p * 1.3 + 7.0, 4) + 0.25 * up)
    moss *= smoothstep(0.0, 0.03, s.edge) * 0.4 + 0.6  # thinner on the very edges
    mcol = ramp(0.5 + 0.5 * N.fbm(p * 9, 3), [(0, "#4F6A2A"), (0.6, "#6E8A34"), (1, "#8FA845")])
    col = mix(col, mcol, moss)
    h = h + 0.004 * moss * (0.6 + 0.4 * N.fbm(p * 30, 2))
    rgh = rgh * (1 - moss) + 0.95 * moss
    return Out(col, h, rgh, _ones(s, 0))


def dark(s, N):
    """The darker stone of the joints, the core's frame and the helm."""
    o = stone(s, N)
    return Out(o.albedo * np.array([0.62, 0.6, 0.66]), o.height, o.rough, o.metal)


def amber(s, N):
    """The core: a cut amber stone lit from within, palest at its heart."""
    p = s.p
    r = np.linalg.norm(p - p.mean(0), axis=1)
    heart = 1 - smoothstep(0.0, 0.35, r)
    col = ramp(0.55 + 0.45 * heart + 0.1 * N.fbm(p * 12, 2), [(0, "#C8701E"), (0.5, "#F2A23A"), (1, "#FFE7A0")])
    h = 0.0006 * N.fbm(p * 20, 2)
    return Out(col, h, _ones(s, 0.18), _ones(s, 0), np.clip(0.55 + 0.45 * heart, 0, 1), (1.0, 0.72, 0.3), 2.2)


def eye(s, N):
    col = ramp(0.7 + 0.3 * N.fbm(s.p * 10, 2), [(0, "#F0A030"), (1, "#FFE9A8")])
    return Out(col, _ones(s, 0), _ones(s, 0.3), _ones(s, 0), _ones(s, 1.0), (1.0, 0.72, 0.3), 2.2)


SPEC = lp.Spec(
    parts=[  # front-most first: where outlines overlap the earlier one wins
        lp.PartSpec("fist_r", "arm_r", (110, 155), [(12, 165), (45, 150), (100, 145), (140, 165), (155, 200),
                                                    (155, 250), (140, 285), (95, 300), (40, 290), (12, 240)]),
        lp.PartSpec("fist_l", "arm_l", (375, 175), [(330, 175), (370, 168), (405, 170), (440, 195), (452, 240),
                                                    (440, 285), (410, 300), (365, 298), (340, 270), (328, 225)]),
        lp.PartSpec("arm_r", "chest", (160, 100), [(55, 80), (85, 58), (125, 50), (165, 60), (172, 95), (168, 140),
                                                   (150, 158), (110, 158), (80, 140), (58, 125)]),
        lp.PartSpec("arm_l", "chest", (325, 100), [(312, 80), (350, 75), (390, 85), (398, 120), (395, 155),
                                                   (370, 172), (335, 175), (318, 150), (318, 110)]),
        lp.PartSpec("leg_r", "hips", (200, 205), [(150, 205), (185, 195), (230, 200), (240, 240), (232, 285),
                                                  (240, 312), (125, 312), (125, 285), (145, 250)]),
        lp.PartSpec("leg_l", "hips", (290, 205), [(255, 205), (290, 198), (330, 205), (340, 250), (350, 285),
                                                  (365, 312), (255, 312), (255, 285), (250, 240)]),
        lp.PartSpec("head", "chest", (242, 100), [(203, 50), (222, 40), (262, 40), (280, 55), (282, 80), (276, 100),
                                                  (240, 104), (210, 98), (200, 75)]),
        lp.PartSpec("chest", "hips", (245, 195), [(165, 62), (215, 60), (275, 60), (320, 72), (330, 110),
                                                  (318, 165), (300, 200), (270, 208), (235, 208), (200, 195),
                                                  (175, 170), (165, 120)]),
        lp.PartSpec("hips", None, (245, 205), [(205, 190), (285, 190), (290, 225), (255, 240), (215, 232)]),
        lp.PartSpec("arch", "chest", (240, 75), [(150, 62), (152, 45), (165, 28), (185, 15), (210, 6), (240, 2),
                                                 (270, 6), (295, 15), (315, 32), (328, 52), (332, 80), (305, 78),
                                                 (300, 52), (285, 35), (262, 25), (240, 22), (215, 25), (195, 35),
                                                 (180, 50), (172, 70)]),
    ],
    regions={
        DARK: [[(255, 100), (280, 136), (255, 170), (229, 138)]],  # the core's frame
        CORE: [[(268, 116), (282, 137), (268, 161), (244, 138)]],
    },
    insets=[
        lp.Inset("head", [(249, 74), (255, 73), (255, 77), (249, 78)], EYE),
        lp.Inset("head", [(258, 73), (265, 74), (265, 78), (258, 77)], EYE),
    ],
    base=STONE,
)


def build() -> Boss:
    return lp.build("golem", SPEC, glow="#FFB84A", seed=31, regions={
        STONE: Region(stone, scale=0.32),
        DARK: Region(dark, scale=0.32),
        CORE: Region(amber, scale=0.6, weight=1.5, cut=True),
        EYE: Region(eye, scale=1.0, weight=0.5),
    })
