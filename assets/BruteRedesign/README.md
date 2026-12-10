# Brute redesign — Blender model

The Brute rebuilt as an analogue-horror entity: an all-black, starved-but-huge humanoid whose face is
mostly mouth. The lower jaw hangs open almost to its chest, and two rows of oversized, crooked,
stained fangs line a wet, dark-red throat. Two pinprick eyes sit high and slightly uneven on the
skull and glow faintly. In flashlight-only lighting, the body all but disappears and what you see
is the eyes and the teeth.

## Files

| File | What it is |
|---|---|
| `BruteRedesign.blend` | Full Blender project: rig, 15 skinned parts, baked material |
| `BruteRedesign.fbx` | Export for the Roblox 3D Importer (textures embedded too) |
| `textures/BruteColor.png` (+ `_1024`) | Base colour (sRGB), ambient occlusion baked in |
| `textures/BruteNormal.png` (+ `_1024`) | Tangent-space normal map, OpenGL (+Y), Roblox's convention |
| `textures/BruteRoughness.png` (+ `_1024`) | Roughness (the mouth is wet and glossy, the skin matte) |
| `textures/BruteEmissive.png` (+ `_1024`) | Emissive mask: white only on the eyes |
| `renders/*.png` | Front, three-quarter, side, back, face, flashlight-in-the-dark, pose test |
| `source/*.py` | The build scripts (stages 1-5). Rerun to rebuild everything from scratch |

All 15 parts share one texture set (one 2048 atlas), so the game loads 4 textures for the whole
creature. Metalness is not needed (it defaults to 0).

## Numbers

- **Triangles:** 10,632 in total. Head 4,578 (the head includes 70 individually modelled teeth,
  2,380 triangles). UpperTorso 1,018, LowerTorso 378, upper arms 588/584, lower arms 284/262,
  hands 488/490 (claws included), upper legs 480/492, lower legs 330/360, feet 144/156.
  Every part is far under Roblox's per-mesh limit.
- **Objects:** 15 meshes (`<Part>_Geo`) + 1 armature. Each part is watertight: the cuts at the
  joints are capped, and the caps map to a black corner of the atlas.
- **Textures:** 2048 x 2048, ×4 (1024 versions included for lower memory).
- **Size:** 14.3 studs tall, feet at 0 (about the same as the current BruteRig, 14.0).
  1 Blender unit = 1 stud. Transforms are applied and every object sits at the origin.
  It faces -Y in Blender, which is -Z in Roblox.
- **Rig:** 36 bones. The standard R15 set (`Root > HumanoidRootNode > LowerTorso > UpperTorso >
  Head`, arms, legs), plus:
  - `Jaw` (child of `Head`): the whole lower jaw and lower teeth hinge on it.
  - `Left/RightHandIndex1-3`, `...Middle1-3`, `...Thumb1-3`: three long claw fingers per hand.
    They use the same names as the old rig's finger bones, so BruteAnimation's finger curl picks
    them up by name.
- **Skinning:** at most 4 influences per vertex, every vertex normalised to 1 (checked on a
  re-import of the FBX). The pose test render shows a deep crouch, a reaching arm, curled claws
  and the jaw wrenched open, all with no tearing.

## Importing into Roblox Studio

1. **Avatar / 3D Importer** > `BruteRedesign.fbx`.
2. Settings:
   - **Rig type:** R15 (or *Rig General* if R15 rejects the extra bones)
   - **File dimensions:** Studs
   - **Import only as a model**
   - Merge meshes: off
   - Keep the import's "Invert negative faces" off
3. Upload the 4 PNGs. On a SurfaceAppearance (one per MeshPart, the same maps on all 15):
   - ColorMap = BruteColor
   - NormalMap = BruteNormal
   - RoughnessMap = BruteRoughness
   - EmissiveMaskContent = BruteEmissive, EmissiveStrength ≈ 2-4, EmissiveTint white

## Swapping it in for the current Brute (not done yet)

`BruteAI` and `BruteAnimation` read `ServerStorage.BruteRig`. To use this model there:

- Rename `Head` to **`BruteSkull`**. The death screen and AI look the head up by that name.
- Give the model the attributes `MeshRig = true` and `HasEyes = false` (the eyes are part of the
  mesh now, not the separate eye parts). Measure `RootToSole` and `CrawlHipHeight` on the new
  rig: its hips are lower (≈6.6 studs) than the old one's.
- The joints must be **AnimationConstraints** named `Root`, `Waist`, `Neck`, `LeftShoulder`...
  (that is what BruteAnimation drives). An R15 import may give Motor6Ds instead, which would need
  converting.
- The `Jaw` bone isn't animated yet. BruteAnimation already computes a `jaw` value for the old
  block Brute, and driving this bone from it takes a few lines.
- Keep the old `BruteRig` as a backup (e.g. `BruteRigOld`) until the new one is tested.
