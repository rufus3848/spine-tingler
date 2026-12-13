# Sakasama redesign — Blender model

A yurei: a tall, starved woman in a long, filthy white burial gown, grey skin, long grey fingers stained black
at the tips, bare feet, and wet black hair to her hips hanging in a curtain over her face. Under the hair: deep
black sockets, one wide bloodshot eye (the emissive mask makes it glow faintly), the other sunk almost shut, and a
mouth crack that drops open into a black throat with stained teeth.

## Files
| File | What it is |
|---|---|
| `Sakasama.blend` | Parts kept separate (Body, Gown, Head, Mouth, Teeth, EyeL, EyeR, Hair) + the armature |
| `Sakasama_Joined.blend` / `Sakasama.fbx` | Joined into one mesh `SakasamaBody` (what Roblox gets) |
| `textures/` | 2048 atlas: Color, Normal (OpenGL), Roughness, Emissive (the left eye only) |
| `renders/` | Preview renders (front, side, three-quarter, face, face with the hair parted) |
| `skeleton.json` | Every bone's rest head/tail (Blender space) |
| `source/` | `build.py` (geometry, skeleton, skin weights, painted colours), `texture.py` (UVs + bake), `run_all.py` (both, headless), `export.py` (join, FBX, writes `src/ReplicatedStorage/SakasamaTails.luau`), `preview.py` |

## Numbers
19,366 triangles (Roblox's limit is 20,000 per mesh), one material, 53 bones (Root, Pelvis, Spine, Chest, Neck1-2,
Head, Jaw, 5 hair chains of 3, arms with 4 two-joint fingers + thumb, legs). 1 Blender unit = 1 stud, feet on the
origin, facing -Y (Roblox -Z), its own left is +X (Roblox -X). Max 4 bones per vertex.

## Rebuild
Headless (it bakes for ~7 minutes; running the bake in the live Blender crashed it once):
```
blender -b --factory-startup -P source/run_all.py
blender -b --factory-startup -P source/export.py
```
Then upload `Sakasama.fbx` as a Model, insert it, anchor every part BEFORE `ScaleTo(0.01)` (it arrives 100x big),
square it up (no yaw), delete PackageLink / AnimationController / InitialPoses, set the SurfaceAppearance's
EmissiveMaskContent to the uploaded `SakasamaEmissive.png`, and put it in ReplicatedStorage as `SakasamaRig`.

## In the game
`ReplicatedStorage.SakasamaModel` clones `SakasamaRig` and poses every bone from code each frame (walk, crawl,
inspect, lunge, hair, jaw, fingers): no animation assets.
