# Spine Tingler

**Start of every session: remind the owner, in your first reply, to run `git pull` in their
local copy before they ever connect Rojo themselves** (otherwise Rojo pushes their older local
scripts into Studio and undoes the work done since).

Roblox multiplayer horror game: players descend an endless procedurally generated Paris
catacomb, chopping through plank barricades while a monster hunts them. Owner: Rufus.

## Places
- Lobby / menu place: 133133689833350 (separate place, same universe). Holds the title screen
  (PLAY / MODIFICATIONS / ENTITY INDEX / SETTINGS / CREDITS; classes are picked inside a lobby), the lobbies and the modification terminal. Its
  scripts live in the place file; `lobby/` in this repo holds reference copies of some of them
  (`StarterPlayerScripts.LobbyMenuClient`, `ModTerminalClient`, `ClassMenuClient`, `ModRoomClient`;
  `ServerScriptService.LobbyServer`, `ClassLobbyServer`, `ModificationServer`, `ModRoomServer`, `ModRoomBuilder`;
  `ReplicatedStorage.ModRoomConfig`, `RadioConfig`). Rojo does NOT sync `lobby/`: mirror
  it by hand into the lobby place. `PlayerProfile`, `Progression` are
  only in the place. The old `MusicClient` sits disabled in its `ServerStorage.RemovedScripts`.
- THE REPO WAS CAUGHT UP WITH STUDIO on 24 Dec 2026 (commit dc083c3): somebody else also edits this place in Studio, without the repo. Compare checksums before editing a
  script, and pull Studio's version first if they differ. The modifications (ModService, ModClient, ModificationConfig in the game) are gone, replaced by equipment
  (`EquipmentConfig`, `EquipmentService`); the Paris street is replaced by the headquarters (`HeadquartersBuilder`), objectives by `ObjectiveService`. Older notes below on those are history.
- Main game place: 117985618608273 (this repo). No title screen here any more:
  `SpinetinglerMainMenu` is only the loading screen, which marks the player ready (GameStarted)
  by itself and hands over to the intro.
- `ReplicatedStorage.HorrorUI` must be identical in both places (copy the repo file into both).
  So must the Entity Index files (`EntityRegistry`, `EntityIndexUI`, `EntityModels` in ReplicatedStorage;
  `EntityIndex` + `EntityIndexServer` in ServerScriptService): the lobby has its own copies.
  And the class modules `ClassConfig`, `ClassAvatar`, `ClassUI` (ReplicatedStorage).

## Layout (Rojo, see `default.project.json`)
- `src/ServerScriptService/*.server.luau`: Scripts
- `src/StarterPlayerScripts/*.client.luau`: LocalScripts
- `src/StarterGui/*.client.luau`: LocalScripts (menu, HUD)
- `src/ReplicatedFirst/*.client.luau`: LocalScripts that run before anything else (join cover)
- `src/ReplicatedStorage/Glitchless.rbxmx`: third-party Glitchless telemetry SDK (do not edit)

Every service in the project file has `$ignoreUnknownInstances: true`, so syncing only
adds or updates the scripts listed here and never deletes anything else in the place.
Because Rojo matches by name, **renaming a script file leaves the old copy in Studio
running**. Likewise a new script created in Studio by hand (not by Rojo) gets a second copy once
Rojo syncs the file, and both run: after adding a script, check Studio has exactly one of it (and that it's Enabled: people sometimes disable a
duplicate instead of deleting it). Delete the old one in Studio by hand if you rename. (That is why
`SpingtinglerFootsteps` keeps its typo.) On 14 Dec 2026 a Rojo connect left two copies each of AxeConfig,
ClassService, ClassConfig, ClassUI, ClassAvatar, SpinetinglerAxe and ClassHUD (identical; the extras were removed).
Again later that day: a second (older) ModClient ran beside the new one (double HUD, keys bound twice), plus
identical extra ModificationConfig and ModService; all removed. After any Rojo connect, scan for duplicate scripts.

## Not in the repo (lives only in the place file)
- `ServerStorage.BruteRig`: the skinned mesh monster (R15, AnimationConstraints,
  14.3 studs, attributes `MeshRig`, `RootToSole`, `CrawlHipHeight`, `HasEyes`, `ClipRig`).
  Its head part is `Head` (renamed from `BruteSkull` on 12 Dec 2026: the skinned head binds to a bone
  named after its part). The block fallback built in BruteAI still calls it `BruteSkull`, so code that
  looks for the monster's head must check `Head` first, then `BruteSkull`. (The death screen looking only
  for `BruteSkull` is why the jumpscare silently stopped playing; it happened twice.) `Head > EyeL / EyeR`
  are marker Attachments (eyes ~1.9 studs apart), `EyeLGlow / EyeRGlow` the neon eyes.
  Since 10 Dec 2026 it is the Blender redesign (huge mouth, tiny glowing eyes; source, textures
  and build scripts in `assets/BruteRedesign/`, model asset 99695449452883). Extra bones: `Jaw`
  in BruteSkull and 3-joint Index/Middle/Thumb fingers. Its animations are Blender clips made for this
  skeleton (`assets/BruteRedesign/source/anim_*.py`, exported to `ReplicatedStorage.BruteClipData`)
  and played by `ReplicatedStorage.BruteClips`: BruteAnimation hands any brute with the `ClipRig`
  attribute to it and skips its old procedural poses (made for the old skeleton). Walk/run/crawl
  cycles advance by the distance the body moves on screen; the crawl blend follows the body's real
  height above the floor. Eyes are in the mesh (`HasEyes` false) + a SurfaceAppearance emissive mask
  on BruteSkull and the `EyeLight` under its `EyeGlow` attachment. Its `RootToSole` (9.708),
  `CrawlHipHeight` (2.86) and Humanoid jump/walk values are copied from BruteRigOld, so BruteAI
  moves, collides, crawls and attacks exactly as the old brute did; the clips expect the root 6.367
  above the soles, so BruteClips shifts the body down by the difference (CLIP_ROOT_HEIGHT /
  CLIP_CRAWL_DROP). Its Humanoid has `AutomaticScalingEnabled` false: on, it rebuilt the root part
  at 0.02 studs when the brute spawned.
  Re-importing: insert the asset, ANCHOR every part before `ScaleTo` (unanchored, the joints keep
  the old spacing and the rig falls apart), then unlink the package.
- `ServerStorage.BruteRigOld` (the previous burnt-flesh brute),
  `ServerStorage.BruteRigPale`, `ServerStorage.OriginalTextures`: old backups, optional.
- `Workspace.MenuCamera`: optional menu camera part.
- `ReplicatedStorage.ToolModels.SalvagedAxe`: the Blender axe (13 Dec 2026; source and bake script in
  `assets/SalvagedAxe/source/build_axe.py`, model asset 136786008370457, maps: axe normal 140501836697248,
  rough 106451599167464, metal 89485147696691; glove normal 74591807222243, rough 116232826389694; colour maps
  are the importer's). Parts: `GripRef` (hand position; Y up the shaft, -Z = edge direction), `AxeBody`,
  `AxeGlow` (Neon LEDs), `ViewHand` + `HandGlow` (first-person glove only). Attributes `ShaftBottom`/`ShaftTop`
  (studs from the grip). Imported GLB arrives 1 m = 1 stud and turned 180 deg about Y: Blender (x, y, z) ->
  part space (-x, z, y); scaled by 1/0.28. Missing -> TombGenerator falls back to the old part-built axe.
- Ore scripts are Studio-only (OreConfig, OreSystem, OreClient...). OreClient plays the "mined" / "depleted" moments through
  SpinetinglerSFX (`orePiece`, `oreDepleted`), falling back to its OreConfig sounds if SFX is missing. Since 13 Dec mining needs the axe:
  `OreConfig.ORES[ore].hits` blows per piece; OreSystem exposes `ServerStorage.OreAxe` (BindableFunction,
  `Invoke("hit", player, deposit)`), fires OreFx `"hit"` (model, ore, userId, progress) and the `oreHit` sound.
- `ServerStorage.CultistRig` and `ServerStorage.CultistPreviewOld`: the cultist (and its Entity Index preview) from before
  21 Dec 2026, kept as backups; nothing uses them. The new one is `ReplicatedStorage.CreatureRigs.Cultist`.
- `ServerStorage.PropModels`: prop meshes the generator clones by name (`prop()`, centred; `floorProp()`, standing); each is
  Model > `body` MeshPart + SurfaceAppearance. All 35 re-sculpted in Blender on 18 Dec 2026 (the old ones: `ServerStorage.RemovedProps`).
  Every visible thing in the tombs and caves is a mesh: no part-built fallbacks, so a missing prop is an error. Not redone
  yet: the Stone Maze's landmarks (well, columns, urn, cave-in), still built from parts.
  Helpers: `chain(m, top, len)`, `mark(...)` (soft floor stains: never use flat discs), `flame(m, wickTip, scale)` (flipbook 108423111233130).
- Sources: `assets/CatacombKit/source` (headless bpy 5.x). `models.py all` sculpts (distance fields) and `bake.py` unwraps and bakes
  colour/normal/roughness; `exp2.py` exports. bake.py refuses an inside-out mesh: the first kit's faces pointed inwards, Roblox hid
  them and everything looked torn. Uploaded models: 128333265152452, 82536845904949, 90395754720268, 90966461781127, door 121102727215116.
  After uploading, wait ~2 minutes before inserting: a texture first requested too early stays blank until it is re-encoded.
- Catacomb kit (18 Dec 2026, the Blender tombs and caves): `ServerScriptService.CatacombKit` (Studio-only ModuleScript, reference copy in `assets/CatacombKit`, that
  TombGenerator and OreSystem REQUIRE: the map can't build without it) clones `ServerStorage.CatacombKit` (wall bays, props, 12 cave
  sections) and uses MaterialVariants `CaveEarth`, `CaveFloor`, `CaveStone`, `TombStone`, `TombFlags`.
  Caves have NO ROOTS (owner's decision). Visible cave earth has no collision; invisible `CaveWall` / `CaveFloorSolid`
  (tag `CaveShell`) are the solid part, and terrain is packed behind them because ore and monsters read it.
  Cave path agents: Demon radius 1.2 / height 5.5 (1.5 found no way through some sections).
  Old versions of the changed scripts: `ServerStorage.RemovedScripts.*_BeforeCatacombKit`.
- A held tool's Handle must never be anchored (coffin loot lies anchored): it froze whoever picked it up by touch. `setupItem` unanchors
  it and turns CanTouch off, so E is the only way to take an item.
- Glass or Reflectance on blood / water turns pale grey in the flashlight: use SmoothPlastic, Reflectance 0.
- SpinetinglerTorchLight keeps each flame's range in its `BaseRange` attribute. Don't move it back into the weak table:
  entries were collected and every torch shrank to nothing.
- `MaterialService`: PBR variants `CatacombAshlarC` (Limestone, the wall stone, StudsPerTile 12),
  `CatacombFloor` (Cobblestone), and the old wall stone `CatacombLimestone` (unused, kept for reference).
- Mesh generation refuses prompts about human remains; "carved stone skull ornaments" and
  "bone ends stacked like logs" get through.
- Game settings: HTTP requests on (Glitchless), teleports allowed.

## How the scripts talk
All RemoteEvents/BindableEvents are created at runtime by the scripts (nothing to make by hand):
`GameStarted`, `FlashlightFlash` (BruteAI), `SpinetinglerSFX`, `DropItem`,
`ServerStorage.PlankBreakSound` (TombGenerator), `ReturnToMenu` (SpinetinglerSession).
`CultistScare` (CultistAI), `Encounter` (EncounterAI), `AdminCommand` (SpinetinglerAdmin: admins by UserId in its CONFIG; the menu is
`SpinetinglerAdminMenu`, key P), `ServerStorage.AdminTeleportToCave` (TombGenerator),
`EntityDiscovered` (EntityIndex, server -> client only: the NEW ENTRY note).
`AxeSwing` (TombGenerator, client -> server, optional hint = the plank hitbox / deposit whose E prompt was
pressed; server rate-limits, stamps `SwingAt`/`SwingN` on the Tool, and resolves the hit itself with
`ReplicatedStorage.AxeConfig.findTarget`). Prompts with an `AxePrompt` attribute ("Chop"/"Mine") are swung at by
`SpinetinglerAxe` (it equips the axe from the backpack if needed); the server no longer chops on prompt Triggered.
`SetCrouch` now takes (crouching, sliding) and sets the character's `Crouching` and `Sliding` attributes.
On your own screen SpinetinglerSprint also sets the PLAYER's `Sliding` and `Crouching` (crouched on your feet, not
sliding) at once, for SpinetinglerAxe's first-person crouch carry / slide brace (AxeConfig.CROUCH_*, SLIDE_*); everyone
else's crouch/slide arm poses (AxeConfig.BODY_CROUCH / BODY_SLIDE) come from their character's attributes.
`AxeBlock` (ServerScriptService.AxeBlock ModuleScript, required by SpinetinglerRevive; client -> server, a boolean:
guard up/down, validated + rate-limited): hold right click / L2 / the BLOCK touch button with the axe out. The server
sets the character's `Blocking`; `AxeBlock.absorb` runs before the Brawler guard on every health drop and puts ONE
blow back if the guard has been up for AxeConfig.BLOCK_RAISE (not DoT, not BLOCK_IGNORES kills, not AllowDeath), then
`BlockedAt` (server time) + BLOCK_COOLDOWN. Clients pose arms/sounds from those attributes. The client sets the
player's own `AxeBlocking` attribute (SpinetinglerSprint: no sprint/slide, BLOCK_WALK_SPEED). The first-person left
glove is ViewHand mirrored along the handle with an EditableMesh at runtime (no asset): EditableMesh vertices are
drawn round the part origin as given (not re-centred), so the mesh is centred before CreateMeshPartAsync.
`playSfx(kind, pos, delay, except)` in TombGenerator skips `except` (the swinger already heard it locally).
Monster state is shared through attributes on the monster model (`State`, `FlashCount`,
`AttackCount`, `BreakCount`, `Crawl`, `TargetUserId`, `Jumpscare`). `Room_1` carries a
`MonsterStart` attribute (centre of the cultist chamber behind it), where the first monster spawns. Lights tagged
`TombFlicker` are flickered client-side by `TorchFlicker`.

## The cave encounter: the Watcher, then the Demon (20 Dec 2026; replaced Dig and the old wandering Demon)
- Every number and sound id: `ReplicatedStorage.EncounterConfig`. Cave rooms 60, 70, 80, 90, 150, 160... once each per run
  (FIRST_ROOM, EVERY). Passing a due room during another encounter (or within REST 12 s of one) makes it wait, not skip.
- `ServerScriptService.EncounterAI`, one state machine, one encounter at a time: Warning (cough 2.1 s, drone 0.5 s) > Observe
  (4 s; the first SETTLE 0.7 s is for stopping) > Released, or Scare (a SNAP of nothing, the lunge, HUSH; EVERYONE in it, never damage) > Grace (5 s) > Chase <> Kill >
  Leaving > Idle. In it = everyone within TOGETHER (1) room of whoever walked in. Judged by the server on movement only
  (MOVE_LIMIT / SPEED_LIMIT); crouching isn't needed (owner's decision, 20 Dec).
  Time to stop, first cough to first judged step: 3.3 s on his first appearance in a run, down to 1.7 s by the 9th (`watcherTiming`; owner's number, 24 Dec: it was 1 s).
- The chase lasts CHASE_SHORT-CHASE_LONG by how far they got in the grace; its speed is whatever closes the gap to LOSE_GAP by then,
  never under SPEED_MIN (39.5; sprint is 38). Kill = `KilledBy = "Demon"` + Health 0 at KILL.strike (downed, revive, spectating as usual).
- Staging (WatcherClient): the server sends floor points every 3 studs down the tunnel both ways ("here"); he appears at the farthest one in sight (up to
  WATCHER_FAR 30), and each time the light blinks out (CLOSER, random times) he is nearer, ending at about 6 studs. FOV closes 75 > 46.
- Sound: `ReplicatedStorage.EncounterSound` plays layered library recordings from EncounterConfig.SOUNDS in its own group `SpinetinglerEncounter` (limiter;
  SpinetinglerVolume leaves it alone) and `hush()` fades `SpinetinglerMaster` (everything else) to 0 for the stare. Scare layers are aligned so all
  peaks land at WATCHER_HIT / KILL.hit: measure with AudioPlayer + AudioAnalyzer (works from execute_luau in Edit) before swapping one. Sounds must be
  held by `EncounterSound.preload()`: a dropped Sound is unloaded again and plays late. `AssetService:SearchAudio` searches the libraries.
- Cave ambience (SpinetinglerAmbience, CAVE_BED / CAVE_SHOTS / MAD*): an unseen man going mad, always behind you, nearer and more often over MAD_TIME 80 s,
  then everything at once and total silence, and again. Quiet on purpose (about 0.01-0.03 heard). The Watcher's cough and whisper are tuned to about
  twice that (cough 0.04) or below it (whisper, about 0.02), so you have to listen for them: keep that ratio if you change either (MAD_LOUD,
  EncounterConfig.SOUNDS). Every FALSE_COUGH 18-40 s the EXACT WatcherCough plays from the exact same place (COUGH_AT) with no Watcher: change one, change both.
- WARNING WORDS (24 Dec 2026): `ReplicatedStorage.WarningText.flicker(text, seconds, wild)` scratches words from strokes (a new letter = a line in GLYPHS) into
  EditableImages broken up into static, drawn at load; a real TV static recording rises while they show and is cut dead after (own SoundGroup `WarningStatic`: the Watcher hushes the rest).
  Not CanvasGroup: Studio screenshots ignore its transparency, so it can't be checked. `WarningClient` shows RUN AWAY while you can SEE a creature in its wind-up (`ABOUT_TO`: tag, attribute, values): Brute, Demon, Mimic,
  Dormeur, Cultist (`Waking`), WallCrawler (`WarnAt`), Asper (tag and `Clip` set on the client's own rig). A new creature = a tag, an attribute, a line there. The Fright and the
  Host have no wind-up. WatcherClient shows DONT MOVE (`wild`) itself, from the black until he has gone or somebody moves.
- After a pass WatcherClient eases everything back over FADE 5.5 s by itself and ignores the server's "end" meanwhile.
- Remote `Encounter` (server -> client only): "warning" | "here" | "pass" | "scare" | "kill" | "end". Player attribute `Adrenaline` (server time until which
  stamina doesn't drain; SpinetinglerSprint also refills it when set). `workspace.Demon` (tag `Demon`) is one invisible `Root` part with State, T0,
  Target, Victim; `DemonClient` draws the creature there. `WatcherClient` draws each player their own Watcher.
- THE ROOF BUG: the old Demon asked "what's below me?" of everything, hit the TOP of the roof's collision, called it floor and stepped up onto it.
  `ServerScriptService.CaveNav` only ever accepts `CaveFloorSolid` as ground and follows `CatacombKit.tunnelRoute` (the known middle line of each
  section). Anything new that hunts in the caves should move with CaveNav, not with its own raycasts.
- Creatures: one skinned MeshPart each in `ReplicatedStorage.CreatureRigs` (place only; models Watcher 113911958047185, Demon 94144505050260), posed every
  frame by `CreatureRig` from `WatcherClipData` / `DemonClipData` (generated: don't edit by hand). Sources, sounds, README: `assets/WatcherDemon`.
  Their SurfaceAppearance Color is tinted down in the place (the flashlight bleached them white).
- Testing (Studio only): `ServerStorage.EncounterDebug:Invoke("start", player) | ("state") | ("stop")`. `StudioTestService:ExecuteMultiplayerTestAsync(2, {})`
  from execute_luau (in a task.spawn) starts a server + 2 clients that list_roblox_studios then shows; end it with `EndTest` on the server.
  Playtests SAVE the real profile: set `SpinetinglerProgress.Enabled = false` on the server first.

## Singing Cultist (catacombs)
- Remade in Blender on 21 Dec 2026 (sources, asset ids and rebuild steps: `assets/SingingCultist/README.md`). The server moves an invisible
  anchored Root (`CultistModel.build`) with PivotTo and sets attributes (`State`, `T0`, `Pose`, `Moving`, `Stone`); `CultistClient` draws
  `ReplicatedStorage.CreatureRigs.Cultist` there with `CreatureRig` and the generated `CultistClipData` (about 2k characters under
  Roblox's script limit: a new clip means sampling an old one less often). It faces -Z.
- The jaw follows the hymn's real loudness (`Chant.PlaybackLoudness`), so changing CHANT_SOUND keeps it in time.
- `CreatureRig` is shared with the Watcher and the Demon: test the cave encounter after changing it.
- Admin menu: "Teleport to the cultist" (`ServerStorage.AdminCultist`, made by CultistAI: the cultist standing now, or the room
  the next statue will be in). Puts you 10 studs in front of it, still stone; the menu turns your camera to it.
- Statue / awake is a swap of SurfaceAppearances (the rig's `Stone` folder). Their Color tints keep the flashlight from bleaching it.
- One statue per catacomb stretch (rooms 110-140, 210-240...), weeping angel. Sets `ServerStorage` attribute `CultistActive` while hunting
  (BruteAI then chases at 18.9, 3 s grace). It routes with PathfindingService; routes between rooms need the planks' PassThrough
  PathfindingModifier (added by BruteAI and CultistAI).
- Revive markers: SpinetinglerRevive tags them `ReviveMarker`; SpinetinglerReviveMarker draws them.

## Death, revive and the round start
- Health 0 means DOWN, not dead (SpinetinglerRevive + the `SpinetinglerDowned` client): the Dead state
  is disabled on the server and on EVERY client for EVERY character (not just your own: other screens
  used to kill their copy of a downed teammate, who then stayed a body on the floor after the revive), so all agree; you crawl (CRAWL_SPEED 4) with BLEED_OUT
  (60 s), a teammate holds R on the `RevivePrompt` to get you up in the same body (no respawn,
  items kept). Character attributes: `Downed`, `BleedOutAt` (server time), `AllowDeath` (set when it
  really dies: bled out, or nobody can revive them; the client then re-enables Dead). Only then does
  `Died` fire (death screen, spectating, network ownership taken). Never disable Dead on the client
  alone: that was the old desync (dead on the server, walking on its own screen).
- Permanent death (15 Dec 2026): you only stay down while another player ON THEIR FEET still has a medkit
  (`rescuable`; your own never count). Otherwise you die at once. `checkAllDown` (deferred, coalesced, also
  every 1 s) re-checks everyone down whenever Medkits change, someone goes down/up/dies/leaves, so a
  downed player whose last rescue is gone dies then. Death sets the player's `PermaDead` (also set on any
  Died); goDown on a PermaDead player kills at once. The round still only ends when everyone is dead.
- One reviver at a time: the first PromptButtonHoldBegan (with a medkit) owns the revive (`d.reviver`,
  `d.holdAt`); others get ClassNotice "revive_busy". Triggered is accepted only from that reviver after
  REVIVE_TIME - HOLD_SLACK s timed on the server. HoldEnded fires in the SAME frame just before Triggered,
  so its clear is deferred (don't make it immediate, or every revive fails).
- Blood: SpinetinglerRevive fires `ReplicatedStorage.BloodFx` (server -> all clients only) once per case:
  ("hurt", char, seed, damage) at most every HURT_COOLDOWN with DoT summed, ("down", char, seed),
  ("death", char, seed) from Died; a global BLOOD_PER_SECOND budget drops only hurts.
  `StarterPlayerScripts.SpinetinglerBlood` draws it from the seed (same splash on every screen): particle
  bursts (drop/streak/mist), a pool that grows and stays while Downed, splashes raycast onto floor/walls,
  a smear trail while crawling, a bigger varied death with a pool that stays DEATH_POOL_LIFE and a short
  shake for nearby viewers. All parts are local, anchored, CanCollide/CanQuery/CanTouch off, in
  `workspace.BloodFx`, capped (MAX_STAINS, MAX_BURSTS), Debris-cleaned. Textures are uploaded images made
  by `assets/BloodFx/make_textures.py` (greyscale + alpha, tinted crimson in code); sounds are Pro Sound Effects.
- Monster kill scripts (WallCrawlerClient, HorrorDeathScreen, DemonClient) hand the camera
  back when the victim is only `Downed`.
- The brute's death scare (HorrorDeathScreen `bruteScare`, tuned in `SCARE`) is staged on a local clone of
  `ReplicatedStorage.BrutePuppet`, posed by `BruteClips.posePuppet`. It plays when the brute is near OR hit you
  (`BruteHit`) in the last BRUTE_KILL_WINDOW s. While it runs the player attribute `DeathScare` is set: any other
  client scare holding the camera (FrightClient does) must let go and not hand the camera back. `ReviveAt` / the loading screen's revive-spawn branch are from
  the old respawn revive and are no longer set; harmless, left in place.
- `StarterCharacterScripts.Health` (Studio only) is a custom regen that never heals at 0 HP. Keep it.
- LocalScripts directly in StarterGui re-run on every spawn.
- BruteAI sets `ReplicatedStorage.RoundStartedAt` (server time) when the game starts running. (The
  "RUN. DON'T LET IT CATCH YOU." warning, `SpinetinglerRoundWarning`, was removed on 17 Dec 2026: file and Studio copy.)
- The Brute runs a cycle counted in ROOMS, not seconds (see "Brute cycle" below).
- Studio solo tests: when everyone is dead the round ends after 8 s, so test revives with 2+ players
  (Test tab > Clients and Servers). Holding a revive from execute_luau needs the prompt ON SCREEN for that
  client: aim its camera at the body (RenderStepped) before `InputHoldBegin`, or nothing reaches the server.
  execute_luau calls to different clients run one after another, so schedule simultaneous actions with
  task.spawn waiting for a shared `GetServerTimeNow()` target.
- No menu to go back to (Studio, or the lobby teleport fails): SpinetinglerSession never respawns
  (`LoadCharacter` there was a free revive into the same run, barricades already broken). In Studio
  it sets the player's `RunOver` attribute (SpinetinglerSpectate shows "RUN OVER"); live, a failed
  teleport kicks with a rejoin message. Only SpinetinglerRevive may give a dead player a new body.
- Don't leave an `execute_luau` call waiting in a Client playtest while the game changes the camera
  (e.g. the intro handing it back): Studio's Assistant then forces the camera back to Scriptable,
  which looks like a locked camera and an invisible player. Wait with key/mouse input tools instead.

## The Paris staging area (pre-game, 16 Dec 2026)
- Flow: loading screen -> GameStarted -> BruteAI startGame -> `ServerStorage.PlayIntro` (IntroCutscene) builds
  the street above Room 1 (`ServerScriptService.ParisStreetBuilder`: night alley, Haussmann facades, lamps, cars,
  rubbish, fog, neon Eiffel Tower down the street, the taped-off hole) -> `StagingService.run(area, players)`
  blocks until EVERY player is READY -> the hole opens (tape down, red glow) -> the short cutscene (about 6 s,
  everyone auto-jumps: IntroCutscene `AUTO_JUMP`) -> Room 1.
- `StagingService` (ModuleScript): remote `ReplicatedStorage.StagingAction` (client asks: "class" id, "gear"
  {pathIds}, "ready" bool, "toggleGear" pathId, "toggleReady", "difficulty" tierId; server answers "notice" text). The street's
  ProximityPrompts (ParisStreetBuilder returns them as `area.prompts`, each with `StagingAction`/`StagingValue`
  attributes) go through the same handlers: 5 CLASS LOCKERS (left pavement, `Stations.Locker_<id>`), the GEAR
  BENCH (right pavement, `Rig_<pathId>` trays with an `Led`), the FIELD RADIO (ready) + chalk board (team list).
  Everyone must pick a class on the street (player `StagingPicked`; pressing your own assigned locker
  counts) before READY. StagingClient relabels the prompts/plates/lights per player; SpinetinglerPrompts
  enables prompts in UIState Staging too. Type-checked, rate-limited (ACTION_GAP), class/gear
  locked while ready, ready needs a class. Phase Idle -> Open -> AllReady -> Closed (closes once).
  TIME_LIMIT (300 s) readies anyone AFK; LATE_JOIN_GRACE (45 s) waits for loaders; leavers drop out of the count;
  anyone off the street (fell, new body) is put back. New preparation feature = a HANDLERS entry here + a TABS
  entry in StagingClient.
- Attributes: player `InStaging`, `StagingReady`, `StagingPicked` (and `InIntro` the whole time, so the tomb/monsters ignore them);
  ReplicatedStorage `StagingState` ("Open"/"AllReady"), `StagingEndsAt`, `StagingTotal`, `StagingReadyCount`;
  Lighting `StagingAir` (client, while the night air is up).
- Difficulty (no vote, since 17 Dec 2026): HANDLERS.difficulty -> `DifficultyService.pick`, HOST ONLY (others get the
  notice "ONLY THE HOST ... PICKS THE DIFFICULTY"; allowed while you're READY, until AllReady). `DifficultyService.lock()`
  runs on AllReady next to `ClassService.lock()` (IntroCutscene calls it again, a no-op, in case the street broke).
  The chalk board (`FieldRadio > Board > Sign`) has Row1-6 (team), `Difficulty` (tier name in its colour) and `Host`
  lines, filled by StagingClient. See "Difficulty" below.
- Class = `ClassService.choose` (one player per class; `ClassService.lock()` on AllReady). Gear = the
  modification loadout (owned paths only, MAX_EQUIPPED), saved with `PlayerProfile` and applied by
  `ModService.reload`.
- `StagingClient` (LocalScript): UIState Staging, night air (lifts the tomb's FogEnd 90 and TombGrade/TombFocus,
  puts them back the moment the street closes; IntroCutsceneClient waits for `StagingAir` to clear before saving
  the lighting), sounds, PREPARATION menu (TAB / Select: CLASS, GEAR, DIFFICULTY tabs; starts CLOSED; while open the
  camera is Scriptable and controls disabled, because a free cursor in LockFirstPerson dragged the view
  around), TEAM bar with READY (Y on a pad; its status line shows the host's pick / the locked difficulty).
  The flashlight is off while UIState is Staging (SpinetinglerFlashlight).
- Roblox class name gotcha: it's `EqualizerSoundEffect` (not EqualizerEffect); a wrong class name kills the screen.

## The story: Harrow & Vale (26 Dec 2026)
- The players are recovery crew 14 for a London auction house that secretly sells what lies under Paris; the quota is what buyers already paid.
  Client LOT 0 wants the five faces woken and the well opened, and is what's at the bottom of it. Crew 13 worked that out in their notes.
- ALL WORDS are in `ReplicatedStorage.StoryConfig` (company, notices, lift/results messages, crew 13's NOTES by room), except the cutscene's lines, in SHOTS
  at the top of `ReplicatedStorage.StoryCutscene` (camera, words, sounds per shot).
- The cutscene plays on each client under StagingClient's black before the headquarters show; skip = button / SPACE / B, each player for themselves. Sets are built
  at ORIGIN, far from everything, and removed after. Its tomb and cave meshes come from `ReplicatedStorage.StoryKit`, cloned at server start by `StoryKit` (Script).
- Owner's rules: no monster is ever seen in it (the old Brute shot looked bad; now the candles go out one by one), and it must be obvious it's the Paris catacombs.
- `ServerScriptService.CompanyMark`: `.on(model, cf, w, h)` stencils PROPERTY OF HARROW & VALE on whatever surface is in front of cf (waits until the model is in the
  Workspace), `.at` puts it exactly at cf. Headquarters collision boxes of turned crates are turned the other way from the crates you see: use `.at` there.
- Crew 13's pages: `ExpeditionProps` puts them down, `CrewNoteClient` shows them (prompt attribute `CrewNote`).
- To look at a set: on the Client, `require(ReplicatedStorage.StoryCutscene).build(folder)`, then aim the camera at it. If all 3D is grey, Studio's viewport stopped drawing: restart the playtest.

## Difficulty (17 Dec 2026)
- THE RAMP (26 Dec 2026): `DifficultyConfig.RAMP` multiplies the tier's spawn, damage, speed and detection: gentle until the first lift, worse after every lift the team
  carries on from (`QuotaStreak`), up to a max. Already inside `DifficultyConfig.mult`: never apply it again.
- Five tiers, picked by the HOST (whoever started the lobby) on the Paris street: Story, Normal, Hard, Nightmare, Hell.
  Every number is in `ReplicatedStorage.DifficultyConfig` (TIERS: name, blurb, colour, `pips` challenge indicator, `mult`
  table: spawn, damage, staminaMax, staminaRegen, staminaDrain, speed, healing, resources, detection, rewards; plus
  floors/caps MAX_CHANCE, SPEED_CAP 38 = sprint, MIN_SPRINT_SECONDS, MIN_STAMINA_REGEN, MIN_STAMINA_MAX, MAX_REVIVE_HEALTH).
- Host hand-off: the lobby's LobbyServer (START) writes MemoryStore hash map `SpinetinglerHosts_v1`, key = each member's
  UserId, `{ host = hostUserId, at }`, TTL 15 min, before TeleportAsync (teleport data can be faked). In the game
  `ServerScriptService.DifficultyService` reads every joiner's entry; host = the present player most entries name, else
  whoever has been in the server longest (Studio, solo joins); passes on the same way if the host leaves.
- DifficultyService holds the host's pick (`pick(player, id)`, host only; nobody picks = Normal) and the lock (once, never
  changes after). Publishes ReplicatedStorage `Difficulty` (the locked tier id; not set = Normal), `DifficultyLocked`,
  `DifficultyPick` (the pick so far), `DifficultyHost` (UserId), `DifficultyHostName`. The DIFFICULTY tab: only the
  host's cards are pressable; everyone sees the pick, each tier's REWARDS and the host's name.
- Rewards (`mult.rewards`: Story 0.75, Normal 1, Hard 1.3, Nightmare 1.7, Hell 2.2): XP on death x this
  (`DifficultyConfig.xp` in SpinetinglerProgress; RunResults shows "HELL - XP x2.2"). Ore money: Studio-only OreSystem
  passes `DifficultyConfig.oreValue()` (= rewards / resources, so fewer pieces x higher value = rewards overall) to
  `Economy.deposit(plr, bag, valueMult)`, which adds the difference to the profile's `oreBonus`; `Economy.sell` pays it
  with the sale (never below 0) and clears it. OreClient's sale value includes it (pushState sends `bonus`).
- Systems read it ONLY through the DifficultyConfig helpers (`chance`, `wait`, `rooms`, `stay`, `damage`, `speed`,
  `range`, `heal`, `lootChance`, `count`, `stamina`), at the moment of use, never cached: nothing stacks on respawn or
  per room, and anything read before the lock is Normal. (Rooms/ore built before the lock, rooms 1-6 or so, are Normal.)
- Where each multiplier acts:
  spawn: BruteAI reappear chance / rooms underground (fewer) / chase rooms (more); FrightAI per-room chance; CultistAI
  hunt grace + return time (still one statue per stretch); the cave encounter isn't scaled (fixed rooms); WallCrawlerAI attack gaps, first delay, per-player cooldown; MimicAI spawn delay + throw gaps (still
  MAX_REVEALS).
  damage: scaled ONCE, by each monster where it hits (not in SpinetinglerRevive, so the KilledBy marking stays right):
  Brute, Fright, Mimic limbs, WallCrawler grab, Cultist scare (never downs). Kills meant to kill (Demon,
  Host) still kill. AxeBlock / ModService absorb / Brawler guard see the scaled drop.
  speed: every chase/hunt speed (Brute incl. cultist pace, Cultist, Demon, WallCrawler lurk, Mimic chase); never sped up past 38. detection: Brute hearing + direct range, Fright look range, Cultist
  direct, WallCrawler detect, Mimic reveal/direct.
  stamina: SpinetinglerSprint `applyClassStamina` (after Scout x1.2 and chest +20, re-run on Class/Mod_chest/Difficulty).
  healing: revive health (SpinetinglerRevive) and the Studio-only `StarterCharacterScripts.Health` regen.
  resources: TombGenerator SYRINGE_CHANCE; Studio-only OreSystem pieces per deposit (`count`, never below 1; Miner bonus
  untouched).
- New system: require DifficultyConfig and wrap its number in the matching helper; read DifficultyService only for the
  host/pick/lock. Tested 17 Dec 2026: host pick Hell + lock, bad tiers / post-lock change refused, board, XP 6 -> 13 on
  Hell, Economy sandbox (5 Iron on Hell 240 vs 60; Story x0.54), lobby START writes the host entry; earlier:  Nightmare solo: WallCrawler 72, Mimic limbs 35.2/44.8,
  Mimic chase 15.21, stamina 80 max; Hard: regen 0.9/s, revive 45 HP, Scout 108, Brawler guard intact.

## The run: coffins, chutes, lifts, quota (18 Dec 2026; replaced the boreholes and the 3-dive loop)
- Rooms (since 26 Dec 2026: a lift after every TWO biomes, owner's request): tombs 1-49, caves 50-99, **LIFT 100**, tombs 101-149, caves 150-199,
  **LIFT 200**, maze 201, tombs 202-249, **LIFT 250**, Layer 2: Entrance 251, one tomb room 252 (the team lands there), caves 253-299, **LIFT 300**, then every 100. All of it comes from `Biomes` (isCave, isCaveEnd, isExtraction, stretch).
  A RUN = one server from the street to the end (no teleports between dives, no MemoryStore quota any more).
- Every number is in `QuotaConfig` (quota share, LOOT, RARITIES, COFFIN, CHUTE, LIFT, SHOP). Ore is in Studio-only OreConfig.
  The quota is COMPUTED: `quotaFor` = share x `expected()` (coffins x pieces x value + ore the satchels can hold) x difficulty,
  so changing loot or ore changes it. Solo Normal, rooms 1-100: 830. (Old, now unused:) a stretch with nothing to earn gets a small quota
  and what is over / carried counts towards it.
- Sales pay FUNDS at once (Economy) and call `QuotaService.earned(plr, amount)`. Surplus carries to the next quota.
  ReplicatedStorage attributes QuotaIndex/Target/Haul/Streak/Lift, DiveResult, AllDeadCountdown, LiftFell; player RunEarned, Extracted.
- `CoffinService`: locked coffins, one every 5-15 TOMB rooms, only in the room's burial alcove (`room.alcove`); on the street one per player, exactly 2
  pieces, owner only (`ReservedFor` on the tools). Exactly 6 blows (`COFFIN.hits`, Hits attribute), remote CoffinFx, tag `Coffin`.
- `ChuteService.build(parent, cf)`: recovery chute every SELL_EVERY (25) rooms + one by each lift. Place (E at the tray), then
  the button. `ChuteService._test[model] = { place, press }`.
- Ore machine: last cave room (`OreStationCF`, dug by buildTunnel). Two steps: drop off, then the button (OreSystem).
- `ElevatorService`: the lift. States Waiting > Closing > Verdict > Ascending > Arrived > Open | Home, or Falling > Crashed.
  Only starts when EVERY living player (downed too) is in the cab for 5 s. Vote (remote LiftVote) 30 s; tie / nobody = lobby.
  The cab never moves: LiftClient rolls `StationKit.Tile` walls past. `Passed` (room attribute) = where strays are put after it.
  No monster may enter (Biomes.ONLY.Extraction).
- `InventoryService`: the 8 slots (`Slot` attribute on each Tool; remote MoveItem). Hotbar (Health+InvUI) and BackpackPage (the B
  screen's second tab; quota bar on both) are views of the same slots. Ore stays in the satchel (24, +6 per GearSatchel tier).
- Back to the lobby (SpinetinglerSession `sendToMenu`): TeleportAsync returning only means it STARTED. It counts as done when the
  player is gone; TeleportInitFailed or TELEPORT_WAIT (20 s) = retry, after TELEPORT_RETRIES a kick with a rejoin message.
  AllDeadCountdown ends at 0 ("RETURNING TO THE LOBBY..."). MAIN MENU stays on screen over the results: never hide it.
- Screens: `StationClient` (coffins, chutes, notice), `LiftClient` (lift, sign), `SpinetinglerDiveReport` (results + vote).
- Not in the repo: `ServerStorage.StationKit` {CoffinStone, CoffinWood, CoffinIron, Lift, Room, Chute, OreKit},
  `ReplicatedStorage.StationKit` {Loot* x10, Tile}. Blender sources + README in `assets/ExtractionOverhaul`. Kit fronts face -Z.
- Uploaded sheets over 1024 px are stored smaller: the icon sheet's cell is 204.8, not 256.
- Testing solo: `AdminTeleportToCave:Invoke(p, 27 / 99 / 100 / 200 / 250)` (or admin menu, key P). Two E prompts near each other: aim the
  camera at the one you want before InputHoldBegin. `LootTools.loot(id, value, cf).Parent = Backpack` makes loot.
  Playtests in Studio use and SAVE the tester's real profile (money, XP).
- Shop (gear bench on the street, StagingService HANDLERS.buy -> `ShopService.buy`, SHOP tab in StagingClient): spends
  via Economy only. Gear tiers saved in profile `gear` and published as GearAxe/GearFlash/GearSatchel (satchel: +6 ore; axe: chop
  power in TombGenerator, fewer ore hits in OreSystem; flash: BruteAI + SpinetinglerFlashlight cooldown). Bought medkits
  also count in `BoughtMedkits`, which ClassService adds back if you change class. Flare/camera call
  `ServerStorage.BruteFlare` (BruteAI: blinds the Brute if chasing, in range, line of sight); battery sets `FlashRefillAt`.
- Le Dormeur: TombGenerator builds bone walls (tag `DormeurNest`, from room NEST_FROM 8, NEST_GAP 10, NEST_CHANCE) with
  grave goods. `DormeurAI` fills each wall's Stir from sprint/walk near it (crouch silent), CreatureNoise and voice
  (`DormeurVoice` remote: the client's own mic PeakLevel via AudioAnalyzer, validated + rate-limited; a cheater can
  only hide themself). At 1 it wakes: an invisible anchored `DormeurRoot` (tag `Dormeur`) hunts the loudest player for
  HUNT_TIME, LEASH from the wall; a catch = KilledBy "Dormeur" + Health 0 (downed). `DormeurClient` breathes the walls
  and draws `DormeurModel` (part-built centipede, BulkMoveTo). Luau gotcha that broke the hunt: `a and f()` keeps only
  f's FIRST return value (use `select`). Entity Index entry `Dormeur` (CASE 09); preview baked into EntityModels in
  Studio from `DormeurModel.rest()`, also baked into the lobby's EntityModels
  (17 Dec 2026).
- Studio-only edits (not in the repo): OreConfig (budget, expectedInRoom, capacity), OreSystem (caves only, machine, `"worth"`),
  OreHUD, OreStorage (SATCHEL / BACKPACK tabs).

## Horror UI
- `ReplicatedStorage.HorrorUI` (ModuleScript): palette (`Colors`), fonts (Oswald, SpecialElite,
  RobotoMono), uploaded textures (grain 92290643447953, scratches 115715235297516, scanlines
  132497009299672, interference 81813919336646), hover/click sounds and helpers (`panel`, `stroke`,
  `brackets`, `texture`, `autoScale`, `glitch`). Every UI script takes its look from it: change the
  look there. Sharp corners only (no UICorner), thin red borders, no neon.
- Settings (lobby title screen > SETTINGS) are player attributes: `HUI_Overlay` (1/0.5/0),
  `HUI_Grain`, `HUI_Music` (1/0.5/0); read them with `HorrorUI.getSetting`. `setSetting` also
  stores them as teleport settings, so they carry from the lobby into the game.
- `ReplicatedStorage.UIState` (client): which screen the player is on, in the LocalPlayer's `UIState`
  attribute: Loading, Staging, Cutscene, Transition, InGame, Dead, Reviving. Gameplay HUD (hotbar/health,
  stamina, flash meter, crosshair, prompts, exit/revive markers, round warning, admin button) shows
  only when `UIState.gameplay()` (= InGame); new HUD scripts must check it too, never the
  existence of `SpinetinglerMenu`. Set by `ReplicatedFirst.SpinetinglerJoinCover` (Loading, black
  from the first frame), the loading screen (Loading/Transition/InGame, Dead on Died, Reviving on a
  revive spawn), StagingClient (Staging, on the Paris street) and IntroCutsceneClient (Cutscene, then
  Transition, InGame once the black lifts).
- Bodies spawn on `Workspace.Baseplate` (no SpawnLocation; the tomb is far below) and TombGenerator
  moves them down a frame later: the loading screen only counts a floor inside `TombRooms` as
  ready, and only goes once the intro's `SpinetinglerIntro` black screen exists.
- `SpinetinglerGlitch` is now the faint red proximity overlay (tint, dark edges, scanlines, pulse when
  very close), tuned in its CONFIG; it never blocks the view.
- Overall volume (17 Dec 2026): `StarterPlayerScripts.SpinetinglerVolume` puts every Sound with no SoundGroup into
  `SoundService.SpinetinglerMaster` (MASTER 0.45, a CompressorSoundEffect on it) and any sound set to LOUD_AT (2) or louder,
  i.e. the jumpscares, into `SpinetinglerLoud` inside it (x0.4 more). It moves `SpinetinglerSFXRoom` inside the master
  too, so find that group with `SoundService:FindFirstChild("SpinetinglerSFXRoom", true)`. Sounds in any other group are
  left alone. Tune loudness there, not in each script.
- `SpinetinglerSFX`: layers may hold `ids` pools (random take, never the same twice running); every sound plays in the
  `SpinetinglerSFXRoom` SoundGroup (catacomb reverb, ROOM) and is muffled/delayed by distance and walls (DISTANCE).
- `SpinetinglerPrompts` draws every ProximityPrompt (Style set to Custom on the client), touch included.
- The menu and HUD (StarterGui) destroy any old copy of their ScreenGui first, since they re-run on
  every spawn. Menu panels close with B / Backspace (Escape also opens Roblox's menu).
- HUD controls: 1-4 / click / tap equip, Backspace (R3 on a controller, DROP on a phone) drops, L1/R1 (LB/RB) cycle items.
- Phones and controllers (16 Dec 2026): every action has all three. Phone buttons come from
  `ReplicatedStorage.TouchControls` (a 3x3 grid at the top right, above the HUD; `SLOTS` there; shown only
  while `UserInputService.PreferredInput` is Touch and UIState is InGame): FLASH, SPRINT (toggle), CROUCH
  (hold), MOD 1/2, BLOCK (axe out), DROP (holding something). New phone actions: `TouchControls.add(...)`
  from the feature's own script. Controller map: A jump, B crouch / back, X prompts, Y flash (READY on the
  street), L1/R1 cycle, L2 block, R2 swing, L3 sprint, R3 drop, D-pad up Entity Index, down satchel,
  left/right modification abilities (ignored while a menu has GuiService.SelectedObject), Select the street's
  PREPARATION menu (selection goes onto its tabs; B closes and clears it). Labels follow PreferredInput.
  Spectating also looks around with the right stick / a finger drag.
  Studio testing: the Device Simulator sets PreferredInput to Touch on a phone; its mouse clicks land at
  scaled x positions (and can't reach the far right), and an Xbox preset doesn't switch PreferredInput.
- Cursor: `SpinetinglerCrosshair` alone decides cursor or dot in the game. A visible `Modal` button frees the mouse but `MouseBehavior`
  still reads LockCenter, so it looks for Modal buttons on screen: a new menu only needs one (like OreStorage's) to get its cursor.
- Studio screenshots ignore CanvasGroup GroupTransparency (faded HUD/stamina still show in them).

## Stone Maze (room 201) and the Wall Crawler
- `ReplicatedStorage.Biomes` sets the maze room (MAZE_FROM/MAZE_TO, both 201) and which monsters each
  biome allows. Every monster script asks `Biomes.allows("<Name>", room)` (BruteAI, CultistAI, FrightAI;
  EncounterAI only runs in cave rooms). New monsters must do the same.
- TombGenerator builds room 201 (spec kind "maze") as ONE big room, MAZE_SIZE x MAZE_SIZE normal rooms
  (3.6 = 324 x 324 studs since 19 Dec 2026, MAZE_CELLS 15 x 15 corridors, pitch 21.07, ~18 studs clear: four abreast;
  walls MAZE_WALL_T 3, MAZE_H 36 high, its own ceiling; the rest of the tombs keep H = 26).
- Its look is the Blender stone kit `ServerStorage.MazeKit` (assets/MazeKit, README there): every wall is still an
  INVISIBLE solid block tagged `MazeWall` (players, WallCrawlerAI, Mimic sight/paths all use those), dressed with kit
  panels (no collide, no query), solid square piers (`MazePier`) at grid points, arches (MAZE_ARCH_CHANCE), iron oil
  sconces (flame + shadowed PointLight), roots, rings, tablets, rubble, timber shoring, kit landmarks with invisible
  `MazeSolid` collision. Floor/ceiling use MaterialVariants MazeFlagstone(Damp) / MazeCeilingStone (part Color tints
  them: a dark Color = black floor). Without the kit folder the blocks show as the old brick. `carveMaze` draws it and
  redraws (up to 30 tries) until the way through is MAZE_PATH_MIN-MAX x the straight distance with no straight run
  longer than MAZE_MAX_STRAIGHT: a backtracker maze, then open places (`blocks`): MAZE_HALLS 3x3 halls and
  MAZE_CHAMBERS 2x2 chambers spread along the way through, MAZE_OPENINGS plain 2x2 open areas (wide junctions,
  never in a `tight` zone), short dead-end spurs filled in (dead cells are walled-off, unwalkable), some dead ends
  braided into loops, and a last pass that joins any cut-off cell back on (or marks it dead). Landmarks: chambers
  get a well / fallen column / urn, halls a pillared crypt (pillars on the inner grid points) or a cave-in under a
  flickering bulb. Anything solid in a hall stands on grid points, never on a cell centre (the Mimic walks to those).
- Zones (`mazeZones`, MAZE_ZONES Voronoi patches with noisy borders, way in always "Intact"): look per zone in
  `MAZE_ZONE_LOOKS` (walls = kit panel names, tint, lamps; Intact = ashlar + oil lamps; Cracked = cracked panels,
  rubble; Damp = mossy, slick flagstone overlay, no light, tight; Rooted (was Concrete) = roots, timber props). The
  pipes, cables and bare bulbs are gone (old text below about them is history). Wall runs split where the zone changes (pieces butt end to end).
  Zone floors are non-collide `ZoneFloor` overlays 0.1 thick (Slate, tinted) on top of the Slate Floor; pipes, cables,
  shoring and puddles are non-collide decoration (CanQuery off), so nothing to snag on and raycasts ignore them.
  Bulbs (`mazeLamp`, Shadows on so they don't light the next corridor) tagged `TombFlicker` with the `Electric`
  attribute stutter on/off in SpinetinglerTorchLight instead of the flame flicker.
- The room carries `MazeOpen` (G*G string of "1"/"0",
  index (j-1)*G+i: walkable cell or not), `MazeCells` and `MazePitch` for monsters. Room 199 is forced to exit
  north so the block can't overlap earlier rooms (the path never heads south). The way in lines up with
  200's doorway (the lift); the way out is a plain, unmarked gap in the far wall, and room 202 (a tomb)
  is placed on it through the room entry's `nextC`. Big rooms carry `half` (room table) and `Half`/`Center`
  attributes; `clearItemsIn`/`roomIndexAt` use them. The maze has no `ExitPos`, so
  SpinetinglerExitMarker shows nothing there (it also hides itself whenever the room's `Biome` is "Maze").
  Players get `Biome` too. No planks or syringes there. Every wall (inner, shell, seal) is tagged
  `MazeWall`; every zone uses the same MaterialService `MazeStoneBrick` on Brick (only the colour changes: other
  materials, or flat plates for holes/cracks/patches on the brick, looked pasted on: wall damage is decal stains only), and the floor is plain Slate (no cobbles).
- `WallCrawlerAI` (server) picks a fresh wall spot per attack (weighted toward walls AHEAD of the
  player), sweeps the hand out and catches the first player it touches, damages exactly 45 once, and
  only fires `WallCrawlerEvent` (all) / `WallCrawlerScare` (victim); it never reads client input.
  `workspace.WallCrawler` carries `State` and `Lurk`. `WallCrawlerModel` builds the arm and the scare
  face from parts (face ovals are Blocks with a Sphere SpecialMesh: Ball parts can't be stretched).
  `WallCrawlerClient` animates the arm and runs the victim's scare (face out of the hole, screams).
  Admin menu: "Teleport to the stone maze".
- Studio's screen capture does not draw BillboardGuis (check them by reading properties).

## The Mimic (Stone Maze only)
- `MimicAI` (server), `MimicModel` (ReplicatedStorage: builds the skeleton from parts, `LIMB_ORDER`,
  `limbParts`), `MimicClient` (StarterPlayerScripts: poses, sounds, reveal FX, flying limbs). Allowed by
  `Biomes` (`ONLY.Maze` lists Mimic). One at a time; `MAX_REVEALS` per maze.
- Disguise: `Players:CreateHumanoidModelFromDescription` of a random player (Studio test players have no
  account, so it falls back to `GetAppliedDescription`), scripts/tools stripped, no name/health display,
  default R15 walk/run/idle played by the server. Wanders cells from `MazeOpen` with PathfindingService,
  never near the player it copies; stuck or out of the maze = moved somewhere out of sight.
- Reveal: first living, non-downed player within REVEAL_RANGE with line of sight; locks on for good.
  The disguise is destroyed and the skeleton (`workspace.Mimic`, tag `Mimic`, `Form` = "True") put in its
  place. Chase stops at KEEP_DISTANCE while it still has limbs (it throws, never grabs).
- Throws: the server simulates each limb (raycast steps, stops at walls, THROW_RANGE, first player within
  HIT_RADIUS only, `DamageTaken` scales it, `KilledBy = "Mimic"` if it downs them). Clients only draw it
  from `MimicEvent` (Reveal/WindUp/Throw/Land, server -> clients only). After the last limb: Stumble,
  Collapse, Dead, Fade, removed. Target gone/downed/out of the maze: Lost, then it falls apart.
- Model attributes: `Form`, `Action`, `T0`, `Limbs`, `WindLimb`/`WindTime`, `TargetUserId`.
- Admin menu: "Spawn the Mimic (maze)" (`ServerStorage.AdminSpawnMimic:Invoke(player)`, made by MimicAI).

## Layer 2: Entrance (the Deep Catacombs in the code; room 251 since 26 Dec 2026)
- **The mansion and the Sakasama were removed on 24 Dec 2026 (owner's request)** from the place and `src/`; Layer 2 took their place and everything after moved up a room.
  Last versions: commit 288d717, place version 398; Blender sources still in `assets/MansionKit`, `assets/SakasamaRedesign`. The `Hiding` checks left in other scripts are harmless: nothing sets it now.
- Players see "LAYER 2: ENTRANCE" (the lift title, `RoomType`, the Entity Index): this is the first part of Layer 2.
- `Biomes.DEEP_AT` = 251, right behind the third lift (250; the room before it must always be a lift); 252 is a tomb room, caves from 253. **No entity but Asper may be in it (owner's decision)**:
  `ONLY.Catacombs = { Asper = true }`. The tombs below it start 175 studs down (`DeepCatacombs.BELOW`) so not even the Brute's heartbeat (160) carries up.
  BruteAI does nothing at rooms 251-254: overdue, it used to burst out on whoever climbed down first.
- One seed, no stored map. `DeepLayout` (pure maths: junctions, passages, walls, floor heights, `surface()`) and `DeepDress` (what stands where)
  give the same answer on the server and every screen. The server builds only invisible collision round players; `DeepClient` draws the meshes
  (`ReplicatedStorage.DeepKit`, place file only) and pools them. Change either module and both sides change: never fork them.
- Every junction has a parent one step nearer the start, so any spot can be walked back from. 90 junctions out (about 4,700 studs) it ends in falls.
- State = ReplicatedStorage attributes, so late joiners are in step: DeepSeed, DeepOrigin, DeepFaces ("01001"), DeepFaceAt, DeepEndsAt, DeepOpenAt, DeepSealed.
  Clients send nothing: each real face has a server-made ProximityPrompt (`FaceTouch`, gone once awake); the server decides who is down the well.
- FACE_SPOTS (12) faces to find, any FACES (5) will do; DeepFaces has one digit per spot. Once five are awake the other prompts are destroyed.
- SHOW_AFTER 600 s after the first player gets down, the nearest sleeping face is marked for everyone, then one more every SHOW_EVERY 360 s (attribute `DeepShown`, a digit per spot).
- Fifth face -> COUNTDOWN 600 s -> the capped well in the first chamber breaks open. Arrows cut in the walls always point back to it.
- Down the well (23 Dec 2026): whoever goes in first is held under the shaft (`DeepWaiting`) and spectates until everybody alive in Layer 2 is in (downed players count until
  they're up or dead; someone still in another room doesn't), then all go together (since 24 Dec: up to the headquarters first, see below). Solo: at once. Only `DeepWaiting`, dead or extracted players may use
  `SpectateTarget` (server streams the map round whoever they watch) and MAIN MENU. Who's alive = the server's `Alive` attribute (SpinetinglerSession), never the body.
- Every room needs solid rock overhead in DeepDress: the bell chamber (Fontis) had none and you could jump out over the walls. Check a new room by casting upwards from all over it.
- Fossils are ordinary loot (`QuotaConfig` kind "Quarry Fossil", `only = true` keeps them out of coffins).
- The lift: ElevatorService state `Descending` + attribute `Deep`, LiftClient moves the shaft, DeepClient shows the title.
- Sources, ids, what's real and what's invented: `assets/DeepCatacombs/README.md`. Testing: admin menu, or
  `ServerStorage.AdminDeep:Invoke(player, "face" | "all" | "show" | "hurry" | "well" | "stats")`.

- **Sound down here is real recordings only, never made or text-to-speech (owner's rule, 23 Dec 2026).** `DeepSound` plays them with the new Audio API in its
  own interaction group "Deep" with acoustic simulation (the server's solid rock blocks and echoes them: about 8 dB quieter through a wall, measured).
  `DeepTakes` = where each recording really starts and ends and how loud it is, so "level" means the same for every take. A new sound needs a line there
  (measure with `AudioPlayer:GetWaveformAsync`, 1 s at a time: it returns 8,192 samples at most). Quiet is the design: mean about 0.005.
- Light: `DeepConfig.AIR` and `TORCH` (shares of the normal torch). `TorchShare` on the player = what's left of it while something dims it.
- The small worn carvings (`CARVINGS`) are off (0): people took them for real faces, and they clipped into the walls.
- SpingtinglerFootsteps deletes every sound made inside a character except its own and AudioEmitters in the group "Deep" (it ate the water steps once).
- THE STONE IS ONE PIECE (owner's rule, 23 Dec 2026). Walls are pairs (`WallCut1`, `WallCut2`...) that run on into each other for ever, floors and roofs
  repeat every 12 studs (`assets/DeepCatacombs/source/tiles.py`). DeepDress lays them IN ORDER, starting from each passage's middle, never stretched past
  what fits, turned, shuffled, overlapped or mixed with a second "wet" set. One kind of wall per district (`styleAt` in DeepLayout). Loose stone, faces and
  plaques share the palette (`retexture.py`). Keep the tiles' RenderFidelity Precise: a simplified edge no longer meets its neighbour.
- CORNERS (`corners.py`: Quoin, Pier, Lintel, wearing DeepStone). Two raw wall edges may never meet in the open: every corner that stands out into the hollow
  gets a Quoin, every mouth a Lintel, a bend in a passage a Quoin on its inner side, and a stretch under 4.6 studs a Pier (a squeezed tile looks smeared).
  Walls stand UPRIGHT from `DeepLayout:reach()` (one base for the whole passage): tilting them with the floor opened a wedge wherever the slope changed.
  Tiles carry their own normals at the rim and DeepStone must really repeat (`retexture.plain`), or every join shows as a line in the torch.
- The torch (SpinetinglerFlashlight, whole game): `FlashlightBounce` was a copy of the torch WITH its lamps, a phantom second torch that jumped about where
  the beam landed. It is only a dim PointLight now; what the beam aims at, its brightness and the bounce are eased.

## Back to the headquarters after the well (24 Dec 2026, owner's request)
- **No hoists**: the friend's extraction hoists (leave from any room) were removed; you can only leave at a lift or here. The model is in `ServerStorage.RemovedProps.PropHoist`, the code in commit dc083c3.
- Everybody alive down the well > TombGenerator's descend puts them in 252 > `ServerStorage.PlayReturn` (IntroCutscene) > a SECOND headquarters 600 studs above Layer 2 (built when
  the well opens, removed after) > READY = the jump into 252, or LEAVE FOR THE LOBBY = `ExtractionService.goHome` (paid like the lift's RETURN HOME, body removed, lobby after PAID_WAIT).
- Same StagingService, phase Closed > Open once more (`again`): class, difficulty, equipment and quota stay as they are; no second coffin. ReplicatedStorage `StagingAgain` = it's this one.
- Downed in the well: back on their feet up there (SpinetinglerRevive, on InStaging). The dead stay dead and spectate. If anything breaks they simply carry on in 252.
- Playtest it with test players (StudioTestService): leaving really pays the profile.

- AT EVERY LIFT TOO (29 Dec 2026, owner's request): CONTINUE RUN takes the whole team back to a headquarters 600 studs above the lift (`ElevatorService.backToHeadquarters` >
  PlayReturn with a third argument), THE DEAD INCLUDED, and READY drops them back into the cab; then the gates open (or it goes down to Layer 2). Lift state `Returned`, StagingAgain = "lift".
  The dead get a new body (`newBody`: clears `PermaDead`, sets `Respawned` so SpinetinglerProgress doesn't pay XP twice for the same rooms); their loading screen sends them up when it finishes,
  and `StagingService.expect` holds the start for them. What they dropped stays where they died. Everybody is at full health afterwards. RETURN HOME is unchanged.
- STUDIO AND THE REPO HAD DRIFTED APART on 29 Dec 2026: Studio lacked the 26 Dec work (story, Priest, a lift every two biomes) and had scripts the repo hasn't (BruteMoves, BrutePortal, AsperMotion,
  AsperFlee, ScareStage...). This change was patched into both separately. Until they're merged, don't connect Rojo or copy whole files either way: it would wipe one side's work.

## Asper (Layer 2, 23 Dec 2026)
- A creature's texture loads only once it's drawn (white until then): AsperClient draws Observer and Asper all but see-through on arrival (`Warming`).
- Observers are 1.5 x their model (`RigScale` on the rig, OBSERVER.SIZE in AsperConfig: keep them equal), mostly come up before your eyes (AHEAD, SOLO_AHEAD),
  have faint eyes (CreatureRig EYES) and clear their throat if you haven't noticed them (`Notice`, a real recording).
- Observers come out only while you stand or walk (CALM_SPEED, CALM_TIME) and wait up to 3 s for you to look before they go. A Wedge goes feet first into
  whatever its feet are braced on (`footing`: a wall or the roof); the others fold into the floor or slip back round their corner.
- Observers: seventeen kinds, never one of the last FRESH 4 again (KINDS, EARLY, HOLD in AsperConfig; `AsperObservers` has a KIND entry for each; Peek leans round a corner, Behind hides behind something; both go sooner if stared at). One that finds no spot of its kind in 4 s
  takes any other. OBSERVER.RANGE 40 = as far as the torch shows one (checked on screen); darker air or torch means a shorter RANGE, or unseen ones count.
  The note ("Stay together, and travel in straight lines", `AsperConfig.NOTE`, `DeepNote`) is the ONE thing of his that is shared:
  an ordinary object in the room, first to pick it up has it. The television static (`STATIC`) plays only during visions.
- WATCHED (own minions only) > INSANE at the 8th sighting (`AsperMad`, 0.8 speed; he shows himself, then visions) > ENRAGED for everybody
  (ONLY once five faces are awake: owner's rule, 23 Dec 2026. Until then nothing of his ever touches or hurts anyone, however insane they are). Every number, line and sound: `ReplicatedStorage.AsperConfig`.
- Owner's rules (23 Dec 2026, `AsperStalk`, self-tested in Studio): the same EIGHT for everybody, solo, alone or in a group; a group never stops them. Alone (others are
  on their feet down here and none within GROUP_RANGE) only makes them more FREQUENT (ALONE_GAP). The only one down here counts as a group (GAP).
- ONE ASPER: the server's `S.body`. Only the insane are sent him; enraged he goes to every screen in the game (spectators too) and whatever private vision was on is cut off.
- PRIVATE: observers, visions and the first manifestation go to one client only. Asper is no instance on the server (`AsperBody` is numbers):
  positions go by `AsperAt` only to players who can perceive him. Keep it that way: anything put in Workspace is seen by all.
- `AsperAI` (progression, calm phase, sightings checked) > `AsperHunt` (enraged state machine, grabs) > `AsperBody` (floor, walls, roof) > `DeepPath` (routes on
  DeepLayout). `AsperClient` draws, `AsperVisions` is one function per vision, `AsperSound` plays stretches of packed files.
- Kill = `KilledBy = "Asper"` + Health 0 at the clip's hit; in BLOCK_IGNORES (AxeConfig, ModService) and guardIgnores (ClassConfig): no guard stops it.
  Down, dead or gone clears `AsperMad`; a revived player stays counted as insane but isn't slowed.
- Variety (23 Dec 2026): `AsperTricks` (small things done to you with nobody there: TRICK), arrivals before a vision (VISION.ARRIVALS, `COMES` in AsperClient),
  calm WAYS in AsperAI (Stand, Edge, Roof, Wall, Back = follows 7 studs behind till you turn round). `E.startle(0-1)` = camera kick + heartbeat. Anger = AsperConfig.ANGER.
  A new kind/trick/vision = a config entry + one function in its module. `DeepDust` = shared falling dust.
- Observer clips: `cd assets/Asper/source; python3 observer_anim.py draft clips`, then ALWAYS `git checkout -- assets/Asper/textures` (the draft overwrites the real maps).
- The slowdown is worked out every frame in SpinetinglerSprint (`slow`): never set WalkSpeed for it.
- The flashlight bleaches anything pale: hence the graded colour map (`assets/Asper/source/grade.py`).
- DeepLayout.faceCells used to crash on about 1 seed in 41 (all spots near a face taken: Layer 2 wouldn't build). Fixed: it looks further out.
- Testing: `ServerStorage.AsperDebug:Invoke(player, "state" | "observe" kind | "sight" | "haunt" | "vision" kind | "trick" kind | "calm" "Back" ("haunt" first, or he isn't out) | "mad" | "rage" | "clock" seconds (brings the next minion nearer) | "mode" name |
  "near" | "reveal" deadEnd | "surface" name | "note" studs)`. Offline: `assets/Asper/source/rules_test.py <luau>`. Entity Index: `Observer` on a sighting, `Asper` once the manifestation is over or he lets go of you (never while he hunts: the NEW ENTRY note would give him away).

## Brute cycle (BruteAI)
- Progress = the highest `TombRoom` any ready player has reached; it only goes up (backtracking,
  late joiners in room 1, deaths and leavers never wind it back). Every phase ends at a progress room.
- Cycle: GracePeriod (GRACE_ROOMS 10) > Ground/WallEmergence > Chasing (CHASE_ROOMS_MIN-MAX 6-10,
  rolled per cycle) > Despawning (pause, then sinks) > Underground (UNDERGROUND_ROOMS 4) >
  ReappearanceCheck (REAPPEAR_CHANCE 0.3; failed = REAPPEAR_RETRY_ROOMS 4 more underground) >
  emergence (WALL_EMERGE_CHANCE 0.5)... RoundEnded once `AllDeadCountdown` is set or no ready player is left.
- The cycle state is the model's `State` and always `ReplicatedStorage.BruteState` (no model while
  underground), plus `BrutePhaseEndRoom`. What it does inside a chase (Grace/Stare/Chase/Break/Blinded/
  Idle, plus Emerge/Step/Despawn) is the model's `Action`: BruteAnimation, SpinetinglerBruteSounds,
  SpinetinglerGlitch and SpinetinglerGlitchless read `Action`, never `State`.
- Sinking/emerging anchor the root and slide it (the rig's AnimationConstraints are kinematic, so the
  body moves rigidly: no stretching). No attacks, flashes or pathfinding unless the cycle is Chasing.
- Emergence (ground AND wall) only in a room a living, non-downed player is standing in, worked out
  from their body's position against `getRooms()` (`roomAt`); occupied rooms are tried in random
  order. Spots: a grid over the room needing WALL_CLEARANCE (14) headroom, EMERGE_MIN_DISTANCE from
  everyone and a path to the nearest player. Narrow Passage rooms (10-stud ceilings) have none, so it
  waits (retrying every second) until someone is in a room with space.
- Upright: spawnBrute disables FallingDown/Ragdoll/PlatformStanding/Seated/... on its Humanoid and adds
  `KeepUpright` (AlignOrientation, PrimaryAxisParallel to +Y) on the root; `release()` snaps it upright,
  zeroes velocity, unanchors, sets server ownership and ChangeState(Running) after each emergence.
- Ground emergence effects are server-made (`BruteEmergeFx` part with emitters, rumble + thud sounds,
  `BruteDebris` stones in the Brute collision group; all Debris-cleaned). BruteAnimation shakes cameras
  within EMERGE_SHAKE_RANGE from the model's `EmergeFrom`/`EmergeAt`/`EmergeTime` attributes.
- Lost mid-chase (fell, or > MAX_DISTANCE from everyone): it comes straight back out near the players
  with the same chase end, without a roll. Walking into the Stone Maze removes it (Underground).
- Stamina numbers (drain, regen, regen delay, slide/"dash" cost, max) live in
  `ReplicatedStorage.StaminaConfig`; SpinetinglerSprint reads them.
- Testing: lower the room counts with `TEMP TEST`, run solo, and walk rooms from the Server with
  `ServerStorage.AdminTeleportToCave:Invoke(player, room)`. Put the values back afterwards.

## Entity Index (both places)
- A creature archive: ENTITY INDEX on the lobby title screen (LobbyMenuClient), and in the game a small
  button at the top left / J / D-pad up (`EntityIndexClient`, only while UIState is InGame or Dead; it
  frees the mouse and blocks the hotbar/flashlight keys while open). Look and layout: `EntityIndexUI`.
- `ReplicatedStorage.EntityRegistry` is the list of creatures (name, habitat, threat, description,
  behaviour, field notes, discovery radius, preview camera). The text must match what the scripts do.
- Previews: `ReplicatedStorage.EntityModels` (place files only since 24 Dec 2026: the stale .rbxm in `src/` made Rojo put old previews back), one anchored,
  script-free Model per creature named after the entry's `model`, facing -Z, feet on the origin. They were
  baked in Studio from the real rigs/modules (BruteRig, the CreatureRigs, MimicModel,
  FrightModel, WallCrawlerModel) with their joints flattened. Asper, Observer and Host were baked on 24 Dec 2026 (bones: `CFrame *= Transform`). Re-bake if a creature's look changes.
- Discovery is server-only (`ServerScriptService.EntityIndex`): each AI calls `EntityIndex.near(id, point,
  model)` from its own loop (within the entry's radius with line of sight) and `EntityIndex.discover(player,
  id)` when it attacks or scares someone.
- Saved in its own DataStore `SpinetinglerEntityIndex_v1`, key `u_<UserId>`, `{ v = 1, found = { id = time } }`,
  shared by both places. Every write is an UpdateAsync union (never loses an unlock), saved on discovery.
  Clients read the player attributes `EntityIndex` (comma list) and `EntityIndexStatus` (Loading/Ready/Offline).
- New creature: a registry entry, a preview model in EntityModels, `near`/`discover` calls in its AI, then copy
  the registry and EntityModels into the lobby too.

## Classes (both places)
- Six classes, one player per class in a run: Medic, Scout, Brawler, Miner, Carpenter, Priest (`Survivor`, no
  ability, only when all six are taken). Every number is in `ReplicatedStorage.ClassConfig` (both places);
  each class's body is `ClassAvatar` (plain R15 description in the class colours + part-built gear welded
  into a `ClassGear` folder: massless, no collide/query/touch; every class also gets `ROBOT_ARM`, the robotic
  right arm matching the Salvaged Axe's glove, with cyan `ArmLED`/`CuffLED`); emblems are `ClassUI`.
- Lobby (since 16 Dec 2026): NO class picking any more. Classes are picked on the Paris street in the game.
  LobbyServer no longer calls ClassLobby "ready"/"lock" before the teleport (START just goes), and the lobby
  panel's CLASS button is hidden (LobbyMenuClient). ClassLobbyServer / ClassMenuClient still exist but are
  unused. The game's ClassService then gives everyone the first free class, which they change or confirm at the
  lockers. Old notes: the CLASS button in the lobby panel (next to START/LEAVE)
  opened `ClassMenuClient` (`ClassMenuGui`, `Open` attribute + `SetOpen` BindableEvent); there is no CLASS
  on the title screen. Out of a lobby `ChooseClass` is refused ("JOIN A LOBBY FIRST") and leaving a lobby
  clears your class. The lobby panel lists each member's class. `ClassLobbyServer` decides: remotes in `ReplicatedStorage.ClassRemotes`
  (`ChooseClass` validated + rate-limited, `ClassState`, `GetClassState`), statues in `ClassPreviews`, the
  player's `Class` attribute and body (ApplyDescription). One class per lobby group (`ServerStorage.LobbyGroup`,
  made by LobbyServer; no lobby = a group of one); a clash after joining a lobby goes to the earlier pick.
  (Old, no longer called:) START: LobbyServer invoked `ServerStorage.ClassLobby` "ready" (refused until every member has a class; the
  host is told who's missing), then "lock" (MemoryStore write) before TeleportAsync and "unlock" if the teleport fails; lobby changes call "settle".
- Hand-off: MemoryStore hash map `SpinetinglerClasses_v1`, key = UserId, `{ class, at }`, TTL 15 min (teleport
  data can be faked). Game: `ServerScriptService.ClassService` (ModuleScript) reads it, keeps one per class
  (taken or unpicked = first free in ORDER), spawns the first body with `LoadCharacterWithHumanoidDescription`
  (SpinetinglerSession) and re-adds the gear on every CharacterAdded. Player attributes: `Class`, `Medkits`,
  `BrawlerGuard` (Ready/Used). Remote `ClassNotice` (server -> client). HUD: `ClassHUD` (under the Entity
  Index button, only while `UIState.gameplay()`; notices; relabels RevivePrompt "Revive (no medkit)").
- Medkits: everyone 1, Medic 4. SpinetinglerRevive's prompt Triggered takes exactly one (`takeMedkit`, no
  yield between the check and the revive, so two revivers can't both pay); none, no revive + MEDKIT REQUIRED.
  Only the first reviver holding counts (others: "ALREADY BEING REVIVED"). When no OTHER standing player has a
  medkit, a player who goes down dies for good at once (see "Death, revive"); the downed screen shows TEAM MEDKITS.
- Brawler: `ClassService.guard` is called from SpinetinglerRevive's HealthChanged before it downs anyone:
  one blow that would down them (a drop >= guardMinHit, or no other damage in guardDotGap) leaves them at
  guardHealth, then guardGrace seconds of immunity (the rest of the same attack). Not damage over time, not
  `guardIgnores` kills (Demon, Host). Once per run.
- Scout: SpinetinglerSprint (ClassConfig.stamina) and SpinetinglerExitMarker (exitLinger, exitRange).
  Carpenter: TombGenerator chopBarrier takes `ClassService.chopPower` off HitsLeft (3 -> 2 blows).
  Priest (26 Dec 2026, owner's request): the ONLY one who can flash the flashlight (F / Y / FLASH button). `ClassConfig.canFlash(plr)`
  is the one rule: BruteAI refuses anybody else's flash, SpinetinglerFlashlight hides the meter and button, a battery isn't used up.
  Flares and the camera still blind the Brute for everybody. Their locker is a copy of the hall's bays moved along the wall
  (HeadquartersBuilder BAY_STEP: the hall mesh only has five), where Coffin1 stood. A seventh class has no room for a locker (menu only).
  Miner: Studio-only `OreSystem` (axeHit: `ClassService.oreBonus` credit, extra piece when it reaches 1,
  passes `bonus` in the "mined" OreFx) and `OreHUD` ("MINER +1" in the flash).
- Admin: `ServerStorage.AdminSetClass:Invoke(player, classId)` (made by ClassService) swaps class + body live.
- Testing: Studio test players have UserIds -1, -2..., so a lobby Clients-and-Servers test followed within
  15 min by one in the game place uses the same MemoryStore keys (a real hand-off test). Downed players bleed
  out in 60 s: revive fast. A test client's ProximityPrompt can be held from execute_luau with
  `prompt:InputHoldBegin()` / `InputHoldEnd()` (key input to an unfocused test window doesn't arrive).
- New class: an entry in ClassConfig (and ORDER), a look in ClassAvatar.LOOKS, an icon in ClassUI.ICONS, its
  effect where it acts; then copy the three modules into the lobby place too.

## Modifications (replaced perks, 14 Dec 2026)
- `ReplicatedStorage.ModificationConfig` (BOTH places, plus `Progression` and `PlayerProfile` identical in both): 5 paths
  (chest, head, armR, armL, legs) x 3 tiers, T1 £1,000/Lv10, T2 £10,000/Lv20, T3 £50,000/Lv30; tiers are cumulative.
  Two equipped per run (`MAX_EQUIPPED`), slot 1/2 abilities on the profile's keys (default Q/R, set in lobby SETTINGS).
- Profile fields `mods` {id=tier}, `loadout` {id,id}, `keys`. Old perks were refunded once as 500 FUNDS per perk point
  (`modsMigrated`, `perkRefund`); the old `owned`/`equipped`/`perkPoints` fields are left untouched in the save.
- Lobby: `ModificationServer` (remotes `ReplicatedStorage.ModRemotes`: GetState/Buy/SetLoadout/SetKeys, validated +
  rate-limited, saves at once) and `ModTerminalClient` (`ModTerminalGui`, M key). PerkServer/PerkMenuClient sit disabled
  in `ServerStorage.RemovedScripts`.
- Game: `ModService` (ModuleScript; remote `ModAbility` client -> server (slot, look), `ModEvent` server -> clients as
  (kind, player, ...)); player attributes `Mod_<id>`, `ModSlot1/2`, `ModReady1/2`, `ModBlocks`, `ModCharges`/`ModChargeAt`,
  `OxygenUsed`/`BoostAt` (stamina is client-side: SpinetinglerSprint acts on those). `ModClient` = keys, HUD, tracker strip,
  ore glow, effects. Defensive Blocks: `ModService.absorb` in SpinetinglerRevive between AxeBlock and the Brawler guard.
  Sliding needs legs T1 (SpinetinglerSession). Max stamina 100, Scout x1.2, chest T1 +20 (Scout + T1 = 140).
  Fire = `FireBlock`-tagged zones in `workspace.ModFires` with a "ModFire" PathfindingModifier; noise =
  `ServerStorage.CreatureNoise` (player, pos, radius). Only BruteAI reacts to both so far.
- Studio test: `ServerStorage.AdminMods:Invoke(player, { legs = 3, armR = 2 })` (not saved). Studio play uses your REAL
  profile: buying in a lobby playtest spends real funds, and execute_luau's `require` is a separate module copy, so
  stubbing Profile.save from there does nothing.
- Modification room (lobby, 14 Dec 2026): `ModRoomBuilder` (ModuleScript, SSS) builds `workspace.ModRoom` in code at
  `ModRoomConfig.ORIGIN` (all room-space points/timings in `ReplicatedStorage.ModRoomConfig`); the model is
  `Persistent` (the lobby has StreamingEnabled: without it the far-away room arrived after ModRoomClient started).
  `ModRoomServer`: door (Door attributes State/T0, `Door.Block` collision), station (ScanUserId/ScanAt, started by
  the server's ScanPrompt), Leave prompt (player attribute ModRoom: Entering/Inside/Leaving), radio (On/Track/
  StartedAt), remote `ModRoom` ("enter", "door", "inside", "leave"). `ModRoomClient`: walk-in/out (first-person
  sequence camera, arm reach on the hand scanner, movement keys sunk: the lobby has NO PlayerModule, never
  WaitForChild it; leaving resets the camera zoom out of first person and frees the mouse), door/ring animation from attributes, room lighting, screens, radio playback. Menu MODIFICATIONS
  fires `ModRoomGui.Enter`; the terminal (no M key any more) opens after a station scan.
  Radio tracks: `ReplicatedStorage.RadioConfig` only (APM library ids). The menu music is gone; the MUSIC setting
  is the radio's volume. Automated tests can't press prompts (client Triggered doesn't fire): set the server
  attributes instead. Furniture is a kit: `assets/ModRoom/source/build_room_kit.py` (headless bpy 5.x, pip `bpy`)
  exports `assets/ModRoom/kit/*.glb` (Radio, SurgicalChair, Workstation, Locker, MedCabinet, OxygenRack, Workbench,
  StationFrame, DoorFrame). Import each GLB in the lobby place as a Model under `ReplicatedStorage.ModRoomKit`, named
  after the kit (the builder clones it, pivots it to its placement, and strips the "__<Material>" name tokens). Until a
  kit is imported the builder falls back to the parts build, so the room always works. Door leaf, scan ring, screens,
  pads and the shell stay parts (animated or lit by the scripts). Kits imported 14 Dec 2026. Import 3D wraps each mesh
  in a "<name>_Node" Model and drops colours: finishKit lifts parts to the kit root and paints them from KIT_COLOURS
  (copy kit/report.json "colours" into it after a re-export). The kit radio gets an invisible `Body` (prompts hang off it):
  without it ModRoomServer crashed before connecting its remote, so leave never cleared `ModRoom` and the room locked.
- XP: `Progression.XP_SCALE` 125 (level 30 ~ 236k XP, ~50 runs to room 90); `XP_CURVE` 2: saves are re-levelled
  once from totalXP (never lowered). Bump XP_CURVE if the curve changes again.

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
