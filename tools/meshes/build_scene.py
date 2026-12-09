"""Traced reference + scene facets -> Shared.CourtyardMesh.

usage: build_scene.py [out.luau] [preview folder]
(out defaults to src/shared/CourtyardMesh.luau; with a preview folder it also
writes the cell map there, scene_cells.png, and its facet ids, scene_fid.npy)
"""
import os, sys, time, numpy as np, cv2
from scipy import ndimage
import cells as C, lines3d as L3, pack, scene, cam

t = time.time()
traced, invented, fill = C.zones()


def clip_to(poly, mask, eps=0.5):
    """Runs of a polyline (strip px) that lie where mask (canvas) is set."""
    p = np.asarray(poly, float)
    pts = [p[0]]
    for k in range(1, len(p)):
        seg = p[k] - p[k - 1]
        m = max(int(np.ceil(np.linalg.norm(seg))), 1)
        for j in range(1, m + 1):
            pts.append(p[k - 1] + seg * (j / m))
    pts = np.array(pts)
    cx = np.clip(np.floor(pts[:, 0] + C.OX).astype(int), 0, C.CW - 1)
    cy = np.clip(np.floor(pts[:, 1] + C.OY).astype(int), 0, C.CH - 1)
    ok = mask[cy, cx]
    runs, cur = [], []
    for q, g in zip(pts, ok):
        if g:
            cur.append(q)
        elif cur:
            runs.append(cur); cur = []
    if cur:
        runs.append(cur)
    out = []
    for r in runs:
        if len(r) < 3:
            continue
        a = cv2.approxPolyDP(np.array(r, np.float32).reshape(-1, 1, 2), eps, False)[:, 0, :]
        out.append(a.astype(float))
    return out


# traced lines: thinned, traced, simplified; those that run off the strip
# carry on into the invented zone
lm = C.strip_lines() > 0
hid = (~traced)[C.OY:C.OY + 484, C.OX:C.OX + 1624]
# close the mask first: a thin diagonal outline is a stair of pixels two
# wide, and thinned as it is it leaves a ladder of tiny criss-crossing
# pieces instead of one line down its middle
lm = cv2.morphologyEx(lm.astype(np.uint8), cv2.MORPH_CLOSE, np.ones((3, 3), np.uint8)) > 0
lm &= ~hid
paths = L3.trace(L3.skeletonize(lm))
polys = [L3.simplify(p) for p in paths if len(p) >= 2]
polys = L3.extend_at_edges(polys)
traced_runs, carried = [], []
for p in polys:
    traced_runs += clip_to(p, traced | fill, eps=0.01)
    carried += clip_to(p, invented)
# floor joints running off the bottom of the strip carry on toward the
# camera: the long straight runs the segment detector found near the edge
import json
segs = np.array(json.load(open(C.REF + '/segments.json'))).reshape(-1, 4)
fid_floor_rows = None
for x1, y1, x2, y2 in segs:
    a, b = np.array([x1, y1]), np.array([x2, y2])
    if np.linalg.norm(b - a) < 40:
        continue
    if a[1] > b[1]:
        a, b = b, a                      # b is the lower end
    d = (b - a) / np.linalg.norm(b - a)
    near_bottom = b[1] > 455
    near_side = (b[0] < 8 or b[0] > 1616) and b[1] > 380
    if not (near_bottom or near_side) or d[1] < 0.08:
        continue
    carried += clip_to([a, b + d * 260], invented)
synthetic = []
for p in scene.SYN:
    synthetic += clip_to(p, invented)
synthetic += carried
print('lines: traced', len(traced_runs), 'invented', len(synthetic), round(time.time() - t, 1), 's')

built, fid, _ = C.build(scene.R, snap=0.65, synthetic=synthetic)
print('cells', sum(len(f['cells']) for f in built), round(time.time() - t, 1), 's')
if len(sys.argv) > 2:
    np.save(os.path.join(sys.argv[2], 'scene_fid.npy'), fid)
    C.preview(scene.R, built, fid, os.path.join(sys.argv[2], 'scene_cells.png'))

# depth of the surface nearest the eye around each pixel, for the ribbons
depth = L3.depth_map(scene.R, fid)
depth[fid < 0] = np.inf
near = ndimage.minimum_filter(depth, size=5)
img = cv2.imread(C.REF + '/painted.png')[..., ::-1] / 255.0
# each outline as wide as the reference draws it there: twice the distance
# from its middle to its edge in the (closed) line mask, a pixel either way
# of the usual 2.3
width = cv2.distanceTransform(lm.astype(np.uint8), cv2.DIST_L2, 3)
width = np.clip(ndimage.grey_dilation(width, size=3) - 0.5, 0.75, 1.75)
rib = L3.ribbons(traced_runs, near, img, width_img=width)

# palettes: invented parts carry their own colour; traced facets reaching
# into the invented zone use their own median colour from the reference
paint = pack.clean_painting(hid, lm)
fac_col = {}
for i, f in enumerate(scene.R):
    if 'color' in f.kw:
        fac_col[f.name] = np.array(f.kw['color'])
    else:
        m = (fid == i) & traced
        fac_col[f.name] = np.median(paint[m], 0) if m.sum() > 20 else np.array([0.7, 0.55, 0.55])
pal_img = np.zeros((C.CH, C.CW, 3), np.float32)
for i, f in enumerate(scene.R):
    pal_img[fid == i] = fac_col[f.name]
# invented outlines: the colour of what they lie on, lightened most of the way to white
line_col = pal_img * 0.28 + 0.72 * np.array([1.0, 0.97, 0.95])
inv_rib = L3.ribbons(synthetic, near, None)
inv_rib = [(np.array([line_col[int(np.clip(q[1] + C.OY, 0, C.CH - 1)), int(np.clip(q[0] + C.OX, 0, C.CW - 1))] for q in uv]), a, b, uv)
           for _, a, b, uv in inv_rib]
print('ribbons', len(rib), '+', len(inv_rib), round(time.time() - t, 1), 's')

dist = ndimage.distance_transform_edt(~traced)
fade = np.clip(dist / 24.0, 0, 1)
pieces = pack.split_big(pack.build_pieces(built, paint, lambda f: fac_col[f['name']], fade))
print('pieces', len(pieces), 'verts', sum(len(p.verts) for p in pieces), 'tris', sum(len(p.tris) for p in pieces), round(time.time() - t, 1), 's')
data = pack.payload(pieces, rib + inv_rib)
out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'src', 'shared', 'CourtyardMesh.luau')
print('payload bytes', len(data), 'module chars', pack.write_module(data, out))
