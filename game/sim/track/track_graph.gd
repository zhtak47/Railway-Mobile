class_name SimTrackGraph
extends RefCounted

const Home := preload("res://sim/mission/home_routes.gd")
var yard := Home.new()
var nodes: Dictionary = {}
var edges: Dictionary = {}
var clearance_radius: float = 60.0


func build_from_level(level_doc: Dictionary, default_clearance: float = 60.0) -> void:
	nodes.clear()
	edges.clear()
	clearance_radius = float(level_doc.get("turnout_clearance_radius", default_clearance))

	for n: Dictionary in level_doc.get("nodes", []):
		var nid := String(n["id"])
		var p: Array = n["pos"]
		nodes[nid] = {
			"id": nid,
			"type": String(n.get("type", "pass")),
			"pos": Vector2(float(p[0]), float(p[1])),
			"label": String(n.get("label", nid)),
			"trunk": String(n.get("trunk", "")),
			"branches": n.get("branches", []).duplicate(),
			"default_branch": int(n.get("default_branch", 0)),
			"switch_index": int(n.get("default_branch", 0)),
			"locked_by": "",
			"max_arrival_kmh": float(n.get("max_arrival_kmh", 25.0)),
		}

	for e: Dictionary in level_doc.get("edges", []):
		var eid := String(e["id"])
		var raw_pts: Array = e["points"]
		var pts := sample_catmull_rom(raw_pts, 16.0)
		if level_doc.get("snap_endpoints",false):
			# Pin the shared tips on large coordinates after single precision interpolation.
			pts[0] = nodes[e.from].pos
			pts[-1] = nodes[e.to].pos
		var cum := PackedFloat64Array()
		cum.resize(pts.size())
		cum[0] = 0.0
		for i in range(1, pts.size()):
			cum[i] = cum[i - 1] + pts[i - 1].distance_to(pts[i])
		edges[eid] = {
			"id": eid,
			"label": e.get("label", ""),
			"from": String(e["from"]),
			"to": String(e["to"]),
			"pts": pts,
			"cum": cum,
			"length": cum[cum.size() - 1],
		}
	var directions := {}
	for node: Dictionary in nodes.values():
		if node.type == "junction" and edges.has(node.trunk) and edges.has_all(node.branches):
			directions[node.id] = _switch_tangent(node)
	# A surveyed horizontal throat keeps the straight loading road tangent at its turnout.
	for point: Dictionary in level_doc.get("nodes", []):
		if point.get("horizontal_throat",false) and directions.has(point.id):
			directions[point.id] = Vector2(signf(directions[point.id].x),0.0)
	# The classic oil lead has no straight between its two switches. Bias both
	# shared tangents toward the lead so that its centreline doesn't bulge.
	var lead: Dictionary = edges.get("e_yard_entry", {})
	var short_lead: bool = not lead.is_empty() and lead.length < 500.0 \
		and directions.has_all([lead.from, lead.to]) and edges.has("e_fort_line")
	if short_lead:
		var axis: Vector2 = nodes[lead.from].pos.direction_to(nodes[lead.to].pos)
		for junction in [lead.from, lead.to]:
			directions[junction] = directions[junction].slerp(axis, 0.28)
	for e: Dictionary in level_doc.get("edges", []):
		var edge: Dictionary = edges[e.id]
		var start := _exit_vector(edge.from, edge.id, directions)
		var finish := _exit_vector(edge.to, edge.id, directions)
		var control: Array = e.points
		if control.size() < 2:
			continue
		var head := _span(control[0], control[1]) if start != Vector2.ZERO else 0.0
		var tail := _span(control[-1], control[-2]) if finish != Vector2.ZERO else 0.0
		if head > 0 and tail > 0 and head + tail >= edge.length * 0.9:
			# A short lead needs one continuous curve between both switches.
			_fair_end(edge, 1, edge.length, start, -finish, short_lead and edge.id == "e_yard_entry")
		else:
			if head > 0:
				_fair_end(edge, 1, minf(head, edge.length * 0.85), start)
			if tail > 0:
				_fair_end(edge, -1, minf(tail, edge.length * 0.85), finish)
	# A signed span measures from the head (+) or tail (-). Ease sideways
	# after fairing, leaving the shared tip tangent and saved mileage intact.
	var easements: Dictionary = level_doc.get("track_easements", {})
	for id: String in easements:
		var spec: Array = easements[id]
		var lane: Dictionary = edges[id]
		var span := absf(spec[0])
		var offset := Vector2(spec[1],spec[2])
		var pts: PackedVector2Array = lane.pts
		for i in range(1,pts.size()-1):
			var d: float = lane.cum[i] if spec[0]>0 else lane.length-lane.cum[i]
			if d < span:
				var t := sin(PI*d/span)
				pts[i] += offset*t*t
		lane.pts = pts
		_spread_length_error(lane)
	if short_lead:
		_spread_length_error(edges.e_fort_line)
	if level_doc.get("grand", false) and edges.has_all(["e_west_outer", "e_west_loop"]):
		_spread_length_error(edges.e_west_outer)
		for zone in level_doc.get("zones", []):
			if zone.id == "z_pax_drop":
				# Cover the entrance curve and one long pair of cars. Keep D fixed.
				_spread_length_error(edges.e_west_loop, 0.0, minf(1600.0, zone.s_range[0]))
				_spread_length_error(edges.e_west_loop, zone.s_range[1])
				break

	yard=Home.new()
	yard.setup(self,level_doc)


# Absorb surplus arc length on open line, pinning the station and both endpoints.
func _spread_length_error(edge: Dictionary, after := 0.0, until := INF) -> void:
	var points: PackedVector2Array = edge.pts
	var distance: PackedFloat64Array = edge.cum
	var first := distance.bsearch(after)
	var last := distance.bsearch(until, false) - 1
	if first >= last:
		return
	var origin := distance[first]
	var target := distance[last]
	for i in range(first + 1, last + 1):
		distance[i] = distance[i - 1] + points[i - 1].distance_to(points[i])
	var arc := distance[last] - origin
	if arc <= 0.0:
		return
	var surplus := distance[last] - target
	# Too much easing on the short approach just moves the link stretch to mid-curve.
	var easing := 0.25 if is_finite(until) else 0.5
	for i in range(first + 1, last + 1):
		var t := (distance[i] - origin) / arc
		distance[i] -= surplus * lerpf(t, smoothstep(0.0, 1.0, t), easing)
	edge.cum = distance


static func _span(a: Array, b: Array) -> float:
	return clampf(Vector2(a[0], a[1]).distance_to(Vector2(b[0], b[1])), 440, 1360)


func _exit_vector(node: String, id: String, directions: Dictionary) -> Vector2:
	if not directions.has(node):
		return Vector2.ZERO
	return -directions[node] if nodes[node].trunk == id else directions[node]


# The common tangent bisects the extreme approach angles, sharing the
# deflection between stem and branches even at the tight yard turnouts.
func _switch_tangent(node: Dictionary) -> Vector2:
	var reference := 0.0
	var low := 0.0
	var high := 0.0
	for id in [node.trunk] + node.branches:
		var edge: Dictionary = edges[id]
		var dir := 1 if edge.from == node.id else -1
		var delta: Vector2 = sample_directed(id, minf(100, edge.length * 0.3), dir).pos - node.pos
		if id == node.trunk:
			reference = (-delta).angle()
		else:
			var difference := angle_difference(reference, delta.angle())
			low = minf(low, difference)
			high = maxf(high, difference)
	return Vector2.from_angle(reference + (low + high) * 0.5)


func _fair_end(edge: Dictionary, dir: int, span: float, tangent: Vector2, out := Vector2.ZERO, short_lead := false) -> void:
	if span < 24:
		return
	var pts: PackedVector2Array = edge.pts
	var cum: PackedFloat64Array = edge.cum
	var end := 0 if dir > 0 else pts.size() - 1
	var join := end
	if out != Vector2.ZERO:
		join = pts.size() - 1
	else:
		while absf(cum[join + dir] - cum[end]) <= span:
			join += dir
		out = (pts[join + dir] - pts[join - dir]).normalized()
	var start := pts[end]
	var finish := pts[join]
	var length := start.distance_to(finish)
	if length < 1.0:
		return
	var n := ceili(length / (3.0 if length < 500 else 8.0))
	var first := start + tangent * length * (0.30 if short_lead else 0.40)
	var last := finish - out * length * (0.35 if short_lead else (0.40 if span == edge.length else 0.33))
	var arc := PackedVector2Array([start])
	var distances := PackedFloat64Array([0])
	for i in range(1, n + 1):
		var pos := start.bezier_interpolate(first, last, finish, float(i) / n)
		distances.append(distances[-1] + arc[-1].distance_to(pos))
		arc.append(pos)
	# Preserve authored mileage outside this approach, including delivery marks,
	# bridge limits and the parked consist. Distribute the change by arc length.
	var scale := (cum[join] - cum[end]) / distances[-1]
	for i in distances.size():
		distances[i] = cum[end] + distances[i] * scale
	if dir > 0:
		arc.append_array(pts.slice(join + 1))
		distances.append_array(cum.slice(join + 1))
	else:
		arc.reverse()
		distances.reverse()
		var prefix := pts.slice(0, join)
		var before := cum.slice(0, join)
		prefix.append_array(arc)
		before.append_array(distances)
		arc = prefix
		distances = before
	edge.pts = arc
	edge.cum = distances


static func sample_catmull_rom(raw_pts: Array, step: float = 16.0) -> PackedVector2Array:
	var anchors: Array[Vector2] = []
	for p: Array in raw_pts:
		anchors.append(Vector2(float(p[0]), float(p[1])))
	var out := PackedVector2Array()
	if anchors.size() < 2:
		if anchors.size() == 1:
			out.append(anchors[0])
		return out
	if anchors.size() == 2:
		var n_seg := maxi(2, int(ceil(anchors[0].distance_to(anchors[1]) / step)))
		for k in range(n_seg + 1):
			out.append(anchors[0].lerp(anchors[1], float(k) / float(n_seg)))
		return out

	out.append(anchors[0])
	for i in range(anchors.size() - 1):
		var a := anchors[maxi(0, i - 1)]
		var b := anchors[i]
		var c := anchors[i + 1]
		var d := anchors[mini(anchors.size() - 1, i + 2)]
		var parts := maxi(4, int(ceil(b.distance_to(c) / step)))
		for k in range(1, parts + 1):
			var t := float(k) / float(parts)
			var t2 := t * t
			var t3 := t2 * t
			var q := 0.5 * (
				2.0 * b
				+ (-a + c) * t
				+ (2.0 * a - 5.0 * b + 4.0 * c - d) * t2
				+ (-a + 3.0 * b - 3.0 * c + d) * t3
			)
			out.append(q)
	return out


func get_edge_length(edge_id: String) -> float:
	return float(edges[edge_id]["length"])


func get_exit_node(edge_id: String, dir: int) -> String:
	var e: Dictionary = edges[edge_id]
	return String(e["to"]) if dir >= 0 else String(e["from"])


func get_entry_node(edge_id: String, dir: int) -> String:
	var e: Dictionary = edges[edge_id]
	return String(e["from"]) if dir >= 0 else String(e["to"])


func sample_raw_edge(edge_id: String, raw_s: float) -> Dictionary:
	var e: Dictionary = edges[edge_id]
	var pts: PackedVector2Array = e["pts"]
	var cum: PackedFloat64Array = e["cum"]
	var total: float = float(e["length"])
	var s := clampf(raw_s, 0.0, total)
	var lo := 0
	var hi := pts.size() - 1
	while lo + 1 < hi:
		var mid := (lo + hi) >> 1
		if cum[mid] <= s:
			lo = mid
		else:
			hi = mid
	var seg_len := cum[hi] - cum[lo]
	var t := 0.0 if seg_len <= 1e-6 else (s - cum[lo]) / seg_len
	var pos := pts[lo].lerp(pts[hi], t)
	var ang := (pts[hi] - pts[lo]).angle()
	return {"pos": pos, "angle": ang, "raw_s": s}


func sample_directed(edge_id: String, dist_along_dir: float, dir: int) -> Dictionary:
	var total := get_edge_length(edge_id)
	var raw_s := dist_along_dir if dir >= 0 else (total - dist_along_dir)
	var res := sample_raw_edge(edge_id, raw_s)
	if dir < 0:
		res["angle"] = wrapf(float(res["angle"]) + PI, -PI, PI)
	return res


func step_across_node(node_id: String, incoming_edge_id: String, apply_spring_switch: bool = true) -> Dictionary:
	var n: Dictionary = nodes.get(node_id, {})
	if n.is_empty():
		return {"blocked": true, "node_id": node_id, "node_type": "end"}
	var ntype := String(n["type"])
	if ntype == "buffer" or ntype == "end":
		return {"blocked": true, "node_id": node_id, "node_type": ntype}
	if ntype == "junction":
		var trunk := String(n["trunk"])
		var branches: Array = n["branches"]
		if incoming_edge_id == trunk:
			var sw := clampi(int(n["switch_index"]), 0, branches.size() - 1)
			if n.get("return_closed", false) and n.locked_by == "":
				sw = 0
			var next_eid := String(branches[sw])
			var next_e: Dictionary = edges[next_eid]
			var next_dir := 1 if String(next_e["from"]) == node_id else -1
			return {
				"blocked": false,
				"edge_id": next_eid,
				"dir": next_dir,
				"realigned": false,
				"node_id": node_id,
				"switch_index": sw,
			}
		var b_idx := -1
		for i in range(branches.size()):
			if String(branches[i]) == incoming_edge_id:
				b_idx = i
				break
		if b_idx >= 0:
			var realigned := int(n["switch_index"]) != b_idx
			if apply_spring_switch:
				n["switch_index"] = b_idx
			var next_e: Dictionary = edges[trunk]
			var next_dir := 1 if String(next_e["from"]) == node_id else -1
			return {
				"blocked": false,
				"edge_id": trunk,
				"dir": next_dir,
				"realigned": realigned and apply_spring_switch,
				"node_id": node_id,
				"switch_index": b_idx,
			}
	# Pass-through 2-edge node fallback
	for eid: String in edges.keys():
		if eid == incoming_edge_id:
			continue
		var cand: Dictionary = edges[eid]
		if String(cand["from"]) == node_id:
			return {"blocked": false, "edge_id": eid, "dir": 1, "realigned": false, "node_id": node_id}
		if String(cand["to"]) == node_id:
			return {"blocked": false, "edge_id": eid, "dir": -1, "realigned": false, "node_id": node_id}
	return {"blocked": true, "node_id": node_id, "node_type": "end"}


func toggle_switch(node_id: String, target_index: int = -1) -> Dictionary:
	if not nodes.has(node_id):
		return {"ok": false, "reason": "UNKNOWN_NODE"}
	var n: Dictionary = nodes[node_id]
	if String(n["type"]) != "junction":
		return {"ok": false, "reason": "NOT_JUNCTION"}
	if String(n["locked_by"]) != "":
		return {"ok": false, "reason": "LOCKED", "locked_by": String(n["locked_by"])}
	if n.get("return_closed", false):
		return {"ok": false, "reason": "RETURN_CLOSED"}
	var branches: Array = n["branches"]
	var next_idx := (int(n["switch_index"]) + 1) % branches.size() if target_index < 0 else clampi(target_index, 0, branches.size() - 1)
	n["switch_index"] = next_idx
	return {"ok": true, "node_id": node_id, "switch_index": next_idx, "branch_edge": String(branches[next_idx])}


func snapshot_switches() -> Dictionary:
	var out: Dictionary = {}
	if yard.choice!=0: out["@home"]={"switch_index":yard.choice,"locked_by":""}
	for nid: String in nodes.keys():
		var n: Dictionary = nodes[nid]
		if String(n["type"]) == "junction":
			out[nid] = {"switch_index": int(n["switch_index"]), "locked_by": String(n["locked_by"])}
	return out


func restore_switches(snap: Dictionary) -> void:
	yard.choice=clampi(int(snap.get("@home",{}).get("switch_index",0)),0,yard.roads.size())
	for nid: String in snap.keys():
		if nodes.has(nid):
			nodes[nid]["switch_index"] = int(snap[nid]["switch_index"])
			nodes[nid]["locked_by"] = String(snap[nid]["locked_by"])
