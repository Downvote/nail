#!/usr/bin/env python3
"""Review pictures of the wheel's model (wheel.py --preview DIR), drawn by
tools/shop/viewport.cjs the way the game's ViewportFrame shows it
(Screens.WheelPage): the same light as the shop's icons, the camera
straight in front as wheel.py's VIEW frames it (so the face stays a true
circle and the UI's labels sit on it), and a turned view to see its depth.
"""

from __future__ import annotations

import json
import subprocess
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
ATLAS = HERE / "wheel_atlas.png"
VIEWPORT = ROOT / "tools" / "shop" / "viewport.cjs"

# Client.ShopModels' light, which the wheel page uses too
AMBIENT = np.array([150, 140, 134]) / 255
LIGHT = np.array([255, 243, 226]) / 255
LIGHT_DIR = np.array([0.55, -1.0, -0.7])


def rows(tris: np.ndarray) -> np.ndarray:
    p = tris["p"].reshape(-1, 3)
    n = tris["vn"].reshape(-1, 3)
    c = tris["c"].reshape(-1, 3)
    k = len(p)
    uv = tris["uv"].reshape(-1, 2)
    return np.concatenate([p, n, c, np.ones((k, 1)), np.ones((k, 1)), uv], axis=1).astype(np.float32)


def draw(folder: Path, meshes: dict, view: dict) -> None:
    """The front view exactly as the game frames it (wheel.py's VIEW), and
    a turned one."""
    folder.mkdir(parents=True, exist_ok=True)
    data = np.concatenate([rows(t) for t in meshes.values()])
    data.tofile(folder / "wheel.bin")
    fov, y, half = view["fov"], view["y"], view["half"]
    dist = half / np.tan(np.radians(fov / 2))
    h = 1000
    w = int(round(h * view["halfWidth"] / half))
    turned = np.array([np.sin(np.radians(-28)), 0.18, np.cos(np.radians(-28))]) * dist
    views = [
        {"file": "wheel_front.png", "data": "wheel.bin", "opaque": int(len(data)), "w": w, "h": h,
         "eye": [0.0, y, float(dist)], "look": [0.0, y, 0.0], "fovy": fov},
        {"file": "wheel_turned.png", "data": "wheel.bin", "opaque": int(len(data)), "w": w, "h": h,
         "eye": (turned + [0, y, 0]).tolist(), "look": [0.0, y, 0.0], "fovy": fov},
    ]
    job = {"atlas": str(ATLAS), "ambient": AMBIENT.tolist(), "light": LIGHT.tolist(), "dir": LIGHT_DIR.tolist(),
           "views": views}
    (folder / "job.json").write_text(json.dumps(job))
    subprocess.run(["/opt/node22/bin/node", str(VIEWPORT), str(folder / "job.json")], check=True)
    (folder / "wheel.bin").unlink()
    print(f"wrote {folder / 'wheel_front.png'} and {folder / 'wheel_turned.png'}")
