"""Sakasama redesign: builds the body, gown, head, hair and skeleton, and skins it.

Run inside Blender (4.0+): exec(open(".../build.py").read()). It works in its own scene called
"Sakasama", so whatever else is open is left alone.
Units: 1 Blender unit = 1 Roblox stud. It faces -Y, its own left is +X, feet on Z = 0.
Every part keeps its own object until texture.py has baked the atlas; export.py joins them.
"""
import bpy, bmesh, math, random, json
from mathutils import Vector, Matrix

OUT = "C:/Users/Tjcol/spine-tingler/assets/SakasamaRedesign"
rnd = random.Random(11)


# ---------------------------------------------------------------------------------- helpers
def smooth(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def scene():
    sc = bpy.data.scenes.get("Sakasama")
    if sc is None and bpy.context.window is None:
        sc = bpy.context.scene  # (run headless: the one scene there is)
        sc.name = "Sakasama"
    if sc is None:
        sc = bpy.data.scenes.new("Sakasama")
    for o in list(sc.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    for coll in (bpy.data.meshes, bpy.data.armatures):
        for d in list(coll):
            if d.users == 0:
                coll.remove(d)
    if bpy.context.window is not None:
        bpy.context.window.scene = sc
    sc.unit_settings.system = "NONE"
    return sc


def link(o):
    bpy.context.scene.collection.objects.link(o)
    return o


def mesh_obj(name, bm):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    return link(bpy.data.objects.new(name, me))


def activate(o):
    for x in bpy.context.scene.objects:
        x.select_set(False)
    o.select_set(True)
    bpy.context.view_layer.objects.active = o


def apply_mods(o):
    activate(o)
    for m in list(o.modifiers):
        bpy.ops.object.modifier_apply(modifier=m.name)


def shade_smooth(o):
    for p in o.data.polygons:
        p.use_smooth = True


def tris(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


# ---------------------------------------------------------------------------------- skeleton
# (head, tail, parent). Its left is +X (suffix L).
B = {}


def bone(name, head, tail, parent=None):
    B[name] = (Vector(head), Vector(tail), parent)


bone("Root", (0, 0, 0), (0, 0, 0.6))
bone("Pelvis", (0, 0.03, 5.5), (0, 0.04, 6.4), "Root")
bone("Spine", (0, 0.04, 6.4), (0, 0.05, 7.4), "Pelvis")
bone("Chest", (0, 0.05, 7.4), (0, 0.03, 8.25), "Spine")
bone("Neck1", (0, 0.03, 8.25), (0, 0.0, 8.55), "Chest")
bone("Neck2", (0, 0.0, 8.55), (0, -0.03, 8.85), "Neck1")
bone("Head", (0, -0.03, 8.85), (0, -0.05, 9.95), "Neck2")
bone("Jaw", (0, 0.06, 9.14), (0, -0.36, 8.9), "Head")

ARM_UP, ARM_FORE = 2.6, 2.5
ARM_ANGLE = math.radians(22)
FINGERS = [  # name, knuckle offset along Y (front = -Y), length
    ("Index", -0.11, 1.0),
    ("Middle", -0.035, 1.12),
    ("Ring", 0.04, 1.02),
    ("Pinky", 0.11, 0.82),
]
for side, s in (("L", 1), ("R", -1)):
    sh = Vector((0.9 * s, 0.04, 8.05))
    d = Vector((math.sin(ARM_ANGLE) * s, 0, -math.cos(ARM_ANGLE)))
    el = sh + d * ARM_UP
    wr = el + d * ARM_FORE
    kn = wr + d * 0.5
    inward = Vector((-s, 0, 0))  # (the palm faces the leg)
    bone("UpperArm" + side, sh, el, "Chest")
    bone("Forearm" + side, el, wr, "UpperArm" + side)
    bone("Hand" + side, wr, kn, "Forearm" + side)
    for fname, off, ln in FINGERS:
        base = kn + Vector((0, off, 0)) + d * (0.02 if fname == "Middle" else 0)
        fd = (d + Vector((0, off * 0.6, 0)) + inward * 0.06).normalized()
        mid = base + fd * ln * 0.55
        tip = mid + (fd + inward * 0.18).normalized() * ln * 0.45
        bone(fname + "1" + side, base, mid, "Hand" + side)
        bone(fname + "2" + side, mid, tip, fname + "1" + side)
    tb = wr + d * 0.14 + Vector((0, -0.09, 0)) + inward * 0.03
    bone("Thumb" + side, tb, tb + (d * 0.42 + Vector((0, -0.22, 0)) + inward * 0.1), "Hand" + side)

    hip = Vector((0.4 * s, 0.03, 5.3))
    knee = Vector((0.43 * s, -0.07, 2.8))
    ankle = Vector((0.45 * s, 0.05, 0.36))
    toe = Vector((0.47 * s, -0.8, 0.07))
    bone("Thigh" + side, hip, knee, "Pelvis")
    bone("Shin" + side, knee, ankle, "Thigh" + side)
    bone("Foot" + side, ankle, toe, "Shin" + side)

# hair: two chains in front (over the face, the curtain that parts) and three down the back
HAIR = {
    "HairFL": [(0.13, -0.6, 9.75), (0.15, -0.62, 8.85), (0.17, -0.6, 7.85), (0.19, -0.58, 6.8)],
    "HairFR": [(-0.13, -0.6, 9.75), (-0.15, -0.62, 8.85), (-0.17, -0.6, 7.85), (-0.19, -0.58, 6.8)],
    "HairBL": [(0.3, 0.38, 9.55), (0.42, 0.5, 8.4), (0.47, 0.5, 7.0), (0.5, 0.5, 5.4)],
    "HairBC": [(0.0, 0.45, 9.55), (0.0, 0.53, 8.4), (0.0, 0.53, 7.0), (0.0, 0.53, 5.3)],
    "HairBR": [(-0.3, 0.38, 9.55), (-0.42, 0.5, 8.4), (-0.47, 0.5, 7.0), (-0.5, 0.5, 5.4)],
}
for chain, pts in HAIR.items():
    parent = "Head"
    for i in range(3):
        bone(f"{chain}{i + 1}", pts[i], pts[i + 1], parent)
        parent = f"{chain}{i + 1}"


def seg_dist(p, a, b):
    ab = b - a
    t = max(0.0, min(1.0, (p - a).dot(ab) / max(ab.length_squared, 1e-9)))
    return (p - (a + ab * t)).length, t


def children(name):
    return [n for n, (_, _, par) in B.items() if par == name]


def weights_auto(o, allowed, power=4.0):
    """Skin weights from distance to the bones: the nearest bone of `allowed` and its parent and
    children share the vertex (so fingers never pull on the finger beside them)."""
    allowed = list(allowed)
    for name in allowed:
        if name not in o.vertex_groups:
            o.vertex_groups.new(name=name)
    for v in o.data.vertices:
        p = o.matrix_world @ v.co
        ds = {n: seg_dist(p, B[n][0], B[n][1])[0] for n in allowed}
        best = min(ds, key=ds.get)
        family = {best, B[best][2], *children(best)} & set(allowed)
        w = {n: 1.0 / (ds[n] + 0.02) ** power for n in family}
        top = sorted(w.items(), key=lambda kv: -kv[1])[:3]
        tot = sum(x for _, x in top)
        for n, x in top:
            o.vertex_groups[n].add([v.index], x / tot, "REPLACE")


def weights_set(o, v_index, wmap):
    wmap = {n: w for n, w in wmap.items() if w > 1e-4}
    top = sorted(wmap.items(), key=lambda kv: -kv[1])[:4]
    tot = sum(x for _, x in top) or 1
    for n, x in top:
        if n not in o.vertex_groups:
            o.vertex_groups.new(name=n)
        o.vertex_groups[n].add([v_index], x / tot, "REPLACE")


def colours(o, fn):
    """Per-vertex colour (the bake reads it): fn(world position, vertex) -> (r, g, b)."""
    me = o.data
    attr = me.color_attributes.new("Paint", "FLOAT_COLOR", "POINT")
    for v in me.vertices:
        c = fn(o.matrix_world @ v.co, v)
        attr.data[v.index].color = (c[0], c[1], c[2], 1.0)
    me.color_attributes.active_color = attr


# ---------------------------------------------------------------------------------- body
def build_body():
    """Thin grey body (skin modifier over a joint skeleton): mostly under the gown; the neck,
    forearms, long-fingered hands, shins and bare feet show."""
    verts, edges, radii = [], [], []

    def V(p, r):
        verts.append(Vector(p))
        radii.append(r if isinstance(r, tuple) else (r, r))
        return len(verts) - 1

    def E(a, b):
        edges.append((a, b))

    pelvis = V((0, 0.04, 5.45), (0.42, 0.3))
    waist = V((0, 0.05, 6.25), (0.34, 0.24))
    chest = V((0, 0.06, 7.25), (0.4, 0.26))
    upper = V((0, 0.05, 7.85), (0.36, 0.24))
    neckb = V((0, 0.03, 8.25), 0.15)
    neckm = V((0, 0.0, 8.6), 0.12)
    neckt = V((0, -0.03, 9.0), 0.12)
    E(pelvis, waist); E(waist, chest); E(chest, upper); E(upper, neckb); E(neckb, neckm); E(neckm, neckt)
    for side, s in (("L", 1), ("R", -1)):
        sh, el = B["UpperArm" + side][0], B["UpperArm" + side][1]
        wr, kn = B["Hand" + side][0], B["Hand" + side][1]
        a = V(sh * 0.55 + Vector((0, 0, 7.95 * 0.45)), 0.16)
        b = V(sh, 0.15)
        c = V(sh.lerp(el, 0.5), 0.12)
        e = V(el, 0.095)
        f = V(el.lerp(wr, 0.45), 0.09)
        w = V(wr, 0.062)
        palm = V(wr.lerp(kn, 0.55), (0.075, 0.05))
        E(upper, a); E(a, b); E(b, c); E(c, e); E(e, f); E(f, w); E(w, palm)
        for fname, _, _ in FINGERS:
            h1, t1 = B[fname + "1" + side][0], B[fname + "1" + side][1]
            t2 = B[fname + "2" + side][1]
            k = V(h1, 0.034)
            m = V(t1, 0.028)
            tip = V(t2, 0.016)
            E(palm, k); E(k, m); E(m, tip)
        th, tt = B["Thumb" + side][0], B["Thumb" + side][1]
        t0 = V(th, 0.036)
        t1 = V(tt, 0.02)
        E(w, t0); E(t0, t1)

        hip, knee = B["Thigh" + side][0], B["Thigh" + side][1]
        ankle, toe = B["Foot" + side][0], B["Foot" + side][1]
        h = V(hip, 0.26)
        tm = V(hip.lerp(knee, 0.5), 0.19)
        k = V(knee, 0.13)
        sm = V(knee.lerp(ankle, 0.45), 0.115)
        an = V(ankle, 0.075)
        heel = V(ankle + Vector((0, 0.13, -0.24)), 0.075)
        ball = V(ankle.lerp(toe, 0.7) + Vector((0, 0, -0.04)), (0.11, 0.05))
        tp = V(toe, (0.08, 0.035))
        E(pelvis, h); E(h, tm); E(tm, k); E(k, sm); E(sm, an); E(an, heel); E(an, ball); E(ball, tp)

    me = bpy.data.meshes.new("BodySkel")
    me.from_pydata([tuple(v) for v in verts], edges, [])
    o = link(bpy.data.objects.new("Body", me))
    o.modifiers.new("Skin", "SKIN")
    sv = me.skin_vertices[0].data
    for i, r in enumerate(radii):
        sv[i].radius = r
    sv[pelvis].use_root = True
    sub = o.modifiers.new("Sub", "SUBSURF")
    sub.levels = 1
    sub.render_levels = 1
    dec = o.modifiers.new("Dec", "DECIMATE")
    dec.ratio = 0.42
    apply_mods(o)
    shade_smooth(o)
    allowed = [n for n in B if n not in ("Root", "Jaw", "Head") and not n.startswith("Hair")]
    weights_auto(o, allowed + ["Head"])

    def paint(p, v):
        # grey-white skin; darker, dirtier toward the fingertips and the feet
        base = Vector((0.4, 0.42, 0.44))
        dark = Vector((0.2, 0.19, 0.19))
        t = 0.0
        if p.z < 0.6:
            t = 0.55 * smooth(0.6, 0.0, p.z)
        for side in ("L", "R"):
            for fname, _, _ in FINGERS:
                tip = B[fname + "2" + side][1]
                t = max(t, 0.85 * smooth(0.28, 0.0, (p - tip).length))
            tip = B["Thumb" + side][1]
            t = max(t, 0.85 * smooth(0.22, 0.0, (p - tip).length))
        return base.lerp(dark, t)

    colours(o, paint)
    return o


# ---------------------------------------------------------------------------------- gown
def ring_profile(z):
    """Half-widths (x, y) of the gown at height z, and its centre y."""
    pts = [  # z, rx, ry
        (1.15, 1.0, 0.78), (2.4, 0.9, 0.68), (3.8, 0.78, 0.58), (5.0, 0.7, 0.5), (5.6, 0.62, 0.44),
        (6.4, 0.5, 0.36), (7.2, 0.56, 0.36), (7.65, 0.64, 0.36), (7.95, 0.62, 0.33), (8.15, 0.46, 0.27), (8.32, 0.28, 0.2),
    ]
    for (z0, x0, y0), (z1, x1, y1) in zip(pts, pts[1:]):
        if z <= z1:
            t = max(0.0, min(1.0, (z - z0) / (z1 - z0)))
            t = t * t * (3 - 2 * t)
            return x0 + (x1 - x0) * t, y0 + (y1 - y0) * t
    return pts[-1][1], pts[-1][2]


def build_gown():
    SEG, ROWS = 36, 26
    bm = bmesh.new()
    rows = []
    z_bot, z_top = 1.2, 8.3
    for j in range(ROWS + 1):
        u = j / ROWS
        z = z_bot + (z_top - z_bot) * (u ** 1.05)
        ring = []
        for i in range(SEG):
            a = 2 * math.pi * i / SEG
            rx, ry = ring_profile(z)
            # folds: long vertical pleats that fade out toward the chest
            fold = 1 + 0.045 * math.sin(a * 9 + 1.3) * smooth(7.0, 2.0, z) + 0.03 * math.sin(a * 5 + 0.4)
            x = math.sin(a) * rx * fold
            y = -math.cos(a) * ry * fold + 0.05
            zz = z
            if j == 0:
                # torn, ragged hem: tatters hanging lower here and there
                zz = z - 0.18 * max(0, math.sin(a * 7 + 0.8)) - 0.3 * max(0, math.sin(a * 3 + 2.1)) ** 3 + rnd.uniform(-0.05, 0.05)
            elif j == 1:
                zz = z - 0.08 * max(0, math.sin(a * 7 + 0.8))
            ring.append(bm.verts.new((x, y, zz)))
        rows.append(ring)
    for j in range(ROWS):
        for i in range(SEG):
            bm.faces.new((rows[j][i], rows[j][(i + 1) % SEG], rows[j + 1][(i + 1) % SEG], rows[j + 1][i]))
    o = mesh_obj("Gown", bm)

    # sleeves: wide, hanging, torn at the cuff (to just past the elbow... and drooping lower)
    for side, s in (("L", 1), ("R", -1)):
        sh, el = B["UpperArm" + side][0], B["UpperArm" + side][1]
        wr = B["Forearm" + side][1]
        d = (el - sh).normalized()
        n1 = Vector((0, 1, 0))
        n2 = d.cross(n1).normalized()
        bm = bmesh.new()
        rows = []
        L = ARM_UP + ARM_FORE * 0.92
        NR, NS = 11, 12
        for j in range(NR + 1):
            u = j / NR
            c = sh - d * 0.15 + d * (L + 0.15) * u
            r = 0.22 - 0.07 * u + 0.06 * smooth(0.85, 1.0, u)
            ring = []
            for i in range(NS):
                a = 2 * math.pi * i / NS
                p = c + n1 * math.cos(a) * r * 0.85 + n2 * math.sin(a) * r
                # the loose cloth sags toward the ground
                if j == NR:
                    p += d * (0.12 * max(0, math.sin(a * 3 + s)) + rnd.uniform(-0.03, 0.03))
                ring.append(bm.verts.new(p))
            rows.append(ring)
        for j in range(NR):
            for i in range(NS):
                bm.faces.new((rows[j][i], rows[j][(i + 1) % NS], rows[j + 1][(i + 1) % NS], rows[j + 1][i]))
        so = mesh_obj("Sleeve" + side, bm)
        activate(so)
        o.select_set(True)
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.join()
    sol = o.modifiers.new("Thick", "SOLIDIFY")
    sol.thickness = 0.045
    sol.offset = -1
    sol.use_even_offset = True
    apply_mods(o)
    shade_smooth(o)

    for v in o.data.vertices:
        p = v.co
        w = {}
        side = None
        for sd, s in (("L", 1), ("R", -1)):
            sh, el = B["UpperArm" + sd][0], B["UpperArm" + sd][1]
            d = (el - sh).normalized()
            along = (p - sh).dot(d)
            radial = ((p - sh) - d * along).length
            if along > -0.05 and radial < 0.45 and abs(p.x) > 0.62:
                side = sd
                k = smooth(ARM_UP - 0.4, ARM_UP + 0.4, along)
                w["UpperArm" + sd] = 1 - k
                w["Forearm" + sd] = k
                # (where the sleeve meets the shoulder it follows the chest a little)
                w["Chest"] = 0.6 * smooth(0.35, -0.05, along)
        if side is None:
            z = p.z
            body = {}
            body["Chest"] = smooth(6.9, 7.6, z)
            body["Spine"] = smooth(5.9, 6.6, z) * (1 - smooth(6.9, 7.6, z))
            body["Pelvis"] = smooth(4.4, 5.6, z) * (1 - smooth(5.9, 6.6, z))
            legs = 1 - smooth(4.4, 5.6, z)
            s = smooth(-0.35, 0.35, p.x)
            shin = smooth(3.2, 1.6, z)
            for sd, sw in (("L", s), ("R", 1 - s)):
                body["Thigh" + sd] = legs * sw * (1 - shin)
                body["Shin" + sd] = legs * sw * shin
            # (the shoulders of the gown lift a little with the arms)
            for sd, sg in (("L", 1), ("R", -1)):
                k = smooth(0.55, 0.85, p.x * sg) * smooth(7.6, 8.0, z)
                if k > 0:
                    body["UpperArm" + sd] = k * 0.5
            w = body
        weights_set(o, v.index, w)

    def paint(p, v):
        white = Vector((0.72, 0.7, 0.64))
        mud = Vector((0.24, 0.2, 0.15))
        grime = smooth(3.0, 1.0, p.z) * 0.85
        n = 0.5 + 0.5 * math.sin(p.x * 7.1 + p.z * 3.3) * math.sin(p.y * 5.7 - p.z * 1.9)
        c = white.lerp(mud, min(1, grime * (0.6 + 0.4 * n)))
        # a dark old stain down the front of the chest
        if p.y < -0.1:
            st = smooth(0.32, 0.05, abs(p.x + 0.08 + 0.05 * math.sin(p.z * 4))) * smooth(5.6, 6.6, p.z) * smooth(8.2, 7.6, p.z)
            c = c.lerp(Vector((0.22, 0.05, 0.04)), st * 0.85)
        return c

    colours(o, paint)
    return o


# ---------------------------------------------------------------------------------- head
HEAD_C = Vector((0, -0.08, 9.4))
HEAD_R = Vector((0.35, 0.45, 0.54))
EYE_L = Vector((0.135, -0.335, 9.46))  # its left eye: wide open, staring
EYE_R = Vector((-0.135, -0.3, 9.44))  # its right: sunk deep, half shut


def build_head():
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=36, v_segments=28, radius=1)
    unit = {}
    for v in bm.verts:
        x, y, z = v.co
        unit[v] = (x, y, z)
        X, Y, Z = x * HEAD_R.x, y * HEAD_R.y, z * HEAD_R.z
        if z < 0:  # a narrow, long jaw
            X *= 1 - 0.46 * (-z) ** 1.3
            Y *= 1 - 0.12 * (-z)
        if y < 0:
            Y *= 0.86  # flatter face
        front = smooth(-0.2, -0.75, y)
        # eye sockets: deep hollows
        for s in (1, -1):
            dx, dz = x - 0.36 * s, z - 0.12
            Y += 0.17 * front * math.exp(-(dx * dx + dz * dz) / 0.06)
            # (cheekbones jutting under each socket)
            cx, cz = x - 0.5 * s, z + 0.08
            Y -= 0.035 * front * math.exp(-(cx * cx + cz * cz) / 0.012)
        # gaunt cheeks
        for s in (1, -1):
            dx, dz = x - 0.55 * s, z + 0.22
            Y += 0.08 * front * math.exp(-(dx * dx + dz * dz) / 0.05)
            X -= 0.03 * s * front * math.exp(-(dx * dx + dz * dz) / 0.05)
        # a thin nose and a heavy brow
        Y -= 0.07 * front * math.exp(-(x * x) / 0.006) * smooth(0.12, 0.0, abs(z + 0.02) - 0.08)
        Y -= 0.03 * front * math.exp(-((z - 0.3) ** 2) / 0.01) * smooth(0.7, 0.2, abs(x))
        # chin pointing forward and down
        Y -= 0.05 * front * smooth(-0.6, -0.9, z)
        # the lips pressed into a thin crack (the jaw pulls it open)
        if y < -0.55 and abs(x) < 0.45:
            pinch = smooth(0.45, 0.2, abs(x))
            if abs(z + 0.294) < 0.03:
                Z -= 0.024 * pinch
            elif abs(z + 0.4) < 0.03:
                Z += 0.02 * pinch
        v.co = HEAD_C + Vector((X, Y, Z))
    # the mouth: a slit in the face that the jaw pulls open
    kill = []
    for f in bm.faces:
        ux = sum(unit[v][0] for v in f.verts) / len(f.verts)
        uy = sum(unit[v][1] for v in f.verts) / len(f.verts)
        uz = sum(unit[v][2] for v in f.verts) / len(f.verts)
        if uy < -0.6 and -0.42 < uz < -0.3 and abs(ux) < 0.42:
            kill.append(f)
    bmesh.ops.delete(bm, geom=kill, context="FACES")
    o = mesh_obj("Head", bm)
    shade_smooth(o)
    mouth_y = {}
    for v in o.data.vertices:
        p = v.co
        u = (p - HEAD_C)
        uz = u.z / HEAD_R.z
        uy = u.y / HEAD_R.y
        jaw = smooth(-0.29, -0.36, uz) * smooth(0.45, -0.1, uy)
        neck = smooth(-0.55, -0.95, uz) * smooth(-0.3, 0.3, uy) * 0.6
        weights_set(o, v.index, {"Head": (1 - jaw) * (1 - neck), "Jaw": jaw, "Neck2": neck * (1 - jaw)})

    def paint(p, v):
        skin = Vector((0.42, 0.44, 0.46))
        u = p - HEAD_C
        c = skin
        # bruised, dark eye sockets
        for e in (EYE_L, EYE_R):
            c = c.lerp(Vector((0.03, 0.02, 0.025)), 0.95 * smooth(0.3, 0.1, (p - e).length))
            # (and a dark streak running down from each, like old tears)
            if p.z < e.z and abs(p.x - e.x - 0.01 * math.sin(p.z * 30)) < 0.025:
                c = c.lerp(Vector((0.12, 0.1, 0.1)), 0.6 * smooth(e.z - 0.45, e.z - 0.05, p.z))
        # grey-blue cracked lips
        lip = smooth(0.07, 0.0, abs(u.z / HEAD_R.z + 0.36) * HEAD_R.z) * smooth(-0.2, -0.45, u.y)
        c = c.lerp(Vector((0.2, 0.2, 0.24)), lip * 0.9)
        # veins at the temples
        vn = abs(math.sin(p.z * 31 + math.sin(p.y * 17) * 2)) < 0.12
        if vn and abs(u.x) > 0.25:
            c = c.lerp(Vector((0.3, 0.32, 0.42)), 0.5)
        return c

    colours(o, paint)

    # the inside of the mouth: dark, wet, deep (top half stays with the head, bottom with the jaw)
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=16, v_segments=10, radius=1)
    for v in bm.verts:
        v.co = Vector((v.co.x * 0.15, v.co.y * 0.2, v.co.z * 0.1)) + Vector((0, -0.17, HEAD_C.z - 0.36 * HEAD_R.z * 1.0))
    mo = mesh_obj("Mouth", bm)
    shade_smooth(mo)
    for v in mo.data.vertices:
        j = smooth(0.03, -0.06, v.co.z - (HEAD_C.z - 0.36 * HEAD_R.z))
        weights_set(mo, v.index, {"Head": 1 - j, "Jaw": j})
    colours(mo, lambda p, v: Vector((0.012, 0.002, 0.003)))

    # teeth: a crooked row top and bottom, yellowed
    bm = bmesh.new()
    tooth_jaw = []
    for row, zoff in (("top", 0.012), ("bottom", -0.05)):
        n = 11 if row == "top" else 10
        for i in range(n):
            a = (i / (n - 1) - 0.5) * 1.6
            ux, uy = math.sin(a) * 0.36, -math.cos(a) * 0.86
            base = HEAD_C + Vector((ux * HEAD_R.x * 0.78, uy * HEAD_R.y * 0.7, -0.36 * HEAD_R.z + zoff))
            h = rnd.uniform(0.03, 0.055) * (1.25 if abs(a) < 0.3 else 1)
            ret = bmesh.ops.create_cube(bm, size=1)
            vs = ret["verts"]
            for v in vs:
                v.co = Vector((v.co.x * 0.026, v.co.y * 0.022, v.co.z * h)) + base + Vector((0, 0, -h / 2 if row == "top" else h / 2))
                v.co.x += rnd.uniform(-0.004, 0.004)
            tooth_jaw += [row == "bottom"] * len(vs)
    to = mesh_obj("Teeth", bm)
    for v in to.data.vertices:
        j = 1.0 if tooth_jaw[v.index] else 0.0
        weights_set(to, v.index, {"Head": 1 - j, "Jaw": j})
    colours(to, lambda p, v: Vector((0.33, 0.29, 0.2)))

    # eyes
    eyes = []
    for name, c, r in (("EyeL", EYE_L, 0.08), ("EyeR", EYE_R, 0.06)):
        bm = bmesh.new()
        bmesh.ops.create_uvsphere(bm, u_segments=20, v_segments=14, radius=r)
        bm.transform(Matrix.Translation(c))
        eo = mesh_obj(name, bm)
        shade_smooth(eo)
        for v in eo.data.vertices:
            weights_set(eo, v.index, {"Head": 1})
        look = Vector((0.02, -1, -0.06)).normalized()

        def paint(p, v, c=c, r=r, name=name):
            d = (p - c).normalized()
            k = d.dot(look)
            white = Vector((0.62, 0.58, 0.48))
            c2 = white
            # bloodshot toward the edge
            if math.sin(d.x * 40 + d.z * 25) > 0.7 or math.sin(d.x * 23 - d.z * 37) > 0.8:
                c2 = c2.lerp(Vector((0.5, 0.05, 0.04)), 0.75 * smooth(0.97, 0.45, k))
            c2 = c2.lerp(Vector((0.35, 0.1, 0.08)), 0.5 * smooth(0.6, 0.1, k))
            c2 = c2.lerp(Vector((0.12, 0.11, 0.1)), smooth(0.93, 0.955, k))  # small grey iris
            c2 = c2.lerp(Vector((0.0, 0.0, 0.0)), smooth(0.975, 0.985, k))  # pinprick pupil
            # the lids: only an almond-shaped slit of the eye shows (wide open on the left eye,
            # nearly shut on the right)
            open_h = 0.62 if name == "EyeL" else 0.18
            lid = smooth(open_h - 0.08, open_h + 0.04, abs(d.z) + 0.25 * d.x * d.x)
            c2 = c2.lerp(Vector((0.05, 0.035, 0.04)), lid)
            if name == "EyeR":
                c2 = c2 * 0.4
            return c2

        colours(eo, paint)
        eyes.append(eo)
    return [o, mo, to] + eyes


# ---------------------------------------------------------------------------------- hair
def clump(bm, path, width, thick, out_dir, rec, tag):
    """A flattened tube along `path` (a list of points), tapering to a point."""
    n = len(path)
    rings = []
    for i, p in enumerate(path):
        t = path[min(i + 1, n - 1)] - path[max(i - 1, 0)]
        t.normalize()
        side = t.cross(out_dir)
        if side.length < 1e-3:
            side = Vector((1, 0, 0))
        side.normalize()
        nrm = side.cross(t).normalized()
        u = i / (n - 1)
        w = width * (1 - u * 0.93) * (0.75 if i == 0 else 1)
        th = thick * (1 - u * 0.6)
        ring = []
        for k in range(6):
            a = 2 * math.pi * k / 6
            v = bm.verts.new(p + side * math.cos(a) * w + nrm * math.sin(a) * th)
            rec.append((tag, u))
            ring.append(v)
        rings.append(ring)
    for i in range(n - 1):
        for k in range(6):
            bm.faces.new((rings[i][k], rings[i][(k + 1) % 6], rings[i + 1][(k + 1) % 6], rings[i + 1][k]))
    tip = bm.verts.new(path[-1] + (path[-1] - path[-2]).normalized() * 0.3)
    rec.append((tag, 1.0))
    for k in range(6):
        bm.faces.new((rings[-1][k], rings[-1][(k + 1) % 6], tip))
    bm.faces.new(list(reversed(rings[0])))


def resample(pts, step):
    out = [pts[0]]
    for a, b in zip(pts, pts[1:]):
        L = (b - a).length
        k = max(1, int(L / step))
        for i in range(1, k + 1):
            out.append(a.lerp(b, i / k))
    return out


def scalp(ux, uy, uz):
    v = Vector((ux, uy, uz)).normalized()
    return HEAD_C + Vector((v.x * HEAD_R.x, v.y * HEAD_R.y * (0.86 if v.y < 0 else 1), v.z * HEAD_R.z)) * 1.03


def build_hair():
    bm = bmesh.new()
    rec = []  # (chain, u) per vertex, in creation order
    # the front curtain: from the hairline, over the face, down to the belly
    NF = 30
    for i in range(NF):
        layer = 1 if i >= 20 else 0
        x = ((i / 19) - 0.5) * 2 if layer == 0 else rnd.uniform(-0.85, 0.85)
        root = scalp(x * 0.6, -0.55, 0.7 - abs(x) * 0.15 - layer * 0.04)
        side = (x * 0.4) + rnd.uniform(-0.03, 0.03)
        tipz = rnd.uniform(5.9, 7.4) - abs(x) * 0.3 + layer * 0.5
        pts = [root,
               Vector((side * 0.95, -0.6, root.z - 0.12)),
               Vector((side * 1.05, -0.64 - 0.04 * (1 - abs(x)) - layer * 0.06, 9.15)),
               Vector((side * 1.12 + rnd.uniform(-0.04, 0.04), -0.63 - layer * 0.06, 8.5)),
               Vector((side * 1.2 + rnd.uniform(-0.06, 0.06), -0.6 - layer * 0.05, 7.7)),
               Vector((side * 1.25 + rnd.uniform(-0.08, 0.08), -0.58 - layer * 0.04, tipz))]
        chain = "HairFL" if (x > 0 or (x == 0 and i % 2)) else "HairFR"
        clump(bm, resample(pts, 0.7), rnd.uniform(0.08, 0.13), rnd.uniform(0.03, 0.05), Vector((0, -1, 0)), rec, chain)
    # over the ears and the shoulders, falling in front
    for s in (1, -1):
        for i in range(4):
            root = scalp(0.85 * s, -0.25 + i * 0.12, 0.45 - i * 0.05)
            pts = [root,
                   root + Vector((0.08 * s, -0.05, -0.3)),
                   Vector((0.45 * s + rnd.uniform(-0.05, 0.05), -0.42 + i * 0.05, 8.4)),
                   Vector((0.48 * s, -0.48 + i * 0.05, 7.6)),
                   Vector((0.5 * s, -0.46, rnd.uniform(6.6, 7.2)))]
            clump(bm, resample(pts, 0.62), 0.12, 0.04, Vector((s, -0.6, 0)).normalized(), rec, "HairFL" if s > 0 else "HairFR")
    # the back: a heavy sheet to the hips
    NB = 22
    for i in range(NB):
        a = (i / (NB - 1) - 0.5) * math.radians(250)
        for layer in range(2):
            ux, uy = math.sin(a), math.cos(a)
            root = scalp(ux * 0.9, uy * 0.9, 0.55 - layer * 0.35)
            spread = math.sin(a) * (0.55 + 0.1 * layer)
            tipz = rnd.uniform(5.0, 5.7) + layer * 0.3
            back = 0.5 + 0.06 * layer + 0.04 * math.cos(a)
            pts = [root,
                   root + Vector((ux * 0.08, uy * 0.1, -0.35)),
                   Vector((spread * 0.75, max(back * uy, root.y), 8.6)),
                   Vector((spread * 0.85 + rnd.uniform(-0.04, 0.04), back * max(uy, 0.25), 7.6)),
                   Vector((spread * 0.9 + rnd.uniform(-0.06, 0.06), back * max(uy, 0.3), 6.5)),
                   Vector((spread * 0.95 + rnd.uniform(-0.08, 0.08), back * max(uy, 0.3), tipz))]
            if abs(math.sin(a)) > 0.75:
                chain = "HairBL" if ux > 0 else "HairBR"
            else:
                chain = "HairBC" if abs(ux) < 0.35 else ("HairBL" if ux > 0 else "HairBR")
            clump(bm, resample(pts, 0.65), rnd.uniform(0.13, 0.17), 0.045, Vector((ux, uy, 0)).normalized(), rec, chain)
    # a cap of hair over the whole scalp (so no skin shows between the roots)
    ret = bmesh.ops.create_uvsphere(bm, u_segments=24, v_segments=16, radius=1)
    cap = ret["verts"]
    capset = set(cap)
    for v in cap:
        rec.append(("Head", 0.0))
    kill = []
    for f in {f for v in cap for f in v.link_faces}:
        ux = sum(v.co.x for v in f.verts) / len(f.verts)
        uy = sum(v.co.y for v in f.verts) / len(f.verts)
        uz = sum(v.co.z for v in f.verts) / len(f.verts)
        keep = uz > 0.42 or (uy > -0.35 and uz > -0.3) or (uy > 0.2 and uz > -0.6)
        if not keep:
            kill.append(f)
    for v in cap:
        u = v.co.copy()
        v.co = HEAD_C + Vector((u.x * HEAD_R.x, u.y * HEAD_R.y * (0.86 if u.y < 0 else 1), u.z * HEAD_R.z)) * 1.035
    bmesh.ops.delete(bm, geom=kill, context="FACES_ONLY")
    loose = [v for v in cap if v.is_valid and not v.link_faces]
    o = mesh_obj("Hair", bm)
    shade_smooth(o)
    for v in o.data.vertices:
        chain, u = rec[v.index]
        p = v.co
        if chain == "Head":
            weights_set(o, v.index, {"Head": 1})
            continue
        names = [chain + "1", chain + "2", chain + "3"]
        ds = {n: seg_dist(p, B[n][0], B[n][1])[0] for n in names}
        w = {n: 1 / (ds[n] + 0.05) ** 4 for n in names}
        tot = sum(w.values())
        w = {n: x / tot * smooth(0.0, 0.12, u) for n, x in w.items()}
        w["Head"] = 1 - smooth(0.0, 0.12, u)
        weights_set(o, v.index, w)

    def paint(p, v):
        g = 0.025 + 0.015 * math.sin(p.x * 23 + p.z * 0.7)
        return Vector((g, g, g * 1.15))

    colours(o, paint)
    # drop the cap's leftover loose vertices
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.to_mesh(o.data)
    bm.free()
    return o


# ---------------------------------------------------------------------------------- armature
def build_armature():
    ad = bpy.data.armatures.new("SakasamaArmature")
    arm = link(bpy.data.objects.new("SakasamaRig", ad))
    activate(arm)
    bpy.ops.object.mode_set(mode="EDIT")
    for name, (h, t, par) in B.items():
        eb = ad.edit_bones.new(name)
        eb.head, eb.tail = h, t
        eb.roll = 0
        eb.use_deform = name != "Root"
    for name, (h, t, par) in B.items():
        if par:
            ad.edit_bones[name].parent = ad.edit_bones[par]
            ad.edit_bones[name].use_connect = False
    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


def main():
    scene()
    parts = [build_body(), build_gown(), *build_head(), build_hair()]
    arm = build_armature()
    for o in parts:
        o.parent = arm
        m = o.modifiers.new("Armature", "ARMATURE")
        m.object = arm
    stats = {o.name: tris(o) for o in parts}
    stats["TOTAL"] = sum(stats.values())
    json.dump({"tris": stats, "bones": len(B)}, open(OUT + "/stats.json", "w"), indent=1)
    # rest data for the game (head/tail of every bone, Blender space)
    json.dump({n: {"head": list(h), "tail": list(t), "parent": p} for n, (h, t, p) in B.items()},
              open(OUT + "/skeleton.json", "w"), indent=1)
    return stats


RESULT = main()
