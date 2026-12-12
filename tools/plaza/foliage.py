#!/usr/bin/env python3
"""Leafy shapes for the plaza's plants (kit_props.py): trees, bushes,
hedges and pot plants built of leaves rather than cubes.

A clump of leaves is a lumpy ball in a dark green (so no gap shows
through) covered in leaves: each a pointed oval folded a little along its
midrib, its tip drooping, set on the ball's surface pointing outward and
up, so the clump's outline is ragged with leaf tips. Leaves higher on a
clump are lighter, lower and inner ones darker, every leaf a little
different in size, shade and hue. Limbs and trunks are tapered tubes in
bark along a bent spine. A pine is tiers of drooping needle sprays round a
dark cone. Flowers are five-petalled stars with a yellow heart.

Everything here but the bark wears flat colour (the atlas's white cell),
so the leaves keep the colours they are given. Only numpy and the kit.
"""

from __future__ import annotations

import contextlib

import numpy as np

import kit
import plaza_skin
from kit import Part, polygon

Y = np.array([0.0, 1.0, 0.0])


def unit(v) -> np.ndarray:
    v = np.asarray(v, float)
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)


def hexes(*codes: str) -> np.ndarray:
    return np.array([plaza_skin.rgb(c) for c in codes])


def mix(a, b, t) -> np.ndarray:
    t = np.asarray(t, float)
    if t.ndim == 1:
        t = t[:, None]
    return np.asarray(a, float) * (1 - t) + np.asarray(b, float) * t


@contextlib.contextmanager
def plain():
    """Kit faces built inside wear flat colour (the atlas's white cell),
    whatever colour they are built in."""
    old = kit.SKIN
    wuv = np.array(plaza_skin.white_uv(), float)
    kit.SKIN = lambda w, cols, seed: [(w, np.tile(wuv, (len(w), 1)), cols)]
    try:
        yield
    finally:
        kit.SKIN = old


def add_flat(p: Part, tris, cols) -> None:
    tris = np.asarray(tris, float).reshape(-1, 3, 3)
    cols = np.clip(np.asarray(cols, float).reshape(-1, 3, 3), 0, 1)
    uv = np.broadcast_to(np.array(plaza_skin.white_uv(), np.float32), (len(tris), 3, 2))
    p.add(tris, cols, uv)


# ------------------------------------------------------------------ shapes


def ico(sub: int = 1) -> tuple[np.ndarray, np.ndarray]:
    """A unit icosphere: its corners and its faces (wound outward)."""
    t = (1 + 5 ** 0.5) / 2
    verts = [unit(v) for v in ((-1, t, 0), (1, t, 0), (-1, -t, 0), (1, -t, 0), (0, -1, t), (0, 1, t), (0, -1, -t),
                               (0, 1, -t), (t, 0, -1), (t, 0, 1), (-t, 0, -1), (-t, 0, 1))]
    faces = [(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6),
             (7, 1, 8), (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9), (4, 9, 5), (2, 4, 11), (6, 2, 10),
             (8, 6, 7), (9, 8, 1)]
    for _ in range(sub):
        cache: dict[tuple[int, int], int] = {}

        def mid(a: int, b: int) -> int:
            key = (min(a, b), max(a, b))
            if key not in cache:
                verts.append(unit((verts[a] + verts[b]) / 2))
                cache[key] = len(verts) - 1
            return cache[key]

        nf = []
        for a, b, c in faces:
            ab, bc, ca = mid(a, b), mid(b, c), mid(c, a)
            nf += [(a, ab, ca), (b, bc, ab), (c, ca, bc), (ab, bc, ca)]
        faces = nf
    v, f = np.array(verts), np.array(faces)
    n = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
    flip = np.einsum("ij,ij->i", n, v[f].mean(1)) < 0
    f[flip] = f[flip][:, ::-1]
    return v, f


def blob(p: Part, centre, radii, lo, hi, rng: np.random.Generator, sub: int = 1, wobble: float = 0.12) -> None:
    """A lumpy ball: colour `lo` at its bottom to `hi` at its top."""
    v, f = ico(sub)
    r = 1 + wobble * rng.uniform(-1, 1, len(v))
    pos = np.asarray(centre, float) + v * np.asarray(radii, float) * r[:, None]
    col = mix(lo, hi, (v[:, 1] + 1) / 2)
    add_flat(p, pos[f], col[f])


def rounded_box(p: Part, centre, size, lo, hi, c: float) -> None:
    """A box with its edges cut back by c: colour `lo` at its bottom to
    `hi` at its top (a hedge's core)."""
    first = len(p._p)
    with plain():
        kit.block(p, kit.T(*centre), size, hi, c=c)
    # then darken toward the bottom, corner by corner
    y0, y1 = centre[1] - size[1] / 2, centre[1] + size[1] / 2
    for i in range(first, len(p._p)):
        t = np.clip((p._p[i][..., 1] - y0) / max(y1 - y0, 1e-6), 0, 1)[..., None]
        p._c[i] = (np.asarray(lo, float) * (1 - t) + np.asarray(hi, float) * t).astype(np.float32)


def leaves(p: Part, base, along, up, length, width, cb, ct, fold: float = 0.3, droop: float = 0.12) -> None:
    """Leaves from `base` toward their tips along `along`, facing `up`
    (n of each): a pointed oval, its halves lifted `fold` of their width
    off the midrib, its tip dropped `droop` of its length; colour `cb` at
    its base to `ct` at its tip."""
    base, along, up = (np.asarray(a, float).reshape(-1, 3) for a in (base, along, up))
    length, width = np.asarray(length, float).ravel(), np.asarray(width, float).ravel()
    side = unit(np.cross(along, up))
    up = unit(np.cross(side, along))

    def at(a: float, s: float) -> np.ndarray:
        return (base + along * (a * length)[:, None] + side * (s * width)[:, None]
                + up * (abs(s) * width * fold)[:, None] - Y * (droop * length * a * a)[:, None])

    b, t = at(0, 0), at(1, 0)
    l1, l2, r1, r2 = at(0.3, 0.5), at(0.68, 0.42), at(0.3, -0.5), at(0.68, -0.42)
    tris = np.stack([np.stack(q, 1) for q in ((b, l1, l2), (b, l2, t), (b, t, r2), (b, r2, r1))], 1)
    cb, ct = np.broadcast_to(cb, base.shape), np.broadcast_to(ct, base.shape)
    m1, m2 = mix(cb, ct, 0.35), mix(cb, ct, 0.7)
    cols = np.stack([np.stack(q, 1) for q in ((cb, m1, m2), (cb, m2, ct), (cb, ct, m2), (cb, m2, m1))], 1)
    add_flat(p, tris, cols)


def stars(p: Part, centre, normal, r, petal, heart, cup: float = 0.18) -> None:
    """Five-petalled flowers of radius r at `centre`, facing `normal`, their
    heart raised a little (a cup)."""
    centre, normal = np.asarray(centre, float).reshape(-1, 3), unit(np.asarray(normal, float).reshape(-1, 3))
    r = np.broadcast_to(np.asarray(r, float), (len(centre),))
    e1 = unit(np.cross(normal, np.where(np.abs(normal[:, 1:2]) > 0.9, [[1.0, 0, 0]], [[0, 1.0, 0]])))
    e2 = np.cross(normal, e1)
    ang = np.arange(10) * np.pi / 5
    rad = np.where(np.arange(10) % 2 == 0, 1.0, 0.42)
    ring = (centre[:, None, :] + (np.cos(ang) * rad)[None, :, None] * e1[:, None, :] * r[:, None, None]
            + (np.sin(ang) * rad)[None, :, None] * e2[:, None, :] * r[:, None, None])
    mid = centre + normal * (r * cup)[:, None]
    k = np.arange(10)
    tris = np.stack([np.broadcast_to(mid[:, None, :], ring.shape), ring[:, k], ring[:, (k + 1) % 10]], 2)
    petal = np.broadcast_to(np.asarray(petal, float).reshape(-1, 3), centre.shape)
    heart = np.broadcast_to(np.asarray(heart, float).reshape(-1, 3), centre.shape)
    pc = np.broadcast_to(petal[:, None, None, :], tris.shape)
    cols = pc * np.array([0.86, 1.0, 1.0])[None, None, :, None]
    add_flat(p, tris.reshape(-1, 3, 3), cols.reshape(-1, 3, 3))
    # the heart: a small raised pentagon over the middle
    h5 = np.arange(5) * 2 * np.pi / 5
    hr = (r * 0.26)[:, None, None]
    hring = (mid[:, None, :] + normal[:, None, :] * (r * 0.05)[:, None, None]
             + (np.cos(h5)[None, :, None] * e1[:, None, :] + np.sin(h5)[None, :, None] * e2[:, None, :]) * hr)
    top = mid + normal * (r * 0.12)[:, None]
    j = np.arange(5)
    htris = np.stack([np.broadcast_to(top[:, None, :], hring.shape), hring[:, j], hring[:, (j + 1) % 5]], 2)
    hc = np.broadcast_to(heart[:, None, None, :], htris.shape) * np.array([1.0, 0.85, 0.85])[None, None, :, None]
    add_flat(p, htris.reshape(-1, 3, 3), hc.reshape(-1, 3, 3))


# ------------------------------------------------------------------ surfaces


def on_ellipsoid(centre, radii, n: int, rng: np.random.Generator, below: float = 0.35):
    """About n points spread over an ellipsoid and its outward normals,
    fewer on its underside (kept with chance `below`)."""
    i = np.arange(n) + 0.5
    phi = np.arccos(1 - 2 * i / n)
    theta = np.pi * (1 + 5 ** 0.5) * i
    u = np.stack([np.cos(theta) * np.sin(phi), np.cos(phi), np.sin(theta) * np.sin(phi)], 1)
    u = unit(u + rng.normal(size=u.shape) * 0.1)
    keep = (u[:, 1] > -0.3) | (rng.random(len(u)) < below)
    u = u[keep]
    radii = np.asarray(radii, float)
    return np.asarray(centre, float) + u * radii, unit(u / radii)


def ellipsoid_area(radii) -> float:
    a, b, c = (float(x) for x in radii)
    q = 1.6075
    return 4 * np.pi * (((a * b) ** q + (a * c) ** q + (b * c) ** q) / 3) ** (1 / q)


def on_box(centre, size, n: int, rng: np.random.Generator, round_: float):
    """About n points over a box's sides and top (not its bottom), with
    normals that turn round its edges over `round_`."""
    centre, h = np.asarray(centre, float), np.asarray(size, float) / 2
    faces = [(0, 1), (0, -1), (2, 1), (2, -1), (1, 1)]
    areas = np.array([4 * h[(a + 1) % 3] * h[(a + 2) % 3] for a, _ in faces])
    pick = rng.choice(len(faces), size=n, p=areas / areas.sum())
    q = rng.uniform(-1, 1, (n, 3)) * h
    for i, (a, s) in enumerate(faces):
        q[pick == i, a] = s * h[a]
    inner = np.clip(q, -(h - round_), h - round_)
    nrm = unit(q - inner + np.where(np.abs(q - inner).sum(1, keepdims=True) < 1e-6, [[0, 1e-3, 0]], 0))
    return centre + q, nrm


# ------------------------------------------------------------------ clumps


def leaf_dress(p: Part, pos, nrm, centre, height, rng: np.random.Generator, size: float, palette,
               lean: float = 0.55, spread: float = 0.7, depth=(0.8, 0.97), ratio=(0.48, 0.6),
               fold: float = 0.3, droop: float = 0.12, light=(0.6, 1.0)) -> None:
    """Leaves at points `pos` with outward normals `nrm` on a shape round
    `centre` (height `height` across): their bases a little inside it,
    their tips out; lighter toward its top."""
    m = len(pos)
    if m == 0:
        return
    centre = np.asarray(centre, float)
    d = rng.uniform(*depth, m)
    base = centre + (pos - centre) * d[:, None]
    up = unit(nrm + Y * lean + rng.normal(size=(m, 3)) * 0.35)
    t = unit(nrm * 0.8 + rng.normal(size=(m, 3)) * spread)
    along = t - up * np.einsum("ij,ij->i", t, up)[:, None]
    weak = np.linalg.norm(along, axis=1) < 0.2
    along[weak] = np.cross(up[weak], [0.0, 0.0, 1.0]) + np.cross(up[weak], [1.0, 0.0, 0.0]) * 0.5
    along = unit(along)
    length = size * rng.uniform(0.8, 1.22, m)
    width = length * rng.uniform(*ratio, m)
    h = np.clip((pos[:, 1] - (centre[1] - height / 2)) / max(height, 1e-6), 0, 1)
    palette = np.asarray(palette, float)
    col = palette[rng.integers(len(palette), size=m)] * (light[0] + (light[1] - light[0]) * h)[:, None]
    col = col * rng.uniform(0.92, 1.06, m)[:, None]
    leaves(p, base, along, up, length, width, col * 0.74, np.clip(col * 1.06, 0, 1), fold=fold, droop=droop)


def clump(p: Part, centre, radii, rng: np.random.Generator, size: float, palette, cover: float = 0.8,
          core=None, lean: float = 0.55, flowers=None, light=(0.6, 1.0), ratio=(0.48, 0.6), below: float = 0.35,
          droop: float = 0.12) -> None:
    """A ball of leaves `size` long round `centre` (radii), over a dark
    core (`core`: its colours bottom and top; by default the palette's
    darkest, darker). `flowers`: (how many, petal colours, heart, radius)."""
    centre, radii = np.asarray(centre, float), np.asarray(radii, float)
    palette = np.asarray(palette, float)
    if core is None:
        dark = palette[np.argmin(palette.sum(1))]
        core = (dark * 0.42, dark * 0.62)
    blob(p, centre, radii * 0.84, core[0], core[1], rng)
    leaf_area = 0.56 * size * size * float(np.mean(ratio))
    n = int(cover * ellipsoid_area(radii) / leaf_area)
    pos, nrm = on_ellipsoid(centre, radii, n, rng, below=below)
    leaf_dress(p, pos, nrm, centre, 2 * radii[1], rng, size, palette, lean=lean, light=light, ratio=ratio,
               droop=droop)
    if flowers:
        count, petals, heart, r = flowers
        fpos, fnrm = on_ellipsoid(centre, radii * 1.02, int(count * 1.6), rng, below=0.0)
        keep = fnrm[:, 1] > -0.15
        fpos, fnrm = fpos[keep][:count], fnrm[keep][:count]
        petals = np.asarray(petals, float)
        cols = petals[rng.integers(len(petals), size=len(fpos))] * rng.uniform(0.93, 1.03, len(fpos))[:, None]
        stars(p, fpos, unit(fnrm + Y * 0.6), r * rng.uniform(0.8, 1.2, len(fpos)), cols, heart)


# ------------------------------------------------------------------ wood


def limb(p: Part, pts, radii, col, seg: int = 7, cap: bool = False, shade_base: float = 1.0) -> None:
    """A tapered tube along the points `pts` (radius `radii` at each), in
    bark: each ring a little darker toward the first (`shade_base` there)."""
    pts, radii = np.asarray(pts, float), np.asarray(radii, float)
    n = len(pts)
    tan = np.zeros_like(pts)
    tan[0], tan[-1] = pts[1] - pts[0], pts[-1] - pts[-2]
    if n > 2:
        tan[1:-1] = pts[2:] - pts[:-2]
    tan = unit(tan)
    ref = np.array([1.0, 0, 0]) if abs(tan[0][0]) < 0.9 else np.array([0, 0, 1.0])
    nv = unit(np.cross(tan[0], ref))
    rings = []
    ang = np.arange(seg) * 2 * np.pi / seg
    for i in range(n):
        if i:
            nv = unit(nv - tan[i] * (nv @ tan[i]))
        bv = np.cross(tan[i], nv)
        rings.append(pts[i] + radii[i] * (np.cos(ang)[:, None] * nv + np.sin(ang)[:, None] * bv))
    col = np.asarray(col, float)
    for i in range(n - 1):
        k = shade_base + (1 - shade_base) * (i / max(n - 2, 1))
        c = np.clip(col * k, 0, 1)
        inside = (pts[i] + pts[i + 1]) / 2
        for s in range(seg):
            t = (s + 1) % seg
            polygon(p, np.eye(4), [rings[i][s], rings[i][t], rings[i + 1][t], rings[i + 1][s]], c, outward=inside)
    if cap:
        polygon(p, np.eye(4), list(rings[-1]), col, outward=pts[-1] - tan[-1])


def spine(a, b, bend, rng: np.random.Generator, n: int = 5) -> np.ndarray:
    """n points from a to b, bowed sideways by up to `bend` studs."""
    a, b = np.asarray(a, float), np.asarray(b, float)
    t = np.linspace(0, 1, n)[:, None]
    d = unit(b - a)
    side = unit(np.cross(d, unit(rng.normal(size=3))))
    wob = np.sin(np.pi * t) * bend * rng.uniform(0.5, 1.0) + np.sin(2 * np.pi * t) * bend * rng.uniform(-0.3, 0.3)
    return a + (b - a) * t + side * wob


def needles(p: Part, y: float, r: float, rng: np.random.Generator, palette, n: int, droop: float = 0.45,
            width: float = 0.7, light: float = 1.0) -> None:
    """A pine's tier at height y: n drooping sprays of needles round the
    trunk, out to radius r, with a dark cone under them."""
    a = 2 * np.pi * (np.arange(n) + rng.uniform(-0.25, 0.25, n)) / n + rng.uniform(0, 2 * np.pi)
    out = np.stack([np.cos(a), np.zeros(n), np.sin(a)], 1)
    dip = rng.uniform(droop * 0.8, droop * 1.2, n)
    along = unit(out - Y * dip[:, None])
    base = out * 0.18 * r + Y * (y + rng.uniform(-0.15, 0.15, n))[:, None]
    up = unit(Y - along * along[:, 1:2])
    length = r * rng.uniform(0.9, 1.1, n)
    w = (2 * np.pi * r / n) * width * rng.uniform(0.9, 1.15, n)
    palette = np.asarray(palette, float)
    col = palette[rng.integers(len(palette), size=n)] * (light * rng.uniform(0.9, 1.05, n))[:, None]
    leaves(p, base, along, up, length, w, col * 0.62, np.clip(col * 1.08, 0, 1), fold=0.35, droop=0.18)
    dark = palette[np.argmin(palette.sum(1))]
    drop = r * float(np.mean(dip)) * 0.85
    with plain():
        kit.lathe(p, kit.T(0, y - drop, 0), [(r * 0.8, 0.0), (r * 0.12, drop + 0.25)], 9,
                  [dark * 0.5], cap_bottom=True, cap_top=False)
