extends Node2D

# These are purely visual limits. The train and the interlocking still use the graph's 60u radius.
const WEST := ["sw_west_top", "sw_west_merge", "sw_river_split", "sw_north_fork",
		"sw_north_join", "sw_south_fork", "sw_south_join", "sw_crater_top"]
const BEATS := {
	# Distance between joints, second impact offset, pitch, trim and CC0 sample.
	"e_mill": [176.0, 32.0, 0.85, -16.0, "switch_throw"],
	"e_quarry": [205.0, 21.0, 0.74, -14.0, "couple_clank"],
	"e_reed": [274.0, 0.0, 1.16, -19.0, "switch_throw"],
	"e_wharf": [105.0, 0.0, 0.99, -16.0, "switch_throw"]
}

var _ctrl: Node2D
var _joints := {}
var _last_edge := ""
var _last_s := 0.0
var _last_time := -1.0


static func handles(sim: SimulationWorld, nid: String) -> bool:
	return nid in WEST and sim.bundle.level.get("grand", false)


static func _along(graph: SimTrackGraph, nid: String, eid: String, d: float) -> Dictionary:
	return graph.sample_directed(eid, d, 1 if graph.edges[eid].from == nid else -1)


static func layout(graph: SimTrackGraph, nid: String) -> Dictionary:
	var arms: Array = graph.nodes[nid].branches
	var frog := 0.0
	var split := 0.0
	for i in 71:
		split = i * 6.0
		var a := _along(graph, nid, arms[0], split)
		var b := _along(graph, nid, arms[1], split)
		var gap: float = a.pos.distance_to(b.pos)
		if frog == 0.0 and gap >= 18.0:
			frog = split
		if gap >= 36.0:
			break
	return {"frog": frog, "split": split}


func setup(ctrl: Node2D) -> void:
	_ctrl = ctrl
	z_index = 3 # Parent bridge 18 + 3, between existing ballast (20) and railheads (22).
	var sim: SimulationWorld = ctrl.sim
	for nid: String in WEST:
		if not sim.graph.nodes.has(nid):
			continue
		var shape := layout(sim.graph, nid)
		var ties := Node2D.new()
		ties.draw.connect(_sleepers.bind(ties, nid, shape.split))
		add_child(ties)
		for eid: String in sim.graph.nodes[nid].branches:
			var point := _along(sim.graph, nid, eid, shape.frog)
			_pair(eid, point.raw_s - 10.0, 20.0, 1.15, -13.0, "couple_clank")
	for b: Dictionary in sim.bundle.level.terrain.bridges:
		if not BEATS.has(b.edge_id):
			continue
		var beat: Array = BEATS[b.edge_id]
		var d := float(b.s_range[0]) + 44.0
		while d + beat[1] < b.s_range[1]:
			_pair(b.edge_id, d, beat[1], beat[2], beat[3], beat[4])
			d += float(beat[0])


func _sleepers(c: Node2D, nid: String, split: float) -> void:
	var graph: SimTrackGraph = _ctrl.sim.graph
	var arms: Array = graph.nodes[nid].branches
	for k in range(7, int(split), 14):
		var a := _along(graph, nid, arms[0], k)
		var b := _along(graph, nid, arms[1], k)
		var dy := Vector2.DOWN.rotated(lerp_angle(a.angle, b.angle, 0.5))
		var dx := dy.orthogonal()
		if dy.dot(b.pos - a.pos) < 0.0:
			dy = -dy
		var x: Vector2 = a.pos - dy * 17.0
		var y: Vector2 = b.pos + dy * 17.0
		# One continuous timber under both routes, not two skewed rows at the throat.
		c.draw_line(x, y, Color("#3e392f"), 14.5)
		c.draw_line(x + dx, y + dx, Color("#211e18"), 8.5)
		c.draw_line(x, y, Color("#654c38").lightened(0.035 * (k % 3)), 5.8)
		c.draw_line(x - dx * 2, y - dx * 2, Color("#ae8d62"), 1.1)
		for spot: Vector2 in [a.pos, b.pos]:
			for side in [-1, 1]:
				var foot := spot + dy * 9.0 * float(side)
				c.draw_line(foot - dy*4, foot + dy*4, Color("#2a271e"), 5.2)
				c.draw_circle(foot + dy*3, 0.95, Color("#c7b894"))


static func draw_switch(c: Node2D, sim: SimulationWorld, nid: String, flash: float, cache: Dictionary) -> void:
	var graph := sim.graph
	var n: Dictionary = graph.nodes[nid]
	var selected: String = n.branches[n.switch_index]
	var other: String = n.branches[1 - n.switch_index]
	var key := nid + "/" + selected
	if not cache.has(key):
		var shape := layout(graph, nid)
		var a := PackedVector2Array()
		var b := PackedVector2Array()
		for d in range(0, int(shape.split) + 1, 6):
			var s := _along(graph, nid, selected, d)
			var side := Vector2.DOWN.rotated(s.angle) * 9.0
			a.append(s.pos - side)
			b.append(s.pos + side)
		shape.rails = [a, b]
		shape.arrow = _along(graph, nid, selected, shape.split + 24.0)
		shape.cut = _along(graph, nid, other, shape.split + 24.0)
		shape.posts = []
		for arm: String in [n.trunk, selected]:
			var p := _along(graph, nid, arm, graph.clearance_radius)
			shape.posts.append(p)
		cache[key] = shape
	var mark: Dictionary = cache[key]
	var silver := Color("#d1c8ae").lerp(Color("#fff9da"), clampf(flash / 0.6, 0.0, 1.0))
	for rail: PackedVector2Array in mark.rails:
		if flash > 0.0:
			c.draw_polyline(rail, Color(1, 0.83, 0.47, flash * 0.56), 7.0, true)
		c.draw_polyline(rail, silver, 1.7, true)
	var ink := Color("#141511")
	var white := Color("#faf6de")
	var amber := Color("#ffba43")
	var locked: bool = n.locked_by != ""
	for p: Dictionary in mark.posts:
		var side := Vector2.DOWN.rotated(p.angle)
		for sign_side in [-1,1]:
			var v := side * float(sign_side)
			var base: Vector2 = p.pos + v * 27.0
			c.draw_line(base - v*5, base + v*5, ink, 7.5, true)
			c.draw_line(base - v*4, base + v*4, white, 4.0, true)
			c.draw_line(base - v*2, base + v*2, amber if locked else Color("#b3432c"), 4.2, true)
			if locked:
				c.draw_circle(base + v*7, 3.8, ink)
				c.draw_circle(base + v*7, 2.6, amber)
	var point: Vector2 = mark.arrow.pos
	var forward := Vector2.from_angle(mark.arrow.angle)
	var travel: int = sim.get_active_travel_sign() * sim.player.find_loco().dir
	if (graph.edges[selected].from == nid) != (travel > 0):
		forward = -forward
	var normal := forward.orthogonal()
	var arrow := PackedVector2Array([point - forward*7 - normal*9, point + forward*5, point - forward*7 + normal*9])
	c.draw_polyline(arrow, ink, 7, true)
	c.draw_polyline(arrow, white, 3.5, true)
	var cut: Vector2 = mark.cut.pos
	var across := Vector2.DOWN.rotated(mark.cut.angle) * 12.0
	c.draw_line(cut - across, cut + across, ink, 8.0, true)
	c.draw_line(cut - across, cut + across, amber, 4.0, true)


func _pair(edge: String, at: float, gap: float, pitch: float, db: float, key: String) -> void:
	if not _joints.has(edge):
		_joints[edge] = []
	_joints[edge].append([at, key, pitch, db])
	if gap > 0:
		_joints[edge].append([at + gap, key, pitch * 0.89, db - 3.0])


# Track position, not a timer. Pausing, restoring or changing tracks must not replay a queue.
func _process(_dt: float) -> void:
	var sim: SimulationWorld = _ctrl.sim
	if _ctrl.in_garage or _ctrl.paused_manual or _ctrl.sound.muted or sim.phase != "playing":
		_last_edge = ""
		return
	var loco := sim.player.find_loco()
	var edge: String = loco.edge_id
	var s: float = loco.raw_s
	if edge == _last_edge and sim.sim_time > _last_time and sim.sim_time - _last_time < 0.3 and absf(s - _last_s) < 90.0:
		for hit: Array in _joints.get(edge, []):
			var d: float = hit[0]
			if (_last_s < d and s >= d) or (_last_s > d and s <= d):
				_ctrl.sound.play_rail_joint(hit[1], hit[2], hit[3])
	_last_edge = edge
	_last_s = s
	_last_time = sim.sim_time
