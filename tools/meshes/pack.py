"""Facets + ribbons -> triangles with per-corner colours -> one binary payload.

Each traced cell is cut on a pixel grid (finer inside the strip) so its
corners can carry the reference's painted shading; corner colours come from
the reference with its outlines (and the hammer, nail and plank) painted
out. Payload layout (little-endian), base64 in the Luau module:

  u16 piece count, then per piece:
    u8 material index, f32 nx ny nz, u16 vertex count, u32 triangle count,
    vertex count x (f32 x y z, u8 r g b), triangle count x (u16 a b c)
  u32 line count, then per line:
    u16 point count, point count x (f32 left xyz, f32 right xyz, u8 r g b)
"""
import struct, base64, numpy as np, cv2
from scipy import ndimage
from shapely.geometry import Polygon, box
from shapely import constrained_delaunay_triangles
import cam, cells as C, clean, export

MATS = ['Floor', 'Stone', 'Wood', 'Crate', 'Plank', 'Metal', 'Cloth']


def clean_painting(hidden_strip, lines_strip):
    """The reference with outlines and non-scenery painted out, extended over
    the whole canvas by nearest colour, lightly blurred."""
    ref = cv2.imread(C.REF + '/painted.png')
    ref[475:] = ref[474]          # its bottom rows are a bright border
    hole = (cv2.dilate(lines_strip.astype(np.uint8), np.ones((3, 3), np.uint8)) > 0) | hidden_strip
    ref = cv2.inpaint(ref, hole.astype(np.uint8) * 255, 4, cv2.INPAINT_TELEA)
    can = np.zeros((C.CH, C.CW, 3), np.uint8)
    can[C.OY:C.OY + 484, C.OX:C.OX + 1624] = ref
    have = np.zeros((C.CH, C.CW), bool); have[C.OY:C.OY + 484, C.OX:C.OX + 1624] = True
    idx = ndimage.distance_transform_edt(~have, return_distances=False, return_indices=True)
    can = can[idx[0], idx[1]]
    can = cv2.GaussianBlur(can, (0, 0), 1.6)
    return can[..., ::-1].astype(np.float32) / 255.0


def sample(paint, uv):
    x = np.clip(uv[:, 0] + C.OX, 0, C.CW - 1.001); y = np.clip(uv[:, 1] + C.OY, 0, C.CH - 1.001)
    x0 = np.floor(x - 0.5).astype(int).clip(0, C.CW - 2); y0 = np.floor(y - 0.5).astype(int).clip(0, C.CH - 2)
    fx = (x - 0.5 - x0).clip(0, 1)[:, None]; fy = (y - 0.5 - y0).clip(0, 1)[:, None]
    return (paint[y0, x0] * (1 - fx) * (1 - fy) + paint[y0, x0 + 1] * fx * (1 - fy)
            + paint[y0 + 1, x0] * (1 - fx) * fy + paint[y0 + 1, x0 + 1] * fx * fy)


def in_strip(x, y):
    return 0 <= x <= 1624 and 0 <= y <= 484


def grid_pieces(poly, step_in=14, step_out=32):
    """The polygon cut along a grid (finer where it lies in the strip)."""
    x0, y0, x1, y1 = poly.bounds
    out = []
    step = step_in if poly.intersects(box(0, 0, 1624, 484)) else step_out
    gx = np.arange(np.floor(x0 / step) * step, x1 + step, step)
    gy = np.arange(np.floor(y0 / step) * step, y1 + step, step)
    for a in gx:
        for b in gy:
            sq = box(a, b, a + step, b + step)
            if not sq.intersects(poly):
                continue
            piece = poly.intersection(sq)
            if piece.is_empty or piece.area < 0.05:
                continue
            out.append(piece)
    return out


def cell_triangles(uv, step_in=14, grow=0.0):
    """Triangles (3x2 uv each) covering one cell outline."""
    p = Polygon(uv)
    if not p.is_valid:
        p = p.buffer(0)
    if grow:
        p = p.buffer(grow, join_style='mitre', mitre_limit=2.0)
    if p.is_empty:
        return []
    tris = []
    for piece in grid_pieces(p, step_in):
        geoms = getattr(piece, 'geoms', [piece])
        for g in geoms:
            if g.geom_type != 'Polygon' or g.area < 0.05:
                continue
            for t in constrained_delaunay_triangles(g).geoms:
                c = np.array(t.exterior.coords)[:3]
                if abs(clean.area2(c)) > 1e-4:
                    tris.append(c)
    return tris


class Piece:
    def __init__(self, mat, n):
        self.mat, self.n = mat, np.asarray(n, float)
        self.keys, self.verts, self.uvs, self.cols, self.tris = {}, [], [], [], []

    def vert(self, P, uv, col, tag=None):
        k = tuple(np.round(P, 4)) + (tag,)
        i = self.keys.get(k)
        if i is None:
            i = len(self.verts)
            self.keys[k] = i
            self.verts.append(P); self.uvs.append(uv); self.cols.append(col)
        return i


def cell_hash(i):
    h = (i * 73856093) % 1000003
    return (h * 0.618034) % 1.0


def build_pieces(built, paint, palette, fade):
    """paint: clean painting (canvas); palette(facet) -> RGB for invented
    cells; fade: canvas map, 0 in the traced zone rising to 1 away from it."""
    pieces = {}
    for f in built:
        base = np.array(palette(f), float)
        for c in f['cells']:
            uv = np.array(c['uv'])
            n, k = export.plane_for(f, uv)
            key = (f['mat'], tuple(np.round(n, 4)), round(float(k), 4))
            pc = pieces.get(key)
            if pc is None:
                pc = pieces[key] = Piece(f['mat'], n)
            own = None
            if c.get('invented'):
                own = np.clip(base * (1 + (cell_hash(c['id']) - 0.5) * 0.12), 0, 1)
            # cells overlap their neighbours by a hair, so no crack shows
            for t in cell_triangles(uv, grow=1.0):
                P = cam.on_plane(t[:, 0], t[:, 1], n, k)
                d = cam.EYE[2] - P[:, 2]
                if not np.all(np.isfinite(P)) or d.min() < 0.5:
                    continue
                cols = sample(paint, t)
                if own is not None:
                    fx = np.clip(t[:, 0] + C.OX, 0, C.CW - 1).astype(int)
                    fy = np.clip(t[:, 1] + C.OY, 0, C.CH - 1).astype(int)
                    w = fade[fy, fx][:, None]
                    cols = cols * (1 - w) + own[None] * w
                tag = c['id'] if own is not None else None
                ids = [pc.vert(P[j], t[j], cols[j], tag) for j in range(3)]
                if len(set(ids)) < 3:
                    continue
                a, b, cc = (pc.verts[i] for i in ids)
                if np.cross(b - a, cc - a) @ (cam.EYE - a) < 0:
                    ids = [ids[0], ids[2], ids[1]]
                pc.tris.append(ids)
    return [p for p in pieces.values() if p.tris]


def split_big(pieces, max_verts=60000):
    out = []
    for p in pieces:
        if len(p.verts) <= max_verts:
            out.append(p)
            continue
        cur = Piece(p.mat, p.n)
        remap = {}
        for t in p.tris:
            if len(cur.verts) > max_verts - 3:
                out.append(cur); cur = Piece(p.mat, p.n); remap = {}
            ids = []
            for i in t:
                if i not in remap:
                    remap[i] = cur.vert(p.verts[i], p.uvs[i], p.cols[i], i)
                ids.append(remap[i])
            cur.tris.append(ids)
        out.append(cur)
    return out


def rgb8(c):
    return [int(round(min(max(x, 0.0), 1.0) * 255)) for x in c]


def payload(pieces, rib):
    b = bytearray()
    b += struct.pack('<H', len(pieces))
    for p in pieces:
        V = np.array(p.verts); cols = np.array(p.cols)
        b += struct.pack('<B3fHI', MATS.index(p.mat), *p.n, len(V), len(p.tris))
        for P, col in zip(V, cols):
            b += struct.pack('<3f3B', *P, *rgb8(col))
        for t in p.tris:
            b += struct.pack('<3H', *t)
    b += struct.pack('<I', len(rib))
    for cols, Lp, Rp, uvs in rib:
        b += struct.pack('<H', len(Lp))
        for i, (a, r) in enumerate(zip(Lp, Rp)):
            c = cols[i] if cols is not None else (0.96, 0.94, 0.92)
            b += struct.pack('<6f3B', *a, *r, *rgb8(c))
    return bytes(b)


def write_module(data, path, chunk=100000):
    s = base64.b64encode(data).decode()
    parts = [s[i:i + chunk] for i in range(0, len(s), chunk)]
    out = ['--!strict', '-- Generated by tools/meshes from the traced reference. Do not edit by hand.',
           '-- The courtyard\'s triangles and outline strips, packed by pack.py and',
           '-- read by Courtyard.decode in tools/meshes/lib (see there for the layout).', '',
           'return table.concat({']
    for q in parts:
        out.append('\t"' + q + '",')
    out.append('})')
    open(path, 'w').write('\n'.join(out) + '\n')
    return len(s)
