"""Shared tools for the Watcher and the Demon (headless: `pip install bpy scikit-image opencv-python-headless scipy`).
1 Blender unit = 1 stud, feet on the origin, facing -Y (Roblox -Z). Its own left is +X (Roblox -X).

sdf sculpting (smooth-unioned capsules, meshed with marching cubes) > decimate > weights by distance to bones >
a numpy skeleton that poses, solves IK and simulates cloth chains > Blender actions + clip data for the game."""
import bpy, math, json, os, base64
import numpy as np
from mathutils import Matrix, Vector
from skimage import measure

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.dirname(HERE)
FPS = 30
V = lambda *a: np.array(a, float)


# ------------------------------------------------------------------ sculpting
class Sculpt:
    def __init__(s, lo, hi, h):
        s.lo, s.h = np.array(lo, float), h
        s.n = np.ceil((np.array(hi) - s.lo) / h).astype(int) + 1
        s.d = np.full(s.n, 9.0, np.float32)

    def _box(s, lo, hi):
        a = np.clip(np.floor((lo - s.lo) / s.h).astype(int), 0, s.n)
        b = np.clip(np.ceil((hi - s.lo) / s.h).astype(int) + 1, 0, s.n)
        if np.any(b <= a):
            return None, None
        g = np.meshgrid(*[s.lo[i] + np.arange(a[i], b[i]) * s.h for i in range(3)], indexing="ij")
        return tuple(slice(a[i], b[i]) for i in range(3)), np.stack(g, -1).astype(np.float32)

    def _put(s, sl, d, k, cut):
        c = s.d[sl]
        if cut:
            t = np.clip(0.5 - 0.5 * (c + d) / k, 0, 1)
            s.d[sl] = c + (-d - c) * t + k * t * (1 - t)
        else:
            t = np.clip(0.5 + 0.5 * (c - d) / k, 0, 1)
            s.d[sl] = c + (d - c) * t - k * t * (1 - t)

    def cap(s, a, b, ra, rb=None, k=0.05, cut=False):
        """a capsule from a to b, radius ra to rb, blended in over k"""
        a, b, rb = np.array(a, float), np.array(b, float), ra if rb is None else rb
        m = max(ra, rb) + k + 3 * s.h
        sl, p = s._box(np.minimum(a, b) - m, np.maximum(a, b) + m)
        if sl is None:
            return
        ab = b - a
        t = np.clip(((p - a) @ ab) / max(ab @ ab, 1e-9), 0, 1)
        d = np.linalg.norm(p - (a + t[..., None] * ab), axis=-1) - (ra + (rb - ra) * t)
        s._put(sl, d, k, cut)

    def line(s, pts, rs, k=0.05, n=24, cut=False):
        """a smooth tube through points (Catmull-Rom), radii interpolated"""
        P = spline(pts, n)
        R = np.interp(np.linspace(0, 1, n), np.linspace(0, 1, len(rs)), rs)
        for i in range(n - 1):
            s.cap(P[i], P[i + 1], R[i], R[i + 1], k if i else max(k, 0.01), cut)

    def ell(s, c, r, k=0.05, rot=None, cut=False):
        c, r = np.array(c, float), np.array(r, float)
        m = r.max() + k + 3 * s.h
        sl, p = s._box(c - m, c + m)
        if sl is None:
            return
        q = p - c
        if rot is not None:
            q = q @ np.array(Matrix.Rotation(rot[0], 3, rot[1]), float)
        l = np.linalg.norm(q / r, axis=-1)
        d = l * (l - 1) / np.maximum(np.linalg.norm(q / (r * r), axis=-1), 1e-6)
        s._put(sl, d, k, cut)

    def rough(s, amp, scale, seed, where=None):
        """lumps the whole surface by smooth 3D noise: nothing alive (or dead) is a clean tube"""
        r = np.random.default_rng(seed); g = r.random(np.ceil(np.array(s.d.shape) * s.h / scale).astype(int) + 4, np.float32)
        near = np.argwhere(np.abs(s.d) < 0.12); c = (near * s.h / scale + 1.5).T
        from scipy.ndimage import map_coordinates
        w = 1.0 if where is None else where(near * s.h + s.lo).astype(np.float32)
        s.d[tuple(near.T)] += w * amp * 2 * (map_coordinates(g, c, order=3).astype(np.float32) - 0.5)

    def mesh(s):
        v, f, _, _ = measure.marching_cubes(s.d, 0.0)
        return v * s.h + s.lo, f[:, ::-1]


def spline(pts, n):
    P = np.array(pts, float)
    if len(P) == 2:
        return P[0] + np.linspace(0, 1, n)[:, None] * (P[1] - P[0])
    Q = np.vstack([2 * P[0] - P[1], P, 2 * P[-1] - P[-2]])
    out = []
    for u in np.linspace(0, len(P) - 1 - 1e-6, n):
        i = int(u); t = u - i
        a, b, c, d = Q[i:i + 4]
        out.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
    return np.array(out)


def obj(name, v, f, smooth=True):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(map(float, x)) for x in v], [], [tuple(map(int, x)) for x in f])
    me.validate()
    if smooth:
        me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o)
    return o


def solo(o):
    for x in bpy.context.scene.objects:
        x.select_set(False)
    o.select_set(True)
    bpy.context.view_layer.objects.active = o


def tris(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


def outward(o):
    """recalculate the normals outside and prove it (Roblox hides inside-out faces)"""
    solo(o)
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.normals_make_consistent(inside=False); bpy.ops.object.mode_set(mode="OBJECT")
    o.data.calc_loop_triangles()
    c = np.array([v.co for v in o.data.vertices])
    vol = sum(np.dot(c[t.vertices[0]], np.cross(c[t.vertices[1]], c[t.vertices[2]])) for t in o.data.loop_triangles) / 6
    assert vol > 0, (o.name, "inside out")


def decimate(o, target):
    solo(o)
    n = tris(o)
    if n > target:
        m = o.modifiers.new("d", "DECIMATE"); m.ratio = target / n
        bpy.ops.object.modifier_apply(modifier="d")


# ------------------------------------------------------------------ the skeleton
def rodr(w):
    """rotation vector(s) (...,3) -> matrix"""
    w = np.asarray(w, float); a = np.linalg.norm(w, axis=-1)[..., None, None]
    k = w / np.maximum(a[..., 0], 1e-12)
    z = np.zeros(k.shape[:-1])
    K = np.stack([np.stack([z, -k[..., 2], k[..., 1]], -1), np.stack([k[..., 2], z, -k[..., 0]], -1), np.stack([-k[..., 1], k[..., 0], z], -1)], -2)
    return np.eye(3) + np.sin(a) * K + (1 - np.cos(a)) * (K @ K)


def rvec(R):
    q = Matrix(R.tolist()).to_quaternion()
    if q.w < 0:
        q.negate()
    s = math.sqrt(max(0.0, 1 - q.w * q.w))
    a = 2 * math.atan2(s, q.w)
    return np.array([q.x, q.y, q.z]) * (a / s if s > 1e-7 else 2.0)


def E(pitch=0, yaw=0, roll=0):
    """degrees. pitch > 0 = forward/down (it faces -Y), yaw > 0 = turns to its own left, roll > 0 = leans to its own left"""
    p, y, r = np.radians([pitch, yaw, roll])
    return rodr([0, 0, y]) @ rodr([p, 0, 0]) @ rodr([0, r, 0])


def between(a, b):
    a, b = a / np.linalg.norm(a), b / np.linalg.norm(b)
    c = np.cross(a, b); s = np.linalg.norm(c)
    if s < 1e-9:
        return np.eye(3)
    return rodr(c / s * math.atan2(s, a @ b))


class Skeleton:
    """bones = { name: (parent, head, tail) } in order, parents first"""
    def __init__(s, bones):
        s.names = list(bones); s.i = {n: k for k, n in enumerate(s.names)}
        s.parent = [s.i[bones[n][0]] if bones[n][0] else -1 for n in s.names]
        s.head = np.array([bones[n][1] for n in s.names], float)
        s.tail = np.array([bones[n][2] for n in s.names], float)

    def pose(s):
        return Pose(s)


class Pose:
    """L[b] = the bone's rotation relative to its parent, in model axes, about its head; `root` moves the whole body"""
    def __init__(p, sk):
        p.sk, p.L, p.root = sk, np.repeat(np.eye(3)[None], len(sk.names), 0), np.zeros(3)

    def set(p, name, R):
        p.L[p.sk.i[name]] = R

    def turn(p, name, R):
        i = p.sk.i[name]; p.L[i] = p.L[i] @ R

    def world(p, upto=None):
        sk = p.sk; n = len(sk.names) if upto is None else upto + 1
        R = np.empty((n, 3, 3)); T = np.empty((n, 3))  # x -> R x + T
        for i in range(n):
            q = sk.parent[i]; h = sk.head[i]
            if q < 0:
                R[i] = p.L[i]; T[i] = h - p.L[i] @ h + p.root
            else:
                R[i] = R[q] @ p.L[i]; T[i] = R[q] @ (h - p.L[i] @ h) + T[q]
        return R, T

    def point(p, name, x):
        i = p.sk.i[name]; R, T = p.world(i)
        return R[i] @ x + T[i]

    def aim(p, name, d):
        """turn a bone so it points along model-space direction d (its parent's pose must be final)"""
        i = p.sk.i[name]; R, _ = p.world(i); q = p.sk.parent[i]
        Rp = R[q] if q >= 0 else np.eye(3)
        p.L[i] = between(p.sk.tail[i] - p.sk.head[i], Rp.T @ np.asarray(d, float))

    def ik(p, a, b, target, pole):
        """two-bone IK: the tail of b reaches target, the joint bends toward pole"""
        sk = p.sk; ia, ib = sk.i[a], sk.i[b]
        h = p.point(a, sk.head[ia]); la = np.linalg.norm(sk.head[ib] - sk.head[ia]); lb = np.linalg.norm(sk.tail[ib] - sk.head[ib])
        t = np.asarray(target, float) - h; d = min(max(np.linalg.norm(t), abs(la - lb) + 1e-3), (la + lb) * 0.999)
        u = t / np.linalg.norm(t); pole = np.asarray(pole, float); pole = pole - u * (pole @ u); pole /= np.linalg.norm(pole)
        c = (la * la + d * d - lb * lb) / (2 * la * d)
        mid = h + u * la * c + pole * la * math.sqrt(max(0, 1 - c * c))
        sav = sk.tail[ia].copy(); sk.tail[ia] = sk.head[ib]
        p.aim(a, mid - h); sk.tail[ia] = sav
        p.aim(b, h + u * d - mid)

    def flat(p, name, R=np.eye(3)):
        """give a bone this model-space rotation whatever its parents do (a foot flat on the floor)"""
        i = p.sk.i[name]; W, _ = p.world(i)
        p.L[i] = W[p.sk.parent[i]].T @ R


def simulate(sk, poses, chains, *, loop=False, gravity=26.0, drag=2.6, stiff=60.0, floor=0.03, keep=None, sub=4, warm=0, wind=None):
    """cloth: every chain (a list of bones, root first) hangs as a string of particles off its animated parent, pulled
    back toward its rest shape, with inertia, gravity, the floor, and a body cone it may not pass into (`keep`).
    Writes the bones' rotations into the poses."""
    n = len(poses); dt = 1 / FPS / sub
    order = ([i % n for i in range(-warm, n)] if loop else [0] * warm + list(range(n)))
    W = [p.world() for p in poses]
    for ch in chains:
        ids = [sk.i[b] for b in ch]; par = sk.parent[ids[0]]
        rest = np.vstack([sk.head[ids], sk.tail[ids[-1]][None]])
        ln = np.linalg.norm(np.diff(rest, axis=0), axis=1)
        x = None; ph = (hash(ch[0]) % 628) / 100.0 if False else sum(map(ord, ch[0])) * 0.37
        soft = np.linspace(1.0, 0.35, len(ids))
        for step, fr in enumerate(order):
            nx = order[min(step + 1, len(order) - 1)]
            goal0 = rest @ W[fr][0][par].T + W[fr][1][par]; goal1 = rest @ W[nx][0][par].T + W[nx][1][par]
            if x is None:
                x = goal0.copy(); v = np.zeros_like(x)
            for q in range(sub):
                a = (q + 1) / sub; g = goal0 + (goal1 - goal0) * a
                acc = np.zeros_like(x); acc[:, 2] -= gravity * 0.25
                acc[1:] += (g[1:] - x[1:]) * (stiff * soft)[:, None]
                if wind is not None:
                    acc[1:] += wind((step + a) / FPS, ph, x[1:])
                v = (v + acc * dt) * math.exp(-drag * dt); old = x.copy(); x = x + v * dt
                x[0] = g[0]
                for _ in range(3):
                    for j in range(len(ids)):
                        d = x[j + 1] - x[j]; x[j + 1] = x[j] + d * (ln[j] / max(np.linalg.norm(d), 1e-6))
                    if keep is not None:
                        x[1:] = keep(x[1:], poses[fr])
                    x[1:, 2] = np.maximum(x[1:, 2], np.minimum(floor, rest[1:, 2]))
                v = (x - old) / dt; v *= np.minimum(1, 60 / np.maximum(np.linalg.norm(v, axis=1), 1e-6))[:, None]
            if step >= len(order) - n:
                P = poses[fr]; Rp = W[fr][0][par]
                for j, b in enumerate(ids):
                    Rw = between(Rp @ (rest[j + 1] - rest[j]), x[j + 1] - x[j]) @ Rp
                    P.L[b] = Rp.T @ Rw; Rp = Rw
    if loop:  # the last frames ease into the first, so the loop has no pop
        k = min(8, n // 3)
        chain_ids = [sk.i[b] for ch in chains for b in ch]
        for j in range(k):
            w = (j + 1) / (k + 1)
            for b in chain_ids:
                a = poses[n - k + j].L[b]; poses[n - k + j].L[b] = a @ rodr(rvec(a.T @ poses[0].L[b]) * w ** 2)


# ------------------------------------------------------------------ rig, weights, export
def rig(name, sk, bones):
    arm = bpy.data.armatures.new(name); o = bpy.data.objects.new(name, arm); bpy.context.collection.objects.link(o)
    solo(o); bpy.ops.object.mode_set(mode="EDIT")
    for n in sk.names:
        b = arm.edit_bones.new(n); b.head, b.tail = Vector(bones[n][1]), Vector(bones[n][2])
        if bones[n][0]:
            b.parent = arm.edit_bones[bones[n][0]]
    bpy.ops.object.mode_set(mode="OBJECT")
    return o


def weigh(o, sk, pick, power=4.0):
    """pick(i, co) -> the bones allowed to hold vertex i, or a ready-made {bone: weight}"""
    co = np.array([v.co for v in o.data.vertices])
    groups = {n: o.vertex_groups.new(name=n) for n in sk.names}
    cache = {}
    for i, p in enumerate(co):
        a = pick(i, p)
        if not isinstance(a, dict):
            ids = np.array([sk.i[n] for n in a]); h, t = sk.head[ids], sk.tail[ids]; ab = t - h
            u = np.clip(np.einsum("ij,ij->i", p - h, ab) / np.einsum("ij,ij->i", ab, ab), 0, 1)
            d = np.linalg.norm(p - (h + u[:, None] * ab), axis=1) + 0.02
            w = (d.min() / d) ** power
            a = {sk.names[ids[j]]: w[j] for j in np.argsort(-w)[:4] if w[j] > 0.03}
        a = dict(sorted(a.items(), key=lambda x: -x[1])[:4]); s = sum(a.values())
        for n, w in a.items():
            groups[n].add([i], w / s, "REPLACE")


def actions(arm, sk, clips):
    """every clip as a Blender action on the rig, so the .blend holds the real animation"""
    rest = [np.array(arm.data.bones[n].matrix_local)[:3, :3] for n in sk.names]
    arm.animation_data_create()
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"
    for cname, c in clips.items():
        act = bpy.data.actions.new(cname); act.use_fake_user = True; arm.animation_data.action = act
        for f, p in enumerate(c["poses"]):
            for i, n in enumerate(sk.names):
                pb = arm.pose.bones[n]
                q = Matrix((rest[i].T @ p.L[i] @ rest[i]).tolist()).to_quaternion()
                if f and pb.rotation_quaternion.dot(q) < 0:
                    q.negate()
                pb.rotation_quaternion = q
                pb.keyframe_insert("rotation_quaternion", frame=f + 1)
                if sk.parent[i] < 0:
                    pb.location = Vector(rest[i].T @ p.root); pb.keyframe_insert("location", frame=f + 1)


def clip_data(sk, clips, path, title):
    """Roblox axes: Blender (x, y, z) -> (-x, z, y). Per frame: root x, y, z, then every bone's rotation vector, as int16."""
    M = np.array([[-1, 0, 0], [0, 0, 1], [0, 1, 0]], float)
    out = [f"-- Generated by assets/WatcherDemon/source ({title}): do not edit by hand.",
           "-- Blender clips, sampled. Each frame: the root's offset (studs x 2000), then one rotation vector (radians x 10000)",
           "-- per bone in BONES order, in model axes, relative to its parent. int16, base64. Played by ReplicatedStorage.CreatureRig.",
           "return {", f"\tFPS = {FPS},", "\tBONES = { " + ", ".join(f'"{n}"' for n in sk.names) + " },", "\tCLIPS = {"]
    for n, c in clips.items():
        rows = []
        for p in c["poses"]:
            rows.append(np.concatenate([np.clip(M @ p.root * 2000, -32767, 32767)] + [np.clip(M @ rvec(L) * 10000, -32767, 32767) for L in p.L]))
        b = np.round(np.array(rows)).astype("<i2").tobytes()
        out.append(f'\t\t{n} = {{ frames = {len(rows)}, loop = {"true" if c.get("loop") else "false"}, data = "{base64.b64encode(b).decode()}" }},')
    out += ["\t},", "}"]
    open(path, "w", newline="\n").write("\n".join(out) + "\n")
    print("clip data", path, os.path.getsize(path))


def fbx(arm, body, path):
    solo(body); arm.select_set(True)
    if arm.animation_data:
        arm.animation_data.action = None
    for pb in arm.pose.bones:
        pb.rotation_quaternion = (1, 0, 0, 0); pb.location = (0, 0, 0)
    bpy.ops.export_scene.fbx(filepath=path, use_selection=True, object_types={"ARMATURE", "MESH"}, apply_unit_scale=True,
                             axis_forward="-Z", axis_up="Y", add_leaf_bones=False, primary_bone_axis="Y", secondary_bone_axis="X",
                             use_armature_deform_only=False, bake_anim=False, mesh_smooth_type="FACE", use_tspace=True,
                             path_mode="COPY", embed_textures=True)
    print("fbx", path, os.path.getsize(path), "tris", tris(body))


# ------------------------------------------------------------------ pictures of it
def deform(body, sk, pose):
    """the posed vertices, worked out with numpy exactly as the game will"""
    R, T = pose.world(); co = np.array([v.co for v in body.data.vertices]); out = np.zeros_like(co)
    gi = {g.index: sk.i[g.name] for g in body.vertex_groups if g.name in sk.i}
    for i, v in enumerate(body.data.vertices):
        for g in v.groups:
            b = gi[g.group]; out[i] += g.weight * (R[b] @ co[i] + T[b])
    return out


def shot(o, path, eye, at, lens=50, res=(560, 760), samples=20, lights=((4, -6, 8, 900), (-5, -3, 5, 250), (0, 6, 7, 700)), world=0.02):
    sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.samples = samples; sc.cycles.use_denoising = False
    sc.cycles.max_bounces = 2; sc.render.resolution_x, sc.render.resolution_y = res; sc.render.image_settings.file_format = "JPEG"
    sc.view_settings.view_transform = "Standard"
    if not sc.world:
        sc.world = bpy.data.worlds.new("w")
    sc.world.use_nodes = True; sc.world.node_tree.nodes["Background"].inputs[0].default_value = (0.5, 0.55, 0.65, 1); sc.world.node_tree.nodes["Background"].inputs[1].default_value = world
    tmp = []
    for x, y, z, e in lights:
        l = bpy.data.lights.new("l", "POINT"); l.energy = e; l.shadow_soft_size = 0.5; lo = bpy.data.objects.new("l", l); lo.location = (x, y, z)
        bpy.context.collection.objects.link(lo); tmp.append(lo)
    c = bpy.data.cameras.new("c"); c.lens = lens; co = bpy.data.objects.new("c", c); co.location = eye
    co.rotation_euler = (Vector(at) - Vector(eye)).to_track_quat("-Z", "Y").to_euler(); bpy.context.collection.objects.link(co); tmp.append(co); sc.camera = co
    hid = [x for x in bpy.context.scene.objects if x.type == "MESH" and x is not o and not x.name.startswith("eye")]
    for x in hid:
        x.hide_render = True
    sc.render.filepath = path; bpy.ops.render.render(write_still=True)
    for x in hid:
        x.hide_render = False
    for x in tmp:
        bpy.data.objects.remove(x)


if __name__ == "__main__":  # self-check: IK reaches, FK is consistent, rotation vectors round-trip
    sk = Skeleton({"A": (None, (0, 0, 3), (0, 0, 1.5)), "B": ("A", (0, 0, 1.5), (0, 0, 0.1))})
    p = sk.pose(); p.ik("A", "B", (0.4, -1, 1), (0, -1, 0)); assert np.allclose(p.point("B", sk.tail[1]), (0.4, -1, 1), atol=1e-3)
    r = E(20, 40, -70); assert np.allclose(rodr(rvec(r)), r); assert (E(30) @ V(0, 0, 1))[1] < 0  # pitch tips it forward
    print("kit ok")
