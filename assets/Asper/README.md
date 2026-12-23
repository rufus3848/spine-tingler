# Asper, the Watcher of the Deep Catacombs, and his observers (Layer 2), 23 Dec 2026

Everything here is original, made by the scripts in `source/` (headless `pip install bpy scikit-image opencv-python-headless scipy`, bpy 5.3).

| File | Makes |
|---|---|
| `common.py` | veins, painted sculpts baked to one atlas, a limb solver that can't flip, clip export (uses `../WatcherDemon/source/kit.py`) |
| `asper.py`, `asper_anim.py` | Asper: 47 bones, 18,576 triangles, face measured off the owner's picture; 26 clips |
| `grade.py` | `AsperColorGame.png`: the colour map the game uses (body sunk into grime, mouth truly black) |
| `observer.py`, `observer_anim.py` | the Observer: 30 bones, 9,536 triangles, masked with a broken copy of stone face C (`DeepCatacombs/source/sculpt.py`); 9 clips |
| `nobody.py` | the two faceless figures in the visions |
| `sound.py` | 30 whispers (24 English, 6 French), 30 body sounds, the presence loop. Needs three piper voices from the sherpa-onnx releases |
| `rules_test.py` | offline test of the progression rules and maze routes (needs the Luau CLI) |
| `pack.py` | all of Asper's scripts as one .rbxm (needs rojo) |

`python3 asper_anim.py draft` (about a minute) renders contact sheets to /tmp; without `draft` it writes the .blend, FBX and clip data (about 10 minutes).

## Uploaded (owned by the group)
Models: Asper 138675280294777, Observer 76495848448472, figures 134381437452176, AsperScripts 108671639394351 (only a way to carry scripts into Studio).
Images: Asper skin 121909321322247, face mask 101656177676732. Sounds: Whispers 81006168647858, Body 129453248285510, Presence 88250814818747.
Voices: piper en_GB northern_english_male (openslr 83, CC BY-SA 4.0), en_GB alba (Edinburgh DataShare 10283/3270, CC BY 4.0), fr_FR upmc (CC BY-SA 4.0): credit them in the game's credits.

## Re-importing
The FBX arrives 100x too big: unlink the package, anchor, `ScaleTo(0.01)`, put the mesh at minus its Root bone's position, Model in `ReplicatedStorage.CreatureRigs`.
Changing a SurfaceAppearance map: Roblox re-encodes it and rate-limits that ("Failed to upload TexturePack ... 429", the part goes white). Wait a minute, set the map to
Content.none and back, once.
The grab clips are animated for exact eye positions: `AsperConfig.GRAB` / `DEAD_END` hold the same numbers as `grab` / `dead_end` in asper_anim.py.
