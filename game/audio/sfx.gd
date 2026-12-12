extends Node
const Prof := preload("res://game/util/prof.gd")
## Procedural sound effects. Every sound is synthesised at startup from noise,
## sine sweeps and envelopes, so the game ships without audio files.
## Drop an .ogg with the same name into res://assets/audio/ to override one.

const RATE := 22050

var _sounds: Dictionary = {}
var _players_2d: Array[AudioStreamPlayer] = []
var _players_3d: Array[AudioStreamPlayer3D] = []
var _next_2d: int = 0
var _next_3d: int = 0
var _rng := RandomNumberGenerator.new()
var _srng := RandomNumberGenerator.new()  # synthesis thread only
var _lib: Dictionary = {}
var _task_id: int = -1

# Footsteps
var player  # PlayerController
var _step_accum: float = 0.0


func _ready() -> void:
	_rng.seed = 1337
	for i in 12:
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_players_2d.append(p)
	for i in 14:
		var p3 := AudioStreamPlayer3D.new()
		p3.unit_size = 6.0
		p3.max_distance = 90.0
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(p3)
		_players_3d.append(p3)
	_srng.seed = 7
	# Generating every sound takes a while on phones: do it off the main thread.
	_task_id = WorkerThreadPool.add_task(_build_library, false, "Synthesise sounds")


# ------------------------------------------------------------------------------
# Playback
# ------------------------------------------------------------------------------

func has_sound(sound: String) -> bool:
	return _sounds.has(sound)


func _resolve(sound: String) -> String:
	if _sounds.has(sound):
		return sound
	# Real recordings missing? fall back to the synthesised shot.
	if sound.begins_with("shot_"):
		return "shot_pistol" if sound == "shot_pistol" else ("shot_smg" if sound == "shot_smg" else "shot_rifle")
	return sound


func _pick(sound: String) -> AudioStream:
	var v: Variant = _sounds.get(sound)
	if v is Array:
		var arr: Array = v
		return arr[_rng.randi() % arr.size()]
	return v as AudioStream


func play(sound: String, volume_db: float = 0.0, pitch_var: float = 0.06) -> void:
	sound = _resolve(sound)
	if not _sounds.has(sound):
		return
	var p := _players_2d[_next_2d]
	_next_2d = (_next_2d + 1) % _players_2d.size()
	p.stream = _pick(sound)
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + _rng.randf_range(-pitch_var, pitch_var)
	p.play()


func play_at(sound: String, pos: Vector3, volume_db: float = 0.0, pitch_var: float = 0.08) -> void:
	sound = _resolve(sound)
	if not _sounds.has(sound):
		return
	var p := _players_3d[_next_3d]
	_next_3d = (_next_3d + 1) % _players_3d.size()
	p.stream = _pick(sound)
	p.global_position = pos
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + _rng.randf_range(-pitch_var, pitch_var)
	p.play()


# ------------------------------------------------------------------------------
# Footsteps (driven by the player's movement)
# ------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	var _pt := Time.get_ticks_usec()
	_physics_process_body(delta)
	Prof.add("sfx", Time.get_ticks_usec() - _pt)


func _physics_process_body(delta: float) -> void:
	if player == null or not player.is_on_floor():
		_step_accum = 0.0
		return
	var speed: float = Vector2(player.velocity.x, player.velocity.z).length()
	var state: String = player.state_machine.get_state_name()
	if speed < 0.8 or state == "SLIDE" or state == "MANTLE":
		return
	var stride: float = 1.75
	var vol := -8.0
	if state == "SPRINT" or state == "TAC_SPRINT":
		stride = 2.3
		vol = -4.0
	elif state == "CROUCH":
		stride = 1.2
		vol = -16.0
	_step_accum += speed * delta
	if _step_accum >= stride:
		_step_accum = 0.0
		play("step_" + surface_under(player), vol, 0.1)


func surface_under(body: Node3D) -> String:
	var space := body.get_world_3d().direct_space_state
	var from := body.global_position + Vector3.UP * 0.3
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 0.8, 1, [body.get_rid()])
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return "concrete"
	return surface_of(hit.get("collider"))


static func surface_of(collider: Variant) -> String:
	if collider is Object and (collider as Object).has_meta("surface"):
		return String((collider as Object).get_meta("surface"))
	return "concrete"


# ------------------------------------------------------------------------------
# Synthesis
# ------------------------------------------------------------------------------
# A sound is a list of layers mixed together. Layer keys:
#   type: "noise" | "sine" | "click"
#   start, attack, decay (s) - exponential decay after attack
#   gain, freq, freq_end (sine), lp / lp_end (low-pass Hz), hp (high-pass Hz)
#   hold (s) - stay at full level before decaying

func _synth(duration: float, layers: Array) -> AudioStreamWAV:
	var n := int(duration * RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	buf.fill(0.0)
	for layer: Dictionary in layers:
		_render_layer(buf, layer)
	var peak := 0.0001
	for i in n:
		peak = maxf(peak, absf(buf[i]))
	var norm := minf(1.0, 0.95 / peak)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		# soft clip for punch
		var v := buf[i] * norm
		v = v / (1.0 + absf(v) * 0.3) * 1.3
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	return wav


func _render_layer(buf: PackedFloat32Array, l: Dictionary) -> void:
	var type: String = l.get("type", "noise")
	var start := int(float(l.get("start", 0.0)) * RATE)
	var attack: float = l.get("attack", 0.001)
	var hold: float = l.get("hold", 0.0)
	var decay: float = l.get("decay", 0.1)
	var gain: float = l.get("gain", 1.0)
	var freq: float = l.get("freq", 440.0)
	var freq_end: float = l.get("freq_end", freq)
	var lp: float = l.get("lp", 0.0)
	var lp_end: float = l.get("lp_end", lp)
	var hp: float = l.get("hp", 0.0)
	var length := int((attack + hold + decay * 5.0) * RATE)
	var lp_y := 0.0
	var hp_y := 0.0
	var phase := 0.0
	var hp_a := 1.0 - exp(-TAU * hp / RATE) if hp > 0.0 else 0.0
	for i in length:
		var idx := start + i
		if idx >= buf.size():
			break
		var t := float(i) / RATE
		var env: float
		if t < attack:
			env = t / attack
		elif t < attack + hold:
			env = 1.0
		else:
			env = exp(-(t - attack - hold) / decay)
		var u := clampf(t / (attack + hold + decay * 2.0), 0.0, 1.0)
		var x := 0.0
		match type:
			"noise":
				x = _srng.randf_range(-1.0, 1.0)
			"sine":
				var f := lerpf(freq, freq_end, u)
				phase += TAU * f / RATE
				x = sin(phase)
			"click":
				x = 1.0 if i < 3 else (_srng.randf_range(-1.0, 1.0) * exp(-float(i) / 30.0))
		if lp > 0.0:
			var cut := lerpf(lp, lp_end, u)
			var a := 1.0 - exp(-TAU * cut / RATE)
			lp_y += a * (x - lp_y)
			x = lp_y
		if hp > 0.0:
			hp_y += hp_a * (x - hp_y)
			x = x - hp_y
		buf[idx] += x * env * gain


func _variants(count: int, duration: float, layers_fn: Callable) -> Array:
	var arr: Array = []
	for v in count:
		arr.append(_synth(duration, layers_fn.call(v)))
	return arr


func _build_library() -> void:
	# Gunshots
	_lib["shot_rifle"] = _synth(0.7, [
		{"type": "click", "gain": 0.6},
		{"type": "noise", "decay": 0.05, "gain": 1.0, "lp": 7000.0, "lp_end": 2500.0},
		{"type": "noise", "attack": 0.004, "decay": 0.16, "gain": 0.45, "lp": 1400.0, "lp_end": 400.0},
		{"type": "sine", "decay": 0.09, "gain": 0.9, "freq": 130.0, "freq_end": 42.0},
	])
	_lib["shot_smg"] = _synth(0.5, [
		{"type": "click", "gain": 0.5},
		{"type": "noise", "decay": 0.035, "gain": 1.0, "lp": 8000.0, "lp_end": 3000.0},
		{"type": "noise", "attack": 0.003, "decay": 0.1, "gain": 0.35, "lp": 1700.0, "lp_end": 500.0},
		{"type": "sine", "decay": 0.06, "gain": 0.7, "freq": 160.0, "freq_end": 60.0},
	])
	_lib["shot_pistol"] = _synth(0.6, [
		{"type": "click", "gain": 0.6},
		{"type": "noise", "decay": 0.045, "gain": 1.0, "lp": 6000.0, "lp_end": 2200.0},
		{"type": "noise", "attack": 0.003, "decay": 0.13, "gain": 0.4, "lp": 1300.0, "lp_end": 380.0},
		{"type": "sine", "decay": 0.08, "gain": 0.85, "freq": 150.0, "freq_end": 48.0},
	])
	_lib["dry_fire"] = _synth(0.12, [
		{"type": "click", "gain": 0.6, "hp": 1500.0},
		{"type": "noise", "decay": 0.006, "gain": 0.4, "hp": 2500.0},
	])
	# Weapon handling
	_lib["mag_out"] = _synth(0.35, [
		{"type": "click", "gain": 0.5, "hp": 1200.0},
		{"type": "noise", "attack": 0.01, "decay": 0.05, "gain": 0.35, "lp": 2600.0, "hp": 300.0},
		{"type": "sine", "decay": 0.03, "gain": 0.12, "freq": 1900.0},
	])
	_lib["mag_in"] = _synth(0.35, [
		{"type": "noise", "decay": 0.02, "gain": 0.3, "lp": 3000.0, "hp": 400.0},
		{"type": "click", "start": 0.05, "gain": 0.8, "hp": 900.0},
		{"type": "sine", "start": 0.05, "decay": 0.04, "gain": 0.18, "freq": 1450.0},
		{"type": "click", "start": 0.075, "gain": 0.4, "hp": 1500.0},
	])
	_lib["bolt_back"] = _synth(0.3, [
		{"type": "noise", "attack": 0.01, "decay": 0.04, "gain": 0.4, "lp": 3500.0, "hp": 500.0},
		{"type": "click", "start": 0.055, "gain": 0.7, "hp": 1000.0},
		{"type": "sine", "start": 0.055, "decay": 0.04, "gain": 0.15, "freq": 2100.0},
	])
	_lib["bolt_fwd"] = _synth(0.35, [
		{"type": "click", "gain": 1.0, "hp": 700.0},
		{"type": "noise", "decay": 0.03, "gain": 0.4, "lp": 4500.0, "hp": 600.0},
		{"type": "sine", "decay": 0.06, "gain": 0.2, "freq": 2500.0},
		{"type": "sine", "decay": 0.05, "gain": 0.12, "freq": 3700.0},
	])
	_lib["rattle"] = _synth(0.4, [
		{"type": "click", "gain": 0.4, "hp": 1800.0},
		{"type": "click", "start": 0.04, "gain": 0.3, "hp": 2200.0},
		{"type": "click", "start": 0.09, "gain": 0.25, "hp": 2000.0},
		{"type": "noise", "attack": 0.01, "decay": 0.06, "gain": 0.15, "lp": 4000.0, "hp": 1200.0},
		{"type": "sine", "start": 0.04, "decay": 0.05, "gain": 0.08, "freq": 2900.0},
	])
	_lib["cloth"] = _variants(3, 0.5, func(v: int) -> Array:
		return [{"type": "noise", "attack": 0.05 + v * 0.02, "decay": 0.09, "gain": 0.3, "lp": 900.0 + v * 200.0, "hp": 150.0}])
	_lib["swish"] = _variants(2, 0.4, func(v: int) -> Array:
		return [{"type": "noise", "attack": 0.06, "decay": 0.06, "gain": 0.6, "lp": 500.0 + v * 300.0, "lp_end": 4500.0, "hp": 300.0}])
	_lib["spin"] = _synth(0.45, [
		{"type": "noise", "attack": 0.12, "decay": 0.07, "gain": 0.25, "lp": 1800.0, "lp_end": 3500.0, "hp": 500.0},
		{"type": "click", "start": 0.3, "gain": 0.35, "hp": 1500.0},
	])
	# Movement
	_lib["step_concrete"] = _variants(4, 0.25, func(v: int) -> Array:
		return [
			{"type": "noise", "attack": 0.003, "decay": 0.03, "gain": 0.6, "lp": 800.0 + v * 150.0},
			{"type": "noise", "start": 0.012, "decay": 0.02, "gain": 0.2, "hp": 2500.0},
			{"type": "sine", "decay": 0.03, "gain": 0.25, "freq": 90.0 + v * 8.0, "freq_end": 60.0},
		])
	_lib["step_metal"] = _variants(4, 0.35, func(v: int) -> Array:
		return [
			{"type": "noise", "attack": 0.002, "decay": 0.025, "gain": 0.5, "lp": 2800.0},
			{"type": "sine", "decay": 0.09, "gain": 0.12, "freq": 480.0 + v * 45.0},
			{"type": "sine", "decay": 0.06, "gain": 0.08, "freq": 1130.0 + v * 70.0},
			{"type": "sine", "decay": 0.04, "gain": 0.2, "freq": 110.0, "freq_end": 70.0},
		])
	_lib["step_wood"] = _variants(3, 0.25, func(v: int) -> Array:
		return [
			{"type": "noise", "attack": 0.002, "decay": 0.03, "gain": 0.5, "lp": 1200.0 + v * 100.0},
			{"type": "sine", "decay": 0.05, "gain": 0.3, "freq": 170.0 + v * 15.0, "freq_end": 120.0},
		])
	_lib["land"] = _synth(0.4, [
		{"type": "noise", "attack": 0.003, "decay": 0.07, "gain": 0.8, "lp": 650.0},
		{"type": "sine", "decay": 0.07, "gain": 0.6, "freq": 75.0, "freq_end": 45.0},
		{"type": "noise", "start": 0.03, "attack": 0.02, "decay": 0.08, "gain": 0.2, "lp": 1000.0},
	])
	_lib["jump"] = _synth(0.3, [
		{"type": "noise", "attack": 0.02, "decay": 0.06, "gain": 0.3, "lp": 1100.0, "hp": 200.0},
	])
	_lib["slide"] = _synth(1.0, [
		{"type": "noise", "attack": 0.03, "hold": 0.45, "decay": 0.12, "gain": 0.45, "lp": 1900.0, "lp_end": 900.0, "hp": 120.0},
		{"type": "noise", "attack": 0.02, "hold": 0.4, "decay": 0.1, "gain": 0.12, "hp": 3500.0},
	])
	# Impacts
	_lib["impact_concrete"] = _variants(3, 0.3, func(v: int) -> Array:
		return [
			{"type": "click", "gain": 0.5, "hp": 800.0},
			{"type": "noise", "decay": 0.03, "gain": 0.6, "lp": 3200.0 + v * 400.0},
			{"type": "noise", "start": 0.02, "decay": 0.06, "gain": 0.12, "hp": 3000.0},
		])
	_lib["impact_metal"] = _variants(3, 0.5, func(v: int) -> Array:
		return [
			{"type": "click", "gain": 0.7, "hp": 1000.0},
			{"type": "sine", "decay": 0.12, "gain": 0.35, "freq": 2600.0 + v * 300.0, "freq_end": 2500.0 + v * 300.0},
			{"type": "sine", "decay": 0.08, "gain": 0.2, "freq": 4100.0 + v * 250.0},
			{"type": "noise", "decay": 0.02, "gain": 0.3, "hp": 2000.0},
		])
	_lib["impact_wood"] = _variants(2, 0.3, func(v: int) -> Array:
		return [
			{"type": "sine", "decay": 0.04, "gain": 0.5, "freq": 320.0 + v * 40.0, "freq_end": 220.0},
			{"type": "noise", "decay": 0.035, "gain": 0.5, "lp": 1600.0},
		])
	_lib["impact_flesh"] = _synth(0.25, [
		{"type": "noise", "decay": 0.03, "gain": 0.6, "lp": 1200.0},
		{"type": "sine", "decay": 0.04, "gain": 0.4, "freq": 140.0, "freq_end": 80.0},
	])
	_lib["shell"] = _variants(4, 0.35, func(v: int) -> Array:
		return [
			{"type": "sine", "decay": 0.05, "gain": 0.3, "freq": 3000.0 + v * 350.0},
			{"type": "sine", "decay": 0.035, "gain": 0.18, "freq": 5200.0 + v * 260.0},
			{"type": "sine", "start": 0.06 + v * 0.01, "decay": 0.03, "gain": 0.15, "freq": 3300.0 + v * 300.0},
		])
	_lib["knife_hit"] = _synth(0.3, [
		{"type": "noise", "decay": 0.03, "gain": 0.6, "lp": 2000.0},
		{"type": "sine", "decay": 0.05, "gain": 0.4, "freq": 220.0, "freq_end": 120.0},
	])
	_lib["target_down"] = _synth(0.6, [
		{"type": "click", "gain": 0.6},
		{"type": "sine", "decay": 0.15, "gain": 0.35, "freq": 420.0, "freq_end": 380.0},
		{"type": "sine", "decay": 0.1, "gain": 0.2, "freq": 1150.0},
		{"type": "noise", "start": 0.12, "decay": 0.05, "gain": 0.3, "lp": 900.0},
	])
	_lib["explosion"] = _synth(2.2, [
		{"type": "click", "gain": 1.0},
		{"type": "noise", "attack": 0.003, "decay": 0.25, "gain": 1.0, "lp": 2200.0, "lp_end": 300.0},
		{"type": "noise", "attack": 0.01, "decay": 0.6, "gain": 0.6, "lp": 500.0, "lp_end": 120.0},
		{"type": "sine", "decay": 0.35, "gain": 1.0, "freq": 70.0, "freq_end": 28.0},
		{"type": "noise", "start": 0.05, "decay": 0.25, "gain": 0.15, "hp": 3000.0},
	])
	_lib["grenade_bounce"] = _variants(2, 0.25, func(v: int) -> Array:
		return [
			{"type": "click", "gain": 0.5, "hp": 600.0},
			{"type": "sine", "decay": 0.04, "gain": 0.3, "freq": 900.0 + v * 140.0},
			{"type": "noise", "decay": 0.02, "gain": 0.3, "lp": 2500.0},
		])
	_lib["pin"] = _synth(0.3, [
		{"type": "click", "gain": 0.5, "hp": 2000.0},
		{"type": "sine", "decay": 0.05, "gain": 0.25, "freq": 3200.0},
		{"type": "click", "start": 0.12, "gain": 0.4, "hp": 1500.0},
		{"type": "sine", "start": 0.12, "decay": 0.04, "gain": 0.2, "freq": 2400.0},
	])
	_lib["whiz"] = _synth(0.25, [
		{"type": "noise", "attack": 0.03, "decay": 0.04, "gain": 0.5, "lp": 3000.0, "lp_end": 900.0, "hp": 700.0},
	])
	_lib["hurt"] = _variants(2, 0.3, func(v: int) -> Array:
		return [
			{"type": "sine", "decay": 0.06, "gain": 0.6, "freq": 110.0 + v * 15.0, "freq_end": 60.0},
			{"type": "noise", "decay": 0.04, "gain": 0.5, "lp": 900.0},
		])
	_lib["death"] = _synth(0.9, [
		{"type": "sine", "decay": 0.25, "gain": 0.6, "freq": 220.0, "freq_end": 70.0},
		{"type": "noise", "attack": 0.02, "decay": 0.2, "gain": 0.3, "lp": 600.0},
	])
	# UI
	_lib["hitmarker"] = _synth(0.12, [
		{"type": "click", "gain": 0.4, "hp": 2000.0},
		{"type": "sine", "decay": 0.025, "gain": 0.4, "freq": 1900.0},
	])
	_lib["headshot"] = _synth(0.2, [
		{"type": "sine", "decay": 0.04, "gain": 0.45, "freq": 2600.0},
		{"type": "sine", "start": 0.03, "decay": 0.05, "gain": 0.3, "freq": 3400.0},
	])
	_lib["kill"] = _synth(0.35, [
		{"type": "sine", "decay": 0.08, "gain": 0.5, "freq": 1100.0, "freq_end": 1700.0},
		{"type": "sine", "start": 0.06, "decay": 0.08, "gain": 0.35, "freq": 1700.0},
	])
	# Evo guns: spirit summon (rising shimmer), roar, kill chime and level-up fanfare.
	_lib["evo_summon"] = _synth(1.4, [
		{"type": "noise", "attack": 0.35, "decay": 0.25, "gain": 0.35, "lp": 600.0, "lp_end": 6000.0, "hp": 300.0},
		{"type": "sine", "attack": 0.3, "decay": 0.3, "gain": 0.3, "freq": 220.0, "freq_end": 880.0},
		{"type": "sine", "start": 0.15, "attack": 0.25, "decay": 0.3, "gain": 0.2, "freq": 330.0, "freq_end": 1320.0},
		{"type": "sine", "start": 0.55, "decay": 0.25, "gain": 0.25, "freq": 1760.0},
	])
	_lib["evo_roar"] = _synth(1.2, [
		{"type": "noise", "attack": 0.06, "hold": 0.25, "decay": 0.2, "gain": 0.7, "lp": 900.0, "lp_end": 300.0},
		{"type": "sine", "attack": 0.05, "hold": 0.2, "decay": 0.2, "gain": 0.6, "freq": 140.0, "freq_end": 70.0},
		{"type": "sine", "attack": 0.05, "hold": 0.2, "decay": 0.2, "gain": 0.3, "freq": 210.0, "freq_end": 95.0},
	])
	_lib["evo_kill"] = _synth(0.9, [
		{"type": "sine", "decay": 0.12, "gain": 0.45, "freq": 880.0, "freq_end": 1320.0},
		{"type": "sine", "start": 0.07, "decay": 0.16, "gain": 0.4, "freq": 1320.0, "freq_end": 1760.0},
		{"type": "sine", "start": 0.14, "decay": 0.25, "gain": 0.35, "freq": 2640.0},
		{"type": "noise", "attack": 0.02, "decay": 0.18, "gain": 0.3, "lp": 5000.0, "lp_end": 1200.0, "hp": 800.0},
	])
	_lib["evo_level"] = _synth(1.3, [
		{"type": "sine", "decay": 0.15, "gain": 0.4, "freq": 523.0},
		{"type": "sine", "start": 0.12, "decay": 0.15, "gain": 0.4, "freq": 659.0},
		{"type": "sine", "start": 0.24, "decay": 0.15, "gain": 0.4, "freq": 784.0},
		{"type": "sine", "start": 0.36, "decay": 0.35, "gain": 0.5, "freq": 1047.0},
		{"type": "noise", "start": 0.36, "attack": 0.05, "decay": 0.3, "gain": 0.2, "lp": 8000.0, "hp": 3000.0},
	])
	# Evo reload moments.
	_lib["evo_zap"] = _synth(0.5, [
		{"type": "noise", "attack": 0.002, "decay": 0.06, "gain": 0.9, "hp": 2500.0},
		{"type": "noise", "start": 0.05, "attack": 0.002, "decay": 0.05, "gain": 0.6, "hp": 3500.0},
		{"type": "sine", "decay": 0.2, "gain": 0.3, "freq": 1800.0, "freq_end": 400.0},
	])
	_lib["evo_flame"] = _synth(0.7, [
		{"type": "noise", "attack": 0.05, "hold": 0.1, "decay": 0.3, "gain": 0.8, "lp": 2500.0, "lp_end": 500.0},
		{"type": "sine", "attack": 0.03, "decay": 0.25, "gain": 0.3, "freq": 110.0, "freq_end": 60.0},
	])
	_lib["evo_hiss"] = _synth(0.6, [
		{"type": "noise", "attack": 0.04, "hold": 0.12, "decay": 0.25, "gain": 0.6, "hp": 4000.0},
		{"type": "sine", "start": 0.05, "decay": 0.1, "gain": 0.2, "freq": 2400.0},
	])
	_lib["evo_frost"] = _synth(0.8, [
		{"type": "sine", "decay": 0.3, "gain": 0.35, "freq": 2093.0},
		{"type": "sine", "start": 0.04, "decay": 0.3, "gain": 0.3, "freq": 2637.0},
		{"type": "sine", "start": 0.08, "decay": 0.4, "gain": 0.25, "freq": 3136.0},
		{"type": "noise", "attack": 0.01, "decay": 0.15, "gain": 0.25, "hp": 6000.0},
	])
	# Imperial Seraph reload moment: a bright choir-like chord with a shimmer.
	_lib["evo_choir"] = _synth(1.1, [
		{"type": "sine", "attack": 0.08, "hold": 0.15, "decay": 0.3, "gain": 0.3, "freq": 523.0},
		{"type": "sine", "attack": 0.1, "hold": 0.15, "decay": 0.3, "gain": 0.25, "freq": 659.0},
		{"type": "sine", "attack": 0.12, "hold": 0.15, "decay": 0.32, "gain": 0.22, "freq": 784.0},
		{"type": "sine", "start": 0.1, "attack": 0.1, "decay": 0.35, "gain": 0.18, "freq": 1568.0},
		{"type": "noise", "attack": 0.15, "decay": 0.3, "gain": 0.12, "hp": 6000.0},
	])
	# Seraph reload: magazine dissolving (falling shimmer) and the new one
	# forming (rising arpeggio of chimes into the choir on lock).
	_lib["evo_seraph_dissolve"] = _synth(0.7, [
		{"type": "sine", "decay": 0.25, "gain": 0.25, "freq": 2637.0, "freq_end": 1318.0},
		{"type": "sine", "start": 0.05, "decay": 0.25, "gain": 0.2, "freq": 2093.0, "freq_end": 1046.0},
		{"type": "noise", "attack": 0.02, "decay": 0.3, "gain": 0.18, "hp": 6000.0},
	])
	_lib["evo_seraph_rise"] = _synth(0.9, [
		{"type": "sine", "decay": 0.18, "gain": 0.22, "freq": 784.0},
		{"type": "sine", "start": 0.09, "decay": 0.18, "gain": 0.22, "freq": 988.0},
		{"type": "sine", "start": 0.18, "decay": 0.2, "gain": 0.22, "freq": 1175.0},
		{"type": "sine", "start": 0.27, "decay": 0.25, "gain": 0.24, "freq": 1568.0},
		{"type": "noise", "attack": 0.3, "decay": 0.12, "gain": 0.14, "hp": 5000.0},
	])
	# Themed layers for every Evo gun (LV2+): a short tail on each shot, and
	# reload sounds that replace the plain magazine clicks.
	var themes := {
		"wolf": {"tail": [{"type": "noise", "attack": 0.003, "decay": 0.04, "gain": 0.5, "hp": 3000.0}, {"type": "sine", "decay": 0.08, "gain": 0.25, "freq": 2200.0, "freq_end": 600.0}],
			"out": [{"type": "noise", "decay": 0.05, "gain": 0.6, "hp": 2800.0}, {"type": "sine", "decay": 0.12, "gain": 0.3, "freq": 1500.0, "freq_end": 500.0}],
			"in": [{"type": "click", "gain": 0.7}, {"type": "noise", "start": 0.02, "decay": 0.06, "gain": 0.6, "hp": 3500.0}, {"type": "sine", "start": 0.02, "decay": 0.15, "gain": 0.3, "freq": 900.0, "freq_end": 2400.0}]},
		"dragon": {"tail": [{"type": "noise", "attack": 0.01, "decay": 0.09, "gain": 0.45, "lp": 1800.0, "lp_end": 400.0}],
			"out": [{"type": "noise", "attack": 0.02, "decay": 0.12, "gain": 0.6, "lp": 2200.0, "lp_end": 500.0}],
			"in": [{"type": "click", "gain": 0.8}, {"type": "sine", "decay": 0.12, "gain": 0.5, "freq": 150.0, "freq_end": 70.0}, {"type": "noise", "start": 0.01, "decay": 0.12, "gain": 0.4, "lp": 1600.0}]},
		"viper": {"tail": [{"type": "noise", "attack": 0.005, "decay": 0.05, "gain": 0.35, "hp": 5000.0}],
			"out": [{"type": "noise", "attack": 0.02, "hold": 0.05, "decay": 0.08, "gain": 0.5, "hp": 4500.0}],
			"in": [{"type": "click", "gain": 0.7}, {"type": "noise", "start": 0.01, "attack": 0.01, "decay": 0.1, "gain": 0.45, "hp": 4500.0}]},
		"phoenix": {"tail": [{"type": "sine", "decay": 0.07, "gain": 0.25, "freq": 3136.0}, {"type": "noise", "decay": 0.03, "gain": 0.25, "hp": 6500.0}],
			"out": [{"type": "sine", "decay": 0.12, "gain": 0.3, "freq": 2637.0}, {"type": "noise", "decay": 0.05, "gain": 0.3, "hp": 6000.0}],
			"in": [{"type": "click", "gain": 0.7}, {"type": "sine", "start": 0.01, "decay": 0.18, "gain": 0.35, "freq": 2093.0}, {"type": "sine", "start": 0.05, "decay": 0.2, "gain": 0.25, "freq": 3136.0}]},
		"seraph": {"tail": [{"type": "sine", "decay": 0.06, "gain": 0.22, "freq": 1568.0}, {"type": "sine", "decay": 0.06, "gain": 0.16, "freq": 2093.0}, {"type": "noise", "decay": 0.025, "gain": 0.2, "hp": 5000.0}],
			"out": [{"type": "sine", "attack": 0.01, "decay": 0.12, "gain": 0.3, "freq": 1047.0, "freq_end": 1568.0}, {"type": "noise", "decay": 0.05, "gain": 0.25, "hp": 5000.0}],
			"in": [{"type": "click", "gain": 0.7}, {"type": "sine", "start": 0.01, "decay": 0.2, "gain": 0.3, "freq": 1568.0}, {"type": "sine", "start": 0.04, "decay": 0.25, "gain": 0.25, "freq": 2093.0}, {"type": "sine", "start": 0.08, "decay": 0.3, "gain": 0.2, "freq": 2637.0}]},
	}
	for an: String in themes.keys():
		var t: Dictionary = themes[an]
		_lib["evo_tail_" + an] = _synth(0.3, t["tail"])
		_lib["evo_magout_" + an] = _synth(0.4, t["out"])
		_lib["evo_magin_" + an] = _synth(0.5, t["in"])
	# Blood-crystal heal: palm slice, needle jab, crystal draining.
	_lib["heal_slice"] = _synth(0.35, [
		{"type": "noise", "attack": 0.02, "decay": 0.06, "gain": 0.6, "hp": 3500.0, "lp": 9000.0},
		{"type": "sine", "attack": 0.01, "decay": 0.08, "gain": 0.25, "freq": 1800.0, "freq_end": 900.0},
	])
	_lib["heal_jab"] = _synth(0.45, [
		{"type": "click", "gain": 0.5},
		{"type": "noise", "decay": 0.04, "gain": 0.6, "lp": 1800.0},
		{"type": "sine", "decay": 0.12, "gain": 0.5, "freq": 160.0, "freq_end": 70.0},
		{"type": "sine", "start": 0.03, "decay": 0.2, "gain": 0.2, "freq": 1760.0},
	])
	_lib["heal_drain"] = _synth(1.0, [
		{"type": "sine", "attack": 0.3, "hold": 0.3, "decay": 0.12, "gain": 0.3, "freq": 220.0, "freq_end": 660.0},
		{"type": "sine", "attack": 0.3, "hold": 0.3, "decay": 0.12, "gain": 0.15, "freq": 440.0, "freq_end": 1320.0},
		{"type": "noise", "attack": 0.2, "hold": 0.4, "decay": 0.1, "gain": 0.08, "lp": 1200.0},
	])
	_load_overrides()
	call_deferred("_library_ready")


func _notification(what: int) -> void:
	# Never let the node be freed while the synth thread still uses it.
	if what == NOTIFICATION_PREDELETE or what == NOTIFICATION_EXIT_TREE:
		if _task_id >= 0:
			WorkerThreadPool.wait_for_task_completion(_task_id)
			_task_id = -1


func _library_ready() -> void:
	_sounds = _lib
	if _task_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_task_id = -1


func _load_overrides() -> void:
	var dir := DirAccess.open("res://assets/audio")
	if dir == null:
		return
	for f in dir.get_files():
		# Exported games list imported files as "name.ogg.import".
		var name := f.trim_suffix(".import")
		if name.ends_with(".ogg"):
			var stream := load("res://assets/audio/" + name) as AudioStream
			if stream != null:
				_lib[name.get_basename()] = stream
