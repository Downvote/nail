"""Takes the tray's orange off Meshy slabs.

Meshy textured each tray as one model, so where a slab touched the tray
(its bottom, the foot of its sides, an edge against a tray wall) its
colour map carries the tray's orange wood. This finds those pixels in a
split slab's colour map (tray_split.py's DIR/slabs/<material>.glb) and
moves them to the slab's own colours, keeping their light and dark (a
colour transfer from the tray pixels' statistics to those of the slab's
own pixels near them on the same chart, or to the whole slab's where a
chart is mostly tray), feathered at the edges.

Some slabs also kept a sheet of the tray's floor under them: a thin piece
of the mesh, as wide as the slab, that shows as a ledge round its foot.
A piece of the mesh in the bottom quarter of the slab whose colour is
mostly tray is dropped, and the slab set back down on y = 0.

A slab whose own colour is close to the tray's (copper, amber, oak...)
can't be told from it and is left alone; so is one with no tray pixels.

Usage (from the repository root):
    python3 tools/slabs/tray_bleed.py batch2 slate [material ...]
    python3 tools/slabs/tray_bleed.py batch2            every slab of the batch
Writes DIR/slabs_clean/<material>.glb (DIR: meshy_trays/BATCHv2) and
prints what share of each colour map it moved.
"""

from __future__ import annotations

import sys
from pathlib import Path

import cv2
import numpy as np
import trimesh
from PIL import Image

HERE = Path(__file__).resolve().parent
TRAYS = HERE / "meshy_trays"

# the tray's wood: orange to brown hues, fairly saturated
HUE = (6.0, 42.0)  # degrees
SAT_MIN = 0.32
VAL = (0.18, 0.98)
# a slab whose own pixels are this much tray-coloured is the tray's colour
OWN_LIMIT = 0.45
FEATHER = 3.0  # px
TRAY_HUE = 62.0  # the tray's hue in Lab (atan2 of b over a), degrees
LOOSE_SAT = 0.08  # the saturation floor on a cool or grey slab
SPREAD = 0.6
NEAR = 40.0  # px: how far round a tray pixel its chart's own colours are taken from
CHART_OWN = 0.2  # a chart with less of its own colour than this takes the whole slab's
FLOOR_TOP = 0.25  # a tray piece of the mesh below this share of the slab's height
FLOOR_TRAY = 0.5  # ...whose map is at least this much tray is the tray's floor
# slabs as orange as the tray whose edges are another colour, so OWN_LIMIT
# doesn't catch them: their paint is their own and stays. (Moving afterglow's
# onto its few edge pixels' colours turned it pink, with a bar of pure blue
# across the middle that offcolour.py then made magenta.)
LEAVE = ("afterglow",)


def tray_mask(rgb: np.ndarray, sat_min: float = SAT_MIN) -> np.ndarray:
    """How tray-like each pixel is, 0 to 1 (soft at the window's edges)."""
    hsv = cv2.cvtColor(rgb, cv2.COLOR_RGB2HSV_FULL).astype(np.float32)
    h = hsv[..., 0] * 360 / 256
    s = hsv[..., 1] / 255
    v = hsv[..., 2] / 255
    lo, hi = HUE
    mid, half = (lo + hi) / 2, (hi - lo) / 2
    dh = np.abs(h - mid)
    in_hue = np.clip((half + 6 - dh) / 6, 0, 1)
    in_sat = np.clip((s - sat_min) / 0.08 + 0.5, 0, 1)
    in_val = ((v > VAL[0]) & (v < VAL[1])).astype(np.float32)
    return in_hue * in_sat * in_val


def background(rgb: np.ndarray) -> np.ndarray:
    """The padding round the charts: the map's commonest colour, flat."""
    q = (rgb // 4).reshape(-1, 3)
    vals, counts = np.unique(q, axis=0, return_counts=True)
    bg = vals[counts.argmax()]
    return np.all(np.abs(rgb // 4 - bg) <= 1, axis=-1)


def clean(rgb: np.ndarray) -> tuple[np.ndarray, float, str]:
    m = tray_mask(rgb)
    pad = background(rgb)
    m[pad] = 0
    covered = ~pad
    tray = m > 0.5
    own = covered & (m < 0.1)
    share = float(tray.sum() / max(covered.sum(), 1))
    if tray.sum() < 50:
        return rgb, 0.0, "no tray colour"
    if share > OWN_LIMIT or own.sum() < 500:
        return rgb, 0.0, f"left alone: {share:.0%} tray-coloured, too close to the tray"
    lab = cv2.cvtColor(rgb, cv2.COLOR_RGB2LAB).astype(np.float32)
    # a cool slab (its own hue far from the tray's): the tray's dull,
    # shadowed browns count too
    a, b = lab[own][:, 1].mean() - 128, lab[own][:, 2].mean() - 128
    own_hue = np.degrees(np.arctan2(b, a)) % 360
    if min(abs(own_hue - TRAY_HUE), 360 - abs(own_hue - TRAY_HUE)) > 70 or np.hypot(a, b) < 6:
        m = np.maximum(m, tray_mask(rgb, LOOSE_SAT))
        m[pad] = 0
        tray = m > 0.5
        own = covered & (m < 0.1)
        share = float(tray.sum() / max(covered.sum(), 1))
    src_mu, src_sd = lab[tray].mean(0), lab[tray].std(0) + 1e-3
    dst_mu, dst_sd = lab[own].mean(0), lab[own].std(0) + 1e-3
    # the tray's light and dark at a little under the slab's own spread:
    # its shadowed corners shouldn't come out as stains
    moved = (lab - src_mu) / src_sd * dst_sd * SPREAD + dst_mu
    # on a chart with enough of the slab's own colour, the colours next to
    # the tray pixels instead (a dark patch on a pale face comes out pale)
    n, charts = cv2.connectedComponents(covered.astype(np.uint8), connectivity=8)
    for c in range(1, n):
        here = charts == c
        t_here = tray & here
        if t_here.sum() < 20:
            continue
        o_here = (own & here).astype(np.float32)
        if o_here.sum() < max(200.0, CHART_OWN * here.sum()):
            continue
        k = cv2.GaussianBlur(o_here, (0, 0), NEAR) + 1e-6
        mu = np.stack([cv2.GaussianBlur(lab[..., i] * o_here, (0, 0), NEAR) / k for i in range(3)], -1)
        sq = np.stack([cv2.GaussianBlur(lab[..., i] ** 2 * o_here, (0, 0), NEAR) / k for i in range(3)], -1)
        sd = np.sqrt(np.maximum(sq - mu**2, 1.0))
        s_mu, s_sd = lab[t_here].mean(0), lab[t_here].std(0) + 1e-3
        local = (lab - s_mu) / s_sd * sd * SPREAD + mu
        moved[here] = local[here]
    moved = cv2.cvtColor(np.clip(moved, 0, 255).astype(np.uint8), cv2.COLOR_LAB2RGB).astype(np.float32)
    w = cv2.GaussianBlur(m, (0, 0), FEATHER)
    w = np.maximum(w, m)[..., None] * covered[..., None]
    out = rgb.astype(np.float32) * (1 - w) + moved * w
    return np.clip(out, 0, 255).round().astype(np.uint8), share, "cleaned"


def drop_floor(mesh: trimesh.Trimesh, rgb: np.ndarray) -> int:
    """Drops the tray floor's pieces from the mesh; how many faces went."""
    m = tray_mask(rgb, LOOSE_SAT)
    m[background(rgb)] = 0
    H, W = m.shape
    uv = np.asarray(mesh.visual.uv)
    px = np.clip((uv[:, 0] % 1) * (W - 1), 0, W - 1).astype(int)
    py = np.clip((1 - uv[:, 1] % 1) * (H - 1), 0, H - 1).astype(int)
    tray_v = m[py, px]
    y = mesh.vertices[:, 1]
    lo, height = y.min(), np.ptp(y)
    keep = np.ones(len(mesh.faces), bool)
    pieces = trimesh.graph.connected_components(mesh.face_adjacency, nodes=np.arange(len(mesh.faces)))
    for faces in pieces:
        verts = np.unique(mesh.faces[faces])
        if y[verts].max() - lo < FLOOR_TOP * height and tray_v[verts].mean() >= FLOOR_TRAY:
            keep[faces] = False
    if keep.all():
        return 0
    mesh.update_faces(keep)
    mesh.remove_unreferenced_vertices()
    mesh.apply_translation([0, -mesh.vertices[:, 1].min(), 0])
    return int((~keep).sum())


def main() -> None:
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    batch = sys.argv[1]
    folder = TRAYS / f"{batch}v2"
    names = sys.argv[2:] or sorted(p.stem for p in (folder / "slabs").glob("*.glb"))
    out_dir = folder / "slabs_clean"
    out_dir.mkdir(exist_ok=True)
    for name in names:
        mesh = trimesh.load(folder / "slabs" / f"{name}.glb", force="mesh")
        mat = mesh.visual.material
        rgb = np.asarray(mat.baseColorTexture.convert("RGB"))
        gone = drop_floor(mesh, rgb)
        fixed, share, what = (rgb, 0.0, "left alone: its own orange") if name in LEAVE else clean(rgb)
        mat = mesh.visual.material
        mat.baseColorTexture = Image.fromarray(fixed)
        mesh.export(out_dir / f"{name}.glb")
        print(
            f"{name:18s} {what}"
            + (f", {share:.0%} of the map moved" if what == "cleaned" else "")
            + (f", tray floor dropped ({gone} faces)" if gone else "")
        )


if __name__ == "__main__":
    main()
