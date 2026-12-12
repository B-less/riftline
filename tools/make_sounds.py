#!/usr/bin/env python3
"""Builds RIFTLINE's real (recorded) sound effects into assets/audio/<name>.ogg.

Every file here is cut from CC0 recordings (see assets/audio/LICENSE-CC0.txt
for the packs and links). sfx.gd loads assets/audio/<name>.ogg in place of the
synthesised sound of the same name, so each entry below replaces one sound.

    python3 tools/make_sounds.py <folder with the downloaded packs>

The folder layout is the one the packs unpack to (see SRC below).
"""
import os
import subprocess
import sys

import numpy as np

SR = 44100
ROOT = sys.argv[1] if len(sys.argv) > 1 else "/home/claude/snd"
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio")

P = os.path.join(ROOT, "pages")
D = os.path.join(ROOT, "dl")
C150 = os.path.join(P, "150-combat-sound-effects", "150gameeffectsounds_x")
RPG = os.path.join(P, "50-rpg-sound-effects", "RPGsounds_Kenney_x", "OGG")
UI = os.path.join(P, "interface-sounds", "kenney_interfaceSounds_x", "Audio")
MAGIC = os.path.join(C150, "04_magic_spells")
MELEE = os.path.join(C150, "01_combat_melee")
BOOM = os.path.join(C150, "03_explosions_destruction")
MECH = os.path.join(P, "mechanical-sounds")
METAL = os.path.join(P, "metal-impact-sounds")
IMP = os.path.join(P, "impact", "qubodupImpact_x", "qubodupImpact")
STEPS = os.path.join(P, "footsteps-0")
MSTEPS = os.path.join(P, "metal-footsteps-on-concrete", "metal_steps_48k24b_x")
BANG = os.path.join(P, "25-cc0-bang-firework-sfx", "25-CC0-bang-sfx_x")
VOICE = os.path.join(P, "grunts-male-death-and-pain", "death pain grunts.wav")
SCREAM = os.path.join(P, "15-vocal-male-strainhurtpainjump-sounds", "slightscreams_x")


def find(folder, start):
    for f in sorted(os.listdir(folder)):
        if f.startswith(start):
            return os.path.join(folder, f)
    for dp, _, fs in os.walk(folder):
        for f in sorted(fs):
            if f.startswith(start):
                return os.path.join(dp, f)
    raise FileNotFoundError(os.path.join(folder, start))


def load(path, a=None, b=None, pitch=1.0):
    """Mono float32 at SR, cut to [a, b] seconds, optionally pitched (resampled)."""
    sr_in = int(SR * pitch)
    raw = subprocess.run(["ffmpeg", "-v", "quiet", "-i", path, "-ac", "1", "-ar", str(sr_in), "-f", "f32le", "-"],
                         capture_output=True, check=True).stdout
    x = np.frombuffer(raw, np.float32).copy()
    if a is not None or b is not None:
        ia = int((a or 0.0) * sr_in)
        ib = int(b * sr_in) if b is not None else len(x)
        x = x[ia:ib]
    # played back at SR -> pitch up by `pitch`
    return x


def trim(x, thr=0.004):
    idx = np.nonzero(np.abs(x) > thr * np.abs(x).max())[0]
    if len(idx) == 0:
        return x
    a = max(0, idx[0] - int(0.004 * SR))
    b = min(len(x), idx[-1] + int(0.03 * SR))
    return x[a:b]


def fade(x, fin=0.003, fout=0.04, maxlen=None):
    if maxlen is not None and len(x) > int(maxlen * SR):
        x = x[:int(maxlen * SR)]
    x = x.copy()
    ni, no = min(len(x), int(fin * SR)), min(len(x), int(fout * SR))
    if ni > 0:
        x[:ni] *= np.linspace(0, 1, ni)
    if no > 0:
        x[-no:] *= np.linspace(1, 0, no) ** 2
    return x


def norm(x, peak_db=-1.0):
    m = np.abs(x).max()
    return x if m < 1e-6 else x * (10 ** (peak_db / 20) / m)


def mix(parts):
    """parts: [(signal, offset_s, gain_db)]"""
    n = max(int(o * SR) + len(s) for s, o, _ in parts)
    y = np.zeros(n, np.float32)
    for s, o, g in parts:
        i = int(o * SR)
        y[i:i + len(s)] += s * (10 ** (g / 20))
    return y


def save(name, x, peak_db=-1.0):
    x = norm(x.astype(np.float32), peak_db)
    p = os.path.join(OUT, name + ".ogg")
    subprocess.run(["ffmpeg", "-v", "quiet", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "-",
                    "-c:a", "libvorbis", "-q:a", "4", p], input=x.tobytes(), check=True)
    print("%-26s %.2fs" % (name, len(x) / SR))


def clip(path, a=None, b=None, pitch=1.0, maxlen=None, fout=0.04, cut=True):
    x = load(path, a, b, pitch)
    if cut:
        x = trim(x)
    return fade(x, fout=fout, maxlen=maxlen)


def lowpass(x, cutoff):
    # one-pole low-pass, good enough to take the edge off a layer
    a = np.exp(-2 * np.pi * cutoff / SR)
    y = np.empty_like(x)
    acc = 0.0
    for i in range(len(x)):
        acc = (1 - a) * x[i] + a * acc
        y[i] = acc
    return y


AR = os.path.join(D, "assaultriflereload1_0.wav")      # airsoft rifle reload
HG = os.path.join(D, "reload.wav")                       # handgun: mag out, mag in, slide rack


def build():
    # --- Gun handling ---------------------------------------------------------
    mag_out = clip(AR, 0.235, 0.40)
    mag_in = clip(AR, 1.035, 1.16)
    save("mag_out", mag_out)
    save("mag_in", mag_in)
    save("bolt_back", clip(HG, 1.03, 1.165))
    save("bolt_fwd", clip(HG, 1.175, 1.31))
    save("dry_fire", clip(find(RPG, "metalClick"), maxlen=0.25))
    save("shell", clip(os.path.join(D, "singlebullet1.wav"), maxlen=0.3), -4.0)
    save("rattle", clip(os.path.join(D, "equipmentclicks.wav"), 2.37, 2.6))
    save("pin", clip(find(RPG, "metalLatch"), maxlen=0.4))
    save("cloth", clip(find(RPG, "cloth2"), maxlen=0.5), -4.0)
    whoosh = clip(find(MAGIC, "Wind Spell Impact 2"), pitch=1.35, maxlen=0.45, fout=0.15)
    save("swish", whoosh, -3.0)
    save("spin", clip(find(MAGIC, "Wind Spell Impact 4"), pitch=1.6, maxlen=0.4, fout=0.15), -4.0)
    # bullet passing by: a real whoosh pitched way up with a crack in front
    whiz = mix([(clip(find(MAGIC, "Wind Spell Impact 1"), pitch=2.4, maxlen=0.3, fout=0.12), 0.0, 0.0),
                (clip(find(RPG, "metalClick"), pitch=2.0, maxlen=0.05), 0.0, -12.0)])
    save("whiz", whiz, -3.0)
    # Gunshot used by bots / other players (same recording as the AR-4).
    save("shot_rifle", load(os.path.join(OUT, "shot_ar.ogg")), -1.0)

    # --- Body / movement ---------------------------------------------------------
    save("step_concrete", clip(find(STEPS, "02-footstep"), maxlen=0.35), -3.0)
    save("step_wood", clip(find(RPG, "footstep03"), maxlen=0.35), -3.0)
    save("step_metal", clip(find(MSTEPS, "metal_steps_05"), maxlen=0.4), -3.0)
    save("jump", mix([(clip(find(RPG, "cloth3"), maxlen=0.3), 0.0, -2.0),
                      (clip(find(STEPS, "04-footstep"), maxlen=0.25), 0.0, -4.0)]), -4.0)
    save("land", mix([(clip(find(STEPS, "05-footstep"), pitch=0.8, maxlen=0.35), 0.0, 0.0),
                      (clip(find(STEPS, "03-footstep"), pitch=0.85, maxlen=0.35), 0.03, -3.0),
                      (clip(find(RPG, "cloth1"), maxlen=0.3), 0.0, -8.0)]), -2.0)
    save("slide", mix([(clip(find(RPG, "cloth4"), pitch=0.8, maxlen=0.6, fout=0.25), 0.0, 0.0),
                       (clip(find(MAGIC, "Wind Spell Impact 3"), pitch=0.7, maxlen=0.6, fout=0.3), 0.0, -10.0)]), -4.0)
    save("hurt", clip(VOICE, 6.93, 7.36), -2.0)
    save("death", clip(VOICE, 0.48, 1.8, fout=0.2), -1.0)

    # --- Hits / feedback -------------------------------------------------------
    save("impact_concrete", clip(find(IMP, "qubodupImpactStone"), maxlen=0.4), -3.0)
    save("impact_metal", clip(find(IMP, "qubodupImpactMetal"), maxlen=0.6, fout=0.2), -3.0)
    save("impact_wood", clip(find(IMP, "qubodupImpactWood"), maxlen=0.4), -3.0)
    save("impact_flesh", clip(find(IMP, "qubodupImpactMeat01"), maxlen=0.35), -3.0)
    save("knife_hit", mix([(clip(find(MELEE, "knife_slice2"), maxlen=0.5), 0.0, 0.0),
                           (clip(find(IMP, "qubodupImpactMeat02"), maxlen=0.3), 0.02, -6.0)]))
    save("grenade_bounce", clip(os.path.join(METAL, "clink2.wav"), maxlen=0.35), -3.0)
    save("target_down", clip(os.path.join(MECH, "clank1.wav"), maxlen=0.8, fout=0.2), -2.0)
    save("hitmarker", clip(find(UI, "click_001"), maxlen=0.15, cut=False), -4.0)
    save("headshot", mix([(clip(os.path.join(METAL, "clink1_0.wav"), pitch=1.3, maxlen=0.4, fout=0.2), 0.0, 0.0),
                          (clip(find(UI, "click_003"), maxlen=0.1), 0.0, -4.0)]), -2.0)
    save("kill", mix([(clip(find(UI, "confirmation_002"), maxlen=0.5), 0.0, 0.0),
                      (clip(os.path.join(METAL, "clink3.wav"), maxlen=0.4, fout=0.2), 0.0, -6.0)]), -2.0)
    # grenade: a real firework/cannon bang with a heavy low layer
    save("explosion", mix([(clip(find(BANG, "cannon_02"), maxlen=1.8, fout=0.6), 0.0, 0.0),
                           (clip(find(BOOM, "low_frequency_explosion_000"), maxlen=1.8, fout=0.6), 0.0, -4.0)]), -0.5)

    # --- Healing (blood crystal) ---------------------------------------------------
    save("heal_slice", clip(find(RPG, "knifeSlice"), maxlen=0.4), -3.0)
    save("heal_jab", mix([(clip(find(MELEE, "impact_punch_medium_001"), maxlen=0.3), 0.0, -2.0),
                          (clip(find(RPG, "knifeSlice2"), maxlen=0.3), 0.0, -6.0)]), -3.0)
    save("heal_drain", clip(find(MAGIC, "Healing Spell Impact 5"), maxlen=1.0, fout=0.3), -5.0)

    # --- Evo -------------------------------------------------------------------------
    zap = clip(find(MAGIC, "Lightning Spell Impact 2"), maxlen=0.9, fout=0.3)
    flame = clip(find(MAGIC, "Fire Spell Impact 2"), maxlen=0.9, fout=0.3)
    hiss = clip(find(MAGIC, "Water Spell Impact 3"), maxlen=0.9, fout=0.3)
    frost = clip(find(MAGIC, "Ice Spell Impact 2"), maxlen=0.9, fout=0.3)
    choir = clip(find(MAGIC, "Healing Spell Impact 12"), maxlen=1.2, fout=0.4)
    save("evo_zap", zap)
    save("evo_flame", flame)
    save("evo_hiss", hiss)
    save("evo_frost", frost)
    save("evo_choir", choir)
    save("evo_summon", clip(find(MAGIC, "Retro Charge Magic 11"), maxlen=1.2, fout=0.4), -2.0)
    save("evo_roar", mix([(clip(find(BOOM, "low_frequency_explosion_001"), maxlen=1.2, fout=0.4), 0.0, 0.0),
                          (clip(find(MAGIC, "Earth Spell Impact 2"), maxlen=1.2, fout=0.4), 0.0, -3.0)]))
    save("evo_kill", clip(find(MAGIC, "Lightning Spell Impact 4"), maxlen=0.8, fout=0.3), -2.0)
    save("evo_level", clip(find(MAGIC, "Healing Spell Impact 1"), maxlen=1.4, fout=0.4), -2.0)
    save("evo_seraph_dissolve", clip(find(MAGIC, "Healing Spell Impact 7"), maxlen=0.8, fout=0.3), -2.0)
    save("evo_seraph_rise", clip(find(MAGIC, "Retro Charge StereoUP 12"), maxlen=0.9, fout=0.3), -2.0)
    # Themed layers: real magazine / shot sounds with a short spell layer on top.
    neon = clip(find(MAGIC, "Lightning Spell Impact 5"), maxlen=0.9, fout=0.3)
    plasma = clip(find(MAGIC, "EMP_02"), maxlen=0.9, fout=0.3)
    themes = {"wolf": zap, "dragon": flame, "viper": hiss, "phoenix": frost, "seraph": choir,
              "kitsune": neon, "reaper": plasma}
    for an, layer in themes.items():
        short = fade(layer, fout=0.12, maxlen=0.25)
        save("evo_tail_" + an, fade(layer, fout=0.15, maxlen=0.3), -6.0)
        save("evo_magout_" + an, mix([(mag_out, 0.0, 0.0), (short, 0.03, -9.0)]))
        save("evo_magin_" + an, mix([(mag_in, 0.0, 0.0), (short, 0.02, -7.0)]))


if __name__ == "__main__":
    build()
