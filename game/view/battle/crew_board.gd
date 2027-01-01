extends RefCounted

const Kit := preload("res://view/battle/field_kit.gd")
const Record := preload("res://sim/train/crew_record.gd")
const Shift := preload("res://sim/train/crew_shift.gd")
const Names := preload("res://view/battle/crew_identity.gd").NAMES
const PORTRAITS := preload("res://assets/field/crew_portraits.png")
const RECRUITS := preload("res://assets/field/crew_candidates.png")
const Icon := preload("res://view/battle/skill_icon.gd")
const MINT := Color("#83d9ba")
const PALE := Color("#f5f1de")
const GOLD := Kit.GOLD
const HINT := Color("#a9bdc7")
const STEEL := Color("#1b2a35")
const BLACK := Color("#101922")
const SYMBOLS := [["ledger","antenna"], ["turnout","loco"], ["plate","clock"], ["chute","toolbox"]]


static func card_rect(post: int) -> Rect2:
	return Rect2(476 + post * 196, 79, 189, 67)


static func person_rect(index: int) -> Rect2:
	return Rect2(476 + index * 262, 192, 253, 96)


static func option_rect(_post: int, mode: int) -> Rect2:
	return Rect2(476, 399 + mode * 98, 777, 90)


static func _choose_post(c: Control, post: int) -> void:
	c.crew_post = post
	c.crew_member = c.ctrl.roster.members[post]
	c.crew_mode = c.ctrl.roster.roles[post]
	c._focus_crew_choice()


func arrange(c: Control) -> void:
	var roster = c.ctrl.roster
	var current: int = c.crew_post
	for post in 4:
		var key := "duty_post%d" % post
		if not c.buttons.has(key):
			c._button(key, "", card_rect(post), _choose_post.bind(c, post))
		var tab: Button = c.buttons[key]
		var assigned: int = roster.roles[post]
		var index: int = roster.members[post]
		tab.accessibility_name = "%s · %s · %s" % [Shift.POSTS[post], Names[post][index], Shift.TRAITS[post][assigned]]
		tab.tooltip_text = "%s  /  %s" % [Shift.talent_name(post,index),Shift.TRAITS[post][assigned]]
		for mode in 2:
			var b: Button = c.buttons["duty_%d_%d" % [post,mode]]
			b.visible = current == post
			b.accessibility_description = ("当前预选。 " if mode == c.crew_mode else "备选。 ") + Shift.NOTES[post][mode]
	for i in 3:
		var person: Button = c.buttons["duty_person%d"%i]
		var level := Record.level_for(roster.member_xp[current * 3 + i])
		person.accessibility_name = "%s · %d级 · %s" % [Names[current][i],level,Shift.talent_name(current,i)]
		person.accessibility_description = Shift.talent_note(current,i,level)
	var apply: Button = c.buttons.duty_apply
	apply.disabled = roster.members[current] == c.crew_member and roster.roles[current] == c.crew_mode
	apply.accessibility_name = "已在岗" if apply.disabled else "确认换班并保存"
	apply.accessibility_description = Names[current][c.crew_member] + " · " + Shift.TRAITS[current][c.crew_mode]


static func configure(button: Button, post: String, note: String) -> void:
	button.focus_mode = Control.FOCUS_ALL
	button.accessibility_name = post + " · " + button.text
	button.accessibility_description = note
	# The entire face is painted below. Hover never changes the pending shift.
	button.text = ""
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


static func _text(c: Control, s: String, x: float, y: float, px: int, color: Color, strong := false) -> void:
	c.draw_string(Kit.font(strong), Vector2(x, y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)


static func _portrait(c: Control, post: int, index: int, box: Rect2, tint := Color.WHITE) -> void:
	var atlas: Texture2D = PORTRAITS if index == 0 else RECRUITS
	var cell := atlas.get_size() / (Vector2(2,2) if index == 0 else Vector2(4,2))
	var origin := (Vector2(post % 2, floori(post / 2.0)) if index == 0 else Vector2(post,index-1)) * cell
	var extent := box.size * minf(cell.x / box.size.x, cell.y / box.size.y) * 0.96
	c.draw_texture_rect_region(atlas, box, Rect2(origin + (cell - extent) * Vector2(0.5,0.36), extent), tint)


static func _symbol(c: Control, at: Vector2, key: String, color: Color, bg: Color) -> void:
	var stamp := Icon.Stencil.new()
	stamp.c = c
	stamp.origin = at
	stamp.unit = 2.05
	stamp.body(key, color, bg)


func draw(c: Control) -> void:
	c.draw_rect(Rect2(0, 0, 1280, 720), BLACK)
	Kit.beam(c, Rect2(0, 0, 1280, 68))
	c._insignia(Vector2(55,34))
	_text(c, "乘务组", 103, 44, 28, PALE, true)
	_text(c, "车队  Lv.%02d" % c.ctrl.skill_level(), 259, 42, 19, GOLD, true)
	_text(c, "%d XP" % c.ctrl.skill_xp(), 383, 41, 16, HINT)
	_text(c, "← →  换岗      Q E  换人      ↑ ↓  选专长", 534, 41, 16, HINT)
	var post: int = c.crew_post
	var index: int = c.crew_member
	var points: int = c.ctrl.roster.member_xp[post * 3 + index]
	var level := Record.level_for(points)
	_hero(c, post, index, level, points)
	for i in 4:
		_tab(c, i)
	_text(c, "挑选" + Shift.POSTS[post], 476, 177, 20, PALE, true)
	_text(c, "后备每次 +5 XP    ·    上限 2 级", 980, 176, 16, HINT)
	for i in 3:
		_candidate(c, post, i)
	_text(c, Shift.talent_name(post,index), 477, 333, 20, GOLD, true)
	_text(c, Shift.talent_note(post,index,level), 606, 333, 18, PALE)
	c.draw_line(Vector2(476,354),Vector2(1253,354),STEEL,2)
	_text(c, "岗位专长", 476, 384, 20, PALE, true)
	_text(c, "选一项，下趟生效", 1104, 383, 16, HINT)
	for mode in 2:
		_option(c, post, mode)
	_footer(c,post,index)
	for key in ["duty_back","duty_skills","duty_air"]:
		var b: Button = c.buttons[key]
		var r := b.get_rect()
		var color := STEEL.lightened(0.13) if b.is_hovered() else STEEL
		if b.button_pressed:
			color = color.darkened(0.2)
		c.draw_rect(r, color)
		if key == "duty_air":
			c.draw_rect(r, Color(HINT, 0.6), false, 1)
		if b.is_hovered():
			c.draw_rect(Rect2(r.position.x, r.end.y - 2, r.size.x, 2), GOLD)


static func _hero(c: Control, post: int, index: int, level: int, points: int) -> void:
	_portrait(c, post, index, Rect2(0, 68, 462, 466))
	var clear := Color(BLACK,0)
	c.draw_polygon(PackedVector2Array([Vector2(355,68),Vector2(462,68),Vector2(462,534),Vector2(355,534)]),
		PackedColorArray([clear,BLACK,BLACK,clear]))
	Kit.gradient(c, Rect2(0,302,462,232), clear, BLACK)
	var active: bool = index == c.ctrl.roster.members[post]
	var tag := "在岗" if active else ("后备就绪" if level >= 2 else "跟车学习")
	_text(c, "%s   /   %s" % [Shift.POSTS[post], tag], 34, 409, 18, MINT if active else GOLD, true)
	_text(c, Names[post][index], 32, 463, 43, PALE, true)
	var grade := "Lv.%02d" % level
	_text(c, grade, 34, 510, 23, GOLD, true)
	var next: int = Record.LEVELS[mini(4,level)]
	var ratio := float(points) / next
	_text(c, "已满级" if level == 5 else "%d / %d XP" % [points,next], 312, 508, 17, PALE)
	for i in 5:
		var x := 123.0 + i * 27.0
		c.draw_polyline(PackedVector2Array([Vector2(x,494),Vector2(x+9,501),Vector2(x,508)]), GOLD if i < level else STEEL.lightened(0.15), 4.0, true)
	c.draw_rect(Rect2(35,524,388,6), STEEL)
	c.draw_rect(Rect2(35,524,388*ratio,6), GOLD)
	_text(c, "出勤经验", 34, 562, 16, PALE, true)
	_text(c, "渔浦 +5     交清 +10     签收 +15" if c.ctrl.line.salt else "卸客 +5     接油 +10     签收 +15", 134, 562, 16, HINT)
	if level == 5:
		_text(c,"本领已满级   ·   " + Shift.talent_name(post,index),34,589,16,MINT)
	else:
		_text(c,"下一级效果",34,589,16,HINT)
		_text(c,Shift.growth_hint(post,index,level),159,589,17,GOLD,true)


static func _tab(c: Control, post: int) -> void:
	var b: Button = c.buttons["duty_post%d" % post]
	var r := b.get_rect()
	var p := r.position
	var selected: bool = c.crew_post == post
	var active: int = c.ctrl.roster.members[post]
	if selected or b.is_hovered():
		c.draw_rect(r, STEEL if selected else Color(STEEL,0.62))
	var tint := Color.WHITE if selected or b.is_hovered() else Color("#b7c6cf")
	_portrait(c, post, active, Rect2(p + Vector2(4, 3), Vector2(58, 58)), tint)
	_text(c, Shift.POSTS[post], p.x+74, p.y+26, 18, GOLD if selected else PALE, true)
	_text(c, Names[post][active], p.x+74, p.y+51, 16, HINT)
	c.draw_rect(Rect2(p.x,r.end.y-3,r.size.x,3), GOLD if selected else (HINT if b.is_hovered() else STEEL))

static func _candidate(c: Control, post: int, index: int) -> void:
	var b: Button = c.buttons["duty_person%d" % index]
	var r := b.get_rect()
	var p := r.position
	var active: bool = c.ctrl.roster.members[post] == index
	var preview: bool = c.crew_member == index
	var face := Color("#283743") if preview else STEEL
	c.draw_rect(r,face.lightened(0.07) if b.is_hovered() else face)
	_portrait(c,post,index,Rect2(p,Vector2(88,96)))
	if preview:
		c.draw_rect(Rect2(p.x, r.end.y-4,r.size.x,4),GOLD)
	var level := Record.level_for(c.ctrl.roster.member_xp[post*3+index])
	_text(c,Names[post][index],p.x+100,p.y+27,19,PALE,true)
	_text(c,"Lv.%d" % level,p.x+196,p.y+26,15,GOLD)
	_text(c,Shift.talent_name(post,index),p.x+100,p.y+54,17,HINT)
	if active:
		c.draw_circle(p+Vector2(106,76),4,MINT)
		_text(c,"在岗",p.x+119,p.y+81,15,MINT,true)
	elif preview:
		_text(c,"待确认",p.x+100,p.y+81,15,GOLD,true)
	elif level >= 2:
		_text(c,"后备就绪",p.x+100,p.y+81,15,HINT)
	else:
		_text(c,"后备",p.x+100,p.y+81,15,HINT)


static func _option(c: Control, post: int, mode: int) -> void:
	var b: Button = c.buttons["duty_%d_%d" % [post,mode]]
	var r := b.get_rect()
	var p := r.position
	var selected: bool = c.crew_mode == mode
	var face := Color("#1b3738") if selected else STEEL
	if b.is_hovered():
		face = face.lightened(0.055)
	c.draw_rect(r, face)
	var tint := MINT if selected else HINT
	_symbol(c, p + Vector2(23,22), SYMBOLS[post][mode], tint, face)
	_text(c, Shift.TRAITS[post][mode], p.x+92,p.y+35,21,PALE,true)
	_text(c, Shift.NOTES[post][mode], p.x+92,p.y+66,18,PALE if selected else HINT)
	var mark := p + Vector2(687,44)
	c.draw_circle(mark, 10, tint, selected, -1 if selected else 1.8, true)
	if selected:
		c.draw_polyline(PackedVector2Array([mark+Vector2(-5,0),mark+Vector2(-1,4),mark+Vector2(5,-4)]), BLACK, 2.3, true)
	var active: bool = mode == c.ctrl.roster.roles[post]
	_text(c, "在用" if active else ("预选" if selected else "备选"), p.x+707, p.y+50, 16, tint, true)
	if post == 1 and mode == 1:
		var load_ratio: float = c.quote.depart_weight / maxf(c.quote.max_traction_weight, 1.0)
		var caption := "出库 %d%% · %s" % [floori(load_ratio*100),"达标" if load_ratio >= 0.75 else "未达标"]
		var ink := MINT if load_ratio >= 0.75 else HINT
		_text(c, caption, p.x+494, p.y+41, 16, ink)
		c.draw_rect(Rect2(p.x+494,p.y+56,148,4), BLACK)
		c.draw_rect(Rect2(p.x+494,p.y+56,148*clampf(load_ratio,0,1),4), ink)
		c.draw_rect(Rect2(p.x+605,p.y+52,2,12), PALE)
	if b.has_focus():
		c.draw_rect(Rect2(p.x, p.y, 3, r.size.y), GOLD)


static func _footer(c: Control, post: int, index: int) -> void:
	c.draw_rect(Rect2(0,610,1280,110),STEEL)
	_text(c,"替换机车和车厢",197,651,16,PALE)
	_text(c,"可在整备库撤销",197,677,16,HINT)
	var b: Button = c.buttons.duty_apply
	var r := b.get_rect()
	var roster = c.ctrl.roster
	var prev := "%s · %s" % [Names[post][roster.members[post]],Shift.TRAITS[post][roster.roles[post]]]
	var pending := "%s · %s" % [Names[post][index],Shift.TRAITS[post][c.crew_mode]]
	var warning: String = c.ctrl.roster_warning
	if not warning.is_empty():
		_text(c,warning,476,650,16,Kit.WARNING,true)
	elif b.disabled:
		_text(c,"在岗    " + prev,476,650,19,MINT,true)
	else:
		_text(c,"待保存",430,650,16,GOLD,true)
		_text(c,prev+"   →   "+pending,515,650,17,PALE,true)
	_text(c,"续行沿用原班组",476,681,16,HINT)
	var fill := Color("#294348") if b.disabled else GOLD
	c.draw_rect(r,fill.lightened(0.1) if b.is_hovered() and not b.disabled else fill)
	if b.disabled:
		_text(c,"已在岗",1109,665,19,MINT,true)
	else:
		_text(c,"确认换班    Enter",1065,665,19,BLACK,true)

