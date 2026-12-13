#!/usr/bin/env python3
"""Sockets for built hammers, and what the game needs to put a head of one
hammer on the handle of another.

A built hammer (src/shared/Logic/Build.luau) is drawn from three parts:
the head of its head material's hammer, the handle of its handle
material's hammer, and a socket where they meet, chosen by the socket
material's family and wearing that material. This tool:

  measure   finds, for every hammer (out/meshy.json, out/meshy<k>.fbx),
            where its handle comes out of its head (the "seat"), the
            handle's axis and thickness there, and how far the handle
            reaches up inside its own head. Handles that reach far up get a
            trimmed copy, so they don't poke out of a smaller head.
  build     models the seven socket types (a core in the socket material,
            which wears that material's slab look, and a metal fitting),
            UV-maps them, bakes ambient occlusion and edge wear into the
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
sideways. A socket is modelled for a handle of radius NECK at the origin,
its top at z = 0 and running down to z = HEIGHT; the game scales it to the
handle it goes round.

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
    rows = [measure_one(h, meshes) for h in man["hammers"]]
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
HEIGHT = 0.36  # how far down the handle it runs
SCALE_MIN, SCALE_MAX = 0.95, 1.7  # how far the game scales one
SCALE_GROW = 1.1  # a socket is this much wider than the collar it goes round
TUCK = 0.02  # how far up into the head its top goes, so no seam shows
R_IN = 0.06  # its top and bottom close in to this radius round the handle
TAU = 2 * math.pi
TYPES = ["wood", "stone", "metal", "gem", "elemental", "organic", "cosmic"]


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

    def moved(self, M: np.ndarray, t) -> "Piece":
        return Piece(self.p @ M.T + np.asarray(t, float), self.vn @ M.T, self.a)


def join(pieces: list[Piece]) -> Piece:
    return Piece(np.concatenate([q.p for q in pieces]), np.concatenate([q.vn for q in pieces]),
                 np.concatenate([q.a for q in pieces]))


def align(z: np.ndarray) -> np.ndarray:
    """A rotation taking +Z to direction z."""
    z = np.asarray(z, float)
    z = z / np.linalg.norm(z)
    x = np.cross([0.0, 0.0, 1.0] if abs(z[2]) < 0.9 else [1.0, 0.0, 0.0], z)
    x /= np.linalg.norm(x)
    return np.column_stack([x, np.cross(z, x), z])


def rot_x(deg: float) -> np.ndarray:
    c, s_ = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    return np.array([[1, 0, 0], [0, c, -s_], [0, s_, c]], float)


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


def arc(r0: float, z0: float, rad_r: float, rad_z: float, a0: float, a1: float, n: int, sharp_ends=True):
    """Profile points round an ellipse centred (r0, z0): angle 0 points
    out (+r), angles grow toward +z (down)."""
    out = []
    for k, a in enumerate(np.linspace(a0, a1, n)):
        s_ = sharp_ends and k in (0, n - 1)
        out.append((r0 + rad_r * math.cos(a), z0 + rad_z * math.sin(a), s_))
    return out


def torus(R: float, r: float, seg: int = 48, segr: int = 8) -> Piece:
    prof = [(R + r * math.cos(a), r * math.sin(a)) for a in np.linspace(-math.pi / 2, 1.5 * math.pi, segr + 1)]
    return lathe(prof, seg)


def sphere(r: float, seg: int = 16, rows: int = 8, mirror: float | None = 0.0) -> Piece:
    prof = [(r * math.sin(a), -r * math.cos(a)) for a in np.linspace(0, math.pi, rows + 1)]
    return lathe(prof, seg, mirror=mirror)


def dome(r: float, h: float, seg: int = 10, rows: int = 3) -> Piece:
    """A rivet head: a dome on its base (z = 0), bulging toward -Z."""
    prof = [(r * math.sin(a), -h * math.cos(a)) for a in np.linspace(0, math.pi / 2, rows + 1)]
    prof[-1] = (prof[-1][0], prof[-1][1], True)
    return lathe(prof + [(r * 0.98, 0.004, True)], seg, mirror=0.0)


def stud(half: float, h: float) -> Piece:
    """A square pyramid stud, flat-faced, on its base (z = 0), pointing -Z."""
    r = half * math.sqrt(2)
    prof = [(0.0, -h, True), (r * 0.35, -h * 0.75, True), (r, -h * 0.15, True), (r, 0.004, True)]
    return lathe(prof, 4, flat=True, th0=math.pi / 4, th1=math.pi / 4 + TAU)


def on_surface(q: Piece, pos, normal) -> Piece:
    """A rivet or stud (made bulging toward -Z) set on a surface at pos,
    bulging out along normal."""
    return q.moved(align(-np.asarray(normal, float)), pos)


def tube(path: np.ndarray, r: float, segr: int = 8) -> Piece:
    """A round tube along a path (K x 3), with rounded ends."""
    K = len(path)
    T = np.gradient(path, axis=0)
    T /= np.linalg.norm(T, axis=1, keepdims=True)
    Nv = np.zeros_like(path)
    ref = np.array([0.0, 0.0, 1.0]) if abs(T[0, 2]) < 0.9 else np.array([1.0, 0.0, 0.0])
    Nv[0] = np.cross(T[0], ref)
    Nv[0] /= np.linalg.norm(Nv[0])
    for k in range(1, K):
        v = Nv[k - 1] - T[k] * np.dot(Nv[k - 1], T[k])
        Nv[k] = v / np.linalg.norm(v)
    Bv = np.cross(T, Nv)
    s_ = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))])
    phi = np.linspace(0, TAU, segr + 1)
    ring_n = np.cos(phi)[None, :, None] * Nv[:, None] + np.sin(phi)[None, :, None] * Bv[:, None]
    ring_p = path[:, None] + r * ring_n
    ring_a = np.stack([np.repeat(s_[:, None], segr + 1, 1), np.repeat(phi[None] * r, K, 0)], 2)
    P, N, A = [], [], []
    for k in range(K - 1):
        for j in range(segr):
            q = [(k, j), (k, j + 1), (k + 1, j + 1), (k + 1, j)]
            for tri in ((0, 1, 2), (0, 2, 3)):
                P.append([ring_p[q[t]] for t in tri])
                N.append([ring_n[q[t]] for t in tri])
                A.append([ring_a[q[t]] for t in tri])
    body = Piece(np.array(P), np.array(N), np.array(A))
    caps = []
    for k, sign in ((0, -1.0), (K - 1, 1.0)):
        cap = sphere(r, 8, 4, mirror=None)
        caps.append(cap.moved(np.eye(3), path[k]))
    return join([body] + caps)


def strap(profile, th_c: float, width: float, thick: float) -> Piece:
    """A metal strap lying on a lathed surface along its profile [(r, z)]
    at angle th_c: its face, raised `thick`, and its two sides."""
    pr = np.array([(x[0], x[1]) for x in profile], float)
    rm = pr[:, 0].mean()
    dt = width / (rm + thick) / 2
    face = lathe([(r + thick, z) for r, z in pr], 4, th0=th_c - dt, th1=th_c + dt)
    sides = []
    for t, sgn in ((th_c - dt, -1.0), (th_c + dt, 1.0)):
        side_n = sgn * np.array([-math.sin(t), math.cos(t), 0.0])
        P, N, A = [], [], []
        b = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(pr, axis=0), axis=1))])
        for i in range(len(pr) - 1):
            q = []
            for k, off in ((i, 0.0), (i, thick), (i + 1, thick), (i + 1, 0.0)):
                r, z = pr[k]
                q.append((np.array([(r + off) * math.cos(t), (r + off) * math.sin(t), z]), np.array([off, b[k]])))
            for tri in ((0, 1, 2), (0, 2, 3)):
                P.append([q[x][0] for x in tri])
                N.append([side_n] * 3)
                A.append([q[x][1] for x in tri])
        sides.append(Piece(np.array(P), np.array(N), np.array(A)))
    return join([face] + sides)


def ring_of(q: Piece, count: int, radius: float, z: float, phase: float = 0.0, lean=None) -> list[Piece]:
    """`count` copies of a rivet or stud round a band of `radius` at z
    (`lean` turns each one's normal up or down, for sloped bands)."""
    out = []
    for k in range(count):
        t = phase + TAU * k / count
        n = np.array([math.cos(t), math.sin(t), 0.0 if lean is None else lean])
        out.append(on_surface(q, [radius * math.cos(t), radius * math.sin(t), z], n))
    return out


def band(top: float, bottom: float, r: float, lip: float = 0.016, inner: float | None = None,
         close_top: bool = False, close_bottom: bool = False, seg: int = 40) -> Piece:
    """A metal band with rounded edges, from z = top to bottom at radius r;
    it closes in to R_IN at a closed end, else tucks in to `inner`."""
    ins = inner if inner is not None else r - 0.03
    prof = [(R_IN if close_top else ins, top, True), (r - lip, top, True)]
    prof += arc(r - lip, top + lip, lip, lip, -math.pi / 2, 0.0, 5, sharp_ends=False)[1:]
    prof += arc(r - lip, bottom - lip, lip, lip, 0.0, math.pi / 2, 5, sharp_ends=False)
    prof += [(R_IN if close_bottom else ins, bottom, True)]
    prof[-2] = (prof[-2][0], prof[-2][1], True)
    return lathe(prof, seg)


def socket_wood() -> dict[str, list[Piece]]:
    """Iron-banded turned collar: a bulging ring of the material between
    two riveted bands, held by four straps."""
    core_prof = [(R_IN, 0.05, True), (0.29, 0.05, True), (0.300, 0.08), (0.308, 0.13), (0.308, 0.20),
                 (0.298, 0.26), (0.285, 0.30, True), (R_IN, 0.30, True)]
    core = lathe(core_prof, 36, mirror=0.0)
    fit = [band(-TUCK, 0.072, 0.322, close_top=True, inner=0.28),
           band(0.285, HEIGHT, 0.316, close_bottom=True, inner=0.27)]
    rivet = dome(0.017, 0.011)
    fit += ring_of(rivet, 6, 0.322, 0.026, phase=math.pi / 6)
    fit += ring_of(rivet, 6, 0.316, 0.322, phase=math.pi / 6)
    along = [(0.300, 0.075), (0.304, 0.10), (0.308, 0.13), (0.308, 0.20), (0.302, 0.24), (0.293, 0.28)]
    for k in range(4):
        t = math.pi / 4 + k * math.pi / 2
        fit.append(strap(along, t, 0.05, 0.011))
        fit.append(on_surface(dome(0.013, 0.009), [0.319 * math.cos(t), 0.319 * math.sin(t), 0.165],
                              [math.cos(t), math.sin(t), 0.0]))
    return {"core": [core], "fit": fit}


def socket_stone() -> dict[str, list[Piece]]:
    """Bound octagonal block: a faceted block of the material under a
    thick plate, girt by a studded band, on a foot."""
    ph = math.pi / 8
    core = lathe([(R_IN, 0.03, True), (0.272, 0.03, True), (0.300, 0.058, True), (0.300, 0.300, True),
                  (0.276, 0.330, True), (R_IN, 0.330, True)], 8, flat=True, th0=ph, th1=ph + TAU)
    fit = [lathe([(R_IN, -TUCK, True), (0.320, -TUCK, True), (0.320, 0.028, True), (0.296, 0.046, True),
                  (0.27, 0.046, True)], 8, flat=True, th0=ph, th1=ph + TAU),
           lathe([(0.29, 0.150, True), (0.314, 0.152, True), (0.314, 0.208, True), (0.29, 0.210, True)], 8,
                 flat=True, th0=ph, th1=ph + TAU),
           lathe([(0.27, 0.318, True), (0.306, 0.320, True), (0.314, 0.334, True), (0.314, HEIGHT, True),
                  (R_IN, HEIGHT, True)], 8, flat=True, th0=ph, th1=ph + TAU)]
    apothem = 0.314 * math.cos(math.pi / 8)
    fit += ring_of(stud(0.019, 0.016), 8, apothem, 0.180)
    return {"core": [core], "fit": fit}


def socket_metal() -> dict[str, list[Piece]]:
    """Riveted ferrule: a band of the material between flared lips, with a
    riveted ring round its middle."""
    core = lathe([(R_IN, 0.05, True), (0.292, 0.05, True), (0.296, 0.09), (0.298, 0.18), (0.296, 0.27),
                  (0.292, 0.31, True), (R_IN, 0.31, True)], 36, mirror=0.0)
    top = [(R_IN, -TUCK, True), (0.318, -TUCK, True)] + arc(0.318, -0.002, 0.020, 0.018, -math.pi / 2,
                                                             math.pi / 2, 7, sharp_ends=False)[1:]
    top += [(0.304, 0.050), (0.296, 0.072, True), (0.28, 0.072, True)]
    bottom = [(0.28, 0.288, True), (0.296, 0.288, True), (0.304, 0.310)]
    bottom += arc(0.318, 0.352, 0.020, 0.018, -math.pi / 2, math.pi / 2, 7, sharp_ends=False)
    bottom += [(0.318, HEIGHT + 0.012, True), (R_IN, HEIGHT + 0.012, True)]
    fit = [lathe(top, 40), lathe(bottom, 40), band(0.150, 0.210, 0.316, lip=0.012, inner=0.29)]
    fit += ring_of(dome(0.015, 0.010), 8, 0.316, 0.180, phase=math.pi / 8)
    return {"core": [core], "fit": fit}


def socket_gem() -> dict[str, list[Piece]]:
    """Crown setting: a waisted metal cup set with four domed stones of
    the material in bezels, beaded round its rim."""
    cup = [(R_IN, -TUCK, True), (0.318, -TUCK, True), (0.328, -0.004), (0.326, 0.022), (0.316, 0.040, True),
           (0.292, 0.064), (0.276, 0.12), (0.272, 0.18), (0.276, 0.24), (0.290, 0.30), (0.306, 0.330, True),
           (0.314, 0.345), (0.306, 0.362, True), (R_IN, 0.362, True)]
    fit = [lathe(cup, 40)]
    fit += ring_of(dome(0.011, 0.008), 12, 0.327, 0.010, phase=math.pi / 12)
    glow = []
    for k in range(4):
        t = k * math.pi / 2
        n = np.array([math.cos(t), math.sin(t), 0.0])
        at = 0.272 * n + np.array([0, 0, 0.18])
        bezel = torus(0.060, 0.011, 20, 6).moved(align(n), at + 0.006 * n)
        fit.append(bezel)
        gem = lathe([(r_, -h_) for r_, h_ in
                     [(0.0, 0.040), (0.020, 0.036), (0.036, 0.027), (0.047, 0.015), (0.053, 0.004)]]
                    + [(0.053, 0.010, True)], 16, mirror=0.0)
        glow.append(gem.moved(align(-n), at + 0.004 * n))
    return {"fit": fit, "glow": glow}


def socket_elemental() -> dict[str, list[Piece]]:
    """Orb cage: a round bulb of the material caged by six curved bars and
    a ring, between two collars."""
    phi = np.linspace(0.2, math.pi - 0.2, 16)
    bulb = lathe([(0.30 * math.sin(a), 0.18 - 0.19 * math.cos(a)) for a in phi], 36, mirror=0.0)
    fit = [band(-TUCK, 0.045, 0.228, close_top=True, inner=0.17),
           band(0.315, HEIGHT + 0.01, 0.228, close_bottom=True, inner=0.17)]
    fit.append(torus(0.322, 0.013).moved(np.eye(3), [0, 0, 0.18]))
    for k in range(6):
        t = math.pi / 6 + k * math.pi / 3
        a = np.linspace(0.62, math.pi - 0.62, 12)
        rr = 0.30 * np.sin(a) + 0.018
        path = np.stack([rr * math.cos(t), rr * math.sin(t), 0.18 - 0.19 * np.cos(a)], 1)
        fit.append(tube(path, 0.012, 6))
    return {"fit": fit, "glow": [bulb]}


def socket_organic() -> dict[str, list[Piece]]:
    """Lashed wrap: a cord of the material wound round a sleeve of it,
    between two studded rings."""
    sleeve = lathe([(R_IN, 0.04, True), (0.255, 0.04, True), (0.258, 0.06), (0.258, 0.30), (0.255, 0.32, True),
                    (R_IN, 0.32, True)], 36, mirror=0.0)
    turns = (0.292 - 0.068) / 0.060
    u = np.linspace(0, 1, int(turns * 24))
    t = u * turns * TAU
    path = np.stack([0.284 * np.cos(t), 0.284 * np.sin(t), 0.068 + u * (0.292 - 0.068)], 1)
    cord = tube(path, 0.029, 8)
    fit = [band(-TUCK, 0.068, 0.326, lip=0.02, close_top=True, inner=0.255),
           band(0.290, HEIGHT + 0.012, 0.326, lip=0.02, close_bottom=True, inner=0.255)]
    fit += ring_of(dome(0.014, 0.010), 6, 0.326, 0.025, phase=0.0)
    fit += ring_of(dome(0.014, 0.010), 6, 0.326, 0.331, phase=math.pi / 6)
    return {"core": [sleeve, cord], "fit": fit}


def socket_cosmic() -> dict[str, list[Piece]]:
    """Orbit ring: a barrel of the material between two collars, ringed by
    a tilted orbit carrying two round stones of it."""
    core = lathe([(R_IN, 0.045, True), (0.268, 0.045, True), (0.282, 0.08), (0.290, 0.18), (0.282, 0.28),
                  (0.268, 0.315, True), (R_IN, 0.315, True)], 36, mirror=0.0)
    fit = [band(-TUCK, 0.065, 0.314, close_top=True, inner=0.26),
           band(0.295, HEIGHT + 0.015, 0.314, close_bottom=True, inner=0.26)]
    tilt = rot_x(18.0)
    fit.append(torus(0.37, 0.016, 56, 8).moved(tilt, [0, 0, 0.18]))
    for sgn in (-1.0, 1.0):
        path = np.array([[sgn * x, 0.0, 0.18] for x in np.linspace(0.28, 0.37, 6)])
        fit.append(tube(path, 0.011, 6))
    glow = []
    for sgn in (-1.0, 1.0):
        at = tilt @ np.array([0.0, sgn * 0.37, 0.0]) + np.array([0, 0, 0.18])
        glow.append(sphere(0.045).moved(np.eye(3), at))
    return {"core": [core], "fit": fit, "glow": glow}


DESIGNS = {
    "wood": socket_wood,
    "stone": socket_stone,
    "metal": socket_metal,
    "gem": socket_gem,
    "elemental": socket_elemental,
    "organic": socket_organic,
    "cosmic": socket_cosmic,
}

# ---------------------------------------------------------------------------
# UVs, baking and painting
# ---------------------------------------------------------------------------
ATLAS = 1024  # the fittings' maps
GUTTER = 6  # texels between charts
# a core wears its material's slab look (tools/slabs/block.py): its UVs land
# in the slab texture's top face, whose texels are ATLAS-sized too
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
    fits = [(t, q) for t in TYPES for q in sockets[t]["fit"]]
    items = []
    for t, q in fits:
        q.uv = np.zeros_like(q.a)
        for tri in charts_of(q):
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
    for k, t in enumerate(TYPES):
        for j, q in enumerate(sockets[t].get("core", []) + sockets[t].get("glow", [])):
            a = q.a - q.a.reshape(-1, 2).min(0)
            ext = a.reshape(-1, 2).max(0) * crho
            room = np.array([w - 48, h - 48]) - ext
            frac = np.array([(0.13 + 0.37 * k + 0.21 * j) % 1.0, (0.29 + 0.53 * k + 0.31 * j) % 1.0])
            off = np.array([x0 + 24, y0 + 24]) + np.maximum(room, 0) * frac
            xy = a * crho + off
            q.uv = np.stack([xy[..., 0] / ATLAS, 1 - xy[..., 1] / ATLAS], -1)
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
    shaft = lathe([(0.16, -0.05), (0.16, 1.2)], 24)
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
    fits = [(k, q) for k, t in enumerate(TYPES) for q in sockets[t]["fit"]]
    P = np.concatenate([q.p for _, q in fits])
    VN = np.concatenate([q.vn for _, q in fits])
    UV = np.concatenate([q.uv for _, q in fits])
    CV = np.concatenate([convexity(q) for _, q in fits])
    G = np.concatenate([np.full(len(q.p), k) for k, q in fits])
    # occluders: every piece of each type, and the handle and head, which
    # every type has round it (moved apart per type, so a group sees its own)
    occ, ogrp = [], []
    for k, t in enumerate(TYPES):
        for q in sockets[t]["fit"] + sockets[t].get("core", []) + sockets[t].get("glow", []) + [context(t)]:
            occ.append(q.p)
            ogrp.append(np.full(len(q.p), k))
    occ = np.concatenate(occ)
    ogrp = np.concatenate(ogrp)
    gstart = np.searchsorted(ogrp, np.arange(len(TYPES)), "left")
    gend = np.searchsorted(ogrp, np.arange(len(TYPES)), "right")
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
    sockets = {t: DESIGNS[t]() for t in TYPES}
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

    for k, t in enumerate(TYPES):
        at = np.array([k * SPACING, 0.0, 0.0])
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
        "types": TYPES,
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
    shots = [
        # head, handle, socket type, tier, socket material, size
        ("pine", "balsa", "wood", 0, "birch", 1.0),
        ("granite", "oak", "stone", 1, "marble", 1.05),
        ("iron", "willow", "metal", 2, "silver", 1.1),
        ("ruby", "bamboo", "gem", 3, "jade", 1.15),
        ("obsidian", "leather", "elemental", 4, "lightning", 1.2),
        ("dragonscale", "feather", "organic", 5, "slime", 1.25),
        ("meteorite", "emberstone", "cosmic", 6, "nebula", 1.3),
        ("diamond", "glyphstone", "gem", 7, "amethyst", 1.35),
    ]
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
        "-- the sockets, one per kind of material, made of a fitting (`Fit`, worn",
        "-- in the metal of the socket material's rarity, SurfaceAppearance",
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
        "-- other heads).",
        "",
        "export type Part = { name: string, triangles: number, min: Vector3, max: Vector3, offset: Vector3 }",
        "export type Fit = { axis: Vector2, seat: number, socket: number, collar: number, trim: boolean }",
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
            f"trim = {'true' if r['id'] in trims else 'false'} }},")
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
