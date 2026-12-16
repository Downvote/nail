#!/usr/bin/env python3
"""Review pictures of the wheel's model (wheel.py --preview DIR), drawn by
tools/shop/viewport.cjs the way the game's ViewportFrame shows it
(Screens.WheelPage): the same light as the shop's icons, the camera
straight in front as wheel.py's VIEW frames it (so the face stays a true
circle and the UI's labels sit on it), that view cut down to what a
screen shows of it, and a turned view to see its depth.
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
    """The front view exactly as the game frames it (wheel.py's VIEW: a tall
    frame, the legs running on far below the wheel), the same cut down to
    the wheel and the stand down to about where a 16:9 screen ends, and a
    turned view."""
    folder.mkdir(parents=True, exist_ok=True)
    data = np.concatenate([rows(t) for t in meshes.values()])
    data.tofile(folder / "wheel.bin")
    fov, y, half = view["fov"], view["y"], view["half"]
    dist = half / np.tan(np.radians(fov / 2))
    per = 90  # px a stud on the face's plane, as on the game's reference screen
    h = int(round(2 * half * per))
    w = int(round(2 * view["halfWidth"] * per))
    # turned: from the right and a little above, framing the wheel and the
    # top of the stand
    look = np.array([0.0, -1.6, 0.0])
    turned = np.array([np.sin(np.radians(-28)), 0.18, np.cos(np.radians(-28))]) * dist
    tfov = float(2 * np.degrees(np.arctan(6.6 / dist)))
    views = [
        {"file": "wheel_front.png", "data": "wheel.bin", "opaque": int(len(data)), "w": w, "h": h,
         "eye": [0.0, y, float(dist)], "look": [0.0, y, 0.0], "fovy": fov},
        {"file": "wheel_turned.png", "data": "wheel.bin", "opaque": int(len(data)), "w": 1000, "h": 1000,
         "eye": (turned + look).tolist(), "look": look.tolist(), "fovy": tfov},
    ]
    job = {"atlas": str(ATLAS), "ambient": AMBIENT.tolist(), "light": LIGHT.tolist(), "dir": LIGHT_DIR.tolist(),
           "views": views}
    (folder / "job.json").write_text(json.dumps(job))
    subprocess.run(["/opt/node22/bin/node", str(VIEWPORT), str(folder / "job.json")], check=True)
    (folder / "wheel.bin").unlink()
    # the cut: from just over the pointer down to 6.2 studs below the hub
    # (a 16:9 screen's bottom edge is about 5.7 below it)
    from PIL import Image

    def row(at: float) -> int:
        return int(round(h / 2 - (at - y) * per))

    with Image.open(folder / "wheel_front.png") as full:
        full.crop((0, row(4.7), w, row(-6.2))).save(folder / "wheel_front_cut.png")
    print(f"wrote {folder / 'wheel_front.png'}, {folder / 'wheel_front_cut.png'} and {folder / 'wheel_turned.png'}")
