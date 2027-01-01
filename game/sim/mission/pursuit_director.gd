extends RefCounted

# External squads follow normal waypoints. Only these clocks and counters live here.
const INTERVAL := [0.0, 0.0, 43.0, 32.0, 25.0, 19.0]
const TEMPO := [1.35, 1.0, 0.85, 0.70]
const LIMIT := [12, 18, 26, 34]
const MIN_SIZE := [0, 0, 2, 3, 4, 6]
const MAX_SIZE := [0, 0, 3, 4, 6, 8]
const MOTOR := [1, 3, 2, 4, 17, 6]
const FLIGHT := [57, 58, 59, 60]
const STATE := ["next_wave", "last_source", "last_air", "live_count", "peak", "first_wave", "waves",
	"opening_until", "warning_until", "warning_pos", "openings", "zones", "_red", "_next_area",
	"_next_update", "_previous_level", "_remaining", "_next_hit"]

var next_wave := 0.0
var last_source := ""
var last_air := false
var live_count := 0
var peak := 0
var first_wave := -1.0
var waves := 0
var opening_until := 0.0
var warning_until := 0.0
var warning_pos := Vector2.ZERO
var warning_radius := 220.0
var openings := 0
var zones := 0
var _red := false
var _next_area := 0.0
var _next_update := 0.0
var _previous_level := 0
var _remaining := 0
var _next_hit := 0.0


func reset() -> void:
	var fresh = get_script().new()
	for key in STATE:
		set(key, fresh.get(key))


func snapshot() -> Dictionary:
	var state := {}
	for key in STATE:
		state[key] = get(key)
	return state


func restore(state: Dictionary) -> void:
	reset()
	for key in STATE:
		if state.has(key):
			set(key, state[key])


func step(sim, level: int, score: int) -> void:
	if sim.phase != "playing":
		return
	var now: float = sim.sim_time
	if level < 2 and live_count == 0 and not _red and _previous_level < 2:
		return
	var loco: Dictionary = sim.player.find_loco()
	var protected := _station(sim, loco)
	_area(sim, loco, level, score, protected or sim.player.speed_kmh < 0)
	if sim.phase != "playing":
		return
	var interval: float = INTERVAL[level] * TEMPO[sim.difficulty_index]
	if level >= 2 and _previous_level != level:
		next_wave = minf(next_wave, now + interval)
		_next_update = now
	_previous_level = level
	if now + 0.000001 < _next_update:
		return
	_next_update = now + 0.5
	var nearby := _follow(sim, loco, protected)
	if level < 2 or protected:
		return
	var due := maxf(next_wave, opening_until)
	if now + 0.000001 < due:
		_next_update = minf(_next_update, due)
		return
	var room: int = LIMIT[sim.difficulty_index] - live_count
	# One overdue order at most. A free slot cannot generate a burst of queued waves.
	if room < MIN_SIZE[level] or nearby >= 12:
		return
	var count := mini(room, mini(MAX_SIZE[level], MIN_SIZE[level] + int(sim.difficulty_index >= 2) + int(sim.difficulty_index == 3)))
	_send(sim, loco, level, count)
	next_wave = now + interval


func _station(sim, loco: Dictionary) -> bool:
	var edge: String = loco.edge_id
	if edge == "e_start" or edge.begins_with("e_yard_") or sim.return_switch != "" or sim.buffer_retry_needed:
		return true
	if edge == "e_fort_line" and sim.graph.get_edge_length(edge) - loco.raw_s < 1800.0:
		return true
	if edge == "e_west_loop":
		for zone in sim.bundle.level.zones:
			if zone.id == "z_pax_drop":
				return loco.raw_s > zone.s_range[0] - 1300.0 and loco.raw_s < zone.s_range[1] + 1300.0
	return false


# Read the chosen route without aligning sprung points. A new turnout choice can
# change a destination, never a squad's position.
func _ahead(sim, loco: Dictionary, seconds: float) -> Vector2:
	var offset: float = absf(sim.player.speed_kmh) * sim.units_per_kmh * seconds
	var edge: String = loco.edge_id
	var heading: int = loco.dir * sim.get_active_travel_sign()
	var s: float = loco.raw_s
	for i in sim.graph.edges.size():
		var length: float = sim.graph.get_edge_length(edge)
		var left := length - s if heading > 0 else s
		if offset <= left:
			break
		var next: Dictionary = sim.graph.step_across_node(sim.graph.get_exit_node(edge, heading), edge, false)
		if next.blocked:
			offset = left
			break
		offset -= left
		edge = next.edge_id
		heading = next.dir
		s = 0.0 if heading > 0 else sim.graph.get_edge_length(edge)
	return sim.graph.sample_raw_edge(edge, s + heading * offset).pos


func _send(sim, loco: Dictionary, level: int, count: int) -> void:
	var bounds := Vector2(sim.bundle.level.map_size[0],sim.bundle.level.map_size[1])
	var south: bool = last_source == "north" if level >= 4 and last_source != "" else loco.pos.y > bounds.y * 0.5
	var y := bounds.y + 260.0 if south else -260.0
	var air := level >= 3 and not last_air
	# A bend can move the line far away from the edge during the approach.
	var target: Vector2 = loco.pos
	for i in 3:
		var eta := absf(y - target.y) / (190.0 if air else 128.0)
		target = _ahead(sim, loco, eta)
	var x := clampf(target.x, 600.0, bounds.x - 600.0)
	waves += 1
	last_source = "south" if south else "north"
	last_air = air
	if first_wave < 0:
		first_wave = sim.sim_time
	var aircraft := count if air and level < 5 else (3 if air else 0)
	for i in count:
		var flying := i < aircraft
		var pool := FLIGHT if flying else MOTOR
		var kind: int = pool[(i + waves - 1) % pool.size()]
		var spread := 125.0 * (i - (count - 1) * 0.5)
		var start := Vector2(x + spread, y)
		var path := [[start.x,start.y], [target.x + spread,target.y]]
		if flying:
			path.append([x + spread, bounds.y - y])
		sim._spawn_enemy_from_doc({"id":"pursuit_%d_%d" % [waves,i], "enemy_id":"enemy_c%02d" % kind,
			"source":"pursuit", "source_id":last_source, "waypoints":path})
		var unit: Dictionary = sim.active_enemies.back()
		unit.angle = start.direction_to(target).angle()
		unit.reward_cash = 0
		unit.expires = sim.sim_time + 105.0
		unit.flank = Vector2(spread, 104.0 if i % 2 else -104.0)
	live_count += count
	peak = maxi(peak, live_count)
	sim._emit("PURSUIT_WAVE", {"source_id":last_source, "air":air, "count":count, "level":level, "pos":Vector2(x,y)})


func _follow(sim, loco: Dictionary, protected: bool) -> int:
	var nearby := 0
	live_count = 0
	for unit in sim.active_enemies:
		if not unit.alive or unit.has("watch_delay"):
			continue
		var d: float = loco.pos.distance_to(unit.pos)
		if d < 750.0:
			nearby += 1
		if unit.get("source","") != "pursuit":
			continue
		if d > 2200.0 and sim.sim_time >= unit.expires:
			unit.alive = false
			unit.exit_reason = "lost_contact"
			continue
		live_count += 1
		if protected or unit.domain == "air" and unit.wp_index > 1:
			continue
		# Re-evaluate lateral travel only. Counting the distance already gained
		# along the corridor twice makes squads run ahead of the train forever.
		var time := minf(58.0, absf(unit.pos.y - loco.pos.y) / float(unit.move_speed))
		var target: Vector2 = _ahead(sim, loco, time) + unit.flank
		if unit.domain == "air" and d < 650.0:
			# Commit to a fly-through; do not orbit a parked train indefinitely.
			unit.waypoints[1] = target
			unit.waypoints[2].x = target.x + unit.flank.x
			unit.wp_index = 2
		else:
			unit.waypoints[1] = target
			unit.wp_index = 1
	return nearby


func _area(sim, loco: Dictionary, level: int, score: int, protected: bool) -> void:
	var now: float = sim.sim_time
	if score < 70:
		_red = false
		opening_until = 0.0
	if level == 5 and not _red:
		_red = true
		openings += 1
		opening_until = now + 15.0
		_next_area = maxf(_next_area, opening_until)
		sim._emit("RED_ALERT_OPEN", {"until":opening_until})
	if level != 5 or protected:
		if warning_until > 0 or _remaining > 0:
			_next_area = now + 18.0
		warning_until = 0.0
		_remaining = 0
		return
	if warning_until > 0.0 and now + 0.000001 >= warning_until:
		warning_until = 0.0
		_remaining = 4
		_next_hit = now
	elif not _remaining and warning_until == 0.0 and now + 0.000001 >= _next_area:
		warning_pos = _ahead(sim, loco, 4.0)
		warning_until = now + 4.0
		zones += 1
		sim._emit("AREA_WARNING", {"pos":warning_pos, "until":warning_until, "radius":warning_radius})
	if _remaining > 0 and now + 0.000001 >= _next_hit:
		_remaining -= 1
		_next_hit = now + 0.48
		var offset := Vector2(139.0 if _remaining else 0.0,0).rotated(zones + _remaining * 2.1)
		var spot := warning_pos + offset
		sim._impact({"side":"enemy", "angle":offset.angle(), "damage":5.0, "splash_radius":76.0}, spot, "ground")
		for car in sim.player.cars:
			if car.pos.distance_to(spot) <= 76.0:
				sim._damage_player_car(car, 5.0)
		if _remaining == 0:
			_next_area = now + 18.0
