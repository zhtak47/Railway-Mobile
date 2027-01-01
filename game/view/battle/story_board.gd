extends Control

# Route selection is a preview. Only the two bottom buttons change the next trip.
const Story := preload("res://sim/mission/story_chapters.gd")
const Orders := preload("res://sim/mission/side_orders.gd")
const ORDER_KINDS := ["","favor","hunt"]
const Kit := preload("res://view/battle/field_kit.gd")
const Crew := preload("res://view/battle/crew_board.gd")
const Names := preload("res://view/battle/crew_identity.gd").NAMES
const Valley := preload("res://assets/field/mission_valley.png")
const Stencil := preload("res://view/battle/skill_icon.gd").Stencil
const INK := Color("#101b25")
const SLATE := Color("#1d303e")
const RULE := Color("#355061")
const PALE := Color("#f8f4e6")
const FAINT := Color("#adc2ce")
const GOLD := Kit.GOLD
const MINT := Color("#82d9bd")

var ctrl
var selected := 1
var nodes: Array[Button] = []
var apply: Button
var back: Button
var free_run: Button
var archive: Button
var orders: Button
var order_choices: Array[Button] = []
var orders_open := false
var order_kind := ""
var _before_orders := ""
var memories: Array[Button] = []
var in_archive := false
var memory := 1
var _data: Dictionary
var _aid := ""
var _endings: Array
var _captain := 0
var _next := 1
var _total := 0
var _scores: Array[int] = []


func setup(game) -> void:
	ctrl = game
	hide()
	mouse_filter = MOUSE_FILTER_STOP
	size = Vector2(1280,720)
	set_anchors_and_offsets_preset(Control.PRESET_CENTER,Control.PRESET_MODE_KEEP_SIZE)
	back = _button(Rect2(1071,17,172,44), _back)
	archive = _button(Rect2(888,17,170,44), _toggle)
	for i in 8:
		nodes.append(_button(Rect2(36+151*i,208,151,103), _select.bind(i+1)))
	for i in 3:
		memories.append(_button(Rect2(85+370*i,208,370,103), _recall.bind(i+1)))
	orders = _button(Rect2(536,650,263,51), _toggle_orders)
	order_choices.append(_button(Rect2(1031,328,212,40), _pick_order.bind(0)))
	order_choices[0].accessibility_name = "只跑主线，不接沿线任务"
	for i in 2:
		order_choices.append(_button(Rect2(38+614*i,381,590,230), _pick_order.bind(i+1)))
	free_run = _button(Rect2(816,650,168,51), ctrl.stage_chapter.bind(0))
	free_run.accessibility_name = "自由运输"
	free_run.accessibility_description = "撤下战役任务，返回整备库"
	apply = _button(Rect2(1001,650,242,51), _stage)


func _button(rect: Rect2, action: Callable) -> Button:
	var b := Button.new()
	add_child(b)
	b.position = rect.position
	b.size = rect.size
	b.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	for state in ["normal","hover","pressed","hover_pressed","focus","disabled"]:
		b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	for signal_ref in [b.mouse_entered,b.mouse_exited,b.button_down,b.button_up,b.focus_entered,b.focus_exited]:
		signal_ref.connect(queue_redraw)
	b.pressed.connect(action)
	return b


func open(from_title: bool, n: int) -> void:
	var record = ctrl.career
	_next = record.story_next()
	_total = record.story_total()
	_endings = record.story_endings()
	_captain = ctrl.roster.members[0]
	_scores.clear()
	for i in 8:
		var best: int = record.story_best(i+1)
		_scores.append(best)
		var chapter := Story.chapter(i+1)
		nodes[i].accessibility_name = "第 %d 章  %s" % [i+1,chapter.title]
		nodes[i].accessibility_description = "最佳 %d 星" % best if i < _next else "尚未开放，可预览"
	for i in 3:
		memories[i].accessibility_name = Story.ending(i+1)[0] if i+1 in _endings else "回忆 %d，未收集" % (i+1)
	memory = _endings.back() if not _endings.is_empty() else 1
	selected = n if n in range(1,9) else _next
	back.accessibility_name = "返回主菜单" if from_title else "返回整备库"
	show()
	_show_archive(false)


func _toggle() -> void:
	_show_archive(not in_archive, in_archive)


func _show_archive(value: bool, keep_draft := false) -> void:
	var draft := order_kind
	in_archive = value
	orders.visible = not value
	for b in nodes:
		b.visible = not in_archive
	for b in memories:
		b.visible = in_archive
	_show_orders(false)
	free_run.visible = not in_archive
	archive.visible = not in_archive
	archive.accessibility_name = "结局回忆  %d / 3" % _endings.size()
	if in_archive:
		_recall(memory)
	else:
		_select(selected)
		# An archive round trip returns to the same chapter and keeps its draft.
		# Explicit order-sheet cancel and chapter changes still reset it.
		if keep_draft:
			order_kind = draft
			_before_orders = draft
			_refresh_order_label()
			queue_redraw()


func _select(n: int) -> void:
	selected = n
	order_kind = ctrl.planned_order if n == ctrl.planned_chapter else ""
	_before_orders = order_kind
	_data = Story.chapter(n)
	var plan: Dictionary = ctrl.career.story_plan(n)
	_aid = plan.get("aid","")
	apply.disabled = plan.is_empty()
	apply.accessibility_name = "进入整备库" if not apply.disabled else ("尚未开放" if n > _next else "档案不可用")
	apply.accessibility_description = "完成上一章后开放" if n > _next else "%s，%s。%s" % [_data.title,_data.a,_data.b]
	for i in [1,2]:
		var job := Orders.offer(n,ORDER_KINDS[i])
		var b := order_choices[i]
		b.accessibility_name = "%s  %s  $%d" % ["委托" if i==1 else "赏金",job.title,job.cash]
		b.accessibility_description = "%s，%s。%s" % [job.client,job.quote,job.goal]
	_refresh_order_label()
	nodes[n-1].grab_focus()
	queue_redraw()


func _refresh_order_label() -> void:
	var caption := "沿线接单"
	if orders_open:
		caption = "查看本趟任务"
	elif order_kind:
		caption = ("委托" if order_kind == "favor" else "赏金") + "  ·  " + Orders.offer(selected,order_kind).title
	orders.accessibility_name = caption
	orders.accessibility_description = "每趟任选一份，进入整备库后生效"


func _show_orders(value: bool) -> void:
	orders_open = value
	for b in order_choices:
		b.visible = value
	if value:
		_before_orders = order_kind
		order_choices[ORDER_KINDS.find(order_kind)].grab_focus()
	elif not in_archive:
		nodes[selected-1].grab_focus()
	_refresh_order_label()
	queue_redraw()


func _toggle_orders() -> void:
	_show_orders(not orders_open)


func _pick_order(index: int) -> void:
	order_kind = ORDER_KINDS[index]
	order_choices[index].grab_focus()
	queue_redraw()


func _recall(n: int) -> void:
	memory = n
	apply.disabled = false
	apply.accessibility_name = "查看终章"
	apply.accessibility_description = "查看终章的试车任务和恢复售票条件"
	memories[n-1].grab_focus()
	queue_redraw()


func _stage() -> void:
	if in_archive:
		selected = 8
		_show_archive(false)
	elif not apply.disabled:
		ctrl.stage_chapter(selected,order_kind)


func _back() -> void:
	if orders_open:
		order_kind = _before_orders
		_show_orders(false)
	elif in_archive:
		_toggle()
	else:
		ctrl.close_story()


func handle(event: InputEvent) -> void:
	if not visible or not event.is_pressed() or event.is_echo():
		return
	if event.is_action_pressed("ui_cancel"):
		_back()
	elif (event is InputEventKey and event.keycode == KEY_TAB) or (event is InputEventJoypadButton and event.button_index in [JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER]):
		_toggle()
	elif event.is_action_pressed("ui_accept"):
		_stage()
	elif not in_archive and event is InputEventKey and event.keycode == KEY_F:
		ctrl.stage_chapter(0)
	elif not in_archive and event is InputEventKey and event.keycode == KEY_J:
		_toggle_orders()
	elif orders_open and event is InputEventKey and event.keycode in [KEY_0,KEY_1,KEY_2]:
		_pick_order(event.keycode - KEY_0)
	else:
		var step := int(event.is_action_pressed("ui_right") or event.is_action_pressed("ui_down")) - int(event.is_action_pressed("ui_left") or event.is_action_pressed("ui_up"))
		if step and orders_open:
			_pick_order(posmod(ORDER_KINDS.find(order_kind)+step,3))
		elif step and in_archive:
			_recall(posmod(memory-1+step,3)+1)
		elif step:
			_select(posmod(selected-1+step,8)+1)


func _text(s: String, x: float, y: float, px: int, ink: Color, strong := false, w := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var f := Kit.font(strong)
	while w > 0 and px > 14 and f.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x > w:
		px -= 1
	draw_string(f,Vector2(x,y),s,align,w,px,ink)


func _symbol(key: String, x: float, y: float, unit: float, ink: Color, bg := INK) -> void:
	var stamp := Stencil.new()
	stamp.c = self
	stamp.origin = Vector2(x,y)
	stamp.unit = unit
	stamp.body(key,ink,bg)


func _star(at: Vector2, r: float, ink: Color) -> void:
	var points := PackedVector2Array()
	for j in 10:
		points.append(at + Vector2.UP.rotated(j*PI/5.0)*r*(1.0 if j%2==0 else 0.47))
	draw_colored_polygon(points,ink)


func _draw() -> void:
	if not is_visible_in_tree() or _data.is_empty():
		return
	draw_rect(Rect2(-position,get_viewport_rect().size),INK)
	_panorama()
	_stations()
	if in_archive:
		_epilogue()
	elif orders_open:
		_order_sheet()
	else:
		_speaker(_data.lead)
		_objectives()
	_footer()


func _panorama() -> void:
	var art := Valley.get_size()
	var h := art.x*294.0/1280.0
	draw_texture_rect_region(Valley,Rect2(0,0,1280,294),Rect2(0,art.y*0.43-h*0.5,art.x,h))
	var clear := Color(INK,0)
	draw_polygon([Vector2(0,0),Vector2(656,0),Vector2(656,294),Vector2(0,294)],
		PackedColorArray([Color("#08131df7"),clear,clear,Color("#08131df7")]))
	Kit.gradient(self,Rect2(0,0,1280,89),Color("#09131ccf"),clear)
	Kit.gradient(self,Rect2(0,143,1280,151),clear,INK)
	_symbol("bridge",36,21,1.7,GOLD)
	_text("松川战役",91,49,26,PALE,true)
	_star(Vector2(263,39),11,GOLD)
	_text("%d / 24" % _total,283,46,19,PALE,true)
	if in_archive:
		_text(archive.accessibility_name,888,45,18,PALE,true,166,HORIZONTAL_ALIGNMENT_CENTER)
	else:
		_button_art(archive, archive.accessibility_name+"   Tab")
	_button_art(back, ("撤销选择" if orders_open else ("返回章节" if in_archive else back.accessibility_name))+"   Esc")
	var area := "松川谷地" if _data.grand else "鹤原支线"
	var where := "亚洲同盟联运处    /    朝鲜 · %s     ·     %s" % [area,_data.date]
	_text("亚洲同盟联运处    /    柳津站     ·     2016" if in_archive else where,42,108,18,PALE,true)
	var title := "两张联程票" if in_archive else String(_data.title)
	_text(title,39,172,46,PALE,true,548)


func _stations() -> void:
	var stops := memories if in_archive else nodes
	var current := memory if in_archive else selected
	var left := stops[0].get_rect().get_center().x
	var right: float = stops.back().get_rect().get_center().x
	for y in [231,237]:
		draw_line(Vector2(left,y),Vector2(right,y),RULE,2)
		if not in_archive and _next > 1:
			draw_line(Vector2(left,y),Vector2(nodes[_next-1].get_rect().get_center().x,y),MINT,2)
	for i in stops.size():
		var b: Button = stops[i]
		var box := b.get_rect()
		var p := Vector2(box.get_center().x,234)
		var done := i+1 in _endings if in_archive else _scores[i] > 0
		var chosen := i+1 == current
		var locked := not done if in_archive else i >= _next
		var ink := GOLD if chosen else (MINT if done else (FAINT if locked else PALE))
		if b.is_hovered():
			ink = ink.lightened(0.25)
			draw_circle(p,24,Color(ink,0.18),true,-1,true)
		draw_circle(p,19,INK,true,-1,true)
		draw_circle(p,16,ink,chosen or done,-1.0 if chosen or done else 2.0,true)
		if chosen:
			draw_circle(p,21,GOLD,false,1.4,true)
		_text("%02d"%(i+1),p.x-19,p.y+6,16,INK if chosen or done else ink,true,38,HORIZONTAL_ALIGNMENT_CENTER)
		var label: String = b.accessibility_name if in_archive else Story.chapter(i+1).title
		_text(label,box.position.x+3,278,17,ink,chosen,box.size.x-6,HORIZONTAL_ALIGNMENT_CENTER)
		if in_archive:
			continue
		if locked:
			draw_arc(p+Vector2(0,60),4,PI,TAU,10,RULE,2,true)
			draw_rect(Rect2(p.x-6,294,12,8),RULE)
		else:
			for j in 3:
				_star(p+Vector2((j-1)*19,63),7.5,GOLD if j < _scores[i] else RULE)


func _speaker(lines: Array) -> void:
	var box := Rect2(0,317,257,318)
	Crew._portrait(self,0,_captain,box)
	var clean := Color(INK,0)
	Kit.gradient(self,Rect2(0,317,257,44),INK,clean)
	Kit.gradient(self,Rect2(0,505,257,130),clean,INK)
	draw_polygon([Vector2(175,317),Vector2(257,317),Vector2(257,635),Vector2(175,635)],
		PackedColorArray([clean,INK,INK,clean]))
	_text(Names[0][_captain],259,367,25,PALE,true)
	_text("列车长",354,366,16,MINT,true)
	var y := 412
	for i in 2:
		var line: String = lines[i]
		# Split long radio calls at a natural pause instead of leaving a lone
		# character or punctuation at the start of the next line.
		if Kit.font().get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,19).x > 365:
			var split := line.length()/2
			var distance := line.length()
			for k in range(4,line.length()-3):
				var d := absi(2*k-line.length())
				if d < distance and line[k-1] in "，。；！？、":
					split = k
					distance = d
			_text(line.left(split),259,y,19,PALE,false,365)
			line = line.substr(split)
			y += 28
		_text(line,259,y,19,PALE,false,365)
		y += 42
	if in_archive:
		return
	var has_aid := not _aid.is_empty()
	var tint := MINT if has_aid else FAINT
	_symbol("can" if _aid == "fuel" else ("toolbox" if has_aid else "ledger"),257,544,1.04,tint)
	_text(Story.aid_name(_aid) if has_aid else "沿线支援",294,562,17,tint,true)
	var why := Story.aid_echo(selected,_aid)
	if has_aid:
		_text("耐久 70% 时修复 25%" if _aid == "repair" else "能源 55% 时补充 20%",391,562,15,MINT)
	draw_multiline_string(Kit.font(),Vector2(259,591),why,HORIZONTAL_ALIGNMENT_LEFT,365,16,2,FAINT)


func _objectives() -> void:
	draw_line(Vector2(649,340),Vector2(649,611),RULE)
	_text("本趟任务",686,366,23,PALE,true)
	var best := _scores[selected-1]
	var status := "单趟最佳  %d / 3" % best if best else ("尚未开放" if selected > _next else "尚未签收")
	_text(status,982,365,17,MINT if best else FAINT,true,254,HORIZONTAL_ALIGNMENT_RIGHT)
	for i in 3:
		var y := 405 + i*46
		var x := 700 + i*147
		draw_circle(Vector2(x,405),14,GOLD,true,-1,true)
		_text(["D","P","F"][i],x-14,411,17,INK,true,28,HORIZONTAL_ALIGNMENT_CENTER)
		_text(["卸客","接油","签收"][i],x+24,412,18,PALE,true)
		if i < 2:
			draw_line(Vector2(x+76,405),Vector2(x+117,405),RULE,2)
			draw_polyline([Vector2(x+110,400),Vector2(x+117,405),Vector2(x+110,410)],FAINT,1.8,true)
		else:
			_text("一星过关",x+78,411,16,GOLD)
		_star(Vector2(1224,y),11,GOLD)
		if i > 0:
			draw_circle(Vector2(700,y),4,MINT,true,-1,true)
			_text(_data.a if i==1 else _data.b,724,y+6,18,PALE,false,472)
	draw_line(Vector2(686,527),Vector2(1237,527),RULE)
	_symbol("turnout",685,546,1.0,GOLD)
	_text(_data.route,724,564,17,GOLD,false,510)
	var first_seven := _total-_scores[7]
	var hint := "额外任务各加一星，按单趟最高成绩记录。"
	if selected==8:
		hint = "终章三星、前七章合计 12 星即可恢复售票。前七章已获 %d 星" % first_seven
	elif selected==7:
		hint = "本章为长途联运，与自由运输共用一个续跑位。"
	_text(hint,686,600,16,FAINT,false,550)


func _order_sheet() -> void:
	_text("沿线接单",38,357,23,PALE,true)
	_text("最多选一份。办完当场拿钱，只限本趟使用。错过不扣星。",169,356,17,FAINT)
	var skip := order_choices[0]
	Kit.button(self,skip.get_rect(),order_kind.is_empty(),skip.is_hovered())
	_text("0    只跑主线",1031,355,17,INK if order_kind.is_empty() else PALE,true,212,HORIZONTAL_ALIGNMENT_CENTER)
	for i in [1,2]:
		var kind: String = ORDER_KINDS[i]
		var b := order_choices[i]
		var job := Orders.offer(selected,kind)
		var box := b.get_rect()
		var x := box.position.x
		var chosen := order_kind == kind
		var tint := Color("#205354") if i==1 else Color("#873d29")
		var ink := Color("#192631")
		var paper := Color("#e4d9b7")
		# A perforated stub with a stamped type remains readable without colour.
		Kit.plate(self,box.grow(5))
		Kit.paper(self,box)
		draw_rect(Rect2(x,381,88,230),Color(tint,0.96))
		for row in 20:
			draw_circle(Vector2(x+88,388+row*11.4),2.2,INK,true,-1,true)
		_symbol("policy" if i==1 else "fieldglass",x+22,407,2.0,paper,tint)
		_text("委托" if i==1 else "赏金",x,482,20,PALE,true,88,HORIZONTAL_ALIGNMENT_CENTER)
		_text("按 %d" % i,x,510,15,paper,false,88,HORIZONTAL_ALIGNMENT_CENTER)
		var p := Vector2(x+44,566)
		draw_circle(p,14,paper,chosen,-1 if chosen else 1.8,true)
		if chosen:
			draw_polyline([p+Vector2(-7,-1),p+Vector2(-2,5),p+Vector2(8,-6)],tint,3.2,true)
		_text(job.title,x+113,423,26,ink,true,323)
		_text("+ $%d" % job.cash,x+440,423,25,tint,true,126,HORIZONTAL_ALIGNMENT_RIGHT)
		draw_line(Vector2(x+113,437),Vector2(x+566,437),Color(ink,0.4))
		_text(job.client,x+113,467,17,tint,true,445)
		_text("“%s”" % job.quote,x+113,496,18,ink,false,453)
		_text(job.goal,x+113,548,19,ink,true,453)
		_text("D 站卸客后，P 站接油前" if i==1 else "发车起至签收前，认准标记目标",x+113,584,16,tint,true,453)
		if chosen or b.is_hovered():
			draw_rect(box.grow(5),GOLD if chosen else FAINT,false,3.0 if chosen else 1.5)
		elif order_kind:
			draw_rect(box,Color(INK,0.15))


func _epilogue() -> void:
	var found := memory in _endings
	var ending := Story.ending(memory)
	var requirements := ["终章获得一星。","终章两星，或终章三星且前七章不足 12 星。","终章三星、前七章合计 12 星即可恢复售票。"]
	var lines := [ending[1],ending[2]] if found else ["这段回忆还没有收录。",requirements[memory-1]]
	_speaker(lines)
	_text("前七章   %d / 21 星       终章   %d / 3 星" % [_total-_scores[7],_scores[7]],259,574,17,FAINT)
	# The two perforated paper tickets belong to the station, not to the HUD.
	for i in 2:
		var x := 712+i*43
		var y := 351+i*56
		var paper := Color("#dbc795") if found else Color("#9db3bb")
		var ink := Color("#253742")
		if i==0:
			paper = paper.darkened(0.31)
		draw_rect(Rect2(x-3,y-3,432,159),INK)
		draw_rect(Rect2(x,y,426,153),paper)
		draw_rect(Rect2(x+7,y+7,412,139),ink,false,1.2)
		for j in 14:
			draw_circle(Vector2(x+329,y+j*11.75),2,INK,true,-1,true)
		_text("松 川 铁 道     ·     1961 年",x+27,y+38,17,ink,true)
		_text("柳津 → 白石",x+26,y+91,31,ink,true)
		_symbol("loco",x+247,y+57,2,ink,paper)
		_text("联程票    往返                 № 000%d" % (i+1),x+28,y+129,16,ink,true)
		_text("存",x+330,y+66,22,ink,true,89,HORIZONTAL_ALIGNMENT_CENTER)
		_text("根",x+330,y+100,22,ink,true,89,HORIZONTAL_ALIGNMENT_CENTER)


func _button_art(b: Button, caption: String, primary := false) -> void:
	var box := b.get_rect()
	if b.disabled:
		draw_rect(box,RULE)
	elif primary:
		Kit.steel(self,box,2)
		if b.button_pressed or b.is_hovered():
			draw_rect(box.grow(-3),Color("#090a0b35") if b.button_pressed else Color("#fff4c62b"))
	else:
		var tint := SLATE
		if b.button_pressed:
			tint = tint.darkened(0.14)
		elif b.is_hovered():
			tint = tint.lightened(0.13)
		draw_rect(box,tint)
	var ink := FAINT if b.disabled else (INK if primary else PALE)
	_text(caption,box.position.x+4,box.get_center().y+7,19 if primary else 17,ink,true,box.size.x-8,HORIZONTAL_ALIGNMENT_CENTER)


func _footer() -> void:
	Kit.beam(self,Rect2(0,635,1280,85))
	var hint := "←  →    选择回忆" if in_archive else "←  →    选择章节"
	if not in_archive:
		if orders_open:
			hint = "←  →    选择任务"
		if selected > _next:
			hint += "         先完成第 %d 章" % (selected-1)
		elif orders_open:
			hint += "         " + ("只跑主线" if order_kind.is_empty() else "已选  " + Orders.offer(selected,order_kind).title)
		elif ctrl.planned_chapter == selected:
			hint += "         已选本章"
		elif ctrl.sim.all_stock:
			hint += "         选择战役后恢复正式装备"
		_button_art(free_run,"自由运输    F")
		_button_art(orders,orders.accessibility_name + "    J")
		if order_kind and not orders_open:
			draw_rect(Rect2(536,650,4,51),MINT)
	_text(hint,39,683,17,FAINT,false,490)
	_button_art(apply,apply.accessibility_name + ("" if apply.disabled else "    Enter"),true)
