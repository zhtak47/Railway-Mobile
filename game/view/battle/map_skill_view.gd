extends RefCounted

const Kit := preload("res://view/battle/field_kit.gd")
const Rules := preload("res://sim/mission/map_skills.gd")
const RADIO := Color("#a5e7e4")


static func draw(canvas: Node2D, sim) -> void:
	var st: Dictionary = sim.skill_state
	var view: Rect2 = (canvas.get_canvas_transform().affine_inverse() * canvas.get_viewport_rect()).grow(220)
	for item: Dictionary in st.get("E_reservations", {}).values():
		if sim.collected_bonuses.has(item.id):
			continue
		var p: Vector2 = sim.graph.sample_raw_edge(item.edge_id, item.s).pos
		if view.has_point(p):
			var detail := "$%d" % item.amount
			if item.fuel > 0:
				detail += "  能源 +%d" % item.fuel
			_sign(canvas, p, detail, Kit.GOLD, 84)
	for id: String in st.get("B04", []):
		var car: Dictionary = sim.player.get_car_by_instance(id)
		if not car.is_empty():
			var tip: Vector2 = car.pos + Vector2(-13, -48)
			canvas.draw_line(tip, tip + Vector2(0, 20), Kit.INK, 4, true)
			canvas.draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(24, 6), tip + Vector2(0, 12)]), Kit.GOLD)
	if st.has("B13") and not st.get("B13_done", false):
		var loc: Dictionary = sim.player.locate_u(sim.graph, st.B13)
		var normal := Vector2.UP.rotated(loc.angle) * 47.0
		canvas.draw_line(loc.pos - normal, loc.pos + normal, Kit.GOLD, 3, true)
		var left: float = sim.player.find_loco().center_u - st.B13
		var prompt := "回收线  继续退行" if left > 0 else "回收交接  停车 %.1f 秒" % (2.0 - st.get("B13_hold", 0.0))
		_sign(canvas, loc.pos, prompt, Kit.GOLD)
	if sim.sim_time < st.get("E08_until", -1.0):
		_ring(canvas, st.E08, Rules.WATCH_RADIUS, RADIO)
		var aerial: Vector2 = st.E08 + Vector2(0, -37)
		for radius in [10.0, 17.0, 24.0]:
			canvas.draw_arc(aerial, radius, -2.32, -0.82, 14, RADIO, 2, true)
		Kit.lamp(canvas, aerial, 4, RADIO)
		_sign(canvas, st.E08, "守望通报  %d 秒" % ceili(st.E08_until - sim.sim_time), RADIO, 93)
	if st.get("E07_left", 0.0) > 0:
		var p: Vector2 = st.E07
		_ring(canvas, p, Rules.PUMP_RADIUS, Kit.LIME)
		# A striped canopy and a pump beside the track.
		var base := p + Vector2(58, -48)
		Kit.plate(canvas, Rect2(base, Vector2(52, 29)))
		canvas.draw_rect(Rect2(base + Vector2(-3, -7), Vector2(58, 11)), Kit.INK)
		for i in 5:
			canvas.draw_rect(Rect2(base + Vector2(-2 + 11*i, -6), Vector2(11, 9)), Kit.PAPER if i % 2 == 0 else Kit.WARNING)
		Kit.lamp(canvas, base + Vector2(14, 16), 5, Kit.LIME)
		canvas.draw_string(Kit.font(true), base + Vector2(25, 21), "油", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Kit.PAPER)
		_sign(canvas, p, "停车加油  余 %.1f" % st.E07_left, Kit.LIME)
	if st.has("E09"):
		var zone: Dictionary = st.E09
		var line := PackedVector2Array()
		for j in 9:
			var offset: float = Rules.WORK_ZONE * zone.dir * j / 8.0
			line.append(sim.graph.sample_raw_edge(zone.edge, zone.exit + offset).pos)
		canvas.draw_polyline(line, Color(Kit.LIME, 0.19), 64.0, true)
		for idx in [0, 8]:
			var normal := line[0].direction_to(line[8]).orthogonal() * 39.0
			canvas.draw_line(line[idx] - normal, line[idx] + normal, Kit.LIME, 3, true)
		var prompt := "检修  停车 %.1f 秒" % maxf(0.0, 2.0 - zone.hold) if zone.hold < 2.0 else "检修  全车完好"
		_sign(canvas, line[4], prompt, Kit.LIME)


static func _ring(canvas: Node2D, p: Vector2, radius: float, tone: Color) -> void:
	canvas.draw_circle(p, radius, Color(tone, 0.045), true, -1, true)
	canvas.draw_circle(p, radius, Color(Kit.INK, 0.52), false, 4, true)
	canvas.draw_circle(p, radius, Color(tone, 0.79), false, 1.7, true)


static func _sign(canvas: Node2D, p: Vector2, label: String, ink: Color, lift := 81) -> void:
	var font := Kit.font(true)
	var w := ceilf(font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x) + 22.0
	var r := Rect2(p - Vector2(w * 0.5, lift + 14.0), Vector2(w, 28.0))
	canvas.draw_line(p + Vector2(0, -25), p + Vector2(0, -lift + 13), Color(ink, 0.75), 1.5, true)
	canvas.draw_rect(r, Color("#1d211bef"))
	canvas.draw_rect(r, ink, false, 1, true)
	canvas.draw_string(font, r.position + Vector2(0, 20), label, HORIZONTAL_ALIGNMENT_CENTER, w, 16, ink)
