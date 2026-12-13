"""Headless: blender -b --factory-startup -P run_all.py  (builds, bakes, saves Sakasama.blend)."""
import bpy, json, time
SRC = "C:/Users/Tjcol/spine-tingler/assets/SakasamaRedesign/source/"
OUT = "C:/Users/Tjcol/spine-tingler/assets/SakasamaRedesign/"
t = time.time()
for o in list(bpy.data.objects):
    bpy.data.objects.remove(o, do_unlink=True)
ns = {"__name__": "build"}
exec(open(SRC + "build.py").read(), ns)
print("BUILD", json.dumps(ns["RESULT"]), round(time.time() - t, 1))
ns2 = {"__name__": "tex"}
exec(open(SRC + "texture.py").read(), ns2)
print("TEXTURE", ns2["RESULT"], round(time.time() - t, 1))
bpy.ops.wm.save_as_mainfile(filepath=OUT + "Sakasama.blend")
print("SAVED", round(time.time() - t, 1))
