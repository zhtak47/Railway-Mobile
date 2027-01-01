extends SimulationWorld

const RouteRecord := preload("res://sim/train/salt_record.gd")
const Mission := preload("res://sim/mission/salt_mission.gd")
const Depot := preload("res://sim/mission/salt_depot.gd")
const OrderBook := preload("res://sim/mission/salt_contracts.gd")
const TrackRestore := preload("res://sim/mission/salt_track_restore.gd")
const LEVEL := "res://data/levels/level_02_salt.json"
const YARD_CLEAR := 130.0
const JOBS := {"B":"m_pax","C":"m_flat","D":"m_wash","E":"m_guard","21":"m_21","24":"m_24","H":"m_finish"}
const EXITS := {"N":"N-n","S":"S-s"}
# Subtracting occupied tape segments can put a car a fraction of a
# millionth beyond a painted boundary. Use the same slack for the drop.
const BERTH_EPS := 0.000001
# Both edges at each berth run west to east. Negative offsets sit west
# of the node, even on the return trip across the bridge.
const BERTHS := {
	"B":{"car":"pax12","label":"客12","west":"c-B","east":"B-b","offset":-350.0,"radius":125.0},
	"C":{"car":"flat37","label":"平37","west":"j-C","east":"C-N","offset":0.0,"radius":120.0},
	"D":{"car":"wash03","label":"工03","west":"i-D","east":"D-S","offset":-212.0,"radius":120.0},
	"E":{"car":"","label":"前端","west":"ej-E","east":"E-07","offset":0.0,"radius":120.0},
}
var _servicing := false
var _dt := 0.0
var _nav_at := -1.0
var approach := ""
var distance := INF
var facing := ""
var facing_distance := INF
var board := ""
var radio := {}
var dispatch: Dictionary:
	get: return combat_stats.get("dispatch", {})


# Load the second-level bundle locally. The base loader is untouched; only this
# level receives the salt-line winch assist (nominal traction below 10500 is
# raised to 10500 for free) before validation, construction and refresh.
func _load_level_bundle(level_path: String) -> Dictionary:
	var loaded: Dictionary = SimDataLoader.load_bundle(level_path)
	if level_path == LEVEL:
		Depot.prepare_bundle(loaded)
	return loaded


# JSON 按浮点数读入整数，车组校验则要求整型。只在副本上规范化。
static func _normalize_fleet(fleet: Dictionary) -> bool:
	if not (fleet.get("loadout") is Array and fleet.get("skills") is Array
			and fleet.get("rear_loco",false) is bool and fleet.get("trial") is bool and fleet.get("run_id") is String):
		return false
	var stock = fleet.get("stock")
	if not (stock is int or stock is float) or stock != int(stock) or stock < 1 or stock > CampaignProgress.LAST_LEVEL + 1:
		return false
	fleet.stock = int(stock)
	for key in ["roles", "members", "levels"]:
		if not fleet.get(key) is Array or fleet[key].size() not in [0, 4]:
			return false
		var ids := []
		for n in fleet[key]:
			if not (n is int or n is float) or n != int(n) or (key == "roles" and int(n) not in [0, 1]):
				return false
			ids.append(int(n))
		fleet[key] = ids
	if fleet.has("mu"):
		if not MUStock.MU.valid_groups(fleet.mu) or not fleet.loadout.is_empty() or fleet.get("rear_loco",false):
			return false
		# Never use a tier from a player-editable garage draft to authorize a new train.
		fleet.mu_tier=MUStock.MU.tier(RouteRecord.read_routes(),fleet.trial)
	for car in fleet.loadout:
		if not (car is Dictionary and car.get("wagon_id") is String and car.get("turrets", []) is Array):
			return false
		for gun in car.get("turrets", []):
			if not gun is String:
				return false
	return true


# 旧独立车次只有炮号。主线以车库保存的整列编组为准。
func start(route: int, difficulty: int, loco_id: String = "loco_frog", guns: Array = ["turret_cannon"],
		wave: int = 0, profile: Dictionary = {}, restoring := false) -> Dictionary:
	var data: Dictionary = Depot.raw_bundle()
	if not bool(data.get("ok", false)):
		return data
	var route_count := (data.get("level", {}).get("routes", []) as Array).size()
	if route < 0 or route >= route_count:
		return {"ok": false, "errors": ["路线编号超出范围：%d（应为 0..%d）" % [route, route_count - 1]]}
	if difficulty < 0 or difficulty >= DIFFICULTIES.size():
		return {"ok": false, "errors": ["难度编号超出范围：%d（应为 0..%d）" % [difficulty, DIFFICULTIES.size() - 1]]}
	if wave < 0 or wave >= 8:
		return {"ok": false, "errors": ["敌情编号超出范围：%d（应为 0..7）" % wave]}
	var fleet := profile.duplicate(true)
	var amount = fleet.get("carry",0)
	if not (amount is int or amount is float) or amount!=int(amount) or amount<0:
		return {"ok":false, "errors":["继承军费无效。"]}
	var money:=int(amount)
	var q: Dictionary
	if fleet.is_empty():
		q = Depot.quote(data, loco_id, guns)
	else:
		if not _normalize_fleet(fleet):
			return {"ok":false, "errors":["海津车次的编组或乘务资料有误。"]}
		if fleet.has("mu"):
			# Only an existing pre-upgrade checkpoint may still use the starter licence.
			if not restoring and fleet.mu_tier==0:
				return {"ok":false,"errors":["正式签收海津任一线路后开放动车组。"]}
			loco_id="loco_frog"
			q=MUStock.MU.quote(fleet.mu,fleet.mu_tier)
			q.remaining_budget+=money
		else:
			var source:=Depot.prepare_bundle(data.duplicate(true))
			source.level.carry=money
			q = Depot.fleet_quote(source, loco_id, fleet.loadout, fleet.stock, fleet.trial, fleet.get("rear_loco", false))
	if not bool(q.get("can_depart", false)):
		return {"ok": false, "errors": (q.errors as Array).duplicate(), "quote": q}
	unlocked_level = fleet.get("stock", 2)
	salt_stock_level = 1
	all_stock = fleet.get("trial", true)
	var result := load_level(LEVEL, q.loadout, loco_id, difficulty, wave,
		fleet.get("roles", []), fleet.get("run_id", ""), false, false, fleet.get("skills", []),
		fleet.get("members", []), fleet.get("levels", []), "", {}, fleet.get("rear_loco",false), fleet.get("mu",[]), fleet.get("mu_tier",0), money)
	if not bool(result.get("ok", false)):
		return result
	result["quote"] = q
	structures = preload("res://sim/mission/field_structures.gd").new()
	garrisons.setup(self)
	checkpoints.clear()
	events.clear()
	combat_stats.dispatch = {"route":route,"operations":true,"turned":false,"backing":false,"spur":"","seen":{},
		"line":"","line_end":0.0,"yard_first":"21",
		"loco": loco_id, "guns": _lineup_from_player().guns, "assist": float(q.get("assist", 0.0))}
	if not fleet.is_empty():
		combat_stats.dispatch.fleet = fleet
		if not all_stock:
			combat_stats.dispatch.north_reserve = true
	radio = JSON.parse_string(FileAccess.get_file_as_string("res://data/levels/salt_radio.json"))
	var via: Array = bundle.level.routes[route].via
	for i in range(1,via.size()-1):
		var n: Dictionary = graph.nodes[via[i]]
		if n.type == "junction" and _link(via[i-1], n.id) == n.trunk:
			_set_points(n.id, _link(n.id,via[i+1]))
	# Both inner junctions must initially lead to the bridge, even after a manual change at W.
	_set_points("N","N-M")
	_set_points("S","05-S")
	Mission.begin(self)
	_broadcast("A")
	scan()
	save_checkpoint("海津发车")
	return result


func _link(a: String, b: String) -> String:
	return a+"-"+b if graph.edges.has(a+"-"+b) else b+"-"+a


func _set_points(id: String, edge: String) -> void:
	var nd: Dictionary = graph.nodes[id]
	var index := int(nd.branches.find(edge))
	if index >= 0 and nd.switch_index != index:
		graph.toggle_switch(id,index)


func done(id: String) -> bool:
	for item in manifest_state:
		if item.id == JOBS.get(id,""):
			return item.done
	return false


func both() -> bool:
	return done("21") and done("24")


func _broadcast(id: String) -> void:
	if radio.stations.has(id) and not dispatch.seen.has(id):
		dispatch.seen[id] = true
		dispatch.line = radio.stations[id]
		dispatch.line_end = sim_time+7.0
		_emit("RADIO",{"station":id})


func _check_enemy_triggers() -> void:
	Mission.step(self,_dt)


func _check_dropoff_zones() -> void:
	pass


# Service and coupling complete atomically. A retry must restore the new cab and route too.
func save_checkpoint(tag: String) -> void:
	if not _servicing and phase == "playing":
		super.save_checkpoint(tag)
		checkpoints.back()["salt_track_revision"] = TrackRestore.REVISION


func retry_from_checkpoint(resuming := false) -> bool:
	if checkpoints.is_empty():
		return false
	var restored := TrackRestore.upgrade(checkpoints.back(), graph, bundle.level.player_spawn)
	if restored.is_empty() or not MUStock.valid_snapshot(restored):
		return false
	checkpoints[-1] = restored
	# Old DF4C checkpoints predate dispatch.loco/guns. Keep what this start()
	# selected, then fall back to the actual consist for legacy snapshots.
	var keep_loco := ""
	var keep_guns: Array = []
	if combat_stats.get("dispatch") is Dictionary:
		var old_dispatch: Dictionary = combat_stats["dispatch"]
		keep_loco = String(old_dispatch.get("loco", ""))
		if old_dispatch.get("guns") is Array:
			keep_guns = (old_dispatch["guns"] as Array).duplicate()
	if not super.retry_from_checkpoint(resuming):
		return false
	# Dispatch checkpoints reopen stationary, unlike the valley live save.
	if resuming:
		_force_standstill()
		coasting = false
	_repair_dispatch(keep_loco, keep_guns)
	scan()
	return true


func _lineup_from_player() -> Dictionary:
	var loco_id := ""
	var loco := player.find_loco()
	if not loco.is_empty():
		loco_id = String(loco.get("catalog_id", ""))
	var guns: Array = []
	for car in player.cars:
		if not car.has("mu_group") and not String(car.get("instance_id", "")).begins_with("car_combat_"):
			continue
		for t in car.get("turrets", []):
			if bool(t.get("builtin", false)):
				continue
			guns.append(String(t.get("turret_id", "")))
	return {"loco": loco_id, "guns": guns}


func _repair_dispatch(keep_loco := "", keep_guns: Array = []) -> void:
	if not (combat_stats.get("dispatch") is Dictionary):
		combat_stats["dispatch"] = {"route":0,"turned":false,"backing":false,"spur":"","seen":{},
			"line":"","line_end":0.0,"yard_first":"21"}
	var d: Dictionary = combat_stats["dispatch"]
	var actual := _lineup_from_player()
	if String(d.get("loco", "")) == "":
		d["loco"] = keep_loco if keep_loco != "" else String(actual.get("loco", ""))
	if not (d.get("guns") is Array) or (d["guns"] as Array).is_empty():
		if not keep_guns.is_empty():
			d["guns"] = keep_guns.duplicate()
		elif not (d.get("guns") is Array):
			d["guns"] = (actual.get("guns", []) as Array).duplicate()
	if not d.has("assist"):
		var spec: Dictionary = bundle.get("locos", {}).get(String(d.get("loco", "")), {})
		d["assist"] = float(spec.get("saltline_assist", 0.0))
	# 旧检查点没有 contract：补状态但不补发已经过站的奖励。
	OrderBook.step(self, 0.0)
	_refresh_order_text(d)


# Checkpoints include stage-specific instructions. Never restart or advance a contract to refresh its captions.
func _refresh_order_text(d: Dictionary) -> void:
	if not d.get("contract") is Dictionary:
		return
	var aliases := {"旧机场": "松岛机场", "东咽喉": "东场口", "港南": "渔浦", "山口": "虎岭", "北垒": "鹰堡", "港口红布车": "港堤红布车", "09检修班": "09道班", "石门矿站": "铁山矿站"}
	var contract: Dictionary = d.contract
	for field in ["name", "goal", "reply", "reward"]:
		if contract.get(field) is String:
			var caption: String = contract[field]
			for old in aliases:
				caption = caption.replace(old, aliases[old])
			contract[field] = caption


# W 键鸣笛入口：只影响 1 号线铁山矿站的“鸣笛/低速短停”订单，返回一行提示。
func contract_whistle() -> String:
	return OrderBook.whistle(self)


# ---------------------------------------------------------------- 票据只读播报
# 文案只读现有合同、阶段和车况，不改判定、数值、按键或奖励。

func _contract_ops() -> bool:
	return bool(dispatch.get("operations", false))


# 给 J 行车单用的一行阶段名。旧档、旧车次和没有委托时返回空串，继续走旧界面。
func contract_stage_label() -> String:
	var ticket_value = dispatch.get("contract", {})
	if not (ticket_value is Dictionary) or not _contract_ops():
		return ""
	var ticket: Dictionary = ticket_value
	if ticket.is_empty() or bool(ticket.get("legacy", false)):
		return ""
	var route := int(ticket.get("route", dispatch.get("route", -1)))
	var state := String(ticket.get("state", ""))
	var mem_value = dispatch.get("contract_mem", {})
	var mem: Dictionary = mem_value if mem_value is Dictionary else {}
	var stage := int(mem.get("stage", 0))
	match route:
		0:
			if state == "open":
				return "红布车未截" if stage == 0 else "已截停 · 待交客12"
			if state == "done":
				return "红布车已截停"
			return "港外拦截已错过"
		1:
			if state == "open":
				return "铁山未应答" if stage == 0 else "已应答 · 待护送"
			if state == "done":
				return "已应答 · 护送完成"
			return "铁山未应答 · 已错过" if stage == 0 else "已应答 · 护送未完成"
		2:
			if state == "open":
				if stage == 0:
					return "鹰堡未通过"
				return "已清哨 · 待机场侦察" if bool(mem.get("north_clear", false)) else "已侦察 · 待机场慢行"
			if state == "done":
				return "已清哨 · 机场补给搬妥" if String(mem.get("outcome", "")) == "clear" else "机场侦察 · 补给搬妥"
			return "鹰堡未通过 · 已错过" if stage == 0 else "已通过 · 机场未侦察"
		3:
			if state == "open":
				return "南湖未领" if stage == 0 else "已领 · 未停稳"
			if state == "done":
				return "已接应 · 待终局触发" if int(mem.get("charge", 0)) > 0 else "已接应 · 支援已消耗"
			return "南湖未领 · 已错过" if stage == 0 else "已领 · X前未停稳"
	return ""


# 委托结清或错过后的短票据。完整原因在 J 行车单和结算回信里；这里必须一屏读清。
func contract_flash() -> Dictionary:
	var ticket_value = dispatch.get("contract", {})
	if not (ticket_value is Dictionary) or not _contract_ops():
		return {}
	var ticket: Dictionary = ticket_value
	if ticket.is_empty() or bool(ticket.get("legacy", false)):
		return {}
	var state := String(ticket.get("state", ""))
	if state != "done" and state != "missed":
		return {}
	var route := int(ticket.get("route", dispatch.get("route", -1)))
	var mem_value = dispatch.get("contract_mem", {})
	var mem: Dictionary = mem_value if mem_value is Dictionary else {}
	var stage := int(mem.get("stage", 0))
	var done := state == "done"
	var detail := ""
	if done:
		match route:
			0: detail = "红布车已截停，虎岭免回援"
			1: detail = "铁山道班随车，护送完成"
			2: detail = "鹰堡已清，机场补给搬妥" if String(mem.get("outcome", "")) == "clear" else "机场已侦察，补给搬妥"
			3: detail = "检修班随车，待终局抢修" if int(mem.get("charge", 0)) > 0 else "终局抢修已消耗"
	else:
		match route:
			0:
				var reply := String(ticket.get("reply", ""))
				if reply.contains("先交"): detail = "先交客12，未截红布车"
				elif reply.contains("脱逃"): detail = "红布车脱逃，尾战当心"
				else: detail = "已绕过红布车，本单错过"
			1: detail = "铁山未应答，本单错过" if stage == 0 else "已应答，Z前慢行不足3秒"
			2: detail = "鹰堡未通过，本单错过" if stage == 0 else "已过鹰堡，机场未侦察"
			3: detail = "南湖未领，本单错过" if stage == 0 else "已领检修班，X前未停稳"
	# G 只能是从静止或低速继续向前；已经错过的单不拿 G 当补救。
	var can_go := false
	if done and route in [1, 2]:
		var want := float(player.target_speed_kmh)
		var speed := absf(float(player.speed_kmh))
		can_go = want >= 0.0 and want <= 25.0 and (want > 0.0 or speed <= 0.5)
		if can_go:
			var alignment := station_alignment()
			if not alignment.is_empty() and not bool(alignment.get("ready", false)) and not bool(alignment.get("advance", true)):
				can_go = false
	return {"name": "委托完成" if done else "委托错过", "detail": detail, "fraction": 1.0 if done else 0.0,
		"good": done, "key": KEY_G if can_go else 0, "action": "G  向前" if can_go else ""}


# 只给有详细回信的新运营单用；旧车次继续显示原来的线路通用回信。
func contract_result_reason(fallback: String) -> String:
	var ticket_value = dispatch.get("contract", {})
	if not (ticket_value is Dictionary) or not _contract_ops():
		return fallback
	var ticket: Dictionary = ticket_value
	if ticket.is_empty() or bool(ticket.get("legacy", false)) or String(ticket.get("state", "")) != "missed":
		return fallback
	if int(ticket.get("route",-1)) == 1 and int(dispatch.get("contract_mem",{}).get("stage",0)) == 1:
		return "铁山道班已应答。Z前慢行不足 3 秒，护送未完成。"
	var reply := String(ticket.get("reply", ""))
	return reply if reply != "" else fallback


# J 页的支援行。旧档缺 operations/charge 时返回空串，界面保留原来的静态奖励说明。
func contract_support_text() -> String:
	var ticket_value = dispatch.get("contract", {})
	if not (ticket_value is Dictionary) or not _contract_ops():
		return ""
	var ticket: Dictionary = ticket_value
	if ticket.is_empty() or bool(ticket.get("legacy", false)):
		return ""
	var mem_value = dispatch.get("contract_mem", {})
	if not (mem_value is Dictionary) or not (mem_value as Dictionary).has("charge"):
		return ""
	var mem: Dictionary = mem_value
	var state := String(ticket.get("state", ""))
	var route := int(ticket.get("route", dispatch.get("route", -1)))
	var reward := String(ticket.get("reward", ""))
	if route == 3:
		if state == "done":
			var charge := int(mem.get("charge", 0))
			return ("待终局触发 %d 次 · 检修班随车" % charge) if charge > 0 else "已消耗 · 终局抢修已用"
		if state == "missed":
			return "未领取 · " + reward
		return "待触发 · 到 X 停稳接应" if int(mem.get("stage", 0)) == 1 else "待触发 · 到 09 接应"
	if state == "done":
		return "已发放 · " + reward
	if state == "missed":
		return "未领取 · " + reward
	return "待触发 · " + reward


func flat_shield_level() -> int:
	var salted = combat_stats.get("salt")
	if not (salted is Dictionary):
		return 0
	var battle = (salted as Dictionary).get("battle")
	if not (battle is Dictionary):
		return 0
	var shields = (battle as Dictionary).get("shields")
	if not (shields is Dictionary):
		return 0
	return maxi(0, int((shields as Dictionary).get("flat37", 0)))


# 平37 离开本列后，旧快照里可能还留着盾数；不能把它报成仍可用。
func flat_shield_text() -> String:
	var layers := flat_shield_level()
	if not player.has_car_instance("flat37"):
		return "平37 已交 · 护盾不带车" if layers > 0 else "平37 已交"
	if layers > 0:
		return "平37 护盾×%d · 每层受击减半" % layers
	if _contract_ops() and not done("D") and not done("C"):
		return "平37 护盾×0 · 先交工03 得1层"
	return "平37 护盾×0"


func _halt() -> void:
	_force_standstill()
	apply_command({"action":"set_speed_kmh","speed_kmh":0.0})


func service() -> String:
	if phase != "playing":
		return ""
	if dispatch.get("operations",false):
		scan()
	var before := player.cars.size()
	var station := approach
	_servicing = true
	var msg: String = Mission.action(self)
	_servicing = false
	if before == player.cars.size():
		return msg
	# The station shunter takes custody. A cut-out middle car must not remain on the main rail.
	if player.cars.size()<before:
		for i in range(static_consists.size()-1,-1,-1):
			var sc := static_consists[i]
			if sc.no_auto_couple and sc.id.begins_with("dropped_"):
				static_consists.remove_at(i)
		_update_switch_locks()
	_halt()
	if done("C") and done("D") and not dispatch.turned:
		# Reverse the occupied arc in place. Cars retain the same physical centres.
		var tail := player.rear_bumper_u()
		player.cars.reverse()
		if combat_stats.has("mu_power"): MUStock.turn(self)
		# Rebase both outward cabs without spinning either body in place.
		if player.has_rear_loco():
			player.rear_cab = false
			for car in player.cars:
				if car.kind == "loco":
					car.faces_back = not car.get("faces_back",false)
		player.tape.reverse()
		for segment in player.tape:
			var start_u: float = segment.start_u
			segment.start_u = -segment.end_u
			segment.end_u = -start_u
			segment.dir *= -1
		player.front_bumper_u = -tail
		player.refresh_poses(graph)
		_update_switch_locks()
		for id in EXITS:
			_set_points(id,EXITS[id])
		dispatch.turned = true
		last_travel_sign = 1
		msg = "两站交清，已换端。向前开往清泉站接护 06。"
	scan()
	if station in ["C","D"] and not (done("C") and done("D")):
		dispatch.first_unload = station
	dispatch.last_service = station
	save_checkpoint("交接完成")
	return msg


func _check_coupling(manual_end := 0) -> String:
	if not done("E") or both() or player.speed_kmh >= 0.0:
		return "NO_CONTACT"
	_servicing = true
	var result := super._check_coupling(manual_end)
	_servicing = false
	if result.is_empty():
		_halt()
		dispatch.backing = false
		scan()
		save_checkpoint("龙浦合钩")
	return result


func next_oil() -> String:
	if done("21"): return "24"
	if done("24"): return "21"
	return dispatch.get("yard_first","21")


func change_points() -> String:
	scan()
	if dispatch.backing:
		if done("21") or done("24"):
			return "转辙机已对准另一罐。按 R 倒车。"
		if absf(player.speed_kmh)>0.01 or player.get_rear_bumper_loc(graph).edge_id!="F-p":
			return "列车正在调车，请停在牵出线再扳。"
		dispatch.yard_first = "24" if next_oil()=="21" else "21"
		_set_points("yard","yard-"+next_oil())
		return "已对准油 "+next_oil()+"，按 R 倒接。"
	if facing.is_empty() or facing_distance > 2600.0:
		return "前方 2600 u 内没有可选道岔。"
	var node: Dictionary = graph.nodes[facing]
	if facing in ["N","S","F","yard"]:
		return "作业进路已联锁，按调度提示行车。"
	if not apply_command({"action":"toggle_switch","node_id":facing}).ok:
		return "道岔占用中，整列退清后再扳。"
	scan()
	return "已扳岔，前往 " + direction_name(node)


func direction_name(node: Dictionary) -> String:
	var eid: String = node.branches[node.switch_index]
	var id: String = node.id
	for i in 10:
		var e: Dictionary = graph.edges[eid]
		id = e.to if e.from == id else e.from
		if id.ends_with("!"):
			return "未标支线 "+id.left(2)
		if bundle.level.names.has(id):
			return bundle.level.names[id]
		var step := graph.step_across_node(id,eid,false)
		if step.blocked: break
		eid = step.edge_id
	return id


func _station_car(id: String) -> Dictionary:
	# At E the single engine pushes the reversed consist from the back.
	return player.cars[0] if id == "E" else player.get_car_by_instance(BERTHS[id].car)


func _berth_s(berth: Dictionary, edge: String) -> float:
	if edge == berth.west:
		return graph.get_edge_length(edge) + berth.offset
	if edge == berth.east:
		return berth.offset
	return INF


func station_alignment() -> Dictionary:
	if not dispatch.get("operations",false) or not BERTHS.has(approach) or done(approach):
		return {}
	var berth: Dictionary = BERTHS[approach]
	var car := _station_car(approach)
	var edge := String(car.get("edge_id",""))
	var target := _berth_s(berth,edge)
	var gap := (target - float(car.raw_s)) * int(car.dir) if is_finite(target) else distance
	var radius := float(berth.radius)
	var reach := radius + BERTH_EPS
	var ready := false
	var hint := String(berth.label)
	var advance := false
	if approach != "B" and not done("B"):
		hint = "先到渔浦交客12"
	elif approach == "E" and not (done("C") and done("D") and dispatch.turned):
		hint = "交完平37、工03后自动换端"
	elif car.is_empty() or car.hp <= 0:
		hint += " 不在列或损毁"
	elif not is_finite(target) and (not is_finite(gap) or absf(gap)<=reach):
		hint += " 未驶入本站股道"
	elif absf(gap)>reach:
		advance = gap>0.0
		if is_finite(target):
			if advance:
				hint += " 前移 %d u 入区" % ceili(absf(gap)-reach)
			elif player.target_speed_kmh < 0 and player.speed_kmh <= 0:
				hint += " 倒回中 · 距入区 %d u" % ceili(absf(gap)-reach)
			elif is_zero_approx(player.speed_kmh) and is_zero_approx(player.target_speed_kmh):
				var key := "D 加挡退回" if player.rear_cab else "R 倒回"
				hint = "%s %d u 入区（%s）" % [key, ceili(absf(gap)-reach), String(berth.label)]
			elif emergency_braking and not coasting:
				hint += " 已越站 · 制动中，停稳后倒回"
			else:
				hint += " 已越站 · 空格刹车，停稳后倒回"
		else:
			hint += " 距站约 %d u" % ceili(absf(gap))
	elif not is_zero_approx(player.speed_kmh) or not is_zero_approx(player.target_speed_kmh):
		hint += " 已入区 · 等停稳" if emergency_braking and not coasting else " 已入区 · 空格刹车"
	else:
		ready = phase == "playing"
		hint += " 已对位 · E 交接"
	var bounds := []
	if is_finite(target) and target+reach >= 0.0:
		bounds = [maxf(0.0,target-reach), minf(graph.get_edge_length(edge),target+reach)]
	return {"id":approach, "car":car.get("instance_id",""), "gap":gap, "tolerance":radius,
		"ready":ready, "advance":advance, "hint":hint, "center":graph.nodes[approach].pos + Vector2(berth.offset,0),
		"edge":edge, "s_range":bounds}


func station_ready() -> bool:
	if not dispatch.get("operations",false):
		return BERTHS.has(approach) and not done(approach) and distance <= Mission.HANDOVER_RADIUS and absf(player.speed_kmh) <= Mission.HANDOVER_KMH
	return station_alignment().get("ready",false)


func station_guide_text() -> String:
	var alignment := station_alignment()
	if alignment.is_empty() or bool(alignment.get("ready", false)):
		return ""
	var hint := String(alignment.get("hint", ""))
	if bool(alignment.get("advance", false)) and is_zero_approx(player.speed_kmh) and is_zero_approx(player.target_speed_kmh):
		return "G " + hint
	return hint


# Walk the selected rails, never Euclidean range across a loop or a parallel siding.
func scan() -> void:
	_nav_at = sim_time+0.12
	approach = ""
	distance = INF
	facing = ""
	facing_distance = INF
	var loco := player.find_loco()
	var edge: String = loco.edge_id
	var travel := int(loco.dir)
	var length: float = graph.get_edge_length(edge)
	var dist: float = length-loco.raw_s if travel > 0 else loco.raw_s
	for i in 35:
		var id := graph.get_exit_node(edge,travel)
		var node: Dictionary = graph.nodes[id]
		if dist < 1400.0 and sim_time > 0 and not (id=="H" and not both()):
			_broadcast(id)
		if (id in JOBS and not done(id)) or (id == "F" and not both()) or id.ends_with("!"):
			approach = id
			distance = dist
			if dispatch.get("operations",false) and BERTHS.has(id):
				var car := _station_car(id)
				if not car.is_empty():
					distance = maxf(0.0,dist + loco.center_u - car.center_u + travel * BERTHS[id].offset)
			break
		if node.type == "junction" and facing.is_empty() and node.trunk == edge and id not in ["S","N","F","yard"]:
			facing = id
			facing_distance = dist
		var step := graph.step_across_node(id,edge,false)
		if step.blocked: break
		edge = step.edge_id
		travel = step.dir
		dist += graph.get_edge_length(edge)
	var rear := player.get_rear_bumper_loc(graph)
	if not both() and done("E") and (rear.edge_id == "F-p" or loco.edge_id == "F-p" or str(rear.edge_id).contains("yard")):
		approach = "F"
		distance = 0
	if dispatch.get("operations",false):
		# Keep a berth while the engine has crossed the node but the working
		# car has yet to arrive. Do not overwrite the switch traced ahead.
		for id in BERTHS:
			if done(id): continue
			var car := _station_car(id)
			if car.is_empty(): continue
			var target := _berth_s(BERTHS[id],car.edge_id)
			if is_finite(target):
				approach = id
				distance = absf(target-car.raw_s)
				break
	elif approach.is_empty():
		for id in ["B","C","D","E"]:
			if not done(id) and loco.pos.distance_to(graph.nodes[id].pos) < 490:
				approach = id
				distance = 0.0
				break


func _yard() -> void:
	var rear := player.get_rear_bumper_loc(graph)
	if dispatch.backing:
		if player.target_speed_kmh > 0.0:
			dispatch.backing = false
		else:
			if not player.rear_cab:
				player.target_speed_kmh = maxf(-22.0,player.target_speed_kmh)
			return
	if rear.edge_id == "F-p" and rear.raw_s > YARD_CLEAR:
		_set_points("F","F-yard")
		_set_points("yard","yard-"+next_oil())
		dispatch.backing = true
		apply_command({"action":"brake"})
	elif player.target_speed_kmh < 0:
		if not player.rear_cab or distance < 1300.0:
			apply_command({"action":"brake"})
	elif distance < 1300.0:
		player.target_speed_kmh = minf(player.target_speed_kmh,37.0)


func _spur(loco: Dictionary) -> void:
	if loco.edge_id.ends_with("!"):
		dispatch.spur = loco.edge_id.left(2)
	elif not dispatch.spur.is_empty():
		var junction: Dictionary = graph.nodes[dispatch.spur]
		if junction.locked_by == "" and player.get_front_bumper_loc(graph).edge_id == junction.trunk:
			_set_points(junction.id,junction.branches[0])
			dispatch.spur = ""
			apply_command({"action":"brake"})
			scan()
			_emit("SPUR_CLEAR")


func _step_fixed(dt: float) -> void:
	_dt = dt
	if sim_time >= _nav_at:
		scan()
	var loco := player.find_loco()
	if dispatch.get("north_reserve",false) and phase=="playing" and (MD.pct(self)<=55.0 if combat_stats.has("mu_power") else (fuel_pct<=55.0 and loco.hp>0)):
		dispatch.north_reserve = false
		if combat_stats.has("mu_power"): MD.refuel(self,20.0)
		else: fuel_pct += 20.0
		_emit("NORTH_RESERVE_USED",{"fuel":20.0,"fuel_pct":fuel_pct})
	_spur(loco)
	# 最高档低于 73 的机车（如 S11 62）：目标速度不能一直停在 73，
	# 否则档位/仪表与真实上限不一致。先按机车极速收敛，再按当前限速收敛。
	var top_speed := maxf(1.0, float(loco.get("max_speed_kmh", 100.0)))
	var want := clampf(player.target_speed_kmh, -top_speed, top_speed)
	var limit := top_speed if player.rear_cab or combat_stats.has("mu_power") else minf(100.0, top_speed)
	board = ""
	if loco.edge_id in ["N-M","M-05","05-S"] and loco.pos.distance_to(graph.nodes.M.pos) < 1900:
		limit = 73.0 if done("C") else 37.0
		board = "栈桥限速 %d" % int(limit)
	# Four sets leave only a short gap between clearing 09 and missing the
	# X rendezvous. Keep the requested notch so through trains resume speed.
	if loco.edge_id=="09-X" and combat_stats.get("mu_power",[]).size()==4 and dispatch.route==3 \
			and want>0 and loco.raw_s>player.total_length()-1800.0 and not collected_bonuses.has("09") \
			and not dispatch.get("reverse_nine",false) and not OrderBook._past_nine(self,loco):
		limit=37.0
		board="09 牵出限速 37"
	if approach == "F" and done("E") and not both():
		_yard()
		want = clampf(player.target_speed_kmh, -top_speed, top_speed)
	elif approach == "H" and distance < 1550.0:
		limit = 37.0
		board = "虎岭限速 < 50"
	elif dispatch.get("operations",false) and BERTHS.has(approach):
		# The brake command uses emergency deceleration, not service braking.
		# Only brake toward the berth, leaving reverse corrections available.
		if want != 0.0 and distance <= stopping_distance_u(true)+60.0:
			var alignment := station_alignment()
			if signf(want) * alignment.gap >= -alignment.tolerance:
				apply_command({"action":"brake"})
				want = 0.0
	elif approach in ["B","C","D","E"] or approach.ends_with("!"):
		var gap := distance
		if approach.ends_with("!"):
			gap -= 260.0
		if gap <= stopping_distance_u()+92.0 and want > 0.0:
			apply_command({"action":"brake"})
			want = 0.0
	if not dispatch.spur.is_empty() and want < 0.0 and not player.rear_cab:
		limit = 28.0
	player.target_speed_kmh = clampf(want,-limit,limit)
	var applied := player.target_speed_kmh
	super._step_fixed(dt)
	if is_equal_approx(player.target_speed_kmh,applied) and applied != want and phase == "playing":
		player.target_speed_kmh = want
