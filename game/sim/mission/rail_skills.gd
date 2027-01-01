extends RefCounted

static func _fix(sim: SimulationWorld, car: Dictionary, points: float) -> float:
	if car.is_empty() or car.hp <= 0:
		return 0.0
	var amount := minf(points, car.max_hp - car.hp)
	car.hp += amount
	sim.combat_stats.bonus_repaired += amount
	return amount


static func _repair(sim: SimulationWorld, id: String, points: float, which := "all") -> void:
	var total := 0.0
	var target := {}
	for car in sim.player.cars:
		if car.hp <= 0:
			continue
		match which:
			"all": total += _fix(sim,car,points)
			"loco": target = sim.player.find_loco()
			"tail": target = car
			"weak":
				if target.is_empty() or car.max_hp-car.hp > target.max_hp-target.hp:
					target = car
	total += _fix(sim,target,points)
	if total > 0:
		sim.skill_state[id] = true
		sim.skill_note(id,"修复 +%d" % roundi(total))


static func _pay(sim: SimulationWorld, id: String, amount: int) -> void:
	sim.skill_cash(amount)
	sim.skill_note(id,"+$%d" % amount)


static func on_event(sim: SimulationWorld, e: Dictionary) -> void:
	var s := sim.skill_state
	match e.type:
		"MANIFEST_STEP_DONE":
			if e.manifest_id == "m_drop_pax":
				s.J_dropped = true
			elif e.manifest_id == "m_pick_oil" and sim.has_skill("J14") and s.get("J_paid",false) and sim.grant_voucher():
				sim.skill_note("J14","整备券 +1")
		"CAR_DROPPED":
			if sim.has_skill("J12") and e.get("completed",false) and e.intact and e.zone_id == "z_pax_drop":
				_pay(sim,"J12",180)
		"MISSION_WON":
			if e.get("full_bonus",0) > 0:
				sim.skill_note("J13","+$%d" % e.full_bonus)
		"BONUS_COLLECTED":
			if sim.has_skill("M07") and e.kind == "repair" and e.repaired == 0 and sim.grant_voucher():
				sim.skill_note("M07","整备券 +1")
			if sim.has_skill("M09") and e.kind == "cash" and e.amount >= 100 and e.get("low_before",false) and not s.has("M09"):
				sim.skill_cash(-100)
				e.amount -= 100
				e.cash = sim.cash
				sim.fuel_pct = minf(100.0,sim.fuel_pct+30.0)
				s.M09 = true
				sim.skill_note("M09","能源 +30%")
		"BUFFER_REARMED":
			if sim.has_skill("M11"):
				s.M_retired = true
		"FIELD_REPAIRED":
			if sim.has_skill("M15"):
				var gain := 0.0
				for car in sim.player.cars:
					if car.role == "supply" and car.hp > 0:
						var cap: float = sim.bundle.wagons[car.catalog_id].capacity
						var fill := minf(cap*0.5, cap-car.reserve)
						car.reserve += fill
						gain += fill
				if gain > 0:
					sim.skill_note("M15","储备 +%d" % roundi(gain))


static func job_paid(sim: SimulationWorld, job: Dictionary, retry: bool) -> void:
	var s := sim.skill_state
	s.J_paid = true
	match job.kind:
		"collect":
			if sim.has_skill("J06"):
				_repair(sim,"J06",45,"tail")
		"slow":
			if sim.has_skill("J03") and retry and sim.player.speed_kmh < 0.0:
				_pay(sim,"J03",100)
			if sim.has_skill("J09") and absf(sim.player.speed_kmh) <= 10:
				sim.fuel_pct = minf(100.0,sim.fuel_pct+15.0)
				sim.skill_note("J09","站点加注")
		"stop":
			if sim.has_skill("J08"):
				s.J_overtime = {"edge":job.edge_id, "end":sim.sim_time+2.0}
		"sprint":
			if sim.has_skill("J05") and sim.grant_voucher():
				sim.skill_note("J05","整备券 +1")
	if sim.has_skill("J07"):
		if not s.has("J_first"):
			s.J_first = job.kind
		elif job.kind != s.J_first and not s.has("J07"):
			s.J07 = true
			_pay(sim,"J07",240)
	if sim.has_skill("J11"):
		for car in sim.player.cars:
			if car.role == "freight" and car.hp > 0:
				_pay(sim,"J11",90)
				break
	if sim.has_skill("J15") and s.get("J_dropped",false) and not s.has("J15"):
		s.J15 = true
		sim.skill_note("J15","已设检查点")
		sim.save_checkpoint("job_" + job.id)


static func tick(sim: SimulationWorld, dt: float) -> void:
	var s := sim.skill_state
	var v := sim.player.speed_kmh
	if s.has("J_overtime"):
		if not is_zero_approx(v) or s.J_overtime.edge != sim.player.find_loco().edge_id:
			s.erase("J_overtime")
		elif sim.sim_time >= s.J_overtime.end:
			s.erase("J_overtime")
			_pay(sim,"J08",160)
	if sim.has_skill("M02") and sim.coasting and absf(v) > 1.0 and not s.has("M02"):
		s.M_coast = s.get("M_coast",0.0) + dt
	if sim.has_skill("M03") and v < 0.0 and not s.has("M03"):
		s.M_reverse = s.get("M_reverse",0.0) - dt*v*sim.units_per_kmh
	if not is_zero_approx(v):
		if s.get("M_wait",0.0) != 0:
			s.M_wait = 0.0
		if absf(v) >= 10 or not sim.is_overloaded():
			s.erase("boost")
		return
	var wait := float(s.get("M_wait",0.0)) + dt
	s.M_wait = wait
	if sim.has_skill("M10") and wait >= 3 and sim.is_overloaded() and not s.has("boost"):
		s.boost = true
		sim.skill_note("M10","起步就绪")
	# Only inspect the consist twice per second while stationary.
	if floori(wait*2) == floori((wait-dt)*2):
		return
	if sim.has_skill("M01") and wait >= 6 and not s.has("M01"):
		_repair(sim,"M01",35,"weak")
	if s.get("M_coast",0.0) >= 8 and not s.has("M02"):
		_repair(sim,"M02",10)
	if s.get("M_reverse",0.0) >= 350 and not s.has("M03"):
		_repair(sim,"M03",30,"tail")
	if sim.has_skill("M06") and wait >= 3 and not s.has("M06"):
		for car in sim.player.cars:
			if car.role == "supply" and car.hp > 0 and car.reserve <= 0:
				_repair(sim,"M06",20)
				break
	if s.has("M_retired") and not s.has("M11"):
		_repair(sim,"M11",40,"loco")
	if sim.has_skill("M13") and not s.has("M13"):
		for car in sim.player.cars:
			if car.hp <= 0 or car.hp*2 >= car.max_hp:
				continue
			for donor in sim.player.cars:
				if donor.catalog_id == car.catalog_id and donor.hp == donor.max_hp:
					var amount := minf(30.0,minf(car.max_hp-car.hp,donor.hp-1.0))
					if amount > 0:
						car.hp += amount
						donor.hp -= amount
						s.M13 = true
						sim.skill_note("M13","调拨 %d" % roundi(amount))
						return
