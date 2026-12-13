#!/usr/bin/env python3
"""Every material's hammer, made from the reference-sheet hammers.

Meshy made one hammer for each hammer on the top rows of the two reference
sheets ("Modular Fantasy Hammers - Theme Lineup" and "Modular Hammer Asset
Reference - Expanded Themes"): 39 of them, tools/hammers/meshy_sheet/<id>,
their prompts meshy_prompts.json `_sheet` (request: "Send meshy the
hammers on the top of the reference sheets, one prompt for each hammer.
Then, modify them to fit other materials. All hammer models should use
this instead"). meshy_import.py puts each in hammer space, simplified and
re-baked; `fix` sets it right for the game. Every material's hammer is one
of them, its base, changed to fit it:

  base     a sheet hammer whose theme suits the material (THEMES: the
           families it serves and the words that call for it, found in
           the material's id or name), its head's colour near the
           material's slab; each base serves as few materials as can be;
  shape    the head lengthened or shortened to the painted hammer's head
           (hammers.py), made taller or flatter, deeper or thinner, bellied
           or flared toward its faces, and the handle thicker or thinner:
           amounts drawn from the material's id;
  texture  the head's main material (its biggest colour, the base's own
           paint) repainted with the material's slab (its top face, seen
           from three sides), keeping Meshy's shading, edges and scratches;
           roughness and metalness from the slab too; trim (bands, caps,
           rivets) and the handle kept;
  socket   the sheet's gem cup under the head drawn in to a collar round
           the handle: the game seats a socket of its own there
           (sockets.py), so a built hammer has one, not two;
  glow     the sheet hammers' round gems (`gems`): lit in the material's
           glow colour where the material glows, otherwise gems of the
           material's own colour, unlit. On a base without gems, a glowing
           material gets a round gem set in the middle of each striking
           face. Nothing else glows.

Every hammer's colour map, Meshy's own and the derived, is made lighter
and a little calmer (tools/maps/style.py `lighten`), has its green growth
turned toward olive (style.py `natural`) and its blacks lifted
(tools/maps/levels.py `lift`) before it is written or drawn: no hammer has
a part that reads as black. Its other maps are left as they are. A derived
head is painted with its slab's colour calmed the same way as the slab
(its off-colour spots and its moss).

It writes every hammer, Meshy's own and the derived, as meshy_import.py
does (out/meshy<k>.fbx, out/meshy.json, assets/maps/hammers/), and review
sheets, out/derive_sheet<k>.png.

    python3 tools/hammers/meshy_derive.py                 # every hammer
    python3 tools/hammers/meshy_derive.py --sheet ash elm # review renders of some only
    python3 tools/hammers/meshy_derive.py --bases         # review renders of the bases, as fixed
"""

from __future__ import annotations

import argparse
import pickle
import re
import sys
import zlib
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import meshy_import as mi  # noqa: E402  (puts tools/maps, tools/bosses on the path)

sys.path.insert(0, str(HERE.parent / "slabs"))

ROOT = mi.ROOT
CONFIG = ROOT / "src" / "shared" / "Config.luau"
SLAB_MAPS = ROOT / "assets" / "maps" / "slabs"
# the slabs' colour as painted, before levelling (tools/slabs/paint_slabs.py):
# bases are matched and heads painted by it, so levelling the slabs leaves
# every hammer's base, shape and repainted share as they were
SLAB_PAINTED = SLAB_MAPS / "painted"
CACHE = "built.pkl"  # each Meshy hammer's import, kept beside its model (not in git)
ALIAS = {"rusty": "rustyiron"}  # the starter hammer is rusty iron
SPAN = 3.5  # studs across the slab's top face, as painted on a head
GEM = 0.3  # a face gem's radius, as a share of the face's smaller side
# Meshy hammers not used (the material's hammer is derived, as the rest are)
REJECT = {
    "rustyiron": "a flat board on the end of the handle for a head",
    "sandstone": "a second block on the end of the handle",
    "ebonwood": "the head stands along the handle, at its foot",
    "funguswood": "the head stands along the handle, at its foot",
    "chaoscrystal": "a crystal spike, no striking faces",
    "galaxycrystal": "a round paddle",
    # regenerated with stricter wording (meshy_prompts.json "_style_strict"), and still wrong
    "blackhole": "a ball on a short stick, taken for the head",
    "coral": "a spiked coral ball: a mace",
    "starstone": "the head halfway down the handle",
    "sunstone": "a lantern of stacked boxes, no striking faces",
}

_MATERIAL = re.compile(r'\bm\(\s*"(\w+)",\s*"([^"]*)",\s*([0-9e.+_]+),\s*"(\w+)",\s*"(#[0-9A-Fa-f]{6})"')


def _unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


# ---------------------------------------------------------------- catalogue


def catalogue() -> dict[str, dict]:
    """Every hammer's material: name, chance, kind and colour (Shared.Config)."""
    out = {}
    for hid, name, chance, kind, hexc in _MATERIAL.findall(CONFIG.read_text()):
        out[hid] = {"name": name, "chance": float(chance.replace("_", "")), "kind": kind, "hex": hexc}
    for hid, mid in ALIAS.items():
        out[hid] = dict(out[mid])
    return out


def glow_of(hid: str):
    return mi.glow_of(ALIAS.get(hid, hid))


_TOP = None
_SWATCH: dict[str, dict] = {}


def top_rect() -> tuple[int, int, int, int]:
    """The slab texture's top face: x, y, w, h in texels (tools/slabs/block.py)."""
    global _TOP
    if _TOP is None:
        import block

        cs, _ = block.build()
        _TOP = next(c for c in cs if c.name == "y+").rect
    return _TOP


def swatch(hid: str) -> dict[str, np.ndarray]:
    """The material's slab, its top face: Color, Roughness, Metalness, and
    Paint (the colour calmed, as on the slab)."""
    mid = ALIAS.get(hid, hid)
    if mid in _SWATCH:
        return _SWATCH[mid]
    stem = "Slab" + mid[0].upper() + mid[1:]
    x, y, w, h = top_rect()
    out = {}
    for m in ("Color", "Roughness", "Metalness"):
        f = (SLAB_PAINTED if m == "Color" else SLAB_MAPS) / f"{stem}_{m}.png"
        if f.exists():
            out[m] = np.asarray(Image.open(f).crop((x, y, x + w, y + h)), np.float32) / 255.0
    if "Color" not in out:
        raise SystemExit(f"no slab for {hid}: {f.parent / (stem + '_Color.png')}")
    # the colour the head is painted with: as the slab's, its off-colour
    # spots and green growth calmed (tools/maps/style.py `natural`); the
    # rest (which base a hammer is made from) goes by the colour as painted
    import style  # tools/maps, on the path through meshy_import

    e = SLAB_MAPS / f"{stem}_Emissive.png"
    glow = None
    if e.exists():
        em = np.asarray(Image.open(e).convert("L").crop((x, y, x + w, y + h)), np.float32) / 255.0
        glow = np.clip(em * 4, 0, 1)
    out["Paint"] = style.natural(out["Color"], glow)
    _SWATCH[mid] = out
    return out


def lab(rgb):
    from skimage.color import rgb2lab

    return rgb2lab(np.clip(rgb, 0, 1).reshape(-1, 1, 3)).reshape(np.shape(rgb))


def rgb(lab_):
    from skimage.color import lab2rgb

    return lab2rgb(np.asarray(lab_, float).reshape(-1, 1, 3)).reshape(np.shape(lab_))


def slab_lab(hid: str) -> np.ndarray:
    c = swatch(hid)["Color"]
    return lab(c.reshape(-1, 3)[:: 97]).mean(0)


# ---------------------------------------------------------------- bases


def base_ids() -> list[str]:
    return sorted(d.name for d in mi.MESHY.iterdir()
                  if d.is_dir() and (d / "model.glb").exists() and d.name not in REJECT)


def base(hid: str) -> dict:
    """Meshy's hammer imported (meshy_import.build), cached beside its model."""
    model = mi.MESHY / hid / "model.glb"
    key = (model.stat().st_mtime_ns, Path(mi.__file__).stat().st_mtime_ns)
    cache = mi.MESHY / hid / CACHE
    if cache.exists():
        with cache.open("rb") as fh:
            got = pickle.load(fh)
        if got.get("key") == key:
            return got["built"]
    built = mi.build(hid)
    with cache.open("wb") as fh:
        pickle.dump({"key": key, "built": built}, fh)
    return built


def assign(cat: dict, bases: dict[str, dict], targets: list[str]) -> dict[str, str]:
    """Each derived material's base: same kind, glowing alike, slab colour
    near, and as few materials to a base as can be."""
    ref = {b: slab_lab(b) for b in bases}
    uses = {b: 0 for b in bases}
    out = {}
    for t in sorted(targets, key=lambda t: (cat[t]["chance"], t)):
        want = slab_lab(t)
        glows = glow_of(t)[1] > 0

        def cost(b):
            same = cat[b]["kind"] == cat[t]["kind"]
            lit = ("Emissive" in bases[b]["maps"]) == glows
            return (0 if same else 100) + (0 if lit else 30) + 0.5 * float(np.linalg.norm(want - ref[b])) + 22 * uses[b]

        b = min(sorted(bases), key=cost)
        uses[b] += 1
        out[t] = b
    return out


def makes(plan: dict[str, str]) -> dict[str, str]:
    """Each derived hammer's make of head (VARIANTS): those from the same
    base take them in turn, in an order drawn from the base's id."""
    out = {}
    by_base: dict[str, list[str]] = {}
    for t in sorted(plan):
        by_base.setdefault(plan[t], []).append(t)
    for b, ts in by_base.items():
        order = list(np.random.default_rng(zlib.crc32(b.encode())).permutation(VARIANTS))
        for i, t in enumerate(ts):
            out[t] = str(order[i % len(order)])
    return out


# ---------------------------------------------------------------- shape

# Meshy's hammers set right before anything is made from them (later
# requests: "some hammers still have heads that are too big, like brick and
# moonrock and oak, and birch's head looks too thin and small"; "lightning's
# handle is also too thick, and you should also cut off the spires off
# hammers that have them above their heads"; "make sure every hammer has a
# distinct head and suitable handle").
HEAD_FIX = {  # the head's length, depth and height, scaled from where it meets the handle
    "brick": (0.95, 0.95, 0.6),
    "moonrock": (0.82, 0.6, 0.68),
    "oak": (0.86, 0.85, 0.72),
    "birch": (1.06, 2.2, 1.4),
}
HANDLE_FIX = {"lightning": 0.5}  # the handle's thickness, scaled (and then kept in GRIP)
# a neck too thick under the head (a piece from inside the head down the
# handle, much wider than the grip at its top): narrowed to this at its top,
# tapering back to its own width at its foot
NECK_FIX = {"lightning": 0.4}
HEAD_SIZE = 1.75  # no head bigger than this (the cube root of its length x depth x height, studs)
GRIP = (0.18, 0.25)  # a grip's half thickness (studs, at size 1) is kept in this range
SPIRE_WIDTH = 0.55  # above the head, a section narrower than this share of the head is a spire...
SPIRE_RISE = 0.3  # ...cut off if it rises more than this (studs) above the head
BLEND = 0.08  # the head's changes fade out over this far either side of where it meets the handle
# The foot of a handle (below FOOT_FROM of the way from the head to the
# grip's end) drawn in toward the handle's axis wherever it is wider than
# FOOT_KNEE times the grip, softly, to at most FOOT_MAX times: a bell, a
# stand or a little hammer head on the end of the handle read as the head,
# the hammer held upside down (request: "some hammers are reversed").
FOOT_FROM = 0.55
FOOT_KNEE = 1.2
FOOT_MAX = 1.6

# Every hammer made from the same Meshy hammer gets a head of a different
# make (`assign` hands them out in turn), on top of its own size: no two heads
# alike.
VARIANTS = ("long", "stout", "flared", "tapered", "barrel", "waisted", "peen", "round", "square", "lopsided")


def head_weight(z: np.ndarray, zb: float) -> np.ndarray:
    """1 above where the head meets the handle (z < zb: +Z runs down the
    handle), 0 below, blended over BLEND either side."""
    return np.clip((zb + BLEND - z) / (2 * BLEND), 0.0, 1.0)


def grip(v: np.ndarray, zb: float) -> tuple[float, float, float]:
    """The grip's half thickness and its axis (x, y): the median over slices
    of the handle below the head."""
    z = v[:, 2]
    widths, cx, cy = [], [], []
    for z0 in np.linspace(zb + 0.6, mi.GRIP_END - 0.6, 25):
        m = np.abs(z - z0) < 0.12
        if m.sum() >= 3:
            q = v[m]
            widths.append(0.5 * max(np.ptp(q[:, 0]), np.ptp(q[:, 1])))
            cx.append(0.5 * (q[:, 0].min() + q[:, 0].max()))
            cy.append(0.5 * (q[:, 1].min() + q[:, 1].max()))
    if not widths:
        return 0.2, 0.0, 0.0
    return float(np.median(widths)), float(np.median(cx)), float(np.median(cy))


def set_grip(v: np.ndarray, zb: float, scale: float = 1.0) -> tuple[np.ndarray, float]:
    """The handle thickened or thinned by `scale`, then into GRIP; the head
    is left as it is. Returns the mesh and the grip's final half thickness."""
    g, cx, cy = grip(v, zb)
    want = float(np.clip(g * scale, *GRIP))
    k = want / max(g, 1e-6)
    w = 1.0 - head_weight(v[:, 2], zb)
    out = v.copy()
    out[:, 0] = v[:, 0] + w * (cx + (v[:, 0] - cx) * k - v[:, 0])
    out[:, 1] = v[:, 1] + w * (cy + (v[:, 1] - cy) * k - v[:, 1])
    return out, want


def tame_foot(v: np.ndarray, zb: float) -> tuple[np.ndarray, float]:
    """The handle's foot drawn in (see FOOT_MAX): each point's distance from
    the handle's axis, past FOOT_KNEE x the grip, eased toward FOOT_MAX x
    the grip, so a foot keeps its shape, only slimmer. Blended in over a
    short way at FOOT_FROM. Returns the mesh and how wide the foot was
    (x the grip)."""
    g, cx, cy = grip(v, zb)
    z0 = zb + FOOT_FROM * (mi.GRIP_END - zb)
    w = np.clip((v[:, 2] - z0) / 0.25, 0.0, 1.0)
    dx, dy = v[:, 0] - cx, v[:, 1] - cy
    r = np.hypot(dx, dy)
    knee, top = FOOT_KNEE * g, FOOT_MAX * g
    eased = np.where(r > knee, knee + (top - knee) * np.tanh((r - knee) / (top - knee)), r)
    k = 1.0 + w * (eased / np.maximum(r, 1e-9) - 1.0)
    out = v.copy()
    out[:, 0] = cx + dx * k
    out[:, 1] = cy + dy * k
    foot = w > 0
    return out, float(r[foot].max() / g) if foot.any() else 0.0


def _section_width(p: np.ndarray, z0: float) -> float:
    """How wide (along X) the mesh is where the plane z = z0 cuts it."""
    xs = []
    for i, j in ((0, 1), (1, 2), (2, 0)):
        za, zc = p[:, i, 2], p[:, j, 2]
        m = (za - z0) * (zc - z0) <= 0
        m &= np.abs(zc - za) > 1e-9
        if m.any():
            t = (z0 - za[m]) / (zc[m] - za[m])
            xs.append(p[m, i, 0] + t * (p[m, j, 0] - p[m, i, 0]))
    if not xs:
        return 0.0
    x = np.concatenate(xs)
    return float(x.max() - x.min())


def slim_neck(v: np.ndarray, f: np.ndarray, zb: float, k: float) -> tuple[np.ndarray, int]:
    """Every neck (see NECK_FIX) narrowed toward the handle's axis, and what
    sits on it with it. Returns (v, necks narrowed)."""
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components

    g, cx, cy = grip(v, zb)
    e = np.concatenate([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]])
    n = len(v)
    _, lab = connected_components(coo_matrix((np.ones(len(e)), (e[:, 0], e[:, 1])), shape=(n, n)), directed=False)
    out = v.copy()
    count = 0
    for piece in np.unique(lab[np.unique(f)]):
        m = lab == piece
        z = v[m, 2]
        z0, z1 = float(z.min()), float(z.max())
        if not (z0 < zb + 0.2 and z1 > zb + 1.0):
            continue
        top = m & (v[:, 2] < z0 + 0.15)
        r = np.hypot(v[top, 0] - cx, v[top, 1] - cy)
        if r.max() < 1.8 * g:
            continue
        count += 1
        # the neck, and anything in the handle beside it (studs on it)
        near = (v[:, 2] > zb) & (v[:, 2] < z1) & (np.hypot(v[:, 0] - cx, v[:, 1] - cy) < 1.3 * r.max())
        sel = m | (near & (head_weight(v[:, 2], zb) < 0.5))
        t = np.clip((v[sel, 2] - z0) / (z1 - z0), 0, 1)
        sc = k + (1 - k) * t
        out[sel, 0] = cx + (v[sel, 0] - cx) * sc
        out[sel, 1] = cy + (v[sel, 1] - cy) * sc
    return out, count


def cut_spire(v: np.ndarray, f: np.ndarray, zb: float) -> tuple[np.ndarray, np.ndarray, float]:
    """Anything rising above the head as a spire (narrower than SPIRE_WIDTH
    of the head, more than SPIRE_RISE high) cut off at the head's top: each
    piece of it above the cut collapses to the middle of its foot, so the
    faces that climbed to it close the top like a low lid, and the faces
    wholly above go. Returns the mesh, the triangles kept and how high the
    spire rose (0 if none)."""
    p = v[f]
    top = float(p[:, :, 2].min())
    levels = np.arange(zb - 0.02, top - 0.02, -0.02)
    if len(levels) < 3:
        return v, np.ones(len(f), bool), 0.0
    widths = np.array([_section_width(p, z0) for z0 in levels])
    widest = int(np.argmax(widths))
    narrow = np.flatnonzero(widths[widest:] < SPIRE_WIDTH * widths[widest])
    if not len(narrow):
        return v, np.ones(len(f), bool), 0.0
    cut = float(levels[widest + narrow[0]])
    rise = cut - top
    if rise <= SPIRE_RISE:
        return v, np.ones(len(f), bool), 0.0
    import scipy.sparse as sp
    from scipy.sparse.csgraph import connected_components

    above = v[:, 2] < cut
    ia = np.flatnonzero(above)
    idx = np.full(len(v), -1)
    idx[ia] = np.arange(len(ia))
    rows, cols = [], []
    for i, j in ((0, 1), (1, 2), (2, 0)):
        m = above[f[:, i]] & above[f[:, j]]
        rows.append(idx[f[m, i]])
        cols.append(idx[f[m, j]])
    r, c = np.concatenate(rows), np.concatenate(cols)
    graph = sp.csr_matrix((np.ones(len(r)), (r, c)), shape=(len(ia), len(ia)))
    _, lab = connected_components(graph, directed=False)
    out = v.copy()
    for k in np.unique(lab):
        piece = ia[lab == k]
        out[piece] = (v[piece, 0].mean(), v[piece, 1].mean(), cut)
    q = out[f]
    area = np.linalg.norm(np.cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 0]), axis=1)
    keep = ~above[f].all(1) & (area > 1e-9)  # what collapsed to a point or a line goes too
    return out, keep, rise


def _rebuild(b: dict, v: np.ndarray, f: np.ndarray, keep: np.ndarray | None = None) -> dict:
    """b with its mesh moved to v (and only the triangles kept): normals,
    the head (whatever lies above where it meets the handle) and the head's
    measurements made again. The maps are the same: the UVs do not change."""
    uv = b["uv"]
    if keep is not None:
        f, uv = f[keep], uv[keep]
    p = v[f]
    head = p[:, :, 2].mean(1) < float(b["bottom"])
    vn = mi.meshy_bake.corner_normals(v, f)
    return {**b, "v": v, "f": f, "p": p, "uv": uv, "vn": vn, "head": head, **mi.measure(p, head)}


def head_size(v: np.ndarray, f: np.ndarray, zb: float) -> float:
    """The cube root of the head's length x depth x height."""
    q = v[f]
    q = q[q[:, :, 2].mean(1) < zb].reshape(-1, 3)
    return float(np.prod(np.ptp(q, axis=0)) ** (1 / 3))


def shrink_head(v: np.ndarray, zb: float, k: float) -> np.ndarray:
    """The head made smaller by k: less along its length, so its faces stay
    where the hammer strikes."""
    w = head_weight(v[:, 2], zb)[:, None]
    moved = np.stack([v[:, 0] * k**0.5, v[:, 1] * k, zb + (v[:, 2] - zb) * k], 1)
    return v + w * (moved - v)


# a head whose middle (along the handle) is further than this from the
# origin is moved back to it (see recentre)
CENTRE_TOL = 0.1


def recentre(v: np.ndarray, f: np.ndarray, zb: float) -> tuple[np.ndarray, float, float]:
    """The head's middle along the handle put back at the origin, as the game
    expects (it poses a hammer by its head's centre): cutting a spire off the
    top, or resizing the head toward where it meets the handle, leaves it
    lower. The head (and anything above it) moves whole; the handle is
    stretched or squeezed to meet it, so the grip still ends at GRIP_END.
    Returns the mesh, where the head now meets the handle, and how far the
    head moved (0 if it was close enough)."""
    q = v[f]
    hz = q[q[:, :, 2].mean(1) < zb][:, :, 2]
    mid = 0.5 * (float(hz.min()) + float(hz.max()))
    if abs(mid) <= CENTRE_TOL:
        return v, zb, 0.0
    end = mi.GRIP_END
    nb = zb - mid
    z = v[:, 2]
    out = v.copy()
    out[:, 2] = np.where(z < zb, z - mid, nb + (z - zb) * (end - nb) / (end - zb))
    return out, nb, mid


def fix(b: dict, hid: str) -> dict:
    """A Meshy hammer set right: its head resized (HEAD_FIX), its grip into
    GRIP, its foot no wider than FOOT_MAX, any spire above its head cut off."""
    v, f = b["v"].copy(), b["f"]
    zb = float(b["bottom"])
    if hid in HEAD_FIX:
        sx, sy, sz = HEAD_FIX[hid]
        w = head_weight(v[:, 2], zb)[:, None]
        moved = np.stack([v[:, 0] * sx, v[:, 1] * sy, zb + (v[:, 2] - zb) * sz], 1)
        v = v + w * (moved - v)
    g0 = grip(v, zb)[0]
    v, g = set_grip(v, zb, HANDLE_FIX.get(hid, 1.0))
    v, foot = tame_foot(v, zb)
    necks = 0
    if hid in NECK_FIX:
        v, necks = slim_neck(v, f, zb, NECK_FIX[hid])
    v, keep, rise = cut_spire(v, f, zb)
    # a head too big for its handle made smaller
    size = head_size(v, f[keep], zb)
    k = min(1.0, HEAD_SIZE / size) ** 1.2 if hid not in HEAD_FIX else 1.0
    if k < 1.0:
        v = shrink_head(v, zb, k)
    v, zb2, moved = recentre(v, f[keep], zb)
    notes = []
    if hid in HEAD_FIX:
        notes.append("head x{:.2f} long, x{:.2f} deep, x{:.2f} tall".format(*HEAD_FIX[hid]))
    if abs(g - g0) > 1e-3:
        notes.append(f"grip {g0:.2f} -> {g:.2f}")
    if foot > FOOT_KNEE:
        notes.append(f"foot x{foot:.2f} the grip -> at most x{FOOT_MAX:g}")
    if necks:
        notes.append(f"the neck under the head x{NECK_FIX[hid]:.2f} at its top")
    if rise:
        notes.append(f"a spire {rise:.2f} high cut off")
    if k < 1.0:
        notes.append(f"head {size:.2f} -> {size * k ** (5 / 6):.2f}")
    if moved:
        notes.append(f"head moved {-moved:+.2f} back round the origin")
    if notes:
        print(f"{hid}: " + "; ".join(notes))
    return _rebuild({**b, "bottom": zb2}, v, f, keep)


def variant(name: str, v: np.ndarray, w: np.ndarray, zb: float) -> np.ndarray:
    """The head (weight w) of one make: see VARIANTS."""
    hv = w > 0.5
    x, y, z = v[:, 0], v[:, 1], v[:, 2]
    hx = float(np.abs(x[hv]).max())
    top = float(z[hv].min())
    zc = 0.5 * (top + zb)
    ry = max(float(np.abs(y[hv]).max()), 1e-6)
    rz = max(0.5 * (zb - top), 1e-6)
    u = np.clip(x / hx, -1.0, 1.0)
    ky = kz = np.ones(len(v))
    sx = 1.0
    if name == "long":
        sx, ky, kz = 1.4, ky * 0.8, kz * 0.8
    elif name == "stout":
        sx, ky, kz = 0.74, ky * 1.18, kz * 1.18
    elif name == "flared":  # faces wider than the middle
        ky = kz = 0.76 + 0.52 * u**4
    elif name == "tapered":  # faces narrower than the middle
        ky = kz = 1.16 - 0.52 * u**2
    elif name == "barrel":
        ky = kz = 0.92 + 0.34 * (1 - u**2)
    elif name == "waisted":
        ky = kz = 0.64 + 0.46 * u**2
    elif name == "peen":  # the back end (+X) narrows to a wedge
        t = np.clip((u - 0.05) / 0.95, 0, 1)
        ky, kz = 1.0 - 0.25 * t, 1.0 - 0.78 * t**1.2
    elif name == "lopsided":  # the striking face (-X) bigger than the back
        ky = kz = 1.0 - 0.34 * u
    dy, dz = y / ry, (z - zc) / rz
    if name in ("round", "square"):
        r2 = np.hypot(dy, dz)
        rinf = np.maximum(np.abs(dy), np.abs(dz))
        ok = r2 > 1e-6
        k = np.ones(len(v))
        if name == "round":  # a block's corners pulled in toward a cylinder
            k[ok] = 0.12 + 0.88 * rinf[ok] / r2[ok]
        else:  # a cylinder's sides pushed out toward a block
            k[ok] = 0.25 + 0.75 * np.minimum(r2[ok] / np.maximum(rinf[ok], 1e-6), 1.42)
        ky = kz = k
    moved = np.stack([x * sx, y * ky, zc + (z - zc) * kz], 1)
    return v + w[:, None] * (moved - v)


def shape(b: dict, hid: str, base_id: str, make: str):
    """The base's mesh, reshaped for hid: (v, p, vn, head, how)."""
    rng = np.random.default_rng(zlib.crc32(hid.encode()))
    v, f = b["v"].copy(), b["f"]
    zb = float(b["bottom"])
    w = head_weight(v[:, 2], zb)
    v = variant(make, v, w, zb)
    sx = np.clip(mi.painted_head(hid) / mi.painted_head(base_id) * rng.uniform(0.93, 1.07), 0.85, 1.2)
    sy = rng.uniform(0.88, 1.15)
    sz = rng.uniform(0.88, 1.15)
    x, y, z = v[:, 0], v[:, 1], v[:, 2]
    moved = np.stack([x * sx, y * sy, zb + (z - zb) * sz], 1)
    v = v + w[:, None] * (moved - v)
    size = head_size(v, f, zb)
    if size > HEAD_SIZE * 1.06:
        v = shrink_head(v, zb, (HEAD_SIZE * 1.06 / size) ** 1.2)
    st = rng.uniform(0.85, 1.12)
    v, g = set_grip(v, zb, st)
    v, zb, _ = recentre(v, f, zb)
    out = _rebuild({**b, "bottom": zb}, v, f)
    return v, out["p"], out["vn"], out["head"], dict(make=make, sx=sx, sy=sy, sz=sz, grip=g)


# ---------------------------------------------------------------- texture


def _bilinear(img, u, v):
    """img (H, W[, C]) at texel coordinates (u across, v down), mirrored past
    its edges."""
    H, W = img.shape[:2]

    def mirror(i, n):
        i = np.mod(i, 2 * n)
        return np.where(i >= n, 2 * n - 1 - i, i)

    u0, v0 = np.floor(u).astype(int), np.floor(v).astype(int)
    fu, fv = u - u0, v - v0
    x0, x1 = mirror(u0, W), mirror(u0 + 1, W)
    y0, y1 = mirror(v0, H), mirror(v0 + 1, H)
    if img.ndim == 3:
        fu, fv = fu[:, None], fv[:, None]
    return (img[y0, x0] * (1 - fu) * (1 - fv) + img[y0, x1] * fu * (1 - fv)
            + img[y1, x0] * (1 - fu) * fv + img[y1, x1] * fu * fv)


def triplanar(img, P, N, offset):
    """img painted on positions P seen from the three axes, blended by how
    squarely each faces (SPAN studs across the image)."""
    W = img.shape[1]
    w = np.abs(N) ** 4
    w /= np.maximum(w.sum(1, keepdims=True), 1e-9)
    k = W / SPAN
    out = 0.0
    for ax, (a, c) in enumerate(((1, 2), (0, 2), (0, 1))):
        s = _bilinear(img, P[:, a] * k + offset[0], P[:, c] * k + offset[1])
        out = out + (w[:, ax, None] if img.ndim == 3 else w[:, ax]) * s
    return out


def body_share(L: np.ndarray, ref: np.ndarray) -> np.ndarray:
    """How surely each head texel (Lab) is the head's main material: the
    colour clusters nearest the base slab's colour, softly edged."""
    from scipy.cluster.vq import kmeans2

    rng = np.random.default_rng(1)
    pick = rng.choice(len(L), min(len(L), 20000), replace=False)
    cent, _ = kmeans2(L[pick], 5, seed=1, minit="++")
    cent = cent[np.isfinite(cent).all(1)]
    D = np.linalg.norm(L[:, None, :] - cent[None], axis=2)
    share = np.bincount(D.argmin(1), minlength=len(cent)) / len(L)
    # the main material covers a good part of the head: of the clusters that
    # do, the one nearest the slab's colour, with any close to it
    big = np.flatnonzero(share >= 0.15)
    near = int(big[np.argmin(np.linalg.norm(cent[big] - ref, axis=1))])
    body = np.linalg.norm(cent - cent[near], axis=1) < 22
    db = D[:, body].min(1)
    if body.all():
        return np.ones(len(L))
    dt = D[:, ~body].min(1)
    return 1.0 / (1.0 + np.exp((db - dt) / 4.0))


def face_gems(s, P, N, head_t):
    """A round gem in the middle of each striking face: (glow, rim) per texel."""
    glow = np.zeros(len(P))
    rim = np.zeros(len(P))
    hp = P[head_t]
    x0, x1 = hp[:, 0].min(), hp[:, 0].max()
    L = x1 - x0
    for side, xs in ((-1, x0), (1, x1)):
        on = head_t & (np.abs(P[:, 0] - xs) < 0.06 * L) & (N[:, 0] * side > 0.7)
        if on.sum() < 20:
            continue
        q = P[on][:, 1:]
        mid = q.mean(0)
        r = GEM * min(np.ptp(q[:, 0]), np.ptp(q[:, 1]))
        d = np.linalg.norm(P[:, 1:] - mid, axis=1)
        face = head_t & (N[:, 0] * side > 0.5) & (np.abs(P[:, 0] - xs) < 0.1 * L)
        glow = np.maximum(glow, face * np.clip((r - d) / (0.18 * r), 0, 1))
        rim = np.maximum(rim, face * np.clip(1 - np.abs(d - 1.1 * r) / (0.16 * r), 0, 1))
    return glow, rim


def derive(hid: str, base_id: str, b: dict, make: str) -> dict:
    from uvbake import bake

    v, p, vn, head, how = shape(b, hid, base_id, make)
    uv = b["uv"]
    s = bake(p, uv, mi.SIZE, None, vn)
    P, N = s.p, _unit(s.n)
    head_t = head[s.chart]
    sw = swatch(hid)
    rng = np.random.default_rng(zlib.crc32(hid.encode()) + 7)
    offset = rng.uniform(0, 4096, 2)

    maps = {k: np.array(a, np.float32, copy=True) for k, a in b["maps"].items()}
    col = s.sample(maps["Color"])
    Lb = lab(col)
    emit_b = s.sample(maps["Emissive"]) if "Emissive" in maps else np.zeros(len(P))
    own = head_t & (emit_b < 0.05)

    # the head's main material, repainted with the slab
    share = np.zeros(len(P))
    share[own] = body_share(Lb[own], slab_lab(base_id))
    lab_img, groups = mi.meshy_bake.island_groups(s.near, 54)
    Limg = s.image(Lb[:, 0])
    fine = Limg - mi.meshy_bake.island_blur(Limg, lab_img, groups, 3.0)
    coarse = mi.meshy_bake.island_blur(Limg, lab_img, groups, 18.0)
    fine, coarse = s.sample(fine), s.sample(coarse)
    mean_body = float(np.average(coarse[own], weights=share[own] + 1e-6))
    paint = lab(triplanar(sw["Paint"], P, N, offset))
    paint[:, 0] = np.clip(paint[:, 0] + 0.9 * fine + 0.45 * (coarse - mean_body), 0, 100)
    new = Lb * (1 - share[:, None]) + paint * share[:, None]
    for m in ("Roughness", "Metalness"):
        if m in sw:
            t = triplanar(sw[m] if sw[m].ndim == 2 else sw[m][..., 0], P, N, offset)
            old = s.sample(maps[m]) if m in maps else np.zeros(len(P))
            maps[m] = s.image(old * (1 - share) + t * share, 0.0).astype(np.float32)

    # glow: the base's spots in the material's colour, or gems on the faces
    tint, strength = glow_of(hid)
    tint_lab = lab(np.array(tint, float))
    if strength > 0 and emit_b.max() > 0.05:
        e = emit_b
        lit = new.copy()
        lit[:, 0] = np.maximum(new[:, 0], 72)
        lit[:, 1:] = tint_lab[1:]
        new = new * (1 - e[:, None]) + lit * e[:, None]
        emit = e
    elif strength > 0:
        emit, ring = face_gems(s, P, N, head_t)
        gem = np.zeros_like(new)
        gem[:, 0] = 62 + 22 * emit
        gem[:, 1:] = tint_lab[1:]
        new = new * (1 - emit[:, None]) + gem * emit[:, None]
        new[:, 0] -= 28 * ring
        rough = s.sample(maps["Roughness"])
        maps["Roughness"] = s.image(rough * (1 - emit) + 0.2 * emit).astype(np.float32)
    else:
        if emit_b.max() > 0.05:  # a glowing base, a material that does not glow: the spots go dark
            dull = paint.copy()
            dull[:, 0] *= 0.7
            new = new * (1 - emit_b[:, None]) + dull * emit_b[:, None]
        emit = None
    maps["Color"] = s.image(np.clip(rgb(new), 0, 1), 0.0).astype(np.float32)
    maps.pop("Emissive", None)
    if emit is not None and emit.max() > 0.05:
        maps["Emissive"] = s.image(emit, 0.0).astype(np.float32)
    else:
        strength = 0.0
    print(f"{hid}: from {base_id}, a {how['make']} head x{how['sx']:.2f} long, x{how['sy']:.2f} deep, "
          f"x{how['sz']:.2f} tall, grip {how['grip']:.2f}; {share[head_t].mean():.0%} of the head repainted; "
          f"glow {strength:g}")
    return {"id": hid, "base": base_id, "make": make, "p": p, "uv": uv, "vn": vn, "head": head, "maps": maps,
            "strength": strength, "tint": tint, "error": b["error"], **mi.measure(p, head)}


# ---------------------------------------------------------------- review


def lightened(b: dict) -> dict:
    """The hammer with its colour map lighter and a little calmer, its green
    growth turned toward olive (tools/maps/style.py) and its blacks lifted.
    A copy: the base hammers' maps, which derived ones share, are left as
    they are."""
    import style  # tools/maps, on the path through meshy_import
    from levels import lift

    m = b["maps"]
    glow = np.clip(m["Emissive"] * 4, 0, 1) if "Emissive" in m else None
    # whether the hammer's material is green itself goes by its slab: the
    # hammer's own map mixes the handle's wood in
    try:
        green = style.is_green(swatch(b["id"])["Color"])
    except SystemExit:
        green = None
    c = style.natural(style.lighten(m["Color"], glow), glow, moss_only=True, green=green)
    return {**b, "maps": {**m, "Color": lift(c).astype(np.float32)}}


def contact(built: list[dict], path: Path, per_row: int = 8) -> None:
    """One view of each hammer (the whole of it), named, in a grid."""
    import hammerlook as look

    W, H = 200, 360
    out = Image.new("RGB", (W * per_row, H * ((len(built) + per_row - 1) // per_row)), (24, 22, 28))
    for i, b in enumerate(built):
        P = b["p"] @ look.UP.T
        N = b["vn"] @ look.UP.T
        eye, target = np.array([3.0, 3.0, 17.0]), np.array([0.1, -2.4, 0.0])
        tid, bary = look.raster(P, eye, target, W, H, 30.0)
        im = look.shade(b["maps"], b["tint"], b["strength"], P, b["uv"], N, tid, bary, eye)
        cell = Image.fromarray((np.clip(im, 0, 1) * 255).astype(np.uint8))
        d = ImageDraw.Draw(cell)
        d.text((5, 4), b["id"], fill=(255, 255, 255))
        if b.get("base"):
            d.text((5, 16), f"from {b['base']}, {b.get('make', '')}", fill=(190, 190, 190))
        out.paste(cell, ((i % per_row) * W, (i // per_row) * H))
    out.save(path)
    print(path)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--sheet", nargs="*", help="review renders of these only (all derived ones if none named)")
    args = ap.parse_args()
    cat = catalogue()
    ids = base_ids()
    missing = [i for i in ids if i not in cat]
    if missing:
        raise SystemExit(f"Meshy hammers for no material: {missing}")
    bases = {i: fix(base(i), i) for i in ids}
    targets = sorted(t for t in cat if t not in bases)
    plan = assign(cat, bases, targets)
    make = makes(plan)
    if args.sheet is not None:
        want = args.sheet or targets
        built = [derive(t, plan[t], bases[plan[t]], make[t]) for t in want if t in plan]
        built += [bases[t] for t in want if t in bases]
        contact([lightened(b) for b in built], mi.OUT / "derive_sheet.png")
        return
    built = [bases[i] for i in ids] + [derive(t, plan[t], bases[plan[t]], make[t]) for t in targets]
    built = [lightened(b) for b in built]
    for k in range(0, len(built), 48):
        contact(built[k:k + 48], mi.OUT / f"derive_sheet{k // 48 + 1}.png")
    mi.write(built)


if __name__ == "__main__":
    main()
