# Layer 2: The Deep Catacombs (room 204), 23 Dec 2026

The Blender kit for the endless quarry tunnels. In the game: `ReplicatedStorage.DeepKit` (mesh templates, place file only).
Code: `DeepConfig`, `DeepLayout`, `DeepDress` (ReplicatedStorage), `DeepCatacombs` (ServerScriptService), `DeepClient` (StarterPlayerScripts).

## Rebuild
`source/relief.py` (height fields and maps), `sculpt.py` (faces, rubble, fossils, plaques), `build.py` (headless bpy: meshes, GLBs, .blend),
`render.py`, `icons.py`, `note.py` (the handwritten note). Run them in a folder with `tex/` and `out/` beside them. `layout_test.sh` checks the maze offline
(needs the Luau CLI; its paths are from the machine it was written on).
A GLB imports at 1 unit = 1 stud with its origin lost: set each part's `PivotOffset` to (model pivot - part position).
Rubble with a slope is sculpted square on and leaned back afterwards (`Collapse`): sculpted from above, its stone smeared like wax.
Changing a SurfaceAppearance map makes Roblox re-encode it, and that is rate-limited: one part at a time, 20 s apart, then look for
"Failed to upload TexturePack" in the Output (the part is plain white until it works).

**Walls, floors and roofs**: `tiles.py` (TilesA/B/C.glb). `relief.WRAP` makes every height field repeat; each piece's rim is protected from thinning and
checked. Import, set each part's PivotOffset, RenderFidelity Precise. **Everything else** keeps its mesh and gets new maps from `retexture.py`
(StoneMaps1-3.glb: cards, 15 pictures to a file at most; copy each SurfaceAppearance onto the part of the same name; Shaft wears MasonA, Dome BrokenA;
faces keep their emissive mask). Colour of all of it: .76 .755 .74.
Roblox takes only a few new texture packs every few minutes and counts refused ones too: one at a time, a minute's quiet after a refusal.

## Assets
Seamless stone (23 Dec 2026, evening): final shapes TilesA3 95839432272831, TilesB3 85644398848394, TilesC3 74792994668719, put on with MeshPart:ApplyMesh (keeps the SurfaceAppearance, so nothing is re-encoded) (wearing the texture maps that came with TilesA 91777361230235, TilesB 127464118120491, TilesC 103182941627559); maps StoneMaps1-3 132024537491332,
89539394907860, 115926714266244 (`DeepStone` was the Stone card; now colour 109886513086887, normal 79705067914945, rough 77658141971320, StudsPerTile 8). Corner stones (`corners.py`): 122833240112125 (PivotOffset at the foot, material DeepStone. Note 85808944977835. The kit before it (separate slabs) is `ServerStorage.DeepKitOld`; its files are below.
Models: WallsA 84214898309743, WallsB 104168773575581, Flats 75812424284031, Heap + Scatter 93959104886904, Collapse 80344708459123,
Faces 138047372156026, Small (fossils, plaques) 108349470571915, Stones 116092675129714, Round 110500179135245.
Textures: stone colour 96460421908308, normal 102625142030811, rough 111943519764997; damp rough 96834013691640; water normal 83917237568835;
eye glow A-E 109476772919261, 122674938553893, 95377020524896, 80628071392649, 110787753660882.
Icons: Campanile 109244347964291, Urchin 119694241995749, Turret 81083928864580, Nummulite 82331794881304, Crab 122251810115468.
Sounds: all library recordings (ids in DeepConfig, measured in DeepTakes). None are made (owner's rule).

## Real and invented
Real (the closed quarries under Paris): dry-stone hague walls packed with rubble, flat unbroken roof slabs, cut faces with tool marks,
turned and stacked pillars, fontis (roof falls that climb upwards), service wells, inspection plaques, dug-out benches, flooded low
passages, painted and cut arrows, and Lutetian fossils (nummulites, turret shells, the giant Campanile, urchins, crabs).
Invented: the network itself, its scale and loops, the five faces and their eyes, the ten minutes, the well leading further down.
