"""Rasterise the courtyard triangles (tris.bin from meshdump.luau) from the
fitted camera. Usage: rtris.py tris.bin out.png [top bottom]  (strip rows)."""
import sys, numpy as np, cv2, cam
def load(path):
    raw = np.fromfile(path, np.uint8)
    rec = 85
    n = len(raw) // rec
    raw = raw[:n * rec].reshape(n, rec)
    f = raw[:, :84].copy().view(np.float32).reshape(n, 21)
    return f[:, :9].reshape(n, 3, 3), f[:, 9:12], f[:, 12:21].reshape(n, 3, 3), raw[:, 84]

def render(P, N, Ccol, G, top=0, bottom=484, W=1624, sky=(235, 205, 170), flat=None):
    H = bottom - top
    uv, d = cam.project(P.reshape(-1, 3))
    uv = uv.reshape(-1, 3, 2); d = d.reshape(-1, 3)
    uv[..., 1] -= top
    zbuf = np.full((H, W), np.inf, np.float32)
    ibuf = np.full((H, W), -1, np.int32)
    cbuf = np.zeros((H, W, 3), np.float32)
    L = np.array([-0.45, 0.82, 0.35]); L /= np.linalg.norm(L)
    order = np.argsort(-d.mean(1))
    for t in order:
        if (d[t] <= 0.05).any():
            continue
        a, b, c = uv[t]
        x0 = int(max(np.floor(min(a[0], b[0], c[0])), 0)); x1 = int(min(np.ceil(max(a[0], b[0], c[0])), W - 1))
        y0 = int(max(np.floor(min(a[1], b[1], c[1])), 0)); y1 = int(min(np.ceil(max(a[1], b[1], c[1])), H - 1))
        if x0 > x1 or y0 > y1:
            continue
        xs, ys = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        den = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
        if abs(den) < 1e-12:
            continue
        w0 = ((b[1] - c[1]) * (xs - c[0]) + (c[0] - b[0]) * (ys - c[1])) / den
        w1 = ((c[1] - a[1]) * (xs - c[0]) + (a[0] - c[0]) * (ys - c[1])) / den
        w2 = 1 - w0 - w1
        inside = (w0 >= -1e-6) & (w1 >= -1e-6) & (w2 >= -1e-6)
        if not inside.any():
            continue
        invd = w0 / d[t, 0] + w1 / d[t, 1] + w2 / d[t, 2]
        z = 1 / invd
        sub = zbuf[y0:y1 + 1, x0:x1 + 1]
        upd = inside & (z < sub)
        sub[upd] = z[upd]
        ibuf[y0:y1 + 1, x0:x1 + 1][upd] = t
        # perspective-correct corner weights for Gouraud colour
        wz = np.stack([w0 / d[t, 0], w1 / d[t, 1], w2 / d[t, 2]], -1) * z[..., None]
        cbuf[y0:y1 + 1, x0:x1 + 1][upd] = (wz[upd][:, :, None] * Ccol[t][None]).sum(1)
    img = np.empty((H, W, 3), np.float32); img[:] = np.array(sky, np.float32) / 255
    hit = ibuf >= 0
    lam = np.clip(N @ L, 0, 1)
    shade = (0.62 + 0.45 * lam) if flat is None else np.full(len(N), flat)
    img[hit] = (cbuf[hit] * shade[ibuf[hit]][:, None])[:, ::-1]  # RGB -> BGR
    return (np.clip(img, 0, 1) * 255).astype(np.uint8), ibuf, N

if __name__ == '__main__':
    P, N, Cc, G = load(sys.argv[1])
    top = int(sys.argv[3]) if len(sys.argv) > 3 else 0
    bottom = int(sys.argv[4]) if len(sys.argv) > 4 else 484
    img, ibuf, _ = render(P, N, Cc, G, top, bottom, flat=1.0 if '--flat' in sys.argv else None)
    cv2.imwrite(sys.argv[2], img)
    np.save(sys.argv[2].replace('.png', '_ids.npy'), ibuf)
    print('rendered', len(P), 'triangles')
