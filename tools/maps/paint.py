"""Turning a painted material into the maps a SurfaceAppearance takes.

A recipe (materials.py) paints, at every texel of a baked Surface:
    albedo  (K, 3)  base colour, sRGB 0..1, with no light or shadow in it
    height  (K,)    studs above the face (bumps, grooves, worn edges)
    rough   (K,)    roughness 0..1
    metal   (K,)    metalness 0..1
    emit    (K,)    glow 0..1 (optional), shown in `tint` at `strength`

finish() lays these out as images and derives:
    Normal     tangent space, OpenGL style (green up the texture's v), from
               the height's slope along each texel's T and B
    Color      the albedo, darkened a little in hollows (cavity occlusion)
    Roughness  hollows a little rougher
    Metalness, Emissive  as painted

Weathering helpers live here too: worn, rounded edges, chips, dents and
grime, all placed by the distance to the mesh's real edges, so they follow
the UV layout instead of the texture's rectangle.
"""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

from uvbake import Surface
from noise import Noise, hash01, smoothstep


@dataclass
class Out:
    albedo: np.ndarray
    height: np.ndarray
    rough: np.ndarray
    metal: np.ndarray
    emit: np.ndarray | None = None
    tint: tuple[float, float, float] = (1.0, 1.0, 1.0)
    strength: float = 0.0


# ---------------------------------------------------------------- colour


def hexc(h: str) -> np.ndarray:
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)])


def ramp(t, stops) -> np.ndarray:
    """Colours along t from stops [(pos, '#hex'), ...]."""
    t = np.clip(np.asarray(t, float), 0, 1)
    pos = np.array([s[0] for s in stops], float)
    cols = np.array([hexc(s[1]) for s in stops])
    return np.column_stack([np.interp(t, pos, cols[:, k]) for k in range(3)])


def mix(a, b, t) -> np.ndarray:
    a = np.asarray(a, float)
    b = np.asarray(b, float)
    t = np.asarray(t, float)
    if t.ndim == 1:
        t = t[:, None]
    return a + (b - a) * t


def lum(c: np.ndarray) -> np.ndarray:
    return c @ np.array([0.299, 0.587, 0.114])


def saturate(c: np.ndarray, k) -> np.ndarray:
    """Saturation scaled by k (0 = grey)."""
    k = np.asarray(k, float)
    if k.ndim == 1:
        k = k[:, None]
    g = lum(c)[:, None]
    return np.clip(g + (c - g) * k, 0, 1)


def planar(s: Surface) -> np.ndarray:
    """(K, 2) coordinates in the plane each texel mostly faces: (x, z) on
    top and bottom, (x, y) on the long sides, (z, y) on the ends."""
    ax = np.argmax(np.abs(s.n), 1)
    x, y, z = s.p.T
    a = np.where(ax == 0, z, x)
    b = np.where(ax == 1, z, y)
    return np.column_stack([a, b])


def facing(s: Surface, axis: int, sign: int = 0) -> np.ndarray:
    """0..1: how squarely texels face along an axis (either way if sign 0)."""
    c = s.n[:, axis] * (sign if sign else 1)
    if not sign:
        c = np.abs(c)
    return smoothstep(0.6, 0.9, c)


# ---------------------------------------------------------------- weathering


def wear(s: Surface, N: Noise, width: float, breakup: float = 0.6, scale: float = 14.0) -> np.ndarray:
    """0..1, 1 right on a convex edge, fading over about `width` studs,
    its border broken up by noise."""
    jitter = N.fbm(s.p * scale, 3) * breakup * width
    return 1 - smoothstep(0.0, width, s.edge + jitter)


def rubbed(rgb: np.ndarray, k) -> np.ndarray:
    """A colour (..., 3, sRGB 0..1) as worn: lighter by `k` (0..1, of the
    way to full lightness) in its own colour, its CIELAB lightness raised
    and its hue and chroma kept (request: "The weathering is always white,
    could it match the color of the material more?": mixed toward white,
    every worn edge went the same pale grey-white)."""
    import cv2

    shape = rgb.shape
    lab = cv2.cvtColor(np.clip(rgb, 0, 1).reshape(-1, 1, 3).astype(np.float32), cv2.COLOR_RGB2LAB)
    k = np.broadcast_to(np.asarray(k, np.float32), shape[:-1]).reshape(-1, 1)
    lab[..., 0] += k * (100 - lab[..., 0])
    return np.clip(cv2.cvtColor(lab, cv2.COLOR_LAB2RGB), 0, 1).reshape(shape).astype(rgb.dtype)


def rounded(s: Surface, radius: float, depth: float) -> np.ndarray:
    """Height that rounds every convex edge over `radius` studs."""
    t = np.clip(1 - s.edge / radius, 0, 1)
    return -depth * t * t


def chips(s: Surface, N: Noise, size: float, reach: float, share: float = 0.08) -> np.ndarray:
    """0..1: bits broken off the edges, shaped by Worley cells `size`
    across, reaching up to `reach` studs in."""
    d1, d2, ids, _ = N.cells(s.p, size)
    r = hash01(ids, N.seed + 5)
    deep = np.where(hash01(ids, N.seed + 6) < share, reach * (0.35 + 0.65 * r * r), 0.0)
    soft = 0.15 * size
    m = 1 - smoothstep(deep - soft, deep, s.edge)
    return np.where(deep > 0, m, 0.0)


def dents(s: Surface, N: Noise, size: float, share: float, radius: float = 0.45):
    """Small dents over the faces: (mask, depth profile 0..1)."""
    m, _ = N.specks(s.p, size, share, radius)
    return m


def grime(s: Surface, N: Noise, low: float = 0.35) -> np.ndarray:
    """0..1 dirt: blotches, gathered toward the underside of the sides."""
    blot = smoothstep(0.2, 0.9, N.fbm(s.p * 1.6, 4))
    y = s.p[:, 1]
    top = facing(s, 1, 1)
    under = smoothstep(0.0, -0.2, y) * (1 - top)
    return np.clip(blot * (0.12 + 0.3 * (1 - top)) + under * low, 0, 1)


def fresh(s: Surface) -> np.ndarray:
    """1 on a fresh break."""
    return (s.tag & 1).astype(float)


# ---------------------------------------------------------------- maps


def _fill(img: np.ndarray, have: np.ndarray) -> np.ndarray:
    """Every texel outside `have` takes its nearest texel inside."""
    _, (iy, ix) = ndimage.distance_transform_edt(~have, return_indices=True)
    return img[iy, ix]


ROUND_GLOW = 0.35  # a patch is thin if its widest circle's radius is under this share of its half length
ROUND_FILL = 0.3  # ...and it covers less than this share of its length squared (a wash covers more)
ROUND_MIN = 8  # pixels: patches shorter than this are dots, kept
ROUND_CORE = 4  # pixels: a thin patch keeps only what a disc this wide (or half its widest) fits in
ROUND_ON = 0.2  # glow at least this bright is judged first, patch by patch
ROUND_FAINT = 0.03  # then fainter glow down to this: only its faint part of a thin patch goes
ROUND_JOIN = 2  # pixels: glow this close is one patch (a crack broken into dashes is still a crack)
ROUND_DOT = 0.5  # a bit shorter than ROUND_MIN keeps its glow only if this round (widest over half its length)
ROUND_SPECK = 0.3  # ...and fills this share of its length squared (a dot, not a dash)
ROUND_WASH = 16  # pixels: a wash is at least this wide somewhere (a pool, not a web of cracks)


def _ellipse(r: float, ax: float, ay: float) -> np.ndarray:
    """A disc r across in true distance, on pixels ax by ay wide."""
    rx, ry = max(1, int(np.ceil(r / ax))), max(1, int(np.ceil(r / ay)))
    y, x = np.mgrid[-ry : ry + 1, -rx : rx + 1]
    return (x * ax) ** 2 + (y * ay) ** 2 <= r * r


def _measure(mine: np.ndarray, ax: float, ay: float) -> tuple[float, float, float]:
    """A patch's widest inscribed radius, length and area, in true distance
    (pixels of its finer axis)."""
    ys, xs = np.nonzero(mine)
    pts = np.column_stack([xs * ax, ys * ay]).astype(float)
    pts -= pts.mean(0)
    if len(pts) < 3:
        return 1.0, 1.0, 1.0
    axis = np.linalg.svd(pts, full_matrices=False)[2][0]
    length = float(np.ptp(pts @ axis)) + max(ax, ay)
    widest = float(ndimage.distance_transform_edt(np.pad(mine, 1), sampling=(ay, ax)).max())
    return widest, length, len(xs) * ax * ay


def _thin(widest: float, length: float, area: float, washes: bool) -> bool:
    if length < ROUND_MIN or widest / (length / 2) >= ROUND_GLOW:
        return False
    return not (washes and area / length**2 >= ROUND_FILL)


def _wash(widest: float, length: float, area: float) -> bool:
    """A broad pool of glow, kept whole: wide somewhere and filling its span."""
    return widest >= ROUND_WASH and area / length**2 >= ROUND_FILL


def _specks(mine: np.ndarray, ax: float, ay: float) -> np.ndarray:
    """The bits of a patch that are small round specks (a starfield's)."""
    out = np.zeros(mine.shape, bool)
    bits, _ = ndimage.label(mine)
    for j, bsl in enumerate(ndimage.find_objects(bits), start=1):
        piece = bits[bsl] == j
        w, length, area = _measure(piece, ax, ay)
        if length < ROUND_MIN and w / (length / 2) >= ROUND_DOT and area / length**2 >= ROUND_SPECK:
            out[bsl] |= piece
    return out


def _round_pass(
    emit: np.ndarray,
    colour: np.ndarray | None,
    su: np.ndarray | None,
    sv: np.ndarray | None,
    floor: float,
    only: np.ndarray | None = None,
) -> tuple[np.ndarray, np.ndarray | None]:
    """One pass of round_glow over the glow brighter than `floor`; where
    `only` is given, just those pixels can go."""
    on = emit > floor
    if not on.any():
        return emit, colour
    # glow a hair apart is judged together: a crack broken into dashes
    lab, n = ndimage.label(ndimage.binary_dilation(on, iterations=ROUND_JOIN))
    gone = np.zeros(on.shape, bool)
    for k, sl in enumerate(ndimage.find_objects(lab), start=1):
        mine = (lab[sl] == k) & on[sl]
        ax = ay = 1.0
        if su is not None and sv is not None:
            u = float(np.median(su[sl][mine]))
            v = float(np.median(sv[sl][mine]))
            m = max(min(u, v), 1e-9)
            ax, ay = u / m, v / m
        widest, length, area = _measure(mine, ax, ay)
        if length < ROUND_MIN:
            continue  # a dot
        # The round cores a disc fits inside. A broad pool of glow (a wash)
        # loses only what is narrower than ROUND_CORE across (its tendrils);
        # anything else keeps only cores half its own widest across: a star
        # loses its rays, a constellation its lines, a crack everything.
        if _wash(widest, length, area):
            r = min(ROUND_CORE, widest)
        else:
            r = min(max(ROUND_CORE, widest * 0.5), widest)
        # at least a pixel each way, or on stretched pixels the disc is a
        # line and lines along it slip through
        r = max(r, ax, ay)
        disc = _ellipse(r, ax, ay)
        py, px = disc.shape[0] // 2 + 1, disc.shape[1] // 2 + 1
        box = np.pad(mine, ((py, py), (px, px)))
        core = ndimage.binary_opening(box, structure=disc)[py:-py, px:-px]
        # what is left must be round itself, or a broad pool: a thick ring or
        # outline goes too
        bits, nb = ndimage.label(core)
        for j, bsl in enumerate(ndimage.find_objects(bits), start=1):
            piece = bits[bsl] == j
            w, length2, a = _measure(piece, ax, ay)
            if _thin(w, length2, a, washes=False) and not _wash(w, length2, a):
                core[bsl] &= ~piece
        # a cluster of round specks (a starfield) keeps them; a web of
        # dashes (a crack) keeps none of its bits
        specks = _specks(mine, ax, ay)
        if specks.sum() * 2 >= mine.sum():
            core |= specks
        cut = mine & ~core
        if only is not None:
            cut &= only[sl]
        gone[sl] |= cut
    if not gone.any():
        return emit, colour
    # the soft rim round what goes, goes with it
    soft = ndimage.gaussian_filter(ndimage.binary_dilation(gone, iterations=2).astype(float), 1.0)
    keep = 1 - np.clip(soft * 1.5, 0, 1) * (1 - on * ~gone)
    out = emit * keep
    if colour is not None:
        colour = colour * (1 - 0.35 * (emit * (1 - keep)))[..., None]
    return out, colour


def round_glow(
    emit: np.ndarray, colour: np.ndarray | None = None, su: np.ndarray | None = None, sv: np.ndarray | None = None
) -> tuple[np.ndarray, np.ndarray | None]:
    """Glow only in round spots. Each patch of the emissive mask is measured
    in true surface distance (su, sv: the size of a pixel across and down,
    where a chart is stretched): a round spot, a pool or a broad wash keeps
    its glow; a long or thin one (a crack, vein, streak, trail, ray, rune or
    ring) keeps only the round cores a disc fits inside (a planet but not
    its ring, a comet's head but not its tail; nothing of a crack). What
    stops glowing is darkened a little, so it reads as a vein rather than a
    lit crack. Bright glow is judged first; then faint glow (a dim crack
    network, the faint lines between stars) is judged the same way, only
    its faint part going, so the bright spots it joins keep theirs."""
    emit, colour = _round_pass(emit, colour, su, sv, ROUND_ON)
    return _round_pass(emit, colour, su, sv, ROUND_FAINT, only=emit <= ROUND_ON)


def finish(s: Surface, o: Out, cavity: float = 1.0) -> dict[str, np.ndarray]:
    """The maps as float images: Color (S,S,3), Normal (S,S,3) encoded
    0..1, Roughness, Metalness, Emissive (S,S)."""
    S = s.size
    H = s.image(o.height)
    H = _fill(H, s.near)
    gy, gx = np.gradient(H)
    tl = _fill(s.image(np.linalg.norm(s.t, axis=1) / S, 1.0), s.near)
    bl = _fill(s.image(np.linalg.norm(s.b, axis=1) / S, 1.0), s.near)
    dT = gx / np.maximum(tl, 1e-6)
    dB = -gy / np.maximum(bl, 1e-6)
    n = np.stack([-dT, -dB, np.ones_like(H)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)

    # hollows: lower than their surroundings
    cav = ndimage.gaussian_filter(H, 2.5) - H
    occl = 1 - np.clip(cav / 0.006, 0, 1) * 0.35 * cavity
    alb = _fill(s.image(o.albedo), s.near) * occl[..., None]
    rough = _fill(s.image(o.rough), s.near) + np.clip(cav / 0.006, 0, 1) * 0.08 * cavity
    metal = _fill(s.image(o.metal), s.near)
    maps = {
        "Color": np.clip(alb, 0, 1),
        "Normal": n * 0.5 + 0.5,
        "Roughness": np.clip(rough, 0.02, 1),
        "Metalness": np.clip(metal, 0, 1),
    }
    if o.emit is not None:
        emit = np.clip(_fill(s.image(o.emit), s.near), 0, 1)
        maps["Emissive"], maps["Color"] = round_glow(emit, maps["Color"], tl, bl)
    return maps


def save(maps: dict[str, np.ndarray], folder: Path, stem: str) -> dict[str, Path]:
    folder.mkdir(parents=True, exist_ok=True)
    out = {}
    for kind, img in maps.items():
        a = np.round(np.clip(img, 0, 1) * 255).astype(np.uint8)
        im = Image.fromarray(a, "RGB" if a.ndim == 3 else "L")
        path = folder / f"{stem}_{kind}.png"
        im.save(path, optimize=True)
        out[kind] = path
    return out


def lit(maps: dict[str, np.ndarray], light=(-0.45, 0.55, 0.7), tint=(1, 1, 1), strength=0.0) -> np.ndarray:
    """A quick look at the maps under one light (for checking, not the
    game's lighting): Lambert plus a rough-aware highlight, metals tinted
    by their colour."""
    n = maps["Normal"] * 2 - 1
    L = np.asarray(light, float)
    L /= np.linalg.norm(L)
    V = np.array([0.0, 0.0, 1.0])
    Hh = (L + V) / np.linalg.norm(L + V)
    ndl = np.clip(n @ L, 0, 1)
    ndh = np.clip(n @ Hh, 0, 1)
    r = maps["Roughness"]
    m = maps["Metalness"][..., None]
    a = np.maximum(r * r, 0.02)
    k = 2 / (a * a) - 2
    # normalised Blinn-Phong, so rough metal spreads its highlight instead
    # of glowing
    spec = ((k + 8) / (8 * np.pi) * ndh**k * ndl)[..., None]
    c = maps["Color"]
    diffuse = c * (0.35 + 0.85 * ndl[..., None]) * (1 - 0.85 * m)
    f0 = 0.04 * (1 - m) + c * m
    # metals: what they mirror, roughly (a bright sky over a dim floor)
    env = (0.55 + 0.35 * np.clip(n[..., 1:2] * 0.5 + 0.5, 0, 1)) * (1 - 0.3 * r[..., None])
    out = diffuse + spec * f0 * 1.6 + c * m * env
    if "Emissive" in maps:
        out = out + maps["Emissive"][..., None] * np.asarray(tint) * strength * 0.5
    return np.clip(out, 0, 1)
