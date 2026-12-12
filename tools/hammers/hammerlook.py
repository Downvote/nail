"""Offline renders of painted hammers for review (not Roblox's renderer).

Each hammer is drawn from the side and from three quarters in front of
its face, lit with its normal map decoded in each triangle's tangent frame
about the mesh's smooth normals. Faces seen from behind are culled, as
Roblox culls them, so a face wound the wrong way shows as a hole.
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "slabs"))
import preview as slabview  # noqa: E402

LIGHT = np.array([-0.45, 0.75, 0.55])
LIGHT = LIGHT / np.linalg.norm(LIGHT)
# hammer space (+Z down the handle) to a Y-up view space: a rotation
UP = np.array([[1.0, 0, 0], [0, 0, -1.0], [0, 1.0, 0]])


def raster(p, eye, target, W, H, fov=30.0):
    """slabview.raster, without the faces turned away from the eye."""
    n = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
    front = np.sum(n * (eye - p.mean(1)), 1) > 0
    keep = np.nonzero(front)[0]
    tid, bary = slabview.raster(p[keep], eye, target, W, H, fov)
    tid = np.where(tid >= 0, keep[np.maximum(tid, 0)], -1)
    return tid, bary


def shade(maps, tint, strength, p, uv, vn, tid, bary, eye):
    H, W = tid.shape
    out = np.zeros((H, W, 3))
    out[:] = np.linspace(0.2, 0.1, H)[:, None, None] * np.array([1.0, 0.96, 0.9])
    hit = tid >= 0
    t = tid[hit]
    w = bary[hit]
    _, T, B = slabview.frames(p, uv)
    pos = np.einsum("kj,kjc->kc", w, p[t])
    tuv = np.einsum("kj,kjc->kc", w, uv[t])
    ns = np.einsum("kj,kjc->kc", w, vn[t])
    ns /= np.linalg.norm(ns, axis=1, keepdims=True)
    Tk = T[t] - ns * np.sum(T[t] * ns, 1, keepdims=True)
    Tk /= np.maximum(np.linalg.norm(Tk, axis=1, keepdims=True), 1e-9)
    Bk = B[t] - ns * np.sum(B[t] * ns, 1, keepdims=True)
    Bk /= np.maximum(np.linalg.norm(Bk, axis=1, keepdims=True), 1e-9)
    nm = slabview.sample(maps["Normal"], tuv) * 2 - 1
    n = nm[:, 0:1] * Tk + nm[:, 1:2] * Bk + nm[:, 2:3] * ns
    n /= np.linalg.norm(n, axis=1, keepdims=True)
    c = slabview.sample(maps["Color"], tuv)
    r = slabview.sample(maps["Roughness"], tuv)
    m = slabview.sample(maps["Metalness"], tuv)[:, None] if "Metalness" in maps else np.zeros((len(t), 1))
    V = eye - pos
    V /= np.linalg.norm(V, axis=1, keepdims=True)
    Hh = LIGHT + V
    Hh /= np.linalg.norm(Hh, axis=1, keepdims=True)
    ndl = np.clip(n @ LIGHT, 0, 1)
    ndh = np.clip(np.sum(n * Hh, 1), 0, 1)
    a = np.maximum(r * r, 0.02)
    k = 2 / (a * a) - 2
    spec = ((k + 8) / (8 * np.pi) * ndh**k * ndl)[:, None]
    f0 = 0.04 * (1 - m) + c * m
    Rv = 2 * np.sum(n * V, 1, keepdims=True) * n - V
    env = (0.5 + 0.4 * np.clip(Rv[:, 1:2] * 0.5 + 0.5, 0, 1)) * (1 - 0.3 * r[:, None])
    col = c * (0.3 + 0.85 * ndl[:, None]) * (1 - 0.85 * m) + spec * f0 * 1.6 + c * m * env
    if "Emissive" in maps and strength > 0:
        col = col + slabview.sample(maps["Emissive"], tuv)[:, None] * c * np.asarray(tint) * strength
    out[hit] = np.clip(col, 0, 1)
    return out


def views(p, uv, vn, maps, tint, strength, W=240, H=420) -> Image.Image:
    P = p @ UP.T
    N = vn @ UP.T
    # the whole hammer from the side, then its head close from in front of
    # the face and from behind, above
    shots = [
        (np.array([0.6, 1.2, 19.0]), np.array([0.1, -2.6, 0.0]), 30.0),
        (np.array([-6.8, 2.7, 6.2]), np.array([0.05, -0.35, 0.0]), 30.0),
        (np.array([6.2, 4.2, -5.7]), np.array([0.15, -0.25, 0.0]), 30.0),
    ]
    img = Image.new("RGB", (W * len(shots), H))
    for k, (eye, target, fov) in enumerate(shots):
        tid, bary = raster(P, eye, target, W, H, fov)
        im = shade(maps, tint, strength, P, uv, N, tid, bary, eye)
        img.paste(Image.fromarray((im * 255).astype(np.uint8)), (k * W, 0))
    return img


def sheet(items, per_row: int = 2) -> Image.Image:
    """items: (spec, (p, uv, tags, vn), maps, strength, tint)."""
    cells = []
    for sp, (p, uv, _tags, vn), maps, strength, tint in items:
        cell = views(p, uv, vn, maps, tint, strength)
        d = ImageDraw.Draw(cell)
        d.text((6, 4), f"{sp.id} ({sp.design})", fill=(255, 255, 255))
        cells.append(cell)
    w, h = cells[0].size
    rows = (len(cells) + per_row - 1) // per_row
    out = Image.new("RGB", (w * min(per_row, len(cells)), h * rows))
    for i, c in enumerate(cells):
        out.paste(c, ((i % per_row) * w, (i // per_row) * h))
    return out
