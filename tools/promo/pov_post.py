#!/usr/bin/env python3
"""The finishing pass on pov_pro.py's path-traced thumbnail (request: "add
after effects, more post processing, filters, fog, and everything possible
to make it as polished as possible for the thumbnail").

In the render's own light (linear, before the grade):

  - haze in the courtyard, thickest on the ground and thinning with height:
    it dims what lies far off and adds the light it scatters, taken from
    pov_cycles.py's fog pass (the same haze path-traced with the scene's
    shadows): the sunlit air over the yard and the shade under the roofs,
    a warm glow round the forge and each lantern with the posts' shadows
    cut through it. The painted sky keeps nearly all its blue; the game's
    own Atmosphere is kept as well;
  - embers drifting up from the forge, as the lens sees them out of focus:
    soft discs, larger the further they are from the focus, hidden behind
    whatever stands in front of them;
  - the game's far blur and impact effects, then the trailer's bloom and
    tone curve (shoot.py), without rounding to 8 bits.

On the picture, after pov.py's turn:

  - clarity (local contrast in the mid tones) and a fine sharpening where
    the picture is in focus;
  - light on the blow and the hammer (a dodge), the edges darker (a
    vignette);
  - a grade: cool shadows, warm highlights, vibrance for the duller colours;
  - halation (a warm glow bleeding round the brightest highlights), a
    touch of chromatic aberration toward the corners and a fine grain.

No anamorphic streaks or star filters: the game's own impact star is the
only one.

    python3 -I tools/promo/pov_post.py OUT.png WORK FBAKE [small]

re-finishes WORK/pro/render.npz and WORK/pro/fog.npz (WORK/pro_small/ with
"small"), as pov_pro.py left them, without rendering again (about ten
seconds).
"""
from __future__ import annotations

import json
import math
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / "trailer"))
sys.path.insert(0, str(HERE))

import cv2  # noqa: E402
import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402

import stage as L  # noqa: E402  (first: it puts tools/slabs and friends on the path)
import court as C  # noqa: E402
import fx as FX  # noqa: E402
import pov as POV  # noqa: E402
import shoot as SH  # noqa: E402

LUMA = np.array([0.2126, 0.7152, 0.0722], np.float32)

# exposure on the render before the grade: light bouncing off the warm
# wood and stone (which the game's flat ambient leaves out) lifts the
# picture, so it comes down a little to sit where the game's frame does
EXPOSURE = 0.9

# ---- haze (linear)
# the fog pass: the haze's density per stud on the ground and the height
# over which it thins by e (pov_pro.py renders the pass with these), its
# share of the canvas, and how many samples
FOG_DENSITY, FOG_HEIGHT = 0.02, 10.0
FOG_PERCENT, FOG_SAMPLES, FOG_SAMPLES_SMALL = 50, 192, 64
# how thick the haze is in the picture, as a share of the rendered one
# (thin haze scatters in proportion to its density)
HAZE = 0.4
# each light's share of the scattered light
HAZE_LIGHT = {"sun": 0.7, "key": 0.8, "forge": 2.2, "lantern": 1.8}
# the sky's light scattered by the haze where the sun's is not (linear)
HAZE_AMBIENT = np.array([0.15, 0.16, 0.19], np.float32)
# the painted sky hangs far off: it takes only this share of the haze
SKY_HAZE = 0.06

# ---- embers (linear)
EMBERS = 26
EMBER_COLOUR = np.array([1.0, 0.36, 0.08], np.float32)
EMBER_PEAK = 2.6  # brightest at the smallest disc; larger discs are dimmer
EMBER_MIN_R = 2.4  # px on a 1080-line frame

# ---- the picture (display, 0..1)
CLARITY, CLARITY_RADIUS = 0.35, 14.0  # px on a 1080-line frame
SHARPEN, SHARPEN_RADIUS = 0.45, 1.0
DODGE, DODGE_RADIUS = 0.10, 0.28  # radius as a share of the picture's height
SHADOW_TINT = np.array([0.95, 0.99, 1.06], np.float32)
HIGHLIGHT_TINT = np.array([1.02, 1.0, 0.975], np.float32)
VIBRANCE = 0.22
HALATION = 0.07
HALATION_COLOUR = np.array([1.0, 0.45, 0.2], np.float32)
ABERRATION = 0.0009  # red and blue scaled apart by this about the middle
VIGNETTE, GRAIN = 0.2, 0.012


def smoothstep(a: float, b: float, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


# ------------------------------------------------------------------ haze
def optical_depth(pos: np.ndarray, density: float, height: float) -> np.ndarray:
    """How much haze each ray from the eye crosses to pos: the density
    falls off as exp(-y / height) over the ground (y 0)."""
    rel = pos - L.EYE
    dist = np.linalg.norm(rel, axis=-1)
    ye = max(float(L.EYE[1]), 0.0)
    yp = np.maximum(pos[..., 1], 0.0)
    dy = yp - ye
    ea, eb = math.exp(-ye / height), np.exp(-yp / height)
    flat = np.abs(dy) < 1e-3
    mean = np.where(flat, ea, height * (ea - eb) / np.where(flat, 1.0, dy))
    return (density * dist * mean).astype(np.float32)


def upsample(low: np.ndarray, logz: np.ndarray, sigma: float = 0.08) -> np.ndarray:
    """The fog pass (a fraction of the canvas) back to the canvas, each
    pixel from the low-resolution neighbours at its own depth, so the haze
    behind the hammer does not halo its edges (joint bilateral)."""
    H, W = logz.shape
    h, w = low.shape[:2]
    zl = cv2.resize(logz, (w, h), interpolation=cv2.INTER_AREA)
    v = (np.arange(H, dtype=np.float32) + 0.5) * h / H - 0.5
    u = (np.arange(W, dtype=np.float32) + 0.5) * w / W - 0.5
    y0, x0 = np.floor(v).astype(int), np.floor(u).astype(int)
    fy, fx = (v - y0)[:, None], (u - x0)[None, :]
    num = np.zeros((H, W, low.shape[2]), np.float32)
    den = np.zeros((H, W), np.float32)
    for dy, dx in ((0, 0), (0, 1), (1, 0), (1, 1)):
        yy = np.clip(y0 + dy, 0, h - 1)[:, None]
        xx = np.clip(x0 + dx, 0, w - 1)[None, :]
        wb = (fy if dy else 1 - fy) * (fx if dx else 1 - fx)
        wd = np.exp(-((logz - zl[yy, xx]) ** 2) / (2 * sigma * sigma))
        wt = (wb * wd + 1e-6 * wb).astype(np.float32)
        num += low[yy, xx] * wt[..., None]
        den += wt
    return num / den[..., None]


def haze(img: np.ndarray, pos: np.ndarray, fog) -> np.ndarray:
    H, W = img.shape[:2]
    hit = np.isfinite(pos).all(-1)
    # a ray that meets nothing: as if it met the sky 120 studs off
    dirs = FX.pixel_dirs(W, H)
    dirs /= np.linalg.norm(dirs, axis=-1, keepdims=True)
    far = (L.EYE + dirs * 120.0).astype(np.float32)
    pos = np.where(hit[..., None], pos, far)
    sky = ~hit | (np.abs(pos[..., 2] - C.SHEET_Z) < 0.5)
    share = np.where(sky, SKY_HAZE, 1.0).astype(np.float32)
    # the game's Atmosphere (futurelook.cjs), as the courtyard shows it:
    # the painted sky clear
    dist = np.linalg.norm(pos - L.EYE, axis=-1)
    game = np.where(sky, 0.0, 1 - np.exp(-dist * C.F.FOG_DENSITY))[..., None].astype(np.float32)
    img = img * (1 - game) + C.F.FOG_COLOUR.astype(np.float32) * game
    # the courtyard's haze, as thick as HAZE of the rendered one
    tau = optical_depth(pos, float(fog["density"]), float(fog["height"])) * HAZE * share
    t = np.exp(-tau)[..., None]
    f = L.basis(L.EYE, L.LOOK)[0]
    dz = np.maximum((pos - L.EYE) @ f, 0.05).astype(np.float32)
    lit = sum(HAZE_LIGHT[g] * fog[g] for g in HAZE_LIGHT).astype(np.float32)
    scatter = upsample(lit, np.log(dz)) * (HAZE * share)[..., None]
    return img * t + HAZE_AMBIENT * (1 - t) + scatter


# ------------------------------------------------------------------ embers
def embers(img: np.ndarray, dz: np.ndarray, forge: np.ndarray, seed: int = 11) -> None:
    """Sparks risen from the forge's mouth, drawn as the lens blurs them:
    a disc as wide as the far blur at their depth, its rim a little
    brighter, cut where something nearer stands in front."""
    H, W = dz.shape
    cam = FX.Cam(W, H)
    rng = np.random.default_rng(seed)
    k = H / 1080
    near, ramp = C.FOCUS + C.IN_FOCUS, C.FAR_RAMP
    for _ in range(EMBERS):
        rise = rng.random() ** 0.8
        p = forge + np.array([rng.normal(1.2, 1.0) + 1.2 * rise, 0.4 + 5.0 * rise, rng.normal(0.8, 1.2)])
        x, y, z = cam.proj(p)
        if z < 1 or not (-20 < x < W + 20 and -20 < y < H + 20):
            continue
        r = max(EMBER_MIN_R * k, C.FAR_INTENSITY * C.smooth(near, near + ramp, z) * C.BLUR_MAX * k)
        r *= rng.uniform(0.8, 1.15)
        peak = EMBER_PEAK * rng.uniform(0.35, 1.0) * (EMBER_MIN_R * k / r) ** 1.2 * (1 - 0.5 * rise)
        x0, x1 = int(max(0, math.floor(x - r - 2))), int(min(W, math.ceil(x + r + 3)))
        y0, y1 = int(max(0, math.floor(y - r - 2))), int(min(H, math.ceil(y + r + 3)))
        if x0 >= x1 or y0 >= y1:
            continue
        yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
        d = np.hypot(xx - x, yy - y)
        disc = smoothstep(r + 0.8, r - 0.8, d) * (0.8 + 0.2 * np.clip(d / r, 0, 1) ** 4)
        # hidden behind nearer things, the cut as soft as the blur
        front = (dz[y0:y1, x0:x1] > z - 0.4).astype(np.float32)
        vis = cv2.GaussianBlur(front, (0, 0), max(r / 3, 0.6))
        col = EMBER_COLOUR * np.array([1.0, rng.uniform(0.8, 1.25), rng.uniform(0.7, 1.4)], np.float32)
        img[y0:y1, x0:x1] += (peak * disc * vis)[..., None] * col


# ------------------------------------------------------------------ picture
def finish_picture(pic: np.ndarray, focus: np.ndarray, light: np.ndarray, seed: int = 5) -> np.ndarray:
    """The display-side pass on the turned picture (0..1 sRGB)."""
    h, w = pic.shape[:2]
    k = h / 1080
    lum = pic @ LUMA
    # clarity in the mid tones, more where in focus; a fine sharpening there
    base = cv2.GaussianBlur(lum, (0, 0), CLARITY_RADIUS * k)
    mid = 4 * lum * (1 - lum)
    pic = pic + (CLARITY * mid * (0.35 + 0.65 * focus) * (lum - base))[..., None]
    soft = cv2.GaussianBlur(pic, (0, 0), SHARPEN_RADIUS * k)
    pic = pic + SHARPEN * focus[..., None] * (pic - soft)
    # light on the blow, the edges darker
    pic = pic * (1 + DODGE * light)[..., None]
    # cool shadows, warm highlights
    lum = np.clip(pic @ LUMA, 0, 1)
    sh = (1 - smoothstep(0.0, 0.55, lum))[..., None]
    hi = smoothstep(0.45, 1.0, lum)[..., None]
    pic = pic * (1 + sh * (SHADOW_TINT - 1) + hi * (HIGHLIGHT_TINT - 1))
    # vibrance: the duller colours brought up more than the vivid ones
    mx, mn = pic.max(-1), pic.min(-1)
    sat = np.clip((mx - mn) / np.maximum(mx, 1e-4), 0, 1)
    lum = (pic @ LUMA)[..., None]
    pic = lum + (pic - lum) * (1 + VIBRANCE * (1 - sat))[..., None]
    # halation round the brightest highlights
    glow = np.maximum(pic @ LUMA - 0.86, 0) / 0.14
    glow = 0.6 * cv2.GaussianBlur(glow, (0, 0), 4 * k) + 0.4 * cv2.GaussianBlur(glow, (0, 0), 14 * k)
    pic = pic + HALATION * glow[..., None] * HALATION_COLOUR
    # chromatic aberration toward the corners
    for c, s in ((0, 1 + ABERRATION), (2, 1 - ABERRATION)):
        M = cv2.getRotationMatrix2D((w / 2, h / 2), 0, s)
        pic[..., c] = cv2.warpAffine(np.ascontiguousarray(pic[..., c]), M, (w, h), flags=cv2.INTER_CUBIC,
                                     borderMode=cv2.BORDER_REFLECT)
    # a vignette and a fine grain (softened a touch, heavier in the darks)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    rr = np.hypot((xx - w / 2) / (w / 2), (yy - h / 2) / (h / 2)) / math.sqrt(2)
    pic = pic * (1 - VIGNETTE * rr[..., None] ** 2.2)
    noise = cv2.GaussianBlur(np.random.default_rng(seed).normal(0, 1, (h, w)).astype(np.float32), (0, 0), 0.55)
    noise /= noise.std()
    lum = np.clip(pic @ LUMA, 0, 1)
    pic = pic + (GRAIN * noise * (0.35 + 0.65 * (1 - lum)))[..., None]
    return np.clip(pic, 0, 1)


# ------------------------------------------------------------------ all
def finish(render: Path, fog_npz: Path, bundle: Path, size: tuple[int, int], out: Path) -> None:
    """The render, its fog pass and its scene (pov_pro.py's) to the
    finished picture at size, as OUT."""
    got = np.load(render)
    img = got["beauty"].astype(np.float32) * EXPOSURE
    pos = got["position"].astype(np.float32)
    H, W = img.shape[:2]
    assert (W, H) == (L.W, L.H), "the render is for another canvas"
    fog = np.load(fog_npz)
    scene = json.loads((bundle / "scene.json").read_text())
    f = L.basis(L.EYE, L.LOOK)[0]
    dz = ((pos - L.EYE) @ f).astype(np.float32)
    dz = np.where(np.isfinite(dz) & (dz > 0.01), dz, 1000.0).astype(np.float32)
    img = haze(img, pos, fog)
    # the game's depth of field past the sharp band (court.py's far blur)
    img = C.far_blur([img.astype(np.float32)], dz)[0]
    forge = next(np.asarray(lt["pos"]) for lt in scene["lights"] if lt.get("group") == "forge")
    embers(img, dz, forge)
    POV.effects().draw(FX.Cam(W, H), img, dz, FX.pixel_dirs(W, H), POV.T_FX)
    # the trailer's bloom and tone (shoot.post), kept in floats
    pic = SH.grade(L.srgb(SH.shoulder(np.maximum(SH.bloom(img), 0)))).astype(np.float32)
    # where the picture is sharp, and the light on the blow, on the canvas
    focus_d = float(scene["camera"]["focus"])
    focus = np.exp(-(((dz - focus_d) / 3.5) ** 2)).astype(np.float32)
    focus = cv2.GaussianBlur(focus, (0, 0), 3 * H / 1080)
    cx, cy, _ = FX.Cam(W, H).proj(L.NAIL + np.array([0.0, 1.2, 0.0]))
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    rad = DODGE_RADIUS * size[1] * W / size[0]
    light = np.exp(-((xx - cx) ** 2 + (yy - cy) ** 2) / (2 * rad * rad)).astype(np.float32)
    pic = POV.turn_and_crop(pic, size)
    masks = np.clip(POV.turn_and_crop(np.dstack([focus, light]), size), 0, 1)
    pic = finish_picture(pic, masks[..., 0].copy(), masks[..., 1].copy())
    out.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray((pic * 255).round().astype(np.uint8)).save(out)
    print("wrote", out)


def main(out: Path, work: Path, fbake: Path, small: bool) -> None:
    _, _, size, _ = POV.setup(work, fbake, small)
    d = work / ("pro_small" if small else "pro")
    finish(d / "render.npz", d / "fog.npz", d / "bundle", size, out)


if __name__ == "__main__":
    a = sys.argv[1:]
    main(Path(a[0]), Path(a[1]), Path(a[2]), len(a) > 3 and a[3] == "small")
