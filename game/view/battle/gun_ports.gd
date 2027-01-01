extends RefCounted

# Rendering only. Never write these dictionaries back into events or saves:
# the short-lived flash keeps the live emitter, while the projectile keeps pos.
const Mounts := preload("res://view/battle/battle_mounts.gd")

# Transverse pixel centres, relative to the bearing in turrets_top.png.
# Measurements at the lip, not the symmetrical centre of the painted breech.
const PORTS := {
	"turret_mg":[-17.5,18.0], "turret_cannon":[0.0], "turret_flak":[-15.0,16.5],
	"turret_twin_cannon":[-14.0,16.5], "turret_bunker_buster":[0.0], "turret_heavy_howitzer":[0.0],
	"turret_wren":[1.5], "turret_escort":[3.5], "turret_tail":[2.0], "turret_shard":[1.5],
	"turret_star":[-39.0,-14.5,10.0,35.0], "turret_kite":[-19.5,22.0],
	"turret_wind":[-17.0,15.0], "turret_cloud":[-44.0,-20.0,3.5,27.0,51.0],
	"turret_anvil":[1.5], "turret_hammer":[0.5], "turret_echo":[-16.5,17.5],
	"turret_demolisher":[-2.0], "turret_quarry":[0.0], "turret_breaker":[-16.0,18.0],
	"turret_beacon":[3.0], "turret_signal":[1.0], "turret_jam":[0.5], "turret_shunt":[2.0],
	"turret_link":[-1.5], "turret_medic":[2.0], "turret_patch":[-1.0], "turret_dynamo":[1.5],
	"turret_rescue":[0.0], "turret_drum":[-19.0,18.0], "turret_rivet":[2.0],
	"turret_pace":[-19.0,20.5], "turret_hunter":[1.5], "turret_bell":[0.0],
}

# Baked body sheets. Coordinates from frame zero relative to the cell centre.
# X is the end of the gun, Y the half-spacing of paired guns (or wing stations).
# Soft vehicles without a barrel use their open roof, hatch or cab.
const GROUND := {
	"enemy_jeep":Vector2(9,0), "enemy_gun_truck":Vector2(16,0), "enemy_light_tank":Vector2(35,0),
	"enemy_c01":Vector2(6,0), "enemy_c02":Vector2(5,-8), "enemy_c03":Vector2(9,0),
	"enemy_c04":Vector2(-12,0), "enemy_c05":Vector2(12,0), "enemy_c06":Vector2(16,0),
	"enemy_c07":Vector2(3,2.25), "enemy_c08":Vector2(11,0), "enemy_c09":Vector2(19,0),
	"enemy_c10":Vector2(24,0), "enemy_c11":Vector2(28,0), "enemy_c12":Vector2(24,0),
	"enemy_c13":Vector2(31,0), "enemy_c14":Vector2(27,0), "enemy_c15":Vector2(29,0),
	"enemy_c16":Vector2(29,0), "enemy_c17":Vector2(5,0), "enemy_c18":Vector2(31,0),
	"enemy_c19":Vector2(20,0), "enemy_c20":Vector2(19,0), "enemy_c21":Vector2(33,2.25),
	"enemy_c22":Vector2(29,0), "enemy_c23":Vector2(45,0), "enemy_c24":Vector2(48,2.25),
	"enemy_c25":Vector2(35,0), "enemy_c26":Vector2(10,0), "enemy_c27":Vector2(20,0),
	"enemy_c28":Vector2(36,0), "enemy_c29":Vector2(14,0), "enemy_c30":Vector2(50,0),
	"enemy_c31":Vector2(42,2.25), "enemy_c32":Vector2(45,0), "enemy_c33":Vector2(50,0),
	"enemy_c34":Vector2(54,0), "enemy_c35":Vector2(54,0), "enemy_c36":Vector2(49,0),
	"enemy_c37":Vector2(43,2.25), "enemy_c38":Vector2(17,0), "enemy_c39":Vector2(50,21),
	"enemy_c40":Vector2(61,2.25),
}
const AIR := {
	"enemy_fighter":Vector2(53,0), "enemy_c49":Vector2(13,0), "enemy_c50":Vector2(20,0),
	"enemy_c51":Vector2(43,0), "enemy_c52":Vector2(24,14), "enemy_c53":Vector2(15,30),
	"enemy_c54":Vector2(34,18), "enemy_c55":Vector2(55,0), "enemy_c56":Vector2(54,0),
	"enemy_c57":Vector2(19,24), "enemy_c58":Vector2(16,20), "enemy_c59":Vector2(46,0),
	"enemy_c60":Vector2(24,13), "enemy_c61":Vector2(53,0), "enemy_c62":Vector2(49,0),
	"enemy_c63":Vector2(27,0), "enemy_c64":Vector2(61,0),
}
# Structures have a single fixed frame. A wall firing point serves the reverse
# sector so the flash never floats over bare ground behind a painted gun.
const WALLS := {
	"enemy_bunker":Vector2(29,25), "enemy_c41":Vector2(29,25), "enemy_c42":Vector2(31,25),
	"enemy_c43":Vector2(17,17), "enemy_c44":Vector2(32,25), "enemy_c45":Vector2(35,30),
	"enemy_c46":Vector2(45,30), "enemy_c47":Vector2(52,36), "enemy_c48":Vector2(53,39),
}



# Omitted systems emit over the track, at a remote impact or in flight.
# These points are local to the upper atlas cells, prior to scaling.
const LIPS := {
	"turret_qy2":[Vector2(474,159)], "turret_pt9":[Vector2(474,112)],
	"turret_pc3":[Vector2(463,155)], "turret_ps6":[Vector2(393,154)],
	"turret_pg16":[Vector2(451,163)], "turret_pz7":[Vector2(474,134)],
	"turret_qd4":[Vector2(413,78)], "turret_qz5":[Vector2(422,104)],
	"turret_pf2":[Vector2(405,119)], "turret_pd2":[Vector2(454,108)],
	"turret_zd7":[Vector2(458,103)], "turret_pm8":[Vector2(265,163)],
	"turret_pj6":[Vector2(450,86),Vector2(364,144)],
	"turret_hj4":[Vector2(84,78),Vector2(186,193),Vector2(289,78),Vector2(392,193)]
}


static func _aim(car: Dictionary, t: Dictionary, scale: float, tube: int) -> Dictionary:
	var id: String = t.turret_id
	if Mounts.SECTIONS.has(id):
		return Mounts.split_pose(car,t,scale,tube)
	var fixed := Mounts.Profile.fixed(id)
	return {"angle":Mounts.deck_angle(car) if fixed else float(t.world_angle), "offset":Vector2.ZERO}


static func _fitted(car: Dictionary, t: Dictionary, atlas, p: Vector2, index: int, scale: float) -> Dictionary:
	var id: String = t.turret_id
	var split := Mounts.SECTIONS.has(id)
	var tube: int = index % (Mounts.SECTIONS[id].size() if split else LIPS[id].size())
	var pose := _aim(car,t,scale,tube)
	var tip: Vector2
	if split:
		tip = Vector2(float(pose.length)/scale,0)
	else:
		var part: Array = Mounts.Gun.PARTS[id]
		var art: Rect2 = part[0]
		tip = (art.position+LIPS[id][tube]-Vector2(part[1],part[3]))*(float(part[2])/art.size.y)
	var start: Vector2 = p + pose.offset + tip.rotated(pose.angle)*scale
	return {"pos":start, "mount":t, "car":car, "atlas":atlas, "scale":scale, "tip":tip,
		"angle":pose.angle, "tube":tube}


static func solve(sim, atlas, ev: Dictionary) -> Dictionary:
	var result := {"pos":ev.pos, "mount":{}}
	var angle := float(ev.angle)
	var origin: Vector2 = ev.get("origin", ev.pos - Vector2.from_angle(angle) * 20.0)
	if ev.get("source", "") == "structure":
		# front_garrisons already intersected the ray with the rotated building.
		result.pos = origin
		return result
	if sim == null:
		return result
	var id := String(ev.get("catalog_id",""))
	var index := int(ev.get("barrel_index", maxi(0, int(ev.get("shot_id", 1)) - 1)))
	if ev.side == "enemy":
		return _enemy(sim, ev, id, index, angle, origin, result)
	if id in ["turret_wr6","turret_wj2","turret_xf2","turret_xf6","turret_xf8"]:
		result.pos = origin
		return result
	var fitted := LIPS.has(id) or Mounts.SECTIONS.has(id)
	if atlas == null or (not fitted and not PORTS.has(id)) or not atlas.turret_trim.has(id) or sim.player == null:
		return result
	var car_id := String(ev.get("car_id", ""))
	var best := INF if not car_id.is_empty() else 16.0
	for car: Dictionary in sim.player.cars:
		if not car_id.is_empty() and car.instance_id != car_id:
			continue
		for t: Dictionary in car.get("turrets", []):
			if t.turret_id != id or t.slot_index != ev.get("slot_index", t.slot_index):
				continue
			var seat := Vector2.from_angle(car.angle) * float(t.longitudinal_offset)
			var gap := origin.distance_to(car.pos + seat)
			if gap >= best:
				continue
			best = gap
			var scale := Mounts.size_for(car, id, sim.bundle)
			var offset := Mounts.seat(atlas, car, t)
			if fitted:
				result = _fitted(car,t,atlas,origin+(offset-seat),index,scale)
				continue
			var trim: Dictionary = atlas.turret_trim[id]
			var rows: Array = PORTS[id]
			var ratio: float = trim.dest.size.x / trim.source.size.x
			var tip := Vector2(trim.dest.end.x - 2.0 * ratio, float(rows[index % rows.size()]) * ratio)
			var pos := origin + (offset - seat) + tip.rotated(angle) * scale
			result = {"pos":pos, "mount":t, "car":car, "atlas":atlas, "scale":scale, "tip":tip, "angle":angle}
	return result


static func _frame(angle: float) -> float:
	# Enemy sprites, unlike wagons, do not get a residual rotation.
	return SpriteAtlasCache.angle_to_frame(angle, 32) * TAU / 32.0


static func _wall(id: String, dir: Vector2, index: int) -> Vector2:
	if dir.x > 0.94:
		match id:
			"enemy_c41", "enemy_bunker": return Vector2(39,0)
			"enemy_c42": return Vector2(41,-2.25 if index % 2 == 0 else 2.25)
			"enemy_c48": return Vector2(72,-32 if index % 2 == 0 else 32)
	var unit: Vector2 = dir.abs() / WALLS[id]
	return dir / maxf(unit.x, unit.y)


static func _enemy(sim, ev: Dictionary, id: String, index: int, angle: float, origin: Vector2, result: Dictionary) -> Dictionary:
	var dir := Vector2.from_angle(angle)
	if WALLS.has(id):
		result.pos = origin + _wall(id, dir, index)
		return result
	if not GROUND.has(id) and not AIR.has(id):
		return result
	var actor_id := String(ev.get("actor_id", ""))
	for actor: Dictionary in sim.active_enemies:
		if actor.catalog_id != id or actor.id != actor_id:
			continue
		var frame := _frame(actor.angle)
		var aim := dir.rotated(-frame)
		var tip: Vector2 = GROUND.get(id, AIR.get(id))
		if tip.y > 0 and index % 2 == 0:
			tip.y = -tip.y
		if GROUND.has(id) and aim.x < 0.94:
			# The baked main barrel cannot traverse. A flanking shot leaves the
			# near side of the roof instead of cutting back across the hull.
			tip = aim * (5.0 if id in ["enemy_c01","enemy_c02"] else 11.0)
		elif AIR.has(id) and absf(aim.y) > 0.34:
			tip.y = absf(tip.y) * signf(aim.y)
		if id == "enemy_c52":
			# The rotor bounds centre the cell nine pixels below the fuselage.
			tip.y -= 9.0
		return {"pos":origin + tip.rotated(frame), "mount":{}, "enemy":actor, "tip":tip, "angle":frame}
	return result


static func visible(solution: Dictionary) -> bool:
	if solution.has("pose"):
		return solution.pose.valid_flash(solution)
	if solution.has("car"):
		var now := float(solution.mount.world_angle)
		if solution.has("tube"):
			now = _aim(solution.car,solution.mount,solution.scale,solution.tube).angle
		return solution.car.hp > 0 and absf(angle_difference(solution.angle,now)) <= PI/12.0
	if solution.has("enemy"):
		return solution.enemy.alive and absf(angle_difference(solution.angle, _frame(solution.enemy.angle))) <= PI/12.0
	return true


static func follow(solution: Dictionary, recoil: float) -> Vector2:
	if solution.has("pose"):
		return solution.pose.mouth(solution)
	if solution.has("car"):
		var car: Dictionary = solution.car
		var t: Dictionary = solution.mount
		var offset := Mounts.seat(solution.atlas, car, t)
		var angle := float(t.world_angle)
		if solution.has("tube"):
			var pose := _aim(car,t,solution.scale,solution.tube)
			angle = pose.angle
			offset += pose.offset
			if t.turret_id == "turret_hj4": recoil=0.0
		var tip: Vector2 = solution.tip - Vector2.RIGHT * recoil
		return car.pos + offset + tip.rotated(angle) * solution.scale
	if solution.has("enemy"):
		return solution.enemy.pos + solution.tip.rotated(_frame(solution.enemy.angle))
	return solution.pos
