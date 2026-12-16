#!/usr/bin/env python3
"""Each Meshy slab's paint fitted onto the game's block.

Request: "Try fitting every meshy model's texture onto our slab, using the
texture's bevelled edges as guidelines. You can modify them if required
too".

Every Meshy slab (tray_split.py; its copy with the name painted off, or
its cleaned copy, where there is one, as tray_sheets.entries() picks) has
its colour, normal and metallic-roughness maps on a box layout: the top
seen from above (every face that looks more up than sideways, so the
picture's edge is where the slab's bevel turns past 45 degrees), its two
long sides, its ends and its underside. This carries them onto the
block's own layout (block.py), texel by texel, so the block wears the
Meshy slab's paint:

- the top, nine-slice: the painted bevel along each edge of the Meshy top
  (found in the picture: the band from the top's edge in to where the
  colour settles to the top's own; where nothing is painted there, the
  band where the surface still slopes) keeps its width in studs and lies
  along the block's edge, out to the middle of the block's chamfer. Only
  what lies inside the bands is squeezed onto the block's top (the Meshy
  tops are 3.9 to 7.9 studs deep, the block's 3.28; their length is the
  block's already). Each row and column of the Meshy top is stretched to
  its own edges, so a ragged edge lines up with the block's straight one;
- the long sides, the ends and the breaks: the top's paint folded over
  the edge, a texel as far in from the edge on the top as it is down the
  side (mirrored), so the bevel's paint wraps round the block's edge
  evenly and the side carries on from the top without a seam. The Meshy
  slabs' own sides are not used: they were painted from above, and their
  paint runs in streaks down them (the look "some materials have sides
  that drag down" asked to be rid of). A break shows the paint just
  beside the cut, as a cut through the material would;
- the underside: the top's paint again, as seen through from below (the
  Meshy undersides lay on the tray and were never painted).

The normal map's own bumps are carried over, read in each chart's axes
(not in the Meshy faces' own, which lie at many small tilts: those facets
would show on the block's flat top), and the squeeze does not steepen
them; the block's edges are rounded by the edge wear below. Colours are
kept as Meshy painted them (as tray_split.py keeps them). The block then
gets the edge wear every slab has (sheetpaint.weather, by the material's
kind), as asked for every slab retexture ("Remember to keep the edge
weathering for the slab retexturing").

    python3 tools/slabs/meshy_fit.py [material ...] [--jobs N]

Writes assets/maps/meshy_slabs/Slab<Name>_{Color,Normal,Roughness}.png
(and _Metalness where the slab has metal), a lit review tile of each in
review/, its Meshy top with the guidelines drawn in guides/, and fit.json:
each slab's source, its bevel bands and how they were found. The maps are
made from the Meshy slabs, which are not kept in git; nor are these.

Six Meshy slabs came out as thin strips (0.35 or 0.63 studs deep, where
the rest are 3.9 to 7.9): stretched to the block's 3.28 they smear into
streaks. They are left out (SHALLOW) and listed in fit.json with
"left_out"; those materials keep the game's own slab paint.
"""

from __future__ import annotations

import json
import sys
import time
import zlib
from multiprocessing import Pool
from pathlib import Path

import cv2
import numpy as np
from scipy import ndimage

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "maps"))

import block
import tray_sheets
import tray_split as ts

OUT = ROOT / "assets" / "maps" / "meshy_slabs"
HALF = block.SIZE / 2
MID = block.CHAMFER / 2
XO, YO, ZO = HALF - MID  # the chamfers' middles: where the Meshy top's picture stops
BAND_MOST = 0.4  # of the block's half depth: no bevel band wider
BAND_LEAST = 0.03  # studs
REACH = 1.2  # studs in from the edge searched for the painted band
CORE = 0.3  # of the top's size in from each edge: the top's own paint, past any band
SETTLE = 0.35  # the band ends where the colour is this far back from its peak to the top's own
FLAT = 0.94  # the surface's up component past which the top no longer slopes
PIECE_GAP = 0.15  # studs: gaps between pieces of a top closed up to this wide
METAL_LEAST = 0.02  # mean metalness under which no metalness map is written
SHALLOW = 1.0  # studs: a Meshy top shallower than this is left out (stretched past 3x it smears)


# ------------------------------------------------------------------ the source


def _raster(pix: np.ndarray, T: int) -> np.ndarray:
    """Which face covers each texel (-1: none); pix (F, 3, 2) in pixels."""
    who = np.full((T, T), -1, np.int64)
    for i in range(len(pix)):
        xs, ys = pix[i, :, 0], pix[i, :, 1]
        x0, x1 = max(int(np.floor(xs.min())) - 1, 0), min(int(np.ceil(xs.max())) + 1, T - 1)
        y0, y1 = max(int(np.floor(ys.min())) - 1, 0), min(int(np.ceil(ys.max())) + 1, T - 1)
        if x1 < x0 or y1 < y0:
            continue
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        d = (ys[1] - ys[2]) * (xs[0] - xs[2]) + (xs[2] - xs[1]) * (ys[0] - ys[2])
        if abs(d) < 1e-9:
            continue
        l0 = ((ys[1] - ys[2]) * (gx - xs[2]) + (xs[2] - xs[1]) * (gy - ys[2])) / d
        l1 = ((ys[2] - ys[0]) * (gx - xs[2]) + (xs[0] - xs[2]) * (gy - ys[2])) / d
        inside = (l0 >= 0) & (l1 >= 0) & (1 - l0 - l1 >= 0)
        who[y0:y1 + 1, x0:x1 + 1][inside] = i
    return who


def source(path: str) -> dict:
    """A Meshy slab's maps on its box layout, every texel off its faces
    filled from the nearest one on them: colour, its normal map (each
    face's own frame, tray_split.py), its faces' own up component,
    roughness and metalness."""
    import trimesh

    m = trimesh.load(path, force="mesh", process=False)
    v = np.asarray(m.vertices, np.float64)
    f = np.asarray(m.faces)
    uv = np.asarray(m.visual.uv, np.float64)
    lo, hi = v.min(0), v.max(0)
    mat = m.visual.material
    colour = np.asarray(mat.baseColorTexture.convert("RGB"), np.float32) / 255
    T = colour.shape[0]
    p, cuv = v[f], uv[f]
    pix = np.stack([cuv[..., 0] * T, (1 - cuv[..., 1]) * T], -1)
    who = _raster(pix, T)
    covered = who >= 0
    fi = np.where(covered, who, 0)
    _, _, n = ts.frames(p, cuv)
    if mat.normalTexture is not None:
        tn = np.asarray(mat.normalTexture.convert("RGB"), np.float32) / 127.5 - 1
    else:
        tn = np.zeros((T, T, 3), np.float32) + (0, 0, 1)
    tn[..., 2] = np.maximum(tn[..., 2], 0.05)
    tn /= np.maximum(np.linalg.norm(tn, axis=-1, keepdims=True), 1e-6)
    rf = 1.0 if mat.roughnessFactor is None else float(mat.roughnessFactor)
    mf = 1.0 if mat.metallicFactor is None else float(mat.metallicFactor)
    if mat.metallicRoughnessTexture is not None:
        mr = np.asarray(mat.metallicRoughnessTexture.convert("RGB"), np.float32) / 255
        rough, metal = mr[..., 1] * rf, mr[..., 2] * mf
    else:
        rough, metal = np.full((T, T), 0.8, np.float32), np.zeros((T, T), np.float32)
    _, (iy, ix) = ndimage.distance_transform_edt(~covered, return_indices=True)
    return {
        "size": hi - lo,
        "rects": ts.charts(hi - lo),
        "covered": covered,
        "colour": colour[iy, ix],
        "tn": tn[iy, ix].astype(np.float32),
        "up": n[fi][..., 1][iy, ix].astype(np.float32),
        "rough": rough[iy, ix].astype(np.float32),
        "metal": metal[iy, ix].astype(np.float32),
    }


# Each chart of the box layout: its axis (u along T, v up along B) and
# facing; a face's normal map is read in these, so the Meshy mesh's facets
# (its faces lie at many small tilts) do not come over, only its paint's
# own bumps
CHARTS = ("+y", "under")
AXES = {
    "+y": ((1, 0, 0), (0, 0, -1)),
    "under": ((-1, 0, 0), (0, 0, -1)),  # the top seen from below: mirrored across x
}


# ------------------------------------------------------------- the guidelines


def _rect(src: dict, chart: str) -> tuple[int, int, int, int, float]:
    x, y, w, h, s = src["rects"][chart]
    return int(round(x)), int(round(y)), int(round(w)), int(round(h)), float(s)


def _extent(first: np.ndarray, have: np.ndarray, inward: int) -> np.ndarray:
    """Per row (or column) edges, the gaps filled from their neighbours,
    smoothed but never out past the painted faces (inward: +1 where larger
    values lie inside, -1 where smaller do), so nothing is read from the
    fill beyond a chart's edge (it runs straight out from the edge, and
    would show as streaks) and a notch is followed, its rim straightened
    onto the block's edge with the rest."""
    idx = np.arange(len(first))
    raw = np.interp(idx, idx[have], first[have]) if have.any() else np.zeros(len(first))
    raw = ndimage.median_filter(raw, size=5, mode="nearest")
    if inward > 0:
        env = ndimage.maximum_filter1d(raw, 9, mode="nearest")
        return np.maximum(ndimage.gaussian_filter1d(env, 2.0, mode="nearest"), raw)
    env = ndimage.minimum_filter1d(raw, 9, mode="nearest")
    return np.minimum(ndimage.gaussian_filter1d(env, 2.0, mode="nearest"), raw)


def _top_mask(src: dict) -> np.ndarray:
    """The Meshy top's outline in its chart: every sizeable piece of it
    (a top can come in pieces, as bamboo's culms do), the gaps between
    them closed and its holes filled, then the largest part of that."""
    X, Y, W, H, s = _rect(src, "+y")
    cov = src["covered"][Y:Y + H, X:X + W]
    lab, k = ndimage.label(cov)
    if k > 1:
        sizes = ndimage.sum(cov, lab, range(1, k + 1))
        cov = np.isin(lab, 1 + np.nonzero(sizes >= 0.01 * W * H)[0])
        r = max(3, int(round(PIECE_GAP * s)))
        yy, xx = np.mgrid[-r:r + 1, -r:r + 1]
        cov = ndimage.binary_closing(np.pad(cov, r), structure=xx * xx + yy * yy <= r * r)[r:-r, r:-r]
    cov = ndimage.binary_fill_holes(cov)
    lab, k = ndimage.label(cov)
    if k > 1:
        cov = lab == 1 + int(np.argmax(ndimage.sum(cov, lab, range(1, k + 1))))
    return cov


def pieces(src: dict) -> float:
    """How much of the top's chart its largest single piece covers, of all
    that is covered there (1: one piece)."""
    X, Y, W, H, _ = _rect(src, "+y")
    cov = src["covered"][Y:Y + H, X:X + W]
    lab, k = ndimage.label(cov)
    if k <= 1:
        return 1.0
    return float(ndimage.sum(cov, lab, range(1, k + 1)).max() / max(cov.sum(), 1))


def _profiles(img: np.ndarray, mask: np.ndarray, side: str, reach: int) -> np.ndarray:
    """img's values (C channels) along lines in from one edge of the mask,
    one line per row (or column) in the middle 60 % of the top: (lines,
    reach, C)."""
    H, W = mask.shape
    if side in ("left", "right"):
        lines = np.nonzero(mask.any(1))[0]
    else:
        lines = np.nonzero(mask.any(0))[0]
    lines = lines[int(0.2 * len(lines)):int(0.8 * len(lines)) + 1]
    k = np.arange(reach)
    out = []
    for i in lines:
        if side == "left":
            j = np.argmax(mask[i]) + k
            pts = (np.full(reach, i), np.clip(j, 0, W - 1))
        elif side == "right":
            j = W - 1 - np.argmax(mask[i, ::-1]) - k
            pts = (np.full(reach, i), np.clip(j, 0, W - 1))
        elif side == "back":
            j = np.argmax(mask[:, i]) + k
            pts = (np.clip(j, 0, H - 1), np.full(reach, i))
        else:
            j = H - 1 - np.argmax(mask[::-1, i]) - k
            pts = (np.clip(j, 0, H - 1), np.full(reach, i))
        out.append(img[pts])
    return np.asarray(out)


def guides(src: dict) -> dict:
    """The Meshy top's edges (each row's and column's, in chart pixels) and
    the bevel band along each of its four edges (studs, and how found)."""
    X, Y, W, H, s = _rect(src, "+y")
    mask = _top_mask(src)
    rows, cols = mask.any(1), mask.any(0)
    L = _extent(np.argmax(mask, 1).astype(float), rows, 1)
    R = _extent((W - 1 - np.argmax(mask[:, ::-1], 1)).astype(float), rows, -1)
    B = _extent(np.argmax(mask, 0).astype(float), cols, 1)
    F = _extent((H - 1 - np.argmax(mask[::-1], 0)).astype(float), cols, -1)
    colour = src["colour"][Y:Y + H, X:X + W]
    up = src["up"][Y:Y + H, X:X + W]
    ys, xs = np.nonzero(mask)
    y0, y1, x0, x1 = ys.min(), ys.max(), xs.min(), xs.max()
    cy0, cy1 = int(y0 + CORE * (y1 - y0)), int(y1 - CORE * (y1 - y0))
    cx0, cx1 = int(x0 + CORE * (x1 - x0)), int(x1 - CORE * (x1 - x0))
    core = colour[cy0:cy1 + 1, cx0:cx1 + 1].reshape(-1, 3)
    own = np.median(core, 0)
    base = float(np.median(np.linalg.norm(core - own, axis=1)))
    bands = {}
    for side in ("left", "right", "back", "front"):
        span = (y1 - y0) if side in ("back", "front") else (x1 - x0)
        reach = int(max(4, min(REACH * s, 0.3 * span)))
        d = np.linalg.norm(_profiles(colour, mask, side, reach) - own, axis=-1)
        prof = ndimage.gaussian_filter1d(np.median(d, 0), 1.5)
        slope = np.median(_profiles(up[..., None], mask, side, reach)[..., 0], 0)
        flat = np.nonzero(slope > FLAT)[0]
        geo = int(flat[0]) if len(flat) else reach
        kp = int(np.argmax(prof))
        found = "slope"
        width = geo
        if prof[kp] > base + max(0.05, base):
            thr = base + SETTLE * (prof[kp] - base)
            calm = np.nonzero(prof[kp:] < thr)[0]
            width = kp + (int(calm[0]) if len(calm) else reach - kp)
            found = "paint"
        studs = float(np.clip(width / s, BAND_LEAST, BAND_MOST * ZO))
        bands[side] = {"studs": round(studs, 3), "found": found, "slope": round(geo / s, 3)}
    return {"L": L, "R": R, "B": B, "F": F, "bands": bands, "s": s, "own": own}


# -------------------------------------------------------------------- mapping


def _piece(t, lo, hi, a, b, mlo, mhi, ma, mb):
    """t in [lo, hi] (the block, studs) onto [mlo, mhi] (the Meshy chart,
    pixels): the first `a` studs onto the first `ma` pixels and the last
    `b` onto the last `mb` (the bevel bands, at their own size), the rest
    evenly between."""
    t = np.clip(t, lo, hi)
    room = np.maximum(mhi - mlo, 1.0)
    ma = np.minimum(ma, 0.45 * room)
    mb = np.minimum(mb, 0.45 * room)
    mid = mlo + ma + (t - lo - a) / max(hi - lo - a - b, 1e-6) * (room - ma - mb)
    out = np.where(t < lo + a, mlo + (t - lo) / max(a, 1e-6) * ma, mid)
    return np.where(t > hi - b, mhi - (hi - t) / max(b, 1e-6) * mb, out)


def top_px(g: dict, x, z):
    """Chart pixels (column, row) of the Meshy top for the block's top at
    (x, z): each axis nine-sliced on the extents of the row or column it
    lands in."""
    bd, s = g["bands"], g["s"]
    bl, br, bb, bf = (bd[k]["studs"] for k in ("left", "right", "back", "front"))
    look = lambda arr, at: np.interp(at, np.arange(len(arr)), arr)
    c = (np.clip(x, -XO, XO) + XO) / (2 * XO) * (np.median(g["R"]) - np.median(g["L"])) + np.median(g["L"])
    r = None
    for _ in range(2):
        r = _piece(z, -ZO, ZO, bb, bf, look(g["B"], c), look(g["F"], c), bb * s, bf * s)
        c = _piece(x, -XO, XO, bl, br, look(g["L"], r), look(g["R"], r), bl * s, br * s)
    return c, r


def where(src: dict, g: dict, s) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """For every painted texel of the block (s, a uvbake Surface): the
    Meshy texture pixel (column, row) it takes, which chart (index in
    CHARTS) that is, and for a texel folded over from the top, the way out
    of the side it lies on (zero elsewhere)."""
    p, n = s.p, s.n
    x, y, z = p[:, 0], p[:, 1], p[:, 2]
    which = np.zeros(len(p), np.int64)
    fold = np.zeros((len(p), 3))

    fresh = (s.tag & block.FRESH) > 0
    bottom = ~fresh & (n[:, 1] < -0.9)
    top = ~fresh & ~bottom & (y >= YO) & (n[:, 1] > 0.3)
    rest = ~fresh & ~bottom & ~top
    end = rest & ((np.abs(x) - (HALF[0] - block.CHAMFER)) > (np.abs(z) - (HALF[2] - block.CHAMFER)))
    side = rest & ~end

    # the sides, the ends and the breaks: folded up over their edge onto
    # the top, as far in as they are down
    depth = np.maximum(YO - y, 0.0)
    xe, ze = x.copy(), z.copy()
    sz, sx = np.sign(z[side]), np.sign(x[end])
    ze[side] = sz * (ZO - depth[side])
    fold[side, 2] = sz
    xe[end] = sx * (XO - depth[end])
    fold[end, 0] = sx
    sb = np.sign(n[fresh, 0])  # breakL faces +x, on the left half
    xe[fresh] = -sb * depth[fresh]
    fold[fresh, 0] = sb

    # the underside: the top seen from below
    xe[bottom] = -x[bottom]
    which[bottom] = CHARTS.index("under")
    X, Y, _, _, _ = _rect(src, "+y")
    c, r = top_px(g, xe, ze)
    return X + c, Y + r, which, fold


# --------------------------------------------------------------------- paint

_SURF = None


def _surface():
    global _SURF
    if _SURF is None:
        cs, _ = block.build()
        p, uv, tags = block.triangles(cs, "paint")
        from uvbake import bake

        _SURF = (cs, bake(p, uv, block.ATLAS, tags))
    return _SURF


def stem(name: str) -> str:
    return "Slab" + name[0].upper() + name[1:]


def fit(entry: dict) -> dict:
    """One material's maps on the block, from its Meshy slab."""
    import more  # noqa: F401  (registers the recipes sheetpaint's import needs)
    import sheet70
    import sheetpaint
    from noise import Noise
    from paint import Out, finish, save

    t0 = time.time()
    name = entry["material"]
    cs, s = _surface()
    src = source(entry["path"])
    if src["size"][2] < SHALLOW:
        for old in [*OUT.glob(f"Slab{name[0].upper()}{name[1:]}_*.png"),
                    OUT / "review" / f"{name}.jpg", OUT / "guides" / f"{name}.jpg"]:
            old.unlink(missing_ok=True)
        print(f"{name}: left out, its Meshy top is {src['size'][2]:.2f} studs deep", flush=True)
        return {
            "material": name,
            "source": str(Path(entry["path"]).relative_to(HERE)),
            "far": entry.get("far", False),
            "maps": [],
            "left_out": f"Meshy top {src['size'][2]:.2f} studs deep",
            "meshy_size": [round(float(v), 3) for v in src["size"]],
        }
    g = guides(src)
    col, row, which, fold = where(src, g, s)
    mx = s.image(col, fill=0.0).astype(np.float32) - 0.5
    my = s.image(row, fill=0.0).astype(np.float32) - 0.5

    def take(img):
        out = cv2.remap(img, mx, my, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
        return s.sample(out)

    albedo = np.clip(take(src["colour"]), 0, 1).astype(np.float64)
    rough = np.clip(take(src["rough"]), 0.02, 1).astype(np.float64)
    metal = np.clip(take(src["metal"]), 0, 1).astype(np.float64)
    tn = take(src["tn"]).astype(np.float64)
    # the bump laid on the block's own surface: the chart's axes folded
    # over the edge with the paint (in from the edge on the top is down the
    # side), then turned into the surface (which they already lie in, but
    # on the chamfers)
    ax = np.array([AXES[c] for c in CHARTS], float)[which]  # (K, 2, 3)
    n = s.n
    upv = np.array([0.0, 1.0, 0.0])
    a0 = (ax[:, 0] * fold).sum(1, keepdims=True)
    a1 = (ax[:, 1] * fold).sum(1, keepdims=True)
    ta = ax[:, 0] - a0 * fold + a0 * upv
    ba = ax[:, 1] - a1 * fold + a1 * upv
    tc = ta - (ta * n).sum(1, keepdims=True) * n
    bc = ba - (ba * n).sum(1, keepdims=True) * n
    tc /= np.maximum(np.linalg.norm(tc, axis=1, keepdims=True), 1e-9)
    bc /= np.maximum(np.linalg.norm(bc, axis=1, keepdims=True), 1e-9)
    obj = tn[:, 0:1] * tc + tn[:, 1:2] * bc + tn[:, 2:3] * n
    tu = s.t / np.maximum(np.linalg.norm(s.t, axis=1, keepdims=True), 1e-12)
    tv = s.b / np.maximum(np.linalg.norm(s.b, axis=1, keepdims=True), 1e-12)
    meshy = np.stack([(obj * tu).sum(1), (obj * tv).sum(1), (obj * n).sum(1)], 1)
    meshy[:, 2] = np.maximum(meshy[:, 2], 0.05)

    # the edge wear every slab has, then the maps as every slab's are made
    N = Noise(zlib.crc32(name.encode()))
    albedo, height, rough = sheetpaint.weather(s, N, albedo, np.zeros(len(albedo)), rough, sheet70.kind(name))
    maps = finish(s, Out(albedo, height, rough, metal), cavity=1.0)
    worn = maps["Normal"] * 2 - 1
    m = s.image(meshy, fill=0.0)
    m[~s.near] = (0.0, 0.0, 1.0)
    both = np.stack([m[..., 0] + worn[..., 0], m[..., 1] + worn[..., 1], m[..., 2] * worn[..., 2]], -1)
    both /= np.maximum(np.linalg.norm(both, axis=-1, keepdims=True), 1e-6)
    maps["Normal"] = both * 0.5 + 0.5
    if float(metal.mean()) < METAL_LEAST:
        del maps["Metalness"]
    files = save(maps, OUT, stem(name))
    review(maps, cs, OUT / "review" / f"{name}.jpg")
    guide_image(src, g, OUT / "guides" / f"{name}.jpg")
    print(f"{name}: {time.time() - t0:.1f}s  bands " + " ".join(
        f"{k[0]}{v['studs']:.2f}{'p' if v['found'] == 'paint' else 's'}" for k, v in g["bands"].items()), flush=True)
    return {
        "material": name,
        "source": str(Path(entry["path"]).relative_to(HERE)),
        "far": entry.get("far", False),
        "maps": sorted(files),
        "bands": g["bands"],
        "meshy_size": [round(float(v), 3) for v in src["size"]],
        "top_pieces": round(pieces(src), 3),
    }


def review(maps: dict, cs, path: Path) -> None:
    """The top, the front and an end, lit, stacked."""
    from paint import lit

    full = dict(maps)
    full.setdefault("Metalness", np.zeros(maps["Roughness"].shape))
    img = (np.clip(lit(full), 0, 1) * 255).astype(np.uint8)
    by = {c.name: c for c in cs}

    def cut(n, w, h):
        x, y, cw, chh = by[n].rect
        return cv2.resize(img[y:y + chh, x:x + cw], (w, h), interpolation=cv2.INTER_AREA)

    top = cut("y+", 506, 205)
    chamfer = cut("cy+1z+1", 506, 6)
    front = cut("z+", 506, 20)
    tile = np.vstack([top, chamfer, front, np.zeros((4, 506, 3), np.uint8)])
    path.parent.mkdir(parents=True, exist_ok=True)
    cv2.imwrite(str(path), tile[..., ::-1], [cv2.IMWRITE_JPEG_QUALITY, 88])


def guide_image(src: dict, g: dict, path: Path) -> None:
    """The Meshy top with its edges (green) and the inner lines of its
    bevel bands (yellow: found in the paint; blue: where it stops
    sloping)."""
    X, Y, W, H, s = _rect(src, "+y")
    img = (src["colour"][Y:Y + H, X:X + W] * 255).astype(np.uint8)[..., ::-1].copy()
    rows, cols = np.arange(H), np.arange(W)
    for arr, axis in ((g["L"], 0), (g["R"], 0), (g["B"], 1), (g["F"], 1)):
        pts = np.stack([arr, rows], 1) if axis == 0 else np.stack([cols, arr], 1)
        cv2.polylines(img, [np.round(pts).astype(np.int32)], False, (0, 220, 0), 1)
    bd = g["bands"]
    for side, arr, axis, sign in (("left", g["L"], 0, 1), ("right", g["R"], 0, -1),
                                  ("back", g["B"], 1, 1), ("front", g["F"], 1, -1)):
        k = bd[side]["studs"] * s * sign
        pts = np.stack([arr + k, rows], 1) if axis == 0 else np.stack([cols, arr + k], 1)
        colour = (0, 230, 255) if bd[side]["found"] == "paint" else (255, 160, 0)
        cv2.polylines(img, [np.round(pts).astype(np.int32)], False, colour, 1)
    path.parent.mkdir(parents=True, exist_ok=True)
    cv2.imwrite(str(path), img, [cv2.IMWRITE_JPEG_QUALITY, 88])


def main() -> None:
    """--jobs=N workers (3); --resume skips slabs already in fit.json."""
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    jobs = next((int(a.split("=")[1]) for a in sys.argv[1:] if a.startswith("--jobs=")), 3)
    every = [e for e in tray_sheets.entries() if e["path"]]
    todo = [e for e in every if not args or e["material"] in args]
    missing = sorted(set(args) - {e["material"] for e in todo})
    if missing:
        print("no Meshy slab for:", " ".join(missing))
    OUT.mkdir(parents=True, exist_ok=True)
    index = OUT / "fit.json"
    done = json.loads(index.read_text()) if index.exists() else {}
    if "--resume" in sys.argv:
        todo = [e for e in todo if e["material"] not in done]

    def keep(r, k):
        done[r["material"]] = r
        if k % 20 == 19:
            index.write_text(json.dumps(done, indent=1, sort_keys=True) + "\n")

    if jobs > 1 and len(todo) > 1:
        with Pool(jobs) as pool:
            for k, r in enumerate(pool.imap_unordered(fit, todo)):
                keep(r, k)
    else:
        for k, e in enumerate(todo):
            keep(fit(e), k)
    index.write_text(json.dumps(done, indent=1, sort_keys=True) + "\n")
    out = sum(1 for r in done.values() if r.get("left_out"))
    print(f"{len(todo)} slabs fitted onto the block; {len(done)} in {index.relative_to(ROOT)}, {out} left out")


if __name__ == "__main__":
    main()
