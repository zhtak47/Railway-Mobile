class_name SoundController
extends Node

var _manifest: Dictionary = {}
var _streams: Dictionary = {}
var _sfx_pool: Array[AudioStreamPlayer] = []
var _train := preload("res://view/audio/train_audio.gd").new()
var _music := AudioStreamPlayer.new()
var _music_fade: Tween
var _menu_active := false
var _battle_music := AudioStreamPlayer.new()
var _battle_key := "battle_theme"
var _battle_fade: Tween
var _battle_active := false
var _victory_music := AudioStreamPlayer.new()
var _victory_fade: Tween
var _victory_active := false
var _effects_bus: StringName = &"Master"
var _vehicle_bus: StringName = &"Master"
# Returning to the depot mutes field effects independently of the score.
var muted: bool = false
var _next_sound := {}
var _priority_left := 0.0
var _rolling_speed := 0.0
const ORDINARY := 10


func _ready() -> void:
	_load_manifest()
	_music.stream = _streams.get("menu_theme")
	_battle_music.stream = _streams.get(_battle_key)
	_victory_music.stream = _streams.get("victory_theme")
	for player: AudioStreamPlayer in [_music, _battle_music, _victory_music]:
		player.volume_linear = 0.0
		player.process_mode = PROCESS_MODE_ALWAYS
		add_child(player)
	_streams.dispatch_alert = _dispatch_alert()
	_streams.notice = _dispatch_alert(true)
	for i in range(ORDINARY + 2):
		var p := AudioStreamPlayer.new()
		add_child(p)
		_sfx_pool.append(p)
	_train.setup(self, _streams)


# The title installs the player's mix before the first musical fade. The depot's
# field-only mute and the ducking of voice priorities remain independent.
func route_mix(music: StringName, vehicle: StringName, effects: StringName) -> void:
	_effects_bus = effects
	_vehicle_bus = vehicle
	for player: AudioStreamPlayer in [_music, _battle_music, _victory_music]:
		player.bus = music
	for player: AudioStreamPlayer in _train.players.values():
		player.bus = vehicle


# Short radio cue, distinct from a crossing bell. Generated once on setup.
func _dispatch_alert(notice := false) -> AudioStreamWAV:
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate = 22050
	var samples := PackedByteArray()
	var count := 4410 if notice else 8820
	samples.resize(2 * count)
	for i in count:
		var t := float(i % 4410) / clip.mix_rate
		var env := smoothstep(0,0.009,t) * (1.0 - smoothstep(0.07,0.155,t))
		var wave := 0.58 * sin(TAU * t * 523.25) if notice else sin(TAU * t * (698.0 if i < 4410 else 932.0))
		samples.encode_s16(2*i, roundi(7900.0 * env * wave))
	clip.data = samples
	return clip


func _load_manifest() -> void:
	var path := "res://data/audio_manifest.json"
	if not FileAccess.file_exists(path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	_manifest = parsed.get("sounds", {})
	for key in _manifest.keys():
		var entry: Dictionary = _manifest[key]
		var res_path: String = entry.get("path", "")
		if res_path != "" and ResourceLoader.exists(res_path):
			var s: AudioStream = load(res_path)
			if s != null:
				if entry.get("loop", false):
					if s is AudioStreamMP3:
						(s as AudioStreamMP3).loop = true
					elif s is AudioStreamOggVorbis:
						(s as AudioStreamOggVorbis).loop = true
					elif s is AudioStreamWAV:
						(s as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
				if entry.has("variants"):
					var bank := AudioStreamRandomizer.new()
					bank.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
					bank.add_stream(-1, s)
					for variant_path: String in entry.variants:
						bank.add_stream(-1, load(variant_path))
					s = bank
				_streams[key] = s


func set_menu_music(active: bool) -> void:
	if active:
		_train.stop()
		_end_trip()
	if active == _menu_active or not _music.stream:
		return
	_menu_active = active
	_music_fade = _fade_music(_music, _music_fade, active, _manifest.menu_theme.volume_db)


func _fade_music(player: AudioStreamPlayer, previous: Tween, active: bool, db: float) -> Tween:
	if previous:
		previous.kill()
	if active:
		if not player.has_stream_playback():
			player.play()
		player.stream_paused = false
	# The editor and the second line disable the host scene during the fade.
	var fade := player.create_tween()
	fade.tween_property(player, "volume_linear", db_to_linear(db) if active else 0.0, 0.4 if active else 0.25)
	if not active:
		fade.tween_callback(player.set_stream_paused.bind(true))
	return fade


func set_victory_music(active: bool) -> void:
	if active == _victory_active or not _victory_music.stream or (active and muted):
		return
	_victory_active = active
	if _victory_fade:
		_victory_fade.kill()
	_victory_fade = _victory_music.create_tween()
	if active:
		# The whistle is a separate cue. Start the orchestra on the same beat.
		_victory_music.volume_linear = 0.0
		_victory_music.play()
		_victory_fade.tween_property(_victory_music, "volume_linear", db_to_linear(_manifest.victory_theme.volume_db), 0.08)
	else:
		_victory_fade.tween_property(_victory_music, "volume_linear", 0.0, 0.38)
		_victory_fade.tween_callback(_victory_music.stop)


func _end_trip() -> void:
	set_victory_music(false)
	_battle_active = false
	if _battle_fade:
		_battle_fade.kill()
		_battle_fade = null
	_battle_music.stop()
	_battle_music.volume_linear = 0.0


func reset_battle_audio() -> void:
	set_victory_music(false)
	_train.stop()
	_next_sound.clear()
	_priority_left = 0.0
	for player in _sfx_pool:
		player.stop()


func set_muted(value: bool) -> void:
	muted = value
	if muted:
		_end_trip()
		reset_battle_audio()


func play_sfx(key: String, pitch_jitter: float = 0.05) -> void:
	_play_clip(key, pitch_jitter, 0.0, 0.0)


func play_rail_joint(key: String, pitch: float, trim_db: float) -> void:
	_train.track_hit()
	# Joint timing follows track position. Only the weight of each beat changes with speed.
	var weight := smoothstep(0.0, 0.85, _rolling_speed)
	var trim := trim_db + lerpf(-5.0, 2.0, weight)
	_play_clip(key, 0.0, pitch * lerpf(0.93, 1.04, weight), trim - (5.0 if _priority_left > 0.0 else 0.0))


func _voice(key: String, reserved: bool) -> AudioStreamPlayer:
	if reserved and key == "dispatch_alert":
		return _sfx_pool[ORDINARY + 1]
	if reserved and key == "crossing_bell":
		return _sfx_pool[ORDINARY]
	var weakest: AudioStreamPlayer
	for i in ORDINARY:
		var p := _sfx_pool[i]
		if not p.playing:
			return p
		var replaceable: bool = key == "cargo_strike" and p.stream != _streams.cargo_strike
		if key.begins_with("manual_") and p.stream in [_streams.far_exchange, _streams.near_ally, _streams.near_enemy]:
			replaceable = true
		if replaceable:
			if weakest == null or p.volume_db < weakest.volume_db:
				weakest = p
	return weakest


func _play_clip(key: String, jitter: float, pitch: float, trim_db: float, pan := 0.0) -> void:
	if muted or not _streams.has(key):
		return
	var p := _voice(key, pitch <= 0.0)
	if p == null:
		return
	if p.playing:
		if p.stream == _streams[key]:
			return
		p.stop()
	if key in ["cargo_strike", "dispatch_alert"]:
		_priority_left = 0.42
		for voice in _sfx_pool:
			if voice.playing and (voice.stream == _streams.explosion_heavy or voice.stream == _streams.manual_heavy):
				voice.volume_db = minf(voice.volume_db, -14.0)
	var entry: Dictionary = _manifest.get(key, {})
	# Latch direction at onset. Reused voices return to centre for radio and crew cues.
	if key.begins_with("train_") or key in ["switch_throw","couple_clank","deck_hit","earth_hit","water_hit","buffer_thud"]:
		p.bus = _vehicle_bus
	else:
		p.bus = &"FieldLeft" if pan < -0.2 else (&"FieldRight" if pan > 0.2 else _effects_bus)
	p.stream = _streams[key]
	p.volume_db = float(entry.get("volume_db", -4.0)) + trim_db
	p.pitch_scale = pitch if pitch > 0.0 else randf_range(1.0 - jitter, 1.0 + jitter)
	p.play()


func _due(key: String, now: float, interval: float) -> bool:
	if muted or now + 0.000001 < float(_next_sound.get(key, -1.0)):
		return false
	_next_sound[key] = now + interval
	return true


static func manual_style(item: Dictionary) -> String:
	match item.get("family", ""):
		"攻坚", "重炮": return "manual_heavy"
		"控场", "勤务": return "manual_pulse"
		"追击": return "manual_rapid"
		"主炮": return "manual_rapid" if item.get("burst_count", 1) > 1 else "manual_main"
	return ""


func manual_action(style: String, now: float) -> void:
	var key := "cannon_fire" if style.is_empty() else style
	if _due(key, now, 0.045):
		_play_clip(key, 0.035, 0.0, -6.0 if _priority_left > 0.0 else 0.0)


func manual_contact(hit: String, now: float) -> void:
	if _priority_left > 0.0:
		return
	var key := "player_contact" if hit == "enemy" else "structure_contact"
	if _due(key, now, 0.09):
		play_sfx(key, 0.045)


func car_strike(ev: Dictionary, sim: SimulationWorld) -> void:
	for car in sim.player.cars:
		if car.instance_id != ev.car_instance_id:
			continue
		var cargo: bool = String(car.role).begins_with("mission_") or car.role == "freight"
		if _due("car/" + String(ev.car_instance_id), sim.sim_time, 11.0 / 60.0 if cargo else 0.35):
			play_sfx("cargo_strike" if cargo else "armor_hit", 0.012 if cargo else 0.06)
		return


func field_sound(key: String, pos: Vector2, sim: SimulationWorld, view := Rect2()) -> void:
	if muted or not sim.is_visible(pos):
		return
	var distance := INF
	var offset := 0.0
	for car in sim.player.cars:
		var d := pos.distance_to(car.pos)
		if car.hp > 0 and d < distance:
			distance = d
			offset = pos.x - car.pos.x
	var blast := key == "explosion_heavy"
	var reach := 800.0 if blast else 400.0
	if distance > reach:
		# Only visible, distant exchanges follow the camera. Never layer them over a close cue.
		if key not in ["near_ally", "near_enemy"] or not view.has_point(pos):
			return
		if _priority_left > 0.0:
			return
		var free := 0
		for i in ORDINARY:
			var voice := _sfx_pool[i]
			if not voice.playing:
				free += 1
			elif voice.stream == _streams.far_exchange:
				return
		if free >= 3 and _due("far_exchange", sim.sim_time, 0.45):
			var pan := 2.0 * (pos.x - view.get_center().x) / view.size.x
			_play_clip("far_exchange", 0.035, 0.0, -7.0 * smoothstep(400, 750, distance), pan)
		return
	if not _due(key, sim.sim_time, 0.10 if blast else 0.15):
		return
	var trim := -15.0 * smoothstep(65.0, reach, distance)
	if _priority_left > 0.0:
		trim -= 8.0 if blast else 4.0
	_play_clip(key, 0.075, 0.0, trim, offset / reach)


func update_train_state(sim: SimulationWorld, active: bool, curve_rate: float, dt: float) -> void:
	# Assign only on a change of line. Reassigning the same stream restarts it on resume.
	if active and not _battle_active:
		var salt: bool = sim.bundle.level.get("id") == "level_02_salt"
		var track := "salt_battle_theme" if salt and _streams.has("salt_battle_theme") else "battle_theme"
		if track != _battle_key:
			_battle_key = track
			_battle_music.stream = _streams.get(track)
	var loco := sim.player.find_loco() if active else {}
	if not _train_active(active and not loco.is_empty(), dt):
		return
	_rolling_speed = clampf(absf(sim.player.speed_kmh) / maxf(1.0, loco.max_speed_kmh), 0.0, 1.0)
	_train.update(sim, loco, _rolling_speed, absf(curve_rate), 5.0 * smoothstep(0.0, 0.30, _priority_left), dt)


# Compatibility for the perspective preview and the salt line's explicit stop.
func update_train_loops(speed_kmh: float, max_speed_kmh: float, angular_rate: float, active: bool, diesel: bool) -> void:
	var dt := get_process_delta_time()
	if not _train_active(active, dt):
		return
	_rolling_speed = clampf(absf(speed_kmh) / maxf(1.0, max_speed_kmh), 0.0, 1.0)
	_train.mix(absf(speed_kmh), _rolling_speed, angular_rate, "diesel" if diesel else "",
			_rolling_speed, 0.0, 5.0 * smoothstep(0.0, 0.30, _priority_left), dt)


func _train_active(active: bool, dt: float) -> bool:
	# Both missions and editor playtests report driving state here, even at rest.
	var score := active and not muted and not _menu_active and not _victory_active
	if score != _battle_active and _battle_music.stream:
		_battle_active = score
		_battle_fade = _fade_music(_battle_music, _battle_fade, score, _manifest[_battle_key].volume_db)
	if not score:
		_train.stop()
		_rolling_speed = 0.0
		return false
	_priority_left = maxf(0.0, _priority_left - dt)
	return true


func stop_and_clear() -> void:
	# AudioServer releases stopped playbacks on its mixing thread, after stop() returns.
	var pending := _streams.values().map(func(stream: AudioStream): return weakref(stream))
	muted = true
	if _music_fade:
		_music_fade.kill()
	_music.stop()
	_music.stream = null
	_end_trip()
	_battle_music.stream = null
	if _victory_fade:
		_victory_fade.kill()
	_victory_music.stop()
	_victory_music.stream = null
	for p in _sfx_pool:
		p.stop()
		p.stream = null
	for lp: AudioStreamPlayer in _train.players.values():
		lp.stop()
		lp.stream = null
	_streams.clear()
	# Closing from a post-draw callback can spend the entire timeout finishing that frame.
	# Let the main loop resume before timing the mixer's release of the stopped streams.
	await get_tree().process_frame
	var deadline := Time.get_ticks_msec() + 500
	while pending.any(func(ref: WeakRef): return ref.get_ref() != null):
		if Time.get_ticks_msec() >= deadline:
			push_warning("Audio streams still referenced at shutdown")
			break
		await get_tree().process_frame
