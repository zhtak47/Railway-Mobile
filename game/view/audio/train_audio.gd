extends RefCounted

# Keep the train out of the combat/radio voice pool. No decoder or sample creation while moving.
const Samples := preload("res://view/audio/train_samples.gd")
const JOINT_M := 15.0
const AXLE_M := 2.25
# Steam only: metres between the four exhaust beats of one driver turn.
# The eight new steam engines are quarter-circumference steps for their
# drivers. Diesels deliberately stay out of this table and use the diesel loop.
const EXHAUST_M := {
	"loco_wren": 0.93, "loco_foundry": 1.08, "loco_merlin": 1.60, "loco_titan": 1.35,
	"loco_c11": 1.18, "loco_js": 1.08, "loco_d51": 1.10, "loco_br52": 1.10,
	"loco_p36": 1.45, "loco_j611": 1.59, "loco_ad60": 1.10, "loco_bigboy": 1.37,
}
var players := {}
var _last_m := 0.0
var _last_time := -1.0
var _turn := 0.0
var _pull := 0.0
var _force_sign := 0
var _slack_left := 0.0
var _brake_peak := 0.0
var _joint_hold_m := 0.0
var _pending_wheel := 0
var _duck := 0.0


func setup(host: Node, streams: Dictionary) -> void:
	var clips := Samples.samples().duplicate()
	for key in ["train_diesel_loop", "train_carriage_loop", "train_curve_squeal", "couple_clank"]:
		if streams.has(key):
			clips[key] = streams[key]
	for key: String in clips:
		var player := AudioStreamPlayer.new()
		player.stream = clips[key]
		player.volume_db = -60.0
		player.max_polyphony = 3 if key in ["exhaust", "exhaust_return"] else 1
		host.add_child(player)
		players[key] = player


func stop() -> void:
	for player: AudioStreamPlayer in players.values():
		if player.playing:
			player.stop()
	_last_time = -1.0
	_pull = 0.0
	_force_sign = 0
	_slack_left = 0.0
	_brake_peak = 0.0
	_joint_hold_m = 0.0
	_pending_wheel = 0


func track_hit() -> void:
	# The western frogs and salt bridge emit their exact contacts after the controller update.
	_pending_wheel = 0
	_joint_hold_m = JOINT_M + AXLE_M
	players.wheel.stop()


func _hit(key: String, db: float, pitch: float) -> void:
	var p: AudioStreamPlayer = players.get(key)
	if p != null:
		p.volume_db = db - _duck
		p.pitch_scale = pitch
		p.play()


func _loop(key: String, gain: float, pitch: float, dt: float) -> void:
	var p: AudioStreamPlayer = players.get(key)
	if p == null or (gain <= 0.0 and not p.playing):
		return
	var blend := 1.0 - exp(-24.0 * dt)
	var volume := lerpf(p.volume_linear if p.playing else 0.0, gain * db_to_linear(-_duck), blend)
	if volume < 0.0005:
		p.stop()
		return
	p.volume_linear = volume
	p.pitch_scale = lerpf(p.pitch_scale, pitch, blend) if p.playing else pitch
	if not p.playing:
		p.play()


func mix(speed: float, ratio: float, turn: float, kind: String, drive: float, brake: float, duck: float, dt: float) -> void:
	_duck = duck
	var moving := smoothstep(0.02, 3.0, speed)
	var rolling := db_to_linear(lerpf(-26.0, -9.0, ratio)) * moving
	_loop("train_carriage_loop", rolling, lerpf(0.78, 1.18, ratio), dt)
	var curve := clampf((turn - 0.22) * 1.5, 0.0, 1.0)
	var flange := smoothstep(0.09, 0.17, ratio) * smoothstep(0.0, 0.12, curve)
	_loop("train_curve_squeal", flange * db_to_linear(lerpf(-22.0, -10.0, curve)), 1.0, dt)
	# The prime mover follows demand with governor lag. The motor follows axle speed.
	_pull = lerpf(_pull, drive, 1.0 - exp(-dt * (5.5 if drive > _pull else 3.6)))
	var diesel := 0.0
	if kind in ["diesel", "dual"]:
		diesel = moving * (0.068 + 0.33*_pull + 0.045*ratio)
		if kind == "dual":
			diesel *= 0.46 - 0.28*ratio
	_loop("train_diesel_loop", diesel, 0.78 + 0.41*_pull + 0.05*ratio, dt)
	var motor := 0.0
	if kind in ["electric", "dual"]:
		motor = moving * (0.021*ratio + 0.18*drive + 0.085*brake)
		if kind == "dual":
			motor *= 0.79 + 0.31*ratio
	_loop("motor", motor, 0.56 + 1.93*ratio, dt)
	_loop("shoes", moving * brake * (0.21 + 0.11*(1.0 - ratio)), 0.75 + 0.43*ratio, dt)


func update(sim: SimulationWorld, loco: Dictionary, ratio: float, turn: float, duck: float, dt: float) -> void:
	var train := sim.player
	var speed := absf(train.speed_kmh)
	var target := train.target_speed_kmh
	var kind: String = loco.propulsion if loco.has("propulsion") else sim.bundle.locos[loco.catalog_id].propulsion
	# Older checkpoints may not have the two effort fields until the next physics tick.
	var slowing := not sim.coasting and (absf(target) < speed or target * train.speed_kmh < 0.0)
	var brake := clampf(loco.get("brake_effort", (1.0 if sim.emergency_braking else 0.65) if slowing else 0.0), 0.0, 1.0)
	var drive := clampf(loco.get("drive_effort", sim.power_kw / maxf(1.0, loco.power_kw)), 0.0, 1.0)
	if sim.coasting or sim.fuel_pct <= 0.0 or speed == 0.0:
		drive = 0.0
	if speed == 0.0:
		brake = 0.0
	# Use continuous rail-tape coordinates, including across junctions and in reverse.
	var metres := float(loco.center_u) / (3.6 * sim.units_per_kmh)
	var elapsed := sim.sim_time - _last_time
	var travelled := absf(metres - _last_m)
	var fresh := _last_time < 0.0 or elapsed < 0.0 or elapsed > 0.3 or travelled > 0.5 + 42.0*elapsed
	# Frames between fixed simulation ticks do not imply that the curve has ended.
	if fresh or elapsed > 0.0:
		_turn = turn
	mix(speed, ratio, _turn, kind, drive, brake, duck, dt)
	if fresh:
		_force_sign = 0
		_brake_peak = 0.0
		_joint_hold_m = 0.0
		_pending_wheel = 0
	elif speed > 0.0:
		_wheels(loco, kind, drive, ratio, metres, travelled)
	else:
		_pending_wheel = 0
	_last_m = metres
	_last_time = sim.sim_time

	_slack_left = maxf(0.0, _slack_left - dt)
	var force := train.coupler_load(drive,brake)
	if absf(force) > 0.10:
		var direction := 1 if force > 0.0 else -1
		if not fresh and train.cars.size() > 1 and direction != _force_sign and _slack_left <= 0.0:
			_hit("couple_clank", -19.0 + 4.0*absf(force), 0.78 if brake > drive else 0.95)
			_slack_left = 0.32
		_force_sign = direction
	elif speed == 0.0 or sim.coasting or (drive == 0.0 and brake == 0.0):
		_force_sign = 0
	_brake_peak = maxf(_brake_peak, brake)
	if brake < 0.04 and _brake_peak > 0.14:
		_hit("release", -20.0 + 7.0*_brake_peak, 1.06 - 0.18*_brake_peak)
		_brake_peak = 0.0


func _wheels(loco: Dictionary, kind: String, drive: float, ratio: float, metres: float, travelled: float) -> void:
	_joint_hold_m = maxf(0.0, _joint_hold_m - travelled)
	# Delay the generic wheel by one render frame to give placed contacts priority.
	if _pending_wheel != 0:
		_hit("wheel", -21.0 + 9.0*ratio - (2.0 if _pending_wheel == 2 else 0.0), 0.92 if _pending_wheel == 1 else 1.09)
		_pending_wheel = 0
	if _joint_hold_m <= 0.0:
		if floori(_last_m/JOINT_M) != floori(metres/JOINT_M):
			_pending_wheel = 1
		elif floori((_last_m-AXLE_M)/JOINT_M) != floori((metres-AXLE_M)/JOINT_M):
			_pending_wheel = 2
	if kind != "steam" or drive <= 0.0:
		return
	# Four beats per driver revolution. Never replay a backlog after a slow frame.
	var step_m: float = EXHAUST_M.get(loco.catalog_id, 1.22)
	var beat := floori(metres / step_m)
	var previous := floori(_last_m / step_m)
	if beat != previous:
		var accent := 1.6 if posmod(beat, 4) == 0 else (-0.4 if beat % 2 == 0 else -1.6)
		_hit("exhaust" if beat % 2 == 0 else "exhaust_return", -15.0 + 10.0*sqrt(drive) - 5.0*ratio + accent,
				0.81 + 0.43*ratio + 0.025*accent)
