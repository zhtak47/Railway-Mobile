extends Control

# The game keeps its own canvas, camera and GUI focus. Only the primary game finger
# becomes a pointer. Cab fingers never enter the game's mouse event stream.
const Scene := preload("res://view/battle/battle_scene.tscn")
const FontFace := preload("res://mobile/rail.ttf")
const GameSize := Vector2(1280,720)
const Full := Vector2(1536,720)
const Dark := Color("#091419")
const Edge := Color("#47616a")
const Paper := Color("#f1efde")
const Jade := Color("#85e3c4")
const Gold := Color("#ffc768")
const Guide := -1
const More := -2
const Aim := -3
const Zoom := -4
const Save := -5
const Undo := -6
const SaveMap := -7
const Focus := -8

const ACTIONS := {
	"确定":KEY_ENTER,"继续":KEY_P,"返回":KEY_ESCAPE,"行车":KEY_ESCAPE,"选择":KEY_ENTER,
	"上项":KEY_UP,"下项":KEY_DOWN,"上一":KEY_LEFT,"下一":KEY_RIGHT,"上页":KEY_PAGEUP,"下页":KEY_PAGEDOWN,
	"松川":KEY_1,"海津":KEY_2,"进库":KEY_ENTER,"出发":KEY_ENTER,"选关":KEY_Q,"简报":KEY_I,"装配":KEY_E,
	"军备":KEY_E,"换端":KEY_K,"尾机":KEY_K,"编组":KEY_K,"动车":KEY_M,"查看":KEY_V,"全列":KEY_V,
	"载重":KEY_J,"撤销":KEY_Z,"卸下":KEY_DELETE,"前槽":KEY_BRACKETLEFT,"后槽":KEY_BRACKETRIGHT,
	"车头":KEY_END,"车尾":KEY_HOME,"修正":KEY_R,"解绑":KEY_J,"生涯":KEY_G,"继承":KEY_N,
	"加挡":KEY_D,"减挡":KEY_A,"回零":KEY_0,"急停":KEY_SPACE,"倒车":KEY_R,"惰行":KEY_C,"改岔":KEY_Q,
	"作业":KEY_E,"鸣笛":KEY_W,"补给":KEY_H,"抢修":KEY_H,"全图":KEY_TAB,"小图":KEY_M,"暂停":KEY_P,
	"倍速":KEY_F,"回库":KEY_B,"重试":KEY_T,"巡航":KEY_G,"慢行":KEY_X,"修理组":KEY_U,
	"作业单":KEY_J,"任务":KEY_B,"选线":KEY_Y,"特效":KEY_F8,"天色":KEY_F9,"探视":KEY_V,
	"试车":KEY_F6,"试玩":KEY_F5,"携车":KEY_F7,"地形":KEY_F4,"换种":KEY_R,"铺轨":KEY_3,
	"道岔":KEY_4,"擦除":KEY_DELETE,"转向":KEY_R,"帮助":KEY_F1,"全景":KEY_HOME,
	"加卸":KEY_SPACE,"换页":KEY_I,"第一档":KEY_C,"第二档":KEY_L,"保存组":KEY_P,"预览":KEY_M,
	"说明":Guide,"更多":More,"常用":More,"守点":Aim,"右键":Aim,"复位":Zoom,"保存":Save,
	"撤回":Undo,"存图":SaveMap,"放大":Focus,"收起":KEY_ESCAPE,"关闭":KEY_ESCAPE,
	"西段":-10,"全线":-11,"联运":-12,"存搭配":SaveMap
}
var surface := SubViewport.new()
var game
var salt
var desk
var left_pad := false:
	set(value):
		left_pad = value
		_layout()
var origin := Vector2.ZERO
var factor := 1.0
var field := Rect2()
var panel := Rect2()
var context := ""
var buttons := []
var more := false
var guide := false
var right_once := false
var cab_fingers := {}
var points := {}
var pointer := -1
var down_at := Vector2.ZERO
var last := Vector2.ZERO
var left_down := false
var down_button := 0
var pending := false
var started := 0
var pinned := false
var prev_span := 0.0
var prev_center := Vector2.ZERO
var magnify := 1.0
var offset := Vector2.ZERO
var notice := ""
var until := 0
var suspended := false
var last_touch := -1000
var last_system_back := -1000
var last_report := 0

func _ready() -> void:
	get_tree().quit_on_go_back = false
	surface.size = Vector2i(GameSize)
	surface.disable_3d = true
	surface.audio_listener_enable_2d = true
	surface.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(surface)
	game = Scene.instantiate()
	surface.add_child(game)
	surface.notify_mouse_entered()
	game.battle_fx.low_effects = true
	resized.connect(_layout)
	_layout()
	_refresh()
	print("RAIL_MOBILE 0.50 ready ", size, " ", OS.get_name())

func _layout() -> void:
	var safe := Rect2(Vector2.ZERO, size)
	if DisplayServer.get_name() != "headless" and not OS.has_feature("web") and not OS.has_feature("windows"):
		var bounds := Rect2(DisplayServer.get_display_safe_area())
		if bounds.has_area() and bounds.size.x > bounds.size.y:
			safe = safe.intersection(bounds)
	factor = maxf(0.01,minf(safe.size.x/Full.x,safe.size.y/Full.y))
	origin = (safe.get_center()-Full*factor/2).round()
	field = Rect2(Vector2(256 if left_pad else 0,0), GameSize)
	panel = Rect2(Vector2(0 if left_pad else 1280,0),Vector2(256,720))
	queue_redraw()

func _mode() -> String:
	if is_instance_valid(desk) and desk.is_inside_tree():
		if is_instance_valid(desk.drive): return "试驾"
		if desk.generator.active: return "地形预览"
		if desk.popup != "" or desk.edit.visible: return "地图档案"
		return "线路工坊"
	if is_instance_valid(salt) and salt.is_inside_tree() and not salt._returning:
		return {"drive":"海津行车","pause":"海津暂停","result":"海津结算","briefing":"海津简报","confirm":"确认出车","map":"港区地图","orders":"作业单","preview":"线路预览"}.get(salt.mode,"海津简报")
	if game.title_screen.visible:
		if game.title_screen.sheet: return "行车手册"
		if game.title_screen.options.visible: return "游戏设置"
		return "行动选择"
	if game.story_board and game.story_board.visible: return "经典战役"
	if game.career_board and game.career_board.visible: return "生涯档案"
	var hud = game.cockpit_hud
	if game.in_garage:
		var g = hud.garage_panel
		if g.terminal.visible: return "作战线路"
		if game.tutorial.visible: return "车长提示"
		if g.skills_open: return "战术技能"
		if g.crew_open: return "乘务组"
		if g.briefing: return "任务简报"
		if g.mu.active: return "动车整备"
		if g.outfitting: return "军备库"
		if g.show_load or g.bay.menu: return "整备选项"
		return "整备库"
	if hud.outcome_panel.visible: return "任务结算"
	if hud.dispatch.opened: return "调度地图"
	if hud.field_shop_open: return "沿线补给"
	return "行车暂停" if game.paused_manual else "列车驾驶"

func _labels() -> Array:
	match context:
		"行动选择": return ["上项","下项","确定","说明","放大","复位"]
		"作战线路": return ["松川","海津","上项","下项","进库","返回","放大","说明"]
		"车长提示": return ["收起","说明"]
		"整备库":
			if more:
				var extras := ["车头","车尾","卸下","修正","简报","生涯","右键","放大"]
				if game.line.free_mode: extras.append_array(["继承","保存组"])
				return extras+["常用","返回"]
			return ["选关","出发","上一","下一","军备","全列","载重","尾机","撤销","动车" if game.line.salt or game.line.free_mode else "简报","更多","返回"]
		"军备库": return ["上一","下一","上项","下项","上页","下页","前槽","后槽","查看","确定","放大","返回"]
		"动车整备": return ["上一","下一","上页","下页","编组","解绑","查看","装配","撤销","保存组","出发","返回"]
		"战术技能": return ["上一","下一","上项","下项","加卸","存搭配","返回","放大"]
		"整备选项": return ["简报","返回","放大","复位"]
		"试驾暂停": return ["继续","返回","重试","说明"]
		"列车驾驶","海津行车","试驾":
			var port := context=="海津行车"
			if more:
				if context=="试驾": return ["换端","修理组","特效","天色","小图","抢修","倍速","右键","常用","返回"]
				return ["巡航" if port else "惰行","慢行" if port else "选线","换端","修理组","守点","小图","倍速","特效","作业单" if port else "任务","探视","常用","急停"]
			return ["暂停","全图","加挡","减挡","回零","急停","倒车","改岔","惰行" if context=="试驾" else "作业","鸣笛" if context!="试驾" else "倍速","抢修" if port or context=="试驾" else "补给","更多"]
		"行车暂停": return ["继续","回库","保存","说明","改岔","全图","小图","复位"] if game.sim.long_haul else ["继续","回库","说明","复位"]
		"海津暂停","海津结算","任务结算": return ["上一","下一","重试","回库","确定","放大"] if context!="任务结算" else ["确定","重试","返回","放大"]
		"调度地图","沿线补给": return ["作业","返回","放大","复位"]
		"海津简报","确认出车": return ["上一","下一","上项","下项","第一档","第二档","预览","放大","确定","返回"]
		"线路工坊":
			if more: return ["铺轨","道岔","改岔","转向","擦除","右键","全景","携车","常用","返回"]
			return ["帮助","地形","试车","试玩","撤回","存图","放大","复位","更多","返回"]
		"地形预览": return ["换种","全景","确定","返回"]
		"任务简报":
			var g = game.cockpit_hud.garage_panel
			if game.grand_map and not g.brief_intel:
				return ["西段","全线","联运","换页","上一","下一","放大","返回"]
			return ["上一","下一","换页","放大","确定","返回"]
	return ["上一","下一","上项","下项","上页","下页","放大","复位","确定","返回"]

func _refresh() -> void:
	var next := _mode()
	if context != next:
		context = next
		more = false
		right_once = false
		cab_fingers.clear()
		_reset_zoom()
		buttons = _labels()
		queue_redraw()
		print("RAIL_SCREEN ", context)
	elif context=="任务简报":
		var choices := _labels()
		if choices!=buttons:
			buttons = choices
			queue_redraw()
	if notice!="" and Time.get_ticks_msec()>until:
		notice = ""
		queue_redraw()

func _process(_dt: float) -> void:
	_refresh()
	if context=="列车驾驶" and Time.get_ticks_msec()-last_report>5000:
		last_report = Time.get_ticks_msec()
		print("RAIL_DRIVE ", Engine.get_frames_per_second()," fps ",snappedf(game.sim.player.speed_kmh,0.1)," km/h target ",game.sim.player.target_speed_kmh," sim ",snappedf(game.sim.sim_time,0.1)," draws ",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)," objects ",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME))
	if pending and Time.get_ticks_msec()-started>90:
		_press()

func _tell(s: String) -> void:
	notice = s
	until = Time.get_ticks_msec()+2100
	queue_redraw()

func _key(code: int, ctrl := false) -> void:
	if context in ["列车驾驶","行车暂停","海津行车","整备库","试驾"]:
		surface.gui_release_focus()
	for down in [true,false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = down
		e.ctrl_pressed = ctrl
		surface.push_input(e,true)
	_refresh()

func _system_back() -> void:
	var now := Time.get_ticks_msec()
	if now-last_system_back < 300: return
	last_system_back = now
	_back()

func _back() -> void:
	if guide:
		guide = false
		queue_redraw()
	elif more or right_once:
		more = false
		right_once = false
		buttons = _labels()
		queue_redraw()
	elif magnify>1.01:
		_reset_zoom()
	elif context=="行动选择":
		_tell("已在主菜单")
	else:
		_key(KEY_ESCAPE)

func show_guide() -> void:
	guide = true
	queue_redraw()

func _action(label: String) -> void:
	var code: int = ACTIONS[label]
	match code:
		Guide: show_guide()
		More:
			more = not more
			right_once = false
			buttons = _labels()
		Aim:
			right_once = not right_once
			_tell("请点目标" if right_once else "已取消")
		Zoom: _reset_zoom()
		Focus:
			if magnify>1.01: _reset_zoom()
			else: _zoom(GameSize*0.5,GameSize*0.5,1.65)
		Save: _tell("已保存联运" if game.save_haul() else "未能保存")
		SaveMap: _key(KEY_S,true)
		Undo: _key(KEY_Z,true)
		-10,-11,-12:
			game.cockpit_hud.garage_panel._choose_corridor(code!=-10,code==-12)
			_tell("已选"+label)
		KEY_ESCAPE: _back()
		_: _key(code)
	queue_redraw()


func _reset_zoom() -> void:
	magnify = 1.0
	offset = Vector2.ZERO
	queue_redraw()

func _zoom(before: Vector2, now: Vector2, ratio: float) -> void:
	var anchor := offset+before/magnify
	magnify = clampf(magnify*ratio,1.0,3.0)
	offset = (anchor-now/magnify).clamp(Vector2.ZERO,GameSize-GameSize/magnify)
	queue_redraw()

func _map(p: Vector2) -> Vector2:
	return (p-field.position)/magnify+offset

func _motion(at: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.global_position = at
	e.position = at
	e.relative = at-last
	e.screen_relative = e.relative
	if down_button: e.button_mask = 1 << (down_button-1)
	last = at
	surface.push_input(e,true)

func _mouse(at: Vector2, b: int, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.position = at
	e.global_position = at
	e.button_index = b
	e.pressed = pressed
	if pressed: e.button_mask = 1 << (b-1)
	surface.push_input(e,true)

func _press() -> void:
	pending = false
	_motion(down_at)
	down_button = MOUSE_BUTTON_RIGHT if right_once else MOUSE_BUTTON_LEFT
	right_once = false
	left_down = down_button==MOUSE_BUTTON_LEFT
	_mouse(down_at,down_button,true)
	queue_redraw()

func _release(at: Vector2) -> void:
	pending = false
	if down_button:
		var b := down_button
		left_down = false
		down_button = 0
		_mouse(at,b,false)

func _clear() -> void:
	_release(Vector2(-400,-400))
	points.clear()
	cab_fingers.clear()
	pointer = -1
	pinned = false
	right_once = false
	if is_instance_valid(game): game._release_fire()
	if is_instance_valid(salt): salt._release_fire()
	queue_redraw()

func _slot(i: int) -> Rect2:
	var row := i/2
	return Rect2(panel.position+Vector2(11+119*(i%2),76+row*96),Vector2(114,90))

func _hit(p: Vector2) -> String:
	for i in buttons.size():
		if _slot(i).grow(2).has_point(p): return buttons[i]
	if Rect2(panel.position+Vector2(10,654),Vector2(236,64)).has_point(p):
		return "复位" if magnify>1.01 else "说明"
	return ""

func _touch(id: int, p: Vector2, pressed: bool, canceled := false) -> void:
	if guide:
		if pressed:
			guide = false
			queue_redraw()
		return
	if pressed:
		if panel.has_point(p):
			var hit := _hit(p)
			if hit.is_empty(): return
			cab_fingers[id] = hit
			if hit=="急停": _action(hit)
			queue_redraw()
			return
		if not field.has_point(p) or points.size()>=2: return
		points[id] = p
		if points.size()==1 and not pinned:
			pointer = id
			down_at = _map(p)
			started = Time.get_ticks_msec()
			pending = true
		else:
			_release(Vector2(-400,-400))
			pinned = true
			prev_span = maxf(1, p.distance_to(points.values()[0]))
			prev_center = (p+points.values()[0])*0.5-field.position
	elif cab_fingers.has(id):
		var hit: String = cab_fingers[id]
		cab_fingers.erase(id)
		if not canceled and hit!="急停" and _hit(p)==hit: _action(hit)
		queue_redraw()
	elif points.has(id):
		points.erase(id)
		if id==pointer and not pinned:
			if pending and not canceled: _press()
			_release(_map(p) if not canceled else Vector2(-400,-400))
			pointer = -1
		if points.is_empty():
			pinned = false
			pointer = -1
		_refresh()

func _drag(id: int, p: Vector2) -> void:
	if not points.has(id): return
	points[id] = p
	if pinned and points.size()==2:
		var a: Vector2 = points.values()[0]
		var b: Vector2 = points.values()[1]
		var center := (a+b)*0.5-field.position
		var span := maxf(1,a.distance_to(b))
		if context in ["列车驾驶","海津行车","试驾"]:
			if absf(log(span/prev_span))<0.06: return
			var wheel := MOUSE_BUTTON_WHEEL_UP if span>prev_span else MOUSE_BUTTON_WHEEL_DOWN
			_mouse(_map(p),wheel,true)
			_mouse(_map(p),wheel,false)
		else:
			_zoom(prev_center,center,span/prev_span)
		prev_span = span
		prev_center = center
	elif not pinned and id==pointer:
		if pending:
			if _map(p).distance_to(down_at)<9: return
			_press()
		_motion(_map(p))

func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		last_touch = Time.get_ticks_msec()
		_touch(e.index,(e.position-origin)/factor,e.pressed,e.canceled)
	elif e is InputEventScreenDrag:
		last_touch = Time.get_ticks_msec()
		_drag(e.index,(e.position-origin)/factor)
	elif e is InputEventMouse and Time.get_ticks_msec()-last_touch>500:
		var p: Vector2 = (e.position-origin)/factor
		if e is InputEventMouseButton:
			if e.button_index==MOUSE_BUTTON_LEFT:
				_touch(100,p,e.pressed)
			elif field.has_point(p):
				_mouse(_map(p),e.button_index,e.pressed)
		elif points.has(100):
			_drag(100,p)
		elif field.has_point(p) and cab_fingers.is_empty() and not guide:
			_motion(_map(p))
	elif e is InputEventKey:
		if e.keycode in [KEY_ESCAPE,KEY_BACK]:
			if e.pressed and not e.echo: _system_back()
		elif not guide:
			surface.push_input(e,true)
	else: return
	get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if not is_node_ready() or not is_instance_valid(game): return
	if what==NOTIFICATION_WM_GO_BACK_REQUEST:
		_system_back()
	elif what==NOTIFICATION_APPLICATION_FOCUS_OUT or what==NOTIFICATION_APPLICATION_PAUSED:
		_clear()
		if suspended: return
		suspended = true
		if is_instance_valid(desk):
			if desk.dirty: desk._backup()
			if is_instance_valid(desk.drive) and not desk.drive._paused: _key(KEY_P)
		elif is_instance_valid(salt):
			if salt.mode=="drive": salt.set_mode("pause")
		elif not game.in_garage and game.sim.phase=="playing":
			game.paused_manual = true
			game.fast = 1
			if game.sim.long_haul and not game.save_haul(): _tell("存档失败")
	elif what==NOTIFICATION_APPLICATION_FOCUS_IN or what==NOTIFICATION_APPLICATION_RESUMED:
		suspended = false
		_layout()

func _label(t: String, x: float, y: float, w: float, px: int, color: Color, align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	draw_string(FontFace,Vector2(x,y),t,align,w,px,color)

func _plate(rect: Rect2, fill: Color, border: Color, radius := 9) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.set_corner_radius_all(radius)
	style.set_border_width_all(2)
	style.border_color = border
	draw_style_box(style,rect)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("#050c10"))
	if context=="": return
	draw_set_transform(origin,0.0,Vector2.ONE*factor)
	draw_texture_rect_region(surface.get_texture(),field,Rect2(offset,GameSize/magnify))
	var x := panel.position.x
	draw_rect(panel,Dark)
	draw_rect(Rect2(x+7,8,242,55),Color("#142830"))
	draw_rect(Rect2(x+7,8,5,55),Jade)
	_label(context,x+16,47,226,29,Paper)
	for i in buttons.size():
		var label: String = buttons[i]
		var box := _slot(i)
		var primary := label in ["进库","出发","继续","确定","收起","作业","加挡","装配","保存","联运"]
		var active := label in cab_fingers.values() or (right_once and label in ["守点","右键"])
		var emergency := label=="急停"
		var ink := Gold if label in ["改岔","回零","倒车","更多","常用","选关","抢修","鸣笛"] else Paper
		var fill := Color("#a33729") if emergency else (Color("#18544c") if primary else Color("#1d3039"))
		_plate(box,Gold if active else fill,Gold if active else (Color("#f89472") if emergency else (Color("#5aab94") if primary else Edge)))
		if not active:
			draw_line(box.position+Vector2(12,5),box.position+Vector2(102,5),Color("#ffffff20"),2)
			draw_line(box.position+Vector2(8,84),box.position+Vector2(106,84),Color("#0000004a"),4)
		_label(label,box.position.x,box.position.y+55,box.size.x,29 if label.length()>2 else 33,Dark if active else ink)
	if buttons.size()<=6:
		var lines: Array = {
			"行动选择":["点左侧选任务","或用上项、下项","再按确定"],
			"车长提示":["收起提示后","可整备或出发"],
			"调度地图":["两指缩放和移动","点道岔选线"]
		}.get(context,["两指缩放和移动","点复位看全屏"])
		for i in lines.size(): _label(lines[i],x+6,457+i*42,244,23,Color("#a4bec2"))
	draw_line(Vector2(x+12,656),Vector2(x+244,656),Edge,2)
	_label(notice if notice!="" else ("恢复全景" if magnify>1.01 else ("点选目标" if right_once else "触屏说明")),x+2,696,252,25,Gold if notice!="" or right_once else Jade)
	if guide:
		draw_rect(Rect2(Vector2.ZERO,Full),Color("#010609c5"))
		_plate(Rect2(154,69,1228,582),Color("#10212b"),Edge,17)
		_label("铁路战争重构版    /    随车手册",222,157,1100,43,Gold,HORIZONTAL_ALIGNMENT_LEFT)
		var tips := [
			"出库    点松川谷地 → 进库 → 收起提示 → 出发。设置里可以切换驾驶台位置。",
			"驾驶    D 加挡，A 减挡，0 回零制动，空格急停。停车后点 R 倒车。",
			"交客    客车对准 D 站两条刻线，停稳点「作业」即 E。Q 改岔，W 鸣笛。",
			"战斗    按住战场瞄准并射击，另一指可以换挡。两指捏合调视野。",
			"细看    菜单和车库用两指缩放、移动。点底部「恢复全景」还原。",
			"续玩    松川在简报中选「联运」才可途中保存。海津使用检查点。"]
		for i in tips.size(): _label(tips[i],223,230+i*57,1100,26,Paper,HORIZONTAL_ALIGNMENT_LEFT)
		_label("轻触任意位置返回",206,606,1124,28,Jade)


