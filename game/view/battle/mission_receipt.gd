extends Control

# Settlement has already been posted by SimulationWorld. These views never pay it.
const Kit := preload("res://view/battle/field_kit.gd")
const Depot := preload("res://assets/field/entry_depot.png")
const WagonArt := preload("res://view/battle/wagon_art.gd")
const Skills := preload("res://sim/train/skill_record.gd")
const CareerArt := preload("res://view/battle/career_art.gd")
const Agreements := preload("res://sim/mission/transport_agreements.gd")
const BASE := Color("#101922")
const SLATE := Color("#1b2a35")
const RULE := Color("#314451")
const PALE := Color("#f5f1de")
const FAINT := Color("#a9bdc7")
const GOLD := Color("#f2cf80")
const GREEN := Color("#83d9ba")
const RED := Color("#ff9277")
const STATUS := {"intact":"完好", "damaged":"受损", "dropped":"已摘车", "destroyed":"已毁", "missing":"缺失"}
const Chapters := preload("res://sim/mission/story_chapters.gd")
const Orders := preload("res://sim/mission/side_orders.gd")
const Portrait := preload("res://view/battle/crew_board.gd")
const Captains := preload("res://view/battle/crew_identity.gd").NAMES
const PAGES := ["概览", "收入明细", "行车记录", "声望与成就", "战役回音"]
const AWARD_ROW := 108
enum { OVERVIEW, INCOME, JOURNAL, CAREER, STORY }

var title := Label.new()
var description := Label.new()
var actions := HBoxContainer.new()
var tabs: Array[Button] = []
var page := OVERVIEW
var income := 0
var sources := {}
var _orders := Control.new()
var _scroll := ScrollContainer.new()
var _damage_scroll := ScrollContainer.new()
var _awards_scroll := ScrollContainer.new()
var _awards := Control.new()
var _career := {}
var _sim: SimulationWorld
var _report: Dictionary
var _won: bool
var _note: String
var _crew_xp := -1


class Action extends Button:
	var primary := false:
		set(value):
			primary = value
			_skin()

	func _init(caption: String, callback: Callable) -> void:
		text = caption
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		custom_minimum_size = Vector2(172,44)
		add_theme_font_override("font", Kit.font(true))
		add_theme_font_size_override("font_size", 17)
		pressed.connect(callback)
		_skin()

	func _skin() -> void:
		for state in ["normal","hover","pressed","hover_pressed","disabled"]:
			var box := StyleBoxFlat.new()
			box.bg_color = GOLD if primary else RULE
			if state == "hover":
				box.bg_color = box.bg_color.lightened(0.13)
			elif state != "normal":
				box.bg_color = box.bg_color.darkened(0.22)
			add_theme_stylebox_override(state, box)
		for key in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
			add_theme_color_override(key, BASE if primary else PALE)
		add_theme_color_override("font_disabled_color", FAINT)


func _init() -> void:
	size = Vector2(864,510)
	_place(title, Rect2(143, 9, 375, 45))
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", Kit.font(true))
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", PALE)
	for i in PAGES.size():
		var tab := Button.new()
		tab.text = PAGES[i]
		tab.add_theme_font_override("font", Kit.font(true))
		tab.add_theme_font_size_override("font_size",17)
		tab.add_theme_color_override("font_hover_color",PALE)
		tab.add_theme_color_override("font_pressed_color",GOLD)
		tab.add_theme_color_override("font_focus_color",PALE)
		tab.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for state in ["normal","hover","pressed","hover_pressed","focus"]:
			tab.add_theme_stylebox_override(state,StyleBoxEmpty.new())
		tab.pressed.connect(_select.bind(i))
		for signal_ref in [tab.mouse_entered,tab.mouse_exited,tab.focus_entered,tab.focus_exited]:
			signal_ref.connect(queue_redraw)
		_place(tab,Rect2(548 if i==STORY else 24+i*122,62,146 if i == CAREER else 116,42))
		tabs.append(tab)
	_place(_scroll, Rect2(318,165,519,170))
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.add_child(_orders)
	_orders.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_orders.draw.connect(_draw_orders)
	_place(_damage_scroll, Rect2(30,354,806,72))
	_damage_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_damage_scroll.add_child(description)
	description.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.add_theme_font_override("font", Kit.font())
	description.add_theme_font_size_override("font_size", 16)
	description.add_theme_color_override("font_color", PALE)
	_place(_awards_scroll, Rect2(319,161,517,AWARD_ROW*2))
	_awards_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_awards_scroll.add_child(_awards)
	_awards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_awards.draw.connect(_draw_awards)
	_place(actions, Rect2(461,453,374,44))
	actions.add_theme_constant_override("separation", 12)
	actions.alignment = BoxContainer.ALIGNMENT_END


func _place(node: Control, box: Rect2) -> void:
	node.position = box.position
	node.size = box.size
	add_child(node)


func add_action(caption: String, callback: Callable) -> Action:
	var b := Action.new(caption,callback)
	actions.add_child(b)
	return b


func present(sim: SimulationWorld, event: Dictionary, summary: String, note := "", crew_xp := -1) -> void:
	_crew_xp = crew_xp
	_sim = sim
	_won = event.type == "MISSION_WON"
	_report = event if _won else sim.freight_quote()
	_note = note if _won else String(event.get("reason", "列车失去行动能力。"))
	title.text = "松川谷地" if sim.bundle.level.get("grand", false) else "鹤原支线"
	description.text = summary
	_tally()
	_damage_scroll.scroll_vertical = 0
	_scroll.scroll_vertical = 0
	_orders.custom_minimum_size.y = _report.orders.size() * 44
	_orders.queue_redraw()
	_career = event.get("career",{}) if _won else {}
	var awards: Array = _career.get("unlocked",[])
	_awards_scroll.scroll_vertical = 0
	_awards.custom_minimum_size.y = maxi(2,ceili(awards.size()/4.0)) * AWARD_ROW
	_awards.queue_redraw()
	tabs[CAREER].text = PAGES[CAREER] + ("  +%d" % awards.size() if not awards.is_empty() else "")
	tabs[CAREER].accessibility_description = _career_summary()
	tabs[STORY].visible = _career.has("story")
	if tabs[STORY].visible:
		tabs[STORY].text = "柳津来电" if _career.story.postscript else "战役回音"
		tabs[STORY].accessibility_description = "%s，获得 %d 星" % [Chapters.chapter(_career.story.chapter).title,_career.story.stars]
		var st: Dictionary = sim.combat_stats.get("story",{})
		if st.has("order"):
			tabs[STORY].accessibility_description += "，" + Orders.hint(st)
	_select(OVERVIEW)


func _tally() -> void:
	var stats := _sim.combat_stats
	var freight := int(_report.freight_reward) if _won else 0
	var bounty := int(_report.bounty_reward) if _won else 0
	income = int(stats.cash_earned) + freight + bounty
	var jobs := int(stats.get("job_cash",0))
	var escort := int(stats.get("operations",{}).get("bonus",0))
	var rest := int(stats.cash_earned) - jobs - escort
	if stats.has("account"):
		var a: Dictionary = stats.account
		# Contracts are included in job_cash. Surcharges and insurance are
		# already in the wagon payouts. The residual is other skill / crew pay.
		rest -= a.combat + a.supplies + a.passengers + a.rebates
		sources = {"战斗奖励":a.combat,"沿线补给":a.supplies,"客运补贴":a.passengers,
			"支线订单":jobs,"乘务组与技能":rest,"空运返款":a.rebates}
	else:
		sources = {"支线订单":jobs,"其他沿途收入":rest}
	var st: Dictionary = stats.get("story",{})
	if st.has("order") and st.order.paid:
		var job := Orders.offer(st.chapter,st.order.kind)
		sources["支线订单"] -= job.cash
		sources["沿线委托" if st.order.kind=="favor" else "战地赏金"] = job.cash
	if escort > 0:
		sources["稳罐护送"] = escort
	sources["专车运费"] = freight
	sources["押运结算"] = bounty
	tabs[0].accessibility_description = ("任务完成" if _won else "任务失败") + "，本趟收入 " + _money(income)
	var items := PackedStringArray()
	for key in sources:
		items.append("%s %s" % [key,_money(sources[key])])
	tabs[1].accessibility_description = "，".join(items)


func _select(index: int) -> void:
	page = index
	_scroll.visible = page == INCOME and not _report.orders.is_empty()
	_damage_scroll.visible = page == JOURNAL
	_awards_scroll.visible = page == CAREER and _career.get("state") == "posted" and not _career.unlocked.is_empty()
	for i in tabs.size():
		tabs[i].add_theme_color_override("font_color",GOLD if i==page else FAINT)
	queue_redraw()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not (event is InputEventKey or event is InputEventJoypadButton):
		return
	if event.is_action_pressed("ui_cancel"):
		_select(OVERVIEW)
		tabs[0].grab_focus()
	elif event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right"):
		_select(posmod(page + (1 if event.is_action_pressed("ui_right") else -1),tabs.size() if tabs[STORY].visible else STORY))
		tabs[page].grab_focus()
	elif event.is_action_pressed("ui_up",true) or event.is_action_pressed("ui_down",true):
		var scroller := _awards_scroll if page == CAREER else (_scroll if page == INCOME else _damage_scroll)
		if scroller.visible and scroller.get_v_scroll_bar().visible:
			var stride := AWARD_ROW if page == CAREER else 44
			scroller.scroll_vertical += stride if event.is_action_pressed("ui_down",true) else -stride
		else:
			return
	else:
		return
	get_viewport().set_input_as_handled()


static func _money(value: int) -> String:
	var digits := str(absi(value))
	var i := digits.length() - 3
	while i > 0:
		digits = digits.insert(i,",")
		i -= 3
	return ("−$" if value < 0 else "$") + digits


static func _clock(seconds: int) -> String:
	return "%02d:%02d" % [floori(seconds / 60.0), seconds % 60]


func _text(value: String, x: int, baseline: int, px: int, color := PALE, right := 0, strong := false) -> void:
	var align := HORIZONTAL_ALIGNMENT_RIGHT if right > 0 else HORIZONTAL_ALIGNMENT_LEFT
	draw_string(Kit.font(strong), Vector2(x, baseline), value, align, right - x if right else -1, px, color)


func _draw() -> void:
	if _sim == null:
		return
	var accent := GREEN if _won else RED
	draw_rect(Rect2(Vector2(0,8),size).grow(6),Color("#040d1350"))
	draw_rect(Rect2(Vector2.ZERO,size),BASE)
	Kit.beam(self,Rect2(0,0,864,61))
	draw_circle(Vector2(32,31),6,accent,true,-1,true)
	_text("任务完成" if _won else "任务失败",48,39,19,accent,0,true)
	_text("用时   "+_clock(int(_sim.sim_time)),540,39,18,PALE,833)
	for i in tabs.size():
		if not tabs[i].visible:
			continue
		var r := tabs[i].get_rect()
		if tabs[i].is_hovered() or tabs[i].has_focus():
			draw_rect(r,SLATE)
		if i == page:
			draw_rect(Rect2(r.position.x,r.end.y-3,r.size.x,3),GOLD)
	_text("←  →   切换" if page == OVERVIEW else "Esc   返回概览",607,89,15,FAINT,833)
	match page:
		OVERVIEW: _overview()
		INCOME: _details()
		JOURNAL: _journal()
		CAREER: _draw_career()
		STORY: _draw_story()
	draw_rect(Rect2(0,440,864,70),SLATE)
	var hint := "没有可用的检查点"
	if not _sim.checkpoints.is_empty():
		var snap: Dictionary = _sim.checkpoints.back()
		hint = "检查点   %s    ·    重试将恢复当时的编组和资金" % _clock(int(snap.sim_time))
	_text(hint,29,480,15,FAINT)


func _overview() -> void:
	var r := Rect2(0,104,864,157)
	var art := Depot.get_size()
	var crop := art.x * r.size.y/r.size.x
	draw_texture_rect_region(Depot,r,Rect2(0,art.y*0.48-crop*0.5,art.x,crop),Color("#e3e6ea"))
	var left := Color(BASE,0.94)
	var right := Color(BASE,0.02)
	draw_polygon(PackedVector2Array([r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)]),
		PackedColorArray([left,right,right,left]))
	_text("本趟收入",32,153,20,PALE,0,true)
	_text(_money(income),29,228,59,GREEN,0,true)
	if _career.has("story"):
		var result: Dictionary = _career.story
		var caption := "第 %d 章    %s" % [result.chapter,Chapters.chapter(result.chapter).title]
		draw_rect(Rect2(447,134,391,96),Color("#0b1a28ed"))
		_text(caption,468,168,19,PALE,0,true)
		var detail := "本趟 %d 星    ·    最佳 %d 星" % [result.stars,result.best]
		if result.postscript or result.ending:
			detail = "本趟 %d 星    ·    %s" % [result.stars, "柳津来电" if result.postscript else Chapters.ending(result.ending)[0]]
		_text(detail,468,207,18,GOLD,0,true)
	for i in 3:
		var done: bool = _sim.manifest_state[i].done
		var x := 49 + i*290
		var tint := GREEN if done else FAINT
		if i < 2:
			draw_line(Vector2(x+138,303),Vector2(x+262,303),RULE,2)
		draw_circle(Vector2(x,303),16,tint,done,-1 if done else 2,true)
		_text(["D","P","F"][i],x-6,310,20,BASE if done else tint,0,true)
		_text(["卸客","接油","签收"][i],x+28,310,18,PALE,0,true)
		_text("完成" if done else "未完成",x+77,310,15,tint)
	if _won:
		# Do not round a legal 49.99 km/h up to 50.
		var speed := floorf(float(_report.arrival_speed_kmh)*10.0)/10.0
		var op: Dictionary = _sim.combat_stats.get("operations",{})
		if op.has("coupled"):
			var status := "稳罐奖  +$%d" % op.bonus
			if not op.bonus:
				if op.coupled > 22.0:
					status = "稳罐奖未得  ·  接挂须 ≤22 km/h"
				elif _report.arrival_speed_kmh > 22.0:
					status = "稳罐奖未得  ·  进站须 ≤22 km/h"
				else:
					status = "稳罐奖未得  ·  油罐耐久须达 75%"
			_text("已签收   %.1f km/h   ·   接挂 %.1f km/h" % [speed,op.coupled],31,355,18,PALE)
			_text(status,31,380,17,GREEN if op.bonus else FAINT)
		else:
			_text("油罐车已送达三峰基地。到站速度 %.1f km/h，要求低于 %s km/h。" % [speed, String.num(_report.limit_kmh)],31,368,18,PALE)
		if not _note.is_empty():
			_text(_note,31,404,17,GOLD)
	elif not _note.is_empty():
		_text(_note,31,368,17,RED,0,true)
		_text("未签收的货单不计入收入。",31,404,16,FAINT)


func _details() -> void:
	_text("收入来源",29,141,18,PALE,0,true)
	_text(_money(income),146,142,22,GREEN,288,true)
	draw_line(Vector2(28,154),Vector2(288,154),RULE)
	var y := 179
	for key in sources:
		var value: int = sources[key]
		if value == 0:
			continue
		_text(key,29,y,16,FAINT)
		_text(_money(value),172,y,17,PALE,287,true)
		y += 23 if sources.size() > 8 else 26
	if y == 179:
		_text("暂无收入",29,y,16,FAINT)
	draw_line(Vector2(301,126),Vector2(301,373),RULE)
	_text("货单",319,141,18,PALE,0,true)
	if _report.orders.is_empty():
		_text("本趟没有额外货单",320,210,17,FAINT)
	else:
		_text("车况",560,143,15,FAINT)
		_text("约定",653,143,15,FAINT,722)
		_text("实收",735,143,15,FAINT,807)
		draw_line(Vector2(316,154),Vector2(835,154),RULE)
		if _won:
			var premium := int(_report.get("full_bonus",0)) + int(_report.get("crew_recovery",0))
			for extra in _report.get("contract_awards",{}).values():
				premium += int(extra)
			var terms := "已含额外奖励与理赔  " + _money(premium) if premium else "专车按约定支付，押运按车况结算。"
			_text(terms,319,365,15,FAINT)
			_text("合计  "+_money(_report.freight_reward+_report.bounty_reward),615,365,16,GREEN,832,true)
		else:
			_text("任务中断，货单未签收。",319,365,16,RED)
	draw_rect(Rect2(22,387,820,41),SLATE)
	var stats := _sim.combat_stats
	var summary := "旧记录未区分沿途收支"
	if stats.has("account"):
		var a: Dictionary = stats.account
		summary = "出发余额 %s     收入 +%s" % [_money(a.opening),_money(income)]
		if a.air > 0:
			summary += "     空运 −" + _money(a.air)
		if a.repairs > 0:
			summary += "     维修 −" + _money(a.repairs)
		var bond := int(stats.get("haul",{}).get("bond",0))
		if bond > 0:
			summary += "     押金 −"+_money(bond)
	var px := 15 if Kit.font().get_string_size(summary,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x <= 596 else 13
	_text(summary,32,413,px,FAINT)
	_text("当前余额  "+_money(_sim.cash),635,414,17,PALE,830,true)


func _draw_orders() -> void:
	if _sim == null:
		return
	for i: int in _report.orders.size():
		var order: Dictionary = _report.orders[i]
		var top := i * 44
		var state := String(STATUS.get(order.status, "待核"))
		if order.status == "damaged":
			var hp_pct := floori(100.0 * order.hp / order.max_hp)
			state = "余 %d%%" % hp_pct if hp_pct > 0 else "余 <1%"
		var tint := GREEN if order.status == "intact" else RED
		var paid := int(order.payout) if _won else 0
		var number := String(order.instance_id).trim_prefix("car_combat_")
		var kind := "专车" if order.role == "freight" else "押运"
		if i % 2 == 0:
			_orders.draw_rect(Rect2(0,top,498,44),SLATE)
		WagonArt.draw_side(_orders, order.catalog_id, Rect2(29,top+2,62,40), Color.WHITE, false)
		_orders.draw_string(Kit.font(),Vector2(3,top+28),number,HORIZONTAL_ALIGNMENT_LEFT,26,15,FAINT)
		_orders.draw_string(Kit.font(),Vector2(98,top+28),kind+" · "+order.name,HORIZONTAL_ALIGNMENT_LEFT,141,15,PALE)
		_orders.draw_string(Kit.font(),Vector2(242,top+28),state,HORIZONTAL_ALIGNMENT_LEFT,71,15,tint)
		_orders.draw_string(Kit.font(),Vector2(313,top+28),_money(order.reward),HORIZONTAL_ALIGNMENT_RIGHT,91,15,FAINT)
		_orders.draw_string(Kit.font(true),Vector2(406,top+28),_money(paid),HORIZONTAL_ALIGNMENT_RIGHT,83,16,GREEN if paid>0 else FAINT)


func _career_summary() -> String:
	if _sim.all_stock:
		return "试用全部装备期间，声望和成就不计入车队档案。"
	if not _won:
		return "完成签收后才记录声望和成就。可从检查点重试。"
	if _career.get("state") != "posted":
		return _career.get("message","本趟没有声望记录。")
	var parts := PackedStringArray(["车队声望 %d → %d" % [_career.before,_career.after],_career.pledge])
	for line in _career.lines:
		parts.append(line)
	for award in _career.unlocked:
		parts.append(award.name)
	parts.append(_rank_notice())
	return "，".join(parts)


func _rank_notice() -> String:
	for item: Dictionary in Agreements.OFFERS:
		if _career.before < item.need and _career.after >= item.need:
			return "下趟可选「%s」" % item.name
		if _career.before >= item.need and _career.after < item.need:
			return "「%s」需 %d 点声望" % [item.name,item.need]
	if _career.before < 100 and _career.after == 100:
		return "车队声望已满"
	return ""


func _draw_career() -> void:
	var state: String = "trial" if _sim.all_stock else _career.get("state","")
	if state != "posted":
		var caption := "未记录本趟声望" if _won else "本趟尚未签收"
		match state:
			"duplicate": caption = "本趟已结算"
			"trial": caption = "试用车次"
			"error": caption = "车队档案未保存"
		CareerArt.badge(self,Vector2(121,263),61,21,false)
		_text(caption,213,246,25,RED if state == "error" else PALE,0,true)
		draw_multiline_string(Kit.font(),Vector2(213,286),_career_summary(),HORIZONTAL_ALIGNMENT_LEFT,607,17,-1,FAINT)
		return
	var delta: int = _career.delta
	var tint := GREEN if delta > 0 else (RED if delta < 0 else FAINT)
	_text("车队声望",30,140,18,PALE,0,true)
	_text("%d   →   %d" % [_career.before,_career.after],30,185,34,PALE,0,true)
	_text("%+d" % delta if delta else "持平",209,184,22,tint,285,true)
	draw_rect(Rect2(30,199,255,5),RULE)
	var start: int = mini(_career.before,_career.after)
	draw_rect(Rect2(30,199,2.55*start,5),GOLD)
	draw_rect(Rect2(30+2.55*start,199,2.55*absi(delta),5),tint)
	var y := 232
	for line: String in _career.lines:
		var parts := line.rsplit("  ",true,1)
		_text(parts[0],30,y,16,FAINT)
		if parts.size() == 2:
			_text(parts[1],199,y,16,RED if parts[1].begins_with("-") else GREEN,285,true)
		y += 24
	draw_line(Vector2(302,125),Vector2(302,372),RULE)
	var count: int = _career.unlocked.size()
	_text("新成就",321,140,18,PALE,0,true)
	_text(str(count),390,140,18,GOLD,0,true)
	_text(_rank_notice(),432,140,15,GOLD)
	if count > 8:
		_text("↑ ↓  或滚轮查看更多",538,140,15,FAINT,832)
	elif count == 0:
		_text("本趟没有新成就",321,239,20,PALE,0,true)
		_text("回到整备库，按 G 查看成就进度。",321,274,16,FAINT)
	draw_line(Vector2(319,153),Vector2(835,153),RULE)
	draw_rect(Rect2(22,387,820,41),SLATE)
	_text(_career.pledge,32,413,16,PALE)
	if delta != _career.raw:
		var reason := "单趟上限 +12" if delta > 0 else "单趟下限 −4"
		if _career.after == 100:
			reason = "声望上限 100"
		elif _career.after == 0:
			reason = "声望下限 0"
		_text("合计 %+d    ·    %s    ·    实计 %+d" % [_career.raw,reason,delta],476,413,15,tint,830)


func _draw_awards() -> void:
	var rows: Array = _career.get("unlocked",[])
	var large := rows.size() <= 4
	var columns := 3 if rows.size() in [5,6] else mini(4, rows.size())
	for i in rows.size():
		var x := _awards.size.x * ((i%columns)+0.5) / columns
		var y := 89 if large else floori(float(i)/columns)*AWARD_ROW + 40
		CareerArt.badge(_awards,Vector2(x,y),53 if large else 33,rows[i].index,true)
		var width := _awards.size.x / columns
		_awards.draw_string(Kit.font(true),Vector2(x-width*0.5,y+(94 if large else 57)),
			rows[i].name,HORIZONTAL_ALIGNMENT_CENTER,width,19 if large else 16,PALE)


func _journal() -> void:
	var stats := _sim.combat_stats
	var route := {"north":"北桥","south":"南桥","":"未过桥"}
	var depot := {"north":"北站","south":"南站","":"未进站"}
	_text("%s   ·   敌情编组 %02d    /    %s  →  %s" % [SimulationWorld.DIFFICULTIES[_sim.difficulty_index].name,
		_sim.variant+1,route[stats.river],depot[stats.depot]],29,140,18,PALE,0,true)
	var air := int(stats.get("air_kills",0))
	var done := 0
	var paid := 0
	for job: Dictionary in stats.get("jobs",{}).values():
		done += int(job.done)
		paid += int(job.get("contract") == "done")
	if stats.has("jobs"):
		_text("支线订单    %d / %d" % [done,stats.jobs.size()],531,140,17,GREEN,834,true)
	draw_line(Vector2(30,155),Vector2(834,155),RULE)
	_text("地面目标 %d     击落敌机 %d     摧毁建筑 %d     民用损失   我方 %d · 敌方 %d" % [
		stats.kills-air,air,stats.enemy_buildings,stats.civil_player,stats.civil_enemy],30,184,16,FAINT)
	_text("敌军开火 %d     列车受击 %d     抢修恢复 %d" % [stats.enemy_shots,stats.hits,roundi(stats.bonus_repaired)],30,214,16,FAINT)
	if _sim.corridor_posts:
		_text("警戒峰值 %d     通报 %d 次     截断 %d 次     追兵 %d 批" % [
			_sim.threat.peak,_sim.threat.delivered,_sim.threat.interrupted,_sim.pursuit.waves],30,244,16,FAINT)
	if _sim.long_haul:
		var states := {"ready":"待选", "skipped":"直达", "running":"途中", "done":"完成"}
		_text("河西 A  %s     新仓 B  %s     附加订单完成 %d" % [
			states[stats.return_lines.a],states[stats.return_lines.b],paid],30,274,16,FAINT)
	draw_rect(Rect2(22,292,820,45),SLATE)
	if _crew_xp >= 0:
		var rank := Skills.level_for(_crew_xp)
		var next := "满级" if rank == 30 else "下一级还差 %d XP" % (Skills.threshold(rank+1)-_crew_xp)
		_text("车队 Lv.%02d    %d XP    ·    %s" % [rank,_crew_xp,next],32,321,17,GOLD,0,true)
		_text("已选技能 %d 项" % _sim.skill_ids.size(),610,321,16,PALE,832)


func _draw_story() -> void:
	var result: Dictionary = _career.story
	var st: Dictionary = _sim.combat_stats.story
	var ch := Chapters.chapter(result.chapter)
	var who: int = _sim.crew.members[0] if not _sim.crew.members.is_empty() else 0
	Portrait._portrait(self,0,who,Rect2(29,127,128,128))
	var line: String = Chapters.reply(st)
	var follow := ""
	if result.chapter == 5:
		follow = "芦浦线    ·    港务员随车" if st.route == "mail" else "渡口线    ·    限时交接"
	elif result.chapter == 6:
		follow = "北桥    ·    专车运输" if st.route == "north" else "南桥    ·    押运任务"
	elif result.chapter == 1 and result.stars >= 2:
		follow = Chapters.aid_echo(2,"fuel" if st.route == "south" else "repair")
	if result.ending or result.postscript:
		var ending := Chapters.ending(3 if result.postscript else result.ending)
		line = ending[1]
		follow = ending[2]
	_text("车长   "+Captains[0][who],182,154,18,GOLD,0,true)
	_text(line,182,196,20,PALE)
	if follow:
		_text(follow,182,233,17,FAINT)
	var shift := 22 if st.has("order") else 0
	draw_line(Vector2(29,272-shift/2),Vector2(835,272-shift/2),RULE)
	_text("%02d    %s" % [result.chapter,ch.title],30,307-shift,21,PALE,0,true)
	_text("本趟  %d 星       最佳  %d 星" % [result.stars,result.best],535,306-shift,18,GOLD,830,true)
	for i in 2:
		var done: bool = st.a if i == 0 else st.b
		var y := (314+i*27) if st.has("order") else (345+i*31)
		_text("已完成" if done else "未完成",31,y,17,GREEN if done else FAINT,0,true)
		_text(ch.a if i==0 else ch.b,115,y,17,PALE)
	if st.has("order"):
		var job := Orders.offer(st.chapter,st.order.kind)
		var status := "委托" if st.order.kind == "favor" else "赏金"
		var paid: bool = st.order.paid
		Kit.plate(self,Rect2(23,353,818,39),true)
		_text(status+"  ·  "+job.title,32,379,16,GOLD,0,true)
		_text("%s    %s" % [job.client,job.reply if paid else job.miss],232,379,16,PALE)
		_text("已收  +$%d" % job.cash if paid else "未完成  $0",713,379,16,GREEN if paid else FAINT,830,true)
	var next := "获得两星，可让下一章得到沿线支援。"
	if result.postscript:
		next = "柳津至榆亭的车票已恢复发售。上次试车记录仍保留。"
	elif result.ending:
		next = "%s    ·    前七章 %d / 21 星    ·    前七章满 12 星且终章三星，恢复售票。" % [Chapters.ending(result.ending)[0],result.previous]
		if result.stars == 3 and result.previous < 12:
			next = "前七章还差 %d 星。补足后会收到柳津来电，不必重跑试车。" % (12-result.previous)
	elif result.best >= 2:
		next = "下一章可获得沿线支援。"
	_text(next,31,419,16,GOLD)
