extends RefCounted

const Def := preload("res://sim/mission/salt_defense.gd")

# 三号门吊（level_02_salt）战斗调度。
# 只通过 SimulationWorld 的现有接口工作：_spawn_enemy_from_doc、_emit、graph、player 等。
# 所有状态保存在 s.combat_stats["salt"]["battle"]，可随检查点快照与还原。
# 触发全部依赖"当前所在边 + 边内里程 + 是否在安全区"，每段只触发一次：
# 倒车、停车、绕圈都不会让同一段重新出兵；没有按时间无限刷新的波次。

const SAFE_NODES := {
	"A": 1100.0, "B": 900.0, "C": 900.0, "D": 900.0, "E": 1250.0,
	"g": 900.0, "X": 1700.0, "F": 1700.0, "H": 1700.0,
}
const SAFE_NAMES := {
	"A": "海津", "B": "渔浦", "C": "三号门吊", "D": "洗车所", "E": "清泉站",
	"g": "沙里", "X": "东场口", "F": "龙浦库", "H": "虎岭",
}
# 这些节点周边属于龙浦/虎岭调车区：不投普通巡逻队，由固定桥段、终局战负责。
const EAST_BLACK := ["X", "X2", "10", "u", "v", "R", "B2", "p", "h", "H", "z"]
# 有专门桥段的边不再叠加普通巡逻队。
const GENERIC_EXCLUDE := ["A-a", "a-c", "x-X", "q-x", "y-x", "N-M", "M-05", "05-S", "F-p", "p-h", "p-z", "z-h", "h-H"]
const BRIDGE_EDGES := ["N-M", "M-05", "05-S"]
const HIDDEN := {
	"02": {"edge": "02-02!", "title": "旧矿警哨", "cats": ["enemy_c41", "enemy_c06"]},
	"07": {"edge": "07-07!", "title": "竖井泵站", "cats": ["enemy_c06", "enemy_gun_truck"]},
	"08": {"edge": "08-08!", "title": "鹰堡内门", "cats": ["enemy_bunker", "enemy_c24"]},
	"11": {"edge": "11-11!", "title": "南堤路卡", "cats": ["enemy_c28", "enemy_c41"]},
}
const HIDDEN_ORDER := ["02", "07", "08", "11"]
const LIGHT := ["enemy_c01", "enemy_c02", "enemy_c03", "enemy_c04", "enemy_c06", "enemy_c07", "enemy_c08",
	"enemy_c11", "enemy_c16", "enemy_c17", "enemy_c18", "enemy_c22", "enemy_c26"]
# 尾追位必须够快、且出生时已落进射程，否则只能吃尾气（不会开火）。
const FAST := ["enemy_c01", "enemy_c02", "enemy_c03", "enemy_c04", "enemy_c17", "enemy_c18", "enemy_c26"]
const ARMOR := ["enemy_c19", "enemy_c21", "enemy_c24", "enemy_c25", "enemy_c27", "enemy_c28", "enemy_c29",
	"enemy_c30", "enemy_c31", "enemy_c32", "enemy_c33"]
const SUPPORT := ["enemy_c05", "enemy_c09", "enemy_c10", "enemy_c12", "enemy_c13", "enemy_c14", "enemy_c15",
	"enemy_c20", "enemy_c23"]
const FACILITY := ["enemy_c41", "enemy_c42", "enemy_c43", "enemy_c44", "enemy_c45"]
const AIR := ["enemy_c49", "enemy_c50", "enemy_c51", "enemy_c52", "enemy_c53", "enemy_c56", "enemy_c57", "enemy_c58"]
const ENGAGE_RADIUS := 750.0
# 常规 sector 的地形编成：同一长线上依次出现港堤车队、盐田炮位、湖湾补给队、港堤伏兵。
# 每种都带一个可识别的重点目标；后援资格挂在重点目标身上（见 _fire 的 unless_dead）。
const SQUAD_TERRAINS := [
	{"name": "港堤车队", "label": "领队", "cats": ["enemy_c24", "enemy_c28", "enemy_c19"], "ahead": 520.0, "lat": 270.0},
	{"name": "盐田炮位", "label": "炮位", "cats": ["enemy_c43", "enemy_c41", "enemy_bunker"], "ahead": 560.0, "lat": 300.0},
	{"name": "湖湾补给队", "label": "通信车", "cats": ["enemy_c05", "enemy_c09"], "ahead": 470.0, "lat": -290.0},
	{"name": "港堤伏兵", "label": "领队", "cats": ["enemy_gun_truck"], "ahead": 440.0, "lat": 260.0},
]
const GENERIC_SPACING := 3400.0
# 错开的一次性截击：a-c 后半、长栈桥南/北两端、盐池长边五段。y-x 不再用普通巡逻队，避免同一热点多队叠在一起。
const CUT_INS := [
	{"edge": "a-c", "lo": 0.58, "hi": 0.74, "variant": 0, "title": "港堤公路截击"},
	{"edge": "05-S", "lo": 0.38, "hi": 0.62, "variant": 1, "title": "长栈桥南端截击"},
	{"edge": "N-M", "lo": 0.38, "hi": 0.62, "variant": 1, "title": "长栈桥北端截击"},
	{"edge": "y-x", "lo": 0.045, "hi": 0.115, "variant": 2, "title": "盐田直堤截击·一"},
	{"edge": "y-x", "lo": 0.325, "hi": 0.395, "variant": 2, "title": "盐田直堤截击·二"},
	{"edge": "y-x", "lo": 0.515, "hi": 0.585, "variant": 2, "title": "盐田直堤截击·三"},
	{"edge": "y-x", "lo": 0.685, "hi": 0.755, "variant": 2, "title": "盐田直堤截击·四"},
	{"edge": "y-x", "lo": 0.855, "hi": 0.925, "variant": 2, "title": "盐田直堤截击·五"},
]
# 龙浦外侧超长弯（EAST_BLACK 相邻、>=6 km）只放稀疏游击队：离任何安全区 >=1800u、相邻集结点间距 >=7000u。
const REMOTE_SPACING := 7000.0
const REMOTE_CLEARANCE := 1800.0
const REMOTE_MIN_LEN := 6000.0
const REMOTE_HALF_WIDTH := 900.0


static func _operations(s) -> bool:
	if s == null:
		return false
	var stats = s.combat_stats
	if not (stats is Dictionary):
		return false
	var d = stats.get("dispatch", {})
	return d is Dictionary and bool(d.get("operations", false))


static func _both_oils_alive(s) -> bool:
	for cid in ["oil21", "oil24"]:
		var car: Dictionary = s.player.get_car_by_instance(String(cid))
		if car.is_empty() or float(car.get("hp", 0.0)) <= 0.0:
			return false
	return true


static func begin(s) -> void:
	if s == null:
		return
	var st: Dictionary = {}
	if s.combat_stats.get("salt") is Dictionary:
		st = s.combat_stats["salt"]
	else:
		s.combat_stats["salt"] = st
	if not (st.get("note") is String):
		st["note"] = ""
	if not st.has("until"):
		st["until"] = 0.0
	if not (st.get("phase") is String):
		st["phase"] = "outbound"
	st["battle"] = {
		"segments": {},
		"pending": [],
		"track": {},
		"remote": {},
		"frame": {"t": -1.0, "x": 0.0, "y": 0.0, "ax": 1.0, "ay": 0.0},
		"stats": {"spawned": 0, "planned": 0, "engaged": 0, "fired": 0, "killed": 0,
			"withdrawn": 0, "departed": 0, "canceled": 0, "pruned": 0, "missing": 0,
			"waves": 0, "encounters": 0, "air": 0, "ground": 0, "facility": 0, "shots": 0, "intercepts": 0,
			"peak_active": 0, "active": 0},
		"shots_base": int(s.combat_stats.get("enemy_shots", 0)),
		"last_safe": "",
		"red": {"hp": -1.0, "max_hp": -1.0, "alive": false, "destroyed": false, "spawned": false},
		"final_fired": false,
	}
	Def.ensure_stats(s)


static func step(s, dt: float) -> void:
	if s == null:
		return
	if String(s.phase) != "playing":
		return
	var b := _battle(s)
	if b.is_empty():
		return
	Def.ensure_stats(s)
	var loco: Dictionary = s.player.find_loco()
	if loco.is_empty():
		return
	_refresh_frame(s, b, loco)
	_track_units(s, b, loco)
	var safe := _in_safe(s, loco)
	if safe != String(b.get("last_safe", "")):
		b["last_safe"] = safe
		if safe != "":
			# Withdraw the preceding engagement's shells with the pursuing units.
			for i in range(s.projectiles.size()-1,-1,-1):
				if s.projectiles[i].side=="enemy": s.projectiles.remove_at(i)
			s._emit("SALT_SAFE_ZONE", {"node": safe, "name": String(SAFE_NAMES.get(safe, safe)), "inside": true})
			_say(s, b, "进入安全区（%s）：追兵脱离，交接与调车期间不会交火。" % String(SAFE_NAMES.get(safe, safe)), 3.6, false)
		else:
			s._emit("SALT_SAFE_ZONE", {"node": "", "name": "", "inside": false})
	_expire(s, b, loco, safe)
	_spawn_due(s, b)
	_triggers(s, b, loco, safe)
	_resolve_intercepts(s, b)
	var stats: Dictionary = b.stats
	stats["shots"] = maxi(0, int(s.combat_stats.get("enemy_shots", 0)) - int(b.get("shots_base", 0)))
	var active_ours := 0
	for en in s.active_enemies:
		if bool(en.get("alive", false)) and String(en.get("id", "")).begins_with("salt_"):
			active_ours += 1
	stats["active"] = active_ours
	if active_ours > int(stats.get("peak_active", 0)):
		stats["peak_active"] = active_ours
	_compact(s, b)


static func _battle(s) -> Dictionary:
	if not (s.combat_stats.get("salt") is Dictionary):
		begin(s)
		return s.combat_stats["salt"]["battle"]
	var st: Dictionary = s.combat_stats["salt"]
	if not (st.get("battle") is Dictionary):
		begin(s)
	return st["battle"]


static func _diff_size(s) -> int:
	var idx := clampi(int(s.difficulty_index), 0, s.DIFFICULTIES.size() - 1)
	return int(s.DIFFICULTIES[idx].size)


# 难度 2/3 的额外压力档：常规与前线警戒（0/1）为 0，高危突防为 1，全面封锁为 2。
static func _press(s) -> int:
	return maxi(0, clampi(int(s.difficulty_index), 0, s.DIFFICULTIES.size() - 1) - 1)


# 八种敌情（0..7）不只改变通用巡逻小队：同类敌人按族内序号轮换。
# 轻侦察、运输、轮式、履带、重装、据点、旋翼机、固定翼各成一族（c01..c64，每族 8 个；
# 固定据点只用 c41..c45，避免把沙袋直接换成高血量指挥所）。偏移只由 variant 决定，
# variant 0 保持原编成，其余敌情每次出发都是同一份可复现的敌情表。
static func _alert_cat(s, cat: String) -> String:
	if not cat.begins_with("enemy_c") or cat.length() != 9:
		return cat
	var n := int(cat.substr(7, 2))
	if n < 1 or n > 64:
		return cat
	var start := 1 + ((n - 1) / 8) * 8
	var size := 5 if start == 41 else 8
	var kind := int(s.variant) % 8
	if start == 41:
		kind = kind % size
	var out := "enemy_c%02d" % (start + (n - start + kind) % size)
	if s.bundle.get("enemies", {}).has(out):
		return out
	return cat


static func _role_domain(role: String) -> String:
	if role == "air":
		return "air"
	if role == "facility":
		return "facility"
	return "ground"


static func _alert_lineup(s, descs: Array) -> Array:
	if int(s.variant) == 0:
		return descs
	var out: Array = []
	for d in descs:
		var nd: Dictionary = (d as Dictionary).duplicate(true)
		var before := String(nd.get("cat", ""))
		var after := _alert_cat(s, before)
		var spec: Dictionary = s.bundle.get("enemies", {}).get(after, {})
		if not spec.is_empty() and String(spec.get("domain", "ground")) == _role_domain(String(nd.get("role", "ground"))):
			nd["cat"] = after
		out.append(nd)
	return out


static func _both_oils(s) -> bool:
	var has_a := false
	var has_b := false
	var a := false
	var b := false
	for m in s.manifest_state:
		var mid := String(m.get("id", ""))
		if mid == "m_21":
			has_a = true
			a = bool(m.get("done", false))
		elif mid == "m_24":
			has_b = true
			b = bool(m.get("done", false))
	if has_a and has_b:
		return a and b
	if has_a and not a:
		return false
	if has_b and not b:
		return false
	return s.player.has_car_instance("oil21") and s.player.has_car_instance("oil24")


static func _refresh_frame(s, b: Dictionary, loco: Dictionary) -> void:
	var now := float(s.sim_time)
	var pos: Vector2 = loco.get("pos", Vector2.ZERO)
	var f: Dictionary = b.frame
	if f.has("x") and f.has("y"):
		var prev := Vector2(float(f.x), float(f.y))
		var moved := pos.distance_to(prev)
		if moved > 0.4 and f.has("t") and now - float(f.t) <= 0.4:
			var u := (pos - prev) / moved
			f["ax"] = u.x
			f["ay"] = u.y
			f["t"] = now
			f["x"] = pos.x
			f["y"] = pos.y
			return
	var spd := float(s.player.speed_kmh)
	var sign_dir := 1.0
	if spd < -0.5:
		sign_dir = -1.0
	elif spd <= 0.5 and int(s.last_travel_sign) < 0:
		sign_dir = -1.0
	var ang := float(loco.get("angle", 0.0)) + (PI if sign_dir < 0.0 else 0.0)
	var u2 := Vector2.RIGHT.rotated(ang)
	f["ax"] = u2.x
	f["ay"] = u2.y
	f["t"] = now
	f["x"] = pos.x
	f["y"] = pos.y


static func _in_safe(s, loco: Dictionary) -> String:
	if loco.has("mu_group"):
		if loco.edge_id=="A-a" and loco.raw_s<=1440.0: return "A"
		if s.approach in ["B","C","D","E"] and not s.done(s.approach):
			var berth:Dictionary=s.BERTHS[s.approach]
			var target:Dictionary=s._station_car(s.approach)
			if not target.is_empty() and target.hp>0:
				var station_s:float=s._berth_s(berth,target.edge_id)
				if absf(target.raw_s-station_s)<float(SAFE_NODES[s.approach]): return s.approach
	var eid := String(loco.get("edge_id", ""))
	if eid.to_lower().contains("yard"):
		return "F"
	var pos: Vector2 = loco.get("pos", Vector2.ZERO)
	for nid in SAFE_NODES.keys():
		var node: Dictionary = s.graph.nodes.get(String(nid), {})
		if node.is_empty():
			continue
		var np: Vector2 = node.get("pos", Vector2.ZERO)
		if pos.distance_to(np) <= float(SAFE_NODES[nid]):
			return String(nid)
	return ""


static func _track_units(s, b: Dictionary, loco: Dictionary) -> void:
	var now := float(s.sim_time)
	var stats: Dictionary = b.stats
	var track: Dictionary = b.track
	var cars: Array = s.player.cars
	var r2 := ENGAGE_RADIUS * ENGAGE_RADIUS
	for en in s.active_enemies:
		var uid := String(en.get("id", ""))
		if not track.has(uid):
			continue
		var tr: Dictionary = track[uid]
		if bool(en.get("alive", false)):
			tr["hp"] = float(en.get("hp", 0.0))
			if not bool(tr.get("engaged", false)):
				var near := false
				var ep: Vector2 = en.get("pos", Vector2.ZERO)
				for c in cars:
					if float(c.get("hp", 0.0)) > 0.0:
						var cp: Vector2 = c.get("pos", Vector2.ZERO)
						if cp.distance_squared_to(ep) <= r2:
							near = true
							break
				if near:
					tr["engaged"] = true
					tr["engaged_t"] = now
					stats["engaged"] = int(stats.get("engaged", 0)) + 1
			var cd := float(en.get("cooldown", 0.0))
			if not bool(tr.get("fired", false)):
				if cd > float(tr.get("cd", cd)) + 0.03:
					tr["fired"] = true
					tr["fired_t"] = now
					stats["fired"] = int(stats.get("fired", 0)) + 1
			tr["cd"] = cd
			var special := String(tr.get("special", ""))
			if special == "red" or special == "red_final":
				var red: Dictionary = b.red
				red["hp"] = float(en.get("hp", 0.0))
				red["max_hp"] = float(en.get("max_hp", 0.0))
		elif not bool(tr.get("dead_counted", false)):
			tr["dead_counted"] = true
			var reason := String(en.get("exit_reason", ""))
			tr["dead"] = true
			tr["dead_reason"] = reason
			if reason == "destroyed":
				stats["killed"] = int(stats.get("killed", 0)) + 1
				if String(tr.get("special", "")) == "red" or String(tr.get("special", "")) == "red_final":
					var red2: Dictionary = b.red
					red2["hp"] = 0.0
					red2["alive"] = false
					red2["destroyed"] = true
			elif reason == "departed":
				stats["departed"] = int(stats.get("departed", 0)) + 1
	# 红布车被安全区/超时撤回时不算击毁，剩余耐久保留到终局战。
	var red3: Dictionary = b.red
	if float(red3.get("hp", 0.0)) > 0.0 and not bool(red3.get("destroyed", false)):
		red3["alive"] = true


static func _withdraw(s, b: Dictionary, uid: String) -> void:
	for en in s.active_enemies:
		if String(en.get("id", "")) == uid and bool(en.get("alive", false)):
			en["alive"] = false
			en["exit_reason"] = "withdrew"
			b.stats["withdrawn"] = int(b.stats.get("withdrawn", 0)) + 1


static func _end_segment(s, b: Dictionary, key: String, reason: String) -> void:
	var seg: Dictionary = b.segments.get(key, {})
	if seg.is_empty() or bool(seg.get("ended", false)):
		return
	seg["ended"] = true
	seg["end_t"] = float(s.sim_time)
	seg["end_reason"] = reason
	for uid in seg.get("units", []):
		var ut: Dictionary = b.track.get(String(uid), {})
		if String(ut.get("special", "")) == "red" and float(ut.get("hp", 0.0)) > 0.0 and not bool(ut.get("dead", false)):
			Def.red_escape(s, b, seg)
			break
	for uid in seg.get("units", []):
		_withdraw(s, b, String(uid))
	var keep: Array = []
	for it in b.pending:
		if String(it.get("seg", "")) == key:
			b.stats["canceled"] = int(b.stats.get("canceled", 0)) + 1
		else:
			keep.append(it)
	b.pending = keep


static func _any_unit_near(s, seg: Dictionary, center: Vector2, radius: float) -> bool:
	var ids: Array = seg.get("units", [])
	var r2 := radius * radius
	for en in s.active_enemies:
		if not bool(en.get("alive", false)):
			continue
		if not ids.has(String(en.get("id", ""))):
			continue
		var ep: Vector2 = en.get("pos", Vector2.ZERO)
		if ep.distance_squared_to(center) <= r2:
			return true
	return false


static func _expire(s, b: Dictionary, loco: Dictionary, safe: String) -> void:
	var now := float(s.sim_time)
	var lpos: Vector2 = loco.get("pos", Vector2.ZERO)
	var leid := String(loco.get("edge_id", ""))
	for key in b.segments.keys():
		var seg: Dictionary = b.segments[key]
		if bool(seg.get("ended", false)):
			continue
		# 新运营尾战只认两解：到H时双罐仍活，或红布车确被击毁（由
		# _resolve_intercepts 处理）。TTL、离边、退F和其它安全区都不收段。
		if String(key) == "final" and _operations(s):
			if safe == "H" and _both_oils_alive(s):
				_end_segment(s, b, String(key), "safe")
			continue
		var age := now - float(seg.get("fired", now))
		var reason := ""
		if safe != "":
			reason = "safe"
		elif age > float(seg.get("ttl", 28.0)):
			reason = "ttl"
		elif String(seg.get("leash", "")) != "" and age > 0.4 and leid != String(seg.get("leash", "")):
			reason = "leash"
		else:
			var leave: Array = seg.get("leave_edges", [])
			if not leave.is_empty() and age > float(seg.get("leave_grace", 1.0)) and not leave.has(leid):
				reason = "left"
			elif age > 4.0 and not _any_unit_near(s, seg, lpos, 3600.0):
				reason = "far"
		if reason != "":
			_end_segment(s, b, String(key), reason)


static func _spawn_due(s, b: Dictionary) -> void:
	var now := float(s.sim_time)
	var keep: Array = []
	for it in b.pending:
		if float(it.get("at", 0.0)) > now:
			keep.append(it)
			continue
		var key := String(it.get("seg", ""))
		var seg: Dictionary = b.segments.get(key, {})
		if seg.is_empty() or bool(seg.get("ended", false)):
			b.stats["canceled"] = int(b.stats.get("canceled", 0)) + 1
			continue
		var guard := String(it.get("unless_dead", ""))
		if guard != "":
			var gt: Dictionary = b.track.get(guard, {})
			if bool(gt.get("dead", false)):
				b.stats["canceled"] = int(b.stats.get("canceled", 0)) + 1
				continue
		_spawn_pending(s, b, it)
	b.pending = keep


# 重点目标全部被击毁（且战斗段仍存活）即完成一次及时拦截。
static func _resolve_intercepts(s, b: Dictionary) -> void:
	for key in b.segments.keys():
		var seg: Dictionary = b.segments[key]
		if bool(seg.get("ended", false)) or bool(seg.get("intercepted", false)):
			continue
		var keys: Array = seg.get("keys", [])
		if keys.is_empty():
			continue
		var all_down := true
		for uid in keys:
			var tr: Dictionary = b.track.get(String(uid), {})
			if tr.is_empty() or not bool(tr.get("dead", false)) or String(tr.get("dead_reason", "")) != "destroyed":
				all_down = false
				break
		if all_down:
			Def.complete(s, b, String(key))
			# 优先级目标只能按“destroyed”计；被系统撤回的敌人不会进到这里。
			# 红布车击毁后收拢残敌并消段；没有红布车或未击毁时仍只能冲H。
			if String(key) == "final" and _operations(s):
				_end_segment(s, b, String(key), "intercepted")


static func _spawn_pending(s, b: Dictionary, it: Dictionary) -> void:
	var doc: Dictionary = (it.get("doc", {}) as Dictionary).duplicate(true)
	var cat := String(doc.get("enemy_id", ""))
	if not s.bundle.get("enemies", {}).has(cat):
		b.stats["missing"] = int(b.stats.get("missing", 0)) + 1
		return
	s._spawn_enemy_from_doc(doc)
	if s.active_enemies.is_empty():
		return
	var inst: Dictionary = s.active_enemies.back()
	if String(inst.get("id", "")) != String(it.get("uid", "")):
		return
	var hp := float(it.get("hp", -1.0))
	if hp > 0.0:
		inst["hp"] = minf(hp, float(inst.get("max_hp", hp)))
	var uid := String(it.get("uid", ""))
	var special := String(it.get("special", ""))
	var domain := String(inst.get("domain", "ground"))
	var prio := String(it.get("priority", ""))
	if special == "red" or special == "red_final":
		prio = "红布车"
	if prio != "":
		inst["priority_target"] = prio
	b.track[uid] = {"cat": cat, "seg": String(it.get("seg", "")), "t": float(s.sim_time),
		"cd": float(inst.get("cooldown", 0.0)), "engaged": false, "fired": false, "dead_counted": false,
		"hp": float(inst.get("hp", 0.0)), "max_hp": float(inst.get("max_hp", 0.0)), "special": special,
		"priority": prio, "dead": false, "dead_reason": ""}
	b.stats["spawned"] = int(b.stats.get("spawned", 0)) + 1
	b.stats[domain] = int(b.stats.get(domain, 0)) + 1
	if special == "red" or special == "red_final":
		var red: Dictionary = b.red
		red["spawned"] = true
		red["alive"] = float(inst.get("hp", 0.0)) > 0.0
		red["destroyed"] = false
		red["hp"] = float(inst.get("hp", 0.0))
		red["max_hp"] = float(inst.get("max_hp", 0.0))
		if special == "red_final":
			red["returned"] = true
			red["returning"] = false
		if special == "red" and not bool(red.get("advised", false)):
			red["advised"] = true
			Def.notice(s, "优先目标「红布车」：击毁可断其后援并触发战地抢护；若带伤逃脱，将在虎岭尾战回援。", 4.8, true)


static func _compact(s, b: Dictionary) -> void:
	var keep: Array = []
	var removed := 0
	for en in s.active_enemies:
		if String(en.get("id", "")).begins_with("salt_") and not bool(en.get("alive", false)):
			removed += 1
			continue
		keep.append(en)
	if removed > 0:
		s.active_enemies.clear()
		for en in keep:
			s.active_enemies.append(en)
		b.stats["pruned"] = int(b.stats.get("pruned", 0)) + removed


static func _say(s, b: Dictionary, text: String, dur := 3.8, force := false) -> void:
	var st: Dictionary = s.combat_stats["salt"]
	var now := float(s.sim_time)
	if not force and String(st.get("note", "")) != text and float(st.get("until", 0.0)) > now + 0.25:
		return
	st["note"] = text
	st["until"] = now + dur


static func _triggers(s, b: Dictionary, loco: Dictionary, safe: String) -> void:
	if safe != "":
		return
	var eid := String(loco.get("edge_id", ""))
	if not s.graph.edges.has(eid):
		return
	var elen := float(s.graph.edges[eid].length)
	var raw_s := float(loco.get("raw_s", 0.0))
	var now := float(s.sim_time)

	# 1) 隐藏支线伏击：02 / 07 / 08 / 11。进入隐藏边即触发，退回岔口即脱离，整局只此一次。
	for hid in HIDDEN_ORDER:
		var hkey := "hid_" + String(hid)
		if b.segments.has(hkey):
			continue
		var info: Dictionary = HIDDEN[hid]
		if eid != String(info.edge):
			continue
		var hd := _desc_hidden(s, b, hkey, info.cats)
		if _fire(s, b, hkey, "hidden_" + String(hid), String(info.title), "ambush", 28.0, hd,
				{"leash": eid, "leave_grace": 0.35}):
			_say(s, b, "伏击！%s：两侧同时压上来，沿原路退出岔口即可脱离，本趟不会再有第二次。" % String(info.title), 4.6, true)

	# 2) 港外干道：出库后与列车并行，进渔浦预告灯前脱离。
	if not b.segments.has("depart") and eid == "a-c" and (raw_s <= 2200.0 or raw_s >= elen - 1200.0):
		if _fire(s, b, "depart", "depart", "港外干道", "road", 26.0, _desc_depart(s, b, "depart"), {"leave_grace": 1.0}):
			_say(s, b, "港外干道：通信吉普与红布机枪卡车沿路并行，进渔浦安全区前脱离。", 4.2, true)

	# 3) 长栈桥：桥两端共用一组守军；离开桥区或 30 秒后停火，之后不再刷。
	if not b.segments.has("bridge") and BRIDGE_EDGES.has(eid):
		if _fire(s, b, "bridge", "bridge", "长栈桥", "bridge", 30.0, _desc_bridge(s, b, "bridge"),
				{"leave_edges": BRIDGE_EDGES, "leave_grace": 1.2}):
			_say(s, b, "长栈桥接敌：桥肋后的地堡与机枪卡车共用这一波，过桥即止。", 4.2, true)

	# 4) 盐田直堤空袭：机影掠过只此一轮；沙里线没有这一段。
	if not b.segments.has("air_raid") and eid == "y-x" and raw_s >= elen * 0.28 and raw_s <= elen * 0.72:
		if _fire(s, b, "air_raid", "air_raid", "盐田直堤", "air_raid", 26.0, _desc_air_raid(s, b, "air_raid"), {"leave_grace": 1.0}):
			_say(s, b, "盐面掠过机影！直堤空袭：侦察无人机与KA-1 攻击机只掠一轮，沙里线没有空袭。", 4.4, true)

	# 5) 鹰堡：外墙与内场两段硬仗；南线安静。
	if not b.segments.has("north_k") and eid == "k-o" and (raw_s <= 2000.0 or raw_s >= elen - 2000.0):
		if _fire(s, b, "north_k", "north_k", "鹰堡前哨", "bastion", 30.0, _desc_north(s, b, "north_k", 0), {"leave_grace": 1.0}):
			_say(s, b, "鹰堡前哨：哨塔与巡逻车队封住外墙公路，这里比南线难打。", 4.2, true)
	if not b.segments.has("north_o") and (eid == "o-08" or eid == "o-f") and (raw_s <= 1800.0 or raw_s >= elen - 1800.0):
		if _fire(s, b, "north_o", "north_o", "鹰堡工事", "bastion", 30.0, _desc_north(s, b, "north_o", 1), {"leave_grace": 1.0}):
			_say(s, b, "鹰堡工事：地堡与重步战车封路，别停车，冲过火网。", 4.2, true)
	if not b.segments.has("north_q") and eid == "q-x" and (raw_s <= 1800.0 or raw_s >= elen - 1800.0):
		if _fire(s, b, "north_q", "north_q", "鹰堡出口", "bastion", 30.0, _desc_north(s, b, "north_q", 2), {"leave_grace": 1.0}):
			_say(s, b, "鹰堡出口：最后一道封锁线，冲出去就是东场口方向。", 4.2, true)

	# 6) 沙里外线：轻装骚扰，矮棚站区安全。
	if not b.segments.has("south_y") and eid == "Y-g" and raw_s >= elen - 2700.0:
		if _fire(s, b, "south_y", "south_y", "沙里外线", "south", 24.0, _desc_south(s, b, "south_y"), {"leave_grace": 1.0}):
			_say(s, b, "沙里外线：只有轻装巡逻队，没有空袭；进沙里站区即脱离。", 3.8, true)

	# 7) 东场口前最后一波：进入龙浦安全半径前脱离，站内调车不挨打。
	if not b.segments.has("east_gate") and ((eid == "q-x" and raw_s >= elen - 3600.0) or (eid == "09-X" and raw_s >= elen - 3600.0)):
		if _fire(s, b, "east_gate", "east_gate", "东场口前", "gate", 26.0, _desc_east_gate(s, b, "east_gate"), {"leave_grace": 1.0}):
			_say(s, b, "东场口接敌！进龙浦灯标前追兵会脱离，站内交接和调车不挨打。", 4.2, true)

	# 8) 终局战：必须先接完两张罐车单，且车头已离开龙浦向虎岭方向走。
	if not b.segments.has("final") and _both_oils(s):
		var leaving := (eid == "F-p" and raw_s >= 1900.0) or eid == "p-h" or eid == "p-z"
		if leaving:
			if _fire(s, b, "final", "final", "虎岭尾战", "final", 55.0, _desc_final(s, b, "final"),
					{"leave_edges": ["F-p", "p-h", "p-z", "z-h", "h-H"], "leave_grace": 1.5}):
				_say(s, b, "双罐在列，虎岭尾战！两栖轻坦与残存的红布卡车压上来，进虎岭安全区前脱离。", 4.6, true)

	# 8b) 错开的一次性截击：a-c 后半、长栈桥南/北两端、盐池长边五段。
	# 每段只触发一次；车队经过时按里程依次亮起，短暂交火后（15 秒）脱离，不在同一地点叠兵。
	for ci in range(CUT_INS.size()):
		var cut: Dictionary = CUT_INS[ci]
		if eid != String(cut.edge):
			continue
		if raw_s < float(cut.lo) * elen or raw_s > float(cut.hi) * elen:
			continue
		var ckey := "cut_%d" % ci
		if b.segments.has(ckey):
			continue
		var cd := _desc_cut(s, b, ckey, int(cut.variant))
		if _fire(s, b, ckey, "cut", String(cut.title), "cut", 15.0, cd, {"leave_grace": 0.8}):
			_say(s, b, "%s：截击队从前后错开压上来，短促交火后脱离。" % String(cut.title), 3.0, false)

	# 9) 通用巡逻队：按当前边的里程分段，每段一次。
	if _generic_allowed(s, eid):
		var skey := _sector_key(s, eid, elen, raw_s)
		if skey != "" and not b.segments.has(skey):
			var sd := _desc_squad(s, b, skey)
			if _fire(s, b, skey, "sector", "阵线巡逻队", "sector", 24.0, sd, {"leave_grace": 1.0}):
				var ti := _terrain_idx(s, skey)
				var tinfo: Dictionary = SQUAD_TERRAINS[ti]
				var main_count := sd.filter(func(d): return not bool((d as Dictionary).get("followup", false))).size()
				var warn := "预警·%s：%d 个目标逼近；优先打掉「%s」可断后援并触发战地抢护。" % [String(tinfo.name), main_count, String(tinfo.label)]
				_say(s, b, warn, 3.6, false)
				Def.notice(s, warn, 3.6, false)

	# 10) 龙浦外侧超长弯的稀疏游击队：R/v/B2/v-u 与终局山路 p-z、z-h。
	# 只在离安全区足够远的集结点触发一次；安全区判定在函数开头已拦截，站内/F 龙浦不会刷兵。
	if _remote_allowed(s, eid, elen):
		var centers := _remote_centers(s, b, eid, elen)
		for ri in range(centers.size()):
			if absf(raw_s - float(centers[ri])) > REMOTE_HALF_WIDTH:
				continue
			var rkey := "rem_%s_%d" % [eid, ri]
			if not b.segments.has(rkey):
				var rd := _desc_remote(s, b, rkey)
				if _fire(s, b, rkey, "remote", "龙浦游击队", "remote", 22.0, rd, {"leave_grace": 1.0}):
					_say(s, b, "龙浦游击队：零星车辆沿长弯贴上来，甩开或清掉即可。", 2.8, false)
			break


static func _fire(s, b: Dictionary, key: String, spec: String, title: String, kind: String,
		ttl: float, descs: Array, opts := {}) -> bool:
	if descs.is_empty() or b.segments.has(key):
		return false
	# The southern bypass is the ground-only alternative, including the east gate.
	if s.player.find_loco().edge_id in ["Y-g","g-09","09-X"]:
		descs = descs.filter(func(d): return d.get("role","")!="air")
	# 敌情轮换放在南线空袭过滤之后，保证南线避空袭与安全区规则不被改变。
	descs = _alert_lineup(s, descs)
	var press := _press(s)
	ttl *= 1.0 + 0.20 * float(press)
	var now := float(s.sim_time)
	var seg := {"fired": now, "kind": kind, "title": title, "spec": spec, "ttl": ttl,
		"units": [], "ended": false, "leash": String(opts.get("leash", "")),
		"leave_edges": (opts.get("leave_edges", []) as Array).duplicate(),
		"leave_grace": float(opts.get("leave_grace", 1.0)), "end_reason": "", "end_t": -1.0,
		"keys": [], "key_labels": {}, "intercepted": false}
	b.segments[key] = seg
	for i in range(descs.size()):
		var d: Dictionary = descs[i]
		var doc := _doc_from_desc(s, b, key, i, d)
		var prio := String(d.get("priority", ""))
		if String(d.get("special", "")) == "red" or String(d.get("special", "")) == "red_final":
			prio = "红布车"
		var item := {"at": now + float(d.get("delay", 0.0)), "seg": key, "doc": doc,
			"uid": String(doc.id), "hp": float(d.get("hp", -1.0)), "special": String(d.get("special", "")),
			"priority": prio, "followup": bool(d.get("followup", false))}
		b.pending.append(item)
		seg.units.append(String(doc.id))
		if prio != "":
			seg["keys"].append(String(doc.id))
			seg["key_labels"][String(doc.id)] = prio
	# 后续增援只在重点目标还活着时到场：只修不打要面对更多火力，击毁重点目标则断其后援。
	if not (seg["keys"] as Array).is_empty():
		for it in b.pending:
			if String(it.get("seg", "")) == key and bool(it.get("followup", false)):
				it["unless_dead"] = String(seg["keys"][0])
	b.stats["encounters"] = int(b.stats.get("encounters", 0)) + 1
	b.stats["planned"] = int(b.stats.get("planned", 0)) + descs.size()
	b.stats["waves"] = int(b.stats.get("waves", 0)) + 1
	if spec == "final":
		b["final_fired"] = true
	s._emit("SALT_ENCOUNTER", {"key": key, "title": title, "kind": kind, "count": descs.size(), "spec": spec})
	return true


static func _doc_from_desc(s, b: Dictionary, key: String, idx: int, d: Dictionary) -> Dictionary:
	var f: Dictionary = b.frame
	var fwd := Vector2(float(f.get("ax", 1.0)), float(f.get("ay", 0.0)))
	if fwd.length_squared() < 0.01:
		fwd = Vector2.RIGHT
	fwd = fwd.normalized()
	var rgt := fwd.rotated(PI * 0.5)
	var org := Vector2(float(f.get("x", 0.0)), float(f.get("y", 0.0)))
	var uid := "salt_%s_%02d" % [key, idx]
	var cat := String(d.get("cat", ""))
	var doc := {"id": uid, "enemy_id": cat, "source": "salt"}
	if String(d.get("role", "ground")) == "air":
		var lat := maxf(260.0, float(d.get("lat", 800.0)))
		var p0 := org + fwd * 1600.0 + rgt * (-lat)
		var p1 := org + fwd * 480.0 + rgt * (lat * 0.08)
		var p2 := org + fwd * (-520.0) + rgt * (lat * 1.20)
		doc["waypoints"] = [[p0.x, p0.y], [p1.x, p1.y], [p2.x, p2.y]]
	else:
		var pos := org + fwd * float(d.get("ahead", 0.0)) + rgt * float(d.get("lat", 0.0))
		doc["pos"] = [pos.x, pos.y]
	if d.has("hp"):
		doc["salt_hp"] = float(d.get("hp", -1.0))
	if d.has("special"):
		doc["salt_special"] = String(d.get("special", ""))
	return doc


static func _generic_allowed(s, eid: String) -> bool:
	if eid.contains("!") or GENERIC_EXCLUDE.has(eid):
		return false
	if not s.graph.edges.has(eid):
		return false
	var e: Dictionary = s.graph.edges[eid]
	if float(e.get("length", 0.0)) < 1200.0:
		return false
	if EAST_BLACK.has(String(e.get("from", ""))) or EAST_BLACK.has(String(e.get("to", ""))):
		return false
	if SAFE_NODES.has(String(e.get("from", ""))) and SAFE_NODES.has(String(e.get("to", ""))):
		return false
	return true


static func _sector_key(s, eid: String, elen: float, raw_s: float) -> String:
	var e: Dictionary = s.graph.edges.get(eid, {})
	if e.is_empty():
		return ""
	var from_id := String(e.get("from", ""))
	var to_id := String(e.get("to", ""))
	var sa := SAFE_NODES.has(from_id)
	var sb := SAFE_NODES.has(to_id)
	if sa or sb:
		var lo := 0.0
		var hi := elen
		if sa:
			lo = float(SAFE_NODES[from_id]) + 250.0
		if sb:
			hi = elen - float(SAFE_NODES[to_id]) - 250.0
		if hi - lo < 120.0:
			return ""
		if raw_s >= lo and raw_s <= hi:
			return "sec_%s_far" % eid
		return ""
	var n := clampi(int(round(elen / GENERIC_SPACING)), 1, 6)
	if n <= 1:
		return "sec_%s_0" % eid
	var span := elen / float(n)
	var k := clampi(int(floor(raw_s / span)), 0, n - 1)
	var c := (float(k) + 0.5) * span
	var hw := minf(900.0, span * 0.38)
	if absf(raw_s - c) <= hw:
		return "sec_%s_%d" % [eid, k]
	return ""


static func _hash(t: String) -> int:
	var v := 2166136261
	for i in range(t.length()):
		v = ((v ^ t.unicode_at(i)) * 16777619) & 0x7fffffff
	return v


static func _roll(rng: Array) -> float:
	rng[0] = (int(rng[0]) * 1103515245 + 12345) & 0x7fffffff
	return float(rng[0]) / 2147483647.0


static func _pick(s, pool: Array, rng: Array) -> String:
	for _i in range(8):
		var idx := int(_roll(rng) * float(pool.size())) % pool.size()
		var cat := String(pool[idx])
		if s.bundle.get("enemies", {}).has(cat):
			return cat
	return ""


static func _trim(s, out: Array, n: int) -> Array:
	var res: Array = []
	for d in out:
		if res.size() >= n:
			break
		var cat := String((d as Dictionary).get("cat", ""))
		if s.bundle.get("enemies", {}).has(cat):
			res.append((d as Dictionary).duplicate(true))
	return res


static func _desc_cut(s, b: Dictionary, key: String, variant: int) -> Array:
	# 长栈桥两端保持满额；a-c 后半与盐池长边每段 7 人（前线警戒），避免来弹密度超出目标带。
	var n := _diff_size(s) + (4 if variant == 1 else 3) + _press(s) * 2
	var out: Array = []
	match variant:
		0:
			out = [
				{"cat": "enemy_gun_truck", "role": "ground", "ahead": 500.0, "lat": 330.0, "delay": 0.0},
				{"cat": "enemy_c18", "role": "ground", "ahead": 600.0, "lat": -350.0, "delay": 0.12},
				{"cat": "enemy_c01", "role": "ground", "ahead": -290.0, "lat": 230.0, "delay": 0.22},
				{"cat": "enemy_c03", "role": "ground", "ahead": -330.0, "lat": -250.0, "delay": 0.32},
				{"cat": "enemy_c26", "role": "ground", "ahead": 720.0, "lat": 270.0, "delay": 0.42},
				{"cat": "enemy_c41", "role": "facility", "ahead": 640.0, "lat": -500.0, "delay": 0.52},
				{"cat": "enemy_c04", "role": "ground", "ahead": 820.0, "lat": 420.0, "delay": 0.62},
				{"cat": "enemy_c17", "role": "ground", "ahead": 920.0, "lat": -260.0, "delay": 0.72},
				{"cat": "enemy_c22", "role": "ground", "ahead": -370.0, "lat": 300.0, "delay": 0.5},
				{"cat": "enemy_c24", "role": "ground", "ahead": 1000.0, "lat": 240.0, "delay": 0.82},
				{"cat": "enemy_c06", "role": "ground", "ahead": -300.0, "lat": -330.0, "delay": 0.4},
				{"cat": "enemy_c29", "role": "ground", "ahead": 1080.0, "lat": -380.0, "delay": 0.95},
				{"cat": "enemy_c25", "role": "ground", "ahead": 1180.0, "lat": 300.0, "delay": 1.05},
				{"cat": "enemy_c31", "role": "ground", "ahead": -400.0, "lat": 340.0, "delay": 1.15},
				{"cat": "enemy_c35", "role": "ground", "ahead": 1320.0, "lat": -300.0, "delay": 1.25},
			]
		1:
			out = [
				{"cat": "enemy_c24", "role": "ground", "ahead": 560.0, "lat": 330.0, "delay": 0.0},
				{"cat": "enemy_c06", "role": "ground", "ahead": 480.0, "lat": -350.0, "delay": 0.12},
				{"cat": "enemy_c01", "role": "ground", "ahead": -290.0, "lat": 240.0, "delay": 0.2},
				{"cat": "enemy_c18", "role": "ground", "ahead": -340.0, "lat": -250.0, "delay": 0.3},
				{"cat": "enemy_c28", "role": "ground", "ahead": 820.0, "lat": -330.0, "delay": 0.4},
				{"cat": "enemy_gun_truck", "role": "ground", "ahead": 900.0, "lat": 220.0, "delay": 0.5},
				{"cat": "enemy_c41", "role": "facility", "ahead": 700.0, "lat": 470.0, "delay": 0.25},
				{"cat": "enemy_c22", "role": "ground", "ahead": -380.0, "lat": 300.0, "delay": 0.45},
				{"cat": "enemy_c43", "role": "facility", "ahead": 860.0, "lat": -500.0, "delay": 0.6},
				{"cat": "enemy_c25", "role": "ground", "ahead": 1040.0, "lat": 280.0, "delay": 0.7},
				{"cat": "enemy_c17", "role": "ground", "ahead": 680.0, "lat": -260.0, "delay": 0.35},
				{"cat": "enemy_c31", "role": "ground", "ahead": 1080.0, "lat": -380.0, "delay": 0.95},
				{"cat": "enemy_c29", "role": "ground", "ahead": 1180.0, "lat": 300.0, "delay": 1.05},
				{"cat": "enemy_c32", "role": "ground", "ahead": -400.0, "lat": 340.0, "delay": 1.15},
				{"cat": "enemy_c33", "role": "ground", "ahead": 1320.0, "lat": -300.0, "delay": 1.25},
				{"cat": "enemy_c26", "role": "ground", "ahead": -420.0, "lat": -320.0, "delay": 1.35},
			]
		_:
			out = [
				{"cat": "enemy_c22", "role": "ground", "ahead": 540.0, "lat": 330.0, "delay": 0.0},
				{"cat": "enemy_c26", "role": "ground", "ahead": 660.0, "lat": -350.0, "delay": 0.1},
				{"cat": "enemy_c03", "role": "ground", "ahead": -290.0, "lat": 250.0, "delay": 0.18},
				{"cat": "enemy_c04", "role": "ground", "ahead": -330.0, "lat": -260.0, "delay": 0.28},
				{"cat": "enemy_c17", "role": "ground", "ahead": 800.0, "lat": 300.0, "delay": 0.38},
				{"cat": "enemy_c24", "role": "ground", "ahead": 940.0, "lat": -300.0, "delay": 0.48},
				{"cat": "enemy_c01", "role": "ground", "ahead": -380.0, "lat": 120.0, "delay": 0.36},
				{"cat": "enemy_c41", "role": "facility", "ahead": 720.0, "lat": -480.0, "delay": 0.55},
				{"cat": "enemy_c18", "role": "ground", "ahead": 1060.0, "lat": 260.0, "delay": 0.65},
				{"cat": "enemy_c28", "role": "ground", "ahead": 1160.0, "lat": -220.0, "delay": 0.75},
				{"cat": "enemy_c02", "role": "ground", "ahead": -420.0, "lat": -250.0, "delay": 0.45},
				{"cat": "enemy_c33", "role": "ground", "ahead": 1220.0, "lat": 300.0, "delay": 0.95},
				{"cat": "enemy_c29", "role": "ground", "ahead": 1340.0, "lat": -280.0, "delay": 1.05},
				{"cat": "enemy_c25", "role": "ground", "ahead": -420.0, "lat": 300.0, "delay": 1.15},
				{"cat": "enemy_c31", "role": "ground", "ahead": 1420.0, "lat": 240.0, "delay": 1.25},
			]
	return _trim(s, out, n)


static func _remote_allowed(s, eid: String, elen: float) -> bool:
	if eid.contains("!") or elen < REMOTE_MIN_LEN:
		return false
	var e: Dictionary = s.graph.edges.get(eid, {})
	if e.is_empty():
		return false
	return EAST_BLACK.has(String(e.get("from", ""))) or EAST_BLACK.has(String(e.get("to", "")))


static func _clearance(s, p: Vector2) -> float:
	var best := 1.0e12
	for nid in SAFE_NODES.keys():
		var node: Dictionary = s.graph.nodes.get(String(nid), {})
		if node.is_empty():
			continue
		var np: Vector2 = node.get("pos", Vector2.ZERO)
		best = minf(best, p.distance_to(np) - float(SAFE_NODES[nid]))
	return best


# 每条龙浦外侧超长弯只算一次集结点：从 8% 里程扫到 92%，离安全区 >=1800u 且相邻 >=7000u 才收。
static func _remote_centers(s, b: Dictionary, eid: String, elen: float) -> Array:
	var cache = b.get("remote", {})
	if not (cache is Dictionary):
		cache = {}
		b["remote"] = cache
	if cache.has(eid):
		return cache[eid]
	var out: Array = []
	if s.graph.edges.has(eid):
		var last := -1.0e12
		var f := 0.08
		while f <= 0.92:
			var raw := f * elen
			var loc: Dictionary = s.graph.sample_raw_edge(eid, raw)
			var p: Vector2 = loc.get("pos", Vector2.ZERO)
			if _clearance(s, p) >= REMOTE_CLEARANCE and raw - last >= REMOTE_SPACING:
				out.append(raw)
				last = raw
				f += 0.05
			else:
				f += 0.025
	cache[eid] = out
	b["remote"] = cache
	return out


static func _desc_remote(s, b: Dictionary, key: String) -> Array:
	var rng: Array = [_hash(key + "#remote")]
	var n := clampi(_diff_size(s) + 1 + _press(s), 3, 10)
	var out := [
		{"cat": _pick(s, FAST, rng), "role": "ground", "ahead": -290.0, "lat": 230.0, "delay": 0.0},
		{"cat": _pick(s, LIGHT, rng), "role": "ground", "ahead": 470.0, "lat": 330.0, "delay": 0.1},
		{"cat": _pick(s, ARMOR, rng), "role": "ground", "ahead": 620.0, "lat": -340.0, "delay": 0.18},
		{"cat": _pick(s, FAST, rng), "role": "ground", "ahead": -360.0, "lat": -250.0, "delay": 0.25},
		{"cat": _pick(s, LIGHT, rng), "role": "ground", "ahead": 740.0, "lat": 280.0, "delay": 0.32},
		{"cat": _pick(s, SUPPORT, rng), "role": "ground", "ahead": 880.0, "lat": -300.0, "delay": 0.4},
		{"cat": _pick(s, ARMOR, rng), "role": "ground", "ahead": 1000.0, "lat": 220.0, "delay": 0.5},
		{"cat": _pick(s, LIGHT, rng), "role": "ground", "ahead": -330.0, "lat": 330.0, "delay": 0.36},
		{"cat": _pick(s, LIGHT, rng), "role": "ground", "ahead": 600.0, "lat": -470.0, "delay": 0.46},
		{"cat": _pick(s, ARMOR, rng), "role": "ground", "ahead": 1120.0, "lat": -260.0, "delay": 0.58},
	]
	return _trim(s, out, n)


static func _terrain_idx(s, key: String) -> int:
	return (int(_hash(key + "#terrain")) + int(s.variant)) % SQUAD_TERRAINS.size()


static func _desc_squad(s, b: Dictionary, key: String) -> Array:
	var rng: Array = [_hash("%s#%d" % [key, int(s.variant)])]
	var n := clampi(_diff_size(s) + 4 + _press(s) * 2, 6, 16)
	var t := _terrain_idx(s, key)
	var info: Dictionary = SQUAD_TERRAINS[t]
	var out: Array = []
	# 0) 重点目标永远排在最前，_trim 不会先把领队/炮位裁掉。
	var key_cat := ""
	for c in (info.cats as Array):
		if s.bundle.get("enemies", {}).has(String(c)):
			key_cat = String(c)
			break
	if key_cat != "":
		var kspec: Dictionary = s.bundle.enemies.get(key_cat, {})
		out.append({"cat": key_cat, "role": "facility" if String(kspec.get("domain", "ground")) == "facility" else "ground",
			"ahead": float(info.ahead), "lat": float(info.lat), "delay": 0.0, "priority": String(info.label)})
	# 1) 地形护卫：先来一辆近侧车辆，再按地形补重装/轻型/支援。
	var roles_by_t := [
		[ARMOR, LIGHT, ARMOR, SUPPORT, LIGHT],
		[LIGHT, ARMOR, LIGHT, SUPPORT, ARMOR],
		[ARMOR, LIGHT, ARMOR, LIGHT, SUPPORT],
		[LIGHT, ARMOR, LIGHT, ARMOR, SUPPORT],
	]
	var pad := 0
	while out.size() < n and pad < 24:
		var i := out.size()
		var cat := ""
		var role := "ground"
		var ahead := 0.0
		var lat := 0.0
		var delay := 0.0
		if i == 1:
			cat = _pick(s, LIGHT, rng)
			ahead = 430.0 + _roll(rng) * 100.0
			lat = -(300.0 + _roll(rng) * 80.0)
			delay = 0.15
		else:
			var pool: Array = roles_by_t[t]
			cat = _pick(s, pool[(i + pad) % pool.size()], rng)
			var r := _roll(rng)
			if r < 0.12 and out.size() < n - 1:
				cat = _pick(s, AIR, rng)
				role = "air"
				lat = 780.0 + _roll(rng) * 160.0
				delay = 0.5 + 0.1 * float(i)
			elif r > 0.80:
				cat = _pick(s, FACILITY, rng)
				if String(s.bundle.enemies.get(cat, {}).get("domain", "ground")) == "facility":
					role = "facility"
					ahead = 690.0 + 75.0 * float(i)
					lat = (400.0 + 35.0 * float(i % 3)) * (1.0 if i % 2 == 0 else -1.0)
					delay = 0.25
				else:
					cat = _pick(s, LIGHT, rng)
		if cat == "":
			pad += 1
			continue
		var spec: Dictionary = s.bundle.enemies.get(cat, {})
		var dom := String(spec.get("domain", "ground"))
		if role != "air" and role != "facility":
			ahead = 640.0 + 80.0 * float(i - 1)
			lat = (250.0 + 75.0 * float(i % 3)) * (1.0 if i % 2 == 0 else -1.0)
			delay = 0.08 * float(i)
			if dom == "air":
				role = "air"
				ahead = 0.0
				lat = 800.0
			elif dom == "facility":
				role = "facility"
		elif dom == "facility" and role != "facility":
			role = "facility"
		out.append({"cat": cat, "role": role, "ahead": ahead, "lat": lat, "delay": delay})
		pad += 1
	var res := _trim(s, out, n)
	# 2) 后援：重点目标活着才到场（_spawn_due 查 unless_dead）。最高档跟着的更多，
	#    所以只按 H 不打的代价更大，而主动打掉重点目标则连后援一起省掉。
	var fu_n := 1 + _press(s)
	for j in range(fu_n):
		var fcat := ""
		match t:
			0:
				fcat = _pick(s, ARMOR if j % 2 == 0 else FAST, rng)
			1:
				fcat = "enemy_gun_truck" if j == 0 else _pick(s, LIGHT, rng)
			2:
				fcat = _pick(s, ARMOR if j == 0 else LIGHT, rng)
			_:
				fcat = _pick(s, FAST if j == 0 else LIGHT, rng)
		if fcat == "":
			continue
		res.append({"cat": fcat, "role": "ground", "ahead": 900.0 + 130.0 * float(j),
			"lat": (350.0 if j % 2 == 0 else -350.0) + 25.0 * float(j), "delay": 4.4 + 0.9 * float(j),
			"followup": true})
	return res


static func _desc_depart(s, b: Dictionary, key: String) -> Array:
	var n := _diff_size(s) + 1 + _press(s)
	var out := [
		{"cat": "enemy_c05", "role": "ground", "ahead": -260.0, "lat": -300.0, "delay": 0.0},
		{"cat": "enemy_gun_truck", "role": "ground", "ahead": 640.0, "lat": -430.0, "delay": 0.15, "special": "red"},
		{"cat": "enemy_gun_truck", "role": "ground", "ahead": 780.0, "lat": 450.0, "delay": 0.35},
		{"cat": "enemy_c02", "role": "ground", "ahead": -320.0, "lat": 240.0, "delay": 0.25},
		{"cat": "enemy_c01", "role": "ground", "ahead": 260.0, "lat": -560.0, "delay": 0.5},
		{"cat": "enemy_c06", "role": "ground", "ahead": 920.0, "lat": -280.0, "delay": 0.65},
		{"cat": "enemy_c04", "role": "ground", "ahead": -340.0, "lat": -260.0, "delay": 0.4},
		{"cat": "enemy_c17", "role": "ground", "ahead": 1040.0, "lat": 260.0, "delay": 0.8},
		{"cat": "enemy_c28", "role": "ground", "ahead": 1160.0, "lat": -240.0, "delay": 0.9},
		{"cat": "enemy_c29", "role": "ground", "ahead": 1260.0, "lat": -300.0, "delay": 0.95},
		{"cat": "enemy_c18", "role": "ground", "ahead": -360.0, "lat": 320.0, "delay": 1.05},
	]
	return _trim(s, out, n)


static func _desc_bridge(s, b: Dictionary, key: String) -> Array:
	var n := _diff_size(s) + 1 + _press(s) * 2
	var out := [
		{"cat": "enemy_bunker", "role": "facility", "ahead": 820.0, "lat": 430.0, "delay": 0.1},
		{"cat": "enemy_gun_truck", "role": "ground", "ahead": 400.0, "lat": -400.0, "delay": 0.25},
		{"cat": "enemy_c06", "role": "ground", "ahead": 560.0, "lat": 350.0, "delay": 0.35},
		{"cat": "enemy_c24", "role": "ground", "ahead": 1000.0, "lat": -350.0, "delay": 0.5},
		{"cat": "enemy_c01", "role": "ground", "ahead": -280.0, "lat": 220.0, "delay": 0.3},
		{"cat": "enemy_c41", "role": "facility", "ahead": 640.0, "lat": -540.0, "delay": 0.6},
		{"cat": "enemy_c02", "role": "ground", "ahead": -320.0, "lat": -250.0, "delay": 0.55},
		{"cat": "enemy_c25", "role": "ground", "ahead": 1180.0, "lat": 320.0, "delay": 0.8},
		{"cat": "enemy_c18", "role": "ground", "ahead": -300.0, "lat": -290.0, "delay": 0.45},
		{"cat": "enemy_c30", "role": "ground", "ahead": 1260.0, "lat": -320.0, "delay": 0.95},
		{"cat": "enemy_c29", "role": "ground", "ahead": -320.0, "lat": 300.0, "delay": 1.05},
		{"cat": "enemy_c31", "role": "ground", "ahead": 1340.0, "lat": 340.0, "delay": 1.15},
		{"cat": "enemy_c26", "role": "ground", "ahead": -340.0, "lat": -330.0, "delay": 1.25},
	]
	return _trim(s, out, n)


static func _desc_air_raid(s, b: Dictionary, key: String) -> Array:
	var n := _diff_size(s) + 2 + _press(s) * 2
	var out := [
		{"cat": "enemy_c49", "role": "air", "ahead": 0.0, "lat": 860.0, "delay": 0.2},
		{"cat": "enemy_c01", "role": "ground", "ahead": 500.0, "lat": -390.0, "delay": 0.0},
		{"cat": "enemy_c58", "role": "air", "ahead": 0.0, "lat": 940.0, "delay": 0.7},
		{"cat": "enemy_c04", "role": "ground", "ahead": 660.0, "lat": 430.0, "delay": 0.15},
		{"cat": "enemy_c22", "role": "ground", "ahead": 900.0, "lat": 240.0, "delay": 0.3},
		{"cat": "enemy_c08", "role": "ground", "ahead": -300.0, "lat": 240.0, "delay": 0.25},
		{"cat": "enemy_c50", "role": "air", "ahead": 0.0, "lat": 760.0, "delay": 1.0},
		{"cat": "enemy_c58", "role": "air", "ahead": 0.0, "lat": 1020.0, "delay": 1.25},
		{"cat": "enemy_c24", "role": "ground", "ahead": 1080.0, "lat": -330.0, "delay": 0.55},
		{"cat": "enemy_c18", "role": "ground", "ahead": -320.0, "lat": -270.0, "delay": 0.45},
		{"cat": "enemy_c53", "role": "air", "ahead": 0.0, "lat": 980.0, "delay": 1.5},
		{"cat": "enemy_c31", "role": "ground", "ahead": 1220.0, "lat": -380.0, "delay": 1.15},
		{"cat": "enemy_c35", "role": "ground", "ahead": 1340.0, "lat": 300.0, "delay": 1.3},
		{"cat": "enemy_c52", "role": "air", "ahead": 0.0, "lat": 860.0, "delay": 1.65},
	]
	return _trim(s, out, n)


static func _desc_north(s, b: Dictionary, key: String, variant: int) -> Array:
	var n := _diff_size(s) + 3 + _press(s) * 2
	var out: Array = []
	match variant:
		0:
			out = [
				{"cat": "enemy_c43", "role": "facility", "ahead": 860.0, "lat": 430.0, "delay": 0.1},
				{"cat": "enemy_c24", "role": "ground", "ahead": 620.0, "lat": -350.0, "delay": 0.15},
				{"cat": "enemy_c06", "role": "ground", "ahead": -300.0, "lat": 250.0, "delay": 0.2},
				{"cat": "enemy_c41", "role": "facility", "ahead": 700.0, "lat": -520.0, "delay": 0.45},
				{"cat": "enemy_c28", "role": "ground", "ahead": 980.0, "lat": 360.0, "delay": 0.35},
				{"cat": "enemy_c18", "role": "ground", "ahead": -320.0, "lat": -260.0, "delay": 0.4},
				{"cat": "enemy_c09", "role": "ground", "ahead": 1120.0, "lat": -300.0, "delay": 0.6},
				{"cat": "enemy_c58", "role": "air", "ahead": 0.0, "lat": 880.0, "delay": 0.9},
				{"cat": "enemy_c25", "role": "ground", "ahead": 1220.0, "lat": 420.0, "delay": 0.75},
				{"cat": "enemy_c01", "role": "ground", "ahead": -280.0, "lat": 300.0, "delay": 0.3},
				{"cat": "enemy_c22", "role": "ground", "ahead": 1340.0, "lat": -220.0, "delay": 0.85},
				{"cat": "enemy_c35", "role": "ground", "ahead": 1420.0, "lat": 300.0, "delay": 1.0},
				{"cat": "enemy_c26", "role": "ground", "ahead": -310.0, "lat": -250.0, "delay": 1.1},
				{"cat": "enemy_c29", "role": "ground", "ahead": 1520.0, "lat": -320.0, "delay": 1.2},
				{"cat": "enemy_c33", "role": "ground", "ahead": 1600.0, "lat": 380.0, "delay": 1.3},
			]
		1:
			out = [
				{"cat": "enemy_c42", "role": "facility", "ahead": 880.0, "lat": 420.0, "delay": 0.1},
				{"cat": "enemy_c25", "role": "ground", "ahead": 640.0, "lat": -360.0, "delay": 0.15},
				{"cat": "enemy_c24", "role": "ground", "ahead": 800.0, "lat": 380.0, "delay": 0.2},
				{"cat": "enemy_c41", "role": "facility", "ahead": 720.0, "lat": -520.0, "delay": 0.45},
				{"cat": "enemy_c28", "role": "ground", "ahead": 1040.0, "lat": -300.0, "delay": 0.35},
				{"cat": "enemy_c29", "role": "ground", "ahead": 1180.0, "lat": 360.0, "delay": 0.5},
				{"cat": "enemy_c06", "role": "ground", "ahead": -300.0, "lat": 250.0, "delay": 0.3},
				{"cat": "enemy_c43", "role": "facility", "ahead": 980.0, "lat": -560.0, "delay": 0.65},
				{"cat": "enemy_c18", "role": "ground", "ahead": -320.0, "lat": -260.0, "delay": 0.4},
				{"cat": "enemy_c33", "role": "ground", "ahead": 1320.0, "lat": -260.0, "delay": 0.8},
				{"cat": "enemy_c58", "role": "air", "ahead": 0.0, "lat": 920.0, "delay": 1.0},
				{"cat": "enemy_c32", "role": "ground", "ahead": 1420.0, "lat": 300.0, "delay": 1.15},
				{"cat": "enemy_c34", "role": "ground", "ahead": 1540.0, "lat": -320.0, "delay": 1.25},
				{"cat": "enemy_c30", "role": "ground", "ahead": 1640.0, "lat": 340.0, "delay": 1.35},
				{"cat": "enemy_c35", "role": "ground", "ahead": -320.0, "lat": -280.0, "delay": 1.45},
			]
		_:
			out = [
				{"cat": "enemy_c25", "role": "ground", "ahead": 620.0, "lat": 380.0, "delay": 0.1},
				{"cat": "enemy_c24", "role": "ground", "ahead": 760.0, "lat": -360.0, "delay": 0.15},
				{"cat": "enemy_c41", "role": "facility", "ahead": 720.0, "lat": 480.0, "delay": 0.3},
				{"cat": "enemy_c43", "role": "facility", "ahead": 900.0, "lat": -520.0, "delay": 0.45},
				{"cat": "enemy_c28", "role": "ground", "ahead": 980.0, "lat": 340.0, "delay": 0.3},
				{"cat": "enemy_c33", "role": "ground", "ahead": 1140.0, "lat": -300.0, "delay": 0.5},
				{"cat": "enemy_c18", "role": "ground", "ahead": -300.0, "lat": 260.0, "delay": 0.25},
				{"cat": "enemy_c06", "role": "ground", "ahead": -320.0, "lat": -230.0, "delay": 0.35},
				{"cat": "enemy_c58", "role": "air", "ahead": 0.0, "lat": 900.0, "delay": 0.9},
				{"cat": "enemy_c29", "role": "ground", "ahead": 1260.0, "lat": 260.0, "delay": 0.7},
				{"cat": "enemy_c22", "role": "ground", "ahead": -290.0, "lat": 300.0, "delay": 0.4},
				{"cat": "enemy_c39", "role": "ground", "ahead": 1380.0, "lat": 300.0, "delay": 1.0},
				{"cat": "enemy_c30", "role": "ground", "ahead": 1500.0, "lat": -320.0, "delay": 1.1},
				{"cat": "enemy_c33", "role": "ground", "ahead": 1200.0, "lat": -360.0, "delay": 1.2},
				{"cat": "enemy_c34", "role": "ground", "ahead": 1640.0, "lat": 280.0, "delay": 1.3},
			]
	return _trim(s, out, n)


static func _desc_south(s, b: Dictionary, key: String) -> Array:
	var n := _diff_size(s) + _press(s)
	var out := [
		{"cat": "enemy_c01", "role": "ground", "ahead": -280.0, "lat": 250.0, "delay": 0.0},
		{"cat": "enemy_c06", "role": "ground", "ahead": 520.0, "lat": -380.0, "delay": 0.15},
		{"cat": "enemy_gun_truck", "role": "ground", "ahead": 700.0, "lat": 400.0, "delay": 0.3},
		{"cat": "enemy_c05", "role": "ground", "ahead": 860.0, "lat": -320.0, "delay": 0.4},
		{"cat": "enemy_c03", "role": "ground", "ahead": 300.0, "lat": 520.0, "delay": 0.5},
		{"cat": "enemy_c24", "role": "ground", "ahead": 1040.0, "lat": 240.0, "delay": 0.6},
		{"cat": "enemy_c18", "role": "ground", "ahead": -320.0, "lat": -260.0, "delay": 0.75},
		{"cat": "enemy_c25", "role": "ground", "ahead": 1180.0, "lat": -260.0, "delay": 0.9},
		{"cat": "enemy_c28", "role": "ground", "ahead": 1260.0, "lat": -300.0, "delay": 1.05},
		{"cat": "enemy_c26", "role": "ground", "ahead": 1340.0, "lat": 320.0, "delay": 1.2},
	]
	return _trim(s, out, n)


static func _desc_east_gate(s, b: Dictionary, key: String) -> Array:
	var n := _diff_size(s) + 2 + _press(s) * 2
	var out := [
		{"cat": "enemy_c24", "role": "ground", "ahead": 640.0, "lat": 360.0, "delay": 0.0},
		{"cat": "enemy_c28", "role": "ground", "ahead": 800.0, "lat": -360.0, "delay": 0.1},
		{"cat": "enemy_c41", "role": "facility", "ahead": 760.0, "lat": 460.0, "delay": 0.25},
		{"cat": "enemy_c06", "role": "ground", "ahead": -300.0, "lat": 250.0, "delay": 0.15},
		{"cat": "enemy_c28", "role": "ground", "ahead": 1000.0, "lat": 320.0, "delay": 0.3},
		{"cat": "enemy_c18", "role": "ground", "ahead": -320.0, "lat": -260.0, "delay": 0.25},
		{"cat": "enemy_c25", "role": "ground", "ahead": 1160.0, "lat": -320.0, "delay": 0.45},
		{"cat": "enemy_c43", "role": "facility", "ahead": 920.0, "lat": -520.0, "delay": 0.55},
		{"cat": "enemy_c22", "role": "ground", "ahead": -300.0, "lat": 300.0, "delay": 0.4},
		{"cat": "enemy_c58", "role": "air", "ahead": 0.0, "lat": 900.0, "delay": 0.9},
		{"cat": "enemy_c29", "role": "ground", "ahead": 1320.0, "lat": 260.0, "delay": 0.7},
		{"cat": "enemy_c33", "role": "ground", "ahead": 1460.0, "lat": -300.0, "delay": 0.95},
		{"cat": "enemy_c43", "role": "facility", "ahead": 1080.0, "lat": 520.0, "delay": 1.1},
		{"cat": "enemy_c32", "role": "ground", "ahead": 1540.0, "lat": 300.0, "delay": 1.25},
	]
	return _trim(s, out, n)


static func _desc_final(s, b: Dictionary, key: String) -> Array:
	var n := _diff_size(s) + 5 + _press(s) * 3
	var out := [
		{"cat": "enemy_c28", "role": "ground", "ahead": 720.0, "lat": 380.0, "delay": 0.0},
		{"cat": "enemy_c28", "role": "ground", "ahead": 860.0, "lat": -360.0, "delay": 0.1},
		{"cat": "enemy_c24", "role": "ground", "ahead": 980.0, "lat": 220.0, "delay": 0.15},
		{"cat": "enemy_c41", "role": "facility", "ahead": 900.0, "lat": 480.0, "delay": 0.3},
		{"cat": "enemy_c06", "role": "ground", "ahead": -300.0, "lat": 250.0, "delay": 0.2},
		{"cat": "enemy_c25", "role": "ground", "ahead": 1120.0, "lat": -320.0, "delay": 0.35},
		{"cat": "enemy_c18", "role": "ground", "ahead": -320.0, "lat": -260.0, "delay": 0.3},
		{"cat": "enemy_c29", "role": "ground", "ahead": 1240.0, "lat": 360.0, "delay": 0.45},
		{"cat": "enemy_c03", "role": "ground", "ahead": 520.0, "lat": -540.0, "delay": 0.25},
		{"cat": "enemy_c43", "role": "facility", "ahead": 1040.0, "lat": -520.0, "delay": 0.55},
		{"cat": "enemy_c22", "role": "ground", "ahead": -310.0, "lat": 300.0, "delay": 0.4},
		{"cat": "enemy_c26", "role": "ground", "ahead": -330.0, "lat": -290.0, "delay": 0.5},
		{"cat": "enemy_c33", "role": "ground", "ahead": 1380.0, "lat": 260.0, "delay": 0.6},
		{"cat": "enemy_c58", "role": "air", "ahead": 0.0, "lat": 920.0, "delay": 1.0},
		{"cat": "enemy_c35", "role": "ground", "ahead": 1500.0, "lat": -360.0, "delay": 0.85},
		{"cat": "enemy_c29", "role": "ground", "ahead": 1580.0, "lat": 400.0, "delay": 1.0},
		{"cat": "enemy_c43", "role": "facility", "ahead": 1180.0, "lat": 540.0, "delay": 0.9},
		{"cat": "enemy_c53", "role": "air", "ahead": 0.0, "lat": 980.0, "delay": 1.35},
		{"cat": "enemy_c34", "role": "ground", "ahead": 1700.0, "lat": -300.0, "delay": 1.15},
	]
	var res := _trim(s, out, n)
	var red: Dictionary = b.red
	if bool(red.get("alive", false)) and not bool(red.get("destroyed", false)) and float(red.get("hp", 0.0)) > 0.0 			and s.bundle.get("enemies", {}).has("enemy_gun_truck"):
		var rd := {"cat": "enemy_gun_truck", "role": "ground", "ahead": 600.0, "lat": -230.0, "delay": 0.5,
			"special": "red_final", "hp": float(red.hp)}
		res.insert(mini(3, res.size()), rd)
	return res


static func _desc_hidden(s, b: Dictionary, key: String, cats: Array) -> Array:
	var rng: Array = [_hash(key + "#hidden")]
	var out: Array = []
	var total := cats.size() + (maxi(2, _diff_size(s)) - 2)
	total += _press(s) * 2
	var extras := ["enemy_c24", "enemy_c06", "enemy_c28", "enemy_c22", "enemy_c04", "enemy_c18", "enemy_c17", "enemy_c03"]
	for i in range(total):
		var cat := ""
		if i < cats.size():
			cat = String(cats[i])
		elif i % 4 == 3:
			cat = String(FAST[(i / 4) % FAST.size()])
		else:
			cat = String(extras[(i - cats.size() + int(_roll(rng) * 2.0)) % extras.size()])
		var spec: Dictionary = s.bundle.get("enemies", {}).get(cat, {})
		if spec.is_empty():
			continue
		var role := "ground"
		var ahead := 0.0
		var lat := 0.0
		if String(spec.get("domain", "ground")) == "facility":
			role = "facility"
			ahead = 560.0 + 110.0 * float(i)
			lat = (360.0 + 60.0 * float(i % 2)) * (1.0 if i % 2 == 0 else -1.0)
		elif i % 4 == 3:
			ahead = -300.0 - 50.0 * float(i / 4)
			lat = (230.0 + 40.0 * float(i % 3)) * (-1.0 if i % 2 == 0 else 1.0)
		else:
			ahead = 420.0 + 130.0 * float(i)
			lat = (310.0 + 55.0 * float(i % 3)) * (1.0 if i % 2 == 0 else -1.0)
		out.append({"cat": cat, "role": role, "ahead": ahead, "lat": lat, "delay": 0.06 * float(i)})
	return out
