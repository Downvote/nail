"""Facets -> cells -> 3D polygons.

A facet is a planar surface of the scene, marked as a polygon in strip
pixels with its 3D plane. The traced outline lines inside it cut it into
cells; each cell is lifted onto the plane. Later facets cover earlier ones.
"""
import os, numpy as np, cv2, json
from scipy import ndimage
import cam

# the traced reference: painted.png and clay.png (the render, 1624x484),
# lines.png (its white outlines, marked), sky.png (its open sky), segments.json
REF = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'reference')
OX, OY = 40, 320                    # canvas offset of strip pixel (0, 0)
CW, CH = 1624 + 80, 484 + 320 + 330  # canvas size (rows -320 .. 813)

# strip areas that are not scenery: the game's own hammer, nail and plank
HAMMER = [(1040, 205), (1050, 160), (1080, 95), (1120, 55), (1140, 30), (1170, 10), (1200, -2), (1262, -2),
          (1302, 18), (1332, 52), (1338, 82), (1300, 116), (1283, 124), (1623, 284), (1630, 284), (1630, 462),
          (1623, 462), (1458, 336), (1236, 208), (1216, 252), (1192, 274), (1165, 285), (1118, 270),
          (1068, 242), (1040, 224)]
NAIL = [(776, 258), (856, 258), (856, 282), (832, 300), (832, 392), (796, 392), (796, 300), (776, 282)]
PLANK = [(518, 354), (1106, 354), (1192, 403), (1192, 490), (434, 490), (434, 403)]


def poly_mask(polys, grow=0):
    m = np.zeros((CH, CW), np.uint8)
    for p in polys:
        cv2.fillPoly(m, [np.round(np.array(p, float) + [OX, OY]).astype(np.int32)], 1)
    if grow:
        m = cv2.dilate(m, np.ones((2 * grow + 1, 2 * grow + 1), np.uint8))
    return m > 0


def masks():
    return poly_mask([HAMMER], 4), poly_mask([NAIL], 3), poly_mask([PLANK], 2)


def canvas_lines():
    m = np.zeros((CH, CW), np.uint8)
    m[OY:OY + 484, OX:OX + 1624] = strip_lines()
    return m


def strip_lines():
    """The traced line mask, without the reference's bright bottom border."""
    lm = (cv2.imread(REF + '/lines.png', cv2.IMREAD_GRAYSCALE) > 0).astype(np.uint8)
    lm[475:] = 0
    return lm

def zones():
    """traced: the strip's scenery, cut by the reference's own lines;
    invented: beyond the strip and behind the hammer, cut by the invented
    parts' outlines; fill: under the nail and plank, which carry on from the
    cells around them (the game's own nail and plank hide them)."""
    ham, nail, plank = masks()
    strip = np.zeros((CH, CW), bool); strip[OY:OY + 484, OX:OX + 1624] = True
    traced = strip & ~ham & ~nail & ~plank
    invented = ~strip | ham
    fill = (nail | plank) & ~invented
    return traced, invented, fill


def labels_from_lines(lines, traced, invented):
    free = lines == 0
    st = [[0, 1, 0], [1, 1, 1], [0, 1, 0]]
    la, na = ndimage.label(free & traced, structure=st)
    lb, nb = ndimage.label(free & invented, structure=st)
    lab = np.where(lb > 0, lb + na, la)
    idx = ndimage.distance_transform_edt(lab == 0, return_distances=False, return_indices=True)
    return lab[idx[0], idx[1]], na


def plane_through(n, P):
    n = np.asarray(n, float); n = n / np.linalg.norm(n)
    return n, float(n @ np.asarray(P, float))

def floor_point(u, v, y=0.0):
    """World point at height y seen at strip (u, v)."""
    return cam.on_plane(np.array([u]), np.array([v]), [0, 1, 0], y)[0]

class Facet:
    def __init__(self, name, poly, n, c, mat, **kw):
        self.name, self.poly, self.mat = name, np.asarray(poly, float), mat
        n = np.asarray(n, float); self.n = n / np.linalg.norm(n); self.c = c
        # the visible side faces the eye
        if (cam.EYE @ self.n - self.c) < 0:
            self.n, self.c = -self.n, -self.c
        self.kw = kw

def front(name, poly, z, mat, **kw):
    return Facet(name, poly, [0, 0, 1], z, mat, **kw)

def front_on_floor(name, poly, u, v, mat, y=0.0, **kw):
    return front(name, poly, floor_point(u, v, y)[2], mat, **kw)

def side(name, poly, x, mat, **kw):
    return Facet(name, poly, [1, 0, 0], x, mat, **kw)

def side_on_floor(name, poly, u, v, mat, y=0.0, **kw):
    return side(name, poly, floor_point(u, v, y)[0], mat, **kw)

def flat(name, poly, y, mat, **kw):
    return Facet(name, poly, [0, 1, 0], y, mat, **kw)

def draw_synthetic(lines, polys):
    for p in polys:
        pts = np.round((np.asarray(p, float) + [OX, OY]) * 4).astype(np.int32)
        cv2.polylines(lines, [pts], False, 1, 2, lineType=cv2.LINE_8, shift=2)


def build(facets, min_area=10, eps=1.0, snap=0.8, synthetic=()):
    lines = canvas_lines()
    ham, nail, plank = masks()
    hidden = ham | nail | plank
    traced, invented, fill = zones()
    lines[~traced] = 0
    syn = np.zeros_like(lines)
    draw_synthetic(syn, synthetic)
    lines[(syn > 0) & invented] = 1
    lab, n_traced = labels_from_lines(lines, traced, invented)
    # colours come from the painted reference, never from the hidden parts
    ref = np.zeros((CH, CW, 3), np.float32)
    ref[OY:OY + 484, OX:OX + 1624] = cv2.imread(REF + '/painted.png')[..., ::-1] / 255.0
    sample = np.zeros((CH, CW), bool); sample[OY:OY + 484, OX:OX + 1624] = True
    sample &= ~hidden & ~cv2.dilate((lines > 0).astype(np.uint8), np.ones((3, 3), np.uint8)).astype(bool)
    fid = np.full((CH, CW), -1, np.int32)
    for i, f in enumerate(facets):
        pts = np.round(f.poly + [OX, OY]).astype(np.int32)
        if f.kw.get('invented'):
            # invented parts only ever fill the invented zone
            m = np.zeros((CH, CW), np.uint8)
            cv2.fillPoly(m, [pts], 1)
            fid[(m > 0) & invented] = i
        else:
            cv2.fillPoly(fid, [pts], i)
    sky = np.zeros((CH, CW), bool)
    sky[OY:OY + 484, OX:OX + 1624] = cv2.imread(REF + '/sky.png', cv2.IMREAD_GRAYSCALE) > 0
    keep_sky = np.array([f.kw.get('over_sky', False) for f in facets] + [True])
    fid[sky & ~keep_sky[fid]] = -1
    # a traced cell that one facet mostly covers goes to that facet whole, so
    # rough facet outlines snap to the traced lines
    if snap:
        flat_lab = lab.ravel(); flat_fid = fid.ravel()
        nf = len(facets)
        key = flat_lab.astype(np.int64) * (nf + 1) + (flat_fid + 1)
        uk, cnt = np.unique(key, return_counts=True)
        cl, cf = uk // (nf + 1), uk % (nf + 1) - 1
        tot = np.bincount(cl, weights=cnt)
        best = {}
        for l, f_, n_ in zip(cl, cf, cnt):
            if f_ >= 0 and (l not in best or n_ > best[l][1]):
                best[l] = (f_, n_)
        lut = np.full(lab.max() + 1, -2, np.int64)
        for l, (f_, n_) in best.items():
            if n_ >= snap * tot[l]:
                lut[l] = f_
        snapped = lut[lab]
        fid = np.where(snapped >= -1, snapped, fid).astype(np.int32)
        fid[sky & ~keep_sky[fid]] = -1
    out = []
    for i, f in enumerate(facets):
        inside = fid == i
        if not inside.any():
            continue
        cells = np.where(inside, lab, 0)
        ids, counts = np.unique(cells[inside], return_counts=True)
        # tiny cells (specks between lines) join their biggest neighbour
        big = set(ids[counts >= min_area].tolist())
        if not big:
            big = {int(ids[np.argmax(counts)])}
        small_mask = inside & ~np.isin(cells, list(big))
        if small_mask.any():
            keep = inside & ~small_mask
            idx = ndimage.distance_transform_edt(~keep, return_distances=False, return_indices=True)
            cells = np.where(small_mask, cells[idx[0], idx[1]], cells)
        polys = []
        for cid in big:
            m = ((cells == cid) & inside).astype(np.uint8)
            cs, _ = cv2.findContours(m, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
            for ct in cs:
                if cv2.contourArea(ct) < min_area:
                    continue
                ap = cv2.approxPolyDP(ct, eps, True)[:, 0, :].astype(float)
                if len(ap) < 3:
                    continue
                # pixel-corner contour -> continuous coordinates
                uv = ap + 0.5 - [OX, OY]
                piece = np.zeros((CH, CW), np.uint8)
                cv2.drawContours(piece, [ct], -1, 1, -1)
                pick = (piece > 0) & sample
                if pick.sum() < 4:
                    pick = (cells == cid) & sample
                if pick.sum() < 4:
                    pick = (lab == cid) & sample
                col = np.median(ref[pick], 0).tolist() if pick.sum() >= 4 else None
                polys.append({'uv': uv.tolist(), 'color': col, 'invented': bool(cid > n_traced), 'id': int(cid)})
        n, c = f.n, f.c
        out.append({'name': f.name, 'mat': f.mat, 'n': n.tolist(), 'c': c, 'cells': polys, **f.kw})
    return out, fid, lines

def preview(facets, built, fid, path):
    im = cv2.imread(REF + '/clay.png')
    can = np.full((CH, CW, 3), 30, np.uint8); can[OY:OY + 484, OX:OX + 1624] = (im * 0.55).astype(np.uint8)
    ov = can.copy()
    rng = np.random.default_rng(3)
    edges = []
    for f in built:
        base = rng.integers(60, 255, 3)
        for c in f['cells']:
            pts = np.round(np.array(c['uv']) + [OX, OY]).astype(np.int32)
            col = np.clip(base + rng.integers(-40, 40, 3), 0, 255)
            cv2.fillPoly(ov, [pts], tuple(int(x) for x in col))
            edges.append(pts)
    can = cv2.addWeighted(can, 0.5, ov, 0.5, 0)
    cv2.polylines(can, edges, True, (255, 255, 255), 1)
    cv2.rectangle(can, (OX, OY), (OX + 1623, OY + 483), (0, 200, 255), 1)
    cv2.imwrite(path, can)
