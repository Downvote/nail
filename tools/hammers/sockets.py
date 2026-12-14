#!/usr/bin/env python3
"""Sockets for built hammers, and what the game needs to put a head of one
hammer on the handle of another.

A built hammer (src/shared/Logic/Build.luau) is drawn from three parts:
the head of its head material's hammer, the handle of its handle
material's hammer, and a socket where they meet: the socket on the Meshy
model of the sheet hammer the socket material's hammer was made from
(sheet_derive.py), wearing that material. This tool:

  measure   finds, for every hammer (out/meshy.json, out/meshy<k>.fbx),
            where its handle comes out of its head (the "seat"), the
            handle's axis and thickness there, and how far the handle
            reaches up inside its own head. Handles that reach far up get a
            trimmed copy, so they don't poke out of a smaller head.
  build     takes the sheet hammers' sockets from their Meshy models
            (sheet_remesh.socket_parts: most of the cup a core, which wears
            the socket material's slab look; a metal fitting only where
            Meshy painted gold or dark on its rims, ledges and gem settings;
            its round gems, lit in it), UV-maps them, bakes ambient occlusion and edge wear into the
            fitting's maps (a colour map per metal tier, made lighter and a
            little calmer and its blacks lifted, tools/maps/style.py,
            levels.py; shared normal, roughness and metalness), writes out/sockets.fbx and
            out/sockets.json, the maps to assets/maps/sockets, and preview
            renders (offline approximations) to out/sockets_preview.png.
  upload    sends the maps and the model to Roblox (as tools/hammers/
            upload.py does), then runs `write`.
  write     writes src/shared/SocketMesh.luau and the fittings'
            SurfaceAppearances, assets/sockets/*.model.json.

Hammer space as in Client.HammerModel: the origin is the middle of the
head, +X from the striking face to the back, +Z down the handle, +Y
sideways. A socket is scaled to go round a handle C0 / SCALE_GROW across at
the origin, its top at z = -TUCK; the game scales it to the handle it goes
round.

    python3 tools/hammers/sockets.py measure
    python3 tools/hammers/sockets.py build
    ROBLOX_API_KEY=... python3 tools/hammers/sockets.py upload --user-id 123
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import math
import os
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUT = HERE / "out"
MAPS = ROOT / "assets" / "maps" / "sockets"
LOOKS = ROOT / "assets" / "sockets"
MODULE = ROOT / "src" / "shared" / "SocketMesh.luau"
MEASURE = OUT / "sockets_measure.json"
SPEC = OUT / "sockets.json"
FBX = OUT / "sockets.fbx"
LEDGER = HERE / "uploaded.json"

sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "courtyard"))
sys.path.insert(0, str(HERE.parent / "maps"))
import fbxread  # noqa: E402
from levels import lift  # noqa: E402
from style import lighten  # noqa: E402

# ---------------------------------------------------------------------------
# Measuring the hammers
# ---------------------------------------------------------------------------
NECK = 0.2  # studs: the handle radius a socket is modelled for
NECK_MIN, NECK_MAX = 0.1, 0.42  # a measured neck is clamped to these
TRIM_AT = 0.3  # a handle reaching this far up inside its head gets a trimmed copy
TRIM_KEEP = 0.12  # how far up inside the head the trimmed copy still reaches


def load_meshes() -> tuple[dict, dict[str, np.ndarray]]:
    man = json.loads((OUT / "meshy.json").read_text())
    meshes: dict[str, np.ndarray] = {}
    for k in range(len(man["models"])):
        meshes.update(fbxread.read(OUT / f"meshy{k + 1}.fbx"))
    return man, meshes


def section(P: np.ndarray, z0: float) -> np.ndarray:
    """Where triangles P (T x 3 x 3) cross the plane z = z0."""
    pts = []
    for i, j in ((0, 1), (1, 2), (2, 0)):
        a, b = P[:, i], P[:, j]
        m = ((a[:, 2] - z0) * (b[:, 2] - z0) <= 0) & (np.abs(b[:, 2] - a[:, 2]) > 1e-9)
        if m.any():
            t = (z0 - a[m, 2]) / (b[m, 2] - a[m, 2])
            pts.append(a[m] + t[:, None] * (b[m] - a[m]))
    return np.concatenate(pts) if pts else np.zeros((0, 3))


def neck(P: np.ndarray, z0: float) -> tuple[float, float, float] | None:
    """The handle's centre and radius across z0: the middle of what it
    crosses there, and how far most of it lies from that middle (the
    occasional decoration sticking out doesn't count)."""
    q = section(P, z0)
    if len(q) < 6:
        return None
    cx, cy = float(np.median(q[:, 0])), float(np.median(q[:, 1]))
    d = np.hypot(q[:, 0] - cx, q[:, 1] - cy)
    return cx, cy, float(np.percentile(d, 55))


def lowest(P: np.ndarray, x: float, y: float) -> float | None:
    """The lowest (largest z) point where triangles P cross the vertical
    line through (x, y), or None if none do."""
    a, b, c = P[:, 0], P[:, 1], P[:, 2]
    d = (b[:, 1] - c[:, 1]) * (a[:, 0] - c[:, 0]) + (c[:, 0] - b[:, 0]) * (a[:, 1] - c[:, 1])
    ok = np.abs(d) > 1e-12
    d = np.where(ok, d, 1.0)
    l1 = ((b[:, 1] - c[:, 1]) * (x - c[:, 0]) + (c[:, 0] - b[:, 0]) * (y - c[:, 1])) / d
    l2 = ((c[:, 1] - a[:, 1]) * (x - c[:, 0]) + (a[:, 0] - c[:, 0]) * (y - c[:, 1])) / d
    l3 = 1 - l1 - l2
    inside = ok & (l1 >= 0) & (l2 >= 0) & (l3 >= 0)
    if not inside.any():
        return None
    z = l1 * a[:, 2] + l2 * b[:, 2] + l3 * c[:, 2]
    return float(z[inside].max())


def measure_one(h: dict, meshes: dict) -> dict:
    o = np.array(h["origin"], dtype=np.float64)
    head = meshes[h["head"]]["p"].astype(np.float64) - o
    handle = meshes[h["handle"]]["p"].astype(np.float64) - o
    hz = float(h["body"][3])
    zmax = float(handle[..., 2].max())
    # the axis: the middle of the shaft well down the handle, clear of any
    # collar or decoration near the head
    rows = [neck(handle, z) for z in np.linspace(2.0, 4.0, 5) if z < zmax - 0.3]
    rows = [r for r in rows if r]
    if rows:
        cx = float(np.median([r[0] for r in rows]))
        cy = float(np.median([r[1] for r in rows]))
        shaft = float(np.median([r[2] for r in rows]))
    else:
        cx, cy, shaft = 0.0, 0.0, NECK
    # the seat: the lowest point of the head round the handle's axis (a
    # head whose underside there hangs far below its block seats nearer it)
    # (rings of lines up through it: a head may have a hole where its own
    # handle went, so the lowest ring that hits wins; the block's
    # underside if none does)
    rings = []
    for k in (0.0, 0.7, 1.3, 2.0):
        hits = [lowest(head, cx + k * shaft * math.cos(a), cy + k * shaft * math.sin(a))
                for a in np.linspace(0, 2 * math.pi, 1 if k == 0 else 8, endpoint=False)]
        # (a line that only meets the head's top went up an open underside)
        hits = [z for z in hits if z is not None and z > hz - 0.35]
        if len(hits) * 2 >= (1 if k == 0 else 8):
            rings.append(float(np.median(hits)))
    seat = max(rings) if rings else hz
    seat = float(min(seat, hz + 0.25))
    # where a socket goes: under most of the head across a socket's width,
    # so a head bulging lower round its handle doesn't swallow it
    under = [lowest(head, cx + r_ * math.cos(a), cy + r_ * math.sin(a))
             for r_ in (0.12, 0.22, 0.30) for a in np.linspace(0, 2 * math.pi, 12, endpoint=False)]
    under = [z for z in under if z is not None and z > hz - 0.35]
    socket = float(np.clip(np.percentile(under, 75), seat, seat + 0.2)) if under else seat
    # how wide the handle is just under the seat, where a socket has to go
    # round it (most of it: the odd decoration sticking out doesn't count)
    reach = []
    for t in np.linspace(0.02, 0.3, 8):
        q = section(handle, seat + t)
        if len(q) >= 6:
            reach.append(float(np.percentile(np.hypot(q[:, 0] - cx, q[:, 1] - cy), 85)))
    collar = float(np.clip(max(reach) if reach else shaft, NECK_MIN, NECK_MAX))
    top = float(handle[..., 2].min())
    return {
        "id": h["id"],
        "axis": [round(cx, 4), round(cy, 4)],
        "neck": round(float(np.clip(shaft, NECK_MIN, NECK_MAX)), 4),
        "collar": round(collar, 4),
        "seat": round(seat, 4),
        "socket": round(socket, 4),
        "top": round(top, 4),
        "bottom": round(zmax, 4),
        "trim": bool(seat - top > TRIM_AT),
    }


def measure() -> list[dict]:
    man, meshes = load_meshes()
    # the sheet hammer each was made from (sheet_derive.py): whose socket it wears
    made = json.loads((OUT / "derive_kit.json").read_text())
    rows = [{**measure_one(h, meshes), "base": made.get(h["id"], h["id"])} for h in man["hammers"]]
    MEASURE.write_text(json.dumps(rows, indent=1) + "\n")
    necks = np.array([r["collar"] for r in rows])
    inside = np.array([r["seat"] - r["top"] for r in rows])
    print(f"{len(rows)} hammers: collar {necks.min():.3f}..{np.median(necks):.3f}..{necks.max():.3f}, "
          f"inside {inside.min():.2f}..{np.median(inside):.2f}..{inside.max():.2f}, "
          f"{sum(r['trim'] for r in rows)} trimmed")
    return rows


# ---------------------------------------------------------------------------
# Modelling the sockets
# ---------------------------------------------------------------------------
C0 = 0.25  # the collar radius a socket is modelled round (the game scales it)
HEIGHT = 0.36  # about how far down the handle one runs
SCALE_MIN, SCALE_MAX = 0.6, 1.7  # how far the game scales one
SCALE_GROW = 1.1  # a socket is this much wider than the collar it goes round
TUCK = 0.02  # how far up into the head its top goes, so no seam shows
TAU = 2 * math.pi


class Piece:
    """One surface: triangles (T x 3 x 3), a normal at each corner, and
    chart coordinates at each corner (studs, laid flat) for its UVs.
    Corners are wound so the face points the way its normals do."""

    def __init__(self, p, vn, a):
        p, vn, a = (np.asarray(x, np.float64) for x in (p, vn, a))
        n = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
        keep = np.linalg.norm(n, axis=1) > 1e-12
        p, vn, a, n = p[keep], vn[keep], a[keep], n[keep]
        flip = np.sum(n * vn.sum(1), 1) < 0
        p[flip], vn[flip], a[flip] = p[flip][:, ::-1], vn[flip][:, ::-1], a[flip][:, ::-1]
        self.p, self.vn, self.a = p, vn, a


def join(pieces: list[Piece]) -> Piece:
    return Piece(np.concatenate([q.p for q in pieces]), np.concatenate([q.vn for q in pieces]),
                 np.concatenate([q.a for q in pieces]))


def lathe(profile, seg: int = 48, flat: bool = False, th0: float = 0.0, th1: float = TAU,
          mirror: float | None = None) -> Piece:
    """A surface of revolution about +Z. `profile` is [(r, z[, sharp])],
    from the top inward edge, out and down the outside, back in at the
    bottom (so normals face out). Normals are smooth along the profile
    except at sharp points, and round the axis unless `flat` (facets).
    The chart unrolls it: across, the distance round at each point's own
    radius (centred; or folded about angle `mirror`, so it has no seam);
    down, the distance along the profile."""
    pr = np.array([(x[0], x[1]) for x in profile], float)
    sharp = [len(x) > 2 and bool(x[2]) for x in profile]
    m = len(pr)
    d = np.diff(pr, axis=0)
    seglen = np.linalg.norm(d, axis=1)
    b = np.concatenate([[0.0], np.cumsum(seglen)])
    sn = np.stack([d[:, 1], -d[:, 0]], 1) / np.maximum(seglen[:, None], 1e-12)
    if mirror is not None:
        th = mirror - math.pi + np.linspace(0, TAU, seg + 1)
    else:
        th = np.linspace(th0, th1, seg + 1)
    mid = 0.5 * (th[0] + th[-1])
    rmax = pr[:, 0].max()

    def across(r, t):
        if mirror is not None:
            return np.abs((t - mirror + math.pi) % TAU - math.pi) * r
        return (t - mid) * r + 0.5 * (th[-1] - th[0]) * rmax

    P, N, A = [], [], []
    j = np.arange(seg)
    t0, t1 = th[j], th[j + 1]
    tm = 0.5 * (t0 + t1)
    for i in range(m - 1):
        if seglen[i] < 1e-9:
            continue
        ends = []
        for k in (i, i + 1):
            if sharp[k] or k == 0 or k == m - 1:
                nk = sn[i]
            else:
                nk = sn[k - 1] + sn[k]
                nk = nk / max(np.linalg.norm(nk), 1e-12)
            ends.append(nk)
        corners = []
        for k, nk, t in ((i, ends[0], t0), (i, ends[0], t1), (i + 1, ends[1], t1), (i + 1, ends[1], t0)):
            r, z = pr[k]
            pos = np.stack([r * np.cos(t), r * np.sin(t), np.full_like(t, z)], 1)
            ta = tm if flat else t
            nrm = np.stack([nk[0] * np.cos(ta), nk[0] * np.sin(ta), np.full_like(t, nk[1])], 1)
            uv = np.stack([across(r, t), np.full_like(t, b[k])], 1)
            corners.append((pos, nrm, uv))
        for a_, b_, c_ in ((0, 1, 2), (0, 2, 3)):
            P.append(np.stack([corners[a_][0], corners[b_][0], corners[c_][0]], 1))
            N.append(np.stack([corners[a_][1], corners[b_][1], corners[c_][1]], 1))
            A.append(np.stack([corners[a_][2], corners[b_][2], corners[c_][2]], 1))
    return Piece(np.concatenate(P), np.concatenate(N), np.concatenate(A))


def chart(p: np.ndarray, vn: np.ndarray) -> np.ndarray:
    """Chart coordinates (studs) for a socket's core: round the handle's
    line, the distance round at the core's middle radius and down (the
    seam at the back, -Y, the side the game hides), and laid flat from
    above where the surface faces up or down."""
    r = float(np.median(np.hypot(p[..., 0], p[..., 1])))
    th = np.arctan2(p[..., 0], p[..., 1])
    wrap = (th.max(1) - th.min(1)) > math.pi  # a triangle across the seam
    th[wrap] = np.where(th[wrap] < 0, th[wrap] + TAU, th[wrap])
    a = np.stack([th * r, p[..., 2]], -1)
    n = vn.mean(1)
    flat = np.abs(n[:, 2]) > 0.7 * np.linalg.norm(n, axis=1)
    a[flat] = p[flat][..., :2] + np.array([TAU * r, 0.0])  # beside the band, not over it
    return a


def meshy_socket(base: str) -> dict[str, list[Piece]]:
    """Base `base`'s socket from its Meshy model (sheet_remesh.socket_parts),
    scaled to go round a handle C0 / SCALE_GROW across at the collar (the
    game scales it to the handle it goes round), its top TUCK up inside the
    head: the fitting (charted by xatlas, packed whole), the core and the
    round gems (charted round the handle)."""
    import meshy_import as mi
    import sheet_remesh as sr

    s = sr.socket_parts(base)
    f = (C0 / SCALE_GROW) / s["hr"]
    p = s["p"] * f - np.array([0.0, 0.0, TUCK])
    out: dict[str, list[Piece]] = {}
    for k, group in ((sr.FIT, "fit"), (sr.CORE, "core"), (sr.GLOW, "glow")):
        sel = s["part"] == k
        if not sel.any():
            continue
        q, vn = p[sel], s["vn"][sel]
        if group == "fit":
            uv = mi.meshy_bake.unwrap(q, 512, padding=3)
            area3 = 0.5 * np.linalg.norm(np.cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 0]), axis=1).sum()
            e1, e2 = uv[:, 1] - uv[:, 0], uv[:, 2] - uv[:, 0]
            area2 = 0.5 * np.abs(e1[:, 0] * e2[:, 1] - e1[:, 1] * e2[:, 0]).sum()
            a = uv * math.sqrt(area3 / max(area2, 1e-12))
        else:
            a = chart(q, vn)
        piece = Piece(q, vn, a)
        piece.whole = group == "fit"  # packed as xatlas laid it out
        out[group] = [piece]
    return out


def bases() -> list[str]:
    """The sheet hammers, whose sockets the game's are."""
    import sheet_hammers as sh

    return list(sh.DESIGNS)


# ---------------------------------------------------------------------------
# UVs, baking and painting
# ---------------------------------------------------------------------------
ATLAS = 2048  # the fittings' maps
GUTTER = 6  # texels between charts
# a core wears its material's slab look (tools/slabs/block.py): its UVs land
# in the slab texture's (SLAB texels square) top face
SLAB = 1024
SLAB_TOP = (6, 6, 1012, 411)
SLAB_RHO = 129.6  # the slab's texels per stud
CORE_ZOOM = 1.4  # a socket stud shows this many studs of the slab
# Metal tiers, commonest first (by the socket material's rarity order):
# iron, bronze, silver, gold, rose gold, mithril, starmetal, pearl gold
TIERS = [
    ("Iron", (0.43, 0.42, 0.41)),
    ("Bronze", (0.67, 0.45, 0.24)),
    ("Silver", (0.79, 0.80, 0.81)),
    ("Gold", (0.94, 0.73, 0.34)),
    ("RoseGold", (0.91, 0.63, 0.54)),
    ("Mithril", (0.72, 0.85, 0.93)),
    ("Starmetal", (0.56, 0.51, 0.89)),
    ("PearlGold", (0.97, 0.90, 0.75)),
]


def charts_of(q: Piece) -> list[np.ndarray]:
    """A piece's triangles split into charts: the triangles whose chart
    coordinates touch (a piece is usually one chart; joined pieces several)."""
    key = np.round(q.a.reshape(-1, 2) * 1e5).astype(np.int64)
    pos = np.round(q.p.reshape(-1, 3) * 1e5).astype(np.int64)
    ids = {}
    vid = np.empty(len(key), np.int64)
    for i, (k, p_) in enumerate(zip(map(tuple, key), map(tuple, pos))):
        vid[i] = ids.setdefault(k + p_, len(ids))
    parent = list(range(len(ids)))

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    tv = vid.reshape(-1, 3)
    for a_, b_, c_ in tv:
        ra, rb, rc = find(a_), find(b_), find(c_)
        parent[rb] = ra
        parent[find(rc)] = ra
    roots = np.array([find(t[0]) for t in tv])
    return [np.nonzero(roots == r)[0] for r in np.unique(roots)]


def pack(boxes: list[tuple[float, float]], size: int) -> tuple[float, list[tuple[int, int]]]:
    """Shelf-packs boxes (studs) into a size x size square at the highest
    density (texels per stud) that fits: the density and each box's corner."""
    lo, hi, best = 10.0, 4000.0, None
    for _ in range(40):
        rho = 0.5 * (lo + hi)
        dims = [(int(math.ceil(w * rho)) + 2 * GUTTER, int(math.ceil(h * rho)) + 2 * GUTTER) for w, h in boxes]
        order = sorted(range(len(dims)), key=lambda i: -dims[i][1])
        x = y = shelf = 0
        places = [(0, 0)] * len(dims)
        ok = True
        for i in order:
            w, h = dims[i]
            if w > size:
                ok = False
                break
            if x + w > size:
                x, y, shelf = 0, y + shelf, 0
            places[i] = (x + GUTTER, y + GUTTER)
            x += w
            shelf = max(shelf, h)
        if ok and y + shelf <= size:
            lo, best = rho, (rho, places)
        else:
            hi = rho
    assert best
    return best


def unwrap(sockets: dict[str, dict[str, list[Piece]]]) -> float:
    """UVs for every piece: fittings packed into one atlas, cores and glows
    into the slab texture's top face. Sets each piece's .uv (T x 3 x 2)."""
    fits = [(t, q) for t in sockets for q in sockets[t].get("fit", [])]
    items = []
    for t, q in fits:
        q.uv = np.zeros_like(q.a)
        for tri in ([np.arange(len(q.a))] if getattr(q, "whole", False) else charts_of(q)):
            a = q.a[tri]
            lo = a.reshape(-1, 2).min(0)
            hi = a.reshape(-1, 2).max(0)
            items.append((q, tri, lo, hi - lo))
    rho, places = pack([(e[3][0], e[3][1]) for e in items], ATLAS)
    for (q, tri, lo, _), (px, py) in zip(items, places):
        xy = (q.a[tri] - lo) * rho + np.array([px, py])
        q.uv[tri] = np.stack([xy[..., 0] / ATLAS, 1 - xy[..., 1] / ATLAS], -1)
    # cores: each type's pieces at a place of their own in the top face
    x0, y0, w, h = SLAB_TOP
    crho = SLAB_RHO / CORE_ZOOM
    for k, t in enumerate(sockets):
        for j, q in enumerate(sockets[t].get("core", []) + sockets[t].get("glow", [])):
            a = q.a - q.a.reshape(-1, 2).min(0)
            ext = a.reshape(-1, 2).max(0) * crho
            room = np.array([w - 48, h - 48]) - ext
            frac = np.array([(0.13 + 0.37 * k + 0.21 * j) % 1.0, (0.29 + 0.53 * k + 0.31 * j) % 1.0])
            off = np.array([x0 + 24, y0 + 24]) + np.maximum(room, 0) * frac
            xy = a * crho + off
            q.uv = np.stack([xy[..., 0] / SLAB, 1 - xy[..., 1] / SLAB], -1)
    return rho


try:
    from numba import njit, prange
except ImportError:  # pragma: no cover
    raise SystemExit("needs numba (pip install numba)")


@njit(cache=True)
def _raster(uvpx, out_tid, out_bary):
    """Each texel centre inside a triangle (in texel coordinates) gets the
    triangle's index and its barycentric weights."""
    H, W = out_tid.shape
    for t in range(uvpx.shape[0]):
        ax, ay = uvpx[t, 0, 0], uvpx[t, 0, 1]
        bx, by = uvpx[t, 1, 0], uvpx[t, 1, 1]
        cx, cy = uvpx[t, 2, 0], uvpx[t, 2, 1]
        d = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
        if abs(d) < 1e-12:
            continue
        x0 = max(int(math.floor(min(ax, bx, cx))), 0)
        x1 = min(int(math.ceil(max(ax, bx, cx))), W - 1)
        y0 = max(int(math.floor(min(ay, by, cy))), 0)
        y1 = min(int(math.ceil(max(ay, by, cy))), H - 1)
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                px, py = x + 0.5, y + 0.5
                l1 = ((by - cy) * (px - cx) + (cx - bx) * (py - cy)) / d
                l2 = ((cy - ay) * (px - cx) + (ax - cx) * (py - cy)) / d
                l3 = 1.0 - l1 - l2
                if l1 >= -1e-4 and l2 >= -1e-4 and l3 >= -1e-4:
                    out_tid[y, x] = t
                    out_bary[y, x, 0] = l1
                    out_bary[y, x, 1] = l2
                    out_bary[y, x, 2] = l3


@njit(parallel=True, cache=True)
def _occlusion(orig, nrm, group, tris, gstart, gend, cen, rad, dirs, maxd):
    """For each sample, the share of a cosine-weighted hemisphere (dirs,
    in the normal's frame) that reaches maxd without meeting a triangle
    of its own group (tris[gstart[g]:gend[g]], each within its bounding
    sphere cen/rad)."""
    n = orig.shape[0]
    out = np.ones(n)
    for i in prange(n):
        nz = nrm[i]
        if abs(nz[2]) < 0.9:
            tx = np.array([nz[1], -nz[0], 0.0])
        else:
            tx = np.array([0.0, nz[2], -nz[1]])
        tx /= np.sqrt(np.sum(tx * tx))
        ty = np.array([nz[1] * tx[2] - nz[2] * tx[1], nz[2] * tx[0] - nz[0] * tx[2], nz[0] * tx[1] - nz[1] * tx[0]])
        o = orig[i] + nz * 0.003
        g = group[i]
        near = []
        for t in range(gstart[g], gend[g]):
            dc = cen[t] - o
            if np.sqrt(np.sum(dc * dc)) - rad[t] < maxd:
                near.append(t)
        blocked = 0
        for k in range(dirs.shape[0]):
            dv = dirs[k, 0] * tx + dirs[k, 1] * ty + dirs[k, 2] * nz
            for t in near:
                e1 = tris[t, 1] - tris[t, 0]
                e2 = tris[t, 2] - tris[t, 0]
                pv = np.array([dv[1] * e2[2] - dv[2] * e2[1], dv[2] * e2[0] - dv[0] * e2[2], dv[0] * e2[1] - dv[1] * e2[0]])
                det = e1[0] * pv[0] + e1[1] * pv[1] + e1[2] * pv[2]
                if abs(det) < 1e-12:
                    continue
                inv = 1.0 / det
                tv = o - tris[t, 0]
                u = (tv[0] * pv[0] + tv[1] * pv[1] + tv[2] * pv[2]) * inv
                if u < 0.0 or u > 1.0:
                    continue
                qv = np.array([tv[1] * e1[2] - tv[2] * e1[1], tv[2] * e1[0] - tv[0] * e1[2], tv[0] * e1[1] - tv[1] * e1[0]])
                v = (dv[0] * qv[0] + dv[1] * qv[1] + dv[2] * qv[2]) * inv
                if v < 0.0 or u + v > 1.0:
                    continue
                d = (e2[0] * qv[0] + e2[1] * qv[1] + e2[2] * qv[2]) * inv
                if d > 1e-5 and d < maxd:
                    blocked += 1
                    break
        out[i] = 1.0 - blocked / dirs.shape[0]
    return out


def hemisphere(n: int, seed: int = 3) -> np.ndarray:
    """n cosine-weighted directions about +Z (stratified)."""
    rng = np.random.default_rng(seed)
    k = np.arange(n)
    u = (k + rng.random(n)) / n
    phi = TAU * ((k * 0.6180339887) % 1.0)
    r = np.sqrt(u)
    return np.stack([r * np.cos(phi), r * np.sin(phi), np.sqrt(1 - u)], 1)


def context(t: str) -> Piece:
    """What sits round every socket: the handle through it and the
    underside of the head above it (for the occlusion bake)."""
    shaft = lathe([(C0 / SCALE_GROW - 0.01, -0.05), (C0 / SCALE_GROW - 0.01, 1.2)], 24)
    head = lathe([(0.0, -TUCK - 0.002), (0.7, -TUCK - 0.002)], 24)
    return join([shaft, head])


def hash3(ix, iy, iz, seed):
    h = (ix * 73856093) ^ (iy * 19349663) ^ (iz * 83492791) ^ (seed * 2654435761)
    h = (h ^ (h >> 13)) * 1274126177
    return ((h ^ (h >> 16)) & 0xFFFFFF) / float(0xFFFFFF)


def vnoise(P: np.ndarray, freq: float, seed: int) -> np.ndarray:
    """Smooth value noise in 3D, 0..1."""
    q = P * freq
    i = np.floor(q).astype(np.int64)
    f = q - i
    u = f * f * (3 - 2 * f)
    out = 0.0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                w = (u[:, 0] if dx else 1 - u[:, 0]) * (u[:, 1] if dy else 1 - u[:, 1]) * (u[:, 2] if dz else 1 - u[:, 2])
                out = out + w * hash3(i[:, 0] + dx, i[:, 1] + dy, i[:, 2] + dz, seed)
    return out


def fbm(P: np.ndarray, freq: float, octaves: int, seed: int) -> np.ndarray:
    total, amp, norm = 0.0, 1.0, 0.0
    for o in range(octaves):
        total = total + amp * vnoise(P, freq * 2**o, seed + 17 * o)
        norm += amp
        amp *= 0.5
    return total / norm


def dents(P: np.ndarray, freq: float, seed: int) -> np.ndarray:
    """Hammer-peen dents: the distance to the nearest of a jittered lattice
    of points (0 at a dent's middle), as a shallow dish per cell."""
    q = P * freq
    i = np.floor(q).astype(np.int64)
    best = np.full(len(P), 9.0)
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            for dz in (-1, 0, 1):
                c = i + np.array([dx, dy, dz])
                jit = np.stack([hash3(c[:, 0], c[:, 1], c[:, 2], seed + k) for k in range(3)], 1)
                d = np.linalg.norm(c + 0.15 + 0.7 * jit - q, axis=1)
                best = np.minimum(best, d)
    return np.clip(best, 0, 1)


def convexity(q: Piece) -> np.ndarray:
    """How sharply the surface bends outward at each corner (T x 3): the
    mean of how far its neighbours drop below its tangent plane, per
    stud of distance."""
    pos = q.p.reshape(-1, 3)
    key = np.round(pos * 2e4).astype(np.int64)
    _, vid, counts = np.unique(key, axis=0, return_inverse=True, return_counts=True)
    vid = vid.reshape(-1)
    nv = len(counts)
    vpos = np.zeros((nv, 3))
    vnrm = np.zeros((nv, 3))
    np.add.at(vpos, vid, pos)
    np.add.at(vnrm, vid, q.vn.reshape(-1, 3))
    vpos /= counts[:, None]
    vnrm /= np.maximum(np.linalg.norm(vnrm, axis=1, keepdims=True), 1e-12)
    tv = vid.reshape(-1, 3)
    acc = np.zeros(nv)
    cnt = np.zeros(nv)
    for a_, b_ in ((0, 1), (1, 2), (2, 0), (1, 0), (2, 1), (0, 2)):
        i, j = tv[:, a_], tv[:, b_]
        d = vpos[i] - vpos[j]
        ln = np.maximum(np.linalg.norm(d, axis=1), 1e-9)
        np.add.at(acc, i, np.sum(vnrm[i] * d, 1) / ln)
        np.add.at(cnt, i, 1)
    c = acc / np.maximum(cnt, 1)
    return c[tv]


def dilate(img: np.ndarray, mask: np.ndarray, steps: int) -> np.ndarray:
    """Spreads covered texels outward into the gutters, `steps` texels."""
    img = img.copy()
    m = mask.copy()
    for _ in range(steps):
        acc = np.zeros_like(img)
        cnt = np.zeros(m.shape)
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0), (1, 1), (1, -1), (-1, 1), (-1, -1)):
            sm = np.roll(np.roll(m, dy, 0), dx, 1)
            si = np.roll(np.roll(img, dy, 0), dx, 1)
            acc += si * (sm[..., None] if img.ndim == 3 else sm)
            cnt += sm
        grow = (~m) & (cnt > 0)
        if not grow.any():
            break
        if img.ndim == 3:
            img[grow] = acc[grow] / cnt[grow][:, None]
        else:
            img[grow] = acc[grow] / cnt[grow]
        m = m | grow
    return img


def bake(sockets: dict[str, dict[str, list[Piece]]], rho: float, ao_res: int = 384, rays: int = 48) -> dict:
    """The fittings' maps: ambient occlusion (from the socket's own pieces,
    the handle and the head), edge wear, hammer-peen dents and grime,
    painted into a colour map per tier and shared normal, roughness and
    metalness maps."""
    fits = [(k, q) for k, t in enumerate(sockets) for q in sockets[t].get("fit", [])]
    P = np.concatenate([q.p for _, q in fits])
    VN = np.concatenate([q.vn for _, q in fits])
    UV = np.concatenate([q.uv for _, q in fits])
    CV = np.concatenate([convexity(q) for _, q in fits])
    G = np.concatenate([np.full(len(q.p), k) for k, q in fits])
    # occluders: every piece of each type, and the handle and head, which
    # every type has round it (moved apart per type, so a group sees its own)
    occ, ogrp = [], []
    for k, t in enumerate(sockets):
        for q in sockets[t].get("fit", []) + sockets[t].get("core", []) + sockets[t].get("glow", []) + [context(t)]:
            occ.append(q.p)
            ogrp.append(np.full(len(q.p), k))
    occ = np.concatenate(occ)
    ogrp = np.concatenate(ogrp)
    gstart = np.searchsorted(ogrp, np.arange(len(sockets)), "left")
    gend = np.searchsorted(ogrp, np.arange(len(sockets)), "right")
    cen = occ.mean(1)
    rad = np.linalg.norm(occ - cen[:, None], axis=2).max(1)

    def texels(res):
        tid = np.full((res, res), -1, np.int64)
        bary = np.zeros((res, res, 3))
        uvpx = np.stack([UV[..., 0] * res, (1 - UV[..., 1]) * res], -1)
        _raster(uvpx, tid, bary)
        return tid, bary

    # occlusion at a lower resolution, spread and scaled up
    tid, bary = texels(ao_res)
    hit = tid >= 0
    t, w = tid[hit], bary[hit]
    pos = np.einsum("kj,kjc->kc", w, P[t])
    nrm = np.einsum("kj,kjc->kc", w, VN[t])
    nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-12)
    ao_small = np.ones((ao_res, ao_res))
    ao_small[hit] = _occlusion(pos, nrm, G[t].astype(np.int64), occ, gstart, gend, cen, rad, hemisphere(rays), 0.22)
    ao_small = dilate(ao_small, hit, 12)
    from PIL import Image as _I
    ao = np.asarray(_I.fromarray((ao_small * 65535).astype(np.uint16)).resize((ATLAS, ATLAS), _I.BILINEAR), np.float64) / 65535

    tid, bary = texels(ATLAS)
    hit = tid >= 0
    t, w = tid[hit], bary[hit]
    pos = np.einsum("kj,kjc->kc", w, P[t])
    cvx = np.einsum("kj,kj->k", w, CV[t])
    a = np.clip(ao[hit], 0, 1)

    # what wears and what gathers: worn bright where the surface turns
    # outward sharply, grimy in the hollows, both broken up by noise
    blotch = fbm(pos, 9.0, 3, 11)
    wear = np.clip((cvx - 0.10) / 0.30, 0, 1) * (0.55 + 0.45 * fbm(pos, 26.0, 2, 23))
    grime = np.clip((1 - a) * 1.7 - 0.12, 0, 1) * (0.55 + 0.6 * blotch)
    grime = np.clip(grime, 0, 1)
    dent = dents(pos, 70.0, 5)
    fine = fbm(pos, 160.0, 2, 31)
    tone = 0.93 + 0.12 * fbm(pos, 14.0, 3, 41)

    # heights for the normal map: shallow dents, smoothed where worn
    height = np.zeros((ATLAS, ATLAS))
    height[hit] = (dent**2 * 0.0035 + fine * 0.0006) * (1 - 0.6 * wear)
    height = dilate(height, hit, GUTTER + 2)
    gy, gx = np.gradient(height)
    slope = rho  # height studs per texel -> per stud
    nmap = np.stack([-gx * slope, gy * slope, np.ones_like(height)], -1)
    nmap /= np.linalg.norm(nmap, axis=2, keepdims=True)

    rough = np.full((ATLAS, ATLAS), 0.4)
    rough[hit] = np.clip(0.36 + 0.34 * grime - 0.2 * wear + 0.08 * (fine - 0.5) + 0.06 * (dent - 0.5), 0.12, 0.9)
    metal = np.ones((ATLAS, ATLAS))
    metal[hit] = np.clip(1 - 0.85 * grime, 0, 1)

    grime_col = np.array([0.15, 0.12, 0.10])
    colours = {}
    for name, base in TIERS:
        base = np.asarray(base)
        c = base[None] * tone[:, None] * (0.97 + 0.05 * dent[:, None])
        polished = np.clip(base * 1.18 + 0.06, 0, 1)
        c = c * (1 - 0.65 * wear[:, None]) + polished[None] * 0.65 * wear[:, None]
        c = c * (1 - 0.8 * grime[:, None]) + grime_col[None] * 0.8 * grime[:, None]
        img = np.zeros((ATLAS, ATLAS, 3))
        img[hit] = c
        colours[name] = dilate(img, hit, GUTTER + 2)
    return {
        "colours": colours,
        "Normal": nmap * 0.5 + 0.5,
        "Roughness": dilate(rough, hit, GUTTER + 2),
        "Metalness": dilate(metal, hit, GUTTER + 2),
        "ao": ao,
        "mask": hit,
    }

# ---------------------------------------------------------------------------
# Trimmed handles, export and previews
# ---------------------------------------------------------------------------
HAMMER_MAPS = ROOT / "assets" / "maps" / "hammers"
SLAB_MAPS = ROOT / "assets" / "maps" / "slabs"
SLAB_LOOKS = ROOT / "assets" / "slabs"
SPACING = 3.0  # studs between exported pieces


def clip_below(rec: np.ndarray, z0: float) -> np.ndarray:
    """The part of a mesh (SMOOTH_RECORD) below z = z0 (z >= z0), its
    triangles cut along the plane with UVs and normals carried along."""
    import fbx

    out = []
    for tri in rec:
        z = tri["p"][:, 2]
        keep = z >= z0
        if keep.all():
            out.append((tri["p"], tri["uv"], tri["vn"]))
            continue
        if not keep.any():
            continue
        poly = []
        for i in range(3):
            j = (i + 1) % 3
            if keep[i]:
                poly.append((tri["p"][i], tri["uv"][i], tri["vn"][i]))
            if keep[i] != keep[j]:
                t = (z0 - z[i]) / (z[j] - z[i])
                lerp = [a + t * (b - a) for a, b in ((tri["p"][i], tri["p"][j]), (tri["uv"][i], tri["uv"][j]),
                                                     (tri["vn"][i], tri["vn"][j]))]
                poly.append(tuple(lerp))
        for k in range(1, len(poly) - 1):
            a, b, c = poly[0], poly[k], poly[k + 1]
            out.append((np.array([a[0], b[0], c[0]]), np.array([a[1], b[1], c[1]]), np.array([a[2], b[2], c[2]])))
    res = np.zeros(len(out), fbx.SMOOTH_RECORD)
    for i, (p, uv, vn) in enumerate(out):
        res[i]["p"], res[i]["uv"], res[i]["vn"] = p, uv, vn
    n = np.cross(res["p"][:, 1] - res["p"][:, 0], res["p"][:, 2] - res["p"][:, 0])
    res["n"] = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    res["c"] = 1.0
    return res


def records(q: Piece, at) -> np.ndarray:
    import fbx

    rec = np.zeros(len(q.p), fbx.SMOOTH_RECORD)
    rec["p"] = q.p + np.asarray(at, float)
    n = np.cross(q.p[:, 1] - q.p[:, 0], q.p[:, 2] - q.p[:, 0])
    rec["n"] = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    rec["c"] = 1.0
    rec["uv"] = q.uv
    vn = q.vn / np.maximum(np.linalg.norm(q.vn, axis=2, keepdims=True), 1e-12)
    rec["vn"] = vn
    return rec


def save_map(a: np.ndarray, path: Path) -> None:
    from PIL import Image

    img = Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8), "RGB" if a.ndim == 3 else "L")
    img.save(path, optimize=True)


def build_all() -> tuple[dict, dict]:
    sockets = {t: meshy_socket(t) for t in bases()}
    rho = unwrap(sockets)
    return sockets, {"rho": rho}


def build(previews: bool = True) -> None:
    import fbx

    rows = json.loads(MEASURE.read_text()) if MEASURE.exists() else measure()
    man, meshes = load_meshes()
    byid = {h["id"]: h for h in man["hammers"]}
    sockets, info = build_all()
    quick = os.environ.get("SOCKETS_QUICK") == "1"  # a rough bake, for looking at shapes
    maps = bake(sockets, info["rho"], *((160, 16) if quick else (384, 48)))
    MAPS.mkdir(parents=True, exist_ok=True)
    for stale in MAPS.glob("*.png"):
        stale.unlink()
    for name, img in maps["colours"].items():
        # lighter and a little calmer (style.py), no black (levels.py)
        save_map(lift(lighten(img)), MAPS / f"SocketFit{name}_Color.png")
    for m in ("Normal", "Roughness", "Metalness"):
        save_map(maps[m], MAPS / f"SocketFit_{m}.png")

    recs, parts = [], []

    def add(name: str, rec: np.ndarray, offset) -> None:
        q = rec["p"].reshape(-1, 3)
        recs.append((name, rec))
        parts.append({"name": name, "triangles": len(rec), "min": q.min(0).tolist(), "max": q.max(0).tolist(),
                      "offset": [float(x) for x in offset]})

    for k, t in enumerate(sockets):
        at = np.array([(k % 10) * SPACING, 0.0, -(k // 10 + 1) * SPACING])
        for group in ("fit", "core", "glow"):
            pieces = sockets[t].get(group, [])
            if pieces:
                add(f"Socket_{t}_{group.capitalize()}", records(join_uv(pieces), at), at)
    trims = []
    for j, r in enumerate(x for x in rows if x["trim"]):
        h = byid[r["id"]]
        rec = meshes[h["handle"]].copy()
        rec["p"] = rec["p"] - np.array(h["origin"])
        cut = clip_below(rec, r["seat"] - TRIM_KEEP)
        at = np.array([(j % 10) * SPACING, 0.0, (j // 10 + 1) * 9.0])
        cut["p"] = cut["p"] + at
        add(f"HammerTrim_{r['id']}", cut, at)
        trims.append(r["id"])
    FBX.write_bytes(fbx.write_fbx(fbx.scene(recs)))
    spec = {
        "model": "Nail Hammer Sockets",
        "file": FBX.name,
        "triangles": sum(len(r) for _, r in recs),
        "parts": parts,
        "types": list(sockets),
        "tiers": [n for n, _ in TIERS],
        "maps": {"colours": {n: f"SocketFit{n}_Color.png" for n, _ in TIERS},
                 "Normal": "SocketFit_Normal.png", "Roughness": "SocketFit_Roughness.png",
                 "Metalness": "SocketFit_Metalness.png"},
        "c0": C0, "height": HEIGHT, "scale": [SCALE_MIN, SCALE_MAX], "grow": SCALE_GROW, "tuck": TUCK,
        "hammers": rows,
        "trims": trims,
    }
    SPEC.write_text(json.dumps(spec, indent=1) + "\n")
    print(f"wrote {FBX.relative_to(ROOT)} ({spec['triangles']} triangles, {len(parts)} parts, "
          f"{len(trims)} trimmed handles), maps at {info['rho']:.0f} texels/stud")
    if previews:
        preview(sockets, maps, man, meshes, rows)


def join_uv(pieces: list[Piece]) -> Piece:
    q = join(pieces)
    q.uv = np.concatenate([x.uv for x in pieces])
    return q


def slab_stem(mid: str) -> str:
    return "Slab" + mid[0].upper() + mid[1:]


def load_png(path: Path, m: str) -> np.ndarray:
    """A map as floats: Color and Normal with three channels, the rest one."""
    from PIL import Image

    a = np.asarray(Image.open(path), np.float64) / 255.0
    if m in ("Color", "Normal"):
        return np.repeat(a[..., None], 3, 2) if a.ndim == 2 else a[..., :3]
    return a[..., 0] if a.ndim == 3 else a


def slab_maps(mid: str) -> tuple[dict, float, list]:
    out = {}
    for m in ("Color", "Normal", "Roughness", "Metalness", "Emissive"):
        f = SLAB_MAPS / f"{slab_stem(mid)}_{m}.png"
        if f.exists():
            out[m] = load_png(f, m)
    look = SLAB_LOOKS / f"{slab_stem(mid)}.model.json"
    props = json.loads(look.read_text())["properties"] if look.exists() else {}
    return out, float(props.get("EmissiveStrength", 0.0)), props.get("EmissiveTint", [1, 1, 1])


def hammer_maps(man: dict, hid: str) -> tuple[dict, float, list]:
    h = next(x for x in man["hammers"] if x["id"] == hid)
    atlas = man["atlases"][h["atlas"]]
    out = {}
    for m, f in atlas["maps"].items():
        out[m] = load_png(HAMMER_MAPS / f, m)
    return out, float(atlas["strength"]), atlas["tint"]


def compose(head: str, handle: str, socket: str, tier: int, mat: str, size: float, sockets, maps, man, meshes,
            rows) -> list:
    """A built hammer as the game puts it together (Client.HammerModel):
    groups of (p, uv, vn, maps, strength, tint)."""
    byid = {h["id"]: h for h in man["hammers"]}
    mh, mg = rows[head], rows[handle]
    hh, hg = byid[head], byid[handle]
    out = []
    hp = meshes[hh["head"]]
    hm = hammer_maps(man, head)
    out.append(((hp["p"] - hh["origin"]) * size, hp["uv"], hp["vn"], *hm))
    seat = mh["seat"] * size
    ax = np.array(mh["axis"]) * size
    gp = meshes[hg["handle"]]
    rec = gp.copy()
    rec["p"] = rec["p"] - hg["origin"]
    if mg["trim"] and head != handle:
        rec = clip_below(rec, mg["seat"] - TRIM_KEEP)
    shift = np.array([ax[0] - mg["axis"][0], ax[1] - mg["axis"][1], seat - mg["seat"]])
    out.append((rec["p"] + shift, rec["uv"], rec["vn"], *hammer_maps(man, handle)))
    k = float(np.clip(SCALE_GROW * mg["collar"] / C0, SCALE_MIN, SCALE_MAX))
    at = np.array([ax[0], ax[1], mh["socket"] * size])
    fmaps = {"Color": maps["colours"][TIERS[tier][0]], "Normal": maps["Normal"], "Roughness": maps["Roughness"],
             "Metalness": maps["Metalness"]}
    smaps, strength, tint = slab_maps(mat)
    for group in ("fit", "core", "glow"):
        pieces = sockets[socket].get(group, [])
        if not pieces:
            continue
        q = join_uv(pieces)
        p = q.p * k + at
        vn = q.vn / np.maximum(np.linalg.norm(q.vn, axis=2, keepdims=True), 1e-12)
        if group == "fit":
            out.append((p, q.uv, vn, fmaps, 0.0, [1, 1, 1]))
        else:
            out.append((p, q.uv, vn, smaps, strength if group == "glow" else 0.0, tint))
    return out


def render(groups: list, eye, target, W: int, H: int, fov: float):
    import hammerlook as look

    P = np.concatenate([g[0] for g in groups]) @ look.UP.T
    UV = np.concatenate([g[1] for g in groups])
    VN = np.concatenate([g[2] for g in groups]) @ look.UP.T
    tid, bary = look.raster(P, eye, target, W, H, fov)
    img = None
    start = 0
    for p, uv, vn, gmaps, strength, tint in groups:
        end = start + len(p)
        mask = (tid >= start) & (tid < end)
        part = np.where(mask, tid, -1)
        shaded = look.shade(gmaps, tint, strength, P, UV, VN, part, bary, eye)
        img = shaded if img is None else np.where(mask[..., None], shaded, img)
        start = end
    return img


def preview(sockets, maps, man, meshes, rows) -> None:
    from PIL import Image, ImageDraw

    byid = {r["id"]: r for r in rows}
    ids = sorted(byid)
    # head, handle, socket (its base), tier, socket material, size: eight
    # sockets from across the bases, on heads and handles of other hammers
    shots = []
    for k, b in enumerate(bases()[::5][:8]):
        mat = next((i for i in ids if byid[i].get("base") == b), None)
        if mat:
            shots.append((ids[(37 * k + 11) % len(ids)], ids[(53 * k + 29) % len(ids)], b, k % len(TIERS), mat,
                          1.0 + 0.05 * k))
    W, H = 300, 380
    sheet = Image.new("RGB", (W * len(shots), H * 2), (24, 22, 28))
    for i, (head, handle, t, tier, mat, size) in enumerate(shots):
        if head not in byid or handle not in byid:
            continue
        groups = compose(head, handle, t, tier, mat, size, sockets, maps, man, meshes, byid)
        for row, (eye, target, fov) in enumerate((
                (np.array([0.9, 1.0, 9.5]), np.array([0.1, -1.2, 0.0]), 30.0),
                (np.array([2.0, 0.1, 2.3]), np.array([0.0, -0.9 * size, 0.0]), 30.0))):
            im = render(groups, eye, target, W, H, fov)
            cell = Image.fromarray((np.clip(im, 0, 1) * 255).astype(np.uint8))
            d = ImageDraw.Draw(cell)
            d.text((6, 4), f"{head} / {handle} / {mat}", fill=(255, 255, 255))
            d.text((6, 16), f"{t} socket, {TIERS[tier][0]}", fill=(200, 200, 200))
            sheet.paste(cell, (i * W, row * H))
    path = OUT / "sockets_preview.png"
    sheet.save(path)
    print(path)


# ---------------------------------------------------------------- upload, write

MODEL = "Nail Hammer Sockets"


def _uploader():
    spec = importlib.util.spec_from_file_location("slab_upload", HERE.parent / "slabs" / "upload.py")
    assert spec and spec.loader
    slabs = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(slabs)
    slabs.LEDGER = LEDGER  # its create() writes the ledger it is given here
    return slabs


def map_jobs(spec: dict) -> list[tuple[str, Path, str]]:
    jobs = [(f"SocketFit{n}_Color", MAPS / f, f"Nail: hammer socket fitting, {n} colour map")
            for n, f in spec["maps"]["colours"].items()]
    for m in ("Normal", "Roughness", "Metalness"):
        jobs.append((f"SocketFit_{m}", MAPS / spec["maps"][m], f"Nail: hammer socket fitting, {m.lower()} map"))
    return jobs


def upload(creator: dict, dry: bool) -> None:
    from concurrent.futures import ThreadPoolExecutor

    slabs = _uploader()
    ledger = json.loads(LEDGER.read_text()) if LEDGER.exists() else {}
    spec = json.loads(SPEC.read_text())
    key = None if dry else os.environ.get("ROBLOX_API_KEY")
    if not dry and not key:
        raise SystemExit("set ROBLOX_API_KEY")

    def one(job: tuple[str, Path, str]) -> bool:
        name, path, description = job
        return slabs.create(ledger, key, name, "Image", path, "image/png", description, creator, dry)

    with ThreadPoolExecutor(1 if dry else slabs.JOBS) as pool:
        sent = sum(pool.map(one, map_jobs(spec)))
    sent += slabs.create(ledger, key, MODEL, "Model", FBX, "model/fbx",
                         "Nail: hammer sockets, and handles trimmed to fit other heads", creator, dry)
    if dry:
        print(f"{sent} to upload")
        return
    write(ledger, spec, slabs)


def write_looks(ledger: dict, spec: dict) -> int:
    LOOKS.mkdir(parents=True, exist_ok=True)
    keep = set()
    shared = {"NormalMap": "SocketFit_Normal", "RoughnessMap": "SocketFit_Roughness",
              "MetalnessMap": "SocketFit_Metalness"}
    for tier in spec["tiers"]:
        names = {"ColorMap": f"SocketFit{tier}_Color", **shared}
        if not all(n in ledger for n in names.values()):
            continue
        props = {prop: f"rbxassetid://{int(ledger[n]['assetId'])}" for prop, n in names.items()}
        out = LOOKS / f"SocketFit{tier}.model.json"
        out.write_text(json.dumps({"className": "SurfaceAppearance", "properties": props}, indent=2) + "\n")
        keep.add(out.name)
    for stale in LOOKS.glob("*.model.json"):
        if stale.name not in keep:
            stale.unlink()
    return len(keep)


def _num(x: float) -> str:
    return f"{x:.6g}"


def _vec(v) -> str:
    return "Vector3.new(" + ", ".join(_num(float(x)) for x in v) + ")"


def write_module(ledger: dict, spec: dict) -> None:
    model = ledger.get(MODEL)
    trims = set(spec["trims"])
    lines = [
        "--!strict",
        "-- Generated by tools/hammers/sockets.py. Do not edit by hand.",
        "-- What a built hammer's parts need to fit together (Client.HammerModel):",
        "-- the sockets, one per sheet hammer (`types`, from its Meshy model), made",
        "-- of a fitting (`Fit`, worn in the metal of the socket material's rarity, SurfaceAppearance",
        "-- SocketFit<tier> in ReplicatedStorage.SocketLooks), a core (`Core`, worn",
        "-- in the socket material's slab look) and round glowing pieces (`Glow`),",
        "-- and the handles cut short to go under another hammer's head",
        "-- (HammerTrim_<hammer>). They were uploaded as one Model of MeshParts",
        "-- named as below; each part's `offset` is where it was exported, so",
        "-- taking it off puts a socket's top centre (or a trimmed handle's",
        "-- hammer origin) at the origin (Server.SocketMeshes).",
        "--",
        "-- Sockets are made for a handle `c0` studs across at its collar and",
        "-- `height` tall, and scale by `grow` x collar / c0 between `scale`.",
        "-- Per hammer, in hammer space at size 1: `axis` (x, y) the handle's",
        "-- centre line, `seat` how far down the handle meets the head, `socket`",
        "-- where a socket's top goes (lower under heads that bulge down),",
        "-- `collar` the handle's radius under the head, and `trim` whether its",
        "-- handle reaches up into its own head (its HammerTrim is used under",
        "-- other heads), and `base` the sheet hammer it was made from (a socket",
        "-- of its material is that hammer's, Socket_<base>_<part>).",
        "",
        "export type Part = { name: string, triangles: number, min: Vector3, max: Vector3, offset: Vector3 }",
        "export type Fit = { axis: Vector2, seat: number, socket: number, collar: number, trim: boolean, base: string }",
        "",
        "return {",
        f"\tassetId = {int(model['assetId']) if model else 0},",
        f"\tc0 = {_num(spec['c0'])},",
        f"\theight = {_num(spec['height'])},",
        f"\tgrow = {_num(spec['grow'])},",
        f"\tscale = {{ {_num(spec['scale'][0])}, {_num(spec['scale'][1])} }},",
        "\ttypes = { " + ", ".join(f'"{t}"' for t in spec["types"]) + " },",
        "\ttiers = { " + ", ".join(f'"{t}"' for t in spec["tiers"]) + " },",
        "\tparts = {",
    ]
    for part in spec["parts"]:
        lines.append(
            f"\t\t{{ name = \"{part['name']}\", triangles = {part['triangles']}, min = {_vec(part['min'])}, "
            f"max = {_vec(part['max'])}, offset = {_vec(part['offset'])} }},")
    lines += ["\t} :: { Part },", "\thammers = {"]
    for r in spec["hammers"]:
        lines.append(
            f"\t\t{r['id']} = {{ axis = Vector2.new({_num(r['axis'][0])}, {_num(r['axis'][1])}), "
            f"seat = {_num(r['seat'])}, socket = {_num(r['socket'])}, collar = {_num(r['collar'])}, "
            f"trim = {'true' if r['id'] in trims else 'false'}, base = \"{r.get('base', '')}\" }},")
    lines += ["\t} :: { [string]: Fit },", "}", ""]
    MODULE.write_text("\n".join(lines))


def write(ledger: dict, spec: dict, slabs=None) -> None:
    n = write_looks(ledger, spec)
    write_module(ledger, spec)
    print(f"wrote {n} SurfaceAppearances to {LOOKS.relative_to(ROOT)} and {MODULE.relative_to(ROOT)}")
    (slabs or _uploader()).write_lookmaps()


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("measure")
    b = sub.add_parser("build")
    b.add_argument("--no-preview", action="store_true")
    up = sub.add_parser("upload")
    who = up.add_mutually_exclusive_group(required=True)
    who.add_argument("--user-id", type=int)
    who.add_argument("--group-id", type=int)
    up.add_argument("--dry-run", action="store_true")
    sub.add_parser("write")
    args = ap.parse_args()
    if args.cmd == "measure":
        measure()
    elif args.cmd == "build":
        build(previews=not args.no_preview)
    elif args.cmd == "write":
        write(json.loads(LEDGER.read_text()) if LEDGER.exists() else {}, json.loads(SPEC.read_text()))
    else:
        creator = {"userId": str(args.user_id)} if args.user_id else {"groupId": str(args.group_id)}
        upload(creator, args.dry_run)


if __name__ == "__main__":
    main()
