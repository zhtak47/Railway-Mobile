extends Control

const Chapters := preload("res://sim/mission/story_chapters.gd")
const Orders := preload("res://sim/mission/side_orders.gd")
const Crew := preload("res://view/battle/crew_board.gd")
const Names := preload("res://view/battle/crew_identity.gd").NAMES
const Kit := preload("res://view/battle/field_kit.gd")
const BASE := Kit.INK
const PALE := Kit.PAPER
const MUTED := Kit.MUTED
const GOLD := Kit.GOLD
const MINT := Kit.LIME

var ctrl
var sim: SimulationWorld
var expanded := true
var fold := Button.new()
var horn := Button.new()
var _say := ""
var _until := 0.0
var _hidden_at := -1.0
var _phase := -1
var _last_horn := -5.0
var _icons: Array[Dictionary] = []
var _order_site := {}


func setup(game) -> void:
	ctrl = game
	sim = ctrl.sim
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for button in [fold,horn]:
		add_child(button)
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for key in ["normal","hover","pressed","focus"]:
			button.add_theme_stylebox_override(key,StyleBoxEmpty.new())
	fold.accessibility_name = "展开或收起本章目标"
	fold.position = Vector2(16,77)
	fold.size = Vector2(328,37)
	fold.pressed.connect(toggle)
	horn.accessibility_name = "榆亭鸣笛"
	horn.size = Vector2(136,37)
	horn.pressed.connect(whistle)
	hide()


func depart() -> void:
	expanded = true
	_phase = -1
	_say = ""
	_hidden_at = -1.0
	_last_horn = -5.0
	_icons.clear()
	_order_site = {}
	var st: Dictionary = sim.combat_stats.get("story",{})
	match st.get("chapter",0):
		1,8:
			_marker("e_crater_arc",520,180,"榆亭")
			if st.chapter == 8:
				_marker("e_east_neck",100,0,"复验线",0)
				for i in 3:
					_marker("e_east_neck",sim.StoryRun.LAMPS[i],0,str(i+1),i+1)
		5:
			_marker("e_west_neck",1500,180,"西岗")
			_marker("e_east_neck",1812,210,"东岘整备所")


func _marker(edge: String, at: float, radius: float, label: String, lamp := -1) -> void:
	var points := PackedVector2Array()
	if radius > 0:
		for i in 13:
			points.append(sim.graph.sample_raw_edge(edge,at-radius+radius*i/6.0).pos)
	_icons.append({"edge":edge,"name":label,"at":at,"radius":radius,"lamp":lamp,
		"points":points,"pos":sim.graph.sample_raw_edge(edge,at).pos})


func _sync_site(st: Dictionary) -> void:
	var next := Orders.stop(sim,st)
	if next == _order_site:
		return
	_order_site = next
	# At the hut and the east depot both duties share a single platform sign.
	# The other chapters have no fixed signs and can replace the current one.
	if st.chapter not in [1,5,8]:
		_icons.clear()
		if not next.is_empty():
			_marker(next.edge_id,next.s,next.radius,next.label)


func _height(st: Dictionary) -> int:
	if not expanded:
		return 37
	return 160 if st.has("order") else 127


func toggle() -> void:
	expanded = not expanded
	queue_redraw()


static func _hut_hint(st: Dictionary) -> String:
	var order: Dictionary = st.get("order", {})
	if st.chapter != 1 or order.get("kind") != "favor" or order.missed:
		return ""
	if order.paid:
		return "" if st.a else "药包已交。黄线内向前慢行，按 W 得星。"
	if st.a:
		return "鸣笛已得星。黄线内停稳 3 秒交药。"
	if order.hold > 0.0:
		return "交药后在黄线内向前慢行，按 W 得星。"
	return "慢行按 W 得星，黄线内停稳 3 秒交药。"


func whistle() -> void:
	if not visible or ctrl.paused_manual or sim.phase != "playing" or sim.sim_time-_last_horn < 1.5:
		return
	if sim.combat_stats.get("story",{}).get("chapter") != 1:
		return
	_last_horn = sim.sim_time
	ctrl.sound.play_sfx("train_whistle",0.02)
	if sim.StoryRun.whistle(sim):
		var hint := _hut_hint(sim.combat_stats.story)
		_line(hint if hint else "榆亭回了旗。等回去，咱把这事告诉尹姨。")
	elif not sim.combat_stats.story.a:
		_line("等车头进榆亭黄线，挂一挡向前开，再拉笛。")


func _line(value: String) -> void:
	_say = value
	_until = sim.sim_time + 7.0
	_hidden_at = -1.0


func _process(_dt: float) -> void:
	var hud = ctrl.cockpit_hud
	visible = not ctrl.in_garage and sim.phase == "playing" and sim.combat_stats.has("story") and not hud.dispatch.opened and not hud.field_shop_open
	if not visible:
		return
	var st: Dictionary = sim.combat_stats.story
	var ch := Chapters.chapter(st.chapter)
	var phase := int(sim.manifest_state[0].done)+2*int(sim.manifest_state[1].done)
	if phase != _phase:
		_phase = phase
		_last_horn = -5.0
		_line(ch.d if phase == 1 else (ch.p if phase >= 2 else ch.lead[0]))
		if phase==0 and st.chapter==1:
			_line("先在柳津站送客。再去接油，送到三峰发电。")
	# Keep the unread part of the sentence while the helicopter controls occupy the centre.
	if not sim.air_order.is_empty():
		if _hidden_at < 0.0 and sim.sim_time < _until:
			_hidden_at = sim.sim_time
	elif _hidden_at >= 0.0:
		_until += maxf(0.0,sim.sim_time - _hidden_at)
		_hidden_at = -1.0
	horn.visible = st.chapter == 1 and phase == 1 and not st.a and not ctrl.paused_manual
	_sync_site(st)
	fold.position = Vector2(size.x-344,90)
	horn.position = fold.position + Vector2(0,_height(st)+5)
	queue_redraw()


func _text(value: String, x: float, y: float, px: int, tint: Color, width: float, bold := false, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(Kit.font(bold),Vector2(x,y),value,align,width,px,tint)


func _approach(st: Dictionary) -> String:
	# Only interrupt a folded title for a task the driver can still act on here.
	if _phase != 1:
		return ""
	var loco := sim.player.find_loco()
	for post in _icons:
		if post.lamp >= 0 or loco.edge_id != post.edge or loco.raw_s > post.at + post.radius:
			continue
		if post.edge == "e_crater_arc" and st.chapter in [1,8] and not st.a:
			if st.chapter == 1:
				if post.edge == _order_site.get("edge_id"):
					return "慢行 W 得星，停 3 秒交药"
				return "榆亭黄线内按 W 鸣笛" if loco.raw_s < post.at-post.radius else "按 W 鸣笛   正向 1～25 km/h"
			return "榆亭停车   %.1f / 4 秒" % st.hold if st.hold > 0 else "榆亭黄线内停稳 4 秒"
		if post.edge == "e_west_neck" and st.route == "":
			return "西岗停车   %.1f / 3 秒" % st.hold if st.hold > 0 else "西岗停 3 秒，或直行赶渡口"
		if post.edge == "e_east_neck" and st.chapter == 5 and not st.b:
			return "交接中   %.1f / 4 秒" % st.hold if st.hold > 0 else "东岘整备所停稳 4 秒"
		if post.edge == _order_site.get("edge_id"):
			return Orders.hint(st)
	if st.chapter == 8 and not st.b:
		if st.lamp_miss:
			return "接油前倒过复验线，再前进"
		if loco.edge_id == "e_east_neck":
			return "验灯 %d/3    正向 1～25 km/h" % st.lamps
	return ""


func _goal(label: String, y: int, done: bool) -> void:
	var p := Vector2(23,y-5)
	if done:
		draw_circle(p,7,MINT,true,-1,true)
		draw_polyline([p+Vector2(-4,0),p+Vector2(-1,3),p+Vector2(4,-3)],BASE,2,true)
	else:
		draw_circle(p,5,MUTED,false,1.5,true)
	_text(label,37,y,15,MINT if done else PALE,276)


func _draw() -> void:
	var st: Dictionary = sim.combat_stats.get("story",{})
	if st.is_empty():
		return
	var ch := Chapters.chapter(st.chapter)
	if _phase == 1:
		_signs(st)
	draw_set_transform(fold.position)
	var prompt := "" if expanded else _approach(st)
	Kit.plate(self,Rect2(0,0,328,_height(st)))
	Kit.plate(self,Rect2(13,7,32,24),true)
	_text("%02d" % st.chapter,13,25,17,GOLD,32,true,HORIZONTAL_ALIGNMENT_CENTER)
	if prompt.is_empty():
		_text(ch.title,54,25,17,PALE,157,true)
		_text("%d / 2" % [int(st.a)+int(st.b)],211,24,15,MINT if st.a and st.b else MUTED,48,true,HORIZONTAL_ALIGNMENT_RIGHT)
	else:
		_text(prompt,52,24,15,GOLD,211,true)
	Kit.button(self, Rect2(270,7,45,24),false,fold.is_hovered())
	_text("B",276,24,15,PALE,15,true,HORIZONTAL_ALIGNMENT_CENTER)
	var tip := Vector2(302,19)
	var flank := 3 if expanded else -3
	draw_polyline([tip+Vector2(-5,flank),tip-Vector2(0,flank),tip+Vector2(5,flank)],GOLD,1.7,true)
	if expanded:
		var line_a: String = ch.a
		var line_b: String = ch.b
		var cue: String = ch.route
		if st.chapter == 5:
			line_a = {"":"西岗停 3 秒接人，或直行赶渡口","mail":"南桥走芦浦，收齐 3 袋货单","port":"南桥走码头，进线后 48 秒内到达"}[st.route]
			line_b = "机场 93 秒，或东岘整备所停 4 秒"
			if st.hold > 0:
				cue = "保持停车    %.1f / %d 秒" % [st.hold,3 if st.route == "" else 4]
			elif st.route != "":
				cue = "慢车可在东岘整备所停车交接。" if not st.b else "东岘交接已完成。"
		elif st.chapter == 6 and st.route:
			line_b = "北桥已过，带专车签收" if st.route == "north" else "南桥已过，交齐押运车"
		elif st.chapter == 8:
			line_b = "验线灯   %d / 3     正向 1～25 km/h" % st.lamps
			if st.lamp_miss:
				cue = "接油前倒过复验线，再挂一挡前进。"
			elif st.hold > 0:
				cue = "等验线员上车    %.1f / 4 秒" % st.hold
		if _phase >= 2:
			cue = "F 站低于 50 km/h 签收，≤ 20 再得一星" if st.chapter == 1 else "F 站轻靠    低于 50 km/h 签收"
		elif _phase == 1 and st.chapter == 1:
			var hint := _hut_hint(st)
			if hint:
				cue = hint
		elif _phase == 0 and st.aid:
			cue = "上趟支援    " + ("机车剩七成时抢修一次" if st.aid == "repair" else "能源剩 55% 时补给一次")
		Kit.plate(self,Rect2(9,36,310,54),true)
		_goal(line_a,56,st.a)
		_goal(line_b,80,st.b)
		_text(cue,15,112,14,GOLD,298)
		if st.has("order"):
			var order: Dictionary = st.order
			var tone := MINT if order.paid else (Kit.WARNING if order.missed else GOLD)
			Kit.plate(self,Rect2(9,121,310,29),true)
			Kit.lamp(self,Vector2(21,135),4,tone)
			_text("赏金" if order.kind == "hunt" else "委托",33,141,15,tone,36,true)
			_text(Orders.hint(st),73,141,14,PALE,241)
	draw_set_transform(Vector2.ZERO)
	if horn.visible:
		Kit.button(self,horn.get_rect(),horn.button_pressed,horn.is_hovered())
		Kit.lamp(self,horn.position+Vector2(17,18),5,GOLD)
		_text("鸣笛",horn.position.x+34,horn.position.y+25,17,PALE,50,true)
		Kit.plate(self,Rect2(horn.position+Vector2(91,6),Vector2(34,25)),true)
		_text("W",horn.position.x+91,horn.position.y+25,16,GOLD,34,true,HORIZONTAL_ALIGNMENT_CENTER)
	if sim.sim_time < _until and not _say.is_empty() and sim.air_order.is_empty():
		var who: int = sim.crew.members[0] if not sim.crew.members.is_empty() else 0
		var x := floorf(size.x*0.5)-256.0
		var y := 83.0
		Kit.plate(self,Rect2(x,y,512,76))
		Kit.plate(self,Rect2(x+10,y+6,492,64),true)
		Crew._portrait(self,0,who,Rect2(x+12,y+8,60,60))
		_text("车长    "+Names[0][who],x+84,y+29,15,GOLD,400,true)
		_text(_say,x+84,y+55,16,PALE,414)


func _signs(st: Dictionary) -> void:
	var xf := get_viewport().get_canvas_transform()
	var bounds := Rect2(Vector2(0,60),size-Vector2(0,ctrl.cockpit_hud.get_bottom_hud_height()+60))
	for post in _icons:
		var pt: Vector2 = xf * post.pos
		if not bounds.grow(180).has_point(pt):
			continue
		if post.lamp >= 0:
			if not post.lamp and not st.lamp_miss:
				continue
			if not post.lamp:
				draw_dashed_line(pt-Vector2(0,28),pt+Vector2(0,28),GOLD,3,6)
			var pole := pt + Vector2.UP*46
			draw_line(pt,pole,BASE,5)
			draw_line(pt+Vector2.LEFT,pole+Vector2.LEFT,Kit.EDGE,1)
			if post.lamp:
				var lit: bool = st.lamps >= post.lamp
				var light := MINT if lit else GOLD
				draw_circle(pole,16,BASE,true,-1,true)
				draw_circle(pole,13,light,lit,-1 if lit else 2,true)
				draw_arc(pole,15,PI,1.7*PI,14,MUTED,1,true)
				_text(post.name,pole.x-12,pole.y+5,15,BASE if lit else GOLD,24,true,HORIZONTAL_ALIGNMENT_CENTER)
			else:
				Kit.plate(self,Rect2(pole-Vector2(34,14),Vector2(68,28)),true)
				_text(post.name,pole.x-32,pole.y+5,14,GOLD,64,true,HORIZONTAL_ALIGNMENT_CENTER)
			continue
		if post.name == "榆亭":
			_booth(xf,post)
		var done: bool = st.a
		if st.chapter == 5:
			done = not st.route.is_empty() if post.edge=="e_west_neck" else st.b
		var delivery: bool = post.edge == _order_site.get("edge_id")
		var show_order: bool = delivery and (done or st.chapter not in [1,5])
		if delivery:
			done = false
		var tone := MINT if done else GOLD
		var path: PackedVector2Array = xf * post.points
		draw_polyline(path,Color(tone,0.24),32,true)
		for at in [path[0],path[-1]]:
			draw_circle(at,10,BASE)
			draw_circle(at,7,tone,false,3,true)
		var caption: String = post.name
		if show_order:
			caption = Orders.hint(st) if _order_site.seconds == 0.0 else "%s  停 %d 秒" % [post.name,_order_site.seconds]
		elif not done:
			caption += "   鸣笛 W" if st.chapter == 1 else "   停 %d 秒" % (3 if post.name == "西岗" else 4)
			if delivery and st.chapter == 1:
				caption = "榆亭   慢行 W 得星 · 停 3 秒交药"
		else:
			caption += "   已通过" if st.route == "port" and post.name == "西岗" else "   已完成"
		var tag := pt + Vector2.UP * (142 if st.chapter == 3 else 71)
		var width := maxf(178,Kit.font(true).get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x+18)
		draw_line(pt,tag+Vector2.DOWN*14,tone,2)
		Kit.plate(self,Rect2(tag.x-width/2,tag.y-15,width,30),true)
		_text(caption,tag.x-width/2,tag.y+6,16,tone,width,true,HORIZONTAL_ALIGNMENT_CENTER)

# A boarded-up ticket hut by the curve, brought back into use on the last trip.
func _booth(xf: Transform2D, post: Dictionary) -> void:
	var path: PackedVector2Array = post.points
	var along := (path[-1]-path[0]).normalized()
	var side := Vector2(-along.y,along.x)
	var center: Vector2 = xf * (post.pos+side*74.0)
	draw_set_transform(center,along.angle(),xf.get_scale())
	draw_rect(Rect2(-59,-35,118,50),Color("#554c40"))
	for i in 15:
		draw_rect(Rect2(-57+i*8,-33,6,44),Color("#877c66"))
	draw_rect(Rect2(-37,-18,85,45),Color("#171d1c9b"))
	draw_rect(Rect2(-44,-23,75,41),Color("#503528"))
	draw_rect(Rect2(-40,-22,68,7),Color("#cfb782"))
	for x in [-32,-16,8]:
		draw_rect(Rect2(x,-22,11,6),Color("#f1c975"))
	draw_rect(Rect2(-45,-17,78,38),Color("#302f28"))
	for i in 17:
		draw_rect(Rect2(-44+i*4.5,-16,4,17),Color("#977357") if i%3 else Color("#87654c"))
		draw_rect(Rect2(-44+i*4.5,1,4,18),Color("#584d43") if i%4 else Color("#64544a"))
	draw_line(Vector2(-45,1),Vector2(33,1),Color("#c59668"),2)
	draw_line(Vector2(43,-21),Vector2(46,-42),Color("#332b24"),3)
	draw_colored_polygon(PackedVector2Array([Vector2(46,-42),Vector2(63,-36),Vector2(45,-32)]),MINT if sim.combat_stats.story.a else GOLD)
	draw_set_transform(Vector2.ZERO)
