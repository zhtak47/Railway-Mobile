class_name SimulationWorld
extends RefCounted

const MUStock := preload("res://sim/train/mu_stock.gd")
const MD := preload("res://sim/train/mu_drive.gd")
const Gunnery := preload("res://sim/mission/rail_gunnery.gd")
const Sorties := preload("res://sim/mission/rail_sorties.gd")
const TurretRules := preload("res://sim/mission/turret_rules.gd")
const Traverse := preload("res://sim/mission/turret_traverse.gd")
const MapSkills := preload("res://sim/mission/map_skills.gd")
const RailSkills := preload("res://sim/mission/rail_skills.gd")
const FieldSkills := preload("res://sim/mission/field_skills.gd")
const Catalog := preload("res://sim/train/skill_catalog.gd")
var skill_ids: Dictionary = {}
var skill_state: Dictionary = {}
const Drive := preload("res://sim/train/train_dynamics.gd")
const StoryRun := preload("res://sim/mission/story_run.gd")
const Agreements := preload("res://sim/mission/transport_agreements.gd")
var agreements := Agreements.new()
const ReturnLines := preload("res://sim/mission/return_lines.gd")
const Contracts := preload("res://sim/mission/haul_contracts.gd")
const AirDelivery := preload("res://sim/mission/air_delivery.gd")
const DayClock := preload("res://sim/mission/day_clock.gd")
var weather := preload("res://sim/mission/route_weather.gd").new()
var air_order: Dictionary = {}
var crew := preload("res://sim/train/crew_shift.gd").new()
var structures := preload("res://sim/mission/field_structures.gd").new()
var garrisons := preload("res://sim/mission/front_garrisons.gd").new()

const BUFFER_RETRACT_U := 60.0
const FIELD_REPAIR_COST := 250
const FIELD_TURRETS := ["turret_cannon", "turret_flak", "turret_mg"]
const Valley := preload("res://sim/mission/valley_orders.gd")
const GrandJobs := preload("res://sim/mission/grand_jobs.gd")
const Level01Waves := preload("res://sim/mission/level01_waves.gd")
const DIFFICULTIES := [
	{"name":"常规运输", "size":2, "interval":2.6, "reload":1.35, "damage":0.26},
	{"name":"前线警戒", "size":4, "interval":1.4, "reload":0.86, "damage":0.3},
	{"name":"高危突防", "size":6, "interval":0.86, "reload":0.70, "damage":0.36},
	{"name":"全面封锁", "size":8, "interval":0.60, "reload":0.50, "damage":0.4},
]
const CRASH_KMH := 70.0
const STOP_BOOST := 1.35
const EMPTY_STATS := {
	"air_kills":0, "enemy_buildings":0, "friendly_loss":0, "civil_enemy":0, "civil_player":0,
	"damage_by_car":{}, "name_by_car":{}, "kills":0, "enemy_shots":0, "hits":0, "spawns":0,
	"waves":0, "river":"", "depot":"", "player_shots":0, "cash_earned":0, "bonus_repaired":0.0,
}

var bundle: Dictionary = {}
var difficulty_index: int = 1
var variant: int = 0
var combat_stats: Dictionary = EMPTY_STATS.duplicate(true)
var reinforcements: Array[Dictionary] = []
var western_posts := false
var corridor_posts := false
var long_haul := false
const Threat := preload("res://sim/mission/route_threat.gd")
var threat := Threat.new()
var pursuit := preload("res://sim/mission/pursuit_director.gd").new()
var unlocked_level: int = 1
var salt_stock_level: int = 1
var all_stock := false
var stock_level: int:
	get:
		return CampaignProgress.LAST_LEVEL + 1 if all_stock else maxi(unlocked_level, salt_stock_level)
var graph: SimTrackGraph
var player: SimConsist
var static_consists: Array[SimConsist] = []

var phase: String = "ready"  # ready | playing | won | lost
var failure_reason: String = ""
var sim_time: float = 0.0
var start_hour: float = 12.0
var day_seconds: float = 0.0
var cash: int = 0
var fuel_pct: float = 100.0
var power_kw := 0.0
var burn_per_sec := 0.0
var coasting := false
var last_travel_sign: int = 1
var max_player_x: float = 0.0

var units_per_kmh: float = 2.4
# Expanded routes stretch travel between stops, not rolling stock or shunting distances.
var route_scale := 1.0
var throttle_notches: Array[float] = []
var couple_max_kmh: float = 25.0
var couple_dist: float = 18.0
var fortress_max_kmh: float = 50.0

var manifest_state: Array[Dictionary] = []
var fired_triggers: Dictionary = {}
var collected_bonuses: Dictionary = {}
var active_enemies: Array[Dictionary] = []
var projectiles: Array[Dictionary] = []
var shot_serial := 0
var events: Array[Dictionary] = []
var checkpoints: Array[Dictionary] = []

var _has_aim := false
var aim_world: Vector2 = Vector2(800.0, 450.0):
	set(pos):
		aim_world = pos
		_has_aim = true
var firing_held: bool = false
var emergency_braking := false
var shift_delay := 0.0
var return_switch := ""
var buffer_retry_needed: bool = false
var buffer_retract_anchor_u: float = 0.0
var buffer_retract_sign: int = -1
var _next_uid: int = 1
var _special: Dictionary = {}


# Level bundles load exactly as before by default. A level-specific subclass may
# override this hook to apply that level's local preparation before validation
# and construction (the base level and all existing callers are unchanged).
func _load_level_bundle(level_path: String) -> Dictionary:
	return SimDataLoader.load_bundle(level_path)


## Start hour derived directly from sim_time and the active level config.
func day_hour() -> float:
	return DayClock.hour_at(start_hour, day_seconds, sim_time)


func load_level(
	level_path: String = "res://data/levels/level_01_beginning.json",
	custom_loadout: Array = [],
	loco_id: String = "",
	difficulty_index: int = 1,
	variant: int = 0,
	crew_roles: Array = [],
	run_id: String = "",
	full_corridor: bool = false,
	long_order: bool = false,
	selected_skills: Array = [],
	crew_members: Array = [],
	crew_levels: Array = [],
	pledge_id: String = "",
	story_plan: Dictionary = {},
	rear_loco := false,
	mu_groups: Array = [],
	mu_tier := 0,
	carry: int = 0
) -> Dictionary:
	if difficulty_index < 0 or difficulty_index >= DIFFICULTIES.size() or variant < 0 or variant >= 8:
		return {"ok":false, "errors":["难度或敌军轮次超出范围。"]}
	if not crew_members.is_empty() or not crew_levels.is_empty():
		if not crew.valid_team(crew_members, crew_levels):
			return {"ok":false, "errors":["出发人员或熟练等级无效。"]}
		if crew_roles.size() != 4 or not crew_roles.all(func(mode): return mode is int and mode in [0,1]):
			return {"ok":false, "errors":["请为四名当值人员选定岗位专长。"]}
	var chosen := {}
	for id in selected_skills:
		if not id is String or not Catalog.items().has(id) or chosen.has(id) or chosen.size() >= 30:
			return {"ok":false, "errors":["车队技能配置无效。"]}
		chosen[id] = true
	var new_bundle := _load_level_bundle(level_path)
	if not bool(new_bundle.get("ok", false)):
		return new_bundle

	var level_doc: Dictionary = new_bundle["level"]
	if carry<0: return {"ok":false,"errors":["继承军费无效。"]}
	if carry>0: level_doc["carry"]=carry
	var day_start_value: Variant = level_doc.get("start_hour", DayClock.DEFAULT_START_HOUR)
	var day_length_value: Variant = level_doc.get("day_seconds", DayClock.DEFAULT_DAY_SECONDS)
	var day_error := DayClock.validate_config(day_start_value, day_length_value)
	if not day_error.is_empty():
		return {"ok": false, "errors": [day_error]}
	var loadout_cfg := custom_loadout
	if loco_id.is_empty():
		loco_id = String(level_doc.get("default_loco", "loco_saddle"))
		if custom_loadout.is_empty():
			loadout_cfg = level_doc.get("suggested_starter_loadout", [])
	var eval: Dictionary
	if not mu_groups.is_empty():
		if not loadout_cfg.is_empty() or rear_loco or loco_id!="loco_frog":
			return {"ok":false, "errors":["动车组须整组出车，不能加挂普通战斗车或尾机。"]}
		eval = MUStock.MU.quote(mu_groups,mu_tier)
		if eval.can_depart:
			MUStock.prepare(new_bundle,mu_groups,eval)
			eval.remaining_budget+=carry
	else:
		eval = SimGarageValidator.evaluate_loadout(loco_id,loadout_cfg,level_doc,new_bundle.locos,new_bundle.wagons,new_bundle.turrets,stock_level,all_stock,rear_loco)
	if not bool(eval["can_depart"]):
		return {"ok": false, "errors": eval["errors"]}
	if mu_groups.is_empty() and level_doc.get("editor_inherit",false):
		MUStock.approach(level_doc,eval)
	var scale_doc: Dictionary = new_bundle["scale"]
	var us: Dictionary = scale_doc.get("units_and_speed", {})
	var notches := _drive_notches(us, new_bundle.locos[loco_id])
	if notches.is_empty():
		return {"ok": false, "errors": ["Expected strictly increasing reverse, neutral and forward notches"]}
	bundle = new_bundle
	start_hour = float(day_start_value)
	day_seconds = float(day_length_value)
	bundle.level["start_hour"] = start_hour
	bundle.level["day_seconds"] = day_seconds
	long_haul = long_order and bool(level_doc.get("grand", false))
	self.difficulty_index = difficulty_index
	self.variant = variant
	combat_stats = EMPTY_STATS.duplicate(true)
	if carry>0: combat_stats.carry=carry
	if not mu_groups.is_empty(): combat_stats.mu_manifest=mu_groups.duplicate(true)
	skill_ids = chosen
	skill_state = {}
	if not chosen.is_empty():
		combat_stats.skill_ids = skill_ids
		combat_stats.skill_state = skill_state
	reinforcements.clear()
	throttle_notches = notches
	units_per_kmh = float(us.get("world_units_per_kmh_sec", 2.4))
	route_scale = maxf(1.0, float(level_doc.get("route_scale", 1.0)))
	couple_dist = float(us.get("coupling_contact_distance", 18.0))
	fortress_max_kmh = float(us.get("fortress_buffer_max_kmh", 50.0))

	graph = SimTrackGraph.new()
	var def_clear := float(scale_doc.get("track_visuals", {}).get("turnout_clearance_radius", 60.0))
	graph.build_from_level(level_doc, def_clear)
	if long_haul:
		ReturnLines.install(self)

	cash = int(eval.get("remaining_budget", 0))
	# Report-only counters travel in combat_stats with retries and long hauls.
	# Do not invent an opening balance for saves written before the breakdown.
	combat_stats.account = {"opening":cash, "combat":0, "supplies":0, "passengers":0,
		"air":0, "rebates":0, "repairs":0}
	air_order = {}
	crew.begin(crew_roles, run_id, crew_members, crew_levels)
	fuel_pct = 100.0
	_reset_drive()
	last_travel_sign = 1
	phase = "playing"
	failure_reason = ""
	firing_held = false
	aim_world = Vector2(800.0, 450.0)
	_has_aim = false
	sim_time = 0.0
	max_player_x = 0.0
	fired_triggers.clear()
	collected_bonuses.clear()
	active_enemies.clear()
	projectiles.clear()
	events.clear()
	checkpoints.clear()
	emergency_braking = false
	shift_delay = 0.0
	return_switch = ""
	buffer_retry_needed = false
	buffer_retract_anchor_u = 0.0
	_next_uid = 1

	# Optional freight becomes mandatory once the player accepts the job.
	var p_cars: Array[Dictionary] = []
	var contracts: Array[String] = []
	var cargo_orders := {}
	if mu_groups.is_empty():
		p_cars.append(_make_loco_instance(loco_id))
	else:
		p_cars=MUStock.cars(self,mu_groups,eval)
	var idx := 1
	for item: Dictionary in loadout_cfg:
		var car := _make_wagon_instance(String(item["wagon_id"]), "car_combat_%02d" % idx, item.get("turrets", []))
		if car.role == "freight":
			contracts.append(car.instance_id)
		if car.role in ["freight", "bounty"]:
			cargo_orders[car.instance_id] = car.catalog_id
		p_cars.append(car)
		idx += 1
	for mc: Dictionary in level_doc.get("mandatory_start_cars", []):
		var inst_id := String(mc["instance_id"])
		var w_inst := _make_wagon_instance(String(mc["wagon_id"]), inst_id, [])
		w_inst["mandatory"] = true
		if mu_groups.is_empty() and String(mc.get("position_hint", "tail")) == "front":
			p_cars.insert(1, w_inst)
		else:
			p_cars.append(w_inst)
	if rear_loco:
		var rear := _make_loco_instance(loco_id)
		rear.instance_id = "loco_rear"
		rear.faces_back = true
		p_cars.append(rear)

	var spawn: Dictionary = level_doc["player_spawn"]
	player = SimConsist.new()
	player.initialize_on_edge(
		"player",
		graph,
		String(spawn["edge_id"]),
		float(eval.head_s),
		int(spawn.get("dir", 1)),
		p_cars,
		true
	)
	for car in player.cars:
		for t: Dictionary in car.turrets:
			t.world_angle = car.angle
			t.hull_angle = car.angle
	player.throttle_index = _zero_notch_index()
	if not mu_groups.is_empty(): MD.setup(self)
	_refresh_equipment()

	# Static consists (never trigger buffer on frame 0!)
	static_consists.clear()
	for sc_doc: Dictionary in level_doc.get("static_consists", []):
		var sc_cars: Array[Dictionary] = []
		for c_doc: Dictionary in sc_doc.get("cars", []):
			var ci := _make_wagon_instance(String(c_doc["wagon_id"]), String(c_doc["instance_id"]), [])
			ci["mission_target"] = true
			sc_cars.append(ci)
		var sc := SimConsist.new()
		sc.initialize_on_edge(
			String(sc_doc["id"]),
			graph,
			String(sc_doc["edge_id"]),
			float(sc_doc["head_s"]),
			int(sc_doc.get("dir", 1)),
			sc_cars,
			false
		)
		static_consists.append(sc)

	# Manifest items
	manifest_state.clear()
	for m: Dictionary in level_doc.get("manifest", []):
		var m_copy := m.duplicate(true)
		m_copy["done"] = false
		if m_copy.kind == "arrive_buffer":
			m_copy.carry_cars = m_copy.get("carry_cars", []) + contracts
			if not cargo_orders.is_empty():
				m_copy.cargo_orders = cargo_orders
		manifest_state.append(m_copy)

	western_posts = bool(level_doc.get("grand", false))
	corridor_posts = western_posts and (full_corridor or long_haul)
	threat = Threat.new()
	pursuit.reset()
	# Spawn fixed-position enemies immediately
	for en_doc: Dictionary in level_doc.get("enemies", []):
		if en_doc.has("pos") and not en_doc.has("trigger_x") and not en_doc.has("trigger_event"):
			_spawn_enemy_from_doc(en_doc)
			fired_triggers[String(en_doc["id"])] = true
		elif Level01Waves.is_post(self, en_doc.id):
			_spawn_enemy_from_doc(en_doc, 0.0)
	if western_posts:
		Level01Waves.place_posts(self)

	_update_switch_locks()
	_update_max_player_x()
	if level_doc.get("grand", false):
		if story_plan.is_empty():
			Valley.begin(self)
		GrandJobs.begin(self)
	structures.setup(level_doc.get("grand",false))
	garrisons.setup(self)
	if not skill_ids.is_empty():
		MapSkills.begin(self)
		FieldSkills.begin(self)
	agreements.begin(self, pledge_id)
	StoryRun.begin(self, story_plan)
	save_checkpoint("level_start")
	return {"ok": true, "loadout_eval": eval}


func _drive_notches(units: Dictionary, spec: Dictionary) -> Array[float]:
	var speeds: Array[float] = []
	for speed in units.get("throttle_notches_kmh", []):
		speeds.append(float(speed))
	if not speeds.has(0.0) or speeds[0] >= 0.0 or speeds[-1] <= 0.0:
		return []
	var top := float(spec.max_speed_kmh)
	if spec.has("trait"):
		var first := speeds.find(0.0) + 1
		for i in range(first, speeds.size() - 1):
			speeds[i] = roundf(speeds[i] * top / speeds[-1])
		# Leave one notch for coupling and a second for the final approach.
		speeds[first] = minf(speeds[first], minf(22.0, float(units.get("coupling_max_speed_kmh", 25.0))))
		if first + 1 < speeds.size() - 1:
			speeds[first + 1] = minf(speeds[first + 1], floorf(float(units.fortress_buffer_max_kmh) * 0.9))
	speeds[-1] = top
	for i in range(1, speeds.size()):
		if speeds[i] <= speeds[i - 1]:
			return []
	return speeds


func _zero_notch_index() -> int:
	return throttle_notches.find(0.0)


func _nearest_notch(speed_kmh: float) -> int:
	speed_kmh *= player.cab_sign()
	var best := 0
	for i in range(1, throttle_notches.size()):
		if absf(throttle_notches[i] - speed_kmh) < absf(throttle_notches[best] - speed_kmh):
			best = i
	return best


func _make_turret(tid: String, slot: int, offset: float) -> Dictionary:
	var td: Dictionary = bundle["turrets"][tid]
	return {
		"rail_kind": td.get("rail_kind",""),
		"params": td.get("params", {}),
		"turret_id": tid,
		"effect": String(td.get("effect","")),
		"slot_index": slot,
		"longitudinal_offset": offset,
		"control": String(td["control"]),
		"weight": float(td["weight"]),
		"damage": float(td["damage"]),
		"armor_pierce": float(td.get("armor_pierce", 1.0)),
		"splash_radius": float(td.get("splash_radius", 0.0)),
		"reload_sec": float(td["reload_sec"]),
		"burst_count": int(td.get("burst_count", 1)),
		"burst_interval": float(td.get("burst_interval_sec", 0.0)),
		"burst_left": 0,
		"range": float(td["range"]),
		"projectile_speed": float(td["projectile_speed"]),
		"cooldown": 0.0,
		"stagger_delay": 0.0,
		"world_angle": 0.0,
		"traverse": Traverse.limits(td),
		"turn_speed": 0.0,
	}


# Factory mounts use standard ammunition. Platform and handling affect reach and cycle only.
static func _adjust_loco_mount(turret: Dictionary, spec: Dictionary) -> void:
	if spec.has("mount_reload"):
		turret.reload_sec = spec.mount_reload
		turret.range = spec.mount_range


func _loco_turrets(d: Dictionary) -> Array[Dictionary]:
	var tid: Variant = d.get("builtin_turret_id")
	if tid == null or tid == "":
		return []
	var turret := _make_turret(tid, -1, float(d.get("builtin_offset", 0.0)))
	turret.weight = 0.0  # Factory equipment is already included in the locomotive.
	turret.builtin = true
	_adjust_loco_mount(turret, d)
	if d.get("trait", "") == "relay":
		turret.reload_sec *= 0.8
	return [turret]


func _make_loco_instance(loco_id: String) -> Dictionary:
	var d: Dictionary = bundle["locos"][loco_id]
	return {
		"instance_id": "loco_main",
		"catalog_id": loco_id,
		"kind": "loco",
		"role": "loco",
		"trait": d.get("trait", ""),
		"name": String(d["name"]),
		"hp": float(d["max_hp"]),
		"max_hp": float(d["max_hp"]),
		"weight": 0.0,
		"max_traction_weight": float(d["max_traction_weight"]),
		"max_speed_kmh": float(d["max_speed_kmh"]),
		"base_accel": float(d["base_accel"]),
		"base_brake": float(d["base_brake"]),
		"length": float(d["length"]),
		"coupler_gap": float(d.get("coupler_gap", 10.0)),
		"repair_rate": 0.0,
		"turrets": _loco_turrets(d),
		"smoke_level": 0,
		"hit_flash": 0.0,
		"pos": Vector2.ZERO,
		"angle": 0.0,
	}


func _make_wagon_instance(wagon_id: String, inst_id: String, turret_ids: Array) -> Dictionary:
	var d: Dictionary = bundle["wagons"][wagon_id]
	var mounted: Array[Dictionary] = []
	var offsets: Array = d.get("slot_offsets", [])
	var all_tids: Array = turret_ids.duplicate()
	if d.get("builtin_turret_id", null) != null and String(d["builtin_turret_id"]) != "":
		all_tids.append(String(d["builtin_turret_id"]))
	for i in range(all_tids.size()):
		var tid := String(all_tids[i])
		if not bundle["turrets"].has(tid):
			continue
		var td: Dictionary = bundle["turrets"][tid]
		var span := int(td.get("slots_required", 1))
		var long_off := float(offsets[i]) if i < offsets.size() else 0.0
		if span > 1 and i + span <= offsets.size():
			long_off = 0.0
			for slot in range(i, i + span):
				long_off += float(offsets[slot]) / span
		mounted.append(_make_turret(tid, -1 if span > 1 else i, long_off))
	return {
		"instance_id": inst_id,
		"catalog_id": wagon_id,
		"kind": "wagon",
		"role": String(d.get("role", "combat")),
		"reserve": float(d.get("capacity", 0.0)),
		"name": String(d["name"]),
		"hp": float(d["max_hp"]),
		"max_hp": float(d["max_hp"]),
		"weight": float(d["weight"]),
		"length": float(d["length"]),
		"coupler_gap": float(d.get("coupler_gap", 10.0)),
		"repair_rate": float(d.get("repair_rate", 0.0)),
		"turrets": mounted,
		"smoke_level": 0,
		"hit_flash": 0.0,
		"pos": Vector2.ZERO,
		"angle": 0.0,
	}


func has_skill(id: String) -> bool:
	return skill_ids.has(id)


func skill_cash(amount: int) -> void:
	cash += amount
	combat_stats.cash_earned += amount


func grant_voucher() -> bool:
	if skill_state.get("voucher", false):
		return false
	skill_state.voucher = true
	return true


func skill_note(id: String, detail: String = "") -> void:
	var counts: Dictionary = skill_state.get_or_add("counts", {})
	counts[id] = int(counts.get(id, 0)) + 1
	var message: String = Catalog.items()[id][0]
	if not detail.is_empty():
		message += "  " + detail
	skill_state.last = message
	skill_state.at = sim_time
	events.append({"type":"SKILL_TRIGGERED", "time":sim_time, "id":id, "message":message})


func _emit(ev_type: String, payload: Dictionary = {}) -> void:
	var e := payload.duplicate()
	e["type"] = ev_type
	e["time"] = sim_time
	events.append(e)
	if not skill_ids.is_empty():
		MapSkills.on_event(self,e)
		RailSkills.on_event(self,e)
		FieldSkills.on_event(self,e)
	if ev_type in ["MANIFEST_STEP_DONE","JOB_PAID"]:
		Agreements.on_delivery(self,e)
	if ev_type in ["MANIFEST_STEP_DONE","JOB_PAID","MISSION_WON","ENEMY_KILLED"] and combat_stats.has("story"):
		StoryRun.on_event(self,e)
	if ev_type == "MANIFEST_STEP_DONE":
		crew.station_paid(self, e.manifest_id)
	elif ev_type == "CAR_COUPLED" and e.get("field_purchase", false) and air_order.get("stage") == "outbound" and air_order.id == e.car_instance_id:
		# The charge is committed, and any S05/S13 rebates have already landed.
		crew.air_refund(self, int(air_order.cost) - (cash - int(payload.cash)))
		e.cash = cash
		if combat_stats.has("account"):
			combat_stats.account.air += int(air_order.cost)
			combat_stats.account.rebates += cash - int(payload.cash)
	if combat_stats.has("account"):
		# Count the posted amounts, including the net pickup after fuel exchange.
		match ev_type:
			"ENEMY_KILLED": combat_stats.account.combat += int(e.get("reward_cash",0))
			"BONUS_COLLECTED": combat_stats.account.supplies += int(e.get("amount",0))
			"CAR_DROPPED": combat_stats.account.passengers += int(e.get("transport_bonus",0))
			"FIELD_REPAIRED": combat_stats.account.repairs += int(e.get("cost",0))
	if not corridor_posts:
		return
	match ev_type:
		"MANIFEST_STEP_DONE":
			threat.add("main:"+e.manifest_id, 4, Threat.STATIONS.get(e.manifest_id, "主线交付"), sim_time)
		"BUILDING_LOST":
			if e.side in ["player","ally"] and e.site >= 0:
				threat.add("building:"+str(e.id), 10, "设施损毁", sim_time)
		"WEAPON_FIRED":
			threat.noise(sim_time)


func pop_events() -> Array[Dictionary]:
	var out := events.duplicate()
	events.clear()
	return out


func apply_command(cmd: Dictionary) -> Dictionary:
	var action := String(cmd.get("action", ""))
	if action == "retry_checkpoint":
		var ok := retry_from_checkpoint()
		return {"ok": ok}
	if phase != "playing":
		return {"ok": false, "reason": "NOT_PLAYING"}

	if action == "switch_cab":
		if combat_stats.has("mu_power"):
			if MD.apply_cab(self): return {"ok":true,"target_speed_kmh":0.0}
			return {"ok":false,"reason":"需停稳且备用端可用"}
		if not player.has_rear_loco():
			return {"ok":false, "reason":"NO_REAR_LOCO"}
		player.rear_cab = not player.rear_cab
		# Drive.step brakes through zero. Never move the occupied tape at a turnout.
		return apply_command({"action":"set_speed_kmh", "speed_kmh":player.cab_sign() * throttle_notches[-1]})
	if action == "coast":
		if is_zero_approx(player.speed_kmh):
			return {"ok":false,"reason":"STATIONARY"}
		emergency_braking = false
		coasting = not coasting
		return {"ok":true,"coasting":coasting}
	if action in ["throttle_up", "throttle_down", "set_speed_kmh", "brake", "reverse"]:
		coasting = false
		emergency_braking = action == "brake"
		if emergency_braking:
			shift_delay = 0.0
	match action:
		"haul_contract":
			return Contracts.choose(self, cmd)
		"throttle_up", "throttle_down":
			var change := 1 if action == "throttle_up" else -1
			player.throttle_index = clampi(player.throttle_index + change, 0, throttle_notches.size() - 1)
			player.target_speed_kmh = player.cab_sign() * throttle_notches[player.throttle_index]
			return {"ok": true, "target_speed_kmh": player.target_speed_kmh}
		"set_speed_kmh":
			var want := float(cmd.get("speed_kmh", 0.0))
			if cmd.get("line_forward", false):
				player.rear_cab = false
			player.target_speed_kmh = want
			player.throttle_index = _nearest_notch(want)
			return {"ok": true, "target_speed_kmh": want}
		"brake":
			player.throttle_index = _zero_notch_index()
			player.target_speed_kmh = 0.0
			return {"ok": true}
		"reverse":
			if player.target_speed_kmh * player.cab_sign() < -0.5:
				player.throttle_index = _zero_notch_index()
				player.target_speed_kmh = 0.0
			else:
				player.throttle_index = _nearest_notch(-28.0 * player.cab_sign())
				player.target_speed_kmh = player.cab_sign() * throttle_notches[player.throttle_index]
			return {"ok": true, "target_speed_kmh": player.target_speed_kmh}
		"toggle_switch":
			var nid := String(cmd.get("node_id", ""))
			if nid == "":
				nid = find_nearest_unlocked_or_ahead_junction()
			var target_idx := int(cmd.get("switch_index", -1))
			var res := graph.toggle_switch(nid, target_idx)
			if bool(res.get("ok", false)):
				if nid == return_switch and int(res.switch_index) == return_branch():
					return_switch = ""
				_emit("SWITCH_THROWN", res)
			else:
				_emit("SWITCH_LOCKED_REJECT", {"node_id": nid, "reason": res.get("reason", "")})
			return res
		"aim":
			aim_world = cmd.get("pos", aim_world)
			return {"ok": true}
		"designate":
			var point = cmd.get("pos")
			return {"ok": point is Vector2 and point.is_finite() and Sorties.designate(self, point)}
		"set_firing":
			var was_held := firing_held
			firing_held = bool(cmd.get("held", false))
			if cmd.has("pos"):
				aim_world = cmd["pos"]
			# A press and release may both arrive before the next simulation tick.
			if firing_held and not was_held:
				_trigger_manual_volley()
			return {"ok": true}
		"fire_once":
			if cmd.has("pos"):
				aim_world = cmd["pos"]
			_trigger_manual_volley()
			return {"ok": true}
		"uncouple_tail":
			return _uncouple_player_tail()
		"job_whistle":
			return {"ok":combat_stats.has("operations") and GrandJobs.whistle(self)}
		"couple_manual":
			if combat_stats.has("operations") and not manifest_state[0].done:
				return Valley.passenger_action(self)
			if absf(player.speed_kmh) > couple_max_kmh:
				_emit("COUPLE_SLOW_FIRST", {"limit_kmh":couple_max_kmh})
				return {"ok":false,"reason":"TOO_FAST"}
			var sign := 1 if player.speed_kmh >= 0.0 else -1
			var result := _check_coupling(sign)
			if result == "NO_CONTACT" and is_zero_approx(player.speed_kmh):
				result = _check_coupling(-sign)
			if result == "NO_CONTACT":
				_emit("COUPLE_MISSED")
			return {"ok":result.is_empty(), "reason":result}
		"buy_field_wagon":
			return AirDelivery.reserve(self, cmd)
		"cancel_field_wagon":
			return AirDelivery.cancel(self, "CANCELLED")
		"buy_field_repair":
			var cost := field_repair_cost()
			if cmd.get("cost", cost) != cost or cmd.get("quoted_cash", cash) != cash:
				return {"ok": false, "reason": "STALE_QUOTE"}
			if available_cash() < cost:
				return {"ok": false, "reason": "NO_CASH"}
			var damaged := false
			var selected := -1
			if combat_stats.has("mu_power"):
				selected=mu_repair_group()
				if not mu_repair_needed(): return {"ok":false,"reason":"FULL_HP"}
				var left:float=combat_stats.mu_repair_left[selected]
				var recovered:=MUStock.heal(self,selected,left)
				combat_stats.mu_repair_left[selected]=maxf(0.0,left-recovered)
				damaged=true
			for pc in player.cars:
				if selected>=0: break
				# A wrecked bounty shipment cannot be bought back with a repair.
				if pc.role == "bounty" and pc.hp <= 0:
					continue
				if pc.hp < pc.max_hp:
					damaged = true
					pc["hp"] = float(pc["max_hp"])
			if not damaged and fuel_pct > 99.0:
				return {"ok": false, "reason": "FULL_HP"}
			cash -= cost
			var used_contract: bool = long_haul and Contracts.repair_free(self)
			if used_contract:
				Contracts.consume_repair(self)
			elif Agreements.free_repair(combat_stats):
				combat_stats.pledge.used = true
			elif cost == 0:
				skill_state.erase("voucher")
			_refresh_equipment()
			if selected>=0:
				MD.refuel(self,35.0,selected)
				MD.restock(self,selected)
			else:
				fuel_pct = minf(100.0, fuel_pct + 35.0)
			_emit("FIELD_REPAIRED", {"cash":cash, "cost":cost, "used_contract":used_contract})
			save_checkpoint("field_repair")
			return {"ok": true, "cash": cash}
	return {"ok": false, "reason": "UNKNOWN_ACTION"}


func mu_repair_group() -> int:
	var desired := int(combat_stats.get("mu_repair_target",-1))
	if combat_stats.get("mu_power",[]).size()<2: return 0
	if desired>=0 and desired<combat_stats.mu_power.size(): return desired
	var selected := 0
	var highest := -1.0
	for k in combat_stats.mu_power.size():
		var hp := 0.0
		if combat_stats.mu_repair_left[k]>0:
			for c in MUStock.targets(self,k):
				hp=maxf(hp,1.0-c.hp/c.max_hp)
		var energy := MD.pct(self,k)
		var need := maxf(hp,1.0-energy/100.0 if energy<=85 else 0.0)
		if need>highest:
			highest=need
			selected=k
	return selected


func mu_repair_needed() -> bool:
	if not combat_stats.has("mu_power"): return false
	var k := mu_repair_group()
	return MD.pct(self,k)<=85.0 or (combat_stats.mu_repair_left[k]>0 and not MUStock.targets(self,k).is_empty())


func field_repair_cost() -> int:
	if Agreements.free_repair(combat_stats) or skill_state.get("voucher", false) or (long_haul and Contracts.repair_free(self)):
		return 0
	var ability: String = player.find_loco().get("trait", "")
	var cost := 150 if ability == "service" else (210 if ability == "standard" or ability == "modules" else FIELD_REPAIR_COST)
	return maxi(0, cost - int(_special.get("radio", 0)))


func _refresh_equipment() -> void:
	_special.clear()
	for car in player.cars:
		if car.role == "special" and car.hp > 0:
			var spec: Dictionary = bundle.wagons[car.catalog_id]
			_special[spec.effect] = maxf(_special.get(spec.effect, 0.0), spec.power)
	if combat_stats.has("mu_power"):
		MUStock.refresh(self)
		couple_max_kmh=float(bundle.scale.units_and_speed.get("coupling_max_speed_kmh",25.0))+float(_special.get("crane",0))
		return
	for loco in player.cars:
		if loco.kind != "loco":
			continue
		var spec: Dictionary = bundle.locos[loco.catalog_id]
		if spec.has("tractive_kn"):
			loco.tractive_kn = spec.tractive_kn
			loco.trait = spec.trait
		loco.nominal_limit = spec.max_traction_weight
		loco.mass_t = spec.mass_t
		loco.power_kw = spec.power_kw
		loco.propulsion = spec.propulsion
		loco.max_traction_weight = float(spec.max_traction_weight) + float(_special.get("tractor", 0))
	couple_max_kmh = float(bundle.scale.units_and_speed.get("coupling_max_speed_kmh", 25.0)) + float(_special.get("crane", 0))


func supply_remaining() -> float:
	if combat_stats.has("mu_power"): return MD.supply(self)
	var total := 0.0
	for car in player.cars:
		if car.role == "supply" and car.hp > 0:
			total += float(car.reserve)
	return total


func freight_quote() -> Dictionary:
	var quote := {"freight_count":0, "bounty_count":0, "freight_reward":0, "bounty_reward":0,
		"orders":[], "bounty_lost":0}
	if combat_stats.has("mu_power"): MUStock.quote_cargo(self,quote)
	var orders := {}
	for step in manifest_state:
		if step.has("cargo_orders"):
			orders = step.cargo_orders
			break
	if orders.is_empty():
		# Checkpoints from before stage D only stored the cars themselves.
		for car in player.cars:
			if car.role in ["freight", "bounty"]:
				orders[car.instance_id] = car.catalog_id
	for id: String in orders:
		var spec: Dictionary = bundle.wagons[orders[id]]
		var car := player.get_car_by_instance(id)
		var status := "missing"
		var payout := 0
		if car.is_empty():
			for parked in static_consists:
				car = parked.get_car_by_instance(id)
				if not car.is_empty():
					status = "destroyed" if car.hp <= 0 and not car.get("bounty_abandoned", false) else "dropped"
					break
		elif car.catalog_id == spec.id:
			if car.get("bounty_abandoned", false):
				status = "dropped"
			elif car.hp <= 0:
				status = "destroyed"
			else:
				status = "intact" if car.hp >= car.max_hp else "damaged"
				payout = int(spec.reward)
				if spec.role == "bounty":
					payout = floori(payout * minf(car.hp, car.max_hp) / float(car.max_hp))
				quote[spec.role + "_count"] += 1
				quote[spec.role + "_reward"] += payout
		if spec.role == "bounty" and status in ["destroyed", "dropped", "missing"]:
			quote.bounty_lost += 1
		quote.orders.append({"instance_id":id, "catalog_id":spec.id, "name":spec.name,
			"role":spec.role, "status":status, "hp":car.get("hp", 0.0), "max_hp":spec.max_hp,
			"reward":int(spec.reward), "payout":payout})
	if not skill_ids.is_empty():
		MapSkills.quote(self, quote)
		if has_skill("J13"):
			for order in quote.orders:
				if order.role == "freight" and order.status == "intact":
					order.payout += 180
					quote.freight_reward += 180
					quote.full_bonus = quote.get("full_bonus",0) + 180
	var before_coverage: int = quote.bounty_reward
	crew.adjust_quote(quote)
	if quote.bounty_reward > before_coverage:
		quote.crew_recovery = quote.bounty_reward - before_coverage
	if combat_stats.has("mu_power"): MUStock.cap_awards(quote)
	return quote


func field_wagon_quote(turret_id: String) -> Dictionary:
	if combat_stats.has("mu_power"): return {"ok":false, "reason":"BAD_WAGON"}
	var wagon: Dictionary = bundle["wagons"].get("wagon_1slot", {})
	var turret: Dictionary = bundle["turrets"].get(turret_id, {})
	if wagon.is_empty() or turret.is_empty() or not FIELD_TURRETS.has(turret_id):
		return {"ok": false, "reason": "BAD_WAGON"}
	if int(wagon.unlock_level) > stock_level or int(turret.unlock_level) > stock_level:
		return {"ok": false, "reason": "LOCKED"}
	if int(turret.slots_required) > int(wagon.turret_slots):
		return {"ok": false, "reason": "BAD_WAGON"}
	var cost := int(wagon.cost) + int(turret.cost)
	if long_haul:
		cost -= Contracts.air_discount(self)
	var weight := float(wagon.weight) + float(turret.weight)
	var reserve := float(player.find_loco().max_traction_weight) - player.total_weight() - weight
	return {"ok": true, "cost": cost, "reserve": reserve, "after_pickup": projected_oil_margin(reserve)}


func projected_oil_margin(reserve: float) -> float:
	var after_pickup := reserve
	for m in manifest_state:
		if m.kind == "dropoff_car" and not m.done:
			var car := player.get_car_by_instance(m.car_instance_id)
			after_pickup += SimConsist.car_weight(car)
		if m.kind == "couple_car" and not m.done:
			after_pickup -= float(m.get("pickup_weight", bundle.level.expected_pickup_weight))
			for car in player.cars:
				if car.role == "contract":
					after_pickup += SimConsist.car_weight(car)
	return after_pickup


func available_cash() -> int:
	if air_order.is_empty() or air_order.stage == "outbound":
		return cash
	return cash - int(air_order.cost)


func air_drop_pose() -> Dictionary:
	if air_order.is_empty():
		return {}
	if air_order.stage == "outbound":
		return player.get_car_by_instance(air_order.id)
	return AirDelivery.preview(self)


func get_active_travel_sign() -> int:
	if player == null:
		return 1
	if player.speed_kmh > 0.5:
		return 1
	if player.speed_kmh < -0.5:
		return -1
	if player.target_speed_kmh > 0.5:
		return 1
	if player.target_speed_kmh < -0.5:
		return -1
	return 1 if last_travel_sign >= 0 else -1


func return_branch() -> int:
	if return_switch == "sw_fort_split":
		return 0 if player.has_car_instance("car_oil_01") else 1
	return 1 if return_switch == "sw_yard_1" else 0


func retreat_remaining() -> float:
	if buffer_retry_needed:
		var tip := player.front_bumper_u if buffer_retract_sign < 0 else player.rear_bumper_u()
		return maxf(0.0, BUFFER_RETRACT_U - (tip - buffer_retract_anchor_u) * buffer_retract_sign)
	if return_switch.is_empty():
		return 0.0
	# Measure from the last bumper to clear, including the tank beyond the locomotive.
	var front := player.get_front_bumper_loc(graph)
	var edge: Dictionary = graph.edges[front.edge_id]
	var distance := float(front.raw_s) + graph.clearance_radius
	if edge.to == return_switch:
		return maxf(0.0, distance - float(edge.length))
	for i in graph.nodes.size():
		if edge.from == return_switch:
			return distance
		var trunk: String = graph.nodes[edge.from].trunk
		if trunk.is_empty():
			break
		edge = graph.edges[trunk]
		distance += float(edge.length)
	return 0.0


func _coast_after_retreat() -> void:
	if (player.rear_cab or player.target_speed_kmh >= -28.0) and player.target_speed_kmh < 0.0:
		player.target_speed_kmh = 0.0
		player.throttle_index = _zero_notch_index()


func _update_yard_return(was_occupied := false) -> void:
	var front := player.get_front_bumper_loc(graph)
	match front.edge_id:
		"e_yard_t1", "e_yard_t3":
			return_switch = "sw_yard_1" if front.edge_id == "e_yard_t1" else "sw_yard_2"
		"e_fort_line":
			return_switch = "" if player.has_car_instance("car_oil_01") else "sw_fort_split"
		"e_yard_t2", "e_yard_lead_2", "e_yard_entry":
			if player.has_car_instance("car_oil_01"):
				return_switch = "sw_fort_split"
		_:
			if front.edge_id != "e_east_neck":
				return_switch = ""
	if return_switch.is_empty() or player.speed_kmh >= 0.0:
		return
	var junction: Dictionary = graph.nodes[return_switch]
	if front.edge_id == junction.trunk and junction.locked_by == "":
		if was_occupied:
			_coast_after_retreat()
			_emit("TURNOUT_CLEARED", {"node_id":return_switch})
		if junction.switch_index == return_branch():
			return_switch = ""


func find_nearest_unlocked_or_ahead_junction() -> String:
	if player == null or graph == null or player.tape.is_empty():
		return ""
	if return_switch != "":
		return return_switch
	var tsign := get_active_travel_sign()
	var lead_u := player.front_bumper_u if tsign > 0 else player.rear_bumper_u()
	var loc := player.locate_u(graph, lead_u)
	var cur_eid := String(loc.get("edge_id", ""))
	if cur_eid != "" and graph.edges.has(cur_eid):
		var walk_dir := int(loc.get("dir", 1)) if tsign > 0 else -int(loc.get("dir", 1))
		var raw_s := float(loc.get("raw_s", 0.0))
		var elen := graph.get_edge_length(cur_eid)
		var rem_on_edge := (elen - raw_s) if walk_dir >= 0 else raw_s
		var dist_acc := maxf(0.0, rem_on_edge)
		var first_unlocked_any := ""
		var first_locked_ahead := ""
		var visited: Dictionary = {}
		var guard := 0
		var horizon := 9200.0 * route_scale if bundle.level.get("grand", false) else 2000.0
		while dist_acc <= horizon and guard < 24:
			guard += 1
			var exit_nid := graph.get_exit_node(cur_eid, walk_dir)
			if not graph.nodes.has(exit_nid):
				break
			var nd: Dictionary = graph.nodes[exit_nid]
			if String(nd["type"]) == "junction" and not nd.get("return_closed",false):
				var is_locked := String(nd["locked_by"]) != ""
				if is_locked:
					if first_locked_ahead == "":
						first_locked_ahead = exit_nid
				else:
					if first_unlocked_any == "":
						first_unlocked_any = exit_nid
					# Unlocked facing-point split (approaching from trunk) is top priority!
					if String(nd["trunk"]) == cur_eid:
						return exit_nid
			var visit_key := "%s:%d" % [cur_eid, walk_dir]
			if visited.has(visit_key):
				break
			visited[visit_key] = true
			var step := graph.step_across_node(exit_nid, cur_eid, false)
			if bool(step.get("blocked", true)):
				break
			cur_eid = String(step["edge_id"])
			walk_dir = int(step["dir"])
			dist_acc += graph.get_edge_length(cur_eid)
		if first_unlocked_any != "":
			return first_unlocked_any
		if first_locked_ahead != "":
			return first_locked_ahead

	var loco := player.find_loco()
	var ref_pos: Vector2 = loco.get("pos", Vector2.ZERO)
	var best_id := ""
	var best_dist := 520.0
	for nid: String in graph.nodes.keys():
		var n: Dictionary = graph.nodes[nid]
		if String(n["type"]) != "junction" or n.get("return_closed",false) or String(n["locked_by"]) != "":
			continue
		var d := ref_pos.distance_to(n["pos"])
		if d < best_dist:
			best_dist = d
			best_id = nid
	return best_id


func is_overloaded() -> bool:
	var loco := player.find_loco()
	if loco.is_empty():
		return true
	return player.total_weight() > float(loco["max_traction_weight"])


func _reset_drive() -> void:
	coasting = false
	power_kw = 0.0
	burn_per_sec = 0.0


func drive_preview(spec: Dictionary, load_weight: float, tractor_bonus := 0.0, brake_bonus := 0.0, rear_loco := false) -> Dictionary:
	return Drive.preview(spec, load_weight, tractor_bonus, brake_bonus, rear_loco)


func train_mass_t() -> float:
	if combat_stats.has("mu_power"): return MD.mass(self)
	var loco := player.find_loco()
	return Drive.mass(loco, player.total_weight()) + (float(loco.mass_t) if player.has_rear_loco() else 0.0)


func rated_power_kw() -> float:
	if combat_stats.has("mu_power"): return MD.power(self)
	return player.find_loco().power_kw + float(_special.get("tractor",0)) * Drive.AUX_KW


# Collision stops and mission transitions can occur after the last drive
# tick. A live dispatch resume restores velocity in its controller.
func _force_standstill(resuming := false) -> void:
	player.speed_kmh = 0.0
	player.target_speed_kmh = 0.0
	player.throttle_index = _zero_notch_index()
	if not resuming:
		if combat_stats.has("mu_power"): MD.stop(self)
		var loco := player.find_loco()
		if not loco.is_empty():
			loco.drive_build = 0.0
			loco.brake_build = 0.0
			loco.drive_effort = 0.0
			loco.brake_effort = 0.0


func current_effective_accel_kmh_s(braking: bool, effort := 1.0) -> float:
	if combat_stats.has("mu_power"): return MD.accel(self,braking,effort)
	# effort is the R11 build state used by Drive.step. Omitting it keeps the
	# original full-pressure/full-traction preview used by garage and HUD code.
	var scale := clampf(effort, 0.0, 1.0)
	var loco := player.find_loco()
	if loco.is_empty():
		return (40.0 if braking else 0.0) * scale
	var weight := player.total_weight()
	var mass_t := train_mass_t()
	var speed := absf(player.speed_kmh)
	var aux := float(_special.get("tractor",0))
	if braking:
		return Drive.service(loco,mass_t,speed,aux,_special.get("brake",0.0)) * crew.brake_factor(speed, emergency_braking, weather.stop_factor(self)) * scale
	if fuel_pct <= 0.0:
		return 0.0
	var ratio := weight / maxf(1.0, loco.max_traction_weight)
	var accel := Drive.pull(loco,mass_t,speed,aux,ratio,player.target_speed_kmh * player.cab_sign() < 0.0)
	if not crew.roles.is_empty() and crew.roles[1] == 1 and speed < 20.0 and ratio >= 0.75:
		accel *= 1.08
	if has_skill("M10") and ratio > 1.0 and skill_state.get("boost", false) and speed < 10.0:
		accel *= 1.4
	return accel * crew.traction_factor(speed, ratio) * scale


func stopping_distance_u(emergency := false, forecast_wet := -1.0) -> float:
	# R11: integrate the same build-up and 30 km/h rate change as Drive.step.
	# This is a short closed-form calculation, not a second physics simulation.
	var loco := player.find_loco()
	if is_zero_approx(player.speed_kmh) or loco.is_empty():
		return 0.0
	return Drive.stopping_distance_u(self, loco, emergency, forecast_wet)


func _coupled_mass(previous_mass: float) -> void:
	# A standing vehicle contributes mass but no longitudinal momentum.
	player.speed_kmh *= previous_mass / train_mass_t()
	var loco := player.find_loco()
	loco.regen_credit = float(loco.get("regen_credit", 0.0)) * previous_mass / train_mass_t()


func _released_mass(previous_mass: float) -> void:
	var loco := player.find_loco()
	loco.regen_credit = float(loco.get("regen_credit",0.0)) * train_mass_t() / previous_mass


func _feed_engine(loco: Dictionary, dt: float) -> void:
	# Draw from the nearest live tender first. A transfer starts after a one-point deficit.
	for car in player.cars:
		if car.role != "supply" or car.hp <= 0 or car.reserve <= 0:
			continue
		var spec: Dictionary = bundle.wagons[car.catalog_id]
		if bundle.locos[loco.catalog_id].propulsion not in spec.compatible:
			continue
		if has_skill("M08") and not car.get("feeding", false):
			if fuel_pct > 25.0:
				break
			skill_note("M08", "接通后备车")
		if fuel_pct > 99.0 and not car.get("feeding", false):
			break
		var amount := minf(minf(car.reserve, spec.transfer_rate * dt), 100.0 - fuel_pct)
		if amount > 0 and car.reserve == spec.capacity:
			_emit("SUPPLY_STARTED", {"name": car.name})
		car.reserve -= amount
		fuel_pct += amount
		car.feeding = fuel_pct < 100.0 and car.reserve > 0
		if car.reserve <= 0:
			_emit("SUPPLY_EMPTY", {"name": car.name})
		break


func tick(dt: float) -> void:
	if phase != "playing" or dt <= 0.0:
		return
	var rem := minf(dt, 0.25)
	var step_dt := 1.0 / 60.0
	while rem > 1e-6 and phase == "playing":
		var h := minf(rem, step_dt)
		# Resolve the 5 s boundary even if the next call ends just after it.
		if corridor_posts and not threat.reports.is_empty():
			for report: Dictionary in threat.reports.values():
				var remaining: float = report.deadline - sim_time
				if remaining > Threat.EPS:
					h = minf(h, remaining)
		_step_fixed(h)
		rem -= h


# Brake for a standing cut on the selected track, never for a parallel siding.
# Hold the shunting notch even as the stopping distance shrinks.
func _guard_coupling() -> void:
	if static_consists.is_empty() or not player.has_rear_loco():
		return
	var sign_dir := player.cab_sign()
	var slow := minf(22.0, couple_max_kmh)
	if player.target_speed_kmh * sign_dir <= slow:
		return
	var look := stopping_distance_u() + couple_dist + 48.0
	for parked in static_consists:
		if parked.no_auto_couple or parked.cars.is_empty():
			continue
		for tip in [parked.get_front_bumper_loc(graph), parked.get_rear_bumper_loc(graph)]:
			if player.distance_ahead(graph, sign_dir, tip.edge_id, tip.raw_s, look) <= look:
				player.target_speed_kmh = slow * sign_dir
				player.throttle_index = _nearest_notch(player.target_speed_kmh)
				return


func _step_fixed(dt: float) -> void:
	var day_from: float = sim_time
	sim_time += dt
	# Clock notices are observational. Do not move the physics clock back
	# to a boundary or send a synthetic action through reward handlers.
	if day_seconds > 0.0 and DayClock.quarter(start_hour,day_seconds,day_from) != DayClock.quarter(start_hour,day_seconds,sim_time):
		for notice: Dictionary in DayClock.phase_events_between(start_hour,day_seconds,day_from,sim_time):
			notice.type = "DAY_PHASE"
			events.append(notice)
	for c in player.cars:
		if float(c["hit_flash"]) > 0.0:
			c["hit_flash"] = maxf(0.0, float(c["hit_flash"]) - dt)

	# 1. Speed & traction physics
	var loco := player.find_loco()
	var prev_speed_kmh := player.speed_kmh
	_guard_coupling()
	Drive.step(self, loco, dt)
	if player.speed_kmh > 0.5:
		last_travel_sign = 1
	elif player.speed_kmh < -0.5:
		last_travel_sign = -1

	# 2. Advance consist along u-tape
	var du := 0.5 * (prev_speed_kmh + player.speed_kmh) * units_per_kmh * dt
	var move_res := player.advance_distance(graph, du)
	Gunnery.drive(self,prev_speed_kmh,du,not move_res.blocked.is_empty())
	for ev: Dictionary in move_res["events"]:
		_emit(String(ev["type"]), ev)

	# Check signed buffer retract reset (>= 60u strictly away from the contacted stopblock)
	if buffer_retry_needed and retreat_remaining() <= 0.0:
		buffer_retry_needed = false
		_coast_after_retreat()
		_emit("BUFFER_REARMED", {})

	# 3. Buffer / End node contact handling (using pre-clamp impact speed!)
	var blocked: Dictionary = move_res["blocked"]
	if not blocked.is_empty():
		var impact_kmh := absf(player.speed_kmh)
		coasting = false
		_force_standstill()
		if String(blocked.get("node_type", "")) in ["buffer", "end"]:
			_handle_buffer_contact(String(blocked["node_id"]), impact_kmh, int(blocked.get("travel_sign", 1)))
			if phase != "playing":
				return

	# 4. Update switch occupancy locks
	var was_occupied: bool = return_switch != "" and graph.nodes[return_switch].locked_by == player.id
	_update_switch_locks()
	_update_yard_return(was_occupied)

	# 5. Physical coupling, dropoff zones, bonuses & wave triggers
	_check_coupling()
	if phase != "playing":
		return
	if combat_stats.has("operations"):
		Valley.guard_platform(self)
	else:
		_check_dropoff_zones()
	if not skill_ids.is_empty():
		MapSkills.tick(self, dt)
		RailSkills.tick(self, dt)
	_check_bonuses()
	_update_max_player_x()
	agreements.travel(self)
	_check_enemy_triggers()
	if bundle.level.get("grand", false):
		GrandJobs.step(self, dt)
		if long_haul:
			_service_returns()

	if combat_stats.has("story"):
		StoryRun.tick(self, dt)

	# 6. Support repair car & combat simulation
	_step_support_repairs(dt)
	garrisons.step(self,dt)
	_step_player_weapons(dt)
	_step_enemies(dt)
	if not skill_ids.is_empty():
		FieldSkills.tick(self, dt)
	_step_projectiles(dt)
	if corridor_posts and phase == "playing":
		var interrupted := threat.interrupted
		threat.step(sim_time, active_enemies)
		if threat.level == 5 and threat.interrupted > interrupted:
			# One radio window per tick, even if several patrols lose contact.
			# Cap the delay without pulling a previously scheduled wave forward.
			var due := maxf(sim_time, pursuit.next_wave) + Threat.WINDOW
			pursuit.next_wave = maxf(pursuit.next_wave, minf(due, sim_time + pursuit.INTERVAL[5]))
		pursuit.step(self, threat.level, threat.score)
	_update_smoke_states()
	if not air_order.is_empty():
		AirDelivery.step(self, dt)
	if combat_stats.has("mu_power") and phase=="playing":
		if not MD.has_cab(self):
			_fail_mission("全部驾驶端已损毁，无法接管。")
		elif is_zero_approx(player.speed_kmh) and air_order.is_empty() and not MD.ready(self,true):
			_fail_mission("全列失去牵引，已无法补能或修复。")
	elif phase == "playing" and fuel_pct <= 0.0 and is_zero_approx(player.speed_kmh) and air_order.is_empty() and cash < field_repair_cost():
		_fail_mission("能源耗尽，资金不足以抢修补给。请从检查点重试，或在整备库加挂补给车。")


func _update_switch_locks() -> void:
	for nid: String in graph.nodes.keys():
		var n: Dictionary = graph.nodes[nid]
		if String(n["type"]) != "junction":
			continue
		var holder := ""
		if player.overlaps_node_clearance(graph, nid, graph.clearance_radius):
			holder = player.id
		else:
			for sc in static_consists:
				if sc.overlaps_node_clearance(graph, nid, graph.clearance_radius):
					holder = sc.id
					break
		n["locked_by"] = holder
	if long_haul:
		ReturnLines.step(self)


func _handle_buffer_contact(node_id: String, impact_kmh: float, travel_sign: int) -> void:
	if phase != "playing":
		return
	_emit("BUFFER_CONTACT", {"node_id": node_id, "speed_kmh": impact_kmh})
	if impact_kmh >= CRASH_KMH:
		_fail_mission("以 %.1f km/h 撞上止挡，列车脱轨。请在进站前降档，必要时按空格急停。" % impact_kmh)
		return

	# Check if this buffer is a finish_buffer zone
	var finish_zone: Dictionary = {}
	for z: Dictionary in bundle["level"].get("zones", []):
		if String(z.get("type", "")) == "finish_buffer" and String(z.get("node_id", "")) == node_id:
			finish_zone = z
			break

	if not finish_zone.is_empty():
		var zid := String(finish_zone["id"])
		var limit_kmh := float(finish_zone.get("max_speed_kmh", fortress_max_kmh))
		# Verify required manifest items (other than arrive_buffer) and carry_cars
		var missing := false
		for m in manifest_state:
			if String(m.get("kind", "")) == "arrive_buffer" and String(m.get("zone_id", "")) == zid:
				var signed: Dictionary = m.get("cargo_orders", {})
				for req_car_var in m.get("carry_cars", []):
					var car := player.get_car_by_instance(String(req_car_var))
					if car.is_empty() or car.hp <= 0 or (signed.has(req_car_var) and car.catalog_id != signed[req_car_var]):
						missing = true
			elif bool(m.get("required", true)) and not bool(m.get("done", false)):
				missing = true
		if missing:
			_emit("MANIFEST_INCOMPLETE", {"node_id": node_id})
			return
		if buffer_retry_needed:
			_emit("BUFFER_REJECTED", {"node_id": node_id, "code": "RETRACT_REQUIRED", "speed_kmh": impact_kmh, "limit_kmh": limit_kmh})
			return
		if impact_kmh >= limit_kmh:
			buffer_retry_needed = true
			buffer_retract_sign = -1 if travel_sign >= 0 else 1
			buffer_retract_anchor_u = player.front_bumper_u if travel_sign >= 0 else player.rear_bumper_u()
			_emit("BUFFER_REJECTED", {"node_id": node_id, "code": "TOO_FAST", "speed_kmh": impact_kmh, "limit_kmh": limit_kmh})
			return
		for m in manifest_state:
			if String(m.get("kind", "")) == "arrive_buffer" and String(m.get("zone_id", "")) == zid:
				m["done"] = true
		if long_haul:
			Contracts.finish(self)
		if combat_stats.has("operations"):
			Valley.sign(self, impact_kmh)
		if corridor_posts:
			# A deadline on the arrival tick counts. Later calls cannot outlive the trip.
			threat.step(sim_time,active_enemies)
			threat.reports.clear()
			threat.add("main:m_deliver_fort", 4, Threat.STATIONS.m_deliver_fort, sim_time)
		air_order = {}
		phase = "won"
		var receipt := freight_quote()
		cash += receipt.freight_reward + receipt.bounty_reward
		receipt.merge({"node_id": node_id, "arrival_speed_kmh": impact_kmh, "limit_kmh": limit_kmh})
		_emit("MISSION_WON", receipt)
		return

	# Regular yard buffer stop: apply light impact damage if too fast
	var node_doc: Dictionary = graph.nodes.get(node_id, {})
	var yard_lim := float(node_doc.get("max_arrival_kmh", 25.0))
	if impact_kmh > yard_lim and not player.cars.is_empty():
		var lead_car: Dictionary = player.cars[0] if travel_sign >= 0 else player.cars.back()
		_damage_player_car(lead_car, (impact_kmh - yard_lim) * 0.6)


func _check_coupling(manual_end := 0) -> String:
	if static_consists.is_empty() or (absf(player.speed_kmh) < 0.05 and manual_end == 0):
		return "NO_CONTACT"

	for idx in range(static_consists.size() - 1, -1, -1):
		var sc := static_consists[idx]
		if sc.no_auto_couple and manual_end == 0:
			continue
		if sc.cars.is_empty():
			continue
		if sc.no_auto_couple and sc.cars[0].get("mandatory", false):
			continue
		var sc_f := sc.get_front_bumper_loc(graph)
		var sc_r := sc.get_rear_bumper_loc(graph)
		var direction := manual_end if manual_end != 0 else (1 if player.speed_kmh > 0.0 else -1)
		var d_f := player.distance_ahead(graph, direction, sc_f.edge_id, sc_f.raw_s, couple_dist)
		var d_r := player.distance_ahead(graph, direction, sc_r.edge_id, sc_r.raw_s, couple_dist)
		if minf(d_f, d_r) > couple_dist:
			continue
		var moving_forward := direction > 0

		var approach_kmh := absf(player.speed_kmh)
		if approach_kmh >= CRASH_KMH:
			_fail_mission("列车以 %.1f km/h 撞上待挂车辆，已脱轨。接挂前请减速至 %s km/h 以内。" % [approach_kmh, String.num(couple_max_kmh)])
			return "CRASH"
		if approach_kmh > couple_max_kmh:
			coasting = false
			_force_standstill()
			var hit_car: Dictionary = player.cars[0] if moving_forward else player.cars.back()
			_damage_player_car(hit_car, 8.0)
			_emit("COUPLE_TOO_FAST", {"speed_kmh": approach_kmh, "limit_kmh": couple_max_kmh})
			return "TOO_FAST"

		# Valid coupling! Merge cars without teleporting existing player cars
		var added_cars := sc.cars.duplicate(true)
		if (moving_forward and d_f < d_r) or (not moving_forward and d_r < d_f):
			added_cars.reverse()
		var join_car: Dictionary = added_cars.back() if moving_forward else player.cars.back()
		var add_span := sc.total_length() + float(join_car.get("coupler_gap", 10.0))
		var stop := player.stop_ahead(graph, direction, add_span)
		if not stop.is_empty() and float(stop.distance) + 0.001 < add_span:
			coasting = false
			_force_standstill()
			_emit("COUPLE_NO_SPACE", {})
			return "NO_SPACE"
		var mass_before := train_mass_t()
		if moving_forward:
			player.extend_tape_forward_for_coupling(graph, add_span)
			var merged: Array[Dictionary] = []
			merged.append_array(added_cars)
			merged.append_array(player.cars)
			player.cars = merged
			player.front_bumper_u += add_span
			player._ensure_rear_coverage(graph)
		else:
			# Backing into sc: append onto tail; front_bumper_u stays unchanged!
			player.cars.append_array(added_cars)
			player._ensure_rear_coverage(graph)

		static_consists.remove_at(idx)
		var approach := player.speed_kmh
		_coupled_mass(mass_before)
		if has_skill("M14") and absf(approach) <= 12.0 and added_cars.any(func(car): return car.instance_id == "car_oil_01"):
			_force_standstill()
			player.find_loco().regen_credit = 0.0
			skill_note("M14", "接挂停车")
		player.refresh_poses(graph)
		_refresh_equipment()
		_update_switch_locks()

		for c in added_cars:
			var cid := String(c["instance_id"])
			if cid == "car_oil_01":
				if player.target_speed_kmh * direction > 0.0:
					player.target_speed_kmh = 0.0
					player.throttle_index = _zero_notch_index()
				if combat_stats.has("operations"):
					Valley.oil_loaded(self, approach)
				if AirDelivery.release_escort(self):
					_update_switch_locks()
					_emit("ESCORT_RETURNED")
				_update_yard_return()
			_emit("CAR_COUPLED", {"car_instance_id": cid, "at_front":moving_forward, "overloaded": is_overloaded()})
			if is_overloaded():
				_emit("TRAIN_OVERLOADED", {"weight": player.total_weight()})
			_fire_event_enemies_once("CAR_COUPLED:%s" % cid)
			var saved_cp := false
			for m in manifest_state:
				if not bool(m["done"]) and String(m.get("kind", "")) == "couple_car" and String(m.get("car_instance_id", "")) == cid:
					m["done"] = true
					_emit("MANIFEST_STEP_DONE", {"manifest_id": String(m["id"])})
					saved_cp = true
			if saved_cp:
				save_checkpoint("coupled_%s" % cid)
		return ""
	return "NO_CONTACT"


func _check_dropoff_zones() -> void:
	for z: Dictionary in bundle["level"].get("zones", []):
		if String(z.get("type", "")) != "dropoff":
			continue
		var target_id := String(z.get("target_car_id", ""))
		if target_id == "":
			continue
		var car_idx := -1
		for i in range(player.cars.size()):
			if String(player.cars[i]["instance_id"]) == target_id:
				car_idx = i
				break
		if car_idx < 0:
			continue
		drop_car_by_index(car_idx, true, String(z["id"]))


func _service_returns() -> void:
	var lines: Dictionary = combat_stats.return_lines
	var haul: Dictionary = combat_stats.haul
	if lines.a == "running" and not haul.has("bond") and manifest_state[0].done:
		if player.find_loco().edge_id == "e_return_a" and player.find_loco().raw_s >= 600:
			var bond := 0 if Contracts.deposit_free(self) else 100
			if available_cash() >= bond and add_contract_car("contract_empty"):
				cash -= bond
				haul.bond = bond
				GrandJobs._notice(self, "河西空车已挂妥，交车后领取抢修件。" if bond == 0 else "河西空车已挂妥，暂扣 $100。交车退押金并领取抢修件。")
			else:
				haul.bond = -1
				GrandJobs._notice(self, "押金、车尾或牵引余量不足。联络线仍可通行。")
	elif lines.a in ["done","skipped"] and haul.get("bond",-1) >= 0:
		var intact: bool = lines.a == "done" and player.get_car_by_instance("contract_empty").get("hp",0) > 0
		release_contract_car("contract_empty")
		cash += haul.bond
		haul.erase("bond")
		var repaired := 0.0
		if intact:
			for car in player.cars:
				if car.hp > 0:
					var gain := minf(car.max_hp - car.hp, 24)
					car.hp += gain
					repaired += gain
			combat_stats.bonus_repaired += repaired
		GrandJobs._notice(self, "河西空车交清，押金结清。抢修件已用，全列恢复 %d。" % roundi(repaired) if intact else "空车未完好送达，押金已退，未领到抢修件。")
	if lines.b == "running" and not haul.has("work_party") and player.find_loco().edge_id == "e_return_b" and player.find_loco().raw_s >= 600:
		haul.work_party = add_contract_car("contract_crew")
		GrandJobs._notice(self, "工程队已上车，回到新仓可延长吊运等候。" if haul.work_party else "车尾无法增挂，工程队留站。仍可绕行。")
	elif lines.b in ["done","skipped"] and haul.get("work_party",false):
		var intact: bool = lines.b == "done" and player.get_car_by_instance("contract_crew").get("hp",0) > 0
		release_contract_car("contract_crew")
		haul.work_party = false
		if intact and haul.get("window",false):
			cash += 120
			combat_stats.cash_earned += 120
			combat_stats.job_cash += 120
			GrandJobs._notice(self, "已有吊运优先权，新仓另付工程人员车费 $120。下一站油库。")
		elif intact:
			haul.window = true
			GrandJobs._notice(self, "工程队到站，下次吊运多等 6 秒。退清后前往油库。")
		else:
			GrandJobs._notice(self, "工程队未送达，吊运照常。下一站油库。")


func add_contract_car(id: String) -> bool:
	if not long_haul or player.has_car_instance(id) or not air_order.is_empty() or not AirDelivery.can_attach(self):
		return false
	var car := _make_wagon_instance("wagon_1slot", id, [])
	if player.total_weight() + car.weight > player.find_loco().max_traction_weight:
		return false
	car.role = "contract"
	car.name = CONTRACT_NAMES.get(id, "加挂车辆")
	var mass_before := train_mass_t()
	player.cars.append(car)
	_coupled_mass(mass_before)
	player._ensure_rear_coverage(graph)
	player.refresh_poses(graph)
	_refresh_equipment()
	return true


func release_contract_car(id: String) -> bool:
	var car := player.get_car_by_instance(id)
	if car.get("role") != "contract":
		return false
	var mass_before := train_mass_t()
	player.cars.erase(car)
	_released_mass(mass_before)
	player.refresh_poses(graph)
	_refresh_equipment()
	AirDelivery.validate_tail(self)
	return true


func _can_drop_car(car: Dictionary, zone_id: String) -> bool:
	if zone_id == "z_pax_drop" and combat_stats.has("operations") and (not is_zero_approx(player.speed_kmh) or not is_zero_approx(player.target_speed_kmh)):
		return false
	if car.has("mu_group") or car.kind == "loco" or car.role in ["freight","contract"]:
		return false
	for step in manifest_state:
		if step.done:
			continue
		if car.instance_id in step.get("carry_cars", []):
			return false
		if step.get("car_instance_id") == car.instance_id and (step.kind != "dropoff_car" or step.zone_id != zone_id):
			return false
	if zone_id.is_empty():
		return true
	for zone in bundle.level.zones:
		if zone.id == zone_id and zone.type == "dropoff" and zone.target_car_id == car.instance_id:
			return car.hp > 0 and car.edge_id == zone.edge_id and car.raw_s >= zone.s_range[0] \
				and car.raw_s <= zone.s_range[1] and absf(player.speed_kmh) <= zone.get("max_speed_kmh", 95.0)
	return false


func drop_car_by_index(car_idx: int, lock_no_auto_couple: bool, zone_id: String = "") -> bool:
	if phase != "playing" or car_idx < 0 or car_idx >= player.cars.size():
		return false
	var c: Dictionary = player.cars[car_idx]
	if not _can_drop_car(c, zone_id):
		return false
	Sorties.retire(self,c)

	# 1. Capture exact track pose BEFORE removing from player consist
	var c_eid := String(c["edge_id"])
	var c_dir := int(c["dir"])
	var c_raw_s := float(c["raw_s"])
	var elen := graph.get_edge_length(c_eid)
	var s_along := c_raw_s if c_dir >= 0 else (elen - c_raw_s)
	var cid := String(c["instance_id"])
	var abandon_bounty: bool = c.role == "bounty" and c.hp > 0 and not c.get("bounty_abandoned", false)
	if abandon_bounty:
		# A manually re-coupled wagon still carries its cancellation through checkpoints.
		c.bounty_abandoned = true

	# 2. Remove from player consist & preserve continuity without jumping loco
	var removed_len := float(c["length"]) + float(c.get("coupler_gap", 10.0))
	var mass_before := train_mass_t()
	player.cars.remove_at(car_idx)
	_released_mass(mass_before)
	_refresh_equipment()
	if car_idx == 0 and not player.cars.is_empty():
		player.front_bumper_u -= removed_len
	player.refresh_poses(graph)

	# 3. Spawn stationary consist on track
	var sc := SimConsist.new()
	var dropped_list: Array[Dictionary] = [c.duplicate(true)]
	sc.initialize_on_edge("dropped_%s_%d" % [cid, _next_uid], graph, c_eid, s_along, c_dir, dropped_list, false)
	_next_uid += 1
	sc.no_auto_couple = lock_no_auto_couple
	static_consists.append(sc)
	_update_switch_locks()

	var completed_step := false
	for m in manifest_state:
		if not bool(m["done"]) and String(m.get("kind", "")) == "dropoff_car" and String(m.get("car_instance_id", "")) == cid:
			if String(m.get("zone_id", "")) == zone_id:
				m["done"] = true
				completed_step = true
				_emit("MANIFEST_STEP_DONE", {"manifest_id": String(m["id"])})
	var bonus := 0
	if completed_step and c.role == "mission_passenger" and player.find_loco().get("trait", "") == "reserve":
		bonus = 300
		cash += bonus
		combat_stats.cash_earned += bonus
	_emit("CAR_DROPPED", {"car_instance_id": cid, "zone_id": zone_id,
		"new_weight": player.total_weight(), "transport_bonus": bonus, "intact":c.hp >= c.max_hp, "completed":completed_step})
	if abandon_bounty:
		_emit("BOUNTY_LOST", {"name":c.name, "instance_id":cid, "reason":"dropped"})
	if completed_step:
		save_checkpoint("dropped_%s" % cid)
	return true


func _uncouple_player_tail() -> Dictionary:
	if player.cars.size() <= 1:
		return {"ok": false, "reason": "NO_TRAILER"}
	var tail_idx := player.cars.size() - 1
	if String(player.cars[tail_idx].get("kind", "")) == "loco":
		tail_idx = 0
		if String(player.cars[tail_idx].get("kind", "")) == "loco":
			return {"ok": false, "reason": "ONLY_LOCO"}
	if not drop_car_by_index(tail_idx, true, ""):
		return {"ok": false, "reason": "MISSION_CAR"}
	return {"ok": true}


func _check_bonuses() -> void:
	for b: Dictionary in bundle["level"].get("bonuses", []):
		var bid := String(b["id"])
		if collected_bonuses.has(bid):
			continue
		var beid := String(b["edge_id"])
		var bs := float(b["s"])
		var b_pos: Vector2 = graph.sample_raw_edge(beid, bs)["pos"]
		for c in player.cars:
			if c.hp > 0 and (c["pos"] as Vector2).distance_to(b_pos) <= 30.0 + float(_special.get("scout", 0)):
				collected_bonuses[bid] = true
				var bkind := String(b.get("kind", "repair"))
				var amount := 0
				var repaired := 0.0
				if bkind == "repair":
					for pc in player.cars:
						if pc.hp > 0:
							repaired += minf(float(pc.max_hp - pc.hp), 45.0)
							pc["hp"] = minf(float(pc["max_hp"]), float(pc["hp"]) + 45.0)
					combat_stats.bonus_repaired += repaired
				elif bkind == "cash":
					amount = int(b.get("amount", 500)) + int(_special.get("depot", 0))
					cash += amount
					combat_stats.cash_earned += amount
				var low_before := fuel_pct <= 25.0
				var supplied := float(b.get("fuel",18.0))
				var overflow := maxf(0.0, fuel_pct + supplied - 100.0)
				if combat_stats.has("mu_power"):
					overflow=supplied-MD.refuel(self,supplied)
				else:
					fuel_pct = minf(100.0, fuel_pct + supplied)
				_emit("BONUS_COLLECTED", {"overflow":overflow, "fuel":supplied-overflow, "low_before":low_before, "bonus_id": bid, "kind": bkind, "cash": cash, "amount": amount, "repaired":repaired})
				break


func _update_max_player_x() -> void:
	for c in player.cars:
		var px := float((c["pos"] as Vector2).x)
		if px > max_player_x:
			max_player_x = px


func _check_enemy_triggers() -> void:
	if bundle.level.get("id") == "level_01_beginning":
		var lead := player.cars[0]
		var edge: String = lead.edge_id
		if (long_haul or combat_stats.river == "") and edge in ["e_river_north", "e_river_south"]:
			combat_stats.river = edge.trim_prefix("e_river_")
		if (long_haul or combat_stats.depot == "") and edge in ["e_depot_north", "e_depot_south"]:
			combat_stats.depot = edge.trim_prefix("e_depot_")
		Level01Waves.for_edge(edge, lead.raw_s, self)
		for i in range(reinforcements.size() - 1, -1, -1):
			if reinforcements[i].at <= sim_time:
				_spawn_enemy_from_doc(reinforcements[i])
				reinforcements.remove_at(i)
	for en_doc: Dictionary in bundle["level"].get("enemies", []):
		var eid := String(en_doc["id"])
		if fired_triggers.has(eid):
			continue
		if en_doc.has("trigger_x") and max_player_x >= float(en_doc["trigger_x"]):
			if Level01Waves.is_post(self, eid):
				fired_triggers[eid] = sim_time
			else:
				fired_triggers[eid] = true
				_spawn_enemy_from_doc(en_doc)


func _fire_event_enemies_once(ev_key: String) -> void:
	for en_doc: Dictionary in bundle["level"].get("enemies", []):
		var eid := String(en_doc["id"])
		if fired_triggers.has(eid):
			continue
		if String(en_doc.get("trigger_event", "")) == ev_key:
			if Level01Waves.is_post(self,eid):
				fired_triggers[eid] = sim_time
			else:
				fired_triggers[eid] = true
				_spawn_enemy_from_doc(en_doc)


func _spawn_enemy_from_doc(en_doc: Dictionary, watch_delay := -1.0) -> void:
	var cat_id := String(en_doc["enemy_id"])
	var cat: Dictionary = bundle["enemies"][cat_id]
	var wpts: Array[Vector2] = []
	for wp: Array in en_doc.get("waypoints", []):
		wpts.append(Vector2(float(wp[0]), float(wp[1])))
	var start_pos := Vector2.ZERO
	if en_doc.has("pos"):
		var p: Array = en_doc["pos"]
		start_pos = Vector2(float(p[0]), float(p[1]))
	elif not wpts.is_empty():
		start_pos = wpts[0]

	var cadence := float(DIFFICULTIES[difficulty_index].reload)
	# Stable per-spawn delay keeps retries and route comparisons reproducible.
	var delay := (0.22 + float(String(en_doc.id).hash() % 50) * 0.01) * cadence
	var source := String(en_doc.get("source", "level"))
	if watch_delay >= 0.0:
		source = "resident"
	elif en_doc.has("site_id"):
		source = "site"
	elif en_doc.has("at"):
		source = "wave"
	elif en_doc.has("trigger_event"):
		source = "event"
	var inst := {
		"id": String(en_doc["id"]),
		"source": source,
		"source_id": String(en_doc.get("source_id", en_doc.id)),
		"catalog_id": cat_id,
		"domain": String(cat.get("domain", "ground")),
		"hp": float(cat["max_hp"]),
		"max_hp": float(cat["max_hp"]),
		"armor": float(cat.get("armor", 0.0)),
		"move_speed": float(cat.get("move_speed", 0.0)),
		"range": float(cat.get("range", 360.0)),
		"damage": float(cat.get("damage", 8.0)),
		"reload_sec": float(cat.get("reload_sec", 2.0)) * cadence,
		"burst_left": 0,
		"radius": float(cat.get("radius", 24.0)),
		"reward_cash": int(cat.get("reward_cash", 50)),
		"pos": start_pos,
		"angle": PI,
		"waypoints": wpts,
		"wp_index": 1 if wpts.size() > 1 else 0,
		"cooldown": delay,
		"alive": true,
		"hit_flash": 0.0,
	}
	if en_doc.has("site_id"):
		inst.site_id = en_doc.site_id
	if watch_delay >= 0.0:
		inst.watch_delay = watch_delay
		inst.next_poll = 0.0
		if wpts.size() > 1:
			inst.angle = start_pos.direction_to(wpts[1]).angle()
	active_enemies.append(inst)
	combat_stats.spawns += 1
	_report_entry(inst, "ENEMY_STATIONED" if watch_delay >= 0.0 else "ENEMY_SPAWNED")


func _report_entry(en: Dictionary, kind: String) -> void:
	_emit(kind, {"id":en.id, "catalog_id":en.catalog_id, "domain":en.domain, "pos":en.pos,
		"source":en.source, "source_id":en.source_id, "site_id":en.get("site_id", -1)})


func _alert_radius(en: Dictionary) -> float:
	if en.domain == "air":
		return maxf(en.range, sight_radius()+110.0)
	var reach: float = en.range * weather.sight_factor(self)
	if en.domain == "facility":
		return reach + 65.0
	var distance := 780.0 + 45.0 * difficulty_index
	if corridor_posts and threat.level >= 1:
		distance += 125.0
	return maxf(reach, distance * weather.sight_factor(self))


# Posted units already participate in visibility, collision and saves. Only their orders sleep.
func _release_post(en: Dictionary) -> bool:
	var activated: float = fired_triggers.get(en.source_id, INF)
	if en.source_id == "fort_sweep" and is_inf(activated):
		return false
	if sim_time < activated + en.watch_delay:
		if sim_time < en.next_poll:
			return false
		en.next_poll = sim_time + 0.2
		# A bypass can approach from the other end without ever firing this lane's trigger.
		var radius := _alert_radius(en)
		var near := false
		for c in player.cars:
			if c.hp > 0 and (c.pos as Vector2).distance_squared_to(en.pos) <= radius * radius:
				near = true
				break
		if not near:
			return false
	en.erase("watch_delay")
	en.erase("next_poll")
	_report_entry(en, "RESERVE_ACTIVATED")
	return true


func _step_support_repairs(dt: float) -> void:
	if combat_stats.has("mu_power"):
		var rate:=float(_special.get("mu_rate",0.0))
		if absf(player.speed_kmh)<=20.0: rate+=float(_special.get("workshop",0.0))
		if rate>0: MUStock.heal(self,-1,rate*dt)
		if not _special.has("medic"): return
	if _special.has("medic"):
		for c in player.cars:
			if c.role == "mission_passenger" and c.hp > 0:
				c.hp = minf(c.max_hp, c.hp + float(_special.medic) * dt)
	if combat_stats.has("mu_power") or absf(player.speed_kmh) > 20.0:
		return
	if is_zero_approx(player.speed_kmh):
		var loco := player.find_loco()
		if loco.get("trait", "") == "self_repair" and loco.hp > 0.0:
			loco.hp = minf(loco.max_hp, loco.hp + 2.0 * dt)
	var total_rate := float(_special.get("workshop", 0.0))
	for c in player.cars:
		if c.hp > 0 and c.role == "support":
			total_rate += float(c.get("repair_rate", 0.0))
	if total_rate <= 0.0:
		return
	for c in player.cars:
		if c.hp > 0 and float(c["hp"]) < float(c["max_hp"]):
			c["hp"] = minf(float(c["max_hp"]), float(c["hp"]) + total_rate * dt)


func _trigger_manual_volley() -> void:
	var manual_idx := 0
	var interval:=0.10
	if combat_stats.has("mu_power"):
		var count:=0
		for car in player.cars:
			for gun in car.turrets:
				if car.hp>0 and gun.control=="manual": count+=1
		interval=minf(interval,0.449/maxi(1,count-1))
	for c in player.cars:
		if c.hp <= 0:
			continue
		for t: Dictionary in c.get("turrets", []):
			if t.control != "manual":
				continue
			if t.has("volley_aim"):
				if Gunnery.locked(t): continue
				if firing_held or t.burst_left == 0:
					t.volley_aim = aim_world
				continue
			if t.cooldown > 0.0:
				continue
			t.volley_aim = aim_world
			t.stagger_delay = 0.001 + float(manual_idx) * interval
			manual_idx += 1


func _step_manual_mount(t: Dictionary, car: Dictionary, origin: Vector2, dt: float) -> void:
	var pending := t.has("volley_aim")
	var direction := Vector2.ZERO
	if pending or _has_aim:
		direction = t.get("volley_aim", aim_world) - origin
		if pending and direction.is_zero_approx():
			direction = Vector2.from_angle(t.world_angle)
	var aligned := Traverse.step(t, car.angle, direction, dt)
	# A delayed burst cannot bank reload time and fire the next volley on its tail.
	if t.burst_left == 0 or aligned:
		t.cooldown = maxf(0.0, t.cooldown - dt)
	if not pending or not aligned:
		return
	t.stagger_delay = maxf(0.0, t.stagger_delay - dt)
	if t.stagger_delay > 0.0:
		return
	if t.burst_left == 0:
		t.burst_left = t.burst_count
		t.cooldown = t.reload_sec
	t.burst_left -= 1
	if t.burst_left > 0:
		t.stagger_delay = t.burst_interval
	_spawn_projectile(origin, t.volley_aim, "player", t, car.instance_id)
	if t.burst_left == 0:
		t.erase("volley_aim")


func _step_player_weapons(dt: float) -> void:
	Sorties.before_step(self,dt)
	Gunnery.before_step(self,dt)
	if firing_held:
		_trigger_manual_volley()

	for c in player.cars:
		if c.hp <= 0:
			continue
		var c_pos: Vector2 = c["pos"]
		var c_ang := float(c["angle"])
		for t: Dictionary in c.get("turrets", []):
			var origin := c_pos + Vector2(float(t["longitudinal_offset"]), 0.0).rotated(c_ang)
			if t.get("rail_kind","") == "cannon" and Gunnery.step(self,c,t,origin,dt): continue
			if t.get("rail_kind","") == "sortie" and Sorties.step(self,c,t,origin,dt): continue
			var ctrl := String(t["control"])
			if ctrl == "manual":
				_step_manual_mount(t, c, origin, dt)
				continue
			t.cooldown = maxf(0.0, t.cooldown - dt)
			var target := {}
			if t.get("effect","") == "siege_auto":
				target = structures.target(self, origin, t.range)
			elif ctrl == "auto_ground":
				target = Gunnery.priority(self,origin,t.range)
			if target.is_empty():
				target = _acquire_auto_target(origin, t.range, ctrl == "auto_air", t.get("tracking_id",""))
			if target.is_empty():
				t.erase("tracking_id")
				Traverse.step(t, c_ang, Vector2.ZERO, dt)
				continue
			t.tracking_id = target.get("id","") if target.has("domain") else ""
			var air: bool = target.get("domain","") == "air"
			var tpos: Vector2 = Traverse.air_aim(target, origin, t.projectile_speed) if air else target.pos
			if Traverse.step(t, c_ang, tpos - origin, dt) and t.cooldown <= 0.0:
				t.cooldown = t.reload_sec
				_spawn_projectile(origin, tpos, "ally", t, c.instance_id)
				projectiles.back().air_target = air


func player_sight_factor() -> float:
	return 1.0 if has_skill("E03") and absf(player.speed_kmh) <= 30.0 else weather.sight_factor(self)


func sight_radius() -> float:
	return (750.0 + float(_special.get("scout", 0.0))) * player_sight_factor()


func is_visible(pos: Vector2) -> bool:
	var radius := sight_radius()
	for c in player.cars:
		if c.hp > 0.0 and pos.distance_squared_to(c.pos) <= radius * radius:
			return true
	return (has_skill("E08") and MapSkills.lit(self,pos)) or Sorties.visible(self,pos)


func visible_enemies() -> Array[Dictionary]:
	var contacts: Array[Dictionary] = []
	if player.cars.is_empty():
		return contacts
	var zone := _train_bounds().grow(sight_radius()+1.0)
	for en in active_enemies:
		if en.alive and (zone.has_point(en.pos) or has_skill("E08") or Sorties.visible(self,en.pos)) and is_visible(en.pos):
			contacts.append(en)
	return contacts


func _train_bounds() -> Rect2:
	var bounds := Rect2(player.cars[0].pos,Vector2.ZERO)
	for car in player.cars:
		bounds = bounds.expand(car.pos)
	return bounds


func _acquire_auto_target(origin: Vector2, max_range: float, prefer_air: bool, tracking_id := "") -> Dictionary:
	var best_air: Dictionary = {}
	var best_air_d := max_range
	var best_any: Dictionary = {}
	var best_any_d := max_range
	for en in active_enemies:
		if not bool(en["alive"]):
			continue
		var d := origin.distance_to(en["pos"])
		if d > max_range or not is_visible(en.pos):
			continue
		# Avoid reversing every frame when two targets cross at similar ranges.
		if tracking_id != "" and en.get("id","") == tracking_id:
			d *= 0.85
		if String(en["domain"]) == "air" and d < best_air_d:
			best_air_d = d
			best_air = en
		elif String(en["domain"]) != "air" and d < best_any_d:
			best_any_d = d
			best_any = en
	if prefer_air:
		return best_air if not best_air.is_empty() else best_any
	return best_any


func _spawn_projectile(origin: Vector2, target_pos: Vector2, side: String, spec: Dictionary, car_id: String = "") -> void:
	var ang := (target_pos - origin).angle() if car_id.is_empty() else float(spec.world_angle)
	var muzzle := origin + Vector2.RIGHT.rotated(ang) * 20.0
	# Rendering correlates simultaneous rounds by id. Never shift the collision ray to match art.
	shot_serial += 1
	var catalog_id: String = spec.get("catalog_id", spec.get("turret_id", ""))
	var index := int(spec.get("round_index", 0))
	if not car_id.is_empty():
		spec.round_index = index + 1
	projectiles.append({
		"shot_id": shot_serial, "launch": muzzle, "catalog_id": catalog_id,
		"pos": muzzle,
		"angle": ang,
		"side": side,
		"speed": float(spec.get("projectile_speed", 660.0)),
		"damage": float(spec["damage"]),
		"armor_pierce": float(spec.get("armor_pierce", 1.0)),
		"splash_radius": float(spec.get("splash_radius", 0.0)),
		"remaining": float(spec["range"]),
	})
	TurretRules.prepare(projectiles.back(),spec,self)
	if side == "enemy":
		# Scale the actual shot once. Collisions and existing projectiles retain their own damage.
		projectiles.back().damage *= float(DIFFICULTIES[difficulty_index].damage)
		for key in ["source", "source_id", "actor_id"]:
			projectiles.back()[key] = spec.get(key,"")
		if spec.get("source","") == "structure":
			Sorties.post_fired(self,int(spec.source_id),shot_serial)
		combat_stats.enemy_shots += 1
	else:
		crew.on_shot(spec, projectiles.back(), origin)
		combat_stats.player_shots += 1
	_emit("WEAPON_FIRED", {"side":side, "pos":muzzle, "angle":ang, "damage":projectiles.back().damage,
		"splash_radius":spec.get("splash_radius", 0.0), "catalog_id":catalog_id,
		"shot_id":shot_serial, "origin":origin, "car_id":car_id, "slot_index":spec.get("slot_index", -1),
		"barrel_index":index, "speed":projectiles.back().speed,
		"source":spec.get("source",""), "source_id":spec.get("source_id",""), "actor_id":spec.get("actor_id","")})


func _choose_car(en: Dictionary, preference: String, radius := -1.0) -> Dictionary:
	var best := {}
	var best_score := INF
	var reach: float = en.range if en.get("domain", "") == "air" else en.range * weather.sight_factor(self)
	if radius >= 0.0:
		reach = radius
	for i in player.cars.size():
		var c := player.cars[i]
		if c.hp <= 0.0:
			continue
		var distance := (en.pos as Vector2).distance_to(c.pos)
		if distance > reach * Sorties.sight_factor(en,c):
			continue
		var score := distance
		match preference:
			"head": score = i
			"tail": score = -i
			"weak": score = c.hp / c.max_hp
			"loco":
				if c.kind == "loco":
					return c
			"cargo":
				if c.role in ["mission_cargo", "mission_passenger", "freight", "bounty"]:
					score -= 1000.0
		if score < best_score:
			best_score = score
			best = c
	return best


func _assist_neighbors(en: Dictionary, ability: String) -> void:
	if ability == "link" and Sorties.jammed(en): return
	for ally in active_enemies:
		if not ally.alive or ally.id == en.id or (ally.pos as Vector2).distance_squared_to(en.pos) > 340.0 * 340.0:
			continue
		if ability == "repair":
			ally.hp = minf(ally.max_hp, ally.hp + 9.0)
		else:
			ally.cooldown *= 0.74


func _step_enemies(dt: float) -> void:
	var bounds := _train_bounds().grow(1100.0)
	for i in range(active_enemies.size() - 1, -1, -1):
		var en: Dictionary = active_enemies[i]
		if not bool(en["alive"]):
			continue
		if float(en["hit_flash"]) > 0.0:
			en["hit_flash"] = maxf(0.0, float(en["hit_flash"]) - dt)

		if en.has("watch_delay") and not _release_post(en):
			if en.hp < en.max_hp:
				TurretRules.tick_enemy(en,dt)
			continue
		var wpts: Array[Vector2] = en["waypoints"]
		var spec: Dictionary = bundle.enemies[en.catalog_id]
		var ability := String(spec.get("trait", ""))
		var pace := TurretRules.tick_enemy(en,dt)
		var spd := float(en["move_speed"]) * pace.x
		if ability == "rush" and en.hp < en.max_hp:
			spd *= 1.45
		# Outside the authored patrol, local ground units can close a short gap to the train.
		# Off-map arrivals follow the director and aircraft keep their exit path.
		var local: bool = en.domain == "ground" and en.get("source","") != "pursuit" and bounds.has_point(en.pos)
		var contact := {}
		if local:
			contact = _choose_car(en,"near",_alert_radius(en))
			if not contact.is_empty() and corridor_posts and (spec.get("family","") in ["轻型侦察","轮式装甲"] or en.catalog_id == "enemy_jeep"):
				# Approach early, but leave the full radio countdown inside the player's sight.
				if (en.pos as Vector2).distance_to(contact.pos) <= 650.0 * weather.sight_factor(self):
					threat.contact(en,sim_time)
		if contact.is_empty():
			en.erase("closing")
		elif spd > 0.0 and (en.pos as Vector2).distance_to(contact.pos) > en.range * 0.78 * weather.sight_factor(self):
			en.closing = true
		# Keep facing a live contact instead of toggling back to patrol on each frame.
		if en.has("closing"):
			var distance := (en.pos as Vector2).distance_to(contact.pos)
			var step := minf(spd * dt, maxf(0.0, distance - en.range * 0.72 * weather.sight_factor(self)))
			en.angle = (en.pos as Vector2).direction_to(contact.pos).angle()
			en.pos = (en.pos as Vector2).move_toward(contact.pos, step)
		elif spd > 0.0 and int(en["wp_index"]) < wpts.size():
			var goal: Vector2 = wpts[int(en["wp_index"])]
			var cur: Vector2 = en["pos"]
			var to_goal := goal - cur
			var d := to_goal.length()
			if d <= spd * dt + 2.0:
				en["pos"] = goal
				en["wp_index"] = int(en["wp_index"]) + 1
				if String(en["domain"]) == "air" and int(en["wp_index"]) >= wpts.size():
					en["alive"] = false
					en.exit_reason = "departed"
					continue
			else:
				en["angle"] = to_goal.angle()
				en["pos"] = cur + to_goal.normalized() * spd * dt

		# Distant units keep moving and taking damage. Only skip the per-car scan.
		if not bounds.has_point(en.pos):
			continue
		var best_car := _choose_car(en, spec.get("target", "near"))
		if not best_car.is_empty():
			if spd <= 0.0 or int(en["wp_index"]) >= wpts.size():
				en["angle"] = ((best_car["pos"] as Vector2) - (en["pos"] as Vector2)).angle()
			en["cooldown"] = float(en["cooldown"]) - dt * pace.y
			if Sorties.silenced(en):
				en.cooldown = maxf(0.0, en.cooldown)
				continue
			if float(en["cooldown"]) <= 0.0:
				if en.get("burst_left", 0) == 0:
					en.burst_left = int(spec.get("burst_count", 1))
					if ability in ["repair", "link"]:
						_assist_neighbors(en, ability)
				en.burst_left -= 1
				en.cooldown = 0.21 * float(DIFFICULTIES[difficulty_index].reload) if en.burst_left > 0 else en.reload_sec
				if ability == "rage" and en.hp <= en.max_hp * 0.5:
					en.cooldown *= 0.72
				en.round_index = int(en.get("round_index", 0)) + 1
				_spawn_projectile(
					en["pos"],
					Sorties.aim(self,en,best_car),
					"enemy",
					{
						"round_index":en.round_index - 1,
						"catalog_id": en.catalog_id, "source":en.get("source",""), "source_id":en.get("source_id",""), "actor_id":en.id,
						"damage": float(en["damage"]),
						"armor_pierce": 1.0,
						"splash_radius": 0.0,
						"range": float(en["range"]) + 60.0,
						"projectile_speed": 340.0,
					}
				)


# Place the visible strike on the entry side even if a long tick stops beyond the target.
# The authoritative hit, AOE centre, armor and crew accounting still use the same p1.
func _entry(p0: Vector2, p1: Vector2, centre: Vector2, radius: float) -> Vector2:
	if p0.distance_squared_to(centre) <= radius * radius:
		return p0
	var t := Geometry2D.segment_intersects_circle(p0, p1, centre, radius)
	return p0.lerp(p1, t) if t >= 0.0 else p1


func _impact(p: Dictionary, pos: Vector2, hit: String, domain := "ground", house := -1, contact := Vector2.INF) -> void:
	if domain!="air" and not p.get("air_target",false) and (house>=0 or p.splash_radius>0.0):
		structures.damage(self,pos,p,house,TurretRules.structure_multiplier(p))
	_emit("PROJECTILE_IMPACT", {"side":p.side, "pos":pos, "contact":pos if contact == Vector2.INF else contact, "angle":p.angle, "damage":p.damage,
		"shot_id":p.get("shot_id",0), "catalog_id":p.get("catalog_id",""),
		"splash_radius":p.splash_radius, "hit":hit, "domain":domain, "source":p.get("source",""),
		"source_id":p.get("source_id",""), "actor_id":p.get("actor_id","")})


func _step_projectiles(dt: float) -> void:
	for i in range(projectiles.size() - 1, -1, -1):
		var p: Dictionary = projectiles[i]
		if p.get("rg_ground", false):
			if Gunnery.projectile(self,p,dt): projectiles.remove_at(i)
			continue
		var step_len := minf(float(p["remaining"]), float(p["speed"]) * dt)
		var p0: Vector2 = p["pos"]
		var p1 := p0 + Vector2.RIGHT.rotated(float(p["angle"])) * step_len
		var is_enemy := String(p["side"]) == "enemy"

		if not p.get("air_target",false):
			var house := structures.trace(p0,p1)
			if house>=0:
				_impact(p,p1,"building","ground",house)
				if not is_enemy and p.splash_radius>0.0:
					_apply_player_hit(p1,p,{})
				projectiles.remove_at(i)
				continue
		if is_enemy:
			var hit_car: Dictionary = {}
			for c in player.cars:
				if c.hp > 0 and _segment_hits_circle(p0, p1, c["pos"], 26.0):
					hit_car = c
					break
			if not hit_car.is_empty():
				Sorties.intercept(self,hit_car,p)
				_impact(p, p1, "train", "ground", -1, _entry(p0, p1, hit_car.pos, 26.0))
				_damage_player_car(hit_car, float(p["damage"]))
				Sorties.smoke(self,hit_car)
				Gunnery.attacked(self,hit_car,p)
				projectiles.remove_at(i)
				continue
		else:
			var hit_en: Dictionary = {}
			for en in active_enemies:
				if p.has("only_domain") and en.domain != p.only_domain: continue
				if bool(en["alive"]) and _segment_hits_circle(p0, p1, en["pos"], float(en["radius"])):
					hit_en = en
					break
			if not hit_en.is_empty():
				_impact(p, p1, "enemy", hit_en.domain, -1, _entry(p0, p1, hit_en.pos, hit_en.radius))
				_apply_player_hit(p1, p, hit_en)
				projectiles.remove_at(i)
				continue

		p["pos"] = p1
		p["remaining"] = float(p["remaining"]) - step_len
		if float(p["remaining"]) <= 0.5:
			# A timed-out anti-air round bursts overhead, even without a target.
			_impact(p, p1, "ground", "air" if p.get("air_target",false) else "ground")
			projectiles.remove_at(i)


static func _segment_hits_circle(a: Vector2, b: Vector2, center: Vector2, radius: float) -> bool:
	var ab := b - a
	var denom := ab.length_squared()
	var t := 0.0 if denom <= 1e-6 else clampf((center - a).dot(ab) / denom, 0.0, 1.0)
	return center.distance_to(a + ab * t) <= radius


func _apply_player_hit(impact_pos: Vector2, proj: Dictionary, direct_en: Dictionary) -> void:
	var splash := float(proj.get("splash_radius", 0.0))
	var base_dmg := float(proj["damage"])
	var ap := float(proj.get("armor_pierce", 1.0))
	for en in active_enemies:
		if not bool(en["alive"]):
			continue
		if proj.get("rg_ground",false) and en.domain=="air": continue
		if proj.has("only_domain") and en.domain != proj.only_domain: continue
		if proj.get("effect","")=="arm_xf6" and en.has("watch_delay"): continue
		var is_direct: bool = (en == direct_en)
		var d := impact_pos.distance_to(en["pos"])
		if not is_direct and (splash <= 0.0 or d > splash + float(en["radius"])):
			continue
		var falloff := 1.0 if is_direct else clampf(1.0 - d / (splash + float(en["radius"]) + 1.0), 0.35, 0.85)
		var eff_armor := clampf(float(en["armor"]) / maxf(0.25, ap), 0.0, 0.75)
		var dmg := base_dmg * falloff * (1.0 - eff_armor) * TurretRules.multiplier(proj,en)
		if is_direct and not proj.get("skip_crew",false) and Gunnery.direct_credit(self,proj):
			dmg *= crew.direct_factor(proj, en)
		en["hp"] = maxf(0.0, float(en["hp"]) - dmg)
		en["hit_flash"] = 0.09
		TurretRules.on_hit(self,proj,en,is_direct)
		if float(en["hp"]) <= 0.0:
			en["alive"] = false
			en.exit_reason = "destroyed"
			cash += int(en["reward_cash"])
			crew.after_combat(player.cars)
			crew.on_victory(self)
			combat_stats.kills += 1
			if en.domain == "air":
				combat_stats.air_kills += 1
			combat_stats.cash_earned += int(en.reward_cash)
			_emit("ENEMY_KILLED", {
				"id": en["id"],
				"catalog_id": en["catalog_id"],
				"domain": en["domain"],
				"pos": en["pos"],
				"angle": en["angle"],
				"reward_cash": en["reward_cash"],
				"radius": en["radius"],
			})


const CARGO_LABELS := {
	"pax12":"客 12 通勤客车", "wash03":"工 03 冲洗罐车", "flat37":"平 37 轮对平车",
	"guard06":"护 06 警卫客车", "oil21":"油 21 柴油罐车", "oil24":"油 24 柴油罐车",
}


static func cargo_label(car: Dictionary) -> String:
	return CARGO_LABELS.get(car.get("instance_id", ""), car.get("name", "车辆"))


func _damage_player_car(c: Dictionary, dmg: float) -> void:
	if phase != "playing" or c.hp <= 0:
		return
	# Armor is local; only the strongest surviving neighbor lends protection.
	var armor := float(bundle.wagons.get(c.catalog_id, {}).get("armor", 0.0))
	armor=maxf(armor,c.get("mu_armor",0))
	var aura := 0.0
	var idx := player.cars.find(c)
	for i in [idx - 1, idx + 1]:
		if i >= 0 and i < player.cars.size():
			var adjacent := player.cars[i]
			if adjacent.hp>0 and c.has("mu_group") and adjacent.get("mu_group",-1)==c.mu_group:
				aura=maxf(aura,adjacent.mu_shield)
			if adjacent.role == "armor" and adjacent.hp > 0:
				aura = maxf(aura, bundle.wagons[adjacent.catalog_id].get("aura", 0.0))
	dmg *= (1.0 - armor / 100.0) * (1.0 - aura / 100.0)
	if combat_stats.has("operations") and c.instance_id == "car_oil_01":
		dmg = GrandJobs.protect_oil(self, c, dmg)
		if dmg <= 0.0:
			return
	dmg = minf(dmg, c.hp)
	combat_stats.hits += 1
	combat_stats.damage_by_car[c.instance_id] = combat_stats.damage_by_car.get(c.instance_id, 0.0) + dmg
	combat_stats.name_by_car[c.instance_id] = cargo_label(c)
	c["hp"] = maxf(0.0, float(c["hp"]) - dmg)
	var remaining: float = c.hp / float(c.max_hp)
	if c.has("mu_group"): MUStock.damage(self,c)
	if c.kind == "loco" and c.hp > 0 and c.hp < c.max_hp * 0.5 and _special.has("recovery") and not c.get("recovery_used", false):
		c.recovery_used = true
		var amount := minf(_special.recovery, c.max_hp - c.hp)
		c.hp += amount
		_emit("EMERGENCY_REPAIR", {"amount": amount})
	crew.after_hit(c, sim_time)
	c["hit_flash"] = 0.10
	_emit("PLAYER_CAR_HIT", {"car_instance_id": c["instance_id"], "hp": c["hp"], "pos": c["pos"], "damage":dmg})
	if dmg > 0.0:
		crew.on_damage(self, c, remaining)
	if float(c["hp"]) <= 0.0:
		var cid := String(c["instance_id"])
		if c.role == "special":
			_refresh_equipment()
			if is_overloaded():
				_emit("TRAIN_OVERLOADED", {"weight": player.total_weight()})
		if c.role == "bounty" and not c.get("bounty_abandoned", false):
			_emit("BOUNTY_LOST", {"name":c.name, "instance_id":cid, "reason":"destroyed"})
		if String(c["kind"]) == "loco" and not c.has("mu_group"):
			_fail_mission("机车被击毁，列车失去动力。")
			return
		for m in manifest_state:
			if not bool(m["done"]):
				if String(m.get("car_instance_id", "")) == cid or (m.get("carry_cars", []) as Array).has(cid):
					_fail_mission("%s 被击毁，护送任务失败。" % cargo_label(c))
					return


func _fail_mission(reason: String) -> void:
	air_order = {}
	phase = "lost"
	failure_reason = reason
	coasting = false
	_force_standstill()
	_emit("MISSION_FAILED", {"reason": reason})


func _update_smoke_states() -> void:
	for c in player.cars:
		var ratio := float(c["hp"]) / maxf(1.0, float(c["max_hp"]))
		c["smoke_level"] = 2 if ratio < 0.25 else (1 if ratio < 0.50 else 0)


func save_checkpoint(tag: String) -> void:
	if phase != "playing":
		return
	AirDelivery.validate_tail(self)
	var static_snaps: Array[Dictionary] = []
	for sc in static_consists:
		static_snaps.append(sc.to_snapshot())
	var snap := {
		"tag": tag,
		"aim_world": aim_world,
		"has_aim": _has_aim,
		"structures":structures.snapshot(),
		"garrisons":garrisons.snapshot(),
		"post_cooldowns":garrisons.post_cooldowns.duplicate(),
		"sim_time": sim_time,
		"start_hour": start_hour,
		"day_seconds": day_seconds,
		"cash": cash,
		"air_order": air_order.duplicate(true),
		"crew": crew.snapshot(),
		"fuel_pct": fuel_pct,
		"coasting": coasting,
		"last_travel_sign": last_travel_sign,
		"max_player_x": max_player_x,
		"player": player.to_snapshot(),
		"static_consists": static_snaps,
		"switches": graph.snapshot_switches(),
		"manifest_state": manifest_state.duplicate(true),
		"fired_triggers": fired_triggers.duplicate(true),
		"collected_bonuses": collected_bonuses.duplicate(true),
		"active_enemies": active_enemies.duplicate(true),
		"rail_rounds": projectiles.filter(func(p): return p.get("rg_ground",false) or p.has("only_domain")).duplicate(true),
		"shot_serial": shot_serial,
		"western_posts": western_posts,
		"corridor_posts": corridor_posts,
		"long_haul": long_haul,
		"threat": threat.snapshot() if corridor_posts else {},
		"pursuit": pursuit.snapshot() if corridor_posts else {},
		"difficulty_index":difficulty_index,
		"variant":variant,
		"combat_stats":combat_stats.duplicate(true),
		"reinforcements":reinforcements.duplicate(true),
		"buffer_retry_needed": buffer_retry_needed,
		"return_switch": return_switch,
		"buffer_retract_anchor_u": buffer_retract_anchor_u,
		"buffer_retract_sign": buffer_retract_sign,
		"next_uid": _next_uid,
	}
	checkpoints.append(snap)
	_emit("CHECKPOINT_SAVED", {"index": checkpoints.size()})


const CONTRACT_NAMES := {"contract_survey":"GJ22 轨检车","contract_steel":"N16 工料车","contract_empty":"P62 回空车","contract_crew":"YZ22 工班车"}


# Older saves contain cached display strings. Rebuild only the presentation
# of loaded cars; IDs, damage, orders and all in-progress actions stay intact.
func _refresh_car_names() -> void:
	for task in manifest_state:
		for source in bundle.level.get("manifest", []):
			if task.get("id") == source.get("id") and source.has("label"):
				task["label"] = source.label
				break
	for consist in [player] + static_consists:
		for car: Dictionary in consist.cars:
			var id: String = car.instance_id
			if car.has("mu_group"):
				car.name=MUStock.caption(car)
			elif id in CONTRACT_NAMES:
				car.name = CONTRACT_NAMES[id]
			elif car.get("escort",false):
				car.name = "PL10 护卫车（P 站归还）"
			elif bundle.locos.has(car.catalog_id):
				car.name = bundle.locos[car.catalog_id].name
			elif bundle.wagons.has(car.catalog_id):
				car.name = bundle.wagons[car.catalog_id].name
			if combat_stats.name_by_car.has(id):
				combat_stats.name_by_car[id] = car.name


func retry_from_checkpoint(resuming := false) -> bool:
	if checkpoints.is_empty():
		return false
	var snap: Dictionary = checkpoints.back()
	if bool(snap.get("long_haul",false)) != long_haul:
		return false
	var day_start_value: Variant = snap.get("start_hour", DayClock.DEFAULT_START_HOUR)
	var day_length_value: Variant = snap.get("day_seconds", DayClock.DEFAULT_DAY_SECONDS)
	var day_error := DayClock.validate_config(day_start_value, day_length_value)
	if not day_error.is_empty():
		return false
	if not DayClock.validate_sim_time(snap.get("sim_time")).is_empty():
		return false
	# A retry can arrive before the view consumes the frame containing the save.
	var pending_fx: Array = []
	for i in range(events.size() - 1, -1, -1):
		if events[i].type == "CHECKPOINT_SAVED":
			pending_fx = events.slice(0, i).filter(func(ev): return ev.type in ["ENEMY_KILLED", "PROJECTILE_IMPACT"])
			break
		if events[i].type == "CHECKPOINT_RESTORED":
			pending_fx = events[i].get("pending_fx", [])
			break
	events.clear()  # Discard shots and rewards queued after the restored frame.
	firing_held = false
	aim_world = snap.get("aim_world", Vector2(800.0, 450.0))
	_has_aim = snap.get("has_aim", false)
	sim_time = float(snap["sim_time"])
	start_hour = float(day_start_value)
	day_seconds = float(day_length_value)
	var snap_level: Variant = bundle.get("level")
	if snap_level is Dictionary:
		snap_level["start_hour"] = start_hour
		snap_level["day_seconds"] = day_seconds
	cash = int(snap["cash"])
	air_order = snap.get("air_order", {}).duplicate(true)
	crew.restore(snap.get("crew", {}))
	fuel_pct = clampf(snap.get("fuel_pct",100.0),0.0,100.0)
	_reset_drive()
	last_travel_sign = int(snap.get("last_travel_sign", 1))
	max_player_x = float(snap["max_player_x"])
	graph.restore_switches(snap["switches"])
	player = SimConsist.from_snapshot(snap["player"], graph)
	# Convert a pre-calibration checkpoint once, preserving damage, timing and money.
	for car in player.cars:
		if car.kind != "loco" or car.has("mu_group") or car.has("tractive_kn"):
			continue
		var current: Dictionary = bundle.locos[car.catalog_id]
		if not current.has("tractive_kn"):
			continue
		car.hp = float(car.hp) * float(current.max_hp) / float(car.max_hp)
		for key in ["max_hp", "max_speed_kmh", "base_accel", "base_brake"]:
			car[key] = current[key]
		for gun: Dictionary in car.turrets:
			if gun.get("builtin",false) and gun.turret_id == current.builtin_turret_id:
				_adjust_loco_mount(gun,current)
	combat_stats = snap.get("combat_stats", {}).duplicate(true)
	combat_stats.merge(EMPTY_STATS.duplicate(true))
	_refresh_equipment()
	# Phase A snapshots predate factory mounts and burst timers.
	var loco := player.find_loco()
	var spec: Dictionary = bundle.locos[loco.catalog_id]
	loco["trait"] = spec.get("trait", "")
	if not resuming or not snap.has("coasting"):
		loco.regen_credit = 0.0
	else:
		coasting = snap.coasting
	throttle_notches = _drive_notches(bundle.scale.units_and_speed, spec)
	if loco.turrets.is_empty() and not loco.has("mu_group"):
		loco.turrets = _loco_turrets(spec)
	for car in player.cars:
		for turret: Dictionary in car.turrets:
			if not turret.has_all(["burst_left", "traverse"]):
				turret.merge(_make_turret(turret.turret_id, turret.slot_index, turret.longitudinal_offset))
			if turret.stagger_delay > 0.0 and not turret.has("volley_aim"):
				# Old saves only stored the bore direction, not the click position.
				var pivot: Vector2 = car.pos + Vector2.from_angle(car.angle) * turret.longitudinal_offset
				turret.volley_aim = pivot + Vector2.from_angle(turret.world_angle) * turret.range
	_force_standstill(resuming)

	static_consists.clear()
	for sc_s: Dictionary in snap["static_consists"]:
		static_consists.append(SimConsist.from_snapshot(sc_s, graph))

	manifest_state.assign(snap["manifest_state"].duplicate(true))
	fired_triggers = snap["fired_triggers"].duplicate(true)
	collected_bonuses = snap["collected_bonuses"].duplicate(true)
	active_enemies.assign(snap["active_enemies"].duplicate(true))
	# An older mission must finish using its queued waves. Backfilling posts would duplicate them.
	western_posts = snap.get("western_posts", false)
	corridor_posts = western_posts and snap.get("corridor_posts", false)
	threat = Threat.new()
	threat.restore(snap.get("threat",{}))
	pursuit.restore(snap.get("pursuit",{}))
	difficulty_index = int(snap.get("difficulty_index", 1))
	variant = int(snap.get("variant", 0))
	if resuming:
		_refresh_car_names()
	skill_ids = combat_stats.get("skill_ids", {})
	skill_state = combat_stats.get("skill_state", {})
	MapSkills.restore(self)
	reinforcements.assign(snap.get("reinforcements", []).duplicate(true))
	# Early checkpoints predate destructible scenery and the garrison schedule.
	structures.restore(snap.get("structures", {}))
	if snap.has("garrisons"):
		garrisons.restore(snap.garrisons, snap.get("post_cooldowns",{}))
	else:
		garrisons.setup(self)
	# Delayed shells are part of the firing cycle. Ordinary rounds use the original retry policy.
	projectiles.assign(snap.get("rail_rounds",[]).duplicate(true))
	shot_serial = maxi(shot_serial,int(snap.get("shot_serial",0)))
	buffer_retry_needed = bool(snap["buffer_retry_needed"])
	return_switch = String(snap.get("return_switch", ""))
	shift_delay = 0.0
	emergency_braking = false
	buffer_retract_anchor_u = float(snap["buffer_retract_anchor_u"])
	buffer_retract_sign = int(snap.get("buffer_retract_sign", -1))
	_next_uid = int(snap["next_uid"])
	phase = "playing"
	failure_reason = ""
	_update_switch_locks()
	AirDelivery.validate_tail(self)
	_emit("CHECKPOINT_RESTORED", {"tag": String(snap["tag"]), "pending_fx": pending_fx})
	return verify_unique_car_instances()


func verify_unique_car_instances() -> bool:
	var seen: Dictionary = {}
	for c in player.cars:
		var cid := String(c["instance_id"])
		if seen.has(cid):
			return false
		seen[cid] = true
	for sc in static_consists:
		for c in sc.cars:
			var cid := String(c["instance_id"])
			if seen.has(cid):
				return false
			seen[cid] = true
	return true


func get_offscreen_threats(cam_center: Vector2, half_extents: Vector2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for en in visible_enemies():
		var ep: Vector2 = en["pos"]
		var delta := ep - cam_center
		if absf(delta.x) <= half_extents.x and absf(delta.y) <= half_extents.y:
			continue
		if delta.length() > 1650.0:
			continue
		out.append({
			"id": en["id"],
			"domain": en["domain"],
			"dir": delta.normalized(),
			"distance": delta.length(),
		})
	return out
