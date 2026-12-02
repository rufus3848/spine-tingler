# Spine Tingler

A multiplayer Roblox horror game set in an endless Paris catacomb.

## Getting the scripts into Studio

The easiest way is [Rojo](https://rojo.space):

1. Install the **Rojo** plugin in Roblox Studio (Plugins → Manage Plugins, or the Creator Store).
2. Install the Rojo command-line tool (`rokit install` in this folder if you use
   [Rokit](https://github.com/rojo-rbx/rokit), or download it from the Rojo website).
3. In this folder, run `rojo serve`.
4. In Studio, open the Rojo plugin and press **Connect**.

Your scripts now update in Studio as soon as the files here change. Rojo only touches the
scripts in `src/`, so your monster model, map and everything else stay exactly as they are.

## What's where

| Folder | Goes to | What's inside |
|---|---|---|
| `src/ServerScriptService` | ServerScriptService | Tomb generator, monster AI, session/teleports, telemetry |
| `src/StarterPlayerScripts` | StarterPlayer › StarterPlayerScripts | Flashlight, sprint, footsteps, monster animation, sounds, death screen, spectating, static, torch flicker |
| `src/StarterGui` | StarterGui | Main menu, health + inventory HUD |
| `src/ReplicatedStorage` | ReplicatedStorage | Glitchless telemetry package |

The monster model (`ServerStorage › MonsterRig`) is a mesh, so it lives in the place file,
not here.
