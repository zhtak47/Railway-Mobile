extends RefCounted

# 三号门吊（level_02_salt）整备报价。
# 沿用 SimGarageValidator 的真实费用、重量与解锁校验；仅在本关局部 bundle 上
# 施加“盐场区段绞盘助牵”：名义牵引不足 10500 的机车补至 10500，免费，且不改变
# HP、功率、最高速度、续航与火力。重载机车保留原上限。
# 出发三辆任务车 = 2000 + 2400 + 3200 = 7600；接完护06（2400 + 自带机枪 400）
# 与两只油罐（2400 × 2）同样为 7600，因此本关整备后的战斗编组在两个时点同重。

const LEVEL := "res://data/levels/level_02_salt.json"
const STOCK_LEVEL := 99
const SALTLINE_FLOOR := 10500.0
const MISSION_WEIGHT := 7600.0
const WAGONS := {1: "wagon_1slot", 2: "wagon_2slot", 3: "wagon_3slot"}
const MAX_GUNS := 3
const MAX_SLOTS := 3
const MAIN_GUNS := ["turret_cannon", "turret_twin_cannon", "turret_bunker_buster", "turret_heavy_howitzer", "turret_hammer", "turret_anvil", "turret_shard"]
const AIR_GUNS := ["turret_flak", "turret_mg"]

static var _raw_cache: Dictionary = {}


# 原始第二关 bundle（只读用途；不要交给会就地修改它的代码）。
static func raw_bundle() -> Dictionary:
	if _raw_cache.is_empty():
		_raw_cache = SimDataLoader.load_bundle(LEVEL)
	return _raw_cache


# 在 SaltWorld 的局部 bundle 上做本关规则修正（不写磁盘、不改进度）：
#  1) 名义牵引不足 10500 的机车改为 10500，并记录原值与助牵值；
#  2) 在 bundle.saltline 写入本关公开的助牵说明，供界面明示。
static func prepare_bundle(bundle: Dictionary) -> Dictionary:
	if not (bundle.get("locos") is Dictionary):
		return bundle
	var assist: Dictionary = {}
	for id in bundle.locos.keys():
		var spec: Dictionary = bundle.locos[id]
		if not (spec is Dictionary) or not spec.has("max_traction_weight"):
			continue
		var nominal := float(spec.get("salt_nominal_traction", spec.get("max_traction_weight", 0.0)))
		spec["salt_nominal_traction"] = nominal
		if nominal < SALTLINE_FLOOR:
			var bonus := SALTLINE_FLOOR - nominal
			spec["max_traction_weight"] = SALTLINE_FLOOR
			spec["saltline_assist"] = bonus
			assist[String(id)] = bonus
		else:
			spec["saltline_assist"] = 0.0
	bundle["saltline"] = {"floor": SALTLINE_FLOOR, "free": true, "mission_weight": MISSION_WEIGHT,
		"label": "盐场区段绞盘助牵（免费）", "assist": assist}
	return bundle


# 共享车库传入已应用区段助牵的独立数据。保留每节车的位置和空炮位，
# 三辆固定任务车由关卡清单计重，由 SimulationWorld 实际挂车。
static func fleet_quote(bundle: Dictionary, loco_id: String, cars: Array, stock: int, trial: bool, rear_loco := false) -> Dictionary:
	var available := CampaignProgress.LAST_LEVEL + 1 if trial else stock
	var ev := SimGarageValidator.evaluate_loadout(loco_id, cars, bundle.level, bundle.locos,
		bundle.wagons, bundle.turrets, available, trial, rear_loco)
	var spec: Dictionary = bundle.locos.get(loco_id, {})
	ev.loadout = cars
	ev.assist = float(spec.get("saltline_assist", 0.0))
	ev.nominal_max_traction_weight = float(spec.get("salt_nominal_traction", 0.0))
	return ev


# 密集炮塔 id 列表 → 车厢装载表（多槽炮塔之后补空位，保证校验器与真实装车位置一致）。
# 返回 {"mounts": Array, "slots": int}；遇到未知炮塔时 mounts 为空并在 errors 中说明。
static func _mounts(guns: Array, turrets: Dictionary) -> Dictionary:
	var mounts: Array = []
	var slots := 0
	var errors: Array = []
	for g in guns:
		if not (g is String) or String(g) == "":
			errors.append("炮塔编号为空或格式有误。")
			continue
		var tid := String(g)
		if not turrets.has(tid):
			errors.append("找不到炮塔 %s" % tid)
			continue
		var span := maxi(1, int((turrets[tid] as Dictionary).get("slots_required", 1)))
		while mounts.size() < slots:
			mounts.append("")
		mounts.append(tid)
		slots += span
	return {"mounts": mounts, "slots": slots, "errors": errors}


# 报价。guns 是 1..3 个炮塔 id 的密集列表（允许重复）；自动匹配能容纳其实际
# 总占位数的最小 wagon_1slot / wagon_2slot / wagon_3slot。
static func quote(bundle: Dictionary, loco_id: String, guns: Array) -> Dictionary:
	var errors: Array = []
	var locos: Dictionary = bundle.get("locos", {}) if bundle.get("locos") is Dictionary else {}
	var wagons: Dictionary = bundle.get("wagons", {}) if bundle.get("wagons") is Dictionary else {}
	var turrets: Dictionary = bundle.get("turrets", {}) if bundle.get("turrets") is Dictionary else {}
	var level: Dictionary = bundle.get("level", {}) if bundle.get("level") is Dictionary else {}
	var result := {
		"can_depart": false, "errors": errors, "loadout": [],
		"depart_weight": 0.0, "max_traction_weight": 0.0,
		"remaining_budget": 0, "total_cost": 0,
		"assist": 0.0, "slots": 0,
		"budget": 0, "nominal_max_traction_weight": 0.0, "wagon_id": "",
		"assist_free": true, "assist_label": "盐场区段绞盘助牵（免费）",
	}
	if level.is_empty() or locos.is_empty() or wagons.is_empty() or turrets.is_empty():
		errors.append("整备数据不完整，无法报价。")
		return result
	var budget := int(level.get("budget", 0)) * maxi(1, int(level.get("player_budget_multiplier", 1)))
	result["budget"] = budget
	result["remaining_budget"] = budget
	if not locos.has(loco_id):
		errors.append("找不到机车 %s" % loco_id)
		return result
	var loco: Dictionary = locos[loco_id]
	var nominal := float(loco.get("salt_nominal_traction", loco.get("max_traction_weight", 0.0)))
	var effective := maxf(nominal, SALTLINE_FLOOR)
	result["nominal_max_traction_weight"] = nominal
	result["max_traction_weight"] = effective
	result["assist"] = maxf(0.0, effective - nominal)
	result["remaining_budget"] = budget

	if not (guns is Array):
		errors.append("炮塔配置格式有误。")
		return result
	if guns.is_empty():
		errors.append("至少装备一门炮塔。")
		return result
	if guns.size() > MAX_GUNS:
		errors.append("本关最多携带 %d 门炮塔（当前 %d 门）。" % [MAX_GUNS, guns.size()])
		return result
	var parsed := _mounts(guns, turrets)
	for e in parsed.errors:
		errors.append(String(e))
	if not errors.is_empty():
		return result
	var slots := int(parsed.slots)
	result["slots"] = slots
	if slots > MAX_SLOTS:
		errors.append("炮塔共需 %d 个炮位，本关最多提供N70P3 三座炮车。" % slots)
		return result
	var wid := String(WAGONS.get(slots, ""))
	if wid == "" or not wagons.has(wid):
		errors.append("找不到能容纳 %d 个炮位的车厢。" % slots)
		return result
	result["wagon_id"] = wid
	var loadout: Array = [{"wagon_id": wid, "turrets": parsed.mounts}]
	result["loadout"] = loadout

	# 用一份修改了牵引上限的局部机车表交给真正的校验器：价格、预算、超重、
	# 占位、解锁全部仍由 SimGarageValidator 判定，本函数不另立标准。
	var eval_locos: Dictionary = locos
	if effective > nominal:
		eval_locos = locos.duplicate()
		var adapted: Dictionary = loco.duplicate(true)
		adapted["max_traction_weight"] = effective
		eval_locos[loco_id] = adapted
	var ev: Dictionary = SimGarageValidator.evaluate_loadout(
		loco_id, loadout, level, eval_locos, wagons, turrets, STOCK_LEVEL, false)
	result["remaining_budget"] = int(ev.get("remaining_budget", budget))
	result["total_cost"] = int(ev.get("total_cost", 0))
	result["depart_weight"] = float(ev.get("depart_weight", 0.0))
	for e in ev.get("errors", []):
		if not errors.has(String(e)):
			errors.append(String(e))
	result["can_depart"] = bool(ev.get("can_depart", false)) and errors.is_empty()
	return result


# 合理的互补配装：在预算 6300 与有效牵引允许范围内尽量多带互补炮塔
# （缺少反装甲主炮就补 turret_cannon，缺少防空就补 turret_flak），
# 放不下就逐级降为单炮。loco_frog 的默认配装保持 ['turret_cannon']。
static func recommended(loco_id: String) -> Array:
	if loco_id == "loco_frog":
		return ["turret_cannon"]
	var b := raw_bundle()
	if not (b.get("locos") is Dictionary) or not b.locos.has(loco_id):
		return []
	var builtin := String((b.locos[loco_id] as Dictionary).get("builtin_turret_id", ""))
	var base: Array = []
	if not MAIN_GUNS.has(builtin):
		base.append("turret_cannon")
	if not AIR_GUNS.has(builtin):
		base.append("turret_flak")
	if base.is_empty():
		base = ["turret_cannon", "turret_flak"]
	for plan in _plans(base):
		var q := quote(b, loco_id, plan)
		if bool(q.get("can_depart", false)):
			return plan
	return []


static func _plans(base: Array) -> Array:
	var first := String(base[0]) if not base.is_empty() else "turret_cannon"
	var two: Array = base.duplicate()
	if two.size() == 1:
		two.append("turret_flak" if first == "turret_cannon" else "turret_cannon")
	if two.size() > 2:
		two = two.slice(0, 2)
	var third := "turret_cannon" if two.count("turret_cannon") <= two.count("turret_flak") else "turret_flak"
	var three: Array = two.duplicate()
	three.append(third)
	var candidates: Array = [three, two, [first], ["turret_cannon"], ["turret_flak"], ["turret_mg"], ["turret_wren"]]
	var seen := {}
	var out: Array = []
	for p in candidates:
		var plan: Array = []
		for g in p:
			plan.append(String(g))
		var key := ",".join(plan)
		if seen.has(key):
			continue
		seen[key] = true
		out.append(plan)
	return out
