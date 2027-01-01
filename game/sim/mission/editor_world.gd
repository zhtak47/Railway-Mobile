extends SimulationWorld
## A rehearsal owns the simulation but never creates a campaign or a save slot.
const Doc := preload("res://sim/mission/editor_doc.gd")
const STOP_RADIUS := 120.0
const EPS := 0.000001

class LocalWeather extends "res://sim/mission/route_weather.gd":
	var kind := 0

	func sample(_s) -> Vector4:
		match kind:
			1: return Vector4(1,0,0,1)
			2: return Vector4(0,1,0,0.7)
			3: return Vector4(0,0.6,1,0.5)
		return Vector4.ZERO

var task_index := 0
var notice := ""
var notice_until := 0.0
var hold_elapsed := 0.0
var kills: int:
	get: return int(combat_stats.kills)
var cargo_count: int:
	get: return _cargo.size()
var _cargo: Array[String] = []
var _scenario: Dictionary = {}
var _preset: Dictionary = {}
var _reserve := 0
var _depot: Dictionary
var _groups := {}
var _waiting: Array[Dictionary] = []
var _rules: Array[Dictionary] = []


# The editor validates the JSON schema and topology before handing over a copy.
func start(doc: Dictionary, preset: Dictionary = {}, reserve := 0) -> Dictionary:
	var day_error := DayClock.validate_config(doc.get("start_hour", DayClock.DEFAULT_START_HOUR), doc.get("day_seconds", DayClock.DEFAULT_DAY_SECONDS))
	if not day_error.is_empty():
		return _reject("日时设置无效：" + day_error)
	var entry := Doc.incident(doc,doc.start)
	if entry.size() != 1:
		return _reject("请把起点设在只有一条接轨的端站。")
	var data := SimDataLoader.load_bundle()
	if not data.ok:
		return data
	var level := Doc.rail(doc)
	var inherited := not preset.is_empty()
	if inherited:
		if not preload("res://sim/train/free_run.gd").valid_plan(preset):
			return _reject("继承编组无效，请回整备库重新保存。")
		# The lead is private to this run. Doc.rail normally borrows the authored edge list.
		level.edges = level.edges.duplicate(true)
		level.editor_inherit = true
	level.id = "editor"
	level.title = doc.get("title","自制剧本")
	level.map_size = doc.map_size
	level.zones = []
	level.terrain = {}
	level.budget = 100000000 # The editor issues the consist independently of operating cash.
	all_stock = true
	var groups: Array = preset.get("mu",[])
	var loco: String = doc.loco if not inherited else ("loco_frog" if not groups.is_empty() else preset.loco)
	var cars: Array = doc.cars if not inherited else ([] if not groups.is_empty() else preset.cars)
	var rear: bool = doc.rear if not inherited else (groups.is_empty() and preset.get("rear_loco",false))
	var track := Doc.find(doc.edges,entry[0])
	var head := 350.0
	if not inherited:
		var quote := SimGarageValidator.evaluate_loadout(loco,cars,level,data.locos,data.wagons,
			data.turrets,stock_level,all_stock,rear)
		if not quote.can_depart:
			return {"ok":false,"errors":quote.errors}
		var curve := SimTrackGraph.sample_catmull_rom(track.points)
		var length := 0.0
		for i in range(1,curve.size()):
			length += curve[i-1].distance_to(curve[i])
		if length < quote.train_length + 80.0:
			return _reject("出发轨道仅有 %d，编组与道岔净空至少需 %d。请延长轨道或减少车厢。" % [floori(length),ceili(quote.train_length+80.0)])
		head = quote.train_length + 16.0 - data.locos[loco].length * 0.5
	for enemy: Dictionary in doc.enemies:
		if not data.enemies.has(enemy.kind):
			return _reject("未找到敌军型号 " + str(enemy.kind))
	# Keep the rear clear of the buffer and leave the facing points unlocked.
	level.player_spawn = {"edge_id":track.id, "dir":1 if track.from == doc.start else -1,
		"head_s":head}
	data.level = level
	_depot = data
	var result := load_level("",cars,loco,int(doc.difficulty),0,[],"",false,false,[],[],[],"",{},rear,groups,9)
	_depot = {}
	if not result.ok:
		return result
	# SimulationWorld installs classic scenery by default. No invisible campaign
	# buildings, collisions, powers or garrisons may survive on the authored map.
	structures.setup(false,{"plots":[],"parts":[]})
	garrisons.setup(self)
	_scenario = doc.duplicate(true)
	_preset = preset.duplicate(true)
	_reserve = reserve if inherited else 0
	cash = int(doc.cash) + _reserve
	fuel_pct = float(doc.get("fuel",100))
	if not groups.is_empty(): MD._external(self)
	weather = LocalWeather.new()
	weather.kind = int(doc.get("weather",0))
	combat_stats.account.opening = cash
	notice = ""
	notice_until = 0
	task_index = 0
	hold_elapsed = 0
	_cargo.clear()
	_groups.clear()
	_waiting.clear()
	_rules.assign(_scenario.events)
	for enemy: Dictionary in _scenario.enemies:
		_groups.get_or_add(int(enemy.group),[]).append(enemy)
	_dispatch(0)
	_evaluate_rules()
	_deploy()
	return {"ok":true,"errors":[]}


func _load_level_bundle(_level_path: String) -> Dictionary:
	return _depot


func _reject(reason: String) -> Dictionary:
	return {"ok":false,"errors":[reason]}


func save_checkpoint(_tag: String) -> void:
	pass


func retry_from_checkpoint(_resuming := false) -> bool:
	return not _scenario.is_empty() and start(_scenario,_preset,_reserve).ok


func _update_yard_return(_was_occupied := false) -> void:
	# Campaign switch IDs need not exist on custom maps.
	pass


func objective() -> String:
	if phase == "lost":
		return failure_reason
	if phase == "won":
		return "剧本完成"
	if task_index >= _scenario.tasks.size():
		return "自由行车"
	var t: Dictionary = _scenario.tasks[task_index]
	var label := str(t.label).strip_edges()
	if label.is_empty():
		label = Doc.TASKS[t.kind]
	if t.kind == "kill":
		return "%s  %d/%d" % [label,kills,t.value]
	var station: String = graph.nodes[t.node].label
	if station != "" and not label.contains(station):
		label = station + "  " + label
	if t.kind == "hold":
		label += "  %d/%d 秒" % [floori(hold_elapsed),t.value]
	return label


func _tell(line: String) -> void:
	if line.is_empty():
		return
	notice = line
	notice_until = sim_time + 4.5
	_emit("EDITOR_MESSAGE",{"message":line})


func _dispatch(group: int) -> void:
	# Authored units deploy once. Group delays are relative to the release order.
	for unit: Dictionary in _groups.get(group,[]):
		_waiting.append({"at":sim_time + float(unit.delay), "unit":unit})
	_groups.erase(group)


func _deploy() -> void:
	for i in range(_waiting.size()-1,-1,-1):
		if _waiting[i].at > sim_time + EPS:
			continue
		var unit: Dictionary = _waiting[i].unit
		var row := {"id":unit.id,"enemy_id":unit.kind,"pos":unit.pos}
		var domain: String = bundle.enemies[unit.kind].domain
		if domain == "air":
			# The base air AI exits on its final waypoint. Loop its patrol instead
			# so a delayed player cannot miss a required kill forever.
			var path := [unit.pos]
			for offset: Vector2 in [Vector2(140,100),Vector2(0,200),Vector2(-140,100),Vector2.ZERO]:
				var p := (Doc.vec(unit.pos)+offset).clamp(Vector2.ZERO,Doc.vec(bundle.level.map_size))
				path.append([p.x,p.y])
			path.append(unit.pos)
			row.waypoints = path
		elif domain == "ground" and int(unit.group) > 0:
			var pos: Vector2 = player.find_loco().pos
			row.waypoints = [unit.pos,[pos.x,pos.y]]
		_spawn_enemy_from_doc(row)
		_waiting.remove_at(i)


func _check_enemy_triggers() -> void:
	_deploy()
	for unit: Dictionary in active_enemies:
		if unit.alive and unit.domain == "air" and unit.wp_index == unit.waypoints.size()-1:
			unit.wp_index = 1


func _step_fixed(dt: float) -> void:
	super._step_fixed(dt)
	if phase != "playing":
		return
	if _scenario.time_limit > 0 and sim_time > _scenario.time_limit + EPS:
		_fail_mission("已超过剧本规定的时限。")
		return
	for id in _cargo:
		if player.get_car_by_instance(id).get("hp",0) <= 0:
			_fail_mission("运输中的任务货车已损毁。")
			return
	if task_index < _scenario.tasks.size():
		var task: Dictionary = _scenario.tasks[task_index]
		if _satisfied(task,dt):
			_complete(task)
	_evaluate_rules()
	if phase == "playing" and task_index > 0 and task_index == _scenario.tasks.size():
		_win()


func _satisfied(task: Dictionary, dt: float) -> bool:
	if task.kind == "kill":
		return kills >= int(task.value)
	# Use rail distance on the occupied track, not a circle that also hits a
	# neighbouring parallel siding behind a closed switch.
	var near := player.overlaps_node_clearance(graph,task.node,STOP_RADIUS)
	if task.kind == "reach":
		return near
	if not near or absf(player.speed_kmh) > 0.1:
		hold_elapsed = 0.0
		return false
	match task.kind:
		"hold":
			hold_elapsed += dt
			return hold_elapsed + EPS >= float(task.value)
		"pickup":
			return _collect()
		"drop":
			return _deliver(task.node)
	return task.kind == "stop"


func _complete(task: Dictionary) -> void:
	var reward := int(task.reward)
	cash += reward
	combat_stats.cash_earned += reward
	_emit("EDITOR_TASK",{"index":task_index,"reward":reward})
	task_index += 1
	hold_elapsed = 0
	var line := "目标 %d 已完成" % task_index
	if reward > 0:
		line += "   +$%d" % reward
	if task.kind == "pickup" and is_overloaded():
		line += "   超载限速 15 km/h"
	_tell(line)


func _collect() -> bool:
	var id := "editor_cargo_%d" % task_index
	var car := _make_wagon_instance("mission_oil_tank",id,[])
	car.mandatory = true
	var old_mass := train_mass_t()
	# Yard crews insert the wagon ahead of the rear engine. When the tail is
	# near a buffer, only the missing distance is taken up at the front.
	var gap := float(player.cars.back().coupler_gap) if not player.has_rear_loco() else float(car.coupler_gap)
	var span := float(car.length) + gap
	var rear_free := float(player.stop_ahead(graph,-1,span).get("distance",span))
	var advance := maxf(0,span-rear_free)
	if advance > 0 and player.stop_ahead(graph,1,advance).get("distance",advance) < advance:
		_fail_mission("装车线长度不足，无法接挂货车。请延长站线或缩短编组。")
		return false
	if advance > 0:
		player.extend_tape_forward_for_coupling(graph,advance)
		player.front_bumper_u += advance
	# Keep fixed formations intact. A task wagon rides behind the last cab.
	var inside := player.has_rear_loco() and not combat_stats.has("mu_power")
	player.cars.insert(player.cars.size() - int(inside),car)
	player._ensure_rear_coverage(graph)
	player.refresh_poses(graph)
	_coupled_mass(old_mass)
	_update_switch_locks()
	_cargo.append(id)
	_emit("CAR_COUPLED",{"car_instance_id":id,"at_front":false,"overloaded":is_overloaded()})
	return true


func _deliver(node: String) -> bool:
	if _cargo.is_empty():
		_fail_mission("尚无任务货车，请先安排接挂目标。")
		return false
	var id: String = _cargo.pop_front()
	var old_mass := train_mass_t()
	var rear := player.rear_bumper_u()
	player.cars.erase(player.get_car_by_instance(id))
	# When shunting in backwards keep the receiving end in the station. Otherwise
	# a shorter consist could be parked just outside the following hold target.
	if not player.overlaps_node_clearance(graph,node,STOP_RADIUS):
		player.front_bumper_u = rear + player.total_length()
	player.refresh_poses(graph)
	_released_mass(old_mass)
	_update_switch_locks()
	_emit("CAR_DROPPED",{"car_instance_id":id})
	return true


func _evaluate_rules() -> void:
	var i := 0
	while i < _rules.size() and phase == "playing":
		var rule: Dictionary = _rules[i]
		var measure := sim_time
		match rule.when:
			"task": measure = task_index
			"kills": measure = kills
			"station": measure = INF if player.overlaps_node_clearance(graph,rule.station,STOP_RADIUS) else -INF
		if measure + EPS < rule.at:
			i += 1
			continue
		_rules.remove_at(i)
		var amount := int(rule.value)
		var line := str(rule.text)
		match rule.action:
			"cash": cash = maxi(0,cash+amount)
			"fuel": fuel_pct = clampf(fuel_pct+amount,0.0,100.0)
			"weather": weather.kind = clampi(amount,0,3)
			"attack":
				_dispatch(amount)
				_deploy()
			"win": _win()
			"lose": _fail_mission("未达成剧本要求。" if line.is_empty() else line)
		_tell(line)


func _win() -> void:
	phase = "won"
	_force_standstill()
	_emit("MISSION_WON",{"cash":cash})
