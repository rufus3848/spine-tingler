"""Deep Catacombs kit: every surface is sculpted as a height field (studs). The same field gives the mesh its shape and
the colour / normal / roughness maps their detail, so relief and texture always agree."""
import numpy as np, cv2
from scipy.spatial import cKDTree
from scipy.ndimage import gaussian_filter, map_coordinates
RES = 1024

def noise(rng, shape, cells, octaves=5, gain=.5):
    """fractal noise, about -1..1; cells = (rows, cols) of the coarsest octave"""
    out = np.zeros(shape, np.float32); amp = 1.; tot = 0
    for o in range(octaves):
        r, c = max(2, int(cells[0]*2**o)), max(2, int(cells[1]*2**o))
        g = rng.random((min(r+3, shape[0]), min(c+3, shape[1]))).astype(np.float32)*2-1
        out += amp*cv2.resize(g, (shape[1], shape[0]), interpolation=cv2.INTER_CUBIC); tot += amp; amp *= gain
    return out/tot*1.6

def grid(W, H, n=RES):
    x = (np.arange(n)+.5)/n*W; y = (1-(np.arange(n)+.5)/n)*H      # row 0 = top
    return np.meshgrid(x.astype(np.float32), y.astype(np.float32))

def cells(X, Y, pts, scale):
    """Voronoi with a stretched metric: nearest id, F1, F2-F1 (studs, roughly the distance to the joint)"""
    q = np.stack([X.ravel()*scale[0], Y.ravel()*scale[1]], 1)
    d, i = cKDTree(pts*np.array(scale)).query(q, k=2, workers=2)
    return i[:, 0].reshape(X.shape), d[:, 0].reshape(X.shape), (d[:, 1]-d[:, 0]).reshape(X.shape)

def smooth(a, b, x):
    t = np.clip((x-a)/(b-a), 0, 1); return t*t*(3-2*t)

def rows(rng, W, H, rh, sw, jitter=.3):
    """stone centres in uneven courses"""
    pts = []; y = -rh
    while y < H+rh:
        h = rh*rng.uniform(.7, 1.35); x = -rng.uniform(0, sw)
        while x < W+sw:
            w = sw*rng.uniform(.55, 1.5); pts.append((x+w/2, y+h/2+rng.normal(0, h*jitter*.5))); x += w
        y += h
    return np.array(pts)

# ---------------------------------------------------------------- walls (8 x 10 studs, +height = into the tunnel)
def blocks(rng, X, Y, items, floor_h, warp=.12):
    """lays faceted stones over each other: each is the lowest of its sloping sides and its tilted top; the highest stone wins"""
    s = X.shape; W, H = X.max(), Y.max(); px = s[1]/W; py = s[0]/H; h = floor_h.copy(); ident = np.zeros(s, int); gap = np.ones(s, np.float32)
    wx, wy = noise(rng, s, (11, 9), 5)*warp, noise(rng, s, (11, 9), 5)*warp; fine = noise(rng, s, (30, 24), 5)
    for k, (cx, cy, a, b, rot, out, tx, ty, steep, m) in enumerate(items, 1):
        R = 1.5*max(a, b); x0, x1 = int(max(0, (cx-R)*px)), int(min(s[1], (cx+R)*px)); y0, y1 = int(max(0, s[0]-(cy+R)*py)), int(min(s[0], s[0]-(cy-R)*py))
        if x1-x0 < 3 or y1-y0 < 3: continue
        sl = np.s_[y0:y1, x0:x1]; dx, dy = X[sl]+wx[sl]-cx, Y[sl]+wy[sl]-cy; c, q = np.cos(rot), np.sin(rot); u, v = (dx*c+dy*q)/a, (-dx*q+dy*c)/b
        th = (np.arange(m)+rng.uniform(-.38, .38, m))/m*2*np.pi+rng.uniform(0, 6.28); side = np.full(u.shape, 9., np.float32)
        for t in th: side = np.minimum(side, rng.uniform(.72, 1.02)-(u*np.cos(t)+v*np.sin(t)))
        sidez = side*min(a, b)*steep
        t2 = rng.uniform(0, 6.28); top = out+tx*dx+ty*dy; bev = out+.10+rng.uniform(.15, .5)*(dx*np.cos(t2)+dy*np.sin(t2))      # a second facet breaks the top
        z = np.minimum(np.minimum(top, bev), out-.55+sidez)+.06*fine[sl]
        ok = (side > 0) & (z > h[sl]); h[sl] = np.where(ok, z, h[sl]); ident[sl] = np.where(ok, k, ident[sl]); gap[sl] = np.where(ok, 1-smooth(.0, .16, side*min(a, b)), gap[sl])
    return h, ident, gap

def hague(seed, W=8, H=10, hole=False):
    """dry-stone packing (hague), after the owner's photograph: rough flat stones lapped over each other like scales,
    each one's lower lip hanging proud of the next"""
    rng = np.random.default_rng(seed); X, Y = grid(W, H); s = X.shape; items = []; y = -.3
    lean = rng.uniform(-.12, .12)
    while y < H+.4:                                               # laid from the bottom up, each course biting over the last
        x = -rng.uniform(0, 1.2); rh = rng.uniform(.36, .62)
        while x < W+.8:
            w = rng.choice([.45, .62, .85, 1.1], p=[.2, .35, .32, .13])*rng.uniform(.85, 1.2)
            items.append((x+w*.8, y+rng.normal(0, .1), w, rh*rng.uniform(.8, 1.45), rng.normal(lean, .22), rng.uniform(0, .5), rng.normal(0, .16), rng.uniform(-.95, -.25), rng.uniform(1.3, 2.6), int(rng.integers(5, 8)))); x += w*rng.uniform(1.25, 1.6)
        y += rh*rng.uniform(.95, 1.25)
    order = rng.permutation(len(items)); items = [items[i] for i in order]
    base = np.full(s, -.55, np.float32)+.12*noise(rng, s, (8, 8), 4)
    h, i, g = blocks(rng, X, Y, items, base)
    if hole:                                                      # a stretch that has fallen out, loose fill showing behind
        d = np.hypot((X-W*.52)/2.4, (Y-H*.52)/2.0)+.25*noise(rng, s, (5, 5), 4); k = 1-smooth(.7, .95, d)
        fill = [(rng.uniform(1, W-1), rng.uniform(2, H-2), *(rng.uniform(.18, .5)*np.array([1.2, .9])), rng.uniform(0, 3), rng.uniform(-.1, .3), rng.normal(0, .4), rng.normal(-.2, .4), 2., 6) for _ in range(170)]
        h2, i2, g2 = blocks(rng, X, Y, fill, np.full(s, -.4, np.float32)); h = h*(1-k)+(h2-1.0)*k; i = np.where(k > .5, i2+len(items), i); g = np.maximum(g*(1-k)+g2*k, k*.25)
    h += .15*noise(rng, s, (2, 2), 2)
    return dict(h=h, id=i, n=len(items)+175, joint=g*.8, W=W, H=H, rng=rng, kind="hague")

def cut(seed, W=8, H=10):
    """a quarryman's face: flat beds, pick strokes, splits, spalled corners"""
    rng = np.random.default_rng(seed); X, Y = grid(W, H); s = X.shape
    h = .22*noise(rng, s, (2, 2), 3)+.05*noise(rng, s, (12, 10), 5)
    yy = Y+.18*noise(rng, s, (2, 3), 3); joint = np.zeros(s, np.float32); bid = np.zeros(s, int)
    b = rng.uniform(.9, 1.6)
    while b < H:                                                  # the natural beds of the limestone
        step = rng.uniform(-.14, .2); h += step*smooth(-.03, .05, yy-b); bid += (yy > b)
        g = np.exp(-((yy-b)/rng.uniform(.025, .06))**2); m = .35+.65*smooth(-.3, .4, noise(rng, s, (2, 7), 3)); h -= .10*g*m; joint = np.maximum(joint, g*.45*m); b += rng.uniform(.8, 2.8)
    img = np.zeros(s, np.float32)                                 # pick strokes, slanting, in runs
    for _ in range(560):
        cx, cy = rng.uniform(0, RES), rng.uniform(0, RES); a = np.deg2rad(rng.normal(62, 9)); L = rng.uniform(18, 60)
        cv2.line(img, (int(cx), int(cy)), (int(cx+L*np.cos(a)), int(cy+L*np.sin(a))), float(rng.uniform(.4, 1)), int(rng.integers(2, 5)), cv2.LINE_AA)
    pick = gaussian_filter(img, 1.3)*np.clip(.55+noise(rng, s, (3, 3), 2), 0, 1); h -= .075*pick
    for _ in range(int(rng.integers(1, 3))):                      # cracks running up through the beds
        x0 = rng.uniform(.8, W-.8); line = x0+.5*noise(rng, (s[0], 2), (5, 2), 5)[:, :1]+rng.uniform(-.1, .1)*(Y[:, :1]-H/2)
        g = np.exp(-((X-line)/rng.uniform(.018, .04))**2)*smooth(-.35, .15, noise(rng, s, (5, 2), 3)); h -= .2*g; joint = np.maximum(joint, g*.7)
        h += rng.uniform(-.12, .12)*(X > line)
    sp = smooth(.2, .75, noise(rng, s, (3, 4), 6)); h -= sp*(.32+.22*noise(rng, s, (9, 9), 5)); 
    return dict(h=h, id=bid, n=40, joint=joint, fresh=sp, W=W, H=H, rng=rng, kind="cut")

def broken(seed, W=8, H=10, size=1.5, amp=1.):
    """rock that broke by itself: angular blocks and ledges standing out of the bed, splits in shadow"""
    rng = np.random.default_rng(seed); X, Y = grid(W, H); s = X.shape; items = []
    for sz, n, o in ((size*1.25, int(W*H/6), (-.35, .45)), (size*.6, int(W*H/1.6), (-.45, .4)), (size*.28, int(W*H/1.1), (-.5, .15))):
        for _ in range(n):
            items.append((rng.uniform(-.5, W+.5), rng.uniform(-.5, H+.5), sz*rng.uniform(.8, 1.5), sz*rng.uniform(.5, .95), rng.normal(.12, .3), amp*rng.uniform(*o), rng.normal(0, .26), rng.normal(-.2, .26), rng.uniform(1.4, 3.2), int(rng.integers(4, 7))))
    base = -.55*amp+.35*amp*noise(rng, s, (4, 3), 5)
    h, i, g = blocks(rng, X, Y, items, base.astype(np.float32), .1)
    h += .05*noise(rng, s, (18, 18), 6)+.02*np.sin(Y*11+3*noise(rng, s, (3, 3), 3))
    return dict(h=np.clip(h, -1.2, 1.2), id=i, n=len(items), joint=np.where(i > 0, g*.55, .15), W=W, H=H, rng=rng, kind="broken")

def masonry(seed, W=8, H=10):
    """an inspection wall: coursed rubble blocks bedded in lime, weathered hollow, one or two blocks lost"""
    rng = np.random.default_rng(seed); X, Y = grid(W, H); s = X.shape
    wx, wy = noise(rng, s, (6, 6), 4)*.07, noise(rng, s, (6, 6), 4)*.06; x, y = X+wx, Y+wy
    h = np.zeros(s, np.float32); ident = np.zeros(s, int); e = np.zeros(s, np.float32); n = 0; yb = -.3
    while yb < H+.5:
        ch = rng.uniform(.72, 1.12); xb = -rng.uniform(0, 1.6)
        while xb < W+.5:
            cw = rng.uniform(1.1, 2.3); m = (x >= xb) & (x < xb+cw) & (y >= yb) & (y < yb+ch); n += 1
            d = np.minimum(np.minimum(x-xb, xb+cw-x), np.minimum(y-yb, yb+ch-y)); lost = rng.random() < .05
            v = -.75 if lost else rng.uniform(-.05, .24); v2 = v+rng.normal(0, .06)*(x-xb-cw/2)+rng.normal(0, .08)*(y-yb-ch/2)
            h[m] = (v2*np.ones(s))[m]; ident[m] = n; e[m] = d[m]; xb += cw
        yb += ch
    k = smooth(.0, .10, e+.03*noise(rng, s, (20, 20), 4)); h = h*k+(-.17)*(1-k)
    h += .06*noise(rng, s, (16, 16), 6)-.13*smooth(.3, .6, noise(rng, s, (8, 8), 5))
    return dict(h=h, id=ident, n=n+1, joint=(1-k)*.38, W=W, H=H, rng=rng, kind="masonry")

# ---------------------------------------------------------------- ceilings and floors (12 x 12, +height = into the tunnel)
def ceiling(seed, rough=False, W=12, H=12):
    rng = np.random.default_rng(seed); X, Y = grid(W, H); s = X.shape
    h = .14*noise(rng, s, (2, 2), 3)+.035*noise(rng, s, (26, 26), 5)
    dim = np.clip(noise(rng, s, (30, 30), 2)-.25, 0, 1); h -= .08*dim       # the dimpled underside in the photograph
    joint = np.zeros(s, np.float32); fresh = np.zeros(s, np.float32); bid = np.zeros(s, int)
    for k in range(3 if rough else 1):
        a = rng.uniform(0, np.pi); c = rng.uniform(-3, 3); d = (X-W/2)*np.cos(a)+(Y-H/2)*np.sin(a)-c+.4*noise(rng, s, (4, 4), 5)
        g = np.exp(-(d/.03)**2)*smooth(-.5, .2, noise(rng, s, (4, 4), 3)); h -= .2*g; joint = np.maximum(joint, g); h += rng.uniform(-.06, .06)*(d > 0); bid += d > 0
    if rough:
        b = broken(seed+90, W, H, 2.6, .62); m = smooth(-.15, .25, noise(rng, s, (3, 3), 4)); h = h*(1-m)+(b["h"]-.25)*m; fresh = m*.6; joint = np.maximum(joint, b["joint"]*m)
    return dict(h=h, id=bid, n=9, joint=joint, fresh=fresh, W=W, H=H, rng=rng, kind="ceiling")

def floor(seed, stones=.5, W=12, H=12):
    rng = np.random.default_rng(seed); X, Y = grid(W, H); s = X.shape
    h = .13*noise(rng, s, (3, 3), 4)+.03*noise(rng, s, (40, 40), 4); st = np.zeros(s, np.float32); ident = np.zeros(s, int); n0 = 1
    for sz, dens, up in ((1.1, .35, .34), (.5, .55, .2), (.24, .6, .1)):
        n = int(W*H/(sz*sz)); P = np.stack([rng.uniform(0, W, n), rng.uniform(0, H, n)], 1); w = noise(rng, s, (12, 12), 3)*sz*.2
        i, f, e = cells(X+w, Y-w, P, (1, 1)); on = rng.random(n) < dens*stones; r = rng.uniform(.28, .5, n)*sz
        d = 1-np.clip(f/r[i], 0, 1); g = rng.normal(0, .16, (n, 2)); body = smooth(0, .35, d)*on[i]
        top = up*rng.uniform(.4, 1, n)[i]+g[i, 0]*(X-P[i, 0])+g[i, 1]*(Y-P[i, 1])+.04*noise(rng, s, (30, 30), 4)
        h = np.maximum(h, h*(1-body)+(h*.4+top)*body); st = np.maximum(st, body); ident = np.where(body > .4, i+n0, ident); n0 += n
    return dict(h=h, id=ident, n=n0+1, joint=np.zeros(s, np.float32), stone=st, W=W, H=H, rng=rng, kind="floor")

def rubble(seed, W, H, base, sizes=(1.7, .8, .35)):
    """heaped fallen limestone over `base` (a height array, studs)"""
    rng = np.random.default_rng(seed); X, Y = grid(W, H); s = X.shape; h = base+.1*noise(rng, s, (6, 6), 4); ident = np.zeros(s, int); n0 = 1; joint = np.ones(s, np.float32)
    live = smooth(.05, .5, base)
    for sz in sizes:
        n = int(W*H/(sz*sz)*1.15); P = np.stack([rng.uniform(0, W, n), rng.uniform(0, H, n)], 1); w = noise(rng, s, (9, 9), 4)*sz*.25
        i, f, e = cells(X+w, Y-w, P, (1, 1)); r = rng.uniform(.38, .62, n)*sz; on = rng.random(n) < .62
        d = 1-np.clip(f/r[i], 0, 1); g = rng.normal(0, .42, (n, 2)); body = smooth(0, .22, d)*on[i]*live
        top = base+sz*.42*rng.uniform(.4, 1, n)[i]+g[i, 0]*(X-P[i, 0])+g[i, 1]*(Y-P[i, 1])+.07*noise(rng, s, (16, 16), 5)*sz
        nh = np.where(body > 0, h*(1-body)+top*body, h); up = nh > h; h = np.where(up, nh, h); ident = np.where(up & (body > .5), i+n0, ident); joint = np.where(up, 1-body, joint); n0 += n
    return dict(h=h, id=ident, n=n0+1, joint=joint*.7*live, stone=(ident > 0).astype(np.float32), W=W, H=H, rng=rng, kind="rubble")

# ---------------------------------------------------------------- maps
def speckle(rng, s, n, lo, hi):
    """n little flecks, lo..hi pixels long, soft edged: shell fragments, pores"""
    im = np.zeros(s, np.float32)
    for x, y, a, l, w in zip(rng.integers(0, s[1], n), rng.integers(0, s[0], n), rng.normal(0, 24, n), rng.uniform(lo, hi, n), rng.uniform(.25, .6, n)):
        cv2.ellipse(im, (int(x), int(y)), (max(1, int(l)), max(1, int(l*w))), float(a), 0, 360, float(.5+.5*rng.random()), -1, cv2.LINE_AA)
    return cv2.GaussianBlur(im, (0, 0), .7)

def maps(r, seed=0, wet=False):
    """Lutetian limestone as it is under Paris: pale, grey to buff, laid down in thin beds full of broken shell. Iron has bled
    into it, two centuries of lamp soot lie on what sticks out, and where water runs it leaves a white skin of calcite."""
    h, rng, s = r["h"].astype(np.float32), r["rng"], r["h"].shape; px = r["W"]/s[1]; py = r["H"]/s[0]
    kind = r["kind"]; upright = kind in ("hague", "cut", "masonry", "broken"); Y = np.linspace(1, 0, s[0], dtype=np.float32)[:, None]
    ident = np.clip(r["id"], 0, r["n"]+1); fine = noise(rng, s, (60, 60), 4); grain = noise(rng, s, (300, 300), 2); big = noise(rng, s, (3, 3), 4)
    # beds: level in the living rock, tipped a little differently in every loose stone
    tilt = (rng.random(r["n"]+2)-.5)[ident]*(0 if kind == "cut" else .9); X = np.linspace(0, 1, s[1], dtype=np.float32)[None]
    t = (Y+X*tilt+rng.random(r["n"]+2)[ident])*r["H"]+.16*noise(rng, s, (4, 4), 4)
    beds = np.sin(t*7.5+2.2*np.sin(t*2.3))*.6+np.sin(t*23+3*np.sin(t*5.1))*.4
    shell, pore = speckle(rng, s, 5200, 1.5, 6), speckle(rng, s, 6500, .8, 2.6)
    micro = .010*grain+.012*fine+.010*np.clip(beds, -.4, 1)*(1 if upright else .4)+.020*shell-.030*pore
    d = h-gaussian_filter(h, 7)*.55+micro
    gx = np.gradient(d, axis=1)/px; gy = -np.gradient(d, axis=0)/py
    k = .9; n = np.stack([-gx*k, -gy*k, np.ones(s, np.float32)], -1); n /= np.linalg.norm(n, axis=-1, keepdims=True)
    cav = np.clip((gaussian_filter(h, 14)-h)*2.0, 0, 1); cav2 = np.clip((gaussian_filter(h, 4)-h)*6, 0, 1); ridge = np.clip((h-gaussian_filter(h, 5))*5, 0, 1)
    a, b, c = np.array([.615, .585, .515]), np.array([.475, .455, .410]), np.array([.745, .720, .650])
    v = gaussian_filter(rng.random(r["n"]+2)[ident].astype(np.float32), 1.5); mix = np.clip(.2+.55*v+.3*big, 0, 1)[..., None]
    col = a*(1-mix)+np.where(mix > .5, c, b)*mix; col = col*(1+.085*fine+.075*grain+.055*beds)[..., None]
    over = lambda col, m, rgb: col*(1-m[..., None])+np.array(rgb)*m[..., None]
    if kind in ("floor", "rubble"):
        soil = np.array([.375, .345, .295])*(1+.2*noise(rng, s, (24, 24), 5)+.08*grain)[..., None]; st = r["stone"][..., None]*.85; col = soil*(1-st)+col*.92*st
    if "fresh" in r: col = over(col, r["fresh"]*.4, [.80, .78, .71])
    col = over(col, shell*.34, [.80, .785, .73]); col = over(col, pore*.42, [.27, .25, .22])
    iron = smooth(.30, .85, noise(rng, s, (3, 4), 5))*.24*(1 if upright else .55)+smooth(.4, .95, noise(rng, s, (14, 3), 4))*.20; col = over(col, iron, [.56, .435, .27])  # rust bleeding along the beds
    col = over(col, np.clip(cav*.7+r["joint"]*.75+cav2*.35, 0, 1), [.165, .147, .122])                                                   # clay packed in every hollow
    col = col+(ridge*.09)[..., None]*np.array([1, .98, .92])
    lime = np.zeros(s, np.float32)
    if upright:
        soot = smooth(.15, .75, noise(rng, s, (2, 7), 4))*(.18+.34*smooth(.55, 1, Y)); col = col*(1-soot)[..., None]
        run = gaussian_filter(smooth(.2, .95, noise(rng, s, (1.4, 26), 4)), (18, 2.5))*smooth(.0, .5, Y+.35*big); lime = run*smooth(.2, .7, noise(rng, s, (5, 5), 4))
        col = over(col, lime*.30, [.80, .80, .765]); col = col*(1-.25*smooth(.2, 0, Y))[..., None]                                          # calcite runs; dirt splashed up the foot
    rough = np.clip(.90+.05*fine-.05*ridge+.04*pore, .7, 1)
    # wet: the same stone soaked. Darker, deeper in colour, a film where the water stands or runs, white where it dries
    soak = np.clip(.62+.5*noise(rng, s, (4, 4), 4)+.35*cav+(.35*smooth(.45, 0, Y) if upright else 0), 0, 1); film = smooth(.45, .95, soak+.25*cav)
    if upright: film = np.clip(film+gaussian_filter(smooth(.2, .9, noise(rng, s, (1.2, 22), 4)), (14, 2.5))*.8, 0, 1)
    g = col.mean(-1, keepdims=True); deep = np.clip(g+(col-g)*1.45, 0, 1)*np.array([.385, .375, .345]); wetc = col*(1-soak[..., None])*.86+deep*soak[..., None]
    wetc = over(wetc, lime*.42*(1-film*.5), [.70, .71, .67]); wetc = over(wetc, smooth(.5, .9, noise(rng, s, (5, 5), 5))*film*.16, [.17, .19, .13])  # (and the faintest slime)
    dampR = .46+.55*(np.clip(.78-.58*film+.08*fine+.10*lime, .14, .85)-.14)  # (any shinier and far walls glitter like stars under the torch)
    im = lambda x: (np.clip(x, 0, 1)*255).astype(np.uint8)
    return dict(color=im(col), normal=im(n*.5+.5), rough=im(rough), damp=im(dampR), dampcolor=im(wetc))
def save(name, m, size=None):
    for k, a in m.items():
        a = a[..., ::-1] if a.ndim == 3 else a
        if size or k in ("rough", "damp"): a = cv2.resize(a, (size or 512,)*2, interpolation=cv2.INTER_AREA)
        cv2.imwrite(f"./tex/{name}_{k}.png", a)
