class_name SimGarageValidator
extends RefCounted


static func evaluate_loadout(
	loco_id: String,
	combat_loadout: Array,
	level_doc: Dictionary,
	locos: Dictionary,
	wagons: Dictionary,
	turrets: Dictionary,
	unlocked_level: int = 1,
	all_stock: bool = false,
	rear_loco: bool = false
) -> Dictionary:
	var errors: Array[String] = []
	if not locos.has(loco_id):
		return {"can_depart": false, "errors": ["找不到机车 %s" % loco_id]}

	var loco: Dictionary = locos[loco_id]
	var budget := int(level_doc.get("budget", 0))
	if all_stock:
		# N70P3 三座炮车与最重的三炮位炮合计 3000。
		budget = maxi(budget, 3000)
	# Extra funds are for the player. Escort selection still spends the base allowance.
	var auto_fit_budget := budget
	budget *= maxi(1, int(level_doc.get("player_budget_multiplier", 1)))
	budget += int(level_doc.get("carry",0))
	var max_traction := float(loco.get("max_traction_weight", 0.0))

	if int(loco.get("unlock_level", 1)) > unlocked_level:
		errors.append("%s尚未解锁" % loco["name"])
	var replay: bool = level_doc.get("id") == "level_01_beginning" and unlocked_level > 1
	var loco_cost := 0 if replay and loco.get("issued_on_replay", false) else int(loco.get("cost", 0))
	# 配发只免主机。S16 没有零售标价，增购按备机基价计。
	var rear_loco_cost := roundi(float(loco.get("spare_cost", loco.cost)) * 1.2)
	var total_cost := loco_cost + (rear_loco_cost if rear_loco else 0)
	var consist: Array[Dictionary] = [loco]
	var combat_weight := 0.0
	var empty_slots := 0
	var traction_bonus := 0.0
	var supply_capacity := 0.0
	var freight_reward := 0
	var bounty_reward := 0

	for entry in combat_loadout:
		if not entry is Dictionary or not entry.get("turrets", []) is Array:
			errors.append("车厢配置格式有误")
			continue
		var wid := String(entry.get("wagon_id", ""))
		if not wagons.has(wid):
			errors.append("找不到车厢 %s" % wid)
			continue
		var w: Dictionary = wagons[wid]
		if w.get("role") not in ["combat", "support", "supply", "freight", "bounty", "special", "armor"]:
			errors.append("%s由任务配发" % w["name"])
			continue
		match w.role:
			"supply":
				if loco.propulsion not in w.compatible:
					errors.append("%s无法为%s补给" % [w.name, loco.name])
				else:
					supply_capacity += float(w.capacity)
			"freight":
				freight_reward += int(w.reward)
			"bounty":
				bounty_reward += int(w.reward)
			"special":
				if w.effect == "tractor":
					traction_bonus = maxf(traction_bonus, float(w.power))
		if int(w.get("unlock_level", 1)) > unlocked_level:
			errors.append("%s尚未解锁" % w["name"])
		consist.append(w)
		total_cost += int(w.get("cost", 0))
		combat_weight += float(w.get("weight", 0.0))
		var cap_slots := int(w.get("turret_slots", 0))
		var used_slots := 0
		var mounts: Array = entry.get("turrets", [])
		var next_slot := 0
		for slot in mounts.size():
			var tid := str(mounts[slot])
			if tid.is_empty():
				continue
			if not turrets.has(tid):
				errors.append("找不到炮塔 %s" % tid)
				continue
			var t: Dictionary = turrets[tid]
			if int(t.get("unlock_level", 1)) > unlocked_level:
				errors.append("%s尚未解锁" % t["name"])
			var span := int(t.get("slots_required", 1))
			if slot < next_slot or slot + span > cap_slots:
				errors.append("%s没有足够的连续空位" % w["name"])
			next_slot = slot + span
			used_slots += span
			total_cost += int(t.get("cost", 0))
			combat_weight += float(t.get("weight", 0.0))
		empty_slots += maxi(0, cap_slots - used_slots)

	max_traction += traction_bonus
	var mandatory_weight := 0.0
	var dropoff_car_ids: Dictionary = {}
	for m: Dictionary in level_doc.get("manifest", []):
		if String(m.get("kind", "")) == "dropoff_car":
			dropoff_car_ids[String(m.get("car_instance_id", ""))] = true

	var dropoff_release_weight := 0.0
	for mc: Dictionary in level_doc.get("mandatory_start_cars", []):
		var wid := String(mc.get("wagon_id", ""))
		if wagons.has(wid):
			var car: Dictionary = wagons[wid]
			if mc.get("position_hint") == "front":
				consist.insert(1, car)
			else:
				consist.append(car)
			var ww := float(car.get("weight", 0.0))
			var builtin: Variant = car.get("builtin_turret_id")
			if builtin != null and turrets.has(builtin):
				ww += float(turrets[builtin]["weight"])
			mandatory_weight += ww
			if dropoff_car_ids.has(String(mc.get("instance_id", ""))):
				dropoff_release_weight += ww

	var expected_pickup := float(level_doc.get("expected_pickup_weight", 0.0))
	var depart_weight := combat_weight + mandatory_weight
	var post_dropoff_pickup_weight := depart_weight - dropoff_release_weight + expected_pickup
	var skip_dropoff_weight := depart_weight + expected_pickup

	if total_cost > budget:
		errors.append("资金还差 $%d" % (total_cost - budget))
	if depart_weight > max_traction:
		errors.append("出库超重 %d" % int(depart_weight - max_traction))

	if rear_loco:
		consist.append(loco)
	var train_length := 0.0
	for i in consist.size():
		train_length += float(consist[i]["length"])
		if i + 1 < consist.size():
			train_length += float(consist[i].get("coupler_gap", 10.0))
	var spawn: Dictionary = level_doc.get("player_spawn", {})
	var head_s := float(spawn.get("head_s", 0.0))
	var rear_space := train_length - float(loco.length) * 0.5
	# The longer shunting lead is opt-in. Keep the original start on short consists.
	if spawn.has("max_head_s") and rear_space > head_s:
		head_s = minf(spawn.max_head_s, rear_space + 20.0)
	var fits_track := not spawn.has("head_s") or rear_space <= head_s
	if not fits_track and not level_doc.get("editor_inherit",false):
		errors.append("编组超出出库轨道，请减少车厢")

	return {
		"can_depart": errors.is_empty(),
		"errors": errors,
		"budget": budget,
		"auto_fit_budget": auto_fit_budget,
		"loco_cost": loco_cost,
		"rear_loco": rear_loco,
		"rear_loco_cost": rear_loco_cost,
		"total_cost": total_cost,
		"remaining_budget": budget - total_cost,
		"max_traction_weight": max_traction,
		"supply_capacity": supply_capacity,
		"freight_reward": freight_reward,
		"bounty_reward": bounty_reward,
		"combat_weight": combat_weight,
		"train_length": train_length,
		"head_s": head_s + float(spawn.get("rear_margin",0.0)),
		"fits_track": fits_track,
		"depart_weight": depart_weight,
		"post_dropoff_pickup_weight": post_dropoff_pickup_weight,
		"post_pickup_overloaded": post_dropoff_pickup_weight > max_traction,
		"skip_dropoff_weight": skip_dropoff_weight,
		"skip_dropoff_overloaded": skip_dropoff_weight > max_traction,
		"empty_slots": empty_slots,
	}


static func compare_turret_purchase(
	combat_loadout: Array,
	turret_id: String,
	wagons: Dictionary,
	turrets: Dictionary,
	unlocked_level: int = 1
) -> Dictionary:
	if not turrets.has(turret_id):
		return {"ok": false}
	var t: Dictionary = turrets[turret_id]
	var req_slots := int(t.get("slots_required", 1))
	var t_cost := int(t.get("cost", 0))
	var t_weight := float(t.get("weight", 0.0))

	var fits_existing := false
	var host_wagon_index := -1
	for i in range(combat_loadout.size()):
		var entry: Dictionary = combat_loadout[i]
		var w: Dictionary = wagons.get(String(entry.get("wagon_id", "")), {})
		if int(w.get("unlock_level", 1)) > unlocked_level:
			continue
		var cap := int(w.get("turret_slots", 0))
		var mounted: Array = entry.get("turrets", [])
		var available_from := 0
		for slot in cap:
			if slot < available_from:
				continue
			if slot < mounted.size() and mounted[slot] != "":
				var et: Dictionary = turrets.get(mounted[slot], {})
				available_from = slot + int(et.get("slots_required", 1))
			elif slot - available_from + 1 >= req_slots:
				fits_existing = true
				host_wagon_index = i
				break
		if fits_existing:
			break

	var cheapest_wagon_id := ""
	var cheapest_wagon_cost := 999999
	var cheapest_wagon_weight := 0.0
	for wid: String in wagons.keys():
		var w: Dictionary = wagons[wid]
		if w.get("role") not in ["combat", "armor"]:
			continue
		if int(w.get("unlock_level", 1)) > unlocked_level:
			continue
		if int(w.get("turret_slots", 0)) >= req_slots and int(w.get("cost", 0)) < cheapest_wagon_cost:
			cheapest_wagon_id = wid
			cheapest_wagon_cost = int(w.get("cost", 0))
			cheapest_wagon_weight = float(w.get("weight", 0.0))

	return {
		"ok": true,
		"turret_id": turret_id,
		"slots_required": req_slots,
		"fits_existing_slot": fits_existing,
		"existing_slot_host_index": host_wagon_index,
		"existing_slot_delta_cost": t_cost,
		"existing_slot_delta_weight": t_weight,
		"new_wagon_id": cheapest_wagon_id,
		"new_wagon_total_cost": (t_cost + cheapest_wagon_cost) if cheapest_wagon_id != "" else -1,
		"new_wagon_total_weight": (t_weight + cheapest_wagon_weight) if cheapest_wagon_id != "" else -1.0,
	}
