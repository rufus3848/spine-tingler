# Spine Tingler

**Start of every session: remind the owner, in your first reply, to run `git pull` in their
local copy before they ever connect Rojo themselves** (otherwise Rojo pushes their older local
scripts into Studio and undoes the work done since).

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
running**. Likewise a new script created in Studio by hand (not by Rojo) gets a second copy once
Rojo syncs the file, and both run: after adding a script, check Studio has exactly one of it. Delete the old one in Studio by hand if you rename. (That is why
`SpingtinglerFootsteps` keeps its typo.)

## Not in the repo (lives only in the place file)
- `ServerStorage.MonsterRig`: the skinned mesh monster (R15, AnimationConstraints,
  ~13 studs, attributes `MeshRig`, `RootToSole`, `CrawlHipHeight`, `HasEyes`).
  Its head part is `Head`; the old block monster's is `MonsterSkull`, so code that looks
  for the monster's head must check both.
- `ServerStorage.MonsterRigPale`, `ServerStorage.OriginalTextures`: old backups, optional.
- `Workspace.MenuCamera`: optional menu camera part.
- `ServerStorage.PropModels`: prop meshes the generator clones by name (`prop()`); each is
  Model > `body` MeshPart. Cave ones: `CaveShovel`; no longer used in the caves: `CaveRootMass`,
  `CaveRootSide` (roots are thin Beams built in code), `TimberFrame`, `CaveRock` (cave stones are
  terrain rock; the catacombs' Collapsed Rubble room still uses `CaveRock`). Ossuary kit: `BoneWallEnds`,
  `BoneWallCross`, `CarvedArcade` (wall tiles, front = +Z), `DoorArch`, `MemorialFrame`,
  `PillarKit` (base/shaft/capital). Room centrepieces: `TombChest` (long along X), `SepulchralLamp`,
  `BoneBarrel`, `FountainBasin`, `StoneUrn`, `StoneCross`, `CandleStand`, `ExpeditionTable`.
  Missing ones fall back to parts. Old room builders reach these through the `Kit` table.
- `MaterialService`: PBR variants `CatacombAshlarC` (Limestone, the wall stone, StudsPerTile 12),
  `CatacombFloor` (Cobblestone), and the old wall stone `CatacombLimestone` (unused, kept for reference).
- Mesh generation refuses prompts about human remains; "carved stone skull ornaments" and
  "bone ends stacked like logs" get through.
- Game settings: HTTP requests on (Glitchless), teleports allowed.

## How the scripts talk
All RemoteEvents/BindableEvents are created at runtime by the scripts (nothing to make by hand):
`GameStarted`, `FlashlightFlash` (BruteAI), `DigScare` (DigAI), `SpinetinglerSFX`, `DropItem`,
`ServerStorage.PlankBreakSound` (TombGenerator), `ReturnToMenu` (SpinetinglerSession).
`AdminCommand` (SpinetinglerAdmin: admins by UserId in its CONFIG; the menu is
`SpinetinglerAdminMenu`, key P), `ServerStorage.AdminTeleportToCave` (TombGenerator).
Monster state is shared through attributes on the monster model (`State`, `FlashCount`,
`AttackCount`, `BreakCount`, `Crawl`, `TargetUserId`, `Jumpscare`). `Room_1` carries a
`MonsterStart` attribute (centre of the cultist chamber behind it), where the first monster spawns. Lights tagged
`TombFlicker` are flickered client-side by `TorchFlicker`.

## Dig (cave creature)
- `DigRig.rbxm` / `DigClaw.rbxm`: meshes + basic joints. `DigModel.upgradeRig` adds the pelvis,
  two-joint neck, big forearms and claw joints in code, so the binary rig rarely needs changing.
- `DigAnimator`: pose-key clips + procedural layers, run on every client. The server only sets
  attributes on the model (`Clip`/`ClipT0`, or `State`/`T0`, `Event`, `Look`, `Root`, `Victim`).
- Build order: rig/animation first, then AI, then jumpscares. Don't change all three at once.
- Appearance cycle (DigModel.TIMING): DigAI's `approach` (a part tagged `DigTunnel` with a
  `Strength` 0..1 attribute and looped rumble/claw sounds moves toward the player; DigClient
  shakes the camera and sifts roof dirt off it), then `Burst` (clip DigOut), `Watch`, `Burrow`
  (clip DigIn). Steam breath and claw dirt are client-side in DigClient.

## Graphify first (owner's standing instruction)
Use Graphify (repo `rufus3848/spine-tingler`) as fully as possible, every session:
- Start of a task: `recall` with the files/symbols you're about to touch, before relying on
  chat history or compaction summaries.
- Finding code: `graphify_find` / `query_graph` / `graphify_callers` / `graphify_file_neighbors`
  / `graphify_impact` before grep or reading whole files. Grep only for literal strings, and read
  the current file for anything changed since the index's `commitSha` (compare with `git rev-parse HEAD`).
- End of a task: `remember` any decision, gotcha or constraint worth keeping (one statement each).

## Workflow (owner's standing instruction: always do this yourself, every change)
1. Edit the files in this repo.
2. Mirror the same code into Studio (ScriptEditorService:UpdateSourceAsync), after a
   compile check, and confirm the Studio source matches the repo file byte for byte.
3. Playtest, then commit and push to `main`, and save the place (Team Create).
Never leave a test-only tweak (marked `TEMP TEST`) in Studio.

## Rules
- Server is authoritative. Validate every RemoteEvent argument (type, range, NaN) and
  rate-limit on the server; never trust client cooldowns.
- **Security:** a backdoor called `ClientReplicator` (`require(4582164150)`) has been
  removed from this place twice. Never add scripts that `require()` an asset id, or use
  `loadstring`/`getfenv`. Check any free model's descendants for scripts before using it.
- The Glitchless client token in `SpinetinglerGlitchless` is public/write-only and must stay
  server-side. Don't publish the repo.
- Keep the plain-English comment style: the owner reads the CONFIG blocks to tune the game.
