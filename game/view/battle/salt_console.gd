extends CockpitHud

## 盐滩独立驾驶台的薄装配层。
## 只保留首关 _CockpitConsoleFace（速度表、红急停、车组耐久、有符号档位），
## 再叠加盐滩命令带；不使用 super.setup()，因此不生成车库、道岔桌或弹层。
const ConsoleKit := preload("res://view/battle/field_kit.gd")

const CONSOLE_HEIGHT := 104.0
const COMMAND_Y := 8.0
const COMMAND_HEIGHT := 26.0
const COMMAND_SEPARATION := 3

var _mounted := false
var _cmd_bar: HBoxContainer
var _cmd_buttons: Dictionary = {}
var _cmd_blocked: Dictionary = {}


func _init() -> void:
	# CockpitHud 的字段初始化器会裸 new 三个 Control；本类不走 setup()，
	# 它们不会进树，必须立即释放，不能留作不可见的孤儿节点。
	_release_base_orphans()


func _release_base_orphans() -> void:
	for orphan in [dispatch, alerts, yard]:
		if orphan != null and is_instance_valid(orphan):
			if orphan.get_parent() != null:
				orphan.get_parent().remove_child(orphan)
			orphan.free()
	dispatch = null
	alerts = null
	yard = null


func mount(controller) -> void:
	if controller == null:
		return
	ctrl = controller
	_release_base_orphans()
	layer = 71
	field_shop_open = false
	minimap_open = _read_mini_open()
	var current_mode = ctrl.get("mode")
	if current_mode != null:
		visible = String(current_mode) == "drive"
	if _mounted:
		_sync_commands()
		return
	_mounted = true
	_build_console()
	_sync_commands()


func refresh_salt(dt: float) -> void:
	if not _mounted or ctrl == null:
		return
	var sim: SimulationWorld = ctrl.get("sim")
	if sim == null:
		return
	# 控制器拥有 mini_open；同步给首关脸用于“收图后显示牵引余量”，不反向改控制器。
	minimap_open = _read_mini_open()
	var active: bool = sim.phase == "playing" and not bool(ctrl.get("paused_manual"))
	_step_load_state_machine(sim, dt if active else 0.0)
	_sync_commands(sim)
	if console_draw != null:
		console_draw.queue_redraw()


func _read_mini_open() -> bool:
	if ctrl == null:
		return true
	var value = ctrl.get("mini_open")
	return true if value == null else bool(value)


func _build_console() -> void:
	console_root = Control.new()
	console_root.name = "SaltConsole104"
	console_root.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	console_root.offset_left = 0.0
	console_root.offset_right = 0.0
	console_root.offset_top = -CONSOLE_HEIGHT
	console_root.offset_bottom = 0.0
	console_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(console_root)

	# 首关真部件：不是复制绘制。点击仍经 _send_cmd 走 BattleController。
	console_draw = CockpitHud._CockpitConsoleFace.new(self)
	console_draw.name = "CockpitConsoleFace"
	console_draw.set_anchors_preset(Control.PRESET_FULL_RECT)
	console_root.add_child(console_draw)

	_cmd_bar = HBoxContainer.new()
	_cmd_bar.name = "SaltCommandBand"
	_cmd_bar.position = Vector2(10.0, COMMAND_Y)
	_cmd_bar.add_theme_constant_override("separation", COMMAND_SEPARATION)
	_cmd_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	console_root.add_child(_cmd_bar)
	# 宽度与 104px 底栏的左半区对齐；只占 y=8..34，不盖住车厢格与档灯。
	var spec := [
		[KEY_M, "M 小图", 68.0],
		[KEY_H, "H 抢修", 124.0],
		[KEY_E, "E 交接", 72.0],
		[KEY_Q, "Q 扳岔", 68.0],
		[KEY_R, "R 倒车", 68.0],
		[KEY_C, "C 惰行", 68.0],
	]
	for item in spec:
		var key := int(item[0])
		var button: _FieldButton = _add_bevel_btn(_cmd_bar, String(item[1]), _press_command.bind(key))
		button.name = "Cmd%s" % OS.get_keycode_string(key)
		button.shortcut_id = -1
		button.custom_minimum_size = Vector2(float(item[2]), COMMAND_HEIGHT)
		button.focus_mode = Control.FOCUS_NONE
		_cmd_buttons[key] = button
	coast_btn = _cmd_buttons[KEY_C]
	_cmd_bar.reset_size()


func _press_command(key: int) -> void:
	if ctrl == null:
		return
	# 满修/缺钱/冷却时按钮为灰且二次守卫，避免误扣款；键盘仍交给控制器解释。
	if bool(_cmd_blocked.get(key, false)):
		return
	ctrl.key(key)


func _sync_commands(sim_override = null) -> void:
	if _cmd_buttons.is_empty() or ctrl == null:
		return
	var sim: SimulationWorld = sim_override if sim_override != null else ctrl.get("sim")
	if sim == null:
		return
	var player = sim.player
	var paused: bool = bool(ctrl.get("paused_manual"))
	var playing: bool = sim.phase == "playing"
	var speed := absf(float(player.speed_kmh))

	# --- H：与 salt_expedition._repair_not_needed / apply_command 的真实顺序一致。
	var needed := _repair_needed(sim)
	var price := int(sim.field_repair_cost())
	var wait := float(sim.repair_wait())
	var available := int(sim.available_cash())
	var h_text := ""
	var h_tip := ""
	var h_disabled := false
	var h_primary := false
	var saving := "试用不存档" if ctrl.trial else "抢修后自动保存"
	if not needed:
		h_text = "H 无需抢修"
		h_tip = "全列完好且能源高于 85%%，无需抢修。每次抢修 $%d。" % price
		h_disabled = true
	elif wait > 0.0:
		h_text = "H 整备 %d秒 $%d" % [ceili(wait), price]
		h_tip = "抢修班正在整备，还需 %d 秒；期间不扣款，H 已禁用。" % ceili(wait)
		h_disabled = true
	elif available < price:
		h_text = "H 还差 $%d" % (price-available)
		h_tip = "需要 $%d，可用 $%d；资金不足，未扣款。" % [price, available]
		h_disabled = true
	else:
		h_text = ("再按 H  $%d" if ctrl.armed_repair() else "H 抢修 $%d") % price
		h_tip = ("再按确认" if ctrl.armed_repair() else ("立即抢修" if ctrl.paid_once or price==0 else "首次需按两次")) + "。花费 $%d，修复全列，能源最多补充 35 个百分点。%s。" % [price,saving]
		h_primary = not paused and playing
	if sim.combat_stats.has("mu_power"):
		var k := sim.mu_repair_group()
		var group := "ABCD"[k]+" 组"
		if h_primary:
			h_text = ("再按 H  %s $%d" if ctrl.armed_repair() else "H 修 %s $%d") % [group,price]
			h_tip = "%s花费 $%d，%s最多修复 %d 点，补能最多 35 个百分点。%s。" % ["首次按两次 H，" if not ctrl.paid_once and price>0 else "",price,group,sim.combat_stats.mu_repair_left[k],saving]
		elif not needed:
			h_text = "H %s 无需抢修" % group
			h_tip = "%s无需补能，当前无可修复项目。" % group
		elif available<price and wait<=0:
			h_text = "H %s 差 $%d" % [group,price-available]
		if sim.combat_stats.mu_power.size()>1:
			h_tip += " U 选择抢修组，不扣款。"
	_cmd_blocked[KEY_H] = h_disabled or paused or not playing
	var critical:=false
	for car in sim.player.cars:
		if car.hp>0 and car.hp<=car.max_hp*ConsoleKit.CRITICAL_HP:
			critical=true
			break
	_set_button(_cmd_buttons[KEY_H], h_text, 124.0, h_disabled or not h_primary, h_primary and (critical or ctrl.armed_repair() or ctrl.alarm_end>sim.sim_time or sim.fuel_pct<15.0), h_tip)

	# 交接按钮与车厢对位、旧车次兼容判定共用同一入口。
	var station_ready: bool = sim.station_ready()
	var e_ready := station_ready and playing and not paused
	_cmd_blocked[KEY_E] = not e_ready
	_set_button(_cmd_buttons[KEY_E], "E 交接", 72.0, not e_ready, e_ready,
		"让指定车的中心进入站台标记，停稳按 E。" if sim.dispatch.get("operations",false) else "车站内减速至 15 km/h 以下按 E。")

	_cmd_blocked[KEY_M] = paused
	_set_button(_cmd_buttons[KEY_M], "M 小图", 68.0, paused, false,
		"收放港区小图带；小图上的线路可点开 Tab 全图。")
	var yard: bool = ctrl.yard_active()
	var hold_q: bool = yard and (not ctrl.ready_to_reverse() or sim.done("21") or sim.done("24"))
	var hold_r: bool = (yard and not ctrl.ready_to_reverse()) or (sim.shunting_nine() and (speed>0.01 or sim.collected_bonuses.has("09")))
	_cmd_blocked[KEY_Q] = paused or hold_q
	var nine:bool=sim.can_take_nine() and not sim.shunting_nine() and not sim.collected_bonuses.has("09")
	_set_button(_cmd_buttons[KEY_Q], "Q 对道" if nine else "Q 扳岔", 68.0, paused or hold_q, nine,
		"选 09 并停车，停稳按 R 倒入。" if nine else "切换前方道岔，整列清岔后可改道。")
	_cmd_blocked[KEY_R] = paused or hold_r
	_set_button(_cmd_buttons[KEY_R], "R 倒接" if yard else ("R 倒入" if sim.shunting_nine() else "R 倒车"), 68.0, paused or hold_r, (yard or sim.shunting_nine()) and not hold_r,
		"换向/倒车。龙浦接罐：牵出清岔后按 R 倒接，装车完成再按 G 牵出。")

	var coasting: bool = bool(sim.coasting)
	var c_text := "C 恢复" if coasting else "C 惰行"
	_cmd_blocked[KEY_C] = paused
	_set_button(_cmd_buttons[KEY_C], c_text, 68.0, paused, coasting,
		"惰行时切断牵引，再按 C 恢复原档；0 档制动，空格急停。")


func _repair_needed(sim: SimulationWorld) -> bool:
	if sim.combat_stats.has("mu_power"):
		return sim.mu_repair_needed()
	for car in sim.player.cars:
		if String(car.get("role", "")) == "bounty" and float(car.get("hp", 0.0)) <= 0.0:
			continue
		if float(car.get("hp", 0.0)) < float(car.get("max_hp", 0.0)):
			return true
	return float(sim.fuel_pct) <= 85.0


func _set_button(button: _FieldButton, text: String, width: float, disabled: bool, emphasis: bool, tip: String) -> void:
	if button.text != text:
		button.text = text
	button.disabled = disabled
	button.emphasis = emphasis
	button.primary = emphasis and text.contains("H ") and not disabled
	if button.tooltip_text != tip:
		button.tooltip_text = tip
	var px := 13
	while px > 10 and ConsoleKit.font(true).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > width - 9.0:
		px -= 1
	if button.get_theme_font_size("font_size") != px:
		button.add_theme_font_size_override("font_size", px)
	button.queue_redraw()
