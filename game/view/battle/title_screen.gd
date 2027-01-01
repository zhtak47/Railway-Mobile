extends Control

const Kit := preload("res://view/battle/field_kit.gd")
const Depot := preload("res://assets/field/entry_depot.png")
const Captions := {"resume":"继续联运", "garage":"01   松川谷地", "salt":"02   海津军港", "story":"经典战役", "skills":"战术技能", "crew":"乘务组", "manual":"行车手册", "career":"成就与声望", "editor":"地图与剧本编辑器", "settings":"游戏设置", "quit":"触屏说明", "back":"返回主菜单"}
const Chalk := Kit.PAPER
const Slate := Kit.INK
const Mist := Color("#bdc9cb")
const Amber := Kit.AMBER
const Rule := Color("#b9c6c948")
const RowX := 57
const RowWidth := 384
const RowNote := 163


const SaltReward := "正式签收任一海津线路，开放全装备、自由选关与资金继承。"

var ctrl
var buttons := {}
var primary_key := "garage"
var sheet := false
var summary := ""
var broken := false
var origin := Vector2.ZERO
var station := 0
var station_buttons: Array[Button] = []
var quick_resume: Button
var options := preload("res://view/battle/player_options.gd").new()
const HANDOVERS := [
	["D","西南折返线","停稳交客","看客车中心。按提示回零挡或点急停，停在两条刻线之间按 E。越站可按 R 倒回。"],
	["P","浦山储油站","二道接油","二道接油后按 R 倒出。接挂和签收均不超 22 km/h，油罐耐久至少 75%，加发 $360。"],
	["F","三峰基地","低速签收","倒车退清道岔后按 Q 改道，低于 50 km/h 靠上止挡。"],
	["B","渔浦","交客12","G 向前巡航，越站停稳后按 R 倒回。客 12 对位停稳，按 E 交客。"],
	["D","洗车所","交工03","工 03 停稳按 E。先交这辆可抢修全列，C 站交车前桥限 37。"],
	["C","三号门吊","交平37","平 37 对准吊钩，停稳按 E。交车后桥限 73，两站交清自动换端。"],
	["E","清泉站","接护06","交清 C、D 后已换端。前端对位停稳，按 E 接护 06，随后前往龙浦库。"],
	["F","龙浦库","倒接双罐","牵出清岔停车，Q 选道，R 倒接。G 再牵出，停稳后 R 接另一罐。"],
	["H","虎岭","低速签收","G 牵出，带齐护车与双罐，低于 50 km/h 签收。H 键抢修，首次付费需再按 H 确认。"]
]


func setup(game) -> void:
	ctrl = game
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for key: String in Captions:
		var b := Button.new()
		b.name = key
		b.accessibility_name = Captions[key]
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for style in ["normal","hover","pressed","hover_pressed","focus"]:
			b.add_theme_stylebox_override(style,StyleBoxEmpty.new())
		for event in [b.mouse_entered, b.mouse_exited, b.focus_entered, b.focus_exited, b.button_down, b.button_up]:
			event.connect(queue_redraw)
		b.pressed.connect(_activate.bind(key))
		add_child(b)
		buttons[key] = b
	for i in HANDOVERS.size():
		var button := _hotspot(_pick_stop.bind(i))
		button.accessibility_name = " · ".join(HANDOVERS[i])
		station_buttons.append(button)
	quick_resume = _hotspot(_continue_salt)
	quick_resume.accessibility_name = "继续海津上次车次"
	add_child(options)
	options.setup(game.sound)
	options.dismissed.connect(_close_options)
	resized.connect(_layout)


func _hotspot(action: Callable) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(action)
	b.mouse_entered.connect(queue_redraw)
	b.mouse_exited.connect(queue_redraw)
	b.hide()
	add_child(b)
	return b


func _continue_salt() -> void:
	if ctrl.line.resume_label().is_empty():
		return
	hide()
	if ctrl.line.unlocked():
		ctrl.line.select_leg(true)
	ctrl.line.resume()


func _pick_stop(i: int) -> void:
	station = i
	queue_redraw()


func open(prefer: String) -> void:
	var data: Dictionary = ctrl.HaulSave.read(ctrl.haul_path())
	summary = ""
	if not data.is_empty() and ctrl.sim.bundle.locos.has(data.loco):
		var elapsed := maxi(0,int(data.snap.sim_time))
		summary = "%s   %02d:%02d   ·   沿用原编组，点继续" % [ctrl.sim.bundle.locos[data.loco].name,elapsed / 60,elapsed % 60]
	broken = summary.is_empty() and FileAccess.file_exists(ctrl.haul_path())
	primary_key = "resume" if not summary.is_empty() else ("salt" if ctrl.line.unlocked() or not ctrl.line.resume_label().is_empty() else "garage")
	for key in ["story","garage","salt"]:
		buttons[key].accessibility_name = Captions[key] + "，" + _route_note(key)
	sheet = false
	options.hide()
	show()
	_layout()
	if prefer == "":
		prefer = primary_key
	buttons[prefer].grab_focus()


func _layout() -> void:
	origin = ((size - Vector2(1280,720))*0.5).round()
	options.position = origin + Vector2(RowX,163)
	quick_resume.visible = not sheet and not options.visible and not ctrl.line.resume_label().is_empty()
	quick_resume.size = Vector2(RowWidth-16,38)
	for i in station_buttons.size():
		var b := station_buttons[i]
		b.visible = sheet
		b.position = origin+Vector2(143 if i<3 else 647, 208 + (i if i<3 else i-3)*39)
		b.size = Vector2(477,37)
	var y := 171 if summary.is_empty() else 157
	for key: String in buttons:
		var b: Button = buttons[key]
		b.visible = not options.visible and ((key == "back") if sheet else (key != "back" and (key != "resume" or not summary.is_empty())))
		if not b.visible:
			continue
		if key == "back":
			b.position = origin + Vector2(932,575)
			b.size = Vector2(193,47)
		else:
			var h := 56 if key == "resume" else (44 if summary.is_empty() else 39) - (4 if quick_resume.visible else 0)
			if key in ["skills", "settings"]:
				y += 13
			b.position = origin + Vector2(RowX+(198 if key=="quit" else 0),y)
			b.size = Vector2(186 if key in ["settings","quit"] else RowWidth,h)
			if key != "settings":
				y += h + 4
			if key == "salt" and quick_resume.visible:
				quick_resume.position = origin+Vector2(RowX+16,y)
				y += 42
	queue_redraw()


func _close_options() -> void:
	_layout()
	buttons.settings.grab_focus()


func _activate(key: String) -> void:
	if key == "settings":
		options.open()
		_layout()
	elif key == "manual" or key == "back":
		sheet = key == "manual"
		_layout()
		buttons["back" if sheet else "manual"].grab_focus()
	elif key == "quit":
		get_tree().current_scene.show_guide()
	else:
		hide()
		ctrl.enter_from_title(key)


func handle(event: InputEvent) -> void:
	if options.visible:
		options.handle(event)
		return
	if not event.is_pressed() or event.is_echo():
		return
	if event.is_action_pressed("ui_cancel"):
		if sheet:
			_activate("back")
		return
	if sheet:
		if event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down"):
			_pick_stop(posmod(station+(-1 if event.is_action_pressed("ui_up") else 1),HANDOVERS.size()))
			return
		if event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right"):
			_pick_stop(station+3 if station<3 else mini(2,station-3))
			return
	elif event is InputEventKey and quick_resume.visible:
		if event.keycode == (KEY_C if ctrl.line.resume_label().begins_with("C") else KEY_L):
			_continue_salt()
			return
	var current := get_viewport().gui_get_focus_owner()
	if current in [buttons.settings,buttons.quit] and (event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right")):
		buttons["settings" if current==buttons.quit else "quit"].grab_focus()
		return
	var choices: Array = buttons.values().filter(func(b): return b.visible)
	if event.is_action_pressed("ui_accept") and current in choices:
		_activate(current.name)
		return
	var delta := 0
	if event.is_action_pressed("ui_up") or event.is_action_pressed("ui_focus_prev"):
		delta = -1
	elif event.is_action_pressed("ui_down") or event.is_action_pressed("ui_focus_next"):
		delta = 1
	if delta != 0:
		choices[posmod(choices.find(current)+delta,choices.size())].grab_focus()


func _text(s: String,x: float,y: float,px: int,col: Color,strong := false,w := -1.0,align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(Kit.font(strong),Vector2(x,y),s,align,w,px,col)


func _route_note(key: String) -> String:
	match key:
		"story":
			return "八章剧情 · " + ("已通关" if ctrl.career.story_best(8) else "第%d章" % ctrl.career.story_next())
		"garage":
			return "战役 · 第%d章" % ctrl.planned_chapter if ctrl.chapter_active() else ("已签收 · 回库" if ctrl.sim.unlocked_level>=2 else "进入整备库")
		"salt":
			if not ctrl.line.resume_label().is_empty(): return "回库整备" if ctrl.line.unlocked() else "查看旧车次"
			if not ctrl.line.history.is_empty(): return "签收 %d / 4 线" % ctrl.line.history.size()
			return "海津整备库" if ctrl.line.unlocked() else "通关 01 解锁"
	return ""


func _draw() -> void:
	var art := Depot.get_size()*maxf(size.x/Depot.get_width(),size.y/Depot.get_height())
	draw_texture_rect(Depot,Rect2((size-art)*.5,art),false)
	Kit.gradient(self,Rect2(0,size.y-160,size.x,160),Color("#080d1300"),Color("#070e17ae"))
	draw_set_transform(origin)
	if sheet:
		_manual()
	else:
		_title_plate()
		if not options.visible:
			_status()
	for key: String in buttons:
		var b: Button = buttons[key]
		if b.visible:
			_row(key,b,Rect2(b.position-origin,b.size))
	draw_set_transform(Vector2.ZERO)


func _title_plate() -> void:
	# Keep the headlight clear. Shade only the side that holds the controls.
	var left := -origin.x
	var top := -origin.y
	var bottom := top+size.y
	var end := 695.0
	draw_polygon(PackedVector2Array([Vector2(left,top),Vector2(385,top),Vector2(385,bottom),Vector2(left,bottom)]),
		PackedColorArray([Color("#080f16fc"),Color("#08121cdd"),Color("#071017ee"),Color("#071018fc")]))
	draw_polygon(PackedVector2Array([Vector2(385,top),Vector2(end,top),Vector2(end,bottom),Vector2(385,bottom)]),
		PackedColorArray([Color("#08121cdd"),Color("#09131b00"),Color("#07101a00"),Color("#071017ee")]))
	_symbol("rail",Vector2(RowX+13,42),Amber)
	_text("亚 洲 同 盟   /   松 川",RowX+38,48,15,Mist,true)
	_text(str(ProjectSettings.get_setting("application/config/version"))+"  测试版  ·  1230",RowX+210,48,15,Mist,false,172,HORIZONTAL_ALIGNMENT_RIGHT)
	# Enamel lettering with the orange and ivory waist stripe of the engine.
	var brand := str(ProjectSettings.get_setting("application/config/name"))
	_text(brand.left(4),RowX,126,64,Color("#03070c"),true)
	_text(brand.left(4),RowX-2,122,64,Chalk,true)
	_text(brand.substr(4),RowX+266,116,28,Amber,true,115,HORIZONTAL_ALIGNMENT_RIGHT)
	var y := 142.0
	draw_rect(Rect2(RowX,y,269,4),Amber)
	for i in 3:
		var p := Vector2(RowX+272+i*10,y)
		draw_colored_polygon(PackedVector2Array([p,p+Vector2(7,0),p+Vector2(4,4),p+Vector2(-3,4)]),Amber)
	draw_rect(Rect2(RowX+302,y,81,4),Chalk)
	if options.visible:
		_text("拖动滑块调节音量，轻触驾驶台切换左右位置",RowX+3,680,16,Mist)
		return
	draw_line(Vector2(RowX,656),Vector2(RowX+RowWidth,656),Rule)
	_text("轻触选择",RowX+3,684,15,Mist)
	_text("两指缩放",RowX+190,684,15,Mist,false,RowWidth-194,HORIZONTAL_ALIGNMENT_RIGHT)


func _status() -> void:
	if quick_resume.visible:
		var resume: String = ctrl.line.resume_label()
		var row: Dictionary = ctrl.line.saves[0 if resume.begins_with("C") else 1].snap
		var elapsed := int(row.sim_time)
		var box := Rect2(quick_resume.position-origin,quick_resume.size)
		var label: String = ["港堤快线","矿山巡线","鹰堡突围","南湖长途"][row.combat_stats.dispatch.route]
		var hot := quick_resume.is_hovered()
		Kit.tab_plate(self,box,Color("#334955") if hot else Color("#192e38ed"),Amber if hot else Rule,7)
		var y := box.get_center().y+6
		_text(resume,box.position.x+14,y,16,Kit.LIME,true)
		_text("%s    %02d:%02d" % [label,elapsed/60,elapsed%60],box.position.x+112,y,16,Chalk,true,box.size.x-126,HORIZONTAL_ALIGNMENT_RIGHT)
	var message := ""
	if broken:
		message = "联运存档无法读取，原文件已保留。"
	elif buttons.salt.has_focus() or buttons.salt.is_hovered() or quick_resume.is_hovered():
		message = SaltReward
		if not ctrl.line.unlocked() and not quick_resume.visible:
			message = "可预览海津线路    ·    三峰签收后可出发"
		elif ctrl.line.free_mode:
			message = "自由选关    ·    全装备开放    ·    可继承 $%d" % ctrl.line.reserve
	if not message.is_empty():
		var width := ceilf(Kit.font(true).get_string_size(message,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x)+46
		var x := 1224-width
		Kit.tab_plate(self,Rect2(x,639,width,49),Color("#081016ed"),Rule)
		Kit.lamp(self,Vector2(x+16,663),4,Kit.WARNING if broken else Kit.LIME)
		_text(message,x+30,670,17,Chalk,true)


func _row(key: String, b: Button, r: Rect2) -> void:
	var selected := b.has_focus() or key=="back"
	var ink := Chalk if selected or b.is_hovered() else Color("#e3e6e3")
	var tone := Amber if selected else Mist
	var p := Vector2(r.position.x,r.get_center().y).round()
	if key=="resume":
		p.y -= 11
	if selected:
		var fill := Color("#784822f0") if b.button_pressed else (Color("#59402cf0") if b.is_hovered() else Color("#382e25e8"))
		Kit.tab_plate(self,r,fill,Color("#e39a4ebf"))
		draw_rect(Rect2(r.position,Vector2(4,r.size.y)),Amber)
	elif b.is_hovered():
		Kit.tab_plate(self,r,Color("#3a5267bb"),Color.TRANSPARENT)
	if key=="back":
		_text(Captions[key],r.position.x,p.y+7,18,ink,true,r.size.x,HORIZONTAL_ALIGNMENT_CENTER)
		return
	if key in ["settings","quit","skills"]:
		draw_line(r.position-Vector2(0,9),Vector2(r.end.x,r.position.y-9),Rule)
	var label: String = Captions[key]
	var note := ""
	if key in ["garage","salt"]:
		Kit.line_number(self,p+Vector2(30,0),label.left(2),selected)
		label = label.substr(5)
	else:
		_symbol(key,p+Vector2(29,0),tone)
	if key in ["garage","salt","story"]:
		note = _route_note(key)
	elif key=="skills":
		note = "Lv. %02d" % ctrl.skill_level()
	elif key=="career":
		note = "%d / 24" % ctrl.career.earned.size()
	_text(label,p.x+60,p.y+7,20 if key in ["garage","salt","story","resume"] else 18,ink,true)
	if not note.is_empty():
		_text(note,r.end.x-RowNote-33,p.y+6,15,tone,selected,RowNote,HORIZONTAL_ALIGNMENT_RIGHT)
	if key=="resume":
		_text(summary,p.x+17,p.y+31,14,Mist,false,RowWidth-29)
	if selected or b.is_hovered():
		var tip := Vector2(r.end.x-14,p.y)
		draw_polyline([tip-Vector2(5,6),tip,tip+Vector2(-5,6)],tone,1.8,true)


func _symbol(key: String, c: Vector2, ink: Color) -> void:
	var paths := []
	match key:
		"rail":
			paths = [[-11,9,-6,-9,6,-9,11,9],[-8,-4,8,-4],[-10,1,10,1],[-12,6,12,6]]
		"resume":
			paths = [[-5,-9,8,0,-5,9,-5,-9]]
		"story":
			paths = [[-7,9,-7,-9,8,-9,4,-4,8,1,-7,1]]
		"skills":
			paths = [[-9,0,0,-6,9,0],[-9,6,0,0,9,6]]
		"crew":
			draw_circle(c+Vector2(-3,-4),3.8,ink,false,1.7,true)
			draw_arc(c+Vector2(3,-4),3.6,-1.5,1.5,14,ink,1.7,true)
			draw_arc(c+Vector2(-3,8),6.8,PI,TAU,16,ink,1.7,true)
			draw_arc(c+Vector2(4,8),6.6,-1.38,0,10,ink,1.7,true)
		"manual":
			paths = [[-10,-7,-5,-7,0,-5,5,-7,10,-7,10,6,5,6,0,8,-5,6,-10,6,-10,-7],[0,-5,0,8]]
		"career":
			draw_circle(c+Vector2(0,-3),5.8,ink,false,1.7,true)
			paths = [[-4,2,-7,10,0,7,7,10,4,2]]
		"editor":
			paths = [[-10,-7,-4,-10,4,-7,10,-10,10,7,4,10,-4,7,-10,10,-10,-7],[-4,-9,-4,7],[4,-7,4,9]]
		"settings":
			for i in 3:
				var p := c+Vector2(0,(i-1)*7)
				var shift := Vector2(4 if i==1 else -4,0)
				draw_line(p-Vector2(10,0),p+Vector2(10,0),ink,1.6,true)
				draw_circle(p+shift,2.7,ink,true,-1,true)
		"quit":
			draw_arc(c,8.3,-1.04,PI+1.04,30,ink,1.8,true)
			paths = [[0,-10,0,0]]
	for path: Array in paths:
		var points := PackedVector2Array()
		for i in range(0,path.size(),2):
			points.append(c+Vector2(path[i],path[i+1]))
		draw_polyline(points,ink,1.75,true)


func _manual() -> void:
	draw_rect(Rect2(-origin,size),Color("#030d0ac7"))
	Kit.tab_plate(self,Rect2(107,65,1066,593),Color("#101c25fd"),Kit.EDGE,16)
	draw_line(Vector2(144,154),Vector2(1120,154),Rule)
	_text("行车手册",155,136,34,Chalk,true)
	_text("车库    Q 选关    E 军备    V 全列    I 简报    Tab 整备选项",342,131,18,Amber,true)
	_text("01   松川谷地",154,192,21,Chalk,true)
	_text("02   海津军港",656,192,21,Chalk,true)
	_text("停稳按 E 交接",938,192,16,Amber,true,173,HORIZONTAL_ALIGNMENT_RIGHT)
	for col in 2:
		var cx := 165 + col*504
		draw_line(Vector2(cx,226),Vector2(cx,304 if col==0 else 421),Amber,2)
	for i in HANDOVERS.size():
		var b := station_buttons[i]
		var p := b.position-origin
		var row: Array = HANDOVERS[i]
		var chosen := i==station
		var color := Amber if chosen else Chalk
		if chosen or b.is_hovered():
			draw_rect(Rect2(p+Vector2(44,1),b.size-Vector2(44,2)),Color("#433425") if chosen else Color("#263846"))
		draw_circle(p+Vector2(22,18),15,color if chosen else Slate,true,-1,true)
		draw_circle(p+Vector2(22,18),15,color,false,1.6,true)
		_text(row[0],p.x+7,p.y+24,16,Slate if chosen else color,true,30,HORIZONTAL_ALIGNMENT_CENTER)
		_text(row[1],p.x+57,p.y+24,17,Chalk,true)
		_text(row[2],p.x+217,p.y+24,17,color,true)
		if i in [4,5]:
			_text("可换序",p.x+378,p.y+24,15,Mist)
	_text("行车   D/A 加减挡   0 制动   空格 急停   R 换向   P 暂停",154,353,16,Mist)
	_text("调度    Q 扳岔    M 小图    Tab 全图    F 倍速",154,381,16,Mist)
	_text("海津    G 巡航    C 惰行    J 行车单    E 交接",154,409,16,Mist)
	_text("抢修    松川 H 补给    海津 H 报价，首次再按 H 付费",154,437,16,Mist)
	draw_rect(Rect2(144,459,976,83),Color("#08131b"))
	draw_rect(Rect2(144,459,3,83),Amber)
	var point: Array = HANDOVERS[station]
	_text(point[1],161,491,18,Amber,true)
	_text(point[3],161,524,17,Chalk)
	_text("车库按 M 切换动车组。海津可试用，正式签收一条线路后，两关都能用。",153,571,16,Chalk)
	_text("左键开火      XF6 右键守点 6 秒      WR6 护送末辆客货车      WB6 自动干扰",153,600,16,Chalk,true)
	_text("↑ ↓ 选站     ← → 切关          矿站 W 鸣笛     委托区 X 慢行     F8 精简特效",153,629,16,Mist)
