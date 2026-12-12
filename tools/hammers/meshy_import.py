#!/usr/bin/env python3
"""The hammers Meshy made, as the game's hammers.

Meshy (text-to-3d, smart topology, meshy-t2) made a textured hammer from a
prompt (tools/hammers/meshy_prompts.json; the downloads, tools/hammers/
meshy/<id>/model.glb, are not kept in git), or a set of them. This puts each in hammer space
as tools/hammers/hammers.py makes its own (studs at size 1: the origin in
the middle of the head where the handle goes through it, +X from the
striking face across the head, +Z down the handle to the grip ending at
GRIP_END, +Y sideways), splits it into its head and its handle (the game
grows the head with the hammer's rarity and keeps the handle), and:

  simplifies  it to about TRIANGLES triangles (quadric decimation), more
              where fewer would stray from Meshy's surface (MAX_P95, MAX_ERROR);
  unwraps     it into one texture set of its own, SIZE square (xatlas);
  re-bakes    Meshy's maps onto it (tools/bosses/meshy_bake.py): Color,
              Normal, Roughness, Metalness; and an Emissive mask where the
              hammer's material glows, in Meshy's bright spots of that
              colour, kept only where they are round (tools/maps/paint.py).

Meshy's hammers come out long and thin or short and fat, and sometimes
upside down. The head is found as the thick end of the long axis, turned
so its longest way across runs along X, and scaled to the length of the
hammer's painted head (HEAD_LENGTH when there is none); below the head the
hammer is stretched or squeezed along the handle so the grip ends at
GRIP_END, as every hammer's does.

A set (tools/hammers/meshy_split.py) is one Meshy model of several
hammers side by side, from one prompt; the splitter leaves
meshy/<id>/part.json for each: the set's model and which of its triangles
are that hammer.

It writes, for upload.py (which merges them over hammers.py's):
  assets/maps/hammers/MeshyHammer_<id>_<Map>.png
  tools/hammers/out/meshy<k>.fbx   MeshyHammer_<id>_Head and _Handle, side by side,
                                   PER_MODEL hammers to a file
  tools/hammers/out/meshy.json     the same shape as hammers.json

    python3 tools/hammers/meshy_import.py                # every hammer with a model.glb
    python3 tools/hammers/meshy_import.py --only oak gold
    python3 tools/hammers/meshy_import.py --sheet        # review renders only, to out/meshy_sheet*.png
"""

from __future__ import annotations

import argparse
import colorsys
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE.parent / "maps"))
sys.path.insert(0, str(HERE.parent / "courtyard"))
sys.path.insert(0, str(HERE.parent / "bosses"))
sys.path.insert(0, str(HERE))
import fbx  # noqa: E402
import meshy_bake  # noqa: E402

MESHY = HERE / "meshy"
OUT = HERE / "out"
MAPS = ROOT / "assets" / "maps" / "hammers"
SLABS = ROOT / "assets" / "maps" / "slabs" / "slabs.json"
SIZE = 512
TRIANGLES = 1500
MAX_P95 = 0.03  # studs the simplified surface may stray from Meshy's, 95% of it
MAX_ERROR = 0.15  # and at most
GRIP_END = 6.6
HEAD_LENGTH = 2.5
SPACING = 12.0
PREFIX = "MeshyHammer"
PER_MODEL = 26  # hammers in each FBX (and each uploaded model)


def _unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


# ---------------------------------------------------------------- loading


def load_glb(path: Path):
    """Triangles (T, 3, 3), UVs (T, 3, 2) with v up and corner normals."""
    import trimesh

    m = trimesh.load(path, force="mesh", process=False)
    f = np.asarray(m.faces)
    v = np.asarray(m.vertices, float)
    uv = np.asarray(m.visual.uv, float)  # trimesh turns glTF's v-down into v-up
    vn = np.asarray(m.vertex_normals, float)
    return v[f], uv[f], vn[f]


def painted_head(hid: str) -> float:
    """The length of the painted hammer's head (hammers.py), if there is one."""
    path = OUT / "hammers.json"
    if not path.exists():
        return HEAD_LENGTH
    d = json.loads(path.read_text())
    parts = {p["name"]: p for p in d["parts"]}
    for h in d["hammers"]:
        if h["id"] == hid and h.get("head") in parts:
            p = parts[h["head"]]
            return float(p["max"][0] - p["min"][0])
    return HEAD_LENGTH


def glow_of(hid: str) -> tuple[tuple[float, float, float], float]:
    """The slab's glow colour and strength (tools/slabs): a hammer glows
    where its material does."""
    info = json.loads(SLABS.read_text()).get(hid) if SLABS.exists() else None
    if not info:
        return (1.0, 1.0, 1.0), 0.0
    return tuple(info["tint"]), float(info["strength"])


# ---------------------------------------------------------------- placing


def frame(p):
    """Where Meshy's hammer is: (centre of the head, X across the head, Z down
    the handle), in Meshy's space, and the head's far end and the handle's
    end along Z, measured from that centre."""
    q = p.reshape(-1, 3)
    lo, hi = q.min(0), q.max(0)
    axis = int(np.argmax(hi - lo))  # the handle runs the long way
    rest = [k for k in range(3) if k != axis]
    # thickness along the axis, in bins, from points all over the surface
    # (a box's flat sides have corners only at their ends): the head is
    # the thick end
    v, f = meshy_bake.weld(p)
    pts = meshy_bake._sample(v, f, 40000)
    mid = np.median(pts[:, rest], 0)  # the shaft's line, near enough
    t = (pts[:, axis] - lo[axis]) / (hi[axis] - lo[axis])
    r = np.linalg.norm(pts[:, rest] - mid, axis=1)
    bins = 40
    b = np.minimum((t * bins).astype(int), bins - 1)
    width = np.array([np.percentile(r[b == k], 98) if (b == k).sum() > 5 else 0.0 for k in range(bins)])
    top = width[: bins // 4].mean() > width[-bins // 4 :].mean()  # head at the low end?
    if not top:
        width = width[::-1]
    shaft = np.median(width[bins // 3 : 2 * bins // 3])
    cut_at = shaft + 0.35 * (width.max() - shaft)
    k = int(np.argmax(width))
    while k + 1 < bins and width[k + 1] >= cut_at:
        k += 1
    cut = (k + 1) / bins  # the head's inner end, as a share of the length from its own end
    length = hi[axis] - lo[axis]
    down = np.zeros(3)
    down[axis] = 1.0 if top else -1.0  # from the head toward the grip
    head_end = lo[axis] if top else hi[axis]
    s = q[:, axis] if top else -q[:, axis]  # distance along `down`
    s0 = s.min()
    in_head = (s - s0) <= cut * length
    hq = q[in_head]
    # the head's longest way across (in the plane square to the handle)
    flat = hq[:, rest] - hq[:, rest].mean(0)
    w, vecs = np.linalg.eigh(flat.T @ flat)
    across = np.zeros(3)
    across[rest] = vecs[:, int(np.argmax(w))]
    # the head's centre: on the shaft's line, halfway down the head
    centre = np.zeros(3)
    centre[rest] = mid
    centre[axis] = head_end + down[axis] * 0.5 * cut * length
    return centre, _unit(across), down, cut * length, length


def to_hammer_space(p, vn, hid: str):
    """Meshy's hammer (T, 3, 3) in hammer space: (p, vn, head_bottom)."""
    centre, X, Z, head_len_axial, length = frame(p)
    Y = np.cross(Z, X)
    R = np.stack([X, Y, Z])  # rows: hammer axes in Meshy's space
    q = (p - centre) @ R.T
    n = vn @ R.T
    flat = q.reshape(-1, 3)
    head = flat[:, 2] <= 0.5 * head_len_axial
    xs = flat[head, 0]
    k = painted_head(hid) / (xs.max() - xs.min())
    q = q * k
    # the head centred across X
    flat = q.reshape(-1, 3)
    mid_x = 0.5 * (flat[head, 0].max() + flat[head, 0].min())
    q[..., 0] -= mid_x
    bottom = 0.5 * head_len_axial * k
    end = flat[:, 2].max()
    # below the head, stretched or squeezed so the grip ends at GRIP_END
    z = q[..., 2]
    if end > bottom + 1e-6:
        stretch = (GRIP_END - bottom) / (end - bottom)
        below = z > bottom
        z = np.where(below, bottom + (z - bottom) * stretch, z)
        q[..., 2] = z
        if abs(stretch - 1) > 1e-3:
            # normals under a stretch along Z: scale their Z by 1/stretch
            n = np.where(below[..., None], n * np.array([1.0, 1.0, 1.0 / stretch]), n)
            n = _unit(n)
    return q, n, bottom, k, end


# ---------------------------------------------------------------- splitting


def split(p, bottom: float):
    """Each triangle's side, True for the head: whole pieces (connected
    triangles), each going with where most of its area lies."""
    import scipy.sparse as sp
    from scipy.sparse.csgraph import connected_components

    v, f = meshy_bake.weld(p)
    T = len(f)
    A = sp.csr_matrix((np.ones(3 * T), (np.repeat(np.arange(T), 3), f.ravel())), shape=(T, len(v)))
    _, lab = connected_components((A @ A.T).tocsr(), directed=False)
    area = 0.5 * np.linalg.norm(np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]), axis=1)
    up = p[:, :, 2].mean(1) <= bottom
    head_share = np.bincount(lab, area * up) / np.maximum(np.bincount(lab, area), 1e-12)
    return head_share[lab] > 0.5


def measure(p, head) -> dict:
    """The head's striking face (its -X end), the face's half width and the
    block round the eye, as hammers.py measures its own."""
    q = p[head].reshape(-1, 3)
    x0, x1 = q[:, 0].min(), q[:, 0].max()
    half = 0.5 * (x1 - x0)
    near = q[q[:, 0] <= x0 + 0.15 * (x1 - x0)]
    radius = 0.5 * max(np.ptp(near[:, 1]), np.ptp(near[:, 2]))
    core = q[np.abs(q[:, 0]) <= 0.45 * half]
    if len(core) < 3:
        core = q
    return {
        "face": round(float(x0), 4),
        "radius": round(float(radius), 4),
        "body": [round(-0.45 * half, 4), round(0.45 * half, 4), round(float(np.abs(core[:, 1]).max()) * 0.9, 4),
                 round(float(np.abs(core[:, 2]).max()) * 0.9, 4)],
    }


# ---------------------------------------------------------------- glow


def _hsv(rgb):
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    mx, mn = rgb.max(-1), rgb.min(-1)
    d = mx - mn
    h = np.zeros_like(mx)
    m = d > 1e-6
    rr = m & (mx == r)
    gg = m & (mx == g) & ~rr
    bb = m & ~rr & ~gg
    h[rr] = ((g - b)[rr] / d[rr]) % 6
    h[gg] = (b - r)[gg] / d[gg] + 2
    h[bb] = (r - g)[bb] / d[bb] + 4
    h = h / 6.0
    s = np.where(mx > 1e-6, d / np.maximum(mx, 1e-6), 0)
    return h, s, mx


def emissive(maps: dict, tint) -> np.ndarray:
    """Where Meshy painted the glow: bright, saturated pixels near the
    material's glow colour, kept only where they are round."""
    import paint

    col = maps["Color"]
    h, s, v = _hsv(col)
    want = colorsys.rgb_to_hsv(*tint)[0]
    dh = np.abs(((h - want) + 0.5) % 1.0 - 0.5)
    emit = np.clip((v - 0.55) / 0.3, 0, 1) * (dh < 0.07) * (s > 0.45)
    emit, _ = paint.round_glow(emit.astype(np.float32))
    return np.clip(emit, 0, 1).astype(np.float32)


# ---------------------------------------------------------------- building


def source_of(hid: str):
    """Meshy's triangles for a hammer and its model's path: its own model, or
    its share of a set's (part.json, from meshy_split.py)."""
    part = MESHY / hid / "part.json"
    if part.exists():
        info = json.loads(part.read_text())
        path = MESHY / info["source"]
        p, uv, vn = load_glb(path)
        keep = np.asarray(info["faces"], int)
        return p[keep], uv[keep], vn[keep], path
    path = MESHY / hid / "model.glb"
    return (*load_glb(path), path)


def build(hid: str) -> dict:
    from uvbake import bake

    hp, huv, hvn, path = source_of(hid)
    hp, hvn, bottom, scale, end = to_hammer_space(hp, hvn, hid)
    src = meshy_bake.source(hp, huv, hvn, path)
    import fast_simplification as fs

    # TRIANGLES, or more where that would lose a part: a long thin shaft
    # of a few long triangles collapses first
    keep = min(1.0, TRIANGLES / len(src.f))
    while True:
        lv, lf = fs.simplify(src.v.astype(np.float32), src.f.astype(np.int32), target_reduction=1 - keep)
        lv, lf = lv.astype(np.float64), lf.astype(np.int64)
        err = meshy_bake.error(src.v, src.f, lv, lf)
        if keep >= 1.0 or (err["p95"] <= MAX_P95 and err["max"] <= MAX_ERROR):
            break
        keep = min(1.0, keep + 0.1)
    p = lv[lf]
    vn = meshy_bake.corner_normals(lv, lf)
    head = split(p, bottom)
    uv = meshy_bake.unwrap(p, SIZE, padding=4)
    surf = bake(p, uv, SIZE, None, vn)
    maps = meshy_bake.bake(src, surf)
    tint, strength = glow_of(hid)
    if strength > 0:
        e = emissive(maps, tint)
        if e.max() > 0.05:
            maps["Emissive"] = e
        else:
            strength = 0.0
    print(f"{hid}: {len(hp)} -> {len(p)} triangles ({int(head.sum())} head, {int((~head).sum())} handle); "
          f"surface within {err['p95']:.3f} studs (95%), {err['max']:.3f} at most; "
          f"scaled {scale:.2f}, handle {'stretched' if GRIP_END > end else 'squeezed'} "
          f"x{(GRIP_END - bottom) / max(end - bottom, 1e-6):.2f}; glow {strength:g}")
    return {"id": hid, "p": p, "uv": uv, "vn": vn, "head": head, "maps": maps, "strength": strength,
            "tint": tint, "error": err, "v": lv, "f": lf, "bottom": bottom, **measure(p, head)}


def write(built: list[dict]) -> None:
    MAPS.mkdir(parents=True, exist_ok=True)
    OUT.mkdir(exist_ok=True)
    manifest = {"atlases": [], "hammers": [], "parts": [], "models": []}
    records: list[list] = []
    for stale in OUT.glob("meshy*.fbx"):
        stale.unlink()
    for j, b in enumerate(built):
        model, slot = divmod(j, PER_MODEL)
        if slot == 0:
            records.append([])
        stem = f"{PREFIX}_{b['id']}"
        for stale in MAPS.glob(f"{stem}_*.png"):
            stale.unlink()
        files = {}
        for m, a in b["maps"].items():
            if m == "Metalness" and (a > 0.15).mean() < 0.01:
                continue  # a few specks of metal on wood are noise
            img = Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8), "RGB" if a.ndim == 3 else "L")
            img.save(MAPS / f"{stem}_{m}.png", optimize=True)
            files[m] = f"{stem}_{m}.png"
        manifest["atlases"].append({"name": stem, "maps": files, "strength": round(float(b["strength"]), 3),
                                    "tint": [round(float(c), 3) for c in b["tint"]]})
        origin = np.array([(slot % 8) * SPACING, 0.0, (slot // 8) * SPACING])
        entry = {"id": b["id"], "atlas": j, "model": model, "origin": origin.tolist(), "body": b["body"],
                 "radius": b["radius"], "face": b["face"], "design": "meshy"}
        p, uv, vn = b["p"], b["uv"], b["vn"]
        for part, sel in (("Head", b["head"]), ("Handle", ~b["head"])):
            rec = np.zeros(int(sel.sum()), fbx.SMOOTH_RECORD)
            rec["p"] = p[sel] + origin
            n = np.cross(p[sel][:, 1] - p[sel][:, 0], p[sel][:, 2] - p[sel][:, 0])
            rec["n"] = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
            rec["c"] = 1.0
            rec["uv"] = uv[sel]
            rec["vn"] = vn[sel]
            name = f"{stem}_{part}"
            records[model].append((name, rec))
            q = rec["p"].reshape(-1, 3)
            manifest["parts"].append({"name": name, "model": model, "triangles": len(rec), "min": q.min(0).tolist(),
                                      "max": q.max(0).tolist()})
            entry[part.lower()] = name
        manifest["hammers"].append(entry)
    for k, recs in enumerate(records):
        path = OUT / f"meshy{k + 1}.fbx"
        path.write_bytes(fbx.write_fbx(fbx.scene(recs)))
        tris = sum(len(r) for _, r in recs)
        manifest["models"].append({"name": f"Nail Meshy Hammers {k + 1}", "file": path.name, "triangles": tris})
        print(f"wrote {path} ({tris} triangles, {len(recs) // 2} hammers)")
    (OUT / "meshy.json").write_text(json.dumps(manifest, indent=1) + "\n")
    print(f"wrote {OUT / 'meshy.json'} ({len(built)} hammers)")


def sheet(built: list[dict], path: Path) -> None:
    import hammerlook as look

    cells = []
    for b in built:
        cell = look.views(b["p"], b["uv"], b["vn"], b["maps"], b["tint"], b["strength"])
        d = ImageDraw.Draw(cell)
        d.text((6, 4), f"{b['id']} (meshy, {len(b['p'])} tris)", fill=(255, 255, 255))
        cells.append(cell)
    w, h = cells[0].size
    per_row = 2
    rows = (len(cells) + per_row - 1) // per_row
    out = Image.new("RGB", (w * min(per_row, len(cells)), h * rows))
    for i, c in enumerate(cells):
        out.paste(c, ((i % per_row) * w, (i // per_row) * h))
    out.save(path)
    print(path)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--only", nargs="*")
    ap.add_argument("--sheet", action="store_true", help="review renders only")
    args = ap.parse_args()
    def hammer(d: Path) -> bool:  # sets live apart, in meshy/sets/
        return d.is_dir() and ((d / "part.json").exists() or (d / "model.glb").exists())

    ids = sorted(d.name for d in MESHY.iterdir() if hammer(d)) if MESHY.exists() else []
    if args.only:
        ids = [i for i in ids if i in args.only]
    if not ids:
        raise SystemExit("no Meshy hammers to import")
    built = [build(i) for i in ids]
    sheet(built, OUT / "meshy_sheet.png")
    if not args.sheet:
        write(built)


if __name__ == "__main__":
    main()
