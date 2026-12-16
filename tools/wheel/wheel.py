#!/usr/bin/env python3
"""The Daily Wheel's model (request: "Make the spin wheel look better with
actual texture and a model"): a fairground prize wheel in the forge's
style, wearing the wheel atlas (tools/wheel/wheel_atlas.py). Its front
faces +Z, its hub on the origin, y up; one stud is one stud.

Meshes, one MeshPart each in the game:

  WheelFace     what turns: the painted face (twelve lacquered slices with
                brass lines between them, painted flush into the texture:
                "the seperators should be part of the wheel texture instead
                of being raised"), the raised wooden rim round it with a
                brass peg at every slice's edge, and the brass hub cap with
                its star
  WheelRing     the fixed ring round it: a brass lip, a wooden front with
                24 brass bulb sockets, a darker wooden edge
  WheelBulbs    the 24 bulbs' frosted glass (the game lights them from the
                UI over the model)
  WheelStand    the A-frame legs behind it, their brace and the axle; no
                plinth: the legs run on far below the wheel, past the bottom
                of the screen ("make the stand extend to below the bottom of
                the screen and it cut off before the base can be seen")
  WheelPointer  the red flapper at the top, on its brass mount; it swings
                about `pivot` (the game kicks it as each peg passes)

Writes:
  tools/wheel/out/wheel.fbx    every mesh, in place (no offsets)
  tools/wheel/out/wheel.json   each mesh's bounds and triangles; the face's
                               radius, the bulbs' ring, the pointer's pivot
                               and tip

    python3 tools/wheel/wheel.py
    python3 tools/wheel/wheel.py --preview DIR   # and a review picture (needs Node and Playwright)

Needs numpy and Pillow.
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
import wheel_atlas as WA  # noqa: E402

OUT = HERE / "out"

FACE_R = WA.FACE_RADIUS  # 3.0
COUNT = len(WA.segments())
RIM_IN, RIM_OUT, RIM_FRONT, RIM_BACK = 2.96, 3.22, 0.14, -0.3
PEG_AT, PEG_R, PEG_TOP = 3.09, 0.065, 0.36
HUB_R, HUB_H = 0.62, 0.3
RING_IN, RING_LIP, RING_OUT, RING_FRONT, RING_BACK = 3.25, 3.4, 3.95, 0.2, -0.5
BULBS, BULB_AT, BULB_R = 24, 3.66, 0.105
PIVOT = np.array([0.0, 4.06, 0.46])
# the stand: its legs behind the wheel (z), from just above the hub out
# and down at LEG_SPLAY studs across for each stud down, to LEG_END (far
# below anything a screen shows), LEG_PIECE studs of wood grain at a time;
# the brace across them just below the ring
STAND_Z, LEG_TOP, LEG_SPLAY, LEG_END, LEG_PIECE = -0.78, (0.55, 0.4), 0.3, -17.0, 2.8
BRACE_Y = -4.8
# How the game's ViewportFrame shows it (Screens.WheelPage): straight down
# -Z from VIEW_DIST studs at FOV degrees (vertical), centred on y = VIEW_Y,
# `half` studs above and below that and `halfWidth` to each side, all
# measured on the face's plane (z = 0). The frame is tall so the legs run on
# past the bottom of the screen: down to VIEW_BOTTOM, below the bottom edge
# of any screen from a square one to a wide one (the wheel's hub sits about
# 5.7 studs above the bottom of a 16:9 screen, 12 above a square one's);
# the top half above the wheel is empty. The distance is the one the
# wheel-only frame had (4.25 studs above and below at 20 degrees), so the
# wheel looks the same.
VIEW_Y, VIEW_DIST, VIEW_BOTTOM, VIEW_HALF_WIDTH = 0.15, 24.1, -14.0, 5.3
VIEW_HALF = VIEW_Y - VIEW_BOTTOM
VIEW = {"fov": round(float(2 * np.degrees(np.arctan(VIEW_HALF / VIEW_DIST))), 3), "y": VIEW_Y,
        "half": VIEW_HALF, "halfWidth": VIEW_HALF_WIDTH}
TIP = np.array([0.0, 2.78, 0.46])

WHITE = np.ones(3)


# ------------------------------------------------------------------ a mesh with UVs


class Mesh:
    """Triangles with a normal, a colour and an atlas UV at every corner."""

    def __init__(self):
        self.p: list[np.ndarray] = []
        self.n: list[np.ndarray] = []
        self.c: list[np.ndarray] = []
        self.uv: list[np.ndarray] = []

    def tri(self, p, n, c, uv) -> None:
        p = np.asarray(p, float)
        if np.linalg.norm(np.cross(p[1] - p[0], p[2] - p[0])) < 1e-10:
            return
        self.p.append(p)
        self.n.append(np.asarray(n, float))
        self.c.append(np.asarray(c, float))
        self.uv.append(np.asarray(uv, float))

    def quad(self, p, n, c, uv) -> None:
        for f in ((0, 1, 2), (0, 2, 3)):
            self.tri([p[i] for i in f], [n[i] for i in f], [c[i] for i in f], [uv[i] for i in f])

    def __len__(self) -> int:
        return len(self.p)

    def records(self) -> np.ndarray:
        out = np.zeros(len(self.p), dtype=fbx.SMOOTH_RECORD)
        p, n, c, uv = (np.array(x) for x in (self.p, self.n, self.c, self.uv))
        # wind anticlockwise round the way the corners face
        fn = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
        bad = np.einsum("ij,ij->i", fn, n.sum(1)) < 0
        for a in (p, n, c, uv):
            a[bad] = a[bad][:, ::-1]
        out["p"], out["vn"], out["c"], out["uv"] = p, n, np.clip(c, 0, 1), uv
        fn = np.cross(out["p"][:, 1] - out["p"][:, 0], out["p"][:, 2] - out["p"][:, 0])
        out["n"] = fn / np.maximum(np.linalg.norm(fn, axis=1, keepdims=True), 1e-12)
        return out


def unit(v) -> np.ndarray:
    v = np.asarray(v, float)
    return v / max(np.linalg.norm(v), 1e-12)


def rot_z(deg: float) -> np.ndarray:
    a = np.radians(deg)
    c, s = np.cos(a), np.sin(a)
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


# ------------------------------------------------------------------ pieces


def lathe(mesh: Mesh, profile, seg: int, cell: str, at=(0.0, 0.0, 0.0), rep: int = 0,
          smooth: bool = True, shade=None, uv_fn=None) -> None:
    """A solid of revolution about Z through `at`: `profile` is (r, z) from
    the inside out (each band faces (-dz, dr), so run it inner-back ->
    inner-front -> front -> outer side going back). The cell wraps round
    `rep` times (0: a planar front view of the cell, as for caps), v along
    the profile. `shade` per band (0..1) darkens corners."""
    prof = np.asarray(profile, float)
    at = np.asarray(at, float)
    lens = np.r_[0, np.cumsum(np.hypot(*np.diff(prof, axis=0).T))]
    total = lens[-1] if lens[-1] > 0 else 1
    rmax = prof[:, 0].max()
    ang = np.radians(np.arange(seg + 1) * 360 / seg)
    for b in range(len(prof) - 1):
        (r0, z0), (r1, z1) = prof[b], prof[b + 1]
        dr, dz = r1 - r0, z1 - z0
        nb = unit([-dz, dr])  # (radial, z)
        k = 1.0 if shade is None else shade[b]
        for s in range(seg):
            corners, normals, uvs = [], [], []
            for (r, z, a, vv) in ((r0, z0, ang[s], lens[b]), (r1, z1, ang[s], lens[b + 1]),
                                  (r1, z1, ang[s + 1], lens[b + 1]), (r0, z0, ang[s + 1], lens[b])):
                x, y = r * np.sin(a), r * np.cos(a)
                corners.append(at + [x, y, z])
                if smooth:
                    normals.append([nb[0] * np.sin(a), nb[0] * np.cos(a), nb[1]])
                else:
                    am = (ang[s] + ang[s + 1]) / 2
                    normals.append([nb[0] * np.sin(am), nb[0] * np.cos(am), nb[1]])
                if uv_fn is not None:
                    uvs.append(uv_fn(x, y))
                elif rep:
                    step = s % max(1, seg // rep)
                    per = max(1, seg // rep)
                    u = (step + (1 if a == ang[s + 1] else 0)) / per
                    uvs.append(WA.uv(cell, u, vv / total))
                else:
                    uvs.append(WA.uv(cell, 0.5 + 0.5 * x / rmax, 0.5 + 0.5 * y / rmax))
            mesh.quad(corners, normals, [WHITE * k] * 4, uvs)


def box(mesh: Mesh, centre, size, axes, cell: str, col=WHITE, skip=()) -> None:
    """A box at `centre`, `size` along its own `axes` (3 unit vectors as
    rows); each face shows the whole cell, u along the face's longer side."""
    centre, size, axes = np.asarray(centre, float), np.asarray(size, float), np.asarray(axes, float)
    h = size / 2
    for a in range(3):
        for sgn in (-1, 1):
            if (a, sgn) in skip:
                continue
            b, c = (a + 1) % 3, (a + 2) % 3
            n = axes[a] * sgn
            mid = centre + n * h[a]
            if size[b] >= size[c]:
                eu, ev, hu, hv = axes[b], axes[c], h[b], h[c]
            else:
                eu, ev, hu, hv = axes[c], axes[b], h[c], h[b]
            pts = [mid - eu * hu - ev * hv, mid + eu * hu - ev * hv, mid + eu * hu + ev * hv, mid - eu * hu + ev * hv]
            uvs = [WA.uv(cell, 0, 0), WA.uv(cell, 1, 0), WA.uv(cell, 1, 1), WA.uv(cell, 0, 1)]
            mesh.quad(pts, [n] * 4, [col] * 4, uvs)


def beam(mesh: Mesh, p0, p1, width: float, depth: float, cell: str, col=WHITE, piece: float = LEG_PIECE) -> None:
    """A square-cut timber from p0 to p1 (in the XY plane), `width` across
    in that plane, `depth` along Z: in pieces about `piece` studs long, end
    to end, each wearing the cell once with its grain along the timber (the
    wood cells are seamless along their grain, so the pieces join without a
    seam and a long timber's grain isn't stretched)."""
    p0, p1 = np.asarray(p0, float), np.asarray(p1, float)
    along = unit(p1 - p0)
    across = unit(np.cross([0, 0, 1], along))
    length = float(np.linalg.norm(p1 - p0))
    count = max(1, int(round(length / piece)))
    step = length / count
    for k in range(count):
        # no end faces where two pieces meet
        skip = tuple(e for e, inner in (((0, -1), k > 0), ((0, 1), k < count - 1)) if inner)
        box(mesh, p0 + along * step * (k + 0.5), [step, width, depth], [along, across, [0, 0, 1]], cell, col,
            skip=skip)


def leg_x(y: float) -> float:
    """How far out from the middle a leg's centre is at height y."""
    return LEG_TOP[0] + LEG_SPLAY * (LEG_TOP[1] - y)


def prism(mesh: Mesh, poly, z0: float, z1: float, cell: str, col=WHITE) -> None:
    """A convex outline (x, y) from z0 to z1: its front and back show the
    cell across the outline's box, its sides the cell's middle band."""
    poly = np.asarray(poly, float)
    lo, hi = poly.min(0), poly.max(0)

    def fuv(pt):
        return WA.uv(cell, (pt[0] - lo[0]) / (hi[0] - lo[0]), (pt[1] - lo[1]) / (hi[1] - lo[1]))

    mid = poly.mean(0)
    for z, n in ((z1, [0, 0, 1]), (z0, [0, 0, -1])):
        for i in range(len(poly)):
            a, b = poly[i], poly[(i + 1) % len(poly)]
            mesh.tri([[*mid, z], [*a, z], [*b, z]], [n] * 3, [col] * 3, [fuv(mid), fuv(a), fuv(b)])
    for i in range(len(poly)):
        a, b = poly[i], poly[(i + 1) % len(poly)]
        e = b - a
        n = unit([e[1], -e[0], 0])
        if np.dot(n[:2], (a + b) / 2 - mid) < 0:
            n = -n
        uvs = [WA.uv(cell, 0, 0.4), WA.uv(cell, 1, 0.4), WA.uv(cell, 1, 0.6), WA.uv(cell, 0, 0.6)]
        mesh.quad([[*a, z0], [*b, z0], [*b, z1], [*a, z1]], [n] * 4, [col * 0.9] * 4, uvs)


# ------------------------------------------------------------------ the parts


def face() -> Mesh:
    m = Mesh()
    # the painted face: rings of quads, each corner at its own place on the
    # painting
    radii = [0.0, HUB_R * 0.9, 1.2, 1.8, 2.4, RIM_IN + 0.01]
    seg = 96
    ang = np.radians(np.arange(seg + 1) * 360 / seg)
    for i in range(len(radii) - 1):
        r0, r1 = radii[i], radii[i + 1]
        for s in range(seg):
            pts = [[r0 * np.sin(ang[s]), r0 * np.cos(ang[s]), 0], [r1 * np.sin(ang[s]), r1 * np.cos(ang[s]), 0],
                   [r1 * np.sin(ang[s + 1]), r1 * np.cos(ang[s + 1]), 0],
                   [r0 * np.sin(ang[s + 1]), r0 * np.cos(ang[s + 1]), 0]]
            uvs = [WA.face_uv(p[0], p[1]) for p in pts]
            if r0 == 0:
                m.tri([pts[0], pts[1], pts[2]], [[0, 0, 1]] * 3, [WHITE] * 3, [uvs[0], uvs[1], uvs[2]])
            else:
                m.quad(pts, [[0, 0, 1]] * 4, [WHITE] * 4, uvs)
    # the raised wooden rim, its inner wall a little shaded
    rim = [(RIM_IN, -0.02), (RIM_IN, RIM_FRONT - 0.04), (RIM_IN + 0.04, RIM_FRONT), (RIM_OUT - 0.04, RIM_FRONT),
           (RIM_OUT, RIM_FRONT - 0.04), (RIM_OUT, RIM_BACK)]
    lathe(m, rim, 120, "wood", rep=24, shade=[0.72, 0.9, 1.0, 0.9, 0.78])
    # a brass peg on the rim at each slice's edge
    width = 360 / COUNT
    for i in range(COUNT):
        a = np.radians(i * width)
        d = np.array([np.sin(a), np.cos(a), 0.0])
        lathe(m, [(0.0001, RIM_FRONT), (PEG_R, RIM_FRONT), (PEG_R, PEG_TOP - 0.04), (PEG_R * 0.7, PEG_TOP),
                  (0.0001, PEG_TOP + 0.005)][::-1], 10, "brass", at=d * PEG_AT, rep=0)
    # the hub cap: a brass dome with its star facing out
    hub = [(HUB_R, 0.0), (HUB_R, 0.08), (HUB_R * 0.93, 0.17), (HUB_R * 0.72, 0.25), (HUB_R * 0.4, HUB_H - 0.01),
           (0.0001, HUB_H)]
    lathe(m, hub[::-1], 48, "hub", uv_fn=lambda x, y: WA.uv("hub", 0.5 + 0.47 * x / HUB_R, 0.5 + 0.47 * y / HUB_R))
    return m


def ring() -> Mesh:
    m = Mesh()
    # brass lip, then the wooden front, then the darker edge going back
    lathe(m, [(RING_IN, RING_BACK), (RING_IN, RING_FRONT - 0.06), (RING_IN + 0.05, RING_FRONT),
              (RING_LIP, RING_FRONT)], 120, "brass", rep=12, shade=[0.62, 0.95, 1.0])
    lathe(m, [(RING_LIP, RING_FRONT), (RING_OUT - 0.07, RING_FRONT)], 120, "wood", rep=24)
    lathe(m, [(RING_OUT - 0.07, RING_FRONT), (RING_OUT, RING_FRONT - 0.07), (RING_OUT, RING_BACK)], 120,
          "wooddark", rep=24, shade=[0.95, 0.8])
    # a socket for every bulb
    for i in range(BULBS):
        a = np.radians(i * 360 / BULBS)
        c = np.array([np.sin(a), np.cos(a), 0.0]) * BULB_AT
        lathe(m, [(0.0001, RING_FRONT + 0.08), (0.12, RING_FRONT + 0.08), (0.145, RING_FRONT + 0.04),
                  (0.15, RING_FRONT - 0.01)], 14, "brassold", at=c, rep=0,
              uv_fn=lambda x, y: WA.uv("brassold", 0.5, 0.5))
    return m


def bulbs() -> Mesh:
    m = Mesh()
    base = RING_FRONT + 0.08
    dome = [(BULB_R, base), (BULB_R * 0.98, base + 0.05), (BULB_R * 0.8, base + 0.1), (BULB_R * 0.45, base + 0.135),
            (0.0001, base + 0.145)]
    for i in range(BULBS):
        a = np.radians(i * 360 / BULBS)
        c = np.array([np.sin(a), np.cos(a), 0.0]) * BULB_AT
        lathe(m, dome[::-1], 16, "bulb", at=c,
              uv_fn=lambda x, y: WA.uv("bulb", 0.5 + 0.5 * x / BULB_R, 0.5 + 0.5 * y / BULB_R))
    return m


def stand() -> Mesh:
    m = Mesh()
    for sx in (-1, 1):
        beam(m, [sx * LEG_TOP[0], LEG_TOP[1], STAND_Z], [sx * leg_x(LEG_END), LEG_END, STAND_Z], 0.42, 0.34, "wood")
    # the brace, bolted across the front of the legs just below the ring
    reach = leg_x(BRACE_Y) + 0.24
    beam(m, [-reach, BRACE_Y, STAND_Z + 0.1], [reach, BRACE_Y, STAND_Z + 0.1], 0.3, 0.2, "wooddark")
    # the axle from the hub into the frame, and its brass collar
    lathe(m, [(0.0001, RIM_BACK), (0.3, RIM_BACK), (0.3, -1.0)], 24, "iron", rep=4)
    lathe(m, [(0.3, -0.86), (0.48, -0.86), (0.48, -0.98)], 24, "brassold", rep=4)
    return m


def pointer() -> Mesh:
    m = Mesh()
    # the brass mount sitting on the ring's top
    box(m, [0, RING_OUT + 0.08, 0.05], [0.8, 0.42, 0.66], np.eye(3), "brass")
    box(m, [0, PIVOT[1], PIVOT[2] - 0.12], [0.34, 0.34, 0.16], np.eye(3), "brassold")
    # the flapper: a red teardrop from the pivot down to its tip
    top, tip = PIVOT[1] + 0.2, TIP[1]
    outline = [(0.0, tip), (0.17, tip + 0.45), (0.27, PIVOT[1] - 0.22), (0.24, PIVOT[1] + 0.05), (0.12, top),
               (-0.12, top), (-0.24, PIVOT[1] + 0.05), (-0.27, PIVOT[1] - 0.22), (-0.17, tip + 0.45)]
    prism(m, outline, PIVOT[2] - 0.06, PIVOT[2] + 0.08, "red")
    # its brass rivet
    lathe(m, [(0.0001, PIVOT[2] + 0.17), (0.07, PIVOT[2] + 0.15), (0.1, PIVOT[2] + 0.1), (0.1, PIVOT[2] + 0.07)],
          16, "brass", at=[PIVOT[0], PIVOT[1], 0], rep=0,
          uv_fn=lambda x, y: WA.uv("brass", 0.5 + 0.4 * x / 0.1, 0.5 + 0.4 * y / 0.1))
    return m


def build() -> tuple[list[tuple[str, np.ndarray]], dict]:
    parts = {"WheelFace": face(), "WheelRing": ring(), "WheelBulbs": bulbs(), "WheelStand": stand(),
             "WheelPointer": pointer()}
    meshes, info = [], []
    for name, mesh in parts.items():
        tris = mesh.records()
        assert len(tris) <= fbx.MAX_TRIANGLES, name
        meshes.append((name, tris))
        pts = tris["p"].reshape(-1, 3)
        info.append({"name": name, "triangles": int(len(tris)), "min": vec(pts.min(0)), "max": vec(pts.max(0)),
                     "offset": [0.0, 0.0, 0.0]})
    return meshes, {"parts": info, "faceRadius": FACE_R, "bulbs": {"count": BULBS, "radius": BULB_AT,
                                                                    "front": RING_FRONT + 0.22},
                    "pivot": vec(PIVOT), "tip": vec(TIP), "pegRadius": PEG_AT, "view": VIEW}


def vec(v) -> list[float]:
    return [round(float(x), 4) for x in v]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--preview", type=Path, help="also draw a review picture into this folder")
    args = parser.parse_args()
    meshes, info = build()
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "wheel.fbx").write_bytes(fbx.write_fbx(fbx.scene(meshes)))
    (OUT / "wheel.json").write_text(json.dumps(info, indent=1) + "\n")
    for part in info["parts"]:
        print(f"{part['name']}: {part['triangles']} triangles, {part['min']} .. {part['max']}")
    print(f"wrote {OUT / 'wheel.fbx'} and {OUT / 'wheel.json'}")
    if args.preview:
        import preview  # tools/wheel/preview.py

        preview.draw(args.preview, dict(meshes), info["view"])


if __name__ == "__main__":
    main()
