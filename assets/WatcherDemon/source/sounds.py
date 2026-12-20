"""Every sound of both creatures, synthesised from nothing: `python3 sounds.py`. Writes ../sounds/*.ogg (44.1 kHz mono: they are
played in 3D). A voice here is a vocal-fold pulse train with jitter and subharmonics, pushed through moving formants (the throat),
roughened, layered, then put in a cave with a convolution reverb."""
import numpy as np, os, subprocess
from scipy.signal import fftconvolve, butter, sosfilt, lfilter
from scipy.io import wavfile
SR = 44100; OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "sounds"); os.makedirs(OUT, exist_ok=True)
R = np.random.default_rng(11); TAU = 2 * np.pi
n_ = lambda s: int(s * SR); T = lambda s: np.arange(n_(s)) / SR
def noise(s): return R.standard_normal(n_(s))
def band(x, lo, hi, o=2): return sosfilt(butter(o, [max(lo, 15), min(hi, 20000)], "band", fs=SR, output="sos"), x)
def low(x, f, o=2): return sosfilt(butter(o, f, "low", fs=SR, output="sos"), x)
def high(x, f, o=2): return sosfilt(butter(o, f, "high", fs=SR, output="sos"), x)
def env(s, *k): return np.interp(T(s), [a for a, _ in k], [b for _, b in k])
def slow(s, hz, seed=None):
    """a smooth random wander, -1..1"""
    r = np.random.default_rng(seed) if seed is not None else R; m = int(s * hz) + 4; return np.interp(np.arange(n_(s)) / n_(s) * (m - 2), np.arange(m), r.uniform(-1, 1, m))
def norm(x, p=1.0): return x / (np.abs(x).max() + 1e-9) * p
def sat(x, d): return np.tanh(x * d) / np.tanh(d)
def put(dst, x, at, g=1.0):
    i = n_(at); j = min(len(dst), i + len(x)); dst[i:j] += x[:j - i] * g; return dst
def formants(x, F, s):
    """F = [(freq curve or number, bandwidth, gain)]: time-varying two-pole resonators, run in short blocks"""
    out = np.zeros_like(x); B = 256
    for f, bw, g in F:
        f = np.broadcast_to(np.asarray(f, float), x.shape) if np.ndim(f) else np.full(len(x), float(f)); zi = np.zeros(2); y = np.empty_like(x)
        for i in range(0, len(x), B):
            c = min(f[min(i + B // 2, len(x) - 1)], 16000); r = np.exp(-np.pi * bw / SR); a = [1, -2 * r * np.cos(TAU * c / SR), r * r]
            y[i:i + B], zi = lfilter([1 - r], a, x[i:i + B], zi=zi)
        out += y * g
    return out
def folds(f0, s, jitter=0.02, rasp=0.3, sub=0.0, breath=0.1):
    """the raw buzz of a throat at pitch f0 (curve): each cycle a little wrong"""
    f = f0 * (1 + jitter * slow(s, 60) + jitter * 1.5 * slow(s, 17)); ph = np.cumsum(f) / SR; c = ph % 1.0; cyc = ph.astype(int)
    pulse = np.where(c < 0.62, np.sin(np.pi * c / 0.62) ** 2 * (1 - 0.5 * c), 0); pulse = np.diff(pulse, prepend=0) * SR / np.maximum(f, 20) * 0.35
    amp = R.uniform(1 - rasp, 1, cyc.max() + 2)[cyc] * np.where(cyc % 2 == 0, 1.0, 1 - sub); return pulse * amp + breath * noise(s) * (0.3 + 0.7 * (c < 0.6))
def shift(x, k): return np.interp(np.arange(0, len(x) - 1, k), np.arange(len(x)), x)
def cave(x, wet=0.35, size=1.6, pre=0.018, dark=2600, tail=1.2):
    """a low earth tunnel: early slaps off near walls, a dull dense tail"""
    s = size * 1.3; ir = noise(s) * np.exp(-T(s) * 5.2 / size); ir = low(ir, dark) + 0.35 * low(ir, 500)
    for d, g in ((0.011, 0.9), (0.019, 0.7), (0.031, 0.6), (0.047, 0.45), (0.071, 0.3)): ir[n_(d)] += g * 18
    ir /= np.sqrt((ir ** 2).sum()); x = np.concatenate([x, np.zeros(n_(tail))]); w = fftconvolve(x, ir)[:len(x)]; w = np.concatenate([np.zeros(n_(pre)), w])[:len(x)]
    return x * (1 - wet * 0.5) + w * wet * 1.2
def save(name, x, peak=0.89, fade=0.01, loop=False):
    x = high(x, 28); x = norm(x, peak)
    if not loop:
        k = n_(fade); x[:n_(0.002)] *= np.linspace(0, 1, n_(0.002)); x[-k:] *= np.linspace(1, 0, k) ** 2
    assert np.isfinite(x).all() and np.abs(x).max() <= 0.95
    w = f"/tmp/{name}.wav"; wavfile.write(w, SR, (x * 32767).astype(np.int16)); subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", w, "-c:a", "libvorbis", "-q:a", "6", f"{OUT}/{name}.ogg"], check=True)
    rms = np.sqrt((x ** 2).mean()); print(f"{name:18s} {len(x)/SR:5.2f}s  rms {20*np.log10(rms):6.1f} dB  crest {20*np.log10(np.abs(x).max()/rms):4.1f} dB")
def loopable(x, s):
    """crossfades the end into the start"""
    k = n_(s); h = x[:k] * np.sin(np.linspace(0, np.pi / 2, k)) + x[-k:] * np.cos(np.linspace(0, np.pi / 2, k)); return np.concatenate([h, x[k:-k]])

# ------------------------------------------------------------ THE WATCHER
def hack(s, power, f0, wet):
    """one cough: the throat bursts open, air tears through phlegm, the voice cracks and dies away"""
    t = T(s); burst = noise(s) * env(s, (0, 0), (0.004, 1), (0.035, 0.55), (0.11, 0.28), (s * 0.7, 0.07), (s, 0))
    rattle = 0.5 + 0.5 * np.sign(np.sin(TAU * np.cumsum(38 + 14 * slow(s, 22)) / SR)) * np.abs(slow(s, 90)); gurgle = low(rattle, 900) ** (1 + wet)
    v = folds(np.interp(t, [0, 0.05, 0.16, s], [f0 * 1.5, f0 * 1.2, f0, f0 * 0.7]), s, jitter=0.11, rasp=0.75, sub=0.55, breath=0.5) * env(s, (0, 0), (0.012, 0.25), (0.05, 1), (0.14, 0.65), (s * 0.8, 0.08), (s, 0))
    x = burst * 1.3 * (1 - wet * 0.5 * (1 - gurgle)) + 0.8 * v * (0.5 + 0.5 * gurgle)
    y = formants(x, [(np.interp(t, [0, 0.07, s], [760, 620, 480]), 130, 3.0), (np.interp(t, [0, 0.1, s], [1350, 1180, 1050]), 170, 2.0), (2450, 260, 1.1), (3500, 420, 0.6), (210, 90, 1.1)], s)
    y += 0.10 * high(burst, 2200) + 0.55 * band(burst, 90, 260) * env(s, (0, 1), (0.08, 0.2), (s, 0))  # the chest under it
    return sat(norm(y), 1.8) * power
def wheeze(s, inhale, amt=1.0):
    e = env(s, (0, 0), (s * (0.75 if inhale else 0.2), 1), (s, 0)); t = T(s); x = noise(s) * e
    whistle = sum(np.sin(TAU * np.cumsum(f * (1 + 0.03 * slow(s, 7) + (0.12 if inhale else -0.1) * t / s)) / SR + k) * g * np.maximum(0, 0.35 + slow(s, 9)) for k, (f, g) in enumerate(((410, 0.5), (655, 0.35), (1130, 0.2))))
    crackle = np.zeros(n_(s)); ix = R.integers(0, len(crackle), int(90 * s)); crackle[ix] = R.uniform(-1, 1, len(ix)); crackle = band(crackle, 350, 2600) * 5
    y = formants(x, [(520 if inhale else 430, 190, 2.2), (1250, 260, 1.4), (2700, 500, 0.7)], s) + whistle * e * 0.14 + crackle * e * 0.5; return norm(y) * amt
c = np.zeros(n_(2.45)); put(c, wheeze(0.34, True, 0.22), 0.0); put(c, hack(0.42, 1.0, 92, 0.6), 0.30); put(c, hack(0.36, 0.72, 84, 0.8), 0.66); put(c, wheeze(0.26, True, 0.20), 0.98)
put(c, hack(0.62, 0.95, 78, 1.0), 1.22); put(c, hack(0.3, 0.34, 70, 1.0), 1.62); put(c, wheeze(0.62, False, 0.26), 1.80)
save("WatcherCough", cave(c, wet=0.22, size=0.9, tail=0.35)[:n_(2.6)], fade=0.12)

s = 1.0; t = T(s); d = np.zeros(n_(s))  # the drone: exactly one second, and it stops dead
for f, g, det in ((41.2, 1, .3), (43.65, .8, .5), (61.7, .55, .4), (87.3, .4, .7), (130.8, .22, 1.1), (138.6, .22, 1.3), (185, .12, 1.7)):
    for k in (-1, 1): p = np.cumsum(f * (1 - 0.02 * t) + det * k + 0.4 * slow(s, 5)) / SR; d += g * (2 * np.abs(2 * (p % 1) - 1) - 1)
d = low(d, 700) + 0.22 * sat(band(d, 60, 500), 3) + 0.5 * formants(noise(s), [(np.interp(t, [0, 1], [190, 330]), 25, 1), (np.interp(t, [0, 1], [455, 415]), 18, .5)], s)
save("WatcherDrone", d * env(s, (0, 0), (0.12, 0.35), (0.8, 1), (0.975, 1), (1.0, 0)), peak=0.8, fade=0.025)

s = 2.6; t = T(s); a = np.zeros(n_(s))  # it arrives: the air sucked out of the tunnel, a low impact, and a throat that isn't one
suck = norm(noise(0.16) * np.linspace(0, 1, n_(0.16)) ** 3); put(a, band(suck, 300, 5000), 0.0, 0.5)
thud = np.sin(TAU * np.cumsum(np.interp(T(1.2), [0, .05, 1.2], [110, 46, 31])) / SR) * np.exp(-T(1.2) * 4.2); put(a, thud, 0.16, 1.0)
v = folds(np.interp(T(2.2), [0, .25, 1.2, 2.2], [52, 34, 40, 27]), 2.2, jitter=0.16, rasp=0.85, sub=0.7, breath=0.35)
v = formants(v, [(340 + 130 * slow(2.2, 4), 80, 2.4), (820 + 240 * slow(2.2, 5), 120, 1.6), (2100 + 500 * slow(2.2, 3), 240, 1), (3900, 400, .4)], 2.2); rv = norm(v[::-1])
clk = np.zeros(n_(2.2)); q = np.cumsum(R.uniform(0.018, 0.07, 40)); q = q[q < 2.1]; clk[(q * SR).astype(int)] = R.uniform(.4, 1, len(q)); clk = formants(clk, [(1450, 90, 5), (2900, 160, 3), (640, 90, 4)], 2.2)
put(a, sat(norm(v) * .7 + rv * .35 + norm(clk) * .42, 1.6) * env(2.2, (0, 0), (.06, 1), (.8, .62), (2.2, 0)), .2, .75)
for f in (1318, 1397, 1976): put(a, np.sin(TAU * np.cumsum(f * (1 + .004 * slow(1.9, 8))) / SR) * env(1.9, (0, 0), (.03, 1), (1.9, 0)) ** 1.5, .17, .035)
save("WatcherAppear", cave(a, .4, 1.7, tail=.8), fade=.3)

s = 6.0; b = np.zeros(n_(s))  # its breathing: in, held a moment too long, and out
for at in (0, 3.0):
    i_ = formants(noise(1.15) * env(1.15, (0, 0), (.85, 1), (1.15, 0)), [(390, 110, 2), (930 + 60 * slow(1.15, 5), 160, 1.3), (2300, 380, .5)], 1.15); put(b, norm(i_), at + .1, .55)
    o = folds(np.full(n_(1.35), 31.0), 1.35, .2, .9, .6, 1.6) * env(1.35, (0, 0), (.16, 1), (1.35, 0)); put(b, norm(formants(o, [(290, 90, 2.2), (680, 130, 1.4), (1900, 300, .5)], 1.35)), at + 1.5, .85)
save("WatcherBreath", loopable(cave(b, .25, 1.1, tail=.3), .3), peak=.7, loop=True)
s = 4.6; st = noise(s); st = high(band(st, 1500, 9500) * (.55 + .45 * slow(s, 3)) * (.8 + .2 * slow(s, 30)), 1200) + .3 * band(noise(s), 400, 1200) * (.5 + .5 * slow(s, 2))
pops = np.zeros(n_(s)); pops[R.integers(0, len(pops), 46)] = R.uniform(-1, 1, 46); save("WatcherSteam", loopable(st + band(pops, 900, 6000) * 4, .6), peak=.5, loop=True)

def shriek(s, curve, forms, rough, jit=.05, bend=0):
    x = folds(curve, s, jit, .6, .5, .5); ring = np.sin(TAU * np.cumsum(np.full(n_(s), 1.0) * rough * (1 + .25 * slow(s, 12))) / SR); x = x * (1 + .9 * ring); return norm(sat(norm(formants(x, forms, s)), 4.5))
s = 1.65; t = T(s); w = np.zeros(n_(s))  # the Watcher's jumpscare: bone crack, a half breath of nothing, then everything (the lunge lands at 0.265 s)
crk = np.zeros(n_(.16)); 
for k, at in enumerate((0, .011, .019, .034, .06)): put(crk, noise(.02) * np.exp(-T(.02) * 260), at, 1 - .13 * k)
put(w, norm(band(crk, 500, 7000)), .03, .55); put(w, high(norm(noise(.1) * np.linspace(0, 1, n_(.1)) ** 4), 700), .165, .5)
u = 1.36; tu = T(u); e = env(u, (0, 0), (.008, 1), (.55, .85), (.75, .5), (u, 0))
l1 = shriek(u, np.interp(tu, [0, .06, .5, u], [380, 910, 760, 330]), [(1150, 160, 2), (2650 + 300 * slow(u, 9), 240, 2), (4200, 420, 1.1)], 73); l2 = shriek(u, np.interp(tu, [0, .05, .6, u], [120, 205, 160, 70]), [(620, 130, 2), (1500, 190, 1.6), (2900, 320, .8)], 41, .09)
l3 = norm(folds(np.interp(tu, [0, u], [58, 30]), u, .2, .9, .6, .8)); hit = np.sin(TAU * np.cumsum(np.interp(tu, [0, .07, u], [160, 48, 30])) / SR) * np.exp(-tu * 5); sn = noise(u) * np.exp(-tu * 34)
put(w, (l1 * .62 + l2 * .72 + formants(l3, [(300, 90, 2), (900, 160, 1)], u) * .5) * e + hit * 1.0 + band(sn, 800, 9000) * .5 + band(noise(u), 1500, 7000) * e * .10, .262)
save("WatcherScare", cave(sat(norm(w), 1.7), .28, 1.3, tail=.5), fade=.35)
s = 1.5; f = formants(noise(s) * env(s, (0, 0), (.5, 1), (s, 0)), [(np.interp(T(s), [0, s], [1400, 260]), 160, 2), (np.interp(T(s), [0, s], [2800, 700]), 300, 1)], s); put(f, norm(wheeze(.9, False)), .1, abs(f).max() * .7)
save("WatcherVanish", cave(f, .45, 1.7, tail=.6), peak=.6, fade=.4)

# ------------------------------------------------------------ THE DEMON
s = 2.2; a = np.zeros(n_(s))  # it unfolds: joints cracking, earth, and a rising growl
for k in range(22): z = noise(.03) * np.exp(-T(.03) * R.uniform(150, 420)); put(a, norm(band(z, R.uniform(250, 700), R.uniform(2000, 6000))), .02 + .85 * (k / 22) ** .8 + R.uniform(0, .03), R.uniform(.25, .8))
put(a, np.sin(TAU * np.cumsum(np.interp(T(1.4), [0, .1, 1.4], [90, 40, 28])) / SR) * np.exp(-T(1.4) * 3), .0, .9); g = folds(np.interp(T(2.0), [0, 1, 2], [34, 62, 48]), 2.0, .12, .8, .6, .4)
put(a, norm(sat(norm(formants(g, [(420 + 160 * slow(2, 5), 100, 2), (1100, 170, 1.4), (2500, 300, .8)], 2.0)), 3)) * env(2.0, (0, 0), (.9, 1), (2, 0)), .15, .8); save("DemonAppear", cave(a, .4, 1.7, tail=.7), fade=.3)

s = 5.0; t = T(s)  # THE WARNING: exactly the five seconds. Breath drawn in to 1.0, then a scream that climbs and tears until 4.65
inb = formants(noise(1.0) * env(1.0, (0, 0), (.85, 1), (.97, 0), (1, 0)) ** 1.4, [(np.interp(T(1.0), [0, 1], [380, 900]), 120, 2), (np.interp(T(1.0), [0, 1], [1000, 2100]), 200, 1.4)], 1.0) ; w = np.zeros(n_(s)); put(w, norm(inb + .4 * np.abs(inb).max() * norm(folds(np.interp(T(1.0), [0, 1], [44, 78]), 1.0, .15, .8, .5)) * env(1.0, (0, 0), (.8, 1), (1, 0))), 0, .34)
u = 3.72; tu = T(u); rise = np.interp(tu, [0, .12, 1.0, 1.15, 2.2, 2.35, 3.4, u], [300, 520, 560, 700, 690, 880, 980, 620]); wob = 1 + .045 * np.sin(TAU * 6.3 * tu) * np.linspace(.2, 1, n_(u)) + .05 * slow(u, 4)
a1 = shriek(u, rise * wob, [(1250 + 250 * slow(u, 5), 170, 2), (2900 + 400 * slow(u, 6), 260, 1.9), (4600, 500, 1)], 67, .07); a2 = shriek(u, rise * wob * .498 * (1 + .01 * slow(u, 9)), [(780 + 120 * slow(u, 4), 130, 2.2), (1750, 220, 1.6), (3300, 400, .8)], 53, .08)
a3 = shriek(u, np.interp(tu, [0, .3, u], [70, 96, 118]) * (1 + .06 * slow(u, 8)), [(430, 90, 2.4), (1050, 160, 1.6), (2300, 300, .7)], 29, .14); a4 = norm(folds(np.interp(tu, [0, u], [46, 58]), u, .22, .9, .7, .5))
br = (slow(u, 14) > .72); tear = 1 - .6 * low(br.astype(float), 60)
lay = a1 * np.linspace(.35, .95, n_(u)) + a2 * .8 + a3 * np.linspace(.75, .95, n_(u)) + formants(a4, [(240, 70, 2), (620, 120, 1)], u) * .35 + band(noise(u), 2500, 9000) * np.linspace(.03, .16, n_(u))
put(w, sat(norm(lay * tear), 2.0) * env(u, (0, 0), (.03, .62), (.9, .66), (2.2, .82), (3.45, 1), (3.62, .7), (u, 0)), 1.0, 1.0); save("DemonScream", cave(w, .34, 1.9, tail=.0), fade=.2)

s = 8.0; b = np.zeros(n_(s)); at = 0.0  # the chase: ragged breath and snarls on every stride, low, never twice the same
while at < 7.5:
    q = R.uniform(.2, .34); g = folds(np.interp(T(q), [0, q * .4, q], np.array([60, 88, 54]) * R.uniform(.85, 1.25)), q, .16, .85, .6, .9) * env(q, (0, 0), (.03, 1), (q * .6, .7), (q, 0)); put(b, norm(sat(norm(formants(g, [(R.uniform(380, 560), 110, 2.2), (R.uniform(950, 1350), 180, 1.6), (2600, 340, .9)], q)), 3)), at, R.uniform(.6, 1.0))
    i_ = R.uniform(.13, .2); put(b, norm(formants(noise(i_) * env(i_, (0, 0), (i_ * .7, 1), (i_, 0)), [(900, 200, 1.5), (2100, 330, 1)], i_)), at + q + .02, .3); at += q + i_ + R.uniform(.03, .09)
put(b, shriek(.9, np.interp(T(.9), [0, .2, .9], [260, 540, 330]), [(1100, 170, 2), (2500, 260, 1.6)], 61, .09) * env(.9, (0, 0), (.06, 1), (.9, 0)), 3.1, .75); save("DemonChase", loopable(cave(b, .28, 1.4, tail=.0), .25), peak=.85, loop=True)
s = 7.0; b = np.zeros(n_(s))  # standing, waiting: wet breath, teeth
for at in (0.1, 2.4, 4.6): q = 1.5; g = folds(np.interp(T(q), [0, q], [38, 29]), q, .2, .9, .7, 1.2) * env(q, (0, 0), (.3, 1), (q, 0)); put(b, norm(formants(g, [(350 + 50 * slow(q, 4), 100, 2), (880, 150, 1.4), (2200, 320, .6)], q)), at, .7)
for at in np.sort(R.uniform(0, 6.6, 15)): put(b, norm(band(noise(.015) * np.exp(-T(.015) * 420), 1500, 6500)), at, R.uniform(.12, .34))
save("DemonIdle", loopable(cave(b, .28, 1.3, tail=.0), .3), peak=.7, loop=True)
for k in range(3):  # its feet: a long hard foot, claws, loose earth
    s = .55; t = T(s); f = 92 + 9 * k; x = np.sin(TAU * np.cumsum(np.interp(t, [0, .04, s], [f * 1.7, f * .62, 38])) / SR) * np.exp(-t * 17) * 1.1 + low(noise(s), 420) * np.exp(-t * 26) * 1.4
    for q in range(3): put(x, norm(band(noise(.02) * np.exp(-T(.02) * 330), 1300, 6500)), .003 + q * .012 + R.uniform(0, .005), .26)
    put(x, band(noise(.3), 1800, 7500) * np.exp(-T(.3) * 13) * (.4 + .6 * np.abs(slow(.3, 60))), .05, .16); save(f"DemonStep{k+1}", cave(sat(norm(x), 1.5), .2, .8, tail=.15), fade=.1)
s = 1.1; x = np.zeros(n_(s)); put(x, shriek(.8, np.interp(T(.8), [0, .1, .45, .8], [210, 470, 420, 190]), [(900, 150, 2.1), (2100, 230, 1.7), (3600, 400, .8)], 57, .09) * env(.8, (0, 0), (.02, 1), (.5, .7), (.8, 0)), 0, .8)
g = folds(np.interp(T(.9), [0, .9], [90, 48]), .9, .15, .85, .6, .5); put(x, norm(sat(norm(formants(g, [(480, 110, 2), (1200, 170, 1.4)], .9)), 3)) * env(.9, (0, 0), (.03, 1), (.9, 0)), 0, .7); save("DemonSnarl", cave(x, .32, 1.5, tail=.5), fade=.25)
s = 2.4; t = T(s); x = shriek(1.9, np.interp(T(1.9), [0, .15, 1.9], [520, 640, 110]), [(np.interp(T(1.9), [0, 1.9], [1200, 420]), 160, 2), (np.interp(T(1.9), [0, 1.9], [2800, 1000]), 260, 1.5)], 47, .08) * env(1.9, (0, 0), (.05, 1), (1.9, 0)); z = np.zeros(n_(s)); put(z, x, 0, .7); put(z, low(noise(1.9), 300) * env(1.9, (0, 0), (1.0, 1), (1.9, 0)), .2, 1.2)
save("DemonVanish", cave(z, .55, 2.2, tail=.9), peak=.8, fade=.5)
s = 1.95; w = np.zeros(n_(s))  # the Demon's jumpscare: its head hits your view at 0.25 s; it roars; the breath catches as the blade goes up (0.78); the strike lands at 1.10
put(w, norm(high(noise(.12) * np.linspace(0, 1, n_(.12)) ** 3, 500)), .12, .4); hit = np.sin(TAU * np.cumsum(np.interp(T(.7), [0, .06, .7], [170, 52, 30])) / SR) * np.exp(-T(.7) * 6); put(w, hit + .5 * band(noise(.7), 600, 8000) * np.exp(-T(.7) * 38), .24, .95)
u = .58; tu = T(u); r1 = shriek(u, np.interp(tu, [0, .05, .4, u], [240, 520, 470, 300]), [(980, 150, 2.2), (2300, 230, 1.9), (3900, 420, 1)], 59, .1); r2 = shriek(u, np.interp(tu, [0, .05, u], [80, 128, 84]), [(520, 110, 2.4), (1250, 180, 1.7), (2700, 330, .8)], 31, .14); put(w, (r1 * .75 + r2 * .95) * env(u, (0, 0), (.01, 1), (.45, .9), (u, 0)), .245, .9)
put(w, norm(wheeze(.24, True)), .80, .3); sw = noise(.17); sw = formants(sw * np.linspace(0, 1, n_(.17)) ** 2, [(np.interp(T(.17), [0, .17], [700, 3600]), 260, 2)], .17); put(w, norm(sw), .935, .7)
k = .8; tk = T(k); chop = np.sin(TAU * np.cumsum(np.interp(tk, [0, .05, k], [210, 50, 27])) / SR) * np.exp(-tk * 5.5) * 1.2 + band(noise(k), 300, 2400) * np.exp(-tk * 24) * 1.2 + high(noise(k), 3000) * np.exp(-tk * 60) * .7
for f in (1730, 2610, 4120): chop += np.sin(TAU * f * tk) * np.exp(-tk * 16) * .07
wet = np.zeros(n_(.35)); wet[R.integers(0, len(wet), 70)] = R.uniform(-1, 1, 70); chop[:n_(.35)] += band(wet, 250, 1900) * np.exp(-T(.35) * 9) * 3.2; put(w, chop, 1.10, 1.0)
save("DemonScare", cave(sat(norm(w), 1.8), .25, 1.3, tail=.5), fade=.4)
