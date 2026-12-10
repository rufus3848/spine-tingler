"""Stage 3: UVs, materials and baked PBR textures (one shared atlas for the whole creature).
Bakes: normal (high sculpt -> game mesh, teeth/claws/eyes from themselves), base colour (procedural
skin, wet mouth, stained teeth) multiplied by ambient occlusion, roughness, and an emissive mask (eyes).
Writes textures/*.png and stage3.blend."""
import sys, math, json, os
sys.path.insert(0, "/home/claude/brute")
from common import *
import numpy as np

RES = 2048
TEX = OUT + "/textures"
os.makedirs(TEX, exist_ok=True)

bpy.ops.wm.open_mainfile(filepath=OUT + "/stage2.blend")
sk = json.load(open(OUT + "/skeleton.json"))
HC, MC = Vector(sk["head"]), Vector(sk["mouth"])
sc = bpy.context.scene
sc.render.engine = "CYCLES"
sc.cycles.device = "CPU"
body, high = bpy.data.objects["Brute"], bpy.data.objects["BruteHigh"]
acc = [bpy.data.objects[n] for n in ("Teeth", "Claws", "Eyes")]

# ---- mouth mask (wet dark-red interior) as a vertex attribute on the body ---------------------
mouth_rot = rot_euler((14, 0, 0)).to_matrix().inverted()
throat_rot = rot_euler((10, 0, 0)).to_matrix().inverted()
TC = HC + Vector((0, 0.2, -1.5))
attr = body.data.color_attributes.new("MouthMask", "FLOAT_COLOR", "POINT")
for v in body.data.vertices:
    q1 = mouth_rot @ (v.co - MC)
    d1 = Vector((q1.x / 1.15, q1.y / 1.25, q1.z / 0.8)).length
    q2 = throat_rot @ (v.co - TC)
    d2 = Vector((q2.x / 0.75, q2.y / 1.0, q2.z / 0.55)).length
    d = min(d1, d2)
    m = max(0.0, min(1.0, (1.45 - d) / 0.35))
    attr.data[v.index].color = (m, m, m, 1)


# ---- procedural materials -------------------------------------------------------------------
def material(name, build):
    mat = bpy.data.materials.new(name)
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs[0], out.inputs[0])
    build(nt, bsdf)
    return mat


def N(nt, kind, **kw):
    n = nt.nodes.new(kind)
    for k, v in kw.items():
        if k.startswith("in_"):
            n.inputs[k[3:].replace("_", " ")].default_value = v
        else:
            setattr(n, k, v)
    return n


def skin(nt, bsdf):
    tc = N(nt, "ShaderNodeTexCoord")
    mott = N(nt, "ShaderNodeTexNoise", in_Scale=2.5, in_Detail=6.0, in_Roughness=0.6)
    vein = N(nt, "ShaderNodeTexVoronoi", feature="DISTANCE_TO_EDGE", in_Scale=5.0)
    nt.links.new(tc.outputs["Object"], mott.inputs["Vector"])
    nt.links.new(tc.outputs["Object"], vein.inputs["Vector"])
    ramp = N(nt, "ShaderNodeValToRGB")                       # near-black, never pure black: it must still read under a flashlight
    ramp.color_ramp.elements[0].color = (0.0025, 0.0022, 0.0025, 1)
    ramp.color_ramp.elements[1].color = (0.014, 0.012, 0.012, 1)
    nt.links.new(mott.outputs["Fac"], ramp.inputs["Fac"])
    vramp = N(nt, "ShaderNodeMapRange", in_From_Min=0.0, in_From_Max=0.06, in_To_Min=0.55, in_To_Max=1.0)
    nt.links.new(vein.outputs["Distance"], vramp.inputs["Value"])  # dark crease network
    darken = N(nt, "ShaderNodeMix", data_type="RGBA", blend_type="MULTIPLY", in_Factor=1.0)
    nt.links.new(ramp.outputs["Color"], darken.inputs[6])
    nt.links.new(vramp.outputs["Result"], darken.inputs[7])
    mask = N(nt, "ShaderNodeAttribute", attribute_name="MouthMask")
    mouthcol = N(nt, "ShaderNodeMix", data_type="RGBA")
    mouthcol.inputs[7].default_value = (0.045, 0.006, 0.008, 1)   # raw, dark-red gums and throat
    nt.links.new(mask.outputs["Fac"], mouthcol.inputs["Factor"])
    nt.links.new(darken.outputs[2], mouthcol.inputs[6])
    nt.links.new(mouthcol.outputs[2], bsdf.inputs["Base Color"])
    rough = N(nt, "ShaderNodeMapRange", in_To_Min=0.62, in_To_Max=0.86)
    nt.links.new(mott.outputs["Fac"], rough.inputs["Value"])
    wet = N(nt, "ShaderNodeMix", data_type="FLOAT", in_B=0.22)
    nt.links.new(mask.outputs["Fac"], wet.inputs["Factor"])
    nt.links.new(rough.outputs["Result"], wet.inputs["A"])
    nt.links.new(wet.outputs["Result"], bsdf.inputs["Roughness"])


def teeth(nt, bsdf):
    tc = N(nt, "ShaderNodeTexCoord")
    stain = N(nt, "ShaderNodeTexNoise", in_Scale=14.0, in_Detail=4.0)
    nt.links.new(tc.outputs["Object"], stain.inputs["Vector"])
    ramp = N(nt, "ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (0.16, 0.12, 0.08, 1)  # rotten, brown-yellow
    ramp.color_ramp.elements[1].color = (0.52, 0.47, 0.37, 1)  # dirty ivory
    ramp.color_ramp.elements[0].position = 0.35
    nt.links.new(stain.outputs["Fac"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.42


def claws(nt, bsdf):
    bsdf.inputs["Base Color"].default_value = (0.03, 0.028, 0.025, 1)
    bsdf.inputs["Roughness"].default_value = 0.35


def eyes(nt, bsdf):
    bsdf.inputs["Base Color"].default_value = (0.85, 0.87, 0.9, 1)
    bsdf.inputs["Roughness"].default_value = 0.2
    bsdf.inputs["Emission Color"].default_value = (1, 1, 1, 1)
    bsdf.inputs["Emission Strength"].default_value = 1.0


mats = {"Brute": material("Skin", skin), "Teeth": material("Teeth", teeth),
        "Claws": material("Claws", claws), "Eyes": material("Eyes", eyes)}
for o in [body] + acc:
    o.data.materials.clear()
    o.data.materials.append(mats[o.name])

# ---- one UV atlas for everything ------------------------------------------------------------
low = [body] + acc
activate(body, acc)
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.uv.smart_project(angle_limit=math.radians(62), island_margin=0.0, area_weight=0.0, scale_to_bounds=False)
bpy.ops.uv.pack_islands(rotate=True, margin=0.004)
bpy.ops.object.mode_set(mode="OBJECT")

# ---- bake -----------------------------------------------------------------------------------
imgs = {}
for name, colour in (("Normal", False), ("Color", True), ("AO", False), ("Roughness", False), ("Emissive", False)):
    im = bpy.data.images.new("Brute" + name, RES, RES, alpha=False, float_buffer=False)
    im.colorspace_settings.name = "sRGB" if colour else "Non-Color"
    imgs[name] = im
    if name == "Normal":
        im.generated_color = (0.5, 0.5, 1, 1)


def target(name):
    for m in mats.values():
        nt = m.node_tree
        n = nt.nodes.get("BakeTarget") or nt.nodes.new("ShaderNodeTexImage")
        n.name = "BakeTarget"
        n.image = imgs[name]
        nt.nodes.active = n


bk = sc.render.bake
bk.margin = 6
sc.cycles.samples = 1

# normal: body from the high sculpt, then the accessories from themselves (keep the body's pixels)
target("Normal")
activate(body, [high])
bk.use_selected_to_active = True
bk.cage_extrusion = 0.06
bk.max_ray_distance = 0.2
bpy.ops.object.bake(type="NORMAL", use_clear=True)
bk.use_selected_to_active = False
activate(acc[0], acc[1:])
bpy.ops.object.bake(type="NORMAL", use_clear=False)
bpy.data.objects.remove(high)

activate(body, acc)
target("Color")
bk.use_pass_direct = bk.use_pass_indirect = False
bk.use_pass_color = True
bpy.ops.object.bake(type="DIFFUSE", use_clear=True)
target("Roughness")
bpy.ops.object.bake(type="ROUGHNESS", use_clear=True)
target("Emissive")
bpy.ops.object.bake(type="EMIT", use_clear=True)
target("AO")
sc.cycles.samples = 48
sc.world = sc.world or bpy.data.worlds.new("W")
bpy.ops.object.bake(type="AO", use_clear=True)


# ---- combine: colour x AO (Roblox has no AO for SurfaceAppearance), save PNGs -----------------
def px(im):
    return np.array(im.pixels[:], dtype=np.float32).reshape(RES, RES, 4)


col, ao = px(imgs["Color"]), px(imgs["AO"])
# image pixels are linear floats; multiply in linear space
col[..., :3] *= (0.3 + 0.7 * ao[..., :1])
imgs["Color"].pixels.foreach_set(col.ravel())
for name in ("Color", "Normal", "Roughness", "Emissive"):
    im = imgs[name]
    im.filepath_raw = f"{TEX}/Brute{name}.png"
    im.file_format = "PNG"
    im.save()

# ---- final material: the baked maps, one material for every part ------------------------------
final = bpy.data.materials.new("BruteSurface")
nt = final.node_tree
bsdf = nt.nodes["Principled BSDF"]
def tex_node(name, into, normal=False):
    n = nt.nodes.new("ShaderNodeTexImage")
    n.image = bpy.data.images.load(f"{TEX}/Brute{name}.png")
    if name != "Color":
        n.image.colorspace_settings.name = "Non-Color"
    if normal:
        nm = nt.nodes.new("ShaderNodeNormalMap")
        nt.links.new(n.outputs["Color"], nm.inputs["Color"])
        nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    else:
        nt.links.new(n.outputs["Color"], bsdf.inputs[into])
tex_node("Color", "Base Color")
tex_node("Roughness", "Roughness")
tex_node("Normal", None, normal=True)
tex_node("Emissive", "Emission Color")
bsdf.inputs["Emission Strength"].default_value = 4.0
bsdf.inputs["Metallic"].default_value = 0.0

activate(body, acc)
bpy.ops.object.join()
body.data.materials.clear()
body.data.materials.append(final)
for m in list(mats.values()):
    bpy.data.materials.remove(m)
body.data.color_attributes.remove(body.data.color_attributes["MouthMask"])
for im in list(bpy.data.images):
    if im.users == 0:
        bpy.data.images.remove(im)
print("joined tris", tri_count(body))
bpy.ops.wm.save_as_mainfile(filepath=OUT + "/stage3.blend")
