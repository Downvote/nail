"""The look of the place's own light at the highest graphics baked into the
courtyard's corner colours, for lower graphics.

At the highest graphics Roblox draws the courtyard (uploaded without light
of its own, `plainAssetId`) under Technology Future: the sun and its
shadows, the ambients, the sky's light where the sky is open, the forge and
the lanterns with their shadows. Lower graphics draw no shadows, and the
courtyard under its roofs comes out lit as if it stood in the open. This
works out, for every corner of every solid face, the light Future gives it
(an estimate: Roblox doesn't publish its renderer), and bakes it into the
corner's colour, divided by an exposure the game puts back
(Client.Controllers.CourtyardMesh shows this model at lower graphics in an
even light that much brighter, so what shows is the texture times this
light, whatever the graphics level).

The light reaching a corner, in linear RGB, from default.project.json's
Lighting:
    ambient   Ambient where the sky is shut out, rising to OutdoorAmbient
              where it is open (Roblox: indoors gets Ambient, outdoors
              OutdoorAmbient), by the share of the sky in front of the face
              it sees (bake.py's visibility)
    sky       EnvironmentDiffuseScale x the default sky's light it sees
    sun       Brightness x the sun's colour x N.L x how much of the sun's
              disc it sees (shadow maps from the sun, bake.cjs)
    lamps     the forge and the lanterns: brightness x colour x falloff to
              their range x N.L x whether it sees the lamp
The corner colour is its shade (build.finish, as the plain model has it)
times that light, divided by the exposure; a corner lit brighter keeps its
hue at its brightest. Glowing parts keep their own shading.

A colour per corner draws a shadow's edge only as finely as the corners
lie, about a stud apart on the paving. So where the sun's edge crosses a
sunlit face (its corners see the sun differently), the face is split in
halves along its sides, the faces that look biggest from the bench camera
first, round after round while the triangles last; a face next to a split
side is split along it as well, so no corner sits on another face's side. Each new corner's sun is worked out afresh; the rest of its light is
its side's ends', halved. The result is a mesh of its own, exported here.

Usage (from the repository root; the visibility takes a few minutes the
first time, then is reused while the geometry stays the same):
    python3 tools/courtyard/future.py WORKDIR OUT.fbx            bake and export
    python3 tools/courtyard/future.py WORKDIR OUT.fbx --look     and pictures
    python3 tools/courtyard/future.py WORKDIR OUT.fbx --sun x,y,z   another sun
Writes OUT.fbx and OUT.json (as export.py does: the nail point, the meshes,
the lamps, and the light: the exposure, the sun, and the light on the
paving round the bench, which the game dims the bench's looks to). Then:
    ROBLOX_API_KEY=... python3 tools/courtyard/upload.py upload --user-id 123 --future OUT.fbx
With --look, WORKDIR gets compare.png: on the left the courtyard as Future
at the highest graphics might draw it (the sun per pixel, highlights,
reflections), on the right the bake in the even light, as lower graphics
show it; from the bench camera and from above.

Needs numpy, OpenCV, node and Playwright's Chromium.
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

import bake  # noqa: E402
import build  # noqa: E402
import fbx  # noqa: E402
import kit  # noqa: E402
import skin  # noqa: E402

GAMMA = 2.2


def lin(c) -> np.ndarray:
    return np.power(np.clip(np.asarray(c, np.float64), 0, None), GAMMA)


def srgb(c) -> np.ndarray:
    return np.power(np.clip(c, 0, 1), 1 / GAMMA)


# default.project.json's Lighting
BRIGHTNESS = 3.0
AMBIENT = lin([0.3, 0.24, 0.34])
OUTDOOR = lin([0.56, 0.44, 0.54])
ENV_DIFFUSE = 0.6
# The sun's direction at ClockTime 14 and GeographicLatitude 18, as
# Lighting:GetSunDirection() gives it in Studio: 59.5 degrees up, to the
# bench camera's left and a little ahead of it (the camera looks along -Z).
# The game checks the sun against it and says so in Studio if it moves.
SUN = np.array([-0.4977, 0.8620, -0.0958]) / np.linalg.norm([-0.4977, 0.8620, -0.0958])
# Estimates where Roblox publishes no numbers: the sun's colour in the
# early afternoon, its light per unit of Brightness, and the default sky's
# colours.
SUN_COLOUR = np.array([1.0, 0.94, 0.84])
SUN_PER_BRIGHTNESS = 0.6
ZENITH = lin([0.36, 0.56, 0.92])
HORIZON = lin([0.74, 0.82, 0.92])
GROUND = lin([0.40, 0.35, 0.37])
# how far the sun's shadows soften: the sun is sampled over a disc this many
# degrees across. Call: 1 degree, about what max graphics shows (2 left a soft
# band where max has a crisp edge; the real sun is half a degree)
SUN_SPREAD = 1.0
SUN_SAMPLES = 12
# Splitting faces along the sun's edge: a sunlit face is split where its
# corners see the sun differently by more than REFINE_STEP, but no side
# shorter than REFINE_SHORTEST studs is split. Only what the bench camera
# shows is split: a face within REFINE_CONE degrees of where it looks whose
# longest side looks at least REFINE_ANGLE degrees long from its eye. The
# first round splits only those at least half as long as the longest; each
# round after halves that, down to REFINE_ANGLE, at most REFINE_ROUNDS
# rounds, longest first while the whole model stays under REFINE_BUDGET
# triangles (the plain model has about 216,000): so the triangles go where
# the shadow's edge looks coarsest.
REFINE_ROUNDS = 16
REFINE_STEP = 0.2
REFINE_SHORTEST = 0.04
REFINE_ANGLE = 0.5
REFINE_CONE = 70.0
REFINE_BUDGET = 300_000
# what a corner colour of white stands for: the game shows the baked
# courtyard this much brighter. The bench stands in that even light as
# well, so this is about what the sun and the sky give the paving round
# the bench at the highest graphics (printed when baking), and few corners
# are lit brighter.
EXPOSURE = 2.0
# the Atmosphere's haze and the neon glow, for the pictures only (the game
# draws its own)
FOG_DENSITY = 0.0035
FOG_COLOUR = lin([0.78, 0.68, 0.84]) * 0.9
NEON = 2.5
# look.py's cameras the pictures are drawn from
VIEWS = ("game", "high")

# A corner's record: position (3), UV (2), shade (3, sRGB), its light from
# everything but the sun (3, linear), how much of the sun it sees (1).
POS, UV, SHADE, REST, SUNSEEN = slice(0, 3), slice(3, 5), slice(5, 8), slice(8, 11), 11
WIDTH = 12


def sky_radiance(d: np.ndarray) -> np.ndarray:
    """The default sky's light along unit directions d (..., 3); the ground's
    below the horizon."""
    y = d[..., 1:2]
    up = HORIZON + (ZENITH - HORIZON) * np.sqrt(np.clip(y, 0, 1))
    return np.where(y > 0, up, GROUND)


def sun_disc(sun: np.ndarray) -> np.ndarray:
    """SUN_SAMPLES directions spread over the sun's disc, SUN_SPREAD across."""
    a = np.cross(sun, [0.0, 1.0, 0.0] if abs(sun[1]) < 0.9 else [1.0, 0.0, 0.0])
    a /= np.linalg.norm(a)
    b = np.cross(sun, a)
    k = np.arange(SUN_SAMPLES) + 0.5
    r = np.radians(SUN_SPREAD / 2) * np.sqrt(k / SUN_SAMPLES)
    phi = k * np.pi * (3 - np.sqrt(5))
    d = sun + np.tan(r)[:, None] * (np.cos(phi)[:, None] * a + np.sin(phi)[:, None] * b)
    return d / np.linalg.norm(d, axis=1, keepdims=True)


def sun_seen(geo: bake.Geometry, work: Path, sun: np.ndarray, points: np.ndarray,
             facing: np.ndarray) -> np.ndarray:
    """How much of the sun's disc each point sees (N,), facing the given way:
    shadow maps of the courtyard drawn along the disc's directions
    (bake.cjs). Kept in WORKDIR for the same points, geometry and sun."""
    if not len(points):
        return np.zeros(0)
    samples = np.column_stack([points, facing]).astype(np.float32)
    h = hashlib.sha256(geo.digest().encode())
    h.update(np.round(sun, 6).tobytes())
    h.update(f"{SUN_SPREAD}/{SUN_SAMPLES}".encode())
    h.update(samples.tobytes())
    cache = work / f"sun-{h.hexdigest()[:16]}.npy"
    if cache.exists():
        return np.load(cache)
    job_dir = work / "sun"
    job_dir.mkdir(parents=True, exist_ok=True)
    geo.p[~geo.glow].astype(np.float32).tofile(job_dir / "tris.bin")
    samples.tofile(job_dir / "samples.bin")
    everything = geo.p.reshape(-1, 3)
    lo, hi = everything.min(0), everything.max(0)
    dirs = sun_disc(sun)
    job = {"tris": "tris.bin", "samples": "samples.bin", "out": "vis.bin", "dirs": dirs.tolist(), "lamps": [],
           "centre": ((lo + hi) / 2).tolist(), "radius": float(np.linalg.norm(hi - lo) / 2) + 1.0}
    (job_dir / "job.json").write_text(json.dumps(job))
    print(f"the sun's shadows at {len(points)} points, {len(dirs)} directions")
    subprocess.run(["node", str(HERE / "bake.cjs"), str(job_dir / "job.json")], check=True,
                   stdout=subprocess.DEVNULL)
    raw = np.fromfile(job_dir / "vis.bin", np.uint8).reshape(len(points), len(dirs))
    seen = raw.astype(np.float64).mean(1) / 255
    np.save(cache, seen)
    for name in ("tris.bin", "samples.bin", "vis.bin", "job.json"):
        (job_dir / name).unlink()
    return seen


def light(geo: bake.Geometry, vis: dict) -> dict:
    """Each sample's light (S, 3) from everything but the sun, and how much
    of the sky in front of it is open (S,)."""
    n = geo.sample_n
    dirs = vis["dirs"]
    sky = vis["sky"]
    up = dirs[:, 1] > 0
    cos = np.clip(n @ dirs.T, 0, None)
    front_up = (cos > 0) & up
    count = front_up.sum(1)
    outdoor = np.where(count > 0, (sky * front_up).sum(1) / np.maximum(count, 1), 0.0)
    ambient = AMBIENT + outdoor[:, None] * np.clip(OUTDOOR - AMBIENT, 0, None)
    sky_light = ENV_DIFFUSE * ((sky * cos * up) @ sky_radiance(dirs)) * 4 / len(dirs)
    lamps = np.zeros((len(n), 3))
    for i, lamp in enumerate(geo.lights):
        d = np.asarray(lamp["pos"]) - geo.sample_p
        r = np.linalg.norm(d, axis=1)
        fall = np.clip(1 - (r / lamp["range"]) ** 2, 0, 1) ** 2
        ndl = np.clip(np.sum(n * d, 1) / np.maximum(r, 1e-6), 0, 1)
        lamps += (lamp["brightness"] * fall * ndl * vis["lamp"][:, i])[:, None] * lin(lamp["color"])
    return {"rest": ambient + sky_light + lamps, "outdoor": outdoor}


def sunlight(normal: np.ndarray, seen: np.ndarray, sun: np.ndarray) -> np.ndarray:
    """The sun's light (..., 3) on faces of the given normal (..., 3) that
    see `seen` of it (...)."""
    return (BRIGHTNESS * SUN_PER_BRIGHTNESS * np.clip((normal * sun).sum(-1), 0, None) * seen)[..., None] * SUN_COLOUR


class Mesh:
    """Triangles with a record per corner (T, 3, WIDTH), their facing (T, 3),
    their part's index (T,) and whether they glow (T,)."""

    def __init__(self, v: np.ndarray, n: np.ndarray, part: np.ndarray, glow: np.ndarray):
        self.v, self.n, self.part, self.glow = v, n, part, glow

    def __len__(self) -> int:
        return len(self.v)


def first_mesh(scene: kit.Scene, geo: bake.Geometry, rest: np.ndarray, seen: np.ndarray) -> Mesh:
    shade = []
    for part in scene.parts.values():
        p, c = part.arrays()
        if len(p):
            shade.append(build.finish(p, c, part.kind)[1])
    v = np.zeros((len(geo.p), 3, WIDTH))
    v[..., POS] = geo.p
    v[..., UV] = geo.uv
    v[..., SHADE] = np.concatenate(shade)
    at = np.clip(geo.corner, 0, None)
    solid = (geo.corner >= 0)[..., None]
    v[..., REST] = np.where(solid, rest[at], 0.0)
    v[..., SUNSEEN] = np.where(geo.corner >= 0, seen[at], 0.0)
    return Mesh(v, geo.n.copy(), geo.part.copy(), geo.glow.copy())


def edge_ids(mesh: Mesh) -> np.ndarray:
    """An id for each side of each triangle (T, 3), the same for every
    triangle sharing that side: side k runs from corner k to corner k+1."""
    key = np.round(mesh.v[..., POS] * 1e4).astype(np.int64)
    a, b = key, np.roll(key, -1, axis=1)
    swap = (a[..., 0] > b[..., 0]) | ((a[..., 0] == b[..., 0]) & ((a[..., 1] > b[..., 1])
                                                                 | ((a[..., 1] == b[..., 1]) & (a[..., 2] > b[..., 2]))))
    lo = np.where(swap[..., None], b, a)
    hi = np.where(swap[..., None], a, b)
    both = np.concatenate([lo, hi], axis=-1).reshape(-1, 6)
    _, ids = np.unique(both, axis=0, return_inverse=True)
    return ids.reshape(len(mesh), 3)


def looks(mesh: Mesh) -> np.ndarray:
    """How long each face's longest side looks from the bench camera's eye,
    in degrees; 0 outside REFINE_CONE of where it looks."""
    cam = bake.bench_camera()
    eye = np.array(cam["eye"])
    ahead = np.array(cam["look"]) - eye
    ahead /= np.linalg.norm(ahead)
    p = mesh.v[..., POS]
    side = np.linalg.norm(p - np.roll(p, -1, axis=1), axis=-1).max(1)
    to = p.mean(1) - eye
    far = np.maximum(np.linalg.norm(to, axis=1), 1e-3)
    inside = (to @ ahead) / far > np.cos(np.radians(REFINE_CONE))
    return np.where(inside, np.degrees(side / far), 0.0)


def refine(mesh: Mesh, geo: bake.Geometry, work: Path, sun: np.ndarray) -> Mesh:
    longest = None
    for level in range(REFINE_ROUNDS):
        seen = mesh.v[..., SUNSEEN]
        lit = ~mesh.glow & ((mesh.n @ sun) > 0.02)
        side = np.linalg.norm(mesh.v[..., POS] - np.roll(mesh.v[..., POS], -1, axis=1), axis=-1)
        size = looks(mesh)
        mark = (lit & (seen.max(1) - seen.min(1) > REFINE_STEP) & (side.max(1) > REFINE_SHORTEST)
                & (size > REFINE_ANGLE))
        if not mark.any():
            break
        if longest is None:
            longest = float(size[mark].max())
        mark &= size >= max(REFINE_ANGLE, longest * 0.5 ** (level + 1))
        if not mark.any():
            continue
        ids = edge_ids(mesh)
        split_edge = np.zeros(ids.max() + 1, bool)

        def added(faces: np.ndarray) -> int:
            split_edge[:] = False
            split_edge[ids[faces].ravel()] = True
            return int(split_edge[ids].sum())

        # the longest-looking faces first, as many as the budget allows (each
        # split side adds a triangle)
        room = REFINE_BUDGET - len(mesh)
        order = np.flatnonzero(mark)[np.argsort(-size[mark], kind="stable")]
        if added(order) > room:
            lo, hi = 0, len(order)
            while lo < hi:
                k = (lo + hi + 1) // 2
                if added(order[:k]) <= room:
                    lo = k
                else:
                    hi = k - 1
            order = order[:lo]
            if not len(order):
                break
        mark = np.zeros(len(mesh), bool)
        mark[order] = True
        split_edge[:] = False
        split_edge[ids[mark].ravel()] = True
        split = split_edge[ids]  # (T, 3)
        touched = split.any(1)
        t_idx = np.flatnonzero(touched)
        # the middle of every split side, a record per triangle side
        v = mesh.v[t_idx]
        mid = (v + np.roll(v, -1, axis=1)) / 2  # mid[:, k] halves side k
        # the sun at each middle, once per side and facing
        want = split[t_idx]
        fkey = np.round(mesh.n[t_idx] * 50).astype(np.int64)
        keys = np.column_stack([ids[t_idx][want], np.repeat(fkey[:, None, :], 3, axis=1)[want]])
        uniq, inverse = np.unique(keys, axis=0, return_inverse=True)
        inverse = inverse.ravel()
        first = np.zeros(len(uniq), np.int64)
        first[inverse] = np.arange(len(keys))
        points = mid[want][:, POS][first]
        facing = np.repeat(mesh.n[t_idx][:, None, :], 3, axis=1)[want][first]
        got = sun_seen(geo, work, sun, points, facing)
        values = mid[..., SUNSEEN].copy()
        values[want] = got[inverse]
        mid[..., SUNSEEN] = values
        # split each touched triangle by how many of its sides split, turned
        # so the cases line up: one side (side 0), two (sides 0 and 1), three
        count = want.sum(1)
        first_split = np.argmax(want, axis=1)
        unsplit = np.argmin(want, axis=1)
        turn = np.where(count == 1, first_split, np.where(count == 2, (unsplit + 1) % 3, 0))
        order = (np.arange(3)[None, :] + turn[:, None]) % 3
        rows_i = np.arange(len(t_idx))[:, None]
        a, b, c = (v[rows_i, order][:, k] for k in range(3))
        m0, m1, m2 = (mid[rows_i, order][:, k] for k in range(3))
        pieces = []
        owners = []
        for case, tris in (
            (1, [(a, m0, c), (m0, b, c)]),
            (2, [(m0, b, m1), (a, m0, m1), (a, m1, c)]),
            (3, [(a, m0, m2), (m0, b, m1), (m2, m1, c), (m0, m1, m2)]),
        ):
            sel = count == case
            for x, y, z in tris:
                pieces.append(np.stack([x[sel], y[sel], z[sel]], axis=1))
                owners.append(t_idx[sel])
        keep = np.flatnonzero(~touched)
        owner = np.concatenate([keep] + owners)
        v_new = np.concatenate([mesh.v[keep]] + pieces)
        mesh = Mesh(v_new, mesh.n[owner], mesh.part[owner], mesh.glow[owner])
        print(f"round {level + 1}: {int(mark.sum())} faces on the sun's edge, looking "
              f"{size[mark].min():.2f} to {size[mark].max():.2f} degrees long, "
              f"{len(t_idx)} split, now {len(mesh)} triangles")
    return mesh


def colours(mesh: Mesh, sun: np.ndarray, exposure: float) -> tuple[np.ndarray, np.ndarray]:
    """Each corner's colour (T, 3, 3) in sRGB, and its whole light (T, 3, 3):
    its shade times its light over the exposure, a corner lit brighter
    keeping its hue; glowing parts keep their shade."""
    normal = np.repeat(mesh.n[:, None, :], 3, axis=1)
    total = mesh.v[..., REST] + sunlight(normal, mesh.v[..., SUNSEEN], sun)
    lit = lin(mesh.v[..., SHADE]) * total / exposure
    lit /= np.maximum(lit.max(-1, keepdims=True), 1.0)
    out = np.where(mesh.glow[:, None, None], mesh.v[..., SHADE], srgb(lit))
    return out.astype(np.float32), total


def write_model(mesh: Mesh, colour: np.ndarray, geo: bake.Geometry, scene: kit.Scene, out: Path,
           light_info: dict) -> None:
    """OUT.fbx and OUT.json, as export.py writes them, from the refined
    mesh: each part cut into runs of at most fbx.MAX_TRIANGLES along its
    longest side."""
    import export as plain

    parts = list(scene.parts.values())
    meshes, summary = [], []
    for k, name in enumerate(geo.names):
        m = mesh.part == k
        if not m.any():
            continue
        tris = np.zeros(int(m.sum()), dtype=fbx.RECORD)
        tris["p"], tris["c"], tris["n"], tris["uv"] = (mesh.v[m][..., POS], colour[m], mesh.n[m],
                                                       mesh.v[m][..., UV])
        centre = tris["p"].mean(axis=1)
        axis = int(np.argmax(centre.max(axis=0) - centre.min(axis=0)))
        tris = tris[np.argsort(centre[:, axis], kind="stable")]
        count = -(-len(tris) // fbx.MAX_TRIANGLES)
        runs = np.array_split(tris, count)
        named = [(name, runs[0])] if count == 1 else [(f"{name}{j + 1}", run) for j, run in enumerate(runs)]
        part = parts[k]
        for mesh_name, run in named:
            points = run["p"].reshape(-1, 3).astype(np.float64)
            lo, hi = points.min(axis=0), points.max(axis=0)
            entry = {"name": mesh_name, "triangles": len(run), "kind": part.kind,
                     "min": [float(x) for x in lo], "max": [float(x) for x in hi]}
            if part.kind == "Glow":
                entry["glow"] = plain.hex_colour(part.glow)
            meshes.append((mesh_name, run))
            summary.append(entry)
    out.write_bytes(fbx.write_fbx(fbx.scene(meshes)))
    info = {"nail": [float(x) for x in build.NAIL], "meshes": summary, "light": light_info,
            "lights": scene.lights}
    out.with_suffix(".json").write_text(json.dumps(info, indent=1) + "\n")
    total = sum(len(t) for _, t in meshes)
    print(f"wrote {out}: {len(meshes)} meshes, {total} triangles, {out.stat().st_size / 1e6:.2f} MB")


def rows(mesh: Mesh, geo: bake.Geometry, colour: np.ndarray, irradiance: np.ndarray,
         outdoor: np.ndarray) -> np.ndarray:
    """futurelook.cjs's per-corner records."""
    glow_colour = np.ones((len(geo.names), 3))
    for k, name in enumerate(geo.names):
        if name in geo.glow_colour:
            glow_colour[k] = np.asarray(geo.glow_colour[name], np.float64)
    c = np.where(mesh.glow[:, None, None], colour * glow_colour[mesh.part][:, None, :], colour)
    nn = np.repeat(mesh.n[:, None, :], 3, axis=1)
    g = np.repeat(mesh.glow.astype(np.float64)[:, None, None], 3, axis=1)
    irr = np.where(mesh.glow[:, None, None], 0.0, irradiance)
    sky = np.where(mesh.glow[:, None], 0.0, outdoor)[..., None]
    return np.concatenate([mesh.v[..., POS], nn, c, g, mesh.v[..., UV], irr, sky], axis=2).astype(np.float32)


def pictures(work: Path, plain: np.ndarray, baked: np.ndarray, sun: np.ndarray, exposure: float) -> None:
    """compare.png: Future at the highest graphics on the left (plain rows,
    the sun per pixel), the bake in the even light on the right."""
    import cv2
    import look

    looks = {
        "max": (plain, {"sun_e": (BRIGHTNESS * SUN_PER_BRIGHTNESS * SUN_COLOUR).tolist(), "env_spec": 1.0}),
        "baked": (baked, {"sun_e": [0.0, 0.0, 0.0], "env_spec": 0.0}),
    }
    pairs = []
    for view in VIEWS:
        v = look.VIEWS[view]
        pair = []
        for name, (data, sunlit) in looks.items():
            data.tofile(work / "look.bin")
            job = {"data": "look.bin", "atlas": str(skin.ATLAS), "w": int(v["w"]), "h": int(v["h"]),
                   "eye": [float(x) for x in v["eye"]], "look": [float(x) for x in v["look"]],
                   "fovy": float(v["fovy"]), "out": f"{name}-{view}.png", "alb": "albedo.png",
                   "light": {"sun": sun.tolist(), "sun_e": sunlit["sun_e"], "zenith": ZENITH.tolist(),
                             "horizon": HORIZON.tolist(), "ground": GROUND.tolist(),
                             "fog_col": FOG_COLOUR.tolist(), "fog_density": FOG_DENSITY, "neon": NEON,
                             "env_spec": sunlit["env_spec"], "sky_clear": ((ZENITH + HORIZON) / 2).tolist()}}
            (work / "look.json").write_text(json.dumps(job))
            subprocess.run(["node", str(HERE / "futurelook.cjs"), str(work / "look.json")], check=True,
                           stdout=subprocess.DEVNULL)
            pair.append(cv2.imread(str(work / f"{name}-{view}.png")))
        pairs.append(np.hstack(pair))
    for name in ("look.bin", "look.json", "albedo.png"):
        (work / name).unlink(missing_ok=True)
    width = max(p.shape[1] for p in pairs)
    pairs = [cv2.resize(p, (width, round(p.shape[0] * width / p.shape[1]))) for p in pairs]
    cv2.imwrite(str(work / "compare.png"), np.vstack(pairs))
    print("wrote", work / "compare.png", "(left: Future at the highest graphics, right: the bake)")


def main() -> None:
    argv = sys.argv[1:]
    sun = SUN
    if "--sun" in argv:
        at = argv.index("--sun")
        sun = np.array([float(x) for x in argv[at + 1].split(",")])
        sun /= np.linalg.norm(sun)
        del argv[at:at + 2]
    args = [a for a in argv if not a.startswith("--")]
    if len(args) != 2:
        raise SystemExit(__doc__)
    work, out = Path(args[0]), Path(args[1])
    work.mkdir(parents=True, exist_ok=True)
    scene = build.courtyard()
    geo = bake.Geometry(scene)
    vis = bake.visibility(geo, work)
    seen = sun_seen(geo, work, sun, geo.sample_p, geo.sample_n)
    parts = light(geo, vis)
    first = first_mesh(scene, geo, parts["rest"], seen)
    mesh = refine(first, geo, work, sun)
    colour, total = colours(mesh, sun, EXPOSURE)

    lum = total.reshape(-1, 3)[~np.repeat(mesh.glow, 3)] @ np.array([0.2126, 0.7152, 0.0722])
    near = ((np.linalg.norm(geo.sample_p[:, [0, 2]], axis=1) < 3) & (geo.sample_n[:, 1] > 0.9)
            & (geo.sample_p[:, 1] < 0.3))
    bench = (parts["rest"] + sunlight(geo.sample_n, seen, sun))[near].mean(0)
    print(f"light per corner (luminance): median {np.median(lum):.3f}, 95th {np.percentile(lum, 95):.3f}, "
          f"max {lum.max():.3f}; brighter than the exposure {EXPOSURE}: {(lum > EXPOSURE).mean():.1%}")
    print(f"the paving round the bench: {np.round(bench, 3)} "
          f"(luminance {bench @ [0.2126, 0.7152, 0.0722]:.3f}), in the sun {seen[near].mean():.2f}")
    light_info = {"exposure": EXPOSURE, "sun": [round(float(x), 6) for x in sun],
                  "bench": round(float(bench @ [0.2126, 0.7152, 0.0722]), 4)}
    write_model(mesh, colour, geo, scene, out, light_info)
    if "--look" in argv:
        outdoor = np.where(first.glow[:, None], 0.0, parts["outdoor"][np.clip(geo.corner, 0, None)])
        plain_rows = rows(first, geo, first.v[..., SHADE].astype(np.float32), first.v[..., REST], outdoor)
        mesh_out = np.zeros((len(mesh), 3))
        baked_rows = rows(mesh, geo, colour, np.full((len(mesh), 3, 3), EXPOSURE), mesh_out)
        pictures(work, plain_rows, baked_rows, sun, EXPOSURE)


if __name__ == "__main__":
    main()
