extends Control

const Kit := preload("res://view/battle/field_kit.gd")
const Cab := preload("res://view/battle/salt_cab.gd")
const COVER := preload("res://assets/salt/harbour.png")
const MAP := preload("res://assets/salt/survey.webp")
const CREAM := Kit.PAPER
const GOLD := Kit.GOLD
const GREEN := Kit.LIME
const MUTED := Kit.MUTED
const INK := Color("#0a141c")
const GLASS := Color("#0b1922ee")
const LINE := Color("#526672")
const JOB := {"B":"渔浦 · 交客 12","C":"三号门吊 · 交平 37","D":"洗车所 · 交工 03","E":"清泉站 · 接护 06","F":"龙浦库 · 分接双罐","H":"下一站 · 虎岭"}
const Record := preload("res://sim/train/salt_record.gd")
const Orders := preload("res://sim/mission/salt_contracts.gd")
const MINUTES := preload("res://view/battle/depot_chart.gd").MINUTES
var log_offset := 0
const HOW := preload("res://view/battle/depot_chart.gd").ACTIONS
const NOTES := ["海闸先交工 03  /  直堤空袭","矿站应答  /  沙里避空袭","海闸先交平 37  /  穿松岛机场","沿湖伏击  /  反向补给线"]
var ctrl
var buttons := {}
var ticket_box:=Rect2()
var ticket_button:=Rect2()
var ticket_key:=0
const Ticket:=preload("res://view/battle/salt_ticket.gd")
var origin := Vector2.ZERO
var error := ""


func _text(value: String,x: float,y: float,px := 18,col := CREAM,strong := false,w := -1.0,align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(Kit.font(strong),Vector2(x,y),value,align,w,px,col)


func _button(r: Rect2,label: String,key: int,lit := false,ready_now := true) -> void:
	var hot := r.has_point(get_local_mouse_position()-origin)
	buttons[key] = r
	Kit.button(self,r,lit,hot,not ready_now)
	var ink := MUTED if not ready_now else (INK if lit else CREAM)
	_text(label,r.position.x,r.position.y+r.size.y*0.5+6,18 if ready_now else 16,ink,true,r.size.x,HORIZONTAL_ALIGNMENT_CENTER)


func click(p: Vector2, activate := true) -> bool:
	if ctrl.mode=="drive" and ticket_box.has_point(p):
		# Use the button the player actually saw. A redraw between press and
		# release must not substitute another switch or fire the gun below it.
		if activate and ticket_button.has_point(p) and ticket_key!=0:
			var fresh:Dictionary=Ticket.current(ctrl.run)
			if fresh.get("key",0)==ticket_key or (ticket_key==KEY_G and ctrl.ticket_flash_end>ctrl.run.sim_time and fresh.is_empty()):
				ctrl.key(ticket_key)
		return true
	for k: int in buttons:
		if buttons[k].has_point(p-origin):
			# The map strip and fixed Tab button share a command.
			if activate: ctrl.key(absi(k))
			return true
	return ctrl.mode!="drive" or p.y >= size.y-(186 if ctrl.mini_open else 104) or p.y < 54 or (ctrl.yard_active() and Rect2(10,60,330,142).has_point(p))


func _draw() -> void:
	buttons.clear()
	ticket_box=Rect2()
	ticket_button=Rect2()
	ticket_key=0
	if ctrl.mode=="drive":
		origin = Vector2.ZERO
		Cab.draw(self)
		return
	draw_rect(Rect2(Vector2.ZERO,size),INK if ctrl.mode=="briefing" else Color("#061119c9"))
	origin = ((size-Vector2(1280,720))*0.5).round()
	draw_set_transform(origin)
	match ctrl.mode:
		"briefing","confirm": _briefing()
		"preview": _preview()
		"map": _map(ctrl.run)
		"orders": _orders(ctrl.run)
		"pause","result": _result(ctrl.run)


func _clock(time: float) -> String:
	return "%02d:%02d" % [int(time)/60,int(time)%60]


func _record_title(i: int) -> String:
	var record: Dictionary = ctrl.slots.records[i]
	if record.is_empty(): return ""
	var saved: Dictionary = record.snap
	var route: String = ctrl.orders.routes[saved.combat_stats.dispatch.route].label
	return ("重玩末段" if record.get("finished",false) else ("续行" if i==0 else "上一趟")) + "  " + route + "  " + _clock(saved.sim_time)


func _stock_text(count: int) -> String:
	if count == 0: return "海津首胜开放全装备与自由选关，获得 $50000 和本趟余款"
	return "已签收 %d / 4 条线路    ·    全装备、自由选关和资金继承已开放" % count


func _briefing() -> void:
	Kit.beam(self,Rect2(0,0,1280,720))
	var banner := Rect2(0,0,1280,224)
	draw_texture_rect_region(COVER,banner,Rect2(0,101,COVER.get_width(),COVER.get_width()*224.0/1280.0))
	Kit.gradient(self,banner,Color("#06101735"),Color("#04101bcc"))
	_text("02    /    亚洲同盟联运处    ·    海津机务段",46,49,18,GOLD,true)
	draw_string_outline(Kit.font(true),Vector2(42,130),"海津军港",0,-1,56,6,INK)
	_text("海津军港",42,130,56,CREAM,true)
	var ready:bool = ctrl.host.line.salt
	var garage = ctrl.host.cockpit_hud.garage_panel
	var mission:String = "签收 01 后开放新车次" if ctrl.host.line.resume_label()=="" else "旧车次可续行"
	if ready:
		var model: String = garage.mu.name_label() if garage.mu.active else garage.sim.bundle.locos[ctrl.host.starter_loco].name
		mission = "%s   /   军费 $%d" % [model,6300+ctrl.host.line.funds()]
	_text(mission,47,190,19,CREAM,true)
	_button(Rect2(1039,32,198,44),"Tab  回库改装" if ready else "Tab  返回",KEY_TAB)
	_text("线路",47,256,21,GOLD,true)
	_text("DF4C 巡航估时  ·  含调车",122,256,15,MUTED)
	_button(Rect2(649,227,178,39),"M   比较地图",KEY_M)
	for i in 4:
		var r := Rect2(46+300*i,277,286,103)
		var selected: bool = i==ctrl.route
		buttons[KEY_1+i] = r
		var hover := r.has_point(get_local_mouse_position()-origin)
		if selected: Kit.paper(self,r)
		else: Kit.beam(self,r)
		draw_rect(r,GOLD if selected or hover else LINE,false,2)
		var ink := Color("#28231c") if selected else CREAM
		var hint := Color("#604c33") if selected else MUTED
		var x := r.position.x+16
		_text(str(i+1)+"   "+ctrl.orders.routes[i].label,x,310,21,ink,true)
		_text("%d 分" % MINUTES[i],x+170,310,17,ink,true,84,HORIZONTAL_ALIGNMENT_RIGHT)
		draw_rect(Rect2(x,324,254,6),Color(hint,.3))
		draw_rect(Rect2(x,324,254.0*MINUTES[i]/MINUTES.max(),6),Color("#8d4a24") if selected else GREEN)
		var row: Dictionary = ctrl.history.get(str(i),{})
		_text(["直堤空袭","矿站应答","松岛机场","湖岸伏击"][i],x,360,16,hint,true)
		_text("最佳 %d 星"%row.stars if row else "未签收",x+158,360,15,ink,true,96,HORIZONTAL_ALIGNMENT_RIGHT)
	Kit.plate(self,Rect2(42,396,785,294),true)
	Kit.plate(self,Rect2(845,396,392,294),true)
	_text("作业顺序",63,433,20,GOLD,true)
	_text("C / D 可换序    ·    双罐可换序",382,432,16,MUTED,false,422,HORIZONTAL_ALIGNMENT_RIGHT)
	var list := _stops()
	draw_line(Vector2(103,478),Vector2(760,478),LINE,3)
	for j in 7:
		var x := 105+j*109
		var lit:bool = ctrl.selected_stop==j
		var hit:=Rect2(x-49,448,98,87)
		buttons[KEY_F1+j]=hit
		if hit.has_point(get_local_mouse_position()-origin): draw_rect(hit,Color("#d2b07026"))
		draw_circle(Vector2(x,478),21,GOLD if lit else GREEN,true,-1,true)
		_text(list[j][0] if j not in [4,5] else "F",x-21,485,18,INK,true,42,HORIZONTAL_ALIGNMENT_CENTER)
		_text(list[j][2],x-52,522,16,GOLD if lit else CREAM,true,104,HORIZONTAL_ALIGNMENT_CENTER)
	var tip: String = "先交工 03   ·   全列抢修，载平 37 过桥限速 37" if ctrl.route<2 else "先交平 37   ·   过桥限速放宽至 73"
	if ctrl.selected_stop>=0:
		var row:Array=list[ctrl.selected_stop]
		tip=row[1]+"    "+row[3]
	_text(tip,64,562,17,GREEN,true,601)
	_text("点站牌 / F1–F7",651,562,15,MUTED,false,152,HORIZONTAL_ALIGNMENT_RIGHT)
	draw_line(Vector2(63,580),Vector2(805,580),LINE)
	var ticket := Orders.preview(ctrl.route)
	_text("可选   "+ticket.name,64,614,17,GOLD,true)
	_text(HOW[ctrl.route],64,647,17,CREAM,true,513)
	_text(ticket.reward,565,647,16,GREEN,true,236,HORIZONTAL_ALIGNMENT_RIGHT)
	_text("试用  ·  不记经验和签收" if ctrl.trial else _stock_text(ctrl.history.size()),64,677,15,MUTED,true,735)
	_button(Rect2(859,411,200,43),"Q   "+SimulationWorld.DIFFICULTIES[ctrl.difficulty].name,KEY_Q)
	_button(Rect2(1066,411,157,43),"V   敌情 %02d" % (ctrl.wave+1),KEY_V)
	_button(Rect2(859,466,364,51),"采用线路   ·   回库    Enter" if ready else "返回    Enter",KEY_ENTER,true)
	for i in 2:
		if ctrl.slots.records[i].is_empty(): continue
		_button(Rect2(859,528+i*49,364,42),("C   " if i==0 else "L   ")+_record_title(i),KEY_C if i==0 else KEY_L)
	_text("H 抢修    ·    首次付费需再按确认",861,665,16,MUTED,true)
	if error!="": _text(error,45,712,15,Kit.WARNING)
	if ctrl.mode=="confirm": _confirm()


# 合同顺序、真实走向和已办状态决定列表。旧档缺少历史时只展示勾选状态。
func _stops(s=null) -> Array:
	var list := [
		["B","渔浦","交客 12","客 12 对准黄框停稳   ·   E 交客   ·   G 继续"],
		["D","洗车所","交工 03","工 03 对准洗车位   ·   先交全列抢修，平 37 加固"],
		["C","三号门吊","交平 37","平 37 对准吊钩   ·   先交解除栈桥重载限速"],
		["E","清泉站","接护 06","E 接押运车   ·   G 前往龙浦"],
		["21","龙浦二道","接油 21","列尾清岔停稳后 R 倒接"],
		["24","龙浦四道","接油 24","列尾清岔停稳后 R 倒接"],
		["H","虎岭","签收","双罐与护车齐备   ·   低于 50 进站"]]
	var first_c:bool=ctrl.route>=2
	if s!=null:
		if s.done("C")!=s.done("D"): first_c=s.done("C")
		elif not s.done("C") and s.approach in ["C","D"]: first_c=s.approach=="C"
		elif s.done("C"): first_c=s.dispatch.get("first_unload","C" if first_c else "D")=="C"
		if s.dispatch.get("yard_first","21")=="24": list.insert(4,list.pop_at(5))
	if first_c: list.insert(1,list.pop_at(2))
	return list


func _confirm() -> void:
	buttons.clear()
	draw_rect(Rect2(0,0,1280,720),Color("#03090fdc"))
	Kit.beam(self,Rect2(253,173,774,374))
	_text("另开一趟    /    "+ctrl.orders.routes[ctrl.route].label,295,233,28,GOLD,true)
	_text("首次保存时，当前车次会移到「上一趟」。发车后未保存就退出，原档不变。",295,277,17,CREAM)
	_text("当前车次      "+_record_title(0),295,323,19,GREEN,true)
	if not ctrl.slots.records[1].is_empty():
		_text("将被替换      "+_record_title(1),295,362,19,Kit.WARNING,true)
		_button(Rect2(785,328,194,46),"L    改开上一趟",KEY_L)
	else: _text("上一趟的位置目前空着。",295,362,17,MUTED)
	_text("交接、合钩和成功抢修会保存进度。",295,405,17,MUTED)
	_button(Rect2(295,441,196,57),"Esc   取消",KEY_ESCAPE)
	_button(Rect2(507,441,213,57),"C   继续当前车次",KEY_C)
	_button(Rect2(736,441,247,57),"Enter   确认发新车",KEY_ENTER,true)


# Labels are offset in screen space, shared by route planning and live dispatch.
const TAG_OFFSET := {
	"A": Vector2(0,37), "W": Vector2(20,24), "M": Vector2(-32,-33),
	"E": Vector2(10,-25), "Y": Vector2(-14,24), "F": Vector2(48,10), "z": Vector2(-16,-26)
}
var preview_graph: SimTrackGraph


func _map_frame(r: Rect2) -> void:
	Kit.beam(self,Rect2(0,0,1280,720))
	Kit.plate(self,r.grow(7),true)
	draw_texture_rect(MAP,r,false,Color("#c9cbca"))
	draw_rect(r,Color("#cfad7a"),false,1)
	for i in 25:
		var x := r.position.x+r.size.x*i/24
		var length := 7 if i%4==0 else 3
		draw_line(Vector2(x,r.position.y),Vector2(x,r.position.y+length),CREAM,1)
		draw_line(Vector2(x,r.end.y),Vector2(x,r.end.y-length),CREAM,1)


func _map_tag(id: String,tag: String,pos: Vector2,frame: Rect2,tint: Color) -> void:
	var dim := Vector2(maxf(58,tag.length()*15+14),24)
	var shift: Vector2 = TAG_OFFSET.get(id,Vector2(0,24 if id in ["B","D","g","Q","B2","J","f"] else -25))
	var corner := (pos+shift-dim*.5).clamp(frame.position+Vector2(2,2),frame.end-dim-Vector2(2,2)).round()
	var box := Rect2(corner,dim)
	var join := pos.clamp(corner,box.end)
	draw_line(pos,join,INK,4,true)
	draw_line(pos,join,tint,1.5,true)
	draw_rect(box,Color("#08161df5"))
	draw_rect(box,Color(tint,.62),false,1)
	_text(tag,corner.x,corner.y+18,15,tint,true,dim.x,HORIZONTAL_ALIGNMENT_CENTER)
	draw_circle(pos,7,INK)
	draw_circle(pos,4.6,tint)


func _commission_pin(id:String,pos:Vector2,frame:Rect2,label:String) -> bool:
	var label_key: String = [{},{"K":"  W","Z":"  慢行"},{"o":"  侦察","f":"  慢行"},{"X":"  停稳"}][ctrl.route].get(id,"")
	if label_key!="":
		_map_tag(id,label+label_key,pos,frame,GOLD)
		draw_circle(pos,10.0,GOLD,false,2.5,true)
		return true
	return false


func _preview() -> void:
	if not preview_graph:
		preview_graph = SimTrackGraph.new()
		preview_graph.build_from_level(ctrl.orders)
	var route: Dictionary = ctrl.orders.routes[ctrl.route]
	var base := Vector2(72,72)
	var scale_map := 1136.0/63000.0
	var frame := Rect2(base,Vector2(1136,545.28))
	_map_frame(frame)
	_text("海津机务段    /    进路预览",73,49,24,CREAM,true)
	_text(ctrl.dispatch_text.routes[ctrl.route].title+"    ·    约 %d 分钟    ·    正线 %.1f 万 u" % [MINUTES[ctrl.route],route.length/10000.0],463,47,18,GOLD,true)
	_button(Rect2(1000,16,208,43),"M    返回简报",KEY_M)
	var chosen := {}
	for i in range(1,route.via.size()):
		chosen[route.via[i-1]+"-"+route.via[i]] = true
		chosen[route.via[i]+"-"+route.via[i-1]] = true
	for lit in [false,true]:
		for edge: Dictionary in preview_graph.edges.values():
			if edge.id.ends_with("!") or chosen.has(edge.id)!=lit: continue
			var pts := PackedVector2Array()
			for i in range(0,edge.pts.size(),6):
				pts.append(base+edge.pts[i]*scale_map)
			pts.append(base+edge.pts[-1]*scale_map)
			draw_polyline(pts,INK,6.0 if lit else 3.0,true)
			draw_polyline(pts,GOLD if lit else MUTED,3.0 if lit else 1.2,true)
	for node in ctrl.orders.nodes:
		if not node.id in route.via or not node.id in ["A","B","C","D","M","E","F","H","K","Z","J","o","f","Q","g","B2","z"]: continue
		var pos: Vector2 = base+Vector2(node.pos[0],node.pos[1])*scale_map
		if not _commission_pin(node.id,pos,frame,node.label): _map_tag(node.id,node.label,pos,frame,GOLD)
	_text("金线为预排进路    /    "+HOW[ctrl.route],74,647,17,CREAM,true)
	for i in 4:
		_button(Rect2(73+i*287,663,272,42),str(i+1)+"    "+ctrl.orders.routes[i].label,KEY_1+i,i==ctrl.route)


func _guide(s) -> String:
	var p: SimConsist = s.player
	var back_key := "R" if not p.has_rear_loco() else ("D" if p.rear_cab else "K")
	if s.shunting_nine():
		if s.collected_bonuses.has("09"): return "正在清岔" if p.target_speed_kmh>0 else "G 驶回正线"
		if p.target_speed_kmh<0: return "倒入 09   ·   等待领料"
		if absf(p.speed_kmh)>0.01: return "进路已开   ·   正在制动"
		return back_key+" 倒入 09 领料"
	if not s.dispatch.spur.is_empty(): return back_key+" 原路退出" if p.target_speed_kmh==0 else ("退出支线  ·  待清岔" if p.target_speed_kmh<0 else "支线尽头自动制动")
	if s.can_take_nine() and not s.collected_bonuses.has("09"): return "Q 选 09 并停车   /   直行走正线"
	if ctrl.yard_active():
		if s.dispatch.backing and p.target_speed_kmh<0: return "倒接油 "+s.next_oil()+"   ·   等待合钩"
		if ctrl.ready_to_reverse(): return back_key+" 倒接油 "+s.next_oil()
		if p.target_speed_kmh>0 or absf(p.speed_kmh)>0.01: return "牵出中   ·   等待列尾清岔停车"
		return "G 牵出清岔"
	if s.approach in ["B","C","D","E"] and s.distance<=1800 and s.dispatch.get("operations",false):
		var alignment_guide: String = s.station_guide_text()
		if alignment_guide != "":
			return alignment_guide
	if s.approach in ["B","C","D","E"] and s.station_ready():
		return "E "+str({"B":"交客 12","C":"卸平 37","D":"交工 03","E":"接护 06"}[s.approach])
	if p.target_speed_kmh==0 and absf(p.speed_kmh)<0.5:
		if s.both(): return "G 牵出双罐，驶向虎岭"
		if s.done("B") and not s.done("C") and not s.done("D") and s.dispatch.get("operations",false):
			return "G 发车 · 海闸 Q 可改先交顺序"
		return "G 向前发车"
	if s.facing!="" and s.facing_distance<2600:
		return "开往 %s   ·   距岔 %d u    /   Q 可改道" % [s.direction_name(s.graph.nodes[s.facing]),s.facing_distance]
	if s.coasting: return "C 恢复牵引"
	if s.board!="": return "自动控速"
	return "沿当前进路行车" if s.approach=="" else str({"B":"交客 12","C":"卸平 37","D":"交工 03","E":"接护 06","F":"倒接双罐","H":"护送签收"}.get(s.approach,"探索支线"))


func _map(s) -> void:
	var base := Vector2(44,76)
	var scale_map := 1192.0/63000.0
	var frame := Rect2(base,Vector2(1192,572.16))
	_map_frame(frame)
	_text("海津机务段    /    "+ctrl.orders.routes[ctrl.route].label,43,46,24,CREAM,true)
	var state: String = s.dispatch.get("contract",{}).get("state","")
	var summary: String = {"open":"委托进行中","done":"委托已完成","missed":"委托已错过"}.get(state,"J 查委托")
	_text("军需 %d / 11    ·    %s" % [s.collected_bonuses.size(),summary],425,45,17,GOLD,true,268)
	for i in 4:
		_button(Rect2(708+i*133,15,124,40),str(i+1)+"  "+["进路","作业","补给","战况"][i],KEY_1+i,ctrl.map_layer==i)
	var track := {}
	var loco: Dictionary = s.player.find_loco()
	var eid: String = loco.edge_id
	var direction: int = s.get_active_travel_sign()
	if absf(s.player.speed_kmh)<0.05 and s.player.target_speed_kmh==0:
		direction = -1 if s.dispatch.backing or not s.dispatch.spur.is_empty() else 1
		if s.shunting_nine(): direction = 1 if s.collected_bonuses.has("09") else -1
	var d: int = int(loco.dir)*direction
	var bridge_jobs := int(s.done("C"))+int(s.done("D"))
	for i in 64:
		if track.has(eid): break
		track[eid] = true
		var id: String = s.graph.get_exit_node(eid,d)
		var step: Dictionary = s.graph.step_across_node(id,eid,false)
		if step.blocked: break
		if id in ["C","D"] and not s.done(id):
			bridge_jobs += 1
			if bridge_jobs == 2: break
		if id=="F" and not s.both() and direction>0:
			track["F-p"] = true
			break
		eid = step.edge_id
		d = step.dir
	for e: Dictionary in s.graph.edges.values():
		if e.id.ends_with("!") and not s.dispatch.seen.has(e.id): continue
		var path := PackedVector2Array()
		for j in range(0,e.pts.size(),6): path.append(base+e.pts[j]*scale_map)
		path.append(base+e.pts[-1]*scale_map)
		draw_polyline(path,INK,5,true)
		draw_polyline(path,GOLD if track.has(e.id) else Color("#b8c8cf"),3 if track.has(e.id) else 1.4,true)
	for id: String in ["A","B","W","D","C","M","E","Y","X","F","H","K","Z","J","o","f","Q","g","B2","z"]:
		if id=="Z" and (ctrl.route!=1 or not s.dispatch.get("operations",false)): continue
		if ctrl.map_layer!=0 and id not in ["B","C","D","E","F","H","M"]: continue
		if ctrl.map_layer==2 and id!=s.approach: continue
		var node: Dictionary = s.graph.nodes[id]
		var p: Vector2 = base+node.pos*scale_map
		if ctrl.map_layer==0 and s.dispatch.get("contract",{}).get("state")=="open" and (s.dispatch.get("operations",false) or id in ["K","f"]) and _commission_pin(id,p,frame,node.label): continue
		var c := GREEN if s.done(id) or (id=="F" and s.both()) else (GOLD if id==s.approach else CREAM)
		_map_tag(id,id+"  "+str({"B":"客12","C":"平37","D":"工03","E":"护06","F":"双罐","H":"签收","M":"栈桥"}.get(id,id)) if ctrl.map_layer==1 else node.label,p,frame,c)
	for id in s.depots:
		if ctrl.map_layer!=2: break
		var cache: Dictionary = s.depots[id]
		if not s.dispatch.seen.has(cache.edge): continue
		var q: Vector2 = base+cache.pose.pos*scale_map
		draw_circle(q,10,INK)
		draw_circle(q,8,GREEN if s.collected_bonuses.has(id) else GOLD)
		draw_line(q+Vector2(-5,0),q+Vector2(5,0),INK,2.0)
		draw_line(q+Vector2(0,-5),q+Vector2(0,5),INK,2.0)
	if ctrl.map_layer==3:
		var visible_count:=0
		for unit:Dictionary in s.active_enemies:
			if not unit.alive or not s.is_visible(unit.pos):continue
			var q:Vector2=base+unit.pos*scale_map
			draw_circle(q,9,INK)
			draw_line(q-Vector2(5,5),q+Vector2(5,5),Kit.WARNING,3,true)
			draw_line(q-Vector2(5,-5),q+Vector2(5,-5),Kit.WARNING,3,true)
			visible_count+=1
		Kit.plate(self,Rect2(58,91,216,41),true)
		_text("视野内敌军   %d" % visible_count,73,119,17,Kit.WARNING,true)
	var here: Vector2 = base+loco.pos*scale_map
	draw_circle(here,12,Color("#131c22"))
	draw_circle(here,12,Color.WHITE,false,3,true)
	draw_circle(here,6,Kit.WARNING)
	_text(ctrl.points_reply if ctrl.points_reply else _guide(s),45,689,18,GOLD,true,650)
	_button(Rect2(717,663,151,40),"J   行车单",KEY_J)
	_button(Rect2(884,663,151,40),"Q   前方扳岔",KEY_Q)
	_button(Rect2(1050,663,185,40),"Tab   返回驾驶",KEY_TAB,true)


func _orders(s) -> void:
	Kit.beam(self,Rect2(104,55,1072,610))
	Kit.plate(self,Rect2(127,153,601,401),true)
	Kit.plate(self,Rect2(742,153,410,401),true)
	var route: Dictionary = ctrl.orders.routes[ctrl.route]
	_button(Rect2(132,80,174,48),"1   行车单",KEY_1,ctrl.page_index==0)
	_button(Rect2(315,80,168,48),"2   调度电文",KEY_2,ctrl.page_index==1)
	_text("%s    ·    %s    ·    敌情 %02d" % [route.label,SimulationWorld.DIFFICULTIES[s.difficulty_index].name,s.variant+1],565,106,19,GOLD,true,564,HORIZONTAL_ALIGNMENT_RIGHT)
	if ctrl.page_index==1:
		Kit.plate(self,Rect2(127,153,1025,401),true)
		if ctrl.telegrams.is_empty(): _text("暂无电文",158,208,20,MUTED)
		for j in mini(6,ctrl.telegrams.size()-log_offset):
			var msg:Dictionary=ctrl.telegrams[log_offset+j]
			var y:=193+j*63
			_text(_clock(msg.time),159,y,17,GOLD,true)
			var lines:=Cab._wrap(msg.text,false,16,865)
			for k in mini(2,lines.size()):
				_text(lines[k],240,y+k*21,16,CREAM,false,865)
			draw_line(Vector2(153,y+30),Vector2(1122,y+30),LINE)
		if log_offset>0: _button(Rect2(138,578,165,48),"↑  较新",KEY_UP)
		if log_offset+6<ctrl.telegrams.size(): _button(Rect2(315,578,165,48),"↓  较早",KEY_DOWN)
		_button(Rect2(942,577,205,51),"J    返回驾驶",KEY_J,true)
		return
	_text("交接记录",153,193,20,GOLD,true)
	_text("海闸后两站顺序自定    /    双罐可换序",340,192,15,MUTED,false,363,HORIZONTAL_ALIGNMENT_RIGHT)
	var stops := _stops(s)
	for i in stops.size():
		var item: Array = stops[i]
		var y := 235.0+i*46
		var delivered: bool = s.done(item[0])
		var next: bool = not delivered and (s.approach==item[0] or (s.approach=="F" and s.next_oil()==item[0]))
		var tint := GREEN if delivered else (GOLD if next else MUTED)
		draw_line(Vector2(153,y-26),Vector2(704,y-26),Color("#30414a"))
		Kit.lamp(self,Vector2(164,y-4),6,tint,next or delivered)
		_text(item[1],187,y+2,17,tint,true)
		_text(item[2],334,y+2,16,CREAM)
		_text(["按 E","R 倒接","低于 50"][0 if i<4 else (1 if i<6 else 2)] if not delivered else "",491,y+2,15,MUTED)
		_text("已办" if delivered else ("前往" if next else "待办"),647,y+2,16,tint,true)
	var ticket: Dictionary = s.dispatch.get("contract",Orders.preview(ctrl.route))
	var status: String = "旧车次" if ticket.get("legacy",false) else {"open":"可选","done":"已完成","missed":"已错过"}.get(ticket.state,"可选")
	var stage_label: String = s.contract_stage_label()
	var heading: String = String(ticket.get("name",""))+"    /    "+status
	if stage_label != "":
		heading = String(ticket.get("name",""))+"    /    "+stage_label
	_text(heading,766,191,Cab._fit_px(heading,true,368,20,15),GOLD,true,368)
	var detail: String = String(ticket.get("goal","")) if ticket.state=="open" else String(ticket.get("reply",""))
	if ctrl.route==1 and ticket.state=="open" and not stage_label.is_empty():
		detail = "Z 前以 20 km/h 以内慢行 3 秒，停车不计时" if int(s.dispatch.get("contract_mem",{}).get("stage",0))==1 else "到 K 站按 W 鸣笛，或慢行 3 秒"
	if ctrl.route==0 and ticket.state=="missed" and not ticket.get("legacy",false):
		detail = "已过港外拦截区，虎岭补击不计入本单。"
	_text(detail,766,221,Cab._fit_px(detail,true,368,15,12),CREAM,true,368)
	var support_line: String = s.contract_support_text()
	if support_line == "":
		support_line = ("未领取    " if ticket.state=="missed" else "支援    ")+String(ticket.get("reward",""))
	var support_tone: Color = MUTED if ticket.state=="missed" or support_line.begins_with("已消耗") else GREEN
	_text(support_line,766,248,Cab._fit_px(support_line,true,365,16,13),support_tone,true,365)
	var live: Dictionary = Ticket.current(s)
	if live.is_empty():
		_text(s.red_status(),766,284,16,CREAM,true,356)
	else:
		_text(live.detail,766,284,16,CREAM,true,202)
		draw_rect(Rect2(975,273,147,8),LINE)
		draw_rect(Rect2(975,273,147*live.fraction,8),GOLD)
	_text("手瞄命中 %d    ·    重点拦截 %d    ·    击落 %d" % [s.dispatch.get("manual_hits",0),s.dispatch.get("intercepts",0),s.combat_stats.air_kills],766,311,16,MUTED,true)
	draw_line(Vector2(766,329),Vector2(1127,329),LINE)
	_text("隐蔽补给线     %d / 11" % s.collected_bonuses.size(),767,359,19,GOLD,true)
	for i in 11:
		var key := "%02d" % (i+1)
		var found: bool = s.dispatch.seen.has(s.depots[key].edge)
		var taken: bool = s.collected_bonuses.has(key)
		var col := GREEN if taken else (GOLD if found else LINE)
		_text(key,768+i*33,391,15,col,true)
		draw_rect(Rect2(768+i*33,399,22,3),col)
	Kit.lamp(self,Vector2(772,433),5,GOLD,true)
	_text("已发现",785,439,15,CREAM)
	Kit.lamp(self,Vector2(875,433),5,GREEN,true)
	_text("已领料",888,439,15,CREAM)
	var ninth:bool=s.shunting_nine() or (s.dispatch.seen.has(Orders.QING_NINE) and not s.collected_bonuses.has("09"))
	_text("09    过岔 Q 选道停车    R 倒入    G 牵出" if ninth else "Q 选支线    R 退出    清岔后 G",766,480,16,MUTED)
	_text("军需补贴  $%d     ·     抢修支出  $%d" % [s.combat_stats.account.supplies,s.combat_stats.account.repairs],766,502,14,GREEN,true,365)
	var shield_line: String = s.flat_shield_text()
	var shield_tone: Color = GREEN if s.flat_shield_level() > 0 and s.player.has_car_instance("flat37") else MUTED
	_text(shield_line,766,522,14,shield_tone,true,365)
	if s.dispatch.has("north_reserve"):
		_text("三峰储备   ·   能源降至 55% 时补给 20%" if s.dispatch.north_reserve else "三峰储备   ·   已补给 20%",766,541,13,MUTED,true,365)
	_text(_guide(s),139,609,18,CREAM,true,586)
	_button(Rect2(748,577,181,51),"Tab  调度图",KEY_TAB)
	_button(Rect2(942,577,205,51),"J    返回驾驶",KEY_J,true)


func _checkpoint(s) -> String:
	if s.checkpoints.is_empty(): return "尚无检查点"
	var snap: Dictionary = s.checkpoints.back()
	var name: String = "战地抢修" if snap.tag=="field_repair" else snap.tag
	var stop: String = snap.combat_stats.dispatch.get("last_service","")
	if snap.tag=="交接完成" and stop in ["B","C","D","E"]:
		return JOB[stop].get_slice(" · ",0)+"交接    "+_clock(snap.sim_time)
	var stops := {"m_pax":"渔浦","m_flat":"三号门吊","m_wash":"洗车所","m_guard":"清泉站","m_21":"龙浦库","m_24":"龙浦库"}
	if snap.tag=="交接完成":
		var completed := {}
		for m in snap.manifest_state:
			if m.done: completed[m.id] = true
		var order := ["m_pax","m_flat","m_wash","m_guard"] if snap.combat_stats.dispatch.route in [2,3] else ["m_pax","m_wash","m_flat","m_guard"]
		for id in order:
			if completed.has(id): name = stops[id]+"交接"
		if completed.has("m_flat") and completed.has("m_wash") and not completed.has("m_guard"):
			var car: Dictionary = snap.player.cars[0]
			name = "三号门吊交接" if car.get("edge_id","") in ["j-C","C-N"] else "洗车所交接"
	return name+"    "+_clock(snap.sim_time)


func _receipt_body(s,won:bool,paused:bool,score:Dictionary,end:Dictionary,ticket:Dictionary) -> void:
	var page:int=ctrl.page_index
	for i in 4:
		_button(Rect2(201+222*i,271,211,40),str(i+1)+"   "+["概览","行车记录","战斗收支","线路解锁"][i],KEY_1+i,i==page)
	if page==0 and won:
		for j in 3:
			var on:bool=[true,score.contract,score.escort][j]
			var x:=205+173*j
			Kit.plate(self,Rect2(x,332,159,68),true)
			Kit.lamp(self,Vector2(x+24,366),8,GOLD if on else MUTED,on)
			_text(["签收","委托","护送"][j]+("  +1" if on else "  —"),x+43,373,20,GOLD if on else MUTED,true)
		_text("用时 "+_clock(s.sim_time)+"      "+("试用车次" if ctrl.trial else "乘务经验 +%d" % ctrl.earned_xp),210,441,18,CREAM,true)
		var balance := int(end.get("balance",0))
		var msg := "试用不计入继承资金" if ctrl.trial else ("可继承 $%d"%balance if balance>0 else "本次未新增资金")
		_text("本趟余款  $%d    ·    %s" % [s.cash,msg],210,478,16,MUTED,false,490)
	if page==0 and not won:
		var task:String = _guide(s) if paused else ("退回最近检查点，重选进路或回库改车。")
		_text("当前车况",208,357,20,GOLD,true)
		_text("能源 %d%%     ·     本趟余款 $%d     ·     运行 %s" % [s.fuel_pct,s.cash,_clock(s.sim_time)],208,395,19,CREAM,true)
		var repair := "全列抢修"
		if s.combat_stats.has("mu_power"): repair="%s 组抢修"%"ABCD"[s.mu_repair_group()]
		_text("%s   $%d     ·     %s" % [repair,s.field_repair_cost(),"试用不存档" if ctrl.trial else "抢修后自动保存"],208,437,17,MUTED)
		_text("恢复行车后可用     H 抢修     J 行车单     Tab 调度图" if paused else task,208,473,17,MUTED)
	if page==1:
		var list:=_stops(s)
		draw_line(Vector2(250,378),Vector2(1012,378),LINE,3)
		for j in 7:
			var x:=249+j*126
			var item:Array=list[j]
			var ok:bool=s.done(item[0])
			draw_circle(Vector2(x,378),22,GREEN if ok else LINE,true,-1,true)
			_text(str(item[0]),x-24,385,18,INK if ok else CREAM,true,48,HORIZONTAL_ALIGNMENT_CENTER)
			_text(item[2],x-56,433,17,GREEN if ok else MUTED,true,112,HORIZONTAL_ALIGNMENT_CENTER)
			_text("已办" if ok else "待办",x-56,461,15,MUTED,false,112,HORIZONTAL_ALIGNMENT_CENTER)
		_text("最近检查点    "+_checkpoint(s),206,497,16,GOLD,true)
	if page==2:
		var info:=["手瞄命中","拦截","抢修支出"]
		var amounts:=[score.hits,score.cuts,score.repairs]
		var limits:=[18,2,score.limit]
		for i in 3:
			var y:=354+39*i
			_text(info[i],204,y,16,CREAM,true)
			draw_rect(Rect2(305,y-13,229,11),LINE)
			var col:=GREEN if i<2 else (Kit.WARNING if amounts[i]>limits[i] else GOLD)
			draw_rect(Rect2(305,y-13,229*clampf(float(amounts[i])/limits[i],0,1),11),col)
			_text(("$%d / $%d" if i==2 else "%d / %d") % [amounts[i],limits[i]],551,y,16,col,true)
		_text("击毁  %d     ·     补给  %d / 11" % [s.combat_stats.kills,s.collected_bonuses.size()],735,354,17,CREAM,true)
		_text("战果  +$%d     补给  +$%d" % [s.combat_stats.account.combat,s.combat_stats.account.supplies],735,395,17,GREEN,true)
		_text("抢修  −$%d     余款  $%d" % [score.repairs,s.cash],735,434,17,CREAM,true)
		_text("护送星    手瞄 18 次、拦截 2 组，或全列耐久均达 65%% 且抢修不超 $%d" % score.limit,204,481,17,MUTED)
	if (page==0 and won) or page==3:
		var signed_lines:Dictionary=ctrl.history.duplicate()
		if end.get("ok",false): signed_lines[str(ctrl.route)]=end.best
		var x:=764 if page==0 else 207
		var dx:=77 if page==0 else 216
		var total:=0
		for j in 4:
			var stars:=int(signed_lines.get(str(j),{}).get("stars",0))
			total+=stars
			var sx:=x+j*dx
			var tag:String=ctrl.orders.routes[j].label
			Kit.plate(self,Rect2(sx,366,dx-9,63),true)
			draw_rect(Rect2(sx,425,dx-9,4),GREEN if stars>0 else LINE)
			_text(tag.left(2) if page==0 else tag,sx,390,16,CREAM if stars else MUTED,true,dx-9,HORIZONTAL_ALIGNMENT_CENTER)
			for k in 3:
				var center:=Vector2(sx+(dx-9)*0.5+(k-1)*(16 if page==0 else 25),408)
				var r:=5.5 if page==0 else 7.0
				var shape:=PackedVector2Array([center+Vector2(0,-r),center+Vector2(r,0),center+Vector2(0,r),center+Vector2(-r,0),center+Vector2(0,-r)])
				if k<stars: draw_colored_polygon(shape,GOLD)
				else: draw_polyline(shape,MUTED,1.25,true)
		_text("签收  %d / 4     ·     最佳  %d / 12" % [signed_lines.size(),total],x,349,18,CREAM,true)
		var hint:="委托与护送须同趟完成"
		if total==12: hint="四线全部三星"
		elif page==3:
			if not signed_lines.has(str(ctrl.route)) or not signed_lines[str(ctrl.route)].get("contract",false):
				hint=HOW[ctrl.route]
			elif not signed_lines[str(ctrl.route)].get("escort",false): hint="护送条件见「3  战斗收支」"
			elif int(signed_lines[str(ctrl.route)].stars)==3: hint="本线已获三星，返回车库选线"
		elif ctrl.settlement.get("first",false): hint="自由选关、全装备与资金继承已开放"
		elif signed_lines.size()<2: hint="同线重跑只更新最佳"
		_text(hint,x,470,16,GOLD if total==12 else GREEN,true,320 if page==0 else 855)
	if page==0 and not ctrl.slots.warning.is_empty(): _text(ctrl.slots.warning,203,511,15,Kit.WARNING,true,873)


func _result(s) -> void:
	var paused: bool = ctrl.mode=="pause"
	var won: bool = s.phase=="won"
	var route: Dictionary = ctrl.orders.routes[ctrl.route]
	var score := Record.rating(s)
	var ticket: Dictionary = s.dispatch.get("contract",{})
	var end: Dictionary = ctrl.settlement
	var r := Rect2(158,61,964,598)
	Kit.beam(self,r)
	draw_rect(r,GOLD if won else LINE,false,2)
	_text("02   海津军港     /     "+route.label,203,111,19,GOLD,true)
	_text("%s    ·    敌情 %02d" % [SimulationWorld.DIFFICULTIES[s.difficulty_index].name,s.variant+1],721,111,18,MUTED,true,355,HORIZONTAL_ALIGNMENT_RIGHT)
	_text("调度暂停" if paused else ("虎岭签收" if won else "运输中断"),201,169,39,CREAM,true)
	var reason: String = _guide(s) if paused else s.failure_reason
	if won:
		var letters: Dictionary = ctrl.dispatch_text.routes[ctrl.route]
		reason = ctrl.radio.win if ticket.get("legacy",false) else (letters.win if score.contract else letters.miss)
		if ctrl.route==0 and not score.contract and not ticket.get("legacy",false):
			var red: Dictionary = s.combat_stats.salt.battle.red
			if red.get("destroyed",false): reason = "港外没能截住红布车，虎岭已补上这一炮。双罐核销，放行！"
			elif not red.get("spawned",false): reason = ctrl.radio.win
			else: reason = s.contract_result_reason(reason)
		elif not score.contract:
			reason = s.contract_result_reason(reason)
		_text("本趟  %d 星" % score.stars,823,164,24,GOLD,true,250,HORIZONTAL_ALIGNMENT_RIGHT)
	else:
		_text("当前区段    "+JOB.get(s.approach,"沿线调车"),515,162,18,GOLD,true,560,HORIZONTAL_ALIGNMENT_RIGHT)
	_text(reason,203,211,Cab._fit_px(reason,true,862,19,15),GREEN if won or paused else Kit.WARNING,true,865)
	var action := "最近检查点    "+_checkpoint(s)+"    ·    T 重试会恢复当时的车况和余额。"
	if won:
		if ctrl.trial:
			action = "试用车次   ·   本趟不计经验与签收，原编组及续行档已保留。"
		elif end.get("ok",false):
			action = _stock_text(end.count)
		else:
			action = "线路记录未能保存。原件仍在，未发放新解锁。"
	elif not paused:
		action = "最近检查点    "+_checkpoint(s)+"    ·    "+("倒车合钩，清岔后再换向。" if s.approach=="F" and s.distance<1400 else "优先拦截标记目标，留意受损车号和 H 抢修。")
	_text(action,203,247,17,GOLD if won else CREAM,true,865)
	_receipt_body(s,won,paused,score,end,ticket)
	if paused: _button(Rect2(203,531,221,57),"P   继续行车",KEY_P,true)
	if not won: _button(Rect2(443,531,265,57),"T   重试检查点",KEY_T,not paused)
	_button(Rect2(729,531,346,57),"回库整备     Enter   ›" if won else "B   回库改车",KEY_B,won)
	var stock: Dictionary = s.bundle
	var gun_names: Array = []
	for id in ctrl.guns:
		if stock.turrets.has(id): gun_names.append(stock.turrets[id].name)
	var fleet: Dictionary = s.dispatch.get("fleet",{})
	if fleet.has("mu"):
		var names := PackedStringArray()
		for group in fleet.mu:
			names.append(group.train if fleet.mu.size()>2 else preload("res://sim/train/mu.gd").unit(group.train).name)
		var manifest := preload("res://sim/train/mu.gd").quote(fleet.mu,9)
		_text(" + ".join(names)+"   /   %d 节动车  ·  %d 座炮  ·  %d / %d 格"%[6*fleet.mu.size(),manifest.guns,manifest.used,manifest.slots],203,626,15,MUTED,false,860)
	else:
		_text(stock.locos[ctrl.starter_loco].name+"   /   "+" + ".join(gun_names),203,626,15,MUTED,false,860)
