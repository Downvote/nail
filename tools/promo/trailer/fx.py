#!/usr/bin/env python3
"""The bench's impact effects for the trailer, drawn into a linear frame.

Each effect is the game's (Client.Controllers.StationRenderer), from the
moment play.py says it fires:

  impact   playImpact: the sparks (makeEmitters' Sparks: 18 + 26 x power,
           VelocityParallel streaks), the flash light (#FFD9A0, range 9,
           5 + 9 x power for FLASH_TIME), the dust puff at the nail
           (5 x (1 + 1.5 power)), the spurt's grit and dust jets (SPURT_LEAN,
           SPURT_TOWARD_CAMERA) and splinters, the impact star (STAR_RAYS
           blades in STAR_TAPER, RAY_COLOR / RAY_FADE, the GLOW_FADE glow;
           STAR_POP, STAR_HOLD, STAR_FADE; Brightness 1.6), the Perfect
           twinkles (SPARKLE_SPOTS, Ambience.drawTwinkle's ARM_COLOR /
           ARM_FADE) and the shock ring on the block's top (RING_FADE,
           Quad Out over 0.2 + 0.12 power, Brightness 2.4 hot / 1.4)
  split    splitBlock: 24 sparks (metal) or 14 chips at the crack, puff 26
  land     touchDown: landingDust round the block's foot

Billboards and particles are depth-tested against the frame's depth (the
game draws none of them always-on-top). Lit particles take the scene's
light (dust, chips); emissive ones add (sparks) or blend at their
Brightness (star, twinkles, ring), so the bloom catches them.
"""
from __future__ import annotations

import math

import cv2
import numpy as np

import stage as L

GRAV = 196.2


def lin(hexs):
    return L.lin(L.hexc(hexs))


def seq(keys, t):
    """A NumberSequence / ColorSequence at t (keys: [(time, value)])."""
    ts = [k[0] for k in keys]
    vs = np.array([k[1] for k in keys], dtype=np.float64)
    if vs.ndim == 1:
        return np.interp(t, ts, vs)
    return np.stack([np.interp(t, ts, vs[:, i]) for i in range(vs.shape[1])], axis=-1)


RAY_FADE = [(0, 0), (0.5, 0.2), (1, 1)]
RAY_COLOR = [(0, lin("#FFFDF2")), (0.35, lin("#FFE47C")), (1, lin("#FF9A2A"))]
GLOW_FADE = [(0, 0.05), (0.45, 0.45), (1, 1)]
ARM_FADE = [(0, 1), (0.4, 0.35), (0.5, 0), (0.6, 0.35), (1, 1)]
ARM_COLOR = [(0, lin("#FFC24A")), (0.5, lin("#FFF8DC")), (1, lin("#FFC24A"))]
SPARKLE_GLOW = [(0, 0.45), (0.5, 0.8), (1, 1)]
RING_FADE = [(0, 1), (0.4, 0.98), (0.62, 0.86), (0.76, 0.5), (0.85, 0.16), (0.9, 0.08), (0.94, 0.3),
             (0.97, 0.7), (1, 1)]
SPARK_COLORS = [(0, lin("#FFF1C9")), (1, lin("#FF7A1F"))]
STAR_RAYS, STAR_BEHIND, STAR_PERFECT, STAR_GROW = 16, 0.6, 4.6, 0.45
STAR_STUDS = {"Good": 3.4, "Perfect": STAR_PERFECT}  # across, at power 0
QUALITY_DEPTH = {"Perfect": 1.0, "Good": 0.6, "Off": 0.25}
STAR_POP, STAR_FROM, STAR_HOLD, STAR_FADE = 0.035, 0.45, 0.03, 0.1
STAR_TAPER = ((0.4, 0.13), (0.7, 0.075), (1, 0.034))
SPARKLE_SPOTS = (((1.15, 0.6, 0.5), 0.8, 0), ((-0.55, -0.3, 0.5), 0.45, 0.015), ((0.6, 0.15, 0.55), 0.25, 0.025),
                 ((1.75, 0, 0.45), 0.35, 0.035), ((2, 0.9, 0.45), 0.3, 0.045))
SPARKLE_LIFE = 0.2
FLASH_TIME = 0.09
SPURT_LEAN, SPURT_TOWARD = math.radians(58), math.radians(14)
CHIP_LIFE = 1.4
LIGHT = 1.25  # what a lit particle's colour is multiplied by on the sunny bench


def smooth(x):
    x = np.clip(x, 0, 1)
    return x * x * (3 - 2 * x)


class Cam:
    """The bench camera (stage.py) at a frame size, as play.py poses it."""

    def __init__(self, w: int, h: int):
        self.w, self.h = w, h
        self.s = 0.5 * h / math.tan(math.radians(L.FOV) / 2)

    def proj(self, p):
        f, r, u = L.basis(L.EYE, L.LOOK)
        d = np.asarray(p, dtype=np.float64) - L.EYE
        cz = d @ f
        return self.w / 2 + self.s * (d @ r) / cz, self.h / 2 - self.s * (d @ u) / cz, cz


# ----------------------------------------------------------------- drawing
def _box(cam, cx, cy, r):
    x0, x1 = int(max(0, math.floor(cx - r))), int(min(cam.w, math.ceil(cx + r) + 1))
    y0, y1 = int(max(0, math.floor(cy - r))), int(min(cam.h, math.ceil(cy + r) + 1))
    return x0, x1, y0, y1


def blend(img, dz, x0, y0, z, col, a, additive=False):
    """Composite a premultiplied patch (col, alpha a) at (x0, y0), where the
    scene is further than z."""
    h, w = a.shape
    if h == 0 or w == 0:
        return
    vis = (dz[y0:y0 + h, x0:x0 + w] > z).astype(np.float32)
    a = a * vis
    tgt = img[y0:y0 + h, x0:x0 + w]
    if additive:
        tgt += col * a[..., None]
    else:
        tgt *= (1 - a[..., None])
        tgt += col * a[..., None]


def capsule(u, v, length, width):
    """Coverage of a rounded bar from (0,0) along +u, `length` long and
    `width` across, its ends round (UICorner 0.5), antialiased; and where
    along it (0..1) each pixel sits."""
    r = width / 2
    uc = np.clip(u, r, max(r, length - r))
    d = np.hypot(u - uc, v)
    cov = np.clip(r - d + 0.5, 0, 1)
    return cov, np.clip(u / max(length, 1e-6), 0, 1)


def soft_disc(cam, img, dz, cx, cy, z, rad, col, alpha, additive=False, stretch=None):
    """A soft round sprite (the smoke / sparkle textures' look); `stretch`
    (dx, dy, k) draws it k times longer along a screen direction."""
    if rad < 0.35 or alpha <= 0.002:
        return
    k = 1.0 if stretch is None else stretch[2]
    x0, x1, y0, y1 = _box(cam, cx, cy, rad * k * 1.3 + 1)
    if x1 <= x0 or y1 <= y0:
        return
    yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
    dx, dy = xx - cx, yy - cy
    if stretch is not None:
        ux, uy = stretch[0], stretch[1]
        along = dx * ux + dy * uy
        across = -dx * uy + dy * ux
        r2 = (along / k) ** 2 + across ** 2
    else:
        r2 = dx * dx + dy * dy
    a = np.exp(-r2 / (2 * (rad / 2.0) ** 2)).astype(np.float32) * alpha
    blend(img, dz, x0, y0, z, np.asarray(col, np.float32), a, additive)


# ----------------------------------------------------------------- particles
class Particles:
    """A burst of particles with ParticleEmitter physics: Speed, Spread
    about a direction, Acceleration, Drag (half-speed per 1/Drag s)."""

    def __init__(self, rng, n, origin, direction, spread, speed, life, accel, drag, size, transp, color,
                 additive=False, lit=True, squash=0.0, spread2=None, origin_jitter=None):
        self.n = n
        d = np.asarray(direction, np.float64)
        d /= np.linalg.norm(d)
        a = np.radians(spread)
        b = np.radians(spread if spread2 is None else spread2)
        helper = np.array([0.0, 0.0, 1.0]) if abs(d[2]) < 0.9 else np.array([1.0, 0, 0])
        e1 = np.cross(d, helper)
        e1 /= np.linalg.norm(e1)
        e2 = np.cross(d, e1)
        ta = (rng.random(n) * 2 - 1) * a
        tb = (rng.random(n) * 2 - 1) * b
        dirs = d[None] * (np.cos(ta) * np.cos(tb))[:, None] + e1[None] * np.sin(ta)[:, None] \
            + e2[None] * (np.cos(ta) * np.sin(tb))[:, None]
        self.v0 = dirs * (speed[0] + rng.random(n) * (speed[1] - speed[0]))[:, None]
        self.p0 = np.tile(np.asarray(origin, np.float64), (n, 1))
        if origin_jitter is not None:
            self.p0 = self.p0 + (rng.random((n, 3)) * 2 - 1) * np.asarray(origin_jitter)
        self.life = life[0] + rng.random(n) * (life[1] - life[0])
        self.acc = np.asarray(accel, np.float64)
        self.k = drag * math.log(2)
        self.size, self.transp, self.color = size, transp, color
        self.additive, self.lit, self.squash = additive, lit, squash
        self.shade = 0.85 + rng.random(n) * 0.3

    def state(self, age):
        k = self.k
        if k > 0:
            e = math.exp(-k * age)
            p = self.p0 + self.v0 * (1 - e) / k + self.acc * (age / k - (1 - e) / (k * k))
            v = self.v0 * e + self.acc * (1 - e) / k
        else:
            p = self.p0 + self.v0 * age + 0.5 * self.acc * age * age
            v = self.v0 + self.acc * age
        return p, v

    def draw(self, cam, img, dz, age):
        if age < 0:
            return
        p, v = self.state(age)
        f = age / self.life
        sx, sy, cz = cam.proj(p)
        sx2, sy2, _ = cam.proj(p + v * 0.01)
        for i in np.argsort(-cz):
            if f[i] >= 1 or cz[i] < 0.3:
                continue
            size = float(seq(self.size, f[i]))
            alpha = 1 - float(seq(self.transp, f[i]))
            col = seq(self.color, f[i]) if isinstance(self.color, list) else np.asarray(self.color)
            col = col * (LIGHT * self.shade[i] if self.lit else 1.0)
            rad = size / 2 * cam.s / cz[i]
            stretch = None
            if self.squash:
                ddx, ddy = sx2[i] - sx[i], sy2[i] - sy[i]
                nn = math.hypot(ddx, ddy)
                if nn > 1e-3:
                    stretch = (ddx / nn, ddy / nn, 1 + self.squash)
            soft_disc(cam, img, dz, sx[i], sy[i], cz[i], rad, col, alpha, self.additive, stretch)


class Chips:
    """Loose chips and splinters (launchChip): small tumbling bits of the
    block, thrown and falling under gravity onto the bench, gone at
    CHIP_LIFE."""

    def __init__(self, rng, n, origin, speed, color, up=(0.35, 0.85), floor=2.0, spread_z=0.6):
        side = np.where(rng.random(n) < 0.5, -1.0, 1.0)
        out = np.stack([side * (0.8 + rng.random(n) * 0.4), up[0] + rng.random(n) * (up[1] - up[0]),
                        (rng.random(n) - 0.2) * spread_z], 1)
        out /= np.linalg.norm(out, axis=1, keepdims=True)
        self.v = out * (speed * (0.7 + rng.random(n) * 0.6))[:, None]
        self.p = np.asarray(origin, np.float64) + np.stack([side * 0.4, np.full(n, 0.15), np.zeros(n)], 1)
        self.size = 0.08 + rng.random(n) * 0.12
        self.spin = (rng.random(n) - 0.5) * 30
        self.col = np.asarray(color) * (0.75 + rng.random((n, 1)) * 0.4)
        self.floor = floor

    def draw(self, cam, img, dz, age):
        if age < 0 or age > CHIP_LIFE:
            return
        p = self.p + self.v * age + np.array([0, -GRAV * age * age / 2, 0])
        # come to rest where they reach the bench top
        t_hit = (self.v[:, 1] + np.sqrt(np.maximum(self.v[:, 1] ** 2 + 2 * GRAV * (self.p[:, 1] - self.floor), 0))) / GRAV
        rest = age > t_hit
        p_rest = self.p + self.v * t_hit[:, None] * np.array([1, 0, 1]) * 0.6
        p_rest[:, 1] = self.floor + self.size / 2
        p = np.where(rest[:, None], p_rest, p)
        fade = 1 - smooth((age - (CHIP_LIFE - 0.3)) / 0.3)
        sx, sy, cz = cam.proj(p)
        for i in range(len(p)):
            r = self.size[i] / 2 * cam.s / cz[i]
            if r < 0.4:
                continue
            ang = self.spin[i] * min(age, t_hit[i])
            x0, x1, y0, y1 = _box(cam, sx[i], sy[i], r * 1.5 + 1)
            if x1 <= x0 or y1 <= y0:
                continue
            yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
            dx, dy = xx - sx[i], yy - sy[i]
            c, s = math.cos(ang), math.sin(ang)
            u, v = dx * c + dy * s, -dx * s + dy * c
            cov = np.clip(r - np.maximum(np.abs(u), np.abs(v) * 1.4) + 0.5, 0, 1).astype(np.float32) * fade
            blend(img, dz, x0, y0, cz[i] - 0.05, (self.col[i] * LIGHT).astype(np.float32), cov)


# ----------------------------------------------------------------- billboards
def draw_star(cam, img, dz, centre, across, age, rot, seed):
    """The impact star (buildStar / popStar / updateStar)."""
    if age < 0 or age >= STAR_POP + STAR_HOLD + STAR_FADE:
        return
    openv = min(max(age / STAR_POP, 0), 1)
    size = across * (STAR_FROM + (1 - STAR_FROM) * (1 - (1 - openv) ** 2))
    fade = min(max((age - STAR_POP - STAR_HOLD) / STAR_FADE, 0), 1) ** 2
    cx, cy, cz = cam.proj(centre)
    S = size * cam.s / cz  # the gui's side in pixels
    x0, x1, y0, y1 = _box(cam, cx, cy, S / 2 + 2)
    if x1 <= x0 or y1 <= y0:
        return
    yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
    dx, dy = xx - cx, yy - cy
    patch = img[y0:y1, x0:x1].copy()
    vis = (dz[y0:y1, x0:x1] > cz).astype(np.float32)
    br = 1.6

    def over(col, a):
        a = a * (1 - fade) * vis
        patch[:] = patch * (1 - a[..., None]) + col * br * a[..., None]

    # the glow: a square 0.62 across with a radial fade
    g = 0.62 * S / 2
    rr = np.hypot(dx, dy) / g
    over(lin("#FFE8A0").astype(np.float32), (1 - seq(GLOW_FADE, np.clip(rr, 0, 1))) * (rr <= 1))
    rng = np.random.default_rng(seed)
    for i in range(STAR_RAYS):
        long = i % 2 == 0
        ang = math.radians(360 * i / STAR_RAYS + rng.uniform(-5, 5) + rot)
        length = (0.5 if long else 0.3) * rng.uniform(0.85, 1)
        c, s = math.cos(ang), math.sin(ang)
        u, v = dx * c + dy * s, -dx * s + dy * c
        for frac, width in STAR_TAPER:
            wd = width * (1 if long else 0.82) * S
            ln = length * frac * S
            cov, along = capsule(u, v, ln, wd)
            if not cov.any():
                continue
            col = seq(RAY_COLOR, along).astype(np.float32)
            over(col, cov * (1 - seq(RAY_FADE, along)).astype(np.float32))
    img[y0:y1, x0:x1] = patch


def draw_twinkle(cam, img, dz, centre, across, scale, rot):
    """One Perfect twinkle: Ambience.drawTwinkle's two crosses and a glow."""
    if scale <= 0.01:
        return
    cx, cy, cz = cam.proj(centre)
    S = across * scale * cam.s / cz
    if S < 2:
        return
    x0, x1, y0, y1 = _box(cam, cx, cy, S / 2 + 2)
    if x1 <= x0 or y1 <= y0:
        return
    yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
    dx, dy = xx - cx, yy - cy
    c, s = math.cos(math.radians(rot)), math.sin(math.radians(rot))
    u, v = dx * c + dy * s, -dx * s + dy * c
    patch = img[y0:y1, x0:x1].copy()
    vis = (dz[y0:y1, x0:x1] > cz).astype(np.float32)
    br = 1.6

    def over(col, a):
        a = a * vis
        patch[:] = patch * (1 - a[..., None]) + col * br * a[..., None]

    rr = np.hypot(u, v) / (0.3 * S)
    over(lin("#FFE8A0").astype(np.float32), (1 - seq(SPARKLE_GLOW, np.clip(rr, 0, 1))) * (rr <= 1))
    for length, width in ((1, 0.07), (0.45, 0.17)):
        for upright in (False, True):
            a_, b_ = (v, u) if upright else (u, v)
            ln, wd = length * S, width * S
            cov, along = capsule(a_ + ln / 2, b_, ln, wd)
            col = seq(ARM_COLOR, along).astype(np.float32)
            over(col, cov * (1 - seq(ARM_FADE, along)).astype(np.float32))
    img[y0:y1, x0:x1] = patch


def draw_ring(cam, img, dz, dirs, pos, block_z, block_depth, reach, age, power, color, bright):
    """The shock ring on the block's top (shockRing): a radial-gradient disc
    on a sheet the size of the top, growing Quad Out to `reach` studs as it
    fades."""
    dur = 0.2 + 0.12 * power
    if age < 0 or age >= dur:
        return
    q = age / dur
    e = 1 - (1 - q) ** 2
    diam = 0.6 + (reach - 0.6) * e
    bgt = 0.05 + 0.95 * e
    y = pos[1]
    # the pixels whose ray meets the sheet
    half_x, half_z = (reach + 0.4) / 2, block_depth / 2
    corners = np.array([[pos[0] + sx * half_x, y, block_z + sz * half_z] for sx in (-1, 1) for sz in (-1, 1)])
    px, py, _ = cam.proj(corners)
    x0, x1 = int(max(0, px.min() - 2)), int(min(cam.w, px.max() + 3))
    y0, y1 = int(max(0, py.min() - 2)), int(min(cam.h, py.max() + 3))
    if x1 <= x0 or y1 <= y0:
        return
    d = dirs[y0:y1, x0:x1]
    t = (y - L.EYE[1]) / d[..., 1]
    wx = L.EYE[0] + d[..., 0] * t
    wz = L.EYE[2] + d[..., 2] * t
    inside = (np.abs(wx - pos[0]) <= half_x) & (np.abs(wz - block_z) <= half_z) & (t > 0)
    rr = np.hypot(wx - pos[0], wz - pos[2]) / (diam / 2)
    a = (1 - seq(RING_FADE, np.clip(rr, 0, 1))) * (rr <= 1) * inside * (1 - bgt)
    blend(img, dz, x0, y0, t - 0.02, (np.asarray(color) * bright).astype(np.float32), a.astype(np.float32))


def flash_light(img, dz, dirs, pos, power, age):
    """The impact's PointLight (#FFD9A0, range 9) on what is near the nail."""
    if age < 0 or age >= FLASH_TIME:
        return
    b = (5 + 9 * power) * (1 - age / FLASH_TIME)
    cam_h = img.shape[0]
    ys = slice(int(cam_h * 0.2), int(cam_h * 0.95))
    w = L.EYE + dirs[ys] * dz[ys][..., None]
    d = np.linalg.norm(w - pos, axis=-1)
    f = np.clip(1 - d / 9, 0, 1) ** 2
    img[ys] *= 1 + (0.05 * b * f)[..., None] * lin("#FFD9A0").astype(np.float32)


# ----------------------------------------------------------------- effects
def dust_color(hexs):
    c = L.hexc(hexs)
    return L.lin(c + (L.hexc("#D8CFC2") - c) * 0.45)


class Effects:
    """Every effect of a take, built from play.py's events."""

    def __init__(self, take, head_point, block_size, nail_point):
        from play import MATERIALS

        self.items = []
        rng = np.random.default_rng(11)
        P = np.asarray(nail_point, np.float64)
        bx, by, bz = block_size
        for e in take.events:
            mat = MATERIALS[e["material"]] if e.get("material") in MATERIALS else None
            t0 = e["t"]
            if e["kind"] == "impact":
                # playImpact: what fires depends on the blow (burst, spurt,
                # popStar, popSparkles, shockRing); a snapping blow drives
                # nothing and throws no star
                p, comp = e["power"], e["completed"]
                q, snapped = e.get("quality", "Perfect"), e.get("snapped", False)
                clean = q in ("Perfect", "Good") and not snapped
                head = head_point(e["depth"], 0.0, e.get("bend", 0.0))
                color, impact = mat[3], mat[4]
                shiny = impact in ("metal", "crystal")
                # burst: sparks off the head
                n_sparks = int(18 + 26 * p) if q == "Perfect" else (int(10 + 12 * p) if q == "Good" else 6)
                self.items.append((t0, 0.5, Particles(
                    rng, n_sparks, head, (0, 1, 0), 80, (10, 24), (0.18, 0.45), (0, -60, 0), 2.5,
                    [(0, 0.16), (1, 0)], [(0, 0), (1, 0)], SPARK_COLORS, additive=True, lit=False, squash=1.6)))
                # dust out of the block round the nail (not for an Off)
                if q != "Off":
                    self.items.append((t0, 1.3, Particles(
                        rng, int((5 if q == "Perfect" else 3) * (1 + 1.5 * p)), P, (0, 1, 0), 70, (2.5, 6),
                        (0.6, 1.2), (0, 1.5, 0), 3.5, [(0, 0.4), (1, 1.6)], [(0, 0.45), (1, 1)], dust_color(color))))
                if snapped:
                    self.items.append((t0, FLASH_TIME, ("flash", head, p)))
                    continue
                # the spurt: grit and dust jets to each side, and splinters
                amount = QUALITY_DEPTH[q] * (1 + 1.5 * p) * (1.6 if comp else 1)
                base = L.lin(L.hexc(color))
                bright = base + ((1 - base) * 0.55 if shiny else (L.lin(L.hexc("#F2DFC0")) - base) * 0.35)
                grit_col = [(0, bright), (1, base * 0.6)]
                for side in (-1, 1):
                    d = np.array([side * math.sin(SPURT_LEAN), math.cos(SPURT_LEAN), 0.0])
                    d = d * math.cos(SPURT_TOWARD) + np.array([0, 0, math.sin(SPURT_TOWARD)])
                    self.items.append((t0, 0.55, Particles(
                        rng, int(4 + 9 * amount), P + [side * 0.2, 0.05, 0], d, 24, (7, 15), (0.25, 0.5),
                        (0, -32, 0), 0, [(0, 0.14), (0.5, 0.1), (1, 0)], [(0, 0), (1, 0)], grit_col,
                        additive=False, lit=not shiny)))
                    n_dust = int((1 + 3 * amount) * (0.4 if shiny else 1))
                    if n_dust:
                        self.items.append((t0, 1.1, Particles(
                            rng, n_dust, P + [side * 0.2, 0.05, 0], d, 24, (4, 9), (0.5, 1.0), (0, 1.2, 0), 6,
                            [(0, 0.25), (1, 1.2)], [(0, 0.5), (1, 1)], dust_color(color))))
                n_spl = int(0.5 + 2 * amount)
                if n_spl:
                    self.items.append((t0, CHIP_LIFE, Chips(rng, n_spl, P, 8 + 6 * p, L.lin(L.hexc(color)),
                                                            floor=P[1])))
                # the star (Perfect and Good), the twinkles (Perfect), the ring, the light
                if clean:
                    across = STAR_STUDS[q] * (1 + STAR_GROW * p) * (1.25 if comp else 1)
                    self.items.append((t0, 0.2, ("star", head + [0, 0, -STAR_BEHIND], across,
                                                 float(rng.random() * 360 / STAR_RAYS), int(rng.integers(1 << 30)))))
                if q == "Perfect":
                    scale = 1 + 0.4 * p + (0.2 if comp else 0)
                    spins = [(-1 if rng.random() < 0.5 else 1) * (40 + 50 * rng.random()) for _ in SPARKLE_SPOTS]
                    self.items.append((t0, 0.3, ("twinkles", head, scale, spins)))
                if (clean and p > 0.2) or comp:
                    hot = shiny
                    ring_col = L.lin(L.hexc("#FFE3B0")) if hot else dust_color(color) + (1 - dust_color(color)) * 0.5
                    self.items.append((t0, 0.35, ("ring", np.array([P[0], P[1] + 0.03, P[2]]), 3 + 5 * p, p,
                                                  ring_col, 2.4 if hot else 1.4)))
                self.items.append((t0, FLASH_TIME, ("flash", head, p)))
            elif e["kind"] == "split":
                crack = P - np.array([0, by * 0.3, 0])
                if mat[4] == "metal":
                    self.items.append((t0, 0.5, Particles(
                        rng, 24, crack, (0, 1, 0), 80, (10, 24), (0.18, 0.45), (0, -60, 0), 2.5,
                        [(0, 0.16), (1, 0)], [(0, 0), (1, 0)], SPARK_COLORS, additive=True, lit=False, squash=1.6)))
                else:
                    self.items.append((t0, CHIP_LIFE, Chips(rng, 14, crack, 20, L.lin(L.hexc(mat[3])),
                                                            up=(0.4, 1.0), floor=2.0, spread_z=1.2)))
                self.items.append((t0, 1.3, Particles(
                    rng, 26, crack, (0, 1, 0), 70, (2.5, 6), (0.6, 1.2), (0, 1.5, 0), 3.5,
                    [(0, 0.4), (1, 1.6)], [(0, 0.45), (1, 1)], dust_color(mat[3]), origin_jitter=(0.8, 0.1, 0.4))))
            elif e["kind"] == "land":
                foot = np.array([P[0], 2.0 + 0.06, L.BLOCK_Z])
                col = dust_color(mat[3])
                for k in range(7):
                    x = (k / 6 - 0.5) * (bx - 0.4)
                    for zs, cnt in ((1, 3), (-1, 2)):
                        self.items.append((t0, 1.3, Particles(
                            rng, cnt, foot + [x, 0, zs * bz / 2], (0, 0, zs), 35, (5, 11), (0.6, 1.2),
                            (0, 1.8, 0), 6, [(0, 0.35), (1, 1.4)], [(0, 0.5), (1, 1)], col, spread2=12)))
                for side in (-1, 1):
                    for k in range(2):
                        z = (k - 0.5) * bz * 0.5
                        self.items.append((t0, 1.3, Particles(
                            rng, 3, foot + [side * bx / 2, 0, z], (side, 0, 0), 35, (5, 11), (0.6, 1.2),
                            (0, 1.8, 0), 6, [(0, 0.35), (1, 1.4)], [(0, 0.5), (1, 1)], col, spread2=12)))
        self.block_size = block_size
        self.P = P

    def draw(self, cam, img, dz, dirs, t):
        """Everything live at t, back to front by kind (lit dust, then
        sparks and billboards)."""
        live = [(t0, it) for (t0, dur, it) in self.items if t0 <= t < t0 + dur]
        for t0, it in live:
            if isinstance(it, tuple) and it[0] == "flash":
                flash_light(img, dz, dirs, it[1], it[2], t - t0)
        for t0, it in live:
            if isinstance(it, tuple) and it[0] == "ring":
                _, pos, reach, p, col, br = it
                draw_ring(cam, img, dz, dirs, pos, L.BLOCK_Z, max(0.4, self.block_size[2] - 0.2), reach, t - t0, p,
                          col, br)
        for t0, it in live:
            if isinstance(it, (Particles, Chips)) and not getattr(it, "additive", False):
                it.draw(cam, img, dz, t - t0)
        for t0, it in live:
            if isinstance(it, Particles) and it.additive:
                it.draw(cam, img, dz, t - t0)
        for t0, it in live:
            if isinstance(it, tuple) and it[0] == "star":
                _, c, across, rot, seed = it
                draw_star(cam, img, dz, c, across, t - t0, rot, seed)
            elif isinstance(it, tuple) and it[0] == "twinkles":
                _, head, scale, spins = it
                for (off, size, delay), spin in zip(SPARKLE_SPOTS, spins):
                    tt = (t - t0 - delay) / SPARKLE_LIFE
                    if 0 <= tt < 1:
                        sc = 1 - (1 - tt / 0.25) ** 2 if tt < 0.25 else 1 - float(smooth((tt - 0.25) / 0.75))
                        draw_twinkle(cam, img, dz, head + np.asarray(off), size * scale, sc, spin * tt)


def pixel_dirs(w, h):
    """View rays per pixel, 1 along the view (as scene.py's)."""
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    s = 0.5 * h / math.tan(math.radians(L.FOV) / 2)
    f, r, u = (v.astype(np.float32) for v in L.basis(L.EYE, L.LOOK))
    return ((xx - w / 2 + 0.5) / s)[..., None] * r + (-(yy - h / 2 + 0.5) / s)[..., None] * u + f

