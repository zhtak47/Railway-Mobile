extends RefCounted

# Only a newly dispatched valley run carries this ledger. Old runs and the
# eight campaign stories keep their original stop and achievement rules.
const PASSENGER := "car_pax_01"
const OIL := "car_oil_01"
const CLEAN_BONUS := 360
# A gentle roll-back after a tiny overshoot is better than forcing emergency
# braking on a low-speed arrival. 22 km/h is the existing coupling notch.
const LOW_SPEED_KMH := 22.0
# The closed-form stop lands 0.01-0.08 u short of the 60 Hz position at the
# far line. Reserve a quarter unit so "停入区" is true after that last tick.
const STOP_MARGIN_U := 0.25


static func begin(s) -> void:
	for zone: Dictionary in s.bundle.level.zones:
		if zone.id == "z_pax_drop":
			s.combat_stats.operations = {"start":zone.s_range[0], "end":zone.s_range[1],
				"edge":zone.edge_id, "bonus":0}
			return


static func ready(s) -> bool:
	if not s.combat_stats.has("operations") or s.manifest_state[0].done:
		return false
	var car: Dictionary = s.player.get_car_by_instance(PASSENGER)
	return not car.is_empty() and s._can_drop_car(car, "z_pax_drop")


static func passenger_action(s) -> Dictionary:
	var car: Dictionary = s.player.get_car_by_instance(PASSENGER)
	if not ready(s):
		s._emit("GRAND_NOTICE", {"message":hint(s, 0)})
		return {"ok":false, "reason":"PASSENGER_POSITION"}
	var ok: bool = s.drop_car_by_index(s.player.cars.find(car), true, "z_pax_drop")
	return {"ok":ok, "reason":"" if ok else "PASSENGER_POSITION"}


static func guard_platform(s) -> void:
	if s.manifest_state[0].done:
		return
	var op: Dictionary = s.combat_stats.operations
	var car: Dictionary = s.player.get_car_by_instance(PASSENGER)
	if car.get("edge_id","") != op.edge:
		return
	var x: float = car.raw_s
	# Allow manual spotting from either end. The guard only catches a missed
	# stop before the player would have to reverse across another turnout.
	if x >= op.start and x <= op.end:
		op.erase("overrun")
	if not op.has("overrun") and (x > op.end + 100.0 and s.player.speed_kmh > 0.0 or x < op.start - 100.0 and s.player.speed_kmh < 0.0 and x > op.start - 1200.0):
		op.overrun = true
		s.apply_command({"action":"brake"})
		s._emit("GRAND_NOTICE", {"message":"已越过客站，保护制动。反向低速移回标线，停稳按 E。", "bell":true})


static func oil_loaded(s, speed: float) -> void:
	var op: Dictionary = s.combat_stats.operations
	op.coupled = absf(speed)
	op.support_note = s.GrandJobs.oil_support(s)


static func sign(s, speed: float) -> void:
	var op: Dictionary = s.combat_stats.operations
	var oil: Dictionary = s.player.get_car_by_instance(OIL)
	if op.get("coupled", INF) <= 22.0 and speed <= 22.0 and not oil.is_empty() and oil.hp >= oil.max_hp * 0.75 and op.bonus == 0:
		op.bonus = CLEAN_BONUS
		s.skill_cash(CLEAN_BONUS)


static func hint(s, stage: int) -> String:
	var op: Dictionary = s.combat_stats.operations
	if stage == 0:
		var car: Dictionary = s.player.get_car_by_instance(PASSENGER)
		var loco: Dictionary = s.player.find_loco()
		if car.is_empty():
			return "客车不在列 · 无法交客"
		if car.get("hp", 0.0) <= 0.0:
			return "客车已损毁 · 无法交客"
		if car.get("edge_id","") != op.edge:
			if loco.get("edge_id", "") == "e_west_outer":
				return "走错股道 · 退清岔口改走 D 站"
			if loco.get("edge_id", "") == "e_west_neck":
				return "退回岔口 · 改走 D 站"
			if loco.get("edge_id", "") == op.edge:
				return "客车还没进 D 站股道"
			return "开往 D 站"
		return String(_platform_plan(s, car, op).hint)

	if stage == 1:
		var tip: Dictionary = s.player.get_front_bumper_loc(s.graph)
		if tip.edge_id in ["e_yard_t1","e_yard_t3"]:
			return "错股 · 退清后 Q 换岔"
		if tip.edge_id in ["e_yard_entry","e_yard_lead_2","e_yard_t2"]:
			var oil := _find_oil(s)
			if oil.is_empty() or oil.hp <= 0.0:
				return "油罐不在库 · 无法接挂"
			if _clean_bonus_possible(s, oil):
				if absf(s.player.speed_kmh) > 22.0:
					return "接挂 ≤%d · 稳罐 ≤22" % s.couple_max_kmh
				return "二道 ≤22 · 争取稳罐奖"
			return "二道缓挂 · 接油 ≤%d" % s.couple_max_kmh
		return "油库二道 · 接挂 ≤%d" % s.couple_max_kmh
	if stage == 2:
		if s.buffer_retry_needed:
			return "退离止挡 %d u 再靠" % ceili(s.retreat_remaining())
		if s.return_switch != "":
			return "退出油库 · 清岔按 Q"
		var oil: Dictionary = s.player.get_car_by_instance(OIL)
		if _clean_bonus_possible(s, oil):
			return "三峰 <50 · ≤22 奖 $360"
		return "油罐到三峰 · 低于 50"
	return "全程签收"


# A short, action-bearing label for the coach. It comes from the same plan as
# the D order line so the two never offer different next actions.
static func car_tag(s) -> String:
	return String(coach_plan(s).get("tag",""))


static func coach_plan(s) -> Dictionary:
	if not s.combat_stats.has("operations") or s.manifest_state[0].done:
		return {}
	var op: Dictionary = s.combat_stats.operations
	var car: Dictionary = s.player.get_car_by_instance(PASSENGER)
	if car.is_empty() or car.get("edge_id","") != op.edge:
		return {}
	if float(car.get("hp", 0.0)) <= 0.0:
		return {"tag":"客车已损毁"}
	return _platform_plan(s, car, op)


# Use the same stopping_distance_u as Drive.step for both choices. In travel
# coordinates (z) an approaching train always moves toward the zone; this
# keeps reverse approaches, both entries and both correction directions exact.
static func _platform_plan(s, car: Dictionary, op: Dictionary) -> Dictionary:
	var x: float = float(car.raw_s)
	var start: float = float(op.start)
	var end: float = float(op.end)
	var speed: float = float(s.player.speed_kmh)
	var target: float = float(s.player.target_speed_kmh)
	var inside: bool = x >= start and x <= end
	if is_zero_approx(speed):
		if inside:
			if ready(s):
				return {"hint":"E 交客", "tag":""}
			if not is_zero_approx(target):
				return {"hint":"客车入区 · 回零档", "tag":"回零档"}
			return {"hint":"客车入区 · 暂不可交", "tag":""}
		var delta: float = clampf(x, start, end) - x
		var word: String = _move_word(int(car.get("dir", 1)), delta)
		var text: String = "%s %d u 入区" % [word, ceili(absf(delta))]
		if bool(op.get("overrun", false)):
			return {"hint":"越站 · " + text, "tag":"越站"}
		return {"hint":text, "tag":""}
	var travel: float = signf(speed) * int(car.get("dir", 1))
	var entry: float = start if travel > 0.0 else end
	var far: float = end if travel > 0.0 else start
	var z: float = travel * x
	var z_entry: float = travel * entry
	var z_far: float = travel * far
	var svc_x: float = x + travel * float(s.stopping_distance_u(false))
	var em_x: float = x + travel * float(s.stopping_distance_u(true))
	var z_svc: float = travel * svc_x
	var z_em: float = travel * em_x
	var word: String = _move_word(int(car.get("dir", 1)), -travel)
	var text: String = ""
	var tag: String = ""
	var urgent: bool = s.emergency_braking
	if s.emergency_braking:
		if z_em >= z_entry and z_em <= z_far:
			text = "急停中 · 预计入区"
			tag = "急停中"
		elif z_em > z_far:
			text = "急停越站 · 停后%s %d u" % [word, ceili(z_em - z_far)]
			tag = "急停越站"
		else:
			text = "急停中 · 停区前 %d u" % ceili(z_entry - z_em)
			tag = "急停中"
	else:
		# At high speed a last-instant switch to Space gives the driver less
		# than half a second. Leave a second while both stops are still viable.
		var runway := absf(speed)*float(s.units_per_kmh)
		var driving := not is_zero_approx(target) or bool(s.coasting)
		var fast := runway > (end-start)*0.4
		if fast and driving and z_svc+runway > z_far and z_em >= z_entry+STOP_MARGIN_U and z_em <= z_far:
			urgent = true
			text = "空格急停"
			tag = "急停"
		elif z_svc >= z_entry and z_svc <= z_far:
			if z_svc > z_far - STOP_MARGIN_U:
				if is_zero_approx(target) and not s.coasting:
					text = "制动 · 贴线"
					tag = "制动中"
				else:
					text = "回零 · 贴线"
					tag = "回零"
			elif is_zero_approx(target) and not s.coasting:
				if inside:
					text = "客车入区 · 等停稳"
					tag = "等停稳"
				else:
					text = "回零制动 · 停入区"
					tag = "制动中"
			else:
				if inside:
					text = "客车入区 · 回零档"
					tag = "回零档"
				else:
					text = "回零 · 停入区"
					tag = "回零"
		elif z_svc < z_entry:
			if is_zero_approx(target) or s.coasting:
				text = "回零停区前 %d u" % ceili(z_entry - z_svc)
				tag = "制动中" if not s.coasting else ""
			else:
				text = "%s · 距入区 %d u" % [_move_word(int(car.get("dir", 1)), travel), ceili(z_entry - z)]
				tag = ""
		else:
			var svc_over: int = ceili(z_svc - z_far)
			var slow: bool = absf(speed) <= LOW_SPEED_KMH
			if not slow and z_em >= z_entry and z_em <= z_far:
				urgent = true
				if inside:
					text = "客车入区 · 空格急停"
				else:
					text = "空格急停"
				tag = "急停"
			elif not slow and z_em > z_far:
				urgent = true
				if z > z_far:
					text = "越站 · 急停后%s %d u" % [word, ceili(z_em - z_far)]
					tag = "越站"
				else:
					text = "空格急停 · 停后%s %d u" % [word, ceili(z_em - z_far)]
					tag = "急停越站"
			elif not slow and z_em < z_entry:
				text = "回零减速 · 准备急停"
				tag = "回零"
			elif z > z_far:
				if is_zero_approx(target) and not s.coasting:
					text = "越站 · 停稳后%s %d u" % [word, svc_over]
				else:
					text = "越站 · 回零后%s %d u" % [word, svc_over]
				tag = "越站"
			else:
				text = "回零越站 · 停后%s %d u" % [word, svc_over]
				tag = "越站"
	if s.coasting and not s.emergency_braking:
		text = "惰行 " + text
		tag = "惰行 · " + tag if not tag.is_empty() else ""
	return {"hint":text, "tag":tag, "urgent":urgent}


static func _move_word(dir: int, toward: float) -> String:
	return "前移" if toward * float(dir) > 0.0 else "倒回"


static func _find_oil(s) -> Dictionary:
	var oil: Dictionary = s.player.get_car_by_instance(OIL)
	if not oil.is_empty():
		return oil
	for parked in s.static_consists:
		oil = parked.get_car_by_instance(OIL)
		if not oil.is_empty():
			return oil
	return {}


static func _clean_bonus_possible(s, oil: Dictionary) -> bool:
	var op: Dictionary = s.combat_stats.operations
	if op.get("bonus", 0) != 0 or oil.is_empty() or oil.hp < oil.max_hp * 0.75:
		return false
	if not s.manifest_state[1].done:
		return true
	return op.has("coupled") and float(op.coupled) <= 22.0
