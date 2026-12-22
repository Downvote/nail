#!/usr/bin/env python3
"""Each Meshy slab fitted at its own shape (meshy_fit.py --shape) as the
game's slab, hammer and cube maps (request: "Once you are done, make
versions for cube and hammer, and put the new textures in the game").

    python3 tools/slabs/meshy_looks.py [material ...] [--jobs=N] [--to=DIR]

For every material meshy_fit.py fitted (not the six it left out, nor the
ten removed from the game, tools/removed.py):

- the slab: its maps (assets/maps/meshy_slabs_shape) copied into
  assets/maps/slabs, its slabs.json entry's maps replaced and its length
  recorded ("scale": its share of the block's 7.92 studs, which the game
  sizes the block's mesh by: upload.py writes it to Shared.SlabAsset
  `lengths`, Shared.SlabSkin.sized reads it). Its glow tint and strength
  are kept: no Meshy slab has a glow map, so a glowing material glows only
  as Meshy painted it, and its hammer socket's round glowing pieces in its
  tint (upload.py `glows`);
- its top: the Meshy paint inside the bevel bands, before the slab's edge
  wear (meshy_fit.py's clean top, cut to fit.json "inner"), to
  assets/maps/slabs/tops/Slab<Name>_*.png, slabs.json "top": what
  cubepaint.py paints the material's cube from, worn as a cube is;
- the hammer: that top whole, never cut up ("Make sure patterns dont get
  broken on the hammer"), and never repeated on the head ("textures look
  looped on the hammer, on the head. can you specifically edit hammer
  head textures such that repeating grid patterns dont look looped?"):
  each flat face of the head (basichammer.py; the back face shares the
  shown one's) shows ONE copy, at one scale for every face (the least
  that covers the biggest), the copy running past the face's edges, each
  face its own window on it (the shown face the middle, the top and the
  bottom its upper and lower parts, the ends its left and right), so no
  face shows a seam or a second copy. Elsewhere the picture is mirrored
  on past the shown face's copy, a mirrored copy's bumps leaning the
  other way. Each Meshy top is one picture
  (planks with their knots, a wall of bricks, a heart), which the image
  quilting the other hammers are filled out by (zoomout.py) cuts into
  pieces; and the whole top fits the face only zoomed out about 2.4 times,
  further than zoomout.HAMMER_ZOOM's 1.5. Then moved to the worn layout
  and worn at the hammer's own edges, subtly (wornhammer.dress), to
  assets/maps/parts/Part<Name>_*.png and parts.json.

Then cubepaint.py makes the cubes from the tops, and upload.py sends all
three. --to=DIR writes the three folders under DIR instead (a look first).
"""

from __future__ import annotations

import json
import shutil
import sys
import time
import zlib
from functools import lru_cache
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "maps"))
sys.path.append(str(HERE.parent))

import basichammer  # noqa: E402
import block  # noqa: E402
import ledger  # noqa: E402
import meshy_fit  # noqa: E402
import wornhammer  # noqa: E402
from removed import REMOVED  # noqa: E402

SHAPE = meshy_fit.OUT_SHAPE
# the materials removed from the game (tools/removed.py): no maps for them
DROPPED = frozenset(REMOVED)
MAPS = ("Color", "Normal", "Roughness", "Metalness")
# No slab near white: under the yard's light a near-white slab blooms on the
# bench (tests/specs/Tone.spec.luau keeps every slab's bright end, tools/
# tone.py's 90th percentile of luminance, at most 0.96). A paler slab's
# colour, and its top's (so its hammer and cube match it), is darkened
# evenly, in linear light, until its bright end is BRIGHT_CAP: blankdiamond,
# lonesnowflake and whisperopal, of the materials past 1 in 3 billion.
BRIGHT_CAP = 0.94
FORMS: dict[str, tuple[str, str, str]] = {}  # each material's (head, handle, socket) forms (wornhammer.forms)


def folders(to: Path | None) -> tuple[Path, Path, Path]:
    """Where the slab maps, the tops and the hammer maps go."""
    slabs = (to / "slabs") if to else ROOT / "assets" / "maps" / "slabs"
    parts = (to / "parts") if to else ROOT / "assets" / "maps" / "parts"
    return slabs, slabs / "tops", parts


def stem(name: str, prefix: str = "Slab") -> str:
    return prefix + name[0].upper() + name[1:]


def read(path: Path) -> np.ndarray:
    im = Image.open(path)
    rgb = im.mode not in ("L", "I", "F")
    return np.asarray(im.convert("RGB" if rgb else "L"), np.float32) / 255


def _linear(c: np.ndarray) -> np.ndarray:
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def _srgb(c: np.ndarray) -> np.ndarray:
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.power(np.maximum(c, 0), 1 / 2.4) - 0.055)


def dimming(colour: np.ndarray) -> float:
    """What a slab's colour (float sRGB) is darkened by in linear light so its
    bright end is at most BRIGHT_CAP (1: it isn't)."""
    lin = _linear(np.clip(colour[..., :3], 0, 1))
    lum = lin[..., 0] * 0.2126 + lin[..., 1] * 0.7152 + lin[..., 2] * 0.0722
    end = float(np.percentile(lum, 90))
    return min(1.0, BRIGHT_CAP / end) if end > 0 else 1.0


def dimmed(colour: np.ndarray, k: float) -> np.ndarray:
    return np.clip(_srgb(_linear(np.clip(colour, 0, 1)) * k), 0, 1) if k < 1 else colour


def top(name: str, inner: list[int]) -> dict[str, np.ndarray]:
    """The clean top's maps, cut to inside its bevel bands."""
    x0, y0, x1, y1 = inner
    out = {}
    for m in MAPS:
        path = SHAPE / "clean" / f"{stem(name)}_{m}.png"
        if path.exists():
            out[m] = read(path)[y0:y1, x0:x1].copy()
    return out


FACE_PAD = 6  # texels past a head face's rect its own copy reaches (into its rounded edges)
AROUND = 2  # copies round the shaft
# Which part of the one copy each head face shows (its window's place in the
# room the copy has past the face, across and down: 0 its left or upper
# edge, 1 its right or lower), so neighbouring faces show different parts.
WINDOW = {"shown": (0.5, 0.5), "top": (0.5, 0.0), "bottom": (0.5, 1.0), "end-": (0.0, 0.5), "end+": (1.0, 0.5)}


def _tris(name: str) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """A part's triangles: corners (T,3,3), texels (T,3,2: x, y on the
    slab layout) and unit normals (T,3)."""
    p, uv, _ = basichammer.parts()[name]
    P, U = p.reshape(-1, 3, 3), uv.reshape(-1, 3, 2) * [1, -1] + [0, 1]
    n = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0])
    return P, U * block.ATLAS, n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)


def _rect(U: np.ndarray) -> tuple[int, int, int, int]:
    return (int(np.floor(U[..., 0].min())), int(np.floor(U[..., 1].min())),
            int(np.ceil(U[..., 0].max())), int(np.ceil(U[..., 1].max())))


@lru_cache(maxsize=1)
def head_faces() -> dict[str, tuple[int, int, int, int]]:
    """Where the hammer head's flat faces lie on the slab layout (x0, y0,
    x1, y1 texels): "shown" (+Y, basichammer.py; its back face shares it),
    "top" and "bottom" (-Z, +Z) and the two striking ends (+-X, the
    triangles at the head's very ends; the shoulders of its grooves share
    their texels)."""
    P, U, n = _tris("HammerHead")
    ends = np.abs(P[..., 0]).min(1) > np.abs(P[..., 0]).max() - 0.01
    return {
        "shown": _rect(U[n[:, 1] > 0.9]),
        "top": _rect(U[n[:, 2] < -0.9]),
        "bottom": _rect(U[n[:, 2] > 0.9]),
        "end+": _rect(U[(n[:, 0] > 0.9) & ends]),
        "end-": _rect(U[(n[:, 0] < -0.9) & ends]),
    }


def shown_face() -> tuple[int, int, int, int]:
    return head_faces()["shown"]


@lru_cache(maxsize=1)
def shaft_span() -> tuple[int, int, int, int, int]:
    """The shaft on the slab layout: its length runs along x, its girth
    once round along y. Gives the x span left showing between the collar
    and the grip, the y span of one turn, and the y of its shown (+Y)
    side."""
    P, U, _ = _tris("HammerShaft")
    z, x = P[..., 2].ravel(), U[..., 0].ravel()
    a, b = np.polyfit(z, x, 1)  # texel x from height along the shaft
    lo = basichammer.parts()["HammerCollar"][0].reshape(-1, 3)[:, 2].max()
    hi = basichammer.parts()["HammerGrip"][0].reshape(-1, 3)[:, 2].min()
    y = U[..., 1].ravel()
    front = float(np.median(y[P[..., 1].ravel() > P[..., 1].max() - 0.01]))
    return round(a * lo + b), round(a * hi + b), int(np.floor(y.min())), int(np.ceil(y.max())), round(front)


def cover(faces: dict[str, tuple[int, int, int, int]], W: int, H: int) -> float:
    """The scale at which one copy of a W x H picture covers every face
    (the picture kept its own shape: one scale both ways)."""
    return max(max((x1 - x0) / W, (y1 - y0) / H) for x0, y0, x1, y1 in faces.values())


def _mirrored(n: int, start: int, size: int) -> tuple[np.ndarray, np.ndarray]:
    """For each of n texels along an axis: the texel of a picture `size`
    long, laid from `start` and mirrored to either side over and over, and
    whether it is a mirrored copy."""
    u = np.arange(n) - start
    m = np.mod(u, 2 * size)
    back = m >= size
    return np.where(back, 2 * size - 1 - m, m), back


def _small(both: np.ndarray, s: float) -> np.ndarray:
    H, W = both.shape[:2]
    cw, ch = max(round(W * s), 4), max(round(H * s), 4)
    # (cv2.resize takes at most four channels at once)
    return np.concatenate([cv2.resize(both[..., i:i + 4], (cw, ch), interpolation=cv2.INTER_AREA).reshape(ch, cw, -1)
                           for i in range(0, both.shape[2], 4)], -1)


def _laid(small: np.ndarray, x: int, y: int) -> np.ndarray:
    """The picture laid with a copy's corner at (x, y) and mirrored over
    the whole layout; a mirrored copy's bumps lean the other way."""
    S = block.ATLAS
    ch, cw = small.shape[:2]
    cols, fx = _mirrored(S, x, cw)
    rows, fy = _mirrored(S, y, ch)
    out = small[rows][:, cols]
    out[..., 3] = np.where(fx[None, :], -out[..., 3], out[..., 3])
    out[..., 4] = np.where(fy[:, None], -out[..., 4], out[..., 4])
    return out


def _on_face(small: np.ndarray, rect: tuple[int, int, int, int], where: tuple[float, float]) -> np.ndarray:
    """One copy (already at its scale) over a face it covers, the face
    showing the window `where` on it (WINDOW), mirrored on past it."""
    x0, y0, x1, y1 = rect
    ch, cw = small.shape[:2]
    fx, fy = where
    return _laid(small, round(x0 - fx * (cw - (x1 - x0))), round(y0 - fy * (ch - (y1 - y0))))


def _upright(both: np.ndarray) -> np.ndarray:
    """The picture turned a quarter (its top towards the slab layout's -x,
    which is up the shaft), its bumps turned with it."""
    r = np.rot90(both, 1).copy()
    nx, ny = r[..., 3].copy(), r[..., 4].copy()
    r[..., 3], r[..., 4] = -ny, nx
    return r


def _maps(laid: np.ndarray, metal: bool) -> dict[str, np.ndarray]:
    nx, ny = laid[..., 3], laid[..., 4]
    nz = np.sqrt(np.clip(1 - nx * nx - ny * ny, 0.05 ** 2, 1))
    nrm = np.stack([nx, ny, nz], -1)
    nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
    out = {
        "Color": np.clip(laid[..., :3], 0, 1),
        "Normal": nrm * 0.5 + 0.5,
        "Roughness": np.clip(laid[..., 5], 0.02, 1),
    }
    if metal:
        out["Metalness"] = np.clip(laid[..., 6], 0, 1)
    return out


def hammer(t: dict[str, np.ndarray]) -> tuple[dict[str, np.ndarray], dict[str, dict[str, np.ndarray]]]:
    """The hammer's maps on the slab layout (float images, as paint.finish
    gives them), and the head's and the shaft's own: one copy of the top
    over each face of the head, at one scale, each face its own window on
    it (WINDOW), and whole copies up the shaft (AROUND copies round it, one
    facing the front, as many up it as fill the part left showing); the
    cup, collar and grip take the shown face's copy mirrored on over them."""
    n = t["Normal"] * 2 - 1
    metal = "Metalness" in t
    chans = [t["Color"], n[..., :2], t["Roughness"][..., None]]
    if metal:
        chans.append(t["Metalness"][..., None])
    both = np.concatenate(chans, -1).astype(np.float32)
    faces = head_faces()
    # (a little over, so rounding never leaves a face a texel short of it)
    small = _small(both, 1.02 * cover(faces, both.shape[1], both.shape[0]))
    base = _on_face(small, faces["shown"], WINDOW["shown"])
    head = base.copy()
    S = block.ATLAS
    for face, rect in faces.items():
        x0, y0, x1, y1 = rect
        ys, xs = slice(max(y0 - FACE_PAD, 0), min(y1 + FACE_PAD, S)), slice(max(x0 - FACE_PAD, 0), min(x1 + FACE_PAD, S))
        head[ys, xs] = _on_face(small, rect, WINDOW[face])[ys, xs]
    # the shaft: the picture upright along it
    a, b, g0, g1, front = shaft_span()
    up = _upright(both)
    H, W = up.shape[:2]  # H runs round the shaft, W up it
    k = max(1, round((b - a) / (W * (g1 - g0) / (AROUND * H))))
    small = _small(up, min((g1 - g0) / (AROUND * H), (b - a) / (k * W)))
    ch, cw = small.shape[:2]
    shaft = _laid(small, round((a + b - k * cw) / 2), round(front - ch / 2))
    return _maps(base, metal), {"HammerHead": _maps(head, metal), "HammerShaft": _maps(shaft, metal)}


def _one(job: tuple[str, dict, dict, dict, str]) -> tuple[str, dict, dict]:
    from noise import Noise
    from paint import save

    name, fit, slab_old, part_old, to = job
    slabs, tops, parts = folders(Path(to) if to else None)
    t0 = time.time()
    k = float(fit["scale"])
    # the slab: Meshy's maps on the narrowed block
    for old in slabs.glob(f"{stem(name)}_*.png"):
        old.unlink()
    slabs.mkdir(parents=True, exist_ok=True)
    got = []
    for m in MAPS:
        src = SHAPE / f"{stem(name)}_{m}.png"
        if src.exists():
            shutil.copyfile(src, slabs / src.name)
            got.append(m)
    k_dim = 1.0
    if "Color" in got:
        path = slabs / f"{stem(name)}_Color.png"
        rgba = np.asarray(Image.open(path)).astype(np.float32) / 255
        k_dim = dimming(rgba)
        if k_dim < 1:
            rgba[..., :3] = dimmed(rgba[..., :3], k_dim)
            Image.fromarray(np.round(rgba * 255).astype(np.uint8)).save(path)
    tint = slab_old.get("tint", [1.0, 1.0, 1.0])
    strength = float(slab_old.get("strength", 0.0))
    slab = {"maps": sorted(got), "tint": tint, "strength": strength, "scale": round(k, 4), "top": True}
    # its top, inside the bands, for the cube
    t = top(name, fit["inner"])
    t["Color"] = dimmed(t["Color"], k_dim)
    for old in tops.glob(f"{stem(name)}_*.png"):
        old.unlink()
    save(t, tops, stem(name))
    # the hammer
    laid, own = hammer(t)
    maps = wornhammer.dress(wornhammer.surface(FORMS.get(name, wornhammer.NONE)), laid,
                            Noise(zlib.crc32(name.encode())), own)
    for old in parts.glob(f"{stem(name, 'Part')}_*.png"):
        old.unlink()
    files = save(maps, parts, stem(name, "Part"))
    part = {"maps": sorted(files), "tint": part_old.get("tint", tint), "strength": float(part_old.get("strength", 0.0))}
    dim = f"  dimmed x{k_dim:.3f}" if k_dim < 1 else ""
    print(f"{name}: {time.time() - t0:.1f}s  length {7.92 * k:.2f}  top {t['Color'].shape[1]}x{t['Color'].shape[0]}{dim}",
          flush=True)
    return name, slab, part


def main() -> None:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    jobs = next((int(a.split("=")[1]) for a in sys.argv[1:] if a.startswith("--jobs=")), 3)
    to = next((a.split("=", 1)[1] for a in sys.argv[1:] if a.startswith("--to=")), "")
    slabs, _, parts = folders(Path(to) if to else None)
    fits = json.loads((SHAPE / "fit.json").read_text())
    names = [n for n in (args or sorted(fits)) if n in fits and not fits[n].get("left_out") and n not in DROPPED]
    missing = [n for n in names if fits[n].get("mode") != "shape" or "inner" not in fits[n]]
    if missing:
        raise SystemExit(f"not fitted with --shape (and its clean top) yet: {' '.join(missing[:12])}")
    live_slabs = ROOT / "assets" / "maps" / "slabs" / "slabs.json"
    live_parts = ROOT / "assets" / "maps" / "parts" / "parts.json"
    slab_ledger = json.loads(((slabs / "slabs.json") if (slabs / "slabs.json").exists() else live_slabs).read_text())
    part_ledger = json.loads(((parts / "parts.json") if (parts / "parts.json").exists() else live_parts).read_text())
    FORMS.update(wornhammer.forms())
    # by forms, so a worker's next material mostly reuses its worn layout (wornhammer.surface)
    names.sort(key=lambda n: (FORMS.get(n, wornhammer.NONE), n))
    todo = [(n, fits[n], slab_ledger.get(n, {}), part_ledger.get(n, {}), to) for n in names]
    import multiprocessing as mp

    with mp.get_context("fork").Pool(jobs) as pool:
        for name, slab, part in pool.imap_unordered(_one, todo, chunksize=4):
            slab_ledger[name] = slab
            part_ledger[name] = part
    # only this run's materials, into each ledger as it is now (ledger.merge);
    # a --to folder without one yet starts from a whole copy of the live one
    for path, book in ((slabs / "slabs.json", slab_ledger), (parts / "parts.json", part_ledger)):
        ledger.merge(path, {n: book[n] for n in names} if path.exists() else book)
    print(f"{len(todo)} materials: slab, top and hammer maps; {slabs / 'slabs.json'}, {parts / 'parts.json'}")


if __name__ == "__main__":
    main()
