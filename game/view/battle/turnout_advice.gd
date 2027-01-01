extends RefCounted

const LOCK_WINDOW_SEC: float = 3.0
const STATIONARY_KMH: float = 1.0
const MIN_NEAR_DIST: float = 120.0
const NEAR_CLEARANCE_MULT: float = 2.0
const MAX_TRACE_STEPS: int = 64
const MAX_TITLE_LEN: int = 12
const MAX_BODY_LEN: int = 19


# Follow the same end and branch as the Q command. A read-only walk never throws spring switches.
static func advice(sim: SimulationWorld, node_id: String) -> Dictionary:
	var graph := sim.graph
	if not sim.return_switch.is_empty() or not graph.nodes.has(node_id):
		return _hidden()
	var node: Dictionary = graph.nodes[node_id]
	var branches: Array = node.branches
	if branches.size() < 2:
		return _hidden()
	var travel_sign := sim.get_active_travel_sign()
	var tip := sim.player.get_front_bumper_loc(graph) if travel_sign > 0 else sim.player.get_rear_bumper_loc(graph)
	var cur_edge := String(tip.edge_id)
	var cur_dir := int(tip.dir) * travel_sign
	var speed := absf(sim.player.speed_kmh)
	var is_moving := speed >= STATIONARY_KMH
	var speed_ups := speed * sim.units_per_kmh
	var clearance := graph.clearance_radius
	var limit := speed_ups * LOCK_WINDOW_SEC if is_moving else maxf(clearance * NEAR_CLEARANCE_MULT, MIN_NEAR_DIST)
	var distance := graph.get_edge_length(cur_edge) - float(tip.raw_s) if cur_dir > 0 else float(tip.raw_s)
	for step in MAX_TRACE_STEPS:
		if distance > limit + clearance:
			return _hidden()
		var exit_id := graph.get_exit_node(cur_edge, cur_dir)
		if exit_id == node_id:
			if cur_edge != node.trunk:
				return _hidden()
			var eta := maxf(distance - clearance, 0.0) / speed_ups if is_moving else 0.0
			var locked := String(node.locked_by) != ""
			var idx := int(node.switch_index)
			var cur := _clean_label(graph.edges[branches[idx]].label, "当前线")
			var other := _clean_label(graph.edges[branches[(idx + 1) % branches.size()]].label, "旁线")
			return {"show": true, "locked": locked,
				"title": _build_title(_clean_label(node.label, "前方道岔"), locked, is_moving, eta),
				"body": _build_body(cur, other, locked)}
		var result := graph.step_across_node(exit_id, cur_edge, false)
		if result.blocked:
			break
		cur_edge = result.edge_id
		cur_dir = result.dir
		distance += graph.get_edge_length(cur_edge)
	return _hidden()


static func thrown(node_label: String, route_label: String) -> String:
	var n: String = _clean_label(node_label, "道岔")
	var r: String = _clean_label(route_label, "目标线")
	return "%s已切向%s" % [n, r]


static func cleared(label: String) -> String:
	var n: String = _clean_label(label, "道岔")
	return "%s已退清，可按Q改线" % n


static func locked_text() -> String:
	return "道岔已锁，退清后再按Q"


static func camera_mode(mode: int) -> String:
	match mode:
		0:
			return "边缘探视 · 关（按V切换）"
		1:
			return "边缘探视 · 轻（按V切换）"
		2:
			return "边缘探视 · 标准（按V切换）"
		_:
			return "边缘探视 · 关（按V切换）"


static func _hidden() -> Dictionary:
	return {
		"show": false,
		"title": "",
		"body": "",
		"locked": false,
	}


static func _build_title(node_name: String, is_locked: bool, is_moving: bool, eta_lock_sec: float) -> String:
	if is_locked:
		return _clip(node_name, MAX_TITLE_LEN - 3) + "·已锁"
	if is_moving and eta_lock_sec <= LOCK_WINDOW_SEC:
		var sec_int: int = maxi(1, int(ceilf(eta_lock_sec)))
		var suffix: String = "·约%d秒锁" % sec_int
		return _clip(node_name, MAX_TITLE_LEN - suffix.length()) + suffix
	return _clip(node_name, MAX_TITLE_LEN - 3) + "·可切"


static func _build_body(cur_route: String, next_route: String, is_locked: bool) -> String:
	if is_locked:
		var tail: String = "，退清后按Q"
		return "通" + _clip(cur_route, MAX_BODY_LEN - 1 - tail.length()) + tail
	if cur_route == next_route:
		var same_tail: String = "，按Q切另股"
		return "正通" + _clip(cur_route, MAX_BODY_LEN - 2 - same_tail.length()) + same_tail
	var budget: int = MAX_BODY_LEN - 5
	var cur_txt: String = cur_route
	var next_txt: String = next_route
	if cur_txt.length() + next_txt.length() > budget:
		var half: int = budget >> 1
		var cur_max: int = mini(cur_txt.length(), maxi(half, budget - next_txt.length()))
		var next_max: int = mini(next_txt.length(), budget - cur_max)
		cur_txt = _clip(cur_txt, cur_max)
		next_txt = _clip(next_txt, next_max)
	return "通%s，按Q改%s" % [cur_txt, next_txt]


static func _clean_label(raw: String, fallback: String) -> String:
	var s: String = raw.strip_edges()
	if s.is_empty():
		return fallback
	for i: int in range(s.length()):
		if s.unicode_at(i) > 127:
			return s
	return fallback


static func _clip(text: String, max_len: int) -> String:
	if max_len <= 0:
		return ""
	if text.length() <= max_len:
		return text
	return text.substr(0, max_len)
