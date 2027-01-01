extends RefCounted
## Six-car fixed formations. Group, motor and supply identities survive reversals.
const MU := preload("res://sim/train/mu.gd")
const POINT_T := 0.025
const TIME_RATE := 8.0
const RATE := TIME_RATE * 3.6
const EPS := 0.000001


static func setup(sim) -> void:
	var groups := []
	for c in sim.player.cars:
		if not c.has("mu_group"): continue
		while groups.size() <= int(c.mu_group): groups.append({})
		var u := MU.unit(c.mu_series)
		var g: Dictionary = groups[int(c.mu_group)]
		if g.is_empty():
			g.merge({"series":c.mu_series, "oil":float(u.oil), "elec":float(u.elec),
				"capacity":float(u.elec + u.oil), "stock":0.0, "pct":100.0, "kw":float(u.kw),
				"build":0.0, "credit":0.0, "hold_charge":false, "shifted":false})
		g.stock += SimConsist.car_weight(c)
		c.mu_motor = (float(c.mu_index) + 1.0) in u.motors
		c.mu_health = 1.0
		for pod in c.mu_pods:
			var info := MU.item(pod.id)
			if not info.feeds.is_empty():
				pod.reserve = float(info.capacity) * float(u[info.feeds]) * 0.01
	if groups.is_empty(): return
	sim.combat_stats.mu_power = groups
	sim.combat_stats.mu_cab = _cab_name(sim.player.driving_loco())
	sim.combat_stats.mu_warning = ""
	sim.combat_stats.mu_speed_limit = float(sim.player.find_loco().max_speed_kmh)
	_publish(sim)


static func mass(sim) -> float:
	var tonnes: float = sim.player.total_weight() * POINT_T
	for g in sim.combat_stats.mu_power: tonnes += MU.unit(g.series).mass
	return tonnes


static func power(sim) -> float:
	var kw := 0.0
	for g in sim.combat_stats.mu_power: kw += g.kw
	return kw


static func _capacity(sim) -> float:
	var cap := 0.0
	for g in sim.combat_stats.mu_power: cap += g.capacity
	return cap


static func _publish(sim, check_low := false) -> void:
	var energy := 0.0
	var groups: Array = sim.combat_stats.mu_power
	for i in groups.size():
		var g: Dictionary = groups[i]
		var before := float(g.pct)
		if g.oil + g.elec <= EPS:
			g.oil = 0.0
			g.elec = 0.0
		g.pct = 100.0 * (g.oil + g.elec) / g.capacity
		if check_low and before > 15.0 and g.pct <= 15.0:
			# S01 sets a minimum, S10 spends its finite carry. Let the same
			# synchronous handlers see just the bank which crossed the threshold.
			sim.fuel_pct = g.pct
			sim._emit("ENERGY_LOW", {"mu_group":i})
			if sim.fuel_pct > g.pct:
				g.pct += _fill(g, sim.fuel_pct - g.pct)
		energy += g.oil + g.elec
	sim.fuel_pct = clampf(100.0 * energy / _capacity(sim), 0.0, 100.0)
	sim.combat_stats.mu_last_pct = sim.fuel_pct


static func _index(groups: Array, group: int) -> int:
	if group >= 0 and group < groups.size(): return group
	var low := 0
	for i in range(1,groups.size()):
		if groups[i].pct<groups[low].pct: low=i
	return low


static func pct(sim, group: int = -1) -> float:
	var groups: Array = sim.combat_stats.mu_power
	return groups[_index(groups,group)].pct


static func _fill(g: Dictionary, points: float) -> float:
	var u := MU.unit(g.series)
	var started := float(g.elec + g.oil)
	var amount := maxf(0.0, points * float(g.capacity) * 0.01)
	var elec := minf(amount, u.elec - g.elec)
	g.elec += elec
	g.oil = minf(u.oil, g.oil + amount - elec)
	return (g.elec + g.oil - started) * 100.0 / g.capacity


# Existing skill and mission rewards write one aggregate fuel percentage.
# Transfer the increment once to the weaker unit. Never clone it to both.
static func _external(sim) -> void:
	var delta := float(sim.fuel_pct) - float(sim.combat_stats.mu_last_pct)
	if absf(delta) <= EPS: return
	var groups: Array = sim.combat_stats.mu_power
	if delta > 0:
		_fill(groups[_index(groups,-1)],delta)
	else:
		var ratio := maxf(0.0, sim.fuel_pct / maxf(EPS,sim.combat_stats.mu_last_pct))
		for g in groups:
			g.oil *= ratio
			g.elec *= ratio
	_publish(sim, delta < 0.0)


static func refuel(sim, points: float, group: int = -1) -> float:
	_external(sim)
	var groups: Array = sim.combat_stats.mu_power
	var added := _fill(groups[_index(groups,group)], points)
	_publish(sim)
	return added


static func supply(sim) -> float:
	var amount := 0.0
	for c in sim.player.cars:
		if c.hp <= 0.0: continue
		for pod in c.get("mu_pods",[]): amount += pod.get("reserve",0.0)
	return 100.0 * amount / _capacity(sim)


static func restock(sim, group: int) -> void:
	if not sim.has_skill("M15"): return
	var amount := 0.0
	for c in sim.player.cars:
		if c.get("mu_group",-1) != group or c.hp <= 0.0: continue
		for pod in c.mu_pods:
			if not pod.has("reserve") or pod.get("restocked",false): continue
			var info := MU.item(pod.id)
			var cap := float(info.capacity) * float(MU.unit(c.mu_series)[info.feeds]) * 0.01
			var fill := minf(cap - pod.reserve, cap * 0.5)
			if fill <= 0.0: continue
			pod.reserve += fill
			pod.restocked = true
			amount += fill
	if amount > 0.0: sim.skill_note("M15", "储备 +%d kWh" % roundi(amount))


static func _feed(sim, dt: float) -> void:
	var groups: Array = sim.combat_stats.mu_power
	var first := [{},{},{},{}]
	for c in sim.player.cars:
		if c.hp <= 0.0 or not c.has("mu_group"): continue
		var targets: Dictionary = first[int(c.mu_group)]
		for pod in c.mu_pods:
			if pod.get("reserve",0.0) <= EPS: continue
			var key: String = MU.item(pod.id).feeds
			if not targets.has(key) or pod.p < targets[key].p: targets[key] = pod
	for i in groups.size():
		var g: Dictionary = groups[i]
		for key in first[i]:
			var pod: Dictionary = first[i][key]
			var cap := float(MU.unit(g.series)[key])
			if not pod.get("feeding",false):
				if g[key] > 0.25 * cap: continue
				if sim.has_skill("M08"): sim.skill_note("M08", "接通后备舱")
				sim._emit("SUPPLY_STARTED", {"name":MU.item(pod.id).name})
			var moved := minf(minf(float(MU.item(pod.id).rate) * cap * 0.01 * dt, pod.reserve), cap - g[key])
			g[key] += moved
			pod.reserve -= moved
			pod.feeding = pod.reserve > EPS and g[key] < cap
			if pod.reserve <= EPS: sim._emit("SUPPLY_EMPTY", {"name":MU.item(pod.id).name})


static func _health(c: Dictionary) -> float:
	var hp := float(c.hp) / float(c.max_hp)
	var old := float(c.mu_health)
	if hp <= 0.20 or (old == 0.0 and hp < 0.23): return 0.0
	if hp <= 0.50 or (old < 1.0 and hp < 0.53): return 0.5
	return 1.0


static func has_motors(sim, repairable := false) -> bool:
	for c in sim.player.cars:
		if not c.get("mu_motor",false): continue
		if (c.hp > 0.0 if repairable else _health(c) > 0.0): return true
	return false


static func ready(sim, allow_recovery:=false) -> bool:
	var can_buy:bool=allow_recovery and sim.available_cash()>=sim.field_repair_cost()
	var passive:bool=allow_recovery and (sim._special.has("mu_rate") or sim._special.has("workshop"))
	var available := [false,false,false,false]
	for c in sim.player.cars:
		if c.hp <= 0 or not c.has("mu_group"): continue
		var i := int(c.mu_group)
		var g: Dictionary = sim.combat_stats.mu_power[i]
		if can_buy or g.oil + g.elec > EPS: available[i] = true
		for pod in c.mu_pods:
			if pod.get("reserve",0.0) > EPS: available[i] = true
	for c in sim.player.cars:
		if not c.get("mu_motor",false) or c.hp<=0 or not available[int(c.mu_group)]: continue
		if _health(c)>0.0 or passive or (can_buy and sim.combat_stats.mu_repair_left[c.mu_group]>0): return true
	return false


static func has_cab(sim) -> bool:
	for c in sim.player.cars:
		if int(c.get("mu_index",-1)) in [0,5] and c.hp > 0: return true
	return false


static func _cab_name(c: Dictionary) -> String:
	return MU.GROUPS[int(c.mu_group)] + "%02d" % (int(c.mu_index)+1)


static func _neutral(sim) -> void:
	sim.player.target_speed_kmh = 0.0
	sim.player.throttle_index = sim._zero_notch_index()
	sim.coasting = false


static func apply_cab(sim) -> bool:
	if not is_zero_approx(sim.player.speed_kmh): return false
	for c in sim.player.cars:
		if c.kind == "loco" and c.hp > 0.0 and c.get("faces_back",false) != sim.player.rear_cab:
			sim.player.rear_cab = not sim.player.rear_cab
			sim.last_travel_sign = sim.player.cab_sign()
			_neutral(sim)
			stop(sim)
			sim.combat_stats.mu_cab = _cab_name(c)
			return true
	return false


static func stop(sim) -> void:
	for g in sim.combat_stats.get("mu_power",[]):
		g.build = 0.0
		g.credit = 0.0
	for c in sim.player.cars:
		if c.kind == "loco":
			c.drive_build = 0.0
			c.brake_build = 0.0
			c.drive_effort = 0.0
			c.brake_effort = 0.0
			c.regen_credit = 0.0


static func _task(sim) -> float:
	var w := 0.0
	for c in sim.player.cars:
		if not c.has("mu_group"): w += SimConsist.car_weight(c)
	return w


static func brake_delay(sim, emergency: bool) -> float:
	var groups: Array = sim.combat_stats.mu_power
	if not emergency:
		return 0.24 + 0.035 * (groups.size()-1) + 0.027 * ceilf(_task(sim)/2600.0)
	var time := 0.0
	for g in groups:
		var u := MU.unit(g.series)
		time = maxf(time, 0.06 if u.oil == 0 else (0.08 if u.elec > 0 else 0.09))
	return time + 0.012 * (groups.size()-1)


static func _rain(wet: float) -> float:
	return clampf((wet - 1.0)/0.06, 0.0, 1.0)


static func brake(sim, speed: float, emergency: bool, wet: float) -> float:
	var tare := 0.0
	var weighted := 0.0
	var bonus := 0.0
	for c in sim.player.cars:
		if not c.has("mu_group"): continue
		var u := MU.unit(c.mu_series)
		var hp := float(c.hp) / float(c.max_hp)
		tare += u.mass / 6.0
		weighted += u.mass / 6.0 * u.brake * (1.0 if hp > 0.5 else (0.7 if hp > 0.2 else 0.4))
		if c.hp <= 0: continue
		for pod in c.mu_pods:
			if pod.id == "w_brake": bonus = maxf(bonus,MU.item(pod.id).power)
	var service := weighted/tare * (0.68 + 0.32*(tare + POINT_T*_task(sim))/mass(sim)) * (1.0 + bonus*0.01)
	return service * sim.crew.brake_factor(speed, emergency, 1.0/(1.0 - 0.2 * _rain(wet)))


# Evaluate attached equipment and damage on the real vehicles, independently
# of tape order. The HUD preview never changes pressure, shift or energy.
static func _traction(sim, speed: float, update: bool) -> Array:
	var motors := [0.0,0.0,0.0,0.0]
	var booster := [0.0,0.0,0.0,0.0]
	var brakes := 0.0
	var tare := 0.0
	var weak_end := false
	var direction := signf(sim.player.speed_kmh)
	if direction == 0.0: direction = signf(sim.player.target_speed_kmh)
	for c in sim.player.cars:
		if not c.has("mu_group"): continue
		var i := int(c.mu_group)
		var hp := float(c.hp) / float(c.max_hp)
		var weight := float(MU.unit(c.mu_series).mass)
		tare += weight
		brakes += weight * (1.0 if hp > 0.5 else (0.7 if hp > 0.2 else 0.4))
		if c.mu_motor:
			var grade := _health(c)
			if update: c.mu_health = grade
			motors[i] += grade
		if c.hp <= 0.0:
			if c.kind == "loco" and (direction < 0) == c.get("faces_back",false): weak_end = true
			continue
		for pod in c.mu_pods:
			if pod.id == "w_tractor": booster[i] = maxf(booster[i],MU.item(pod.id).power)
	var groups: Array = sim.combat_stats.mu_power
	var rain := _rain(sim.weather.stop_factor(sim))
	var limit := INF
	var health := 0.0
	var total := 0.0
	var forces := [0.0,0.0,0.0,0.0]
	var warning := ""
	var ratio: float = sim.player.total_weight() / maxf(1.0,sim.player.find_loco().max_traction_weight)
	var crew := float(sim.crew.traction_factor(speed,ratio))
	if not sim.crew.roles.is_empty() and sim.crew.roles[1] == 1 and speed < 20.0 and ratio >= 0.75:
		crew *= 1.08
	for i in groups.size():
		var g: Dictionary = groups[i]
		var u := MU.unit(g.series)
		var live := float(motors[i]) / float(u.motors.size())
		var traction := float(u.force) + 0.026 * float(booster[i])
		var kw := float(u.kw) + 0.30 * float(booster[i])
		var tank_empty := float(g.oil + g.elec) <= EPS
		limit = minf(limit, u.vmax)
		health += traction * (0.0 if tank_empty else live)
		total += traction
		if update: g.kw = live * kw if not tank_empty else 0.0
		if live <= 0.0 or tank_empty:
			warning = MU.GROUPS[i] + ("组能源耗尽" if tank_empty else "组动力失效")
			limit = minf(20.0,limit)
			continue
		var grip := 1.0 - rain * (0.08 if u.id == "CRH5" else 0.16)
		var gear := 1.0
		if u.id == "VT642":
			if speed >= 30.6 and speed < 34.2 and not g.shifted: gear = 0.72
			if update:
				if speed >= 34.2: g.shifted = true
				elif speed < 28.0: g.shifted = false
		forces[i] = live * gear * crew * minf(traction * grip, kw / maxf(7.0,speed/3.6))
	if update:
		if health <= 0.0:
			limit = 0.0
			warning = "能源耗尽，按 H 补能" if has_motors(sim) else "失去牵引，按 H 抢修"
		elif health < 0.75 * total:
			limit = minf(limit,20.0 if health < 0.25 * total else 45.0)
			if warning.is_empty(): warning = "动力受损"
		if ratio > 1.0: limit = minf(15.0,limit)
		if brakes < 0.6 * tare:
			limit = minf(20.0,limit)
			warning = "制动力不足"
		if weak_end:
			limit = minf(45.0,limit)
			if warning.is_empty(): warning = "失效端领行"
		if warning.is_empty() and pct(sim) <= 15.0:
			warning = "%s组能源低，按 H 补能" % MU.GROUPS[_index(groups,-1)]
		sim.combat_stats.mu_warning = warning
		sim.combat_stats.mu_speed_limit = limit
	return forces


static func _controls(sim) -> void:
	var train: SimConsist = sim.player
	var driver := train.driving_loco()
	if driver.hp > 0.0:
		sim.combat_stats.mu_cab = _cab_name(driver)
		return
	var other := {}
	var inner := {}
	for c in train.cars:
		if c.hp <= 0.0 or int(c.get("mu_index",-1)) not in [0,5]: continue
		if c.kind == "loco": other = c
		elif inner.is_empty() or sim.combat_stats.mu_cab == _cab_name(c): inner = c
	if not inner.is_empty() and other.is_empty():
		var station := _cab_name(inner)
		if sim.combat_stats.mu_cab == station or is_zero_approx(train.speed_kmh):
			sim.combat_stats.mu_cab = station
			sim.combat_stats.mu_speed_limit = minf(20.0,sim.combat_stats.mu_speed_limit)
			sim.combat_stats.mu_warning = "中间端接管"
			return
	_neutral(sim)
	if not other.is_empty() and apply_cab(sim):
		sim.combat_stats.mu_warning = "已移交至另一端"
	else:
		sim.combat_stats.mu_warning = "驾驶室失效，制动中"


static func _drag(tonnes: float, v: float) -> float:
	return tonnes * (0.033 + 0.00048 * v) + 0.008 * v * v


static func accel(sim, braking: bool, effort: float = 1.0) -> float:
	var speed := absf(sim.player.speed_kmh)
	var scale := clampf(effort,0.0,1.0)
	if braking: return brake(sim,speed,sim.emergency_braking,sim.weather.stop_factor(sim)) * scale
	var forces := _traction(sim,speed,false)
	var tonnes := mass(sim)
	var total := 0.0
	for force in forces: total+=force
	return maxf(0.0,total*scale - _drag(tonnes,speed/3.6)) * RATE / tonnes


static func _draw(g: Dictionary, amount: float, speed: float) -> void:
	if amount <= 0.0: return
	# E200 enters charge-hold at 25%. The B 82500 uses battery before fuel.
	var battery := true
	if g.series == "E200":
		var capacity := float(MU.unit(g.series).elec)
		if g.elec < 0.25 * capacity: g.hold_charge = true
		elif g.elec > 0.45 * capacity: g.hold_charge = false
		battery = speed < 50.0 and not g.hold_charge
	var first := "elec" if battery else "oil"
	var second := "oil" if battery else "elec"
	var spent := minf(g[first],amount)
	g[first] -= spent
	g[second] = maxf(0.0, g[second] - (amount-spent))


static func step(sim, loco: Dictionary, dt: float) -> void:
	var train: SimConsist = sim.player
	var groups: Array = sim.combat_stats.mu_power
	_external(sim)
	var previous := float(sim.fuel_pct)
	_feed(sim,dt)
	var speed := absf(train.speed_kmh)
	var v0 := speed / 3.6
	var tonnes := mass(sim)
	var drag := _drag(tonnes,v0)
	var forces := _traction(sim,speed,true)
	_controls(sim)
	var limit := float(sim.combat_stats.mu_speed_limit)
	if limit <= 0.0: _neutral(sim)
	var sign_dir := train.cab_sign()
	var target := sign_dir * clampf(train.target_speed_kmh * sign_dir, maxf(-limit,sim.throttle_notches[0]), limit)
	var reversing := train.speed_kmh * target < 0.0
	var braking := reversing or absf(target) < speed
	var shift := float(sim.shift_delay) > 0.0
	var coast := bool(sim.coasting)
	var driving := not shift and not coast and not braking and absf(target) > EPS
	var applying := braking and not coast and not shift
	var pressure := float(loco.get("brake_build",0.0))
	var thrust := 0.0
	var full := 0.0
	var build := 0.0
	var dt_phys := dt * TIME_RATE
	var credit := 0.0
	for i in groups.size():
		var g: Dictionary = groups[i]
		credit += g.credit
		var old := float(g.build)
		full += forces[i]
		if driving and forces[i] > 0:
			var rise := float(MU.unit(g.series).rise) * (1.0 + 0.25 * float(g.stock)/36000.0)
			g.build = minf(1.0,old+dt/rise)
			forces[i] *= (old + g.build) * 0.5
			thrust += forces[i]
		else:
			g.build = 0.0 if shift or speed <= EPS else maxf(0.0,old - 2.4*dt)
			forces[i] = 0.0
		build = maxf(build,g.build)
	# Existing coupling and detachment routines reduce aggregate recoverable energy.
	var retained := minf(1.0,float(loco.get("regen_credit",0.0))/credit) if credit > EPS else 0.0
	var applied := 0.0
	if applying:
		var emergency := bool(sim.emergency_braking)
		var old := pressure
		pressure = minf(1.0,pressure + dt/brake_delay(sim,emergency))
		applied = (old+pressure)*0.5
		var rate := brake(sim,speed,emergency,sim.weather.stop_factor(sim))
		if emergency: rate *= sim.STOP_BOOST
		train.speed_kmh = move_toward(train.speed_kmh,0.0 if reversing else target,rate*applied*dt)
		if train.speed_kmh == 0.0:
			pressure = 0.0
			if reversing:
				if sim.has_skill("M04"): sim.skill_note("M04","已换向")
				else: sim.shift_delay = 0.08 if not sim.crew.roles.is_empty() and sim.crew.roles[1]==0 else 0.15
	else:
		pressure = maxf(0.0,pressure-3.2*dt)
		if shift:
			sim.shift_delay = maxf(0.0,sim.shift_delay-dt)
			pressure = 0.0
		elif coast:
			train.speed_kmh = move_toward(train.speed_kmh,0.0,drag*RATE/tonnes*dt)
		elif driving:
			# Cap each group at the energy it could pay even at the unthrottled end speed.
			var upper := minf(absf(target)/3.6,maxf(0.0,v0 + (thrust-drag)*dt_phys/tonnes))
			var km := (v0+upper)*0.5*dt_phys/3600.0
			if km > 0.0:
				thrust = 0.0
				for i in groups.size():
					forces[i] = minf(forces[i],(groups[i].oil+groups[i].elec)/km)
					thrust += forces[i]
			var next := clampf(speed + (thrust-drag)*dt*RATE/tonnes,0.0,absf(target))
			train.speed_kmh = next * signf(target)
		else:
			pressure = 0.0
	var v1 := absf(train.speed_kmh)/3.6
	var kinetic := tonnes*(v1*v1-v0*v0)/7200.0
	var work := drag*(v0+v1)*0.5*dt_phys/3600.0
	var release := clampf(1.0-v1*v1/(v0*v0),0.0,1.0) if v0 > EPS else 0.0
	var paid := maxf(0.0,kinetic + work/maxf(1.0,sim.route_scale)) if driving and thrust > 0.0 else 0.0
	var mechanical := maxf(0.0,-kinetic-work) if applying else 0.0
	var net := 0.0
	credit = 0.0
	for i in groups.size():
		var g: Dictionary = groups[i]
		var u := MU.unit(g.series)
		g.credit *= retained
		var released := float(g.credit)*release
		g.credit -= released
		var fraction := float(forces[i])/thrust if driving and thrust > 0.0 else 0.0
		var cost := paid*fraction
		_draw(g, cost, speed)
		net += cost
		g.credit += maxf(0.0,kinetic)*fraction
		if mechanical > 0.0:
			var portion := mechanical/float(groups.size())
			var fee := portion * (0.055 if sim.emergency_braking else 0.012)
			_draw(g,fee,speed)
			if released > 0 and u.regen > 0 and (not sim.emergency_braking or sim.has_skill("M05")):
				var energy := minf(minf(released,portion),g.kw*dt_phys/3600.0)
				var gain := minf(u.elec-g.elec,energy*(0.18 if sim.emergency_braking else float(u.regen)))
				g.elec += gain
				net -= gain
				if sim.emergency_braking and gain > 0 and not sim.skill_state.get("counts",{}).has("M05"):
					sim.skill_note("M05","回收中")
		if v1 <= EPS: g.credit = 0.0
		credit += g.credit
	_publish(sim,true)
	sim.burn_per_sec = (previous-sim.fuel_pct)/dt
	sim.power_kw = net*3600.0/dt_phys
	var force_used := paid*3600.0/maxf(EPS,(v0+v1)*0.5*dt_phys)
	for c in train.cars:
		if c.kind != "loco": continue
		c.drive_build = build
		c.brake_build = pressure
		c.drive_effort = clampf(force_used/maxf(EPS,full),0.0,1.0) if v1 > EPS else 0.0
		c.brake_effort = applied if v1 > EPS else 0.0
		c.regen_credit = credit
	if previous > 0 and sim.fuel_pct <= 0 and not ready(sim):
		sim._emit("ENERGY_EMPTY")
		_external(sim)
	if train.speed_kmh == 0.0 and (coast or sim.fuel_pct <= 0.0): _neutral(sim)
