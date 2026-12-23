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

**New stone without touching the meshes**: `retexture.py` makes every map again (same UVs) and packs them on flat cards, 15 pictures to a GLB
(two big GLBs of 60 failed with "Unknown Error"). Upload, insert, and copy each card's SurfaceAppearance onto the part of the same name
(`Wall` in front for walls; Shaft wears MasonA, Dome BrokenA; faces keep their emissive mask). Colours: dry .78 .77 .75, damp .70 .70 .69.

## Assets
Stone of 23 Dec 2026 (pale limestone, dry and wet differ): StoneMaps1-8 113122754058081, 124053888095973, 113898420463262, 100556235727617,
100323051129936, 102456227774245, 73821177208914, 95697886133276. The wet (`_Damp`) parts then got softer roughness maps, DampRough 122449608691391: any shinier
and far walls glittered like stars. After swapping a map, put in a fresh clone of the SurfaceAppearance (one upload) rather than emptying and refilling a map (two). Note 85808944977835. `DeepStone` variant: 122309962342598 / 104887190297546 / 131246731720333.
The kit with the first stone is `ServerStorage.DeepKitOld`; its maps are the "Textures" line below.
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
