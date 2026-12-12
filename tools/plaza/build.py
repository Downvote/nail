#!/usr/bin/env python3
"""The plaza outside the workshops, built after the user's reference picture
with the courtyard's kit and texture atlas, and the props Meshy made.

The square is a raised stone platform, paved, between stepped stone cliffs
(grass on their tops, trees on the tiers, two waterfalls into pools behind
the northern stalls). In its middle a paved ring with glowing studs round
its edge holds a round dais: a golden hammer leaning on a three-tier
octagonal plinth, flower beds round it, two banners and steps up on the
south. Six workshop stalls stand round it, three a side, each a paved
floor behind low stone walls under an L of lean-to tiled roofs along its
back and outer side (a dark name board on the back roof), with a forge,
an anvil on its block, a tool rack, a workbench, crates and a barrel, a
red banner and lanterns hanging from the beams, a stepped plank pile with
a nail in the middle and a big golden hammer at its front, fenced along
the front and the inner side, where a gap lets its owner in and out. A
road runs north between lawns (trees, benches, lamps) to a gatehouse in a
crenellated wall between two towers, banners on it, and on through a
valley; south, a road leaves between capped pillars with lanterns and
runs down between walls to a meadow below the platform.

Plaza space: the ring's middle at ground level, Y up, +Z south (toward
the meadow), -Z north (toward the gate), +X east. Station i's workshop is
stall i (STALLS).

The environment (everything but the props) is kit geometry: every face
wears a cell of the courtyard's atlas (tools/courtyard/skin.py) as in the
workshop, its corners grey where shaded near the ground; big faces are cut
into whole cells (stone in blocks, grass in turves, roofs in rows of
tiles), bigger cells on the cliffs and walls. The props are Meshy's
(tools/plaza/meshy_props.py), placed by their foot.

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

    python3 tools/plaza/build.py                     # after meshy_props.py
    python3 tools/plaza/build.py --render DIR        # and review pictures

Needs numpy; --render also needs trimesh, Pillow, Node and Playwright.
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / "tools" / "courtyard"))
sys.path.insert(0, str(HERE))
import arch  # noqa: E402
import fbx  # noqa: E402
import kit  # noqa: E402
import skin  # noqa: E402
from kit import Part, Rx, Ry, Rz, Scene, T, apply, beam, block, contact_shade, lathe, normals, polygon, rgb  # noqa: E402
from props import PAL, jitter, voussoir_arch  # noqa: E402

OUT = HERE / "out"
GRASS = skin.COLOURS["grass"]  # the atlas's grass (the palette has none)
DATA = ROOT / "src" / "shared" / "PlazaData.luau"
PROPS = {p["name"].removeprefix("Prop_"): p for p in json.loads((OUT / "props.json").read_text())["props"]}

# ------------------------------------------------------------------ the plan

PLAT = (-92.0, 92.0, -80.0, 66.0)  # the paved square: x0, x1, z0, z1; its top at Y 0
LOW = -10.0  # the meadow below its south edge
ROAD = 8.0  # the roads' half width
RING_R, RING_IN, RING_TOP = 34.0, 31.5, 0.27  # the paved ring's edge band
DISC_TOP = 0.15  # the ring's field
DAIS_R, DAIS_TOP = 15.0, 0.95
STALL_W, STALL_D, FLOOR = 44.0, 30.0, 0.3
# (centre x, centre z, the side its outer wall is on), stall i for Station i
STALLS = [(-50.0, -50.0, -1), (50.0, -50.0, 1), (-66.0, -8.0, -1), (66.0, -8.0, 1),
          (-50.0, 47.0, -1), (50.0, 47.0, 1)]
LAWN = (9.0, 24.0, -77.0, -34.0)  # |x| from, to; z from, to
LAWN_TOP = 0.5
GATE_Z = (-92.0, -84.0)  # the gatehouse, front at -84
WALL_Z = (-89.0, -86.0)
TOWER = (25.0, 34.0, -92.0, -83.0)  # |x| from, to; z
WORLD_X = 160.0  # the slab everything stands on, and the meadow, reach this far
NORTH_END = -160.0  # and this far north, but for the valley
VALLEY_X, VALLEY_END = 34.0, -240.0
MEADOW_END = 190.0
# the stepped cliffs (east side; the west mirrors it): the side tiers'
# (outer x, inner x, north end, top), from the square outward, and the
# north tiers' (north z, south z, outer x, top); they and their colliders
# meet face to face
SIDE_TIERS = [(108.0, 92.0, -98.0, 16.0), (124.0, 108.0, -114.0, 30.0), (160.0, 124.0, -160.0, 44.0)]
NORTH_TIERS = [(-98.0, -80.0, 92.0, 16.0), (-114.0, -98.0, 108.0, 30.0), (-160.0, -114.0, 124.0, 44.0)]
FALLS_X = (55.0, 61.0)  # |x| of the two waterfalls

LAMP_LIGHT = {"range": 22.0, "brightness": 1.2, "color": "#FFC27A"}
LANTERN_LIGHT = {"range": 12.0, "brightness": 0.9, "color": "#FFC27A"}
FORGE_LIGHT = {"range": 16.0, "brightness": 1.6, "color": "#FF8A3A"}
STATUE_LIGHT = {"range": 28.0, "brightness": 1.4, "color": "#FFD27A"}
STATUE_SCALE = 1.45  # the golden hammer, as tall as the dais is wide

# ------------------------------------------------------------------ textures


_scale = [1.0]


def dress(w, cols, seed):
    """skin.dress with the materials' tiles scaled by the current `tiles`."""
    k = _scale[0]
    if k == 1.0:
        return skin.dress(w, cols, seed)
    saved = skin.TILE
    skin.TILE = {n: (a * k, b * k) for n, (a, b) in saved.items()}
    try:
        return skin.dress(w, cols, seed)
    finally:
        skin.TILE = saved


class tiles:
    """Faces built inside wear cells k times as big (cliffs in big blocks)."""

    def __init__(self, k: float):
        self.k = k

    def __enter__(self):
        self.old = _scale[0]
        _scale[0] = self.k

    def __exit__(self, *exc):
        _scale[0] = self.old


# ------------------------------------------------------------------ the plan's records


class Plan:
    def __init__(self):
        self.scene = Scene()
        self.colliders: list[dict] = []
        self.glows: list[dict] = []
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


def water(lo, hi, foam: bool = False) -> None:
    lo, hi = np.asarray(lo, float), np.asarray(hi, float)
    P.water.append({"size": hi - lo, "m": T(*((lo + hi) / 2)), "foam": foam})


def prop(pid: str, x: float, y: float, z: float, yaw: float = 0.0, scale: float = 1.0,
         turn: np.ndarray | None = None, hit: str | None = None, look: str = "crate",
         hit_box: tuple | None = None, rest: bool = False) -> np.ndarray:
    """Meshy prop `pid` standing on its foot at (x, y, z), its front (+Z)
    turned `yaw` degrees about Y (then `turn`), `scale` times its size.
    `hit`: its collider: "box" (its bounds), "pole" (a thin post up its
    middle, below its lamp), "trunk" (a tree's trunk); `hit_box`: (lo, hi),
    a box of its own in the prop's foot frame. `rest`: once turned, lift or
    drop it so its lowest point is at y. Its glow (a lamp's globe, a
    forge's coals) becomes a Neon ball with a light."""
    info = PROPS[pid]
    m = T(x, y, z) @ Ry(yaw)
    if turn is not None:
        m = m @ turn
    if rest:
        low = min(apply(m, np.array(info["hull"]) * scale)[:, 1])
        m = T(0, y - low, 0) @ m
    P.props.append({"id": pid, "m": m, "scale": scale})
    lo, hi = np.array(info["foot"]["min"]) * scale, np.array(info["foot"]["max"]) * scale
    if hit_box is not None:
        lo, hi = np.array(hit_box[0], float) * scale, np.array(hit_box[1], float) * scale
        hit = "box"
    if hit == "box":
        collide_at(m @ T(*((lo + hi) / 2)), hi - lo, look, cover="prop")
    elif hit == "pole":
        collide_at(m @ T(0, hi[1] * 0.3, 0), (0.9, hi[1] * 0.6, 0.9), look, cover="prop")
    elif hit == "trunk":
        collide_at(m @ T(0, 3.0 * scale, 0), (1.8 * scale, 6.0 * scale, 1.8 * scale), "trunk", cover="prop")
    g = info.get("glow")
    if g:
        at = apply(m, np.array(g["centre"]) * scale)
        if g["kind"] == "coals":
            glow(at, 2 * g["radius"] * scale, "ember", FORGE_LIGHT)
            P.embers.append([float(v) for v in at + [0, 0.6, 0]])
        else:
            big = g["radius"] * scale > 0.6
            glow(at, 2 * g["radius"] * scale * 0.92, "lamp", LAMP_LIGHT if big else LANTERN_LIGHT)
    return m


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


def wall_ring(part: Part, r: float, y0: float, y1: float, seg: int, col, inward: bool = False) -> None:
    """The upright side of a disc of radius r from y0 to y1, facing out (or in)."""
    angs = np.linspace(0, 2 * np.pi, seg + 1)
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


def sloped(part: Part, plan, y_of, thick: float, col, edge) -> None:
    """A slab whose top is the plane y_of(x, z) over the convex plan polygon
    (x, z corners), `thick` deep: a lean-to roof. Its top wears `col`, its
    rims `edge`."""
    plan = np.asarray(plan, float)
    if np.cross(np.append(plan[1] - plan[0], 0), np.append(plan[2] - plan[0], 0))[2] > 0:
        plan = plan[::-1]  # turn so the top's corners wind anticlockwise seen from above
    top = np.array([(x, y_of(x, z), z) for x, z in plan])
    bot = top - [0, thick, 0]
    centre = (top.mean(0) + bot.mean(0)) / 2
    polygon(part, np.eye(4), top, col, outward=centre)
    polygon(part, np.eye(4), bot[::-1], kit.shade(edge, 0.7), outward=centre)
    k = len(plan)
    for i in range(k):
        j = (i + 1) % k
        polygon(part, np.eye(4), [bot[i], bot[j], top[j], top[i]], edge, outward=centre)


# ------------------------------------------------------------------ the square


def ground() -> None:
    sc = P.scene
    body = sc.part("Ground")
    x0, x1, z0, z1 = PLAT
    E = 2.0  # the paving runs this far under the cliffs' feet
    with tiles(1.7):
        # the slab everything stands on; its south face a retaining wall
        # above the meadow
        block(body, T(0, (LOW - 2) / 2, z1 - 3.95), (2 * WORLD_X, -(LOW - 2), 8), PAL["stone_dk"], c=0.0,
              skip=("y+", "y-", "x-", "x+", "z-"))
    collide((-WORLD_X, LOW - 2, NORTH_END), (WORLD_X, 0, z1), "paving")
    collide((-VALLEY_X, LOW - 2, VALLEY_END), (VALLEY_X, 0, NORTH_END), "grass")
    # the paving, the roads between, the ring over the middle
    for s in (-1, 1):
        a, b = sorted((s * ROAD, s * (x1 + E)))
        flat(body, [(a, z0), (b, z0), (b, z1), (a, z1)], 0.0, PAL["stone"])
        a, b = sorted((s * (VALLEY_X - E), s * (x1 + E)))
        flat(body, [(a, z0 - E), (b, z0 - E), (b, z0), (a, z0)], 0.0, PAL["stone"])
    flat(body, [(-ROAD, z0), (ROAD, z0), (ROAD, -RING_IN), (-ROAD, -RING_IN)], 0.0, PAL["stone_lt"])
    flat(body, [(-ROAD, RING_IN), (ROAD, RING_IN), (ROAD, z1), (-ROAD, z1)], 0.0, PAL["stone_lt"])
    # curbs along the roads, studs on them
    for s in (-1, 1):
        for za, zb in ((z0, -RING_R - 0.2), (RING_R + 0.2, z1)):
            box(body, (s * ROAD - 0.5, 0, za), (s * ROAD + 0.5, 0.22, zb), PAL["stone_dk"], c=0.05, skip=("y-",))
            n = int((zb - za) // 6)
            for k in range(n):
                glow((s * ROAD, 0.22 + 0.25, za + (zb - za) * (k + 0.5) / n), 0.5, "stud")
    # the gate's apron and the valley beyond it
    flat(body, [(-ROAD, VALLEY_END), (ROAD, VALLEY_END), (ROAD, z0), (-ROAD, z0)], 0.0, PAL["stone_lt"])
    for s in (-1, 1):
        a, b = sorted((s * ROAD, s * (VALLEY_X - E)))
        flat(body, [(a, GATE_Z[0]), (b, GATE_Z[0]), (b, z0), (a, z0)], 0.0, PAL["stone"])
        a, b = sorted((s * ROAD, s * (VALLEY_X + E)))
        flat(body, [(a, VALLEY_END), (b, VALLEY_END), (b, GATE_Z[0]), (a, GATE_Z[0])], 0.0, GRASS)
    # the meadow below the south edge
    with tiles(1.5):
        flat(body, [(-WORLD_X, z1), (WORLD_X, z1), (WORLD_X, MEADOW_END), (-WORLD_X, MEADOW_END)], LOW, GRASS)
    collide((-WORLD_X, LOW - 4, z1), (WORLD_X, LOW, MEADOW_END), "grass")
    # invisible bounds round the meadow and at the valley's end
    for lo, hi in (((-WORLD_X, LOW, MEADOW_END), (WORLD_X, 60, MEADOW_END + 2)),
                   ((-WORLD_X - 2, LOW, z1), (-WORLD_X, 60, MEADOW_END + 2)),
                   ((WORLD_X, LOW, z1), (WORLD_X + 2, 60, MEADOW_END + 2)),
                   ((-VALLEY_X, 0, VALLEY_END - 2), (VALLEY_X, 60, VALLEY_END))):
        collide(lo, hi, "hidden")


def ring() -> None:
    part = P.scene.part("Ring")
    # the field, the light band round its edge with glowing studs
    disc(part, RING_IN, DISC_TOP, 72, PAL["stone"])
    annulus(part, RING_IN, RING_R, RING_TOP, 72, PAL["stone_lt"])
    wall_ring(part, RING_IN, DISC_TOP, RING_TOP, 72, PAL["stone_lt"], inward=True)
    wall_ring(part, RING_R, 0.0, RING_TOP, 72, PAL["stone_dk"])
    collide_at(T(0, RING_TOP / 2, 0) @ Rz(90), (RING_TOP, 2 * RING_R, 2 * RING_R), "ring", shape="cylinder")
    for k in range(36):
        a = np.radians(5 + 10 * k)
        r = (RING_IN + RING_R) / 2
        glow((r * np.cos(a), RING_TOP + 0.3, r * np.sin(a)), 0.6, "stud")
    # the dais: pink flagstones in a curb, steps up on the south
    disc(part, DAIS_R, DAIS_TOP, 64, PAL["flag"])
    wall_ring(part, DAIS_R, RING_TOP - 0.05, DAIS_TOP, 64, PAL["stone_dk"])
    collide_at(T(0, (RING_TOP + DAIS_TOP) / 2, 0) @ Rz(90), (DAIS_TOP - RING_TOP, 2 * DAIS_R, 2 * DAIS_R), "plinth",
               shape="cylinder")
    rng = np.random.default_rng(3)
    box(part, (-3.5, RING_TOP - 0.05, 14.4), (3.5, (RING_TOP + DAIS_TOP) / 2, 16.8), PAL["stone_lt"], c=0.07,
        skip=("y-",))
    collide((-3.5, RING_TOP, DAIS_R), (3.5, (RING_TOP + DAIS_TOP) / 2, 16.8), "plinth")
    # the plinth: three octagonal tiers, the golden hammer leaning out of it
    tiers = [(7.0, DAIS_TOP, DAIS_TOP + 1.3, PAL["stone_lt"]), (5.6, DAIS_TOP + 1.3, DAIS_TOP + 2.6, PAL["stone"]),
             (4.2, DAIS_TOP + 2.6, DAIS_TOP + 3.9, PAL["stone_lt"])]
    for r, y0, y1, col in tiers:
        tier(part, r, y0, y1, jitter(rng, col, 0.03))
        collide_at(T(0, (y0 + y1) / 2, 0) @ Rz(90), (y1 - y0, 2 * r * np.cos(np.radians(22.5)),
                                                    2 * r * np.cos(np.radians(22.5))), "plinth", shape="cylinder")
    top = DAIS_TOP + 3.9
    lean = Rz(-24) @ Ry(-20)
    m = prop("statue", 0, top - 0.35, 0, yaw=0, turn=lean, scale=STATUE_SCALE)
    head = apply(m, [0, 13.2 * STATUE_SCALE, 0])
    glow(head, 1.0, "hidden", STATUE_LIGHT)
    P.sparkles.append([float(v) for v in head])
    # flower beds round the plinth, banners between the northern ones
    for a in (25, 155, 205, 270, 335):
        r = 11.4
        x, z = r * np.cos(np.radians(a)), r * np.sin(np.radians(a))
        prop("flowerBed", x, DAIS_TOP, z, yaw=np.degrees(np.arctan2(np.cos(np.radians(a)), np.sin(np.radians(a)))),
             hit="box", look="soil")
    for a in (237.5, 302.5):
        r = 11.4
        x, z = r * np.cos(np.radians(a)), r * np.sin(np.radians(a))
        prop("bannerPole", x, DAIS_TOP, z, yaw=np.degrees(np.arctan2(np.cos(np.radians(a)), np.sin(np.radians(a)))),
             hit="pole", look="iron")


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

    inner_yaw = -o * 90.0  # a prop's front turned to face the inner side
    # the floor: pink flagstones on a low stone kerb
    ubox(-W, W, 0.0, FLOOR, -D, D, PAL["stone_dk"], c=0.05, skip=("y-",), top=PAL["flag"])
    ucollide(-W, W, 0, FLOOR, -D, D, "stallFloor")
    # low stone walls: the back, the outer side, the inner side's back end
    with tiles(1.2):
        ubox(-W, W, FLOOR, 3.4, -D, -D + 1.2, PAL["stone"], c=0.1)
        ubox(W - 1.2, W, FLOOR, 3.4, -D + 1.2, D, PAL["stone"], c=0.1)
        ubox(-W, -W + 1.2, FLOOR, 3.4, -D + 1.2, -7.0, PAL["stone"], c=0.1)
    ucollide(-W, W, FLOOR, 3.4, -D, -D + 1.2, "wallStone")
    ucollide(W - 1.2, W, FLOOR, 3.4, -D + 1.2, D, "wallStone")
    ucollide(-W, -W + 1.2, FLOOR, 3.4, -D + 1.2, -7.0, "wallStone")
    for u0, u1, v0, v1 in ((-W, W, -D, -D + 1.2), (W - 1.2, W, -D + 1.2, D), (-W, -W + 1.2, -D + 1.2, -7.0)):
        ubox(u0 - 0.1, u1 + 0.1, 3.4, 3.75, v0 - 0.1, v1 + 0.1, PAL["wood_dk"], c=0.06)
    # the frame: posts on the walls and along the roofs' low edges, beams,
    # knee braces
    HI, LO_ = 11.6, 8.2  # the beams' undersides along the high and low edges
    back_v, front_v = -D + 0.6, -6.6
    in_u = W - 8.6  # the outer roof's low edge
    posts_hi = [(-W + 0.6, back_v), (-7.2, back_v), (7.2, back_v), (W - 0.6, back_v), (W - 0.6, -0.5),
                (W - 0.6, D - 0.6)]
    for u, v in posts_hi:
        arch.post(part, X(u), Z(v), 3.75, HI, 0.8, rng)
    posts_lo = [(-W + 0.6, front_v), (-7.2, front_v), (7.2, front_v), (in_u, front_v), (in_u, 4.0), (in_u, D - 0.6)]
    for u, v in posts_lo:
        arch.post(part, X(u), Z(v), FLOOR, LO_, 0.8, rng)
        if u != -W + 0.6 and v != D - 0.6:
            ucollide(u - 0.4, u + 0.4, FLOOR, LO_, v - 0.4, v + 0.4, "timber")
    arch.timber(part, P3(-W - 0.4, HI + 0.35, back_v), P3(W + 0.4, HI + 0.35, back_v), 0.8, 0.7, rng)
    arch.timber(part, P3(W - 0.6, HI + 0.35, -D - 0.4), P3(W - 0.6, HI + 0.35, D + 0.4), 0.8, 0.7, rng)
    arch.timber(part, P3(-W - 0.4, LO_ + 0.35, front_v), P3(in_u + 0.4, LO_ + 0.35, front_v), 0.8, 0.7, rng)
    arch.timber(part, P3(in_u, LO_ + 0.35, front_v - 0.4), P3(in_u, LO_ + 0.35, D + 0.4), 0.8, 0.7, rng)
    for u, v in posts_lo:
        if v == front_v:
            for du in (-1, 1):
                if -W + 1 < u + du * 2 < in_u:
                    arch.knee(part, P3(u + du * 0.4, LO_, v), (0.0, -1.0, 0.0), (o * du, 0.0, 0.0), 1.8, 0.4, rng)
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
    roof = jitter(rng, PAL["roof"], 0.03)
    sloped(part, back_plan, y_back, 0.45, roof, PAL["roof_dk"])
    sloped(part, side_plan, y_side, 0.45, roof, PAL["roof_dk"])
    # ridge caps along the high edges
    yr = y_back(0, Z(-D - over)) + 0.1
    beam(part, P3(-W - over, yr, -D - over + 0.4), P3(W + over, yr, -D - over + 0.4), 0.8, 0.45, PAL["roof_dk"])
    yr = y_side(X(W + over), 0) + 0.1
    beam(part, P3(W + over - 0.4, yr, -D - over), P3(W + over - 0.4, yr, D + over), 0.8, 0.45, PAL["roof_dk"])
    # the back roof's open inner end: boards in the triangle under it
    tri = [(back_v, HI + 0.7), (front_v, LO_ + 0.7), (back_v, LO_ + 0.7)]
    m = T(X(-W + 0.6), 0, 0) @ Ry(90)
    pts = [(-(Z(v)), y) for v, y in tri]
    kit.slab(part, m, pts, 0.3, PAL["wood_dk"], c=0.04)
    # the name board on the back roof
    sign_v = -D + 0.2
    sign_y = y_back(0, Z(sign_v - 0.45)) + 0.05
    prop("signBoard", X(0), sign_y, Z(sign_v), yaw=0)
    sign_h = PROPS["signBoard"]["size"][1]
    # turned so its Front (-Z, where the game hangs the owner's name) faces
    # the square
    sign = {"size": [7.4, sign_h * 0.62, 0.1],
            "m": T(X(0), sign_y + sign_h * 0.47, Z(sign_v + 0.5)) @ Ry(180)}
    # the forge in the back outer corner, the anvil on its block before it
    prop("forge", X(W - 5.2), FLOOR, Z(-D + 4.6), yaw=0, look="brick",
         hit_box=((-3.19, 0.0, -3.09), (3.19, 8.5, 1.6)))
    stump_u, stump_v = W - 11.5, -3.0
    ubox(stump_u - 0.9, stump_u + 0.9, FLOOR, 2.0, stump_v - 0.9, stump_v + 0.9, PAL["wood_dk"], c=0.12,
         top=PAL["endgrain"], skip=("y-",))
    ucollide(stump_u - 0.9, stump_u + 0.9, FLOOR, 2.0, stump_v - 0.9, stump_v + 0.9, "darkTimber")
    prop("anvil", X(stump_u), 2.0, Z(stump_v), yaw=90)
    # along the back wall: rack, workbench, banner; crates and a barrel in
    # the inner corner
    prop("toolRack", X(-2.0), FLOOR, Z(-D + 1.2 + 0.88), yaw=0, hit="box", look="timber")
    prop("workbench", X(6.5), FLOOR, Z(-D + 1.2 + 2.3), yaw=0, hit="box", look="timber")
    prop("crate", X(-W + 3.4), FLOOR, Z(-D + 3.4), yaw=8, hit="box")
    prop("crate", X(-W + 3.4), FLOOR + 2.6, Z(-D + 3.4), yaw=-12)
    prop("barrel", X(-W + 7.8), FLOOR, Z(-D + 3.4), hit="box", look="timber")
    prop("crate", X(-W + 3.7), FLOOR, Z(-D + 7.8), yaw=30, hit="box")
    prop("wallBannerTall", X(-13.0), LO_ - 6.3, Z(front_v + 0.62), scale=0.7)
    for u in (-17.0, 0.0):
        prop("lantern", X(u), LO_ - 2.8, Z(front_v))
    # the plank with its nail in the middle, the big hammer at the front
    prop("plankPile", X(-3.0), FLOOR, Z(3.5), yaw=0, hit="box", look="plank")
    prop("bigHammer", X(-W + 4.2), FLOOR, Z(D - 3.6), yaw=(0 if o < 0 else 180) + 35 * o, turn=Rz(-72),
         rest=True)
    # fences: the front, and the inner side with a gap to come in by
    fy = 0.0
    arch.fence(part, P3(-W + 0.3, fy, D - 0.3), P3(W - 1.3, fy, D - 0.3), 2.3, rng)
    ucollide(-W, W - 1.2, FLOOR, 2.7, D - 0.5, D - 0.1, "timber")
    door0, door1 = 0.5, 7.5
    arch.fence(part, P3(-W + 0.3, fy, front_v + 0.4), P3(-W + 0.3, fy, door0), 2.3, rng)
    arch.fence(part, P3(-W + 0.3, fy, door1), P3(-W + 0.3, fy, D - 0.7), 2.3, rng)
    ucollide(-W, -W + 0.6, FLOOR, 2.7, front_v + 0.4, door0, "timber")
    ucollide(-W, -W + 0.6, FLOOR, 2.7, door1, D - 0.5, "timber")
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


def lawns() -> None:
    part = P.scene.part("Lawns")
    a, b, z0, z1 = LAWN
    for s in (-1, 1):
        xa, xb = sorted((s * a, s * b))
        box(part, (xa, 0, z0), (xb, LAWN_TOP, z1), PAL["stone_dk"], c=0.08, top=GRASS, skip=("y-",))
        collide((xa, 0, z0), (xb, LAWN_TOP, z1), "grass")
        prop("treeGreen", s * 17.5, LAWN_TOP, -56.0, yaw=30 * s, hit="trunk")
        for z in (-42.0, -70.0):
            prop("bench", s * 11.6, LAWN_TOP, z, yaw=-s * 90, hit="box", look="timber")
        prop("lampPostChunky", s * 10.6, LAWN_TOP, -36.0, hit="pole", look="iron")
        prop("lampPostChunky", s * 10.6, LAWN_TOP, -56.0, hit="pole", look="iron")
        prop("bush", s * 21.5, LAWN_TOP, -37.0, yaw=20)
        prop("bush", s * 21.5, LAWN_TOP, -74.0, yaw=50)


def gate() -> None:
    part = P.scene.part("Gate")
    rng = np.random.default_rng(7)
    gz0, gz1 = GATE_Z
    zc = (gz0 + gz1) / 2
    with tiles(1.3):
        # the gatehouse: piers either side of a round arch, a tiled roof
        for s in (-1, 1):
            xa, xb = sorted((s * 5.0, s * 9.0))
            box(part, (xa, 0, gz0), (xb, 20.0, gz1), PAL["stone"], c=0.12)
            collide((xa, 0, gz0), (xb, 20.0, gz1), "wallStone")
        box(part, (-5.0, 10.0, gz0), (5.0, 20.0, gz1), PAL["stone"], c=0.0, skip=("x-", "x+"))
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
            kit.prism(part, T(0, 0, zc), [p0, p1, (p1[0], 10.0), (p0[0], 10.0)], gz1 - gz0, PAL["stone"], c=0.0)
    voussoir_arch(part, T(0, 0, zc), 10.0, 1.1, gz1 - gz0 + 0.5, 5.0, rng, n=11)
    arch.roof(part, T(0, 20.0, zc), 18.0, gz1 - gz0, 34.0, rng, overhang=0.9)
    # the wall either side, crenellated, and the towers at its ends
    w0, w1 = WALL_Z
    tx0, tx1, tz0, tz1 = TOWER
    with tiles(1.3):
        for s in (-1, 1):
            xa, xb = sorted((s * 9.0, s * tx0))
            box(part, (xa, 0, w0), (xb, 11.0, w1), PAL["stone"], c=0.1)
            collide((xa, 0, w0), (xb, 11.0, w1), "wallStone")
            for k in range(6):
                mx = s * (10.4 + k * 2.75)
                box(part, (mx - 0.75, 11.0, w0 + 0.1), (mx + 0.75, 12.5, w1 - 0.1), jitter(rng, PAL["stone_lt"], 0.04),
                    c=0.1, skip=("y-",))
            xa, xb = sorted((s * tx0, s * tx1))
            box(part, (xa, 0, tz0), (xb, 16.0, tz1), PAL["stone"], c=0.12)
            collide((xa, 0, tz0), (xb, 16.0, tz1), "wallStone")
            box(part, (xa - 0.5, 16.0, tz0 - 0.5), (xb + 0.5, 17.0, tz1 + 0.5), PAL["stone_lt"], c=0.1)
            lathe(part, T((xa + xb) / 2, 17.0, (tz0 + tz1) / 2) @ Ry(45),
                  [(7.1, 0.0), (0.0, 5.0)], 4, PAL["roof"], cap_bottom=True)
    # banners: a big one over the arch, one on the wall either side
    prop("wallBannerTall", 0, 10.6, gz1 + 0.18, scale=1.0)
    for s in (-1, 1):
        prop("wallBannerTall", s * 17.0, 2.0, w1 + 0.18, scale=1.0)
        prop("lampPostChunky", s * 11.0, 0, gz1 + 3.0, hit="pole", look="iron")
    # trees down the valley beyond
    for z, s, kind in ((-130, -1, "treeGreen"), (-150, 1, "treePine"), (-175, -1, "treePine"), (-190, 1, "treeGreen"),
                       (-215, -1, "treeGreen"), (-225, 1, "treePine")):
        prop(kind, s * 22.0, 0, z, yaw=z * 7, hit="trunk")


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
    tones = [PAL["stone_dk"], PAL["stone"], PAL["stone_dk"]]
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
            with tiles(2.4):
                block(part, T((xa + xb) / 2, (top - 1.0) / 2, (z0 + z1) / 2), (xb - xa, top + 1.0, z1 - z0),
                      jitter(rng, tones[i % 3], 0.04), c=0.3, top=GRASS, skip=("y-",))
            collide((xa, 0, z0), (xb, top, z1), "rock")
            P.cliffs.append((xa, xb, z0, z1, top))

    def top_at(x: float, z: float) -> float:
        for xa, xb, za, zb, top in P.cliffs:
            if xa <= x <= xb and za <= z <= zb:
                return top
        raise SystemExit(f"no cliff at {x}, {z}")

    # trees and bushes on the tiers
    spots = [(-100, -40, "treeBlossom"), (-100, 30, "treeBlossom"), (-100, -75, "bush"), (-101, 0, "bush"),
             (-116, -60, "treeGreen"), (-116, 0, "treeGreen"), (-116, 50, "treeBlossom"), (-118, -95, "bush"),
             (-142, -100, "treePine"), (-138, -30, "treePine"), (-148, 30, "treePine"), (-136, 58, "treeGreen"),
             (-45, -89, "bush"), (-78, -90, "treeGreen"), (-66, -106, "treePine"), (-92, -106, "treeBlossom"),
             (-58, -135, "treePine"), (-100, -140, "treeGreen"), (-42, -106, "bush"), (-150, -135, "treePine")]
    for x, z, kind in spots:
        for s in (-1, 1):
            kind2 = "treeGreen" if (kind == "treeBlossom" and s > 0 and z > 0) else kind
            zz = z + (3 if s > 0 else 0)
            prop(kind2, s * x, top_at(s * x, zz), zz, yaw=x * 3 + z, hit=None)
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
            box(part, lo, hi, PAL["stone_lt"], c=0.08, skip=("y-",))


# ------------------------------------------------------------------ south: the road down, the meadow


def south() -> None:
    part = P.scene.part("South")
    rng = np.random.default_rng(13)
    z1 = PLAT[3]
    ramp_end = z1 + 30.0
    # the ramp down to the meadow
    drop = -LOW
    with tiles(1.0):
        sloped(part, [(-ROAD - 0.5, z1), (ROAD + 0.5, z1), (ROAD + 0.5, ramp_end), (-ROAD - 0.5, ramp_end)],
               lambda x, z: -(z - z1) / (ramp_end - z1) * drop, 0.4, PAL["stone_lt"], PAL["stone_dk"])
    collide_at(T(0, LOW / 2, (z1 + ramp_end) / 2) @ Ry(180), (2 * ROAD + 1.0, drop, ramp_end - z1), "road", shape="wedge")
    # walls either side of the road, stepping down with it; capped pillars
    # at the top and the bottom with lanterns on them
    with tiles(1.3):
        for s in (-1, 1):
            xa, xb = sorted((s * (ROAD + 0.5), s * (ROAD + 3.0)))
            box(part, (xa, 0, 48.0), (xb, 2.0, z1), PAL["stone"], c=0.1)
            collide((xa, 0, 48.0), (xb, 2.0, z1), "wallStone")
            for k in range(3):
                za, zb = z1 + 10 * k, z1 + 10 * (k + 1)
                top = 2.0 - drop * k / 3
                box(part, (xa, LOW, za), (xb, top, zb), PAL["stone"], c=0.1, skip=("y-",))
                collide((xa, LOW, za), (xb, top, zb), "wallStone")
    for s in (-1, 1):
        xa, xb = sorted((s * (ROAD + 0.5), s * (ROAD + 3.0)))
        for zc, base in ((z1 - 2.0, 2.0), (ramp_end - 2.0, 2.0 - drop * 2 / 3)):
            with tiles(1.0):
                box(part, (xa, base, zc - 1.5), (xb, base + 4.0, zc + 1.5), PAL["stone_lt"], c=0.12)
            box(part, (xa - 0.3, base + 4.0, zc - 1.8), (xb + 0.3, base + 4.6, zc + 1.8), PAL["stone_dk"], c=0.1)
            collide((xa, base, zc - 1.5), (xb, base + 4.6, zc + 1.5), "wallStone")
            prop("lantern", (xa + xb) / 2, base + 4.6, zc, yaw=0)
        prop("bannerPole", s * (ROAD + 1.75), 2.0, 54.0, yaw=0)
        prop("lampPostChunky", s * 11.5, 0.0, 34.5, hit="pole", look="iron")
        # bushes at the wall's foot, blossom trees in the meadow
        for z in (84.0, 96.0, 110.0):
            prop("bush", s * 14.5, LOW, z, yaw=z * 5)
        for x, z, kind in ((30, 96, "treeBlossom"), (62, 120, "treeGreen"), (95, 92, "treeBlossom"),
                           (130, 130, "treePine"), (24, 150, "treeGreen"), (75, 165, "treeBlossom")):
            prop(kind, s * x, LOW, z, yaw=x + z, hit="trunk")
    # flowers and lamps on the grass between the ring and the southern stalls
    for s in (-1, 1):
        a, b = sorted((s * 12.0, s * 24.0))
        box(part, (a, 0, 36.0), (b, 0.4, 50.0), PAL["stone_dk"], c=0.08, top=GRASS, skip=("y-",))
        collide((a, 0, 36.0), (b, 0.4, 50.0), "grass")
        prop("bush", s * 16.0, 0.4, 41.0, yaw=10)
        prop("bush", s * 21.0, 0.4, 46.0, yaw=70)
    # on the road at the top of the ramp, between its walls
    P.entrance = look_at(np.array([0.0, 0.0, 58.0]), np.array([0.0, 0.0, 0.0]))


def surroundings() -> None:
    """Lamps and benches round the ring."""
    for a in (45, 135, 225, 315):
        r = RING_R + 3.2
        x, z = r * np.cos(np.radians(a)), r * np.sin(np.radians(a))
        prop("lampPostChunky", x, 0, z, hit="pole", look="iron")
    for a in (200, 340):
        r = RING_R + 4.6
        x, z = r * np.cos(np.radians(a)), r * np.sin(np.radians(a))
        yaw = np.degrees(np.arctan2(-np.cos(np.radians(a)), -np.sin(np.radians(a))))
        prop("bench", x, 0, z, yaw=yaw, hit="box", look="timber")


def build() -> Plan:
    global P
    P = Plan()
    kit.SKIN = dress
    ground()
    ring()
    for i, (cx, cz, o) in enumerate(STALLS):
        stall(i + 1, cx, cz, o)
    lawns()
    gate()
    cliffs()
    south()
    surroundings()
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
    return p, contact_shade(p, c).astype(np.float32)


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
        "-- -Z), its glowing balls and their lights, its water, where each prop",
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
    L += ["\t} :: { Glow },", "\twater = {"]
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
          f"{len(plan.water)} water, {len(plan.props)} props, {len(plan.stalls)} stalls")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--render", type=Path, help="also write review pictures to this folder")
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

        render.render(plan, meshes, args.render)


if __name__ == "__main__":
    main()
