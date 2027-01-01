extends RefCounted

# Reinforcements belong to a route. A fixed post can see any nearby carriage.
const FORTS := {3:"石泉据点", 11:"龙岩据点", 41:"南坪据点"}
const FORT_RANGE := 670.0
const POST_RANGE := 540.0
const BYPASS := {3:"青松林道岔改走木材厂", 11:"东中双线分岔改走南线", 41:"南坪西岔改走机场"}
const AIR := [57,58,59,60,61]
const MOTOR := [4,1,6,17]
const GUARD := [4,2,9,3,17,7,21,6,25,19,24]

var forts: Dictionary = {}
var post_cooldowns := {}
var _posts: Array[Dictionary] = []
var _by_edge := {}
var _orders := {}


func setup(sim) -> void:
	post_cooldowns.clear()
	_posts.clear()
	_by_edge.clear()
	_orders.clear()
	forts = FORTS.duplicate() if sim.bundle.level.get("grand",false) else {}
	for b: Dictionary in sim.structures.parts:
		if b.core and sim.structures.sites[b.site].kind == "post":
			var fort := forts.has(b.site)
			_posts.append({"core":b, "pos":b.pos, "range":FORT_RANGE if fort else POST_RANGE,
				"interval":(1.45 if fort else 2.1) * sim.DIFFICULTIES[sim.difficulty_index].reload,
				"damage":3.0 if fort else 2.0})
	for id in sim.structures.sites:
		var site: Dictionary = sim.structures.sites[id]
		if site.kind not in ["garage","field","strip"] and not forts.has(id):
			continue
		var nearest := INF
		var lane := ""
		var s := 0.0
		for edge: Dictionary in sim.graph.edges.values():
			var pts: PackedVector2Array = edge.pts
			for i in pts.size():
				var dist := pts[i].distance_squared_to(site.pos)
				if dist < nearest:
					nearest = dist
					lane = edge.id
					s = edge.cum[i]
		if lane.is_empty():
			continue
		if not _by_edge.has(lane):
			_by_edge[lane] = []
		_by_edge[lane].append(id)
		var flying: bool = site.kind in ["field","strip"]
		var planned: int = (5 + 2*sim.difficulty_index) if forts.has(id) else (2 if flying else 1) + sim.difficulty_index
		_orders[id] = {"edge":lane, "s":s, "total":planned, "sent":0, "delay":0.0}


func snapshot() -> Dictionary:
	return _orders.duplicate(true)


func restore(data: Dictionary, cooldowns := {}) -> void:
	_orders = data.duplicate(true)
	post_cooldowns = cooldowns.duplicate()


func remaining(id: int) -> int:
	if not _orders.has(id):
		return 0
	return _orders[id].total - _orders[id].sent


func step(sim,dt: float) -> void:
	var loco: Dictionary = sim.player.find_loco()
	if loco.is_empty() or dt <= 0.0 or sim.phase != "playing":
		return
	_step_posts(sim)
	if not _by_edge.has(loco.edge_id):
		return
	for id: int in _by_edge[loco.edge_id]:
		var site: Dictionary = sim.structures.sites[id]
		if not site.alive or remaining(id) == 0:
			continue
		var order: Dictionary = _orders[id]
		var fort := forts.has(id)
		var flying: bool = site.kind in ["field","strip"]
		var lead := 1100.0 if fort or flying else 820.0
		if absf(loco.raw_s-order.s) > lead:
			continue
		order.delay -= dt
		if order.delay > 0.0:
			continue
		if order.sent == 0:
			var label: String = forts.get(id,"敌方机场" if flying else "敌方车厂")
			sim._emit("GARRISON_ALERT",{"site_id":id,"kind":site.kind,"pos":site.pos,"title":label,"count":order.total})
		_deploy(sim,id,site,order,flying,fort)
		order.sent += 1
		var cadence: float = sim.DIFFICULTIES[sim.difficulty_index].interval
		# The first watch is already on the field. Reserves arrive in small groups.
		order.delay = (0.12 if order.sent < 4 else cadence*0.42) if fort else cadence*0.77


func _step_posts(sim) -> void:
	var zone: Rect2 = sim._train_bounds().grow(FORT_RANGE + 1.0)
	for post in _posts:
		if not zone.has_point(post.pos):
			continue
		var b: Dictionary = post.core
		if b.hp <= 0.0 or sim.sim_time < post_cooldowns.get(b.id, 0.0):
			continue
		var car: Dictionary = sim._choose_car(post, "near")
		if car.is_empty():
			continue
		# Start at the rotated roof edge so the first collision isn't the source itself.
		var pos: Vector2 = b.pos
		var direction := pos.direction_to(car.pos)
		var local: Vector2 = direction.rotated(-b.angle).abs() / b.half
		var edge := pos + direction / maxf(maxf(local.x, local.y), 0.0001)
		sim._spawn_projectile(edge, car.pos, "enemy", {
			"source":"structure", "source_id":str(b.id), "catalog_id":b.kind,
			"range":post.range, "damage":post.damage, "projectile_speed":620.0})
		post_cooldowns[b.id] = sim.sim_time + post.interval


func _deploy(sim, id: int, site: Dictionary, order: Dictionary, flying: bool, fort: bool) -> void:
	var slot: int = order.sent
	var unit: int = AIR[slot] if flying else (GUARD[slot] if fort else MOTOR[slot])
	var near: Dictionary = sim.graph.sample_raw_edge(order.edge,order.s)
	var offset := Vector2.DOWN.rotated(near.angle)
	var side := 1.0 if (site.pos-near.pos).dot(offset)>0.0 else -1.0
	var start: Vector2
	var path := []
	if flying:
		var strip: bool = site.kind == "strip"
		var width := 170.0 if strip else 398.0
		start = site.pos + Vector2(-width,136 if strip else 120).rotated(site.angle)
		var roll := start + Vector2(width*0.75,0).rotated(site.angle)
		var cross: Vector2 = near.pos + Vector2(185*slot-310,0).rotated(near.angle)
		var exit: Vector2 = (cross-offset*side*655+Vector2(750,0)).clamp(Vector2(10,10),
			Vector2(sim.bundle.level.map_size[0]-10,sim.bundle.level.map_size[1]-10))
		path = [start,roll,cross,exit]
	else:
		var mark: Dictionary = sim.graph.sample_raw_edge(order.edge,order.s + (slot-2)*87)
		var watch: Vector2 = mark.pos + Vector2.DOWN.rotated(mark.angle)*side*(104 if slot%2 else -121)
		if fort:
			start = site.pos + Vector2(117,55).rotated(site.angle)
			if slot < 4 and not sim.is_visible(watch):
				start = watch
		else:
			start = site.pos + Vector2(-85+slot*40,71).rotated(site.angle)
			watch = mark.pos + Vector2.DOWN.rotated(mark.angle)*side*95
		path = [start, watch]
	var points := []
	for p: Vector2 in path:
		points.append([p.x,p.y])
	sim._spawn_enemy_from_doc({"id":"base_%d_%d" % [id,slot], "enemy_id":"enemy_c%02d" % unit,
		"waypoints":points, "source_id":"site_%d" % id, "site_id":id})
	var enemy: Dictionary = sim.active_enemies.back()
	enemy.angle = start.direction_to(path[1]).angle()

