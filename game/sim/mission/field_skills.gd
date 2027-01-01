extends RefCounted

# The complete running state is part of the mission checkpoint. Store IDs, not
# references to cars or enemies which are recreated on every retry.
const Air := preload("res://sim/mission/air_delivery.gd")
const SCAN := 0.25
const BEARINGS := ["东", "东南", "南", "西南", "西", "西北", "北", "东北"]


static func begin(sim) -> void:
	var enabled := false
	for id: String in sim.skill_ids:
		if id.begins_with("S") or id.begins_with("T"):
			enabled = true
			break
	if not enabled:
		return
	var st := {"check":0.0, "used":{}, "salvage":[], "tools":[], "damage":[],
		"dispatches":[], "energy":[], "burn":0.0, "contacts":{}}
	sim.skill_state.ST = st
	var roles := {}
	var reinforced := 0
	for i in sim.player.cars.size():
		var car: Dictionary = sim.player.cars[i]
		if car.kind == "loco" or car.hp <= 0:
			continue
		roles[car.role] = true
		if sim.has_skill("T02") and car.role != "bounty":
			for near: Dictionary in _neighbors(sim, i):
				if near.role == "armor":
					car.max_hp += 20.0
					car.hp += 20.0
					reinforced += 1
					break
	if reinforced:
		sim.skill_note("T02", "已加固 %d 辆" % reinforced)
	st.mixed = sim.has_skill("T15") and roles.size() >= 3


static func _neighbors(sim, index: int) -> Array:
	var live := []
	for n in [index - 1, index + 1]:
		if n >= 0 and n < sim.player.cars.size() and sim.player.cars[n].hp > 0:
			live.append(sim.player.cars[n])
	return live


static func _weakest(sim) -> Dictionary:
	var best := {}
	var fraction := 1.0
	for car: Dictionary in sim.player.cars:
		if car.hp > 0 and car.hp / car.max_hp < fraction:
			fraction = car.hp / car.max_hp
			best = car
	return best


static func _repair(sim, car: Dictionary, amount: float) -> float:
	if car.is_empty() or car.hp <= 0:
		return 0.0
	var restored := clampf(car.max_hp - car.hp, 0.0, amount)
	car.hp += restored
	sim.combat_stats.bonus_repaired += restored
	return restored


static func _voucher(sim, id: String) -> void:
	sim.skill_note(id, "整备券 +1" if sim.grant_voucher() else "已有整备券")


static func _rescue(sim, st: Dictionary) -> void:
	if sim.has_skill("S02") and not st.used.has("S02") and sim.fuel_pct <= 0 and sim.cash < sim.field_repair_cost():
		st.used.S02 = true
		sim.fuel_pct = 18.0
		sim.skill_note("S02", "应急能源 +18%")


static func _station(sim, st: Dictionary, station: String) -> void:
	if st.used.has(station):
		return
	st.used[station] = true
	if station == "D" and sim.has_skill("S04"):
		st.reserve = true
		sim.skill_note("S04", "补给已装车")
	if sim.has_skill("T11"):
		var budget := 25.0
		for car: Dictionary in sim.player.cars:
			if car.role in ["mission_cargo", "mission_passenger"]:
				budget -= _repair(sim, car, budget)
		budget -= _repair(sim, sim.player.find_loco(), budget)
		if budget < 25.0:
			sim.skill_note("T11", "%s 站修复 %d" % [station, roundi(25.0 - budget)])


# Changes to price take effect only after AirDelivery commits the real order.
# This keeps the original double quote, escrow and abort checks intact.
static func _delivered(sim, st: Dictionary, e: Dictionary) -> void:
	var order: Dictionary = sim.air_order
	if order.get("id","") != e.car_instance_id or order.get("stage","") != "outbound":
		return
	var price := maxi(0, int(order.cost))
	if sim.has_skill("S05") and order.get("escort", false):
		var rebate := floori(price * 0.5)
		sim.skill_cash(rebate)
		sim.skill_note("S05", "报销 $%d" % rebate)
	if sim.has_skill("S10"):
		var gained := minf(12.0, 100.0 - sim.fuel_pct)
		sim.fuel_pct += gained
		st.carry = float(st.get("carry",0.0)) + 12.0 - gained
		sim.skill_note("S10", "补充 %.0f%%，留存 %.0f%%" % [gained, st.carry])
	if sim.has_skill("S12") and not st.used.has("S12"):
		st.used.S12 = true
		_voucher(sim, "S12")
	if st.get("refund", false):
		st.erase("refund")
		var rebate := floori(price / 3.0)
		sim.skill_cash(rebate)
		sim.skill_note("S13", "返还 $%d" % rebate)
	e.cash = sim.cash
	if sim.has_skill("S14"):
		st.tools.append({"pos":sim.player.cars.back().pos, "expires":sim.sim_time + 20.0})
		sim.skill_note("S14", "落点停车 2 秒领取")
	if sim.has_skill("S15"):
		var queue := []
		for car: Dictionary in sim.player.cars:
			queue.append(car.instance_id)
		st.dispatches.append({"cars":queue, "next":sim.sim_time + 0.75})
		sim.skill_note("S15", "随车巡检开始")


static func _car_hit(sim, st: Dictionary, e: Dictionary) -> void:
	if sim.has_skill("T01"):
		st.damage.append({"id":e.car_instance_id, "loss":e.damage, "expires":sim.sim_time + 8.0})
	var car: Dictionary = sim.player.get_car_by_instance(e.car_instance_id)
	if car.is_empty() or car.hp <= 0:
		return
	if sim.has_skill("T15") and st.mixed:
		var damaged := 0
		for other: Dictionary in sim.player.cars:
			if other.hp > 0 and other.hp < other.max_hp:
				damaged += 1
		if damaged >= 3:
			st.mixed = false
			_voucher(sim, "T15")
	if car.hp > car.max_hp * 0.5:
		return
	var i: int = sim.player.cars.find(car)
	if sim.has_skill("T03") and car.role == "combat":
		for near: Dictionary in _neighbors(sim, i):
			if near.role != "combat":
				continue
			var pair := [car.instance_id, near.instance_id]
			pair.sort()
			var key := "|".join(pair)
			if not st.used.has(key):
				st.used[key] = true
				_repair(sim, car, 25.0)
				sim.skill_note("T03", "邻车备件 +25")
				break
	if sim.has_skill("T04") and car.role == "mission_passenger" and not st.used.has("T04"):
		st.used.T04 = true
		st.pax = {"id":car.instance_id, "remaining":8, "next":sim.sim_time + 1.0}
		sim.skill_note("T04", "客车抢修 8 秒")
	if sim.has_skill("T14") and car.role in ["support", "special"] and car.hp <= car.max_hp * 0.3:
		if not st.used.has(car.instance_id) and not _neighbors(sim, i).is_empty():
			st.used[car.instance_id] = true
			_repair(sim, car, 15.0)
			sim.skill_note("T14", "设备抢修 +15")


static func on_event(sim, e: Dictionary) -> void:
	if not sim.skill_state.has("ST"):
		return
	var st: Dictionary = sim.skill_state.ST
	match e.type:
		"ENERGY_LOW":
			if sim.has_skill("S01") and not st.used.has("S01") and sim.fuel_pct < 35.0:
				st.used.S01 = true
				sim.fuel_pct = 35.0
				sim.skill_note("S01", "能源恢复至 35%")
			if st.get("carry",0.0) > 0:
				var gain := minf(st.carry, 100.0 - sim.fuel_pct)
				st.carry -= gain
				sim.fuel_pct += gain
				sim.skill_note("S10", "启用储备 +%.0f%%" % gain)
		"ENERGY_EMPTY":
			_rescue(sim, st)
		"FIELD_ORDER_CANCELLED":
			if sim.has_skill("S08") and e.reason in ["TOO_FAST","UNSAFE_TRACK","NO_TRACK_ROOM","TAIL_CHANGED"]:
				st.reflight = true
			st.erase("report_until")
			st.erase("report")
		"FIELD_REPAIRED":
			if sim.has_skill("S13") and e.get("cost",0) > 0 and not st.used.has("S13"):
				st.used.S13 = true
				st.refund = true
				sim.skill_note("S13", "下次接车返还三分之一")
		"CAR_COUPLED":
			if e.get("field_purchase",false):
				_delivered(sim, st, e)
			elif e.car_instance_id == "car_oil_01":
				_station(sim, st, "P")
		"CAR_DROPPED":
			if e.zone_id == "z_pax_drop":
				_station(sim, st, "D")
		"ESCORT_RETURNED":
			if sim.has_skill("S06"):
				var gain := _repair(sim, _weakest(sim), 40.0)
				sim.skill_note("S06", "备件修复 %d" % roundi(gain))
		"PLAYER_CAR_HIT":
			st.combat_until = sim.sim_time + 12.0
			_car_hit(sim, st, e)
		"ENEMY_KILLED":
			if sim.has_skill("T05") and e.domain == "ground":
				st.salvage.append({"pos":e.pos, "expires":sim.sim_time + 20.0})
		"WEAPON_FIRED":
			if sim.has_skill("T09") and e.side == "enemy" and sim.is_visible(e.pos):
				st.combat_until = sim.sim_time + 12.0
		"SWITCH_THROWN":
			if sim.has_skill("T13"):
				st.switch_id = e.node_id
				st.switch_until = sim.sim_time + 5.0
				_branches(sim, st, sim.visible_enemies() if sim.has_skill("T12") else [])


static func _near_car(sim, point: Vector2, radius: float) -> bool:
	for car: Dictionary in sim.player.cars:
		if car.hp > 0 and point.distance_squared_to(car.pos) <= radius * radius:
			return true
	return false


static func _collect(sim, st: Dictionary) -> void:
	for i in range(st.salvage.size() - 1, -1, -1):
		var item: Dictionary = st.salvage[i]
		if item.expires <= sim.sim_time:
			st.salvage.remove_at(i)
		elif _near_car(sim, item.pos, 165.0):
			var gain := _repair(sim, _weakest(sim), 12.0)
			if gain > 0:
				st.salvage.remove_at(i)
				sim.skill_note("T05", "回收修复 %d" % roundi(gain))
	for i in range(st.tools.size() - 1, -1, -1):
		var box: Dictionary = st.tools[i]
		if box.expires <= sim.sim_time:
			st.tools.remove_at(i)
		elif not is_zero_approx(sim.player.speed_kmh) or not _near_car(sim, box.pos, 100.0):
			box.erase("ready")
		elif sim.sim_time + 1e-6 >= float(box.get_or_add("ready", sim.sim_time + 2.0)):
			var total := 0.0
			for car: Dictionary in sim.player.cars:
				total += _repair(sim, car, 12.0)
			if total > 0:
				st.tools.remove_at(i)
				sim.skill_note("S14", "工具包修复 %d" % roundi(total))


static func _workshop(sim, st: Dictionary) -> void:
	if not is_zero_approx(sim.player.speed_kmh):
		st.erase("work")
		st.erase("stopped")
		return
	var now: float = sim.sim_time
	if st.has("work"):
		if now + 1e-6 >= st.work.next:
			_repair(sim, _weakest(sim), 3.0)
			st.work.next += 1.0
			st.work.remaining -= 1
			if st.work.remaining == 0:
				st.erase("work")
		return
	if now < float(st.get("work_cooldown",0.0)) or now > float(st.get("combat_until",-1.0)):
		st.erase("stopped")
		return
	if now - float(st.get_or_add("stopped",now)) >= 3.0 - 1e-6 and not _weakest(sim).is_empty():
		st.work = {"next":now + 1.0, "remaining":12}
		st.work_cooldown = now + 60.0
		st.erase("stopped")
		sim.skill_note("T09", "工班就位，起步收工")


static func _maintenance(sim, st: Dictionary) -> void:
	var now: float = sim.sim_time
	if st.has("pax") and now + 1e-6 >= st.pax.next:
		var passenger: Dictionary = sim.player.get_car_by_instance(st.pax.id)
		_repair(sim, passenger, 4.0)
		st.pax.next += 1.0
		st.pax.remaining -= 1
		if st.pax.remaining == 0 or passenger.is_empty():
			st.erase("pax")
	for i in range(st.dispatches.size() - 1, -1, -1):
		var job: Dictionary = st.dispatches[i]
		if now + 1e-6 >= job.next:
			job.current = job.cars.pop_back()
			_repair(sim, sim.player.get_car_by_instance(job.current), 5.0)
			job.next += 0.75
			if job.cars.is_empty():
				st.dispatches.remove_at(i)


static func _bearing(delta: Vector2) -> String:
	return BEARINGS[posmod(roundi(delta.angle() / (PI * 0.25)),8)]


static func _contact_distance(sim, pos: Vector2) -> float:
	var closest := INF
	for car: Dictionary in sim.player.cars:
		if car.hp > 0:
			closest = minf(closest, pos.distance_squared_to(car.pos))
	return sqrt(closest)


# Observations are kept only while a unit is visible. An aircrew report never
# inserts distant contacts into the simulation's visibility or targeting lists.
static func _observe(sim, st: Dictionary, visible: Array) -> void:
	var current := {}
	var closest := INF
	st.erase("air")
	var loco: Vector2 = sim.player.find_loco().pos
	for en: Dictionary in visible:
		if en.move_speed <= 0:
			continue
		var old: Dictionary = st.contacts.get(en.id, {})
		var pos: Vector2 = en.pos
		var distance := _contact_distance(sim, pos)
		var closing := (float(old.get("range",distance)) - distance) / maxf(SCAN, sim.sim_time - float(old.get("time",0.0)))
		var track := {"pos":pos, "time":sim.sim_time, "range":distance}
		if sim.has_skill("T06"):
			var trail: PackedVector2Array = old.get("trail", PackedVector2Array())
			trail.append(pos)
			if trail.size() > 17:
				trail.remove_at(0)
			track.trail = trail
		if sim.has_skill("T07") and en.domain == "air" and distance < closest:
			closest = distance
			var trend := "接近" if closing > 1.0 else ("远离" if closing < -1.0 else "平行")
			st.air = "空情  %s  %.0fu  %s" % [_bearing(pos - loco), distance, trend]
		if sim.has_skill("T10") and en.domain == "ground" and closing > 1.0 and distance - closing * 3.0 <= 160.0:
			track.approach = maxf(0.0,(distance - 160.0) / closing)
			track.bearing = _bearing(pos - loco)
		current[en.id] = track
	st.contacts = current


static func _flight(sim, st: Dictionary) -> void:
	var order: Dictionary = sim.air_order
	if sim.has_skill("S09") and not order.is_empty() and order.stage != "outbound":
		var room := Air.can_attach(sim)
		var margin := Air.SPEED_LIMIT - absf(sim.player.speed_kmh)
		var remaining := maxf(0.0, Air.hold_time(order) - order.held)
		st.guide = "%s  %s%.1f km/h  余 %.1fs" % ["车尾净空" if room else "车尾受限",
			"限速余量 " if margin >= 0.0 else "超速 ", absf(margin), remaining]
	else:
		st.erase("guide")
	if float(st.get("report_until",-1.0)) <= sim.sim_time:
		st.erase("report")
		return
	var sectors := {}
	var loco: Vector2 = sim.player.find_loco().pos
	for en: Dictionary in sim.active_enemies:
		if not en.alive or en.has("watch_delay") or en.domain == "facility":
			continue
		var delta: Vector2 = en.pos - loco
		if delta.length_squared() > 1800.0 * 1800.0 or sim.is_visible(en.pos):
			continue
		var bearing := _bearing(delta)
		sectors[bearing] = int(sectors.get(bearing,0)) + 1
	var lines := PackedStringArray()
	for bearing: String in sectors:
		lines.append("%s%d" % [bearing, sectors[bearing]])
	st.report = "机组  " + ("外围暂无动静" if lines.is_empty() else "  ".join(lines))


# Read-only route preview. Never apply trailing-point changes on a projection.
static func _reverse(sim, st: Dictionary) -> void:
	st.erase("reverse")
	if sim.get_active_travel_sign() >= 0:
		return
	var tip: Dictionary = sim.player.get_rear_bumper_loc(sim.graph)
	var stop: Dictionary = sim.player.stop_ahead(sim.graph, -1)
	var dist: float = stop.get("distance", INF)
	var label := "止挡"
	for parked: SimConsist in sim.static_consists:
		for end: Dictionary in [parked.get_front_bumper_loc(sim.graph),parked.get_rear_bumper_loc(sim.graph)]:
			var gap: float = sim.player.distance_ahead(sim.graph, -1, end.edge_id, end.raw_s, dist)
			if gap < dist:
				dist = gap
				label = "停放车"
	var points := PackedVector2Array([tip.pos])
	var remaining := minf(dist, 640.0)
	var edge: String = tip.edge_id
	var direction: int = -tip.dir
	var s: float = tip.raw_s
	for step in 48:
		if remaining <= 1e-6:
			break
		var length: float = sim.graph.get_edge_length(edge)
		var advance := minf(24.0, minf(remaining, length - s if direction > 0 else s))
		s += advance * direction
		remaining -= advance
		points.append(sim.graph.sample_raw_edge(edge, s).pos)
		if (direction > 0 and s >= length - 1e-6) or (direction < 0 and s <= 1e-6):
			var junction: String = sim.graph.get_exit_node(edge, direction)
			var next: Dictionary = sim.graph.step_across_node(junction, edge, false)
			if next.blocked:
				break
			edge = next.edge_id
			direction = next.dir
			s = 0.0 if direction > 0 else sim.graph.get_edge_length(edge)
	st.reverse = {"line":points, "label":"倒行  %s %.0fu" % [label, dist] if is_finite(dist) else "倒行  环线"}


static func _branches(sim, st: Dictionary, visible: Array) -> void:
	var id: String = st.switch_id if st.get("switch_until",-1.0) > sim.sim_time else sim.find_nearest_unlocked_or_ahead_junction()
	st.erase("junction")
	if id.is_empty() or not sim.graph.nodes.has(id):
		return
	var node: Dictionary = sim.graph.nodes[id]
	var report := {"pos":node.pos, "lines":[], "locked":node.locked_by != "", "selected":int(node.switch_index)}
	for branch: String in node.branches:
		var direction := 1 if sim.graph.edges[branch].from == id else -1
		var reach := minf(600.0, sim.graph.get_edge_length(branch))
		var points := PackedVector2Array()
		for n in 13:
			points.append(sim.graph.sample_directed(branch, reach * n / 12.0, direction).pos)
		var line := {"points":points, "parked":0, "units":0}
		if sim.has_skill("T12"):
			for parked: SimConsist in sim.static_consists:
				for car in parked.cars:
					if car.edge_id == branch:
						line.parked += 1
		report.lines.append(line)
	if sim.has_skill("T12"):
		# Assign each sighting to the nearest branch, never count a unit twice.
		for en: Dictionary in visible:
			var best := 175.0 * 175.0
			var lane := -1
			var pos: Vector2 = en.pos
			if pos.distance_squared_to(node.pos) > 780.0 * 780.0:
				continue
			for i in report.lines.size():
				for p: Vector2 in report.lines[i].points:
					var ds := pos.distance_squared_to(p)
					if ds < best:
						best = ds
						lane = i
			if lane >= 0:
				report.lines[lane].units += 1
	st.junction = report


static func tick(sim, dt: float) -> void:
	if not sim.skill_state.has("ST"):
		return
	var st: Dictionary = sim.skill_state.ST
	if st.get("reserve",false) and sim.fuel_pct <= 50.0:
		sim.fuel_pct += 25.0
		st.erase("reserve")
		sim.skill_note("S04", "备用能源 +25%")
	# An outstanding order can settle after the first ENERGY_EMPTY event.
	if sim.fuel_pct <= 0:
		_rescue(sim, st)
	if sim.has_skill("S03"):
		st.burn += sim.burn_per_sec * dt
	if sim.has_skill("T09"):
		_workshop(sim, st)
	if not st.tools.is_empty() or not st.salvage.is_empty():
		_collect(sim, st)
	if st.has("pax") or not st.dispatches.is_empty():
		_maintenance(sim, st)
	if sim.sim_time + 1e-6 < st.check:
		return
	st.check = sim.sim_time + SCAN
	if sim.has_skill("S03"):
		st.energy.append(Vector2(sim.sim_time,st.burn))
		if st.energy.size() > 41:
			st.energy.pop_front()
		var first: Vector2 = st.energy.front()
		var span: float = sim.sim_time - first.x
		var usage: float = st.burn - first.y
		st.eta = sim.fuel_pct * span / usage if usage > 0.001 and span >= 0.75 else -1.0
	while not st.damage.is_empty() and st.damage.front().expires <= sim.sim_time:
		st.damage.pop_front()
	if sim.has_skill("S09") or sim.has_skill("S11"):
		_flight(sim, st)
	var observe: bool = sim.has_skill("T06") or sim.has_skill("T07") or sim.has_skill("T10")
	var visible: Array = sim.visible_enemies() if observe or sim.has_skill("T12") else []
	if observe:
		_observe(sim, st, visible)
	if sim.has_skill("T08"):
		_reverse(sim, st)
	if sim.has_skill("T12") or sim.has_skill("T13"):
		_branches(sim, st, visible)
