extends RefCounted

# 盐滩驾驶的外围界面：顶栏、优先提示、可收放 82px 小图带。
# 底 104px 由 salt_console.gd 装配首关 _CockpitConsoleFace；本文件不再仿制表盘/急停/档位/车组。
const Kit := preload("res://view/battle/field_kit.gd")
const Ticket := preload("res://view/battle/salt_ticket.gd")
const Orders := preload("res://sim/mission/salt_contracts.gd")
const CREAM := Kit.PAPER
const GOLD := Kit.GOLD
const GREEN := Kit.LIME
const MUTED := Kit.MUTED
const INK := Kit.INK
const LINE_TINT := Color("#627c89")

const YARD_RECT := Rect2(14,65,316,130)
const JOB := {"B":"渔浦 · 交客 12", "C":"三号门吊 · 交平 37", "D":"洗车所 · 交工 03",
	"E":"清泉站 · 接护 06", "F":"龙浦库 · 分接双罐", "H":"下一站 · 虎岭"}
const NEXT_TITLE := {"B":"渔浦 · 交客 12", "C":"三号门吊 · 交平 37", "D":"洗车所 · 交工 03",
	"E":"清泉站 · 接护 06", "F":"龙浦库 · 分接双罐", "H":"虎岭 · 签收"}
const MAP_STATION := {"B":"渔浦", "C":"三号门吊", "D":"洗车所", "E":"清泉站", "F":"龙浦库", "H":"虎岭"}
const MAP_NODES := ["A", "B", "W", "D", "C", "M", "E", "Y", "X", "F", "H", "K", "J", "o", "f", "Q", "g", "B2", "z"]
const PROGRESS_IDS := ["m_pax", "m_flat", "m_wash", "m_guard", "m_21", "m_24", "m_finish"]
const CONSOLE_HEIGHT := 104.0
const MINI_HEIGHT := 82.0
const MINI_LEFT_WIDTH := 264.0
const MINI_RIGHT_WIDTH := 240.0

# 进站进度只记住本局从目标出现起的最大剩余里程：换目标、换模拟实例就重计。
static var _trip_owner_id := 0
static var _trip_target := ""
static var _trip_max_distance := 0.0
# 线路外包框缓存；实际坐标仍逐帧取列车当前位置。
static var _bounds_owner_id := 0
static var _bounds_lo := Vector2.ZERO
static var _bounds_hi := Vector2.ZERO


static func draw(host) -> void:
	var ctrl = host.ctrl
	var s = ctrl.run
	var w: float = host.size.x
	var h: float = host.size.y
	var mouse: Vector2 = host.get_local_mouse_position() - host.origin
	_top(host, ctrl, s, w, mouse)
	_notices(host, ctrl, s, w)
	_mini(host, ctrl, s, w, h)


static func _mini_open(ctrl) -> bool:
	var value = ctrl.get("mini_open")
	return true if value == null else bool(value)


static func _guide_text(host, s) -> String:
	if host != null and host.has_method("_guide"):
		return String(host._guide(s))
	return ""


# 车站代号用圆牌，按键用方框。常驻指令不参与电文的优先级竞争。
static func _top(host, ctrl, s, w: float, mouse: Vector2) -> void:
	var c: CanvasItem = host
	Kit.beam(c,Rect2(0,0,w,54))
	c.draw_line(Vector2(0,53),Vector2(w,53),Color("#b89960"),1.4)
	var station := String(s.approach)
	var label: String = MAP_STATION.get(station,"沿线行车")
	if s.shunting_nine(): station="09"; label="反向补给"
	elif not s.dispatch.spur.is_empty() or station.ends_with("!"):
		station = s.dispatch.spur if not s.dispatch.spur.is_empty() else station.left(2)
		label = "补给支线"
	var circle := Vector2(32,26)
	c.draw_circle(circle,17,Kit.AMBER,true,-1,true)
	_text(c,station if station else "—",12,33,18,INK,true,40,HORIZONTAL_ALIGNMENT_CENTER)
	_text(c,label,58,33,19,CREAM,true,99)
	var done := _mission_progress(s).x
	c.draw_line(Vector2(169,26),Vector2(295,26),LINE_TINT,2)
	for j in 7:
		var p := Vector2(169+j*21,26)
		c.draw_circle(p,6.5 if j==done else 5,GREEN if j<done else (GOLD if j==done else LINE_TINT),true,-1,true)
		if j<done: c.draw_line(p-Vector2(2,0),p+Vector2(2,0),INK,2)
	var specs := [
		[-KEY_TAB if _mini_open(ctrl) else KEY_TAB,"Tab 全图",88],
		[KEY_G,"G 向前",70],[KEY_J,"J 单据",70],[KEY_F,"F ×%d" % ctrl.fast,61],[KEY_P,"P 暂停",68]]
	var bx := w-385.0
	for item in specs:
		_hit_button(host,c,Rect2(bx,9,item[2],35),item[0],item[1],mouse,item[0]==KEY_F and ctrl.fast>1)
		bx+=item[2]+4
	var right := w-396.0
	var clock := "%02d:%02d" % [int(s.sim_time)/60,int(s.sim_time)%60]
	_text(c,clock,right-58,32,16,MUTED,true,58,HORIZONTAL_ALIGNMENT_RIGHT)
	var gx := 324.0
	var label_action := _guide_text(host,s)
	var cmd := label_action.left(1)
	if label_action.length()>1 and label_action[1]==" " and cmd in ["E","Q","R","G","W","C","K","D"]:
		Kit.plate(c,Rect2(gx-2,9,39,34),true)
		c.draw_rect(Rect2(gx-1,10,37,32),GOLD)
		_text(c,cmd,gx,33,19,INK,true,34,HORIZONTAL_ALIGNMENT_CENTER)
		label_action = label_action.substr(2)
		gx+=49
	var gap := ""
	if not s.board.is_empty(): gap = s.board + " km/h"
	elif s.distance<INF and s.distance>500.0 and not s.dispatch.backing and not label_action.contains(" u") and not (s.approach in ["B","C","D","E"] and s.distance<=1800 and s.dispatch.get("operations",false)):
		gap = "距站 %d u" % roundi(s.distance)
	if gap!="":
		var sw := _font_w(gap,true,16)+18
		_text(c,gap,right-67-sw,32,16,GOLD if s.board!="" else MUTED,true,sw,HORIZONTAL_ALIGNMENT_CENTER)
		right -= sw
	var gw := right-69-gx
	_text(c,label_action,gx,33,_fit_px(label_action,true,gw,19,14),GREEN,true,gw)


static func _badge(c:CanvasItem,p:Vector2,msg:String,tint:Color,right:=false) -> void:
	var width := _font_w(msg,true,16)+23
	var rect := Rect2(p.x-(width if right else 0.0),p.y,width,32)
	c.draw_rect(rect,Color("#0c1822ed"))
	c.draw_rect(Rect2(rect.position,Vector2(3,rect.size.y)),tint)
	_text(c,msg,rect.position.x+12,rect.position.y+22,16,tint,true)


static func _ticket(host,ctrl,s,w:float) -> bool:
	var row:Dictionary=Ticket.current(s)
	var ticket:Dictionary=s.dispatch.get("contract",{})
	if row.is_empty() and ctrl.ticket_flash_end>s.sim_time and ticket.get("state") in ["done","missed"]:
		var flash:Dictionary=s.contract_flash()
		if not flash.is_empty():
			row=flash
		else:
			var done:bool=ticket.state=="done"
			var msg:String=["已截获，虎岭不再回援","道班应答，检修完毕","侦察完成，已获补给","虎岭保留一次抢修"][ctrl.route] if done else ["已脱逃，留意虎岭","越站未应答","驶离侦察区","未接上检修班"][ctrl.route]
			if ctrl.route==2 and s.dispatch.get("contract_mem",{}).get("outcome")=="clear": msg="守队已清，缴获补给"
			var resume:bool=ctrl.route in [1,2] and s.player.target_speed_kmh<=25 and s.player.target_speed_kmh>=0
			row={"name":"委托完成" if done else "委托错过","detail":msg,"fraction":1.0 if done else 0.0,"good":done,"key":KEY_G if resume else 0,"action":"G  向前"}
	if row.is_empty(): return false
	var c:CanvasItem=host
	var action:bool=row.key!=0
	var width:=294 if action else 217
	var box:=Rect2(w-width-12,65,width,71)
	var p:=box.position
	var tint:Color=GREEN if row.good else GOLD
	c.draw_rect(box,Color("#0c1822ee"))
	c.draw_rect(Rect2(p,Vector2(3,71)),tint)
	var title:String=row.name
	_text(c,title,p.x+15,p.y+24,17,tint,true)
	_text(c,("%d/2" % (1+int(s.dispatch.get("contract_mem",{}).get("stage",0))) if s.dispatch.get("operations",false) else "可选") if ticket.get("state")=="open" else "★" if row.good else "—",p.x+152,p.y+23,14,MUTED,true,41,HORIZONTAL_ALIGNMENT_RIGHT)
	_text(c,row.detail,p.x+15,p.y+47,_fit_px(row.detail,true,184,15,13),CREAM,true,184)
	c.draw_rect(Rect2(p+Vector2(15,56),Vector2(180,5)),LINE_TINT)
	c.draw_rect(Rect2(p+Vector2(15,56),Vector2(180.0*row.fraction,5)),tint)
	if action:
		var keybox:=Rect2(p+Vector2(205,12),Vector2(78,46))
		var hot:=keybox.has_point(c.get_local_mouse_position())
		Kit.button(c,keybox,true,hot,false)
		_text(c,row.action,keybox.position.x,p.y+41,16,INK,true,78,HORIZONTAL_ALIGNMENT_CENTER)
		host.ticket_key=row.key
		host.ticket_button=keybox
	host.ticket_box=box
	return true


static func _notices(host, ctrl, s, w: float) -> void:
	var c: CanvasItem = host
	var lower:float = host.size.y-CONSOLE_HEIGHT-(MINI_HEIGHT if _mini_open(ctrl) else 0.0)-39
	if ctrl.armed_repair():
		var group := " %s 组" % "ABCD"[s.mu_repair_group()] if s.combat_stats.has("mu_power") else ""
		_badge(c,Vector2(11,lower),"再按 H 抢修%s  $%d  ·  %s" % [group,ctrl.repair_price,"试用不存档" if ctrl.trial else "自动保存"],GOLD)
	elif s.fuel_pct<15:
		_badge(c,Vector2(11,lower),"能源 %d%%  ·  查看 H 抢修" % ceili(s.fuel_pct),Kit.WARNING)
	if ctrl.alarm_end>s.sim_time:
		_badge(c,Vector2(w-12,lower),ctrl.alarm,Kit.WARNING,true)
	if ctrl.yard_active():
		_yard(c,ctrl,s,YARD_RECT.position)
	var has_ticket:bool=_ticket(host,ctrl,s,w)
	var alert:=""
	var ticket:Dictionary = s.dispatch.get("contract",{})
	if Time.get_ticks_msec()<ctrl.hint_until and s.sim_time<ctrl.banner_end+1.5:
		var msg:String = ctrl.dispatch_hint
		if msg.begins_with("【订单完成") or msg.begins_with("【订单错过"): pass
		elif msg.contains("已入区") or msg.contains("已越站") or msg.contains("入区（"): pass # Live guide follows the position, unlike a timed banner.
		elif msg.contains("可选订单"): alert="可选   "+str(ticket.get("name",""))+"   ·   J 查看"
		elif msg.contains("预警") or msg.contains("空袭") or msg.contains("伏击"):
			alert=msg.replace("预警·","警报  ").get_slice("；",0).get_slice("。",0)
		elif msg.contains("支线") or msg.contains("号补给线"):
			if not ctrl.yard_active() and not s.shunting_nine(): alert=msg.get_slice("。",0)
		elif msg.contains("红布车") and msg.contains("击毁"):
			if ticket.get("state")=="open": alert="可选   拦截红布车"
		elif msg.contains("接妥") or msg.contains("拦截领队") or msg.contains("清岔后再按 R"): pass
		elif msg.length()<=24 or ctrl.banner_priority>=4: alert=msg
		else: alert=msg.get_slice("，",0).get_slice("。",0)
	if alert.length()>24: alert=alert.left(21)+"… J"
	if has_ticket and ctrl.banner_priority<4 and not (alert.contains("警报") or alert.contains("空袭") or alert.contains("伏击")): return
	if alert!="": _badge(c,Vector2(w-12,143 if has_ticket else 65),alert,GOLD,true)


# 调车窗是拓扑示意。纵向岔线不按世界比例绘制，列尾是否越线直接取物理车钩。
static func _yard(c:CanvasItem,ctrl,s,origin:Vector2) -> void:
	var r:=YARD_RECT
	_well(c,r)
	var rear:Dictionary=s.player.get_rear_bumper_loc(s.graph)
	var cleared:bool=rear.edge_id=="F-p" and rear.raw_s>s.YARD_CLEAR
	var backing:bool=s.dispatch.backing and s.player.target_speed_kmh<0
	var ready:bool=ctrl.ready_to_reverse()
	var yard_to:String=s.next_oil()
	var threshold:=origin+Vector2(191,34)
	c.draw_dashed_line(threshold-Vector2(0,15),threshold+Vector2(0,47),GOLD,1.5,4)
	_text(c,"清岔",origin.x+170,origin.y+17,13,GOLD,true)
	c.draw_line(origin+Vector2(12,34),origin+Vector2(300,34),LINE_TINT,4,true)
	for i in 2:
		var id:String=["21","24"][i]
		var active:bool=id==yard_to and s.dispatch.backing
		var tint:=GREEN if s.done(id) else (GOLD if active else MUTED)
		var y:=70+34*i
		var path:=PackedVector2Array([origin+Vector2(267,34),origin+Vector2(157,34),origin+Vector2(120,70),origin+Vector2(120-i*36,y),origin+Vector2(45,y)])
		if i==1 and not active:
			path=path.slice(2)
		c.draw_polyline(path,tint if active else LINE_TINT,3,true)
		_text(c,id,origin.x+12,origin.y+y+6,16,tint,true)
		c.draw_rect(Rect2(origin+Vector2(41,y-10),Vector2(39,20)),INK)
		if s.done(id): _text(c,"已接",origin.x+43,origin.y+y+5,14,GREEN,true)
		else:
			c.draw_rect(Rect2(origin+Vector2(42,y-6),Vector2(36,12)),tint)
			for cap in i+1: c.draw_rect(Rect2(origin+Vector2(51+12*cap,y-10),Vector2(6,4)),tint)
	if not backing:
		var x:=202.0 if cleared else clampf(157+(float(rear.raw_s) if rear.edge_id=="F-p" else -100)*0.25,92,187)
		for j in 3:
			c.draw_rect(Rect2(origin+Vector2(x+31*j,26),Vector2(28,16)),CREAM if j==2 else (GREEN if cleared else GOLD))
		_text(c,"尾",origin.x+x+4,origin.y+59,13,CREAM,true)
	_text(c,"倒接中" if backing else ("已清岔" if ready else ("制动中" if cleared else "待清岔")),origin.x+207,origin.y+84,17,GREEN if ready else GOLD,true)
	var alt:bool=ready and not s.done("21") and not s.done("24")
	_text(c,"Q 可换道" if alt else ("自动对道" if s.done("21") or s.done("24") else "向前牵出" if not backing else "等待合钩"),origin.x+205,origin.y+111,15,MUTED,true)


static func _mini(host, ctrl, s, w: float, h: float) -> void:
	if not _mini_open(ctrl):
		return
	var y := h - CONSOLE_HEIGHT - MINI_HEIGHT
	if y < 100.0:
		return
	var band := Rect2(8.0, y, w - 16.0, MINI_HEIGHT)
	var left := Rect2(band.position, Vector2(MINI_LEFT_WIDTH, MINI_HEIGHT))
	var right := Rect2(band.end.x - MINI_RIGHT_WIDTH, band.position.y, MINI_RIGHT_WIDTH, MINI_HEIGHT)
	var map_rect := Rect2(left.end.x + 4.0, band.position.y, maxf(160.0, right.position.x - left.end.x - 8.0), MINI_HEIGHT)
	host.buttons[KEY_TAB] = map_rect
	var c: CanvasItem = host
	Kit.plate(c, band, true)
	_mini_left(c, ctrl, s, left)
	_mini_map(c, s, map_rect)
	_mini_right(c, ctrl, s, right)


static func _mini_left(c: CanvasItem, ctrl, s, rect: Rect2) -> void:
	var x := rect.position.x
	var y := rect.position.y
	var inner := rect.size.x - 28.0
	Kit.plate(c, rect, true)
	c.draw_rect(Rect2(x + 1.0, y + 8.0, 3.0, rect.size.y - 16.0), GOLD)
	_text(c, "下一站", x + 14.0, y + 16.0, 12, GOLD, true)
	var route_text := "02  " + String(ctrl.orders.routes[int(ctrl.route)].label)
	_text(c, route_text, x + 88.0, y + 16.0, 12, MUTED, false, rect.size.x - 102.0, HORIZONTAL_ALIGNMENT_RIGHT)
	var info := _next_info(s)
	var title := String(info.title)
	_text(c, title, x + 14.0, y + 41.0, _fit_px(title, true, inner, 20, 14), CREAM, true, inner)
	var frac := 0.0
	var tracked: bool = bool(info.tracked)
	var distance := float(s.distance)
	if tracked and is_finite(distance):
		frac = _trip_fraction(s, String(info.key), distance)
	var bar := Rect2(x + 14.0, y + 51.0, inner, 7.0)
	c.draw_rect(bar.grow(1.0), Kit.INK)
	c.draw_rect(bar, Color("#22343e"))
	var spotting: bool = s.approach in ["B","C","D","E"] and s.dispatch.get("operations",false)
	var in_range: bool = s.station_ready() if spotting else is_finite(distance) and distance <= 500.0
	var tone: Color = GREEN if tracked and in_range else GOLD
	if frac > 0.0:
		c.draw_rect(Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), tone)
		c.draw_rect(Rect2(bar.position, Vector2(bar.size.x * frac, 2.0)), Color("#ffffff3d"))
	for mark in [0.25, 0.50, 0.75]:
		c.draw_rect(Rect2(bar.position.x + roundf(bar.size.x * mark), bar.position.y - 1.0, 1.0, bar.size.y + 2.0), Color("#0a141bc0"))
	c.draw_rect(bar, Color("#91a6ae4d"), false, 1.0)
	var foot_left := ""
	var foot_right := ""
	if tracked and is_finite(distance):
		foot_left = "已对位" if spotting and in_range else ("正在对位" if spotting else "已到站区") if distance <= 500.0 else "距站 %d u" % roundi(distance)
		foot_right = "进站 %d%%" % roundi(frac * 100.0)
	else:
		foot_left = "按行车引导作业"
		foot_right = ""
	_text(c, foot_left, x + 14.0, y + 73.0, 13, MUTED)
	_text(c, foot_right, x + 14.0, y + 73.0, 13, tone, true, inner, HORIZONTAL_ALIGNMENT_RIGHT)


static func _next_info(s) -> Dictionary:
	var approach := String(s.approach)
	var spur := String(s.dispatch.get("spur", ""))
	if s.shunting_nine():
		return {"key":"nine", "title":"09 反线 · 领料", "tracked":false}
	if not spur.is_empty():
		return {"key":"spur:" + spur, "title":"%s 号支线 · 探查" % spur, "tracked":false}
	if bool(s.dispatch.get("backing", false)):
		return {"key":"yard:" + str(s.next_oil()), "title":"龙浦库 · 倒接油%s" % str(s.next_oil()), "tracked":false}
	if NEXT_TITLE.has(approach):
		return {"key":"job:" + approach, "title":NEXT_TITLE[approach], "tracked":true}
	if approach.ends_with("!"):
		return {"key":"spur:" + approach.left(2), "title":"%s 号支线 · 探查" % approach.left(2), "tracked":true}
	return {"key":"road", "title":"沿线行车", "tracked":false}


static func _trip_fraction(s, key: String, distance: float) -> float:
	var owner_id := int(s.get_instance_id())
	if owner_id != _trip_owner_id or key != _trip_target:
		_trip_owner_id = owner_id
		_trip_target = key
		_trip_max_distance = distance
	elif distance > _trip_max_distance:
		_trip_max_distance = distance
	if _trip_max_distance <= 1.0:
		return 0.0
	return clampf(1.0 - distance / _trip_max_distance, 0.0, 1.0)


static func _mini_right(c: CanvasItem, ctrl, s, rect: Rect2) -> void:
	var x := rect.position.x
	var y := rect.position.y
	var inner := rect.size.x - 24.0
	Kit.plate(c, rect, true)
	var loco: Dictionary = s.player.find_loco()
	var max_w := maxf(1.0, float(loco.get("max_traction_weight", 1.0)))
	var ratio := float(s.player.total_weight()) / max_w
	var pct := roundi(ratio * 100.0)
	var tone: Color = GREEN
	var caption := "载重  %d%%" % pct
	if ratio > 1.0:
		tone = Kit.WARNING
		caption = "超载 %d%% · 限速 15" % ceili(ratio*100.0)
	elif ratio > 0.90:
		tone = GOLD
		caption = "满载  100%" if ratio==1.0 else "近满  %d%%" % mini(pct,99)
	elif ratio > 0.75:
		tone = GOLD
		caption = "载重  %d%%" % pct
	var progress := _mission_progress(s)
	_text(c, caption, x + 12.0, y + 17.0, 13, tone, true, inner - 66.0)
	_text(c, "任务 %d/%d" % [int(progress.x), int(progress.y)], x + 12.0, y + 17.0, 13, MUTED, true, inner, HORIZONTAL_ALIGNMENT_RIGHT)
	var bar := Rect2(x + 12.0, y + 23.0, inner, 8.0)
	c.draw_rect(bar.grow(1.0), Kit.INK)
	c.draw_rect(bar, Color("#22343e"))
	var fill := clampf(ratio, 0.0, 1.0)
	c.draw_rect(Rect2(bar.position, Vector2(bar.size.x * fill, bar.size.y)), tone)
	c.draw_rect(Rect2(bar.position, Vector2(bar.size.x * fill, 2.0)), Color("#ffffff42"))
	for mark in [0.75, 0.90]:
		c.draw_rect(Rect2(bar.position.x + roundf(bar.size.x * mark) - 1.0, bar.position.y - 1.0, 2.0, bar.size.y + 2.0), Kit.INK)
	c.draw_rect(bar, Color("#8ea2ab42"), false, 1.0)

	var ticket_value = s.dispatch.get("contract", {})
	var ticket: Dictionary = ticket_value if ticket_value is Dictionary else {}
	if ticket.is_empty():
		ticket = Orders.preview(int(ctrl.route))
	var state := String(ticket.get("state", "open"))
	var state_text: String = "旧车次" if bool(ticket.get("legacy", false)) else String({"open":"可选", "done":"已完成", "missed":"已错过"}.get(state, "可选"))
	var order_tone := GOLD
	if state == "done":
		order_tone = GREEN
	elif state == "missed":
		order_tone = Kit.WARNING
	if bool(ticket.get("legacy", false)):
		order_tone = MUTED
	var order_line := "订单 %s · %s" % [state_text, String(ticket.get("name", "沿线委托"))]
	_text(c, order_line, x + 12.0, y + 52.0, _fit_px(order_line, true, inner, 14, 12), order_tone, true, inner)
	var reward := "奖 " + String(ticket.get("reward", "沿线委托"))
	_text(c, reward, x + 12.0, y + 71.0, _fit_px(reward, false, inner, 12, 11), MUTED, false, inner)


static func _mission_progress(s) -> Vector2i:
	var done := 0
	var total := 0
	for item in s.manifest_state:
		var id := String(item.get("id", ""))
		if not id in PROGRESS_IDS:
			continue
		total += 1
		if bool(item.get("done", false)):
			done += 1
	if total == 0:
		total = PROGRESS_IDS.size()
	return Vector2i(done, total)


static func _graph_bounds(s) -> Rect2:
	var owner_id := int(s.get_instance_id())
	if owner_id == _bounds_owner_id:
		return Rect2(_bounds_lo, _bounds_hi - _bounds_lo)
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for node in s.graph.nodes.values():
		var p: Vector2 = node.get("pos", Vector2.ZERO)
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	if not is_finite(lo.x) or not is_finite(hi.x):
		lo = Vector2.ZERO
		hi = Vector2.ONE
	if hi.x - lo.x < 1.0: hi.x = lo.x + 1.0
	if hi.y - lo.y < 1.0: hi.y = lo.y + 1.0
	_bounds_owner_id = owner_id
	_bounds_lo = lo
	_bounds_hi = hi
	return Rect2(lo, hi - lo)


static func _map_point(p: Vector2, area: Rect2, bounds: Rect2) -> Vector2:
	var rel := (p - bounds.position) / bounds.size
	return area.position + rel * area.size


static func _map_poly(pts, area: Rect2, bounds: Rect2) -> PackedVector2Array:
	var poly := PackedVector2Array()
	if pts.size() < 2:
		return poly
	var stride := maxi(1, int(pts.size() / 40))
	for i in range(0, pts.size(), stride):
		poly.append(_map_point(pts[i], area, bounds))
	if (pts.size() - 1) % stride != 0:
		poly.append(_map_point(pts[pts.size() - 1], area, bounds))
	return poly


# 与 salt_panel._map 同一套“已选行车方向前方的进路”取法；用于小图金色高亮。
static func _route_ahead(s) -> Dictionary:
	var track := {}
	var loco: Dictionary = s.player.find_loco()
	if loco.is_empty():
		return track
	var eid := String(loco.get("edge_id", ""))
	if not s.graph.edges.has(eid):
		return track
	var direction := int(s.get_active_travel_sign())
	if absf(float(s.player.speed_kmh)) < 0.05 and int(s.player.target_speed_kmh) == 0:
		direction = -1 if bool(s.dispatch.get("backing", false)) or not String(s.dispatch.get("spur", "")).is_empty() else 1
		if s.shunting_nine():
			direction = 1 if s.collected_bonuses.has("09") else -1
	var d := int(loco.dir) * direction
	var bridges := int(s.done("C")) + int(s.done("D"))
	for step in 64:
		if track.has(eid):
			break
		track[eid] = true
		var exit_id: String = s.graph.get_exit_node(eid, d)
		var next_step: Dictionary = s.graph.step_across_node(exit_id, eid, false)
		if bool(next_step.get("blocked", false)):
			break
		if exit_id in ["C", "D"] and not s.done(exit_id):
			bridges += 1
			if bridges == 2:
				break
		if exit_id == "F" and not s.both() and direction > 0:
			track["F-p"] = true
			break
		var next_edge := String(next_step.get("edge_id", ""))
		if next_edge.is_empty():
			break
		eid = next_edge
		d = int(next_step.get("dir", d))
	return track


static func _mini_map(c: CanvasItem, s, rect: Rect2) -> void:
	Kit.plate(c, rect, true)
	_text(c, "线路小图 · 实际位置", rect.position.x + 8.0, rect.position.y + 15.0, 11, MUTED, false)
	_text(c, "Tab 全图  ›", rect.position.x + 8.0, rect.position.y + 15.0, 12, GOLD, true, rect.size.x - 16.0, HORIZONTAL_ALIGNMENT_RIGHT)
	var area := Rect2(rect.position.x + 8.0, rect.position.y + 22.0, rect.size.x - 16.0, rect.size.y - 28.0)
	if area.size.x < 4.0 or area.size.y < 4.0 or s.graph.nodes.is_empty():
		return
	var bounds := _graph_bounds(s)
	var route := _route_ahead(s)
	# 两遍画线：先压深色轨枕，再画灰线或金色前方进路；未发现的秘密支线仍隐藏。
	var edges: Array = s.graph.edges.values()
	for edge in edges:
		var eid := String(edge.get("id", ""))
		if eid.ends_with("!") and not s.dispatch.seen.has(eid):
			continue
		var poly := _map_poly(edge.get("pts", []), area, bounds)
		if poly.size() < 2:
			continue
		c.draw_polyline(poly, Color("#071116"), 4.2 if route.has(eid) else 2.4, true)
	for edge in edges:
		var eid := String(edge.get("id", ""))
		if eid.ends_with("!") and not s.dispatch.seen.has(eid):
			continue
		var poly := _map_poly(edge.get("pts", []), area, bounds)
		if poly.size() < 2:
			continue
		var lit := route.has(eid)
		c.draw_polyline(poly, GOLD if lit else Color("#718896"), 2.0 if lit else 1.0, true)

	var approach := String(s.approach)
	for id in MAP_NODES:
		if not s.graph.nodes.has(id):
			continue
		var node: Dictionary = s.graph.nodes[id]
		var p := _map_point(node.get("pos", Vector2.ZERO), area, bounds)
		var col: Color = GREEN if s.done(id) or (id == "F" and s.both()) else (GOLD if id == approach else MUTED)
		var radius := 3.6 if id == approach else 2.0
		c.draw_circle(p, radius + 1.2, Color("#071116"))
		c.draw_circle(p, radius, col)
		if id == approach:
			c.draw_arc(p, radius + 3.0, 0.0, TAU, 20, GOLD, 1.3, true)

	# 实际车组位置（逐节）和机车定位环；位置按世界坐标映射，不拿站号近似。
	for car in s.player.cars:
		var cp: Vector2 = car.get("pos", Vector2.ZERO)
		var mp := _map_point(cp, area, bounds)
		c.draw_rect(Rect2(mp - Vector2(2.6, 1.9), Vector2(5.2, 3.8)), Color("#9ed36a"), true)
		c.draw_rect(Rect2(mp - Vector2(2.6, 1.9), Vector2(5.2, 3.8)), Color("#061017"), false, 0.8)
	var loco: Dictionary = s.player.find_loco()
	if not loco.is_empty():
		var lp := _map_point(loco.get("pos", Vector2.ZERO), area, bounds)
		c.draw_circle(lp, 5.8, Color("#061017"))
		c.draw_circle(lp, 4.4, CREAM)
		c.draw_circle(lp, 2.4, GOLD)

	if MAP_STATION.has(approach) and s.graph.nodes.has(approach):
		var node: Dictionary = s.graph.nodes[approach]
		var p := _map_point(node.get("pos", Vector2.ZERO), area, bounds)
		var tag := String(MAP_STATION[approach])
		var tw := _font_w(tag, true, 12) + 8.0
		var tx := clampf(p.x + 7.0, area.position.x + 2.0, maxf(area.position.x + 2.0, area.end.x - tw - 2.0))
		var ty := p.y - 8.0 if p.y >= area.position.y + 16.0 else p.y + 17.0
		tx = minf(tx, area.end.x - tw)
		c.draw_rect(Rect2(tx, ty - 12.0, tw, 17.0), Color("#061017e6"))
		_text(c, tag, tx + 4.0, ty, 12, GOLD, true)


# ---------------------------------------------------------------------------
# 基础绘制与测量
# ---------------------------------------------------------------------------
static func _text(c: CanvasItem, value: String, x: float, y: float, px := 18, col := CREAM, strong := false, w := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	c.draw_string(Kit.font(strong), Vector2(x, y), value, align, w, px, col)


static func _font_w(value: String, strong: bool, px: int) -> float:
	return Kit.font(strong).get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x


static func _fit_px(value: String, strong: bool, max_width: float, preferred: int, minimum := 14) -> int:
	var px := maxi(preferred, minimum)
	while px > minimum and _font_w(value, strong, px) > max_width:
		px -= 1
	return px


static func _wrap(value: String, strong: bool, px: int, max_width: float) -> PackedStringArray:
	var lines := PackedStringArray()
	var line := ""
	for i in value.length():
		var ch := value.substr(i, 1)
		if ch == "\n":
			lines.append(line)
			line = ""
			continue
		if not line.is_empty() and _font_w(line + ch, strong, px) > max_width:
			lines.append(line)
			line = ch
		else:
			line += ch
	if not line.is_empty() or lines.is_empty():
		lines.append(line)
	return lines


static func _well(c: CanvasItem, r: Rect2, rim := 2.0) -> void:
	var outer := r.grow(rim)
	c.draw_rect(outer.grow(1.0), Color("#000509ad"))
	Kit.steel(c, outer, 1, 0.88)
	Kit.gradient(c, outer, Color("#b8c8d11f"), Color("#04090eaa"))
	Kit.plate(c, r, true)
	c.draw_rect(Rect2(outer.position.x, outer.position.y, outer.size.x, 1.0), Color("#c2d3dc54"))
	c.draw_rect(Rect2(outer.position.x, outer.end.y - 1.0, outer.size.x, 1.0), Color("#010508"))
	c.draw_rect(r.grow(-1.0), Color("#7f97a12b"), false, 1.0)


# 所有顶栏/小图命中都先写入 host.buttons；host.click() 按原路径派发给 ctrl.key(key)。
static func _hit_button(host, c: CanvasItem, r: Rect2, key: int, label: String, mouse: Vector2, active := false, disabled := false, primary := false) -> void:
	host.buttons[key] = r
	var hot: bool = r.has_point(mouse)
	Kit.button(c, r, active, hot, disabled, primary)
	var px := _fit_px(label, true, r.size.x - 8.0, 16, 14)
	var col: Color = MUTED if disabled else (INK if active and not primary else CREAM)
	_text(c, label, r.position.x, roundf(r.position.y + r.size.y * 0.5 + px * 0.36), px, col, true, r.size.x, HORIZONTAL_ALIGNMENT_CENTER)
