"""Stone Golem (the user's "Stone Golem, Boss Asset Reference" sheet).

A hulking heap of chiselled grey-violet stone: a broad chest with an amber
diamond set in it, a small helmeted head sunk between boulder shoulders,
eyes glowing under the brow, long arms ending in fists of piled boulders,
short thick legs, and an arch of wedge stones rising behind the head with
a glowing channel round it. Moss grows on what faces up.

Stands about 9.7 studs to the top of the arch as modelled.
"""

from __future__ import annotations

import numpy as np

import rig
from rig import Boss, Region, arc_stones, block, boulder, gem, tag
from materials import stone_weather
from noise import hash01, smoothstep
from paint import Out, hexc, mix, ramp

STONE, DARK, CORE, EYE, CHANNEL = 0, 1, 2, 3, 4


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


def channel(s, N):
    """The groove round the arch, glowing amber from deep in the stone."""
    t = 0.5 + 0.5 * N.fbm(s.p * 4, 2)
    col = ramp(t, [(0, "#D07820"), (1, "#FFD27A")])
    return Out(col, _ones(s, 0), _ones(s, 0.4), _ones(s, 0), np.clip(0.7 + 0.3 * t, 0, 1), (1.0, 0.72, 0.3), 2.2)


def build() -> Boss:
    rng = np.random.default_rng(31)
    b = Boss("golem", glow="#FFB84A", seed=31, regions={
        STONE: Region(stone, scale=0.32),
        DARK: Region(dark, scale=0.32),
        CORE: Region(amber, scale=0.6, weight=1.5, cut=True),
        EYE: Region(eye, scale=1.0, weight=0.5),
        CHANNEL: Region(channel, scale=0.5, weight=0.6),
    })
    S, D = tag(STONE), tag(DARK)

    # ---- hips and legs
    hips = b.part("hips", None, pivot=(0.0, 3.3, 0.0))
    block(hips.mesh, (0.0, 3.25, 0.05), (2.9, 1.15, 2.1), rng, S, cut=0.2, taper=(1.08, 1.05))
    block(hips.mesh, (0.0, 2.75, -0.15), (1.3, 0.7, 1.5), rng, D, cut=0.25)  # the loin stone
    thigh = b.part("thigh_l", "hips", pivot=(-1.15, 3.0, 0.0))
    block(thigh.mesh, (-1.25, 2.45, 0.0), (1.45, 1.35, 1.55), rng, S, cut=0.22, taper=(1.1, 1.1))
    shin = b.part("shin_l", "thigh_l", pivot=(-1.3, 1.75, 0.0))
    block(shin.mesh, (-1.32, 1.12, 0.0), (1.5, 1.15, 1.6), rng, S, cut=0.2, taper=(1.12, 1.08))
    block(shin.mesh, (-1.35, 0.32, -0.22), (1.85, 0.64, 2.2), rng, S, cut=0.24, taper=(0.9, 0.88))  # the foot
    block(shin.mesh, (-1.28, 1.78, -0.62), (0.9, 0.62, 0.5), rng, D, cut=0.3)  # the knee
    b.mirror(thigh, "thigh_r", "hips")
    b.mirror(shin, "shin_r", "thigh_r")

    # ---- chest, with the core set in it
    chest = b.part("chest", "hips", pivot=(0.0, 3.9, 0.0))
    block(chest.mesh, (0.0, 4.25, 0.05), (2.7, 0.95, 1.95), rng, D, cut=0.25)  # the waist
    block(chest.mesh, (0.0, 5.75, 0.0), (4.3, 2.35, 2.75), rng, S, cut=0.18, taper=(1.12, 1.0))
    block(chest.mesh, (0.0, 7.05, 0.25), (3.2, 0.7, 2.1), rng, S, cut=0.28)  # the collar stone
    for sx in (-1, 1):  # the pectoral slabs either side of the core
        block(chest.mesh, (sx * 1.15, 6.05, -1.35), (1.55, 1.25, 0.55), rng, S, cut=0.25,
              rot=rig.Ry(-sx * 12))
    # the core's frame: four stones round a diamond
    for a in range(4):
        ang = np.pi / 4 + a * np.pi / 2
        c = np.array([np.cos(ang) * 0.62, 5.5 + np.sin(ang) * 0.62, -1.45])
        block(chest.mesh, c, (0.78, 0.3, 0.42), rng, D, cut=0.3, jitter=0.03, rot=rig.Rz(np.degrees(ang) + 90))
    core = b.part("core", "chest", pivot=(0.0, 5.5, -1.5))
    gem(core.mesh, (0.0, 5.5, -1.55), 0.56, 0.3, tag(CORE), sides=4)

    # ---- head, sunk between the shoulders
    head = b.part("head", "chest", pivot=(0.0, 7.0, -0.45))
    block(head.mesh, (0.0, 7.55, -0.55), (1.45, 1.25, 1.4), rng, S, cut=0.24, taper=(0.9, 0.92))
    block(head.mesh, (0.0, 8.2, -0.5), (1.05, 0.38, 1.05), rng, D, cut=0.3)  # the helm's crown
    block(head.mesh, (0.0, 7.88, -1.2), (1.6, 0.32, 0.4), rng, D, cut=0.25)  # the brow
    block(head.mesh, (0.0, 7.18, -1.15), (0.95, 0.5, 0.42), rng, S, cut=0.3, taper=(1.15, 1.0))  # the jaw
    for sx in (-1, 1):
        block(head.mesh, (sx * 0.34, 7.62, -1.27), (0.34, 0.12, 0.08), rng, tag(EYE), cut=0.2, jitter=0.0,
              rot=rig.Rz(sx * 10))

    # ---- the arch behind
    arch = b.part("arch", "chest", pivot=(0.0, 6.9, 1.1))
    AR, AY = 2.95, 6.7
    arc_stones(arch.mesh, (0.0, AY, 1.15), AR, 0.9, 0.85, np.radians(-10), np.radians(190), 11, rng, S)
    ring = rig.Mesh()
    a = np.linspace(np.radians(-4), np.radians(184), 40)
    loops = []
    for ang in a:  # a thin glowing band let into the arch's face
        cx, cy = np.cos(ang), np.sin(ang)
        lo, hi = AR - 0.11, AR + 0.11
        loops.append(np.array([[cx * lo, AY + cy * lo, 0.8], [cx * hi, AY + cy * hi, 0.8],
                               [cx * hi, AY + cy * hi, 0.58], [cx * lo, AY + cy * lo, 0.58]]))
    ring.loft(np.eye(4), loops, tag(CHANNEL), caps=(True, True), flat=True)
    arch.mesh.charts += ring.charts

    # ---- arms: a boulder shoulder, a stacked arm, a fist of piled stones
    sh = b.part("arm_l", "chest", pivot=(-2.45, 6.55, 0.0))
    boulder(sh.mesh, (-3.05, 6.9, 0.05), (1.7, 1.45, 1.65), rng, S, n=22, rough=0.08)
    block(sh.mesh, (-3.25, 5.45, 0.0), (1.35, 1.5, 1.35), rng, S, cut=0.22)
    fore = b.part("forearm_l", "arm_l", pivot=(-3.2, 4.8, 0.0))
    block(fore.mesh, (-3.3, 4.45, -0.05), (1.05, 0.55, 1.1), rng, D, cut=0.3)  # the elbow
    block(fore.mesh, (-3.5, 3.55, -0.1), (1.6, 1.45, 1.6), rng, S, cut=0.2, taper=(1.12, 1.1))
    fist = b.part("fist_l", "forearm_l", pivot=(-3.5, 2.9, -0.1))
    block(fist.mesh, (-3.65, 2.05, 0.05), (1.9, 1.7, 1.8), rng, S, cut=0.2, taper=(1.05, 1.05))  # the hand
    for k, dx in enumerate((-0.62, 0.0, 0.62)):  # three knuckle stones across the front
        block(fist.mesh, (-3.65 + dx, 2.35 - 0.08 * k, -0.95), (0.62, 0.75, 0.62), rng, S, cut=0.25,
              rot=rig.Rx(8))
    block(fist.mesh, (-3.65 + 0.95, 1.75, -0.55), (0.55, 0.85, 0.9), rng, S, cut=0.25)  # the thumb
    b.mirror(sh, "arm_r", "chest")
    b.mirror(fore, "forearm_r", "arm_r")
    b.mirror(fist, "fist_r", "forearm_r")
    return b
