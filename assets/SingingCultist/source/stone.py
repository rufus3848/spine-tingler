"""The same skins in stone, for the statue: the colour sheets drained to weathered limestone. Every pixel is judged by itself: anything blurred
across the sheet would leave a seam between neighbouring islands. Run inside Blender's Python (needs opencv, numpy)"""
import os, sys
if os.environ.get("CULTIST_PKGS"): sys.path.insert(0, os.environ["CULTIST_PKGS"])
import cv2, numpy as np
T = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "textures"); R = np.random.default_rng(4)
for s in ("Cloak", "Gown", "Body", "Mask"):
    c = cv2.imread(f"{T}/{s}Color.png")[..., :3].astype("f4") / 255; n = c.shape[0]; g = c.mean(2); mid = np.median(g[g > .02])
    v = .46 * np.exp(np.tanh(np.log((g + .02) / (mid + .02)) * .55) * .62) * (.93 + .14 * cv2.GaussianBlur(R.random((n, n)).astype("f4"), (0, 0), .8))
    cv2.imwrite(f"{T}/{s}Stone.png", (np.clip(v, .08, .8)[..., None] * np.array([.88, .96, 1.0]) * 255).astype("u1"))  # BGR
