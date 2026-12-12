"""How each Meshy boss is set up: its size, which way it faces, where it
glows, and the bones its mesh is cut along (meshy_import.py).

Bones are segments in boss space (studs, +Y up, the boss facing -Z, so its
own right is +X, as in Roblox). Every triangle goes to the nearest bone (`side` keeps a
bone to one half: +1 for x > 0, -1 for x < 0), then the triangles are
smoothed over the mesh so the cuts follow it. A part turns about its bone's
head, the joint with its parent.
"""

from __future__ import annotations

from dataclasses import dataclass, field


@dataclass
class Bone:
    name: str
    parent: str | None
    head: tuple[float, float, float]  # the joint (pivot)
    path: list[tuple[float, float, float]]  # the bone runs from the head through these
    side: int = 0  # +1 / -1: only triangles on that side of x = 0
    reach: float = 1.0  # a bigger reach takes more of the mesh (distances divided by it)


@dataclass
class Spot:
    """A place that may glow (an eye, a core, a mouth), in boss space, with
    its own colour test where given; None keeps the Glow's."""
    at: tuple[float, float, float]
    r: float
    hue: float | None = None
    hue_tol: float | None = None
    sat: float | None = None
    val: float | None = None
    blobs: int | None = None  # keep only this many of the biggest glowing patches in it


@dataclass
class Glow:
    """Texels that glow: near `hue` (0-1) in hue, at least `sat` saturated and
    `val` bright. The Emissive map is that mask; the tint and strength go to
    the SurfaceAppearance."""
    tint: str
    hue: float
    hue_tol: float = 0.06
    sat: float = 0.45
    val: float = 0.7
    strength: float = 2.0
    min_texels: int = 12  # smaller specks are not glow
    spots: list[Spot] = field(default_factory=list)  # when given, only these places glow
    thick: int = 1  # glow narrower than about 2 * thick texels is dropped: no glowing lines


@dataclass
class Rig:
    height: float  # studs, feet to top
    yaw: float = 0.0  # extra turn about Y (degrees) so the boss faces -Z
    glow: Glow | None = None
    bones: list[Bone] = field(default_factory=list)
    chunk_tris: int = 150  # about this many triangles to a chunk when the boss breaks up
    band: float = 0.35  # studs of overlap each side of a joint
    auto_z: bool = True  # bone depths from the mesh (bones drawn on the front view)
    # refining Meshy's maps
    ao: float = 1.0  # how strongly hollows darken
    edge: float = 0.05  # lighter on sharp convex edges (Meshy paints its own)
    edge_width: float = 0.05  # studs
    crease: float = 0.22  # darker in sharp concave creases
    crease_width: float = 0.06
    sharpen: float = 0.0
    detail: float = 0.3  # the cleaned colour's light and dark into the normal map
    # Meshy's paint has a fine dotted, dashed pattern: blurred out (sigma in
    # texels), the larger shapes crisped back up, and clean grain of the
    # material painted in its place: stone, bark (along each limb), metal,
    # crystal or scales; `grain` its strength, `grain_scale` cycles a stud
    descreen: float = 3.0  # texels: Meshy's dotted, dashed paint is finer than this
    recrisp: float = 0.8  # the larger shapes' contrast, put back after the blur
    relief: float = 3.0  # how much the grain raises the normal map
    grain_kind: str = "stone"
    grain: float = 0.14
    grain_scale: float = 5.0
    rough: float = 0.8  # the material's roughness
    rough_mix: float = 0.5  # how far Meshy's roughness is pulled toward it
    metal: float | None = None
    # (hue, hue_tol, sat): colours to quiet down (desaturated, a little darker),
    # e.g. red seams that would read as lava cracks
    calm: tuple[float, float, float] | None = None  # grey texels this metallic (None: keep Meshy's)


def mirror(b: Bone, name: str, parent: str | None) -> Bone:
    """The same bone on the other side (x negated)."""
    fl = lambda v: (-v[0], v[1], v[2])  # noqa: E731
    return Bone(name, parent, fl(b.head), [fl(v) for v in b.path], -b.side, b.reach)


def biped(hips_y: float, chest: list, head: tuple, head_to: tuple, arm: Bone, fist: Bone | None, leg: Bone,
          extra: list[Bone] | None = None, hips_reach: float = 1.0, head_reach: float = 0.8) -> list[Bone]:
    """Hips (the root), chest, head, two arms (and fists), two legs."""
    bones = [
        Bone("hips", None, (0, hips_y, 0), [(0, chest[0][1], 0)], reach=hips_reach),
        Bone("chest", "hips", chest[0], chest[1:]),
        Bone("head", "chest", head, [head_to], reach=head_reach),
        arm, mirror(arm, arm.name.replace("_r", "_l"), "chest"),
    ]
    if fist is not None:
        bones += [fist, mirror(fist, fist.name.replace("_r", "_l"), arm.name.replace("_r", "_l"))]
    bones += [leg, mirror(leg, leg.name.replace("_r", "_l"), "hips")]
    return bones + (extra or [])


def box(y0: float, y1: float, w: float, z: float = 0.0) -> list:
    """A chest bone's path: up the middle and round a box, so the whole
    width of the chest is near it."""
    return [(0, y0, z), (-w, y0 + 0.5, z), (-w, y1, z), (w, y1, z), (w, y0 + 0.5, z), (0, y0, z)]


RIGS: dict[str, Rig] = {
    "golem": Rig(
        height=10.0,
        glow=Glow(tint="#FFB84A", hue=0.11, hue_tol=0.07, sat=0.35, val=0.72, strength=2.5,
                  spots=[Spot((0, 5.25, -2.25), 0.9, blobs=1),  # the core
                         Spot((0.43, 7.21, -1.43), 0.24, sat=0.2, val=0.8, blobs=1),  # the eyes
                         Spot((-0.43, 7.21, -1.43), 0.24, sat=0.2, val=0.8, blobs=1)]),
        bones=biped(
            3.8, box(5.0, 7.4, 1.4), (0, 7.0, -0.6), (0, 8.4, -0.6),
            Bone("arm_r", "chest", (2.2, 7.2, 0), [(3.5, 6.8, 0)], side=1),
            Bone("fist_r", "arm_r", (3.8, 5.3, 0), [(4.3, 2.5, 0)], side=1, reach=1.1),
            Bone("leg_r", "hips", (1.5, 3.6, 0), [(1.7, 0.5, 0)], side=1),
            extra=[Bone("arch", "chest", (2.0, 7.8, 0.2), [(1.7, 9.4, 0.2), (0, 10, 0.2), (-1.7, 9.4, 0.2),
                                                          (-2.0, 7.8, 0.2)], reach=0.6)],
        ),
    ),
    "treant": Rig(
        height=10.0, grain_kind="bark", grain=0.18, grain_scale=5.0,
        glow=Glow(tint="#FFC04A", hue=0.12, hue_tol=0.08, sat=0.4, val=0.78, strength=2.0,
                  spots=[Spot((-0.3, 5.26, -2.8), 0.36, val=0.93, blobs=1),  # the eyes under the brow
                         Spot((0.26, 5.22, -2.74), 0.36, val=0.93, blobs=1),
                         Spot((0, 3.9, -1.85), 0.55, val=0.85, blobs=1)]),  # the heart in the chest
                  # not the yellow flowers
        bones=biped(
            2.2, box(3.5, 5.0, 1.2), (0, 5.3, 0), (0, 8.8, 0),
            Bone("arm_r", "chest", (3.0, 5.2, 0), [(5.0, 4.5, 0), (6.5, 1.5, 0)], side=1, reach=1.4),
            None,
            Bone("leg_r", "hips", (1.0, 2.2, 0), [(1.4, 0.3, 0)], side=1, reach=0.9),
            extra=[Bone("antler_r", "head", (1.8, 8.6, 0), [(3.5, 9.0, 0), (5.5, 9.4, 0)], side=1),
                   Bone("antler_l", "head", (-1.8, 8.6, 0), [(-3.5, 9.0, 0), (-5.5, 9.4, 0)], side=-1)],
            head_reach=1.3,
        ),
    ),
    "guardian": Rig(
        height=10.0,
        glow=Glow(tint="#FF9A3A", hue=0.1, hue_tol=0.06, sat=0.5, val=0.8, strength=2.5),
        metal=0.75, rough=0.45, edge=0.06, grain_kind="metal", grain=0.08, grain_scale=9.0,
        bones=biped(
            3.8, box(5.0, 7.2, 1.2), (0, 7.4, 0), (0, 9.2, 0),
            Bone("arm_r", "chest", (2.2, 7.0, 0), [(3.6, 7.2, 0), (4.6, 5.6, 0)], side=1),
            Bone("fist_r", "arm_r", (4.7, 5.4, 0), [(5.2, 2.6, 0)], side=1),
            Bone("leg_r", "hips", (1.6, 3.6, 0), [(2.0, 0.4, 0)], side=1),
            hips_reach=1.2,
        ),
    ),
    "titan": Rig(
        height=11.0,
        glow=Glow(tint="#FF6A2A", hue=0.07, hue_tol=0.06, sat=0.55, val=0.75, strength=3.0,
                  spots=[Spot((0, 8.3, -2.6), 1.2)]),  # the eyes
        rough=0.3, edge=0.06, calm=(0.02, 0.08, 0.25), grain=0.1, grain_scale=4.0,
        bones=biped(
            3.8, box(5.2, 8.2, 1.4), (0, 8.4, -0.5), (0, 10.4, -0.5),
            Bone("arm_r", "chest", (2.6, 8.0, 0), [(4.2, 8.0, 0), (5.4, 6.6, 0)], side=1),
            Bone("fist_r", "arm_r", (5.6, 6.4, 0), [(6.2, 3.6, 0)], side=1),
            Bone("leg_r", "hips", (2.0, 3.8, 0), [(2.2, 0.4, 0)], side=1),
        ),
    ),
    "serpent": Rig(
        height=10.0,
        glow=Glow(tint="#C77BFF", hue=0.8, hue_tol=0.1, sat=0.2, val=0.85, strength=1.2, min_texels=30,
                  spots=[Spot((0, 6.45, -4.75), 0.85, sat=0.45, blobs=2)]),
        # only the inside of the mouth: Meshy's pale pink patches all over the head and crystals
        # read as random glowing splotches
        rough=0.2, edge=0.05, auto_z=False, grain_kind="crystal", grain=0.06, grain_scale=3.0,
        bones=[
            Bone("coil", None, (0, 1.5, 0), [(3.5, 1.5, -3.5), (5, 1.5, 0), (3.5, 1.5, 3.5), (0, 1.5, 5),
                                            (-3.5, 1.5, 3.5), (-5, 1.5, 0), (-3.5, 1.5, -3.5), (0, 1.5, -4.5)],
                 reach=1.5),
            Bone("neck", "coil", (0, 3.0, 2.0), [(0, 6.0, 1.6)]),
            Bone("neck2", "neck", (0, 6.0, 1.6), [(0, 7.6, 0), (0, 7.2, -2.5)]),
            Bone("head", "neck2", (0, 7.0, -2.5), [(0, 7.0, -5.2)], reach=1.2),
        ],
    ),
    "dragon": Rig(
        height=8.0,
        glow=Glow(tint="#FF8A3A", hue=0.07, hue_tol=0.05, sat=0.55, val=0.85, strength=2.0,
                  spots=[Spot((0.38, 2.53, -8.17), 0.3, hue=0.1, hue_tol=0.5, sat=0.0, val=0.6),  # eyes
                         Spot((-0.42, 2.52, -8.18), 0.3, hue=0.1, hue_tol=0.5, sat=0.0, val=0.6),
                         Spot((0, 1.9, -7.85), 0.55, hue=0.98, hue_tol=0.08, sat=0.3, val=0.6)]),  # the maw
        rough=0.55, auto_z=False, grain_kind="scales", grain=0.14, grain_scale=7.0,
        bones=[
            Bone("body", None, (0, 2.5, -3.0), [(0, 2.5, 0.5)], reach=1.4),
            Bone("neck", "body", (0, 2.8, -4.0), [(0, 3.2, -6.0)]),
            Bone("head", "neck", (0, 3.2, -6.0), [(0, 3.0, -8.8)]),
            Bone("tail", "body", (0, 2.2, 1.0), [(0, 1.8, 4.5)], reach=0.9),
            Bone("tail2", "tail", (0, 1.8, 4.5), [(0, 1.4, 9.5)], reach=0.9),
            Bone("wing_r", "body", (1.5, 4.0, -3.5), [(4.5, 7.0, -4.0), (8.5, 4.0, -4.0), (6.0, 2.5, -4.0)],
                 side=1, reach=1.3),
            Bone("wing_l", "body", (-1.5, 4.0, -3.5), [(-4.5, 7.0, -4.0), (-8.5, 4.0, -4.0), (-6.0, 2.5, -4.0)],
                 side=-1, reach=1.3),
            Bone("arm_r", "body", (2.0, 2.5, -5.0), [(3.2, 0.3, -5.5)], side=1),
            Bone("arm_l", "body", (-2.0, 2.5, -5.0), [(-3.2, 0.3, -5.5)], side=-1),
            Bone("leg_r", "body", (2.0, 2.2, -0.8), [(2.5, 0.3, -1.0)], side=1),
            Bone("leg_l", "body", (-2.0, 2.2, -0.8), [(-2.5, 0.3, -1.0)], side=-1),
        ],
    ),
}
