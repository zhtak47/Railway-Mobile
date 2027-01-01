extends RefCounted
## Six-car workshop in the shared depot. Ordinary cars stay in the host's
## loadout, so changing platform never discards an unfinished train.
const Kit := preload("res://view/battle/field_kit.gd")
const MU := preload("res://sim/train/mu.gd")
const MuField := preload("res://view/battle/mu_field.gd")
const SIDE := preload("res://assets/mu/fleet_side.png")
const PODS := preload("res://assets/mu/pods.png")
const Turrets := preload("res://view/battle/depot_turrets.gd")
const SLOT := Vector2(1408,288)
const PAD := 6.0
# Side height / length, then the roof bearing measured down from the
# silhouette as a fraction of its height. Cab and coach hardware can differ.
const PROFILES := [
	Vector3(.178,.116,.116), # PA2
	Vector3(.158,.020,.020), # CRH2A
	Vector3(.185,.061,.069), # ED4M
	Vector3(.175,.120,.124), # VT642
	Vector3(.171,.020,.020), # E200
	Vector3(.182,.027,.032), # E301
	Vector3(.175,.089,.090), # VOY
	Vector3(.181,.056,.066), # B82500
	Vector3(.165,.039,.044), # C395
	Vector3(.167,.053,.048), # ICE
	Vector3(.175,.036,.091), # KTX
	Vector3(.181,.034,.025)  # CRH5
]
const PREVIEW_HEIGHT := 117.0
const BOXES := [Rect2(42,230,570,311),Rect2(640,234,577,308),Rect2(39,719,574,329),Rect2(638,753,578,296)]
const PLANS := {"starter":"首趟","ref":"对称重炮","wren":"18 轻机枪","twin_cannon":"6 双格","paired":"2 + 1","heavy_howitzer":"6 重炮","empty":"清空本组"}
const DARK := Color("#0a131a")
const DECK := Color("#16242f")
const LINE := Color("#344754")
const WHITE := Color("#f4f0e5")
const DIM := Color("#b0c4d0")
const GOLD := Kit.AMBER
const TEAL := Color("#96e2d7")
const RED := Color("#ff9078")
const MID := HORIZONTAL_ALIGNMENT_CENTER
const RIGHT := HORIZONTAL_ALIGNMENT_RIGHT
const ROWS := 8

var active := false
var large := false
var groups := []
var tab := 0
var page := 0
var part := "cannon"
var index := 0
var slot := 0
var tier := 0
var history := []
var hits := {}
var hot := ""
var note := ""
var _place_p := -1
var _place_sig: Array = []


func open(saved := []) -> void:
	active = true
	large = false
	note = ""
	hot = ""
	if not saved.is_empty() and groups != saved:
		groups = saved.duplicate(true)
		index = 0
		slot = 0
		history.clear()
	if groups.is_empty():
		groups = [MU.preset("CRH2A")]


func name_label() -> String:
	var names := PackedStringArray()
	for group in groups:
		names.append(MU.unit(group.train).name)
	return " + ".join(names)


func refresh(g) -> void:
	tier = MU.tier(g.ctrl.line.history,g.sim.all_stock)
	g.quote = MU.quote(groups,tier)
	g.quote.remaining_budget += g.ctrl.line.funds()
	if not g.ctrl.line.free_mode and not g.sim.all_stock:
		g.quote.can_depart = false
		g.quote.errors.assign(["海津正式首胜后开放动车组，可先试用"])
	g.quote.bounty_reward = g.quote.insured
	g.depart_btn.disabled = not g.quote.can_depart
	g.depart_btn.text = "试用发车" if g.sim.all_stock else "出发"


func _catalog() -> Array:
	if tab == 0: return MU.units()
	var entries := []
	for x in MU.items():
		if x.gun == (tab == 1): entries.append(x)
	return entries


func _edit(g, action: String, id := "") -> void:
	var before := {"groups":groups.duplicate(true),"index":index,"slot":slot}
	var group: Dictionary = groups[index]
	match action:
		"pair":
			if groups.size() >= 4:
				note = "已满 4 组，K 不能再重联。"
				return
			var source_label: String = "ABCD"[index]
			groups.append(group.duplicate(true))
			index = groups.size() - 1
			note = "已复制 %s 组，新尾组为 %s。" % [source_label, "ABCD"[index]]
		"detach":
			if groups.size() == 1:
				note = "只有 1 组，没有可摘下的尾组。"
				return
			var tail: String = "ABCD"[groups.size() - 1]
			groups.pop_back()
			index = mini(index, groups.size() - 1)
			note = "已摘下 %s 组，正在整备 %s 组。" % [tail, "ABCD"[index]]
		"plan":
			groups[index] = MU.preset(group.train, id)
			slot = 0
			note = "已用「%s」替换 %s 组装备。" % [PLANS[id], "ABCD"[index]]
		"train":
			group.train = id
		"supply":
			var unit := MU.unit(group.train)
			var replacement := "w_generator" if unit.elec > 0 else "w_diesel"
			var replaced := 0
			for mount in group.mounts:
				var feed: String = MU.item(mount.id).get("feeds", "")
				if feed != "" and unit[feed] <= 0:
					mount.id = replacement
					replaced += 1
			if replaced > 0:
				note = "已把 %d 个冲突舱换为 %s，保留其余装备，可 Z 撤销。" % [replaced, MU.item(replacement).name]
		"remove":
			var removed := MU.at(group, slot)
			if removed.is_empty():
				note = "此处没有装备。"
				return
			var removed_item := MU.item(removed.id)
			if not MU.remove_at(group, slot):
				return
			note = "已卸下 %s，腾出 %d 格。" % [removed_item.name, int(removed_item.size)]
		"install":
			var picked := MU.item(part)
			if not MU.place(group, part, slot):
				note = "%s 装不下，请在同一节车上腾出连续空位。" % picked.name
				return
			var landing := int(group.mounts.back().p)
			slot = landing
			note = "已装入 %s（%d 格）→ %02d 车 %02d 位。" % [picked.name, int(picked.size), landing / 3 + 1, landing % 3 + 1]
	if before.groups != groups:
		history.push_back(before)
		if history.size() > 48: history.pop_front()
		g.ctrl.sound.play_sfx("couple_clank",0.02)


func _activate(g, key: String, twice := false, right := false) -> void:
	var id := key.get_slice(":",1)
	note = ""
	match key.get_slice(":",0):
		"exit":
			if not large:
				g.close_mu()
				return
			large = false
		"zoom": large = not large
		"next": slot = posmod(slot+3,18)
		"prev": slot = posmod(slot-3,18)
		"terminal":
			g.open_terminal()
			return
		"funds":
			if g.sim.all_stock:
				note = "试用中不继承资金；N 已停用。"
			elif g.ctrl.line.free_mode:
				g.ctrl.line.toggle_funds()
				note = ("已计入继承款 $%d。" % g.ctrl.line.funds()) if g.ctrl.line.inherit else "本趟不使用继承款。"
		"save":
			if g.sim.all_stock:
				note = "试用中不能保存为自制编组；退出试用后再存。"
			elif not g.ctrl.line.free_mode:
				note = "仅自制关卡可保存编组；本趟沿用发车时编组。"
			elif not g.quote.can_depart:
				note = "整备未通过，暂不能保存；原计划保留。"
			else:
				note = "已保存为自制关卡编组。" if g.ctrl.line.save_free_plan() else "保存失败，原计划保留。"
		"trial":
			g._toggle_stock()
			return
		"brief":
			g._open_dispatch()
			return
		"resume":
			if id != "":
				if not g.ctrl.line.saves[int(id)].is_empty(): g.ctrl.line.brief(int(id))
			elif g.ctrl.line.resume_label() != "":
				g.ctrl.line.resume()
			return
		"depart":
			if g.quote.can_depart: g.ctrl._depart_from_garage()
			return
		"difficulty": g._choose_difficulty((g.difficulty_index+1)%4)
		"route":
			g._select_route(int(id))
			return
		"tab","open_tab":
			tab = int(id)
			page = 0
			if tab != 0 and MU.item(part).gun != (tab == 1): part = _catalog()[0].id
		"page": page = posmod(page+int(id),ceili(_catalog().size()/float(ROWS)))
		"row":
			if tab == 0: _edit(g,"train",id)
			else:
				part = id
				if twice: _edit(g,"install")
		"group","bank": index = int(id)
		"slot","roof":
			index = int(id)/18
			slot = int(id)%18
			if right: _edit(g,"remove")
			elif twice and tab != 0: _edit(g,"install")
		"plan": _edit(g,"plan",id)
		"pair","detach","remove","supply": _edit(g,key)
		"install":
			if tab != 0: _edit(g,key)
		"undo":
			if not history.is_empty():
				var before: Dictionary = history.pop_back()
				groups = before.groups
				index = before.index
				slot = before.slot
				note = "已撤销上步，当前 %s 组。" % "ABCD"[index]
	g.refresh()


func key(g, event: InputEventKey) -> void:
	var code := event.keycode
	if large and code not in [KEY_V,KEY_ESCAPE,KEY_LEFT,KEY_RIGHT,KEY_M,KEY_PAGEUP,KEY_PAGEDOWN]: return
	if code in [KEY_PAGEUP,KEY_PAGEDOWN]:
		_activate(g,"group:%d"%posmod(index+(-1 if code==KEY_PAGEUP else 1),groups.size()))
		return
	if g.ctrl.line.salt and code in [KEY_1,KEY_2,KEY_3,KEY_4]:
		_activate(g,"route:%d"%(code-KEY_1))
		return
	var action: String = {KEY_M:"exit",KEY_ESCAPE:"exit",KEY_V:"zoom",KEY_LEFT:"prev",KEY_RIGHT:"next",
		KEY_I:"brief",KEY_Q:"terminal",KEY_K:"pair",KEY_J:"detach",KEY_P:"save",KEY_Z:"undo",KEY_DELETE:"remove",KEY_BACKSPACE:"remove",
		KEY_E:"install",KEY_C:"resume:0",KEY_L:"resume:1",KEY_SPACE:"depart",KEY_ENTER:"depart",KEY_KP_ENTER:"depart"}.get(code,"")
	if action != "": _activate(g,action)


func mouse(g, event: InputEventMouse) -> void:
	var hit := ""
	for id: String in hits:
		if hits[id].has_point(event.position):
			hit = id
			break
	if hot != hit:
		hot = hit
		g.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if hot != "" else Control.CURSOR_ARROW
		g.queue_redraw()
	if not event is InputEventMouseButton or not event.pressed: return
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN:
			var up: bool = event.button_index == MOUSE_BUTTON_WHEEL_UP
			if not large and event.position.x < 310: _activate(g,"page:-1" if up else "page:1")
			else: _activate(g,"prev" if up else "next")
		MOUSE_BUTTON_LEFT:
			if hit != "": _activate(g,hit,event.double_click)
		MOUSE_BUTTON_RIGHT:
			if hit.begins_with("slot:") or hit.begins_with("roof:"): _activate(g,hit,false,true)


func _text(g, label: String, x: float, y: float, px := 16, color := WHITE, w := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT, bold := false) -> void:
	g._text(label,x,y+px*.36,px,color,w,align,bold)


func _button(g, id: String, label: String, box: Rect2, selected := false, enabled := true, px := 15) -> void:
	if enabled: hits[id] = box
	var over := hot == id and enabled
	if selected or over or id in ["install","supply","funds","save"]:
		Kit.tab_plate(g,box,Color("#463729") if selected else (Color("#294050") if over else DECK),GOLD if selected else (DIM if over else LINE),6)
	elif id.begins_with("bank:"):
		g.draw_rect(box,DECK)
	else:
		g.draw_line(Vector2(box.end.x,box.position.y+9),box.end-Vector2(0,9),LINE)
	_text(g,label,box.position.x,box.get_center().y,px,GOLD if selected else (WHITE if enabled else Color("#728692")),box.size.x,MID,selected)


func _header(g) -> void:
	g.draw_rect(Rect2(0,0,1280,63),DARK)
	_button(g,"exit","‹   常规车库   M",Rect2(20,12,138,39))
	var line = g.ctrl.line
	_text(g,"02    海津动车组" if line.salt else "01    松川动车组",177,31,21,WHITE,-1,0,true)
	if line.salt:
		var route: String = g.sim.bundle.level.routes[line.route].label
		_button(g,"brief","I  简报   ·   %s"%route,Rect2(358,12,202,39))
		for i in 4:
			_button(g,"route:%d"%i,str(i+1),Rect2(568+38*i,12,34,39),i==line.route)
	else:
		_button(g,"brief","I   行车简报",Rect2(358,12,358,39))
	_button(g,"difficulty",SimulationWorld.DIFFICULTIES[g.difficulty_index].name,Rect2(730,12,86,39))
	_button(g,"terminal","Q  行动选择",Rect2(825,12,107,39))
	var resume: String = line.resume_label()
	_button(g,"resume",resume if resume != "" else "无续行",Rect2(940,12,103,39),false,resume!="")
	_button(g,"trial","试用中  ·  不计战绩" if g.sim.all_stock else "试用全部装备",Rect2(1052,12,207,39),g.sim.all_stock)


func _shelf(g) -> void:
	g.draw_rect(Rect2(20,75,282,545),DARK)
	for i in 3:
		_button(g,"tab:%d"%i,["车系 12","炮塔 %d"%MU.items().filter(func(i): return i.gun).size(),"功能舱 49"][i],Rect2(20+95*i,75,92,40),tab==i)
	var items := _catalog()
	var pages := ceili(items.size()/float(ROWS))
	var unit: Dictionary = MU.unit(groups[index].train)
	_text(g,["点选换型  ·  保留原有装备","选中后按 E 装入  ·  双击快装","每舱 1 格  ·  双击快装"][tab],34,135,15,DIM)
	for j in ROWS:
		var i := page*ROWS+j
		if i >= items.size(): break
		var x: Dictionary = items[i]
		var rect := Rect2(22,155+j*52,278,50)
		var key_id := "row:"+str(x.id)
		hits[key_id] = rect
		var on: bool = x.id == (unit.id if tab==0 else part)
		var locked: bool = x.level > tier if tab==0 else x.stock > mini(4,2+tier)
		var y := rect.get_center().y
		if on or key_id == hot:
			g.draw_rect(rect,Color("#403226") if on else DECK)
			g.draw_rect(Rect2(22,y-25,3,50),GOLD if on else LINE)
		g.draw_line(Vector2(33,y+25),Vector2(288,y+25),LINE)
		_text(g,x.name,34,y-9,16,GOLD if on else WHITE,210,0,true)
		var details: String
		if tab == 0:
			details = "%s    %d kW    %d km/h"%[x.kind,x.kw,x.vmax]
		else:
			details = "%d 格    %d 点    载重 %d"%[x.size,x.cost,x.weight]
		_text(g,details,34,y+12,14,DIM,256)
		if locked:
			_text(g,"首胜",230,y-8,14,RED,58,RIGHT)
		elif on:
			_text(g,"当前" if tab==0 else "待装",233,y-8,14,GOLD,55,RIGHT)
	_button(g,"page:-1","‹ 上页",Rect2(24,580,82,35))
	_text(g,"%d / %d"%[page+1,pages],106,598,16,DIM,110,MID)
	_button(g,"page:1","下页 ›",Rect2(216,580,82,35))


func _equipment(g, x: Dictionary, axis: Vector2, pitch: float, scale: float, flip: int) -> void:
	var n := int(x.size)
	# The roof passes between the rear frame and the front lip of the fitting.
	# Use its bearing datum, not the bottom of the painted armour, for the pivot.
	var room := axis.y - (50.0 if large else 122.0)
	if x.gun:
		var id := "turret_" + str(x.id)
		if Turrets.mu_adapter(g, id, axis, pitch, scale, flip, room, str(groups[index].train)): return
		var key := "wagon_3slot/" + id
		var zoom := scale * float([0,1.48,1.29,1.14][n])
		var rise := float(Turrets.Fittings.REGIONS[key+"/0"][6])*zoom
		var limit := minf(room-rise, float([0,96,118,146][n])*scale)
		var half := n*pitch*.48
		var height := Turrets.fitted_height(id,half,half,limit)
		Turrets._layer(g,key+"/0",axis,zoom,Color.WHITE)
		# Only the gun turns. The stencils and ladder on the mount stay readable.
		g.draw_set_transform(axis-Vector2(0,rise),0,Vector2(-flip,1))
		Turrets.mount(g,id,Vector2.ZERO,height,Color.WHITE)
		g.draw_set_transform(Vector2.ZERO,0,Vector2.ONE)
		Turrets._layer(g,key+"/1",axis,zoom,Color.WHITE)
	else:
		var box: Rect2 = BOXES[0 if x.role=="supply" else (1 if x.reward>0 else (2 if x.role in ["special","support"] else 3))]
		var w := minf(minf(pitch*.68,218*scale),room*box.size.x/box.size.y)
		var h := w*box.size.y/box.size.x
		var zoom := (w+20*scale)/69.0
		Turrets._layer(g,"wagon_line/1/empty/0",axis,zoom,Color.WHITE)
		g.draw_texture_rect_region(PODS,Rect2(axis-Vector2(w*.5,h),Vector2(w,h)),box)
		Turrets._layer(g,"wagon_line/1/empty/1",axis,zoom,Color.WHITE)


func _car(g, x: float, rail: float, length: float) -> void:
	var group: Dictionary = groups[index]
	var car := slot/3
	var cab := car == 0 or car == 5
	var flip := -1 if car == 5 else 1
	var row := MuField.row_of(group.train)
	var body := Rect2((0.0 if cab else SLOT.x)+PAD,row*SLOT.y+PAD,SLOT.x-2.0*PAD,SLOT.y-2.0*PAD)
	var profile: Vector3 = PROFILES[row]
	var h := length*profile.x
	var deck := rail-h
	g.draw_set_transform(Vector2(x,deck),0,Vector2(flip,1))
	g.draw_texture_rect_region(SIDE,Rect2(-length*.5,0,length,h),body)
	g.draw_set_transform(Vector2.ZERO,0,Vector2.ONE)
	var center := x+(.091*length*flip if cab else 0.0)
	var pitch := (.233 if cab else .287)*length
	var roof := deck+h*(profile.y if cab else profile.z)
	for m in group.mounts:
		var p := int(m.p)
		if p/3 != car: continue
		var item := MU.item(m.id)
		var mid := center+pitch*(p%3+(int(item.size)-1)*.5-1)
		# Bridge the exposed insulators. The bearing sits on a steel plinth
		# bolted into the roof, clear of the high-voltage line.
		if group.train == "ED4M" or (group.train == "KTX" and cab):
			var brace: Array = Turrets.Fittings.REGIONS["cab"]
			var feet := 1 if int(item.size) == 1 else 2
			var width := length*(.135 if feet == 1 else .156)
			var depth := h*(.147 if group.train == "KTX" else .108)
			for foot in feet:
				var offset := (foot-(feet-1)*.5)*width
				var seat := Rect2(mid+offset-width*.5,roof-h*.032,width,depth)
				g.draw_texture_rect_region(Turrets.Plate,seat,Rect2(brace[0],brace[1],brace[2],brace[3]))
		_equipment(g,item,Vector2(mid,roof),pitch,length/1480.0,flip)
	if not large:
		for i in 3:
			var mid := center+pitch*(i-1)
			hits["roof:%d"%(index*18+car*3+i)] = Rect2(mid-pitch*.5,118,pitch,191)
			if i == slot%3:
				g.draw_rect(Rect2(mid-pitch*.26,rail+6,pitch*.52,3),GOLD)


func _preview(g) -> void:
	var u := MU.unit(groups[index].train)
	var car := slot/3
	var tag := "%s  ·  %02d   %s   /   %s"%["ABCD"[index],car+1,["前端司机室","中间车","中间车","中间车","中间车","后端司机室"][car],u.name]
	var area := Rect2(0,0,1280,720) if large else Rect2(318,75,942,245)
	var rail := 488.0 if large else 305.0
	g.draw_texture_rect_region(g.HALL,area,Rect2(104,0,1967,724),Color(.72,.67,.57))
	g.draw_rect(area,Color("#08121b6b"))
	g.draw_rect(Rect2(area.position.x,area.position.y,area.size.x,44),Color("#0a131ae6"))
	g.draw_texture_rect_region(g.DEPOT,Rect2(area.position.x,rail-3,area.size.x,18),Rect2(306,584,1520,36))
	_text(g,tag,area.position.x+18,area.position.y+22,18,WHITE,535,0,true)
	for i in 3:
		_button(g,["prev","next","zoom"][i],["‹  上节","下节  ›","缩小   V" if large else "放大   V"][i],Rect2(area.end.x-278+i*89,area.position.y+5,83,34))
	var row := MuField.row_of(groups[index].train)
	_car(g,area.get_center().x,rail,1190.0 if large else PREVIEW_HEIGHT/PROFILES[row].x)
	if large:
		g.draw_rect(Rect2(0,538,1280,182),Color("#0a131adf"))
		_text(g,"左右键切换车厢    ·    PgUp / PgDn 切组    ·    V 返回整备",0,663,17,DIM,1280,MID)
		for j in 3:
			var m := MU.at(groups[index],car*3+j)
			if not m.is_empty() and int(m.p)!=car*3+j: continue
			var part := {} if m.is_empty() else MU.item(m.id)
			var span := int(part.get("size",1))
			var width := 400*span
			_text(g,part.get("name","空位"),40+400*j,593,23,WHITE,width,MID,true)
			if span>1:
				_text(g,"占用 %d 格"%span,40+400*j,624,16,GOLD,width,MID)


func _cell_rect(p: int, y: float) -> Rect2:
	return Rect2(463 + 42 * p + 8 * (p / 3), y, 39, 52)


func _placement_preview() -> int:
	if tab == 0:
		return -1
	var signature: Array = [groups[index].hash(), index, slot, part]
	if signature == _place_sig:
		return _place_p
	_place_sig = signature
	_place_p = -1
	var preview: Dictionary = groups[index].duplicate(true)
	if MU.place(preview, part, slot):
		_place_p = int(preview.mounts.back().p)
	return _place_p


func _placement_label(target: int) -> String:
	if target < 0:
		return "没有足够的连续空位"
	var span := int(MU.item(part).size)
	var lead := "装入" if target == slot else "就近装入"
	if span > 1:
		return "%s  %02d 车 %02d–%02d 位" % [lead, target / 3 + 1, target % 3 + 1, (target + span - 1) % 3 + 1]
	return "%s  %02d 车 %02d 位" % [lead, target / 3 + 1, target % 3 + 1]


func _row(g, i: int) -> void:
	var group: Dictionary = groups[i]
	var y := 377 + (1 if groups.size() > 2 else i) * 58
	var selected := i == index
	var q: Dictionary = g.quote.vs[i]
	var key_id := "group:%d" % i
	hits[key_id] = Rect2(318, y, 137, 52)
	g.draw_rect(hits[key_id], Color("#403226") if selected else DECK)
	if selected: g.draw_rect(Rect2(318, y, 3, 52), GOLD)
	_text(g, "%s  %s" % ["ABCD"[i], group.train], 331, y + 15, 17, GOLD if selected else WHITE, 118, 0, true)
	_text(g, "组重 %d/36000" % q.stock, 327, y + 37, 14, DIM if q.stock <= 36000 else RED, 124)
	var target := _placement_preview() if selected and tab != 0 else -1
	var target_span := int(MU.item(part).get("size", 1)) if target >= 0 else 0
	var moved := target >= 0 and target != slot
	var hot_p := int(hot.get_slice(":", 1)) if hot.begins_with("slot:") else -1
	for p in 18:
		var box := _cell_rect(p, y)
		var id := "slot:%d" % (i * 18 + p)
		hits[id] = box
		var m := MU.at(group, p)
		var item := MU.item(m.id) if not m.is_empty() else {}
		var start := int(m.p) if not m.is_empty() else -1
		var span := int(item.get("size", 1)) if not item.is_empty() else 0
		var current := selected and (p == slot or (span>1 and slot>=start and slot<start+span))
		var landing := target >= 0 and p >= target and p < target + target_span
		var hover_piece := not item.is_empty() and hot_p >= 0 and hot_p / 18 == i and hot_p % 18 >= start and hot_p % 18 < start + span
		var ink := DIM if item.is_empty() else (GOLD if item.gun else TEAL)
		var fill := DECK if item.is_empty() else (Color("#413529") if item.gun else Color("#193a41"))
		if landing:
			fill = fill.lerp(Color("#7a5731"), 0.42)
		g.draw_rect(box, fill.lightened(.12) if hot == id or hover_piece else fill)
		# Paint the bridge, caption and outline only once the last occupied
		# cell is filled. A later cell must not erase half a weapon name.
		_text(g, "%d·%d" % [p / 3 + 1, p % 3 + 1], box.position.x, y + 13, 13, DIM, 39, MID)
		if span>1:
			if p>start:
				var link := Rect2(box.position.x-3,y,3,52)
				g.draw_rect(link,fill.lightened(.12) if hover_piece else fill)
			if p!=start+span-1: continue
			var first := _cell_rect(start,y)
			box = Rect2(first.position,Vector2(box.end.x-first.position.x,52))
		var label := "空" if item.is_empty() else str(item.name).get_slice(" ",1)
		if span==1: label=label.left(2)
		_text(g,label,box.position.x,y+35,14 if span>1 else 15,ink,box.size.x,MID,true)
		var edge := GOLD if current and not moved else (DIM if current or hover_piece or hot==id else (ink.darkened(.25) if span>1 else LINE))
		g.draw_rect(box,edge,false,2 if current and not moved else 1)


	if target >= 0:
		var target_first := _cell_rect(target, y)
		var target_last := _cell_rect(target + target_span - 1, y)
		g.draw_rect(Rect2(target_first.position.x - 2, y - 2, target_last.end.x - target_first.position.x + 4, 56), GOLD, false, 2)
	for c in 6:
		var car_first := _cell_rect(c * 3, y)
		var car_last := _cell_rect(c * 3 + 2, y)
		var rail_ink := LINE
		if selected:
			rail_ink = GOLD if c == slot / 3 else Color("#586d7a")
		g.draw_line(Vector2(car_first.position.x - 1, y + 55), Vector2(car_last.end.x + 1, y + 55), rail_ink, 2 if selected and c == slot / 3 else 1)

func _manifest(g) -> void:
	var group: Dictionary = groups[index]
	var j := 0
	Kit.line_number(g,Vector2(339,348),"ABCD"[index],true)
	_text(g,"组",361,348,15,WHITE)
	for id: String in PLANS:
		_button(g, "plan:" + id, PLANS[id], Rect2(387 + j * 89, 330, 86, 37), group == MU.preset(group.train, id), true, 14)
		j += 1
	_button(g, "undo", "Z 撤销", Rect2(1018, 330, 72, 37), false, not history.is_empty(), 14)
	_button(g, "pair", ("K 复制 %s" % "ABCD"[index]) if groups.size() < 4 else "已满 4 组", Rect2(1096, 330, 82, 37), false, groups.size() < 4)
	_button(g, "detach", ("J 摘尾 %s" % "ABCD"[groups.size() - 1]) if groups.size() > 1 else "J 摘尾", Rect2(1184, 330, 76, 37), false, groups.size() > 1)
	if groups.size() > 2:
		# Keep full-width cells even at 72 slots. All group summaries stay visible.
		var step := 948.0 / groups.size()
		for k in groups.size():
			var q: Dictionary = g.quote.vs[k]
			var mark := " !" if not q.misplaced.is_empty() or q.stock > 36000 else ""
			_button(g, "bank:%d" % k, "%s    %s    %d / 18%s" % ["ABCD"[k], groups[k].train, q.used, mark], Rect2(318 + k * step, 377, step - 6, 50), k == index)
			if not mark.is_empty(): g.draw_circle(Vector2(330 + k * step, 402), 3.5, RED)
		_row(g, index)
	else:
		_row(g, 0)
		if groups.size() == 2:
			_row(g, 1)
		else:
			_text(g, "一节车有 3 格。多格炮须装在同一节车上。", 327, 459, 16, DIM)
			_text(g, "任务车另挂    客 12   /   工 03   /   平 37" if g.ctrl.line.salt else "另挂客车   ·   D 站交客", 805, 459, 15, TEAL, 441, RIGHT)
	var current := MU.at(groups[index], slot)
	var empty := current.is_empty()
	var carry := "空位"
	if not empty:
		var held := MU.item(current.id)
		carry = "%s（%d 格）" % [held.name, int(held.size)]
	_text(g, "%s 组    %02d 车    %02d 位     %s" % ["ABCD"[index], slot / 3 + 1, slot % 3 + 1, carry], 327, 511, 17, WHITE, 520, 0, true)
	var conflicts: Array = g.quote.vs[index].misplaced
	if conflicts.is_empty():
		if tab != 0:
			var target := _placement_preview()
			_text(g, _placement_label(target), 794, 511, 15, GOLD if target >= 0 else RED, 276, RIGHT, target >= 0)
		else:
			_text(g, "整组方案仅替换 %s 组" % "ABCD"[index], 794, 511, 15, DIM, 276, RIGHT)
	else:
		_text(g, "%s 组供能冲突，切到车系页换舱" % "ABCD"[index], 695, 511, 14, RED, 378, RIGHT)
	_button(g, "remove", "卸下整件   Del", Rect2(1090, 493, 170, 37), false, not empty)
	g.draw_rect(Rect2(318, 540, 942, 80), DARK)
	if note != "" and (conflicts.is_empty() or tab!=0):
		_text(g, note, 334, 581, 17, TEAL if note.begins_with("已") else RED,735)
	elif tab == 0:
		var unit := MU.unit(groups[index].train)
		_text(g, "%s   ·   %s     %d t     %d kN     %d km/h    |    油 %d    电 %d" % [unit.name, unit.kind, unit.mass, unit.force, unit.vmax, unit.oil, unit.elec], 334, 562, 17, GOLD, 740, 0, true)
		if not conflicts.is_empty():
			var replacement := MU.item("w_generator" if unit.elec > 0 else "w_diesel")
			_text(g, "不匹配 %d 处（%s）   ·   仅替换冲突舱位，保留其余装备" % [conflicts.size(), conflicts[0]], 334, 595, 15, RED, 725)
			_button(g, "supply", "换成 " + replacement.name, Rect2(1090, 552, 159, 56), true, true, 14)
			return
		_text(g, unit.note + "    ·    双端驾驶，停稳按 K 换端", 334, 595, 15, DIM, 725)
	else:
		var item := MU.item(part)
		_text(g, "待装    %s    ·    %d 格   /   %d 点   /   载重 %d" % [item.name, item.size, item.cost, item.weight], 334, 562, 17, GOLD, 720, 0, true)
		var label: String = item.note
		if item.gun:
			var weapon: Dictionary = g.sim.bundle.turrets["turret_"+str(item.id)]
			if weapon.has("display"):
				var dmg := ("伤害 " if weapon.damage > 0 else "") + str(weapon.display[0])
				label = "%s    %s    %s    ·    %s" % [g.CONTROL_NAMES[item.ctrl], dmg, weapon.display[2], item.note]
		_text(g, label, 334, 595, 15, DIM, 725)
	var can_fit := tab==0 or _placement_preview()>=0
	_button(g, "open_tab:1" if tab == 0 else "install", "选炮塔   ›" if tab == 0 else ("E   装入" if can_fit else "装不下"), Rect2(1090, 552, 159, 56),can_fit,can_fit)


func _footer(g) -> void:
	var q: Dictionary = g.quote
	g.draw_rect(Rect2(0, 632, 1280, 88), DARK)
	g.draw_line(Vector2(0, 632), Vector2(1280, 632), LINE)
	_text(g, "编装点  %d / %d" % [q.price, q.budget], 27, 658, 19, GOLD if q.price <= q.budget else RED, -1, 0, true)
	_text(g, "占用  %d / %d   ·   武器 %d" % [q.used, q.slots, q.guns], 278, 658, 17, WHITE)
	_text(g, "调拨  $%d    ·    出发余款  $%d" % [q.fee, q.remaining_budget], 551, 658, 17, WHITE)
	_text(g, "保价  $%d" % q.insured, 890, 658, 17, TEAL)
	var free: bool = g.ctrl.line.free_mode and not g.sim.all_stock
	var tip := "PgUp / PgDn 切组    ·    J 摘下列尾 %s 组" % "ABCD"[groups.size()-1] if groups.size()>1 else "K 复制本组接到列尾    ·    最多 4 组"
	if g.sim.all_stock:
		tip = "试用不继承军费，不写入战绩、续行或自制编组。"


	if not q.can_depart:
		tip = "暂缓发车    ·    " + "    /    ".join(q.errors.slice(0, 2))
	_text(g, tip, 27, 694, 16, DIM if q.can_depart else RED, 574 if free else 980)
	if free:
		var inherit: bool = g.ctrl.line.inherit
		_button(g, "funds", ("N 停用  ·  已含 $%d" % g.ctrl.line.funds()) if inherit else "N 启用继承", Rect2(616, 678, 181, 32), inherit, true, 14)
		_button(g, "save", "P  存至自制关卡", Rect2(807, 678, 198, 32), false, q.can_depart, 14)
	var btn := Rect2(1022, 645, 238, 62)
	if q.can_depart: hits.depart = btn
	Kit.departure(g,btn,hot=="depart",q.can_depart)
	_text(g, ("试用发车" if g.sim.all_stock else "出发") if q.can_depart else "调整编组后出发",1043,676,21,DARK if q.can_depart else DIM,175,0,true)
	if q.can_depart:
		_text(g,"ENTER",1140,676,15,DARK,63,MID,true)


func draw(g) -> void:
	hits.clear()
	if not large:
		_header(g)
		_shelf(g)
		_manifest(g)
		_footer(g)
	_preview(g)
