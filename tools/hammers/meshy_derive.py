#!/usr/bin/env python3
"""Hammers for the materials Meshy did not make, from the ones it did.

Meshy made one hammer for each of some of the materials (meshy_prompts.json;
meshy_import.py puts each in hammer space, simplified and re-baked). Every
other material's hammer is one of those, its base, changed to fit it:

  base     a Meshy hammer of the same kind (wood, stone, metal, organic,
           gem, elemental, cosmic), one that glows if the material glows,
           with its slab's colour near the material's; each base serves
           as few materials as can be;
  shape    the head lengthened or shortened to the painted hammer's head
           (hammers.py), made taller or flatter, deeper or thinner, bellied
           or flared toward its faces, and the handle thicker or thinner:
           amounts drawn from the material's id;
  texture  the head's main material (the colours nearest the base's own
           slab) repainted with the material's slab (its top face, seen
           from three sides), keeping Meshy's shading, edges and scratches;
           roughness and metalness from the slab too; trim (bands, caps,
           rivets) and the handle kept;
  glow     where the material glows: the base's own glowing spots, in the
           material's colour; on a base without any, a round gem set in
           the middle of each striking face. Nothing else glows.

It writes every hammer, Meshy's own and the derived, as meshy_import.py
does (out/meshy<k>.fbx, out/meshy.json, assets/maps/hammers/), and review
sheets, out/derive_sheet<k>.png.

    python3 tools/hammers/meshy_derive.py                 # every hammer
    python3 tools/hammers/meshy_derive.py --sheet ash elm # review renders of some only
"""

from __future__ import annotations

import argparse
import json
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
CACHE = "built.pkl"  # each Meshy hammer's import, kept beside its model (not in git)
ALIAS = {"rusty": "rustyiron"}  # the starter hammer is rusty iron
SPAN = 3.5  # studs across the slab's top face, as painted on a head
GEM = 0.3  # a face gem's radius, as a share of the face's smaller side
# Meshy hammers not used (the material's hammer is derived, as the rest are)
REJECT = {
    "mithril": "a sword's blade for a handle",
    "rustyiron": "a flat board on the end of the handle for a head",
    "sandstone": "a second block on the end of the handle",
    "amber": "a crystal spike, no striking faces",
    "amethyst": "a sceptre's crown, no striking faces",
    "circuitalloy": "a flat paddle",
    "coral": "coral on one end, a flat stone on the other",
    "ebonwood": "the head stands along the handle, at its foot",
    "emerald": "two things, side by side",
    "funguswood": "the head stands along the handle, at its foot",
    "ruby": "a sceptre, the gem at its foot",
    "blackhole": "a ball with prongs",
    "chaoscrystal": "a crystal spike, no striking faces",
    "galaxycrystal": "a round paddle",
    "nebula": "a crystal lump, no striking faces",
    "starstone": "the head tilted across the handle",
    "sunstone": "a bell-shaped foot, taken for the head",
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
    """The material's slab, its top face: Color, Roughness, Metalness."""
    mid = ALIAS.get(hid, hid)
    if mid in _SWATCH:
        return _SWATCH[mid]
    stem = "Slab" + mid[0].upper() + mid[1:]
    x, y, w, h = top_rect()
    out = {}
    for m in ("Color", "Roughness", "Metalness"):
        f = SLAB_MAPS / f"{stem}_{m}.png"
        if f.exists():
            out[m] = np.asarray(Image.open(f).crop((x, y, x + w, y + h)), np.float32) / 255.0
    if "Color" not in out:
        raise SystemExit(f"no slab for {hid}: {f.parent / (stem + '_Color.png')}")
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


# ---------------------------------------------------------------- shape


def shape(b: dict, hid: str, base_id: str):
    """The base's mesh, reshaped for hid: (v, p, vn, head)."""
    rng = np.random.default_rng(zlib.crc32(hid.encode()))
    v, f, head = b["v"].copy(), b["f"], b["head"]
    hv = np.zeros(len(v), bool)
    hv[f[head].ravel()] = True
    zb = float(b["bottom"])
    hx = np.abs(v[hv, 0]).max()
    sx = np.clip(mi.painted_head(hid) / mi.painted_head(base_id) * rng.uniform(0.93, 1.07), 0.78, 1.3)
    sy = rng.uniform(0.85, 1.2)
    sz = rng.uniform(0.85, 1.2)
    bulge = rng.choice([-1.0, 1.0]) * rng.uniform(0.04, 0.13)
    st = min(rng.uniform(0.85, 1.12), sy, 1.0 + 0.5 * (sz - 1.0) + 0.1)
    x, y, z = v[:, 0], v[:, 1], v[:, 2]
    c = 1.0 + bulge * (1.0 - np.clip((x / hx) ** 2, 0, 1))
    head_v = np.stack([x * sx, y * sy * c, zb + (z - zb) * sz * c], 1)
    handle_v = np.stack([x * st, y * st, z], 1)
    v = np.where(hv[:, None], head_v, handle_v)
    vn = mi.meshy_bake.corner_normals(v, f)
    return v, v[f], vn, head, dict(sx=sx, sy=sy, sz=sz, bulge=bulge, st=st)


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


def derive(hid: str, base_id: str, b: dict) -> dict:
    from uvbake import bake

    v, p, vn, head, how = shape(b, hid, base_id)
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
    paint = lab(triplanar(sw["Color"], P, N, offset))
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
    print(f"{hid}: from {base_id}; head x{how['sx']:.2f} long, x{how['sy']:.2f} deep, x{how['sz']:.2f} tall, "
          f"belly {how['bulge']:+.2f}, handle x{how['st']:.2f}; {share[head_t].mean():.0%} of the head repainted; "
          f"glow {strength:g}")
    return {"id": hid, "base": base_id, "p": p, "uv": uv, "vn": vn, "head": head, "maps": maps,
            "strength": strength, "tint": tint, "error": b["error"], **mi.measure(p, head)}


# ---------------------------------------------------------------- review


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
            d.text((5, 16), f"from {b['base']}", fill=(190, 190, 190))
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
    bases = {i: base(i) for i in ids}
    targets = sorted(t for t in cat if t not in bases)
    plan = assign(cat, bases, targets)
    if args.sheet is not None:
        want = args.sheet or targets
        built = [derive(t, plan[t], bases[plan[t]]) for t in want if t in plan]
        built += [bases[t] for t in want if t in bases]
        contact(built, mi.OUT / "derive_sheet.png")
        return
    built = [bases[i] for i in ids] + [derive(t, plan[t], bases[plan[t]]) for t in targets]
    for k in range(0, len(built), 48):
        contact(built[k:k + 48], mi.OUT / f"derive_sheet{k // 48 + 1}.png")
    mi.write(built)


if __name__ == "__main__":
    main()
