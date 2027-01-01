extends RefCounted

# Each sector fires once when the train actually enters it. Matching sector
# numbers on different tracks prevent farming both sides by reversing.
# [sector, distance on edge, encounter centre, four reinforcement slots]
const SECTORS := {
	"e_west_loop": [
		[1, 0, Vector2(1730, 500), [1, 3, 6, 8]],
		[2, 1420, Vector2(1130, 895), [9, 2, 11, 5]],
	],
	"e_west_neck": [[3, 0, Vector2(2880, 765), [17, 4, 19, 10]]],
	"e_river_north": [
		[4, 0, Vector2(3390, 480), [49, 57, 52, 60]],
		[5, 860, Vector2(4250, 280), [25, 7, 23, 29]],
	],
	# The southern bridge leaves a long gap for repairs before the east bank.
	"e_river_south": [[4, 1030, Vector2(4450, 650), [49, 9, 3, 20]]],
	"e_crater_arc": [[6, 0, Vector2(5160, 480), [41, 12, 27, 2]]],
	"e_depot_north": [
		[7, 0, Vector2(6110, 480), [57, 51, 54, 61]],
		[8, 860, Vector2(6870, 265), [25, 18, 9, 24]],
		[9, 1650, Vector2(7510, 405), [33, 7, 20, 10]],
	],
	"e_depot_south": [
		[7, 0, Vector2(6090, 835), [25, 19, 29, 21]],
		[8, 850, Vector2(6950, 930), [57, 17, 23, 10]],
		[9, 1610, Vector2(7440, 875), [33, 28, 13, 31]],
	],
	# Let the player concentrate on coupling and reversing in the oil yard.
	"e_fort_line": [[10, 0, Vector2(9060, 300), [50, 18, 58, 26]]],
}


# The four western bridges share wave 7 for accounting, never for identity.
const WEST := ["e_start", "e_west_loop", "e_west_neck", "e_river_north", "e_mill", "e_quarry", "e_reed", "e_wharf"]


static func station(edge: String, row: int) -> String:
	return "post_%s_%d" % [edge, row]


static func is_post(sim: SimulationWorld, id: String) -> bool:
	if id == "west_road":
		return sim.western_posts
	return sim.corridor_posts and id in ["depot_patrol", "oil_patrol", "fort_sweep"]


static func _resident_lane(sim: SimulationWorld, edge: String) -> bool:
	return sim.corridor_posts or (sim.western_posts and edge in WEST)


static func place_posts(sim: SimulationWorld) -> void:
	var sectors: Dictionary = sim.bundle.level.get("waves", {})
	for edge: String in sectors:
		if not _resident_lane(sim, edge):
			continue
		var rows: Array = sectors[edge]
		for i in rows.size():
			_assign(sim, rows[i], station(edge, i), true)


static func for_edge(edge: String, raw_s: float, sim: SimulationWorld) -> void:
	var sectors: Dictionary = sim.bundle.level.get("waves", SECTORS)
	if not sectors.has(edge):
		return
	if edge.begins_with("e_river_") and not edge.ends_with(sim.combat_stats.river):
		return
	var resident := _resident_lane(sim, edge)
	for i in sectors[edge].size():
		var sector: Array = sectors[edge][i]
		if raw_s < float(sector[1]):
			continue
		var key := "wave_%02d" % sector[0]
		if resident:
			var post := station(edge, i)
			if not sim.fired_triggers.has(post):
				sim.fired_triggers[post] = sim.sim_time
		if sim.fired_triggers.has(key):
			continue
		sim.fired_triggers[key] = true
		sim.combat_stats.waves += 1
		if not resident:
			_assign(sim, sector, station(edge, i), false)


static func _assign(sim: SimulationWorld, sector: Array, post: String, resident: bool) -> void:
	var rules: Dictionary = sim.DIFFICULTIES[sim.difficulty_index]
	var key := post if resident else "wave_%02d" % sector[0]
	for slot in int(rules.size):
		# Reuse the authored roster, rotating within its family for the reserve section.
		var roster: Array = sector[3]
		var ref := int(roster[slot % roster.size()]) - 1
		var family_start := ref - ref % 8
		var id := "enemy_c%02d" % (1 + family_start + (ref + sim.variant + slot / roster.size()) % 8)
		var spec: Dictionary = sim.bundle.enemies[id]
		var center: Vector2 = Vector2(sector[2][0], sector[2][1]) if sector[2] is Array else sector[2]
		var side := 1.0 if (slot + int(sector[0])) % 2 == 0 else -1.0
		center.x += slot * 95.0
		if sim.western_posts and slot >= 4:
			center.x += 360.0
		var delay := (slot + 0.25) * float(rules.interval)
		var order := {
			"id": "%s_%d" % [key, slot], "enemy_id": id, "source_id": post,
			"waypoints": _path(center, side, spec.maneuver, sim.bundle.level.map_size[1]),
		}
		if resident:
			sim._spawn_enemy_from_doc(order, delay)
		else:
			order.at = sim.sim_time + delay
			sim.reinforcements.append(order)


static func _path(c: Vector2, side: float, style: String, height:=1200.0) -> Array:
	var x := c.x
	var y := c.y
	var far_y := clampf(y + 300 * side, 35, height - 35)
	var near_y := clampf(y + 125 * side, 55, height - 55)
	var exit_y := clampf(y - 300 * side, 35, height - 35)
	match style:
		"hold":
			return [[x, near_y]]
		"straight":
			return [[x + 120, far_y], [x - 30, near_y]]
		"hook":
			return [[x - 235, far_y], [x + 140, far_y], [x + 190, near_y], [x - 55, near_y]]
		"cross":
			return [[x - 145, far_y], [x + 165, exit_y], [x + 475, exit_y]]
		"orbit":
			return [[x + 370, far_y], [x + 45, near_y], [x - 105, y], [x, y - side * 120],
				[x + 215, y - side * 100], [x + 250, near_y], [x - 690, far_y]]
		"sweep":
			return [[x + 440, y - side * 415], [x, near_y], [x - 770, y + side * 640]]
		"pass":
			return [[x + 550, y - side * 275], [x - 850, y + side * 420]]
	return []
