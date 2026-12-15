#!/usr/bin/env python3
"""Review pictures of the shop's models (models.py --preview DIR), drawn by
tools/shop/viewport.cjs the way the game's ViewportFrames show them
(Client.ShopModels): the same light, the same colours and see-through
parts, the same camera fitted to the same bounds. The icons on a see-through
background, and a sheet of them on the menus' dark brown.

The look constants here mirror Client.ShopModels; keep the two in step.
"""

from __future__ import annotations

import json
import subprocess
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
ATLAS = ROOT / "tools" / "plaza" / "atlas.png"

# Client.ShopModels' look
AMBIENT = np.array([150, 140, 134]) / 255
LIGHT = np.array([255, 243, 226]) / 255
LIGHT_DIR = np.array([0.55, -1.0, -0.7])
GLASS = {"color": "#DDF2FF", "transparency": 0.7}
SHINE = {"color": "#FFFFFF", "transparency": 0.2}
FOV = 30.0
# from where each icon is seen (toward the model's middle)
VIEW = {"potion": np.array([0.0, 0.3, 1.0]), "pack": np.array([-0.32, 0.62, 1.0])}

POTION = ("PotionCork", "PotionLiquid", "PotionGlass", "PotionShine")


def rgb(h: str) -> np.ndarray:
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)])


def euler(turn) -> np.ndarray:
    """CFrame.fromEulerAnglesXYZ in degrees, as a 3x3."""
    rx, ry, rz = np.radians(turn)
    cx, sx, cy, sy, cz, sz = np.cos(rx), np.sin(rx), np.cos(ry), np.sin(ry), np.cos(rz), np.sin(rz)
    X = np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]])
    Y = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
    Z = np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]])
    return X @ Y @ Z


def look(part: str, liquid: np.ndarray) -> tuple[np.ndarray, float, bool]:
    """A part's colour, transparency and whether it wears the atlas."""
    if part == "PotionLiquid":
        return liquid, 0.0, False
    if part == "PotionGlass":
        return rgb(GLASS["color"]), GLASS["transparency"], False
    if part == "PotionShine":
        return rgb(SHINE["color"]), SHINE["transparency"], False
    return np.ones(3), 0.0, True


def corners(tris: np.ndarray, m: np.ndarray, at: np.ndarray, scale: float, colour: np.ndarray, alpha: float,
            textured: bool) -> np.ndarray:
    p = tris["p"].reshape(-1, 3) * scale @ m.T + at
    n = tris["vn"].reshape(-1, 3) @ m.T
    c = tris["c"].reshape(-1, 3) * colour
    k = len(p)
    uv = tris["uv"].reshape(-1, 2)
    return np.concatenate([p, n, c, np.full((k, 1), alpha), np.full((k, 1), 1.0 if textured else 0.0), uv],
                          axis=1).astype(np.float32)


def icon(meshes: dict, info: dict, which: str, liquid: str = "#5FD16B") -> tuple[list, np.ndarray, np.ndarray]:
    """The pieces an icon shows: (part, rows, centre, transparency), and its bounds."""
    offs = {p["name"]: np.array(p["offset"]) for p in info["parts"]}
    pieces = []

    def potion(at, turn, scale, colour):
        m = euler(turn)
        for name in POTION:
            c, t, tx = look(name, colour)
            rows = corners(meshes[name], m, np.asarray(at, float), scale, c, 1 - t, tx)
            pieces.append((name, rows, t))

    if which == "potion":
        potion([0, 0, 0], [0, 0, 0], 1.0, rgb(liquid))
    else:
        base = meshes[which].copy()
        base["p"] = base["p"] - offs[which]
        pieces.append((which, corners(base, np.eye(3), np.zeros(3), 1.0, np.ones(3), 1.0, True), 0.0))
        for pt in info["potions"][which]:
            potion(pt["at"], pt["turn"], pt["scale"], rgb(info["colours"][pt["kind"]]))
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


def draw(folder: Path, meshes: dict, info: dict) -> None:
    from PIL import Image

    folder.mkdir(parents=True, exist_ok=True)
    views = []
    jobs = [("potion_luck", "potion", "#5FD16B", 0.7), ("potion_power", "potion", "#FF7A45", 0.7),
            ("potion_control", "potion", "#5AA8FF", 0.7), ("potion_overdrive", "potion", "#FF4D6D", 0.7),
            ("potion_midas", "potion", "#FFD34D", 0.7), ("potion_steady", "potion", "#B6A6AA", 0.7),
            ("starter", "StarterPack", "", 1.15), ("forger", "ForgerBundle", "", 1.15)]
    for name, which, liquid, aspect in jobs:
        pieces, lo, hi = icon(meshes, info, which, liquid or "#5FD16B")
        toward = VIEW["potion" if which == "potion" else "pack"]
        eye, centre = frame(lo, hi, toward, aspect)
        opaque = [r for _, r, t in pieces if t == 0]
        clear = sorted([(np.linalg.norm(r[:, :3].mean(0) - eye), r) for _, r, t in pieces if t > 0],
                       key=lambda x: -x[0])
        rows = np.concatenate(opaque + [r for _, r in clear])
        rows.tofile(folder / f"{name}.bin")
        h = 512
        views.append({"file": f"{name}.png", "data": f"{name}.bin", "opaque": int(sum(len(r) for r in opaque)),
                      "w": int(h * aspect), "h": h, "eye": eye.tolist(), "look": centre.tolist(), "fovy": FOV})
    job = {"atlas": str(ATLAS), "ambient": AMBIENT.tolist(), "light": LIGHT.tolist(), "dir": LIGHT_DIR.tolist(),
           "views": views}
    (folder / "job.json").write_text(json.dumps(job))
    subprocess.run(["node", str(HERE / "viewport.cjs"), str(folder / "job.json")], check=True)
    # a sheet on the menus' brown
    tiles = [Image.open(folder / v["file"]).convert("RGBA") for v in views]
    width = sum(t.width for t in tiles) + 20 * (len(tiles) + 1)
    sheet = Image.new("RGBA", (width, 552), (52, 34, 30, 255))
    x = 20
    for t in tiles:
        sheet.alpha_composite(t, (x, 20))
        x += t.width + 20
    sheet.convert("RGB").save(folder / "sheet.png")
    for v in views:
        (folder / v["data"]).unlink()
    print(f"wrote {folder / 'sheet.png'}")
