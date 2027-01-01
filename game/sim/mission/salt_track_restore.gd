extends RefCounted

# Revision 1 moves the west approach points from E to ej, lengthens the oil
# sidings and moves the dispatch berth. Old tapes already store full edge arcs.
const REVISION := 1


static func upgrade(saved: Dictionary, graph: SimTrackGraph, spawn: Dictionary) -> Dictionary:
	if saved.has("salt_track_revision"):
		return saved if saved.salt_track_revision == REVISION else {}
	var snap := saved.duplicate(true)
	var points: Dictionary = snap.switches
	if points.has("E"):
		points["ej"] = points.E
		points.erase("E")
	# A train could be beyond the new junction before touching the old one.
	# Keep its incoming route available when the restored rear crosses ej.
	for section in snap.player.tape:
		if section.edge_id in ["l-E", "m-E"]:
			points["ej"] = {"switch_index": 0 if section.edge_id == "l-E" else 1, "locked_by": ""}
	var previous := graph.snapshot_switches()
	graph.restore_switches(points)
	var ok := true
	for group: Dictionary in [snap.player] + snap.static_consists:
		if not _rebase(group, graph, spawn):
			ok = false
			break
	graph.restore_switches(previous)
	if not ok:
		return {}
	snap["salt_track_revision"] = REVISION
	return snap


# Preserve operating distances at station ends. Only stretch the middle of a
# changed line. Tank sidings are measured from the buffer, including parked oil.
static func _position(id: String, raw: float, old_len: float, length: float, spawn: Dictionary) -> float:
	var delta := length - old_len
	if id in ["yard-21", "yard-24"]:
		return raw + delta
	if id == "A-a":
		var margin := float(spawn.get("rear_margin", 0.0))
		var progress := clampf(inverse_lerp(float(spawn.max_head_s), old_len, raw),0.0,1.0)
		return raw + lerpf(margin, delta, progress)
	var keep := minf(1200.0 if id == "F-p" else 500.0, 0.45 * minf(length,old_len))
	return raw + delta * clampf((raw-keep)/(old_len-2.0*keep),0.0,1.0)


static func _rebase(group: Dictionary, graph: SimTrackGraph, spawn: Dictionary) -> bool:
	if group.cars.is_empty() or group.tape.is_empty():
		return false
	var train := SimConsist.new()
	train.cars.assign(group.cars)
	train.front_bumper_u = group.front_bumper_u
	# Derive the reference centre from the consist, even for snapshots
	# without cached poses. The locomotive can be in the middle after C/D.
	var center := train.front_bumper_u
	for car in train.cars:
		if car.get("kind") == "loco" or not group.is_player:
			center -= car.length * 0.5
			break
		center -= car.length + car.get("coupler_gap",10.0)
	var offset := INF
	var cursor := 0.0
	for old: Dictionary in group.tape:
		var id: String = old.edge_id
		var direction := int(old.dir)
		var old_len := float(old.end_u) - float(old.start_u)
		if old_len <= 0 or direction not in [-1,1]:
			return false
		var edges := [id]
		if id in ["l-E","m-E"]:
			edges = [id.left(1)+"-ej", "ej-E"]
			if direction < 0:
				edges.reverse()
		var start := cursor
		for edge: String in edges:
			if not graph.edges.has(edge):
				return false
			var end := cursor + graph.get_edge_length(edge)
			train.tape.append({"edge_id":edge, "dir":direction, "start_u":cursor, "end_u":end})
			cursor = end
		if center >= old.start_u and center <= old.end_u:
			var raw := center - float(old.start_u) if direction > 0 else float(old.end_u) - center
			var mapped := _position(id,raw,old_len,cursor-start,spawn)
			offset = center - (start+mapped if direction > 0 else cursor-mapped)
	if not is_finite(offset):
		return false
	# Move the tape origin, not car centres or the route's signed odometer.
	for segment in train.tape:
		segment.start_u += offset
		segment.end_u += offset
	train._ensure_rear_coverage(graph)
	train.extend_tape_forward_for_coupling(graph,0.0)
	if train.rear_bumper_u() < train.tape.front().start_u-0.001 or train.front_bumper_u > train.tape.back().end_u+0.001:
		return false
	train.refresh_poses(graph)
	group.tape = train.tape
	return true
