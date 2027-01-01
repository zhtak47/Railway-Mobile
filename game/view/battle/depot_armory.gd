extends RefCounted

# The garage owns the selected part, pricing, unlocks, slot replacement and undo.
# This view reads the complete sorted offer list, not just the former five-row page.
const Kit := preload("res://view/battle/field_kit.gd")
const ScaleModel := preload("res://view/battle/depot_scale.gd")
const Foreground := preload("res://view/battle/depot_foreground.gd")
const HALL := preload("res://assets/ui/foundry/long_bay.png")
const TRACK := preload("res://assets/ui/foundry/bay_07.png")
const ACCENT := Kit.AMBER
const INK := Color("#121a21")
const WHITE := Color("#f5f1e6")
const LIGHT := Color("#bbb8ac")
const RULE := Color("#f2ead52d")
const WARN := Color("#ffb08f")
const SELECTED := Color("#1b2a34")
const L := HORIZONTAL_ALIGNMENT_LEFT
const C := HORIZONTAL_ALIGNMENT_CENTER
const R := HORIZONTAL_ALIGNMENT_RIGHT
const RACK := Rect2(30, 172, 348, 496)
const ROWS := 7
const STEP := 66
const MODELS := Rect2(405,198,849,259)
const TABS := ["机车", "车厢", "炮塔"]
const ROLES := {"combat":"炮位平车","support":"支援车","armor":"装甲车","supply":"补给车",
	"special":"特种车","bounty":"押运车","freight":"货运车"}

var _usable_only := false
var _first := 0
var _groups := false
var _hover := ""
var _hits := {}
var _previous_tab := -1
var _generation := ""
var _drag_scroll := false


func _amount(value: int) -> String:
	var s := str(absi(value))
	var index := s.length() - 3
	while index > 0:
		s = s.insert(index, ",")
		index -= 3
	return ("−" if value < 0 else "") + s


func _cash(value: int) -> String:
	return ("−" if value < 0 else "") + "$" + _amount(absi(value))


func _count(g: Control) -> int:
	return g.usable_count if _usable_only else g.ranked.size()


func _group(g: Control) -> int:
	return [g.series, g.car_group, g.gun_group][g.tab]


func _names(g: Control) -> Array:
	if g.tab == 2:
		return g.families
	var labels := ["全部"]
	labels.append_array(g.SERIES if g.tab == 0 else g.CAR_GROUPS)
	return labels


func _first_group(g: Control) -> int:
	return 0 if g.tab == 2 else -1


func _reveal(g: Control) -> void:
	var pos: int = g.ranked.find(g.part_id)
	if pos >= 0 and pos < _count(g):
		_first = clampi(_first, pos - ROWS + 1, pos)
	_first = clampi(_first, 0, maxi(0, _count(g) - ROWS))


func refresh(g: Control) -> void:
	var state := "%d/%d/%s/%s" % [g.tab, _group(g), g.ctrl.line.salt, g.sim.all_stock]
	if _generation != state:
		_first = 0
		_groups = false
		_generation = state
	if _previous_tab != g.tab:
		_usable_only = false
		_previous_tab = g.tab
	# A direct jump to an unavailable model must still disclose its reason.
	if _usable_only and not g.offers[g.part_id].available:
		_usable_only = false
	_reveal(g)
	_hover = ""
	_drag_scroll = false


func _select(g: Control, pos: int) -> void:
	if _count(g) <= 0:
		return
	var id: String = g.ranked[clampi(pos,0,_count(g)-1)]
	if g.part_id != id:
		g.part_id = id
		g.refresh()
	else:
		_reveal(g)
		g.queue_redraw()


func _slots(g: Control) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for i in g._cars().size():
		for n in int(g.sim.bundle.wagons[g._car_id(i)].turret_slots):
			out.append(Vector2i(i,n))
	return out


func _change_slot(g: Control, delta: int) -> void:
	var all := _slots(g)
	if all.is_empty():
		return
	var i := all.find(Vector2i(g.selected,g.slot))
	var point: Vector2i = all[posmod(i + delta, all.size()) if i >= 0 else 0]
	g.selected = point.x
	g.slot = point.y
	g._switch_tab(2, g.gun_group, 0, g._mounted())


func _tab(g: Control, tab: int) -> void:
	_groups = false
	_usable_only = false
	if tab == 2 and g._capacity() == 0:
		var slots := _slots(g)
		if not slots.is_empty():
			g.selected = slots[0].x
			g.slot = 0
	var focus := ""
	if tab == 0:
		focus = g._car_id(-1)
	elif tab == 2:
		focus = g._mounted()
	g._switch_tab(tab,-1,0,focus)


func _purchase(g: Control) -> void:
	if not g.buttons.apply.disabled and _count(g) > 0:
		_groups = false
		_usable_only = false
		g._apply_part()


func _back(g: Control) -> void:
	if _groups:
		_groups = false
		g.queue_redraw()
	elif g.enlarged:
		g._toggle_inspect()
	else:
		_usable_only = false
		g.set_outfitting(false)


func key(g: Control, event: InputEventKey) -> bool:
	var k := event.keycode
	if k in [KEY_ESCAPE,KEY_E]:
		_back(g)
	elif _groups:
		_groups = false
		g.queue_redraw()
	elif k in [KEY_V,KEY_SPACE]:
		g._toggle_inspect()
	elif k in [KEY_ENTER,KEY_KP_ENTER]:
		_purchase(g)
	elif k in [KEY_LEFT,KEY_RIGHT]:
		_tab(g, posmod(g.tab + (1 if k == KEY_RIGHT else -1),3))
	elif k in [KEY_PAGEUP,KEY_PAGEDOWN,KEY_UP,KEY_DOWN,KEY_HOME,KEY_END]:
		var pos: int = g.ranked.find(g.part_id)
		match k:
			KEY_HOME: pos = 0
			KEY_END: pos = _count(g) - 1
			KEY_PAGEUP: pos -= ROWS
			KEY_PAGEDOWN: pos += ROWS
			KEY_UP: pos -= 1
			KEY_DOWN: pos += 1
		_select(g,pos)
	elif g.tab == 2 and k in [KEY_BRACKETLEFT,KEY_BRACKETRIGHT]:
		_change_slot(g,-1 if k == KEY_BRACKETLEFT else 1)
	else:
		return false
	return true


func _at(point: Vector2) -> String:
	for id: String in _hits:
		if (_groups == id.begins_with("group:")) and _hits[id].has_point(point):
			return id
	return ""


func _scroll(g: Control, value: int) -> void:
	var next := clampi(value,0,maxi(0,_count(g)-ROWS))
	if _first != next:
		_first = next
		_hover = ""
		g.queue_redraw()


func _seek(g: Control, y: float) -> void:
	var n := _count(g)
	if n > ROWS:
		var fraction := (y - RACK.position.y) / RACK.size.y
		_scroll(g, roundi(fraction*n - ROWS*0.5))


func mouse(g: Control, event: InputEventMouse) -> bool:
	var point := event.position
	var hit := _at(point)
	if event is InputEventMouseMotion:
		if _drag_scroll and (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			_seek(g,point.y)
		else:
			_drag_scroll = false
			g.mouse_default_cursor_shape = Control.CURSOR_ARROW if hit == "" else Control.CURSOR_POINTING_HAND
			if _hover != hit:
				_hover = hit
				g.queue_redraw()
		return true
	if not event is InputEventMouseButton:
		return true
	if not event.pressed:
		_drag_scroll = false
		return true
	if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		if not _groups:
			var dir := -1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1
			if not g.enlarged and RACK.has_point(point):
				_scroll(g,_first+dir)
			else:
				_select(g,g.ranked.find(g.part_id)+dir)
		return true
	if event.button_index == MOUSE_BUTTON_RIGHT:
		_back(g)
		return true
	if event.button_index != MOUSE_BUTTON_LEFT:
		return true
	if _groups:
		_groups = false
		if hit.begins_with("group:"):
			_usable_only = false
			g._switch_tab(g.tab,int(hit.get_slice(":",1)))
		else:
			g.queue_redraw()
		return true
	if hit.begins_with("tab:"):
		_tab(g,int(hit.get_slice(":",1)))
	elif hit.begins_with("row:"):
		_select(g,int(hit.get_slice(":",1)))
		if event.double_click:
			_purchase(g)
	else:
		match hit:
			"back": _back(g)
			"mu": g._open_mu()
			"inspect", "picture": g._toggle_inspect()
			"action": _purchase(g)
			"get_car": _tab(g,1)
			"previous": _change_slot(g,-1)
			"next": _change_slot(g,1)
			"unmount": g._unmount()
			"all", "usable":
				_usable_only = hit == "usable"
				_first = 0
				if _usable_only and g.ranked.find(g.part_id) >= g.usable_count:
					_select(g,0)
				g.queue_redraw()
			"filter":
				_groups = true
				g.queue_redraw()
			"scroll":
				_drag_scroll = true
				_seek(g,point.y)
	return true


func _hot(id: String, r: Rect2) -> bool:
	_hits[id] = r
	return _hover == id


func _text(g: Control, value: String, x: float, y: float, size: int, color := WHITE, width := -1.0, align := L, strong := false) -> void:
	var font: Font = g.bold if strong else g.font
	var pixels := size
	while width > 0 and pixels > 12 and font.get_string_size(value,L,-1,pixels).x > width:
		pixels -= 1
	g.draw_string(font,Vector2(x,roundf(y+(font.get_ascent(pixels)-font.get_descent(pixels))*.5)),value,align,width,pixels,color)


func _rule(g: Control, x: int, y: int, w: int) -> void:
	g.draw_rect(Rect2(x,y,w,1),RULE)


func _arrow(g: Control, center: Vector2, dir: int, tone: Color, length := 8.0) -> void:
	var tip := center+Vector2(dir*length,0)
	g.draw_line(center-Vector2(dir*length,0),tip,tone,1.7,true)
	for i in [-1,1]:
		g.draw_line(tip,tip+Vector2(-dir,i)*length*.8,tone,1.7,true)


func _chip(g: Control, id: String, label: String, r: Rect2, active := false) -> void:
	var lit := _hot(id,r) or active
	if lit:
		g.draw_rect(r,Color("#ff8b3618"))
	if active:
		g.draw_rect(Rect2(r.position.x,r.end.y-2,r.size.x,2),ACCENT)
	_text(g,label,r.position.x+2,r.get_center().y,14,ACCENT if lit else WHITE,r.size.x-4,C)


func _header(g: Control) -> void:
	g.draw_rect(Rect2(0,0,1280,64),Color("#0a141de8"))
	_rule(g,32,64,1216)
	var tone := ACCENT if _hot("back",Rect2(21,9,169,45)) else WHITE
	_arrow(g,Vector2(43,32),-1,tone)
	_text(g,"返回货架" if g.enlarged else "返回车库",66,32,16,tone)
	if g._mu_available():
		_chip(g,"mu","动车组   M",Rect2(218,15,145,34),true)
	for i in 3:
		var r := Rect2(410+113*i,3,90,61)
		var hot := _hot("tab:%d"%i,r)
		if g.tab == i:
			Kit.gradient(g,r,Color("#ff8b3600"),Color("#ff8b3624"))
			g.draw_rect(Rect2(r.position.x,61,90,3),ACCENT)
		_text(g,TABS[i],r.position.x,32,20,ACCENT if hot or g.tab==i else LIGHT,90,C,true)
	var inspect := "缩小  V" if g.enlarged else "放大  V"
	if g.tab == 2 and g._capacity() >= int(g._section()[g.part_id].slots_required):
		inspect = "整车  V" if g.enlarged else "单看炮塔 V"
	_chip(g,"inspect",inspect,Rect2(810,16,95,31))
	_text(g,"试用资金 · 不计战绩" if g.sim.all_stock else "可用军费",906,32,14,LIGHT,184,R)
	_text(g,_cash(g.quote.remaining_budget),1095,32,25,WHITE if g.quote.remaining_budget>=0 else WARN,145,R,true)


func _tag(g: Control, item: Dictionary, offer: Dictionary) -> String:
	if not offer.available:
		if g.tab==0 and offer.reason.begins_with("超重") and not offer.current and g.quote.depart_weight>g.quote.max_traction_weight:
			return "换后仍超 " + _amount(ceili(offer.quote.depart_weight-offer.quote.max_traction_weight))
		return offer.reason
	if g.tab == 0:
		if g.quote.depart_weight>g.quote.max_traction_weight:
			var spare := int(offer.quote.max_traction_weight-offer.quote.depart_weight)
			return "换后余 %s    ·    %d km/h" % [_amount(spare),item.max_speed_kmh]
		if g.quote.post_dropoff_pickup_weight>g.quote.max_traction_weight:
			return "接罐后 " + _comparison_headroom(offer.quote,true)
		return "%s    %d km/h" % [g.PROPULSION[item.propulsion],item.max_speed_kmh]
	if g.tab == 1:
		var spec := "%d 炮位" % item.turret_slots if item.turret_slots else "重量 "+_amount(item.weight)
		return "%s    %s"%[ROLES[item.role],spec]
	return "%s  ·  %s  ·  %d 槽" % [item.family,g.CONTROL_NAMES[item.control],item.slots_required]


func _state(g: Control, offer: Dictionary) -> String:
	if offer.current:
		return "已装"
	if offer.available:
		return "可加挂" if g.tab == 1 else "可换"
	var reason: String = String(offer.get("reason", ""))
	if reason.contains("还差"):
		return "资金不足"
	if reason.contains("解锁"):
		return "未解锁"
	if reason.begins_with("超重"):
		return "出库超重"
	if reason.contains("轨道"):
		return "轨道不足"
	return "暂不可用"


func _row(g: Control, index: int, y: int) -> void:
	var r := Rect2(30,y,344,STEP)
	var id: String = g.ranked[index]
	var item: Dictionary = g._section()[id]
	var offer: Dictionary = g.offers[id]
	var chosen: bool = id == g.part_id
	var hot := _hot("row:%d"%index,r)
	if chosen:
		g.draw_rect(r,SELECTED)
		g.draw_rect(Rect2(30,y,5,STEP),ACCENT)
	elif hot:
		g.draw_rect(r,Color("#15242e"))
	else:
		_rule(g,30,y+STEP-1,344)
	var tone := WHITE if offer.available else LIGHT
	var detail := LIGHT
	if not offer.available:
		detail = WARN
	var tint := Color.WHITE if offer.available or chosen else Color("#acb3b8")
	g._side(id,Rect2(39,y+14,72,39),tint)
	_text(g,item.name,122,y+21,16,tone,165,L,true)
	_text(g,_tag(g,item,offer),122,y+46,14,detail,173)
	_text(g,_cash(offer.price) if offer.price else "配发",292,y+24,17,tone,71,R,true)
	var state_tone := WARN if not offer.available else (ACCENT if not offer.current else WHITE)
	if offer.current or offer.available:
		_text(g,_state(g,offer),292,y+47,13,state_tone,71,R,true)
	elif offer.reason.contains("解锁"):
		var p := Vector2(352,y+46)
		g.draw_arc(p-Vector2(0,2),4,PI,TAU,10,LIGHT,1.4,true)
		g.draw_rect(Rect2(p-Vector2(6,2),Vector2(12,9)),LIGHT,false,1.5)
		g.draw_line(p+Vector2(0,1),p+Vector2(0,4),LIGHT,1.5)


func _rack(g: Control) -> void:
	_text(g,"军备库",32,106,24,WHITE,132,L,true)
	_chip(g,"all","全部",Rect2(225,88,56,32),not _usable_only)
	_chip(g,"usable","可用 %d" % g.usable_count,Rect2(288,88,84,32),_usable_only)
	var names := _names(g)
	var group: int = _group(g)-_first_group(g)
	var title: String = "细分" if group == 0 else names[group]
	_chip(g,"filter",title+"  ▾",Rect2(30,136,88,27),_groups or group>0)
	_text(g,("双机合价" if g.tab==0 and g.quote.rear_loco else "按价格升序")+"  ↑",132,150,14,LIGHT,124)
	_text(g,"%d / %d 可用"%[g.usable_count,g.ranked.size()],255,150,14,LIGHT,113,R)
	_rule(g,30,169,344)
	var count := _count(g)
	var y := 173
	for i in range(_first,mini(count,_first+ROWS)):
		if not _usable_only and i == g.usable_count:
			g.draw_rect(Rect2(30,y,344,32),Color("#142530"))
			_text(g,"暂不可用",39,y+16,14,LIGHT,211)
			y += 32
		_row(g,i,y)
		y += STEP
	if count == 0:
		_text(g,"此分类暂无可用装备",30,246,17,LIGHT,344,C)
		_text(g,"点「全部」查看原因",30,279,14,LIGHT,344,C)
	elif count > ROWS:
		var scroll := Rect2(374,RACK.position.y,13,RACK.size.y)
		var active := _hot("scroll",scroll)
		var per_row := scroll.size.y/count
		g.draw_rect(Rect2(379,scroll.position.y,3,scroll.size.y),Color("#243341"))
		g.draw_rect(Rect2(378,scroll.position.y+per_row*_first,5,per_row*ROWS),ACCENT if active else Color("#648094"))
	_text(g,"↑ ↓  选择     ·     双击装配     ·     Esc 返回",34,695,14,LIGHT,340)


func _group_popup(g: Control) -> void:
	var names := _names(g)
	var start := _first_group(g)
	var width := 212
	g.draw_rect(Rect2(27,168,width+6,36*names.size()+6),Color("#04090df2"))
	for i in names.size():
		var r := Rect2(30,171+36*i,width,36)
		var active := _hot("group:%d"%(i+start),r) or _group(g) == i+start
		g.draw_rect(r,Color("#27445b") if active else Color("#101e2b"))
		_text(g,names[i],46,r.get_center().y,16,ACCENT if active else WHITE,width-25,L,active)


func _fitting(g: Control, item: Dictionary) -> Dictionary:
	if g.tab != 2 or g.enlarged or g._capacity() < int(item.slots_required):
		return {}
	var mounts: Array = g._cars()[g.selected].turrets.duplicate()
	# A selected slot can be the second half of an already fitted gun.
	# Preserve its actual pivot and neighbours instead of refitting it there.
	var start: int
	if g.offers[item.id].current:
		start = mounts.rfind(item.id,mini(g.slot,mounts.size()-1))
	else:
		start = g._replace_mount(mounts,item.id)
	return {"mounts":mounts,"start":start,"span":int(item.slots_required)}


func _host(g: Control, trial: Dictionary) -> void:
	if g._capacity() == 0:
		_chip(g,"get_car","先选购炮位车厢  →",Rect2(1019,107,219,37))
		return
	g.draw_rect(Rect2(855,104,383,40),Color("#0a141de6"))
	var status := "第 %d 车    %s    %d / %d 槽"%[g.selected+1,g.sim.bundle.wagons[g._car_id(g.selected)].name,g.slot+1,g._capacity()]
	_text(g,status,894,124,15,WHITE,305,C,true)
	for n in 2:
		var r := Rect2(855+n*344,104,39,40)
		var hot := _hot("previous" if n==0 else "next",r)
		_arrow(g,r.get_center(),-1 if n==0 else 1,ACCENT if hot else WHITE)
	if trial.is_empty():
		_text(g,"仅看炮塔    ·    需 %d 槽车厢"%g._section()[g.part_id].slots_required,855,164,14,WARN,383,R)
	else:
		var offer: Dictionary = g.offers[g.part_id]
		var label := "已装" if offer.current else ("试装" if offer.available else "仅预览")
		var hue := ACCENT if offer.available or offer.current else WARN
		var capacity: int = g._capacity()
		_text(g,label,855,164,14,hue,375-capacity*32,R)
		for i in capacity:
			var lit: bool = i >= trial.start and i < trial.start+trial.span
			g.draw_rect(Rect2(1238-(capacity-i)*32,162,29,4),hue if lit else Color("#536979"))
	if not g._mounted().is_empty():
		_chip(g,"unmount","卸下现有炮塔",Rect2(1102,457,136,32))


func _shade(g: Control, x: float, y: float, w: float, h: float, start: Color, end: Color) -> void:
	g.draw_polygon(PackedVector2Array([Vector2(x,y),Vector2(x+w,y),Vector2(x+w,y+h),Vector2(x,y+h)]),PackedColorArray([start,end,end,start]))


func _background(g: Control, ppm: float, rail_y: float, stand: bool) -> void:
	g.draw_rect(Rect2(0,0,1280,720),Color("#0a131a"))
	var k := .95 if stand else minf(1.15,ppm*.024)
	var x := -690.0*k
	var y := rail_y-628*k
	while x<1280:
		g.draw_texture_rect_region(HALL,Rect2(x,y,1967*k,724*k),Rect2(104,0,1967,724),Color("#93999f"))
		x += 1967*k
	g.draw_rect(Rect2(0,0,1280,rail_y),Color("#17395140"))
	Kit.gradient(g,Rect2(0,51,1280,230),Color("#060f18e0"),Color("#0d1c2a16"))
	Kit.gradient(g,Rect2(0,rail_y-92,1280,144),Color("#080f1700"),Color("#0a1119"))
	g.draw_rect(Rect2(0,rail_y+52,1280,668-rail_y),Color("#0a131a"))
	if not g.enlarged:
		g.draw_rect(Rect2(0,0,377,720),Color("#0a141cf4"))
		_shade(g,377,0,280,720,Color("#0a141cf4"),Color("#0a141c00"))


func _rail(g: Control, ppm: float, rail_y: float) -> void:
	var left := 0.0 if g.enlarged else 390.0
	var width := ppm*18.0*.63
	var h := ppm*.345
	var x := left
	while x < 1280:
		g.draw_texture_rect_region(TRACK,Rect2(x,rail_y,width,h),Rect2(306,584,1520,36))
		x += width
	g.draw_rect(Rect2(left,rail_y,1280-left,maxf(.46,ppm*.023)),Color("#bfc3bd8c"))
	if not g.enlarged:
		_shade(g,left,rail_y,34,h,Color("#09131e"),Color("#09131e00"))


func _showpiece(g: Control, item: Dictionary, trial: Dictionary) -> void:
	var stand: bool = g.tab == 2 and trial.is_empty()
	var id: String = item.id if trial.is_empty() else g._car_id(g.selected)
	var wagon: Dictionary = g.sim.bundle.wagons.get(id,{})
	var mounts: Array = trial.get("mounts",[])
	var close: bool = g.enlarged
	var center := 640.0 if close else 799.0
	var rail_y := 498.0 if close else 434.0
	var size: Vector2 = Vector2.ZERO if stand else g._dimensions(id)
	var ppm := 34.0
	if not stand:
		var multiplier := 1.25 if g.tab==0 else 1.0
		ppm = minf((1060.0 if close else 772.0)/size.x,(305.0 if close else 218.0)/(size.y*multiplier))
		ppm = minf(ppm,640.0/(size.x*.5+2.16) if close else 51.0)
		if not trial.is_empty():
			var fitted: Rect2 = g._mount_bounds(Rect2(Vector2.ZERO,size*ppm),wagon,mounts)
			ppm *= minf(1.0,236.0/fitted.size.y)
	_background(g,ppm,rail_y,stand)
	_hot("picture",Rect2(0,120,1280,421) if close else MODELS)
	if stand:
		var width := 882.0 if close else 623.0
		var sy := rail_y - width*.058
		var shelf := Rect2((640.0 if close else 816.0)-width*.5,sy,width,width*.054)
		# A stationary service bench, separate from the wheeled fitting preview.
		var ground := shelf.end.y + width*.023
		for i in 4:
			g.draw_rect(Rect2(shelf.position.x+width*.015+i*3,ground-3-i,width*.97-i*6,7+i*2),Color("#02030535"))
		for u in [.09,.36,.64,.91]:
			var foot := Vector2(shelf.position.x+width*u,ground)
			var leg := Rect2(foot.x-width*.037,shelf.end.y-5,width*.074,ground-shelf.end.y+5)
			g.draw_texture_rect_region(Foreground.ART,leg,Rect2(220,651,112,46),Color("#77777b"))
			g.draw_rect(Rect2(leg.position.x-3,ground-3,leg.size.x+6,4),Color("#171a1c"))
			g.draw_line(foot+Vector2(-leg.size.x*.5,-3),foot+Vector2(leg.size.x*.5,-3),Color("#786e5d"),1.3)
			Kit.gradient(g,leg,Color("#060506ed"),Color("#06050600"))
		g.draw_texture_rect_region(Foreground.ART,shelf,Rect2(10,620,1519,82))
		var max_size := Vector2(737,272) if close else Vector2(485,201)
		var mount := Rect2((640.0 if close else 829.0)-max_size.x*.5,sy+width*.016-max_size.y,max_size.x,max_size.y)
		g._side(item.id,mount,Color(1.14,1.14,1.14),true)
		return
	var w := size.x*ppm
	var h := size.y*ppm
	var x := center-w*.5
	var body := Rect2(x,rail_y-h,w,h)
	body.position.y += ScaleModel.margins(id).y*w/g._crop_size(id).x
	# The same wheel datum and 1.75 m fitter determine the entire scene scale.
	g.draw_set_transform(Vector2(0,rail_y*1.21+ppm*.19),0,Vector2(1,-.21))
	g._side(id,body,Color(.62,.76,.84,.18),true)
	g.draw_set_transform(Vector2.ZERO)
	_rail(g,ppm,rail_y)
	for i in 4:
		g.draw_rect(Rect2(x+i*.025*w,rail_y-2,(1.0-i*.05)*w,5.0-i),Color("#01020335"))
	var painted: Rect2 = g._side(id,body,Color(1.13,1.13,1.13),true)
	if wagon.get("turret_slots",0) > 0:
		g._draw_mounts(painted,wagon,mounts,false)
	var f := ScaleModel.PERSON*ppm/565.0
	var feet := Vector2(minf(1278-271*f,x+w+1.12*ppm),rail_y+.34*ppm)
	g.draw_set_transform(feet,0,Vector2(1,.095))
	g.draw_circle(Vector2.ZERO,268*f,Color("#020608a6"),true,-1,true)
	g.draw_set_transform(feet,0,Vector2(-1,1))
	g.draw_texture_rect_region(Foreground.ART,Rect2(-265*f,-571*f,536*f,577*f),Foreground.FITTER,Color(1.17,1.17,1.17))
	g.draw_set_transform(Vector2.ZERO)


func _metric(g: Control, x: float, title: String, value: String, unit := "") -> void:
	_text(g,title,x,527,15,LIGHT,190)
	var px := 19 if value.length()>8 else 27
	_text(g,value,x,560,px,WHITE,184,L,true)
	if not unit.is_empty():
		var spacing: float = g.bold.get_string_size(value,L,-1,px).x
		_text(g,unit,x+spacing+8,563,15,LIGHT)


func _subtitle(g: Control, m: Dictionary) -> String:
	if g.tab == 0:
		# Keep the full name after the model code, including spaces.
		var label := String(m.name)
		return label.substr(label.find(" ") + 1)+("    /    双机同步更换" if g.quote.rear_loco else "")
	if g.tab == 2:
		return "%s    ·    %s"%[m.family,g.CONTROL_NAMES[m.control]]
	var types: PackedStringArray = []
	for fuel in m.get("compatible",[]):
		types.append(g.PROPULSION[fuel])
	return ROLES[m.role]+("    ·    "+"/".join(types) if not types.is_empty() else "")


func _details(g: Control, m: Dictionary, offer: Dictionary, trial: Dictionary) -> void:
	var id: String = m.id
	var note := ""
	_text(g,String(m.name).get_slice(" ",0) if g.tab==0 else m.name,423,122,68 if g.tab==0 else 39,WHITE,422,L,true)
	_text(g,_subtitle(g,m),425,177 if g.tab==0 else 161,18,WHITE,630,L,true)
	match g.tab:
		0:
			var gun: Dictionary = g.sim.bundle.turrets[m.builtin_turret_id]
			note = "车载武器    "+gun.name
			if m.has("mount_reload"):
				var gun_mount: Dictionary = g.sim._loco_turrets(m)[0]
				var shots := " × %d" % gun_mount.burst_count if gun_mount.burst_count > 1 else ""
				note = "%s    %s    伤害 %d%s    射程 %d u    装填 %.2f 秒" % [gun.name,g.CONTROL_NAMES[gun.control],gun_mount.damage,shots,gun_mount.range,gun_mount.reload_sec]
				_text(g,note,423,458,15,WHITE,813,L,true)
				note = m.trait_text
				if m.get("saltline_assist",0) > 0:
					note += "     /     盐场助牵 +" + _amount(m.saltline_assist)
				if m.has("regen_fraction") and m.trait != "croc":
					note += "     /     " + ("制动回收上限 %d%%" % roundi(m.regen_fraction*100) if m.regen_fraction > 0.0 else "常规制动不回电")
			elif not m.get("trait_text","").is_empty():
				note += "      /      " + ("在渔浦交客 12，另领运输津贴 $300" if g.ctrl.line.salt and m.get("trait","")=="reserve" else m.trait_text)
			elif m.get("saltline_assist",0)>0:
				note += "      /      盐场助牵 +"+_amount(m.saltline_assist)
			_metric(g,423,"最高时速",str(int(m.max_speed_kmh)),"km/h")
			_metric(g,628,"额定功率",_amount(m.power_kw),"kW")
			_metric(g,833,"牵引上限",_amount(offer.quote.max_traction_weight))
			_metric(g,1038,"耐久",str(int(m.max_hp)))
		1:
			note = m.get("notes","")
			if m.role == "support":
				note = "车速 ≤ 20 km/h 时，全列每秒修复 %d" % m.repair_rate
			elif m.role == "combat":
				note = "平车    ·    可安装 %d 槽炮塔" % m.turret_slots
			elif m.role in ["supply","freight","bounty","armor"] or m.get("effect","")=="tractor":
				note = g._wagon_tag(m)
			_metric(g,423,"车厢重量",_amount(m.weight))
			_metric(g,628,"耐久",str(int(m.max_hp)))
			_metric(g,833,"炮位",str(int(m.turret_slots)),"槽")
			_metric(g,1038,"车身高度","%.2f"%ScaleModel.HEIGHT[id],"m")
		2:
			note = m.perk
			_host(g,trial)
			if m.has("display"):
				var aux: bool = m.damage == 0
				_metric(g,423,"效果" if aux else "伤害",m.display[0])
				_metric(g,628,"范围" if aux else "射程",m.display[1],"" if aux else "u")
				_metric(g,833,"间隔" if aux else "再备",m.display[2])
				_metric(g,1038,"炮位",str(int(m.slots_required)),"槽")
			else:
				var damage := "%d" % m.damage
				if m.get("burst_count",1)>1:
					damage += " × %d" % m.burst_count
				_metric(g,423,"伤害",damage)
				_metric(g,628,"射程",_amount(m.range),"u")
				_metric(g,833,"装填","%.2f"%m.reload_sec,"秒")
				_metric(g,1038,"占用炮位",str(int(m.slots_required)),"槽")
	var calibrated: bool = g.tab == 0 and m.has("mount_reload")
	_text(g,note,423,483 if calibrated else 471,15,ACCENT if calibrated else LIGHT,660 if g.tab==2 else 813)
	_rule(g,423,498,817)


func _inspection(g: Control, item: Dictionary) -> void:
	_text(g,item.name,35,108,30,WHITE,518,L,true)
	_text(g,"点击模型返回",986,108,16,ACCENT,250,R)
	var info := _subtitle(g,item)
	if g.tab == 0:
		var drive: Dictionary = g._drive_preview(item)
		if item.has("tractive_kn"):
			_text(g,item.notes,37,525,17,WHITE,1195,C)
			info = "%s    /    机重 %d t    基准牵引 %d kN" % [item.prototype,item.mass_t,item.tractive_kn]
		info += "    /    整列 %.0f t    起步 %.2f    制动 %.2f m/s²"%[drive.mass_t,drive.accel/g.sim.Drive.RATE,drive.brake/g.sim.Drive.RATE]
	elif g.tab == 1:
		info += "    /    车高 %.2f m    车长约 %.1f m    自重 %d"%[ScaleModel.HEIGHT[item.id],g._dimensions(item.id).x,item.weight]
	else:
		if item.has("display"):
			info += "    /    %s    ·    重 %d"%[item.perk,item.weight]
		else:
			info += "    /    穿透 %.2f    炮重 %d    占用 %d 槽"%[item.armor_pierce,item.weight,item.slots_required]
	_text(g,info,37,558,17,LIGHT,1195,C)


func _comparison_delta(g: Control, q: Dictionary) -> String:
	var difference := int(q.get("remaining_budget", 0)) - int(g.quote.remaining_budget)
	if difference > 0:
		return "省下 " + _cash(difference)
	if difference < 0:
		return "多付 " + _cash(-difference)
	return "差价 $0"


func _comparison_headroom(q: Dictionary, post: bool) -> String:
	var weight := float(q.get("post_dropoff_pickup_weight" if post else "depart_weight", 0.0))
	var spare := float(q.get("max_traction_weight", 0.0)) - weight
	if spare >= 0.0:
		return "余 " + _amount(roundi(spare))
	return "超 " + _amount(roundi(-spare)) + (" · 限速 15" if post else "")


func _payment(g: Control, offer: Dictionary) -> void:
	var x := 37 if g.enlarged else 423
	_rule(g,x,591,1240-x)
	var box := Rect2(980,618,260,61)
	if _count(g) == 0:
		_text(g,"无匹配的可用装备",x,608,16,LIGHT,546)
		g.draw_rect(box,Color("#1a2832"))
		_text(g,"暂无可用装备",1002,649,18,LIGHT,204,L,true)
		return
	var q: Dictionary = offer.quote
	if offer.current:
		_text(g,"当前机车" if g.tab == 0 else "当前已装",x,608,16,LIGHT,240,L,true)
	else:
		var price_label: String = ["双机价" if g.quote.rear_loco else "换装价","加挂价","换装价"][g.tab]
		_text(g,price_label+"    "+(_cash(offer.price) if offer.price else "配发"),x,608,16,LIGHT,168,L,true)
		if not q.is_empty():
			_text(g,_comparison_delta(g,q),x+171,608,17,ACCENT,260,L,true)
	if q.is_empty():
		_text(g,"无有效报价",x,655,15,WARN,536,L,true)
	else:
		var cash_after := int(q.remaining_budget)
		_text(g,"当前资金" if offer.current else "装配后",x,655,15,LIGHT,62)
		_text(g,_cash(cash_after),x+62,655,20,WHITE if cash_after>=0 else WARN,98,L,true)
		var outbound := _comparison_headroom(q,false)
		if q.depart_weight==q.post_dropoff_pickup_weight:
			_text(g,"出库及接罐后",x+171,655,15,LIGHT,108)
			_text(g,outbound,x+286,655,16,WARN if outbound.begins_with("超") else WHITE,155,L,true)
		else:
			_text(g,"出库",x+171,655,15,LIGHT,50)
			_text(g,outbound,x+211,655,16,WARN if outbound.begins_with("超") else WHITE,102,L,true)
			_text(g,"接罐后",x+318,655,15,LIGHT,51)
			var pickup := _comparison_headroom(q,true)
			_text(g,pickup,x+376,655,16,WARN if pickup.begins_with("超") else WHITE,160,L,true)


	if g.buttons.apply.disabled:
		g.draw_rect(box,Color("#1a2832"))
		_text(g,_state(g,offer),1002,637,19,WARN if not offer.available else LIGHT,207,L,true)
		if not offer.available:
			var reason: String = "换机车或减载" if offer.reason.begins_with("超重") else offer.reason
			_text(g,reason,1002,660,14,WARN,218,L)
		elif offer.current:
			_text(g,"当前编组",1002,660,13,LIGHT,208,L)
	else:
		Kit.departure(g,box,_hot("action",box))
		var short: String = String(g._section()[g.part_id].name).get_slice(" ",0)
		_text(g,["换成 %s","加挂 %s","装用 %s"][g.tab] % short,1002,649,20,INK,132,L,true)
		_text(g,"ENTER",1136,649,14,INK,56,C,true)



func draw(g: Control) -> void:
	_hits.clear()
	var item: Dictionary = g._section()[g.part_id]
	var offer: Dictionary = g.offers[g.part_id]
	var trial := _fitting(g,item)
	_showpiece(g,item,trial)
	_header(g)
	if g.enlarged:
		_inspection(g,item)
	else:
		_rack(g)
		_details(g,item,offer,trial)
	_payment(g,offer)
	if _groups:
		_group_popup(g)
