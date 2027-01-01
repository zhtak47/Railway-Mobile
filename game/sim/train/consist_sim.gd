class_name SimConsist
extends RefCounted

const CONTACT_EPSILON := 1e-7

var id: String = ""
var is_player: bool = false
var no_auto_couple: bool = false
var cars: Array[Dictionary] = []
var tape: Array[Dictionary] = []
var front_bumper_u: float = 0.0
var speed_kmh: float = 0.0
var target_speed_kmh: float = 0.0
# Signed positions and velocity always refer to the occupied rail tape.
# Only the driver's controls and instruments change with the selected cab.
var rear_cab := false
var throttle_index: int = 0  # SimulationWorld selects neutral from the loaded notches.


func initialize_on_edge(
	consist_id: String,
	graph: SimTrackGraph,
	edge_id: String,
	lead_car_center_s: float,
	dir: int,
	car_list: Array[Dictionary],
	player_flag: bool = false
) -> void:
	id = consist_id
	is_player = player_flag
	cars = car_list.duplicate(true)
	var edge_len := graph.get_edge_length(edge_id)
	tape = [{
		"edge_id": edge_id,
		"dir": 1 if dir >= 0 else -1,
		"start_u": 0.0,
		"end_u": edge_len,
	}]
	var lead_half := 0.5 * float(cars[0]["length"]) if not cars.is_empty() else 0.0
	front_bumper_u = lead_car_center_s + lead_half
	# A car dropped with its centre on a junction can straddle two edges.
	extend_tape_forward_for_coupling(graph, 0.0)
	front_bumper_u = minf(front_bumper_u, tape.back().end_u)
	_ensure_rear_coverage(graph)
	if rear_bumper_u() < float(tape[0].start_u):
		front_bumper_u = float(tape[0].start_u) + total_length()
		extend_tape_forward_for_coupling(graph, 0.0)
	refresh_poses(graph)


func total_length() -> float:
	if cars.is_empty():
		return 0.0
	var total := 0.0
	for i in range(cars.size()):
		total += float(cars[i]["length"])
		if i < cars.size() - 1:
			total += float(cars[i].get("coupler_gap", 10.0))
	return total


func rear_bumper_u() -> float:
	return front_bumper_u - total_length()


static func car_weight(car: Dictionary) -> float:
	var w := float(car.get("weight",0.0))
	for item: Dictionary in car.get("turrets",[]):
		w += float(item.get("weight",0.0))
	return w


func total_weight() -> float:
	var w := 0.0
	for c in cars:
		w += car_weight(c)
	return w


func find_loco() -> Dictionary:
	for c in cars:
		if String(c.get("kind", "")) == "loco":
			return c
	return {}


func has_rear_loco() -> bool:
	return has_car_instance("loco_rear")


# Positive draft means a stretched coupling. A leading locomotive pulls,
# a reversing single locomotive pushes. During a cab change the old motion
# must brake to zero before the new cab can take up the load.
func coupler_load(drive: float, brake: float) -> float:
	if is_zero_approx(speed_kmh): return 0.0
	if speed_kmh * target_speed_kmh < 0.0 and brake > 0.0:
		return -brake
	return (drive - brake) * signf(speed_kmh) * cab_sign()


func cab_sign() -> int:
	return -1 if rear_cab else 1


func driving_loco() -> Dictionary:
	if rear_cab:
		for car in cars:
			if car.get("faces_back", false):
				return car
	return find_loco()


func has_car_instance(inst_id: String) -> bool:
	for c in cars:
		if String(c.get("instance_id", "")) == inst_id:
			return true
	return false


func get_car_by_instance(inst_id: String) -> Dictionary:
	for c in cars:
		if String(c.get("instance_id", "")) == inst_id:
			return c
	return {}


func _ensure_rear_coverage(graph: SimTrackGraph) -> void:
	_extend_to(graph, -1, rear_bumper_u(), false, [])


func extend_tape_forward_for_coupling(graph: SimTrackGraph, extra_u: float) -> void:
	_extend_to(graph, 1, front_bumper_u + extra_u, false, [])


func stop_ahead(graph: SimTrackGraph, travel_sign: int, max_distance: float = INF) -> Dictionary:
	return _look_ahead(graph, travel_sign, max_distance, "", 0.0)


func distance_ahead(graph: SimTrackGraph, travel_sign: int, edge_id: String, raw_s: float,
		max_distance: float = INF) -> float:
	if not graph.edges.has(edge_id) or raw_s < 0.0 or raw_s > graph.get_edge_length(edge_id):
		return INF
	return _look_ahead(graph, travel_sign, max_distance, edge_id, raw_s).get("distance", INF)


func _look_ahead(graph: SimTrackGraph, travel_sign: int, max_distance: float,
		target_edge: String, target_s: float) -> Dictionary:
	if tape.is_empty() or cars.is_empty() or travel_sign not in [-1, 1]:
		return {}
	var tip := get_front_bumper_loc(graph) if travel_sign > 0 else get_rear_bumper_loc(graph)
	var eid: String = tip.edge_id
	var direction := int(tip.dir) * travel_sign
	var raw: float = tip.raw_s
	var distance := 0.0
	# With fixed points there are only two directed states per edge. Cycles have no stop.
	for i in graph.edges.size() * 2 + 1:
		if eid == target_edge:
			var delta := (target_s - raw) * direction
			if delta >= 0.0 and distance + delta <= max_distance:
				return {"distance":distance + delta}
		distance += graph.get_edge_length(eid) - raw if direction > 0 else raw
		if distance > max_distance:
			break
		var node := graph.get_exit_node(eid, direction)
		var step := graph.step_across_node(node, eid, false)
		if step.blocked:
			if target_edge.is_empty():
				return {"node_id":node, "node_type":step.node_type, "distance":distance,
					"travel_sign":travel_sign, "edge_id":eid}
			break
		eid = step.edge_id
		direction = step.dir
		raw = 0.0 if direction > 0 else graph.get_edge_length(eid)
	return {}


func locate_u(graph: SimTrackGraph, u: float) -> Dictionary:
	if tape.is_empty():
		return {"pos": Vector2.ZERO, "angle": 0.0, "edge_id": "", "s_along_dir": 0.0, "raw_s": 0.0, "dir": 1}
	var clamped_u := clampf(u, float(tape[0]["start_u"]), float(tape.back()["end_u"]))
	var seg: Dictionary = tape.back()
	for item in tape:
		if clamped_u <= float(item["end_u"]) + 1e-4:
			seg = item
			break
	var s_dir := clampf(clamped_u - float(seg["start_u"]), 0.0, float(seg["end_u"]) - float(seg["start_u"]))
	var eid := String(seg["edge_id"])
	var d := int(seg["dir"])
	var sampled := graph.sample_directed(eid, s_dir, d)
	if is_player and graph.yard.choice>0 and eid==graph.yard.edge:
		graph.yard.locate(sampled,d)
	sampled["edge_id"] = eid
	sampled["s_along_dir"] = s_dir
	sampled["dir"] = d
	return sampled


# Grow only across the boundary being reached. Preview/placement must not throw points.
func _extend_to(graph: SimTrackGraph, travel_sign: int, target_u: float,
		moving: bool, events: Array[Dictionary]) -> Dictionary:
	if not is_finite(target_u):
		return {}
	while not tape.is_empty():
		var seg: Dictionary = tape.back() if travel_sign > 0 else tape[0]
		var boundary: float = seg.end_u if travel_sign > 0 else seg.start_u
		var overrun := (target_u - boundary) * travel_sign
		# Summing many curved lengths in opposite orders can differ by a few ulps.
		if overrun < -CONTACT_EPSILON:
			break
		var node := graph.get_exit_node(seg.edge_id, int(seg.dir) * travel_sign)
		if overrun <= 0.0 and (not moving or graph.nodes[node].type not in ["buffer", "end"]):
			break
		var step := graph.step_across_node(node, seg.edge_id, moving)
		if step.blocked:
			step.travel_sign = travel_sign
			return step
		if step.get("realigned", false):
			events.append({"type":"SWITCH_REALIGNED", "node_id":node, "switch_index":step.switch_index})
		var length := graph.get_edge_length(step.edge_id)
		if length <= 0.0:
			return {"blocked":true, "node_id":node, "node_type":"end", "travel_sign":travel_sign}
		if travel_sign > 0:
			tape.push_back({"edge_id":step.edge_id, "dir":step.dir,
				"start_u":boundary, "end_u":boundary + length})
		else:
			tape.push_front({"edge_id":step.edge_id, "dir":-int(step.dir),
				"start_u":boundary - length, "end_u":boundary})
	return {}


func advance_distance(graph: SimTrackGraph, du: float) -> Dictionary:
	var events: Array[Dictionary] = []
	var blocked_info: Dictionary = {}
	if absf(du) > CONTACT_EPSILON and is_finite(du) and not tape.is_empty():
		var sign_u := 1 if du > 0.0 else -1
		var target := (front_bumper_u if sign_u > 0 else rear_bumper_u()) + du
		blocked_info = _extend_to(graph, sign_u, target, true, events)
		if not blocked_info.is_empty():
			target = tape.back().end_u if sign_u > 0 else tape[0].start_u
		front_bumper_u = target if sign_u > 0 else target + total_length()
	refresh_poses(graph)
	return {"events": events, "blocked": blocked_info}


func _prune_tape() -> void:
	if tape.size() <= 1:
		return
	var rear := rear_bumper_u()
	while tape.size() > 1 and float(tape[0].end_u) <= rear:
		tape.pop_front()
	while tape.size() > 1 and float(tape.back().start_u) >= front_bumper_u:
		tape.pop_back()


func refresh_poses(graph: SimTrackGraph) -> void:
	# Coupling or dropping a car can clear a branch without any forward motion.
	_prune_tape()
	var cursor_u := front_bumper_u
	for i in range(cars.size()):
		var c: Dictionary = cars[i]
		var clen := float(c["length"])
		var front_u := cursor_u
		var center_u := cursor_u - 0.5 * clen
		var rear_u := cursor_u - clen
		var bogie_off := 0.32 * clen
		var b_front := locate_u(graph, center_u + bogie_off)
		var b_rear := locate_u(graph, center_u - bogie_off)
		var center_loc := locate_u(graph, center_u)
		var pf: Vector2 = b_front["pos"]
		var pr: Vector2 = b_rear["pos"]
		c["front_u"] = front_u
		c["center_u"] = center_u
		c["rear_u"] = rear_u
		c["pos"] = 0.5 * (pf + pr)
		c["angle"] = (pf - pr).angle() if pf.distance_squared_to(pr) > 1e-4 else float(center_loc["angle"])
		if c.get("faces_back", false):
			c["angle"] = wrapf(float(c.angle) + PI, -PI, PI)
		c["edge_id"] = String(center_loc["edge_id"])
		c["raw_s"] = float(center_loc["raw_s"])
		c["dir"] = int(center_loc["dir"])
		if i < cars.size() - 1:
			cursor_u = rear_u - float(c.get("coupler_gap", 10.0))


func get_front_bumper_loc(graph: SimTrackGraph) -> Dictionary:
	return locate_u(graph, front_bumper_u)


func get_rear_bumper_loc(graph: SimTrackGraph) -> Dictionary:
	return locate_u(graph, rear_bumper_u())




func overlaps_node_clearance(graph: SimTrackGraph, node_id: String, radius: float) -> bool:
	if cars.is_empty() or tape.is_empty():
		return false
	var u_lo := rear_bumper_u()
	var u_hi := front_bumper_u
	for seg in tape:
		var s0 := maxf(u_lo, float(seg["start_u"]))
		var s1 := minf(u_hi, float(seg["end_u"]))
		if s1 < s0:
			continue
		var eid := String(seg["edge_id"])
		var e: Dictionary = graph.edges[eid]
		var elen := float(e["length"])
		var d := int(seg["dir"])
		var d0 := s0 - float(seg["start_u"])
		var d1 := s1 - float(seg["start_u"])
		var raw_a := d0 if d >= 0 else (elen - d1)
		var raw_b := d1 if d >= 0 else (elen - d0)
		if String(e["from"]) == node_id and raw_a <= radius:
			return true
		if String(e["to"]) == node_id and raw_b >= elen - radius:
			return true
	return false


func to_snapshot() -> Dictionary:
	return {
		"id": id,
		"is_player": is_player,
		"no_auto_couple": no_auto_couple,
		"rear_cab": rear_cab,
		"cars": cars.duplicate(true),
		"tape": tape.duplicate(true),
		"front_bumper_u": front_bumper_u,
		"speed_kmh": speed_kmh,
		"target_speed_kmh": target_speed_kmh,
		"throttle_index": throttle_index,
	}


static func from_snapshot(snap: Dictionary, graph: SimTrackGraph) -> SimConsist:
	var c := SimConsist.new()
	c.id = String(snap["id"])
	c.is_player = bool(snap["is_player"])
	c.no_auto_couple = bool(snap["no_auto_couple"])
	c.cars.assign(snap["cars"].duplicate(true))
	c.rear_cab = snap.get("rear_cab", false) and c.has_rear_loco()
	c.tape.assign(snap["tape"].duplicate(true))
	c.front_bumper_u = float(snap["front_bumper_u"])
	c.speed_kmh = float(snap["speed_kmh"])
	c.target_speed_kmh = float(snap["target_speed_kmh"])
	c.throttle_index = int(snap["throttle_index"])
	c.refresh_poses(graph)
	return c
