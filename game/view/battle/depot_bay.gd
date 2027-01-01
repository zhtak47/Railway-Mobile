extends RefCounted

# Side-on service bay. The near view and the overview share one projection.
const Kit := preload("res://view/battle/field_kit.gd")
const Chart := preload("res://view/battle/depot_chart.gd")
const WHITE := Color("#f7f4ef")
const SOFT := Color("#cdc7bd")
const ORANGE := Kit.AMBER
const DANGER := Color("#ff977f")
const BG := Color("#121110")
const PANEL := Color("#141417df")
const EDGE := Color("#fff6e632")
const MIDDLE := HORIZONTAL_ALIGNMENT_CENTER
const RIGHT := HORIZONTAL_ALIGNMENT_RIGHT
const RAIL := 492.0
const TIE := 0.63

var menu := false
var hits := {}
var silhouettes := {}
var hot := ""
var down := ""
var start := Vector2.ZERO
var original := 0.0
var sliding := false


func _number(amount: int) -> String:
	var s := str(absi(amount))
	for i in range(s.length()-3,0,-3):
		s = s.insert(i,",")
	return ("-" if amount < 0 else "") + s


func _bind(g, id: String, r: Rect2, enabled := true) -> bool:
	if not enabled: return false
	hits[id] = r
	if hot == id:
		g.draw_rect(r,Color("#ffffff12"))
		return true
	return false


func _text(g, label: String, x: float, y: float, size := 16, color := WHITE, width := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT, strong := false) -> void:
	g._text(label,x,y + size*.36,size,color,width,align,strong)


func _key(g, label: String,x: float,y: float, color := WHITE) -> void:
	Kit.tab_plate(g,Rect2(x,y-11,24,22),Color(color,.075),Color(color,.65),4)
	_text(g,label,x,y,14,color,24,MIDDLE,true)


func _arrow(g,c: Vector2,dir:int,ink:Color) -> void:
	var v := Vector2(dir*8,0)
	g.draw_line(c-v,c+v,ink,1.7,true)
	for k in [-1,1]:
		g.draw_line(c+v,c+Vector2(1*dir,6*k),ink,1.7,true)


func _tile(g,tex: Texture2D,src:Rect2,y:float,w:float,h:float,shift:float,ink:Color) -> void:
	var x := fposmod(shift,w)-w
	while x < 1280:
		g.draw_texture_rect_region(tex,Rect2(roundf(x),y,roundf(x+w)-roundf(x),h),src,ink)
		x += w


func _hall(g) -> void:
	var ppm: float = g.px_per_m
	var scale: float = ppm / 31.0
	var k := .746 * scale
	var floor_y := RAIL - 1.62*ppm
	var roof := floor_y - 569*k
	var shift: float = g.workshop.left
	g.draw_rect(Rect2(0,0,1280,720),BG)
	if roof>100:
		g.draw_texture_rect_region(g.DEPOT,Rect2(0,0,1280,roof+10),Rect2(312,55,1550,395),Color(.64,.57,.53,.26))
		Kit.gradient(g,Rect2(0,roof*.45,1280,roof*.55+6),Color(BG,0),BG)
	_tile(g,g.HALL,Rect2(104,0,1967,724),roof,1967*k,724*k,shift*.66-65*scale,Color(1.04,.85,.67))
	Kit.gradient(g,Rect2(0,roof,1280,182*scale),BG,Color(BG,0))
	Kit.gradient(g,Rect2(0,0,1280,430),Color("#0b0c0fdc"),Color("#211b1507"))
	Kit.gradient(g,Rect2(0,321,1280,150),Color("#ffa85a04"),Color("#ffbd7424"))
	Kit.gradient(g,Rect2(0,floor_y,1280,545-floor_y),Color(BG,0),BG)
	# The source strip contains 18 sleepers. Scale both pitch and web with the train.
	_tile(g,g.DEPOT,Rect2(306,584,1520,36),RAIL,18*TIE*ppm,.345*ppm,shift,Color("#ccb7a2"))
	g.draw_rect(Rect2(0,RAIL,1280,maxf(.5,.023*ppm)),Color("#bfc3bd85"))
	Kit.gradient(g,Rect2(0,RAIL+.34*ppm,1280,43),Color(BG,0),BG)
	g.draw_rect(Rect2(0,544,1280,176),BG)


# The side-view artwork includes both headstocks inside the stated length.
# Fit the link behind them in metres, even when zoomed out to the whole train.
func _coupling(g, x: float) -> void:
	var m: float = g.px_per_m
	var c := Vector2(x, RAIL-m*.99)
	var w := maxf(.8,m*.13)
	var d := Vector2(.42*m,0)
	g.draw_line(c-d,c+d,Color("#131314"),w*1.4,true)
	g.draw_line(c-d,c+d,Color("#6b5b4d"),w*.72,true)
	if m < 10.: return
	var hose := PackedVector2Array([c-d*.77,c+Vector2(-.15,.37)*m,c+Vector2(.11,.31)*m,c+d*.77])
	g.draw_polyline(hose,Color("#141314"),m*.071,true)
	g.draw_polyline(hose,Color("#574a3e"),m*.026,true)
	g.draw_rect(Rect2(x-.11*m,c.y-.105*m,.22*m,.21*m),Color("#342921"))
	g.draw_line(c-Vector2(.11,.085)*m,c+Vector2(.1,-.085)*m,Color("#a99070"),m*.044,true)
	g.draw_circle(c,.04*m,Color("#806c55"),true,-1,true)


func _vehicles(g) -> void:
	silhouettes.clear()
	for i:int in g.train_boxes:
		var box:Rect2 = g.train_boxes[i]
		if box.end.x < -5 or box.position.x > 1285: continue
		var id:String = g._car_id(i)
		var h:float = g._dimensions(id).y * g.px_per_m
		if i != g.ENGINE:
			_coupling(g,box.end.x)
		var body: Rect2 = g._grounded(id,Rect2(box.position.x,RAIL-h,box.size.x,h),i==g.REAR_ENGINE)
		if i >= 0:
			body = g._draw_mounts(body,g.sim.bundle.wagons[id],g._cars()[i].turrets,false)
		elif i == g.ENGINE or i == g.REAR_ENGINE:
			var roof_y: float = body.position.y+body.size.y*g.Engines.seat(id).y
			body = body.expand(Vector2(body.get_center().x,roof_y-body.size.y*.38))
		silhouettes[i] = body
		if i==g.selected or hot=="car:%d"%i or hot=="seek:%d"%i or (g.drag_car>=0 and g.drag_target==i):
			g.draw_rect(Rect2(box.position.x,RAIL+15,box.size.x,3),ORANGE)


func _navigator(g) -> void:
	var ppm:float = g.px_per_m
	var compact:bool = (g.ctrl.line.salt or g.ctrl.line.free_mode) and not g.ctrl.planned_chapter
	var center := 729 if compact else 622
	var radius := 216 if compact else 304
	var k:float = minf((radius-29)*2.0/g.total_m,7.0)/ppm
	var w:float = g.total_m*ppm*k
	var x:float = center-w*.5
	var left:float = g.workshop.left
	for i:int in g.train_boxes:
		var old:Rect2 = g.train_boxes[i]
		var a := x+(old.position.x-left)*k
		var width := old.size.x*k
		var id:String = g._car_id(i)
		var r:=Rect2(a,17,width,54)
		var mirror:bool = i==g.REAR_ENGINE
		if mirror:
			g.draw_set_transform(Vector2(2*a+width,0),0,Vector2(-1,1))
		var body:Rect2 = g._side(id,Rect2(a,22,width,42),Color("#d6d1cc"),true)
		if i>=0: g._draw_mounts(body,g.sim.bundle.wagons[id],g._cars()[i].turrets,false)
		if mirror: g.draw_set_transform(Vector2.ZERO)
		var hover:=_bind(g,"seek:%d"%i,r)
		g.draw_rect(Rect2(a,68,width,2),ORANGE if i==g.selected or hover else EDGE)
	if not g.full_train and g._limit()>0:
		var start_x:=maxf(0,-left)*k
		var end_x:=minf(w,(1280-left)*k)
		var r:=Rect2(x+start_x-2,18,end_x-start_x+4,52)
		g.draw_rect(r,Color("#fff4e810"))
		g.draw_rect(r,Color("#fff4e895"),false,1)
	for side in [-1,1]:
		var p:=Vector2(center+radius*side,50)
		var order:Array = g.train_boxes.keys()
		var enabled:bool = g.selected != (order[0] if side<0 else order.back())
		_bind(g,"prev" if side<0 else "next",Rect2(p-Vector2(20,25),Vector2(40,50)),enabled)
		_arrow(g,p,side,WHITE if enabled else Color("#656463"))
	if g.ctrl.line.free_mode and not g.sim.all_stock and not g.ctrl.planned_chapter: return
	if not g.full_train and g._limit()>0:
		_text(g,"滚轮横移",center-72,91,13,SOFT,144,MIDDLE)


func _label(g,i:int) -> Array:
	var id:String = g._car_id(i)
	if i==g.ENGINE or i==g.REAR_ENGINE:
		var machine: Dictionary = g.sim.bundle.locos[id]
		var model := str(machine.name)
		if i==g.REAR_ENGINE: return ["尾机",model,"反向"]
		return ["主机",model,g.PROPULSION[machine.propulsion]]
	if g._is_task(i):
		if not g.ctrl.line.salt:
			return ["D  西南折返线","交客" if i==g.selected else "D  客车",""]
		var t: Dictionary = g.SALT_TASKS[g.PASSENGER-i]
		var code:=str(t.station).left(1)
		var caption:=str(t.car).insert(1," ")
		if g.selected==i:
			return [t.station,["交接客车 12","交接工务车 03","交接平车 37"][g.PASSENGER-i],"首项作业" if i==g.PASSENGER else ""]
		return [t.station,code+"  "+caption,""]
	var label:String = g.sim.bundle.wagons[id].name
	var names: PackedStringArray = []
	for gun in g._cars()[i].turrets:
		if not str(gun).is_empty():
			var model := str(g.sim.bundle.turrets[gun].name)
			names.append(model)
	if names.size() > 0:
		label = " + ".join(names) if i==g.selected else names[0]
		if names.size()>1 and i!=g.selected:
			label += "  +%d" % (names.size()-1)
	return ["自选车  %d"%(i+1),label,""]


func _pin(g,x:float,y:float,r:Rect2,ink:Color,sel:bool) -> void:
	var point:=Vector2(x,y)
	var to:=Vector2(clampf(x,r.position.x+18,r.end.x-18),r.end.y)
	g.draw_line(point,to,Color("#110900"),3.3,true)
	g.draw_line(point,to,ink,1.5,true)
	g.draw_circle(point,8,Color("#120f0d"),true,-1,true)
	g.draw_circle(point,8,ink,false,2,true)
	g.draw_circle(point,3,ink,true,-1,true)
	if sel: g.draw_circle(point,13,ink,false,1.5,true)


func _tags(g) -> void:
	var order:Array = g.train_boxes.keys()
	if order.has(g.selected):
		order.erase(g.selected)
		order.push_front(g.selected)
	var used:Array[Rect2]=[]
	if g.ctrl.tutorial and g.ctrl.tutorial.visible:
		used.append(g.ctrl.tutorial.get_rect())
	for i:int in order:
		var box:Rect2 = g.train_boxes[i]
		var x0:=maxf(box.position.x,0)
		var x1:=minf(box.end.x,1280)
		if x1<=x0: continue
		var art: Rect2 = silhouettes[i]
		var gun:=false
		if i>=0:
			for id in g._cars()[i].turrets:
				if not str(id).is_empty(): gun=true
		var y:float = art.position.y - (19 if g.selected==i else 14)
		hits["car:%d"%i]=Rect2(x0,y-22,x1-x0,RAIL+34-y)
		if x1-x0<minf(box.size.x*.44,125): continue
		var x:=clampf(box.get_center().x,x0+13,x1-13)
		var row:=_label(g,i)
		var sel:bool = g.selected==i
		var w:=maxf(200 if sel else 113,g.bold.get_string_size(row[1],HORIZONTAL_ALIGNMENT_LEFT,-1,16).x+55)
		var mid:=clampf(x,24+w*.5,1256-w*.5)
		var candidates: Array=[192,268,148] if sel else ([262,322,152] if g.px_per_m<24 else [233,166,291])
		for top in candidates:
			if top+57>y:continue
			var r:=Rect2(mid-w*.5,top-47 if sel else top,w,88 if sel else 41)
			if used.any(func(other:Rect2):return other.intersects(r.grow(6))):continue
			used.append(r)
			var key:="tag:%d"%i
			var on:=sel or hot==key or hot=="car:%d"%i
			_pin(g,x,y,r,ORANGE if on else WHITE,sel)
			Kit.tab_plate(g,r,PANEL,Color(ORANGE,.72) if on else EDGE)
			_bind(g,key,r)
			if sel:
				g.draw_rect(Rect2(r.position,Vector2(3,47)),ORANGE)
				_text(g,row[0],r.position.x+14,top-24,19,WHITE,-1,HORIZONTAL_ALIGNMENT_LEFT,true)
				_text(g,row[2],r.position.x,top-24,13,ORANGE,w-15,RIGHT,true)
			if on:Kit.tab_plate(g,Rect2(r.position.x,top,w,41),ORANGE,Color.TRANSPARENT)
			var ink:=BG if on else WHITE
			var tw:float = g.bold.get_string_size(row[1],HORIZONTAL_ALIGNMENT_LEFT,-1,16).x
			var pos:=Vector2(mid-tw*.5-12,top+20)
			if gun:
				g.draw_line(pos+Vector2(7,-2),pos+Vector2(17,-8),ink,2.0,true)
				g.draw_rect(Rect2(pos.x,pos.y-2,11,5),ink,false,1.5)
				g.draw_line(pos+Vector2(-2,6),pos+Vector2(13,6),ink,2)
			else:
				g.draw_rect(Rect2(pos.x,pos.y-6,16,10),ink,false,1.5)
				for u in [4,12]:g.draw_circle(pos+Vector2(u,7),1.8,ink)
				g.draw_line(pos+Vector2(3,-1),pos+Vector2(13,-1),ink,1.4)
			_text(g,row[1],pos.x+25,top+20,16,ink,-1,HORIZONTAL_ALIGNMENT_LEFT,true)
			break


func _header(g) -> void:
	var salt:bool=g.ctrl.line.salt
	var credit:int=g.quote.remaining_budget
	var route:String=g.sim.bundle.level.routes[g.ctrl.line.route].label if salt else ("长途联运" if g.long_haul and g.ctrl.grand_map else "三峰油料抢运")
	var chapter:="02    海津军港" if salt else ("01    松川谷地" if g.ctrl.grand_map else "01    鹤原支线")
	if g.ctrl.planned_chapter and not salt:
		route=("经典战役  ·  第%d章" if g.ctrl.chapter_active() else "第%d章已暂停")%g.ctrl.planned_chapter
	_bind(g,"terminal",Rect2(23,13,140,46))
	_arrow(g,Vector2(44,35),-1,WHITE)
	_text(g,"行动选择",65,35)
	g.draw_rect(Rect2(36,78,5,64),ORANGE)
	_text(g,chapter,57,85,17,ORANGE,-1,HORIZONTAL_ALIGNMENT_LEFT,true)
	_text(g,route,55,119,33,WHITE,261,HORIZONTAL_ALIGNMENT_LEFT,true)
	_text(g,"可用军费",979,35,14,SOFT,135,RIGHT)
	_text(g,"$"+_number(credit),1117,35,25,ORANGE if credit>=0 else DANGER,120,RIGHT,true)
	_bind(g,"zoom",Rect2(978,71,107,42))
	_key(g,"V",991,92)
	_text(g,"近景" if g.full_train else "全列",1026,92)
	_bind(g,"list",Rect2(1090,71,156,42))
	_key(g,"J",1115,92)
	_text(g,"作业清单",1150,92)
	_bind(g,"tools",Rect2(175,13,128,46))
	_text(g,"整备选项   Tab",183,35,15,SOFT)
	if (salt or g.ctrl.line.free_mode) and not g.ctrl.planned_chapter:
		var mu_box:=Rect2(321,13,157,46)
		Kit.tab_plate(g,mu_box,Color("#31291dcc"),Color(ORANGE,.78))
		_bind(g,"mu",mu_box)
		_key(g,"M",338,35,ORANGE)
		_text(g,"动车组" if g._mu_available() else "首签解锁",378,35,17,WHITE,-1,HORIZONTAL_ALIGNMENT_LEFT,true)
	if g.ctrl.line.free_mode and not g.sim.all_stock and not g.ctrl.planned_chapter:
		var funds:=Rect2(480,77,275,37)
		var export_box:=Rect2(768,77,180,37)
		var carry:bool=g.ctrl.line.inherit
		for box in [funds,export_box]:
			Kit.tab_plate(g,box,Color("#15171bd9"),EDGE,6)
		_bind(g,"funds",funds)
		_bind(g,"carry_plan",export_box)
		_key(g,"N",492,95)
		_text(g,"停用继承" if carry else "启用继承",525,95,15,WHITE,-1,HORIZONTAL_ALIGNMENT_LEFT,true)
		_text(g,("已含 $" if carry else "未计 $")+_number(g.ctrl.line.reserve),592,95,16,ORANGE if carry else SOFT,150,RIGHT,true)
		_key(g,"P",781,95)
		_text(g,"存至自制关卡",815,95,16,WHITE,-1,HORIZONTAL_ALIGNMENT_LEFT,true)


	if g.sim.all_stock:
		_text(g,"试用中 · 不计战绩",1000,130,15,ORANGE,230,RIGHT,true)


# A stock 01 consist is 900 over the harbour limit. Offer a priced,
# reversible engine swap, retaining both gun cars and the original 01 plan.
func _relief(g) -> String:
	if not g.ctrl.line.salt or g.quote.can_depart or g.quote.rear_loco or g.selected!=g.ENGINE:
		return ""
	if g.tab!=g.TAB_LOCO or g.series!=-1 or g.usable_count==0 or g.quote.depart_weight<=g.quote.max_traction_weight:
		return ""
	var first:Dictionary=g.ctrl.sim.bundle.level
	if g.ctrl.starter_loco!=first.default_loco or g._cars()!=first.get("suggested_starter_loadout",[]):
		return ""
	# The catalogue already sorts valid offers by total engine price.
	return g.ranked.front()


func _swap_engine(g) -> void:
	var id:=_relief(g)
	if id.is_empty(): return
	g.part_id=id
	g.refresh()
	g._apply_part()


func _footer(g) -> void:
	var q:Dictionary=g.quote
	var salt:bool=g.ctrl.line.salt
	var cap:int=q.max_traction_weight
	var mass:int=q.depart_weight
	var relief:=_relief(g)
	var extra:int=cap-int(q.post_dropoff_pickup_weight)
	var model:String=g.sim.bundle.locos[g._car_id(g.ENGINE)].name
	_text(g,model,38,557,20,WHITE,237,HORIZONTAL_ALIGNMENT_LEFT,true)
	_text(g,"%d 节%s"%[g.train_boxes.size()," · 双机" if q.rear_loco else ""],283,557,16,SOFT)
	if not q.can_depart:
		var why:=str(q.errors[0])
		if mass>cap: why="超重 %s    ·    E 换机车或拆车"%_number(mass-cap)
		_text(g,why,366,556,15,DANGER,318,MIDDLE,true)
	elif salt and not g.ctrl.line.error.is_empty():
		_text(g,g.ctrl.line.error,364,557,14,DANGER,326,MIDDLE)
	elif salt and g.ctrl.line.note.begins_with("虎岭已签收"):
		_text(g,g.ctrl.line.note,370,557,13,ORANGE,312,MIDDLE)
	elif extra<0:
		_text(g,"接罐后限速 15 km/h",366,557,17,DANGER,318,MIDDLE,true)
	_text(g,"出库",708,557,15,SOFT)
	_text(g,_number(mass)+" / "+_number(cap),755,557,19,WHITE if mass<=cap else DANGER,171,RIGHT,true)
	g.draw_rect(Rect2(939,553,96,7),Color("#ffffff38"))
	g.draw_rect(Rect2(939,553,96*clampf(float(mass)/cap,0,1),7),ORANGE if mass<=cap else DANGER)
	g.draw_line(Vector2(1035,550),Vector2(1035,563),WHITE,1.5)
	_text(g,"双罐后" if salt else "接罐后",1055,557,15,SOFT)
	_text(g,("余 " if extra>=0 else "超 ")+_number(absi(extra)),1110,557,21,ORANGE if extra>=0 else DANGER,131,RIGHT,true)
	g.draw_line(Vector2(38,597),Vector2(1242,597),EDGE)
	var guide:bool=g.ctrl.tutorial!=null and g.ctrl.tutorial.visible
	_bind(g,"shop",Rect2(28,621,137,61))
	_key(g,"E",39,654)
	_text(g,"军备库",75,654,18,WHITE,-1,HORIZONTAL_ALIGNMENT_LEFT,true)
	var enabled:bool=q.rear_loco or q.remaining_budget>=q.rear_loco_cost
	_bind(g,"rear",Rect2(168,621,202,61),enabled)
	_key(g,"K",179,654,WHITE if enabled else SOFT)
	_text(g,"摘尾机" if q.rear_loco else "挂尾机",215,654,17,WHITE if enabled else SOFT,-1,HORIZONTAL_ALIGNMENT_LEFT,true)
	_text(g,("+$" if q.rear_loco else "$")+_number(q.rear_loco_cost),278,654,17,ORANGE if enabled else DANGER,-1,HORIZONTAL_ALIGNMENT_LEFT,true)
	var tone:=SOFT if not g.history.is_empty() else Color("#88817a")
	_bind(g,"undo",Rect2(384,621,110,60),not g.history.is_empty())
	_key(g,"Z",394,654,tone)
	_text(g,"撤销",429,654,17,tone)
	g.draw_line(Vector2(508,634),Vector2(508,674),EDGE)
	if g.selected>=0:
		_bind(g,"remove",Rect2(535,621,151,60))
		_text(g,"Del   拆车",552,654,17)
		if g._capacity()>0:
			_bind(g,"gun",Rect2(694,621,169,60))
			_text(g,"调整炮塔",719,654,17)
	elif g._is_task(g.selected):
		_text(g,_label(g,g.selected)[0]+"   ·   随车出发",543,654,16,SOFT,373)
	elif not relief.is_empty():
		var rect:=Rect2(529,627,393,52)
		var hover:=_bind(g,"relief",rect)
		Kit.tab_plate(g,rect,Color(ORANGE,.22 if hover else .09),ORANGE,7)
		_key(g,"R",545,654,ORANGE)
		var engine:String=g.sim.bundle.locos[relief].name
		var cost:int=g.offers[relief].quote.total_cost-q.total_cost
		_text(g,"换用 %s   $%s   ·   保留炮车"%[engine,_number(cost)],581,654,16,ORANGE,333,MIDDLE,true)
	else:
		var detail: String = "换端行驶，牵引上限不变" if hot=="rear" or q.rear_loco or mass>cap else "最高 %d km/h" % g.sim.bundle.locos[g._car_id(g.ENGINE)].max_speed_kmh
		if not (hot=="rear" or q.rear_loco or mass>cap):
			detail+="    ·    全长 %.1f m" % g.total_m
		_text(g,detail,543,654,16,SOFT,374)
	var r:=Rect2(950,623,290,60)
	var go:bool=q.can_depart
	_bind(g,"depart",r,go)
	Kit.departure(g,r,hot=="depart",go)
	_text(g,g.depart_btn.text if go else "调整编组后出发",972,653,22,BG if go else DANGER,232,HORIZONTAL_ALIGNMENT_LEFT,true)
	if go and not guide:
		_text(g,"ENTER",1127,653,15,BG,-1,HORIZONTAL_ALIGNMENT_LEFT,true)


func _overlay(g) -> void:
	hits.clear()
	g.draw_rect(Rect2(0,0,1280,720),Color("#030608bd"))
	var compact:bool=not menu and not g.ctrl.line.salt
	var r:=Rect2(260,171,760,378) if compact else Rect2(260,104,760,512)
	var dy:=int(r.position.y)-104
	Kit.tab_plate(g,r,Color("#14191cfb"),EDGE,15)
	g.draw_rect(Rect2(260,104+dy,760,4),ORANGE)
	_text(g,"整备选项" if menu else "作业与牵引",291,145+dy,23,WHITE,-1,HORIZONTAL_ALIGNMENT_LEFT,true)
	_bind(g,"close",Rect2(870,120+dy,125,49))
	_text(g,"关闭    Esc",897,145+dy,16,SOFT)
	if menu:
		var salt:bool=g.ctrl.line.salt
		var data: Array = [
			["briefing","任务简报   I"],["crew","乘务组"],["skills",g.buttons.skills.text],
			["career","成就与声望   G"],["all_stock",g.buttons.all_stock.text],["clear","清空自选车厢"],
			["fit","自动配装护卫"],["leg","行动选择   Q"],["menu","主菜单"]]
		if salt:
			data.append(["salt_recover","沿用 01 编组   F2"])
			if not g.ctrl.line.resume_label().is_empty():data.append(["salt_resume",g.ctrl.line.resume_label()])
		else:
			data.append_array([["map_mode",g.buttons.map_mode.text],["story",g.buttons.story.text],["tutorial","教程"]])
			if g.sim.bundle.level.has("freight_example"):data.append(["example","货运示范车厢"])
		if g.selected>=0:
			data.append_array([["back","车厢后移"],["front","车厢前移"]])
		for i in data.size():
			var key:String=data[i][0]
			var cell:=Rect2(292+i%3*236,188+floori(i/3.0)*69,224,56)
			var live:bool=not g.buttons[key].disabled
			Kit.tab_plate(g,cell,Color("#41362a") if hot=="option:"+key else Color("#263039"),ORANGE if hot=="option:"+key else EDGE)
			_bind(g,"option:"+key,cell,live)
			_text(g,data[i][1],cell.position.x,cell.get_center().y,16,WHITE if live else Color("#879398"),224,MIDDLE)
		var tooltip: String = "自选车厢可在全列视图中拖动换序。"
		if hot.begins_with("option:"):
			var hint:String=g.buttons[hot.trim_prefix("option:")].tooltip_text
			if hint: tooltip=hint.get_slice("\n",0)
		_text(g,tooltip,292,570,15,SOFT,698)
	else:
		var q:Dictionary=g.quote
		var cap:int=q.max_traction_weight
		var stages:=Chart.stages(g.sim.bundle,q,g.ctrl.line.route)
		var axis:=cap
		for row in stages:axis=maxi(axis,row[1])
		for i in stages.size():
			var y:=198+dy+i*(47 if compact else 42)
			var row:Array=stages[i]
			_text(g,row[0],293,y,17)
			Chart.bar(g,Rect2(420,y-5,351,10),row[1],cap,axis)
			_text(g,"%s / %s"%[_number(row[1]),_number(cap)],782,y,17,WHITE if row[1]<=cap else DANGER,204,RIGHT,true)
		var foot:=int(r.end.y)-103
		var reserve:=cap-int(q.post_dropoff_pickup_weight)
		g.draw_line(Vector2(292,foot-35),Vector2(988,foot-35),EDGE)
		var task:="D 停稳按 E 交客　→　P 二道接罐　→　F 三峰低于 50 km/h"
		if g.ctrl.line.salt:
			task="F 龙浦库　二道接油 21，四道接油 24　→　H 虎岭签收"
		elif not g.manual_dropoff():
			task="D 进站自动卸客　→　P 二道接罐　→　F 三峰低于 50 km/h"
		_text(g,task,292,foot,17,ORANGE)
		var detail:="专车 $%d    ·    押运 $%d" % [q.freight_reward,q.bounty_reward]
		if q.supply_capacity>0: detail+="    ·    储备 %d%%" % q.supply_capacity
		if reserve<0: detail="接罐后超重 %d，限速 15 km/h" % -reserve
		elif q.supply_capacity<=0 and q.freight_reward==0 and q.bounty_reward==0:
			detail="接罐后牵引余量 %d" % reserve
		if not q.can_depart: detail=str(q.errors[0])
		_text(g,detail,292,foot+54,16,SOFT if q.can_depart and reserve>=0 else DANGER,525)
		var brief:=Rect2(830,foot+30,171,50)
		Kit.tab_plate(g,brief,Color("#29343a"),EDGE)
		_bind(g,"brief",brief)
		_text(g,"行车简报  →",857,foot+54,16,WHITE)


func draw(g) -> void:
	hits.clear()
	_hall(g)
	_vehicles(g)
	_navigator(g)
	_header(g)
	_tags(g)
	_footer(g)
	if menu or g.show_load:
		_overlay(g)


func close(g) -> void:
	menu = false
	g.show_load = false
	down = ""
	hot = ""
	sliding = false
	g.drag_car = -1
	g.drag_target = -1
	g.workshop.visible = not (g.outfitting or g.terminal.visible)
	g.mouse_default_cursor_shape = Control.CURSOR_ARROW
	g.queue_redraw()


func seek(g,index:int) -> void:
	if not g.train_boxes.has(index): index = g.ENGINE
	var r:Rect2 = g.train_boxes[index]
	var d:float = (g.workshop.right - r.get_center().x) / g.px_per_m
	if index != g.selected:
		g.slot = 0
	g.selected = index
	g._camera(d - .5*g.SPAN/g.NEAR_SCALE)
	g.refresh()


func _step(g,dir:int) -> void:
	var order:Array=g.train_boxes.keys()
	var pos:int=clampi(order.find(g.selected)+dir,0,order.size()-1)
	seek(g,order[pos])


func _tools(g) -> void:
	g.escort_plan=g._plan_escort()
	g.buttons.fit.disabled=g.escort_plan.is_empty()
	menu=true
	g.workshop.hide()
	g.queue_redraw()


func key(g,event:InputEventKey) -> bool:
	if menu or g.show_load:
		if event.keycode in [KEY_ESCAPE,KEY_ENTER,KEY_KP_ENTER,KEY_TAB,KEY_J]:
			close(g)
		elif event.keycode==KEY_I:
			close(g)
			g._open_dispatch()
		return true
	match event.keycode:
		KEY_V: g._camera(g.pan_m,not g.full_train)
		KEY_HOME: seek(g,g.train_boxes.keys().front())
		KEY_END: seek(g,g.ENGINE)
		KEY_LEFT: _step(g,-1)
		KEY_RIGHT: _step(g,1)
		KEY_Z: g._undo()
		KEY_R:
			if _relief(g).is_empty(): return false
			_swap_engine(g)
		KEY_TAB: _tools(g)
		KEY_DELETE: g._remove()
		_: return false
	return true


func _hit(pos:Vector2) -> String:
	var keys:=hits.keys()
	keys.reverse()
	for id:String in keys:
		if hits[id].has_point(pos):
			return id
	return ""


func _gun(g) -> void:
	g.outfitting=true
	g._switch_tab(g.TAB_GUN,-1,0,g._mounted())


func _activate(g,id:String) -> void:
	g.ctrl._close_tutorial()
	match id:
		"terminal","option:leg": g.open_terminal()
		"tools": _tools(g)
		"close": close(g)
		"brief":
			close(g)
			g._open_dispatch()
		"zoom": g._camera(g.pan_m,not g.full_train)
		"list": g._toggle_load()
		"shop": g._open_store()
		"mu": g._open_mu()
		"funds": g.ctrl.line.toggle_funds()
		"carry_plan": g._save_for_editor()
		"rear": g._toggle_rear_loco()
		"undo": g._undo()
		"relief": _swap_engine(g)
		"prev": _step(g,-1)
		"next": _step(g,1)
		"depart":
			if g.quote.can_depart: g.ctrl._depart_from_garage()
		"remove": g._remove()
		"gun": _gun(g)
		_:
			var arg:=id.get_slice(":",1)
			if id.begins_with("option:"):
				close(g)
				if not g.buttons[arg].disabled:
					g.buttons[arg].pressed.emit()
				return
			var index:=int(arg)
			if not g.train_boxes.has(index): return
			var action:bool=not g.full_train and index==g.selected and not id.begins_with("seek:")
			seek(g,index)
			if index>=0:
				g._focus_car(index)
			if action:
				if index in [g.ENGINE,g.REAR_ENGINE]: g._open_store()
				elif g._is_task(index): g._toggle_load()
				elif g._capacity()>0: _gun(g)
				else:
					g.outfitting=true
					g._focus_car(index)


func mouse(g,event:InputEventMouse) -> bool:
	var p:=event.position
	var id:=_hit(p)
	if event is InputEventMouseMotion:
		if not down.is_empty() and (sliding or p.distance_to(start)>5):
			sliding=true
			if g.drag_car>=0:
				g.drag_target=maxi(-1,g._hit_car(p))
				g.queue_redraw()
			elif not g.full_train and (down=="pan" or down.begins_with("car:")):
				g._camera(original+(p.x-start.x)/g.NEAR_SCALE)
			return true
		if hot!=id:
			hot=id
			g.mouse_default_cursor_shape=Control.CURSOR_ARROW if hot.is_empty() else Control.CURSOR_POINTING_HAND
			g.queue_redraw()
		return true
	if not event is InputEventMouseButton:return false
	var button:int=event.button_index
	if button in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN,MOUSE_BUTTON_WHEEL_LEFT,MOUSE_BUTTON_WHEEL_RIGHT]:
		if event.pressed and not (menu or g.show_load or g.full_train):
			var dir:=1 if button in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_LEFT] else -1
			g._camera(g.pan_m+dir*5.8*maxf(.1,event.factor))
		return true
	if button not in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_MIDDLE,MOUSE_BUTTON_RIGHT]:return false
	if event.pressed:
		start=p
		original=g.pan_m
		sliding=false
		down=id if button==MOUSE_BUTTON_LEFT else ""
		if menu or g.show_load:
			if not Rect2(260,104,760,512).has_point(p): close(g)
		elif down.is_empty() and p.y<535:
			down="pan"
		elif down.begins_with("car:") and (g.full_train or event.shift_pressed):
			g.drag_car=maxi(-1,int(down.get_slice(":",1)))
		return true
	var clicked:=not sliding and down==id and not down.is_empty()
	var from:int=g.drag_car
	var to:int=g.drag_target
	down=""
	g.drag_car=-1
	g.drag_target=-1
	sliding=false
	if clicked: _activate(g,id)
	elif from>=0 and to>=0: g._move(from,to)
	g.queue_redraw()
	return true
