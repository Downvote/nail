"""The nail as two meshes, its head and its shank, painted like the slabs
(request: "Add suitable texture and edge weathering to the nail too based
on the similar style").

The shape is the one Client.Controllers.StationRenderer builds out of parts
(nailPieces), with the same sizes: a faceted octagonal head (a flat top
facet, a bevelled rim, upright sides, an underside tapering in to the
shank), a flat of it facing the camera, on a square shank turned corner-on
to the camera that tapers down to a pyramid point. Positions are studs in
the nail's own frame: Y up the nail from the shank's top (where the head's
underside meets it), the camera on +Z. The head and the shank are separate
meshes because a snapped nail loses its head; the shank has a cap on top
for that, painted as a fresh break.

Every flat facet is a chart on one 1024 atlas (tools/slabs/block.py packs
it), and the maps are painted from where each texel is on the nail, so the
paint runs on across the seams:

  steel     a calm mid-grey (the part-built nail's), with broad, soft light
            and dark and a faint grain, nothing that reads as a line
  wear      its convex edges rubbed a little lighter than the steel, the
            head's top and rim (where the hammer lands) most, the underside
            least; the band widens, thins and breaks along each edge
            (WEAR_PX, noise), so it is never an even outline. Kept subtle
            (request: "the weathering on the nail is too bright, it should
            be subtle"): a shade over the steel, not bright bare metal, and
            only a touch shinier
  marks     the top facet polished at its middle and dented round by blows
  grime     dark, a little warm, where the head meets the shank, and a few
            soft round spots of rust on the underside and the shank
  no chips  bits knocked out of the rim, each with a dark lip, read as black
            notches under the edge, as on the slabs (removed from both)

    python3 tools/slabs/nail.py   # assets/maps/nail/Nail_*.png and tools/slabs/out/nail.png (a look)

tools/slabs/block.py exports the two meshes with the block's, as more
MeshParts of the same model, so the server's ImportFit works out their turn
with the block's (Server.Systems.SlabMeshes).
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(HERE))
import block  # noqa: E402

MAPS = ROOT / "assets" / "maps" / "nail"
NAMES = ("NailHead", "NailShank")

# StationRenderer's sizes (studs)
SHAFT_LENGTH = 3.4 * 0.55 + 0.5  # Config.NAIL_EXPOSED * NAIL_LOOK + 0.5
NECK_THICKNESS = 0.12
HEAD_THICKNESS = 0.2
HEAD_FLATS = 0.9
HEAD_SIDES = 0.11
TOP_FLATS = 0.62
NECK_FLATS = 0.6
SHANK_TOP = 0.4
SHANK_TIP = 0.3
POINT_LENGTH = 0.32
CAP_DROP = 0.002  # the shank's cap sits this far under the head's underside

# paint
STEEL = "#5F636B"  # a shade under the part-built nail's NAIL_COLOR: the bench light lifts it
BARE = "#878B94"  # rubbed: a shade over the steel (was a bright #B4B8C0)
BREAK = "#B4B8C0"  # a snapped shank's fresh break
WEAR_MIX = 0.7  # how far a fully worn texel goes toward BARE (was 0.9)
POLISH_MIX = 0.18  # and the polished middle of the top (was 0.3)
GRIME = "#4D4A47"
RUST = "#7A6250"
MOTTLE = 0.08  # of the lightness, broad
GRAIN = 0.02  # and fine
WEAR = {"top": 1.0, "rim": 1.0, "side": 0.75, "under": 0.35, "bottom": 0.3, "shank": 0.45,
        "point": 0.65, "cap": 0.6}
WEAR_PX = 0.035  # studs: how far in the rubbed band reaches at its widest (was 0.05)
MARKS = 7
RUST_SPOTS = 9
# metalness: low, as a painted Metal part reads; a high one mirrors the
# bright sky and washes the nail out (rubbed edges a little more)
METAL = 0.25


def _unit(v):
    v = np.asarray(v, float)
    return v / np.linalg.norm(v)


def _octagon(flats: float, y: float) -> np.ndarray:
    """Its corners, a flat facing +Z, anticlockwise seen from above."""
    r = flats / 2 / np.cos(np.pi / 8)
    a = np.pi / 8 + np.arange(8) * np.pi / 4
    return np.stack([r * np.sin(a), np.full(8, y), r * np.cos(a)], -1)[::-1]


def _square(side: float, y: float) -> np.ndarray:
    """Corner-on: its corners on the X and Z axes."""
    r = side / np.sqrt(2)
    return np.array([[0, y, r], [r, y, 0], [0, y, -r], [-r, y, 0]])[::-1]


def _outward(poly: np.ndarray, inside: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    n = np.zeros(3)
    for i in range(len(poly)):
        n += np.cross(poly[i], poly[(i + 1) % len(poly)])
    if n @ (poly.mean(0) - inside) < 0:
        poly, n = poly[::-1], -n
    return poly, _unit(n)


def facets() -> list[dict]:
    """Every flat facet: mesh, group, polygon (outward), its normal, and
    which of its edges are worn (False where it meets the other mesh)."""
    out = []

    def add(mesh, group, poly, inside, worn=None):
        poly, n = _outward(np.asarray(poly, float), np.asarray(inside, float))
        k = len(poly)
        out.append({"mesh": mesh, "group": group, "poly": poly, "normal": n,
                    "worn": worn(poly) if worn else [True] * k})

    y0, y1 = 0.0, NECK_THICKNESS
    y2, y3 = y1 + HEAD_SIDES, y1 + HEAD_THICKNESS
    neck, base = _octagon(NECK_FLATS, y0), _octagon(HEAD_FLATS, y1)
    shoulder, top = _octagon(HEAD_FLATS, y2), _octagon(TOP_FLATS, y3)
    axis = lambda y: np.array([0.0, y, 0.0])  # noqa: E731
    for i in range(8):
        j = (i + 1) % 8
        add("NailHead", "under", [neck[i], neck[j], base[j], base[i]], axis(y1 / 2))
        add("NailHead", "side", [base[i], base[j], shoulder[j], shoulder[i]], axis((y1 + y2) / 2))
        add("NailHead", "rim", [shoulder[i], shoulder[j], top[j], top[i]], axis((y2 + y3) / 2))
    add("NailHead", "top", top, axis(y3 - 0.1))
    add("NailHead", "bottom", neck, axis(0.05))

    body = SHAFT_LENGTH - POINT_LENGTH
    sq0, sq1 = _square(SHANK_TOP, y0), _square(SHANK_TIP, -body)
    apex = np.array([0.0, -SHAFT_LENGTH, 0.0])

    def under_head(poly):  # the edge along the head's underside is hidden in the grime
        return [not (abs(poly[i][1]) < 1e-9 and abs(poly[(i + 1) % len(poly)][1]) < 1e-9)
                for i in range(len(poly))]

    for i in range(4):
        j = (i + 1) % 4
        add("NailShank", "shank", [sq0[i], sq0[j], sq1[j], sq1[i]], axis(-body / 2), under_head)
        add("NailShank", "point", [sq1[i], sq1[j], apex], axis(-body - POINT_LENGTH / 3))
    add("NailShank", "cap", _square(SHANK_TOP, -CAP_DROP), axis(-0.1))
    return out


def build() -> tuple[list[dict], list[block.Chart], float]:
    fs = facets()
    cs = [block._chart(f"{f['group']}{k}", f["poly"], normal=f["normal"]) for k, f in enumerate(fs)]
    rho = block.pack(cs)
    return fs, cs, rho


def records(name: str):
    """The mesh `name` (NailHead or NailShank) as FBX triangle records."""
    fs, cs, _ = build()
    ps, uvs = [], []
    for f, ch in zip(fs, cs):
        if f["mesh"] != name:
            continue
        tri = block._fan(ch.poly)
        ps.append(tri)
        uvs.append(ch.uv(tri.reshape(-1, 3)).reshape(-1, 3, 2))
    return block.records(np.concatenate(ps), np.concatenate(uvs))


# ------------------------------------------------------------------ noise


def _hash(ix, iy, iz, seed):
    h = (ix * 73856093) ^ (iy * 19349663) ^ (iz * 83492791) ^ (seed * 2654435761)
    h = (h ^ (h >> 13)) * 1274126177
    return ((h ^ (h >> 16)) & 0xFFFFFF) / float(0xFFFFFF)


def noise(p: np.ndarray, scale: float, seed: int) -> np.ndarray:
    """Smooth value noise (0..1) at points p (k, 3), cells 1/scale studs."""
    q = p * scale + seed * 17.123
    i = np.floor(q).astype(np.int64)
    f = q - i
    f = f * f * (3 - 2 * f)
    out = 0.0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                w = ((f[:, 0] if dx else 1 - f[:, 0]) * (f[:, 1] if dy else 1 - f[:, 1])
                     * (f[:, 2] if dz else 1 - f[:, 2]))
                out = out + w * _hash(i[:, 0] + dx, i[:, 1] + dy, i[:, 2] + dz, seed)
    return out


def fbm(p: np.ndarray, scale: float, seed: int, octaves: int = 3) -> np.ndarray:
    total, amp, norm = 0.0, 1.0, 0.0
    for o in range(octaves):
        total = total + amp * noise(p, scale * 2 ** o, seed + 31 * o)
        norm += amp
        amp *= 0.5
    return total / norm


def _smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def _hexlin(h: str) -> np.ndarray:
    return np.array([int(h[i:i + 2], 16) for i in (1, 3, 5)], float) / 255


def _segdist(p: np.ndarray, a: np.ndarray, b: np.ndarray) -> np.ndarray:
    ab = b - a
    t = np.clip(((p - a) @ ab) / (ab @ ab), 0, 1)
    return np.linalg.norm(p - (a + t[:, None] * ab), axis=1)


# ------------------------------------------------------------------ paint


def _spots(rng, fs, groups, count, rmin, rmax):
    """Round spots: centres on facets of these groups, and radii."""
    pool = [f for f in fs if f["group"] in groups]
    out = []
    for _ in range(count):
        f = pool[rng.integers(len(pool))]
        poly = f["poly"]
        w = rng.dirichlet(np.ones(len(poly)))
        out.append((w @ poly, rng.uniform(rmin, rmax)))
    return out


def paint() -> dict[str, np.ndarray]:
    fs, cs, rho = build()
    A = block.ATLAS
    rng = np.random.default_rng(1729)
    marks = [(c * np.array([0.75, 1, 0.75]) + np.array([0, 0, 0]), r)
             for c, r in _spots(rng, fs, ("top",), MARKS, 0.035, 0.07)]
    rust = _spots(rng, fs, ("under", "shank", "bottom"), RUST_SPOTS, 0.05, 0.13)
    top_y = NECK_THICKNESS + HEAD_THICKNESS

    colour = np.zeros((A, A, 3))
    height = np.zeros((A, A))
    rough = np.full((A, A), 0.6)
    metal = np.full((A, A), METAL)
    steel, bare, broken, grime_c, rust_c = (_hexlin(c) for c in (STEEL, BARE, BREAK, GRIME, RUST))
    pad = block.GUTTER // 2
    for f, ch in zip(fs, cs):
        x0, y0, w, h = ch.rect
        X, Y = np.meshgrid(np.arange(x0 - pad, x0 + w + pad), np.arange(y0 - pad, y0 + h + pad))
        X, Y = np.clip(X, 0, A - 1), np.clip(Y, 0, A - 1)
        a = (X.ravel() - x0 + 0.5) / ch.rho
        b = ch.extent[1] - (Y.ravel() - y0 + 0.5) / ch.rho
        p = ch.origin + a[:, None] * ch.u + b[:, None] * ch.v
        g = f["group"]
        # steel, calm
        L = 1 + MOTTLE * (2 * fbm(p, 2.5, 1) - 1) + GRAIN * (2 * noise(p, 40.0, 2) - 1)
        c = steel[None, :] * L[:, None]
        c = c * (1 + 0.015 * (2 * noise(p, 3.0, 3) - 1))[:, None] * np.array([1.0, 1.0, 1.02])
        hh = 0.0004 * (noise(p, 60.0, 4) - 0.5)
        # worn edges: a band that widens, thins and breaks along each edge
        wear = np.zeros(len(p))
        reach = WEAR_PX * np.clip(2.6 * (fbm(p, 7.0, 5) - 0.4), 0, 1.3)
        ragged = 0.012 * (fbm(p, 60.0, 12, 2) - 0.5)
        poly = ch.poly
        for k in range(len(poly)):
            if not f["worn"][k]:
                continue
            d = _segdist(p, poly[k], poly[(k + 1) % len(poly)]) + ragged
            wear = np.maximum(wear, 1 - _smooth(0.0, np.maximum(reach, 1e-4), d))
            hh = hh - 0.004 * (1 - _smooth(0.0, 0.03, d)) ** 2  # the edge rounded off
        wear *= WEAR[g] * (0.7 + 0.3 * noise(p, 30.0, 6))
        # the top: polished at its middle, dented round by blows
        polish = np.zeros(len(p))
        if g in ("top", "rim"):
            r = np.hypot(p[:, 0], p[:, 2])
            polish = np.exp(-(r / 0.24) ** 2) * (1.0 if g == "top" else 0.4)
            for mc, mr in marks:
                dd = np.linalg.norm(p - np.array([mc[0], top_y, mc[2]]), axis=1) / mr
                dent = np.clip(1 - dd * dd, 0, 1) ** 2
                hh = hh - 0.006 * dent
                c = c * (1 - 0.06 * dent)[:, None]
        # grime where the head meets the shank, and round rust spots
        if g == "shank":
            grime = 1 - _smooth(0.0, 0.3, -p[:, 1])
        elif g in ("under", "bottom"):
            grime = 1 - _smooth(0.0, 0.16, np.hypot(p[:, 0], p[:, 2]) - SHANK_TOP * 0.6)
            grime = np.maximum(grime, 0.35)
        elif g == "point":
            grime = np.full(len(p), 0.25)
        else:
            grime = np.zeros(len(p))
        grime = grime * (0.75 + 0.25 * fbm(p, 6.0, 7))
        spot = np.zeros(len(p))
        for rc, rr in rust:
            dd = np.linalg.norm(p - rc, axis=1) / rr
            spot = np.maximum(spot, _smooth(1.0, 0.35, dd) * (0.6 + 0.4 * noise(p, 25.0, 8)))
        spot *= 0.55
        if g == "cap":  # a fresh break: bright, rough, no grime
            c = broken[None, :] * (0.92 + 0.06 * noise(p, 50.0, 9))[:, None]
            grime, spot = grime * 0, spot * 0
            hh = hh + 0.002 * (noise(p, 80.0, 10) - 0.5)
        # mix
        c = c + (bare - c) * (WEAR_MIX * wear + POLISH_MIX * polish)[:, None]
        c = c + (grime_c - c) * (0.55 * grime)[:, None]
        c = c + (rust_c - c) * spot[:, None]
        # rubbed steel only a touch smoother and shinier (it was 0.22 / 0.16
        # smoother and 0.35 / 0.2 more metal, which caught the sky brightly)
        rg = 0.6 + 0.04 * (fbm(p, 5.0, 11) - 0.5) - 0.1 * wear - 0.08 * polish + 0.12 * grime + 0.15 * spot
        mt = METAL + 0.12 * wear + 0.08 * polish - 0.15 * grime - 0.2 * spot
        sl = (Y.ravel(), X.ravel())
        colour[sl] = np.clip(c, 0, 1)
        height[sl] = hh
        rough[sl] = np.clip(rg, 0.2, 0.95)
        metal[sl] = np.clip(mt, 0, 1)
    # normals from the height (studs), per texel at the packing density:
    # image right is +u, image up is +v (OpenGL style), as the block's
    s = 1.0 / rho
    gy, gx = np.gradient(height, s)
    n = np.stack([-gx, gy, np.ones_like(height)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return {"Color": colour, "Normal": n * 0.5 + 0.5, "Roughness": rough, "Metalness": metal}


def save(maps: dict[str, np.ndarray]) -> None:
    from PIL import Image

    MAPS.mkdir(parents=True, exist_ok=True)
    for k, a in maps.items():
        u8 = (np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8)
        Image.fromarray(u8, "RGB" if u8.ndim == 3 else "L").save(MAPS / f"Nail_{k}.png", optimize=True)


def main() -> None:
    fs, cs, rho = build()
    maps = paint()
    save(maps)
    from PIL import Image

    (HERE / "out").mkdir(exist_ok=True)
    Image.fromarray((np.clip(maps["Color"], 0, 1) * 255 + 0.5).astype(np.uint8)).save(HERE / "out" / "nail.png")
    tris = {name: len(records(name)) for name in NAMES}
    print(f"{len(fs)} facets at {rho:.0f} texels/stud; " + ", ".join(f"{k} {v} tris" for k, v in tris.items()))


if __name__ == "__main__":
    main()
