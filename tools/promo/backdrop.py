"""The promo thumbnail's backdrop: the courtyard as max graphics would draw
it (tools/courtyard/futurelook.cjs), from the given cameras, reusing
tools/courtyard/future.py's cached sun and sky visibility in WORK (run
future.py with that WORK first).

    python3 tools/promo/backdrop.py WORK OUTDIR name:ex,ey,ez:lx,ly,lz:fovy:w:h ...
"""
import json
import subprocess
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parents[1] / "courtyard"
sys.path.insert(0, str(HERE))
import bake
import future as F
import skin

import build

work, outdir = Path(sys.argv[1]), Path(sys.argv[2])
outdir.mkdir(parents=True, exist_ok=True)
rows_file = work / "plain_rows.npy"
if rows_file.exists():
    plain_rows = np.load(rows_file)
else:
    scene = build.courtyard()
    geo = bake.Geometry(scene)
    vis = bake.visibility(geo, work)
    seen = F.sun_seen(geo, work, F.SUN, geo.sample_p, geo.sample_n)
    parts = F.light(geo, vis)
    first = F.first_mesh(scene, geo, parts["rest"], seen)
    outdoor = np.where(first.glow[:, None], 0.0, parts["outdoor"][np.clip(geo.corner, 0, None)])
    plain_rows = F.rows(first, geo, first.v[..., F.SHADE].astype(np.float32), first.v[..., F.REST], outdoor)
    np.save(rows_file, plain_rows)
plain_rows.tofile(outdir / "look.bin")
for spec in sys.argv[3:]:
    name, eye, at, fovy, w, h = spec.split(":")
    job = {"data": "look.bin", "atlas": str(skin.ATLAS), "w": int(w), "h": int(h),
           "eye": [float(x) for x in eye.split(",")], "look": [float(x) for x in at.split(",")],
           "fovy": float(fovy), "out": f"{name}.png", "alb": f"{name}-albedo.png",
           "light": {"sun": F.SUN.tolist(), "sun_e": (F.BRIGHTNESS * F.SUN_PER_BRIGHTNESS * F.SUN_COLOUR).tolist(),
                     "zenith": F.ZENITH.tolist(), "horizon": F.HORIZON.tolist(), "ground": F.GROUND.tolist(),
                     "fog_col": F.FOG_COLOUR.tolist(), "fog_density": F.FOG_DENSITY, "neon": F.NEON,
                     "env_spec": 1.0, "sky_clear": ((F.ZENITH + F.HORIZON) / 2).tolist()}}
    (outdir / "look.json").write_text(json.dumps(job))
    subprocess.run(["node", str(HERE / "futurelook.cjs"), str(outdir / "look.json")], check=True,
                   stdout=subprocess.DEVNULL)
    print("wrote", outdir / f"{name}.png")
