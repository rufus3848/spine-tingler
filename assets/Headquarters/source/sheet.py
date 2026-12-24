"""Tiles icons/*.png into one sheet (ICONS order) with Blender's own numpy: blender --background --python sheet.py"""
import bpy, numpy as np, os, json
d = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "icons")); names = sorted(f[:-4] for f in os.listdir(d) if f.endswith(".png") and f != "sheet.png")
cols, c = 8, 128; rows = -(-len(names) // cols); W = cols * c; Hh = rows * c; out = np.zeros((Hh, W, 4), np.float32); cells = {}
for i, n in enumerate(names):
    im = bpy.data.images.load(os.path.join(d, n + ".png")); im.scale(c, c); a = np.array(im.pixels[:], np.float32).reshape(c, c, 4); x, y = i % cols, i // cols
    out[Hh - (y + 1) * c: Hh - y * c, x * c:(x + 1) * c] = a; cells[n] = [x, y]
s = bpy.data.images.new("s", W, Hh, alpha=True); s.pixels = out.ravel(); s.filepath_raw = os.path.join(d, "sheet.png"); s.file_format = "PNG"; s.save(); json.dump(cells, open(os.path.join(d, "sheet.json"), "w")); print("SHEET", W, Hh, cells)
