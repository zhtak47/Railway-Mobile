extends Control
## Mission selection reads the same live depot and roster the train will depart with.
signal entered

const Kit := preload("res://view/battle/field_kit.gd")
const Chart := preload("res://view/battle/depot_chart.gd")
const Crew := preload("res://view/battle/crew_board.gd")
const VALLEY := preload("res://assets/field/mission_valley.png")
const PORT := preload("res://assets/salt/harbour.png")
const INK := Color("#0c141c")
const PALE := Kit.PAPER
const LOW := Kit.MUTED
const AMBER := Kit.AMBER
const LINE := Color("#bdcbd938")
const BACK := Rect2(543, 40, 174, 43)
const ENTER := Rect2(816, 608, 407, 57)
const TRIP := [
	["D", "西南折返线", "客车对标停稳  E 交客"],
	["P", "浦山储油站", "二道接挂油罐车"],
	["F", "三峰基地", "低于 50 km/h 进站"]
]
const FIRST := 0
const SECOND := 1
const ROUTE := 2
const CONFIRM := 6
const MENU := 7

var _garage
var _camera := TextureRect.new()
var _hot := -1
var _pressed := -1


func setup(garage: Control) -> void:
	_garage = garage
	hide()
	size = Vector2(1280,720)
	mouse_filter = MOUSE_FILTER_STOP
	mouse_force_pass_scroll_events = false
	mouse_exited.connect(_clear_hover)
	_camera.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_camera.size = Vector2(807,466)
	_camera.mouse_filter = MOUSE_FILTER_IGNORE
	_camera.show_behind_parent = true
	# Only the surveillance image is desaturated, never the text or controls.
	var tint := ShaderMaterial.new()
	tint.shader = Shader.new()
	tint.shader.code = """
shader_type canvas_item;
void fragment(){
	float grey = dot(COLOR.rgb, vec3(0.213, 0.715, 0.072));
	COLOR.rgb = (mix(vec3(grey), COLOR.rgb, 0.85) - 0.5)*1.06 + 0.5;
}
"""
	_camera.material = tint
	add_child(_camera)


func open() -> void:
	_garage.ctrl._close_tutorial()
	_clear_hover()
	_update_camera()
	move_to_front()
	show()


func _update_camera() -> void:
	var salt: bool = _garage.ctrl.line.salt
	var cut := AtlasTexture.new()
	cut.atlas = PORT if salt else VALLEY
	var source := cut.atlas.get_size()
	var ratio := source / _camera.size
	var crop := _camera.size * minf(ratio.x,ratio.y)
	cut.region = Rect2((source-crop)*Vector2(0.91 if salt else 0.5,0.5),crop)
	_camera.texture = cut
	queue_redraw()


func _level_box(i: int) -> Rect2:
	return Rect2(815,120+i*67,407,59)


func _route_box(i: int) -> Rect2:
	return Rect2(815,302+i*44,407,44)


func _hit(at: Vector2) -> int:
	if ENTER.has_point(at):
		return CONFIRM
	if BACK.has_point(at):
		return MENU
	for i in 2:
		if _level_box(i).has_point(at):
			return i
	if _garage.ctrl.line.salt:
		for i in 4:
			if _route_box(i).has_point(at):
				return ROUTE+i
	return -1


func _clear_hover() -> void:
	_hot = -1
	_pressed = -1
	mouse_default_cursor_shape = CURSOR_ARROW
	queue_redraw()


func _get_tooltip(at: Vector2) -> String:
	var choice := _hit(at)
	if choice >= ROUTE and choice < CONFIRM:
		var i := choice - ROUTE
		return Chart.route_help(i,_garage.sim.bundle.level.routes[i].label,_garage.ctrl.line.history.get(str(i),{}))
	if choice == SECOND and not _garage.ctrl.line.unlocked():
		return "先在三峰基地签收。现在可以预览第二关简报。"
	if choice == CONFIRM:
		return "进入车库，检查编组、购置军备或出发。"
	return ""


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var choice := _hit(event.position)
		if choice != _hot:
			_hot = choice
			mouse_default_cursor_shape = CURSOR_POINTING_HAND if choice >= 0 else CURSOR_ARROW
			queue_redraw()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		var choice := _hit(event.position)
		if event.pressed:
			_pressed = choice
		else:
			var select := _pressed == choice and choice >= 0
			_pressed = -1
			if select:
				_activate(choice)


func handle_input(event: InputEvent) -> void:
	if not (event is InputEventKey or event is InputEventJoypadButton or event is InputEventAction):
		return
	get_viewport().set_input_as_handled()
	if not event.is_pressed() or event.is_echo():
		return
	var key: int = event.keycode if event is InputEventKey else KEY_NONE
	var salt: bool = _garage.ctrl.line.salt
	if event.is_action_pressed("ui_cancel") or key == KEY_ESCAPE:
		_activate(MENU)
	elif event.is_action_pressed("ui_accept") or key in [KEY_ENTER, KEY_KP_ENTER]:
		_activate(CONFIRM)
	elif event.is_action_pressed("ui_left") or key in [KEY_1, KEY_KP_1]:
		_activate(FIRST)
	elif event.is_action_pressed("ui_right") or key in [KEY_2, KEY_KP_2]:
		_activate(SECOND)
	elif key == KEY_Q:
		_activate(FIRST if salt else SECOND)
	elif salt and (event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down")):
		var step := -1 if event.is_action_pressed("ui_up") else 1
		_activate(ROUTE+posmod(int(_garage.ctrl.line.route)+step,4))


func _activate(choice: int) -> void:
	var line = _garage.ctrl.line
	match choice:
		CONFIRM:
			hide()
			entered.emit()
		MENU:
			hide()
			_garage.ctrl.show_title("salt" if line.salt else "garage")
		FIRST, SECOND:
			if choice == SECOND and not line.unlocked():
				# Keep the gate and the existing read-only briefing for new profiles.
				line.brief()
			elif line.salt != (choice == SECOND):
				line.select_leg(choice == SECOND)
				_update_camera()
		_:
			if line.salt and choice >= ROUTE and choice < CONFIRM:
				_garage._select_route(choice-ROUTE)
				queue_redraw()


func _text(s: String, x: float, y: float, px: int, color := PALE, bold := false, width := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(Kit.font(bold),Vector2(x,roundf(y+px*0.36)),s,align,width,px,color)


func _right(s: String, x: float, y: float, px: int, color := LOW, bold := false, width := 170.0) -> void:
	_text(s,x-width,y,px,color,bold,width,HORIZONTAL_ALIGNMENT_RIGHT)


func _cash(amount: int) -> String:
	var digits := str(absi(amount))
	var start := digits.length()-3
	while start > 0:
		digits = digits.insert(start,",")
		start -= 3
	return ("-$" if amount < 0 else "$") + digits


func _draw() -> void:
	if not _garage or not visible:
		return
	var salt: bool = _garage.ctrl.line.salt
	var first := "松川谷地" if _garage.ctrl.grand_map else "鹤原支线"
	var title: String = _garage.sim.bundle.level.routes[_garage.ctrl.line.route].label if salt else "三峰油料抢运"
	draw_rect(Rect2(807,0,473,720),INK)
	draw_rect(Rect2(0,466,807,254),INK)
	_monitor(salt,first,title)
	_roster()
	_terminal(salt,first)


func _monitor(salt: bool, first: String, title: String) -> void:
	Kit.gradient(self,Rect2(0,0,807,150),Color("#08111dee"),Color("#08111d00"))
	Kit.gradient(self,Rect2(0,230,807,236),Color("#0c141c00"),INK)
	_text("亚洲同盟  /  "+("海津机务段" if salt else first),39,61,16,PALE,true)
	_right("敌军  /  太平洋阵线",506,61,15,PALE)
	if _hot == MENU:
		Kit.tab_plate(self,BACK,Color("#10202bc0"),AMBER)
	_right("Esc    主菜单",705,61,16,AMBER if _hot == MENU else PALE,true)
	Kit.line_number(self,Vector2(58,339),"02" if salt else "01",true)
	_text("海津军港" if salt else first,89,339,19,PALE,true)
	_text(title,39,394,43,Color("#030911e0"),true)
	_text(title,38,391,43,PALE,true)
	draw_rect(Rect2(40,432,66,3),AMBER)
	draw_rect(Rect2(110,432,639,1),LINE)


func _roster() -> void:
	_text("当值乘务组",37,485,18,PALE,true)
	draw_line(Vector2(159,486),Vector2(747,486),LINE)
	for i in 4:
		var x := 37+i*180
		var member: int = _garage.ctrl.roster.members[i]
		Crew._portrait(self,i,member,Rect2(x,513,169,170),Color("#f2ede6"))
		Kit.gradient(self,Rect2(x,586,169,97),Color("#09131d00"),Color("#070e15fa"))
		_text(Crew.Names[i][member],x+11,659,18,PALE,true)
		_right(Crew.Shift.POSTS[i],x+157,659,14,AMBER,false,57)


func _terminal(salt: bool, first: String) -> void:
	var pane := Rect2(776,0,504,720)
	Kit.gradient(self,pane,Color("#172531"),Color("#0e1921"))
	draw_rect(Rect2(776,0,2,720),Color("#6575806e"))
	var amount := int(_garage.quote.remaining_budget)
	_text("自由选关" if _garage.ctrl.line.free_mode else "行动选择",816,64,25,PALE,true)
	if _garage.ctrl.line.unlocked(): _text("Q  换关",940,65,15,LOW)
	_right("可用军费",1220,38,14,LOW)
	_right(_cash(amount),1220,69,24,AMBER if amount>=0 else Kit.WARNING,true,245)
	draw_line(Vector2(815,101),Vector2(1222,101),LINE)
	for i in 2:
		var box := _level_box(i)
		var y := box.get_center().y
		var current := i == int(salt)
		var hot := _hot == i
		if current or hot:
			Kit.tab_plate(self,box,Color("#433629") if current else Color("#263542"),AMBER if hot else Color("#836242"))
			if current: draw_rect(Rect2(box.position,Vector2(4,box.size.y)),AMBER)
		Kit.line_number(self,Vector2(848,y),"0%d"%(i+1),current)
		_text(first if i==0 else "海津军港",883,y,20,PALE,true)
		if current:
			draw_polyline(PackedVector2Array([Vector2(1189,y),Vector2(1195,y+6),Vector2(1206,y-6)]),AMBER,2.5,true)
		elif i==1 and not _garage.ctrl.line.unlocked():
			_right("首关签收后开放   ·   预览",1203,y,14,AMBER if hot else LOW)
		else:
			_right("→",1205,y,22,PALE)
	draw_line(Vector2(815,255),Vector2(1222,255),LINE)
	_text("选择线路" if salt else "沿途作业",817,281,15,LOW,true)
	if salt:
		_right("DF4C 预计用时",1221,281,14,LOW)
		_routes()
	else:
		# Station marks follow the same order as the mission strip in the cab.
		draw_line(Vector2(835,331),Vector2(835,445),Kit.EDGE,2)
		for i in TRIP.size():
			var y := 331+i*57
			var col := AMBER if i==0 else LOW
			draw_circle(Vector2(835,y),15,AMBER if not i else INK,true,-1,true)
			draw_circle(Vector2(835,y),15,col,false,1.5,true)
			_text(TRIP[i][0],820,y,17,INK if not i else PALE,true,30,HORIZONTAL_ALIGNMENT_CENTER)
			_text(TRIP[i][1],870,y,17,PALE,i==0)
			_right("进站自动卸客" if i==0 and not _garage.manual_dropoff() else TRIP[i][2],1218,y,15,col,i==0)
	_consist(salt)


func _routes() -> void:
	for i in 4:
		var r := _route_box(i)
		var y := r.get_center().y
		var active: bool = i==_garage.ctrl.line.route
		var col := AMBER if active else PALE
		if _hot == ROUTE+i or active:
			draw_rect(r,Color("#ffb25930") if _hot == ROUTE+i else Color("#ffb25918"))
		draw_circle(Vector2(831,y),6,col,false,1.2,true)
		if active:
			draw_circle(Vector2(831,y),3,col)
		_text(_garage.sim.bundle.level.routes[i].label,854,y,17,col,active)
		var stars := int(_garage.ctrl.line.history.get(str(i),{}).get("stars",0))
		if stars>0:
			_text("%d 星"%stars,1015,y,14,LOW)
		_right("约 %d 分"%Chart.MINUTES[i],1214,y,14)
		draw_line(Vector2(816,r.end.y),Vector2(1221,r.end.y),LINE)


func _consist(salt: bool) -> void:
	var model: String = _garage.sim.bundle.locos[_garage.ctrl.starter_loco].name
	var count: int = 1+int(_garage.ctrl.starter_rear_loco)+_garage.ctrl.starter_loadout.size()+_garage.sim.bundle.level.mandatory_start_cars.size()
	if _garage.mu.active:
		model = _garage.mu.name_label()
		count = _garage.mu.groups.size()*6 + _garage.sim.bundle.level.mandatory_start_cars.size()
	draw_line(Vector2(816,489),Vector2(1221,489),LINE)
	if salt:
		draw_circle(Vector2(835,518),15,AMBER,true,-1,true)
		_text("B",820,518,17,INK,true,30,HORIZONTAL_ALIGNMENT_CENTER)
		_text("渔浦   ·   交客 12",869,518,16)
		_right("首站",1220,518,15)
	else:
		if _garage.mu.active:
			_text("动车组",817,518,16,PALE,true)
			_right("%d 组联运" % _garage.mu.groups.size() if _garage.mu.groups.size()>1 else "单组",1220,518,16,AMBER,true)
		else:
			var reserve := int(_garage.quote.max_traction_weight - _garage.quote.post_dropoff_pickup_weight)
			_text("接上油罐车后",817,518,16,LOW)
			_right("牵引余量  +%d" % reserve if reserve>=0 else "超重 %d   ·   限速 15" % -reserve,1220,518,16,AMBER if reserve>=0 else Kit.WARNING,true,232)
	_text(model,817,565,18,PALE,true,310)
	_right("%d 节" % count,1220,565,16,PALE)
	Kit.departure(self,ENTER,_hot==CONFIRM)
	_text("进入车库",838,636,21,INK,true)
	_right("ENTER",1168,637,15,INK,true)
