# Abandoned Mansion kit (room 202)

What `MansionBuilder` dresses the mansion with. The house keeps its plan, its colours and every solid part
(the Sakasama crawls on and raycasts against `Structure`; hides, papers, seal and nodes are unchanged).

## Build

```
"C:\Program Files\Blender Foundation\Blender 4.0\blender.exe" -b --factory-startup --python assets/MansionKit/source/build_kit.py
```

Writes `export/MansionProps.glb`, `export/MansionSwatches.glb`, `export/kit.json`, `textures/*.png`, `MansionKit.blend`
(binaries are not committed: rebuild them). Texture helpers come from `assets/MazeKit/source/tex.py`.

## Materials (MaterialService variants)

Painted light and almost neutral: each part's `Color` tints them, so MansionBuilder's colour constants are still the
look of the house. Made from the swatch model's SurfaceAppearance maps (asset 90364991022145).

| Variant | Base | StudsPerTile | Used on |
| --- | --- | --- | --- |
| MansionPlaster | Plaster | 10 | every Plaster part (earth walls) |
| MansionShoji | Fabric | 4.2 | paper walls, sliding cupboard doors, fallen shoji (lattice baked in: 1.4-stud panes) |
| MansionTatami | Fabric | 3 | tatami mats (turned so the weave alternates) |
| MansionBoards | WoodPlanks | 12 | every WoodPlanks part (floor, skirting, boards) |
| MansionTimber | Wood | 6 | every Wood part (posts, rails, frames, furniture) |
| MansionCeiling | WoodPlanks | 6 | the ceiling (boards with battens) |
| MansionStone | Slate | 8 | bath house floor, stone lantern |

## Meshes (`ServerStorage.MansionKit`, asset 89989992232696)

`Andon` (floor lantern frame; the paper box stays a part so it can glow), `ChochinFrame` (ribs + lacquered caps over
the hanging lantern's paper ball), `Toro` (stone garden lantern, flame at 4.42 up), `Ranma` (open lattice transom over
each doorway: the solid transom stays for the creature but is invisible). MeshParts without SurfaceAppearance: they use
Material Wood/Slate + the variants above and are tinted by Color. PivotOffset = the Blender origin (floor centre, ball
centre for the chochin, centre for the ranma). Blender (x, y, z) -> part (-x, z, y).

Uploaded as user 2654835011 (the group token has no asset scope). Insert ~2 minutes after uploading or it arrives empty.
