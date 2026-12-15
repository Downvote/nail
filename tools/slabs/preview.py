"""A 3D look at the painted slabs on the real block meshes, offline.

Rasterises Block, and BlockLeft and BlockRight pulled apart, in perspective,
samples the maps through the meshes' own UVs and lights them with the
normal map decoded in each triangle's tangent frame (T = dP/du, B = dP/dv,
green toward +v, as the painter writes it). It is a check of the UV layout
and the normal maps, not Roblox's renderer.

    python3 tools/slabs/preview.py granite oak ...   # tools/slabs/out/preview.png
    python3 tools/slabs/preview.py --check           # normal-map round trip
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "maps"))
import block  # noqa: E402

MAPS = ROOT / "assets" / "maps" / "slabs"
OUT = HERE / "out"
LIGHT = np.array([-0.5, 0.8, 0.6])
LIGHT = LIGHT / np.linalg.norm(LIGHT)


def frames(p: np.ndarray, uv: np.ndarray):
    """Per triangle: unit normal, and unit T = dP/du, B = dP/dv made
    orthogonal to it."""
    e1, e2 = p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]
    d1, d2 = uv[:, 1] - uv[:, 0], uv[:, 2] - uv[:, 0]
    n = np.cross(e1, e2)
    n /= np.linalg.norm(n, axis=1, keepdims=True)
    det = d1[:, 0] * d2[:, 1] - d2[:, 0] * d1[:, 1]
    T = (e1 * d2[:, 1:2] - e2 * d1[:, 1:2]) / det[:, None]
    B = (e2 * d1[:, 0:1] - e1 * d2[:, 0:1]) / det[:, None]
    T -= n * np.sum(T * n, 1, keepdims=True)
    T /= np.linalg.norm(T, axis=1, keepdims=True)
    B -= n * np.sum(B * n, 1, keepdims=True)
    B /= np.linalg.norm(B, axis=1, keepdims=True)
    return n, T, B


def raster(p: np.ndarray, eye, target, W: int, H: int, fov=30.0):
    """Per pixel: triangle id (-1 for none) and perspective-correct
    barycentrics."""
    eye, target = np.asarray(eye, float), np.asarray(target, float)
    f = target - eye
    f /= np.linalg.norm(f)
    r = np.cross(f, [0, 1, 0])
    r /= np.linalg.norm(r)
    u = np.cross(r, f)
    q = p - eye
    cx, cy, cz = q @ r, q @ u, q @ f
    s = 0.5 * H / np.tan(np.radians(fov) / 2)
    sx = W / 2 + s * cx / cz
    sy = H / 2 - s * cy / cz
    tid = np.full((H, W), -1)
    depth = np.full((H, W), np.inf)
    bary = np.zeros((H, W, 3))
    for i in range(len(p)):
        x0, x1 = int(max(np.floor(sx[i].min()), 0)), int(min(np.ceil(sx[i].max()), W - 1))
        y0, y1 = int(max(np.floor(sy[i].min()), 0)), int(min(np.ceil(sy[i].max()), H - 1))
        if x1 < x0 or y1 < y0:
            continue
        X, Y = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        (ax, bx, cx_), (ay, by, cy_) = sx[i], sy[i]
        den = (by - cy_) * (ax - cx_) + (cx_ - bx) * (ay - cy_)
        if abs(den) < 1e-9:
            continue
        l0 = ((by - cy_) * (X - cx_) + (cx_ - bx) * (Y - cy_)) / den
        l1 = ((cy_ - ay) * (X - cx_) + (ax - cx_) * (Y - cy_)) / den
        l2 = 1 - l0 - l1
        inside = (l0 >= 0) & (l1 >= 0) & (l2 >= 0)
        w = np.stack([l0 / cz[i, 0], l1 / cz[i, 1], l2 / cz[i, 2]], -1)
        z = 1 / w.sum(-1)
        sub = depth[y0 : y1 + 1, x0 : x1 + 1]
        take = inside & (z < sub)
        sub[take] = z[take]
        tid[y0 : y1 + 1, x0 : x1 + 1][take] = i
        bary[y0 : y1 + 1, x0 : x1 + 1][take] = (w * z[..., None])[take]
    return tid, bary


def sample(img: np.ndarray, uv: np.ndarray) -> np.ndarray:
    """Bilinear lookup at UVs (v up) in an (S, S[, C]) image."""
    S = img.shape[0]
    x = np.clip(uv[:, 0] * S - 0.5, 0, S - 1.001)
    y = np.clip((1 - uv[:, 1]) * S - 0.5, 0, S - 1.001)
    x0, y0 = np.floor(x).astype(int), np.floor(y).astype(int)
    fx, fy = x - x0, y - y0
    if img.ndim == 3:
        fx, fy = fx[:, None], fy[:, None]
    a = img[y0, x0] * (1 - fx) + img[y0, x0 + 1] * fx
    b = img[y0 + 1, x0] * (1 - fx) + img[y0 + 1, x0 + 1] * fx
    return a * (1 - fy) + b * fy


def load(name: str, folder: Path | None = None, prefix: str = "Slab",
         ledger: str = "slabs.json") -> tuple[dict[str, np.ndarray], dict]:
    folder = MAPS if folder is None else folder
    stem = prefix + name[0].upper() + name[1:]
    info = json.loads((folder / ledger).read_text())[name]
    maps = {}
    for m in info["maps"]:
        im = Image.open(folder / f"{stem}_{m}.png")
        maps[m] = np.asarray(im.convert("RGB" if m in ("Color", "Normal") else "L"), np.float64) / 255
    return maps, info


def shade(maps, info, p, uv, tri_n, tri_T, tri_B, tid, bary, eye, vn=None) -> np.ndarray:
    """vn: a normal at each corner (T, 3, 3) for smooth shading, else flat."""
    H, W = tid.shape
    out = np.zeros((H, W, 3))
    # backdrop: a dim floor-to-sky gradient
    out[:] = np.linspace(0.16, 0.09, H)[:, None, None] * np.array([1.0, 0.95, 0.9])
    hit = tid >= 0
    t = tid[hit]
    w = bary[hit]
    pos = np.einsum("kj,kjc->kc", w, p[t])
    tuv = np.einsum("kj,kjc->kc", w, uv[t])
    nm = sample(maps["Normal"], tuv) * 2 - 1
    gn, gT, gB = tri_n[t], tri_T[t], tri_B[t]
    if vn is not None:
        gn = np.einsum("kj,kjc->kc", w, vn[t])
        gn /= np.linalg.norm(gn, axis=1, keepdims=True)
        gT = gT - gn * np.sum(gT * gn, 1, keepdims=True)
        gT /= np.linalg.norm(gT, axis=1, keepdims=True)
        gB = gB - gn * np.sum(gB * gn, 1, keepdims=True)
        gB /= np.linalg.norm(gB, axis=1, keepdims=True)
    n = nm[:, 0:1] * gT + nm[:, 1:2] * gB + nm[:, 2:3] * gn
    n /= np.linalg.norm(n, axis=1, keepdims=True)
    c = sample(maps["Color"], tuv)
    r = sample(maps["Roughness"], tuv)
    m = sample(maps["Metalness"], tuv)[:, None]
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
    if "Emissive" in maps:
        col = col + sample(maps["Emissive"], tuv)[:, None] * np.asarray(info["tint"]) * info["strength"] * 0.5
    out[hit] = np.clip(col, 0, 1)
    return out


def scene(which: list[tuple[str, np.ndarray]], cs):
    ps, uvs = [], []
    for name, shift in which:
        p, uv, _ = block.triangles(cs, name)
        ps.append(p + shift)
        uvs.append(uv)
    p, uv = np.concatenate(ps), np.concatenate(uvs)
    return p, uv, *frames(p, uv)


def render(names: list[str], W=520, H=300) -> Image.Image:
    cs, _ = block.build()
    views = [
        (scene([("Block", np.zeros(3))], cs), np.array([3.4, 4.2, 8.6]), np.array([0.0, -0.3, 0.0])),
        # each half from the side of its fresh break
        (scene([("BlockLeft", np.zeros(3))], cs), np.array([1.4, 2.4, 4.6]), np.array([-2.0, -0.2, 0.0])),
        (scene([("BlockRight", np.zeros(3))], cs), np.array([-1.4, 2.4, 4.6]), np.array([2.0, -0.2, 0.0])),
    ]
    rast = [(sc, eye, raster(sc[0], eye, tg, W, H)) for sc, eye, tg in views]
    sheet = Image.new("RGB", (len(views) * W, H * len(names)), (0, 0, 0))
    d = ImageDraw.Draw(sheet)
    for row, name in enumerate(names):
        maps, info = load(name)
        for col, (sc, eye, (tid, bary)) in enumerate(rast):
            img = shade(maps, info, *sc, tid, bary, eye)
            sheet.paste(Image.fromarray((img * 255).astype(np.uint8)), (col * W, row * H))
        d.text((6, row * H + 4), name, fill=(255, 255, 255))
    return sheet


def check() -> None:
    """Paint a known height field, then decode the normal map through the
    mesh's UVs and compare with the field's true slope on the surface."""
    from noise import Noise
    from paint import Out, finish
    from uvbake import bake

    cs, _ = block.build()
    p, uv, tags = block.triangles(cs, "paint")
    s = bake(p, uv, block.ATLAS, tags)
    k = np.array([3.0, 5.0, 4.0])
    amp = 0.004
    h = amp * (np.sin(k[0] * s.p[:, 0]) + np.sin(k[1] * s.p[:, 1]) + np.sin(k[2] * s.p[:, 2]))
    grad = amp * k * np.cos(k * s.p)
    o = Out(np.zeros((len(s), 3)), h, np.zeros(len(s)), np.zeros(len(s)))
    maps = finish(s, o, cavity=0.0)
    _ = Noise
    n_tri, T_tri, B_tri = frames(p, uv)
    nm = maps["Normal"].reshape(-1, 3)[s.idx] * 2 - 1
    t = s.chart
    got = nm[:, 0:1] * T_tri[t] + nm[:, 1:2] * B_tri[t] + nm[:, 2:3] * n_tri[t]
    got /= np.linalg.norm(got, axis=1, keepdims=True)
    gs = grad - n_tri[t] * np.sum(grad * n_tri[t], 1, keepdims=True)
    want = n_tri[t] - gs
    want /= np.linalg.norm(want, axis=1, keepdims=True)
    # interior texels only: the image gradient is one-sided at chart borders
    inner = s.edge > 0.05
    ang = np.degrees(np.arccos(np.clip(np.sum(got * want, 1), -1, 1)))[inner]
    tilt = np.degrees(np.arccos(np.clip(np.sum(want * n_tri[t], 1), -1, 1)))[inner]
    flipped = (
        np.degrees(np.arccos(np.clip(np.sum(got * (2 * n_tri[t] * np.sum(want * n_tri[t], 1, keepdims=True) - want), 1), -1, 1)))
    )[inner]
    print(f"true tilt: mean {tilt.mean():.2f} deg, max {tilt.max():.2f}")
    print(f"decoded vs true: mean {ang.mean():.3f} deg, 99% {np.percentile(ang, 99):.3f}")
    print(f"decoded vs mirrored slope: mean {flipped.mean():.3f} deg")
    assert ang.mean() < 0.2 * tilt.mean(), "normal map does not match the surface's slope"
    print("ok")


def main() -> None:
    args = sys.argv[1:]
    if args == ["--check"]:
        check()
        return
    names = args or ["oak", "granite", "gold", "ruby"]
    OUT.mkdir(exist_ok=True)
    img = render(names)
    img.save(OUT / "preview.png")
    print(OUT / "preview.png")


if __name__ == "__main__":
    main()
