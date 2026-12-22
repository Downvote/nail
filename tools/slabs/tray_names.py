"""Paint the names off the Meshy slabs' tops (request: "Paint over and
remove the names on top of them").

Seven trays came back with each material's name painted on its slabs' tops
(batches 16, 19, 28, 34, 38, 40 and 42). For each of their slabs:

- the top is drawn into texture space from its upward-facing triangles;
- the name is found as rows of letter shapes: stable light or dark regions
  (MSER) of letter size, side by side on one line, three or more in a row.
  A second word stacked under the first, or a name rotated a quarter turn
  in the texture, is found the same way. Wood grain, scales and spots are
  not letters in a row, so they stay;
- one box over all the name's lines, with a line's height of margin at each
  end for a first or last letter the search missed, kept off the rim (RIM)
  so the edge wear stays, is painted over in the colour, normal and
  metal-roughness maps alike: the quietest clean patch of the same top
  (few strokes, near, from well inside the rim and off the name) is
  shifted over it and blended in (Poisson), or it is inpainted where no
  clean patch is big enough;
- a second look on the painted top catches letters left near the box (a
  short word under the first, or a stray end), and paints them the same way.

Reads each slab from slabs_clean (else slabs), writes slabs_plain/<m>.glb in
its batch (every slab of a lettered tray, so the list stays whole), and
OUT/<m>.png: the top before, the area painted, and after. OUT/names.json
holds each slab's patch count and painted pixels.

    python3 -I tray_names.py OUT [material ...]
"""

import json
import sys
from pathlib import Path

import cv2
import numpy as np
import trimesh
from PIL import Image

TRAYS = Path(__file__).resolve().parent / "meshy_trays"
# 47, 48, 54 and 56: trays for the materials past 1 in 3 billion
LETTERED = (16, 19, 28, 34, 38, 40, 42, 47, 48, 54, 56)
RIM = 0.02  # of the texture's height: the rim band the paint never touches
SOURCE = 0.07  # patches are taken from at least this far inside the rim
PAD = 0.3  # of a line's height: margin above and below its letters (outlines, shadow)
END = 1.0  # of a line's height: margin at each end, for a first or last letter missed
NEAR = 3.0  # second look: lines within this many line heights of the first boxes
STROKE = 28  # top-hat / black-hat level of a thin light or dark stroke
# names too faint for the letter search (ghost letters a shade off a smooth
# wash): the middle of the top is blurred instead, feathered into the rest
FAINT = {"lastdodofeather"}
WASH_INSET = 0.16  # of the top's width and height: the blur stays this far inside
WASH_SIGMA = 0.06  # of the top's height: how far the blur spreads
# trays whose names run in one line along the bottom of each top (batch 56):
# boxes there reach the rim and smear the whole top, so the strip over the
# name is replaced by the strip just above it, shifted down (a mirror turns
# diagonal brush strokes into chevrons), feathered in at both ends
BAND = {56}
BAND_PAD = 0.45  # of the letters' height: strip margin above and below them


def top_mask(m, size, up=0.35):
    v, f, uv = np.asarray(m.vertices), np.asarray(m.faces), np.asarray(m.visual.uv)
    t = v[f]
    n = np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0])
    n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12
    W, H = size
    mask = np.zeros((H, W), np.uint8)
    for tri in f[n[:, 1] > up]:
        p = uv[tri] % 1.0
        pts = np.stack([p[:, 0] * (W - 1), (1 - p[:, 1]) * (H - 1)], 1).round().astype(np.int32)
        cv2.fillPoly(mask, [pts], 255)
    k = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (int(H * 0.03) | 1,) * 2)
    return cv2.morphologyEx(mask, cv2.MORPH_CLOSE, k)


def candidates(g, top, H):
    """Stable regions (MSER, light and dark) of glyph size inside the top."""
    eq = cv2.createCLAHE(3.0, (8, 8)).apply(g)
    ms = cv2.MSER_create(4, int((H * 0.006) ** 2), int((H * 0.12) ** 2))
    boxes = []
    for img in (eq, 255 - eq):
        regs, bbs = ms.detectRegions(img)
        for r, (x, y, w, h) in zip(regs, bbs):
            if not (H * 0.02 <= max(w, h) <= H * 0.12):
                continue
            fill = len(r) / float(w * h)
            if not (0.12 <= fill <= 0.92):
                continue
            if top[y + h // 2, x + w // 2] == 0:
                continue
            boxes.append((x, y, w, h))
    return np.array(boxes, float).reshape(-1, 4)


def _rows(boxes, H):
    """Rows of glyphs: upright-ish boxes of similar height sharing most of
    their height, close together; biggest first while a row has 3+ glyphs."""
    asp = boxes[:, 2] / boxes[:, 3]
    left = boxes[(asp >= 0.12) & (asp <= 1.6) & (boxes[:, 3] >= H * 0.02)]
    allb = boxes
    out = []
    while len(left):
        y0s, y1s, hs = left[:, 1], left[:, 1] + left[:, 3], left[:, 3]
        best = None
        for i in range(len(left)):
            ov = np.minimum(y1s, y1s[i]) - np.maximum(y0s, y0s[i])
            same = (ov >= 0.6 * np.minimum(hs, hs[i])) & (hs / hs[i] > 0.55) & (hs / hs[i] < 1.8)
            sel = left[same]
            sel = sel[np.argsort(sel[:, 0])]
            runs, cur, right = [], [sel[0]], sel[0, 0] + sel[0, 2]
            for bb in sel[1:]:
                if bb[0] - right > hs[i] * 0.9:
                    runs.append(np.array(cur))
                    cur = []
                cur.append(bb)
                right = max(right, bb[0] + bb[2])
            runs.append(np.array(cur))
            for r in runs:
                k = len(np.unique(np.round((r[:, 0] + r[:, 2] / 2) / (hs[i] * 0.4))))
                if best is None or k > best[0]:
                    best = (k, r)
        if best[0] < 3:
            break
        r = best[1]
        x0, y0 = r[:, 0].min(), r[:, 1].min()
        x1, y1 = (r[:, 0] + r[:, 2]).max(), (r[:, 1] + r[:, 3]).max()
        h = float(np.median(r[:, 3]))
        # first/last letters a little taller or wider (capitals, swashes)
        for _ in range(2):
            ax0, ay0 = allb[:, 0], allb[:, 1]
            ax1, ay1 = ax0 + allb[:, 2], ay0 + allb[:, 3]
            vov = np.minimum(ay1, y1) - np.maximum(ay0, y0)
            near = (ax1 > x0 - 0.5 * h) & (ax0 < x1 + 0.5 * h)
            glyph = (allb[:, 3] >= 0.6 * h) & (allb[:, 3] <= 1.8 * h) & (allb[:, 2] <= 1.6 * allb[:, 3])
            grow = near & glyph & (vov >= 0.6 * allb[:, 3])
            if not grow.any():
                break
            nx0, nx1 = min(x0, ax0[grow].min()), max(x1, ax1[grow].max())
            ny0, ny1 = min(y0, ay0[grow].min()), max(y1, ay1[grow].max())
            if (nx0, nx1, ny0, ny1) == (x0, x1, y0, y1):
                break
            x0, x1, y0, y1 = nx0, nx1, ny0, ny1
        bx0, by0 = left[:, 0], left[:, 1]
        bx1, by1 = bx0 + left[:, 2], by0 + left[:, 3]
        ov = (np.clip(np.minimum(bx1, x1) - np.maximum(bx0, x0), 0, None)
              * np.clip(np.minimum(by1, y1) - np.maximum(by0, y0), 0, None))
        out.append((float(x0), float(y0), float(x1), float(y1), best[0], h))
        left = left[~(ov > 0.5 * left[:, 2] * left[:, 3])]
    return out


def _name(rows):
    """The name: the strongest row, plus rows of like height beside it
    (a split word) or stacked under/over it (a second word)."""
    if not rows:
        return []
    b = rows[0]
    bw, bh, rh = b[2] - b[0], b[5], b[3] - b[1]
    bcx, bcy = (b[0] + b[2]) / 2, (b[1] + b[3]) / 2
    keep = [b]
    for r in rows[1:]:
        if not (0.6 <= r[5] / bh <= 1.7) or r[4] < 3:
            continue
        cx, cy = (r[0] + r[2]) / 2, (r[1] + r[3]) / 2
        gap = max(r[0] - b[2], b[0] - r[2])
        beside = abs(cy - bcy) < 0.5 * bh and gap < 3 * bh
        stacked = abs(cy - bcy) < 2.4 * max(rh, r[3] - r[1]) and abs(cx - bcx) < 0.35 * max(bw, r[2] - r[0])
        if beside:  # a word split in two: one box over both
            keep[0] = (min(keep[0][0], r[0]), min(keep[0][1], r[1]), max(keep[0][2], r[2]),
                       max(keep[0][3], r[3]), keep[0][4] + r[4], keep[0][5])
        elif stacked:
            keep.append(r)
    return keep


def find_names(g, top, H):
    """Name lines, read across or (rotated in the texture) down, as boxes
    (x0, y0, x1, y1, glyphs, glyph height)."""
    b = candidates(g, top, H)
    if len(b) == 0:
        return []
    across = _name(_rows(b, H))
    down = [(y0, x0, y1, x1, k, h) for x0, y0, x1, y1, k, h in _name(_rows(b[:, [1, 0, 3, 2]], H))]
    # the way with the longer best line wins (a rotated name's letters can
    # pair up into short false lines read across, and the other way round)
    best = [max((l[4] for l in ls), default=0) for ls in (across, down)]
    return across if best[0] >= best[1] else down


def _box(lines, inner):
    """One box over the given lines, padded round their letters and kept
    inside the rim; and the lines' height. A single box over a name of two
    lines leaves no edge between them to smear letters into the fill."""
    rects = []
    rh = 0.0
    for x0, y0, x1, y1 in (l[:4] for l in lines):
        down = (x1 - x0) < (y1 - y0)  # rotated in the texture: the line runs along y
        h = (x1 - x0) if down else (y1 - y0)
        px, py = (PAD * h, END * h) if down else (END * h, PAD * h)
        rects.append((x0 - px, y0 - py, x1 + px, y1 + py))
        rh = max(rh, h)
    r = np.array(rects)
    box = np.zeros(inner.shape, np.uint8)
    cv2.rectangle(box, (int(r[:, 0].min()), int(r[:, 1].min())), (int(r[:, 2].max()), int(r[:, 3].max())), 255, cv2.FILLED)
    box[~inner] = 0
    return box, rh


def strokes(col):
    """Thin light or dark strokes (letters, highlights, scratches)."""
    H = col.shape[0]
    g = cv2.cvtColor(col, cv2.COLOR_RGB2LAB)[..., 0].astype(np.float32)
    k = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (int(H * 0.03) | 1,) * 2)
    th = cv2.morphologyEx(g, cv2.MORPH_TOPHAT, k)
    bh = cv2.morphologyEx(g, cv2.MORPH_BLACKHAT, k)
    return ((th > STROKE) | (bh > STROKE)).astype(np.uint8)


def _rect_sums(ii, h, w):
    """Sums of every h x w window, from an integral image: [top, left]."""
    return ii[h:, w:] - ii[:-h, w:] - ii[h:, :-w] + ii[:-h, :-w]


def clean_shift(box, ok, busy):
    """Where the box's patch comes from: a window of the same size lying on
    clean top (ok), as quiet as can be (fewest strokes in busy) and near.
    None when the top has no such window."""
    ys, xs = np.nonzero(box)
    y0, y1, x0, x1 = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
    h, w = y1 - y0, x1 - x0
    H = box.shape[0]
    bad = _rect_sums(cv2.integral((~ok).astype(np.uint8)), h, w) / float(h * w)
    noise = _rect_sums(cv2.integral(busy), h, w) / float(h * w)
    Y, X = np.mgrid[0:bad.shape[0], 0:bad.shape[1]]
    valid = (bad <= 0.005) & ~((np.abs(Y - y0) < h) & (np.abs(X - x0) < w))
    valid[0, :] = valid[:, 0] = False
    if not valid.any():
        return None
    cost = noise + 0.05 * np.hypot(Y - y0, X - x0) / H
    cost[~valid] = np.inf
    i = np.unravel_index(int(np.argmin(cost)), cost.shape)
    return int(i[0] - y0), int(i[1] - x0)


def paint(im, box, sh):
    """Paint one box out of one map: the patch at shift sh blended in
    (Poisson), or inpainting when there is no patch."""
    if sh is None:
        return cv2.inpaint(im, box, 9, cv2.INPAINT_TELEA)
    ys, xs = np.nonzero(box)
    centre = (int((xs.min() + xs.max() + 1) // 2), int((ys.min() + ys.max() + 1) // 2))
    src = np.roll(np.roll(im, -sh[0], 0), -sh[1], 1)
    # seamlessClone writes into its mask: hand it a copy
    return cv2.seamlessClone(src, im, box.copy(), centre, cv2.NORMAL_CLONE)


def plan(col, mask):
    """The boxes to paint over and each one's patch, [(box, shift)], worked
    out on the colour map: one box over the name's lines, then a second look
    at the painted top for letters left next to it (a word or letter the
    first look missed)."""
    H = col.shape[0]
    n, lab, st, _ = cv2.connectedComponentsWithStats(mask)
    top = (lab == 1 + int(np.argmax(st[1:, cv2.CC_STAT_AREA]))).astype(np.uint8) * 255
    # raised letters leave holes in the top (their sides face sideways):
    # filled, so the distance is to the top's outer edge
    solid = mask.copy()
    cs, _ = cv2.findContours(solid, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
    cv2.drawContours(solid, cs, -1, 255, cv2.FILLED)
    dist = cv2.distanceTransform((solid > 0).astype(np.uint8), cv2.DIST_L2, 5)
    inner = dist > H * RIM
    busy = strokes(col)
    steps: list = []
    done = np.zeros(mask.shape, np.uint8)
    keep_off = np.zeros(mask.shape, np.uint8)
    im = col
    reach = 0.0
    for look in range(2):
        g = cv2.cvtColor(im, cv2.COLOR_RGB2LAB)[..., 0]
        lines = find_names(g, top, H)
        groups = [lines] if not look and lines else [[l] for l in lines]
        boxes = []
        for group in groups:
            box, rh = _box(group, inner)
            if not box.any():
                continue
            if look:
                near = cv2.dilate(done, cv2.getStructuringElement(cv2.MORPH_RECT, (int(reach) | 1,) * 2))
                if not near[box > 0].any() or (done[box > 0] > 0).mean() > 0.7:
                    continue
            boxes.append((box, rh))
        if not boxes:
            break
        for box, rh in boxes:
            grow = int(rh) | 1
            keep_off |= cv2.dilate(box, cv2.getStructuringElement(cv2.MORPH_RECT, (grow, grow)))
            reach = max(reach, NEAR * rh)
        ok = (dist > H * SOURCE) & (keep_off == 0)
        for box, rh in boxes:
            sh = clean_shift(box, ok, busy)
            steps.append((box, sh))
            im = paint(im, box, sh)
            done |= box
    return steps


def maps_of(mat):
    names = ["baseColorTexture", "normalTexture", "metallicRoughnessTexture"]
    return [(n, getattr(mat, n)) for n in names if getattr(mat, n, None) is not None]


def band(src: Path, dst: Path, review: Path) -> tuple[int, int]:
    """BAND trays: the strip over the name's line(s), copied from the strip
    just above it, full width of the top, feathered in at both ends."""
    m = trimesh.load(src, force="mesh", process=False)
    mat = m.visual.material
    col = np.asarray(mat.baseColorTexture.convert("RGB"))
    H = col.shape[0]
    mask = top_mask(m, mat.baseColorTexture.size)
    n, lab, st, _ = cv2.connectedComponentsWithStats(mask)
    top = (lab == 1 + int(np.argmax(st[1:, cv2.CC_STAT_AREA]))).astype(np.uint8) * 255
    ys, xs = np.nonzero(top)
    ty0, ty1, tx0, tx1 = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
    g = cv2.cvtColor(col, cv2.COLOR_RGB2LAB)[..., 0]
    lines = [l for l in find_names(g, top, H) if (l[1] + l[3]) / 2 > ty0 + 0.5 * (ty1 - ty0)]
    if not lines or any((l[2] - l[0]) < (l[3] - l[1]) for l in lines):
        return 0, 0
    h = max(l[5] for l in lines)
    a = int(min(l[1] for l in lines) - BAND_PAD * h)
    b = int(min(max(l[3] for l in lines) + BAND_PAD * h, ty1 - 1))
    span = b - a
    if a - span < ty0:
        return 0, 0
    feather = max(2, int(0.3 * h))
    alpha = np.ones(span, np.float32)
    ramp = np.linspace(0, 1, feather + 2)[1:-1]
    alpha[:feather] = ramp
    alpha[-feather:] = ramp[::-1]
    for name, img in maps_of(mat):
        arr = np.asarray(img.convert("RGB")).astype(np.float32)
        sc = arr.shape[0] / H
        r0, r1 = int(a * sc), int(a * sc) + max(1, int(round(span * sc)))
        rr = np.arange(r0, r1)
        sr = rr - (r1 - r0)
        c0, c1 = int(tx0 * sc), int(tx1 * sc)
        al = np.interp(np.linspace(0, span - 1, len(rr)), np.arange(span), alpha)[:, None, None]
        arr[r0:r1, c0:c1] = arr[r0:r1, c0:c1] * (1 - al) + arr[sr, c0:c1] * al
        setattr(mat, name, Image.fromarray(arr.clip(0, 255).astype(np.uint8)))
    dst.parent.mkdir(parents=True, exist_ok=True)
    m.export(dst)
    after = np.asarray(mat.baseColorTexture.convert("RGB"))
    strip = np.zeros(col.shape[:2], np.uint8)
    strip[a:b, tx0:tx1] = 255
    strip[top == 0] = 0
    c = np.repeat(strip[ty0:ty1, tx0:tx1, None], 3, 2)
    Image.fromarray(np.concatenate([col[ty0:ty1, tx0:tx1], c, after[ty0:ty1, tx0:tx1]], 1)).save(review)
    return 1, int((strip > 0).sum())


def plain(src: Path, dst: Path, review: Path) -> tuple[int, int]:
    m = trimesh.load(src, force="mesh", process=False)
    mat = m.visual.material
    col = np.asarray(mat.baseColorTexture.convert("RGB"))
    mask = top_mask(m, mat.baseColorTexture.size)
    steps = plan(col, mask)
    fixed = {}
    for name, img in maps_of(mat):
        arr = np.asarray(img.convert("RGB"))
        sc = arr.shape[0] / col.shape[0]
        for box, sh in steps:
            if arr.shape[:2] != col.shape[:2]:
                box = cv2.resize(box, (arr.shape[1], arr.shape[0]), interpolation=cv2.INTER_NEAREST)
                sh = None if sh is None else (int(round(sh[0] * sc)), int(round(sh[1] * sc)))
            arr = paint(arr, box, sh)
        fixed[name] = arr
    for name, arr in fixed.items():
        setattr(mat, name, Image.fromarray(arr))
    dst.parent.mkdir(parents=True, exist_ok=True)
    m.export(dst)
    ys, xs = np.nonzero(mask)
    y0, y1, x0, x1 = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
    let = np.zeros(mask.shape, np.uint8)
    for b, _sh in steps:
        let |= b
    c = np.repeat(let[y0:y1, x0:x1, None], 3, 2)
    Image.fromarray(np.concatenate([col[y0:y1, x0:x1], c, fixed["baseColorTexture"][y0:y1, x0:x1]], 1)).save(review)
    return len(steps), int((let > 0).sum())


def wash(path: Path, review: Path) -> int:
    """Blur the middle of a slab's top in every map, feathered into the rest
    (FAINT): ghost letters on a smooth wash go, the wash stays."""
    m = trimesh.load(path, force="mesh", process=False)
    mat = m.visual.material
    size = mat.baseColorTexture.size
    mask = top_mask(m, size, up=0.9)
    # the flat top's own chart: the largest piece facing straight up (bevel
    # strips face up a little and sit elsewhere in the atlas)
    n, lab, stats, _ = cv2.connectedComponentsWithStats((mask > 0).astype(np.uint8))
    mask = (lab == 1 + int(np.argmax(stats[1:, cv2.CC_STAT_AREA]))).astype(np.float32)
    ys, xs = np.nonzero(mask)
    y0, y1, x0, x1 = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
    h, w = y1 - y0, x1 - x0
    keep = np.zeros(mask.shape, np.float32)
    iy, ix = int(h * WASH_INSET), int(w * WASH_INSET)
    keep[y0 + iy : y1 - iy, x0 + ix : x1 - ix] = 1.0
    keep = cv2.GaussianBlur(keep, (0, 0), h * 0.05) * (mask > 0)
    before = np.asarray(mat.baseColorTexture.convert("RGB"))
    for name, img in maps_of(mat):
        arr = np.asarray(img.convert("RGB")).astype(np.float32)
        same = arr.shape[:2] == keep.shape
        k = keep if same else cv2.resize(keep, (arr.shape[1], arr.shape[0]))
        on = mask if same else cv2.resize(mask, (arr.shape[1], arr.shape[0]))
        s = h * WASH_SIGMA * arr.shape[0] / keep.shape[0]
        # blurred from the top's own texels only, so nothing off it bleeds in
        soft = cv2.GaussianBlur(arr * on[..., None], (0, 0), s) / np.maximum(cv2.GaussianBlur(on, (0, 0), s), 1e-3)[..., None]
        out = arr * (1 - k[..., None]) + soft * k[..., None]
        setattr(mat, name, Image.fromarray(out.clip(0, 255).astype(np.uint8)))
    m.export(path)
    after = np.asarray(mat.baseColorTexture.convert("RGB"))
    c = np.repeat((keep[y0:y1, x0:x1, None] * 255).astype(np.uint8), 3, 2)
    Image.fromarray(np.concatenate([before[y0:y1, x0:x1], c, after[y0:y1, x0:x1]], 1)).save(review)
    return int((keep > 0.5).sum())


def main() -> None:
    out = Path(sys.argv[1])
    only = set(sys.argv[2:])
    out.mkdir(parents=True, exist_ok=True)
    report = {}
    for n in LETTERED:
        folder = TRAYS / f"batch{n}v2"
        for s in json.loads((folder / "manifest.json").read_text())["slabs"]:
            m = s["material"]
            if only and m not in only:
                continue
            src = next((p for p in (folder / "slabs_clean" / f"{m}.glb", folder / "slabs" / f"{m}.glb") if p.exists()), None)
            if src is None:
                continue
            fix = band if n in BAND else plain
            patches, px = fix(src, folder / "slabs_plain" / f"{m}.glb", out / f"{n:02d}_{m}.png")
            if m in FAINT:
                px += wash(folder / "slabs_plain" / f"{m}.glb", out / f"{n:02d}_{m}.png")
            report[m] = {"batch": n, "patches": patches, "pixels": px}
            print(f"batch{n} {m:22s} {patches} patches, {px} px painted over", flush=True)
    (out / "names.json").write_text(json.dumps(report, indent=1))
    print(f"{len(report)} slabs, {sum(1 for r in report.values() if r['pixels'] == 0)} with nothing found")


if __name__ == "__main__":
    main()
