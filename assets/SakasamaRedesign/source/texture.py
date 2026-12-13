"""Sakasama redesign, stage 2: UVs into one atlas and a bake of the colour, roughness, normal and
emissive maps (run after build.py, in the same Blender). Writes textures/*.png."""
import bpy, bmesh, os, math

OUT = "C:/Users/Tjcol/spine-tingler/assets/SakasamaRedesign"
TEX = OUT + "/textures"
os.makedirs(TEX, exist_ok=True)
SIZE = 2048

# where each part's islands go in the atlas: (x0, y0, w, h)
REGION = {
    "Gown": (0.0, 0.0, 0.5, 1.0),
    "Body": (0.5, 0.0, 0.25, 0.62),
    "Head": (0.5, 0.62, 0.25, 0.38),
    "Hair": (0.75, 0.0, 0.25, 0.84),
    "Mouth": (0.75, 0.84, 0.08, 0.08),
    "Teeth": (0.83, 0.84, 0.08, 0.08),
    "EyeL": (0.75, 0.92, 0.08, 0.08),
    "EyeR": (0.83, 0.92, 0.08, 0.08),
}
# how each surface reacts to light
ROUGH = {"Gown": 0.8, "Body": 0.6, "Head": 0.55, "Hair": 0.42, "Mouth": 0.55, "Teeth": 0.4, "EyeL": 0.12, "EyeR": 0.2}
EMIT = {"EyeL": 1.0, "EyeR": 0.0}
BUMP = {"Gown": ("noise", 0.12, 3.5), "Body": ("noise", 0.12, 40.0), "Head": ("noise", 0.1, 45.0), "Hair": ("wave", 0.15, 90.0)}


def activate(o):
    for x in bpy.context.scene.objects:
        x.select_set(False)
    o.select_set(True)
    bpy.context.view_layer.objects.active = o


def unwrap(o, region):
    activate(o)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.02)
    bpy.ops.object.mode_set(mode="OBJECT")
    x0, y0, w, h = region
    m = 0.004
    for loop in o.data.uv_layers.active.data:
        u, v = loop.uv
        loop.uv = (x0 + m + u * (w - 2 * m), y0 + m + v * (h - 2 * m))


def image(name, colour_space):
    img = bpy.data.images.get(name)
    if img:
        bpy.data.images.remove(img)
    img = bpy.data.images.new(name, SIZE, SIZE, alpha=False, float_buffer=False)
    img.colorspace_settings.name = colour_space
    return img


def material(o, targets):
    name = "Mat_" + o.name
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs[0], out.inputs["Surface"])
    col = nt.nodes.new("ShaderNodeVertexColor")
    col.layer_name = "Paint"
    # a little grain over the painted colour
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 60
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.blend_type = "MULTIPLY"
    mix.inputs[0].default_value = 0.18
    nt.links.new(col.outputs["Color"], mix.inputs[6])
    nt.links.new(noise.outputs["Color"], mix.inputs[7])
    nt.links.new(mix.outputs[2], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = ROUGH[o.name]
    e = EMIT.get(o.name, 0.0)
    emit_in = bsdf.inputs.get("Emission Color") or bsdf.inputs.get("Emission")
    emit_in.default_value = (e, e, e, 1)
    bsdf.inputs["Emission Strength"].default_value = 1.0
    if o.name in BUMP:
        kind, strength, scale = BUMP[o.name]
        bump = nt.nodes.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = strength
        if kind == "wave":
            tex = nt.nodes.new("ShaderNodeTexWave")
            tex.wave_type = "BANDS"
            tex.bands_direction = "X"
            tex.inputs["Scale"].default_value = scale
            tex.inputs["Distortion"].default_value = 4
            coord = nt.nodes.new("ShaderNodeTexCoord")
            nt.links.new(coord.outputs["Object"], tex.inputs["Vector"])
            nt.links.new(tex.outputs["Fac"], bump.inputs["Height"])
        else:
            tex = nt.nodes.new("ShaderNodeTexNoise")
            tex.inputs["Scale"].default_value = scale
            tex.inputs["Detail"].default_value = 6
            nt.links.new(tex.outputs["Fac"], bump.inputs["Height"])
        nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    tnode = nt.nodes.new("ShaderNodeTexImage")
    tnode.name = "BakeTarget"
    nt.nodes.active = tnode
    o.data.materials.clear()
    o.data.materials.append(mat)
    return mat


def bake(parts, img, kind, **kw):
    for o in parts:
        n = o.data.materials[0].node_tree.nodes["BakeTarget"]
        n.image = img
        o.data.materials[0].node_tree.nodes.active = n
    for x in bpy.context.scene.objects:
        x.select_set(x in parts)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.bake(type=kind, margin=6, use_clear=True, **kw)
    img.filepath_raw = f"{TEX}/{img.name}.png"
    img.file_format = "PNG"
    img.save()


def main():
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 4
    sc.render.bake.margin = 6
    parts = [bpy.data.objects[n] for n in REGION]
    for o in parts:
        o.hide_set(False)
        if not o.data.uv_layers:
            o.data.uv_layers.new(name="UV")
        unwrap(o, REGION[o.name])
        material(o, None)
    col = image("SakasamaColor", "sRGB")
    bake(parts, col, "DIFFUSE", pass_filter={"COLOR"})
    rough = image("SakasamaRoughness", "Non-Color")
    bake(parts, rough, "ROUGHNESS")
    nrm = image("SakasamaNormal", "Non-Color")
    bake(parts, nrm, "NORMAL", normal_space="TANGENT")
    emi = image("SakasamaEmissive", "Non-Color")
    bake(parts, emi, "EMIT")
    # the game material: the baked maps
    for o in parts:
        nt = o.data.materials[0].node_tree
        bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        for n in list(nt.nodes):
            if n.type in ("VERTEX_COLOR", "TEX_NOISE", "MIX", "BUMP", "TEX_WAVE", "TEX_COORD"):
                nt.nodes.remove(n)
        c = nt.nodes["BakeTarget"]
        c.image = col
        nt.links.new(c.outputs["Color"], bsdf.inputs["Base Color"])
        r = nt.nodes.new("ShaderNodeTexImage"); r.image = rough
        nt.links.new(r.outputs["Color"], bsdf.inputs["Roughness"])
        nm = nt.nodes.new("ShaderNodeTexImage"); nm.image = nrm
        nmap = nt.nodes.new("ShaderNodeNormalMap")
        nt.links.new(nm.outputs["Color"], nmap.inputs["Color"])
        nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
        emit_in = bsdf.inputs.get("Emission Color") or bsdf.inputs.get("Emission")
        emit_in.default_value = (0, 0, 0, 1)
    return {"ok": True}


RESULT = main()
