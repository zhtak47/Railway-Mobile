extends RefCounted
const Contracts := preload("res://sim/mission/haul_contracts.gd")
const PARTNERS := {"timber":"steel", "survey":"grain", "reed":"relay", "pilot":"airmail"}
const SUPPORT := {"timber":"全列抢修", "survey":"油罐护甲", "reed":"能源 +20%", "pilot":"整备券"}

# All mutable state travels with combat_stats and fired_triggers in the existing checkpoints.
static func begin(sim: SimulationWorld) -> void:
	sim.combat_stats.job_cash = 0
	sim.combat_stats.jobs = {}
	if sim.long_haul:
		sim.combat_stats.haul = {}
	for job: Dictionary in sim.bundle.level.jobs:
		sim.combat_stats.jobs[job.id] = {"done":false, "started":false, "progress":0.0,
			"collected":[], "failed":false, "deadline":0.0}


static func step(sim: SimulationWorld, dt: float) -> void:
	var loc := sim.player.find_loco()
	var edge: String = loc.edge_id
	var s: float = loc.raw_s
	var operations := sim.combat_stats.has("operations")
	if sim.long_haul:
		Contracts.step(sim,loc)
	for landmark: Dictionary in sim.bundle.level.landmarks:
		if edge != landmark.edge_id or absf(s - landmark.s) > 130.0:
			continue
		var key := "landmark_" + String(landmark.id)
		if sim.fired_triggers.has(key):
			continue
		sim.fired_triggers[key] = true
		match landmark.kind:
			"crossing":
				sim._emit("CROSSING_BELL")
			"depot":
				if landmark.id == "stone":
					var gained := minf(16.0, 100.0 - sim.fuel_pct)
					sim.fuel_pct += gained
					var onward := ""
					if operations:
						for west in PARTNERS:
							if sim.combat_stats.jobs[west].done and not sim.combat_stats.jobs[PARTNERS[west]].done:
								onward = "  Tab 选" + Contracts._job(sim,PARTNERS[west]).title
								break
					_notice(sim, "砾山站 · 能源 +%.1f%%，已设检查点。" % gained + onward)
				else:
					_notice(sim, "东岘整备所已设检查点。前往油库 2 道接油。")
				sim.save_checkpoint("station_" + String(landmark.id))

	var tail: Dictionary = sim.player.cars.back()
	for job: Dictionary in sim.bundle.level.jobs:
		var state: Dictionary = sim.combat_stats.jobs[job.id]
		if state.done:
			continue
		var rear_pick: bool = job.kind == "collect" and sim.has_skill("J02") and tail.hp > 0 and tail.edge_id == job.edge_id and (not operations or tail != loc)
		if job.edge_id != edge and not rear_pick:
			if operations and state.has("last_s"):
				state.erase("last_s")
				state.erase("checking")
				state.progress = 0.0
			if state.started and (job.kind == "sprint" or (job.kind == "stop" and not sim.has_skill("J01"))):
				state.started = false
				state.progress = 0.0
				state.failed = false
			continue
		var distance: float = job.s - s
		var speed := absf(sim.player.speed_kmh)
		if not state.started:
			if job.kind == "sprint" and (s > 150.0 or sim.player.speed_kmh <= 0.0):
				continue
			state.started = true
			if job.kind == "sprint":
				state.deadline = sim.sim_time + Contracts.sprint_seconds(sim,job)
			_notice(sim, "可选  /  %s    %s    ·    %s" % [job.title, Contracts.requirement(sim,job), job.reward_text])
		match job.kind:
			"collect":
				if operations and not rear_pick:
					continue
				for i in job.points.size():
					if i in state.collected:
						continue
					if operations or edge != job.edge_id or absf(s - job.points[i].s) > job.radius:
						if not rear_pick or absf(tail.raw_s-job.points[i].s) > job.radius:
							continue
						sim.skill_note("J02","列尾补收")
					_collect(sim,job,state,i)
			"slow":
				if operations:
					_inspect(sim,job,state,s)
				elif absf(distance) <= job.radius and speed > 0.0 and speed <= job.limit:
					state.progress = 1.0
				elif distance < -job.radius and not state.failed:
					state.failed = true
					_notice(sim, "%s   /   通过时超速。减速倒回重试，或继续护送。" % job.title)
			"stop":
				if absf(distance) <= job.radius and is_zero_approx(speed):
					var previous: float = state.progress
					state.progress = minf(1.0, state.progress + dt / job.hold)
					state.erase("held")
					if operations and previous < 0.5 and state.progress >= 0.5 and state.progress < 1.0:
						_notice(sim,"装车过半，继续停稳。" if job.id == "timber" else "钢梁已吊上车，停稳等绑扎。")
				elif sim.has_skill("J01") and state.progress > 0:
					if not state.get("held",false):
						state.held = true
						sim.skill_note("J01","工时保留")
				else:
					state.progress = 0.0
			"sprint":
				if not state.failed and sim.sim_time > state.deadline:
					state.failed = true
					state.progress = 0.0
					if operations and s < job.s and not state.has("advance"):
						_notice(sim,"%s超时。送到仍付 $%d，出线重跑可补差。" % [job.title,_late_cash(sim,job)])
					elif not operations or s < job.s:
						_notice(sim, "%s   /   已超时。驶离本线后可重试，也可继续护送。" % job.title)
					if not operations:
						continue
				if state.failed:
					if (operations or sim.has_skill("J04")) and not state.has("advance") and s >= job.s:
						state.advance = _late_cash(sim,job)
						_credit(sim,state.advance)
						if sim.has_skill("J04"):
							sim.skill_note("J04","预付 $%d" % state.advance)
						if operations:
							_notice(sim,"%s迟到，已付 $%d。出线重跑准点补 $%d。" % [job.title,state.advance,job.cash-state.advance])
				else:
					state.progress = clampf(s / job.s, 0.0, 1.0)
		if state.progress >= 1.0:
			_pay(sim, job, state)


static func _inspect(sim: SimulationWorld, job: Dictionary, state: Dictionary, s: float) -> void:
	var first: float = job.s - job.radius
	var last: float = job.s + job.radius
	var prev: float = state.get("last_s",s)
	state.last_s = s
	var speed := sim.player.speed_kmh
	var direction := int(state.get("checking",0))
	if direction == 0:
		if speed > 0 and prev <= first and s >= first:
			direction = 1
		elif speed < 0 and prev >= last and s <= last:
			direction = -1
		else:
			if s < first or (s > last and speed <= 0):
				return
	# A stop is allowed. Changing direction or exceeding the limit invalidates the pass.
	if direction == 0 or speed * direction < 0 or absf(speed) > job.limit:
		state.erase("checking")
		state.progress = 0.0
		if not state.failed:
			state.failed = true
			_notice(sim,"%s未通过。退到标外，以 ≤%d 重新穿过两标。" % [job.title,job.limit])
		return
	state.checking = direction
	var distance := s - first if direction > 0 else last - s
	state.progress = clampf(distance / (last-first),0.0,1.0)


static func _collect(sim: SimulationWorld, job: Dictionary, state: Dictionary, i: int) -> void:
	state.collected.append(i)
	state.progress = float(state.collected.size()) / job.points.size()
	if state.progress < 1.0:
		_notice(sim, "%s   /   已交接 %d / %d" % [job.title, state.collected.size(), job.points.size()])


static func _whistle_target(sim: SimulationWorld) -> Dictionary:
	if sim.phase != "playing" or not sim.combat_stats.has("operations"):
		return {}
	var loco := sim.player.find_loco()
	for job: Dictionary in sim.bundle.level.jobs:
		if job.kind != "collect" or loco.edge_id != job.edge_id:
			continue
		var state: Dictionary = sim.combat_stats.jobs[job.id]
		for i in job.points.size():
			if not state.done and i not in state.collected and absf(loco.raw_s-job.points[i].s) <= job.radius:
				return {"job":job,"state":state,"index":i}
	return {}


static func can_whistle(sim: SimulationWorld) -> bool:
	return not _whistle_target(sim).is_empty()


static func whistle(sim: SimulationWorld) -> bool:
	var target := _whistle_target(sim)
	if target.is_empty():
		return false
	_collect(sim,target.job,target.state,target.index)
	if target.state.progress >= 1.0:
		_pay(sim,target.job,target.state)
	return true


static func _late_cash(sim: SimulationWorld, job: Dictionary) -> int:
	return floori(job.cash * (0.5 if sim.has_skill("J04") else 0.25))


static func _credit(sim: SimulationWorld, amount: int) -> void:
	sim.skill_cash(amount)
	sim.combat_stats.job_cash += amount


static func _repair(sim: SimulationWorld, hp: float) -> int:
	var repaired := 0.0
	for car in sim.player.cars:
		if car.hp > 0:
			var amount := minf(car.max_hp - car.hp, hp)
			car.hp += amount
			repaired += amount
	sim.combat_stats.bonus_repaired += repaired
	return roundi(repaired)


static func _pay(sim: SimulationWorld, job: Dictionary, state: Dictionary) -> void:
	if state.done:
		return
	var retry: bool = state.failed
	state.done = true
	if sim.corridor_posts and sim.has_skill("J10") and not sim.skill_state.has("J10"):
		sim.skill_state.J10 = true
		sim.skill_note("J10","已备案")
	elif sim.corridor_posts:
		var pass_used: bool = sim.long_haul and sim.combat_stats.haul.get("ticket",false)
		sim.threat.job(job.id,job.title,sim.sim_time,pass_used)
		if pass_used:
			sim.combat_stats.haul.erase("ticket")
	state.failed = false
	var due := int(job.cash)-int(state.get("advance",0))
	_credit(sim,due)
	var receipt := "%s   /   到账 $%d" % [job.title, due]
	if job.repair > 0:
		receipt += "   ·   全列恢复 %d" % _repair(sim,job.repair)
	if job.fuel > 0:
		var gained := minf(100.0 - sim.fuel_pct, job.fuel)
		sim.fuel_pct += gained
		receipt += "   ·   能源 +%.1f%%" % gained
	if sim.combat_stats.has("operations"):
		receipt += "  ·  " + pair_hint(sim,job.id)
	_notice(sim, receipt)
	if sim.long_haul:
		Contracts.on_base_paid(sim,job,state)
	sim._emit("JOB_PAID",{"job_id":job.id})
	if not sim.skill_ids.is_empty():
		sim.RailSkills.job_paid(sim,job,retry)


static func pair_hint(sim: SimulationWorld, id: String) -> String:
	var west: String = id if PARTNERS.has(id) else PARTNERS.find_key(id)
	var other: String = PARTNERS[west] if west == id else west
	var states: Dictionary = sim.combat_stats.jobs
	var ops: Dictionary = sim.combat_stats.operations
	var claimed: Array = ops.get("pairs", [])
	if ops.has("pairs"):
		return "已获" + SUPPORT[west] if west in claimed else "本对未获支援"
	if states[id].done and states[other].done:
		return "P 站可领" + SUPPORT[west]
	if states[id].done and west != id:
		return "单段已结，继续接油"
	return "配" + Contracts._job(sim,other).title + " → P 站" + SUPPORT[west]


static func oil_support(sim: SimulationWorld) -> String:
	if not sim.combat_stats.has("operations") or not sim.player.has_car_instance("car_oil_01"):
		return ""
	var ops: Dictionary = sim.combat_stats.operations
	if ops.has("pairs"):
		return ""
	ops.pairs = []
	var notes := PackedStringArray()
	for west in PARTNERS:
		if not sim.combat_stats.jobs[west].done or not sim.combat_stats.jobs[PARTNERS[west]].done:
			continue
		ops.pairs.append(west)
		match west:
			"timber":
				notes.append("全列抢修 +%d" % _repair(sim,50))
			"survey":
				ops.oil_armor = 60.0
				notes.append("油罐护甲 +60")
			"reed":
				var gain := minf(100.0-sim.fuel_pct,20.0)
				sim.fuel_pct += gain
				notes.append("能源 +%.1f%%" % gain)
			"pilot":
				if sim.grant_voucher():
					# Runs with no equipped skills normally omit this ledger from checkpoints.
					sim.combat_stats.skill_state = sim.skill_state
					notes.append("整备券 +1")
				else:
					notes.append("券已满，抢修 +%d" % _repair(sim,50))
	return "、".join(notes)


static func protect_oil(sim: SimulationWorld, car: Dictionary, damage: float) -> float:
	if car.instance_id != "car_oil_01" or damage <= 0.0:
		return damage
	var ops: Dictionary = sim.combat_stats.get("operations",{})
	var absorbed := minf(damage,ops.get("oil_armor",0.0))
	if absorbed > 0:
		ops.oil_armor -= absorbed
		if ops.oil_armor <= 0:
			_notice(sim,"油罐护甲已耗尽。")
	return damage-absorbed


static func _notice(sim: SimulationWorld, text: String) -> void:
	sim._emit("GRAND_NOTICE", {"message":text, "bell":true})
