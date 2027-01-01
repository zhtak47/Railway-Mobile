extends RefCounted

const POSTS := ["列车长", "司机", "炮手", "机械师"]
const TRAITS := [["进站预判", "双线告警"], ["快速换向", "重载牵引"], ["重点监护", "快速装填"], ["优先吊装", "紧急抢修"]]
const NOTES := [
	["提前 600u 提醒你接挂油罐车或靠近止挡", "同时显示两条行车警报"],
	["换向停顿从 0.15 秒缩短到 0.08 秒", "载重达 75% 时，低速起步快 8%"],
	["客车或油罐车受损时，优先报告剩余耐久", "击退敌军后，装填最慢的武器剩余时间缩短 15%"],
	["首次空运快 0.5 秒，取消订单不消耗次数", "机车耐久降至一半时修复 10%，每趟一次"]
]

# Per-person talents are independent of the four duty selections. Keep the UI
# and the simulation on the same level curve (first value, growth per level).
const TALENTS := [
	[["站点补贴", "D 站卸客、P 站接油各得 $%d", 20, 5],
	 ["货损理赔", "押运车受损但仍在列时，补偿剩余损失的 %d%%", 15, 5],
	 ["空运返款", "首笔付费空运返还至多 $%d，撤单不计", 60, 10]],
	[["低速稳停", "时速不超 30 时常用制动力 +%d%%", 6, 2],
	 ["高速制动", "仅时速超 30 时，制动力 +%d%% 且湿轨损失减半", 3, 1],
	 ["中速牵引", "载重达 75%% 且 20≤车速<60 时加速 +%d%%", 4, 1]],
	[["首轮校射", "每门炮本趟首发伤害 +%d%%", 15, 3],
	 ["连续瞄准", "全列连续直击同一目标，后续伤害 +%d%%", 5, 1],
	 ["近距压制", "距发射点 320u 内直击伤害 +%d%%", 8, 2]],
	[["机车急修", "机车耐久降至 35%% 以下时修复 %d%%，每趟一次", 6, 1],
	 ["客货车抢修", "客车或油罐车降至七成时修复 %d%%，每趟一次", 8, 2],
	 ["战后巡检", "击退后为耐久占比最低的车修复 %d%%，每趟三次", 3, 1]]
]

static func talent_name(post: int, member: int) -> String:
	return TALENTS[post][member][0]


static func _amount(post: int, member: int, level: int) -> int:
	var row: Array = TALENTS[post][member]
	return row[2] + row[3] * (clampi(level, 1, 5) - 1)


static func talent_note(post: int, member: int, level: int) -> String:
	return TALENTS[post][member][1] % _amount(post, member, level)


static func growth_hint(post: int, member: int, level: int) -> String:
	var pattern := "$%d → $%d" if post == 0 and member != 1 else "%d%% → %d%%"
	return pattern % [_amount(post, member, level), _amount(post, member, level + 1)]


static func valid_team(selected: Array, ranks: Array) -> bool:
	if selected.size() != 4 or ranks.size() != 4:
		return false
	for i in 4:
		if not selected[i] is int or selected[i] < 0 or selected[i] > 2:
			return false
		if not ranks[i] is int or ranks[i] < 1 or ranks[i] > 5:
			return false
	return true

var roles: Array = []
var members: Array = []
var levels: Array = []
var talent_state: Dictionary = {}
var run_id := ""
var fast_used := false
var patch_used := false
var report := ""
var report_until := 0.0


func begin(selected: Array, id: String, people: Array = [], ranks: Array = []) -> void:
	roles = selected.duplicate() if selected.size() == 4 else []
	var enabled := valid_team(people, ranks)
	members = people.duplicate() if enabled else []
	levels = ranks.duplicate() if enabled else []
	talent_state = {}
	run_id = id
	fast_used = false
	patch_used = false
	report = ""
	report_until = 0.0


func has_fast_delivery() -> bool:
	return not roles.is_empty() and roles[3] == 0 and not fast_used


func snapshot() -> Dictionary:
	var data := {"roles":roles.duplicate(), "run":run_id, "fast":fast_used, "patch":patch_used}
	if not members.is_empty():
		data.members = members.duplicate()
		data.levels = levels.duplicate()
		data.talent_state = talent_state.duplicate()
	return data


func restore(data: Dictionary) -> void:
	begin(data.get("roles", roles), data.get("run", run_id), data.get("members", []), data.get("levels", []))
	if not members.is_empty():
		talent_state = data.get("talent_state", {}).duplicate()
	fast_used = data.get("fast", false)
	patch_used = data.get("patch", false)


func _value(post: int) -> int:
	return _amount(post, members[post], levels[post])


func _notice(post: int, now: float, detail: String) -> void:
	report = "%s  /  %s" % [talent_name(post, members[post]), detail]
	report_until = now + 4.0


func station_paid(sim, step: String) -> void:
	if members.is_empty() or members[0] != 0 or step not in ["m_drop_pax", "m_pick_oil"] or talent_state.has(step):
		return
	talent_state[step] = true
	sim.skill_cash(_value(0))
	_notice(0, sim.sim_time, "资金 +$%d" % _value(0))


func air_refund(sim, net_paid: int) -> void:
	if members.is_empty() or members[0] != 2 or talent_state.has("rebate") or net_paid <= 0:
		return
	talent_state.rebate = true
	var amount := mini(_value(0), net_paid)
	sim.skill_cash(amount)
	_notice(0, sim.sim_time, "接车返还 $%d" % amount)


func adjust_quote(quote: Dictionary) -> void:
	if members.is_empty() or members[0] != 1:
		return
	# Only the residual loss is recoverable. Keep unrelated skill bonuses.
	for row: Dictionary in quote.orders:
		if row.role == "bounty" and row.status == "damaged" and row.reward > row.payout:
			var recovered := floori((row.reward - row.payout) * _value(0) / 100.0)
			row.payout += recovered
			quote.bounty_reward += recovered


func brake_factor(speed: float, emergency: bool, wet: float) -> float:
	if not members.is_empty():
		if members[1] == 0 and speed <= 30.0 and not emergency:
			return (1.0 + _value(1) * 0.01) / wet
		if members[1] == 1 and speed > 30.0:
			return (1.0 + _value(1) * 0.01) / lerpf(1.0, wet, 0.5)
	return 1.0 / wet


func traction_factor(speed: float, load_ratio: float) -> float:
	if not members.is_empty() and members[1] == 2 and load_ratio >= 0.75 and speed >= 20.0 and speed < 60.0:
		return 1.0 + _value(1) * 0.01
	return 1.0


func on_shot(turret: Dictionary, projectile: Dictionary, origin: Vector2) -> void:
	if members.is_empty():
		return
	if members[2] == 0 and not turret.has("crew_opened"):
		# Turrets travel with their car, including uncoupling and checkpoints.
		turret.crew_opened = true
		projectile.damage *= 1.0 + _value(2) * 0.01
	elif members[2] == 2:
		projectile.crew_origin = origin


func direct_factor(projectile: Dictionary, target: Dictionary) -> float:
	if members.is_empty():
		return 1.0
	if members[2] == 1:
		var repeated: bool = talent_state.get("last_target", "") == target.id
		talent_state.last_target = target.id
		if repeated:
			return 1.0 + _value(2) * 0.01
	elif members[2] == 2 and projectile.has("crew_origin") and projectile.crew_origin.distance_squared_to(target.pos) <= 320.0 * 320.0:
		return 1.0 + _value(2) * 0.01
	return 1.0


func _repair(sim, car: Dictionary) -> void:
	var amount := minf(car.max_hp - car.hp, car.max_hp * _value(3) * 0.01)
	if amount <= 0.0 or car.hp <= 0.0:
		return
	car.hp += amount
	sim.combat_stats.bonus_repaired += amount
	talent_state.repairs = talent_state.get("repairs", 0) + 1
	_notice(3, sim.sim_time, "%s +%d" % [car.name, roundi(amount)])


func on_damage(sim, car: Dictionary, remaining: float) -> void:
	if members.is_empty() or talent_state.has("repairs") or remaining <= 0.0:
		return
	if members[3] == 0 and car.kind == "loco" and remaining <= 0.35:
		_repair(sim, car)
	elif members[3] == 1 and car.role in ["mission_passenger", "mission_cargo"] and remaining <= 0.70:
		_repair(sim, car)


func on_victory(sim) -> void:
	if members.is_empty() or members[3] != 2 or talent_state.get("repairs", 0) >= 3:
		return
	var weakest := {}
	var lowest := 1.0
	for car: Dictionary in sim.player.cars:
		var fraction: float = car.hp / float(car.max_hp)
		if fraction > 0.0 and fraction < lowest:
			weakest = car
			lowest = fraction
	if not weakest.is_empty():
		_repair(sim, weakest)


func after_hit(car: Dictionary, now: float) -> void:
	if roles.is_empty() or car.hp <= 0:
		return
	if roles[3] == 1 and not patch_used and car.kind == "loco" and car.hp <= car.max_hp * 0.5:
		patch_used = true
		car.hp += car.max_hp * 0.1
		report = "机械师  /  已紧急抢修，恢复 10% 机车耐久"
		report_until = now + 4.0
	elif roles[2] == 0 and car.instance_id in ["car_pax_01", "car_oil_01"]:
		report = "炮手  /  %s受损　耐久 %d%%" % [car.name, ceili(100.0 * car.hp / car.max_hp)]
		report_until = now + 4.0


func alerts(sim) -> PackedStringArray:
	var notes := PackedStringArray()
	if roles.is_empty():
		return notes
	if report_until > sim.sim_time:
		notes.append(report)
	if roles[0] != 1:
		return notes
	var loco: Dictionary = sim.player.find_loco()
	if loco.hp * 2.0 < loco.max_hp:
		notes.append("列车长  /  机车受损，留意整备")
	if sim.is_overloaded():
		notes.append("超载　限速 15 km/h")
	if sim.buffer_retry_needed:
		notes.append("止挡拒收　先退清")
	if sim.weather.stop_factor(sim) > 1.0:
		notes.append("湿轨　高速制动损失减半" if not members.is_empty() and members[1] == 1 else "湿轨　制停距离增加 6%")
	if sim.player_sight_factor() < 1.0:
		notes.append("河雾　地面视距 85%")
	if notes.size() > 2:
		notes.resize(2)
	return notes


func after_combat(cars: Array) -> void:
	if roles.is_empty() or roles[2] != 1:
		return
	var longest := 0.0
	var selected: Dictionary = {}
	for car in cars:
		if car.hp <= 0:
			continue
		for part in car.turrets:
			if part.cooldown > longest:
				selected = part
				longest = part.cooldown
	if longest > 0:
		selected.cooldown *= 0.85

