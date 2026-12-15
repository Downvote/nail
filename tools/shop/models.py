#!/usr/bin/env python3
"""The shop's models: a potion, the Starter Pack and the Forger's Bundle
(request: "Make models for the potion, starter pack and forgers bundle in the
style of the game, and use them as their icons"). They are built with the
plaza's kit (tools/courtyard/kit.py, tools/plaza/kit_props.py) and dressed in
the plaza props' atlas cut from the user's asset sheets
(tools/plaza/plaza_skin.py), as the plaza's chest, crates and sacks are, so
they look like the sheets' props: chunky planks with pale chamfered edges,
iron bands, painted gold.

Six meshes, one MeshPart each in the game:

  PotionCork    the cork, the twine round the neck and the glass lip, in
                the atlas (opaque)
  PotionLiquid  what fills the flask's bulb, white at its top to grey at the
                bottom: the game tints it the potion's colour (MeshPart.Color,
                no texture)
  PotionGlass   the flask, its inner wall first and then its outer: shown
                see-through in pale glass (no texture)
  PotionShine   an oval of light on the bulb, white, a little see-through
  StarterPack   an open crate packed with straw and coins spilt in front
                (the pack holds coins, three kinds of potion and potion
                packs)
  ForgerBundle  an open chest heaped with gold coins, a hammer leaning on it
                and coins spilt in front

The potion stands on its foot (the middle of its base) at the origin, its
front toward +Z, 2.06 studs tall; the glass and the liquid are smooth (a
normal at every corner), the rest flat as the kit draws. The packs' potions
are copies of the potion's four parts: where each stands, how big and in
which colour is in models.json (`potions`), for the game to place them
(Shared.ShopAsset).

Writes:
  tools/shop/out/shop.fbx    the six meshes (each pack beside the potion,
                             along X, at its `offset`)
  tools/shop/out/shop.json   each mesh's bounds as exported, offset and
                             triangles; each pack's potions

    python3 tools/shop/models.py
    python3 tools/shop/models.py --preview DIR   # and review pictures (needs Node and Playwright)

Needs numpy.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / "tools" / "courtyard"))
sys.path.insert(0, str(ROOT / "tools" / "plaza"))
import fbx  # noqa: E402
import kit  # noqa: E402
import plaza_skin  # noqa: E402
from kit import Part, Rx, Ry, Rz, T, block, contact_shade, lighten, normals, shade  # noqa: E402
from plaza_skin import L, rgb  # noqa: E402

OUT = HERE / "out"

# flat colours (the atlas's white cell)
CORK = rgb("#d9a066")
CORK_TOP = rgb("#e7b57a")
TWINE = rgb("#c8955a")
LIP = rgb("#d6eef6")  # the glass lip, opaque
STRAW = rgb("#efc96a")

# the potion's colours in the packs (Config.POTION_KINDS): what each pack holds
KIND = {"luck": "#5FD16B", "power": "#FF7A45", "control": "#5AA8FF", "overdrive": "#FF4D6D", "twin": "#FFB347"}

# ------------------------------------------------------------------ the flask's shape

BULB_R = 0.68  # the bulb's radius
BULB_Y = 0.64  # its centre above the table, before the foot is cut flat
FOOT_A = -62.0  # where the bulb is cut flat for its foot (degrees below its middle)
SHOULDER_A = 70.0  # where it meets the neck
NECK_TOP = 1.62
GLASS = 0.035  # the glass's thickness
FILL = 0.22  # the liquid's top, this far above the bulb's middle


def bulb_profile(r: float, a0: float, a1: float, n: int) -> list[tuple[float, float]]:
    """(radius, y) round a circle of radius r about the bulb's middle, from
    angle a0 to a1 (degrees above the middle)."""
    a = np.radians(np.linspace(a0, a1, n))
    return [(float(r * np.cos(t)), float(BULB_Y + r * np.sin(t))) for t in a]


def ring_normals(profile) -> np.ndarray:
    """Each profile row's outward normal in the (radius, y) plane, from its
    neighbours."""
    prof = np.asarray(profile, float)
    out = []
    for i in range(len(prof)):
        a, b = prof[max(i - 1, 0)], prof[min(i + 1, len(prof) - 1)]
        d = b - a
        nrm = np.array([d[1], -d[0]])
        out.append(nrm / max(np.linalg.norm(nrm), 1e-9))
    return np.array(out)


def smooth_lathe(profile, seg: int, cols, flip: bool = False, normals2d=None) -> np.ndarray:
    """A smooth solid of revolution about Y: (T, 3, 3) corners, (T, 3, 3)
    corner normals and (T, 3, 3) corner colours, as one array of
    fbx.SMOOTH_RECORD. `cols` gives each profile row's colour. `flip`
    turns it inside out (an inner wall seen from inside)."""
    prof = np.asarray(profile, float)
    nr = ring_normals(prof) if normals2d is None else np.asarray(normals2d, float)
    cols = np.asarray(cols, float)
    if cols.ndim == 1:
        cols = np.tile(cols, (len(prof), 1))
    ang = np.arange(seg + 1) * 2 * np.pi / seg
    ca, sa = np.cos(ang), np.sin(ang)

    def corner(i: int, s: int):
        r, y = prof[i]
        n = np.array([nr[i][0] * ca[s], nr[i][1], nr[i][0] * sa[s]])
        return np.array([r * ca[s], y, r * sa[s]]), n, cols[i]

    tris = []
    for i in range(len(prof) - 1):
        for s in range(seg):
            q = [corner(i, s), corner(i, s + 1), corner(i + 1, s + 1), corner(i + 1, s)]
            for f in ((0, 1, 2), (0, 2, 3)):
                t = [q[k] for k in f]
                p = np.array([c[0] for c in t])
                if np.linalg.norm(np.cross(p[1] - p[0], p[2] - p[0])) < 1e-10:
                    continue
                tris.append(t)
    return _records(tris, flip)


def _records(tris, flip: bool) -> np.ndarray:
    out = np.zeros(len(tris), dtype=fbx.SMOOTH_RECORD)
    for k, t in enumerate(tris):
        p = np.array([c[0] for c in t])
        vn = np.array([c[1] for c in t])
        col = np.array([c[2] for c in t])
        if flip:
            vn = -vn
        # wind anticlockwise round the way the corners face
        fn = np.cross(p[1] - p[0], p[2] - p[0])
        if fn @ vn.sum(0) < 0:
            p, vn, col = p[::-1], vn[::-1], col[::-1]
        out[k]["p"], out[k]["vn"], out[k]["c"] = p, vn, col
    out["n"] = normals(out["p"])
    return out


def disc(y: float, r: float, seg: int, col, up: bool = True) -> np.ndarray:
    """A flat round face at height y facing up (or down)."""
    ang = np.arange(seg + 1) * 2 * np.pi / seg
    n = np.array([0.0, 1.0 if up else -1.0, 0.0])
    c = np.asarray(col, float)
    tris = []
    for s in range(seg):
        a = np.array([r * np.cos(ang[s]), y, r * np.sin(ang[s])])
        b = np.array([r * np.cos(ang[s + 1]), y, r * np.sin(ang[s + 1])])
        tris.append([(np.array([0.0, y, 0.0]), n, c), (a, n, c), (b, n, c)])
    return _records(tris, False)


def shading(ys, lo: float, hi: float, bottom: float, top: float) -> np.ndarray:
    """Greys from `bottom` at height lo to `top` at hi, as colours."""
    t = np.clip((np.asarray(ys, float) - lo) / max(hi - lo, 1e-9), 0, 1)
    g = bottom + (top - bottom) * t
    return np.repeat(g[:, None], 3, axis=1)


SEG = 22  # faces round the flask


def potion_glass() -> np.ndarray:
    outer = bulb_profile(BULB_R, FOOT_A, SHOULDER_A, 14)
    neck_r = outer[-1][0]
    outer = outer + [(neck_r, NECK_TOP)]
    inner = [(r - GLASS, y) for r, y in outer]
    inner[0] = (inner[0][0], inner[0][1] + GLASS)
    n_out = ring_normals(outer)
    col_o = shading([y for _, y in outer], 0.0, NECK_TOP, 0.92, 1.0)
    col_i = shading([y for _, y in inner], 0.0, NECK_TOP, 0.8, 0.9)
    # the inner wall first: a see-through part's triangles are drawn in order
    floor_in = disc(inner[0][1], inner[0][0], SEG, np.full(3, 0.8), up=True)
    wall_in = smooth_lathe(inner, SEG, col_i, flip=True, normals2d=n_out)
    wall_out = smooth_lathe(outer, SEG, col_o, normals2d=n_out)
    foot = disc(outer[0][1], outer[0][0], SEG, np.full(3, 0.9), up=False)
    return np.concatenate([floor_in, wall_in, foot, wall_out])


def potion_liquid() -> np.ndarray:
    r = BULB_R - GLASS - 0.012
    a_top = float(np.degrees(np.arcsin(FILL / r)))
    prof = bulb_profile(r, FOOT_A + 4.0, a_top, 12)
    ys = [y for _, y in prof]
    body = smooth_lathe(prof, SEG, shading(ys, ys[0], ys[-1], 0.62, 0.95))
    top = disc(prof[-1][1], prof[-1][0], SEG, np.full(3, 1.0))
    bottom = disc(prof[0][1], prof[0][0], SEG, np.full(3, 0.6), up=False)
    return np.concatenate([bottom, body, top])


def potion_shine() -> np.ndarray:
    """An oval of light on the bulb's upper left, facing the light (the shop
    viewports light from the upper left front)."""
    r = BULB_R + 0.012
    d0 = np.array([-0.5, 0.5, 0.71])
    d0 /= np.linalg.norm(d0)
    e1 = np.cross([0.0, 1.0, 0.0], d0)
    e1 /= np.linalg.norm(e1)
    e2 = np.cross(d0, e1)
    tilt = np.radians(-38.0)
    a1, a2 = np.cos(tilt) * e1 + np.sin(tilt) * e2, -np.sin(tilt) * e1 + np.cos(tilt) * e2
    centre = np.array([0.0, BULB_Y, 0.0])
    white = np.ones(3)

    def at(u: float, v: float):
        d = d0 + a1 * u + a2 * v
        d /= np.linalg.norm(d)
        return centre + d * r, d, white

    tris = []
    ang = np.linspace(0, 2 * np.pi, 19)
    for k in range(len(ang) - 1):
        for s0, s1 in ((0.0, 0.55), (0.55, 1.0)):
            p00 = at(0.21 * s0 * np.cos(ang[k]), 0.105 * s0 * np.sin(ang[k]))
            p01 = at(0.21 * s0 * np.cos(ang[k + 1]), 0.105 * s0 * np.sin(ang[k + 1]))
            p10 = at(0.21 * s1 * np.cos(ang[k]), 0.105 * s1 * np.sin(ang[k]))
            p11 = at(0.21 * s1 * np.cos(ang[k + 1]), 0.105 * s1 * np.sin(ang[k + 1]))
            if s0 == 0.0:
                tris.append([p00, p10, p11])
            else:
                tris += [[p00, p10, p11], [p00, p11, p01]]
    return _records(tris, False)


# ------------------------------------------------------------------ flat pieces in the atlas


def flat_lathe(part: Part, m: np.ndarray, profile, seg: int, cols, phase: float = 0.0) -> None:
    """A flat-shaded solid of revolution about m's Y in the kit's way (each
    face dressed in the atlas), its faces turned outward by the profile's
    own direction, so a profile may run in and out (a coin's rim)."""
    prof = np.asarray(profile, float)
    cols = np.asarray(cols, float)
    if cols.ndim == 1:
        cols = np.tile(cols, (len(prof) - 1, 1))
    ang = phase + np.arange(seg) * 2 * np.pi / seg
    ca, sa = np.cos(ang), np.sin(ang)
    for b in range(len(prof) - 1):
        (r0, y0), (r1, y1) = prof[b], prof[b + 1]
        dr, dy = r1 - r0, y1 - y0
        for s in range(seg):
            t = (s + 1) % seg
            q = [(r0 * ca[s], y0, r0 * sa[s]), (r0 * ca[t], y0, r0 * sa[t]),
                 (r1 * ca[t], y1, r1 * sa[t]), (r1 * ca[s], y1, r1 * sa[s])]
            if r0 < 1e-6:
                q = q[1:]
            elif r1 < 1e-6:
                q = q[:3]
            if len(q) < 3:
                continue
            mid_a = (ang[s] + np.pi / seg)
            outward = np.array([dy * np.cos(mid_a), -dr, dy * np.sin(mid_a)])
            centre = np.mean(np.asarray(q, float), axis=0)
            kit.polygon(part, m, q, cols[b], outward=centre - outward * 0.01)


def torus(part: Part, m: np.ndarray, big: float, small: float, col, seg: int = 18, ring: int = 6) -> None:
    """A ring round m's Y axis (twine, a band), flat colour."""
    a = np.radians(np.linspace(-90, 270, ring + 1))
    prof = [(big + small * np.cos(t), small * np.sin(t)) for t in a]
    flat_lathe(part, m, prof, seg, col)


def potion_cork() -> Part:
    p = Part("PotionCork")
    neck_r = bulb_profile(BULB_R, SHOULDER_A, SHOULDER_A, 1)[0][0]
    # the glass lip: a rolled rim round the neck's top
    lip = [(neck_r - 0.005, NECK_TOP - 0.04), (neck_r + 0.05, NECK_TOP - 0.025), (neck_r + 0.075, NECK_TOP + 0.03),
           (neck_r + 0.06, NECK_TOP + 0.1), (neck_r + 0.01, NECK_TOP + 0.13), (neck_r - 0.03, NECK_TOP + 0.13)]
    flat_lathe(p, np.eye(4), lip, SEG, [shade(LIP, 0.9), LIP, lighten(LIP, 0.4), LIP, shade(LIP, 0.92)])
    # the cork: into the neck, out above the lip, tapering wider, a soft top
    c0 = neck_r - 0.03
    cork = [(c0, NECK_TOP - 0.1), (c0 + 0.01, NECK_TOP + 0.14), (c0 + 0.035, NECK_TOP + 0.36),
            (c0 + 0.015, NECK_TOP + 0.42), (c0 - 0.03, NECK_TOP + 0.44), (0.0, NECK_TOP + 0.44)]
    flat_lathe(p, np.eye(4), cork, 12, [shade(CORK, 0.8), CORK, lighten(CORK, 0.25), CORK_TOP, CORK_TOP])
    # twine wound twice under the lip, a knot at the front right, two ends hanging
    for y, k in ((NECK_TOP - 0.11, 1.0), (NECK_TOP - 0.18, 0.92)):
        torus(p, T(0, y, 0), neck_r + 0.02, 0.028, shade(TWINE, k), seg=16, ring=5)
    knot = np.array([0.17, NECK_TOP - 0.145, 0.18])
    block(p, T(*knot) @ Ry(45) @ Rz(20), (0.09, 0.08, 0.08), TWINE, c=0.025)
    for ang, length in ((-18.0, 0.3), (14.0, 0.24)):
        end = knot + np.array([np.sin(np.radians(ang)) * length * 0.5, -length, 0.06])
        kit.beam(p, knot, end, 0.04, 0.04, shade(TWINE, 0.95), c=0.012)
    return p


# ------------------------------------------------------------------ coins, a crate, a chest, a hammer

COIN_R = 0.36


def coin(part: Part, m: np.ndarray, k: float = 1.0) -> None:
    """A gold coin lying in m's XZ plane, its face up: a rolled rim round a
    sunk field with a raised boss."""
    r = COIN_R
    prof = [(0.0, 0.0), (r * 0.95, 0.0), (r, 0.02), (r, 0.075), (r * 0.95, 0.095), (r * 0.78, 0.095),
            (r * 0.74, 0.075), (r * 0.36, 0.075), (r * 0.32, 0.1), (0.0, 0.1)]
    g = L("gold", k)
    cols = [shade(g, 0.8), lighten(g, 0.25), shade(g, 0.88), lighten(g, 0.25), g, shade(g, 0.86), g,
            lighten(g, 0.25), g]
    flat_lathe(part, m, prof, 14, cols)


def coins_stack(part: Part, m: np.ndarray, n: int, rng: np.random.Generator) -> None:
    for i in range(n):
        coin(part, m @ T(rng.uniform(-0.03, 0.03), i * 0.1, rng.uniform(-0.03, 0.03)) @ Ry(rng.uniform(0, 30)),
             rng.uniform(0.9, 1.0))


def inner_walls(part: Part, m: np.ndarray, w: float, y0: float, y1: float, d: float, col) -> None:
    """The four walls of an open box's inside (x in +-w/2, z in +-d/2,
    y0..y1), facing in: seen over its rim, the inside of its far walls."""
    hw, hd = w / 2, d / 2
    for q, out in (
        ([(-hw, y0, -hd), (hw, y0, -hd), (hw, y1, -hd), (-hw, y1, -hd)], (0, (y0 + y1) / 2, -hd - 1)),
        ([(-hw, y0, hd), (hw, y0, hd), (hw, y1, hd), (-hw, y1, hd)], (0, (y0 + y1) / 2, hd + 1)),
        ([(-hw, y0, -hd), (-hw, y0, hd), (-hw, y1, hd), (-hw, y1, -hd)], (-hw - 1, (y0 + y1) / 2, 0)),
        ([(hw, y0, -hd), (hw, y0, hd), (hw, y1, hd), (hw, y1, -hd)], (hw + 1, (y0 + y1) / 2, 0)),
    ):
        # turned to face away from a point outside the box: inward
        kit.polygon(part, m, q, col, outward=out)


def open_crate(part: Part, m: np.ndarray, w: float, h: float, d: float, fill: float) -> None:
    """The sheets' crate (kit_props.crate_box) without a lid: board panels in
    a frame of battens, an X across the front and sides, packed with straw
    up to `fill` (a share of its height)."""
    t = min(0.2, 0.12 * min(w, h, d))
    frame, panel = L("timber", 0.9), L("boards", 0.92)
    o = 0.05
    block(part, m @ T(0, h / 2, 0), (w - 2 * o, h - 2 * o, d - 2 * o), panel, c=0.02, skip=("y-", "y+"))
    for sx in (-1, 1):
        for sz in (-1, 1):
            block(part, m @ T(sx * (w / 2 - t / 2), h / 2, sz * (d / 2 - t / 2)), (t, h, t), frame, c=0.05,
                  skip=("y-",))
    for y in (t / 2, h - t / 2):
        for sz in (-1, 1):
            block(part, m @ T(0, y, sz * (d / 2 - t / 2)), (w - 2 * t, t, t), frame, c=0.05)
        for sx in (-1, 1):
            block(part, m @ T(sx * (w / 2 - t / 2), y, 0), (t, t, d - 2 * t), frame, c=0.05)
    # the X on the front
    iw, ih = w - 2 * t, h - 2 * t
    ln = float(np.hypot(iw, ih))
    ang = np.degrees(np.arctan2(ih, iw))
    for sgn in (-1, 1):
        block(part, m @ T(0, h / 2, d / 2 - t / 2 + 0.2 * t - 0.01) @ Rz(sgn * ang), (ln - t * 0.6, t * 0.8, t * 0.6),
              frame, c=0.04)
    # the inside walls, darker
    inner_walls(part, m, w - 2 * o - 0.02, h * 0.5, h - o, d - 2 * o - 0.02, shade(panel, 0.66))
    # straw: a bed with tufts
    rng = np.random.default_rng(11)
    y = h * fill
    block(part, m @ T(0, y - 0.04, 0), (w - 2 * t - 0.02, 0.08, d - 2 * t - 0.02), shade(STRAW, 0.9), c=0.02)
    for _ in range(26):
        x, z = rng.uniform(-w / 2 + t + 0.1, w / 2 - t - 0.1), rng.uniform(-d / 2 + t + 0.08, d / 2 - t - 0.08)
        s = rng.uniform(0.16, 0.3)
        block(part, m @ T(x, y + s * 0.15, z) @ Ry(rng.uniform(0, 180)) @ Rz(rng.uniform(-25, 25)),
              (s * 1.6, s * 0.3, s * 0.5), shade(STRAW, rng.uniform(0.85, 1.0)), c=0.03)


def chest_open(part: Part, m: np.ndarray, w: float, h: float, d: float, rng: np.random.Generator) -> None:
    """The sheets' chest (kit_props.chest) with its lid thrown back and its
    body heaped with gold coins."""
    wood, iron = L("planks"), L("iron", 0.8)
    # the body: plank sides, darker inside, iron bands, a gold lock plate
    block(part, m @ T(0, h / 2, 0), (w, h, d), wood, c=0.06, skip=("y-", "y+"))
    inner_walls(part, m, w - 0.02, h * 0.5, h - 0.02, d - 0.02, shade(wood, 0.55))
    # the rim: four planks round the top
    for sz in (-1, 1):
        block(part, m @ T(0, h - 0.05, sz * (d / 2 - 0.05)), (w + 0.04, 0.12, 0.14), lighten(wood, 0.05), c=0.04)
    for sx in (-1, 1):
        block(part, m @ T(sx * (w / 2 - 0.05), h - 0.05, 0), (0.14, 0.12, d + 0.04), lighten(wood, 0.05), c=0.04)
    for x in (-w / 2 + 0.32, w / 2 - 0.32):
        block(part, m @ T(x, h / 2, 0), (0.26, h + 0.06, d + 0.12), iron, c=0.04, skip=("y+",))
    block(part, m @ T(0, h - 0.34, d / 2 + 0.06), (0.56, 0.62, 0.1), L("gold"), c=0.04)
    block(part, m @ T(0, h - 0.38, d / 2 + 0.115), (0.12, 0.22, 0.03), L("coal"), c=0.0)
    # the lid, turned back about the back edge: a box with a gently rounded top
    lid = m @ T(0, h, -d / 2) @ Rx(-112)
    lh = 0.62
    block(part, lid @ T(0, lh / 2, d / 2), (w + 0.08, lh, d + 0.08), shade(wood, 0.95), c=0.1)
    # its inside (facing the camera once it is thrown back), darker in a frame
    block(part, lid @ T(0, -0.012, d / 2), (w - 0.22, 0.02, d - 0.2), shade(wood, 0.6), c=0.0)
    for x in (-w / 2 + 0.32, w / 2 - 0.32):
        block(part, lid @ T(x, lh / 2, d / 2), (0.26, lh + 0.06, d + 0.16), iron, c=0.04)
    # the gold: a low mound filling the body, coins over it
    g = L("gold")
    block(part, m @ T(0, h - 0.07, 0), (w - 0.2, 0.05, d - 0.2), shade(g, 0.88), c=0.0, skip=("y-",))
    sx, sz = (w - 0.24) / 2, (d - 0.24) / 2
    dome = [(1.0, 0.0), (0.88, 0.32), (0.66, 0.62), (0.36, 0.86), (0.0, 0.94)]
    flat_lathe(part, m @ T(0, h - 0.06, 0) @ np.diag([sx, 0.4, sz, 1.0]), dome, 12,
               [shade(g, 0.86), shade(g, 0.92), g, lighten(g, 0.12)])
    for _ in range(18):
        a, rr = rng.uniform(0, 2 * np.pi), np.sqrt(rng.uniform(0.0, 0.9))
        x, z = sx * rr * np.cos(a), sz * rr * np.sin(a)
        top = 0.4 * np.interp(rr, [0.0, 0.36, 0.66, 0.88, 1.0], [0.94, 0.86, 0.62, 0.32, 0.0])
        coin(part, m @ T(x, h - 0.08 + top, z) @ Ry(rng.uniform(0, 360)) @ Rx(rng.uniform(-24, 24))
             @ Rz(rng.uniform(-24, 24)), rng.uniform(0.92, 1.0))


def hammer(part: Part, m: np.ndarray) -> None:
    """The basic hammer, small: a wooden handle, an iron head with a band."""
    timber, iron = L("timber"), L("iron", 0.9)
    block(part, m @ T(0, 0.75, 0), (0.16, 1.5, 0.16), timber, c=0.05)
    block(part, m @ T(0, 0.12, 0), (0.2, 0.24, 0.2), shade(L("timber"), 0.7), c=0.05)
    block(part, m @ T(0, 1.58, 0), (0.86, 0.36, 0.36), iron, c=0.07)
    block(part, m @ T(0.25, 1.58, 0), (0.08, 0.4, 0.4), shade(iron, 0.8), c=0.02)
    block(part, m @ T(-0.25, 1.58, 0), (0.08, 0.4, 0.4), shade(iron, 0.8), c=0.02)


def starter_pack() -> tuple[Part, list[dict]]:
    p = Part("StarterPack")
    rng = np.random.default_rng(3)
    w, h, d = 2.4, 1.05, 1.5
    open_crate(p, np.eye(4), w, h, d, 0.78)
    for x, z, n in ((1.08, 1.02, 3), (-1.02, 1.05, 2)):
        coins_stack(p, T(x, 0, z), n, rng)
    coin(p, T(-0.42, 0, 1.18) @ Ry(25), 0.95)
    # a coin leaning on the crate's front
    coin(p, T(0.42, COIN_R * 0.92, d / 2 + 0.08) @ Rx(74) @ T(0, -0.05, 0), 0.96)
    y = h * 0.78 - 0.03
    potions = [
        {"kind": "luck", "at": [-0.74, y, 0.2], "turn": [0.0, 20.0, 6.0], "scale": 0.64},
        {"kind": "power", "at": [0.0, y + 0.06, -0.3], "turn": [-4.0, -10.0, -2.0], "scale": 0.68},
        {"kind": "control", "at": [0.74, y, 0.2], "turn": [3.0, 35.0, -6.0], "scale": 0.64},
    ]
    return p, potions


def forger_bundle() -> tuple[Part, list[dict]]:
    p = Part("ForgerBundle")
    rng = np.random.default_rng(7)
    w, h, d = 2.6, 1.2, 1.6
    chest_open(p, np.eye(4), w, h, d, rng)
    # the hammer stood on its handle's end, leaning back on the chest's front
    hammer(p, T(0.98, 0, 1.3) @ Rz(-6) @ Rx(-16) @ Ry(8))
    for x, z, n in ((-1.1, 1.12, 3), (-0.45, 1.25, 1), (0.3, 1.2, 2)):
        coins_stack(p, T(x, 0, z), n, rng)
    potions = [
        {"kind": "luck", "at": [-0.6, h + 0.12, -0.12], "turn": [-6.0, 25.0, 8.0], "scale": 0.7},
        {"kind": "overdrive", "at": [0.42, h + 0.16, 0.02], "turn": [5.0, -20.0, -7.0], "scale": 0.74},
    ]
    return p, potions


# ------------------------------------------------------------------ building it


def dressed(part: Part, ground: bool) -> np.ndarray:
    """A kit part's triangles as fbx.SMOOTH_RECORD with flat normals."""
    pts, cols = part.arrays()
    uv = part.uvs()
    if ground:
        cols = contact_shade(pts, cols, height=0.5, k=0.82)
    out = np.zeros(len(pts), dtype=fbx.SMOOTH_RECORD)
    out["p"], out["c"], out["uv"] = pts, cols, uv
    out["n"] = normals(pts)
    out["vn"] = np.repeat(out["n"][:, None, :], 3, axis=1)
    return out


def build() -> tuple[list[tuple[str, np.ndarray]], dict]:
    kit.SKIN = plaza_skin.dress
    white = plaza_skin.white_uv()
    with plaza_skin.mode("fit"):
        cork = dressed(potion_cork(), ground=False)
        starter, starter_potions = starter_pack()
        forger, forger_potions = forger_bundle()
        starter, forger = dressed(starter, True), dressed(forger, True)
    pieces = {
        "PotionCork": cork,
        "PotionLiquid": potion_liquid(),
        "PotionGlass": potion_glass(),
        "PotionShine": potion_shine(),
        "StarterPack": starter,
        "ForgerBundle": forger,
    }
    for name in ("PotionLiquid", "PotionGlass", "PotionShine"):
        pieces[name]["uv"] = white
    # each pack beside the potion along X
    offsets = {"StarterPack": np.array([4.5, 0.0, 0.0]), "ForgerBundle": np.array([9.5, 0.0, 0.0])}
    meshes, parts = [], []
    for name, tris in pieces.items():
        assert len(tris) <= fbx.MAX_TRIANGLES, name
        off = offsets.get(name, np.zeros(3))
        placed = tris.copy()
        placed["p"] = tris["p"] + off
        meshes.append((name, placed))
        pts = placed["p"].reshape(-1, 3)
        parts.append({"name": name, "triangles": int(len(tris)), "min": vec(pts.min(0)), "max": vec(pts.max(0)),
                      "offset": vec(off)})
    info = {"parts": parts, "potions": {"StarterPack": starter_potions, "ForgerBundle": forger_potions},
            "colours": KIND}
    return meshes, info


def vec(v) -> list[float]:
    return [round(float(x), 4) for x in v]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--preview", type=Path, help="also draw review pictures into this folder")
    args = parser.parse_args()
    meshes, info = build()
    import preview  # tools/shop/preview.py

    # the bounds each icon frames: the potion, and each pack with its potions
    info["views"] = {}
    for view, which in (("Potion", "potion"), ("StarterPack", "StarterPack"), ("ForgerBundle", "ForgerBundle")):
        _, lo, hi = preview.icon(dict(meshes), info, which)
        info["views"][view] = {"min": vec(lo), "max": vec(hi)}
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "shop.fbx").write_bytes(fbx.write_fbx(fbx.scene(meshes)))
    (OUT / "shop.json").write_text(json.dumps(info, indent=1) + "\n")
    for part in info["parts"]:
        print(f"{part['name']}: {part['triangles']} triangles, {part['min']} .. {part['max']}")
    print(f"wrote {OUT / 'shop.fbx'} and {OUT / 'shop.json'}")
    if args.preview:
        preview.draw(args.preview, dict(meshes), info)


if __name__ == "__main__":
    sys.path.insert(0, str(HERE))
    main()
