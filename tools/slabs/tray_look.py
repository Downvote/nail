"""A small textured rasteriser for checking baked slabs by eye: one slab
seen from the front and above, lit from the upper left."""

from __future__ import annotations

import numpy as np

W, H = 360, 220


def render(v: np.ndarray, f: np.ndarray, uv: np.ndarray, tex: np.ndarray, size, bg=(46, 46, 52)) -> np.ndarray:
    span = max(size)
    eye = np.array([0.0, span * 0.75, span * 0.95])
    target = np.array([0.0, size[1] * 0.4, 0.0])
    fwd = target - eye
    fwd /= np.linalg.norm(fwd)
    right = np.cross(fwd, [0, 1, 0])
    right /= np.linalg.norm(right)
    up = np.cross(right, fwd)
    p = (v - eye) @ np.stack([right, up, -fwd]).T
    z = -p[:, 2]
    fl = (H / 2) / np.tan(np.radians(16))
    sx = W / 2 + fl * p[:, 0] / z
    sy = H / 2 - fl * p[:, 1] / z
    img = np.zeros((H, W, 3), np.float32)
    img[:] = bg
    zb = np.full((H, W), np.inf, np.float32)
    n = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    light = np.array([-0.4, 1.0, 0.5])
    light /= np.linalg.norm(light)
    shade = 0.5 + 0.5 * np.clip(n @ light, 0, 1)
    th, tw = tex.shape[:2]
    for t in range(len(f)):
        a, b, c = f[t]
        xs, ys = sx[[a, b, c]], sy[[a, b, c]]
        x0, x1 = max(int(xs.min()), 0), min(int(np.ceil(xs.max())), W - 1)
        y0, y1 = max(int(ys.min()), 0), min(int(np.ceil(ys.max())), H - 1)
        if x1 < x0 or y1 < y0:
            continue
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        d = (ys[1] - ys[2]) * (xs[0] - xs[2]) + (xs[2] - xs[1]) * (ys[0] - ys[2])
        if abs(d) < 1e-12:
            continue
        l0 = ((ys[1] - ys[2]) * (gx - xs[2]) + (xs[2] - xs[1]) * (gy - ys[2])) / d
        l1 = ((ys[2] - ys[0]) * (gx - xs[2]) + (xs[0] - xs[2]) * (gy - ys[2])) / d
        l2 = 1 - l0 - l1
        m = (l0 >= -1e-4) & (l1 >= -1e-4) & (l2 >= -1e-4)
        zz = l0 * z[a] + l1 * z[b] + l2 * z[c]
        sub = zb[y0 : y1 + 1, x0 : x1 + 1]
        m &= zz < sub
        if not m.any():
            continue
        sub[m] = zz[m]
        u = l0 * uv[a, 0] + l1 * uv[b, 0] + l2 * uv[c, 0]
        w = l0 * uv[a, 1] + l1 * uv[b, 1] + l2 * uv[c, 1]
        ti = np.clip(((1 - w) * th).astype(int), 0, th - 1)
        tj = np.clip((u * tw).astype(int), 0, tw - 1)
        img[y0 : y1 + 1, x0 : x1 + 1][m] = tex[ti[m], tj[m]].astype(np.float32) * shade[t]
    return np.clip(img, 0, 255).astype(np.uint8)
