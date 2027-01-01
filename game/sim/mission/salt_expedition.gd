extends "res://sim/mission/salt_world.gd"

# 区段补给和炮位随本次行车建立，读档沿用同一布局。
const Forts := preload("res://sim/mission/salt_forts.gd")
const Def := preload("res://sim/mission/salt_defense.gd")
const REVERSE_EDGE := "09-09!"
const NINE_CLEAR := 80.0
const NINE_END := 2250.0
const REPAIR := ["01","03","05","08","10"]
const EMBATTLED := ["02","07","08","11"]
var depots := {}


func start(route: int, difficulty: int, loco_id: String = "loco_frog", guns: Array = ["turret_cannon"],
		wave: int = 0, profile: Dictionary = {}, restoring := false) -> Dictionary:
	var res := super.start(route,difficulty,loco_id,guns,wave,profile,restoring)
	if not res.ok: return res
	Forts.install(self)
	depots.clear()
	bundle.level.bonuses = []
	for i in range(1,12):
		var id := "%02d" % i
		var edge := id+"-"+id+"!"
		var at := graph.get_edge_length(edge)*0.61
		var kind := "repair" if id in REPAIR else "cash"
		var drop := {"id":id, "edge_id":edge, "s":at, "kind":kind,
			"amount":700 if id in EMBATTLED else 450,"fuel":35.0 if id in EMBATTLED else 23.0}
		bundle.level.bonuses.append(drop)
		depots[id] = {"edge":edge,"at":at,"pose":graph.sample_raw_edge(edge,at),"kind":kind}
	checkpoints.clear()
	events = events.filter(func(ev): return ev.type!="CHECKPOINT_SAVED")
	save_checkpoint("海津发车")
	return res


func scan() -> void:
	super.scan()
	# Discovery is part of the simulation. Zooming and map inspection must not unlock points.
	var loco := player.find_loco()
	for id: String in depots:
		var edge: String = depots[id].edge
		if not dispatch.seen.has(edge) and (loco.pos as Vector2).distance_squared_to(graph.nodes[id].pos) < 1210000.0:
			dispatch.seen[edge] = true
			_emit("SIDING_FOUND",{"siding":id})
	if facing.is_valid_int() and not dispatch.seen.has(facing+"-"+facing+"!"):
		facing = ""
		facing_distance = INF


func _check_bonuses() -> void:
	# All depots are inside the sidings. A train on a parallel line cannot claim them.
	for car in player.cars:
		if String(car.edge_id).ends_with("!"):
			if not collected_bonuses.has(car.edge_id.left(2)):
				super._check_bonuses()
			return


func shunting_nine() -> bool:
	return dispatch.get("reverse_nine",false)


func can_take_nine() -> bool:
	if dispatch.spur!="" or not dispatch.seen.has(REVERSE_EDGE): return false
	var rear := player.get_rear_bumper_loc(graph)
	if combat_stats.has("mu_power") and OrderBook._past_nine(self,player.find_loco()): return false
	return rear.edge_id=="09-X" and rear.raw_s>NINE_CLEAR and rear.raw_s<NINE_END and graph.nodes["09"].locked_by==""


func change_points() -> String:
	# 09 joins the southbound route trailing. Stop beyond it, then use the rear cab.
	if can_take_nine():
		if shunting_nine():
			_leave_nine()
			return "09 已恢复正线，按 G 行车。"
		_set_points("09",REVERSE_EDGE)
		dispatch.reverse_nine = true
		apply_command({"action":"brake"})
		return "09 股道已开通。停稳按 R 倒入，领料后按 G 返回。"
	if shunting_nine(): return "倒入 09 后按 G 原路开出。"
	return super.change_points()


func _leave_nine() -> void:
	_set_points("09","g-09")
	dispatch.reverse_nine = false
	dispatch.spur = ""
	scan()


func _yard() -> void:
	# F is already the next order here, but its reverse interlock belongs to the yard.
	if not shunting_nine(): super._yard()


func _spur(loco: Dictionary) -> void:
	if not shunting_nine():
		super._spur(loco)
		return
	var rear := player.get_rear_bumper_loc(graph)
	if rear.edge_id==REVERSE_EDGE:
		dispatch.spur = "09"
		if player.target_speed_kmh<0 and graph.get_edge_length(REVERSE_EDGE)-rear.raw_s < stopping_distance_u()+155:
			apply_command({"action":"brake"})
	elif rear.edge_id=="09-X" and rear.raw_s>NINE_CLEAR and graph.nodes["09"].locked_by=="" and player.target_speed_kmh>0:
		_leave_nine()
		_emit("NINE_CLEAR")


const REPAIR_INTERVAL := 24.0


func repair_wait() -> float:
	return maxf(0.0,float(dispatch.get("crew_ready",0.0))-sim_time) if difficulty_index==3 else 0.0


# ROW-G15：全车无伤且能源 > 85% 时 H 直接拒绝（FULL_HP），不扣费、不写检查点。
# 真重伤/真缺能源仍可按原价 $250 急救；最高档保留 24 秒冷却与基类的过期报价校验。
func _repair_not_needed() -> bool:
	if combat_stats.has("mu_power"): return not mu_repair_needed()
	for pc in player.cars:
		if pc.role == "bounty" and float(pc.hp) <= 0.0:
			continue
		if float(pc.hp) < float(pc.max_hp):
			return false
	return float(fuel_pct) > 85.0


func apply_command(cmd: Dictionary) -> Dictionary:
	if cmd.get("action")!="buy_field_repair" or phase!="playing":
		return super.apply_command(cmd)
	if _repair_not_needed():
		return {"ok":false,"reason":"FULL_HP"}
	if difficulty_index!=3:
		return super.apply_command(cmd)
	if repair_wait()>0.0:
		return {"ok":false,"reason":"RELOADING"}
	# The base class saves the checkpoint inside a successful repair.
	dispatch.crew_ready = sim_time+REPAIR_INTERVAL
	var res := super.apply_command(cmd)
	if not res.ok: dispatch.erase("crew_ready")
	return res


# ROW-G15：统计手动炮的有效直击，并确保 dispatch 旧档字段有默认值。
func _spawn_projectile(origin: Vector2, target_pos: Vector2, side: String, spec: Dictionary, car_id: String = "") -> void:
	super._spawn_projectile(origin, target_pos, side, spec, car_id)
	if side == "player" and not projectiles.is_empty() and String(spec.get("control", "")) == "manual":
		projectiles.back()["g15_manual"] = true


func _apply_player_hit(impact_pos: Vector2, proj: Dictionary, direct_en: Dictionary) -> void:
	var was_alive := not direct_en.is_empty() and bool(direct_en.get("alive", false))
	var before_hp := float(direct_en.get("hp", 0.0)) if was_alive else 0.0
	super._apply_player_hit(impact_pos, proj, direct_en)
	if not bool(proj.get("g15_manual", false)) or not was_alive:
		return
	if float(direct_en.get("hp", 0.0)) >= before_hp:
		return
	Def.ensure_stats(self)
	if combat_stats.get("dispatch") is Dictionary:
		var d: Dictionary = combat_stats["dispatch"]
		d["manual_hits"] = int(d.get("manual_hits", 0)) + 1
		Def.on_manual_hit(self)


func red_status() -> String:
	var red: Dictionary = combat_stats.salt.battle.red
	if bool(red.get("destroyed", false)): return "回援红布车已击毁" if red.get("returned",false) else "红布车已击毁"
	if bool(red.get("returned", false)): return "红布车已回援（带伤，余 %d 耐久）" % int(ceil(float(red.get("hp", 0.0))))
	if bool(red.get("returning", false)): return "红布车带伤脱离（余 %d 耐久），尾战将回援" % int(ceil(float(red.get("hp", 0.0))))
	if bool(red.get("spawned", false)):
		if red.get("alive",false) and done("B"): return "红布车已脱离，留意虎岭回援"
		return "红布车仍在活动"
	return "尚未遇到红布车"


# G15-A：压制奖励给任务车的“下击减伤”层数在这里消耗（每层只挡一次，减伤 50%）。
func _damage_player_car(c: Dictionary, dmg: float) -> void:
	if phase == "playing" and float(c.get("hp", 0.0)) > 0.0 and dmg > 0.0:
		if combat_stats.get("salt") is Dictionary and combat_stats.salt.get("battle") is Dictionary:
			var b: Dictionary = combat_stats.salt.battle
			var shields = b.get("shields", {})
			if shields is Dictionary:
				var cid := String(c.get("instance_id", ""))
				var n := int(shields.get(cid, 0))
				if n > 0:
					var cut := dmg * Def.SHIELD_CUT
					dmg -= cut
					shields[cid] = n - 1
					if int(shields[cid]) <= 0:
						shields.erase(cid)
					Def.notice(self, "%s 防护挡下 %d 伤害（余 %d 层）。" % [cargo_label(c), int(round(cut)), n - 1], 1.8, false)
	super._damage_player_car(c, dmg)
