#!/usr/bin/env python3
"""The market's stall and the Robux Shop's packs and passes, modelled and
painted here (requests: "model the bunting and the shelf yourself, with
appropriate textures", then "do the same with the packs and gamepasses,
modelling them with appropriate textures and edge weathering").

Each thing is built from charts (tools/stall/stallgeo.py), and its texture is
baked for it (tools/stall/stallbake.py): wood grain from where each texel sits
in the board, the board's own edges worn pale, hollows shaded. Three
atlases: the stall's (the awning and the shelf), the packs' and the
passes'.

Things, one MeshPart each in the game (a name ending in Glass is shown
see-through):

  StallAwning     teal and cream striped awning: puffed stripes sloping
                  toward you, each ending in a scalloped flap, a gold trim
                  along the flaps
  StallShelf      a long two-board shelf on two brass brackets
  PackStarter     the Starter Pack: an open crate with a crossed-hammers
                  plaque, straw inside, gold coins spilt in front
  PackBundle      the Forger's Bundle: an open chest with iron bands and a
                  gold lock, heaped with coins, a teal cloth with a gold
                  anvil hanging over its side
  PassVip         a gold crown set with teal gems
  PassMoney       an hourglass: wooden ends and posts with brass rings,
                  teal sand
  PassMoneyGlass  its glass
  PassBrew        a round flask's orange brew, cork and lightning label
  PassBrewGlass   its glass
  PassStock       a little market stall: counter, red and cream awning on
                  posts, a lantern, tiny potions on the counter

Each stands on its foot (the middle of its base) at its export `offset`
(they are laid apart so their shading doesn't reach each other); the
packs' potions are the shop's own bottles (Shared.ShopAsset kinds),
listed in stall.json for the game to stand in them. Each thing's view
(`views`): from where the game's camera looks at it, framed to its
picture's box on the page.

Writes tools/stall/out/: stall.fbx, stall.json, stall_atlas.png,
packs_atlas.png, passes_atlas.png.

    python3 tools/stall/models.py [--preview DIR]

Needs numpy, scipy and Pillow; --preview needs Node and Playwright.
"""

from __future__ import annotations

import argparse
import json
import math
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(ROOT / "tools" / "courtyard"))
import stallbake as bake  # noqa: E402
import fbx  # noqa: E402
from stallgeo import Builder, Mesh  # noqa: E402
from kit import Rx, Ry, Rz, T  # noqa: E402

OUT = HERE / "out"
VIEWPORT = ROOT / "tools" / "shop" / "viewport.cjs"
SHOP_JSON = ROOT / "tools" / "shop" / "out" / "shop.json"
SHOP_FBX_MESHES = ROOT / "tools" / "shop" / "out" / "meshes.npz"
POTION_ATLAS = ROOT / "tools" / "shop" / "potion_atlas.png"

# Client.ShopModels' ViewportFrame light (keep in step)
AMBIENT = np.array([150, 140, 134]) / 255
LIGHT = np.array([255, 243, 226]) / 255
LIGHT_DIR = np.array([0.55, -1.0, -0.7])
GLASS = 0.55  # a Glass part's transparency (Server.Systems.StallMeshes)

# woods and metals
OAK = {"light": "#D08544", "dark": "#7C3F1C", "raw": "#E9B57A", "rings": 2.6}
PINE = {"light": "#D99A55", "dark": "#8C4E24", "raw": "#F0C690", "rings": 3.4}
DARK_OAK = {"light": "#A65F2E", "dark": "#5A2B14", "raw": "#D69A62", "rings": 2.8}
GOLD = {"color": "#E6A72E", "light": "#FFE7A1", "dark": "#93560F"}
BRASS = {"color": "#C98F34", "light": "#F7D88E", "dark": "#7A4A14"}
IRON = {"color": "#4B4541", "rust": "#7A4426", "bare": "#A39C93"}
# the awning's cloth and piping (RefAwning's, its lit colours taken back out)
AWNING_TEAL = "#21808C"
AWNING_CREAM = "#DFC8AE"
PIPING = {"color": "#E8961F", "under": "#F6C35A"}
# the market shelf's deep red-brown (RefShelf's, its lit colour taken back
# out of the viewport's light)
SHELF_WOOD = {"light": "#A9512A", "dark": "#5B2614", "raw": "#C9733F", "rings": 2.2,
              "wear_scale": 4.0, "wear_width": 0.06}  # wear in scuffs, not a dotted line
TEAL = "#2C8E8E"
CREAM = "#EFE3C6"


# ================================================================ the stall


def smooth(a: float, b: float, t: float) -> float:
    t = min(max((t - a) / (b - a), 0.0), 1.0)
    return t * t * (3 - 2 * t)


def awning() -> Mesh:
    """The market's striped awning (the reference's): twelve stripes, teal
    and cream by turns, each a strip of cloth sloping down toward you from
    the wall, rolling over a rounded front edge and hanging as a puffed flap
    with a round scalloped foot, gold piping along every scallop. x across,
    the front toward +Z, the top of the back edge at y = 0."""
    mesh = Mesh("StallAwning")
    striped_cloth(mesh, np.eye(4), 12, 1.0, 0.6, 0.14, 0.08, 0.28, 0.4, (AWNING_TEAL, AWNING_CREAM), PIPING, "awning")
    return mesh


def shelf() -> Mesh:
    """A long shelf (the market reference's): two thick boards side by side
    along its length, a groove where they meet, on two brass strap brackets
    with a riveted pad at each end. Its front toward +Z, its top at y = 0."""
    mesh = Mesh("StallShelf")
    L, D, TH = 13.0, 0.92, 0.38
    split = D * 0.55  # the front board's depth
    wood = Builder(mesh, "wood", dict(SHELF_WOOD), group="shelf")
    for i, (z0, z1) in enumerate(((D / 2 - split, D / 2), (-D / 2, D / 2 - split))):
        w = wood.using(params=dict(SHELF_WOOD, seed=11 + i, tint=1.0 if i == 0 else 0.94), group=f"board{i}")
        w.box(T(0, -TH / 2, (z0 + z1) / 2), (L, TH, z1 - z0 - 0.012), bevel=0.05, pieces=4)
    # the brackets: a strap plate facing you just behind the front, a square
    # pad under the board, a curve in toward the middle, a pad at the foot
    brass = Builder(mesh, "metal", dict(BRASS, wear_width=0.03), group="bracket")
    z = D / 2 - 0.12

    def bend(t):  # how far the strap has curved in toward the middle
        return 0.16 * smooth(0.12, 0.9, t)

    for side in (-1, 1):
        x = side * (L / 2 - 0.5)
        g = brass.using(group=f"bracket{side}")
        ts = np.linspace(0, 1, 41)
        y = -TH - 0.02 - ts * 0.84
        hw = np.array([0.13 - 0.035 * smooth(0.2, 0.34, t) + 0.015 * smooth(0.7, 0.82, t) for t in ts])
        centre = np.array([bend(t) * -side for t in ts])
        right = list(zip(centre + hw, y))
        left = list(zip(centre - hw, y))
        g.prism(T(x, 0, z), right + left[::-1], 0.05, bevel=0.014)
        for t in (0.13, 0.87):
            cx = x + bend(t) * -side
            g.lathe(T(cx, -TH - 0.02 - t * 0.84, z + 0.025) @ Rx(90),
                    [(0.0, 0.0), (0.06, 0.0), (0.055, 0.022), (0.03, 0.04), (0.0, 0.045)],
                    seg=14, cap_bottom=True, cap_top=False)
    return mesh


# ================================================================ the shop

COIN_R = 0.2


def coin(b: Builder, m: np.ndarray, r: float = COIN_R) -> None:
    """A gold coin lying flat on m's origin: a rim round a sunk face with a
    raised middle."""
    h = 0.05 * r / COIN_R
    b.lathe(m, [(0.0, 0.0), (r, 0.0), (r, h), (r * 0.82, h), (r * 0.76, h * 0.75), (0.0, h * 0.95)],
            seg=14, sharp=(2,))  # two charts: underneath and round, and its face


def coin_stack(b: Builder, x: float, z: float, n: int, rng: np.random.Generator, r: float = COIN_R) -> None:
    h = 0.05 * r / COIN_R
    for i in range(n):
        dx, dz = rng.normal(0, 0.012 * r / COIN_R, 2)
        coin(b, T(x + dx, i * h * 1.02, z + dz), r)


def gold_heap(b: Builder, at, rx: float, rz: float, h: float, coins: int, seed: int) -> None:
    """A heap of gold coins: a low lumpy dome of gold, coins strewn over it
    at all tilts."""
    cx, cy, cz = at
    rng = np.random.default_rng(seed)

    def height(v, a):
        return h * (1 - v * v) ** 0.7 + 0.035 * math.sin(7 * a + 5 * v) * math.sin(math.pi * v) \
            + 0.02 * math.sin(13 * a - 9 * v) * math.sin(math.pi * v)

    def f(u, v):
        a = 2 * math.pi * u
        return (cx + rx * v * math.sin(a), cy + height(v, a), cz + rz * v * math.cos(a))

    b.grid(np.eye(4), f, 40, 10, closed_u=True, flip=True)
    for _ in range(coins):
        a = rng.uniform(0, 2 * math.pi)
        v = math.sqrt(rng.uniform(0.0, 0.8))
        y = cy + height(v, a) - 0.015
        coin(b, T(cx + rx * v * math.sin(a), y, cz + rz * v * math.cos(a)) @ Ry(rng.uniform(0, 360))
             @ Rx(rng.uniform(-35, 35)) @ Rz(rng.uniform(-35, 35)), COIN_R * rng.uniform(0.85, 1.1))


def path_along(points):
    """(z, y) points: a function giving the point and its outward normal at
    arc length d (and the path's length)."""
    path = np.asarray(points, float)
    seg = np.r_[0, np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))]

    def along(d):
        i = int(np.clip(np.searchsorted(seg, d) - 1, 0, len(seg) - 2))
        t = (d - seg[i]) / max(seg[i + 1] - seg[i], 1e-9)
        g = path[i + 1] - path[i]
        g = g / np.linalg.norm(g)
        return path[i] * (1 - t) + path[i + 1] * t, np.array([-g[1], g[0]])

    return along, seg[-1]


def boards(wood: Builder, params: dict, W: float, D: float, y0: float, ph: float, n: int, t: float,
           name: str, seed: int) -> None:
    """A box's walls of n boards a side, each its own board."""
    for i in range(n):
        y = y0 + i * (ph + 0.012) + ph / 2
        for k, s in enumerate((-1, 1)):
            tint = 1.0 if (i + k) % 2 == 0 else 0.93
            w = wood.using(params=dict(params, seed=seed + 4 * i + k, tint=tint), group=f"{name}_fb{i}{k}")
            w.box(T(0, y, s * (D / 2 - t / 2)), (W - 0.06, ph, t), bevel=0.03, pieces=2)
            w = wood.using(params=dict(params, seed=seed + 40 + 4 * i + k, tint=0.96), group=f"{name}_sd{i}{k}")
            w.box(T(s * (W / 2 - t / 2), y, 0) @ Ry(90), (D - 2 * t, ph, t), bevel=0.03)


def rivet(b: Builder, m: np.ndarray, r: float = 0.03) -> None:
    b.lathe(m @ Rx(90), [(0.0, 0.0), (r, 0.0), (r * 0.7, r * 0.6), (0.0, r * 0.8)], seg=8, cap_bottom=False)


def crate_pack() -> tuple[Mesh, list[dict]]:
    """The Starter Pack (RefPackStarter): an open crate of boards on dark
    corner posts with iron corner plates, packed with straw and a little
    heap of coins, a crossed-hammers plaque on its front, gold coins spilt
    in front of it."""
    mesh = Mesh("PackStarter")
    rng = np.random.default_rng(5)
    W, D, H, t = 2.2, 1.3, 0.95, 0.09
    wood = Builder(mesh, "wood", dict(OAK), group="crate")
    boards(wood, OAK, W, D, 0.08, 0.27, 3, t, "crate", 20)
    wood.using(params=dict(OAK, seed=9, tint=0.8), group="crate_floor").box(T(0, 0.04, 0), (W - 0.1, 0.08, D - 0.1),
                                                                         bevel=0.02)
    iron = Builder(mesh, "iron", dict(IRON, wear_width=0.03), group="plates")
    for sx in (-1, 1):
        for sz in (-1, 1):
            post = wood.using(params=dict(DARK_OAK, seed=30 + sx + 2 * sz), group=f"post{sx}{sz}")
            post.box(T(sx * (W / 2 - 0.03), H / 2 + 0.01, sz * (D / 2 - 0.03)) @ Rz(90), (H + 0.02, 0.17, 0.17),
                     bevel=0.035)
            if sz > 0:  # iron plates round the front corners, top and bottom
                for y in (0.17, H - 0.15):
                    g = iron.using(group=f"plate{sx}{y:.2f}")
                    g.box(T(sx * (W / 2 - 0.1), y, D / 2 + 0.065), (0.26, 0.2, 0.025), bevel=0.008)
                    g.box(T(sx * (W / 2 + 0.065), y, D / 2 - 0.1) @ Ry(90), (0.26, 0.2, 0.025), bevel=0.008)
                    for dx in (-0.07, 0.07):
                        rivet(g, T(sx * (W / 2 - 0.1) + dx, y, D / 2 + 0.078))
    # straw filling it to the brim, a little heap of coins on it
    straw = Builder(mesh, "straw", {"color": "#C9963E", "seed": 3, "ao": 0.7}, group="straw", wear=0.0)
    x0, x1, z0, z1 = -W / 2 + t, W / 2 - t, -D / 2 + t, D / 2 - t

    def fill(u, v):
        bump = 0.05 * math.sin(7.0 * u + 1.0) * math.sin(5.0 * v + 0.4) + 0.03 * math.sin(17 * u + 9 * v)
        rise = 0.12 * math.sin(math.pi * u) * math.sin(math.pi * v)
        return (x0 + (x1 - x0) * u, H - 0.12 + rise + bump, z0 + (z1 - z0) * v)

    straw.grid(np.eye(4), fill, 18, 10, flip=True)
    gold = Builder(mesh, "metal", dict(GOLD, wear_width=0.02, seed=7), group="coins")
    gold_heap(gold, (0.35, H - 0.1, -0.15), 0.55, 0.32, 0.2, 12, 11)
    # the plaque: crossed hammers on a pale board in a dark frame
    wood.using(params=dict(DARK_OAK, seed=50), group="frame").box(T(0, 0.47, D / 2 + 0.02), (0.78, 0.6, 0.05),
                                                                  bevel=0.02)
    wood.using(params=dict(PINE, seed=51, mark="hammers", ink="#5A2B14", mark_at=(0.0, 0.0), mark_size=0.21),
               group="plaque").box(T(0, 0.47, D / 2 + 0.06), (0.64, 0.46, 0.05), bevel=0.02)
    # coins spilt in front
    spill = gold.using(group="spill")
    for x, z, n in ((0.72, D / 2 + 0.38, 6), (1.02, D / 2 + 0.12, 4), (-0.85, D / 2 + 0.3, 5), (0.45, D / 2 + 0.55, 2)):
        coin_stack(spill, x, z, n, rng)
    coin(spill, T(-0.5, 0.27, D / 2 + 0.42) @ Rx(72) @ Ry(20), 0.27)
    for x, z in ((-0.2, D / 2 + 0.62), (0.15, D / 2 + 0.4), (-1.1, D / 2 + 0.55)):
        coin(spill, T(x, 0, z) @ Ry(rng.uniform(0, 360)) @ Rx(rng.uniform(-6, 6)))
    potions = [{"kind": "luck", "at": [-0.6, H - 0.06, 0.05], "turn": [0.0, 20.0, 6.0], "scale": 0.55},
               {"kind": "power", "at": [0.02, H, -0.25], "turn": [-4.0, -10.0, -2.0], "scale": 0.62},
               {"kind": "haste", "at": [0.66, H - 0.02, 0.12], "turn": [3.0, 35.0, -8.0], "scale": 0.52}]
    return mesh, potions


def chest_pack() -> tuple[Mesh, list[dict]]:
    """The Forger's Bundle (RefPackBundle): an open chest of boards with
    iron straps, gold corners and a gold lock, its round lid thrown back,
    heaped with gold coins, a teal cloth with a gold anvil hanging over its
    front, coins spilt in front of it."""
    mesh = Mesh("PackBundle")
    rng = np.random.default_rng(8)
    W, D, H, t = 2.3, 1.35, 0.9, 0.09
    wood = Builder(mesh, "wood", dict(OAK), group="chest")
    boards(wood, OAK, W, D, 0.06, 0.26, 3, t, "chest", 60)
    wood.using(params=dict(OAK, seed=59, tint=0.8), group="chest_floor").box(T(0, 0.04, 0), (W - 0.1, 0.08, D - 0.1),
                                                                          bevel=0.02)
    gold = Builder(mesh, "metal", dict(GOLD, wear_width=0.025, seed=3), group="corners")
    iron = Builder(mesh, "iron", dict(IRON, wear_width=0.03), group="straps")
    for sx in (-1, 1):
        for sz in (-1, 1):
            post = wood.using(params=dict(DARK_OAK, seed=70 + sx + 2 * sz), group=f"cpost{sx}{sz}")
            post.box(T(sx * (W / 2 - 0.03), H / 2, sz * (D / 2 - 0.03)) @ Rz(90), (H, 0.16, 0.16), bevel=0.035)
            for y in (0.11, H - 0.11):
                gold.using(group=f"corner{sx}{sz}{y:.2f}").box(
                    T(sx * (W / 2 - 0.03), y, sz * (D / 2 - 0.03)), (0.22, 0.22, 0.22), bevel=0.04)
    for sz in (-1, 1):
        for x in (-0.68, 0.68):
            iron.using(group=f"strap{sz}{x}").box(T(x, H / 2, sz * (D / 2 + 0.012)), (0.14, H - 0.02, 0.035),
                                                  bevel=0.01)
    # the lock
    gold.using(params=dict(GOLD, seed=4, mark="keyhole", ink="#3B230F", mark_at=(0.0, 0.0), mark_size=0.12,
                           wear_width=0.025), group="lock").box(T(0, H - 0.32, D / 2 + 0.04), (0.36, 0.44, 0.07),
                                                                bevel=0.025)
    # the lid, thrown back on its hinge along the back's top edge: a round
    # top of boards in cross-section pushed out along x, two iron straps over it
    rise, th = 0.38, 0.08
    ts = np.linspace(0, 1, 15)
    outer = [(-(D / 2) * math.cos(math.pi * s), rise * math.sin(math.pi * s)) for s in ts]
    inner = [(-(D / 2 - th) * math.cos(math.pi * s), (rise - th) * math.sin(math.pi * s)) for s in ts]
    opened = T(0, H, -D / 2) @ Rx(-108) @ T(0, -H, D / 2)
    lid = opened @ T(-W / 2, H, 0) @ Ry(90)  # its x back to front (a = -z), y up, pushed out along world x
    grain = opened @ T(-W / 2, H, 0)  # the boards' grain along x
    wood.using(params=dict(OAK, seed=80, tint=0.95), group="lid").prism(lid, outer + inner[::-1], W, local=grain)
    band = [(a * (1 + 0.025 / (D / 2)), b + 0.025 * math.sin(math.pi * s)) for (a, b), s in zip(outer, ts)]
    for x in (-0.68, 0.68):
        iron.using(group=f"lidstrap{x}").prism(lid @ T(0, 0, W / 2 + x - 0.07), band + outer[::-1], 0.14)
    # heaped with coins
    heap = gold.using(params=dict(GOLD, seed=12, wear_width=0.02), group="heap")
    gold_heap(heap, (0.0, H - 0.12, 0.0), W / 2 - 0.12, D / 2 - 0.12, 0.42, 44, 21)
    # the teal cloth over the front, right of the lock, a gold anvil on it
    along, length = path_along([(D / 2 - 0.25, H + 0.14), (D / 2 - 0.02, H + 0.1), (D / 2 + 0.06, H + 0.02),
                                (D / 2 + 0.08, H - 0.12), (D / 2 + 0.085, 0.12)])
    xa, xb = 0.26, 0.98

    def drape(u, v):
        end = length - 0.13 * (1 - abs(2 * u - 1))
        d = v * end
        q, nrm = along(d)
        q = q + nrm * (0.012 * math.sin(2 * math.pi * (1.4 * u) + 3 * d) * smooth(0.25, 0.6, d) + 0.004)
        spread = 0.035 * v * (2 * u - 1)
        return (xa + (xb - xa) * u + spread, q[1], q[0])

    Builder(mesh, "cloth", {"color": "#1E7F86", "seed": 5, "wear_width": 0.03, "grime_width": 0.0, "ao": 0.5,
                            "mark": "anvil", "ink": "#E8B030", "mark_at": (0.62, 0.52), "mark_size": 0.17},
            group="cloth", wear=0.3).grid(np.eye(4), drape, 10, 24, flip=True)
    spill = gold.using(params=dict(GOLD, seed=14, wear_width=0.02), group="spill")
    for x, z, n in ((-0.78, D / 2 + 0.35, 6), (-1.05, D / 2 + 0.12, 3), (0.95, D / 2 + 0.38, 5), (1.2, D / 2 + 0.1, 3)):
        coin_stack(spill, x, z, n, rng)
    coin(spill, T(-0.45, 0.27, D / 2 + 0.45) @ Rx(72) @ Ry(-15), 0.27)
    for x, z in ((0.3, D / 2 + 0.55), (-0.1, D / 2 + 0.7), (0.65, D / 2 + 0.68)):
        coin(spill, T(x, 0, z) @ Ry(rng.uniform(0, 360)) @ Rx(rng.uniform(-6, 6)))
    potions = [{"kind": "luck", "at": [-0.62, H + 0.12, -0.05], "turn": [-6.0, 25.0, 8.0], "scale": 0.58},
               {"kind": "twin", "at": [-0.05, H + 0.22, -0.3], "turn": [3.0, -10.0, -3.0], "scale": 0.55},
               {"kind": "reach", "at": [0.5, H + 0.14, -0.08], "turn": [5.0, -20.0, -9.0], "scale": 0.52}]
    return mesh, potions


def crown() -> Mesh:
    """VIP (RefPassCrown): a gold crown, eight points of two heights round
    a band with a rolled rim, a gold knob on every point, teal gems round
    the band and on the tall points."""
    mesh = Mesh("PassVip")
    gold = Builder(mesh, "metal", dict(GOLD, wear_width=0.03, seed=2), group="crown")
    R, th = 0.95, 0.06
    peaks = [0.94, 0.68, 0.86, 0.62, 0.8, 0.62, 0.86, 0.68]  # from the front round by +x
    ang = np.radians(np.arange(17) * 22.5)
    tops = []
    for k in range(8):
        tops += [peaks[k], 0.44]
    tops.append(peaks[0])

    def top(a):
        return float(np.interp(a % (2 * math.pi), ang, tops))

    def radius(y):
        return R + 0.07 * y  # flaring a little toward the points

    def outside(u, v):
        a = 2 * math.pi * u
        y = v * top(a)
        r = radius(y)
        return (r * math.sin(a), y, r * math.cos(a))

    def inside(u, v):
        a = 2 * math.pi * u
        y = v * top(a)
        r = radius(y) - th
        return (r * math.sin(a), y, r * math.cos(a))

    def lip(u, v):
        a = 2 * math.pi * u
        y = top(a)
        r = radius(y) - v * th
        return (r * math.sin(a), y, r * math.cos(a))

    gold.grid(np.eye(4), outside, 128, 6, closed_u=True)
    gold.grid(np.eye(4), inside, 128, 6, closed_u=True, flip=True)
    gold.grid(np.eye(4), lip, 128, 1, closed_u=True)
    # the rolled rim round its foot
    gold.using(group="rim").lathe(np.eye(4), [(R - th - 0.005, 0.0), (R + 0.06, 0.0), (R + 0.09, 0.06),
                                             (R + 0.07, 0.13), (R - 0.005, 0.14)], seg=48, cap_bottom=False,
                                  cap_top=False)
    # a knob on every point
    for k in range(8):
        a = math.radians(45 * k)
        y = peaks[k]
        s = 0.12 if y > 0.8 else 0.085
        r = radius(y) - th / 2
        # a four-sided pyramid on a square foot, a face toward you
        gold.using(group=f"knob{k}").lathe(T(r * math.sin(a), y - 0.03, r * math.cos(a)) @ Ry(45 * k + 45),
                                           [(0.0, 0.0), (s * 0.55, s * 0.25), (s, s * 0.6), (0.0, s * 1.9)], seg=4,
                                           sharp=(1, 2))
    # teal gems: big ones on the band under the tall points, small between,
    # one on each tall point
    gem = Builder(mesh, "gem", {"color": "#27C6C0", "light": "#C8FFF8", "dark": "#0B5E66", "seed": 4, "ao": 0.3},
                  group="gems", wear=0.0)
    for k in range(8):
        a = 45 * k
        big = peaks[k] > 0.79
        for y, s in (((0.29, 0.16) if big else (0.28, 0.09)), ((0.6, 0.075) if big else (None, 0))):
            if y is None:
                continue
            r = radius(y) - 0.01
            ar = math.radians(a)
            gem.using(group=f"gem{k}{y}").lathe(
                T(r * math.sin(ar), y, r * math.cos(ar)) @ Ry(a) @ Rx(90),
                [(0.0, 0.0), (s, 0.35 * s), (0.45 * s, 0.75 * s), (0.0, 0.8 * s)], seg=4, cap_bottom=False)
    return mesh


def hourglass() -> list[Mesh]:
    """2x Money (RefPassHourglass): an hourglass, round wooden ends with a
    gold knob on top, three turned wooden posts with brass rings, teal sand
    run half through; its glass a part of its own."""
    mesh, glass = Mesh("PassMoney"), Mesh("PassMoneyGlass", transparency=GLASS)
    wood = Builder(mesh, "wood", dict(DARK_OAK), group="ends")
    end = [(0.0, 0.0), (0.72, 0.0), (0.76, 0.03), (0.76, 0.11), (0.7, 0.15), (0.0, 0.16)]
    wood.using(params=dict(DARK_OAK, seed=1), group="foot").lathe(np.eye(4), end, seg=40, sharp=(1, 2, 3, 4, 5))
    wood.using(params=dict(DARK_OAK, seed=2), group="head").lathe(T(0, 1.96, 0) @ Rx(180), end, seg=40,
                                                                  sharp=(1, 2, 3, 4, 5))
    brass = Builder(mesh, "metal", dict(BRASS, wear_width=0.02, seed=5), group="brass")
    brass.using(group="knob").lathe(T(0, 1.96, 0), [(0.0, 0.0), (0.12, 0.0), (0.1, 0.06), (0.05, 0.1), (0.0, 0.11)],
                                    seg=16, sharp=(1,))
    for k, a in enumerate((90, -90, 180)):
        ar = math.radians(a)
        x, z = 0.6 * math.sin(ar), 0.6 * math.cos(ar)
        p = wood.using(params=dict(OAK, seed=10 + k), group=f"post{k}")
        p.lathe(T(x, 0.16, z), [(0.08, 0.0), (0.11, 0.05), (0.075, 0.14), (0.07, 1.5), (0.11, 1.59), (0.08, 1.64)],
                seg=12, cap_bottom=False, cap_top=False)
        for y in (0.4, 1.4):
            brass.using(group=f"ring{k}{y}").lathe(T(x, y, z), [(0.07, -0.05), (0.1, -0.035), (0.1, 0.035),
                                                                (0.07, 0.05)], seg=12, cap_bottom=False,
                                                   cap_top=False)

    def bulb(y):
        s = (y - 0.16) / 0.74 if y < 0.98 else (1.8 - y) / 0.74
        s = min(max(s, 0.0), 1.0)
        return 0.06 + 0.36 * math.sin(math.pi * (0.25 + 0.75 * s))

    ys = np.linspace(0.16, 1.8, 41)
    Builder(glass, "glass", {"color": "#D6F2EE", "ao": 0.0}, group="glass", wear=0.0).lathe(
        np.eye(4), [(bulb(y), y) for y in ys], seg=28, cap_bottom=False, cap_top=False)
    sand = Builder(mesh, "sand", {"color": "#3FC4B6", "seed": 6, "ao": 0.4}, group="sand", wear=0.0)
    pile = [(0.0, 0.17)] + [(min(bulb(y) - 0.03, 0.34 * (1 - ((y - 0.17) / 0.32) ** 1.6) + 0.02), y)
                            for y in np.linspace(0.18, 0.47, 9)] + [(0.0, 0.5)]
    sand.lathe(np.eye(4), pile, seg=24, cap_bottom=False, cap_top=False)
    upper = [(0.0, 0.95)] + [(bulb(y) - 0.03, y) for y in np.linspace(0.97, 1.3, 8)] + [(0.18, 1.29), (0.0, 1.25)]
    sand.using(group="sand_top").lathe(np.eye(4), upper, seg=24, cap_bottom=False, cap_top=False)
    sand.using(group="stream").tube(np.eye(4), [(0, 0.96, 0), (0, 0.7, 0), (0, 0.47, 0)], 0.012, seg=6)
    return [mesh, glass]


def flask() -> list[Mesh]:
    """Long Brews (RefPassPotion): a round flask of orange brew with a
    yellow lightning bolt on it, a cork in its neck; its glass a part of
    its own."""
    # its glass clearer than the others: the brew should show through it at full colour
    mesh, glass = Mesh("PassBrew"), Mesh("PassBrewGlass", transparency=0.72)
    yc, rg = 0.82, 0.8
    rl, ytop = 0.75, 1.42  # the brew's radius and level
    prof = [(0.0, 0.03), (0.28, 0.03)]
    for ph in np.radians(np.linspace(-69, 62, 22)):
        prof.append((rg * math.cos(ph), yc + rg * math.sin(ph)))
    prof += [(0.21, 1.62), (0.2, 1.95), (0.25, 1.98), (0.25, 2.05), (0.2, 2.07)]
    Builder(glass, "glass", {"color": "#F4E6D8", "below": "#FF8C2A", "below_y": ytop, "ao": 0.0},
                   group="glass", wear=0.0).lathe(
        np.eye(4), prof, seg=32, cap_top=False)
    top_ph = math.degrees(math.asin((ytop - yc) / rl))
    liq = [(0.0, yc - rl)] + [(rl * math.cos(p), yc + rl * math.sin(p)) for p in
                              np.radians(np.linspace(-80, top_ph, 20))] + [(0.0, ytop)]
    Builder(mesh, "liquid", {"color": "#FF8A1E", "deep": "#C2300C", "seed": 3, "ao": 0.25, "mark": "bolt",
                             "ink": "#FFE14D", "mark_at": (0.02, 0.8), "mark_size": 0.48},
            group="brew", wear=0.0).lathe(np.eye(4), liq, seg=32, cap_bottom=False, cap_top=False)
    Builder(mesh, "cork", {"color": "#B9875A", "seed": 2, "wear_width": 0.03}, group="cork", wear=0.6).lathe(
        np.eye(4), [(0.17, 1.8), (0.2, 2.1), (0.225, 2.27), (0.2, 2.33), (0.0, 2.34)], seg=16)
    return [mesh, glass]


def striped_cloth(mesh: Mesh, m: np.ndarray, n: int, sw: float, depth: float, drop: float, bend: float,
                  h0: float, arc: float, colours, piping: dict | None, name: str, nv: int = 44,
                  puff_k: float = 1.0) -> None:
    """An awning: n stripes, `colours` by turns, each a strip of cloth
    sloping down toward you from the back (`depth` deep, falling `drop`),
    rolling over a rounded front edge (`bend`) and hanging as a puffed flap
    with a round scalloped foot (down `h0` to its corners, then `arc`), with
    `piping` along every scallop if given. In m's space: x across, the
    front toward +Z, the back's top edge at y = 0, z = -depth."""
    t1 = np.array([depth, -drop]) / math.hypot(depth, drop)
    a0 = math.atan2(t1[1], t1[0])
    end = np.array([0.0, -drop])
    centre = end + bend * np.array([t1[1], -t1[0]])
    path = [np.array([-depth, 0.0]) + t1 * d for d in np.linspace(0, math.hypot(depth, drop), 12)]
    for a in np.linspace(a0, -math.pi / 2, 8)[1:]:
        path.append(centre + bend * np.array([-math.sin(a), math.cos(a)]))
    path = np.array(path)
    seg = np.r_[0, np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))]
    top_len = seg[-1]
    start = path[-1]

    def along(d):
        """(point, outward normal) at arc length d along the cloth."""
        if d >= top_len:
            return start + np.array([0.0, -(d - top_len)]), np.array([1.0, 0.0])
        i = int(np.clip(np.searchsorted(seg, d) - 1, 0, len(seg) - 2))
        t = (d - seg[i]) / max(seg[i + 1] - seg[i], 1e-9)
        g = path[i + 1] - path[i]
        g = g / np.linalg.norm(g)
        return path[i] * (1 - t) + path[i + 1] * t, np.array([-g[1], g[0]])

    def foot(u):
        return h0 + arc * math.sqrt(max(0.0, 1 - (2 * u - 1) ** 2))

    def puff(u, d, i):
        # each stripe bulges between its seams, most on the flap, pinned flat
        # at the wall; a soft fold down the flap
        pin = smooth(0.0, 0.25 * puff_k, d)
        amp = (0.03 + 0.025 * smooth(top_len * 0.6, top_len + 0.5 * puff_k, d)) * puff_k
        bulge = amp * pin * math.sin(math.pi * u) ** 0.8
        fold = 0.012 * puff_k * math.sin(math.pi * u * 2 + 1.3 * i) * smooth(top_len, top_len + 0.4 * puff_k, d)
        return bulge + fold * math.sin(math.pi * u)

    # no grime in the creases where the stripes meet: on cloth it reads as smudges
    cloth = {"wear_width": 0.04, "wear_amount": 0.6, "ao": 0.5, "grime_width": 0.0}
    for i in range(n):
        colour = colours[i % len(colours)]
        # no edge wear on the cloth: its only edge, the scallops, is under the piping
        b = Builder(mesh, "cloth", dict(cloth, color=colour, seed=40 + i), group=name, wear=0.0)
        x0 = (i - n / 2) * sw

        def f(u, v, x0=x0, i=i):
            d = v * (top_len + foot(u))
            q, nrm = along(d)
            q = q + nrm * puff(u, d, i)
            return (x0 + u * sw, q[1], q[0])

        b.grid(m, f, 12, nv, flip=True)  # across x down the cloth faces in: turn it
        if piping:
            # the gold piping along this stripe's scallop, just in front of it
            pts = []
            for u in np.linspace(0, 1, 13):
                d = top_len + foot(u)
                q, nrm = along(d)
                q = q + nrm * (puff(u, d, i) + 0.012)
                pts.append((x0 + u * sw, q[1] + 0.004, q[0]))
            Builder(mesh, "paint", dict(piping, seed=60 + i), group=f"{name}_piping{i}", wear=0.4).tube(
                m, pts, 0.04 * puff_k ** 0.5, seg=8)


def mini_stall() -> Mesh:
    """Big Market (RefPassStall): a little market stall, a counter of
    boards with a crossed-hammers plaque under a red and cream awning on
    four posts, a lantern hung from its corner, little bottles and a crate
    of greens on the counter."""
    mesh = Mesh("PassStock")
    W, D = 2.2, 0.9
    wood = Builder(mesh, "wood", dict(OAK), group="counter")
    boards(wood, OAK, W, D, 0.06, 0.25, 3, 0.08, "counter", 90)
    wood.using(params=dict(DARK_OAK, seed=95), group="top").box(T(0, 0.88, 0.04), (W + 0.24, 0.09, D + 0.14),
                                                                bevel=0.03, pieces=2)
    wood.using(params=dict(DARK_OAK, seed=96), group="sframe").box(T(0, 0.45, D / 2 + 0.02), (0.6, 0.46, 0.04),
                                                                   bevel=0.015)
    wood.using(params=dict(PINE, seed=97, mark="hammers", ink="#5A2B14", mark_at=(0.0, 0.0), mark_size=0.16),
               group="splaque").box(T(0, 0.45, D / 2 + 0.05), (0.48, 0.36, 0.04), bevel=0.015)
    for sx in (-1, 1):
        for sz, top in ((1, 2.08), (-1, 2.3)):
            wood.using(params=dict(DARK_OAK, seed=100 + sx + 3 * sz), group=f"spost{sx}{sz}").box(
                T(sx * (W / 2 + 0.04), top / 2, sz * (D / 2 - 0.02)) @ Rz(90), (top, 0.12, 0.12), bevel=0.03)
    n = 7
    sw = (W + 0.36) / n
    depth, drop = D + 0.18, 0.24
    striped_cloth(mesh, T(0, 2.32, -D / 2 - 0.04 + depth), n, sw, depth, drop, 0.06, 0.1, 0.17,
                  ("#B8312A", "#EFE0C8"), None, "roof", nv=30, puff_k=0.6)
    # the lantern, hung from an iron arm off the front right post
    iron = Builder(mesh, "iron", dict(IRON, wear_width=0.02), group="arm")
    px, pz = W / 2 + 0.04, D / 2 - 0.02
    iron.tube(np.eye(4), [(px, 1.9, pz), (px + 0.2, 1.92, pz), (px + 0.38, 1.9, pz), (px + 0.4, 1.82, pz)], 0.022,
              seg=6)
    lx, ly = px + 0.4, 1.47
    LANTERN = np.diag([1.4, 1.4, 1.4, 1.0])  # its size
    brass = Builder(mesh, "metal", dict(BRASS, wear_width=0.02, seed=8), group="lantern")
    brass.lathe(T(lx, ly, pz) @ LANTERN, [(0.15, 0.17), (0.17, 0.2), (0.07, 0.3), (0.0, 0.32)], seg=6, cap_top=False)
    brass.using(group="lantern_foot").lathe(T(lx, ly, pz) @ LANTERN, [(0.0, -0.2), (0.15, -0.2), (0.15, -0.15), (0.12, -0.14)],
                                            seg=6, cap_top=True)
    brass.using(group="lantern_loop").tube(np.eye(4), [(lx, ly + 0.43, pz), (lx, ly + 0.48, pz),
                                                       (lx, 1.82, pz)], 0.015, seg=6)
    Builder(mesh, "flat", {"color": "#FFC75A", "ao": 0.0}, group="glow", wear=0.0).lathe(
        T(lx, ly, pz) @ LANTERN, [(0.12, -0.14), (0.125, 0.17)], seg=6, cap_bottom=False, cap_top=False)
    for k in range(6):
        a = math.radians(60 * k + 30)
        brass.using(group=f"bar{k}").tube(np.eye(4), [(lx + 0.18 * math.sin(a), ly - 0.21, pz + 0.18 * math.cos(a)),
                                                      (lx + 0.18 * math.sin(a), ly + 0.25, pz + 0.18 * math.cos(a))],
                                          0.016, seg=5, cap=False)
    # little bottles and a crate of greens on the counter
    top = 0.925
    for k, (x, z, colour, deep, r) in enumerate(((-0.75, 0.12, "#43C9C4", "#14767D", 0.17),
                                                 (-0.3, 0.05, "#5AD0E0", "#1A7090", 0.15),
                                                 (0.12, 0.16, "#F4C93E", "#B07A10", 0.11))):
        liq = Builder(mesh, "liquid", {"color": colour, "deep": deep, "seed": 20 + k, "ao": 0.3},
                      group=f"bottle{k}", wear=0.0)
        yc = top + r * 0.95
        prof = [(0.0, top)] + [(r * math.cos(p), yc + r * math.sin(p)) for p in np.radians(np.linspace(-70, 65, 10))]
        prof += [(r * 0.4, yc + r * 1.25), (r * 0.42, yc + r * 1.5)]
        liq.lathe(T(x, 0, z), prof, seg=14, cap_top=False)
        Builder(mesh, "cork", {"color": "#B9875A", "seed": 30 + k}, group=f"cork{k}", wear=0.5).lathe(
            T(x, 0, z), [(r * 0.38, yc + r * 1.45), (r * 0.45, yc + r * 1.85), (0.0, yc + r * 1.9)], seg=10)
    wood.using(params=dict(PINE, seed=110), group="box").box(T(0.68, top + 0.12, 0.05), (0.5, 0.24, 0.34),
                                                             bevel=0.025)
    leaves = Builder(mesh, "paint", {"color": "#4E9A34", "seed": 9, "ao": 0.7}, group="greens", wear=0.0)
    for k, (dx, dz, s) in enumerate(((-0.12, 0.0, 0.14), (0.05, 0.04, 0.16), (0.16, -0.04, 0.12))):
        leaves.using(group=f"leaf{k}").lathe(T(0.68 + dx, top + 0.2, 0.05 + dz),
                                             [(0.0, 0.0), (s, 0.02), (s * 0.85, s * 0.7), (s * 0.4, s * 1.05),
                                              (0.0, s * 1.15)], seg=10)
    return mesh


# ================================================================ export


def records(mesh: Mesh, uvs: dict, offset: np.ndarray) -> np.ndarray:
    rows = []
    for c in mesh.charts:
        t = c.tri
        p = c.p[t] + offset
        vn = c.n[t]
        fn = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
        fn /= np.maximum(np.linalg.norm(fn, axis=1, keepdims=True), 1e-12)
        uv = uvs[id(c)][t]
        r = np.zeros(len(t), fbx.SMOOTH_RECORD)
        r["p"], r["vn"], r["n"], r["uv"] = p, vn, fn, uv
        r["c"] = 1.0
        rows.append(r)
    return np.concatenate(rows)


def fit_camera(points: np.ndarray, toward, fov: float, aspect: float,
               top_at: float | None = None) -> tuple[np.ndarray, np.ndarray]:
    """The eye and look point so that `points`, seen from `toward` with a
    vertical field of view of `fov` degrees, just fill a frame of `aspect`
    (width / height), centred; or, given `top_at`, with their top that far
    down the frame (a fraction of its height) instead of centred up and
    down."""
    f = -np.asarray(toward, float)
    f /= np.linalg.norm(f)
    r = np.cross(f, [0.0, 1.0, 0.0])
    r /= np.linalg.norm(r)
    u = np.cross(r, f)
    th = math.tan(math.radians(fov) / 2)
    centre = (points.min(0) + points.max(0)) / 2

    def spans(eye):
        q = points - eye
        z = q @ f
        x = (q @ r) / z / (th * aspect)
        y = (q @ u) / z / th
        return x.min(), x.max(), y.min(), y.max()

    dist = np.linalg.norm(points.max(0) - points.min(0)) / th
    for _ in range(6):
        lo, hi = 0.01, dist * 4
        for _ in range(60):
            mid = (lo + hi) / 2
            x0, x1, y0, y1 = spans(centre - f * mid)
            if max(-x0, x1, -y0, y1) > 1:
                lo = mid
            else:
                hi = mid
        dist = hi
        x0, x1, y0, y1 = spans(centre - f * dist)
        # move sideways so the silhouette sits in the middle
        z = np.mean((points - (centre - f * dist)) @ f)
        centre = centre + r * (x0 + x1) / 2 * th * aspect * z + u * (y0 + y1) / 2 * th * z
    if top_at is not None:
        x0, x1, y0, y1 = spans(centre - f * dist)
        z = np.mean((points - (centre - f * dist)) @ f)
        centre = centre + u * (y1 - (1 - 2 * top_at)) * th * z
    return centre - f * dist, centre


def preview(folder: Path, things: list[dict], atlases: dict, size: int = 520) -> None:
    folder.mkdir(parents=True, exist_ok=True)
    views = []
    for th in things:
        rows_opaque, rows_clear = [], []
        for name, tris, alpha, atlas in th["pieces"]:
            p = tris["p"].reshape(-1, 3)
            n = tris["vn"].reshape(-1, 3)
            c = tris["c"].reshape(-1, 3)
            k = len(p)
            uv = tris["uv"].reshape(-1, 2)
            rows = np.concatenate([p, n, c, np.full((k, 1), alpha), np.full((k, 1), float(atlas)), uv],
                                  axis=1).astype(np.float32)
            (rows_opaque if alpha >= 0.999 else rows_clear).append(rows)
        eye, look = th["eye"], th["look"]
        rows_clear.sort(key=lambda r: -np.linalg.norm(r[:, :3].mean(0) - eye))
        data = np.concatenate(rows_opaque + rows_clear)
        name = th["name"]
        data.tofile(folder / f"{name}.bin")
        aspect = th["aspect"]
        w, h = (size, int(size / aspect)) if aspect >= 1 else (int(size * aspect), size)
        if aspect > 3:
            w, h = 1600, max(60, int(1600 / aspect))
        views.append({"file": f"{name}.png", "data": f"{name}.bin",
                      "opaque": int(sum(len(r) for r in rows_opaque)), "w": w, "h": h,
                      "eye": list(map(float, eye)), "look": list(map(float, look)), "fovy": th["fov"]})
    first = list(atlases.values())
    Image.open(first[0]).save(folder / "atlas.png")
    Image.open(first[1] if len(first) > 1 else first[0]).save(folder / "atlas2.png")
    job = {"atlas": "atlas.png", "atlas2": "atlas2.png", "ambient": AMBIENT.tolist(), "light": LIGHT.tolist(),
           "dir": LIGHT_DIR.tolist(), "views": views}
    (folder / "job.json").write_text(json.dumps(job))
    subprocess.run(["node", str(VIEWPORT), str(folder / "job.json")], check=True)


_POTIONS: dict | None = None


def potion_pieces(entries: list[dict]) -> list[tuple]:
    """A pack's potions as the preview draws them: each kind's bottle from
    the shop's own builder (tools/shop/potions.py), placed as the game
    places it (Client.ShopModels: at its foot, turned by X then Y then Z,
    `scale` times its size), in the potion atlas."""
    global _POTIONS
    if _POTIONS is None:
        sys.path.insert(0, str(ROOT / "tools" / "shop"))
        import potions  # noqa: E402

        _POTIONS = potions.build()
    alpha = {"Body": 1.0, "Glass": 0.38, "Shine": 0.7}  # Server.Systems.ShopMeshes' transparencies
    out = []
    for e in entries:
        tx, ty, tz = e["turn"]
        m = T(*e["at"]) @ Rx(tx) @ Ry(ty) @ Rz(tz)
        for piece, tris in _POTIONS[e["kind"]].items():
            t = tris.copy()
            q = t["p"].reshape(-1, 3) * e["scale"]
            t["p"] = (q @ m[:3, :3].T + m[:3, 3]).reshape(t["p"].shape)
            for k in ("vn", "n"):
                t[k] = (t[k].reshape(-1, 3) @ m[:3, :3].T).reshape(t[k].shape)
            out.append((f"{e['kind']}{piece}", t, alpha[piece], 2))
    return out


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--preview", type=Path)
    a = ap.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    # each view framed to its picture's box on the page (Client.MarketPage)
    groups = {
        "stall": [(awning, (0, 0, -6), {"toward": (0, 0.38, 1), "fov": 6, "aspect": 1248 / 100,
                                        "fit_min_z": -0.25}),  # the back of the slope runs off the top
                  # its top where the picture's is, so the bottles' feet stay on it
                  (shelf, (0, 0, 0), {"toward": (0, 0.42, 1), "fov": 6, "aspect": 1300 / 164, "top_at": 0.03})],
        "packs": [(crate_pack, (-12, 0, 8), {"toward": (-0.22, 0.5, 1), "fov": 18, "aspect": 266 / 244}),
                  (chest_pack, (-6, 0, 8), {"toward": (0.22, 0.5, 1), "fov": 18, "aspect": 292 / 245})],
        "passes": [(crown, (0, 0, 8), {"toward": (0, 0.16, 1), "fov": 18, "aspect": 152 / 112}),
                   (hourglass, (5, 0, 8), {"toward": (0, 0.15, 1), "fov": 18, "aspect": 106 / 116}),
                   (flask, (10, 0, 8), {"toward": (0, 0.12, 1), "fov": 18, "aspect": 108 / 118}),
                   (mini_stall, (15, 0, 8), {"toward": (0.3, 0.25, 1), "fov": 18, "aspect": 204 / 136})],
    }
    info = {"parts": [], "views": {}, "atlases": {}, "potions": {}}
    fbx_meshes = []
    previews = []
    atlases = {}
    for gname, items in groups.items():
        meshes = []
        placed = []
        for make, offset, view in items:
            made = make()
            potions = []
            if isinstance(made, tuple):  # a pack: its mesh and the potions standing in it
                made, potions = made
            made = made if isinstance(made, list) else [made]
            meshes += made
            placed.append((made, np.asarray(offset, float), view, potions))
        print(f"{gname}:")
        # the stall's few big charts keep wide gutters; the packs' and passes' many small ones narrow
        baked = bake.bake(meshes, gutter=4 if gname == "stall" else 2)
        path = OUT / f"{gname}_atlas.png"
        Image.fromarray(baked.image).save(path)
        atlases[gname] = path
        info["atlases"][gname] = {"file": path.name, "density": round(baked.density, 2)}
        for made, offset, view, potions in placed:
            pieces = []
            pts = []
            for m in made:
                tris = records(m, baked.uvs, offset)
                fbx_meshes.append((m.name, tris))
                lo = tris["p"].reshape(-1, 3).min(0)
                hi = tris["p"].reshape(-1, 3).max(0)
                info["parts"].append({"name": m.name, "atlas": gname, "transparency": m.transparency,
                                      "triangles": int(len(tris)), "min": lo.round(4).tolist(),
                                      "max": hi.round(4).tolist(), "offset": offset.round(4).tolist()})
                local = tris.copy()
                local["p"] = local["p"] - offset
                pieces.append((m.name, local, 1 - m.transparency, 1))
                pts.append(local["p"].reshape(-1, 3))
            key = made[0].name
            if potions:
                info["potions"][key] = potions
                for piece in potion_pieces(potions):
                    pieces.append(piece)
                    pts.append(piece[1]["p"].reshape(-1, 3))
            pts = np.concatenate(pts)
            if "fit_min_z" in view:  # framed on its front; what's further back may run off the frame
                pts = pts[pts[:, 2] >= view["fit_min_z"]]
            eye, look = fit_camera(pts, view["toward"], view["fov"], view["aspect"], view.get("top_at"))
            info["views"][key] = {"parts": [m.name for m in made], "eye": eye.round(4).tolist(),
                                  "look": look.round(4).tolist(), "fov": view["fov"],
                                  "aspect": round(view["aspect"], 4)}
            previews.append({"name": key, "pieces": pieces, "eye": eye, "look": look, "fov": view["fov"],
                             "aspect": view["aspect"], "group": gname})
    total = sum(len(t) for _, t in fbx_meshes)
    print(f"{len(fbx_meshes)} meshes, {total} triangles")
    for name, t in fbx_meshes:
        assert len(t) <= fbx.MAX_TRIANGLES, f"{name} has {len(t)} triangles"
    (OUT / "stall.fbx").write_bytes(fbx.write_fbx(fbx.scene(fbx_meshes)))
    (OUT / "stall.json").write_text(json.dumps(info, indent=1) + "\n")
    if a.preview:
        for gname in atlases:
            preview(a.preview / gname, [p for p in previews if p["group"] == gname],
                    {gname: atlases[gname], "potions": POTION_ATLAS})


if __name__ == "__main__":
    main()
