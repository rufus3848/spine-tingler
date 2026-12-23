"""Shared by asper.py and observer.py: the Watcher's sculpting kit, veins, painted sculpts baked onto one atlas."""
import sys, os
sys.dont_write_bytecode = True
HERE2 = os.path.dirname(os.path.abspath(__file__)); OUT2 = os.path.dirname(HERE2)
sys.path.insert(0, os.path.join(OUT2, "..", "WatcherDemon", "source"))
from kit import *
from scipy.spatial import cKDTree
from scipy.ndimage import map_coordinates
mir = lambda p, x: V(p[0] * x, p[1], p[2])
sm = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))

def noise(p, scale, seed):
    """smooth 0..1 noise at points p"""
    r = np.random.default_rng(seed); g = r.random((24, 24, 24), np.float32)
    return map_coordinates(g, (p / scale + 7.3).T, order=2, mode="grid-wrap")

def paint(o, col, glow=None):
    """colour (and glow) per vertex of a sculpt, as attributes the bake reads"""
    n = len(o.data.vertices)
    for name, c in (("Col", col), ("Glow", np.repeat((np.zeros(n) if glow is None else glow)[:, None], 3, 1))):
        a = o.data.color_attributes.new(name, "FLOAT_COLOR", "POINT")
        a.data.foreach_set("color", np.hstack([np.clip(c, 0, 1), np.ones((n, 1))]).astype(np.float32).ravel())

def skin(name, bump, scale, rough, dry=True):
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; b = nt.nodes["Principled BSDF"]; N = nt.nodes.new; Lk = nt.links.new
    at = N("ShaderNodeVertexColor"); at.layer_name = "Col"
    ao = N("ShaderNodeAmbientOcclusion"); ao.inputs["Distance"].default_value = 0.22; ao.samples = 8
    mul = N("ShaderNodeMix"); mul.data_type = "RGBA"; mul.blend_type = "MULTIPLY"; mul.inputs[0].default_value = 0.9
    Lk(at.outputs["Color"], mul.inputs[6]); Lk(ao.outputs["Color"], mul.inputs[7]); Lk(mul.outputs[2], b.inputs["Base Color"])
    co = N("ShaderNodeTexCoord"); n2 = N("ShaderNodeTexNoise"); n2.inputs["Scale"].default_value = scale; n2.inputs["Detail"].default_value = 7; Lk(co.outputs["Object"], n2.inputs["Vector"])
    bp = N("ShaderNodeBump"); bp.inputs["Strength"].default_value = bump; bp.inputs["Distance"].default_value = 0.02; Lk(n2.outputs["Fac"], bp.inputs["Height"]); Lk(bp.outputs[0], b.inputs["Normal"])
    rr = N("ShaderNodeMapRange"); rr.inputs[3].default_value, rr.inputs[4].default_value = rough; Lk(n2.outputs["Fac"], rr.inputs[0]); 
    sep = N("ShaderNodeRGBToBW"); Lk(at.outputs["Color"], sep.inputs[0]); wet = N("ShaderNodeMapRange"); wet.inputs[2].default_value = 0.02; wet.inputs[3].default_value, wet.inputs[4].default_value = 1, 0; Lk(sep.outputs[0], wet.inputs[0])
    mx = N("ShaderNodeMath"); mx.operation = "MAXIMUM"; Lk(rr.outputs[0], mx.inputs[0]); Lk(wet.outputs[0], mx.inputs[1]); Lk(mx.outputs[0] if dry else rr.outputs[0], b.inputs["Roughness"])  # (black holes don't shine)
    g = N("ShaderNodeVertexColor"); g.layer_name = "Glow"; Lk(g.outputs["Color"], b.inputs["Emission Color"]); b.inputs["Emission Strength"].default_value = 1
    return m

def low(src, n, name):
    o = src.copy(); o.data = src.data.copy(); o.name = name; bpy.context.collection.objects.link(o); decimate(o, n); outward(o); return o

def atlas(parts, rects, name, size, draft, glow=False):
    """parts = { name: (sculpt, light copy) }: unwrap the light copies into their rects and bake the sculpts down"""
    for n, (hi, o) in parts.items():
        solo(o); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=0.006); bpy.ops.object.mode_set(mode="OBJECT")
        ul = o.data.uv_layers.active; ul.name = "UV"; x, y, w, h = rects[n]
        for q in ul.data: q.uv = (x + 0.004 + q.uv[0] * (w - 0.008), y + 0.004 + q.uv[1] * (h - 0.008))
    mat = bpy.data.materials.new(name + "Skin"); mat.use_nodes = True; nt = mat.node_tree; target = nt.nodes.new("ShaderNodeTexImage")
    for _, o in parts.values(): o.data.materials.clear(); o.data.materials.append(mat)
    sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.samples = 4 if draft else 16; imgs = {}
    for kind, tag, cs in [("DIFFUSE", "Color", "sRGB"), ("NORMAL", "Normal", "Non-Color"), ("ROUGHNESS", "Rough", "Non-Color")] + ([("EMIT", "Glow", "sRGB")] if glow else []):
        im = bpy.data.images.new(name + tag, size, size); im.colorspace_settings.name = cs; imgs[kind] = im; target.image = im; nt.nodes.active = target
        for i, (hi, o) in enumerate(parts.values()):
            solo(o); hi.select_set(True); kw = dict(pass_filter={"COLOR"}) if kind == "DIFFUSE" else {}
            bpy.ops.object.bake(type=kind, use_selected_to_active=True, cage_extrusion=0.03, max_ray_distance=0.08, margin=6, use_clear=i == 0, **kw)
        im.filepath_raw = f"{OUT2}/textures/{im.name}.png"; im.file_format = "PNG"; im.save()
    b = nt.nodes["Principled BSDF"]
    def tx(k): t = nt.nodes.new("ShaderNodeTexImage"); t.image = imgs[k]; return t.outputs[0]
    nt.links.new(tx("DIFFUSE"), b.inputs["Base Color"]); nt.links.new(tx("ROUGHNESS"), b.inputs["Roughness"])
    nm = nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(tx("NORMAL"), nm.inputs["Color"]); nt.links.new(nm.outputs[0], b.inputs["Normal"]); nt.nodes.remove(target)
    los = [o for _, o in parts.values()]
    for hi, _ in parts.values(): bpy.data.objects.remove(hi)
    solo(los[0]); [o.select_set(True) for o in los]; bpy.ops.object.join(); los[0].name = los[0].data.name = name + "Body"
    return los[0]

def sheet(whole, sk, clips, picks, path, eye=(7, -9, 4.4), at=(0, -0.3, 2.9), cols=8, res=(300, 340), lens=42, lights=((4, -6, 8, 2600), (-5, -3, 5, 900), (0, 6, 7, 1600)), world=0.4, samples=5):
    """a contact sheet of posed frames"""
    import cv2; G = []
    for c, f in picks:
        o = whole.copy(); o.data = whole.data.copy(); o.modifiers.clear(); o.parent = None; bpy.context.collection.objects.link(o)
        o.data.vertices.foreach_set("co", deform(whole, sk, clips[c]["poses"][f]).ravel()); o.data.update()
        shot(o, "/tmp/s.jpg", eye, at, lens=lens, res=res, samples=samples, lights=lights, world=world); bpy.data.objects.remove(o)
        im = cv2.imread("/tmp/s.jpg"); cv2.putText(im, f"{c} {f}", (6, 18), 0, 0.5, (255, 255, 255), 1); G.append(im)
    while len(G) % cols: G.append(np.zeros_like(G[0]))
    cv2.imwrite(path, np.vstack([np.hstack(G[i:i + cols]) for i in range(0, len(G), cols)]))

def _ik(p, a, b, target, pole):
    """kit's two-bone IK, but the limb's bending plane is carried too: a limb folded right up can't flip its twist"""
    sk = p.sk; ia, ib = sk.i[a], sk.i[b]; h0, k0, e0 = sk.head[ia], sk.head[ib], sk.tail[ib]
    h = p.point(a, h0); la, lb = np.linalg.norm(k0 - h0), np.linalg.norm(e0 - k0)
    t = np.asarray(target, float) - h; d = min(max(np.linalg.norm(t), abs(la - lb) + 1e-3), (la + lb) * 0.999); u = t / max(np.linalg.norm(t), 1e-6)
    pole = np.asarray(pole, float); pole = pole - u * (pole @ u); pole /= max(np.linalg.norm(pole), 1e-6)
    c = (la * la + d * d - lb * lb) / (2 * la * d); mid = h + u * la * c + pole * la * math.sqrt(max(0, 1 - c * c)); end = h + u * d
    base = lambda v, n: np.stack([v / np.linalg.norm(v), n, np.cross(v / np.linalg.norm(v), n)], 1)
    n0 = np.cross(e0 - h0, k0 - h0); n0 /= np.linalg.norm(n0); n = np.cross(u, pole)
    R, _ = p.world(ia); q = sk.parent[ia]; Rp = R[q] if q >= 0 else np.eye(3)
    Ra = base(mid - h, n) @ base(k0 - h0, n0).T; Rb = base(end - mid, n) @ base(e0 - k0, n0).T
    p.L[ia] = Rp.T @ Ra; p.L[ib] = Ra.T @ Rb
Pose.ik = _ik

# ------------------------------------------------------------------ animation helpers
TAU = 2 * math.pi
def n1(t, s): return math.sin(t * 1.7 + s * 5.1) * 0.5 + math.sin(t * 2.9 + s * 9.7) * 0.3 + math.sin(t * 5.3 + s * 3.3) * 0.2
def key(t, *ks):
    """a value over time: (time, value, how it gets to the next). s smooth, in / out ease, l straight, snap"""
    T = [k[0] for k in ks]; i = int(np.clip(np.searchsorted(T, t, "right") - 1, 0, len(ks) - 2)); a, b = ks[i], ks[i + 1]
    u = float(np.clip((t - a[0]) / (b[0] - a[0]), 0, 1)); e = b[2] if len(b) > 2 else "s"
    return a[1] + (b[1] - a[1]) * {"s": u * u * (3 - 2 * u), "in": u ** 3, "out": 1 - (1 - u) ** 3, "l": u, "snap": min(1, u * 4) ** 0.5}[e]
def step(u, reach, stance, lift):
    """a hand or foot over one cycle: planted and carried back under the body, then lifted through. -> (y, z above ground, lifted 0..1)"""
    u %= 1.0
    if u < stance: return reach * (u / stance - 0.5), 0.0, 0.0
    k = (u - stance) / (1 - stance); return reach * (0.5 - k * k * (3 - 2 * k)), lift * math.sin(k * math.pi), math.sin(k * math.pi)
class Clips(dict):
    def add(s, name, secs, fn, fps=15, loop=False): n = max(2, round(secs * fps)); s[name] = dict(poses=[fn(i / fps) for i in range(n)], loop=loop, fps=fps)
    def check(s, sk, limit=2.6):
        for n, c in s.items():
            assert np.isfinite(np.array([p.L for p in c["poses"]])).all(), n; Q = c["poses"] + (c["poses"][:1] if c["loop"] else [])
            st, b = max((np.linalg.norm(rvec(a.L[b].T @ q.L[b])), sk.names[b]) for a, q in zip(Q, Q[1:]) for b in range(len(sk.names))); print(n, len(c["poses"]), c["fps"], "step %.2f %s" % (st, b)); assert st < limit, (n, st, b)
def write_clips(sk, clips, name, who):
    """ReplicatedStorage.<name>ClipData, in as many child modules as Roblox's 200,000 character limit needs"""
    M = np.array([[-1, 0, 0], [0, 0, 1], [0, 1, 0]], float); src = os.path.join(OUT2, "..", "..", "src", "ReplicatedStorage", name + "ClipData"); os.makedirs(src, exist_ok=True); chunks = [[]]
    for n, c in clips.items():
        rows = [np.concatenate([np.clip(M @ p.root * 2000, -32767, 32767)] + [np.clip(M @ rvec(L) * 10000, -32767, 32767) for L in p.L]) for p in c["poses"]]
        line = f'\t{n} = {{ frames = {len(rows)}, fps = {c["fps"]}, loop = {"true" if c["loop"] else "false"}, data = "{base64.b64encode(np.round(np.array(rows)).astype("<i2").tobytes()).decode()}" }},'
        if sum(map(len, chunks[-1])) + len(line) > 180000: chunks.append([])
        chunks[-1].append(line)
    head = f"-- Generated by assets/Asper/source/{who}: do not edit by hand.\n"
    for f in os.listdir(src): os.remove(os.path.join(src, f))
    for i, c in enumerate(chunks): open(f"{src}/Part{i + 1}.luau", "w", newline="\n").write(head + "return {\n" + "\n".join(c) + "\n}\n")
    open(f"{src}/init.luau", "w", newline="\n").write(head + "-- Blender clips for ReplicatedStorage.CreatureRig (the format: assets/WatcherDemon/source/kit.py). Split over child modules: one script holds at most\n-- 200,000 characters.\nlocal CLIPS = {}\nfor _, part in script:GetChildren() do\n\tfor name, clip in require(part) do\n\t\tCLIPS[name] = clip\n\tend\nend\nreturn {\n\tFPS = 15,\n\tBONES = { " + ", ".join(f'"{n}"' for n in sk.names) + " },\n\tCLIPS = CLIPS,\n}\n")
    print("clip data", name, len(chunks), "parts", sum(sum(map(len, c)) for c in chunks))
