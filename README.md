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

## Graphics presets
Low / Medium / High in **MENU → Graphics**. On first launch the game measures your FPS and picks one automatically (saved to `user://graphics.cfg`).

## Status
- [x] Phase 1 – movement state machine, camera feel, touch controls, greybox port map
- [x] Phase 2 – realistic materials, lighting, environment
- [ ] Phase 3 – assault rifle viewmodel animations
- [ ] Phase 4 – inspect system
- [ ] Phase 5 – SMG, pistol, knife
- [ ] Phase 6 – audio, decals, particles, polish
