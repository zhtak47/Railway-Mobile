extends RefCounted

const Depot := preload("res://sim/mission/salt_depot.gd")
const Chart := preload("res://view/battle/depot_chart.gd")
const Kit := preload("res://view/battle/field_kit.gd")
const LOC := 80000
const REMOVE := 80100
const PAGE := 8
var book: Dictionary
var loco := "loco_frog"
var guns: Array = ["turret_cannon"]
var quote: Dictionary
var page := 0
var tip := ""
var focus := ""
var machines: Array
var battery: Array


func setup() -> void:
	book = SimDataLoader.load_bundle("res://data/levels/level_02_salt.json")
	machines = book.locos.keys()
	battery = book.turrets.keys()
	battery.sort_custom(func(a,b): return str(book.turrets[a].family) < str(book.turrets[b].family))
	select(loco,guns)


func select(engine: String, chosen: Array) -> void:
	loco = engine
	guns = chosen.duplicate()
	quote = Depot.quote(book,loco,guns)
	tip = ""


func key(ctrl, k: int) -> void:
	var pages := ceili(float(battery.size())/PAGE)
	if k in [KEY_ESCAPE, KEY_B]:
		ctrl.set_mode("briefing")
	elif k in [KEY_ENTER, KEY_KP_ENTER]:
		if quote.can_depart:
			ctrl.starter_loco = loco
			ctrl.guns = guns.duplicate()
			ctrl.panel.error = ""
			ctrl.set_mode("briefing")
	elif k in [KEY_LEFT, KEY_A, KEY_PAGEUP, KEY_RIGHT, KEY_D, KEY_PAGEDOWN]:
		page = posmod(page+(-1 if k in [KEY_LEFT,KEY_A,KEY_PAGEUP] else 1),pages)
		focus = ""
		tip = ""
	elif k in [KEY_UP,KEY_DOWN,KEY_W,KEY_S] or (k>=LOC and k<LOC+machines.size()):
		var idx := k-LOC
		if k in [KEY_UP,KEY_DOWN,KEY_W,KEY_S]:
			idx = posmod(machines.find(loco)+(1 if k in [KEY_DOWN,KEY_S] else -1),machines.size())
		select(machines[idx],guns)
	elif k==KEY_F:
		select(loco,Depot.recommended(loco))
	elif k==KEY_X:
		select(loco,[])
	elif k==KEY_BACKSPACE or (k>=REMOVE and k<REMOVE+guns.size()):
		if guns.size()>0:
			guns.remove_at(guns.size()-1 if k==KEY_BACKSPACE else k-REMOVE)
			select(loco,guns)
	elif k>=KEY_1 and k<KEY_1+PAGE:
		var i := page*PAGE+k-KEY_1
		if i>=battery.size(): return
		focus = battery[i]
		var t: Dictionary = book.turrets[focus]
		if _slots()+t.slots_required>3:
			tip = "只剩 %d 个炮位，先点已装炮塔卸下，或按 X 清空。" % (3-_slots())
			return
		select(loco,guns+[focus])


func _slots() -> int:
	var count := 0
	for id in guns: count+=int(book.turrets[id].slots_required)
	return count


func _card(c, r: Rect2, k: int, active: bool) -> bool:
	var hot := r.has_point(c.get_local_mouse_position()-c.origin)
	c.buttons[k] = r
	c.draw_rect(r,Color("#304654") if hot else (Color("#324547") if active else Color("#142633")))
	c.draw_rect(r,Kit.GOLD if active else (Kit.PAPER if hot else Color("#3a5058")),false,1.5)
	if active: c.draw_rect(Rect2(r.position,Vector2(4,r.size.y)),Kit.GOLD)
	return hot


func _gun(c, id: String, p: Vector2, scale: float) -> void:
	c.ctrl.atlas.draw_turret(c,id,p+c.origin,-0.22,Color.WHITE,scale)
	c.draw_set_transform(c.origin)


func draw(c) -> void:
	var atlas: SpriteAtlasCache = c.ctrl.atlas
	var selected: Dictionary = book.locos[loco]
	var price := int(quote.get("total_cost",0))
	var traction := int(quote.get("max_traction_weight",maxf(10500,selected.max_traction_weight)))
	var weight := int(quote.get("depart_weight",7600))
	var ok: bool = quote.can_depart
	Kit.beam(c,Rect2(0,0,1280,83))
	c._text("海津机务段",34,39,28,Kit.PAPER,true)
	c._text("海津机务段    /    02     ·     出库编组",35,65,15,Kit.GOLD,true)
	c._text("牵引    %d  /  %d" % [weight,traction],410,38,20,Kit.PAPER if weight<=traction else Kit.WARNING,true)
	Chart.bar(c, Rect2(410,53,264,7), weight, traction, maxi(16500,maxi(weight,traction)))
	c._text("购置费   $%d" % price,751,39,20,Kit.PAPER,true)
	c._text("本关预算  $%d" % book.level.budget,751,64,15,Kit.MUTED)
	c._text("剩余   $%d" % (int(book.level.budget)-price),994,41,23,Kit.LIME if price<=book.level.budget else Kit.WARNING,true)
	c._text("含任务车，按出发及双罐总重核准",994,65,14,Kit.MUTED)
	c._text("01   选机车",34,123,21,Kit.GOLD,true)
	c._text("↑ ↓  选车    /    保留当前炮组",258,122,15,Kit.MUTED)
	for i in machines.size():
		var id: String = machines[i]
		var spec: Dictionary = book.locos[id]
		var p := Vector2(34+248*(i/8),140+50*(i%8))
		_card(c,Rect2(p,Vector2(240,45)),LOC+i,id==loco)
		var sheet := atlas.unit_sheet(id)
		var region := atlas.get_region_rect(id,0)
		if sheet.get("body"):
			c.draw_texture_rect_region(sheet.body,Rect2(p+Vector2(-3,-16),Vector2(78,78)),region)
		c._text(spec.name,p.x+76,p.y+19,15,Kit.PAPER,true,161)
		c._text("%d km/h     %d HP     $%d" % [spec.max_speed_kmh,spec.max_hp,spec.cost],p.x+76,p.y+36,13,Kit.MUTED)
	c._text("02   装炮塔",553,123,21,Kit.GOLD,true)
	c._text("单击追加    ·    1–8 选炮",715,121,15,Kit.MUTED)
	c._button(Rect2(981,93,78,35),"‹  A",KEY_A)
	c._text("%d / %d" % [page+1,ceili(float(battery.size())/PAGE)],1064,116,17,Kit.PAPER,true,88,HORIZONTAL_ALIGNMENT_CENTER)
	c._button(Rect2(1156,93,90,35),"D  ›",KEY_D)
	var inspect := focus
	for j in PAGE:
		var i := page*PAGE+j
		if i>=battery.size(): break
		var id: String = battery[i]
		var t: Dictionary = book.turrets[id]
		var p := Vector2(553+351*(j%2),140+71*(j/2))
		if _card(c,Rect2(p,Vector2(342,65)),KEY_1+j,id in guns): inspect=id
		c._text(str(j+1),p.x+11,p.y+38,16,Kit.GOLD,true)
		_gun(c,id,p+Vector2(56,34),0.78)
		c._text(t.name,p.x+97,p.y+26,17,Kit.PAPER,true)
		c._text("$%d" % t.cost,p.x+269,p.y+25,15,Kit.GOLD,true,63,HORIZONTAL_ALIGNMENT_RIGHT)
		var control := "自动防空" if t.control=="auto_air" else ("自动对地" if t.control=="auto_ground" else "手动瞄准")
		if t.control=="manual_zone": control="右键选点"
		if t.control=="auto_special": control="自动"
		c._text("%s    %d 位    自重 %d    %s" % [control,t.slots_required,t.weight,t.family],p.x+97,p.y+49,14,Kit.MUTED)
	Kit.plate(c,Rect2(553,426,693,43),true)
	if not inspect.is_empty():
		var t: Dictionary = book.turrets[inspect]
		var line := "射程 %d   ·   装填 %.2f 秒     %s" % [t.range,t.reload_sec,t.perk]
		if t.has("display"): line = "%s   ·   %s     %s" % [t.display[1], t.display[2], t.perk]
		c._text(line,567,453,15,Kit.LIME,false,666)
	else:
		c._text("悬停查看射程及特性。按占用炮位自动匹配平车，最多 3 位。",567,453,16,Kit.MUTED)
	c._text("已装  %d / 3" % _slots(),553,503,17,Kit.GOLD,true)
	c._text("点击卸下",553,525,14,Kit.MUTED)
	for i in 3:
		var p := Vector2(659+i*198,481)
		if i<guns.size():
			var id: String = guns[i]
			_card(c,Rect2(p,Vector2(191,54)),REMOVE+i,true)
			_gun(c,id,p+Vector2(32,27),0.57)
			c._text(book.turrets[id].name,p.x+61,p.y+33,15,Kit.PAPER,true,130)
		else:
			Kit.plate(c,Rect2(p,Vector2(191,54)),true)
			c._text("—",p.x,p.y+34,18,Kit.MUTED,true,191,HORIZONTAL_ALIGNMENT_CENTER)
	Kit.beam(c,Rect2(0,550,1280,170))
	var extra := int(quote.assist)
	var powered := "区段绞盘助牵 +%d" % extra if extra else "机车独立牵引"
	c._text("%s     ·     自带%s     ·     %s" % [selected.name, book.turrets[selected.builtin_turret_id].name,powered],36,585,19,Kit.PAPER,true)
	var problem := "请至少装一门炮。" if guns.is_empty() else "  ".join(quote.errors)
	var status := tip if tip else ("编组核准。按 Enter 保存，回简报发车。" if ok else problem)
	c._text(status,36,617,17,Kit.LIME if ok and tip=="" else Kit.WARNING,true,1210)
	c._button(Rect2(35,640,182,51),"Esc    取消",KEY_ESCAPE)
	c._button(Rect2(232,640,183,51),"X    清空炮组",KEY_X)
	c._button(Rect2(429,640,237,51),"F    推荐配装",KEY_F)
	c._text("退格   卸下最后一门",689,672,16,Kit.MUTED)
	c._button(Rect2(974,640,270,51),"Enter    确认编组" if ok else "待调整",KEY_ENTER,ok)
