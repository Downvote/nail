#!/usr/bin/env python3
"""The plaza outside the workshops, built after the user's reference picture
in the plaza atlas cut from their two asset sheets (plaza_skin.py), with
the props modelled after those sheets (kit_props.py).

The square is a raised stone platform, about 612 by 360 studs, paved in
cobbles between stepped stone cliffs (grass on their tops, trees on the
tiers, banners, waterfalls into pools behind the northern stalls). In its
middle a round dais of slabs holds a golden hammer leaning out of a
three-tier octagonal plinth, planters round it; round the dais runs a
channel of running water, crossed by four bridges, between pale kerbs
with glowing light tiles laid across them, then a cobbled field with
benches and lamps, a ring road and a curb.

Twelve workshop stalls stand in two columns a side, three in each, every
one turned to face the centre: a floor of pink slabs behind a stone back
wall under lean-to tiled roofs on a timber frame (a dark name board), with
a forge, an anvil on its stump, bellows, a tool rack, a workbench, a
shelf, crates, barrels, a chest, coal, ore and logs, wall banners, hanging
lanterns, a stepped plank pile with a nail in the middle, and a fence
along the front with the door in its middle, a hanging lamp outside.

Every path joins another: a road from the gate in the north to the
entrance in the south, a lane between the stall columns, walks between
the stall rows, a path to each door, and a round path near the walls.
Between them lie lawns, each with a style: parterres with a fountain,
groves (a well or a gazebo), pergolas, orchards, flower beds, fenced dirt
yards behind the stalls, verges, wild corners and strips; low stone walls
with gaps where the paths pass, arches over the walks, bunting, lamps and
daisies. The north road runs through a gatehouse in a crenellated wall
between two towers and on through a valley to a lake under falls; south, a
ramp runs down between walls to a meadow below the platform, with a pond,
whose edge is fenced.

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
import zlib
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
# plants come in versions (kit_props.py: treeGreen1 to treeGreen4, ...);
# asked for by kind, each spot gets one of them, chosen by where it stands,
# and grows a little bigger or smaller than asked (not a hedge, which
# stands in rows)
VARIANTS = {"treeGreen": 4, "treeBlossom": 4, "treePine": 3, "bush": 3, "flowerBush": 3, "pinkBush": 3, "hedge": 3}
GROWTH = {"treeGreen": (0.86, 1.14), "treeBlossom": (0.86, 1.14), "treePine": (0.82, 1.18), "bush": (0.8, 1.2),
          "flowerBush": (0.8, 1.2), "pinkBush": (0.8, 1.2)}
for _kind, _n in VARIANTS.items():
    # a kind's size is its biggest version's, to keep room round it
    PROPS[_kind] = {"size": np.max([PROPS[f"{_kind}{v}"]["size"] for v in range(1, _n + 1)], 0).tolist()}


def variant_of(pid: str, x: float, z: float) -> tuple[str, float]:
    """The version of `pid` to stand at (x, z) and how much bigger it grows
    there: the same every build."""
    if pid not in VARIANTS:
        return pid, 1.0
    rng = np.random.default_rng(zlib.crc32(f"{pid}:{x:.2f}:{z:.2f}".encode()))
    lo, hi = GROWTH.get(pid, (1.0, 1.0))
    return f"{pid}{int(rng.integers(VARIANTS[pid])) + 1}", float(rng.uniform(lo, hi))

# the atlas's looks (plaza_skin.LOOKS)
COBBLE, SLAB, WALL, MOSS, STONE = L("cobble"), L("slab"), L("wall"), L("mossbrick"), L("block")
ROOF, GRASS, MEADOW, PLANKS, TIMBER = L("roof"), L("grass"), L("meadow"), L("planks"), L("timber")
BOARDS, SOIL, DIRT = L("boards"), L("soil"), L("dirt")

# ------------------------------------------------------------------ the plan

PLAT = (-306.0, 306.0, -180.0, 180.0)  # the paved square: x0, x1, z0, z1; its top at Y 0
LOW = -12.0  # the meadow below its south edge
ROAD = 8.0  # the roads' half width: north and south across the square, east and west to the middle stalls
PATH = 5.0  # the walks', lanes', round path's and door ways' half width
# the ring round the statue: a cobbled field, a channel of running water
# between stone kerbs (bridged north and south), a slab road round it, a
# curb of light tiles round that, open where the four roads leave
DISC_R, DISC_TOP = 30.0, 0.15
KERB, KERB_TOP = 1.2, 0.55
CHANNEL = (DISC_R + KERB, 35.8)  # the water's inner and outer radius
WATER_TOP, CHANNEL_BED = 0.3, -0.5
RING_R = CHANNEL[1] + KERB  # where the ring road starts
RING_SEG = 60  # the field's, kerbs' and channel's segments
WATER_SEG = 180  # the channel's water's: short, so the gaps at their outer ends are slivers
RUN_TILE = 6.0  # studs along a run's flow lines before they repeat (Server.Systems.Plaza)
ROAD_R, CURB_W = 50.0, 1.5  # the ring road's outer edge, the curb's width beyond it
CUT_R = 51.0  # the ground round the ring starts here, under the curb
LAWN_R = CUT_R + 2.0  # the lawns round the ring start here
BRIDGE = (8.6, 28.5, 38.5, 4.0)  # the bridges: half width, from and to (|z|), the ramps' length
DECK_TOP = KERB_TOP + 0.3
PARAPET = (0.8, 1.95)  # the bridges' parapets: thickness, top
KERB_TILE = (0.5, 0.05, 1.4)  # a kerb's light tile: across, thick, along
KERB_LIGHT = {"range": 9.0, "brightness": 0.7, "color": "#FFD9A0"}
DAIS_R, DAIS_TOP = 15.0, 0.95
PLANTER = (10.2, 12.4, 1.15)  # the planters' inner and outer radius, height
# each stall's open front faces the middle of the square (its back wall
# away from it): STALL_X across, STALL_Z along the front
STALL_X, STALL_Z, FLOOR = 30.0, 44.0, 0.3
# two columns of stalls a side, three rows: (centre x, centre z, the side
# it stands on), stall i for Station i, the inner column first
INNER_X, OUTER_X = 118.0, 222.0
ROWS_Z = (-112.0, 0.0, 112.0)
STALLS = ([(o * INNER_X, z, o) for z in ROWS_Z for o in (-1, 1)]
          + [(o * OUTER_X, z, o) for z in ROWS_Z for o in (-1, 1)])
LANE_X = (INNER_X + STALL_X / 2 + OUTER_X - STALL_X / 2) / 2  # the lanes between the columns
WALKS_Z = ((ROWS_Z[0] + ROWS_Z[1]) / 2, (ROWS_Z[1] + ROWS_Z[2]) / 2)  # the walks between the rows
ROUND_X, ROUND_Z = 280.0, 160.0  # the round path's middle: its sides' |x|, its ends' |z|
CURB_TILE = (1.4, 0.45, 0.05)  # a curb's light tile: along, across, thick
CURB_LIGHT = {"range": 8.0, "brightness": 0.6, "color": "#FFD9A0"}
LAWN_TOP = 0.12  # the lawns' grass, flush but for a stone edging
GATE_Z = (-192.0, -184.0)  # the gatehouse, front at -184
WALL_Z = (-189.0, -186.0)
TOWER = (42.0, 54.0, -193.0, -181.0)  # |x| from, to; z
VALLEY_X = 54.0  # the valley north of the gate: its half width
WORLD_X = 360.0  # the platform under the square and its cliffs reaches this far
NORTH_END = -234.0  # and this far north, but for the valley
VALLEY_END = -432.0  # where the valley opens onto the lake
LAKE = (126.0, -594.0)  # the lake's ground: its half width, its north end
WATER = (108.0, -450.0)  # the water: its half width, its south shore (it reaches the north end)
LAKE_FALLS = (63.0,)  # |x| of the two falls into the lake (a grid column's middle)
MEADOW_X, MEADOW_END = 306.0, 486.0
POND = (140.0, 220.0, 300.0, 364.0)  # the meadow's pond: x0, x1, z0, z1
# the stepped cliffs (east side; the west mirrors it): the side tiers'
# (outer x, inner x, north end, top), from the square outward, and the
# north tiers' (north z, south z, outer x, top); they and their colliders
# meet face to face
SIDE_TIERS = [(324.0, 306.0, -198.0, 20.0), (342.0, 324.0, -216.0, 38.0), (360.0, 342.0, -234.0, 56.0)]
NORTH_TIERS = [(-198.0, -180.0, 306.0, 20.0), (-216.0, -198.0, 324.0, 38.0), (-234.0, -216.0, 342.0, 56.0)]
FALLS_X = (150.0, 156.0)  # |x| of the two waterfalls down the mountain and the north tiers (a grid column's middle)
# The mountains round it all, on a grid: each cell a column of stone with
# grass on top, at least STEP0 above any ground it touches, rising STEP
# every RUN further from the nearest ground, higher still in peaks; the
# regions they stand round, each (x0, x1, z0, z1, its level, where their
# faces toward it start)
GRID = 18.0
MOUNT_X, MOUNT_Z = 756.0, 900.0
STEP0, STEP, RUN = 20.0, 22.0, 36.0
REGIONS = [
    (-WORLD_X, WORLD_X, NORTH_END, PLAT[3], 56.0, 52.0),  # the square and its cliffs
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
# the channel's bed: the water's own colour (PlazaLayout's "water" look), so
# the slivers between the water's segments read as water
BED_COL = np.array([0x78, 0xC8, 0xF0]) / 255.0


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
        self.splashes: list[dict] = []
        self.foot: list[tuple[float, float, float, float]] = []  # props' (x, z, radius, y)
        self.embers: list[list[float]] = []
        self.entrance: np.ndarray | None = None
        self.cliffs: list[tuple] = []
        self.curb_tiles = 0
        self.cobble: list[tuple] = []  # the cobbles' rectangles
        self.lawns: list[tuple] = []  # the lawns' (x0, x1, z0, z1, r_cut)
        self.flats: list[tuple] = []  # every level face's (x0, x1, z0, z1, y, grassy)
        self.grass: list[tuple] = []  # where terrain grass grows: (x0, x1, z0, z1, top)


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


def water(lo, hi, kind: str = "pool", way=(0.0, 0.0), foam: bool = False) -> None:
    """A box of water from lo to hi: a "fall" down a face (`way`: the way
    its front looks, in x and z), a "run" across a top (`way`: the way it
    flows) or a "pool" (`foam`: where a fall lands, it sprays)."""
    lo, hi = np.asarray(lo, float), np.asarray(hi, float)
    P.water.append({"size": hi - lo, "m": T(*((lo + hi) / 2)), "kind": kind, "way": [float(way[0]), float(way[1])],
                    "foam": foam})


def splash(at, width: float) -> None:
    """Where a fall `width` wide lands: spray and mist."""
    P.splashes.append({"at": [float(v) for v in at], "width": float(width)})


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
    pid, grow = variant_of(pid, x, z)
    scale *= grow
    info = PROPS[pid]
    m = T(x, y, z) @ Ry(yaw)
    if turn is not None:
        m = m @ turn
    if rest:
        low = min(apply(m, np.array(info["hull"]) * scale)[:, 1])
        m = T(0, y - low, 0) @ m
    P.props.append({"id": pid, "m": m, "scale": scale})
    lo, hi = np.array(info["foot"]["min"]) * scale, np.array(info["foot"]["max"]) * scale
    P.foot.append((float(m[0, 3]), float(m[2, 3]), 0.5 * float(max(hi[0] - lo[0], hi[2] - lo[2])), float(m[1, 3])))
    if boxes is not None:
        for a, b in boxes:
            a, b = np.array(a, float) * scale, np.array(b, float) * scale
            collide_at(m @ T(*((a + b) / 2)), b - a, look, cover="prop")
    elif hit == "box":
        if "box" in info:  # its own collider (a hedge's, whatever its leaves)
            lo, hi = np.array(info["box"][0]) * scale, np.array(info["box"][1]) * scale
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
    """A level convex polygon (x, z corners) at height y, facing up. Grass
    on the ground (the lawns, the valley, the lake's shore, the meadow; not
    the mountains' ledges) goes in the Lawns meshes whatever `part` says:
    Roblox's terrain grass grows up through it (grass()) and its blades
    take their light from the ground they stand on, just under this face,
    so the game has the Lawns meshes cast no shadow
    (Server.Systems.PlazaAsset)."""
    xs, zs = [float(a) for a, _ in pts], [float(b) for _, b in pts]
    grassy = plaza_skin.look_of(col)[0] in ("grass", "meadow")
    P.flats.append((min(xs), max(xs), min(zs), max(zs), float(y), grassy))
    if grassy and y <= LAWN_TOP + 1e-6:
        part = P.scene.part("Lawns")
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
          ends: tuple[bool, bool] = (False, False), kerb: bool = False) -> None:
    """A wooden railing from p0 to p1 (its foot) after the sheets: square
    posts with pointed caps, two broad rails with iron bolts where they
    cross a post; `ends`: whether its (first, last) post is a square stone
    one with a cap; `kerb`: standing on a low stone kerb."""
    p0, p1 = np.asarray(p0, float), np.asarray(p1, float)
    length = float(np.linalg.norm(p1 - p0))
    d = (p1 - p0) / length
    side = np.array([-d[2], 0.0, d[0]])
    if kerb:
        kh = 0.45
        beam(part, p0 - d * 0.5 + [0, kh / 2, 0], p1 + d * 0.5 + [0, kh / 2, 0], 1.0, kh, jit(rng, STONE, 0.06),
             c=0.08, up=(0.0, 1.0, 0.0))
        p0, p1 = p0 + [0, kh, 0], p1 + [0, kh, 0]
    n = max(1, int(round(length / every)))
    iron = L("iron", 0.75)
    yaw = -np.degrees(np.arctan2(d[2], d[0]))
    for k in range(n + 1):
        p = p0 + d * (length * k / n)
        if (k == 0 and ends[0]) or (k == n and ends[1]):
            block(part, T(p[0], p[1] + 0.2, p[2]) @ Ry(yaw), (1.25, 0.4, 1.25), L("block", 0.9), c=0.1, skip=("y-",))
            block(part, T(p[0], p[1] + 0.4 + (h + 0.2) / 2, p[2]) @ Ry(yaw), (1.0, h + 0.2, 1.0), jit(rng, STONE),
                  c=0.1)
            block(part, T(p[0], p[1] + h + 0.75, p[2]) @ Ry(yaw), (1.25, 0.3, 1.25), L("block", 0.85), c=0.08)
            continue
        block(part, T(p[0], p[1] + (h + 0.1) / 2, p[2]) @ Ry(yaw), (0.5, h + 0.1, 0.5), jit(rng, TIMBER), c=0.08,
              skip=("y-",))
        lathe(part, T(p[0], p[1] + h + 0.1, p[2]) @ Ry(yaw + 45),
              [(0.36, 0.0), (0.36, 0.08), (0.0, 0.34)], 4, L("timber", 0.62))
        for y in (h * 0.34, h * 0.8):
            for sg in (-1, 1):
                block(part, T(*(p + [0, y, 0] + side * sg * 0.13)) @ Ry(yaw), (0.13, 0.13, 0.06), iron, c=0.0)
    for y in (h * 0.34, h * 0.8):
        timber(part, p0 + [0, y, 0], p1 + [0, y, 0], 0.22, 0.38, rng)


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


def path_rects() -> list[tuple[float, float, float, float]]:
    """The slab ways but the north-south road, as rectangles that don't
    overlap: the east-west roads to the middle stalls, the walks between
    the rows of stalls, the lanes between their columns, the round path
    along the cliffs and the square's ends, and the ways to the stalls'
    doors (the inner stalls' from the road, the outer stalls' from the
    lanes). Every one meets another or a door."""
    out = []
    door_in, door_out = INNER_X - STALL_X / 2, OUTER_X - STALL_X / 2
    north, south = -(ROUND_Z - PATH), ROUND_Z - PATH
    for s in (-1, 1):
        def R(a: float, b: float, z0: float, z1: float) -> None:
            xa, xb = sorted((s * a, s * b))
            out.append((xa, xb, z0, z1))

        R(ROAD, door_in, -ROAD, ROAD)
        for zw in WALKS_Z:
            R(ROAD, LANE_X - PATH, zw - PATH, zw + PATH)
            R(LANE_X + PATH, ROUND_X - PATH, zw - PATH, zw + PATH)
        zs = [north] + [v for zw in WALKS_Z for v in (zw - PATH, zw + PATH)] + [south]
        for a, b in zip(zs[::2], zs[1::2]):
            R(LANE_X - PATH, LANE_X + PATH, a, b)
        R(ROUND_X - PATH, ROUND_X + PATH, -(ROUND_Z + PATH), ROUND_Z + PATH)
        for sz in (-1, 1):
            za, zb = sorted((sz * (ROUND_Z - PATH), sz * (ROUND_Z + PATH)))
            R(ROAD, LANE_X - PATH, za, zb)
            R(LANE_X - PATH, LANE_X + PATH, za, zb)
            R(LANE_X + PATH, ROUND_X - PATH, za, zb)
        for cz in (ROWS_Z[0], ROWS_Z[2]):
            R(ROAD, door_in, cz - PATH, cz + PATH)
        for cz in ROWS_Z:
            R(LANE_X + PATH, door_out, cz - PATH, cz + PATH)
    return out


def minus_all(rects, holes) -> list[tuple[float, float, float, float]]:
    """The rectangles `rects` less every rectangle in `holes`."""
    out = list(rects)
    for hx0, hx1, hz0, hz1 in holes:
        nxt = []
        for x0, x1, z0, z1 in out:
            cx0, cx1, cz0, cz1 = max(x0, hx0), min(x1, hx1), max(z0, hz0), min(z1, hz1)
            if cx1 - cx0 <= 1e-6 or cz1 - cz0 <= 1e-6:
                nxt.append((x0, x1, z0, z1))
            else:
                nxt += rect_minus(x0, x1, z0, z1, (cx0, cx1, cz0, cz1))
        out = nxt
    return out


def _cut_quadrant(a0: float, a1: float, b0: float, b1: float, r_lo: float,
                  r_hi: float | None) -> list[list[tuple[float, float]]]:
    """The rectangle u in a0..a1, v in b0..b1 (u, v >= 0) between the circles
    r_lo and r_hi (None: no outer bound), as convex polygons in strips
    about 2 studs wide, the circles' arcs as chords."""
    if np.hypot(a1, b1) <= r_lo or (r_hi is not None and np.hypot(a0, b0) >= r_hi):
        return []
    if r_hi is None and np.hypot(a0, b0) >= r_lo:
        return [[(a0, b0), (a1, b0), (a1, b1), (a0, b1)]]
    if (a0 + a1) / 2 > (b0 + b1) / 2:  # the arcs run mostly across v: strips along v
        return [[(u, v) for v, u in poly] for poly in _cut_quadrant(b0, b1, a0, a1, r_lo, r_hi)]

    def bounds(u: float) -> tuple[float, float]:
        lo = max(b0, float(np.sqrt(max(r_lo ** 2 - u ** 2, 0.0))))
        hi = b1 if r_hi is None else min(b1, float(np.sqrt(max(r_hi ** 2 - u ** 2, 0.0))))
        return lo, max(lo, hi) if hi >= lo else (lo, lo)

    us = np.linspace(a0, a1, max(1, int(np.ceil((a1 - a0) / 2.0))) + 1)
    out, plain = [], None
    for ua, ub in zip(us, us[1:]):
        (la, ha), (lb, hb) = bounds(ua), bounds(ub)
        if r_hi is None and la == b0 and lb == b0:
            plain = (plain[0] if plain else ua, ub)
            continue
        if plain:
            out.append([(plain[0], b0), (plain[1], b0), (plain[1], b1), (plain[0], b1)])
            plain = None
        if ha - la < 1e-6 and hb - lb < 1e-6:
            continue
        pts = [(ua, la), (ub, lb), (ub, hb), (ua, ha)]
        pts = [p for i, p in enumerate(pts) if np.hypot(p[0] - pts[i - 1][0], p[1] - pts[i - 1][1]) > 1e-6]
        if len(pts) >= 3:
            out.append(pts)
    if plain:
        out.append([(plain[0], b0), (plain[1], b0), (plain[1], b1), (plain[0], b1)])
    return out


def cut_ring(x0: float, x1: float, z0: float, z1: float, r_lo: float,
             r_hi: float | None = None) -> list[list[tuple[float, float]]]:
    """The rectangle x0..x1, z0..z1 between the circles r_lo and r_hi round
    the ring's middle (None: everything outside r_lo), as convex polygons
    of (x, z) corners."""
    out = []
    xs = [x0] + ([0.0] if x0 < 0 < x1 else []) + [x1]
    zs = [z0] + ([0.0] if z0 < 0 < z1 else []) + [z1]
    for xa, xb in zip(xs, xs[1:]):
        for za, zb in zip(zs, zs[1:]):
            sx = 1.0 if xa + xb >= 0 else -1.0
            sz = 1.0 if za + zb >= 0 else -1.0
            a0, a1 = sorted((abs(xa), abs(xb)))
            b0, b1 = sorted((abs(za), abs(zb)))
            for poly in _cut_quadrant(a0, a1, b0, b1, r_lo, r_hi):
                out.append([(sx * u, sz * v) for u, v in poly])
    return out


def outside(a, b, r: float) -> list[tuple[tuple[float, float], tuple[float, float]]]:
    """The pieces of the segment a-b (x, z) outside the circle r round the
    ring's middle."""
    a, b = np.asarray(a, float), np.asarray(b, float)
    d = b - a
    A, B, C = d @ d, 2 * a @ d, a @ a - r * r
    disc = B * B - 4 * A * C
    if disc <= 0:
        return [(tuple(a), tuple(b))]
    t0, t1 = (-B - np.sqrt(disc)) / (2 * A), (-B + np.sqrt(disc)) / (2 * A)
    out = []
    if t0 > 1e-6:
        out.append((tuple(a), tuple(a + d * min(t0, 1.0))))
    if t1 < 1 - 1e-6:
        out.append((tuple(a + d * max(t1, 0.0)), tuple(b)))
    return [(p, q) for p, q in out if np.hypot(q[0] - p[0], q[1] - p[1]) > 0.05]


def poly_flat(part: Part, rect, y: float, col, r_lo: float | None = None, r_hi: float | None = None) -> None:
    """A level rectangle (x0, x1, z0, z1) at height y, facing up, cut by
    the ring's circles if given."""
    x0, x1, z0, z1 = rect
    if r_lo is None:
        rect_ = [(x0, z0), (x1, z0), (x1, z1), (x0, z1)]
        flat(part, rect_, y, col)
        return
    for poly in cut_ring(x0, x1, z0, z1, r_lo, r_hi):
        flat(part, poly, y, col)


def stall_rects() -> list[tuple[float, float, float, float]]:
    return [(cx - STALL_X / 2, cx + STALL_X / 2, cz - STALL_Z / 2, cz + STALL_Z / 2) for cx, cz, _ in STALLS]


def curb(part: Part, a, b) -> None:
    """A low slab curb along a road's edge from a to b (x, z), with light
    tiles lying along it every 4 studs, a light in every eighth."""
    a, b = np.array([a[0], 0.0, a[1]], float), np.array([b[0], 0.0, b[1]], float)
    length = float(np.linalg.norm(b - a))
    if length < 1.0:
        return
    d = (b - a) / length
    beam(part, a + [0, 0.11, 0], b + [0, 0.11, 0], 1.0, 0.22, L("block", 0.95), c=0.05, up=(0.0, 1.0, 0.0),
         skip=("y-",))
    n = int(length // 4)
    yaw = -np.degrees(np.arctan2(d[2], d[0]))
    along, across, thick = CURB_TILE
    for k in range(n):
        p = a + d * length * (k + 0.5) / n
        light = CURB_LIGHT if (P.curb_tiles % 8) == 0 else None
        P.curb_tiles += 1
        light_tile(T(p[0], 0.22 + thick / 2, p[2]) @ Ry(yaw), (along, thick, across), light)


def openings(z0: float, z1: float, gaps) -> list[tuple[float, float]]:
    """z0..z1 (z0 < z1) less the spans `gaps`."""
    out = [(z0, z1)]
    for g0, g1 in gaps:
        out = [q for a, b in out for q in ((a, min(b, g0)), (max(a, g1), b)) if q[1] - q[0] > 0.5]
    return out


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
    # the cobbles, but where the roads, paths, yards and markets are (the
    # lawns and stalls stand on them); cut round the ring (its curb hides
    # the seam)
    plan = lawn_plan()
    level = [r[:4] for r in plan if r[4] in ("yard", "market")]
    holes = path_rects() + [(-ROAD, ROAD, z0, z1)] + level
    base = []
    for s in (-1, 1):
        a, b = sorted((s * ROAD, s * (x1 + E)))
        base.append((a, b, z0, z1))
        a, b = sorted((s * (VALLEY_X - E), s * (x1 + E)))
        base.append((a, b, z0 - E, z0))
    for r in minus_all(base, holes):
        poly_flat(body, r, 0.0, COBBLE, CUT_R)
    # where the cobbles show (for the grass between them)
    P.cobble = minus_all(base, holes + [r[:4] for r in plan] + stall_rects())
    for r in plan:
        if r[4] == "yard":
            with tiles(1.3):
                poly_flat(body, r[:4], 0.0, DIRT)
        if r[4] == "market":
            poly_flat(body, r[:4], 0.0, COBBLE)
    with tiles(0.9):
        for r in path_rects():
            poly_flat(body, r, 0.0, SLAB, CUT_R)
        poly_flat(body, (-ROAD, ROAD, z0, z1), 0.0, SLAB, CUT_R)
    # curbs with light tiles along the four roads from the ring, open where
    # the walks, the round path and the ways to the doors join them
    joins = ([(zw - PATH, zw + PATH) for zw in WALKS_Z] + [(cz - PATH, cz + PATH) for cz in (ROWS_Z[0], ROWS_Z[2])]
             + [(-(ROUND_Z + PATH), -(ROUND_Z - PATH)), (ROUND_Z - PATH, ROUND_Z + PATH)])
    start = float(np.sqrt((CUT_R + 0.5) ** 2 - ROAD ** 2))
    for s in (-1, 1):
        for a, b in openings(start, z1 - 0.6, joins) + openings(z0 + 0.5, -start, joins):
            curb(body, (s * ROAD, a), (s * ROAD, b))
        for sz in (-1, 1):
            curb(body, (s * start, sz * ROAD), (s * (INNER_X - STALL_X / 2 - 3.0), sz * ROAD))
    # the gate's apron, the road on through the valley to the lake, grass
    # either side
    rect(body, -ROAD, ROAD, VALLEY_END, z0, 0.0, SLAB)
    for s in (-1, 1):
        a, b = sorted((s * ROAD, s * (VALLEY_X - E)))
        rect(body, a, b, GATE_Z[0], z0 - E, 0.0, COBBLE)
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


def water_at(m: np.ndarray, size, kind: str, way, phase: float | None = None,
             tile: float | None = None) -> None:
    """A box of water of `size` centred on frame m (turned about Y only): a
    "run" flowing `way` (x, z; level, unit) across its top. `tile`: studs
    before its flow lines repeat, if not the usual; `phase`: how far along
    them it starts, so a run made of many boxes flows on unbroken."""
    w = {"size": np.asarray(size, float), "m": m, "kind": kind, "way": [float(way[0]), float(way[1])],
         "foam": False}
    if phase is not None:
        w["phase"], w["tile"] = float(phase), float(tile)
    P.water.append(w)


def ring_water() -> list[tuple[np.ndarray, tuple, tuple, float, float]]:
    """The channel's water, running round anticlockwise seen from above:
    WATER_SEG boxes from just off the inner kerb to just off the outer, each
    as long as its inner chord, so none overlaps the next or a kerb; (frame,
    size, way, phase, tile). Each box's flow lines start where the last
    one's ended (a texture slid forward by its length runs on unbroken), and
    the lines repeat a whole number of times round the ring, so they close
    up where the first box meets the last."""
    c0, c1 = CHANNEL[0] + 0.05, CHANNEL[1] - 0.05
    half = np.pi / WATER_SEG
    length = 2 * c0 * np.tan(half)
    loop = WATER_SEG * length
    tile = loop / max(1, round(loop / RUN_TILE))
    rm = (c0 + c1) / 2
    out = []
    for k in range(WATER_SEG):
        a = (k + 0.5) * 2 * half
        m = T(rm * np.cos(a), WATER_TOP / 2, rm * np.sin(a)) @ Ry(-np.degrees(a))
        # sliding a run's texture forward (Server.Systems.Plaza) carries its
        # lines downstream, so a box `length` further on starts `length`
        # further back
        out.append((m, (c1 - c0, WATER_TOP, length), (-np.sin(a), np.cos(a)), (-k * length) % tile, tile))
    return out


def ring() -> None:
    part = P.scene.part("Ring")
    rng = np.random.default_rng(3)
    seg = RING_SEG
    half = np.pi / seg
    c0, c1 = CHANNEL
    hw, b0, b1, ramp = BRIDGE
    # the cobbled field round the dais
    disc(part, DISC_R, DISC_TOP, seg, COBBLE)
    collide_at(T(0, DISC_TOP / 2, 0) @ Rz(90), (DISC_TOP, 2 * DISC_R, 2 * DISC_R), "paving", shape="cylinder")
    # the kerbs either side of the channel, its bed, the water running round
    # it anticlockwise seen from above (each segment a box from the inner
    # kerb to the outer, as long as the inner chord, so none overlap)
    with tiles(0.8):
        annulus(part, DISC_R, c0, KERB_TOP, seg, STONE)
        annulus(part, c1, RING_R, KERB_TOP, seg, STONE)
        wall_ring(part, DISC_R, DISC_TOP, KERB_TOP, seg, L("block", 0.9), inward=True)
        wall_ring(part, c0, CHANNEL_BED, KERB_TOP, seg, L("block", 0.85))
        wall_ring(part, c1, CHANNEL_BED, KERB_TOP, seg, L("block", 0.85), inward=True)
        wall_ring(part, RING_R, 0.0, KERB_TOP, seg, L("block", 0.9))
    annulus(part, c0, c1, CHANNEL_BED, seg, BED_COL)
    for k in range(seg):
        a = (k + 0.5) * 2 * half
        for r0, r1 in ((DISC_R, c0), (c1, RING_R)):
            rm = (r0 + r1) / 2
            collide_at(T(rm * np.cos(a), KERB_TOP / 2, rm * np.sin(a)) @ Ry(-np.degrees(a)),
                       (r1 - r0, KERB_TOP, 2 * r0 * np.tan(half)), "wallStone")
    for m, size, way, phase, tile in ring_water():
        water_at(m, size, "run", way, phase, tile)
    # light tiles on the kerbs, on every other segment, but under the bridges
    across, thick, along = KERB_TILE
    n = 0
    for r0, r1 in ((DISC_R, c0), (c1, RING_R)):
        for k in range(0, seg, 2):
            a = (k + 0.5) * 2 * half
            r = (r0 + r1) / 2 * np.cos(half)
            x, z = r * np.cos(a), r * np.sin(a)
            if abs(x) < hw + PARAPET[0] + 1.5:
                continue
            light_tile(T(x, KERB_TOP + thick / 2, z) @ Ry(-np.degrees(a)), (across, thick, along),
                       KERB_LIGHT if n % 3 == 0 else None)
            n += 1
    # the bridges north and south: a slab deck resting on the kerbs,
    # parapets either side (down to the ground where it is ground, to the
    # water where it is water), ramps up from the ring road and the field,
    # lanterns on the parapets' ends
    pt, ptop = PARAPET
    for sz in (-1, 1):
        za, zb = sorted((sz * b0, sz * b1))
        with tiles(0.9):
            box(part, (-hw, KERB_TOP, za), (hw, DECK_TOP, zb), STONE, c=0.04, top=SLAB)
        collide((-hw, KERB_TOP, za), (hw, DECK_TOP, zb), "road")
        for s in (-1, 1):
            xa, xb = sorted((s * hw, s * (hw + pt)))
            xm = (xa + xb) / 2
            wet0, wet1 = np.sqrt(c0 ** 2 - xm ** 2), np.sqrt(c1 ** 2 - xm ** 2)
            for (pa, pb), y0 in (((b0, wet0), DISC_TOP), ((wet0, wet1), WATER_TOP + 0.02), ((wet1, b1), 0.0)):
                qa, qb = sorted((sz * pa, sz * pb))
                with tiles(0.8):
                    box(part, (xa, y0, qa), (xb, ptop, qb), jit(rng, WALL, 0.05), c=0.06)
            box(part, (xa - 0.15, ptop, za - 0.15), (xb + 0.15, ptop + 0.18, zb + 0.15), L("block", 0.9), c=0.05)
            collide((xa, KERB_TOP, za), (xb, ptop, zb), "wallStone")
            for zz in (za + 0.6, zb - 0.6):
                prop("lantern_small", xm, ptop + 0.18, zz, yaw=45, scale=0.9)
        # the ramps: from the ring road (outer) and down to the field (inner)
        for r_end, y0, outer in ((b1, 0.0, True), (b0, DISC_TOP, False)):
            zf = sz * r_end  # where it meets the deck
            zt = sz * (r_end + ramp if outer else r_end - ramp)  # its foot
            plan = [(-hw, zf), (hw, zf), (hw, zt), (-hw, zt)]
            with tiles(0.9):
                sloped(part, plan, lambda x, z, zf=zf, zt=zt, y0=y0: y0 + (DECK_TOP - y0) * (z - zt) / (zf - zt),
                       0.4, SLAB, L("block", 0.85), under=L("block", 0.6))
            # a wedge is high at its +Z end: turned round where the deck is
            # toward -Z
            turn = Ry(180) if zf < zt else np.eye(4)
            collide_at(T(0, (y0 + DECK_TOP) / 2, (zf + zt) / 2) @ turn, (2 * hw, DECK_TOP - y0, ramp), "road",
                       shape="wedge")
    # the dais: slabs in a stone curb, steps down north and south to the
    # bridges
    with tiles(0.8):
        disc(part, DAIS_R, DAIS_TOP, 64, SLAB)
    wall_ring(part, DAIS_R, DISC_TOP - 0.05, DAIS_TOP, 64, STONE)
    annulus(part, DAIS_R - 0.7, DAIS_R, DAIS_TOP + 0.002, 64, L("block", 0.9))
    collide_at(T(0, (DISC_TOP + DAIS_TOP) / 2, 0) @ Rz(90), (DAIS_TOP - DISC_TOP, 2 * DAIS_R, 2 * DAIS_R), "plinth",
               shape="cylinder")
    step = (DISC_TOP + DAIS_TOP) / 2
    for sz in (-1, 1):
        za, zb = sorted((sz * 14.2, sz * 17.2))
        box(part, (-4.5, DISC_TOP - 0.05, za), (4.5, step, zb), L("block", 0.95), c=0.08, skip=("y-",))
        za, zb = sorted((sz * DAIS_R, sz * 17.2))
        collide((-4.5, DISC_TOP, za), (4.5, step, zb), "plinth")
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
    # curved planters round the plinth (gaps: the steps north and south,
    # the lanterns east and west), bushes and flowers in them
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
            for r in (r1 - 0.25, r0 + 0.25):
                chord = 2 * r * np.sin(np.radians(da) / 2) + 0.06
                yaw_box(part, r * np.cos(a), r * np.sin(a), yaw, (chord, 0.14, 0.66), DAIS_TOP + ph,
                        L("timber", 0.8), c=0.04)
            a_lo, a_hi = np.radians(a0 + da * k), np.radians(a0 + da * (k + 1))
            ri, ro = r0 + 0.5, r1 - 0.5
            flat(part, [(ri * np.cos(a_lo), ri * np.sin(a_lo)), (ro * np.cos(a_lo), ro * np.sin(a_lo)),
                        (ro * np.cos(a_hi), ro * np.sin(a_hi)), (ri * np.cos(a_hi), ri * np.sin(a_hi))],
                 DAIS_TOP + ph - 0.2, SOIL)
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
    # on the field round the dais: benches facing the statue, lamps, urns
    for a in (0.0, 35.0, 145.0, 180.0, 215.0, 325.0):
        r = 21.5
        x, z = r * np.cos(np.radians(a)), r * np.sin(np.radians(a))
        prop("bench", x, DISC_TOP, z, yaw=float(np.degrees(np.arctan2(-x, -z))), hit="box", look="timber")
    for a in (60.0, 120.0, 240.0, 300.0):
        r = 24.5
        prop("lampPost", r * np.cos(np.radians(a)), DISC_TOP, r * np.sin(np.radians(a)), hit="pole", look="iron")
    for a in (15.0, 165.0, 195.0, 345.0):
        r = 26.5
        prop("urn", r * np.cos(np.radians(a)), DISC_TOP, r * np.sin(np.radians(a)), yaw=a, hit="box",
             look="wallStone")
    # the ring road round it all, the curb of light tiles at its edge, open
    # where the four roads leave (there the road reaches the ground round)
    gap = 10.0
    with tiles(0.9):
        annulus(part, RING_R, ROAD_R, 0.0, 120, SLAB)
        for a in (0.0, 90.0, 180.0, 270.0):
            annulus(part, ROAD_R, CUT_R, 0.0, 6, SLAB, a - gap, a + gap)
    curb_col = L("block", 0.95)
    along, across, thick = CURB_TILE
    rc = ROAD_R + CURB_W / 2
    for a0 in (0.0, 90.0, 180.0, 270.0):
        lo, hi = a0 + gap, a0 + 90.0 - gap
        annulus(part, ROAD_R, ROAD_R + CURB_W, 0.22, 28, curb_col, lo, hi)
        wall_ring(part, ROAD_R, 0.0, 0.22, 28, L("block", 0.85), inward=True, a0=lo, a1=hi)
        wall_ring(part, ROAD_R + CURB_W, 0.0, 0.22, 28, L("block", 0.85), a0=lo, a1=hi)
        for a, back in ((lo, 1.0), (hi, -1.0)):
            t = np.radians(a)
            dr = np.array([np.cos(t), 0.0, np.sin(t)])
            p0, p1 = dr * ROAD_R, dr * (ROAD_R + CURB_W)
            q = [p0, p1, p1 + [0, 0.22, 0], p0 + [0, 0.22, 0]]
            inside = (p0 + p1) / 2 + [0, 0.11, 0] + back * np.array([-np.sin(t), 0.0, np.cos(t)])
            polygon(part, np.eye(4), q, L("block", 0.85), outward=inside)
        n = int(np.radians(hi - lo) * rc // 4)
        for k in range(n):
            a = np.radians(lo + (hi - lo) * (k + 0.5) / n)
            light = CURB_LIGHT if (P.curb_tiles % 8) == 0 else None
            P.curb_tiles += 1
            light_tile(T(rc * np.cos(a), 0.22 + thick / 2, rc * np.sin(a)) @ Ry(-np.degrees(a)),
                       (across, thick, along), light)


# ------------------------------------------------------------------ the stalls


def stall(index: int, cx: float, cz: float, o: int) -> None:
    """Stall `index`, its open front and its door toward the middle of the
    square: v runs from the back wall toward the front, u along the front
    (o: the side of the square it stands on, -1 west, 1 east; the east
    stalls are the west ones turned half round)."""
    part = P.scene.part(f"Stall{index}")
    rng = np.random.default_rng(100 + index)
    W, D = STALL_Z / 2, STALL_X / 2
    turn = -90.0 * o  # the yaw taking the stall's u (local X) and v (local Z) to the world

    def XZ(u: float, v: float) -> tuple[float, float]:
        return cx - o * v, cz + o * u

    def UV(x: float, z: float) -> tuple[float, float]:
        return o * (z - cz), o * (cx - x)

    def P3(u, y, v):
        x, z = XZ(u, v)
        return np.array([x, y, z])

    def dirn(du: float, dv: float) -> tuple[float, float, float]:
        return (-o * dv, 0.0, o * du)

    def lohi(u0, u1, y0, y1, v0, v1):
        (xa, za), (xb, zb) = XZ(u0, v0), XZ(u1, v1)
        return (min(xa, xb), y0, min(za, zb)), (max(xa, xb), y1, max(za, zb))

    def ubox(u0, u1, y0, y1, v0, v1, col, c=0.08, **kw):
        lo, hi = lohi(u0, u1, y0, y1, v0, v1)
        box(part, lo, hi, col, c, **kw)

    def ucollide(u0, u1, y0, y1, v0, v1, look, cover="env"):
        lo, hi = lohi(u0, u1, y0, y1, v0, v1)
        collide(lo, hi, look, cover)

    def upost(u, v, y0, y1):
        x, z = XZ(u, v)
        post(part, x, z, y0, y1, 0.8, rng)

    def put(pid, u, y, v, yaw=0.0, **kw):
        x, z = XZ(u, v)
        return prop(pid, x, y, z, yaw=yaw + turn, **kw)

    HI, LO_ = 11.6, 8.2  # the beams' undersides along the high and low edges
    back_v, front_v = -D + 0.6, -6.6
    in_u = W - 8.6  # the side roof's low edge
    face_v = -D + 1.2  # the back wall's face
    door0, door1 = -4.0, 4.0  # the way in, in the middle of the front
    # the floor: pink slabs on a low stone kerb
    with tiles(0.7):
        ubox(-W, W, 0.0, FLOOR, -D, D, STONE, c=0.05, skip=("y-",), top=SLAB)
    ucollide(-W, W, 0, FLOOR, -D, D, "stallFloor")
    # the stone back wall up to the beam, a low wall along one side and the
    # other side's back end, timber caps on the low ones
    ubox(-W, W, FLOOR, HI, -D, face_v, jit(rng, WALL, 0.05), c=0.12)
    ucollide(-W, W, FLOOR, HI, -D, face_v, "wallStone")
    for u0, u1, v0, v1 in ((W - 1.2, W, face_v, D), (-W, -W + 1.2, face_v, -7.0)):
        ubox(u0, u1, FLOOR, 3.4, v0, v1, jit(rng, WALL, 0.05), c=0.1)
        ucollide(u0, u1, FLOOR, 3.4, v0, v1, "wallStone")
        ubox(u0 - 0.1, u1 + 0.1, 3.4, 3.75, v0, v1 + 0.1, L("timber", 0.7), c=0.06)
    # the frame: posts before the back wall, on the side wall and along the
    # roofs' low edges, beams, knee braces
    for u in (-W + 1.6, -7.2, 7.2):
        upost(u, face_v + 0.4, FLOOR, HI)
        ucollide(u - 0.4, u + 0.4, FLOOR, HI, face_v, face_v + 0.8, "timber")
    for v in (-0.5, D - 0.6):
        upost(W - 0.6, v, 3.75, HI)
    posts_lo = [(-W + 0.6, front_v), (-7.2, front_v), (7.2, front_v), (in_u, front_v), (in_u, 4.0), (in_u, D - 0.6)]
    for u, v in posts_lo:
        upost(u, v, FLOOR, LO_)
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
                    knee(part, P3(u + du * 0.4, LO_, v), (0.0, -1.0, 0.0), dirn(du, 0), 1.8, 0.4, rng)
        else:
            for dv in (-1, 1):
                if front_v + 1 < v + dv * 2 < D - 1:
                    knee(part, P3(u, LO_, v + dv * 0.4), (0.0, -1.0, 0.0), dirn(0, dv), 1.8, 0.4, rng)
    # the lean-to roofs: tiled planes over the beams, meeting in a hip
    slope = (HI - LO_) / (front_v - back_v)  # height lost per stud toward the front

    def yb(v: float) -> float:
        return LO_ + 0.7 + 0.08 - (v - front_v) * slope

    def ys(u: float) -> float:
        return LO_ + 0.7 + 0.08 + (u - in_u) * slope

    def y_back(x, z):
        return yb(UV(x, z)[1])

    def y_side(x, z):
        return ys(UV(x, z)[0])

    over = 1.1
    hip_v = lambda u: front_v - (u - in_u)  # noqa: E731  where the two roofs meet
    back_plan = [(-W - over, -D - over), (-W - over, front_v + over), (in_u - over, front_v + over),
                 (W + over, hip_v(W + over))]
    side_plan = [(in_u - over, front_v + over), (in_u - over, D + over), (W + over, D + over), (W + over, hip_v(W + over))]
    rim = L("timber", 0.62)
    sloped(part, [XZ(u, v) for u, v in back_plan], y_back, 0.5, ROOF, rim)
    sloped(part, [XZ(u, v) for u, v in side_plan], y_side, 0.5, ROOF, rim)
    # ridge caps along the high edges, the hip's
    yr = yb(-D - over) + 0.12
    beam(part, P3(-W - over, yr, -D - over + 0.45), P3(W + over, yr, -D - over + 0.45), 0.9, 0.5, L("roof", 0.72),
         c=0.12)
    yr = ys(W + over) + 0.12
    beam(part, P3(W + over - 0.45, yr, -D - over), P3(W + over - 0.45, yr, D + over), 0.9, 0.5, L("roof", 0.72),
         c=0.12)
    a = P3(in_u - over, yb(front_v + over) + 0.1, front_v + over)
    b = P3(W + over, yb(hip_v(W + over)) + 0.1, hip_v(W + over))
    beam(part, a, b, 0.7, 0.4, L("roof", 0.72), c=0.1)
    # the back roof's open end: boards in the triangle under it
    tri = [(back_v, HI + 0.7), (front_v, LO_ + 0.7), (back_v, LO_ + 0.7)]
    end_z = XZ(-W + 0.6, 0.0)[1]
    kit.slab(part, T(0, 0, end_z - 0.15), [(XZ(0.0, v)[0], y) for v, y in tri], 0.3, L("boards", 0.7), c=0.04)
    # the name board on the back roof, its face toward the front
    sign_v = -D + 0.2
    sm = put("signBoard", 0, yb(sign_v - 0.45) + 0.05, sign_v)
    face = PROPS["signBoard"]["face"]
    # turned so its Front (-Z, where the game hangs the owner's name) faces
    # the front
    sign = {"size": face["size"], "m": sm @ T(face["centre"][0], face["centre"][1], 0.31) @ Ry(180)}
    # the forge in the back corner by the side wall, the anvil on its stump
    # before it, bellows against the side wall, coal
    forge_u, forge_v = W - 1.2 - 3.6, face_v + 2.4
    put("forge", forge_u, FLOOR, forge_v, look="brick",
        boxes=[((-3.4, 0, -2.4), (3.4, 8.65, 0.0)), ((-3.4, 0, 0.0), (-0.95, 8.65, 2.4)),
               ((0.95, 0, 0.0), (3.4, 8.65, 2.4)), ((-0.95, 2.4, 0.0), (0.95, 8.65, 2.4))])
    put("anvil", forge_u - 0.4, FLOOR, -5.5, hit="box", look="iron")
    put("bellows", W - 1.2 - 0.95, FLOOR, face_v + 4.8 + 2.5, yaw=90, hit="box", look="timber")
    put("coalBucket", forge_u - 4.2, FLOOR, -5.0, hit="box", look="iron")
    put("coalCrate", forge_u - 5.2, FLOOR, face_v + 5.4, yaw=8, hit="box")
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
    # the plank with its nail in the middle
    put("plankPile", -3.0, FLOOR, 2.0, hit="box", look="plank")
    # logs, sacks, ore and a barrel along the side wall
    put("logRack", W - 1.2 - 1.3, FLOOR, 3.0, yaw=90, hit="box", look="timber")
    put("sack", W - 2.3, FLOOR, 7.6, yaw=20)
    put("oreGold", W - 2.4, FLOOR, 9.8, yaw=90)
    put("barrel", W - 2.6, FLOOR, 12.4, hit="box", look="timber")
    put("oreGems", -W + 4.0, FLOOR, D - 2.0, yaw=10)
    put("sack", -W + 3.0, FLOOR, 4.0, yaw=-30)
    # fences: the front, open in the middle to come in by, and the other
    # side, stone posts at their ends
    stone = (True, True)
    fence(part, P3(-W + 0.3, 0.0, D - 0.3), P3(door0, 0.0, D - 0.3), 2.3, rng, ends=stone)
    fence(part, P3(door1, 0.0, D - 0.3), P3(W - 1.6, 0.0, D - 0.3), 2.3, rng, ends=stone)
    ucollide(-W, door0 - 0.65, FLOOR, 2.7, D - 0.5, D - 0.1, "timber")
    ucollide(door1 + 0.65, W - 1.2, FLOOR, 2.7, D - 0.5, D - 0.1, "timber")
    fence(part, P3(-W + 0.3, 0.0, front_v + 0.9), P3(-W + 0.3, 0.0, D - 0.3), 2.3, rng, ends=(True, False))
    ucollide(-W, -W + 0.6, FLOOR, 2.7, front_v + 0.4, D - 0.5, "timber")
    # a gallows lamp outside, its lantern by the way in
    put("hangingLamp", door1 + 2.2, 0.0, D + 1.6, yaw=180, look="iron",
        boxes=[((-1.82, 0, -0.65), (-0.52, 8.6, 0.65))])
    x, z = XZ((door0 + door1) / 2, D - 0.3)
    door = {"size": [door1 - door0, 2.6, 0.6], "m": T(x, FLOOR + 1.3, z) @ Ry(turn)}
    centre = np.array([cx, 0.0, cz])
    at = P3((door0 + door1) / 2, 0.0, D + 3.0)
    P.stalls.append({"frame": look_at(centre, centre + [-o, 0.0, 0.0]),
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


# ------------------------------------------------------------------ north: the gate


def lawn_box(part: Part, xa: float, xb: float, z0: float, z1: float, top: float) -> None:
    box(part, (xa, 0, z0), (xb, top, z1), STONE, c=0.08, top=GRASS, skip=("y-",))
    collide((xa, 0, z0), (xb, top, z1), "grass")


def gate() -> None:
    part = P.scene.part("Gate")
    rng = np.random.default_rng(7)
    gz0, gz1 = GATE_Z
    zc = (gz0 + gz1) / 2
    ap, pw, spring, gh = 7.0, 5.6, 7.0, 26.0  # the arch's half span, the piers' width, its springing, the top
    px = ap + pw  # the piers' outer faces
    with tiles(1.3):
        # the gatehouse: piers either side of a round arch, a tiled roof
        for s in (-1, 1):
            xa, xb = sorted((s * ap, s * px))
            box(part, (xa, 0, gz0), (xb, gh, gz1), WALL, c=0.12)
            collide((xa, 0, gz0), (xb, gh, gz1), "wallStone")
        box(part, (-ap, spring + ap, gz0), (ap, gh, gz1), WALL, c=0.0, skip=("x-", "x+"))
        collide((-ap, spring + 0.8 * ap, gz0), (ap, gh, gz1), "wallStone")
        for s in (-1, 1):
            xa, xb = sorted((s * 0.64 * ap, s * ap))
            collide((xa, spring, gz0), (xb, spring + 0.8 * ap, gz1), "wallStone")
    # the spandrels between the arch and the wall over it
    n = 10
    for k in range(n):
        for s in (-1, 1):
            a0, a1 = np.pi / 2 * k / n, np.pi / 2 * (k + 1) / n
            p0 = (s * ap * np.cos(a0), spring + ap * np.sin(a0))
            p1 = (s * ap * np.cos(a1), spring + ap * np.sin(a1))
            kit.prism(part, T(0, 0, zc), [p0, p1, (p1[0], spring + ap), (p0[0], spring + ap)], gz1 - gz0, WALL, c=0.0)
    voussoir_arch(part, T(0, 0, zc), 2 * ap, 1.4, gz1 - gz0 + 0.5, spring, rng, n=13)
    # a stone cornice under the roof, the roof over it
    box(part, (-px - 0.6, gh, gz0 - 0.6), (px + 0.6, gh + 0.8, gz1 + 0.6), L("block", 0.9), c=0.12)
    gable_roof(part, -px - 0.6, px + 0.6, zc, (gz1 - gz0) / 2 + 0.6, gh + 0.8, 4.0)
    # gable ends: stone triangles under the roof
    for s in (-1, 1):
        kit.prism(part, T(s * (px + 0.3), gh + 0.8, zc) @ Ry(90), [(-4.6, 0.0), (4.6, 0.0), (0.0, 4.0)], 0.6,
                  L("wall", 0.9), c=0.04)
    # the wall either side, crenellated, and the towers at its ends
    w0, w1 = WALL_Z
    tx0, tx1, tz0, tz1 = TOWER
    wh, th = 13.0, 22.0
    with tiles(1.3):
        for s in (-1, 1):
            xa, xb = sorted((s * px, s * tx0))
            box(part, (xa, 0, w0), (xb, wh, w1), WALL, c=0.1)
            collide((xa, 0, w0), (xb, wh, w1), "wallStone")
            for k in range(12):
                mx = s * (px + 1.0 + k * 2.45)
                box(part, (mx - 0.75, wh, w0 + 0.1), (mx + 0.75, wh + 1.6, w1 - 0.1), jit(rng, STONE, 0.08),
                    c=0.1, skip=("y-",))
            xa, xb = sorted((s * tx0, s * tx1))
            box(part, (xa, 0, tz0), (xb, th, tz1), WALL, c=0.12)
            collide((xa, 0, tz0), (xb, th, tz1), "wallStone")
            box(part, (xa - 0.5, th, tz0 - 0.5), (xb + 0.5, th + 1.0, tz1 + 0.5), L("block", 0.9), c=0.1)
            lathe(part, T((xa + xb) / 2, th + 1.0, (tz0 + tz1) / 2) @ Ry(45),
                  [(0.707 * (tx1 - tx0) + 1.3, 0.0), (0.0, 6.5)], 4, ROOF, cap_bottom=True)
            # slit windows up each tower's front
            for y0 in (6.0, 13.0):
                box(part, ((xa + xb) / 2 - 0.5, y0, tz1 - 0.02), ((xa + xb) / 2 + 0.5, y0 + 3.0, tz1 + 0.12),
                    L("iron", 0.4), c=0.02)
    # banners: a big one over the arch, two on the wall either side, two
    # on poles before the piers; lamps either side of the way through
    prop("wallBanner", 0, spring + ap + 2.6, gz1 + 0.18, scale=1.7)
    for s in (-1, 1):
        for x in (px + 8.0, px + 20.0):
            prop("wallBanner", s * x, 3.6, w1 + 0.18, scale=1.25)
        prop("bannerPole", s * (px + 2.4), 0, gz1 + 1.2, hit="pole", look="iron")
        prop("lampPost", s * 10.6, 0, PLAT[2] + 2.5, hit="pole", look="iron")
    # trees down the valley beyond, lamps along its road
    kinds = ["treeGreen", "treePine", "treePine", "treeGreen", "treeBlossom", "treePine"]
    for k, z in enumerate(np.arange(GATE_Z[0] - 14.0, VALLEY_END + 8.0, -17.0)):
        s = 1 if k % 2 else -1
        prop(kinds[k % len(kinds)], s * (VALLEY_X - 16.0 + (k % 3) * 3.0), 0, float(z), yaw=float(z) * 7, hit="trunk")
    for z in np.arange(GATE_Z[0] - 30.0, VALLEY_END + 10.0, -60.0):
        for s in (-1, 1):
            prop("lampPost", s * 10.6, 0, float(z), hit="pole", look="iron")


# ------------------------------------------------------------------ cliffs, waterfalls


def cut(a: float, b: float, rng: np.random.Generator, keep: tuple[float, float] | None = None) -> list[tuple]:
    """[a, b] in pieces 14 to 24 long, (from, to, fixed): `keep` (if given,
    inside it) is a piece of its own, left as planned (a waterfall's)."""
    if keep is not None:
        return cut(a, keep[0], rng) + [(keep[0], keep[1], True)] + cut(keep[1], b, rng)
    out, x = [], a
    while b - x > 0.01:
        step = rng.uniform(14.0, 24.0)
        if b - x - step < 12.0:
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
                z += float(rng.uniform(22.0, 32.0))
                k += 1
            x = VALLEY_X + 8.0 + rng.uniform(0, 6)
            while x < nxo - 6.0:
                if not (falls[0] - 4.0 < x < falls[1] + 4.0):
                    zz = (zo + zi) / 2 + rng.uniform(-2.0, 2.0)
                    kind = kinds[i][k % len(kinds[i])]
                    prop(kind, s * x, top_at(s * x, zz), zz, yaw=float(rng.uniform(0, 360)),
                         scale=1.0 if "tree" in kind else 1.2)
                    k += 1
                x += float(rng.uniform(22.0, 32.0))
    # small things along the first tiers' tops
    edge = PLAT[1]
    for s in (-1, 1):
        for z in np.arange(PLAT[2] + 20.0, PLAT[3] - 10.0, 40.0):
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
    # the waterfalls: from the mountain (mountains()) down each north tier,
    # across its top and over its lip, into a pool behind the northern
    # stalls, in a stone rim with rocks in the spray
    for s in (-1, 1):
        xa, xb = sorted((s * FALLS_X[0], s * FALLS_X[1]))
        below = 0.3
        for zo, zi, _, top in NORTH_TIERS:
            water((xa, below, zi), (xb, top, zi + 0.4), "fall", (0.0, 1.0))
            splash(((xa + xb) / 2, below, zi + 1.0), xb - xa)
            water((xa, top, zo), (xb, top + 0.3, zi + 0.4), "run", (0.0, 1.0))
            below = top + 0.3
        n1z1 = NORTH_TIERS[0][1]
        pa, pb = sorted((s * (FALLS_X[0] - 4.0), s * (FALLS_X[1] + 4.0)))
        z_end = n1z1 + 9.0
        water((pa, 0.0, n1z1 + 0.4), (xa, 0.3, z_end))
        water((xa, 0.0, n1z1 + 0.4), (xb, 0.3, z_end), foam=True)
        water((xb, 0.0, n1z1 + 0.4), (pb, 0.3, z_end))
        # the pool's stone rim (walked through: it is low)
        with tiles(0.8):
            for lo, hi in (((pa - 0.8, 0, n1z1 + 0.4), (pa, 0.8, z_end + 0.8)),
                           ((pb, 0, n1z1 + 0.4), (pb + 0.8, 0.8, z_end + 0.8)),
                           ((pa, 0, z_end), (pb, 0.8, z_end + 0.8))):
                box(part, lo, hi, STONE, c=0.1, skip=("y-",))
        for x, z, k in ((pa + 1.2, n1z1 + 2.0, 0.55), (pb - 1.4, n1z1 + 2.6, 0.6), (pa - 2.4, z_end + 2.2, 0.7),
                        (pb + 2.6, z_end + 1.8, 0.75)):
            prop("rockMossy", x, 0.0, z, yaw=x * 11, scale=k)
        for x, z in ((pa - 1.6, n1z1 + 6.0), (pb + 1.8, n1z1 + 5.0), (pa + 2.0, z_end + 2.2), (pb - 2.0, z_end + 2.4)):
            prop("grassTuft", x, 0.0, z, yaw=x * 7, scale=1.3)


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
    n = (plaza_skin._vnoise(pts, 190.0, 7) * 0.7 + plaza_skin._vnoise(pts, 80.0, 8) * 0.3).reshape(X.shape)
    reach = np.clip((d - 70.0) / 240.0, 0.0, 1.0)
    h = h + STEP * np.floor(np.clip(n + 0.35, 0.0, None) * 5.0 * reach)
    h = np.round(h / 2.0) * 2.0
    h[occupied] = np.nan
    # the falls' columns, into the lake and onto the square's north tiers:
    # one height across each row, so the water runs down a clean stair
    for fx, face in ((LAKE_FALLS[0], LAKE[1]), ((FALLS_X[0] + FALLS_X[1]) / 2, NORTH_END)):
        for s in (-1, 1):
            col = int(np.argmin(np.abs(xs - s * fx)))
            # from the face northward, as far as the next region
            rows = np.nonzero(zs < face)[0][::-1]
            wet = np.isnan(h[rows, col])
            if wet.any():
                rows = rows[:int(np.argmax(wet))]
            h[rows, col] = np.maximum.accumulate(h[rows, col])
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

        lips = []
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
                    jc, ic = (run[0][0], k) if di else (k, run[0][0])
                    if hi - lo >= 1.5 and dist[jc, ic] < 200.0:
                        if di:
                            lips.append(("x", xs[k] + sgn * G / 2, za, zb, sgn, hi))
                        else:
                            lips.append(("z", zs[k] + sgn * G / 2, xa, xb, sgn, hi))
                    run = [c] if c is not None else []
    # trees on the lower terraces, where they're seen
    falls = [falls_span(s) for s in (-1, 1)]

    mid = (FALLS_X[0] + FALLS_X[1]) / 2

    def dry(j: int, i: int) -> bool:
        return not ((zs[j] < LAKE[1] and any(a - G < xs[i] < b + G for a, b in falls))
                    or (zs[j] < NORTH_END and abs(abs(xs[i]) - mid) < 1.5 * G))

    spots = [(j, i) for j in range(nz) for i in range(nx)
             if not np.isnan(h[j, i]) and 8.0 < dist[j, i] < 150.0 and dry(j, i)]
    picks = rng.choice(len(spots), size=min(200, len(spots)), replace=False)
    kinds = ["treePine", "treePine", "treeGreen", "treePine", "treeBlossom"]
    for k, p in enumerate(picks):
        j, i = spots[p]
        x = xs[i] + rng.uniform(-2.5, 2.5)
        z = zs[j] + rng.uniform(-2.5, 2.5)
        prop(kinds[k % len(kinds)], x, float(h[j, i]), z, yaw=float(rng.uniform(0, 360)),
             scale=float(rng.uniform(1.0, 1.6)))
    # the falls: into the lake, and onto the square's top north tier
    for sg in (-1, 1):
        cascade(xs, zs, h, *falls_span(sg), sg * LAKE_FALLS[0], LAKE[1], -0.6)
        cascade(xs, zs, h, sg * FALLS_X[0], sg * FALLS_X[1], sg * (FALLS_X[0] + FALLS_X[1]) / 2, NORTH_END,
                NORTH_TIERS[-1][3] + 0.3)
    # grass over the terraces' edges, round the falls
    for axis, at, a0, a1, o, top in lips:
        lip(part, axis, at, a0, a1, o, top, rng, drips=False, c=0.0)
    # bushes, rocks and flowers on the terraces nearest the paths
    near = [(j, i) for j, i in spots if dist[j, i] < 90.0]
    dressers: dict[float, Dresser] = {}
    kinds = ["bush", "rockMossy", "flowerBush", "rock", "pinkBush", "lavender", "grassTuft", "flowersYellow"]
    for k, p in enumerate(rng.choice(len(near), size=min(480, len(near)), replace=False)):
        j, i = near[p]
        y = float(h[j, i])
        d = dressers.setdefault(y, Dresser(y))
        kind = kinds[k % len(kinds)]
        small = kind in ("lavender", "grassTuft", "flowersYellow")
        d.put(kind, xs[i] + rng.uniform(-4.0, 4.0), zs[j] + rng.uniform(-4.0, 4.0), yaw=float(rng.uniform(0, 360)),
              scale=float(rng.uniform(1.2, 1.6) if small else rng.uniform(0.7, 1.1)))


def cascade(xs, zs, h, xa: float, xb: float, x_mid: float, face: float, below: float, steps: int = 3) -> None:
    """Water down the mountain column at x_mid from the face at z `face`
    northward, `steps` falls up: down each step's face (in front of it),
    across each step's top and over its lip; each fall's foot sprays."""
    xa, xb = sorted((xa, xb))
    G = GRID
    middle = int(np.argmin(np.abs(xs - x_mid)))
    rows = np.nonzero(zs < face)[0][::-1]  # from the face northward
    done = 0
    for n, j in enumerate(rows):
        top = float(h[j, middle])
        back = zs[j] - G / 2
        if top < below:
            break
        rise = top > below
        if rise:
            if done == steps:
                break
            water((xa, below, face), (xb, top, face + 0.4), "fall", (0.0, 1.0))
            splash(((xa + xb) / 2, below, face + 1.0), xb - xa)
            done += 1
        ahead = float(h[rows[n + 1], middle]) if n + 1 < len(rows) else top
        more = ahead > top and done < steps
        water((xa, top, back + (0.4 if more else 0.0)), (xb, top + 0.3, face + (0.4 if rise else 0.0)), "run",
              (0.0, 1.0))
        below, face = top + 0.3, back


def falls_span(s: int) -> tuple[float, float]:
    """The x extent of a fall into the lake (s: -1 west, 1 east)."""
    xs = -MOUNT_X + GRID * (np.arange(int(round(2 * MOUNT_X / GRID))) + 0.5)
    cols = xs[np.abs(xs - s * LAKE_FALLS[0]) < GRID / 2]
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
    for a, b in foam:
        for x in np.linspace(a + 1.5, b - 1.5, 3):
            prop("rockMossy", float(x), -1.9, lz + 4.5 + (x % 2.0), yaw=x * 37, scale=0.55)
    for s in (-1, 1):
        prop("bench", s * 12.0, 0, wz + 3.5, yaw=180, hit="box", look="timber")
        prop("lampPost", s * 6.0, 0, wz + 2.5, hit="pole", look="iron")
        for x, kind in ((30.0, "bush"), (60.0, "rock"), (90.0, "flowerBush")):
            prop(kind, s * x, 0, wz + 4.0 + (x % 7), yaw=x * 7)
        prop("treePine", s * (wx + 6.0), 0, lz + 20.0, yaw=s * 40, hit="trunk")
        prop("treeGreen", s * (wx + 5.0), 0, wz - 8.0, yaw=s * 70, hit="trunk")


# ------------------------------------------------------------------ south: the road down, the meadow


def south() -> None:
    part = P.scene.part("South")
    rng = np.random.default_rng(13)
    z1 = PLAT[3]
    steps = 4
    ramp_end = z1 + 10.0 * steps
    # the ramp down to the meadow
    drop = -LOW
    sloped(part, [(-ROAD - 0.5, z1), (ROAD + 0.5, z1), (ROAD + 0.5, ramp_end), (-ROAD - 0.5, ramp_end)],
           lambda x, z: -(z - z1) / (ramp_end - z1) * drop, 0.4, SLAB, L("slab", 0.8), under=L("slab", 0.6))
    collide_at(T(0, LOW / 2, (z1 + ramp_end) / 2) @ Ry(180), (2 * ROAD + 1.0, drop, ramp_end - z1), "road", shape="wedge")
    # walls either side of the road, stepping down with it; lanterns on
    # stone pillars at the top and the bottom
    wall_from = PLAT[3] - 12.0
    with tiles(1.3):
        for s in (-1, 1):
            xa, xb = sorted((s * (ROAD + 0.5), s * (ROAD + 3.0)))
            box(part, (xa, 0, wall_from), (xb, 2.0, z1), MOSS, c=0.1)
            collide((xa, 0, wall_from), (xb, 2.0, z1), "wallStone")
            for k in range(steps):
                za, zb = z1 + 10 * k, z1 + 10 * (k + 1)
                top = 2.0 - drop * k / steps
                box(part, (xa, LOW, za), (xb, top, zb), MOSS, c=0.1, skip=("y-",))
                collide((xa, LOW, za), (xb, top, zb), "wallStone")
    for s in (-1, 1):
        for zc, base in ((z1 - 2.5, 2.0), (ramp_end - 2.5, 2.0 - drop * (steps - 1) / steps)):
            prop("pillarLantern", s * (ROAD + 1.75), base, zc, look="wallStone",
                 boxes=[((-1.25, 0.0, -1.25), (1.25, 4.9, 1.25))])
        prop("bannerPole", s * (ROAD + 1.75), 2.0, (wall_from + z1) / 2 - 2.0, yaw=0, hit="pole", look="iron")
        # the platform's edge fenced, stone posts at the ends
        xa, xb = ROAD + 3.0, PLAT[1] - 0.4
        fence(part, (s * (xa + 0.45), 0.0, z1 - 0.4), (s * (xb - 0.45), 0.0, z1 - 0.4), 2.3, rng, ends=(True, True))
        a, b = sorted((s * xa, s * xb))
        collide((a, 0, z1 - 0.6), (b, 2.7, z1 - 0.2), "timber")
        # bushes at the walls' foot
        for z, kind in ((z1 + 14.0, "bush"), (z1 + 26.0, "flowerBush"), (z1 + 38.0, "bush"), (z1 + 52.0, "pinkBush"),
                        (z1 + 64.0, "flowerBush")):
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
    while len(trees) < 80 and tries < 8000:
        tries += 1
        x, z = float(rng.uniform(-MEADOW_X, MEADOW_X)), float(rng.uniform(z1, MEADOW_END))
        if clear(x, z, 5.0) and all(np.hypot(x - a, z - b) > 24.0 for a, b in trees):
            trees.append((x, z))
            prop(kinds[len(trees) % len(kinds)], x, LOW, z, yaw=x + z, hit="trunk")
    spots = []
    while len(spots) < 300:
        x, z = float(rng.uniform(-MEADOW_X, MEADOW_X)), float(rng.uniform(z1, MEADOW_END))
        if clear(x, z, 1.0) and all(np.hypot(x - a, z - b) > 5.0 for a, b in trees):
            spots.append((x, z))
    scatter(["grassTuft", "flowers", "rock", "grassTuft", "flowers", "bush"], spots, LOW, rng)
    for x, z, yaw in (((px0 + px1) / 2 - 10.0, pz1 + 3.5, 180.0), ((px0 + px1) / 2 + 10.0, pz1 + 3.5, 180.0),
                      (px0 - 3.5, (pz0 + pz1) / 2, 90.0), (px0 - 3.5, (pz0 + pz1) / 2 - 14.0, 90.0)):
        prop("bench", x, LOW, z, yaw=yaw, hit="box", look="timber")
    for x, z in ((px0 - 3.0, pz1 + 3.0), (px1 + 3.0, pz1 + 3.0), (px0 - 3.0, pz0 - 3.0)):
        prop("lampPost", x, LOW, z, hit="pole", look="iron")
    for x, z, kind in ((px1 + 3.0, pz0 + 4.0, "rock"), (px1 + 2.5, (pz0 + pz1) / 2, "bush"),
                       ((px0 + px1) / 2, pz0 - 3.0, "flowerBush")):
        prop(kind, x, LOW, z, yaw=x * 3)
    prop("signpost", -(ROAD + 3.6), 0.0, ROUND_Z + PATH + 1.0, yaw=25, hit="pole", look="timber")
    # on the road at the top of the ramp, between its walls
    P.entrance = look_at(np.array([0.0, 0.0, z1 - 8.0]), np.array([0.0, 0.0, 0.0]))


BOUNDS = {"n": 0, "lo": np.zeros((0, 3)), "hi": np.zeros((0, 3))}


def collider_bounds() -> tuple[np.ndarray, np.ndarray]:
    """Every collider's axis-aligned bounds (lo, hi), kept up to date."""
    corners = np.array([[a, b, c] for a in (-0.5, 0.5) for b in (-0.5, 0.5) for c in (-0.5, 0.5)])
    new = P.colliders[BOUNDS["n"]:]
    if new:
        pts = [apply(col["m"], corners * col["size"]) for col in new]
        BOUNDS["lo"] = np.vstack([BOUNDS["lo"], [q.min(0) for q in pts]])
        BOUNDS["hi"] = np.vstack([BOUNDS["hi"], [q.max(0) for q in pts]])
        BOUNDS["n"] = len(P.colliders)
    return BOUNDS["lo"], BOUNDS["hi"]


class Dresser:
    """Places things standing at height y where nothing else stands: clear
    of every collider standing there, every prop's footprint and the
    rectangles `keep` (ways to keep clear)."""

    def __init__(self, y: float, keep=(), reach: float = 4.0, ok=None):
        self.y = y
        self.ok = ok  # if given, (x, z, r) -> whether a thing may stand there
        lo, hi = collider_bounds()
        m = (hi[:, 1] > y + 0.05) & (lo[:, 1] < y + reach)
        rects = np.column_stack([lo[m, 0], hi[m, 0], lo[m, 2], hi[m, 2]])
        self.rects = np.vstack([rects, np.array(keep, float).reshape(-1, 4)])
        self.reach = reach

    def free(self, x: float, z: float, r: float) -> bool:
        if self.ok is not None and not self.ok(x, z, r):
            return False
        q = self.rects
        if len(q) and np.any((q[:, 0] - r < x) & (x < q[:, 1] + r) & (q[:, 2] - r < z) & (z < q[:, 3] + r)):
            return False
        if P.foot:
            f = np.asarray(P.foot)
            near = np.abs(f[:, 3] - self.y) < self.reach
            if np.any(near & ((f[:, 0] - x) ** 2 + (f[:, 1] - z) ** 2 < (r + 0.85 * f[:, 2]) ** 2)):
                return False
        return True

    def put(self, pid: str, x: float, z: float, yaw: float = 0.0, scale: float = 1.0, r: float | None = None,
            **kw) -> bool:
        size = size_of(pid) * scale
        rr = 0.45 * float(max(size[0], size[2])) if r is None else r
        if (kw.get("hit") or kw.get("boxes")) and r is None:
            rr = max(rr, 0.5 * float(np.hypot(size[0], size[2])))
        if not self.free(x, z, rr):
            return False
        prop(pid, x, self.y, z, yaw=yaw, scale=scale, **kw)
        if kw.get("hit") or kw.get("boxes"):
            self.rects = np.vstack([self.rects, [x - rr, x + rr, z - rr, z + rr]])
        return True

    def strew(self, area, kinds, n: int, rng: np.random.Generator, scale=(0.8, 1.2), tries: int = 8,
              margin: float = 0.0) -> int:
        """Up to n of `kinds` (by turns) at random in area (x0, x1, z0, z1),
        each colliding as HITS has it."""
        x0, x1, z0, z1 = area
        done = 0
        for k in range(n * tries):
            if done == n:
                break
            x = float(rng.uniform(x0 + margin, x1 - margin))
            z = float(rng.uniform(z0 + margin, z1 - margin))
            kind = kinds[done % len(kinds)]
            if self.put(kind, x, z, yaw=float(rng.uniform(0, 360)), scale=float(rng.uniform(*scale)),
                        **HITS.get(kind, {})):
                done += 1
        return done


BED_TOP = 0.5
FLOWERS = ["flowersPink", "flowers", "flowersYellow", "lavender", "flowersPink", "grassTuft", "flowersYellow"]
BUSHES = ["bush", "flowerBush", "pinkBush"]


def bed(part: Part, x0: float, x1: float, z0: float, z1: float, rng: np.random.Generator, kind: str,
        back: str = "z-") -> None:
    """A raised lawn bed in a stone edge, planted after the reference:
    "hedge" (clipped hedges along its `back` side, flowers before them),
    "tree" (a small tree in the middle, bushes and flowers round it) or
    "flowers" (flowering bushes, lavender and flowers)."""
    lawn_box(part, x0, x1, z0, z1, BED_TOP)
    d = Dresser(BED_TOP)
    along_x = (x1 - x0) >= (z1 - z0)
    length = (x1 - x0) if along_x else (z1 - z0)
    depth = (z1 - z0) if along_x else (x1 - x0)

    def at(u: float, v: float) -> tuple[float, float]:
        """u along the bed from its start, v across from its back side."""
        if along_x:
            return x0 + u, (z0 + v if back == "z-" else z1 - v)
        return (x0 + v if back == "x-" else x1 - v), z0 + u

    yaw_along = 0.0 if along_x else 90.0
    if kind == "hedge":
        n = max(1, int(length // 7.4))
        for k in range(n):
            x, z = at(length * (k + 0.5) / n, 1.7)
            d.put("hedge", x, z, yaw=yaw_along, r=0.1)
        m = int(length // 1.7)
        for k in range(m):
            x, z = at(length * (k + 0.5) / m + rng.uniform(-0.3, 0.3), depth - 1.1 + rng.uniform(-0.3, 0.3))
            d.put(FLOWERS[k % len(FLOWERS)], x, z, yaw=float(rng.uniform(0, 360)), scale=float(rng.uniform(0.9, 1.2)),
                  r=0.5)
    elif kind == "tree":
        x, z = at(length / 2, depth / 2)
        prop(rng.choice(["treeBlossom", "treeGreen", "treeBlossom"]), x, BED_TOP, z, yaw=float(rng.uniform(0, 360)),
             scale=0.68, hit="trunk")
        for u in (1.8, length - 1.8):
            x, z = at(u, depth / 2)
            d.put(BUSHES[int(rng.integers(3))], x, z, yaw=float(rng.uniform(0, 360)), scale=0.7, r=0.5)
        d.strew((x0 + 0.6, x1 - 0.6, z0 + 0.6, z1 - 0.6), FLOWERS, int(length * depth / 9), rng)
    else:
        n = max(1, int(length // 4.2))
        for k in range(n):
            x, z = at(length * (k + 0.5) / n, depth / 2 + rng.uniform(-0.6, 0.6))
            d.put(BUSHES[k % 3], x, z, yaw=float(rng.uniform(0, 360)), scale=float(rng.uniform(0.65, 0.8)), r=0.4)
        d.strew((x0 + 0.5, x1 - 0.5, z0 + 0.5, z1 - 0.5), ["lavender", "flowersYellow", "flowersPink", "grassTuft"],
                int(length * depth / 7), rng)


# ------------------------------------------------------------------ gardens between the ways


EDGE = (0.4, 0.24)  # a lawn's stone edging: width, height

# what a prop strewn about a garden collides as (props not named here
# don't: flowers, tufts, small rocks)
HITS = {
    "bench": {"hit": "box", "look": "timber"},
    "lampPost": {"hit": "pole", "look": "iron"},
    "lampDouble": {"hit": "pole", "look": "iron"},
    "lampCurved": {"hit": "pole", "look": "iron"},
    "barrel": {"hit": "box", "look": "timber"},
    "barrelSmall": {"hit": "box", "look": "timber"},
    "crate": {"hit": "box", "look": "crate"},
    "cart": {"hit": "box", "look": "timber"},
    "hayBale": {"hit": "box", "look": "plank"},
    "woodPile": {"hit": "box", "look": "timber"},
    "trough": {"hit": "box", "look": "timber"},
    "wheelbarrow": {"hit": "box", "look": "timber"},
    "logRack": {"hit": "box", "look": "timber"},
    "well": {"hit": "box", "look": "wallStone"},
    "urn": {"hit": "box", "look": "wallStone"},
    "barrelPlanter": {"hit": "box", "look": "timber"},
    "stonePlanter": {"hit": "box", "look": "wallStone"},
    "planter": {"hit": "box", "look": "timber"},
    "noticeBoard": {"hit": "box", "look": "timber"},
    "marketStall": {"hit": "box", "look": "timber"},
    "hedge": {"hit": "box", "look": "grass"},
    "rockMossy": {"hit": "box", "look": "rock"},
    "treeBlossom": {"hit": "trunk"},
    "treeGreen": {"hit": "trunk"},
    "treePine": {"hit": "trunk"},
}
TREES = ["treeBlossom", "treeGreen", "treeBlossom", "treeGreen", "treePine"]
SMALL = ["flowersPink", "lavender", "flowersYellow", "grassTuft", "flowers", "tuft", "flowersPink", "pebbles"]


def yaw_to(x: float, z: float, tx: float, tz: float) -> float:
    """The yaw that turns a prop's front (+Z) from (x, z) toward (tx, tz)."""
    return float(np.degrees(np.arctan2(tx - x, tz - z)))


def lawn_plan() -> list[tuple[float, float, float, float, str]]:
    """The gardens filling the square between its ways, its stalls and the
    ring (x0, x1, z0, z1, style), both sides: each kept 2 studs off the ways
    and the stalls, a strip of cobbles between. On the east side, from the
    road out: the inner block (to the inner stalls' fronts), the gardens
    round the inner stalls (to the lane), the verges before the outer
    stalls, the gardens round the outer stalls (to the round path), the
    wild strip under the cliffs; strips along the north cliffs' feet and
    the south fence. The west side mirrors it."""
    zn, zs = -(ROUND_Z - PATH) + 2.0, ROUND_Z - PATH - 2.0
    (w0a, w0b), (w1a, w1b) = [(zw - PATH - 2.0, zw + PATH + 2.0) for zw in WALKS_Z]
    rows = [(cz - STALL_Z / 2 - 2.0, cz + STALL_Z / 2 + 2.0) for cz in ROWS_Z]
    backs = [(cz - STALL_Z / 2 + 2.0, cz + STALL_Z / 2 - 2.0) for cz in ROWS_Z]
    doors = [(cz - PATH - 2.0, cz + PATH + 2.0) for cz in ROWS_Z]
    xi0, xi1 = ROAD + 2.0, INNER_X - STALL_X / 2 - 4.0
    xb0, xbk, xb1 = INNER_X - STALL_X / 2 + 2.0, INNER_X + STALL_X / 2 + 2.0, LANE_X - PATH - 2.0
    xc0, xc1 = LANE_X + PATH + 2.0, OUTER_X - STALL_X / 2 - 4.0
    xd0, xdk, xd1 = OUTER_X - STALL_X / 2 + 2.0, OUTER_X + STALL_X / 2 + 2.0, ROUND_X - PATH - 2.0
    east = [
        (xi0, xi1, zn, doors[0][0], "well"), (xi0, xi1, doors[0][1], w0a, "parterre"),
        (xi0, xi1, w0b, -ROAD - 2.0, "ring"), (xi0, xi1, ROAD + 2.0, w1a, "ring"),
        (xi0, xi1, w1b, doors[2][0], "market"), (xi0, xi1, doors[2][1], zs, "gazebo"),
        (xb0, xb1, zn, rows[0][0], "orchard"), (xbk, xb1, *backs[0], "yard"), (xb0, xb1, rows[0][1], w0a, "pergola"),
        (xb0, xb1, w0b, rows[1][0], "beds"), (xbk, xb1, *backs[1], "grove"), (xb0, xb1, rows[1][1], w1a, "orchard"),
        (xb0, xb1, w1b, rows[2][0], "pergola"), (xbk, xb1, *backs[2], "yard"), (xb0, xb1, rows[2][1], zs, "beds"),
        (xc0, xc1, zn, doors[0][0], "verge"), (xc0, xc1, doors[0][1], w0a, "verge"),
        (xc0, xc1, w0b, doors[1][0], "verge"), (xc0, xc1, doors[1][1], w1a, "verge"),
        (xc0, xc1, w1b, doors[2][0], "verge"), (xc0, xc1, doors[2][1], zs, "verge"),
        (xd0, xd1, zn, rows[0][0], "beds"), (xdk, xd1, *backs[0], "grove"), (xd0, xd1, rows[0][1], w0a, "orchard"),
        (xd0, xd1, w0b, rows[1][0], "pergola"), (xdk, xd1, *backs[1], "yard"), (xd0, xd1, rows[1][1], w1a, "orchard"),
        (xd0, xd1, w1b, rows[2][0], "beds"), (xdk, xd1, *backs[2], "grove"), (xd0, xd1, rows[2][1], zs, "pergola"),
        (ROUND_X + PATH + 2.0, PLAT[1], PLAT[2], PLAT[3] - 2.0, "wild"),
        (16.0, FALLS_X[0] - 12.0, PLAT[2], -(ROUND_Z + PATH) - 2.0, "north"),
        (FALLS_X[1] + 12.0, ROUND_X + PATH, PLAT[2], -(ROUND_Z + PATH) - 2.0, "north"),
        (ROAD + 5.0, ROUND_X + PATH, ROUND_Z + PATH + 2.0, PLAT[3] - 2.0, "south"),
    ]
    out = []
    for x0, x1, z0, z1, style in east:
        out.append((x0, x1, z0, z1, style))
        out.append((-x1, -x0, z0, z1, style))
    return out


def lawn(part: Part, rect, r_cut: float | None = None) -> None:
    """Grass flush with the cobbles but for a low stone edging round it
    (cut round the ring at r_cut, the edging following the circle there);
    walked over on the paving's collider."""
    x0, x1, z0, z1 = rect
    polys = cut_ring(x0, x1, z0, z1, r_cut) if r_cut else [[(x0, z0), (x1, z0), (x1, z1), (x0, z1)]]
    with tiles(1.4):
        for poly in polys:
            flat(part, poly, LAWN_TOP, GRASS)
    P.lawns.append((x0, x1, z0, z1, r_cut))
    w, h = EDGE
    col = L("block", 0.9)
    segs = [((x0, z0 + w / 2), (x1, z0 + w / 2)), ((x0, z1 - w / 2), (x1, z1 - w / 2)),
            ((x0 + w / 2, z0 + w), (x0 + w / 2, z1 - w)), ((x1 - w / 2, z0 + w), (x1 - w / 2, z1 - w))]
    for a, b in segs:
        for p, q in (outside(a, b, r_cut + w) if r_cut else [(a, b)]):
            beam(part, (p[0], h / 2, p[1]), (q[0], h / 2, q[1]), w, h, col, c=0.04, up=(0.0, 1.0, 0.0),
                 skip=("y-",))
    if r_cut:
        r = r_cut + w / 2
        angs = [a for a in np.arange(0.0, 360.0, 0.5)
                if x0 + w < r * np.cos(np.radians(a)) < x1 - w and z0 + w < r * np.sin(np.radians(a)) < z1 - w]
        if angs:
            a0, a1 = angs[0], angs[-1]
            seg = max(2, int((a1 - a0) / 1.5))
            annulus(part, r_cut, r_cut + w, h, seg, col, a0, a1)
            wall_ring(part, r_cut, 0.0, h, seg, L("block", 0.8), inward=True, a0=a0, a1=a1)
            wall_ring(part, r_cut + w, LAWN_TOP, h, seg, L("block", 0.8), a0=a0, a1=a1)


def low_wall(part: Part, a, b, rng: np.random.Generator, h: float = 1.5) -> None:
    """A low stone wall from a to b (x, z; along X or Z): square capped
    pillars at its ends and every 8 studs or so, the wall between them
    under a coping; their colliders meet face to face."""
    a, b = np.asarray(a, float), np.asarray(b, float)
    along = 0 if abs(b[0] - a[0]) >= abs(b[1] - a[1]) else 1
    u0, u1 = sorted((a[along], b[along]))
    v = a[1 - along]
    pw, t = 1.4, 0.8
    if u1 - u0 < 2 * pw + 1.0:
        return
    n = max(1, int(round((u1 - u0) / 8.0)))
    marks = np.linspace(u0 + pw / 2, u1 - pw / 2, n + 1)

    def bx(p0, p1, y0, y1, half, col, c, look=None, skip=("y-",)):
        lo, hi = ((p0, y0, v - half), (p1, y1, v + half)) if along == 0 else ((v - half, y0, p0), (v + half, y1, p1))
        box(part, lo, hi, col, c=c, skip=skip)
        if look:
            collide(lo, hi, look)

    for k, m in enumerate(marks):
        bx(m - pw / 2, m + pw / 2, 0.0, h + 0.45, pw / 2, jit(rng, STONE, 0.07), 0.1, "wallStone", ("y-", "y+"))
        bx(m - pw / 2 - 0.12, m + pw / 2 + 0.12, h + 0.45, h + 0.7, pw / 2 + 0.12, L("block", 0.88), 0.06)
        if k + 1 < len(marks):
            p0, p1 = m + pw / 2, marks[k + 1] - pw / 2
            bx(p0, p1, 0.0, h, t / 2, jit(rng, WALL, 0.06), 0.08, "wallStone", ("y-", "y+"))
            bx(p0, p1, h, h + 0.2, t / 2 + 0.1, L("block", 0.9), 0.05)


def walls_with_gaps(part: Part, axis: str, at: float, a0: float, a1: float, gaps, rng: np.random.Generator,
                    h: float = 1.5) -> None:
    """Low walls on the line axis = at, from a0 to a1 along the other axis,
    open over the spans `gaps`."""
    for p, q in openings(a0, a1, gaps):
        low_wall(part, (p, at) if axis == "z" else (at, p), (q, at) if axis == "z" else (at, q), rng, h)


def pen(part: Part, rect, rng: np.random.Generator, open_x: float, gate: float = 6.0) -> None:
    """A fence round a yard but on its side x = open_x (against a stall's
    back wall), a gate in the middle of the side across from it; the
    fences' colliders meet face to face."""
    x0, x1, z0, z1 = rect
    far = x1 if abs(open_x - x0) < abs(open_x - x1) else x0
    xs = sorted((open_x, far - np.sign(far - open_x) * 0.8))
    for z in (z0 + 0.8, z1 - 0.8):
        fence(part, (xs[0], 0.0, z), (xs[1], 0.0, z), 2.0, rng, ends=(True, True))
        collide((xs[0] - 0.63, 0.0, z - 0.63), (xs[1] + 0.63, 2.9, z + 0.63), "timber")
    xf = far - np.sign(far - open_x) * 0.8
    zm = (z0 + z1) / 2
    for a, b in ((z0 + 0.8, zm - gate / 2), (zm + gate / 2, z1 - 0.8)):
        fence(part, (xf, 0.0, a), (xf, 0.0, b), 2.0, rng, ends=(a != z0 + 0.8, b != z1 - 0.8))
        collide((xf - 0.63, 0.0, a + (0.63 if a == z0 + 0.8 else -0.63)),
                (xf + 0.63, 2.9, b + (-0.63 if b == z1 - 0.8 else 0.63)), "timber")


def gdresser(rect, y: float = LAWN_TOP, r_cut: float | None = None) -> Dresser:
    x0, x1, z0, z1 = rect
    ok = None if r_cut is None else (lambda x, z, r: np.hypot(x, z) > r_cut + 1.0 + r)
    return Dresser(y, ok=ok)


def strew_small(d: Dresser, rect, rng: np.random.Generator, per: float = 30.0, kinds=None, margin: float = 1.0) -> None:
    x0, x1, z0, z1 = rect
    d.strew(rect, kinds or SMALL, int((x1 - x0) * (z1 - z0) / per), rng, scale=(0.8, 1.3), margin=margin)


def trees_in(d: Dresser, rect, rng: np.random.Generator, every: float, kinds=TREES, margin: float = 6.0,
             skip=None, scale=(0.85, 1.05)) -> int:
    """Trees on a jittered grid `every` studs apart within rect."""
    x0, x1, z0, z1 = rect
    n = 0
    nx = max(1, int((x1 - x0 - 2 * margin) // every) + 1)
    nz = max(1, int((z1 - z0 - 2 * margin) // every) + 1)
    for i in range(nx):
        for j in range(nz):
            x = (x0 + x1) / 2 + (i - (nx - 1) / 2) * every + rng.uniform(-2.0, 2.0)
            z = (z0 + z1) / 2 + (j - (nz - 1) / 2) * every + rng.uniform(-2.0, 2.0)
            if skip is not None and skip(x, z):
                continue
            kind = kinds[(i + j + n) % len(kinds)]
            if d.put(kind, x, z, yaw=float(rng.uniform(0, 360)), scale=float(rng.uniform(*scale)), r=2.0,
                     **HITS[kind]):
                n += 1
    return n


def g_ring(part, rect, rng, s):
    """Round the ring: benches on an arc facing the statue, lamps between
    them, trees further out, flowers and bushes."""
    lawn(part, rect, LAWN_R)
    x0, x1, z0, z1 = rect
    d = gdresser(rect, r_cut=LAWN_R)

    def inside(x, z, m):
        return x0 + m < x < x1 - m and z0 + m < z < z1 - m

    for k, a in enumerate(np.arange(6.0, 360.0, 12.0)):
        x, z = (LAWN_R + 4.0) * np.cos(np.radians(a)), (LAWN_R + 4.0) * np.sin(np.radians(a))
        if inside(x, z, 3.6):
            d.put("bench", x, z, yaw=yaw_to(x, z, 0, 0), **HITS["bench"])
        x, z = (LAWN_R + 2.4) * np.cos(np.radians(a + 6)), (LAWN_R + 2.4) * np.sin(np.radians(a + 6))
        if k % 2 == 0 and inside(x, z, 2.0):
            d.put("lampPost", x, z, **HITS["lampPost"])
    trees_in(d, rect, rng, 17.0, skip=lambda x, z: np.hypot(x, z) < LAWN_R + 17.0)
    d.strew(rect, ["flowerBush", "pinkBush", "bush"], 8, rng, scale=(0.7, 0.9), margin=3.0)
    strew_small(d, rect, rng, 42.0)


def g_parterre(part, rect, rng, s):
    """A formal garden: a fountain in the middle, benches round it, urns,
    raised beds either side, hedges along the long sides open in the
    middle, a low wall toward the walk."""
    lawn(part, rect)
    x0, x1, z0, z1 = rect
    cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
    m = prop("fountain", cx, LAWN_TOP, cz, yaw=0.0)
    collide_at(m @ T(0, 0.775, 0) @ Rz(90), (1.55, 9.2, 9.2), "wallStone", cover="prop", shape="cylinder")
    collide_at(m @ T(0, 3.025, 0) @ Rz(90), (2.95, 3.7, 3.7), "wallStone", cover="prop", shape="cylinder")
    for dx, dz in ((0, 9.0), (0, -9.0), (9.5, 0), (-9.5, 0)):
        x, z = cx + dx, cz + dz
        prop("bench", x, LAWN_TOP, z, yaw=yaw_to(x, z, cx, cz), **HITS["bench"])
    for dx, dz in ((7.5, 7.5), (-7.5, 7.5), (7.5, -7.5), (-7.5, -7.5)):
        prop("urn", cx + dx, LAWN_TOP, cz + dz, yaw=45.0, **HITS["urn"])
    for k, (a, b) in enumerate(((cx - 34.0, cx - 17.0), (cx + 17.0, cx + 34.0))):
        bed(part, a, b, cz - 4.0, cz + 4.0, rng, "flowers" if k == 0 else "hedge", back="z-")
    for a, b in ((x0 + 3.0, cx - 38.0), (cx + 38.0, x1 - 3.0)):
        if b - a > 6.0:
            bed(part, a, b, cz - 4.0, cz + 4.0, rng, "tree", back="z-")
    d = gdresser(rect)
    for z in (z0 + 2.6, z1 - 2.6):
        for x in list(np.arange(cx - 7.5, x0 + 4.0, -7.6)) + list(np.arange(cx + 7.5, x1 - 4.0, 7.6)):
            d.put("hedge", float(x), z, yaw=0.0, r=0.2, **HITS["hedge"])
    for dx in (-13.0, 13.0):
        d.put("lampPost", cx + dx, cz - 9.0, **HITS["lampPost"])
    strew_small(d, rect, rng, 60.0)


def g_grove(part, rect, rng, s, centre: str | None = None):
    """Trees round a clearing: a well or a gazebo (or a stone planter) in
    it, benches facing it, flowers and bushes about."""
    lawn(part, rect)
    x0, x1, z0, z1 = rect
    cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
    clear = 11.0
    if centre == "well":
        prop("well", cx, LAWN_TOP, cz, yaw=0.0, **HITS["well"])
    elif centre == "gazebo":
        m = prop("gazebo", cx, LAWN_TOP, cz, yaw=180.0 if cz > 0 else 0.0)
        collide_at(m @ T(0, 0.3, 0) @ Rz(90), (0.6, 10.8, 10.8), "wallStone", cover="prop", shape="cylinder")
        for a in np.pi / 8 + np.arange(8) * np.pi / 4:
            collide_at(m @ T(4.8 * np.cos(a), 3.4, 4.8 * np.sin(a)), (0.5, 5.6, 0.5), "timber", cover="prop")
        clear = 13.0
    else:
        prop("stonePlanter", cx, LAWN_TOP, cz, yaw=0.0, **HITS["stonePlanter"])
        prop("flowerBush", cx, LAWN_TOP + 2.6, cz, yaw=30.0, scale=0.55)
        clear = 9.0
    d = gdresser(rect)
    for k, a in enumerate((45.0, 135.0, 225.0, 315.0)):
        r = clear - 3.0
        x, z = cx + r * np.cos(np.radians(a)), cz + r * np.sin(np.radians(a))
        d.put("bench", x, z, yaw=yaw_to(x, z, cx, cz), **HITS["bench"])
    for a in (0.0, 180.0):
        x, z = cx + (clear - 2.0) * np.cos(np.radians(a)), cz
        d.put("lantern_small" if centre else "lampPost", x, z, **({} if centre else HITS["lampPost"]))
    trees_in(d, rect, rng, 15.0, skip=lambda x, z: np.hypot(x - cx, z - cz) < clear + 6.0)
    d.strew(rect, ["bush", "flowerBush", "pinkBush", "rockMossy"], int((x1 - x0) * (z1 - z0) / 260), rng,
            scale=(0.65, 0.9), margin=3.0)
    strew_small(d, rect, rng, 46.0)


def g_yard(part, rect, rng, s):
    """A work yard behind a stall: dirt, fenced but against the stall, a
    gate across from it; a wood pile, hay, a cart, a wheelbarrow, a trough,
    barrels, crates, sacks, a lamp."""
    x0, x1, z0, z1 = rect
    open_x = x0 if s > 0 else x1  # the stall's side
    pen(part, rect, rng, open_x)
    d = Dresser(0.0, keep=[(x0, x1, z0, z0 + 1.6), (x0, x1, z1 - 1.6, z1)])
    far = x1 if s > 0 else x0
    zm = (z0 + z1) / 2
    d.put("lampPost", far - s * 2.4, zm + 4.6, **HITS["lampPost"])
    kinds = ["woodPile", "hayBale", "cart", "barrel", "crate", "wheelbarrow", "trough", "hayBale", "logRack",
             "barrelSmall", "crate", "hayBale", "barrel"]
    inner = (min(open_x + s * 1.5, far - s * 4.0), max(open_x + s * 1.5, far - s * 4.0), z0 + 2.4, z1 - 2.4)
    for k in range(len(kinds) * 6):
        kind = kinds[k % len(kinds)]
        x = float(rng.uniform(inner[0], inner[1]))
        z = float(rng.uniform(inner[2], inner[3]))
        d.put(kind, x, z, yaw=float(rng.choice([0.0, 90.0, 180.0, 270.0]) + rng.uniform(-12, 12)), **HITS[kind])
    d.strew(inner, ["sack", "crateSmall", "bucket", "tuft", "pebbles", "grassTuft"], 16, rng, scale=(0.9, 1.1))


def g_pergola(part, rect, rng, s):
    """Pergolas with benches under them, a double lamp between, flower pots
    by their posts, lavender along the edges."""
    lawn(part, rect)
    x0, x1, z0, z1 = rect
    cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
    posts = [((sx * 3.2 - 0.25, 0, sz * 2.0 - 0.25), (sx * 3.2 + 0.25, 5.6, sz * 2.0 + 0.25))
             for sx in (-1, 1) for sz in (-1, 1)]
    for dx in (-16.0, 16.0):
        x = cx + dx
        prop("pergola", x, LAWN_TOP, cz, yaw=0.0, boxes=posts, look="timber")
        prop("bench", x, LAWN_TOP, cz - 0.4, yaw=0.0, scale=0.88, **HITS["bench"])
        for sx in (-1, 1):
            for sz in (-1, 1):
                prop("flowerPot", x + sx * 4.4, LAWN_TOP, cz + sz * 2.0, yaw=float(rng.uniform(0, 360)))
    d = gdresser(rect)
    d.put("lampDouble", cx, cz, yaw=90.0, **HITS["lampDouble"])
    for dx in (-6.0, 6.0):
        d.put("barrelPlanter", cx + dx, cz + (4.0 if dx > 0 else -4.0), **HITS["barrelPlanter"])
    for z in (z0 + 1.6, z1 - 1.6):
        for x in np.arange(x0 + 1.6, x1 - 1.2, 2.8):
            d.put("lavender", float(x + rng.uniform(-0.3, 0.3)), z + float(rng.uniform(-0.3, 0.3)),
                  yaw=float(rng.uniform(0, 360)), scale=float(rng.uniform(0.9, 1.2)), r=0.3)
    d.strew(rect, ["flowerBush", "pinkBush"], 4, rng, scale=(0.6, 0.8), margin=4.0)
    strew_small(d, rect, rng, 56.0)


def g_orchard(part, rect, rng, s):
    """Fruit trees in rows, hay bales and a cart under them, flowers."""
    lawn(part, rect)
    x0, x1, z0, z1 = rect
    d = gdresser(rect)
    trees_in(d, rect, rng, 14.0, kinds=["treeGreen", "treeBlossom", "treeGreen"], margin=6.5, scale=(0.75, 0.95))
    for kind in ("cart", "hayBale", "hayBale", "wheelbarrow", "barrel"):
        for _ in range(20):
            x, z = float(rng.uniform(x0 + 4, x1 - 4)), float(rng.uniform(z0 + 3.5, z1 - 3.5))
            if d.put(kind, x, z, yaw=float(rng.uniform(0, 360)), **HITS[kind]):
                break
    strew_small(d, rect, rng, 40.0)


def g_beds(part, rect, rng, s):
    """Raised beds of flowers, hedges and a small tree in a row, benches
    and barrel planters between them, a notice board."""
    lawn(part, rect)
    x0, x1, z0, z1 = rect
    cz = (z0 + z1) / 2
    depth = min(8.0, z1 - z0 - 8.0)
    n = max(1, int((x1 - x0 - 4.0) // 19.0))
    width = (x1 - x0 - 4.0) / n
    kinds = ["flowers", "hedge", "tree", "flowers"]
    for k in range(n):
        a = x0 + 2.0 + width * k + 3.0
        b = a + width - 6.0
        bed(part, a, b, cz - depth / 2, cz + depth / 2, rng, kinds[(k + int(cz)) % len(kinds)],
            back="z-" if k % 2 else "z+")
    d = gdresser(rect)
    for k in range(n + 1):
        x = x0 + 2.0 + width * k
        if x0 + 3.0 < x < x1 - 3.0:
            d.put("barrelPlanter", x, cz, **HITS["barrelPlanter"])
    side = z1 - 2.3 if cz > 0 else z0 + 2.3
    for k in range(n):
        x = x0 + 2.0 + width * (k + 0.5)
        if k == n // 2:
            d.put("noticeBoard", x, side, yaw=0.0 if cz < 0 else 180.0, **HITS["noticeBoard"])
        else:
            d.put("bench", x, side, yaw=yaw_to(x, side, x, cz), **HITS["bench"])
    strew_small(d, rect, rng, 48.0)


def g_verge(part, rect, rng, s):
    """Beside a lane: hedges along the stalls' side, a tree, benches facing
    the lane, a curved lamp over it, flowers."""
    lawn(part, rect)
    x0, x1, z0, z1 = rect
    lane = x0 if s > 0 else x1
    back = x1 if s > 0 else x0
    cz = (z0 + z1) / 2
    d = gdresser(rect)
    for z in np.arange(z0 + 4.5, z1 - 3.0, 7.6):
        d.put("hedge", back - s * 2.2, float(z), yaw=90.0, r=0.2, **HITS["hedge"])
    d.put(TREES[int(abs(cz)) % 3], (x0 + x1) / 2 + s * 1.5, cz, yaw=float(rng.uniform(0, 360)), scale=0.85, r=2.0,
          **HITS["treeGreen"])
    for dz in (-10.0, 10.0):
        x, z = lane + s * 2.0, cz + dz
        if z0 + 4.0 < z < z1 - 4.0:
            d.put("bench", x, z, yaw=-s * 90.0, **HITS["bench"])
    d.put("lampCurved", lane + s * 0.9, cz + (16.0 if z1 - z0 > 36 else 0.0) * np.sign(cz or 1.0), yaw=90.0 + s * 90.0,
          **HITS["lampCurved"])
    d.strew(rect, ["flowerBush", "pinkBush", "barrelPlanter"], 3, rng, scale=(0.7, 0.9), margin=3.0)
    strew_small(d, rect, rng, 40.0)


def g_market(part, rect, rng, s):
    """Market stalls on the cobbles in two rows, facing the ways either
    side, a well between them, carts, crates, barrels and sacks."""
    x0, x1, z0, z1 = rect
    cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
    prop("buntingWide", cx - 15.0, 0.0, cz, yaw=0.0, boxes=WIDE_POSTS, look="timber")
    d = Dresser(0.0)
    n = int((x1 - x0 - 6.0) // 15.0)
    for k in range(n):
        x = cx + (k - (n - 1) / 2) * 15.0
        d.put("marketStall", x, z1 - 3.4, yaw=0.0, **HITS["marketStall"])
    for k in range(n - 1):
        x = cx + (k - (n - 2) / 2) * 15.0
        d.put("marketStall", x, z0 + 3.4, yaw=180.0, **HITS["marketStall"])
    d.put("well", cx, cz, **HITS["well"])
    for dx in (-24.0, 24.0):
        d.put("lampPost", cx + dx, cz, **HITS["lampPost"])
    goods = ["crate", "barrel", "cart", "sack", "crateSmall", "barrelSmall", "hayBale", "sack"]
    for k in range(60):
        kind = goods[k % len(goods)]
        x, z = float(rng.uniform(x0 + 3, x1 - 3)), float(rng.uniform(z0 + 7.5, z1 - 7.5))
        if abs(x - cx) < 6.0 and abs(z - cz) < 6.0:
            continue
        d.put(kind, x, z, yaw=float(rng.uniform(0, 360)), **HITS.get(kind, {}))


def g_wild(part, rect, rng, s):
    """Under the cliffs: long grass, mossy rocks, bushes, pines and
    green trees, lavender and flowers."""
    lawn(part, rect)
    x0, x1, z0, z1 = rect
    d = gdresser(rect)
    trees_in(d, rect, rng, 26.0, kinds=["treePine", "treeGreen", "treePine", "treeBlossom"], margin=7.0,
             scale=(0.8, 1.05))
    d.strew(rect, ["rockMossy", "bush", "rock", "flowerBush", "pinkBush", "rockMossy"],
            int((x1 - x0) * (z1 - z0) / 90), rng, scale=(0.6, 1.0), margin=2.5)
    strew_small(d, rect, rng, 24.0, kinds=SMALL + ["grassTuft", "grassTuft", "lavender"])


def g_strip(part, rect, rng, s):
    """Along the north cliffs' feet or the south fence: raised beds at the
    back, benches and lamps before the gaps between them."""
    lawn(part, rect)
    x0, x1, z0, z1 = rect
    north = z0 < 0
    bz0, bz1 = (z0 + 0.8, z0 + 6.0) if north else (z1 - 6.0, z1 - 0.8)
    front = z1 - 2.2 if north else z0 + 2.2
    n = max(1, int((x1 - x0) // 22.0))
    width = (x1 - x0) / n
    kinds = ["hedge", "flowers", "tree", "flowers"]
    d = None
    spots = []
    for k in range(n):
        a, b = x0 + width * k + 3.0, x0 + width * (k + 1) - 3.0
        bed(part, a, b, bz0, bz1, rng, kinds[k % len(kinds)], back="z-" if north else "z+")
        spots.append(x0 + width * k)
    spots.append(x1)
    d = gdresser(rect)
    for k, x in enumerate(spots[1:-1]):
        if k % 2 == 0:
            d.put("lampPost", x, (bz0 + bz1) / 2, **HITS["lampPost"])
        else:
            d.put("urn", x, (bz0 + bz1) / 2, yaw=45.0, **HITS["urn"])
    for k in range(n):
        x = x0 + width * (k + 0.5)
        d.put("bench", x, front, yaw=0.0 if north else 180.0, **HITS["bench"])
    strew_small(d, rect, rng, 44.0)


GARDENS = {"ring": g_ring, "parterre": g_parterre, "well": lambda *a: g_grove(*a, centre="well"),
           "gazebo": lambda *a: g_grove(*a, centre="gazebo"), "grove": g_grove, "yard": g_yard,
           "pergola": g_pergola, "orchard": g_orchard, "beds": g_beds, "verge": g_verge, "market": g_market,
           "wild": g_wild, "north": g_strip, "south": g_strip}


def arch_over(part: Part, x: float, zc: float, rng: np.random.Generator) -> None:
    """A stone archway over a walk 2·PATH wide at x, its piers either side
    (their colliders), a lantern hung under its crown."""
    pw, h = 1.4, 6.0
    for sz in (-1, 1):
        za, zb = sorted((zc + sz * PATH, zc + sz * (PATH + pw)))
        with tiles(0.8):
            box(part, (x - pw / 2, 0.0, za), (x + pw / 2, h, zb), jit(rng, STONE, 0.06), c=0.1, skip=("y-",))
        box(part, (x - pw / 2 - 0.15, h, za - 0.15), (x + pw / 2 + 0.15, h + 0.3, zb + 0.15), L("block", 0.88), c=0.06)
        collide((x - pw / 2, 0.0, za), (x + pw / 2, h, zb), "wallStone")
    voussoir_arch(part, T(x, 0.3, zc) @ Ry(90), 2 * PATH, 1.1, pw, h, rng, n=11)
    prop("hangLantern", x, h + 0.3 + PATH - 0.15 - size_of("hangLantern")[1], zc)


def gardens() -> None:
    """Low walls along the round path's inner edge and before the
    parterres; archways where the walks leave the road and meet the round
    path; lamps along the road and round the ring; bunting across the
    walks, the lanes and the road; then every garden in the plan."""
    part = P.scene.part("Gardens")
    rng = np.random.default_rng(53)
    xi0, xi1 = ROAD + 2.0, INNER_X - STALL_X / 2 - 4.0
    xm = (xi0 + xi1) / 2
    for s in (-1, 1):
        # low walls along the round path's inner edge, open where the walks
        # (their archways) and the stalls' yards meet it
        x = s * (ROUND_X - PATH - 1.0)
        gaps = [(zw - PATH - 1.4, zw + PATH + 1.4) for zw in WALKS_Z] + [(cz - 3.0, cz + 3.0) for cz in ROWS_Z]
        walls_with_gaps(part, "x", x, -(ROUND_Z - PATH), ROUND_Z - PATH, gaps, rng)
        # the north parterre's side along the walk, open in the middle
        xa, xb = sorted((s * (xi0 + 1.0), s * (xi1 - 1.0)))
        walls_with_gaps(part, "z", WALKS_Z[0] - PATH - 1.0, xa, xb, [(s * xm - 4.0, s * xm + 4.0)], rng, h=1.2)
        # archways over the walks at both ends
        for zw in WALKS_Z:
            arch_over(part, s * (ROAD + 1.3), zw, rng)
            arch_over(part, s * (ROUND_X - PATH - 1.0), zw, rng)
        # lamps along the road
        for z in (-148.0, -130.0, -95.0, -72.0, 72.0, 95.0, 130.0, 148.0):
            prop("lampPost", s * (ROAD + 1.3), 0.0, z, **HITS["lampPost"])
        # bunting across the walks (through the parterre wall's opening)
        # and the lanes
        posts = [((-5.55, 0, -0.55), (-4.45, 8.4, 0.55)), ((4.45, 0, -0.55), (5.55, 8.4, 0.55))]
        for zw in WALKS_Z:
            for x in (xm, (OUTER_X + STALL_X / 2 + ROUND_X - PATH) / 2):
                prop("bunting", s * x, 0.0, zw, yaw=90.0, scale=1.15, look="timber", boxes=posts)
        for z in (-130.0, -85.0, -30.0, 30.0, 85.0, 130.0):
            prop("bunting", s * LANE_X, 0.0, z, yaw=0.0, scale=1.15, look="timber", boxes=posts)
    for z in (-136.0, 136.0):
        prop("buntingWide", 0.0, 0.0, z, yaw=0.0, boxes=WIDE_POSTS, look="timber")
    # lamps round the ring, between its curb and the lawns
    for a in np.arange(22.5, 360.0, 45.0):
        r = (ROAD_R + CURB_W + LAWN_R) / 2
        prop("lampPost", r * np.cos(np.radians(a)), 0.0, r * np.sin(np.radians(a)), **HITS["lampPost"])
    for k, (x0, x1, z0, z1, style) in enumerate(lawn_plan()):
        s = 1 if x0 + x1 > 0 else -1
        GARDENS[style](P.scene.part(f"Garden{k // 12}"), (x0, x1, z0, z1), np.random.default_rng(600 + k), s)


# ------------------------------------------------------------------ flowers in the grass


PETALS = [np.array(c) for c in ((0.97, 0.96, 0.92), (0.98, 0.74, 0.84), (0.80, 0.72, 0.97), (1.0, 0.87, 0.38),
                                (0.97, 0.96, 0.92), (0.99, 0.62, 0.55))]
HEART = np.array([1.0, 0.8, 0.25])


def daisy(part: Part, x: float, y: float, z: float, r: float, col, turn: float) -> None:
    """A little flat flower lying on the grass: six petals round a raised
    heart."""
    pts = [(x + r * np.cos(turn + a), y + 0.05, z + r * np.sin(turn + a)) for a in np.arange(6) * np.pi / 3]
    polygon(part, np.eye(4), pts, col, outward=(x, y - 1.0, z))
    h = r * 0.35
    tip = (x, y + 0.1, z)
    base = [(x + h * np.cos(turn + a), y + 0.055, z + h * np.sin(turn + a)) for a in np.arange(3) * 2 * np.pi / 3]
    for i in range(3):
        polygon(part, np.eye(4), [base[i], base[(i + 1) % 3], tip], HEART, outward=(x, y, z))


def flowers() -> None:
    """Clusters of little flowers over the lawns, the valley's grass and the
    meadow, where nothing stands."""
    part = P.scene.part("Flowers")
    rng = np.random.default_rng(59)
    areas = [(x0, x1, z0, z1, LAWN_TOP, r) for x0, x1, z0, z1, r in P.lawns]
    for s in (-1, 1):
        a, b = sorted((s * (ROAD + 6.0), s * (VALLEY_X - 2.0)))
        areas.append((a, b, VALLEY_END + 4.0, GATE_Z[0] - 4.0, 0.0, None))
        a, b = sorted((s * (ROAD + 6.0), s * (MEADOW_X - 4.0)))
        areas.append((a, b, PLAT[3] + 10.0, MEADOW_END - 4.0, LOW, None))
    for x0, x1, z0, z1, y, r_cut in areas:
        d = Dresser(y, ok=None if r_cut is None else (lambda x, z, r, rc=r_cut: np.hypot(x, z) > rc + 1.0 + r),
                    reach=1.0)
        n = int((x1 - x0) * (z1 - z0) / (150.0 if y == LAWN_TOP else 420.0))
        for _ in range(n):
            cx, cz = rng.uniform(x0 + 1.5, x1 - 1.5), rng.uniform(z0 + 1.5, z1 - 1.5)
            if not d.free(cx, cz, 1.6):
                continue
            col = PETALS[int(rng.integers(len(PETALS)))]
            for _ in range(int(rng.integers(5, 11))):
                a, rr = rng.uniform(0, 2 * np.pi), 1.5 * np.sqrt(rng.uniform())
                daisy(part, cx + rr * np.cos(a), y, cz + rr * np.sin(a), float(rng.uniform(0.2, 0.32)),
                      col * rng.uniform(0.92, 1.0), float(rng.uniform(0, np.pi)))


def door_ways() -> list[tuple[float, float, float, float]]:
    """Before each stall's door: kept clear."""
    out = []
    for cx, cz, o in STALLS:
        xa, xb = sorted((cx - o * (STALL_X / 2 + 4.5), cx - o * STALL_X / 2))
        out.append((xa, xb, cz - PATH, cz + PATH))
    return out


def dress_square() -> None:
    """The square's last details: planters before the stalls' fences either
    side of their doors, tufts of grass and pebbles between the cobbles."""
    rng = np.random.default_rng(23)
    d = Dresser(0.0, path_rects() + door_ways() + [(-ROAD - 0.5, ROAD + 0.5, PLAT[2], PLAT[3])])
    for cx, cz, o in STALLS:
        x = cx - o * (STALL_X / 2 + 1.7)
        for u in (-15.0, 13.0):
            d.put("planter", x, cz + o * u, yaw=90.0, r=1.3, hit="box", look="timber")
    tufts = Dresser(0.0, reach=1.0, ok=lambda x, z, r: np.hypot(x, z) > CUT_R + 0.5 + r)
    for r in P.cobble:
        x0, x1, z0, z1 = r
        n = int((x1 - x0) * (z1 - z0) / 95.0)
        tufts.strew((x0, x1, z0, z1), ["tuft", "tuft", "grassTuft", "tuft", "pebbles"], n, rng, scale=(0.8, 1.3),
                    tries=3)


def lip(part: Part, axis: str, at: float, a0: float, a1: float, o: int, top: float, rng: np.random.Generator,
        drips: bool = True, c: float = 0.06) -> None:
    """Grass over the top edge of a face on the line axis = at (along the
    other axis from a0 to a1), the face looking o (+1 or -1) along `axis`;
    with `drips`, tufts of it hanging down the face. Not where water runs
    over the edge."""
    holes = []
    for w in P.water:
        wc, hs = w["m"][:3, 3], w["size"] / 2
        u, v = (0, 2) if axis == "x" else (2, 0)
        if abs(wc[u] - at) < hs[u] + 0.6 and wc[1] - hs[1] < top + 0.5 and wc[1] + hs[1] > top - 1.0:
            holes.append((wc[v] - hs[v] - 0.4, wc[v] + hs[v] + 0.4))
    pieces = [(a0, a1)]
    for h0, h1 in holes:
        pieces = [q for a, b in pieces for q in ((a, min(b, h0)), (max(a, h1), b)) if q[1] - q[0] > 0.4]

    def bx(u0: float, u1: float, v0: float, v1: float, y0: float, y1: float, col, c: float, **kw) -> None:
        u0, u1 = sorted((u0, u1))
        lo, hi = ((u0, y0, v0), (u1, y1, v1)) if axis == "x" else ((v0, y0, u0), (v1, y1, u1))
        box(part, lo, hi, col, c=c, **kw)

    for a, b in pieces:
        bx(at - o * 0.35, at + o * 0.4, a, b, top - 0.45, top + 0.1, jit(rng, GRASS, 0.08), c)
        if not drips:
            continue
        v = a + rng.uniform(0.3, 1.5)
        while True:
            w, ln = rng.uniform(0.5, 1.2), rng.uniform(0.4, 1.5)
            if v + w > b - 0.2:
                break
            bx(at + o * 0.04, at + o * 0.3, v, v + w, top - 0.45 - ln, top - 0.45, jit(rng, GRASS, 0.14), 0.0,
               skip=("y+",))
            v += w + rng.uniform(0.6, 2.6)


def ground_at(x: float, z: float) -> float | None:
    """The height of the ground at (x, z) beside the cliffs: a cliff's top,
    the square's or the valley's (0), the meadow's (LOW); None for the
    mountains."""
    for xa, xb, za, zb, top in P.cliffs:
        if xa < x < xb and za < z < zb:
            return top
    if PLAT[0] < x < PLAT[1] and PLAT[2] < z < PLAT[3]:
        return 0.0
    if abs(x) < VALLEY_X and z < PLAT[2]:
        return 0.0
    if z > PLAT[3]:
        return LOW
    return None


def dress_cliffs() -> None:
    """Grass over every cliff edge that shows, hanging down its face; on
    the two lower tiers' tops bushes, mossy rocks and flowers."""
    part = P.scene.part("Cliffs")
    rng = np.random.default_rng(29)
    for xa, xb, za, zb, top in P.cliffs:
        for axis, at, a0, a1, o in (("x", xa, za, zb, -1), ("x", xb, za, zb, 1), ("z", za, xa, xb, -1),
                                    ("z", zb, xa, xb, 1)):
            mid = (a0 + a1) / 2
            x, z = (at + o * 0.5, mid) if axis == "x" else (mid, at + o * 0.5)
            g = ground_at(x, z)
            if g is not None and g < top - 0.5:
                lip(part, axis, at, a0, a1, o, top, rng)
    water_x = [(s * FALLS_X[0], s * FALLS_X[1]) for s in (-1, 1)]
    keep = [(min(a, b) - 1.0, max(a, b) + 1.0, NORTH_END, PLAT[2] + 1.0) for a, b in water_x]
    kinds = ["bush", "flowersPink", "rockMossy", "lavender", "flowerBush", "grassTuft", "pinkBush", "flowersYellow",
             "rock", "tuft"]
    for xa, xb, za, zb, top in P.cliffs:
        if top > 45.0:
            continue
        d = Dresser(top, keep)
        n = int((xb - xa) * (zb - za) / 70.0)
        d.strew((xa, xb, za, zb), kinds[int(rng.integers(len(kinds))):] + kinds, n, rng, scale=(0.7, 1.1), margin=1.2)


def rail(part: Part, p0, p1, h: float, rng: np.random.Generator, ends=(True, True), kerb: bool = True) -> None:
    """A fence (along X or Z) and its collider."""
    fence(part, p0, p1, h, rng, ends=ends, kerb=kerb)
    p0, p1 = np.asarray(p0, float), np.asarray(p1, float)
    lo, hi = np.minimum(p0, p1) - [0.63, 0, 0.63], np.maximum(p0, p1) + [0.63, 0, 0.63]
    hi[1] = p0[1] + h + 0.9 + (0.45 if kerb else 0.0)
    collide(lo, hi, "timber")


WIDE_POSTS = [((-10.55, 0, -0.55), (-9.45, 8.6, 0.55)), ((9.45, 0, -0.55), (10.55, 8.6, 0.55))]


def dress_valley() -> None:
    """Down the valley: fences on stone kerbs either side of the road, bunting
    across it, flowers, rocks and bushes on the grass, a signpost."""
    part = P.scene.part("Valley")
    rng = np.random.default_rng(31)
    z_top = GATE_Z[0] - 6.0
    for s in (-1, 1):
        for z0 in np.arange(z_top, VALLEY_END + 30.0, -30.0):
            rail(part, (s * 12.8, 0.0, float(z0)), (s * 12.8, 0.0, float(z0) - 22.0), 2.0, rng)
    for z in np.arange(z_top - 40.0, VALLEY_END + 20.0, -70.0):
        prop("buntingWide", 0.0, 0.0, float(z), yaw=0.0, boxes=WIDE_POSTS, look="timber")
    prop("signpost", 15.5, 0.0, z_top - 25.0, yaw=-70, hit="pole", look="timber")
    d = Dresser(0.0, [(-14.0, 14.0, VALLEY_END - 8.0, PLAT[2] + 4.0)])
    kinds = ["flowersPink", "grassTuft", "lavender", "rock", "flowersYellow", "bush", "tuft", "flowers", "rockMossy",
             "pinkBush", "pebbles"]
    for s in (-1, 1):
        a, b = sorted((s * 14.0, s * (VALLEY_X - 1.0)))
        d.strew((a, b, VALLEY_END + 2.0, GATE_Z[0] - 6.0), kinds, 160, rng, scale=(0.7, 1.2))


def dress_lake() -> None:
    """The lake's shore: mossy rocks along the water, tufts and flowers
    between them, fences on kerbs either side of the way down, bushes and
    rocks on the strips beside the water."""
    part = P.scene.part("Valley")
    rng = np.random.default_rng(37)
    wx, wz = WATER
    for s in (-1, 1):
        rail(part, (s * 18.0, 0.0, wz + 10.0), (s * (VALLEY_X - 4.0), 0.0, wz + 10.0), 2.0, rng)
    d = Dresser(0.0, [(-wx - 0.5, wx + 0.5, LAKE[1], wz + 0.2), (-9.0, 9.0, wz, VALLEY_END)])
    for x in np.arange(-wx + 3.0, wx - 2.0, 7.0):
        d.put("rockMossy", float(x + rng.uniform(-1.5, 1.5)), wz + 1.9, yaw=float(rng.uniform(0, 360)),
              scale=float(rng.uniform(0.45, 0.65)), r=0.9)
    d.strew((-wx, wx, wz + 0.5, wz + 9.0), ["grassTuft", "lavender", "flowersPink", "tuft", "flowersYellow"], 90, rng,
            scale=(0.8, 1.3))
    for s in (-1, 1):
        a, b = sorted((s * (wx + 0.8), s * (LAKE[0] - 1.0)))
        d.strew((a, b, LAKE[1] + 2.0, wz + 8.0), ["bush", "rockMossy", "flowerBush", "grassTuft", "flowersPink", "rock",
                                                  "lavender", "pinkBush"], 44, rng, scale=(0.7, 1.1))
        a, b = sorted((s * (VALLEY_X + 2.0), s * (LAKE[0] - 1.0)))
        d.strew((a, b, wz + 1.0, VALLEY_END - 1.0), ["bush", "flowersPink", "rock", "grassTuft", "treePine",
                                                     "lavender", "treeGreen"], 30, rng, scale=(0.8, 1.1))


def dress_meadow() -> None:
    """The meadow: stepping stones from the road to the pond, a fence round
    two sides of the pond, a curved lamp over the stones, a sign at the
    ramp's foot, bunting across the road, flowers all over."""
    part = P.scene.part("South")
    rng = np.random.default_rng(41)
    px0, px1, pz0, pz1 = POND
    zc = (pz0 + pz1) / 2
    rail(part, (px1 + 2.5, LOW, pz0 - 1.0), (px1 + 2.5, LOW, pz1 - 1.0), 2.0, rng, kerb=False)
    for xa, xb in ((px0 + 2.0, (px0 + px1) / 2 - 3.0), ((px0 + px1) / 2 + 3.0, px1 + 0.6)):
        rail(part, (xa, LOW, pz0 - 2.5), (xb, LOW, pz0 - 2.5), 2.0, rng, kerb=False)
    d = Dresser(LOW, [(-ROAD - 1.0, ROAD + 1.0, PLAT[3], MEADOW_END), (px0 - 0.5, px1 + 0.5, pz0 - 0.5, pz1 + 0.5)])
    for x in np.arange(ROAD + 4.0, px0 - 6.0, 5.2):
        d.put("steppingStones", float(x), zc + float(rng.uniform(-0.6, 0.6)), yaw=float(rng.uniform(-12, 12)), r=1.4)
    for x in (40.0, 90.0):
        d.put("lampCurved", x, zc + 4.2, yaw=90.0, hit="pole", look="iron")
    d.put("hangingSign", -(ROAD + 4.5), PLAT[3] + 46.0, yaw=90.0, hit="pole", look="timber")
    prop("buntingWide", 0.0, LOW, PLAT[3] + 56.0, yaw=0.0, boxes=WIDE_POSTS, look="timber")
    kinds = ["flowersPink", "lavender", "flowersYellow", "grassTuft", "flowers", "tuft", "pinkBush", "pebbles"]
    for s in (-1, 1):
        a, b = sorted((s * (ROAD + 2.0), s * (MEADOW_X - 4.0)))
        d.strew((a, b, PLAT[3] + 12.0, MEADOW_END - 6.0), kinds, 240, rng, scale=(0.8, 1.3), tries=6)


def dress_gate() -> None:
    """Before the gate: beds of flowers along the wall's foot."""
    part = P.scene.part("Gate")
    rng = np.random.default_rng(43)
    w1 = WALL_Z[1]
    for s in (-1, 1):
        xa, xb = sorted((s * 17.5, s * (TOWER[0] - 0.4)))
        bed(part, xa, xb, w1 + 0.1, PLAT[2] - 0.2, rng, "flowers", back="z-")


FOAM = np.array([0.93, 0.97, 1.0])
SPRAY = np.array([0.80, 0.92, 0.99])


def foam() -> None:
    """White water: a curl of it over each fall's lip, puffs of it heaped
    where each fall lands."""
    part = P.scene.part("Foam")
    rng = np.random.default_rng(47)
    ball = [(0.0, -1.0), (0.7, -0.72), (1.0, 0.0), (0.7, 0.72), (0.0, 1.0)]
    for w in P.water:
        if w["kind"] != "fall":
            continue
        c, hs = w["m"][:3, 3], w["size"] / 2
        top, front = c[1] + hs[1], c[2] + hs[2]
        a, b = np.array([c[0] - hs[0] + 0.1, top + 0.1, front]), np.array([c[0] + hs[0] - 0.1, top + 0.1, front])
        n, r = float(np.linalg.norm(b - a)), 0.32
        lathe(part, kit.frame_between(a, b) @ Rz(-90),
              [(r * 0.5, -n / 2), (r, -n / 2 + 0.2), (r, n / 2 - 0.2), (r * 0.5, n / 2)], 7, SPRAY)
    for sp in P.splashes:
        x0, y, z = sp["at"]
        half = sp["width"] / 2
        for k in range(int(sp["width"] * 1.6) + 3):
            x = x0 + rng.uniform(-half - 0.4, half + 0.4)
            zz = z + rng.uniform(-0.6, 1.4)
            r = float(rng.uniform(0.45, 1.1))
            col = FOAM if k % 3 else SPRAY
            lathe(part, T(x, y + r * 0.15, zz), [(a * r, b * r * 0.8) for a, b in ball], 6, col,
                  phase=float(rng.uniform(0, 1)))


# Roblox's terrain grass (Server.Systems.PlazaGrass): blades growing up
# through the grass from terrain laid just under it, on the terrain's own
# grid (PlazaLayout.ORIGIN is on it too), so each cell is all grass or none
TERRAIN_GRID = 4.0
# props the blades may grow round and through: inside a trunk, a hedge or a
# bush's core they don't show, and round flowers and tufts they belong
PLANTS = ("tree", "bush", "flowerBush", "pinkBush", "hedge", "lavender", "grassTuft", "tuft", "flowers", "pebbles")
GRASS_ROOM = 3.0  # anything standing within this of the grass, above it, is kept clear of blades


def grass() -> None:
    """Where the terrain grass grows: TERRAIN_GRID-stud cells of the grass
    people walk on (the lawns inside their edging, the valley, round the lake and
    the meadow) with nothing on them the blades would poke up through: no
    water (nor its banks), wall, fence, path, bench, rock, planter or any
    other prop but plants. Merged into rectangles, P.grass: (x0, x1, z0, z1,
    top)."""
    g = TERRAIN_GRID
    areas = []  # (x0, x1, z0, z1, top, r_min)
    m = EDGE[0] + 0.6
    for x0, x1, z0, z1, r_cut in P.lawns:
        areas.append((x0 + m, x1 - m, z0 + m, z1 - m, LAWN_TOP, r_cut + EDGE[0] + 1.0 if r_cut else 0.0))
    for s in (-1, 1):
        a, b = sorted((s * (ROAD + 2.0), s * (VALLEY_X - 2.0)))
        areas.append((a, b, VALLEY_END + 2.0, GATE_Z[0] - 2.0, 0.0, 0.0))
    lx, lz = LAKE
    wx, wz = WATER
    for a, b, c, d in rect_minus(-lx + 2.0, lx - 2.0, lz + 2.0, VALLEY_END, (-wx - 4.0, wx + 4.0, lz + 2.0, wz + 4.0)):
        areas.append((a, b, c, d, 0.0, 0.0))
    px0, px1, pz0, pz1 = POND
    for a, b, c, d in rect_minus(-MEADOW_X + 2.0, MEADOW_X - 2.0, PLAT[3] + 2.0, MEADOW_END - 2.0,
                                 (px0 - 4.0, px1 + 4.0, pz0 - 4.0, pz1 + 4.0)):
        areas.append((a, b, c, d, LOW, 0.0))

    levels = sorted({a[4] for a in areas})
    blocked: dict[float, set] = {t: set() for t in levels}

    def block(x0, x1, z0, z1, ylo, yhi, margin, below=0.3):
        for t in levels:
            if ylo < t + GRASS_ROOM and yhi > t + below:
                for i in range(int(np.floor((x0 - margin) / g)), int(np.ceil((x1 + margin) / g))):
                    for j in range(int(np.floor((z0 - margin) / g)), int(np.ceil((z1 + margin) / g))):
                        blocked[t].add((i, j))

    def bounds(mtx, size):
        half = np.abs(mtx[:3, :3]) @ (np.asarray(size, float) / 2)
        c = mtx[:3, 3]
        return c - half, c + half

    for p in P.props:
        if p["id"].startswith(PLANTS):
            continue
        foot = PROPS[p["id"]]["foot"]
        lo, hi = np.array(foot["min"]) * p["scale"], np.array(foot["max"]) * p["scale"]
        corners = np.array([[x, y, z, 1.0] for x in (lo[0], hi[0]) for y in (lo[1], hi[1]) for z in (lo[2], hi[2])])
        w = corners @ p["m"].T
        # even a flat one (stepping stones): the blades would come up through it
        block(w[:, 0].min(), w[:, 0].max(), w[:, 2].min(), w[:, 2].max(), w[:, 1].min(), w[:, 1].max(), 0.6,
              below=0.02)
    for c in P.colliders:
        if c["cover"] == "prop" or c["look"] == "hidden":
            continue
        lo, hi = bounds(c["m"], c["size"])
        block(lo[0], hi[0], lo[2], hi[2], lo[1], hi[1], 0.4)
    for w in P.water:
        lo, hi = bounds(w["m"], w["size"])
        block(lo[0], hi[0], lo[2], hi[2], lo[1], hi[1], 2.5, below=-GRASS_ROOM)
    for x0, x1, z0, z1, y, grassy in P.flats:
        if not grassy:
            block(x0, x1, z0, z1, y, y, 0.3, below=-0.05)

    cells: dict[float, set] = {t: set() for t in levels}
    for x0, x1, z0, z1, t, r_min in areas:
        for i in range(int(np.ceil(x0 / g)), int(np.floor(x1 / g))):
            for j in range(int(np.ceil(z0 / g)), int(np.floor(z1 / g))):
                if (i, j) in blocked[t]:
                    continue
                if r_min:
                    # the cell's nearest point to the ring's middle
                    nx = min(max(0.0, i * g), (i + 1) * g)
                    nz = min(max(0.0, j * g), (j + 1) * g)
                    if np.hypot(nx, nz) < r_min:
                        continue
                cells[t].add((i, j))
    # merge each level's cells: runs along X in each row, then runs of the
    # same span down successive rows
    for t in levels:
        rows: dict[int, list] = {}
        for i, j in sorted(cells[t], key=lambda c: (c[1], c[0])):
            row = rows.setdefault(j, [])
            if row and row[-1][1] == i - 1:
                row[-1][1] = i
            else:
                row.append([i, i])
        open_: dict[tuple, list] = {}
        for j in sorted(rows):
            spans = {tuple(r) for r in rows[j]}
            for key in list(open_):
                if key not in spans or open_[key][1] != j - 1:
                    i0, i1 = key
                    j0, j1 = open_.pop(key)
                    P.grass.append((i0 * g, (i1 + 1) * g, j0 * g, (j1 + 1) * g, t))
            for key in spans:
                if key in open_:
                    open_[key][1] = j
                else:
                    open_[key] = [j, j]
        for (i0, i1), (j0, j1) in open_.items():
            P.grass.append((i0 * g, (i1 + 1) * g, j0 * g, (j1 + 1) * g, t))


def build() -> Plan:
    global P
    P = Plan()
    BOUNDS.update(n=0, lo=np.zeros((0, 3)), hi=np.zeros((0, 3)))
    kit.SKIN = plaza_skin.dress
    with plaza_skin.mode("world"):
        ground()
        ring()
        for i, (cx, cz, o) in enumerate(STALLS):
            stall(i + 1, cx, cz, o)
        gate()
        cliffs()
        south()
        gardens()
        mountains()
        lake()
        dress_square()
        dress_cliffs()
        dress_gate()
        dress_valley()
        dress_lake()
        dress_meadow()
        flowers()
        foam()
    grass()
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
        "-- the forges' embers, where the falls land (splashes), where terrain",
        "-- grass grows up through the grass (grass: 4-stud cells merged, the",
        "-- grass's top in each) and the entrance.",
        "",
        "local V = Vector3.new",
        "local C = CFrame.new",
        "",
        "export type Collider = { shape: string, look: string, size: Vector3, cf: CFrame, cover: string }",
        "export type Glow = { at: Vector3, d: number, look: string, light: { range: number, brightness: number, color: string }? }",
        "export type Tile = { size: Vector3, cf: CFrame, look: string, light: { range: number, brightness: number, color: string }? }",
        "export type Water = { size: Vector3, cf: CFrame, kind: string, way: Vector3, foam: boolean, phase: number?, tile: number? }",
        "export type Splash = { at: Vector3, width: number }",
        "export type Grass = { x0: number, x1: number, z0: number, z1: number, top: number }",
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
        more = f", phase = {num(w['phase'])}, tile = {num(w['tile'])}" if "phase" in w else ""
        L.append(f"\t\t{{ size = {v3(w['size'])}, cf = {cf(w['m'])}, kind = \"{w['kind']}\", "
                 f"way = {v3([w['way'][0], 0.0, w['way'][1]])}, foam = {'true' if w['foam'] else 'false'}{more} }},")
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
    L += ["\tsplashes = {"]
    for sp in plan.splashes:
        L.append(f"\t\t{{ at = {v3(sp['at'])}, width = {num(sp['width'])} }},")
    L += ["\t} :: { Splash },", "\tgrass = {"]
    for x0, x1, z0, z1, top in plan.grass:
        L.append(f"\t\t{{ x0 = {num(x0)}, x1 = {num(x1)}, z0 = {num(z0)}, z1 = {num(z1)}, top = {num(top)} }},")
    L += ["\t} :: { Grass },"]
    L.append(f"\tentrance = {cf(plan.entrance)},")
    L += ["}", ""]
    DATA.write_text("\n".join(L))
    print(f"wrote {DATA.relative_to(ROOT)}: {len(plan.colliders)} colliders, {len(plan.glows)} glows, "
          f"{len(plan.tiles)} light tiles, "
          f"{len(plan.water)} water, {len(plan.props)} props, {len(plan.stalls)} stalls, "
          f"{len(plan.grass)} grass blocks ({sum((g[1] - g[0]) * (g[3] - g[2]) for g in plan.grass) / TERRAIN_GRID ** 2:.0f} cells)")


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
