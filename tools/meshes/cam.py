"""Camera of the reference strip (1624x484): level, looking down -Z, horizon
row CY, focal F px. World: station origin at (0,0,0), nail point (0,2.42,0)."""
import numpy as np
F = 1009.0
CX, CY = 812.0, 196.0
NAIL = np.array([0.0, 2.42, 0.0])
EYE = NAIL + np.array([0.0, 2.27, 12.1])

def project(P):
    P = np.asarray(P, float)
    d = EYE[2] - P[..., 2]
    u = CX + F * (P[..., 0] - EYE[0]) / d
    v = CY - F * (P[..., 1] - EYE[1]) / d
    return np.stack([u, v], -1), d

def ray(u, v):
    """Direction (not normalised, z = -1) through strip pixel (u, v)."""
    return np.stack([(np.asarray(u, float) - CX) / F, -(np.asarray(v, float) - CY) / F, -np.ones_like(np.asarray(u, float))], -1)

def at_depth(u, v, d):
    return EYE + ray(u, v) * np.asarray(d, float)[..., None]

def on_plane(u, v, n, c):
    """Point on the plane n.P = c seen at (u, v)."""
    r = ray(u, v); n = np.asarray(n, float)
    t = (c - EYE @ n) / (r @ n)
    return EYE + r * t[..., None]
