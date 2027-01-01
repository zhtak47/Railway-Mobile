extends RefCounted

# State belongs to the departure's frozen loadout. The live level is only a
# drawing/collection index and must be rebuilt when a checkpoint supersedes it.
const PARTNERS := {"timber":"relay", "survey":"steel", "reed":"grain", "pilot":"airmail"}
const Weather := preload("res://sim/mission/route_weather.gd")
const WATCH_RADIUS := 850.0
const PUMP_RADIUS := 260.0
const WORK_ZONE := 300.0


static func begin(sim) -> void:
	if sim.has_skill("E12") and sim.graph.edges.has("e_yard_t3"):
		var lane := "e_yard_t3"
		_reserve(sim, "E12", "油库 3 道", lane, sim.graph.get_edge_length(lane) - 175.0, 280, 18)
	if not sim.bundle.level.get("grand", false):
		return
	for id: String in sim.skill_ids:
		if id in ["B04","E07","E11","E14","E15"]:
			sim.skill_state.E_sites = true
		if id in ["E04","E08","E09","E10"]:
			sim.skill_state.E_spans = true
		if id in ["E01","E02","E03","E05","E06"]:
			sim.skill_state.E_sky = true


static func restore(sim) -> void:
	var bonuses: Array = sim.bundle.level.get("bonuses", [])
	for i in range(bonuses.size() - 1, -1, -1):
		if bonuses[i].has("map_skill"):
			bonuses.remove_at(i)
	for item: Dictionary in sim.skill_state.get("E_reservations", {}).values():
		bonuses.append(item)


static func _reserve(sim, id: String, label: String, edge: String, s: float, cash: int, fuel: int) -> void:
	var stock: Dictionary = sim.skill_state.get_or_add("E_reservations", {})
	if stock.has(id) or not sim.graph.edges.has(edge):
		return
	var item := {"id":"route_" + id, "map_skill":id, "label":label, "edge_id":edge,
		"s":clampf(s, 60.0, sim.graph.get_edge_length(edge) - 60.0), "kind":"cash", "amount":cash, "fuel":fuel}
	stock[id] = item
	sim.bundle.level.bonuses.append(item)
	sim.skill_note(id, label + "已备")


static func _at_site(sim, id: String, dest: String, cash: int, fuel: int, offset := 0.0) -> void:
	for site: Dictionary in sim.bundle.level.landmarks:
		if site.id == dest:
			_reserve(sim, id, site.label, site.edge_id, site.s + offset, cash, fuel)
			return


static func _valid(car: Dictionary) -> bool:
	return not car.is_empty() and car.role == "bounty" and car.hp > 0 and not car.get("bounty_abandoned", false)


# Quotes are also requested while hovering in the HUD. Never issue payments,
# mark skills as used or modify order history from here.
static func quote(sim, receipt: Dictionary) -> void:
	if receipt.bounty_count == 0:
		return
	var prices: Dictionary = sim.skill_state.get("B08", {})
	var kinds := {}
	var eligible: Array[Dictionary] = []
	var awards := {}
	var cars: Array = sim.player.cars
	for row: Dictionary in receipt.orders:
		if row.role != "bounty" or row.status not in ["intact", "damaged"]:
			continue
		eligible.append(row)
		kinds[row.catalog_id] = true
		var id: String = row.instance_id
		var paid: int = row.payout
		if sim.has_skill("B01") and paid < floori(row.reward * 0.5):
			awards.B01 = awards.get("B01", 0) + floori(row.reward * 0.5) - paid
			paid = floori(row.reward * 0.5)
		if sim.has_skill("B08") and prices.get(id, 0) > paid:
			awards.B08 = awards.get("B08", 0) + prices[id] - paid
			paid = prices[id]
		if sim.has_skill("B02") and row.status == "intact" and sim.combat_stats.damage_by_car.get(id, 0.0) <= 0.0:
			paid += 90
			awards.B02 = awards.get("B02", 0) + 90
		if sim.has_skill("B05"):
			var index := cars.find(sim.player.get_car_by_instance(id))
			if index > 0 and index + 1 < cars.size() and cars[index - 1].hp > 0 and cars[index + 1].hp > 0:
				paid += 75
				awards.B05 = awards.get("B05", 0) + 75
		receipt.bounty_reward += paid - row.payout
		row.payout = paid
	if sim.has_skill("B03") and kinds.size() >= 2:
		# Split the one-off award across surviving cars; the displayed integer
		# amounts must sum to exactly the transfer even on a three-car manifest.
		var share := floori(160.0 / eligible.size())
		for i in eligible.size():
			eligible[i].payout += share + int(i < 160 % eligible.size())
		receipt.bounty_reward += 160
		awards.B03 = 160
	if not awards.is_empty():
		receipt.contract_awards = awards


static func _pay(sim, id: String, amount: int) -> void:
	sim.skill_cash(amount)
	sim.skill_note(id, "+$%d" % amount)


static func on_event(sim, e: Dictionary) -> void:
	var st: Dictionary = sim.skill_state
	match e.type:
		"MANIFEST_STEP_DONE":
			_station(sim, e.manifest_id)
		"BOUNTY_LOST":
			if sim.has_skill("B06") and e.reason == "dropped" and not st.has("B06"):
				for row: Dictionary in sim.freight_quote().orders:
					if row.instance_id == e.instance_id and row.status == "dropped" and row.hp > 0:
						st.B06 = true
						_pay(sim, "B06", floori(row.reward * row.hp / row.max_hp * 0.25))
						break
			if e.instance_id in st.get("B04", []):
				st.B04 = []
				sim.skill_note("B04", "结对中止")
		"PLAYER_CAR_HIT":
			if sim.has_skill("B12") and e.damage > 0 and st.get("B12_paid", 0) < 4 and sim.sim_time > st.get("B12_until", -1.0):
				st.B12_until = sim.sim_time + 10.0
		"ENEMY_KILLED":
			_defeat(sim, e)
		"BONUS_COLLECTED":
			if sim.has_skill("E13") and e.get("overflow", 0.0) > 0.0:
				var held := float(st.get("E13", 0.0))
				st.E13 = minf(18.0, held + e.overflow)
				if st.E13 > held:
					sim.skill_note("E13", "转储 %.1f" % (st.E13 - held))
		"MISSION_WON":
			if st.get("B_closed", false):
				return
			st.B_closed = true
			for id: String in e.get("contract_awards", {}):
				sim.skill_note(id, "+$%d" % e.contract_awards[id])
			if sim.has_skill("B14") and st.get("B14", 0) >= 5:
				_pay(sim, "B14", floori(st.B14 / 5.0) * 65)
			if sim.has_skill("B15") and st.get("B15_D", false) and st.get("B15_P", false):
				_pay(sim, "B15", 180)


static func _station(sim, station: String) -> void:
	var st: Dictionary = sim.skill_state
	if station == "m_drop_pax":
		if sim.has_skill("B15"):
			st.B15 = "D"
		if not sim.bundle.level.get("grand", false):
			return
		var by_type := {}
		for car: Dictionary in sim.player.cars:
			if not _valid(car):
				continue
			if sim.has_skill("B07") and by_type.is_empty():
				_at_site(sim, "B07", "stone", 150, 0, -180.0)
			if sim.has_skill("B04") and sim.corridor_posts and not st.has("B04") and by_type.has(car.catalog_id):
				st.B04 = [by_type[car.catalog_id], car.instance_id]
				sim.threat.add("skill:B04", 12, "同型结对编组", sim.sim_time)
				sim.skill_note("B04", "威胁 +12")
			by_type[car.catalog_id] = car.instance_id
	elif station == "m_pick_oil":
		if sim.has_skill("B15"):
			st.B15 = "P"
		if sim.has_skill("B08") and not st.has("B08"):
			st.B08 = {}
			for car: Dictionary in sim.player.cars:
				if _valid(car):
					var base := int(sim.bundle.wagons[car.catalog_id].reward)
					st.B08[car.instance_id] = floori(base * minf(car.hp, car.max_hp) / float(car.max_hp))
			if not st.B08.is_empty():
				sim.skill_note("B08", "已锁定 %d 辆运费" % st.B08.size())


static func _defeat(sim, e: Dictionary) -> void:
	var st: Dictionary = sim.skill_state
	if sim.has_skill("B09") and st.get("B09_paid", 0) < 5:
		var chain := int(st.get("B09_chain", 0)) if sim.sim_time - st.get("B09_last", -INF) <= 8.0 else 0
		st.B09_last = sim.sim_time
		st.B09_chain = (chain + 1) % 3
		if st.B09_chain == 0:
			st.B09_paid = st.get("B09_paid", 0) + 1
			_pay(sim, "B09", 70)
	if sim.has_skill("B10"):
		var seen: Dictionary = st.get_or_add("B10", {})
		if seen.size() < 12 and not seen.has(e.catalog_id):
			seen[e.catalog_id] = true
			if seen.size() % 3 == 0:
				_pay(sim, "B10", 85)
	if sim.has_skill("B11") and e.domain in ["air","ground"] and not st.get("B11_paid", false):
		st["B11_" + e.domain] = true
		if st.has("B11_ground") and st.has("B11_air"):
			st.B11_paid = true
			_pay(sim, "B11", 120)
	if sim.has_skill("B12") and sim.sim_time <= st.get("B12_until", -1.0):
		st.erase("B12_until")
		st.B12_paid = st.get("B12_paid", 0) + 1
		_pay(sim, "B12", 55)
	if sim.has_skill("B13") and sim.player.speed_kmh < -0.5 and not st.has("B13"):
		st.B13 = sim.player.find_loco().center_u - 150.0
		sim.skill_note("B13", "退过线停 2 秒")
	if sim.has_skill("B14") and st.get("B14", 0) < 30:
		st.B14 = st.get("B14", 0) + 1
		if st.B14 % 5 == 0:
			sim.skill_note("B14", "待付 $%d" % (floori(st.B14 / 5.0) * 65))
	if sim.has_skill("B15") and st.has("B15"):
		st["B15_" + st.B15] = true


static func tick(sim, dt: float) -> void:
	var st: Dictionary = sim.skill_state
	if st.get("E13", 0.0) > 0 and sim.fuel_pct <= 35.0:
		sim.fuel_pct += st.E13
		sim.skill_note("E13", "补入 %.1f" % st.E13)
		st.erase("E13")
	var loco: Dictionary = sim.player.find_loco()
	var speed := absf(sim.player.speed_kmh)
	if st.has("B13") and not st.get("B13_done", false):
		var clear_line: bool = loco.center_u <= st.B13
		st.B13_hold = st.get("B13_hold", 0.0) + dt if clear_line and is_zero_approx(speed) else 0.0
		if st.B13_hold >= 2.0 - 0.00001:
			st.B13_done = true
			_pay(sim, "B13", 120)
	if st.has("E_sky"):
		_weather(sim, speed, dt)
	if st.has("E_spans"):
		_bridges(sim, loco, speed, dt)
	if st.has("E_sites"):
		_landmarks(sim, loco, speed, dt)


static func _weather(sim, speed: float, dt: float) -> void:
	var st: Dictionary = sim.skill_state
	var sky: Vector4 = sim.weather.sample(sim)
	if sim.difficulty_index > 0:
		if sim.has_skill("E02") and not st.has("E02") and sky.x > 0 and not sim.coasting and speed > 0.0:
			var target: float = sim.player.target_speed_kmh
			if absf(target) < speed or target * sim.player.speed_kmh < 0.0:
				st.E02 = true
				sim.skill_note("E02", "雨天正常制停")
		if sim.has_skill("E03") and not st.has("E03") and speed <= 30.0 and sim.weather.sight_factor(sim) < 1.0:
			st.E03 = true
			sim.skill_note("E03", "视距恢复")
	if sim.has_skill("E01") and sky.x >= 0.5 and speed > 0.5 and st.get("E01", 0.0) < 20.0:
		st.E01 = st.get("E01", 0.0) + dt
		if st.E01 >= 20.0 - 0.00001:
			st.E01 = 20.0
			_pay(sim, "E01", 100)
	if sim.has_skill("E05") and sky.z >= 0.5 and speed > 0.5 and sim.coasting and st.get("E05", 0.0) < 5.0:
		st.E05 = st.get("E05", 0.0) + dt
		if st.E05 >= 5.0 - 0.00001:
			st.E05 = 5.0
			_at_site(sim, "E05", "silo", 120, 0, 210.0)
	if sim.has_skill("E06") and st.get("E06", 0.0) < 2.0:
		st.E06 = st.get("E06", 0.0) + dt if sky.z >= 0.5 and is_zero_approx(speed) else 0.0
		if st.E06 >= 2.0 - 0.00001:
			st.E06 = 2.0
			_pay(sim, "E06", 95)


static func _landmarks(sim, loco: Dictionary, speed: float, dt: float) -> void:
	var st: Dictionary = sim.skill_state
	for site: Dictionary in sim.bundle.level.landmarks:
		if site.edge_id != loco.edge_id or absf(loco.raw_s - site.s) > 130.0:
			continue
		if site.kind == "crossing":
			_crossing(sim, site, speed)
		if sim.has_skill("E14") and site.id in ["stone","silo"] and not st.has("E14_" + site.id):
			st["E14_" + site.id] = true
			if st.has("E14_stone") and st.has("E14_silo"):
				_at_site(sim, "E14", "yard", 110, 12, -690.0)
		if sim.has_skill("E15") and not st.has("E15") and PARTNERS.has(site.id):
			st.E15 = PARTNERS[site.id]
			_at_site(sim, "E15", st.E15, 220, 10, -350.0)
	if st.get("E07_left", 0.0) > 0 and is_zero_approx(speed) and loco.pos.distance_to(st.E07) <= PUMP_RADIUS:
		var amount := minf(minf(st.E07_left, 4.0 * dt), 100.0 - sim.fuel_pct)
		sim.fuel_pct += amount
		st.E07_left -= amount
		if st.E07_left < 0.00001:
			st.E07_left = 0.0
			sim.skill_note("E07", "加油完毕")


static func _crossing(sim, site: Dictionary, speed: float) -> void:
	var st: Dictionary = sim.skill_state
	if sim.has_skill("E07") and not st.has("E07") and fposmod(sim.sim_time, Weather.PERIOD * 3.0) >= Weather.PERIOD * 2.0:
		st.E07 = sim.graph.sample_raw_edge(site.edge_id, site.s).pos
		st.E07_left = 20.0
		sim.skill_note("E07", site.label + "停车加油")
	if not sim.corridor_posts:
		return
	var pair: Array = st.get("B04", [])
	if pair.size() == 2 and not st.has("B04_" + site.id):
		if _valid(sim.player.get_car_by_instance(pair[0])) and _valid(sim.player.get_car_by_instance(pair[1])):
			st["B04_" + site.id] = true
			sim.fuel_pct = minf(100.0, sim.fuel_pct + 5.0)
			_pay(sim, "B04", 90)
	if sim.has_skill("E11") and speed > 0.0 and speed <= 20.0 and sim.threat.score > 0 and not st.has("E11_" + site.id):
		st["E11_" + site.id] = true
		var cooling: float = sim.threat.next_cooling
		var before: int = sim.threat.score
		sim.threat.add("skill:E11:" + site.id, -8, "道口隐蔽通行", sim.sim_time)
		sim.threat.next_cooling = cooling
		sim.skill_note("E11", "威胁 -%d" % (before - sim.threat.score))


static func _bridges(sim, loco: Dictionary, speed: float, dt: float) -> void:
	var st: Dictionary = sim.skill_state
	var s: float = loco.raw_s
	var direction: int = loco.dir * sim.last_travel_sign
	for b: Dictionary in sim.bundle.level.terrain.bridges:
		if b.edge_id != loco.edge_id:
			continue
		var middle := (float(b.s_range[0]) + float(b.s_range[1])) * 0.5
		var end := float(b.s_range[1] if direction > 0 else b.s_range[0])
		var wooden: bool = b.style == "wooden_trestle"
		if absf(s - middle) <= 65.0 and speed > 0:
			if sim.has_skill("E04") and not st.get("E_reservations", {}).has("E04") and sim.weather.sample(sim).y >= 0.53:
				_reserve(sim, "E04", "渡口转运点", b.edge_id, end + direction * 180.0, 100, 8)
			if sim.has_skill("E08") and wooden and speed <= 35.0 and not st.has("E08_" + b.id):
				st["E08_" + b.id] = true
				st.E08 = sim.graph.sample_raw_edge(b.edge_id, end + direction * 360.0).pos
				st.E08_until = sim.sim_time + 45.0
				sim.skill_note("E08", "通报 45 秒")
			if sim.has_skill("E10") or (sim.has_skill("E09") and not wooden):
				st.E_pass = {"id":b.id, "dir":direction, "exit":end}
		var pass_info: Dictionary = st.get("E_pass", {})
		if pass_info.get("id", "") != b.id:
			continue
		if (s - pass_info.exit) * pass_info.dir >= 0.0:
			st.erase("E_pass")
			if sim.has_skill("E10"):
				st["E10_" + b.style] = true
				if st.has("E10_concrete") and st.has("E10_wooden_trestle"):
					_at_site(sim, "E10", "fort", 180, 10, -1100.0)
			if sim.has_skill("E09") and not wooden and not st.has("E09_" + b.id):
				st.E09 = {"id":b.id, "edge":b.edge_id, "exit":pass_info.exit, "dir":pass_info.dir, "hold":0.0}
				sim.skill_note("E09", "停车 2 秒")
		break
	if st.has("E09"):
		_service(sim, loco, speed, dt)


static func _service(sim, loco: Dictionary, speed: float, dt: float) -> void:
	var st: Dictionary = sim.skill_state
	var zone: Dictionary = st.E09
	var along: float = (loco.raw_s - zone.exit) * zone.dir
	if loco.edge_id != zone.edge or along < 0 or along > WORK_ZONE:
		st.erase("E09")
		return
	zone.hold = zone.hold + dt if is_zero_approx(speed) else 0.0
	if zone.hold < 2.0 - 0.00001:
		return
	var worst := {}
	var loss := 0.0
	for car: Dictionary in sim.player.cars:
		if car.hp > 0 and car.max_hp - car.hp > loss:
			worst = car
			loss = car.max_hp - car.hp
	if worst.is_empty():
		return
	var amount := minf(loss, 20.0)
	worst.hp += amount
	sim.combat_stats.bonus_repaired += amount
	st["E09_" + zone.id] = true
	st.erase("E09")
	sim.skill_note("E09", "%s +%d" % [worst.name, roundi(amount)])


static func lit(sim, pos: Vector2) -> bool:
	var st: Dictionary = sim.skill_state
	return sim.sim_time < st.get("E08_until", -1.0) and pos.distance_squared_to(st.E08) <= WATCH_RADIUS * WATCH_RADIUS
