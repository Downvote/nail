#!/usr/bin/env python3
"""Review pictures of the shop's models (models.py --preview DIR), drawn by
tools/shop/viewport.cjs the way the game's ViewportFrames show them
(Client.ShopModels): the same light, the same colours and see-through
parts, the same camera fitted to the same bounds. The icons on a see-through
background, and a sheet of them on the menus' dark brown.

The light, view and framing mirror Client.ShopModels, and the glass's and
the shine's transparency Server.Systems.ShopMeshes; keep them in step.
"""

from __future__ import annotations

import json
import subprocess
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
ATLAS = ROOT / "tools" / "plaza" / "atlas.png"  # the packs'
POTION_ATLAS = HERE / "potion_atlas.png"  # the potions'

# Client.ShopModels' and Server.Systems.ShopMeshes' look
AMBIENT = np.array([150, 140, 134]) / 255
LIGHT = np.array([255, 243, 226]) / 255
LIGHT_DIR = np.array([0.55, -1.0, -0.7])
GLASS = 0.62  # the glass's transparency
SHINE = 0.3
FOV = 30.0
# from where each icon is seen (toward the model's middle)
VIEW = {"potion": np.array([0.0, 0.3, 1.0]), "pack": np.array([-0.32, 0.62, 1.0])}


def euler(turn) -> np.ndarray:
    """CFrame.fromEulerAnglesXYZ in degrees, as a 3x3."""
    rx, ry, rz = np.radians(turn)
    cx, sx, cy, sy, cz, sz = np.cos(rx), np.sin(rx), np.cos(ry), np.sin(ry), np.cos(rz), np.sin(rz)
    X = np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]])
    Y = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
    Z = np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]])
    return X @ Y @ Z


def look(part: str) -> tuple[float, int]:
    """A part's transparency and which atlas it wears (1 the packs', 2 the
    potions')."""
    if part.endswith("Glass"):
        return GLASS, 2
    if part.endswith("Shine"):
        return SHINE, 2
    if part.endswith("Body"):
        return 0.0, 2
    return 0.0, 1


def corners(tris: np.ndarray, m: np.ndarray, at: np.ndarray, scale: float, alpha: float, atlas: int) -> np.ndarray:
    p = tris["p"].reshape(-1, 3) * scale @ m.T + at
    n = tris["vn"].reshape(-1, 3) @ m.T
    c = tris["c"].reshape(-1, 3)
    k = len(p)
    uv = tris["uv"].reshape(-1, 2)
    return np.concatenate([p, n, c, np.full((k, 1), alpha), np.full((k, 1), float(atlas)), uv],
                          axis=1).astype(np.float32)


def icon(meshes: dict, info: dict, which: str) -> tuple[list, np.ndarray, np.ndarray]:
    """The pieces an icon shows (a kind's potion, or a pack with its
    potions): (part, rows, transparency), and their bounds."""
    offs = {p["name"]: np.array(p["offset"]) for p in info["parts"]}
    pieces = []

    def place(name, m, at, scale):
        t, atlas = look(name)
        tris = meshes[name].copy()
        tris["p"] = tris["p"] - offs[name]
        pieces.append((name, corners(tris, m, np.asarray(at, float), scale, 1 - t, atlas), t))

    if which in info["kinds"]:
        for name in info["kinds"][which]["parts"]:
            place(name, np.eye(3), np.zeros(3), 1.0)
    else:
        place(which, np.eye(3), np.zeros(3), 1.0)
        for pt in info["potions"][which]:
            for name in info["kinds"][pt["kind"]]["parts"]:
                place(name, euler(pt["turn"]), pt["at"], pt["scale"])
    pts = np.concatenate([r[:, :3] for _, r, _ in pieces])
    return pieces, pts.min(0), pts.max(0)


def frame(lo: np.ndarray, hi: np.ndarray, toward: np.ndarray, aspect: float) -> tuple[np.ndarray, np.ndarray]:
    """The eye and look point fitting the box lo..hi seen from `toward`
    (Client.ShopModels.frame does the same)."""
    look_dir = -toward / np.linalg.norm(toward)
    right = np.cross(look_dir, [0.0, 1.0, 0.0])
    right /= np.linalg.norm(right)
    up = np.cross(right, look_dir)
    centre = (lo + hi) / 2
    box = np.array([[x, y, z] for x in (lo[0], hi[0]) for y in (lo[1], hi[1]) for z in (lo[2], hi[2])]) - centre
    xs, ys, zs = box @ right, box @ up, box @ look_dir
    tan = np.tan(np.radians(FOV / 2))
    half_w, half_h = np.abs(xs).max(), np.abs(ys).max()
    dist = max(half_h / tan, half_w / (tan * aspect)) * 1.08 + np.abs(zs).max()
    return centre - look_dir * dist, centre


def render(folder: Path, meshes: dict, info: dict, jobs: list[tuple[str, str, float, int]]) -> list[dict]:
    """Draws each (file name, what, aspect, height px) into folder."""
    folder.mkdir(parents=True, exist_ok=True)
    views = []
    for name, which, aspect, h in jobs:
        pieces, lo, hi = icon(meshes, info, which)
        toward = VIEW["potion" if which in info["kinds"] else "pack"]
        eye, centre = frame(lo, hi, toward, aspect)
        opaque = [r for _, r, t in pieces if t == 0]
        clear = [r for _, r, t in pieces if t > 0]
        clear.sort(key=lambda r: -np.linalg.norm(r[:, :3].mean(0) - eye))
        rows = np.concatenate(opaque + clear)
        rows.tofile(folder / f"{name}.bin")
        views.append({"file": f"{name}.png", "data": f"{name}.bin", "opaque": int(sum(len(r) for r in opaque)),
                      "w": int(h * aspect), "h": h, "eye": eye.tolist(), "look": centre.tolist(), "fovy": FOV})
    job = {"atlas": str(ATLAS), "atlas2": str(POTION_ATLAS), "ambient": AMBIENT.tolist(), "light": LIGHT.tolist(),
           "dir": LIGHT_DIR.tolist(), "views": views}
    (folder / "job.json").write_text(json.dumps(job))
    subprocess.run(["node", str(HERE / "viewport.cjs"), str(folder / "job.json")], check=True)
    for v in views:
        (folder / v["data"]).unlink()
    return views


def draw(folder: Path, meshes: dict, info: dict) -> None:
    from PIL import Image

    jobs = [(f"potion_{kind}", kind, 1.0, 384) for kind in info["kinds"]]
    jobs += [("starter", "StarterPack", 1.15, 384), ("forger", "ForgerBundle", 1.15, 384)]
    views = render(folder, meshes, info, jobs)
    # a sheet on the menus' brown, eight to a row
    tiles = [Image.open(folder / v["file"]).convert("RGBA") for v in views]
    per = 8
    rows = [tiles[i:i + per] for i in range(0, len(tiles), per)]
    width = max(sum(t.width for t in r) + 16 * (len(r) + 1) for r in rows)
    height = sum(max(t.height for t in r) + 16 for r in rows) + 16
    sheet = Image.new("RGBA", (width, height), (52, 34, 30, 255))
    y = 16
    for r in rows:
        x = 16
        for t in r:
            sheet.alpha_composite(t, (x, y))
            x += t.width + 16
        y += max(t.height for t in r) + 16
    sheet.convert("RGB").save(folder / "sheet.png")
    print(f"wrote {folder / 'sheet.png'}")
