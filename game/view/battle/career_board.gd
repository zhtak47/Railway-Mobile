extends Control

const Kit := preload("res://view/battle/field_kit.gd")
const Art := preload("res://view/battle/career_art.gd")
const Stencil := preload("res://view/battle/skill_icon.gd").Stencil
const Agreements := preload("res://sim/mission/transport_agreements.gd")
const Valley := preload("res://assets/field/mission_valley.png")
const Depot := preload("res://assets/field/entry_depot.png")
const INK := Color("#101922")
const SLATE := Color("#1b2b37")
const RULE := Color("#324653")
const PALE := Color("#f5f1de")
const FAINT := Color("#a9bdc7")
const GOLD := Kit.GOLD
const MINT := Color("#83d9ba")
const GROUPS := ["行车", "货运", "沿线", "履约"]
const SYMBOLS := ["gauge", "wagon", "crate", "turnout"]
const TIPS := [
	"主线只要求低于 50 km/h。履约时可提前降至一挡。",
	"在整备库加挂押运车。摘下或损毁任何一节都会失约。",
	"在松川谷地按 Tab 查看支线订单。只收预付款不算完成。",
	"在松川谷地选择长途联运。到岔道前按 Q 改走联络线。"
]

var ctrl
var page := 0
var tabs: Array[Button] = []
var offers: Array[Button] = []
var badges: Array[Button] = []
var apply: Button
var back: Button
var offer_index := 0
var badge_index := 0
var _items: Array[Dictionary] = []
var _blocks: Array[String] = []
var _from_title := false


func setup(game) -> void:
	ctrl = game
	hide()
	mouse_filter = Control.MOUSE_FILTER_STOP
	size = Vector2(1280,720)
	set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_KEEP_SIZE)
	tabs.append(_button(Rect2(230,8,147,58), _turn.bind(0)))
	tabs.append(_button(Rect2(389,8,177,58), _turn.bind(1)))
	back = _button(Rect2(1076,12,174,46), ctrl.close_career)
	for i in Agreements.OFFERS.size():
		offers.append(_button(Rect2(38,345+i*62,462,59), _preview.bind(i)))
	apply = _button(Rect2(1006,532,232,54), _sign)
	for i in 24:
		badges.append(_button(Rect2(114+i%6*119,84+i/6*142,117,133), _inspect.bind(i)))


func _button(rect: Rect2, action: Callable) -> Button:
	var b := Button.new()
	add_child(b)
	b.position = rect.position
	b.size = rect.size
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state in ["normal","hover","pressed","hover_pressed","focus","disabled"]:
		b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	for event in [b.mouse_entered,b.mouse_exited,b.button_down,b.button_up,b.focus_entered,b.focus_exited]:
		event.connect(queue_redraw)
	b.pressed.connect(action)
	return b


func open(from_title: bool) -> void:
	_from_title = from_title
	back.accessibility_name = "返回主菜单" if from_title else "返回整备库"
	tabs[0].accessibility_name = "车队声望  %d / 100" % ctrl.career.score
	tabs[1].accessibility_name = "成就  %d / 24" % ctrl.career.earned.size()
	offer_index = 0
	for i in offers.size():
		if Agreements.OFFERS[i].id == ctrl.planned_pledge:
			offer_index = i
	_items.clear()
	for i in badges.size():
		var item: Dictionary = ctrl.career.badge(i)
		_items.append(item)
		badges[i].accessibility_name = item.name + ("，已达成" if item.done else "，未达成")
		badges[i].accessibility_description = "%s  %d / %d  %s" % [item.desc,item.now,item.goal,item.stamp]
	var recent: Array = ctrl.career.last.get("unlocked",[])
	badge_index = 0 if recent.is_empty() else clampi(int(recent[0].get("index",0)),0,23)
	show()
	_turn(0)


func _turn(index: int) -> void:
	page = index
	apply.visible = page == 0
	for b in offers:
		b.visible = page == 0
	for b in badges:
		b.visible = page == 1
	if page == 0:
		_preview(offer_index)
	else:
		_inspect(badge_index)


func _inspect(index: int) -> void:
	badge_index = index
	badges[index].grab_focus()
	queue_redraw()


func _preview(index: int) -> void:
	offer_index = index
	_blocks.clear()
	for i in offers.size():
		var offer: Dictionary = Agreements.OFFERS[i]
		_blocks.append("运输约定仅在第一关生效" if ctrl.line.salt else ctrl.pledge_block(offer.id))
		offers[i].accessibility_name = "%s，声望 %d，%s" % [offer.name,offer.need,_status(i)]
		offers[i].accessibility_description = "%s。%s。履约加 %d，失约减 5。%s" % [offer.goal,offer.support,offer.reward,_blocks[i]]
	apply.disabled = ctrl.line.salt or (not _signed(index) and not _blocks[index].is_empty())
	apply.accessibility_name = _action()
	apply.accessibility_description = _blocks[index]
	offers[index].grab_focus()
	queue_redraw()


func _signed(index: int) -> bool:
	return ctrl.planned_pledge == Agreements.OFFERS[index].id


func _status(index: int) -> String:
	if ctrl.line.salt:
		if _signed(index):
			return "01 已选"
		return "仅限 01" if ctrl.career.score >= Agreements.OFFERS[index].need else "未解锁"
	if _signed(index):
		return "已选" if _blocks[index].is_empty() else "已选待调整"
	if ctrl.career.score < Agreements.OFFERS[index].need:
		return "未解锁"
	return "可选" if _blocks[index].is_empty() else "条件未满足"


func _action() -> String:
	if ctrl.line.salt:
		return "仅限 01"
	if _signed(offer_index):
		return "取消约定"
	if apply.disabled:
		return "暂不可选"
	return "选用约定" if ctrl.planned_pledge.is_empty() else "更换约定"


func _sign() -> void:
	if apply.disabled:
		return
	var id: String = Agreements.OFFERS[offer_index].id
	if _signed(offer_index):
		ctrl.planned_pledge = ""
	elif ctrl.pledge_block(id).is_empty():
		ctrl.planned_pledge = id
	_preview(offer_index)


# The controller routes keyboard input here before garage shortcuts or train controls.
func handle(event: InputEvent) -> void:
	if not visible or not event.is_pressed() or event.is_echo():
		return
	var key: int = event.keycode if event is InputEventKey else KEY_NONE
	var pad: int = event.button_index if event is InputEventJoypadButton else -1
	if event.is_action_pressed("ui_cancel"):
		ctrl.close_career()
	elif key in [KEY_TAB,KEY_Q,KEY_E] or pad in [JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER]:
		_turn(1-page)
	elif event.is_action_pressed("ui_accept"):
		if page == 0 and not apply.disabled:
			_sign()
	else:
		var dx := int(event.is_action_pressed("ui_right")) - int(event.is_action_pressed("ui_left"))
		var dy := int(event.is_action_pressed("ui_down")) - int(event.is_action_pressed("ui_up"))
		if page == 0 and dy:
			_preview(posmod(offer_index+dy,offers.size()))
		elif page == 0 and dx:
			_turn(1)
		elif page == 1 and (dx or dy):
			_inspect(posmod(badge_index+dx+6*dy,badges.size()))


func _text(s: String, x: float, y: float, px: int, tint: Color, strong := false, w := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(Kit.font(strong),Vector2(x,y),s,align,w,px,tint)


func _draw() -> void:
	if not is_visible_in_tree():
		return
	draw_rect(Rect2(-position,get_viewport_rect().size),INK)
	_header()
	if page == 0:
		_reputation()
	else:
		_collection()


func _header() -> void:
	Kit.beam(self,Rect2(0,0,1280,71))
	var p := Vector2(52,35)
	for side in [-1,1]:
		for j in 3:
			var a := p + Vector2(19*side,j*6-7)
			draw_line(a,a+Vector2((14-j*4)*side,0),GOLD,2.5,true)
	draw_circle(p,16,GOLD,false,2.3,true)
	var star := PackedVector2Array()
	for i in 10:
		star.append(p + Vector2.UP.rotated(i*PI/5.0) * (12 if i%2==0 else 5.5))
	draw_colored_polygon(star,GOLD)
	_text("车队档案",98,45,26,PALE,true)
	for i in tabs.size():
		var box := tabs[i].get_rect()
		if tabs[i].is_hovered() or i == page:
			draw_rect(box, SLATE.lightened(0.04) if tabs[i].is_hovered() else SLATE)
		if page == i:
			draw_rect(Rect2(box.position.x,box.end.y-3,box.size.x,3),GOLD)
		var label := "声望    %d" % ctrl.career.score if i==0 else "成就    %d / 24" % ctrl.career.earned.size()
		_text(label,box.position.x,44,19,GOLD if i==page else FAINT,true,box.size.x,HORIZONTAL_ALIGNMENT_CENTER)
	_text("Tab  切换页面       " + ("↑ ↓  预览约定" if page==0 else "方向键  查看成就"),636,42,16,FAINT,false,407,HORIZONTAL_ALIGNMENT_RIGHT)
	draw_rect(back.get_rect(), SLATE.lightened(0.12) if back.is_hovered() else SLATE)
	_text(("返回主菜单" if _from_title else "返回整备库")+"    Esc",1076,42,17,PALE,true,174,HORIZONTAL_ALIGNMENT_CENTER)


func _reputation() -> void:
	var banner := Rect2(0,71,1280,210)
	var art := Valley.get_size()
	var crop_h := banner.size.y * art.x / banner.size.x
	draw_texture_rect_region(Valley,banner,Rect2(0,art.y*0.44-crop_h*0.5,art.x,crop_h))
	var shade := Color(INK,0.96)
	var clear := Color(INK,0)
	draw_rect(Rect2(0,71,384,210),shade)
	draw_polygon(PackedVector2Array([Vector2(384,71),Vector2(712,71),Vector2(712,281),Vector2(384,281)]),
			PackedColorArray([shade,clear,clear,shade]))
	Kit.gradient(self,Rect2(0,188,1280,93),clear,INK)
	_rank()
	_text("01  运输约定",41,323,22,PALE,true)
	_text("所需声望",238,321,16,FAINT,false,92,HORIZONTAL_ALIGNMENT_CENTER)
	_text("状态",355,321,16,FAINT,false,122,HORIZONTAL_ALIGNMENT_RIGHT)
	for i in offers.size():
		_offer_row(i)
	draw_line(Vector2(527,308),Vector2(527,590),RULE)
	_terms()
	_history()


func _rank() -> void:
	var score: int = ctrl.career.score
	var levels := [0,12,30,55,100]
	var rank := levels.bsearch(score,false) - 1
	var names := ["新编车队","合格承运","骨干车队","重点专运","特等车队"]
	var next := "已达最高声望" if rank==4 else "再获 %d 点成为%s" % [levels[rank+1]-score,names[rank+1]]
	_text(str(score),41,187,82,GOLD,true)
	var score_width := Kit.font(true).get_string_size(str(score),HORIZONTAL_ALIGNMENT_LEFT,-1,82).x
	_text("/ 100",55+score_width,184,21,FAINT)
	_text(ctrl.career.rank_name(),278,146,28,PALE,true)
	_text(next,278,181,17,PALE)
	draw_line(Vector2(49,218),Vector2(481,218),RULE,4)
	if score>0:
		draw_line(Vector2(49,218),Vector2(49+4.32*score,218),GOLD,4)
	for n: int in levels:
		var x := 49+4.32*n
		var tint := GOLD if score>=n else FAINT
		draw_circle(Vector2(x,218),6,INK,true,-1,true)
		draw_circle(Vector2(x,218),5,tint,score>=n,-1 if score>=n else 1.7,true)
		_text(str(n),x-21,246,15,tint,true,42,HORIZONTAL_ALIGNMENT_CENTER)
	_text("01 已签收 %d 趟      历史最高声望 %d" % [ctrl.career.trips,ctrl.career.peak],759,259,17,PALE,true,478,HORIZONTAL_ALIGNMENT_RIGHT)


func _offer_row(i: int) -> void:
	var offer: Dictionary = Agreements.OFFERS[i]
	var box := offers[i].get_rect()
	var y := box.position.y
	var active := i == offer_index
	var available := _blocks[i].is_empty()
	var tint := GOLD if active else (PALE if available else FAINT)
	var bg := SLATE if active else INK
	if offers[i].is_hovered():
		bg = bg.lightened(0.065)
	draw_rect(box,bg)
	if active:
		draw_rect(Rect2(box.position.x,y,3,box.size.y),GOLD)
	var symbol := Stencil.new()
	symbol.c = self
	symbol.origin = Vector2(54,y+13)
	symbol.unit = 1.55
	symbol.body(SYMBOLS[i],tint,bg)
	_text(offer.name,109,y+37,19,tint,true)
	_text(str(offer.need),238,y+37,19,tint,true,92,HORIZONTAL_ALIGNMENT_CENTER)
	var state_color := MINT if available else (Kit.WARNING if _signed(i) else FAINT)
	_text(_status(i),351,y+36,16,state_color,_signed(i),126,HORIZONTAL_ALIGNMENT_RIGHT)


func _terms() -> void:
	var offer: Dictionary = Agreements.OFFERS[offer_index]
	var selected := _signed(offer_index)
	var reason: String = _blocks[offer_index]
	_text(offer.name,562,325,26,PALE,true)
	_text("履约  +%d 声望" % offer.reward,876,324,18,MINT,true,210,HORIZONTAL_ALIGNMENT_RIGHT)
	_text("失约  −5 声望",1090,324,18,Kit.WARNING,true,146,HORIZONTAL_ALIGNMENT_RIGHT)
	_text("途中支援",563,376,17,FAINT)
	_text(offer.support,676,376,20,MINT,true)
	_text("签收要求",563,425,17,FAINT)
	_text(offer.goal,676,425,20,PALE,true)
	_text(TIPS[offer_index],676,464,16,FAINT)
	draw_line(Vector2(563,497),Vector2(1238,497),RULE)
	var status := "可选一份，也可留空"
	if not reason.is_empty():
		status = reason + ("，当前约定暂不生效。" if selected else "")
	elif selected:
		status = "下趟已选    " + offer.name
	elif not ctrl.planned_pledge.is_empty():
		status = "更换后将取消「%s」" % Agreements.offer(ctrl.planned_pledge).name
	_text(status,563,549,17,Kit.WARNING if not reason.is_empty() else (MINT if selected else PALE),true,430)
	_text("02 线路委托见简报" if ctrl.line.salt else "出车后锁定，仅限本趟",563,581,16,FAINT)
	var tint := SLATE if apply.disabled else (SLATE.lightened(0.12) if selected else GOLD)
	if apply.is_hovered() and not apply.disabled:
		tint = tint.lightened(0.1)
	draw_rect(apply.get_rect(),tint)
	if selected:
		draw_rect(apply.get_rect(),FAINT,false,1.5)
	var label := _action()+("" if apply.disabled else "     Enter")
	_text(label,1006,566,19,FAINT if apply.disabled else (PALE if selected else INK),true,232,HORIZONTAL_ALIGNMENT_CENTER)


func _history() -> void:
	draw_rect(Rect2(0,616,1280,104),SLATE)
	var last: Dictionary = ctrl.career.last
	var error: String = ctrl.career.error
	if not error.is_empty():
		_text("档案暂不可用",41,657,19,Kit.WARNING,true)
		_text(error,41,691,16,PALE,false,455)
	elif ctrl.cockpit_hud.garage_panel.sim.all_stock:
		_text("试用全部",41,657,19,GOLD,true)
		_text("试用时不记录声望和成就，不能选用约定。",41,691,16,PALE)
	elif last.is_empty():
		_text("01 松川谷地    尚未签收",41,657,19,PALE,true)
		_text("三峰基地签收后，结算页显示声望变化。",41,691,16,FAINT)
	else:
		var delta: int = last.delta
		_text("01 上次签收     %d  →  %d" % [last.before,last.after],41,658,20,PALE,true)
		_text("%+d 声望" % delta,330,657,18,MINT if delta>0 else (Kit.WARNING if delta<0 else FAINT),true)
		_text(last.pledge,41,691,16,FAINT,false,470)
	draw_line(Vector2(527,636),Vector2(527,700),RULE.lightened(0.08))
	if ctrl.line.salt:
		var count: int = ctrl.line.history.size()
		_text("02 海津军港    已签收 %d / 4 线" % count,563,656,18,MINT,true)
		_text("虎岭签收记录线路星，与松川谷地的声望分开计算。",563,690,16,FAINT)
		return
	_text("签收 +3      我方无民损 +1      高危突防 +1      全面封锁 +2",563,656,16,PALE)
	_text("支线每单 +1（最多 +2）     押运全交 +1，丢车 −3      每趟 −4 至 +12",563,690,16,FAINT)


func _collection() -> void:
	for group in GROUPS.size():
		var done := 0
		for i in range(group*6,group*6+6):
			_medal(i)
			done += int(_items[i].done)
		var y := 84+group*142
		_text(GROUPS[group],36,y+56,21,PALE,true)
		_text("%d / 6" % done,36,y+86,16,MINT if done>0 else FAINT)
		if group<3:
			draw_line(Vector2(37,y+137),Vector2(819,y+137),RULE)
	_medal_detail()
	draw_rect(Rect2(0,660,1280,60),SLATE)
	var hint := "签收后记录成就。同一车次从检查点重试，只计一次。"
	if ctrl.line.salt:
		hint = "本页为 01 成就。02 的四线星级见海津整备库。"
	if ctrl.cockpit_hud.garage_panel.sim.all_stock:
		hint = "已开启「试用全部」，本趟不记录声望和成就。"
	if not ctrl.career.error.is_empty():
		hint = ctrl.career.error
	_text(hint,37,698,16,Kit.WARNING if not ctrl.career.error.is_empty() else FAINT)
	_text("← →  选择成就      ↑ ↓  切换分组",834,698,16,PALE,false,405,HORIZONTAL_ALIGNMENT_RIGHT)


func _medal(i: int) -> void:
	var item: Dictionary = _items[i]
	var b := badges[i]
	var box := b.get_rect()
	var p := box.position + Vector2(box.size.x/2,50)
	var selected := i == badge_index
	if selected or b.is_hovered():
		draw_circle(p,48,Color(GOLD,0.09) if selected else SLATE,true,-1,true)
		draw_circle(p,46,GOLD if selected else FAINT,false,2,true)
	Art.badge(self,p,38,i,item.done)
	var tint := GOLD if selected else (MINT if item.done else FAINT)
	_text(item.name,box.position.x,box.position.y+117,16,tint,selected or item.done,box.size.x,HORIZONTAL_ALIGNMENT_CENTER)


func _medal_detail() -> void:
	var item: Dictionary = _items[badge_index]
	var box := Rect2(851,71,429,294)
	var art := Depot.get_size()
	var crop := box.size * minf(art.x/box.size.x,art.y/box.size.y)
	draw_texture_rect_region(Depot,box,Rect2((art-crop)*Vector2(0.88,0.35),crop),Color("#788998"))
	Kit.gradient(self,box,Color(INK,0.1),INK)
	draw_rect(Rect2(851,365,429,295),Color("#14212c"))
	Kit.gradient(self,Rect2(851,365,429,74),INK,Color(INK,0))
	var center := Vector2(1065,201)
	draw_circle(center,98,Color(INK,0.7),true,-1,true)
	draw_circle(center,97,Color(FAINT,0.45),false,1.5,true)
	Art.badge(self,center,80,badge_index,item.done)
	_text(item.name,872,351,29,PALE,true,387,HORIZONTAL_ALIGNMENT_CENTER)
	draw_multiline_string(Kit.font(),Vector2(884,397),item.desc,HORIZONTAL_ALIGNMENT_LEFT,363,18,3,PALE)
	var tone := MINT if item.done else GOLD
	_text("已达成" if item.done else "未达成",884,498,18,tone,true)
	_text("%d / %d" % [item.now,item.goal],1077,499,19,PALE,true,170,HORIZONTAL_ALIGNMENT_RIGHT)
	draw_rect(Rect2(884,518,363,6),RULE)
	var portion := clampf(float(item.now)/maxi(1,item.goal),0,1)
	if portion>0:
		draw_rect(Rect2(884,518,363*portion,6),tone)
	_text("首次达成",884,573,16,FAINT)
	if item.done:
		draw_multiline_string(Kit.font(true),Vector2(884,608),item.stamp,HORIZONTAL_ALIGNMENT_LEFT,363,17,2,MINT)
	else:
		_text("达成后会记下车次、线路和机车。",884,608,17,FAINT)
