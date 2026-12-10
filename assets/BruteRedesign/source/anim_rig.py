"""Animation rig + pose helpers for the redesigned Brute (Blender 5.3 as the bpy module).

Conventions (Blender space: the creature faces -Y, its left is +X, up is +Z):
  rx(a): rotation about +X. An upright bone (spine, head) tips FORWARD; a hanging bone (arm, leg)
         swings BACKWARD; the jaw OPENS.
  rz(a): rotation about +Z. Turns toward the creature's LEFT.
  ry(a): rotation about +Y. Leans the top toward the creature's LEFT.
FK rotations are given in these rest-world axes, relative to the parent bone (so they stack down
the chain). Legs (and hands, when a clip asks) are placed with IK targets, so feet stay planted.
"""
import math
import bpy
from mathutils import Vector, Matrix, Quaternion, Euler

BLEND = "/home/claude/brute/BruteRedesign.blend"
SIDES = (("Left", 1), ("Right", -1))
FINGERS = ("Index", "Middle", "Thumb")
FPS = 30


def rx(a):
    return Quaternion((1, 0, 0), math.radians(a))


def ry(a):
    return Quaternion((0, 1, 0), math.radians(a))


def rz(a):
    return Quaternion((0, 0, 1), math.radians(a))


def R(pitch=0.0, yaw=0.0, roll=0.0):
    """yaw (turn left +), then pitch (about +X), then roll (lean left +)"""
    return rz(yaw) @ rx(pitch) @ ry(roll)


def smooth(e0, e1, x):
    if e1 == e0:
        return 1.0 if x >= e1 else 0.0
    k = min(1.0, max(0.0, (x - e0) / (e1 - e0)))
    return k * k * (3 - 2 * k)


def keys(points, t, loop=None):
    """eased interpolation through [(time, value), ...]; values may be numbers or tuples"""
    if loop:
        t = t % loop
    if t <= points[0][0]:
        return points[0][1]
    for (t0, v0), (t1, v1) in zip(points, points[1:]):
        if t <= t1:
            k = smooth(t0, t1, t)
            if isinstance(v0, tuple):
                return tuple(a + (b - a) * k for a, b in zip(v0, v1))
            return v0 + (v1 - v0) * k
    return points[-1][1]


def noise(t, seed, freq=1.0):
    """smooth pseudo-random -1..1"""
    from mathutils import noise as N
    return N.noise(Vector((t * freq, seed * 7.31, seed * 1.7)))


class Rig:
    def __init__(self):
        bpy.ops.wm.open_mainfile(filepath=BLEND)
        self.scene = bpy.context.scene
        self.scene.render.fps = FPS
        self.arm = bpy.data.objects["BruteRig"]
        self.rest = {b.name: b.matrix_local.copy() for b in self.arm.data.bones}
        self.restq = {n: m.to_quaternion() for n, m in self.rest.items()}
        self.head = {n: m.to_translation() for n, m in self.rest.items()}
        self.tail = {b.name: b.tail_local.copy() for b in self.arm.data.bones}
        for pb in self.arm.pose.bones:
            pb.rotation_mode = "QUATERNION"
        self.targets = {}
        self.poles = {}
        self.cons = {}
        # leg + arm IK, each with a target empty that also gives the foot/hand its rotation
        for side, x in SIDES:
            for limb, upper, lower, end, pole_off in (
                ("Foot", "UpperLeg", "LowerLeg", "Foot", Vector((0, -6, 0))),
                ("Hand", "UpperArm", "LowerArm", "Hand", Vector((1.5 * x, 6, 0))),
            ):
                key = side + limb
                tgt = bpy.data.objects.new("T_" + key, None)
                tgt.empty_display_size = 0.4
                self.scene.collection.objects.link(tgt)
                tgt.rotation_mode = "QUATERNION"
                tgt.matrix_world = self.rest[side + end]
                pole = bpy.data.objects.new("P_" + key, None)
                self.scene.collection.objects.link(pole)
                pole.location = self.head[side + lower] + pole_off
                ik = self.arm.pose.bones[side + lower].constraints.new("IK")
                ik.target, ik.pole_target, ik.chain_count = tgt, pole, 2
                cr = self.arm.pose.bones[side + end].constraints.new("COPY_ROTATION")
                cr.target = tgt
                self.targets[key], self.poles[key] = tgt, pole
                self.cons[key] = (ik, cr)
                ik.pole_angle = self._calibrate_pole(ik, side + upper, side + lower)
        # finger curl axes: a positive curl swings every segment's tip toward the front
        self.curl_axis = {}
        for side, _ in SIDES:
            for f in FINGERS:
                for i in (1, 2, 3):
                    n = f"{side}Hand{f}{i}"
                    d = (self.tail[n] - self.head[n]).normalized()
                    self.curl_axis[n] = d.cross(Vector((0, -1, 0))).normalized()

    def _calibrate_pole(self, ik, upper, lower):
        """pick the pole angle that leaves the rest pose unchanged with IK switched on"""
        want = self.tail[upper]
        best, best_d = 0.0, 1e9
        for deg in range(-180, 181, 3):
            ik.pole_angle = math.radians(deg)
            bpy.context.view_layer.update()
            d = (self.arm.pose.bones[lower].matrix.to_translation() - want).length
            if d < best_d:
                best, best_d = deg, d
        for deg10 in range(int(best * 10) - 30, int(best * 10) + 31):
            ik.pole_angle = math.radians(deg10 / 10)
            bpy.context.view_layer.update()
            d = (self.arm.pose.bones[lower].matrix.to_translation() - want).length
            if d < best_d:
                best, best_d = deg10 / 10, d
        assert best_d < 0.05, f"IK pole calibration failed for {lower}: {best_d}"
        return math.radians(best)

    # ---- applying a pose ------------------------------------------------------------------
    def local_rot(self, bone, Rw):
        q = self.restq[bone]
        return q.inverted() @ Rw @ q

    def apply(self, pose, frame=None):
        """pose: dict with fk {bone: Quaternion world-axes}, loc {bone: Vector world}, feet/hands
        {key: (offset Vector, Quaternion world-axes, ik weight)}, curl {side+finger: degrees},
        jaw (degrees)."""
        fk = dict(pose.get("fk", {}))
        if "jaw" in pose:
            fk["Jaw"] = rx(pose["jaw"]) @ fk.get("Jaw", Quaternion())
        for name, deg in pose.get("curl", {}).items():
            for i, w in ((1, 0.8), (2, 1.0), (3, 1.25)):
                n = f"{name}{i}"
                fk[n] = Quaternion(self.curl_axis[n], math.radians(deg * w))
        for pb in self.arm.pose.bones:
            q = fk.get(pb.name)
            pb.rotation_quaternion = self.local_rot(pb.name, q) if q is not None else Quaternion()
            v = pose.get("loc", {}).get(pb.name)
            pb.location = (self.restq[pb.name].inverted() @ v) if v is not None else Vector()
            if frame is not None:
                pb.keyframe_insert("rotation_quaternion", frame=frame)
                pb.keyframe_insert("location", frame=frame)
        for key, tgt in self.targets.items():
            limb = "feet" if key.endswith("Foot") else "hands"
            side = key[:-4]
            off, rot, w = pose.get(limb, {}).get(key, (Vector(), Quaternion(), 1.0 if limb == "feet" else 0.0))
            restm = self.rest[side + ("Foot" if limb == "feet" else "Hand")]
            tgt.location = restm.to_translation() + off
            tgt.rotation_quaternion = rot @ restm.to_quaternion()
            ik, cr = self.cons[key]
            ik.influence = cr.influence = w
            if frame is not None:
                tgt.keyframe_insert("location", frame=frame)
                tgt.keyframe_insert("rotation_quaternion", frame=frame)
                for c, path in ((ik, "influence"), (cr, "influence")):
                    c.keyframe_insert(path, frame=frame)
        bpy.context.view_layer.update()

    def delta(self, bone):
        """bone's current world-space delta from rest (armature space): posed @ rest^-1"""
        return self.arm.pose.bones[bone].matrix @ self.rest[bone].inverted()
