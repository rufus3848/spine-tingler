# Asper, the Watcher of the Deep Catacombs, and his observers (Layer 2), 23 Dec 2026

Everything here is original, made by the scripts in `source/` (headless `pip install bpy scikit-image opencv-python-headless scipy`, bpy 5.3).

| File | Makes |
|---|---|
| `common.py` | veins, painted sculpts baked to one atlas, a limb solver that can't flip, clip export (uses `../WatcherDemon/source/kit.py`) |
| `asper.py`, `asper_anim.py` | Asper: 47 bones, 19,636 triangles (limit 20,000), long narrow jaw, gums, every tooth its own mesh; 26 clips |
| `grade.py` | `AsperColorGame.png`: the colour map the game uses (body sunk into grime, mouth truly black) |
| `observer.py`, `observer_anim.py` | the Observer: 30 bones, 9,536 triangles, masked with a broken copy of stone face C (`DeepCatacombs/source/sculpt.py`); clip list: the CLIPS in `observer_anim.py` (rebuild only the clips: `draft clips`, then `git checkout -- assets/Asper/textures`) |
| `nobody.py` | the two faceless figures in the visions |
| `rules_test.py` | offline test of the progression rules and maze routes (needs the Luau CLI) |
| `pack.py` | all of Asper's scripts as one .rbxm (needs rojo) |

`python3 asper_anim.py draft` (about a minute) renders contact sheets to /tmp; without `draft` it writes the .blend, FBX and clip data (about 10 minutes).

## Uploaded (owned by the group)
Models: Asper 99907627614453 (second head, 23 Dec 2026; the first, 138675280294777, is `ServerStorage.AsperRigOld`), Observer 76495848448472,
figures 134381437452176. Images: Asper skin 108164295842915, face mask 75910214802811 (normal and roughness are the importer's).
Same skeleton as before (47 bones, checked equal), so `AsperClipData` didn't change: keep it that way when resculpting.

## Sound
None made here any more (owner's rule: real recordings only). Everything is a Pro Sound Effects library recording listed in `AsperConfig.SOUNDS`,
measured in `ReplicatedStorage.DeepTakes`, played by `DeepSound` through `AsperSound`. The old text-to-speech whispers and made body sounds are
in git history (4a8ecb4) only. The whispers have no words now: for spoken lines, record a person, upload it, add the id to `SOUNDS.Whisper` and `DeepTakes`.

## Re-importing
The FBX arrives 100x too big: unlink the package, anchor, `ScaleTo(0.01)`, put the mesh at minus its Root bone's position, Model in `ReplicatedStorage.CreatureRigs`.
Changing a SurfaceAppearance map: Roblox re-encodes it and rate-limits that ("Failed to upload TexturePack ... 429", the part goes white). Wait a minute, set the map to
Content.none and back, once.
The grab clips are animated for exact eye positions: `AsperConfig.GRAB` / `DEAD_END` hold the same numbers as `grab` / `dead_end` in asper_anim.py.
