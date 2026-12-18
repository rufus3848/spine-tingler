"""Modelling helpers (headless Blender). 1 unit = 1 stud, Z up, fronts face -Y.
Geometry is gathered per part and material, box-projected onto the tileable textures, and given a baked
ambient-occlusion vertex colour, then exported as one GLB."""
import bpy, bmesh, math, random, json, os
from mathutils import Vector, Matrix, Euler, noise
HERE = os.path.dirname(os.path.abspath(__file__)); TEX = os.path.join(HERE, "..", "textures")
R = random.Random(11)
DENS = {"StoneBlock": 14, "Concrete": 12, "RustPaint": 8, "RustIron": 6, "RottenWood": 6, "TombStone": 5, "OldGold": 1.2, "Fossil": 2}  # studs per tile
SIGNS = {"hazard": (0, 0, 1, .125), "danger": (0, .125, .5, .25), "lift": (.5, .125, .5, .25), "load": (0, .375, .5, .25), "ore": (.5, .375, .5, .25),
         "chute": (0, .625, .5, .1875), "noquota": (.5, .625, .5, .1875), "gauge": (0, .8125, .1875, .1875), "updown": (.1875, .8125, .3125, .1875), "grim": (.5, .8125, .5, .1875)}
PLAIN = {"Glow": ((1, .62, .25), .5, 0), "RedGlow": ((1, .06, .03), .4, 0), "Gem_red": ((.5, .01, .03), .08, 0), "Gem_green": ((.01, .32, .12), .08, 0),
         "Gem_blue": ((.02, .08, .45), .08, 0), "Rubber": ((.02, .02, .02), .8, 0), "ButtonRed": ((.45, .015, .01), .35, 0), "Glass": ((.2, .25, .2), .1, 0)}

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
def material(name):
    m = bpy.data.materials.get(name)
    if m: return m
    m = bpy.data.materials.new(name); m.use_nodes = True; m.use_backface_culling = True
    nt = m.node_tree; b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    if name in PLAIN:
        c, r, mt = PLAIN[name]; b.inputs["Base Color"].default_value = (*c, 1); b.inputs["Roughness"].default_value = r; b.inputs["Metallic"].default_value = mt
        if "Glow" in name: b.inputs["Emission Color"].default_value = (*c, 1); b.inputs["Emission Strength"].default_value = 4
        return m
    def img(k, cs):
        n = nt.nodes.new("ShaderNodeTexImage"); n.image = bpy.data.images.load(f"{TEX}/{name}_{k}.jpg", check_existing=True); n.image.colorspace_settings.name = cs; return n
    c = img("color", "sRGB"); nt.links.new(c.outputs[0], b.inputs["Base Color"])
    sp = nt.nodes.new("ShaderNodeSeparateColor"); nt.links.new(img("orm", "Non-Color").outputs[0], sp.inputs[0])
    nt.links.new(sp.outputs[1], b.inputs["Roughness"]); nt.links.new(sp.outputs[2], b.inputs["Metallic"])
    nm = nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(img("normal", "Non-Color").outputs[0], nm.inputs["Color"]); nt.links.new(nm.outputs[0], b.inputs["Normal"])
    return m

class Part:
    """One movable piece: geometry per material, finished into one object per material."""
    def __init__(s, name, origin=(0, 0, 0)):
        s.name, s.origin, s.bms = name, Vector(origin), {}
    def bm(s, mat):
        if mat not in s.bms:
            b = bmesh.new(); b.loops.layers.uv.new("UVMap"); s.bms[mat] = b
        return s.bms[mat]
    def add(s, mat, tmp, M, uv=None, smooth=False, grain=None):
        """merge tmp bmesh; uv = None box projects, or (u,v,w,h) sign cell mapped over the front face"""
        b = s.bm(mat); lay = b.loops.layers.uv.active; tmp.transform(M); tmp.normal_update()
        vm = [b.verts.new(v.co) for v in tmp.verts]; tmp.verts.index_update()
        lay2 = tmp.loops.layers.uv.active; d = DENS.get(mat, 4)
        off = Vector((R.random(), R.random())) if mat not in ("StoneBlock",) else Vector((0, 0))
        for f in tmp.faces:
            try: nf = b.faces.new([vm[v.index] for v in f.verts])
            except ValueError: continue
            nf.smooth = smooth
            n = f.normal; ax = max(range(3), key=lambda i: abs(n[i]))
            for l, l0 in zip(nf.loops, f.loops):
                if uv is not None: l[lay].uv = l0[lay2].uv; continue
                c = l.vert.co
                p = (c.y, c.z) if ax == 0 else (c.x, c.z) if ax == 1 else (c.x, c.y)
                if grain is not None and ax != grain: p = (c[3 - ax - grain], c[grain])  # wood grain runs along the plank
                l[lay].uv = Vector(p) / d + off
        tmp.free(); return s
    def box(s, mat, size, loc=(0, 0, 0), rot=(0, 0, 0), bevel=.06, rough=0, cuts=0):
        t = bmesh.new(); bmesh.ops.create_cube(t, size=1); bmesh.ops.scale(t, vec=size, verts=t.verts)
        if cuts: bmesh.ops.subdivide_edges(t, edges=t.edges, cuts=cuts, use_grid_fill=True)
        bv = min(bevel, min(size) * .3)
        if bv > .004 and not cuts: bmesh.ops.bevel(t, geom=t.edges[:], offset=bv, segments=1, affect="EDGES")
        if rough:
            o = Vector((R.random() * 99, R.random() * 99, 0))
            for v in t.verts: v.co += noise.noise_vector(v.co * .9 + o) * rough
        return s.add(mat, t, Matrix.Translation(loc) @ Euler(rot).to_matrix().to_4x4(), grain=max(range(3), key=lambda i: size[i]) if mat == "RottenWood" else None)
    def cyl(s, mat, r, h, loc=(0, 0, 0), rot=(0, 0, 0), seg=12, r2=None, smooth=True, bevel=0):
        t = bmesh.new(); bmesh.ops.create_cone(t, cap_ends=True, segments=seg, radius1=r, radius2=r if r2 is None else r2, depth=h)
        if bevel: bmesh.ops.bevel(t, geom=[e for e in t.edges if len(e.link_faces) == 2 and any(len(f.verts) > 4 for f in e.link_faces)], offset=bevel, segments=1, affect="EDGES")
        return s.add(mat, t, Matrix.Translation(loc) @ Euler(rot).to_matrix().to_4x4(), smooth=smooth)
    def rod(s, mat, a, b, r, seg=8):
        a, b = Vector(a), Vector(b); d = b - a
        t = bmesh.new(); bmesh.ops.create_cone(t, cap_ends=True, segments=seg, radius1=r, radius2=r, depth=d.length)
        return s.add(mat, t, Matrix.Translation((a + b) / 2) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4(), smooth=True)
    def beam(s, mat, a, b, w, h=None, bevel=.05):
        a, b = Vector(a), Vector(b); d = b - a; t = bmesh.new(); bmesh.ops.create_cube(t, size=1); bmesh.ops.scale(t, vec=(w, h or w, d.length), verts=t.verts)
        bmesh.ops.bevel(t, geom=t.edges[:], offset=min(bevel, w * .2), segments=1, affect="EDGES")
        return s.add(mat, t, Matrix.Translation((a + b) / 2) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4())
    def ibeam(s, mat, a, b, w=.8, h=1.1, t=.16):
        a, b = Vector(a), Vector(b); d = b - a; M = Matrix.Translation((a + b) / 2) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4()
        for sz, o in (((w, t, d.length), (0, h / 2, 0)), ((w, t, d.length), (0, -h / 2, 0)), ((t, h, d.length), (0, 0, 0))):
            q = bmesh.new(); bmesh.ops.create_cube(q, size=1); bmesh.ops.scale(q, vec=sz, verts=q.verts); bmesh.ops.translate(q, vec=o, verts=q.verts); s.add(mat, q, M.copy())
        return s
    def tube(s, mat, pts, r, seg=8, closed=False, radii=None, squash=1, ref=(0, 0, 1)):
        pts = [Vector(p) for p in pts]; n = len(pts); t = bmesh.new(); rings = []; up = Vector(ref)
        for i, p in enumerate(pts):
            a = pts[(i - 1) % n] if closed or i else p; b = pts[(i + 1) % n] if closed or i < n - 1 else p
            d = (b - a).normalized(); x = d.cross(up if abs(d.z) < .95 else Vector((0, 1, 0))).normalized(); y = x.cross(d); rr = radii[i] if radii else r
            rings.append([t.verts.new(p + x * math.cos(k * math.tau / seg) * rr + y * math.sin(k * math.tau / seg) * rr * squash) for k in range(seg)])
        for i in range(n if closed else n - 1):
            A, B = rings[i], rings[(i + 1) % n]
            for k in range(seg): t.faces.new([A[k], A[(k + 1) % seg], B[(k + 1) % seg], B[k]])
        if not closed: t.faces.new(rings[0][::-1]); t.faces.new(rings[-1])
        bmesh.ops.recalc_face_normals(t, faces=t.faces); return s.add(mat, t, Matrix(), smooth=True)
    def lathe(s, mat, prof, loc=(0, 0, 0), rot=(0, 0, 0), seg=20, smooth=True):
        t = bmesh.new(); rings = [[t.verts.new((r * math.cos(k * math.tau / seg), r * math.sin(k * math.tau / seg), z)) for k in range(seg)] for r, z in prof]
        for A, B in zip(rings, rings[1:]):
            for k in range(seg): t.faces.new([A[k], A[(k + 1) % seg], B[(k + 1) % seg], B[k]])
        if prof[0][0] > .001: t.faces.new(rings[0][::-1])
        if prof[-1][0] > .001: t.faces.new(rings[-1])
        bmesh.ops.remove_doubles(t, verts=t.verts, dist=1e-4); bmesh.ops.recalc_face_normals(t, faces=t.faces)
        return s.add(mat, t, Matrix.Translation(loc) @ Euler(rot).to_matrix().to_4x4(), smooth=smooth)
    def ico(s, mat, r, loc=(0, 0, 0), sub=2, scale=(1, 1, 1), rough=0, smooth=True, rot=(0, 0, 0)):
        t = bmesh.new(); bmesh.ops.create_icosphere(t, subdivisions=sub, radius=r); o = Vector((R.random() * 99, 0, 0))
        for v in t.verts:
            if rough: v.co *= 1 + noise.noise(v.co / r * 1.3 + o) * rough
            v.co = Vector(a * b for a, b in zip(v.co, scale))
        return s.add(mat, t, Matrix.Translation(loc) @ Euler(rot).to_matrix().to_4x4(), smooth=smooth)
    def plate(s, cell, w, h, loc, rot=(0, 0, 0), thick=.08, repeat=1):
        """a sign; its face looks along -Y before rot"""
        u, v, cw, ch = SIGNS[cell]; t = bmesh.new(); lay = t.loops.layers.uv.new("UVMap"); bmesh.ops.create_cube(t, size=1); bmesh.ops.scale(t, vec=(w, thick, h), verts=t.verts); t.normal_update()
        for f in t.faces:
            for l in f.loops:
                c = l.vert.co; a, b = (c.x / w + .5, c.z / h + .5) if abs(f.normal.y) > .5 else (.02, .02)
                l[lay].uv = (u + cw * a * repeat, 1 - (v + ch * (1 - b)))
        return s.add("Signs", t, Matrix.Translation(loc) @ Euler(rot).to_matrix().to_4x4(), uv=1)
    def bolts(s, mat, pts, r=.09, axis=(math.pi / 2, 0, 0)):
        for p in pts: s.cyl(mat, r, r * 1.1, p, axis, seg=6, smooth=False)
        return s
    def finish(s, asset, offset):
        objs = []
        for mat, b in s.bms.items():
            me = bpy.data.meshes.new("m"); b.to_mesh(me); b.free(); nm = f"{asset}__{s.name}__{mat}"; me.name = nm
            ob = bpy.data.objects.new(nm, me); bpy.context.scene.collection.objects.link(ob); me.materials.append(material(mat)); ob.location = offset; objs.append(ob)
        return objs

def split_solid(tmp_box_size, cuts, rough=.05):
    """fracture a slab into chunks with random planes; returns bmeshes (closed)"""
    base = bmesh.new(); bmesh.ops.create_cube(base, size=1); bmesh.ops.scale(base, vec=tmp_box_size, verts=base.verts)
    bmesh.ops.subdivide_edges(base, edges=base.edges, cuts=2, use_grid_fill=True); chunks = [base]
    for co, no in cuts:
        out = []
        for c in chunks:
            for sgn in (1, -1):
                d = c.copy(); r = bmesh.ops.bisect_plane(d, geom=d.verts[:] + d.edges[:] + d.faces[:], plane_co=co, plane_no=Vector(no) * sgn, clear_outer=True)
                e = [g for g in r["geom_cut"] if isinstance(g, bmesh.types.BMEdge)]
                if not d.faces: d.free(); continue
                if e: bmesh.ops.holes_fill(d, edges=e); 
                bmesh.ops.recalc_face_normals(d, faces=d.faces); out.append(d)
            c.free()
        chunks = out
    return chunks

def bake_ao(objs, samples=16, dist=3.0):
    sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.samples = samples; sc.cycles.device = "CPU"
    if not sc.world: sc.world = bpy.data.worlds.new("w")
    sc.world.light_settings.distance = dist
    for o in bpy.data.objects: o.select_set(False)
    for o in objs:
        if o.type != "MESH" or any(k in o.name for k in PLAIN): continue
        a = o.data.color_attributes.new("Col", "BYTE_COLOR", "CORNER"); o.data.color_attributes.active_color = a
        o.data.color_attributes.render_color_index = 0
        o.select_set(True); bpy.context.view_layer.objects.active = o
        bpy.ops.object.bake(type="AO", target="VERTEX_COLORS"); o.select_set(False)
        for d in a.data:  # lift a little: pure black corners read as holes
            v = .25 + .75 * d.color[0]; d.color = (v, v * .985, v * .96, 1)

def export(path):
    rep = {}; dg = bpy.context.evaluated_depsgraph_get()
    for o in bpy.data.objects:
        if o.type != "MESH": continue
        co = [o.matrix_world @ v.co for v in o.data.vertices]
        lo = [min(c[i] for c in co) for i in range(3)]; hi = [max(c[i] for c in co) for i in range(3)]
        tris = sum(len(p.vertices) - 2 for p in o.data.polygons)
        rep[o.name] = {"c": [round((a + b) / 2, 4) for a, b in zip(lo, hi)], "s": [round(b - a, 4) for a, b in zip(lo, hi)], "tris": tris}
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_apply=True, export_vertex_color="ACTIVE", export_all_vertex_colors=True, export_yup=True, export_image_format="AUTO")
    return rep

def render(path, cam, look, lights, res=(960, 640), samples=24, lens=32, transparent=False, world=.02):
    sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.samples = samples; sc.cycles.use_denoising = True; sc.cycles.max_bounces = 3
    if not sc.world: sc.world = bpy.data.worlds.new("w")
    sc.world.use_nodes = True; bg = next((n for n in sc.world.node_tree.nodes if n.type == "BACKGROUND"), None)
    if bg: bg.inputs[0].default_value = (1, 1, 1, 1); bg.inputs[1].default_value = world
    made = []
    c = bpy.data.cameras.new("c"); c.lens = lens; co = bpy.data.objects.new("c", c); co.location = cam; co.rotation_euler = (Vector(look) - Vector(cam)).to_track_quat("-Z", "Y").to_euler(); sc.collection.objects.link(co); sc.camera = co; made.append(co)
    for loc, en, colr, sz in lights:
        l = bpy.data.lights.new("l", "POINT"); l.energy = en; l.color = colr; l.shadow_soft_size = sz; lo = bpy.data.objects.new("l", l); lo.location = loc; sc.collection.objects.link(lo); made.append(lo)
    sc.render.resolution_x, sc.render.resolution_y = res; sc.render.film_transparent = transparent; sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_mode = "RGBA"; sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
    for m in made: bpy.data.objects.remove(m)
