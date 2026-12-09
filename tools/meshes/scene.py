"""Every surface of the reference, as facets: a rough outline in strip pixels
and the plane it lies on. Traced cells snap to the facet that covers most of
them, so outlines only need to be close. Facets are painted far to near:
later ones win.

The reference's perspective differs from object to object, so each surface
gets its own plane: floor and tops are level, side faces stand along the
depth axis, everything else is a card facing the camera at the depth its
floor contact gives. From the fitted camera every cell lands exactly on its
traced pixels whatever its depth; depth only shows as parallax.
"""
import numpy as np, cam, cells as C

E = cam.EYE


def zf(v, y=0.0):
    """Depth (z) of the floor, or of height y, seen at strip row v."""
    return float(E[2] - (E[1] - y) * cam.F / (v - cam.CY))


def X(u, z):
    return float(E[0] + (u - cam.CX) * (E[2] - z) / cam.F)


def Y(v, z):
    return float(E[1] - (v - cam.CY) * (E[2] - z) / cam.F)


R = []


def card(name, poly, z, mat, **kw):
    R.append(C.front(name, poly, z, mat, anchor=z, **kw))


def top(name, poly, z, mat, **kw):
    """Level top whose front edge (lowest row of the outline) is at depth z."""
    v = max(p[1] for p in poly)
    R.append(C.flat(name, poly, Y(v, z), mat, anchor=z, **kw))


def under(name, poly, z, mat, **kw):
    """Level underside (above the eye) whose front edge is its highest row."""
    v = min(p[1] for p in poly)
    R.append(C.flat(name, poly, Y(v, z), mat, anchor=z, **kw))


def rside(name, poly, z, mat, **kw):
    """Side facing +x (an object left of the eye) whose front edge is the
    outline's leftmost column, at depth z."""
    u = min(p[0] for p in poly)
    R.append(C.side(name, poly, X(u, z), mat, anchor=z, **kw))


def lside(name, poly, z, mat, **kw):
    u = max(p[0] for p in poly)
    R.append(C.side(name, poly, X(u, z), mat, anchor=z, **kw))


def rect(x0, y0, x1, y1):
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]


TOP, BOT, L, RR = -275, 665, -45, 1670   # canvas reach beyond the strip

# ---------------------------------------------------------------- floor
R.append(C.flat('Floor', [(L, 200), (RR, 200), (RR, BOT), (L, BOT)], 0.0, 'Floor', anchor=None))

# ---------------------------------------------------------------- far
card('FarBack', rect(540, 150, 1120, 312), -42.0, 'Stone')
GZ = -32.5
card('GateBeam', [(659, 103), (994, 103), (994, 131.5), (659, 131.5)], GZ, 'Wood')
card('GateBeamLow', [(659, 131.5), (991, 131.5), (991, 152.5), (659, 152.5)], GZ + 0.15, 'Wood')
card('GatePostL', [(707, 152.5), (736, 152.5), (736, 302), (707, 302)], GZ + 0.3, 'Wood')
card('GatePostR', [(929, 152.5), (958, 152.5), (958, 302), (929, 302)], GZ + 0.3, 'Wood')
card('GateBraceL', [(736, 182), (764, 152.5), (781, 152.5), (736, 205)], GZ + 0.4, 'Wood')
card('GateBraceR', [(929, 182), (902, 152.5), (885, 152.5), (929, 205)], GZ + 0.4, 'Wood')
card('GateBraceLo', [(707, 182), (683, 152.5), (668, 152.5), (707, 200)], GZ + 0.4, 'Wood')
card('GateBraceRo', [(958, 182), (980, 152.5), (992, 152.5), (958, 200)], GZ + 0.4, 'Wood')

# ---------------------------------------------------------------- left hall
FAC = zf(348)            # its front posts stand on row ~348
card('LHall', [(L, TOP), (705, TOP), (705, 100), (662, 105), (662, 348), (L, 348)], FAC, 'Wood')
card('LBackWindow', rect(405, 92, 548, 252), FAC - 4, 'Stone')
card('LBackWall', rect(596, 138, 654, 302), FAC - 4, 'Stone')
card('LBackPillar', rect(336, 150, 406, 348), FAC - 2, 'Stone')
card('LShelf', rect(408, 158, 542, 228), FAC - 2, 'Wood')
card('LRack', rect(374, 232, 532, 356), zf(352), 'Wood')
card('LBanner', [(492, 108), (563, 108), (563, 156), (527, 192), (492, 156)], FAC + 1, 'Cloth')
card('LLantern1', rect(308, 38, 374, 172), FAC + 2, 'Metal')
card('LLantern2', rect(218, 104, 260, 206), FAC + 2, 'Metal')
card('GLantern1', rect(650, 140, 682, 218), FAC - 1, 'Metal')
card('LPost', rect(294, -275, 339, 366), FAC + 0.5, 'Wood')

# forge, its hearth and the crate in front
card('Forge', [(L, 100), (205, 100), (205, 305), (L, 305)], FAC + 3, 'Stone')
card('ForgeMouth', [(14, 240), (25, 205), (55, 185), (100, 182), (135, 198), (152, 230), (152, 292), (14, 292)], FAC + 1.5, 'Stone')
card('ForgeBase', rect(138, 296, 210, 352), zf(352) + 4, 'Stone')
CL = zf(406)
card('CrateLFront', rect(L, 314, 126, 408), CL, 'Crate')
top('CrateLTop', [(L, 297), (150, 297), (140, 314), (L, 314)], CL, 'Crate')
rside('CrateLSide', [(125, 314), (143, 300), (143, 412), (125, 412)], CL, 'Crate')

# the block under the anvil and the anvil
SB = zf(465)
card('StumpFront', rect(143, 357, 251, 467), SB, 'Wood')
top('StumpTop', [(143, 357), (238, 341), (352, 342), (251, 358)], SB, 'Wood')
rside('StumpSide', [(250, 358), (352, 342), (352, 412), (250, 468)], SB, 'Wood')
card('Anvil', [(146, 275), (339, 275), (339, 294), (302, 314), (268, 317), (262, 337), (319, 338), (319, 356),
               (176, 356), (178, 338), (199, 336), (196, 317), (186, 301), (146, 292)], SB - 0.9, 'Metal')
card('LBlocks', rect(336, 296, 442, 422), zf(422), 'Stone')

# ---------------------------------------------------------------- centre
card('CStackL', rect(538, 252, 668, 350), zf(348), 'Stone')
card('CrateC1', rect(667, 266, 752, 349), zf(348), 'Crate')
card('CBlock', rect(748, 250, 778, 332), zf(332) - 1, 'Stone')
card('CFarWall', rect(850, 252, 945, 336), zf(334), 'Stone')
card('CrateC2', [(924, 260), (1006, 260), (1006, 292), (1024, 292), (1024, 349), (936, 349), (936, 292), (924, 292)], zf(348), 'Crate')
card('GLantern2', rect(976, 142, 1010, 218), FAC - 1, 'Metal')

# ---------------------------------------------------------------- right hall
# (its top beam runs out past the posts into the sky, to x 945)
card('RHall', [(985, TOP), (RR, TOP), (RR, 352), (1000, 352), (1000, 140), (985, 140), (985, 84), (944, 84), (944, 0), (985, 0)], FAC, 'Wood')
card('RBackWall', rect(1526, 178, RR, 272), FAC - 6, 'Stone')
card('RBackStacks', rect(1290, 150, 1530, 300), FAC - 4, 'Stone')
card('CStackR', rect(1000, 245, 1112, 352), zf(350), 'Stone')
card('RStackMid', rect(1075, 255, 1150, 365), zf(362), 'Stone')
card('RPost', rect(1462, TOP, 1532, 236), FAC + 4, 'Wood')
card('RLantern', rect(1410, 95, 1484, 172), FAC + 5, 'Metal')
CR = zf(387)
card('CratesR', rect(1138, 294, 1292, 390), CR, 'Crate')
top('CratesRTop', [(1130, 284), (1292, 284), (1292, 295), (1138, 295)], CR, 'Crate')
card('Barrel', rect(1296, 296, 1434, 414), zf(412) - 1.0, 'Wood')
card('RStackNear', rect(1420, 356, 1540, 434), zf(432), 'Stone')
card('RLowWall', rect(1535, 360, RR, 480), zf(478), 'Wood')

# ======================================================================
# Invented parts: what a 16:9 screen shows above and below the strip, and
# what stands behind the hammer. They follow the reference's materials and
# build: upper storeys with timber framing under the eaves, flagstones
# toward the camera, the back wall and deck behind the hammer. Each is
# outlined like the traced parts.

SYN = []          # outline polylines, strip pixels
WOOD = (0.86, 0.52, 0.33)
WOOD_D = (0.66, 0.40, 0.30)
PLASTER = (0.66, 0.50, 0.56)
BRICK = (0.53, 0.37, 0.46)
STONE_HI = (0.50, 0.38, 0.56)
WINDOW = (0.24, 0.18, 0.26)
FLOOR = (0.78, 0.55, 0.57)


def inv(name, poly, z, mat, color, outline=True):
    R.append(C.front(name, poly, z, mat, anchor=z, invented=True, color=color))
    if outline:
        SYN.append(list(poly) + [poly[0]])


def courses(x0, y0, x1, y1, step, joint, offset=0):
    """Brick courses: level joints every `step` rows, upright joints every
    `joint` columns, staggered by half a brick per course."""
    y = y1 - step
    k = 0
    while y > y0:
        SYN.append([(x0, y), (x1, y)])
        y -= step
    y = y1
    while y > y0:
        ya = max(y - step, y0)
        sh = (joint / 2) * (k % 2) + offset
        x = x0 + sh
        while x < x1:
            if x > x0 + 2:
                SYN.append([(x, ya), (x, y)])
            x += joint
        y -= step
        k += 1


def upper_storey(x0, x1, posts, z, windows):
    """Timber-framed upper storey above the strip, from x0 to x1."""
    inv(f'UpWall{x0}', rect(x0, TOP, x1, 0), z - 1.0, 'Stone', PLASTER, outline=False)
    for i, (a, b) in enumerate(windows):
        inv(f'UpWin{x0}_{i}', rect(a, -150, b, -62), z - 0.6, 'Wood', WINDOW)
        inv(f'UpSill{x0}_{i}', rect(a - 8, -62, b + 8, -52), z - 0.4, 'Wood', WOOD_D)
        SYN.append([((a + b) / 2, -150), ((a + b) / 2, -62)])
    inv(f'UpSillBeam{x0}', rect(x0, -32, x1, -6), z, 'Wood', WOOD_D)
    inv(f'UpHeadBeam{x0}', rect(x0, -186, x1, -164), z, 'Wood', WOOD_D)
    for a, b in posts:
        inv(f'UpPost{x0}_{a}', rect(a, -164, b, -32), z + 0.1, 'Wood', WOOD)
    # the eaves: a deep fascia with rafter ends under it
    inv(f'Eave{x0}', rect(x0, TOP, x1, -224), z + 2.0, 'Wood', WOOD_D)
    x = x0 + 20
    while x + 22 < x1:
        inv(f'Rafter{x0}_{int(x)}', rect(x, -224, x + 22, -200), z + 1.8, 'Wood', WOOD)
        x += 68


upper_storey(L, 706, [(L, 20), (180, 214), (294, 339), (536, 567), (676, 706)], FAC, [(40, 160), (370, 500)])
upper_storey(984, RR, [(984, 1014), (1180, 1214), (1462, 1532), (RR - 30, RR)], FAC, [(1040, 1160), (1250, 1420), (1550, 1640)])
# the chimney over the forge carries on up through the eaves
inv('Chimney', rect(L, TOP, 52, -6), FAC + 3.2, 'Stone', STONE_HI, outline=False)
inv('ChimneySide', rect(52, -200, 124, -6), FAC + 3.0, 'Stone', BRICK, outline=False)
SYN.append([(52, TOP), (52, -6)])
SYN.append([(124, -200), (124, -6)])
SYN.append([(52, -200), (124, -200)])
courses(L, TOP, 52, 0, 38, 60)
courses(52, -200, 124, 0, 38, 72, 20)
# posts that run out of the top of the strip carry on to the sill beam
for a, b in [(294, 339), (536, 567), (1462, 1532)]:
    SYN.append([(a, -6), (a, 2)])
    SYN.append([(b, -6), (b, 2)])

# behind the hammer: the right hall's back wall, its deck and a post
inv('HWall', rect(1036, -6, RR, 300), FAC - 6, 'Stone', BRICK, outline=False)
courses(1036, -6, RR, 300, 26, 64)
inv('HDeck', rect(1036, 96, RR, 128), FAC, 'Wood', WOOD_D)
inv('HDeckUnder', rect(1036, 128, RR, 140), FAC - 0.5, 'Wood', WOOD)
inv('HPost', rect(1184, 140, 1222, 300), FAC, 'Wood', WOOD)
inv('HBrace', [(1222, 180), (1270, 140), (1290, 140), (1222, 200)], FAC + 0.1, 'Wood', WOOD)
for i, (a, b, top_) in enumerate([(1060, 1130, 248), (1130, 1184, 262), (1222, 1300, 240), (1300, 1380, 258)]):
    inv(f'HStack{i}', rect(a, top_, b, 300), zf(300) + 2, 'Stone', STONE_HI)
    SYN.append([(a, (top_ + 300) / 2), (b, (top_ + 300) / 2)])
inv('HBoards', rect(1440, 300, RR, 474), zf(476), 'Wood', WOOD)
x = 1470
while x < RR:
    SYN.append([(x, 300), (x, 474)])
    x += 36

# flagstones toward the camera, below the strip: level joints every 1.7
# studs of depth; the reference's own joints run on past its edge
z = zf(480) + 1.7
while True:
    v = cam.CY + (E[1]) * cam.F / (E[2] - z)
    if v > BOT:
        break
    SYN.append([(L, v), (RR, v)])
    z += 1.7
