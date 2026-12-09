"""The smithy courtyard round the bench, built whole from the kit.

The bench camera (level, 2.27 above the plank and 12.1 in front of the
nail, looking down -Z) sees what the reference render shows: a corridor
running away to a timber gate in the low back wall, between an open
smithy on the left and an open hall on the right, their girders and
beams converging on the gate. In the smithy stand a domed stone forge
(a double ring of voussoirs round a glowing vault, its stack rising
through the roof), an anvil on its block, a tool rack, a shelf of jars
under a window, a red banner and lanterns; in the yard, crates and stacks
of blocks before the gate; in the hall, crates, a barrel and lanterns.
Where things stand was read off the render's floor contacts with that
camera.

The render only shows the fronts. Everything else is built as the module
sheet draws such buildings: both halls are long two-storey buildings that
run on past the camera, with timber posts on stone piers, girders with
knee braces, tie beams and joists, a boarded loft, an open upper frame,
a stone outer wall, framed and plastered upper walls with windows, end
walls with gables, and tiled gable roofs. Beyond the gate a path runs
through grass to a low parapet before the painted backdrop; behind the
camera is a low front wall with fences, an entrance between lantern
pillars and planters.

World frame: the station's origin on the ground, Y up, the camera looking
down -Z; the nail point is at (0, 2.42, 0). Nothing is built where the
bench stands.
"""

from __future__ import annotations

import numpy as np

import arch
import kit
import props
import skin
from arch import STONE_TONES, flagstones, framed_wall, gable, knee, masonry, pier, post, roof, timber
from kit import Rx, Ry, Scene, T, block, contact_shade, lighten, polygon, rgb
from props import PAL, jitter

NAIL = np.array([0.0, 2.42, 0.0])

# heights of the halls' timber frames, as the render's beams have them
GIRDER_LO, GIRDER_HI = 7.4, 8.1  # the girders along the halls, on the posts
TIE_HI = 8.7  # tie beams and joists across, on the girders
FLOOR_HI = 8.95  # the lofts' boards
PLATE_HI = 11.8  # the open frames' plates, where the roofs start
PITCH = 34.0

COURT_HALF = 32.0
COURT_BACK = -34.0  # the back wall's inner face
COURT_FRONT = 18.0


def rng_for(seed: int) -> np.random.Generator:
    return np.random.default_rng(seed)


# The glowing parts, each one colour in the game (Neon)
LAMP_GLOW = PAL["glass"]
FIRE_GLOW = rgb("#ffa040")
HEARTH_GLOW = rgb("#f07a2c")
CORE_GLOW = rgb("#ffd25a")


def lamps(scene: Scene):
    return scene.part("Lamps", "Glow", LAMP_GLOW)


# ======================================================================
# The yard's floor


def paving(scene: Scene) -> None:
    p = scene.part("Paving")
    flagstones(p, -COURT_HALF, COURT_HALF, COURT_FRONT, COURT_BACK - 1.0, rng_for(1))
    # beyond the gate: a path out to the parapet
    flagstones(p, -3.2, 5.0, COURT_BACK - 1.0, -43.0, rng_for(2), size=(1.6, 2.6), depth=(1.4, 2.0))
    # and grass out to the painted backdrop (which stands at z -78), just
    # under the path's stones and over its grout
    grass = rgb("#7e9a62")
    rng = rng_for(3)
    z = COURT_BACK - 1.0
    while z > -80.0:
        depth = min(6.0, z + 80.0)
        tone = lighten(grass, float(rng.uniform(-0.04, 0.05)))
        block(p, T(0, -0.08, z - depth / 2), (2 * COURT_HALF, 0.1, depth), tone, c=0.0, skip=("y-",))
        z -= depth


# ======================================================================
# The forge


def forge(scene: Scene, fx: float, z1: float, back: float, rng: np.random.Generator) -> float:
    """The forge: a domed stone oven on a plinth, its mouth framed by two
    rings of arch stones, the vault inside glowing round a tall fire, its
    back against the chimney breast at z = back. (fx, z1) is the mouth's
    middle and the outer ring's front. Returns the dome's top."""
    s = scene.part("Smithy")
    flames = scene.part("Fire", "Glow", FIRE_GLOW)
    vault = scene.part("Hearth", "Glow", HEARTH_GLOW)
    core = scene.part("FireCore", "Glow", CORE_GLOW)
    ledge, spring = 2.55, 3.3
    ri, rm, ro = 1.65, 2.2, 2.95  # the mouth, the inner ring's and the outer ring's radii
    rise = spring - ledge
    x0, x1 = fx - ro - 0.3, fx + ro + 0.3
    # the plinth: a body of stone with a coursed front, the hearth's ledge on top
    block(s, T(fx, (ledge - 0.25) / 2, (z1 - 0.5 + back) / 2), (x1 - x0, ledge - 0.25, z1 - 0.5 - back),
          PAL["stone_dk"], c=0.0, skip=("y-",))
    masonry(s, T(0, 0, z1 - 0.4), x0, x1, 0, ledge - 0.25, 0.9, rng, faces=("front",), course=0.72,
            ends=(True, True))
    block(s, T(fx, ledge - 0.125, (z1 + 0.5 + back) / 2), (x1 - x0 + 0.5, 0.25, z1 + 0.5 - back),
          PAL["stone_lt"], c=0.08)
    # two rings round the mouth, the inner one set back, each on its jambs
    props.voussoir_arch(s, T(fx, ledge, z1 - 0.45), 2 * rm, ro - rm, 0.9, rise, rng, n=11)
    props.voussoir_arch(s, T(fx, ledge, z1 - 0.8), 2 * ri, rm - ri, 0.9, rise, rng, n=9,
                        tones=[PAL["stone_lt"], PAL["stone_pk"], PAL["stone_lt"]])
    for sx in (-1, 1):
        block(s, T(fx + sx * (rm + ro) / 2, ledge + rise / 2, z1 - 0.45), (ro - rm - 0.04, rise - 0.04, 0.9),
              jitter(rng, STONE_TONES[1], 0.05), c=0.08)
        block(s, T(fx + sx * (ri + rm) / 2, ledge + rise / 2, z1 - 0.8), (rm - ri - 0.04, rise - 0.04, 0.9),
              jitter(rng, PAL["stone_lt"], 0.05), c=0.08)
    # the dome's shell behind the rings, back to the breast
    depth = z1 - 1.25 - back
    props.voussoir_arch(s, T(fx, ledge, back + depth / 2), 2 * ri, ro - ri - 0.12, depth, rise, rng, n=10,
                        tones=[PAL["stone_dk"], PAL["stone"], PAL["stone_pk"]])
    for sx in (-1, 1):
        block(s, T(fx + sx * (ri + ro - 0.12) / 2, ledge + rise / 2, back + depth / 2),
              (ro - ri - 0.16, rise, depth), PAL["stone_dk"], c=0.06)
    # inside: the vault glowing, brightest low and at the back, and the back
    # wall white-hot behind the fire
    zf0, zf1 = z1 - 1.25, back + 0.02
    n = 14
    for k in range(n):
        a0, a1 = np.pi * k / n, np.pi * (k + 1) / n
        lo = 0.45 + 0.55 * (1 - 0.55 * np.sin((a0 + a1) / 2))
        r = ri - 0.02
        pts = [(r * np.cos(a0), rise + r * np.sin(a0), zf0), (r * np.cos(a1), rise + r * np.sin(a1), zf0),
               (r * np.cos(a1), rise + r * np.sin(a1), zf1), (r * np.cos(a0), rise + r * np.sin(a0), zf1)]
        cols = [np.full(3, lo * 0.75), np.full(3, lo * 0.75), np.full(3, lo), np.full(3, lo)]
        am = (a0 + a1) / 2
        polygon(vault, T(fx, ledge, 0), pts, cols, outward=(3 * r * np.cos(am), rise + 3 * r * np.sin(am), (zf0 + zf1) / 2))
    for sx in (-1, 1):
        x = sx * (ri - 0.02)
        pts = [(x, 0, zf0), (x, rise, zf0), (x, rise, zf1), (x, 0, zf1)]
        polygon(vault, T(fx, ledge, 0), pts, [np.full(3, 0.8), np.full(3, 0.7), np.full(3, 0.9), np.full(3, 1.0)],
                outward=(sx * 3 * ri, rise / 2, (zf0 + zf1) / 2))
    disc = [(ri * np.cos(a), rise + ri * np.sin(a)) for a in np.linspace(0, np.pi, 13)] + [(-ri, 0), (ri, 0)]
    polygon(core, T(fx, ledge, back + 0.05), [(x, y, 0) for x, y in disc], (1, 1, 1), outward=(0, 1, -1))
    # the fire, tall in the vault, coals before it and a bar of iron heating
    props.fire(flames, T(fx, ledge, (zf0 + zf1) / 2) @ np.diag([1.0, 1.55, 1.0, 1.0]), 2 * ri * 0.85, rng)
    props.coal_heap(s, T(fx, ledge, z1 - 1.05), 2 * ri * 0.85, 0.6, rng, n=10)
    block(s, T(fx - 0.55, ledge + 0.14, z1 - 0.7) @ Ry(18), (1.3, 0.22, 0.3), PAL["iron_dk"], c=0.04)
    props.coal_heap(s, T(fx + 2.2, ledge, z1 + 0.05), 0.9, 0.5, rng, n=6)
    scene.light("forge", (fx, ledge + 1.2, z1 + 0.4), (1.0, 0.55, 0.25), 3.0, 18)
    return ledge + rise + ro


# ======================================================================
# The two halls beside the yard
#
# Both run from behind the camera back to the gate, so their girders,
# plates and eaves all run toward the gate as the render's do.

HALL_NEAR, HALL_FAR = 14.0, -30.5


def long_hall(scene: Scene, name: str, xa: float, xi: float, xo: float, aisle_posts, inner_posts, ties,
              rng: np.random.Generator, stack: tuple[float, float, float, float] | None = None,
              windows: tuple[int, ...] = (1, 4, 7, 10)) -> float:
    """A long open timber hall beside the yard, from HALL_NEAR back to
    HALL_FAR. Posts on stone piers along the aisle (x = xa) and inside
    (x = xi) carry girders the hall's whole length; tie beams across them
    and joists carry a loft over its outer part (xi to xo); an open frame
    stands on the aisle girder up to the plate; a tiled gable roof ridged
    along the hall covers it. The outer wall and both ends are stone below
    and timber-framed above. Posts are (z, pier half-width, pier top, post
    width). `stack` is a chimney's box (x0, x1, z0, z1) the loft and the roof
    leave room for. Returns the roof's rise."""
    s = scene.part(name)
    out = float(np.sign(xo - xa))
    zn, zf = HALL_NEAR, HALL_FAR
    zc, half = (zn + zf) / 2, (zn - zf) / 2
    gy = (GIRDER_LO + GIRDER_HI) / 2
    ty = (GIRDER_HI + TIE_HI) / 2

    def clear(x0: float, x1: float, z0: float, z1: float) -> bool:
        if stack is None:
            return True
        sx0, sx1, sz0, sz1 = stack
        return x1 < sx0 - 0.15 or x0 > sx1 + 0.15 or z1 < sz0 - 0.15 or z0 > sz1 + 0.15

    # the two rows of posts and their girders, braced along the hall
    for x, posts in ((xa, aisle_posts), (xi, inner_posts)):
        for z, ph, top, w in posts:
            pier(s, x, z, ph, top, rng)
            post(s, x, z, top, GIRDER_LO, w, rng)
            for dz in (-1.0, 1.0):
                if zf + 2.0 < z + dz * 2.0 < zn - 2.0:
                    knee(s, (x, GIRDER_LO, z + dz * w / 2), (0, -1, 0), (0, 0, dz), 1.5, 0.45, rng)
        timber(s, (x, gy, zf), (x, gy, zn), 1.0, 0.7, rng)

    # tie beams across, from the outer wall to the aisle girder, and joists
    # between them under the loft
    x_lo, x_hi = sorted((xo, xa - out * 0.3))
    for z in ties:
        pieces = [(x_lo, x_hi)]
        if not clear(x_lo, x_hi, z - 0.35, z + 0.35):
            pieces = [(x_lo, stack[0] - 0.15), (stack[1] + 0.15, x_hi)]
        for a, b in pieces:
            timber(s, (a, ty, z), (b, ty, z), 0.7, 0.6, rng)
    xl = xi - out * 0.6  # the loft's edge, just past the inner girder
    j_lo, j_hi = sorted((xo, xl))
    z = zf + 1.4
    while z < zn - 1.0:
        if min(abs(z - t) for t in ties) > 1.0 and clear(j_lo, j_hi, z - 0.3, z + 0.3):
            timber(s, (j_lo, ty, z), (j_hi, ty, z), 0.5, 0.6, rng)
        z += 2.4
    b_lo, b_hi = sorted((xo - out * 1.0, xl))
    spans = [(zf + 1.0, zn - 1.0, [(b_lo, b_hi)])]
    if stack is not None:
        sx0, sx1, sz0, sz1 = stack
        spans = [(zf + 1.0, sz0 - 0.15, [(b_lo, b_hi)]),
                 (sz0 - 0.15, sz1 + 0.15, [(b_lo, sx0 - 0.15), (sx1 + 0.15, b_hi)]),
                 (sz1 + 0.15, zn - 1.0, [(b_lo, b_hi)])]
    for z0, z1, xs in spans:
        for a, b in xs:
            arch.boards(s, a, b, z0, z1, FLOOR_HI, rng)

    # the open frame on the aisle girder: a sill, posts over the ties, a
    # rail and the plate, braced under it
    timber(s, (xa, ty, zf), (xa, ty, zn), 0.6, 0.6, rng)
    timber(s, (xa, PLATE_HI - 0.2, zf - 0.3), (xa, PLATE_HI - 0.2, zn + 0.3), 0.6, 0.4, rng)
    timber(s, (xa, 9.95, zf), (xa, 9.95, zn), 0.24, 0.24, rng)
    for z in ties:
        post(s, xa, z, TIE_HI, PLATE_HI - 0.4, 0.5, rng)
        for dz in (-1.0, 1.0):
            if zf < z + dz * 1.2 < zn:
                knee(s, (xa, PLATE_HI - 0.4, z + dz * 0.25), (0, -1, 0), (0, 0, dz), 0.9, 0.28, rng)

    # the outer wall: stone to the ties, timber-framed above
    rot = 90 if out < 0 else -90
    masonry(s, T(xo - out * 0.5, 0, zc) @ Ry(rot), -half, half, 0, GIRDER_HI, 1.0, rng, faces=("front",),
            course=1.0, long=(1.5, 2.4))
    framed_wall(s, T(xo - out * 0.3, 0, zc) @ Ry(rot), -half, half, TIE_HI, PLATE_HI, rng, bays=13,
                windows=windows, shutters=False)
    # the ends: the same, the far one's inside dressed too
    xm, span = (xo + xa) / 2, abs(xo - xa)
    for zend, r, faces in ((zn - 0.5, 0, ("front",)), (zf + 0.5, 180, ("front", "back"))):
        masonry(s, T(xm, 0, zend) @ Ry(r), -span / 2, span / 2, 0, GIRDER_HI, 1.0, rng, faces=faces,
                course=1.0, long=(1.5, 2.4))
        framed_wall(s, T(xm, 0, zend + (0.2 if r == 0 else -0.2)) @ Ry(r), -span / 2, span / 2, TIE_HI, PLATE_HI,
                    rng, bays=6, windows=(1, 4), shutters=False)
    # the roof, ridged along the hall, and its gables
    roofm = T(xm, PLATE_HI, zc) @ Ry(90)
    chimneys = []
    if stack is not None:
        sx0, sx1, sz0, sz1 = stack
        chimneys = [(-(sz1 - zc), -(sz0 - zc), sx0 - xm, sx1 - xm)]
    rise = roof(scene.part(name + "Roof"), roofm, zn - zf, span, PITCH, rng, chimneys=chimneys, tile=1.6)
    for zend, r in ((zn - 0.2, 0), (zf + 0.2, 180)):
        gable(s, T(xm, PLATE_HI, zend) @ Ry(r), span, rise, rng)
    return rise


def smithy(scene: Scene) -> None:
    """The render's left: the smithy hall, its forge bay nearest the camera
    and its tool bay behind, closed by a stone wall with a window."""
    rng = rng_for(10)
    s = scene.part("Smithy")
    g = lamps(scene)
    xa, xi, xo = -7.6, -13.8, -30.0
    fx, fz, breast = -17.6, -12.4, -16.6
    stack = (-20.6, -17.2, -16.4, -13.4)
    p1z, p2z, cross = -14.6, -18.8, -24.6
    rise = long_hall(
        scene, "Smithy", xa, xi, xo,
        aisle_posts=[(13.4, 0.8, 1.6, 1.1), (3.5, 0.85, 1.8, 1.15), (p2z, 1.05, 2.4, 1.4), (-29.9, 0.8, 1.6, 1.1)],
        inner_posts=[(13.4, 0.8, 1.6, 1.1), (-4.0, 0.7, 1.2, 1.0), (p1z, 0.7, 2.85, 1.15), (-29.9, 0.8, 1.6, 1.1)],
        ties=[13.4, 3.5, -4.0, p1z, p2z, cross, -29.9], rng=rng, stack=stack)

    dome = forge(scene, fx, fz, breast, rng)
    # the chimney breast behind the forge and the stack up through the roof
    masonry(s, T(0, 0, breast - 0.4), -23.0, xi - 0.6, 0, GIRDER_HI, 0.8, rng, faces=("front",),
            ends=(True, True))
    arch.chimney(s, *stack, dome - 0.6, PLATE_HI + rise + 2.4, rng)
    # the working ledge beside it, behind the anvil
    cx0, cx1 = fx + 3.25, -11.1
    block(s, T((cx0 + cx1) / 2, 1.3, -13.45), (cx1 - cx0, 2.6, 0.9), PAL["stone_dk"], c=0.0, skip=("y-",))
    masonry(s, T(0, 0, -12.75), cx0, cx1, 0, 2.6, 0.6, rng, faces=("front",), course=0.66, ends=(False, True))
    block(s, T((cx0 + cx1) / 2, 2.72, -13.05), (cx1 - cx0 + 0.2, 0.24, 1.7), PAL["stone_lt"], c=0.08)

    # the stone wall closing the tool bay, a window over its shelf, and the
    # store behind it walled off from the yard
    w0, w1, sill, head = -13.5, -11.1, 4.0, 6.5
    wall = T(0, 0, cross)
    masonry(s, wall, xo + 1.0, xa + 0.5, 0, GIRDER_HI, 1.0, rng, faces=("front", "back"),
            openings=[(w0, w1, sill, head)], ends=(False, True))
    arch.window(s, wall @ T(0, 0, 0.5), (w0 + w1) / 2, sill, w1 - w0 - 0.3, head - sill - 0.15, rng, depth=1.0)
    store = (cross - 0.5 + HALL_FAR + 0.9) / 2
    masonry(s, T(xa, 0, store) @ Ry(90), -(cross - 0.5 - HALL_FAR - 0.9) / 2, (cross - 0.5 - HALL_FAR - 0.9) / 2,
            0, GIRDER_LO, 0.9, rng, faces=("front",))

    # before the forge: a crate, the anvil on its block
    yard = scene.part("Props")
    props.crate(yard, T(-16.8, 0, -9.95), 3.6, 2.2, 2.2, rng, side=1)
    props.stave_block(yard, T(-11.8, 0, -9.55) @ Ry(-4), 3.8, 1.5, 2.2, rng)
    props.anvil(yard, T(-11.6, 1.5, -9.6) @ Ry(-4), 1.3)
    props.hammer(yard, T(-10.3, 1.6, -9.0) @ Ry(70) @ Rx(90), 1.2, 0.42, rng)
    props.bucket(yard, T(-14.4, 0, -8.2), rng)
    props.coal_heap(yard, T(-24.5, 0, -13.5), 1.8, 1.4, rng, n=16)

    # the tool bay: the rack, the shelf under the window, a bench, sacks
    props.tool_rack(yard, T(-11.3, 0, -18.5), 4.4, 3.2, rng)
    props.shelf(yard, T((w0 + w1) / 2, sill - 0.15, cross + 1.0), 4.2, rng)
    props.shelf(yard, T(-20.5, 4.4, cross + 1.0), 3.6, rng)
    block(yard, T(-20.5, 1.45, cross + 1.9), (4.2, 0.24, 1.6), PAL["wood"], c=0.05, top=PAL["wood_lt"])
    for sx in (-1, 1):
        block(yard, T(-20.5 + sx * 1.8, 0.67, cross + 1.9), (0.3, 1.34, 1.3), PAL["wood_dk"], c=0.04,
              skip=("y-",))
    props.ingots(yard, T(-21.3, 1.57, cross + 1.9), rng)
    props.ore_pile(yard, T(-25.5, 0, cross + 2.0), rng)
    props.sack(yard, T(-26.4, 0, -16.6), 1.3, rng)
    props.sack(yard, T(-25.4, 0, -15.9), 1.1, rng)
    props.barrel(yard, T(-26.2, 0, -19.6), 2.2, 2.0, rng)
    props.stool(yard, T(-15.0, 0, -21.6), rng)
    # further along, toward the camera: barrels and a crate in store
    props.barrel(yard, T(-18.0, 0, 9.0), 2.2, 2.0, rng)
    props.barrel(yard, T(-20.4, 0, 10.2), 2.0, 1.8, rng)
    props.crate(yard, T(-19.0, 0, 3.0), 2.2, 1.8, 2.0, rng)

    # the banner hung from the tie beam over the rack, lanterns
    by = GIRDER_HI - 0.25
    props.banner(yard, T(-8.95, by, p2z + 0.5), 1.7, 3.1, rng)
    for x in (-0.75, 0.75):
        block(yard, T(-8.95 + x, (by + GIRDER_HI) / 2 + 0.05, p2z + 0.5), (0.1, GIRDER_HI - by + 0.1, 0.1),
              PAL["iron_dk"], c=0.0)
    props.bracket_lantern(scene, yard, g, T(xi + 0.58, 7.15, p1z), 1.0, 1.1, 1.45)
    # one hung on a chain from the inner girder, beside the forge
    hx, hy, hz = -14.2, 5.15, -12.9
    cap_top = hy + 0.95 * 0.56 / 2 + 0.5 * 0.95
    timber(yard, (hx, cap_top, hz), (hx, GIRDER_LO, hz), 0.08, 0.08, rng, col=PAL["iron_dk"])
    props.lantern(scene, yard, g, T(hx, hy, hz), 0.95)


def hall(scene: Scene) -> None:
    """The render's right: an open hall of crates, barrels and stacked
    blocks, a low stone wall across it near the back."""
    rng = rng_for(20)
    s = scene.part("Hall")
    g = lamps(scene)
    xa, xi, xo = 7.4, 16.7, 30.0
    long_hall(
        scene, "Hall", xa, xi, xo,
        aisle_posts=[(13.4, 0.8, 1.6, 1.1), (3.5, 0.85, 1.8, 1.15), (-12.5, 0.9, 2.0, 1.4), (-24.0, 0.9, 2.4, 1.4),
                     (-29.9, 0.8, 1.6, 1.1)],
        inner_posts=[(13.4, 0.8, 1.6, 1.1), (3.5, 0.9, 1.8, 1.2), (-12.5, 1.15, 1.75, 1.3), (-24.0, 0.85, 1.6, 1.2),
                     (-29.9, 0.8, 1.6, 1.1)],
        ties=[13.4, 3.5, -4.5, -12.5, -18.3, -24.0, -29.9], rng=rng, windows=(2, 5, 8, 11))
    # the low wall across, near the back
    masonry(s, T(0, 0, -26.1), xa - 0.9, xo - 1.0, 0, 4.9, 1.0, rng, faces=("front", "back"),
            ends=(True, False), cap=True)

    yard = scene.part("Props")
    props.crate(yard, T(10.65, 0, -15.9), 3.9, 2.1, 2.4, rng, side=-1)
    props.barrel(yard, T(12.55, 0, -10.8), 2.45, 2.7, rng)
    for (x, z, w, d, n, c, seed) in ((9.4, -20.0, 2.6, 1.8, 3, 0.95, 1), (13.0, -21.8, 2.4, 1.6, 3, 0.9, 2),
                                     (19.6, -14.6, 2.4, 1.6, 2, 0.85, 3), (21.5, -21.5, 3.0, 1.8, 3, 0.9, 4),
                                     (13.3, -7.9, 2.4, 1.6, 2, 0.75, 5)):
        block_stack(yard, x, z, w, d, n, c, rng_for(200 + seed))
    props.barrel(yard, T(24.8, 0, -16.0), 2.2, 2.0, rng)
    props.barrel(yard, T(26.4, 0, -18.4), 2.2, 2.0, rng)
    props.sack(yard, T(23.4, 0, -23.8), 1.2, rng)
    props.cart(yard, T(22.0, 0, -9.0) @ Ry(-25), rng)
    # a stack of planks on bearers by a low boarded fence, behind the hammer
    lumber(yard, T(16.0, 0, -5.2), rng)
    props.barrel(yard, T(18.5, 0, 8.0), 2.2, 2.0, rng)
    props.sack(yard, T(19.6, 0, 3.0), 1.2, rng)
    props.bracket_lantern(scene, yard, g, T(xi - 0.65, 7.25, -12.5) @ Ry(180), 0.85, 1.15, 1.45)
    props.bracket_lantern(scene, yard, g, T(xa - 0.7, 7.0, -24.0) @ Ry(180), 0.9, 1.0, 1.2)


def block_stack(part, x: float, z: float, w: float, d: float, courses: int, course: float,
                rng: np.random.Generator) -> None:
    """Chunky stone blocks `courses` high, each course a little in."""
    for k in range(courses):
        ins = k * 0.06
        x0, x1 = x - w / 2 + ins, x + w / 2 - ins
        z0, z1 = z - d / 2 + ins, z + d / 2 - ins
        y0, y1 = k * course, (k + 1) * course
        tone = lambda: jitter(rng, STONE_TONES[rng.integers(len(STONE_TONES))], 0.05)  # noqa: E731
        if x1 - x0 > 1.6 and rng.uniform() < 0.75:
            cut = x0 + (x1 - x0) * rng.uniform(0.38, 0.62)
            block(part, T((x0 + cut) / 2, (y0 + y1) / 2, (z0 + z1) / 2), (cut - x0 - 0.05, course - 0.05, z1 - z0),
                  tone(), c=0.1, skip=("y-",) if k == 0 else ())
            block(part, T((cut + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), (x1 - cut - 0.05, course - 0.05, z1 - z0),
                  tone(), c=0.1, skip=("y-",) if k == 0 else ())
        else:
            block(part, T(x, (y0 + y1) / 2, z), (x1 - x0, course - 0.05, z1 - z0), tone(), c=0.1,
                  skip=("y-",) if k == 0 else ())


def lumber(part, m: np.ndarray, rng: np.random.Generator) -> None:
    """Planks stacked on bearers beside a low boarded fence."""
    for sx in (-1.6, 0.0, 1.6):
        block(part, m @ T(sx, 0.15, 0), (0.4, 0.3, 2.6), PAL["wood_dk"], c=0.04, skip=("y-",))
    for row in range(4):
        n = 5 - (row % 2)
        for k in range(n):
            x = (k - (n - 1) / 2) * 0.5
            block(part, m @ T(0, 0.38 + row * 0.24, x) @ Ry(90 + rng.uniform(-2, 2)),
                  (0.46, 0.2, 4.2 + rng.uniform(-0.3, 0.3)), jitter(rng, PAL["plank"], 0.08), c=0.04,
                  top=PAL["wood_lt"])
    # the fence behind: boards between posts
    for k in range(8):
        x = -2.8 + k * 0.62
        hgt = 2.0 + rng.uniform(-0.1, 0.1)
        block(part, m @ T(x, hgt / 2, -1.9), (0.58, hgt, 0.16), jitter(rng, PAL["wood"], 0.08), c=0.04,
              skip=("y-",))
    for x in (-3.2, 2.0):
        block(part, m @ T(x, 1.15, -2.05), (0.3, 2.3, 0.3), PAL["wood_dk"], c=0.05, skip=("y-",))
    block(part, m @ T(-0.6, 1.6, -2.05), (5.6, 0.2, 0.14), PAL["wood_dk"], c=0.03)


# ======================================================================
# The back wall and its gate


def gate(scene: Scene) -> None:
    rng = rng_for(30)
    s = scene.part("Gate")
    yard = scene.part("Props")
    g = lamps(scene)
    gz = -33.0
    # the low back wall, open between the gate's posts
    wall = T(0, 0, COURT_BACK - 0.45)
    masonry(s, wall, -COURT_HALF, -3.6, 0, 1.2, 0.9, rng, faces=("front", "back"), ends=(False, True), cap=True)
    masonry(s, wall, 5.4, COURT_HALF, 0, 1.2, 0.9, rng, faces=("front", "back"), ends=(True, False), cap=True)
    for px in (-4.0, 5.8):
        block(s, T(px, 0.25, gz), (1.6, 0.5, 1.6), STONE_TONES[2], c=0.12, skip=("y-",))
        post(s, px, gz, 0.5, 6.3, 1.1, rng)
        for side in (-1, 1):
            knee(s, (px + side * 0.55, 6.3, gz), (0, -1, 0), (side, 0, 0), 1.0, 0.45, rng)
    timber(s, (-5.4, 6.75, gz), (7.2, 6.75, gz), 1.0, 0.9, rng)
    outer = (-7.9, 9.5)
    for px in outer:
        pier(s, px, gz, 0.85, 1.6, rng)
        post(s, px, gz, 1.6, 12.0, 1.3, rng)
        block(s, T(px, 12.2, gz), (1.6, 0.4, 1.6), PAL["wood_dk"], c=0.1)
        out = -1 if px < 0 else 1
        face = px + out * 0.65
        timber(s, (face, 10.65, gz), (face + out * 3.5, 10.65, gz), 0.8, 0.7, rng)
        knee(s, (face, 10.3, gz), (0, -1, 0), (out, 0, 0), 1.2, 0.45, rng)
    timber(s, (outer[0] + 0.65, 7.75, gz), (outer[1] - 0.65, 7.75, gz), 1.2, 1.1, rng)
    props.bracket_lantern(scene, s, g, T(outer[0] + 0.65, 6.3, gz), 1.0, 1.0, 1.25)
    props.bracket_lantern(scene, s, g, T(outer[1] - 0.65, 6.3, gz) @ Ry(180), 1.0, 1.0, 1.25)

    # crates before the gate, stacks of blocks behind them
    props.crate(yard, T(-3.3, 0, -19.95), 2.4, 1.7, 2.1, rng, side=1)
    props.crate(yard, T(5.0, 0, -19.2), 2.4, 1.65, 2.2, rng, side=-1)
    for (x, z, w, d, n, c, seed) in ((-5.6, -22.8, 3.2, 1.6, 3, 0.83, 1), (-1.05, -22.6, 0.8, 0.8, 3, 0.8, 2),
                                     (5.0, -22.8, 2.8, 1.6, 3, 0.83, 3), (1.8, -30.4, 1.6, 1.2, 2, 0.7, 4),
                                     (-1.9, -31.0, 1.2, 1.0, 2, 0.7, 5)):
        block_stack(yard, x, z, w, d, n, c, rng_for(300 + seed))

    # beyond: the low parapet across the field, bushes along it
    masonry(s, T(0, 0, -43.6), -COURT_HALF, COURT_HALF, 0, 1.4, 1.2, rng, faces=("front",), cap=True,
            course=0.7)
    for x in (-14.0, -9.0, 9.5, 15.0, 21.0):
        props.bush(yard, T(x, 0, -42.2), 1.8, rng)


# ======================================================================
# Behind the camera: the front wall, its entrance between two pillars


def surroundings(scene: Scene) -> None:
    rng = rng_for(40)
    f = scene.part("Front")
    zf = COURT_FRONT - 1.0
    masonry(f, T(0, 0, zf), -30.0, -3.0, 0, 1.3, 0.9, rng, faces=("front", "back"), ends=(False, True), cap=True)
    masonry(f, T(0, 0, zf), 3.0, 30.0, 0, 1.3, 0.9, rng, faces=("front", "back"), ends=(True, False), cap=True)
    arch.fence(f, (-29.5, 1.6, zf), (-3.6, 1.6, zf), 1.4, rng)
    arch.fence(f, (3.6, 1.6, zf), (29.5, 1.6, zf), 1.4, rng)
    for px in (-3.0, 3.0):
        pier(f, px, zf, 0.9, 4.4, rng)
        block(f, T(px, 4.6, zf), (2.1, 0.4, 2.1), PAL["stone_lt"], c=0.1)
    g = lamps(scene)
    for px in (-3.0, 3.0):
        props.lantern(scene, f, g, T(px, 5.5, zf), 1.0)
    yard = scene.part("Props")
    props.planter(yard, T(-12.0, 0, 15.6), 3.0, rng)
    props.planter(yard, T(12.0, 0, 15.6), 3.0, rng)


# ======================================================================


def courtyard() -> Scene:
    kit.SKIN = skin.dress  # every face wears a cell of the texture atlas
    scene = Scene()
    paving(scene)
    smithy(scene)
    hall(scene)
    gate(scene)
    surroundings(scene)
    return scene


def finish(p: np.ndarray, c: np.ndarray, kind: str) -> tuple[np.ndarray, np.ndarray]:
    """Final corner colours: corners near the ground shaded. A glowing part's
    colour is set in the game, so its corners keep only their brightness
    (grey, the brightest white)."""
    if kind == "Glow":
        lum = c @ np.array([0.3, 0.59, 0.11])
        v = np.clip(0.55 + 0.45 * lum / max(float(lum.max()), 1e-6), 0, 1)
        return p, np.repeat(v[..., None], 3, axis=-1).astype(np.float32)
    return p, contact_shade(p, c).astype(np.float32)


if __name__ == "__main__":
    sc = courtyard()
    for part in sc.parts.values():
        print(f"{part.name}: {len(part)} triangles")
    print("total", sc.triangles())
