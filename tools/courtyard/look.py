"""Pictures of the courtyard for checking it by eye: writes the preview data
and runs preview.cjs (headless Chromium) for the bench camera and a few
other views. The bench view is cropped to the reference strip so the two
can be laid side by side.

Usage (from the repository root):
    python3 tools/courtyard/look.py OUTDIR [view ...]
Views: bench, game (the bench camera on a 16:9 screen), menu, high, left,
right, top. Default: bench, game and high.
"""

from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import build  # noqa: E402
import kit  # noqa: E402
import skin  # noqa: E402

NAIL = np.array([0.0, 2.42, 0.0])
EYE = NAIL + np.array([0.0, 2.27, 12.1])
F, CX, CY, SW, SH = 1009.0, 812.0, 196.0, 1624, 484

VIEWS = {
    # the reference strip: level, horizon at row CY of 484
    "bench": dict(eye=EYE, look=EYE + [0, 0, -1], fovy=float(2 * np.degrees(np.arctan(288 / F))),
                  w=SW, h=576, crop=[288 - int(CY), SH]),
    "game": dict(eye=EYE, look=EYE + [0, 0, -1],
                 fovy=float(2 * np.degrees(np.arctan((812 / 1009) / (16 / 9)))), w=1600, h=900),
    "menu": dict(eye=NAIL + [-4.4, 2.8, 14.5], look=NAIL + [-2.8, 0.9, 0], fovy=46.0, w=1600, h=900),
    "high": dict(eye=[34.0, 30.0, 30.0], look=[0.0, 2.0, -12.0], fovy=50.0, w=1600, h=900),
    "left": dict(eye=[-30.0, 18.0, 22.0], look=[-8.0, 4.0, -14.0], fovy=55.0, w=1600, h=900),
    "right": dict(eye=[30.0, 14.0, 20.0], look=[10.0, 4.0, -14.0], fovy=55.0, w=1600, h=900),
    "top": dict(eye=[0.0, 95.0, -8.0], look=[0.0, 0.0, -8.01], fovy=55.0, w=1200, h=1200),
    "back": dict(eye=[6.0, 16.0, -62.0], look=[0.0, 4.0, -10.0], fovy=50.0, w=1600, h=900),
}


def write_bin(scene: kit.Scene, path: Path) -> None:
    rows = []
    for part in scene.parts.values():
        p, c = part.arrays()
        if not len(p):
            continue
        p, c = build.finish(p, c, part.kind)
        if part.glow is not None:
            c = c * part.glow
        n = np.repeat(kit.normals(p.astype(np.float64))[:, None, :], 3, axis=1)
        g = np.full((len(p), 3, 1), 1.0 if part.kind == "Glow" else 0.0)
        rows.append(np.concatenate([p, n, c, g, part.uvs()], axis=2).astype(np.float32))
    np.concatenate(rows).tofile(path)


def main() -> None:
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    names = sys.argv[2:] or ["bench", "game", "high"]
    scene = build.courtyard()
    print(f"{scene.triangles()} triangles in {len(scene.parts)} parts")
    write_bin(scene, out / "scene.bin")
    views = []
    for name in names:
        v = dict(VIEWS[name])
        v["file"] = f"{name}.png"
        v["eye"] = [float(x) for x in v["eye"]]
        v["look"] = [float(x) for x in v["look"]]
        views.append(v)
    job = {"data": "scene.bin", "atlas": str(skin.ATLAS), "lights": scene.lights, "views": views}
    (out / "job.json").write_text(json.dumps(job))
    subprocess.run(["node", str(HERE / "preview.cjs"), str(out / "job.json")], check=True)
    import cv2

    for v in views:
        if "crop" in v:
            img = cv2.imread(str(out / v["file"]))
            top, h = v["crop"]
            cv2.imwrite(str(out / v["file"]), img[top:top + h])
    ref = HERE / "reference" / "painted.png"
    if "bench" in names and ref.exists():
        a = cv2.imread(str(ref))
        b = cv2.imread(str(out / "bench.png"))
        cv2.imwrite(str(out / "compare.png"), np.vstack([a, b]))


if __name__ == "__main__":
    main()
