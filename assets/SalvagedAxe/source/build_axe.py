"""
SALVAGED AXE - headless Blender build (bpy 5.x)

    python3 build_axe.py <out_dir>

Builds the axe (a scrap-steel blade bolted and welded onto a steel pipe, cloth-tape grip, a
salvaged capacitor pack + battery cell wired to a dim LED strip: Rust's salvaged axe with a
cyberpunk streak) and the first-person gloved hand, bakes PBR maps, and writes:

    SalvagedAxe.glb          AxeBody (baked), AxeGlow (LED parts), ViewHand (baked)
    axe_color.png / axe_normal.png / axe_rough.png / axe_metal.png    (1024)
    hand_color.png / hand_normal.png / hand_rough.png                 (512)
    report.json              triangle counts, world extents, the asymmetric check points

Units are metres. Z is up, the handle runs along +Z from its butt at z = 0, the cutting edge
points +X, the capacitor pack is on -X, and the LED strip is on the +Y face.
"""

import json
import math
import os
import random
import sys

import bpy  # (import bpy first: it puts bmesh/mathutils on the path)
import bmesh
from mathutils import Matrix, Vector, geometry

OUT = sys.argv[-1] if len(sys.argv) > 1 and not sys.argv[-1].endswith(".py") else "/tmp/axe_out"
os.makedirs(OUT, exist_ok=True)
rng = random.Random(7)

# ---------------------------------------------------------------- scene
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = 1
scene.unit_settings.system = "METRIC"

PIPE_R = 0.0155
PIPE_TOP = 0.945
GRIP_Z = 0.19  # centre of the hand on the tape


def new_obj(name, bm, mat):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    scene.collection.objects.link(ob)
    if mat:
        ob.data.materials.append(mat)
    return ob


def shade_auto(ob, angle=40):
    for p in ob.data.polygons:
        p.use_smooth = True
    # (Blender 4.1+ has no auto-smooth flag: mark the sharp edges by hand)
    me = ob.data
    bm = bmesh.new()
    bm.from_mesh(me)
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(angle):
            e.smooth = False
    bm.to_mesh(me)
    bm.free()


def cylinder(name, mat, r1, r2, z0, z1, seg=32, cap=True, matrix=None, bevel=0.0):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=cap, cap_tris=False, segments=seg, radius1=r1, radius2=r2, depth=z1 - z0)
    bmesh.ops.translate(bm, verts=bm.verts, vec=(0, 0, (z0 + z1) / 2))
    if bevel > 0:
        edges = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(50)]
        bmesh.ops.bevel(bm, geom=edges, offset=bevel, segments=2, profile=0.5, affect="EDGES")
    if matrix:
        bmesh.ops.transform(bm, matrix=matrix, verts=bm.verts)
    ob = new_obj(name, bm, mat)
    shade_auto(ob)
    return ob


def box(name, mat, size, center, bevel=0.0, matrix=None, segs=2):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1)
    bmesh.ops.scale(bm, vec=size, verts=bm.verts)
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=segs, profile=0.5, affect="EDGES")
    bmesh.ops.translate(bm, verts=bm.verts, vec=center)
    if matrix:
        bmesh.ops.transform(bm, matrix=matrix, verts=bm.verts)
    ob = new_obj(name, bm, mat)
    shade_auto(ob)
    return ob


def hexprism(name, mat, r, h, center, axis="Y", chamfer=0.0008):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=6, radius1=r, radius2=r, depth=h)
    edges = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(50)]
    bmesh.ops.bevel(bm, geom=edges, offset=chamfer, segments=1, affect="EDGES")
    rot = {"Y": Matrix.Rotation(math.pi / 2, 4, "X"), "X": Matrix.Rotation(math.pi / 2, 4, "Y"), "Z": Matrix.Identity(4)}[axis]
    bmesh.ops.transform(bm, matrix=Matrix.Translation(center) @ rot @ Matrix.Rotation(rng.uniform(0, 1), 4, "Z"), verts=bm.verts)
    ob = new_obj(name, bm, mat)
    shade_auto(ob, 35)
    return ob


def tube_along(name, mat, pts, radius, seg=8, squash=(1.0, 1.0)):
    """A round tube through the points (cable, finger)."""
    bm = bmesh.new()
    rings = []
    for i, p in enumerate(pts):
        d = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        up = Vector((0, 0, 1)) if abs(d.z) < 0.9 else Vector((1, 0, 0))
        side = d.cross(up).normalized()
        up = side.cross(d).normalized()
        r = radius(i / (len(pts) - 1)) if callable(radius) else radius
        ring = []
        for k in range(seg):
            a = k / seg * math.tau
            ring.append(bm.verts.new(p + (side * math.cos(a) * squash[0] + up * math.sin(a) * squash[1]) * r))
        rings.append(ring)
    for a, b in zip(rings, rings[1:]):
        for k in range(seg):
            bm.faces.new((a[k], a[(k + 1) % seg], b[(k + 1) % seg], b[k]))
    for ring, flip in ((rings[0], True), (rings[-1], False)):
        c = bm.verts.new(sum((v.co for v in ring), Vector()) / seg)
        for k in range(seg):
            f = (ring[k], ring[(k + 1) % seg], c)
            bm.faces.new(tuple(reversed(f)) if flip else f)
    ob = new_obj(name, bm, mat)
    for p in ob.data.polygons:
        p.use_smooth = True
    return ob


# ---------------------------------------------------------------- materials
def node_mat(name, build):
    """build(nodes, links, tex) -> dict(color=socket, rough=socket, metal=socket, height=socket|None)"""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    tex = nt.nodes.new("ShaderNodeTexCoord")
    out = build(nt.nodes, nt.links, tex)
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(out["color"], bsdf.inputs["Base Color"])
    nt.links.new(out["rough"], bsdf.inputs["Roughness"])
    nt.links.new(out["metal"], bsdf.inputs["Metallic"])
    if out.get("height") is not None:
        bump = nt.nodes.new("ShaderNodeBump")
        bump.inputs["Distance"].default_value = out.get("bumpDist", 0.0006)
        bump.inputs["Strength"].default_value = out.get("bumpStrength", 1.0)
        nt.links.new(out["height"], bump.inputs["Height"])
        nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    mo = nt.nodes.new("ShaderNodeOutputMaterial")
    mo.name = "OUT"
    nt.links.new(bsdf.outputs["BSDF"], mo.inputs["Surface"])
    em = nt.nodes.new("ShaderNodeEmission")
    em.name = "BAKE_EMIT"
    m["sockets"] = 1
    m.node_tree.nodes["OUT"]["bsdf"] = bsdf.name
    _SOCKETS[name] = out
    return m


_SOCKETS = {}


def noise(nodes, links, tex, scale, detail=6.0, rough=0.6, coord="Object", dist=0.0, w=None):
    n = nodes.new("ShaderNodeTexNoise")
    n.inputs["Scale"].default_value = scale
    n.inputs["Detail"].default_value = detail
    n.inputs["Roughness"].default_value = rough
    if "Distortion" in n.inputs:
        n.inputs["Distortion"].default_value = dist
    links.new(tex.outputs[coord], n.inputs["Vector"])
    return n.outputs["Fac"]


def ramp(nodes, links, fac, stops):
    r = nodes.new("ShaderNodeValToRGB")
    els = r.color_ramp.elements
    while len(els) > len(stops):
        els.remove(els[-1])
    while len(els) < len(stops):
        els.new(0.5)
    for el, (pos, col) in zip(els, stops):
        el.position = pos
        el.color = col if len(col) == 4 else (*col, 1)
    links.new(fac, r.inputs["Fac"])
    return r.outputs["Color"]


def math_node(nodes, links, op, a, b=None, clamp=False):
    m = nodes.new("ShaderNodeMath")
    m.operation = op
    m.use_clamp = clamp
    for i, v in enumerate((a, b)):
        if v is None:
            continue
        if isinstance(v, (int, float)):
            m.inputs[i].default_value = v
        else:
            links.new(v, m.inputs[i])
    return m.outputs[0]


def mix_col(nodes, links, fac, a, b):
    m = nodes.new("ShaderNodeMix")
    m.data_type = "RGBA"
    links.new(fac, m.inputs["Factor"]) if not isinstance(fac, (int, float)) else None
    for sock, v in ((m.inputs[6], a), (m.inputs[7], b)):
        if isinstance(v, tuple):
            sock.default_value = (*v, 1) if len(v) == 3 else v
        else:
            links.new(v, sock)
    return m.outputs[2]


def stretched(nodes, links, tex, sx, sy, sz, coord="Object"):
    mp = nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (sx, sy, sz)
    links.new(tex.outputs[coord], mp.inputs["Vector"])
    return mp.outputs["Vector"]


def scratches(nodes, links, tex, density=600):
    """thin bright directional scratches (0..1)"""
    v = stretched(nodes, links, tex, 1, 1, 40)
    n = nodes.new("ShaderNodeTexNoise")
    n.inputs["Scale"].default_value = density
    n.inputs["Detail"].default_value = 2
    links.new(v, n.inputs["Vector"])
    return math_node(nodes, links, "GREATER_THAN", n.outputs["Fac"], 0.68)


def attr(nodes, name):
    a = nodes.new("ShaderNodeAttribute")
    a.attribute_name = name
    return a.outputs["Fac"]


# Blade: torch-cut scrap plate. Rusty steel, a ground bright edge (vertex attribute "edge" = metres
# from the cutting edge), a chipped scrap of hazard-striped road-sign paint, pitting and scratches.
def build_blade(nodes, links, tex):
    rust_n = noise(nodes, links, tex, 38, 8, 0.65, dist=0.4)
    rust_mask = math_node(nodes, links, "GREATER_THAN", rust_n, 0.5)
    rust_soft = ramp(nodes, links, rust_n, [(0.42, (0, 0, 0)), (0.62, (1, 1, 1))])
    rust_col = ramp(nodes, links, noise(nodes, links, tex, 140, 4), [(0.3, (0.09, 0.035, 0.015)), (0.55, (0.2, 0.075, 0.025)), (0.8, (0.3, 0.13, 0.05))])
    steel_col = ramp(nodes, links, noise(nodes, links, tex, 60, 3), [(0.3, (0.07, 0.07, 0.075)), (0.8, (0.13, 0.13, 0.135))])
    edge = attr(nodes, "edge")
    edge_fade = ramp(nodes, links, edge, [(0.0, (1, 1, 1)), (0.009, (1, 1, 1)), (0.013, (0, 0, 0))])  # the ground band
    scr = scratches(nodes, links, tex, 500)
    # hazard paint: diagonal stripes in a patch on the cheek, chipped away by noise
    v = stretched(nodes, links, tex, 1, 1, 1)
    wave = nodes.new("ShaderNodeTexWave")
    wave.wave_type = "BANDS"
    wave.bands_direction = "DIAGONAL"
    wave.inputs["Scale"].default_value = 18
    wave.inputs["Distortion"].default_value = 0
    links.new(v, wave.inputs["Vector"])
    stripe = math_node(nodes, links, "GREATER_THAN", wave.outputs["Fac"], 0.5)
    patch_n = noise(nodes, links, tex, 9, 2, 0.5)
    sep = nodes.new("ShaderNodeSeparateXYZ")
    links.new(tex.outputs["Object"], sep.inputs[0])
    inpatch = math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "GREATER_THAN", sep.outputs["X"], 0.07), math_node(nodes, links, "LESS_THAN", sep.outputs["Z"], 0.84))
    chip = math_node(nodes, links, "GREATER_THAN", noise(nodes, links, tex, 55, 6, 0.7), 0.46)
    paint = math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "MULTIPLY", inpatch, chip), math_node(nodes, links, "GREATER_THAN", patch_n, 0.35))
    paint = math_node(nodes, links, "MULTIPLY", paint, math_node(nodes, links, "SUBTRACT", 1, edge_fade, clamp=True))
    paint_col = mix_col(nodes, links, stripe, (0.025, 0.022, 0.02), (0.36, 0.25, 0.025))
    col = mix_col(nodes, links, rust_soft, steel_col, rust_col)
    col = mix_col(nodes, links, paint, col, paint_col)
    bright = mix_col(nodes, links, scr, (0.36, 0.365, 0.38), (0.55, 0.555, 0.57))
    col = mix_col(nodes, links, edge_fade, col, bright)
    rough = math_node(nodes, links, "ADD", math_node(nodes, links, "MULTIPLY", rust_soft, 0.5), 0.38)
    rough = math_node(nodes, links, "ADD", math_node(nodes, links, "MULTIPLY", paint, 0.15), rough)
    rough = math_node(nodes, links, "ADD", math_node(nodes, links, "MULTIPLY", edge_fade, -0.5), rough, clamp=True)
    rough = math_node(nodes, links, "SUBTRACT", rough, math_node(nodes, links, "MULTIPLY", scr, 0.15), clamp=True)
    metal = math_node(nodes, links, "SUBTRACT", 1.0, math_node(nodes, links, "MULTIPLY", rust_soft, 0.85), clamp=True)
    metal = math_node(nodes, links, "SUBTRACT", metal, paint, clamp=True)
    metal = math_node(nodes, links, "MAXIMUM", metal, edge_fade)
    pits = noise(nodes, links, tex, 420, 3, 0.5)
    height = math_node(nodes, links, "ADD", math_node(nodes, links, "MULTIPLY", rust_mask, math_node(nodes, links, "MULTIPLY", pits, 0.6)), math_node(nodes, links, "MULTIPLY", paint, 0.35))
    height = math_node(nodes, links, "SUBTRACT", height, math_node(nodes, links, "MULTIPLY", scr, 0.25))
    return {"color": col, "rough": rough, "metal": metal, "height": height, "bumpDist": 0.0005}


def build_pipe(nodes, links, tex):
    n = noise(nodes, links, tex, 90, 5)
    spots = ramp(nodes, links, noise(nodes, links, tex, 30, 6, 0.7, dist=0.3), [(0.55, (0, 0, 0)), (0.7, (1, 1, 1))])
    scr = scratches(nodes, links, tex, 700)
    base = ramp(nodes, links, n, [(0.3, (0.16, 0.162, 0.168)), (0.7, (0.24, 0.244, 0.25))])
    col = mix_col(nodes, links, spots, base, (0.3, 0.13, 0.05))
    col = mix_col(nodes, links, math_node(nodes, links, "MULTIPLY", scr, 0.6), col, (0.45, 0.46, 0.47))
    rough = math_node(nodes, links, "ADD", math_node(nodes, links, "MULTIPLY", spots, 0.4), math_node(nodes, links, "ADD", 0.42, math_node(nodes, links, "MULTIPLY", n, 0.12)))
    metal = math_node(nodes, links, "SUBTRACT", 1.0, math_node(nodes, links, "MULTIPLY", spots, 0.8))
    return {"color": col, "rough": rough, "metal": metal, "height": math_node(nodes, links, "ADD", math_node(nodes, links, "MULTIPLY", spots, 0.5), math_node(nodes, links, "MULTIPLY", scr, -0.3))}


def build_tape(nodes, links, tex):
    # cloth tape: fine weave, grime, a sheen where hands have polished it
    v = stretched(nodes, links, tex, 1, 1, 1)
    ch = nodes.new("ShaderNodeTexChecker")
    ch.inputs["Scale"].default_value = 260
    links.new(v, ch.inputs["Vector"])
    weave = ch.outputs["Fac"]
    grime = noise(nodes, links, tex, 70, 5)
    col = ramp(nodes, links, grime, [(0.3, (0.018, 0.018, 0.02)), (0.75, (0.05, 0.048, 0.045))])
    rough = math_node(nodes, links, "ADD", 0.72, math_node(nodes, links, "MULTIPLY", grime, 0.2))
    return {"color": col, "rough": rough, "metal": math_node(nodes, links, "MULTIPLY", grime, 0.0), "height": math_node(nodes, links, "MULTIPLY", weave, 0.4), "bumpDist": 0.0002}


def build_dark_steel(nodes, links, tex):
    n = noise(nodes, links, tex, 120, 4)
    rust = ramp(nodes, links, noise(nodes, links, tex, 60, 6, 0.7), [(0.6, (0, 0, 0)), (0.72, (1, 1, 1))])
    col = mix_col(nodes, links, rust, ramp(nodes, links, n, [(0.3, (0.12, 0.12, 0.125)), (0.7, (0.2, 0.2, 0.205))]), (0.28, 0.12, 0.05))
    return {"color": col, "rough": math_node(nodes, links, "ADD", 0.4, math_node(nodes, links, "MULTIPLY", rust, 0.4)), "metal": math_node(nodes, links, "SUBTRACT", 1, rust), "height": math_node(nodes, links, "MULTIPLY", rust, 0.4)}


def build_weld(nodes, links, tex):
    n = noise(nodes, links, tex, 300, 6, 0.7)
    heat = noise(nodes, links, tex, 25, 2)
    col = ramp(nodes, links, heat, [(0.3, (0.07, 0.06, 0.06)), (0.5, (0.16, 0.12, 0.08)), (0.65, (0.09, 0.09, 0.14)), (0.8, (0.2, 0.15, 0.1))])
    return {"color": col, "rough": math_node(nodes, links, "ADD", 0.55, math_node(nodes, links, "MULTIPLY", n, 0.3)), "metal": math_node(nodes, links, "ADD", 0.6, math_node(nodes, links, "MULTIPLY", n, 0.2)), "height": n, "bumpDist": 0.0008}


def build_gunmetal(nodes, links, tex):
    # the capacitor pack: dark painted housing, paint worn through to bright metal on the edges
    wear = math_node(nodes, links, "MULTIPLY", scratches(nodes, links, tex, 420), math_node(nodes, links, "GREATER_THAN", noise(nodes, links, tex, 35, 3), 0.55))
    n = noise(nodes, links, tex, 80, 4)
    col = mix_col(nodes, links, wear, ramp(nodes, links, n, [(0.3, (0.025, 0.027, 0.03)), (0.7, (0.045, 0.048, 0.052))]), (0.32, 0.32, 0.34))
    rough = math_node(nodes, links, "SUBTRACT", math_node(nodes, links, "ADD", 0.5, math_node(nodes, links, "MULTIPLY", n, 0.15)), math_node(nodes, links, "MULTIPLY", wear, 0.25))
    metal = math_node(nodes, links, "ADD", 0.15, math_node(nodes, links, "MULTIPLY", wear, 0.85))
    return {"color": col, "rough": rough, "metal": metal, "height": math_node(nodes, links, "MULTIPLY", wear, -0.3)}


def build_rubber(nodes, links, tex):
    n = noise(nodes, links, tex, 150, 5)
    return {"color": ramp(nodes, links, n, [(0.3, (0.02, 0.02, 0.02)), (0.8, (0.045, 0.043, 0.04))]), "rough": math_node(nodes, links, "ADD", 0.78, math_node(nodes, links, "MULTIPLY", n, 0.15)), "metal": math_node(nodes, links, "MULTIPLY", n, 0.0), "height": math_node(nodes, links, "MULTIPLY", n, 0.3)}


def build_battery(nodes, links, tex):
    # a salvaged cell: faded yellow-black wrap, scuffed
    sep = nodes.new("ShaderNodeSeparateXYZ")
    links.new(tex.outputs["Object"], sep.inputs[0])
    band = math_node(nodes, links, "GREATER_THAN", math_node(nodes, links, "FRACT", math_node(nodes, links, "MULTIPLY", sep.outputs["Z"], 60)), 0.75)
    n = noise(nodes, links, tex, 140, 5)
    col = mix_col(nodes, links, band, (0.03, 0.03, 0.03), (0.42, 0.3, 0.03))
    col = mix_col(nodes, links, math_node(nodes, links, "GREATER_THAN", n, 0.68), col, (0.12, 0.11, 0.1))
    return {"color": col, "rough": math_node(nodes, links, "ADD", 0.45, math_node(nodes, links, "MULTIPLY", n, 0.3)), "metal": math_node(nodes, links, "MULTIPLY", n, 0.0), "height": math_node(nodes, links, "MULTIPLY", n, 0.2)}


def build_glove(nodes, links, tex):
    # worn black leather glove: creases, scuffs going grey
    n = noise(nodes, links, tex, 220, 6, 0.6)
    crease = noise(nodes, links, tex, 60, 3, 0.5, dist=1.5)
    scuff = ramp(nodes, links, noise(nodes, links, tex, 45, 6, 0.7), [(0.6, (0, 0, 0)), (0.75, (1, 1, 1))])
    col = mix_col(nodes, links, scuff, ramp(nodes, links, n, [(0.3, (0.025, 0.022, 0.02)), (0.8, (0.05, 0.045, 0.04))]), (0.13, 0.12, 0.11))
    return {"color": col, "rough": math_node(nodes, links, "ADD", 0.45, math_node(nodes, links, "MULTIPLY", scuff, 0.35)), "metal": math_node(nodes, links, "MULTIPLY", n, 0.0), "height": math_node(nodes, links, "ADD", n, crease), "bumpDist": 0.0004}


def build_sleeve(nodes, links, tex):
    # dark olive canvas jacket sleeve, dirty
    v = stretched(nodes, links, tex, 1, 1, 1)
    ch = nodes.new("ShaderNodeTexChecker")
    ch.inputs["Scale"].default_value = 700
    links.new(v, ch.inputs["Vector"])
    n = noise(nodes, links, tex, 40, 6)
    col = ramp(nodes, links, n, [(0.3, (0.022, 0.025, 0.018)), (0.75, (0.05, 0.054, 0.036))])
    return {"color": col, "rough": math_node(nodes, links, "ADD", 0.85, math_node(nodes, links, "MULTIPLY", n, 0.1)), "metal": math_node(nodes, links, "MULTIPLY", n, 0.0), "height": math_node(nodes, links, "ADD", math_node(nodes, links, "MULTIPLY", ch.outputs["Fac"], 0.3), n), "bumpDist": 0.0005}


M = {
    "Blade": node_mat("Blade", build_blade),
    "Pipe": node_mat("Pipe", build_pipe),
    "Tape": node_mat("Tape", build_tape),
    "DarkSteel": node_mat("DarkSteel", build_dark_steel),
    "Weld": node_mat("Weld", build_weld),
    "Gunmetal": node_mat("Gunmetal", build_gunmetal),
    "Rubber": node_mat("Rubber", build_rubber),
    "Battery": node_mat("Battery", build_battery),
    "Glove": node_mat("Glove", build_glove),
    "Sleeve": node_mat("Sleeve", build_sleeve),
}
glow_mat = bpy.data.materials.new("Glow")
glow_mat.use_nodes = True
gb = glow_mat.node_tree.nodes.get("Principled BSDF")
gb.inputs["Base Color"].default_value = (0.25, 0.95, 1.0, 1)
gb.inputs["Emission Color"].default_value = (0.25, 0.95, 1.0, 1)
gb.inputs["Emission Strength"].default_value = 3

axe_parts, glow_parts, hand_parts, hand_glow = [], [], [], []

# ---------------------------------------------------------------- pipe, cap, butt
axe_parts.append(cylinder("Pipe", M["Pipe"], PIPE_R, PIPE_R, 0.018, PIPE_TOP, seg=28, cap=False))
axe_parts.append(cylinder("PipeInner", M["DarkSteel"], PIPE_R * 0.8, PIPE_R * 0.8, PIPE_TOP - 0.01, PIPE_TOP, seg=20, cap=True))
axe_parts.append(cylinder("TopCap", M["DarkSteel"], 0.0185, 0.0175, PIPE_TOP - 0.002, PIPE_TOP + 0.005, seg=28, bevel=0.0012))
# rubber butt cap, with a lip
axe_parts.append(cylinder("ButtCap", M["Rubber"], 0.0185, 0.0178, 0.0, 0.036, seg=28, bevel=0.003))
axe_parts.append(cylinder("ButtLip", M["Rubber"], 0.0192, 0.0192, 0.03, 0.038, seg=28, bevel=0.0015))

# ---------------------------------------------------------------- tape grip (overlapping helix)
def tape_helix(z0, z1, width=0.024, pitch=0.019, r=PIPE_R + 0.0004, step=28):
    bm = bmesh.new()
    turns = (z1 - z0 - width) / pitch
    n = int(turns * step)
    lo, hi = [], []
    for i in range(n + 1):
        t = i / step
        a = t * math.tau
        z = z0 + t * pitch
        wob = rng.uniform(-0.00012, 0.00012)
        # the upper edge sits a little further out, so each wrap laps over the one below
        lo.append(bm.verts.new((math.cos(a) * (r + wob), math.sin(a) * (r + wob), z)))
        hi.append(bm.verts.new((math.cos(a) * (r + 0.0011 + wob), math.sin(a) * (r + 0.0011 + wob), z + width)))
    for i in range(n):
        bm.faces.new((lo[i], lo[i + 1], hi[i + 1], hi[i]))
    # thickness
    bmesh.ops.solidify(bm, geom=list(bm.faces), thickness=0.0006)
    ob = new_obj("Tape", bm, M["Tape"])
    for p in ob.data.polygons:
        p.use_smooth = True
    return ob


axe_parts.append(tape_helix(0.045, 0.345))
# a couple of tape bands higher up holding the battery
for z in (0.40, 0.47):
    axe_parts.append(cylinder("BatteryStrap", M["Tape"], PIPE_R + 0.0016, PIPE_R + 0.0016, z - 0.008, z + 0.008, seg=28, cap=False))

# ---------------------------------------------------------------- the blade
# outline (x, z) of the cut plate, clockwise from the top at the pipe. The cutting edge is EDGE_FROM..EDGE_TO.
OUTLINE = [
    (-0.006, 0.935), (0.03, 0.947), (0.07, 0.958), (0.11, 0.975), (0.15, 0.992), (0.182, 1.006),
    (0.198, 0.975), (0.207, 0.93), (0.211, 0.88), (0.212, 0.83), (0.209, 0.78), (0.2, 0.73), (0.188, 0.685), (0.172, 0.646),
    (0.15, 0.655), (0.125, 0.675), (0.1, 0.7), (0.075, 0.72), (0.045, 0.735), (0.015, 0.742), (-0.006, 0.745),
]
EDGE_FROM, EDGE_TO = 5, 13


def subdivide_outline(pts, max_len=0.006):
    out = []
    for i in range(len(pts)):
        a, b = Vector(pts[i]), Vector(pts[(i + 1) % len(pts)])
        n = max(1, int((b - a).length / max_len))
        for k in range(n):
            out.append(a.lerp(b, k / n))
    return out


edge_curve = [Vector(p) for p in OUTLINE[EDGE_FROM:EDGE_TO + 1]]
# a smooth edge (Catmull-Rom through the edge points) and torch-cut jitter on the rest
def catmull(pts, per=10):
    out = []
    for i in range(len(pts) - 1):
        p0, p1, p2, p3 = pts[max(i - 1, 0)], pts[i], pts[i + 1], pts[min(i + 2, len(pts) - 1)]
        for k in range(per):
            t = k / per
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    out.append(pts[-1])
    return out


edge_smooth = catmull(edge_curve, 10)
rest = subdivide_outline(OUTLINE[EDGE_TO:] + OUTLINE[:EDGE_FROM + 1])
# subdivide_outline closes the loop; drop the closing segment back to the edge's start
rest = rest[: -max(1, int((Vector(OUTLINE[EDGE_FROM]) - Vector(OUTLINE[EDGE_TO])).length / 0.006))]
jittered = []
for i, p in enumerate(rest):
    if 0 < i < len(rest) - 1 and p.x > 0.004:
        p = p + Vector((rng.uniform(-0.0007, 0.0007), rng.uniform(-0.0007, 0.0007)))
    jittered.append(p)
outline2d = edge_smooth[:-1] + jittered[:-1]
# (two nicks in the edge, as if it has hit something hard)
for frac, depth in ((0.3, 0.0022), (0.62, 0.0016)):
    k = int(len(edge_smooth) * frac)
    for d, w in ((-1, 0.4), (0, 1), (1, 0.4)):
        p = outline2d[k + d]
        outline2d[k + d] = p - Vector((depth * w, 0))

HOLES = [((0.032, 0.79), 0.0045, 10), ((0.032, 0.898), 0.0045, 10), ((0.082, 0.862), 0.0135, 22)]


def edge_dist(p):
    best = 1e9
    for a, b in zip(edge_smooth, edge_smooth[1:]):
        ab = b - a
        t = max(0, min(1, (p - a).dot(ab) / max(ab.length_squared, 1e-12)))
        best = min(best, (a + ab * t - p).length)
    return best


def build_blade():
    T = 0.0042  # half thickness: an 8.4 mm plate
    verts2d = [p.to_tuple() for p in outline2d]
    edges = [(i, (i + 1) % len(outline2d)) for i in range(len(outline2d))]
    faces_in = [list(range(len(outline2d)))]
    hole_loops = []
    for (cx, cz), r, seg in HOLES:
        start = len(verts2d)
        for k in range(seg):
            a = k / seg * math.tau
            verts2d.append((cx + math.cos(a) * r, cz + math.sin(a) * r))
        loop = list(range(start, start + seg))
        hole_loops.append(loop)
        faces_in.append(loop)
        edges += [(loop[k], loop[(k + 1) % seg]) for k in range(seg)]
    # interior points so the edge taper has vertices to bend
    xs = [p[0] for p in verts2d]
    zs = [p[1] for p in verts2d]
    poly = [Vector(p) for p in outline2d]

    def inside(x, z):
        c = False
        j = len(poly) - 1
        for i in range(len(poly)):
            if (poly[i].y > z) != (poly[j].y > z) and x < (poly[j].x - poly[i].x) * (z - poly[i].y) / (poly[j].y - poly[i].y) + poly[i].x:
                c = not c
            j = i
        return c

    step = 0.0085
    x = min(xs) + step
    while x < max(xs):
        z = min(zs) + step
        while z < max(zs):
            q = Vector((x + rng.uniform(-0.0006, 0.0006), z + rng.uniform(-0.0006, 0.0006)))
            ok = inside(q.x, q.y) and all((q - Vector(c)).length > r + 0.002 for c, r, _ in HOLES)
            # finer near the edge
            if ok and (edge_dist(q) > 0.0025):
                verts2d.append(q.to_tuple())
            z += step if edge_dist(Vector((x, z))) > 0.03 else step * 0.6
        x += step
    res = geometry.delaunay_2d_cdt([Vector(v) for v in verts2d], edges, faces_in, 2, 1e-7)
    out_verts, _, out_faces = res[0], res[1], res[2]
    bm = bmesh.new()
    lay = bm.verts.layers.float.new("edge")
    front, back = [], []
    for v in out_verts:
        p = Vector((v.x, v.y))
        d = edge_dist(p)
        # the edge: ground down from the full plate to a sharp edge over the last 26 mm (a convex bevel)
        k = min(1.0, d / 0.026)
        t = T * (0.1 + 0.9 * (1 - (1 - k) ** 2))
        fv = bm.verts.new((v.x, t, v.y))
        bv = bm.verts.new((v.x, -t, v.y))
        fv[lay] = d
        bv[lay] = d
        front.append(fv)
        back.append(bv)
    for f in out_faces:
        try:
            bm.faces.new([front[i] for i in f])
            bm.faces.new([back[i] for i in reversed(f)])
        except ValueError:
            pass
    bm.verts.ensure_lookup_table()
    # walls: every boundary edge of the front face gets a quad to the back
    bm.edges.ensure_lookup_table()
    idx = {v: i for i, v in enumerate(front)}
    for e in list(bm.edges):
        if len(e.link_faces) == 1 and e.verts[0] in idx and e.verts[1] in idx:
            f = e.link_faces[0]
            a, b = e.verts
            # keep the winding of the face
            loop = [l for l in f.loops if l.vert == a][0]
            if loop.link_loop_next.vert != b:
                a, b = b, a
            try:
                bm.faces.new((b, a, back[idx[a]], back[idx[b]]))
            except ValueError:
                pass
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = new_obj("Blade", bm, M["Blade"])
    # the "edge" layer becomes a point attribute the material reads
    shade_auto(ob, 30)
    return ob


blade = build_blade()
axe_parts.append(blade)

# ---------------------------------------------------------------- clamps, bolts, nuts
for (cx, cz), r, seg in HOLES[:2]:
    # a steel strap round the pipe whose two tabs sandwich the blade at the bolt
    axe_parts.append(cylinder("Strap", M["DarkSteel"], PIPE_R + 0.0024, PIPE_R + 0.0024, cz - 0.008, cz + 0.008, seg=28, cap=False))
    for s in (1, -1):
        axe_parts.append(box("StrapTab", M["DarkSteel"], (0.03, 0.0024, 0.016), (0.026, s * 0.0055, cz), bevel=0.0007))
    # bolt head (+Y), washer + nut (-Y), thread stub
    axe_parts.append(hexprism("BoltHead", M["DarkSteel"], 0.0068, 0.0045, Vector((cx, 0.0091, cz)), "Y"))
    axe_parts.append(cylinder("Washer", M["DarkSteel"], 0.0085, 0.0085, -0.0078, -0.0066, seg=20, matrix=Matrix.Translation((cx, 0, cz)) @ Matrix.Rotation(math.pi / 2, 4, "X")))
    axe_parts.append(hexprism("Nut", M["DarkSteel"], 0.0068, 0.005, Vector((cx, -0.0104, cz)), "Y"))
    axe_parts.append(cylinder("Thread", M["DarkSteel"], 0.0032, 0.0032, 0.0128, 0.017, seg=12, matrix=Matrix.Translation((cx, 0, cz)) @ Matrix.Rotation(-math.pi / 2, 4, "X")))
# a rivet row along the spine (old sign rivets)
for x, z in ((0.12, 0.952), (0.155, 0.967)):
    for s in (1, -1):
        axe_parts.append(cylinder("Rivet", M["DarkSteel"], 0.0035, 0.0028, 0, 0.0016, seg=14, matrix=Matrix.Translation((x, s * 0.0042, z)) @ Matrix.Rotation(-s * math.pi / 2, 4, "X")))

# ---------------------------------------------------------------- weld beads
def weld_run(name, pts, r=0.0036, count=None):
    bm = bmesh.new()
    pts = [Vector(p) for p in pts]
    total = sum((b - a).length for a, b in zip(pts, pts[1:]))
    count = count or int(total / (r * 0.9))
    seglen = [(b - a).length for a, b in zip(pts, pts[1:])]
    for i in range(count):
        d = i / max(count - 1, 1) * total
        k = 0
        while k < len(seglen) - 1 and d > seglen[k]:
            d -= seglen[k]
            k += 1
        p = pts[k].lerp(pts[k + 1], min(1, d / max(seglen[k], 1e-9)))
        m = Matrix.Translation(p + Vector((rng.uniform(-3e-4, 3e-4),) * 3)) @ Matrix.Diagonal((r * rng.uniform(0.85, 1.1), r * rng.uniform(0.85, 1.1), r * 0.75, 1))
        geom = bmesh.ops.create_icosphere(bm, subdivisions=1, radius=1)
        bmesh.ops.transform(bm, matrix=m, verts=geom["verts"])
    ob = new_obj(name, bm, M["Weld"])
    for p in ob.data.polygons:
        p.use_smooth = True
    return ob


for s in (1, -1):
    y = s * (0.0042 + 0.0008)
    axe_parts.append(weld_run("WeldSeam", [(0.013, y, 0.748), (0.014, y, 0.8), (0.0145, y, 0.88), (0.014, y, 0.934)], 0.0034))
# weld ring under the cap
axe_parts.append(weld_run("WeldCap", [(math.cos(a) * (PIPE_R + 0.0008), math.sin(a) * (PIPE_R + 0.0008), PIPE_TOP - 0.003) for a in [k / 24 * math.tau for k in range(25)]], 0.0026))

# ---------------------------------------------------------------- capacitor pack (back of the head, -X)
HX = -0.043
axe_parts.append(box("Housing", M["Gunmetal"], (0.044, 0.03, 0.082), (HX, 0, 0.84), bevel=0.0035, segs=3))
for k in range(6):
    axe_parts.append(box("Fin", M["Gunmetal"], (0.006, 0.028, 0.0028), (HX - 0.024, 0, 0.808 + k * 0.0125), bevel=0.0006, segs=1))
# the bracket welded to the pipe that carries it
axe_parts.append(box("Bracket", M["DarkSteel"], (0.026, 0.02, 0.06), (-0.019, 0, 0.84), bevel=0.0012))
axe_parts.append(weld_run("WeldBracket", [(-0.014, 0.011, 0.812), (-0.014, 0.011, 0.868)], 0.0026))
for z in (0.818, 0.862):
    axe_parts.append(hexprism("HousingScrew", M["DarkSteel"], 0.0032, 0.002, Vector((HX + 0.012, 0.0158, z)), "Y"))
# the glow window on the +Y side of the pack and two status pips
glow_parts.append(box("PackWindow", glow_mat, (0.022, 0.002, 0.034), (HX - 0.004, 0.0152, 0.846), bevel=0.0006, segs=1))

# ---------------------------------------------------------------- battery cell + cable
BAT = Vector((-0.024, 0.0, 0.435))
axe_parts.append(cylinder("Battery", M["Battery"], 0.0108, 0.0108, BAT.z - 0.045, BAT.z + 0.045, seg=24, bevel=0.0012, matrix=Matrix.Translation((BAT.x, BAT.y, 0))))
axe_parts.append(cylinder("BatteryEnd", M["DarkSteel"], 0.0085, 0.0085, BAT.z + 0.045, BAT.z + 0.05, seg=20, bevel=0.0008, matrix=Matrix.Translation((BAT.x, BAT.y, 0))))
axe_parts.append(cylinder("BatteryEnd", M["DarkSteel"], 0.0085, 0.0085, BAT.z - 0.05, BAT.z - 0.045, seg=20, bevel=0.0008, matrix=Matrix.Translation((BAT.x, BAT.y, 0))))
for z in (0.40, 0.47):
    # the tape bands go round the battery too
    axe_parts.append(cylinder("BatteryTape", M["Tape"], 0.0118, 0.0118, z - 0.008, z + 0.008, seg=24, cap=False, matrix=Matrix.Translation((BAT.x, BAT.y, 0))))
cable_pts = []
for i in range(40):
    t = i / 39
    z = (BAT.z + 0.05) + t * (0.80 - BAT.z - 0.05)
    # the cable spirals loosely up the -X/+Y side of the pipe and into the pack
    a = math.pi * 0.85 + math.sin(t * math.pi * 3) * 0.25
    r = PIPE_R + 0.0045 + 0.004 * math.sin(t * math.pi)
    cable_pts.append(Vector((math.cos(a) * r - 0.006 * (1 - t), math.sin(a) * r * 0.6 + 0.004, z)))
cable_pts.append(Vector((HX + 0.01, 0.01, 0.803)))
axe_parts.append(tube_along("Cable", M["Rubber"], cable_pts, 0.0024, 8))
# zip ties on the cable
for z in (0.56, 0.68):
    axe_parts.append(cylinder("ZipTie", M["Rubber"], PIPE_R + 0.0085, PIPE_R + 0.0085, z - 0.0025, z + 0.0025, seg=28, cap=False))
    axe_parts.append(box("ZipHead", M["Rubber"], (0.006, 0.005, 0.006), (PIPE_R + 0.009, 0.0, z), bevel=0.0008))

# ---------------------------------------------------------------- LEDs: a strip in the spine and a ring in the big hole
def led_strip(y):
    pts = [Vector((0.035, y, 0.93)), Vector((0.08, y, 0.942)), Vector((0.125, y, 0.958)), Vector((0.16, y, 0.973))]
    return tube_along("LEDStrip", glow_mat, pts, 0.0012, 6)


glow_parts.append(led_strip(0.0046))
glow_parts.append(led_strip(-0.0046))
(cx, cz), r, _ = HOLES[2]
bm = bmesh.new()
bmesh.ops.create_cone(bm, cap_ends=False, segments=28, radius1=r + 0.0001, radius2=r + 0.0001, depth=0.006)
bmesh.ops.transform(bm, matrix=Matrix.Translation((cx, 0, cz)) @ Matrix.Rotation(math.pi / 2, 4, "X"), verts=bm.verts)
bmesh.ops.reverse_faces(bm, faces=bm.faces)
glow_parts.append(new_obj("HoleRing", bm, glow_mat))

# ---------------------------------------------------------------- the first-person hand (right hand, glove)
# forearm points +X (towards the edge side), palm on the -Y side of the handle, fingers wrap +X -> +Y -> -X
def finger(name, z, radius, start, end, thick, knuckle_plate=True):
    pts = []
    n = 18
    for i in range(n + 1):
        t = i / n
        a = math.radians(start + (end - start) * t)
        rr = radius * (1 - 0.12 * t)  # the fingertips tuck in
        pts.append(Vector((math.cos(a) * rr, math.sin(a) * rr, z + 0.002 * math.sin(t * math.pi))))
    def profile(t):
        # three segments: a swelling at each knuckle joint, a rounded tip
        joints = sum(0.1 * math.exp(-((t - j) / 0.045) ** 2) for j in (0.12, 0.47, 0.76))
        tip = math.sqrt(max(0.0, 1 - max(0.0, (t - 0.9) / 0.1) ** 2)) if t > 0.9 else 1.0
        return thick * (1.0 - 0.22 * t + joints) * max(tip, 0.35)

    # (a little flatter radially and taller along the handle, so neighbouring fingers press together)
    ob = tube_along(name, M["Glove"], pts, profile, 12, (0.86, 1.08))
    hand_parts.append(ob)
    if knuckle_plate:
        # a hard protective plate over the knuckle (tactical glove)
        a = math.radians(start + (end - start) * 0.18)
        p = Vector((math.cos(a) * (radius + thick * 0.9), math.sin(a) * (radius + thick * 0.9), z))
        hand_parts.append(box("KnucklePlate", M["Gunmetal"], (0.004, 0.016, 0.012), (0, 0, 0), bevel=0.0012, matrix=Matrix.Translation(p) @ Matrix.Rotation(a, 4, "Z")))


FINGER_R = PIPE_R + 0.0105
for i, (dz, th, ext) in enumerate(((0.031, 0.0098, 0), (0.0105, 0.0102, 8), (-0.0105, 0.0098, 4), (-0.03, 0.0086, -6))):
    finger("Finger", GRIP_Z + dz, FINGER_R + 0.0008 * (1 - i), -70, 205 + ext, th)
# thumb: from the palm's top back corner, over the top of the index finger
thumb = [Vector((-0.03, -0.034, GRIP_Z + 0.036)), Vector((-0.02, -0.028, GRIP_Z + 0.046)), Vector((0.0, -0.022, GRIP_Z + 0.05)), Vector((0.016, -0.008, GRIP_Z + 0.049)), Vector((0.022, 0.012, GRIP_Z + 0.046)), Vector((0.018, 0.024, GRIP_Z + 0.042))]
hand_parts.append(tube_along("Thumb", M["Glove"], catmull(thumb, 4), lambda t: 0.0112 * (1 - 0.3 * t), 10))
# palm: a rounded block on the -Y side
hand_parts.append(box("Palm", M["Glove"], (0.085, 0.03, 0.082), (-0.01, -0.03, GRIP_Z), bevel=0.012, segs=4))
hand_parts.append(box("BackPlate", M["Gunmetal"], (0.05, 0.004, 0.05), (-0.016, -0.046, GRIP_Z + 0.002), bevel=0.0018, segs=2))
# cuff and sleeve, running back from the wrist along -X
cuff_m = Matrix.Translation((-0.06, -0.03, GRIP_Z)) @ Matrix.Rotation(-math.pi / 2, 4, "Y")
hand_parts.append(cylinder("Cuff", M["Glove"], 0.034, 0.03, 0, 0.055, seg=24, bevel=0.003, matrix=cuff_m))
hand_parts.append(cylinder("CuffStrap", M["Rubber"], 0.0352, 0.0352, 0.012, 0.024, seg=24, matrix=cuff_m))
hand_glow.append(box("CuffLED", glow_mat, (0.006, 0.003, 0.006), (-0.078, -0.066, GRIP_Z + 0.01), bevel=0.001, segs=1))
sleeve_m = Matrix.Translation((-0.1, -0.03, GRIP_Z)) @ Matrix.Rotation(-math.pi / 2, 4, "Y")
sl = cylinder("Sleeve", M["Sleeve"], 0.04, 0.047, 0, 0.26, seg=28, cap=True, matrix=sleeve_m)
# canvas folds
for v in sl.data.vertices:
    v.co += Vector((0, math.sin(v.co.x * 90) * 0.0015, math.cos(v.co.x * 60 + v.co.y * 40) * 0.0015))
hand_parts.append(sl)

# ---------------------------------------------------------------- join, UV, bake
def join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = name
    ob.data.name = name
    return ob


_counts = {}
for o in axe_parts:
    o.data.calc_loop_triangles()
    _counts[o.name.split(".")[0]] = _counts.get(o.name.split(".")[0], 0) + len(o.data.loop_triangles)
print("PARTS", sorted(_counts.items(), key=lambda kv: -kv[1])[:10])
body = join(axe_parts, "AxeBody")
glow = join(glow_parts, "AxeGlow")
hand = join(hand_parts, "ViewHand")
hand_led = join(hand_glow, "HandGlow")
# the glove's cuff LED rides with the hand in game; split it out of the axe glow
bpy.ops.object.select_all(action="DESELECT")


def smart_uv(ob, margin=0.006):
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(55), island_margin=margin, area_weight=0.0, correct_aspect=True, scale_to_bounds=False)
    bpy.ops.uv.pack_islands(margin=margin, rotate=True)
    bpy.ops.object.mode_set(mode="OBJECT")


smart_uv(body)
smart_uv(hand, 0.01)


def bake(ob, prefix, res, passes):
    imgs = {}
    for p in passes:
        img = bpy.data.images.new(f"{prefix}_{p}", res, res, alpha=False, float_buffer=False)
        if p in ("normal", "rough", "metal"):
            img.colorspace_settings.name = "Non-Color"
        imgs[p] = img
    mats = [s.material for s in ob.material_slots]
    for p, img in imgs.items():
        for m in mats:
            nt = m.node_tree
            for n in nt.nodes:
                n.select = False
            tn = nt.nodes.get("BAKE_TARGET") or nt.nodes.new("ShaderNodeTexImage")
            tn.name = "BAKE_TARGET"
            tn.image = img
            tn.select = True
            nt.nodes.active = tn
            out = nt.nodes["OUT"]
            bsdf = nt.nodes[out["bsdf"]]
            em = nt.nodes["BAKE_EMIT"]
            sk = _SOCKETS[m.name]
            for l in list(out.inputs["Surface"].links):
                nt.links.remove(l)
            if p == "normal":
                nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
            else:
                src = {"color": sk["color"], "rough": sk["rough"], "metal": sk["metal"]}[p]
                nt.links.new(src, em.inputs["Color"])
                nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
        bpy.ops.object.select_all(action="DESELECT")
        ob.select_set(True)
        bpy.context.view_layer.objects.active = ob
        scene.render.bake.margin = 6
        scene.cycles.samples = 1 if p != "normal" else 4
        bpy.ops.object.bake(type="NORMAL" if p == "normal" else "EMIT", normal_space="TANGENT")
        img.filepath_raw = os.path.join(OUT, f"{prefix}_{p}.png")
        img.file_format = "PNG"
        img.save()
        print("baked", prefix, p)
    # final look for the GLB: an image-textured principled material
    final = bpy.data.materials.new(prefix + "_Baked")
    final.use_nodes = True
    nt = final.node_tree
    b = nt.nodes.get("Principled BSDF")
    t = nt.nodes.new("ShaderNodeTexImage")
    t.image = imgs["color"]
    nt.links.new(t.outputs["Color"], b.inputs["Base Color"])
    if "normal" in imgs:
        tn = nt.nodes.new("ShaderNodeTexImage")
        tn.image = imgs["normal"]
        nm = nt.nodes.new("ShaderNodeNormalMap")
        nt.links.new(tn.outputs["Color"], nm.inputs["Color"])
        nt.links.new(nm.outputs["Normal"], b.inputs["Normal"])
    ob.data.materials.clear()
    ob.data.materials.append(final)
    return imgs


# the blade's "edge" layer was a bmesh float layer: it lives on as a mesh attribute named "edge"
assert body.data.attributes.get("edge") is not None, "blade edge attribute lost in the join"
bake(body, "axe", 1024, ["color", "rough", "metal", "normal"])
bake(hand, "hand", 512, ["color", "rough", "normal"])

# ---------------------------------------------------------------- report + export
def stats(ob):
    me = ob.data
    me.calc_loop_triangles()
    ws = [ob.matrix_world @ v.co for v in me.vertices]
    lo = Vector((min(v.x for v in ws), min(v.y for v in ws), min(v.z for v in ws)))
    hi = Vector((max(v.x for v in ws), max(v.y for v in ws), max(v.z for v in ws)))
    return {"tris": len(me.loop_triangles), "min": lo[:], "max": hi[:]}


report = {o.name: stats(o) for o in (body, glow, hand, hand_led)}
report["notes"] = {
    "up": "+Z (handle butt at z=0, top cap at ~0.95)",
    "edge": "+X (blade tip x~0.21)",
    "pack": "-X (capacitor pack x~-0.065)",
    "led_strip_side": "both faces, PackWindow on +Y",
    "grip_centre_m": [0, 0, GRIP_Z],
}
for k, v in report.items():
    if isinstance(v, dict) and "tris" in v:
        assert v["tris"] < 20000, f"{k} has {v['tris']} triangles (Roblox limit 20000)"
with open(os.path.join(OUT, "report.json"), "w") as f:
    json.dump(report, f, indent=1)
print(json.dumps(report, indent=1))

bpy.ops.object.select_all(action="DESELECT")
for o in (body, glow, hand, hand_led):
    o.select_set(True)
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "SalvagedAxe.glb"), export_format="GLB", use_selection=True, export_apply=True, export_yup=True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "SalvagedAxe.blend"))
print("done")
