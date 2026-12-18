#!/usr/bin/env python3
"""The promo art's shots: cameras, poses and lights, written as render.cjs
jobs. Each camera is solved so one point lands where the reference has it
(the nail head's top, from the user's icon and thumbnail).

    python3 tools/promo/shots.py WORK THREE_DIR   # WORK/job.json (WORK holds meshes.py's output)

Shared with compose.py: project() and the shots' key points.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
MAPS = {
    "Hammer_Color": "Hammer_Color.png", "Hammer_Normal": "Hammer_Normal.png", "Hammer_ORM": "Hammer_ORM.png",
    "Nail_Color": str(ROOT / "assets/maps/nail/Nail_Color.png"),
    "Nail_Normal": str(ROOT / "assets/maps/nail/Nail_Normal.png"),
    "Nail_Roughness": str(ROOT / "assets/maps/nail/Nail_Roughness.png"),
    "Slab_Color": str(ROOT / "assets/maps/slabs/SlabAmethyst_Color.png"),
    "Slab_Normal": str(ROOT / "assets/maps/slabs/SlabAmethyst_Normal.png"),
    "Slab_Roughness": str(ROOT / "assets/maps/slabs/SlabAmethyst_Roughness.png"),
    "Avatar_Color": "Avatar_Color.png", "Avatar_Normal": "Avatar_Normal.png", "Avatar_ORM": "Avatar_ORM.png",
}
NAIL_HEAD = 0.32  # the game nail's head, shank top to top facet (nail.py)
HAMMER_SCALE = 0.36  # studs per grip width: the head about as wide as the nail head, as drawn


# ------------------------------------------------------------------ camera


def basis(pos, target, roll):
    """The camera's right, up and back axes, as render.cjs sets them up."""
    pos, target = np.asarray(pos, float), np.asarray(target, float)
    v = target - pos
    v /= np.linalg.norm(v)
    a = np.radians(-roll)
    u0 = np.array([0, 1.0, 0])
    up = u0 * np.cos(a) + np.cross(v, u0) * np.sin(a) + v * (v @ u0) * (1 - np.cos(a))
    z = -v
    x = np.cross(up, z)
    x /= np.linalg.norm(x)
    return x, np.cross(z, x), z


def project(p, cam: dict, aspect: float) -> np.ndarray:
    """Where world point p lands, as fractions of the frame (x right, y down)."""
    x, y, z = basis(cam["pos"], cam["target"], cam.get("roll", 0))
    d = np.asarray(p, float) - np.asarray(cam["pos"], float)
    t = np.tan(np.radians(cam["fov"]) / 2)
    sx = (d @ x) / -(d @ z) / t / aspect
    sy = (d @ y) / -(d @ z) / t
    return np.array([(sx + 1) / 2, (1 - sy) / 2])


def solve(point, want, direction, dist, roll, fov, aspect) -> dict:
    """A camera `dist` from its target along `direction`, aimed so `point`
    lands at `want` (fractions of the frame)."""
    t = np.asarray(point, float).copy()
    d = np.asarray(direction, float)
    d /= np.linalg.norm(d)
    for _ in range(80):
        cam = {"pos": (t + dist * d).tolist(), "target": t.tolist(), "fov": fov, "roll": roll}
        err = np.asarray(want) - project(point, cam, aspect)
        if np.abs(err).max() < 1e-6:
            break
        x, y, _ = basis(cam["pos"], t, roll)
        h = 2 * dist * np.tan(np.radians(fov) / 2)
        t = t - x * err[0] * h * aspect + y * err[1] * h
    return {"pos": np.round(t + dist * d, 4).tolist(), "target": np.round(t, 4).tolist(), "fov": fov, "roll": roll}


# ------------------------------------------------------------------ objects


def hammer_object(at, up, right, scale=HAMMER_SCALE) -> dict:
    """The hammer, its striking end (the head's +X end) at `at`; `right`
    is the way it strikes, `up` the way the handle runs."""
    return {"place": {"up": up, "right": right, "anchor": [2.5, 0, 0], "at": at, "scale": scale},
            "castShadow": True,
            "meshes": [{"mesh": "Hammer", "material": {"map": "Hammer_Color", "normal": "Hammer_Normal",
                                                       "rough": "Hammer_ORM", "metal": "Hammer_ORM",
                                                       "roughness": 1, "metalness": 1}}]}


def nail_object(at, up=(0, 1, 0), right=(1, 0, 0), scale=1.0) -> dict:
    mat = {"map": "Nail_Color", "normal": "Nail_Normal", "rough": "Nail_Roughness", "roughness": 1, "metalness": 0.75}
    return {"place": {"up": list(up), "right": list(right), "anchor": [0, 0, 0], "at": list(at), "scale": scale},
            "castShadow": True,
            "meshes": [{"mesh": "NailHead", "material": mat}, {"mesh": "NailShank", "material": mat}]}


def slab_object(scale_x: float, at=(0, 0, 0), up=(0, 1, 0), right=(1, 0, 0), spot=(0.0, 0.0)) -> dict:
    """The amethyst slab, its top's point `spot` (local x, z; its middle by
    default, as on the bench) at `at`."""
    return {"place": {"up": list(up), "right": list(right), "anchor": [spot[0], 0.21, spot[1]], "at": list(at),
                      "scale": [scale_x, 1, 1]},
            "receiveShadow": True,
            "meshes": [{"mesh": "Slab", "material": {"map": "Slab_Color", "normal": "Slab_Normal",
                                                     "rough": "Slab_Roughness", "roughness": 1, "metalness": 0}}]}


# ------------------------------------------------------------------ shots


def icon_shot(slab_scale: float) -> dict:
    """The icon: the hammer's head coming down on the nail, the slab's far
    edge rising across the lower right, the camera low (12 degrees) and
    rolled, as drawn."""
    nail_scale, exposed = 1.12, 0.62
    top = [0, exposed + NAIL_HEAD * nail_scale, 0]
    el = np.radians(12)
    cam = solve(top, (0.45, 0.66), (0, np.sin(el), np.cos(el)), 6.5, -23, 30, 1.0)
    return {
        "name": "icon", "size": [1024, 1024], "scale": 2, "exposure": 0.85, "envIntensity": 1.0,
        "camera": cam,
        "keys": {"strike": top, "entry": [0, 0, 0]},
        "lights": {
            "hemi": {"sky": [0.55, 0.7, 1.0], "ground": [0.4, 0.25, 0.55], "intensity": 0.7},
            "dir": [{"from": [-2, 6, 1.5], "color": [1.0, 0.97, 0.92], "intensity": 2.0},
                    {"from": [0, 1, 6], "color": [0.85, 0.9, 1.0], "intensity": 0.7},
                    {"from": [4, 2, -5], "color": [0.45, 0.8, 1.0], "intensity": 3.0},
                    {"from": [-5, 1, -3], "color": [0.6, 0.7, 1.0], "intensity": 1.5}],
            "point": [{"at": [0.15, 1.0, 0.5], "color": [1.0, 0.8, 0.35], "intensity": 5, "distance": 2.5}]},
        "objects": {
            # the handle leans a little away from the camera, so the pommel stays in frame
            "hammer": hammer_object([0, top[1] + 0.005, 0], [0.95, 0.15, -0.35], [0.1, -0.99, 0]),
            "nail": nail_object([0, exposed, 0], scale=nail_scale),
            "slab": slab_object(slab_scale),
        },
        "passes": [
            {"name": "slab", "show": ["slab"], "mode": "beauty"},
            {"name": "fg", "show": ["hammer", "nail"], "occlude": ["slab"], "mode": "beauty"},
            {"name": "id", "show": ["hammer", "nail", "slab"], "mode": "id"},
        ],
    }


def _unit(v) -> np.ndarray:
    v = np.asarray(v, float)
    return v / np.linalg.norm(v)


def ray(cam: dict, aspect: float, fx: float, fy: float, depth: float) -> np.ndarray:
    """The point `depth` in front of the camera that lands at (fx, fy)."""
    x, y, z = basis(cam["pos"], cam["target"], cam.get("roll", 0))
    t = np.tan(np.radians(cam["fov"]) / 2)
    return (np.asarray(cam["pos"], float) + depth * (-z + x * (2 * fx - 1) * t * aspect + y * (1 - 2 * fy) * t))


def placed(place: dict, p) -> np.ndarray:
    """Where render.cjs's aimed() puts a local point."""
    up = _unit(place["up"])
    right = np.asarray(place["right"], float)
    right = _unit(right - up * (right @ up))
    fwd = np.cross(right, up)
    m = np.stack([right, up, fwd], -1)
    s = np.asarray(place.get("scale", 1.0), float) * np.ones(3)
    pos = np.asarray(place["at"], float) - m @ (np.asarray(place.get("anchor", [0, 0, 0]), float) * s)
    return m @ (np.asarray(p, float) * s) + pos


HAND_ON_GRIP = 4.7  # where the avatar's fist holds the grip: grip widths up the handle from the head's middle
THUMB_HAMMER = 0.5  # studs per grip width in the thumbnail: the head as long as two avatar heads
THUMB_AVATAR = 0.9
THUMB_YAW = 30.0  # the avatar turned this far toward the hammer


def thumb_shot(slab_scale: float, avatar: dict | None) -> dict:
    """The thumbnail: the avatar on the right reaching out toward the
    camera with the hammer, its head coming down on the nail in the slab at
    the lower left, as drawn; the camera level, the slab and nail tipped
    (the reference's slab rises across the frame)."""
    W, H = 1920, 1080
    aspect = W / H
    cam = {"pos": [0.0, 0.0, 0.0], "target": [0.0, 0.0, -1.0], "fov": 40.0, "roll": 0.0}
    hand = ray(cam, aspect, 0.6, 0.6, 5.4)
    # the head's middle, on the ray where the reference has it, a handle's length from the fist
    v = ray(cam, aspect, 0.335, 0.31, 1.0)
    L = HAND_ON_GRIP * THUMB_HAMMER
    a, b, c = v @ v, -2 * (v @ hand), hand @ hand - L * L
    roots = (-b + np.array([-1, 1]) * np.sqrt(b * b - 4 * a * c)) / (2 * a)
    head = v * roots[np.argmin(np.abs(roots - 5.2))]
    handle = _unit(hand - head)
    n_up = _unit([0.42, 0.9, 0.05])  # the nail's axis: tipped right, its slab's top seen low
    n_up = _unit(n_up - handle * (n_up @ handle))
    strike = head - n_up * 2.5 * THUMB_HAMMER
    strike_gap = 0.06  # the head a hair above the nail: the blow's instant, the nail head in sight
    nail_scale, exposed = 0.8, 0.8
    shank_top = strike - n_up * (NAIL_HEAD * nail_scale + strike_gap)
    entry = shank_top - n_up * exposed
    slab_right = _unit(np.array([1.0, 0, 0]) - n_up * n_up[0])
    objects = {
        "hammer": hammer_object((strike + n_up * 0.004).tolist(), handle.tolist(), (-n_up).tolist(), THUMB_HAMMER),
        "nail": nail_object(shank_top.tolist(), n_up.tolist(), handle.tolist(), nail_scale),
        "slab": slab_object(slab_scale, entry.tolist(), n_up.tolist(), slab_right.tolist(), spot=(1.9, -0.95)),
    }
    keys = {"strike": (strike - n_up * strike_gap).tolist(), "entry": entry.tolist(), "head": head.tolist(), "hand": hand.tolist(),
            "head_top": (head + n_up * 2.5 * THUMB_HAMMER).tolist(),
            "pommel": (head + handle * 7.6 * THUMB_HAMMER).tolist(), "n_up": n_up.tolist(), "handle": handle.tolist()}
    yaw = np.radians(THUMB_YAW)
    if avatar is not None:
        place = {"up": [0, 1, 0], "right": [np.cos(yaw), 0, np.sin(yaw)], "anchor": avatar["anchors"]["hand"],
                 "at": hand.tolist(), "scale": THUMB_AVATAR}
        objects["avatar"] = {"place": place, "castShadow": True, "receiveShadow": True,
                             "meshes": [{"mesh": "Avatar", "avatar": True,
                                         "material": {"map": "Avatar_Color", "normal": "Avatar_Normal",
                                                      "rough": "Avatar_ORM", "metal": "Avatar_ORM",
                                                      "roughness": 1, "metalness": 1, "flat": False}}]}
        keys["face"] = placed(place, avatar["anchors"]["head"]).tolist()
        keys["torso"] = placed(place, [0, 0, 0]).tolist()
    torso = np.asarray(keys.get("torso", hand), float)
    key_dir = _unit([0.45, 0.8, 0.5])
    fg = ["hammer", "nail"] + (["avatar"] if avatar is not None else [])
    return {
        "name": "thumb", "size": [W, H], "scale": 1.5, "exposure": 0.88, "envIntensity": 0.8, "shadows": True,
        "camera": cam,
        "keys": keys,
        "lights": {
            "hemi": {"sky": [0.7, 0.82, 1.0], "ground": [0.6, 0.42, 0.3], "intensity": 0.85},
            "dir": [{"from": (torso + key_dir * 12).tolist(), "target": torso.tolist(), "color": [1.0, 0.94, 0.82],
                     "intensity": 2.6, "shadow": True, "shadowRange": 5, "shadowSoft": 4},
                    {"from": [5, 3, -6], "color": [1.0, 0.86, 0.62], "intensity": 2.4},
                    {"from": [-7, 0.5, 1], "color": [1.0, 0.55, 0.25], "intensity": 1.4},
                    {"from": [0, 0.5, 6], "color": [0.85, 0.9, 1.0], "intensity": 0.5}],
            "point": [{"at": (strike + n_up * 0.3 + np.array([0, 0, 0.6])).tolist(), "color": [1.0, 0.78, 0.38],
                       "intensity": 7, "distance": 3.5}]},
        "objects": objects,
        "passes": [
            {"name": "slab", "show": ["slab"], "mode": "beauty"},
            {"name": "fg", "show": fg, "occlude": ["slab"], "mode": "beauty"},
            {"name": "id", "show": fg + ["slab"], "mode": "id"},
        ],
    }


def main() -> None:
    work = Path(sys.argv[1]).resolve()
    three = Path(sys.argv[2]).resolve()
    meshes = json.loads((work / "meshes.json").read_text())
    slab_scale = meshes["Slab"]["scale"][0]
    avatar = json.loads((work / "avatar.json").read_text()) if (work / "avatar.json").exists() else None
    only = sys.argv[3:]  # shot names to write (all by default)
    shots = [s for s in (icon_shot(slab_scale), thumb_shot(slab_scale, avatar)) if not only or s["name"] in only]
    job = {"three": str(three), "meshes": "meshes.json", "maps": MAPS, "out": "out", "shots": shots}
    if avatar is not None:
        job["avatar"] = "avatar.json"
    (work / "job.json").write_text(json.dumps(job, indent=1))
    print(f"wrote {work / 'job.json'}")


if __name__ == "__main__":
    main()
