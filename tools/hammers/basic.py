#!/usr/bin/env python3
"""The basic hammer of the reference sheet, modelled and painted here
without Meshy (request: "Could you try to make the basic hammer without
meshy, following the reference?").

The sheet ("Modular Fantasy Hammers - Theme Lineup": its Modular Structure
and its Default recolour) draws it in three parts:

  head     T1 Block: a block with a flat striking face at each end, the
           ends a little bigger than the middle, a narrow rim between,
           every edge chamfered, a seam across each striking face;
  socket   S1 Ring: a gold cup flaring up under the head, a purple gem set
           in its front, a ring round its foot;
  handle   H1 Wrap: a shaft bound in a diamond lattice, two gold bands
           under the socket and two at the grip, a short plain end and a
           gold cap.

Painted the sheet's way: flat lavender, lighter where it faces up, a thin
light line along every edge and a warm one along the edges underneath,
dark lines in the seams and in the lattice's grooves; gold lighter on top
and deeper below; the gem lit (it is round enough to glow). Low-poly: the
head is chamfered boxes, the round parts have SIDES sides, and the lattice
is paint and normal map, not geometry.

Hammer space as everywhere (shapes.py): the origin in the middle of the
head, +X along the head, +Z down the handle to the grip's end at
GRIP_END, +Y the side the game shows.

    python3 tools/hammers/basic.py     # review render, out/basic.png
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from shapes import FIT, GEM, GRIP_END, HEAD, WOOD, X, Mesh, bevelled, chamfered_rect, region_of, tag  # noqa: E402

sys.path.insert(0, str(HERE.parent / "maps"))
from paint import Out, _fill, finish, hexc  # noqa: E402
from uvbake import bake  # noqa: E402

SIZE = 512
OUT = HERE / "out"
REF = HERE / "reference" / "basic.png"  # the sheet's basic hammer, cut out
SIDES = 12

# ---------------------------------------------------------------- shape (studs)

LENGTH = 2.4  # the head, face to face
END = 0.58  # each end's length
RIM = 0.06  # the rim between an end and the middle
END_H, END_C = 0.75, 0.18  # an end's half height (and depth), its corners' chamfer
RIM_H, RIM_C = 0.71, 0.15
BODY_H, BODY_C = 0.64, 0.1
FACE_BEVEL = 0.16  # the big bevel round each striking face

GRIP_R = 0.24  # the handle's radius
SLOPE = 0.7  # the lattice's strands: round the shaft per stud along it
LATTICE = (1.52, 5.83)  # where the wrap runs (z)


def head(m: Mesh) -> None:
    x1 = LENGTH / 2
    x0 = x1 - END
    xr = x0 - RIM
    m.prism(X, chamfered_rect(BODY_H, BODY_H * 0.96, BODY_C), [(-xr - 0.01, 0.0), (xr + 0.01, 0.0)],
            tag(HEAD), caps=(False, False))
    for s in (-1, 1):
        a, b = sorted((s * xr, s * x0))
        m.prism(X, chamfered_rect(RIM_H, RIM_H * 0.96, RIM_C), [(a, 0.0), (b, 0.0)], tag(HEAD))
        a, b = sorted((s * x0, s * x1))
        inner, outer = 0.03, FACE_BEVEL
        prof = bevelled(a, b, inner if s > 0 else outer, outer if s > 0 else inner)
        m.prism(X, chamfered_rect(END_H, END_H * 0.96, END_C), prof, tag(HEAD))


def _face(m: Mesh, pts, outward_from, region: int) -> None:
    """One flat face, wound to face away from `outward_from`."""
    pts = np.asarray(pts, float)
    n = np.cross(pts[1] - pts[0], pts[2] - pts[0])
    if n @ (pts.mean(0) - outward_from) < 0:
        pts = pts[::-1]
    m.polygon(np.eye(4), pts, tag(region))


def socket(m: Mesh) -> None:
    """The gold cup under the head and the gem in its front."""
    top = BODY_H - 0.02
    # a bowl: a thick lip under the head, sides narrowing down to a ring round the handle
    prof = [(0.28, top), (0.52, top + 0.02), (0.54, top + 0.09), (0.5, top + 0.13), (0.42, top + 0.34),
            (0.33, top + 0.46), (0.35, top + 0.48), (0.35, top + 0.56), (GRIP_R + 0.01, top + 0.58)]
    m.lathe(np.eye(4), prof, SIDES + 4, tag(FIT))
    rz, zz = np.array([r for r, _ in prof]), np.array([z for _, z in prof])

    def on_cup(x: float, z: float, out: float) -> list[float]:
        """A point standing `out` off the cup's front at (x, z)."""
        r = np.interp(z, zz[1:6], rz[1:6])
        return [x, float(np.sqrt(max(r * r - x * x, 0.0))) + out, z]

    # the gem: a tall kite of four facets round a small table, set in the cup's front,
    # its top point riding up onto the lip
    zc = top + 0.29
    rim = np.array([on_cup(0.0, zc - 0.22, 0.03), on_cup(0.19, zc - 0.03, 0.02), on_cup(0.0, zc + 0.21, 0.02),
                    on_cup(-0.19, zc - 0.03, 0.02)])
    mid = rim.mean(0)
    table = mid + 0.38 * (rim - mid) * np.array([1.0, 0.0, 1.0]) + np.array([0.0, 0.12, 0.0])
    back = mid - np.array([0.0, 0.3, 0.0])
    for i in range(4):
        j = (i + 1) % 4
        _face(m, [rim[i], rim[j], table[j], table[i]], back, GEM)
    _face(m, table, back, GEM)


def handle(m: Mesh) -> None:
    r = GRIP_R
    m.lathe(np.eye(4), [(r, 0.45), (r, 6.12), (r + 0.015, 6.135), (r + 0.015, 6.37)], SIDES,
            tag(WOOD, True), caps=(True, False))

    def band(a: float, b: float, out: float = 0.045) -> None:
        m.lathe(np.eye(4), [(r, a), (r + out, a + 0.015), (r + out, b - 0.015), (r, b)], SIDES,
                tag(FIT, True), caps=(False, False))

    band(1.22, 1.38, 0.06)
    band(1.4, 1.5, 0.045)
    band(5.83, 5.95, 0.05)
    band(5.97, 6.13, 0.065)
    m.lathe(np.eye(4), [(r + 0.01, 6.33), (0.29, 6.37), (0.3, 6.46), (0.27, 6.55), (0.15, GRIP_END),
                        (0.0, GRIP_END)], SIDES, tag(FIT, True), caps=(False, False))


def build() -> Mesh:
    m = Mesh()
    head(m)
    socket(m)
    handle(m)
    return m


# ---------------------------------------------------------------- paint

LAV_DARK, LAV, LAV_LIGHT = hexc("#5F528E"), hexc("#9384C4"), hexc("#CDC1F0")
LAV_EDGE, LAV_LINE, WARM = hexc("#F3EEFF"), hexc("#463A6E"), hexc("#F7B47E")
GOLD_DARK, GOLD, GOLD_LIGHT, GOLD_EDGE = hexc("#8E4E14"), hexc("#E0A23A"), hexc("#FFD56E"), hexc("#FFF3C4")
GEM_DARK, GEM_MID, GEM_LIGHT = hexc("#4E14A0"), hexc("#8E36F0"), hexc("#E2C8FF")
GLOW = (0.62, 0.3, 1.0)
LIGHT = np.array([-0.35, 0.55, -0.75])  # front, a little left, from above (Z runs down)
LIGHT = LIGHT / np.linalg.norm(LIGHT)


def _mix(a, b, t):
    t = np.clip(np.asarray(t, float), 0, 1)[:, None]
    return a * (1 - t) + b * t


def paint(s) -> Out:
    reg = region_of(s.tag)
    p, n = s.p, s.n
    K = len(p)
    up = np.clip(-n[:, 2], 0, 1)
    down = np.clip(n[:, 2], 0, 1)
    lit = np.clip(n @ LIGHT, 0, 1)
    edge = np.clip(1 - s.edge / 0.03, 0, 1) ** 1.5  # a thin line along each convex edge
    crease = np.clip(1 - s.crease / 0.022, 0, 1)
    alb = np.zeros((K, 3))
    height = np.zeros(K)
    rough = np.full(K, 0.55)
    metal = np.full(K, 0.1)
    emit = np.zeros(K)

    # lavender: the head and the shaft
    lav = (reg == HEAD) | (reg == WOOD)
    hd = reg == HEAD
    t = np.where(hd, 0.42 + 0.3 * np.clip(-p[:, 2] / END_H, -1, 1) + 0.35 * up - 0.3 * down,
                 0.35 + 0.45 * lit)
    base = np.where((t < 0.5)[:, None], _mix(LAV_DARK, LAV, t / 0.5), _mix(LAV, LAV_LIGHT, (t - 0.5) / 0.5))
    # the edges: light above, warm underneath (the sheet's rim of gold light)
    under = np.clip((p[:, 2] - 0.15) / 0.3, 0, 1) * (hd | (reg == WOOD))
    base = _mix(base, LAV_EDGE, edge * 0.85 * (1 - under))
    warm = np.clip(1 - s.edge / 0.05, 0, 1) ** 1.2
    base = _mix(base, WARM, warm * 0.75 * under)
    base = _mix(base, LAV_LINE, crease * 0.75)
    height -= 0.003 * crease
    # a seam across each striking face
    face = hd & (np.abs(n[:, 0]) > 0.9) & (np.abs(p[:, 0]) > LENGTH / 2 - 0.02)
    seam = face * np.clip(1 - np.abs(p[:, 2]) / 0.012, 0, 1)
    base = _mix(base, LAV_LINE, seam * 0.8)
    height -= 0.004 * seam
    # a panel let into each face of the middle: a dark line inset from its edges, lit on its lower lip
    xr = LENGTH / 2 - END - RIM
    body = hd & (np.abs(p[:, 0]) < xr)
    flat = body & (np.max(np.abs(n), 1) > 0.97)
    ins = 0.1
    side = np.abs(n[:, 1]) > 0.97
    a = np.where(side, np.abs(p[:, 2]), np.abs(p[:, 1]))
    lim = np.where(side, BODY_H, BODY_H * 0.96) - BODY_C - ins + 0.08
    box = np.maximum(np.abs(p[:, 0]) - (xr - ins), a - lim)
    panel = flat * np.clip(1 - np.abs(box) / 0.011, 0, 1)
    plip = flat * np.clip(1 - np.abs(box + 0.022) / 0.009, 0, 1)
    base = _mix(base, LAV_LINE, panel * 0.7)
    base = _mix(base, LAV_LIGHT, plip * 0.5)
    height -= 0.004 * panel
    # the lattice: two strands each way round the shaft, grooved, a light lip below each
    sh = (reg == WOOD) & (p[:, 2] > LATTICE[0]) & (p[:, 2] < LATTICE[1])
    u = np.arctan2(p[:, 1], p[:, 0]) * GRIP_R
    pitch = np.pi * GRIP_R

    def dist(v):
        f = np.mod(v / pitch, 1.0)
        return np.minimum(f, 1 - f) * pitch

    w = SLOPE * p[:, 2]
    d = np.minimum(dist(u + w), dist(u - w))
    dl = np.minimum(dist(u + w - 0.03), dist(u - w - 0.03))
    groove = sh * np.clip(1 - d / 0.02, 0, 1)
    lip = sh * np.clip(1 - dl / 0.016, 0, 1) * (1 - groove)
    base = _mix(base, LAV_LINE, groove * 0.85)
    base = _mix(base, LAV_EDGE, lip * 0.6)
    height -= 0.006 * groove
    alb[lav] = base[lav]

    # gold
    g = reg == FIT
    t = 0.45 + 0.35 * up + 0.3 * lit - 0.35 * down
    gold = np.where((t < 0.5)[:, None], _mix(GOLD_DARK, GOLD, t / 0.5), _mix(GOLD, GOLD_LIGHT, (t - 0.5) / 0.5))
    gold = _mix(gold, GOLD_EDGE, edge * 0.8)
    gold = _mix(gold, GOLD_DARK, crease * 0.7)
    alb[g] = gold[g]
    rough[g] = 0.32
    metal[g] = 0.85

    # the gem: facets lit by the light, a bright heart, glowing
    gm = reg == GEM
    f = np.clip(0.7 + 0.6 * lit, 0, 1)
    gem = _mix(GEM_DARK, GEM_MID, f)
    gem = _mix(gem, GEM_LIGHT, np.clip(n[:, 1] - 0.85, 0, 1) / 0.15 * 0.8 + edge * 0.5)
    alb[gm] = gem[gm]
    rough[gm] = 0.12
    metal[gm] = 0.0
    emit[gm] = 1.0
    return Out(np.clip(alb, 0, 1), height, rough, metal, emit, GLOW, 1.0)


def make():
    m = build()
    p, uv, tags, vn, rho = m.pack(SIZE)
    s = bake(p, uv, SIZE, tags, vn)
    o = paint(s)
    maps = finish(s, o)
    # the gem glows whole: round_glow judges each chart on its own, and the
    # gem's facets are thin charts, though together they make one round gem
    gem = _fill(s.image((region_of(s.tag) == GEM).astype(float)), s.near) > 0.5
    maps["Emissive"] = np.where(gem, _fill(s.image(o.emit), s.near), maps["Emissive"])
    maps["Color"] = np.where(gem[..., None], _fill(s.image(o.albedo), s.near), maps["Color"])
    return {"p": p, "uv": uv, "vn": vn, "tags": tags, "maps": maps, "density": rho}


# ---------------------------------------------------------------- review


def render(b: dict, eye, target, W: int = 420, H: int = 720, fov: float = 32.0) -> Image.Image:
    import hammerlook as look

    P = b["p"] @ look.UP.T
    N = b["vn"] @ look.UP.T
    tid, bary = look.raster(P, np.asarray(eye, float), np.asarray(target, float), W, H, fov)
    im = look.shade(b["maps"], GLOW, 1.0, P, b["uv"], N, tid, bary, np.asarray(eye, float))
    return Image.fromarray((np.clip(im, 0, 1) * 255).astype(np.uint8))


def main() -> None:
    b = make()
    T = len(b["p"])
    views = [render(b, (4.5, 2.0, 15.0), (0.0, -2.6, 0.0)), render(b, (0.0, 0.0, 16.0), (0.0, -2.6, 0.0)),
             render(b, (2.2, 1.6, 8.5), (0.0, -0.7, 0.0), 420, 720, 34.0)]
    if REF.exists():
        r = Image.open(REF).convert("RGB")
        views.insert(0, r.resize((round(r.width * 720 / r.height), 720), Image.LANCZOS))
    W = sum(v.width for v in views)
    sheet = Image.new("RGB", (W, 720), (24, 20, 32))
    x = 0
    for v in views:
        sheet.paste(v, (x, 0))
        x += v.width
    d = ImageDraw.Draw(sheet)
    d.text((6, 6), f"basic hammer: {T} triangles, {SIZE}px maps", fill=(255, 255, 255))
    OUT.mkdir(exist_ok=True)
    sheet.save(OUT / "basic.png")
    for k, img in b["maps"].items():
        a = np.round(np.clip(img, 0, 1) * 255).astype(np.uint8)
        Image.fromarray(a, "RGB" if a.ndim == 3 else "L").save(OUT / f"basic_{k}.png")
    print(f"{T} triangles; {OUT / 'basic.png'}")


if __name__ == "__main__":
    main()
