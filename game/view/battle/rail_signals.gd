extends Node2D

# Same cast-iron heads and interlocking indications as the editor's test drive.
const Wayside := preload("res://view/editor/wayside.gd")
const Checks := preload("res://view/editor/check_rails.gd")
var _ctrl: Node2D
var _salt := false
var _turnouts := []


func setup(ctrl: Node2D) -> void:
	_ctrl = ctrl
	_salt = "field" in ctrl
	z_index = 24 # Above the railheads, below switch arrows, trains and fog.
	var graph: SimTrackGraph = ctrl.sim.graph
	var bounds := {}
	for edge: Dictionary in graph.edges.values():
		var box := Rect2(edge.pts[0], Vector2.ZERO)
		for p: Vector2 in edge.pts:
			box = box.expand(p)
		bounds[edge.id] = box.grow(62)
	for node: Dictionary in graph.nodes.values():
		if node.type != "junction" or node.branches.size() != 2:
			continue
		var arms := []
		for id: String in node.branches:
			arms.append({"id":id, "dir":1 if graph.edges[id].from == node.id else -1})
		var frog := Checks._divergence(graph, arms[0], arms[1])
		if frog <= 0.0:
			continue
		var turn := {"id":node.id, "guards":[], "lights":[]}
		for i in 2:
			var arm: Dictionary = arms[i]
			var other: Dictionary = arms[1-i]
			var at := graph.sample_directed(arm.id, frog, arm.dir)
			var across := graph.sample_directed(other.id, frog, other.dir)
			var outward := signf(Vector2.from_angle(at.angle).cross(across.pos-at.pos))
			# The check rail lies inside the outer running rail opposite the frog.
			# Existing west route blades, sleepers and clearance posts stay intact.
			var guard := PackedVector2Array()
			for step in range(-5, 6):
				var d := frog + 8.0*step
				if d < 12 or d > graph.get_edge_length(arm.id)-12:
					continue
				var pt := graph.sample_directed(arm.id, d, arm.dir)
				var offset := 2.3 + 2.45*smoothstep(0, 2, 5-absi(step))
				guard.append(pt.pos + Vector2.from_angle(pt.angle).orthogonal()*outward*offset)
			if guard.size() >= 6:
				turn.guards.append(guard)
			for extra: int in [0, 62, 124, -54, 186, 248]:
				var d := maxf(212, frog+60) + extra
				if d > graph.get_edge_length(arm.id)*0.75:
					continue
				var pt := graph.sample_directed(arm.id, d, arm.dir)
				var heading := Vector2.from_angle(pt.angle)
				var p: Vector2 = pt.pos + heading.orthogonal()*outward*70
				if _clear(p, bounds):
					turn.lights.append({"node":node.id, "branch":arm.id, "pos":p, "dir":heading})
					break
		_turnouts.append(turn)


func _clear(p: Vector2, bounds: Dictionary) -> bool:
	if _salt:
		# Concrete aprons, including the oil yard, also support a mast.
		if _ctrl.field.scenery.surface.response(p) != "land":
			return false
	else:
		if not _ctrl.sites.land._dry(p, 18):
			return false
		for post: Vector2 in _ctrl.signbox_positions.values():
			if Rect2(post-Vector2(62, 64), Vector2(280, 124)).has_point(p):
				return false
	# Check adjacent roads too, particularly the parallel yard tracks.
	for id: String in bounds:
		if not bounds[id].has_point(p):
			continue
		var pts: PackedVector2Array = _ctrl.sim.graph.edges[id].pts
		for i in range(1, pts.size()):
			if p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p, pts[i-1], pts[i])) < 62*62:
				return false
	for turn: Dictionary in _turnouts:
		for head: Dictionary in turn.lights:
			if p.distance_squared_to(head.pos) < 76*76:
				return false
	return true


func _process(_delta: float) -> void:
	if is_visible_in_tree() and not _ctrl.in_garage:
		queue_redraw()


func _shown(node: Dictionary) -> bool:
	if _salt:
		return not _ctrl.sim.depots.has(node.id) or _ctrl.sim.dispatch.seen.has(_ctrl.sim.depots[node.id].edge)
	return not node.get("return_closed", false) and _ctrl.sim.is_visible(node.pos)


func _draw() -> void:
	if _ctrl == null or _ctrl.in_garage:
		return
	var graph: SimTrackGraph = _ctrl.sim.graph
	var view := (get_canvas_transform().affine_inverse()*get_viewport_rect()).grow(60)
	var nearby := view.grow(900)
	var zoom: float = _ctrl.camera.zoom.x
	var scale_head := clampf(0.76/zoom, 1.0, 1.55)
	var strength: float = _ctrl.effect_policy.lamp_strength(_ctrl.sim)
	for turn: Dictionary in _turnouts:
		var n: Dictionary = graph.nodes[turn.id]
		if not nearby.has_point(n.pos) or not _shown(n):
			continue
		for guard: PackedVector2Array in turn.guards:
			if not _salt and not _ctrl.sim.is_visible(guard[guard.size()/2]):
				continue
			draw_polyline(guard, Color("211b16"), 3.8, true)
			draw_polyline(guard, Color("876247"), 2.3, true)
			draw_polyline(guard, Color("dfd2af"), 1.05, true)
		for light: Dictionary in turn.lights:
			if not view.has_point(light.pos) or (not _salt and not _ctrl.sim.is_visible(light.pos)):
				continue
			draw_set_transform(light.pos, 0, Vector2.ONE*scale_head)
			Wayside.Art.signal_head(self, Vector2.ZERO, light.dir, Wayside.aspect(light, graph), zoom*scale_head, strength, true)
			draw_set_transform(Vector2.ZERO)
