#!/usr/bin/env python3
"""The thumbnail framed as the top games frame theirs (request: "make a new
thumbnail. reference other popular roblox games and copy their exact
framing"). The framing is Steal a Brainrot's thumbnail's (call: of the 14
most-played games' 28 thumbnails, the one whose layout fits a game about
finds), measured as fractions of the frame and kept; everything in it is
the game's own:

- across the top, centred: the find's odds in big white Fredoka with a dark
  outline and a drop shadow (x 0.14-0.86, y 0.02-0.19);
- on the left, as tall as the avatar: the hero find, a Crown Jewel slab
  (1 in 2,712,000,000, Omnipotent) hovering upright over its shadow in a
  white glow, its name and a rainbow OMNIPOTENT tag over its top
  (x 0.03-0.40, y 0.14-0.97);
- in the middle, further back: the bench's slab lying on the floor with the
  nail standing in it, a Wishfall Sapphire (x 0.46-0.69, up to y 0.70);
- on the right, full length, turned three-quarters toward the hero: the
  smith holding the game hammer up (x 0.69-0.94, y 0.17-0.97);
- behind: the courtyard as max graphics draws it, from the same camera,
  graded brighter and warmer under a clear sky (the reference is bright
  day).

Each item is placed by solving for its box: the camera's pitch and the
avatar's spot so the avatar's box is the reference's; the hero's size and
spot so its box is; the bench slab's spot so its box sits where the
reference's middle figure stands.

    python3 tools/promo/framed.py avatar WORK            # WORK/avatar.json + Avatar maps, posed for this shot
    python3 tools/promo/framed.py job WORK THREE_DIR     # WORK/framed.json; prints the backdrop's camera
    python3 tools/promo/framed.py compose WORK FONTS OUT # OUT/thumbnail_framed.png (1920x1080) and a 768x432 copy

WORK also needs meshes.py's output (meshes.json, Hammer maps), the
backdrop (backdrop.py FBAKE WORK/court framed:<the printed camera>) and the
layers (render.cjs WORK/framed.json). FONTS holds Fredoka.ttf (the game's
lettering, variable) and FredokaOne-Regular.ttf.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "slabs"))
from shots import MAPS, NAIL_HEAD, HAND_ON_GRIP, _unit, basis, placed, ray  # noqa: E402

ROOT = HERE.parents[1]
SLABS = ROOT / "assets" / "maps" / "slabs"

W, H = 1920, 1080
ASPECT = W / H
FOV = 42.0  # a little long, so the avatar's near side isn't stretched
EYE = 5.0  # the camera's height: about the avatar's eyes, looking a little down, as the reference's

HERO = ("Crownjewel", "Crown Jewel", 2_712_000_000)
SECOND = ("Wishfallsapphire", "Wishfall Sapphire", 2_066_000_000)

# the reference's boxes (fractions of the frame: x0, y0, x1, y1)
BOX_TEXT = (0.14, 0.02, 0.86, 0.19)
BOX_NAME = (0.13, 0.22, 0.30, 0.27)
BOX_TAG = (0.15, 0.28, 0.29, 0.33)
BOX_HERO = (0.03, 0.14, 0.40, 0.97)
BOX_SECOND = (0.46, 0.22, 0.69, 0.70)
BOX_AVATAR = (0.69, 0.17, 0.94, 0.97)
HERO_SLAB_TOP = 0.36  # the slab itself under its name and tag, which take the box's top
HERO_SLAB_BOTTOM = 0.90  # its shadow below, to the box's bottom

# ------------------------------------------------------------------ pose
# The avatar's own frame (avatar.py): facing +Z, its right hand on -X.
POSE = {
    # the right arm out to its right and forward, a little down: the hammer held up beside it
    "ARM_R": (-0.7, -0.12, 0.7),
    # the left arm hanging at its side
    "ARM_L": (0.1, -0.99, 0.08),
    # the face turned back toward the camera
    "HEAD_TURN": (18.0, -2.0, -4.0),
}
AVATAR_SCALE = 0.93  # studs per avatar unit: about 5.5 studs tall, a Roblox avatar's height
AVATAR_TURN = 55.0  # degrees its front is turned from +Z toward -X: seen from the camera (which it stands
# right of), three-quarters toward the hero
HAMMER_SCALE = 0.36  # studs per grip width, the icon's
HERO_HOVER = 0.45  # studs between the hero's lowest corner and the floor
HERO_TIP = 16.0  # degrees the hero's face is tipped back from upright
HERO_TURN = 18.0  # degrees it is turned toward the middle


def make_avatar(work: Path) -> None:
    import avatar as A

    A.ARM_R = POSE["ARM_R"]
    A.ARM_L = POSE["ARM_L"]
    A.HEAD_TURN = POSE["HEAD_TURN"]
    sys.argv = ["avatar.py", str(work)]
    A.main()


# ------------------------------------------------------------------ geometry


def look(pitch: float) -> dict:
    p = np.radians(pitch)
    pos = np.array([0.0, EYE, 9.0])
    return {"pos": pos.round(4).tolist(), "target": (pos + [0, -np.tan(p) * 10, -10]).round(4).tolist(), "fov": FOV, "roll": 0.0}


def ground_at(cam: dict, fx: float, fy: float, y: float = 0.0) -> np.ndarray:
    """The point on the plane at height y that lands at (fx, fy)."""
    p0 = np.asarray(cam["pos"], float)
    d = ray(cam, ASPECT, fx, fy, 1.0) - p0
    return p0 + d * (y - p0[1]) / d[1]


def project_all(points, cam: dict) -> np.ndarray:
    """project() for many points at once."""
    x, y, z = basis(cam["pos"], cam["target"], cam.get("roll", 0))
    d = np.asarray(points, float).reshape(-1, 3) - np.asarray(cam["pos"], float)
    t = np.tan(np.radians(cam["fov"]) / 2)
    sx = (d @ x) / -(d @ z) / t / ASPECT
    sy = (d @ y) / -(d @ z) / t
    return np.stack([(sx + 1) / 2, (1 - sy) / 2], -1)


def place_all(place: dict, points) -> np.ndarray:
    """placed() for many points at once."""
    up = _unit(place["up"])
    right = np.asarray(place["right"], float)
    right = _unit(right - up * (right @ up))
    m = np.stack([right, up, np.cross(right, up)], -1)
    s = np.asarray(place.get("scale", 1.0), float) * np.ones(3)
    pos = np.asarray(place["at"], float) - m @ (np.asarray(place.get("anchor", [0, 0, 0]), float) * s)
    return (np.asarray(points, float) * s) @ m.T + pos


def frame_box(points, cam) -> np.ndarray:
    p = project_all(points, cam)
    return np.array([p[:, 0].min(), p[:, 1].min(), p[:, 0].max(), p[:, 1].max()])


def corners(place: dict, size) -> np.ndarray:
    sx, sy, sz = np.asarray(size, float) / 2
    return place_all(place, [[x, y, z] for x in (-sx, sx) for y in (-sy, sy) for z in (-sz, sz)])


def avatar_place(cam: dict, spot: np.ndarray, foot: float) -> dict:
    turn = np.radians(AVATAR_TURN)
    return {"up": [0, 1, 0], "right": [float(np.cos(turn)), 0.0, float(np.sin(turn))], "anchor": [0.0, float(foot), 0.0],
            "at": spot.tolist(), "scale": AVATAR_SCALE}


def fit_avatar(points: np.ndarray, foot: float) -> tuple[dict, dict]:
    """The camera's pitch and the avatar's spot on the floor that put the
    avatar's box where the reference's is: its middle at x 0.815, its
    feet at 0.97 and its head's top at 0.17."""
    want_x = (BOX_AVATAR[0] + BOX_AVATAR[2]) / 2
    best = None
    for pitch in np.arange(4.0, 30.0, 0.25):
        cam = look(pitch)
        fx, fy = want_x, BOX_AVATAR[3] - 0.02
        for _ in range(25):
            spot = ground_at(cam, fx, fy)
            if spot[2] > cam["pos"][2] - 1.0 or fy <= 0.5:
                break
            b = frame_box(place_all(avatar_place(cam, spot, foot), points), cam)
            fx += want_x - (b[0] + b[2]) / 2
            fy += BOX_AVATAR[3] - b[3]
        else:
            err = abs(b[1] - BOX_AVATAR[1]) + abs(b[3] - BOX_AVATAR[3]) + abs((b[0] + b[2]) / 2 - want_x)
            if best is None or err < best[0]:
                best = (err, cam, avatar_place(cam, spot, foot), b)
    return best[1], best[2]


# ------------------------------------------------------------------ objects


def slab_maps(key: str, mat: str) -> dict:
    return {f"{key}_Color": str(SLABS / f"Slab{mat}_Color.png"),
            f"{key}_Normal": str(SLABS / f"Slab{mat}_Normal.png"),
            f"{key}_Roughness": str(SLABS / f"Slab{mat}_Roughness.png")}


def slab_object(key: str, place: dict) -> dict:
    return {"place": place, "castShadow": True, "receiveShadow": True,
            "meshes": [{"mesh": "Slab", "material": {"map": f"{key}_Color", "normal": f"{key}_Normal",
                                                     "rough": f"{key}_Roughness", "roughness": 1, "metalness": 0}}]}


def hero_place(cam: dict, fx: float, fy: float, s: float, slab_scale: float, size) -> dict:
    """The hero upright over the floor point at (fx, fy), its top face
    toward the camera, tipped back and turned toward the middle."""
    base = ground_at(cam, fx, fy)
    to_cam = (np.asarray(cam["pos"]) - base) * [1, 0, 1]
    yaw = np.radians(HERO_TURN)
    c, s_ = np.cos(yaw), np.sin(yaw)
    flat = _unit(to_cam)
    flat = _unit([flat[0] * c + flat[2] * s_, 0, -flat[0] * s_ + flat[2] * c])  # turned toward +X
    tip = np.radians(HERO_TIP)
    face = _unit(flat * np.cos(tip) + np.array([0, np.sin(tip), 0]))
    along = _unit(np.cross([0, 1, 0], face))
    place = {"up": face.tolist(), "right": along.tolist(), "anchor": [0, 0, 0], "at": [0, 0, 0],
             "scale": [slab_scale * s, s, s]}
    low = corners(place, size)[:, 1].min()
    place["at"] = (base * [1, 0, 1] + [0, HERO_HOVER - low, 0]).tolist()
    return place


def fit_hero(cam: dict, slab_scale: float, size) -> dict:
    """The hero's size and spot: its box from x 0.03 to 0.40, its bottom
    at HERO_SLAB_BOTTOM."""
    fx, fy, s = 0.2, 0.9, 1.0
    for _ in range(200):  # half steps: the three are coupled, and full steps overshoot
        place = hero_place(cam, fx, fy, s, slab_scale, size)
        b = frame_box(corners(place, size), cam)
        s *= ((BOX_HERO[2] - BOX_HERO[0]) / (b[2] - b[0])) ** 0.5
        fx += (BOX_HERO[0] - b[0]) * 0.5
        fy += (HERO_SLAB_BOTTOM - b[3]) * 0.5
    return hero_place(cam, fx, fy, s, slab_scale, size)


def second_place(cam: dict, fx: float, fy: float, slab_scale: float) -> dict:
    spot = ground_at(cam, fx, fy)
    return {"up": [0, 1, 0], "right": _unit([1.0, 0, -0.3]).tolist(), "anchor": [0, -0.21, 0], "at": spot.tolist(),
            "scale": [slab_scale, 1, 1]}


def build_job(work: Path, three: Path) -> dict:
    meshes = json.loads((work / "meshes.json").read_text())
    avatar = json.loads((work / "avatar.json").read_text())
    slab_scale = meshes["Slab"]["scale"][0]
    size = np.array(meshes["Slab"]["size"], float)  # the slab mesh's own size (x along, y thick, z across)

    pos = np.array(avatar["Avatar"]["position"], float).reshape(-1, 3)
    foot = float(pos[:, 1].min())
    sample = pos[:: max(1, len(pos) // 1500)]
    # the box is the body's, as the reference's arms hang at its sides: the
    # right arm held out with the hammer reaches past it, toward the middle
    body = sample[sample[:, 0] > -1.05]
    cam, a_place = fit_avatar(body, foot)
    keys: dict = {}
    objects = {"avatar": {"place": a_place, "castShadow": True, "receiveShadow": True,
                          "meshes": [{"mesh": "Avatar", "avatar": True,
                                      "material": {"map": "Avatar_Color", "normal": "Avatar_Normal", "rough": "Avatar_ORM",
                                                   "metal": "Avatar_ORM", "roughness": 1, "metalness": 1, "flat": False}}]}}
    hand = placed(a_place, avatar["anchors"]["hand"])
    keys["face"] = placed(a_place, avatar["anchors"]["head"]).tolist()
    keys["torso"] = placed(a_place, [0, 0, 0]).tolist()
    keys["feet"] = a_place["at"]

    # the hammer held up: the fist on the grip, the head above it leaning
    # out over the bench's slab (the pommel kept off its nail), its
    # striking face toward the hero
    arm = _unit(placed(a_place, avatar["anchors"]["arm"]) - placed(a_place, [0, 0, 0]))
    lean = _unit([-0.75, 1.0, 0.05])
    handle_up = _unit(lean - arm * (lean @ arm) * 0.4)  # most of the way square to the forearm, as a fist holds a grip
    face_dir = np.array([-1.0, 0.0, 0.6])
    strike = _unit(face_dir - handle_up * (face_dir @ handle_up))
    h_place = {"up": (-handle_up).tolist(), "right": strike.tolist(), "anchor": [0.0, HAND_ON_GRIP, 0.0],
               "at": hand.tolist(), "scale": HAMMER_SCALE}
    objects["hammer"] = {"place": h_place, "castShadow": True,
                         "meshes": [{"mesh": "Hammer", "material": {"map": "Hammer_Color", "normal": "Hammer_Normal",
                                                                    "rough": "Hammer_ORM", "metal": "Hammer_ORM",
                                                                    "roughness": 1, "metalness": 1}}]}

    # the hero
    hp = fit_hero(cam, slab_scale, size)
    objects["hero"] = slab_object("Hero", hp)
    hc = corners(hp, size)
    keys["hero_top"] = hc[np.argmax(hc[:, 1])].tolist()
    keys["hero_mid"] = hc.mean(0).tolist()
    keys["hero_floor"] = (hc.mean(0) * [1, 0, 1]).tolist()
    keys["hero_face"] = hp["up"]
    keys["hero_corners"] = hc.tolist()

    # the bench's slab and its nail, the box's bottom at the reference's middle figure's feet
    want_x = (BOX_SECOND[0] + BOX_SECOND[2]) / 2 - 0.025  # a touch left of the box's middle, clear of the hammer's pommel
    fx, fy = want_x, BOX_SECOND[3] - 0.03
    nail_scale, exposed = 1.0, 1.05
    for _ in range(30):
        sp = second_place(cam, fx, fy, slab_scale)
        top = np.asarray(sp["at"]) + [0, size[1], 0]
        b = frame_box(np.vstack([corners(sp, size), [top + [0, exposed + NAIL_HEAD * nail_scale, 0]]]), cam)
        fx += want_x - (b[0] + b[2]) / 2
        fy += BOX_SECOND[3] - b[3]
    objects["second"] = slab_object("Second", sp)
    shank_top = top + [0, exposed, 0]
    mat = {"map": "Nail_Color", "normal": "Nail_Normal", "rough": "Nail_Roughness", "roughness": 1, "metalness": 0.75}
    objects["nail"] = {"place": {"up": [0, 1, 0], "right": sp["right"], "anchor": [0, 0, 0], "at": shank_top.tolist(),
                                 "scale": nail_scale},
                       "castShadow": True,
                       "meshes": [{"mesh": "NailHead", "material": mat}, {"mesh": "NailShank", "material": mat}]}
    keys["nail_top"] = (shank_top + [0, NAIL_HEAD * nail_scale, 0]).tolist()
    keys["second_floor"] = sp["at"]

    keys["boxes"] = {
        "avatar": frame_box(place_all(a_place, sample), cam),
        "body": frame_box(place_all(a_place, body), cam),
        "hero": frame_box(hc, cam),
        "second": frame_box(np.vstack([corners(sp, size), [keys["nail_top"]]]), cam),
        "hammer": frame_box([placed(h_place, [x, y, z]) for x in (-2.5, 2.5) for y in (-1.4, 7.2) for z in (-1.4, 1.4)], cam),
    }
    keys["boxes"] = {k: np.round(v, 3).tolist() for k, v in keys["boxes"].items()}

    sun = np.array([-0.4977, 0.8620, -0.0958])  # the courtyard's sun (tools/courtyard/future.py)
    sun /= np.linalg.norm(sun)
    centre = (np.asarray(keys["torso"]) + np.asarray(keys["hero_mid"])) / 2 * [1, 0, 1]
    shot = {
        "name": "framed", "size": [W, H], "scale": 1.5, "exposure": 1.0, "envIntensity": 0.9, "shadows": True,
        "camera": cam, "keys": keys, "ground": {"y": 0.0, "occlude": True},
        "lights": {
            "hemi": {"sky": [0.8, 0.88, 1.0], "ground": [0.66, 0.54, 0.46], "intensity": 1.15},
            "dir": [{"from": (centre + sun * 16).tolist(), "target": centre.tolist(), "color": [1.0, 0.95, 0.86],
                     "intensity": 2.3, "shadow": True, "shadowRange": 9, "shadowSoft": 10},
                    # a fill from the camera's side, so the faces aren't lost
                    {"from": (np.asarray(cam["pos"]) + [3, 1, 0]).tolist(), "color": [1.0, 0.93, 0.84], "intensity": 1.4},
                    # a warm rim from behind on the right
                    {"from": [9, 5, -9], "color": [1.0, 0.8, 0.55], "intensity": 1.5}]},
        "objects": objects,
        "passes": [
            {"name": "all", "show": list(objects), "mode": "beauty"},
            {"name": "id", "show": list(objects), "mode": "id"},
            {"name": "shadow", "show": list(objects), "mode": "shadow"},
            {"name": "hero", "show": ["hero"], "mode": "id"},  # the hero's outline, for its rim glow
        ],
    }
    maps = {k: v for k, v in MAPS.items() if not k.startswith("Slab_")}
    maps.update(slab_maps("Hero", HERO[0]))
    maps.update(slab_maps("Second", SECOND[0]))
    return {"three": str(three), "meshes": "meshes.json", "avatar": "avatar.json", "maps": maps, "out": "out",
            "shots": [shot]}


def main() -> None:
    what, work = sys.argv[1], Path(sys.argv[2]).resolve()
    if what == "avatar":
        make_avatar(work)
    elif what == "job":
        job = build_job(work, Path(sys.argv[3]).resolve())
        (work / "framed.json").write_text(json.dumps(job, indent=1))
        shot = job["shots"][0]
        cam = shot["camera"]
        print("boxes:", json.dumps(shot["keys"]["boxes"]))
        eye = ",".join(f"{v:.4f}" for v in cam["pos"])
        at = ",".join(f"{v:.4f}" for v in cam["target"])
        print(f"backdrop: framed:{eye}:{at}:{FOV:g}:{W}:{H}")
    elif what == "compose":
        import framed_compose

        framed_compose.compose(work, Path(sys.argv[3]), Path(sys.argv[4]))
    else:
        raise SystemExit(__doc__)


if __name__ == "__main__":
    main()
