# Extraction overhaul (18 Dec 2026)
Blender models for the lift room, lift, recovery chute, ore machine kit, coffins and loot.

- Build: `python3 source/build_loot.py` and `python3 source/build_station.py` (pip `bpy`); add `render` to redraw `renders/` and `icons/`.
- Textures come from `source/textures.py` (colour, normal, and one ORM map per material).
- Roblox assets: loot + coffins model 76698873276297, station model 96105504441706, icon sheet 131118644382650.
- In the place: `ServerStorage.StationKit`, `ReplicatedStorage.StationKit` (see CLAUDE.md). Parts are named `<Part>__<Material>`.
- Axes: Blender (x, y, z) -> Roblox (-x, z, y); fronts face -Z.
- Doors, cogs, flap, button and lid pieces are separate parts, moved by LiftClient / StationClient (no animation clips).
