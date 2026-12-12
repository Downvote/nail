#!/usr/bin/env python3
"""The plaza's props, modelled after the user's asset sheets
(reference/sheet1.webp, reference/sheet2.webp) with the courtyard's kit and
dressed in the plaza atlas (plaza_skin.py): lamps and lanterns, banners,
the golden hammer, leafy trees, bushes and hedges (foliage.py: folded
leaves over dark cores, bark limbs, needle sprays, star flowers), flowers,
the forge, the anvil on its stump, the plank pile with its nail, the big
wooden hammer, crates, barrels, buckets, sacks, a chest, the tool rack, the
workbench, shelves, a log rack, bellows, coal and ore, benches, sign boards
and posts, stone pillars, rocks and grass.

Each prop is built standing on its foot (the middle of its base) at the
origin, its front toward +Z, in studs. What glows on it (a lantern's
middle, a forge's coals) is not part of the mesh: the game puts a Neon
ball there, with a light, so only round things glow. Every face wears the
atlas: faces show whole cells ("fit"), banners their cloth whole;
leaves, bark and petals are flat colour on the atlas's white cell.

The leafy kinds come in variants (treeGreen1..4, treeBlossom1..4,
treePine1..3, bush1..3, flowerBush1..3, pinkBush1..3, hedge1..3); build.py
picks one per spot. A tree's leaf clumps (a pine's two tiers) are parts of
their own, Prop_<id>_<k>, each with the point it turns about in the wind
(its pivot, from the prop's foot) and how far it bends in a full gust in
degrees; a bush's main part sways whole about its root. A tree stands on
the foot of its trunk rather than the middle of its base.

It writes:
  tools/plaza/out/props.fbx    every prop as MeshParts, Prop_<id> and its
                               swaying Prop_<id>_<k>, side by side along X
                               (GAP apart)
  tools/plaza/out/props.json   each prop's exported bounds and offset, its
                               size, foot, triangles, glows and hull, and
                               its swaying parts with pivots and bends

    python3 tools/plaza/kit_props.py                   # every prop
    python3 tools/plaza/kit_props.py --sheet OUT.png   # and a review sheet
    python3 tools/plaza/kit_props.py --only anvil --sheet OUT.png

Needs numpy; the sheet needs Pillow, Node and Playwright.
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path
from typing import Callable

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / "tools" / "courtyard"))
sys.path.insert(0, str(HERE))
import fbx  # noqa: E402
import kit  # noqa: E402
import plaza_skin  # noqa: E402
from kit import Part, Rx, Ry, Rz, T, apply, beam, block, contact_shade, frame_between, lathe, normals, slab, shade  # noqa: E402
from plaza_skin import L, rgb  # noqa: E402
import foliage  # noqa: E402
from foliage import clump, hexes, leaf_dress, limb, needles, on_box, rounded_box, spine, stars  # noqa: E402

OUT = HERE / "out"
GAP = 6.0

# flat colours (the atlas's white cell), for what the sheets paint plain
LEAF_TINT = rgb("#78c23a")
PETAL = rgb("#fff6ea")
PETAL_PINK = rgb("#f49cc4")
HEART = rgb("#ffc93a")
YELLOW = rgb("#ffd24a")
LAVENDER = rgb("#a47ae0")
ROPE = rgb("#c8955a")
LEATHER = rgb("#7a4a36")
ROCK = rgb("#a690ad")
JARS = [rgb("#5f86d6"), rgb("#6cb46a"), rgb("#d0606a"), rgb("#b07a4a")]
GEMS = {"gold": None, "ruby": rgb("#e0444c"), "sapphire": rgb("#4f86f0"), "amethyst": rgb("#a564e6"),
        "crystal": rgb("#dbe8ff"), "silver": rgb("#c9c9d6")}

# the name board's face, where the game hangs the owner's name: its size
# and middle in the prop's frame (its front toward +Z)
SIGN_FACE = {"size": [7.6, 2.5, 0.1], "centre": [0.0, 2.6, 0.2]}


class Prop:
    """One prop as it is built: its triangles and where it glows."""

    def __init__(self, pid: str):
        self.pid = pid
        self.part = Part(f"Prop_{pid}")
        self.glows: list[dict] = []
        self.ground = True  # stands on the ground: darken its foot
        # parts of it that sway in the wind (a tree's leaf clumps), each a
        # mesh of its own: (part, the point it turns about, how far it bends
        # in a full gust, degrees)
        self.sways: list[tuple[Part, np.ndarray, float]] = []
        # the main part's own sway (a bush, about its foot), if it sways
        self.bend: float | None = None
        self.foot: np.ndarray | None = None  # its foot, if not the middle of its base (a tree's trunk)
        self.box: tuple | None = None  # its collider (lo, hi), if not its bounds (a hedge)

    def glow(self, kind: str, at, r: float) -> None:
        self.glows.append({"kind": kind, "centre": [round(float(v), 4) for v in at], "radius": round(float(r), 4)})

    def sway(self, pivot, bend: float) -> Part:
        """A new part that sways about `pivot`, bending `bend` degrees."""
        part = Part(f"Prop_{self.pid}_{len(self.sways) + 1}")
        self.sways.append((part, np.asarray(pivot, float), float(bend)))
        return part


BUILDERS: dict[str, Callable[[Prop, np.random.Generator], None]] = {}


def builds(fn):
    BUILDERS[fn.__name__] = fn
    return fn


def variants(n: int):
    """Builds props `<name>1` to `<name>n`, each from fn(pr, rng, v)."""

    def deco(fn):
        for v in range(1, n + 1):
            def one(pr: Prop, rng, v: int = v) -> None:
                fn(pr, rng, v)

            one.__name__ = f"{fn.__name__}{v}"
            BUILDERS[one.__name__] = one
        return fn

    return deco


# ------------------------------------------------------------------ helpers


def box(p: Part, lo, hi, col, c: float = 0.06, **kw) -> None:
    kit.box_between(p, lo, hi, col, c, **kw)


def rod(p: Part, a, b, r: float, col, seg: int = 8, caps: bool = True) -> None:
    """A round bar from a to b."""
    a, b = np.asarray(a, float), np.asarray(b, float)
    n = float(np.linalg.norm(b - a))
    lathe(p, frame_between(a, b) @ Rz(-90), [(r, -n / 2), (r, n / 2)], seg, col, cap_bottom=caps, cap_top=caps)


def cap(p: Part, m: np.ndarray, r: float, seg: int, col, phase: float = 0.0) -> None:
    """A flat round lid of radius r in m's XZ plane, facing m's +Y."""
    a = phase + np.arange(seg) * 2 * np.pi / seg
    kit.polygon(p, m, [(r * np.cos(t), 0.0, r * np.sin(t)) for t in a], col, outward=(0, -1, 0))


def sphere(c, r: float, seg: int = 10) -> tuple[np.ndarray, np.ndarray]:
    """A ball's triangles and normals (the review sheet's glows)."""
    th = np.linspace(0, np.pi, seg // 2 + 1)
    ph = np.linspace(0, 2 * np.pi, seg + 1)
    tris = []
    for i in range(len(th) - 1):
        for j in range(seg):
            a = [(th[i], ph[j]), (th[i + 1], ph[j]), (th[i + 1], ph[j + 1]), (th[i], ph[j + 1])]
            q = [np.array([np.sin(t) * np.cos(f), np.cos(t), np.sin(t) * np.sin(f)]) for t, f in a]
            tris += [[q[0], q[1], q[2]], [q[0], q[2], q[3]]]
    n = np.array(tris)
    return np.asarray(c) + n * r, n


def lantern(pr: Prop, m: np.ndarray, s: float = 1.0, kind: str = "lantern") -> None:
    """The sheets' lantern, its middle at m: an iron base and rim, four
    corner bars, a four-sided roof with a ring on top; a ball glows inside."""
    p = pr.part
    iron = L("iron", 0.8)
    w, h = 0.9 * s, 1.0 * s
    block(p, m @ T(0, -h / 2 - 0.07 * s, 0), (w + 0.22 * s, 0.14 * s, w + 0.22 * s), iron, c=0.035 * s)
    block(p, m @ T(0, -h / 2 - 0.2 * s, 0), (w * 0.62, 0.12 * s, w * 0.62), iron, c=0.025 * s)
    for sx in (-1, 1):
        for sz in (-1, 1):
            block(p, m @ T(sx * w / 2, 0, sz * w / 2), (0.11 * s, h, 0.11 * s), iron, c=0.02 * s)
    block(p, m @ T(0, h / 2 + 0.05 * s, 0), (w + 0.18 * s, 0.1 * s, w + 0.18 * s), iron, c=0.03 * s)
    lathe(p, m @ T(0, h / 2 + 0.1 * s, 0), [(0.82 * s, 0), (0.82 * s, 0.07 * s), (0.16 * s, 0.46 * s),
                                           (0.13 * s, 0.56 * s)], 4, iron, phase=np.pi / 4)
    lathe(p, m @ T(0, h / 2 + 0.8 * s, 0) @ Rx(90), [(0.17 * s, -0.04 * s), (0.17 * s, 0.04 * s), (0.1 * s, 0.04 * s),
                                                     (0.1 * s, -0.04 * s)], 8, iron, cap_bottom=False, cap_top=False)
    pr.glow(kind, apply(m, [0, 0, 0]), 0.4 * s)


def banner_cloth(p: Part, m: np.ndarray, w: float, h: float, col=None) -> None:
    """A swallow-tailed cloth hanging from m (the middle of its top edge),
    facing +Z: the sheet's red banner with its crossed hammers (or plain,
    in `col`)."""
    notch = 0.22 * h
    halves = [[(-w / 2, 0), (0, 0), (0, -h + notch), (-w / 2, -h)], [(0, 0), (w / 2, 0), (w / 2, -h), (0, -h + notch)]]
    col = L("banner") if col is None else col
    with plaza_skin.decal(m @ T(0, -h / 2, 0), w, h):
        for half in halves:
            kit.prism(p, m, half, 0.08, col, c=0.0)


def stone_foot(p: Part, w: float, h: float, col=None) -> None:
    """A stone block under a post, chamfered, its top a little smaller."""
    col = L("block") if col is None else col
    box(p, (-w / 2, 0, -w / 2), (w / 2, h * 0.75, w / 2), col, c=0.1, skip=("y-",))
    box(p, (-w / 2 + 0.12, h * 0.75, -w / 2 + 0.12), (w / 2 - 0.12, h, w / 2 - 0.12), shade(col, 0.92), c=0.08)


def lump(p: Part, m: np.ndarray, s: float, col, rng: np.random.Generator, c: float = 0.12) -> None:
    """A faceted lump (coal, ore, a rock)."""
    block(p, m @ Ry(rng.uniform(0, 90)) @ Rx(rng.uniform(-18, 18)) @ Rz(rng.uniform(-18, 18)),
          (s, s * rng.uniform(0.7, 0.9), s * rng.uniform(0.8, 1.0)), shade(col, rng.uniform(0.85, 1.0)), c=c * s)


# ------------------------------------------------------------------ the square: statue, lamps, banners, benches


@builds
def statue(pr: Prop, rng) -> None:
    """The golden hammer: a chunky block head with darker bands, a square
    handle with grip bands, standing upright (head up) on its foot."""
    p = pr.part
    gold, band = L("gold"), L("gold", 0.72)
    hl = 9.4  # the handle, up to the head
    block(p, T(0, hl / 2, 0), (1.25, hl, 1.25), gold, c=0.16, skip=("y-",))
    for y in (0.6, 1.5, 2.4):
        block(p, T(0, y, 0), (1.45, 0.42, 1.45), band, c=0.1)
    block(p, T(0, 0.12, 0), (1.55, 0.24, 1.55), band, c=0.06, skip=("y-",))
    block(p, T(0, hl - 0.3, 0), (1.5, 0.5, 1.5), band, c=0.1)
    # the head: across X, with bands near each end and caps
    hy = hl + 1.55
    block(p, T(0, hy, 0), (6.2, 3.1, 3.1), gold, c=0.3)
    for sx in (-1, 1):
        block(p, T(sx * 2.05, hy, 0), (0.55, 3.3, 3.3), band, c=0.12)
        block(p, T(sx * 3.25, hy, 0), (0.3, 2.6, 2.6), band, c=0.1)


@builds
def lampPost(pr: Prop, rng) -> None:
    """A tall lamp: a stone pedestal, a dark wooden post, an iron collar and
    a big lantern on top (sheet 1)."""
    p = pr.part
    stone_foot(p, 1.7, 1.3)
    post = L("timber", 0.55)
    box(p, (-0.3, 1.3, -0.3), (0.3, 7.7, 0.3), post, c=0.06)
    box(p, (-0.42, 1.3, -0.42), (0.42, 1.7, 0.42), L("iron", 0.8), c=0.05)
    box(p, (-0.42, 7.5, -0.42), (0.42, 7.9, 0.42), L("iron", 0.8), c=0.05)
    lantern(pr, T(0, 8.95, 0), 1.45, kind="lamp")


@builds
def hangingLamp(pr: Prop, rng) -> None:
    """A gallows lamp: a post on a stone foot, an arm out over +X with a
    brace, a lantern hung from its end (sheet 1)."""
    p = pr.part
    stone_foot(p, 1.3, 0.9)
    post = L("timber", 0.62)
    box(p, (-0.3, 0.9, -0.3), (0.3, 8.6, 0.3), post, c=0.06)
    box(p, (-0.3, 8.0, -0.3), (2.9, 8.6, 0.3), post, c=0.06)
    beam(p, (0.15, 6.6, 0), (1.55, 8.05, 0), 0.4, 0.4, post, c=0.05)
    rod(p, (2.4, 8.0, 0), (2.4, 7.15, 0), 0.05, L("iron", 0.7), seg=6)
    lantern(pr, T(2.4, 6.2, 0), 1.0)


@builds
def lantern_small(pr: Prop, rng) -> None:
    """A lantern on its own, to stand on a pillar or a wall."""
    lantern(pr, T(0, 0.86, 0), 1.0)


@builds
def hangLantern(pr: Prop, rng) -> None:
    """A lantern on a short chain, hung from a beam above (its top)."""
    p = pr.part
    lantern(pr, T(0, 0.86, 0), 0.9)
    rod(p, (0, 1.6, 0), (0, 2.6, 0), 0.045, L("iron", 0.7), seg=6)


@builds
def pillarLantern(pr: Prop, rng) -> None:
    """A stone pillar with a lantern on its cap (the south road's)."""
    p = pr.part
    stone = L("block")
    box(p, (-1.25, 0, -1.25), (1.25, 0.7, 1.25), shade(stone, 0.92), c=0.12, skip=("y-",))
    box(p, (-1.0, 0.7, -1.0), (1.0, 4.3, 1.0), stone, c=0.12)
    box(p, (-1.3, 4.3, -1.3), (1.3, 4.9, 1.3), shade(stone, 0.92), c=0.12)
    lantern(pr, T(0, 5.95, 0), 1.2)


@builds
def bannerPole(pr: Prop, rng) -> None:
    """A banner on a pole with a crossbar (sheet 1, the square's)."""
    p = pr.part
    stone_foot(p, 1.2, 0.7)
    wood = L("timber", 0.7)
    box(p, (-0.24, 0.7, -0.24), (0.24, 12.0, 0.24), wood, c=0.05)
    rod(p, (-1.9, 11.3, 0.36), (1.9, 11.3, 0.36), 0.14, wood, seg=8)
    for sx in (-1, 1):
        lathe(p, T(sx * 2.0, 11.3, 0.36) @ Rz(-90 * sx), [(0.2, 0), (0.22, 0.1), (0.12, 0.3), (0.0, 0.34)], 6,
              L("iron", 0.8))
    lathe(p, T(0, 12.0, 0), [(0.3, 0), (0.3, 0.12), (0.12, 0.42), (0.0, 0.5)], 6, L("iron", 0.8))
    banner_cloth(p, T(0, 11.15, 0.36), 3.0, 6.4)


@builds
def wallBanner(pr: Prop, rng) -> None:
    """A banner on a rod, to hang on a wall (its back at z = -0.2)."""
    p = pr.part
    wood = L("timber", 0.7)
    rod(p, (-1.65, 5.6, 0), (1.65, 5.6, 0), 0.12, wood, seg=8)
    for sx in (-1, 1):
        block(p, T(sx * 1.75, 5.6, 0), (0.24, 0.34, 0.34), L("iron", 0.8), c=0.05)
    banner_cloth(p, T(0, 5.5, 0.0), 2.6, 5.5)


@builds
def bench(pr: Prop, rng) -> None:
    """A park bench: three seat boards and two back boards on dark frames."""
    p = pr.part
    seat, frame = L("planks"), L("timber", 0.45)
    for sx in (-2.3, 2.3):
        box(p, (sx - 0.2, 0, -0.75), (sx + 0.2, 1.5, -0.4), frame, c=0.05)
        box(p, (sx - 0.2, 0, 0.45), (sx + 0.2, 1.5, 0.8), frame, c=0.05)
        box(p, (sx - 0.2, 1.3, -0.8), (sx + 0.2, 1.5, 0.85), frame, c=0.05)
        beam(p, (sx, 1.4, -0.75), (sx, 3.4, -1.05), 0.4, 0.3, frame, c=0.05)
    for z in (-0.55, 0.05, 0.65):
        box(p, (-3.1, 1.5, z - 0.27), (3.1, 1.75, z + 0.27), shade(seat, rng.uniform(0.9, 1.0)), c=0.05)
    for y in (2.35, 3.05):
        f = T(0, y, -0.92) @ Rx(-12)
        block(p, f, (6.2, 0.5, 0.22), shade(seat, rng.uniform(0.9, 1.0)), c=0.05)


# ------------------------------------------------------------------ trees, bushes, flowers, rocks


GREENS = [hexes("#4c9a2c", "#5cad34", "#70bf3e", "#88cf4c"),  # fresh
          hexes("#3a7d2c", "#478f33", "#57a23b", "#69b244"),  # deep
          hexes("#6aa52e", "#7db735", "#93c840", "#a9d853"),  # yellow-green
          hexes("#3b8a40", "#489b49", "#5aae54", "#70c060")]  # blue-green
BLOSSOMS = [hexes("#f08fc0", "#f5a8d2", "#f9c2e0", "#fde0ef"),
            hexes("#e77fb5", "#ef98c6", "#f5b3d6", "#fad0e6"),
            hexes("#f29ac2", "#f7b6d4", "#fbd0e4", "#fff0f6"),
            hexes("#ea8cc0", "#f2a2cd", "#f8bfdd", "#fcd9eb")]
PINES = [hexes("#2d6a3c", "#357a43", "#3f8a4a", "#4c9a52"),
         hexes("#28603a", "#2f6f40", "#387f47", "#45904f"),
         hexes("#336f37", "#3c7f3d", "#468e44", "#55a04e")]
WHITE_PETALS = hexes("#fffaf2", "#fff3e6", "#f8f4ff")
PINK_PETALS = hexes("#f59cc6", "#f7b4d4", "#ef86b9")

# a broadleaf's shape: trunk height and radius, the top clump's radii, how
# many clumps round it, their radius, how far out and how far below the top
GREEN_SHAPES = {
    1: dict(h=10.0, r=1.0, top=(5.0, 4.2, 5.0), n=4, side=3.6, spread=4.2, drop=1.4),  # round and full
    2: dict(h=11.4, r=0.9, top=(4.0, 5.0, 4.0), n=4, side=3.1, spread=3.0, drop=2.4),  # tall, oval
    3: dict(h=9.0, r=1.1, top=(5.4, 3.6, 5.4), n=5, side=3.5, spread=5.0, drop=0.8),  # broad and flat
    4: dict(h=7.6, r=0.75, top=(3.9, 3.5, 3.9), n=3, side=2.8, spread=2.9, drop=1.0),  # young, small
}
BLOSSOM_SHAPES = {
    1: dict(h=8.4, r=0.95, top=(4.6, 3.1, 4.6), n=5, side=3.4, spread=4.6, drop=0.8),
    2: dict(h=9.2, r=0.9, top=(4.2, 3.6, 4.2), n=4, side=3.5, spread=4.0, drop=1.2),
    3: dict(h=7.6, r=1.05, top=(5.0, 2.9, 5.0), n=6, side=3.0, spread=5.2, drop=0.5),
    4: dict(h=8.6, r=0.8, top=(3.9, 3.1, 3.9), n=4, side=3.2, spread=3.7, drop=0.9),
}
PINE_SHAPES = {
    1: dict(h=15.5, tiers=5, r0=4.5, base=3.4),
    2: dict(h=12.5, tiers=4, r0=4.0, base=3.0),
    3: dict(h=17.5, tiers=6, r0=4.9, base=3.8),
}
TREE_BEND = 3.0  # degrees a leaf clump bends in a full gust
BUSH_BEND = 1.8


def roots(p: Part, r: float, rng: np.random.Generator, bark, n: int = 5) -> None:
    """Roots flaring from a trunk's foot into the ground."""
    for k in range(n):
        a = np.radians(k * 360 / n + rng.uniform(-18, 18))
        d = np.array([np.cos(a), 0.0, np.sin(a)])
        reach = rng.uniform(1.6, 2.2)
        limb(p, [d * r * 0.3 + [0, 0.95 * r, 0], d * r * 1.25 + [0, 0.3, 0], d * r * reach + [0, -0.2, 0]],
             [r * 0.52, r * 0.32, r * 0.12], shade(bark, rng.uniform(0.82, 0.92)), seg=5)


def broadleaf(pr: Prop, rng, shape: dict, palette, size: float, ratio=(0.48, 0.6), bark=None, lean: float = 0.55,
              light=(0.6, 1.0)) -> None:
    """A tree: a bent trunk on flaring roots, a branch to each clump of
    leaves round a big one on top; every clump sways on its own."""
    p = pr.part
    bark = L("bark") if bark is None else bark
    pr.foot = np.zeros(3)
    h, r = shape["h"], shape["r"]
    tr = np.array(shape["top"]) * rng.uniform(0.92, 1.08, 3)
    top = np.array([rng.uniform(-0.5, 0.5), h + tr[1] * 0.7, rng.uniform(-0.5, 0.5)])
    stem = spine((0, 0, 0), top - [0, tr[1] * 0.45, 0], r * 0.45, rng, n=6)
    radii = np.linspace(r * 1.1, r * 0.5, len(stem))
    radii[0] = r * 1.3
    limb(p, stem, radii, bark, seg=8, shade_base=0.82)
    roots(p, r, rng, bark)

    def on_stem(y: float) -> np.ndarray:
        i = int(np.clip(np.searchsorted(stem[:, 1], y), 1, len(stem) - 1))
        t = (y - stem[i - 1, 1]) / max(stem[i, 1] - stem[i - 1, 1], 1e-6)
        return stem[i - 1] + (stem[i] - stem[i - 1]) * float(np.clip(t, 0, 1))

    clumps = [(top, tr, True)]
    n = shape["n"]
    phase = rng.uniform(0, 360)
    for k in range(n):
        a = np.radians(phase + k * 360 / n + rng.uniform(-20, 20))
        out = shape["spread"] * rng.uniform(0.85, 1.1)
        y = h + rng.uniform(-shape["drop"], 0.5)
        rad = shape["side"] * rng.uniform(0.82, 1.1) * np.array([1.0, rng.uniform(0.76, 0.9), 1.0])
        clumps.append((np.array([out * np.cos(a), y, out * np.sin(a)]), rad, False))
    for c, rad, is_top in clumps:
        pivot = c - [0, rad[1] * 0.45, 0]
        if not is_top:
            fork = on_stem(min(pivot[1] - 1.2, h * 0.92))
            limb(p, spine(fork, pivot, 0.3, rng, n=4), [r * 0.48, r * 0.36, r * 0.25, r * 0.16], bark, seg=6)
        leaves_part = pr.sway(pivot, TREE_BEND * rng.uniform(0.8, 1.2) * (1.15 if is_top else 1.0))
        clump(leaves_part, c, rad, rng, size, palette, cover=0.8, lean=lean, ratio=ratio, light=light)


@variants(4)
def treeGreen(pr: Prop, rng, v: int) -> None:
    """A broadleaf tree of leaves: round, tall, broad or young."""
    broadleaf(pr, rng, GREEN_SHAPES[v], GREENS[v - 1], 1.6)


@variants(4)
def treeBlossom(pr: Prop, rng, v: int) -> None:
    """A cherry in blossom: a spreading crown of round pink petal clusters."""
    broadleaf(pr, rng, BLOSSOM_SHAPES[v], BLOSSOMS[v - 1], 1.45, ratio=(0.7, 0.86), bark=L("bark", 0.82),
              lean=0.7, light=(0.72, 1.0))


@variants(3)
def treePine(pr: Prop, rng, v: int) -> None:
    """A pine: a straight trunk, tiers of drooping needle sprays, smaller
    toward the top; the lower and upper tiers sway apart."""
    p = pr.part
    shape = PINE_SHAPES[v]
    pal = PINES[v - 1]
    pr.foot = np.zeros(3)
    h, tiers = shape["h"], shape["tiers"]
    bark = L("bark", 0.9)
    limb(p, spine((0, 0, 0), (0, h * 0.86, 0), 0.15, rng, n=5), [0.85, 0.66, 0.5, 0.34, 0.18], bark, seg=7,
         shade_base=0.82)
    roots(p, 0.75, rng, bark, n=4)
    ys = np.linspace(shape["base"], h - 1.6, tiers)
    split = tiers // 2
    low = pr.sway((0, ys[0] - 0.6, 0), 1.6)
    high = pr.sway((0, ys[split] - 0.6, 0), 2.8)
    for i, y in enumerate(ys):
        r = shape["r0"] * (1 - i / (tiers + 0.8)) * rng.uniform(0.94, 1.06)
        part = low if i < split else high
        n = int(12 + 3.2 * r)
        needles(part, y, r, rng, pal, n, light=0.85 + 0.15 * i / tiers)
        needles(part, y + 0.5, r * 0.8, rng, pal, n - 3, droop=0.5, light=0.95 + 0.1 * i / tiers)
    # the leader: a tuft of short sprays standing up round the top
    a = np.radians(np.arange(8) * 45 + rng.uniform(-15, 15, 8))
    out = np.stack([np.cos(a), np.full(8, 1.6), np.sin(a)], 1)
    foliage.leaves(high, np.tile([0, h - 1.5, 0], (8, 1)), foliage.unit(out),
                   np.stack([np.cos(a), np.zeros(8), np.sin(a)], 1), rng.uniform(1.2, 1.6, 8), np.full(8, 0.5),
                   pal[1] * 0.7, pal[3], fold=0.35, droop=0.04)


BUSH_SHAPES = {
    1: [((0.0, 1.6, 0.0), (1.9, 1.5, 1.9)), ((1.15, 1.15, 0.6), (1.4, 1.15, 1.4)), ((-1.05, 1.1, -0.5), (1.4, 1.1, 1.4))],
    2: [((0.0, 1.2, 0.0), (2.2, 1.1, 1.8)), ((1.5, 1.0, 0.5), (1.3, 0.95, 1.3)), ((-1.5, 0.95, -0.3), (1.3, 0.9, 1.3)),
        ((0.2, 1.0, -1.2), (1.2, 0.9, 1.1))],
    3: [((0.0, 1.4, 0.0), (1.6, 1.4, 1.6)), ((0.2, 2.6, 0.1), (1.3, 1.15, 1.3)), ((0.9, 1.1, -0.7), (1.1, 1.0, 1.1))],
}


def shrub(pr: Prop, rng, v: int, palette, flowers=None) -> None:
    """A bush of a few leaf clumps; the whole bush sways about its foot."""
    pr.bend = BUSH_BEND * rng.uniform(0.85, 1.15)
    for c, r in BUSH_SHAPES[v]:
        c = np.array(c) + rng.uniform(-0.15, 0.15, 3) * [1, 0.5, 1]
        clump(pr.part, c, np.array(r) * rng.uniform(0.92, 1.08), rng, 0.85, palette, cover=0.85, flowers=flowers)


@variants(3)
def bush(pr: Prop, rng, v: int) -> None:
    shrub(pr, rng, v, GREENS[(v + 1) % 4])


@variants(3)
def flowerBush(pr: Prop, rng, v: int) -> None:
    """A bush in white flower."""
    shrub(pr, rng, v, GREENS[v % 4], flowers=(14, WHITE_PETALS, HEART, 0.3))


@variants(3)
def pinkBush(pr: Prop, rng, v: int) -> None:
    """A bush in pink flower."""
    shrub(pr, rng, v, GREENS[(v + 2) % 4], flowers=(14, PINK_PETALS, HEART, 0.3))


HEDGE_BOX = ((-3.54, 0.0, -1.58), (3.54, 2.81, 1.58))  # every hedge's collider, whatever its leaves


def clipped(p: Part, centre, size, rng, palette, leaf: float, flowers=None) -> None:
    """A clipped hedge: a rounded dark core under small leaves lying close
    to its sides and top."""
    centre, size = np.asarray(centre, float), np.asarray(size, float)
    dark = palette[0]
    rounded_box(p, centre - [0, 0.05, 0], size * 0.94, dark * 0.4, dark * 0.62, c=min(0.45, float(size.min()) * 0.2))
    area = 2 * size[1] * (size[0] + size[2]) + size[0] * size[2]
    n = int(0.85 * area / (0.56 * leaf * leaf * 0.56))
    pos, nrm = on_box(centre, size, n, rng, round_=min(0.5, float(size.min()) * 0.25))
    leaf_dress(p, pos, nrm, centre, size[1], rng, leaf, palette, lean=0.2, spread=0.9, depth=(0.9, 0.99),
               light=(0.66, 1.0))
    if flowers:
        count, petals, heart, r = flowers
        fpos, fnrm = on_box(centre + [0, 0.04, 0], size * 1.01, count, rng, round_=0.4)
        petals = np.asarray(petals, float)
        stars(p, fpos, fnrm, r, petals[rng.integers(len(petals), size=count)], heart)


@variants(3)
def hedge(pr: Prop, rng, v: int) -> None:
    """A clipped hedge, about 7 long (the lawns' edges)."""
    pr.box = HEDGE_BOX
    pal = GREENS[[1, 0, 3][v - 1]]
    clipped(pr.part, (0, 1.25, 0), (6.4, 2.4, 2.4), rng, pal, 0.72,
            flowers=(10, WHITE_PETALS, HEART, 0.22) if v == 3 else None)
    if v == 2:  # grown out a little on top
        for x in (-1.8, 1.4):
            clump(pr.part, (x, 2.55, rng.uniform(-0.3, 0.3)), (1.3, 0.5, 1.1), rng, 0.7, pal, cover=0.85, lean=0.4)


@builds
def grassTuft(pr: Prop, rng) -> None:
    """A tuft of blades (sheet 1)."""
    p = pr.part
    for k in range(7):
        a = k * 51 + rng.uniform(-15, 15)
        h = rng.uniform(0.7, 1.2)
        lean = rng.uniform(8, 24)
        f = Ry(a) @ T(rng.uniform(-0.15, 0.15), 0, rng.uniform(0.05, 0.2)) @ Rx(lean)
        slab(p, f, [(-0.1, 0), (0.1, 0), (0.0, h)], 0.04, shade(LEAF_TINT, rng.uniform(0.8, 1.0)), c=0.0)


@builds
def flowers(pr: Prop, rng) -> None:
    """A few little flowers on stalks (sheet 2)."""
    p = pr.part
    for k in range(5):
        x, z = rng.uniform(-0.6, 0.6), rng.uniform(-0.5, 0.5)
        h = rng.uniform(0.6, 1.0)
        rod(p, (x, 0, z), (x, h, z), 0.04, shade(LEAF_TINT, 0.8), seg=4)
        col = PETAL if k % 2 else PETAL_PINK
        lathe(p, T(x, h, z), [(0.0, -0.02), (0.28, 0.02), (0.1, 0.06)], 5, col, phase=rng.uniform(0, 1))
        block(p, T(x, h + 0.07, z), (0.12, 0.08, 0.12), HEART, c=0.02)


@builds
def rock(pr: Prop, rng) -> None:
    """A rounded boulder of the sheet's lavender stone, a smaller one by it."""
    p = pr.part
    stone = ROCK
    block(p, T(0, 0.95, 0) @ Ry(20), (2.6, 1.9, 2.2), stone, c=0.45)
    block(p, T(-0.4, 1.7, 0.2) @ Ry(-10) @ Rz(8), (1.6, 1.0, 1.4), shade(stone, 0.95), c=0.3)
    block(p, T(1.6, 0.45, 0.7) @ Ry(40), (1.2, 0.9, 1.0), shade(stone, 0.9), c=0.25)


@builds
def planter(pr: Prop, rng) -> None:
    """A wooden flower box (sheet 2): planks between corner posts, soil,
    white and pink flower clumps."""
    p = pr.part
    w, h, d = 6.0, 1.3, 1.8
    box(p, (-w / 2 + 0.2, 0, -d / 2 + 0.1), (w / 2 - 0.2, h - 0.1, d / 2 - 0.1), L("planks"), c=0.05, skip=("y-",),
        top=L("soil"))
    for sx in (-1, 1):
        for sz in (-1, 1):
            box(p, (sx * w / 2 - 0.25, 0, sz * d / 2 - 0.25), (sx * w / 2 + 0.25, h + 0.1, sz * d / 2 + 0.25),
                L("timber", 0.8), c=0.05, skip=("y-",))
    box(p, (-w / 2, h - 0.15, -d / 2), (w / 2, h, d / 2), L("timber", 0.8), c=0.04, skip=("y-",))
    for k in range(4):
        x = -w / 2 + 0.95 + k * (w - 1.9) / 3
        clump(p, (x, h + 0.42, rng.uniform(-0.1, 0.1)), (0.78, 0.55, 0.62), rng, 0.42, GREENS[k % 4], cover=0.9,
              flowers=(7, WHITE_PETALS if k % 2 == 0 else PINK_PETALS, HEART, 0.17))


# ------------------------------------------------------------------ the stalls: forge, anvil, plank, hammer


@builds
def forge(pr: Prop, rng) -> None:
    """The sheet's forge: a stone body on a plinth, an arch of bricks round
    its mouth, coals glowing inside, a chimney on top."""
    p = pr.part
    stone, brick = L("wall"), L("brick")
    W, D, H = 6.2, 4.2, 4.6
    box(p, (-W / 2 - 0.3, 0, -D / 2 - 0.3), (W / 2 + 0.3, 0.7, D / 2 + 0.3), shade(stone, 0.9), c=0.1, skip=("y-",))
    y0 = 0.7
    span, ring, spring = 2.8, 0.55, y0 + 1.1
    r0 = span / 2
    # the body round the mouth: piers, the wall over the arch, the back
    box(p, (-W / 2, y0, -D / 2), (-r0, y0 + H, D / 2), stone, c=0.12)
    box(p, (r0, y0, -D / 2), (W / 2, y0 + H, D / 2), stone, c=0.12)
    box(p, (-r0, y0, -D / 2), (r0, y0 + H, -D / 2 + 1.0), stone, c=0.0, skip=("x-", "x+", "y-"))
    top = y0 + H
    box(p, (-r0, spring + r0 + ring * 0.5, -D / 2 + 1.0), (r0, top, D / 2), stone, c=0.0, skip=("x-", "x+", "y-"))
    n = 8
    for k in range(n):
        for s in (-1, 1):
            a0, a1 = np.pi / 2 * k / n, np.pi / 2 * (k + 1) / n
            q0 = (s * r0 * np.cos(a0), spring + r0 * np.sin(a0))
            q1 = (s * r0 * np.cos(a1), spring + r0 * np.sin(a1))
            yt = spring + r0 + ring * 0.5
            # from the back wall of the mouth to the front
            kit.prism(p, T(0, 0, (D / 2 + (-D / 2 + 1.0)) / 2), [q0, q1, (q1[0], yt), (q0[0], yt)], D - 1.0, stone,
                      c=0.0)
    # the brick arch round the mouth, standing proud, bricks either side down to the hearth
    m = T(0, 0, D / 2 + 0.05)
    for k in range(9):
        a0 = np.pi * k / 9 + 0.015
        a1 = np.pi * (k + 1) / 9 - 0.015
        r1 = r0 + ring
        pts = [(r0 * np.cos(a0), spring + r0 * np.sin(a0)), (r1 * np.cos(a0), spring + r1 * np.sin(a0)),
               (r1 * np.cos(a1), spring + r1 * np.sin(a1)), (r0 * np.cos(a1), spring + r0 * np.sin(a1))]
        slab(p, m, pts, 0.5, shade(brick, rng.uniform(0.9, 1.0)), c=0.05)
    for s in (-1, 1):
        for j in range(2):
            ya = y0 + 0.05 + j * 0.53
            box(p, (s * r0 - (0.0 if s > 0 else ring), ya, D / 2 - 0.2), (s * r0 + (ring if s > 0 else 0.0), ya + 0.5,
                                                                      D / 2 + 0.3),
                shade(brick, rng.uniform(0.9, 1.0)), c=0.05)
    # the hearth: dark inside, a bed of coals
    box(p, (-r0, y0, -D / 2 + 1.0), (r0, y0 + 0.3, D / 2), L("coal", 0.8), c=0.0, skip=("y-", "x-", "x+"))
    for k in range(9):
        lump(p, T(rng.uniform(-1.0, 1.0), y0 + 0.4, rng.uniform(-0.2, 1.4)), rng.uniform(0.35, 0.55), L("coal"), rng)
    pr.glow("forge", (0, y0 + 0.85, 0.8), 0.8)
    # the chimney, stepped in, with a cap
    box(p, (-1.4, top, -D / 2 + 0.2), (1.4, top + 0.5, D / 2 - 1.0), shade(stone, 0.92), c=0.1)
    box(p, (-1.0, top + 0.5, -D / 2 + 0.5), (1.0, top + 3.0, D / 2 - 1.3), stone, c=0.1)
    box(p, (-1.25, top + 3.0, -D / 2 + 0.3), (1.25, top + 3.45, D / 2 - 1.1), shade(stone, 0.9), c=0.1)


@builds
def anvil(pr: Prop, rng) -> None:
    """An anvil on a stump (sheet 2): bark round end grain, the iron anvil
    with its horn toward +X."""
    p = pr.part
    turn = rng.uniform(0, 40)
    lathe(p, Ry(turn), [(1.05, 0), (0.95, 0.25), (0.9, 1.6)], 9, L("bark"), cap_bottom=False, cap_top=False)
    cap(p, T(0, 1.6, 0) @ Ry(turn), 0.9, 9, L("endgrain"))
    m = T(0, 1.6, 0)
    s = 1.05
    iron, face = L("iron"), L("metal")
    block(p, m @ T(0, 0.12 * s, 0), (1.5 * s, 0.24 * s, 1.0 * s), shade(iron, 0.8), c=0.05 * s, skip=("y-",))
    slab(p, m, [(-0.62 * s, 0.22 * s), (0.62 * s, 0.22 * s), (0.36 * s, 0.62 * s), (-0.36 * s, 0.62 * s)], 0.72 * s,
         iron, c=0.04 * s)
    slab(p, m, [(-0.36 * s, 0.6 * s), (0.36 * s, 0.6 * s), (0.62 * s, 0.82 * s), (-0.7 * s, 0.82 * s)], 0.62 * s,
         iron, c=0.04 * s)
    block(p, m @ T(-0.1 * s, 0.98 * s, 0), (1.8 * s, 0.34 * s, 0.82 * s), iron, c=0.06 * s, top=face)
    block(p, m @ T(-1.14 * s, 1.03 * s, 0), (0.34 * s, 0.24 * s, 0.6 * s), iron, c=0.04 * s)
    lathe(p, m @ T(0.8 * s, 0.98 * s, 0) @ Rz(-90),
          [(0.3 * s, 0.0), (0.24 * s, 0.36 * s), (0.15 * s, 0.72 * s), (0.04 * s, 1.08 * s)], 8, iron,
          cap_bottom=True, cap_top=False, phase=np.pi / 8)


@builds
def plankPile(pr: Prop, rng) -> None:
    """The stepped plank platform with its nail (sheet 2): three layers of
    planks, each smaller, a nail in the middle of the top."""
    p = pr.part
    deck = L("deck")
    y = 0.0
    for w, d, h in ((8.0, 5.6, 0.62), (6.4, 4.4, 0.62), (4.8, 3.2, 0.62)):
        n = max(3, int(round(d / 0.8)))
        pw = d / n
        for k in range(n):
            z0 = -d / 2 + k * pw
            box(p, (-w / 2, y, z0 + 0.02), (w / 2, y + h, z0 + pw - 0.02), shade(deck, rng.uniform(0.88, 1.0)),
                c=0.06, skip=("y-",))
        y += h
    iron = L("iron", 0.85)
    lathe(p, T(0, y, 0), [(0.2, 0), (0.2, 1.3), (0.48, 1.3), (0.48, 1.55)], 8, iron, cap_bottom=False)


@builds
def bigHammer(pr: Prop, rng) -> None:
    """The big wooden mallet (sheet 1), lying along X with its head at -X:
    a block head of yellow wood with iron bands, a long handle with grip
    bands."""
    p = pr.part
    wood, iron = L("planks"), L("iron", 0.6)
    handle = L("timber")
    beam(p, (-2.6, 1.1, 0), (6.0, 1.1, 0), 0.62, 0.62, handle, c=0.08)
    for x in (4.4, 5.0, 5.6):
        box(p, (x - 0.15, 0.73, -0.37), (x + 0.15, 1.47, 0.37), iron, c=0.04)
    box(p, (5.95, 0.78, -0.33), (6.25, 1.42, 0.33), iron, c=0.05)
    block(p, T(-3.4, 1.1, 0), (2.4, 3.8, 2.4), wood, c=0.2)
    for y in (-1.3, 1.3):
        block(p, T(-3.4, 1.1 + y, 0), (2.54, 0.36, 2.54), iron, c=0.06)


# ------------------------------------------------------------------ crates, barrels and the rest


def crate_box(p: Part, m: np.ndarray, w: float, h: float, d: float, rng: np.random.Generator,
              lid: bool = True) -> None:
    """The sheets' crate: board panels in a frame of battens, an X across
    the front and sides; open (no lid) if not `lid`."""
    t = min(0.26, 0.12 * min(w, h, d))
    frame, panel = L("timber", 0.9), L("boards", 0.92)
    o = 0.05
    block(p, m @ T(0, h / 2, 0), (w - 2 * o, h - 2 * o, d - 2 * o), panel, c=0.02, skip=("y-",) if lid else ("y-", "y+"))
    if not lid:
        block(p, m @ T(0, h * 0.8, 0), (w - 2 * t, 0.05, d - 2 * t), panel, c=0.0)
    for sx in (-1, 1):
        for sz in (-1, 1):
            block(p, m @ T(sx * (w / 2 - t / 2), h / 2, sz * (d / 2 - t / 2)), (t, h, t), frame, c=0.05, skip=("y-",))
    for y in (t / 2, h - t / 2):
        for sz in (-1, 1):
            block(p, m @ T(0, y, sz * (d / 2 - t / 2)), (w - 2 * t, t, t), frame, c=0.05)
        for sx in (-1, 1):
            block(p, m @ T(sx * (w / 2 - t / 2), y, 0), (t, t, d - 2 * t), frame, c=0.05)

    def cross(f: np.ndarray, fw: float):
        iw, ih = fw - 2 * t, h - 2 * t
        if iw < 0.4 or ih < 0.4:
            return
        ln = float(np.hypot(iw, ih))
        ang = np.degrees(np.arctan2(ih, iw))
        for sgn in (-1, 1):
            block(p, f @ T(0, h / 2, 0.2 * t - 0.01) @ Rz(sgn * ang), (ln - t * 0.6, t * 0.8, t * 0.6), frame,
                  c=0.04)

    cross(m @ T(0, 0, d / 2 - t / 2), w)
    cross(m @ T(w / 2 - t / 2, 0, 0) @ Ry(90), d)


@builds
def crate(pr: Prop, rng) -> None:
    crate_box(pr.part, np.eye(4), 2.6, 2.6, 2.6, rng)


@builds
def crateSmall(pr: Prop, rng) -> None:
    crate_box(pr.part, np.eye(4), 1.8, 1.6, 1.6, rng)


@builds
def coalCrate(pr: Prop, rng) -> None:
    """An open crate heaped with coal (sheet 2)."""
    p = pr.part
    crate_box(p, np.eye(4), 2.4, 1.5, 1.8, rng, lid=False)
    for _ in range(10):
        lump(p, T(rng.uniform(-0.8, 0.8), 1.35, rng.uniform(-0.5, 0.5)), rng.uniform(0.35, 0.5), L("coal"), rng)


def barrel_body(p: Part, m: np.ndarray, h: float, dia: float, rng: np.random.Generator, lid: bool = True) -> None:
    r = dia / 2
    ys = np.linspace(0, h, 7)
    prof = [(r * (0.84 + 0.16 * np.sin(np.pi * y / h)), y) for y in ys]
    phase = rng.uniform(0, np.pi)
    lathe(p, m, prof, 12, L("timber"), cap_bottom=False, cap_top=False, phase=phase, stave_jitter=0.08, rng=rng)
    rt = prof[-1][0]
    lathe(p, m, [(rt * 0.9, h), (rt * 0.9, h - 0.15)], 12, L("timber", 0.7), cap_bottom=False, cap_top=False,
          phase=phase)
    if lid:
        cap(p, m @ T(0, h - 0.15, 0), rt * 0.9, 12, L("endgrain", 0.9), phase=phase)
    for yc in (0.13 * h, 0.32 * h, 0.68 * h, 0.87 * h):
        rr = r * (0.84 + 0.16 * np.sin(np.pi * yc / h)) + 0.04
        lathe(p, m, [(rr, yc - 0.1), (rr + 0.03, yc), (rr, yc + 0.1)], 12, L("iron", 0.85), phase=phase,
              cap_bottom=False, cap_top=False)


@builds
def barrel(pr: Prop, rng) -> None:
    barrel_body(pr.part, np.eye(4), 3.4, 2.6, rng)


@builds
def coalBucket(pr: Prop, rng) -> None:
    """A wooden bucket heaped with coal (sheet 1)."""
    p = pr.part
    barrel_body(p, np.eye(4), 1.8, 2.0, rng, lid=False)
    cap(p, T(0, 1.4, 0), 0.9, 12, L("coal", 0.7))
    for _ in range(9):
        lump(p, T(rng.uniform(-0.5, 0.5), 1.6, rng.uniform(-0.5, 0.5)), rng.uniform(0.35, 0.45), L("coal"), rng)


@builds
def bucket(pr: Prop, rng) -> None:
    p = pr.part
    lathe(p, np.eye(4), [(0.5, 0), (0.62, 1.1)], 10, L("timber"), cap_top=False, stave_jitter=0.08, rng=rng)
    lathe(p, np.eye(4), [(0.58, 1.08), (0.58, 0.2)], 10, L("timber", 0.6), cap_bottom=False, cap_top=True)
    for y in (0.2, 0.9):
        r = 0.5 + 0.12 * y / 1.1 + 0.03
        lathe(p, np.eye(4), [(r, y - 0.06), (r, y + 0.06)], 10, L("iron", 0.85), cap_bottom=False, cap_top=False)


@builds
def sack(pr: Prop, rng) -> None:
    p = pr.part
    h = 2.0
    r = h * 0.4
    lathe(p, Ry(rng.uniform(0, 90)),
          [(r * 0.8, 0), (r, h * 0.2), (r * 1.04, h * 0.55), (r * 0.62, h * 0.82), (r * 0.26, h * 0.9),
           (r * 0.4, h)], 8, [L("sack"), L("sack"), L("sack"), L("sack"), L("sack", 0.9)],
          stave_jitter=0.05, rng=rng)
    lathe(p, T(0, h * 0.86, 0), [(r * 0.3, 0), (r * 0.3, 0.12)], 8, ROPE, cap_bottom=False, cap_top=False)


@builds
def chest(pr: Prop, rng) -> None:
    """A treasure chest (sheet 2): plank body and lid, iron bands, a lock."""
    p = pr.part
    w, h, d = 3.0, 1.5, 1.9
    wood, iron = L("planks"), L("iron", 0.8)
    box(p, (-w / 2, 0, -d / 2), (w / 2, h, d / 2), wood, c=0.06, skip=("y-",))
    box(p, (-w / 2 - 0.05, h, -d / 2 - 0.05), (w / 2 + 0.05, h + 0.8, d / 2 + 0.05), shade(wood, 0.92), c=0.12)
    for x in (-w / 2 + 0.3, w / 2 - 0.3):
        box(p, (x - 0.14, 0, -d / 2 - 0.08), (x + 0.14, h + 0.86, d / 2 + 0.08), iron, c=0.04, skip=("y-",))
    box(p, (-0.32, h - 0.5, d / 2), (0.32, h + 0.25, d / 2 + 0.12), L("gold"), c=0.04)
    box(p, (-0.07, h - 0.3, d / 2 + 0.12), (0.07, h - 0.05, d / 2 + 0.15), L("coal"), c=0.0)


@builds
def toolRack(pr: Prop, rng) -> None:
    """A rack of tools (sheet 2): two posts and rails, hammers, a shovel
    and tongs hanging from pegs."""
    p = pr.part
    wood = L("timber", 0.85)
    w, h = 5.0, 4.6
    for sx in (-1, 1):
        x = sx * (w / 2 - 0.2)
        box(p, (x - 0.22, 0, -0.22), (x + 0.22, h, 0.22), wood, c=0.05)
        box(p, (x - 0.3, 0, -0.75), (x + 0.3, 0.3, 0.75), shade(wood, 0.85), c=0.05, skip=("y-",))
    for y in (1.0, h - 0.45):
        box(p, (-w / 2, y - 0.2, -0.2), (w / 2, y + 0.2, 0.2), wood, c=0.05)
    iron, steel = L("iron", 0.7), L("tread")
    xs = np.linspace(-1.6, 1.6, 5)
    for k, x in enumerate(xs):
        top = h - 0.65
        rod(p, (x, top + 0.2, 0.2), (x, top + 0.2, 0.45), 0.05, iron, seg=5)
        if k in (0, 3):  # hammers, head up
            block(p, T(x, top - 0.1, 0.35), (0.75, 0.38, 0.38), steel, c=0.05)
            beam(p, (x, top - 0.25, 0.35), (x, top - 2.1, 0.35), 0.16, 0.16, L("timber"), c=0.02, up=(0, 0, 1))
        elif k == 1:  # a shovel, blade down
            beam(p, (x, top + 0.1, 0.35), (x, top - 1.9, 0.35), 0.14, 0.14, L("timber"), c=0.02, up=(0, 0, 1))
            slab(p, T(x, top - 2.0, 0.35), [(-0.35, 0), (0.35, 0), (0.3, -0.75), (0.0, -0.95), (-0.3, -0.75)], 0.06,
                 steel, c=0.01)
        elif k == 2:  # tongs: two thin bars crossing
            for s in (-1, 1):
                beam(p, (x - s * 0.18, top + 0.05, 0.35), (x + s * 0.12, top - 1.8, 0.35), 0.07, 0.07, iron, c=0.0,
                     up=(0, 0, 1))
        else:  # a chisel
            beam(p, (x, top, 0.35), (x, top - 1.3, 0.35), 0.12, 0.12, steel, c=0.01, up=(0, 0, 1))
            box(p, (x - 0.1, top - 0.1, 0.25), (x + 0.1, top + 0.3, 0.45), L("timber"), c=0.02)


@builds
def workbench(pr: Prop, rng) -> None:
    """The workbench (sheet 1): a plank top on legs with a shelf, a back
    board with tools hanging, a small box under it."""
    p = pr.part
    w, d, top = 6.4, 2.2, 2.6
    wood, dark = L("planks"), L("timber", 0.8)
    box(p, (-w / 2, top - 0.35, -d / 2), (w / 2, top, d / 2), wood, c=0.06)
    for sx in (-1, 1):
        for sz in (-1, 1):
            box(p, (sx * (w / 2 - 0.3) - 0.2, 0, sz * (d / 2 - 0.25) - 0.2),
                (sx * (w / 2 - 0.3) + 0.2, top - 0.35, sz * (d / 2 - 0.25) + 0.2), dark, c=0.05, skip=("y-",))
    box(p, (-w / 2 + 0.3, 0.7, -d / 2 + 0.1), (w / 2 - 0.3, 0.95, d / 2 - 0.1), shade(wood, 0.85), c=0.04)
    # the back board on two posts
    for sx in (-1, 1):
        box(p, (sx * (w / 2 - 0.3) - 0.2, top, -d / 2 + 0.05), (sx * (w / 2 - 0.3) + 0.2, top + 2.6, -d / 2 + 0.45),
            dark, c=0.05)
    box(p, (-w / 2 + 0.5, top + 0.4, -d / 2 + 0.1), (w / 2 - 0.5, top + 2.3, -d / 2 + 0.35), L("boards", 0.9), c=0.04)
    box(p, (-w / 2, top + 2.5, -d / 2), (w / 2, top + 2.8, -d / 2 + 0.5), dark, c=0.05)
    steel, iron = L("tread"), L("iron", 0.7)
    z = -d / 2 + 0.45
    # pliers, two hammers, a file
    for s in (-1, 1):
        beam(p, (-1.9 + s * 0.25, top + 0.7, z), (-1.9 - s * 0.15, top + 2.0, z), 0.09, 0.09, iron, c=0.0,
             up=(0, 0, 1))
    for x in (-0.6, 0.4):
        beam(p, (x, top + 0.6, z), (x, top + 1.8, z), 0.14, 0.14, L("timber"), c=0.02, up=(0, 0, 1))
        block(p, T(x, top + 1.95, z), (0.6, 0.3, 0.3), steel, c=0.04)
    beam(p, (1.5, top + 0.7, z), (1.5, top + 1.9, z), 0.12, 0.12, steel, c=0.0, up=(0, 0, 1))
    # on the top: a small box and a jar
    box(p, (1.6, top, -0.4), (2.6, top + 0.6, 0.4), L("boards", 0.85), c=0.05, skip=("y-",))
    lathe(p, T(-2.3, top, 0.2), [(0.2, 0), (0.25, 0.1), (0.25, 0.5), (0.14, 0.62), (0.14, 0.72)], 8,
          JARS[0], cap_bottom=False)
    # a crate under it
    crate_box(p, T(1.2, 0.95, 0), 1.4, 1.2, 1.4, rng)


@builds
def shelf(pr: Prop, rng) -> None:
    """A standing shelf (sheet 1): ingots on top, boxes and jars below."""
    p = pr.part
    w, d, h = 4.2, 1.3, 4.6
    wood, dark = L("planks"), L("timber", 0.8)
    for sx in (-1, 1):
        for sz in (-1, 1):
            box(p, (sx * (w / 2 - 0.2) - 0.17, 0, sz * (d / 2 - 0.17) - 0.17),
                (sx * (w / 2 - 0.2) + 0.17, h, sz * (d / 2 - 0.17) + 0.17), dark, c=0.04, skip=("y-",))
    for y in (0.3, 1.8, 3.3):
        box(p, (-w / 2 + 0.37, y, -d / 2 + 0.05), (w / 2 - 0.37, y + 0.2, d / 2 - 0.05), wood, c=0.04)
    box(p, (-w / 2 + 0.37, 0.3, -d / 2 + 0.02), (w / 2 - 0.37, h - 0.2, -d / 2 + 0.12), L("boards", 0.8), c=0.0)
    # ingots on the top shelf, jars and a box on the middle one, a box below
    for row, (n, y) in enumerate(((3, 3.5), (2, 3.72))):
        for k in range(n):
            x = (k - (n - 1) / 2) * 0.62 + 0.6
            slab(p, T(x, y, 0.1) @ Ry(90), [(-0.45, 0), (0.45, 0), (0.36, 0.22), (-0.36, 0.22)], 0.4,
                 L("tread"), c=0.03)
    for k, x in enumerate((-1.3, -0.8, 0.9, 1.35)):
        hh = rng.uniform(0.6, 0.9)
        lathe(p, T(x, 2.0, 0.1), [(0.18, 0), (0.22, 0.1), (0.22, hh * 0.65), (0.1, hh * 0.85), (0.1, hh)], 8,
              JARS[k % len(JARS)], cap_bottom=False)
    box(p, (-0.4, 2.0, -0.35), (0.4, 2.6, 0.35), L("boards", 0.85), c=0.05, skip=("y-",))
    box(p, (-1.4, 0.5, -0.4), (-0.2, 1.2, 0.4), L("boards", 0.85), c=0.05, skip=("y-",))
    box(p, (0.3, 0.5, -0.4), (1.4, 1.0, 0.4), L("boards", 0.85), c=0.05, skip=("y-",))


@builds
def logRack(pr: Prop, rng) -> None:
    """A rack of logs (sheet 1): X-braced ends, logs stacked three, two, one."""
    p = pr.part
    w, d = 4.0, 1.8
    frame = L("timber", 0.8)
    for sx in (-1, 1):
        x = sx * w / 2
        for sz in (-1, 1):
            box(p, (x - 0.2, 0, sz * d / 2 - 0.2), (x + 0.2, 2.6, sz * d / 2 + 0.2), frame, c=0.05, skip=("y-",))
        box(p, (x - 0.2, 0.2, -d / 2), (x + 0.2, 0.5, d / 2), frame, c=0.04)
        ln = float(np.hypot(d, 2.0))
        ang = np.degrees(np.arctan2(2.0, d))
        for s in (-1, 1):
            block(p, T(x, 1.4, 0) @ Ry(90) @ Rz(s * ang), (ln, 0.22, 0.2), frame, c=0.03)
    for row, (n, y) in enumerate(((3, 0.95), (2, 1.75), (1, 2.5))):
        for k in range(n):
            z = (k - (n - 1) / 2) * 0.82
            f = T(0, y, z) @ Rz(-90)
            r = rng.uniform(0.38, 0.44)
            lathe(p, f, [(r, -w / 2 + 0.25), (r, w / 2 - 0.25)], 8, L("bark", 0.95), cap_bottom=False, cap_top=False)
            for e in (-1, 1):
                cap(p, f @ T(0, e * (w / 2 - 0.25), 0) @ (np.eye(4) if e > 0 else Rx(180)), r, 8, L("endgrain"))


@builds
def bellows(pr: Prop, rng) -> None:
    """Bellows on a stand (sheets 1 and 2): two boards with leather between,
    an iron nozzle toward +X."""
    p = pr.part
    frame = L("timber", 0.8)
    for sz in (-1, 1):
        box(p, (-1.6, 0, sz * 0.7 - 0.18), (1.6, 0.35, sz * 0.7 + 0.18), frame, c=0.04, skip=("y-",))
        for sx in (-1, 1):
            box(p, (sx * 1.2 - 0.17, 0.35, sz * 0.7 - 0.17), (sx * 1.2 + 0.17, 1.2, sz * 0.7 + 0.17), frame, c=0.04)
    leaf = [(-1.5, -0.8), (0.9, -0.5), (1.4, 0.0), (0.9, 0.5), (-1.5, 0.8)]
    for y, col in ((1.25, L("planks")), (1.95, L("planks", 0.92))):
        slab(p, T(0, y, 0) @ Rx(-90), leaf, 0.16, col, c=0.04)
    slab(p, T(0, 1.6, 0) @ Rx(-90), [(x * 0.92, z * 0.9) for x, z in leaf], 0.55, LEATHER, c=0.05)
    lathe(p, T(1.4, 1.6, 0) @ Rz(-90), [(0.24, 0), (0.18, 0.5), (0.1, 1.0), (0.12, 1.1)], 8, L("iron", 0.8))
    beam(p, (-1.5, 2.05, 0), (-2.3, 2.3, 0), 0.2, 0.2, frame, c=0.03)


@builds
def coalPile(pr: Prop, rng) -> None:
    p = pr.part
    for _ in range(14):
        x, z = rng.uniform(-0.9, 0.9), rng.uniform(-0.7, 0.7)
        y = max(0.0, 0.6 - 0.45 * (x * x + z * z))
        lump(p, T(x, y + 0.2, z), rng.uniform(0.4, 0.6), L("coal"), rng)


@builds
def embers(pr: Prop, rng) -> None:
    """A heap of coals around a glowing core (sheet 1)."""
    p = pr.part
    for k in range(12):
        a = k * 30 + rng.uniform(-10, 10)
        r = rng.uniform(0.55, 0.85)
        x, z = r * np.cos(np.radians(a)), r * np.sin(np.radians(a))
        lump(p, T(x, 0.25 + rng.uniform(0, 0.15), z), rng.uniform(0.4, 0.55), L("coal", 0.85), rng)
    pr.glow("embers", (0, 0.45, 0), 0.45)


def ore(p: Part, m: np.ndarray, col, rng: np.random.Generator, n: int = 7) -> None:
    """A heap of faceted lumps, the biggest in the middle."""
    for k in range(n):
        a = rng.uniform(0, 2 * np.pi)
        d = 0.0 if k == 0 else rng.uniform(0.3, 0.55)
        x, z = d * np.cos(a), d * np.sin(a) * 0.8
        s = 0.75 if k == 0 else rng.uniform(0.42, 0.55)
        lump(p, m @ T(x, s * 0.4 + (0.12 if k == 0 else 0.0), z), s, col, rng, c=0.12)


@builds
def oreGold(pr: Prop, rng) -> None:
    ore(pr.part, np.eye(4), L("gold"), rng)


@builds
def oreGems(pr: Prop, rng) -> None:
    """Three little heaps: ruby, sapphire, amethyst (sheet 2)."""
    for k, name in enumerate(("ruby", "sapphire", "amethyst")):
        ore(pr.part, T((k - 1) * 1.5, 0, 0), GEMS[name], rng, n=5)


@builds
def oreStone(pr: Prop, rng) -> None:
    """Stone and silver ore (sheet 2)."""
    ore(pr.part, T(-0.8, 0, 0), L("block", 0.85), rng, n=6)
    ore(pr.part, T(0.8, 0, 0), GEMS["silver"], rng, n=5)


# ------------------------------------------------------------------ signs


@builds
def signBoard(pr: Prop, rng) -> None:
    """The dark name board on a stall's roof: a dark board in a wooden frame
    on two short legs, its face (SIGN_FACE) toward +Z."""
    p = pr.part
    frame, board = L("timber", 0.8), L("timber", 0.3)
    w, h = SIGN_FACE["size"][0] + 0.8, SIGN_FACE["size"][1] + 0.8
    y0 = SIGN_FACE["centre"][1] - h / 2
    box(p, (-w / 2 + 0.3, y0 + 0.3, -0.15), (w / 2 - 0.3, y0 + h - 0.3, 0.15), board, c=0.04)
    box(p, (-w / 2, y0, -0.25), (w / 2, y0 + 0.35, 0.25), frame, c=0.06)
    box(p, (-w / 2, y0 + h - 0.35, -0.25), (w / 2, y0 + h, 0.25), frame, c=0.06)
    box(p, (-w / 2, y0 + 0.35, -0.25), (-w / 2 + 0.35, y0 + h - 0.35, 0.25), frame, c=0.06)
    box(p, (w / 2 - 0.35, y0 + 0.35, -0.25), (w / 2, y0 + h - 0.35, 0.25), frame, c=0.06)
    for sx in (-1, 1):
        box(p, (sx * (w / 2 - 1.2) - 0.25, 0, -0.25), (sx * (w / 2 - 1.2) + 0.25, y0, 0.25), frame, c=0.05,
            skip=("y-",))


@builds
def signpost(pr: Prop, rng) -> None:
    """A signpost (sheet 2): a post with two arrow boards pointing apart."""
    p = pr.part
    post = L("timber", 0.75)
    box(p, (-0.25, 0, -0.25), (0.25, 5.6, 0.25), post, c=0.05, skip=("y-",))
    for y, d in ((4.6, 1), (3.5, -1)):
        pts = [(-1.4 * d, -0.4), (1.3 * d, -0.4), (1.9 * d, 0.0), (1.3 * d, 0.4), (-1.4 * d, 0.4)]
        slab(p, T(0.3 * d, y, 0.4), pts, 0.2, L("planks"), c=0.05)


@builds
def pillar(pr: Prop, rng) -> None:
    """A stone pillar with a cap (sheets 1 and 2): fence and wall ends."""
    p = pr.part
    stone = L("block")
    box(p, (-1.05, 0, -1.05), (1.05, 0.6, 1.05), shade(stone, 0.9), c=0.1, skip=("y-",))
    box(p, (-0.85, 0.6, -0.85), (0.85, 3.2, 0.85), stone, c=0.1)
    box(p, (-1.05, 3.2, -1.05), (1.05, 3.7, 1.05), shade(stone, 0.92), c=0.1)


# ------------------------------------------------------------------ the rest of the sheets: bunting, flowers,
# rocks, stepping stones, planters, lamps, signs


@builds
def bunting(pr: Prop, rng) -> None:
    """Pennants on a sagging rope between two posts on stone feet (sheet 1),
    red and cream by turns, 10 studs between the posts."""
    pennants(pr, 10.0, 7, 1.0)


@builds
def buntingWide(pr: Prop, rng) -> None:
    """The same across a road: 20 studs between the posts."""
    pennants(pr, 20.0, 13, 1.6)


def pennants(pr: Prop, span: float, n: int, sag: float) -> None:
    p = pr.part
    top = 8.0
    wood = L("timber", 0.72)
    for sx in (-1, 1):
        x = sx * span / 2
        box(p, (x - 0.55, 0, -0.55), (x + 0.55, 0.5, 0.55), L("block"), c=0.08, skip=("y-",))
        box(p, (x - 0.43, 0.5, -0.43), (x + 0.43, 0.75, 0.43), L("block", 0.92), c=0.06)
        box(p, (x - 0.2, 0.75, -0.2), (x + 0.2, top + 0.3, 0.2), wood, c=0.05)
        lathe(p, T(x, top + 0.3, 0), [(0.26, 0), (0.26, 0.1), (0.1, 0.32), (0.0, 0.36)], 6, L("iron", 0.8))

    def rope_y(x: float) -> float:
        return top - 0.2 - sag * (1.0 - (2.0 * x / span) ** 2)

    xs = np.linspace(-span / 2 + 0.2, span / 2 - 0.2, 9 if span < 15 else 15)
    for a, b in zip(xs, xs[1:]):
        rod(p, (a, rope_y(a), 0), (b, rope_y(b), 0), 0.035, ROPE, seg=4, caps=False)
    for k in range(n):
        x = -span / 2 + span * (k + 0.75) / (n + 0.5)
        y = rope_y(x)
        col = L("red", 0.95) if k % 2 == 0 else L("cream")
        w, h = 0.95, 1.25
        slab(p, T(x, y - 0.02, 0.0) @ Rz(np.degrees(np.arctan(4 * sag * x * 2 / span ** 2))),
             [(-w / 2, 0.0), (w / 2, 0.0), (0.0, -h)], 0.05, col, c=0.0)


def posy(p: Part, rng: np.random.Generator, petals, n: int = 5, r: float = 0.6) -> None:
    """Little flowers on stalks, their petals in the colours `petals` by
    turns, round a hearts of yellow."""
    for k in range(n):
        x, z = rng.uniform(-r, r), rng.uniform(-r * 0.8, r * 0.8)
        h = rng.uniform(0.6, 1.0)
        rod(p, (x, 0, z), (x, h, z), 0.04, shade(LEAF_TINT, 0.8), seg=4)
        lathe(p, T(x, h, z), [(0.0, -0.02), (0.28, 0.02), (0.1, 0.06)], 5, petals[k % len(petals)],
              phase=rng.uniform(0, 1))
        block(p, T(x, h + 0.07, z), (0.12, 0.08, 0.12), HEART, c=0.02)
    for k in range(3):
        a = k * 120 + rng.uniform(-20, 20)
        slab(p, Ry(a) @ T(0, 0, 0.1) @ Rx(30), [(-0.12, 0), (0.12, 0), (0.0, 0.55)], 0.04, shade(LEAF_TINT, 0.85),
             c=0.0)


@builds
def flowersYellow(pr: Prop, rng) -> None:
    """Yellow flowers (sheet 2)."""
    posy(pr.part, rng, [YELLOW, shade(YELLOW, 0.9)])


@builds
def flowersPink(pr: Prop, rng) -> None:
    """Pink and white flowers (sheet 2)."""
    posy(pr.part, rng, [PETAL_PINK, PETAL, PETAL_PINK], n=6)


@builds
def lavender(pr: Prop, rng) -> None:
    """Lavender (sheet 2): thin stalks, each with a spike of little purple
    buds, narrow leaves at their foot."""
    p = pr.part
    stem = shade(LEAF_TINT, 0.72)
    for k in range(6):
        x, z = rng.uniform(-0.4, 0.4), rng.uniform(-0.3, 0.3)
        h = rng.uniform(1.0, 1.5)
        tip = np.array([x + rng.uniform(-0.14, 0.14), h, z + rng.uniform(-0.14, 0.14)])
        foot = np.array([x * 0.4, 0.0, z * 0.4])
        rod(p, foot, tip, 0.03, stem, seg=4, caps=False)
        axis = foliage.unit(tip - foot)
        for j in range(10):
            t = 0.6 + j * 0.042
            c = foot + (tip - foot) * t
            a = np.radians(j * 137 + rng.uniform(-20, 20))
            side = foliage.unit(np.cross(axis, [np.cos(a), 0.0, np.sin(a)]))
            bud(p, c + side * 0.035, foliage.unit(axis + side * 0.6), 0.12 - j * 0.004, 0.045,
                shade(LAVENDER, rng.uniform(0.8, 1.02)))
    a = np.radians(np.arange(5) * 72 + rng.uniform(0, 72))
    out = np.stack([np.cos(a), np.full(5, 1.1), np.sin(a)], 1)
    foliage.leaves(p, np.zeros((5, 3)) + [0, 0.02, 0], foliage.unit(out), np.stack([np.cos(a), np.full(5, 0.2), np.sin(a)], 1),
                   rng.uniform(0.45, 0.6, 5), np.full(5, 0.1), shade(LEAF_TINT, 0.6), shade(LEAF_TINT, 0.9), fold=0.25,
                   droop=0.25)


def bud(p: Part, c, axis, length: float, width: float, col) -> None:
    """A bud: a stretched diamond round `axis` (eight faces)."""
    axis = foliage.unit(axis)
    e1 = foliage.unit(np.cross(axis, [0.0, 0.0, 1.0] if abs(axis[2]) < 0.9 else [1.0, 0.0, 0.0]))
    e2 = np.cross(axis, e1)
    top, bot = c + axis * length * 0.55, c - axis * length * 0.45
    ring = [c + (e1 * np.cos(t) + e2 * np.sin(t)) * width for t in np.arange(4) * np.pi / 2]
    tris, cols = [], []
    for i in range(4):
        a, b = ring[i], ring[(i + 1) % 4]
        tris += [[top, a, b], [bot, b, a]]
        cols += [[col * 1.05, col, col], [col * 0.75, col * 0.9, col * 0.9]]
    tris = np.array(tris)
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    flip = np.einsum("ij,ij->i", n, tris.mean(1) - c) < 0
    tris[flip] = tris[flip][:, ::-1]
    cols = np.array(cols)
    cols[flip] = cols[flip][:, ::-1]
    foliage.add_flat(p, tris, cols)


@builds
def tuft(pr: Prop, rng) -> None:
    """A few short blades, for the cracks between the stones."""
    p = pr.part
    for k in range(4):
        a = k * 90 + rng.uniform(-25, 25)
        h = rng.uniform(0.35, 0.6)
        f = Ry(a) @ T(0, 0, rng.uniform(0.02, 0.1)) @ Rx(rng.uniform(15, 35))
        slab(p, f, [(-0.07, 0), (0.07, 0), (0.0, h)], 0.03, shade(LEAF_TINT, rng.uniform(0.8, 1.0)), c=0.0)


@builds
def pebbles(pr: Prop, rng) -> None:
    """A couple of small stones (sheet 1)."""
    p = pr.part
    for x, z, s in ((-0.45, 0.0, 0.7), (0.4, 0.25, 0.5), (0.15, -0.35, 0.38)):
        block(p, T(x, s * 0.3, z) @ Ry(rng.uniform(0, 90)), (s, s * 0.6, s * 0.85), shade(ROCK, rng.uniform(0.85, 1.0)),
              c=0.22 * s)


@builds
def rockMossy(pr: Prop, rng) -> None:
    """A big boulder with moss on its top and a smaller one by it (sheet 2)."""
    p = pr.part
    block(p, T(0, 1.4, 0) @ Ry(15), (3.6, 2.8, 3.0), ROCK, c=0.7)
    block(p, T(-0.3, 2.75, 0.1) @ Ry(25), (2.6, 0.35, 2.2), L("grass", 0.9), c=0.15)
    block(p, T(0.5, 2.55, -0.9) @ Ry(-10), (1.4, 0.3, 0.9), L("grass", 0.85), c=0.12)
    block(p, T(2.3, 0.6, 1.0) @ Ry(50), (1.6, 1.2, 1.4), shade(ROCK, 0.9), c=0.35)
    block(p, T(2.25, 1.22, 0.95) @ Ry(50), (1.1, 0.18, 0.9), L("grass", 0.85), c=0.08)


@builds
def steppingStones(pr: Prop, rng) -> None:
    """Three flat round stones (sheet 2)."""
    p = pr.part
    for x, z, r in ((-1.3, -0.4, 0.95), (0.6, 0.6, 0.8), (1.6, -0.9, 0.62)):
        lathe(p, T(x, 0, z) @ Ry(rng.uniform(0, 60)), [(r, 0.0), (r * 1.04, 0.12), (r * 0.95, 0.24), (r * 0.7, 0.3)], 8,
              shade(ROCK, rng.uniform(0.88, 1.0)), cap_top=True, cap_bottom=False)


@builds
def stonePlanter(pr: Prop, rng) -> None:
    """A stone box planted with a clipped hedge (sheet 2)."""
    p = pr.part
    w, h, d = 4.6, 1.2, 2.6
    stone = L("block")
    box(p, (-w / 2, 0, -d / 2), (w / 2, h, d / 2), stone, c=0.1, skip=("y-",), top=L("soil"))
    box(p, (-w / 2 - 0.12, h - 0.25, -d / 2 - 0.12), (w / 2 + 0.12, h, d / 2 + 0.12), shade(stone, 0.92), c=0.06,
        top=L("soil"))
    clipped(p, (0, h + 0.8, 0), (w - 0.5, 1.6, d - 0.5), rng, GREENS[1], 0.5)


@builds
def lampCurved(pr: Prop, rng) -> None:
    """A lamp post with a curled arm and a lantern hung from it (sheet 2)."""
    p = pr.part
    stone_foot(p, 1.2, 0.8)
    iron = L("iron", 0.65)
    box(p, (-0.2, 0.8, -0.2), (0.2, 8.4, 0.2), iron, c=0.05)
    lathe(p, T(0, 8.4, 0), [(0.28, 0), (0.28, 0.12), (0.1, 0.35), (0.0, 0.4)], 6, iron)
    pts = [(0.0, 7.6), (0.5, 8.2), (1.2, 8.45), (1.9, 8.3), (2.3, 7.9)]
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        rod(p, (x0, y0, 0), (x1, y1, 0), 0.09, iron, seg=6)
    for (x0, y0), (x1, y1) in zip([(0.0, 6.9), (0.4, 7.1), (0.7, 7.5)], [(0.4, 7.1), (0.7, 7.5), (0.75, 7.95)]):
        rod(p, (x0, y0, 0), (x1, y1, 0), 0.06, iron, seg=6)
    rod(p, (2.3, 7.9, 0), (2.3, 7.35, 0), 0.045, iron, seg=6)
    lantern(pr, T(2.3, 6.45, 0), 0.95, kind="lamp")


@builds
def hangingSign(pr: Prop, rng) -> None:
    """A post with an arm and a board hung from it on two chains (sheet 2)."""
    p = pr.part
    stone_foot(p, 1.1, 0.7)
    wood = L("timber", 0.7)
    box(p, (-0.22, 0.7, -0.22), (0.22, 6.2, 0.22), wood, c=0.05)
    box(p, (-0.22, 5.7, -0.22), (3.4, 6.1, 0.22), wood, c=0.05)
    beam(p, (0.1, 4.8, 0), (1.1, 5.75, 0), 0.3, 0.3, wood, c=0.04)
    for x in (1.0, 3.0):
        rod(p, (x, 5.7, 0), (x, 4.95, 0), 0.04, L("iron", 0.7), seg=4)
    box(p, (0.6, 3.2, -0.12), (3.4, 4.95, 0.12), L("planks"), c=0.06)
    box(p, (0.6, 3.2, -0.16), (3.4, 3.42, 0.16), L("timber", 0.6), c=0.04)
    box(p, (0.6, 4.73, -0.16), (3.4, 4.95, 0.16), L("timber", 0.6), c=0.04)


@builds
def bannerCream(pr: Prop, rng) -> None:
    """The plain cream banner on its pole (sheet 2)."""
    p = pr.part
    stone_foot(p, 1.0, 0.6)
    wood = L("timber", 0.7)
    box(p, (-0.2, 0.6, -0.2), (0.2, 9.0, 0.2), wood, c=0.05)
    rod(p, (-1.5, 8.5, 0.3), (1.5, 8.5, 0.3), 0.12, wood, seg=8)
    for sx in (-1, 1):
        lathe(p, T(sx * 1.6, 8.5, 0.3) @ Rz(-90 * sx), [(0.17, 0), (0.19, 0.08), (0.1, 0.25), (0.0, 0.28)], 6,
              L("iron", 0.8))
    w, h = 2.4, 4.6
    notch = 0.3 * h
    for half in ([(-w / 2, 0), (0, 0), (0, -h + notch), (-w / 2, -h)], [(0, 0), (w / 2, 0), (w / 2, -h), (0, -h + notch)]):
        kit.prism(p, T(0, 8.38, 0.3), half, 0.08, L("cream"), c=0.0)


@builds
def barrelSmall(pr: Prop, rng) -> None:
    """The small barrel (sheet 1)."""
    barrel_body(pr.part, np.eye(4), 2.3, 2.0, rng)


@builds
def oreCrystal(pr: Prop, rng) -> None:
    """A heap of pale crystal (sheet 2)."""
    p = pr.part
    for k in range(6):
        a = k * 60 + rng.uniform(-15, 15)
        d = 0.0 if k == 0 else rng.uniform(0.25, 0.45)
        h = 1.3 if k == 0 else rng.uniform(0.6, 0.95)
        m = T(d * np.cos(np.radians(a)), 0, d * np.sin(np.radians(a))) @ Rz(rng.uniform(-18, 18)) @ Rx(
            rng.uniform(-18, 18))
        lathe(p, m, [(0.2, 0), (0.24, h * 0.7), (0.0, h)], 6, shade(GEMS["crystal"], rng.uniform(0.85, 1.0)))


@builds
def nails(pr: Prop, rng) -> None:
    """Big nails lying on an iron plate (sheet 1)."""
    p = pr.part
    iron = L("iron", 0.85)
    box(p, (-0.9, 0, -0.7), (0.9, 0.18, 0.7), iron, c=0.04, skip=("y-",))
    for k, (x, z, a) in enumerate(((-0.3, -0.2, 20), (0.25, 0.25, -35), (0.1, -0.35, 80))):
        m = T(x, 0.3, z) @ Ry(a) @ Rz(90)
        lathe(p, m, [(0.06, -0.7), (0.07, 0.55), (0.18, 0.55), (0.18, 0.66), (0.0, 0.68)], 6, L("metal", 0.95))


# ------------------------------------------------------------------ the gardens: well, fountain, gazebo, carts, stands


WATER_TOP = rgb("#7cc6ea")  # still water in a well, a fountain, a trough (plain, never glowing)
HAY = rgb("#e6bf5c")
CLAY = rgb("#c56f4a")
PAPER = rgb("#f2e4c4")


def inner_wall(p: Part, m: np.ndarray, r: float, y0: float, y1: float, seg: int, col, phase: float = 0.0) -> None:
    """The inside of a round wall of radius r from y0 to y1, facing the axis
    (a well's, a basin's)."""
    a = phase + np.arange(seg) * 2 * np.pi / seg
    for s in range(seg):
        t = (s + 1) % seg
        q = [(r * np.cos(a[s]), y0, r * np.sin(a[s])), (r * np.cos(a[t]), y0, r * np.sin(a[t])),
             (r * np.cos(a[t]), y1, r * np.sin(a[t])), (r * np.cos(a[s]), y1, r * np.sin(a[s]))]
        mid = (a[s] + a[t]) / 2
        kit.polygon(p, m, q, col, outward=(2 * r * np.cos(mid), (y0 + y1) / 2, 2 * r * np.sin(mid)))


def wheel(p: Part, m: np.ndarray, r: float, w: float, rng: np.random.Generator) -> None:
    """A cart wheel about m's X: a rim, a hub and spokes."""
    wood, iron = L("timber", 0.62), L("iron", 0.8)
    turn = m @ Rz(90)
    lathe(p, turn, [(r, -w / 2), (r, w / 2)], 14, iron, cap_bottom=False, cap_top=False)
    inner_wall(p, turn, r - 0.2, -w / 2, w / 2, 14, wood)
    for y, sgn in ((-w / 2, -1.0), (w / 2, 1.0)):
        # the rim's flat sides, a hair off level so each faces its own way
        lathe(p, turn @ T(0, y, 0), [(r, 0.0), (r - 0.2, sgn * 0.001)], 14, wood, cap_bottom=False, cap_top=False)
    lathe(p, turn, [(0.28, -w / 2 - 0.12), (0.28, w / 2 + 0.12)], 8, iron)
    for k in range(6):
        a = np.radians(k * 60 + 15)
        rod(p, apply(m, [0, 0.25 * np.sin(a), 0.25 * np.cos(a)]),
            apply(m, [0, (r - 0.18) * np.sin(a), (r - 0.18) * np.cos(a)]), 0.08, wood, seg=5)


def heap(p: Part, m: np.ndarray, w: float, d: float, cols, rng: np.random.Generator, n: int = 9, s: float = 0.32) -> None:
    """Goods heaped in a crate or basket: little rounded lumps in `cols`."""
    for k in range(n):
        x, z = rng.uniform(-w / 2 + s, w / 2 - s), rng.uniform(-d / 2 + s, d / 2 - s)
        y = s * 0.45 + rng.uniform(0.0, 0.12)
        block(p, m @ T(x, y, z) @ Ry(rng.uniform(0, 90)), (s, s * 0.9, s), shade(cols[k % len(cols)],
              rng.uniform(0.88, 1.0)), c=s * 0.3)


@builds
def well(pr: Prop, rng) -> None:
    """A round stone well (sheet 2): a wall with a capped rim round dark
    water, two posts holding a little tiled roof, a winch and its bucket."""
    p = pr.part
    seg = 14
    stone = L("wall")
    lathe(p, np.eye(4), [(2.3, 0.0), (2.3, 2.2)], seg, stone, cap_bottom=False, cap_top=False)
    lathe(p, np.eye(4), [(2.3, 2.15), (2.55, 2.22), (2.55, 2.5), (1.75, 2.62)], seg,
          [L("block", 0.85), L("block", 0.95), L("block")], cap_bottom=False, cap_top=False)
    inner_wall(p, np.eye(4), 1.75, 1.4, 2.62, seg, shade(stone, 0.7))
    cap(p, T(0, 1.4, 0), 1.75, seg, WATER_TOP)
    dark = L("timber", 0.68)
    for sx in (-1, 1):
        box(p, (sx * 2.85 - 0.25, 0, -0.25), (sx * 2.85 + 0.25, 6.3, 0.25), dark, c=0.05, skip=("y-",))
    rod(p, (-2.6, 4.5, 0), (2.6, 4.5, 0), 0.2, L("timber", 0.85), seg=8)
    rod(p, (2.6, 4.5, 0), (3.3, 4.5, 0), 0.06, L("iron", 0.8), seg=6)
    rod(p, (3.3, 4.5, 0), (3.3, 3.9, 0), 0.06, L("iron", 0.8), seg=6)
    rod(p, (0, 4.3, 0), (0, 3.25, 0), 0.04, ROPE, seg=5)
    lathe(p, T(0, 2.7, 0), [(0.32, 0.0), (0.42, 0.55)], 8, L("timber", 0.9), cap_top=False)
    lathe(p, T(0, 2.7, 0), [(0.44, 0.42), (0.44, 0.5)], 8, L("iron", 0.8), cap_bottom=False, cap_top=False)
    for sz in (-1, 1):
        beam(p, (0, 7.55, 0), (0, 6.15, sz * 2.75), 7.0, 0.26, L("roof"), c=0.06)
    beam(p, (-3.6, 7.62, 0), (3.6, 7.62, 0), 0.6, 0.35, L("roof", 0.75), c=0.1)
    for sx in (-1, 1):
        kit.prism(p, T(sx * 2.85, 6.25, 0) @ Ry(90), [(-2.3, 0.0), (2.3, 0.0), (0.0, 1.15)], 0.2, L("boards", 0.8),
                  c=0.03)


@builds
def fountain(pr: Prop, rng) -> None:
    """A round stone fountain: a broad basin with a capped rim, a pedestal
    holding a bowl, a finial on top, still water in both."""
    p = pr.part
    seg = 20
    stone, cap_col = L("block"), L("block", 0.9)
    lathe(p, np.eye(4), [(4.3, 0.0), (4.3, 1.1)], seg, L("wall"), cap_bottom=False, cap_top=False)
    lathe(p, np.eye(4), [(4.3, 1.05), (4.6, 1.12), (4.6, 1.42), (3.7, 1.55)], seg, [shade(cap_col, 0.9), cap_col,
          stone], cap_bottom=False, cap_top=False)
    inner_wall(p, np.eye(4), 3.7, 0.85, 1.55, seg, shade(stone, 0.75))
    cap(p, T(0, 0.85, 0), 3.7, seg, WATER_TOP)
    lathe(p, np.eye(4), [(1.05, 0.85), (0.72, 1.35), (0.55, 2.55), (1.75, 2.95), (1.85, 3.3), (1.35, 3.4)], 12,
          [stone, stone, shade(stone, 0.88), cap_col, stone], cap_bottom=False, cap_top=False)
    inner_wall(p, np.eye(4), 1.35, 3.1, 3.4, 12, shade(stone, 0.75))
    cap(p, T(0, 3.1, 0), 1.35, 12, WATER_TOP)
    lathe(p, np.eye(4), [(0.32, 3.1), (0.24, 3.75), (0.42, 3.95), (0.3, 4.25), (0.0, 4.5)], 8, cap_col,
          cap_bottom=False)


@builds
def gazebo(pr: Prop, rng) -> None:
    """An octagonal gazebo: a stone base with a plank floor, eight posts
    railed round but for the front, a tiled roof with a finial, a lantern
    hung in the middle."""
    p = pr.part
    R, seg, ph = 5.0, 8, np.pi / 8
    lathe(p, np.eye(4), [(R + 0.4, 0.0), (R + 0.4, 0.6)], seg, L("block"), cap_bottom=False, cap_top=False, phase=ph)
    cap(p, T(0, 0.6, 0), R + 0.4, seg, L("deck"), phase=ph)
    dark = L("timber", 0.72)
    angs = ph + np.arange(seg) * 2 * np.pi / seg
    posts = [((R - 0.2) * np.cos(a), (R - 0.2) * np.sin(a)) for a in angs]
    for x, z in posts:
        box(p, (x - 0.25, 0.6, z - 0.25), (x + 0.25, 6.2, z + 0.25), dark, c=0.05)
    for k in range(seg):
        a0, a1 = posts[k], posts[(k + 1) % seg]
        if abs(np.degrees((angs[k] + np.pi / seg) % (2 * np.pi)) - 90) < 1:
            continue  # the way in, at the front
        for y in (1.7, 2.7):
            beam(p, (a0[0], y, a0[1]), (a1[0], y, a1[1]), 0.18, 0.22, L("timber", 0.85), c=0.03)
    lathe(p, np.eye(4), [(R + 1.2, 6.2), (R + 1.2, 6.55), (0.45, 9.4), (0.0, 9.5)], seg,
          [L("timber", 0.62), L("roof"), L("roof", 0.8)], cap_top=False, phase=ph)
    lathe(p, T(0, 9.3, 0), [(0.3, 0.0), (0.3, 0.3), (0.12, 0.8), (0.0, 1.1)], 6, L("iron", 0.8), cap_bottom=False)
    rod(p, (0, 6.2, 0), (0, 5.4, 0), 0.05, L("iron", 0.7), seg=6)
    lantern(pr, T(0, 4.55, 0), 0.85)


@builds
def pergola(pr: Prop, rng) -> None:
    """A timber pergola: four posts, beams and rafters overhead, vines with
    pink flowers over the top and down one post."""
    p = pr.part
    W, D, H = 6.4, 4.0, 5.6
    dark = L("timber", 0.75)
    for sx in (-1, 1):
        for sz in (-1, 1):
            box(p, (sx * W / 2 - 0.25, 0, sz * D / 2 - 0.25), (sx * W / 2 + 0.25, H, sz * D / 2 + 0.25), dark, c=0.06,
                skip=("y-",))
        box(p, (-W / 2 - 0.7, H, sx * D / 2 - 0.22), (W / 2 + 0.7, H + 0.5, sx * D / 2 + 0.22), dark, c=0.06)
    for k in range(6):
        x = -W / 2 + k * W / 5
        box(p, (x - 0.15, H + 0.5, -D / 2 - 0.7), (x + 0.15, H + 0.85, D / 2 + 0.7), L("timber", 0.88), c=0.04)
    vine = (8, PINK_PETALS, HEART, 0.2)
    for c, r in (((-1.4, H + 1.05, 0.1), (2.3, 0.5, 2.0)), ((1.9, H + 0.95, -0.4), (1.6, 0.45, 1.8))):
        clump(p, c, r, rng, 0.6, GREENS[0], cover=0.85, lean=0.8, flowers=vine, below=0.6)
    clump(p, (W / 2 + 0.2, H * 0.62, D / 2 + 0.2), (0.5, H * 0.36, 0.5), rng, 0.5, GREENS[1], cover=0.9, lean=0.2,
          flowers=(5, PINK_PETALS, HEART, 0.18))


@builds
def marketStall(pr: Prop, rng) -> None:
    """A market stand: a plank counter on a boarded front, four posts under
    a red and cream striped awning sloping to the front, baskets of goods."""
    p = pr.part
    W, D = 6.0, 3.2
    dark, wood = L("timber", 0.7), L("planks")
    box(p, (-W / 2, 2.4, -D / 2 + 0.4), (W / 2, 2.7, D / 2), wood, c=0.05)
    box(p, (-W / 2 + 0.2, 0.0, D / 2 - 0.4), (W / 2 - 0.2, 2.4, D / 2 - 0.12), L("boards", 0.9), c=0.04,
        skip=("y-",))
    for sx in (-1, 1):
        for z, h in ((-D / 2, 6.3), (D / 2 - 0.1, 5.3)):
            box(p, (sx * W / 2 - 0.2, 0, z - 0.2), (sx * W / 2 + 0.2, h, z + 0.2), dark, c=0.05, skip=("y-",))
    n = 6
    sw = (W + 0.8) / n
    for k in range(n):
        x = -W / 2 - 0.4 + sw * (k + 0.5)
        beam(p, (x, 6.4, -D / 2 - 0.4), (x, 5.15, D / 2 + 0.9), sw, 0.12, L("red") if k % 2 == 0 else L("cream"), c=0.0)
        kit.prism(p, T(x, 5.1, D / 2 + 0.88), [(-sw / 2, 0.0), (sw / 2, 0.0), (0.0, -0.55)], 0.1,
                  L("red") if k % 2 else L("cream"), c=0.0)
    goods = [[rgb("#e0453c"), rgb("#f0a030")], [rgb("#7cc24a"), rgb("#e8d050")], [rgb("#a8503c"), rgb("#e0453c")]]
    for k, x in enumerate((-1.9, 0.0, 1.9)):
        m = T(x, 2.7, 0.15)
        lathe(p, m, [(0.62, 0.0), (0.78, 0.42)], 8, L("timber", 0.9), cap_top=False)
        heap(p, m @ T(0, 0.22, 0), 1.0, 1.0, goods[k], rng, n=7, s=0.3)
    crate_box(p, T(-1.6, 0, -1.0), 1.4, 1.2, 1.2, rng)
    crate_box(p, T(1.5, 0, -1.0), 1.2, 1.0, 1.1, rng)


@builds
def cart(pr: Prop, rng) -> None:
    """A two-wheeled hand cart: a plank bed with low sides, its shafts
    resting on the ground in front, a crate and sacks on board."""
    p = pr.part
    wood, dark = L("planks"), L("timber", 0.7)
    box(p, (-1.6, 1.55, -2.4), (1.6, 1.8, 2.0), wood, c=0.05)
    for sx in (-1, 1):
        box(p, (sx * 1.6 - 0.12, 1.8, -2.4), (sx * 1.6 + 0.12, 2.55, 2.0), dark, c=0.04)
    box(p, (-1.48, 1.8, -2.52), (1.48, 2.55, -2.28), dark, c=0.04)
    box(p, (-1.48, 1.8, 1.88), (1.48, 2.3, 2.12), dark, c=0.04)
    for sx in (-1, 1):
        wheel(p, T(sx * 2.0, 1.2, -0.4), 1.2, 0.3, rng)
        beam(p, (sx * 0.95, 1.6, 1.9), (sx * 0.95, 0.16, 5.3), 0.24, 0.24, dark, c=0.04)
    rod(p, (-1.75, 1.2, -0.4), (1.75, 1.2, -0.4), 0.12, L("iron", 0.7), seg=6)
    crate_box(p, T(-0.55, 1.8, -1.1), 1.4, 1.3, 1.4, rng)
    for x, z in ((0.7, -1.3), (0.8, 0.6), (-0.6, 0.9)):
        lathe(p, T(x, 1.8, z) @ Ry(rng.uniform(0, 90)), [(0.45, 0.0), (0.55, 0.3), (0.5, 0.75), (0.25, 0.95),
              (0.15, 1.05)], 7, L("sack"), cap_top=False)


@builds
def wheelbarrow(pr: Prop, rng) -> None:
    """A wooden wheelbarrow: a tray of soil, one wheel in front, two handles
    and legs behind."""
    p = pr.part
    wood, dark = L("planks"), L("timber", 0.7)
    box(p, (-0.85, 0.95, -1.1), (0.85, 1.1, 1.0), wood, c=0.04)
    for sx in (-1, 1):
        beam(p, (sx * 0.95, 1.4, -1.15), (sx * 0.95, 1.4, 1.05), 0.16, 0.9, wood, c=0.03, up=(-sx * 0.3, 1.0, 0.0))
    beam(p, (-0.95, 1.4, 1.15), (0.95, 1.4, 1.15), 0.16, 0.9, wood, c=0.03, up=(0.0, 1.0, -0.3))
    beam(p, (-0.9, 1.4, -1.2), (0.9, 1.4, -1.2), 0.16, 0.8, wood, c=0.03)
    for k in range(5):
        block(p, T(rng.uniform(-0.5, 0.5), 1.45, rng.uniform(-0.7, 0.6)) @ Ry(rng.uniform(0, 90)),
              (0.8, 0.45, 0.7), shade(L("dirt"), rng.uniform(0.85, 1.0)), c=0.15)
    wheel(p, T(0, 0.55, 1.75), 0.55, 0.22, rng)
    for sx in (-1, 1):
        beam(p, (sx * 0.55, 1.0, 1.75), (sx * 0.85, 1.35, -2.9), 0.16, 0.16, dark, c=0.03)
        box(p, (sx * 0.7 - 0.08, 0, -0.95), (sx * 0.7 + 0.08, 1.0, -0.79), dark, c=0.02, skip=("y-",))


@builds
def hayBale(pr: Prop, rng) -> None:
    """Two hay bales, one on the other turned across, tied with twine."""
    p = pr.part
    for m, (w, h, d) in ((np.eye(4), (2.6, 1.3, 1.6)), (T(0.2, 1.3, 0.0) @ Ry(78), (2.4, 1.2, 1.5))):
        block(p, m @ T(0, h / 2, 0), (w, h, d), shade(HAY, rng.uniform(0.92, 1.0)), c=0.14)
        for x in (-w * 0.25, w * 0.25):
            block(p, m @ T(x, h / 2, 0), (0.1, h + 0.04, d + 0.04), ROPE, c=0.0)


@builds
def urn(pr: Prop, rng) -> None:
    """A stone urn on a foot, planted with a round bush in flower."""
    p = pr.part
    stone = L("block")
    lathe(p, np.eye(4), [(0.85, 0.0), (0.85, 0.3), (0.45, 0.42), (0.45, 0.9), (0.95, 1.4), (1.15, 2.0), (1.2, 2.2)], 10,
          [stone, shade(stone, 0.95), stone, shade(stone, 0.9), stone, L("block", 0.9)], cap_bottom=False, cap_top=False)
    cap(p, T(0, 2.12, 0), 1.18, 10, L("soil"))
    clump(p, (0, 2.85, 0), (1.1, 0.9, 1.1), rng, 0.48, GREENS[0], cover=0.9, flowers=(9, WHITE_PETALS, HEART, 0.2))


@builds
def barrelPlanter(pr: Prop, rng) -> None:
    """Half a barrel full of soil and flowers."""
    p = pr.part
    barrel_body(p, np.eye(4), 1.5, 2.4, rng, lid=False)
    cap(p, T(0, 1.38, 0), 0.95, 12, L("soil"))
    for k, (x, z) in enumerate(((-0.4, -0.3), (0.45, -0.1), (0.0, 0.45))):
        clump(p, (x, 1.72, z), (0.55, 0.45, 0.55), rng, 0.36, GREENS[(k + 1) % 4], cover=0.9,
              flowers=(5, WHITE_PETALS if k % 2 else PINK_PETALS, HEART, 0.15))


@builds
def flowerPot(pr: Prop, rng) -> None:
    """A clay pot of yellow flowers."""
    p = pr.part
    lathe(p, np.eye(4), [(0.42, 0.0), (0.55, 0.75), (0.68, 0.8), (0.68, 0.95)], 9,
          [CLAY, shade(CLAY, 0.9), CLAY], cap_top=False)
    cap(p, T(0, 0.88, 0), 0.6, 9, L("soil"))
    clump(p, (0, 1.3, 0), (0.55, 0.45, 0.55), rng, 0.32, GREENS[2], cover=0.9,
          flowers=(5, hexes("#ffd24a", "#ffdf6e"), hexes("#e0892a")[0], 0.15))


@builds
def noticeBoard(pr: Prop, rng) -> None:
    """A notice board: a board on two posts under a little tiled roof,
    papers pinned to it."""
    p = pr.part
    dark = L("timber", 0.65)
    for sx in (-1, 1):
        box(p, (sx * 1.95 - 0.2, 0, -0.2), (sx * 1.95 + 0.2, 5.3, 0.2), dark, c=0.05, skip=("y-",))
    box(p, (-1.75, 1.9, -0.12), (1.75, 4.4, 0.12), L("boards", 0.95), c=0.04)
    for x, y, w, h in ((-1.05, 3.6, 0.9, 1.1), (0.1, 3.75, 0.8, 0.8), (1.05, 3.4, 0.8, 1.0), (-0.6, 2.5, 1.0, 0.7),
                       (0.75, 2.45, 0.9, 0.75)):
        box(p, (x - w / 2, y - h / 2, 0.12), (x + w / 2, y + h / 2, 0.16), shade(PAPER, rng.uniform(0.9, 1.0)), c=0.0)
        block(p, T(x, y + h / 2 - 0.12, 0.18), (0.1, 0.1, 0.05), L("red"), c=0.0)
    for sz in (-1, 1):
        beam(p, (0, 5.85, 0), (0, 5.2, sz * 0.95), 4.7, 0.18, L("roof"), c=0.04)


@builds
def lampDouble(pr: Prop, rng) -> None:
    """A tall lamp post with a crossarm, a lantern hung from each end."""
    p = pr.part
    stone_foot(p, 1.8, 1.3)
    post = L("timber", 0.55)
    box(p, (-0.32, 1.3, -0.32), (0.32, 8.6, 0.32), post, c=0.06)
    box(p, (-0.44, 1.3, -0.44), (0.44, 1.7, 0.44), L("iron", 0.8), c=0.05)
    iron = L("iron", 0.7)
    box(p, (-2.2, 7.9, -0.18), (2.2, 8.25, 0.18), iron, c=0.04)
    for sx in (-1, 1):
        beam(p, (sx * 0.3, 6.9, 0), (sx * 1.6, 7.9, 0), 0.14, 0.14, iron, c=0.02)
        rod(p, (sx * 1.95, 7.9, 0), (sx * 1.95, 7.4, 0), 0.05, iron, seg=6)
        lantern(pr, T(sx * 1.95, 6.5, 0), 1.0, kind="lamp")
    lathe(p, T(0, 8.6, 0), [(0.4, 0.0), (0.4, 0.14), (0.14, 0.5), (0.0, 0.62)], 6, iron)


@builds
def trough(pr: Prop, rng) -> None:
    """A stone water trough."""
    p = pr.part
    stone = L("block")
    box(p, (-1.8, 0, -0.7), (1.8, 0.5, 0.7), shade(stone, 0.92), c=0.08, skip=("y-",))
    for sz in (-1, 1):
        box(p, (-1.8, 0.5, sz * 0.7 - 0.24 * (sz > 0)), (1.8, 1.25, sz * 0.7 + 0.24 * (sz < 0)), stone, c=0.06)
    for sx in (-1, 1):
        box(p, (sx * 1.8 - 0.24 * (sx > 0), 0.5, -0.46), (sx * 1.8 + 0.24 * (sx < 0), 1.25, 0.46), stone, c=0.06)
    kit.polygon(p, np.eye(4), [(-1.56, 1.02, -0.46), (1.56, 1.02, -0.46), (1.56, 1.02, 0.46), (-1.56, 1.02, 0.46)],
                WATER_TOP, outward=(0, 0, 0))


@builds
def woodPile(pr: Prop, rng) -> None:
    """Logs stacked between stakes, their cut ends showing."""
    p = pr.part
    r, ln = 0.42, 4.0
    for row, n in enumerate((5, 4, 3)):
        for k in range(n):
            z = (k - (n - 1) / 2) * 2 * r * 1.02
            y = r + row * r * 1.75
            m = T(rng.uniform(-0.15, 0.15), y, z) @ Rz(90)
            lathe(p, m, [(r, -ln / 2), (r, ln / 2)], 8, shade(L("bark"), rng.uniform(0.85, 1.0)), cap_bottom=False,
                  cap_top=False, phase=rng.uniform(0, 1))
            cap(p, m @ T(0, ln / 2, 0), r, 8, L("endgrain"))
            cap(p, m @ T(0, -ln / 2, 0) @ Rx(180), r, 8, L("endgrain"))
    for sx in (-1, 1):
        for sz in (-1, 1):
            box(p, (sx * 1.2 - 0.14, 0, sz * 2.55 - 0.14), (sx * 1.2 + 0.14, 2.9, sz * 2.55 + 0.14), L("timber", 0.7),
                c=0.03, skip=("y-",))


# ------------------------------------------------------------------ building and writing


def _tris(p: np.ndarray, c: np.ndarray, uv: np.ndarray) -> np.ndarray:
    tris = np.zeros(len(p), dtype=fbx.RECORD)
    tris["p"], tris["c"], tris["n"], tris["uv"] = p, c, normals(p), uv
    return tris


def prepare(pid: str) -> tuple[np.ndarray, dict]:
    """Prop `pid` built and stood on its foot: all its triangles (for
    pictures), and what is known of it. Its meshes, one per part (its main
    part, then any that sway), are in info["pieces"]: (name, triangles,
    pivot, bend), pivot and bend None for one that doesn't sway."""
    pr = Prop(pid)
    rng = np.random.default_rng(sum(map(ord, pid)) * 7919)
    kit.SKIN = plaza_skin.dress
    with plaza_skin.mode("fit"):
        BUILDERS[pid](pr, rng)
    parts = [(pr.part, np.zeros(3) if pr.bend is not None else None, pr.bend)] + list(pr.sways)
    built = [(part,) + part.arrays() + (part.uvs(),) for part, _, _ in parts]
    pts_all = np.concatenate([p.reshape(-1, 3) for _, p, _, _ in built])
    lo, hi = pts_all.min(0), pts_all.max(0)
    # stand it on its foot: the middle of its base, unless it says
    foot = np.array([(lo[0] + hi[0]) / 2, lo[1], (lo[2] + hi[2]) / 2]) if pr.foot is None else pr.foot
    for g in pr.glows:
        g["centre"] = [round(float(v - f), 4) for v, f in zip(g["centre"], foot)]
    pieces = []
    for (part, p, c, uv), (_, pivot, bend) in zip(built, parts):
        p = p - foot
        if pr.ground:
            c = contact_shade(p, c, height=0.6, k=0.82)
        pieces.append((part.name, _tris(p, c, uv), None if pivot is None else pivot - foot, bend))
    tris = np.concatenate([t for _, t, _, _ in pieces])
    lo, hi = pts_all.min(0) - foot, pts_all.max(0) - foot
    info = {
        "name": f"Prop_{pid}",
        "triangles": int(len(pieces[0][1])),
        "size": [round(float(x), 4) for x in hi - lo],
        "foot": {"min": [round(float(x), 4) for x in lo], "max": [round(float(x), 4) for x in hi]},
        "glow": pr.glows,
        "pieces": pieces,
    }
    if pr.box is not None:
        info["box"] = [[round(float(v), 4) for v in pr.box[0]], [round(float(v), 4) for v in pr.box[1]]]
    if pid == "signBoard":
        info["face"] = {"size": SIGN_FACE["size"],
                        "centre": [round(float(v - f), 4) for v, f in zip(SIGN_FACE["centre"], foot)]}
    # its outermost corners, for standing it turned on its lowest point
    pts = tris["p"].reshape(-1, 3)
    dirs = np.array([[x, y, z] for x in (-1, 0, 1) for y in (-1, 0, 1) for z in (-1, 0, 1) if (x, y, z) != (0, 0, 0)],
                    float)
    dirs = np.concatenate([dirs, np.random.default_rng(0).normal(size=(150, 3))])
    idx = np.unique(np.argmax(pts @ dirs.T, axis=0))
    info["hull"] = [[round(float(v), 3) for v in pts[i]] for i in idx]
    return tris, info


def vec(v) -> list[float]:
    return [round(float(x), 4) for x in v]


def write_sheet(path: Path, props: list[tuple[str, np.ndarray, dict]]) -> None:
    """A review picture of every prop from the front and the front-left,
    through tools/courtyard/preview.cjs, in the atlas, with its glows."""
    from PIL import Image, ImageDraw

    rows, x, views = [], 0.0, []
    tile = 320
    wuv = plaza_skin.white_uv()
    for pid, tris, info in props:
        size = np.array(info["size"])
        shift = np.array([x + size[0] / 2, 0, 0])
        p = tris["p"] + shift
        n = np.repeat(tris["n"][:, None, :], 3, axis=1)
        g = np.zeros((len(p), 3, 1))
        rows.append(np.concatenate([p, n, tris["c"], g, tris["uv"]], axis=2).astype(np.float32))
        for gl in info["glow"]:
            sp, sn = sphere(np.array(gl["centre"]) + shift, gl["radius"])
            k = len(sp)
            rows.append(np.concatenate([sp, sn, np.full((k, 3, 3), [1.0, 0.85, 0.6]), np.ones((k, 3, 1)),
                                        np.broadcast_to(wuv, (k, 3, 2))], axis=2).astype(np.float32))
        centre = shift + np.array([0.0, size[1] / 2, 0.0])
        reach = float(np.linalg.norm(size)) / 2
        for side, eye_dir in (("front", (0.0, 0.25, 1.0)), ("left", (-0.75, 0.5, 0.75))):
            d = np.array(eye_dir) / np.linalg.norm(eye_dir)
            eye = centre + d * reach / np.tan(np.radians(15)) * 1.05
            views.append({"file": f"{pid}_{side}.png", "eye": eye.tolist(), "look": centre.tolist(),
                          "fovy": 30.0, "w": tile, "h": tile, "far": 3000,
                          "fog": {"start": 5000, "density": 0.0},
                          "shadow": {"centre": centre.tolist(), "half": reach + 4}})
        x += size[0] + 40.0
    work = path.parent / (path.stem + "_work")
    work.mkdir(parents=True, exist_ok=True)
    np.concatenate(rows).tofile(work / "scene.bin")
    job = {"data": "scene.bin", "atlas": str(plaza_skin.ATLAS), "lights": [], "views": views}
    (work / "job.json").write_text(json.dumps(job))
    subprocess.run(["node", str(ROOT / "tools" / "courtyard" / "preview.cjs"), str(work / "job.json")],
                   check=True, stdout=subprocess.DEVNULL)
    per_row = 4
    sheet = Image.new("RGB", (per_row * 2 * tile, -(-len(props) // per_row) * tile), (40, 40, 40))
    draw = ImageDraw.Draw(sheet)
    for i, (pid, tris, info) in enumerate(props):
        ox, oy = (i % per_row) * 2 * tile, (i // per_row) * tile
        for j, side in enumerate(("front", "left")):
            sheet.paste(Image.open(work / f"{pid}_{side}.png").convert("RGB"), (ox + j * tile, oy))
        draw.text((ox + 6, oy + 6), f"{pid} {len(tris)}", fill=(255, 255, 0))
    sheet.save(path)
    print(f"wrote {path}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--only", nargs="*", help="these props only (review)")
    parser.add_argument("--sheet", type=Path, help="also write a review picture here")
    args = parser.parse_args()
    ids = args.only or list(BUILDERS)
    meshes, summary, done = [], [], []
    x = 0.0
    for pid in ids:
        tris, info = prepare(pid)
        # side by side along X, from its foot's left edge
        offset = np.array([x - info["foot"]["min"][0], 0.0, 0.0])
        info["offset"] = vec(offset)
        info["parts"] = []
        for k, (name, piece, pivot, bend) in enumerate(info.pop("pieces")):
            assert len(piece) <= fbx.MAX_TRIANGLES, name
            placed = piece.copy()
            placed["p"] = piece["p"] + offset
            pts = placed["p"].reshape(-1, 3)
            meshes.append((name, placed))
            entry = {"min": vec(pts.min(0)), "max": vec(pts.max(0))}
            if pivot is not None:
                entry |= {"pivot": vec(pivot), "bend": round(float(bend), 3)}
            if k == 0:
                info |= entry
            else:
                info["parts"].append({"name": name, "triangles": int(len(piece))} | entry)
        if not info["parts"]:
            del info["parts"]
        done.append((pid, tris, info))
        summary.append(info)
        print(f"{pid}: {len(tris)} triangles in {1 + len(info.get('parts', []))} meshes, "
              f"{np.round(info['size'], 2)} studs" + "".join(f", glow {g['kind']}" for g in info["glow"]))
        x += info["size"][0] + GAP
    if not args.only:
        OUT.mkdir(parents=True, exist_ok=True)
        (OUT / "props.fbx").write_bytes(fbx.write_fbx(fbx.scene(meshes)))
        (OUT / "props.json").write_text(json.dumps({"props": summary}, indent=1) + "\n")
        print(f"wrote {OUT / 'props.fbx'}: {len(summary)} props in {len(meshes)} meshes, "
              f"{sum(len(t) for _, t in meshes)} triangles")
    if args.sheet:
        write_sheet(args.sheet, done)


if __name__ == "__main__":
    main()
