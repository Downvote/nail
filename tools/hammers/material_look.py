#!/usr/bin/env python3
"""A material's own look on its hammer: the slab's top face (colour,
roughness, metalness, a little relief) painted onto the head's body and
ends and the handle's shaft, under the light and shade the paint gave.

Apart from sheet_remesh.py so that changing it keeps the heads and layouts
that file caches (out/sheet_heads/).
"""

from __future__ import annotations

import numpy as np

import hammerkit as kit
import meshy_import as mi
from hammerkit import END, HANDLE, HEAD, SHAFT, SOCKET, region_of

# "for each part of the hammer (handle, socket, head), it should have most of
# it using the material's texture, along with details like in the hammer
# reference sheet": a material's hammer wears its slab's look on the head's
# body and the handle's shaft; the sheet's trims, bands, emblems and gems
# keep their paint (the socket's core wears it in the game, sockets.py)
SLABS = mi.ROOT / "assets" / "maps" / "slabs"
SLAB_TOP = (6, 6, 1012, 411)  # the slab texture's top face (x, y, w, h; tools/slabs/block.py)
SLAB_RHO = 129.6  # its texels per stud
ZOOM = 1.4  # a hammer stud shows this many studs of the slab (as a socket's core does, sockets.CORE_ZOOM)
LOOK = {HEAD: 1.0, SHAFT: 1.0, END: 0.6}  # how much of a region is the material's look
BUMP = 0.012  # studs of relief per unit of the look's fine light and dark
# a material painted calm, like the courtyard (tools/slabs/simplify.py): its
# hammer keeps only this share of the paint's light and shade, so the
# paint's own fine lines (a handle's wrap, the creases between a head's
# plates) do not stand out as a regular net over the calm stone
SHADE_SIMPLE = 0.75
# a near-black material (obsidian, voidwood): its hammer, wearing the slab's
# colour, would read as a black shape at the bench's size, so the look a
# hammer wears is lifted until its bright end (90th percentile of linear
# luminance, as tools/tone.py measures) is this, its hue kept. The slab
# keeps its own colour; the relief is taken before the lift.
DARK_FLOOR = 0.09


def _simple(mid: str) -> bool:
    import sys

    slabs = str(mi.ROOT / "tools" / "slabs")
    if slabs not in sys.path:
        sys.path.insert(0, slabs)
    import simplify

    return simplify.has(mid)


def swatch(mid: str, texel: float) -> dict | None:
    """The top face of material mid's slab (colour, roughness, metalness,
    its fine light and dark as relief), softened to the hammer's texel
    (studs) so it does not shimmer; None without a slab."""
    from PIL import Image
    from scipy import ndimage

    stem = "Slab" + mid[0].upper() + mid[1:]
    if not (SLABS / f"{stem}_Color.png").exists():
        return None
    x0, y0, w, h = SLAB_TOP
    box = (x0 + 3, y0 + 3, x0 + w - 3, y0 + h - 3)
    sigma = max(0.0, 0.5 * texel * ZOOM * SLAB_RHO - 0.5)
    out = {}
    for k, mode in (("Color", "RGB"), ("Roughness", "L"), ("Metalness", "L")):
        f = SLABS / f"{stem}_{k}.png"
        if not f.exists():
            continue
        a = np.asarray(Image.open(f).convert(mode).crop(box), float) / 255
        out[k] = ndimage.gaussian_filter(a, (sigma, sigma, 0)[: a.ndim]) if sigma > 0 else a
    lum = out["Color"] @ np.array([0.299, 0.587, 0.114])
    out["Bump"] = lum - ndimage.gaussian_filter(lum, 6.0)
    out["Color"] = _lift_dark(out["Color"])
    return out


def _lift_dark(rgb: np.ndarray) -> np.ndarray:
    """rgb (0..1, sRGB) scaled in linear light so its bright end is at least
    DARK_FLOOR; unchanged when it already is."""
    lin = np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)
    end = float(np.percentile(lin @ np.array([0.2126, 0.7152, 0.0722]), 90))
    if end >= DARK_FLOOR:
        return rgb
    lin = np.clip(lin * (DARK_FLOOR / max(end, 1e-4)), 0, 1)
    return np.where(lin <= 0.0031308, lin * 12.92, 1.055 * lin ** (1 / 2.4) - 0.055)


def _sample(a: np.ndarray, xy: np.ndarray) -> np.ndarray:
    """a (H, W[, C]) at xy (K, 2; slab studs), mirrored at its edges (no
    seam where it repeats), bilinear."""
    H, W = a.shape[:2]

    def fold(x, n):
        x = np.mod(x, 2 * (n - 1))
        return np.where(x > n - 1, 2 * (n - 1) - x, x)

    x, y = fold(xy[:, 0] * SLAB_RHO, W), fold(xy[:, 1] * SLAB_RHO, H)
    x0, y0 = np.minimum(np.floor(x).astype(int), W - 2), np.minimum(np.floor(y).astype(int), H - 2)
    fx, fy = x - x0, y - y0
    if a.ndim == 3:
        fx, fy = fx[:, None], fy[:, None]
    top = a[y0, x0] * (1 - fx) + a[y0, x0 + 1] * fx
    bot = a[y0 + 1, x0] * (1 - fx) + a[y0 + 1, x0 + 1] * fx
    return top * (1 - fy) + bot * fy


def _projected(a: np.ndarray, p: np.ndarray, n: np.ndarray, handle: np.ndarray) -> np.ndarray:
    """The look at each texel: on the head from three sides (blended by
    which way it faces; the slab's length along the head's), on the handle
    wrapped round its line (the slab's length along it), its ends from
    below."""
    q = p * ZOOM
    w = np.abs(n) ** 4
    w /= np.maximum(w.sum(1, keepdims=True), 1e-9)
    planes = [(w[:, 0], q[:, [1, 2]] + [0.7, 1.9]), (w[:, 1], q[:, [0, 2]] + [3.1, 1.2]),
              (w[:, 2], q[:, [0, 1]] + [5.3, 0.4])]
    if handle.any():
        r = np.hypot(p[:, 0], p[:, 1])
        round_ = np.column_stack([q[:, 2] + 1.6, r * ZOOM * np.abs(np.arctan2(p[:, 1], p[:, 0])) + 0.9])
        side = 1.0 - np.clip(np.abs(n[:, 2]), 0, 1) ** 2
        planes = [(np.where(handle, 0.0, pw), xy) for pw, xy in planes]
        planes.append((np.where(handle, side, 0.0), round_))
        planes.append((np.where(handle, 1.0 - side, 0.0), q[:, [0, 1]] + [2.2, 2.6]))
    out = 0.0
    for pw, xy in planes:
        v = _sample(a, xy)
        out = out + (pw[:, None] * v if v.ndim == 2 else pw * v)
    return out


def material_look(s, o, d: kit.Design, mid: str) -> None:
    """Paints material mid's slab look onto o (in place) on the head's body
    and ends and the handle's shaft: the slab's colour under the light and
    shade the paint gave (Meshy's included, edges, creases and seams), its
    roughness and metalness, its fine light and dark as a little relief."""
    reg = region_of(s.tag)
    k = np.zeros(len(reg))
    for r, amount in LOOK.items():
        if r in d.palette:
            k[(reg == r) & ((s.tag & SOCKET) == 0)] = amount
    sel = k > 0
    if not sel.any():
        return
    sw = swatch(mid, float(np.median(s.texel[sel])))
    if sw is None:
        return
    p, n, handle, k = s.p[sel], s.n[sel], (s.tag[sel] & HANDLE) > 0, k[sel]
    tex = _projected(sw["Color"], p, n, handle)
    luma = np.array([0.299, 0.587, 0.114])
    mids = np.zeros((len(reg), 3))
    for r in LOOK:
        if r in d.palette:
            mids[reg == r] = d.palette[r].rgb()[1]
    alb = o.albedo[sel]
    f = np.clip((alb @ luma) / np.maximum(mids[sel] @ luma, 0.04), 0.3, 1.7)
    if _simple(mid):
        f = 1 + SHADE_SIMPLE * (f - 1)
    o.albedo[sel] = alb * (1 - k[:, None]) + np.clip(tex * f[:, None], 0, 1) * k[:, None]
    if "Roughness" in sw:
        o.rough[sel] = o.rough[sel] * (1 - k) + _projected(sw["Roughness"], p, n, handle) * k
    if "Metalness" in sw:
        o.metal[sel] = o.metal[sel] * (1 - k) + _projected(sw["Metalness"], p, n, handle) * k
    o.height[sel] += BUMP * _projected(sw["Bump"], p, n, handle) * k
