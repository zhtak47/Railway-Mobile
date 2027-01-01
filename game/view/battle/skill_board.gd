extends Control

signal closed

const Catalog := preload("res://sim/train/skill_catalog.gd")
const Kit := preload("res://view/battle/field_kit.gd")
const Icon := preload("res://view/battle/skill_icon.gd")
const DEPOT := preload("res://assets/field/entry_depot.png")
const PAGE := 15
const BASE := Color("#101922")
const SLATE := Color("#1b2a35")
const TEXT := Color("#f5f1de")
const DIM := Color("#a9bdc7")
const GOLD := Kit.AMBER
const READY := Color("#83d9ba")
const ERROR := Color("#ff9277")
const TINT := {"B":Color("#ffd196"), "E":Color("#91d8e8"), "J":Color("#f2cf80"),
	"M":Color("#b2dcaa"), "S":Color("#adc6ff"), "T":Color("#ffbca5")}

var garage
var buttons := {}
var draft: Array = []
var section := "B"
var page := 0
var current := ""
var rows: Array = []
var message := ""
var discard := false
var show_xp := false
var _empty_saved := false


func _ready() -> void:
	hide()
	size = Vector2(1280, 720)
	_button("back", "返回", Rect2(1104, 18, 151, 48), _back)
	_button("xp", "经验来源", Rect2(541, 21, 107, 42), _show_xp)
	var i := 0
	for code: String in Catalog.GROUPS:
		_button(code, "", Rect2(22, 143 + i * 60, 193, 55), _browse.bind(code))
		i += 1
	_button("all", "我的搭配", Rect2(22, 515, 193, 55), _browse.bind("all"))
	for slot in PAGE:
		_button("card%d" % slot, "", Rect2(242 + slot % 5 * 116, 152 + slot / 5 * 141, 114, 130), _inspect.bind(slot))
		buttons["card%d" % slot].focus_entered.connect(_preview.bind(slot))
	_button("prev", "上一页", Rect2(637, 96, 85, 41), _page.bind(0))
	_button("next", "下一页", Rect2(729, 96, 85, 41), _page.bind(1))
	_button("toggle", "", Rect2(855, 515, 375, 54), _toggle)
	i = 0
	for title: String in Catalog.PRESETS:
		_button(title, title, Rect2(111 + i * 165, 606, 155, 51), _preset.bind(title))
		i += 1
	_button("restore", "还原", Rect2(641, 606, 102, 51), _restore)
	_button("clear", "清空", Rect2(754, 606, 102, 51), _clear)
	_button("save", "保存搭配", Rect2(984, 606, 246, 53), _save)


func _button(key: String, title: String, rect: Rect2, action: Callable) -> void:
	var b := Button.new()
	b.position = rect.position
	b.size = rect.size
	b.text = title
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var card := key.begins_with("card")
	b.add_theme_font_override("font", Kit.font(not card))
	b.add_theme_font_size_override("font_size", 20 if key in ["save", "toggle"] else (16 if rect.size.y < 45 else 18))
	var empty := StyleBoxEmpty.new()
	if card:
		empty.content_margin_top = 82
	elif key in Catalog.GROUPS or key == "all":
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		empty.content_margin_left = 44
	for state in ["normal","hover","pressed","hover_pressed","focus","disabled"]:
		b.add_theme_stylebox_override(state, empty)
	b.add_theme_color_override("font_disabled_color", DIM if key == "toggle" else Color("#8094a1"))
	for state in ["mouse_entered","mouse_exited","focus_entered","focus_exited","button_down","button_up"]:
		b.connect(state, queue_redraw)
	b.pressed.connect(action)
	buttons[key] = b
	add_child(b)


func open(host) -> void:
	garage = host
	show()
	show_xp = false
	buttons.xp.text = "经验来源"
	draft = garage.ctrl.skills.picks.duplicate()
	# A short build opens on its first equipped skill, with alternatives in view.
	var first: String = "J01" if draft.is_empty() else draft[0]
	section = first[0] if draft.size() < PAGE else "all"
	page = 0
	_refresh(first)
	message = garage.ctrl.skills.error
	buttons["card%d" % rows.find(current)].grab_focus()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if show_xp:
			_show_xp()
		else:
			_back()
	elif event is InputEventKey and event.pressed:
		if event.ctrl_pressed and event.keycode == KEY_S:
			get_viewport().set_input_as_handled()
			if not event.echo and not buttons.save.disabled:
				_save()
		elif event.keycode == KEY_SPACE and current != "" and buttons["card%d" % rows.find(current)].has_focus():
			get_viewport().set_input_as_handled()
			if not event.echo and not buttons.toggle.disabled:
				_toggle()


func _show_xp() -> void:
	show_xp = not show_xp
	buttons.xp.text = "收起说明" if show_xp else "经验来源"
	queue_redraw()


func _preview(slot: int) -> void:
	if slot < rows.size() and current != rows[slot]:
		_inspect(slot)


func _back() -> void:
	if draft != garage.ctrl.skills.picks and not discard:
		discard = true
		message = "再按一次返回将放弃这次试配。"
		buttons.back.text = "放弃并返回"
		queue_redraw()
		return
	hide()
	closed.emit()


func _browse(code: String) -> void:
	section = code
	page = 0
	_refresh()


func _page(number: int) -> void:
	page = number
	_refresh()
	buttons.card0.grab_focus()


func _inspect(slot: int) -> void:
	_refresh(rows[slot])


func _toggle() -> void:
	var prefer := current
	if current in draft:
		var index := draft.find(current)
		draft.erase(current)
		if section == "all" and draft.size() > page * PAGE:
			prefer = draft[mini(index, draft.size() - 1)]
	elif current != "" and draft.size() < garage.ctrl.skill_level():
		draft.append(current)
	_refresh(prefer)


func _preset(title: String) -> void:
	draft = Catalog.PRESETS[title].slice(0, garage.ctrl.skill_level())
	_browse("all")
	message = "已试配「%s」的前 %d 项，保存后下趟生效。" % [title, draft.size()]


func _restore() -> void:
	draft = garage.ctrl.skills.picks.duplicate()
	_browse("all")
	message = "已还原上次保存的搭配。"


func _clear() -> void:
	draft.clear()
	_browse(section)
	message = "保存后，下趟将不带技能出发。"


func _save() -> void:
	if not garage.ctrl.skills.save_picks(draft.duplicate(), garage.ctrl.roster.xp):
		message = "保存失败，试配仍保留。%s。" % garage.ctrl.skills.error
	else:
		_empty_saved = draft.is_empty()
		_refresh(current)
		message = "已保存 %d 项。下趟生效，续行沿用原搭配。" % draft.size()
	queue_redraw()


func _refresh(prefer := "") -> void:
	message = ""
	discard = false
	buttons.back.text = "返回乘务组" if garage.crew_open else ("返回主菜单" if garage.from_title else "返回整备库")
	var items := Catalog.items()
	var counts := {}
	for code: String in Catalog.GROUPS:
		counts[code] = 0
	for id: String in draft:
		counts[id[0]] += 1
	for code: String in Catalog.GROUPS:
		buttons[code].text = Catalog.GROUPS[code]
		buttons[code].set_meta("count", counts[code])
	buttons.all.set_meta("count", draft.size())
	var previous_page := page
	page = 0 if section != "all" or draft.size() <= PAGE else page
	buttons.prev.visible = section == "all" and draft.size() > PAGE
	buttons.next.visible = buttons.prev.visible
	buttons.prev.disabled = page == 0
	buttons.next.disabled = page == 1
	rows.clear()
	if section == "all":
		rows = draft.slice(page * PAGE, page * PAGE + PAGE)
	else:
		for i in PAGE:
			rows.append("%s%02d" % [section, i + 1])
	for slot in PAGE:
		var b: Button = buttons["card%d" % slot]
		b.visible = slot < rows.size()
		if b.visible:
			b.text = items[rows[slot]][0]
	current = prefer if prefer in rows else ("" if rows.is_empty() else rows[0])
	var equipped := current in draft
	buttons.toggle.visible = current != ""
	buttons.toggle.disabled = not equipped and draft.size() >= garage.ctrl.skill_level()
	buttons.toggle.text = "卸下     退回 1 点" if equipped else ("点数已用完，先卸下一项" if buttons.toggle.disabled else "加入试配     −1 点")
	buttons["clear"].disabled = draft.is_empty()
	buttons.restore.disabled = draft == garage.ctrl.skills.picks
	buttons.save.disabled = buttons.restore.disabled or draft.size() > garage.ctrl.skill_level()
	for key: String in buttons:
		var b: Button = buttons[key]
		if not b.visible:
			continue
		var card := key.begins_with("card")
		var matched_preset := false
		if key in Catalog.PRESETS:
			var ids := _preset_ids(key)
			matched_preset = not ids.is_empty() and draft==ids
			b.text = str(items[ids[0]][0]) if ids.size()==1 else "%s  ·  %d" % [key,ids.size()]
		var selected: bool = key == section or matched_preset or (card and rows[int(key.trim_prefix("card"))] == current)
		var primary: bool = (key == "save" and not b.disabled) or (key == "toggle" and buttons.save.disabled and not b.disabled and not equipped)
		if b.get_meta("selected", not selected) == selected and b.get_meta("primary") == primary:
			continue
		b.set_meta("selected", selected)
		b.set_meta("primary", primary)
		var ink := BASE if primary else (GOLD if selected else TEXT)
		for state in ["font_color","font_hover_color","font_focus_color","font_pressed_color","font_hover_pressed_color"]:
			b.add_theme_color_override(state, ink)
	var focus := get_viewport().gui_get_focus_owner() as Button
	if rows.is_empty():
		buttons.J.grab_focus()
	elif page != previous_page or not focus or focus.disabled or not focus.is_visible_in_tree():
		buttons["card%d" % rows.find(current)].grab_focus()
	queue_redraw()


func _is_saved_empty() -> bool:
	if not garage.ctrl.skills.picks.is_empty():
		return false
	if _empty_saved:
		return true
	var path: Variant = garage.ctrl.skills.get("_path")
	if not path is String:
		return false
	var saved_path: String = path
	return saved_path != "" and FileAccess.file_exists(saved_path)


func _preset_ids(title: String) -> Array:
	return Catalog.PRESETS[title].slice(0, mini(garage.ctrl.skill_level(), Catalog.PRESETS[title].size()))


func _preset_detail(title: String) -> String:
	var ids: Array = _preset_ids(title)
	var shown := PackedStringArray()
	for k in mini(ids.size(), 3):
		shown.append("%s %s" % [ids[k], Catalog.items()[ids[k]][0]])
	if ids.size()==1:
		return "「%s」将用 %s 替换当前试配。" % [title,shown[0]]
	return "替换试配    " + "、".join(shown) + (" 等 %d 项" % ids.size() if ids.size()>shown.size() else "")


func _peek_preset() -> String:
	for title: String in Catalog.PRESETS:
		var b: Button = buttons[title]
		if b.is_hovered() or b.has_focus():
			return title
	return ""


func _label(value: String, x: float, y: float, px: int, color: Color, strong := false) -> void:
	draw_string(Kit.font(strong), Vector2(x, y), value, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)


func _draw() -> void:
	if not is_visible_in_tree():
		return
	draw_texture_rect(DEPOT, Rect2(0, 0, 1280, 720), false)
	draw_rect(Rect2(0, 0, 720, 720), Color(BASE, 0.94))
	draw_polygon(PackedVector2Array([Vector2(720,0), Vector2(1030,0), Vector2(1030,720), Vector2(720,720)]),
		PackedColorArray([Color(BASE,0.94), Color(BASE,0), Color(BASE,0), Color(BASE,0.94)]))
	Kit.gradient(self, Rect2(0, 156, 1280, 207), Color(BASE,0), Color(BASE,0.98))
	draw_rect(Rect2(0, 363, 1280, 357), Color(BASE,0.98))
	_header()
	_label("专业", 35, 123, 16, DIM)
	_label("点数", 172, 123, 16, DIM)
	draw_line(Vector2(44,171), Vector2(44,542), Color("#536879"), 2)
	draw_line(Vector2(227,110), Vector2(227,566), Color("#314350"))
	var title: String = "我的搭配" if section == "all" else Catalog.GROUPS[section]
	_label(title, 260, 125, 22, TEXT, true)
	var caption := "每项 1 点"
	if buttons.prev.visible:
		caption = "第 %d / 2 页" % (page + 1)
	_label(caption, 370, 124, 16, DIM)
	if current.is_empty():
		if not garage.ctrl.skills.error.is_empty():
			_label("技能存档异常", 262, 312, 29, ERROR, true)
			_label("试配仍保留在这里，请检查存档能否写入。", 262, 356, 18, DIM)
		elif draft.is_empty() and draft != garage.ctrl.skills.picks:
			_label("草稿已清空，尚未保存", 262, 312, 29, TEXT, true)
			_label("点「保存搭配」确认清空，也可以还原。", 262, 356, 18, DIM)
		elif draft.is_empty() and _is_saved_empty():
			_label("已保存的是空装", 262, 312, 29, TEXT, true)
			_label("可重新搭配，或保留空余点数直接出发。", 262, 356, 18, DIM)
		else:
			_label("尚有 %d 点可用" % garage.ctrl.skill_level(), 262, 312, 29, TEXT, true)
			_label("从左侧选一个专业，或用下方的推荐组合试配。", 262, 356, 18, DIM)
			_label("保留空余点数也能出发。", 262, 391, 18, DIM)
	else:
		_details()
	if show_xp:
		_experience()
	_footer()
	for key: String in buttons:
		var b: Button = buttons[key]
		if not b.visible:
			continue
		var rect := b.get_rect()
		if key.begins_with("card"):
			_card(rect, rows[int(key.trim_prefix("card"))], b)
			continue
		if key in Catalog.GROUPS or key == "all":
			_profession(rect, b)
		else:
			var tone := GOLD if b.get_meta("primary") else (Color("#3a3830") if b.get_meta("selected") else SLATE)
			if b.disabled:
				tone = Color("#16212a")
			elif b.is_hovered():
				tone = tone.lightened(0.11)
			Kit.tab_plate(self,rect,tone,GOLD if b.get_meta("selected") else Color.TRANSPARENT,8)
		if b.button_pressed:
			draw_rect(rect, Color("#050b103d"))
		if b.has_focus():
			draw_rect(rect.grow(1), TEXT, false, 1.5)


func _header() -> void:
	Kit.beam(self, Rect2(0, 0, 1280, 84))
	_label("战术技能", 30, 55, 31, TEXT, true)
	var level: int = garage.ctrl.skill_level()
	var xp: int = garage.ctrl.skill_xp()
	var start: int = garage.ctrl.skills.threshold(level)
	var next: int = garage.ctrl.skills.threshold(mini(level + 1, 30))
	_label("Lv.%02d" % level, 197, 52, 25, GOLD, true)
	_label("%d XP    满级" % xp if level == 30 else "%d / %d XP    距升级 %d" % [xp, next, next - xp], 286, 39, 16, TEXT)
	draw_rect(Rect2(286, 53, 229, 5), Color("#435561"))
	draw_rect(Rect2(286, 53, 229 * (1.0 if level == 30 else float(xp - start) / (next - start)), 5), GOLD)
	var dirty: bool = draft != garage.ctrl.skills.picks
	var points := level - draft.size()
	var status := "超出 %d 点" % -points if points < 0 else "剩余 %d 点" % points
	_label(status, 695, 40, 20, ERROR if points < 0 else GOLD, true)
	var gained := 0
	for item in draft:
		if item not in garage.ctrl.skills.picks:
			gained += 1
	var removed: int = garage.ctrl.skills.picks.size()-draft.size()+gained
	_label("已投 %d / %d" % [draft.size(),level],847,69,15,TEXT,true)
	if dirty:
		_label("+%d  −%d" % [gained,removed],965,69,15,GOLD,true)
	var problem: bool = not garage.ctrl.skills.error.is_empty()
	var state := ""
	var state_ink := DIM
	if problem:
		state = "存档异常"
		state_ink = ERROR
	elif dirty:
		state = "试配未保存"
		state_ink = GOLD
	elif draft.is_empty():
		if _is_saved_empty():
			state = "已保存 · 空装"
			state_ink = READY
	elif not draft.is_empty():
		state = "搭配已保存"
	if state != "":
		_label(state, 695, 64, 16, state_ink)
	for n in 30:
		var color := Color("#30434f")
		if n < draft.size():
			color = READY if draft[n] in garage.ctrl.skills.picks else GOLD
		elif n < level:
			color = TEXT
		draw_rect(Rect2(847 + 7 * n + 4 * (n / 5), 34, 5, 16), color)


func _experience() -> void:
	draw_rect(Rect2(837, 99, 418, 180), Color("#101922f7"))
	_label("经验来源", 857, 133, 21, GOLD, true)
	_label("每升一级获得 1 点，最高 30 级。", 857, 167, 18, TEXT)
	_label("01　卸客 / 接油 / 签收　各 10 XP", 857, 194, 16, TEXT)
	_label("02　渔浦 / 交清 / 签收　各 10 XP", 857, 218, 16, TEXT)
	_label("联运签收、押运交付各 10 XP    支线订单 +5", 857, 252, 16, TEXT)


func _footer() -> void:
	draw_rect(Rect2(0, 590, 1280, 130), Color("#0b141d"))
	_label("试配", 35, 638, 18, DIM, true)
	var issue: String = garage.ctrl.skills.error
	var note := message if message != "" else issue
	var alert := discard or (not issue.is_empty() and note.contains(issue))
	var peek := _peek_preset()
	if peek!="" and not alert:
		note=_preset_detail(peek)
	elif note.is_empty():
		note = "保存后下趟生效，续行沿用原搭配。" if draft != garage.ctrl.skills.picks else "选择方案会替换当前试配，保存后下趟生效。"
	draw_string(Kit.font(),Vector2(32,694),note,HORIZONTAL_ALIGNMENT_LEFT,802,16,ERROR if alert else DIM)
	_label("方向键预览    空格加卸    Ctrl+S 保存    Esc 返回", 858, 694, 15, DIM)


func _profession(r: Rect2, b: Button) -> void:
	var selected: bool = b.get_meta("selected")
	if selected or b.is_hovered():
		draw_rect(r, Color("#3a3830") if selected else SLATE)
	var p := r.position + Vector2(22, 28)
	var count: int = b.get_meta("count")
	var tone := GOLD if selected else (READY if count > 0 else DIM)
	draw_circle(p, 8, BASE, true, -1.0, true)
	draw_circle(p, 7, tone, false, 2.0, true)
	if selected or count:
		draw_circle(p, 3.5, tone, true, -1.0, true)
	_label("%02d" % count, r.position.x + 156, p.y + 6, 17, tone, true)


func _focus_corners(r: Rect2) -> void:
	for left in [true, false]:
		for top in [true, false]:
			var p := Vector2(r.position.x + (3.0 if left else r.size.x - 3.0), r.position.y + (3.0 if top else r.size.y - 3.0))
			var dx := 1.0 if left else -1.0
			var dy := 1.0 if top else -1.0
			draw_line(p, p + Vector2(dx * 8.0, 0), TEXT, 2, true)
			draw_line(p, p + Vector2(0, dy * 8.0), TEXT, 2, true)


func _card(r: Rect2, id: String, b: Button) -> void:
	var selected: bool = b.get_meta("selected")
	var equipped := id in draft
	var saved: bool = id in garage.ctrl.skills.picks
	var tint: Color = TINT[id[0]]
	var center := r.position + Vector2(57, 48)
	var fill := Color("#37444a") if selected else SLATE
	if b.is_hovered():
		fill = fill.lightened(0.13)
	var edge := GOLD if selected else (READY if equipped else Color("#435763"))
	if selected:
		draw_circle(center, 46, Color(GOLD, 0.11), true, -1, true)
	draw_circle(center, 40, fill, true, -1, true)
	draw_circle(center, 40, edge, false, 2.5 if selected or equipped else 1, true)
	Icon.draw(self, Rect2(center - Vector2(25,25), Vector2(50,50)), id, TEXT if selected else Color("#d1dde4"), tint, fill)
	if b.has_focus():
		_focus_corners(r)
	if equipped or saved:
		# The lower-right corner is reserved for each stencil's identifying mark.
		var badge := center + Vector2(33, -28)
		draw_circle(badge, 14, BASE, true, -1, true)
		draw_circle(badge, 12, READY if saved and equipped else GOLD, true, -1, true)
		if equipped and saved:
			draw_polyline(PackedVector2Array([badge + Vector2(-6, 0), badge + Vector2(-2, 4), badge + Vector2(6, -5)]), BASE, 3, true)
		else:
			draw_line(badge + Vector2(-6,0), badge + Vector2(6,0), BASE, 2.5)
			if equipped:
				draw_line(badge + Vector2(0,-6), badge + Vector2(0,6), BASE, 2.5)


func _hint() -> String:
	var grand: bool = garage.ctrl.grand_map
	if current in ["B04", "E11", "J10"] and (not grand or not garage.full_corridor):
		return "本趟不触发。需全线布防或长途联运。"
	var corridor_only := current.begins_with("E") or current.begins_with("J") or current == "B07"
	if not grand and corridor_only and current not in ["E12", "E13", "J12", "J13"]:
		return "经典战区不触发。请切换至松川谷地。"
	if current in ["B01", "B02", "B03", "B04", "B05", "B06", "B07", "B08"] and garage.quote.bounty_reward == 0:
		return "当前未挂押运车，可在车厢页选装。"
	if current in ["E02","E03"] and garage.difficulty_index == 0:
		return "常规运输下，已免受此限制。"
	return ""


func _details() -> void:
	var item: Array = Catalog.items()[current]
	var saved: bool = current in garage.ctrl.skills.picks
	var status := ""
	if current in draft:
		status = "已配备" if saved else "待加入"
	elif saved:
		status = "待卸下"
	_label("%s    /    %s" % [Catalog.GROUPS[current[0]], current], 855, 316, 17, TEXT, true)
	_label(status, 1170, 316, 18, READY if saved and current in draft else GOLD, true)
	_label(item[0], 853, 360, 32, TEXT, true)
	draw_multiline_string(Kit.font(), Vector2(855, 395), item[1], HORIZONTAL_ALIGNMENT_LEFT, 375, 18, -1, TEXT)
	_label(_hint(), 855, 490, 17, ERROR, true)
