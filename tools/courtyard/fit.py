"""The light model bake.py fits to the painted reference, and the corner
colours it bakes from it.

The light reaching a sample (linear RGB) is a sum of terms, each a colour
times what the sample sees of that source:
    zenith, horizon  the open sky, split by height (sky visibility x cos)
    bounce           what blocks the sky, lit itself (blocked x cos)
    sun              a soft sun: sky visibility x cos round its direction
    forge, lanterns  the lamps: visibility x N.L x (1 - d/range)^2
    flat             light from everywhere
A pixel of the reference is then
    (1 - h) x albedo x correction(material) x light  +  h x haze
with h = 1 - exp(-density x distance). The term colours, the haze colour
and the per-material corrections are fitted by least squares (weighted
towards relative error, robust to what does not match); the sun's
direction, its softness and the haze density by searching.

The baked corner colour is correction x grey x light / EXPOSURE, the
grey being the corner's own shade of its material (skin.dress); the few
corners lit brighter than EXPOSURE keep their hue and stop at white. The
game puts the exposure back (ExposureCompensation, in an even light: see
Client.Controllers.CourtyardMesh) and adds the haze with its Atmosphere.
"""

from __future__ import annotations

import json
import subprocess
from pathlib import Path

import numpy as np
from scipy.optimize import nnls

import skin

HERE = Path(__file__).resolve().parent
GAMMA = 2.2
HUE_SHARE = 0.35  # how much of the local corrections' change of hue is kept
MAX_HAZE = 0.006  # the haze the fit may use (the game's Atmosphere adds it)
# the light a corner colour of white stands for: the game brightens the
# courtyard by this much (one stop). Higher would cost more side effects in
# the game (everything that glows is brightened as well); lower, more
# corners too bright to bake (at 2, 3.5% of them, costing 0.1 levels)
EXPOSURE = 2.0
TERMS = ["zenith", "horizon", "bounce", "sun", "forge", "lanterns", "flat"]
# each term's colour (sRGB), read off the reference: a warm sun, a blue
# zenith, a lavender horizon, warm light bounced off timber and paving, the
# forge's and the lanterns' own colours, and the purple of its shadows. The
# fit only chooses how strong each is.
TERM_COLOURS = {
    "zenith": "#a8c4ff", "horizon": "#dcd0f2", "bounce": "#ffcfb0", "sun": "#ffe2b8",
    "forge": "#ff8c40", "lanterns": "#ffb86b", "flat": "#c8b4e6",
}

# what the reference shows that is not the courtyard: the hammer, the bench
# plank and the nail (polygons in reference pixels)
MASKS = [
    [(1030, 40), (1110, 15), (1330, 60), (1345, 120), (1624, 290), (1624, 484), (1530, 484), (1240, 262),
     (1190, 295), (1030, 200)],
    [(430, 330), (1200, 330), (1222, 484), (425, 484)],
    [(768, 250), (838, 250), (838, 392), (768, 392)],
]


def lin(c):
    return np.power(np.clip(c, 0, None), GAMMA)


def hex_lin(h: str) -> np.ndarray:
    return lin(np.array([int(h[i:i + 2], 16) for i in (1, 3, 5)]) / 255)


def srgb(c):
    return np.power(np.clip(c, 0, 1), 1 / GAMMA)


def reference() -> np.ndarray:
    import cv2

    img = cv2.imread(str(HERE / "reference" / "painted.png"))[..., ::-1]
    return lin(img.astype(np.float64) / 255)


def cell_albedo() -> np.ndarray:
    """Each atlas cell's mean colour (linear), inside its padding."""
    import cv2

    atlas = lin(cv2.imread(str(skin.ATLAS))[..., ::-1].astype(np.float64) / 255)
    out = np.zeros((skin.GRID * skin.GRID, 3))
    for k in range(skin.GRID * skin.GRID):
        x0, y0 = skin.cell_origin(k)
        p = skin.PAD
        out[k] = atlas[y0 + p:y0 + skin.CELL - p, x0 + p:x0 + skin.CELL - p].reshape(-1, 3).mean(0)
    return out


def triangle_cells(geo) -> np.ndarray:
    centre = geo.uv.mean(axis=1)
    cx = np.clip(centre[:, 0] * skin.GRID, 0, skin.GRID - 1).astype(int)
    cy = np.clip((1 - centre[:, 1]) * skin.GRID, 0, skin.GRID - 1).astype(int)
    return cx + skin.GRID * cy


def lamp_terms(geo, vis, samples: np.ndarray) -> np.ndarray:
    """(n, 2): the forge's and the lanterns' light at the samples."""
    p, n = geo.sample_p[samples], geo.sample_n[samples]
    out = np.zeros((len(samples), 2))
    for i, light in enumerate(geo.lights):
        d = np.asarray(light["pos"]) - p
        r = np.linalg.norm(d, axis=1)
        ndl = np.clip((n * d).sum(1) / np.maximum(r, 1e-6), 0, None)
        fall = np.clip(1 - r / light["range"], 0, None) ** 2
        out[:, 0 if light["kind"] == "forge" else 1] += vis["lamp"][samples, i] * ndl * fall
    return out


class Terms:
    """Everything but the sun, per sample, and what the sun needs."""

    def __init__(self, geo, vis, samples: np.ndarray):
        d = vis["dirs"]
        self.d = d
        self.samples = samples
        v = vis["sky"][samples]
        self.cos = np.clip(geo.sample_n[samples] @ d.T, 0, None).astype(np.float32)
        self.vc = (v * self.cos).astype(np.float32)  # sky seen x cos
        dw = 4 * np.pi / len(d)
        up = d[:, 1] > 0
        zen = np.where(up, d[:, 1], 0.0)
        hor = np.where(up, 1 - d[:, 1], 0.0)
        out = np.zeros((len(samples), len(TERMS)))
        out[:, 0] = self.vc @ zen * dw
        out[:, 1] = self.vc @ hor * dw
        out[:, 2] = (self.cos.sum(1) - self.vc @ up.astype(float)) * dw
        out[:, 4:6] = lamp_terms(geo, vis, samples)
        out[:, 6] = 1.0
        self.base = out

    def with_sun(self, sun: np.ndarray, sharp: float) -> np.ndarray:
        k = np.exp(sharp * (self.d @ sun - 1))
        k[self.d[:, 1] <= 0] = 0
        out = self.base.copy()
        out[:, 3] = self.vc @ (k / k.sum())
        return out


def pixels(geo, vis, step: int = 1) -> dict:
    """The reference pixels the fit uses, with what they are painted from."""
    import cv2

    tri, bary = vis["tri"], vis["bary"]
    h, w = tri.shape
    ok = tri >= 0
    ok &= ~geo.glow[np.clip(tri, 0, None)]
    mask = np.zeros((h, w), np.uint8)
    for poly in MASKS:
        cv2.fillPoly(mask, [np.array(poly, np.int32)], 1)
    ok &= mask == 0
    # keep away from where objects meet (the reference's outlines, and where
    # the meshes and the painting disagree a little): erode each region of
    # one part and facing
    t = np.clip(tri, 0, None)
    facing = np.round(geo.n[t] * 2).astype(np.int64) + 2
    region = geo.part[t] * 125 + facing[..., 0] * 25 + facing[..., 1] * 5 + facing[..., 2]
    region = np.where(tri >= 0, region, -1)
    edge = np.zeros((h, w), bool)
    r = 3
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            if dx * dx + dy * dy > r * r:
                continue
            shifted = np.roll(np.roll(region, dy, 0), dx, 1)
            edge |= shifted != region
    ok &= ~edge
    ref = reference()
    sub = np.zeros((h, w), bool)
    sub[::step, ::step] = True
    ok &= sub
    ys, xs = np.nonzero(ok)
    t = tri[ys, xs]
    b = bary[ys, xs]
    b = b / np.maximum(b.sum(1, keepdims=True), 1e-6)
    corner = geo.corner[t]
    world = (geo.p[t] * b[..., None]).sum(1)
    import look

    dist = np.linalg.norm(world - look.EYE, axis=1)
    return {"ys": ys, "xs": xs, "tri": t, "bary": b, "corner": corner, "dist": dist, "ref": ref[ys, xs],
            "cell": triangle_cells(geo)[t], "material": geo.material[t], "region": region, "ok": ok}


TILE_PX = 24  # the fit compares averages over squares this big within one region
LUMA = np.array([0.3, 0.59, 0.11])


class Fitter:
    """Compares the model with the reference region by region: the pixels of
    one part, material and facing within one TILE_PX square are averaged on
    both sides, so the fit follows the light and not the places where the
    meshes and the painting disagree by a few pixels."""

    def __init__(self, geo, vis, px: dict):
        self.px = px
        samples, inv = np.unique(px["corner"].ravel(), return_inverse=True)
        self.local = inv.reshape(-1, 3)
        self.terms = Terms(geo, vis, samples)
        # each corner's grey, weighted into the pixel by its barycentric weight
        self.weight = px["bary"] * lin(geo.grey[px["tri"]])
        self.albedo = cell_albedo()[px["cell"]]
        self.ref = px["ref"]
        self.materials = sorted(set(px["material"]))
        self.mat_index = np.array([self.materials.index(m) for m in px["material"]])
        key = np.column_stack([px["region"][px["ys"], px["xs"]], self.mat_index,
                               px["ys"] // TILE_PX, px["xs"] // TILE_PX])
        _, group, count = np.unique(key, axis=0, return_inverse=True, return_counts=True)
        self.group = group.ravel()
        self.count = count.astype(float)
        self.ng = len(count)
        self.mat_g = np.zeros(self.ng, int)
        self.mat_g[self.group] = self.mat_index
        self.ref_g = self.mean(self.ref)
        self.dist_g = self.mean(px["dist"])
        self.rel_g = 1 / (self.ref_g @ LUMA + 0.04)  # towards relative error

    def mean(self, a: np.ndarray) -> np.ndarray:
        """Per-pixel values (P, ...) averaged per group (G, ...)."""
        flat = a.reshape(len(a), -1)
        out = np.stack([np.bincount(self.group, flat[:, k], self.ng) for k in range(flat.shape[1])], 1)
        return (out / self.count[:, None]).reshape((self.ng,) + a.shape[1:])

    def design_px(self, sun, sharp) -> np.ndarray:
        """(P, terms): the light terms at each pixel, before colour."""
        per_sample = self.terms.with_sun(sun, sharp)
        return (per_sample[self.local] * self.weight[..., None]).sum(1)

    def design(self, sun, sharp) -> np.ndarray:
        """(G, terms, 3): per group, the light terms times the albedo."""
        X = self.design_px(sun, sharp)
        return self.mean(X[:, :, None] * self.albedo[:, None, :])

    def haze(self, density: float) -> np.ndarray:
        return 1 - np.exp(-density * self.dist_g)

    def predict(self, XA, theta, haze, density, corr) -> np.ndarray:
        h = self.haze(density)[:, None]
        light = np.einsum("gkc,kc->gc", XA, theta)
        return (1 - h) * corr[self.mat_g] * light + h * haze

    def loss(self, pred) -> float:
        """Mean difference in sRGB levels, area weighted, capped so a few
        regions that don't match can't decide the fit."""
        err = np.abs(srgb(pred) - srgb(self.ref_g)).mean(1) * 255
        return float((np.minimum(err, 40) * self.count).sum() / self.count.sum())

    def solve(self, XA, density, corr, rounds=3):
        """Term colours (terms, 3: each term's fixed colour times the
        strength fitted) and haze colour (3) for fixed sun, density and
        corrections; robust, relative weighting."""
        h = self.haze(density)
        k = XA.shape[1]
        colours = np.array([hex_lin(TERM_COLOURS[name]) for name in TERMS])
        # rows: every group's three channels; columns: term strengths, then
        # the haze colour's channels
        A = np.zeros((self.ng, 3, k + 3))
        A[:, :, :k] = (np.transpose(XA, (0, 2, 1)) * colours.T[None]
                       * ((1 - h)[:, None] * corr[self.mat_g])[:, :, None])
        for c in range(3):
            A[:, c, k + c] = h
        w = np.ones(self.ng)
        for _ in range(rounds):
            sw = np.sqrt(w * self.count) * self.rel_g
            sol = small_nnls((A * sw[:, None, None]).reshape(-1, k + 3), (self.ref_g * sw[:, None]).ravel())
            res = (A @ sol - self.ref_g) * self.rel_g[:, None]
            r = np.linalg.norm(res, axis=1)
            s = 1.4826 * np.median(r) + 1e-6
            w = 1 / (1 + (r / (2 * s)) ** 2)
        theta = sol[:k, None] * colours
        haze = sol[k:]
        return theta, haze, self.loss(self.predict(XA, theta, haze, density, corr))

    def corrections(self, XA, theta, haze, density, strength=2.0):
        """Per material colour multipliers, pulled towards 1."""
        h = self.haze(density)[:, None]
        pred = (1 - h) * np.einsum("gkc,kc->gc", XA, theta)
        target = self.ref_g - h * haze
        w = (self.rel_g ** 2 * self.count)[:, None]
        new = np.ones((len(self.materials), 3))
        for k in range(len(self.materials)):
            m = self.mat_g == k
            n = self.count[m].sum()
            if n < 50:
                continue
            num = (w[m] * pred[m] * target[m]).sum(0)
            den = (w[m] * pred[m] ** 2).sum(0)
            reg = strength * den / np.sqrt(n)  # fewer pixels, nearer 1
            new[k] = np.clip((num + reg) / (den + reg), 0.5, 2.0)
        return new


def small_nnls(A: np.ndarray, b: np.ndarray) -> np.ndarray:
    """Non-negative least squares for a tall A, solved on its small
    Cholesky factor (same minimiser, a few columns instead of every row)."""
    G = A.T @ A
    G += np.eye(len(G)) * (1e-9 * np.trace(G) / len(G) + 1e-12)
    R = np.linalg.cholesky(G).T
    sol, _ = nnls(R, np.linalg.solve(R.T, A.T @ b), maxiter=500)
    return sol


def sun_dir(azimuth: float, elevation: float) -> np.ndarray:
    a, e = np.radians(azimuth), np.radians(elevation)
    return np.array([np.cos(e) * np.sin(a), np.sin(e), np.cos(e) * np.cos(a)])


def fit(geo, vis, work: Path) -> dict:
    px = pixels(geo, vis, step=1)
    f = Fitter(geo, vis, px)
    print(f"fitting {len(f.ref)} pixels in {f.ng} regions, {len(f.terms.samples)} samples, "
          f"{len(f.materials)} materials")
    ones = np.ones((len(f.materials), 3))
    designs: dict = {}

    def score(az, el, sharp, density):
        key = (round(az % 360, 3), round(el, 3), round(sharp, 3))
        if key not in designs:
            designs[key] = f.design(sun_dir(az, el), sharp)
        return f.solve(designs[key], density, ones, rounds=2)[2]

    # the sun and the haze: a coarse search, then finer round the best
    best = None
    for density in (0.0, MAX_HAZE / 2, MAX_HAZE):
        for sharp in (4.0, 10.0, 25.0):
            for az in range(0, 360, 20):
                for el in (10, 25, 40, 55, 70, 85):
                    loss = score(az, el, sharp, density)
                    if best is None or loss < best[0]:
                        best = (loss, az, el, sharp, density)
        designs.clear()
    loss, az, el, sharp, density = best
    for step in (8.0, 4.0, 2.0):
        improved = True
        while improved:
            improved = False
            for daz, de, ds, dd in ((step, 0, 1, 0), (-step, 0, 1, 0), (0, step, 1, 0), (0, -step, 1, 0),
                                    (0, 0, 1.3, 0), (0, 0, 1 / 1.3, 0), (0, 0, 1, 0.001), (0, 0, 1, -0.001)):
                cand = ((az + daz) % 360, float(np.clip(el + de, 3, 88)), float(np.clip(sharp * ds, 2, 60)),
                        float(np.clip(density + dd, 0, MAX_HAZE)))
                closs = score(*cand)
                if closs < loss - 1e-4:
                    loss, (az, el, sharp, density) = closs, cand
                    improved = True
    print(f"sun azimuth {az:.0f} elevation {el:.0f} sharpness {sharp:.1f} haze density {density:.4f}: "
          f"{loss:.2f} levels")
    XA = f.design(sun_dir(az, el), sharp)
    corr = ones
    for _ in range(4):
        theta, haze, loss = f.solve(XA, density, corr)
        corr = f.corrections(XA, theta, haze, density)
    theta, haze, loss = f.solve(XA, density, corr)
    print(f"with material corrections: {loss:.2f} levels")
    unlit = f.mean(f.albedo * f.weight.sum(1)[:, None])
    unlit *= (unlit * f.ref_g * f.count[:, None]).sum(0) / (unlit ** 2 * f.count[:, None]).sum(0)
    unlit_loss = f.loss(unlit)
    print(f"(the textures alone, unlit at their best brightness: {unlit_loss:.2f} levels)")

    corrections = {m: corr[k] for k, m in enumerate(f.materials)}
    sun = sun_dir(az, el)
    light = sample_light(geo, vis, theta, sun, sharp)
    residual = local_residual(geo, px, f, light, corrections, haze, density)
    corners, exposure = bake_corners(geo, light, corrections, residual)
    lighting = {
        "sun": {"direction": [round(float(x), 4) for x in sun], "azimuth": round(az, 1), "elevation": round(el, 1),
                "sharpness": round(sharp, 2)},
        "terms": {name: [round(float(x), 5) for x in theta[k]] for k, name in enumerate(TERMS)},
        "haze": {"density": round(density, 5), "color": [round(float(x), 4) for x in srgb(haze)]},
        "exposure": round(exposure, 4),
        "corrections": {m: [round(float(x), 3) for x in c] for m, c in sorted(corrections.items())},
        "fit": {"model": round(loss, 2), "texturesOnly": round(unlit_loss, 2)},
    }
    return {"corners": corners, "lighting": lighting, "theta": theta, "haze": haze, "density": density,
            "sun": sun, "sharp": sharp, "corrections": corrections, "exposure": exposure}


def sample_light(geo, vis, theta, sun, sharp) -> np.ndarray:
    """The fitted light (linear RGB) at every sample."""
    light = np.zeros((len(geo.sample_p), 3))
    for lo in range(0, len(light), 50000):
        part = np.arange(lo, min(lo + 50000, len(light)))
        light[part] = Terms(geo, vis, part).with_sun(sun, sharp) @ theta
    return light


def corner_units(geo) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """A corner colour is shared by the faces of one material that meet at
    one sample: (unit of every triangle corner (T, 3), each unit's sample,
    each unit's material index)."""
    names, material = np.unique(geo.material, return_inverse=True)
    key = np.clip(geo.corner, 0, None) * len(names) + material[:, None]
    units, inverse = np.unique(key.ravel(), return_inverse=True)
    return inverse.reshape(-1, 3), units // len(names), units % len(names)


def local_residual(geo, px, f, light, corrections, haze, density) -> np.ndarray:
    """Per corner unit, a colour factor that takes the model the rest of the
    way to the reference where the bench camera sees it: the ratio of the
    painted colour to the model's, from the pixels each corner paints (by
    their barycentric weight), shrunk towards 1 where few pixels say so,
    then spread to nearby corners of the same material and facing."""
    from scipy.spatial import cKDTree

    unit, unit_sample, unit_mat = corner_units(geo)
    names = list(np.unique(geo.material))
    corr = np.ones((len(names), 3))
    for k, m in enumerate(names):
        if m in corrections:
            corr[k] = corrections[m]
    t = px["tri"]
    h = (1 - np.exp(-density * px["dist"]))[:, None]
    target = np.clip((px["ref"] - h * haze) / (1 - h), 0, None)
    # each corner's part of the model's pixel colour
    corner_colour = (f.albedo[:, None, :] * px["bary"][..., None] * lin(geo.grey[t])[..., None]
                     * corr[unit_mat[unit[t]]] * light[geo.corner[t]])
    model = corner_colour.sum(1)
    # pixels far off the model are where the meshes and the painting show
    # different things (sky behind a post, a post that isn't painted):
    # they say nothing about the light, so they count for little
    off = np.abs(np.log((target + 0.01) / (model + 0.01))).max(1)
    trust = px["bary"] / (1 + (off / 0.8)[:, None] ** 4)
    u = unit[t]
    n = len(unit_sample)
    ratio = np.ones((n, 3))
    seen = np.bincount(u.ravel(), trust.ravel(), n)
    for _ in range(6):  # multiplicative updates towards the painted colours
        fitted = (corner_colour * ratio[u]).sum(1)
        for c in range(3):
            num = np.bincount(u.ravel(), (trust * target[:, c:c + 1]).ravel(), n)
            den = np.bincount(u.ravel(), (trust * fitted[:, c:c + 1]).ravel(), n)
            ok = den > 1e-9
            ratio[ok, c] *= np.clip(num[ok] / den[ok], 0.7, 1.4)
        ratio = np.clip(ratio, 0.5, 2.0)
    # shrink, then spread over nearby corners in log space. Mostly
    # brightness: a change of hue is damped, since a corner that the
    # painting shows in another colour altogether is usually a place where
    # the meshes and the painting don't line up
    shrink = seen / (seen + 40.0)
    logr = np.log(ratio)
    grey = logr.mean(1, keepdims=True)
    logr = (grey + HUE_SHARE * (logr - grey)) * shrink[:, None]
    visible = np.flatnonzero(seen > 3)
    normal = geo.sample_n
    tree = cKDTree(geo.sample_p[unit_sample[visible]])
    out = np.zeros((n, 3))
    SIGMA, REACH = 1.2, 3.0
    for lo in range(0, n, 100000):
        block = np.arange(lo, min(lo + 100000, n))
        hits = tree.query_ball_point(geo.sample_p[unit_sample[block]], REACH)
        for i, near in zip(block, hits):
            if not near:
                continue
            v = visible[near]
            keep = (unit_mat[v] == unit_mat[i]) & (normal[unit_sample[v]] @ normal[unit_sample[i]] > 0.8)
            if not keep.any():
                continue
            v = v[keep]
            d2 = ((geo.sample_p[unit_sample[v]] - geo.sample_p[unit_sample[i]]) ** 2).sum(1)
            k = np.exp(-d2 / (2 * SIGMA ** 2)) * seen[v]
            out[i] = (k[:, None] * logr[v]).sum(0) / (k.sum() + 2.0)
    print(f"local corrections from {len(visible)} corners the reference shows, "
          f"spread to {int((np.abs(out).sum(1) > 1e-6).sum())}")
    return np.exp(out)


def bake_corners(geo, light, corrections, residual) -> tuple[np.ndarray, float]:
    """Every corner's colour (T, 3, 3) in sRGB, and the exposure it was
    divided by. A corner lit brighter than that keeps its hue at its
    brightest. Glowing parts keep build.finish's shading."""
    import build

    unit, _, unit_mat = corner_units(geo)
    names = list(np.unique(geo.material))
    corr = np.ones((len(names), 3))
    for k, m in enumerate(names):
        if m in corrections:
            corr[k] = corrections[m]
    lit = (light[np.clip(geo.corner, 0, None)] * lin(geo.grey)[..., None] * corr[unit_mat[unit]]
           * residual[unit])
    exposure = EXPOSURE
    lit = lit / exposure
    lit /= np.maximum(lit.max(-1, keepdims=True), 1.0)
    out = srgb(lit).astype(np.float32)
    for k in range(len(geo.names)):
        m = geo.part == k
        if m.any() and geo.glow[m].all():
            _, c = build.finish(geo.p[m], geo.colour[m], "Glow")
            out[m] = c
    return out, exposure


def scene_rows(geo, corners) -> np.ndarray:
    """preview.cjs's per-corner records for the given corner colours."""
    rows = []
    for k, name in enumerate(geo.names):
        m = geo.part == k
        if not m.any():
            continue
        glow = bool(geo.glow[m].all())
        c = corners[m] * geo.glow_colour[name] if glow else corners[m]
        n = np.repeat(geo.n[m][:, None, :], 3, axis=1)
        g = np.full((int(m.sum()), 3, 1), 1.0 if glow else 0.0)
        rows.append(np.concatenate([geo.p[m], n, c, g, geo.uv[m]], axis=2).astype(np.float32))
    return np.concatenate(rows)


def render(geo, corners, work: Path, tag: str, names, baked: dict | None, lights) -> None:
    import cv2
    import look

    (work / f"{tag}.bin").write_bytes(scene_rows(geo, corners).tobytes())
    views = []
    for name in names:
        v = dict(look.VIEWS[name])
        v["file"] = f"{tag}-{name}.png"
        v["eye"] = [float(x) for x in v["eye"]]
        v["look"] = [float(x) for x in v["look"]]
        if baked:
            v["baked"] = baked
        views.append(v)
    job = {"data": f"{tag}.bin", "atlas": str(skin.ATLAS), "lights": lights, "views": views}
    (work / f"{tag}-job.json").write_text(json.dumps(job))
    subprocess.run(["node", str(HERE / "preview.cjs"), str(work / f"{tag}-job.json")], check=True,
                   stdout=subprocess.DEVNULL)
    for v in views:
        if "crop" in v:
            img = cv2.imread(str(work / v["file"]))
            top, hgt = v["crop"]
            cv2.imwrite(str(work / v["file"]), img[top:top + hgt])


def pictures(geo, vis, result: dict, work: Path) -> dict:
    """The baked courtyard drawn by preview.cjs (the textures times the
    corner colours times the exposure, in the fitted haze) from the bench
    and a few other cameras, and, for comparison, the courtyard as it was:
    plain shading lit by the preview's own sun and lamps. Returns how far
    each bench picture is from the reference, in sRGB levels, over the
    pixels the fit uses."""
    import build
    import cv2

    baked = {"exposure": result["exposure"], "haze": [float(x) for x in srgb(result["haze"])],
             "density": result["density"]}
    render(geo, result["corners"], work, "baked", ("bench", "game", "high", "left"), baked, [])
    plain = np.zeros_like(result["corners"])
    for k in range(len(geo.names)):
        m = geo.part == k
        if m.any():
            plain[m] = build.finish(geo.p[m], geo.colour[m], "Glow" if geo.glow[m].all() else "Solid")[1]
    render(geo, plain, work, "before", ("bench",), None, geo.lights)
    ref = cv2.imread(str(HERE / "reference" / "painted.png"))
    before = cv2.imread(str(work / "before-bench.png"))
    after = cv2.imread(str(work / "baked-bench.png"))
    cv2.imwrite(str(work / "compare.png"), np.vstack([ref, before, after]))
    px = pixels(geo, vis)
    ok = px["ok"]
    # by pixel, and by region (TILE_PX squares of one part, material and
    # facing, averaged: the light, without the texture's detail)
    key = np.column_stack([px["region"][ok], np.unique(geo.material[px["tri"]], return_inverse=True)[1],
                           px["ys"] // TILE_PX, px["xs"] // TILE_PX])
    _, group = np.unique(key, axis=0, return_inverse=True)
    group = group.ravel()
    errors = {}
    for name, img in (("before", before), ("baked", after)):
        a, b = img[ok].astype(float), ref[ok].astype(float)
        diff = np.abs(a - b).mean(-1)
        count = np.bincount(group)
        ma = np.stack([np.bincount(group, a[:, k]) for k in range(3)], 1) / count[:, None]
        mb = np.stack([np.bincount(group, b[:, k]) for k in range(3)], 1) / count[:, None]
        regional = (np.abs(ma - mb).mean(1) * count).sum() / count.sum()
        errors[name] = {"pixels": round(float(diff.mean()), 2), "regions": round(float(regional), 2)}
    print(f"bench view against the reference (sRGB levels): {errors}")
    return errors
