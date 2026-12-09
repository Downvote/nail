"""How well the rendered outlines match the marked ones, seen from the bench
camera with pixel-centre sampling and occlusion, as a GPU draws them.

usage: measure.py tris.bin ids.npy   (ids.npy: written by rtris.py next to its png)
"""
import sys, numpy as np, cv2
import rtris, cells as C, lines3d as L3

P, N, Cc, G = rtris.load(sys.argv[1])
ib = np.load(sys.argv[2])
line = np.zeros(ib.shape, bool)
ok = ib >= 0
line[ok] = G[ib[ok]] == 2  # group 2: Lines
traced, invented, fill = C.zones()
hid = (~traced)[C.OY:C.OY + 484, C.OX:C.OX + 1624]
lm = C.strip_lines() > 0
lm &= ~hid
closed = (cv2.morphologyEx(lm.astype(np.uint8), cv2.MORPH_CLOSE, np.ones((3, 3), np.uint8)) > 0) & ~hid
sk = L3.skeletonize(closed)
line[hid] = False
print('length of the marked lines drawn', round((sk & line).sum() / sk.sum(), 3))
print('marked pixels drawn             ', round((lm & line).sum() / lm.sum(), 3))
near = cv2.dilate(lm.astype(np.uint8), np.ones((3, 3), np.uint8)) > 0
print('drawn pixels on a marked line   ', round((line & near).sum() / line.sum(), 3))
