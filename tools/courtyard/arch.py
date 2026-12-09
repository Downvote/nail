"""The courtyard's architecture, after the module sheet: flagstones, stone
walls of chunky blocks, stone piers, timber posts and beams with knee
braces, timber-framed upper walls with windows, tiled gable roofs, gable
ends, loft floors, chimneys, fences and steps.

Walls are built in a frame whose X runs along the wall and whose +Z is the
wall's front; `x0..x1` and `y0..y1` are its extent in that frame.
"""

from __future__ import annotations

import numpy as np

from kit import (Part, Ry, Rx, T, apply, beam, block, lighten, rgb, shade, slab)
from props import PAL, jitter

STONE_TONES = [PAL["stone"], PAL["stone_lt"], PAL["stone_dk"], PAL["stone_pk"]]


# ---------------------------------------------------------------- floor


def flagstones(part: Part, x0: float, x1: float, z0: float, z1: float, rng: np.random.Generator,
               size: tuple[float, float] = (2.3, 3.4), depth: tuple[float, float] = (2.1, 2.8),
               holes: list[tuple[float, float, float, float]] = (), y: float = 0.0,
               tones=None) -> None:
    """Staggered rows of flagstones over dark grout from (x0, z0) to (x1, z1)
    (z0 > z1: from the front back), their tops at y. `holes` are
    (x0, x1, z0, z1) boxes (z0 < z1) left bare."""
    tones = tones or [PAL["flag"], PAL["flag_lt"], PAL["flag_dk"], PAL["flag"]]
    block(part, T((x0 + x1) / 2, y - 0.12, (z0 + z1) / 2), (x1 - x0, 0.06, z0 - z1), PAL["grout"], c=0.0,
          skip=("y-",))
    gap = 0.09
    z = z0
    row = 0
    while z > z1 + 0.3:
        d = min(rng.uniform(*depth), z - z1)
        x = x0 - (rng.uniform(0.8, 1.8) if row % 2 else 0.0)
        while x < x1:
            w = rng.uniform(*size)
            xa, xb = max(x, x0), min(x + w, x1)
            za, zb = z - d, z
            x = x + w
            if xb - xa < 0.5:
                continue
            if any(h[0] < xb and h[1] > xa and h[2] < zb and h[3] > za for h in holes):
                continue
            c = jitter(rng, tones[rng.integers(len(tones))], 0.05)
            top = rng.uniform(-0.015, 0.015)
            block(part, T((xa + xb) / 2, y - 0.12 + top, (za + zb) / 2), (xb - xa - gap, 0.24, zb - za - gap), c,
                  c=0.07, skip=("y-",), edge=lighten(c, 0.22))
        z -= d
        row += 1


# ---------------------------------------------------------------- masonry


def _cells(x0, x1, y0, y1, openings):
    """The wall's rectangle less its openings, as rectangles."""
    xs = sorted({x0, x1, *[min(max(o[0], x0), x1) for o in openings], *[min(max(o[1], x0), x1) for o in openings]})
    ys = sorted({y0, y1, *[min(max(o[2], y0), y1) for o in openings], *[min(max(o[3], y0), y1) for o in openings]})
    out = []
    for j in range(len(ys) - 1):
        run = None
        for i in range(len(xs) - 1):
            cx, cy = (xs[i] + xs[i + 1]) / 2, (ys[j] + ys[j + 1]) / 2
            hole = any(o[0] < cx < o[1] and o[2] < cy < o[3] for o in openings)
            if hole:
                if run:
                    out.append(run)
                    run = None
            elif run:
                run = (run[0], xs[i + 1], run[2], run[3])
            else:
                run = (xs[i], xs[i + 1], ys[j], ys[j + 1])
        if run:
            out.append(run)
    return out


def masonry(part: Part, m: np.ndarray, x0: float, x1: float, y0: float, y1: float, thick: float,
            rng: np.random.Generator, course: float = 0.78, faces: tuple[str, ...] = ("front",),
            openings: list[tuple[float, float, float, float]] = (), ends: tuple[bool, bool] = (False, False),
            cap: bool = False, tones=None, long: tuple[float, float] = (1.05, 1.85)) -> None:
    """A wall of chunky blocks in courses over a mortar core, from x0 to x1
    and y0 to y1 of frame m, `thick` deep (front face at Z = thick / 2).
    `faces` dresses 'front' and/or 'back'; `ends` dresses the ends at x0 and
    x1; `openings` are (x0, x1, y0, y1) holes; `cap` lays coping stones on
    top."""
    tones = tones or STONE_TONES
    core = thick - 0.1
    for a, b, c0, c1 in _cells(x0, x1, y0, y1, openings):
        block(part, m @ T((a + b) / 2, (c0 + c1) / 2, 0), (b - a, c1 - c0, core), PAL["mortar"], c=0.0,
              skip=("y-",) if c0 <= y0 else ())
    gap = 0.07
    proud = 0.06
    deep = 0.26
    n = max(1, int(round((y1 - y0) / course)))
    ch = (y1 - y0) / n
    for face in faces:
        s = 1 if face == "front" else -1
        f = m if s == 1 else m @ Ry(180)
        lo, hi = (x0, x1) if s == 1 else (-x1, -x0)
        ops = [(o[0], o[1], o[2], o[3]) if s == 1 else (-o[1], -o[0], o[2], o[3]) for o in openings]
        for k in range(n):
            ya, yb = y0 + k * ch, y0 + (k + 1) * ch
            # the course's runs between openings
            runs = [(lo, hi)]
            for o in ops:
                if o[2] < yb - 1e-6 and o[3] > ya + 1e-6:
                    nxt = []
                    for r in runs:
                        if o[0] < r[1] and o[1] > r[0]:
                            nxt += [(r[0], o[0]), (o[1], r[1])]
                        else:
                            nxt.append(r)
                    runs = nxt
            for ra, rb in runs:
                if rb - ra < 0.15:
                    continue
                x = ra - (rng.uniform(0.3, 0.8) * course if k % 2 else 0.0)
                while x < rb - 1e-6:
                    w = rng.uniform(*long) * course
                    a, b = max(x, ra), min(x + w, rb)
                    if rb - b < 0.45 * course:
                        b = rb
                    x = b
                    if b - a < 0.2:
                        continue
                    col = jitter(rng, tones[rng.integers(len(tones))], 0.05)
                    block(part, f @ T((a + b) / 2, (ya + yb) / 2, core / 2 - deep / 2 + proud),
                          (b - a - gap, yb - ya - gap, deep), col, c=0.07, skip=("z-",))
    # dressed ends
    for e, on in ((0, ends[0]), (1, ends[1])):
        if not on:
            continue
        xe = x0 if e == 0 else x1
        sgn = -1 if e == 0 else 1
        for k in range(n):
            ya, yb = y0 + k * ch, y0 + (k + 1) * ch
            col = jitter(rng, tones[rng.integers(len(tones))], 0.05)
            block(part, m @ T(xe + sgn * (proud - deep / 2), (ya + yb) / 2, 0),
                  (deep, yb - ya - gap, thick + 2 * proud - gap), col, c=0.07)
    if cap:
        x = x0
        while x < x1 - 1e-6:
            b = min(x + rng.uniform(1.4, 2.2), x1)
            if x1 - b < 0.6:
                b = x1
            col = jitter(rng, PAL["stone_lt"], 0.05)
            block(part, m @ T((x + b) / 2, y1 + 0.17, 0), (b - x - 0.05, 0.34, thick + 0.3), col, c=0.08)
            x = b


def pier(part: Part, x: float, z: float, half: float, top: float, rng: np.random.Generator,
         course: float = 0.8) -> None:
    """A square stone pier of stacked blocks from the ground to `top`,
    `half` its half-width at the foot, each course a little in."""
    n = max(1, int(round(top / course)))
    ch = top / n
    for k in range(n):
        h = half - 0.05 * k
        col = jitter(rng, STONE_TONES[rng.integers(len(STONE_TONES))], 0.05)
        if h * 2 > 1.5 and rng.uniform() < 0.6:
            cut = rng.uniform(-0.3, 0.3) * h
            for a, b in ((-h, cut - 0.03), (cut + 0.03, h)):
                block(part, T(x + (a + b) / 2, ch * (k + 0.5), z), (b - a, ch - 0.06, 2 * h),
                      jitter(rng, STONE_TONES[rng.integers(len(STONE_TONES))], 0.05), c=0.1,
                      skip=("y-",) if k == 0 else ())
        else:
            block(part, T(x, ch * (k + 0.5), z), (2 * h, ch - 0.06, 2 * h), col, c=0.1,
                  skip=("y-",) if k == 0 else ())


# ---------------------------------------------------------------- timber


def post(part: Part, x: float, z: float, y0: float, y1: float, w: float, rng: np.random.Generator,
         d: float | None = None) -> None:
    """An upright timber with chamfered edges and a few grain lines."""
    d = w if d is None else d
    col = jitter(rng, PAL["wood"], 0.05)
    block(part, T(x, (y0 + y1) / 2, z), (w, y1 - y0, d), col, c=0.1)
    for s in (1, -1):
        for _ in range(2):
            gx = rng.uniform(-0.3, 0.3) * w
            ga = rng.uniform(y0 + 0.2, y1 - 1.2)
            gb = min(ga + rng.uniform(0.8, 2.4), y1 - 0.2)
            block(part, T(x + gx, (ga + gb) / 2, z + s * d / 2), (0.05, gb - ga, 0.04),
                  shade(col, 0.8), c=0.0, skip=("y-", "y+"))


def timber(part: Part, p0, p1, w: float, d: float, rng: np.random.Generator, up=(0.0, 1.0, 0.0),
           col=None) -> None:
    beam(part, p0, p1, w, d, jitter(rng, PAL["wood"] if col is None else col, 0.05), c=0.09, up=up)


def knee(part: Part, corner, down, along, length: float, w: float, rng: np.random.Generator) -> None:
    """A diagonal brace in the corner where a post meets the beam above:
    `corner` is that corner (on the post's face, under the beam), `down`
    the post's direction from it, `along` the beam's; both unit."""
    corner, down, along = np.asarray(corner, float), np.asarray(down, float), np.asarray(along, float)
    a = corner + down * length - along * 0.12
    b = corner + along * length + down * -0.12
    side = np.cross(along, down)
    timber(part, a, b, w, w, rng, up=np.cross(side, b - a))


# ---------------------------------------------------------------- walls with timber


def window(part: Part, m: np.ndarray, x: float, y0: float, w: float, h: float, rng: np.random.Generator,
           depth: float = 0.3, shutters: bool = False, box: bool = False) -> None:
    """A window in a wall face (frame m, face at Z = 0): dark glass set in,
    a frame, a cross of glazing bars and a sill; shutters and a flower box
    if asked."""
    glass = PAL["window"]
    block(part, m @ T(x, y0 + h / 2, -depth), (w, h, 0.1), glass, c=0.0, skip=("z-",))
    fr = 0.16
    wood = PAL["wood_dk"]
    for sx in (-1, 1):
        block(part, m @ T(x + sx * (w / 2 + fr / 2 - 0.02), y0 + h / 2, -depth / 2 + 0.06),
              (fr, h + 2 * fr, depth + 0.12), wood, c=0.04)
    block(part, m @ T(x, y0 + h + fr / 2 - 0.02, -depth / 2 + 0.06), (w, fr, depth + 0.12), wood, c=0.04)
    block(part, m @ T(x, y0 - 0.1, -depth / 2 + 0.16), (w + 0.5, 0.2, depth + 0.32), PAL["wood"], c=0.05)
    # a pale streak of reflected sky across the glass
    hi = PAL["window_hi"]
    slab(part, m @ T(x, y0, -depth + 0.06), [(-w * 0.42, h * 0.12), (-w * 0.2, h * 0.12), (w * 0.12, h * 0.88),
                                            (-w * 0.1, h * 0.88)], 0.02, hi, c=0.0)
    block(part, m @ T(x, y0 + h / 2, -depth + 0.07), (0.08, h, 0.06), wood, c=0.0)
    block(part, m @ T(x, y0 + h * 0.55, -depth + 0.07), (w, 0.08, 0.06), wood, c=0.0)
    if shutters:
        for sx in (-1, 1):
            sc = jitter(rng, PAL["blue"] if rng.uniform() < 0.4 else PAL["wood"], 0.06)
            block(part, m @ T(x + sx * (w / 2 + fr + w * 0.27), y0 + h / 2, 0.06), (w * 0.5, h + 0.1, 0.1), sc,
                  c=0.03)
            block(part, m @ T(x + sx * (w / 2 + fr + w * 0.27), y0 + h / 2, 0.13), (w * 0.4, 0.1, 0.04),
                  shade(sc, 0.8), c=0.0)
    if box:
        block(part, m @ T(x, y0 - 0.4, 0.35), (w + 0.3, 0.45, 0.5), PAL["wood"], c=0.04, top=PAL["soil"])
        for k in range(5):
            px = x - w / 2 + 0.1 + k * (w - 0.2) / 4
            block(part, m @ T(px, y0 - 0.05, 0.38) @ Ry(rng.uniform(0, 90)), (0.3, 0.3, 0.3),
                  jitter(rng, PAL["leaf"], 0.1), c=0.06)
            block(part, m @ T(px, y0 + 0.12, 0.38), (0.13, 0.13, 0.13),
                  [PAL["red"], PAL["cream"], PAL["gold"]][k % 3], c=0.03)


def framed_wall(part: Part, m: np.ndarray, x0: float, x1: float, y0: float, y1: float, rng: np.random.Generator,
                bays: int | None = None, windows: tuple[int, ...] = (), infill: str = "plaster",
                back: bool = True, braces: bool = True, shutters: bool = True) -> None:
    """A timber-framed wall: a sill and a head beam, studs between bays,
    a rail, braces in the end bays, infill panels set back a little (plaster
    or stone) and windows in the bays listed. Front at +Z of m, the frame
    standing 0.12 proud of the infill."""
    t = 0.42
    span = x1 - x0
    bays = bays or max(1, int(round(span / 3.4)))
    bw = span / bays
    wood = PAL["wood"]
    inner = 0.3  # infill thickness
    # sill and head
    timber(part, apply(m, [x0, y0 + t / 2, 0]), apply(m, [x1, y0 + t / 2, 0]), inner + 0.24, t, rng)
    timber(part, apply(m, [x0, y1 - t / 2, 0]), apply(m, [x1, y1 - t / 2, 0]), inner + 0.24, t, rng)
    for k in range(bays + 1):
        x = x0 + k * bw
        xc = min(max(x, x0 + t / 2), x1 - t / 2)
        block(part, m @ T(xc, (y0 + y1) / 2, 0), (t, y1 - y0 - 2 * t + 0.02, inner + 0.24),
              jitter(rng, wood, 0.05), c=0.08)
    for k in range(bays):
        a, b = x0 + k * bw + t / 2, x0 + (k + 1) * bw - t / 2
        if k == 0:
            a = x0 + t
        if k == bays - 1:
            b = x1 - t
        ya, yb = y0 + t, y1 - t
        has_window = k in windows
        rail = ya + (yb - ya) * 0.36
        # infill
        tone = jitter(rng, PAL["plaster"] if infill == "plaster" else PAL["stone"], 0.04)
        if has_window:
            ww, wh = min(1.7, (b - a) * 0.6), min(1.9, (yb - rail) * 0.72)
            wy = rail + 0.4
            xm = (a + b) / 2
            ops = [(xm - ww / 2 - 0.16, xm + ww / 2 + 0.16, wy - 0.05, wy + wh + 0.16)]
        else:
            ops = []
        for ca, cb, c0, c1 in _cells(a, b, ya, yb, ops):
            block(part, m @ T((ca + cb) / 2, (c0 + c1) / 2, -0.06), (cb - ca, c1 - c0, inner), tone, c=0.0,
                  skip=() if back else ("z-",))
        timber(part, apply(m, [a, rail, 0.0]), apply(m, [b, rail, 0.0]), inner + 0.2, 0.3, rng)
        if has_window:
            window(part, m @ T(0, 0, 0.06), xm, wy, ww, wh, rng, depth=0.3, shutters=shutters)
        elif braces and (k == 0 or k == bays - 1):
            s = 1 if k == 0 else -1
            p0 = [a if s == 1 else b, ya + 0.1, 0.02]
            p1 = [b - 0.1 if s == 1 else a + 0.1, rail - 0.15, 0.02]
            timber(part, apply(m, p0), apply(m, p1), inner + 0.16, 0.28, rng,
                   up=apply(m, [0, 0, 1]) - m[:3, 3])
            q0 = [a if s == 1 else b, rail + 0.15, 0.02]
            q1 = [(a + b) / 2, yb - 0.05, 0.02]
            timber(part, apply(m, q0), apply(m, q1), inner + 0.16, 0.28, rng,
                   up=apply(m, [0, 0, 1]) - m[:3, 3])


# ---------------------------------------------------------------- roofs


def roof(part: Part, m: np.ndarray, length: float, span: float, pitch: float, rng: np.random.Generator,
         overhang: float = 0.9, gables: tuple[bool, bool] = (True, True), tones=None,
         chimneys: list[tuple[float, float, float, float]] = (), tile: float = 1.0) -> float:
    """A tiled gable roof over a building `length` long (along X of m) and
    `span` deep (Z), its eaves on the walls' tops at m's Y = 0, ridge
    along X. Returns the ridge's height above the eaves. `chimneys` are
    (x0, x1, z) gaps (x0..x1 along the ridge on the slope through z) the
    tiles leave for a stack."""
    tones = tones or [PAL["roof"], PAL["roof_lt"], PAL["roof_dk"], PAL["roof"]]
    a = np.radians(pitch)
    half = span / 2 + overhang
    rise = (span / 2) * np.tan(a)
    L = length + 2 * overhang
    slope = half / np.cos(a)
    deck = 0.22
    tile_w, tile_l, tile_t = 0.92 * tile, 1.05 * tile, 0.16 * tile
    for s in (1, -1):
        # the slope's frame: X along the ridge, Y up the slope's normal,
        # Z down the slope toward its eave
        f = m @ T(0, rise, 0) @ Ry(0 if s == 1 else 180) @ Rx(np.degrees(a))
        # the deck under the tiles, its underside dark
        block(part, f @ T(0, -deck / 2, slope / 2), (L, deck, slope), PAL["wood_dd"], c=0.0,
              top=PAL["wood_dk"])
        # tiles, rows from the eave up, each overlapping the one below
        rows = int(np.ceil((slope - 0.2) / (tile_l * 0.72)))
        for r in range(rows):
            zc = slope - 0.1 - tile_l / 2 - r * tile_l * 0.72
            if zc < tile_l * 0.3:
                zc = tile_l * 0.3
            x = -L / 2 + (tile_w / 2 if r % 2 else 0.0)
            while x < L / 2 - 0.05:
                a0, b0 = max(x, -L / 2), min(x + tile_w, L / 2)
                x += tile_w
                if b0 - a0 < 0.25:
                    continue
                p = apply(np.linalg.inv(m), apply(f, [(a0 + b0) / 2, 0, zc]))
                skip = any(cx0 - 0.35 < p[0] < cx1 + 0.35 and cz0 - 0.5 < p[2] < cz1 + 0.5
                           for cx0, cx1, cz0, cz1 in chimneys)
                if skip:
                    continue
                col = jitter(rng, tones[rng.integers(len(tones))], 0.05)
                tilt = rng.uniform(5, 8)
                block(part, f @ T((a0 + b0) / 2, tile_t / 2 + 0.02, zc) @ Rx(-tilt),
                      (b0 - a0 - 0.06, tile_t, tile_l), col, c=0.05, skip=("y-",),
                      edge=lighten(col, 0.25), top=lighten(col, 0.04))
        # bargeboards up the gable edges and a fascia along the eave
        for e, on in ((-1, gables[0]), (1, gables[1])):
            if on:
                block(part, f @ T(e * (L / 2 + 0.1), 0.05, slope / 2), (0.24, 0.6, slope + 0.25),
                      jitter(rng, PAL["wood_dk"], 0.05), c=0.06)
        block(part, f @ T(0, -0.15, slope + 0.05), (L + 0.4, 0.45, 0.2), PAL["wood_dk"], c=0.05)
    # the ridge: a row of rounded caps
    x = -L / 2
    while x < L / 2 - 0.05:
        b0 = min(x + 0.9, L / 2)
        col = jitter(rng, PAL["roof_dk"], 0.05)
        block(part, m @ T((x + b0) / 2, rise + 0.2, 0) @ Rx(45), (b0 - x - 0.05, 0.42, 0.42), col, c=0.08)
        x = b0
    return rise


def gable(part: Part, m: np.ndarray, span: float, rise: float, rng: np.random.Generator, thick: float = 0.4,
          window_w: float = 1.2) -> None:
    """The triangle under a gable roof's end, in the XY plane of m (span
    along X, its base at Y = 0), facing +Z: plaster between timbers, a
    king post and a small window."""
    hw = span / 2
    tone = jitter(rng, PAL["plaster"], 0.04)
    slab(part, m @ T(0, 0, -0.06), [(-hw, 0), (hw, 0), (0, rise)], thick, tone, c=0.0)
    timber(part, apply(m, [0, 0.1, 0.06]), apply(m, [0, rise - 0.3, 0.06]), thick + 0.1, 0.36, rng,
           up=apply(m, [0, 0, 1]) - m[:3, 3])
    timber(part, apply(m, [-hw + 0.3, 0.2, 0.06]), apply(m, [hw - 0.3, 0.2, 0.06]), thick + 0.1, 0.36, rng)
    for s in (-1, 1):
        timber(part, apply(m, [s * hw * 0.55, 0.3, 0.06]), apply(m, [s * 0.25, rise * 0.62, 0.06]), thick + 0.08,
               0.3, rng, up=apply(m, [0, 0, 1]) - m[:3, 3])
    if rise > 2.6:
        window(part, m @ T(0, 0, 0.12), -window_w * 0.62 - 0.2, rise * 0.22, window_w * 0.7, rise * 0.3, rng,
               depth=0.2)
        window(part, m @ T(0, 0, 0.12), window_w * 0.62 + 0.2, rise * 0.22, window_w * 0.7, rise * 0.3, rng,
               depth=0.2)


def chimney(part: Part, x0: float, x1: float, z0: float, z1: float, y0: float, y1: float,
            rng: np.random.Generator) -> None:
    """A square stack of stone blocks from y0 to y1 over the box x0..x1,
    z0..z1 (z0 < z1), with a corbelled cap and a pot."""
    w, d = x1 - x0, z1 - z0
    m = T((x0 + x1) / 2, 0, (z0 + z1) / 2)
    for face, rot, fw in ((T(0, 0, d / 2), 0, w), (T(0, 0, -d / 2), 180, w), (T(w / 2, 0, 0), 90, d),
                          (T(-w / 2, 0, 0), -90, d)):
        masonry(part, m @ face @ Ry(rot) @ T(0, 0, -0.2), -fw / 2, fw / 2, y0, y1, 0.4, rng, course=0.72,
                faces=("front",))
    block(part, T((x0 + x1) / 2, y1 + 0.2, (z0 + z1) / 2), (w + 0.5, 0.4, d + 0.5), PAL["stone_lt"], c=0.08)
    block(part, T((x0 + x1) / 2, y1 + 0.55, (z0 + z1) / 2), (w * 0.55, 0.5, d * 0.55), PAL["stone_dk"], c=0.06)
    block(part, T((x0 + x1) / 2, y1 + 0.81, (z0 + z1) / 2), (w * 0.4, 0.04, d * 0.4), rgb("#2a2430"), c=0.0)


# ---------------------------------------------------------------- floors, fences, steps


def boards(part: Part, x0: float, x1: float, z0: float, z1: float, y: float, rng: np.random.Generator,
           thick: float = 0.22, along: str = "x") -> None:
    """A floor of boards from (x0, z0) to (x1, z1) (z0 < z1), tops at y."""
    if along == "x":
        z = z0
        while z < z1 - 0.05:
            b = min(z + rng.uniform(0.75, 1.0), z1)
            block(part, T((x0 + x1) / 2, y - thick / 2, (z + b) / 2), (x1 - x0, thick, b - z - 0.05),
                  jitter(rng, PAL["plank"], 0.07), c=0.04)
            z = b
    else:
        x = x0
        while x < x1 - 0.05:
            b = min(x + rng.uniform(0.75, 1.0), x1)
            block(part, T((x + b) / 2, y - thick / 2, (z0 + z1) / 2), (b - x - 0.05, thick, z1 - z0),
                  jitter(rng, PAL["plank"], 0.07), c=0.04)
            x = b


def fence(part: Part, p0, p1, h: float, rng: np.random.Generator, every: float = 2.6) -> None:
    """A wooden railing from p0 to p1 on the ground: posts, two rails and
    pickets."""
    p0, p1 = np.asarray(p0, float), np.asarray(p1, float)
    L = float(np.linalg.norm(p1 - p0))
    n = max(1, int(round(L / every)))
    d = (p1 - p0) / L
    for k in range(n + 1):
        p = p0 + d * (L * k / n)
        block(part, T(p[0], h / 2 + 0.1, p[2]), (0.32, h + 0.2, 0.32), jitter(rng, PAL["wood"]), c=0.06,
              skip=("y-",))
        block(part, T(p[0], h + 0.25, p[2]), (0.4, 0.12, 0.4), PAL["wood_dk"], c=0.03)
    for y in (h * 0.35, h * 0.82):
        timber(part, p0 + [0, y, 0], p1 + [0, y, 0], 0.16, 0.22, rng)


def steps(part: Part, m: np.ndarray, w: float, n: int, rise: float, run: float, rng: np.random.Generator) -> None:
    """Stone steps going up toward -Z of m, the first at m's origin."""
    for k in range(n):
        x = -w / 2
        while x < w / 2 - 0.05:
            b = min(x + rng.uniform(1.2, 2.0), w / 2)
            col = jitter(rng, STONE_TONES[rng.integers(len(STONE_TONES))], 0.05)
            block(part, m @ T((x + b) / 2, rise * (k + 0.5), -run * k - run * (n - k) / 2 + run / 2),
                  (b - x - 0.05, rise, run * (n - k)), col, c=0.07, skip=("y-",))
            x = b
