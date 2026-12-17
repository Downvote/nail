#!/usr/bin/env python3
"""The basic hammer's own maps, for every material: its top zoomed out
further than on its slab (zoomout.HAMMER_ZOOM; requests: "Zoom out to x2,
but only for the hammer", then "1.5x zoom is better. Make it such for all
materials, but only for the hammer texture"), worn at the hammer's own
edges (request: "Add edge weathering on the hammer as well based on the
textures").

paint_slabs.py --hammer paints a material on the slab's layout, its top
zoomed out as far as the hammer wants, then hands the maps here:

  - each part's texels are cut out and moved to the worn layout
    (basichammer.worn_moves: the parts stacked apart, by whole texels), so
    the pattern is the one the slab layout gave, and no two parts share a
    texel;
  - every convex edge of the hammer (uvbake: faces meeting at more than 20
    degrees) is then worn the way the slab's top edges are
    (sheetpaint.weather): the texture itself lighter toward the edge in its
    own colour (paint.rubbed), a
    little rougher there (frosted), and the edge rounded over in the
    normal map.
    Narrower than on the slab (RIM, ROUND), as the hammer's parts are
    smaller. No cracks or moss: those reach half a stud in from the edge,
    more than a hammer's band is wide.

The game wears these maps on the worn meshes (basichammer.WORN), which
block.py exports with the others.
"""

from __future__ import annotations

import json
import subprocess
import sys
from functools import lru_cache
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "maps"))
import basichammer  # noqa: E402
import block  # noqa: E402
from paint import _fill, rounded, rubbed, wear  # noqa: E402
from uvbake import Surface, bake  # noqa: E402

# Subtle (request: "Reduce hammer weathering strength, make it subtler"; it
# was a 0.07-stud band, 0.3 lighter, 0.45 rougher, rounded (0.05, 0.01)).
RIM = 0.055  # studs: the lighter worn band along each edge (the slab's is 0.13)
RIM_LIGHT = 0.14  # this much of the way to full lightness at the edge itself, its own colour kept, as on the slab
RIM_ROUGH = 0.3  # this much rougher at the edge itself (emerald is ~0.1: a sharp glint at 0.2 with the old rounding)
ROUND = (0.04, 0.006)  # the edge rounded over: (studs across, studs down); the slab's (0.09, 0.016)


NONE = ("", "", "")  # the basic hammer's own head, handle and socket


@lru_cache(maxsize=1)
def forms() -> dict[str, tuple[str, str, str]]:
    """Each material's (head, handle, socket) forms, from the game's own
    choice (Shared.Logic.HammerForms, dumped by tools/slabs/forms_dump.luau),
    so its hammer maps are worn at the edges of the shapes it shows."""
    out = subprocess.run(["lune", "run", "tools/slabs/forms_dump"], cwd=HERE.parent.parent,
                         capture_output=True, text=True, check=True).stdout
    return {k: tuple(v) for k, v in json.loads(out).items()}


@lru_cache(maxsize=2)
def surface(forms: tuple[str, str, str] = NONE) -> Surface:
    """Every texel of the worn layout: where it is on the hammer whose
    head, handle and socket are of these forms (basichammer.chosen: a
    material's own, Shared.Logic.HammerForms), and how far from an edge.
    Every form of a part shares its texels, so only one is baked at a time."""
    worn = basichammer.worn_parts()
    meshes = [worn[basichammer.WORN[n]] for n in basichammer.chosen(forms)]
    p = np.concatenate([m[0] for m in meshes])
    uv = np.concatenate([m[1] for m in meshes])
    vn = np.concatenate([m[2] for m in meshes])
    return bake(p, uv, block.ATLAS, normals=vn)


def moved(img: np.ndarray, own: dict[str, np.ndarray] | None = None) -> np.ndarray:
    """A slab-layout map with each part's texels moved to the worn layout
    (half the gap round each part comes along, so its gutter is the
    pattern carried on); the rest filled from the nearest part. A part
    named in `own` is cut from its own slab-layout map instead."""
    out = np.zeros_like(img)
    have = np.zeros(img.shape[:2], bool)
    g = basichammer.WORN_PAD // 2
    S = img.shape[0]
    for part, ((y0, y1, x0, x1), dy, dx) in basichammer.worn_moves().items():
        src = (own or {}).get(part, img)
        y0, y1 = max(y0 - g, 0, -dy), min(y1 + g, S, S - dy)
        x0, x1 = max(x0 - g, 0, -dx), min(x1 + g, S, S - dx)
        out[y0 + dy:y1 + dy, x0 + dx:x1 + dx] = src[y0:y1, x0:x1]
        have[y0 + dy:y1 + dy, x0 + dx:x1 + dx] = True
    return _fill(out, have)


def dress(s: Surface, maps: dict[str, np.ndarray], N,
          own: dict[str, dict[str, np.ndarray]] | None = None) -> dict[str, np.ndarray]:
    """The hammer's maps from the slab-layout ones (float images, as
    paint.finish gives them), moved and worn at the edges. `own` gives some
    parts maps of their own (part name -> maps like `maps`)."""
    own = own or {}
    out = {k: moved(v, {part: m[k] for part, m in own.items()}) for k, v in maps.items()}
    S = s.size
    rim = _fill(s.image(wear(s, N, RIM, breakup=0.5, scale=8.0)), s.near)
    out["Color"] = rubbed(out["Color"], RIM_LIGHT * rim ** 1.2)
    # rougher there (frosted by wear), not smoother as on the slab: smoother,
    # the rounded chamfers caught the light in thin bright lines
    out["Roughness"] = np.clip(out["Roughness"] + RIM_ROUGH * rim, 0.02, 1)
    # the rounding's slope, as paint.finish makes a normal from height,
    # laid on the painted normal (its tilt added to the painted one's)
    H = _fill(s.image(rounded(s, *ROUND)), s.near)
    gy, gx = np.gradient(H)
    tl = _fill(s.image(np.linalg.norm(s.t, axis=1) / S, 1.0), s.near)
    bl = _fill(s.image(np.linalg.norm(s.b, axis=1) / S, 1.0), s.near)
    dT = gx / np.maximum(tl, 1e-6)
    dB = -gy / np.maximum(bl, 1e-6)
    n = out["Normal"] * 2 - 1
    n = np.stack([n[..., 0] - dT, n[..., 1] - dB, n[..., 2]], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    out["Normal"] = n * 0.5 + 0.5
    return out
