#!/usr/bin/env python3
"""The workshop's upgrades as things in your courtyard (request: "permanent
upgrades in your workshop, like an anvil, cauldron, statue, etc. that
appear in your workshop when you buy them").

Every upgrade with a `prop` (Shared.Config.UPGRADES) is modelled here with
the market stall's charts and baked textures (tools/stall/stallgeo.py,
stallbake.py, stalllook.py): wood grain, worn pale edges, shaded hollows,
painted metal. Its glowing pieces (coals, brews, the moonstone, the forge
heart, the eternal flame) are meshes of their own that the game shows as
Neon in their colour (`glow`), some with a light; its glass pieces are
see-through.

Each prop stands on its foot (the middle of its base, its front toward
+Z) and has its place in a bench's courtyard (`at`, studs in the station's
frame: the bench's origin on the ground, the camera looking down -Z; `yaw`,
degrees about +Y), chosen so the bench camera sees it without it standing
in the corridor's middle (tools/courtyard/build.py's layout).

Writes tools/workshop/out/: workshop.fbx, workshop.json, workshop_atlas.png.

    python3 tools/workshop/props.py [--preview DIR]

--preview renders the courtyard with every prop in place from the bench
camera and from above (tools/courtyard/preview.cjs), and each prop on its
own (tools/shop/viewport.cjs).

Needs numpy, scipy and Pillow; --preview needs Node, Playwright and cv2.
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
sys.path.insert(0, str(ROOT / "tools" / "stall"))
sys.path.insert(0, str(ROOT / "tools" / "courtyard"))
import stallbake as bake  # noqa: E402
import fbx  # noqa: E402
from stallgeo import Builder, Mesh  # noqa: E402
from kit import Rx, Ry, Rz, T  # noqa: E402

OUT = HERE / "out"
ATLAS_SIZE = 2048
GLASS = 0.5

# ---------------------------------------------------------------- stuff

OAK = {"light": "#D08544", "dark": "#7C3F1C", "raw": "#E9B57A", "rings": 2.6}
PINE = {"light": "#D99A55", "dark": "#8C4E24", "raw": "#F0C690", "rings": 3.4}
DARK_OAK = {"light": "#A65F2E", "dark": "#5A2B14", "raw": "#D69A62", "rings": 2.8}
HAZEL = {"light": "#C9A06A", "dark": "#7D5A33", "raw": "#EBD2A6", "rings": 5.0}
GOLD = {"color": "#E6A72E", "light": "#FFE7A1", "dark": "#93560F"}
BRASS = {"color": "#C98F34", "light": "#F7D88E", "dark": "#7A4A14"}
COPPER = {"color": "#C8693A", "light": "#FFC59A", "dark": "#6E2C12"}
SILVER = {"color": "#B8BCC8", "light": "#F4F6FF", "dark": "#5C6070"}
IRON = {"color": "#4B4541", "rust": "#7A4426", "bare": "#A39C93"}
DARK_IRON = {"color": "#3C383A", "rust": "#6B3E26", "bare": "#A8A29A"}
# the courtyard's lavender stone (tools/courtyard/props.py PAL["stone"])
STONE = {"color": "#A690B0", "light": "#D6C6DC"}
PALE_STONE = {"color": "#C7B6CB", "light": "#EDE2EF"}
DARK_STONE = {"color": "#5E4A55", "light": "#9C8592"}
SANDSTONE = {"color": "#D58F57", "light": "#F7CFA0"}
BRICK = {"color": "#A9604C", "light": "#DDA08A"}
CLAY = {"color": "#8E5A43"}
LEATHER = {"color": "#5E3420"}

# what glows, and in which colour (the game makes these Neon)
GLOW: dict[str, str] = {}
# where each prop's lights hang, from its foot
LIGHTS: dict[str, list[dict]] = {}


def light(prop: str, at, color: str, brightness: float, range_: float) -> None:
    LIGHTS.setdefault(prop, []).append({"at": [float(v) for v in at], "color": color,
                                        "brightness": brightness, "range": range_})


def glow_mesh(name: str, color: str) -> tuple[Mesh, Builder]:
    mesh = Mesh(name)
    GLOW[name] = color
    return mesh, Builder(mesh, "flat", {"color": "#FFFFFF", "ao": 0.0, "grime_width": 0.0}, group=name, wear=0.0)


# ---------------------------------------------------------------- shapes


def S(k: float) -> np.ndarray:
    m = np.eye(4)
    m[0, 0] = m[1, 1] = m[2, 2] = k
    return m


def sphere(b: Builder, m: np.ndarray, r: float, seg: int = 16, rings: int = 8) -> None:
    prof = [(r * math.sin(a), -r * math.cos(a)) for a in np.linspace(0, math.pi, rings + 1)]
    prof[0] = (0.0, -r)
    prof[-1] = (0.0, r)
    b.lathe(m, prof, seg=seg)


def torus(b: Builder, m: np.ndarray, R: float, r: float, seg: int = 32, rseg: int = 10) -> None:
    """A ring round local y: its middle R from the axis, r thick."""
    prof = [(R + r * math.cos(a), r * math.sin(a)) for a in np.linspace(-math.pi / 2, 1.5 * math.pi, rseg + 1)]
    b.lathe(m, prof, seg=seg, cap_bottom=False, cap_top=False)


def cylinder(b: Builder, m: np.ndarray, r: float, h: float, seg: int = 16) -> None:
    b.lathe(m, [(r, 0.0), (r, h)], seg=seg)


def rod(b: Builder, p0, p1, r: float, seg: int = 8) -> None:
    b.tube(np.eye(4), [p0, p1], r, seg=seg)


def flame(b: Builder, m: np.ndarray, r: float, h: float, seg: int = 9, twist: float = 0.0) -> None:
    """A tongue of fire: round at its foot, drawn up to a point."""
    prof = [(0.0, 0.0), (r * 0.7, 0.05 * h), (r, 0.2 * h), (r * 0.85, 0.45 * h), (r * 0.45, 0.75 * h),
            (r * 0.12, 0.95 * h), (0.0, h)]
    b.lathe(m @ Ry(twist), prof, seg=seg)


def gem(b: Builder, m: np.ndarray, r: float, h: float, seg: int = 6) -> None:
    """A crystal: a short point below, a long one above."""
    b.lathe(m, [(0.0, -0.3 * h), (r, 0.0), (r * 0.9, 0.55 * h), (0.0, h)], seg=seg, sharp=(1, 2))


def stones_ring(b: Builder, R: float, n: int, size: float, seed: int) -> None:
    rng = np.random.default_rng(seed)
    for k in range(n):
        a = 2 * math.pi * (k + rng.uniform(-0.15, 0.15)) / n
        s = size * rng.uniform(0.8, 1.15)
        b.using(group=f"stone{seed}_{k}").box(T(R * math.sin(a), s * 0.42, R * math.cos(a)) @ Ry(math.degrees(a)),
                                             (s, s * 0.85, s * 0.8), bevel=0.08)


def logs(b: Builder, n: int, length: float, r: float, seed: int, y: float = 0.15) -> None:
    rng = np.random.default_rng(seed)
    for k in range(n):
        a = math.pi * k / n + rng.uniform(-0.2, 0.2)
        dx, dz = math.cos(a) * length / 2, math.sin(a) * length / 2
        b.using(params=dict(DARK_OAK, seed=seed + k), group=f"log{seed}_{k}").tube(
            np.eye(4), [(-dx, y + 0.02 * k, -dz), (dx, y + 0.02 * k, dz)], r, seg=7)


def coals(b: Builder, R: float, n: int, y: float, seed: int, size: float = 0.16) -> None:
    rng = np.random.default_rng(seed)
    for k in range(n):
        rr = R * math.sqrt(rng.uniform(0, 1))
        a = rng.uniform(0, 2 * math.pi)
        s = size * rng.uniform(0.7, 1.3)
        gem(b, T(rr * math.sin(a), y, rr * math.cos(a)) @ Ry(rng.uniform(0, 360)) @ Rx(rng.uniform(-30, 30)),
            s, s * 1.2, seg=5)


# ================================================================ stage 1


def anvil() -> list[Mesh]:
    """A smith's anvil on a squat oak stump bound with iron hoops: a
    polished steel face with a hardy hole and a pritchel hole, a step down
    to a horn drooping to a point, a heel, a broad foot and a narrow
    waist; a small hammer resting on its face, tongs leaning on the stump."""
    mesh = Mesh("Anvil")
    Builder(mesh, "wood", dict(DARK_OAK, seed=3), group="stump").lathe(
        np.eye(4), [(0.8, 0.0), (0.84, 0.08), (0.76, 0.6), (0.74, 1.1), (0.7, 1.16), (0.0, 1.17)], seg=16,
        sharp=(4,))
    iron = Builder(mesh, "iron", dict(DARK_IRON, seed=4, wear_width=0.05), group="anvil")
    for k, (y, r) in enumerate(((0.3, 0.815), (0.95, 0.75))):
        torus(iron.using(group=f"hoop{k}", params=dict(IRON, seed=7 + k)), T(0, y, 0), r, 0.035, seg=28, rseg=5)
    y = 1.17
    iron.box(T(0, y + 0.1, 0), (1.3, 0.2, 0.92), bevel=0.05)
    for sx in (-1, 1):
        for sz in (-1, 1):
            iron.using(group=f"foot{sx}{sz}").box(T(sx * 0.58, y + 0.06, sz * 0.4), (0.26, 0.12, 0.24), bevel=0.04)
    iron.lathe(T(0, y + 0.2, 0) @ Ry(45) @ np.diag([1.55, 1, 1.0, 1]), [(0.5, 0.0), (0.32, 0.42)], seg=4,
               cap_bottom=False, cap_top=False)
    iron.box(T(-0.05, y + 0.62 + 0.22, 0), (1.9, 0.44, 0.8), bevel=0.05)
    iron.box(T(-1.12, y + 0.7 + 0.22, 0), (0.36, 0.28, 0.6), bevel=0.04)
    iron.using(group="step").box(T(0.99, y + 0.83, 0), (0.24, 0.26, 0.66), bevel=0.04)
    iron.using(group="horn").tube(np.eye(4), [(1.06, y + 0.84, 0), (1.38, y + 0.84, 0), (1.75, y + 0.78, 0),
                                              (2.08, y + 0.68, 0)], [0.27, 0.2, 0.11, 0.03], seg=14)
    steel = Builder(mesh, "metal", {"color": "#6A686E", "light": "#B4B2BA", "dark": "#3A383E", "seed": 6,
                                    "wear_width": 0.02}, group="face")
    steel.box(T(-0.1, y + 1.075, 0), (1.74, 0.035, 0.72), bevel=0.012)
    dark = Builder(mesh, "flat", {"color": "#1C1612", "ao": 0.0}, group="holes", wear=0.0)
    dark.box(T(-0.78, y + 1.094, 0.0), (0.12, 0.004, 0.12), bevel=0.0)
    dark.using(group="pritchel").disc(T(-0.55, y + 1.094, 0.0), 0.035, 10)
    # a small hammer resting on the face
    Builder(mesh, "wood", dict(HAZEL, seed=8), group="rest_handle").tube(
        np.eye(4), [(-0.25, y + 1.14, 0.12), (0.55, y + 1.14, 0.3)], 0.04, seg=8)
    iron.using(group="rest_head", params=dict(IRON, seed=9)).box(T(-0.3, y + 1.19, 0.11) @ Ry(-12.7),
                                                                 (0.14, 0.16, 0.34), bevel=0.03)
    # tongs leaning on the stump
    tongs = iron.using(group="tongs", params=dict(IRON, seed=10))
    pivot = np.array([0.82, 0.72, 0.5])
    for k, (foot, jaw) in enumerate((((1.14, 0.02, 0.36), (0.7, 1.0, 0.44)), ((1.2, 0.02, 0.58), (0.7, 1.0, 0.56)))):
        f, j = np.array(foot), np.array(jaw)
        tongs.using(group=f"tong{k}").tube(np.eye(4), [f, pivot, j], [0.025, 0.03, 0.022], seg=6)
    sphere(tongs.using(group="tong_pin"), T(*pivot), 0.045, seg=8, rings=4)
    return [mesh]


def chute() -> list[Mesh]:
    """A slab chute: a boarded trough sloping down toward the bench (+Z its
    low end, which rests on the bench's stone, 2 studs up), on two legs at
    its high end, an iron lip where slabs slide off, one slab on its way
    down."""
    mesh = Mesh("Chute")
    L, W, drop = 3.0, 1.1, 1.0
    ang = math.degrees(math.atan2(drop, L))
    low = 2.12
    mid_y = low + drop / 2
    tr = T(0, mid_y, 0) @ Rx(ang)
    wood = Builder(mesh, "wood", dict(PINE), group="trough")
    wood.using(params=dict(PINE, seed=1)).box(tr, (W, 0.12, L), bevel=0.03)
    for side in (-1, 1):
        wood.using(params=dict(PINE, seed=2 + side), group=f"side{side}").box(
            tr @ T(side * (W / 2 + 0.05), 0.2, 0), (0.1, 0.46, L), bevel=0.03)
    z = -L / 2 + 0.3
    top = mid_y - math.tan(math.radians(ang)) * z - 0.08
    for side in (-1, 1):
        wood.using(params=dict(OAK, seed=7 + side), group=f"leg{side}").box(
            T(side * (W / 2 - 0.1), top / 2, z), (0.16, top, 0.16), bevel=0.03)
        wood.using(params=dict(OAK, seed=11 + side), group=f"brace{side}").box(
            T(side * (W / 2 - 0.1), top * 0.55, z + 0.45) @ Rx(-50), (0.1, 1.1, 0.1), bevel=0.02)
    wood.using(params=dict(OAK, seed=9), group="rail").box(T(0, top * 0.4, z), (W - 0.2, 0.12, 0.1), bevel=0.02)
    Builder(mesh, "iron", dict(IRON, seed=2), group="lip").box(tr @ T(0, 0.08, L / 2 + 0.02), (W + 0.22, 0.2, 0.1),
                                                               bevel=0.02)
    Builder(mesh, "stone", dict(STONE, seed=5), group="slab").box(tr @ T(0, 0.25, -0.5), (0.8, 0.36, 0.95), bevel=0.06)
    return [mesh]


# ================================================================ stage 2


def strongbox() -> list[Mesh]:
    """A strongbox of dark oak with a rounded lid on a plinth rim: iron
    bands and rivets round it, iron corner brackets, a ring handle on each
    end, an iron trim where the lid shuts, a gold hasp and lock plate on its
    front, a stack of gold coins on its lid and two by its foot."""
    mesh = Mesh("Strongbox")
    w, h, d = 1.6, 0.72, 1.05
    wood = Builder(mesh, "wood", dict(DARK_OAK, seed=1), group="box")
    wood.box(T(0, h / 2 + 0.04, 0), (w, h - 0.08, d), bevel=0.04)
    wood.using(params=dict(DARK_OAK, seed=4), group="foot").box(T(0, 0.05, 0), (w + 0.08, 0.1, d + 0.08), bevel=0.03)
    R = d / 2

    def lid(u, v):
        a = math.pi * u
        return (-w / 2 + w * v, h + 0.55 * R * math.sin(a), R * math.cos(a))

    wood.using(params=dict(DARK_OAK, seed=2), group="lid").grid(np.eye(4), lid, 16, 4, flip=True)
    for sx in (-1, 1):
        ts = np.linspace(1, 0, 17) if sx > 0 else np.linspace(0, 1, 17)
        wood.using(params=dict(DARK_OAK, seed=3), group=f"lidend{sx}").polygon(
            np.eye(4), [(sx * w / 2, h + 0.55 * R * math.sin(math.pi * t), R * math.cos(math.pi * t)) for t in ts])
    iron = Builder(mesh, "iron", dict(IRON, seed=6, wear_width=0.03), group="bands")
    for x in (-0.55, 0.0, 0.55):
        iron.using(group=f"band{x}").box(T(x, h / 2 + 0.04, 0), (0.12, h - 0.06, d + 0.04), bevel=0.02)

        def strap(u, v, x=x):
            a = math.pi * u
            r = R + 0.02
            return (x - 0.06 + 0.12 * v, h + 0.55 * r * math.sin(a) + 0.01, r * math.cos(a))

        iron.using(group=f"strap{x}").grid(np.eye(4), strap, 14, 1, flip=True)
        for y in (0.2, h - 0.12):
            for sz in (-1, 1):
                sphere(iron.using(group=f"rivet{x}{y}{sz}"), T(x, y, sz * (d / 2 + 0.03)), 0.035, seg=6, rings=3)
    # the trim where the lid shuts
    for sz in (-1, 1):
        iron.using(group=f"trim_z{sz}").box(T(0, h, sz * (d / 2 + 0.015)), (w + 0.04, 0.06, 0.04), bevel=0.012)
    for sx in (-1, 1):
        iron.using(group=f"trim_x{sx}").box(T(sx * (w / 2 + 0.015), h, 0), (0.04, 0.06, d + 0.06), bevel=0.012)
    # corner brackets, riveted
    for sx in (-1, 1):
        for sz in (-1, 1):
            cx, cz = sx * w / 2, sz * d / 2
            iron.using(group=f"bracket_f{sx}{sz}").box(T(cx - sx * 0.08, h / 2 + 0.05, cz + sz * 0.012),
                                                       (0.16, h - 0.1, 0.03), bevel=0.01)
            iron.using(group=f"bracket_s{sx}{sz}").box(T(cx + sx * 0.012, h / 2 + 0.05, cz - sz * 0.08),
                                                       (0.03, h - 0.1, 0.16), bevel=0.01)
            for y in (0.22, h - 0.14):
                sphere(iron.using(group=f"brivet{sx}{sz}{y}"), T(cx - sx * 0.08, y, cz + sz * 0.03), 0.025, seg=6,
                       rings=3)
    # a ring handle on each end
    for sx in (-1, 1):
        x = sx * (w / 2 + 0.03)
        iron.using(group=f"handle_plate{sx}").box(T(x, h * 0.62, 0), (0.04, 0.12, 0.26), bevel=0.012)
        torus(iron.using(group=f"handle{sx}"), T(x + sx * 0.03, h * 0.62 - 0.1, 0) @ Rz(90), 0.11, 0.022, seg=16,
              rseg=5)
    # the lock: a shield of gold with a keyhole, the hasp coming down from the lid
    gold = Builder(mesh, "metal", dict(GOLD, seed=3, wear_width=0.02), group="lock")
    plate = [(-0.16, 0.12), (0.16, 0.12), (0.16, -0.06), (0.0, -0.18), (-0.16, -0.06)]
    gold.prism(T(0, h - 0.2, d / 2 + 0.02), plate, 0.04, bevel=0.012)

    def hasp(u, v):
        a = math.pi * 0.24 * u
        r = R + 0.032
        return (-0.075 + 0.15 * v, h + 0.55 * r * math.sin(a), r * math.cos(a))

    gold.using(group="hasp").grid(np.eye(4), hasp, 6, 1, flip=True)
    gold.using(group="hasp_tab").box(T(0, h - 0.035, R + 0.04), (0.15, 0.09, 0.025), bevel=0.008)
    sphere(gold.using(group="hasp_pin"), T(0, h - 0.06, d / 2 + 0.07), 0.03, seg=8, rings=4)
    dark = Builder(mesh, "flat", {"color": "#2A1A12", "ao": 0.0}, group="keyhole", wear=0.0)
    dark.disc(T(0, h - 0.2, d / 2 + 0.061) @ Rx(90), 0.03, 10)
    dark.using(group="keyslot").polygon(T(0, h - 0.2, d / 2 + 0.061), [(-0.012, 0.0, 0.0), (0.012, 0.0, 0.0),
                                                                        (0.02, -0.08, 0.0), (-0.02, -0.08, 0.0)][::-1])
    # coins: a stack on the lid, two by its foot
    coin = Builder(mesh, "metal", dict(GOLD, seed=8, wear_width=0.01), group="coins")
    rng = np.random.default_rng(5)
    top = h + 0.55 * R
    for k in range(5):
        cylinder(coin.using(group=f"coin{k}"), T(-0.3 + rng.uniform(-0.02, 0.02), top - 0.01 + 0.032 * k,
                                                 rng.uniform(-0.02, 0.02)) @ Ry(rng.uniform(0, 360)), 0.1, 0.03, seg=14)
    cylinder(coin.using(group="coin_floor0"), T(0.55, 0.0, 0.66) @ Ry(20), 0.1, 0.03, seg=14)
    cylinder(coin.using(group="coin_floor1"), T(0.4, 0.09, 0.62) @ Rz(70) @ Rx(10), 0.1, 0.03, seg=14)
    return [mesh]


def brazier() -> list[Mesh]:
    """The Ember Brazier: a wrought-iron bowl on three curled legs, heaped
    with glowing coals, flames licking up."""
    mesh = Mesh("Brazier")
    iron = Builder(mesh, "iron", dict(DARK_IRON, seed=8), group="brazier")
    top = 2.0
    bowl = [(0.18, top - 0.55), (0.6, top - 0.42), (0.88, top - 0.15), (0.95, top), (0.9, top + 0.04),
            (0.82, top - 0.06), (0.55, top - 0.3), (0.0, top - 0.36)]
    iron.lathe(np.eye(4), bowl, seg=24, cap_bottom=True, sharp=(3, 4))
    torus(iron.using(group="rim"), T(0, top, 0), 0.95, 0.05, seg=32, rseg=6)
    for k in range(3):
        a = math.radians(120 * k)
        c, s = math.sin(a), math.cos(a)
        path = [(0.25 * c, top - 0.5, 0.25 * s), (0.55 * c, top - 1.0, 0.55 * s), (0.62 * c, 0.5, 0.62 * s),
                (0.72 * c, 0.12, 0.72 * s), (0.86 * c, 0.1, 0.86 * s), (0.9 * c, 0.24, 0.9 * s)]
        iron.using(group=f"leg{k}").tube(np.eye(4), path, [0.07, 0.065, 0.06, 0.055, 0.05, 0.04], seg=8)
    torus(iron.using(group="ring"), T(0, 0.75, 0), 0.6, 0.03, seg=24, rseg=5)
    hot, hb = glow_mesh("BrazierGlow", "#FF7A2A")
    hb.lathe(np.eye(4), [(0.0, top - 0.3), (0.8, top - 0.12), (0.55, top + 0.08), (0.0, top + 0.16)], seg=14)
    coals(hb, 0.6, 10, top + 0.05, 3, 0.14)
    fire, fb = glow_mesh("BrazierFlame", "#FFC24A")
    for k, (x, z, h, r) in enumerate(((0.0, 0.0, 1.0, 0.3), (0.32, 0.15, 0.7, 0.2), (-0.28, 0.2, 0.62, 0.2),
                                      (0.1, -0.3, 0.75, 0.22), (-0.2, -0.22, 0.5, 0.16))):
        flame(fb, T(x, top + 0.05, z), r, h, twist=37 * k)
    light("Brazier", (0, top + 0.8, 0), "#FF9A4A", 1.6, 14)
    return [mesh, hot, fire]


def grindstone(gold: bool = False) -> list[Mesh]:
    """A grindstone: a stone wheel (gold, for the Gilded one) turning in
    an oak frame over a water trough, a crank on its axle."""
    name = "Goldstone" if gold else "Grindstone"
    mesh = Mesh(name)
    wood_p = dict(DARK_OAK if gold else OAK)
    wood = Builder(mesh, "wood", wood_p, group="frame")
    for z in (-0.42, 0.42):
        wood.using(params=dict(wood_p, seed=int(10 + z * 10)), group=f"runner{z}").box(T(0, 0.12, z), (2.0, 0.24, 0.22),
                                                                                       bevel=0.04)
        for x in (-0.18,):
            wood.using(params=dict(wood_p, seed=int(20 + z * 10)), group=f"post{z}").box(
                T(x, 0.24 + 0.68, z), (0.2, 1.36, 0.2), bevel=0.04)
    for x in (-0.8, 0.8):
        wood.using(params=dict(wood_p, seed=int(30 + x * 10)), group=f"cross{x}").box(T(x, 0.3, 0), (0.2, 0.14, 1.06),
                                                                                      bevel=0.03)
    wood.using(params=dict(wood_p, seed=41), group="trough").box(T(0.0, 0.5, 0), (1.5, 0.36, 0.56), bevel=0.04)
    Builder(mesh, "liquid", {"color": "#5E9BC4", "deep": "#2D5E86", "seed": 2, "ao": 0.2}, group="water",
            wear=0.0).box(T(0.0, 0.69, 0), (1.36, 0.03, 0.44), bevel=0.0)
    axle_y = 1.22
    if gold:
        wheel = Builder(mesh, "metal", dict(GOLD, seed=5, wear_width=0.03), group="wheel")
    else:
        wheel = Builder(mesh, "stone", {"color": "#B5A99F", "light": "#E2D9CF", "seed": 4}, group="wheel")
    wheel.lathe(T(0, axle_y, 0) @ Rx(90),
                [(0.0, -0.16), (0.86, -0.16), (0.92, -0.1), (0.92, 0.1), (0.86, 0.16), (0.0, 0.16)],
                seg=32, sharp=(1, 2, 3, 4))
    if gold:
        g = Builder(mesh, "gem", {"color": "#E0405A", "light": "#FFC4CC", "dark": "#6E1424", "seed": 3, "ao": 0.2},
                    group="gems", wear=0.0)
        for sz in (-1, 1):
            g.using(group=f"gem{sz}").lathe(T(0, axle_y, sz * 0.17) @ Rx(90 * sz),
                                            [(0.0, 0.0), (0.16, 0.03), (0.1, 0.08), (0.0, 0.09)], seg=8)
    metal = Builder(mesh, "iron", dict(IRON, seed=3), group="axle")
    metal.tube(np.eye(4), [(0, axle_y, -0.6), (0, axle_y, 0.62)], 0.06, seg=8)
    metal.using(group="crank").box(T(0, axle_y - 0.22, 0.62), (0.09, 0.5, 0.06), bevel=0.01)
    Builder(mesh, "wood", dict(HAZEL, seed=5), group="handle").tube(
        np.eye(4), [(0, axle_y - 0.45, 0.62), (0, axle_y - 0.45, 0.95)], 0.055, seg=8)
    return [mesh]


# ================================================================ stage 3


def cauldron(name: str, scale: float, brew: str, gold_rim: bool = False, hearth: bool = False) -> list[Mesh]:
    """A black iron cauldron on stubby legs over a log fire, brimming with a
    glowing brew; the grand one on a round stone hearth with a gold rim."""
    mesh = Mesh(name)
    m0 = S(scale)
    lift = 0.0
    if hearth:
        st = Builder(mesh, "stone", dict(STONE, seed=7), group="hearth")
        st.lathe(np.eye(4), [(1.75, 0.0), (1.78, 0.32), (1.68, 0.4), (0.0, 0.41)], seg=10, sharp=(1, 2))
        stones_ring(st, 1.45, 11, 0.42, 5)
        lift = 0.41
        m0 = T(0, lift, 0) @ S(scale)
    iron = Builder(mesh, "iron", dict(DARK_IRON, seed=11, wear_width=0.03), group="pot")
    pot = [(0.0, 0.5), (0.45, 0.52), (0.78, 0.72), (0.92, 1.02), (0.9, 1.3), (0.8, 1.5), (0.78, 1.58)]
    iron.lathe(m0, pot, seg=28, cap_bottom=True, cap_top=False)
    iron.using(group="inner").lathe(m0, [(0.71, 1.62), (0.72, 1.38)], seg=28, cap_bottom=False, cap_top=False)
    rim = Builder(mesh, "metal", dict(GOLD, seed=4, wear_width=0.02), group="rim") if gold_rim else \
        iron.using(group="rim")
    torus(rim, m0 @ T(0, 1.6, 0), 0.76, 0.07, seg=32, rseg=8)
    for k in range(3):
        a = math.radians(120 * k + 30)
        x, z = 0.55 * math.sin(a), 0.55 * math.cos(a)
        iron.using(group=f"leg{k}").tube(m0, [(x * 0.9, 0.62, z * 0.9), (x, 0.3, z), (x * 1.1, 0.0, z * 1.1)],
                                         [0.1, 0.09, 0.07], seg=8)
    for sx in (-1, 1):
        torus(iron.using(group=f"ear{sx}"), m0 @ T(sx * 0.9, 1.42, 0) @ Rz(90), 0.14, 0.03, seg=12, rseg=5)
    logs(Builder(mesh, "wood", dict(DARK_OAK), group="logs"), 4, 1.3 * scale, 0.1 * scale, 31,
         y=lift + 0.1 * scale)
    brew_m, bb = glow_mesh(f"{name}Brew", brew)
    bb.lathe(m0, [(0.0, 1.5), (0.72, 1.5), (0.0, 1.52)], seg=28, cap_bottom=False)
    rng = np.random.default_rng(len(name))
    for k in range(6):
        a, r = rng.uniform(0, 2 * math.pi), rng.uniform(0.1, 0.55)
        sphere(bb, m0 @ T(r * math.sin(a), 1.52, r * math.cos(a)), rng.uniform(0.05, 0.11), seg=8, rings=4)
    fire, fb = glow_mesh(f"{name}Fire", "#FF8A2A")
    for k, (x, z, h) in enumerate(((0.0, 0.0, 0.55), (0.25, 0.1, 0.4), (-0.22, -0.12, 0.42), (0.05, -0.28, 0.35))):
        flame(fb, m0 @ T(x, 0.12, z), 0.14, h, twist=40 * k)
    light(name, (0, lift + 1.9 * scale, 0), brew, 1.3, 12 * scale)
    return [mesh, brew_m, fire]


def gear_outline(teeth: int, r_out: float, r_in: float, tip: float = 0.35) -> list:
    """A gear's outline (x, y), counter-clockwise: `teeth` flat-topped teeth
    reaching r_out from a rim at r_in (`tip`: a tooth's top, as a share of
    its pitch)."""
    pts = []
    pitch = 2 * math.pi / teeth
    for k in range(teeth):
        a = k * pitch
        for da, r in ((-0.5 * pitch + 0.08 * pitch, r_in), (-tip * 0.5 * pitch - 0.06 * pitch, r_in),
                      (-tip * 0.5 * pitch, r_out), (tip * 0.5 * pitch, r_out),
                      (tip * 0.5 * pitch + 0.06 * pitch, r_in), (0.5 * pitch - 0.08 * pitch, r_in)):
            pts.append((r * math.cos(a + da), r * math.sin(a + da)))
    return pts


def gear(b: Builder, m: np.ndarray, teeth: int, r_out: float, r_in: float, depth: float, hub: float,
         hub_b: Builder | None = None) -> None:
    """A gear lying in m's xy plane, pushed out `depth` along +z, with a
    raised hub and four spokes' worth of bolts on its face."""
    pts = gear_outline(teeth, r_out, r_in)
    n = len(pts)
    # three charts, not one per tooth face: the face, the back, the teeth's sides in one strip
    b.polygon(m, [(x, y, depth) for x, y in pts])
    b.polygon(m, [(x, y, 0.0) for x, y in pts[::-1]])
    b.grid(m, lambda u, v: (*pts[int(round(u * n)) % n], depth * v), n, 1, closed_u=True, smooth=False)
    if hub <= 0:
        return
    hb = hub_b or b
    hb.using(group=b.group + "_hub").lathe(m @ T(0, 0, depth) @ Rx(90),
                                           [(hub, -0.005), (hub, 0.03), (hub * 0.7, 0.05), (0.0, 0.05)], seg=12,
                                           cap_bottom=False)
    for k in range(4):
        a = math.radians(90 * k + 45)
        rr = (r_in + hub) * 0.5
        sphere(hb.using(group=f"{b.group}_bolt{k}"), m @ T(rr * math.cos(a), rr * math.sin(a), depth), 0.022,
               seg=6, rings=3)


def apprentice() -> list[Mesh]:
    """The Clockwork Apprentice: a brass automaton on a geared plinth. A
    riveted boiler of a body with a porthole in its chest (its furnace core
    glowing inside) and a pressure gauge; a round helmet of a head with lamp
    eyes in brass bezels, a mouth grille, gear ears and a little chimney;
    jointed iron limbs in brass sleeves, pauldrons on its shoulders, clamp
    hands, a hammer raised in its right; a wind-up key and gears on its
    back, copper pipes round its sides."""
    mesh = Mesh("Apprentice")
    brass = Builder(mesh, "metal", dict(BRASS, seed=1, wear_width=0.02), group="body")
    gold = Builder(mesh, "metal", dict(GOLD, seed=2, wear_width=0.015), group="trim")
    copper = Builder(mesh, "metal", dict(COPPER, seed=3, wear_width=0.015), group="pipes")
    iron = Builder(mesh, "iron", dict(DARK_IRON, seed=2, wear_width=0.03), group="joints")
    dark = Builder(mesh, "flat", {"color": "#1E1714", "ao": 0.0}, group="slots", wear=0.0)

    # the plinth: an iron gear lying flat, a brass step on it, a plaque
    gear(iron.using(group="plinth"), T(0, 0, 0) @ Rx(-90), 22, 0.66, 0.6, 0.14, 0.0)
    brass.using(group="step").lathe(T(0, 0.14, 0), [(0.52, 0.0), (0.52, 0.05), (0.48, 0.08), (0.0, 0.08)], seg=24,
                                    cap_bottom=False)
    for k in range(10):
        a = math.radians(36 * k + 18)
        sphere(gold.using(group=f"plinth_rivet{k}"), T(0.42 * math.sin(a), 0.22, 0.42 * math.cos(a)), 0.025,
               seg=6, rings=3)

    # legs: iron rods between brass joints, brass greaves, boots
    foot_y = 0.22
    for sx in (-1, 1):
        x = sx * 0.21
        hip, knee, ankle = (x, 1.08, 0.0), (x * 1.05, 0.68, 0.05), (x, 0.4, 0.04)
        iron.using(group=f"thigh{sx}").tube(np.eye(4), [hip, knee], 0.07, seg=10)
        brass.using(group=f"thighguard{sx}").tube(np.eye(4), [(x, 1.0, 0.01), (x * 1.04, 0.8, 0.035)],
                                                  [0.1, 0.105], seg=12)
        sphere(brass.using(group=f"knee{sx}"), T(*knee), 0.11, seg=12, rings=6)
        brass.using(group=f"kneecap{sx}").lathe(T(knee[0], knee[1], knee[2] + 0.07) @ Rx(90),
                                                [(0.08, 0.0), (0.075, 0.04), (0.04, 0.07), (0.0, 0.075)], seg=10,
                                                cap_bottom=False)
        brass.using(group=f"greave{sx}").tube(np.eye(4), [(x * 1.04, 0.62, 0.05), (x, 0.44, 0.045)],
                                              [0.1, 0.125], seg=12)
        torus(gold.using(group=f"greave_band{sx}"), T(x, 0.47, 0.045), 0.125, 0.022, seg=16, rseg=5)
        iron.using(group=f"piston{sx}").tube(np.eye(4), [(x + sx * 0.1, 1.02, -0.06), (x + sx * 0.12, 0.5, -0.04)],
                                             0.028, seg=6)
        sphere(iron.using(group=f"ankle{sx}"), T(*ankle), 0.08, seg=8, rings=4)
        brass.using(group=f"boot{sx}").box(T(x, foot_y + 0.08, 0.08), (0.26, 0.16, 0.42), bevel=0.05)
        brass.using(group=f"toe{sx}").lathe(T(x, foot_y, 0.29) @ S(1.0),
                                            [(0.13, 0.0), (0.13, 0.06), (0.1, 0.13), (0.0, 0.15)], seg=12,
                                            arc=(-90.0, 90.0), cap_bottom=False)
        iron.using(group=f"sole{sx}").box(T(x, foot_y + 0.015, 0.1), (0.28, 0.03, 0.48), bevel=0.01)

    # the hips: an iron skirt, a gold belt
    iron.using(group="hips").lathe(np.eye(4), [(0.24, 0.98), (0.33, 1.02), (0.36, 1.12), (0.3, 1.2)], seg=20)
    torus(gold.using(group="belt"), T(0, 1.13, 0), 0.355, 0.03, seg=24, rseg=5)

    # the body: a riveted boiler
    body = [(0.3, 1.16), (0.42, 1.24), (0.49, 1.42), (0.52, 1.75), (0.5, 2.08), (0.42, 2.24), (0.22, 2.31),
            (0.0, 2.32)]
    brass.using(group="boiler").lathe(np.eye(4), body, seg=28)
    for y, r in ((1.42, 0.495), (2.08, 0.505)):
        torus(iron.using(group=f"band{y}"), T(0, y, 0), r, 0.032, seg=32, rseg=6)
        for k in range(14):
            a = 2 * math.pi * (k + 0.5) / 14
            if abs(math.sin(a)) < 0.45 and math.cos(a) > 0:
                continue  # the porthole's side stays clear
            sphere(gold.using(group=f"rivet{y}_{k}"), T((r + 0.03) * math.sin(a), y, (r + 0.03) * math.cos(a)),
                   0.022, seg=6, rings=3)
    # the porthole: an iron flange, a gold bezel with bolts, the core's glass
    cy, pz = 1.75, 0.57
    iron.using(group="flange").lathe(T(0, cy, pz - 0.17) @ Rx(90), [(0.27, 0.0), (0.27, 0.15), (0.25, 0.17),
                                                                    (0.0, 0.17)], seg=24, sharp=(1,), cap_bottom=False)
    torus(gold.using(group="bezel"), T(0, cy, pz) @ Rx(90), 0.19, 0.04, seg=28, rseg=8)
    for k in range(8):
        a = math.radians(45 * k + 22.5)
        sphere(gold.using(group=f"bezel_bolt{k}"), T(0.247 * math.cos(a), cy + 0.247 * math.sin(a), pz), 0.018,
               seg=6, rings=3)
    # a pressure gauge up on the left of its chest
    gm = T(0, 1.95, 0.0) @ Ry(-40) @ T(0, 0, 0.49) @ Rx(90)
    gold.using(group="gauge").lathe(gm, [(0.09, -0.02), (0.095, 0.03), (0.08, 0.045), (0.07, 0.03), (0.0, 0.03)],
                                    seg=16, cap_bottom=False)
    Builder(mesh, "paint", {"color": "#F2E6C8", "seed": 9}, group="gauge_face", wear=0.0).disc(gm @ T(0, 0.032, 0),
                                                                                               0.068, 16)
    dark.using(group="needle").box(gm @ T(0.02, 0.036, -0.015) @ Ry(40), (0.07, 0.004, 0.012), bevel=0.0)
    # a vent low on its belly
    brass.using(group="vent").lathe(T(0, 0, 0), [(0.44, 1.27), (0.47, 1.27), (0.505, 1.4), (0.475, 1.4)], seg=10,
                                    arc=(-28.0, 28.0), sharp=(1, 2, 3), cap_bottom=False, cap_top=False)
    for k in range(4):
        a = math.radians(-18 + 12 * k)
        dark.using(group=f"vent_slot{k}").box(T(0.488 * math.sin(a), 1.335, 0.488 * math.cos(a)) @
                                              Ry(math.degrees(a)) @ Rx(15), (0.03, 0.09, 0.02), bevel=0.0)

    # the neck and the head: a round helmet
    iron.using(group="neck").tube(np.eye(4), [(0, 2.28, 0), (0, 2.5, 0)], 0.1, seg=12)
    torus(gold.using(group="collar"), T(0, 2.34, 0), 0.14, 0.035, seg=18, rseg=6)
    head = [(0.0, 2.44), (0.2, 2.45), (0.29, 2.5), (0.33, 2.6), (0.34, 2.76), (0.31, 2.88), (0.22, 2.96),
            (0.0, 2.99)]
    brass.using(group="head").lathe(np.eye(4), head, seg=28)
    torus(gold.using(group="brow"), T(0, 2.88, 0), 0.31, 0.022, seg=28, rseg=5)
    for k in range(10):
        a = 2 * math.pi * k / 10 + math.pi / 10
        sphere(gold.using(group=f"crown_rivet{k}"), T(0.25 * math.sin(a), 2.94, 0.25 * math.cos(a)), 0.02,
               seg=6, rings=3)
    # the visor: a dark band round its face, the eyes' bezels on it
    iron.using(group="visor").lathe(np.eye(4), [(0.33, 2.66), (0.355, 2.67), (0.355, 2.85), (0.33, 2.86)], seg=16,
                                    arc=(-62.0, 62.0), sharp=(1, 2), cap_bottom=False, cap_top=False)
    ey = 2.76
    for sx in (-1, 1):
        a = sx * 21.0
        em = T(0, ey, 0) @ Ry(a) @ T(0, 0, 0.355) @ Rx(90)
        torus(gold.using(group=f"eye_bezel{sx}"), em, 0.075, 0.024, seg=18, rseg=6)
    # the mouth: a grille under the visor
    gm = T(0, 2.57, 0.315) @ Rx(22)
    gold.using(group="grille").box(gm, (0.22, 0.09, 0.04), bevel=0.015)
    for k in range(4):
        dark.using(group=f"grille_slot{k}").box(gm @ T(-0.066 + 0.044 * k, 0, 0.021), (0.018, 0.058, 0.004),
                                                bevel=0.0)
    # ears: iron drums with brass gears on them
    for sx in (-1, 1):
        em = T(sx * 0.33, 2.74, 0) @ Ry(90 * sx)
        iron.using(group=f"ear{sx}").lathe(em @ Rx(90), [(0.11, 0.0), (0.11, 0.05), (0.09, 0.07), (0.0, 0.07)],
                                           seg=14, cap_bottom=False)
        gear(brass.using(group=f"eargear{sx}"), em @ T(0, 0, 0.07), 8, 0.1, 0.075, 0.03, 0.03, hub_b=gold)
    # a little chimney, a gold lip on it
    ch = T(-0.1, 2.9, -0.1)
    iron.using(group="chimney").lathe(ch, [(0.06, 0.0), (0.06, 0.2), (0.08, 0.22), (0.08, 0.27), (0.062, 0.27),
                                           (0.062, 0.21)], seg=12, sharp=(2, 3, 4), cap_bottom=False)
    torus(gold.using(group="chimney_lip"), ch @ T(0, 0.27, 0), 0.071, 0.014, seg=12, rseg=4)

    # shoulders: iron balls under brass pauldrons
    for sx in (-1, 1):
        sh = (sx * 0.58, 2.08, 0.0)
        sphere(iron.using(group=f"shoulder{sx}"), T(*sh), 0.13, seg=12, rings=6)
        pm = T(sh[0], sh[1] + 0.02, sh[2]) @ Rz(-sx * 38)
        brass.using(group=f"pauldron{sx}").lathe(pm, [(0.21, -0.04), (0.2, 0.04), (0.16, 0.11), (0.09, 0.16),
                                                      (0.0, 0.175)], seg=16)
        torus(gold.using(group=f"pauldron_rim{sx}"), pm @ T(0, -0.03, 0), 0.205, 0.02, seg=18, rseg=4)

    def arm(sx: int, shoulder, elbow, wrist, tag: str) -> None:
        iron.using(group=f"{tag}upper").tube(np.eye(4), [shoulder, elbow], 0.06, seg=8)
        s, e = np.array(shoulder), np.array(elbow)
        brass.using(group=f"{tag}sleeve").tube(np.eye(4), [s + (e - s) * 0.3, s + (e - s) * 0.8], [0.09, 0.085], seg=12)
        sphere(brass.using(group=f"{tag}elbow"), T(*elbow), 0.095, seg=10, rings=5)
        w = np.array(wrist)
        brass.using(group=f"{tag}forearm").tube(np.eye(4), [e + (w - e) * 0.15, w], [0.085, 0.1], seg=12)
        d = (w - e) / np.linalg.norm(w - e)
        torus(gold.using(group=f"{tag}cuff"), _along(w - d * 0.03, d), 0.1, 0.02, seg=14, rseg=4)
        iron.using(group=f"{tag}piston").tube(np.eye(4), [s + (e - s) * 0.25 + np.array([0, 0, -0.08]),
                                                          e + (w - e) * 0.6 + np.array([0, 0, -0.08])], 0.022, seg=6)

    # the left arm hangs, its claw open
    arm(-1, (-0.62, 2.02, 0.0), (-0.72, 1.62, 0.06), (-0.68, 1.26, 0.15), "l")
    lw = np.array((-0.68, 1.26, 0.15))
    iron.using(group="lpalm").box(T(*(lw + (0, -0.07, 0.01))), (0.12, 0.1, 0.14), bevel=0.03)
    for k, dz in enumerate((-0.04, 0.05)):
        iron.using(group=f"lclaw{k}").tube(np.eye(4), [lw + (0.0, -0.1, dz), lw + (0.03, -0.2, dz * 1.4),
                                                       lw + (0.07, -0.25, dz * 1.1)], [0.025, 0.022, 0.016], seg=6)
    iron.using(group="lthumb").tube(np.eye(4), [lw + (0.05, -0.08, 0.0), lw + (0.1, -0.16, 0.0)], [0.024, 0.017],
                                    seg=6)
    # the right arm holds the hammer up
    arm(1, (0.62, 2.02, 0.0), (0.88, 2.26, 0.12), (0.8, 2.62, 0.25), "r")
    hx, hz = 0.79, 0.27
    torus(iron.using(group="rgrip"), T(hx, 2.73, hz), 0.065, 0.04, seg=14, rseg=6)
    iron.using(group="rpalm").box(T(hx + 0.06, 2.69, hz - 0.01), (0.08, 0.12, 0.12), bevel=0.03)
    Builder(mesh, "wood", dict(HAZEL, seed=2), group="hammer_handle").tube(
        np.eye(4), [(hx, 2.45, hz), (hx, 3.18, hz)], 0.042, seg=10)
    iron.using(group="hammer_head", params=dict(IRON, seed=6)).box(T(hx, 3.24, hz), (0.46, 0.22, 0.22), bevel=0.035)
    for sx in (-1, 1):
        gold.using(group=f"hammer_band{sx}").box(T(hx + sx * 0.16, 3.24, hz), (0.05, 0.25, 0.25), bevel=0.012)

    # its back: a gear train and a wind-up key, copper pipes round the sides
    gear(brass.using(group="backgear"), T(0, 1.8, -0.5) @ Ry(180), 16, 0.36, 0.31, 0.06, 0.09, hub_b=gold)
    gear(iron.using(group="backgear2"), T(0.29, 1.4, -0.44) @ Ry(180) @ Rz(11), 9, 0.19, 0.155, 0.05, 0.05,
         hub_b=gold)
    gear(copper.using(group="backgear3"), T(-0.26, 2.12, -0.4) @ Ry(180) @ Rz(5), 8, 0.15, 0.12, 0.05, 0.04,
         hub_b=gold)
    ky = 1.8
    iron.using(group="key").tube(np.eye(4), [(0, ky, -0.56), (0, ky, -0.86)], 0.04, seg=10)
    torus(gold.using(group="key_collar"), T(0, ky, -0.62) @ Rx(90), 0.055, 0.022, seg=12, rseg=4)
    for sy in (-1, 1):
        torus(brass.using(group=f"key_bow{sy}"), T(0, ky + sy * 0.14, -0.9) @ Rz(90), 0.1, 0.038, seg=18, rseg=6)
    sphere(brass.using(group="key_hub"), T(0, ky, -0.88), 0.06, seg=10, rings=5)
    for sx in (-1, 1):
        path = np.array([(sx * 0.34, 1.3, -0.26), (sx * 0.5, 1.42, -0.32), (sx * 0.56, 1.75, -0.3),
                         (sx * 0.5, 2.05, -0.3), (sx * 0.32, 2.18, -0.24)])
        copper.using(group=f"pipe{sx}").tube(np.eye(4), path, 0.035, seg=8)
        for k in (1, 2):
            at = (path[k] + path[k + 1]) / 2
            torus(iron.using(group=f"pipe_clamp{sx}{k}"), _along(at, path[k + 1] - path[k]), 0.042, 0.014, seg=10,
                  rseg=4)

    # what glows: its lamp eyes and the core behind the porthole
    eyes, eb = glow_mesh("ApprenticeEyes", "#62F0FF")
    for sx in (-1, 1):
        em = T(0, ey, 0) @ Ry(sx * 21.0) @ T(0, 0, 0.34) @ Rx(90)
        eb.lathe(em, [(0.062, 0.0), (0.06, 0.02), (0.045, 0.035), (0.0, 0.042)], seg=14, cap_bottom=False)
    core, cb = glow_mesh("ApprenticeCore", "#FFB347")
    cb.lathe(T(0, cy, pz - 0.02) @ Rx(90), [(0.17, 0.0), (0.165, 0.03), (0.12, 0.06), (0.0, 0.075)], seg=20,
             cap_bottom=False)
    light("Apprentice", (0, cy, 0.85), "#FFB347", 0.8, 6)
    return [mesh, eyes, core]


def _along(at, d) -> np.ndarray:
    """A frame at `at` whose y axis runs along d (for a ring round a rod)."""
    d = np.asarray(d, float)
    d = d / np.linalg.norm(d)
    ref = np.array([1.0, 0.0, 0.0]) if abs(d[0]) < 0.9 else np.array([0.0, 0.0, 1.0])
    x = np.cross(d, ref)
    x /= np.linalg.norm(x)
    z = np.cross(x, d)
    m = np.eye(4)
    m[:3, 0], m[:3, 1], m[:3, 2], m[:3, 3] = x, d, z, np.asarray(at, float)
    return m


def altar() -> list[Mesh]:
    """The Moonstone Altar: a stepped stone altar, a silver crescent on its
    face, two candles, and on top a silver cradle holding a glowing
    moonstone."""
    mesh = Mesh("Altar")
    st = Builder(mesh, "stone", dict(PALE_STONE, seed=2), group="altar")
    st.using(group="step0").box(T(0, 0.13, 0), (2.3, 0.26, 1.7), bevel=0.06)
    st.using(group="step1").box(T(0, 0.38, 0), (1.9, 0.26, 1.38), bevel=0.06)
    st.using(group="block").box(T(0, 0.98, 0), (1.45, 0.96, 1.02), bevel=0.05)
    st.using(group="top").box(T(0, 1.54, 0), (1.7, 0.16, 1.24), bevel=0.05)
    silver = Builder(mesh, "metal", dict(SILVER, seed=2, wear_width=0.02), group="silver")
    moon = []
    for a in np.linspace(math.radians(35), math.radians(325), 18):
        moon.append((0.36 * math.cos(a), 0.36 * math.sin(a)))
    for a in np.linspace(math.radians(318), math.radians(42), 14):
        moon.append((0.14 + 0.27 * math.cos(a), 0.27 * math.sin(a)))
    silver.using(group="crescent").prism(T(0, 1.0, 0.51) @ Rz(90), moon[::-1], 0.04, bevel=0.012)
    silver.using(group="cradle").lathe(T(0, 1.62, 0), [(0.3, 0.0), (0.24, 0.06), (0.12, 0.12), (0.1, 0.24),
                                                       (0.26, 0.36), (0.3, 0.42), (0.0, 0.3)], seg=16)
    for k in range(4):
        a = math.radians(90 * k + 45)
        silver.using(group=f"prong{k}").tube(np.eye(4), [(0.27 * math.sin(a), 2.0, 0.27 * math.cos(a)),
                                                         (0.3 * math.sin(a), 2.2, 0.3 * math.cos(a)),
                                                         (0.18 * math.sin(a), 2.42, 0.18 * math.cos(a))], 0.025)
    wax = Builder(mesh, "paint", {"color": "#F1E6CF", "seed": 3}, group="candles", wear=0.0)
    for sx in (-1, 1):
        cylinder(wax.using(group=f"candle{sx}"), T(sx * 0.62, 1.62, 0.25), 0.08, 0.38 + 0.08 * sx, seg=10)
    orb, ob = glow_mesh("AltarGlow", "#BFD8FF")
    sphere(ob, T(0, 2.24, 0), 0.3, seg=18, rings=9)
    wick, wb = glow_mesh("AltarCandles", "#FFD27A")
    for sx in (-1, 1):
        flame(wb, T(sx * 0.62, 1.62 + 0.38 + 0.08 * sx + 0.02, 0.25), 0.05, 0.18)
    light("Altar", (0, 2.3, 0), "#AFC8FF", 1.4, 12)
    return [mesh, orb, wick]


# ================================================================ stage 4


BREWS = ["#E0453A", "#4FA8E0", "#7BD15A", "#E0B23A", "#B55AE0", "#3AD6B8", "#F07A2E", "#E85FA8"]


def bottle(b: Builder, m: np.ndarray, kind: int, color: str, seed: int) -> None:
    liq = b.using(look="liquid", params={"color": color, "deep": "#3A1E2E", "seed": seed, "ao": 0.3},
                  group=f"bottle{seed}", wear=0.0)
    if kind == 0:  # a round flask
        prof = [(0.0, 0.0), (0.12, 0.01)] + [(0.2 * math.cos(a), 0.2 + 0.2 * math.sin(a))
                                             for a in np.linspace(-1.0, 1.1, 7)] + [(0.07, 0.48), (0.07, 0.58)]
    elif kind == 1:  # a tall bottle
        prof = [(0.0, 0.0), (0.13, 0.0), (0.14, 0.38), (0.1, 0.48), (0.05, 0.54), (0.05, 0.66)]
    else:  # a squat jar
        prof = [(0.0, 0.0), (0.17, 0.0), (0.19, 0.12), (0.18, 0.3), (0.12, 0.36), (0.12, 0.42)]
    liq.lathe(m, prof, seg=12, cap_top=False)
    top = prof[-1]
    b.using(look="cork", params={"color": "#B9875A", "seed": seed}, group=f"cork{seed}", wear=0.4).lathe(
        m @ T(0, top[1] - 0.04, 0), [(top[0] * 0.95, 0.0), (top[0] * 1.15, 0.12), (0.0, 0.13)], seg=8)


def potion_shelf() -> list[Mesh]:
    """A Potion Shelf: an oak case of three shelves, crowded with flasks,
    tall bottles and jars of every brew."""
    mesh = Mesh("Shelf")
    W, H, D = 2.6, 3.1, 0.72
    wood = Builder(mesh, "wood", dict(OAK), group="case")
    for sx in (-1, 1):
        wood.using(params=dict(OAK, seed=2 + sx), group=f"side{sx}").box(T(sx * (W / 2 - 0.06), H / 2, 0),
                                                                          (0.12, H, D), bevel=0.03)
    for k, y in enumerate((0.12, 1.08, 2.04, H - 0.05)):
        wood.using(params=dict(OAK, seed=10 + k), group=f"board{k}").box(T(0, y, 0.02), (W - 0.1, 0.1, D), bevel=0.02)
    wood.using(params=dict(DARK_OAK, seed=20), group="back").box(T(0, H / 2, -D / 2 + 0.03), (W - 0.12, H - 0.1, 0.05),
                                                                 bevel=0.0)
    rng = np.random.default_rng(7)
    seed = 0
    for y in (0.17, 1.13, 2.09):
        x = -W / 2 + 0.3
        while x < W / 2 - 0.3:
            kind = int(rng.integers(0, 3))
            bottle(wood, T(x, y, rng.uniform(-0.12, 0.15)) @ Ry(rng.uniform(0, 360)), kind,
                   BREWS[int(rng.integers(0, len(BREWS)))], seed)
            seed += 1
            x += rng.uniform(0.38, 0.52)
    return [mesh]


def dowsing() -> list[Mesh]:
    """The Dowsing Rod: a forked hazel rod with leather grips resting in a
    brass cradle on a turned oak post, a teal crystal in a brass cap
    hanging from its fork; on the stepped base a brass compass and a
    cluster of the crystals it found."""
    mesh = Mesh("Dowsing")
    wood = Builder(mesh, "wood", dict(DARK_OAK, seed=2), group="stand")
    wood.box(T(0, 0.08, 0), (0.86, 0.16, 0.86), bevel=0.04)
    wood.using(params=dict(DARK_OAK, seed=5), group="step").box(T(0, 0.21, 0), (0.62, 0.1, 0.62), bevel=0.03)
    wood.using(group="post").lathe(np.eye(4), [(0.14, 0.26), (0.16, 0.32), (0.1, 0.42), (0.085, 0.9),
                                               (0.12, 0.95), (0.085, 1.0), (0.075, 1.36), (0.12, 1.42),
                                               (0.12, 1.48), (0.0, 1.5)], seg=14)
    brass = Builder(mesh, "metal", dict(BRASS, seed=6, wear_width=0.015), group="brass")
    torus(brass.using(group="collar"), T(0, 0.95, 0), 0.12, 0.025, seg=16, rseg=5)
    for sz in (-1, 1):
        brass.using(group=f"cradle{sz}").tube(np.eye(4), [(0, 1.46, 0), (0, 1.6, sz * 0.1), (0, 1.74, sz * 0.13)],
                                              0.028, seg=6)
        sphere(brass.using(group=f"cradle_tip{sz}"), T(0, 1.75, sz * 0.13), 0.035, seg=6, rings=3)
    rod_b = Builder(mesh, "wood", dict(HAZEL, seed=4), group="rod")
    y = 1.68
    fx = -0.3
    rod_b.tube(np.eye(4), [(0.9, y + 0.02, 0), (0.3, y, 0), (fx, y, 0)], [0.04, 0.045, 0.05], seg=8)
    for sz in (-1, 1):
        rod_b.using(group=f"prong{sz}").tube(np.eye(4), [(fx, y, 0), (-0.62, y + 0.02, sz * 0.15),
                                                         (-0.95, y + 0.05, sz * 0.28)], [0.045, 0.04, 0.03], seg=8)
    grip = Builder(mesh, "cloth", dict(LEATHER, seed=6), group="grip", wear=0.3)
    for k, x in enumerate((0.56, 0.64, 0.72, 0.8)):
        torus(grip.using(group=f"wrap{k}"), T(x, y + 0.01 + 0.002 * k, 0) @ Rz(90), 0.046, 0.014, seg=12, rseg=4)
    Builder(mesh, "flat", {"color": "#4A3A2A", "ao": 0.0}, group="thread", wear=0.0).tube(
        np.eye(4), [(fx, y - 0.04, 0), (fx, y - 0.42, 0)], 0.012, seg=5, cap=False)
    brass.using(group="cap").lathe(T(fx, y - 0.46, 0), [(0.06, 0.0), (0.07, 0.03), (0.03, 0.07), (0.0, 0.08)],
                                   seg=8, cap_bottom=False)
    teal = {"color": "#27C6C0", "light": "#C8FFF8", "dark": "#0B5E66", "seed": 4, "ao": 0.2}
    crystals = Builder(mesh, "gem", teal, group="crystal", wear=0.0)
    gem(crystals, T(fx, y - 0.66, 0), 0.1, 0.22, seg=6)
    # the crystals it found, at its foot
    for k, (x, z, s, tx, tz) in enumerate(((-0.28, 0.22, 0.09, -14, 10), (-0.2, 0.3, 0.065, 8, 22),
                                           (-0.33, 0.12, 0.06, -26, -8))):
        gem(crystals.using(group=f"found{k}"), T(x, 0.27, z) @ Rz(tx) @ Rx(tz), s, s * 2.4, seg=6)
    # a brass compass on the step
    cm = T(0.18, 0.26, 0.17)
    brass.using(group="compass").lathe(cm, [(0.12, 0.0), (0.12, 0.04), (0.105, 0.05), (0.0, 0.04)], seg=16,
                                       cap_bottom=False)
    Builder(mesh, "paint", {"color": "#F2E6C8", "seed": 3}, group="compass_face", wear=0.0).disc(cm @ T(0, 0.042, 0),
                                                                                                0.098, 16)
    Builder(mesh, "flat", {"color": "#B83A2E", "ao": 0.0}, group="needle", wear=0.0).polygon(
        cm @ T(0, 0.046, 0), [(0.0, 0.0, -0.08), (0.016, 0.0, 0.0), (0.0, 0.0, 0.08), (-0.016, 0.0, 0.0)][::-1])
    return [mesh]


def still() -> list[Mesh]:
    """The Copper Still: a copper pot over a brick firebox, its swan neck
    running to a coil in an oak tub, a bottle filling under the spout."""
    mesh = Mesh("Still")
    br = Builder(mesh, "stone", dict(BRICK, seed=3), group="firebox")
    br.box(T(0, 0.35, 0), (1.3, 0.7, 1.3), bevel=0.05)
    Builder(mesh, "flat", {"color": "#22160F", "ao": 0.0}, group="mouth", wear=0.0).box(T(0, 0.3, 0.651),
                                                                                       (0.5, 0.36, 0.01), bevel=0.0)
    cu = Builder(mesh, "metal", dict(COPPER, seed=2, wear_width=0.02), group="pot")
    cu.lathe(np.eye(4), [(0.0, 0.7), (0.5, 0.72), (0.62, 0.95), (0.6, 1.3), (0.42, 1.55), (0.2, 1.72),
                         (0.13, 1.9), (0.12, 2.2), (0.0, 2.21)], seg=24)
    torus(cu.using(group="band"), T(0, 1.15, 0), 0.62, 0.04, seg=28, rseg=6)
    neck = [(0, 2.15, 0), (0.25, 2.4, 0), (0.6, 2.42, 0), (0.95, 2.25, 0), (1.25, 1.95, 0), (1.4, 1.75, 0)]
    cu.using(group="neck").tube(np.eye(4), neck, [0.1, 0.08, 0.07, 0.06, 0.055, 0.05], seg=10)
    tub = Builder(mesh, "wood", dict(OAK, seed=5), group="tub")
    tub.lathe(T(1.45, 0, 0), [(0.48, 0.0), (0.52, 0.6), (0.5, 1.3), (0.0, 1.31)], seg=18, sharp=(3,))
    for y in (0.25, 1.05):
        torus(Builder(mesh, "iron", dict(IRON, seed=int(y * 10)), group=f"hoop{y}"), T(1.45, y, 0), 0.52, 0.03,
              seg=24, rseg=5)
    cu.using(group="spout").tube(np.eye(4), [(1.45, 0.35, 0.5), (1.45, 0.35, 0.75), (1.45, 0.26, 0.82)], 0.04, seg=8)
    bottle(Builder(mesh, "liquid", {}, group="jug"), T(1.45, 0.0, 0.9), 0, "#E0B23A", 41)
    fire, fb = glow_mesh("StillFire", "#FF8A2A")
    fb.box(T(0, 0.27, 0.645), (0.44, 0.3, 0.01), bevel=0.0)
    return [mesh, fire]


def statue() -> list[Mesh]:
    """The Smith's Statue: a stone smith on a moulded plinth, a gold plaque
    with a hammer on its front. Broad-chested in a leather apron belted over
    his shirt, sleeves rolled, a cap on his head and a full beard; his left
    fist on his hip, his right raising a hammer high."""
    mesh = Mesh("Statue")
    st = Builder(mesh, "stone", dict(STONE, seed=4), group="plinth")
    st.box(T(0, 0.78, 0), (1.62, 1.16, 1.62), bevel=0.05)
    st.using(group="base").box(T(0, 0.1, 0), (1.95, 0.2, 1.95), bevel=0.05)
    st.using(group="base2").box(T(0, 0.26, 0), (1.78, 0.12, 1.78), bevel=0.04)
    st.using(group="cornice").box(T(0, 1.5, 0), (1.95, 0.14, 1.95), bevel=0.05)
    st.using(group="cornice2").box(T(0, 1.39, 0), (1.76, 0.08, 1.76), bevel=0.03)
    # a raised frame round the plaque, the plaque, a hammer on it
    for k, (x, y, sw, sh) in enumerate(((0, 1.1, 1.12, 0.07), (0, 0.5, 1.12, 0.07), (-0.53, 0.8, 0.07, 0.67),
                                        (0.53, 0.8, 0.07, 0.67))):
        st.using(group=f"frame{k}").box(T(x, y, 0.82), (sw, sh, 0.06), bevel=0.02)
    gold = Builder(mesh, "metal", dict(GOLD, seed=2, wear_width=0.02), group="plaque")
    gold.box(T(0, 0.8, 0.82), (0.86, 0.44, 0.04), bevel=0.02)
    emblem = gold.using(params={"color": "#A86A16", "light": "#E8B65A", "dark": "#6A3A08", "seed": 5,
                                "wear_width": 0.01}, group="emblem")
    emblem.box(T(0.04, 0.78, 0.85) @ Rz(-30), (0.05, 0.32, 0.025), bevel=0.008)
    emblem.using(group="emblem_head").box(T(-0.04, 0.92, 0.85) @ Rz(-30), (0.2, 0.09, 0.03), bevel=0.01)

    fig = Builder(mesh, "stone", dict(PALE_STONE, seed=6, wear_width=0.03), group="figure")
    y0 = 1.57
    flat_z = np.diag([1.0, 1.0, 0.8, 1.0])
    # boots and legs, set apart
    for sx in (-1, 1):
        x = sx * 0.26
        fig.using(group=f"boot{sx}").box(T(x, y0 + 0.11, 0.05), (0.3, 0.22, 0.46), bevel=0.07)
        fig.using(group=f"toe{sx}").lathe(T(x, y0, 0.28), [(0.15, 0.0), (0.15, 0.08), (0.11, 0.17), (0.0, 0.2)],
                                          seg=12, arc=(-90.0, 90.0), cap_bottom=False)
        torus(fig.using(group=f"cuff{sx}"), T(x, y0 + 0.26, 0.02), 0.17, 0.04, seg=16, rseg=5)
        fig.using(group=f"leg{sx}").tube(np.eye(4), [(x, y0 + 0.22, 0.02), (x * 0.95, y0 + 0.65, 0.02),
                                                     (x * 0.85, y0 + 1.08, 0.0)], [0.16, 0.18, 0.21], seg=12)
    # hips, chest, belt
    fig.using(group="hips").lathe(flat_z, [(0.34, y0 + 0.95), (0.44, y0 + 1.05), (0.47, y0 + 1.3)], seg=18,
                                  cap_top=False)
    torso = [(0.47, y0 + 1.28), (0.52, y0 + 1.6), (0.62, y0 + 2.02), (0.64, y0 + 2.22), (0.55, y0 + 2.45),
             (0.28, y0 + 2.6), (0.0, y0 + 2.63)]
    fig.using(group="torso").lathe(flat_z, torso, seg=20)
    torus(fig.using(group="belt"), flat_z @ T(0, y0 + 1.3, 0), 0.485, 0.05, seg=24, rseg=6)
    fig.using(group="buckle").box(T(0, y0 + 1.3, 0.44), (0.18, 0.15, 0.06), bevel=0.02)
    # the apron: a bib over the chest, a skirt hanging over the legs, straps over the shoulders
    fig.using(group="bib").prism(T(0, y0 + 1.36, 0.385) @ Rx(8), [(-0.3, 0.0), (0.3, 0.0), (0.26, 0.82),
                                                                  (-0.26, 0.82)], 0.05, bevel=0.015)
    fig.using(group="skirt").prism(T(0, y0 + 1.28, 0.39) @ Rx(6), [(-0.44, -0.86), (0.44, -0.86), (0.38, 0.0),
                                                                  (-0.38, 0.0)], 0.05, bevel=0.015)
    for sx in (-1, 1):
        fig.using(group=f"strap{sx}").tube(np.eye(4), [(sx * 0.24, y0 + 2.14, 0.47), (sx * 0.3, y0 + 2.42, 0.41),
                                                       (sx * 0.3, y0 + 2.6, 0.02)], 0.035, seg=6)
    # neck, head, cap, face, beard
    fig.using(group="neck").tube(np.eye(4), [(0, y0 + 2.55, 0), (0, y0 + 2.72, 0.02)], 0.17, seg=12)
    hy = y0 + 2.94
    sphere(fig.using(group="head"), T(0, hy, 0.02) @ np.diag([1.0, 1.08, 1.0, 1.0]), 0.29, seg=18, rings=9)
    fig.using(group="cap").lathe(T(0, hy + 0.06, -0.01) @ Rx(-10), [(0.31, 0.0), (0.31, 0.07), (0.27, 0.16),
                                                                    (0.15, 0.24), (0.0, 0.26)], seg=18)
    fig.using(group="nose").lathe(T(0, hy - 0.02, 0.28) @ Rx(80), [(0.055, 0.0), (0.05, 0.06), (0.0, 0.1)], seg=8)
    for sx in (-1, 1):
        fig.using(group=f"brow{sx}").box(T(sx * 0.09, hy + 0.065, 0.28) @ Ry(sx * 14) @ Rz(-sx * 12) @ Rx(-12),
                                         (0.14, 0.055, 0.08), bevel=0.022)
    for sx in (-1, 1):
        sphere(fig.using(group=f"ear{sx}"), T(sx * 0.29, hy - 0.01, 0.0) @ np.diag([0.5, 1.0, 0.8, 1.0]), 0.08,
               seg=8, rings=4)
    fig.using(group="moustache").tube(np.eye(4), [(-0.17, hy - 0.13, 0.2), (-0.07, hy - 0.08, 0.28),
                                                  (0.07, hy - 0.08, 0.28), (0.17, hy - 0.13, 0.2)],
                                      [0.03, 0.05, 0.05, 0.03], seg=8)
    fig.using(group="beard").lathe(T(0, hy - 0.06, 0.1) @ Rx(165) @ np.diag([1.0, 1.0, 0.75, 1.0]),
                                   [(0.0, -0.02), (0.27, 0.04), (0.27, 0.2), (0.2, 0.36), (0.09, 0.48),
                                    (0.0, 0.52)], seg=14)
    # shoulders and arms: sleeves rolled to the elbow
    for sx in (-1, 1):
        sphere(fig.using(group=f"shoulder{sx}"), T(sx * 0.6, y0 + 2.3, 0), 0.22, seg=12, rings=6)

    def arm(tag: str, shoulder, elbow, wrist) -> None:
        s, e, w = (np.array(v, float) for v in (shoulder, elbow, wrist))
        fig.using(group=f"{tag}upper").tube(np.eye(4), [s, e], [0.17, 0.15], seg=12)
        d = (e - s) / np.linalg.norm(e - s)
        torus(fig.using(group=f"{tag}roll"), _along(s + (e - s) * 0.72, d), 0.165, 0.05, seg=16, rseg=6)
        sphere(fig.using(group=f"{tag}elbow"), T(*e), 0.14, seg=10, rings=5)
        fig.using(group=f"{tag}fore").tube(np.eye(4), [e, w], [0.14, 0.11], seg=12)

    arm("l", (-0.64, y0 + 2.26, 0.0), (-0.94, y0 + 1.8, -0.06), (-0.58, y0 + 1.46, 0.14))
    sphere(fig.using(group="lfist"), T(-0.52, y0 + 1.42, 0.17), 0.13, seg=10, rings=5)
    arm("r", (0.64, y0 + 2.26, 0.0), (0.98, y0 + 2.74, 0.06), (0.86, y0 + 3.28, 0.1))
    sphere(fig.using(group="rfist"), T(0.86, y0 + 3.36, 0.1), 0.135, seg=10, rings=5)
    fig.using(group="rknuckles").box(T(0.8, y0 + 3.36, 0.18), (0.14, 0.2, 0.1), bevel=0.04)
    # the hammer, raised high
    fig.using(group="handle").tube(np.eye(4), [(0.86, y0 + 3.02, 0.1), (0.86, y0 + 4.06, 0.1)], [0.065, 0.06],
                                   seg=10)
    fig.using(group="hammer").box(T(0.86, y0 + 4.16, 0.1), (0.62, 0.34, 0.34), bevel=0.06)
    for sx in (-1, 1):
        fig.using(group=f"hammer_face{sx}").lathe(T(0.86 + sx * 0.31, y0 + 4.16, 0.1) @ Rz(-90 * sx),
                                                  [(0.17, 0.0), (0.17, 0.05), (0.13, 0.09), (0.0, 0.09)], seg=12,
                                                  cap_bottom=False)
    return [mesh]


# ================================================================ stage 5


def scales() -> list[Mesh]:
    """Haggler's Scales: a brass balance on a little oak table, one pan
    weighed down with gold coins."""
    mesh = Mesh("Scales")
    wood = Builder(mesh, "wood", dict(OAK, seed=3), group="table")
    wood.box(T(0, 1.02, 0), (1.5, 0.1, 0.95), bevel=0.03)
    for sx in (-1, 1):
        for sz in (-1, 1):
            wood.using(params=dict(OAK, seed=5 + sx + 2 * sz), group=f"leg{sx}{sz}").box(
                T(sx * 0.62, 0.49, sz * 0.38), (0.1, 0.98, 0.1), bevel=0.02)
    wood.using(group="stretcher").box(T(0, 0.3, 0), (1.24, 0.06, 0.06), bevel=0.01)
    br = Builder(mesh, "metal", dict(BRASS, seed=4, wear_width=0.02), group="scale")
    br.lathe(T(0, 1.07, 0), [(0.3, 0.0), (0.28, 0.06), (0.12, 0.1), (0.06, 0.2), (0.0, 0.21)], seg=16)
    br.using(group="pillar").tube(np.eye(4), [(0, 1.25, 0), (0, 2.15, 0)], 0.04, seg=8)
    tilt = math.radians(8)
    half = 0.72
    ends = [(-half * math.cos(tilt), 2.2 - half * math.sin(tilt)), (half * math.cos(tilt), 2.2 + half * math.sin(tilt))]
    br.using(group="beam").tube(np.eye(4), [(ends[0][0], ends[0][1], 0), (0, 2.2, 0), (ends[1][0], ends[1][1], 0)],
                                [0.025, 0.04, 0.025], seg=8)
    sphere(br.using(group="pivot"), T(0, 2.22, 0), 0.07, seg=10, rings=5)
    br.using(group="pointer").tube(np.eye(4), [(0, 2.22, 0), (0.04, 2.5, 0)], 0.015, seg=5)
    for k, (x, y) in enumerate(ends):
        pan_y = y - 0.62
        for a in (0, 120, 240):
            ar = math.radians(a)
            br.using(group=f"chain{k}{a}").tube(np.eye(4), [(x, y, 0), (x + 0.2 * math.sin(ar), pan_y + 0.04,
                                                                        0.2 * math.cos(ar))], 0.008, seg=4, cap=False)
        br.using(group=f"pan{k}").lathe(T(x, pan_y, 0), [(0.0, 0.0), (0.16, 0.0), (0.24, 0.06), (0.25, 0.09),
                                                         (0.22, 0.06), (0.0, 0.04)], seg=16, cap_top=False)
    coin = Builder(mesh, "metal", dict(GOLD, seed=8, wear_width=0.01), group="coins")
    rng = np.random.default_rng(3)
    x, y = ends[0]
    for k in range(6):
        cylinder(coin.using(group=f"coin{k}"), T(x + rng.uniform(-0.06, 0.06), y - 0.58 + 0.03 * k,
                                                 rng.uniform(-0.06, 0.06)) @ Rx(rng.uniform(-6, 6)), 0.08, 0.025,
                 seg=12)
    for k in range(4):
        cylinder(coin.using(group=f"table_coin{k}"), T(0.35 + 0.1 * k, 1.07, 0.25 - 0.05 * k), 0.08, 0.025, seg=12)
    return [mesh]


def night_lantern() -> list[Mesh]:
    """The Night Lantern: a tall wrought-iron lamp post with a four-paned
    lantern burning a cold blue-white."""
    mesh = Mesh("Lantern")
    iron = Builder(mesh, "iron", dict(DARK_IRON, seed=3), group="post")
    iron.lathe(np.eye(4), [(0.5, 0.0), (0.52, 0.12), (0.36, 0.22), (0.2, 0.4), (0.12, 0.6), (0.0, 0.62)], seg=16)
    iron.using(group="pole").tube(np.eye(4), [(0, 0.5, 0), (0, 4.6, 0)], [0.09, 0.07], seg=10)
    torus(iron.using(group="collar"), T(0, 2.2, 0), 0.1, 0.035, seg=14, rseg=5)
    y0 = 4.6
    iron.using(group="base").box(T(0, y0 + 0.04, 0), (0.62, 0.08, 0.62), bevel=0.02)
    for sx in (-1, 1):
        for sz in (-1, 1):
            iron.using(group=f"corner{sx}{sz}").box(T(sx * 0.27, y0 + 0.44, sz * 0.27), (0.06, 0.8, 0.06), bevel=0.0)
    iron.using(group="roof").lathe(T(0, y0 + 0.84, 0) @ Ry(45), [(0.48, 0.0), (0.4, 0.08), (0.06, 0.4), (0.0, 0.42)],
                                   seg=4, sharp=(1,))
    sphere(iron.using(group="finial"), T(0, y0 + 1.32, 0), 0.06, seg=8, rings=4)
    torus(iron.using(group="hook"), T(0, y0 + 1.46, 0) @ Rx(90), 0.08, 0.02, seg=12, rseg=4)
    lamp, lb = glow_mesh("LanternGlow", "#CFE3FF")
    lb.box(T(0, y0 + 0.44, 0), (0.48, 0.74, 0.48), bevel=0.02)
    light("Lantern", (0, y0 + 0.45, 0), "#BFD6FF", 1.8, 18)
    return [mesh, lamp]


def forge_heart() -> list[Mesh]:
    """The Volcanic Forge Heart: a crystal of living magma in an iron cage
    on a basalt pedestal."""
    mesh = Mesh("ForgeHeart")
    st = Builder(mesh, "stone", dict(DARK_STONE, seed=3), group="pedestal")
    st.lathe(np.eye(4) @ Ry(30), [(0.7, 0.0), (0.72, 0.2), (0.55, 0.3), (0.45, 0.9), (0.6, 1.05), (0.62, 1.2),
                                  (0.0, 1.21)], seg=6, sharp=(1, 2, 3, 4, 5))
    iron = Builder(mesh, "iron", dict(DARK_IRON, seed=4), group="cage")
    torus(iron.using(group="ring0"), T(0, 1.24, 0), 0.46, 0.05, seg=24, rseg=6)
    torus(iron.using(group="ring1"), T(0, 2.5, 0), 0.2, 0.05, seg=18, rseg=6)
    for k in range(6):
        a = math.radians(60 * k)
        c, s = math.sin(a), math.cos(a)
        iron.using(group=f"bar{k}").tube(np.eye(4), [(0.46 * c, 1.24, 0.46 * s), (0.56 * c, 1.8, 0.56 * s),
                                                     (0.2 * c, 2.5, 0.2 * s)], 0.035, seg=6)
    sphere(iron.using(group="knob"), T(0, 2.6, 0), 0.08, seg=8, rings=4)
    heart, hb = glow_mesh("ForgeHeartGlow", "#FF5A1F")
    gem(hb, T(0, 1.55, 0), 0.3, 0.85, seg=6)
    for k in range(3):
        a = math.radians(120 * k + 20)
        gem(hb, T(0.22 * math.sin(a), 1.3, 0.22 * math.cos(a)) @ Rz(25 * math.cos(a)) @ Rx(25 * math.sin(a)),
            0.12, 0.36, seg=5)
    light("ForgeHeart", (0, 1.9, 0), "#FF6A2A", 2.0, 14)
    return [mesh, heart]


def horseshoe() -> list[Mesh]:
    """The Lucky Horseshoe: a gold horseshoe nailed, points up, to an oak
    shield hung on the gate's beam (its back on the beam: z = 0): a flat
    shoe with heel calks and six nails, the shield bolted at its corners
    under an iron cap with a ring."""
    mesh = Mesh("Horseshoe")
    shield = [(-0.75, 0.6), (0.75, 0.6), (0.75, -0.25), (0.45, -0.7), (0.0, -0.9), (-0.45, -0.7), (-0.75, -0.25)]
    Builder(mesh, "wood", dict(OAK, seed=6), group="shield").prism(np.eye(4), shield, 0.12, bevel=0.03)
    iron = Builder(mesh, "iron", dict(IRON, seed=5), group="cap")
    iron.box(T(0, 0.57, 0.07), (1.58, 0.1, 0.16), bevel=0.02)
    torus(iron.using(group="ring"), T(0, 0.72, 0.07) @ Rx(90), 0.08, 0.02, seg=12, rseg=4)
    for k, (x, y) in enumerate(((-0.62, 0.38), (0.62, 0.38), (-0.5, -0.5), (0.5, -0.5))):
        iron.using(group=f"bolt{k}").lathe(T(x, y, 0.12) @ Rx(90), [(0.05, 0.0), (0.045, 0.025), (0.0, 0.035)],
                                           seg=8, cap_bottom=False)
    cy, ro, ri = -0.05, 0.42, 0.27
    ts = np.radians(np.linspace(-25, 205, 24))
    shoe = [(ro * math.cos(t), cy - ro * math.sin(t)) for t in ts] + \
           [(ri * math.cos(t), cy - ri * math.sin(t)) for t in ts[::-1]]
    gold = Builder(mesh, "metal", dict(GOLD, seed=4, wear_width=0.02), group="shoe")
    gold.prism(T(0, 0, 0.12), shoe, 0.07, bevel=0.012)
    rm = (ro + ri) / 2
    for k, t in enumerate((-25, 205)):
        tr = math.radians(t)
        gold.using(group=f"calk{k}").box(T(rm * math.cos(tr), cy - rm * math.sin(tr) - 0.02, 0.2) @ Rz(90 - t),
                                         (0.08, 0.17, 0.05), bevel=0.012)
    nails = iron.using(group="nails", params=dict(DARK_IRON, seed=6))
    for k, t in enumerate((10, 42, 72, 108, 138, 170)):
        tr = math.radians(t)
        nails.using(group=f"nail{k}").lathe(T(rm * math.cos(tr), cy - rm * math.sin(tr), 0.185) @ Rx(90),
                                            [(0.032, 0.0), (0.028, 0.02), (0.0, 0.028)], seg=6, cap_bottom=False)
    return [mesh]


# ================================================================ stage 6


def bellows() -> list[Mesh]:
    """The Great Bellows: two thick oak boards hinged at the nose, the top
    one lifted, a pleated leather bag between them, brass studs round the
    top board and a brass sunburst on it, an iron nozzle with a brass
    collar; on a braced trestle, its knobbed handles toward the back."""
    mesh = Mesh("Bellows")
    L = 2.4
    outline = []
    for a in np.linspace(math.radians(70), math.radians(290), 13):
        outline.append((-0.55 + 0.62 * math.cos(a), 0.62 * math.sin(a)))
    outline += [(L - 0.9, -0.16), (L - 0.9, 0.16)]
    outline = np.array(outline)[::-1]
    base_y, nose_y, open_h, th = 0.95, 0.12, 0.8, 0.11
    wood = Builder(mesh, "wood", dict(DARK_OAK, seed=2), group="lower")
    nose = L - 0.9

    def board_m(top: bool) -> np.ndarray:
        if not top:
            return T(0, base_y, 0) @ Rx(-90)
        lift = math.degrees(math.atan2(open_h - nose_y, nose + 1.17))
        return T(nose, base_y + nose_y, 0) @ Rz(-lift) @ T(-nose, 0, 0) @ Rx(-90)

    lo, hi = board_m(False), board_m(True)
    wood.prism(lo @ T(0, 0, -th), outline, th, bevel=0.025)
    wood.using(params=dict(DARK_OAK, seed=3), group="upper").prism(hi, outline, th, bevel=0.025)
    per = np.concatenate([outline, outline[:1]])
    folds = 3

    def leather(u, v):
        k = u * (len(per) - 1)
        i = int(min(math.floor(k), len(per) - 2))
        t = k - i
        x, y = per[i] * (1 - t) + per[i + 1] * t
        p0 = lo @ np.array([x, y, 0.0, 1.0])
        p1 = hi @ np.array([x, y, 0.0, 1.0])
        q = p0[:3] * (1 - v) + p1[:3] * v
        reach = max(0.0, (nose - x) / (L + 0.2))
        bulge = (0.03 + 0.09 * abs(math.sin(math.pi * folds * v))) * math.sin(math.pi * v) ** 0.5 * reach
        d = np.array([x + 0.4, 0.0, -y])
        n = d / max(np.linalg.norm(d), 1e-6)
        return tuple(q + n * bulge)

    Builder(mesh, "cloth", dict(LEATHER, seed=4), group="leather", wear=0.3).grid(np.eye(4), leather, 44, 18,
                                                                                    closed_u=True, flip=True)
    brass = Builder(mesh, "metal", dict(BRASS, seed=7, wear_width=0.015), group="studs")
    for k in range(0, len(outline), 1):
        x, y = outline[k]
        if x > nose - 0.3:
            continue
        q = hi @ np.array([-0.55 + (x + 0.55) * 0.88, y * 0.88, th, 1.0])
        sphere(brass.using(group=f"stud{k}"), T(*q[:3]), 0.035, seg=6, rings=3)
    # a sunburst on the top board
    sun = []
    for k in range(16):
        a = 2 * math.pi * k / 16
        r = 0.3 if k % 2 == 0 else 0.16
        sun.append((-0.55 + r * math.cos(a), r * math.sin(a)))
    brass.using(group="sunburst").prism(hi @ T(0, 0, th), sun, 0.025, bevel=0.008)
    sphere(brass.using(group="sun_boss"), hi @ T(-0.55, 0, th + 0.02), 0.07, seg=10, rings=5)
    # the hinge at the nose, the nozzle and its collar
    iron = Builder(mesh, "iron", dict(IRON, seed=5), group="nozzle")
    iron.using(group="hinge").tube(np.eye(4), [(nose - 0.05, base_y + nose_y * 0.5, -0.22),
                                               (nose - 0.05, base_y + nose_y * 0.5, 0.22)], 0.055, seg=10)
    for sz in (-1, 1):
        iron.using(group=f"hinge_strap{sz}").box(T(nose - 0.2, base_y + nose_y * 0.5, sz * 0.17),
                                                 (0.34, nose_y + 2 * th + 0.02, 0.06), bevel=0.012)
    iron.lathe(T(nose, base_y + 0.06, 0) @ Rz(-90), [(0.17, 0.0), (0.13, 0.5), (0.08, 0.9), (0.065, 1.05)],
               seg=12, cap_bottom=False)
    torus(brass.using(group="collar"), T(nose + 0.08, base_y + 0.06, 0) @ Rz(90), 0.165, 0.035, seg=18, rseg=5)
    torus(brass.using(group="tip"), T(nose + 1.0, base_y + 0.06, 0) @ Rz(90), 0.07, 0.022, seg=12, rseg=4)
    # handles out the back, knobs on their ends
    for hy, m in ((-0.06, lo), (0.12, hi)):
        p = m @ np.array([-1.15, 0.0, hy, 1.0])
        a, b = (p[0] + 0.05, p[1], 0.0), (p[0] - 0.6, p[1] + 0.06 + hy, 0.0)
        Builder(mesh, "wood", dict(HAZEL, seed=6), group=f"handle{hy}").tube(np.eye(4), [a, b], [0.065, 0.055],
                                                                             seg=10)
        sphere(Builder(mesh, "wood", dict(HAZEL, seed=7), group=f"knob{hy}"), T(*b), 0.09, seg=10, rings=5)
    # the trestle
    tr = Builder(mesh, "wood", dict(OAK, seed=8), group="trestle")
    for x in (-0.6, 0.9):
        for sz in (-1, 1):
            tr.using(params=dict(OAK, seed=9 + int(x * 10) + sz), group=f"tleg{x}{sz}").box(
                T(x, base_y / 2 - 0.08, sz * 0.32) @ Rx(-12 * sz), (0.14, base_y, 0.14), bevel=0.025)
        tr.using(params=dict(OAK, seed=12), group=f"tbar{x}").box(T(x, base_y - 0.18, 0), (0.18, 0.14, 0.92),
                                                                  bevel=0.025)
    for sz in (-1, 1):
        tr.using(params=dict(OAK, seed=15 + sz), group=f"rail{sz}").box(T(0.15, 0.32, sz * 0.38), (1.66, 0.1, 0.08),
                                                                        bevel=0.02)
    return [mesh]


WHEEL_COLOURS = ["#C9443A", "#EFE3C6", "#2C8E8E", "#E6A72E", "#C9443A", "#EFE3C6", "#2C8E8E", "#E6A72E"]


def wheel_stand() -> list[Mesh]:
    """The Fortune Wheel: a painted wheel of eight slices on an oak post,
    gold pegs round its rim, a brass pointer at its top."""
    mesh = Mesh("WheelStand")
    wood = Builder(mesh, "wood", dict(OAK, seed=2), group="stand")
    wood.box(T(0, 0.1, 0), (1.5, 0.2, 0.9), bevel=0.04)
    wood.using(params=dict(OAK, seed=3), group="post").box(T(0, 1.3, -0.18), (0.22, 2.4, 0.22), bevel=0.04)
    for sx in (-1, 1):
        wood.using(params=dict(OAK, seed=4 + sx), group=f"brace{sx}").box(
            T(sx * 0.32, 0.5, -0.18) @ Rz(-35 * sx), (0.12, 0.8, 0.12), bevel=0.02)
    c = (0, 2.3, 0.0)
    R = 1.1
    for k in range(8):
        a0, a1 = math.radians(45 * k), math.radians(45 * (k + 1))
        poly = [(0.0, 0.0)] + [(R * math.sin(a), R * math.cos(a)) for a in np.linspace(a0, a1, 5)]
        Builder(mesh, "paint", {"color": WHEEL_COLOURS[k], "under": "#C08A55", "seed": k}, group=f"slice{k}").prism(
            T(*c) @ T(0, 0, -0.05), poly, 0.1, bevel=0.0)
    gold = Builder(mesh, "metal", dict(GOLD, seed=3, wear_width=0.02), group="rim")
    torus(gold, T(*c) @ Rx(90), R + 0.04, 0.07, seg=40, rseg=8)
    for k in range(8):
        a = math.radians(45 * k)
        gold.using(group=f"spoke{k}").tube(np.eye(4), [(0, c[1], 0.07), (R * math.sin(a), c[1] + R * math.cos(a), 0.07)],
                                           0.025, seg=5)
        gold.using(group=f"peg{k}").tube(np.eye(4), [((R + 0.08) * math.sin(a), c[1] + (R + 0.08) * math.cos(a), 0.0),
                                                     ((R + 0.08) * math.sin(a), c[1] + (R + 0.08) * math.cos(a), 0.16)],
                                         0.035, seg=6)
    gold.using(group="hub").lathe(T(*c) @ Rx(90), [(0.2, -0.12), (0.22, 0.1), (0.14, 0.2), (0.0, 0.22)], seg=14)
    Builder(mesh, "metal", dict(BRASS, seed=5), group="pointer").prism(
        T(0, c[1] + R + 0.02, 0.1), [(-0.13, 0.3), (0.13, 0.3), (0.0, -0.08)], 0.06, bevel=0.01)
    return [mesh]


def obelisk() -> list[Mesh]:
    """The Frost Obelisk: a tall four-sided spire of blue ice on a stone
    base, frost crystals round its foot, its tip burning cold."""
    mesh = Mesh("Obelisk")
    st = Builder(mesh, "stone", dict(PALE_STONE, seed=5), group="base")
    st.box(T(0, 0.15, 0), (1.9, 0.3, 1.9), bevel=0.06)
    st.using(group="base2").box(T(0, 0.45, 0), (1.4, 0.3, 1.4), bevel=0.06)
    ice = Builder(mesh, "gem", {"color": "#9ED3F2", "light": "#F2FBFF", "dark": "#3F7FB2", "seed": 6, "ao": 0.25},
                  group="spire", wear=0.0)
    ice.lathe(T(0, 0.6, 0) @ Ry(45), [(0.58, 0.0), (0.4, 3.9), (0.0, 4.5)], seg=4, cap_bottom=False, sharp=(1,))
    rng = np.random.default_rng(9)
    for k in range(7):
        a = 2 * math.pi * k / 7 + rng.uniform(-0.2, 0.2)
        r = rng.uniform(0.55, 0.85)
        gem(ice.using(group=f"shard{k}"), T(r * math.sin(a), 0.6, r * math.cos(a)) @ Ry(math.degrees(a)) @
            Rx(rng.uniform(15, 35)), rng.uniform(0.09, 0.15), rng.uniform(0.35, 0.7), seg=5)
    tip, tb = glow_mesh("ObeliskGlow", "#A8ECFF")
    tb.lathe(T(0, 0.6 + 3.95, 0) @ Ry(45), [(0.38, 0.0), (0.0, 0.62)], seg=4, cap_bottom=True)
    for k in range(4):
        a = math.radians(90 * k)
        tb.box(T(0.47 * math.sin(a), 1.6, 0.47 * math.cos(a)) @ Ry(90 * k), (0.12, 0.7, 0.02), bevel=0.0)
    light("Obelisk", (0, 4.6, 0), "#9FE7FF", 1.6, 16)
    return [mesh, tip]


# ================================================================ stage 7


def crucible() -> list[Mesh]:
    """The Twin Crucible: two clay crucibles of molten metal on an iron
    grate over glowing coals, a pair of tongs hung on it."""
    mesh = Mesh("Crucible")
    iron = Builder(mesh, "iron", dict(DARK_IRON, seed=3), group="frame")
    W, D, top = 1.9, 0.9, 0.85
    iron.box(T(0, 0.08, 0), (W, 0.16, D), bevel=0.03)
    for sx in (-1, 1):
        for sz in (-1, 1):
            iron.using(group=f"leg{sx}{sz}").box(T(sx * (W / 2 - 0.06), top / 2, sz * (D / 2 - 0.06)),
                                                 (0.1, top, 0.1), bevel=0.02)
    for k in range(7):
        x = -W / 2 + 0.15 + k * (W - 0.3) / 6
        iron.using(group=f"grate{k}").box(T(x, top, 0), (0.05, 0.05, D), bevel=0.0)
    for sz in (-1, 1):
        iron.using(group=f"rail{sz}").box(T(0, top, sz * (D / 2 - 0.04)), (W, 0.08, 0.08), bevel=0.01)
    clay = Builder(mesh, "paint", dict(CLAY, seed=2, under="#C8A27F"), group="pots")
    for k, sx in enumerate((-1, 1)):
        clay.using(group=f"pot{k}").lathe(T(sx * 0.45, top + 0.03, 0),
                                          [(0.0, 0.0), (0.22, 0.0), (0.34, 0.3), (0.36, 0.62), (0.3, 0.66),
                                           (0.28, 0.6), (0.0, 0.55)], seg=16, sharp=(4,))
    tongs = Builder(mesh, "iron", dict(IRON, seed=6), group="tongs")
    for dz in (-0.04, 0.04):
        tongs.using(group=f"tong{dz}").tube(np.eye(4), [(W / 2 + 0.06, 1.1, dz), (W / 2 + 0.1, 0.5, dz * 3),
                                                        (W / 2 + 0.08, 0.15, dz * 1.5)], 0.025, seg=5)
    melt, mb = glow_mesh("CrucibleGlow", "#FFB43A")
    for sx in (-1, 1):
        mb.lathe(T(sx * 0.45, top + 0.03, 0), [(0.0, 0.56), (0.29, 0.56), (0.0, 0.58)], seg=16, cap_bottom=False)
    coal, cb = glow_mesh("CrucibleCoals", "#FF6A22")
    coals(cb, 0.75, 14, 0.2, 5, 0.15)
    light("Crucible", (0, 1.6, 0), "#FFAA44", 1.5, 12)
    return [mesh, melt, coal]


def lens() -> list[Mesh]:
    """The Socket Lens: a great brass-ringed lens on a tripod, tilted to
    look down at a hammer socket on a little stand in front of it."""
    mesh, glass = Mesh("Lens"), Mesh("LensGlass", transparency=GLASS)
    br = Builder(mesh, "metal", dict(BRASS, seed=3, wear_width=0.02), group="tripod")
    hub = np.array([0.0, 1.7, 0.0])
    for k in range(3):
        a = math.radians(120 * k + 60)
        br.using(group=f"leg{k}").tube(np.eye(4), [tuple(hub), (0.75 * math.sin(a), 0.0, 0.75 * math.cos(a))],
                                       0.04, seg=6)
    sphere(br.using(group="hub"), T(*hub), 0.09, seg=10, rings=5)
    br.using(group="rod").tube(np.eye(4), [tuple(hub), (0, 2.2, 0)], 0.04, seg=8)
    ring_m = T(0, 2.75, 0.05) @ Rx(70)
    torus(br.using(group="ring"), ring_m, 0.62, 0.07, seg=36, rseg=8)
    br.using(group="yoke").tube(np.eye(4), [(0, 2.2, 0), (0, 2.2, 0.05)], 0.05, seg=6)
    Builder(glass, "glass", {"color": "#DFF3FF", "ao": 0.0}, group="glass", wear=0.0).lathe(
        ring_m, [(0.0, -0.06), (0.4, -0.04), (0.6, 0.0), (0.4, 0.04), (0.0, 0.06)], seg=28, cap_bottom=False,
        cap_top=False)
    wood = Builder(mesh, "wood", dict(DARK_OAK, seed=4), group="stand")
    wood.lathe(T(0, 0, 1.05), [(0.3, 0.0), (0.32, 0.1), (0.14, 0.2), (0.1, 0.9), (0.24, 1.0), (0.0, 1.01)], seg=12)
    g = Builder(mesh, "gem", {"color": "#E0405A", "light": "#FFC4CC", "dark": "#6E1424", "seed": 2, "ao": 0.2},
                group="socket_gem", wear=0.0)
    Builder(mesh, "metal", dict(GOLD, seed=5), group="socket").lathe(
        T(0, 1.01, 1.05), [(0.18, 0.0), (0.2, 0.1), (0.15, 0.16), (0.0, 0.12)], seg=12)
    gem(g, T(0, 1.18, 1.05), 0.1, 0.18, seg=6)
    return [mesh, glass]


def sundial() -> list[Mesh]:
    """The Canyon Sundial: a sandstone pedestal with a brass dial, its
    hour marks and its tall gnomon."""
    mesh = Mesh("Sundial")
    st = Builder(mesh, "stone", dict(SANDSTONE, seed=4), group="pedestal")
    st.lathe(np.eye(4) @ Ry(22.5), [(0.75, 0.0), (0.78, 0.2), (0.6, 0.3), (0.42, 0.5), (0.36, 0.9), (0.42, 1.1),
                                    (0.66, 1.25), (0.7, 1.4), (0.0, 1.41)], seg=8, sharp=(1, 2, 7))
    br = Builder(mesh, "metal", dict(BRASS, seed=3, wear_width=0.02), group="dial")
    br.lathe(T(0, 1.41, 0), [(0.62, 0.0), (0.64, 0.04), (0.6, 0.07), (0.0, 0.07)], seg=32, sharp=(1,))
    dark = Builder(mesh, "flat", {"color": "#5A3A1A", "ao": 0.0}, group="marks", wear=0.0)
    for k in range(12):
        a = math.radians(30 * k)
        dark.box(T(0.5 * math.sin(a), 1.485, 0.5 * math.cos(a)) @ Ry(30 * k), (0.03, 0.01, 0.12), bevel=0.0)
    br.using(group="gnomon").prism(T(0.015, 1.48, 0) @ Ry(90), [(-0.45, 0.0), (0.4, 0.0), (-0.45, 0.55)], 0.03,
                                   bevel=0.0)
    return [mesh]


# ================================================================ stage 8


def hourglass() -> list[Mesh]:
    """The Hourglass of Ages: a tall hourglass in a dark oak frame with
    brass rings, golden sand run halfway through."""
    mesh, glass = Mesh("Hourglass"), Mesh("HourglassGlass", transparency=GLASS)
    k = 1.7
    wood = Builder(mesh, "wood", dict(DARK_OAK, seed=1), group="ends")
    end = [(0.0, 0.0), (0.72, 0.0), (0.76, 0.03), (0.76, 0.11), (0.7, 0.15), (0.0, 0.16)]
    wood.lathe(S(k), end, seg=24, sharp=(1, 2, 3, 4, 5))
    wood.using(params=dict(DARK_OAK, seed=2), group="head").lathe(S(k) @ T(0, 1.96, 0) @ Rx(180), end, seg=24,
                                                                  sharp=(1, 2, 3, 4, 5))
    brass = Builder(mesh, "metal", dict(BRASS, wear_width=0.02, seed=5), group="brass")
    brass.using(group="knob").lathe(S(k) @ T(0, 1.96, 0), [(0.0, 0.0), (0.12, 0.0), (0.1, 0.06), (0.05, 0.1),
                                                          (0.0, 0.11)], seg=12, sharp=(1,))
    for j, a in enumerate((60, 180, 300)):
        ar = math.radians(a)
        x, z = 0.6 * math.sin(ar), 0.6 * math.cos(ar)
        wood.using(params=dict(OAK, seed=10 + j), group=f"post{j}").lathe(
            S(k) @ T(x, 0.16, z), [(0.08, 0.0), (0.11, 0.05), (0.075, 0.14), (0.07, 1.5), (0.11, 1.59), (0.08, 1.64)],
            seg=10, cap_bottom=False, cap_top=False)
        for y in (0.4, 1.4):
            brass.using(group=f"ring{j}{y}").lathe(S(k) @ T(x, y, z), [(0.07, -0.05), (0.1, -0.035), (0.1, 0.035),
                                                                       (0.07, 0.05)], seg=10, cap_bottom=False,
                                                   cap_top=False)

    def bulb(y):
        s = (y - 0.16) / 0.74 if y < 0.98 else (1.8 - y) / 0.74
        s = min(max(s, 0.0), 1.0)
        return 0.06 + 0.36 * math.sin(math.pi * (0.25 + 0.75 * s))

    ys = np.linspace(0.16, 1.8, 33)
    Builder(glass, "glass", {"color": "#E6F4F2", "ao": 0.0}, group="glass", wear=0.0).lathe(
        S(k), [(bulb(y), y) for y in ys], seg=24, cap_bottom=False, cap_top=False)
    sand = Builder(mesh, "sand", {"color": "#F2BE45", "seed": 6, "ao": 0.4}, group="sand", wear=0.0)
    pile = [(0.0, 0.17)] + [(min(bulb(y) - 0.03, 0.34 * (1 - ((y - 0.17) / 0.32) ** 1.6) + 0.02), y)
                            for y in np.linspace(0.18, 0.47, 9)] + [(0.0, 0.5)]
    sand.lathe(S(k), pile, seg=20, cap_bottom=False, cap_top=False)
    upper = [(0.0, 0.95)] + [(bulb(y) - 0.03, y) for y in np.linspace(0.97, 1.3, 8)] + [(0.18, 1.29), (0.0, 1.25)]
    sand.using(group="sand_top").lathe(S(k), upper, seg=20, cap_bottom=False, cap_top=False)
    sand.using(group="stream").tube(S(k), [(0, 0.96, 0), (0, 0.7, 0), (0, 0.47, 0)], 0.012, seg=6)
    return [mesh, glass]


def orrery() -> list[Mesh]:
    """The Star Orrery: a brass orrery on a stepped stand, a glowing sun at
    its heart and three ringed planets on their arms."""
    mesh = Mesh("Orrery")
    st = Builder(mesh, "stone", dict(DARK_STONE, color="#4E4466", light="#8E84A8", seed=2), group="stand")
    st.lathe(np.eye(4) @ Ry(22.5), [(0.8, 0.0), (0.82, 0.22), (0.62, 0.3), (0.5, 0.8), (0.62, 0.9), (0.0, 0.91)],
             seg=8, sharp=(1, 2, 3, 4))
    br = Builder(mesh, "metal", dict(BRASS, seed=4, wear_width=0.02), group="orrery")
    br.lathe(T(0, 0.91, 0), [(0.4, 0.0), (0.3, 0.12), (0.12, 0.2), (0.0, 0.21)], seg=16)
    br.using(group="pole").tube(np.eye(4), [(0, 1.0, 0), (0, 2.3, 0)], 0.05, seg=8)
    sun_y = 2.55
    rings = [(0.75, 18, 0, "#5C8FE0"), (1.08, -12, 130, "#D9643A"), (1.42, 8, 250, "#3FBFA8")]
    for j, (R, tilt, at, colour) in enumerate(rings):
        m = T(0, sun_y, 0) @ Rx(tilt) @ Rz(tilt * 0.5)
        torus(br.using(group=f"ring{j}"), m, R, 0.025, seg=48, rseg=5)
        a = math.radians(at)
        p = m @ np.array([R * math.sin(a), 0.0, R * math.cos(a), 1.0])
        q = m @ np.array([0.18 * math.sin(a), 0.0, 0.18 * math.cos(a), 1.0])
        br.using(group=f"arm{j}").tube(np.eye(4), [tuple(q[:3]), tuple(p[:3])], 0.018, seg=5)
        planet = Builder(mesh, "gem", {"color": colour, "light": "#FFFFFF", "dark": "#202040", "seed": j, "ao": 0.2},
                         group=f"planet{j}", wear=0.0)
        sphere(planet, T(*p[:3]), 0.1 + 0.035 * j, seg=12, rings=6)
        if j == 2:
            torus(br.using(group="planet_ring"), T(*p[:3]) @ Rx(25), 0.26, 0.015, seg=20, rseg=4)
    sun, sb = glow_mesh("OrreryGlow", "#FFE08A")
    sphere(sb, T(0, sun_y, 0), 0.3, seg=18, rings=9)
    for k in range(8):
        a = math.radians(45 * k)
        sb.lathe(T(0, sun_y, 0) @ Ry(45 * k) @ Rx(90) @ T(0, 0.26, 0), [(0.07, 0.0), (0.0, 0.2)], seg=4,
                 cap_bottom=False)
    light("Orrery", (0, sun_y, 0), "#FFE0A0", 1.6, 14)
    return [mesh, sun]


# ================================================================ stage 9


def eternal_flame() -> list[Mesh]:
    """The Eternal Flame: a fluted stone column with a gold bowl, a great
    flame rising from it with a white-hot heart."""
    mesh = Mesh("Flame")
    st = Builder(mesh, "stone", dict(PALE_STONE, seed=7), group="column")
    st.box(T(0, 0.15, 0), (1.7, 0.3, 1.7), bevel=0.06)
    st.using(group="plinth").box(T(0, 0.48, 0), (1.3, 0.36, 1.3), bevel=0.06)
    st.using(group="shaft").lathe(T(0, 0.66, 0), [(0.42, 0.0), (0.4, 0.15), (0.36, 0.3), (0.32, 2.2), (0.4, 2.35),
                                                  (0.46, 2.5), (0.0, 2.51)], seg=12, sharp=(2, 3, 4))
    gold = Builder(mesh, "metal", dict(GOLD, seed=3, wear_width=0.03), group="bowl")
    top = 3.17
    gold.lathe(T(0, top, 0), [(0.2, 0.0), (0.5, 0.1), (0.78, 0.3), (0.86, 0.45), (0.8, 0.48), (0.7, 0.36),
                              (0.0, 0.3)], seg=24, sharp=(3, 4))
    for k in range(8):
        a = math.radians(45 * k)
        gold.using(group=f"band{k}").box(T(0.335 * math.sin(a), 1.7, 0.335 * math.cos(a)) @ Ry(45 * k),
                                         (0.08, 1.6, 0.04), bevel=0.0)
    outer, ob = glow_mesh("FlameGlow", "#FF9A2A")
    for k, (x, z, h, r) in enumerate(((0.0, 0.0, 2.1, 0.55), (0.3, 0.1, 1.4, 0.3), (-0.28, 0.12, 1.25, 0.3),
                                      (0.05, -0.3, 1.5, 0.32), (-0.15, -0.2, 1.0, 0.25))):
        flame(ob, T(x, top + 0.3, z), r, h, seg=10, twist=31 * k)
    core, cb = glow_mesh("FlameCore", "#FFF2B8")
    flame(cb, T(0, top + 0.32, 0.05), 0.3, 1.3, seg=9, twist=12)
    light("Flame", (0, top + 1.3, 0), "#FFB45A", 2.4, 22)
    return [mesh, outer, core]


# ================================================================ the list

# (prop id = Config.UPGRADES' `prop`, how to make it, its place in the
# courtyard: x, y, z in the station's frame, yaw in degrees)
PROPS = [
    ("Anvil", anvil, (-5.0, 0.0, -4.9), 28),
    ("Chute", chute, (5.4, 0.0, -1.5), -53),
    ("Strongbox", strongbox, (3.9, 0.0, -4.7), -24),
    ("Brazier", brazier, (-5.7, 0.0, -9.4), 0),
    ("Grindstone", lambda: grindstone(False), (9.4, 0.0, -5.4), -50),
    ("Cauldron", lambda: cauldron("Cauldron", 1.0, "#7CFF6A"), (9.6, 0.0, -8.8), -40),
    ("Apprentice", apprentice, (5.6, 0.0, -8.8), -32),
    ("Altar", altar, (-5.3, 0.0, -14.4), 30),
    ("Shelf", potion_shelf, (10.6, 0.0, -14.0), -25),
    ("Dowsing", dowsing, (-3.2, 0.0, -7.0), 20),
    ("Still", still, (-9.6, 0.0, -21.6), 40),
    ("Statue", statue, (-5.9, 0.0, -17.6), 25),
    ("Scales", scales, (3.6, 0.0, -12.4), -25),
    ("Lantern", night_lantern, (6.6, 0.0, -6.0), 0),
    ("ForgeHeart", forge_heart, (-13.0, 0.0, -10.4), 40),
    ("Horseshoe", horseshoe, (0.9, 6.0, -32.45), 0),
    ("Cauldron2", lambda: cauldron("Cauldron2", 1.15, "#5AD8FF"), (10.0, 0.0, -11.8), -30),
    ("Bellows", bellows, (-9.8, 0.0, -11.3), 180),
    ("WheelStand", wheel_stand, (4.6, 0.0, -27.0), -15),
    ("Obelisk", obelisk, (-6.0, 0.0, -29.4), 15),
    ("Crucible", crucible, (-12.7, 2.84, -13.15), 0),
    ("Lens", lens, (-3.4, 0.0, -11.6), 25),
    ("Sundial", sundial, (3.2, 0.0, -24.8), -10),
    ("Hourglass", hourglass, (5.7, 0.0, -15.6), -20),
    ("Goldstone", lambda: grindstone(True), (-10.4, 0.0, -16.4), 60),
    ("Orrery", orrery, (6.4, 0.0, -30.0), -20),
    ("Cauldron3", lambda: cauldron("Cauldron3", 1.5, "#C77CFF", gold_rim=True, hearth=True), (-10.6, 0.0, -6.8),
     30),
    ("Flame", eternal_flame, (-3.6, 0.0, -27.0), 10),
]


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


def placed(at, yaw: float) -> np.ndarray:
    return T(*at) @ Ry(yaw)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--preview", type=Path)
    a = ap.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    made = []
    for i, (pid, make, at, yaw) in enumerate(PROPS):
        meshes = make()
        made.append((pid, meshes, at, yaw, np.array([(i % 7) * 14.0, 0.0, (i // 7) * 14.0])))
    allmeshes = [m for _, ms, *_ in made for m in ms]
    print(f"{len(made)} props, {len(allmeshes)} meshes")
    baked = bake.bake(allmeshes, W=ATLAS_SIZE, H=ATLAS_SIZE, gutter=2)
    Image.fromarray(baked.image).save(OUT / "workshop_atlas.png")
    info = {"parts": [], "props": {}, "density": round(baked.density, 2)}
    fbx_meshes = []
    for pid, meshes, at, yaw, offset in made:
        names = []
        for m in meshes:
            tris = records(m, baked.uvs, offset)
            assert len(tris) <= fbx.MAX_TRIANGLES, f"{m.name} has {len(tris)} triangles"
            fbx_meshes.append((m.name, tris))
            lo = tris["p"].reshape(-1, 3).min(0)
            hi = tris["p"].reshape(-1, 3).max(0)
            kind = "Glow" if m.name in GLOW else ("Glass" if m.transparency > 0 else "Solid")
            info["parts"].append({"name": m.name, "prop": pid, "kind": kind, "transparency": m.transparency,
                                  "glow": GLOW.get(m.name), "triangles": int(len(tris)),
                                  "min": lo.round(4).tolist(), "max": hi.round(4).tolist(),
                                  "offset": offset.round(4).tolist()})
            names.append(m.name)
        info["props"][pid] = {"parts": names, "at": [float(v) for v in at], "yaw": float(yaw),
                              "lights": LIGHTS.get(pid, [])}
    total = sum(len(t) for _, t in fbx_meshes)
    print(f"{len(fbx_meshes)} meshes, {total} triangles")
    (OUT / "workshop.fbx").write_bytes(fbx.write_fbx(fbx.scene(fbx_meshes)))
    (OUT / "workshop.json").write_text(json.dumps(info, indent=1) + "\n")
    np.savez_compressed(OUT / "meshes.npz", **{name: t for name, t in fbx_meshes})
    if a.preview:
        preview(a.preview, made, baked)


# ---------------------------------------------------------------- preview


def preview(folder: Path, made, baked) -> None:
    """The courtyard (its own atlas) with every prop in place (this atlas),
    from the bench camera and from above, through the courtyard's preview
    renderer: both atlases stacked into one picture, each set of corners'
    UVs moved onto its half."""
    import cv2

    import build  # noqa: E402
    import kit  # noqa: E402
    import look  # noqa: E402
    import skin  # noqa: E402

    folder.mkdir(parents=True, exist_ok=True)
    court = Image.open(skin.ATLAS).convert("RGB").resize((ATLAS_SIZE, ATLAS_SIZE))
    mine = Image.fromarray(baked.image)
    both = Image.new("RGB", (ATLAS_SIZE, ATLAS_SIZE * 2))
    both.paste(mine, (0, 0))  # top half: v from 0.5 to 1
    both.paste(court, (0, ATLAS_SIZE))  # bottom half: v from 0 to 0.5
    both.save(folder / "atlas.png")
    scene = build.courtyard()
    rows = []
    for part in scene.parts.values():
        p, c = part.arrays()
        if not len(p):
            continue
        p, c = build.finish(p, c, part.kind)
        if part.glow is not None:
            c = c * part.glow
        n = np.repeat(kit.normals(p.astype(np.float64))[:, None, :], 3, axis=1)
        g = np.full((len(p), 3, 1), 1.0 if part.kind == "Glow" else 0.0)
        uv = part.uvs().copy()
        uv[..., 1] *= 0.5
        rows.append(np.concatenate([p, n, c, g, uv], axis=2).astype(np.float32))
    # the bench's stone stack (Server.Systems.Stations STACK) and the block on it
    bench = kit.Scene()
    bp = bench.part("Bench")
    y = 0.0
    for w, h, d, x in ((10.2, 0.92, 5.4, 0.1), (8.6, 1.08, 3.6, 0.0)):
        kit.block(bp, kit.T(x, y + h / 2, -0.4), (w, h, d), np.array([0.62, 0.6, 0.64]), c=0.06)
        y += h
    kit.block(bp, kit.T(0, 2.21, -0.4), (2.4, 0.42, 1.6), np.array([0.55, 0.5, 0.58]), c=0.05)
    p, c = bp.arrays()
    p, c = build.finish(p, c, bp.kind)
    n = np.repeat(kit.normals(p.astype(np.float64))[:, None, :], 3, axis=1)
    uv = bp.uvs().copy()
    uv[..., 1] *= 0.5
    rows.append(np.concatenate([p, n, c, np.zeros((len(p), 3, 1)), uv], axis=2).astype(np.float32))
    lights = list(scene.lights)
    for pid, meshes, at, yaw, _ in made:
        m = placed(at, yaw)
        for mesh in meshes:
            if mesh.transparency > 0:
                continue  # the courtyard renderer has no see-through
            tris = records(mesh, baked.uvs, np.zeros(3))
            p = tris["p"].reshape(-1, 3) @ m[:3, :3].T + m[:3, 3]
            n = tris["vn"].reshape(-1, 3) @ m[:3, :3].T
            uv = tris["uv"].reshape(-1, 2).copy()
            uv[:, 1] = 0.5 + 0.5 * uv[:, 1]
            k = len(p)
            if mesh.name in GLOW:
                c = np.tile(np.array(list(bytes.fromhex(GLOW[mesh.name][1:])), float) / 255.0, (k, 1))
                g = np.ones((k, 1))
            else:
                c = np.ones((k, 3))
                g = np.zeros((k, 1))
            rows.append(np.concatenate([p, n, c, g, uv], axis=1).reshape(-1, 3, 12).astype(np.float32))
        for li in LIGHTS.get(pid, []):
            q = m @ np.array([*li["at"], 1.0])
            rgb = [int(li["color"][i:i + 2], 16) / 255 for i in (1, 3, 5)]
            lights.append({"kind": "point", "pos": [float(v) for v in q[:3]], "color": rgb,
                           "brightness": li["brightness"], "range": li["range"]})
    np.concatenate(rows).tofile(folder / "scene.bin")
    views = []
    for name in ("game", "top", "left", "right", "high"):
        v = dict(look.VIEWS[name])
        v["file"] = f"{name}.png"
        v["eye"] = [float(x) for x in v["eye"]]
        v["look"] = [float(x) for x in v["look"]]
        views.append(v)
    views.append({"file": "top_near.png", "eye": [0.0, 60.0, -12.0], "look": [0.0, 0.0, -12.01], "fovy": 45.0,
                  "w": 1200, "h": 1200})
    job = {"data": "scene.bin", "atlas": str(folder / "atlas.png"), "lights": lights, "views": views}
    (folder / "job.json").write_text(json.dumps(job))
    subprocess.run(["node", str(ROOT / "tools" / "courtyard" / "preview.cjs"), str(folder / "job.json")], check=True)
    _ = cv2


if __name__ == "__main__":
    main()
