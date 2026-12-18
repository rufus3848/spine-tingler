"""Tileable PBR textures for the extraction overhaul (numpy only). Writes ../textures/<Name>_{color,normal,orm}.jpg
and the sign atlas. Every map tiles, so meshes are box-projected at a fixed texel density."""
import numpy as np, os, sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "textures")
N = 1024
rng = np.random.default_rng(7)

def fbm(beta, lo=1, hi=512, ax=1.0, ay=1.0, seed=None):
    r = np.random.default_rng(seed) if seed is not None else rng
    f = np.fft.fft2(r.standard_normal((N, N)))
    ky, kx = np.meshgrid(np.fft.fftfreq(N) * N * ay, np.fft.fftfreq(N) * N * ax, indexing="ij")
    k = np.hypot(kx, ky); k[0, 0] = 1
    f = f * k ** (-beta / 2) * ((k >= lo) & (k <= hi))
    f[0, 0] = 0
    x = np.real(np.fft.ifft2(f))
    return (x - x.mean()) / x.std()

def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
def mix(a, b, t): return a + (b - a) * t[..., None]
def col(*c): return np.array(c, float) / 255
def solid(c): return np.broadcast_to(c, (N, N, 3)).copy()
def normal(h, s):
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * s; dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * s
    n = np.stack([-dx, dy, np.ones_like(h)], -1)
    return n / np.linalg.norm(n, axis=-1, keepdims=True) * .5 + .5
def save(name, c, h, s, r, m=None, size=1024):
    def w(a, k, g=False):
        im = Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8))
        if size != N: im = im.resize((size, size), Image.LANCZOS)
        im.save(f"{OUT}/{name}_{k}.jpg", quality=88)
    w(c, "color"); w(normal(h, s), "normal"); w(np.stack([np.ones((N, N)), np.clip(r, 0, 1), np.clip(m, 0, 1) if m is not None else np.zeros((N, N))], -1), "orm")

def cracks(scale, width, seed):
    a = fbm(2.4, 2, 90, seed=seed); b = fbm(2.0, scale, 200, seed=seed + 1)
    return 1 - ss(0, width, np.abs(a + .25 * b))

def rust_iron():
    a, b, g = fbm(2.6, 2), fbm(1.6, 8), fbm(.6, 60)
    c = mix(solid(col(38, 33, 31)), col(80, 46, 30), ss(-.6, .9, a + .5 * b))
    c = mix(c, col(118, 70, 42), ss(.9, 2.2, b + .4 * a) * .8)
    c = mix(c, col(16, 13, 13), ss(1.0, 2.4, -a - .3 * b) * .8)
    c *= (1 + .10 * g)[..., None]
    rust = ss(-.4, .8, a + .5 * b)
    save("RustIron", c, b * .5 + g * .35, 1.5, .55 + .35 * rust + .04 * g, .8 * (1 - rust) + .1)

def rust_paint():
    a, b, g = fbm(2.5, 2), fbm(1.7, 10), fbm(.6, 60)
    streak = fbm(2.0, 2, ax=1.0, ay=.08)  # runs down the panel
    peel = ss(.35, .5, a * .8 + b * .45 + .35 * streak)
    paint = mix(solid(col(58, 68, 58)), col(80, 84, 66), ss(-1, 1.4, fbm(2.2, 2)))
    paint = mix(paint, col(44, 34, 26), ss(.2, 2, streak) * .6)
    rust = mix(solid(col(74, 38, 22)), col(106, 62, 38), ss(-.5, 1.4, b))
    rust = mix(rust, col(28, 20, 18), ss(.8, 2, -b))
    c = mix(paint, None or rust, peel) if False else paint + (rust - paint) * peel[..., None]
    edge = ss(.22, .36, a * .8 + b * .45 + .35 * streak) - peel
    c = mix(c, col(150, 146, 120), np.clip(edge, 0, 1) * .45)  # the lifted lip of the flakes
    scr = ss(2.6, 3.2, np.abs(fbm(.4, 30, ax=.06, ay=1.0)))
    c = mix(c, col(120, 112, 100), scr * .4)
    c *= (1 + .06 * g)[..., None]
    h = (1 - peel) * 1.6 + b * .18 + g * .12
    save("RustPaint", c, h, 1.6, .5 + .4 * peel + .04 * g, .25 + .35 * peel * ss(0, 1, -b))

def stone_blocks():
    h = np.zeros((N, N)); tone = np.zeros((N, N)); rows = 6
    edge = fbm(2.0, 4) * 7; yy, xx = np.mgrid[0:N, 0:N]
    H = N / rows
    mort = np.zeros((N, N))
    for r in range(rows):
        cols = 3 + (r % 2); W = N / cols; off = (r * .37 % 1) * W
        y = ((yy + edge) % N); inr = (y >= r * H) & (y < (r + 1) * H)
        x = (xx + off + np.roll(edge, 300, 1)) % N
        ci = (x // W).astype(int)
        d = np.minimum(np.minimum(x % W, W - x % W), np.minimum(y - r * H, (r + 1) * H - y))
        t = rng.uniform(-1, 1, cols); k = rng.uniform(.7, 1.1, cols)
        tone[inr] = t[ci][inr]
        h[inr] = (ss(3, 26, d) * k[ci])[inr]; mort[inr] = (1 - ss(4, 12, d))[inr]
    a, b, g = fbm(2.4, 2), fbm(1.6, 10), fbm(.6, 60); cr = cracks(8, .05, 41)
    c = mix(solid(col(84, 78, 70)), col(112, 102, 86), ss(-1, 1, tone))
    c = mix(c, col(48, 44, 40), ss(0, 1.8, a) * .7); c = mix(c, col(46, 52, 38), ss(.9, 2, -a + .5 * b) * .55)
    c = mix(c, col(26, 23, 21), mort * .85); c = mix(c, col(22, 20, 18), cr * .8)
    c *= (1 + .09 * g)[..., None]
    save("StoneBlock", c, h * 5 + b * .8 + g * .35 - cr * 2, .7, .86 + .05 * g - .2 * ss(1, 2, a))

def concrete():
    a, b, g = fbm(2.5, 2), fbm(1.6, 10), fbm(.6, 60); cr = cracks(10, .045, 11)
    pit = ss(1.7, 2.3, fbm(1.2, 20, 120))
    c = mix(solid(col(74, 71, 66)), col(98, 93, 84), ss(-1, 1.5, b))
    c = mix(c, col(36, 33, 31), ss(-.1, 1.7, a) * .75); c = mix(c, col(84, 52, 32), ss(1.2, 2.4, -a) * .5)
    c = mix(c, col(20, 18, 17), np.clip(cr + pit * .6, 0, 1) * .8); c *= (1 + .08 * g)[..., None]
    save("Concrete", c, b * .5 + g * .3 - cr * 2.4 - pit * 1.4, 1.2, .9 - .35 * ss(.6, 1.8, a) + .04 * g)

def wood():
    grain = fbm(1.9, 2, ax=1.0, ay=.05); fine = fbm(1.0, 30, ax=1.0, ay=.04); a, b = fbm(2.5, 2), fbm(1.6, 10)
    x = np.mgrid[0:N, 0:N][1]; W = N / 5; d = np.minimum(x % W, W - x % W) + fbm(1.8, 6, ax=.2, ay=1) * 1.6
    gap = 1 - ss(3, 9, d); ci = (x // W).astype(int); t = rng.uniform(-1, 1, 5)[ci]
    c = mix(solid(col(58, 42, 30)), col(92, 70, 50), ss(-1.3, 1.5, grain + .5 * t))
    c = mix(c, col(34, 25, 19), ss(.2, 1.8, fine) * .7); c = mix(c, col(26, 24, 20), ss(.3, 2, a) * .75)
    c = mix(c, col(62, 64, 48), ss(1.1, 2.2, -a + .3 * b) * .5); c = mix(c, col(8, 7, 6), gap * .95)
    split = ss(1.9, 2.5, fine + .4 * grain); c = mix(c, col(14, 10, 8), split * .8)
    save("RottenWood", c, grain * .5 + fine * .5 - gap * 6 - split * 2, .9, .86 - .25 * ss(.5, 2, a) + .03 * b)

def tomb_stone():
    a, b, g = fbm(2.6, 2), fbm(1.7, 8), fbm(.6, 60); cr = cracks(9, .035, 77)
    c = mix(solid(col(120, 111, 94)), col(150, 139, 116), ss(-1, 1.4, b))
    c = mix(c, col(62, 55, 46), ss(-.1, 1.8, a) * .75); c = mix(c, col(70, 74, 52), ss(1, 2.1, -a + .5 * b) * .6)
    c = mix(c, col(40, 35, 30), cr * .8); c *= (1 + .08 * g)[..., None]
    save("TombStone", c, b * .6 + g * .4 - cr * 2.2, 1.2, .9 + .04 * g)

def gold():
    a, b, g = fbm(2.4, 2), fbm(1.5, 12), fbm(.6, 60)
    c = mix(solid(col(206, 152, 62)), col(236, 190, 96), ss(-1, 1.4, b))
    c = mix(c, col(84, 54, 26), ss(.1, 1.6, a) * .75); c = mix(c, col(40, 28, 18), ss(1.2, 2.4, a + .4 * b) * .7)
    save("OldGold", c, b * .35 + g * .2, 1.0, .3 + .4 * ss(0, 1.6, a) + .03 * g, 1 - .6 * ss(.2, 1.6, a), 512)

def fossil():
    a, b, g = fbm(2.4, 2), fbm(1.6, 12), fbm(.6, 60); cr = cracks(12, .05, 91)
    c = mix(solid(col(126, 94, 62)), col(176, 146, 104), ss(-1, 1.3, b))
    c = mix(c, col(66, 44, 30), ss(0, 1.7, a) * .75); c = mix(c, col(34, 22, 16), cr * .85); c *= (1 + .08 * g)[..., None]
    save("Fossil", c, b * .6 + g * .35 - cr * 2, 1.2, .68 + .15 * ss(0, 1, a) + .04 * g, None, 512)

# ---- signs: one atlas, cells in 0..1 (u from the left, v from the top), see SIGNS in lib.py
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
def signs():
    im = Image.new("RGB", (1024, 1024), (40, 36, 32)); d = ImageDraw.Draw(im)
    def ft(s): return ImageFont.truetype(FONT, s)
    def plate(x, y, w, h, bg, lines, fg):
        d.rectangle([x, y, x + w - 1, y + h - 1], fill=bg); d.rectangle([x + 8, y + 8, x + w - 9, y + h - 9], outline=fg, width=5)
        tot = sum(s * 1.15 for _, s in lines); cy = y + (h - tot) / 2
        for t, s in lines:
            f = ft(s)
            while d.textlength(t, font=f) > w - 44: s -= 2; f = ft(s)
            d.text((x + w / 2, cy + s * .58), t, font=f, fill=fg, anchor="mm"); cy += s * 1.15
    yel, blk, red, wht = (176, 136, 34), (22, 20, 18), (120, 26, 20), (182, 172, 150)
    for i in range(-2, 34):  # hazard strip, tiles in u
        d.polygon([(i * 64, 128), (i * 64 + 32, 128), (i * 64 + 96, 0), (i * 64 + 64, 0)], fill=yel)
    plate(0, 128, 512, 256, yel, [("DANGER", 84), ("KEEP CLEAR OF GATES", 34)], blk)
    plate(512, 128, 512, 256, red, [("LIFT No 3", 72), ("SURFACE - DEPTHS", 34)], wht)
    plate(0, 384, 512, 256, wht, [("MAX LOAD 1200 KG", 40), ("ALL HANDS ABOARD", 36), ("BEFORE ASCENT", 36)], blk)
    plate(512, 384, 512, 256, yel, [("ORE", 110), ("INTAKE", 50)], blk)
    plate(0, 640, 512, 192, wht, [("RECOVERY CHUTE", 46), ("PLACE GOODS - PRESS", 34)], blk)
    plate(512, 640, 512, 192, red, [("QUOTA NOT MET", 46), ("NO ASCENT", 46)], wht)
    # gauge face
    d.rectangle([0, 832, 191, 1023], fill=blk); d.ellipse([4, 836, 187, 1019], fill=(168, 156, 126), outline=(60, 50, 40), width=8)
    import math
    for k in range(11):
        a = math.radians(210 - k * 24); cx, cy = 96, 928
        d.line([cx + 62 * math.cos(a), cy - 62 * math.sin(a), cx + 80 * math.cos(a), cy - 80 * math.sin(a)], fill=red if k > 7 else blk, width=5)
    d.text((96, 966), "DEPTH", font=ft(22), fill=blk, anchor="mm")
    plate(192, 832, 320, 192, (30, 28, 26), [("UP", 60), ("DOWN", 60)], wht)
    plate(512, 832, 512, 192, blk, [("THEY STOPPED SENDING", 36), ("ANYONE BACK DOWN", 36)], wht)
    c = np.asarray(im).astype(float) / 255
    a, b, g = fbm(2.4, 2), fbm(1.6, 10), fbm(.6, 60); wear = ss(.75, 1.1, a * .8 + b * .6)
    c = mix(c, col(84, 44, 24), wear); c = mix(c, col(30, 24, 20), ss(0, 2, -a) * .5); c *= (1 + .08 * g)[..., None]
    save("Signs", c, -wear * 1.2 + b * .2, 1.2, .55 + .35 * wear, .3 * np.ones((N, N)))

if __name__ == "__main__":
    for f in (rust_iron, rust_paint, stone_blocks, concrete, wood, tomb_stone, gold, fossil, signs): f()
