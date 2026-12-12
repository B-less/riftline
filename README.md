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
- `game/ai/hostile_bot.gd` – Practice-mode bots that fight back
- `game/actors/mannequin.gd` – soldier body + box ragdolls (bots and LAN players)
- `game/combat/grenades.gd` – frag grenades
- `game/net/match.gd` – practice/host/client sessions, health, deaths, respawns, scores, all LAN RPCs
- `game/net/remote_avatar.gd`, `game/net/lan_discovery.gd` – other players, room discovery
- `game/ui/main_menu.gd` – title / lobby screen
- `game/evo/` – Evo guns: progression (`evo.gd`), effects and spirit animals (`evo_fx.gd`, `evo_shapes.gd`), glowing skin (`evo_skin.gdshader`)

## Game modes
- **Practice**: you vs hostile bots (Easy / Normal / Hard, 2–8 bots). Bots patrol the port on a navmesh, hunt you, react after a short delay, strafe and fire in bursts, and ragdoll when killed. Health regenerates after 5 s out of combat.
- **Battle Royale**: 12 players on Riftline Island (solo, duo or squad; bots fill teams). Tap the map to pick your drop, parachute in, loot guns/armor/med kits/grenades, survive the 5-stage shrinking zone. No respawns; spectate teammates; last team standing wins. Also works on LAN (teams by join order, loot synced).
- **Maps**: Port District, Riftline Island (town, farm, depot, gas station, radio hill, forests) and **HopeLite** for Practice, Free-for-all and LAN deathmatch.
- **HopeLite (1v1)**: a small sunlit town square (30 x 50 m, `game/maps/hope_map.gd`) made for duels. Both halves are identical, turned 180°: a spawn terrace with a canopy and three ramps, a stone fountain in the middle, a little shop with doors and windows on one lane and a covered market arcade on the other, plus crates, a hand cart, planters and low walls. Practice and Free-for-all put you against exactly one bot; Free-for-all on HopeLite is first to 10 kills.
- **Kill cam** (`game/modes/kill_cam.gd`): when someone eliminates you, the last ~2 seconds are replayed from behind your killer's shoulder (the killing shot in slow motion), then the camera follows your killer live until you respawn. A card shows their name, weapon (and Evo level), health and distance. **SKIP** respawns you straight away. Works against bots and on LAN. Turn it off in Settings.
- **Free-for-all**: everyone vs everyone with 3–9 bots that also fight each other. First to 20 kills or most kills after 8 minutes wins; live scoreboard, timer, end screen with your placing, auto-restart.
- **LAN multiplayer** (free-for-all, first to 20 kills, up to 16 players): one phone taps **HOST GAME**, everyone else on the same Wi-Fi or hotspot taps the game in the list (or types the host IP shown at the top of the host's screen) and **JOIN**. The host keeps health, kills and respawns; each phone simulates its own movement and shooting for zero-lag feel.

## Ammo prompts
Under the crosshair: **LOW AMMO** when a quarter of the magazine is left, a pulsing **RELOAD** (and a glowing reload button) when it is empty, and **NO AMMO • SWITCH WEAPON / PICK UP A GUN** when the gun has no bullets left at all.

## Grenades
**NADE** button: 2 frag grenades per life (Practice restocks one every 20 s). Bouncing physics, 2.4 s fuse, 6.5 m blast with line-of-sight damage, fireball, smoke, debris, scorch mark, camera shake. Works over LAN.

## Weapons
| Weapon | Type | Mag | Notes |
|---|---|---|---|
| VK-7 Carbine | Auto rifle | 30 | Red dot, side charging handle |
| MX-9 Wasp | SMG | 35 | Fast fire, vertical foregrip |
| P-45 Warden | Pistol | 12 | Slide locks back on empty, spin inspect |
| Ridgeback | Knife | – | FIRE = alternating slashes, ADS = heavy stab |

## Evo guns
Seven guns can evolve (looks only, stats never change):

| Gun | Evo | Spirit |
|---|---|---|
| AR-4 Ranger | Thunder Wolf (lightning blue) | Wolf |
| KV-47 | Blaze Dragon (fire) | Dragon |
| MX-9 Wasp | Venom Viper (toxic green) | Cobra |
| Longbow .338 | Frost Phoenix (ice) | Phoenix |
| PX-90 Sovereign | Imperial Seraph (pearl and molten gold) | Winged seraph |
| ZR-9 Zephyr | Cyber Kitsune (pearl, neon circuits) | Nine-tailed fox |
| HX-4 Hornet | Plasma Reaper (black steel, plasma veins) | Reaper |

The **PX-90 Sovereign** is a P90-style bullpup PDW (50-round top magazine, thumb-hole grip). Its model is generated by `tools/make_px90.py` (`assets/guns/PDW_Bullpup.glb`, same rig layout as the CC0 guns plus `Evo_*` placement bones). Its reload slides the top magazine off the back. Imperial Seraph: pearl armour with flowing molten-gold light, a halo ring at the muzzle (LV5), breathing angel wings (LV6) and a spiked halo above the muzzle (LV7).

Every Evo gun also has: a **gyro core** on the left of the receiver (spins faster while firing), **themed sounds** (a tail on every shot from LV2, and themed magazine sounds), its **skin emblem in the kill feed** (LV2+), and a **themed crate** dropped where you eliminate an enemy (LV3+; walk over it for full ammo and a grenade, it vanishes after 30 s).

Levels 1–7: glowing animated skin → Evo tracers and muzzle flash → Evo impacts → particles drifting off the gun → kill effects and banner → spirit animal on kills and inspects → max-level glow and a special Evo inspect (hold INSP).
Evo guns also get an **armour kit** (`game/evo/evo_kit.gd`): trim and crystals (LV1), armour plates (LV3), crystal mag plates (LV4), the animal head on the muzzle (LV5), ears / horns / wings / hood that flex open (LV6), and crown crystals, a glowing core and tail blades (LV7). At LV7 reloads become **Evo reloads**: same speed, with themed bursts on mag out, mag in and the bolt, and the kit flaring open.
From LV5 the gun is fully repainted in the theme's livery, and every Evo gun gets a **special sight**: a dressed-up red dot with a themed reticle (wolf head, dragon eye, fangs, wings) or a dressed-up scope with an animated scope view (lightning, flames, venom, frost). Red dots sit on a riser when the gun's own iron sights would get in the way, the lens is wider and almost clear, the reticle is thin with only a faint glow, and Evo particles stop while you aim, so the target stays easy to see through the sight.
**Molten Lava** is an animated camo for every gun (Loadout tab): black basalt with glowing, flowing cracks and a lava sight. On Evo guns it shows until the LV5 repaint takes over.
Kills with the gun earn XP (100, +50 headshot); matches earn Evo tokens to buy the next level. The EVO GUNS tab has upgrades, an on/off switch per gun and "Unlock all levels" for testing. Other LAN players see your Evo skin, tracers and impacts.

## Controls
FIRE, ADS, RELOAD, SWAP, JUMP, SLIDE (crouch), lean Q/E, **INSP** tap = random inspect, **hold** = extended inspect.
Inspects cancel instantly into fire, aim, reload or sprint. Stand in the inspect booth (blue wall, west of spawn) for **SHOWCASE VIEW**.
MENU has sensitivity, FOV, gyro, animation intensity, graphics preset and the HUD layout editor.

## Render pipeline
- **Quality tiers** (Low / Medium / High) picked from the GPU on first launch, with an error guard that drops back if a tier misbehaves, an FPS cap and automatic resolution.
- **Baked lighting** (`game/render/render_bake.gd`): when a map comes on screen, its sun shadows and ambient occlusion are rendered once into textures and read by `surface.gdshader`. Low gets full sun shadows with no shadow maps at run time; Medium/High use real-time shadows near you and baked ones beyond. A calibration ramp undoes any colour curve the GPU puts on the bake, and a ground check turns baked lighting off if the result looks wrong.

## Smooth play (no shader hitches)
- **Shader cache off on purpose**: Godot's on-disk shader cache made the game crash on its second launch on a PowerVR GE8300 tablet, so it stays disabled (old cache folders are deleted at start).
- **Warm-up behind the loading screen**: every effect, Evo skin, kit, lava camo, reticle and particle is drawn once while the loading bar shows, so nothing compiles mid-match.
- Vulkan is not used on purpose: the Godot docs say ubershaders and pipeline precompilation don't apply to the Compatibility renderer, and older PowerVR GPUs (GE83xx) have shown broken 3D with Godot's Vulkan renderer.

- **Draw calls are the main CPU cost on weak tablets** (MT8766: ~0.15 ms each in the GL driver). The HUD used to cost more draw calls than the whole 3D scene, so the touch buttons are pre-drawn into one shared texture, the joystick uses two pre-drawn discs, and the weapon table draws its boxes and names in two batches (220 → ~120 draw calls in a HopeLite match).
- Soldier gear is one mesh skinned to the skeleton (was ~10 meshes on 7 bone attachments per soldier); hidden soldiers skip animation and IK; loot only draws within 35 m.
- Low uses `surface_lite.gdshader` (no PBR, two texture reads, baked shade, per-vertex sun).

## Graphics presets
Low / Medium / High in **MENU → Graphics**. On first launch the game measures your FPS and picks one automatically (saved to `user://graphics.cfg`).

## Building the APK
`export_presets.cfg` already has an Android preset with the **Internet / Wi-Fi permissions LAN play needs**. In Godot: Project → Export → Android → Export Project.

## Status
- [x] Phase 1 – movement state machine, camera feel, touch controls, greybox port map
- [x] Phase 2 – realistic materials, lighting, environment
- [x] Phase 3 – assault rifle viewmodel animations
- [x] Phase 4 – inspect system
- [x] Phase 5 – SMG, pistol, knife
- [x] Phase 6 – audio, decals, particles, polish
- [x] Hostile bots with ragdolls, grenades, LAN multiplayer

### Evo standard (every Evo gun)
Modelled on Blood Strike's EVO SCAR Stellar: LV1 glowing skin + gyro core; LV2 tracers, themed shot sound, kill-feed emblem; LV3 impacts, kill + ammo counter on the gun, themed loot crate; LV5 magic reload (the magazine dissolves and a new one forms out of light), a floating buddy by your shoulder, kill banner; LV6 spirit on kills; LV7 holographic dome on kills and a FINAL BLOW moment when your kill ends the match.

The ZR-9 Zephyr and HX-4 Hornet models are from "Futuristic weapons" by DREAM_SEARCH_REPEAT (CC0, opengameart.org/content/futuristic-weapons), converted and rigged with tools in the RIFTLINE workspace.
