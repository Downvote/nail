#!/usr/bin/env python3
"""The first-person thumbnail (request: "Could you make a thumbnail using
the ingame courtyard slab nail and hammer like in work, but posed
dramatically, and the hammer is in the player's hand in their pov?").

The moment of a blow, seen through the player's eyes: the smith's right
arm (avatar.py's teal sleeve, rolled cuff and yellow fist) reaches into
the frame from the lower right, gripping the in-game hammer near the end
of its handle, and the hammer's face lands on the nail in the slab on the
bench. Everything is the trailer's (tools/promo/trailer): the courtyard
as the highest graphics draw it (court.py), the bench, block, nail,
debris and hammer with the place's own light (scene.py), the game's
impact effects (fx.py: sparks, spurt, dust, splinters, the star, the
Perfect twinkles, the ring, the flash light) and Lighting's bloom and
colour correction (shoot.post). Only the camera is new: the player's eye
behind and to the left of their fist, a field of view near the bench
camera's, turned about its own axis for a Dutch angle.

    python3 -I tools/promo/pov.py OUT.png WORK FBAKE [small] [nohand]

WORK holds the courtyard render for this camera (made once, kept);
FBAKE is tools/courtyard/future.py's work folder (court.py reuses its
cached sky visibility). "small" draws a quick 640 x 360 test; "nohand"
leaves the sleeve and fist out (request: "make a version without the
sleeve and hand in view, just the hammer"), the hammer alone at the
same blow from the same eye. An estimate of the look, not Roblox's
renderer.
"""
from __future__ import annotations

import hashlib
import math
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / "trailer"))
sys.path.insert(0, str(HERE))

import cv2  # noqa: E402
import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402
from scipy.spatial import ConvexHull  # noqa: E402

import stage as L  # noqa: E402  (first: it puts tools/slabs and friends on the path)
import avatar as AV  # noqa: E402
import court as C  # noqa: E402
import fx as FX  # noqa: E402
import meshes as M  # noqa: E402
import play as PL  # noqa: E402
import scene as SC  # noqa: E402
import shoot as SH  # noqa: E402

OUT = (1920, 1080)
# the picture's vertical field of view: near the bench camera's 48.7 (the
# game narrows its own for the combo zoom), so the hammer fills more of
# the picture than at Roblox's default 70
FOV = 52.0
ROLL = -9.0  # degrees the picture is turned (clockwise: the head rises)
# the canvas is drawn this much larger, so the turned picture still fills
# 1920 x 1080 (cos 9 + sin 9 x 1920/1080 = 1.27)
PAD = 1.3

# the moment: the trailer's diamond hammer (head, handle, socket: its
# blue handle stands clear of the tray's orange) on an amethyst slab, the
# nail a bit over half in, a full-power Perfect that finishes it
SLAB = "amethyst"
HAMMER = "diamond,sapphire,diamond"
DEPTH = 0.55
POWER, COMPLETED = 1.0, True
T_FX = 0.04  # seconds after the blow
STAR_SCALE = 0.9  # the star a little smaller than the game's, this much nearer

# the pose: the handle from the head back toward the player, turned YAW
# off straight at the bench camera toward +X and rising LIFT; the fist
# round it GRIP studs up the handle from the head (over the grip's knob)
YAW, LIFT, GRIP = 40.0, 6.0, 6.1
# the eye from the fist: back along the handle, to the left, up
EYE_BACK, EYE_LEFT, EYE_UP = 2.6, 1.6, 1.0
# where the camera looks: from the nail's head toward the fist, and up
LOOK_MIX, LOOK_UP = 0.22, 0.9
# the forearm: from the fist back toward the player, out to the right and
# a little down, so the sleeve leaves by the picture's lower right
ARM = (0.85, 0.5, -0.25)  # back, right, up
SLEEVE_LEN = 5.0
UV_STUDS = 3.0  # studs across one (mirrored) copy of the cloth


def unit(v):
    v = np.asarray(v, np.float64)
    return v / np.linalg.norm(v)


# ------------------------------------------------------------------ the pose
class Pose:
    """The hammer at the blow and the camera behind the fist."""

    def __init__(self):
        self.nail_top = L.NAIL + np.array([0.0, SC.nail_top(DEPTH), 0.0])
        yaw, lift = math.radians(YAW), math.radians(LIFT)
        Z = np.array([math.sin(yaw) * math.cos(lift), math.sin(lift), math.cos(yaw) * math.cos(lift)])
        up = np.array([0.0, 1.0, 0.0])
        X = unit(up - Z * (up @ Z))  # the face looks down onto the nail
        self.R = np.stack([X, np.cross(Z, X), Z], 1)
        self.head = self.nail_top + SC.FACE_OFFSET * X
        self.fist = self.head + GRIP * Z
        back = unit([Z[0], 0.0, Z[2]])
        right = np.cross(-back, up)
        self.right, self.back, self.up = right, back, up
        self.eye = self.fist + back * EYE_BACK - right * EYE_LEFT + up * EYE_UP
        self.look = self.nail_top + LOOK_MIX * (self.fist - self.nail_top) + up * LOOK_UP


# ------------------------------------------------------------------ the arm
def rounded(size, r, seg):
    """A rounded box (avatar.rounded_box) as triangles, outward, with its
    smooth normals (from the inner box out), centred on the origin."""
    pts = np.unique(np.round(AV.rounded_box(size, r, seg), 9), axis=0)
    tri = pts[ConvexHull(pts).simplices]
    n = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    flip = np.sum(n * tri.mean(1), 1) < 0
    tri[flip] = tri[flip][:, ::-1]
    core = np.asarray(size, np.float64) / 2 - min(r, *(np.asarray(size) / 2 * 0.98))
    vn = tri - np.clip(tri, -core, core)
    ln = np.linalg.norm(vn, axis=-1, keepdims=True)
    fn = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    fn = np.broadcast_to((fn / np.linalg.norm(fn, axis=1, keepdims=True))[:, None], tri.shape)
    vn = np.where(ln > 1e-6, vn / np.maximum(ln, 1e-9), fn)
    return tri, vn


def box_uv(tri, offset):
    """Each triangle's corners projected along its face's main axis."""
    n = np.abs(np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]))
    ax = n.argmax(1)
    keep = np.array([[1, 2], [0, 2], [0, 1]])[ax]
    uv = np.take_along_axis(tri, keep[:, None, :].repeat(3, 1), 2)
    return uv / UV_STUDS + np.asarray(offset) + ax[:, None, None] * 0.37


def mirrored(maps):
    """A slab top tiled with its mirror images, so it repeats without a
    seam (the normal map's x and y turn with the flips)."""
    out = {}
    for k, v in maps.items():
        a = v
        b = v[:, ::-1].copy()
        c = v[::-1].copy()
        d = v[::-1, ::-1].copy()
        if k == "Normal":
            b[..., 0] = 1 - b[..., 0]
            c[..., 1] = 1 - c[..., 1]
            d[..., 0] = 1 - d[..., 0]
            d[..., 1] = 1 - d[..., 1]
        out[k] = np.ascontiguousarray(np.concatenate([np.concatenate([a, b], 1), np.concatenate([c, d], 1)], 0))
    return out


def arm_parts(pose: Pose):
    """The sleeve, the cuff and the fist (avatar.py's sizes; the sleeve
    runs on off the frame as a first-person arm does), in the arm's frame:
    +Y from the fist up the arm, X along the handle."""
    Z = pose.R[:, 2]
    y = unit(pose.back * ARM[0] + pose.right * ARM[1] + pose.up * ARM[2])
    x = unit(Z - y * (Z @ y))
    Ra = np.stack([x, y, np.cross(x, y)], 1)
    pieces = [((1.02, SLEEVE_LEN, 1.02), 0.16, 4, 0.43 + SLEEVE_LEN / 2, "shirt", (0.1, 0.2)),
              ((1.1, 0.26, 1.1), 0.1, 3, 0.51, "shirt", (0.6, 0.3)),
              ((0.97, 0.82, 0.97), 0.2, 4, 0.0, "skin", (0.0, 0.0))]
    out = []
    for size, r, seg, at, mat, off in pieces:
        tri, vn = rounded(size, r, seg)
        uv = box_uv(tri + [0, at, 0], off)
        out.append(((tri + [0, at, 0]) @ Ra.T + pose.fist, uv, vn @ Ra.T, mat))
    return out


def clip_near(tri, uv, vn, eye, f, zmin=0.08):
    """The part of each triangle in front of the plane zmin along the view
    (one or two triangles where it crosses), UVs and normals carried; the
    rasteriser drops any triangle with a corner behind the eye."""
    cz = (tri - eye) @ f
    front = cz > zmin
    whole = front.all(1)
    T, U, N = [tri[whole]], [uv[whole]], [vn[whole]]
    for i in np.nonzero(front.any(1) & ~whole)[0]:
        poly = []
        for a in range(3):
            b = (a + 1) % 3
            if front[i, a]:
                poly.append((tri[i, a], uv[i, a], vn[i, a]))
            if front[i, a] != front[i, b]:
                s = (zmin - cz[i, a]) / (cz[i, b] - cz[i, a])
                poly.append((tri[i, a] + (tri[i, b] - tri[i, a]) * s, uv[i, a] + (uv[i, b] - uv[i, a]) * s,
                             vn[i, a] + (vn[i, b] - vn[i, a]) * s))
        for k in range(1, len(poly) - 1):
            T.append(np.array([[poly[0][0], poly[k][0], poly[k + 1][0]]]))
            U.append(np.array([[poly[0][1], poly[k][1], poly[k + 1][1]]]))
            N.append(np.array([[poly[0][2], poly[k][2], poly[k + 1][2]]]))
    return np.concatenate(T), np.concatenate(U), np.concatenate(N)


# ------------------------------------------------------------------ frame
class PovBench(SC.Bench):
    """scene.Bench with the hammer in the player's fist and their arm
    (without the arm when `hand` is off)."""

    def __init__(self, court: Path, pose: Pose, ss: int, hand: bool = True):
        super().__init__(court, ss)
        self.pose = pose
        self.hand = hand
        cloth = AV.MATERIALS["shirt"]
        skin = AV.MATERIALS["skin"]
        self.arm_mats = {
            "shirt": {"kind": "maps", "maps": mirrored(M.load_top(cloth)), "dim": 1.0, "tint": [1, 1, 1], "strength": 0},
            "skin": {"kind": "maps", "maps": M.load_top(skin), "dim": 1.0, "tint": [1, 1, 1], "strength": 0},
        }

    def objects(self, spec: dict):
        objs = super().objects({k: v for k, v in spec.items() if k != "hammer"})
        p = self.pose
        for hp, huv, hvn, mat in self.hammer(spec["hammer"]):
            objs.append((hp @ p.R.T + p.head, huv, hvn @ p.R.T, mat, True))
        if not self.hand:
            return objs
        f = L.basis(L.EYE, L.LOOK)[0]
        for tri, uv, vn, mat in arm_parts(p):
            tri, uv, vn = clip_near(tri, uv, vn, L.EYE, f)
            objs.append((tri, uv, vn, self.arm_mats[mat], True))
        return objs


class Blow:
    """play.Take's shape for fx.Effects: the one impact."""

    def __init__(self):
        self.events = [{"kind": "impact", "t": 0.0, "material": SLAB, "power": POWER,
                        "completed": COMPLETED, "depth": DEPTH}]


def effects() -> FX.Effects:
    fx = FX.Effects(Blow(), SC.nail_head_point, SC.block.SIZE, L.NAIL)
    f = L.basis(L.EYE, L.LOOK)[0]
    items = []
    for t0, dur, it in fx.items:
        if isinstance(it, tuple) and it[0] == "star":
            # the game sets the star STAR_BEHIND past the nail's head from the
            # bench camera; here past it from this camera, and as large on
            # screen as the game's
            _, c, across, rot, seed = it
            c = SC.nail_head_point(DEPTH) + f * FX.STAR_BEHIND
            it = ("star", c, across * STAR_SCALE, rot, seed)
        items.append((t0, dur, it))
    fx.items = items
    return fx


def turn_and_crop(img: np.ndarray, out: tuple[int, int]) -> np.ndarray:
    """The Dutch angle: the canvas turned ROLL degrees about its middle and
    cut to `out` (the canvas is PAD times the picture's size)."""
    h, w = img.shape[:2]
    M_ = cv2.getRotationMatrix2D((w / 2, h / 2), ROLL, 1.0)
    M_[:, 2] += [out[0] / 2 - w / 2, out[1] / 2 - h / 2]
    return cv2.warpAffine(img, M_, out, flags=cv2.INTER_LANCZOS4, borderMode=cv2.BORDER_REFLECT)


def setup(work: Path, fbake: Path, small: bool = False):
    """The pose and the camera (stage.py's EYE, LOOK, FOV, W, H set for the
    padded canvas), and the courtyard render for it (made once, kept in
    WORK): (pose, court npz, picture size, supersampling)."""
    size = (640, 360) if small else OUT
    W, H = int(round(size[0] * PAD)), int(round(size[1] * PAD))
    pose = Pose()
    L.EYE, L.LOOK = pose.eye, pose.look
    # the canvas's field of view, so the picture's is FOV
    L.FOV = math.degrees(2 * math.atan(math.tan(math.radians(FOV) / 2) * PAD))
    L.W, L.H = W, H
    ss = 2
    C.SS = ss
    key = hashlib.sha1(np.round(np.concatenate([L.EYE, L.LOOK, [L.FOV, W, H, ss]]), 5).tobytes()).hexdigest()[:10]
    work.mkdir(parents=True, exist_ok=True)
    court = work / f"court_{key}.npz"
    if not court.exists():
        C.main(fbake, court)
    return pose, court, size, ss


def main(out: Path, work: Path, fbake: Path, small: bool = False, hand: bool = True) -> None:
    pose, court, size, ss = setup(work, fbake, small)
    W, H = L.W, L.H
    bench = PovBench(court, pose, ss, hand)
    img, dz = bench.render({"slab": SLAB, "depth": DEPTH, "nail": True, "hammer": HAMMER}, size=(W, H))
    img = img.astype(np.float32)
    cam = FX.Cam(W, H)
    effects().draw(cam, img, dz, FX.pixel_dirs(W, H), T_FX)
    pic = turn_and_crop(SH.post(img), size)
    out.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(pic).save(out)
    print("eye", np.round(L.EYE, 2).tolist(), "look", np.round(L.LOOK, 2).tolist(), "wrote", out)


if __name__ == "__main__":
    flags = sys.argv[4:]
    main(Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3]), "small" in flags, "nohand" not in flags)
