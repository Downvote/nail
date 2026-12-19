#!/usr/bin/env python3
"""Deterministic generator for the Nail smithy texture set.

Hand-painted, cartoon-style textures modelled on the texture reference sheet
(stylised low-poly smithy: purple-grey stone, warm orange wood, red banners).

Usage:
    python3 tools/textures/make_textures.py            # write every texture + manifest
    python3 tools/textures/make_textures.py StoneBrick # only the named textures
    python3 tools/textures/make_textures.py --out DIR  # write somewhere else
    # review sheet (surfaces tiled 2x2 next to crops of the reference images):
    python3 tools/textures/make_textures.py --contact-only --contact sheet.png \
        --sheet texture_reference.png --scene scene_reference.png

Only numpy and Pillow are used. Every texture has its own fixed seed, so the
output is identical on every run. The exception is Backdrop, the view over the
courtyard wall: tools/textures/stock_backdrop.py builds it from free (CC0)
stock art, and this script only lists it in the manifest.

Surfaces are 512x512 RGB and tile seamlessly: all noise is periodic (filtered
in the Fourier domain), distance fields are computed with wrap-around, and
shapes are drawn at every wrapped offset that touches the tile.
"""

from __future__ import annotations

import json
import math
import sys
import zlib
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

N = 512                      # surface / decal size
ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "assets" / "textures"

F32 = np.float32


# ----------------------------------------------------------------------------
# small helpers
# ----------------------------------------------------------------------------

def C(h: str) -> np.ndarray:
    """'#rrggbb' -> float32 RGB in 0..1."""
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], F32) / 255.0


def seed_of(name: str) -> int:
    return zlib.crc32(name.encode()) & 0x7FFFFFFF


def rng_for(name: str, salt: int = 0) -> np.random.Generator:
    return np.random.default_rng(seed_of(name) + 7919 * salt)


def sstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def mix(a, b, t):
    """Blend colour images / colours a->b by t (t broadcast over channels)."""
    t = np.asarray(t, F32)
    if t.ndim == 2 and (np.ndim(a) in (1, 3) or np.ndim(b) in (1, 3)):
        t = t[..., None]
    return a + (b - a) * t


def lum(img):
    return img[..., 0] * 0.3 + img[..., 1] * 0.59 + img[..., 2] * 0.11


def coords(h=N, w=N):
    y, x = np.mgrid[0:h, 0:w].astype(F32)
    return x + 0.5, y + 0.5


def wrapd(d, period=N):
    """Periodic signed offset in [-period/2, period/2)."""
    return (d + period / 2) % period - period / 2


# ----------------------------------------------------------------------------
# periodic filtering and noise (Fourier domain: perfectly tileable)
# ----------------------------------------------------------------------------

def _gauss_kernel(shape, sx, sy=None, angle=0.0):
    h, w = shape
    sy = sx if sy is None else sy
    fy = np.fft.fftfreq(h).astype(F32)[:, None]
    fx = np.fft.rfftfreq(w).astype(F32)[None, :]
    if angle:
        ca, sa = math.cos(angle), math.sin(angle)
        u = fx * ca + fy * sa
        v = -fx * sa + fy * ca
    else:
        u, v = fx, fy
    return np.exp(-2.0 * math.pi ** 2 * ((u * sx) ** 2 + (v * sy) ** 2)).astype(F32)


def blur(img, s, sy=None, angle=0.0):
    """Periodic gaussian blur (sigma s along the angle axis, sy across it)."""
    if s <= 0 and (sy is None or sy <= 0):
        return img
    img = np.asarray(img, F32)
    if img.ndim == 3:
        return np.stack([blur(img[..., c], s, sy, angle) for c in range(img.shape[2])], -1)
    k = _gauss_kernel(img.shape, s, sy, angle)
    return np.fft.irfft2(np.fft.rfft2(img) * k, s=img.shape).astype(F32)


def blur_pad(img, s):
    """Non-periodic gaussian blur (zero padding) for decals and sprites."""
    p = int(math.ceil(3 * s)) + 2
    img = np.asarray(img, F32)
    pad = ((p, p), (p, p)) + ((0, 0),) * (img.ndim - 2)
    out = blur(np.pad(img, pad), s)
    return out[p:-p, p:-p]


def noise(rng, s, sy=None, angle=0.0, shape=(N, N)):
    """Periodic smooth noise with unit standard deviation."""
    n = blur(rng.standard_normal(shape).astype(F32), s, sy, angle)
    n -= n.mean()
    return n / (n.std() + 1e-9)


def fbm(rng, s, octaves=3, gain=0.5, shape=(N, N), sy=None, angle=0.0):
    out = np.zeros(shape, F32)
    amp, tot = 1.0, 0.0
    for _ in range(octaves):
        out += amp * noise(rng, s, None if sy is None else sy, angle, shape)
        tot += amp
        amp *= gain
        s *= 0.5
        if sy is not None:
            sy *= 0.5
    return out / tot


def patches(n, thresh, soft=0.15):
    """Soft-edged painted patches from a noise field."""
    return sstep(thresh - soft, thresh + soft, n)


# ----------------------------------------------------------------------------
# distance fields (exact euclidean, capped, periodic by default)
# ----------------------------------------------------------------------------

def edt(target, maxd=48):
    """Distance from each pixel to the nearest True pixel of `target` (periodic).

    Exact up to maxd; beyond that the result is >= maxd.
    """
    big = F32(2 * (maxd + 1) ** 2)
    g = np.where(target, F32(0), big).astype(F32)
    for axis in (1, 0):
        out = g.copy()
        for k in range(1, maxd + 1):
            k2 = F32(k * k)
            np.minimum(out, np.roll(g, k, axis) + k2, out=out)
            np.minimum(out, np.roll(g, -k, axis) + k2, out=out)
        g = out
    return np.sqrt(np.minimum(g, big)).astype(F32)


def edt_pad(target, maxd=48):
    """Non-periodic edt (for decals): pad with False so nothing wraps."""
    p = maxd + 1
    t = np.pad(target, p, constant_values=False)
    return edt(t, maxd)[p:-p, p:-p]


def sdf_from_mask(mask, maxd=48, periodic=True, smooth=1.8):
    """Signed distance (negative inside) from a boolean mask."""
    f = edt if periodic else edt_pad
    din = f(~mask, maxd)
    dout = f(mask, maxd)
    sdf = np.where(mask, 0.5 - din, dout - 0.5).astype(F32)
    if smooth:
        sdf = blur(sdf, smooth) if periodic else blur_pad(sdf, smooth)
    return sdf


def cells_from_labels(labels, gap, round_r=0.0, maxd=48, chips=None):
    """Separate a periodic label map into rounded blocks with mortar gaps.

    Returns the signed distance to the block outline (negative inside).
    `chips` is an optional boolean mask cut out of the blocks.
    """
    b = (labels != np.roll(labels, 1, 0)) | (labels != np.roll(labels, 1, 1))
    db = edt(b, maxd) - 0.5
    if round_r > 0:
        core = db > gap / 2 + round_r
        stone = edt(core, maxd) <= round_r
    else:
        stone = db > gap / 2
    if chips is not None:
        stone &= ~chips
    return sdf_from_mask(stone, maxd)


def grad(h, periodic=True):
    if periodic:
        gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5
        gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5
    else:
        gy, gx = np.gradient(h)
    return gx.astype(F32), gy.astype(F32)


LIGHT = np.array([-0.55, -0.75, 1.0], F32)
LIGHT /= np.linalg.norm(LIGHT)


def shade(h, k=1.0, periodic=True):
    """Lambert shading of a height field relative to a flat surface.

    > 0 on slopes facing the top-left light, < 0 on slopes facing away.
    """
    gx, gy = grad(h, periodic)
    nx, ny, nz = -gx * k, -gy * k, np.ones_like(gx)
    inv = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz)
    lam = (nx * LIGHT[0] + ny * LIGHT[1] + nz * LIGHT[2]) * inv
    return (lam - LIGHT[2]).astype(F32)


def facing(sdf, periodic=True):
    """How much the nearest outline faces the top-left (-1..1)."""
    gx, gy = grad(sdf, periodic)
    m = np.sqrt(gx * gx + gy * gy) + 1e-6
    # outward normal = +grad(sdf); top-left facing edge has outward normal (-,-)
    return ((gx * -0.6 + gy * -0.8) / m).astype(F32)


# ----------------------------------------------------------------------------
# anti-aliased drawing with wrap-around
# ----------------------------------------------------------------------------

class Painter:
    """Supersampled greyscale mask painter. Shapes are given in pixel coords
    of the output image; with wrap=True every shape is also drawn at the
    neighbouring periodic offsets so it continues across the tile edges."""

    def __init__(self, w=N, h=None, ss=4, wrap=True):
        self.w, self.h = w, (w if h is None else h)
        self.ss, self.wrap = ss, wrap
        self.im = Image.new("L", (self.w * ss, self.h * ss), 0)
        self.d = ImageDraw.Draw(self.im)

    def _offsets(self, xs, ys, pad=0):
        if not self.wrap:
            return [(0, 0)]
        x0, x1, y0, y1 = min(xs) - pad, max(xs) + pad, min(ys) - pad, max(ys) + pad
        out = []
        for ox in (-self.w, 0, self.w):
            if x1 + ox < 0 or x0 + ox > self.w:
                continue
            for oy in (-self.h, 0, self.h):
                if y1 + oy < 0 or y0 + oy > self.h:
                    continue
                out.append((ox, oy))
        return out

    def polygon(self, pts, fill=255):
        xs = [p[0] for p in pts]
        ys = [p[1] for p in pts]
        s = self.ss
        for ox, oy in self._offsets(xs, ys):
            self.d.polygon([((x + ox) * s, (y + oy) * s) for x, y in pts], fill=fill)

    def ellipse(self, cx, cy, rx, ry=None, fill=255):
        ry = rx if ry is None else ry
        s = self.ss
        for ox, oy in self._offsets([cx - rx, cx + rx], [cy - ry, cy + ry]):
            self.d.ellipse([(cx - rx + ox) * s, (cy - ry + oy) * s,
                            (cx + rx + ox) * s, (cy + ry + oy) * s], fill=fill)

    def rect(self, x0, y0, x1, y1, fill=255):
        self.polygon([(x0, y0), (x1, y0), (x1, y1), (x0, y1)], fill)

    def stroke(self, pts, widths, fill=255, caps=True):
        """Polyline with per-vertex widths (tapered brush stroke)."""
        if np.isscalar(widths):
            widths = [widths] * len(pts)
        pts = [(float(x), float(y)) for x, y in pts]
        left, right = [], []
        n = len(pts)
        for i in range(n):
            x0, y0 = pts[max(i - 1, 0)]
            x1, y1 = pts[min(i + 1, n - 1)]
            dx, dy = x1 - x0, y1 - y0
            l = math.hypot(dx, dy) + 1e-9
            nx, ny = -dy / l, dx / l
            w = widths[i] / 2
            left.append((pts[i][0] + nx * w, pts[i][1] + ny * w))
            right.append((pts[i][0] - nx * w, pts[i][1] - ny * w))
        self.polygon(left + right[::-1], fill)
        if caps:
            for (x, y), w in zip(pts, widths):
                if w > 1.0:
                    self.ellipse(x, y, w / 2, w / 2, fill)

    def result(self):
        im = self.im.resize((self.w, self.h), Image.BOX)
        return np.asarray(im, F32) / 255.0


def tapered(rng, x, y, length, width, angle=0.0, wobble=1.5, n=12, taper=0.7):
    """Points + widths for a tapered brush stroke."""
    ca, sa = math.cos(angle), math.sin(angle)
    ph = rng.uniform(0, 2 * math.pi)
    fr = rng.uniform(0.6, 1.6)
    pts, ws = [], []
    for i in range(n + 1):
        t = i / n
        along = t * length
        off = wobble * math.sin(ph + fr * t * math.pi * 2)
        pts.append((x + ca * along - sa * off, y + sa * along + ca * off))
        ws.append(max(width * (math.sin(math.pi * t) ** taper), 0.3))
    return pts, ws


def sample(tex, xs, ys):
    """Bilinear periodic sampling of a (H,W[,C]) array at float coords."""
    h, w = tex.shape[:2]
    xs = xs - 0.5
    ys = ys - 0.5
    x0 = np.floor(xs).astype(np.int64)
    y0 = np.floor(ys).astype(np.int64)
    fx = (xs - x0).astype(F32)
    fy = (ys - y0).astype(F32)
    x0 %= w
    y0 %= h
    x1 = (x0 + 1) % w
    y1 = (y0 + 1) % h
    if tex.ndim == 3:
        fx = fx[..., None]
        fy = fy[..., None]
    a = tex[y0, x0] * (1 - fx) + tex[y0, x1] * fx
    b = tex[y1, x0] * (1 - fx) + tex[y1, x1] * fx
    return (a * (1 - fy) + b * fy).astype(F32)


def per_label(labels, values):
    """Map each pixel's label to values[index of label in sorted uniques]."""
    uniq, inv = np.unique(labels, return_inverse=True)
    return np.asarray(values)[inv.reshape(labels.shape)], len(uniq)


def label_random(labels, rng, shape=()):
    uniq, inv = np.unique(labels, return_inverse=True)
    vals = rng.standard_normal((len(uniq),) + tuple(shape)).astype(F32)
    return vals[inv.reshape(labels.shape)]


# ----------------------------------------------------------------------------
# output
# ----------------------------------------------------------------------------

def to_u8(img):
    return (np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8)


def bleed_rgb(rgb, alpha, iters=6):
    """Fill colour under transparent pixels with nearby opaque colour so that
    texture filtering never pulls in a dark fringe."""
    a = (alpha > 0.02).astype(F32)
    if a.sum() == 0:
        return rgb
    acc = rgb * a[..., None]
    wsum = a.copy()
    out = rgb.copy()
    filled = a > 0
    s = 2.0
    for _ in range(iters):
        acc_b = blur_pad(acc, s)
        w_b = blur_pad(wsum, s)
        est = acc_b / np.maximum(w_b, 1e-6)[..., None]
        new = (~filled) & (w_b > 1e-4)
        out[new] = est[new]
        filled |= new
        s *= 2
    out[~filled] = (rgb * a[..., None]).sum((0, 1)) / a.sum()
    out[a > 0] = rgb[a > 0]
    return out


def save_png(path, img, alpha=None):
    path.parent.mkdir(parents=True, exist_ok=True)
    if alpha is None:
        im = Image.fromarray(to_u8(img), "RGB")
    else:
        rgb = bleed_rgb(np.clip(img, 0, 1), alpha)
        im = Image.fromarray(np.dstack([to_u8(rgb), to_u8(alpha)]), "RGBA")
    im.save(path, optimize=True)


# ----------------------------------------------------------------------------
# block layouts (label maps)
# ----------------------------------------------------------------------------

def warp_coords(rng, amp, s, shape=(N, N)):
    x, y = coords(shape[0], shape[1])
    if amp <= 0:
        return x, y
    return x + amp * noise(rng, s, shape=shape), y + amp * noise(rng, s, shape=shape)


def bond_rows(rng, heights, mean_w, var=0.3, min_stagger=40, min_w=None):
    """Joint x positions for each row of a running-bond layout (periodic)."""
    min_w = min_w if min_w is not None else mean_w * (1 - var)
    rows = []
    for r in range(len(heights)):
        for _ in range(5000):
            k = max(1, int(round(N / mean_w)))
            w = mean_w * rng.uniform(1 - var, 1 + var, k)
            w = w / w.sum() * N
            if w.min() < min_w:
                continue
            off = rng.uniform(0, N)
            j = np.sort((off + np.concatenate([[0], np.cumsum(w)[:-1]])) % N)
            ok = True
            others = [rows[-1]] if rows else []
            if r == len(heights) - 1 and rows:
                others.append(rows[0])
            for o in others:
                d = np.abs(wrapd(j[:, None] - o[None, :]))
                if d.min() < min_stagger:
                    ok = False
            if ok:
                rows.append(j)
                break
        else:
            raise RuntimeError("could not lay out bond row")
    return rows


def bond_labels(x, y, heights, joints):
    """Label map for rows of the given heights with the given joints."""
    bounds = np.concatenate([[0], np.cumsum(heights)]).astype(F32)
    yy = y % N
    xx = x % N
    row = np.clip(np.searchsorted(bounds, yy, side="right") - 1, 0, len(heights) - 1)
    lab = np.zeros(x.shape, np.int64)
    for r, j in enumerate(joints):
        m = row == r
        idx = np.searchsorted(j, xx[m], side="right") % len(j)
        lab[m] = r * 1000 + idx
    return lab


def add_chips(stone, rng, count, rmin=4, rmax=9, wrap=True):
    """Cut small irregular nicks out of block edges."""
    edge = stone & ~(np.roll(stone, 1, 0) & np.roll(stone, -1, 0) &
                     np.roll(stone, 1, 1) & np.roll(stone, -1, 1))
    ys, xs = np.nonzero(edge)
    if len(xs) == 0 or count <= 0:
        return stone
    # prefer convex corners: little stone around them
    frac = (blur(stone.astype(F32), 7) if wrap else blur_pad(stone.astype(F32), 7))[ys, xs]
    corner = np.argsort(frac)[: max(len(xs) // 25, 1)]
    picks = []
    for _ in range(count):
        if rng.random() < 0.7:
            picks.append(corner[rng.integers(len(corner))])
        else:
            picks.append(rng.integers(len(xs)))
    p = Painter(stone.shape[1], stone.shape[0], ss=2, wrap=wrap)
    for i in picks:
        cx, cy = xs[i] + 0.5, ys[i] + 0.5
        r = rng.uniform(rmin, rmax)
        k = 9
        a0 = rng.uniform(0, 2 * math.pi)
        rr = r * rng.uniform(0.75, 1.05, k)
        pts = [(cx + rr[t] * math.cos(a0 + 2 * math.pi * t / k),
                cy + 0.8 * rr[t] * math.sin(a0 + 2 * math.pi * t / k)) for t in range(k)]
        p.polygon(pts)
    return stone & ~(p.result() > 0.5)


def stone_mask(labels, gap, round_r, maxd=48):
    b = (labels != np.roll(labels, 1, 0)) | (labels != np.roll(labels, 1, 1))
    db = edt(b, maxd) - 0.5
    if round_r > 0:
        core = db > gap / 2 + round_r
        return edt(core, maxd) <= round_r
    return db > gap / 2


# ----------------------------------------------------------------------------
# painted stone rendering
# ----------------------------------------------------------------------------

def crack_mask(rng, din, count, min_depth, seg=(9, 18), steps=(2, 6), width=2.8,
               wrap=True, branch=0.2):
    """Sparse hand-drawn cracks that wander inside the blocks."""
    h, w = din.shape
    p = Painter(w, h, ss=4, wrap=wrap)
    ys, xs = np.nonzero(din > min_depth + 6)
    if len(xs) == 0:
        return p.result()

    def walk(x, y, ang, n, wid):
        pts = [(x, y)]
        for _ in range(n):
            ang += rng.normal(0, 0.55)
            L = rng.uniform(*seg)
            nx, ny = x + math.cos(ang) * L, y + math.sin(ang) * L
            if din[int(ny) % h, int(nx) % w] < min_depth:
                pts.append((nx, ny))
                break
            x, y = nx, ny
            pts.append((x, y))
        return pts

    for _ in range(count):
        i = rng.integers(len(xs))
        x, y = xs[i] + 0.5, ys[i] + 0.5
        a = rng.uniform(0, 2 * math.pi)
        wid = width * rng.uniform(0.8, 1.15)
        n1 = int(rng.integers(*steps))
        n2 = int(rng.integers(1, steps[1] // 2 + 1))
        pa = walk(x, y, a, n1, wid)
        pb = walk(x, y, a + math.pi, n2, wid)
        pts = pb[::-1] + pa[1:]
        m = len(pts)
        ws = [wid * (0.35 + 0.65 * math.sin(math.pi * (i + 0.5) / m) ** 0.5) for i in range(m)]
        p.stroke(pts, ws)
        if rng.random() < branch and len(pa) > 2:
            j = int(rng.integers(1, len(pa) - 1))
            bx, by = pa[j]
            bp = walk(bx, by, a + rng.choice([-1, 1]) * rng.uniform(0.6, 1.1), int(rng.integers(2, 4)), wid)
            mb = len(bp)
            p.stroke(bp, [wid * 0.75 * (1 - i / mb) + 0.4 for i in range(mb)])
    return p.result()


def edge_dir(sdf, periodic=True, s=3.0):
    """Unit outward direction of the nearest outline (smoothed)."""
    sd2 = blur(sdf, s) if periodic else blur_pad(sdf, s)
    gx, gy = grad(sd2, periodic)
    m = np.sqrt(gx * gx + gy * gy) + 1e-6
    return gx / m, gy / m


def bevel_shade(sdf, din, bw, slope=1.0, periodic=True, soft=1.0):
    """Shade of a flat chamfer of width bw (relative to the flat face) and how
    much the edge faces the light."""
    ox, oy = edge_dir(sdf, periodic)
    band = 1 - sstep(bw - soft, bw + soft, din)
    lam = ((ox * LIGHT[0] + oy * LIGHT[1]) * slope + LIGHT[2]) / math.sqrt(1 + slope * slope)
    fac = -(ox * 0.6 + oy * 0.8)
    return ((lam - LIGHT[2]) * band).astype(F32), fac.astype(F32)


def paint_cracks(col, cm, pal, keep=1.0, periodic=True, strength=1.0):
    """Painterly crack: soft dark core, faint wider shadow, lit lower lip."""
    blur_f = blur if periodic else blur_pad
    core = blur_f(cm, 0.9) * keep
    halo = np.clip(blur_f(cm, 3.0) * 1.6, 0, 1) * keep
    lip = np.clip(np.roll(np.roll(core, 2, 0), 2, 1) - core, 0, 1)
    col = mix(col, pal["dark"], halo * 0.22 * strength)
    col = mix(col, pal["hi"], lip * 0.35 * strength)
    return mix(col, pal["crack"], np.clip(core, 0, 1) * 0.65 * strength)


def render_blocks(sdf, labels, rng, pal, bw=10.0, rim=2.5, tone_var=0.06, hue_var=0.25,
                  mottle=1.0, mottle_s=26, cracks=6, crack_w=2.8, light_k=0.8,
                  dark_k=0.75, hl=0.8, hl_pos=0.95, periodic=True, mortar_noise=0.04,
                  slope=1.0, face=None, mortar=None, glow=0.5, glow_w=40):
    """Turn a block signed-distance field into painted stone.

    pal keys: face, light, dark, rim, mortar, mortar_dark, crack, warm, cool,
    hi (highlight line), patch_l, patch_d.
    """
    shape = sdf.shape
    blur_f = blur if periodic else blur_pad
    din = np.clip(-sdf, 0, None)
    cover = sstep(-0.9, 0.9, -sdf)

    # per-block tone
    z = label_random(labels, rng, (2,))
    if face is None:
        face = np.broadcast_to(pal["face"], shape + (3,)).astype(F32)
    col = face * np.exp(tone_var * z[..., 0])[..., None]
    col = mix(col, np.where(z[..., 1:2] > 0, pal["warm"], pal["cool"]),
              np.abs(z[..., 1]) * hue_var * 0.5)

    # painted mottling
    if mottle:
        n1 = fbm(rng, mottle_s, 3, shape=shape)
        n2 = fbm(rng, mottle_s * 0.8, 3, shape=shape)
        col = mix(col, pal["patch_l"], patches(n1, 0.6, 0.6) * 0.5 * mottle)
        col = mix(col, pal["patch_d"], patches(n2, 0.7, 0.6) * 0.45 * mottle)

    # chamfer bevel: flat facets whose shade depends on which way the edge
    # faces. The direction comes from a heavily smoothed field so pixel
    # stair-steps in the outline never show up as ripples in the shading.
    sh, fac = bevel_shade(sdf, din, bw, slope, periodic)
    lit = np.clip(sh / 0.18, 0, 1)
    drk = np.clip(-sh / 0.64, 0, 1)
    col = mix(col, pal["light"], lit * light_k)
    col = mix(col, pal["dark"], drk * dark_k)

    # soft reflected light just inside the lit edges of each face
    fac = np.clip(fac, 0, 1)
    if glow:
        g = fac * (1 - sstep(bw, bw + glow_w, din)) * sstep(bw - 1, bw + 1, din)
        col = mix(col, pal["patch_l"], g * glow)

    # light outline where the chamfer meets the face: strongest on the lit
    # sides, broken up here and there like a worn painted edge
    brk = sstep(-1.5, -0.9, noise(rng, 9, shape=shape))
    line = np.exp(-((din - bw * hl_pos) / 1.5) ** 2) * (0.3 + 0.7 * fac) * brk
    col = mix(col, pal["hi"], np.clip(line * hl, 0, 1))

    # cracks
    if cracks:
        cm = crack_mask(rng, din, cracks, bw * 0.9, width=crack_w, wrap=periodic)
        col = paint_cracks(col, cm, pal, sstep(1.0, 3.0, din), periodic)

    # dark outline
    col = mix(col, pal["rim"], (1 - sstep(0.0, rim, din)) * 0.9)

    # mortar
    if mortar is None:
        dout = np.clip(sdf, 0, None)
        mn = noise(rng, 6, shape=shape)
        mortar = mix(pal["mortar_dark"], pal["mortar"], sstep(0.0, 5.0, dout))
        mortar = mortar * (1 + mortar_noise * mn)[..., None]
    return mix(mortar, col, cover)


STONE = dict(
    face=C("816578"), light=C("ae8b94"), dark=C("574560"), rim=C("44344a"),
    mortar=C("504055"), mortar_dark=C("413347"), crack=C("4c3a51"),
    warm=C("8f6a78"), cool=C("74627c"), hi=C("c6a4a6"),
    patch_l=C("927484"), patch_d=C("715a6e"),
)


# ----------------------------------------------------------------------------
# registry
# ----------------------------------------------------------------------------

TEXTURES: list[dict] = []


def texture(name, kind, base, studs, pattern, source, description, size=None):
    def deco(fn):
        TEXTURES.append(dict(name=name, kind=kind, baseMaterial=base, studsPerTile=studs,
                             pattern=pattern, source=source, description=description,
                             fn=fn, size=size))
        return fn
    return deco


# ============================================================================
# STONE SURFACES
# ============================================================================

@texture("StoneBrick", "surface", "Brick", 4, "Regular", "Stone #1, Walls #1",
         "Purple-grey running-bond bricks (2x1 studs) with dark mortar, chunky "
         "rounded bevels lit from the top-left, chips and sparse cracks.")
def stone_brick(rng):
    heights = [128, 128, 128, 128]
    joints = bond_rows(rng, heights, mean_w=256, var=0.32, min_stagger=60)
    x, y = warp_coords(rng, 2.2, 28)
    lab = bond_labels(x, y, heights, joints)
    stone = stone_mask(lab, gap=10, round_r=8)
    stone = add_chips(stone, rng, 6, 5, 9)
    sdf = sdf_from_mask(stone)
    return render_blocks(sdf, lab, rng, STONE, bw=17, cracks=5, crack_w=3.4, light_k=1.0,
                         dark_k=0.85, hl=0.95)


def voronoi(pts, x, y, weights=None, period=N):
    """Periodic (power) Voronoi: nearest-site index and the F2-F1 gap."""
    d1 = np.full(x.shape, np.inf, F32)
    d2 = np.full(x.shape, np.inf, F32)
    lab = np.zeros(x.shape, np.int64)
    for i, (px, py) in enumerate(pts):
        dx = wrapd(x - px, period)
        dy = wrapd(y - py, period)
        d = dx * dx + dy * dy - (0 if weights is None else weights[i])
        closer = d < d1
        d2 = np.where(closer, d1, np.minimum(d2, d))
        d1 = np.where(closer, d, d1)
        lab = np.where(closer, i, lab)
    return lab, d1, d2


def relax(pts, iters=3, res=128, period=N):
    """Periodic Lloyd relaxation of Voronoi sites."""
    pts = np.array(pts, F32)
    g = (np.arange(res, dtype=F32) + 0.5) * period / res
    x, y = np.meshgrid(g, g)
    for _ in range(iters):
        lab, _, _ = voronoi(pts, x, y, period=period)
        for i in range(len(pts)):
            m = lab == i
            if m.any():
                pts[i, 0] = (pts[i, 0] + wrapd(x[m] - pts[i, 0], period).mean()) % period
                pts[i, 1] = (pts[i, 1] + wrapd(y[m] - pts[i, 1], period).mean()) % period
    return pts


def site_labels(lab, pts):
    """Stable labels derived from the site positions."""
    return lab


def bond_surface(rng, pal, heights, mean_w, var, stagger, warp=(2.2, 28), gap=10,
                 round_r=8, chips=(6, 5, 9), **kw):
    joints = bond_rows(rng, heights, mean_w=mean_w, var=var, min_stagger=stagger)
    x, y = warp_coords(rng, *warp)
    lab = bond_labels(x, y, heights, joints)
    stone = stone_mask(lab, gap=gap, round_r=round_r)
    stone = add_chips(stone, rng, *chips)
    sdf = sdf_from_mask(stone)
    return render_blocks(sdf, lab, rng, pal, **kw), sdf, lab


STONE_LIGHT = dict(
    face=C("ae8687"), light=C("c9a09a"), dark=C("8a6a72"), rim=C("6c5160"),
    mortar=C("7a5d69"), mortar_dark=C("634a58"), crack=C("7f6069"),
    warm=C("b98c88"), cool=C("a1808a"), hi=C("dcb4aa"),
    patch_l=C("bb9592"), patch_d=C("9d7a80"),
)

COBBLE = dict(
    face=C("7e6a7c"), light=C("a3868e"), dark=C("5a4a60"), rim=C("45374c"),
    mortar=C("9a7c80"), mortar_dark=C("6a5460"), crack=C("524359"),
    warm=C("8f727e"), cool=C("6a5d7c"), hi=C("b8999c"),
    patch_l=C("8f7a8a"), patch_d=C("6c5b70"),
)

FLOOR = dict(
    face=C("a2818a"), light=C("bc9a9e"), dark=C("7d6370"), rim=C("5f4a57"),
    mortar=C("5f4b57"), mortar_dark=C("4c3a47"), crack=C("6f5764"),
    warm=C("ab868a"), cool=C("94798a"), hi=C("cfadab"),
    patch_l=C("ae8f95"), patch_d=C("8f727e"),
)


@texture("StoneBrickLight", "surface", "Brick", 6, "Regular", "Stone #3, Walls #2",
         "Lighter, pinker large ashlar blocks (about 3x2 studs) with darker mortar, "
         "soft bevels and a few cracks.")
def stone_brick_light(rng):
    img, _, _ = bond_surface(rng, STONE_LIGHT, [171, 170, 171], 256, 0.3, 64,
                             warp=(2.0, 32), gap=7, round_r=9, chips=(6, 6, 11),
                             bw=15, cracks=5, crack_w=3.4, light_k=0.75, dark_k=0.6,
                             hl=0.8, tone_var=0.05)
    return img


@texture("Cobble", "surface", "Cobblestone", 6, "Organic", "Stone #2",
         "Rounded purple-grey cobbles of mixed size set in sandy mortar with grit.")
def cobble(rng):
    pts = relax(rng.uniform(0, N, (9, 2)), iters=5)
    w = rng.uniform(-1500, 2500, len(pts)).astype(F32)
    x, y = warp_coords(rng, 6, 45)
    lab, _, _ = voronoi(pts, x, y, w)
    stone = stone_mask(lab, gap=18, round_r=44, maxd=64)
    stone = add_chips(stone, rng, 5, 5, 9)
    sdf = sdf_from_mask(stone)
    # sandy mortar with soft grit
    mn = fbm(rng, 10, 2)
    dout = np.clip(sdf, 0, None)
    mortar = mix(COBBLE["mortar_dark"], COBBLE["mortar"], sstep(0.0, 9.0, dout))
    mortar = mix(mortar, C("b49398"), patches(mn, 0.6, 0.4) * 0.5)
    grit = Painter(ss=2)
    for _ in range(240):
        gx, gy = rng.uniform(0, N, 2)
        grit.ellipse(gx, gy, rng.uniform(1.6, 3.2))
    gm = grit.result() * sstep(1.5, 4.0, dout)
    mortar = mix(mortar, C("c4a5a4"), gm * 0.55)
    mortar = mix(mortar, C("5a4655"), np.roll(np.roll(gm, 2, 0), 2, 1) * (1 - gm) * 0.35)
    return render_blocks(sdf, lab, rng, COBBLE, bw=16, cracks=4, crack_w=3.4, tone_var=0.08,
                         hue_var=0.6, light_k=0.85, dark_k=0.7, hl=0.75,
                         mortar=mortar, glow_w=50)


@texture("StoneFace", "surface", "Slate", 4, "Organic", "Stone #1 (brick face)",
         "The face of a single purple-grey stone, no joints: soft mottling, faint "
         "cracks and a few shallow chips. For individually modelled bricks and flagstones.")
def stone_face(rng):
    pal = STONE
    col = np.broadcast_to(pal["face"], (N, N, 3)).astype(F32)
    n0 = fbm(rng, 90, 2)
    col = col * (1 + 0.05 * n0)[..., None]
    n1 = fbm(rng, 40, 3)
    n2 = fbm(rng, 34, 3)
    col = mix(col, pal["patch_l"], patches(n1, 0.5, 0.6) * 0.55)
    col = mix(col, pal["patch_d"], patches(n2, 0.6, 0.6) * 0.5)
    n3 = fbm(rng, 22, 2)
    col = mix(col, pal["light"], patches(n3, 1.0, 0.7) * 0.18)
    # faint cracks
    big = np.full((N, N), 999.0, F32)
    cm = crack_mask(rng, big, 4, 0, seg=(10, 22), steps=(3, 7), width=3.6, branch=0.4)
    col = paint_cracks(col, cm, pal, strength=0.8)
    # shallow chips: dark dents with a lit lower-right lip
    dent = Painter(ss=2)
    for _ in range(5):
        cx, cy = rng.uniform(0, N, 2)
        r = rng.uniform(9, 15)
        k = 8
        rr = r * rng.uniform(0.7, 1.1, k)
        a0 = rng.uniform(0, 6.3)
        dent.polygon([(cx + rr[t] * math.cos(a0 + t * 6.283 / k),
                       cy + rr[t] * 0.75 * math.sin(a0 + t * 6.283 / k)) for t in range(k)])
    dm = blur(dent.result(), 1.0)
    col = mix(col, pal["hi"], np.clip(np.roll(np.roll(dm, 2, 0), 2, 1) - dm, 0, 1) * 0.5)
    col = mix(col, pal["dark"], dm * 0.6)
    return col


def moss_tufts(rng, sdf, count):
    """Moss filling joint crossings and creeping a little along the joints."""
    # joint crossings: mortar pixels with a lot of mortar around them
    gapm = (sdf > 0).astype(F32)
    crowd = blur(gapm, 9)
    cand = np.nonzero((sdf > 2) & (crowd > np.percentile(crowd[sdf > 2], 85)))
    ys, xs = cand
    p = Painter(ss=2)
    for i in rng.choice(len(xs), count, replace=False):
        cx, cy = xs[i] + 0.5, ys[i] + 0.5
        r = rng.uniform(9, 16)
        for _ in range(int(rng.integers(5, 9))):
            ox, oy = rng.normal(0, r * 0.6, 2)
            p.ellipse(cx + ox, cy + oy, rng.uniform(0.35, 0.6) * r)
    m = blur(p.result(), 0.8)
    # mostly inside the joints, only creeping a few px onto the stones
    m = m * sstep(-7, 0, sdf)
    return np.clip(m * 1.2, 0, 1)


@texture("FloorFlags", "surface", "Slate", 8, "Organic", "Floors #1",
         "Mossy, slightly irregular pink-grey flagstones (about 3-4 studs) with "
         "dark joints, olive moss tufts in the joints and a few cracks.")
def floor_flags(rng):
    heights = [176, 160, 176]
    joints = bond_rows(rng, heights, mean_w=230, var=0.38, min_stagger=60)
    x, y = warp_coords(rng, 5.5, 42)
    lab = bond_labels(x, y, heights, joints)
    # split a couple of stones with a slanted joint
    for _ in range(2):
        r = int(rng.integers(len(heights)))
        cx = rng.uniform(0, N)
        cy = sum(heights[:r]) + heights[r] / 2
        ang = rng.uniform(-0.5, 0.5)
        side = (wrapd(x - cx) * math.cos(ang) + wrapd(y - cy) * math.sin(ang)) > 0
        target = lab[int(cy) % N, int(cx) % N]
        lab = np.where((lab == target) & side, lab + 500, lab)
    stone = stone_mask(lab, gap=11, round_r=10)
    stone = add_chips(stone, rng, 8, 5, 10)
    sdf = sdf_from_mask(stone)
    img = render_blocks(sdf, lab, rng, FLOOR, bw=13, cracks=8, crack_w=3.4, tone_var=0.06,
                        light_k=0.7, dark_k=0.6, hl=0.75)
    m = moss_tufts(rng, sdf, 14)
    mn = noise(rng, 6)
    moss = mix(C("5a5f33"), C("737a3e"), sstep(-1, 1.2, mn))
    hi = np.clip(m - np.roll(np.roll(m, 3, 0), 3, 1), 0, 1)
    moss = mix(moss, C("929845"), hi * 0.8)
    shadow = np.clip(np.roll(np.roll(m, -3, 0), -2, 1) - m, 0, 1)
    img = mix(img, FLOOR["rim"], shadow * 0.35)
    return mix(img, moss, m * 0.9)


@texture("FloorTiles", "surface", "Slate", 8, "Regular", "Floors #2",
         "Regular large pink-grey stone tiles (about 4x2.7 studs) in offset rows "
         "with dark joints, chunky bevels and sparse cracks.")
def floor_tiles(rng):
    heights = [171, 170, 171]
    joints = [np.array([0.0, 256.0]), np.array([85.0, 341.0]), np.array([171.0, 427.0])]
    x, y = warp_coords(rng, 1.6, 36)
    lab = bond_labels(x, y, heights, joints)
    stone = stone_mask(lab, gap=10, round_r=9)
    stone = add_chips(stone, rng, 6, 5, 9)
    sdf = sdf_from_mask(stone)
    return render_blocks(sdf, lab, rng, FLOOR, bw=14, cracks=6, crack_w=3.4, tone_var=0.05,
                         light_k=0.75, dark_k=0.6, hl=0.8)


@texture("FloorDiamond", "surface", "Slate", 6, "Regular", "Floors #4",
         "Diagonal (45 degree) square stone tiles with dark joints and bevels.")
def floor_diamond(rng):
    x, y = warp_coords(rng, 1.4, 36)
    k = np.floor((x + y) / 256.0)
    m = np.floor((x - y) / 256.0)
    cx = (128 * (k + m + 1)) % N
    cy = (128 * (k - m)) % N
    lab = (cx.astype(np.int64) * 1000 + cy.astype(np.int64))
    stone = stone_mask(lab, gap=10, round_r=7)
    stone = add_chips(stone, rng, 5, 5, 9)
    sdf = sdf_from_mask(stone)
    return render_blocks(sdf, lab, rng, FLOOR, bw=13, cracks=5, crack_w=3.4, tone_var=0.05,
                         light_k=0.75, dark_k=0.6, hl=0.8)


# ============================================================================
# WOOD
# ============================================================================

WOOD = dict(
    face=C("ad643d"), light=C("c47a49"), dark=C("85472c"), rim=C("5e2f1c"),
    mortar=C("5c2e1b"), mortar_dark=C("4a2415"), crack=C("6b3720"),
    warm=C("b86a3c"), cool=C("a35e40"), hi=C("d9935e"),
    patch_l=C("bb7147"), patch_d=C("9c5838"),
    streak=C("80442a"), streak_l=C("c98050"),
)

FLOORWOOD = dict(
    face=C("9b5b4a"), light=C("b06a53"), dark=C("7a4439"), rim=C("55291f"),
    mortar=C("552a21"), mortar_dark=C("45211a"), crack=C("643429"),
    warm=C("a5604a"), cool=C("925650"), hi=C("c47e62"),
    patch_l=C("a7634f"), patch_d=C("8a4f42"),
    streak=C("74402f"), streak_l=C("b57258"),
)


def wood_fields(rng, dark=22, light=12, length=(120, 420), width=(4.0, 8.5), knots=0,
                shape=(N, N)):
    """Periodic grain along x: soft tone bands plus painted dark/light streaks."""
    h, w = shape
    tone = (0.65 * noise(rng, 90, 5.0, shape=shape) + 0.45 * noise(rng, 30, 3.0, shape=shape))
    # flat painted light/dark patches stretched along the grain
    tone = tone + 1.2 * patches(noise(rng, 60, 9, shape=shape), 0.7, 0.25) \
        - 0.9 * patches(noise(rng, 60, 9, shape=shape), 0.9, 0.25)
    dk = Painter(w, h, ss=4)
    lt = Painter(w, h, ss=4)

    def streak(p, wid):
        x, y = rng.uniform(0, w), rng.uniform(0, h)
        L = rng.uniform(*length)
        pts, ws = tapered(rng, x, y, L, wid, angle=rng.normal(0, 0.012),
                          wobble=rng.uniform(0.5, 2.2), n=16, taper=rng.uniform(0.4, 1.0))
        skew = rng.uniform(0.5, 2.0)
        m = len(ws)
        ws = [max(wid * math.sin(math.pi * ((i / (m - 1)) ** skew)) ** 0.6, 0.3) for i in range(m)]
        p.stroke(pts, ws)
        return pts

    for _ in range(dark):
        streak(dk, rng.uniform(*width))
    # a few converging "cathedral" pairs
    for _ in range(max(dark // 8, 1)):
        x, y = rng.uniform(0, w), rng.uniform(0, h)
        L = rng.uniform(160, 280)
        for sgn in (-1, 1):
            pts, ws = tapered(rng, x, y, L, rng.uniform(3.5, 5.0), angle=sgn * rng.uniform(0.035, 0.06),
                              wobble=1.0, n=14, taper=0.5)
            dk.stroke(pts, ws)
    for _ in range(light):
        streak(lt, rng.uniform(width[0] * 0.8, width[1] * 0.8))
    kn = Painter(w, h, ss=4)
    kr = Painter(w, h, ss=4)
    for _ in range(knots):
        x, y = rng.uniform(0, w), rng.uniform(0, h)
        rx, ry = rng.uniform(7, 10), rng.uniform(5, 6.5)
        kr.ellipse(x, y, rx + 5, ry + 4)
        kn.ellipse(x, y, rx, ry)
    return dict(tone=tone.astype(F32), dark=dk.result(), light=lt.result(),
                knot=kn.result(), knot_ring=kr.result())


def wood_color(fields, pal, xs=None, ys=None, tone=0.07):
    """Colour of plain wood from grain fields, optionally resampled."""
    if xs is not None:
        f = {k: sample(v, xs, ys) for k, v in fields.items()}
    else:
        f = fields
    col = np.broadcast_to(pal["face"], f["tone"].shape + (3,)).astype(F32)
    col = col * (1 + tone * f["tone"])[..., None]
    col = mix(col, pal["streak_l"], f["light"] * 0.5)
    col = mix(col, pal["streak"], f["dark"] * 0.75)
    ring = np.clip(f["knot_ring"] - f["knot"], 0, 1)
    col = mix(col, pal["dark"], ring * 0.35)
    col = mix(col, pal["rim"], f["knot"] * 0.85)
    inner = np.clip(f["knot"] * 2 - 1.2, 0, 1)
    col = mix(col, pal["dark"], inner * 0.6)
    return col


def add_notches(stone, rng, count, size=(14, 24), depth=(8, 14)):
    """Small V-shaped dents along horizontal board edges."""
    top = stone & ~np.roll(stone, 1, 0)
    bot = stone & ~np.roll(stone, -1, 0)
    p = Painter(ss=2)
    for edge, sgn in ((top, 1), (bot, -1)):
        ys, xs = np.nonzero(edge)
        for i in rng.choice(len(xs), count // 2, replace=False):
            x, y = xs[i] + 0.5, ys[i] + (0 if sgn > 0 else 1.0)
            b = rng.uniform(*size) / 2
            d = rng.uniform(*depth)
            tip = x + rng.uniform(-b * 0.5, b * 0.5)
            p.polygon([(x - b, y - sgn * 2), (x + b, y - sgn * 2), (tip, y + sgn * d)])
    return stone & ~(p.result() > 0.5)


def plank_rows(rng, fields, pal, heights, joints=None, gap=7, bw=6, notches=8, nails=0,
               worn=0.6):
    """Horizontal boards: labels per board, face sampled from the grain fields."""
    x, y = warp_coords(rng, 1.0, 60)
    if joints is None:
        joints = [np.array([0.0])] * len(heights)
    lab = bond_labels(x, y, heights, joints)
    stone = stone_mask(lab, gap=gap, round_r=3)
    stone = add_notches(stone, rng, notches)
    stone = add_chips(stone, rng, notches // 3, 3, 6)
    sdf = sdf_from_mask(stone)
    # each board shows a different stretch of grain
    uniq, inv = np.unique(lab, return_inverse=True)
    offs = rng.uniform(0, N, (len(uniq), 2)).astype(F32)
    inv = inv.reshape(lab.shape)
    xx, yy = coords()
    face = wood_color(fields, pal, xx + offs[inv, 0], yy + offs[inv, 1])
    img = render_blocks(sdf, lab, rng, pal, bw=bw, rim=2.2, tone_var=0.06, hue_var=0.3,
                        mottle=0.0, cracks=0, light_k=0.8, dark_k=0.75, hl=0.0, face=face,
                        glow=0.0, mortar_noise=0.06)
    # lighter worn top edges, ragged
    din = np.clip(-sdf, 0, None)
    _, fac = bevel_shade(sdf, din, bw)
    rag = 3 + 3 * sstep(-0.5, 1.0, noise(rng, 6, 1.5))
    wear = np.clip(fac, 0, 1) * (1 - sstep(rag, rag + 2.5, din)) * sstep(1.0, 2.5, din)
    img = mix(img, pal["hi"], wear * worn)
    if nails:
        img = add_nails(img, rng, lab, sdf, nails, pal)
    return img, sdf, lab


def nail_head(img, x, y, r, pal_dark, pal_light, wrap=True):
    p = Painter(ss=4, wrap=wrap, w=img.shape[1], h=img.shape[0])
    p.ellipse(x, y, r)
    m = p.result()
    hi = Painter(ss=4, wrap=wrap, w=img.shape[1], h=img.shape[0])
    hi.ellipse(x - r * 0.3, y - r * 0.3, r * 0.45)
    h = hi.result()
    ring = Painter(ss=4, wrap=wrap, w=img.shape[1], h=img.shape[0])
    ring.ellipse(x + 1, y + 1.5, r + 1.6)
    rg = np.clip(ring.result() - m, 0, 1)
    img = mix(img, pal_dark * 0.6, rg * 0.5)
    img = mix(img, pal_dark, m)
    return mix(img, pal_light, h * m * 0.8)


def add_nails(img, rng, lab, sdf, count, pal):
    uniq = np.unique(lab)
    picks = rng.choice(len(uniq), min(count, len(uniq)), replace=False)
    for k in picks:
        ys, xs = np.nonzero((lab == uniq[k]) & (sdf < -14))
        if len(xs) == 0:
            continue
        i = rng.integers(len(xs))
        img = nail_head(img, xs[i] + 0.5, ys[i] + 0.5, 4.0, C("3c2b2e"), C("8e7f86"))
    return img


@texture("WoodGrain", "surface", "Wood", 4, "Regular", "Wood #4",
         "One continuous warm orange-brown board surface: long painted grain "
         "streaks along U (image x), soft tonal bands, a couple of small knots. "
         "No gaps. For beams, posts and planks with their long axis on U.")
def wood_grain(rng):
    f = wood_fields(rng, dark=26, light=14, knots=2)
    pal = dict(WOOD, face=C("c07247"), streak=C("8f4f30"), streak_l=C("d68b58"),
               dark=C("94512f"), rim=C("6a3520"))
    col = wood_color(f, pal)
    # broad soft brush bands along the grain
    band = noise(rng, 120, 10)
    return col * (1 + 0.05 * band)[..., None]


@texture("WoodPlanks", "surface", "WoodPlanks", 4, "Regular", "Wood #1",
         "Four horizontal orange-brown boards per tile (boards run along U, about "
         "1 stud wide), dark gaps, painted grain, small knots, V-notches, lighter "
         "worn top edges.")
def wood_planks(rng):
    f = wood_fields(rng, knots=3)
    img, _, _ = plank_rows(rng, f, WOOD, [128, 128, 128, 128], gap=8, bw=7, notches=6,
                           nails=2)
    return img


@texture("FloorWood", "surface", "WoodPlanks", 5, "Regular", "Floors #3",
         "Red-brown floor boards along U with staggered butt joints, dark gaps, "
         "grain streaks and worn edges.")
def floor_wood(rng):
    f = wood_fields(rng, knots=3)
    heights = [128, 128, 128, 128]
    joints = []
    prev = None
    for r in range(4):
        for _ in range(100):
            k = 1 if r % 2 == 0 else 2
            j = np.sort(rng.uniform(0, N, k))
            if k == 2 and abs(wrapd(j[1] - j[0])) < 150:
                continue
            if prev is not None and np.abs(wrapd(j[:, None] - prev[None, :])).min() < 90:
                continue
            if r == 3 and np.abs(wrapd(j[:, None] - joints[0][None, :])).min() < 90:
                continue
            break
        joints.append(j)
        prev = j
    img, sdf, lab = plank_rows(rng, f, FLOORWOOD, heights, joints, gap=8, bw=7, notches=6,
                               worn=0.5)
    return img


def board_layer(fields, pal, poly, angle, off, w=N, h=N, tone=1.0):
    """One board as a layer: colour, coverage and inside distance."""
    p = Painter(w, h, ss=4, wrap=False)
    p.polygon(poly)
    cov = p.result()
    mask = cov > 0.5
    sdf = sdf_from_mask(mask, 48, periodic=False, smooth=1.2)
    x, y = coords(h, w)
    ca, sa = math.cos(angle), math.sin(angle)
    s_ = x * ca + y * sa + off[0]
    t_ = -x * sa + y * ca + off[1]
    col = wood_color(fields, pal, s_, t_) * tone
    return col, cov, sdf


def shade_layer(col, sdf, pal, rng, bw=7, worn=0.5):
    din = np.clip(-sdf, 0, None)
    sh, fac = bevel_shade(sdf, din, bw, periodic=False)
    col = mix(col, pal["light"], np.clip(sh / 0.18, 0, 1) * 0.8)
    col = mix(col, pal["dark"], np.clip(-sh / 0.64, 0, 1) * 0.75)
    rag = 3 + 2.5 * sstep(-0.5, 1.0, noise(rng, 6, 1.5))
    wear = np.clip(fac, 0, 1) * (1 - sstep(rag, rag + 2.5, din)) * sstep(1.0, 2.5, din)
    col = mix(col, pal["hi"], wear * worn)
    return mix(col, pal["rim"], (1 - sstep(0.0, 2.4, din)) * 0.9)


@texture("WoodCrate", "surface", "WoodPlanks", 4, "Regular", "Wood #3, Props crate",
         "One crate face per tile: a light board frame with nailed corners, an X "
         "brace and darker recessed vertical planks behind it.")
def wood_crate(rng):
    f = wood_fields(rng, dark=24, light=12, length=(100, 300), knots=2)
    pal = WOOD
    F = 74            # frame width
    img = np.zeros((N, N, 3), F32)
    # recessed vertical planks
    xs = np.linspace(F - 4, N - F + 4, 5)
    for i in range(4):
        poly = [(xs[i] + 3, F - 6), (xs[i + 1] - 3, F - 6), (xs[i + 1] - 3, N - F + 6),
                (xs[i] + 3, N - F + 6)]
        col, cov, sdf = board_layer(f, pal, poly, math.pi / 2, rng.uniform(0, N, 2), tone=0.86)
        col = shade_layer(col, sdf, pal, rng, bw=5, worn=0.3)
        img = mix(img, col, cov)
    img = mix(pal["mortar"], img, sstep(0.0, 1.0, (img.sum(-1) > 0).astype(F32)))
    layers = []
    a, b = F - 10, N - F + 10
    wbr = 64
    d = wbr / 2 * math.sqrt(2)
    # continuous diagonal (top-left to bottom-right)
    layers.append(([(a, a + d), (a + d, a), (b, b - d), (b - d, b)], math.pi / 4))
    # the opposite diagonal, split by the first one
    cx = (a + b) / 2
    layers.insert(0, ([(b - d, a), (b, a + d), (cx + d, cx), (cx, cx - d)], -math.pi / 4))
    layers.insert(0, ([(a + d, b), (a, b - d), (cx - d, cx), (cx, cx + d)], -math.pi / 4))
    # frame: top & bottom over the sides
    layers.append(([(0, F), (F, F), (F, N - F), (0, N - F)], math.pi / 2))
    layers.append(([(N - F, F), (N, F), (N, N - F), (N - F, N - F)], math.pi / 2))
    layers.append(([(0, 0), (N, 0), (N, F), (0, F)], 0.0))
    layers.append(([(0, N - F), (N, N - F), (N, N), (0, N)], 0.0))
    for poly, ang in layers:
        col, cov, sdf = board_layer(f, pal, poly, ang, rng.uniform(0, N, 2),
                                    tone=rng.uniform(1.0, 1.08))
        col = shade_layer(col, sdf, pal, rng, bw=7, worn=0.6)
        # soft contact shadow on what is underneath
        sh = blur_pad(np.roll(np.roll(cov, 5, 0), 4, 1), 4.0) * (1 - cov)
        img = mix(img, pal["mortar"], np.clip(sh, 0, 1) * 0.45)
        img = mix(img, col, cov)
    # nails: corners of the frame and the brace ends
    for (nx, ny) in [(F / 2, F / 2), (N - F / 2, F / 2), (F / 2, N - F / 2), (N - F / 2, N - F / 2)]:
        img = nail_head(img, nx, ny, 6.0, C("3c2b2e"), C("9a8a90"), wrap=False)
    for (nx, ny) in [(a + 24, a + 24), (b - 24, b - 24), (b - 24, a + 24), (a + 24, b - 24)]:
        img = nail_head(img, nx, ny, 5.0, C("3c2b2e"), C("9a8a90"), wrap=False)
    return img


BARK = dict(
    face=C("6c4a37"), light=C("8a6247"), dark=C("4b3226"), rim=C("38251b"),
    mortar=C("34221a"), mortar_dark=C("281911"), crack=C("3f291e"),
    warm=C("75503a"), cool=C("62473f"), hi=C("9c7352"),
    patch_l=C("7a5641"), patch_d=C("5a3e30"),
)


@texture("Bark", "surface", "Wood", 4, "Organic", "new",
         "Stylised tree bark: long vertical plates with deep dark furrows, painted "
         "highlights on the plate edges and a few cross cracks.")
def bark(rng):
    pts = rng.uniform(0, N, (20, 2))
    x, y = warp_coords(rng, 9, 40)
    # vertically stretched cells: scale y distances down
    lab = np.zeros((N, N), np.int64)
    best = np.full((N, N), np.inf, F32)
    for i, (px, py) in enumerate(pts):
        dx = wrapd(x - px)
        dy = wrapd(y - py) / 6.5
        d = dx * dx + dy * dy
        closer = d < best
        best = np.where(closer, d, best)
        lab = np.where(closer, i, lab)
    stone = stone_mask(lab, gap=7, round_r=6)
    stone = add_chips(stone, rng, 10, 4, 8)
    sdf = sdf_from_mask(stone)
    streaks = noise(rng, 3, 40)
    face = np.broadcast_to(BARK["face"], (N, N, 3)).astype(F32) * (1 + 0.08 * streaks)[..., None]
    img = render_blocks(sdf, lab, rng, BARK, bw=10, rim=2.5, tone_var=0.08, hue_var=0.3,
                        mottle=0.6, cracks=10, crack_w=3.2, light_k=0.75, dark_k=0.7, hl=0.5,
                        face=face, glow=0.4, glow_w=20)
    return img


# ============================================================================
# ROOF SHINGLES
# ============================================================================

def box_sdf_bottom_round(px, py, x0, x1, y1, r):
    """SDF of the region x0<x<x1, y<y1 with the two bottom corners rounded."""
    cx = (x0 + x1) / 2
    hw = (x1 - x0) / 2
    dx = np.abs(px - cx) - (hw - r)
    dy = py - (y1 - r)
    ox = np.maximum(dx, 0)
    oy = np.maximum(dy, 0)
    outside = np.sqrt(ox * ox + oy * oy)
    inside = np.minimum(np.maximum(dx, dy), 0)
    return (outside + inside - r).astype(F32)


def roof(rng, pal, rows=4, per_row=3, gap=8, gap_b=11, rr=40):
    H = N / rows
    W = N / per_row
    xw, yw = warp_coords(rng, 2.0, 30)
    offs = [((j % 2) * W / 2 + rng.uniform(-10, 10)) for j in range(rows)]

    def row_sdf(j, x, y):
        """sdf (and shingle index) of row j's shingles at points x,y (tile px).
        j may be -1 (the last row of the tile above)."""
        jm = j % rows
        ly = y - j * H
        lx = (x - offs[jm]) % W
        k = np.floor(((x - offs[jm]) % N) / W).astype(np.int64)
        d = box_sdf_bottom_round(lx, ly, gap / 2, W - gap / 2, H - gap_b, rr)
        return d, k

    band = np.floor((yw % N) / H).astype(np.int64)
    sdf = np.zeros((N, N), F32)
    lab = np.zeros((N, N), np.int64)
    under = np.zeros((N, N), F32)     # sdf of the row above, for its cast shadow
    for j in range(rows):
        m = band == j
        ys = yw % N
        d, k = row_sdf(j, xw[m], ys[m])
        sdf[m] = d
        lab[m] = j * 100 + k
        # shadow from row j-1: distance below its bottom edges, shifted down-right
        dp, _ = row_sdf(j - 1, xw[m] - 3, ys[m] - 6)
        under[m] = dp
    # periodic smoothing of the analytic field (it is already smooth; this
    # only softens the seam between bands)
    din = np.clip(-sdf, 0, None)
    cover = sstep(-0.9, 0.9, -sdf)
    z = label_random(lab, rng, (2,))
    col = pal["face"] * np.exp(0.045 * z[..., 0])[..., None]
    col = mix(col, np.where(z[..., 1:2] > 0, pal["warm"], pal["cool"]), np.abs(z[..., 1]) * 0.12)
    n1 = fbm(rng, 22, 3)
    col = mix(col, pal["light"], patches(n1, 0.5, 0.6) * 0.5)
    n2 = fbm(rng, 18, 3)
    col = mix(col, pal["dark"], patches(n2, 0.8, 0.6) * 0.25)
    # exposed end of a shingle catches more light than the part under the row above
    ly = (yw % N) - band * H
    col = mix(col, pal["light"], sstep(H * 0.3, H * 0.85, ly) * 0.4)
    sh, fac = bevel_shade(sdf, din, 9)
    col = mix(col, pal["light"], np.clip(sh / 0.18, 0, 1) * 0.6)
    col = mix(col, pal["dark"], np.clip(-sh / 0.64, 0, 1) * 0.7)
    brk = sstep(-1.5, -0.9, noise(rng, 9))
    line = np.exp(-((din - 9) / 1.5) ** 2) * (0.3 + 0.7 * np.clip(fac, 0, 1)) * brk
    col = mix(col, pal["hi"], line * 0.7)
    # thin bright lip right on the rounded bottom edge
    bottom = np.clip(-edge_dir(sdf)[1], 0, 1) * 0 + np.clip(edge_dir(sdf)[1], 0, 1)
    lip = np.exp(-((din - 3.0) / 1.3) ** 2) * bottom
    col = mix(col, pal["hi"], lip * 0.7)
    cm = crack_mask(rng, din, 6, 8, seg=(7, 12), steps=(2, 4), width=3.0)
    col = paint_cracks(col, cm, pal, sstep(1, 3, din), strength=0.8)
    # cast shadow of the row above
    shadow = (1 - sstep(0.0, 18.0, under)) * 0.6
    col = mix(col, pal["gap"], shadow)
    col = mix(col, pal["rim"], (1 - sstep(0.0, 2.4, din)) * 0.9)
    # gaps show the shingle below, deep in shadow
    gapc = mix(pal["gap"], pal["dark"], sstep(2, 12, np.clip(sdf, 0, None)) * 0.35)
    return mix(gapc, col, cover)


ROOF_RED = dict(face=C("c84a3e"), light=C("df6450"), hi=C("f3866c"), dark=C("94353a"),
                rim=C("6c2430"), gap=C("531c28"), warm=C("d0573f"), cool=C("b84348"),
                crack=C("8a2e36"))
ROOF_BLUE = dict(face=C("565587"), light=C("6a6ea5"), hi=C("8b8fc4"), dark=C("3f3d68"),
                 rim=C("2e2b50"), gap=C("221f42"), warm=C("5e5888"), cool=C("4f5590"),
                 crack=C("3a3862"))
ROOF_DARK = dict(face=C("56485c"), light=C("6a5b70"), hi=C("85768b"), dark=C("3e3245"),
                 rim=C("2d2433"), gap=C("221a28"), warm=C("5c4a5c"), cool=C("4f465e"),
                 crack=C("3c3043"))


@texture("RoofRed", "surface", "RoofShingles", 4, "Regular", "Roof #1",
         "Red (#C8463A) rounded shingles, about 1 stud each, in overlapping staggered "
         "rows that run along U; dark shadow under each row, light rims, a few cracks.")
def roof_red(rng):
    return roof(rng, ROOF_RED)


@texture("RoofBlue", "surface", "RoofShingles", 4, "Regular", "Roof #2",
         "Slate-blue rounded shingles in overlapping staggered rows along U.")
def roof_blue(rng):
    return roof(rng, ROOF_BLUE)


@texture("RoofDark", "surface", "RoofShingles", 4, "Regular", "Roof #3",
         "Dark purple-grey slate shingles in overlapping staggered rows along U.")
def roof_dark(rng):
    return roof(rng, ROOF_DARK)


# ============================================================================
# METAL
# ============================================================================

def rivet(img, x, y, r, pal, wrap=True):
    h, w = img.shape[:2]
    xx, yy = coords(h, w)
    dx = wrapd(xx - x, w) if wrap else xx - x
    dy = wrapd(yy - y, h) if wrap else yy - y
    d = np.sqrt(dx * dx + dy * dy)
    m = sstep(r + 0.8, r - 0.8, d)
    # soft cast shadow
    sd = np.sqrt((dx - 3) ** 2 + (dy - 4) ** 2)
    img = mix(img, pal["rim"], (1 - sstep(r - 2, r + 5, sd)) * 0.45 * (1 - m))
    # dome: light top-left, dark bottom-right, bright specular dab
    t = np.clip((dx * -0.6 + dy * -0.8) / r, -1, 1)
    dome = mix(pal["rivet"], pal["rivet_l"], np.clip(t, 0, 1))
    dome = mix(dome, pal["rivet_d"], np.clip(-t, 0, 1) * 0.9)
    spec = 1 - sstep(r * 0.15, r * 0.35, np.sqrt((dx + r * 0.35) ** 2 + (dy + r * 0.35) ** 2))
    dome = mix(dome, pal["hi"], spec * 0.8)
    dome = mix(dome, pal["rim"], sstep(r - 3.0, r, d) * 0.85)
    return mix(img, dome, m)


def metal_plate(rng, pal, rivets=True, margin=5, bw=8, bands=3, scratches=2, sheen=0.55):
    x, y = coords()
    # plate outline (rounded rectangle inset from the tile edge)
    r = 10
    dx = np.abs(x - N / 2) - (N / 2 - margin - r)
    dy = np.abs(y - N / 2) - (N / 2 - margin - r)
    sdf = (np.sqrt(np.maximum(dx, 0) ** 2 + np.maximum(dy, 0) ** 2)
           + np.minimum(np.maximum(dx, dy), 0) - r).astype(F32)
    stone = sdf < 0
    stone = add_chips(stone, rng, 3, 4, 7)
    sdf = np.maximum(sdf, sdf_from_mask(stone, 24, smooth=0.8))
    din = np.clip(-sdf, 0, None)
    col = np.broadcast_to(pal["face"], (N, N, 3)).astype(F32)
    # broad painted mottling
    col = col * (1 + 0.05 * fbm(rng, 60, 2))[..., None]
    col = mix(col, pal["dark"], patches(fbm(rng, 40, 3), 0.7, 0.6) * 0.3)
    # soft diagonal reflection bands
    ang = math.radians(rng.uniform(55, 65))
    u = (x * math.cos(ang) - y * math.sin(ang)) % N   # periodic along the diagonal
    v = np.zeros_like(u)
    for _ in range(bands):
        c = rng.uniform(0, N)
        wdt = rng.uniform(10, 45)
        dd = np.abs(wrapd(u - c))
        v = np.maximum(v, (1 - sstep(wdt * 0.6, wdt, dd)) * rng.uniform(0.5, 1.0))
    v = v * (0.6 + 0.4 * sstep(-1, 1, noise(rng, 50)))
    col = mix(col, pal["sheen"], v * sheen)
    # brushed streaks along the same diagonal, low contrast
    along = math.pi / 2 - ang
    br = noise(rng, 60, 6, angle=along)
    col = col * (1 + 0.03 * br)[..., None]
    # broad soft brush strokes across the plate
    bs = Painter(ss=2)
    for _ in range(10):
        px, py = rng.uniform(0, N, 2)
        pts, ws = tapered(rng, px, py, rng.uniform(120, 260), rng.uniform(14, 30),
                          angle=along + rng.normal(0, 0.08), wobble=3, n=10)
        bs.stroke(pts, ws)
    col = mix(col, pal["sheen"], blur(bs.result(), 4) * 0.22)
    # a couple of faint scratches
    sc = Painter(ss=4)
    for _ in range(scratches):
        px, py = rng.uniform(0, N, 2)
        pts, ws = tapered(rng, px, py, rng.uniform(30, 70), 2.6,
                          angle=rng.uniform(0, math.pi), wobble=0.8, n=8)
        sc.stroke(pts, ws)
    col = mix(col, pal["sheen"], blur(sc.result(), 0.6) * 0.3)
    # bevel and rim
    sh, fac = bevel_shade(sdf, din, bw)
    col = mix(col, pal["light"], np.clip(sh / 0.18, 0, 1) * 0.8)
    col = mix(col, pal["dark"], np.clip(-sh / 0.64, 0, 1) * 0.7)
    line = np.exp(-((din - 2.5) / 1.3) ** 2) * (0.25 + 0.75 * np.clip(fac, 0, 1))
    col = mix(col, pal["hi"], line * 0.75)
    col = mix(col, pal["rim"], (1 - sstep(0.0, 2.2, din)) * 0.9)
    gapc = pal["gap"]
    img = mix(gapc, col, sstep(-0.9, 0.9, -sdf))
    if rivets:
        ins = 44
        for (rx, ry) in [(ins, ins), (N - ins, ins), (ins, N - ins), (N - ins, N - ins)]:
            img = rivet(img, rx, ry, 17, pal)
    return img


IRON = dict(face=C("776b7f"), light=C("8f8397"), hi=C("b0a5b6"), dark=C("5a4d62"),
            rim=C("41364a"), gap=C("2c2532"), sheen=C("8e8496"),
            rivet=C("6e6276"), rivet_l=C("9d92a5"), rivet_d=C("463b4d"))
IRON_DARK = dict(face=C("5e5068"), light=C("766a82"), hi=C("9a8fab"), dark=C("44384c"),
                 rim=C("33293a"), gap=C("221b27"), sheen=C("716b8f"),
                 rivet=C("564a5f"), rivet_l=C("82769a"), rivet_d=C("362c3d"))
GOLD = dict(face=C("e09c52"), light=C("f4b862"), hi=C("ffd889"), dark=C("bd7a3e"),
            rim=C("8c5228"), gap=C("5c3418"), sheen=C("f9c56e"),
            rivet=C("d8954c"), rivet_l=C("f9c873"), rivet_d=C("9b5f2c"))
STEEL = dict(face=C("9cadc8"), light=C("b7c7dc"), hi=C("e2edf6"), dark=C("7a8aaa"),
             rim=C("5a668b"), gap=C("3b4462"), sheen=C("c9d7e8"),
             rivet=C("94a5c1"), rivet_l=C("d3e0ee"), rivet_d=C("65739a"))


@texture("MetalIron", "surface", "Metal", 4, "Regular", "Metal #1",
         "One riveted purple-grey iron plate per tile: corner rivets, light bevel "
         "rim, soft diagonal reflection bands and faint brushing.")
def metal_iron(rng):
    return metal_plate(rng, IRON)


@texture("MetalDark", "surface", "Metal", 4, "Regular", "Metal #2",
         "One riveted dark iron plate per tile with a cool bluish sheen.")
def metal_dark(rng):
    return metal_plate(rng, IRON_DARK)


@texture("MetalGold", "surface", "Metal", 4, "Regular", "Metal #3",
         "One riveted polished gold/brass plate per tile with bright diagonal reflections.")
def metal_gold(rng):
    return metal_plate(rng, GOLD, bands=4, sheen=0.65)


@texture("MetalSteel", "surface", "Metal", 4, "Regular", "Metal #4",
         "One riveted pale icy-blue steel plate per tile with strong diagonal reflections.")
def metal_steel(rng):
    return metal_plate(rng, STEEL, bands=4, sheen=0.75)


@texture("IronForged", "surface", "Metal", 4, "Organic", "new",
         "Plain dark forged iron, no rivets: soft hammer dimples, mottled scale and "
         "a gentle sheen. For anvils, hammer heads and tools.")
def iron_forged(rng):
    x, y = coords()
    pal = IRON_DARK
    h = np.zeros((N, N), F32)
    pts = relax(rng.uniform(0, N, (24, 2)), iters=1)
    for (px, py) in pts:
        R = rng.uniform(34, 62)
        sx = rng.uniform(0.8, 1.25)
        d2 = ((wrapd(x - px) * sx) ** 2 + (wrapd(y - py) / sx) ** 2) / (R * R)
        bowl = -R * rng.uniform(0.07, 0.11) * np.clip(1 - d2, 0, None) ** 2
        h = np.minimum(h, bowl)
    h = blur(h, 3.0)
    sh = shade(h, 1.0)
    col = np.broadcast_to(C("595163"), (N, N, 3)).astype(F32)
    col = col * (1 + 0.06 * fbm(rng, 50, 3))[..., None]
    col = mix(col, C("4a4356"), patches(fbm(rng, 30, 3), 0.6, 0.6) * 0.5)
    col = mix(col, C("5f5a72"), patches(fbm(rng, 30, 3), 0.8, 0.6) * 0.4)   # cool scale
    col = mix(col, C("645458"), patches(fbm(rng, 34, 3), 1.0, 0.6) * 0.3)   # warm scale
    col = mix(col, C("7a7188"), np.clip(sh * 7, 0, 1) * 0.45)
    col = mix(col, C("3a3342"), np.clip(-sh * 7, 0, 1) * 0.45)
    # sheen bands along an integer lattice direction (1,-2) so they tile;
    # u/sqrt(5) is the pixel distance across the band (period N/sqrt(5))
    u = (x - 2 * y) % N
    k5 = math.sqrt(5)
    v = (1 - sstep(14, 44, np.abs(wrapd(u - rng.uniform(0, N))) / k5)) * 0.5
    v = np.maximum(v, (1 - sstep(6, 16, np.abs(wrapd(u - rng.uniform(0, N))) / k5)) * 0.35)
    col = mix(col, C("756d84"), v * (0.6 + 0.4 * noise(rng, 60)) * 0.5)
    return col


# ============================================================================
# FOLIAGE, GRASS, CLOTH
# ============================================================================

def lobe_poly(cx, cy, R, rng, bumps=None, k=48):
    bumps = bumps or int(rng.integers(5, 8))
    ph = rng.uniform(0, 2 * math.pi)
    amp = rng.uniform(0.06, 0.11)
    pts = []
    for i in range(k):
        t = 2 * math.pi * i / k
        rr = R * (1 + amp * abs(math.sin(bumps * t / 2 + ph)) * 2 - amp)
        pts.append((cx + rr * math.cos(t), cy + rr * math.sin(t) * 0.92))
    return pts


@texture("Foliage", "surface", "Grass", 6, "Organic", "new (trees in scene reference)",
         "Painted leaf clumps for stylised round trees: overlapping scalloped lobes in "
         "mid greens, lighter top-left on each lobe, dark shadow under each clump.")
def foliage(rng):
    x, y = coords()
    dark, mid, light, hi = C("335234"), C("4d7840"), C("6f9c4a"), C("97bf62")
    img = np.broadcast_to(dark, (N, N, 3)).astype(F32) * 0.9
    pts = relax(rng.uniform(0, N, (15, 2)), iters=3)
    order = np.argsort(pts[:, 1] + rng.uniform(-30, 30, len(pts)))
    # draw twice offset vertically so the wrap-around ordering stays consistent
    for i in order:
        cx, cy = pts[i]
        R = rng.uniform(80, 104)
        p = Painter(ss=2)
        p.polygon(lobe_poly(cx, cy, R, rng, bumps=int(rng.integers(6, 10)), k=72))
        m = p.result()
        # shadow onto what is already there
        sh = blur(np.roll(np.roll(m, 7, 0), 4, 1), 5) * (1 - m)
        img = mix(img, dark * 0.75, np.clip(sh, 0, 1) * 0.6)
        dx, dy = wrapd(x - cx), wrapd(y - cy)
        t = (dx * -0.55 + dy * -0.83) / R
        t = t + 0.18 * noise(rng, 9)
        c = mix(dark, mid, sstep(-0.75, -0.55, t))
        c = mix(c, light, sstep(0.05, 0.2, t))
        c = mix(c, hi, sstep(0.5, 0.62, t) * 0.8)
        # darker rim on the lobe outline
        sd = sdf_from_mask(m > 0.5, 16, smooth=1.0)
        c = mix(c, dark, (1 - sstep(0, 4, -sd)) * 0.5 * (1 - sstep(0.2, 0.6, t)))
        img = mix(img, c, m)
    # small leaf dabs on the lit sides
    dab = Painter(ss=4)
    for _ in range(300):
        px, py = rng.uniform(0, N, 2)
        a = rng.uniform(-0.6, 0.6) - 0.6
        L = rng.uniform(9, 15)
        pts_, ws = tapered(rng, px, py, L, rng.uniform(4, 6), angle=a, wobble=0.3, n=6, taper=0.8)
        dab.stroke(pts_, ws)
    dm = dab.result()
    lt = lum(img)
    on_lit = sstep(lum(mid[None, None, :])[0, 0], lum(light[None, None, :])[0, 0], lt)
    img = mix(img, hi, dm * on_lit * 0.55)
    img = mix(img, dark, dm * (1 - on_lit) * sstep(0.12, 0.2, lt) * 0.25)
    return img


@texture("Grass", "surface", "Grass", 4, "Organic", "new",
         "Stylised short grass: chunky painted blades in mid and light greens over "
         "a darker base, with soft yellow-green patches.")
def grass(rng):
    canvas = Image.new("L", (N * 2, N * 2), 60)
    d = ImageDraw.Draw(canvas)
    ss = 2
    blades = []
    for _ in range(1400):
        bx, by = rng.uniform(0, N, 2)
        blades.append((by, bx))
    blades.sort()
    for by, bx in blades:
        L = rng.uniform(16, 30)
        wd = rng.uniform(5, 8)
        lean = rng.normal(0, 0.35)
        tone0 = rng.uniform(70, 140)
        segs = 3
        for sgi in range(segs):
            t0, t1 = sgi / segs, (sgi + 1) / segs
            w0, w1 = wd * (1 - t0) + 0.6, wd * (1 - t1) + 0.6
            bend = lambda t: (bx + lean * L * t * t, by - L * t)
            (x0, y0), (x1, y1) = bend(t0), bend(t1)
            tone = tone0 + (t1 * 110)
            poly = [(x0 - w0 / 2, y0), (x0 + w0 / 2, y0), (x1 + w1 / 2, y1), (x1 - w1 / 2, y1)]
            for ox in (-N, 0, N):
                for oy in (-N, 0, N):
                    if -40 < x0 + ox < N + 40 and -40 < y0 + oy < N + 40:
                        d.polygon([((px + ox) * ss, (py + oy) * ss) for px, py in poly],
                                  fill=int(min(tone, 255)))
    t = np.asarray(canvas.resize((N, N), Image.BOX), F32) / 255.0
    ramp = [(0.20, C("2f5226")), (0.40, C("44702f")), (0.6, C("5f913b")),
            (0.8, C("7fae48")), (1.0, C("a2c95c"))]
    col = np.zeros((N, N, 3), F32)
    col[:] = ramp[0][1]
    for (a, ca), (b, cb) in zip(ramp[:-1], ramp[1:]):
        col = mix(col, cb, sstep(a, b, t) * (t >= a))
    warm = patches(fbm(rng, 50, 2), 0.6, 0.6)
    col = mix(col, col * C("ffe8a0") * 1.05, warm * 0.35)
    col = col * (1 + 0.06 * fbm(rng, 70, 2))[..., None]
    return col


def cloth(rng, base, light, dark):
    x, y = coords()
    col = np.broadcast_to(base, (N, N, 3)).astype(F32)
    folds = noise(rng, 26, 160)
    col = mix(col, light, np.clip(folds, 0, None) * 0.35)
    col = mix(col, dark, np.clip(-folds, 0, None) * 0.3)
    col = mix(col, light, patches(fbm(rng, 40, 3), 0.7, 0.6) * 0.2)
    col = mix(col, dark, patches(fbm(rng, 40, 3), 0.8, 0.6) * 0.2)
    # subtle weave: smooth crossing threads with an 8 px period
    wv = np.sin(2 * math.pi * x / 8) * np.sin(2 * math.pi * y / 8)
    th = 0.5 * noise(rng, 30, 1.4) + 0.5 * noise(rng, 1.4, 30)
    col = col * (1 + 0.022 * wv + 0.008 * th)[..., None]
    return col


@texture("ClothRed", "surface", "Fabric", 4, "Organic", "new (Props banner, UI red banner)",
         "Red banner fabric with soft vertical folds, painted mottling and a subtle weave.")
def cloth_red(rng):
    return cloth(rng, C("b23d43"), C("c9534f"), C("8e2f39"))


@texture("ClothCream", "surface", "Fabric", 4, "Organic", "new (UI cream banner)",
         "Cream banner fabric with soft vertical folds, painted mottling and a subtle weave.")
def cloth_cream(rng):
    return cloth(rng, C("dcc0aa"), C("ecd6c1"), C("c2a493"))


# ============================================================================
# DECALS (RGBA, transparent background, not tiled)
# ============================================================================

def polar(cx=N / 2, cy=N / 2, h=N, w=N):
    x, y = coords(h, w)
    dx, dy = x - cx, y - cy
    return dx, dy, np.sqrt(dx * dx + dy * dy), np.arctan2(dy, dx)


def blob(rng, R, rough=0.35, s=22, fine=0.12, squash=1.0, cx=N / 2, cy=N / 2):
    """Signed field (>0 inside) of an irregular painted splotch."""
    dx, dy, _, _ = polar(cx, cy)
    r = np.sqrt(dx * dx + (dy / squash) ** 2)
    return (1 - r / R) + rough * fbm(rng, s, 3) + fine * noise(rng, 5)


def droplets(rng, field_in, count, rmin, rmax, ring=(0.9, 1.3), R=180, cx=N / 2, cy=N / 2):
    p = Painter(wrap=False, ss=4)
    for _ in range(count):
        a = rng.uniform(0, 2 * math.pi)
        d = R * rng.uniform(*ring)
        r = rng.uniform(rmin, rmax)
        p.ellipse(cx + d * math.cos(a), cy + d * math.sin(a), r, r * rng.uniform(0.7, 1.0))
    return p.result()


@texture("DecalDirt", "decal", None, None, "Organic", "Decals: dirt",
         "Brown dirt splotch with soft ragged painted edges, darker clods and a few "
         "flecks around it. Transparent background.")
def decal_dirt(rng):
    f = blob(rng, 185, rough=0.3, s=34, fine=0.06, squash=0.92)
    a = sstep(-0.01, 0.06, f)
    a = np.maximum(a, droplets(rng, f, 9, 5, 12, (1.0, 1.3), 185))
    base, lt, dk = C("734a3d"), C("8a5a46"), C("5c3b31")
    col = np.broadcast_to(base, (N, N, 3)).astype(F32)
    col = mix(col, lt, patches(fbm(rng, 26, 3), 0.3, 0.6) * 0.7)
    col = mix(col, dk, patches(fbm(rng, 20, 3), 0.6, 0.5) * 0.55)
    sp = Painter(wrap=False, ss=4)
    for _ in range(40):
        sp.ellipse(*rng.uniform(90, 422, 2), rng.uniform(3, 6))
    col = mix(col, dk, blur_pad(sp.result(), 1.0) * 0.45)
    sl = Painter(wrap=False, ss=4)
    for _ in range(30):
        sl.ellipse(*rng.uniform(90, 422, 2), rng.uniform(2.5, 4.5))
    col = mix(col, C("9c6a4f"), blur_pad(sl.result(), 1.0) * 0.4)
    # thinner and lighter toward the ragged edge
    col = mix(col, lt, (1 - sstep(0.0, 0.2, f)) * 0.3)
    alpha = a * (0.78 + 0.17 * sstep(-0.2, 0.5, f)) * (0.92 + 0.08 * noise(rng, 18))
    return col, np.clip(alpha, 0, 1)


def leafy_lobes(rng, centres, rmin, rmax, pal, img=None, alpha=None, wrap=False, ss=4):
    """Paint scalloped, top-left-lit lobes (moss, foliage) in order."""
    x, y = coords()
    if img is None:
        img = np.zeros((N, N, 3), F32)
        alpha = np.zeros((N, N), F32)
    for cx, cy in centres:
        R = rng.uniform(rmin, rmax)
        p = Painter(wrap=wrap, ss=ss)
        p.polygon(lobe_poly(cx, cy, R, rng, bumps=int(rng.integers(5, 9))))
        m = p.result()
        sh = blur_pad(np.roll(np.roll(m, 4, 0), 3, 1), 3) * (1 - m)
        img = mix(img, pal["dark"] * 0.8, np.clip(sh, 0, 1) * 0.5 * alpha)
        dx, dy = x - cx, y - cy
        t = (dx * -0.55 + dy * -0.83) / R + 0.15 * noise(rng, 7)
        c = mix(pal["dark"], pal["mid"], sstep(-0.7, -0.5, t))
        c = mix(c, pal["light"], sstep(0.05, 0.2, t))
        c = mix(c, pal["hi"], sstep(0.5, 0.62, t) * 0.7)
        img = mix(img, c, m)
        alpha = np.maximum(alpha, m)
    return img, alpha


MOSS = dict(dark=C("4c652f"), mid=C("67863a"), light=C("86a646"), hi=C("a4bf5d"))


@texture("DecalMoss", "decal", None, None, "Organic", "Decals: moss",
         "A patch of moss: a soft mat with a scalloped leafy fringe, lighter tufts lit "
         "from the top-left, an earthier olive centre and a few loose bits. "
         "Transparent background.")
def decal_moss(rng):
    x, y = coords()
    f = blob(rng, 170, rough=0.35, s=34, fine=0.0, squash=1.08)
    mat = sstep(0.0, 0.03, f)
    # scalloped fringe of small leafy bumps along the outline
    ys, xs = np.nonzero(np.abs(f) < 0.02)
    fr = Painter(wrap=False, ss=4)
    for i in rng.choice(len(xs), 90, replace=False):
        fr.ellipse(xs[i] + 0.5, ys[i] + 0.5, rng.uniform(8, 15))
    a = np.maximum(mat, fr.result())
    sdf = sdf_from_mask(a > 0.5, 48, periodic=False, smooth=1.2)
    din = np.clip(-sdf, 0, None)
    # base colour: lighter toward the top-left of the patch, olive in the middle
    t = ((x - N / 2) * -0.55 + (y - N / 2) * -0.83) / 170
    col = mix(MOSS["mid"], MOSS["light"], sstep(-0.2, 0.6, t + 0.3 * fbm(rng, 30, 2)))
    col = mix(col, MOSS["dark"], sstep(0.0, -0.8, t) * 0.5)
    col = mix(col, C("7b7a4c"), sstep(0.35, 0.7, f) * patches(fbm(rng, 26, 2), -0.2, 0.7) * 0.55)
    col = mix(col, MOSS["dark"], patches(fbm(rng, 16, 2), 0.6, 0.5) * 0.35)
    # darker rim on the shadow side, light rim on the lit side
    _, fac = bevel_shade(sdf, din, 6, periodic=False)
    rim = 1 - sstep(0, 6, din)
    col = mix(col, MOSS["dark"], rim * np.clip(-fac, 0, 1) * 0.6)
    col = mix(col, MOSS["hi"], rim * np.clip(fac, 0, 1) * 0.5)
    # leafy dabs
    dab = Painter(wrap=False, ss=4)
    yy, xx = np.nonzero(din > 10)
    for i in rng.choice(len(xx), 160, replace=False):
        pts, ws = tapered(rng, xx[i], yy[i], rng.uniform(8, 13), rng.uniform(4, 6),
                          angle=rng.uniform(-2.4, -0.8), wobble=0.3, n=6, taper=0.8)
        dab.stroke(pts, ws)
    dm = dab.result()
    lt = sstep(-0.3, 0.4, t)
    col = mix(col, MOSS["hi"], dm * lt * 0.5)
    col = mix(col, MOSS["dark"], dm * (1 - lt) * 0.35)
    # a few raised tufts
    tufts = []
    for i in rng.choice(len(xx), 14, replace=False):
        tufts.append((xx[i] + 0.5, yy[i] + 0.5))
    tufts.sort(key=lambda c: c[1])
    col, a = leafy_lobes(rng, tufts, 14, 24, MOSS, img=col, alpha=a)
    bits = []
    for _ in range(12):
        ang = rng.uniform(0, 6.283)
        d = rng.uniform(185, 225)
        bits.append((N / 2 + d * math.cos(ang), N / 2 + d * math.sin(ang)))
    img2, a2 = leafy_lobes(rng, bits, 5, 9, MOSS)
    col = mix(col, img2, a2)
    return col, np.maximum(a, a2)


def rock(rng, cx, cy, R, pal, k=None):
    k = k or int(rng.integers(6, 9))
    a0 = rng.uniform(0, 2 * math.pi)
    angs = np.sort(a0 + np.arange(k) * 2 * math.pi / k + rng.uniform(-0.25, 0.25, k))
    pts = [(cx + R * rng.uniform(0.8, 1.05) * math.cos(t), cy + R * 0.85 * rng.uniform(0.8, 1.05) * math.sin(t))
           for t in angs]
    p = Painter(wrap=False, ss=4)
    p.polygon(pts)
    return p.result()


@texture("DecalRubble", "decal", None, None, "Organic", "Decals: rubble",
         "Scattered purple-grey stone rubble: chunky bevelled rocks of mixed size "
         "and small pebbles with soft contact shadows. Transparent background.")
def decal_rubble(rng):
    pal = dict(STONE, face=C("75606c"), light=C("9d8189"), dark=C("4f3f55"), hi=C("b5979c"))
    img = np.zeros((N, N, 3), F32)
    alpha = np.zeros((N, N), F32)
    placed = []
    sizes = [92, 80, 70, 62, 52, 26, 22, 20, 18, 16, 14, 13, 12, 11, 10, 9]
    for R in sizes:
        for _ in range(2000):
            ang = rng.uniform(0, 2 * math.pi)
            d = rng.uniform(0, 190) * (0.75 if R > 40 else 1.0)
            cx, cy = N / 2 + d * math.cos(ang), N / 2 + d * math.sin(ang) * 0.92
            gap = 6 if R > 40 else 12
            if all(math.hypot(cx - px, cy - py) > R + pr + gap for px, py, pr in placed):
                if R + 14 < cx < N - R - 14 and R + 14 < cy < N - R - 14:
                    placed.append((cx, cy, R))
                    break
    for cx, cy, R in placed:
        m = rock(rng, cx, cy, R, pal, k=int(rng.integers(5, 8)))
        sdf = sdf_from_mask(m > 0.5, 48, periodic=False, smooth=1.2)
        din = np.clip(-sdf, 0, None)
        bw = max(R * 0.24, 4)
        tone = math.exp(rng.normal(0, 0.07))
        col = np.broadcast_to(pal["face"] * tone, (N, N, 3)).astype(F32)
        col = mix(col, pal["patch_l"], patches(fbm(rng, 18, 2), 0.5, 0.6) * 0.35)
        sh, fac = bevel_shade(sdf, din, bw, periodic=False)
        col = mix(col, pal["light"], np.clip(sh / 0.18, 0, 1) * 0.95)
        col = mix(col, pal["dark"], np.clip(-sh / 0.64, 0, 1) * 0.9)
        line = np.exp(-((din - bw) / 1.5) ** 2) * (0.35 + 0.65 * np.clip(fac, 0, 1))
        col = mix(col, pal["hi"], line * 0.75)
        if R > 40:
            cm = crack_mask(rng, din, 1, bw * 0.9, width=3.2, wrap=False)
            col = paint_cracks(col, cm, pal, sstep(1, 3, din), periodic=False, strength=0.8)
        col = mix(col, pal["rim"], (1 - sstep(0, 2.4, din)) * 0.9)
        shadow = blur_pad(np.roll(np.roll(m, 7, 0), 5, 1), 5) * (1 - m)
        img = mix(img, C("2a2030"), np.clip(shadow, 0, 1) * (alpha > 0.5))
        alpha = np.maximum(alpha, np.clip(shadow, 0, 1) * 0.45)
        img = mix(img, col, m)
        alpha = np.maximum(alpha, m)
    return img, alpha


@texture("DecalCracks", "decal", None, None, "Organic", "Decals: cracked stone",
         "Cracks splitting a stone surface into a few chunks: dark painted cracks of "
         "varying width with a faint lit lip, fading out toward the edge. Transparent "
         "background.")
def decal_cracks(rng):
    x, y = coords()
    # an inner ring of sites makes cracks radiate from the impact point, an
    # outer ring closes some of them off into chunks
    pts = []
    a0 = rng.uniform(0, 2 * math.pi)
    for k in range(5):
        a = a0 + 2 * math.pi * k / 5 + rng.uniform(-0.25, 0.25)
        d = rng.uniform(90, 130)
        pts.append((N / 2 + d * math.cos(a), N / 2 + d * math.sin(a)))
    for k in range(6):
        a = a0 + 2 * math.pi * (k + 0.5) / 6 + rng.uniform(-0.2, 0.2)
        d = rng.uniform(290, 340)
        pts.append((N / 2 + d * math.cos(a), N / 2 + d * math.sin(a)))
    xw, yw = x + 7 * noise(rng, 14), y + 7 * noise(rng, 14)
    _, d1, d2 = voronoi(pts, xw, yw, period=4 * N)
    e = (np.sqrt(d2) - np.sqrt(d1)) / 2
    _, _, r, _ = polar()
    width = 2.0 + 3.2 * sstep(-1, 1.2, noise(rng, 30))
    width = width * (1 - sstep(120, 235, r))
    core = sstep(width + 0.9, width - 0.9, e)
    core = core * (1 - sstep(205, 240, r + 20 * noise(rng, 20)))
    # a few short side cracks
    p = Painter(wrap=False, ss=4)
    big = np.full((N, N), 999.0, F32)
    big[r > 200] = 0
    side = crack_mask(rng, big, 7, 1, seg=(10, 18), steps=(2, 5), width=3.4, wrap=False,
                      branch=0.3)
    core = np.maximum(core, side * (1 - sstep(190, 230, r)))
    core = blur_pad(core, 0.7)
    lip = np.clip(np.roll(np.roll(core, 3, 0), 2, 1) - core, 0, 1)
    halo = np.clip(blur_pad(core, 4) * 1.4, 0, 1)
    col = np.broadcast_to(C("3a2c3c"), (N, N, 3)).astype(F32)
    col = mix(col, C("b496a0"), lip / np.maximum(lip + core, 1e-3))
    alpha = np.clip(np.maximum.reduce([core * 0.95, lip * 0.5, halo * 0.22]), 0, 1)
    return col, alpha


@texture("DecalSoot", "decal", None, None, "Organic", "new",
         "Soft black-brown scorch mark: a dark base with flame-shaped tongues licking "
         "upward, feathered edges; for around the forge mouth. Transparent background.")
def decal_soot(rng):
    p = Painter(wrap=False, ss=2)
    p.ellipse(256, 350, 165, 95)
    for k in range(5):
        bx = 256 + (k - 2) * 60 + rng.uniform(-10, 10)
        top = 80 + abs(k - 2) * 50 + rng.uniform(-15, 15)
        w0 = rng.uniform(95, 115) * (1 - abs(k - 2) * 0.1)
        lean = (k - 2) * 12 + rng.uniform(-8, 8)
        pts, ws = [], []
        for i in range(11):
            t = i / 10
            yy = 330 + (top - 330) * t
            xx = bx + lean * t * t + 10 * math.sin(t * 4 + k)
            pts.append((xx, yy))
            ws.append(max(w0 * (1 - t) ** 0.7, 1.0))
        p.stroke(pts, ws)
    m = blur_pad(p.result(), 14.0)
    _, _, r, _ = polar()
    dens = np.clip(m * 1.2, 0, 1)
    _, yy = coords()
    a = dens ** 1.4 * (0.7 + 0.3 * sstep(90, 330, yy)) * (0.9 + 0.1 * fbm(rng, 30, 2)) * 0.95 * (1 - sstep(228, 252, r))
    col = mix(C("4b3933"), C("1d1517"), sstep(0.3, 0.95, dens))
    col = mix(col, C("2c2021"), patches(fbm(rng, 22, 2), 0.4, 0.6) * 0.2)
    col = mix(col, C("6a4632"), (1 - sstep(0.05, 0.45, dens)) * 0.4)
    return col, np.clip(a, 0, 1)


@texture("EndGrain", "decal", None, None, "Organic", "new",
         "Top of a cut log or stump filling the circle: bark ring, light end grain "
         "with wobbly growth rings, dark pith and radial cracks. Transparent outside.")
def end_grain(rng):
    cx = cy = N / 2
    dx, dy, r, th = polar(cx, cy)
    R = 250
    # irregular outline
    edge = R + 5 * noise(rng, 30)
    cover = sstep(0.8, -0.8, r - edge)
    rw = r + 6 * noise(rng, 40) + 3 * np.sin(th * 3 + 1.0)
    col = np.broadcast_to(C("d7955a"), (N, N, 3)).astype(F32)
    col = col * (1 + 0.05 * fbm(rng, 40, 2))[..., None]
    # rings: dark thin lines every ~16-22 px, wobbly
    ring_s = 19.0
    ph = rw / ring_s
    fr = ph - np.floor(ph)
    line = np.exp(-((fr - 0.5) / 0.09) ** 2) * sstep(10, 22, r)
    col = mix(col, C("b5733f"), line * 0.6)
    col = mix(col, C("e4ac70"), np.exp(-((fr - 0.15) / 0.12) ** 2) * 0.3)
    # light top-left, a touch darker bottom-right
    t = (dx * -0.55 + dy * -0.83) / R
    col = mix(col, C("e9b077"), np.clip(t, 0, 1) * 0.35)
    col = mix(col, C("b7743f"), np.clip(-t, 0, 1) * 0.25)
    # pith
    col = mix(col, C("8a522d"), 1 - sstep(6, 12, r + 3 * noise(rng, 6)))
    # radial cracks: wedges widening outward
    cp = Painter(wrap=False, ss=4)
    for _ in range(3):
        a = rng.uniform(0, 2 * math.pi)
        L = rng.uniform(110, 210)
        pts, ws = [], []
        for i in range(9):
            t_ = i / 8
            rad = 14 + t_ * L
            aa = a + 0.06 * math.sin(t_ * 5 + a)
            pts.append((cx + rad * math.cos(aa), cy + rad * math.sin(aa)))
            ws.append(1.5 + 7 * t_ ** 1.3)
        cp.stroke(pts, ws, caps=False)
    cm = blur_pad(cp.result(), 0.7)
    col = mix(col, C("e9b077"), np.clip(np.roll(np.roll(cm, 2, 0), 2, 1) - cm, 0, 1) * 0.5)
    col = mix(col, C("5a301c"), cm * 0.85)
    # bark ring and sapwood
    bark_in = edge - 20 - 4 * sstep(-1, 1, noise(rng, 8))
    sap = sstep(bark_in - 14, bark_in - 6, r)
    col = mix(col, C("e5ad72"), sap * 0.5)
    bark_m = sstep(-0.8, 0.8, r - bark_in)
    bark_c = mix(C("6e4731"), C("4a2f22"), sstep(edge - 12, edge - 2, r))
    bark_c = mix(bark_c, C("8a5b3d"), patches(noise(rng, 4, 1.0), 0.5, 0.3) * 0.5)
    col = mix(col, bark_c, bark_m)
    col = mix(col, C("2f1d16"), sstep(edge - 3, edge, r))
    return col, cover


def anvil_poly(cx, cy, s):
    pts = [(0, 22), (20, 15), (96, 15), (98, 30), (84, 36), (68, 40), (62, 54), (72, 62),
           (77, 76), (25, 76), (30, 62), (40, 54), (35, 40), (24, 37), (12, 31)]
    return [(cx + (px - 50) * s, cy + (py - 46) * s) for px, py in pts]


@texture("BannerAnvil", "decal", None, None, "Organic", "Props & Furniture #4",
         "Red pennant with a pale anvil emblem and a lighter trim, pointed bottom, no "
         "rod. The pennant is drawn at its true proportions (about 300x500 px, "
         "centred) on a transparent 512x512 square, so put it on a square face.")
def banner_anvil(rng):
    w2 = 150
    top, bot, tip = 8, 400, 504
    cx = N / 2
    outline = [(cx - w2, top), (cx + w2, top), (cx + w2, bot), (cx, tip), (cx - w2, bot)]
    p = Painter(wrap=False, ss=4)
    p.polygon(outline)
    m = p.result()
    sdf = sdf_from_mask(m > 0.5, 40, periodic=False, smooth=1.2)
    din = np.clip(-sdf, 0, None)
    x, y = coords()
    red, lt, dk = C("b23d43"), C("cf5450"), C("8a2d38")
    col = np.broadcast_to(red, (N, N, 3)).astype(F32)
    folds = noise(rng, 22, 200)
    col = mix(col, lt, np.clip(folds, 0, None) * 0.3)
    col = mix(col, dk, np.clip(-folds, 0, None) * 0.35)
    col = mix(col, lt, patches(fbm(rng, 30, 2), 0.6, 0.6) * 0.2)
    # trim band just inside the edge
    trim = sstep(9, 11, din) * (1 - sstep(19, 21, din))
    col = mix(col, C("d8605a"), trim * 0.9)
    col = mix(col, C("7a2430"), (1 - sstep(0.5, 3.5, din)) * 0.9)
    # hem at the top where the rod would pass
    hem = sstep(top + 34, top + 36, y) * 0 + (1 - sstep(top + 32, top + 36, y))
    col = mix(col, dk, hem * 0.45)
    col = mix(col, C("7a2430"), np.exp(-((y - (top + 36)) / 1.5) ** 2) * 0.6 * (din > 3))
    # emblem
    em = Painter(wrap=False, ss=4)
    em.polygon(anvil_poly(cx, 235, 2.05))
    emm = em.result()
    spark = Painter(wrap=False, ss=4)
    spark.polygon([(cx + 8, 118), (cx + 16, 140), (cx + 9, 156), (cx + 1, 140)])
    sm = spark.result()
    emc = mix(C("f1e1dc"), C("cdb3b0"), sstep(200, 300, y))
    col = mix(col, C("6e2430"), np.clip(blur_pad(np.roll(np.roll(emm, 4, 0), 3, 1), 2.0) - emm, 0, 1) * 0.5)
    col = mix(col, emc, emm)
    col = mix(col, C("f3c9a6"), sm * 0.9)
    return col, m


# ============================================================================
# SPRITES (256x256 RGBA particles)
# ============================================================================

S = 256


def spr_polar():
    x, y = coords(S, S)
    dx, dy = x - S / 2, y - S / 2
    return dx, dy, np.sqrt(dx * dx + dy * dy), np.arctan2(dy, dx)


def ramp(t, stops):
    """Piecewise-linear colour ramp over t in 0..1."""
    t = np.clip(t, 0, 1)
    out = np.zeros(t.shape + (3,), F32)
    out[:] = stops[0][1]
    for (a, ca), (b, cb) in zip(stops[:-1], stops[1:]):
        out = mix(out, mix(ca, cb, np.clip((t - a) / (b - a), 0, 1)), (t >= a).astype(F32))
    return out


GLOW_RAMP = [(0.0, C("fff6d2")), (0.18, C("ffe08a")), (0.45, C("ffb246")), (1.0, C("e8782a"))]


@texture("FxGlow", "sprite", None, None, "Organic", "Special/FX: glow",
         "Soft warm orb: white-yellow core fading through amber to transparent.", size=S)
def fx_glow(rng):
    dx, dy, r, th = spr_polar()
    rn = r / (S / 2)
    a = np.exp(-(rn / 0.45) ** 2) * (1 - sstep(0.8, 1.0, rn))
    a = np.clip(a * 1.1, 0, 1)
    col = ramp(rn / 0.8, GLOW_RAMP)
    return col, a


def ray_field(dx, dy, ang, length, width, power=1.6):
    """Tapered ray from the centre along +/- ang; returns coverage."""
    ca, sa = math.cos(ang), math.sin(ang)
    u = dx * ca + dy * sa
    v = -dx * sa + dy * ca
    t = np.clip(np.abs(u) / length, 0, 1)
    w = width * (1 - t) ** power
    return sstep(w + 0.8, w - 0.8, np.abs(v)) * (np.abs(u) < length)


@texture("FxSparkle", "sprite", None, None, "Organic", "Special/FX: 4-point sparkle",
         "Four-point star glint: thin tapering rays (vertical slightly longer), hot "
         "white core and a soft amber halo.", size=S)
def fx_sparkle(rng):
    dx, dy, r, th = spr_polar()
    rays = np.maximum(ray_field(dx, dy, 0, 112, 9, 1.8), ray_field(dx, dy, math.pi / 2, 124, 9, 1.8))
    rays_soft = blur_pad(np.maximum(ray_field(dx, dy, 0, 118, 22, 2.2),
                                    ray_field(dx, dy, math.pi / 2, 126, 22, 2.2)), 4)
    rn = r / (S / 2)
    halo = np.exp(-(rn / 0.28) ** 2)
    a = np.clip(np.maximum.reduce([rays, rays_soft * 0.45, halo * 0.8]), 0, 1)
    a = a * (1 - sstep(0.92, 1.0, rn))
    col = ramp(rn / 0.9, GLOW_RAMP)
    col = mix(col, C("fffbe8"), rays * (1 - sstep(0.0, 0.6, rn)))
    return col, a


@texture("FxBurst", "sprite", None, None, "Organic", "Special/FX: starburst",
         "Eight-point starburst (alternating long and short straight spikes) with a "
         "white-hot centre, amber rays, soft glow and a few flying sparks.", size=S)
def fx_burst(rng):
    dx, dy, r, th = spr_polar()
    k = 8
    long_r, short_r, valley = 124, 80, 20
    pts = []
    for i in range(2 * k):
        a = -math.pi / 2 + i * math.pi / k
        if i % 2 == 0:
            rad = long_r if (i // 2) % 2 == 0 else short_r
        else:
            rad = valley
        pts.append((S / 2 + rad * math.cos(a), S / 2 + rad * math.sin(a)))
    p = Painter(S, S, ss=4, wrap=False)
    p.polygon(pts)
    star = p.result()
    # thinner, fainter secondary spikes between the main ones
    p2 = Painter(S, S, ss=4, wrap=False)
    for i in range(k):
        a = -math.pi / 2 + (i + 0.5) * 2 * math.pi / k
        L = rng.uniform(70, 100)
        pts2 = [(S / 2 + 8 * math.cos(a + 1.2), S / 2 + 8 * math.sin(a + 1.2)),
                (S / 2 + L * math.cos(a), S / 2 + L * math.sin(a)),
                (S / 2 + 8 * math.cos(a - 1.2), S / 2 + 8 * math.sin(a - 1.2))]
        p2.polygon(pts2)
    star2 = p2.result()
    rn = r / (S / 2)
    glow = np.exp(-(rn / 0.4) ** 2)
    sp = Painter(S, S, ss=4, wrap=False)
    for _ in range(14):
        a = rng.uniform(0, 2 * math.pi)
        d = rng.uniform(70, 112)
        L = rng.uniform(5, 10)
        sp.stroke([(S / 2 + d * math.cos(a), S / 2 + d * math.sin(a)),
                   (S / 2 + (d + L) * math.cos(a), S / 2 + (d + L) * math.sin(a))], [3.4, 1.0])
    spk = sp.result()
    a = np.clip(np.maximum.reduce([star, star2 * 0.6, glow * 0.8, spk]), 0, 1)
    a = a * (1 - sstep(0.94, 1.0, rn))
    col = ramp(r / 125, [(0.0, C("fffbe6")), (0.15, C("ffeaa6")), (0.45, C("ffc052")),
                         (1.0, C("f08a2e"))])
    col = mix(col, C("ffd27a"), spk)
    return col, a


SMOKE = (C("e2d7d2"), C("bdafad"), C("928389"))


@texture("FxSmokePuff", "sprite", None, None, "Organic", "Special/FX: smoke puff",
         "Cartoon smoke puff: a cluster of soft round lumps in warm light grey, each "
         "lit from the top-left, with feathered edges.", size=S)
def fx_smoke_puff(rng):
    blobs = [(138, 72, 28), (96, 62, 13), (114, 106, 42), (156, 112, 38), (62, 130, 24),
             (196, 126, 22), (84, 158, 40), (172, 156, 42), (128, 150, 52), (128, 192, 34)]
    blobs = [(cx + rng.uniform(-4, 4), cy + rng.uniform(-4, 4), R) for cx, cy, R in blobs]
    img, a = smoke_lumps(rng, blobs, S, *SMOKE, edge=6)
    _, _, r, _ = spr_polar()
    a = a * 0.9 * (0.9 + 0.1 * noise(rng, 10, shape=(S, S)))
    return img, np.clip(a, 0, 1) * (1 - sstep(0.9, 1.0, r / (S / 2)))


@texture("FxSmokeWisp", "sprite", None, None, "Organic", "Special/FX: smoke wisp",
         "Thin rising smoke wisp: a wavy column of soft puffs that widens and fades "
         "toward the top. Centred, the base of the column near the bottom edge.", size=S)
def fx_smoke_wisp(rng):
    blobs = []
    ts = np.clip(np.linspace(0, 1, 14) + rng.uniform(-0.025, 0.025, 14), 0, 1)
    for i, t in enumerate(ts):
        yy = 226 - t * 192
        side = (-1) ** i * rng.uniform(2, 7) * (0.3 + t)
        xx = 128 + 16 * math.sin(t * 7.0 + 0.4) * (0.35 + t) + side
        R = 9 + 16 * t ** 0.9 + rng.uniform(-2, 3)
        blobs.append((xx, yy, R))
    img, a = smoke_lumps(rng, blobs[::-1], S, *SMOKE, edge=8)
    x, y = coords(S, S)
    fade = 0.3 + 0.7 * sstep(25, 175, y)
    a = blur_pad(a, 1.5) * fade * 0.8
    a = a * (1 - sstep(0.9, 1.0, np.sqrt((x - S / 2) ** 2 + (y - S / 2) ** 2) / (S / 2)))
    return img, a


@texture("FxEmber", "sprite", None, None, "Organic", "new",
         "A tiny bright ember: small white-hot speck with an orange glow falling off "
         "quickly to transparent.", size=S)
def fx_ember(rng):
    dx, dy, r, th = spr_polar()
    core = sstep(12, 8, r)
    glow = np.exp(-(r / 34) ** 2) * 0.85 + np.exp(-(r / 80) ** 2) * 0.25
    a = np.clip(np.maximum(core, glow), 0, 1) * (1 - sstep(115, 128, r))
    col = ramp(r / 90, [(0.0, C("fffbe8")), (0.12, C("ffe49a")), (0.35, C("ffa340")),
                        (1.0, C("e2561f"))])
    return col, a


# White sprites for the materials' own effects (src/client/MaterialAura):
# drawn in white and light greys so a ParticleEmitter's Color tints them
# cleanly (the sprites above are warm).

WHITE = C("ffffff")


def _grey(v):
    """A grey image from values 0..1 (1 white)."""
    v = np.clip(v, 0, 1).astype(F32)
    return np.stack([v, v, v], -1)


@texture("FxDot", "sprite", None, None, "Organic", "new",
         "A soft white dot: a small bright core with a short glow falling off to "
         "transparent, for motes, spores, embers and dust (tinted by the emitter).", size=S)
def fx_dot(rng):
    dx, dy, r, th = spr_polar()
    core = sstep(30, 18, r)
    glow = np.exp(-(r / 46) ** 2) * 0.8 + np.exp(-(r / 90) ** 2) * 0.2
    a = np.clip(np.maximum(core, glow), 0, 1) * (1 - sstep(116, 128, r))
    return _grey(1 - 0.12 * sstep(20, 100, r)), a


@texture("FxTwinkle", "sprite", None, None, "Organic", "new",
         "A white four-point twinkle: thin tapering rays and a small round core with a "
         "faint halo, for gem glints and stars (tinted by the emitter).", size=S)
def fx_twinkle(rng):
    dx, dy, r, th = spr_polar()
    rays = np.maximum(ray_field(dx, dy, 0, 104, 7, 1.8), ray_field(dx, dy, math.pi / 2, 116, 7, 1.8))
    core = sstep(16, 8, r)
    halo = np.exp(-(r / 30) ** 2) * 0.6
    a = np.clip(np.maximum.reduce([rays, core, halo]), 0, 1) * (1 - sstep(118, 128, r))
    return _grey(np.ones_like(r)), a


@texture("FxFlame", "sprite", None, None, "Organic", "new",
         "A small white flame tongue: round at the base, drawn up to a soft point, a "
         "bright core and greyer edges, the base near the bottom (tinted by the emitter).", size=S)
def fx_flame(rng):
    x, y = coords(S, S)
    # a round base (a disc) and a tongue drawn up from it to a soft point
    base_y, R = 182.0, 44.0
    disc = np.sqrt((x - S / 2) ** 2 + (y - base_y) ** 2) / R
    s = np.clip((base_y - y) / 158, 0, 1)  # 0 at the base's middle, 1 at the tip
    sway = 9 * np.sin(s * 3.0 + 0.5) * s
    half = R * (1 - s) ** 1.25 + 0.5
    tongue = np.where(y < base_y, np.abs(x - S / 2 - sway) / half, 9.0)
    d = np.minimum(disc, tongue)
    a = (1 - sstep(0.62, 1.0, d)) * (1 - sstep(0.7, 1.0, s))
    a = blur_pad(a.astype(F32), 2.5)
    core = 1 - 0.3 * sstep(0.2, 0.85, d) - 0.18 * s
    return _grey(core), np.clip(a, 0, 1)


@texture("FxMist", "sprite", None, None, "Organic", "new",
         "A soft white wisp of mist: a cloudy blob with uneven thin edges, mostly "
         "transparent, for coloured mists (tinted by the emitter).", size=S)
def fx_mist(rng):
    dx, dy, r, th = spr_polar()
    n = fbm(rng, 18, 4, shape=(S, S))
    n = (n - n.min()) / (n.max() - n.min() + 1e-6)
    fall = np.exp(-(r / 78) ** 2)
    a = np.clip(fall * (0.35 + 0.9 * n) - 0.12, 0, 1) * 0.75 * (1 - sstep(110, 128, r))
    return _grey(0.92 + 0.08 * n), a


@texture("FxPetal", "sprite", None, None, "Organic", "new",
         "A single white petal: a rounded teardrop, slightly darker toward its base "
         "(tinted by the emitter).", size=S)
def fx_petal(rng):
    x, y = coords(S, S)
    u = (x - S / 2) / 70
    v = (y - S / 2) / 100  # -1 top (broad) .. 1 bottom (base)
    w = np.sqrt(np.clip(1 - v ** 2, 0, 1)) * (1 - 0.35 * np.clip(v, 0, 1))
    a = blur_pad((np.abs(u) < w).astype(F32), 2.0)
    shade = 1 - 0.18 * np.clip(v, 0, 1) - 0.06 * np.abs(u)
    return _grey(shade), np.clip(a, 0, 1)


@texture("FxLeaf", "sprite", None, None, "Organic", "new",
         "A small white leaf: pointed at both ends, a faint darker midrib down its "
         "length (tinted by the emitter).", size=S)
def fx_leaf(rng):
    x, y = coords(S, S)
    u = (x - S / 2) / 62
    v = (y - S / 2) / 108
    w = (1 - np.abs(v) ** 1.6) * (1 - 0.15 * v)
    a = blur_pad(((np.abs(u) < w) & (np.abs(v) < 1)).astype(F32), 2.0)
    rib = np.exp(-(u / 0.05) ** 2) * (np.abs(v) < 0.9)
    shade = 1 - 0.12 * rib - 0.08 * np.abs(u)
    return _grey(shade), np.clip(a, 0, 1)


@texture("FxFlake", "sprite", None, None, "Organic", "new",
         "A small white snowflake: six soft arms with a pair of short branches each and "
         "a round middle (tinted by the emitter).", size=S)
def fx_flake(rng):
    dx, dy, r, th = spr_polar()
    a = sstep(14, 8, r)
    for k in range(6):
        ang = k * math.pi / 3 + math.pi / 2
        a = np.maximum(a, ray_field(dx, dy, ang, 104, 7, 0.6) * (r > 0))
        ca, sa = math.cos(ang), math.sin(ang)
        for at, ln in ((50, 30), (78, 20)):
            bx, by = dx - at * ca, dy - at * sa
            for side in (-1, 1):
                ba = ang + side * math.pi / 3
                u = bx * math.cos(ba) + by * math.sin(ba)
                v = -bx * math.sin(ba) + by * math.cos(ba)
                br = sstep(4.5, 2.5, np.abs(v)) * (u > 0) * (u < ln)
                a = np.maximum(a, br)
    a = blur_pad(a.astype(F32), 1.2) * (1 - sstep(116, 128, r))
    return _grey(np.ones_like(r)), np.clip(a, 0, 1)


@texture("FxBubble", "sprite", None, None, "Organic", "new",
         "A white bubble: a thin bright rim round a nearly clear middle, with a small "
         "highlight near its top left (tinted by the emitter).", size=S)
def fx_bubble(rng):
    dx, dy, r, th = spr_polar()
    R = 96
    rim = np.exp(-((r - R) / 7) ** 2)
    fill = 0.12 * (r < R)
    hl = np.exp(-(((dx + 36) ** 2 + (dy + 40) ** 2) / 18 ** 2)) * 0.9
    a = np.clip(rim + fill + hl, 0, 1) * (1 - sstep(116, 128, r))
    return _grey(np.ones_like(r)), a


# Overlays that drift slowly across live materials (src/shared/MaterialLive,
# src/client/LiveLook): white on transparent so a Texture's colour tints
# them, tiling seamlessly, and only soft clouds, round blobs and round dots
# (no lines, rings or streaks).

def _wrap_dots(rng, count, r_lo, r_hi, halo):
    """Round soft dots with wrap-around: a core of radius r and a faint halo."""
    x, y = coords()
    a = np.zeros((N, N), F32)
    for _ in range(count):
        cx, cy = rng.uniform(0, N, 2)
        r = rng.uniform(r_lo, r_hi)
        d2 = wrapd(x - cx) ** 2 + wrapd(y - cy) ** 2
        core = np.exp(-d2 / (r * r))
        glow = halo * np.exp(-d2 / ((3 * r) ** 2))
        a = np.maximum(a, (core + glow) * rng.uniform(0.55, 1.0))
    return np.clip(a, 0, 1).astype(F32)


@texture("LiveCloud", "overlay", None, None, "Organic", "new",
         "Soft white cloud patches on transparent, tiling seamlessly: a slow haze that "
         "drifts over water, mist, ghost and sky materials (tinted by a Texture).")
def live_cloud(rng):
    n = 0.78 * noise(rng, 54) + 0.22 * noise(rng, 22)
    n = n / (n.std() + 1e-9)
    a = sstep(-0.7, 2.1, n) * 0.85
    return _grey(np.ones((N, N), F32)), a.astype(F32)


@texture("LiveBlobs", "overlay", None, None, "Organic", "new",
         "Soft round white blobs of several sizes on transparent, tiling seamlessly: "
         "slow welling light over lava, magma, slime and plasma (tinted by a Texture).")
def live_blobs(rng):
    x, y = coords()
    g = np.zeros((N, N), F32)
    for _ in range(18):
        cx, cy = rng.uniform(0, N, 2)
        R = rng.uniform(16, 50)
        d2 = wrapd(x - cx) ** 2 + wrapd(y - cy) ** 2
        g = np.maximum(g, np.exp(-d2 / (R * R)) * rng.uniform(0.6, 1.0))
    a = sstep(0.04, 0.85, g) * 0.9
    return _grey(np.ones((N, N), F32)), a.astype(F32)


@texture("LiveSpecks", "overlay", None, None, "Organic", "new",
         "Small round white specks with faint halos on transparent, tiling seamlessly, a "
         "few a little larger: stars drifting over cosmic materials (tinted by a Texture).")
def live_specks(rng):
    a = np.maximum(_wrap_dots(rng, 70, 1.6, 3.2, 0.18), _wrap_dots(rng, 7, 4.0, 6.0, 0.25))
    return _grey(np.ones((N, N), F32)), a


# ============================================================================
# UI (9-slice pieces)
# ============================================================================

def rounded_rect_sdf(x, y, x0, y0, x1, y1, r):
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    hx, hy = (x1 - x0) / 2 - r, (y1 - y0) / 2 - r
    dx = np.abs(x - cx) - hx
    dy = np.abs(y - cy) - hy
    return (np.sqrt(np.maximum(dx, 0) ** 2 + np.maximum(dy, 0) ** 2)
            + np.minimum(np.maximum(dx, dy), 0) - r).astype(F32)


def ui_banner(rng, base, lt, dk, outline, trim):
    W, H = 256, 512
    x, y = coords(H, W)
    # wooden rod with knobs
    rod_y, rod_r = 24, 9
    rod = sstep(0.8, -0.8, np.abs(y - rod_y) - rod_r) * (x > 10) * (x < W - 10)
    knob = np.zeros((H, W), F32)
    for kx in (12, W - 12):
        knob = np.maximum(knob, sstep(0.8, -0.8, np.sqrt((x - kx) ** 2 + (y - rod_y) ** 2) - 12))
    wood = mix(C("9a5c34"), C("c98552"), sstep(rod_y + 4, rod_y - 6, y))
    wood = mix(wood, C("5e331c"), sstep(rod_y + 3, rod_y + 9, y) * 0.8)
    kd = np.sqrt((x - np.where(x < W / 2, 12, W - 12)) ** 2 + (y - rod_y) ** 2)
    kt = ((x - np.where(x < W / 2, 12, W - 12)) * -0.55 + (y - rod_y) * -0.83) / 12
    knob_c = mix(C("8a5230"), C("d39462"), np.clip(kt, 0, 1))
    knob_c = mix(knob_c, C("4e2a18"), sstep(9.5, 12, kd))
    # cloth: hangs from just over the rod, swallowtail notch at the bottom
    L, R, T = 26, W - 26, 14
    bot, notch = 500, 430
    p = Painter(W, H, ss=4, wrap=False)
    p.polygon([(L, T), (R, T), (R, bot), (W / 2, notch), (L, bot)])
    cm = p.result()
    sdf = sdf_from_mask(cm > 0.5, 30, periodic=False, smooth=1.0)
    din = np.clip(-sdf, 0, None)
    col = np.broadcast_to(base, (H, W, 3)).astype(F32)
    folds = noise(rng, 16, 300, shape=(H, W))
    col = mix(col, lt, np.clip(folds, 0, None) * 0.25)
    col = mix(col, dk, np.clip(-folds, 0, None) * 0.25)
    col = col * (1 + 0.02 * np.sin(2 * math.pi * x / 8) * np.sin(2 * math.pi * y / 8))[..., None]
    trim_m = sstep(8, 10, din) * (1 - sstep(14, 16, din))
    col = mix(col, trim, trim_m * 0.8)
    col = mix(col, dk, (1 - sstep(3, 9, din)) * 0.5)
    col = mix(col, outline, (1 - sstep(0.5, 3.0, din)) * 0.9)
    # top fold over the rod
    col = mix(col, dk, (1 - sstep(rod_y + 12, rod_y + 18, y)) * 0.4)
    col = mix(col, outline, np.exp(-((y - (rod_y + 16)) / 1.5) ** 2) * 0.5 * (din > 3))
    # shadow of the cloth fold on the rod part
    img = col
    a = cm
    # rod passes in front of the cloth at its very top
    front = np.maximum(rod * 0, 0)
    img = mix(img, wood, rod * (1 - cm) + rod * cm * 0.0)
    a = np.maximum(a, rod)
    img = mix(img, knob_c, knob)
    a = np.maximum(a, knob)
    return img, a


UI_BANNER_SLICE = "SliceCenter 40,72,216,416 (px: left,top,right,bottom). The rod and the swallowtail notch sit outside the centre, so stretch it freely."


@texture("UiBannerCream", "ui", None, None, "Organic", "UI/Other: cream banner",
         "Cream hanging banner on a wooden rod with a swallowtail notch, 256x512. "
         + UI_BANNER_SLICE, size=(256, 512))
def ui_banner_cream(rng):
    return ui_banner(rng, C("e0c6b0"), C("efdcc8"), C("c6a895"), C("7a5a52"), C("cfb19e"))


@texture("UiBannerRed", "ui", None, None, "Organic", "UI/Other: red banner",
         "Red hanging banner on a wooden rod with a swallowtail notch, 256x512. "
         + UI_BANNER_SLICE, size=(256, 512))
def ui_banner_red(rng):
    return ui_banner(rng, C("b23d43"), C("cc5250"), C("8e2f39"), C("5e1d28"), C("d0605a"))


@texture("UiShade", "ui", None, None, "Organic", "UI/Other: soft shade",
         "White disc, 256x256, whose alpha falls off softly from the middle to nothing at "
         "the edge. Used as a nine-slice (SliceCenter 127,127,129,129) and tinted dark: "
         "the soft dark patch behind menu lettering. The corners are quarter discs and "
         "the edges the same falloff, so it stretches to any box with no seam.",
         size=(256, 256))
def ui_shade(rng):
    x, y = coords(256, 256)
    t = np.clip(np.sqrt((x - 128) ** 2 + (y - 128) ** 2) / 127.0, 0, 1)
    # a soft, roughly Gaussian shoulder that reaches exactly zero at the rim
    a = np.exp(-2.6 * t * t) * (1 - t ** 4)
    a = a / a.max()
    return _grey(np.ones((256, 256), F32)), a.astype(F32)


@texture("UiShadeRound", "ui", None, None, "Organic", "UI/Other: rounded soft shade",
         "White disc, 256x256: solid out to 40% of its radius, then the same soft shoulder "
         "as UiShade down to nothing at the rim. Used as a nine-slice (SliceCenter "
         "127,127,129,129) and tinted dark: the featherboxes (Client.Forge.shade). Its "
         "corners are quarter discs with a solid middle, so a box drawn with it reads as a "
         "rounded rectangle with a soft edge rather than a blurred square (request: \"Make "
         "the featherboxes have rounded corners\").",
         size=(256, 256))
def ui_shade_round(rng):
    x, y = coords(256, 256)
    t = np.clip(np.sqrt((x - 128) ** 2 + (y - 128) ** 2) / 127.0, 0, 1)
    s = np.clip((t - 0.4) / 0.6, 0, 1)  # 0 at the solid middle's edge, 1 at the rim
    a = np.exp(-2.6 * s * s) * (1 - s ** 4)
    return _grey(np.ones((256, 256), F32)), a.astype(F32)


def ui_frame_base(r=22):
    x, y = coords()
    sdf = rounded_rect_sdf(x, y, 4, 4, N - 4, N - 4, r)
    return x, y, sdf


@texture("UiPanelStone", "ui", None, None, "Organic", "UI/Other: stone panel",
         "Stone UI panel, 512x512: bevelled stone frame with corner blocks and long "
         "lintel stones, recessed purple-grey centre. SliceCenter 72,72,440,440 "
         "(px: left,top,right,bottom).")
def ui_panel_stone(rng):
    x, y, outer = ui_frame_base(18)
    Fw = 60
    pal = STONE
    # frame pieces: four corner blocks and four strips, separated by joints
    inner_sdf = rounded_rect_sdf(x, y, Fw, Fw, N - Fw, N - Fw, 8)
    lab = np.zeros((N, N), np.int64)
    cx_ = np.where(x < Fw + 2, 0, np.where(x > N - Fw - 2, 2, 1))
    cy_ = np.where(y < Fw + 2, 0, np.where(y > N - Fw - 2, 2, 1))
    lab = cx_ * 3 + cy_
    frame = (outer < 0) & (inner_sdf > 0)
    b = (lab != np.roll(lab, 1, 0)) | (lab != np.roll(lab, 1, 1))
    joints = edt_pad(b, 10) < 3.0
    stones = frame & ~joints & (inner_sdf > 4)
    sdf = sdf_from_mask(stones, 32, periodic=False, smooth=1.2)
    din = np.clip(-sdf, 0, None)
    col = np.broadcast_to(C("8e7480"), (N, N, 3)).astype(F32)
    # mottling that does not vary along the strips (stretch-safe)
    along = np.where((cx_ == 1) & (cy_ != 1), noise(rng, 400, 10), noise(rng, 10, 400))
    col = col * (1 + 0.04 * along)[..., None]
    sh, fac = bevel_shade(sdf, din, 10, periodic=False)
    col = mix(col, pal["light"], np.clip(sh / 0.18, 0, 1) * 0.9)
    col = mix(col, pal["dark"], np.clip(-sh / 0.64, 0, 1) * 0.8)
    line = np.exp(-((din - 10) / 1.4) ** 2) * (0.3 + 0.7 * np.clip(fac, 0, 1))
    col = mix(col, pal["hi"], line * 0.8)
    col = mix(col, pal["rim"], (1 - sstep(0, 2.4, din)) * 0.9)
    # recessed centre
    cin = inner_sdf < 0
    face = np.broadcast_to(C("806670"), (N, N, 3)).astype(F32)
    face = mix(face, pal["patch_l"], patches(fbm(rng, 60, 2), 0.5, 0.8) * 0.25)
    face = mix(face, pal["patch_d"], patches(fbm(rng, 60, 2), 0.6, 0.8) * 0.25)
    d_in = np.clip(-inner_sdf, 0, None)
    ish, ifac = bevel_shade(-inner_sdf, d_in, 1, periodic=False)
    _, fdir = bevel_shade(inner_sdf, d_in, 1, periodic=False)
    recess = (1 - sstep(0, 22, d_in))
    face = mix(face, C("4e3d50"), recess * np.clip(fdir, 0, 1) * 0.55)
    face = mix(face, pal["light"], (1 - sstep(0, 6, d_in)) * np.clip(-fdir, 0, 1) * 0.35)
    img = np.broadcast_to(pal["mortar_dark"], (N, N, 3)).astype(F32)
    img = mix(img, col, sstep(-0.8, 0.8, -sdf))
    img = np.where(cin[..., None], face, img)
    img = mix(img, pal["rim"], (1 - sstep(0, 3, -outer)) * 0.95)
    a = sstep(0.8, -0.8, outer)
    return img, a


@texture("UiPanelWood", "ui", None, None, "Organic", "UI/Other: wood panel",
         "Wooden UI panel, 512x512: board frame with nailed corners around four "
         "darker vertical planks. SliceCenter 72,72,440,440 (px: left,top,right,bottom).")
def ui_panel_wood(rng):
    f = wood_fields(rng, dark=22, light=12, knots=1)
    pal = WOOD
    x, y, outer = ui_frame_base(16)
    a = sstep(0.8, -0.8, outer)
    Fw = 58
    img = np.broadcast_to(pal["mortar"], (N, N, 3)).astype(F32).copy()
    xs = np.linspace(Fw - 6, N - Fw + 6, 5)
    for i in range(4):
        poly = [(xs[i] + 3, Fw - 8), (xs[i + 1] - 3, Fw - 8), (xs[i + 1] - 3, N - Fw + 8),
                (xs[i] + 3, N - Fw + 8)]
        col, cov, sdf = board_layer(f, pal, poly, math.pi / 2, rng.uniform(0, N, 2), tone=0.88)
        col = shade_layer(col, sdf, pal, rng, bw=5, worn=0.3)
        img = mix(img, col, cov)
    layers = [
        ([(4, Fw), (Fw, Fw), (Fw, N - Fw), (4, N - Fw)], math.pi / 2),
        ([(N - Fw, Fw), (N - 4, Fw), (N - 4, N - Fw), (N - Fw, N - Fw)], math.pi / 2),
        ([(4, 4), (N - 4, 4), (N - 4, Fw), (4, Fw)], 0.0),
        ([(4, N - Fw), (N - 4, N - Fw), (N - 4, N - 4), (4, N - 4)], 0.0),
    ]
    for poly, ang in layers:
        col, cov, sdf = board_layer(f, pal, poly, ang, (rng.uniform(0, N), rng.uniform(0, N)),
                                    tone=1.04)
        col = shade_layer(col, sdf, pal, rng, bw=7, worn=0.6)
        sh = blur_pad(np.roll(np.roll(cov, 6, 0), 5, 1), 4.0) * (1 - cov)
        img = mix(img, pal["mortar"], np.clip(sh, 0, 1) * 0.5)
        img = mix(img, col, cov)
    for (nx, ny) in [(Fw / 2 + 2, Fw / 2 + 2), (N - Fw / 2 - 2, Fw / 2 + 2),
                     (Fw / 2 + 2, N - Fw / 2 - 2), (N - Fw / 2 - 2, N - Fw / 2 - 2)]:
        img = nail_head(img, nx, ny, 6.5, C("3c2b2e"), C("9a8a90"), wrap=False)
    img = mix(img, pal["rim"], (1 - sstep(0, 3, -outer)) * 0.95)
    return img, a


def smoke_lumps(rng, blobs, size, light, mid, dark, edge=5.0):
    """Painterly smoke: soft round lumps, each lit from the top-left; blobs are
    drawn in order, later ones in front."""
    x, y = coords(size, size)
    img = np.zeros((size, size, 3), F32)
    img[:] = mid
    alpha = np.zeros((size, size), F32)
    wob = noise(rng, 6, shape=(size, size))
    for cx, cy, R in blobs:
        d = np.sqrt((x - cx) ** 2 + (y - cy) ** 2) + 2.0 * wob
        m = sstep(R + edge, R - edge, d)
        t = ((x - cx) * -0.55 + (y - cy) * -0.83) / R
        c = mix(mid, light, sstep(-0.15, 0.55, t))
        c = mix(c, dark, sstep(-0.35, -0.95, t) * 0.55)
        # faint shadow of this lump on the ones behind it
        sh = blur_pad(np.roll(np.roll(m, 3, 0), 2, 1), 4) * (1 - m)
        img = mix(img, dark, np.clip(sh, 0, 1) * 0.25 * alpha)
        img = mix(img, c, m)
        alpha = np.maximum(alpha, m)
    return img, blur_pad(alpha, 1.5)


# ============================================================================
# BACKDROP (built from free stock art by stock_backdrop.py, not painted here)
# ============================================================================

def external(name, kind, source, description):
    """A texture another tool writes: listed in the manifest, never built."""
    TEXTURES.append(dict(name=name, kind=kind, baseMaterial=None, studsPerTile=None,
                         pattern="Organic", source=source, description=description,
                         fn=None, size=None))


external("Backdrop", "backdrop",
         "CC0 stock (see CREDITS.md): Glitch 'Fasena Preserve' layers, 'Cloud set'",
         "View over the courtyard wall, 1024x384, not tiled: the reference's blue sky, "
         "soft cumulus clouds, a line of round cartoon trees and far hills on a meadow. "
         "Built by tools/textures/stock_backdrop.py from CC0 stock art. Shown on a "
         "184x69-stud sheet 78 studs behind the bench; the ground line (y = 0) is "
         "row 350.6.")

external("IconAtlas", "ui",
         "UI references (menus): tools/icons",
         "The menus' flat icons, 1024x1024: cut out of the UI reference screens by "
         "tools/icons/crop_refs.py (assets/icons) and packed with the vector icons' "
         "masks by tools/icons/icons.cjs; src/client/IconAtlas.luau maps each icon's cell.")


# ============================================================================
# REVIEW CONTACT SHEET
# ============================================================================

# Boxes (x0, y0, x1, y1) on the 1536x1024 texture reference sheet ("sheet")
# or the 1624x484 scene render ("scene") that each texture is modelled on.
REF = {
    "StoneBrick": [("sheet", (560, 53, 700, 219)), ("sheet", (633, 290, 770, 460))],
    "StoneBrickLight": [("sheet", (839, 53, 1021, 219)), ("sheet", (775, 290, 920, 460))],
    "Cobble": [("sheet", (703, 53, 835, 219))],
    "StoneFace": [("sheet", (575, 65, 690, 150))],
    "FloorFlags": [("sheet", (18, 290, 161, 460))],
    "FloorTiles": [("sheet", (166, 290, 303, 460))],
    "FloorDiamond": [("sheet", (454, 290, 603, 460))],
    "WoodGrain": [("sheet", (439, 53, 535, 219))],
    "WoodPlanks": [("sheet", (18, 53, 160, 219))],
    "FloorWood": [("sheet", (308, 290, 450, 460))],
    "WoodCrate": [("sheet", (304, 53, 435, 219)), ("sheet", (15, 535, 160, 710))],
    "Bark": [("scene", (735, 200, 800, 275))],
    "RoofRed": [("sheet", (1137, 290, 1269, 460))],
    "RoofBlue": [("sheet", (1275, 290, 1399, 460))],
    "RoofDark": [("sheet", (1407, 290, 1523, 460))],
    "MetalIron": [("sheet", (1046, 53, 1168, 219))],
    "MetalDark": [("sheet", (1177, 53, 1285, 219))],
    "MetalGold": [("sheet", (1293, 53, 1398, 219))],
    "MetalSteel": [("sheet", (1406, 53, 1523, 219))],
    "IronForged": [("scene", (150, 280, 335, 360))],
    "Foliage": [("scene", (860, 160, 1000, 260))],
    "Grass": [("scene", (800, 255, 1000, 300))],
    "ClothRed": [("sheet", (1235, 800, 1305, 960))],
    "ClothCream": [("sheet", (1135, 800, 1225, 960))],
    "DecalDirt": [("sheet", (620, 800, 735, 960))],
    "DecalMoss": [("sheet", (732, 800, 840, 960))],
    "DecalRubble": [("sheet", (840, 810, 975, 955))],
    "DecalCracks": [("sheet", (985, 800, 1102, 962))],
    "DecalSoot": [("scene", (0, 150, 190, 300))],
    "EndGrain": [("scene", (145, 340, 330, 410))],
    "BannerAnvil": [("sheet", (462, 530, 592, 712))],
    "FxGlow": [("sheet", (15, 790, 125, 960))],
    "FxSparkle": [("sheet", (128, 800, 235, 940))],
    "FxBurst": [("sheet", (238, 795, 368, 955))],
    "FxSmokePuff": [("sheet", (370, 810, 485, 950))],
    "FxSmokeWisp": [("sheet", (495, 770, 590, 955))],
    "FxEmber": [("scene", (20, 240, 120, 300))],
    "UiBannerCream": [("sheet", (1130, 795, 1230, 965))],
    "UiBannerRed": [("sheet", (1230, 795, 1310, 965))],
    "UiPanelStone": [("sheet", (1335, 795, 1436, 965))],
    "UiPanelWood": [("sheet", (1438, 795, 1526, 965))],
}


def _font(size):
    from PIL import ImageFont
    for f in ("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
              "/usr/share/fonts/truetype/freefont/FreeSansBold.ttf"):
        if Path(f).exists():
            return ImageFont.truetype(f, size)
    return ImageFont.load_default(size=size)


def contact_sheet(out_path, tex_dir, sheet_path=None, scene_path=None):
    """Review sheet: each surface tiled 2x2 next to its reference crop, then the
    decals, sprites and UI pieces over mid grey."""
    refs = {}
    if sheet_path and Path(sheet_path).exists():
        refs["sheet"] = Image.open(sheet_path).convert("RGB")
    if scene_path and Path(scene_path).exists():
        refs["scene"] = Image.open(scene_path).convert("RGB")
    bg = (34, 31, 38)
    grey = (128, 128, 128)
    font, small = _font(26), _font(17)
    T = 400                                  # displayed size of a 2x2 tile block
    pad = 18
    cells = []

    def ref_imgs(name, h):
        out = []
        for key, box in REF.get(name, []):
            if key in refs:
                c = refs[key].crop(box)
                sc = min(h / c.height, h * 1.15 / c.width)
                out.append(c.resize((max(1, round(c.width * sc)), max(1, round(c.height * sc))),
                                    Image.LANCZOS))
        return out

    def cell_surface(e):
        im = Image.open(tex_dir / f"{e['name']}.png").convert("RGB")
        tile = Image.new("RGB", (im.width * 2, im.height * 2))
        for i in range(2):
            for j in range(2):
                tile.paste(im, (i * im.width, j * im.height))
        tile = tile.resize((T, T), Image.LANCZOS)
        return [tile] + ref_imgs(e["name"], T)

    def checker(w, h):
        return Image.new("RGB", (w, h), grey)

    def cell_alpha(e):
        im = Image.open(tex_dir / f"{e['name']}.png").convert("RGBA")
        sc = T / max(im.width, im.height)
        im = im.resize((round(im.width * sc), round(im.height * sc)), Image.LANCZOS)
        base = checker(im.width, im.height)
        base.paste(im, (0, 0), im)
        return [base] + ref_imgs(e["name"], T)

    for e in TEXTURES:
        parts = cell_surface(e) if e["kind"] == "surface" else cell_alpha(e)
        cells.append((e, parts))

    cols = 3
    cell_w = max(sum(p.width for p in parts) + pad * (len(parts) - 1) for _, parts in cells)
    cell_h = T + 64
    rows = (len(cells) + cols - 1) // cols
    W = cols * cell_w + (cols + 1) * pad
    H = rows * (cell_h + pad) + pad + 70
    sheet = Image.new("RGB", (W, H), bg)
    d = ImageDraw.Draw(sheet)
    d.text((pad, 18), "Nail smithy textures: surfaces tiled 2x2 | reference crop. "
           "Decals, sprites and UI over mid grey.", fill=(235, 225, 215), font=font)
    for i, (e, parts) in enumerate(cells):
        cx = pad + (i % cols) * (cell_w + pad)
        cy = 70 + pad + (i // cols) * (cell_h + pad)
        label = f"{e['name']}  [{e['kind']}"
        if e["kind"] == "surface":
            label += f", {e['baseMaterial']}, {e['studsPerTile']} studs, {e['pattern']}"
        label += "]"
        d.text((cx, cy), label, fill=(240, 230, 220), font=small)
        d.text((cx, cy + 22), f"ref: {e['source']}", fill=(170, 160, 170), font=small)
        x = cx
        for p in parts:
            sheet.paste(p, (x, cy + 48))
            x += p.width + pad
    sheet.save(out_path, optimize=True)
    return out_path


# ============================================================================
# main
# ============================================================================

def build(entry, out_dir):
    path = out_dir / f"{entry['name']}.png"
    if entry["fn"] is None:  # written by another tool (see external)
        if not path.exists():
            raise SystemExit(f"{path} is missing: build it with its own tool")
        return path
    rng = rng_for(entry["name"])
    res = entry["fn"](rng)
    if isinstance(res, tuple):
        rgb, a = res
        save_png(path, rgb, a)
    else:
        save_png(path, res)
    return path


def manifest(out_dir):
    items = []
    for e in TEXTURES:
        items.append({
            "name": e["name"],
            "file": f"{e['name']}.png",
            "kind": e["kind"],
            "baseMaterial": e["baseMaterial"],
            "studsPerTile": e["studsPerTile"],
            "pattern": e["pattern"],
            "description": e["description"],
            "source": e["source"],
        })
    (out_dir / "textures.json").write_text(json.dumps(items, indent=2) + "\n")


def main(argv):
    out_dir = OUT_DIR
    names = []
    contact = sheet = scene = None
    only_contact = False
    i = 0
    while i < len(argv):
        a = argv[i]
        if a in ("--out", "--contact", "--sheet", "--scene"):
            v = argv[i + 1]
            if a == "--out":
                out_dir = Path(v)
            elif a == "--contact":
                contact = Path(v)
            elif a == "--sheet":
                sheet = v
            else:
                scene = v
            i += 2
            continue
        if a == "--contact-only":
            only_contact = True
            i += 1
            continue
        names.append(a)
        i += 1
    if only_contact:
        print(contact_sheet(contact, out_dir, sheet, scene))
        return
    todo = [e for e in TEXTURES if not names or e["name"] in names]
    unknown = set(names) - {e["name"] for e in TEXTURES}
    if unknown:
        raise SystemExit(f"unknown texture(s): {', '.join(sorted(unknown))}")
    for e in todo:
        p = build(e, out_dir)
        print(f"{e['name']:18s} {p.stat().st_size // 1024:5d} KB")
    if not names:
        manifest(out_dir)
    if contact:
        print("contact sheet:", contact_sheet(contact, out_dir, sheet, scene))


if __name__ == "__main__":
    main(sys.argv[1:])
