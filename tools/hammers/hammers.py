"""Every hammer as a mesh of its own, laid out on a texture and painted.

A hammer is made in hammer space (studs, size 1): the origin is the middle
of the head where the handle goes through it, +X runs from the striking
face to the back of the head, +Z down the handle to the grip (which ends
at GRIP_END), +Y sideways, as Client.HammerModel has it. Each has a shape
of its own (tools/hammers/designs.py). Each part carries a region (the
head's material, the fittings' metal, the handle's wood, the grip's
leather, a second material, a set stone, an engraved face), painted by
that material's recipe (tools/maps/materials.py, more.py, recipes.py) as a
solid texture; cut stones are painted facet by facet, and engravings are
cut into the head's own material (runes, filigree, grooves, hex), glowing
where it glows or inlaid with another.

Hammers are painted PER to a texture, each in a SIZE square of an ATLAS
square texture, and every texture's maps are one SurfaceAppearance.

    python3 tools/hammers/hammers.py               # out/hammers.fbx, .json, maps
    python3 tools/hammers/hammers.py --sheet oak gold ruby   # review renders
"""

from __future__ import annotations

import argparse
import json
import sys
import time
import zlib
from dataclasses import dataclass, field
from multiprocessing import get_context
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE.parent / "maps"))
sys.path.insert(0, str(HERE.parent / "courtyard"))
sys.path.insert(0, str(HERE))
import fbx  # noqa: E402
import more  # noqa: E402,F401  (registers recipes)
import recipes  # noqa: E402,F401
from shapes import ACCENT, ENGRAVE, FIT, GEM, GRIP, GRIP_END, HANDLE, HEAD, MAP_NAMES, WOOD, region_of  # noqa: E402,F401
import designs  # noqa: E402
from charts import Mesh  # noqa: E402
from materials import RECIPES  # noqa: E402
from noise import Noise, hash01, smoothstep  # noqa: E402
from paint import Out, finish  # noqa: E402
from uvbake import Surface, bake  # noqa: E402

OUT = HERE / "out"
MAPS = ROOT / "assets" / "maps" / "hammers"
SIZE = 512
ATLAS = 1024
PER = (ATLAS // SIZE) ** 2
SPACING = 12.0  # between hammers in the FBX
# Atlases per uploaded Model: 13 atlases of 4 is 52 hammers, about the
# third of a million triangles the first single model held.
MODEL_ATLASES = 13
FEATURE = 1.5  # slab recipes' features, this much finer on heads and fittings

# ---------------------------------------------------------------- catalogue


@dataclass
class Spec:
    id: str
    family: str
    chance: float
    head: str  # recipe for each region
    fit: str
    wood: str
    grip: str = "leather"
    accent: str = ""  # a second material, else the head's
    accent_glow: float = 0.0
    gem: str = ""  # set stones, else the head's material
    gem_glow: float = 0.0
    etch: str = ""  # engraving: runes, filigree, grooves or hex
    fill: str = ""  # what the engraving is inlaid with, if anything
    cut: bool = False  # the head is a cut stone
    design: str = ""
    meta: dict = field(default_factory=dict)

    @property
    def seed(self) -> int:
        return zlib.crc32(("hammer:" + self.id).encode())


# Each hammer's fittings (bands, hoops, settings, collar, pommel) and
# handle, chosen to suit its head: (fittings, handle), None for the default
# (a metal head's own metal, else steel; a wooden head's own wood, else oak).
FITTINGS: dict[str, tuple[str | None, str | None]] = {
    # wooden mallets
    "balsa": ("steel", None),
    "pine": ("rust", None),
    "oak": ("guardianiron", None),
    "moonwood": ("silver", None),
    "livingwood": ("orichalcum", None),
    "enchantedbark": ("mithril", "oak"),
    "heartwood": ("gold", "oak"),
    # stone and organic mauls
    "brick": ("rust", "pine"),
    "concrete": ("steel", "pine"),
    "granite": ("guardianiron", None),
    "obsidian": ("silver", None),
    "marble": ("gold", "moonwood"),
    "coral": ("silver", "balsa"),
    "fossil": ("orichalcum", None),
    "runestone": ("mithril", None),
    "golemstone": ("meteorite", None),
    "dragonscale": ("gold", None),
    "titanobsidian": ("soulsteel", "soulsteel"),
    # forged metal: its own metal, and a shaft of it for the finest
    "steel": (None, "pine"),
    "adamantite": (None, "adamantite"),
    "mithril": (None, "mithril"),
    "soulsteel": (None, "soulsteel"),
    "guardianiron": (None, "guardianiron"),
    # cut stones in their settings
    "quartz": ("silver", None),
    "amethyst": ("gold", None),
    "emerald": ("gold", None),
    "sapphire": ("silver", None),
    "ruby": ("gold", None),
    "topaz": ("silver", None),
    "cluster": ("mithril", "moonwood"),
    "opal": ("gold", "moonwood"),
    "prism": ("mithril", "moonwood"),
    "lunar": ("silver", "moonwood"),
    "serpentcrystal": ("soulsteel", None),
    # elemental heads in iron hoops
    "ice": ("steel", "moonwood"),
    "frostheart": ("mithril", "moonwood"),
    "magma": ("meteorite", "guardianiron"),
    "molten": ("guardianiron", "guardianiron"),
    "lightning": ("orichalcum", None),
    # cosmic: ornate, on blued steel or pale moonwood
    "aether": ("silver", "moonwood"),
    "celestial": ("gold", "soulsteel"),
    "void": ("silver", "soulsteel"),
    "starlight": ("gold", "moonwood"),
    "nebula": ("mithril", "soulsteel"),
    # a meteor forged onto a plain iron face
    "meteorite": ("steel", None),
}


# What a hammer is drawn as until it has a design of its own.
STAND_IN = {"wood": "oak", "stone": "granite", "metal": "steel", "gem": "quartz", "elemental": "ice",
            "organic": "coral", "cosmic": "aether"}


def catalogue() -> list[Spec]:
    """The starter hammer, then one per material, from Shared.Config."""
    import re

    text = (ROOT / "src" / "shared" / "Config.luau").read_text()
    block = text[text.index("local MATERIAL_SPECS") : text.index("Config.MATERIALS = {}")]
    out = [Spec("rusty", "rusty", 1, "rust", "rust", "pine")]
    pattern = r'm\(\s*"(\w+)",\s*"[^"]+",\s*([\d.e+]+),\s*"(\w+)"'
    for m in re.finditer(pattern, block):
        mid, chance, family = m.group(1), float(m.group(2)), m.group(3)
        out.append(Spec(mid, family, chance, mid, "", ""))
    fittings = {**FITTINGS, **designs.FITTINGS}
    for s in out[1:]:
        fit, wood = fittings.get(s.id, (None, None))
        s.fit = fit or (s.id if s.family == "metal" else "steel")
        s.wood = wood or ("oak" if s.family != "wood" else s.id)
    for s in out:
        # a hammer not designed yet borrows its family's plainest
        s.design = s.id if s.id in designs.DESIGNS else STAND_IN.get(s.family, "oak")
        for k, v in designs.LOOKS.get(s.id, {}).items():
            setattr(s, k, v)
    return out


def build(sp: Spec) -> tuple[Mesh, dict]:
    """The hammer's mesh, and where its face is (the head's least x)."""
    m = Mesh()
    rng = np.random.default_rng(sp.seed)
    meta = designs.DESIGNS[sp.design](m, rng)
    meta["face"] = round(float(min(c.p[..., 0].min() for c in m.charts if (c.tag & HANDLE) == 0)), 4)
    return m, meta


# ---------------------------------------------------------------- paint


def subset(s: Surface, sel: np.ndarray, swap: bool = False, k: float = 1.0) -> Surface:
    """The texels `sel` of a surface, with X and Z swapped if `swap` (so a
    recipe's length runs down the handle), and every length times k (as if
    the part were k times bigger, so the recipe's features come out k
    times smaller on it)."""
    perm = [2, 1, 0] if swap else [0, 1, 2]
    return Surface(
        size=s.size,
        mask=s.mask,
        near=s.near,
        idx=s.idx[sel],
        p=s.p[sel][:, perm] * k,
        n=s.n[sel][:, perm],
        t=s.t[sel][:, perm] * k,
        b=s.b[sel][:, perm] * k,
        tag=s.tag[sel],
        edge=s.edge[sel] * k,
        crease=s.crease[sel] * k,
        chart=s.chart[sel],
    )


def glow_of(name: str) -> tuple[tuple[float, float, float], float]:
    info = json.loads((ROOT / "assets" / "maps" / "slabs" / "slabs.json").read_text()).get(name)
    if not info:
        return (1.0, 1.0, 1.0), 0.0
    return tuple(info["tint"]), float(info["strength"])


def facets(s: Surface, albedo, rough, seed: int):
    """A cut stone catches the light face by face: each flat facet a little
    lighter or darker and glossier or duller than the next, and lit deeper
    toward one side, as light comes back through it."""
    key = np.round(s.n * 6).astype(np.int64) + 8
    ids = key[:, 0] * 289 + key[:, 1] * 17 + key[:, 2]
    tone = 0.8 + 0.34 * hash01(ids, seed)
    lean = hash01(ids, seed + 1) * 2 * np.pi
    side = np.cross(s.n, np.array([0.0, 0.0, 1.0]) + 0.3 * np.array([1.0, 0.0, 0.0]))
    side /= np.maximum(np.linalg.norm(side, axis=1, keepdims=True), 1e-6)
    up = np.cross(s.n, side)
    d = np.cos(lean)[:, None] * side + np.sin(lean)[:, None] * up
    depth = np.clip(0.5 + 1.4 * np.sum(s.p * d, 1) / FEATURE, 0, 1)
    shade = tone * (0.88 + 0.24 * depth)
    gloss = np.clip(rough * (0.75 + 0.5 * hash01(ids, seed + 2)), 0.03, 1)
    return np.clip(albedo * shade[:, None], 0, 1), gloss


def hue(rgb) -> float:
    import colorsys

    return colorsys.rgb_to_hsv(*rgb)[0]


def _unit(v: np.ndarray) -> np.ndarray:
    return v / np.maximum(np.linalg.norm(v, axis=1, keepdims=True), 1e-9)


def _frame(n: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Right and up along each texel's surface: up is the world's up (-Z)
    laid on the surface (X on faces looking up or down), so lettering
    stands upright however its chart was packed."""
    up = np.tile(np.array([0.0, 0.0, -1.0]), (len(n), 1))
    up[np.abs(n[:, 2]) > 0.8] = [1.0, 0.0, 0.0]
    up = _unit(up - n * np.sum(up * n, 1, keepdims=True))
    return _unit(np.cross(up, n)), up


# A rune's strokes in its own unit square: a stave up the middle (always)
# and branches off it, (x0, y0, x1, y1).
RUNE_STROKES = np.array([
    (0.5, 1.0, 1.0, 0.72), (0.5, 0.72, 1.0, 0.45), (0.5, 1.0, 0.0, 0.72), (0.5, 0.5, 1.0, 0.22),
    (0.5, 0.5, 0.0, 0.22), (0.5, 0.28, 1.0, 0.0), (0.5, 0.72, 0.0, 0.45), (0.5, 0.5, 1.0, 0.78),
    (1.0, 1.0, 1.0, 0.45), (0.0, 0.6, 0.5, 0.35), (0.5, 0.8, 0.85, 0.5), (0.85, 0.5, 0.5, 0.2),
])


def _to_segment(px, py, x0, y0, x1, y1) -> np.ndarray:
    dx, dy = x1 - x0, y1 - y0
    t = np.clip(((px - x0) * dx + (py - y0) * dy) / (dx * dx + dy * dy), 0, 1)
    return np.hypot(px - (x0 + t * dx), py - (y0 + t * dy))


def etch(sub: Surface, pattern: str, seed: int, k: float) -> np.ndarray:
    """How much of each texel an engraving's lines cover (0 to 1): grooves
    round the head, filigree scrolls (level lines of a twisted noise, kept
    an even width), a hex lattice, or rows of runes."""
    q = sub.p / k  # back to studs
    right, up = _frame(sub.n)
    u, v = np.sum(q * right, 1), np.sum(q * up, 1)
    if pattern == "grooves":
        f = q[:, 0] / 0.1
        d, w = np.abs(f - np.round(f)) * 0.1, 0.012
    elif pattern == "filigree":
        offs = [np.array(o) for o in ((0.0, 0.0, 0.0), (5.2, 1.3, 7.7), (2.9, 8.1, 3.4))]

        def level(x):  # a fresh Noise each time: every field it draws takes the next offset
            F = Noise(seed)
            x = x * 2.4
            twist = np.column_stack([F.fbm(x + o, 2) for o in offs])
            return F.fbm(x + 0.9 * twist, 3) * 6.0

        eps = 0.004
        f0 = level(q)
        grad = np.hypot(level(q + right * eps) - f0, level(q + up * eps) - f0) / eps
        d, w = np.abs(f0 - np.round(f0)) / np.maximum(grad, 1e-3), 0.009
    elif pattern == "hex":
        size = 0.2
        P = np.column_stack([u, v]) / size
        r = np.array([1.0, np.sqrt(3.0)])
        a = np.mod(P, r) - r / 2
        b = np.mod(P - r / 2, r) - r / 2
        g = np.abs(np.where((np.sum(a * a, 1) < np.sum(b * b, 1))[:, None], a, b))
        dist = np.maximum(g[:, 0] * 0.5 + g[:, 1] * np.sqrt(3.0) / 2, g[:, 0])
        d, w = np.abs(0.5 - dist) * size, 0.01
    elif pattern == "runes":
        cw, ch = 0.15, 0.24  # a rune's cell, studs
        gw, gh = cw * 0.6, ch * 0.76  # the rune within it
        cu, cv = np.floor(u / cw), np.floor(v / ch)
        gx = (u / cw - cu - 0.2) * cw
        gy = (v / ch - cv - 0.12) * ch
        ids = (cu.astype(np.int64) * 7919 + cv.astype(np.int64) * 104729) & 0x7FFFFFFF
        d = _to_segment(gx, gy, 0.5 * gw, 0.0, 0.5 * gw, gh)
        for i, (x0, y0, x1, y1) in enumerate(RUNE_STROKES):
            on = hash01(ids * 16 + i, seed) < 0.22
            d = np.where(on, np.minimum(d, _to_segment(gx, gy, x0 * gw, y0 * gh, x1 * gw, y1 * gh)), d)
        d = np.where(hash01(ids, seed + 99) < 0.12, 1.0, d)  # a space between words
        w = 0.011
    else:
        raise ValueError(f"no engraving {pattern!r}")
    line = 1 - smoothstep(w * 0.55, w, d)
    return line * smoothstep(0.02, 0.06, sub.edge / k)  # stopping short of the edges


THIN = 0.3  # a piece whose widest circle (seen flat on) is under this share of its half length


def pieces(p: np.ndarray) -> np.ndarray:
    """Which separate piece each triangle belongs to (triangles sharing a
    corner are one piece)."""
    T = len(p)
    _, vid = np.unique(np.round(p.reshape(-1, 3), 5), axis=0, return_inverse=True)
    vid = vid.reshape(T, 3)
    parent = np.arange(int(vid.max()) + 1)

    def find(a: int) -> int:
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    for a, b, c in vid:
        ra = find(a)
        parent[find(b)] = ra
        parent[find(c)] = ra
    roots = np.array([find(a) for a in vid[:, 0]])
    return np.unique(roots, return_inverse=True)[1]


def fatness(tris: np.ndarray, n: int = 64) -> float:
    """How round a piece is, seen flat on (along its least extent): the
    widest circle inside its outline against half its length. A ball, a
    gem, a disc or a block is near 1; a ring, a rod, a ray, a flame tongue,
    a trail or a swirl is small."""
    v = tris.reshape(-1, 3)
    c = v.mean(0)
    axes = np.linalg.svd(v - c, full_matrices=False)[2]
    q = np.stack([(tris - c) @ axes[0], (tris - c) @ axes[1]], -1)
    lo, hi = q.reshape(-1, 2).min(0), q.reshape(-1, 2).max(0)
    ext = float((hi - lo).max())
    if ext <= 0:
        return 1.0
    cell = ext / n
    W, H = int(np.ceil((hi - lo)[0] / cell)) + 3, int(np.ceil((hi - lo)[1] / cell)) + 3
    yy, xx = np.mgrid[0:H, 0:W]
    px, py = (xx - 0.5) * cell + lo[0], (yy - 0.5) * cell + lo[1]
    grid = np.zeros((H, W), bool)
    for (x0, y0), (x1, y1), (x2, y2) in q:
        d = (y1 - y2) * (x0 - x2) + (x2 - x1) * (y0 - y2)
        if abs(d) < 1e-12:
            continue
        l0 = ((y1 - y2) * (px - x2) + (x2 - x1) * (py - y2)) / d
        l1 = ((y2 - y0) * (px - x2) + (x0 - x2) * (py - y2)) / d
        grid |= (l0 >= -0.02) & (l1 >= -0.02) & (1 - l0 - l1 >= -0.02)
    return float(ndimage.distance_transform_edt(grid).max()) / (n / 2)


def thin_pieces(p: np.ndarray, tags: np.ndarray) -> np.ndarray:
    """Per triangle: is it on a thin piece (THIN), which may not glow: glow
    comes only from round things (gems, orbs, cores, eyes), never a ring,
    a ray, a rod, a trail or a swirl. The head's own body (its biggest
    piece of head material) is left to finish(), which keeps only round
    spots of whatever glows on it."""
    lab = pieces(p)
    area = 0.5 * np.linalg.norm(np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]), axis=1)
    head_area = np.bincount(lab, weights=area * (region_of(tags) == HEAD), minlength=lab.max() + 1)
    body = int(np.argmax(head_area)) if head_area.max() > 0 else -1
    thin = np.zeros(lab.max() + 1, bool)
    for k in range(len(thin)):
        thin[k] = k != body and fatness(p[lab == k]) < THIN
    return thin[lab]


def paint(sp: Spec, s: Surface, thin: np.ndarray | None = None) -> tuple[dict, float]:
    """The hammer's maps, and its glow's strength (its tint is folded into
    the emissive mask's colour by the colour map)."""
    K = len(s)
    col = np.zeros((K, 3))
    h = np.zeros(K)
    rgh = np.zeros(K)
    met = np.zeros(K)
    emit = np.zeros(K)
    region = region_of(s.tag)
    strength = 0.0
    jobs = ((HEAD, sp.head), (FIT, sp.fit), (WOOD, sp.wood), (GRIP, sp.grip), (ACCENT, sp.accent or sp.head),
            (GEM, sp.gem or sp.head), (ENGRAVE, sp.head))
    for r, name in jobs:
        sel = region == r
        if not sel.any():
            continue
        k = FEATURE if r in (HEAD, FIT, ACCENT, GEM, ENGRAVE) else 1.0
        sub = subset(s, sel, swap=(r == WOOD), k=k)
        # an engraved face goes on with the head's own pattern
        o = RECIPES[name](sub, Noise(sp.seed + 17 * (HEAD if r == ENGRAVE else r)))
        albedo, rough, height, metal = o.albedo, o.rough, o.height / k, np.asarray(o.metal, float)
        glow = o.emit if (o.emit is not None and o.strength > 0) else None
        own = o.strength if glow is not None else 0.0
        if (r == HEAD and sp.cut) or r == GEM:
            albedo, rough = facets(sub, albedo, rough, sp.seed % 9973 + r)
        if r == ENGRAVE and sp.etch:
            line = etch(sub, sp.etch, sp.seed % 9973 + 5, k)
            if sp.fill:  # inlaid flush with another material
                f = RECIPES[sp.fill](sub, Noise(sp.seed + 91))
                albedo = albedo * (1 - line[:, None]) + f.albedo * line[:, None]
                rough = rough * (1 - line) + f.rough * line
                metal = metal * (1 - line) + np.asarray(f.metal, float) * line
                height = height - 0.002 * line
                if glow is not None:
                    glow = glow * (1 - line)
            else:  # cut, dirt in the cuts; where the stone glows, its cuts glow
                height = height - 0.008 * line
                albedo = albedo * (1 - 0.45 * line[:, None])
                rough = rough + 0.25 * line * (1 - rough)
                if glow is not None:
                    glow = np.maximum(glow, line)
        extra = {ACCENT: sp.accent_glow, GEM: sp.gem_glow}.get(r, 0.0)
        if extra > 0:  # a stone lit from within, brightest where it is palest
            lum = albedo @ np.array([0.3, 0.55, 0.15])
            glow = np.maximum(glow if glow is not None else 0.0, np.clip(0.35 + 0.9 * lum, 0, 1))
            own = max(own, extra)
        col[sel] = albedo
        h[sel] = height  # the same slopes as on a slab
        rgh[sel] = rough
        met[sel] = metal
        if glow is not None and own > 0:
            emit[sel] = np.clip(glow, 0, 1)  # the mask; its strength is kept apart
            strength = max(strength, own)
    if thin is not None and strength > 0:
        # glow only from round pieces: a thin one keeps its paint, a little darker
        off = thin[s.chart]
        col[off] *= (1 - 0.35 * emit[off])[:, None]
        emit[off] = 0.0
    out = Out(col, h, rgh, met, emit if strength > 0 else None)
    maps = finish(s, out)
    return maps, strength


_JOB: dict = {}


def _paint_one(i: int):
    sp, (p, uv, tags, vn) = _JOB["specs"][i], _JOB["meshes"][i]
    t0 = time.time()
    s = bake(p, uv, SIZE, tags, vn)
    maps, strength = paint(sp, s, thin_pieces(np.asarray(p), np.asarray(tags)))
    print(f"  {sp.id}: {time.time() - t0:.1f}s", flush=True)
    return i, {k: v.astype(np.float32) for k, v in maps.items()}, strength


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--jobs", type=int, default=3)
    ap.add_argument("--sheet", nargs="*", help="only render a review sheet of these")
    ap.add_argument("--review", action="store_true", help="also render review sheets of them all")
    ap.add_argument("--out", type=Path, default=None, help="where review sheets go (default out/)")
    args = ap.parse_args()

    specs = catalogue()
    if args.sheet:  # a review of a few: build just those
        specs = [sp for sp in specs if sp.id in args.sheet]
    built = []
    for sp in specs:
        mesh, meta = build(sp)
        p, uv, tags, vn, rho = mesh.pack(SIZE, lambda t: 0.6 if region_of(t) in (WOOD, GRIP) else 1.0)
        sp.meta = {**meta, "density": rho, "design": sp.design}
        built.append((p, uv, tags, vn))
    print(f"{len(specs)} hammers built")

    only = None
    if args.sheet is not None:
        only = [i for i, sp in enumerate(specs) if not args.sheet or sp.id in args.sheet]
    todo = only if only is not None else list(range(len(specs)))
    _JOB["specs"] = specs
    _JOB["meshes"] = built
    with get_context("fork").Pool(args.jobs) as pool:
        painted = pool.map(_paint_one, todo)
    result = {i: (maps, strength) for i, maps, strength in painted}

    OUT.mkdir(exist_ok=True)
    if only is not None or args.review:
        import hammerlook as look

        items = [(specs[i], built[i], result[i][0], result[i][1], glow_of(specs[i].head)[0]) for i in todo]
        where = args.out or OUT
        where.mkdir(parents=True, exist_ok=True)
        for old in where.glob("sheet*.png"):
            old.unlink()
        for k in range(0, len(items), 8):
            path = where / f"sheet{k // 8}.png"
            look.sheet(items[k : k + 8]).save(path)
            print(path)
    if only is not None:
        return

    # atlases: PER hammers each, every hammer's UVs moved into its square.
    # A texture has one glow colour, so glowing hammers share by hue.
    MAPS.mkdir(parents=True, exist_ok=True)
    cols = ATLAS // SIZE
    tints = [glow_of(sp.head) for sp in specs]
    plain = [i for i in range(len(specs)) if tints[i][1] <= 0]
    glowing = sorted((i for i in range(len(specs)) if tints[i][1] > 0), key=lambda i: hue(tints[i][0]))
    order = plain + glowing
    groups = (len(order) + PER - 1) // PER
    manifest = {"atlases": [], "hammers": [], "parts": [], "models": []}
    records: list[list] = []
    for g in range(groups):
        k_model = g // MODEL_ATLASES
        if k_model == len(records):
            records.append([])
        members = order[g * PER : (g + 1) * PER]
        strength = max(result[i][1] for i in members)
        lit = [i for i in members if result[i][1] > 0]
        weight = sum(result[i][1] for i in lit) or 1.0
        tint = [sum(tints[i][0][c] * result[i][1] for i in lit) / weight if lit else 1.0 for c in range(3)]
        atlas = {
            "Color": np.full((ATLAS, ATLAS, 3), 0.5, np.float32),
            "Normal": np.tile(np.array([0.5, 0.5, 1.0], np.float32), (ATLAS, ATLAS, 1)),
            "Roughness": np.full((ATLAS, ATLAS), 0.6, np.float32),
            "Metalness": np.zeros((ATLAS, ATLAS), np.float32),
            "Emissive": np.zeros((ATLAS, ATLAS), np.float32),
        }
        for k, i in enumerate(members):
            qx, qy = k % cols, k // cols
            maps, own = result[i]
            for name in MAP_NAMES:
                if name not in maps:
                    continue
                v = maps[name]
                if name == "Emissive":
                    # one strength per texture, the brightest; the rest dimmed in the mask
                    v = v * (own / strength) if own > 0 else v * 0
                atlas[name][qy * SIZE : (qy + 1) * SIZE, qx * SIZE : (qx + 1) * SIZE] = v
            p, uv, tags, vn = built[i]
            uv2 = np.stack([(uv[..., 0] + qx) / cols, (uv[..., 1] + (cols - 1 - qy)) / cols], -1)
            sp = specs[i]
            j = (g % MODEL_ATLASES) * PER + k  # its place in its model's FBX (layout only)
            origin = np.array([(j % 8) * SPACING, 0.0, (j // 8) * SPACING])
            entry = {"id": sp.id, "atlas": g, "model": k_model, "origin": origin.tolist(), **sp.meta}
            for part, sel in (("Head", (tags & HANDLE) == 0), ("Handle", (tags & HANDLE) != 0)):
                rec = np.zeros(int(sel.sum()), fbx.SMOOTH_RECORD)
                rec["p"] = p[sel] + origin
                n = np.cross(p[sel][:, 1] - p[sel][:, 0], p[sel][:, 2] - p[sel][:, 0])
                rec["n"] = n / np.linalg.norm(n, axis=1, keepdims=True)
                rec["c"] = 1.0
                rec["uv"] = uv2[sel]
                rec["vn"] = vn[sel]
                name = f"Hammer_{sp.id}_{part}"
                records[k_model].append((name, rec))
                q = rec["p"].reshape(-1, 3)
                manifest["parts"].append({
                    "name": name, "model": k_model, "triangles": len(rec), "min": q.min(0).tolist(),
                    "max": q.max(0).tolist(),
                })
                entry[part.lower()] = name
            manifest["hammers"].append(entry)
        stem = f"Hammers{g}"
        maps_out = {}
        for name in MAP_NAMES:
            if name == "Metalness" and atlas[name].max() < 0.01:
                continue
            if name == "Emissive" and strength <= 0:
                continue
            a = atlas[name]
            img = Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8), "RGB" if a.ndim == 3 else "L")
            img.save(MAPS / f"{stem}_{name}.png", optimize=True)
            maps_out[name] = f"{stem}_{name}.png"
        manifest["atlases"].append({
            "name": stem, "maps": maps_out, "strength": round(strength, 3),
            "tint": [round(c, 3) for c in tint],
        })
    for old in OUT.glob("hammers*.fbx"):
        old.unlink()
    for k_model, recs in enumerate(records):
        path = OUT / f"hammers{k_model + 1}.fbx"
        path.write_bytes(fbx.write_fbx(fbx.scene(recs)))
        tris = sum(len(r) for _, r in recs)
        manifest["models"].append({"name": f"Nail Hammers {k_model + 1}", "file": path.name, "triangles": tris})
        print(f"wrote {path} ({tris} triangles, {len(recs) // 2} hammers)")
    (OUT / "hammers.json").write_text(json.dumps(manifest, indent=1) + "\n")
    print(f"{groups} atlases in {len(records)} models")


if __name__ == "__main__":
    main()
