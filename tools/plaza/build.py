#!/usr/bin/env python3
"""The plaza outside the workshops, built after the user's reference picture
in the plaza atlas cut from their two asset sheets (plaza_skin.py), with
the props modelled after those sheets (kit_props.py).

The square is a raised stone platform, paved in cobbles, between stepped
stone cliffs (grass on their tops, trees on the tiers, banners, two
waterfalls into pools behind the northern stalls). In its middle a cobbled
ring, edged by a band of pale slabs with glowing light tiles laid across it,
holds a round dais of slabs: a golden hammer leaning out of a three-tier
octagonal plinth, curved wooden planters of flowers and bushes round it,
two banners on poles behind it and a step down on the south. Six workshop
stalls stand round it, three a side, each a floor of pink slabs behind a
stone back wall under an L of lean-to tiled roofs on a timber frame (a
dark name board on the back roof), with a forge, an anvil on its stump,
bellows, a tool rack, a workbench, a shelf, crates, a barrel, a chest,
coal, ore and logs, wall banners, lanterns hanging from the beams, a
stepped plank pile with a nail in the middle and a big hammer standing at
its side, fenced along the front and the inner side, where a gap lets its
owner in and out, a gallows lamp outside. A road runs north between lawns
(trees, benches, lamps, hedges, flowers) to a gatehouse in a crenellated
wall between two towers, banners on it, and on through a valley; south, a
road leaves between lanterns on stone pillars and runs down between walls
to a meadow below the platform, whose edge is fenced.

Plaza space: the ring's middle at ground level, Y up, +Z south (toward
the meadow), -Z north (toward the gate), +X east. Station i's workshop is
stall i (STALLS).

The environment (everything but the props) is kit geometry whose faces
wear the plaza atlas on a grid anchored to the world (cobbles, slabs,
stone, moss brick, roof tiles, grass, meadow, soil, timber, boards), so
neighbouring faces continue each other; the cliffs and walls in bigger
cells. The props are kit_props.py's, placed by their foot, each with its
glows (Neon balls with lights). The ring's light tiles are flat Neon
parts the game builds, lying on the band.

It writes:
  tools/plaza/out/plaza.fbx    the environment, in meshes of at most
                               fbx.MAX_TRIANGLES (Plaza<part><n>)
  tools/plaza/out/plaza.json   their names, triangle counts and bounds
  src/shared/PlazaData.luau    what the game builds and places: the
                               colliders (invisible once the meshes load;
                               until then, or if they never do, shown in a
                               plain look), the glowing balls and their
                               lights, the water, the props, the stalls
                               (their floor, arrival spot, name board and
                               door) and the entrance

    python3 tools/plaza/build.py                     # after kit_props.py
    python3 tools/plaza/build.py --render DIR        # and review pictures

Needs numpy; --render also needs Node and Playwright.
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
sys.path.insert(0, str(HERE))
import fbx  # noqa: E402
import kit  # noqa: E402
import plaza_skin  # noqa: E402
from kit import Part, Rx, Ry, Rz, Scene, T, apply, beam, block, contact_shade, lathe, polygon  # noqa: E402
from plaza_skin import L, tiles  # noqa: E402

OUT = HERE / "out"
DATA = ROOT / "src" / "shared" / "PlazaData.luau"
PROPS = {p["name"].removeprefix("Prop_"): p for p in json.loads((OUT / "props.json").read_text())["props"]}

# the atlas's looks (plaza_skin.LOOKS)
COBBLE, SLAB, WALL, MOSS, STONE = L("cobble"), L("slab"), L("wall"), L("mossbrick"), L("block")
ROOF, GRASS, MEADOW, PLANKS, TIMBER = L("roof"), L("grass"), L("meadow"), L("planks"), L("timber")
BOARDS, SOIL, DIRT = L("boards"), L("soil"), L("dirt")

# ------------------------------------------------------------------ the plan

PLAT = (-156.0, 156.0, -96.0, 96.0)  # the paved square: x0, x1, z0, z1; its top at Y 0
LOW = -10.0  # the meadow below its south edge
ROAD = 8.0  # the roads' half width
RING_R, RING_IN, RING_TOP = 34.0, 30.0, 0.27  # the ring's slab band
RING_SEG = 72  # the band's segments; a light tile lies across every other one
RING_TILE = (0.3, 1.7, 0.05)  # a light tile's margin from the band's edges, its width, its thickness
DISC_TOP = 0.15  # the ring's cobbled field
DAIS_R, DAIS_TOP = 15.0, 0.95
PLANTER = (10.2, 12.4, 1.15)  # the planters' inner and outer radius, height
STALL_W, STALL_D, FLOOR = 44.0, 30.0, 0.3
# two columns of stalls a side, three rows: (centre x, centre z, the side
# its outer wall is on), stall i for Station i, the inner column first
INNER_X, OUTER_X = 64.0, 126.0
ROWS_Z = (-62.0, -2.0, 58.0)
STALLS = ([(o * INNER_X, z, o) for z in ROWS_Z for o in (-1, 1)]
          + [(o * OUTER_X, z, o) for z in ROWS_Z for o in (-1, 1)])
LANE_X = (INNER_X + STALL_W / 2 + OUTER_X - STALL_W / 2) / 2  # the lanes between the columns
WALKS_Z = ((ROWS_Z[0] + ROWS_Z[1]) / 2, (ROWS_Z[1] + ROWS_Z[2]) / 2)  # the walks between the rows
LAWN = (12.0, 34.0, -80.0, -44.0)  # |x| from, to; z from, to
LAWN_TOP = 0.5
SOUTH_LAWN = (12.0, 34.0, 40.0, 76.0)
GATE_Z = (-108.0, -100.0)  # the gatehouse, front at -100
WALL_Z = (-105.0, -102.0)
TOWER = (25.0, 36.0, -108.0, -99.0)  # |x| from, to; z
VALLEY_X = 36.0  # the valley north of the gate: its half width
WORLD_X = 204.0  # the platform under the square and its cliffs reaches this far
NORTH_END = -144.0  # and this far north, but for the valley
VALLEY_END = -252.0  # where the valley opens onto the lake
LAKE = (72.0, -336.0)  # the lake's ground: its half width, its north end
WATER = (60.0, -264.0)  # the water: its half width, its south shore (it reaches the north end)
LAKE_FALLS = (30.0, 6.0)  # |x| of the two falls into the lake (a grid column's middle), their half width
MEADOW_X, MEADOW_END = 156.0, 336.0
POND = (70.0, 110.0, 192.0, 224.0)  # the meadow's pond: x0, x1, z0, z1
# the stepped cliffs (east side; the west mirrors it): the side tiers'
# (outer x, inner x, north end, top), from the square outward, and the
# north tiers' (north z, south z, outer x, top); they and their colliders
# meet face to face
SIDE_TIERS = [(172.0, 156.0, -112.0, 16.0), (188.0, 172.0, -128.0, 30.0), (204.0, 188.0, -144.0, 44.0)]
NORTH_TIERS = [(-112.0, -96.0, 156.0, 16.0), (-128.0, -112.0, 172.0, 30.0), (-144.0, -128.0, 188.0, 44.0)]
FALLS_X = (55.0, 61.0)  # |x| of the two waterfalls down the north tiers
# The mountains round it all, on a grid: each cell a column of stone with
# grass on top, at least STEP0 above any ground it touches, rising STEP
# every RUN further from the nearest ground, higher still in peaks; the
# regions they stand round, each (x0, x1, z0, z1, its level, where their
# faces toward it start)
GRID = 12.0
MOUNT_X, MOUNT_Z = 468.0, 600.0
STEP0, STEP, RUN = 16.0, 16.0, 26.0
REGIONS = [
    (-WORLD_X, WORLD_X, NORTH_END, PLAT[3], 44.0, 40.0),  # the square and its cliffs
    (-VALLEY_X, VALLEY_X, VALLEY_END, NORTH_END, 0.0, -4.0),  # the valley
    (-LAKE[0], LAKE[0], LAKE[1], VALLEY_END, 0.0, -4.0),  # round the lake
    (-MEADOW_X, MEADOW_X, PLAT[3], MEADOW_END, LOW, LOW - 2.0),  # the meadow
]

LAMP_LIGHT = {"range": 22.0, "brightness": 1.2, "color": "#FFC27A"}
LANTERN_LIGHT = {"range": 12.0, "brightness": 0.9, "color": "#FFC27A"}
FORGE_LIGHT = {"range": 16.0, "brightness": 1.6, "color": "#FF8A3A"}
STATUE_LIGHT = {"range": 28.0, "brightness": 1.4, "color": "#FFD27A"}
VIOLET_LIGHT = {"range": 14.0, "brightness": 1.0, "color": "#B98CFF"}
STATUE_SCALE = 1.45  # the golden hammer, as tall as the dais is wide


def jit(rng: np.random.Generator, col, k: float = 0.08) -> np.ndarray:
    """`col` a little darker at random: a scalar, so it keeps its look."""
    return np.asarray(col, float) * (1.0 - rng.uniform(0.0, k))


# ------------------------------------------------------------------ the plan's records


class Plan:
    def __init__(self):
        self.scene = Scene()
        self.colliders: list[dict] = []
        self.glows: list[dict] = []
        self.tiles: list[dict] = []
        self.water: list[dict] = []
        self.props: list[dict] = []
        self.stalls: list[dict] = []
        self.sparkles: list[list[float]] = []
        self.embers: list[list[float]] = []
        self.entrance: np.ndarray | None = None
        self.cliffs: list[tuple] = []


P = Plan()


def collide(lo, hi, look: str, cover: str = "env") -> None:
    """An axis-aligned collider from corner lo to hi."""
    lo, hi = np.asarray(lo, float), np.asarray(hi, float)
    assert np.all(hi > lo), (lo, hi)
    P.colliders.append({"shape": "box", "look": look, "size": hi - lo, "m": T(*((lo + hi) / 2)), "cover": cover})


def collide_at(m: np.ndarray, size, look: str, cover: str = "env", shape: str = "box") -> None:
    """A collider of `size` centred on frame m (a cylinder's length along X)."""
    P.colliders.append({"shape": shape, "look": look, "size": np.asarray(size, float), "m": m, "cover": cover})


def glow(at, d: float, look: str, light: dict | None = None) -> None:
    P.glows.append({"at": [float(v) for v in at], "d": float(d), "look": look, "light": light})


def light_tile(m: np.ndarray, size, light: dict | None = None) -> None:
    """A flat glowing tile of `size` centred on frame m (lying in its X and Z)."""
    P.tiles.append({"m": m, "size": np.asarray(size, float), "look": "lightTile", "light": light})


def water(lo, hi, foam: bool = False) -> None:
    lo, hi = np.asarray(lo, float), np.asarray(hi, float)
    P.water.append({"size": hi - lo, "m": T(*((lo + hi) / 2)), "foam": foam})


def prop(pid: str, x: float, y: float, z: float, yaw: float = 0.0, scale: float = 1.0,
         turn: np.ndarray | None = None, hit: str | None = None, look: str = "crate",
         boxes: list | None = None, rest: bool = False, shine: str = "lamp", light: dict | None = None) -> np.ndarray:
    """Prop `pid` standing on its foot at (x, y, z), its front (+Z) turned
    `yaw` degrees about Y (then `turn`), `scale` times its size. `hit`: its
    collider: "box" (its bounds), "pole" (a thin post up its middle, below
    its lamp), "trunk" (a tree's trunk); `boxes`: colliders of its own,
    (lo, hi) in the prop's foot frame. `rest`: once turned, lift or drop it
    so its lowest point is at y. Its glows become Neon balls with lights: a
    lamp's or lantern's in the look `shine` (and `light`, if given), a
    forge's coals embers with sparks."""
    info = PROPS[pid]
    m = T(x, y, z) @ Ry(yaw)
    if turn is not None:
        m = m @ turn
    if rest:
        low = min(apply(m, np.array(info["hull"]) * scale)[:, 1])
        m = T(0, y - low, 0) @ m
    P.props.append({"id": pid, "m": m, "scale": scale})
    lo, hi = np.array(info["foot"]["min"]) * scale, np.array(info["foot"]["max"]) * scale
    if boxes is not None:
        for a, b in boxes:
            a, b = np.array(a, float) * scale, np.array(b, float) * scale
            collide_at(m @ T(*((a + b) / 2)), b - a, look, cover="prop")
    elif hit == "box":
        collide_at(m @ T(*((lo + hi) / 2)), hi - lo, look, cover="prop")
    elif hit == "pole":
        collide_at(m @ T(0, hi[1] * 0.3, 0), (0.9 * scale, hi[1] * 0.6, 0.9 * scale), look, cover="prop")
    elif hit == "trunk":
        collide_at(m @ T(0, 3.0 * scale, 0), (1.8 * scale, 6.0 * scale, 1.8 * scale), "trunk", cover="prop")
    for g in info["glow"]:
        at = apply(m, np.array(g["centre"]) * scale)
        r = g["radius"] * scale
        if g["kind"] == "forge":
            glow(at, 2 * r * 0.95, "ember", FORGE_LIGHT)
            P.embers.append([float(v) for v in at + [0, 0.6, 0]])
        elif g["kind"] == "embers":
            glow(at, 2 * r, "ember", LANTERN_LIGHT)
        else:
            glow(at, 2 * r * 0.92, shine, light or (LAMP_LIGHT if g["kind"] == "lamp" else LANTERN_LIGHT))
    return m


def size_of(pid: str) -> np.ndarray:
    return np.array(PROPS[pid]["size"], float)


# ------------------------------------------------------------------ shapes


def flat(part: Part, pts, y: float, col) -> None:
    """A level convex polygon (x, z corners) at height y, facing up."""
    pts = [(float(a), y, float(b)) for a, b in pts]
    polygon(part, np.eye(4), pts, col, outward=(np.mean([p[0] for p in pts]), y - 1, np.mean([p[2] for p in pts])))


def annulus(part: Part, r0: float, r1: float, y: float, seg: int, col, a0: float = 0.0, a1: float = 360.0) -> None:
    """A level ring from r0 to r1 at height y, facing up, from angle a0 to a1
    (degrees from +X toward +Z)."""
    angs = np.radians(np.linspace(a0, a1, seg + 1))
    for i in range(seg):
        c0, s0, c1, s1 = np.cos(angs[i]), np.sin(angs[i]), np.cos(angs[i + 1]), np.sin(angs[i + 1])
        q = [(r0 * c0, y, r0 * s0), (r1 * c0, y, r1 * s0), (r1 * c1, y, r1 * s1), (r0 * c1, y, r0 * s1)]
        polygon(part, np.eye(4), q, col, outward=(0.5 * (r0 + r1) * np.cos((angs[i] + angs[i + 1]) / 2), y - 1,
                                                  0.5 * (r0 + r1) * np.sin((angs[i] + angs[i + 1]) / 2)))


def wall_ring(part: Part, r: float, y0: float, y1: float, seg: int, col, inward: bool = False,
              a0: float = 0.0, a1: float = 360.0) -> None:
    """The upright side of a disc of radius r from y0 to y1, facing out (or
    in), from angle a0 to a1."""
    angs = np.radians(np.linspace(a0, a1, seg + 1))
    for i in range(seg):
        c0, s0, c1, s1 = np.cos(angs[i]), np.sin(angs[i]), np.cos(angs[i + 1]), np.sin(angs[i + 1])
        q = [(r * c0, y0, r * s0), (r * c1, y0, r * s1), (r * c1, y1, r * s1), (r * c0, y1, r * s0)]
        mid = np.array([np.cos((angs[i] + angs[i + 1]) / 2), 0, np.sin((angs[i] + angs[i + 1]) / 2)])
        inside = mid * r * (1.2 if inward else 0.8) + [0, (y0 + y1) / 2, 0]
        polygon(part, np.eye(4), q, col, outward=inside)


def disc(part: Part, r: float, y: float, seg: int, col) -> None:
    pts = [(r * np.cos(a), r * np.sin(a)) for a in np.linspace(0, 2 * np.pi, seg, endpoint=False)]
    flat(part, pts, y, col)


def octagon(r: float) -> np.ndarray:
    a = np.radians(22.5 + 45 * np.arange(8))
    return np.column_stack([r * np.cos(a), r * np.sin(a)])


def tier(part: Part, r: float, y0: float, y1: float, col) -> None:
    """An octagonal stone tier from y0 to y1, its edges chamfered."""
    kit.slab(part, T(0, (y0 + y1) / 2, 0) @ Rx(-90), octagon(r), y1 - y0, col, c=0.14)


def box(part: Part, lo, hi, col, c: float = 0.08, **kw) -> None:
    kit.box_between(part, lo, hi, col, c, **kw)


def sloped(part: Part, plan, y_of, thick: float, col, edge, under=None) -> None:
    """A slab whose top is the plane y_of(x, z) over the convex plan polygon
    (x, z corners), `thick` deep: a lean-to roof. Its top wears `col`, its
    rims `edge`, its underside `under`."""
    plan = np.asarray(plan, float)
    if np.cross(np.append(plan[1] - plan[0], 0), np.append(plan[2] - plan[0], 0))[2] > 0:
        plan = plan[::-1]  # turn so the top's corners wind anticlockwise seen from above
    top = np.array([(x, y_of(x, z), z) for x, z in plan])
    bot = top - [0, thick, 0]
    centre = (top.mean(0) + bot.mean(0)) / 2
    polygon(part, np.eye(4), top, col, outward=centre)
    polygon(part, np.eye(4), bot[::-1], L("boards", 0.5) if under is None else under, outward=centre)
    k = len(plan)
    for i in range(k):
        j = (i + 1) % k
        polygon(part, np.eye(4), [bot[i], bot[j], top[j], top[i]], edge, outward=centre)


def yaw_box(part: Part, x: float, z: float, yaw: float, size, y0: float, col, c: float = 0.08, **kw) -> np.ndarray:
    """A box of `size` standing at (x, y0, z), turned `yaw` about Y."""
    m = T(x, y0 + size[1] / 2, z) @ Ry(yaw)
    block(part, m, size, col, c, **kw)
    return m


# ------------------------------------------------------------------ timber and fences


def post(part: Part, x: float, z: float, y0: float, y1: float, w: float, rng: np.random.Generator,
         d: float | None = None) -> None:
    """An upright timber with chamfered edges."""
    d = w if d is None else d
    block(part, T(x, (y0 + y1) / 2, z), (w, y1 - y0, d), jit(rng, TIMBER), c=0.1)


def timber(part: Part, p0, p1, w: float, d: float, rng: np.random.Generator, up=(0.0, 1.0, 0.0), col=None) -> None:
    beam(part, p0, p1, w, d, jit(rng, TIMBER if col is None else col), c=0.09, up=up)


def knee(part: Part, corner, down, along, length: float, w: float, rng: np.random.Generator) -> None:
    """A diagonal brace in the corner where a post meets the beam above:
    `corner` is that corner (on the post's face, under the beam), `down`
    the post's direction from it, `along` the beam's; both unit."""
    corner, down, along = np.asarray(corner, float), np.asarray(down, float), np.asarray(along, float)
    a = corner + down * length - along * 0.12
    b = corner + along * length + down * -0.12
    side = np.cross(along, down)
    timber(part, a, b, w, w, rng, up=np.cross(side, b - a))


def fence(part: Part, p0, p1, h: float, rng: np.random.Generator, every: float = 2.6,
          ends: tuple[bool, bool] = (False, False)) -> None:
    """A wooden railing from p0 to p1 (its foot): square posts with caps
    and two rails; `ends`: whether its (first, last) post is a square
    stone one with a cap, as the sheets' fences have."""
    p0, p1 = np.asarray(p0, float), np.asarray(p1, float)
    length = float(np.linalg.norm(p1 - p0))
    n = max(1, int(round(length / every)))
    d = (p1 - p0) / length
    for k in range(n + 1):
        p = p0 + d * (length * k / n)
        if (k == 0 and ends[0]) or (k == n and ends[1]):
            block(part, T(p[0], p[1] + (h + 0.5) / 2, p[2]), (0.9, h + 0.5, 0.9), jit(rng, STONE), c=0.1,
                  skip=("y-",))
            block(part, T(p[0], p[1] + h + 0.65, p[2]), (1.1, 0.3, 1.1), L("block", 0.85), c=0.06)
            continue
        block(part, T(p[0], p[1] + h / 2 + 0.1, p[2]), (0.36, h + 0.2, 0.36), jit(rng, TIMBER), c=0.06,
              skip=("y-",))
        block(part, T(p[0], p[1] + h + 0.26, p[2]), (0.46, 0.12, 0.46), L("timber", 0.7), c=0.03)
    for y in (h * 0.38, h * 0.84):
        timber(part, p0 + [0, y, 0], p1 + [0, y, 0], 0.18, 0.24, rng)


def gable_roof(part: Part, x0: float, x1: float, zc: float, half: float, y_eave: float, rise: float,
               over: float = 0.9, thick: float = 0.5) -> float:
    """A tiled gable roof over x0..x1, its ridge along X at zc, its eaves
    at zc +- half on y_eave (the roof's underside there). Returns the
    ridge's top."""
    slope = rise / half
    ridge = y_eave + rise + thick
    for s in (-1, 1):
        za, zb = sorted((zc, zc + s * (half + over)))
        plan = [(x0 - over, za), (x1 + over, za), (x1 + over, zb), (x0 - over, zb)]
        sloped(part, plan, lambda x, z: ridge - abs(z - zc) * slope, thick, ROOF, L("timber", 0.7))
    beam(part, (x0 - over - 0.2, ridge + 0.05, zc), (x1 + over + 0.2, ridge + 0.05, zc), 0.9, 0.5, L("roof", 0.75),
         c=0.12)
    return ridge + 0.3


def voussoir_arch(part: Part, m: np.ndarray, span: float, ring: float, depth: float, rise_base: float,
                  rng: np.random.Generator, n: int = 11) -> None:
    """A round arch of wedge stones in the XY plane of m (its foot's middle
    at m), springing at height rise_base, `ring` deep radially, `depth`
    thick along Z."""
    r0 = span / 2
    r1 = r0 + ring
    gap = 0.03
    for k in range(n):
        a0 = np.pi * k / n + gap / r1
        a1 = np.pi * (k + 1) / n - gap / r1
        pts = [(r0 * np.cos(a0), rise_base + r0 * np.sin(a0)), (r1 * np.cos(a0), rise_base + r1 * np.sin(a0)),
               (r1 * np.cos(a1), rise_base + r1 * np.sin(a1)), (r0 * np.cos(a1), rise_base + r0 * np.sin(a1))]
        kit.slab(part, m, pts, depth, jit(rng, STONE, 0.1), c=0.06)


def scatter(kinds: list[str], spots, y: float, rng: np.random.Generator, scale=(0.8, 1.2)) -> None:
    """Small things (tufts, flowers, rocks) at `spots`, no colliders."""
    for k, (x, z) in enumerate(spots):
        prop(kinds[k % len(kinds)], x, y, z, yaw=float(rng.uniform(0, 360)), scale=float(rng.uniform(*scale)))


# ------------------------------------------------------------------ the square


def rect(part: Part, x0: float, x1: float, z0: float, z1: float, y: float, col) -> None:
    flat(part, [(x0, z0), (x1, z0), (x1, z1), (x0, z1)], y, col)


def rect_minus(x0: float, x1: float, z0: float, z1: float, hole) -> list[tuple[float, float, float, float]]:
    """The rectangle x0..x1, z0..z1 less the rectangle `hole` (inside it), as
    up to four rectangles."""
    hx0, hx1, hz0, hz1 = hole
    out = [(x0, x1, z0, hz0), (x0, x1, hz1, z1), (x0, hx0, hz0, hz1), (hx1, x1, hz0, hz1)]
    return [r for r in out if r[1] - r[0] > 1e-6 and r[3] - r[2] > 1e-6]


def basin(part: Part, x0: float, x1: float, z0: float, z1: float, top: float, depth: float,
          open_sides: tuple[str, ...] = ()) -> None:
    """A pool's bed sunk `depth` below the ground at `top`: soil at its
    bottom, earth banks round it facing in (not on `open_sides`: "z-", ...),
    a collider under it and unseen walls at its edge to keep players out."""
    bottom = top - depth
    rect(part, x0, x1, z0, z1, bottom, SOIL)
    sides = {"x-": ((x0, z0), (x0, z1)), "x+": ((x1, z1), (x1, z0)), "z-": ((x1, z0), (x0, z0)),
             "z+": ((x0, z1), (x1, z1))}
    mid = ((x0 + x1) / 2, (z0 + z1) / 2)
    for name, (a, b) in sides.items():
        if name in open_sides:
            continue
        q = [(a[0], bottom, a[1]), (b[0], bottom, b[1]), (b[0], top, b[1]), (a[0], top, a[1])]
        polygon(part, np.eye(4), q, L("dirt", 0.85), outward=(mid[0], top, mid[1]))
    collide((x0, bottom - 2.0, z0), (x1, bottom, z1), "soil")
    for name, lo, hi in (("x-", (x0, bottom, z0), (x0 + 0.5, top + 8.0, z1)),
                         ("x+", (x1 - 0.5, bottom, z0), (x1, top + 8.0, z1)),
                         ("z-", (x0 + 0.5, bottom, z0), (x1 - 0.5, top + 8.0, z0 + 0.5)),
                         ("z+", (x0 + 0.5, bottom, z1 - 0.5), (x1 - 0.5, top + 8.0, z1))):
        collide(lo, hi, "hidden")


def ground() -> None:
    sc = P.scene
    body = sc.part("Ground")
    x0, x1, z0, z1 = PLAT
    E = 2.0  # the paving runs this far under the cliffs' feet
    with tiles(1.6):
        # the slab everything stands on; its south face a retaining wall
        # above the meadow
        block(body, T(0, (LOW - 2) / 2, z1 - 3.95), (2 * MEADOW_X, -(LOW - 2), 8), MOSS, c=0.0,
              skip=("y+", "y-", "x-", "x+", "z-"))
    collide((-WORLD_X, LOW - 2, NORTH_END), (WORLD_X, 0, z1), "paving")
    # the cobbles, the slab roads between, the ring over the middle
    for s in (-1, 1):
        a, b = sorted((s * ROAD, s * (x1 + E)))
        rect(body, a, b, z0, z1, 0.0, COBBLE)
        a, b = sorted((s * (VALLEY_X - E), s * (x1 + E)))
        rect(body, a, b, z0 - E, z0, 0.0, COBBLE)
    rect(body, -ROAD, ROAD, z0, -RING_IN, 0.0, SLAB)
    rect(body, -ROAD, ROAD, RING_IN, z1, 0.0, SLAB)
    # curbs along the roads, studs on them
    for s in (-1, 1):
        for za, zb in ((z0, -RING_R - 0.2), (RING_R + 0.2, z1)):
            box(body, (s * ROAD - 0.5, 0, za), (s * ROAD + 0.5, 0.22, zb), L("slab", 0.8), c=0.05, skip=("y-",))
            n = int((zb - za) // 4)
            for k in range(n):
                glow((s * ROAD, 0.22 + 0.22, za + (zb - za) * (k + 0.5) / n), 0.44, "stud")
    # the gate's apron, the road on through the valley to the lake, grass
    # either side
    rect(body, -ROAD, ROAD, VALLEY_END, z0, 0.0, SLAB)
    for s in (-1, 1):
        a, b = sorted((s * ROAD, s * (VALLEY_X - E)))
        rect(body, a, b, GATE_Z[0], z0, 0.0, COBBLE)
        a, b = sorted((s * ROAD, s * (VALLEY_X + E)))
        rect(body, a, b, VALLEY_END, GATE_Z[0], 0.0, GRASS)
    collide((-VALLEY_X, LOW - 2, VALLEY_END), (VALLEY_X, 0, NORTH_END), "grass")
    # round the lake: grass, the road's end, the water's bed
    lx, lz = LAKE
    wx, wz = WATER
    for a, b, c, d in rect_minus(-lx - E, lx + E, lz - E, VALLEY_END, (-wx, wx, lz - E, wz)):
        rect(body, a, b, c, d, 0.0, GRASS)
    for a, b, c, d in rect_minus(-lx, lx, lz, VALLEY_END, (-wx, wx, lz, wz)):
        collide((a, LOW - 2, c), (b, 0, d), "grass")
    basin(body, -wx, wx, lz, wz, 0.0, 3.0, open_sides=("z-",))
    # the meadow below the south edge, round its pond
    with tiles(1.5):
        for a, b, c, d in rect_minus(-MEADOW_X - E, MEADOW_X + E, z1, MEADOW_END + E, POND):
            rect(body, a, b, c, d, LOW, MEADOW)
    for a, b, c, d in rect_minus(-MEADOW_X, MEADOW_X, z1, MEADOW_END, POND):
        collide((a, LOW - 4, c), (b, LOW, d), "grass")
    basin(body, *POND, LOW, 2.5)
    # unseen walls where the mountains stand round the meadow, the valley
    # and the lake, far higher than anyone jumps
    up = 300.0
    for lo, hi in (((-MEADOW_X, LOW, MEADOW_END), (MEADOW_X, up, MEADOW_END + 2)),
                   ((-MEADOW_X - 2, LOW, z1), (-MEADOW_X, up, MEADOW_END + 2)),
                   ((MEADOW_X, LOW, z1), (MEADOW_X + 2, up, MEADOW_END + 2)),
                   ((-VALLEY_X - 2, 0, VALLEY_END), (-VALLEY_X, up, NORTH_END)),
                   ((VALLEY_X, 0, VALLEY_END), (VALLEY_X + 2, up, NORTH_END)),
                   ((-lx - 2, 0, lz - 2), (-lx, up, VALLEY_END)),
                   ((lx, 0, lz - 2), (lx + 2, up, VALLEY_END)),
                   ((-lx, 0, lz - 2), (lx, up, lz)),
                   ((-lx, 0, VALLEY_END - 2), (-VALLEY_X - 2, up, VALLEY_END)),
                   ((VALLEY_X + 2, 0, VALLEY_END - 2), (lx, up, VALLEY_END))):
        collide(lo, hi, "hidden")


def ring() -> None:
    part = P.scene.part("Ring")
    rng = np.random.default_rng(3)
    # the cobbled field, the pale slab band round its edge, light tiles
    # lying across the band, one in the middle of every other segment (the
    # band's edges run straight there, square to the tile), every third
    # with a light
    disc(part, RING_IN, DISC_TOP, RING_SEG, COBBLE)
    annulus(part, RING_IN, RING_R, RING_TOP, RING_SEG, SLAB)
    wall_ring(part, RING_IN, DISC_TOP, RING_TOP, RING_SEG, L("slab", 0.85), inward=True)
    wall_ring(part, RING_R, 0.0, RING_TOP, RING_SEG, L("slab", 0.8))
    collide_at(T(0, RING_TOP / 2, 0) @ Rz(90), (RING_TOP, 2 * RING_R, 2 * RING_R), "ring", shape="cylinder")
    margin, width, thick = RING_TILE
    half = np.pi / RING_SEG
    near, far = RING_IN * np.cos(half) + margin, RING_R * np.cos(half) - margin
    assert width < 2 * RING_IN * np.sin(half) - 2 * margin
    for k in range(RING_SEG // 2):
        a = (2 * k + 0.5) * 360 / RING_SEG
        r = (near + far) / 2
        m = T(r * np.cos(np.radians(a)), RING_TOP + thick / 2, r * np.sin(np.radians(a))) @ Ry(-a)
        light = {"range": 9.0, "brightness": 0.7, "color": "#FFD9A0"} if k % 3 == 0 else None
        light_tile(m, (far - near, thick, width), light)
    # the dais: slabs in a stone curb, a step down on the south
    with tiles(0.8):
        disc(part, DAIS_R, DAIS_TOP, 64, SLAB)
    wall_ring(part, DAIS_R, RING_TOP - 0.05, DAIS_TOP, 64, STONE)
    annulus(part, DAIS_R - 0.7, DAIS_R, DAIS_TOP + 0.002, 64, L("block", 0.9))
    collide_at(T(0, (RING_TOP + DAIS_TOP) / 2, 0) @ Rz(90), (DAIS_TOP - RING_TOP, 2 * DAIS_R, 2 * DAIS_R), "plinth",
               shape="cylinder")
    step = (RING_TOP + DAIS_TOP) / 2
    box(part, (-4.5, RING_TOP - 0.05, 14.2), (4.5, step, 17.2), L("block", 0.95), c=0.08, skip=("y-",))
    collide((-4.5, RING_TOP, DAIS_R), (4.5, step, 17.2), "plinth")
    # the plinth: three octagonal tiers, the golden hammer leaning out of it
    tiers = [(7.0, DAIS_TOP, DAIS_TOP + 1.3), (5.6, DAIS_TOP + 1.3, DAIS_TOP + 2.6), (4.2, DAIS_TOP + 2.6, DAIS_TOP + 3.9)]
    for k, (r, y0, y1) in enumerate(tiers):
        with tiles(0.45):
            tier(part, r, y0, y1, jit(rng, WALL if k % 2 == 0 else STONE, 0.05))
        collide_at(T(0, (y0 + y1) / 2, 0) @ Rz(90), (y1 - y0, 2 * r * np.cos(np.radians(22.5)),
                                                    2 * r * np.cos(np.radians(22.5))), "plinth", shape="cylinder")
    top = DAIS_TOP + 3.9
    lean = Rz(-24) @ Ry(-20)
    m = prop("statue", 0, top - 0.35, 0, yaw=0, turn=lean, scale=STATUE_SCALE)
    head = apply(m, [0, 10.9 * STATUE_SCALE, 0])
    glow(head, 1.0, "hidden", STATUE_LIGHT)
    P.sparkles.append([float(v) for v in head])
    # curved planters round the plinth (gaps: the step south, the banners
    # north, east and west), bushes and flowers in them
    r0, r1, ph = PLANTER
    plants = ["flowerBush", "bush", "pinkBush", "flowerBush"]
    for i, (a0, a1) in enumerate(((18.0, 72.0), (108.0, 162.0), (198.0, 248.0), (292.0, 342.0))):
        n = 7
        da = (a1 - a0) / n
        for k in range(n):
            a = np.radians(a0 + da * (k + 0.5))
            yaw = 90 - np.degrees(a)  # its X along the arc
            for r, thick in ((r1 - 0.25, 0.5), (r0 + 0.25, 0.5)):
                chord = 2 * r * np.sin(np.radians(da) / 2) + 0.06
                yaw_box(part, r * np.cos(a), r * np.sin(a), yaw, (chord, ph, thick), DAIS_TOP,
                        jit(rng, PLANKS, 0.06), c=0.06)
            # the rim's caps and the soil between
            for r in (r1 - 0.25, r0 + 0.25):
                chord = 2 * r * np.sin(np.radians(da) / 2) + 0.06
                yaw_box(part, r * np.cos(a), r * np.sin(a), yaw, (chord, 0.14, 0.66), DAIS_TOP + ph,
                        L("timber", 0.8), c=0.04)
            a_lo, a_hi = np.radians(a0 + da * k), np.radians(a0 + da * (k + 1))
            ri, ro = r0 + 0.5, r1 - 0.5
            flat(part, [(ri * np.cos(a_lo), ri * np.sin(a_lo)), (ro * np.cos(a_lo), ro * np.sin(a_lo)),
                        (ro * np.cos(a_hi), ro * np.sin(a_hi)), (ri * np.cos(a_hi), ri * np.sin(a_hi))],
                 DAIS_TOP + ph - 0.2, SOIL)
            # its collider: as long as the inner chord, so neighbours meet
            # but don't overlap
            chord = 2 * r0 * np.sin(np.radians(da) / 2)
            rm = (r0 + r1) / 2
            collide_at(T(rm * np.cos(a), DAIS_TOP + ph / 2, rm * np.sin(a)) @ Ry(yaw), (chord, ph, r1 - r0), "timber")
            pid = plants[(i + k) % len(plants)]
            prop(pid, rm * np.cos(a), DAIS_TOP + ph - 0.2, rm * np.sin(a), yaw=yaw + rng.uniform(-20, 20),
                 scale=0.58)
    for a in (258.0, 282.0):
        r = (r0 + r1) / 2
        x, z = r * np.cos(np.radians(a)), r * np.sin(np.radians(a))
        prop("bannerPole", x, DAIS_TOP, z, yaw=0, hit="pole", look="iron")
    for a in (0.0, 180.0):
        r = (r0 + r1) / 2
        x, z = r * np.cos(np.radians(a)), r * np.sin(np.radians(a))
        prop("lantern_small", x, DAIS_TOP, z, yaw=45)


# ------------------------------------------------------------------ stalls


def stall(index: int, cx: float, cz: float, o: int) -> None:
    """Stall `index`: u runs toward its outer side (o: -1 west, 1 east), v
    toward its front (south)."""
    part = P.scene.part(f"Stall{index}")
    rng = np.random.default_rng(100 + index)
    W, D = STALL_W / 2, STALL_D / 2

    def X(u: float) -> float:
        return cx + o * u

    def Z(v: float) -> float:
        return cz + v

    def ubox(u0, u1, y0, y1, v0, v1, col, c=0.08, **kw):
        xa, xb = sorted((X(u0), X(u1)))
        box(part, (xa, y0, Z(v0)), (xb, y1, Z(v1)), col, c, **kw)

    def ucollide(u0, u1, y0, y1, v0, v1, look, cover="env"):
        xa, xb = sorted((X(u0), X(u1)))
        collide((xa, y0, Z(v0)), (xb, y1, Z(v1)), look, cover)

    def P3(u, y, v):
        return np.array([X(u), y, Z(v)])

    def put(pid, u, y, v, yaw=0.0, **kw):
        return prop(pid, X(u), y, Z(v), yaw=yaw, **kw)

    HI, LO_ = 11.6, 8.2  # the beams' undersides along the high and low edges
    back_v, front_v = -D + 0.6, -6.6
    in_u = W - 8.6  # the outer roof's low edge
    face_v = -D + 1.2  # the back wall's face
    # the floor: pink slabs on a low stone kerb
    with tiles(0.7):
        ubox(-W, W, 0.0, FLOOR, -D, D, STONE, c=0.05, skip=("y-",), top=SLAB)
    ucollide(-W, W, 0, FLOOR, -D, D, "stallFloor")
    # the stone back wall up to the beam, low walls on the outer side and
    # the inner side's back end, timber caps on the low ones
    ubox(-W, W, FLOOR, HI, -D, face_v, jit(rng, WALL, 0.05), c=0.12)
    ucollide(-W, W, FLOOR, HI, -D, face_v, "wallStone")
    for u0, u1, v0, v1 in ((W - 1.2, W, face_v, D), (-W, -W + 1.2, face_v, -7.0)):
        ubox(u0, u1, FLOOR, 3.4, v0, v1, jit(rng, WALL, 0.05), c=0.1)
        ucollide(u0, u1, FLOOR, 3.4, v0, v1, "wallStone")
        ubox(u0 - 0.1, u1 + 0.1, 3.4, 3.75, v0, v1 + 0.1, L("timber", 0.7), c=0.06)
    # the frame: posts before the back wall, on the outer wall and along
    # the roofs' low edges, beams, knee braces
    for u in (-W + 1.6, -7.2, 7.2):
        post(part, X(u), Z(face_v + 0.4), FLOOR, HI, 0.8, rng)
        ucollide(u - 0.4, u + 0.4, FLOOR, HI, face_v, face_v + 0.8, "timber")
    for v in (-0.5, D - 0.6):
        post(part, X(W - 0.6), Z(v), 3.75, HI, 0.8, rng)
    posts_lo = [(-W + 0.6, front_v), (-7.2, front_v), (7.2, front_v), (in_u, front_v), (in_u, 4.0), (in_u, D - 0.6)]
    for u, v in posts_lo:
        post(part, X(u), Z(v), FLOOR, LO_, 0.8, rng)
        if u != -W + 0.6 and v != D - 0.6:
            ucollide(u - 0.4, u + 0.4, FLOOR, LO_, v - 0.4, v + 0.4, "timber")
    timber(part, P3(-W - 0.4, HI + 0.35, back_v), P3(W + 0.4, HI + 0.35, back_v), 0.8, 0.7, rng)
    timber(part, P3(W - 0.6, HI + 0.35, -D - 0.4), P3(W - 0.6, HI + 0.35, D + 0.4), 0.8, 0.7, rng)
    timber(part, P3(-W - 0.4, LO_ + 0.35, front_v), P3(in_u + 0.4, LO_ + 0.35, front_v), 0.8, 0.7, rng)
    timber(part, P3(in_u, LO_ + 0.35, front_v - 0.4), P3(in_u, LO_ + 0.35, D + 0.4), 0.8, 0.7, rng)
    for u, v in posts_lo:
        if v == front_v:
            for du in (-1, 1):
                if -W + 1 < u + du * 2 < in_u:
                    knee(part, P3(u + du * 0.4, LO_, v), (0.0, -1.0, 0.0), (o * du, 0.0, 0.0), 1.8, 0.4, rng)
        else:
            for dv in (-1, 1):
                if front_v + 1 < v + dv * 2 < D - 1:
                    knee(part, P3(u, LO_, v + dv * 0.4), (0.0, -1.0, 0.0), (0.0, 0.0, float(dv)), 1.8, 0.4, rng)
    # the lean-to roofs: tiled planes over the beams, meeting in a hip
    slope = (HI - LO_) / (front_v - back_v)  # height lost per stud toward the front

    def y_back(x, z):
        v = z - cz
        return LO_ + 0.7 + 0.08 - (v - front_v) * slope

    def y_side(x, z):
        u = (x - cx) * o
        return LO_ + 0.7 + 0.08 + (u - in_u) * slope

    over = 1.1
    hip_v = lambda u: front_v - (u - in_u)  # noqa: E731  where the two roofs meet
    back_plan = [(-W - over, -D - over), (-W - over, front_v + over), (in_u - over, front_v + over),
                 (W + over, hip_v(W + over))]
    back_plan = [(X(u), Z(v)) for u, v in back_plan]
    side_plan = [(in_u - over, front_v + over), (in_u - over, D + over), (W + over, D + over), (W + over, hip_v(W + over))]
    side_plan = [(X(u), Z(v)) for u, v in side_plan]
    rim = L("timber", 0.62)
    sloped(part, back_plan, y_back, 0.5, ROOF, rim)
    sloped(part, side_plan, y_side, 0.5, ROOF, rim)
    # ridge caps along the high edges, the hip's
    yr = y_back(0, Z(-D - over)) + 0.12
    beam(part, P3(-W - over, yr, -D - over + 0.45), P3(W + over, yr, -D - over + 0.45), 0.9, 0.5, L("roof", 0.72),
         c=0.12)
    yr = y_side(X(W + over), 0) + 0.12
    beam(part, P3(W + over - 0.45, yr, -D - over), P3(W + over - 0.45, yr, D + over), 0.9, 0.5, L("roof", 0.72),
         c=0.12)
    a = P3(in_u - over, y_back(0, Z(front_v + over)) + 0.1, front_v + over)
    b = P3(W + over, y_back(0, Z(hip_v(W + over))) + 0.1, hip_v(W + over))
    beam(part, a, b, 0.7, 0.4, L("roof", 0.72), c=0.1)
    # the back roof's open inner end: boards in the triangle under it
    tri = [(back_v, HI + 0.7), (front_v, LO_ + 0.7), (back_v, LO_ + 0.7)]
    m = T(X(-W + 0.6), 0, 0) @ Ry(90)
    kit.slab(part, m, [(-(Z(v)), y) for v, y in tri], 0.3, L("boards", 0.7), c=0.04)
    # the name board on the back roof, its face toward +Z
    sign_v = -D + 0.2
    sign_y = y_back(0, Z(sign_v - 0.45)) + 0.05
    sm = put("signBoard", 0, sign_y, sign_v)
    face = PROPS["signBoard"]["face"]
    # turned so its Front (-Z, where the game hangs the owner's name) faces +Z
    sign = {"size": face["size"], "m": sm @ T(face["centre"][0], face["centre"][1], 0.31) @ Ry(180)}
    # the forge in the back outer corner, the anvil on its stump before it,
    # bellows against the outer wall, coal
    forge_u, forge_v = W - 1.2 - 3.6, face_v + 2.4
    put("forge", forge_u, FLOOR, forge_v, look="brick",
        boxes=[((-3.4, 0, -2.4), (3.4, 8.65, 0.0)), ((-3.4, 0, 0.0), (-0.95, 8.65, 2.4)),
               ((0.95, 0, 0.0), (3.4, 8.65, 2.4)), ((-0.95, 2.4, 0.0), (0.95, 8.65, 2.4))])
    put("anvil", forge_u - 0.4, FLOOR, -5.5, yaw=0, hit="box", look="iron")
    put("bellows", W - 1.2 - 0.95, FLOOR, face_v + 4.8 + 2.5, yaw=90, hit="box", look="timber")
    put("coalBucket", forge_u - 4.2, FLOOR, -5.0, hit="box", look="iron")
    put("coalCrate", forge_u - 5.2, FLOOR, face_v + 5.4, yaw=8 * o, hit="box")
    # along the back wall: crates, a barrel, a chest under a banner, the
    # tool rack, the workbench, a shelf
    put("crate", -W + 3.4, FLOOR, face_v + 2.4, yaw=6, hit="box")
    put("crateSmall", -W + 3.3, FLOOR + 2.6, face_v + 2.3, yaw=-14)
    put("barrel", -W + 6.4, FLOOR, face_v + 1.9, hit="box", look="timber")
    put("chest", -11.5, FLOOR, face_v + 1.12, hit="box")
    put("wallBanner", -11.5, FLOOR + 3.1, face_v + 0.18)
    put("toolRack", -3.6, FLOOR, face_v + 1.6, hit="box", look="timber")
    put("workbench", 3.2, FLOOR, face_v + 1.95, hit="box", look="timber")
    put("shelf", 10.0, FLOOR, face_v + 0.7, hit="box", look="timber")
    # a banner hung off the front beam, lanterns along the low beams
    put("wallBanner", -14.0, LO_ + 0.6 - 5.77 * 0.62, front_v + 0.4 + 0.12, scale=0.62)
    hang = LO_ - size_of("hangLantern")[1]
    for u in (-18.5, -3.0, 4.5):
        put("hangLantern", u, hang, front_v)
    for v in (0.5, 9.5):
        put("hangLantern", in_u, hang, v)
    # the plank with its nail in the middle, the big hammer standing by it
    put("plankPile", -3.0, FLOOR, 4.0, hit="box", look="plank")
    put("bigHammer", 5.4, FLOOR, 4.0, yaw=0 if o > 0 else 180, turn=Rz(-72), rest=True)
    # logs, sacks, ore and a barrel along the outer wall
    put("logRack", W - 1.2 - 1.3, FLOOR, 3.0, yaw=90, hit="box", look="timber")
    put("sack", W - 2.3, FLOOR, 7.6, yaw=20)
    put("oreGold", W - 2.4, FLOOR, 9.8, yaw=90)
    put("barrel", W - 2.6, FLOOR, 12.4, hit="box", look="timber")
    put("oreGems", -W + 4.0, FLOOR, D - 2.0, yaw=10)
    # fences: the front, and the inner side with a gap to come in by,
    # stone posts at their ends
    stone = (True, True)
    fence(part, P3(-W + 0.3, 0.0, D - 0.3), P3(W - 1.6, 0.0, D - 0.3), 2.3, rng, ends=stone)
    ucollide(-W, W - 1.2, FLOOR, 2.7, D - 0.5, D - 0.1, "timber")
    door0, door1 = 0.5, 7.5
    fence(part, P3(-W + 0.3, 0.0, front_v + 0.9), P3(-W + 0.3, 0.0, door0), 2.3, rng, ends=stone)
    fence(part, P3(-W + 0.3, 0.0, door1), P3(-W + 0.3, 0.0, D - 0.3), 2.3, rng, ends=(True, False))
    ucollide(-W, -W + 0.6, FLOOR, 2.7, front_v + 0.4, door0, "timber")
    ucollide(-W, -W + 0.6, FLOOR, 2.7, door1, D - 0.5, "timber")
    # a gallows lamp outside, its lantern over the way in
    put("hangingLamp", -W - 1.6, 0.0, -2.0, yaw=-90, look="iron",
        boxes=[((-1.82, 0, -0.65), (-0.52, 8.6, 0.65))])
    xa, xb = sorted((X(-W), X(-W + 0.6)))
    door = {"size": [xb - xa, 2.6, door1 - door0], "m": T((xa + xb) / 2, FLOOR + 1.3, Z((door0 + door1) / 2))}
    inward = np.array([-o, 0.0, 0.0])
    at = np.array([X(-W - 2.0), 0.0, Z((door0 + door1) / 2)])
    P.stalls.append({"frame": look_at(np.array([cx, 0.0, cz]), np.array([cx, 0.0, cz]) + inward),
                     "arrive": look_at(at, np.array([0.0, 0.0, 0.0])), "sign": sign, "door": door})


def look_at(at: np.ndarray, target: np.ndarray) -> np.ndarray:
    """A frame at `at` whose -Z looks toward target (level)."""
    f = target - at
    f[1] = 0
    f /= np.linalg.norm(f)
    z = -f
    x = np.cross([0.0, 1.0, 0.0], z)
    x /= np.linalg.norm(x)
    m = np.eye(4)
    m[:3, 0], m[:3, 1], m[:3, 2], m[:3, 3] = x, [0, 1, 0], z, at
    return m


# ------------------------------------------------------------------ north: lawns, gate


def lawn_box(part: Part, xa: float, xb: float, z0: float, z1: float, top: float) -> None:
    box(part, (xa, 0, z0), (xb, top, z1), STONE, c=0.08, top=GRASS, skip=("y-",))
    collide((xa, 0, z0), (xb, top, z1), "grass")


def lawns() -> None:
    part = P.scene.part("Lawns")
    rng = np.random.default_rng(5)
    a, b, z0, z1 = LAWN
    mid = (z0 + z1) / 2
    for s in (-1, 1):
        xa, xb = sorted((s * a, s * b))
        lawn_box(part, xa, xb, z0, z1, LAWN_TOP)
        prop("treeGreen", s * (a + b) / 2, LAWN_TOP, mid, yaw=30 * s, hit="trunk")
        for z in (mid + 9.0, mid - 9.0):
            prop("bench", s * (a + 2.6), LAWN_TOP, z, yaw=-s * 90, hit="box", look="timber")
        for z in (z1 - 2.5, z0 + 2.5):
            prop("lampPost", s * (a + 1.6), LAWN_TOP, z, hit="pole", look="iron")
        for z in (z1 - 4.0, z1 - 11.4, z0 + 11.4, z0 + 4.0):
            prop("hedge", s * (b - 1.7), LAWN_TOP, z, yaw=90, hit="box", look="grass")
        prop("flowerBush", s * (a + 5.0), LAWN_TOP, z1 - 5.5, yaw=s * 15, scale=0.8)
        prop("pinkBush", s * (a + 6.5), LAWN_TOP, z0 + 7.0, yaw=s * 40, scale=0.8)
        spots = [(s * float(rng.uniform(a + 3.5, b - 4.5)), float(rng.uniform(z0 + 2, z1 - 2))) for _ in range(20)]
        spots = [(x, z) for x, z in spots
                 if abs(z - mid) > 4.5 and abs(z - mid - 9) > 3.6 and abs(z - mid + 9) > 3.6]
        scatter(["grassTuft", "flowers", "grassTuft"], spots, LAWN_TOP, rng)


def gate() -> None:
    part = P.scene.part("Gate")
    rng = np.random.default_rng(7)
    gz0, gz1 = GATE_Z
    zc = (gz0 + gz1) / 2
    with tiles(1.3):
        # the gatehouse: piers either side of a round arch, a tiled roof
        for s in (-1, 1):
            xa, xb = sorted((s * 5.0, s * 9.0))
            box(part, (xa, 0, gz0), (xb, 20.0, gz1), WALL, c=0.12)
            collide((xa, 0, gz0), (xb, 20.0, gz1), "wallStone")
        box(part, (-5.0, 10.0, gz0), (5.0, 20.0, gz1), WALL, c=0.0, skip=("x-", "x+"))
        collide((-5.0, 9.0, gz0), (5.0, 20.0, gz1), "wallStone")
        for s in (-1, 1):
            xa, xb = sorted((s * 3.2, s * 5.0))
            collide((xa, 5.0, gz0), (xb, 9.0, gz1), "wallStone")
    # the spandrels between the arch and the lintel
    n = 8
    for k in range(n):
        for s in (-1, 1):
            a0, a1 = np.pi / 2 * k / n, np.pi / 2 * (k + 1) / n
            p0 = (s * 5.0 * np.cos(a0), 5.0 + 5.0 * np.sin(a0))
            p1 = (s * 5.0 * np.cos(a1), 5.0 + 5.0 * np.sin(a1))
            kit.prism(part, T(0, 0, zc), [p0, p1, (p1[0], 10.0), (p0[0], 10.0)], gz1 - gz0, WALL, c=0.0)
    voussoir_arch(part, T(0, 0, zc), 10.0, 1.1, gz1 - gz0 + 0.5, 5.0, rng, n=11)
    # a stone cornice under the roof, the roof over it
    box(part, (-9.6, 20.0, gz0 - 0.6), (9.6, 20.8, gz1 + 0.6), L("block", 0.9), c=0.12)
    gable_roof(part, -9.6, 9.6, zc, (gz1 - gz0) / 2 + 0.6, 20.8, 4.0)
    # gable ends: stone triangles under the roof
    for s in (-1, 1):
        kit.prism(part, T(s * 9.3, 20.8, zc) @ Ry(90), [(-4.6, 0.0), (4.6, 0.0), (0.0, 4.0)], 0.6,
                  L("wall", 0.9), c=0.04)
    # the wall either side, crenellated, and the towers at its ends
    w0, w1 = WALL_Z
    tx0, tx1, tz0, tz1 = TOWER
    with tiles(1.3):
        for s in (-1, 1):
            xa, xb = sorted((s * 9.0, s * tx0))
            box(part, (xa, 0, w0), (xb, 11.0, w1), WALL, c=0.1)
            collide((xa, 0, w0), (xb, 11.0, w1), "wallStone")
            for k in range(6):
                mx = s * (10.4 + k * 2.75)
                box(part, (mx - 0.75, 11.0, w0 + 0.1), (mx + 0.75, 12.5, w1 - 0.1), jit(rng, STONE, 0.08),
                    c=0.1, skip=("y-",))
            xa, xb = sorted((s * tx0, s * tx1))
            box(part, (xa, 0, tz0), (xb, 16.0, tz1), WALL, c=0.12)
            collide((xa, 0, tz0), (xb, 16.0, tz1), "wallStone")
            box(part, (xa - 0.5, 16.0, tz0 - 0.5), (xb + 0.5, 17.0, tz1 + 0.5), L("block", 0.9), c=0.1)
            lathe(part, T((xa + xb) / 2, 17.0, (tz0 + tz1) / 2) @ Ry(45),
                  [(7.1, 0.0), (0.0, 5.0)], 4, ROOF, cap_bottom=True)
            # a slit window up each tower's front
            box(part, ((xa + xb) / 2 - 0.5, 9.0, tz1 - 0.02), ((xa + xb) / 2 + 0.5, 12.0, tz1 + 0.12),
                L("iron", 0.4), c=0.02)
    # banners: a big one over the arch, one on the wall either side, two
    # on poles before the piers; lamps either side of the way through
    prop("wallBanner", 0, 11.4, gz1 + 0.18, scale=1.35)
    for s in (-1, 1):
        prop("wallBanner", s * 17.0, 3.0, w1 + 0.18, scale=1.0)
        prop("bannerPole", s * 13.0, 0, gz1 + 1.2, hit="pole", look="iron")
        prop("lampPost", s * 10.6, 0, PLAT[2] + 2.5, hit="pole", look="iron")
    # trees down the valley beyond, lamps along its road
    for z, s, kind in ((-125, -1, "treeGreen"), (-140, 1, "treePine"), (-160, -1, "treePine"), (-178, 1, "treeGreen"),
                       (-196, -1, "treeBlossom"), (-212, 1, "treePine"), (-228, -1, "treeGreen"),
                       (-240, 1, "treeBlossom")):
        prop(kind, s * 24.0, 0, z, yaw=z * 7, hit="trunk")
    for z in (-150.0, -200.0, -248.0):
        for s in (-1, 1):
            prop("lampPost", s * 10.6, 0, z, hit="pole", look="iron")
    scatter(["bush", "rock", "grassTuft", "flowers"],
            [(s * x, z) for s in (-1, 1) for x, z in ((14, -118), (30, -150), (16, -186), (31, -205), (15, -232))],
            0.0, rng, scale=(0.7, 1.0))


# ------------------------------------------------------------------ cliffs, waterfalls


def cut(a: float, b: float, rng: np.random.Generator, keep: tuple[float, float] | None = None) -> list[tuple]:
    """[a, b] in pieces 10 to 18 long, (from, to, fixed): `keep` (if given,
    inside it) is a piece of its own, left as planned (a waterfall's)."""
    if keep is not None:
        return cut(a, keep[0], rng) + [(keep[0], keep[1], True)] + cut(keep[1], b, rng)
    out, x = [], a
    while b - x > 0.01:
        step = rng.uniform(10.0, 18.0)
        if b - x - step < 8.0:
            step = b - x
        out.append((x, x + step, False))
        x += step
    return out


def cliffs() -> None:
    """The stepped cliffs round the square: three tiers each side and north,
    each cut into blocks of their own height, the lowest tier's fronts set
    back a little here and there, grass on top."""
    part = P.scene.part("Cliffs")
    rng = np.random.default_rng(11)
    tones = [WALL, MOSS, WALL]
    falls = (FALLS_X[0] - 3.0, FALLS_X[1] + 3.0)
    pieces = []  # (x0, x1, z0, z1, top), east side; mirrored west
    for i, (xo, xi, zb, top) in enumerate(SIDE_TIERS):
        for za, zb2, _ in cut(zb, PLAT[3], rng):
            h = top + round(rng.uniform(-2.5, 2.5) * 2) / 2
            back = round(rng.choice([0.0, 0.0, 0.75, 1.5]), 2) if i == 0 else 0.0
            pieces.append((xi + back, xo, za, zb2, h, i))
    for i, (zo, zi, xo, top) in enumerate(NORTH_TIERS):
        for xa, xb, fixed in cut(VALLEY_X, xo, rng, keep=falls):
            h = top if fixed else top + round(rng.uniform(-2.5, 2.5) * 2) / 2
            back = 0.0 if fixed or i > 0 else round(rng.choice([0.0, 0.0, 0.75, 1.5]), 2)
            pieces.append((xa, xb, zo, zi - back, h, i))
    P.cliffs = []
    for x0, x1, z0, z1, top, i in pieces:
        for s in (-1, 1):
            xa, xb = sorted((s * x0, s * x1))
            look = tones[i % 3] if rng.uniform() < 0.7 else tones[(i + 1) % 3]
            with tiles(2.2):
                block(part, T((xa + xb) / 2, (top - 1.0) / 2, (z0 + z1) / 2), (xb - xa, top + 1.0, z1 - z0),
                      jit(rng, look, 0.1), c=0.3, top=GRASS, skip=("y-",))
            collide((xa, 0, z0), (xb, top, z1), "rock")
            P.cliffs.append((xa, xb, z0, z1, top))

    def top_at(x: float, z: float) -> float:
        for xa, xb, za, zb, top in P.cliffs:
            if xa <= x <= xb and za <= z <= zb:
                return top
        raise SystemExit(f"no cliff at {x}, {z}")

    # trees and bushes on the tiers: blossom and bushes on the first,
    # green trees on the second, pines on the third
    kinds = [["treeBlossom", "bush", "flowerBush", "treeBlossom", "pinkBush"],
             ["treeGreen", "treeBlossom", "bush", "treeGreen"], ["treePine", "treePine", "treeGreen"]]
    for i, ((xo, xi, zb, _), (zo, zi, nxo, _)) in enumerate(zip(SIDE_TIERS, NORTH_TIERS)):
        for s in (-1, 1):
            z = zb + 10.0
            k = 0
            while z < PLAT[3] - 6.0:
                x = s * ((xo + xi) / 2 + rng.uniform(-2.0, 2.0))
                kind = kinds[i][k % len(kinds[i])]
                prop(kind, x, top_at(x, z), z, yaw=float(rng.uniform(0, 360)),
                     scale=1.0 if "tree" in kind else 1.2)
                z += float(rng.uniform(18.0, 28.0))
                k += 1
            x = VALLEY_X + 8.0 + rng.uniform(0, 6)
            while x < nxo - 6.0:
                if not (falls[0] - 4.0 < x < falls[1] + 4.0):
                    zz = (zo + zi) / 2 + rng.uniform(-2.0, 2.0)
                    kind = kinds[i][k % len(kinds[i])]
                    prop(kind, s * x, top_at(s * x, zz), zz, yaw=float(rng.uniform(0, 360)),
                         scale=1.0 if "tree" in kind else 1.2)
                    k += 1
                x += float(rng.uniform(18.0, 28.0))
    # small things along the first tiers' tops
    edge = PLAT[1]
    for s in (-1, 1):
        for z in (-80.0, -44.0, -8.0, 30.0, 66.0):
            x = s * (edge + 3.5)
            pts = [(x, z), (x + s * 1.6, z + 2.4), (x, z + 5.0)]
            tops = {top_at(px, pz) for px, pz in pts}
            if len(tops) == 1:
                scatter(["grassTuft", "rock", "flowers"], pts, tops.pop(), rng)
        # banners on poles at the first tier's front
        for z in WALKS_Z:
            prop("bannerPole", s * (edge + 3.0), top_at(s * (edge + 3.0), z), z, yaw=-s * 90)
    # a violet lantern on the west cliff's front
    vx = -(edge + 2.2)
    vz = next((za + zb) / 2 for xa, xb, za, zb, _ in P.cliffs if xa <= vx <= xb and za <= 6.0 <= zb)
    prop("lantern_small", vx, top_at(vx, vz), vz, yaw=45, scale=1.3, shine="violet", light=VIOLET_LIGHT)
    # the waterfalls: down the second tier onto the first, across it, over
    # its edge into a pool behind the northern stalls
    n1z0, n1z1 = NORTH_TIERS[0][0], NORTH_TIERS[0][1]
    t1, t2 = NORTH_TIERS[0][3], NORTH_TIERS[1][3]
    for s in (-1, 1):
        xa, xb = sorted((s * FALLS_X[0], s * FALLS_X[1]))
        water((xa, t1 + 0.3, n1z0), (xb, t2, n1z0 + 0.4))
        water((xa, t1, n1z0), (xb, t1 + 0.3, n1z1))
        water((xa, 0.3, n1z1), (xb, t1, n1z1 + 0.4))
        pa, pb = sorted((s * (FALLS_X[0] - 3), s * (FALLS_X[1] + 3)))
        water((pa, 0.0, n1z1 + 0.4), (pb, 0.3, n1z1 + 8.0), foam=True)
        # the pool's stone rim (walked through: it is low)
        for lo, hi in (((pa - 0.6, 0, n1z1 + 0.4), (pa, 0.7, n1z1 + 8.6)),
                       ((pb, 0, n1z1 + 0.4), (pb + 0.6, 0.7, n1z1 + 8.6)),
                       ((pa, 0, n1z1 + 8.0), (pb, 0.7, n1z1 + 8.6))):
            box(part, lo, hi, STONE, c=0.08, skip=("y-",))


# ------------------------------------------------------------------ the mountains round it all


def heights() -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """The mountains on the GRID: (cell centres' x, z, heights, the nearest
    region's distance), heights nan where a region is."""
    nx, nz = int(round(2 * MOUNT_X / GRID)), int(round(2 * MOUNT_Z / GRID))
    xs = -MOUNT_X + GRID * (np.arange(nx) + 0.5)
    zs = -MOUNT_Z + GRID * (np.arange(nz) + 0.5)
    X, Z = np.meshgrid(xs, zs)
    occupied = np.zeros(X.shape, bool)
    dist, levels = [], []
    for x0, x1, z0, z1, level, _ in REGIONS:
        occupied |= (X > x0) & (X < x1) & (Z > z0) & (Z < z1)
        dx = np.maximum(np.maximum(x0 - X, X - x1), 0.0)
        dz = np.maximum(np.maximum(z0 - Z, Z - z1), 0.0)
        dist.append(np.hypot(dx, dz))
        levels.append(level)
    D = np.stack(dist)
    near = np.argmin(D, axis=0)
    d = D.min(axis=0)
    h = np.array(levels)[near] + STEP0 + STEP * np.floor(d / RUN)
    for di, level in zip(dist, levels):
        # at least STEP0 above any ground a cell touches
        h = np.where(di < GRID, np.maximum(h, level + STEP0), h)
    # peaks further out
    pts = np.column_stack([X.ravel(), np.zeros(X.size), Z.ravel()])
    n = (plaza_skin._vnoise(pts, 140.0, 7) * 0.7 + plaza_skin._vnoise(pts, 60.0, 8) * 0.3).reshape(X.shape)
    reach = np.clip((d - 50.0) / 180.0, 0.0, 1.0)
    h = h + STEP * np.floor(np.clip(n + 0.35, 0.0, None) * 5.0 * reach)
    h = np.round(h / 2.0) * 2.0
    h[occupied] = np.nan
    # the lake's falls: their cells as high as the falls' middle column, so
    # the water runs down a clean stair
    fx, fw = LAKE_FALLS
    for s in (-1, 1):
        cols = np.nonzero(np.abs(xs - s * fx) < fw)[0]
        middle = cols[np.argmin(np.abs(xs[cols] - s * fx))]
        rows = np.nonzero(zs < LAKE[1])[0]
        h[np.ix_(rows, cols)] = h[rows, middle][:, None]
    return xs, zs, h, d


def floor_of(x: float, z: float) -> float | None:
    """Where a mountain face toward the region at (x, z) starts, or None
    outside every region."""
    for x0, x1, z0, z1, _, start in REGIONS:
        if x0 < x < x1 and z0 < z < z1:
            return start
    return None


def mountains() -> None:
    """Columns of stone a grid cell wide with grass on top: the tops of one
    height merged into rectangles, the sides only where they show (above
    a lower neighbour, or from below the ground toward a region); none on
    the far outside, where no one looks from."""
    part = P.scene.part("Mountains")
    rng = np.random.default_rng(19)
    xs, zs, h, dist = heights()
    nz, nx = h.shape
    G = GRID
    tones = [WALL, WALL, MOSS, WALL]
    with tiles(3.0):
        done = np.isnan(h)
        for j in range(nz):
            for i in range(nx):
                if done[j, i]:
                    continue
                v = h[j, i]
                i1 = i
                while i1 + 1 < nx and not done[j, i1 + 1] and h[j, i1 + 1] == v:
                    i1 += 1
                j1 = j
                while j1 + 1 < nz and not done[j1 + 1, i:i1 + 1].any() and (h[j1 + 1, i:i1 + 1] == v).all():
                    j1 += 1
                done[j:j1 + 1, i:i1 + 1] = True
                rect(part, xs[i] - G / 2, xs[i1] + G / 2, zs[j] - G / 2, zs[j1] + G / 2, float(v),
                     jit(rng, GRASS, 0.12))

        # the sides: along each grid line, runs of cells showing the same span
        def lower(jn: int, i_n: int, x: float, z: float) -> float | None:
            if not (0 <= jn < nz and 0 <= i_n < nx):
                return None
            if not np.isnan(h[jn, i_n]):
                return float(h[jn, i_n])
            return floor_of(x, z)

        for di, dj in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            spans = {}
            for j in range(nz):
                for i in range(nx):
                    v = h[j, i]
                    if np.isnan(v):
                        continue
                    lo = lower(j + dj, i + di, xs[i] + di * G, zs[j] + dj * G)
                    if lo is None or lo >= v:
                        continue
                    # the line this face lies on, and its place along it
                    line = (i, di) if di else (j, dj)
                    along = j if di else i
                    spans.setdefault(line, []).append((along, lo, float(v)))
            for (k, sgn), cells in spans.items():
                cells.sort()
                run = [cells[0]]
                for c in cells[1:] + [None]:
                    if c is not None and c[0] == run[-1][0] + 1 and c[1:] == run[-1][1:]:
                        run.append(c)
                        continue
                    a0, a1 = run[0][0], run[-1][0]
                    lo, hi = run[0][1], run[0][2]
                    if sgn and di:
                        x = xs[k] + sgn * G / 2
                        za, zb = zs[a0] - G / 2, zs[a1] + G / 2
                        q = [(x, lo, za), (x, lo, zb), (x, hi, zb), (x, hi, za)]
                        inside = (xs[k], (lo + hi) / 2, (za + zb) / 2)
                    else:
                        z = zs[k] + sgn * G / 2
                        xa, xb = xs[a0] - G / 2, xs[a1] + G / 2
                        q = [(xa, lo, z), (xb, lo, z), (xb, hi, z), (xa, hi, z)]
                        inside = ((xa + xb) / 2, (lo + hi) / 2, zs[k])
                    polygon(part, np.eye(4), q, jit(rng, tones[int(rng.integers(len(tones)))], 0.1), outward=inside)
                    run = [c] if c is not None else []
    # trees on the lower terraces, where they're seen
    falls = [falls_span(s) for s in (-1, 1)]

    def dry(j: int, i: int) -> bool:
        return not (zs[j] < LAKE[1] and any(a - G < xs[i] < b + G for a, b in falls))

    spots = [(j, i) for j in range(nz) for i in range(nx)
             if not np.isnan(h[j, i]) and 6.0 < dist[j, i] < 110.0 and dry(j, i)]
    picks = rng.choice(len(spots), size=min(140, len(spots)), replace=False)
    kinds = ["treePine", "treePine", "treeGreen", "treePine", "treeBlossom"]
    for k, p in enumerate(picks):
        j, i = spots[p]
        x = xs[i] + rng.uniform(-2.5, 2.5)
        z = zs[j] + rng.uniform(-2.5, 2.5)
        prop(kinds[k % len(kinds)], x, float(h[j, i]), z, yaw=float(rng.uniform(0, 360)),
             scale=float(rng.uniform(1.0, 1.6)))
    # the falls into the lake: up to three steps of their stair, the water
    # running across each step's top to the next fall
    rows = np.nonzero(zs < LAKE[1])[0][::-1]  # from the lake northward
    for s in (-1, 1):
        middle = int(np.argmin(np.abs(xs - s * LAKE_FALLS[0])))
        xa, xb = falls_span(s)
        below, face = -0.6, LAKE[1]  # the lake's surface; the first face
        steps = 0
        for n, j in enumerate(rows):
            top = float(h[j, middle])
            back = zs[j] - G / 2
            if top < below:
                break
            rise = top > below
            if rise:
                if steps == 3:
                    break
                # down the face, in front of it
                water((xa, below, face), (xb, top, face + 0.4))
                steps += 1
            ahead = float(h[rows[n + 1], middle]) if n + 1 < len(rows) else top
            more = ahead > top and steps < 3
            # across the top, over the fall's lip, short of the next fall
            water((xa, top, back + (0.4 if more else 0.0)), (xb, top + 0.3, face + (0.4 if rise else 0.0)))
            below, face = top, back


def falls_span(s: int) -> tuple[float, float]:
    """The x extent of a fall into the lake (s: -1 west, 1 east)."""
    xs = -MOUNT_X + GRID * (np.arange(int(round(2 * MOUNT_X / GRID))) + 0.5)
    cols = xs[np.abs(xs - s * LAKE_FALLS[0]) < LAKE_FALLS[1]]
    return float(cols.min() - GRID / 2 + 0.6), float(cols.max() + GRID / 2 - 0.6)


def lake() -> None:
    """The lake at the valley's end: its water, foaming where the falls come
    down, benches and lamps where the road meets its shore."""
    wx, wz = WATER
    lz = LAKE[1]
    strip = lz + 8.0
    cuts = sorted([-wx, wx] + [v for s in (-1, 1) for v in falls_span(s)])
    spans = list(zip(cuts, cuts[1:]))
    foam = [falls_span(s) for s in (-1, 1)]
    for a, b in spans:
        water((a, -3.0, lz), (b, -0.6, strip), foam=(a, b) in foam)
    water((-wx, -3.0, strip), (wx, -0.6, wz))
    for s in (-1, 1):
        prop("bench", s * 12.0, 0, wz + 3.5, yaw=180, hit="box", look="timber")
        prop("lampPost", s * 6.0, 0, wz + 2.5, hit="pole", look="iron")
        for x, kind in ((22.0, "bush"), (40.0, "rock"), (54.0, "flowerBush")):
            prop(kind, s * x, 0, wz + 4.0 + (x % 7), yaw=x * 7)
        prop("treePine", s * (wx + 6.0), 0, lz + 20.0, yaw=s * 40, hit="trunk")
        prop("treeGreen", s * (wx + 5.0), 0, wz - 8.0, yaw=s * 70, hit="trunk")


# ------------------------------------------------------------------ south: the road down, the meadow


def south() -> None:
    part = P.scene.part("South")
    rng = np.random.default_rng(13)
    z1 = PLAT[3]
    ramp_end = z1 + 30.0
    # the ramp down to the meadow
    drop = -LOW
    sloped(part, [(-ROAD - 0.5, z1), (ROAD + 0.5, z1), (ROAD + 0.5, ramp_end), (-ROAD - 0.5, ramp_end)],
           lambda x, z: -(z - z1) / (ramp_end - z1) * drop, 0.4, SLAB, L("slab", 0.8), under=L("slab", 0.6))
    collide_at(T(0, LOW / 2, (z1 + ramp_end) / 2) @ Ry(180), (2 * ROAD + 1.0, drop, ramp_end - z1), "road", shape="wedge")
    # walls either side of the road, stepping down with it; lanterns on
    # stone pillars at the top and the bottom
    wall_from = SOUTH_LAWN[3] + 2.0
    with tiles(1.3):
        for s in (-1, 1):
            xa, xb = sorted((s * (ROAD + 0.5), s * (ROAD + 3.0)))
            box(part, (xa, 0, wall_from), (xb, 2.0, z1), MOSS, c=0.1)
            collide((xa, 0, wall_from), (xb, 2.0, z1), "wallStone")
            for k in range(3):
                za, zb = z1 + 10 * k, z1 + 10 * (k + 1)
                top = 2.0 - drop * k / 3
                box(part, (xa, LOW, za), (xb, top, zb), MOSS, c=0.1, skip=("y-",))
                collide((xa, LOW, za), (xb, top, zb), "wallStone")
    for s in (-1, 1):
        for zc, base in ((z1 - 2.5, 2.0), (ramp_end - 2.5, 2.0 - drop * 2 / 3)):
            prop("pillarLantern", s * (ROAD + 1.75), base, zc, look="wallStone",
                 boxes=[((-1.25, 0.0, -1.25), (1.25, 4.9, 1.25))])
        prop("bannerPole", s * (ROAD + 1.75), 2.0, (wall_from + z1) / 2 - 2.0, yaw=0, hit="pole", look="iron")
        prop("lampPost", s * 11.5, 0.0, RING_R + 2.5, hit="pole", look="iron")
        # the platform's edge fenced, stone posts at the ends
        xa, xb = ROAD + 3.0, PLAT[1] - 0.4
        fence(part, (s * (xa + 0.45), 0.0, z1 - 0.4), (s * (xb - 0.45), 0.0, z1 - 0.4), 2.3, rng, ends=(True, True))
        a, b = sorted((s * xa, s * xb))
        collide((a, 0, z1 - 0.6), (b, 2.7, z1 - 0.2), "timber")
        # bushes at the wall's foot
        for z, kind in ((z1 + 14.0, "bush"), (z1 + 24.0, "flowerBush"), (z1 + 36.0, "bush"), (z1 + 48.0, "pinkBush")):
            prop(kind, s * 14.5, LOW, z, yaw=z * 5)
    # the meadow: trees, rocks and flowers about it, the pond on the east
    # with benches and lamps by it
    px0, px1, pz0, pz1 = POND
    pond = (px0 - 6.0, px1 + 6.0, pz0 - 6.0, pz1 + 6.0)

    def clear(x: float, z: float, r: float) -> bool:
        return (abs(x) > ROAD + 6.0 + r and not (pond[0] - r < x < pond[1] + r and pond[2] - r < z < pond[3] + r)
                and abs(x) < MEADOW_X - 6.0 - r and z1 + 10.0 + r < z < MEADOW_END - 6.0 - r)

    trees = []
    kinds = ["treeBlossom", "treeGreen", "treeBlossom", "treePine", "treeGreen"]
    tries = 0
    while len(trees) < 34 and tries < 4000:
        tries += 1
        x, z = float(rng.uniform(-MEADOW_X, MEADOW_X)), float(rng.uniform(z1, MEADOW_END))
        if clear(x, z, 5.0) and all(np.hypot(x - a, z - b) > 22.0 for a, b in trees):
            trees.append((x, z))
            prop(kinds[len(trees) % len(kinds)], x, LOW, z, yaw=x + z, hit="trunk")
    spots = []
    while len(spots) < 120:
        x, z = float(rng.uniform(-MEADOW_X, MEADOW_X)), float(rng.uniform(z1, MEADOW_END))
        if clear(x, z, 1.0) and all(np.hypot(x - a, z - b) > 5.0 for a, b in trees):
            spots.append((x, z))
    scatter(["grassTuft", "flowers", "rock", "grassTuft", "flowers", "bush"], spots, LOW, rng)
    for x, z, yaw in (((px0 + px1) / 2 - 8.0, pz1 + 3.5, 180.0), ((px0 + px1) / 2 + 8.0, pz1 + 3.5, 180.0),
                      (px0 - 3.5, (pz0 + pz1) / 2, 90.0)):
        prop("bench", x, LOW, z, yaw=yaw, hit="box", look="timber")
    for x, z in ((px0 - 3.0, pz1 + 3.0), (px1 + 3.0, pz1 + 3.0), (px0 - 3.0, pz0 - 3.0)):
        prop("lampPost", x, LOW, z, hit="pole", look="iron")
    for x, z, kind in ((px1 + 3.0, pz0 + 4.0, "rock"), (px1 + 2.5, (pz0 + pz1) / 2, "bush"),
                       ((px0 + px1) / 2, pz0 - 3.0, "flowerBush")):
        prop(kind, x, LOW, z, yaw=x * 3)
    # lawns between the ring and the southern stalls: a tree, bushes, flowers
    a, b, za, zb = SOUTH_LAWN
    for s in (-1, 1):
        xa, xb = sorted((s * a, s * b))
        lawn_box(part, xa, xb, za, zb, 0.4)
        prop("treeBlossom", s * (a + b) / 2, 0.4, (za + zb) / 2, yaw=20 * s, hit="trunk")
        prop("bush", s * (a + 3.5), 0.4, za + 4.0, yaw=10, hit="box", look="grass")
        prop("flowerBush", s * (b - 3.5), 0.4, za + 8.0, yaw=70, scale=0.9)
        prop("pinkBush", s * (a + 3.0), 0.4, zb - 4.5, yaw=30, scale=0.85)
        prop("bench", s * (b - 2.6), 0.4, zb - 10.0, yaw=s * 90, hit="box", look="timber")
        scatter(["grassTuft", "flowers"], [(s * (b - 2.5), za + 2.5), (s * (a + 6.5), zb - 2.0), (s * (a + 1.0), za + 12.0),
                                           (s * (b - 1.5), zb - 2.5)], 0.4, rng)
    prop("signpost", -13.5, 0.0, z1 - 8.0, yaw=25, hit="pole", look="timber")
    # on the road at the top of the ramp, between its walls
    P.entrance = look_at(np.array([0.0, 0.0, z1 - 8.0]), np.array([0.0, 0.0, 0.0]))


def surroundings() -> None:
    """Lamps and benches round the ring; along the lanes between the
    columns of stalls and the walks between their rows, lamps, benches,
    barrels and crates, and a tree on a lawn where a lane crosses a walk."""
    for a in (45, 135, 225, 315):
        r = RING_R + 3.2
        x, z = r * np.cos(np.radians(a)), r * np.sin(np.radians(a))
        prop("lampPost", x, 0, z, hit="pole", look="iron")
    for a in (200, 340):
        r = RING_R + 4.6
        x, z = r * np.cos(np.radians(a)), r * np.sin(np.radians(a))
        yaw = np.degrees(np.arctan2(-np.cos(np.radians(a)), -np.sin(np.radians(a))))
        prop("bench", x, 0, z, yaw=yaw, hit="box", look="timber")
    part = P.scene.part("Lanes")
    rng = np.random.default_rng(17)
    for s in (-1, 1):
        x = s * LANE_X
        for z in WALKS_Z:
            # a little lawn with a tree where the lane crosses the walk
            lawn_box(part, x - 5.0, x + 5.0, z - 5.0, z + 5.0, 0.4)
            prop("treeGreen" if z < 0 else "treeBlossom", x, 0.4, z, yaw=float(rng.uniform(0, 360)), hit="trunk")
            scatter(["flowers", "grassTuft", "flowers"], [(x - 3.6, z - 3.4), (x + 3.4, z + 3.2), (x + 3.5, z - 3.6)],
                    0.4, rng)
            for dz in (-7.5, 7.5):
                prop("lampPost", x + s * 6.5, 0, z + dz, hit="pole", look="iron")
        for z in (ROWS_Z[0] - 8.0, ROWS_Z[1] + 2.0, ROWS_Z[2] - 6.0):
            prop("bench", x - s * 6.4, 0, z, yaw=s * 90, hit="box", look="timber")
        for z, kind, look in ((ROWS_Z[0] + 9.0, "barrel", "timber"), (ROWS_Z[1] - 8.0, "crate", "crate"),
                              (ROWS_Z[2] + 9.0, "barrel", "timber")):
            prop(kind, x + s * 6.6, 0, z, yaw=float(rng.uniform(0, 90)), hit="box", look=look)
        # lamps and benches along the walks, toward the cliffs
        for z in WALKS_Z:
            prop("lampPost", s * (PLAT[1] - 3.0), 0, z, hit="pole", look="iron")
            prop("bench", s * (PLAT[1] - 3.2), 0, z + 6.0, yaw=-s * 90, hit="box", look="timber")


def build() -> Plan:
    global P
    P = Plan()
    kit.SKIN = plaza_skin.dress
    with plaza_skin.mode("world"):
        ground()
        ring()
        for i, (cx, cz, o) in enumerate(STALLS):
            stall(i + 1, cx, cz, o)
        lawns()
        gate()
        cliffs()
        south()
        surroundings()
        mountains()
        lake()
    check(P)
    return P


# ------------------------------------------------------------------ checks


def obb_overlap(ma, sa, mb, sb, tol: float = 0.01) -> bool:
    A, B = ma[:3, :3], mb[:3, :3]
    ha, hb = np.asarray(sa) / 2, np.asarray(sb) / 2
    d = mb[:3, 3] - ma[:3, 3]
    axes = [A[:, i] for i in range(3)] + [B[:, i] for i in range(3)]
    axes += [np.cross(A[:, i], B[:, j]) for i in range(3) for j in range(3)]
    for n in axes:
        ln = np.linalg.norm(n)
        if ln < 1e-6:
            continue
        n = n / ln
        ra = sum(abs(A[:, i] @ n) * ha[i] for i in range(3))
        rb = sum(abs(B[:, i] @ n) * hb[i] for i in range(3))
        if abs(d @ n) >= ra + rb - tol:
            return False
    return True


def cyl_overlap(mc, sc, mb, sb, shape_b: str, tol: float = 0.01) -> bool:
    """An upright cylinder (its length along its X, turned to world Y) and a
    box turned about Y only, or another upright cylinder."""
    c = mc[:3, 3]
    h, r = sc[0] / 2, sc[1] / 2
    if shape_b == "cylinder":
        hb, rb = sb[0] / 2, sb[1] / 2
        d = mb[:3, 3] - c
        return abs(d[1]) < h + hb - tol and np.hypot(d[0], d[2]) < r + rb - tol
    reach = np.abs(mb[:3, :3]) @ (np.asarray(sb) / 2)
    if abs(mb[1, 3] - c[1]) >= h + reach[1] - tol:
        return False
    local = mb[:3, :3].T @ (c - mb[:3, 3])
    hx, hz = sb[0] / 2, sb[2] / 2
    dx, dz = max(abs(local[0]) - hx, 0.0), max(abs(local[2]) - hz, 0.0)
    return np.hypot(dx, dz) < r - tol


def overlap(a, b) -> bool:
    if a[1] == "cylinder":
        return cyl_overlap(a[2], a[3], b[2], b[3], b[1])
    if b[1] == "cylinder":
        return cyl_overlap(b[2], b[3], a[2], a[3], a[1])
    return obb_overlap(a[2], a[3], b[2], b[3])


def shown_boxes(plan: Plan) -> list[tuple[str, str, np.ndarray, np.ndarray]]:
    """Every part the game builds that shows (colliders in their fallback
    looks, balls, water), as (what, shape, frame, size): none may overlap
    another (a ball counts as its cube)."""
    out = []
    for c in plan.colliders:
        if c["look"] != "hidden":
            out.append((f"collider {c['look']}", c["shape"], c["m"], np.asarray(c["size"], float)))
    for g in plan.glows:
        if g["look"] != "hidden":
            out.append((f"glow {g['look']}", "ball", T(*g["at"]), np.array([g["d"]] * 3)))
    for t in plan.tiles:
        out.append((f"tile {t['look']}", "box", t["m"], t["size"]))
    for w in plan.water:
        out.append(("water", "box", w["m"], np.asarray(w["size"], float)))
    return out


def check(plan: Plan) -> None:
    boxes = shown_boxes(plan)
    centres = np.array([b[2][:3, 3] for b in boxes])
    reach = np.array([np.abs(b[2][:3, :3]) @ (b[3] / 2) for b in boxes])
    bad = []
    for i in range(len(boxes)):
        near = np.all(np.abs(centres - centres[i]) < reach + reach[i] - 0.01, axis=1)
        for j in np.nonzero(near)[0]:
            if j <= i:
                continue
            if overlap(boxes[i], boxes[j]):
                bad.append(f"{boxes[i][0]} at {np.round(centres[i], 2)} overlaps {boxes[j][0]} at {np.round(centres[j], 2)}")
    if bad:
        raise SystemExit("overlapping parts:\n  " + "\n  ".join(bad[:40]) + f"\n  ({len(bad)} in all)")


# ------------------------------------------------------------------ output


def finish(p: np.ndarray, c: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Corners near the ground a little darker (where things meet it)."""
    return p, contact_shade(p, c, height=1.2, k=0.86).astype(np.float32)


def export(plan: Plan) -> tuple[list[tuple[str, np.ndarray]], list[dict]]:
    import export as cexport  # tools/courtyard/export.py: its chunking

    meshes, summary = [], []
    for part in plan.scene.parts.values():
        if not len(part):
            continue
        p, c = part.arrays()
        p, c = finish(p, c)
        part.name = "Plaza" + part.name
        for name, tris in cexport.chunks(part, p, c):
            pts = tris["p"].reshape(-1, 3).astype(np.float64)
            lo, hi = pts.min(0), pts.max(0)
            meshes.append((name, tris))
            summary.append({"name": name, "triangles": len(tris), "kind": "Solid",
                            "min": [float(v) for v in lo], "max": [float(v) for v in hi]})
    return meshes, summary


def num(v: float) -> str:
    s = f"{float(v):.4f}".rstrip("0").rstrip(".")
    return "0" if s in ("-0", "") else s


def v3(v) -> str:
    return "V(" + ", ".join(num(x) for x in v) + ")"


def cf(m: np.ndarray) -> str:
    r = m[:3, :3]
    if np.allclose(r, np.eye(3)):
        return "C(" + ", ".join(num(x) for x in m[:3, 3]) + ")"
    vals = list(m[:3, 3]) + list(r.reshape(-1))
    return "C(" + ", ".join(num(x) for x in vals) + ")"


def write_data(plan: Plan) -> None:
    L = [
        "--!strict",
        "-- Generated by tools/plaza/build.py. Do not edit by hand.",
        "-- The plaza in plaza space (the ring's middle on the ground, +Z south):",
        "-- its colliders (shown in their look only until the meshes that cover",
        "-- them load: `cover` says which, \"env\" the environment, \"prop\" the",
        "-- props; a cylinder's length is X; a wedge rises along Y, sloping toward",
        "-- -Z), its glowing balls and their lights, the ring's flat light tiles",
        "-- (each lying in its frame's X and Z) and their lights, its water, where each prop",
        "-- stands (its foot's frame and scale), its stalls (Station i's is stall",
        "-- i: its floor's frame, -Z toward the square; where its owner comes out;",
        "-- the name board's and the door's parts), the sparkles over the statue,",
        "-- the forges' embers and the entrance.",
        "",
        "local V = Vector3.new",
        "local C = CFrame.new",
        "",
        "export type Collider = { shape: string, look: string, size: Vector3, cf: CFrame, cover: string }",
        "export type Glow = { at: Vector3, d: number, look: string, light: { range: number, brightness: number, color: string }? }",
        "export type Tile = { size: Vector3, cf: CFrame, look: string, light: { range: number, brightness: number, color: string }? }",
        "export type Water = { size: Vector3, cf: CFrame, foam: boolean }",
        "export type Prop = { id: string, cf: CFrame, scale: number }",
        "export type Board = { size: Vector3, cf: CFrame }",
        "export type Stall = { frame: CFrame, arrive: CFrame, sign: Board, door: Board }",
        "",
        "return {",
        "\tcolliders = {",
    ]
    for c in plan.colliders:
        L.append(f"\t\t{{ shape = \"{c['shape']}\", look = \"{c['look']}\", size = {v3(c['size'])}, cf = {cf(c['m'])}, "
                 f"cover = \"{c['cover']}\" }},")
    L += ["\t} :: { Collider },", "\tglows = {"]
    for g in plan.glows:
        light = g["light"]
        lt = ("nil" if light is None else
              f"{{ range = {num(light['range'])}, brightness = {num(light['brightness'])}, color = \"{light['color']}\" }}")
        L.append(f"\t\t{{ at = {v3(g['at'])}, d = {num(g['d'])}, look = \"{g['look']}\", light = {lt} }},")
    L += ["\t} :: { Glow },", "\ttiles = {"]
    for t in plan.tiles:
        light = t["light"]
        lt = ("nil" if light is None else
              f"{{ range = {num(light['range'])}, brightness = {num(light['brightness'])}, color = \"{light['color']}\" }}")
        L.append(f"\t\t{{ size = {v3(t['size'])}, cf = {cf(t['m'])}, look = \"{t['look']}\", light = {lt} }},")
    L += ["\t} :: { Tile },", "\twater = {"]
    for w in plan.water:
        L.append(f"\t\t{{ size = {v3(w['size'])}, cf = {cf(w['m'])}, foam = {'true' if w['foam'] else 'false'} }},")
    L += ["\t} :: { Water },", "\tprops = {"]
    for p in plan.props:
        L.append(f"\t\t{{ id = \"{p['id']}\", cf = {cf(p['m'])}, scale = {num(p['scale'])} }},")
    L += ["\t} :: { Prop },", "\tstalls = {"]
    for s in plan.stalls:
        L += [
            "\t\t{",
            f"\t\t\tframe = {cf(s['frame'])},",
            f"\t\t\tarrive = {cf(s['arrive'])},",
            f"\t\t\tsign = {{ size = {v3(s['sign']['size'])}, cf = {cf(s['sign']['m'])} }},",
            f"\t\t\tdoor = {{ size = {v3(s['door']['size'])}, cf = {cf(s['door']['m'])} }},",
            "\t\t},",
        ]
    L += ["\t} :: { Stall },"]
    L.append("\tsparkles = { " + ", ".join(v3(s) for s in plan.sparkles) + " },")
    L.append("\tembers = { " + ", ".join(v3(s) for s in plan.embers) + " },")
    L.append(f"\tentrance = {cf(plan.entrance)},")
    L += ["}", ""]
    DATA.write_text("\n".join(L))
    print(f"wrote {DATA.relative_to(ROOT)}: {len(plan.colliders)} colliders, {len(plan.glows)} glows, "
          f"{len(plan.tiles)} light tiles, "
          f"{len(plan.water)} water, {len(plan.props)} props, {len(plan.stalls)} stalls")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--render", type=Path, help="also write review pictures to this folder")
    parser.add_argument("--views", help="only these of render.VIEWS, comma separated")
    args = parser.parse_args()
    plan = build()
    meshes, summary = export(plan)
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "plaza.fbx").write_bytes(fbx.write_fbx(fbx.scene(meshes)))
    (OUT / "plaza.json").write_text(json.dumps({"meshes": summary}, indent=1) + "\n")
    total = sum(len(t) for _, t in meshes)
    print(f"wrote {OUT / 'plaza.fbx'}: {len(meshes)} meshes, {total} triangles")
    write_data(plan)
    if args.render:
        import render

        render.render(plan, meshes, args.render, args.views.split(",") if args.views else None)


if __name__ == "__main__":
    main()
