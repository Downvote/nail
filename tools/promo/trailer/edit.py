#!/usr/bin/env python3
"""The trailer's edit: every video frame of cut.py's timeline, composed and
piped to ffmpeg (H.264, yuv420p, 30 fps, 1920 x 1080, no sound).

  bench shots  shoot.py's frames with the game's HUD over them. The HUD is
               the client code's own (Hud, Wallet, Menu, RarityBanner), laid
               out by the UI harness and drawn by render.cjs once on black
               and once on white, so each piece comes as colour and alpha.
               The pieces that move are moved here with the client's own
               constants, on the take's clock (so they slow down with it):
                 banner     RarityBanner: DROP (0.5 s Back Out) from OFF, the
                            old one LIFT (0.16 s Quad In) away, and a rarer
                            find's burst (order >= 4: GLOW_IN 0.25 s Quad Out
                            to 1.25 x the bar's width, GLOW_OUT 1.1 s Quad In)
                 combo      UI.pop(refs.combo, 1.18) when the count goes up,
                            with Combo Up's three chevrons (drawn here from
                            Hud.buildChevron / updateComboUp: each a square
                            turned 45 degrees, two lit arms over a hard
                            shadow, popping in bottom first, rising and
                            fading as one); after a snap it reads x1 until
                            the eased fill drops under 0.02, then hides
                 judgement  Hud.updateJudgement's spring (JUDGE_*), the word
                            of that hit: Perfect!, Good! or "Off center n/3"
                            (a layer each)
                 SNAPPED!   showPopup: UI.pop 1.45 on the word, both lines
                            held 0.45 s and faded over UI.Tweens.smooth; no
                            judgement on the snapping blow
                 STRIKE     wobbleStrike: UI.pop 1.1, the rock and the jolt
                            (WOBBLE_*, SHAKE_*), and on a Perfect only the
                            flash (0.6 -> 1 over UI.Tweens.smooth)
               all of them one LATENCY after the strike, when the server's
               answer reaches the client
  menu shot    the Hammer page's Auto Add and Combine, frame by frame from
               the UI harness (MOTION_AT / AHEAD), with the desktop pointer
               that presses the buttons
  captions     a few words in the game's display lettering (Fredoka One:
               FredokaOne-Regular.ttf in <fonts dir>; light fill, dark ink,
               on the combo's dark smudge), sprung in like the judgement
  transitions  a white flash and a zoom settling on the cuts between bench
               shots, a whip pan into and out of the menu

The daily wheel and the end card (the game's icon and name) were cut
(request: "remove the daily wheel part, and for the ending part with the
icon and name"): the video ends on the snapped Halo Nebula nail's block
splitting.

    python3 edit.py <vid dir> <fonts dir> <out.mp4>
    python3 edit.py <vid dir> <fonts dir> --png <dir> <frame> ...

<vid dir> holds frames/ (shoot.py), ui/ (hud_c<N>, hudA/hudB, the judgement
words judge, judge_good, judge_off1, judge_off2, and snap), hud/ (a matte
per material, for its banner) and seq/ (the menu frames).
"""
from __future__ import annotations

import math
import subprocess
import sys
from functools import lru_cache
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import cv2  # noqa: E402
import numpy as np  # noqa: E402
from PIL import Image, ImageDraw, ImageFont  # noqa: E402

import cut as CUT  # noqa: E402
import play as PL  # noqa: E402

W, H = 1920, 1080
FPS = CUT.FPS
LATENCY = PL.LATENCY

# Config.RARITIES: order and colour
RARITY = {
    "Common": (1, "#B6A6AA"), "Uncommon": (2, "#86CC5E"), "Rare": (3, "#5AA8FF"),
    "Epic": (4, "#C77DFF"), "Legendary": (5, "#FFB347"), "Mythic": (6, "#FF4D6D"),
    "Cosmic": (7, "#A66BFF"), "Astral": (8, "#7C8CFF"), "Ethereal": (9, "#7FE8D8"),
    "Celestial": (10, "#8FD8FF"), "Divine": (11, "#FFE27A"), "Exalted": (12, "#FF9466"),
    "Transcendent": (13, "#FFB8F4"), "Eternal": (14, "#F3E9C6"), "Primordial": (15, "#5EE08A"),
    "Infinite": (16, "#FF6FD8"), "Absolute": (17, "#C6FF4F"), "Omnipotent": (18, "#FFFFFF"),
}

# RarityBanner: TOP 30, LAYOUT.height 64, OFF, at 1080 / REF_HEIGHT 880
BAN_S = H / 880
BAN_OFF = -(30 + 64 + 90)
BAN_DROP, BAN_LIFT = 0.5, 0.16
GLOW_IN, GLOW_OUT, GLOW_PEAK = 0.25, 1.1, 0.35
# Hud: the judgement
JUDGE_START, JUDGE_DROP, JUDGE_TURN = 0.35, 0.05, 8
JUDGE_RATE, JUDGE_SETTLE, JUDGE_LIFE, JUDGE_TILT = 3.2, 0.12, 0.75, -5
# Hud: STRIKE's wobble and UI.Tweens
WOBBLE_LIFE, WOBBLE_TURN, WOBBLE_RATE, WOBBLE_SETTLE, WOBBLE_POP = 0.26, 3, 7, 0.14, 1.1
SHAKE_PIXELS, SHAKE_LIFE, SHAKE_SPEED = 5, 0.25, 45
POP_TIME, SMOOTH_TIME, COMBO_POP = 0.28, 0.25, 1.18
FANCY_INK = "#2A1A10"

# Hud: the combo's eased fill (shownFill, exp(-dt * 18)) hides it under 0.02
FILL_EASE, FILL_HIDE = 18.0, 0.02
# Hud: Combo Up (CHEVRON_*, COMBO_UP_*), its stack and the fill of each arm
CHEVRON_COLOURS = ("#FFB13E", "#FFE65C", "#F8D376")  # bottom to top
CHEVRON_CENTRES = (0.9, 0.6, 0.3)  # of the stack's height
CHEVRON_SQUARE, CHEVRON_ARM, CHEVRON_SHADOW = 0.62, 0.3, 0.08
CHEVRON_STAGGER, CHEVRON_POP = 0.07, 0.2
COMBO_UP_LIFE, COMBO_UP_FADE, COMBO_UP_RISE = 0.75, 0.35, 0.18
COMBO_UP_SIZE, COMBO_UP_ASPECT = 0.55, 0.66  # of the combo's height; width / height
FANCY_SHADE = "#1C1009"
# Hud: showPopup on a snap
POPUP_POP, POPUP_HOLD = 1.45, 0.45
GUI_H = 1022  # the Hud ScreenGui's height (CoreUISafeInsets), for Scale offsets

# Where the harness drew the HUD's pieces (1920 x 1080, from its layout
# dump): boxes to cut them out by, and the points they turn and grow about
BOX_BANNER = (145, 0, 1612, 430)
BOX_COMBO = (1580, 100, 1920, 345)
BOX_STRIKE = (735, 905, 1182, 1062)
BOX_JUDGE = (690, 150, 1230, 335)
BOX_POPUP = (540, 290, 1380, 470)
COMBO_FRAME = (1625.0, 124.0, 246.8, 183.6)  # x, y, w, h before its Rotation
COMBO_TILT = -6
COMBO_CENTRE = (COMBO_FRAME[0] + COMBO_FRAME[2] / 2, COMBO_FRAME[1] + COMBO_FRAME[3] / 2)
# UIScale grows a turned frame about its AnchorPoint (1, 0) as laid out
# before the turn
COMBO_ANCHOR = (COMBO_FRAME[0] + COMBO_FRAME[2], COMBO_FRAME[1])
STRIKE_CENTRE = (960, 983)
JUDGE_FRAME = (772.4, 180.6, 375.3, 104.2)  # at rest, before its Rotation
JUDGE_CENTRE = (JUDGE_FRAME[0] + JUDGE_FRAME[2] / 2, JUDGE_FRAME[1] + JUDGE_FRAME[3] / 2)
JUDGE_ANCHOR = (JUDGE_CENTRE[0], JUDGE_FRAME[1])  # AnchorPoint (0.5, 0)
POPUP_CENTRE = (960.0, 364.65)  # the Popup frame's middle, AnchorPoint (0.5, 0.5)
BANNER_MID_Y = 76  # (TOP + height / 2) * scale

# the judgement word of a hit, a layer each: (quality, off-centre hits so far)
JUDGE_LAYERS = {("Perfect", 0): "judge", ("Good", 0): "judge_good",
                ("Off", 1): "judge_off1", ("Off", 2): "judge_off2"}
# the HUD round the moving pieces (the LUCK pill, AUTO's caption) comes from
# the equipped hammer: the old one in takes A and C, the forged one in B and D
HUD_LAYERS = {"A": "hudA", "B": "hudB", "C": "hudA", "D": "hudB"}

# cut i -> i + 1: how the shots meet
CUTS = ["flash", "flash", "flash", "whip", "whip", "flash"]
WHIP = 0.14  # seconds each side of the cut
FLASH_IN, FLASH_ZOOM, FLASH_WHITE = 0.3, 0.08, 0.65

# captions: shot -> (words, seconds in, seconds out, centre)
CAPTIONS = {
    "open": ("Time every strike", 0.15, 2.3, (500, 610)),
    "gold": ("Break rarer slabs", 0.08, 1.2, (520, 600)),
    # under the Combine button: at the top it ran into the hammer's name
    "forge": ("Forge stronger hammers", 0.12, 2.25, (810, 990)),
}

# menu shots: (seconds into the shot, frame name or (prefix, first k, rate))
# forge: ham_old (Granite Hammer equipped), Auto Add pressed (auto_000..),
# then Combine pressed (comb_000..), each clip at 30 fps from its press
FORGE = {"auto": 0.36, "auto_n": 19, "comb": 0.92, "comb_n": 37}
# the pointer: (time, x, y) waypoints and its presses, per menu shot
POINTER = {
    "forge": ([(0.0, 1190, 700), (0.30, 1052, 846), (0.5, 1050, 848), (0.84, 642, 850), (2.4, 636, 854)], (0.36, 0.92)),
}


# ------------------------------------------------------------------ easing
def clamp(x, a=0.0, b=1.0):
    return a if x < a else b if x > b else x


def back_out(x):
    c1 = 1.70158
    x = clamp(x) - 1
    return 1 + (c1 + 1) * x ** 3 + c1 * x ** 2


def quad_out(x):
    x = clamp(x)
    return 1 - (1 - x) ** 2


def quad_in(x):
    return clamp(x) ** 2


def ease_in_out(x):
    x = clamp(x)
    return x * x * (3 - 2 * x)


def noise(x, seed):
    """1D gradient noise about 0 (like math.noise along one axis)."""
    i = math.floor(x)
    f = x - i

    def grad(k):
        return math.sin(k * 127.1 + seed * 311.7) * 43758.5453 % 1 * 2 - 1

    u = f * f * (3 - 2 * f)
    return (grad(i) * f) * (1 - u) + (grad(i + 1) * (f - 1)) * u


def hexc(h):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], np.float32) / 255


# ------------------------------------------------------------------ layers
def read(path: Path) -> np.ndarray:
    return np.asarray(Image.open(path).convert("RGB"), np.float32) / 255


@lru_cache(maxsize=None)
def matte(prefix: str):
    """Colour (premultiplied) and alpha from a render on black and on white."""
    b = read(Path(prefix + "_black.png"))
    w = read(Path(prefix + "_white.png"))
    a = np.clip(1 - np.mean(w - b, axis=2), 0, 1)
    return np.minimum(b, a[..., None]), a


def cut_box(pm, a, box):
    x0, y0, x1, y1 = box
    return pm[y0:y1, x0:x1].copy(), a[y0:y1, x0:x1].copy(), (x0, y0)


def over(img, pm, a):
    img *= (1 - a)[..., None]
    img += pm
    return img


def mat3(m):
    return np.vstack([m, [0, 0, 1]])


def move(dx, dy):
    return np.array([[1, 0, dx], [0, 1, dy], [0, 0, 1]], np.float64)


def grow(s, px, py):
    return move(px, py) @ np.diag([s, s, 1.0]) @ move(-px, -py)


def turn(deg, cx, cy):
    r = math.radians(deg)  # clockwise on screen, as Roblox's Rotation
    c, s = math.cos(r), math.sin(r)
    return move(cx, cy) @ np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]]) @ move(-cx, -cy)


def place(img, piece, M=None, fade=1.0):
    """Draws a cut-out piece (pm, a, (x0, y0)) over img, moved by M (3 x 3,
    screen to screen)."""
    pm, a, (x0, y0) = piece
    if M is None:
        h, w = a.shape
        img[y0:y0 + h, x0:x0 + w] = over(img[y0:y0 + h, x0:x0 + w], pm * fade, a * fade)
        return img
    A = (M @ move(x0, y0))[:2]
    stack = np.dstack([pm, a])
    out = cv2.warpAffine(stack, A, (W, H), flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_CONSTANT, borderValue=0)
    return over(img, out[..., :3] * fade, out[..., 3] * fade)


def radial(img, cx, cy, radius, colour, strength, peak):
    """Forge.softFalloff(peak) on a round frame: the burst and the smudge."""
    if strength <= 0 or radius <= 1:
        return img
    x0, x1 = int(max(0, cx - radius)), int(min(W, cx + radius + 1))
    y0, y1 = int(max(0, cy - radius)), int(min(H, cy + radius + 1))
    if x0 >= x1 or y0 >= y1:
        return img
    yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
    r = np.minimum(np.hypot(xx - cx, yy - cy) / radius, 1)
    a = strength * (1 - peak) * np.exp(-4.5 * r * r) * (1 - r ** 6)
    sub = img[y0:y1, x0:x1]
    img[y0:y1, x0:x1] = sub * (1 - a[..., None]) + colour * a[..., None]
    return img


# ------------------------------------------------------------------ the HUD
class Hud:
    def __init__(self, vid: Path):
        self.vid = vid
        pm, a = matte(str(vid / "ui" / "hud_c12"))
        self.rest_a = a
        self.strike = cut_box(pm, a, BOX_STRIKE)
        self.judges = {k: self.lift(name, BOX_JUDGE) for k, name in JUDGE_LAYERS.items()}
        # SNAPPED! (grows) and its line under it (doesn't), split at the gap
        ppm, pa, (x0, y0) = self.lift("snap", BOX_POPUP)
        rows = pa.sum(axis=1)
        k = 385 - y0 + int(np.argmin(rows[385 - y0:420 - y0]))  # the gap above the line
        top_a, sub_a = pa.copy(), pa.copy()
        top_a[k:], sub_a[:k] = 0, 0
        self.popup = (ppm * (top_a > 0)[..., None], top_a, (x0, y0))
        self.popup_sub = (ppm * (sub_a > 0)[..., None], sub_a, (x0, y0))
        # the flash: STRIKE's own shape, white
        sa = self.strike[1]
        self.flash_a = cv2.GaussianBlur((sa > 0.5).astype(np.float32), (0, 0), 1.0)

    def lift(self, name: str, box):
        """What layer `name` adds to the HUD at rest inside box."""
        jpm, ja = matte(str(self.vid / "ui" / name))
        x0, y0, x1, y1 = box
        da = np.clip(ja[y0:y1, x0:x1] - self.rest_a[y0:y1, x0:x1], 0, 1)
        keep = (da > 0.01).astype(np.float32)
        return (jpm[y0:y1, x0:x1] * keep[..., None], ja[y0:y1, x0:x1] * keep, (x0, y0))

    @lru_cache(maxsize=None)
    def base(self, take: str):
        """The HUD but its banner, combo and STRIKE, from the take's own layer
        (HUD_LAYERS): the LUCK pill and AUTO's "up to 1 in N" are worked
        out by the client code from the equipped hammer."""
        name = HUD_LAYERS.get(take, "hud_c12")
        if not (self.vid / "ui" / f"{name}_black.png").exists():
            name = "hud_c12"
        pm, a = matte(str(self.vid / "ui" / name))
        pm, a = pm.copy(), a.copy()
        for x0, y0, x1, y1 in (BOX_BANNER, BOX_COMBO, BOX_STRIKE):
            pm[y0:y1, x0:x1] = 0
            a[y0:y1, x0:x1] = 0
        return (pm, a, (0, 0))

    @lru_cache(maxsize=None)
    def combo(self, n: int):
        pm, a = matte(str(self.vid / "ui" / f"hud_c{min(max(n, 1), 24)}"))
        return cut_box(pm, a, BOX_COMBO)

    @lru_cache(maxsize=None)
    def banner(self, material: str):
        pm, a = matte(str(self.vid / "hud" / material))
        piece = cut_box(pm, a, BOX_BANNER)
        band = a[20:130, BOX_BANNER[0]:BOX_BANNER[2]]
        xs = np.where(band.max(axis=0) > 0.5)[0]
        width = (xs.max() - xs.min()) if len(xs) else 400
        return piece, float(width)

    @staticmethod
    def chevrons(tt: float, w: float, h: float, ss: int = 4):
        """Combo Up's CanvasGroup (w x h pixels) tt seconds after it popped:
        Hud.buildChevron's squares turned 45 degrees, their top and left
        sides as arms lit along the outside (the UIGradient's keys) over the
        same arms dropped as a hard shadow, each grown by its UIScale's back
        ease, bottom first; clipped to the group as a CanvasGroup is."""
        Wc, Hc = math.ceil(w), math.ceil(h)
        yy, xx = np.mgrid[0:Hc * ss, 0:Wc * ss].astype(np.float32)
        xx, yy = (xx + 0.5) / ss, (yy + 0.5) / ss
        pm = np.zeros((Hc * ss, Wc * ss, 3), np.float32)
        a = np.zeros((Hc * ss, Wc * ss), np.float32)
        c = math.sqrt(0.5)
        drop = CHEVRON_SHADOW / math.sqrt(2)
        shade = hexc(FANCY_SHADE)
        burnt = hexc("#B8561A")
        for i, (hex_, cy) in enumerate(zip(CHEVRON_COLOURS, CHEVRON_CENTRES)):
            p = clamp((tt - i * CHEVRON_STAGGER) / CHEVRON_POP)
            if p <= 0:
                continue
            q = p - 1
            grown = 1 + 2.70158 * q ** 3 + 1.70158 * q ** 2
            side = CHEVRON_SQUARE * w * grown
            if side < 0.05:
                continue
            dx, dy = xx - 0.5 * w, yy - cy * h
            u = (dx * c + dy * c) / side + 0.5  # the square's own axes
            v = (-dx * c + dy * c) / side + 0.5

            def arms(u, v):
                top = (u >= 0) & (u <= 1) & (v >= 0) & (v <= CHEVRON_ARM)
                left = (u >= 0) & (u <= CHEVRON_ARM) & (v >= 0) & (v <= 1)
                return top, left

            st, sl = arms(u - drop, v - drop)
            sh = (st | sl).astype(np.float32)
            pm = pm * (1 - sh[..., None]) + shade * sh[..., None]
            a = a * (1 - sh) + sh
            colour = hexc(hex_)
            light = colour + (1 - colour) * 0.45
            dark = colour + (burnt - colour) * 0.3
            for arm, g in zip(arms(u, v), (v / CHEVRON_ARM, u / CHEVRON_ARM)):
                g = np.clip(g, 0, 1)[..., None]
                fill = np.where(g < 0.45, light + (colour - light) * (g / 0.45),
                                colour + (dark - colour) * ((g - 0.45) / 0.55))
                m = arm.astype(np.float32)
                pm = pm * (1 - m[..., None]) + fill * m[..., None]
                a = a * (1 - m) + m
        inside = ((xx <= w) & (yy <= h)).astype(np.float32)
        a *= inside
        pm *= inside[..., None]
        pm = cv2.resize(pm, (Wc, Hc), interpolation=cv2.INTER_AREA)
        a = cv2.resize(a, (Wc, Hc), interpolation=cv2.INTER_AREA)
        return pm, a

    def combo_up(self, img, tt: float, count: int, M):
        """Hud.updateComboUp: the stack just left of the count's text, rising
        and fading, turned and grown with the combo frame."""
        x0, y0, cw, ch = COMBO_FRAME
        h = COMBO_UP_SIZE * ch
        w = COMBO_UP_ASPECT * h
        text_left = 0.5 - min(0.5, len(f"x{count}") * 0.14)
        rise = 1 - (1 - tt / COMBO_UP_LIFE) ** 2
        right = x0 + (text_left - 0.03) * cw
        bottom = y0 + (0.86 - COMBO_UP_RISE * rise) * ch
        fade = 1 - clamp((tt - (COMBO_UP_LIFE - COMBO_UP_FADE)) / COMBO_UP_FADE)
        pm, a = self.chevrons(tt, w, h)
        A = (M if M is not None else np.eye(3)) @ turn(COMBO_TILT, *COMBO_CENTRE) @ move(right - w, bottom - h)
        return place(img, (pm, a, (0, 0)), A, fade)

    def draw(self, img, take, t, key):
        ev = take.events
        strikes = [e for e in ev if e["kind"] == "strike"]
        answered = [(k, e) for k, e in enumerate(strikes) if e["t"] + LATENCY <= t]

        # the banners: the shown one dropping in, the old one lifting away
        banners = [e for e in ev if e["kind"] == "banner"]
        shown = [(None, take.run[0][0])] + [(e["t"], e["material"]) for e in banners]
        k = max(i for i, (bt, _) in enumerate(shown) if bt is None or bt <= t)
        bt, mat = shown[k]
        if k > 0 and t - bt < BAN_LIFT:
            old = shown[k - 1][1]
            off = BAN_OFF * quad_in((t - bt) / BAN_LIFT)
            img = place(img, self.banner(old)[0], move(0, off * BAN_S))
        off = 0.0 if bt is None else BAN_OFF * (1 - back_out((t - bt) / BAN_DROP))
        piece, width = self.banner(mat)
        order, colour = RARITY[PL.MATERIALS[mat][2]]
        if bt is not None and order >= 4 and t - bt < GLOW_IN + GLOW_OUT:
            g = t - bt
            if g < GLOW_IN:
                see, size = 1 - quad_out(g / GLOW_IN), 0.7 + 0.55 * quad_out(g / GLOW_IN)
            else:
                see, size = quad_in((g - GLOW_IN) / GLOW_OUT), 1.25
            img = radial(img, W / 2, BANNER_MID_Y + off * BAN_S, size * width / 2, hexc(colour), 1 - see, GLOW_PEAK)
        img = place(img, piece, move(0, off * BAN_S))

        img = place(img, self.base(key))

        last = answered[-1] if answered else None
        tt = t - last[1]["t"] - LATENCY if last else 0.0

        # the combo: it pops (and Combo Up's chevrons rise beside it) when the
        # count goes up; a snap takes it to 0, and it reads x1 until the
        # eased fill is all but gone
        count = last[1]["combo"] if last else take.streak
        before = answered[-2][1]["combo"] if len(answered) > 1 else take.streak
        went_up = bool(last) and count > before
        M = None
        if went_up and tt < POP_TIME:
            M = grow(COMBO_POP + (1 - COMBO_POP) * back_out(tt / POP_TIME), *COMBO_ANCHOR)
        shown_count, visible = count, True
        if last and count == 0:
            fill = max(float(last[1].get("power", 1.0)), FILL_HIDE)
            shown_count, visible = 1, tt < math.log(fill / FILL_HIDE) / FILL_EASE
        if visible:
            img = place(img, self.combo(shown_count), M)
        if went_up and count > 1 and tt < COMBO_UP_LIFE:
            img = self.combo_up(img, tt, count, M)

        # STRIKE: the pop, the rock and the jolt, and a Perfect's flash
        M = None
        flash = 0.0
        if last:
            i, e = last
            if tt < POP_TIME:
                side = -1 if i % 2 == 0 else 1
                s = WOBBLE_POP + (1 - WOBBLE_POP) * back_out(tt / POP_TIME)
                rot = 0.0
                dx = dy = 0.0
                if tt < WOBBLE_LIFE:
                    rot = side * WOBBLE_TURN * math.exp(-tt / WOBBLE_SETTLE) * math.sin(2 * math.pi * WOBBLE_RATE * tt)
                    reach = SHAKE_PIXELS * max(0.0, 1 - tt / SHAKE_LIFE)
                    dx = round(2 * reach * noise(tt * SHAKE_SPEED, i))
                    dy = round(2 * reach * noise(tt * SHAKE_SPEED + 17.3, i + 0.5))
                M = move(dx, dy) @ turn(rot, *STRIKE_CENTRE) @ grow(s, *STRIKE_CENTRE)
            if tt < SMOOTH_TIME and e.get("quality", "Perfect") == "Perfect" and not e.get("snapped"):
                flash = 0.4 * (1 - quad_out(tt / SMOOTH_TIME))
        pm, a, at = self.strike
        if flash > 0:
            fa = self.flash_a * flash
            pm = pm * (1 - fa[..., None]) + fa[..., None]
            a = a * (1 - fa) + fa
        img = place(img, (pm, a, at), M)

        if last and last[1].get("snapped"):
            # SNAPPED!: the word pops, both lines hold, then fade together
            if tt < POPUP_HOLD + SMOOTH_TIME:
                s = POPUP_POP + (1 - POPUP_POP) * back_out(tt / POP_TIME)
                fade = 1 - quad_out((tt - POPUP_HOLD) / SMOOTH_TIME) if tt > POPUP_HOLD else 1.0
                img = place(img, self.popup, grow(s, *POPUP_CENTRE), fade)
                img = place(img, self.popup_sub, None, fade)
        elif last and tt < JUDGE_LIFE:
            # the judgement springing in: the layer holds the word at rest
            # (JUDGE_TILT), so only the swing is turned here
            i, e = last
            q = e.get("quality", "Perfect")
            word = self.judges.get((q, min(int(e.get("offs", 0)), 2) if q == "Off" else 0))
            if word is not None:
                side = -1 if i % 2 == 0 else 1
                spring = math.exp(-tt / JUDGE_SETTLE) * math.cos(2 * math.pi * JUDGE_RATE * tt)
                s = 1 - (1 - JUDGE_START) * spring
                drop = JUDGE_DROP * spring * GUI_H
                cy = JUDGE_ANCHOR[1] + (JUDGE_CENTRE[1] - JUDGE_ANCHOR[1]) * s - drop
                M = turn(side * JUDGE_TURN * spring, JUDGE_CENTRE[0], cy) @ move(0, -drop) @ grow(s, *JUDGE_ANCHOR)
                img = place(img, word, M, fade=1 - clamp((tt - 0.51) / 0.24))
        return img


# ------------------------------------------------------------------ lettering
class Letters:
    def __init__(self, fonts: Path):
        # the game's display face, Fredoka One (Forge.Fonts.display)
        self.display = fonts / "FredokaOne-Regular.ttf"

    @lru_cache(maxsize=None)
    def word(self, text: str, size: int, top: str, bottom: str):
        """The display lettering (Forge.display): a fill shading top to
        bottom, a dark outline and a hard shadow below it, as (pm, a)."""
        font = ImageFont.truetype(str(self.display), size)
        stroke, shadow = max(4, size // 13), max(3, size // 20)
        l, t, r, b = font.getbbox(text, stroke_width=stroke)
        w, h = r - l + 2 * stroke, b - t + 2 * stroke + shadow
        org = (stroke - l, stroke - t)
        fill = Image.new("L", (w, h))
        ImageDraw.Draw(fill).text(org, text, font=font, fill=255)
        ink = Image.new("L", (w, h))
        ImageDraw.Draw(ink).text(org, text, font=font, fill=255, stroke_width=stroke, stroke_fill=255)
        fa = np.asarray(fill, np.float32) / 255
        ia = np.asarray(ink, np.float32) / 255
        sa = np.zeros_like(ia)
        sa[shadow:] = ia[:-shadow] * 0.9
        ys = np.linspace(0, 1, h, dtype=np.float32)[:, None, None]
        grad = hexc(top) * (1 - ys) + hexc(bottom) * ys
        inkc = hexc(FANCY_INK)
        a = sa
        pm = inkc * sa[..., None]
        pm = pm * (1 - ia[..., None]) + inkc * ia[..., None]
        a = a * (1 - ia) + ia
        pm = pm * (1 - fa[..., None]) + grad * fa[..., None]
        a = a * (1 - fa) + fa
        return pm.astype(np.float32), a.astype(np.float32)

    def draw(self, img, text, size, centre, t_in, t_out, v, tilt=-4.0, colours=("#FFFFFF", "#E6DED4"), smudge=True):
        if v < t_in or v > t_out + 0.15:
            return img
        pm, a = self.word(text, size, *colours)
        h, w = a.shape
        cx, cy = centre
        tt = v - t_in
        spring = math.exp(-tt / JUDGE_SETTLE) * math.cos(2 * math.pi * JUDGE_RATE * tt)
        s = 1 - (1 - JUDGE_START) * spring
        rot = tilt + JUDGE_TURN * 0.6 * spring
        fade = 1.0
        if v > t_out:
            u = (v - t_out) / 0.15
            s *= 1 - 0.2 * quad_in(u)
            fade = 1 - quad_in(u)
        if smudge:
            img = radial(img, cx, cy + 4, 0.62 * w * s, hexc("#16121A"), fade * min(1.0, tt / 0.12), 0.3)
        M = turn(rot, cx, cy) @ grow(s, cx, cy) @ move(cx - w / 2, cy - h / 2)
        A = M[:2]
        out = cv2.warpAffine(np.dstack([pm, a]), A, (W, H), flags=cv2.INTER_LINEAR, borderValue=0)
        return over(img, out[..., :3] * fade, out[..., 3] * fade)


# ------------------------------------------------------------------ pointer
def pointer_shape(scale=1.0):
    """The desktop arrow pointer: white, with a dark edge."""
    pts = np.array([(0, 0), (0, 26), (6.5, 20), (11, 30), (15, 28), (10.5, 18.5), (19, 18.5)], np.float32)
    return pts * 1.25 * scale


def draw_pointer(img, x, y, press):
    s = 1 - 0.12 * press
    pts = pointer_shape(s) + np.array([x, y], np.float32)
    big = np.zeros((H, W), np.uint8)
    cv2.fillPoly(big, [np.round(pts * 4).astype(np.int32)], 255, lineType=cv2.LINE_AA, shift=2)
    edge = cv2.dilate(big, np.ones((3, 3), np.uint8), iterations=2)
    ea = cv2.GaussianBlur(edge.astype(np.float32) / 255, (0, 0), 0.6)
    fa = big.astype(np.float32) / 255
    img = img * (1 - ea[..., None] * 0.95) + np.array([0.05, 0.05, 0.06]) * ea[..., None] * 0.95
    return img * (1 - fa[..., None]) + fa[..., None]


def pointer_at(path, presses, v):
    pts = path
    for (t0, x0, y0), (t1, x1, y1) in zip(pts, pts[1:]):
        if v <= t1:
            u = ease_in_out((v - t0) / max(t1 - t0, 1e-6))
            x, y = x0 + (x1 - x0) * u, y0 + (y1 - y0) * u
            break
    else:
        x, y = pts[-1][1], pts[-1][2]
    press = 0.0
    for press_t in presses:
        if press_t <= v < press_t + 0.18:
            press = math.sin(math.pi * (v - press_t) / 0.18)
    return x, y, press


# ------------------------------------------------------------------ the edit
class Editor:
    def __init__(self, vid: Path, fonts: Path):
        self.vid = vid
        self.hud = Hud(vid)
        self.letters = Letters(fonts)
        import shoot as SH  # the takes, as rendered
        self.takes = {name: SH.make_take(name) for name in SH.TAKES}
        self.timeline = CUT.timeline()

    @lru_cache(maxsize=64)
    def image(self, path: str) -> np.ndarray:
        img = read(Path(path))
        if img.shape[:2] != (H, W):
            img = cv2.resize(img, (W, H), interpolation=cv2.INTER_AREA)
        return img

    def seq(self, name: str) -> np.ndarray:
        return self.image(str(self.vid / "seq" / f"{name}.png")).copy()

    # one shot's picture v seconds in, before transitions
    def shot(self, s: dict, v: float, z: float = 1.0) -> np.ndarray:
        """Shot s, v seconds in; z zooms the picture under the HUD (the cuts'
        settling zoom: the game's screen stays where it is)."""
        v = clamp(v, 0, CUT.shot_length(s) - 1e-6)
        kind = s["kind"]
        if kind == "bench":
            # only the shot's own video frames are rendered (cut.plan): a
            # moment off that grid (a whip's overhang) takes the nearest one
            first = math.ceil(s["start"] * FPS - 1e-9)
            last = math.ceil(s["end"] * FPS - 1e-9) - 1
            i = min(max(round((s["start"] + v) * FPS), first), last)
            v = i / FPS - s["start"]
            t = CUT.take_time(s, v)
            img = zoom(self.image(str(self.vid / "frames" / CUT.bench_name(s["take"], t))), z).copy()
            img = self.hud.draw(img, self.takes[s["take"]], t, s["take"])
        else:  # the forge
            if v < FORGE["auto"]:
                img = self.seq("ham_old")
            elif v < FORGE["comb"]:
                img = self.seq(f"auto_{min(int((v - FORGE['auto']) * FPS), FORGE['auto_n'] - 1):03d}")
            else:
                img = self.seq(f"comb_{min(int((v - FORGE['comb']) * FPS), FORGE['comb_n'] - 1):03d}")
        if kind != "bench":
            img = zoom(img, z)
        if s["name"] in POINTER:
            path, presses = POINTER[s["name"]]
            img = draw_pointer(img, *pointer_at(path, presses, v))
        return img

    def captioned(self, s: dict, v: float, img: np.ndarray) -> np.ndarray:
        if s["name"] in CAPTIONS:
            text, t_in, t_out, centre = CAPTIONS[s["name"]]
            img = self.letters.draw(img, text, 92, centre, t_in, t_out, v)
        return img

    def full(self, k: int, v: float, z: float = 1.0) -> np.ndarray:
        """Shot k, v seconds in, with its caption (no transition)."""
        s = self.timeline[k]
        return self.captioned(s, v, self.shot(s, v, z))

    def frame(self, i: int) -> np.ndarray:
        g = i / FPS
        tl = self.timeline
        k = next(j for j, s in enumerate(tl) if s["start"] <= g + 1e-9 < s["end"]) if g < tl[-1]["end"] else len(tl) - 1
        s = tl[k]
        v = g - s["start"]
        # a whip either side of a cut into or out of a menu
        for c in (k - 1, k):
            if 0 <= c < len(CUTS) and CUTS[c] == "whip":
                T = tl[c]["end"]
                if abs(g - T) < WHIP:
                    return self.whip(c, g, T)
        # the opening settles in; a flash and a settling zoom after a flash
        # cut, a push in just before one
        z = 1.0
        if k == 0 and v < FLASH_IN:
            z = 1 + 0.06 * (1 - quad_out(v / FLASH_IN))
        if k > 0 and CUTS[k - 1] == "flash" and v < FLASH_IN:
            z = 1 + FLASH_ZOOM * (1 - quad_out(v / FLASH_IN))
        if k < len(CUTS) and CUTS[k] == "flash" and s["end"] - g < 2.5 / FPS:
            z = 1 + 0.035 * (1 - (s["end"] - g) / (2.5 / FPS))
        img = self.full(k, v, z)
        if k > 0 and CUTS[k - 1] == "flash" and v < 0.2:
            white = FLASH_WHITE * (1 - v / 0.2)
            img = img * (1 - white) + white
        return img

    def whip(self, c: int, g: float, T: float) -> np.ndarray:
        tl = self.timeline
        a, b = tl[c], tl[c + 1]
        p = (g - (T - WHIP)) / (2 * WHIP)
        D = ease_in_out(p) * W
        out_img = self.full(c, min(g, T - 1e-3) - a["start"])
        in_img = self.full(c + 1, max(g, T) - b["start"])
        strip = np.zeros((H, W, 3), np.float32)
        d = int(round(D))
        if d < W:
            strip[:, :W - d] = out_img[:, d:]
        if d > 0:
            strip[:, W - d:] = in_img[:, :d]
        speed = 6 * p * (1 - p) * W / (2 * WHIP) / FPS  # pixels a frame
        n = int(speed * 0.5) | 1
        if n > 3:
            strip = cv2.filter2D(strip, -1, np.full((1, n), 1 / n, np.float32), borderType=cv2.BORDER_REPLICATE)
        return strip

    def frames(self):
        n = int(round(self.timeline[-1]["end"] * FPS))
        for i in range(n):
            yield i, self.frame(i)


def zoom(img, z):
    if abs(z - 1) < 1e-4:
        return img
    return cv2.warpAffine(img, grow(z, W / 2, H / 2)[:2], (W, H), flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT)


def to8(img):
    return (np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8)


def main():
    vid, fonts = Path(sys.argv[1]), Path(sys.argv[2])
    ed = Editor(vid, fonts)
    if sys.argv[3] == "--png":
        out = Path(sys.argv[4])
        out.mkdir(parents=True, exist_ok=True)
        for i in (int(x) for x in sys.argv[5:]):
            Image.fromarray(to8(ed.frame(i))).save(out / f"f{i:04d}.png")
            print("frame", i)
        return
    mp4 = Path(sys.argv[3])
    cmd = ["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}",
           "-r", str(FPS), "-i", "-", "-an", "-c:v", "libx264", "-preset", "slow", "-crf", "16",
           "-pix_fmt", "yuv420p", "-profile:v", "high", "-movflags", "+faststart", str(mp4)]
    enc = subprocess.Popen(cmd, stdin=subprocess.PIPE)
    for i, img in ed.frames():
        enc.stdin.write(to8(img).tobytes())
        if i % 30 == 0:
            print("frame", i, flush=True)
    enc.stdin.close()
    enc.wait()
    print("ENCODED", mp4, enc.returncode)


if __name__ == "__main__":
    main()
