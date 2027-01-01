extends RefCounted

# ROW-G15 战斗核心：重点目标拦截、战地抢护与统计。
# 只服务盐滩战斗。新字段一律用 get 兜底旧档；拦截完成标记随战斗段与检查点快照还原，
# 奖励（车血/能源/现金）与标记同处一份快照，存读档不会重复发奖。

const REPAIR_RATIO := 0.04
const FUEL_GAIN := 2.5
const CASH_REWARD := 50
# G15-A 压制奖励：自上次奖励以来手动直击达到阈值且完成拦截才结算；只补一辆最危险任务车。
const SUPPRESS_HITS := 15
const SUPPRESS_HEAL_RATIO := 0.16
const SUPPRESS_HEAL_CAP := 0.85
const SHIELD_MAX := 2
const SHIELD_CUT := 0.5
const EMERGENCY_RATIO := 0.45


static func ensure_stats(s) -> void:
	if s == null:
		return
	if not (s.combat_stats.get("dispatch") is Dictionary):
		return
	var d: Dictionary = s.combat_stats["dispatch"]
	d["manual_hits"] = int(d.get("manual_hits", 0))
	d["intercepts"] = int(d.get("intercepts", 0))


static func notice(s, message: String, dur := 3.6, force := false) -> void:
	if s == null or message == "":
		return
	s._emit("G15_NOTICE", {"message": message})
	if not (s.combat_stats.get("salt") is Dictionary):
		return
	var st: Dictionary = s.combat_stats["salt"]
	var now := float(s.sim_time)
	if not force and String(st.get("note", "")) != message and float(st.get("until", 0.0)) > now + 0.25:
		return
	st["note"] = message
	st["until"] = now + dur


static func _label(seg: Dictionary) -> String:
	var labels: Dictionary = seg.get("key_labels", {})
	for k in labels.keys():
		return String(labels[k])
	return "重点目标"


# 击毁战斗段内全部重点目标后调用。只结算一次（seg.intercepted），
# 取消该段尚未出场的后援，打乱余部下一轮齐射，并给全列小幅战地抢护。
static func complete(s, b: Dictionary, key: String) -> bool:
	var seg: Dictionary = b.segments.get(key, {})
	if seg.is_empty() or bool(seg.get("ended", false)) or bool(seg.get("intercepted", false)):
		return false
	seg["intercepted"] = true
	seg["intercept_t"] = float(s.sim_time)
	var remain: Array = []
	for it in b.pending:
		if String(it.get("seg", "")) == key:
			b.stats["canceled"] = int(b.stats.get("canceled", 0)) + 1
		else:
			remain.append(it)
	b.pending = remain
	var units: Array = seg.get("units", [])
	for en in s.active_enemies:
		if not bool(en.get("alive", false)):
			continue
		if units.has(String(en.get("id", ""))):
			en["burst_left"] = 0
			en["cooldown"] = maxf(float(en.get("cooldown", 0.0)), 1.2)
	var healed := 0.0
	for car in s.player.cars:
		if float(car.get("hp", 0.0)) <= 0.0:
			continue
		var gap := float(car.get("max_hp", 0.0)) - float(car.get("hp", 0.0))
		if gap <= 0.0:
			continue
		var add := minf(gap, float(car.get("max_hp", 0.0)) * REPAIR_RATIO)
		car["hp"] = float(car.get("hp", 0.0)) + add
		healed += add
	var fuel_before := float(s.fuel_pct)
	s.fuel_pct = minf(100.0, fuel_before + FUEL_GAIN)
	var fuel_added := float(s.fuel_pct) - fuel_before
	s.cash += CASH_REWARD
	ensure_stats(s)
	var d: Dictionary = s.combat_stats.get("dispatch", {})
	d["intercepts"] = int(d.get("intercepts", 0)) + 1
	b.stats["intercepts"] = int(b.stats.get("intercepts", 0)) + 1
	var label := _label(seg)
	s._emit("SALT_INTERCEPT", {"seg": key, "target": label, "healed": healed,
		"fuel": fuel_added, "cash": CASH_REWARD, "manual_hits": int(d.get("manual_hits", 0))})
	notice(s, "拦截%s，后援已断    修+%d    能源+%.1f%%    奖金 +$%d" % [label, int(round(healed)), fuel_added, CASH_REWARD], 3.6, true)
	_suppress(s, b, key)
	return true


# 最危险任务车 = 未完成清单涉及的车、清单携带车与车头中 hp 比例最低者。
static func _mission_cars(s) -> Array:
	var need := {}
	for m in s.manifest_state:
		if bool(m.get("done", false)):
			continue
		var cid := String(m.get("car_instance_id", ""))
		if cid != "":
			need[cid] = true
		for cc in m.get("carry_cars", []):
			need[String(cc)] = true
	var out: Array = []
	for car in s.player.cars:
		if float(car.get("hp", 0.0)) <= 0.0:
			continue
		if String(car.get("kind", "")) == "loco" or need.has(String(car.get("instance_id", ""))):
			out.append(car)
	out.sort_custom(func(a, b): return float(a.hp) / maxf(1.0, float(a.max_hp)) < float(b.hp) / maxf(1.0, float(b.max_hp)))
	return out


# G15-A：手动直击累计达标 + 确实完成拦截 → 对最危险任务车有限抢护（最多到 85% 上限）
# 并给 1 层下击减伤（每车最多 2 层）。纯按战果统计，不区分车型、武器名或驱动程序。


# G15-A 急救变体：没有完成拦截、但手动直击额度已达标且最危险任务车跌破 45% 时，
# 立刻兑现同一份有限压制奖励（不靠刷拦截，也不能自动触发）。
static func on_manual_hit(s) -> void:
	if s == null or not (s.combat_stats.get("salt") is Dictionary):
		return
	var b = s.combat_stats.salt.get("battle", {})
	if not (b is Dictionary) or (b as Dictionary).is_empty():
		return
	var d: Dictionary = s.combat_stats.get("dispatch", {})
	if int(d.get("manual_hits", 0)) - int(b.get("suppress_mark", 0)) < SUPPRESS_HITS:
		return
	var cars := _mission_cars(s)
	if cars.is_empty():
		return
	var car: Dictionary = cars[0]
	if float(car.get("hp", 0.0)) / maxf(1.0, float(car.get("max_hp", 0.0))) > EMERGENCY_RATIO:
		return
	_suppress(s, b, "manual_pressure")


static func _suppress(s, b: Dictionary, _key: String) -> void:
	var d: Dictionary = s.combat_stats.get("dispatch", {})
	var hits := int(d.get("manual_hits", 0))
	var mark := int(b.get("suppress_mark", 0))
	if hits - mark < SUPPRESS_HITS:
		return
	var cars := _mission_cars(s)
	if cars.is_empty():
		return
	var car: Dictionary = cars[0]
	var cid := String(car.get("instance_id", ""))
	var max_hp := float(car.get("max_hp", 0.0))
	var add := minf(maxf(0.0, max_hp * SUPPRESS_HEAL_CAP - float(car.get("hp", 0.0))), max_hp * SUPPRESS_HEAL_RATIO)
	if add > 0.0:
		car["hp"] = float(car.get("hp", 0.0)) + add
	if not (b.get("shields") is Dictionary):
		b["shields"] = {}
	var shields: Dictionary = b["shields"]
	var gained := 0
	if int(shields.get(cid, 0)) < SHIELD_MAX:
		shields[cid] = int(shields.get(cid, 0)) + 1
		gained = 1
	if add <= 0.0 and gained == 0:
		return
	b["suppress_mark"] = hits
	b["suppress_count"] = int(b.get("suppress_count", 0)) + 1
	s._emit("SALT_SUPPRESS", {"car": cid, "name": s.cargo_label(car), "healed": add,
		"shield": gained, "manual_hits": hits, "key": _key})
	var msg := "压制见效：%s 修+%d" % [s.cargo_label(car), int(round(add))]
	if gained > 0:
		msg += "，下次受击减半"
	notice(s, msg + "。", 3.2, true)


# 红布车（第一轮）带伤脱离：不算击毁，残血保留到虎岭尾战回援。
static func red_escape(s, b: Dictionary, seg: Dictionary) -> void:
	if bool(seg.get("red_escape_noted", false)):
		return
	seg["red_escape_noted"] = true
	var red: Dictionary = b.red
	if float(red.get("hp", 0.0)) <= 0.0 or bool(red.get("destroyed", false)):
		return
	red["returning"] = true
	notice(s, "红布车脱离，余 %d 耐久。虎岭将有回援，优先截击。" % int(ceil(float(red.hp))), 4.6, true)
