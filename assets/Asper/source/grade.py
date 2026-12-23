"""The last touch on Asper's colour map: `python3 grade.py`. Under a torch in a black tunnel everything pale goes white, so his body is
sunk into grime (only the face stays pale) and the inside of the mouth is truly black. Reads AsperColor.png, writes AsperColorGame.png."""
import cv2, numpy as np, os
T = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "textures"); im = cv2.imread(f"{T}/AsperColor.png").astype(np.float32) / 255; h, w = im.shape[:2]  # BGR; v = 0 is the bottom row
x, y = np.meshgrid((np.arange(w) + .5) / w, 1 - (np.arange(h) + .5) / h); body = x < 0.5; eyes = (x > 0.5) & (x < 0.7) & (y < 0.2); face = (x > 0.5) & (y > 0.2)
l = im.mean(2, keepdims=True)
r = np.random.default_rng(3); g = cv2.resize(r.random((40, 40), np.float32), (w, h), interpolation=cv2.INTER_CUBIC) * .6 + cv2.resize(r.random((160, 160), np.float32), (w, h), interpolation=cv2.INTER_CUBIC) * .4
grime = np.array([0.62, 0.80, 0.94]) * (0.42 * (l / 0.72) ** 1.9) * (0.45 + 0.95 * g[..., None])  # what he's lain in for two hundred years
out = np.where(body[..., None], np.clip(grime, 0, 1), im); f = np.clip((l - 0.15) / 0.22, 0, 1); out = np.where(face[..., None], im * (f * f * (3 - 2 * f)) * (0.86 + 0.14 * g[..., None]), out)
cv2.imwrite(f"{T}/AsperColorGame.png", (np.clip(out, 0, 1) * 255).astype(np.uint8)); print([round(float(out[m].mean()), 3) for m in (body, face, eyes)], [round(float(im[m].mean()), 3) for m in (body, face, eyes)])
