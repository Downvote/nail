#!/usr/bin/env python3
"""The courtyard dressed for Christmas (request: "make the workshop
christmas themed", "add christmas decor and add snow on top of the roof"):
snow (snow.py) and decorations (decor.py), standing in the station's frame
over the uploaded courtyard, which stays as it is.

As with the courtyard, there are two copies of every mesh, one uploaded
model: the plain one for the place's own live light, whose corner colours
only shade the hollows, and one ending in "Baked" with the look of that
light at the highest graphics in its corner colours, for lower graphics,
where the client shows the courtyard in an even light (tools/courtyard/
future.py works the light out; the courtyard itself shades the set, and
the set shades itself). The glowing meshes (bulbs, the star) are Neon in
their colour and need no second copy.

    python3 tools/christmas/christmas.py --quick WORKDIR OUTDIR    no light worked out; pictures only
    python3 tools/christmas/christmas.py WORKDIR [OUTDIR [COURTYARD]]
        the whole thing (its visibility kept in WORKDIR), and pictures in OUTDIR as the game
        shows it at the highest graphics (max-*.png) and at lower ones (baked-*.png);
        COURTYARD: tools/courtyard/future.py's WORKDIR, if it is still there

Writes tools/christmas/out/: christmas.fbx, christmas.json,
ChristmasDecor.png, ChristmasSnow.png and ChristmasFlake.png (what falls).

Needs numpy, scipy, Pillow, OpenCV, node and Playwright's Chromium.
"""

from __future__ import annotations

import hashlib
import json
import pickle
import subprocess
import sys
import time
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
for p in (HERE, ROOT / "tools" / "stall", ROOT / "tools" / "courtyard"):
    sys.path.insert(0, str(p))

import build as courtyard_build  # noqa: E402
import fbx  # noqa: E402
import kit  # noqa: E402
import skin  # noqa: E402
import stallbake  # noqa: E402

import decor  # noqa: E402
import snow  # noqa: E402

OUT = HERE / "out"
ATLAS = 2048
SNOW_SIZE = 512
BAKED = "Baked"
SHADE_LIFT = 0.12  # light added to the baked copy's decorations where there is next to none


# ---------------------------------------------------------------- what stands where


class Tops:
    """The courtyard's upward faces, to lay snow exactly on what is there."""

    def __init__(self, scene: kit.Scene):
        ps = [part.arrays()[0] for part in scene.parts.values() if len(part.arrays()[0])]
        p = np.concatenate(ps).astype(float)
        n = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
        up = n[:, 1] > 0.5 * np.linalg.norm(n, axis=1)
        self.p = p[up]

    def at(self, x: float, z: float, below: float = 1e9) -> float:
        a, b, c = (self.p[:, k][:, [0, 2]] for k in range(3))
        q = np.array([x, z])

        def side(u, v):
            return (v[:, 0] - u[:, 0]) * (q[1] - u[:, 1]) - (v[:, 1] - u[:, 1]) * (q[0] - u[:, 0])

        s0, s1, s2 = side(a, b), side(b, c), side(c, a)
        hit = ((s0 >= 0) & (s1 >= 0) & (s2 >= 0)) | ((s0 <= 0) & (s1 <= 0) & (s2 <= 0))
        t = self.p[hit]
        area = s0[hit] + s1[hit] + s2[hit]
        ok = np.abs(area) > 1e-9
        t, area = t[ok], area[ok]
        w2, w0, w1 = s0[hit][ok] / area, s1[hit][ok] / area, s2[hit][ok] / area
        y = w0 * t[:, 0, 1] + w1 * t[:, 1, 1] + w2 * t[:, 2, 1]
        y = y[y < below]
        return float(y.max()) if len(y) else 0.0


def snows(tops: Tops) -> dict[str, snow.Shell]:
    roofs, caps, ground = snow.Shell(), snow.Shell(), snow.Shell()
    for x0, x1, seed in ((-30.0, -7.6, 3), (30.0, 7.4, 8)):
        lip = snow.roof(roofs, x0, x1, seed)
        snow.icicles(roofs, lip, seed + 40)

    def on(x, z, w, d, h, seed, below=1e9, **more):
        y = tops.at(x, z, below)
        snow.cap(caps, x, y - 0.03, z, w, d, h, seed, **more)

    # the gate: both beams, the outer posts and their arms
    on(0.9, -33.0, 11.6, 1.0, 0.42, 1, 7.6)
    on(0.8, -33.0, 15.8, 1.1, 0.5, 2, 9.0)
    for x, arm in ((-7.9, -10.3), (9.5, 11.9)):
        on(x, -33.0, 1.6, 1.6, 0.55, 3 + int(x), 14)
        on(arm, -33.0, 3.4, 0.8, 0.34, 9 + int(x), 11.6)
    # the low walls: at the back, across the field, behind you
    for x0, x1, z, d, h, seed in ((-31.5, -3.7, -34.45, 1.0, 0.34, 11), (5.5, 31.5, -34.45, 1.0, 0.34, 12),
                                  (-31.5, 31.5, -43.6, 1.3, 0.4, 13), (-29.8, -4.2, 17.0, 1.0, 0.3, 14),
                                  (4.2, 29.8, 17.0, 1.0, 0.3, 15)):
        on((x0 + x1) / 2, z, x1 - x0, d, h, seed, 2.4, step=0.7)
    # stacks of blocks and crates in the open (none under the halls' roofs)
    for x, z, w, d, h, seed in ((-5.6, -22.8, 3.05, 1.45, 0.4, 21), (-1.05, -22.6, 0.68, 0.68, 0.24, 22),
                                (5.0, -22.8, 2.65, 1.45, 0.42, 23), (1.8, -30.4, 1.5, 1.1, 0.34, 24),
                                (-1.9, -31.0, 1.1, 0.9, 0.3, 25), (-3.3, -19.95, 2.4, 2.1, 0.42, 26),
                                (5.0, -19.2, 2.4, 2.2, 0.36, 27)):
        on(x, z, w, d, h, seed, 4.0)
    # the shoulders of the aisle's stone piers, either side of their posts
    for x, z, half in ((-7.6, 3.5, 0.85), (-7.6, -18.8, 1.05), (7.4, 3.5, 0.85), (7.4, -12.5, 0.9), (7.4, -24.0, 0.9),
                       (-7.9, -33.0, 0.85), (9.5, -33.0, 0.85)):
        inward = 1 if x < 0 else -1
        y = tops.at(x + inward * (half - 0.12), z + half - 0.12, 3.0)
        if y > 0.4:
            snow.cap(caps, x, y - 0.02, z, half * 2, half * 2, 0.34, 50 + int(z), over=0.06, droop=0.1, step=0.3)
    # what lies along the open frames' sills and rails over the aisle
    for x, seed in ((-7.6, 71), (7.4, 72)):
        inward = 1 if x < 0 else -1
        y = tops.at(x + inward * 0.42, -8.0, 8.4)
        snow.cap(caps, x + inward * 0.4, y - 0.02, -8.25, 0.24, 44.2, 0.2, seed, over=0.07, droop=0.2, step=0.42)
        y = tops.at(x, -8.0, 10.4)
        snow.cap(caps, x, y - 0.02, -8.25, 0.24, 44.2, 0.16, seed + 2, over=0.06, droop=0.14, step=0.42)
    # the bushes along the parapet
    for i, x in enumerate((-14.0, -9.0, 9.5, 15.0, 21.0)):
        y = tops.at(x, -42.2, 6)
        snow.cap(caps, x, y - 0.35, -42.2, 1.7, 1.7, 0.6, 80 + i, round_=True, over=0.0, droop=0.3)
    snow.ground(ground, list(decor.FOOT))
    snow.field(ground)
    return {"SnowRoofs": roofs, "SnowCaps": caps, "SnowGround": ground}


# ---------------------------------------------------------------- one list of corners


class Piece:
    def __init__(self, name, sheet, kind, p, n, uv, tone, glow=None):
        self.name, self.sheet, self.kind, self.glow = name, sheet, kind, glow
        self.p, self.n, self.uv, self.tone = p, n, uv, tone


def courtyard(cache: Path) -> kit.Scene:
    """The courtyard as built, kept in `cache` while its sources stay the same."""
    h = hashlib.sha256()
    for f in sorted((ROOT / "tools" / "courtyard").glob("*.py")):
        h.update(f.read_bytes())
    kept = cache / f"courtyard-{h.hexdigest()[:16]}.pickle"
    if kept.exists():
        return pickle.loads(kept.read_bytes())
    scene = courtyard_build.courtyard()
    cache.mkdir(parents=True, exist_ok=True)
    kept.write_bytes(pickle.dumps(scene))
    return scene


def pieces(cache: Path, log=print, ao: int = 64) -> tuple[list[Piece], np.ndarray, kit.Scene]:
    scene = courtyard(cache)
    out: list[Piece] = []
    for name, shell in snows(Tops(scene)).items():
        p, n, uv = shell.arrays()
        out.append(Piece(name, "Snow", "Solid", p, n, uv / snow.TILE, np.ones(p.shape[:2])))
    s = decor.make()
    charts = list(s.charts.values()) + [decor.swatches()]
    baked = stallbake.bake(charts, W=ATLAS, H=ATLAS, gutter=2, ao_dirs=ao, log=log)
    where = {name: baked.uvs[id(c)] for name, c in zip(decor.SWATCHES, charts[-1].charts)}
    by_name: dict[str, list] = {}
    for m in charts[:-1]:
        for c in m.charts:
            t = c.tri
            by_name.setdefault(m.name, []).append((c.p[t], c.n[t], baked.uvs[id(c)][t], np.ones(t.shape)))
    for name, loose in s.loose.items():
        p, n, uv, tone = (np.concatenate(a) for a in (loose.p, loose.n, loose.uv, loose.tone))
        lo = np.array([where[w].min(0) for w in loose.swatch])[:, None]
        hi = np.array([where[w].max(0) for w in loose.swatch])[:, None]
        by_name.setdefault(name, []).append((p, n, lo + (hi - lo) * np.clip(uv, 0.03, 0.97), tone))
    for name, parts in by_name.items():
        p, n, uv, tone = (np.concatenate(a) for a in zip(*parts))
        glow = decor.GLOW.get(name)
        out.append(Piece(name, "Decor", "Glow" if glow else "Solid", p, n, uv, tone, glow))
    for q in out:
        log(f"  {q.name}: {len(q.p)} triangles")
    log(f"  {sum(len(q.p) for q in out)} in all")
    return out, baked.image, scene


# ---------------------------------------------------------------- light


def lit(found: list[Piece], scene: kit.Scene, work: Path) -> None:
    """Works out each solid corner's light (tools/courtyard/future.py), shaded
    by the courtyard and by the set itself: `rest` (linear RGB), `sun` (how much
    of it the corner sees) and `open` (how much of the sky)."""
    import bake
    import future

    bake.DIRS = 128
    geo = bake.Geometry(scene)
    solid = [q for q in found if q.kind == "Solid"]
    mine = np.concatenate([q.p for q in solid])
    normal = np.concatenate([q.n for q in solid]).reshape(-1, 3)
    corners = mine.reshape(-1, 3)
    key = np.column_stack([np.round(corners * 500), np.round(normal * 8)]).astype(np.int64)
    _, first, inverse = np.unique(key, axis=0, return_index=True, return_inverse=True)
    inverse = inverse.reshape(-1)
    geo.p = np.concatenate([geo.p, mine])
    geo.glow = np.concatenate([geo.glow, np.zeros(len(mine), bool)])
    geo.sample_p, geo.sample_n = corners[first], normal[first]
    vis = bake.visibility(geo, work)
    seen = future.sun_seen(geo, work, future.SUN, geo.sample_p, geo.sample_n)
    got = future.light(geo, vis)
    sun = future.sunlight(geo.sample_n, seen, future.SUN)
    total = got["rest"] + sun
    at = 0
    for q in solid:
        k = len(q.p) * 3
        ids = inverse[at:at + k]
        q.light = total[ids].reshape(-1, 3, 3)
        q.rest = got["rest"][ids].reshape(-1, 3, 3)
        q.open = got["outdoor"][ids].reshape(-1, 3)
        at += k


def corner_colours(q: Piece) -> tuple[np.ndarray, np.ndarray]:
    """The live copy's and the baked copy's corner colours."""
    import future

    shade = q.tone * (0.72 + 0.28 * np.clip(q.open, 0, 1) ** 0.7)
    live = np.repeat(np.clip(shade, 0, 1)[..., None], 3, axis=2)
    light = q.light
    if q.sheet == "Decor":
        # what hangs in deep shade still shows its colours a little
        light = light + SHADE_LIFT * np.clip(1 - light.max(-1, keepdims=True) / 0.6, 0, 1)
    lin = future.lin(shade)[..., None] * light / future.EXPOSURE
    lin /= np.maximum(lin.max(-1, keepdims=True), 1.0)
    return live.astype(np.float32), future.srgb(lin).astype(np.float32)


# ---------------------------------------------------------------- pictures


VIEWS = {
    "roofs": dict(eye=[0.0, 26.0, 26.0], look=[0.0, 7.0, -12.0], fovy=55.0, w=1600, h=900),
    "tree": dict(eye=[1.0, 5.2, -2.0], look=[4.4, 4.0, -15.3], fovy=42.0, w=1200, h=1000),
    "snowman": dict(eye=[-3.0, 3.6, -5.0], look=[-4.9, 2.4, -13.6], fovy=36.0, w=1000, h=1000),
    "forge": dict(eye=[-7.5, 4.6, -4.0], look=[-12.6, 2.6, -13.0], fovy=45.0, w=1200, h=900),
    "sack": dict(eye=[5.5, 4.4, -1.5], look=[9.6, 2.2, -11.5], fovy=42.0, w=1200, h=900),
    "gate": dict(eye=[0.9, 5.0, -16.0], look=[0.9, 4.6, -33.0], fovy=48.0, w=1400, h=900),
    "eave": dict(eye=[0.0, 5.5, 2.0], look=[-6.7, 9.4, -7.0], fovy=55.0, w=1400, h=900),
}


def fold(q: Piece, uv: np.ndarray) -> None:
    """Moves a piece's layout into its third of the stacked picture."""
    if q.sheet == "Snow":
        # the snow tiles in the game; the picture has it four times each way,
        # so each triangle moves whole, by as many tiles as it takes
        uv /= 4
        uv += 0.25 - np.floor(uv.min(axis=1, keepdims=True) * 4) / 4
        uv[..., 1] /= 3
    else:
        uv[..., 1] = (1 + uv[..., 1]) / 3


def stacked(folder: Path, decor_image: np.ndarray) -> None:
    """The courtyard's atlas, the decorations' and the snow's, one under
    another, for the preview renderers, which take one picture."""
    folder.mkdir(parents=True, exist_ok=True)
    N = 2048
    k = 4
    tile = Image.open(OUT / "ChristmasSnow.png").convert("RGB").resize((N // k, N // k))
    both = Image.new("RGB", (N, N * 3))
    both.paste(Image.open(skin.ATLAS).convert("RGB").resize((N, N)), (0, 0))
    both.paste(Image.fromarray(decor_image).resize((N, N)), (0, N))
    for i in range(k):
        for j in range(k):
            both.paste(tile, (i * N // k, 2 * N + j * N // k))
    both.save(folder / "atlas.png")


def true_pictures(folder: Path, found: list[Piece], decor_image: np.ndarray, scene: kit.Scene, views,
                  courtyard_work: Path) -> None:
    """max-<view>.png, as Future might draw it at the highest graphics, and
    baked-<view>.png, the baked copies in CourtyardMesh's even light, as
    lower graphics and Automatic show it (tools/courtyard/future.py's
    renderer; `courtyard_work`: the folder its visibility is kept in)."""
    import bake
    import future
    import look

    stacked(folder, decor_image)
    bake.DIRS = 256
    geo = bake.Geometry(scene)
    vis = bake.visibility(geo, courtyard_work)
    seen = future.sun_seen(geo, courtyard_work, future.SUN, geo.sample_p, geo.sample_n)
    got = future.light(geo, vis)
    mesh = future.first_mesh(scene, geo, got["rest"], seen)
    colour, _ = future.colours(mesh, future.SUN, future.EXPOSURE)
    open_sky = np.where(mesh.glow[:, None], 0.0, got["outdoor"][np.clip(geo.corner, 0, None)])
    rows = {
        "max": [future.rows(mesh, geo, mesh.v[..., future.SHADE].astype(np.float32), mesh.v[..., future.REST], open_sky)],
        "baked": [future.rows(mesh, geo, colour, np.full((len(mesh), 3, 3), future.EXPOSURE), np.zeros((len(mesh), 3)))],
    }
    for name in rows:
        rows[name][0][..., 11] = (2 + rows[name][0][..., 11]) / 3
    for q in found:
        uv = q.uv.copy()
        fold(q, uv)
        shape = (*q.p.shape[:2], 1)
        for name, k in (("max", 0), ("baked", 1)):
            if q.glow:
                c = np.tile(decor.looks.hexrgb(q.glow), shape) * q.tone[..., None]
                irr, sky, glow = np.zeros(q.p.shape), np.zeros(shape), np.ones(shape)
            else:
                c, glow = corner_colours(q)[k], np.zeros(shape)
                irr = q.rest if name == "max" else np.full(q.p.shape, future.EXPOSURE)
                sky = q.open[..., None] if name == "max" else np.zeros(shape)
            rows[name].append(np.concatenate([q.p, q.n, c, glow, uv, irr, sky], axis=2).astype(np.float32))
    sunlit = {"max": ((future.BRIGHTNESS * future.SUN_PER_BRIGHTNESS * future.SUN_COLOUR).tolist(), 1.0),
              "baked": ([0.0, 0.0, 0.0], 0.0)}
    for name, parts in rows.items():
        np.concatenate(parts).tofile(folder / "look.bin")
        for view in views:
            v = {**look.VIEWS, **VIEWS}[view]
            job = {"data": "look.bin", "atlas": "atlas.png", "w": int(v["w"]), "h": int(v["h"]),
                   "eye": [float(x) for x in v["eye"]], "look": [float(x) for x in v["look"]], "fovy": float(v["fovy"]),
                   "out": f"{name}-{view}.png", "alb": "albedo.png",
                   "light": {"sun": future.SUN.tolist(), "sun_e": sunlit[name][0], "zenith": future.ZENITH.tolist(),
                             "horizon": future.HORIZON.tolist(), "ground": future.GROUND.tolist(),
                             "fog_col": future.FOG_COLOUR.tolist(), "fog_density": future.FOG_DENSITY,
                             "neon": future.NEON, "env_spec": sunlit[name][1],
                             "sky_clear": ((future.ZENITH + future.HORIZON) / 2).tolist()}}
            (folder / "look.json").write_text(json.dumps(job))
            subprocess.run(["node", str(ROOT / "tools" / "courtyard" / "futurelook.cjs"), str(folder / "look.json")],
                           check=True, stdout=subprocess.DEVNULL)


def pictures(folder: Path, found: list[Piece], decor_image: np.ndarray, scene: kit.Scene, views,
             baked: bool = False) -> None:
    """The dressed courtyard through the courtyard's preview renderer: its own
    atlas, the decorations' and the snow's stacked into one picture. `baked`:
    the baked copies in the preview's light (only to see their colours)."""
    import look

    stacked(folder, decor_image)
    rows = []
    for part in scene.parts.values():
        p, c = part.arrays()
        if not len(p):
            continue
        p, c = courtyard_build.finish(p, c, part.kind)
        if part.glow is not None:
            c = c * part.glow
        n = np.repeat(kit.normals(p.astype(np.float64))[:, None, :], 3, axis=1)
        g = np.full((len(p), 3, 1), 1.0 if part.kind == "Glow" else 0.0)
        uv = part.uvs().copy()
        uv[..., 1] = (2 + uv[..., 1]) / 3
        rows.append(np.concatenate([p, n, c, g, uv], axis=2).astype(np.float32))
    # the bench's stones and the block on them
    bench = kit.Scene()
    bp = bench.part("Bench")
    y = 0.0
    for w, h, d, x in ((10.2, 0.92, 5.4, 0.1), (8.6, 1.08, 3.6, 0.0)):
        kit.block(bp, kit.T(x, y + h / 2, -0.4), (w, h, d), np.array([0.62, 0.6, 0.64]), c=0.06)
        y += h
    kit.block(bp, kit.T(0, 2.21, -0.4), (2.4, 0.42, 1.6), np.array([0.55, 0.5, 0.58]), c=0.05)
    p, c = bp.arrays()
    p, c = courtyard_build.finish(p, c, bp.kind)
    n = np.repeat(kit.normals(p.astype(np.float64))[:, None, :], 3, axis=1)
    uv = bp.uvs().copy()
    uv[..., 1] = (2 + uv[..., 1]) / 3
    rows.append(np.concatenate([p, n, c, np.zeros((len(p), 3, 1)), uv], axis=2).astype(np.float32))
    for q in found:
        uv = q.uv.copy()
        fold(q, uv)
        if q.glow:
            c = np.tile(decor.looks.hexrgb(q.glow), (*q.p.shape[:2], 1)) * q.tone[..., None]
        elif hasattr(q, "light"):
            c = corner_colours(q)[1 if baked else 0]
        else:
            c = np.repeat(q.tone[..., None], 3, axis=2)
        g = np.full((*q.p.shape[:2], 1), 1.0 if q.glow else 0.0)
        rows.append(np.concatenate([q.p, q.n, c, g, uv], axis=2).astype(np.float32))
    np.concatenate(rows).tofile(folder / "scene.bin")
    jobs = []
    for name in views:
        v = dict({**look.VIEWS, **VIEWS}[name])
        v.pop("crop", None)
        v["file"] = f"{name}.png"
        v["eye"] = [float(x) for x in v["eye"]]
        v["look"] = [float(x) for x in v["look"]]
        jobs.append(v)
    job = {"data": "scene.bin", "atlas": "atlas.png", "lights": scene.lights, "views": jobs}
    (folder / "job.json").write_text(json.dumps(job))
    subprocess.run(["node", str(ROOT / "tools" / "courtyard" / "preview.cjs"), str(folder / "job.json")], check=True,
                   stdout=subprocess.DEVNULL)


# ---------------------------------------------------------------- out


def record(q: Piece, colour: np.ndarray) -> np.ndarray:
    r = np.zeros(len(q.p), fbx.SMOOTH_RECORD)
    fn = np.cross(q.p[:, 1] - q.p[:, 0], q.p[:, 2] - q.p[:, 0])
    fn /= np.maximum(np.linalg.norm(fn, axis=1, keepdims=True), 1e-12)
    r["p"], r["vn"], r["n"], r["uv"], r["c"] = q.p, q.n, fn, q.uv, colour
    return r


def export(found: list[Piece]) -> None:
    meshes, info = [], []

    def put(q: Piece, name: str, look: str, colour: np.ndarray) -> None:
        tris = record(q, colour)
        assert len(tris) <= fbx.MAX_TRIANGLES, f"{name} has {len(tris)} triangles"
        points = tris["p"].reshape(-1, 3).astype(float)
        meshes.append((name, tris))
        info.append({"name": name, "kind": q.kind, "look": look, "sheet": q.sheet, "glow": q.glow,
                     "triangles": len(tris), "min": points.min(0).round(5).tolist(), "max": points.max(0).round(5).tolist()})

    for q in found:
        if q.kind == "Glow":
            put(q, q.name, "both", np.repeat(q.tone[..., None], 3, axis=2))
        else:
            live, dim = corner_colours(q)
            put(q, q.name, "live", live)
            put(q, q.name + BAKED, "baked", dim)
    (OUT / "christmas.fbx").write_bytes(fbx.write_fbx(fbx.scene(meshes)))
    (OUT / "christmas.json").write_text(json.dumps({"parts": info}, indent=1) + "\n")
    print(f"{len(meshes)} meshes, {sum(len(t) for _, t in meshes)} triangles, "
          f"{(OUT / 'christmas.fbx').stat().st_size / 1e6:.1f} MB")


def main() -> None:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    views = next((a.split("=")[1].split(",") for a in sys.argv[1:] if a.startswith("--views=")),
                 ["game", "menu", "roofs", "tree", "snowman", "forge", "sack", "gate"])
    if not args:
        raise SystemExit(__doc__)
    OUT.mkdir(parents=True, exist_ok=True)
    t0 = time.time()
    snow.snow_texture(OUT / "ChristmasSnow.png", SNOW_SIZE)
    snow.flake(OUT / "ChristmasFlake.png")
    found, image, scene = pieces(Path(args[0]), ao=16 if "--quick" in sys.argv else 64)
    Image.fromarray(image).save(OUT / "ChristmasDecor.png")
    print(f"modelled in {time.time() - t0:.0f} s")
    if "--quick" in sys.argv:
        pictures(Path(args[1]), found, image, scene, views)
        return
    lit(found, scene, Path(args[0]))
    print(f"lit after {time.time() - t0:.0f} s")
    export(found)
    if len(args) > 1:
        # the courtyard's own visibility (tools/courtyard/future.py's WORKDIR), kept there
        true_pictures(Path(args[1]), found, image, scene, views, Path(args[2]) if len(args) > 2 else Path(args[0]))


if __name__ == "__main__":
    main()
