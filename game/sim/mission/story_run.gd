extends RefCounted

const SideOrders := preload("res://sim/mission/side_orders.gd")

# The trip owns its choices. Checkpoints and the long-haul slot copy combat_stats.
const PAIRS := {2:["timber","steel"], 3:["survey","grain"], 4:["reed","relay"]}
const LAMPS := [140.0,340.0,540.0]
const AIDS := ["","repair","fuel"]


static func begin(sim, plan: Dictionary) -> void:
	var stats: Dictionary = sim.combat_stats
	stats.erase("story")
	if sim.all_stock or not plan.get("chapter") is int or not plan.get("aid") is String or plan.aid not in AIDS:
		return
	var n: int = plan.chapter
	if n < 1 or n > 8 or (n == 7) != sim.long_haul:
		return
	if (n in [2,3,4,5,7]) != sim.bundle.level.get("grand",false):
		return
	stats.story = {"chapter":n, "aid":plan.aid, "used":false, "a":false, "b":false,
		"route":"", "hold":0.0, "lamps":0, "lamp_miss":false, "lamp_s":-1.0}
	SideOrders.begin(stats.story,plan.get("order",""))


static func valid_snapshot(stats: Dictionary) -> bool:
	if not stats.has("story"):
		return true
	if not stats.story is Dictionary:
		return false
	var st: Dictionary = stats.story
	if not st.get("chapter") is int or st.chapter < 1 or st.chapter > 8:
		return false
	if not st.get("aid") is String or st.aid not in AIDS or not st.get("route") is String:
		return false
	for key in ["used","a","b"]:
		if not st.get(key) is bool:
			return false
	if not st.get("lamp_miss",false) is bool or not st.get("lamps") is int or st.lamps not in range(4):
		return false
	if not st.get("hold") is float or not is_finite(st.hold) or st.hold < 0.0 or st.hold > 4.0:
		return false
	var pos = st.get("lamp_s",-1.0)
	if not pos is float or not is_finite(pos) or pos < -1.0:
		return false
	if not SideOrders.valid_snapshot(st):
		return false
	if st.chapter in [1,6]:
		return st.route in ["","north","south"]
	if st.chapter == 5:
		return st.route in ["","mail","port"]
	return st.route.is_empty()


static func _notice(sim, message: String) -> void:
	sim._emit("GRAND_NOTICE", {"message":message, "bell":true})


static func _support(sim, st: Dictionary) -> void:
	if st.used or st.aid.is_empty():
		return
	if st.aid == "fuel" and sim.fuel_pct <= 55.0:
		st.used = true
		sim.fuel_pct = minf(100.0,sim.fuel_pct + 20.0)
		_notice(sim,"上趟送来的补给已用，能源 +20%。")
	elif st.aid == "repair":
		var loco: Dictionary = sim.player.find_loco()
		if loco.hp > 0.0 and loco.hp <= loco.max_hp * 0.70:
			st.used = true
			var gained := minf(loco.max_hp - loco.hp,loco.max_hp * 0.25)
			loco.hp += gained
			sim.combat_stats.bonus_repaired += gained
			_notice(sim,"上趟送来的备件已用，机车恢复 %d 耐久。" % roundi(gained))


static func _on_way(sim) -> bool:
	return sim.manifest_state[0].done and not sim.manifest_state[1].done


static func _at_hut(loco: Dictionary) -> bool:
	return loco.edge_id == "e_crater_arc" and absf(loco.raw_s - 520.0) <= 180.0


static func _slow_forward(speed: float) -> bool:
	return speed >= 1.0 and speed <= 25.0


static func whistle(sim) -> bool:
	var st: Dictionary = sim.combat_stats.get("story",{})
	if st.get("chapter") != 1 or st.a or sim.phase != "playing" or not _on_way(sim):
		return false
	if not _at_hut(sim.player.find_loco()) or not _slow_forward(sim.player.speed_kmh):
		return false
	st.a = true
	return true


static func _objectives(sim, st: Dictionary) -> void:
	var stats: Dictionary = sim.combat_stats
	match st.chapter:
		1,6:
			if st.route.is_empty() and not stats.get("crossings",[]).is_empty():
				st.route = stats.crossings[0]
		2,3,4:
			var pair: Array = PAIRS[st.chapter]
			st.a = st.a or stats.jobs[pair[0]].done
			st.b = st.b or stats.jobs[pair[1]].done
		5:
			if not st.route.is_empty():
				st.a = st.a or stats.jobs["reed" if st.route == "mail" else "pilot"].done
			st.b = st.b or stats.jobs.airmail.done
		7:
			st.a = st.a or stats.return_lines.a == "done"
			st.b = st.b or stats.return_lines.b == "done"


static func on_event(sim, ev: Dictionary) -> void:
	if not sim.combat_stats.has("story"):
		return
	var st: Dictionary = sim.combat_stats.story
	if st.has("order"):
		SideOrders.on_event(sim,st,ev)
	if ev.type == "ENEMY_KILLED":
		return
	_objectives(sim,st)
	if ev.type != "MISSION_WON" or sim.phase != "won":
		return
	if st.chapter == 1:
		st.b = ev.get("arrival_speed_kmh",INF) <= 20.0
	elif st.chapter == 6:
		var freight: bool = ev.get("freight_count",0) > 0
		var escort: bool = ev.get("bounty_count",0) > 0
		st.a = freight or escort
		st.b = (st.route == "north" and freight) or (st.route == "south" and escort and ev.get("bounty_lost",0) == 0)


static func _dwell(st: Dictionary, valid: bool, dt: float, seconds: float) -> bool:
	st.hold = minf(seconds,st.hold + dt) if valid else 0.0
	return st.hold + 0.000001 >= seconds


static func _dispatch(sim, st: Dictionary, loco: Dictionary, dt: float) -> void:
	var speed: float = sim.player.speed_kmh
	if st.route.is_empty() and loco.edge_id != "e_east_neck":
		var at_post: bool = loco.edge_id == "e_west_neck" and absf(loco.raw_s - 1500.0) <= 180.0
		if _dwell(st,at_post and is_zero_approx(speed),dt,3.0):
			st.route = "mail"
			st.hold = 0.0
			_notice(sim,"港务员上车了。走南岸芦浦线，收齐三袋货单。")
		elif loco.edge_id == "e_west_neck" and loco.raw_s > 1680.0 and speed > 0.0:
			st.route = "port"
			_notice(sim,"已接渡口急件。走南岸码头线，进线后 48 秒内赶到。")
	elif not st.b:
		var at_depot: bool = loco.edge_id == "e_east_neck" and absf(loco.raw_s - 1812.0) <= 210.0
		if _dwell(st,at_depot and is_zero_approx(speed),dt,4.0):
			st.b = true
			st.hold = 0.0
			_notice(sim,"东岘整备所已收件。")


static func _lamps(sim, st: Dictionary, loco: Dictionary) -> void:
	if st.b:
		return
	if loco.edge_id != "e_east_neck":
		st.lamp_s = -1.0
		return
	var s: float = loco.raw_s
	var prev: float = st.lamp_s
	st.lamp_s = s
	if s < 100.0:
		if st.lamp_miss or st.lamps > 0:
			st.lamps = 0
			st.lamp_miss = false
			_notice(sim,"灯组已复位。以 1 至 25 km/h 向前通过三盏灯。")
		return
	if st.lamp_miss or s < LAMPS[0] and not st.lamps:
		return
	var target: float = LAMPS[st.lamps]
	if prev < 0.0 or s < prev or not _slow_forward(sim.player.speed_kmh) or prev >= target or (st.lamps < 2 and s >= LAMPS[st.lamps+1]):
		st.lamp_miss = true
		st.lamps = 0
		_notice(sim,"验灯中断。接油前退到第一盏灯前的复验线，再向前开。")
	elif prev < target and s >= target:
		st.lamps += 1
		if st.lamps == 3:
			st.b = true
			_notice(sim,"三盏灯都亮了。")


static func tick(sim, dt: float) -> void:
	if not sim.combat_stats.has("story") or sim.phase != "playing":
		return
	var st: Dictionary = sim.combat_stats.story
	_support(sim,st)
	_objectives(sim,st)
	if not _on_way(sim):
		return
	if st.chapter == 5:
		_dispatch(sim,st,sim.player.find_loco(),dt)
	elif st.chapter == 8:
		var loco: Dictionary = sim.player.find_loco()
		if not st.a and _dwell(st,_at_hut(loco) and is_zero_approx(sim.player.speed_kmh),dt,4.0):
			st.a = true
			st.hold = 0.0
			_notice(sim,"榆亭停车满 4 秒。")
		_lamps(sim,st,loco)
	if st.has("order"):
		SideOrders.tick(sim,st,dt)
