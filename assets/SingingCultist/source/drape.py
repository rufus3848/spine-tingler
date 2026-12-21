"""The Watcher's cloth solver (../../WatcherDemon/source/drape.c) in numba: position-based dynamics on a grid over a distance field."""
import numpy as np
from numba import njit


@njit(cache=True, fastmath=True)
def _sdf(d, lo, h, x, y, z):
    u = min(max((x - lo[0]) / h, 0.0), d.shape[0] - 1.001); v = min(max((y - lo[1]) / h, 0.0), d.shape[1] - 1.001); w = min(max((z - lo[2]) / h, 0.0), d.shape[2] - 1.001)
    i, j, k = int(u), int(v), int(w); u -= i; v -= j; w -= k
    a = (d[i, j, k] * (1 - u) + d[i + 1, j, k] * u) * (1 - v) + (d[i, j + 1, k] * (1 - u) + d[i + 1, j + 1, k] * u) * v
    b = (d[i, j, k + 1] * (1 - u) + d[i + 1, j, k + 1] * u) * (1 - v) + (d[i, j + 1, k + 1] * (1 - u) + d[i + 1, j + 1, k + 1] * u) * v
    return a * (1 - w) + b * w


@njit(cache=True, fastmath=True)
def _run(P, w, ca, cb, cl, ck, d, lo, h, thick, grav, damp, steps, iters, floor):
    n = len(P); V = np.zeros_like(P); O = P.copy(); dt = 1 / 60.0; e = h * 0.7
    for s in range(steps):
        O[:] = P
        for i in range(n):
            if w[i] > 0:
                V[i, 2] -= grav * dt
                for q in range(3):
                    V[i, q] *= damp; P[i, q] += V[i, q] * dt * w[i]
        for it in range(iters):
            for k in range(len(ca)):
                a, b = ca[k], cb[k]; ws = w[a] + w[b]
                if ws <= 0:
                    continue
                x, y, z = P[b, 0] - P[a, 0], P[b, 1] - P[a, 1], P[b, 2] - P[a, 2]; l = np.sqrt(x * x + y * y + z * z) + 1e-9; kk = ck[k]
                if kk < 0:  # (bending: it only resists being folded up)
                    if l >= cl[k]:
                        continue
                    kk = -kk
                g = kk * (l - cl[k]) / l / ws; ga = g * w[a]; gb = g * w[b]
                P[a, 0] += x * ga; P[a, 1] += y * ga; P[a, 2] += z * ga; P[b, 0] -= x * gb; P[b, 1] -= y * gb; P[b, 2] -= z * gb
            for i in range(n):
                if w[i] <= 0:
                    continue
                if P[i, 2] < floor:
                    P[i, 2] = floor; P[i, 0] += (O[i, 0] - P[i, 0]) * 0.3; P[i, 1] += (O[i, 1] - P[i, 1]) * 0.3
                x, y, z = P[i, 0], P[i, 1], P[i, 2]; r = _sdf(d, lo, h, x, y, z) - thick
                if r >= 0:
                    continue
                gx = _sdf(d, lo, h, x + e, y, z) - _sdf(d, lo, h, x - e, y, z); gy = _sdf(d, lo, h, x, y + e, z) - _sdf(d, lo, h, x, y - e, z); gz = _sdf(d, lo, h, x, y, z + e) - _sdf(d, lo, h, x, y, z - e)
                l = np.sqrt(gx * gx + gy * gy + gz * gz) + 1e-9; P[i, 0] -= r * gx / l; P[i, 1] -= r * gy / l; P[i, 2] -= r * gz / l
                for q in range(3):
                    P[i, q] += (O[i, q] - P[i, q]) * 0.12  # (and it drags)
        for i in range(n):
            for q in range(3):
                V[i, q] = (P[i, q] - O[i, q]) / dt


def solve(P, w, closed, gu, gv, bend, body, thick=0.04, grav=9.0, damp=0.985, steps=220, iters=14, floor=0.03):
    """P (rows, cols, 3), w (rows, cols) 0 = pinned. gu, gv = how much too big it is cut, round and down"""
    nr, nc = P.shape[:2]; I = np.arange(nr * nc).reshape(nr, nc); C = []
    def add(a, b, g, k):
        C.append((a.ravel(), b.ravel(), np.full(a.size, g), np.full(a.size, k, float)))
    c1 = (I, np.roll(I, -1, 1)) if closed else (I[:, :-1], I[:, 1:]); c2 = (I, np.roll(I, -2, 1)) if closed else (I[:, :-2], I[:, 2:])
    add(*c1, gu, 1.0); add(I[:-1], I[1:], gv, 1.0); add(c1[0][:-1], c1[1][1:], (gu + gv) / 2, 0.35); add(c1[0][1:], c1[1][:-1], (gu + gv) / 2, 0.35); add(*c2, gu, -bend); add(I[:-2], I[2:], gv, -bend)
    a, b, g, k = (np.concatenate(x) for x in zip(*C)); Q = P.reshape(-1, 3).astype(np.float64).copy(); l = np.linalg.norm(Q[a] - Q[b], axis=1) * g; o = np.random.default_rng(1).permutation(len(a))
    _run(Q, w.ravel().astype(np.float64), a[o], b[o], l[o], k[o], body.d.astype(np.float64), np.asarray(body.lo, float), float(body.h), float(thick), float(grav), float(damp), steps, iters, float(floor))
    return Q.reshape(nr, nc, 3)
