extends RefCounted

# 三号门吊（level_02_salt）任务调度。
# 约定：begin(s) / step(s, dt) / action(s) -> String / target(s) -> String，由关卡子类在
# load_level 之后与每步 _check_enemy_triggers 时调用。没有 class_name，必须 preload。
# 战斗调度全部转交 salt_battle.gd；本文件负责 B/C/D/E 站内交接与目标指示。

const Battle := preload("res://sim/mission/salt_battle.gd")
const Contracts := preload("res://sim/mission/salt_contracts.gd")

const HANDOVERS := [
	{"step": "m_pax", "car": "pax12", "node": "B", "wagon": "mission_passenger", "zone": "z_pax",
		"label": "在渔浦 B 停稳后交客12（换班工人）"},
	{"step": "m_flat", "car": "flat37", "node": "C", "wagon": "mission_tank_carrier", "zone": "z_flat",
		"label": "在三号门吊 C 停稳后交平37（载轮对重平）"},
	{"step": "m_wash", "car": "wash03", "node": "D", "wagon": "mission_oil_tank", "zone": "z_wash",
		"label": "在洗车所 D 停稳后交工03（冲洗罐）"},
]
const GUARD_STEP := "m_guard"
const GUARD_CAR := "guard06"
const GUARD_WAGON := "mission_armed_passenger"
const GUARD_GUN := "turret_mg"
const HANDOVER_RADIUS := 500.0
const HANDOVER_KMH := 15.0
const BRIDGE_EDGES := ["N-M", "M-05", "05-S"]


static func begin(s) -> void:
	if s == null:
		return
	if not (s.combat_stats.get("salt") is Dictionary):
		s.combat_stats["salt"] = {}
	var st: Dictionary = s.combat_stats["salt"]
	if not (st.get("note") is String):
		st["note"] = ""
	if not st.has("until"):
		st["until"] = 0.0
	if not (st.get("phase") is String):
		st["phase"] = "outbound"
	st["bridge_hint"] = String(st.get("bridge_hint", ""))
	st["bridge_hint_t"] = float(st.get("bridge_hint_t", -999.0))
	_ensure_manifest(s)
	_prepare_level(s)
	_set_note(s, "海津出库：先到渔浦 B 交客12，再按任意顺序交平37（C）与工03（D），之后到清泉站 E 接护06。", 6.0, true)
	Battle.begin(s)
	Contracts.begin(s)


static func step(s, dt: float) -> void:
	if s == null:
		return
	if not (s.combat_stats.get("salt") is Dictionary) or not (s.combat_stats["salt"].get("battle") is Dictionary):
		begin(s)
	var st: Dictionary = s.combat_stats["salt"]
	_stage_notes(s, st)
	_bridge_hint(s, st)
	Battle.step(s, dt)
	Contracts.step(s, dt)


static func action(s) -> String:
	if s == null or String(s.phase) != "playing":
		return "当前不在可交接状态。"
	if not (s.combat_stats.get("salt") is Dictionary) or not (s.combat_stats["salt"].get("battle") is Dictionary):
		begin(s)
	var station := ""
	if s.combat_stats.get("dispatch",{}).get("operations",false):
		var alignment: Dictionary = s.station_alignment()
		if not alignment.get("ready",false):
			return alignment.get("hint","沿本站股道对准黄框，停稳后按 E。")
		station = alignment.id
	else:
		var near := _near_station(s)
		if near.is_empty():
			return "附近没有可交接的车站：请到渔浦 B、三号门吊 C、洗车所 D 或清泉站 E 停车后再按 E。"
		station = near.node
	var msg := ""
	match station:
		"B":
			msg = _handover_pax(s)
			# Persist the completed interception and its one-time payout in the B save.
			var dispatch: Dictionary = s.combat_stats.get("dispatch",{})
			if _done(s, "m_pax") and dispatch.get("operations",false) and dispatch.get("route",-1)==0:
				Contracts.step(s,0.0)
		"C":
			msg = _handover_flat(s)
		"D":
			msg = _handover_wash(s)
		"E":
			msg = _handover_guard(s)
		_:
			msg = "这里没有可交接的作业。"
	_set_note(s, msg, 5.5, true)
	return msg


static func target(s) -> String:
	if s == null:
		return ""
	if not (s.combat_stats.get("salt") is Dictionary):
		begin(s)
	if not _done(s, "m_pax"):
		return "B"
	var flat := _done(s, "m_flat")
	var wash := _done(s, "m_wash")
	if not flat and not wash:
		return _nearer(s, "C", "D")
	if not flat:
		return "C"
	if not wash:
		return "D"
	if not _done(s, "m_guard"):
		return "E"
	if not _both_oils(s):
		return "F"
	return "H"


# ---------------------------------------------------------------- notes

static func _set_note(s, text: String, dur := 4.5, force := true) -> void:
	var st: Dictionary = s.combat_stats["salt"]
	var now := float(s.sim_time)
	if not force and String(st.get("note", "")) != text and float(st.get("until", 0.0)) > now + 0.25:
		return
	st["note"] = text
	st["until"] = now + dur


static func _stage_notes(s, st: Dictionary) -> void:
	var pax := _done(s, "m_pax")
	var flat := _done(s, "m_flat")
	var wash := _done(s, "m_wash")
	var guard := _done(s, "m_guard")
	var oils := _both_oils(s)
	var phase := String(st.get("phase", "outbound"))
	if _done(s, "m_finish") or String(s.phase) == "won":
		if phase != "done":
			st["phase"] = "done"
			_set_note(s, "海津军港任务完成：换班、交车、护06、双罐与虎岭核单全部交清。", 6.0, true)
			s._emit("SALT_STAGE", {"phase": "done"})
		return
	var old := phase
	if phase == "outbound" and pax:
		phase = "after_pax"
		_set_note(s, "渔浦换班完成。下一站：三号门吊 C 交平37，或洗车所 D 交工03，顺序不限。", 6.0, true)
	if flat and wash and not guard and phase in ["outbound", "after_pax"]:
		phase = "orders_done"
		_set_note(s, "两张交车单都齐了！前往清泉站 E，停稳后按 E 接护06。", 6.0, true)
	if guard and phase in ["outbound", "after_pax", "orders_done"]:
		phase = "guard_ready"
		_set_note(s, "护06 已挂列尾，车顶机枪随车协防。下一站：东场口 X → 龙浦库 F，分挂油21、油24。", 6.0, true)
	if oils and phase == "guard_ready":
		phase = "tanks_ready"
		_set_note(s, "油21、油24 都在列了。牵出龙浦、列尾清岔后，准备虎岭尾战。", 6.0, true)
	if not oils and phase == "tanks_ready":
		phase = "guard_ready"
	if phase != old:
		st["phase"] = phase
		s._emit("SALT_STAGE", {"phase": phase})


static func _bridge_hint(s, st: Dictionary) -> void:
	var loco: Dictionary = s.player.find_loco()
	var eid := String(loco.get("edge_id", ""))
	var key := ""
	if BRIDGE_EDGES.has(eid):
		if not _done(s, "m_flat") and s.player.has_car_instance("flat37"):
			key = "slow37"
		else:
			key = "clear73"
	if key == "":
		st["bridge_hint"] = ""
		return
	if String(st.get("bridge_hint", "")) == key:
		return
	if float(s.sim_time) - float(st.get("bridge_hint_t", -999.0)) < 8.0:
		return
	st["bridge_hint"] = key
	st["bridge_hint_t"] = float(s.sim_time)
	if key == "slow37":
		_set_note(s, "平 37 仍在列，过桥自动限速 37 km/h。", 4.5, true)
	else:
		_set_note(s, "平37 已卸，长栈桥可按 73 km/h 通过。", 4.0, true)


# ---------------------------------------------------------------- manifest helpers

static func _man(s, id: String) -> Dictionary:
	if not (s.manifest_state is Array):
		return {}
	for m in s.manifest_state:
		if m is Dictionary and String(m.get("id", "")) == id:
			return m
	return {}


static func _done(s, id: String) -> bool:
	var m := _man(s, id)
	return bool(m.get("done", false)) if not m.is_empty() else false


static func _both_oils(s) -> bool:
	var has_a := false
	var has_b := false
	var a := false
	var b := false
	for m in s.manifest_state:
		var mid := String(m.get("id", ""))
		if mid == "m_21":
			has_a = true
			a = bool(m.get("done", false))
		elif mid == "m_24":
			has_b = true
			b = bool(m.get("done", false))
	if has_a and has_b:
		return a and b
	if has_a and not a:
		return false
	if has_b and not b:
		return false
	return s.player.has_car_instance("oil21") and s.player.has_car_instance("oil24")


static func _nearer(s, a: String, b: String) -> String:
	var pa: Vector2 = s.graph.nodes.get(a, {}).get("pos", Vector2.ZERO)
	var pb: Vector2 = s.graph.nodes.get(b, {}).get("pos", Vector2.ZERO)
	var lp: Vector2 = s.player.find_loco().get("pos", Vector2.ZERO)
	if lp.distance_squared_to(pb) < lp.distance_squared_to(pa):
		return b
	return a


static func _ensure_manifest(s) -> void:
	if not (s.manifest_state is Array):
		return
	var have := {}
	for m in s.manifest_state:
		have[String(m.get("id", ""))] = true
	for h in HANDOVERS:
		if not have.has(String(h.step)):
			s.manifest_state.append({"id": String(h.step), "label": String(h.label), "kind": "dropoff_car",
				"car_instance_id": String(h.car), "zone_id": String(h.zone), "required": true, "done": false})
	if not have.has(GUARD_STEP):
		s.manifest_state.append({"id": GUARD_STEP, "label": "在清泉站 E 停稳后接挂护06（须先交清平37与工03）",
			"kind": "couple_car", "car_instance_id": GUARD_CAR, "zone_id": "z_guard", "required": true, "done": false})


static func _prepare_level(s) -> void:
	# 三辆交付车改由玩家在站内按 E 交接：关闭首关式“进区自动卸车”的旁路。
	var zones: Array = s.bundle.get("level", {}).get("zones", [])
	for z in zones:
		if String(z.get("type", "")) == "dropoff" and String(z.get("target_car_id", "")) in ["pax12", "flat37", "wash03"]:
			z["type"] = "handover_station"
			z["target_car_id"] = ""
			z["salt_e_handover"] = true
	# 护06 在清泉站等E指令：禁止基类自动接挂（自动和手动都拦下）。
	for sc in s.static_consists:
		if not sc.get_car_by_instance(GUARD_CAR).is_empty():
			sc.no_auto_couple = true
			if not sc.cars.is_empty():
				sc.cars[0]["mandatory"] = true
	# 关卡 JSON 里若残留首关式 trigger_x / trigger_event 敌人，一律交给本调度接管，避免基类提前放兵。
	for en in s.bundle.get("level", {}).get("enemies", []):
		if en is Dictionary and (en.has("trigger_x") or en.has("trigger_event")) and en.has("id"):
			var eid := String(en.get("id", ""))
			if eid != "":
				s.fired_triggers[eid] = true


# ---------------------------------------------------------------- handovers

static func _near_station(s) -> Dictionary:
	var best := {}
	var best_d := HANDOVER_RADIUS + 0.0001
	var lp: Vector2 = s.player.find_loco().get("pos", Vector2.ZERO)
	for nid in ["B", "C", "D", "E"]:
		var node: Dictionary = s.graph.nodes.get(nid, {})
		if node.is_empty():
			continue
		var d: float = lp.distance_to(node.get("pos", Vector2.ZERO))
		if d <= HANDOVER_RADIUS and d < best_d:
			best_d = d
			best = {"node": nid, "dist": d}
	return best


static func _speed_error(s) -> String:
	return "车速 %.1f km/h，超过站内交接限速 15 km/h：请先制动停稳，再按 E 办理交接。" % absf(float(s.player.speed_kmh))


static func _handover_pax(s) -> String:
	if _done(s, "m_pax"):
		return "客12 已在渔浦交班。下一步：三号门吊 C 交平37，或洗车所 D 交工03（顺序不限）。"
	if s.player.get_car_by_instance("pax12").is_empty():
		return "编组里没有客12，无法在渔浦 B 办理换班。"
	if absf(float(s.player.speed_kmh)) > HANDOVER_KMH + 0.0001:
		return _speed_error(s)
	if not _handover_drop(s, "m_pax", "pax12"):
		return "交接未完成：客12 未能按当前对位卸下，请停稳后再试。"
	return "渔浦换班完成：客12 已移交渔浦站，列车减重，牵引余量恢复。"


static func _handover_flat(s) -> String:
	if _done(s, "m_flat"):
		return "平37 已交给三号门吊，轮对已吊卸，桥头可改亮轻车牌。"
	if not _done(s, "m_pax"):
		return "还不能交平37：请先到渔浦 B 完成客12 的换班。"
	if s.player.get_car_by_instance("flat37").is_empty():
		return "编组里没有平37，无法在三号门吊 C 交接。"
	if absf(float(s.player.speed_kmh)) > HANDOVER_KMH + 0.0001:
		return _speed_error(s)
	if not _handover_drop(s, "m_flat", "flat37"):
		return "交接未完成：平37 未能按当前对位卸下，请停稳后再试。"
	if _done(s, "m_wash"):
		return "三号门吊交接完成：平37 已卸下轮对。两张交车单都齐了，去清泉站 E 接护06。"
	if s.combat_stats.get("dispatch",{}).get("operations",false):
		return "平37 已卸 · 栈桥放行 73 km/h · 去洗车所交工03"
	return "三号门吊交接完成：平37 已卸下轮对。随后到洗车所 D 交工03。"


static func _handover_wash(s) -> String:
	if _done(s, "m_wash"):
		return "工03 已在洗车所交清，冲洗罐已就位。"
	if not _done(s, "m_pax"):
		return "还不能交工03：请先到渔浦 B 完成客12 的换班。"
	if s.player.get_car_by_instance("wash03").is_empty():
		return "编组里没有工03（冲洗罐），无法在洗车所 D 交接。"
	if absf(float(s.player.speed_kmh)) > HANDOVER_KMH + 0.0001:
		return _speed_error(s)
	if not _handover_drop(s, "m_wash", "wash03"):
		return "交接未完成：工03 未能按当前对位卸下，请停稳后再试。"
	if _done(s, "m_flat"):
		return "洗车所交接完成：工03 已交清。两张交车单都齐了，去清泉站 E 接护06。"
	if s.combat_stats.get("dispatch",{}).get("operations",false):
		# The completed m_wash entry and the repair are checkpointed together by service().
		var gain := 0.0
		for car in s.player.cars:
			if car.hp <= 0.0: continue
			var heal := minf(car.max_hp-car.hp,car.max_hp*0.20)
			car.hp += heal
			gain += heal
		var battle: Dictionary = s.combat_stats.salt.battle
		if not battle.has("shields"): battle.shields = {}
		battle.shields.flat37 = mini(Battle.Def.SHIELD_MAX,int(battle.shields.get("flat37",0))+1)
		s._emit("SALT_SHED_REPAIR",{"restored":gain,"shields":battle.shields.flat37})
		return "全列检修 +%d · 平37 下次受击减半 · 栈桥限速 37" % roundi(gain)
	return "洗车所交接完成：工03 已交清。随后到三号门吊 C 交平37。"


static func _handover_guard(s) -> String:
	if _done(s, "m_guard"):
		if s.player.has_car_instance(GUARD_CAR):
			return "护06 已在列，YZ25W 押运客车的机枪可用。"
		return "护06 的交接手续已办，但编组中不见该车，请检查车辆状态。"
	var missing: Array[String] = []
	if not _done(s, "m_flat"):
		missing.append("三号门吊 C 交平37")
	if not _done(s, "m_wash"):
		missing.append("洗车所 D 交工03")
	if not missing.is_empty():
		return "还不能接护06：两张交车单未齐，还缺 " + "、".join(missing) + "。"
	if absf(float(s.player.speed_kmh)) > HANDOVER_KMH + 0.0001:
		return _speed_error(s)
	if not _handover_attach_guard(s):
		return "接挂护06 失败：编组或车辆数据异常，请检查 mission_armed_passenger 配置。"
	return "清泉站接挂完成：护06 已挂列尾，车顶机枪随车协防。下一站：东场口 X。"


static func _handover_drop(s, step_id: String, car_id: String) -> bool:
	var idx := -1
	for i in range(s.player.cars.size()):
		if String(s.player.cars[i].get("instance_id", "")) == car_id:
			idx = i
			break
	if idx < 0:
		return false
	var m: Dictionary = _man(s, step_id)
	var zone_id := String(m.get("zone_id", ""))
	var level: Dictionary = s.bundle.get("level", {})
	var before: Array = (level.get("zones", []) as Array).duplicate(true)
	var ok := false
	if zone_id.is_empty():
		ok = bool(s.drop_car_by_index(idx, true, ""))
	else:
		var car: Dictionary = s.player.cars[idx]
		var eid := String(car.get("edge_id", ""))
		var elen := float(s.graph.get_edge_length(eid)) if s.graph.edges.has(eid) else 0.0
		var zones: Array = []
		for z in before:
			if String(z.get("id", "")) != zone_id:
				zones.append((z as Dictionary).duplicate(true))
		# Only expose the part of the berth on this edge. Old saves already
		# passed the historical engine-radius check and use the car's point.
		var bounds := [maxf(0.0,car.raw_s-1.0),minf(elen,car.raw_s+1.0)]
		var limit := HANDOVER_KMH + 0.001
		if s.combat_stats.get("dispatch",{}).get("operations",false):
			var alignment: Dictionary = s.station_alignment()
			if not alignment.get("ready",false) or alignment.car != car_id or alignment.edge != eid:
				return false
			bounds = alignment.s_range
			limit = 0.00001
		zones.append({"id": zone_id, "type": "dropoff", "label": "站内交接", "edge_id": eid,
			"s_range": bounds, "max_speed_kmh": limit, "target_car_id": car_id})
		level["zones"] = zones
		ok = bool(s.drop_car_by_index(idx, true, zone_id))
		level["zones"] = before
	if not ok:
		return false
	# 正常情况基类已按 manifest 完成并保存检查点；这里只兜底（例如清单字段被改写过）。
	m = _man(s, step_id)
	if not m.is_empty() and not bool(m.get("done", false)):
		m["done"] = true
		s._emit("MANIFEST_STEP_DONE", {"manifest_id": step_id})
		s.save_checkpoint("salt_%s" % step_id)
	return true


static func _ensure_guard_gun(s, car: Dictionary) -> void:
	var has_gun := false
	for t in car.get("turrets", []):
		if t is Dictionary and String(t.get("turret_id", "")) == GUARD_GUN:
			has_gun = true
			break
	if has_gun or not s.bundle.get("turrets", {}).has(GUARD_GUN):
		return
	var gun: Dictionary = s._make_turret(GUARD_GUN, 0, 0.0)
	gun["builtin"] = true
	if not (car.get("turrets") is Array):
		car["turrets"] = []
	car["turrets"].append(gun)


static func _handover_attach_guard(s) -> bool:
	var car: Dictionary = s.player.get_car_by_instance(GUARD_CAR)
	var already_on := not car.is_empty()
	if not already_on:
		for si in range(s.static_consists.size() - 1, -1, -1):
			var sc = s.static_consists[si]
			var ci := -1
			for k in range(sc.cars.size()):
				if String(sc.cars[k].get("instance_id", "")) == GUARD_CAR:
					ci = k
					break
			if ci >= 0:
				car = sc.cars[ci]
				sc.cars.remove_at(ci)
				if sc.cars.is_empty():
					s.static_consists.remove_at(si)
				break
	if car.is_empty():
		if not s.bundle.get("wagons", {}).has(GUARD_WAGON):
			return false
		car = s._make_wagon_instance(GUARD_WAGON, GUARD_CAR, [])
	elif not already_on and String(car.get("catalog_id", "")) != GUARD_WAGON and s.bundle.get("wagons", {}).has(GUARD_WAGON):
		# 站内等着的只是占位车：接挂时一律换成带机枪的YZ25W 押运客车。
		car = s._make_wagon_instance(GUARD_WAGON, GUARD_CAR, [])
	_ensure_guard_gun(s, car)
	if not already_on:
		var mass_before: float = float(s.train_mass_t())
		car["mission_target"] = true
		s.player.cars.append(car)
		# 静止车辆并入：保留动量口径（质量增加、速度按比例变化），再重算姿态与占岔锁。
		s._coupled_mass(mass_before)
		s.player._ensure_rear_coverage(s.graph)
		s.player.refresh_poses(s.graph)
		s._refresh_equipment()
		s._update_switch_locks()
	var m: Dictionary = _man(s, GUARD_STEP)
	if not m.is_empty() and not bool(m.get("done", false)):
		m["done"] = true
		s._emit("MANIFEST_STEP_DONE", {"manifest_id": GUARD_STEP})
	if not already_on:
		s._emit("CAR_COUPLED", {"car_instance_id": GUARD_CAR, "at_front": false,
			"overloaded": bool(s.is_overloaded()), "salt_handover": true})
	s.save_checkpoint("salt_guard06")
	return true
