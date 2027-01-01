extends Control

# A read-only HUD. Projection uses the world canvas (including panning and zoom),
# while lettering and countdowns stay in screen pixels on the simulation clock.
const Kit := preload("res://view/battle/field_kit.gd")
const Threat := preload("res://sim/mission/route_threat.gd")
const METER := Rect2(16, 8, 264, 46)
const LEVELS := ["平静", "警戒", "追兵", "空巡", "封锁", "红警"]
const SIGNAL := Color("#ffd773")
const DANGER := Color("#ff8666")
const FIRE := Color("#ffb18a")
var headline := ""
var secondary := ""
var _notice := ""
var _notice_end := 0.0
var _tone := FIRE
var _fraction := 0.0

var _ctrl: Node


func _init() -> void:
	name = "AlertDisplay"
	mouse_filter = MOUSE_FILTER_IGNORE
	clip_contents = true
	hide()


func announce(message: String, until: float) -> void:
	_notice = message
	_notice_end = until


func refresh(controller: Node) -> void:
	_ctrl = controller
	var hud = controller.cockpit_hud
	var sim: SimulationWorld = controller.sim
	headline = ""
	secondary = ""
	_tone = FIRE
	_fraction = 0.0
	visible = sim.phase == "playing" and not (controller.in_garage or hud.field_shop_open or hud.dispatch.opened)
	if not visible:
		return
	if sim.corridor_posts:
		_read_alert(sim)
	if headline.is_empty() and sim.sim_time < _notice_end:
		headline = _notice
	visible = sim.corridor_posts or not headline.is_empty()
	if visible:
		size = get_viewport_rect().size - Vector2(0, hud.get_bottom_hud_height())
		queue_redraw()


func _read_alert(sim: SimulationWorld) -> void:
	var p = sim.pursuit
	var t = sim.threat
	var now := sim.sim_time
	var pending := _earliest(t.reports)
	var warning: float = p.warning_until - now
	var opening: float = p.opening_until - now
	if warning > 0.0 or p._remaining > 0:
		var delta: Vector2 = p.warning_pos - sim.player.find_loco().pos
		var direction := ["正右", "右下", "正下", "左下", "正左", "左上", "正上", "右上"][roundi(delta.angle() * 4.0 / PI) % 8] as String
		var place := "车头附近" if delta.length() <= p.warning_radius else "车头" + direction + "方"
		headline = "炮击来袭！  %s    %s" % [place, _seconds(warning)] if warning > 0 else "炮击进行中    " + place
		_fraction = warning / 4.0
	elif opening > 0.0 and t.level == 5:
		headline = "全线红警！敌军集结    " + _seconds(opening)
		_fraction = opening / 15.0
	if not pending.is_empty():
		var left: float = pending.deadline - now
		var radio := "敌军呼叫增援" if t.reports.size() == 1 else "%d 处敌军呼叫增援" % t.reports.size()
		radio += "    " + _seconds(left)
		if headline.is_empty():
			headline = radio
			_tone = SIGNAL
			_fraction = left / Threat.WINDOW
		else:
			secondary = radio
	elif not t.ledger.is_empty():
		var recent: Dictionary = t.ledger[t.ledger.keys().back()]
		if now - recent.at <= 2.4 and recent.reason in ["通报中断", "通报已发"]:
			var stopped: bool = recent.reason == "通报中断"
			var result := "敌军呼叫已中断" if stopped else "列车位置已暴露"
			if headline.is_empty():
				headline = result
				_tone = Kit.LIME if stopped else FIRE
			else:
				secondary = result


func _draw() -> void:
	var sim = _ctrl.sim
	if sim.corridor_posts:
		_meter(sim.threat.score, sim.threat.level, sim.threat.last_change, sim.pursuit.live_count)
		if not sim.threat.reports.is_empty():
			_signals(sim, sim.threat.reports, sim.sim_time)
	if not headline.is_empty():
		_strip(8, headline, _tone, _fraction)
		if not secondary.is_empty():
			_strip(35, secondary, SIGNAL, 0.0, true)


func _strip(y: int, caption: String, tint: Color, fraction: float, lower := false) -> void:
	var x := roundf(size.x * 0.5)
	var half := 214.0 if not lower else 161.0
	var h := 25 if not lower else 20
	var fill := Color("#56080bea") if tint == FIRE else (Color("#4d2609ed") if tint == SIGNAL else Color("#1c3529ee"))
	var box := Rect2(x - half, y, 2 * half, h)
	draw_rect(box.grow(1), Color("#100d0cc4"))
	draw_rect(box, fill)
	for sign_x in [-1, 1]:
		var edge := Vector2(x + half * sign_x, y)
		var inside := Vector2(-sign_x * 51.0, 0)
		var down := Vector2(0, h)
		var lit := Color(tint, 0.21)
		var dim := Color(tint, 0)
		draw_polygon([edge,edge+inside,edge+inside+down,edge+down], [lit,dim,dim,lit])
		draw_line(edge, edge + down, tint, 2)
		for i in 3:
			var tick := edge + Vector2(-sign_x * (7 + 5*i), h*0.32)
			draw_line(tick,tick+Vector2(-3*sign_x,h*0.36),Color(tint,0.74-i*0.15),2,true)
	if fraction > 0.0:
		var span := box.size.x * minf(fraction, 1.0)
		draw_rect(Rect2(box.position.x,y+h-2,span,2),tint)
	draw_string(Kit.font(true),box.position + Vector2(0,15 if lower else 18),caption,HORIZONTAL_ALIGNMENT_CENTER,half*2,14 if lower else 17,tint)


static func _earliest(reports: Dictionary) -> Dictionary:
	var pending := {}
	for row: Dictionary in reports.values():
		if pending.is_empty() or row.deadline < pending.deadline:
			pending = row
	return pending


static func _seconds(left: float) -> String:
	# Never show 0.0 while the player still has time to interrupt.
	return "%.1f 秒" % (maxf(1.0, ceilf(left * 10.0 - 0.00001)) * 0.1)


func _meter(score: int, level: int, reason: String, live: int) -> void:
	var ink := Kit.LIME if level == 0 else (DANGER if level >= 4 else SIGNAL)
	Kit.plate(self, METER)
	Kit.plate(self, Rect2(27, 13, 96, 36), true)
	draw_string(Kit.font(true), Vector2(35, 36), "威胁", HORIZONTAL_ALIGNMENT_LEFT, 36, 15, Kit.PAPER)
	draw_string(Kit.font(true), Vector2(72, 38), "%03d" % score, HORIZONTAL_ALIGNMENT_RIGHT, 42, 21, ink)
	for i in 5:
		draw_rect(Rect2(131 + i * 10, 17, 8, 10), ink if level > i else Kit.EDGE)
	draw_string(Kit.font(true), Vector2(185, 28), LEVELS[level], HORIZONTAL_ALIGNMENT_LEFT, 40, 14, ink)
	var gap := "还差 %d" % (Threat.BANDS[level + 1] - score) if level < 5 else "最高"
	draw_string(Kit.font(true), Vector2(216, 28), gap, HORIZONTAL_ALIGNMENT_RIGHT, 54, 13, Kit.PAPER)
	var text := reason if not reason.is_empty() else "敌军尚未察觉"
	var count := "追兵 %d" % live if live > 0 else ""
	draw_string(Kit.font(), Vector2(131, 45), text, HORIZONTAL_ALIGNMENT_LEFT, 84 if live > 0 else 133, 13, Kit.PAPER)
	draw_string(Kit.font(), Vector2(215, 45), count, HORIZONTAL_ALIGNMENT_RIGHT, 50, 13, ink)


func _signals(sim, reports: Dictionary, now: float) -> void:
	var xform: Transform2D = _ctrl.camera.get_canvas_transform()
	for en: Dictionary in sim.active_enemies:
		if not en.alive or not reports.has(en.source_id):
			continue
		var report: Dictionary = reports[en.source_id]
		if not report.members.has(en.id) or not sim.is_visible(en.pos):
			continue
		var progress := clampf((report.deadline - now) / Threat.WINDOW, 0.0, 1.0)
		var p: Vector2 = xform * en.pos
		var dy := 48.0 * xform.x.length() + 16.0
		var above := p + Vector2(0, -dy if p.y - dy >= 172 else dy)
		var limit := Vector2(22, 22)
		var center := above.clamp(Vector2(22, 172), size - limit)
		var axis := center.direction_to(p)
		var tip := center + axis * 21.0
		draw_line(center, tip, Kit.INK, 5, true)
		draw_line(center, tip, SIGNAL, 2, true)
		draw_circle(center, 15.0, Kit.INK, true, -1, true)
		draw_arc(center, 13.0, -PI / 2, -PI / 2 + TAU * progress, 32, SIGNAL, 2.5, true)
		draw_circle(center, 2.0, Kit.PAPER, true, -1, true)
		for a in [0.0, PI]:
			for radius in [5, 8]:
				draw_arc(center, radius, a-0.85, a+0.85, 7, Kit.PAPER, 1.4, true)
