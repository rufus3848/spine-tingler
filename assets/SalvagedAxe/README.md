# Salvaged Axe (13 Dec 2026)

Rust's salvaged axe with a cyberpunk streak: a torch-cut scrap-steel blade (old hazard-striped
sign paint, rust, a ground bright edge with two nicks) bolted and welded onto a steel pipe, cloth
tape grip, a capacitor pack on the back and a taped battery cell wired to dim cyan LEDs. Plus the
first-person gloved hand (tactical glove, knuckle plates, canvas sleeve, cuff LED).

- Build + bake (headless Blender, `pip install bpy`): `python3 source/build_axe.py <out_dir>`
  -> SalvagedAxe.glb (AxeBody, AxeGlow, ViewHand, HandGlow), 1024 axe maps, 512 hand maps, report.json
- Preview renders: `python3 source/preview.py <out_dir>` (renders/ holds the current ones)
- Uploaded: model 136786008370457. In the place it lives at ReplicatedStorage.ToolModels.SalvagedAxe
  (see CLAUDE.md for the import mapping, GripRef and the map ids).
