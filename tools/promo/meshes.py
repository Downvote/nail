#!/usr/bin/env python3
"""The meshes and maps for the game's icon and thumbnail (request:
"Recreate this thumbnail and icon with our ingame textures and your own
visual flair as closely as possible").

- the hammer, shaped after the references (call: the game's own basic
  hammer is a different design, so it is modelled here after the
  pictures): a granite head, an octagonal block with bevelled ends and two
  gold bands; a gold socket ring, a faceted amethyst collar, a double gold
  ring, a leather grip wrapped in slanted turns, a gold ring and a faceted
  amethyst pommel. Every flat facet is a chart on one atlas, packed by the
  slab block's packer (tools/slabs/block.py), and painted from the game's
  own slab tops (cubepaint.slab_top: granite, gold, leather, amethyst),
  with the edge wear the material cubes get (cubepaint.WEAR, by kind:
  lighter in the material's own colour, a faint darkening inside it);
- the game's nail (tools/slabs/nail.py) with its own maps;
- the game's slab block (tools/slabs/block.py), to wear the amethyst
  slab's maps, narrowed along its length as the game narrows it.

    python3 tools/promo/meshes.py OUTDIR   # OUTDIR/meshes.json, OUTDIR/Hammer_{Color,Normal,ORM}.png

Units: the hammer in grip widths (its leather grip is 1 across), the nail
and the slab in studs; render.cjs scales them per shot.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / "tools" / "slabs"))
import block
import cubepaint
import nail

SLABS = ROOT / "assets" / "maps" / "slabs"
HAMMER_ATLAS = 2048

# the hammer (grip widths). The head runs along X, the handle up +Y from
# the head's top flat, the camera side is +Z.
HEAD_LENGTH = 5.0
HEAD_WIDTH = 2.6
HEAD_CHAMFER = 0.55  # its long edges cut this far back from each corner
HEAD_END_BEVEL = 0.32
BAND_AT = 1.42  # each gold band's middle, either side of the handle
BAND_HALF = 0.32
BAND_RISE = 0.1  # how far a band stands proud of the head
BAND_BEVEL = 0.07
GRIP_END = 4.5  # the grip's top, up the handle from the head's top flat

# per material: the game slab it is painted from, how many of that top's
# texels span one grip width, how it is projected, its wear kind and reach
# (grip widths), and its metalness
MATERIALS = {
    "granite": dict(slab="granite", density=70.0, kind="stone", reach=0.17, metal=0.0, angle=12.0, rows=0.7),
    "gold": dict(slab="gold", density=95.0, kind="metal", reach=0.07, metal=0.75, angle=12.0, rows=1.0, polish=0.45),
    "leather": dict(slab="leather", density=120.0, kind="wood", reach=0.05, metal=0.0, angle=35.0, rows=1.0),
    "amethyst": dict(slab="amethyst", density=0.0, kind="crystal", reach=0.05, metal=0.0, angle=12.0, rows=1.0),
}
# polish: the top's roughness scaled by this (call: polished gold for the
# promo art, as the reference's bands shine).
# angle: degrees, an edge whose two facets turn less than this is not worn
# (the grip's twelve sides turn 30: only its turns' steps wear); rows: the
# share of the top used from its top down (the granite top has a smudge at
# its foot)


# ------------------------------------------------------------------ shapes


def _unit(v):
    v = np.asarray(v, float)
    return v / np.linalg.norm(v)


def octagon2d(width: float, chamfer: float) -> np.ndarray:
    """A square `width` across with its corners cut `chamfer` back, (p, q)
    anticlockwise, a flat facing each of +p, +q, -p, -q."""
    h, c = width / 2, chamfer
    return np.array([(h, -h + c), (h, h - c), (h - c, h), (-h + c, h),
                     (-h, h - c), (-h, -h + c), (-h + c, -h), (h - c, -h)], float)


def inset2d(poly: np.ndarray, d: float) -> np.ndarray:
    """A convex anticlockwise polygon with every edge moved in by d (out for d < 0)."""
    k = len(poly)
    lines = []
    for i in range(k):
        a, b = poly[i], poly[(i + 1) % k]
        t = _unit(b - a)
        n = np.array([t[1], -t[0]])  # outward for anticlockwise
        lines.append((a - n * d, t))
    out = []
    for i in range(k):
        (p0, t0), (p1, t1) = lines[i - 1], lines[i]
        m = np.array([t0, -t1]).T
        s = np.linalg.solve(m, p1 - p0)
        out.append(p0 + t0 * s[0])
    return np.array(out)


def ngon_y(flats: float, y: float, n: int, phase: float = 0.0) -> np.ndarray:
    """A regular n-gon round the Y axis at height y, `flats` across its
    flats, a flat facing +Z (turned by `phase` of a side)."""
    r = flats / 2 / np.cos(np.pi / n)
    a = np.pi / n + (np.arange(n) + phase) * 2 * np.pi / n
    return np.stack([r * np.sin(a), np.full(n, y), r * np.cos(a)], -1)


def tilted(ring: np.ndarray, y: float, slope: float) -> np.ndarray:
    """A ring moved to the plane y + slope * x (a slanted turn of the wrap)."""
    out = ring.copy()
    out[:, 1] = y + slope * ring[:, 0]
    return out


class Facets:
    def __init__(self) -> None:
        self.items: list[dict] = []

    def add(self, poly, inside, material, proj, solid, part):
        poly = np.asarray(poly, float)
        keep = [poly[0]]
        for p in poly[1:]:
            if np.linalg.norm(p - keep[-1]) > 1e-7:
                keep.append(p)
        if len(keep) > 1 and np.linalg.norm(keep[0] - keep[-1]) < 1e-7:
            keep.pop()
        poly = np.array(keep)
        if len(poly) < 3:
            return
        n = np.zeros(3)
        for i in range(len(poly)):
            n += np.cross(poly[i], poly[(i + 1) % len(poly)])
        if np.linalg.norm(n) < 1e-9:
            return
        n = _unit(n)
        if n @ (poly.mean(0) - inside) < 0:
            poly, n = poly[::-1], -n
        # a quad that is not flat goes in as two triangles
        if len(poly) == 4 and abs((poly[3] - poly[0]) @ _unit(np.cross(poly[1] - poly[0], poly[2] - poly[0]))) > 1e-6:
            self.add(poly[[0, 1, 2]], inside, material, proj, solid, part)
            self.add(poly[[0, 2, 3]], inside, material, proj, solid, part)
            return
        self.items.append(dict(poly=poly, normal=n, material=material, proj=proj, solid=solid, part=part))

    def loft(self, rings, centres, material, proj, solid, part, caps=(True, True)):
        """Side facets between consecutive rings (same corner count, in
        step), and the end rings as caps."""
        for i in range(len(rings) - 1):
            a, b = rings[i], rings[i + 1]
            inside = (centres[i] + centres[i + 1]) / 2
            for k in range(len(a)):
                j = (k + 1) % len(a)
                self.add([a[k], a[j], b[j], b[k]], inside, material, proj, solid, part)
        if caps[0]:
            self.add(rings[0], centres[0] + (centres[1] - centres[0]) * 0.5, material, proj, solid, part)
        if caps[1]:
            self.add(rings[-1], centres[-1] + (centres[-2] - centres[-1]) * 0.5, material, proj, solid, part)

    def anti(self, a, b, centre, material, proj, solid, part):
        """Triangles between ring a and ring b turned half a side from it:
        a gem's crown of facets."""
        n = len(a)
        for k in range(n):
            j = (k + 1) % n
            self.add([a[k], a[j], b[k]], centre, material, proj, solid, part)
            self.add([a[j], b[j], b[k]], centre, material, proj, solid, part)


def hammer_facets() -> list[dict]:
    F = Facets()
    sid = iter(range(1000))
    # the head: an octagonal block along X with bevelled ends
    sec = octagon2d(HEAD_WIDTH, HEAD_CHAMFER)
    end = inset2d(sec, HEAD_END_BEVEL)
    x0 = HEAD_LENGTH / 2

    def ring_x(poly2d, x):
        return np.stack([np.full(len(poly2d), x), poly2d[:, 0], poly2d[:, 1]], -1)

    xs = [-x0, -x0 + HEAD_END_BEVEL, x0 - HEAD_END_BEVEL, x0]
    rings = [ring_x(end, xs[0]), ring_x(sec, xs[1]), ring_x(sec, xs[2]), ring_x(end, xs[3])]
    F.loft(rings, [np.array([x, 0, 0]) for x in xs], "granite", "tri", next(sid), "head")
    # the gold bands
    band = inset2d(sec, -BAND_RISE)
    band_in = inset2d(band, BAND_BEVEL)
    for cx in (-BAND_AT, BAND_AT):
        xs = [cx - BAND_HALF, cx - BAND_HALF + BAND_BEVEL, cx + BAND_HALF - BAND_BEVEL, cx + BAND_HALF]
        rings = [ring_x(band_in, xs[0]), ring_x(band, xs[1]), ring_x(band, xs[2]), ring_x(band_in, xs[3])]
        F.loft(rings, [np.array([x, 0, 0]) for x in xs], "gold", "cylX", next(sid), "band")

    y0 = HEAD_WIDTH / 2
    Y = lambda y: np.array([0.0, y0 + y, 0.0])

    def ring_stack(spec, n, material, proj, part, caps=(True, True)):
        rings = [ngon_y(f, y0 + y, n) for y, f in spec]
        F.loft(rings, [Y(y) for y, _ in spec], material, proj, next(sid), part, caps)

    def gold_ring(y, h, flats, bevel=0.05, n=8):
        ring_stack([(y, flats - 2 * bevel), (y + bevel, flats), (y + h - bevel, flats), (y + h, flats - 2 * bevel)],
                   n, "gold", "cylY", "ring")

    # the socket ring, sunk a little into the head
    ring_stack([(-0.12, 1.46), (0.27, 1.46), (0.33, 1.34)], 8, "gold", "cylY", "ring")
    # the amethyst collar: two crowns of facets
    s = next(sid)
    a = ngon_y(1.12, y0 + 0.31, 8)
    b = ngon_y(1.34, y0 + 0.77, 8, 0.5)
    c = ngon_y(1.12, y0 + 1.23, 8)
    F.anti(a, b, Y(0.77), "amethyst", "gem", s, "collar")
    F.anti(c, b, Y(0.77), "amethyst", "gem", s, "collar")
    F.add(a, Y(0.77), "amethyst", "gem", s, "collar")
    F.add(c, Y(0.77), "amethyst", "gem", s, "collar")
    # the double gold ring and its core
    gold_ring(1.21, 0.27, 1.44)
    ring_stack([(1.46, 1.2), (1.58, 1.2)], 8, "gold", "cylY", "ring")
    gold_ring(1.56, 0.27, 1.44)
    # the leather grip: turns of a strap, each slanted, a little proud at its lower edge
    g0, g1, turns, slope = 1.81, GRIP_END, 7, np.tan(np.radians(24))
    step = (g1 - g0) / turns
    for t in range(turns):
        ya, yb = g0 + t * step, g0 + (t + 1) * step
        lo = ngon_y(1.07, 0, 12)
        hi = ngon_y(1.0, 0, 12)
        ra = lo.copy() if t == 0 else tilted(lo, y0 + ya, slope)
        rb = hi.copy() if t == turns - 1 else tilted(hi, y0 + yb, slope)
        if t == 0:
            ra[:, 1] = y0 + ya
        if t == turns - 1:
            rb[:, 1] = y0 + yb
        F.loft([ra, rb], [Y(ya), Y(yb)], "leather", "cylY", next(sid), "grip")
    # the end ring and the amethyst pommel
    e = GRIP_END - 0.02
    gold_ring(e, 0.42, 1.42, 0.06)
    s = next(sid)
    a = ngon_y(1.2, y0 + e + 0.41, 8)
    b = ngon_y(1.36, y0 + e + 0.84, 8, 0.5)
    c = ngon_y(1.0, y0 + e + 1.22, 8)
    d = ngon_y(0.52, y0 + e + 1.42, 8, 0.5)
    F.anti(a, b, Y(e + 0.85), "amethyst", "gem", s, "pommel")
    F.anti(c, b, Y(e + 0.85), "amethyst", "gem", s, "pommel")
    F.anti(c, d, Y(e + 0.85), "amethyst", "gem", s, "pommel")
    F.add(a, Y(e + 0.85), "amethyst", "gem", s, "pommel")
    F.add(d, Y(e + 0.85), "amethyst", "gem", s, "pommel")
    return F.items


# ------------------------------------------------------------------ wear edges


def worn_edges(fs: list[dict], materials: dict | None = None) -> None:
    """Each facet's edges that are worn: where it meets a facet of its own
    solid at more than its material's angle, or nothing."""
    materials = materials or MATERIALS
    key = lambda p: tuple(np.round(p, 5))
    edges: dict = {}
    for i, f in enumerate(fs):
        poly = f["poly"]
        for k in range(len(poly)):
            a, b = key(poly[k]), key(poly[(k + 1) % len(poly)])
            edges.setdefault((f["solid"], frozenset((a, b))), []).append(i)
    for i, f in enumerate(fs):
        poly = f["poly"]
        worn = []
        for k in range(len(poly)):
            a, b = key(poly[k]), key(poly[(k + 1) % len(poly)])
            others = [j for j in edges[(f["solid"], frozenset((a, b)))] if j != i]
            if not others:
                worn.append(True)
                continue
            cos = float(np.clip(f["normal"] @ fs[others[0]]["normal"], -1, 1))
            worn.append(np.degrees(np.arccos(cos)) > materials[f["material"]]["angle"])
        f["worn"] = worn


# ------------------------------------------------------------------ paint


def _mirror(x: np.ndarray, n: int) -> tuple[np.ndarray, np.ndarray]:
    """Coordinates folded back and forth across a picture n wide, and
    whether each is mirrored."""
    m = np.mod(x, 2 * n)
    flip = m >= n
    return np.where(flip, 2 * n - 1 - m, m), flip


def _sample(img: np.ndarray, sx: np.ndarray, sy: np.ndarray) -> np.ndarray:
    return cv2.remap(img, sx.astype(np.float32), sy.astype(np.float32), cv2.INTER_CUBIC,
                     borderMode=cv2.BORDER_REFLECT)


def _projection(f: dict, P: np.ndarray, ch: block.Chart, src_shape, density: float, seed: int):
    """Source texel coordinates (sx, sy) for points P on facet f, and the
    3D directions the source's x and its rows run along there."""
    n = f["normal"]
    proj = f["proj"]
    H, W = src_shape
    # a ring's or band's end faces its axis: drawn flat, not wound round it
    if (proj == "cylX" and abs(n[0]) > 0.7) or (proj == "cylY" and abs(n[1]) > 0.7):
        proj = "tri"
    if proj == "tri":
        ax = int(np.argmax(np.abs(n)))
        i, j = [(2, 1), (0, 2), (0, 1)][ax]
        s, t = P[:, i], -P[:, j]
        S, T = np.eye(3)[i], -np.eye(3)[j]
        off = (37.0 * ax, 11.0 * ax)
    elif proj == "cylX":
        r = np.hypot(P[:, 1], P[:, 2])
        s = np.arctan2(P[:, 2], P[:, 1]) * 1.4
        t = P[:, 0]
        c = f["poly"].mean(0)
        S, T = _unit([0, -c[2], c[1]]), np.array([1.0, 0, 0])
        off = (0.0, 0.0)
        del r
    elif proj == "cylY":
        s = np.arctan2(P[:, 0], P[:, 2]) * 0.6
        t = -P[:, 1]
        c = f["poly"].mean(0)
        S, T = _unit([c[2], 0, -c[0]]), np.array([0, -1.0, 0])
        off = (0.0, 0.0)
    else:  # gem: the whole top on the facet, kept to its proportions, centred
        a = (P - ch.origin) @ ch.u
        b = (P - ch.origin) @ ch.v
        ea, eb = ch.extent
        k = min(W / ea, H / eb) * 0.92
        sx = W / 2 + (a - ea / 2) * k
        sy = H / 2 - (b - eb / 2) * k
        return sx, sy, ch.u, -ch.v, np.zeros_like(sx, bool), np.zeros_like(sx, bool)
    S = S - (S @ n) * n
    T = T - (T @ n) * n
    S = _unit(S) if np.linalg.norm(S) > 1e-6 else np.cross(n, T)
    T = _unit(T) if np.linalg.norm(T) > 1e-6 else np.cross(S, n)
    rng = np.random.default_rng(seed)
    ox, oy = rng.uniform(0, W) + off[0], rng.uniform(0, H) + off[1]
    sx, fx = _mirror(s * density + ox, W)
    sy, fy = _mirror(t * density + oy, H)
    return sx, sy, S, T, fx, fy


def load_top(spec: dict) -> dict[str, np.ndarray]:
    """A material's source maps: a game slab's top (cropped to `rows` of
    it), recoloured to `recolour` (its light and dark kept) when given, or
    a plain colour (`plain`, with a faint mottle) for the avatar's skin."""
    if "plain" in spec:
        n = 256
        rng = np.random.default_rng(7)
        mottle = cv2.GaussianBlur(rng.normal(0, 1, (n, n)).astype(np.float32), (0, 0), 9)
        mottle = mottle / (np.abs(mottle).max() + 1e-6)
        colour = np.clip(np.array(spec["plain"], np.float32) * (1 + 0.035 * mottle[..., None]), 0, 1)
        return {"Color": colour, "Normal": np.dstack([np.full((n, n), 0.5, np.float32)] * 2 + [np.ones((n, n), np.float32)]),
                "Roughness": np.full((n, n), spec.get("roughness", 0.55), np.float32)}
    top = cubepaint.slab_top(spec["slab"])
    rows = int(round(top["Color"].shape[0] * spec.get("rows", 1.0)))
    top = {k: np.ascontiguousarray(v[:rows]) for k, v in top.items()}
    if "recolour" in spec:
        c = top["Color"]
        lum = c @ np.array([0.2126, 0.7152, 0.0722], np.float32)
        rel = (lum / max(float(lum.mean()), 1e-3)) ** spec.get("contrast", 1.0)
        top["Color"] = np.clip(np.array(spec["recolour"], np.float32) * rel[..., None], 0, 1)
    if "roughness" in spec:
        top["Roughness"] = np.clip(top["Roughness"] * 0 + spec["roughness"]
                                   + (top["Roughness"] - top["Roughness"].mean()) * 0.5, 0.04, 1)
    return top


def paint_hammer(fs: list[dict], cs: list[block.Chart]) -> dict[str, np.ndarray]:
    return paint(fs, cs, MATERIALS, HAMMER_ATLAS)


def paint(fs: list[dict], cs: list[block.Chart], materials: dict, A: int, after=None) -> dict[str, np.ndarray]:
    """Every facet's chart painted from its material's source maps, with
    the cube edge wear; `after(f, P, colour, rough)` may repaint a facet
    (the avatar's face)."""
    tops = {m: load_top(spec) for m, spec in materials.items()}
    colour = np.zeros((A, A, 3), np.float32)
    normal = np.zeros((A, A, 3), np.float32)
    normal[..., 2] = 1
    rough = np.ones((A, A), np.float32)
    metal = np.zeros((A, A), np.float32)
    pad = block.GUTTER // 2
    for idx, (f, ch) in enumerate(zip(fs, cs)):
        spec = materials[f["material"]]
        top = tops[f["material"]]
        w = cubepaint.WEAR[spec["kind"]]
        x0, y0, cw, chh = ch.rect
        X, Y = np.meshgrid(np.arange(x0 - pad, x0 + cw + pad), np.arange(y0 - pad, y0 + chh + pad))
        X, Y = np.clip(X, 0, A - 1), np.clip(Y, 0, A - 1)
        a = (X.ravel() - x0 + 0.5) / ch.rho
        b = ch.extent[1] - (Y.ravel() - y0 + 0.5) / ch.rho
        P = ch.origin + a[:, None] * ch.u + b[:, None] * ch.v
        H, W = top["Color"].shape[:2]
        sx, sy, S, T, fx, fy = _projection(f, P, ch, (H, W), spec["density"], 1000 + f["solid"])
        shape = X.shape
        sx2, sy2 = sx.reshape(shape), sy.reshape(shape)
        c = _sample(top["Color"], sx2, sy2).reshape(-1, 3)
        nm = _sample(top["Normal"], sx2, sy2).reshape(-1, 3) * 2 - 1
        nm[:, 0] = np.where(fx, -nm[:, 0], nm[:, 0])
        nm[:, 1] = np.where(fy, -nm[:, 1], nm[:, 1])
        r = _sample(top["Roughness"], sx2, sy2).reshape(-1)
        m = np.full(len(r), spec["metal"], np.float32)
        # wear in from the worn edges (cubepaint's, in grip widths)
        poly = f["poly"]
        g = np.full(len(P), 9.0)
        for k, wk in enumerate(f["worn"]):
            if wk:
                g = np.minimum(g, nail._segdist(P, poly[k], poly[(k + 1) % len(poly)]))
        reach = max(spec["reach"], 1e-4) * (0.45 + 1.1 * cubepaint.fbm(P, 1.3, f["solid"]))
        wear = cubepaint.smooth(reach, reach * 0.35, g) * (0.65 + 0.35 * cubepaint.fbm(P, 6.0, 5 + f["solid"]))
        if spec["reach"] <= 0:
            wear = np.zeros_like(wear)
        band = cubepaint.smooth(reach * 0.9, reach * 1.6, g) * cubepaint.smooth(reach * 3.2, reach * 1.8, g)
        grime = w["grime"] * band * (0.5 + cubepaint.fbm(P, 3.0, 23 + f["solid"], 2))
        c = c * (1 - grime[:, None])
        c = c + (cubepaint.worn(c[None], w)[0] - c) * wear[:, None]
        r = np.clip(r * spec.get("polish", 1.0) + w["rough"] * wear, 0.04, 1)
        m = np.clip(m + w["metal"] * wear * (m > 0.2), 0, 1)
        if after is not None:
            c, r = after(f, P, c, r)
        sl_x = nm[:, 0] / np.maximum(nm[:, 2], 0.2) * (1 - 0.6 * wear)
        sl_y = nm[:, 1] / np.maximum(nm[:, 2], 0.2) * (1 - 0.6 * wear)
        n3 = sl_x[:, None] * S + sl_y[:, None] * (-T) + f["normal"]
        n3 /= np.linalg.norm(n3, axis=1, keepdims=True)
        nt = np.stack([n3 @ ch.u, n3 @ ch.v, n3 @ f["normal"]], -1)
        colour[Y, X] = c.reshape(*shape, 3)
        normal[Y, X] = nt.reshape(*shape, 3)
        rough[Y, X] = r.reshape(shape)
        metal[Y, X] = m.reshape(shape)
        del idx
    orm = np.stack([np.ones_like(rough), rough, metal], -1)
    return {"Color": colour, "Normal": normal * 0.5 + 0.5, "ORM": orm}


# ------------------------------------------------------------------ export


def _tris(poly: np.ndarray) -> np.ndarray:
    return np.array([[poly[0], poly[i], poly[i + 1]] for i in range(1, len(poly) - 1)])


def _mesh(tris: np.ndarray, uvs: np.ndarray, parts: list[int]) -> dict:
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    n /= np.linalg.norm(n, axis=1, keepdims=True)
    return {
        "position": np.round(tris.reshape(-1), 5).tolist(),
        "normal": np.round(np.repeat(n, 3, 0).reshape(-1), 5).tolist(),
        "uv": np.round(uvs.reshape(-1), 6).tolist(),
        "part": [int(p) for p in parts for _ in range(3)],
    }


def main() -> None:
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    meshes = {}
    # the game's nail and slab block first, on their own 1024 layouts
    fs, cs, _ = nail.build()
    for name in nail.NAMES:
        tris, uvs = [], []
        for f, ch in zip(fs, cs):
            if f["mesh"] == name:
                t = _tris(ch.poly)
                tris.append(t)
                uvs.append(ch.uv(t.reshape(-1, 3)).reshape(-1, 3, 2))
        tris, uvs = np.concatenate(tris), np.concatenate(uvs)
        meshes[name] = _mesh(tris, uvs, [20] * len(tris))
    bcs, _ = block.build()
    tris, uvs, _ = block.triangles(bcs, "Block")
    meshes["Slab"] = _mesh(tris, uvs, [30] * len(tris))
    slab = json.loads((SLABS / "slabs.json").read_text())["amethyst"]
    meshes["Slab"]["scale"] = [float(slab.get("scale", 1.0)), 1.0, 1.0]
    meshes["Slab"]["size"] = block.SIZE.tolist()
    # the hammer on its own 2048 atlas
    block.ATLAS = HAMMER_ATLAS
    hf = hammer_facets()
    hcs = [block._chart(f"h{k}", f["poly"], normal=f["normal"]) for k, f in enumerate(hf)]
    # _chart may reverse a polygon to match its normal: keep the facet's in step
    for f, ch in zip(hf, hcs):
        f["poly"] = ch.poly
    worn_edges(hf)
    block.pack(hcs)
    part_ids = {"head": 1, "band": 2, "ring": 3, "collar": 4, "grip": 5, "pommel": 6}
    tris, uvs, parts = [], [], []
    for f, ch in zip(hf, hcs):
        t = _tris(ch.poly)
        tris.append(t)
        uvs.append(ch.uv(t.reshape(-1, 3)).reshape(-1, 3, 2))
        parts += [part_ids[f["part"]] * 10 + (f["solid"] % 10)] * len(t)
    meshes["Hammer"] = _mesh(np.concatenate(tris), np.concatenate(uvs), parts)
    maps = paint_hammer(hf, hcs)
    for k, v in maps.items():
        Image.fromarray((np.clip(v, 0, 1) * 255 + 0.5).astype(np.uint8)).save(out / f"Hammer_{k}.png")
    (out / "meshes.json").write_text(json.dumps(meshes))
    print(f"hammer: {len(hf)} facets, {len(meshes['Hammer']['position']) // 9} triangles; wrote {out}")


if __name__ == "__main__":
    main()
