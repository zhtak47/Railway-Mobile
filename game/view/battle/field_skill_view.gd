extends RefCounted

const Kit := preload("res://view/battle/field_kit.gd")
const TEAL := Color("#90decf")
const BLACK := Color("#111918da")


static func draw(c: Node2D, sim) -> void:
	if not sim.skill_state.has("ST"):
		return
	var st: Dictionary = sim.skill_state.ST
	if st.has("junction"):
		_turnout(c, sim, st.junction)
	if st.has("reverse") and st.reverse.line.size() > 1:
		_path(c, st.reverse.line, TEAL)
	for track: Dictionary in st.contacts.values():
		if not sim.is_visible(track.pos):
			continue
		var points: PackedVector2Array = track.get("trail", PackedVector2Array())
		if points.size() > 1 and points[0].distance_squared_to(points[-1]) > 9.0:
			var arrow := points[-1]
			for i in range(1,points.size()):
				c.draw_line(points[i-1], points[i], Color(Kit.PAPER, 0.18 + 0.65 * i / points.size()), 2.3, true)
			var heading := points[-2].direction_to(arrow)
			if not heading.is_zero_approx():
				_chevron(c, arrow + heading * 34.0, heading, Kit.GOLD)
		if track.has("approach"):
			var interval := "近车" if track.approach < 0.25 else "%.1fs" % track.approach
			_tag(c, track.pos + Vector2(0,39), track.bearing + "  " + interval, Kit.WARNING)
	for item: Dictionary in st.salvage:
		if sim.is_visible(item.pos):
			_case(c, item, sim.sim_time, false)
	for item: Dictionary in st.tools:
		_case(c, item, sim.sim_time, true)
	if sim.has_skill("T01"):
		_diagnostics(c, sim, st)
	for dispatch: Dictionary in st.dispatches:
		_inspection(c, sim, dispatch)
	if st.has("work") and is_zero_approx(sim.player.speed_kmh):
		var weakest: Dictionary = preload("res://sim/mission/field_skills.gd")._weakest(sim)
		if not weakest.is_empty():
			_technician(c, weakest.pos, weakest.angle, sim.sim_time, true)
	_panel(c, sim, st)


# The inspector rides on the train. Only the stopped work party steps outside.
static func _inspection(c: Node2D, sim, job: Dictionary) -> void:
	if job.cars.is_empty():
		return
	var target: Dictionary = sim.player.get_car_by_instance(job.cars.back())
	if target.is_empty():
		return
	var from: Dictionary = sim.player.get_car_by_instance(job.get("current",""))
	var u: float = target.center_u
	if not from.is_empty():
		var progress := smoothstep(0.0,0.75,0.75 - (job.next - sim.sim_time))
		u = lerpf(from.center_u, u, progress)
	var pose: Dictionary = sim.player.locate_u(sim.graph,u)
	_technician(c, pose.pos, pose.angle, sim.sim_time, false)


static func _technician(c: Node2D, pos: Vector2, angle: float, now: float, outside: bool) -> void:
	var reach := sin(now * 7.0)
	var side := 33.0 if outside else 9.0
	c.draw_set_transform(pos + Vector2(0,side).rotated(angle),angle)
	if outside:
		c.draw_rect(Rect2(8,1,13,9),Kit.INK)
		c.draw_rect(Rect2(9,2,11,7),Color("#a75532"))
		c.draw_line(Vector2(9,5),Vector2(20,5),Kit.GOLD,1.5)
		c.draw_rect(Rect2(12,-1,5,3),Kit.INK,false,1.5)
	c.draw_circle(Vector2(1,2),8.0,Color("#0b15199c"),true,-1,true)
	for sign_x in [-1,1]:
		var hand := Vector2(6 * sign_x, -6 + sign_x * reach * 2.0)
		c.draw_line(Vector2(sign_x * 4,1),hand,Kit.INK,4.0,true)
		c.draw_circle(hand,1.6,Kit.MUTED,true,-1,true)
	c.draw_rect(Rect2(-5,-3,10,10),Kit.INK)
	c.draw_rect(Rect2(-4,-2,8,8),Color("#f68a3a"))
	c.draw_line(Vector2(-4,3),Vector2(4,3),Kit.PAPER,1.5)
	c.draw_circle(Vector2(0,-3),4.5,Kit.INK,true,-1,true)
	c.draw_circle(Vector2(0,-3),3.5,Kit.GOLD,true,-1,true)
	c.draw_line(Vector2(-3,-5),Vector2(3,-5),Kit.PAPER,1.5)
	c.draw_set_transform(Vector2.ZERO)


static func _tag(c: Node2D, pos: Vector2, text: String, color: Color) -> void:
	var width := ceilf(Kit.font(true).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x) + 12.0
	var box := Rect2(pos - Vector2(width * 0.5, 10), Vector2(width,20))
	c.draw_rect(box, BLACK)
	c.draw_rect(Rect2(box.position.x,box.end.y - 2,width,2), color)
	c.draw_string(Kit.font(true), box.position + Vector2(0,15), text, HORIZONTAL_ALIGNMENT_CENTER, width, 14, color)


static func _chevron(c: Node2D, tip: Vector2, heading: Vector2, color: Color) -> void:
	var side := heading.orthogonal() * 6.0
	var base := tip - heading * 11.0
	var arrow := PackedVector2Array([base + side,tip,base - side])
	c.draw_polyline(arrow, Kit.INK, 5.0, true)
	c.draw_polyline(arrow, color, 2.4, true)


static func _path(c: Node2D, line: PackedVector2Array, color: Color) -> void:
	c.draw_polyline(line, Color(Kit.INK, 0.65), 5.0, true)
	c.draw_polyline(line, Color(color, 0.83), 2.4, true)
	for i in range(3,line.size(),4):
		_chevron(c, line[i], line[i-1].direction_to(line[i]), color)


static func _turnout(c: Node2D, sim, junction: Dictionary) -> void:
	for i in junction.lines.size():
		var lane: Dictionary = junction.lines[i]
		var selected: bool = i == junction.selected and sim.has_skill("T13")
		var direction: Vector2 = lane.points[1].direction_to(lane.points[2])
		var color := Kit.PAPER
		if selected:
			color = Kit.GOLD if junction.locked else TEAL
			_path(c, lane.points, color)
			_tag(c, lane.points[3] + direction.orthogonal()*26, "已锁定" if junction.locked else "开通", color)
		if sim.has_skill("T12"):
			var at: Vector2 = lane.points[6 if i % 2 == 0 else 9]
			var sign_y := -1.0 if i % 2 == 0 else 1.0
			var label := at + Vector2(0, sign_y * 43.0)
			c.draw_line(at,label,Color(Kit.INK,0.9),3.0,true)
			c.draw_line(at,label,color,1.2,true)
			_tag(c,label,"%d 道  停 %d  敌 %d" % [i+1,lane.parked,lane.units],color)


static func _case(c: Node2D, item: Dictionary, now: float, airdrop: bool) -> void:
	var tone := TEAL if airdrop else Kit.GOLD
	var pos: Vector2 = item.pos + Vector2(0,52 if airdrop else 25)
	c.draw_line(item.pos,pos,Color(Kit.INK,0.8),2.0,true)
	c.draw_rect(Rect2(pos-Vector2(13,10), Vector2(26,20)), Kit.INK)
	c.draw_rect(Rect2(pos-Vector2(11,8), Vector2(22,16)), Color("#455345"))
	c.draw_line(pos-Vector2(6,0),pos+Vector2(6,0),tone,3.0)
	c.draw_line(pos-Vector2(0,6),pos+Vector2(0,6),tone,3.0)
	c.draw_arc(pos,17.0,-PI*0.5,-PI*0.5+TAU*clampf((item.expires-now)/20.0,0,1),28,tone,2.6,true)
	if airdrop:
		var wait := maxf(0.0, float(item.get("ready", now + 2.0)) - now)
		var label := "停车 %.1fs" % wait if wait > 0.0 else "可用"
		_tag(c,pos+Vector2(0,31),"%s  余 %ds" % [label,ceili(item.expires-now)],tone)


static func _diagnostics(c: Node2D, sim, st: Dictionary) -> void:
	var damage := {}
	for hit: Dictionary in st.damage:
		damage[hit.id] = float(damage.get(hit.id,0.0)) + hit.loss
	for car: Dictionary in sim.player.cars:
		var recent := float(damage.get(car.instance_id, 0.0))
		var label := str(ceili(car.hp))
		if recent > 0.0:
			label += "  -%d" % ceili(recent)
		var color := Kit.WARNING if car.hp < car.max_hp * 0.3 else Kit.PAPER
		_tag(c, car.pos + Vector2(0,-46), label, color)


# A fixed-pixel strip just above the cockpit keeps flight and range readouts
# clear of switch labels, the minimap and the existing top-of-screen toasts.
static func _panel(c: Node2D, sim, st: Dictionary) -> void:
	var rows := PackedStringArray()
	if st.has("eta"):
		var eta := "采样中" if st.energy.size() < 4 else "无净消耗"
		if st.eta >= 0.0:
			eta = "%d 分 %02d 秒" % [floori(st.eta / 60.0), int(st.eta) % 60]
		rows.append("续航  " + eta + ("   低能量 [C] 惰行" if sim.fuel_pct <= 15 else ""))
	if st.has("reverse"):
		rows.append(st.reverse.label)
	if st.has("work"):
		rows.append("驻车抢修  余 %ds" % st.work.remaining)
	for key in ["air", "guide", "report"]:
		if st.has(key):
			rows.append(st[key])
	if rows.is_empty():
		return
	var h := 186.0
	if "ctrl" in c and c.get("ctrl") != null:
		h = c.get("ctrl").cockpit_hud.get_bottom_hud_height()
	c.draw_set_transform_matrix(c.get_canvas_transform().affine_inverse())
	var pos := Vector2(16, c.get_viewport_rect().size.y - h - rows.size() * 23.0 - 10.0)
	for row: String in rows:
		var width := ceilf(Kit.font(true).get_string_size(row,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x) + 19.0
		c.draw_rect(Rect2(pos,Vector2(width,22)),BLACK)
		c.draw_rect(Rect2(pos,Vector2(3,22)),TEAL)
		c.draw_string(Kit.font(true),pos+Vector2(10,16),row,HORIZONTAL_ALIGNMENT_LEFT,width,14,Kit.PAPER)
		pos.y += 23.0
	c.draw_set_transform_matrix(Transform2D.IDENTITY)
