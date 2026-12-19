# Texture helpers for the Stone Maze kit (runs inside Blender's Python: numpy only, no cv2).
# Every array is indexed [row, col] with row 0 at the BOTTOM of the image (Blender's pixel order),
# so a texture painted here lines up with UV v = row / height.
import numpy as np


def rng(seed):
    return np.random.default_rng(seed)


def smooth(t):
    return t * t * (3 - 2 * t)


def value_noise(h, w, cy, cx, seed, tile=False):
    """Bilinear value noise with cy x cx cells. tile=True wraps (seamless)."""
    r = rng(seed)
    g = r.random((cy + 1, cx + 1)).astype(np.float32)
    if tile:
        g[-1, :] = g[0, :]
        g[:, -1] = g[:, 0]
    ys = (np.arange(h) + 0.5) / h * cy
    xs = (np.arange(w) + 0.5) / w * cx
    y0 = np.floor(ys).astype(int)
    x0 = np.floor(xs).astype(int)
    fy = smooth(ys - y0)[:, None]
    fx = smooth(xs - x0)[None, :]
    a = g[y0][:, x0]
    b = g[y0][:, x0 + 1]
    c = g[y0 + 1][:, x0]
    d = g[y0 + 1][:, x0 + 1]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def fbm(h, w, cells, seed, octaves=5, gain=0.5, tile=False, aspect=1.0):
    """Fractal noise in -0.5..0.5. cells = cells across the height; aspect stretches X."""
    out = np.zeros((h, w), np.float32)
    amp, tot = 1.0, 0.0
    for o in range(octaves):
        cy = max(1, int(round(cells * 2 ** o)))
        cx = max(1, int(round(cells * 2 ** o * aspect * w / h)))
        if cy * 2 > h or cx * 2 > w:
            break
        out += amp * value_noise(h, w, cy, cx, seed * 31 + o, tile)
        tot += amp
        amp *= gain
    return out / tot - 0.5


def box_blur(a, r, wrap=False):
    """Three box passes along each axis ~ a gaussian of sigma ~ r."""
    r = int(max(1, r))
    out = a.astype(np.float32)
    for axis in (0, 1):
        for _ in range(3):
            pad = np.pad(out, [(r + 1, r)] * 1 + [(0, 0)] if axis == 0 else [(0, 0), (r + 1, r)], mode="wrap" if wrap else "edge")
            c = np.cumsum(pad, axis=axis)
            if axis == 0:
                out = (c[2 * r + 1:, :] - c[:-2 * r - 1, :]) / (2 * r + 1)
            else:
                out = (c[:, 2 * r + 1:] - c[:, :-2 * r - 1]) / (2 * r + 1)
    return out


def normal_map(height, px_per_unit_x, px_per_unit_y, strength=1.0, wrap=False):
    """Tangent-space normal map (OpenGL, +Y up) from a height field in studs."""
    hp = np.pad(height, 1, mode="wrap" if wrap else "edge")
    dx = (hp[1:-1, 2:] - hp[1:-1, :-2]) * 0.5 * px_per_unit_x
    dy = (hp[2:, 1:-1] - hp[:-2, 1:-1]) * 0.5 * px_per_unit_y
    n = np.dstack([-dx * strength, -dy * strength, np.ones_like(dx)])
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    return n * 0.5 + 0.5


def mix(a, b, t):
    t = np.asarray(t, np.float32)
    if t.ndim == 2:
        t = t[..., None]
    return a + (np.asarray(b, np.float32) - a) * t


def srgb(*c):
    return np.array(c, np.float32) / 255.0


def stamp_line(field, pts, radius, value, mode="min"):
    """Draws a soft line through pts (pixel coords x, y) into field (in place)."""
    h, w = field.shape
    for (x0, y0), (x1, y1) in zip(pts[:-1], pts[1:]):
        n = int(max(abs(x1 - x0), abs(y1 - y0)) / max(radius * 0.5, 0.5)) + 1
        for k in range(n + 1):
            t = k / n
            cx, cy = x0 + (x1 - x0) * t, y0 + (y1 - y0) * t
            xa, xb = int(max(0, cx - radius - 1)), int(min(w, cx + radius + 2))
            ya, yb = int(max(0, cy - radius - 1)), int(min(h, cy + radius + 2))
            if xa >= xb or ya >= yb:
                continue
            yy, xx = np.mgrid[ya:yb, xa:xb]
            d = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) / max(radius, 0.5)
            f = np.clip(1 - d, 0, 1)
            if mode == "min":
                field[ya:yb, xa:xb] = np.minimum(field[ya:yb, xa:xb], value + (1 - f) * 10)
            else:
                field[ya:yb, xa:xb] = np.maximum(field[ya:yb, xa:xb], f * value)


def crack_path(r, x, y, length, step, wander):
    """A wandering crack from (x, y): list of points (pixels)."""
    pts = [(x, y)]
    a = r.uniform(0, 2 * np.pi)
    for _ in range(int(length / step)):
        a += r.normal(0, wander)
        x += np.cos(a) * step
        y += np.sin(a) * step
        pts.append((x, y))
    return pts
