extends Control

# This desk inspects the live railway. Previewing a route must never spring a turnout.
const Kit := preload("res://view/battle/field_kit.gd")
const Contracts := preload("res://sim/mission/haul_contracts.gd")
const ORDERS := preload("res://assets/field/orders.png")
const INK := Kit.INK
const RULE := Kit.EDGE
const PAPER := Kit.PAPER
const MUTED := Kit.MUTED
const GOLD := Kit.GOLD
const GREEN := Kit.LIME
const CYAN := Color("#9fddd1")
const RED := Kit.WARNING
const OVERVIEW := Rect2(44, 92, 1192, 140)
const DETAIL := Rect2(48, 315, 730, 218)
const CLOSE := Rect2(1090, 22, 148, 25)
const FIELD := Rect2(1090, 50, 148, 26)
const COUPLE := Rect2(139, 263, 122, 33)
const HOME := Rect2(651, 263, 138, 33)
const ORDER_LIST := Rect2(1123, 265, 107, 32)
const SIGN := {"quiet":Rect2(821, 590, 142, 38), "pressure":Rect2(970, 590, 142, 38), "cancel":Rect2(1119, 590, 111, 38)}
const RETURN_STATE := {"ready":"可改线", "running":"绕行中", "done":"已完成", "skipped":"已直行"}
# Keep the longest approach and its job pin together when the map grows.
const DETAIL_FRACTION := 0.27
const ROW := 42.0
const SITE_NAMES := {"post":"火力堡", "field":"野战机场", "store":"军需站", "garage":"战车库"}
const RUST := Color("#973923")
var ctrl: Node
var sim: SimulationWorld
var opened := false
var _paused_before := false
var _left := 0.0
var _span := 1.0
var _selected := -1
var _choices := {}
var _target := ""
var _hover := ""
var _feedback := ""
var _origin := Vector2.ZERO
var _font := Kit.font()
var _bold := Kit.font(true)
var _hover_job := -1
var _site_hover := ""
var _site_index := -1
var _site_offsets := {}
var _contract_open := false
var _reply := ""
var _map_top := 0.0
var _map_height := 1.0


func setup(controller: Node) -> void:
	ctrl = controller
	name = "GrandDispatch"
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mouse_filter = Control.MOUSE_FILTER_STOP
	refresh()


func refresh() -> void:
	sim = ctrl.sim
	_span = float(sim.bundle.level.map_size[0]) * DETAIL_FRACTION
	visible = sim.bundle.level.get("grand", false) and not ctrl.in_garage and sim.phase == "playing" and not ctrl.cockpit_hud.field_shop_open
	if not visible:
		if opened:
			_set_open(false)
		_selected = -1
		return
	var vp := get_viewport_rect().size
	_origin = (vp - Vector2(1280, 720)) * 0.5
	size = vp if opened else Vector2(262, 64)
	position = Vector2.ZERO if opened else Vector2(vp.x - 278, 12)
	mouse_default_cursor_shape = Control.CURSOR_ARROW if opened else Control.CURSOR_POINTING_HAND
	if not opened:
		queue_redraw()


func _set_open(value: bool) -> void:
	opened = value
	_hover_job = -1
	_contract_open = false
	_reply = ""
	if opened:
		_paused_before = ctrl.paused_manual
		ctrl.paused_manual = true
		sim.apply_command({"action":"set_firing", "held":false})
		_focus(sim.player.find_loco().pos.x)
		_map_top = 0.0
		_map_height = float(sim.bundle.level.map_size[1])
		if sim.long_haul:
			for line in ["e_return_a", "e_return_b"]:
				for p: Vector2 in sim.graph.edges[line].pts:
					_map_top = minf(_map_top,p.y-450.0)
					_map_height = maxf(_map_height,p.y+450.0)
			_map_height -= _map_top
		_layout_sites()
		_target = sim.find_nearest_unlocked_or_ahead_junction()
		_selected = _nearest_job()
		for id in _chapter_orders():
			if sim.combat_stats.jobs[id].done:
				continue
			for i in sim.bundle.level.jobs.size():
				if sim.bundle.level.jobs[i].id == id:
					_selected = i
					break
			break
		_choices.clear()
		if _selected >= 0:
			_choices = _approach(sim.bundle.level.jobs[_selected].edge_id)
	elif sim.phase == "playing" and not ctrl.in_garage and not ctrl.cockpit_hud.field_shop_open:
		ctrl.paused_manual = _paused_before
	refresh()
	queue_redraw()


func handle(event: InputEvent) -> bool:
	if not visible:
		return false
	if event is InputEventKey and event.pressed and not event.echo:
		if opened and (event.keycode in [KEY_E,KEY_H] or event.physical_keycode in [KEY_E,KEY_H]):
			_field_action(event.keycode == KEY_E or event.physical_keycode == KEY_E)
			return true
		if event.keycode == KEY_TAB or event.physical_keycode == KEY_TAB or (opened and event.is_action_pressed("ui_cancel")):
			_set_open(not opened)
			return true
	return opened


func _field_action(couple: bool) -> void:
	# Restore the pause state from before Tab before switching to the field drawer.
	_set_open(false)
	if couple:
		ctrl._send_cmd({"action":"couple_manual"})
	else:
		ctrl.cockpit_hud._open_field_shop()


func _focus(x: float) -> void:
	_left = clampf(x - _span * 0.5, 0.0, float(sim.bundle.level.map_size[0]) - _span)
	_target = ""
	_hover = ""
	_site_hover = ""
	_site_index = -1
	_feedback = ""


# Collect facing points back to the last common line, stopping at a trailing merge.
func _approach(edge: String) -> Dictionary:
	var choices := {}
	while true:
		var n: Dictionary = sim.graph.nodes[sim.graph.edges[edge].from]
		if n.type != "junction" or n.get("return_closed",false) or edge not in n.branches or choices.has(n.id):
			break
		choices[n.id] = edge
		edge = n.trunk
	return choices


func _row_rect(i: int) -> Rect2:
	return Rect2(816, 303 + ROW * i, 422, ROW - 2)


func _point(pos: Vector2, detail: bool) -> Vector2:
	var area := DETAIL if detail else OVERVIEW
	var x := (pos.x - _left) / _span if detail else pos.x / float(sim.bundle.level.map_size[0])
	return area.position + area.size * Vector2(x, (pos.y - _map_top) / _map_height)


func _hit(at: Vector2) -> String:
	var nearest := ""
	var distance := 16.0
	for node: Dictionary in sim.graph.nodes.values():
		if node.type != "junction" or node.get("return_closed",false):
			continue
		var p := _point(node.pos, true)
		var d := p.distance_to(at)
		if DETAIL.has_point(p) and d < distance:
			distance = d
			nearest = node.id
	return nearest


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and opened:
		var next := _hit(event.position - _origin)
		_site_index = _index_at(event.position - _origin) if next.is_empty() else -1
		_site_hover = ctrl.outposts.plots[_site_index][0] if _site_index >= 0 else ""
		var row := -1
		for i in sim.bundle.level.jobs.size():
			if _row_rect(i).has_point(event.position - _origin):
				row = i
				break
		_hover_job = row
		_hover = next
		queue_redraw()
		return
	if not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT:
		return
	accept_event()
	var p: Vector2 = event.position - _origin
	if not opened or CLOSE.has_point(p):
		_set_open(not opened)
		return
	if FIELD.has_point(p) or COUPLE.has_point(p):
		_field_action(COUPLE.has_point(p))
		return
	if sim.long_haul and _haul_click(p):
		queue_redraw()
		return
	if HOME.has_point(p):
		_focus(sim.player.find_loco().pos.x)
		_target = sim.find_nearest_unlocked_or_ahead_junction()
	elif OVERVIEW.grow(9).has_point(p):
		_focus((p.x - OVERVIEW.position.x) * sim.bundle.level.map_size[0] / OVERVIEW.size.x)
	else:
		for i in sim.bundle.level.jobs.size():
			if _row_rect(i).has_point(p):
				_selected = i
				var job: Dictionary = sim.bundle.level.jobs[i]
				_choices = _approach(job.edge_id)
				_contract_open = sim.long_haul
				_reply = ""
				var entrance: String = _choices.keys().back() if not _choices.is_empty() else ""
				_focus(0.5 * (sim.graph.nodes[entrance].pos.x + job.pos[0]) if entrance != "" else job.pos[0])
				_target = entrance
				queue_redraw()
				return
		var hit := _hit(p)
		if not hit.is_empty():
			_set_switch(hit)
	queue_redraw()


func _set_switch(id: String, branch := -1) -> void:
	if sim.graph.nodes[id].get("return_closed",false):
		return
	_target = id
	if id.begins_with("sw_return_"):
		var state: String = sim.combat_stats.return_lines[id.right(1)]
		if state != "ready":
			_feedback = RETURN_STATE[state]
			return
		if sim.graph.nodes[id].switch_index == branch:
			return
	var result := sim.apply_command({"action":"toggle_switch", "node_id":id, "switch_index":branch})
	_feedback = "已扳动" if result.ok else "占用锁闭"


func _line_rect(i: int, branch: int) -> Rect2:
	return Rect2(479 + i*223 + (1-branch)*69, 32, 65, 38)


func _haul_click(p: Vector2) -> bool:
	for i in 2:
		for branch in 2:
			if _line_rect(i,branch).has_point(p):
				var id := "sw_return_a" if i == 0 else "sw_return_b"
				if sim.graph.nodes[id].get("return_closed",false):
					return true
				_focus(sim.graph.nodes[id].pos.x)
				_set_switch(id,branch)
				return true
	if not _contract_open or not Rect2(804,252,444,432).has_point(p):
		return false
	if ORDER_LIST.has_point(p):
		_contract_open = false
		_hover_job = -1
		return true
	var id: String = sim.bundle.level.jobs[_selected].id
	var info := Contracts.describe(sim,id)
	for mode: String in SIGN:
		if SIGN[mode].has_point(p) and _can_choose(info,mode):
			var result := sim.apply_command({"action":"haul_contract","job_id":id,"mode":mode})
			_reply = result.message
	return true


func _can_choose(info: Dictionary, mode: String) -> bool:
	if mode == "cancel":
		return info.can_cancel
	return mode != info.mode and (info.can_sign or info.can_change)


static func active_edges(world: SimulationWorld) -> Dictionary:
	var marked := {}
	var visited := {}
	var direction := world.get_active_travel_sign()
	var tip := world.player.get_front_bumper_loc(world.graph) if direction > 0 else world.player.get_rear_bumper_loc(world.graph)
	var edge: String = tip.edge_id
	var travel: int = direction * tip.dir
	while not visited.has(edge):
		marked[edge] = true
		visited[edge] = true
		var node := world.graph.get_exit_node(edge, travel)
		var step := world.graph.step_across_node(node, edge, false)
		if step.blocked:
			break
		# A return repeats part of the approach exactly once. Preview its
		# second pass on the through line without moving the actual switch.
		if world.long_haul and node.begins_with("sw_return_") and step.edge_id.begins_with("e_return_"):
			if marked.has(step.edge_id):
				edge = world.graph.nodes[node].branches[0]
				travel = 1
				continue
			visited.clear()
		edge = step.edge_id
		travel = step.dir
	return marked


func _nearest_job() -> int:
	var best := -1
	var distance := INF
	var loco := sim.player.find_loco()
	var route := active_edges(sim)
	var width := float(sim.bundle.level.map_size[0])
	var operations := sim.combat_stats.has("operations")
	for i in sim.bundle.level.jobs.size():
		var job: Dictionary = sim.bundle.level.jobs[i]
		var state: Dictionary = sim.combat_stats.get("jobs", {}).get(job.id, {})
		if state.get("done", false):
			continue
		var delta := (loco.pos as Vector2).distance_to(Vector2(job.pos[0], job.pos[1]))
		if job.edge_id != loco.edge_id:
			if operations and (sim.manifest_state[1].done or job.pos[0] < loco.pos.x and not route.has(job.edge_id)):
				continue
			delta += width if route.has(job.edge_id) else 2.0*width
			if operations:
				var west: Variant = sim.GrandJobs.PARTNERS.find_key(job.id)
				if west != null and sim.combat_stats.jobs[west].done and loco.pos.x < sim.graph.nodes.sw_east_split.pos.x:
					delta -= width * 1.5
			if job.pos[0] < loco.pos.x:
				delta += 2.0*width
		if delta < distance:
			distance = delta
			best = i
	return best


func _handoff_hint(job: Dictionary, state: Dictionary, s: float) -> String:
	var next := -1
	var nearest := INF
	var forward := sim.player.speed_kmh >= 0.0
	for i in job.points.size():
		if i in state.collected:
			continue
		var gap: float = job.points[i].s - s
		if absf(gap) <= job.radius:
			return "按 W 鸣笛交接  ·  第 %d 处" % (i+1)
		var rank := absf(gap)
		if (gap > 0) != forward and rank > 700:
			rank += sim.graph.get_edge_length(job.edge_id)
		if rank < nearest:
			nearest = rank
			next = i
	if next < 0:
		return "已交齐"
	var gap: float = job.points[next].s - s
	var verb := "前进" if gap > 0 else "倒回"
	return "%d/3   %s %du 按 W" % [state.collected.size(),verb,ceili(absf(gap)-job.radius)]


func _job_hint(job: Dictionary, state: Dictionary, loco: Dictionary) -> String:
	if state.done:
		return "已领 $%d" % job.cash
	if loco.edge_id != job.edge_id:
		if state.has("advance"):
			return "重跑可补 $%d" % (job.cash-state.advance)
		return Contracts.requirement(sim,job)
	var gap: float = job.s-loco.raw_s
	var speed := absf(sim.player.speed_kmh)
	match job.kind:
		"collect":
			return _handoff_hint(job,state,loco.raw_s)
		"slow":
			if state.has("checking"):
				return "保持 ≤%d  ·  已过 %d%%" % [job.limit,floori(state.progress*100)]
			if gap < -job.radius:
				return "倒回 %du  ·  ≤%d 重验" % [ceili(-gap-job.radius),job.limit]
			if absf(gap) <= job.radius:
				return "驶出标区再低速重验"
			var cue := "减速" if speed > job.limit and gap-job.radius <= sim.stopping_distance_u(false)+240 else "限速"
			return "%s ≤%d  ·  距标 %du" % [cue,job.limit,ceili(gap-job.radius)]
		"stop":
			if absf(gap) <= job.radius:
				if not is_zero_approx(speed):
					return "空格刹停  ·  停稳 %d 秒" % job.hold
				var phase := "装车" if state.progress < 0.5 else "绑扎"
				return "%s  ·  再停 %.1f 秒" % [phase,job.hold*(1.0-state.progress)]
			if gap < 0.0:
				return "越站  ·  倒回 %du" % ceili(-gap)
			if gap <= sim.stopping_distance_u(true)+90:
				return "空格刹停  ·  距站 %du" % ceili(gap)
			return "距站 %du  ·  停 %d 秒" % [ceili(gap),job.hold]
		"sprint":
			if state.failed:
				if state.has("advance"):
					return "驶离重跑  ·  补 $%d" % (job.cash-state.advance)
				return "迟到仍付 $%d  ·  %du" % [sim.GrandJobs._late_cash(sim,job),ceili(gap)]
			if state.started:
				return "剩 %.1f 秒  ·  %du" % [maxf(0.0,state.deadline-sim.sim_time),ceili(gap)]
	return Contracts.requirement(sim,job)


func _text(value: String, x: float, y: float, px: int, color: Color, width: int, bold := false, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(_bold if bold else _font, Vector2(x,y), value, align, width, px, color)


func _illustration(i: int, p: Vector2, width: int) -> void:
	var unit := ORDERS.get_size() / Vector2(4,2)
	var picture := Rect2(p,Vector2.ONE*width)
	Kit.plate(self,picture.grow(2),true)
	draw_texture_rect_region(ORDERS,picture,Rect2(Vector2(i%4,floori(i/4.0))*unit,unit).grow(-3))


func _switch_badge(center: Vector2) -> void:
	draw_circle(center+Vector2.DOWN, 19, Color("#b0b08a"), true,-1,true)
	draw_circle(center, 19, INK, true,-1,true)
	draw_arc(center, 16, 0, TAU, 48, Kit.EDGE, 1.5, true)
	for d in [-1,1]:
		draw_polyline(PackedVector2Array([center+Vector2(d*2,10),center+Vector2(d*2,-10)]),PAPER,1.5,true)
		draw_line(center+Vector2(d*2,2), center+Vector2(d*2+8,-8), GOLD,1.5,true)
	for i in 5:
		draw_line(center+Vector2(-5,-9+4*i), center+Vector2(4,-9+4*i), PAPER)


func _draw() -> void:
	if sim == null or not sim.bundle.level.get("grand", false):
		return
	var states: Dictionary = sim.combat_stats.get("jobs", {})
	var jobs: Array = sim.bundle.level.jobs
	var done := 0
	for state: Dictionary in states.values():
		if state.get("done", false):
			done += 1
	if not opened:
		var info := preload("res://view/battle/turnout_advice.gd").advice(sim, ctrl._shown_switch)
		if info.show:
			Kit.plate(self, Rect2(Vector2.ZERO, size))
			Kit.plate(self, Rect2(7,6,248,52), true)
			_text(info.title, 15, 26, 14, GOLD if info.locked else GREEN, 229, true)
			_text(info.body, 15, 47, 12, PAPER, 231, true)
			return
		var nearby := _nearest_job()
		var summary := "沿线收入   +$%d" % sim.combat_stats.get("job_cash", 0)
		var heading := ""
		if nearby >= 0:
			var job: Dictionary = jobs[nearby]
			var state: Dictionary = states.get(job.id, {})
			var loco := sim.player.find_loco()
			var hint := "查看线路"
			if sim.combat_stats.has("operations"):
				if loco.edge_id == job.edge_id:
					heading = "%s  $%d" % [job.title,job.cash-state.get("advance",0)]
					hint = _job_hint(job,state,loco)
				else:
					hint = "可选  $%d" % job.cash
					var west: Variant = sim.GrandJobs.PARTNERS.find_key(job.id)
					if west != null and states[west].done:
						hint = "P 站" + sim.GrandJobs.SUPPORT[west]
			elif loco.edge_id == job.edge_id:
				var distance := ceili(absf(job.s - loco.raw_s))
				match job.kind:
					"stop":
						hint = "距站 %du" % distance if distance > job.radius else "停稳 %ds   %d%%" % [job.hold, floori(state.progress*100)]
					"slow":
						hint = "≤%d   距标 %du" % [job.limit, distance]
					"sprint":
						hint = "剩 %.1fs" % maxf(0, state.deadline-sim.sim_time) if state.started else "进线计时"
					"collect":
						hint = "收集   %d / %d" % [state.collected.size(), job.points.size()]
				if state.failed:
					hint = "退出再试" if job.kind == "sprint" else "低速倒回"
			if sim.combat_stats.has("operations"):
				summary = hint if not heading.is_empty() else "%s  ·  %s" % [job.title,hint]
			else:
				summary = "%02d  %s   ·   %s" % [nearby + 1, job.title, hint]
		elif sim.combat_stats.get("operations",{}).get("oil_armor",0.0) > 0:
			summary = "油罐护甲  ·  剩余 %d" % ceili(sim.combat_stats.operations.oil_armor)
		Kit.plate(self, Rect2(Vector2.ZERO, size))
		if nearby >= 0:
			_illustration(nearby,Vector2(10,12),40)
		else:
			_switch_badge(Vector2(31,32))
		Kit.plate(self, Rect2(54,6,196,52), true)
		var weather := String(ctrl.atmosphere.status_label()) if ctrl.get("atmosphere") != null else ""
		_text("[Tab]  " + (weather if heading.is_empty() else heading), 62, 25, 13, PAPER, 142, true)
		_text("%d/%d" % [done, jobs.size()], 205, 25, 13, GREEN, 36, true, HORIZONTAL_ALIGNMENT_RIGHT)
		_text(summary, 62, 47, 13, GOLD, 181)
		return

	draw_rect(Rect2(Vector2.ZERO, size), Color("#0d0e0acc"))
	draw_set_transform(_origin)
	Kit.plate(self, Rect2(19, 15, 1242, 690))
	Kit.plate(self, Rect2(34, 29, 358, 43), true)
	_switch_badge(Vector2(61,50))
	if sim.long_haul:
		_text("长途联运", 90, 58, 21, PAPER, 96, true)
		if ctrl.get("atmosphere") != null:
			_text(ctrl.atmosphere.status_label(), 184, 57, 14, CYAN, 132, true, HORIZONTAL_ALIGNMENT_RIGHT)
	else:
		_text("松川谷地", 90, 58, 22, PAPER, 114, true)
		_text("调度图", 207, 57, 16, MUTED, 94)
	draw_rect(Rect2(324,37,58,27), GOLD)
	_text("已暂停", 324, 56, 14, INK, 58, true, HORIZONTAL_ALIGNMENT_CENTER)
	if sim.long_haul:
		_draw_return_lines()
	else:
		draw_line(Vector2(410,40), Vector2(437,40), GOLD, 4)
		_text("当前线路", 446, 45, 14, GOLD, 72)
		Kit.lamp(self, Vector2(424,63), 5, GREEN)
		_text("列车位置", 446, 68, 14, GREEN, 72)
		var current := true
		for i in 3:
			var complete := bool(sim.manifest_state[i].done)
			var highlight := current and not complete
			var x := 532 + i * 122
			var tint := GREEN if complete else (GOLD if highlight else MUTED)
			draw_rect(Rect2(x,34,111,34), Color(tint,0.13))
			draw_rect(Rect2(x,34,28,34), tint)
			_text(["D","P","F"][i],x,57,17,INK,28,true,HORIZONTAL_ALIGNMENT_CENTER)
			_text(["卸客","接油","签收"][i] + ("完毕" if complete else ""), x+28,57,16,tint,83,true,HORIZONTAL_ALIGNMENT_CENTER)
			current = current and complete
		if ctrl.get("atmosphere") != null:
			_text(ctrl.atmosphere.status_label(), 924, 57, 15, CYAN, 146, true, HORIZONTAL_ALIGNMENT_RIGHT)
	Kit.button(self, CLOSE, false, CLOSE.has_point(get_local_mouse_position()-_origin))
	_text("关闭地图  [Tab]", CLOSE.position.x, 40, 14, PAPER, int(CLOSE.size.x), true, HORIZONTAL_ALIGNMENT_CENTER)
	Kit.button(self, FIELD, false, FIELD.has_point(get_local_mouse_position()-_origin))
	_text("增挂与抢修  [H]", FIELD.position.x, 68, 14, GREEN, int(FIELD.size.x), true, HORIZONTAL_ALIGNMENT_CENTER)
	var active := active_edges(sim)
	_map(false, active)
	_map(true, active)
	_text("区间详图", 40, 286, 19, PAPER, 98, true)
	Kit.button(self, COUPLE, false, COUPLE.has_point(get_local_mouse_position()-_origin))
	var action := "停稳交客  [E]" if sim.combat_stats.has("operations") and not sim.manifest_state[0].done else "轨道接挂  [E]"
	_text(action, COUPLE.position.x, 285, 15, GREEN, int(COUPLE.size.x), true, HORIZONTAL_ALIGNMENT_CENTER)
	_text("点上图定位，点岔改线", 267, 285, 14, MUTED, 143)
	_site_symbol(Vector2(419,279),_site_hover,false,_site_index)
	var note := "指向要塞查看绕行路线"
	if _site_index >= 0:
		var label: String = sim.garrisons.forts.get(_site_index,"敌军"+SITE_NAMES[_site_hover])
		if not sim.structures.sites[_site_index].alive:
			note = label + "  ·  已摧毁"
		elif _site_hover in ["field","garage"] or sim.garrisons.forts.has(_site_index):
			note = "%s  ·  待命 %d" % [label,sim.garrisons.remaining(_site_index)]
		else:
			note = label + "  ·  完好"
	_text(note,438,285,15,RED,207,true)
	Kit.button(self, HOME, false, HOME.has_point(get_local_mouse_position()-_origin))
	_text("定位列车", HOME.position.x, 285, 15, GREEN, int(HOME.size.x), true, HORIZONTAL_ALIGNMENT_CENTER)
	_draw_switch()
	Kit.plate(self, Rect2(37,620,752,64),true)
	Kit.plate(self, Rect2(804,252,444,432),true)
	if sim.long_haul and _contract_open:
		_draw_contract(jobs[_selected])
	else:
		_text("支线订单", 819, 285, 20, PAPER, 105, true)
		_text("完成 %d / %d" % [done, jobs.size()], 927, 284, 15, GOLD, 108, true)
		_text("已收  $%d" % sim.combat_stats.get("job_cash",0), 1040, 285, 16, GREEN, 192, true, HORIZONTAL_ALIGNMENT_RIGHT)
		draw_line(Vector2(818,295),Vector2(1234,295),RULE)
		for i in jobs.size():
			_draw_job(i, jobs[i], states.get(jobs[i].id, {}))
		var tip := "沿途自动接单。点选订单可查看条款。" if sim.long_haul else "点选查看路线。订单沿途自动触发，可跳过。"
		if sim.combat_stats.has("operations"):
			tip = ("点单看条款" if sim.long_haul else "点单看路线") + "。单段付费，配对到 P 站领支援。"
		_text(tip, 818, 669, 15, MUTED, 420)
	if _selected >= 0 and _selected < jobs.size():
		var job: Dictionary = jobs[_selected]
		_illustration(_selected,Vector2(46,628),48)
		_text("%02d   %s" % [_selected + 1,job.title], 106, 645, 18, GOLD, 182, true)
		_text(ctrl._friendly_edge_name(job.edge_id), 294, 639, 15, CYAN, 215)
		var remaining := 0
		for id: String in _choices:
			var n: Dictionary = sim.graph.nodes[id]
			if n.branches[n.switch_index] != _choices[id]:
				remaining += 1
		var tip := "扳动青圈内的道岔，还剩 %d 处" % remaining if remaining else "入口道岔已对准"
		_text(tip, 510, 639, 15, CYAN if remaining else GREEN, 263, true, HORIZONTAL_ALIGNMENT_RIGHT)
		var detail: String = job.detail
		if sim.combat_stats.has("operations"):
			detail = _job_hint(job,states[job.id],sim.player.find_loco()) + "    ·    " + sim.GrandJobs.pair_hint(sim,job.id)
		_text(detail, 106, 670, 15, PAPER, 668)
	else:
		_text("前方暂无订单。继续执行运输任务。", 48, 657, 17, GREEN, 710)

func _draw_return_lines() -> void:
	var mouse := get_local_mouse_position()-_origin
	var hint := _target if _hover.is_empty() else _hover
	for i in 2:
		var key := "a" if i == 0 else "b"
		var node: Dictionary = sim.graph.nodes["sw_return_"+key]
		var state: String = sim.combat_stats.return_lines[key]
		var x := 405 + i*223
		_text("A  河西" if i == 0 else "B  新仓",x,45,16,PAPER,73,true)
		_text(RETURN_STATE[state],x,66,14,CYAN if state == "ready" else (MUTED if state == "skipped" else GREEN),73)
		for branch in 2:
			var box := _line_rect(i,branch)
			if box.has_point(mouse):
				hint = node.id
			var chosen: bool = state == "ready" and node.switch_index == branch
			Kit.button(self,box,chosen,box.has_point(mouse),state!="ready" or node.locked_by!="")
			_text("直行" if branch == 0 else "绕行",box.position.x,57,15,INK if chosen and node.locked_by=="" else PAPER,65,true,HORIZONTAL_ALIGNMENT_CENTER)
	var heading := "可分别绕行两条联络线，进岔前可改道"
	var body := "D 卸客      P 接油      F 签收"
	if hint == "sw_return_a":
		var free := Contracts.deposit_free(sim)
		heading = "A  河西挂空车，已免押金" if free else "A  河西挂空车，押金 $100"
		body = "完好送达可抢修。" if free else "交车退押金，完好送达可抢修。"
	elif hint == "sw_return_b":
		heading = "B  新仓接工程队"
		body = "已有吊运优先权，改付 $120。" if Contracts.window_ready(sim) else "送达后，吊机下次多等 6 秒。"
	_text(heading,854,45,14,GOLD,232,true)
	_text(body,854,66,14,MUTED,232)


func _draw_contract(job: Dictionary) -> void:
	var info := Contracts.describe(sim,job.id)
	var state: Dictionary = sim.combat_stats.jobs[job.id]
	var mouse := get_local_mouse_position()-_origin
	_illustration(_selected,Vector2(823,269),42)
	_text("%02d   %s" % [_selected+1,job.title],879,285,19,PAPER,227,true)
	_text("附加条款%s    基础报酬 %s" % [info.status,job.reward_text],880,308,14,CYAN,343)
	Kit.button(self,ORDER_LIST,false,ORDER_LIST.has_point(mouse))
	_text("订单列表",ORDER_LIST.position.x,287,15,PAPER,107,true,HORIZONTAL_ALIGNMENT_CENTER)
	draw_line(Vector2(821,323),Vector2(1230,323),RULE)
	_text("任务要求    " + info.time,823,348,15,PAPER,255)
	if state.done or state.started:
		_text("基础单  " + _job_status(job,state),1085,348,14,GREEN if state.done else CYAN,143,true,HORIZONTAL_ALIGNMENT_RIGHT)
	_text("牵引余量  %+d       接油后  %+d" % [info.reserve,info.after_pickup],823,372,15,RED if mini(info.reserve,info.after_pickup)<0 else MUTED,406)
	for mode: String in ["quiet","pressure"]:
		var y := 404 if mode=="quiet" else 466
		var active: bool = info.mode == mode and (info.can_cancel or state.get("contract","")=="done")
		var ink := GREEN if mode == "quiet" else GOLD
		draw_rect(Rect2(818,y-18,416,56),Color(ink,0.15 if active else 0.055))
		draw_rect(Rect2(818,y-18,4,56),ink if active else RULE)
		Kit.lamp(self,Vector2(833,y-6),4,ink,active)
		var title := "稳健条款" if mode=="quiet" else "加急条款"
		_text(title,846,y,16,ink,230,true)
		if active:
			_text(info.status,1080,y,15,ink,142,true,HORIZONTAL_ALIGNMENT_RIGHT)
		_contract_text(info[mode],y+24,PAPER)
	draw_line(Vector2(821,507),Vector2(1230,507),RULE)
	if info.can_sign or info.can_change:
		_text(info.risk,948,466,14,RED,248,true)
	elif info.can_cancel:
		_contract_text("放弃后将摘下加挂车辆，且不能重签。" if state.get("attached",false) else "放弃后不能重签。",530,RED)
	var hint: String = info.hint
	if hint == info.quiet or hint == info.pressure:
		hint = "已领取基础报酬。继续执行附加条款。" if state.done else "完成附加条款可另领奖励。"
	_contract_text(hint,557,MUTED)
	if not info.can_sign and not info.can_cancel:
		_text("附加条款已关闭   /   " + info.status,823,608,16,MUTED,405,true,HORIZONTAL_ALIGNMENT_CENTER)
		_contract_text(_reply if _reply!="" else "返回列表，选择其他订单。",659,CYAN)
		return
	for mode: String in SIGN:
		var box: Rect2 = SIGN[mode]
		var chosen: bool = mode == info.mode and info.can_cancel
		var enabled := _can_choose(info,mode)
		var caption := "撤销附加条款"
		if mode != "cancel":
			var verb := "已选" if chosen else ("改签" if info.can_change else "签订")
			caption = verb + ("稳健" if mode=="quiet" else "加急")
		Kit.button(self,box,chosen,box.has_point(mouse),not enabled and not chosen)
		_text(caption,box.position.x,615,15,INK if chosen else (PAPER if enabled else MUTED),int(box.size.x),true,HORIZONTAL_ALIGNMENT_CENTER)
	var action_hint := "可选一份附加条款，也可直接执行订单。" if info.can_sign else "附加条款执行中，放弃将失去额外奖励。"
	_contract_text(_reply if _reply!="" else action_hint,659,CYAN)


func _contract_text(value: String, baseline: int, ink: Color) -> void:
	var px := 15
	while px > 11 and _font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x > 406:
		px -= 1
	_text(value,823,baseline,px,ink,406)


func _chapter_orders() -> Array:
	return preload("res://sim/mission/story_chapters.gd").orders(sim.combat_stats.get("story",{}))


func _draw_job(i: int, job: Dictionary, state: Dictionary) -> void:
	var row := _row_rect(i)
	var selected := _selected == i
	var done := bool(state.get("done", false))
	var ink := INK if selected else (GREEN if done else PAPER)
	var y := row.position.y
	Kit.button(self, row, selected, i == _hover_job)
	if job.id in _chapter_orders():
		draw_rect(Rect2(row.position,Vector2(5,row.size.y)),GREEN if done else GOLD)
	draw_rect(Rect2(823,y+6,30,28), Color("#22241a"))
	_text("%02d" % (i+1), 823, y+26, 16, GOLD if selected else ink, 30, true, HORIZONTAL_ALIGNMENT_CENTER)
	_mark(job.kind, Vector2(986, y+20), ink)
	_illustration(i,Vector2(857,y+5),30)
	_text(job.title, 894, y+25, 15, ink, 84, true)
	var status := _job_status(job,state)
	if sim.long_haul:
		var info := Contracts.describe(sim,job.id)
		if info.mode != "":
			status = ("稳健" if info.mode == "quiet" else "加急") if info.can_cancel else info.status
	_text(status, 1006, y+25, 14, ink, 53)
	_text(job.reward_text, 1058, y+25, 14, INK if selected else (GREEN if done else GOLD), 167, false, HORIZONTAL_ALIGNMENT_RIGHT)


func _job_status(job: Dictionary, state: Dictionary) -> String:
	if state.get("done",false):
		return "已领"
	if sim.combat_stats.has("operations"):
		if state.has("advance") and (state.failed or not state.started):
			return "已预付"
		if job.kind=="collect" and not state.started:
			return "鸣笛 W"
		if state.has("checking"):
			return "%d%%" % floori(state.progress*100)
	if not state.get("started",false):
		return {"stop":"停车", "slow":"慢行", "sprint":"限时", "collect":"收集"}.get(job.kind, "")
	if state.get("failed",false):
		return "可重试"
	if job.kind == "sprint":
		return "%.1fs" % maxf(0.0,state.deadline-sim.sim_time)
	if job.kind == "collect":
		return "%d/%d" % [state.collected.size(),job.points.size()]
	return "%d%%" % floori(state.get("progress", 0.0)*100)


func _mark(kind: String, p: Vector2, col: Color) -> void:
	match kind:
		"stop":
			for x in [-5,2]:
				draw_rect(Rect2(p+Vector2(x,-7),Vector2(4,14)),col)
		"slow":
			for x in [-2,4]:
				draw_polyline(PackedVector2Array([p+Vector2(x+2,-6),p+Vector2(x-3,0),p+Vector2(x+2,6)]),col,2,true)
		"sprint":
			draw_arc(p,7,0,TAU,24,col,1.8,true)
			draw_line(p+Vector2(-2,-10),p+Vector2(2,-10),col,2)
			draw_polyline(PackedVector2Array([p+Vector2(0,-5),p,p+Vector2(4,1)]),col,1.6,true)
		"collect":
			for i in 3:
				draw_rect(Rect2(p+Vector2(7*(i-1)-3,-3),Vector2(5,6)),col)


func _draw_switch() -> void:
	var id := _target if _hover.is_empty() else _hover
	var node: Dictionary = sim.graph.nodes.get(id, {})
	Kit.plate(self, Rect2(37, 552, 752, 61), true)
	if sim.garrisons.forts.has(_site_index):
		var status := "沿当前股道通过会遭遇守军" if sim.structures.sites[_site_index].alive else "增援已中止，留意附近残部"
		_text(sim.garrisons.forts[_site_index] + "   /   " + status, 52, 577, 16, PAPER, 710, true)
		_text("绕行    " + sim.garrisons.BYPASS[_site_index], 52, 600, 15, CYAN, 710)
		return
	if node.is_empty() or node.get("return_closed",false) or not DETAIL.has_point(_point(node.pos, true)):
		_text("指向道岔查看去向。红色道岔已占用，等整列驶离后再扳动。", 52, 577, 16, PAPER, 705, true)
		_text("西段路标　沿白箭头通行，黄杠表示未选线路。", 52, 600, 15, GOLD, 705)
		return
	var locked: bool = node.locked_by != ""
	var note := "占用锁闭" if locked else (_feedback if id == _target and _feedback != "" else "可扳动")
	_text(node.label, 52, 577, 16, PAPER, 576, true)
	_text(note, 632, 577, 15, RED if locked else GREEN, 142, true, HORIZONTAL_ALIGNMENT_RIGHT)
	var edge: String = node.branches[node.switch_index]
	var other: String = node.branches[1 - int(node.switch_index)]
	_text("当前    " + ctrl._friendly_edge_name(edge), 52, 600, 15, GOLD, 352)
	_text("另向    " + ctrl._friendly_edge_name(other), 414, 600, 15, MUTED, 358)


func _path(points: PackedVector2Array, detail: bool, color: Color, width: float) -> void:
	if not detail:
		draw_polyline(points, color, width, true)
		return
	var box := PackedVector2Array([DETAIL.position, Vector2(DETAIL.end.x,DETAIL.position.y),
		DETAIL.end, Vector2(DETAIL.position.x,DETAIL.end.y)])
	for segment in Geometry2D.intersect_polyline_with_polygon(points, box):
		if segment.size() > 1:
			draw_polyline(segment, color, width, true)


func _contours(detail: bool, area: Rect2, level: Dictionary) -> void:
	for patch: Dictionary in level.terrain.get("patches", []):
		var e: Array = patch.ellipse
		var center := _point(Vector2(e[0], e[1]),detail)
		var radius := _point(Vector2(e[0]+e[2], e[1]+e[3]),detail) - center
		if not area.intersects(Rect2(center-radius,radius*2)):
			continue
		var forest: bool = patch.kind == "forest"
		var pigment := Color("#53603962") if forest else Color("#75533751")
		for i in range(3 if forest else 5):
			var points := PackedVector2Array()
			for j in 49:
				var a := TAU * j / 48
				var k := 0.98 - 0.15*i + 0.07 * sin(a*5+e[1]) + 0.04 * sin(a*9+e[0]+i)
				points.append((center + radius*Vector2.from_angle(a)*k).clamp(area.position,area.end))
			if i == 0 and forest and area.encloses(Rect2(center - radius, radius*2)):
				draw_colored_polygon(points.slice(0,48),Color("#5c6b403f"))
			draw_polyline(points,pigment,1,true)


func _layout_sites() -> void:
	# Map-space offsets stay constant when the player pans horizontally.
	_site_offsets.clear()
	var obstacles: Array[Vector3] = []
	for edge: Dictionary in sim.graph.edges.values():
		for i in range(0,edge.pts.size(),10):
			var p := _point(edge.pts[i],true)
			obstacles.append(Vector3(p.x,p.y,14))
	for node: Dictionary in sim.graph.nodes.values():
		if node.type in ["junction","buffer"]:
			var p := _point(node.pos,true)
			obstacles.append(Vector3(p.x,p.y,29))
	for job: Dictionary in sim.bundle.level.jobs:
		var p := _point(Vector2(job.pos[0],job.pos[1]),true)
		obstacles.append(Vector3(p.x,maxf(p.y-16,DETAIL.position.y+6),24))
	for plot: Array in ctrl.outposts.plots:
		if not SITE_NAMES.has(plot[0]):
			continue
		var site := Vector2(plot[1],plot[2])
		var p := _point(site,true)
		var nearby: Array[Vector3] = []
		for item in obstacles:
			if absf(item.x-p.x)<80 and absf(item.y-p.y)<80:
				nearby.append(item)
		var offset := _clear_offset(p,nearby)
		_site_offsets[site] = offset
		obstacles.append(Vector3(p.x+offset.x,p.y+offset.y,23))


func _clear_offset(p: Vector2, nearby: Array[Vector3]) -> Vector2:
	for radius in [0,9,15,22,30,40,50]:
		for i in (1 if radius==0 else 12):
			var delta := Vector2.from_angle(TAU*i/12.0)*float(radius)
			var q := p+delta
			if q.y<DETAIL.position.y+11 or q.y>DETAIL.end.y-11:
				continue
			var clear := true
			for item in nearby:
				if q.distance_squared_to(Vector2(item.x,item.y)) < item.z*item.z:
					clear = false
					break
			if clear:
				return delta
	return Vector2.ZERO


func _site_point(plot: Array) -> Vector2:
	var site := Vector2(plot[1],plot[2])
	return _point(site,true) + _site_offsets.get(site,Vector2.ZERO)


func _site_at(at: Vector2) -> String:
	var i := _index_at(at)
	return ctrl.outposts.plots[i][0] if i >= 0 else ""


func _index_at(at: Vector2) -> int:
	if DETAIL.has_point(at):
		for i in ctrl.outposts.plots.size():
			var plot: Array = ctrl.outposts.plots[i]
			if SITE_NAMES.has(plot[0]):
				var p := _site_point(plot)
				if DETAIL.grow(-10).has_point(p) and at.distance_to(p)<=10:
					return i
	return -1


func _site_symbol(p: Vector2, kind: String, hover: bool, id := -1) -> void:
	var rim := Color("#fff4ce") if hover else Color("#e0c597")
	var diamond := PackedVector2Array([p+Vector2.UP*10,p+Vector2.RIGHT*10,p+Vector2.DOWN*10,p+Vector2.LEFT*10,p+Vector2.UP*10])
	var disabled: bool = id >= 0 and not sim.structures.sites[id].alive
	draw_colored_polygon(diamond,INK if disabled else RUST)
	draw_polyline(diamond,rim,2.2 if hover else 1.1,true)
	if disabled:
		for sign in [1,-1]:
			var d := Vector2(3,sign*3)
			draw_line(p-d,p+d,MUTED,2,true)
		return
	if sim.garrisons.forts.has(id):
		draw_rect(Rect2(p-Vector2(4,1),Vector2(8,5)),PAPER)
		for x in [-4,0,4]:
			draw_line(p+Vector2(x,-4),p+Vector2(x,0),PAPER,2)
		draw_rect(Rect2(p+Vector2(-1,1),Vector2(2,3)),RUST)
		return
	match kind:
		"field":
			draw_line(p-Vector2(0,5),p+Vector2(0,5),PAPER,2,true)
			draw_line(p-Vector2(5,1),p+Vector2(5,-1),PAPER,2,true)
			draw_line(p+Vector2(-2,4),p+Vector2(2,4),PAPER,1.5,true)
		"store":
			draw_rect(Rect2(p-Vector2(4,3),Vector2(8,6)),PAPER)
			draw_line(p-Vector2(0,3),p,RUST,1.6)
		"garage":
			draw_polyline(PackedVector2Array([p+Vector2(-3,3),p+Vector2(-3,-1),p-Vector2(0,4),p+Vector2(3,-1),p+Vector2(3,3)]),PAPER,1.6,true)
		"post":
			draw_arc(p,4,PI,TAU,10,PAPER,2,true)
			draw_line(p+Vector2(-4,2),p+Vector2(4,2),PAPER,2)


func _map(detail: bool, active: Dictionary) -> void:
	var area := DETAIL if detail else OVERVIEW
	var level: Dictionary = sim.bundle.level
	Kit.plate(self, area.grow(10), true)
	Kit.paper(self, area.grow(6))
	_contours(detail, area, level)
	for i in 24:
		var x := area.position.x + area.size.x * i / 24.0
		draw_line(Vector2(x,area.position.y), Vector2(x,area.end.y), Color("#50492e28"))
	for i in 6:
		var y := area.position.y + area.size.y * i / 6.0
		draw_line(Vector2(area.position.x,y), Vector2(area.end.x,y), Color("#50492e28"))
	for river: Dictionary in level.terrain.get("rivers", []):
		var water := PackedVector2Array()
		for point in river.points:
			water.append(_point(Vector2(point[0],point[1]), detail))
		_path(water, detail, Color("#6d9393"), river.width * area.size.x / (_span if detail else float(level.map_size[0])))
	for edge: Dictionary in sim.graph.edges.values():
		var path := PackedVector2Array()
		for i in range(0,edge.pts.size(),3):
			path.append(_point(edge.pts[i], detail))
		path.append(_point(edge.pts[-1], detail))
		var selected: bool = _choices.has(edge.from) and _choices[edge.from] == edge.id
		if selected:
			_path(path, detail, Color("#298679"), 10 if detail else 6)
		_path(path, detail, INK, 6 if detail else 3.5)
		_path(path, detail, GOLD if active.has(edge.id) else Color("#dad6c4"), 2.8 if detail else 1.6)
	if not detail:
		for id in sim.garrisons.forts:
			var point := _point(sim.structures.sites[id].pos,false)
			_site_symbol(point+Vector2(0,-9),"post",false,id)
	else:
		for id in ctrl.outposts.plots.size():
			var plot: Array = ctrl.outposts.plots[id]
			if SITE_NAMES.has(plot[0]):
				var pin := _site_point(plot)
				if DETAIL.grow(-10).has_point(pin):
					var source := _point(Vector2(plot[1],plot[2]),true)
					if source.distance_to(pin)>11 and DETAIL.has_point(source):
						draw_line(source,pin,RUST,1.2,true)
					_site_symbol(pin,plot[0],pin.distance_to(get_local_mouse_position()-_origin)<=10,id)
	for node: Dictionary in sim.graph.nodes.values():
		var p := _point(node.pos, detail)
		if node.type != "junction" or not area.has_point(p):
			continue
		if node.get("return_closed",false):
			draw_circle(p, 4 if detail else 2.5, INK)
			draw_circle(p, 3 if detail else 1.5, MUTED)
			continue
		var ink := RED if node.locked_by != "" else GOLD
		if not detail:
			draw_circle(p, 3.5, INK)
			draw_circle(p, 2.4, ink)
			continue
		var branch: String = node.branches[node.switch_index]
		if _choices.has(node.id) and branch != _choices[node.id]:
			draw_arc(p, 17, 0, TAU, 36, Color("#145a55"), 5, true)
			draw_arc(p, 17, 0, TAU, 36, CYAN, 2.4, true)
		var sign_dir := 1 if sim.graph.edges[branch].from == node.id else -1
		var target := _point(sim.graph.sample_directed(branch, 176.0, sign_dir).pos, true)
		var arrow := (target - p).normalized()
		var side := arrow.orthogonal() * 4
		if node.id == _hover or (_hover == "" and node.id == _target):
			draw_arc(p, 14, 0, TAU, 32, PAPER, 1.5, true)
		draw_circle(p, 10, INK, true, -1, true)
		draw_arc(p, 9, 0, TAU, 24, ink, 1.5, true)
		draw_colored_polygon(PackedVector2Array([p + arrow * 6,p - arrow * 3 + side,p - arrow * 3 - side]), ink)
	for i in level.jobs.size():
		var job: Dictionary = level.jobs[i]
		if detail and job.kind == "collect":
			var collected: Array = sim.combat_stats.jobs[job.id].collected
			for j in job.points.size():
				var xy: Array = job.points[j].pos
				var marker := _point(Vector2(xy[0],xy[1]), true)
				if area.has_point(marker):
					draw_circle(marker, 5, INK)
					draw_circle(marker, 3, GREEN if j in collected else CYAN)
		var p := _point(Vector2(job.pos[0],job.pos[1]), detail)
		if not area.has_point(p):
			continue
		var offset := Vector2(0, maxf(-16,area.position.y+6-p.y))
		var ink := CYAN if i == _selected else MUTED
		if sim.combat_stats.get("jobs", {}).get(job.id, {}).get("done",false):
			ink = GREEN
		if job.id in _chapter_orders():
			draw_circle(p+offset,14,INK,false,5,true)
			draw_circle(p+offset,14,GOLD,false,3,true)
		draw_line(p,p+offset,INK,1.6)
		draw_rect(Rect2(p+offset-Vector2(9,9), Vector2(18,18)),INK)
		draw_rect(Rect2(p+offset-Vector2(8,8), Vector2(16,16)), ink)
		_text(str(i+1), p.x-8, p.y+offset.y+5, 13, INK, 16, true, HORIZONTAL_ALIGNMENT_CENTER)
	for zone: Dictionary in level.zones:
		var point: Vector2
		var symbol := "F"
		if zone.has("edge_id"):
			point = sim.graph.sample_raw_edge(zone.edge_id, (zone.s_range[0] + zone.s_range[1])*0.5).pos
			symbol = "D" if zone.type == "dropoff" else "P"
		elif zone.type == "finish_buffer":
			point = sim.graph.nodes[zone.node_id].pos
		else:
			continue
		var p := _point(point, detail)
		if area.has_point(p):
			draw_rect(Rect2(p-Vector2(10,10),Vector2(20,20)), GOLD)
			draw_rect(Rect2(p-Vector2(9,9),Vector2(18,18)), INK)
			_text(symbol, p.x-9, p.y+5, 14, GOLD, 18, true, HORIZONTAL_ALIGNMENT_CENTER)
	for car in sim.player.cars:
		var p := _point(car.pos, detail)
		if area.has_point(p):
			draw_circle(p, 6, INK)
			draw_circle(p, 4.5, GREEN)
	if not detail:
		var scale_x := area.size.x / float(level.map_size[0])
		var focus := Rect2(area.position + Vector2(_left*scale_x, 0), Vector2(_span*scale_x, area.size.y))
		draw_rect(focus, Color("#51c5b01b"))
		draw_rect(focus, Color("#1c5f54"), false, 2)
