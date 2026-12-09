"""Render tris.bin from any camera: view.py tris.bin out.png ex ey ez lx ly lz fov [W H]
(eye and look relative to the nail point, vertical fov in degrees)."""
import sys, numpy as np, cv2, cam, rtris
a = sys.argv
P, N, C, G = rtris.load(a[1])
eye = np.array(list(map(float, a[3:6]))) + np.array(cam.NAIL)
look = np.array(list(map(float, a[6:9]))) + np.array(cam.NAIL)
fov = float(a[9]); W = int(a[10]) if len(a) > 10 else 1280; H = int(a[11]) if len(a) > 11 else 720
fwd = look - eye; fwd /= np.linalg.norm(fwd)
right = np.cross(fwd, [0, 1, 0]); right /= np.linalg.norm(right)
up = np.cross(right, fwd)
f = (H / 2) / np.tan(np.radians(fov / 2))
def project(p):
    q = p - eye
    x, y, z = q @ right, q @ up, q @ fwd
    return np.stack([W / 2 + f * x / z, H / 2 - f * y / z], -1), z
cam.project = project
img, ibuf, _ = rtris.render(P, N, C, G, 0, H, W, sky=(255, 0, 255))
cv2.imwrite(a[2], img)
print('holes', (ibuf < 0).mean())
