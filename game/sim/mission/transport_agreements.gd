extends RefCounted

# An agreement is attached to a departure, not to the currently open garage.
# Support, the mid-bridge entry and completed crossings travel with combat_stats.
const OFFERS := [
	{"id":"steady", "name":"平稳交车", "need":0, "reward":2,
	 "support":"D 站卸客后，机车恢复 20% 耐久", "goal":"F 站靠挡速度不超过 20 km/h"},
	{"id":"escort", "name":"全程押运", "need":12, "reward":3,
	 "support":"P 站接油后，押运车各恢复 30% 耐久", "goal":"出库至少带一节押运车，全部交付"},
	{"id":"local", "name":"沿线配送", "need":30, "reward":3,
	 "support":"首份支线订单完成后，免费抢修一次", "goal":"本趟完成至少两份支线订单"},
	{"id":"loops", "name":"联络线巡检", "need":55, "reward":4,
	 "support":"能源降至 40% 时补充 30%，限一次", "goal":"长途联运中绕行河西和新仓两条联络线"},
]
const BANKS := {"e_river_north":"north", "e_mill":"north", "e_quarry":"north",
	"e_river_south":"south", "e_reed":"south", "e_wharf":"south"}

var spans := {}


static func offer(id: String) -> Dictionary:
	for item: Dictionary in OFFERS:
		if id == item.id:
			return item
	return {}


static func valid_snapshot(stats: Dictionary) -> bool:
	# Versions before career tracking have none of these keys.
	if stats.has("pledge"):
		var state = stats.pledge
		if not state is Dictionary or not state.get("id") is String or offer(state.id).is_empty():
			return false
		if not state.get("used") is bool or not state.get("voucher",false) is bool:
			return false
		if state.get("voucher",false) and state.id != "local":
			return false
	if stats.has("crossings"):
		if not stats.crossings is Array or stats.crossings.size() > 2:
			return false
		for lane in stats.crossings:
			if lane not in ["south","north"]:
				return false
	if stats.has("bridge_edge") or stats.has("bridge_side"):
		if not BANKS.has(stats.get("bridge_edge")) or stats.get("bridge_side") not in [-1,1]:
			return false
	return stats.get("heavy_pickup",false) is bool


func begin(sim, id: String) -> void:
	spans.clear()
	for bridge: Dictionary in sim.bundle.level.get("terrain",{}).get("bridges",[]):
		var edge: String = bridge.get("edge_id","")
		if BANKS.has(edge) and bridge.has("s_range"):
			spans[edge] = bridge.s_range
	if not id.is_empty() and not sim.all_stock and not offer(id).is_empty():
		sim.combat_stats.pledge = {"id":id, "used":false}


func travel(sim) -> void:
	var stats: Dictionary = sim.combat_stats
	var lead: Dictionary = sim.player.cars[0]
	var edge: String = lead.edge_id
	if spans.has(edge):
		var ends: Array = spans[edge]
		var side := -1 if lead.raw_s <= ends[0] else (1 if lead.raw_s >= ends[1] else 0)
		if side != 0:
			var bank: String = BANKS[edge]
			if stats.get("bridge_edge","") == edge and stats.get("bridge_side",0) == -side:
				var done: Array = stats.get_or_add("crossings",[])
				if not done.has(bank):
					done.append(bank)
			stats.bridge_edge = edge
			stats.bridge_side = side
	elif stats.has("bridge_edge"):
		stats.erase("bridge_edge")
		stats.erase("bridge_side")
	if sim.fuel_pct <= 40.0 and stats.has("pledge"):
		var state: Dictionary = stats.pledge
		if state.id == "loops" and not state.used:
			state.used = true
			sim.fuel_pct += 30.0
			_notice(sim, "联络线巡检  ·  已补充 30% 能源")


static func _notice(sim, message: String) -> void:
	sim._emit("GRAND_NOTICE", {"message":message, "bell":true})


static func on_delivery(sim, event: Dictionary) -> void:
	var stats: Dictionary = sim.combat_stats
	var stop: String = event.get("manifest_id","")
	if stop == "m_pick_oil":
		var limit := float(sim.player.find_loco().max_traction_weight)
		var weight := float(sim.player.total_weight())
		stats.heavy_pickup = limit > 0 and weight >= limit * 0.9 and weight <= limit
	if not stats.has("pledge"):
		return
	var state: Dictionary = stats.pledge
	if state.used:
		return
	if state.id == "local" and event.type == "JOB_PAID":
		if not state.get("voucher",false):
			state.voucher = true
			_notice(sim, "沿线配送  ·  已获一次免费抢修，按 H 使用")
		return
	var targets: Array = []
	var fraction := 0.2
	if stop == "m_drop_pax" and state.id == "steady":
		targets.append(sim.player.find_loco())
	elif stop == "m_pick_oil" and state.id == "escort":
		fraction = 0.3
		for car: Dictionary in sim.player.cars:
			if car.role == "bounty" and car.hp > 0 and not car.get("bounty_abandoned",false):
				targets.append(car)
	else:
		return
	state.used = true
	var gained := 0.0
	for car: Dictionary in targets:
		if car.hp > 0:
			var repair := clampf(car.max_hp - car.hp, 0.0, fraction * car.max_hp)
			car.hp += repair
			gained += repair
	stats.bonus_repaired += gained
	var summary := "恢复 %d 耐久" % roundi(gained) if gained > 0.0 else "无需检修"
	_notice(sim, "%s  ·  %s" % [offer(state.id).name, summary])


static func free_repair(stats: Dictionary) -> bool:
	return stats.has("pledge") and stats.pledge.get("voucher",false) and not stats.pledge.used


static func current(stats: Dictionary) -> String:
	if not stats.has("pledge"):
		return ""
	var state: Dictionary = stats.pledge
	var item := offer(state.id)
	if item.is_empty():
		return ""
	var status := "已支援" if state.used else ("可免费抢修" if state.get("voucher",false) else "待支援")
	return "%s  ·  %s  ·  %s" % [item.name, item.goal, status]
