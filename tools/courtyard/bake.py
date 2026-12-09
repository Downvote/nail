"""Light baked into the courtyard's corner colours, fitted to the painted
reference (reference/painted.png) as the bench camera sees it.

How it works:
1. Every corner of every solid face is a sample. bake.cjs (headless
   Chromium) works out what each sample sees: for each of DIRS directions
   over the sphere, how much of the sky that way is open, and for each lamp
   whether the lamp reaches it. It also renders the bench camera's view as
   triangle ids and barycentric weights, so every pixel of the reference
   is tied to the corners it is painted from.
2. fit.py fits a small light model to the reference's pixels: a sky (its
   zenith and horizon colours), light bounced off what blocks the sky, a
   soft sun, the lamps and the forge, and the haze of distance; per
   material family a colour correction.
3. The fitted light, divided by the exposure the game puts back
   (lighting.json), becomes each corner's colour: export.py writes it into
   the FBX in place of the plain shading.

Usage (from the repository root; slow: a few minutes on the CPU renderer):
    python3 tools/courtyard/bake.py WORKDIR          visibility + fit
    python3 tools/courtyard/bake.py WORKDIR --look   and pictures of the result
WORKDIR keeps the visibility between runs (it is only redone when the
geometry changes) and gets baked.npy, which export.py --baked reads.

Needs numpy, node and Playwright's Chromium.
"""

from __future__ import annotations

import hashlib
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

DIRS = 256  # directions over the whole sphere
OFFSET = 0.06  # studs a sample sits off its face


def fibonacci(n: int) -> np.ndarray:
    """n unit directions spread evenly over the sphere."""
    i = np.arange(n) + 0.5
    y = 1 - 2 * i / n
    r = np.sqrt(1 - y * y)
    phi = np.pi * (3 - np.sqrt(5)) * i
    return np.column_stack([r * np.cos(phi), y, r * np.sin(phi)])


class Geometry:
    """The scene's triangles, flattened in part order (the order export.py
    writes them), and the samples their solid corners share."""

    def __init__(self, scene: kit.Scene):
        ps, cs, uvs, parts, glow = [], [], [], [], []
        for k, part in enumerate(scene.parts.values()):
            p, c = part.arrays()
            if not len(p):
                continue
            ps.append(p.astype(np.float64))
            cs.append(c.astype(np.float64))
            uvs.append(part.uvs().astype(np.float64))
            parts.append(np.full(len(p), k))
            glow.append(np.full(len(p), part.kind == "Glow"))
        self.names = [part.name for part in scene.parts.values()]
        self.glow_colour = {part.name: part.glow for part in scene.parts.values() if part.glow is not None}
        self.p = np.concatenate(ps)
        self.colour = np.concatenate(cs)
        self.grey = self.colour[..., 0]  # a solid face's corners are greys (R = G = B)
        self.uv = np.concatenate(uvs)
        self.part = np.concatenate(parts)
        self.glow = np.concatenate(glow)
        self.n = kit.normals(self.p)
        self.lights = scene.lights
        # each triangle's material: the atlas cell its UVs sit in
        centre = self.uv.mean(axis=1)
        cell = (np.clip(centre[:, 0] * skin.GRID, 0, skin.GRID - 1).astype(int)
                + skin.GRID * np.clip((1 - centre[:, 1]) * skin.GRID, 0, skin.GRID - 1).astype(int))
        owner = np.empty(skin.GRID * skin.GRID, dtype=object)
        owner[:] = "white"
        for name, n in skin.CELLS:
            owner[skin.START[name]:skin.START[name] + n] = name
        self.material = owner[cell]
        # samples: solid corners, one per place and facing
        solid = ~self.glow
        corners = self.p[solid].reshape(-1, 3)
        facing = np.repeat(self.n[solid], 3, axis=0)
        key = np.column_stack([np.round(corners * 1000), np.round(facing * 50)]).astype(np.int64)
        _, first, inverse = np.unique(key, axis=0, return_index=True, return_inverse=True)
        self.sample_p = corners[first]
        self.sample_n = facing[first]
        self.corner = np.full((len(self.p), 3), -1, np.int64)
        self.corner[solid] = inverse.reshape(-1, 3)

    def digest(self) -> str:
        h = hashlib.sha256()
        for a in (self.p.astype(np.float32), self.sample_p.astype(np.float32), self.sample_n.astype(np.float32)):
            h.update(a.tobytes())
        h.update(json.dumps(self.lights, sort_keys=True).encode())
        h.update(str(DIRS).encode())
        return h.hexdigest()[:16]


def bench_camera() -> dict:
    import look

    v = look.VIEWS["bench"]
    return {"eye": [float(x) for x in v["eye"]], "look": [float(x) for x in v["look"]],
            "fovy": float(v["fovy"]), "w": int(v["w"]), "h": int(v["h"]), "crop": v["crop"]}


def visibility(geo: Geometry, work: Path) -> dict:
    """Runs bake.cjs (or reuses its last results for the same geometry):
    sky visibility per sample and direction (S, DIRS), lamp visibility per
    sample and lamp (S, L), and the bench camera's triangle ids and
    barycentric weights, cropped to the reference."""
    work.mkdir(parents=True, exist_ok=True)
    tag = geo.digest()
    cache = work / f"vis-{tag}.npz"
    cam = bench_camera()
    if not cache.exists():
        dirs = fibonacci(DIRS)
        occ = geo.p[~geo.glow].astype(np.float32)
        occ.tofile(work / "tris.bin")
        np.column_stack([geo.sample_p, geo.sample_n]).astype(np.float32).tofile(work / "samples.bin")
        everything = geo.p.reshape(-1, 3)
        lo, hi = everything.min(0), everything.max(0)
        centre = (lo + hi) / 2
        radius = float(np.linalg.norm(hi - lo) / 2) + 1.0
        job = {"tris": "tris.bin", "samples": "samples.bin", "out": "vis.bin",
               "dirs": dirs.tolist(), "lamps": [light["pos"] for light in geo.lights],
               "centre": centre.tolist(), "radius": radius,
               "camera": {k: cam[k] for k in ("eye", "look", "fovy", "w", "h")}}
        (work / "bake-job.json").write_text(json.dumps(job))
        print(f"baking {len(geo.sample_p)} samples, {len(occ)} occluding triangles, "
              f"{DIRS} directions, {len(geo.lights)} lamps")
        subprocess.run(["node", str(HERE / "bake.cjs"), str(work / "bake-job.json")], check=True)
        ns, nl = len(geo.sample_p), len(geo.lights)
        raw = np.fromfile(work / "vis.bin", np.uint8).reshape(ns, DIRS + nl)
        ids = np.fromfile(work / "camera_id.bin", np.uint8).reshape(cam["h"], cam["w"], 4)
        tri_ids = ids.astype(np.int64) @ np.array([1, 256, 65536, 16777216]) - 1
        bary = np.fromfile(work / "camera_bary.bin", np.uint8).reshape(cam["h"], cam["w"], 4)[..., :3]
        top, h = cam["crop"]
        np.savez_compressed(cache, sky=raw[:, :DIRS], lamp=raw[:, DIRS:], dirs=dirs,
                            ids=tri_ids[top:top + h], bary=bary[top:top + h])
        for name in ("tris.bin", "samples.bin", "vis.bin", "camera_id.bin", "camera_bary.bin"):
            (work / name).unlink()
    z = np.load(cache)
    # ids index the occluders (solid triangles in order): back to all triangles
    solid_index = np.flatnonzero(~geo.glow)
    ids = z["ids"]
    tri = np.where(ids >= 0, solid_index[np.clip(ids, 0, len(solid_index) - 1)], -1)
    return {"sky": z["sky"].astype(np.float32) / 255, "lamp": z["lamp"].astype(np.float32) / 255,
            "dirs": z["dirs"], "tri": tri, "bary": z["bary"].astype(np.float32) / 255}


def main() -> None:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if len(args) != 1:
        raise SystemExit(__doc__)
    work = Path(args[0])
    scene = build.courtyard()
    geo = Geometry(scene)
    vis = visibility(geo, work)
    import fit

    result = fit.fit(geo, vis, work)
    np.save(work / "baked.npy", result["corners"])
    result["lighting"]["geometry"] = geo.digest()  # export.py checks it
    if "--look" in sys.argv:
        result["lighting"]["benchError"] = fit.pictures(geo, vis, result, work)
    (HERE / "lighting.json").write_text(json.dumps(result["lighting"], indent=1) + "\n")


if __name__ == "__main__":
    main()
