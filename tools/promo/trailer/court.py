#!/usr/bin/env python3
"""The courtyard behind the trailer's bench frames, as the highest graphics
draw it: Technology Future with the place's own light (default.project.json
Lighting), the sun where Studio measured it (tools/courtyard/future.py SUN),
from the bench camera (stage.py), at twice the video's size.

tools/courtyard/futurelook.cjs draws the courtyard twice, with the sun and
without it, so the frames can put the bench's own sun shadows on the paving
(their difference is the sun's share of every pixel). The sky is the
painted backdrop the game hangs behind the bench (Stations.backdrop: the
Backdrop image on an upright sheet 184 x 69 studs, its foot 6 under the
ground, 78 behind the bench, unlit). Depth of field (DepthOfFieldEffect:
focus 13, in focus 3 either side, far intensity 0.6) blurs what lies past
16 studs, here once for the still courtyard.

Writes OUT.npz: "shade" (no sun) and "sun" (the sun's share), linear
radiance after the far blur, "alb" (linear albedo), "depth" (studs along
the view; the sheet's where the sky shows) and "tris" (the courtyard's
triangles, for the sun's shadows on the bench).

    python3 -I court.py FBAKE OUT.npz

FBAKE is tools/courtyard/future.py's work folder: its cached sky
visibility is reused, and the courtyard's rows are cached there as
plain_rows.npy (as tools/promo/backdrop.py does). An estimate of the look,
not Roblox's renderer.
"""
from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(ROOT / "tools/courtyard"))

import cv2  # noqa: E402
import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402

import bake  # noqa: E402
import build  # noqa: E402
import future as F  # noqa: E402
import stage as L  # noqa: E402
import skin  # noqa: E402

SS = 2
PAINTING = ROOT / "assets/textures/Backdrop.png"
SHEET_Z, SHEET_FOOT, SHEET_W, SHEET_H = -78.0, -6.0, 184.0, 69.0
# DepthOfFieldEffect as the place sets it; the blur's size and ramp are
# estimates (Roblox publishes neither)
FOCUS, IN_FOCUS, FAR_INTENSITY = 13.0, 3.0, 0.6
FAR_RAMP = 12.0  # studs past the sharp band to the full far blur
BLUR_MAX = 14.0  # px radius at FarIntensity 1 on a 1080-line frame


def smooth(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def far_blur(imgs, z):
    """The same far blur over each image: only what lies past the sharp
    band blurs, among itself, each pixel between blur levels by its depth."""
    H = z.shape[0]
    far = (z > FOCUS + IN_FOCUS).astype(np.float32)
    r = FAR_INTENSITY * smooth(FOCUS + IN_FOCUS, FOCUS + IN_FOCUS + FAR_RAMP, z) * BLUR_MAX * H / 1080
    levels = [lv * H / 1080 for lv in (0.0, 2.0, 4.0, 7.0, 10.0, 14.0)]
    out = []
    for img in imgs:
        stack = [img]
        for lv in levels[1:]:
            sig = lv / 2.0
            num = cv2.GaussianBlur(img * far[..., None], (0, 0), sig)
            den = cv2.GaussianBlur(far, (0, 0), sig)[..., None]
            stack.append(np.where(den > 1e-3, num / np.maximum(den, 1e-3), img))
        res = img.copy()
        for k in range(len(levels) - 1):
            lo, hi = levels[k], levels[k + 1]
            sel = (far > 0) & (r >= lo) & (r <= hi)
            t = ((r - lo) / (hi - lo))[sel][:, None]
            res[sel] = stack[k][sel] * (1 - t) + stack[k + 1][sel] * t
        out.append(res)
    return out


def plain_rows(work: Path, geo) -> np.ndarray:
    rows_file = work / "plain_rows.npy"
    if rows_file.exists():
        return np.load(rows_file)
    scene = build.courtyard()
    vis = bake.visibility(geo, work)
    seen = F.sun_seen(geo, work, F.SUN, geo.sample_p, geo.sample_n)
    parts = F.light(geo, vis)
    first = F.first_mesh(scene, geo, parts["rest"], seen)
    outdoor = np.where(first.glow[:, None], 0.0, parts["outdoor"][np.clip(geo.corner, 0, None)])
    rows = F.rows(first, geo, first.v[..., F.SHADE].astype(np.float32), first.v[..., F.REST], outdoor)
    np.save(rows_file, rows)
    return rows


def draw(rows: np.ndarray, tmp: Path, W: int, H: int) -> dict[str, np.ndarray]:
    """futurelook.cjs with and without the sun: linear radiance of each and
    the albedo."""
    tmp.mkdir(parents=True, exist_ok=True)
    rows.tofile(tmp / "look.bin")
    out = {}
    sun_e = (F.BRIGHTNESS * F.SUN_PER_BRIGHTNESS * F.SUN_COLOUR).tolist()
    for name, e in (("sun", sun_e), ("shade", [0.0, 0.0, 0.0])):
        job = {"data": "look.bin", "atlas": str(skin.ATLAS), "w": W, "h": H,
               "eye": L.EYE.tolist(), "look": L.LOOK.tolist(), "fovy": L.FOV,
               "out": f"{name}.png", "alb": "alb.png",
               "light": {"sun": F.SUN.tolist(), "sun_e": e, "zenith": F.ZENITH.tolist(),
                         "horizon": F.HORIZON.tolist(), "ground": F.GROUND.tolist(),
                         "fog_col": F.FOG_COLOUR.tolist(), "fog_density": F.FOG_DENSITY, "neon": F.NEON,
                         "env_spec": 1.0, "sky_clear": ((F.ZENITH + F.HORIZON) / 2).tolist()}}
        (tmp / "look.json").write_text(json.dumps(job))
        subprocess.run(["node", str(ROOT / "tools/courtyard/futurelook.cjs"), str(tmp / "look.json")],
                       check=True, stdout=subprocess.DEVNULL)
        png = np.asarray(Image.open(tmp / f"{name}.png").convert("RGB"), np.float32) / 255
        out[name] = 4.0 * png ** 2.2  # futurelook writes (radiance / 4) ** (1 / 2.2)
    out["alb"] = (np.asarray(Image.open(tmp / "alb.png").convert("RGB"), np.float32) / 255) ** 2.2
    return out


def painted(img: np.ndarray, sky: np.ndarray, d: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """The painting where the courtyard shows sky, its edge blended over
    pixels that are partly sky; and the sheet's distance there."""
    H, W = sky.shape
    tex = L.lin(np.asarray(Image.open(PAINTING).convert("RGB"), np.float32) / 255)
    t = (SHEET_Z - L.EYE[2]) / d[..., 2]
    px = L.EYE[0] + d[..., 0] * t
    py = L.EYE[1] + d[..., 1] * t
    uv = np.stack([(px + SHEET_W / 2) / SHEET_W, (py - SHEET_FOOT) / SHEET_H], -1)
    paint = L.sample(tex, np.clip(uv.reshape(-1, 2), 0.0005, 0.9995)).reshape(H, W, 3)
    rows = np.full((H, 3), np.nan, np.float32)
    for k in range(H):
        if sky[k].sum() > 8:
            rows[k] = np.median(img[k][sky[k]], 0)
    ok = ~np.isnan(rows[:, 0])
    if not ok.any():  # no sky in view (a camera looking down): nothing to blend
        return paint, np.zeros((H, W, 1), np.float32), t
    for c in range(3):
        rows[:, c] = np.interp(np.arange(H), np.nonzero(ok)[0], rows[ok, c])
    skycol = np.broadcast_to(rows[:, None, :], img.shape)
    band = (cv2.dilate(sky.astype(np.uint8), np.ones((5, 5), np.uint8)) > 0) & ~sky
    dist = np.linalg.norm(L.srgb(img) - L.srgb(skycol), axis=-1)
    a = (np.clip(1 - dist / 0.35, 0, 1) * band)[..., None]
    return paint, a, t


def main(work: Path, out: Path) -> None:
    W, H = L.W * SS, L.H * SS
    scene = build.courtyard()
    geo = bake.Geometry(scene)
    rows = plain_rows(work, geo)
    got = draw(rows, out.parent / (out.stem + "_job"), W, H)
    print("drawn", W, "x", H)
    tris = geo.p.astype(np.float64)
    _, _, z = L.raster(tris, L.EYE, L.LOOK, W, H, L.FOV)
    sky = ~np.isfinite(z)
    print(f"courtyard covers {1 - sky.mean():.1%} of the frame")
    yy, xx = np.mgrid[0:H, 0:W]
    f, r, u = L.basis(L.EYE, L.LOOK)
    s = 0.5 * H / np.tan(np.radians(L.FOV) / 2)
    d = ((xx - W / 2 + 0.5) / s)[..., None] * r + (-(yy - H / 2 + 0.5) / s)[..., None] * u + f
    paint, a, t_sheet = painted(got["sun"], sky, d)
    shade, sun = got["shade"], np.maximum(got["sun"] - got["shade"], 0)
    # the painting where the sky shows, and its share at the sky's edge
    shade = np.where(sky[..., None], paint, shade * (1 - a) + paint * a)
    sun = np.where(sky[..., None], 0.0, sun * (1 - a))
    depth = np.where(sky, t_sheet, z).astype(np.float32)
    shade, sun = far_blur([shade.astype(np.float32), sun.astype(np.float32)], depth)
    np.savez(out, shade=shade.astype(np.float16), sun=sun.astype(np.float16),
             alb=got["alb"].astype(np.float16), depth=depth, tris=tris.astype(np.float32))
    print("wrote", out)


if __name__ == "__main__":
    main(Path(sys.argv[1]), Path(sys.argv[2]))
