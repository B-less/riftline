# RIFTLINE

Original mobile FPS prototype built in Godot 4 (Mobile renderer, GDScript). Focus: fluid movement, weapon animation, and inspects.

## Run it
1. Open this folder in the Godot 4 editor (Android or desktop).
2. Press Play. The main scene is `main.tscn` and the game builds itself from `main.gd`.

## Requirements
Godot **4.5 or newer** (uses the AgX tonemapper). Mobile renderer.

## Project layout
- `main.gd` – player controller, camera feel, touch HUD, settings menu
- `game/port_world.gd` – the port: lighting, sky, materials, map, props, sea, graphics presets
- `game/surface.gdshader` – procedural PBR surfaces (concrete, asphalt, steel, containers, wood); no texture files needed
- `game/water.gdshader`, `game/fence.gdshader`
- `game/weapons/weapon_system.gd` – layered viewmodel animation, firing, reloads, inspects, swapping, melee
- `game/weapons/weapon_models.gd` – procedural VK-7 rifle, MX-9 SMG, P-45 pistol, knife, gloved hands
- `game/weapons/clips.gd` – keyframed clips (reloads, equips, first-draw flourishes, inspects, slashes)
- `game/fx/fx.gd` – bullet-hole decals, sparks/dust/splinters, shell casings, tracers, dropped mags, damage numbers
- `game/audio/sfx.gd` – every sound synthesised at startup (drop `.ogg` files in `assets/audio/` to override)
- `game/range/shooting_range.gd` – pop-up targets and strafing training bots

## Weapons
| Weapon | Type | Mag | Notes |
|---|---|---|---|
| VK-7 Carbine | Auto rifle | 30 | Red dot, side charging handle |
| MX-9 Wasp | SMG | 35 | Fast fire, vertical foregrip |
| P-45 Warden | Pistol | 12 | Slide locks back on empty, spin inspect |
| Ridgeback | Knife | – | FIRE = alternating slashes, ADS = heavy stab |

## Controls
FIRE, ADS, RELOAD, SWAP, JUMP, SLIDE (crouch), lean Q/E, **INSP** tap = random inspect, **hold** = extended inspect.
Inspects cancel instantly into fire, aim, reload or sprint. Stand in the inspect booth (blue wall, west of spawn) for **SHOWCASE VIEW**.
MENU has sensitivity, FOV, gyro, animation intensity, graphics preset and the HUD layout editor.

## Graphics presets
Low / Medium / High in **MENU → Graphics**. On first launch the game measures your FPS and picks one automatically (saved to `user://graphics.cfg`).

## Status
- [x] Phase 1 – movement state machine, camera feel, touch controls, greybox port map
- [x] Phase 2 – realistic materials, lighting, environment
- [x] Phase 3 – assault rifle viewmodel animations
- [x] Phase 4 – inspect system
- [x] Phase 5 – SMG, pistol, knife
- [x] Phase 6 – audio, decals, particles, polish
