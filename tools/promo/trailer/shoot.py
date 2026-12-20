#!/usr/bin/env python3
"""The trailer's bench frames: a take (play.py) posed on the bench as the
highest graphics draw it (scene.py), with what the game adds round it:

  smear     StationRenderer.updateSmear: SMEAR_COPIES see-through boxes the
            size of the head (and thin ones down the handle) strung back
            along the swing, each SMEAR_SPAN * k / SMEAR_COPIES earlier,
            SMEAR_FRONT..SMEAR_BACK transparent, shown once SMEAR_CLEAR..
            SMEAR_FULL studs clear of the head (Roblox has no motion blur:
            this is the game's own streak)
  effects   fx.py: sparks, dust, spurt, splinters, star, twinkles, ring,
            flash, the burst's chips and the landing dust
  camera    RunController: FieldOfView = base - comboZoom - punch, and the
            shake turning the camera about its eye (CFrame.Angles of
            (random - 0.5) * shake / RUN_EYE.Z, twice, and * 0.05 roll)
  post      Lighting's BloomEffect (Intensity 0.6, Size 30, Threshold 1.7)
            and ColorCorrectionEffect (Contrast 0.2, Saturation 0.4, Tint
            #FFFAF0) over the frame, after a soft shoulder for the
            highlights; the DepthOfField's far blur is in court.py's
            courtyard already

The frame is rendered at 2560 x 1440 so the narrower field of view of a
zoom or punch is a crop that still fills 1920 x 1080.

    python3 shoot.py court.npz plan.json [worker count]

plan.json: [{"take": "A", "t": 1.25, "out": "frames/a_0001.png"}, ...];
worker k of count renders every count-th frame from k.
"""
from __future__ import annotations

import json
import math
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import cv2  # noqa: E402
import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402

import fx as FX  # noqa: E402
import play as PL  # noqa: E402
import scene as SC  # noqa: E402
import stage as L  # noqa: E402

RENDER = (2560, 1440)
OUT = (1920, 1080)
RUN_EYE_Z = 12.1  # RunController's RUN_EYE.Z
# Lighting's effects (default.project.json)
BLOOM_INTENSITY, BLOOM_SIZE, BLOOM_THRESHOLD = 0.6, 30.0, 1.7
TINT = np.array([1.0, 0.98, 0.94])
CONTRAST, SATURATION = 0.2, 0.4
LUMA = np.array([0.2126, 0.7152, 0.0722])

# The takes (play.py): a number is a Perfect leaving the nail that deep; a
# dict is a strike off the head (play.py checks its quality and snap against
# the game's windows for the hammer and material)
TAKES = {
    # the opening and the montage: the starting hammer up the rarities
    "A": {"hammer": "granite,oak,amethyst", "streak": 3, "fill": 0.42,
          "run": [("oak", [0.34, 0.68, 1.0]), ("gold", [0.5, 1.0]), ("amethyst", [0.5, 1.0]),
                  ("emerald", [0.5, 1.0]), ("sapphire", [0.5, 1.0]), ("diamond", [])]},
    # after the forge: the new hammer, a Mythic, then Halo Nebula (Exalted) lands
    "B": {"hammer": "diamond,sapphire,diamond", "streak": 14, "fill": 1.0,
          "run": [("diamond", [0.5, 1.0]), ("supernova", [0.5, 1.0]), ("halonebula", [])]},
    # the opening: a Perfect, a Good and an Off on the oak (the nail leans),
    # then a Perfect on the leaning head drives it home; gold drops in. It
    # starts a strike earlier in the streak so it ends where A's gold starts.
    "C": {"hammer": "granite,oak,amethyst", "streak": 2, "fill": 0.42,
          "run": [("oak", [0.30, {"q": "Good", "off": 0.24, "d": 0.50},
                           {"q": "Off", "off": 0.36, "d": 0.58}, 1.0]),
                  ("gold", [])]},
    # the ending: B, then three Off blows on Halo Nebula (its windows are
    # tiny: Perfect 0.018, Good 0.035), each bending it further; the third
    # snaps it, and the next block comes
    "D": {"hammer": "diamond,sapphire,diamond", "streak": 14, "fill": 1.0,
          "run": [("diamond", [0.5, 1.0]), ("supernova", [0.5, 1.0]),
                  ("halonebula", [{"q": "Off", "off": 0.0516, "d": 0.03},
                                  {"q": "Off", "off": 0.0538, "d": 0.05},
                                  {"q": "Off", "off": 0.05, "snap": True}]),
                  ("diamond", [])]},
}

# updateSmear / buildSmear, for the basic hammer (face 1.2 ahead of the
# head's centre, back 1.2 behind, 1.44 x 1.5 across)
SMEAR_FRONT, SMEAR_BACK, SMEAR_CLEAR, SMEAR_FULL = 0.3, 0.85, 0.1, 0.5
HEAD_BOX = (np.zeros(3), np.array([2.4, 1.5, 1.5]))
HANDLE_BOX = (np.array([0.0, 0.0, SC.HANDLE_LENGTH * 0.45]), np.array([0.3, 0.3, SC.HANDLE_LENGTH * 0.9]))


def make_take(name: str) -> PL.Take:
    d = TAKES[name]
    return PL.Take(d["hammer"], d["run"], streak=d["streak"], fill=d["fill"], nail_top0=SC.NAIL_TOP0)


# ------------------------------------------------------------------ post
def bloom(img):
    H = img.shape[0]
    lum = img @ LUMA
    bright = img * (np.maximum(lum - BLOOM_THRESHOLD, 0) / np.maximum(lum, 1e-6))[..., None]
    s = BLOOM_SIZE / 30.0 * H / 1080
    glow = (0.5 * cv2.GaussianBlur(bright, (0, 0), 4 * s) + 0.3 * cv2.GaussianBlur(bright, (0, 0), 12 * s)
            + 0.2 * cv2.GaussianBlur(bright, (0, 0), 30 * s))
    return img + BLOOM_INTENSITY * glow


def shoulder(x, knee=0.8):
    over = np.maximum(x - knee, 0)
    return np.minimum(x, knee) + (1 - knee) * (1 - np.exp(-over / (1 - knee)))


def grade(c):
    c = c * TINT
    c = (c - 0.5) * (1 + CONTRAST) + 0.5
    luma = (c @ LUMA)[..., None]
    c = luma + (c - luma) * (1 + SATURATION)
    return np.clip(c, 0, 1)


def post(img: np.ndarray) -> np.ndarray:
    """Linear frame -> 8-bit sRGB as the screen shows it."""
    c = grade(L.srgb(shoulder(np.maximum(bloom(img.astype(np.float32)), 0))))
    return (c * 255).round().astype(np.uint8)


# ---------------------------------------------------------------- camera
def camera(img: np.ndarray, cam: dict, seed: int) -> np.ndarray:
    """The run camera's field of view and shake, as a crop and turn of the
    wider render, to the video's size."""
    Hr, Wr = img.shape[:2]
    fov = L.FOV - cam["zoom"] - cam["punch"]
    f_src = (Hr / 2) / math.tan(math.radians(L.FOV) / 2)
    f_out = (OUT[1] / 2) / math.tan(math.radians(fov) / 2)
    s = f_out / f_src
    rx = ry = rz = 0.0
    if cam["shake"] > 0.001:
        rng = np.random.default_rng(seed)
        turn = cam["shake"] / RUN_EYE_Z
        rx, ry, rz = (rng.random(3) - 0.5) * np.array([turn, turn, cam["shake"] * 0.05])
    c, sn = math.cos(rz), math.sin(rz)
    M = s * np.array([[c, -sn], [sn, c]])
    t = np.array([OUT[0] / 2 + f_out * math.tan(ry), OUT[1] / 2 - f_out * math.tan(rx)]) - M @ np.array([Wr / 2, Hr / 2])
    return cv2.warpAffine(img, np.hstack([M, t[:, None]]).astype(np.float64), OUT, flags=cv2.INTER_LINEAR,
                          borderMode=cv2.BORDER_REFLECT)


# ----------------------------------------------------------------- smear
def hammer_frame(x: float, phi: float, grip: float):
    return SC.hammer_turn(SC.head_tilt(phi)), SC.head_centre(x, phi, grip, np.zeros(3))


def shade_box_face(alb, n):
    ambient = L.AMBIENT + L.OPEN * (L.OUTDOOR + L.ENV_DIFF * L.sky_irradiance(n[None])[0])
    return alb * (ambient + max(float(n @ L.SUN), 0.0) * L.SUN_E)


def draw_box(cam: FX.Cam, img, dz, R, centre, size, alb, opacity):
    """A SmoothPlastic block (its front faces), see-through, depth-tested."""
    if opacity <= 0.003:
        return
    h = size / 2
    for axis in range(3):
        for sign in (-1, 1):
            n = R[:, axis] * sign
            fc = centre + n * h[axis]
            if n @ (L.EYE - fc) <= 0:
                continue
            u, v = [a for a in range(3) if a != axis]
            corners = [fc + R[:, u] * su * h[u] + R[:, v] * sv * h[v] for su, sv in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
            pts = np.array([cam.proj(p) for p in corners])
            if (pts[:, 2] <= 0.1).any():
                continue
            x0, y0 = np.floor(pts[:, :2].min(0)).astype(int) - 2
            x1, y1 = np.ceil(pts[:, :2].max(0)).astype(int) + 2
            x0, y0 = max(x0, 0), max(y0, 0)
            x1, y1 = min(x1, cam.w), min(y1, cam.h)
            if x1 <= x0 or y1 <= y0:
                continue
            mask = np.zeros((y1 - y0, x1 - x0), np.uint8)
            poly = np.round((pts[:, :2] - [x0, y0]) * 16).astype(np.int32)
            cv2.fillConvexPoly(mask, poly, 255, cv2.LINE_AA, 4)
            a = mask.astype(np.float32) / 255 * opacity
            z = float(pts[:, 2].mean())
            a *= dz[y0:y1, x0:x1] > z - 0.08
            col = shade_box_face(alb, n).astype(np.float32)
            sub = img[y0:y1, x0:x1]
            sub += (col - sub) * a[..., None]


def draw_smear(cam, img, dz, take: PL.Take, t: float, head_alb, handle_alb):
    copies = take.smear(t)
    if not copies:
        return
    r = take.at(t)
    x_now, phi_now, grip = r[1] * 3.2, r[2], r[3]
    R0, c0 = hammer_frame(x_now, phi_now, grip)
    head_now = c0 + R0 @ HEAD_BOX[0]
    for k, x, phi in sorted(copies, key=lambda c: -c[0]):
        R, c = hammer_frame(x, phi, grip)
        head = c + R @ HEAD_BOX[0]
        gap = float(np.linalg.norm(head - head_now))
        clear = min(max((gap - SMEAR_CLEAR) / (SMEAR_FULL - SMEAR_CLEAR), 0), 1)
        base = SMEAR_FRONT + (SMEAR_BACK - SMEAR_FRONT) * (k - 1) / (PL.SMEAR_COPIES - 1)
        alpha = 1 - (1 - base) * clear
        draw_box(cam, img, dz, R, head, HEAD_BOX[1], head_alb, 1 - alpha)
        draw_box(cam, img, dz, R, c + R @ HANDLE_BOX[0], HANDLE_BOX[1], handle_alb, (1 - alpha) * 0.45)


# ----------------------------------------------------------------- frames
class Shooter:
    def __init__(self, court: Path):
        self.bench = SC.Bench(court)
        self.takes: dict[str, PL.Take] = {}
        self.fx: dict[str, FX.Effects] = {}
        self.cam = FX.Cam(*RENDER)
        self.dirs = FX.pixel_dirs(*RENDER)

    def take(self, name: str):
        if name not in self.takes:
            tk = make_take(name)
            self.takes[name] = tk
            self.fx[name] = FX.Effects(tk, SC.nail_head_point, SC.block.SIZE, L.NAIL)
        return self.takes[name], self.fx[name]

    def frame(self, name: str, t: float, effects: bool = True, seed: int = 0) -> np.ndarray:
        tk, fx = self.take(name)
        img, dz = self.bench.render(tk.spec(t), size=RENDER)
        img = img.astype(np.float32)
        head_m, handle_m, _ = tk.hammer.split(",")
        white = np.ones(3)
        head_alb = L.lin(L.hexc(PL.MATERIAL_COLOURS[head_m])) * 0.8 + 0.2 * white
        handle_alb = L.lin(L.hexc(PL.MATERIAL_COLOURS[handle_m]))
        draw_smear(self.cam, img, dz, tk, t, head_alb, handle_alb)
        if effects:
            fx.draw(self.cam, img, dz, self.dirs, t)
        return camera(img, tk.camera(t), seed)


def main():
    court, plan = Path(sys.argv[1]), json.loads(Path(sys.argv[2]).read_text())
    k, n = (int(sys.argv[3]), int(sys.argv[4])) if len(sys.argv) > 4 else (0, 1)
    sh = Shooter(court)
    mine = [f for i, f in enumerate(plan) if i % n == k]
    t0 = time.time()
    for i, f in enumerate(mine):
        out = Path(f["out"])
        if out.exists():
            continue
        lin = sh.frame(f["take"], float(f["t"]), f.get("fx", True), seed=int(f.get("seed", i)))
        out.parent.mkdir(parents=True, exist_ok=True)
        tmp = out.with_suffix(".tmp.png")
        Image.fromarray(post(lin)).save(tmp)
        tmp.rename(out)
        print(f"{i + 1}/{len(mine)} {out.name} {time.time() - t0:.0f}s", flush=True)
    print("WORKER DONE", flush=True)


if __name__ == "__main__":
    main()
