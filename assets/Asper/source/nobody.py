"""The people in the visions: `python3 nobody.py`. Two grown figures with nothing to say whose they are: no face, no detail, black."""
from common import *
bpy.ops.wm.read_factory_settings(use_empty=True)
def person(name, coat, hair, lean):
    S = Sculpt((-1.15, -0.8, -0.05), (1.15, 0.8, 5.95), 0.034); h = V(0.04, -0.12, 5.28)
    S.ell(h, (0.27, 0.32, 0.37), k=0.05); S.line([V(0, 0.02, 4.55), V(0.01, -0.03, 4.95), h], [0.17, 0.135, 0.16], k=0.09)
    S.line([V(0, 0.05, 2.9), V(0, 0.02, 3.5), V(0, 0.03, 4.2), V(0, 0.02, 4.5)], [0.36, 0.33, 0.4, 0.26], k=0.16)
    for x in (1, -1):
        d = lean if x > 0 else 0; S.line([V(0, 0.02, 4.5), V(0.36 * x, 0.02, 4.44 - d), V(0.62 * x, 0.02, 4.26 - d)], [0.2, 0.17, 0.16], k=0.12)
        S.line([V(0.62 * x, 0.02, 4.26 - d), V(0.74 * x, 0.1, 3.4 - d), V(0.72 * x, -0.1, 2.62 - d)], [0.155, 0.125, 0.09], k=0.08); S.ell(V(0.72 * x, -0.14, 2.42 - d), (0.075, 0.11, 0.19), k=0.05)
        S.line([V(0.2 * x, 0.03, 3.0), V(0.23 * x, -0.02, 1.6), V(0.24 * x, 0.08, 0.24)], [0.25, 0.17, 0.115], k=0.09); S.line([V(0.24 * x, 0.1, 0.14), V(0.27 * x, -0.3, 0.1)], [0.12, 0.1], k=0.05)
    if coat: S.line([V(0, 0.05, 3.7), V(0, 0.06, 2.6), V(0, 0.08, 1.35)], [0.36, 0.5, 0.62], k=0.1)
    if hair:
        for x in (-0.2, 0, 0.2): S.line([h + V(x, 0.1, 0.18), h + V(x * 1.3, 0.2, -0.4), V(x * 1.4, 0.24, 4.05)], [0.2, 0.17, 0.07], k=0.08)
    S.rough(0.03, 0.3, 3); o = obj(name, *S.mesh()); decimate(o, 1500); outward(o); m = bpy.data.materials.new("n"); o.data.materials.append(m); print(name, tris(o)); return o
a, b = person("NobodyA", False, False, 0.05), person("NobodyB", True, True, 0.0)
solo(a); b.select_set(True); b.location.x = 3
bpy.ops.export_scene.gltf(filepath=f"{OUT2}/export/Nobody.glb", use_selection=True, export_format="GLB")
b.location.x = 0; shot(a, "/tmp/n1.jpg", (-2, -13, 3.4), (0, 0, 2.9), res=(300, 480), lights=((4, -6, 8, 2600), (0, 6, 7, 1600)), world=0.4, samples=8); shot(b, "/tmp/n2.jpg", (-2, -13, 3.4), (0, 0, 2.9), res=(300, 480), lights=((4, -6, 8, 2600), (0, 6, 7, 1600)), world=0.4, samples=8)
import cv2; cv2.imwrite("/tmp/n.jpg", np.hstack([cv2.imread("/tmp/n1.jpg"), cv2.imread("/tmp/n2.jpg")]))
