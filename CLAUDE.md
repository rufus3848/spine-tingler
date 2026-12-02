# Spine Tingler

Roblox multiplayer horror game: players descend an endless procedurally generated Paris
catacomb, chopping through plank barricades while a monster hunts them. Owner: Rufus.

## Places
- Lobby / menu place: 133133689833350 (separate place, not in this repo)
- Main game place: 117985618608273 (this repo)

## Layout (Rojo, see `default.project.json`)
- `src/ServerScriptService/*.server.luau`: Scripts
- `src/StarterPlayerScripts/*.client.luau`: LocalScripts
- `src/StarterGui/*.client.luau`: LocalScripts (menu, HUD)
- `src/ReplicatedStorage/Glitchless.rbxmx`: third-party Glitchless telemetry SDK (do not edit)

Every service in the project file has `$ignoreUnknownInstances: true`, so syncing only
adds or updates the scripts listed here and never deletes anything else in the place.
Because Rojo matches by name, **renaming a script file leaves the old copy in Studio
running**. Delete the old one in Studio by hand if you rename. (That is why
`SpingtinglerFootsteps` keeps its typo.)

## Not in the repo (lives only in the place file)
- `ServerStorage.RoomPieces.catacombs_kit`: the map, modelled in Blender and imported. Numbered
  room/corridor pieces (`01_Room_Entrance`, `09_Room_Cultist`, `..._Corridor_T`, ...) plus
  `Door*` (a `DoorFrame` with 5 plank meshes) and `Cap*` (plugs an unused doorway). Imported at
  16x game size; TombGenerator scales a clone so doors are `DOOR_HEIGHT` tall. A piece's doorways
  are worked out from where Doors/Caps touch its bounding box, so pieces need no markers.
  MeshParts need CollisionFidelity PreciseConvexDecomposition (set in Studio).
- `ServerStorage.MonsterRig`: the skinned mesh monster (R15, AnimationConstraints,
  ~13 studs, attributes `MeshRig`, `RootToSole`, `CrawlHipHeight`, `HasEyes`).
  Its head part is `Head`; the old block monster's is `MonsterSkull`, so code that looks
  for the monster's head must check both.
- `ServerStorage.MonsterRigPale`, `ServerStorage.OriginalTextures`: old backups, optional.
- `Workspace.MenuCamera`: optional menu camera part.
- Game settings: HTTP requests on (Glitchless), teleports allowed.

## How the scripts talk
All RemoteEvents/BindableEvents are created at runtime by the scripts (nothing to make by hand):
`GameStarted`, `FlashlightFlash` (MonsterAI), `SpinetinglerSFX`, `DropItem`,
`ServerStorage.PlankBreakSound` (TombGenerator), `ReturnToMenu` (SpinetinglerSession).
Monster state is shared through attributes on the monster model (`State`, `FlashCount`,
`AttackCount`, `BreakCount`, `Crawl`, `TargetUserId`, `Jumpscare`). Each `TombRooms.Room_N`
has `Center` (floor middle) and `Half` (half size) attributes and invisible `SpawnSpot` parts,
which MonsterAI uses; the piece with the Cultist room off it has `MonsterStart`, where the
first monster spawns. Chop-able planks are parts named `Plank` beside a `PlankHitbox` tagged
`PlankBarrier`. Lights tagged
`TombFlicker` are flickered client-side by `TorchFlicker`.

## Rules
- Server is authoritative. Validate every RemoteEvent argument (type, range, NaN) and
  rate-limit on the server; never trust client cooldowns.
- **Security:** a backdoor called `ClientReplicator` (`require(4582164150)`) has been
  removed from this place twice. Never add scripts that `require()` an asset id, or use
  `loadstring`/`getfenv`. Check any free model's descendants for scripts before using it.
- The Glitchless client token in `SpinetinglerGlitchless` is public/write-only and must stay
  server-side. Don't publish the repo.
- Keep the plain-English comment style: the owner reads the CONFIG blocks to tune the game.
