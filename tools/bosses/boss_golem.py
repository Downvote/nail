"""Stone Golem (the user's "Stone Golem, Boss Asset Reference" sheet).

A hulking heap of chiselled grey-violet stone: a broad chest with an amber
diamond set in it, a small helmeted head sunk between boulder shoulders,
eyes glowing under the brow, long arms ending in fists of piled boulders,
short thick legs, and an arch of wedge stones rising behind the head with
a glowing channel round it. Moss grows on what faces up.

Built block by block from the sheet's traced views (tools/bosses/ref/
golem.json: front, back, left and right silhouettes at 10 units to the top
of the arch) and the clay render's white wireframe: every stone a bevelled
block with a cross of edges on each face (rig.pillow), the fists, shoulders,
legs and head each several stones pressed together where the wireframe
draws them apart. tools/bosses/fit.py scores the match.

Stands 10 studs to the top of the arch as modelled.
"""

from __future__ import annotations

import numpy as np

import rig
from rig import Boss, Region, gem, pillow, tag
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
    J: dict = {}

    # Everything is modelled on the golem's left (x < 0, the right of the
    # sheet's front view) and mirrored. Measurements in the comments are
    # the traced front view's (x, y) and the side views' z, front at -z.

    # ---- hips: the pelvis stone, the groin plate between the thighs
    hips = b.part("hips", None, pivot=(0.0, 3.4, 0.0))
    pillow(hips.mesh, (-1.9, 1.9), (2.95, 3.85), (-1.4, 1.3), S, bevel=0.14, taper=(0.94, 1.0), **J)
    rig.prism(hips.mesh, [(-0.75, 3.5), (0.75, 3.5), (0.13, 2.45), (-0.13, 2.45)], -1.62, -0.92, S, bevel=0.1)

    # ---- legs: a dark thigh joint, a knee stone, a shin tapering up from a
    # wide foot with a ledge of three toes in front (front view: foot
    # x -3.2..-0.75, shin 2.3 wide at y 1 and 1.85 at y 2; sides: toes to
    # z -2.4, heel at 1.5)
    thigh = b.part("thigh_l", "hips", pivot=(-1.45, 3.1, 0.0))
    pillow(thigh.mesh, (-2.05, -0.8), (2.55, 3.35), (-0.95, 0.95), D, bevel=0.12, **J)
    pillow(thigh.mesh, (-2.48, -0.62), (1.95, 3.05), (-1.78, -0.1), S, bevel=0.24, taper=(0.9, 0.85), **J)
    shin = b.part("shin_l", "thigh_l", pivot=(-1.6, 2.3, -0.3))
    pillow(shin.mesh, (-2.95, -1.82), (0.85, 2.2), (-1.45, 1.25), S, bevel=0.18, taper=(0.82, 0.92),
           shear=(0.1, 0.0), **J)
    pillow(shin.mesh, (-1.85, -0.68), (0.85, 2.25), (-1.45, 1.25), S, bevel=0.18, taper=(0.82, 0.92),
           shear=(-0.08, 0.0), **J)
    pillow(shin.mesh, (-3.25, -0.7), (0.0, 0.98), (-1.6, 1.55), S, bevel=0.2, bulge=0.06,
           cuts=[((0.0, 0.62, -1.6), (0.0, 0.7, -0.7))], **J)  # the foot, its toe end sloping down
    for x0, x1 in ((-3.18, -2.42), (-2.42, -1.58), (-1.58, -0.78)):  # the toe ledge, grooved in three
        pillow(shin.mesh, (x0, x1), (0.0, 0.52), (-2.4, -1.45), S, bevel=0.06, bulge=0.02, taper=(1.0, 0.95), **J)
    b.mirror(thigh, "thigh_r", "hips")
    b.mirror(shin, "shin_r", "thigh_r")

    # ---- the body: a dark waist, the belly's V plate, a chest whose front
    # folds to a keel either side of the core, the collar round the neck
    # and a ridge of stones down the back (front view: waist +-1.35 at y 4,
    # chest +-2.1 from y 4.5; sides: core proud to z -2.35, back to 2.45)
    chest = b.part("chest", "hips", pivot=(0.0, 4.1, 0.0))
    pillow(chest.mesh, (-1.4, 1.4), (3.75, 4.6), (-1.3, 1.2), D, bevel=0.12, **J)
    rig.prism(chest.mesh, [(-1.55, 4.7), (1.55, 4.7), (0.38, 3.2), (-0.38, 3.2)], -1.95, -1.15, S, bevel=0.12)
    pillow(chest.mesh, (-2.1, 2.1), (4.45, 6.05), (-1.7, 1.55), S, bevel=0.3, taper=(1.06, 1.0), **J)
    for sx in (-1, 1):  # the two halves of the chest's front, folded to a keel
        pillow(chest.mesh, (-1.1, 1.1), (4.5, 6.35), (-0.32, 0.32), S, bevel=0.13, taper=(1.1, 1.0),
               rot=rig.Ry(-sx * 26), at=(sx * 0.98, 5.42, -1.86), **J)
    pillow(chest.mesh, (-2.35, 2.35), (5.9, 7.25), (-1.55, 1.35), S, bevel=0.3, taper=(0.9, 0.85), **J)
    pillow(chest.mesh, (-1.75, 1.75), (6.9, 7.55), (-0.9, 1.1), S, bevel=0.22, taper=(0.86, 0.9), **J)
    pillow(chest.mesh, (-0.6, 0.6), (4.4, 7.0), (1.25, 2.45), S, bevel=0.14, taper=(0.9, 0.9), **J)
    for sx in (-1, 1):
        pillow(chest.mesh, (-0.62, 0.62), (4.8, 6.7), (-0.5, 0.5), S, bevel=0.13, rot=rig.Ry(sx * 12),
               at=(sx * 1.25, 5.75, 1.75), **J)
    # the core's frame: four bars round a diamond, on the keel
    cz, cy, d = -2.62, 5.35, 0.9
    for k in range(4):
        sx, sy = (1, 1, -1, -1)[k], (1, -1, -1, 1)[k]
        pillow(chest.mesh, (-0.78, 0.78), (-0.17, 0.17), (-0.22, 0.22), D, bevel=0.07, bulge=0.0,
               rot=rig.Rz(-45 * sx * sy), at=(sx * d / 2, cy + sy * d / 2, cz))
    core = b.part("core", "chest", pivot=(0.0, cy, cz))
    gem(core.mesh, (0.0, cy, cz - 0.02), 0.62, 0.36, tag(CORE), sides=4, crown=0.2)

    # ---- the head, sunk forward between the shoulders: a helm with a crest,
    # a brow over two eye slits, a face guard, a nose ridge, cheek plates
    # (front view: +-1.35 wide, y 6.75..8.4; sides: face at z -2.5)
    head = b.part("head", "chest", pivot=(0.0, 6.9, -1.2))
    pillow(head.mesh, (-1.05, 1.05), (6.75, 7.95), (-2.3, -0.55), S, bevel=0.14, taper=(0.86, 0.9), **J)
    pillow(head.mesh, (-0.4, 0.4), (7.7, 8.45), (-2.2, -0.7), S, bevel=0.1, taper=(0.9, 0.85),
           cuts=[((0.0, 8.15, -2.2), (0.0, 0.55, -0.83))], **J)
    pillow(head.mesh, (-1.12, 1.12), (7.38, 7.72), (-2.48, -1.85), D, bevel=0.08, **J)
    pillow(head.mesh, (-0.85, 0.85), (6.75, 7.18), (-2.42, -1.8), S, bevel=0.08, taper=(1.1, 1.0), **J)
    pillow(head.mesh, (-0.15, 0.15), (6.95, 7.72), (-2.56, -2.2), S, bevel=0.05, **J)
    for sx in (-1, 1):
        pillow(head.mesh, (-0.2, 0.2), (6.8, 7.7), (-2.15, -0.8), S, bevel=0.08, at=(sx * 1.12, 7.25, -1.47), **J)
        pillow(head.mesh, (-0.27, 0.27), (-0.07, 0.07), (-0.05, 0.05), tag(EYE), bevel=0.02, bulge=0.0,
               rot=rig.Rz(sx * 9), at=(sx * 0.48, 7.29, -2.3))

    # ---- the arch: eleven wedge stones round a ring standing on the
    # shoulders, a glowing groove let into its face (front view: outer
    # radius 2.4 about (0, 7.6), the ring 0.7 thick; sides: 0.95 deep)
    arch = b.part("arch", "chest", pivot=(0.0, 7.3, 0.1))
    AC, AR, AW, AD = np.array([0.0, 7.6, 0.1]), 1.98, 0.84, 1.1
    a0, a1, n = np.radians(-12), np.radians(192), 9
    span = (a1 - a0) / n
    for k in range(n):
        th = a0 + (k + 0.5) * span
        rin = AR - AW / 2
        half = rin * np.tan(span / 2) - 0.03
        pillow(arch.mesh, (-half, half), (-AW / 2, AW / 2), (-AD / 2, AD / 2), S, bevel=0.1, bulge=0.0,
               taper=((AR + AW / 2) / rin, 1.0), rot=rig.Rz(np.degrees(th) - 90),
               at=AC + AR * np.array([np.cos(th), np.sin(th), 0.0]), **J)
    ring = rig.Mesh()
    loops = []
    for ang in np.linspace(a0 + 0.04, a1 - 0.04, 48):
        c, s_ = np.cos(ang), np.sin(ang)
        lo, hi = AR - 0.07, AR + 0.07
        zf = AC[2] - AD / 2 - 0.035
        loops.append(np.array([[c * lo, AC[1] + s_ * lo, zf], [c * hi, AC[1] + s_ * hi, zf],
                               [c * hi, AC[1] + s_ * hi, zf + 0.06], [c * lo, AC[1] + s_ * lo, zf + 0.06]]))
    ring.loft(np.eye(4), loops, tag(CHANNEL), caps=(True, True), flat=True)
    arch.mesh.charts += ring.charts

    # ---- arms: a shoulder stone cut away at its top outer corner, a dark
    # elbow, a forearm stone, and a fist of a big hand stone with four
    # finger stones curled in front and a thumb on the inside (front view:
    # shoulder x -4.65..-2.3, y 5.6..7.75; fist x -6..-2.9, y 0.95..4.9;
    # sides: fist z -1.85..1.85)
    sh = b.part("arm_l", "chest", pivot=(-2.4, 6.6, 0.1))
    pillow(sh.mesh, (-4.65, -2.3), (5.6, 7.75), (-1.3, 1.5), S, bevel=0.3, bulge=0.07,
           cuts=[((-4.15, 7.4, 0.0), (-0.72, 0.69, 0.0))], **J)
    fore = b.part("forearm_l", "arm_l", pivot=(-3.7, 5.4, 0.05))
    pillow(fore.mesh, (-4.3, -3.05), (4.7, 5.75), (-0.9, 1.0), D, bevel=0.12, **J)
    pillow(fore.mesh, (-5.55, -3.2), (3.3, 4.95), (-1.35, 1.45), S, bevel=0.3, bulge=0.07,
           cuts=[((-5.3, 4.75, 0.0), (-0.6, 0.8, 0.0))], **J)
    fist = b.part("fist_l", "forearm_l", pivot=(-4.4, 3.4, 0.05))
    pillow(fist.mesh, (-6.0, -3.0), (1.05, 3.5), (-1.85, 1.7), S, bevel=0.4, bulge=0.09,
           cuts=[((-5.7, 1.45, 0.0), (-0.7, -0.7, 0.0)), ((-3.3, 1.5, 0.0), (0.7, -0.7, 0.0))], **J)
    for x0, x1 in ((-5.55, -4.42), (-4.42, -3.35)):  # the curled fingers, tucked under at the front
        pillow(fist.mesh, (x0, x1), (0.98, 2.1), (-2.0, -1.0), S, bevel=0.2, bulge=0.04, taper=(1.0, 0.88), **J)
    pillow(fist.mesh, (-0.38, 0.38), (-0.68, 0.68), (-0.75, 0.75), S, bevel=0.2, bulge=0.04, rot=rig.Rz(-14),
           at=(-3.1, 2.15, -1.1), **J)  # the thumb
    b.mirror(sh, "arm_r", "chest")
    b.mirror(fore, "forearm_r", "arm_r")
    b.mirror(fist, "fist_r", "forearm_r")
    return b
