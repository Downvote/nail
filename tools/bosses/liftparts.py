"""A boss built from lift.py's mesh: the facets traced off the sheet's clay
render, grouped into rig parts and closed into solids.

lift.py gives the side of the boss the sheet's camera sees: every facet a
flat polygon bounded by the sheet's white lines (tools/bosses/lift/<id>.npz).
Here

1. each facet goes to a rig part by outlines drawn over the clay crop (in
   the crop's pixels; where outlines overlap the earlier one wins);
2. each part is closed: its seen side is mirrored behind it, along the
   camera's rays, about the plane through its outline (so the back is the
   front's shape again, and from the sheet's camera it is hidden exactly),
   and its outline is walled from the front to the back;
3. small glowing insets (eyes, a core) are laid onto the surface where
   outlines mark them, as plates a hair in front of it;
4. the boss is turned so the sheet's camera looks along +Z: the game shows
   it from the side the sheet drew.

Every facet keeps its own chart (it is flat), so the texture's texels lie
on the facets as the lines cut them.
"""

from __future__ import annotations

import json
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

import rig
from charts import Chart
from rig import Boss

HERE = Path(__file__).resolve().parent
LIFTED = HERE / "lift"


@dataclass
class PartSpec:
    name: str
    parent: str | None
    pivot: tuple[float, float]  # crop pixels
    outline: list  # crop pixels, any winding
    grain: tuple = (1.0, 0.0, 0.0)
    deep: float | None = None  # this part's own Spec.deep (thin wings, banners: small)


@dataclass
class Inset:
    """A glowing plate laid onto a part where `outline` (crop pixels) is."""

    part: str
    outline: list
    region: int
    lift: float = 0.02  # studs in front of the surface


@dataclass
class Spec:
    parts: list[PartSpec]
    regions: dict[int, list] = field(default_factory=dict)  # region -> outlines whose facets it paints
    insets: list[Inset] = field(default_factory=list)
    base: int = 0  # the region of everything else
    thin: float = 0.25  # least thickness of a part, studs
    deep: float = 0.7  # a part at its thickest, at least, times its smaller side as seen
    upright: bool = True  # undo a lean of the body (the depth model's tilt)
    body: tuple = ("chest", "hips", "head", "leg_l", "leg_r")  # what must stand upright


class Camera:
    def __init__(self, cam: dict) -> None:
        c = dict(cam)
        self.W, self.H, self.k = c.pop("W"), c.pop("H"), c.pop("k")
        self.target = np.asarray(c.pop("target"), float)
        self.cam = c
        az, el = np.radians(c["az"]), np.radians(c["el"])
        self.eye = self.target + c["dist"] * np.array([np.sin(az) * np.cos(el), np.sin(el), -np.cos(az) * np.cos(el)])
        f = self.target - self.eye
        self.f = f / np.linalg.norm(f)
        r = np.cross(self.f, [0, 1, 0])
        self.r = r / np.linalg.norm(r)
        self.u = np.cross(self.r, self.f)
        self.s = 0.5 * self.H * self.k / np.tan(np.radians(c["fov"]) / 2)

    def ab(self, P):
        """Image coordinates of the rays through points: (a, b) with the
        ray = f + a r + b u, and the depth along f."""
        Q = np.asarray(P, float) - self.eye
        z = Q @ self.f
        return np.stack([(Q @ self.r) / z, (Q @ self.u) / z], -1), z

    def pixel_ab(self, xy):
        """(a, b) of crop pixels."""
        xy = np.asarray(xy, float) * self.k
        return np.stack([(xy[..., 0] - self.W * self.k / 2 - self.cam["dx"] * self.k) / self.s,
                         -(xy[..., 1] - self.H * self.k / 2 - self.cam["dy"] * self.k) / self.s], -1)

    def point(self, ab, z):
        ab = np.asarray(ab, float)
        ray = self.f + ab[..., 0:1] * self.r + ab[..., 1:2] * self.u
        return self.eye + np.asarray(z, float)[..., None] * ray


def load(bid: str) -> dict:
    d = np.load(LIFTED / f"{bid}.npz", allow_pickle=False)
    out = {k: d[k] for k in d.files}
    out["camera"] = json.loads(str(d["camera"]))
    return out


def _inside(points: np.ndarray, poly) -> np.ndarray:
    poly = np.asarray(poly, float)
    x, y = points[:, 0:1], points[:, 1:2]
    a, b = poly[None, :, :], np.roll(poly, -1, 0)[None, :, :]
    cond = (a[..., 1] > y) != (b[..., 1] > y)
    xi = a[..., 0] + (y - a[..., 1]) * (b[..., 0] - a[..., 0]) / np.where(b[..., 1] == a[..., 1], 1e-12,
                                                                         b[..., 1] - a[..., 1])
    return (np.sum(cond & (x < xi), axis=1) % 2) == 1


def facet_owner(labels: np.ndarray, k: float, outlines: list, strict: bool = False) -> np.ndarray:
    """Per facet, the index of the outline holding most of its pixels (the
    earliest when it holds at least half), -1 for none; if `strict`, only
    an outline holding at least half of it."""
    nlab = int(labels.max()) + 1
    ys, xs = np.nonzero(labels >= 0)
    lab = labels[ys, xs]
    pts = np.column_stack([xs + 0.5, ys + 0.5]) / k
    count = np.zeros((len(outlines), nlab))
    for j, poly in enumerate(outlines):
        inn = _inside(pts, poly)
        count[j] = np.bincount(lab[inn], minlength=nlab)
    area = np.maximum(np.bincount(lab, minlength=nlab), 1)
    owner = np.full(nlab, -1)
    for i in range(nlab):
        frac = count[:, i] / area[i]
        half = np.nonzero(frac >= 0.5)[0]
        if len(half):
            owner[i] = half[0]
        elif frac.max() > 0 and not strict:
            owner[i] = int(np.argmax(frac))
    return owner


def _key(P: np.ndarray) -> np.ndarray:
    return np.round(P / 1e-4).astype(np.int64)


def open_edges(tris: np.ndarray):
    """Edges (a, b as 3D points) used by one triangle only, in the
    triangle's winding."""
    K = _key(tris)
    count: dict = {}
    first: dict = {}
    for t in range(len(tris)):
        for i, j in ((0, 1), (1, 2), (2, 0)):
            a, b = tuple(K[t, i]), tuple(K[t, j])
            e = (a, b) if a < b else (b, a)
            count[e] = count.get(e, 0) + 1
            first.setdefault(e, (t, i, j))
    out = []
    for e, n in count.items():
        if n == 1:
            t, i, j = first[e]
            out.append((tris[t, i], tris[t, j], tris[t, 3 - i - j]))
    return out


def _plane_chart(tris: np.ndarray, tag: int) -> Chart:
    """Triangles laid flat on their best plane (fine for flat or nearly flat
    pieces)."""
    P = tris.reshape(-1, 3)
    c = P.mean(0)
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]).sum(0)
    if np.linalg.norm(n) < 1e-12:
        n = np.array([0.0, 0.0, 1.0])
    n = n / np.linalg.norm(n)
    u = np.cross(n, [0.0, 1.0, 0.0]) if abs(n[1]) < 0.9 else np.cross(n, [1.0, 0.0, 0.0])
    u /= np.linalg.norm(u)
    v = np.cross(n, u)
    q = np.stack([(tris - c) @ u, (tris - c) @ v], -1)
    fn = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    fn /= np.maximum(np.linalg.norm(fn, axis=1, keepdims=True), 1e-12)
    return Chart(tris.copy(), q, tag, np.repeat(fn[:, None], 3, 1))


def _strip_chart(quads: list, tag: int) -> Chart:
    """Wall quads (front a, front b, back b, back a) laid out side by side,
    unrolled along the front edge."""
    ps, qs = [], []
    u = 0.0
    for A, B, Bb, Ab in quads:
        w = float(np.linalg.norm(B - A))
        ha, hb = float(np.linalg.norm(Ab - A)), float(np.linalg.norm(Bb - B))
        qa, qb, qbb, qab = (u, 0.0), (u + w, 0.0), (u + w, hb), (u, ha)
        ps += [[A, B, Bb], [A, Bb, Ab]]
        qs += [[qa, qb, qbb], [qa, qbb, qab]]
        u += w
    P, Q = np.array(ps), np.array(qs)
    fn = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0])
    fn /= np.maximum(np.linalg.norm(fn, axis=1, keepdims=True), 1e-12)
    return Chart(P, Q, tag, np.repeat(fn[:, None], 3, 1))


def solidify(groups: list[tuple[np.ndarray, int]], cam: Camera, thin: float, deep: float = 0.0,
             base: int | None = None):
    """A part's seen side (groups of triangles, each one chart, with its
    tag) closed: mirrored behind about the plane through its outline, along
    the rays, and walled round. The back and the walls take tag `base`
    (default: the first group's). Returns charts."""
    tris = np.concatenate([t for t, _ in groups])
    base = groups[0][1] if base is None else base
    edges = open_edges(tris)
    charts = []
    if not edges:
        return [_plane_chart(t, g) for t, g in groups]
    E = np.array([[a, b] for a, b, _ in edges])
    ab_e, z_e = cam.ab(E.reshape(-1, 3))
    # the plane through the outline: depth affine in (a, b), robustly
    X = np.column_stack([np.ones(len(z_e)), ab_e])
    w = np.ones(len(z_e))
    for _ in range(4):
        coef, *_ = np.linalg.lstsq(X * w[:, None], z_e * w, rcond=None)
        r = z_e - X @ coef
        s = 1.4826 * np.median(np.abs(r)) + 1e-6
        w = 1.0 / np.maximum(1.0, np.abs(r) / (2 * s))
    # no thinner, at its thickest, than `deep` times its smaller side
    ab_f, z_f = cam.ab(tris.reshape(-1, 3))
    zm_f = np.column_stack([np.ones(len(z_f)), ab_f]) @ coef
    span = np.ptp(tris.reshape(-1, 3) @ np.stack([cam.r, cam.u], 1), axis=0)
    want = deep * float(span.min())
    have = float(np.max(2 * (zm_f - z_f)))
    if want > have:
        coef = coef + np.array([(want - have) / 2, 0.0, 0.0])

    def back(P):
        ab, z = cam.ab(P.reshape(-1, 3))
        zm = np.column_stack([np.ones(len(z)), ab]) @ coef
        t = np.maximum(2 * (zm - z), thin)
        return cam.point(ab, z + t).reshape(P.shape)

    for t, g in groups:
        charts.append(_plane_chart(t, g))
        b = back(t)[:, ::-1]  # mirrored: wound the other way round
        charts.append(_plane_chart(b, base))
    # the walls: each open edge (a -> b, as its triangle winds) to its back,
    # run along the outline into strips that bend little
    K = {}
    for j, (a, b, c) in enumerate(edges):
        K.setdefault(tuple(_key(np.asarray(a)[None])[0]), []).append(j)
    used = np.zeros(len(edges), bool)
    for start in range(len(edges)):
        if used[start]:
            continue
        run, j = [], start
        while j is not None and not used[j]:
            used[j] = True
            run.append(j)
            nxt = K.get(tuple(_key(np.asarray(edges[j][1])[None])[0]), [])
            j = next((x for x in nxt if not used[x]), None)
        quads, length, prev = [], 0.0, None
        for j in run:
            a, b, c = edges[j]
            A, B = np.array(a), np.array(b)
            Ab, Bb = back(A[None])[0], back(B[None])[0]
            out = np.cross(B - A, Ab - A)
            if out @ ((A + B) / 2 - np.asarray(c)) < 0:
                # the quad faces in: walk it the other way
                quad = (B, A, Ab, Bb)
            else:
                quad = (A, B, Bb, Ab)
            d = (B - A) / max(np.linalg.norm(B - A), 1e-12)
            if quads and (length > 5.0 or (prev is not None and d @ prev < 0.5)):
                charts.append(_strip_chart(quads, base))
                quads, length = [], 0.0
            quads.append(quad)
            length += float(np.linalg.norm(B - A))
            prev = d
        if quads:
            charts.append(_strip_chart(quads, base))
    return charts


def raycast(P0: np.ndarray, D: np.ndarray, tris: np.ndarray) -> np.ndarray:
    """Distance along each ray (P0 + t D) to the nearest triangle (inf if
    none)."""
    v0, e1, e2 = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    out = np.full(len(P0), np.inf)
    for i, (o, d) in enumerate(zip(P0, D)):
        p = np.cross(d, e2)
        det = np.einsum("ij,ij->i", e1, p)
        ok = np.abs(det) > 1e-12
        inv = np.where(ok, 1.0 / np.where(ok, det, 1.0), 0.0)
        tv = o - v0
        u = np.einsum("ij,ij->i", tv, p) * inv
        q = np.cross(tv, e1)
        v = (q @ d) * inv
        t = np.einsum("ij,ij->i", e2, q) * inv
        hit = ok & (u >= 0) & (v >= 0) & (u + v <= 1) & (t > 0)
        if hit.any():
            out[i] = t[hit].min()
    return out


def inset_charts(ins: Inset, front: np.ndarray, cam: Camera, tag: int) -> list:
    """The inset's outline triangulated, laid on the front surface along
    the rays and lifted toward the camera by `ins.lift`."""
    import triangle as tr

    poly = np.asarray(ins.outline, float)
    n = len(poly)
    t = tr.triangulate({"vertices": poly, "segments": np.array([(i, (i + 1) % n) for i in range(n)])}, "pq20")
    V, T = t["vertices"], t["triangles"]
    ab = cam.pixel_ab(V)
    D = cam.f + ab[:, 0:1] * cam.r + ab[:, 1:2] * cam.u
    hit = raycast(np.repeat(cam.eye[None], len(V), 0), D, front)
    if not np.isfinite(hit).any():
        return []
    hit = np.where(np.isfinite(hit), hit, np.nanmedian(np.where(np.isfinite(hit), hit, np.nan)))
    P = cam.eye + D * (hit - ins.lift)[:, None]
    tris = P[T]
    nrm = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    flip = np.sum(nrm * (cam.eye - tris.mean(1)), 1) < 0
    tris[flip] = tris[flip][:, ::-1]
    return [_plane_chart(tris, tag)]


def build(bid: str, spec: Spec, regions: dict, glow: str, seed: int = 1, size: int = 1024) -> Boss:
    d = load(bid)
    cam = Camera(d["camera"])
    tris, chart, labels = d["tris"].astype(float), d["chart"], d["labels"]
    nlab = int(labels.max()) + 1
    owner = facet_owner(labels, cam.k, [p.outline for p in spec.parts])
    # facets outside every outline go to the nearest owned facet's part
    if (owner < 0).any():
        cy = np.array([np.mean(np.nonzero(labels == i)[0]) for i in range(nlab)])
        cx = np.array([np.mean(np.nonzero(labels == i)[1]) for i in range(nlab)])
        own = np.nonzero(owner >= 0)[0]
        for i in np.nonzero(owner < 0)[0]:
            j = own[np.argmin((cx[own] - cx[i]) ** 2 + (cy[own] - cy[i]) ** 2)]
            owner[i] = owner[j]
    region_of = np.full(nlab, spec.base)
    for r, outlines in spec.regions.items():
        o = facet_owner(labels, cam.k, outlines, strict=True)
        region_of[o >= 0] = r

    b = Boss(bid, regions=regions, glow=glow, seed=seed, size=size)
    # the turn that puts the sheet's camera on the -Z side looking along +Z
    az = np.radians(cam.cam["az"])
    R = np.array([[np.cos(az), 0, np.sin(az)], [0, 1, 0], [-np.sin(az), 0, np.cos(az)]])
    pieces: dict[int, list] = {j: [] for j in range(len(spec.parts))}
    for i in range(nlab):
        sel = chart == i
        if sel.any():
            pieces[owner[i]].append((tris[sel], rig.tag(int(region_of[i]))))
    # lift.py's skirts (the steps between facets) are left out: every open
    # edge of a part is walled back to its mirrored side instead

    all_charts = {}
    pivots = {}
    for j, ps in enumerate(spec.parts):
        if not pieces[j]:
            continue
        front = np.concatenate([t for t, _ in pieces[j]])
        charts = solidify(pieces[j], cam, spec.thin, spec.deep if ps.deep is None else ps.deep, rig.tag(spec.base))
        for ins in spec.insets:
            if ins.part == ps.name:
                charts += inset_charts(ins, front, cam, rig.tag(ins.region))
        # the pivot: its pixel, at the middle of the part's depth there
        ab = cam.pixel_ab(np.array(ps.pivot, float))
        D = cam.f + ab[0] * cam.r + ab[1] * cam.u
        allp = np.concatenate([c.p for c in charts])
        _, z = cam.ab(allp.reshape(-1, 3))
        hit = raycast(cam.eye[None], D[None], front)[0]
        zmid = (np.percentile(z, 50) if not np.isfinite(hit) else
                0.5 * (hit + np.percentile(z, 90)))
        pivots[ps.name] = cam.eye + D * zmid
        all_charts[ps.name] = charts

    # turn everything about the boss's middle so the sheet's view is the
    # game's (and, if `upright`, so its body stands straight), then stand
    # it on y = 0, centred on x and z
    if spec.upright:
        body = [c.p.reshape(-1, 3) for name in spec.body if name in all_charts for c in all_charts[name]]
        if body:
            q = np.concatenate(body) @ R.T
            A = np.column_stack([np.ones(len(q)), q[:, 1]])
            slope = np.linalg.lstsq(A, q[:, 2], rcond=None)[0][1]
            th = np.arctan(slope)
            # rotate about X by -th: z' = z cos - y sin ... removes the slope
            Rx = np.array([[1, 0, 0], [0, np.cos(th), np.sin(th)], [0, -np.sin(th), np.cos(th)]])
            R = Rx @ R
            print(f"  {bid}: stood upright, {np.degrees(th):.1f} degrees of lean undone")
    allp = np.concatenate([c.p.reshape(-1, 3) for cs in all_charts.values() for c in cs]) @ R.T
    shift = -np.array([(allp[:, 0].min() + allp[:, 0].max()) / 2, allp[:, 1].min(),
                       (allp[:, 2].min() + allp[:, 2].max()) / 2])
    order, done = [], set()
    while len(order) < len(spec.parts):  # parents before children
        for ps in spec.parts:
            if ps.name not in done and (ps.parent is None or ps.parent in done):
                order.append(ps)
                done.add(ps.name)
    for ps in order:
        if ps.name not in all_charts:
            b.part(ps.name, ps.parent, pivot=pivots.get(ps.name, np.zeros(3)) @ R.T + shift, grain=ps.grain)
            continue
        part = b.part(ps.name, ps.parent, pivot=pivots[ps.name] @ R.T + shift, grain=ps.grain)
        for c in all_charts[ps.name]:
            part.mesh.charts.append(Chart(c.p @ R.T + shift, c.q, c.tag, c.vn @ R.T))
    return b


def review(b: Boss, out: Path, size: int = 640) -> None:
    """Clay renders of the built boss from the front, three-quarter, side
    and back, each part its own tint, lines where parts meet."""
    import sys

    sys.path.insert(0, str(HERE))
    import fit
    from fit import clay, raster
    from PIL import Image

    tris = np.concatenate([c.p for p in b.parts for c in p.mesh.charts])
    pid = np.concatenate([np.full(len(c.p), i) for i, p in enumerate(b.parts) for c in p.mesh.charts])
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    normals = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    lo, hi = tris.reshape(-1, 3).min(0), tris.reshape(-1, 3).max(0)
    target = (lo + hi) / 2
    radius = max(hi - lo) / 2 * 1.08
    rng = np.random.default_rng(5)
    tint = rng.uniform(0.75, 1.15, (len(b.parts), 3))
    views = []
    for az, el in ((0, 10), (40, 15), (90, 5), (180, 10)):
        a, e = np.radians(az), np.radians(el)
        dist = radius / np.tan(np.radians(12)) * 1.1
        eye = target + dist * np.array([np.sin(a) * np.cos(e), np.sin(e), -np.cos(a) * np.cos(e)])
        f = (target - eye) / dist
        r = np.cross(f, [0, 1, 0])
        r /= np.linalg.norm(r)
        u = np.cross(r, f)
        fit.LIGHT = (-f + 0.8 * u + 0.3 * r) / np.linalg.norm(-f + 0.8 * u + 0.3 * r)
        s = 0.5 * size / np.tan(np.radians(12))
        Q = tris - eye
        cz = Q @ f
        sx = size / 2 + s * (Q @ r) / cz
        sy = size / 2 - s * (Q @ u) / cz
        front = np.sum(normals * (eye - tris.mean(1)), 1) > 0
        tid, zbuf = raster(sx[front], sy[front], cz[front], size, size)
        keep = np.nonzero(front)[0]
        tid = np.where(tid >= 0, keep[np.maximum(tid, 0)], -1)
        img, _ = clay(tid, zbuf, normals, pid)
        hit = tid >= 0
        img[hit] = np.clip(img[hit] * tint[pid[tid[hit]]], 0, 1)
        views.append(Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8)))
    board = Image.new("RGB", (size * 2, size * 2))
    for i, v in enumerate(views):
        board.paste(v, ((i % 2) * size, (i // 2) * size))
    board.save(out)
