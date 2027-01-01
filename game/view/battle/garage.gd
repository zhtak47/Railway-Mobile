extends Control

# Logical coordinates match the 1280 x 720 cockpit. The depot artwork is a
# separate side elevation; world sprites continue to use the overhead atlases.
const Chart := preload("res://view/battle/depot_chart.gd")
const SaltStock := preload("res://view/battle/salt_stock.gd")
const SaltDepot := preload("res://sim/mission/salt_depot.gd")
const Engines := preload("res://view/battle/depot_engines.gd")
const Turrets := preload("res://view/battle/depot_turrets.gd")
const SERIES := ["经典", "蒸汽Ⅰ", "内燃Ⅰ", "电力Ⅰ+", "蒸汽Ⅱ", "蒸汽Ⅲ", "内燃Ⅱ", "内燃Ⅲ",
	"电力Ⅱ", "电力Ⅲ"]
const CAR_GROUPS := ["常规", "补给", "专车", "押运", "特种", "装甲"]
const CAR_ROLES := {"combat":0, "support":0, "supply":1, "freight":2, "bounty":3, "special":4, "armor":5}
const PROPULSION := {"steam":"蒸汽", "diesel":"内燃", "electric":"电力", "dual":"双源"}
const PAGE_SIZE := 5
const WAGONS := preload("res://assets/ui/depot_wagons.png")
const ENEMY_PORTRAITS := preload("res://assets/ui/phase_c_enemies.png")
const Kit := preload("res://view/battle/field_kit.gd")
const CrewBoard := preload("res://view/battle/crew_board.gd")
const ScaleModel := preload("res://view/battle/depot_scale.gd")
const WagonArt := preload("res://view/battle/wagon_art.gd")
const HALL := preload("res://assets/ui/foundry/long_bay.png")
const NEAR_SCALE := 31.0
const SPAN := 1076.0
const FULL_SPAN := 1168.0
const DEPOT := preload("res://assets/ui/foundry/bay_07.png")
const TRACK_Y := 241.0
const Foreground := preload("res://view/battle/depot_foreground.gd")
const GOLD := Kit.GOLD
const PALE := Color("#f5f1de")
const FAINT := Color("#a9bdc7")
const BASE := Color("#101922")
const SURFACE := Color("#1b2a35")
const HAIRLINE := Color("#8eabba47")
const OPEN_TRACK := 492.0
const BLACK := Kit.INK
const SHELF := Rect2(22, 389, 820, 240)
const WAGON_CROPS := {
	"wagon_1slot": Rect2(217, 61, 590, 126), "wagon_2slot": Rect2(5, 247, 1014, 160),
	"wagon_3slot": Rect2(2, 497, 1020, 129), "wagon_repair": Rect2(5, 676, 1014, 280),
	"mission_passenger": Rect2(3, 990, 1018, 250), "mission_oil_tank": Rect2(16, 1251, 992, 281)
}
const CONTROL_NAMES := {"manual":"手动", "auto_air":"自动对空", "auto_ground":"自动对地", "auto_special":"自动", "manual_zone":"右键选点"}
const TABS := ["机　车", "车　厢", "炮　塔"]
const GROUPS := ["locos", "wagons", "turrets"]
const TAB_LOCO := 0
const TAB_CAR := 1
const TAB_GUN := 2
const PASSENGER := -2
const ENGINE := -1
# Nonnegative slots are owned by the player. The manifest starts at -2 and goes down.
const REAR_ENGINE := -998
const NO_CAR := -999
const SALT_TASKS := [
	{"car":"客12", "station":"B 渔浦"}, {"car":"工03", "station":"D 洗车所"}, {"car":"平37", "station":"C 三号门吊"}
]

var ctrl: Node2D
var sim: SimulationWorld
var crew_open := false
var skills_open := false
var from_title := false
var crew_board := CrewBoard.new()
var crew_post := 0
var crew_mode := 0
var crew_member := 0
var skill_board := preload("res://view/battle/skill_board.gd").new()
var tab := TAB_LOCO
var series := -1
var car_group := -1
var car_page := 0
var page_count := 1
var gun_group := 0
var gun_count := 0
var families: Array[String] = ["全部"]
var ranked: Array[String] = []
var offers := {}
var usable_count := 0
var catalog: Array[String] = []
var part_id := "loco_saddle"
var selected := ENGINE
var slot := 0
var quote: Dictionary
var with_wagon: Dictionary
var escort_plan: Array
var history: Array[Dictionary] = []
var depart_btn: Button
var buttons := {}
var train_boxes := {}
var total_m := 0.0
var px_per_m := NEAR_SCALE
var pan_m := 0.0
var full_train := false
var panning := false
var scrubbing := false
var last_focus := ""
var hovered := ""
var outfitting := false
var show_load := false
var over_car := NO_CAR
var preview_car := false
var preview_box := Rect2()
var enlarged := false
var briefing := false
var brief_intel := false
var briefing_page := preload("res://view/battle/mission_briefing.gd").new()
var full_corridor := true
var long_haul := false
var difficulty_index := 1
var variant := 0
var drag_car := -1
var drag_target := -1
var font := Kit.font()
var bold := Kit.font(true)
var workshop := Foreground.new()
var terminal := preload("res://view/battle/depot_terminal.gd").new()
var armory := preload("res://view/battle/depot_armory.gd").new()
var bay := preload("res://view/battle/depot_bay.gd").new()
var mu := preload("res://view/battle/mu_depot.gd").new()


func setup(controller: Node2D) -> void:
	ctrl = controller
	sim = ctrl.get("sim")
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var print_material := ShaderMaterial.new()
	print_material.shader = preload("res://view/battle/garage_print.gdshader")
	material = print_material
	add_child(workshop)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_fit)
	_fit()
	_button("menu", "‹  主菜单", Rect2(17, 8, 94, 42), func(): ctrl.show_title("garage"))
	_button("map_mode", "", Rect2(129, 8, 144, 42), _change_map)
	_button("briefing", "", Rect2(281, 8, 232, 42), _open_dispatch)
	_button("crew", "乘务组", Rect2(536, 8, 94, 42), show_crew.bind(true))
	_button("skills", "", Rect2(639, 8, 122, 42), _open_skills)
	buttons.crew.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	buttons.skills.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_button("tutorial", "教程", Rect2(790, 8, 64, 42), func(): ctrl.toggle_tutorial())
	_button("all_stock", "试用全部", Rect2(865, 8, 93, 42), _toggle_stock)
	_button("leg", "", Rect2(27,562,181,51), func(): ctrl.line.toggle())
	_button("story", "经典战役   B", Rect2(222,562,145,51), func(): ctrl.open_story())
	_button("salt_store", "挑选机车", Rect2(222,548,287,37), _open_store)
	_button("salt_recover", "沿用 01 编组   F2", Rect2(222,590,140,37), _recover_first)
	_button("salt_resume", "", Rect2(772,8,87,42), func(): ctrl.line.resume())
	buttons.salt_store.tooltip_text = "只显示当前编组可用数量。进入机车列表可查看全部型号和限制。"
	buttons.salt_recover.tooltip_text = "F2    调出第一关最后的自选编组，保留海津三节任务车，可继续调整。"
	buttons.salt_resume.tooltip_text = "按原车次的机车、车厢与线路继续。"
	for i in 4:
		_button("salt_route%d" % i, "", Rect2(56 + i*158,196,150,71), _select_route.bind(i))
	_button("career", "", Rect2(941,563,313,50), func(): ctrl.open_career(false))
	buttons.career.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_button("bench", "改装列车", Rect2(27, 647, 182, 55), _toggle_bench)
	_button("rear_loco", "", Rect2(1004, 127, 246, 31), _toggle_rear_loco)
	_button("route", "", Rect2(222, 640, 502, 78), _toggle_load)
	buttons.route.tooltip_text = "查看卸客和接油前后的载重"
	buttons.bench.tooltip_text = "改装列车  /  E"
	_button("duty_skills", "战术技能", Rect2(878, 12, 195, 44), _open_skills)
	_button("duty_back", "返回整备库", Rect2(1085, 12, 171, 44), show_crew.bind(false))
	_button("duty_air", "空运示范车厢", Rect2(23, 633, 156, 49), _air_example)
	_button("duty_apply", "", Rect2(1030, 631, 223, 54), _select_crew)
	for index in 3:
		_button("duty_person%d" % index, "", CrewBoard.person_rect(index), _preview_member.bind(index))
	for post in 4:
		for mode in 2:
			var b := _button("duty_%d_%d" % [post,mode], sim.crew.TRAITS[post][mode],
				CrewBoard.option_rect(post, mode), _crew_focus.bind(post,mode))
			CrewBoard.configure(b, sim.crew.POSTS[post], sim.crew.NOTES[post][mode])
			b.focus_entered.connect(_crew_focus.bind(post, mode))
			b.focus_exited.connect(queue_redraw)
	briefing_page.setup(self)
	for i in TABS.size():
		_button("tab%d" % i, TABS[i], Rect2(22 + i * 75, 321, 72, 38), _switch_tab.bind(i))
	_button("series_all","全部",Rect2(267,324,58,32),_switch_tab.bind(TAB_LOCO))
	_button("group_all","全部",Rect2(267,324,58,32),_switch_tab.bind(TAB_CAR))
	for i in SERIES.size():
		_button("series%d" % i, SERIES[i], Rect2(331+i*65,324,61,32), _switch_tab.bind(TAB_LOCO,i))
	for i in CAR_GROUPS.size():
		_button("group%d" % i, CAR_GROUPS[i], Rect2(331+i*61,324,57,32), _switch_tab.bind(TAB_CAR,i))
	for model: Dictionary in sim.bundle.turrets.values():
		if model.has("family") and model.family not in families:
			families.append(model.family)
	var pitch := 440.0 / families.size()
	for i in families.size():
		_button("family%d" % i,families[i],Rect2(263+i*pitch,324,pitch-1,32),_switch_tab.bind(TAB_GUN,i))
	_button("prev", "◀", Rect2(711,324,34,32), _turn_page.bind(-1))
	_button("next", "▶", Rect2(808,324,34,32), _turn_page.bind(1))
	buttons.prev.tooltip_text = "上一页    滚轮向上"
	buttons.next.tooltip_text = "下一页    滚轮向下"
	_button("clear", "清空自选车厢", Rect2(468,285,127,31), _clear_wagons)
	_button("inspect", "放大查看", Rect2(1166,327,81,32), _toggle_inspect)
	_button("fit", "自动配装护卫", Rect2(1093,285,162,31), _fit_escort)
	_button("example", "货运示范车厢", Rect2(918,285,162,31), _freight_example)
	_button("undo", "撤销", Rect2(389,285,67,31), _undo)
	_button("apply", "", Rect2(878,580,363,40), _apply_part)
	_button("back", "← 后移", Rect2(858, 285, 83, 31), _move_by.bind(1))
	_button("front", "前移 →", Rect2(946, 285, 83, 31), _move_by.bind(-1))
	_button("unmount", "卸下炮塔", Rect2(1034, 285, 104, 31), _unmount)
	_button("remove", "摘下车厢", Rect2(1143, 285, 112, 31), _remove)
	for i in 3:
		_button("slot%d" % i, "槽 %d" % (i + 1), Rect2(606 + i * 80, 285, 74, 31), _select_slot.bind(i))
	depart_btn = _button("depart", "出发", Rect2(1028, 648, 226, 53), ctrl._depart_from_garage)
	add_child(terminal)
	terminal.setup(self)
	terminal.entered.connect(_enter_bay)
	add_child(skill_board)
	skill_board.closed.connect(_close_skills)
	_switch_tab(TAB_LOCO)
	show_briefing(false)


func open_terminal() -> void:
	ctrl._close_tutorial()
	bay.close(self)
	set_outfitting(false)
	terminal.open()
	workshop.hide()
	queue_redraw()


func _enter_bay() -> void:
	selected = ENGINE
	slot = 0
	full_train = false
	pan_m = 0
	last_focus = ""
	set_outfitting(false)
	ctrl.entered_depot()


func enemy_pack() -> Array[String]:
	var ids: Array[String] = []
	for group in 8:
		ids.append("enemy_c%02d" % (group * 8 + variant + 1))
	return ids


func _toggle_load() -> void:
	bay.menu = false
	show_load = not show_load
	workshop.visible = not show_load and not outfitting
	buttons.route.accessibility_name = "收起载重详情" if show_load else "查看各站载重"
	queue_redraw()


func _toggle_bench() -> void:
	ctrl._close_tutorial()
	if enlarged:
		_toggle_inspect()
	else:
		set_outfitting(not outfitting)


func _toggle_rear_loco() -> void:
	if not quote.rear_loco and quote.remaining_budget < quote.rear_loco_cost:
		ctrl._show_toast("加挂尾机还差 $%d" % (quote.rear_loco_cost-quote.remaining_budget),2.0)
		return
	ctrl._close_tutorial()
	_record()
	ctrl.starter_rear_loco = not ctrl.starter_rear_loco
	preview_car = false
	drag_car = NO_CAR
	drag_target = -1
	refresh()
	if not outfitting:
		bay.seek(self,REAR_ENGINE if ctrl.starter_rear_loco else ENGINE)
	ctrl.sound.play_sfx("couple_clank", 0.02)


func reset_for_leg() -> void:
	bay.close(self)
	pan_m = 0.0
	full_train = false
	last_focus = ""
	panning = false
	scrubbing = false
	ctrl._close_tutorial()
	crew_open = false
	skills_open = false
	skill_board.hide()
	from_title = false
	briefing = false
	brief_intel = false
	workshop.show()
	selected = ENGINE
	slot = 0
	history.clear()
	catalog.clear()
	hovered = ""
	outfitting = false
	show_load = false
	over_car = NO_CAR
	drag_target = -1
	drag_car = -1
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	_switch_tab(TAB_LOCO)


func _open_dispatch() -> void:
	if ctrl.line.salt:
		ctrl.line.brief()
	else:
		show_briefing(true)


func _open_store() -> void:
	ctrl._close_tutorial()
	set_outfitting(true)


func _mu_available() -> bool:
	return ctrl.planned_chapter==0 and (ctrl.line.free_mode or (ctrl.line.salt and sim.all_stock))


func manual_dropoff() -> bool:
	return ctrl.grand_map and not ctrl.chapter_active()


func _open_mu() -> void:
	if ctrl.planned_chapter:
		ctrl._show_toast("经典战役使用常规列车。",2.0)
		return
	if not _mu_available():
		ctrl._show_toast("正式签收海津任一线路后解锁动车组、全装备与资金继承。",3.0)
		return
	ctrl._close_tutorial()
	bay.close(self)
	mu.open()
	set_outfitting(false)


func _save_for_editor() -> void:
	if ctrl.planned_chapter:
		ctrl._show_toast("请返回自由选关，再保存自制编组。",2.0)
		return
	var ok:bool=ctrl.line.save_free_plan()
	ctrl._show_toast("已存入自制关卡出战栏。" if ok else "未保存，请检查出车条件并退出试用。",2.5)


func close_mu() -> void:
	mu.active = false
	mu.large = false
	workshop.show()
	set_outfitting(false)


func _recover_first() -> void:
	_record()
	var keep := history.duplicate()
	ctrl.line.recover_first()
	history.assign(keep)
	refresh()


func _select_route(index: int) -> void:
	ctrl.line.route = index
	refresh()


func set_outfitting(open: bool) -> void:
	panning = false
	scrubbing = false
	enlarged = false
	outfitting = open
	preview_car = false
	show_load = false
	over_car = NO_CAR
	hovered = ""
	drag_target = -1
	drag_car = -1
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	bay.menu = false
	if open:
		_switch_tab(TAB_LOCO,-1,0,_car_id(ENGINE))
	else:
		refresh()


func back_step() -> bool:
	if mu.active:
		close_mu()
	elif bay.menu:
		bay.close(self)
	elif show_load:
		_toggle_load()
	elif outfitting:
		_toggle_bench()
	else:
		return false
	return true


func _open_skills() -> void:
	skills_open = true
	workshop.hide()
	for button: Button in buttons.values():
		button.hide()
	skill_board.open(self)
	queue_redraw()


func _close_skills() -> void:
	skills_open = false
	if crew_open:
		show_crew(true)
	else:
		_leave_board("skills")


func _leave_board(source: String) -> void:
	show_briefing(false)
	if from_title:
		from_title = false
		ctrl.show_title(source)


func show_crew(open: bool) -> void:
	if open and not crew_open:
		crew_post = 0
		crew_member = ctrl.roster.members[crew_post]
		crew_mode = ctrl.roster.roles[crew_post]
	crew_open = open
	if not open:
		_leave_board("crew")
		return
	workshop.hide()
	buttons.duty_back.text = "返回主菜单" if from_title else "返回整备库"
	buttons.duty_air.text = "挑选机车" if ctrl.line.salt else "空运示范车厢"
	buttons.duty_air.tooltip_text = "打开机车列表，保留编组。" if ctrl.line.salt else "改用一节单炮位护卫车，保留机车。可撤销。"
	drag_car = -1
	drag_target = -1
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	material.set_shader_parameter("inspection", false)
	for key: String in buttons:
		buttons[key].visible = key.begins_with("duty_")
	_focus_crew_choice()


func _crew_focus(post: int, mode: int) -> void:
	crew_post = post
	crew_mode = mode
	crew_board.arrange(self)
	queue_redraw()


func _focus_crew_choice() -> void:
	crew_board.arrange(self)
	var button: Button = buttons["duty_%d_%d" % [crew_post,crew_mode]]
	if button.is_visible_in_tree():
		button.grab_focus()
	queue_redraw()


func _preview_member(index: int) -> void:
	crew_member = index
	_focus_crew_choice()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if terminal.visible:
		terminal.handle_input(event)
		return
	if not (briefing or crew_open or skills_open):
		if event is InputEventKey and event.pressed and not event.echo and ctrl.line.free_mode:
			if event.keycode==KEY_N:
				ctrl.line.toggle_funds()
				get_viewport().set_input_as_handled()
				return
			if event.keycode==KEY_P and not mu.active:
				_save_for_editor()
				get_viewport().set_input_as_handled()
				return
	if (ctrl.line.salt or ctrl.line.free_mode) and not (briefing or crew_open or skills_open):
		if mu.active:
			if event is InputEventKey and event.pressed:
				if not event.echo:
					mu.key(self, event)
				get_viewport().set_input_as_handled()
			return
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_M:
			_open_mu()
			get_viewport().set_input_as_handled()
			return
	if not (briefing or crew_open or skills_open) and event is InputEventKey and event.pressed and not event.echo:
		if outfitting:
			if armory.key(self,event):
				get_viewport().set_input_as_handled()
				return
		elif not (ctrl.tutorial and ctrl.tutorial.visible) and bay.key(self,event):
			get_viewport().set_input_as_handled()
			return
	if event is InputEventKey and event.pressed and not event.echo and is_visible_in_tree() and not (enlarged or briefing or crew_open or skills_open):
		if event.keycode == KEY_K or event.physical_keycode == KEY_K:
			_toggle_rear_loco()
			get_viewport().set_input_as_handled()
			return
		if ctrl.tutorial and ctrl.tutorial.visible:
			return
		if event.keycode == KEY_Z and event.ctrl_pressed:
			_undo()
			get_viewport().set_input_as_handled()
			return
	if is_visible_in_tree() and not (outfitting or briefing or crew_open or skills_open) and event is InputEventKey and event.pressed and not event.echo:
		if ctrl.tutorial and ctrl.tutorial.visible:
			return
		if event.keycode == KEY_J:
			_toggle_load()
		elif ctrl.line.salt and event.keycode in [KEY_1,KEY_2,KEY_3,KEY_4]:
			_select_route(event.keycode-KEY_1)
		elif ctrl.line.salt and event.keycode == KEY_F2:
			_recover_first()
		else:
			return
		get_viewport().set_input_as_handled()
		return
	if briefing and is_visible_in_tree() and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_I:
			_brief_page(not brief_intel)
		elif event.keycode in [KEY_LEFT,KEY_RIGHT]:
			var step := 1 if event.keycode == KEY_RIGHT else -1
			if brief_intel:
				_choose_pack(posmod(variant+step,8))
			else:
				briefing_page.stop_at(self,posmod(briefing_page.stop+step,3))
		else:
			return
		get_viewport().set_input_as_handled()
		return
	if not crew_open or skills_open or not is_visible_in_tree() or not (event is InputEventKey or event is InputEventJoypadButton):
		return
	var key: int = event.keycode if event is InputEventKey and event.pressed and not event.echo else KEY_NONE
	var pad: int = event.button_index if event is InputEventJoypadButton and event.pressed else -1
	if event.is_action_pressed("ui_accept"):
		_select_crew()
	elif key in [KEY_Q, KEY_E] or pad in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
		_preview_member(posmod(crew_member + (1 if key == KEY_E or pad == JOY_BUTTON_RIGHT_SHOULDER else -1), 3))
	elif event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right"):
		crew_board._choose_post(self, posmod(crew_post + (1 if event.is_action_pressed("ui_right") else -1), 4))
	elif event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down"):
		crew_mode = 1 - crew_mode
		_focus_crew_choice()
	else:
		return
	get_viewport().set_input_as_handled()


func _select_crew() -> void:
	if crew_member == ctrl.roster.members[crew_post] and crew_mode == ctrl.roster.roles[crew_post]:
		return
	if not ctrl.roster.assign(crew_post, crew_member, crew_mode):
		ctrl.roster_warning = "未保存，原班组不变。%s" % ctrl.roster.error
	else:
		ctrl.roster_warning = ""
	_focus_crew_choice()


func _air_example() -> void:
	if ctrl.line.salt:
		from_title = false
		show_crew(false)
		_open_store()
		return
	_record()

	ctrl.starter_loadout = [{"wagon_id":"wagon_1slot", "turrets":["turret_cannon"]}]
	selected = ENGINE
	slot = 0
	from_title = false
	outfitting = true
	show_load = false
	show_crew(false)
	_switch_tab(TAB_LOCO)


func show_briefing(open: bool) -> void:
	briefing = open
	brief_intel = false
	workshop.visible = not open
	if open:
		material.set_shader_parameter("inspection", false)
	hovered = ""
	for key: String in buttons:
		buttons[key].visible = not key.begins_with("duty_") and key.begins_with("brief_") == open
	if open:
		briefing_page.prepare(self)
		_brief_page(false)
	else:
		refresh()


func _brief_page(intel: bool) -> void:
	brief_intel = intel
	for key: String in buttons:
		if key.begins_with("brief_"):
			var detail := key.begins_with("brief_pack") or key == "brief_overview"
			buttons[key].visible = intel == detail
	_choose_difficulty(difficulty_index)
	_choose_pack(variant)
	_choose_corridor(full_corridor,long_haul)


func back_briefing() -> void:
	if brief_intel:
		_brief_page(false)
	else:
		show_briefing(false)


func _choose_corridor(active: bool, long_order := false) -> void:
	long_haul = long_order
	buttons.brief_long.visible = briefing and not brief_intel and ctrl.grand_map
	buttons.brief_resume.visible = briefing and not brief_intel and ctrl.grand_map and FileAccess.file_exists(ctrl.haul_path())
	_finish("brief_long",long_order)
	full_corridor = active
	buttons.brief_west.visible = briefing and not brief_intel and ctrl.grand_map
	buttons.brief_all.visible = briefing and not brief_intel and ctrl.grand_map
	_finish("brief_west",not active)
	_finish("brief_all",active and not long_order)
	queue_redraw()


func _choose_difficulty(index: int) -> void:
	difficulty_index = index
	for i in SimulationWorld.DIFFICULTIES.size():
		_finish("brief_diff%d" % i, i == index)
	queue_redraw()


func _choose_pack(index: int) -> void:
	variant = index
	for i in 8:
		_finish("brief_pack%d" % i, i == index)
	queue_redraw()


func _fit() -> void:
	var factor := minf(size.x / 1280.0, size.y / 720.0)
	scale = Vector2.ONE * factor
	position = (size - Vector2(1280, 720) * factor) * 0.5


func _button(key: String, caption: String, box: Rect2, callback: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.position = box.position
	button.size = box.size
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", bold)
	button.add_theme_font_size_override("font_size", 22 if key == "depart" else (17 if box.size.y >= 38 else 14))
	button.pressed.connect(callback)
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "disabled", "hover_pressed"]:
		button.add_theme_stylebox_override(state, empty)
	button.mouse_entered.connect(queue_redraw)
	button.mouse_exited.connect(queue_redraw)
	button.button_down.connect(queue_redraw)
	button.button_up.connect(queue_redraw)
	buttons[key] = button
	add_child(button)
	_finish(key)
	return button


func _finish(key: String, active := false) -> void:
	var button: Button = buttons[key]
	var primary := key in ["apply", "brief_done"]
	if key == "depart":
		primary = not outfitting or buttons.apply.disabled
	var bright := (active and key != "map_mode") or primary
	button.set_meta("bright", bright)
	button.set_meta("primary", primary)
	var ink := BASE if primary else (GOLD if bright else PALE)
	button.add_theme_color_override("font_color", ink)
	button.add_theme_color_override("font_hover_color", ink if primary else GOLD)
	button.add_theme_color_override("font_pressed_color", ink)
	button.add_theme_color_override("font_disabled_color", Color("#a3adb3"))


func _draw_controls() -> void:
	for key: String in buttons:
		var button: Button = buttons[key]
		if not button.visible or key == "route":
			continue
		var r := button.get_rect()
		var hot := button.is_hovered() and not button.disabled
		var active: bool = button.get_meta("bright")
		if button.get_meta("primary"):
			if button.disabled:
				draw_rect(r,Color("#34424b"))
			else:
				Kit.steel(self,r,2)
				if hot:
					draw_rect(r.grow(-3),Color("#fff4c62b"))
		elif active or hot:
			draw_rect(r, Color("#ffffff15") if hot else Color("#ebbe6711"))
			if active:
				draw_rect(Rect2(r.position.x+5,r.end.y-2,r.size.x-10,2),GOLD)
		if button.button_pressed:
			draw_rect(r, Color("#00000033"))


func _cars() -> Array:
	return ctrl.get("starter_loadout")


func _car_id(index: int) -> String:
	if index in [ENGINE, REAR_ENGINE]:
		return ctrl.get("starter_loco")
	if index <= PASSENGER:
		return sim.bundle.level.mandatory_start_cars[PASSENGER - index].wagon_id
	return _cars()[index].wagon_id


func _is_task(index: int) -> bool:
	return index > REAR_ENGINE and index <= PASSENGER


func _section() -> Dictionary:
	return sim.bundle[GROUPS[tab]]


func _series_for(item: Dictionary) -> int:
	# Explicit fleet tabs keep their data order; the new electrics use 8..9.
	# Older catalogues without fleet_group retain the original 0..3 numbering.
	if item.has("fleet_group"):
		return int(item.fleet_group)
	if not item.has("prototype"):
		return 0
	return {"steam":1, "diesel":2, "electric":3, "dual":3}[item.propulsion]


func _switch_tab(next: int, group := -1, page := 0, focus := "") -> void:
	preview_car = false
	enlarged = false
	hovered = ""
	tab = next
	if tab == TAB_LOCO:
		series = group
		if not outfitting or selected < 0:
			selected = ENGINE
	else:
		if selected < 0 and not _cars().is_empty():
			selected = 0
			slot = 0
		if tab == TAB_CAR:
			car_group = group
		else:
			gun_group = maxi(0,group)
	part_id = focus
	car_page = maxi(0,page)
	refresh()


func _offer(item: Dictionary) -> Dictionary:
	var current := false
	var price := int(item.cost)
	var candidate := {}
	var reason := ""
	match tab:
		TAB_LOCO:
			current = item.id == _car_id(ENGINE)
			candidate = quote if current else _quote(_cars(),false,item.id)
			price = int(candidate.loco_cost) + (int(candidate.rear_loco_cost) if quote.rear_loco else 0)
		TAB_CAR:
			candidate = _quote(_cars() + [{"wagon_id":item.id,"turrets":[]}])
			if item.role == "supply" and sim.bundle.locos[_car_id(ENGINE)].propulsion not in item.compatible:
				reason = "动力不匹配"
		TAB_GUN:
			current = item.id == _mounted()
			if current:
				candidate = quote
			elif _capacity() < int(item.slots_required):
				reason = "需选 %d 槽车厢" % item.slots_required
			else:
				var cars := _cars().duplicate(true)
				_replace_mount(cars[selected].turrets, item.id)
				candidate = _quote(cars)
	if int(item.unlock_level) > sim.stock_level:
		reason = "%s后解锁" % _unlock_goal(int(item.unlock_level))
	elif reason.is_empty() and not candidate.can_depart:
		if candidate.remaining_budget < 0:
			reason = "还差 $%d" % -candidate.remaining_budget
		elif not candidate.fits_track:
			reason = "超出轨道长度"
		elif candidate.depart_weight > candidate.max_traction_weight:
			reason = "超重 %d" % ceili(candidate.depart_weight - candidate.max_traction_weight)
		else:
			reason = str(candidate.errors[0])
			if reason.contains("无法为"):
				reason = "现有补给车不兼容"
			elif reason.contains("尚未解锁"):
				reason = "编组含未解锁装备"
	return {"price":price,"reason":reason,"available":reason.is_empty(),"current":current,"quote":candidate}


func _cheaper(a: String, b: String) -> bool:
	var left: Dictionary = offers[a]
	var right: Dictionary = offers[b]
	if left.available != right.available:
		return left.available
	if left.price != right.price:
		return left.price < right.price
	return a < b


func _refresh_catalog() -> void:
	offers.clear()
	ranked.clear()
	usable_count = 0
	for item: Dictionary in _section().values():
		if tab == TAB_LOCO and series >= 0 and _series_for(item) != series:
			continue
		if tab == TAB_CAR and (not CAR_ROLES.has(item.role) or (car_group >= 0 and CAR_ROLES[item.role] != car_group)):
			continue
		if tab == TAB_GUN and gun_group > 0 and item.family != families[gun_group]:
			continue
		var offer := _offer(item)
		if offer.available:
			usable_count += 1
		offers[item.id] = offer
		ranked.append(item.id)
	ranked.sort_custom(_cheaper)
	if tab == TAB_GUN:
		gun_count = ranked.size()
	page_count = ceili(float(ranked.size()) / PAGE_SIZE)
	var focus := ranked.find(part_id)
	if focus >= 0:
		car_page = floori(float(focus) / PAGE_SIZE)
	car_page = clampi(car_page,0,page_count-1)
	catalog = ranked.slice(car_page * PAGE_SIZE,(car_page+1) * PAGE_SIZE)
	if not catalog.has(part_id):
		part_id = catalog.front()


# Ten series chips reuse the original 65 px run. On the locomotive tab move the
# legacy pager clear of 电力Ⅱ/Ⅲ; car and turret tabs keep their old pager slots.
func _place_page_buttons() -> void:
	var left := 711.0
	if tab == TAB_LOCO:
		left = 331.0 + SERIES.size() * 65.0 + 12.0
	buttons.prev.position.x = left
	buttons.next.position.x = left + 97.0


func _turn_page(delta: int) -> void:
	var page := car_page + delta
	if page >= 0 and page < page_count:
		_switch_tab(tab,[series,car_group,gun_group][tab],page)


func _toggle_inspect() -> void:
	enlarged = not enlarged
	refresh()


func _select_slot(index: int) -> void:
	slot = index
	_switch_tab(TAB_GUN,-1,0,_mounted())


func _capacity() -> int:
	return 0 if selected < 0 else int(sim.bundle.wagons[_car_id(selected)].turret_slots)


func _mounted() -> String:
	if selected < 0:
		return ""
	var mounts: Array = _cars()[selected].turrets
	for i in mounts.size():
		var id := String(mounts[i])
		if id != "" and i <= slot and slot < i + int(sim.bundle.turrets[id].slots_required):
			return id
	return ""


func _record() -> void:
	ctrl.line.note = ""
	history.append({"loco": _car_id(ENGINE), "cars": _cars().duplicate(true), "index": selected, "slot": slot,
		"rear_loco": ctrl.starter_rear_loco,
		"tab": tab, "group": [series,car_group,gun_group][tab], "page": car_page, "part": part_id})
	if history.size() > 32:
		history.pop_front()


func _undo() -> void:
	if history.is_empty():
		return
	var previous: Dictionary = history.pop_back()
	ctrl.line.note = ""
	ctrl.set("starter_loco", previous.loco)
	ctrl.starter_rear_loco = previous.rear_loco
	ctrl.set("starter_loadout", previous.cars)
	selected = previous.index
	slot = previous.slot
	_switch_tab(previous.tab, previous.group, previous.page)
	if part_id != previous.part:
		part_id = previous.part
		refresh()


func _clear_wagons() -> void:
	_record()
	_cars().clear()
	selected = ENGINE
	slot = 0
	_switch_tab(TAB_CAR, car_group, car_page)


func _freight_example() -> void:
	_record()
	var example: Dictionary = sim.bundle.level.freight_example

	ctrl.set("starter_loadout", example.cars.duplicate(true))
	slot = 0
	_switch_tab(TAB_LOCO)



func _focus_car(index: int) -> void:
	var id := _car_id(index)
	_switch_tab(TAB_CAR,CAR_ROLES[sim.bundle.wagons[id].role],0,id)


func _move_by(delta: int) -> void:
	_move(selected, selected + delta)


func _move(from: int, to: int) -> void:
	if from < 0 or to < 0 or from == to or to >= _cars().size():
		return
	_record()
	var moved: Dictionary = _cars().pop_at(from)
	_cars().insert(to, moved)
	selected = to
	slot = 0
	if _capacity() > 0:
		_switch_tab(TAB_GUN,-1,0,_mounted())
	else:
		_focus_car(selected)


func _remove() -> void:
	if selected < 0:
		return
	_record()
	_cars().remove_at(selected)
	selected = mini(selected, _cars().size() - 1)
	slot = 0
	if selected < 0:
		_switch_tab(TAB_CAR, car_group, car_page)
	else:
		_switch_tab(TAB_CAR)


func _unmount() -> void:
	if _mounted().is_empty():
		return
	_record()
	_set_mount("")
	refresh()


func _set_mount(id: String) -> void:
	slot = _replace_mount(_cars()[selected].turrets,id)


# Run the same slot overlap and refund rules on a preview copy or on the actual car.
func _replace_mount(mounts: Array, id: String) -> int:
	while mounts.size() < _capacity():
		mounts.append("")
	var span := 1 if id.is_empty() else int(sim.bundle.turrets[id].slots_required)
	var start := mini(slot, _capacity() - span)
	for i in mounts.size():
		if mounts[i] != "" and i < start + span and i + int(sim.bundle.turrets[mounts[i]].slots_required) > start:
			mounts[i] = ""
	mounts[start] = id
	return start


func _apply_part() -> void:
	if buttons.apply.disabled:
		return
	preview_car = false
	_record()
	match tab:
		TAB_LOCO:
			ctrl.set("starter_loco", part_id)
			selected = ENGINE
		TAB_CAR:
			_cars().append({"wagon_id": part_id, "turrets": []})
			selected = _cars().size() - 1
			slot = 0
			if _capacity() > 0:
				_switch_tab(TAB_GUN)
		TAB_GUN:
			_set_mount(part_id)
			if slot + 1 < _capacity() and int(sim.bundle.turrets[part_id].slots_required) == 1:
				slot += 1
	ctrl.sound.play_sfx("couple_clank", 0.02)
	set_outfitting(false)
	bay.seek(self,selected)


func _quote(cars: Array, trial := false, loco_id := "") -> Dictionary:
	if loco_id.is_empty():
		loco_id = _car_id(ENGINE)
	var b:=sim.bundle.duplicate()
	b.level=sim.bundle.level.duplicate()
	b.level.carry=0 if trial else ctrl.line.funds()
	if ctrl.line.salt:
		return SaltDepot.fleet_quote(b, loco_id, cars, sim.stock_level, sim.all_stock or trial, ctrl.starter_rear_loco)
	return SimGarageValidator.evaluate_loadout(loco_id, cars, b.level,
		sim.bundle.locos, sim.bundle.wagons, sim.bundle.turrets, sim.stock_level, sim.all_stock or trial, ctrl.starter_rear_loco)


static func _unlock_goal(level: int, compact := false) -> String:
	match level:
		2: return "首关或海津" if compact else "首关签收或海津签收"
		3,4: return "海津首次签收"
	return "尚未开放"


func _drive_preview(item: Dictionary) -> Dictionary:
	var brake := 0.0
	for car: Dictionary in _cars():
		var spec: Dictionary = sim.bundle.wagons[car.wagon_id]
		if spec.get("effect") == "brake":
			brake = maxf(brake, spec.power)
	var tractor := float(quote.max_traction_weight) - float(sim.bundle.locos[_car_id(ENGINE)].max_traction_weight)
	return sim.drive_preview(item, quote.depart_weight, tractor, brake, ctrl.starter_rear_loco)


func _plan_escort() -> Array:
	var spec: Dictionary = sim.bundle.locos[_car_id(ENGINE)]
	var manual: bool = sim.bundle.turrets[spec.builtin_turret_id].control == "manual"
	var main := "turret_flak" if manual else "turret_cannon"
	var second := "turret_flak" if spec.builtin_turret_id == "turret_mg" else "turret_mg"
	# Keep the first armed position and the order of all non-gun vehicles.
	var kept: Array = []
	var at := -1
	for car in _cars():
		if sim.bundle.wagons[car.wagon_id].turret_slots == 0:
			kept.append(car)
		elif at < 0:
			at = kept.size()
	# Keep space for the oil tanker even if the departure alone would be legal.
	for choice in [
		{"wagon_id":"wagon_2slot", "turrets":[main, second]},
		{"wagon_id":"wagon_2slot", "turrets":[main, "turret_mg"]},
		{"wagon_id":"wagon_1slot", "turrets":[main]},
		{"wagon_id":"wagon_1slot", "turrets":["turret_mg"]},
	]:
		var candidate := kept.duplicate()
		candidate.insert(at if at >= 0 else 0, choice)
		var result := _quote(candidate)
		if result.can_depart and result.total_cost <= result.auto_fit_budget and not result.post_pickup_overloaded:
			return candidate
	return []


func _fit_escort() -> void:
	if escort_plan.is_empty():
		return
	_record()
	ctrl.set("starter_loadout", escort_plan)
	_switch_tab(TAB_LOCO)
	ctrl.sound.play_sfx("couple_clank", 0.02)


func _toggle_stock() -> void:
	sim.all_stock = not sim.all_stock
	if mu.active and not _mu_available(): close_mu()
	refresh()


func _change_map() -> void:
	ctrl.grand_map = not ctrl.grand_map
	refresh()


func _refresh_rear_button() -> void:
	var button: Button = buttons.rear_loco
	button.visible = not enlarged
	button.position = Vector2(546,74) if outfitting else Vector2(1004,127)
	var spec: Dictionary = sim.bundle.locos[_car_id(ENGINE)]
	var model := String(spec.name).get_slice(" ", 0)
	var caption := "K    摘下 %s 尾机    +$%d" if quote.rear_loco else "K    加挂 %s 尾机    $%d"
	button.text = caption % [model, quote.rear_loco_cost]
	var base_price := int(spec.get("spare_cost", spec.cost))
	button.tooltip_text = "反向加挂同型机车    $%d × 120%% = $%d\n作战按 K 换端，最高 %d km/h 返回岔道。\n更换主机时尾机同步更换，Ctrl+Z 撤销。" % [base_price,quote.rear_loco_cost,spec.max_speed_kmh]
	_finish("rear_loco", quote.rear_loco)


func refresh() -> void:
	if ctrl.in_garage and sim==ctrl.sim and sim.bundle.locos.get("loco_frog",{}).get("trait","")=="mu":
		sim.bundle.locos.loco_frog=ctrl.line.base_frog.duplicate(true)
	if skills_open or crew_open or briefing:
		return
	if mu.active and _mu_available():
		for button in buttons.values():
			button.hide()
		workshop.hide()
		material.set_shader_parameter("inspection", mu.large)
		mu.refresh(self)
		queue_redraw()
		return
	for key: String in buttons:
		buttons[key].visible = not key.begins_with("duty_") and not key.begins_with("brief_")
	buttons.skills.text = "技能 Lv.%02d" % ctrl.skill_level()
	buttons.skills.tooltip_text = "每级 1 点，最多 30 点。可自由搭配，空余点数不影响发车。"
	var salt: bool = ctrl.line.salt
	var chosen: String = "" if salt else ctrl.planned_pledge
	var block: String = ctrl.pledge_block(chosen)
	var trail := "成就  %d / 24" % ctrl.career.earned.size()
	if not chosen.is_empty():
		trail = ctrl.Agreements.offer(chosen).name if block.is_empty() else "约定暂停"
	if sim.all_stock:
		trail = "试用不计入"
	buttons.career.text = "声望  %d    ·    %s     ›   " % [ctrl.career.score,trail]
	buttons.career.tooltip_text = ("成就与声望  /  G\n"+("本趟可选一份运输约定" if chosen.is_empty() else "已选 "+trail)) if block.is_empty() else block + "，本趟无约发车，不算失约。"
	depart_btn.text = "试用发车" if sim.all_stock else ("无约出发" if not block.is_empty() else "出发")
	var chapter: int = 0 if salt else ctrl.planned_chapter
	buttons.story.text = "经典战役   B" if not chapter else "第 %d 章   B" % chapter
	buttons.story.tooltip_text = "经典战役    选择八章战役或返回主线"
	if chapter:
		if ctrl.chapter_active():
			depart_btn.text = "战役出发" if block.is_empty() else "无约出发"
			if ctrl.planned_order:
				var order: Dictionary = ctrl.Orders.offer(chapter,ctrl.planned_order)
				buttons.story.tooltip_text += "\n%s    %s    +$%d" % [order.client,order.goal,order.cash]
		else:
			buttons.story.text = "战役暂停   B"
			depart_btn.text = "试用发车" if sim.all_stock else "自由出发"
	buttons.all_stock.text = "试用中 ✓" if sim.all_stock else "试用全部"
	if sim.all_stock:
		buttons.all_stock.tooltip_text = "恢复已解锁装备与常规资金，保留当前编组。"
		if salt: buttons.all_stock.tooltip_text += "试用不计战绩与经验，不写续行。"
	else:
		var disclaimer := "试用不计战绩与经验，不写续行。" if salt else "试用不计声望与成就。"
		buttons.all_stock.tooltip_text = "开放所有机车、车厢和炮塔，资金 $%d。%s" % [_quote([],true).budget,disclaimer]
	_finish("all_stock", sim.all_stock)
	buttons.map_mode.text = "01  松川谷地  ⇄" if ctrl.grand_map else "01  鹤原支线  ⇄"
	_finish("map_mode", ctrl.grand_map)
	buttons.map_mode.tooltip_text = "切换地图    松川谷地面积为鹤原支线的 81 倍"
	var sector := ("长途联运" if long_haul else "全线布防" if full_corridor else "西段警戒") if ctrl.grand_map else "敌情 %02d" % (variant + 1)
	buttons.briefing.text = "I 简报  %s · %s" % [SimulationWorld.DIFFICULTIES[difficulty_index].name, sector]
	buttons.briefing.tooltip_text = "查看任务简报，调整难度和敌情编组。"
	if salt:
		buttons.briefing.text = "I 简报  %s · %s" % [sim.bundle.level.routes[ctrl.line.route].label,SimulationWorld.DIFFICULTIES[difficulty_index].name]
		buttons.briefing.tooltip_text = "简报  /  I     选择线路、难度、敌情，查看委托与续行记录。"
		buttons.career.tooltip_text = "成就与声望  /  G     松川运输约定仅在第一关生效。"
	buttons.route.tooltip_text = "J  各站载重    ·    白线为牵引上限，斜纹为超载"
	buttons.leg.text = "01  松川谷地   Q" if salt else ("02  海津军港   Q" if ctrl.line.unlocked() else "02  ·  通关解锁")
	buttons.leg.tooltip_text = "Q  返回行动选择，查看关卡和线路"
	buttons.salt_resume.text = ctrl.line.resume_label() if salt else ""

	for i in 4:
		var key := "salt_route%d" % i
		buttons[key].visible = salt and not outfitting
		if salt:
			var help := Chart.route_help(i,sim.bundle.level.routes[i].label,ctrl.line.history.get(str(i),{}))
			buttons[key].accessibility_name = help.get_slice("\n",0)
			buttons[key].tooltip_text = help
			_finish(key, ctrl.line.route == i)
	quote = _quote(_cars())
	_refresh_catalog()
	depart_btn.disabled = not quote.can_depart
	depart_btn.tooltip_text = "\n".join(quote.errors)
	buttons.undo.disabled = history.is_empty()
	buttons.inspect.text = "返回货架" if enlarged else "放大查看"
	_finish("inspect", enlarged)
	for i in TABS.size():
		_finish("tab%d" % i, tab == i)
	buttons.series_all.visible = tab == TAB_LOCO
	buttons.group_all.visible = tab == TAB_CAR
	_finish("series_all",series < 0)
	_finish("group_all",car_group < 0)
	for i in SERIES.size():
		var key := "series%d" % i
		buttons[key].visible = tab == TAB_LOCO
		_finish(key, series == i)
	for i in CAR_GROUPS.size():
		var key := "group%d" % i
		buttons[key].visible = tab == TAB_CAR
		_finish(key, car_group == i)
	for i in families.size():
		var key := "family%d" % i
		buttons[key].visible = tab == TAB_GUN and not enlarged
		_finish(key,i == gun_group)
	_place_page_buttons()
	buttons.prev.visible = page_count > 1 and not enlarged
	buttons.next.visible = buttons.prev.visible
	buttons.prev.disabled = car_page == 0
	buttons.next.disabled = car_page == page_count - 1
	buttons["clear"].visible = tab != TAB_LOCO
	buttons["clear"].disabled = _cars().is_empty()
	buttons.fit.visible = selected == ENGINE and tab == TAB_LOCO
	buttons.example.visible = sim.bundle.level.has("freight_example") and tab == TAB_LOCO and selected == ENGINE
	if buttons.fit.visible:
		escort_plan = _plan_escort()
		buttons.fit.disabled = escort_plan.is_empty()
	var edit := selected >= 0
	for key in ["back", "front", "remove", "unmount"]:
		buttons[key].visible = edit
	buttons.back.disabled = selected == _cars().size() - 1
	buttons.front.disabled = selected == 0
	buttons.unmount.disabled = _mounted().is_empty()
	for i in 3:
		var key := "slot%d" % i
		buttons[key].visible = i < _capacity()
		_finish(key, i == slot)
	var offer: Dictionary = offers[part_id]
	if tab == TAB_CAR:
		with_wagon = offer.quote
	var action: Button = buttons.apply
	action.disabled = not offer.available or offer.current
	if not offer.available:
		action.text = offer.reason
	elif offer.current:
		action.text = "当前机车" if tab == TAB_LOCO else "已安装"
	else:
		var verb: String = ["换用双机" if quote.rear_loco else "换用机车", "加挂车厢", "安装炮塔" if _mounted().is_empty() else "更换炮塔"][tab]
		action.text = "%s    ·    余 $%d" % [verb,offer.quote.remaining_budget]
	action.tooltip_text = "\n".join(offer.quote.get("errors",[])) if not offer.available else ("" if offer.current else "也可双击列表中的装备")
	_finish("depart")
	buttons.route.accessibility_name = "收起载重详情" if show_load else "查看各站载重"
	buttons.undo.tooltip_text = "撤销上次改装  Z"
	material.set_shader_parameter("inspection", enlarged and not briefing)
	buttons.inspect.position = Vector2(784, 584) if enlarged else Vector2(1166, 327)
	_layout_train()
	_refresh_rear_button()
	for b: Button in buttons.values():
		b.hide()
	workshop.visible = not (outfitting or terminal.visible or bay.menu or show_load)
	if outfitting:
		armory.refresh(self)
	queue_redraw()


func _card(i: int) -> Rect2:
	return Rect2(SHELF.position + Vector2(0,48*i), Vector2(SHELF.size.x,47))

func _stock_id(id: String) -> String:
	if id == "mission_armed_passenger":
		return "guard06"
	if ctrl.line.salt:
		match id:
			"mission_tank_carrier": return "flat37"
			"mission_oil_tank": return "wash03"
	return id


func _wagon_art(id: String) -> String:
	return "wagon_steel" if id == "mission_tank_carrier" else id


func _crop_size(id: String) -> Vector2:
	var crop: Vector2
	if Engines.PARTS.has(id):
		crop = Engines.PARTS[id][1].size
	elif SaltStock.SIDE.has(id):
		crop = SaltStock.SIDE[id].size
	elif WAGON_CROPS.has(id):
		crop = WAGON_CROPS[id].size
	else:
		crop = WagonArt.side_texture(_wagon_art(id)).get_size()
	return crop


func _dimensions(id: String) -> Vector2:
	id = _stock_id(id)
	return ScaleModel.dimensions(id,_crop_size(id))


func _on_rail(id: String, box: Rect2) -> Rect2:
	id = _stock_id(id)
	var src := _crop_size(id)
	var scale_px := minf(box.size.x/src.x,box.size.y/src.y)
	box.position.y += scale_px * ScaleModel.margins(id).y + 0.95
	return box


func _layout_train() -> void:
	train_boxes.clear()
	var order := []
	if quote.rear_loco:
		order.append(REAR_ENGINE)
	for i in range(sim.bundle.level.mandatory_start_cars.size()-1, -1, -1):
		order.append(PASSENGER - i)
	for i in range(_cars().size() - 1, -1, -1):
		order.append(i)
	order.append(ENGINE)
	total_m = 0.0
	for index: int in order:
		var width := _dimensions(_car_id(index)).x
		train_boxes[index] = Rect2(total_m,0,width,0)
		total_m += width
	preview_box = Rect2()
	var preview: bool = preview_car and outfitting and tab == TAB_CAR and not buttons.apply.disabled
	if preview:
		var dims := _dimensions(part_id)
		var insertion: float = train_boxes[PASSENGER].end.x
		preview_box = Rect2(insertion,0,dims.x,dims.y)
		for i: int in order:
			if i > PASSENGER:
				train_boxes[i].position.x += dims.x
		total_m += dims.x
	# Camera offset is measured from the right-hand end, in metres. Preserve
	# its position when changing views, even if an entire train fits in one.
	px_per_m = minf(NEAR_SCALE, FULL_SPAN / total_m) if full_train else NEAR_SCALE
	var focus: Rect2 = train_boxes.get(selected,train_boxes[ENGINE])
	var focus_id := "%d/%s" % [selected, _car_id(selected)] if train_boxes.has(selected) else str(selected)
	if preview:
		focus = preview_box
		focus_id = "preview/" + part_id
	if not full_train and focus_id != last_focus:
		var tail := total_m - focus.position.x
		var head := total_m - focus.end.x
		pan_m = clampf(pan_m, tail - SPAN / px_per_m, head)
	last_focus = focus_id
	pan_m = clampf(pan_m,0,_limit())
	var travel := 0.0 if full_train else pan_m
	var length := total_m * px_per_m
	var x := 640.0 - length * 0.5 + travel * px_per_m - (0.0 if full_train else maxf(length-SPAN,0) * 0.5)
	for index: int in order:
		var b: Rect2 = train_boxes[index]
		train_boxes[index] = Rect2(x+b.position.x*px_per_m,107 if outfitting else 285,b.size.x*px_per_m,177 if outfitting else 221)
	if preview:
		var size_px := preview_box.size * px_per_m
		preview_box = Rect2(x+preview_box.position.x*px_per_m,TRACK_Y-size_px.y,size_px.x,size_px.y)
	workshop.rail_y = TRACK_Y if outfitting else OPEN_TRACK
	workshop.standing_height = ScaleModel.PERSON * px_per_m
	workshop.left = x
	workshop.right = x + length
	if enlarged:
		var dims := Vector2(10,4) if tab == TAB_GUN else _dimensions(part_id)
		var zoom := minf(1030.0/dims.x,275.0/dims.y)
		# Short flatbeds must leave room for a standing worker at the same zoom.
		zoom = minf(zoom,640.0/(dims.x*0.5 + 2.16))
		workshop.rail_y = OPEN_TRACK
		workshop.standing_height = ScaleModel.PERSON * zoom
		workshop.left = 640.0 - dims.x * zoom * 0.5
		workshop.right = 1280.0 - workshop.left
	workshop.queue_redraw()


func _limit() -> float:
	return maxf(0,total_m - SPAN/NEAR_SCALE)


func _camera(m: float, fit := false) -> void:
	pan_m = clampf(m, 0, _limit())
	full_train = fit
	over_car = NO_CAR
	_layout_train()
	queue_redraw()


func _process(delta: float) -> void:
	if drag_car < 0 or full_train or not is_visible_in_tree() or _limit() <= 0:
		return
	var p := get_local_mouse_position()
	if not get_tree().current_scene.left_down:
		drag_car = NO_CAR
		drag_target = -1
		queue_redraw()
		return
	var step := clampf((56.0-p.x)/56.0,0,1) - clampf((p.x-1224)/56.0,0,1)
	if step != 0.0:
		_camera(pan_m + step*delta*31)
		drag_target = maxi(-1,_hit_car(p))


func _hit_car(pos: Vector2) -> int:
	for i in train_boxes:
		if train_boxes[i].has_point(pos):
			return i
	return NO_CAR


func _gui_input(event: InputEvent) -> void:
	if terminal.visible or crew_open or skills_open:
		return
	if briefing:
		if brief_intel and event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_choose_pack(posmod(variant + (-1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1), 8))
			accept_event()
		return
	if not event is InputEventMouse:
		return
	if mu.active and _mu_available():
		mu.mouse(self, event)
		accept_event()
		return
	if outfitting:
		if armory.mouse(self,event):
			accept_event()
	elif bay.mouse(self,event):
		accept_event()


func _text(value: String, x: float, y: float, pixels: int, color := PALE, width := -1.0,
		align := HORIZONTAL_ALIGNMENT_LEFT, strong := false) -> void:
	draw_string(bold if strong else font, Vector2(x, y), value, align, width, pixels, color)


func _insignia(pos: Vector2) -> void:
	for n in 3:
		var wing := 35 - n * 5
		draw_line(pos + Vector2(-wing, -8 + n * 6), pos + Vector2(wing, -8 + n * 6), BLACK, 5)
		draw_line(pos + Vector2(-wing, -9 + n * 6), pos + Vector2(wing, -9 + n * 6), GOLD, 3)
	draw_circle(pos, 21, BLACK, true, -1, true)
	draw_arc(pos, 17, 0, TAU, 44, GOLD, 3, true)
	for spoke in 8:
		draw_line(pos, pos + Vector2.RIGHT.rotated(spoke * PI / 4) * 16, GOLD, 1.7, true)
	draw_circle(pos, 6, GOLD, true, -1, true)
	draw_circle(pos, 3, BLACK, true, -1, true)


func _art_key(id: String) -> String:
	return sim.bundle.turrets[id].get("art_base",id) if sim.bundle.turrets.has(id) else id


func _side(id: String, box: Rect2, tint := Color.WHITE, floor_align := false) -> Rect2:
	id = _stock_id(id)
	if SaltStock.SIDE.has(id):
		var coach := SaltStock.side(self, id, box, tint, floor_align)
		if id == "guard06":
			Turrets.roof(self,id,"turret_mg",coach.position+coach.size*Vector2(.5,.068),coach.size.y*.235,tint)
		return coach
	if Engines.PARTS.has(id):
		var body := Engines.draw(self, id, box, tint, floor_align)
		var seat := body.position + body.size * Engines.seat(id)
		var model: Dictionary = sim.bundle.locos[id]
		var height := minf(body.size.y * 0.34, body.size.x * 11.0 / model.length)
		Turrets.roof(self, id, model.builtin_turret_id, seat, height, tint)
		return body
	if sim.bundle.turrets.has(id):
		return Turrets.draw(self, id if Turrets.PARTS.has(id) else _art_key(id), box, tint, floor_align)
	if not WAGON_CROPS.has(id):
		return WagonArt.draw_side(self, _wagon_art(id), box, tint, floor_align)
	var crop: Rect2 = WAGON_CROPS[id]
	var size_px := crop.size * minf(box.size.x / crop.size.x, box.size.y / crop.size.y)
	var dest := Rect2(box.get_center() - size_px * 0.5, size_px)
	if floor_align:
		dest.position.y = box.end.y - size_px.y
	draw_texture_rect_region(WAGONS, dest, crop, tint)
	return dest


func _draw() -> void:
	if sim == null or quote.is_empty():
		return
	draw_rect(Rect2(-3000, -1800, 7400, 4600), BLACK)
	if skills_open:
		return
	if crew_open:
		crew_board.draw(self)
		return
	draw_rect(Rect2(0,0,1280,720),BASE)
	if briefing:
		briefing_page.draw(self)
		_draw_controls()
		return
	if terminal.visible:
		return
	if mu.active and _mu_available():
		mu.draw(self)
		return
	if outfitting:
		armory.draw(self)
	else:
		bay.draw(self)


func _pickup_limit() -> int:
	var limit := int(sim.bundle.scale.units_and_speed.coupling_max_speed_kmh)
	for car in _cars():
		if car.wagon_id == "wagon_crane":
			return limit + int(sim.bundle.wagons.wagon_crane.power)
	return limit


func _draw_enemy_card(uid: String, x: float, y: float) -> void:
	var item: Dictionary = sim.bundle.enemies[uid]
	draw_line(Vector2(x,y+118),Vector2(x+416,y+118),HAIRLINE)
	var field := Rect2(x + 12, y + 10, 155, 69)
	draw_rect(field,SURFACE)
	var index := int(uid.right(2)) - 1
	var src := Rect2(index % 8 * 480, int(index / 8) * 192, 480, 192)
	var target := Rect2(field.get_center() - Vector2(76, 30), Vector2(152, 60))
	draw_texture_rect_region(ENEMY_PORTRAITS, target, src)
	_text(item.name, x + 182, y + 33, 17 if item.name.length() > 7 else 19, PALE, 147, HORIZONTAL_ALIGNMENT_LEFT, true)
	_text(item.family, x + 320, y + 32, 14, FAINT, 86, HORIZONTAL_ALIGNMENT_RIGHT)
	_text("耐久 %d     装甲 %d%%" % [item.max_hp, roundi(item.armor * 100)], x + 182, y + 65, 15, FAINT)
	_text("+$%d" % item.reward_cash, x + 327, y + 65, 16, GOLD, 79, HORIZONTAL_ALIGNMENT_RIGHT, true)
	_text(item.description, x + 16, y + 104, 15, PALE, 390)


func _wagon_tag(item: Dictionary) -> String:
	if item.get("effect","") == "tractor":
		return "牵引 +%d    ·    功率 +%d kW" % [item.power, item.power * SimulationWorld.Drive.AUX_KW]
	match item.role:
		"supply":
			var types: PackedStringArray = []
			for p in item.compatible:
				types.append(PROPULSION[p])
			return "%s    ·    储备 %s%%" % ["/".join(types), item.capacity]
		"freight":
			return "交付报酬   +$%d" % item.reward
		"bounty":
			return "完好运费   +$%d" % item.reward
		"armor":
			return "%d 个炮位    ·    本车减伤 %d%%" % [item.turret_slots, item.armor]
	return item.notes


func _grounded(id: String, box: Rect2, mirrored := false) -> Rect2:
	box = _on_rail(id,box)
	# Mirror the complete engine, including the factory gun and its reflection.
	var offset := 2.0 * box.get_center().x if mirrored else 0.0
	var facing := -1.0 if mirrored else 1.0
	# A compressed reflection sits behind the wheels in the oil on the floor.
	draw_set_transform(Vector2(offset, box.end.y * 1.25 + 2), 0, Vector2(facing, -0.25))
	_side(id, box, Color(0.58, 0.66, 0.76, 0.23), true)
	draw_set_transform(Vector2(offset, 0), 0, Vector2(facing, 1))
	for i in 4:
		var pad := box.size.x * i * 0.027
		draw_rect(Rect2(box.position.x + pad, box.end.y - 4 + i, box.size.x - 2 * pad, 10 - i * 2), Color("#02050840"))
	var body := _side(id, box, Color.WHITE, true)
	if mirrored:
		draw_set_transform(Vector2.ZERO)
	return body


func _mount_bounds(body: Rect2, spec: Dictionary, mounts: Array) -> Rect2:
	return Turrets.extent(body,Turrets.stations(body,spec,mounts,sim.bundle.turrets))


func _draw_mounts(body: Rect2, spec: Dictionary, mounts: Array, _editing: bool) -> Rect2:
	var seats := Turrets.stations(body,spec,mounts,sim.bundle.turrets)
	Turrets.paint(self,seats)
	return Turrets.extent(body,seats)
