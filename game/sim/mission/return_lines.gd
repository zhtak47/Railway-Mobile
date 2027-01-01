extends RefCounted

const Weather := preload("res://sim/mission/route_weather.gd")
const LINES := {"a": "河西", "b": "新仓"}
const WEST := [
	[38435,3270], [38570,2510], [37920,1770], [36280,1040],
	[33400,780], [29600,505], [25000,410], [22500,600],
	[19200,1350], [16310,2610], [14630,3590], [14530,4260],
	[14910,4710], [15680,4930], [16020,5350],
]
const EAST := [
	[75830,5440], [76180,6330], [75500,7570], [73900,8700],
	[71400,9430], [67200,10100], [61800,10310], [56800,10400],
	[52400,10000], [48900,8980], [46500,7920], [44920,6630],
	[44550,5710], [45025,5200],
]


static func install(sim) -> void:
	var graph: SimTrackGraph = sim.graph
	var level: Dictionary = sim.bundle.level
	sim.combat_stats.return_lines = {"a": "ready", "b": "ready"}
	_split(graph, level, "e_west_neck", 2500, "a", false)
	_split(graph, level, "e_crater_arc", 1050, "a", true)
	_split(graph, level, "e_crater_arc", graph.edges.e_crater_arc.length - 1100, "b", false)
	_split(graph, level, "e_east_neck", 1000, "b", true)
	_connect(graph, level, "a", WEST, level.terrain.rivers[0])
	_connect(graph, level, "b", EAST, level.terrain.rivers[1])


static func step(sim) -> void:
	if sim.player.tape.is_empty():
		return
	var states: Dictionary = sim.combat_stats.return_lines
	var head: String = sim.player.tape[-1].edge_id
	for key: String in LINES:
		var gate: Dictionary = sim.graph.nodes["sw_return_" + key]
		var merge: Dictionary = sim.graph.nodes["sw_rejoin_" + key]
		var state: String = states[key]
		if state == "ready":
			if head == gate.trunk and not sim.fired_triggers.has(gate.id):
				sim.fired_triggers[gate.id] = true
				sim._emit("GRAND_NOTICE", {"message": "前方是%s联络线。按 Q 切换绕行或直达。" % LINES[key], "bell": true})
			if head == gate.branches[1]:
				state = "running"
			elif head == gate.branches[0]:
				state = "skipped"
		elif state == "running" and head != gate.branches[1]:
			if head == gate.trunk:
				if gate.locked_by == "":
					state = "skipped"
			elif merge.locked_by == "":
				# A long consist can span the merging switch and the next fork.
				state = "done"
		if state == "skipped" and states[key] != state:
			sim._emit("GRAND_NOTICE", {"message": "已驶过%s联络线，本趟沿主线直达。" % LINES[key]})
		states[key] = state
		gate.return_closed = state != "ready"
		# A spring switch must hold the train's actual path until its tail clears.
		for node: Dictionary in [gate, merge]:
			if node.return_closed and node.locked_by == "":
				node.switch_index = 0


# Split at an existing sample. All route marks keep their original world positions.
static func _split(graph: SimTrackGraph, level: Dictionary, id: String, at: float, key: String, gate: bool) -> void:
	var edge: Dictionary = graph.edges[id]
	var index := clampi(edge.cum.bsearch(at), 1, edge.pts.size() - 2)
	var offset: float = edge.cum[index]
	var nid := ("sw_return_" if gate else "sw_rejoin_") + key
	var first := "e_approach_" + key if gate else id
	var last := id if gate else "e_rejoin_" + key
	var distances: PackedFloat64Array = edge.cum.slice(index)
	for i in distances.size():
		distances[i] -= offset
	graph.edges[first] = {
		"id": first, "from": edge.from, "to": nid, "label": edge.label,
		"pts": edge.pts.slice(0, index + 1), "cum": edge.cum.slice(0, index + 1), "length": offset,
	}
	graph.edges[last] = {
		"id": last, "from": nid, "to": edge.to, "label": edge.label,
		"pts": edge.pts.slice(index), "cum": distances, "length": distances[-1],
	}
	if gate:
		graph.nodes[edge.from].trunk = first
	else:
		graph.nodes[edge.to].trunk = last
	graph.nodes[nid] = {
		"id": nid, "type": "junction", "pos": edge.pts[index],
		"label": LINES[key] + ("绕行" if gate else "联络线出口"),
		"trunk": first if gate else last, "branches": [id, "e_return_" + key],
		"default_branch": int(gate), "switch_index": int(gate), "return_closed": not gate,
		"locked_by": "", "max_arrival_kmh": 25.0,
	}
	for mark: Dictionary in level.landmarks + level.bonuses:
		if mark.edge_id == id:
			if mark.s < offset:
				mark.edge_id = first
			else:
				mark.edge_id = last
				mark.s -= offset
	if gate:
		for wave: Array in level.waves.get(id, []):
			wave[1] -= offset


static func _connect(graph: SimTrackGraph, level: Dictionary, key: String, controls: Array, river: Dictionary) -> void:
	var gate: Dictionary = graph.nodes["sw_return_" + key]
	var merge: Dictionary = graph.nodes["sw_rejoin_" + key]
	var id := "e_return_" + key
	var points := [[gate.pos.x, gate.pos.y]] + controls + [[merge.pos.x, merge.pos.y]]
	var pts := SimTrackGraph.sample_catmull_rom(points)
	pts[0] = gate.pos
	pts[-1] = merge.pos
	var cum := PackedFloat64Array([0.0])
	for i in range(1, pts.size()):
		cum.append(cum[-1] + pts[i - 1].distance_to(pts[i]))
	var edge := {
		"id": id, "from": gate.id, "to": merge.id, "label": LINES[key] + "联络线",
		"pts": pts, "cum": cum, "length": cum[-1],
	}
	graph.edges[id] = edge
	var before: PackedVector2Array = graph.edges[gate.trunk].pts
	var after: PackedVector2Array = graph.edges[merge.trunk].pts
	graph._fair_end(edge, 1, 490.0, before[-2].direction_to(before[-1]))
	graph._fair_end(edge, -1, 580.0, after[1].direction_to(after[0]))
	var lo := INF
	var hi := 0.0
	for i in pts.size():
		if absf(Weather.river_at(river.points, pts[i].y).x - pts[i].x) < river.width * 0.5 + 130:
			lo = minf(lo, cum[i])
			hi = maxf(hi, cum[i])
	level.terrain.bridges.append({"id": "br_" + id, "style": "concrete", "edge_id": id, "s_range": [lo, hi]})
