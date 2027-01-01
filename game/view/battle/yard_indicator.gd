extends Control

const Kit := preload("res://view/battle/field_kit.gd")
const GREEN := Kit.LIME
const AMBER := Kit.GOLD
const RED := Kit.WARNING
const PALE := Kit.PAPER
const ROUTES := {"n_fort_buf":"三峰基地", "n_yard_buf_1":"油库 1 道 · 补给金",
	"n_yard_buf_2":"油库 2 道 · 接油", "n_yard_buf_3":"油库 3 道 · 尽头线", "n_start":"西出库口"}
var sim: SimulationWorld


func _draw() -> void:
	if not visible or sim == null:
		return
	var alerts := sim.crew.alerts(sim)
	for i in alerts.size():
		# Reserve the right column for dispatch, chapter controls and the horn.
		var origin := Vector2(0, 102 + i * 32)
		var width := minf(340, ceili(Kit.font(true).get_string_size(alerts[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x) + 41)
		Kit.plate(self, Rect2(origin, Vector2(width, 30)), true)
		Kit.lamp(self, origin + Vector2(14, 15), 4, AMBER)
		draw_string(Kit.font(true), origin + Vector2(27,20), alerts[i], HORIZONTAL_ALIGNMENT_LEFT, width - 37, 14, PALE)
	var reverse := sim.get_active_travel_sign() < 0
	var oil := sim.player.has_car_instance("car_oil_01")
	var speed := absf(sim.player.speed_kmh)
	var runout := sim.stopping_distance_u()
	var next := sim._zero_notch_index() + 1
	var low := sim.throttle_notches[next]
	var dock := sim.throttle_notches[next + 1]
	var gentle: bool = sim.combat_stats.get("story",{}).get("chapter") == 1
	if sim.buffer_retry_needed:
		_plate("三峰基地拒收", "还需退 %d u" % ceili(sim.retreat_remaining()), "退够 %d u 后才能重新签收" % sim.BUFFER_RETRACT_U,
			"按 R 退够后，以 ≤ 20 km/h 靠挡" if gentle else "按 R 倒车，退够后选 %d km/h" % dock, AMBER)
		return
	if sim.return_switch != "":
		var junction: Dictionary = sim.graph.nodes[sim.return_switch]
		var remain := ceili(sim.retreat_remaining())
		var dest := "三峰基地" if oil else "油库 2 道"
		if remain <= 0 and junction.locked_by == "":
			_plate("整列退清", "允许扳岔", junction.label, ("按 Q 转向%s，按 K 换回前端" if sim.player.rear_cab else "按 Q 转向%s，再挂正档") % dest, GREEN)
			return
		if reverse or speed < 0.5 or oil:
			var hint := "按 R 倒出，退清后按 Q 转向" if not reverse or speed < 0.5 else "退清后自动收车，按 Q 改线"
			if sim.player.rear_cab:
				hint = "后端牵引，退清后自动制动" if sim.player.target_speed_kmh < 0 else "后端已接管，加挡退清道岔"
			elif sim.player.has_rear_loco():
				hint = "K 换端后加挡   /   R 倒车" if sim.combat_stats.has("mu_power") else "K 换端快返   /   R 低速倒车"
			elif sim.player.target_speed_kmh < -28.0:
				hint = "快速倒车，退清后需手动制动"
			if junction.locked_by != "" and junction.locked_by != sim.player.id:
				hint = "留置车辆占岔，请先接回"
			_plate("退清道岔", "还需 %d u" % remain, "%s  /  转%s" % [junction.label, dest], hint, AMBER)
			return

	var advance: bool = not sim.crew.roles.is_empty() and sim.crew.roles[0] == 0
	var stop := sim.player.stop_ahead(sim.graph, 1, 2750.0 if advance else 2150.0)
	if reverse and stop.is_empty():
		stop = sim.player.stop_ahead(sim.graph, -1, 720.0)
	if stop.is_empty() or not ROUTES.has(stop.node_id):
		return
	var id: String = stop.node_id
	var fort := id == "n_fort_buf"
	var pickup := id == "n_yard_buf_2" and not oil
	var distance: float = stop.distance
	var in_reach := false
	var limit := float(sim.graph.nodes[id].max_arrival_kmh)
	if pickup:
		limit = sim.couple_max_kmh
		for train in sim.static_consists:
			if train.has_car_instance("car_oil_01"):
				var front := train.get_front_bumper_loc(sim.graph)
				var rear := train.get_rear_bumper_loc(sim.graph)
				var gap := minf(sim.player.distance_ahead(sim.graph, 1, front.edge_id, front.raw_s),
					sim.player.distance_ahead(sim.graph, 1, rear.edge_id, rear.raw_s))
				if not is_finite(gap):
					return
				distance = maxf(0.0, gap - sim.couple_dist)
				in_reach = gap <= sim.couple_dist
				break
	var toward: bool = stop.travel_sign == sim.get_active_travel_sign()
	var speeding := toward and (speed >= limit if fort else speed > limit)
	var urgent := speeding and distance <= runout + speed * sim.units_per_kmh
	var color := RED if urgent else (AMBER if speeding else GREEN)
	var detail := "%s %d km/h" % ["<" if fort else "≤", limit]
	var guide := "选 %d km/h，缓慢靠近油罐车" % low
	if in_reach and is_zero_approx(speed):
		guide = "按 E 接挂油罐车"
	if fort:
		guide = "选 %d km/h，靠上止挡完成交付" % dock if oil else "先转往油库 2 道接油"
		if oil and gentle:
			guide = "以 ≤ 20 km/h 靠挡，可再得一星"
	elif not pickup:
		guide = "接油请走中间 2 道，按 R 可退回" if id != "n_start" else "线路尽头，挂正档驶出"
	if urgent:
		guide = "空格急停！撞击达 %d km/h 会脱轨" % sim.CRASH_KMH if speed >= sim.CRASH_KMH else "立即减速！按空格急停"
	elif speeding:
		guide = "减速至 20 km/h 以内，平稳靠挡" if fort and gentle else "减速，选 %d km/h" % (dock if fort else low)
	elif fort and sim.player.has_car_instance("car_pax_01"):
		guide = "先返回西南 D 站卸客"
		color = AMBER
	_plate(ROUTES[id], "距%s %d u" % ["接挂" if pickup else "止挡", ceili(distance)], detail, guide, color, ceili(runout))


func _plate(title: String, right: String, line: String, hint: String, tint: Color, braking := -1) -> void:
	Kit.plate(self, Rect2(0,0,340,97))
	Kit.lamp(self,Vector2(22,18),5,tint)
	draw_string(Kit.font(true),Vector2(36,24),title,HORIZONTAL_ALIGNMENT_LEFT,159,16,PALE)
	draw_string(Kit.font(true),Vector2(182,24),right,HORIZONTAL_ALIGNMENT_RIGHT,138,17,tint)
	Kit.plate(self, Rect2(10,33,320,54), true)
	if braking >= 0:
		draw_string(Kit.font(true),Vector2(21,53),line,HORIZONTAL_ALIGNMENT_LEFT,136,16,PALE)
		draw_string(Kit.font(),Vector2(159,53),"制动距离约 %d u" % braking,HORIZONTAL_ALIGNMENT_RIGHT,161,14,Kit.MUTED)
	else:
		draw_string(Kit.font(),Vector2(21,53),line,HORIZONTAL_ALIGNMENT_LEFT,299,14,Kit.MUTED)
	draw_rect(Rect2(12,59,316,26),Color(tint,0.10 if tint != RED else 0.22))
	draw_rect(Rect2(12,59,3,26),tint)
	draw_string(Kit.font(true),Vector2(21,78),hint,HORIZONTAL_ALIGNMENT_LEFT,299,16,tint)
