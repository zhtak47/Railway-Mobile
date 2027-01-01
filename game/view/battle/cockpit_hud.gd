class_name CockpitHud
extends CanvasLayer

var ctrl: Node2D
var minimap_open: bool = true
var field_shop_open: bool = false
var _flight: Button
const FLIGHT_LABEL := {"reserved":"机组待命", "inbound":"直升机进场", "hover":"校准落点", "lowering":"正在落车", "outbound":"接妥 · 离场中"}
var _paused_before_shop := false
var _shop_after_stop := false
var _offer_origin := INF
var _field_layer: ColorRect
var _field_content: VBoxContainer
var _field_hint: Label

# Load state machine with 2% hysteresis & 5s overload anti-flicker (per DSH audit)
var load_state: String = "NORMAL"  # NORMAL | CAUTION | CRITICAL | OVERLOAD
var overload_elapsed: float = 0.0
var last_switch_click_ms: int = -1000

# Camera temporary pan state from minimap interaction
var minimap_pan_active: bool = false
var minimap_pan_world: Vector2 = Vector2.ZERO
var minimap_relock_timer: float = 0.0

# UI nodes
var toast_panel: PanelContainer
var toast_label: Label
var dispatch := preload("res://view/battle/grand_dispatch.gd").new()
var alerts := preload("res://view/battle/alert_display.gd").new()
var yard := preload("res://view/battle/yard_indicator.gd").new()
var minimap_band: PanelContainer
var _objectives: Control
var _handoff_btn: _FieldButton
var _load: Control
var minimap_ctrl: Control
var console_root: Control
var pace_button: _FieldButton
var _pause_return_btn: _FieldButton
var console_draw: Control
var coast_btn: _FieldButton
var _repair_btn: _FieldButton
var _tail_btn: _FieldButton
var field_shop_panel: PanelContainer

const Cab := preload("res://view/battle/cab_panel.gd")
const MuField := preload("res://view/battle/mu_field.gd")
const Kit := preload("res://view/battle/field_kit.gd")
const Garage := preload("res://view/battle/garage.gd")
var garage_panel: Garage
var depart_btn: Button

const Receipt := preload("res://view/battle/mission_receipt.gd")
var outcome_panel: ColorRect
var outcome_receipt: Receipt
var outcome_retry: Receipt.Action
var outcome_return: Receipt.Action
var outcome_title: Label
var outcome_desc: Label


func setup(battle_ctrl: Node2D) -> void:
	ctrl = battle_ctrl
	yard.position = Vector2(18, 58)
	yard.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(alerts)
	add_child(yard)
	_build_toast()
	_flight = _add_bevel_btn(self, "", _cancel_flight)
	_flight.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_flight.offset_left = -235
	_flight.offset_right = 235
	_flight.offset_top = 57
	_flight.offset_bottom = 93
	_flight.hide()
	_build_minimap_band()
	_build_cockpit_console()
	pace_button = _add_bevel_btn(self, "F  ×1", ctrl.toggle_fast)
	pace_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	pace_button.offset_left = -108
	pace_button.offset_right = -12
	pace_button.offset_top = -232
	pace_button.offset_bottom = -194
	pace_button.hide()
	# F 的位置始终只切换倍速；暂停中的回库另设按钮，放在暂停提示下方。
	_pause_return_btn = _add_bevel_btn(self, "B  回库改车 · 本趟结束", _pause_return_to_depot)
	_pause_return_btn.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_pause_return_btn.offset_left = -116
	_pause_return_btn.offset_right = 116
	_pause_return_btn.offset_top = 80
	_pause_return_btn.offset_bottom = 114
	_pause_return_btn.tooltip_text = "结束本趟，联运保留续行。"
	_pause_return_btn.hide()
	add_child(dispatch)
	dispatch.setup(ctrl)
	_build_field_shop_drawer()
	_build_garage_modal()
	_build_outcome_modal()


func _pause_return_to_depot() -> void:
	if ctrl.paused_manual and ctrl.sim.phase == "playing" and not field_shop_open and not dispatch.opened:
		ctrl.return_to_depot()


func cab_style() -> String:
	var sim: SimulationWorld = ctrl.sim
	if sim.combat_stats.has("mu_power"):
		return MuField.cab_style(sim)
	return Cab.family(sim.bundle.locos[sim.player.find_loco().catalog_id])


func get_bottom_hud_height() -> float:
	if ctrl != null and bool(ctrl.get("in_garage")):
		return 104.0
	return 186.0 if minimap_open else 104.0


func toggle_minimap() -> void:
	minimap_open = not minimap_open
	if minimap_band != null:
		minimap_band.visible = minimap_open and not bool(ctrl.get("in_garage")) and not outcome_panel.visible


func refresh_all(dt: float) -> void:
	var sim: SimulationWorld = ctrl.get("sim")
	if sim == null:
		return

	if minimap_relock_timer > 0.0:
		minimap_relock_timer = maxf(0.0, minimap_relock_timer - dt)
		if minimap_relock_timer <= 0.0:
			minimap_pan_active = false

	dispatch.refresh()
	alerts.refresh(ctrl)
	toast_panel.visible = toast_label.text != "" and alerts.headline.is_empty() and not dispatch.opened and not field_shop_open
	_step_load_state_machine(sim, dt)

	var is_garage := bool(ctrl.get("in_garage"))
	yard.visible = not is_garage and sim.phase == "playing" and not field_shop_open
	_flight.visible = yard.visible and not sim.air_order.is_empty() and not dispatch.opened
	if _flight.visible:
		var air := sim.air_order
		_flight.disabled = air.stage == "outbound"
		var detail := "已扣 $%d" % air.cost if _flight.disabled else "预留 $%d    点击撤销" % air.cost
		var stage := String(FLIGHT_LABEL[air.stage]) if air.reason == "" else ("请减速" if air.reason == "TOO_FAST" else "等待净空")
		_flight.text = "%s     %.1f s    /    %s" % [stage, sim.AirDelivery.seconds_left(air), detail]
	if yard.visible:
		yard.sim = sim
		yard.queue_redraw()
	# Do not leave the live cash balance or projected payouts behind the receipt.
	console_root.visible = not is_garage and not outcome_panel.visible
	minimap_band.visible = minimap_open and console_root.visible
	pace_button.visible = console_root.visible and not dispatch.opened and not field_shop_open and sim.phase=="playing"
	pace_button.text = "F    ×%d" % ctrl.fast
	pace_button.primary = not ctrl.paused_manual and ctrl.fast==2
	pace_button.disabled = ctrl.paused_manual
	pace_button.offset_top = -get_bottom_hud_height()-46
	pace_button.offset_bottom = -get_bottom_hud_height()-8
	pace_button.tooltip_text = ("暂停中，按 P 继续后可用" if ctrl.paused_manual else "切换行车倍速，进站前请注意限速")
	_pause_return_btn.visible = console_root.visible and ctrl.paused_manual and sim.phase == "playing" and not dispatch.opened and not field_shop_open
	if _pause_return_btn.visible:
		var return_top := 100.0 if _flight.visible else 80.0
		_pause_return_btn.offset_top = return_top
		_pause_return_btn.offset_bottom = return_top + 34.0
	if is_garage or sim.phase != "playing":
		reset_field_shop()
	elif _shop_after_stop:
		if sim.player.target_speed_kmh != 0 or sim.coasting:
			_shop_after_stop = false
		elif is_zero_approx(sim.player.speed_kmh) and not dispatch.opened:
			_open_field_shop()
	elif is_finite(_offer_origin) and not dispatch.opened:
		var distance := sim.player.rear_bumper_u() - _offer_origin
		var wagon: Dictionary = sim.bundle.wagons.wagon_1slot
		if distance > 520.0 or distance < -20.0:
			_offer_origin = INF
		elif distance >= wagon.length + wagon.coupler_gap and absf(sim.player.speed_kmh) <= sim.AirDelivery.SPEED_LIMIT:
			_open_field_shop()

	if minimap_band.visible:
		_objectives.queue_redraw()
		_load.queue_redraw()
		minimap_ctrl.queue_redraw()
	if console_root.visible:
		_handoff_btn.visible = _compact_handoff(sim)
		var multiple:=sim.combat_stats.has("mu_power")
		if (_repair_btn.shortcut_id<0)!=multiple:
			_repair_btn.shortcut_id = -1 if multiple else 1
			_repair_btn.text = "H   分组抢修" if multiple else "增挂 / 抢修 [H]"
			_repair_btn.tooltip_text = "查看各组能源、耐久和抢修额度。" if multiple else "H   停车增挂、抢修或接回留置车辆。"
			_tail_btn.shortcut_id = -1 if multiple else 2
			_tail_btn.text = "E   接挂" if multiple else "甩尾脱离"
			_tail_btn.tooltip_text = "接挂指定任务车。" if multiple else "摘下最后一节车厢。任务车不能摘下。"
		coast_btn.disabled = ctrl.paused_manual or is_zero_approx(sim.player.speed_kmh)
		if coast_btn.emphasis != sim.coasting:
			coast_btn.emphasis = sim.coasting
			coast_btn.text = "恢复 [C]" if sim.coasting else "惰行 [C]"
		console_draw.queue_redraw()


func _step_load_state_machine(sim: SimulationWorld, dt: float) -> void:
	var loco := sim.player.find_loco()
	var max_w := maxf(1.0, float(loco.get("max_traction_weight", 6500.0)))
	var ratio := sim.player.total_weight() / max_w

	match load_state:
		"NORMAL":
			if ratio > 1.00:
				load_state = "OVERLOAD"
			elif ratio > 0.90:
				load_state = "CRITICAL"
			elif ratio > 0.75:
				load_state = "CAUTION"
		"CAUTION":
			if ratio > 1.00:
				load_state = "OVERLOAD"
			elif ratio > 0.90:
				load_state = "CRITICAL"
			elif ratio <= 0.73:
				load_state = "NORMAL"
		"CRITICAL":
			if ratio > 1.00:
				load_state = "OVERLOAD"
			elif ratio <= 0.88:
				load_state = "CAUTION"
		"OVERLOAD":
			if ratio <= 1.0:
				load_state = "CRITICAL" if ratio > 0.88 else ("CAUTION" if ratio > 0.73 else "NORMAL")

	if load_state == "OVERLOAD":
		overload_elapsed += dt
	else:
		overload_elapsed = 0.0


func _get_load_state_color() -> Color:
	var t := float(Time.get_ticks_msec()) * 0.001
	match load_state:
		"NORMAL":
			return Kit.LIME
		"CAUTION":
			return Color("#FFD84D")
		"CRITICAL":
			var on_c := fmod(t, 1.0) < 0.60
			return Color("#FF9A2E") if on_c else Color("#d29254")
		"OVERLOAD":
			if overload_elapsed >= 5.0:
				return Kit.WARNING
			var on_o := fmod(t, 0.40) < 0.24
			return Kit.WARNING if on_o else Color("#ce7860")
	return Kit.LIME


func _build_toast() -> void:
	toast_panel = PanelContainer.new()
	toast_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast_panel.offset_left = -220
	toast_panel.offset_top = 10
	toast_panel.custom_minimum_size = Vector2(440, 34)
	_frame(toast_panel, 7)
	toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_panel.visible = false
	add_child(toast_panel)

	toast_label = _make_label("", 15, Kit.PAPER, true)
	toast_panel.draw.connect(func() -> void:
		toast_panel.draw_rect(Rect2(10,7,3,toast_panel.size.y-14),Kit.GOLD)
	)
	toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_label.max_lines_visible = 2
	toast_label.clip_text = true
	toast_label.size_flags_vertical = Control.SIZE_FILL
	toast_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_panel.add_child(toast_label)


func set_toast_text(txt: String) -> void:
	if toast_label == null:
		return
	var in_depot:bool=ctrl.in_garage and txt!=""
	toast_panel.z_index=1 if in_depot else 0
	toast_panel.position.y=145 if in_depot else 10
	if txt != toast_label.text:
		# Hidden containers haven't assigned the label a width yet. Otherwise
		# its first wrap can measure the entire message as one character per line.
		var full_width := ceilf(Kit.font().get_string_size(txt,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x)+50
		var w := clampf(full_width,300,626)
		var h := 62.0 if full_width>w or txt.contains("\n") else 36.0
		toast_label.size = Vector2(w-14,h-14)
		toast_label.text = txt
		toast_panel.custom_minimum_size = Vector2(w,h)
		toast_panel.size = Vector2(w,h)
		toast_panel.offset_left = -w*0.5
		toast_panel.offset_right = w*0.5
	toast_panel.visible = txt != "" and alerts.headline.is_empty()


func _build_minimap_band() -> void:
	minimap_band = PanelContainer.new()
	minimap_band.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	minimap_band.offset_top = -186
	minimap_band.offset_bottom = -104
	_frame(minimap_band, 4)
	add_child(minimap_band)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 4)
	minimap_band.add_child(hb)
	_objectives = Control.new()
	_objectives.custom_minimum_size.x = 229
	_objectives.draw.connect(_draw_objectives)
	_objectives.gui_input.connect(_order_input)
	hb.add_child(_objectives)
	minimap_ctrl = _PanoramicMinimapControl.new(self)
	minimap_ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(minimap_ctrl)
	_load = Control.new()
	_load.custom_minimum_size.x = 199
	_load.draw.connect(_draw_load)
	hb.add_child(_load)


func _order_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if ctrl.paused_manual or field_shop_open or not ctrl.sim.combat_stats.has("operations"):
		return
	var sim: SimulationWorld = ctrl.sim
	if sim.Valley.ready(sim):
		ctrl.call("_send_cmd", {"action":"couple_manual"})
	elif sim.GrandJobs.can_whistle(sim):
		ctrl.call("_send_cmd", {"action":"job_whistle"})
	else:
		return
	_objectives.accept_event()


func _compact_handoff(sim: SimulationWorld) -> bool:
	return not minimap_open and not ctrl.paused_manual and not field_shop_open and not dispatch.opened and sim.phase=="playing" and sim.Valley.ready(sim)


func _handoff() -> void:
	if _compact_handoff(ctrl.sim):
		ctrl.call("_send_cmd", {"action":"couple_manual"})


func _draw_objectives() -> void:
	var sim: SimulationWorld = ctrl.sim
	var c := _objectives
	Kit.plate(c,Rect2(Vector2.ZERO,c.size),true)
	var stage := 0
	while stage<3 and sim.manifest_state[stage].done:
		stage += 1
	for i in 3:
		var done := bool(sim.manifest_state[i].done)
		var active := i == stage
		var tone := Kit.LIME if done else (Kit.GOLD if active else Kit.MUTED)
		var p := Vector2(23+73*i,22)
		if i<2:
			c.draw_line(p+Vector2(45,0),p+Vector2(58,0),tone if done else Kit.EDGE,2)
		c.draw_circle(p,11,tone,true,-1,true)
		if not active:
			c.draw_circle(p,9.5,Kit.INK,true,-1,true)
		c.draw_string(Kit.font(true),p+Vector2(-10,5),["D","P","F"][i],HORIZONTAL_ALIGNMENT_CENTER,20,14,Kit.INK if active else tone)
		if done:
			c.draw_polyline([p+Vector2(20,0),p+Vector2(25,5),p+Vector2(36,-6)],tone,2,true)
		else:
			c.draw_string(Kit.font(active),p+Vector2(15,5),["卸客","接油","签收"][i],HORIZONTAL_ALIGNMENT_LEFT,30,14,tone)
	var next: String = ["西南折返线   ·   到站卸客","油库 2 道   ≤ %d km/h" % sim.couple_max_kmh,"三峰基地   < 50 km/h","全程签收"][stage]
	var active_order := false
	if sim.combat_stats.has("operations"):
		next = sim.Valley.hint(sim,stage)
		active_order = sim.Valley.ready(sim)
		if not active_order and sim.GrandJobs.can_whistle(sim):
			next = "W  鸣笛交接"
			active_order = true
	c.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if active_order else Control.CURSOR_ARROW
	if active_order:
		Kit.tab_plate(c,Rect2(7,40,215,29),Kit.AMBER,Color.TRANSPARENT,7)
	else:
		c.draw_line(Vector2(12,41),Vector2(216,41),Color("#435058"))
	var fit := 15
	if Kit.font(true).get_string_size(next,HORIZONTAL_ALIGNMENT_LEFT,-1,fit).x > 204.0:
		fit = 13
	if Kit.font(true).get_string_size(next,HORIZONTAL_ALIGNMENT_LEFT,-1,fit).x > 204.0:
		fit = 12
	c.draw_string(Kit.font(true),Vector2(10,61),next,HORIZONTAL_ALIGNMENT_CENTER,209,fit,Kit.INK if active_order else Kit.PAPER)


func _draw_load() -> void:
	var sim: SimulationWorld = ctrl.sim
	var maximum := maxf(float(sim.player.find_loco().max_traction_weight), 1)
	var current := sim.player.total_weight()
	var tone := _get_load_state_color()
	var caption := "载重"
	var percent := mini(99,roundi(current/maximum*100.0))
	if current>maximum:
		caption = "超载  限速 15"
		percent = ceili(current/maximum*100.0)
	elif current==maximum:
		caption = "满载"
		percent = 100
	elif load_state=="CRITICAL":
		caption = "近满"
	Kit.plate(_load, Rect2(Vector2.ZERO, _load.size), true)
	Kit.lamp(_load, Vector2(16,17), 5, tone)
	_load.draw_string(Kit.font(true), Vector2(31,22), caption, HORIZONTAL_ALIGNMENT_LEFT, 111, 14, tone)
	_load.draw_string(Kit.font(true), Vector2(132,22), "%d%%" % percent, HORIZONTAL_ALIGNMENT_RIGHT, 53, 15, tone)
	var ratio := clampf(current/maximum,0,1)
	_load.draw_rect(Rect2(12,31,174,10),Color("#2f4049"))
	_load.draw_rect(Rect2(12,31,roundf(174*ratio),10),tone)
	for t in [0.75,0.90]:
		var x := 12+roundf(t*174)
		_load.draw_rect(Rect2(x-1,30,2,12),Kit.INK)
		_load.draw_rect(Rect2(x-1,29,2,4),Kit.GOLD if t<0.8 else Kit.WARNING)
	var mass := "%d / %d" % [current,maximum]
	var spare := ("超 " if current>maximum else "余 ") + str(roundi(absf(maximum-current)))
	_load.draw_string(Kit.font(),Vector2(11,62),mass,HORIZONTAL_ALIGNMENT_LEFT,104,13,Kit.PAPER)
	_load.draw_string(Kit.font(true),Vector2(112,62),spare,HORIZONTAL_ALIGNMENT_RIGHT,74,13,tone)


func _build_cockpit_console() -> void:
	console_root = Control.new()
	console_root.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	console_root.offset_top = -104
	console_root.offset_bottom = 0
	console_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(console_root)

	console_draw = _CockpitConsoleFace.new(self)
	console_draw.set_anchors_preset(Control.PRESET_FULL_RECT)
	console_root.add_child(console_draw)

	# Collapsing the map also hides the clickable order strip. Use the
	# speed status line while the passenger coach is stopped at its mark.
	_handoff_btn = _add_bevel_btn(console_root, "E    交客", _handoff)
	_handoff_btn.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_handoff_btn.offset_left = 891
	_handoff_btn.offset_right = -153
	_handoff_btn.offset_top = 11
	_handoff_btn.offset_bottom = 42
	_handoff_btn.emphasis = true
	_handoff_btn.add_theme_font_size_override("font_size",16)
	_handoff_btn.hide()

	var top_btns := HBoxContainer.new()
	top_btns.position = Vector2(10, 10)
	top_btns.add_theme_constant_override("separation", 3)
	console_root.add_child(top_btns)
	_add_bevel_btn(top_btns, "小图 [M]", toggle_minimap)
	_repair_btn = _add_bevel_btn(top_btns, "增挂 / 抢修 [H]", _open_field_shop)
	_tail_btn = _add_bevel_btn(top_btns, "甩尾脱离", func() -> void:
		if ctrl.sim.combat_stats.has("mu_power"): _couple_nearby()
		else: ctrl.call("_send_cmd", {"action": "uncouple_tail"}))
	_add_bevel_btn(top_btns, "扳岔 [Q]", func() -> void: ctrl.call("_send_cmd", {"action": "toggle_switch"}))
	_add_bevel_btn(top_btns, "倒车 [R]", func() -> void: ctrl.call("_send_cmd", {"action": "reverse"}))
	coast_btn = _add_bevel_btn(top_btns, "惰行 [C]", func() -> void: ctrl.call("_send_cmd", {"action": "coast"}))
	coast_btn.tooltip_text = "惰行时切断牵引，再按 C 恢复原挡。按 0 制动，空格急停。"
	var tips := ["M   收放线路图。点击图中道岔可改线。", "H   停车增挂、抢修或接回留置车辆。", "摘下最后一节车厢。任务车不能摘下。", "Q   切换前方道岔。", "R   切换行车方向。", coast_btn.tooltip_text]
	for i in top_btns.get_child_count():
		var button: _FieldButton = top_btns.get_child(i)
		button.shortcut_id = i
		button.tooltip_text = tips[i]
		button.custom_minimum_size = Vector2([72,103,78,73,73,72][i],26)


func _build_field_shop_drawer() -> void:
	_field_layer = ColorRect.new()
	_field_layer.color = Color("#100f0aba")
	_field_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_field_layer.visible = false
	add_child(_field_layer)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_field_layer.add_child(center)
	field_shop_panel = PanelContainer.new()
	_frame(field_shop_panel, 24)
	center.add_child(field_shop_panel)
	_field_content = VBoxContainer.new()
	_field_content.add_theme_constant_override("separation", 12)
	field_shop_panel.add_child(_field_content)


func offer_field_wagon(bonus := 0) -> void:
	var sim: SimulationWorld = ctrl.get("sim")
	if sim.combat_stats.has("mu_power"):
		ctrl.call("_show_toast","客车已留站。请前往 P 站二道接油。按 H 查看各组车况。",5.0)
		return
	_offer_origin = sim.player.rear_bumper_u()
	var reward := "，津贴 +$%d" % bonus if bonus else ""
	ctrl.call("_show_toast", "客车已留站%s。前往 P 站二道，途中可按 H 租护送车。" % reward, 6.5)


func _cancel_flight() -> void:
	var sim: SimulationWorld = ctrl.get("sim")
	if sim.phase == "playing" and not sim.air_order.is_empty():
		sim.apply_command({"action":"cancel_field_wagon"})


func close_field_shop() -> void:
	if field_shop_open:
		field_shop_open = false
		_field_layer.visible = false
		ctrl.set("paused_manual", _paused_before_shop)


func reset_field_shop() -> void:
	_offer_origin = INF
	_shop_after_stop = false
	close_field_shop()


func _stop_for_shop() -> void:
	var sim: SimulationWorld = ctrl.get("sim")
	if not field_shop_open or not sim.apply_command({"action":"set_speed_kmh","speed_kmh":0}).ok:
		return
	_shop_after_stop = true
	close_field_shop()
	ctrl.call("_show_toast", "按 P 继续制动。停稳后选择增挂车辆。" if _paused_before_shop else "制动中。停稳后选择增挂车辆，换档取消。", 4.0)


func _couple_nearby() -> void:
	close_field_shop()
	ctrl.call("_send_cmd", {"action":"couple_manual"})


func _open_field_shop() -> void:
	var sim: SimulationWorld = ctrl.get("sim")
	if field_shop_open or sim.phase != "playing" or ctrl.get("in_garage"):
		return
	var at_dropoff := is_finite(_offer_origin)
	_offer_origin = INF
	_shop_after_stop = false
	field_shop_open = true
	dispatch.refresh()
	_paused_before_shop = ctrl.get("paused_manual")
	ctrl.set("paused_manual", true)
	sim.apply_command({"action": "set_firing", "held": false})
	for child in _field_content.get_children():
		child.free()
	var gold := Kit.GOLD
	var header := HBoxContainer.new()
	_field_content.add_child(header)
	var heading := _make_label("西环站补给" if at_dropoff else "战地补给", 24, Kit.PAPER)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(heading)
	var cap := int(sim.player.find_loco().max_traction_weight)
	header.add_child(_make_label("资金  $%d　　 载重  %d / %d　　 车速  %.1f km/h" % [
		sim.available_cash(), sim.player.total_weight(), cap, sim.player.speed_kmh], 16, gold))
	var loads := sim.freight_quote()
	if sim.combat_stats.has("mu_power"):
		heading.text="动车组抢修"
		_mu_shop(sim,loads)
		return
	var summary: PackedStringArray = []
	var supply := sim.supply_remaining()
	if supply > 0.0:
		summary.append("机车储备 %.1f%%" % supply)
	if loads.freight_count:
		summary.append("三峰基地专车 +$%d" % loads.freight_reward)
	if loads.bounty_count + loads.bounty_lost:
		summary.append("预计押运 +$%d" % loads.bounty_reward)
	if not summary.is_empty():
		_field_content.add_child(_make_label("    /    ".join(summary), 15, gold))
	if not loads.orders.is_empty():
		var orders := GridContainer.new()
		orders.columns = 2
		orders.add_theme_constant_override("h_separation", 24)
		_field_content.add_child(orders)
		var states := {"intact":"完好", "damaged":"受损", "destroyed":"报废", "dropped":"已弃单", "missing":"遗失"}
		for order: Dictionary in loads.orders:
			var kind := "专车" if order.role == "freight" else "押运"
			var number := String(order.instance_id).trim_prefix("car_combat_")
			var amount := "+$%d" % order.payout if order.payout > 0 else "$0"
			var text := "%s    %s 号 %s    %s    %s" % [kind, number, order.name, states[order.status], amount]
			var color := Kit.WARNING
			if order.status == "intact":
				color = Kit.LIME
			elif order.status == "damaged":
				color = gold
			var line := _make_label(text, 15, color)
			line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			orders.add_child(line)
	_field_content.add_child(HSeparator.new())
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 22)
	grid.draw.connect(_draw_catalog.bind(grid))
	grid.sort_children.connect(grid.queue_redraw)
	grid.add_theme_constant_override("v_separation", 10)
	_field_content.add_child(grid)
	for caption in ["空运增挂", "N60P 单座炮车", "费用", "可用资金", "牵引余量", "接油后余量", "调令"]:
		grid.add_child(_make_label(caption, 14, gold))
	var fast := absf(sim.player.speed_kmh) > sim.AirDelivery.SPEED_LIMIT
	var options := SimulationWorld.FIELD_TURRETS.duplicate()
	var rental := sim.AirDelivery.escort_quote(sim)
	if rental.ok:
		options.push_front("escort")
	var hint := ""
	for choice: String in options:
		var escort := choice == "escort"
		var tid := "turret_mg" if escort else choice
		var quote := rental if escort else sim.field_wagon_quote(tid)
		if not quote.ok:
			continue
		var preview := Control.new()
		preview.custom_minimum_size = Vector2(110, 44)
		grid.add_child(preview)
		var atlas: SpriteAtlasCache = ctrl.get("atlas")
		for uid in ["wagon_1slot", tid]:
			var sprite := Sprite2D.new()
			sprite.texture = atlas.unit_sheets[uid].body
			sprite.region_enabled = true
			sprite.region_rect = atlas.get_region_rect(uid, 0)
			sprite.position = preview.custom_minimum_size * 0.5
			preview.add_child(sprite)
		grid.add_child(_make_label("护送车 · P 站归还" if escort else sim.bundle.turrets[tid].name, 15, Kit.LIME if escort else Kit.PAPER))
		grid.add_child(_make_label("$%d" % quote.cost, 15, gold))
		var balance := sim.available_cash() - int(quote.cost)
		grid.add_child(_make_label("$%d" % balance, 15, Kit.WARNING if balance < 0 else Kit.LIME))
		for value in [quote.reserve, quote.after_pickup]:
			var color := Kit.WARNING if value < 0 else Kit.LIME
			grid.add_child(_make_label("%+d" % value, 15, color))
		var cmd := {"action": "buy_field_wagon", "wagon_id": "wagon_1slot", "turrets": [tid],
			"quoted_cash": sim.cash, "cost": quote.cost, "escort":escort}
		var issue := sim.AirDelivery.order_problem(sim, quote) if sim.air_order.is_empty() else "ORDER_BUSY"
		var caption: String = {"ORDER_BUSY":"已有订单", "OVERLOAD":"超载", "OIL_RESERVE":"留位接油",
			"NO_CASH":"资金不足", "TOO_FAST":"先减速", "NO_TRACK_ROOM":"列尾受阻",
			"UNSAFE_TRACK":"换处停车", "TAIL_CHANGED":"列尾损毁"}.get(issue, "租至 P 站" if escort else "预约空运")
		var buy := _add_bevel_btn(grid, caption, _buy_field_item.bind(cmd))
		buy.custom_minimum_size = Vector2(96, 32)
		buy.disabled = not issue.is_empty()
		buy.emphasis = escort and not buy.disabled
		if buy.disabled:
			buy.tooltip_text = order_reason(issue)
			if issue in ["NO_TRACK_ROOM","UNSAFE_TRACK","TAIL_CHANGED","ORDER_BUSY"]:
				hint = buy.tooltip_text
	_field_content.add_child(HSeparator.new())
	if hint.is_empty():
		if not sim.manifest_state[0].done:
			hint = "D 站卸客后可租一次护送车，接油时交还。其余车辆须预留接油载重。"
		elif rental.ok:
			hint = "护送车限租一次，P 站接油时自动交还。其余为永久增挂。"
		else:
			hint = "将列尾移出道岔、桥梁和急弯。"
	_field_hint = _make_label(hint, 15, gold)
	_field_content.add_child(_field_hint)
	_field_content.add_child(_make_label("空运限速 12 km/h。约 8 秒后接妥扣款，此前可撤销。接挂轨道上的车辆请靠近并按 E。", 14, Kit.PAPER))
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	_field_content.add_child(actions)
	_add_bevel_btn(actions, "轨道接挂 [E]", _couple_nearby)
	if fast:
		_add_bevel_btn(actions, "停车后增挂", _stop_for_shop).emphasis = true
	var repair_cmd := {"action": "buy_field_repair", "quoted_cash": sim.cash}
	var repair := _add_bevel_btn(actions, "全列抢修  能源 +35%%　 $%d" % sim.field_repair_cost(),
		_buy_field_item.bind(repair_cmd))
	repair.disabled = sim.available_cash() < sim.field_repair_cost()
	if not sim.air_order.is_empty() and sim.air_order.stage != "outbound":
		_add_bevel_btn(actions, "撤销空运", _buy_field_item.bind({"action":"cancel_field_wagon"}))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(spacer)
	var leave := _add_bevel_btn(actions, "返回暂停" if _paused_before_shop else "继续行车", close_field_shop)
	leave.custom_minimum_size = Vector2(158, 40)
	leave.primary = true
	_field_layer.visible = true


# Fixed-length units cannot use the airlift shop. With up to 72 cargo
# modules, show shipment totals and one repair action per group.
func _mu_shop(sim:SimulationWorld, loads:Dictionary) -> void:
	const Stock:=preload("res://sim/train/mu_stock.gd")
	var cost:=sim.field_repair_cost()
	var target:=sim.mu_repair_group()
	var stats:=sim.combat_stats
	_field_content.add_child(_make_label("抢修按组计费，每次可补能 35 个百分点。报废车体无法修复，受损货物保价不回升。",16,Kit.MUTED))
	var grid:=GridContainer.new()
	grid.columns=6
	grid.add_theme_constant_override("h_separation",26)
	grid.add_theme_constant_override("v_separation",12)
	_field_content.add_child(grid)
	for tag in ["车组","能源","牵引","整组耐久","可修点数","抢修调令"]:
		grid.add_child(_make_label(tag,15,Kit.GOLD))
	for k in stats.mu_power.size():
		var unit:Dictionary=stats.mu_power[k]
		var hp:=0
		var max_hp:=0
		for car in sim.player.cars:
			if car.get("mu_group",-1)==k:
				hp+=int(car.hp)
				max_hp+=int(car.max_hp)
		var left:=ceili(stats.mu_repair_left[k])
		var needed:bool=unit.pct<=85.0 or (left>0 and not Stock.targets(sim,k).is_empty())
		var available:=sim.available_cash()>=cost
		grid.add_child(_make_label("%s  %s"%["ABCD"[k],unit.series],17,MuField.COLORS[k]))
		grid.add_child(_make_label(MuField._energy(unit),16,Kit.WARNING if unit.pct<15 else Kit.PAPER))
		grid.add_child(_make_label("%d kW"%unit.kw,16,Kit.PAPER))
		grid.add_child(_make_label("%d / %d"%[hp,max_hp],16,Kit.condition_color(float(hp)/max_hp)))
		grid.add_child(_make_label(str(left),16,Kit.PAPER))
		var group: String = "ABCD"[k]
		var caption: String = "修 %s 组　$%d" % [group,cost] if needed else "无需抢修"
		var repair:=_add_bevel_btn(grid,caption,_repair_mu.bind(k,sim.cash))
		repair.custom_minimum_size=Vector2(119,36)
		repair.disabled=not needed or not available
		repair.emphasis=target==k and not repair.disabled
		if not needed:
			repair.tooltip_text = "%s 组当前无需抢修。" % group
		elif not available:
			repair.tooltip_text = "%s 组抢修需要 $%d，可用资金不足。" % [group,cost]
		else:
			repair.tooltip_text = "从 %s 组付款 $%d。" % [group,cost]
	_field_hint=_make_label("承运与押运预计收入   $%d     ·     固定编组仅外接任务车。"%[loads.freight_reward+loads.bounty_reward],15,Kit.GOLD)
	_field_content.add_child(_field_hint)
	var actions:=HBoxContainer.new()
	actions.add_theme_constant_override("separation",14)
	_field_content.add_child(actions)
	_add_bevel_btn(actions,"轨道接挂 [E]",_couple_nearby)
	var leave:=_add_bevel_btn(actions,"关闭 [H]",close_field_shop)
	leave.custom_minimum_size=Vector2(134,38)
	leave.primary=true
	_field_layer.visible=true


func _repair_mu(k:int,money:int) -> void:
	var sim:SimulationWorld=ctrl.sim
	sim.combat_stats.mu_repair_target=k
	_buy_field_item({"action":"buy_field_repair","quoted_cash":money,"mu_index":k})


func _draw_catalog(grid: GridContainer) -> void:
	Kit.plate(grid, Rect2(-9,-6,grid.size.x+18,grid.size.y+12),true)
	for i in range(grid.columns, grid.get_child_count(), grid.columns):
		var cell := grid.get_child(i) as Control
		grid.draw_line(Vector2(-6,cell.position.y-5),Vector2(grid.size.x+6,cell.position.y-5),Color("#67684f"))
		grid.draw_rect(Rect2(-6,cell.position.y-4,grid.size.x+12,cell.size.y+8),Color("#8c8f5d16") if i % 2 else Color("#00000012"))


func order_reason(reason: String) -> String:
	return {
		"NO_TRACK_ROOM":"列尾空间不足，往前开一段再试。",
		"UNSAFE_TRACK":"列尾移出道岔、急弯或桥面后再试。",
		"TAIL_CHANGED":"列尾已变动，请重新选车。",
		"NO_CASH":"可用资金不足。", "TOO_FAST":"正倒车都要降至 12 km/h 以内。",
		"ORDER_BUSY":"已有直升机在途。", "OIL_RESERVE":"须留足接油牵引余量。",
		"OVERLOAD":"牵引力不足，无法增挂。", "FULL_HP":"全列耐久与能源充足，无需抢修。",
		"ESCORT_CLOSED":"护送车仅在 D 卸客后至 P 接油前可租一次。",
		"USER_CANCEL":"已取消空运。", "CANCELLED":"已取消空运。",
	}.get(reason, "订单已变更，请重新查看。")


func _buy_field_item(cmd: Dictionary) -> void:
	if not field_shop_open:
		return
	var sim: SimulationWorld = ctrl.get("sim")
	var res := sim.apply_command(cmd)
	if not res.ok:
		_field_hint.text = order_reason(res.reason)
		return
	close_field_shop()
	if cmd.action == "buy_field_repair":
		ctrl.get("sound").play_sfx("crossing_bell", 0.03)
		if cmd.has("mu_index"):
			var k:int=cmd.mu_index
			ctrl.call("_show_toast","%s 组抢修完成，能源 %.1f%%，可用资金 $%d。"%["ABCD"[k],sim.combat_stats.mu_power[k].pct,sim.cash],3.0)
		else:
			ctrl.call("_show_toast", "抢修完成，全列耐久已恢复。能源 %.1f%%，可用资金 $%d。" % [sim.fuel_pct, sim.cash], 3.0)
	elif cmd.action == "buy_field_wagon":
		if absf(sim.player.target_speed_kmh) > sim.AirDelivery.SPEED_LIMIT:
			sim.apply_command({"action":"set_speed_kmh","speed_kmh":0})
		var notice := "已预约护送车，P 站接油时交还。" if cmd.get("escort",false) else "已呼叫直升机。"
		notice += "按 P 继续接车。" if _paused_before_shop else "请保持 12 km/h 以内，列尾避开道岔和桥面。"
		ctrl.call("_show_toast", notice, 4.0)


func _build_garage_modal() -> void:
	garage_panel = Garage.new()
	add_child(garage_panel)
	garage_panel.setup(ctrl)
	depart_btn = garage_panel.depart_btn


func refresh_garage_ui() -> void:
	garage_panel.refresh()


func battle_summary() -> String:
	var stats: Dictionary = ctrl.sim.combat_stats
	var losses: PackedStringArray = []
	for id: String in stats.damage_by_car:
		var label := String(stats.name_by_car[id])
		if id.begins_with("car_combat_"):
			label = "%d 号%s" % [int(id.trim_prefix("car_combat_")), label]
		elif id.begins_with("car_field_"):
			label = "增挂 %s" % id.trim_prefix("car_field_")
		losses.append("%s −%d" % [label, roundi(stats.damage_by_car[id])])
	var report := "累计损伤    "
	var line := report
	for loss in losses:
		if Kit.font().get_string_size(line + loss, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x > 915:
			report += "\n"
			line = ""
		report += loss + "     "
		line += loss + "     "
	return report + "全列无损" if losses.is_empty() else report.strip_edges()


func show_outcome(event: Dictionary, note := "") -> void:
	outcome_retry.disabled = ctrl.sim.checkpoints.is_empty()
	outcome_retry.primary = event.type == "MISSION_FAILED" and not outcome_retry.disabled
	outcome_return.primary = not outcome_retry.primary
	var transfer: bool = event.type=="MISSION_WON" and not ctrl.sim.all_stock and ctrl.line.unlocked()
	outcome_return.text = "返回整备库"
	if ctrl.sim.combat_stats.has("story"): outcome_return.text = "返回经典战役"
	elif transfer: outcome_return.text = "回库整备 02   ›"
	elif event.type=="MISSION_FAILED": outcome_return.text = "回库改车"
	outcome_retry.queue_redraw()
	outcome_return.queue_redraw()
	var names := preload("res://view/battle/crew_identity.gd").shift_text(ctrl.sim.crew,ctrl.roster,true)
	var report := battle_summary()
	if not names.is_empty():
		report = "本趟乘务组    " + names + ("    ·    升级从下趟生效" if names.contains("→") else "") + "\n" + report
	outcome_receipt.present(ctrl.sim, event, report, note, ctrl.skill_xp())
	console_root.hide()
	minimap_band.hide()
	outcome_panel.visible = true


func _build_outcome_modal() -> void:
	outcome_panel = ColorRect.new()
	outcome_panel.color = Color("#070f19ad")
	outcome_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outcome_panel.visible = false
	add_child(outcome_panel)
	outcome_receipt = Receipt.new()
	outcome_panel.add_child(outcome_receipt)
	outcome_receipt.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_KEEP_SIZE)
	outcome_title = outcome_receipt.title
	outcome_desc = outcome_receipt.description
	outcome_retry = outcome_receipt.add_action("从检查点重试", func() -> void:
		var sim: SimulationWorld = ctrl.get("sim")
		if not sim.apply_command({"action": "retry_checkpoint"}).ok:
			return
		ctrl.set("paused_manual", false)
		ctrl.fast = 1
		outcome_panel.visible = false
		console_root.show()
		minimap_band.visible = minimap_open
		ctrl.call("_snap_camera_immediately")
	)
	outcome_return = outcome_receipt.add_action("返回整备库", func() -> void:
		if ctrl.sim.phase == "won":
			garage_panel.variant = (ctrl.sim.variant + 1) % 8
		ctrl.set("in_garage", true)
		ctrl.set("paused_manual", false)
		ctrl.sound.set_muted(true)
		ctrl.sound.set_menu_music(true)
		set_toast_text("")
		outcome_panel.visible = false
		garage_panel.visible = true
		refresh_garage_ui()
		if ctrl.sim.combat_stats.has("story"):
			var n: int = ctrl.sim.combat_stats.story.chapter
			ctrl.open_story(false,mini(n+1,ctrl.career.story_next()) if ctrl.sim.phase=="won" else n)
		elif ctrl.sim.phase=="won" and not ctrl.sim.all_stock and ctrl.line.unlocked():
			ctrl.line.select_leg(true)
	)


static func _frame(panel: PanelContainer, pad: int, inset := false) -> void:
	var style := StyleBoxEmpty.new()
	style.set_content_margin_all(pad)
	panel.add_theme_stylebox_override("panel", style)
	panel.draw.connect(func() -> void:
		Kit.plate(panel, Rect2(Vector2.ZERO, panel.size), inset)
	)


static func _make_label(txt: String, sz: int, col: Color, wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_override("font", Kit.font(sz >= 18))
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_color", col)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


class _FieldButton extends Button:
	var shortcut_id := -1
	var emphasis := false
	var primary := false

	func _draw() -> void:
		var pressed_now := is_pressed() and not disabled
		Kit.button(self, Rect2(Vector2.ZERO, size), emphasis or pressed_now, is_hovered(), disabled, primary)
		var label_color := Kit.MUTED if disabled else (Kit.INK if not primary and (emphasis or pressed_now) else Kit.PAPER)
		if shortcut_id >= 0:
			Cab.command(self,shortcut_id,emphasis,label_color,is_hovered() and not disabled)
			return
		var px := get_theme_font_size("font_size")
		var y := roundf(size.y * 0.5 + px * 0.37) + int(pressed_now)
		draw_string(Kit.font(true), Vector2(2,y), text, HORIZONTAL_ALIGNMENT_CENTER, size.x-4, px, label_color)


static func _add_bevel_btn(parent: Node, txt: String, cb: Callable) -> _FieldButton:
	var b := _FieldButton.new()
	b.text = txt
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", Kit.font(true))
	b.add_theme_font_size_override("font_size", 13)
	var style := StyleBoxEmpty.new()
	style.set_content_margin_all(5)
	for state in ["normal","pressed","hover","hover_pressed","disabled"]:
		b.add_theme_stylebox_override(state, style)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


# ===========================================================================
# Inner Control 2: Always-On Panoramic Minimap with Clickable Switches & Red Viewport
# ===========================================================================
class _PanoramicMinimapControl extends Control:
	const Dispatch := preload("res://view/battle/grand_dispatch.gd")
	var hud: CockpitHud
	var down_pos: Vector2 = Vector2.ZERO
	var down_msec: int = 0
	var dragging: bool = false
	var hover_nid: String = ""
	var _rail_graph: SimTrackGraph
	var _route := {}
	var _paper := _PhonePlate.new()

	func _init(h: CockpitHud) -> void:
		hud = h
		mouse_filter = Control.MOUSE_FILTER_STOP
		_paper.setup(self,_draw_paper)

	func _map_tf() -> Dictionary:
		var sim: SimulationWorld = hud.ctrl.get("sim")
		var mw := float(sim.bundle["level"]["map_size"][0])
		var mh := float(sim.bundle["level"]["map_size"][1])
		# The paint, click and drag paths share the padded bounds.
		var rect := Rect2(Vector2(2.0, 2.0), size - Vector2(4.0, 4.0))
		return {
			"rect": rect,
			"sx": rect.size.x / mw,
			"sy": rect.size.y / mh,
			"mw": mw,
			"mh": mh,
		}

	func _world_to_mini(tf: Dictionary, wp: Vector2) -> Vector2:
		var r: Rect2 = tf["rect"]
		return r.position + Vector2(wp.x * float(tf["sx"]), wp.y * float(tf["sy"]))

	func _mini_to_world(tf: Dictionary, mp: Vector2) -> Vector2:
		var r: Rect2 = tf["rect"]
		var rel := mp - r.position
		return Vector2(
			clampf(rel.x / maxf(0.0001, float(tf["sx"])), 0.0, float(tf["mw"])),
			clampf(rel.y / maxf(0.0001, float(tf["sy"])), 0.0, float(tf["mh"]))
		)

	func _find_hit_junction(tf: Dictionary, mp: Vector2) -> String:
		var sim: SimulationWorld = hud.ctrl.get("sim")
		var j_list: Array[Dictionary] = []
		for nid: String in sim.graph.nodes.keys():
			var n: Dictionary = sim.graph.nodes[nid]
			if String(n["type"]) == "junction" and not n.get("return_closed",false):
				j_list.append({"id": nid, "p": _world_to_mini(tf, n["pos"])})

		var best_id := ""
		var best_d := 1e9
		for i in range(j_list.size()):
			var p_i: Vector2 = j_list[i]["p"]
			var eff_r := 9.0
			for j in range(j_list.size()):
				if i == j:
					continue
				var dist_ij := p_i.distance_to(j_list[j]["p"])
				if dist_ij < 20.0:
					eff_r = minf(eff_r, maxf(5.0, dist_ij * 0.5 - 1.0))
			var d := mp.distance_to(p_i)
			if d <= eff_r and d < best_d:
				best_d = d
				best_id = String(j_list[i]["id"])
		return best_id

	func _gui_input(event: InputEvent) -> void:
		var tf := _map_tf()
		if event is InputEventMouseMotion:
			var mm := event as InputEventMouseMotion
			hover_nid = _find_hit_junction(tf, mm.position)
			if mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
				if mm.position.distance_to(down_pos) > 3.5:
					dragging = true
					hud.minimap_pan_active = true
					hud.minimap_pan_world = _mini_to_world(tf, mm.position)
					hud.minimap_relock_timer = 2.2
			queue_redraw()
		elif event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index != MOUSE_BUTTON_LEFT:
				return
			if mb.pressed:
				down_pos = mb.position
				down_msec = Time.get_ticks_msec()
				dragging = false
			else:
				var now_ms := Time.get_ticks_msec()
				if not dragging and mb.position.distance_to(down_pos) <= 3.5:
					var hit_j := _find_hit_junction(tf, mb.position)
					if hit_j != "" and (now_ms - hud.last_switch_click_ms) >= 350:
						hud.last_switch_click_ms = now_ms
						hud.ctrl.call("_send_cmd", {"action": "toggle_switch", "node_id": hit_j})
						queue_redraw()
						return
					# Click empty area -> jump camera inspection for 2.2s
					hud.minimap_pan_active = true
					hud.minimap_pan_world = _mini_to_world(tf, mb.position)
					hud.minimap_relock_timer = 2.2
				dragging = false
				queue_redraw()

	func _draw_paper() -> void:
		var sim: SimulationWorld = hud.ctrl.sim
		var tf := _map_tf()
		var r: Rect2 = tf.rect
		_paper.draw_rect(Rect2(Vector2.ZERO, size), Kit.INK, true)
		var grand := bool(sim.bundle.level.get("grand", false))
		Kit.plate(_paper,r,true)
		for i in 24:
			var x := roundf(r.position.x+i*r.size.x/24)
			_paper.draw_line(Vector2(x,3),Vector2(x,r.end.y-1),Color("#aac8da14"))
		for i in range(1,4):
			var y := roundf(r.position.y+i*r.size.y/4)
			_paper.draw_line(Vector2(2,y),Vector2(r.end.x,y),Color("#aac8da14"))
		var rivers: Array = sim.bundle.level.terrain.get("rivers",[])
		if not grand:
			var stream: Dictionary = sim.bundle.level.terrain.river
			rivers = [{"points":[[stream.top_x,0],[stream.bottom_x,sim.bundle.level.map_size[1]]],"width":stream.width}]
		for river: Dictionary in rivers:
			var water := PackedVector2Array()
			for xy in river.points:
				water.append(_world_to_mini(tf, Vector2(xy[0],xy[1])))
			_paper.draw_polyline(water, Color("#28495b"), river.width * tf.sx, true)
		for eid: String in sim.graph.edges:
			var edge: Dictionary = sim.graph.edges[eid]
			var pts: PackedVector2Array = edge.pts
			var projected := PackedVector2Array()
			var stride := maxi(1, floori(pts.size() / maxf(edge.length * tf.sx, 1.0)))
			for k in range(0, pts.size(), stride if grand else 2):
				projected.append(_world_to_mini(tf, pts[k]))
			if projected[-1] != _world_to_mini(tf, pts[-1]):
				projected.append(_world_to_mini(tf, pts[-1]))
			_paper.draw_polyline(projected, Kit.INK, 3.2, true)
			var active := _route.has(eid)
			_paper.draw_polyline(projected, Kit.GOLD if active else Kit.MUTED, 1.2 if grand and not active else 1.6, true)


	func _draw() -> void:
		var sim: SimulationWorld = hud.ctrl.sim
		var tf := _map_tf()
		var r: Rect2 = tf.rect
		var grand := bool(sim.bundle.level.get("grand", false))
		# Active turnout branch set
		var active_branches: Dictionary = {}
		if grand:
			active_branches = Dispatch.active_edges(sim)
		else:
			for n: Dictionary in sim.graph.nodes.values():
				if n.type == "junction":
					active_branches[n.branches[n.switch_index]] = true
		if _rail_graph != sim.graph or _route != active_branches:
			_rail_graph = sim.graph
			_route = active_branches
			_paper.refresh()

		if grand:
			for job: Dictionary in sim.bundle.level.jobs:
				if sim.combat_stats.get("jobs", {}).get(job.id, {}).get("done", false):
					continue
				var point := _world_to_mini(tf, Vector2(job.pos[0],job.pos[1]))
				draw_circle(point, 3.5, Kit.INK)
				draw_circle(point, 2.6, Dispatch.CYAN)
			var fort := _world_to_mini(tf, sim.graph.nodes.n_fort_buf.pos)
			draw_rect(Rect2(fort-Vector2(6,6), Vector2(12,12)), Kit.PAPER)
			draw_string(Kit.font(true), fort+Vector2(-6,4), "F",HORIZONTAL_ALIGNMENT_CENTER,12,11,Kit.INK)

		# Keep the oil tank on the track and the P badge clear of its marker.
		for z: Dictionary in sim.bundle["level"].get("zones", []):
			if not z.has("edge_id"):
				continue
			var sr: Array = z["s_range"]
			var zp: Vector2 = sim.graph.sample_raw_edge(String(z["edge_id"]), 0.5 * (float(sr[0]) + float(sr[1])))["pos"]
			var mp := _world_to_mini(tf, zp)
			var is_d := String(z["type"]) == "dropoff"
			if grand and not is_d:
				var tank := mp
				mp.x = clampf(mp.x-19,r.position.x+8,r.end.x-8)
				mp.y = clampf(mp.y+12,r.position.y+8,r.end.y-8)
				draw_line(tank,mp,Kit.INK,3,true)
				draw_line(tank,mp,Kit.WARNING,1.3,true)
			draw_rect(Rect2(mp - Vector2(6, 6), Vector2(12, 12)), Kit.GOLD if is_d else Kit.WARNING)
			draw_string(Kit.font(true), mp+Vector2(-6,4), "D" if is_d else "P",HORIZONTAL_ALIGNMENT_CENTER,12,11,Kit.INK)
			draw_rect(Rect2(mp - Vector2(6, 6), Vector2(12, 12)), Kit.INK, false, 1.0)

		for b: Dictionary in sim.bundle["level"].get("bonuses", []):
			if sim.collected_bonuses.has(String(b["id"])):
				continue
			var bp: Vector2 = sim.graph.sample_raw_edge(String(b["edge_id"]), float(b["s"]))["pos"]
			var mp := _world_to_mini(tf, bp)
			draw_rect(Rect2(mp - Vector2(4, 4), Vector2(8, 8)), Color("#7c6754"), true)
			draw_rect(Rect2(mp - Vector2(4, 4), Vector2(8, 8)), Color("#F4ECD8"), false, 1.0)

		# Clickable yellow diamond turnouts
		var ahead_id := sim.find_nearest_unlocked_or_ahead_junction()
		for nid: String in sim.graph.nodes.keys():
			var n: Dictionary = sim.graph.nodes[nid]
			if String(n["type"]) != "junction" or n.get("return_closed",false):
				continue
			var p := _world_to_mini(tf, n["pos"])
			var lck := String(n["locked_by"]) != ""
			var col := Color("#f27159") if lck else (Color("#FFF088") if nid == hover_nid else Color("#F0B832"))
			var rad := 5.2 if nid == ahead_id or nid == hover_nid else (3.0 if grand else 4.0)
			var dia := PackedVector2Array([p + Vector2(0, -rad), p + Vector2(rad, 0), p + Vector2(0, rad), p + Vector2(-rad, 0)])
			draw_colored_polygon(dia, col)
			draw_polyline(PackedVector2Array([dia[0], dia[1], dia[2], dia[3], dia[0]]), Kit.INK, 1.2)

		# Enemies (red), Static Oil Car (amber), Player Train Cars (bright emerald)
		for sc_item in sim.static_consists:
			for c in sc_item.cars:
				draw_circle(_world_to_mini(tf, c["pos"]), 3.5, Color("#F2A632"))
		for en in sim.visible_enemies():
			draw_circle(_world_to_mini(tf, en["pos"]), 3.0, Color("#F03E36"))
		for c in sim.player.cars:
			var cp := _world_to_mini(tf, c["pos"])
			draw_rect(Rect2(cp - Vector2(4.5, 2.5), Vector2(9.0, 5.0)), Kit.LIME, true)
			draw_rect(Rect2(cp - Vector2(4.5, 2.5), Vector2(9.0, 5.0)), Kit.INK, false, 1.0)

		# Live Red Camera Viewport Box (classic Rail of War signature!)
		var cam: Camera2D = hud.ctrl.get("camera")
		if cam != null:
			var vp_sz := get_viewport_rect().size / cam.zoom
			var vis_h := (get_viewport_rect().size.y - hud.get_bottom_hud_height()) / cam.zoom.y
			var cam_world_center := cam.get_screen_center_position()
			var top_left_w := Vector2(cam_world_center.x - vp_sz.x * 0.5, cam_world_center.y - vp_sz.y * 0.5)
			var tl_m := _world_to_mini(tf, top_left_w)
			var br_m := _world_to_mini(tf, top_left_w + Vector2(vp_sz.x, vis_h))
			var vrect := Rect2(tl_m, br_m - tl_m).intersection(r)
			if vrect.size.x > 2.0 and vrect.size.y > 2.0:
				# At full map scale the viewport is narrower than a car marker.
				if grand and vrect.size.y < 8.0:
					vrect = vrect.grow_individual(2,3,2,3).intersection(r)
				draw_rect(vrect, Color(0.95, 0.22, 0.18, 0.95), false, 1.2 if grand else 1.8)

		draw_rect(r, Kit.EDGE, false, 1.5)


# ===========================================================================
# Inner Control 3: Interactive Riveted Cockpit Face (10 Speed Lamps + STOP + Fuel + Consist)
# ===========================================================================
class _CockpitConsoleFace extends Control:
	var hud: CockpitHud
	var stop_pressed_vis: bool = false
	var mu_focus := -1
	var mu_selection := -1
	var mu_cab := ""
	var _panel := _PhonePlate.new()
	var _panel_state := []

	func _init(h: CockpitHud) -> void:
		hud = h
		mouse_filter = Control.MOUSE_FILTER_PASS
		_panel.setup(self,_draw_panel)

	func _draw_panel() -> void:
		var kind := hud.cab_style()
		Kit.steel(_panel,Rect2(0,0,size.x,104))
		Kit.gradient(_panel,Rect2(0,0,size.x,104),Color("#08121928"),Color("#070d136e"))
		Cab.sill(_panel,0,506,kind)
		Cab.sill(_panel,612,size.x,kind)
		Cab.dial(_panel,kind,hud.ctrl.sim.throttle_notches[-1])
		# The lower lip is the coal tray. Bake the clinker into the cached
		# panel instead of scattering new particles every frame.
		if kind == "steam":
			for i in 180:
				var x := (i*691+23) % maxi(int(size.x),1)
				if x>505 and x<706:
					continue
				var y := 103 - ((i*47+i/11) % 5)
				var r := 0.6 + fposmod(i*1.89,1.6)
				_panel.draw_circle(Vector2(x,y),r,Color("#060c0fd9"))
				if i%3==0:
					_panel.draw_line(Vector2(x-1,y-r),Vector2(x+1,y-r),Color("#88909695"),1.0)
		_panel.draw_rect(Rect2(703,9,2,94),Kit.INK)
		_panel.draw_rect(Rect2(705,9,1,94),Kit.EDGE)
		_draw_stop()
		var sim: SimulationWorld = hud.ctrl.sim
		var notches := sim.throttle_notches
		var target := sim.player.throttle_index
		for i in notches.size():
			var point := _lamp_center(i)
			var key := _key_rect(point)
			var active: bool = target == i and not sim.coasting
			var hover := key.has_point(get_local_mouse_position())
			var tone := Kit.WARNING if notches[i] < 0 else (Kit.GOLD if notches[i] == 0 else Kit.LIME)
			Kit.button(_panel, key, false, hover)
			if active:
				_panel.draw_rect(key.grow(-2), Color("#04080aaf"))
				_panel.draw_rect(key.grow(-1), tone, false, 1)
			Kit.lamp(_panel,point+Vector2.UP*8,5,tone if active else Color("#26363d"),active)
			_panel.draw_string(Kit.font(true), Vector2(key.position.x,78), str(roundi(notches[i])), HORIZONTAL_ALIGNMENT_CENTER,key.size.x,16,tone if active or notches[i]<=0 else Kit.PAPER)


	func _get_tooltip(at_position: Vector2) -> String:
		var sim:SimulationWorld=hud.ctrl.sim
		if _stop_rect().has_point(at_position):
			return "空格  急停"
		for i in sim.throttle_notches.size():
			if _key_rect(_lamp_center(i)).has_point(at_position):
				var speed: float = sim.throttle_notches[i]
				if is_zero_approx(speed):
					return "0  回零制动"
				return "%s  %d km/h    ·    D 加挡  A 减挡" % ["倒车" if speed < 0.0 else "前进",roundi(absf(speed))]
		var powers:Array=sim.combat_stats.get("mu_power",[])
		var k:=MuField.group_at(at_position,powers.size())
		if k<0: return ""
		var unit:Dictionary=powers[k]
		return "%s 组  %s    %s    %d kW    抢修余量 %d\n点击查看本组六节，圆点表示最弱车厢的耐久。" % ["ABCD"[k],unit.series,MuField._energy(unit),unit.kw,sim.combat_stats.mu_repair_left[k]]


	func _cab_rect() -> Rect2:
		return Rect2(723,12,154,18)


	func _stop_rect() -> Rect2:
		return Rect2(620.0, 12.0, 78.0, 80.0)

	func _lamp_center(idx: int) -> Vector2:
		var width: float = (size.x - 720.0) / hud.ctrl.sim.throttle_notches.size()
		return Vector2(710.0 + (float(idx) + 0.5) * width, 64.0)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index != MOUSE_BUTTON_LEFT:
				return
			if mb.pressed:
				if _stop_rect().has_point(mb.position):
					stop_pressed_vis = true
					hud.ctrl.call("_send_cmd", {"action": "brake"})
					queue_redraw()
					accept_event()
					return
				var sim: SimulationWorld = hud.ctrl.get("sim")
				var bank:=MuField.group_at(mb.position,sim.combat_stats.get("mu_power",[]).size())
				if bank>=0:
					mu_focus=bank
					queue_redraw()
					accept_event()
					return
				if MuField.SELECT.has_point(mb.position) and sim.combat_stats.get("mu_power",[]).size()>1:
					hud.ctrl.call("key",KEY_U)
					accept_event()
					return
				if _cab_rect().has_point(mb.position) and sim.player.has_rear_loco():
					hud.ctrl.request_cab_change()
					accept_event()
					return
				for i in range(sim.throttle_notches.size()):
					var lc := _lamp_center(i)
					if _key_rect(lc).has_point(mb.position):
						hud.ctrl.call("_send_cmd", {"action": "set_speed_kmh", "speed_kmh": sim.player.cab_sign() * sim.throttle_notches[i]})
						queue_redraw()
						accept_event()
						return
			else:
				if stop_pressed_vis:
					stop_pressed_vis = false
					queue_redraw()

	func _key_rect(center: Vector2) -> Rect2:
		var width := floorf((size.x-720.0) / hud.ctrl.sim.throttle_notches.size()) - 3
		return Rect2(roundf(center.x - width*0.5), 46, width, 37)


	func _draw() -> void:
		var sim: SimulationWorld = hud.ctrl.sim
		if sim == null:
			return
		_draw_consist(sim)
		_draw_speed(sim)
		var hover := -1
		var mouse := get_local_mouse_position()
		if Rect2(Vector2.ZERO, size).has_point(mouse):
			for i in sim.throttle_notches.size():
				if _key_rect(_lamp_center(i)).has_point(mouse):
					hover = i
					break
		var state := [hud.cab_style(),sim.throttle_notches, sim.player.throttle_index, sim.coasting, hover, stop_pressed_vis or Input.is_action_pressed("brake")]
		if state != _panel_state:
			_panel_state = state
			_panel.refresh()
		_draw_drive(sim)


	# The condition strip uses the same side projection as the depot. Spanning
	# guns have slot_index == -1; their longitudinal centre resolves the first slot.
	func _armed_icon(sim: SimulationWorld, car: Dictionary, spec: Dictionary, icon: Rect2, tint: Color) -> void:
		var kit: Dictionary = sim.bundle.turrets
		var mounts := []
		mounts.resize(int(spec.turret_slots))
		mounts.fill("")
		for gun: Dictionary in car.turrets:
			var i := int(gun.slot_index)
			if i < 0:
				var span := int(kit[gun.turret_id].slots_required)
				var step: float = spec.slot_offsets[1] - spec.slot_offsets[0]
				i = roundi((gun.longitudinal_offset-spec.slot_offsets[0])/step - (span-1)*.5)
			mounts[i] = gun.turret_id
		var art := preload("res://view/battle/wagon_art.gd")
		var sheet: Texture2D = Garage.WAGONS if Garage.WAGON_CROPS.has(spec.id) else art.side_texture(spec.id)
		var crop: Rect2 = Garage.WAGON_CROPS.get(spec.id,Rect2(Vector2.ZERO,sheet.get_size()))
		var box := Rect2(Vector2.ZERO,crop.size)
		var seats := Garage.Turrets.stations(box,spec,mounts,kit)
		var bounds := Garage.Turrets.extent(box,seats)
		var scale_px := minf(icon.size.x/bounds.size.x,icon.size.y/bounds.size.y)
		draw_set_transform(icon.get_center()-bounds.get_center()*scale_px,0,Vector2.ONE*scale_px)
		draw_texture_rect_region(sheet,box,crop,tint)
		Garage.Turrets.paint(self,seats,tint)
		draw_set_transform(Vector2.ZERO)


	func _draw_consist(sim: SimulationWorld) -> void:
		const Stock := preload("res://view/battle/salt_stock.gd")
		if sim.combat_stats.has("mu_power"):
			if mu_selection!=sim.combat_stats.mu_repair_target or mu_cab!=sim.combat_stats.mu_cab:
				mu_selection=sim.combat_stats.mu_repair_target
				mu_cab=sim.combat_stats.mu_cab
				mu_focus=-1
			MuField.consist(self,sim,hud.ctrl,mu_focus)
			return
		var loco := sim.player.find_loco()
		Kit.plate(self, Rect2(10,37,486,23), true)
		var energy: String = {"steam":"煤量","diesel":"油量","electric":"电量","dual":"能源"}[sim.bundle.locos[loco.catalog_id].propulsion]
		var fuel := Cab.ink(hud.cab_style()) if sim.fuel_pct >= 25 else Kit.WARNING
		if sim.burn_per_sec < 0.0:
			fuel = Kit.LIME
		draw_string(Kit.font(), Vector2(17,53), energy, HORIZONTAL_ALIGNMENT_LEFT, 32, 12, Kit.MUTED)
		var fill := roundf(clampf(sim.fuel_pct/100,0,1)*90)
		draw_rect(Rect2(49,44,90,8),Color("#31434b"))
		draw_rect(Rect2(49,44,fill,8),fuel)
		draw_rect(Rect2(49,44,fill,2),Color("#ffffff40"))
		for i in range(1,4):
			draw_rect(Rect2(49+roundf(22.5*i),44,1,8),Kit.INK)
		for x in [46,139]:
			Kit.gradient(self,Rect2(x,42,3,12),Kit.PAPER,Cab.METAL)
		var remaining := "<1%" if sim.fuel_pct > 0 and sim.fuel_pct < 1 else "%d%%" % floori(sim.fuel_pct)
		draw_string(Kit.font(true), Vector2(144,53), remaining, HORIZONTAL_ALIGNMENT_RIGHT, 35, 13, fuel)
		var report: Array[String] = []
		if sim.player.cars.any(func(c): return c.role == "supply"):
			report.append("储备 %.1f%%" % sim.supply_remaining())
		var cargo := sim.freight_quote()
		if cargo.freight_count:
			report.append("专车 %d 节 +$%d" % [cargo.freight_count, cargo.freight_reward])
		if cargo.bounty_count:
			report.append("押运 %d 节 +$%d" % [cargo.bounty_count, cargo.bounty_reward])
		var paired := sim.player.has_rear_loco()
		var orders := "   ".join(report) if report else "%d 节车厢    ·    %.0f t" % [sim.player.cars.size() - (2 if paired else 1), sim.train_mass_t()]
		if Kit.font().get_string_size(orders,HORIZONTAL_ALIGNMENT_LEFT,-1,12).x > 303:
			orders = orders.replace(" 节 ","节").replace("   ","  ")
		var count := sim.player.cars.size()
		var cell := 489.0 / maxi(1, count)
		var salt: bool = sim.bundle.level.id == "level_02_salt"
		var target := ""
		var alarm := ""
		if salt and sim.has_method("next_oil"):
			if sim.get("distance") < 1200.0 and not sim.call("done",sim.get("approach")):
				target = Stock.TARGET.get(sim.get("approach"), "")
			if float(hud.ctrl.get("alarm_end")) > sim.sim_time:
				alarm = hud.ctrl.get("alarm_id")
		for i in count:
			var car: Dictionary = sim.player.cars[count - i - 1]
			var x := roundf(10.0 + i * cell)
			var width := floorf(cell-3)
			var box := Rect2(x,62,width,36)
			Kit.plate(self, box, true)
			var hp := clampf(float(car.hp) / maxf(1.0, float(car.max_hp)), 0.0, 1.0)
			var hp_color := Kit.condition_color(hp)
			var display: String = Stock.LABEL.get(car.instance_id,car.name) if salt else car.name
			if paired and car.kind == "loco":
				display = ("后端 " if car.get("faces_back",false) else "前端 ") + car.name.get_slice(" ",0)
			if box.has_point(get_local_mouse_position()):
				orders = "%s    耐久 %d / %d" % [display, car.hp, car.max_hp]
				draw_rect(box, hp_color, false, 1)
			var tint := Color.WHITE if hp > 0 else Color("#865146")
			var id: String = car.catalog_id
			var work: bool = salt and Stock.ROW.has(car.instance_id)
			if not work:
				if id == "mission_tank_carrier": id = "wagon_steel"
			var image_width := minf(73,width-7) if width < 106 else minf(100, width-65)
			var icon := Rect2(x+4,66,image_width,21)
			if width < 106:
				icon.position.x = x + (width-image_width)*0.5
			if id == "mission_armed_passenger":
				var coach := Stock.side(self,"guard06",Rect2(icon.position+Vector2(0,3),icon.size-Vector2(0,3)),tint)
				Garage.Turrets.roof(self,"guard06","turret_mg",coach.position+coach.size*Vector2(.5,.068),coach.size.y*.235,tint)
			elif work:
				Stock.side(self,car.instance_id,icon,tint)
			elif Garage.Engines.PARTS.has(id):
				if car.get("faces_back",false):
					draw_set_transform(Vector2(2.0 * icon.get_center().x,0),0,Vector2(-1,1))
				var loco_box := Rect2(icon.position+Vector2(0,4),icon.size-Vector2(0,4))
				var body := Garage.Engines.draw(self,id,loco_box,tint,false)
				var model: Dictionary = sim.bundle.locos[id]
				var roof := body.position + body.size*Garage.Engines.seat(id)
				Garage.Turrets.roof(self,id,model.builtin_turret_id,roof,minf(body.size.y*.34,body.size.x*11.0/model.length),tint)
				draw_set_transform(Vector2.ZERO)
				if paired and car.get("faces_back", false) == sim.player.rear_cab:
					draw_rect(box.grow(-1),Kit.LIME,false,1.5)
			elif sim.bundle.wagons.has(id) and sim.bundle.wagons[id].turret_slots > 0:
				_armed_icon(sim,car,sim.bundle.wagons[id],icon,tint)
			elif Garage.WAGON_CROPS.has(id):
				var sheet: Texture2D = Garage.WAGONS
				var crop: Rect2 = Garage.WAGON_CROPS[id]
				var wh := crop.size * minf(icon.size.x / crop.size.x, icon.size.y / crop.size.y)
				draw_texture_rect_region(sheet, Rect2(icon.get_center() - wh * 0.5, wh), crop, tint)
			else:
				preload("res://view/battle/wagon_art.gd").draw_side(self, id, icon, tint, false)
			if width >= 106:
				var legend: String = display
				if Kit.font().get_string_size(legend,HORIZONTAL_ALIGNMENT_LEFT,-1,11).x > width-image_width-11:
					legend = legend.get_slice(" ",0)
				draw_string(Kit.font(), Vector2(icon.end.x+3,81), legend, HORIZONTAL_ALIGNMENT_CENTER, width-image_width-11, 11, Kit.PAPER)
			draw_rect(Rect2(x+5,90,width-10,4), Color("#394550"))
			draw_rect(Rect2(x+5,90,(width-10)*hp,4), hp_color)
			if car.instance_id == target:
				draw_rect(box.grow(-1),Kit.GOLD,false,1.6)
				draw_colored_polygon([Vector2(x+3,65),Vector2(x+11,65),Vector2(x+3,73)],Kit.GOLD)
			if car.instance_id == alarm:
				draw_rect(box,Kit.WARNING,false,2.0)
				draw_string(Kit.font(true),Vector2(x+width-11,80),"!",HORIZONTAL_ALIGNMENT_LEFT,-1,16,Kit.WARNING)
		draw_string(Kit.font(), Vector2(184,53), orders, HORIZONTAL_ALIGNMENT_RIGHT, 303, 12, Kit.GOLD if report else Kit.MUTED)


	func _draw_speed(sim: SimulationWorld) -> void:
		Cab.needle(self,sim.player.speed_kmh * sim.player.cab_sign(),hud.cab_style())


	func _draw_stop() -> void:
		var r := _stop_rect()
		var center := r.get_center()
		var is_down := stop_pressed_vis or Input.is_action_pressed("brake")
		_panel.draw_circle(center + Vector2.DOWN,38, Color("#8398a1"), true,-1,true)
		_panel.draw_circle(center,38, Color("#081116"), true,-1,true)
		for i in 14:
			_panel.draw_arc(center,33,TAU*i/14,TAU*(i+0.53)/14,8,Color("#ca933f"),5,true)
		if is_down:
			center.y += 2
		_panel.draw_circle(center + Vector2.DOWN*2,28,Color("#3b0b04"),true,-1,true)
		_panel.draw_circle(center,27,Color("#8f2419"),true,-1,true)
		_panel.draw_circle(center+Vector2.UP*2,24,Color("#a73123" if is_down else "#c04428"),true,-1,true)
		_panel.draw_arc(center,24,PI*1.12,PI*1.84,36,Color("#f39869"),1.6,true)
		_panel.draw_string(Kit.font(true), center+Vector2(-23,4), "急停", HORIZONTAL_ALIGNMENT_CENTER, 46,16,Kit.PAPER)
		_panel.draw_string(Kit.font(true), center+Vector2(-23,17), "STOP", HORIZONTAL_ALIGNMENT_CENTER, 46,10,Kit.PAPER)


	func _draw_drive(sim: SimulationWorld) -> void:
		var v := sim.player.speed_kmh * sim.player.cab_sign()
		var speed := sim.player.target_speed_kmh * sim.player.cab_sign()
		if hud.load_state == "OVERLOAD":
			speed = clampf(speed, -15, 15)
		var mode := "倒车" if v < -0.1 else "行车"
		if is_zero_approx(v) and is_zero_approx(speed):
			mode = "停车"
		if sim.shift_delay > 0 or v * speed < 0:
			mode = "换向"
		elif absf(v) > absf(speed) + 0.1:
			mode = "急停" if sim.emergency_braking else "制动"
		var target := "列车已停稳" if mode == "停车" else "%s   目标 %+d km/h" % [mode,speed]
		if sim.fuel_pct <= 0.0:
			target = "能源耗尽  按 H 抢修" if sim.available_cash() >= sim.field_repair_cost() else "能源耗尽    ·    资金不足"
		elif sim.coasting:
			target = "惰行  按 C 恢复原档"
		elif mode == "停车" and sim.combat_stats.has("operations") and sim.player.find_loco().edge_id == "e_start":
			target = "按 D 起步  ·  点选时速"
		var paused: bool = hud.ctrl.paused_manual
		if paused:
			target = "暂停    按 P 继续"
		var start := 714
		var kind := hud.cab_style()
		var loco := sim.player.find_loco()
		var spec: Dictionary = sim.bundle.locos[loco.catalog_id]
		var badge := "%s   %s" % [spec.name.get_slice(" ",0), "双动力" if spec.propulsion=="dual" else Cab.NAMES[kind]]
		var status := ""
		var burn := ""
		var brake := "空格急停"
		var mode_tone := Kit.GOLD if paused or mode != "行车" else Kit.PAPER
		if hud.load_state == "OVERLOAD":
			status = "超载   限速 15 km/h"
			mode_tone = Kit.WARNING
		elif not hud.minimap_open:
			status = "牵引余量   %+d" % roundi(float(loco.max_traction_weight)-sim.player.total_weight())
		if absf(v) > 0.1:
			var urgent: bool = sim.emergency_braking or sim.Valley.coach_plan(sim).get("urgent", false)
			brake = "%s约 %d u" % ["空格急停" if urgent else "0 回零", ceili(sim.stopping_distance_u(urgent))]
		if sim.burn_per_sec < 0.0:
			burn = "制动回收中"
		if paused or sim.fuel_pct <= 15.0:
			burn = "%s  %.3f%%/秒" % ["回收" if sim.burn_per_sec < 0 else "耗能",absf(sim.burn_per_sec)]
		if paused:
			badge = "%s  ·  击毁 %d" % [SimulationWorld.DIFFICULTIES[sim.difficulty_index].name,sim.combat_stats.kills]
			if not status:
				status = "车队 Lv.%02d   %d XP   %d 项" % [hud.ctrl.skill_level(),hud.ctrl.skill_xp(),sim.skill_ids.size()]
		elif sim.fuel_pct<=15 and not status:
			status = "%.0f / %.0f kW" % [sim.power_kw,sim.rated_power_kw()]
		if not sim.skill_ids.is_empty() and (paused or sim.sim_time - sim.skill_state.get("at",-10.0) < 4.0):
			var last: String = sim.skill_state.get("last","")
			if last:
				burn = last.left(14)
			if sim.skill_state.get("voucher",false) and not status:
				status = "整备券 ×1    按 H"
		if not paused and hud.ctrl.skill_update_until > sim.sim_time:
			if not status:
				status = hud.ctrl.skill_update
			if hud.ctrl.duty_update:
				burn = hud.ctrl.duty_update
		if not paused and sim.combat_stats.has("mu_power"):
			var alert: String = sim.combat_stats.mu_warning
			if hud.load_state == "OVERLOAD": alert = "超载"
			status = "%s%s限速 %d km/h" % [alert,"  " if alert else "",sim.combat_stats.mu_speed_limit]
		var middle := size.x-start-330
		var has_detail := not status.is_empty() or not burn.is_empty()
		Kit.plate(self,Rect2(start,9,size.x-start-10,35),true)
		draw_rect(Rect2(start+4,13,3,27),Cab.ink(kind))
		if sim.player.has_rear_loco() and not paused:
			var cab := _cab_rect()
			var nameplate := "后端" if sim.player.rear_cab else "前端"
			var direction := "◀" if sim.player.rear_cab else "▶"
			Kit.button(self,cab,sim.player.rear_cab,cab.has_point(get_local_mouse_position()))
			var command := "%s %s %s   K 换端" % [direction,spec.name.get_slice(" ",0),nameplate]
			if sim.combat_stats.has("mu_power"): command = MuField.cab_button(sim)
			draw_string(Kit.font(true),Vector2(cab.position.x,26),command,HORIZONTAL_ALIGNMENT_CENTER,cab.size.x,13,Kit.INK if sim.player.rear_cab else Kit.GOLD)
		else:
			draw_string(Kit.font(true),Vector2(start+13,23 if has_detail else 32),badge,HORIZONTAL_ALIGNMENT_LEFT,163,13 if has_detail else 16,Cab.ink(kind))
		var handoff := hud._handoff_btn != null and hud._handoff_btn.visible
		if not handoff:
			draw_string(Kit.font(true),Vector2(start+177,23 if has_detail else 32),target,HORIZONTAL_ALIGNMENT_CENTER,middle,15 if has_detail else 17,Kit.WARNING if sim.fuel_pct<=0.0 else mode_tone)
		draw_string(Kit.font(true),Vector2(size.x-158,23),"可用  $%d" % sim.available_cash(),HORIZONTAL_ALIGNMENT_RIGHT,137,14,Kit.GOLD)
		if has_detail:
			draw_string(Kit.font(),Vector2(start+13,39),status,HORIZONTAL_ALIGNMENT_LEFT,163,13,hud._get_load_state_color() if hud.load_state=="OVERLOAD" else Kit.MUTED)
			if not handoff:
				draw_string(Kit.font(),Vector2(start+177,39),burn,HORIZONTAL_ALIGNMENT_CENTER,middle,13,Kit.LIME if sim.burn_per_sec<0 else Kit.MUTED)
		draw_string(Kit.font(true),Vector2(size.x-158,39),brake,HORIZONTAL_ALIGNMENT_RIGHT,137,13,Kit.WARNING if sim.emergency_braking and absf(v)>0.1 else Kit.PAPER)


		var notches := sim.throttle_notches
		var needle := _lamp_center(0).x
		var velocity := clampf(v, notches.front(), notches.back())
		for i in notches.size():
			var point := _lamp_center(i)
			if i > 0 and velocity >= notches[i-1] and velocity <= notches[i]:
				var frac := inverse_lerp(notches[i-1],notches[i],velocity)
				needle = lerpf(_lamp_center(i-1).x,point.x,frac)
		var first := _lamp_center(0).x
		var last := _lamp_center(notches.size()-1).x
		draw_rect(Rect2(first-4,88,last-first+8,6),Color("#718591"))
		draw_rect(Rect2(first-4,87,last-first+8,6),Kit.INK)
		for i in notches.size():
			var x := _lamp_center(i).x
			draw_line(Vector2(x,86),Vector2(x,94),Kit.MUTED,1.5)
		draw_colored_polygon(PackedVector2Array([Vector2(needle,84),Vector2(needle-7,97),Vector2(needle+7,97)]), Kit.GOLD)

# Rasterize the existing static draw list only on the original invalidations.
# Dynamic indicators and pointer handling stay in the parent Control.
class _PhonePlate extends Node2D:
	var layer := SubViewport.new()
	var panel: Control
	var card := Sprite2D.new()

	func setup(host: Control, painter: Callable) -> void:
		panel = host
		layer.disable_3d = true
		layer.transparent_bg = true
		layer.render_target_update_mode = SubViewport.UPDATE_DISABLED
		layer.gui_disable_input = true
		host.add_child(layer)
		layer.add_child(self)
		card.texture = layer.get_texture()
		card.centered = false
		card.show_behind_parent = true
		card.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var ink := CanvasItemMaterial.new()
		ink.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
		card.material = ink
		host.add_child(card)
		draw.connect(func() -> void:
			if panel.is_visible_in_tree() and panel.size.x > 0.0: painter.call()
		)
		host.resized.connect(refresh)
		host.visibility_changed.connect(refresh)

	func refresh() -> void:
		if not panel.is_visible_in_tree() or panel.size.x <= 0.0 or panel.size.y <= 0.0: return
		var dims := Vector2i(panel.size.ceil())
		if layer.size != dims: layer.size = dims
		queue_redraw()
		layer.render_target_update_mode = SubViewport.UPDATE_ONCE

