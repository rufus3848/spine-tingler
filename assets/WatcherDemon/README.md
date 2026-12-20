# The Watcher and the Demon (20 Dec 2026)

Everything here is original, made by the scripts in `source/` (headless `pip install bpy`, 5.3):

| File | Makes |
|---|---|
| `kit.py` | shared tools: distance-field sculpting, skeleton, IK, cloth chains, weights, FBX and clip export (self-check at the bottom) |
| `drape.c` | the cloth solver that drapes the Watcher's cloak (gcc -O3) |
| `watcher.py`, `watcher_anim.py` | the Watcher: 110 bones, 18,268 triangles; Watch, Appear, Scare, Vanish |
| `demon.py`, `demon_anim.py` | the Demon: 31 bones, 18,376 triangles; Idle, Watch, Scream, Run, Press, Stalk, Turn, Attack, Appear, Vanish, Scare |
| `whisper.py` | `sounds/WatcherWhisper.ogg` (asset 116162208114087), the only sound that isn't from a library |

Uploaded: Watcher model 113911958047185, Demon model 94144505050260. Every other sound is a licensed library recording (Pro Sound Effects, APM): ids and layers are in `src/ReplicatedStorage/EncounterConfig.luau`.
The clips go into `WatcherClipData` / `DemonClipData` (ReplicatedStorage), not into Roblox animations; `CreatureRig` plays them.
The jumpscare clips are animated for exact distances: 6.5 studs (Watcher) and 6 (Demon), with your eyes 4.9 above their feet.
If you change those numbers in EncounterConfig, the faces won't land in front of the camera any more.

Re-importing a model: anchor it, remove the AnimationController, unlink the package, put it in `ReplicatedStorage.CreatureRigs`
standing on the origin facing -Z, and tint its SurfaceAppearance (Watcher 88,90,96; Demon 92,86,86).
