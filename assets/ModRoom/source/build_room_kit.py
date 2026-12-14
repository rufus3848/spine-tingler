"""
MODIFICATION ROOM - headless Blender kit build (bpy 5.x)

    python3 build_room_kit.py <out_dir>

Models the static furniture and fittings of the lobby's modification room (lobby/ModRoomBuilder)
as one GLB per piece, so the room is made of real meshes instead of stacked Parts:

    Radio.glb           the portable radio (speaker, needle and LED are named so the client can move them)
    SurgicalChair.glb   the augmentation chair, its overhead arm and surgical lamp, and the instrument tray
    Workstation.glb     desk, monitor stands and bezels, keyboard, chair (the screens stay parts)
    Locker.glb          one equipment locker (the LED is named: the builder tints it per locker)
    MedCabinet.glb      the glass medical cabinet with its vials and green cross
    OxygenRack.glb      three oxygen tanks on a cradle with a hazard strap
    Workbench.glb       the bench, pegboard, tools, vice and canister
    StationFrame.glb    the augmentation station's rails, canopy, motor, rear unit, cables and console
    DoorFrame.glb       the vault door's jambs, header, sill, hazard banding and hinge knuckles

Conventions (they match ModRoomBuilder and ModRoomConfig, so the room reads the same):
  * Units are studs (1 Blender unit = 1 stud). Room space: x across, y up from the floor,
    z from the door into the room. Blender's own axes are set by the export mapping below, so
    the GLB imports into Roblox in room space: Blender (x, y, z) = room (-x, z, y) before export.
  * Each kit's ORIGIN is the point it is placed at: the builder puts Roblox's PivotTo of the
    model at ORIGIN * <the placement CFrame>. Geometry is written relative to that point.
  * Materials are encoded in the object names as "<Part>__<Token>" (Metal, DiamondPlate,
    SmoothPlastic, Rubber, Fabric, Leather, Wood, WoodPlanks, Concrete, Glass, Neon). Roblox drops
    Blender materials on import, so the builder reads the token and sets the Roblox Material.
    Static pieces of one token and colour are joined into one mesh, so each kit is a handful of
    MeshParts, not hundreds. Named parts (names the scripts use) stay separate.
  * Boxes get a small bevel, so edges catch the light. Cylinders are smooth-shaded.

Everything is built in room space; the final mapping to Blender axes is applied per object.
"""

import bpy
import bmesh
import json
import math
import os
import sys
from mathutils import Matrix, Vector

OUT = sys.argv[-1] if len(sys.argv) > 1 and not sys.argv[-1].endswith(".py") else "/tmp/room_kit"
os.makedirs(OUT, exist_ok=True)

# Blender (x, y, z) = room (-x, z, y); a proper rotation, so nothing is mirrored.
MAP = Matrix(((-1, 0, 0, 0), (0, 0, 1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))

# sRGB look colours (the builder's COL table, plus the few extra the kit needs)
COL = {
    "steel": (116, 122, 126),
    "steelDark": (62, 67, 71),
    "graphite": (32, 35, 38),
    "black": (14, 15, 17),
    "concreteDark": (58, 57, 55),
    "hazard": (198, 158, 42),
    "rust": (104, 66, 44),
    "rubber": (24, 25, 27),
    "cyan": (96, 214, 232),
    "warm": (255, 226, 188),
    "amber": (255, 170, 70),
    "red": (214, 58, 52),
    "green": (90, 220, 140),
    "tank": (74, 92, 80),
    "wood": (92, 58, 36),
    "glass": (150, 190, 200),
    "leather": (44, 52, 56),
    "radio": (58, 72, 66),
    "face": (196, 188,164),
    "brass": (226, 200, 140),
}

# material token -> (metallic, roughness, alpha)
TOKEN = {
    "Metal": (1.0, 0.42, 1.0),
    "DiamondPlate": (1.0, 0.5, 1.0),
    "SmoothPlastic": (0.0, 0.4, 1.0),
    "Rubber": (0.0, 0.85, 1.0),
    "Fabric": (0.0, 0.92, 1.0),
    "Leather": (0.0, 0.55, 1.0),
    "Wood": (0.0, 0.7, 1.0),
    "WoodPlanks": (0.0, 0.72, 1.0),
    "Concrete": (0.0, 0.95, 1.0),
    "Glass": (0.0, 0.05, 0.4),
    "Neon": (0.0, 0.4, 1.0),
}

_mats = {}


def _lin(c):
    out = []
    for v in c:
        x = v / 255
        out.append(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4)
    return out


def material(key):
    """key = 'Token:colour'"""
    if key in _mats:
        return _mats[key]
    tok, col = key.split(":")
    metal, rough, alpha = TOKEN[tok]
    m = bpy.data.materials.new(name=f"{tok}_{col}")
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    rgb = _lin(COL[col]) + [1.0]
    bsdf.inputs["Base Color"].default_value = rgb
    bsdf.inputs["Metallic"].default_value = metal
    bsdf.inputs["Roughness"].default_value = rough
    if tok == "Neon":
        bsdf.inputs["Emission Color"].default_value = rgb
        bsdf.inputs["Emission Strength"].default_value = 6.0
    if alpha < 1:
        bsdf.inputs["Alpha"].default_value = alpha
        try:
            m.surface_render_method = "BLENDED"
        except Exception:
            pass
    _mats[key] = m
    return m


def _finish(name, verts, faces, mat):
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)
    me.update()
    for p in me.polygons:
        p.use_smooth = True
    me.materials.append(mat)
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


class Kit:
    def __init__(self, name, org):
        self.name = name
        self.org = Vector(org)
        self.acc = {}  # (token, colour) -> (verts, faces), joined static meshes
        self.named = []  # objects the scripts look up by name
        self.bounds = None

    def _track(self, verts):
        # bounds in room space, relative to the kit origin
        for v in verts:
            r = Vector((-v.x, v.z, v.y))  # undo MAP
            if self.bounds is None:
                self.bounds = [r.copy(), r.copy()]
            for i in range(3):
                self.bounds[0][i] = min(self.bounds[0][i], r[i])
                self.bounds[1][i] = max(self.bounds[1][i], r[i])

    def emit(self, name, bm, key, named):
        tok, col = key.split(":")
        bm.verts.index_update()
        bm.faces.index_update()
        verts = [v.co.copy() for v in bm.verts]
        faces = [[v.index for v in f.verts] for f in bm.faces]
        bm.free()
        self._track(verts)
        if named:
            ob = _finish(f"{name}__{tok}", [tuple(v) for v in verts], faces, material(key))
            ob["colour"] = col
            self.named.append(ob)
        else:
            vs, fs = self.acc.setdefault((tok, col), ([], []))
            base = len(vs)
            vs.extend(tuple(v) for v in verts)
            fs.extend([[i + base for i in f] for f in faces])

    def finish(self):
        objs = list(self.named)
        for (tok, col), (vs, fs) in self.acc.items():
            ob = _finish(f"Static__{tok}", vs, fs, material(f"{tok}:{col}"))
            ob["colour"] = col
            objs.append(ob)
        return objs


def _matrix(K, c, rot=(0, 0, 0), pre=None):
    rx, ry, rz = (math.radians(a) for a in rot)
    R = Matrix.Rotation(rx, 4, "X") @ Matrix.Rotation(ry, 4, "Y") @ Matrix.Rotation(rz, 4, "Z")
    if pre is not None:
        R = R @ pre
    return MAP @ Matrix.Translation(Vector(c) - K.org) @ R


def box(K, name, size, c, mat, rot=(0, 0, 0), bevel=0.03, named=False):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    b = min(bevel, min(size) * 0.3)
    if b > 0.005:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=b, segments=2, affect="EDGES")
    bmesh.ops.transform(bm, matrix=_matrix(K, c, rot), verts=bm.verts)
    K.emit(name, bm, mat, named)


def cyl(K, name, radius, length, c, mat, rot=(0, 0, 0), pre=None, named=False, segs=20):
    """A cylinder centred on c. Default axis is Y (Roblox's Cylinder is X; the builder's
    rotations are reproduced here). pre orients the axis when given."""
    if pre is None:
        pre = Matrix.Rotation(math.radians(90), 4, "X")  # Z -> Y
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs,
                          radius1=radius, radius2=radius, depth=length)
    bmesh.ops.transform(bm, matrix=_matrix(K, c, rot, pre), verts=bm.verts)
    K.emit(name, bm, mat, named)


AX_X = Matrix.Rotation(math.radians(90), 4, "Y")  # Z -> X
AX_Y = Matrix.Rotation(math.radians(90), 4, "X")  # Z -> Y
AX_Z = Matrix.Identity(4)


def rod(K, name, a, b, d, mat, named=False):
    a = Vector(a)
    b = Vector(b)
    q = Vector((0, 0, 1)).rotation_difference((b - a).normalized()).to_matrix().to_4x4()
    cyl(K, name, d / 2, (b - a).length, tuple((a + b) / 2), mat, pre=q, named=named)


def vial_tint(y, k):
    # the builder alternates cyan and amber vials with the same rule
    return "cyan" if math.floor(y * 10 + k * 10) % 3 == 0 else "amber"


# ------------------------------------------------------------------ kits

def radio():
    K = Kit("Radio", (0, 0, 0))  # local frame: origin at the radio's base, face to -z
    box(K, "Body", (2.6, 1.45, 0.95), (0, 0.73, 0), "Metal:radio", bevel=0.05)
    for s in (-1, 1):
        box(K, "Cheek", (0.14, 1.55, 1.05), (s * 1.33, 0.73, 0), "Wood:wood", bevel=0.04)
        box(K, "Foot", (0.4, 0.08, 0.8), (s * 0.95, 0.02, 0), "Rubber:rubber", bevel=0.02)
    box(K, "Face", (2.45, 1.25, 0.06), (0, 0.73, -0.48), "SmoothPlastic:face", bevel=0.01)
    cyl(K, "Grille", 0.475, 0.06, (-0.55, 0.73, -0.52), "Metal:steelDark", pre=AX_Z)
    cyl(K, "Speaker", 0.35, 0.05, (-0.55, 0.73, -0.55), "Fabric:black", pre=AX_Z, named=True)
    box(K, "Dial", (0.95, 0.34, 0.04), (0.55, 0.98, -0.52), "Glass:brass", bevel=0.01)
    for i in range(7):
        box(K, "Tick", (0.02, 0.12, 0.02), (0.17 + i * 0.125, 1.04, -0.545), "SmoothPlastic:black", bevel=0)
    box(K, "Needle", (0.025, 0.28, 0.02), (0.2, 0.98, -0.555), "Neon:red", bevel=0, named=True)
    for x in (0.3, 0.8):
        cyl(K, "Knob", 0.15, 0.16, (x, 0.45, -0.58), "Rubber:black", pre=AX_Z)
        cyl(K, "KnobCap", 0.11, 0.03, (x, 0.45, -0.67), "Metal:steel", pre=AX_Z)
    box(K, "Led", (0.08, 0.08, 0.04), (1.05, 0.98, -0.53), "Neon:green", bevel=0, named=True)
    for s in (-1, 1):
        box(K, "HandlePost", (0.1, 0.35, 0.1), (s * 0.8, 1.6, 0), "Metal:steel", bevel=0.01)
    box(K, "Handle", (1.7, 0.1, 0.12), (0, 1.78, 0), "Rubber:black", bevel=0.04)
    cyl(K, "Antenna", 0.025, 2.2, (1.0, 2.2, 0.25), "Metal:steel", rot=(0, 0, 62), pre=AX_X)
    return K


def surgical_chair():
    sx, sz = -6, 16
    K = Kit("SurgicalChair", (sx, 0, sz))
    leather = "Leather:leather"
    box(K, "Pedestal", (1.4, 2.0, 1.4), (sx, 1.0, sz), "Metal:steel", bevel=0.08)
    cyl(K, "Base", 1.6, 0.3, (sx, 0.15, sz), "DiamondPlate:steelDark")
    box(K, "Seat", (2.2, 0.45, 2.6), (sx, 2.3, sz + 0.3), leather, bevel=0.1)
    box(K, "Backrest", (2.2, 0.45, 3.4), (sx, 3.2, sz - 2.1), leather, rot=(35, 0, 0), bevel=0.1)
    box(K, "Headrest", (1.3, 0.4, 1.0), (sx, 4.3, sz - 3.75), leather, rot=(35, 0, 0), bevel=0.1)
    box(K, "Legrest", (2.0, 0.4, 2.2), (sx, 1.85, sz + 2.5), leather, rot=(25, 0, 0), bevel=0.1)
    for s in (-1, 1):
        box(K, "Armrest", (0.4, 0.25, 2.2), (sx + s * 1.3, 2.9, sz - 0.3), "Metal:steelDark", bevel=0.04)
        box(K, "Strap", (0.45, 0.3, 0.25), (sx + s * 1.3, 3.0, sz + 0.4), "Leather:rubber", bevel=0.04)
    top = Vector((sx + 1.5, 12.9, sz - 1))
    mid = Vector((sx + 2.6, 9.8, sz + 0.6))
    lamp = Vector((sx + 0.8, 7.6, sz + 0.2))
    box(K, "ArmMount", (1.4, 0.6, 1.4), tuple(top), "Metal:steelDark", bevel=0.06)
    rod(K, "ArmUpper", top, mid, 0.35, "Metal:steel")
    rod(K, "ArmLower", mid, lamp, 0.3, "Metal:steel")
    cyl(K, "SurgicalLamp", 1.0, 0.5, tuple(lamp), "Metal:steel", named=True)
    cyl(K, "SurgicalLens", 0.8, 0.06, tuple(lamp - Vector((0, 0.28, 0))), "Neon:warm", named=True)
    box(K, "TrayPost", (0.15, 3.3, 0.15), (sx - 2.4, 1.65, sz + 1.2), "Metal:steel", bevel=0.02)
    box(K, "Tray", (1.6, 0.1, 1.0), (sx - 2.4, 3.3, sz + 1.2), "Metal:steel", bevel=0.03)
    for i in range(4):
        box(K, "Instrument", (0.06, 0.06, 0.7), (sx - 3.0 + i * 0.3, 3.38, sz + 1.2), "Metal:steel", bevel=0.01)
    return K


def workstation():
    x, z = -18, 9  # the first desk; the builder places the second at z = 17 (same geometry)
    K = Kit("Workstation", (x, 0, z))
    box(K, "Desk", (2.6, 0.25, 5), (x, 3, z), "Metal:steelDark", bevel=0.04)
    box(K, "DeskModesty", (0.15, 2.6, 4.8), (x - 1.2, 1.6, z), "Metal:graphite", bevel=0.02)
    box(K, "CableTray", (0.4, 0.1, 4.4), (x - 0.9, 2.55, z), "Metal:steelDark", bevel=0.02)
    for dz in (-2.2, 2.2):
        box(K, "DeskLeg", (2.4, 2.9, 0.2), (x, 1.45, z + dz), "Metal:graphite", bevel=0.03)
    for j, dz in enumerate((-1.15, 1.15), start=1):
        yaw = -98 if j == 1 else -82  # the screens face into the room (+x)
        cyl(K, "MonitorStand", 0.08, 0.7, (x - 0.4, 3.45, z + dz), "Metal:black")
        box(K, "MonitorBezel", (2.1, 1.35, 0.12), (x - 0.35, 4.4, z + dz), "SmoothPlastic:black",
            rot=(0, yaw, 0), bevel=0.03)
        box(K, "MonitorBack", (2.0, 1.25, 0.22), (x - 0.35, 4.4, z + dz), "SmoothPlastic:graphite",
            rot=(0, yaw, 0), bevel=0.03)
    box(K, "Keyboard", (0.55, 0.06, 1.5), (x + 0.5, 3.16, z), "SmoothPlastic:black", rot=(0, 0, -4), bevel=0.015)
    cx = x + 2.1
    box(K, "ChairSeat", (1.4, 0.25, 1.4), (cx, 1.75, z), "Fabric:rubber", bevel=0.09)
    box(K, "ChairBack", (0.2, 1.5, 1.3), (cx + 0.65, 2.75, z), "Fabric:rubber", rot=(0, 0, -8), bevel=0.06)
    cyl(K, "ChairPost", 0.09, 1.2, (cx, 1.05, z), "Metal:steel")
    for a in range(0, 289, 72):
        r = math.radians(a)
        box(K, "ChairFoot", (0.9, 0.1, 0.12), (cx + math.cos(r) * 0.4, 0.4, z + math.sin(r) * 0.4),
            "Metal:black", rot=(0, -a, 0), bevel=0.02)
    return K


def locker():
    x, z = -19, 24  # placed at z = 24, 26.6 and 29.2 by the builder
    K = Kit("Locker", (x, 0, z))
    box(K, "Body", (1.8, 8.2, 2.4), (x, 4.1, z), "Metal:steelDark", bevel=0.04)
    box(K, "Door", (0.08, 7.6, 2.1), (x + 0.93, 4.1, z), "Metal:steel", bevel=0.015)
    for y in (6.4, 6.65, 6.9, 7.15, 7.4):
        box(K, "Vent", (0.05, 0.08, 1.4), (x + 0.98, y, z), "SmoothPlastic:black", bevel=0)
    box(K, "LockerHandle", (0.12, 0.9, 0.12), (x + 1.0, 4, z + 0.75), "SmoothPlastic:black", bevel=0.03)
    for y in (2.0, 6.2):
        cyl(K, "Hinge", 0.06, 0.8, (x + 0.97, y, z - 1.0), "Metal:steel")
    box(K, "LockerLabel", (0.04, 0.35, 1.1), (x + 0.99, 7.9, z), "SmoothPlastic:hazard", bevel=0.01)
    box(K, "LockerLed", (0.05, 0.1, 0.1), (x + 0.98, 5.1, z + 0.75), "Neon:green", bevel=0, named=True)
    return K


def med_cabinet():
    hw, mz = 20, 21
    K = Kit("MedCabinet", (hw - 0.8, 0, mz))
    box(K, "Body", (1.6, 6.6, 5), (hw - 0.8, 3.3, mz), "Metal:steelDark", bevel=0.05)
    box(K, "Glass", (0.06, 3.8, 4.6), (hw - 1.62, 4.4, mz), "Glass:glass", bevel=0.01)
    for y in (3.2, 4.4, 5.6):
        box(K, "Shelf", (1.3, 0.06, 4.6), (hw - 0.9, y, mz), "Metal:steel", bevel=0.01)
        k = -1.8
        while k <= 1.81:
            tint = vial_tint(y, k)
            cyl(K, "Vial", 0.09, 0.4, (hw - 1.1, y + 0.23, mz + k), f"Glass:{tint}", segs=12)
            k += 0.6
    box(K, "CrossV", (0.04, 0.6, 0.2), (hw - 1.63, 6.3, mz), "Neon:green", bevel=0)
    box(K, "CrossH", (0.04, 0.2, 0.6), (hw - 1.63, 6.3, mz), "Neon:green", bevel=0)
    return K


def oxygen_rack():
    hw, z0 = 20, 27.6
    K = Kit("OxygenRack", (hw - 1, 0, z0))
    box(K, "Cradle", (1.6, 0.15, 3.6), (hw - 1, 0.08, z0), "Metal:steelDark", bevel=0.03)
    for z in (26.5, 27.6, 28.7):
        cyl(K, "Tank", 0.45, 4.2, (hw - 1, 2.1, z), "Metal:tank")
        cyl(K, "TankValve", 0.175, 0.35, (hw - 1, 4.35, z), "Metal:steel")
    box(K, "TankStrap", (0.2, 0.2, 3.6), (hw - 0.5, 3.2, z0), "SmoothPlastic:hazard", bevel=0.03)
    return K


def workbench():
    hw, bx = 20, 18.4
    K = Kit("Workbench", (bx, 0, 10))
    box(K, "Top", (2.6, 0.3, 9), (bx, 3, 10), "WoodPlanks:wood", bevel=0.03)
    for dz in (-4.2, 4.2):
        box(K, "Leg", (2.3, 2.85, 0.25), (bx, 1.43, 10 + dz), "Metal:steelDark", bevel=0.03)
    box(K, "Shelf", (2.3, 0.15, 8.5), (bx, 0.9, 10), "Metal:steelDark", bevel=0.02)
    box(K, "Pegboard", (0.15, 4, 9), (hw - 0.3, 5.2, 10), "Metal:concreteDark", bevel=0.02)
    for i, z in enumerate((7.2, 7.8, 12.6, 13.2, 13.8)):
        h = 1.1 - (i % 2) * 0.3
        box(K, "Tool", (0.08, h, 0.12), (hw - 0.42, 5.5, z), "Metal:steel" if i % 2 == 0 else "Metal:rust",
            bevel=0.01)
    box(K, "Vice", (0.8, 0.6, 0.7), (bx - 0.4, 3.45, 13.8), "Metal:steelDark", bevel=0.05)
    cyl(K, "Canister", 0.25, 0.9, (bx + 0.2, 3.6, 6.4), "Metal:tank")
    return K


def station_frame():
    px, pz = 0, 25.5
    K = Kit("StationFrame", (px, 0, pz))
    rz = pz + 5
    cyl(K, "Base", 4.3, 0.5, (px, 0.25, pz), "DiamondPlate:steelDark")
    for s in (-1, 1):
        box(K, "RailFoot", (1.2, 0.5, 1.2), (px + s * 3.1, 0.6, pz), "DiamondPlate:steelDark", bevel=0.04)
        box(K, "Rail", (0.55, 9.6, 0.55), (px + s * 3.1, 5.2, pz), "Metal:steel", bevel=0.03)
        for y in (1.5, 3.0, 4.5, 6.0, 7.5, 9.0):
            box(K, "Rung", (0.62, 0.08, 0.62), (px + s * 3.1, y, pz), "Metal:steelDark", bevel=0.01)
    box(K, "Canopy", (7.6, 0.8, 5.4), (px, 10.2, pz + 1.6), "Metal:graphite", bevel=0.06)
    box(K, "CanopyLip", (7.8, 0.25, 0.3), (px, 9.7, pz - 1.05), "Metal:steel", bevel=0.03)
    box(K, "Motor", (1.6, 1.1, 1.6), (px, 11.15, pz + 1.6), "Metal:steelDark", bevel=0.06)
    box(K, "Unit", (8.4, 9.6, 2.6), (px, 4.8, rz + 0.3), "Metal:graphite", bevel=0.06)
    box(K, "UnitTrim", (8.6, 0.3, 2.8), (px, 9.75, rz + 0.3), "Metal:steel", bevel=0.02)
    box(K, "UnitKick", (8.6, 0.8, 2.8), (px, 0.4, rz + 0.3), "DiamondPlate:steelDark", bevel=0.04)
    box(K, "Bezel", (5.4, 3.3, 0.25), (px, 6.1, rz - 1.05), "SmoothPlastic:black", bevel=0.02)
    for s in (-1, 1):
        box(K, "SideBezel", (1.7, 2.5, 0.25), (px + s * 3.35, 5.7, rz - 1.05), "SmoothPlastic:black",
            rot=(0, -s * 12, 0), bevel=0.02)
        for y in (1.6, 2.05, 2.5, 2.95, 3.4):
            box(K, "Vent", (2.4, 0.12, 0.1), (px + s * 2.6, y, rz - 1.04), "SmoothPlastic:black", bevel=0)
        a = (px + s * 3.9, 2.2, rz - 1)
        b = (px + s * 3.6, 0.35, rz - 2.6)
        c = (px + s * 3.2, 0.9, pz + 0.6)
        rod(K, "Cable", a, b, 0.22, "Rubber:rubber")
        rod(K, "Cable", b, c, 0.22, "Rubber:rubber")
    cx, cz = px - 4.6, pz - 1.2
    box(K, "ConsoleBody", (1.8, 3.2, 1.6), (cx, 1.6, cz), "Metal:graphite", bevel=0.05)
    box(K, "ConsoleTop", (2.0, 0.2, 1.9), (cx, 3.35, cz - 0.1), "Metal:steelDark", rot=(-25, 0, 0), bevel=0.03)
    for i, col in enumerate(("cyan", "green", "amber")):
        box(K, f"Key{i + 1}", (0.18, 0.08, 0.18), (cx - 0.5 + (i + 1) * 0.25, 3.47, cz + 0.55),
            f"Neon:{col}", rot=(-25, 0, 0), bevel=0, named=True)
    return K


def door_frame():
    dw, dh, wall = 3.5, 9, 1.4
    K = Kit("DoorFrame", (0, 0, 0))
    for s in (-1, 1):
        box(K, "Jamb", (1.0, dh + 1, wall + 0.8), (s * (dw + 0.5), (dh + 1) / 2, 0), "Metal:steelDark", bevel=0.04)
        for i in range(8):
            tok = "hazard" if i % 2 == 0 else "black"
            box(K, "Band", (0.9, 0.55, 0.08), (s * (dw + 0.5), 0.6 + i * 1.1, -wall / 2 - 0.44),
                f"SmoothPlastic:{tok}", bevel=0.01)
        for y in (2.0, 5.0, 8.0):
            cyl(K, "JambBolt", 0.12, 0.08, (s * (dw + 0.5), y, -1.14), "Metal:steel", pre=AX_Z)
    box(K, "Header", (dw * 2 + 2, 1, wall + 0.8), (0, dh + 0.5, 0), "Metal:steelDark", bevel=0.04)
    box(K, "Sill", (dw * 2, 0.12, wall + 0.8), (0, 0.06, 0), "DiamondPlate:steel", bevel=0.02)
    for y in (1.6, dh / 2, dh - 1.6):
        cyl(K, "Knuckle", 0.275, 1.3, (-dw, y, 0.55), "Metal:steel", named=True)
    return K


KITS = [radio, surgical_chair, workstation, locker, med_cabinet, oxygen_rack, workbench, station_frame, door_frame]


# ------------------------------------------------------------------ build

def clear_scene():
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob, do_unlink=True)
    for me in list(bpy.data.meshes):
        if me.users == 0:
            bpy.data.meshes.remove(me)


def export(K, objs):
    bpy.ops.object.select_all(action="DESELECT")
    for ob in objs:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, f"{K.name}.glb"), export_format="GLB",
                              use_selection=True, export_apply=True, export_yup=True)


report = {}
for build in KITS:
    clear_scene()
    K = build()
    objs = K.finish()
    tri_count = 0
    for o in objs:
        o.data.validate()
        tri_count += sum(max(0, len(p.vertices) - 2) for p in o.data.polygons)
    export(K, objs)
    lo, hi = K.bounds
    report[K.name] = {
        "meshes": sorted(o.name for o in objs),
        "triangles": tri_count,
        # Import 3D drops material colours: the builder paints each mesh from this (exported name -> RGB)
        "colours": {o.name: list(COL[o["colour"]]) for o in objs},
        "min": [round(v, 3) for v in lo],
        "max": [round(v, 3) for v in hi],
    }
    print(f"kit {K.name}: {len(objs)} meshes, {tri_count} tris")

with open(os.path.join(OUT, "report.json"), "w") as f:
    json.dump(report, f, indent=1)
print("done")
