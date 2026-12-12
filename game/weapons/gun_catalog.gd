extends RefCounted
## Every gun in the game. Models are CC0 "Flat Guns" (assets/guns), sounds are
## CC0 recordings from The Free Firearm Sound Library (assets/audio).
##
## class: rifle | smg | shotgun | sniper | dmr | pistol
## optic: red_dot | scope | irons
## action: auto | semi | pump | bolt

const PRIMARIES := ["ar", "ak", "zephyr", "smg", "px90", "hornet", "vx5", "pump", "ks12", "sniper", "dmr"]

const GUNS := {
	"ar": {
		"name": "AR-4 RANGER", "model": "Rifle_Assault_West", "class": "rifle", "optic": "red_dot", "action": "auto",
		"rpm": 750.0, "damage": 27, "head_mult": 2.0, "mag": 30, "reserve": 150, "range": 150.0,
		"spread_hip": 2.0, "spread_ads": 0.12, "recoil_pitch": 0.5, "kick_z": 0.032, "kick_rot": 3.2,
		"recoil_yaw": [0.10, -0.12, 0.18, 0.05, -0.20, 0.15, -0.05, 0.22, -0.18, 0.10],
		"ads_time": 0.22, "sound": "shot_ar", "tracer_every": 3, "tac_time": 2.1, "empty_time": 2.6,
	},
	"ak": {
		"name": "KV-47", "model": "Rifle_Assault_East", "class": "rifle", "optic": "red_dot", "action": "auto",
		"rpm": 600.0, "damage": 33, "head_mult": 2.0, "mag": 30, "reserve": 120, "range": 150.0,
		"spread_hip": 2.4, "spread_ads": 0.18, "recoil_pitch": 0.72, "kick_z": 0.04, "kick_rot": 4.2,
		"recoil_yaw": [0.18, -0.1, 0.25, -0.2, 0.3, -0.15, 0.1, -0.3],
		"ads_time": 0.25, "sound": "shot_ak", "tracer_every": 3, "tac_time": 2.3, "empty_time": 2.8,
	},
	"smg": {
		"name": "MX-9 WASP", "model": "SMG_Full_West", "class": "smg", "optic": "red_dot", "action": "auto",
		"rpm": 900.0, "damage": 21, "head_mult": 1.8, "mag": 32, "reserve": 160, "range": 90.0,
		"spread_hip": 2.6, "spread_ads": 0.35, "recoil_pitch": 0.38, "kick_z": 0.025, "kick_rot": 2.5,
		"recoil_yaw": [0.15, -0.18, 0.12, -0.08, 0.2, -0.22, 0.1, -0.05],
		"ads_time": 0.18, "sound": "shot_smg", "tracer_every": 4, "tac_time": 1.8, "empty_time": 2.25,
	},
	"px90": {
		"name": "PX-90 SOVEREIGN", "model": "PDW_Bullpup", "class": "smg", "optic": "red_dot", "action": "auto",
		"rpm": 900.0, "damage": 20, "head_mult": 1.8, "mag": 50, "reserve": 200, "range": 95.0,
		"spread_hip": 2.4, "spread_ads": 0.3, "recoil_pitch": 0.3, "kick_z": 0.022, "kick_rot": 2.0,
		"recoil_yaw": [0.1, -0.12, 0.08, -0.06, 0.12, -0.1, 0.06, -0.04],
		"ads_time": 0.17, "sound": "shot_smg", "tracer_every": 4, "tac_time": 2.0, "empty_time": 2.5,
		"mag_top": true,
	},
	"zephyr": {
		"name": "ZR-9 ZEPHYR", "model": "Evo_Rifle", "class": "rifle", "optic": "red_dot", "action": "auto",
		"rpm": 720.0, "damage": 26, "head_mult": 1.9, "mag": 30, "reserve": 150, "range": 160.0,
		"spread_hip": 2.2, "spread_ads": 0.18, "recoil_pitch": 0.48, "kick_z": 0.03, "kick_rot": 3.0,
		"recoil_yaw": [0.12, -0.15, 0.1, -0.08, 0.15, -0.12, 0.08, -0.05],
		"ads_time": 0.21, "sound": "shot_ar", "tracer_every": 3, "tac_time": 2.1, "empty_time": 2.6,
	},
	"hornet": {
		"name": "HX-4 HORNET", "model": "Evo_SMG", "class": "smg", "optic": "red_dot", "action": "auto",
		"rpm": 880.0, "damage": 21, "head_mult": 1.8, "mag": 36, "reserve": 180, "range": 90.0,
		"spread_hip": 2.5, "spread_ads": 0.3, "recoil_pitch": 0.32, "kick_z": 0.024, "kick_rot": 2.2,
		"recoil_yaw": [0.1, -0.12, 0.08, -0.06, 0.12, -0.1, 0.06, -0.04],
		"ads_time": 0.17, "sound": "shot_smg", "tracer_every": 4, "tac_time": 1.9, "empty_time": 2.4,
	},
	"vx5": {
		"name": "VX-5 STINGER", "model": "SMG_Compact_East", "class": "smg", "optic": "red_dot", "action": "auto",
		"rpm": 1050.0, "damage": 18, "head_mult": 1.7, "mag": 25, "reserve": 150, "range": 70.0,
		"spread_hip": 3.0, "spread_ads": 0.5, "recoil_pitch": 0.32, "kick_z": 0.022, "kick_rot": 2.2,
		"recoil_yaw": [0.2, -0.22, 0.15, -0.18, 0.25, -0.1],
		"ads_time": 0.15, "sound": "shot_smg", "tracer_every": 4, "tac_time": 1.6, "empty_time": 2.0,
	},
	"pump": {
		"name": "BREACHER 12", "model": "Shotgun_Pump_East", "class": "shotgun", "optic": "irons", "action": "pump",
		"rpm": 75.0, "damage": 13, "pellets": 9, "head_mult": 1.5, "mag": 6, "reserve": 30, "range": 40.0,
		"spread_hip": 5.5, "spread_ads": 3.6, "recoil_pitch": 2.6, "kick_z": 0.06, "kick_rot": 9.0,
		"recoil_yaw": [0.3, -0.3], "ads_time": 0.22, "sound": "shot_shotgun", "tracer_every": 0,
		"tac_time": 2.4, "empty_time": 2.8,
	},
	"ks12": {
		"name": "KS-12 AUTO", "model": "Shotgun_Auto_East", "class": "shotgun", "optic": "red_dot", "action": "semi",
		"rpm": 220.0, "damage": 10, "pellets": 8, "head_mult": 1.5, "mag": 8, "reserve": 32, "range": 35.0,
		"spread_hip": 5.0, "spread_ads": 3.4, "recoil_pitch": 1.8, "kick_z": 0.05, "kick_rot": 7.0,
		"recoil_yaw": [0.25, -0.25, 0.15], "ads_time": 0.22, "sound": "shot_shotgun", "tracer_every": 0,
		"tac_time": 2.3, "empty_time": 2.7,
	},
	"sniper": {
		"name": "LONGBOW .338", "model": "Sniper_Rifle_West", "class": "sniper", "optic": "scope", "action": "bolt",
		"rpm": 48.0, "damage": 110, "head_mult": 2.5, "mag": 5, "reserve": 25, "range": 400.0,
		"spread_hip": 6.0, "spread_ads": 0.0, "recoil_pitch": 3.4, "kick_z": 0.07, "kick_rot": 10.0,
		"recoil_yaw": [0.4, -0.3], "ads_time": 0.32, "sound": "shot_sniper", "tracer_every": 1,
		"scope_fov": 18.0, "tac_time": 2.6, "empty_time": 3.1,
	},
	"dmr": {
		"name": "BR-7 MARKSMAN", "model": "Rifle_Battle_West", "class": "dmr", "optic": "scope", "action": "semi",
		"rpm": 320.0, "damage": 52, "head_mult": 2.0, "mag": 20, "reserve": 80, "range": 250.0,
		"spread_hip": 3.0, "spread_ads": 0.05, "recoil_pitch": 1.5, "kick_z": 0.045, "kick_rot": 5.5,
		"recoil_yaw": [0.25, -0.2, 0.15], "ads_time": 0.28, "sound": "shot_dmr", "tracer_every": 2,
		"scope_fov": 34.0, "tac_time": 2.4, "empty_time": 2.9,
	},
	"pistol": {
		"name": "P-45 WARDEN", "model": "Pistol_Full_West", "class": "pistol", "optic": "irons", "action": "semi",
		"rpm": 420.0, "damage": 34, "head_mult": 2.0, "mag": 12, "reserve": 60, "range": 70.0,
		"spread_hip": 1.4, "spread_ads": 0.12, "recoil_pitch": 1.3, "kick_z": 0.04, "kick_rot": 7.0,
		"recoil_yaw": [0.2, -0.25, 0.15, -0.1], "ads_time": 0.15, "sound": "shot_pistol", "tracer_every": 0,
		"tac_time": 1.45, "empty_time": 1.75,
	},
}

## Weapon pose offsets by class (camera space): sprint / tactical sprint.
const POSES := {
	"rifle": {"hip_pos": Vector3(0.11, -0.125, -0.37), "sprint_pos": Vector3(0.03, -0.05, 0.05), "sprint_rot": Vector3(-18, 38, 22), "tac_pos": Vector3(-0.04, 0.02, 0.07), "tac_rot": Vector3(48, 14, -14)},
	"smg": {"hip_pos": Vector3(0.105, -0.12, -0.33), "sprint_pos": Vector3(0.03, -0.05, 0.05), "sprint_rot": Vector3(-18, 36, 24), "tac_pos": Vector3(-0.04, 0.02, 0.07), "tac_rot": Vector3(50, 12, -12)},
	"shotgun": {"hip_pos": Vector3(0.115, -0.13, -0.38), "sprint_pos": Vector3(0.03, -0.06, 0.05), "sprint_rot": Vector3(-20, 38, 22), "tac_pos": Vector3(-0.04, 0.02, 0.07), "tac_rot": Vector3(46, 14, -14)},
	"sniper": {"hip_pos": Vector3(0.12, -0.13, -0.40), "sprint_pos": Vector3(0.03, -0.06, 0.06), "sprint_rot": Vector3(-20, 40, 22), "tac_pos": Vector3(-0.04, 0.02, 0.07), "tac_rot": Vector3(44, 14, -14)},
	"dmr": {"hip_pos": Vector3(0.115, -0.128, -0.38), "sprint_pos": Vector3(0.03, -0.06, 0.05), "sprint_rot": Vector3(-20, 38, 22), "tac_pos": Vector3(-0.04, 0.02, 0.07), "tac_rot": Vector3(46, 14, -14)},
	"pistol": {"hip_pos": Vector3(0.1, -0.1, -0.32), "sprint_pos": Vector3(0.0, -0.06, 0.05), "sprint_rot": Vector3(-35, 20, 10), "tac_pos": Vector3(-0.04, 0.03, 0.06), "tac_rot": Vector3(55, 10, -5)},
}
