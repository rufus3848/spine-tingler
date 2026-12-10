"""Shared helpers for the Brute redesign build scripts (Blender 5.3, run as the bpy module).
Units: 1 Blender unit = 1 Roblox stud. The creature faces -Y in Blender (Roblox -Z after FBX export),
its own left side is +X."""
import bpy, bmesh, math
from mathutils import Vector, Matrix

OUT = "/home/claude/brute"


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def link(obj):
    bpy.context.scene.collection.objects.link(obj)
    return obj


def mesh_obj(name, bm):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    return link(bpy.data.objects.new(name, me))


def ellipsoid(name, center, size, rot=(0, 0, 0), segs=32, rings=16):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=rings, radius=0.5)
    m = Matrix.Translation(center) @ Matrix.LocRotScale(None, rot_euler(rot), None) @ Matrix.Diagonal((*size, 1))
    bm.transform(m)
    return mesh_obj(name, bm)


def rot_euler(r):
    from mathutils import Euler
    return Euler([math.radians(a) for a in r], 'XYZ')


def activate(obj, others=()):
    bpy.ops.object.select_all(action='DESELECT')
    for o in others:
        o.select_set(True)
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def apply_mods(obj):
    activate(obj)
    for m in list(obj.modifiers):
        bpy.ops.object.modifier_apply(modifier=m.name)


def tri_count(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)
