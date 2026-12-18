#!/usr/bin/env python3
"""The thumbnail's avatar (request: "Recreate this thumbnail and icon with
our ingame textures and your own visual flair as closely as possible"):
a blocky Roblox-style smith after the reference thumbnail, swinging the
hammer with its right arm out.

- a rounded yellow head with a painted face (angled brows, shining eyes,
  a wide open grin), spiky brown hair, goggles pushed up on the forehead
  (gold rims, pale cyan lenses, a leather strap);
- a teal shirt with rolled cuffs, a leather bib apron with straps, a
  pocket and gold rivets, a belt with a gold buckle and a holster of tools
  on the hip, dark trousers;
- every part a convex solid (rounded boxes, spikes, discs) cut into flat
  facets, each a chart on one atlas packed by the slab block's packer, and
  painted by meshes.paint from the game's own slab tops (call): the shirt
  and trousers from Starsilk recoloured, the apron from Hide, the straps
  and belt from Leather, the hair from Foxspiritfur recoloured brown, the
  rims and rivets from Gold, the lenses from Seaglass recoloured, the
  tools from Iron and Oak; the skin plain yellow. Edges wear as the
  material cubes' do. Normals are smoothed across shallow edges per
  material, so the head and limbs read round and the hair stays faceted.

    python3 tools/promo/avatar.py OUTDIR   # OUTDIR/avatar.json, OUTDIR/Avatar_{Color,Normal,ORM}.png

Units: studs, the avatar facing +Z, +Y up, its right hand on -X; the
torso's middle is the origin. avatar.json carries the mesh and anchors
("hand": the middle of the right fist, where the hammer's grip goes).
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import cv2
import numpy as np
from PIL import Image
from scipy.spatial import ConvexHull

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import block
import cubepaint
import meshes as M

ATLAS = 4096

# per material: the game slab top it is painted from (or a plain colour),
# a recolour, roughness, wear kind and reach (studs), the angle past which
# an edge wears, and the angle under which normals are smoothed (crease)
MATERIALS = {
    "skin": dict(plain=(0.98, 0.79, 0.26), roughness=0.5, kind="crystal", reach=0.0, metal=0.0,
                 angle=30.0, density=60.0, crease=70.0),
    "shirt": dict(slab="starsilk", recolour=(0.10, 0.56, 0.56), contrast=0.3, roughness=0.85, kind="wood",
                  reach=0.035, metal=0.0, angle=30.0, density=260.0, crease=70.0),
    "trousers": dict(slab="starsilk", recolour=(0.22, 0.17, 0.14), contrast=0.3, roughness=0.9, kind="wood",
                     reach=0.03, metal=0.0, angle=30.0, density=260.0, crease=70.0),
    "apron": dict(slab="hide", recolour=(0.62, 0.37, 0.19), contrast=0.9, kind="wood", reach=0.05, metal=0.0,
                  angle=30.0, density=160.0, crease=40.0),
    "strap": dict(slab="leather", recolour=(0.36, 0.2, 0.11), contrast=0.9, kind="wood", reach=0.03, metal=0.0,
                  angle=30.0, density=220.0, crease=40.0),
    "hair": dict(slab="foxspiritfur", recolour=(0.5, 0.22, 0.09), contrast=1.0, roughness=0.7, kind="wood",
                 reach=0.03, metal=0.0, angle=25.0, density=170.0, crease=22.0),
    "gold": dict(slab="gold", density=180.0, kind="metal", reach=0.02, metal=0.75, angle=25.0, polish=0.45,
                 crease=40.0),
    "glass": dict(slab="seaglass", recolour=(0.55, 0.88, 0.97), contrast=0.35, roughness=0.06, kind="crystal",
                  reach=0.0, metal=0.0, angle=30.0, density=300.0, crease=80.0),
    "iron": dict(slab="iron", density=220.0, kind="metal", reach=0.02, metal=0.6, angle=25.0, crease=30.0),
    "wood": dict(slab="oak", density=260.0, kind="wood", reach=0.02, metal=0.0, angle=25.0, crease=30.0),
}

# ink ids per part (compose.py draws lines where they change)
PART_IDS = {
    "head": 71, "hair": 72, "strap_g": 73, "rim": 74, "lens": 75, "torso": 76, "sleeve_r": 77, "sleeve_l": 78,
    "hand_r": 79, "hand_l": 80, "bib": 81, "straps": 82, "pocket": 83, "rivet": 84, "belt": 85, "buckle": 86,
    "leg_r": 87, "leg_l": 88, "holster": 89, "tool": 90, "skirt": 91, "cuff": 92,
}

# the pose
HEAD_SIZE = np.array([1.38, 1.3, 1.26])
HEAD_ROUND = 0.36
NECK = np.array([0.0, 1.0, 0.0])
HEAD_TURN = (10.0, 4.0, -3.0)  # yaw (toward its left), nod, tilt (degrees)
# the right arm's direction from the shoulder (avatar frame): reaching out
# toward the camera and up to the hammer's grip, the body turned 30 degrees
# toward the hammer (shots.py's thumbnail places it so)
ARM_R = (-0.171, 0.299, 0.939)
ARM_L = (0.8, -0.5, 0.25)
SHOULDER_R = np.array([-1.5, 0.5, 0.0])
SHOULDER_L = np.array([1.5, 0.5, 0.0])
HAND_AT = -1.43  # the fist's middle down the arm from the shoulder


# ------------------------------------------------------------------ transforms


def rot(axis: str, deg: float) -> np.ndarray:
    a = np.radians(deg)
    c, s = np.cos(a), np.sin(a)
    if axis == "x":
        return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])
    if axis == "y":
        return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


def toward(src, dst) -> np.ndarray:
    """The rotation turning direction src onto dst (shortest arc)."""
    a, b = M._unit(src), M._unit(dst)
    v = np.cross(a, b)
    c = float(a @ b)
    if np.linalg.norm(v) < 1e-9:
        return np.eye(3) if c > 0 else rot("z", 180)
    k = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + k + k @ k * (1 / (1 + c))


class Pose:
    """A rigid placement: avatar = R @ local + t."""

    def __init__(self, R=None, t=None):
        self.R = np.eye(3) if R is None else np.asarray(R, float)
        self.t = np.zeros(3) if t is None else np.asarray(t, float)

    def __call__(self, p):
        return np.asarray(p, float) @ self.R.T + self.t

    def then(self, outer: Pose) -> Pose:
        return Pose(outer.R @ self.R, outer.R @ self.t + outer.t)


def about(pivot, R) -> Pose:
    """Turning by R about a pivot."""
    pivot = np.asarray(pivot, float)
    return Pose(R, pivot - R @ pivot)


# ------------------------------------------------------------------ solids


def rounded_box(size, r: float, seg: int = 3, centre=(0, 0, 0)) -> np.ndarray:
    h = np.asarray(size, float) / 2
    r = min(r, *(h * 0.98))
    c = h - r
    pts = []
    for sx in (-1, 1):
        for sy in (-1, 1):
            for sz in (-1, 1):
                for i in range(seg + 1):
                    th = np.pi / 2 * i / seg
                    for j in range(seg + 1):
                        ph = np.pi / 2 * j / seg
                        d = np.array([np.sin(th) * np.cos(ph), np.sin(th) * np.sin(ph), np.cos(th)])
                        pts.append(np.array([sx, sy, sz]) * (c + r * d))
    return np.asarray(pts) + np.asarray(centre, float)


def slab2d(poly2d, z0: float, z1: float, bevel: float) -> np.ndarray:
    """A flat plate of an outline (x, y) from z0 back to z1 front, its
    front edges bevelled."""
    poly2d = np.asarray(poly2d, float)
    inner = M.inset2d(poly2d, bevel)
    back = np.c_[poly2d, np.full(len(poly2d), z0)]
    mid = np.c_[poly2d, np.full(len(poly2d), z1 - bevel)]
    front = np.c_[inner, np.full(len(inner), z1)]
    return np.vstack([back, mid, front])


def disc(radius_profile, n: int = 12) -> np.ndarray:
    """A round solid along +Z: rings (z, radius)."""
    a = np.arange(n) * 2 * np.pi / n
    return np.vstack([np.c_[r * np.cos(a), r * np.sin(a), np.full(n, z)] for z, r in radius_profile])


class Body:
    def __init__(self) -> None:
        self.F = M.Facets()
        self.sid = 0
        self.anchors: dict[str, list[float]] = {}

    def solid(self, pts, pose: Pose, material: str, part: str, density: float = 1.0, frame: Pose | None = None):
        """A convex solid from points (local), placed by pose."""
        pts = pose(np.asarray(pts, float))
        pts = np.unique(np.round(pts, 6), axis=0)
        hull = ConvexHull(pts)
        inside = pts[hull.vertices].mean(0)
        groups: dict = {}
        for simplex, eq in zip(hull.simplices, hull.equations):
            key = tuple(np.round(eq, 4))
            groups.setdefault(key, set()).update(simplex.tolist())
        self.sid += 1
        start = len(self.F.items)
        for key, idx in groups.items():
            n = np.array(key[:3])
            q = pts[sorted(idx)]
            c = q.mean(0)
            u = M._unit(q[0] - c) if np.linalg.norm(q[0] - c) > 1e-9 else M._unit(np.cross(n, [0.3, 0.5, 0.8]))
            v = np.cross(n, u)
            ang = np.arctan2((q - c) @ v, (q - c) @ u)
            poly = q[np.argsort(ang)]
            self.F.add(poly, inside, material, "tri", self.sid, part)
        for f in self.F.items[start:]:
            f["density"] = density
            f["frame"] = frame


# ------------------------------------------------------------------ the avatar


def head_pose() -> Pose:
    yaw, nod, tilt = HEAD_TURN
    R = rot("y", yaw) @ rot("x", nod) @ rot("z", tilt)
    return Pose(np.eye(3), NECK + [0, HEAD_SIZE[1] / 2 + 0.02, 0]).then(about(NECK, R))


def build() -> tuple[list[dict], dict]:
    B = Body()
    I = Pose()
    # the torso, shirt
    B.solid(rounded_box((2.0, 2.0, 1.0), 0.16, 3), I, "shirt", "torso")
    # the collar: two flaps either side of the neck
    for sx in (-1, 1):
        pts = np.array([[0.0, 0.0, 0.0], [0.34 * sx, 0.06, 0.0], [0.30 * sx, -0.26, 0.04],
                        [0.04 * sx, -0.12, 0.05]])
        pts = np.vstack([pts, pts + [0, 0, 0.05]])
        B.solid(pts, Pose(rot("x", -12), [0.08 * sx, 0.98, 0.4]), "shirt", "torso")
    # the legs, trousers
    for sx, part in ((-1, "leg_r"), (1, "leg_l")):
        B.solid(rounded_box((0.98, 2.0, 0.98), 0.14, 2), Pose(None, [0.5 * sx, -2.0, 0.0]), "trousers", part, 0.35)

    # the arms: shoulder pivots, hanging down -Y before they are turned
    def arm(shoulder, direction, side):
        R = toward([0, -1, 0], direction)
        P = Pose(R, shoulder)
        B.solid(rounded_box((1.02, 1.5, 1.02), 0.16, 3, (0, -0.25, 0)), P, "shirt", f"sleeve_{side}")
        B.solid(rounded_box((1.1, 0.26, 1.1), 0.1, 2, (0, -0.92, 0)), P, "shirt", "cuff")
        B.solid(rounded_box((0.97, 0.82, 0.97), 0.2, 3, (0, HAND_AT, 0)), P, "skin", f"hand_{side}")
        return P

    pr = arm(SHOULDER_R, ARM_R, "r")
    arm(SHOULDER_L, ARM_L, "l")
    B.anchors["hand"] = pr([0, HAND_AT, 0]).tolist()
    B.anchors["arm"] = M._unit(ARM_R).tolist()

    # the apron: bib, straps over the shoulders, pocket, rivets, skirt
    bib = [(-0.85, -0.62), (0.85, -0.62), (0.66, 0.72), (-0.66, 0.72)]
    B.solid(slab2d(bib, 0.49, 0.575, 0.025), I, "apron", "bib")
    for sx in (-1, 1):
        B.solid(rounded_box((0.22, 0.42, 0.06), 0.02, 1, (0.56 * sx, 0.84, 0.53)), about((0.56 * sx, 0.84, 0.53), rot("z", -6 * sx)), "strap",
                "straps")
        B.solid(rounded_box((0.22, 0.06, 1.06), 0.02, 1, (0.6 * sx, 1.025, -0.0)), I, "strap", "straps")
        B.solid(rounded_box((0.15, 0.15, 0.07), 0.05, 2, (0.55 * sx, 0.66, 0.6)), I, "gold", "rivet")
    pocket = [(-0.4, -0.3), (0.4, -0.3), (0.4, 0.22), (-0.4, 0.22)]
    B.solid(slab2d(pocket, 0.56, 0.62, 0.018), I, "apron", "pocket")
    flap = [(-0.42, 0.08), (0.42, 0.08), (0.42, 0.26), (-0.42, 0.26)]
    B.solid(slab2d(flap, 0.6, 0.645, 0.014), I, "apron", "pocket")
    for sx in (-1, 1):
        B.solid(rounded_box((0.1, 0.1, 0.05), 0.035, 2, (0.33 * sx, 0.17, 0.66)), I, "gold", "rivet")
    skirt = np.array([(-0.98, -0.66), (0.98, -0.66), (1.08, -2.1), (-1.08, -2.1)])
    pts = slab2d(skirt, 0.5, 0.58, 0.025)
    pts[:, 2] += np.clip(-0.66 - pts[:, 1], 0, None) * 0.07  # it hangs a little forward
    B.solid(pts, I, "apron", "skirt", 0.5)
    # the belt and its buckle
    B.solid(rounded_box((2.08, 0.3, 1.1), 0.08, 2, (0, -0.68, 0)), I, "strap", "belt")
    for (cx, cy, w, h) in ((0, 0.155, 0.5, 0.08), (0, -0.155, 0.5, 0.08), (-0.21, 0, 0.08, 0.38), (0.21, 0, 0.08, 0.38),
                           (0.02, 0, 0.05, 0.3)):
        B.solid(rounded_box((w, h, 0.07), 0.025, 1, (cx, -0.68 + cy, 0.6)), I, "gold", "buckle")
    # a holster of tools on its left hip
    B.solid(rounded_box((0.5, 0.62, 0.34), 0.06, 2, (0.82, -1.08, 0.58)), about((0.82, -1.08, 0.58), rot("z", 5)), "apron",
            "holster")
    B.solid(rounded_box((0.1, 0.62, 0.1), 0.03, 1, (0.72, -0.55, 0.6)), I, "wood", "tool")
    B.solid(rounded_box((0.36, 0.13, 0.15), 0.03, 1, (0.72, -0.22, 0.6)), I, "iron", "tool")
    B.solid(rounded_box((0.11, 0.5, 0.11), 0.03, 1, (0.93, -0.6, 0.62)), about((0.93, -0.6, 0.62), rot("z", -8)), "wood", "tool")
    B.solid(disc([(0, 0.05), (0.32, 0.05), (0.4, 0.015)], 6), Pose(toward([0, 0, 1], [0, 1, 0]), [0.97, -0.38, 0.62]),
            "iron", "tool")

    # the head and everything on it, turned together about the neck
    H = head_pose()
    B.solid(rounded_box(HEAD_SIZE, HEAD_ROUND, 4), H, "skin", "head", 1.0, frame=H)
    # the face's facets painted finer
    for f in B.F.items:
        if f["part"] == "head" and (f["normal"] @ H.R[:, 2]) > 0.25:
            f["density"] = 1.8
    hair(B, H)
    goggles(B, H)
    B.anchors["head"] = H([0, 0, 0]).tolist()
    return B.F.items, B.anchors


def hair(B: Body, H: Pose) -> None:
    hs = HEAD_SIZE / 2
    # the cap over the top and back of the head
    B.solid(rounded_box((1.5, 0.6, 1.42), 0.28, 3, (0, 0.42, -0.04)), H, "hair", "hair")
    B.solid(rounded_box((1.48, 1.0, 0.56), 0.22, 3, (0, 0.04, -0.42)), H, "hair", "hair")
    rng = np.random.default_rng(11)
    spikes = []
    # the crown: spikes up and back, more at the back
    for k in range(26):
        while True:
            d = M._unit(rng.normal(size=3))
            if d[1] > 0.1 and d[2] < 0.45 and not (d[1] < 0.35 and d[2] > 0.0):
                break
        spikes.append((d, rng.uniform(0.42, 0.78), rng.uniform(0.16, 0.25), np.array([0, -0.1, -0.35])))
    # the fringe: tufts forward and down over the brow
    for x in (-0.52, -0.3, -0.08, 0.14, 0.36, 0.56):
        d = M._unit([x * 0.8, 0.55, 0.85])
        spikes.append((d, rng.uniform(0.34, 0.46), rng.uniform(0.15, 0.2), np.array([x * 0.3, -0.75, 0.25])))
    # the sides: tufts out over the ears
    for sx in (-1, 1):
        for y in (0.1, 0.32):
            d = M._unit([sx, y, -0.2])
            spikes.append((d, rng.uniform(0.34, 0.5), rng.uniform(0.16, 0.22), np.array([0, -0.5, -0.1])))
    for d, length, half, bend in spikes:
        base_c = d * np.array([hs[0] + 0.02, hs[1] * 0.92, hs[2] + 0.02]) + [0, 0.18, -0.03]
        base_c = base_c - d * 0.1
        u = M._unit(np.cross(d, [0.17, 0.33, 0.93] if abs(d[2]) < 0.9 else [1, 0, 0]))
        v = np.cross(d, u)
        tw = rng.uniform(0, np.pi)
        u, v = u * np.cos(tw) + v * np.sin(tw), -u * np.sin(tw) + v * np.cos(tw)
        base = [base_c + half * (a * u + b * v) for a, b in ((1, 1), (-1, 1), (-1, -1), (1, -1))]
        tip = base_c + M._unit(d + bend * 0.6) * length
        B.solid(np.vstack([base, tip]), H, "hair", "hair")


def goggles(B: Body, H: Pose) -> None:
    hs = HEAD_SIZE / 2
    tilt = 38.0
    y0 = 0.36
    # the strap round the head, over the hair, at the goggles' height
    n = 28
    a = np.arange(n) * 2 * np.pi / n
    ex, ez, p = hs[0] + 0.1, hs[2] + 0.08, 4.0
    sx = np.sign(np.cos(a)) * np.abs(np.cos(a)) ** (2 / p) * ex
    sz = np.sign(np.sin(a)) * np.abs(np.sin(a)) ** (2 / p) * ez
    lo = np.c_[sx, y0 - 0.08 + 0.12 * (sz < 0) * (-sz / ez), sz]
    hi = lo + [0, 0.17, 0]
    centre = np.array([0, y0, 0])
    rings = [H(lo), H(hi)]
    B.sid += 1
    B.F.loft(rings, [H(centre), H(centre + [0, 0.17, 0])], "strap", "tri", B.sid, "strap_g", caps=(False, False))
    for f in B.F.items:
        if f["solid"] == B.sid:
            f["density"], f["frame"] = 1.0, None
    # the two lenses, tipped up on the forehead
    axis = np.array([0, np.sin(np.radians(tilt)), np.cos(np.radians(tilt))])
    R = toward([0, 0, 1], axis)
    for sxx in (-1, 1):
        c = np.array([0.3 * sxx, y0 + 0.12, hs[2] - 0.02])
        P = Pose(R, c).then(H)
        B.solid(disc([(0.0, 0.25), (0.12, 0.275), (0.17, 0.235)], 14), P, "gold", "rim")
        B.solid(disc([(0.16, 0.205), (0.178, 0.19), (0.2, 0.12)], 14), P, "glass", "lens", 1.5)
    # the bridge between them
    B.solid(rounded_box((0.22, 0.09, 0.08), 0.03, 1, (0, 0, 0.09)), Pose(R, [0, y0 + 0.12, hs[2] - 0.02]).then(H),
            "gold", "rim")


# ------------------------------------------------------------------ the face


FACE_SCALE = 1000.0  # texels per stud
FACE_BOX = (-0.72, 0.72, -0.66, 0.66)  # x0, x1, y0, y1 (head local)


def face_decal() -> np.ndarray:
    """The face, painted flat in the head's front plane: RGBA."""
    x0, x1, y0, y1 = FACE_BOX
    W, Hh = int((x1 - x0) * FACE_SCALE), int((y1 - y0) * FACE_SCALE)
    S = 4  # drawn larger, then shrunk, for smooth edges

    def px(x, y):
        return (int(round((x - x0) * FACE_SCALE * S)), int(round((y1 - y) * FACE_SCALE * S)))

    def layer():
        return np.zeros((Hh * S, W * S), np.uint8)

    def poly(points):
        return np.array([px(x, y) for x, y in points], np.int32)

    rgba = np.zeros((Hh * S, W * S, 4), np.float32)

    def put(mask, colour):
        a = mask.astype(np.float32)[..., None] / 255
        rgba[..., :3] = rgba[..., :3] * (1 - a) + np.array(colour, np.float32) * a
        rgba[..., 3:] = rgba[..., 3:] * (1 - a) + a

    ink = (0.16, 0.07, 0.04)
    # the mouth: a wide open grin
    xs = np.linspace(-0.31, 0.31, 60)
    t = xs / 0.31
    top = -0.15 + 0.07 * t**2
    bot = top - 0.27 * (1 - t**2) ** 0.75
    outline = list(zip(xs, top)) + list(zip(xs[::-1], bot[::-1]))
    mouth = layer()
    cv2.fillPoly(mouth, [poly(outline)], 255, cv2.LINE_AA)
    put(mouth, (0.36, 0.06, 0.07))
    teeth = layer()
    cv2.fillPoly(teeth, [poly(list(zip(xs, top)) + list(zip(xs[::-1], top[::-1] - 0.07)))], 255, cv2.LINE_AA)
    put(np.minimum(teeth, mouth), (0.99, 0.97, 0.93))
    tongue = layer()
    cv2.ellipse(tongue, px(0.04, -0.38), (int(0.16 * FACE_SCALE * S), int(0.09 * FACE_SCALE * S)), 0, 0, 360, 255, -1,
                cv2.LINE_AA)
    put(np.minimum(tongue, mouth), (0.93, 0.36, 0.38))
    line = layer()
    cv2.polylines(line, [poly(outline)], True, 255, int(0.024 * FACE_SCALE * S), cv2.LINE_AA)
    put(line, ink)
    # the smile's corners
    for sx in (-1, 1):
        arc = layer()
        cx = 0.31 * sx
        pts = [(cx + 0.035 * sx * np.sin(a), -0.08 - 0.06 * np.cos(a)) for a in np.linspace(-0.4, 1.4, 12)]
        cv2.polylines(arc, [poly(pts)], False, 255, int(0.018 * FACE_SCALE * S), cv2.LINE_AA)
        put(arc, ink)
    # the eyes, with a shine
    for sx in (-1, 1):
        ex = 0.25 * sx
        eye = layer()
        cv2.ellipse(eye, px(ex, 0.06), (int(0.082 * FACE_SCALE * S), int(0.125 * FACE_SCALE * S)), 0, 0, 360, 255, -1,
                    cv2.LINE_AA)
        put(eye, (0.1, 0.06, 0.05))
        for (gx, gy, gr) in ((-0.025, 0.11, 0.034), (0.03, 0.005, 0.016)):
            g = layer()
            cv2.circle(g, px(ex + gx, gy), int(gr * FACE_SCALE * S), 255, -1, cv2.LINE_AA)
            put(g, (1.0, 1.0, 1.0))
    # the brows, angled down toward the middle
    for sx in (-1, 1):
        brow = layer()
        pts = [(0.42 * sx, 0.25), (0.3 * sx, 0.255), (0.13 * sx, 0.185)]
        cv2.polylines(brow, [poly(pts)], False, 255, int(0.085 * FACE_SCALE * S), cv2.LINE_AA)
        put(brow, (0.3, 0.14, 0.06))
    return cv2.resize(rgba, (W, Hh), interpolation=cv2.INTER_AREA)


def face_painter(decal: np.ndarray):
    x0, _, _, y1 = FACE_BOX

    def after(f, P, c, r):
        if f["part"] != "head" or f.get("frame") is None:
            return c, r
        Hp = f["frame"]
        L = (P - Hp.t) @ Hp.R
        nz = float(f["normal"] @ Hp.R[:, 2])
        face = cubepaint.smooth(0.15, 0.45, nz)
        if face <= 0:
            return c, r
        sx = ((L[:, 0] - x0) * FACE_SCALE).astype(np.float32)
        sy = ((y1 - L[:, 1]) * FACE_SCALE).astype(np.float32)
        n, w = len(sx), 4096  # remap wants rows and columns under 32767
        rows = -(-n // w)
        grid = [np.pad(v, (0, rows * w - n)).reshape(rows, w) for v in (sx, sy)]
        d = cv2.remap(decal, grid[0], grid[1], cv2.INTER_LINEAR, borderMode=cv2.BORDER_CONSTANT,
                      borderValue=0).reshape(-1, 4)[:n]
        a = d[:, 3:] * face
        c = c * (1 - a) + d[:, :3] * a
        r = r * (1 - a[:, 0]) + 0.28 * a[:, 0]
        return c, r

    return after


# ------------------------------------------------------------------ export


def export(fs: list[dict], cs: list[block.Chart]) -> dict:
    key = lambda p: tuple(np.round(p, 5))
    by: dict = {}
    for f in fs:
        for p in f["poly"]:
            by.setdefault((f["solid"], key(p)), []).append(f["normal"])
    tris, uvs, norms, parts = [], [], [], []
    for f, ch in zip(fs, cs):
        cosc = np.cos(np.radians(MATERIALS[f["material"]]["crease"]))
        poly = ch.poly
        vn = []
        for p in poly:
            ns = [n for n in by[(f["solid"], key(p))] if n @ f["normal"] >= cosc]
            v = np.sum(ns, 0) if ns else f["normal"]
            vn.append(v / np.linalg.norm(v))
        vn = np.array(vn)
        for i in range(1, len(poly) - 1):
            idx = [0, i, i + 1]
            tris.append(poly[idx])
            norms.append(vn[idx])
            uvs.append(ch.uv(poly[idx]))
            parts.append(PART_IDS[f["part"]])
    tris, norms, uvs = np.array(tris), np.array(norms), np.array(uvs)
    return {
        "position": np.round(tris.reshape(-1), 5).tolist(),
        "normal": np.round(norms.reshape(-1), 5).tolist(),
        "uv": np.round(uvs.reshape(-1), 6).tolist(),
        "part": [int(p) for p in parts for _ in range(3)],
    }


def main() -> None:
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    fs, anchors = build()
    block.ATLAS = ATLAS
    cs = [block._chart(f"a{k}", f["poly"], density=f["density"], normal=f["normal"]) for k, f in enumerate(fs)]
    for f, ch in zip(fs, cs):
        f["poly"] = ch.poly
    M.worn_edges(fs, MATERIALS)
    block.pack(cs)
    maps = M.paint(fs, cs, MATERIALS, ATLAS, after=face_painter(face_decal()))
    for k, v in maps.items():
        Image.fromarray((np.clip(v, 0, 1) * 255 + 0.5).astype(np.uint8)).save(out / f"Avatar_{k}.png")
    mesh = export(fs, cs)
    (out / "avatar.json").write_text(json.dumps({"Avatar": mesh, "anchors": anchors}))
    print(f"avatar: {len(fs)} facets, {len(mesh['position']) // 9} triangles; hand at "
          f"{np.round(anchors['hand'], 3).tolist()}; wrote {out}")


if __name__ == "__main__":
    main()
