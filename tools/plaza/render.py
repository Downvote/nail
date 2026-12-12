#!/usr/bin/env python3
"""Review pictures of the plaza (build.py --render DIR), through
tools/courtyard/preview.cjs: the environment and the props in the plaza
atlas as the game shows them, the glowing balls, the water, and the
sixteen lamps nearest each view's middle. An offline approximation of
Roblox's renderer, not a screenshot."""

from __future__ import annotations

import json
import subprocess
from pathlib import Path

import numpy as np

import kit_props
import plaza_skin
from kit import apply

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]

GLOW_COLOURS = {"lamp": "#FFD9A0", "stud": "#FFD27A", "ember": "#FF8A2A", "violet": "#C9A0FF",
                "lightTile": "#FFE2A6"}
WATER = np.array([0.47, 0.78, 0.94])

VIEWS = {
    # like the reference: from above the south road, looking north over the square
    "aerial": dict(eye=[0.0, 250.0, 400.0], look=[0.0, 0.0, -40.0], fovy=55.0, w=1800, h=1013, far=3000,
                   fog={"start": 420, "density": 0.0012}),
    # the whole map from high above the meadow: the mountains all round
    "overview": dict(eye=[0.0, 1300.0, 1400.0], look=[0.0, 0.0, -100.0], fovy=50.0, w=1800, h=1013, far=4200,
                     fog={"start": 3800, "density": 0.0}),
    "entrance": dict(eye=[0.0, 7.5, 176.0], look=[0.0, 4.0, 110.0], fovy=60.0, w=1600, h=900),
    # the ring of water round the statue, from the south bridge's ramp
    "ring": dict(eye=[0.0, 22.0, 78.0], look=[0.0, 0.0, 18.0], fovy=60.0, w=1600, h=900),
    # an inner stall's open front, toward the middle
    "stall": dict(eye=[82.0, 7.0, 12.0], look=[118.0, 4.0, 0.0], fovy=58.0, w=1600, h=900),
    "outer": dict(eye=[184.0, 7.0, 14.0], look=[222.0, 4.0, 0.0], fovy=58.0, w=1600, h=900),
    # down a walk between the rows: archways, gardens, benches, lamps, bunting
    "walk": dict(eye=[14.0, 5.5, 50.0], look=[270.0, 2.0, 56.0], fovy=58.0, w=1600, h=900),
    # down a lane between the columns
    "lane": dict(eye=[175.0, 6.0, 150.0], look=[175.0, 2.0, -60.0], fovy=58.0, w=1600, h=900),
    # gardens close up
    "parterre": dict(eye=[30.0, 16.0, -48.0], look=[55.0, 0.0, -84.0], fovy=60.0, w=1600, h=900),
    "market": dict(eye=[55.0, 16.0, 40.0], look=[55.0, 0.0, 84.0], fovy=60.0, w=1600, h=900),
    "yard": dict(eye=[150.0, 22.0, -56.0], look=[150.0, 0.0, -112.0], fovy=60.0, w=1600, h=900),
    # the falls down the north cliffs into their pool
    "falls": dict(eye=[110.0, 26.0, -120.0], look=[153.0, 22.0, -200.0], fovy=62.0, w=1600, h=900),
    "statue": dict(eye=[14.0, 8.0, 30.0], look=[0.0, 7.0, 0.0], fovy=55.0, w=1600, h=900),
    "gate": dict(eye=[0.0, 10.0, -120.0], look=[0.0, 12.0, -190.0], fovy=58.0, w=1600, h=900),
    "valley": dict(eye=[0.0, 9.0, -200.0], look=[0.0, 14.0, -420.0], fovy=60.0, w=1600, h=900),
    "lakeup": dict(eye=[0.0, 110.0, -400.0], look=[0.0, 10.0, -520.0], fovy=62.0, w=1600, h=900),
    "lake": dict(eye=[40.0, 8.0, -440.0], look=[0.0, 24.0, -594.0], fovy=62.0, w=1600, h=900),
    "meadow": dict(eye=[-30.0, 0.0, 200.0], look=[140.0, -8.0, 330.0], fovy=60.0, w=1600, h=900),
    # from the square's east edge, out over the cliffs: is there an outside?
    "edge": dict(eye=[290.0, 9.0, 28.0], look=[600.0, 120.0, 28.0], fovy=62.0, w=1600, h=900),
    "north": dict(eye=[200.0, 50.0, -80.0], look=[120.0, 6.0, -170.0], fovy=55.0, w=1600, h=900),
    # straight down on the square: the plan
    "plan": dict(eye=[0.0, 2600.0, 1.0], look=[0.0, 0.0, 0.0], fovy=9.5, w=1800, h=1200, near=2000.0, far=3000,
                 fog={"start": 2900, "density": 0.0}),
}


def hex3(h: str) -> np.ndarray:
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)])


def sphere(c, r: float, seg: int = 10) -> tuple[np.ndarray, np.ndarray]:
    th = np.linspace(0, np.pi, seg // 2 + 1)
    ph = np.linspace(0, 2 * np.pi, seg + 1)
    tris = []
    for i in range(len(th) - 1):
        for j in range(seg):
            a = [(th[i], ph[j]), (th[i + 1], ph[j]), (th[i + 1], ph[j + 1]), (th[i], ph[j + 1])]
            q = [np.array([np.sin(t) * np.cos(p), np.cos(t), np.sin(t) * np.sin(p)]) for t, p in a]
            tris += [[q[0], q[1], q[2]], [q[0], q[2], q[3]]]
    n = np.array(tris)
    return np.asarray(c) + n * r, n


def box_tris(m: np.ndarray, size) -> tuple[np.ndarray, np.ndarray]:
    h = np.asarray(size, float) / 2
    out, nrm = [], []
    for a in range(3):
        for s in (-1, 1):
            b, d = (a + 1) % 3, (a + 2) % 3
            q = np.zeros((4, 3))
            q[:, a] = s * h[a]
            q[:, b] = [-h[b], h[b], h[b], -h[b]]
            q[:, d] = [-h[d], -h[d], h[d], h[d]]
            n = np.zeros(3)
            n[a] = s
            w = apply(m, q)
            nw = m[:3, :3] @ n
            out += [[w[0], w[1], w[2]], [w[0], w[2], w[3]]]
            nrm += [[nw] * 3] * 2
    return np.array(out), np.array(nrm)


def rows_of(p, n, c, g, uv) -> np.ndarray:
    k = len(p)
    c = np.broadcast_to(np.asarray(c, float), (k, 3, 3)) if np.ndim(c) < 3 else c
    g = np.full((k, 3, 1), float(g))
    uv = np.broadcast_to(np.asarray(uv, float), (k, 3, 2))
    return np.concatenate([p, n, c, g, uv], axis=2).astype(np.float32)


def both_atlases(out: Path) -> Path:
    """The environment's atlas and the props' side by side, as one picture
    for the previewer (the environment's UVs on its left half, the props'
    on its right: on_left / on_right)."""
    import cv2

    env = cv2.imread(str(plaza_skin.ENV_ATLAS), cv2.IMREAD_COLOR)
    props = cv2.imread(str(plaza_skin.ATLAS), cv2.IMREAD_COLOR)
    path = out / "atlases.png"
    cv2.imwrite(str(path), np.concatenate([env, props], axis=1))
    return path


def on_left(uv) -> np.ndarray:
    uv = np.array(uv, float)
    uv[..., 0] *= 0.5
    return uv


def on_right(uv) -> np.ndarray:
    uv = np.array(uv, float)
    uv[..., 0] = 0.5 + uv[..., 0] * 0.5
    return uv


def render(plan, meshes, out: Path, only: list[str] | None = None) -> None:
    out = Path(out)
    out.mkdir(parents=True, exist_ok=True)
    atlas = both_atlases(out)
    white = on_right(plaza_skin.white_uv())
    rows = []
    for _, tris in meshes:
        n = np.repeat(tris["n"][:, None, :], 3, axis=1)
        rows.append(rows_of(tris["p"], n, tris["c"], 0.0, on_left(tris["uv"])))
    cache: dict[str, dict] = {}
    for pr in plan.props:
        pid = pr["id"]
        if pid not in cache:
            cache[pid], _ = kit_props.prepare(pid)
        tris = cache[pid]
        m = pr["m"]
        k = pr["scale"]
        pw = tris["p"].reshape(-1, 3) * k @ m[:3, :3].T + m[:3, 3]
        nw = np.repeat(tris["n"][:, None, :], 3, axis=1).reshape(-1, 3) @ m[:3, :3].T
        rows.append(rows_of(pw.reshape(-1, 3, 3), nw.reshape(-1, 3, 3), tris["c"], 0.0, on_right(tris["uv"])))
    lights = []
    for g in plan.glows:
        if g["look"] != "hidden":
            p, n = sphere(g["at"], g["d"] / 2)
            rows.append(rows_of(p, n, hex3(GLOW_COLOURS[g["look"]]), 1.0, white))
        if g["light"]:
            lights.append({"pos": g["at"], "range": g["light"]["range"], "color": list(hex3(g["light"]["color"])),
                           "brightness": g["light"]["brightness"]})
    for t in plan.tiles:
        p, n = box_tris(t["m"], t["size"])
        rows.append(rows_of(p, n, hex3(GLOW_COLOURS[t["look"]]), 1.0, white))
        if t["light"]:
            lights.append({"pos": list(t["m"][:3, 3] + [0, 0.5, 0]), "range": t["light"]["range"],
                           "color": list(hex3(t["light"]["color"])), "brightness": t["light"]["brightness"]})
    for w in plan.water:
        p, n = box_tris(w["m"], w["size"])
        rows.append(rows_of(p, n, WATER, 0.0, white))
    np.concatenate(rows).tofile(out / "scene.bin")
    views = []
    for name, v in VIEWS.items():
        if only and name not in only:
            continue
        look = np.array(v["look"])
        near = sorted(lights, key=lambda l: np.linalg.norm(np.array(l["pos"]) - look))[:16]
        span = float(np.linalg.norm(np.array(v["eye"]) - look))
        views.append({"far": 900, "fog": {"start": 120, "density": 0.0025}, **v, "file": f"{name}.png",
                      "lights": near, "shadow": {"centre": list(look), "half": max(60.0, span * 0.9)}})
    job = {"data": "scene.bin", "atlas": str(atlas), "lights": [], "views": views}
    (out / "job.json").write_text(json.dumps(job))
    subprocess.run(["node", str(ROOT / "tools" / "courtyard" / "preview.cjs"), str(out / "job.json")], check=True)
    print(f"rendered {', '.join(v["file"] for v in views)} to {out}")
