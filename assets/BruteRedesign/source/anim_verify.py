"""Rebuild every joint's position the way Roblox will (HRP -> Root -> ... using only the exported
quaternions) and compare with the Blender pose. Proves the axis conversion before it reaches the game."""
import sys, math, re
sys.path.insert(0, "/home/claude/brute")
import bpy
from mathutils import Matrix, Vector, Quaternion
from anim_rig import Rig, SIDES
from anim_clips import CLIPS
import anim_export as E   # re-runs the export (cheap) and gives us its data + conversion

rig = E.rig
M = E.M
t_off = Vector((0, 0.225066, 0.300066)) - M @ rig.head["LowerTorso"]   # Root joint position (from Studio)
def rb(p): return M @ p + t_off
parent_joint = {}
for jn, bn in E.JOINTS:
    parent_joint[bn] = rig.arm.data.bones[bn].parent.name
worst = {}
for name, c in E.clips_out.items():
    fn, length, loop, mask, extra = CLIPS[name]
    for k, fr in enumerate(c["frames"]):
        t = min(length, k / c['fps'])
        rig.apply(fn(t))
        world = {"HumanoidRootNode": Matrix.Identity(4)}
        for i, (jn, bn) in enumerate(E.JOINTS):
            x, y, z = fr[3 * i: 3 * i + 3]
            q = Quaternion((math.sqrt(max(0, 1 - x * x - y * y - z * z)), x, y, z))
            T = q.to_matrix().to_4x4()
            if jn == "Root":
                T.translation = Vector(fr[45:48]) - Vector((0, extra.get("drop", 0), 0))
            p = rb(rig.head[bn])
            world[bn] = world[parent_joint[bn]] @ Matrix.Translation(p) @ T @ Matrix.Translation(-p)
        err = 0
        for bn in ("LeftFoot", "RightFoot", "LeftHand", "RightHand", "Head"):
            want = rb(rig.arm.pose.bones[bn].tail)                    # Blender, mapped to Roblox
            got = world[bn] @ rb(rig.tail[bn])
            err = max(err, (want - got).length)
        worst[name] = max(worst.get(name, 0), err)
for n, e in worst.items():
    print(f"VERIFY {n:12s} worst end-point error {e:.4f} studs")
