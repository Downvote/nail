#!/usr/bin/env python3
"""The bench camera and the place's own light, as the highest graphics show
them, for the trailer (scene.py draws the bench, court.py the courtyard).

The camera is RunController's at the bench: 2.27 studs over the nail point,
12.1 in front, level, 16:9 with the vertical field of view a 1080-line
screen gets. The light is default.project.json's Lighting with Technology
Future and Config.COURTYARD_LIGHT "future" (no even light, no BenchGain):
the sun where Studio measured it (tools/courtyard/future.py), its strength
per unit of Brightness and the default sky's colours as future.py
estimates them, the ambients, the sky's diffuse light at
EnvironmentDiffuseScale over the bench's open share of the sky, the sky's
reflections, and CourtyardMesh's warm key spot over the bench (brightness
1, range 16, 50 degrees). The bench is Stations.buildBench's: the
flagstone-grey bottom stone, the wooden tray on it (Server.Systems.
BenchTray, tools/slabs/meshy_trays/base/tray_game.glb), the offcut.

An estimate of the look, not Roblox's renderer.
"""
from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
for d in ("tools/slabs", "tools/maps", "tools/hammers", "tools/courtyard"):
    sys.path.insert(0, str(ROOT / d))

import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402

import block  # noqa: E402
import future as F  # noqa: E402

W, H = 1920, 1080
EYE = np.array([0.0, 4.69, 12.1])
# where the camera looks: level, straight down the bench (-Z); a still from
# another camera (tools/promo/pov.py) sets EYE and LOOK together
LOOK = EYE + np.array([0.0, 0.0, -1.0])
FOV = 48.710235
NAIL = np.array([0.0, 2.42, 0.0])
BLOCK_Z = -0.4
# the place's light (linear RGB)
SUN = F.SUN
SUN_E = F.BRIGHTNESS * F.SUN_PER_BRIGHTNESS * F.SUN_COLOUR
AMBIENT, OUTDOOR, ENV_DIFF, ENV_SPEC = F.AMBIENT, F.OUTDOOR, F.ENV_DIFFUSE, 1.0
ZENITH, HORIZON, GROUND = F.ZENITH, F.HORIZON, F.GROUND
# how much of the sky the bench sees: the paving round it, as
# tools/courtyard/bake.py's visibility gives it under the roofs either side
OPEN = 0.353
# CourtyardMesh's key spot over the bench
KEY_POS = NAIL + np.array([-4.0, 7.5, 8.0])
KEY_RANGE, KEY_HALF = 16.0, np.radians(25.0)
KEY_GAIN = 1.0
KEY_COLOUR = "#FFE2B8"
# the nail (StationRenderer)
NAIL_EXPOSED = 3.4 * 0.55
NECK, HEAD_T, HEAD_FLATS, HEAD_SIDES, TOP_FLATS, NECK_FLATS = 0.12, 0.2, 0.9, 0.11, 0.62, 0.6
HOVER, HANDLE_YAW, REST_TILT = 1.25, np.radians(72.0), np.radians(34.0)
# Stations.STACK: width, height, depth, x offset; the bottom stone's grey
# under the live light (STONE_SHADE 0.9, the odd layer 0.94 of it)
STONE = (10.2, 0.92, 5.4, 0.1)
STONE_SHADE = 0.9 * 0.94
TRAY = ROOT / "tools/slabs/meshy_trays/base/tray_game.glb"
OFFCUT = ((STONE[3] + STONE[0] / 2 + 0.45, 0.275, 1.1), (0.7, 0.55, 1.2), "#B8824F")


def hexc(h: str) -> np.ndarray:
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)])


def lin(c):
    c = np.asarray(c, np.float64)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def srgb(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, 12.92 * c, 1.055 * c ** (1 / 2.4) - 0.055)


# ------------------------------------------------------------------ raster


def basis(eye, target):
    f = target - eye
    f = f / np.linalg.norm(f)
    r = np.cross(f, [0, 1, 0])
    if np.linalg.norm(r) < 1e-6:
        r = np.array([1.0, 0, 0])
    r /= np.linalg.norm(r)
    return f, r, np.cross(r, f)


def project(q, eye, target, W, H, fov):
    f, r, u = basis(eye, target)
    d = q - eye
    cx, cy, cz = d @ r, d @ u, d @ f
    s = 0.5 * H / np.tan(np.radians(fov) / 2)
    return W / 2 + s * cx / cz, H / 2 - s * cy / cz, cz


def raster(p, eye, target, W, H, fov):
    """Per pixel: triangle id (-1 none), perspective-correct barycentrics,
    depth along the view."""
    sx, sy, cz = project(p, eye, target, W, H, fov)
    tid = np.full((H, W), -1, np.int32)
    depth = np.full((H, W), np.inf, np.float32)
    bary = np.zeros((H, W, 3), np.float32)
    ok = (cz > 0.05).all(1)
    for i in np.nonzero(ok)[0]:
        x0, x1 = int(max(np.floor(sx[i].min()), 0)), int(min(np.ceil(sx[i].max()), W - 1))
        y0, y1 = int(max(np.floor(sy[i].min()), 0)), int(min(np.ceil(sy[i].max()), H - 1))
        if x1 < x0 or y1 < y0:
            continue
        X, Y = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        (ax, bx, cx_), (ay, by, cy_) = sx[i], sy[i]
        den = (by - cy_) * (ax - cx_) + (cx_ - bx) * (ay - cy_)
        if abs(den) < 1e-12:
            continue
        l0 = ((by - cy_) * (X - cx_) + (cx_ - bx) * (Y - cy_)) / den
        l1 = ((cy_ - ay) * (X - cx_) + (ax - cx_) * (Y - cy_)) / den
        l2 = 1 - l0 - l1
        inside = (l0 >= -1e-6) & (l1 >= -1e-6) & (l2 >= -1e-6)
        if not inside.any():
            continue
        w = np.stack([l0 / cz[i, 0], l1 / cz[i, 1], l2 / cz[i, 2]], -1)
        z = 1 / w.sum(-1)
        sub = depth[y0:y1 + 1, x0:x1 + 1]
        take = inside & (z < sub)
        sub[take] = z[take]
        tid[y0:y1 + 1, x0:x1 + 1][take] = i
        bary[y0:y1 + 1, x0:x1 + 1][take] = (w * z[..., None])[take]
    return tid, bary, depth


def frames(p, uv):
    e1, e2 = p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]
    d1, d2 = uv[:, 1] - uv[:, 0], uv[:, 2] - uv[:, 0]
    n = np.cross(e1, e2)
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    det = d1[:, 0] * d2[:, 1] - d2[:, 0] * d1[:, 1]
    det = np.where(np.abs(det) < 1e-12, 1e-12, det)
    T = (e1 * d2[:, 1:2] - e2 * d1[:, 1:2]) / det[:, None]
    B = (e2 * d1[:, 0:1] - e1 * d2[:, 0:1]) / det[:, None]
    return n, T, B


def sample(img, uv):
    """Bilinear lookup at UVs (v up), wrapping."""
    Hh, Ww = img.shape[:2]
    x = (uv[:, 0] % 1.0) * Ww - 0.5
    y = ((1 - uv[:, 1]) % 1.0) * Hh - 0.5
    x0, y0 = np.floor(x).astype(int), np.floor(y).astype(int)
    fx, fy = x - x0, y - y0
    x0, y0 = x0 % Ww, y0 % Hh
    x1, y1 = (x0 + 1) % Ww, (y0 + 1) % Hh
    if img.ndim == 3:
        fx, fy = fx[:, None], fy[:, None]
    a = img[y0, x0] * (1 - fx) + img[y0, x1] * fx
    b = img[y1, x0] * (1 - fx) + img[y1, x1] * fx
    return a * (1 - fy) + b * fy


# ------------------------------------------------------------------ scene


def tone_dim(kind: str, mid: str) -> float:
    """What Client.Controllers.BenchTone dims a look by. Under the live light
    the highest graphics show there is no BenchGain or BenchScale, so
    Shared.Logic.Tone.dim gives 1: every look as painted."""
    return 1.0


def load_maps(folder: Path, files: dict[str, str]) -> dict[str, np.ndarray]:
    out = {}
    for k, f in files.items():
        im = Image.open(folder / f)
        out[k] = np.asarray(im.convert("RGB" if k in ("Color", "Normal") else "L"), np.float32) / 255
    return out


def box(c, size):
    """A box's 12 triangles (outward), centre c, size (x, y, z)."""
    hx, hy, hz = np.asarray(size) / 2
    v = np.array([[sx * hx, sy * hy, sz * hz] for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]) + c
    quads = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    tris = []
    for a, b, cc, d in quads:
        tris += [(v[a], v[b], v[cc]), (v[a], v[cc], v[d])]
    t = np.array(tris)
    # outward
    n = np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0])
    flip = np.sum(n * (t.mean(1) - c), 1) < 0
    t[flip] = t[flip][:, ::-1]
    return t


def sky_radiance(d: np.ndarray) -> np.ndarray:
    """The default sky (above the horizon) or the ground (below) along unit
    directions d (..., 3)."""
    y = d[..., 1:2]
    up = HORIZON + (ZENITH - HORIZON) * np.sqrt(np.clip(y, 0, 1))
    return np.where(y > 0, up, GROUND)


def _fibonacci(n: int) -> np.ndarray:
    i = np.arange(n) + 0.5
    y = 1 - 2 * i / n
    r = np.sqrt(1 - y * y)
    phi = np.pi * (3 - np.sqrt(5)) * i
    return np.column_stack([r * np.cos(phi), y, r * np.sin(phi)])


_DIRS = _fibonacci(256)
_DIR_L = sky_radiance(_DIRS)


def sky_irradiance(n: np.ndarray) -> np.ndarray:
    """Light from the whole open sky and ground onto normals n (an open
    upward face under a sky of radiance L gets L)."""
    w = np.clip(n @ _DIRS.T, 0, None) * 4 / len(_DIRS)
    return w @ _DIR_L


def meshy_slab(path: Path):
    """A GLB as tools/slabs/tray_split.py writes it: triangles, corner UVs
    and its maps (base colour, normal, roughness and metalness)."""
    import trimesh
    m = trimesh.load(path, force="mesh", process=False)
    v = np.asarray(m.vertices, np.float64)
    f = np.asarray(m.faces)
    uv = np.asarray(m.visual.uv, np.float64)
    mat = m.visual.material
    maps = {"Color": np.asarray(mat.baseColorTexture.convert("RGB"), np.float32) / 255}
    if mat.normalTexture is not None:
        maps["Normal"] = np.asarray(mat.normalTexture.convert("RGB"), np.float32) / 255
    else:
        maps["Normal"] = np.zeros_like(maps["Color"]) + [0.5, 0.5, 1.0]
    if mat.metallicRoughnessTexture is not None:
        mr = np.asarray(mat.metallicRoughnessTexture.convert("RGB"), np.float32) / 255
        rf = 1.0 if mat.roughnessFactor is None else float(mat.roughnessFactor)
        mf = 1.0 if mat.metallicFactor is None else float(mat.metallicFactor)
        maps["Roughness"] = mr[..., 1] * rf
        maps["Metalness"] = mr[..., 2] * mf
    return v[f], uv[f], maps
