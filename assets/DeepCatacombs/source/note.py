"""The warning note: `python3 note.py` in a folder with tex/ and out/ beside it. A page torn out of a pocket notebook: folded in four, carried, wetted, dried,
and written on in a hurry with a dying ballpoint against somebody's knee. No font anywhere: every letter is pen strokes set down below, and each time
one is written it comes out a little different."""
import numpy as np, cv2, math, os
from scipy.ndimage import gaussian_filter, map_coordinates
W, H = 1024, 1312; rng = np.random.default_rng(1986)
def noise(cells, octaves=5, seed=0):
    r = np.random.default_rng(seed); out = np.zeros((H, W), np.float32); a = 1; t = 0
    for o in range(octaves): c = cells*2**o; out += a*cv2.resize(r.random((max(2, int(c*H/W)), max(2, c)), np.float32)*2-1, (W, H), interpolation=cv2.INTER_CUBIC); t += a; a *= .55
    return out/t*1.5
sm = lambda a, b, x: (lambda t: t*t*(3-2*t))(np.clip((x-a)/(b-a), 0, 1))
# ---- the hand. x across, y up from the line; x-height 1, tall letters 2.1, tails -0.9. Several strokes each; quick, half joined, leaning over
L = {
 "S": [[(1.0, 1.75), (.72, 2.05), (.25, 1.95), (.12, 1.55), (.5, 1.15), (.88, .75), (.78, .2), (.32, -.05), (-.05, .28)]],
 "t": [[(.32, 1.75), (.28, .9), (.27, .25), (.45, .0), (.72, .16)], [(-.08, 1.12), (.3, 1.2), (.72, 1.24)]],
 "a": [[(.78, .85), (.5, 1.02), (.12, .72), (.08, .22), (.36, -.02), (.7, .35), (.82, .9), (.78, .3), (.95, .02), (1.12, .14)]],
 "y": [[(.05, .98), (.12, .42), (.4, .2), (.75, .55), (.86, 1.0)], [(.86, 1.0), (.76, .1), (.5, -.72), (.12, -.9), (-.05, -.6)]],
 "o": [[(.55, 1.0), (.16, .86), (.05, .4), (.3, -.02), (.72, .12), (.86, .6), (.6, 1.0), (.42, .9)]],
 "g": [[(.78, .84), (.46, 1.02), (.1, .7), (.12, .22), (.42, .04), (.74, .42), (.82, .95)], [(.82, .95), (.76, -.1), (.52, -.82), (.1, -.86), (-.08, -.5)]],
 "e": [[(.1, .5), (.5, .58), (.76, .78), (.56, 1.03), (.2, .88), (.06, .4), (.32, -.02), (.82, .14)]],
 "h": [[(.12, 2.05), (.1, 1.0), (.08, .0)], [(.09, .5), (.4, .98), (.72, .85), (.74, .3), (.86, .0), (1.02, .1)]],
 "r": [[(.08, .98), (.12, .4), (.1, .0)], [(.11, .5), (.32, .92), (.62, .98), (.74, .84)]],
 ",": [[(.18, .12), (.2, -.12), (.02, -.42)]],
 "n": [[(.08, .98), (.12, .5), (.08, .0)], [(.1, .5), (.42, .98), (.72, .84), (.74, .3), (.84, .02), (1.0, .1)]],
 "d": [[(.76, .8), (.44, 1.0), (.1, .68), (.1, .2), (.4, -.02), (.74, .4)], [(.86, 2.1), (.78, 1.0), (.78, .2), (.98, .02)]],
 "v": [[(.02, .98), (.22, .5), (.38, .02), (.62, .5), (.8, 1.02), (.98, .92)]],
 "l": [[(.2, 2.05), (.14, 1.0), (.14, .22), (.34, .0), (.5, .1)]],
 "i": [[(.12, .96), (.12, .35), (.22, .0), (.4, .1)], [(.17, 1.46), (.21, 1.42)]],
 "s": [[(.7, .86), (.42, 1.02), (.14, .82), (.36, .54), (.64, .3), (.42, -.02), (.02, .12)]],
}
WIDE = {"S": 1.12, "t": .72, "a": 1.02, "y": .95, "o": .92, "g": .98, "e": .84, "h": .98, "r": .74, ",": .4, "n": .98, "d": 1.0, "v": .92, "l": .46, "i": .42, "s": .74}
def curve(P, n):
    P = np.array(P, float); d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1)**.5)]; q = np.linspace(0, d[-1], n); P = np.vstack([2*P[0]-P[1], P, 2*P[-1]-P[-2]]); D = np.r_[-.3, d, d[-1]+.3]; out = []
    for t in q:
        i = min(max(np.searchsorted(d, t, "right"), 1), len(d)-1); a, b, c, e = P[i-1], P[i], P[i+1], P[i+2]; u = (t-d[i-1])/(d[i]-d[i-1]); out.append(.5*((2*b)+(-a+c)*u+(2*a-5*b+4*c-e)*u*u+(-a+3*b-3*c+e)*u**3))
    return np.array(out)
ink = np.zeros((H*2, W*2), np.float32); dent = np.zeros_like(ink); skips = np.random.default_rng(5)
def pen(P, press):
    """one stroke: slower in the turns (more ink), fast on the straights (it skips), a blot where it lands"""
    P = curve(P, max(24, int(np.abs(np.diff(P, axis=0)).sum()/3))); P += np.stack([np.interp(np.arange(len(P)), np.linspace(0, len(P), 7), rng.normal(0, 1.6, 7)) for _ in (0, 1)], 1); v = np.linalg.norm(np.gradient(P, axis=0), axis=1); v = gaussian_filter(v, 3)/max(v.mean(), 1e-6)
    s = skips.random(); dry = np.interp(np.arange(len(P)), np.linspace(0, len(P), 9), skips.random(9))
    for i in range(len(P)-1):
        end = min(1, i/5, (len(P)-1-i)/4+.25); w = np.clip(5.4-1.7*(v[i]-1), 3, 7.4)*press*(.6+.4*end); a = np.clip(1.02-.26*(v[i]-1), .5, 1)*(.32 if dry[i] > .86 and v[i] > .9 else 1)
        A, B = [tuple(int(round(c*16)) for c in P[k]) for k in (i, i+1)]; t = np.zeros((1,), np.float32)
        x0, y0 = int(max(0, min(P[i][0], P[i+1][0])-9)), int(max(0, min(P[i][1], P[i+1][1])-9)); x1, y1 = int(max(P[i][0], P[i+1][0])+10), int(max(P[i][1], P[i+1][1])+10); box = np.zeros((max(1, y1-y0), max(1, x1-x0)), np.float32)
        cv2.line(box, (A[0]-x0*16, A[1]-y0*16), (B[0]-x0*16, B[1]-y0*16), float(a), max(1, int(round(w))), cv2.LINE_AA, 4); sl = ink[y0:y1, x0:x1]; b = box[:sl.shape[0], :sl.shape[1]]; np.maximum(sl, b, out=sl); dl = dent[y0:y1, x0:x1]; np.maximum(dl, (b > .1).astype(np.float32), out=dl)
    if skips.random() < .3: cv2.circle(ink, tuple(int(c) for c in P[0]), int(3.6*press+1), 1.0, -1, cv2.LINE_AA)
def word(text, x, y, size, slope):
    for ch in text:
        k = size*rng.normal(1, .075); wob = rng.normal(0, size*.075); lean = .20+rng.normal(0, .06); turn = rng.normal(0, .045)
        for st in L[ch]:
            q = np.array(st)+rng.normal(0, .045, (len(st), 2)); q[:, 0] += q[:, 1]*lean; c, s = math.cos(turn), math.sin(turn); q = q@np.array([[c, s], [-s, c]])
            pen(np.stack([x+q[:, 0]*k, y+wob+(x-150)*slope-q[:, 1]*k], 1), rng.uniform(.9, 1.12))
        x += WIDE[ch]*k*rng.normal(1.04, .07)+size*.10
    return x
lines = [("Stay together,", 210, 760, 122, -.045), ("and travel in", 262, 1150, 116, -.02), ("straight lines", 196, 1560, 120, .018)]
for text, x, y, size, slope in lines:
    for w in text.split(" "): x = word(w, x, y, size, slope)+size*rng.uniform(.62, .85)
s = np.stack([200+np.linspace(0, 1, 5)*980, 1700+np.array([10, -8, 6, -14, 2])*1.0], 1); pen(s, 1.05); pen(s[::-1]+np.array([14, 26]), .9)  # underlined, twice, the second time without lifting the pen
warp = lambda im: cv2.resize(im, (W, H), interpolation=cv2.INTER_AREA)
ink, dent = warp(ink), gaussian_filter(warp(dent), 1.2)
# ---- the page
yy, xx = np.mgrid[0:H, 0:W].astype(np.float32); u, v = xx/W, yy/H
edge = np.minimum.reduce([xx+14*noise(9, 5, 11), W-xx+18*noise(11, 5, 12), H-yy+16*noise(9, 5, 13), yy-30+34*noise(16, 6, 14)])  # (torn along the top)
corner = np.hypot(xx-W, (yy-H)*1.0)+60*noise(5, 5, 15); gone = np.minimum(edge, corner-150)
alpha = sm(6, 11, gone)
folds = [("v", .505, 1.0), ("h", .345, .9), ("h", .69, .75)]; crease = np.zeros((H, W), np.float32); relief = np.zeros((H, W), np.float32)
for k, (d, p, a) in enumerate(folds):
    q = (u-p)*W+7*noise(3, 4, 20+k) if d == "v" else (v-p)*H+7*noise(3, 4, 20+k); crease = np.maximum(crease, a*np.exp(-(q/2.6)**2)); relief += a*(1 if k % 2 else -1)*np.exp(-np.abs(q)/46)*5
r2 = np.random.default_rng(77)
for _ in range(46):  # crumpled once in a fist
    a = r2.uniform(0, math.pi); c = r2.uniform(0, 1, 2)*[W, H]; q = (xx-c[0])*math.sin(a)-(yy-c[1])*math.cos(a)+16*noise(4, 3, r2.integers(1 << 30)); al = (xx-c[0])*math.cos(a)+(yy-c[1])*math.sin(a); m = sm(1, .3, np.abs(al)/r2.uniform(110, 380)); g = r2.uniform(.15, .5); crease = np.maximum(crease, g*m*np.exp(-(q/1.7)**2)); relief += g*m*r2.choice([-1, 1])*np.exp(-np.abs(q)/22)*3
fib = noise(230, 2, 31); mot = noise(4, 6, 32); base = np.array([.735, .675, .545])[None, None]*(1+.05*fib+.10*mot)[..., None]
over = lambda c, m, rgb: c*(1-m[..., None])+np.array(rgb)*m[..., None]
for k in range(17): q = yy-(205+k*61+3*noise(3, 3, 50)); base = over(base, np.exp(-(q/1.3)**2)*.30*(1-.5*sm(-.2, .6, mot)), [.42, .47, .52])  # faint printed rules, nobody kept to them
damp = sm(.74, .98, v+.10*noise(5, 5, 33)+.16*u); tide = np.exp(-((v+.10*noise(5, 5, 33)+.16*u-.83)/.008)**2)*.7
base = over(base, damp*.42, [.44, .37, .255]); base = over(base, tide*.55, [.36, .265, .15]); base = over(base, sm(70, 0, gone)*.45, [.43, .335, .2])
dirt = sm(.3, .95, noise(6, 6, 34))*.34; base = over(base, dirt, [.36, .31, .235]); base = over(base, np.clip(crease, 0, 1)*.42, [.38, .31, .215]); base = over(base, np.clip(crease-.7, 0, 1)*1.4, [.80, .76, .66])
for cx, cy, a, z in ((880, 1010, .5, 62), (840, 1075, .35, 56), (120, 1120, -.4, 66)):  # whose thumbs
    c, s_ = math.cos(a), math.sin(a); X, Y = ((xx-cx)*c+(yy-cy)*s_)/z, (-(xx-cx)*s_+(yy-cy)*c)/(z*1.35); R = np.hypot(X, Y); base = over(base, sm(1.05, .7, R)*(.5+.5*np.sin((R+.035*np.sin(3*np.arctan2(Y, X)))*34))*.34*(.6+.4*noise(9, 3, 36)), [.24, .195, .14])
run = gaussian_filter(ink, (9, 5))*damp*1.1; fade = np.clip(1-.5*np.clip(crease, 0, 1)-.22*sm(.1, .8, noise(14, 5, 41)), .3, 1)
base = over(base, np.clip(run*.55, 0, .5), [.16, .19, .32]); col = over(base, np.clip(ink*fade*(.86+.16*fib), 0, .96), [.075, .085, .16])
h = relief+.10*fib-1.1*dent*.35+1.2*mot; gx, gy = np.gradient(h, axis=1), -np.gradient(h, axis=0); n = np.stack([-gx*.9, -gy*.9, np.ones_like(h)], -1); n /= np.linalg.norm(n, axis=-1, keepdims=True)
rough = np.clip(.86-.25*damp-.12*ink, .4, 1)
rgba = np.dstack([(np.clip(col, 0, 1)*255), alpha*255]).astype(np.uint8); cv2.imwrite("tex/Note_color.png", cv2.cvtColor(rgba, cv2.COLOR_RGBA2BGRA)); cv2.imwrite("tex/Note_normal.jpg", ((n*.5+.5)*255).astype(np.uint8)[..., ::-1], [1, 94]); cv2.imwrite("tex/Note_rough.jpg", (rough*255).astype(np.uint8), [1, 92])
if __name__ == "__main__":
    import bpy
    bpy.ops.wm.read_factory_settings(use_empty=True); nx, ny = 28, 36; w, hh = .8, .8*H/W; V, F, UV = [], [], []; bend = gaussian_filter(relief, 8)
    for side in (1, -1):
        for j in range(ny+1):
            for i in range(nx+1):
                a, b = i/nx, j/ny; z = float(bend[min(H-1, int((1-b)*(H-1))), min(W-1, int(a*(W-1)))])*.0042; z += .035*(a-.5)**2*4*.6+.02*math.sin(b*5)-.055*max(0, a+b-1.62)**1.5*4; V.append(((a-.5)*w, -z-side*.0022, b*hh-hh/2)); UV.append((a, b))
        o = 0 if side == 1 else (nx+1)*(ny+1)
        for j in range(ny):
            for i in range(nx): q = [o+j*(nx+1)+i, o+j*(nx+1)+i+1, o+(j+1)*(nx+1)+i+1, o+(j+1)*(nx+1)+i]; F.append(q if side == 1 else q[::-1])
    me = bpy.data.meshes.new("Note"); me.from_pydata(V, [], F); uv = me.uv_layers.new(name="UVMap")
    for l in me.loops: uv.data[l.index].uv = UV[l.vertex_index]
    for p in me.polygons: p.use_smooth = True
    ob = bpy.data.objects.new("Note", me); bpy.context.collection.objects.link(ob); m = bpy.data.materials.new("Note"); m.use_nodes = True; nt = m.node_tree; b = nt.nodes["Principled BSDF"]; me.materials.append(m)
    def img(f, cs): t = nt.nodes.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(os.path.abspath("tex/"+f)); t.image.colorspace_settings.name = cs; return t
    c = img("Note_color.png", "sRGB"); nt.links.new(c.outputs[0], b.inputs["Base Color"]); nt.links.new(c.outputs[1], b.inputs["Alpha"]); nt.links.new(img("Note_rough.jpg", "Non-Color").outputs[0], b.inputs["Roughness"]); q = nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(img("Note_normal.jpg", "Non-Color").outputs[0], q.inputs["Color"]); nt.links.new(q.outputs[0], b.inputs["Normal"])
    bpy.ops.export_scene.gltf(filepath=os.path.abspath("out/DeepNote.glb"), export_format="GLB"); print("note", len(me.polygons)*2, "tris")
