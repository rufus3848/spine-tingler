"""The five stone faces, the fossils and the heaps."""
import numpy as np
from relief import *

def G(u, v, cu, cv, su, sv, rot=0.):
    c, s = np.cos(rot), np.sin(rot); a, b = u-cu, v-cv; return np.exp(-((a*c+b*s)/su)**2-((-a*s+b*c)/sv)**2)
def smax(a, b, k): t = np.clip(.5+.5*(a-b)/k, 0, 1); return b*(1-t)+a*t+k*t*(1-t)

FACES = [ # each its own person: long/broad, brow, mouth, eyes, age
    dict(name="A", seed=101, wide=.80, brow=.20, sad=.05, mouth=.30, open=.0, eye=.115, age=.35, nose=1.0, chin=.13, cheek=.10, turn=.00),
    dict(name="B", seed=102, wide=.72, brow=.13, sad=.13, mouth=.21, open=.75, eye=.135, age=.55, nose=.85, chin=.06, cheek=-.05, turn=.06),
    dict(name="C", seed=103, wide=.90, brow=.27, sad=-.05, mouth=.38, open=.0, eye=.095, age=1.0, nose=1.25, chin=.17, cheek=.14, turn=-.05),
    dict(name="D", seed=104, wide=.74, brow=.11, sad=.08, mouth=.25, open=.16, eye=.13, age=.1, nose=.8, chin=.10, cheek=.06, turn=.04),
    dict(name="E", seed=105, wide=.82, brow=.22, sad=.16, mouth=.33, open=.35, eye=.11, age=.8, nose=1.1, chin=.12, cheek=-.10, turn=-.07),
]
def face(p, W=7, H=8.4):
    rng = np.random.default_rng(p["seed"]); X, Y = grid(W, H); s = X.shape
    rock = broken(p["seed"]+300, W, H, 1.25, .8)
    u = (X-W/2)/2.55+.025*noise(rng, s, (6, 6), 4); v = (Y-H/2)/3.05+.02*noise(rng, s, (6, 6), 4); u = u-p["turn"]*(1-u*u)
    w = p["wide"]*(1-.20*smooth(-.2, -1, v)-.05*smooth(.5, 1, v))
    r2 = (u/w)**2+(v/.99)**2; f = 1.25*np.clip(1-r2, 0, 1)**.52                                            # the head, coming out of the rock
    au = np.abs(u); ex, ey = .335*p["wide"]/.8, .17
    f += p["brow"]*np.exp(-((v-(.315-p["sad"]*(au-.33)*1.2-.10*(au-.3)**2*6))/.075)**2)*smooth(.80, .5, au)*(1-.45*np.exp(-(u/.07)**2))
    f -= .40*G(au, v, ex, ey+.01, .20, .125, -.12)                                                           # sockets
    eye = 1-((au-ex)/(p["eye"]*1.42))**2-((v-ey)/p["eye"])**2
    lid = .25*np.power(np.clip(1-((au-ex)/(p["eye"]*1.75))**2-((v-ey-.005)/(p["eye"]*1.33))**2, 0, 1), .8)
    f += lid; slit = 1-((au-ex)/(p["eye"]*1.45))**2-((v-ey+.012+.05*p["sad"])/(p["eye"]*.70))**2          # the opening between the lids
    ek = smooth(-.10, .30, slit); f = f-.075*ek
    f += .045*ek*np.sqrt(np.clip(slit, 0, 1))
    f += .05*np.exp(-((v-ey-p["eye"]*1.38-.02)/.018)**2)*smooth(.24, .1, np.abs(au-ex))                     # fold over the lid
    nw = .062+.075*smooth(.22, -.13, v); nz = p["nose"]*(.17+.40*smooth(.30, -.12, v))*smooth(-.245, -.165, v)*smooth(.44, .25, v)
    f += nz*np.exp(-(u/nw)**2*1.1)+.16*p["nose"]*G(au, v, .115, -.165, .062, .055)                           # nose, wings, nostrils
    f -= .17*G(au, v, .066, -.222, .034, .022)
    my = -.43; mw = p["mouth"]; mu = u/mw; op = p["open"]; curve = my-.10*p["sad"]*4*mu**2*.5
    lips = np.clip(1-mu**2, 0, 1)**.5; hgt = .022+.13*op
    f += .15*G(u, v, 0, my, mw*1.25, .17)                                                                    # muzzle
    f += .105*np.exp(-((v-curve-hgt-.038*lips)/.036)**2)*lips*(1-.25*np.exp(-(u/.035)**2))+.125*np.exp(-((v-curve+hgt+.045*lips)/.044)**2)*lips
    hole = 1-mu**2*1.05-((v-curve)/(hgt+.004))**2; f -= (.10+.62*op)*smooth(0, .35+.2*op, hole); f -= .07*np.exp(-((v-curve)/.013)**2)*lips
    f -= .035*np.exp(-(u/.028)**2)*smooth(-.36, -.31, v)*smooth(-.235, -.275, v)                              # philtrum
    f += p["chin"]*G(u, v, 0, -.735, .19, .11)-.05*G(u, v, 0, -.60, .2, .035)
    f += p["cheek"]*1.2*G(au, v, .44*p["wide"]/.8, -.05, .17, .11, .5)-.10*G(au, v, .42*p["wide"]/.8, -.38, .11, .2)
    crease = np.exp(-((au-(.17+.30*np.clip(-.10-v, 0, 1)))/.022)**2)*smooth(-.5, -.42, v)*smooth(-.10, -.18, v); f -= (.05+.09*p["age"])*crease
    for k in range(4): f -= .05*p["age"]*np.exp(-((v-.50-.095*k-.05*np.cos(u*4+k))/.013)**2)*smooth(.5, .25, au)
    f -= .05*p["age"]*np.exp(-((au-.055)/.013)**2)*smooth(.28, .33, v)*smooth(.46, .4, v)
    f -= .05*p["age"]*np.exp(-((v-(ey-p["eye"]*1.25-.02-(au-ex)**2*.6))/.018)**2)*smooth(.2, .1, np.abs(au-ex))
    # five thousand wet winters: pitting, lost chips, a split, the edges going back to rough stone
    e1 = noise(rng, s, (5, 5), 6); keep = 1-ek*.85; f += (.045*noise(rng, s, (22, 18), 6)-.10*smooth(.34, .6, e1)*(1-.8*G(au, v, ex, ey, .3, .2)))*keep
    x0 = rng.choice([-1, 1])*rng.uniform(.12, .5); line = x0+.12*noise(rng, (s[0], 2), (7, 2), 5)[:, :1]+.18*v; ck = np.exp(-((u-line)/.008)**2)*smooth(-.3, .2, noise(rng, s, (4, 2), 2)); f -= .13*ck*keep
    m = smooth(1.06, .74, r2+.30*noise(rng, s, (4, 4), 6)+.16*smooth(.3, 1., np.abs(v))); rh = rock["h"]*.8+.42*np.exp(-((r2-1.02)/.42)**2)
    h = rh*(1-m)+smax(f-.05, rh-.30, .16)*m
    d = gaussian_filter(ck.astype(np.float32), 2)
    r = dict(h=h.astype(np.float32), id=np.where(m > .5, 0, rock["id"]+1), n=rock["n"]+2, joint=np.clip(rock["joint"]*(1-m)+ck*.6*m+.65*smooth(0, .3, hole)*m*(op > .1), 0, 1), W=W, H=H, rng=rng, kind="hague")
    # the glow: brightest low in the eye, bleeding into the lids and hairline cracks
    core = np.exp(-((au-ex+.01)/(p['eye']*.62))**2-((v-ey+.012)/(p['eye']*.52))**2); glow = ek*(.10+.95*core)*m*(1-.45*noise(rng, s, (34, 34), 4).clip(0, 1)); halo = gaussian_filter(glow, 16)*.30
    r["glow"] = np.clip(glow+halo+d*.5*np.exp(-((au-ex)/.22)**2-((v-ey)/.2)**2)*m, 0, 1); return r

def heap(seed, W, H, base, big=1.): 
    rng = np.random.default_rng(seed); X, Y = grid(W, H); s = X.shape; items = []; dens = W*H
    for sz, n, o in ((1.0, dens/1.9, .42), (.55, dens*2.0, .30), (.26, dens*4.2, .16)):
        for _ in range(int(n)):
            x, y = rng.uniform(0, W), rng.uniform(0, H); b = base[min(s[0]-1, int((1-y/H)*s[0])), min(s[1]-1, int(x/W*s[1]))]
            if b < .12*rng.uniform(.3, 1.5): continue
            items.append((x, y, sz*big*rng.uniform(.7, 1.4), sz*big*rng.uniform(.55, 1), rng.uniform(0, 6.28), b+o*rng.uniform(.2, 1.5), rng.normal(0, .3), rng.normal(0, .3), rng.uniform(1.6, 3), int(rng.integers(5, 8))))
    items = [items[i] for i in rng.permutation(len(items))]
    h, i, g = blocks(rng, X, Y, items, (base-.5*smooth(.1, .7, base)+.12*noise(rng, s, (8, 8), 5)*smooth(0, .4, base)).astype(np.float32), .08)
    return dict(h=np.maximum(h, 0)-.55*(1-smooth(0, .22, base+.25*(i > 0))), id=i, n=len(items), joint=np.where(i > 0, g*.6, 0), stone=(i > 0).astype(np.float32), W=W, H=H, rng=rng, kind="rubble")
def heaps():
    X, Y = grid(10, 10); rng = np.random.default_rng(9); n = noise(rng, X.shape, (4, 4), 4); d = np.hypot(X-5, Y-5)/4.7+.09*n
    mound = 2.6*np.clip(1-d, 0, 1)**1.1; low = 1.05*np.clip(1-d*1.02, 0, 1)**.8
    X2, _ = grid(7.5, 15.4); fall = 1.0+.55*noise(rng, X2.shape, (3, 3), 4) # (the face of a fall, sculpted square on: build.py leans it back to TILT)
    return dict(Heap=heap(61, 10, 10, mound), Scatter=heap(62, 10, 10, low, .8), Collapse=heap(63, 7.5, 15.4, fall.clip(.45), 1.3))

def slab(seed, W, H, fn, thick=.24):
    """a hand-sized piece of matrix with fossils standing out of it (drawn at 10 x game scale so the stone routines fit)"""
    rng = np.random.default_rng(seed); X, Y = grid(W, H); s = X.shape; th = np.arctan2(Y-H/2, X-W/2)
    rim = (np.hypot((X-W/2)/(W/2), (Y-H/2)/(H/2))+.05*np.cos(th*3+seed)+.04*np.cos(th*7+2*seed)+.05*noise(rng, s, (6, 6), 4)); m = smooth(.97, .80, rim)
    h = .25*noise(rng, s, (3, 3), 4)+.07*noise(rng, s, (24, 24), 5); f, fid = fn(rng, X, Y); h = h+f; col = fid
    return dict(h=(h*m-1.5*(1-m)).astype(np.float32), id=fid, n=60, joint=np.zeros(s, np.float32), mask=m, fossil=np.clip(f*2.2, 0, 1), W=W, H=H, rng=rng, kind="fossil")
def shell(X, Y, cx, cy, L, r, rot, whorls, rng):
    c, q = np.cos(rot), np.sin(rot); u = ((X-cx)*c+(Y-cy)*q)/L; v = -(X-cx)*q+(Y-cy)*c; rad = r*np.clip(1-u, 0, 1)**.9*(u > 0); k = np.clip(1-(v/np.maximum(rad, 1e-3))**2, 0, 1)
    t = np.power(np.clip(1-u, 1e-3, 1), .55)*whorls+v/np.maximum(r, .01)*.22; ph = t % 1
    z = rad*np.sqrt(k)*(1-.32*np.exp(-((ph-.03)/.10)**2)+.10*np.sin(v/np.maximum(rad, .01)*16)*np.exp(-((ph-.62)/.18)**2)); return np.where((u > 0) & (u < 1) & (k > 0), z*.95+.1, 0)
def f_turret(rng, X, Y):
    f = np.zeros_like(X); i = np.zeros(X.shape, int)
    for k, (cx, cy, L, r, a) in enumerate(((1.4, 2.0, 6.6, .85, .35), (8.4, 1.8, 5.6, .7, 2.5), (1.7, 5.4, 4.6, .6, .1), (4.6, 6.9, 4., .5, -.35), (6.2, 1.1, 2.6, .36, 1.5)), 1):
        z = shell(X, Y, cx, cy, L, r, a, 9, rng); i = np.where(z > f, k*7, i); f = np.maximum(f, z)
    return f, i
def f_nummulite(rng, X, Y):
    f = np.zeros_like(X); i = np.zeros(X.shape, int)
    for k in range(1, 46):
        cx, cy, r, sq, a = rng.uniform(.8, 9.2), rng.uniform(.8, 7.2), rng.uniform(.35, .85), rng.uniform(.35, 1), rng.uniform(0, 3); c, q = np.cos(a), np.sin(a)
        u, v = ((X-cx)*c+(Y-cy)*q)/r, (-(X-cx)*q+(Y-cy)*c)/(r*sq); d = np.hypot(u, v); th = np.arctan2(v, u)
        z = r*.55*np.sqrt(np.clip(1-d*d, 0, 1))*(1+.05*np.cos(2*np.pi*(d*7-th/(2*np.pi)))*smooth(.15, .4, d)-.10*np.exp(-(d/.1)**2))+(d < 1)*rng.uniform(0, .25); i = np.where(z > f, k, i); f = np.maximum(f, z)
    return f, i
def f_crab(rng, X, Y):
    x, y = X-5, Y-4.3; ax = np.abs(x); f = np.zeros_like(X)
    def ell(cx, cy, a, b, z, rot=0): c, q = np.cos(rot), np.sin(rot); u, v = ((ax-cx)*c+(y-cy)*q)/a, (-(ax-cx)*q+(y-cy)*c)/b; return z*np.sqrt(np.clip(1-u*u-v*v, 0, 1))
    wid = 2.35*(1+.18*np.clip(y/1.5, -1, 1)); car = 1.0*np.sqrt(np.clip(1-(x/wid)**2-(y/1.65)**2, 0, 1)); car *= 1-.13*np.exp(-((ax-.75-.25*y)/.10)**2)-.12*np.exp(-((y+.2)/.10)**2)*(ax < 1.4)+.06*np.sin(X*17)*np.sin(Y*17); f = np.maximum(f, car)
    for cx, cy, a, b, z, r in ((2.55, 1.35, .75, .36, .5, .9), (2.95, 2.25, .95, .55, .75, 1.9), (2.35, 2.95, .62, .24, .5, 2.5), (2.2, 2.55, .55, .2, .4, 2.3)): f = np.maximum(f, ell(cx, cy, a, b, z, r))
    for k in range(4):
        a = -.05-.42*k; bx, by = 2.0-.12*k, .3-.45*k; kx, ky = bx+1.15*np.cos(a), by+1.15*np.sin(a)+.18; f = np.maximum(f, ell((bx+kx)/2, (by+ky)/2, .72, .22, .42, np.arctan2(ky-by, kx-bx))); f = np.maximum(f, ell(kx+.42, ky-.5, .72, .15, .3, -.95))
    return f, (f > .05).astype(int)*9
def f_urchin(rng, X, Y):
    x, y = X-5, Y-4.1; q = 1-(x/3.1)**2-(y/2.75)**2; z = 2.0*np.sqrt(np.clip(q, 0, 1)); th = np.arctan2(y, x); d = np.hypot(x/3.1, y/2.75)
    for k in range(5):
        a = np.pi/2+k*2*np.pi/5; off = np.abs((th-a+np.pi) % (2*np.pi)-np.pi)*d; wid = .20*np.clip(np.sin(np.clip(d/.86, 0, 1)*np.pi), 0, 1)**.7+.02
        rib = np.exp(-((off-wid)/.032)**2)*(d < .86)*(d > .05); z -= .15*rib*(.55+.45*np.cos(d*150)); z += .05*(off < wid)*(d < .84)
    z += .035*(np.cos(X*22)*np.cos(Y*22)).clip(0, 1)*(q > 0)-.16*np.exp(-(d/.05)**2); return np.maximum(z, 0)*(q > 0), (q > 0).astype(int)*5
FOSSILS = dict(Urchin=(74, 10, 8.2, f_urchin), Turret=(71, 10, 8, f_turret), Nummulite=(72, 10, 8, f_nummulite), Crab=(73, 10, 8.6, f_crab))
def fossil_maps(r):
    m = maps(r); s = r["h"].shape; c = m["color"].astype(np.float32)/255; F = r["fossil"][..., None]; v = (np.random.default_rng(3).random(70)[np.clip(r["id"], 0, 69)]*.25+.85)[..., None]
    cav = np.clip((gaussian_filter(r["h"], 6)-r["h"])*5, 0, 1)[..., None]; bone = np.array([.63, .50, .36])*v*(1-.6*cav); m["color"] = (np.clip(c*(1-F)+bone*F, 0, 1)*255).astype(np.uint8)
    m["rough"] = np.clip(m["rough"]*(1-.45*r["fossil"]), 60, 255).astype(np.uint8); return m

def campanile():
    """Campanile giganteum, whole: relief over a cone. X = round the shell (one turn = 10), Y = apex to mouth"""
    rng = np.random.default_rng(80); X, Y = grid(10, 24); s = X.shape; t = 1-Y/24; ph = (np.power(t+.02, .62)*15+X/10); f = ph % 1
    h = .42*np.sin(np.pi*np.clip(f, 0, 1))**.5-.40*np.exp(-((f)/.05)**2)-.40*np.exp(-((f-1)/.05)**2)+.34*np.exp(-((f-.80)/.12)**2)*(.45+.55*np.cos(X*2*np.pi*1.4+ph*1.1))+.05*np.sin(f*38)
    h = h*(.25+.95*t)+.05*noise(rng, s, (30, 14), 5)-.16*smooth(.42, .62, noise(rng, s, (12, 5), 5))
    return dict(h=h.astype(np.float32), id=np.floor(ph).astype(int), n=40, joint=np.exp(-(f/.045)**2)*.6, fossil=np.ones(s, np.float32), W=10, H=24, rng=rng, kind="fossil")
def plaque(seed, draw):
    """a dressed stone let into the wall, with something cut into it (invented marks in the inspection's style)"""
    rng = np.random.default_rng(seed); W, H = 6, 4; X, Y = grid(W, H); s = X.shape; img = np.zeros((680, 1020), np.uint8); draw(img); img = cv2.GaussianBlur(cv2.resize(img, (RES, RES)), (0, 0), 2.2).astype(np.float32)/255
    e = np.minimum(np.minimum(X, W-X), np.minimum(Y, H-Y))+.10*noise(rng, s, (7, 7), 5); k = smooth(0, .26, e); h = .30*k+.05*noise(rng, s, (14, 14), 6)-.16*smooth(.34, .6, noise(rng, s, (5, 5), 6))*(1-img); keep = np.clip(1.15-.7*smooth(.25, .6, noise(rng, s, (4, 4), 5)), 0, 1)
    return dict(h=(h-.17*img*keep).astype(np.float32), id=np.zeros(s, int), n=3, joint=np.clip(img*keep*1.1, 0, 1)*.95, W=W, H=H, rng=rng, kind="cut")
def _arrow(img):
    cv2.line(img, (250, 350), (790, 330), 255, 34, cv2.LINE_AA); cv2.line(img, (790, 330), (630, 205), 255, 34, cv2.LINE_AA); cv2.line(img, (790, 330), (645, 470), 255, 34, cv2.LINE_AA)
def _date(img):
    cv2.putText(img, "12.G", (260, 300), cv2.FONT_HERSHEY_TRIPLEX, 5.6, 255, 17, cv2.LINE_AA); cv2.putText(img, "1779", (240, 540), cv2.FONT_HERSHEY_TRIPLEX, 6.2, 255, 18, cv2.LINE_AA)
def _tally(img):
    for g in range(4):
        for k in range(4): x = 130+g*205+k*38; cv2.line(img, (x, 190), (x+(-1)**k*9, 480), 255, 13, cv2.LINE_AA)
        if g < 3: cv2.line(img, (105+g*205, 420), (290+g*205, 250), 255, 13, cv2.LINE_AA)
def _eye(img):
    cv2.ellipse(img, (510, 340), (330, 165), 0, 0, 360, 255, 24, cv2.LINE_AA); cv2.circle(img, (510, 340), 92, 255, 24, cv2.LINE_AA)
    for a in range(200, 341, 28): c, q = np.cos(np.radians(a)), np.sin(np.radians(a)); cv2.line(img, (int(510+380*c), int(340+200*q)), (int(510+470*c), int(340+285*q)), 255, 18, cv2.LINE_AA)
PLAQUES = dict(Arrow=(91, _arrow), Date=(92, _date), Tally=(93, _tally), Eye=(94, _eye))
