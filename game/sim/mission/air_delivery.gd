extends RefCounted

const SPEED_LIMIT := 12.0
const HOLD_LIMIT := 2.0
const QUICK_SCALE := 3.5 / 4.0
const Contracts := preload("res://sim/mission/haul_contracts.gd")


# The view follows visual time. Only the inbound leg can take less wall time.
static func seconds_left(order: Dictionary) -> float:
	if order.is_empty():
		return 0.0
	var t := float(order.elapsed)
	if order.stage == "outbound":
		return maxf(0.0, 10.0 - t)
	var inbound_left := clampf(5.0 - t, 0.0, 4.0)
	return maxf(0.0, 8.0 - t - (inbound_left * (1.0 - QUICK_SCALE) if order.get("quick", false) else 0.0))


# One rental on the D–P leg. The yard recovers the flatbed, so it does not consume oil capacity.
static func escort_quote(sim: SimulationWorld) -> Dictionary:
	if sim.combat_stats.has("escort_delivered") or sim.manifest_state.size() < 2 or not sim.manifest_state[0].done or sim.manifest_state[1].done:
		return {"ok":false, "reason":"ESCORT_CLOSED"}
	var quote := sim.field_wagon_quote("turret_mg")
	if quote.ok:
		quote.cost -= int(sim.bundle.wagons.wagon_1slot.cost)
		quote.after_pickup = sim.projected_oil_margin(sim.player.find_loco().max_traction_weight - sim.player.total_weight())
	return quote


static func release_escort(sim: SimulationWorld) -> bool:
	var id: String = sim.combat_stats.get("escort_delivered", "")
	if id.is_empty() or not sim.player.get_car_by_instance(id).get("escort",false):
		return false
	if sim.air_order.get("id","") == id:
		sim.air_order = {}
	return sim.release_contract_car(id)


static func reserve(sim: SimulationWorld, cmd: Dictionary) -> Dictionary:
	if not sim.air_order.is_empty():
		return {"ok":false, "reason":"ORDER_BUSY"}
	if cmd.get("wagon_id", "wagon_1slot") != "wagon_1slot" or not cmd.get("turrets") is Array or cmd.turrets.size() != 1:
		return {"ok":false, "reason":"BAD_WAGON"}
	var tid := str(cmd.turrets[0])
	var escort := bool(cmd.get("escort",false))
	if escort and tid != "turret_mg":
		return {"ok":false,"reason":"BAD_WAGON"}
	var quote := escort_quote(sim) if escort else sim.field_wagon_quote(tid)
	if not quote.ok:
		return quote
	if cmd.get("cost", quote.cost) != quote.cost or cmd.get("quoted_cash", sim.cash) != sim.cash:
		return {"ok":false, "reason":"STALE_QUOTE"}
	var reason := order_problem(sim, quote)
	if not reason.is_empty():
		return {"ok":false, "reason":reason}
	var id := "car_field_%02d" % sim._next_uid
	sim._next_uid += 1
	sim.air_order = {"id":id, "turret_id":tid, "tail":sim.player.cars.back().instance_id,
		"stage":"reserved", "cost":quote.cost, "elapsed":0.0, "held":0.0, "reason":""}
	sim.air_order.escort = escort
	sim.air_order.quick = sim.crew.has_fast_delivery() or Contracts.extra_fast(sim)
	sim.air_order.discount = Contracts.air_discount(sim)
	sim.air_order.priority = Contracts.window_ready(sim)
	if sim.has_skill("S07"):
		sim.air_order.extra_hold = 6.0
	if sim.has_skill("S08") and sim.skill_state.get("ST", {}).get("reflight", false):
		sim.skill_state.ST.erase("reflight")
		sim.air_order.elapsed = 1.0
		sim.air_order.stage = "inbound"
		sim.air_order.quick = true
		sim.skill_note("S08", "直接进场")
	if sim.has_skill("S11"):
		sim.skill_state.ST.report_until = sim.sim_time + 8.0
		sim.skill_note("S11", "空勤观察中")
	return {"ok":true, "car_instance_id":id, "cash":sim.cash, "cost":quote.cost}


static func cancel(sim: SimulationWorld, reason: String) -> Dictionary:
	if sim.air_order.is_empty():
		return {"ok":false, "reason":"NO_ORDER"}
	if sim.air_order.stage == "outbound":
		return {"ok":false, "reason":"DELIVERED"}
	var id: String = sim.air_order.id
	sim.air_order = {}
	sim._emit("FIELD_ORDER_CANCELLED", {"reason":reason, "cash":sim.cash, "car_instance_id":id})
	return {"ok":true, "cash":sim.cash}


# Isolated one-car tape uses the same bogie geometry as a real car, never setting points.
static func _candidate(sim: SimulationWorld) -> SimConsist:
	var shadow := SimConsist.new()
	shadow.front_bumper_u = sim.player.rear_bumper_u() - float(sim.player.cars.back().coupler_gap)
	shadow.cars.append({"length":sim.bundle.wagons.wagon_1slot.length})
	shadow.tape = sim.player.tape.duplicate()
	shadow._ensure_rear_coverage(sim.graph)
	shadow.refresh_poses(sim.graph)
	return shadow


static func preview(sim: SimulationWorld) -> Dictionary:
	return _candidate(sim).cars.front()


static func _span(train: SimConsist, segment: Dictionary) -> Vector2:
	var length: float = segment.end_u - segment.start_u
	var lo := maxf(0.0, train.rear_bumper_u() - segment.start_u)
	var hi := minf(length, train.front_bumper_u - segment.start_u)
	return Vector2(lo, hi) if segment.dir > 0 else Vector2(length - hi, length - lo)


static func order_problem(sim: SimulationWorld, quote: Dictionary) -> String:
	if sim.cash < quote.cost:
		return "NO_CASH"
	if absf(sim.player.speed_kmh) > SPEED_LIMIT:
		return "TOO_FAST"
	if sim.player.cars.back().hp <= 0:
		return "TAIL_CHANGED"
	if quote.reserve < 0:
		return "OVERLOAD"
	if quote.after_pickup < 0:
		return "OIL_RESERVE"
	return _space_error(sim)


static func can_attach(sim: SimulationWorld) -> bool:
	return not sim.player.cars.is_empty() and sim.player.cars.back().hp > 0 and _space_error(sim).is_empty()


static func hold_time(order: Dictionary) -> float:
	return HOLD_LIMIT + (6.0 if order.get("priority",false) else 0.0) + float(order.get("extra_hold",0.0))


static func _space_error(sim: SimulationWorld) -> String:
	var shadow := _candidate(sim)
	if shadow.rear_bumper_u() + 0.001 < float(shadow.tape.front().start_u):
		return "NO_TRACK_ROOM"
	for seg: Dictionary in shadow.tape:
		var edge: Dictionary = sim.graph.edges[seg.edge_id]
		var span := _span(shadow, seg)
		for parked in sim.static_consists:
			for part: Dictionary in parked.tape:
				if part.edge_id != seg.edge_id:
					continue
				var occupied := _span(parked, part)
				if span.y > occupied.x and span.x < occupied.y:
					return "NO_TRACK_ROOM"
		if (sim.graph.nodes[edge.from].type == "junction" and span.x <= sim.graph.clearance_radius) or \
				(sim.graph.nodes[edge.to].type == "junction" and edge.length - span.y <= sim.graph.clearance_radius):
			return "UNSAFE_TRACK"
		for bridge in sim.bundle.level.terrain.bridges:
			if bridge.edge_id == seg.edge_id and span.y >= bridge.s_range[0] and span.x <= bridge.s_range[1]:
				return "UNSAFE_TRACK"
	var front := shadow.get_front_bumper_loc(sim.graph)
	var rear := shadow.get_rear_bumper_loc(sim.graph)
	if absf(angle_difference(front.angle, rear.angle)) > deg_to_rad(24.0):
		return "UNSAFE_TRACK"
	return ""


# D and P save immediately on changing the consist, before this frame's delivery step.
static func validate_tail(sim: SimulationWorld) -> bool:
	var order := sim.air_order
	if order.is_empty() or order.stage == "outbound":
		return true
	var tail: Dictionary = sim.player.cars.back()
	if tail.instance_id == order.tail and tail.hp > 0:
		return true
	cancel(sim, "TAIL_CHANGED")
	return false


static func step(sim: SimulationWorld, dt: float) -> void:
	var order := sim.air_order
	var t := float(order.elapsed) + dt
	if order.get("quick", false) and order.stage == "inbound":
		t += minf(dt / QUICK_SCALE, maxf(0.0, 5.0 - order.elapsed)) * (1.0 - QUICK_SCALE)
	if order.stage == "outbound":
		order.elapsed = t
		if t >= 10.0 - 1e-6:
			sim.air_order = {}
		return
	if not validate_tail(sim):
		return
	if t >= 5.0 - 1e-6:
		var quote := escort_quote(sim) if order.get("escort",false) else sim.field_wagon_quote(order.turret_id)
		# Vouchers earned during flight apply to the next reservation.
		if quote.ok:
			quote.cost += Contracts.air_discount(sim) - int(order.get("discount",0))
		if not quote.ok or quote.cost != order.cost:
			cancel(sim, "STALE_QUOTE")
			return
		var reason := order_problem(sim, quote)
		if reason != "":
			var grace := hold_time(order)
			if t < 6.0 and reason in ["UNSAFE_TRACK", "NO_TRACK_ROOM", "TOO_FAST"] and order.held + dt <= grace + 1e-6:
				var normal_limit: float = grace - float(order.get("extra_hold",0.0))
				if order.held <= normal_limit + 1e-6 and order.held + dt > normal_limit + 1e-6:
					sim.skill_note("S07", "延长盘旋 6 秒")
				order.reason = reason
				order.held += dt
				order.elapsed = maxf(5.0, order.elapsed)
				order.stage = "hover"
				return
			cancel(sim, reason)
			return
		order.reason = ""
	order.elapsed = t
	if t < 8.0 - 1e-6:
		if t < 1.0 - 1e-6:
			order.stage = "reserved"
		elif t < 5.0 - 1e-6:
			order.stage = "inbound"
		else:
			order.stage = "hover" if t < 6.0 - 1e-6 else "lowering"
		return
	# Commit the reserved balance and real car together before the checkpoint event.
	order.stage = "outbound"
	var mass_before := sim.train_mass_t()
	sim.player.cars.append(sim._make_wagon_instance("wagon_1slot", order.id, [order.turret_id]))
	sim._coupled_mass(mass_before)
	sim.player._ensure_rear_coverage(sim.graph)
	sim.player.refresh_poses(sim.graph)
	var added: Dictionary = sim.player.cars.back()
	added.turrets[0].world_angle = added.angle
	if order.get("escort",false):
		added.escort = true
		added.role = "contract"
		added.name = "PL10 护卫车（P 站归还）"
		sim.combat_stats.escort_delivered = order.id
	sim.cash -= int(order.cost)
	Contracts.consume_air(sim,order)
	if order.get("quick", false):
		sim.crew.fast_used = true
	sim._update_switch_locks()
	sim._emit("CAR_COUPLED", {"car_instance_id":order.id, "field_purchase":true, "cash":sim.cash})
	sim.save_checkpoint("coupled_%s" % order.id)
