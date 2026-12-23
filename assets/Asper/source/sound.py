"""Asper's own sounds: `python3 sound.py <folder with the three piper voices>`. All original, nothing sampled.
Whispers: piper speech (en_GB northern_english_male and alba, fr_FR upmc) with the voice taken out and only breath left (WORLD,
as in WatcherDemon/source/whisper.py). Everything else is synthesised here: shaped noise through throat resonances, and clicks through
small resonators. Packed into two files; sound_index.json has the start and length of each (AsperConfig copies them)."""
import numpy as np, soundfile as sf, pyworld as pw, glob, json, os, subprocess, sys, wave
from scipy.signal import butter, sosfilt, resample_poly, fftconvolve, lfilter
from piper import PiperVoice, SynthesisConfig
FS = 44100; OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "sounds"); rng = np.random.default_rng(1804)
rms = lambda x: np.sqrt(np.mean(x ** 2)) + 1e-9
def bp(x, lo, hi, o=2): return sosfilt(butter(o, [lo, hi], "bandpass", fs=FS, output="sos"), x)
def lp(x, f, o=2): return sosfilt(butter(o, f, fs=FS, output="sos"), x)
def hp(x, f, o=2): return sosfilt(butter(o, f, "highpass", fs=FS, output="sos"), x)
def reso(x, f, q): r = np.exp(-np.pi * f / q / FS); w = 2 * np.pi * f / FS; return lfilter([1 - r], [1, -2 * r * np.cos(w), r * r], x)
def fade(x, a, b):
    x = x.copy(); a, b = int(a * FS), int(b * FS)
    if a: x[:a] *= np.linspace(0, 1, a) ** 2
    if b: x[-b:] *= np.linspace(1, 0, b) ** 2
    return x
def env(n, *ks): return np.interp(np.arange(n) / FS, [k[0] for k in ks], [k[1] for k in ks])
def wob(n, rate, seed): r = np.random.default_rng(seed); k = max(4, int(n / FS * rate) + 3); return np.interp(np.linspace(0, k - 1, n), np.arange(k), r.uniform(-1, 1, k))
def room(x, decay=3.0, wet=0.3, dark=2600, secs=1.4):
    t = np.arange(int(secs * FS)) / FS; ir = lp(rng.standard_normal(len(t)) * np.exp(-t * decay * 2), dark); ir /= np.sqrt(np.sum(ir ** 2)); w = fftconvolve(x, ir); y = np.zeros(len(w)); y[:len(x)] = x; return y + w * wet
def put(y, x, at, g=1.0): i = int(at * FS); n = min(len(x), len(y) - i); y[i:i + n] += x[:n] * g

# ---------------------------------------------------------------- whispers
LINES = [("n", "How did you make it this far?"), ("a", "You're not supposed to be here."), ("n", "You should have stayed above."), ("a", "I can see you."), ("n", "He knows you're here."), ("a", "You shouldn't have followed."), ("n", "It's not safe down here."), ("a", "Don't look behind you."), ("n", "You have been here before."), ("a", "He is waiting."),
    ("n", "He counts your steps."), ("a", "There was only ever one of you."), ("n", "They can't see me. Only you."), ("a", "Your light is getting smaller."), ("n", "He came down for a drink, and never went back up."), ("a", "He had his keys in his hand."), ("n", "Eleven years. Nobody came."), ("a", "The door was right there."), ("n", "Don't tell the others."), ("a", "We used to have faces."), ("n", "You've passed this wall already."), ("a", "That wasn't your friend."), ("n", "Stand still. He likes it when you stand still."), ("a", "Put your hand on the stone."),
    ("f", "Tu n'aurais pas dû descendre."), ("f", "Il t'attend."), ("f", "Où sont mes clés ?"), ("f", "Ne te retourne pas."), ("f", "Encore un pas."), ("f", "Je suis tout près de la sortie.")]
V = {k: PiperVoice.load(glob.glob(f"{sys.argv[1]}/{d}/*.onnx")[0]) for k, d in (("n", "en_GB-northern_english_male-medium"), ("a", "en_GB-alba-medium"), ("f", "fr_FR-upmc-medium"))}
def say(v, text, slow, spk=None):
    with wave.open("/tmp/t.wav", "wb") as w: V[v].synthesize_wav(text, w, syn_config=SynthesisConfig(length_scale=slow, noise_scale=0.55, noise_w_scale=0.7, speaker_id=spk))
    x, fs = sf.read("/tmp/t.wav"); return x.astype(float), fs
def whisper(x, fs, form, leak=0.0):
    f0, t = pw.harvest(x, fs); sp = pw.cheaptrick(x, f0, t, fs); fr = np.linspace(0, fs / 2, sp.shape[1]); sp = np.array([np.interp(fr / form, fr, s) for s in sp]); tilt = (np.clip(fr, 80, None) / 1000) ** 1.15; tilt[fr < 250] *= (fr[fr < 250] / 250) ** 2
    y = pw.synthesize(np.ascontiguousarray(f0 * 0.55) if leak else np.zeros_like(f0), sp * tilt + 1e-14, np.full_like(sp, 1 - leak), fs, 5.0); return resample_poly(y / rms(y), 2, 1)
def shaped(i, v, text):
    r = np.random.default_rng(i); spk = int(r.integers(0, 2)) if v == "f" else None; slow = r.uniform(1.25, 1.75); x, fs = say(v, text, slow, spk); f = r.uniform(0.8, 1.12); a = whisper(x, fs, f, 0.35 if i % 7 == 3 else 0.0); y = np.zeros(len(a) + int(1.3 * FS)); put(y, a, 0.02)
    if i % 3 != 0:  # another mouth, or two, a moment behind it
        x2, _ = say(v, text, slow * 1.06, spk); put(y, whisper(x2, fs, f * r.uniform(0.72, 0.84)), 0.05 + r.uniform(0, 0.06), 0.55)
    if i % 3 == 2: x3, _ = say(v, text, slow * 1.15, spk); put(y, whisper(x3, fs, f * 1.22), r.uniform(0.16, 0.3), 0.25)
    y *= 1 + 0.35 * wob(len(y), 5, i)  # breath running out
    if i % 4 == 1: y = room(lp(y, 1900), 2.2, 0.9, 1500)  # said through the wall
    else: y = room(y, 4, 0.18, 3500)
    y = hp(y, 140); y = np.tanh(y / np.percentile(np.abs(y), 99.6) * 1.1); e = np.where(np.abs(y) > 0.012)[0][-1]; y = fade(y[:min(len(y), e + int(0.15 * FS))], 0.02, 0.35); return 0.8 * y / np.abs(y).max()

# ---------------------------------------------------------------- his body
def throat(n, f, q=(5, 7, 9), seed=0):
    """air through a mouth that never closes: three resonances that drift"""
    x = np.random.default_rng(seed).standard_normal(n); y = np.zeros(n); B = 2048; hop = 1024; w = np.hanning(B)
    for k in range(0, n - B, hop):
        s = x[k:k + B] * w; u = k / n; g = np.zeros(B)
        for j, (a, b, l) in enumerate(f): g += reso(s, (a + (b - a) * u) * (1 + 0.05 * np.sin(k / FS * (3 + j))), q[j]) * l * 6
        y[k:k + B] += g
    return y
def rattle(n, rate, seed, f=900):
    """the loose thing in his throat: separate dry ticks, never quite regular"""
    r = np.random.default_rng(seed); x = np.zeros(n); t = 0.0
    while t < n / FS: x[min(n - 1, int(t * FS))] = r.uniform(0.3, 1) * r.choice([-1, 1]); t += r.exponential(1 / rate) * 0.6 + 0.4 / rate
    return reso(x, f, 6) * 30 + reso(x, f * 2.3, 8) * 18
def breath(i):
    r = np.random.default_rng(100 + i); a, gap, b = r.uniform(1.3, 2.1), r.uniform(0.25, 1.1), r.uniform(1.9, 3.0); n = int((a + gap + b) * FS); y = np.zeros(n)
    I = throat(int(a * FS), [(420, 620, 1), (1250, 1750, 0.7), (2900, 3400, 0.3)], seed=i); I = I / rms(I) * env(len(I), (0, 0), (a * 0.5, 0.5), (a * 0.88, 1), (a, 0)); I *= 1 + 0.5 * wob(len(I), 14, i)
    O = throat(int(b * FS), [(520, 260, 1), (1100, 700, 0.6), (2300, 1700, 0.18)], seed=i + 50); O = O / rms(O) * env(len(O), (0, 0), (0.12, 1), (b * 0.45, 0.55), (b, 0)); K = rattle(len(O), r.uniform(16, 30), i); O += 0.55 * K / (rms(K)) * env(len(O), (0, 0), (b * 0.3, 0.5), (b * 0.8, 0.8), (b, 0))
    put(y, I, 0, 0.7); put(y, O, a + gap, 1.0); t = np.arange(n) / FS; y += 0.7 * np.sin(2 * np.pi * (38 + 5 * wob(n, 2, i)) * t) * env(n, (0, 0), (a, 0.5), (a + gap, 0.2), (a + gap + 0.3, 1), (a + gap + b, 0)); return room(y, 4, 0.2, 2400, 0.8)
def crack(i, many):
    r = np.random.default_rng(200 + i); n = int(1.5 * FS); y = np.zeros(n); t = 0.02
    for _ in range(many):
        L = int(0.12 * FS); c = np.zeros(L); c[:60] = r.standard_normal(60); f = r.uniform(500, 1500); p = reso(c, f, 9) * 8 + reso(c, f * 2.7, 14) * 6 + hp(c, 3000) * 0.5; p += lp(np.r_[r.standard_normal(L)], 700) * np.exp(-np.arange(L) / FS * 60) * 0.4; put(y, p, t, r.uniform(0.4, 1)); t += r.exponential(0.07) + 0.02
        if t > 1.1: break
    return room(y, 5, 0.22, 3000, 0.6)
def slap(i):
    r = np.random.default_rng(300 + i); n = int(0.45 * FS); e = np.arange(n) / FS; y = lp(r.standard_normal(n), 900) * np.exp(-e * 55) * 1.6 + bp(r.standard_normal(n), 1500, 5200) * np.exp(-e * 90) * 0.5 + np.sin(2 * np.pi * 85 * e) * np.exp(-e * 40)
    for k in range(4): c = np.zeros(int(0.05 * FS)); c[:20] = r.standard_normal(20); put(y, reso(c, r.uniform(2600, 4800), 12) * 7, 0.012 + k * r.uniform(0.009, 0.02), 0.4)  # nails
    return room(y, 6, 0.2, 2600, 0.4)
def scrape(i): n = int(1.6 * FS); r = np.random.default_rng(320 + i); x = r.standard_normal(n) * (0.4 + 0.6 * np.abs(wob(n, 40, i))); y = reso(x, 2300 + 300 * i, 9) + reso(x, 3700, 14) * 0.6 + lp(x, 500) * 0.5; return room(y * env(n, (0, 0), (0.3, 1), (1.1, 0.7), (1.6, 0)), 4, 0.3, 3000, 0.7)
def cry(secs, f0, f1, seed, forms, gritty=0.5):
    """a voice with nobody in it: a pulse train that keeps breaking, through a mouth stretched far too wide"""
    n = int(secs * FS); f = np.linspace(f0, f1, n) * (1 + 0.06 * wob(n, 9, seed) + 0.03 * wob(n, 60, seed + 1)); ph = np.cumsum(f) / FS; src = 2 * (ph % 1) - 1 + 0.8 * (2 * ((ph * 1.493) % 1) - 1) + gritty * np.random.default_rng(seed).standard_normal(n) * (1 + wob(n, 45, seed + 2)); return sum(reso(src, a, q) * g for a, q, g in forms)
def reveal():  # two seconds: it breathes in, as a scream. The warning: nothing else in the game sounds like it
    n = int(2.15 * FS); x = cry(2.15, 210, 760, 7, ((820, 5, 1), (1450, 7, 0.9), (2900, 9, 0.6), (4100, 10, 0.3)), 0.9) * env(n, (0, 0.55), (0.05, 0.9), (0.4, 0.5), (1.2, 0.75), (1.85, 1.2), (1.98, 0), (2.15, 0)); x = x / rms(x); k = crack(40, 7); put(x, k / np.abs(k).max(), 0, 3.5); t = np.arange(n) / FS; x += 1.6 * np.sin(2 * np.pi * np.cumsum(np.linspace(62, 30, n)) / FS) * env(n, (0, 1), (0.5, 0.4), (1.9, 0.9), (1.98, 0), (2.15, 0)); return room(x, 3, 0.25, 4000, 0.8)
def impact():
    n = int(1.6 * FS); t = np.arange(n) / FS; r = np.random.default_rng(9); x = 2.5 * np.sin(2 * np.pi * np.cumsum(30 + 90 * np.exp(-t * 14)) / FS) * np.exp(-t * 4) + lp(r.standard_normal(n), 3500) * np.exp(-t * 18) * 1.6; s = cry(0.55, 900, 420, 11, ((1000, 4, 1), (2300, 6, 0.9), (3900, 8, 0.6)), 1.2); put(x, fade(s / rms(s), 0.002, 0.2), 0, 1.3); return np.tanh(room(x, 2.5, 0.3, 3000) * 0.9)
def manifest():  # twelve seconds. The place holds its breath; something very large turns over; a chord that never settles
    n = int(12 * FS); t = np.arange(n) / FS; y = np.zeros(n)
    for f, g in ((41.2, 1), (43.6, 0.9), (61.7, 0.5), (65.9, 0.5), (87.3, 0.25), (92.4, 0.22)): y += g * np.sin(2 * np.pi * np.cumsum(f * (1 + 0.012 * wob(n, 0.6, int(f)))) / FS)
    y *= env(n, (0, 0), (4, 0.8), (8.5, 1.2), (9.2, 0.15), (12, 0)); a = throat(n, [(300, 900, 1), (900, 2100, 0.6), (2300, 3600, 0.25)], seed=77); y += a / rms(a) * env(n, (0, 0), (5, 0.25), (8.9, 1.3), (9.05, 0), (12, 0)); v = cry(4.5, 118, 96, 31, ((480, 8, 1), (900, 10, 0.7), (2500, 12, 0.3)), 0.2); put(y, fade(v / rms(v), 1.5, 1.2), 3.6, 0.32); c = crack(41, 9); put(y, c / np.abs(c).max(), 9.3, 1.6); return room(y, 1.6, 0.4, 1800, 2.2)
def vision_in(i): n = int(2.6 * FS); a = throat(n, [(500 + 200 * i, 1600, 1), (1500, 3200, 0.7), (3000, 5200, 0.4)], seed=60 + i); y = a / rms(a) * env(n, (0, 0), (2.2, 1), (2.34, 1.3), (2.36, 0), (2.6, 0)) ** 2; k = [0, 0.3][i % 2]; v = cry(2.3, 90 + 50 * i, 260 + 90 * i, 70 + i, ((700, 9, 1), (1900, 12, 0.6)), 0.3); y[:len(v)] += v / rms(v) * env(len(v), (0, 0), (2.25, 0.4 + k), (2.3, 0)); return room(y, 3, 0.35, 2600)
def vision_out(): n = int(1.8 * FS); t = np.arange(n) / FS; y = np.sin(2 * np.pi * np.cumsum(140 * np.exp(-t * 1.6) + 26) / FS) * np.exp(-t * 2.4) + 0.3 * lp(rng.standard_normal(n), 1200) * np.exp(-t * 6); return room(y, 2, 0.5, 1500, 1.5)
def dead_end():  # 7.9 s under the slow lift: his breath, three times, each nearer; the face coming apart; the hit at 7.60
    n = int(9.2 * FS); y = np.zeros(n); at = 0.5
    for i, g in ((21, 0.6), (22, 0.9)): b = breath(i); b = b / rms(b); L = int(2.3 * FS); put(y, fade(b[-L:], 0.1, 0.5), at, g); at += 2.1
    b = throat(int(2.4 * FS), [(380, 1300, 1), (1200, 2600, 0.8), (3000, 4300, 0.4)], seed=88); put(y, b / rms(b) * env(len(b), (0, 0), (2.3, 1.5), (2.4, 0)), 5.0)
    for i, a in enumerate((3.62, 4.52, 5.5, 6.3, 6.9)): c = crack(50 + i, 6 + i); put(y, c / np.abs(c).max(), a, 2.2 + 0.2 * i)
    v = cry(2.0, 80, 130, 91, ((420, 9, 1), (1050, 10, 0.8), (2700, 12, 0.4)), 0.3); put(y, fade(v / rms(v), 0.8, 0.02), 5.5, 0.5); h = impact(); put(y, h / np.abs(h).max(), 7.58, 7.0); return y
def rage():  # everything he was holding back, from everywhere in the rock at once
    n = int(6 * FS); v = sum(cry(6, a, b, s, ((560 + s, 5, 1), (1250, 7, 0.8), (2600, 9, 0.4)), 0.8) for a, b, s in ((130, 88, 41), (196, 121, 42), (71, 52, 43))); y = v / rms(v) * env(n, (0, 0), (0.5, 0.3), (1.4, 1), (3.6, 0.8), (6, 0)); t = np.arange(n) / FS; y += 1.3 * np.sin(2 * np.pi * np.cumsum(34 + 6 * wob(n, 1.5, 5)) / FS) * env(n, (0, 0), (1.2, 1), (4, 0.8), (6, 0)); return room(lp(y, 2600), 1.3, 0.8, 1600, 2.5)
def presence():  # the loop under everything when he is near: two tones a hair apart, so the air itself seems to pulse
    n = int(12 * FS); t = np.arange(n) / FS; y = sum(g * np.sin(2 * np.pi * round(f * 12) / 12 * t + p) for f, g, p in ((46, 1, 0), (46.5, 1, 1), (69.25, 0.4, 2), (92.75, 0.16, 0.4), (2093, 0.006, 0), (2101.5, 0.006, 1))); x = rng.standard_normal(n + FS); x = bp(x, 180, 520); w = np.linspace(0, 1, FS); x[:FS] = x[:FS] * np.sqrt(w) + x[n:n + FS] * np.sqrt(1 - w); return y + x[:n] * 0.5
def voice_like(i): # a teammate's voice that says nothing: vowels with the words worn off
    r = np.random.default_rng(400 + i); x, fs = say(["a", "n", "a"][i], ["Hey, wait for me.", "Over here. Come here.", "Where did you go?"][i], 1.3); f0, t = pw.harvest(x, fs); sp = pw.cheaptrick(x, f0, t, fs); ap = pw.d4c(x, f0, t, fs); k = 9; sp = np.ascontiguousarray(np.exp(np.apply_along_axis(lambda c: np.convolve(c, np.ones(k) / k, "same"), 0, np.log(sp + 1e-12)))); f0 = np.where(f0 > 0, f0 * (0.82 + 0.1 * np.sin(np.arange(len(f0)) * 0.05)), 0); y = resample_poly(pw.synthesize(f0, sp, np.clip(ap + 0.2, 0, 1), fs, 5.0 * 1.1), 2, 1); return room(lp(y / rms(y), 2400), 1.8, 0.8, 1700, 1.8)

def pack(name, items):
    y, idx, at = [np.zeros(int(0.2 * FS))], {}, 0.2
    for k, x, level in items:
        x = np.asarray(x); assert np.isfinite(x).all(), k; x = x - x.mean(); x = level * x / np.abs(x).max(); idx[k] = [round(at, 3), round(len(x) / FS, 3)]; g = np.zeros(int(0.3 * FS)); y += [x, g]; at += (len(x) + len(g)) / FS
    y = np.concatenate(y); sf.write("/tmp/pack.wav", y, FS); subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", "/tmp/pack.wav", "-c:a", "libvorbis", "-q:a", "5", f"{OUT}/{name}.ogg"], check=True); print(name, round(at, 1), "s", os.path.getsize(f"{OUT}/{name}.ogg")); return idx
loud = lambda x, k: np.tanh(np.asarray(x) / (rms(x) * k))
index = {"Whispers": pack("AsperWhispers", [(f"W{i + 1}", shaped(i, v, t), 0.8) for i, (v, t) in enumerate(LINES)]),
    "Body": pack("AsperBody", [(f"Breath{i}", loud(breath(i), 4), 0.7) for i in range(1, 6)] + [(f"Bones{i}", crack(i, 4 + 2 * i), 0.8) for i in range(1, 6)] + [(f"Slap{i}", slap(i), 0.8) for i in range(1, 5)] + [(f"Scrape{i}", loud(scrape(i), 4), 0.6) for i in (1, 2)]
        + [("Reveal", loud(reveal(), 2.2), 0.95), ("Impact", impact(), 0.97), ("Manifest", loud(manifest(), 3), 0.85), ("VisionIn1", loud(vision_in(0), 3), 0.8), ("VisionIn2", loud(vision_in(1), 3), 0.8), ("VisionOut", vision_out(), 0.8), ("DeadEnd", loud(dead_end(), 4.5), 0.97), ("Rage", loud(rage(), 2.8), 0.9), ("Voice1", loud(voice_like(0), 4), 0.6), ("Voice2", loud(voice_like(1), 4), 0.6), ("Voice3", loud(voice_like(2), 4), 0.6)]),
    "Presence": pack("AsperPresence", [("Presence", presence(), 0.7)])}
index["Lines"] = [t for _, t in LINES]; json.dump(index, open(f"{OUT}/sound_index.json", "w"), indent=0, ensure_ascii=False)
