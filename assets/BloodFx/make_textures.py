"""Blood textures for SpinetinglerBlood (stylised, greyscale + alpha: the game tints them crimson).

Run:  python assets/BloodFx/make_textures.py   -> writes PNGs next to this file.
No libraries needed (writes PNG with zlib). Shapes are metaball fields; the seeds are fixed so a
re-run gives the same images.
"""
import math
import os
import random
import struct
import zlib

OUT = os.path.dirname(os.path.abspath(__file__))


def write_png(path, w, h, px):
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        for x in range(w):
            r, g, b, a = px[y * w + x]
            raw += bytes((r, g, b, a))

    def chunk(t, d):
        c = struct.pack(">I", len(d)) + t + d
        return c + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)

    data = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
    data += chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(data)


def smooth(e0, e1, x):
    t = min(1.0, max(0.0, (x - e0) / (e1 - e0)))
    return t * t * (3 - 2 * t)


def value_noise(seed, base=5, octaves=3):
    """smooth fractal noise, 0..1 (a few octaves of value noise)"""
    rnd = random.Random(seed)
    layers = []
    for o in range(octaves):
        res = base * (2 ** o)
        layers.append((res, [[rnd.random() for _ in range(res + 2)] for _ in range(res + 2)], 0.5 ** o))
    total = sum(w for _, _, w in layers)

    def n(u, v):  # u, v in 0..1
        out = 0.0
        for res, grid, w in layers:
            x, y = u * res, v * res
            i, j = int(x), int(y)
            fx, fy = x - i, y - j
            fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
            a = grid[j][i] + (grid[j][i + 1] - grid[j][i]) * fx
            b = grid[j + 1][i] + (grid[j + 1][i + 1] - grid[j + 1][i]) * fx
            out += (a + (b - a) * fy) * w
        return out / total

    return n


def render(name, size, balls, seed, rim=0.35, highlight=None, noise_amt=0.18, soft=0.25, wobble=0.3):
    """balls: list of (x, y, r) in 0..1 space (ellipses allowed as (x, y, r, sx, sy, angle))."""
    noise = value_noise(seed)
    noise2 = value_noise(seed + 7, 4, 4)
    px = []
    for py in range(size):
        v = (py + 0.5) / size
        for pxi in range(size):
            u = (pxi + 0.5) / size
            f = 0.0
            for b in balls:
                x, y, r = b[0], b[1], b[2]
                dx, dy = u - x, v - y
                if len(b) > 3:
                    sx, sy, ang = b[3], b[4], b[5]
                    ca, sa = math.cos(ang), math.sin(ang)
                    dx, dy = (dx * ca + dy * sa) / sx, (-dx * sa + dy * ca) / sy
                d2 = dx * dx + dy * dy
                f += r * r / (d2 + 1e-6)
            # a little wobble on the edge so nothing is a perfect circle
            f *= 1 + (noise(u, v) - 0.5) * wobble
            a = smooth(1 - soft, 1 + soft * 0.4, f)
            if a <= 0:
                px.append((0, 0, 0, 0))
                continue
            # darker rim (dried edge), lighter, wetter middle, mottled
            depth = smooth(1, 4, f)
            lum = 1 - rim * (1 - depth)
            lum *= 1 - noise_amt * noise2(u, v)
            if highlight:
                hx, hy, hr = highlight
                hd = math.hypot(u - hx, v - hy)
                lum += 0.35 * (1 - smooth(0, hr, hd)) * depth
            lum = max(0.0, min(1.0, lum))
            g = int(lum * 255)
            px.append((g, g, g, int(a * 255)))
    write_png(os.path.join(OUT, name), size, size, px)
    print("wrote", name)


def satellites(rnd, n, rmin, rmax, dmin, dmax, cx=0.5, cy=0.5):
    out = []
    for _ in range(n):
        ang = rnd.uniform(0, math.tau)
        d = rnd.uniform(dmin, dmax)
        out.append((cx + math.cos(ang) * d, cy + math.sin(ang) * d, rnd.uniform(rmin, rmax)))
    return out


def main():
    # particle droplet: a fat round drop with a wet highlight
    render("drop.png", 64, [(0.5, 0.52, 0.2), (0.46, 0.47, 0.08), (0.56, 0.58, 0.07)], 1, rim=0.45,
           highlight=(0.4, 0.4, 0.12), noise_amt=0.05, soft=0.2)

    # particle streak: a long tear (drawn upward; the emitter squashes it along its velocity)
    render("streak.png", 64, [(0.5, 0.3 + i * 0.05, 0.035 + i * 0.006) for i in range(9)], 2, rim=0.3,
           highlight=(0.47, 0.62, 0.08), noise_amt=0.05, soft=0.3)

    # particle mist: a soft lumpy puff
    rnd = random.Random(3)
    render("mist.png", 128, [(0.5, 0.5, 0.17)] + satellites(rnd, 14, 0.05, 0.1, 0.08, 0.26), 3, rim=0.6,
           noise_amt=0.45, soft=0.85)

    # pool: one big body with lobes, a few drops round it
    rnd = random.Random(4)
    balls = [(0.5, 0.5, 0.2)] + satellites(rnd, 9, 0.07, 0.12, 0.12, 0.22)
    balls += satellites(rnd, 7, 0.012, 0.025, 0.36, 0.45)
    render("pool.png", 256, balls, 4, rim=0.5, highlight=(0.42, 0.4, 0.2), noise_amt=0.25, soft=0.08, wobble=0.2)

    # splatters: a small middle, radial streaks and flung drops (two takes)
    for k, seed in ((1, 5), (2, 6)):
        rnd = random.Random(seed)
        balls = [(0.5, 0.5, 0.09)] + satellites(rnd, 6, 0.03, 0.06, 0.04, 0.1)
        for _ in range(9):
            ang = rnd.uniform(0, math.tau)
            d = rnd.uniform(0.18, 0.3)
            balls.append((0.5 + math.cos(ang) * d, 0.5 + math.sin(ang) * d, 0.02, 3.2, 0.7, ang))
        balls += satellites(rnd, 22, 0.006, 0.018, 0.25, 0.47)
        render("splat%d.png" % k, 256, balls, seed, rim=0.45, noise_amt=0.2, soft=0.1, wobble=0.15)

    # smear: a drag mark along X, streaky and thin
    rnd = random.Random(7)
    balls = []
    for i in range(14):
        x = 0.1 + i * 0.06
        balls.append((x, 0.5 + rnd.uniform(-0.05, 0.05), 0.1 - abs(i - 4) * 0.007, 1.6, 0.9, 0.0))
    render("smear.png", 128, balls, 7, rim=0.2, noise_amt=0.6, soft=0.35, wobble=0.6)


if __name__ == "__main__":
    main()
