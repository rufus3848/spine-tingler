# Spine Tingler: draws the Host puzzle's chess pieces (uploaded; ids in HostPuzzleUI PIECE_ICONS).
# Run: python draw_chess.py <out folder>. Re-upload the PNGs and update the ids if you change them.
# Draws six chess piece silhouettes (body + outline layers) as white RGBA PNGs. Pure Python.
import zlib, struct, sys, os
OUT = sys.argv[1]
N = 128          # final size
SS = 3           # supersampling
G = N * SS       # grid size
EDGE = 8         # outline thickness in grid pixels (~2.7 px final)

def rect(x0, y0, x1, y1): return lambda x, y: x0 <= x <= x1 and y0 <= y <= y1
def circ(cx, cy, r): return lambda x, y: (x-cx)**2 + (y-cy)**2 <= r*r
def ell(cx, cy, rx, ry): return lambda x, y: ((x-cx)/rx)**2 + ((y-cy)/ry)**2 <= 1
def poly(*pts):
    def f(x, y):
        inside = False
        n = len(pts)
        for i in range(n):
            x1, y1 = pts[i]; x2, y2 = pts[(i+1) % n]
            if (y1 > y) != (y2 > y) and x < (x2-x1)*(y-y1)/(y2-y1) + x1:
                inside = not inside
        return inside
    return f

BASE = [rect(20, 84, 80, 93), rect(27, 77, 73, 85)]
PIECES = {
    "P": (BASE + [poly((37,78),(63,78),(56,52),(44,52)), ell(50,51,16,5), circ(50,36,13)], []),
    "R": (BASE + [poly((33,78),(67,78),(64,40),(36,40)), rect(27,22,73,41)],
          [rect(38,21,45,30), rect(55,21,62,30)]),
    "B": (BASE + [poly((38,78),(62,78),(56,60),(44,60)), ell(50,59,18,5), ell(50,40,15,19), circ(50,16,5)],
          [poly((52,26),(56,29),(47,43),(43,40))]),
    "N": (BASE + [poly((31,78),(70,78),(69,58),(67,42),(62,27),(55,18),(51,9),(47,17),(37,23),(25,38),(22,47),(27,53),(37,47),(45,44),(39,58))],
          [circ(45,28,3.2)]),
    "Q": (BASE + [poly((33,78),(67,78),(75,33),(25,33)),
                  poly((24,35),(19,17),(33,27),(39,10),(50,25),(61,10),(67,27),(81,17),(76,35)),
                  circ(19,15,4.5), circ(39,8,4.5), circ(61,8,4.5), circ(81,15,4.5), circ(50,22,4)], []),
    "K": (BASE + [poly((33,78),(67,78),(72,36),(28,36)), rect(27,31,73,38), ell(50,31,21,10),
                  rect(46.5,4,53.5,24), rect(39,9,61,16)], []),
}

def raster(shapes, cuts):
    g = bytearray(G*G)
    for j in range(G):
        y = (j + 0.5) * 100 / G
        row = j*G
        for i in range(G):
            x = (i + 0.5) * 100 / G
            if any(s(x, y) for s in shapes) and not any(c(x, y) for c in cuts):
                g[row+i] = 1
    return g

def erode(g, k):
    # separable min filter with a square of half-size k
    tmp = bytearray(G*G)
    for j in range(G):
        row = j*G
        run = [0]*G
        c = 0
        for i in range(G):  # distance to last zero, left pass
            c = c+1 if g[row+i] else 0
            run[i] = c
        c = 0
        for i in range(G-1, -1, -1):
            c = c+1 if g[row+i] else 0
            tmp[row+i] = 1 if min(run[i], c) > k else 0
    out = bytearray(G*G)
    for i in range(G):
        run = [0]*G
        c = 0
        for j in range(G):
            c = c+1 if tmp[j*G+i] else 0
            run[j] = c
        c = 0
        for j in range(G-1, -1, -1):
            c = c+1 if tmp[j*G+i] else 0
            out[j*G+i] = 1 if min(run[j], c) > k else 0
    return out

def down(g):
    a = bytearray(N*N)
    for j in range(N):
        for i in range(N):
            s = 0
            for dj in range(SS):
                base = (j*SS+dj)*G + i*SS
                s += sum(g[base:base+SS])
            a[j*N+i] = round(255 * s / (SS*SS))
    return a

def png(path, alpha):
    raw = bytearray()
    for j in range(N):
        raw.append(0)
        for i in range(N):
            raw += bytes((255, 255, 255, alpha[j*N+i]))
    def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t+d) & 0xffffffff)
    data = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", N, N, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
    open(path, "wb").write(data)

for name, (shapes, cuts) in PIECES.items():
    full = raster(shapes, cuts)
    body = erode(full, EDGE // 2)
    edge = bytearray(1 if full[k] and not body[k] else 0 for k in range(G*G))
    png(os.path.join(OUT, f"piece_{name}_body.png"), down(body))
    png(os.path.join(OUT, f"piece_{name}_edge.png"), down(edge))
    png(os.path.join(OUT, f"piece_{name}_full.png"), down(full))
    print(name, "done")
