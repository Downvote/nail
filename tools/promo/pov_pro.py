#!/usr/bin/env python3
"""The hammer-only first-person thumbnail as a finished, path-traced render
(request: "polish it further , detail it more,  just for this scene,
render it like a professional render").

pov.py's blow (nohand), from the same eye, with the same courtyard, bench,
tray, amethyst slab, nail, debris heap and diamond hammer and their maps,
rendered by Blender's Cycles path tracer (pov_cycles.py) instead of the
trailer's rasteriser: light that bounces, soft sun and spot shadows,
contact shadows, glossy reflections, the forge's fire and the lanterns as
real lights, and a lens. Detail added for this picture only:

  - rounded edges in the shading (Cycles' bevel) on the hammer, nail,
    slab, tray, bench stone and the courtyard, so edges catch the light;
  - relief from the textures (the slab's and hammer's normal maps, a bump
    from the courtyard's painted atlas) and a clear coat on the polished
    amethyst and the diamond head;
  - amethyst chips knocked off by the blow, in the air round the nail and
    lying on the slab;
  - a lens: the eye focused on the nail, the knob near it a touch soft,
    the courtyard behind blurred as the game's depth of field blurs it.

The game's own impact effects (fx.py: the star, the Perfect twinkles, the
ring, the sparks and grit) go over the render, against its depth, then
the trailer's bloom and grade (shoot.post), a little vignette and grain,
and pov.py's 9 degree turn.

    python3 -I tools/promo/pov_pro.py OUT.png WORK FBAKE BPY_PYTHON [small]

WORK is pov.py's (its courtyard render for this camera is reused);
FBAKE is tools/courtyard/future.py's work folder; BPY_PYTHON is a Python
with Blender's module and OpenEXR (`python3 -m venv V && V/bin/pip
install bpy OpenEXR`; Blender 5.3 was used). "small" renders a 640 x 360
test (about two and a half minutes). The full picture takes about 40
minutes on four cores.
"""
from __future__ import annotations

import json
import math
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / "trailer"))
sys.path.insert(0, str(HERE))

import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402
from scipy.spatial import ConvexHull  # noqa: E402
from scipy.spatial.transform import Rotation  # noqa: E402

import stage as L  # noqa: E402  (first: it puts tools/slabs and friends on the path)
import court as C  # noqa: E402
import fx as FX  # noqa: E402
import pov as POV  # noqa: E402
import scene as SC  # noqa: E402
import shoot as SH  # noqa: E402

ROOT = HERE.parents[1]
CYCLES = HERE / "pov_cycles.py"

# samples per pixel (Cycles stops early where a pixel has settled, then
# denoises)
SAMPLES, SAMPLES_SMALL = 256, 96
# the lens: aperture radius in studs (the knob 3 studs off blurs a few
# pixels, the nail 9 off is sharp); the courtyard past 16 studs gets the
# game's own far blur afterwards (court.far_blur)
APERTURE = 0.012
# exposure on the render before the trailer's grade: light bouncing off the
# warm wood and stone (which the game's flat ambient leaves out) lifts the
# picture, so it comes down a little to sit where the game's frame does
EXPOSURE = 0.9
# rounded edges (bevel radius, studs)
BEVEL = {"hammer": 0.035, "nail": 0.012, "slab": 0.03, "tray": 0.04, "stone": 0.05, "offcut": 0.03,
         "debris": 0.01, "chip": 0.006, "court": 0.035}
# clear coat (weight, roughness)
COAT = {"slab": (0.45, 0.05), "chip": (0.45, 0.05), "head": (0.3, 0.1), "handle": (0.3, 0.08)}
# the chips: flying from the blow, and lying on the slab
CHIPS_FLYING, CHIPS_LYING = 26, 20
# lights: Roblox's PointLight and SpotLight fall off as (1 - (d / range)^2)^2,
# not with the square of the distance; pov_cycles.py gives each light that
# curve with a light node, so a lamp is as bright up close as in the game
LAMP_RADIUS, KEY_RADIUS = 0.25, 0.6
SUN_ANGLE = 1.5  # degrees across the sun's disc (soft shadow edges)
VIGNETTE, GRAIN = 0.16, 0.012


def lin_png(path: Path) -> np.ndarray:
    return L.lin(np.asarray(Image.open(path).convert("RGB"), np.float32) / 255)


# ------------------------------------------------------------------ export
class Bundle:
    """The scene for pov_cycles.py: a JSON of objects, materials, lights and
    the camera, each object's arrays in an .npz and the maps as PNGs (game
    coordinates, Y up)."""

    def __init__(self, folder: Path):
        self.dir = folder
        if folder.exists():
            shutil.rmtree(folder)
        (folder / "tex").mkdir(parents=True)
        self.objects: list[dict] = []
        self.materials: dict[str, dict] = {}
        self._mat_ids: dict[int, str] = {}
        self._tex_ids: dict[int, str] = {}

    def image(self, arr: np.ndarray, name: str) -> str:
        if id(arr) in self._tex_ids:
            return self._tex_ids[id(arr)]
        f = f"tex/{name}.png"
        Image.fromarray((np.clip(arr, 0, 1) * 255).round().astype(np.uint8)).save(self.dir / f)
        self._tex_ids[id(arr)] = f
        return f

    def copy(self, src: Path, name: str) -> str:
        f = f"tex/{name}{src.suffix}"
        shutil.copyfile(src, self.dir / f)
        return f

    def material(self, mat: dict, name: str, role: str) -> str:
        if id(mat) in self._mat_ids:
            return self._mat_ids[id(mat)]
        rec: dict = {"role": role, "bevel": BEVEL.get(role, 0.0)}
        if mat["kind"] == "maps":
            mp = mat["maps"]
            rec.update(kind="maps", dim=float(mat["dim"]), tint=[float(x) for x in mat["tint"]],
                       strength=float(mat.get("strength", 0)))
            for k in ("Color", "Normal", "Roughness", "Metalness", "Emissive"):
                if k in mp:
                    rec[k] = self.image(mp[k], f"{name}_{k}")
        elif mat["kind"] == "tex":
            src = ROOT / "assets/textures" / mat["texfile"]
            tex = lin_png(src)
            scale = 1.0 / float(tex.mean()) if mat.get("norm") else 1.0
            rec.update(kind="tex", image=self.copy(src, name), color=(np.asarray(mat["color"]) * scale).tolist(),
                       rough=0.8)
        else:
            rec.update(kind="flat", rough=0.6)
        self.materials[name] = rec
        self._mat_ids[id(mat)] = name
        return name

    def add(self, name: str, tris, mat_name: str, uv=None, vn=None, col=None, **flags) -> None:
        arrs = {"tris": np.asarray(tris, np.float32)}
        if uv is not None:
            arrs["uv"] = np.asarray(uv, np.float32)
        if vn is not None:
            arrs["vn"] = np.asarray(vn, np.float32)
        if col is not None:
            arrs["col"] = np.asarray(col, np.float32)
        np.savez(self.dir / f"{name}.npz", **arrs)
        self.objects.append({"name": name, "file": f"{name}.npz", "material": mat_name, **flags})

    def write(self, extra: dict) -> None:
        (self.dir / "scene.json").write_text(json.dumps({"objects": self.objects, "materials": self.materials,
                                                          **extra}, indent=1))


def box_uv(tris: np.ndarray, per: float = 4.0) -> np.ndarray:
    """scene.py's projection for the "tex" boxes: the top by X and Z, the
    front by X and Y, the sides by Z and Y, a tile every `per` studs."""
    n = np.abs(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]))
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    top = n[:, 1] > 0.5
    front = (~top) & (n[:, 2] >= n[:, 0])
    uv = np.where(top[:, None, None], tris[..., [0, 2]],
                  np.where(front[:, None, None], tris[..., [0, 1]], tris[..., [2, 1]]))
    return uv / per


def chip(rng, size: float, flat: float) -> np.ndarray:
    """A broken-off chip: the hull of a few random points, flattened."""
    pts = rng.normal(size=(int(rng.integers(8, 13)), 3)) * [1.0, flat, 0.8]
    pts *= size / np.abs(pts).max()
    tri = pts[ConvexHull(pts).simplices]
    n = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    flip = np.sum(n * (tri.mean(1) - pts.mean(0)), 1) < 0
    tri[flip] = tri[flip][:, ::-1]
    return tri


def chips(top: float) -> tuple[list, list]:
    """The chips knocked off by the blow: flying out and up from round the
    nail's foot (where they are T_FX after the blow), and a scatter lying
    on the slab's top past the debris heap."""
    rng = np.random.default_rng(20261219)
    foot = L.NAIL + np.array([0.0, 0.02, 0.0])
    flying, lying = [], []
    for _ in range(CHIPS_FLYING):
        az = rng.random() * 2 * np.pi
        el = np.radians(22 + 48 * rng.random())
        speed = 7 + 11 * rng.random()
        t = POV.T_FX * (0.7 + 0.6 * rng.random())
        d = np.array([np.cos(el) * np.cos(az), np.sin(el), np.cos(el) * np.sin(az)])
        at = foot + np.array([np.cos(az), 0, np.sin(az)]) * 0.12 + d * speed * t - [0, 50 * t * t, 0]
        R = Rotation.random(random_state=int(rng.integers(1 << 30))).as_matrix()
        flying.append(chip(rng, 0.035 + 0.07 * rng.random() ** 1.5, 0.5) @ R.T + at)
    half_x, z0, z1 = L.block.SIZE[0] / 2 - 0.15, L.BLOCK_Z - L.block.SIZE[2] / 2 + 0.15, L.BLOCK_Z + L.block.SIZE[2] / 2 - 0.15
    while len(lying) < CHIPS_LYING:
        az = rng.random() * 2 * np.pi
        rr = 0.6 + 1.1 * rng.random() ** 1.3
        x, z = L.NAIL[0] + rr * np.cos(az), L.NAIL[2] + rr * np.sin(az)
        if abs(x) > half_x or not z0 < z < z1:
            continue
        size = 0.03 + 0.05 * rng.random()
        c = chip(rng, size, 0.35)
        yaw = rng.random() * 2 * np.pi
        R = Rotation.from_euler("y", yaw).as_matrix()
        c = c @ R.T
        c[..., 1] -= c[..., 1].min() + 0.004
        lying.append(c + [x, top, z])
    return flying, lying


def export(work: Path, fbake: Path, small: bool) -> tuple[Path, tuple[int, int]]:
    pose, court, size, ss = POV.setup(work, fbake, small)
    bench = POV.PovBench(court, pose, ss, hand=False)
    b = Bundle(work / ("pro_small" if small else "pro") / "bundle")
    spec = {"slab": POV.SLAB, "depth": POV.DEPTH, "nail": True}
    slab_mat = bench.slab_maps(POV.SLAB)
    n_debris = n_nail = 0
    for k, (tris, uv, vn, mat, cast) in enumerate(SC.Bench.objects(bench, spec)):
        if mat["kind"] == "flat":
            name = b.material(mat, f"debris{n_debris}", "debris")
            b.add(f"debris{n_debris}", tris, name, col=np.repeat(mat["colors"][:, None, :], 3, 1))
            n_debris += 1
        elif mat["kind"] == "maps" and mat["maps"] is bench.nmaps:
            b.add(f"nail{n_nail}", tris, b.material(mat, "nail", "nail"), uv=uv, vn=vn)
            n_nail += 1
        elif mat is slab_mat:
            b.add("slab", tris, b.material(mat, "slab", "slab"), uv=uv, vn=vn)
        else:
            role = ("stone", "tray", "offcut")[k]
            if mat["kind"] == "tex":
                uv = box_uv(np.asarray(tris, np.float64))
            b.add(role, tris, b.material(mat, role, role), uv=uv, vn=vn)
    parts = bench.hammer(POV.HAMMER)
    head_mat = parts[0][3]  # the head's material (the socket's parts share it)
    for k, (hp, huv, hvn, mat) in enumerate(parts):
        mname = b.material(mat, f"hammer{k}", "hammer")
        b.materials[mname]["coat"] = COAT["head"] if mat is head_mat else COAT["handle"]
        b.add(f"hammer{k}", hp @ pose.R.T + pose.head, mname, uv=huv, vn=hvn @ pose.R.T)
    b.materials["slab"]["coat"] = COAT["slab"]
    # the chips, in the slab's maps
    flying, lying = chips(L.NAIL[1])
    b.materials["chip"] = {**b.materials["slab"], "role": "chip", "bevel": BEVEL["chip"], "coat": COAT["chip"]}
    rng = np.random.default_rng(7)
    for k, c in enumerate(flying + lying):
        uv = c[..., [0, 2]] * 0.6 + rng.random(2)
        b.add(f"chip{k}", c, "chip", uv=uv)
    # the courtyard: futurelook.cjs's rows (position, normal, colour, glow,
    # atlas UV, ...), the solid faces, the glowing ones and the shadow-only
    rows_file = fbake / "plain_rows.npy"
    if not rows_file.exists():
        import bake
        import build
        C.plain_rows(fbake, bake.Geometry(build.courtyard()))
    rows = np.load(rows_file)
    glow = rows[:, 0, 9]
    col = np.clip(rows[..., 6:9], 0, None) ** 2.2  # futurelook's lin()
    b.materials["court"] = {"kind": "court", "role": "court", "bevel": BEVEL["court"],
                            "atlas": b.copy(Path(C.skin.ATLAS), "atlas"), "rough": 0.75}
    b.materials["glow"] = {"kind": "glow", "role": "glow", "bevel": 0.0, "neon": float(C.F.NEON)}
    for name, sel, mat, flags in (("court", np.abs(glow) < 0.5, "court", {}),
                                  ("glow", glow > 0.5, "glow", {"shadow": False, "lights": False}),
                                  ("caster", glow < -0.5, "court", {"camera": False})):
        if sel.any():
            b.add(name, rows[sel][..., 0:3], mat, uv=rows[sel][..., 10:12], col=col[sel], **flags)
    # the painted sky the game hangs behind the bench
    b.materials["sheet"] = {"kind": "sheet", "role": "sheet", "bevel": 0.0,
                            "image": b.copy(C.PAINTING, "backdrop")}
    x0, x1, y0, y1, z = -C.SHEET_W / 2, C.SHEET_W / 2, C.SHEET_FOOT, C.SHEET_FOOT + C.SHEET_H, C.SHEET_Z
    sheet = np.array([[[x0, y0, z], [x1, y0, z], [x1, y1, z]], [[x0, y0, z], [x1, y1, z], [x0, y1, z]]])
    b.add("sheet", sheet, "sheet", uv=np.array([[[0, 0], [1, 0], [1, 1]], [[0, 0], [1, 1], [0, 1]]]),
          camera_only=True)
    # light
    # a light of power 4 pi^2 B whose node gives d^2 (1 - (d / range)^2)^2
    # lights a white face d away to B (1 - (d / range)^2)^2, as Roblox does
    head = SC.nail_head_point(POV.DEPTH)
    lights = [{"kind": "spot", "pos": L.KEY_POS.tolist(), "target": L.NAIL.tolist(),
               "colour": L.lin(L.hexc(L.KEY_COLOUR)).tolist(), "range": float(L.KEY_RANGE),
               "power": 4 * math.pi * math.pi * L.KEY_GAIN,
               "size": math.degrees(2 * (L.KEY_HALF + math.radians(6))), "blend": 0.3, "radius": KEY_RADIUS}]
    for lt in bench_lights():
        lights.append({"kind": "point", "pos": lt["pos"], "colour": lt["color"], "radius": LAMP_RADIUS,
                       "range": float(lt["range"]), "power": 4 * math.pi * math.pi * lt["brightness"]})
    f = L.basis(L.EYE, L.LOOK)[0]
    b.write({
        "camera": {"eye": L.EYE.tolist(), "look": L.LOOK.tolist(), "fov": float(L.FOV), "w": L.W, "h": L.H,
                   "focus": float((head - L.EYE) @ f), "aperture": APERTURE},
        # a Blender sun of strength S lights a white face facing it to S / pi;
        # Roblox's to Brightness x its share per unit
        "sun": {"dir": L.SUN.tolist(), "colour": L.F.SUN_COLOUR.tolist(),
                "strength": float(math.pi * L.F.BRIGHTNESS * L.F.SUN_PER_BRIGHTNESS), "angle": SUN_ANGLE},
        "world": {"zenith": L.ZENITH.tolist(), "horizon": L.HORIZON.tolist(), "ground": L.GROUND.tolist(),
                  "ambient": (L.AMBIENT + L.OUTDOOR).tolist(), "diffuse": float(L.ENV_DIFF),
                  "spec": float(L.ENV_SPEC)},
        "lights": lights,
        "samples": SAMPLES_SMALL if small else SAMPLES,
    })
    print(f"bundle: {len(b.objects)} objects, {len(b.materials)} materials, canvas {L.W} x {L.H}")
    return b.dir, size


def bench_lights() -> list[dict]:
    """The courtyard's lights (the forge and the lanterns, kit.Scene.light)."""
    import build
    return build.courtyard().lights


# ------------------------------------------------------------------ finish
def finish(render: Path, size: tuple[int, int], out: Path) -> None:
    got = np.load(render)
    img = got["beauty"].astype(np.float32) * EXPOSURE
    pos = got["position"].astype(np.float64)
    H, W = img.shape[:2]
    assert (W, H) == (L.W, L.H), "the render is for another canvas"
    f = L.basis(L.EYE, L.LOOK)[0]
    rel = pos - L.EYE
    dz = (rel @ f).astype(np.float32)
    dz = np.where(np.isfinite(dz) & (dz > 0.01), dz, 1000.0).astype(np.float32)
    # the Atmosphere's haze, as futurelook.cjs puts it on the courtyard
    dist = np.linalg.norm(rel, axis=-1)
    fog = 1 - np.exp(-np.where(np.isfinite(dist), dist, 0) * C.F.FOG_DENSITY)
    # the painted sky stays clear, as court.py draws it
    fog = np.where(np.abs(pos[..., 2] - C.SHEET_Z) < 0.5, 0.0, fog)[..., None]
    img = img * (1 - fog) + C.F.FOG_COLOUR.astype(np.float32) * fog
    # the game's depth of field past the sharp band (court.py's far blur)
    img = C.far_blur([img.astype(np.float32)], dz)[0]
    POV.effects().draw(FX.Cam(W, H), img, dz, FX.pixel_dirs(W, H), POV.T_FX)
    pic = SH.post(img).astype(np.float32) / 255
    # a lens: a soft vignette and a fine grain
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    rr = np.hypot((xx - W / 2) / (W / 2), (yy - H / 2) / (H / 2)) / math.sqrt(2)
    pic *= (1 - VIGNETTE * rr[..., None] ** 2.2)
    grain = np.random.default_rng(5).normal(0, GRAIN, (H, W, 1)).astype(np.float32)
    pic = np.clip(pic + grain * (0.35 + 0.65 * (1 - pic.mean(-1, keepdims=True))), 0, 1)
    pic = POV.turn_and_crop((pic * 255).round().astype(np.uint8), size)
    out.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(pic).save(out)
    print("wrote", out)


def main(out: Path, work: Path, fbake: Path, bpy_python: str, small: bool) -> None:
    bundle, size = export(work, fbake, small)
    render = bundle.parent / "render.npz"
    subprocess.run([bpy_python, str(CYCLES), str(bundle), str(render)], check=True)
    finish(render, size, out)


if __name__ == "__main__":
    a = sys.argv[1:]
    main(Path(a[0]), Path(a[1]), Path(a[2]), a[3], len(a) > 4 and a[4] == "small")
