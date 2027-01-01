extends RefCounted

# All assignments refer to instance ids, never to a live dictionary from another frame.
const Traverse := preload("res://sim/mission/turret_traverse.gd")
const Rules := preload("res://sim/mission/turret_rules.gd")
const ARMS := ["arm_wr6","arm_jf1","arm_wj2","arm_pg16","arm_pk3","arm_jg4","arm_xf6","arm_xf2",
	"arm_xf8","arm_wb6","arm_wd2","arm_wr9","arm_wr2","arm_wr3"]
const EPS := 0.00001


static func _state(item: Dictionary) -> Dictionary:
	if not item.has("rail"):
		item.rail = {}
	return item.rail


static func _tick(state: Dictionary, key: String, dt: float) -> bool:
	if not state.has(key): return false
	state[key] = float(state[key])-dt
	if state[key] > EPS: return true
	state.erase(key)
	return false


static func _origin(c: Dictionary,t: Dictionary) -> Vector2:
	return c.pos + Vector2.from_angle(c.angle) * float(t.longitudinal_offset)


static func _find(w, uid: String) -> Dictionary:
	if not uid.is_empty():
		for e in w.active_enemies:
			if e.alive and e.id == uid: return e
	return {}


static func _claim(w, key: String, uid: Variant, exclude: Dictionary = {}) -> bool:
	for c in w.player.cars:
		if c.hp <= 0: continue
		for t in c.get("turrets",[]):
			if not is_same(t,exclude) and t.has("rail") and t.rail.get(key) == uid:
				return true
	return false


static func _nearest(w, pos: Vector2, reach: float, domain: String, claim := "", armor := 0.0) -> Dictionary:
	var best := {}
	var score := reach*reach
	for e in w.active_enemies:
		if not e.alive or e.domain != domain or e.armor < armor: continue
		var d := pos.distance_squared_to(e.pos)
		if d > score or not w.is_visible(e.pos): continue
		if claim != "" and _claim(w,claim,e.id): continue
		if d < score or best.is_empty() or e.id < best.id:
			best = e
			score = d
	return best


# Hits use the ordinary armor, reward and kill path. A continuous beam does not
# count as 60 separately fired projectiles per second.
static func _payload(t: Dictionary, pos: Vector2) -> Dictionary:
	return {"side":"ally","catalog_id":t.turret_id,"effect":t.effect,"angle":t.world_angle,
		"pos":pos,"damage":t.damage,"armor_pierce":t.armor_pierce,"splash_radius":t.splash_radius}


static func _strike(w, t: Dictionary, target: Dictionary, pos: Vector2, amount := -1.0) -> void:
	var p := _payload(t,pos)
	p.only_domain = target.domain
	if amount >= 0.0:
		p.damage = amount
		p.skip_crew = true
	else:
		w._impact(p,pos,"enemy",target.domain)
	w._apply_player_hit(pos,p,target)


static func _shot(w,t: Dictionary, emission: Vector2, e: Dictionary, point: Vector2) -> void:
	w._spawn_projectile(emission,point,"ally",t)
	var p: Dictionary = w.projectiles.back()
	p.only_domain = e.domain
	p.air_target = e.domain == "air"


static func before_step(w,dt: float) -> void:
	var scout: Dictionary = w.combat_stats.get("rail_scout",{})
	if scout.has("rest") and not _tick(scout,"rest",dt):
		w.combat_stats.erase("rail_scout")
	if scout.has("point"):
		var host: Dictionary = w.player.get_car_by_instance(scout.host)
		if host.is_empty() or host.hp <= 0 or not _has_scout(host,scout.slot):
			_recall(w,scout.delay)
	for c in w.player.cars:
		if c.has("rail"):
			for key in ["escort_rest","smoke_left","smoke_grace","decoy_grace"]:
				_tick(c.rail,key,dt)
		if c.hp<=0: retire(w,c)
	for en in w.active_enemies:
		if not en.alive or not en.has("rail"): continue
		var r: Dictionary = en.rail
		for key in ["cease_fire_left","block_link_left","pulse_grace","air_barrage_grace"]:
			_tick(r,key,dt)
		if r.has("decoy_point"):
			var car: Dictionary = w.player.get_car_by_instance(r.decoy_host)
			if en.burst_left <= 0 or car.is_empty() or car.hp <= 0 or en.pos.distance_to(car.pos) > en.range*w.weather.sight_factor(w)*sight_factor(en,car):
				r.erase("decoy_point")
				r.erase("decoy_host")


# Recoupling a wagon cannot resurrect an old sortie or grant another immediate
# dispatch. Trip quotas live on the repaired cars and survive these transitions.
static func retire(w,c: Dictionary) -> void:
	for t in c.get("turrets",[]):
		if not t.has("rail") or t.rail.is_empty(): continue
		var r: Dictionary = t.rail
		match t.get("effect",""):
			"arm_wr6": _land_pair(w,t)
			"arm_wr2":
				if r.has("fly"):
					_recall(w,t.reload_sec)
					t.cooldown = t.reload_sec
			"arm_wr3","arm_xf8":
				if r.has("fly"): t.cooldown = t.reload_sec
			"arm_xf6":
				if r.has("zone_point"):
					t.cooldown = t.params.committed_reload_sec if r.has("chase_uid") else t.params.wait_only_reload_sec
			"arm_jg4":
				if r.has("heat"): t.cooldown = maxf(t.cooldown,r.heat/t.params.idle_heat_loss_per_sec)
			"arm_jf1":
				r.erase("intercept")
				r.erase("intercept_left")
				continue
		r.clear()
		t.erase("tracking_id")


static func step(w,c: Dictionary,t: Dictionary,origin: Vector2,dt: float) -> bool:
	if t.effect not in ARMS: return false
	var r := _state(t)
	var heat_delay: float = t.cooldown
	t.cooldown = maxf(0.0,t.cooldown-dt)
	if t.cooldown <= EPS: t.cooldown = 0.0
	match t.effect:
		"arm_jf1":
			if not _tick(r,"intercept_left",dt): r.erase("intercept")
		"arm_wr9":
			if not _tick(r,"flight_left",dt): r.erase("fly")
		"arm_wr3": _repair(w,t,dt)
		"arm_wr2": _scout(w,c,t,dt)
		"arm_wr6": _pair(w,c,t,dt)
		"arm_wj2": _interceptor(w,t,origin,dt)
		"arm_pg16": _split_fire(w,c,t,origin,dt)
		"arm_wb6": _pulse(w,t,origin,dt)
		"arm_pk3": _barrage(w,t,origin,dt)
		"arm_jg4":
			if heat_delay>=dt-EPS: r.erase("beam")
			else: _laser(w,t,origin,dt-heat_delay)
		"arm_xf2": _hunter(w,t,origin,dt)
		"arm_xf6": _guard(w,t,dt)
		"arm_xf8": _counter(w,t,origin,dt)
	return true


# Defense triggers only on the actual collision, not a nominal target or event.
static func intercept(w,car: Dictionary,p: Dictionary) -> void:
	if p.side != "enemy" or p.get("intercepted",false): return
	var slot := int(w.player.cars.find(car))
	var chosen := {}
	var origin: Vector2
	var first := INF
	for i in range(maxi(0,slot-1),mini(slot+2,w.player.cars.size())):
		var host: Dictionary = w.player.cars[i]
		if host.hp <= 0: continue
		for t in host.get("turrets",[]):
			if t.get("effect","") != "arm_jf1" or t.cooldown > 0: continue
			var free_at := float(t.get("rail",{}).get("free_at",0.0))
			if free_at < first:
				first = free_at
				chosen = t
				origin = _origin(host,t)
	if chosen.is_empty(): return
	p.damage *= chosen.params.projectile_factor
	p.intercepted = true
	chosen.cooldown = chosen.reload_sec
	var r := _state(chosen)
	r.free_at = w.sim_time + chosen.reload_sec
	r.intercept = p.pos
	r.intercept_left = 0.16
	chosen.world_angle = origin.angle_to_point(p.pos)


static func sight_factor(en: Dictionary,c: Dictionary) -> float:
	if en.get("domain","")=="ground" and c.has("rail") and c.rail.has("smoke_left"):
		return c.rail.smoke_factor
	return 1.0


static func smoke(w,car: Dictionary) -> void:
	if car.hp<=0 or car.role not in Rules.FREIGHT or car.get("rail",{}).has("smoke_grace"): return
	var slot := int(w.player.cars.find(car))
	var best := INF
	var chosen := {}
	for i in [slot-1,slot+1]:
		if i < 0 or i >= w.player.cars.size(): continue
		var host: Dictionary = w.player.cars[i]
		if host.hp<=0: continue
		for t in host.get("turrets",[]):
			if t.get("effect","")!="arm_wd2" or t.cooldown>0: continue
			var d := _origin(host,t).distance_squared_to(car.pos)
			if d < best:
				best = d
				chosen = t
	if chosen.is_empty(): return
	chosen.cooldown = chosen.reload_sec
	var r := _state(car)
	r.smoke_left = chosen.params.duration_sec
	r.smoke_grace = chosen.params.shared_refractory_sec
	r.smoke_factor = chosen.params.new_lock_range_factor


# Called after subtracting the round being fired. Redirect an entire burst once.
static func aim(w,en: Dictionary,car: Dictionary) -> Vector2:
	if en.domain!="ground": return car.pos
	var spec: Dictionary = w.bundle.enemies[en.catalog_id]
	var r: Dictionary = en.get("rail",{})
	if en.burst_left < int(spec.get("burst_count",1))-1:
		# The remainder of this burst keeps the original diversion point even
		# if the normal preference resolver would now choose another carriage.
		return r.get("decoy_point",car.pos)
	if car.get("rail",{}).has("decoy_grace"): return car.pos
	for t in car.get("turrets",[]):
		if t.get("effect","")!="arm_wr9" or t.cooldown>0 or en.pos.distance_to(car.pos)>t.range: continue
		t.cooldown = t.reload_sec
		_state(car).decoy_grace = t.params.shared_per_host_sec
		var out := Vector2.from_angle(car.angle).orthogonal()
		if out.dot(en.pos-car.pos) < 0: out = -out
		var point: Vector2 = car.pos + out*float(t.params.decoy_offset_u)
		var seat := _state(t)
		seat.fly = point
		seat.heading = out.angle()
		seat.flight_left = 0.42 + 0.21*en.burst_left
		r = _state(en)
		r.decoy_host = car.instance_id
		r.decoy_point = point
		return point
	return car.pos


static func _repair(w,t: Dictionary,dt: float) -> void:
	var r: Dictionary = t.rail
	var ok: bool = absf(w.player.speed_kmh)<=t.params.max_speed_kmh
	if r.has("working_uid"):
		var car: Dictionary = w.player.get_car_by_instance(r.working_uid)
		if ok and not car.is_empty() and car.hp>0 and car.hp<car.max_hp:
			r.fly = car.pos
			r.heading = car.angle
			if _tick(r,"work_left",dt): return
			car.hp = minf(car.max_hp,car.hp+t.params.repair_hp)
			_state(car).repaired_this_trip = true
		t.cooldown = t.reload_sec
		r.clear()
		return
	if t.cooldown>0 or not ok: return
	var best := float(t.params.threshold_exclusive)
	for c in w.player.cars:
		if c.hp<=0 or c.get("rail",{}).has("repaired_this_trip"): continue
		var ratio: float = c.hp / float(c.max_hp)
		if ratio>=best or _claim(w,"working_uid",c.instance_id,t): continue
		best = ratio
		r.working_uid = c.instance_id
		r.work_left = t.params.hold_sec
		r.fly = c.pos
		r.heading = c.angle


static func _land_pair(w,t: Dictionary) -> void:
	var r := _state(t)
	if r.has("escort_uid"):
		var car: Dictionary = w.player.get_car_by_instance(r.escort_uid)
		if not car.is_empty(): _state(car).escort_rest = t.params.rest_sec
	r.clear()
	t.cooldown = t.params.rest_sec


static func _pair(w,c: Dictionary,t: Dictionary,dt: float) -> void:
	var r: Dictionary = t.rail
	var escort := {}
	var enemy := {}
	if r.has("escort_uid"):
		escort = w.player.get_car_by_instance(r.escort_uid)
		if escort.is_empty() or escort.hp<=0 or not _tick(r,"sortie_left",dt):
			_land_pair(w,t)
			return
	else:
		if t.cooldown>0: return
		var freight := false
		var backwards: bool = w.player.rear_cab if absf(w.player.speed_kmh)<=0.05 else w.player.speed_kmh<0
		for i in w.player.cars.size():
			var car: Dictionary = w.player.cars[i if backwards else -1-i]
			if car.hp<=0 or car.role not in Rules.FREIGHT: continue
			freight = true
			if car.get("rail",{}).has("escort_rest") or _claim(w,"escort_uid",car.instance_id): continue
			escort = car
			break
		if not freight and not c.get("rail",{}).has("escort_rest") and not _claim(w,"escort_uid",c.instance_id):
			escort = c
		if escort.is_empty(): return
		enemy = _nearest(w,escort.pos,t.range,"ground")
		if enemy.is_empty(): return
		r.escort_uid = escort.instance_id
		r.sortie_left = t.params.sortie_sec
	var arm := Vector2.from_angle(escort.angle).orthogonal()*36.0
	r.fly = escort.pos + arm
	r.fly2 = escort.pos - arm
	if t.cooldown>0: return
	if enemy.is_empty(): enemy = _nearest(w,escort.pos,t.range,"ground")
	if enemy.is_empty(): return
	r.heading = (escort.pos as Vector2).angle_to_point(enemy.pos)
	t.cooldown = t.reload_sec
	for point: Vector2 in [r.fly,r.fly2]:
		_shot(w,t,point,enemy,enemy.pos)

# Read through points using the same directed paths as consist previews, without
# flipping spring switches, growing the train tape or firing track events.
static func _probe(w, distance: float, sign_u: int) -> Dictionary:
	if w.player.tape.is_empty(): return {}
	var loc: Dictionary = w.player.get_front_bumper_loc(w.graph) if sign_u>0 else w.player.get_rear_bumper_loc(w.graph)
	var eid := String(loc.edge_id)
	var direction := int(loc.dir)*sign_u
	var along := float(loc.raw_s)
	var exits := {}
	for i in w.graph.edges.size()*2+1:
		var length: float = w.graph.get_edge_length(eid)
		var available := length-along if direction>0 else along
		if available>=distance:
			var p: Dictionary = w.graph.sample_raw_edge(eid,along+direction*distance)
			if w.graph.yard.choice>0 and eid==w.graph.yard.edge:
				w.graph.yard.locate(p,direction)
			return {"pos":p.pos,"angle":p.angle+(PI if direction<0 else 0.0),"exits":exits}
		distance -= available
		var node: String = w.graph.get_exit_node(eid,direction)
		var link: Dictionary = w.graph.step_across_node(node,eid,false)
		if link.blocked: return {}
		exits[eid] = link.edge_id
		eid = link.edge_id
		direction = link.dir
		along = 0.0 if direction>0 else w.graph.get_edge_length(eid)
	return {}


static func _has_scout(c: Dictionary,slot: int) -> bool:
	for t in c.turrets:
		if t.effect=="arm_wr2" and t.slot_index==slot: return true
	return false


static func _recall(w,delay: float) -> void:
	w.combat_stats.rail_scout = {"rest":delay}


static func visible(w,pos: Vector2) -> bool:
	if not w.combat_stats.has("rail_scout"): return false
	var p: Dictionary = w.combat_stats.rail_scout
	return p.has("point") and pos.distance_squared_to(p.point) <= p.radius*p.radius


static func _scout(w,c: Dictionary,t: Dictionary,dt: float) -> void:
	var r: Dictionary = t.rail
	var s: Dictionary = w.combat_stats.get("rail_scout",{})
	var out: bool = s.get("host","")==c.instance_id and s.get("slot",-1)==t.slot_index
	if not out:
		if not s.is_empty() or t.cooldown>0: return
		r.clear()
	var sign_u := signf(w.player.speed_kmh)
	var path := {}
	if absf(w.player.speed_kmh)>t.params.min_speed_exclusive_kmh:
		path = _probe(w,t.params.probe_offset_u,int(sign_u))
	if out:
		var changed: bool = path.is_empty() or r.rear!=w.player.rear_cab or sign_u!=r.sign_u or r.yard!=w.graph.yard.choice
		if not changed:
			for eid in r.exits:
				if path.exits.get(eid,r.exits[eid])!=r.exits[eid]:
					changed = true
					break
		if changed or not _tick(r,"sortie_left",dt):
			r.clear()
			_recall(w,t.reload_sec)
			t.cooldown = t.reload_sec
			return
	elif path.is_empty(): return
	else:
		r.rear = w.player.rear_cab
		r.sign_u = sign_u
		r.yard = w.graph.yard.choice
		r.sortie_left = t.params.sortie_sec
		s = {"host":c.instance_id,"slot":t.slot_index,"delay":t.reload_sec}
		w.combat_stats.rail_scout = s
	r.fly = path.pos
	r.heading = path.angle
	r.exits = path.exits
	s.point = path.pos
	s.radius = t.params.vision_radius_u * w.player_sight_factor()


static func _interceptor(w,t: Dictionary,origin: Vector2,dt: float) -> void:
	var r: Dictionary = t.rail
	if not r.has("air_uid"):
		if t.cooldown>0: return
		var target := _nearest(w,origin,t.range,"air","air_uid")
		if target.is_empty(): return
		t.cooldown = t.reload_sec
		r.air_uid = target.id
		r.fly = origin
		r.heading = origin.angle_to_point(target.pos)
		r.burst_left = int(t.params.count)
		r.burst_delay = t.params.launch_delay_sec
		r.boundary_left = t.params.pursuit_extra_sec
		return
	var en := _find(w,r.air_uid)
	if en.is_empty() or not w.is_visible(en.pos):
		r.clear()
		return
	if origin.distance_to(en.pos)>t.range and not _tick(r,"boundary_left",dt):
		r.clear()
		return
	var pos: Vector2 = en.pos
	r.heading = origin.angle_to_point(pos)
	var chase := pos.move_toward(origin,minf(68.0,pos.distance_to(origin)*0.5))
	r.fly = (r.fly as Vector2).move_toward(chase,dt*t.projectile_speed)
	if _tick(r,"burst_delay",dt): return
	_shot(w,t,r.fly,en,Traverse.air_aim(en,r.fly,t.projectile_speed))
	r.burst_left -= 1
	if r.burst_left<=0:
		r.clear()
	else:
		r.burst_delay = t.burst_interval


static func _split_fire(w,c: Dictionary,t: Dictionary,origin: Vector2,dt: float) -> void:
	var r: Dictionary = t.rail
	var current := String(t.get("tracking_id",""))
	var target := _find(w,current)
	var scan := not _tick(r,"scan_left",dt)
	if not scan and current.is_empty():
		Traverse.step(t,c.angle,Vector2.ZERO,dt)
		return
	if scan or target.is_empty() or origin.distance_to(target.pos)>t.range or not w.is_visible(target.pos):
		var tracked := {}
		for car in w.player.cars:
			if car.hp <= 0.0: continue
			for other in car.get("turrets",[]):
				if is_same(other,t): continue
				# Ordinary AA mounted later in the consist has not aimed yet this
				# frame. Read its deterministic choice without firing it twice.
				if other.control=="auto_air" and other.get("rail_kind","")=="":
					var choice: Dictionary = w._acquire_auto_target(_origin(car,other),other.range,true,other.get("tracking_id",""))
					if choice.get("domain","")=="air": tracked[choice.id] = true
				elif other.has("tracking_id"):
					tracked[other.tracking_id] = true
				if other.has("rail") and other.rail.has("air_uid"): tracked[other.rail.air_uid] = true
				if other.has("rail") and other.rail.has("laser_uid"): tracked[other.rail.laser_uid] = true
		target = {}
		var best := INF
		for en in w.active_enemies:
			if not en.alive: continue
			var d := origin.distance_to(en.pos)
			if d > t.range or not w.is_visible(en.pos): continue
			if en.domain != "air": d += 2.0*t.range
			elif tracked.has(en.id): d += t.range
			if d<best:
				best = d
				target = en
		r.scan_left = t.params.recheck_sec
		t.tracking_id = target.get("id","")
	if target.is_empty():
		Traverse.step(t,c.angle,Vector2.ZERO,dt)
		return
	var airborne: bool = target.domain=="air"
	var point: Vector2 = Traverse.air_aim(target,origin,t.projectile_speed) if airborne else target.pos
	if Traverse.step(t,c.angle,point-origin,dt) and t.cooldown<=0.0:
		t.cooldown = t.reload_sec
		w._spawn_projectile(origin,point,"ally",t,c.instance_id)
		var bullet: Dictionary = w.projectiles.back()
		bullet.only_domain = target.domain
		bullet.air_target = airborne


static func _barrage(w,t: Dictionary,origin: Vector2,dt: float) -> void:
	var r: Dictionary = t.rail
	if r.has("zone_left") and not _tick(r,"zone_left",dt):
		r.erase("zone_point")
		r.erase("hits")
		r.erase("last")
	if r.has("pending") and not _tick(r,"open_delay",dt):
		r.zone_point = r.pending
		r.erase("pending")
		r.zone_left = t.params.zone_sec
		r.hits = {}
		r.last = {}
	if r.has("zone_point"):
		var current := {}
		for en in w.active_enemies:
			if not en.alive or en.domain!="air" or r.hits.has(en.id): continue
			current[en.id] = en.pos
			if not w._segment_hits_circle(r.last.get(en.id,en.pos),en.pos,r.zone_point,t.params.air_radius_u):
				continue
			r.hits[en.id] = true
			if en.get("rail",{}).has("air_barrage_grace"): continue
			_state(en).air_barrage_grace = t.params.lockout_per_enemy_sec
			_strike(w,t,en,en.pos)
		r.last = current
	if t.cooldown>0 or r.has("pending"): return
	var target := _nearest(w,origin,t.range,"air")
	if target.is_empty(): return
	var pos: Vector2 = target.pos
	if not target.has("watch_delay") and target.wp_index<target.waypoints.size():
		var speed := float(target.move_speed)*(0.5 if target.has("slowed") else 1.0)
		pos = pos.move_toward(target.waypoints[target.wp_index],speed*t.params.deploy_delay_sec)
	t.world_angle = origin.angle_to_point(pos)
	t.cooldown = t.reload_sec
	r.pending = pos
	r.open_delay = t.params.deploy_delay_sec
	w.combat_stats.player_shots += 1


static func _laser(w,t: Dictionary,origin: Vector2,dt: float) -> void:
	var r: Dictionary = t.rail
	var params: Dictionary = t.params
	r.erase("beam")
	var range_u: float = t.range*w.player_sight_factor()
	var en := _find(w,r.get("laser_uid",""))
	if en.is_empty() or origin.distance_to(en.pos)>range_u or not w.is_visible(en.pos):
		r.erase("laser_uid")
		r.focus_elapsed = 0.0
		if t.cooldown<=0.0: en = _nearest(w,origin,range_u,"air")
	if t.cooldown>0 or en.is_empty():
		r.heat = maxf(0.0,float(r.get("heat",0))-dt*params.idle_heat_loss_per_sec)
		return
	if not r.has("laser_uid"): w.combat_stats.player_shots += 1
	r.laser_uid = en.id
	t.world_angle = origin.angle_to_point(en.pos)
	r.beam = en.pos
	var elapsed: float = minf(dt,params.max_heat_sec-float(r.get("heat",0.0)))
	var warm := clampf(params.ramp_sec-r.focus_elapsed,0.0,elapsed)
	var damage: float = warm*params.base_per_sec + (elapsed-warm)*params.hot_per_sec
	r.focus_elapsed += elapsed
	r.heat = float(r.get("heat",0.0))+elapsed
	_strike(w,t,en,en.pos,damage)
	if r.heat >= params.max_heat_sec-EPS:
		t.cooldown = t.reload_sec
		r.erase("laser_uid")
		r.heat = 0.0


static func silenced(en: Dictionary) -> bool:
	return en.has("rail") and en.rail.has("cease_fire_left")


static func jammed(en: Dictionary) -> bool:
	return en.has("rail") and en.rail.has("block_link_left")


static func _pulse(w,t: Dictionary,origin: Vector2,dt: float) -> void:
	var r: Dictionary = t.rail
	if not _tick(r,"pulse_left",dt): r.erase("pulse")
	if t.cooldown>0: return
	var p: Dictionary = t.params
	var pool := []
	for en in w.active_enemies:
		if not en.alive or en.get("rail",{}).has("pulse_grace"): continue
		var drone: bool = en.catalog_id in p.valid_drone_ids
		if not drone and w.bundle.enemies[en.catalog_id].get("trait","")!=p.support_trait: continue
		var d := origin.distance_to(en.pos)
		if d<=t.range and w.is_visible(en.pos): pool.append({"en":en,"d":d,"drone":drone})
	if pool.is_empty(): return
	pool.sort_custom(func(a,b): return a.d < b.d if a.d!=b.d else a.en.id < b.en.id)
	r.pulse = origin.angle_to_point(pool[0].en.pos)
	r.pulse_left = 0.44
	t.world_angle = r.pulse
	t.cooldown = t.reload_sec
	var remaining := int(p.target_cap)
	for pick in pool:
		if absf(angle_difference(r.pulse,origin.angle_to_point(pick.en.pos)))>deg_to_rad(p.sector_width_deg*0.5): continue
		var e := _state(pick.en)
		e.pulse_grace = p.target_refractory_sec
		if pick.drone: e.cease_fire_left = p.drone_cease_fire_sec
		else: e.block_link_left = p.cancel_support_sec
		remaining -= 1
		if remaining<=0: return

static func _hunter(w,t: Dictionary,origin: Vector2,dt: float) -> void:
	var r: Dictionary = t.rail
	if not r.has("chase_uid"):
		if t.cooldown>0: return
		var target := _nearest(w,origin,t.range,"ground","chase_uid",t.params.armor_min)
		if target.is_empty(): return
		r.chase_uid = target.id
		r.fly = origin
		r.heading = origin.angle_to_point(target.pos)
		r.flight_left = t.params.flight_cap_sec
		r.delay = t.params.minimum_commit_sec
		t.cooldown = t.reload_sec
		w.combat_stats.player_shots += 1
		return
	var en := _find(w,r.chase_uid)
	if en.is_empty() or not w.is_visible(en.pos):
		r.clear()
		return
	var fly: Vector2 = r.fly
	if not fly.is_equal_approx(en.pos): r.heading = fly.angle_to_point(en.pos)
	r.fly = fly.move_toward(en.pos,dt*t.projectile_speed)
	if not _tick(r,"delay",dt) and r.fly.distance_to(en.pos)<=en.radius:
		t.world_angle = r.heading
		_strike(w,t,en,en.pos)
		r.clear()
	elif not _tick(r,"flight_left",dt): r.clear()


static func ready(w) -> bool:
	for c in w.player.cars:
		if c.hp<=0.0: continue
		for t in c.get("turrets",[]):
			if t.get("effect","")=="arm_xf6" and t.cooldown<=0 and not t.get("rail",{}).has("zone_point"):
				return true
	return false


static func designate(w,pos: Vector2) -> bool:
	if w.phase!="playing" or not pos.is_finite() or not w.is_visible(pos): return false
	var best := INF
	var chosen := {}
	var point: Vector2
	for c in w.player.cars:
		if c.hp<=0: continue
		for t in c.get("turrets",[]):
			if t.get("effect","")!="arm_xf6": continue
			if t.get("rail",{}).has("zone_point"):
				if pos.distance_to(t.rail.zone_point)<=t.params.radius_u: return false
				continue
			if t.cooldown>0: continue
			var origin := _origin(c,t)
			var d := pos.distance_to(origin)
			if d<=t.range and d<best:
				best = d
				point = origin
				chosen = t
	if chosen.is_empty(): return false
	chosen.rail = {"zone_point":pos,"zone_left":0.0,"travel_left":chosen.params.travel_sec,
		"start":point,"fly":point,"heading":point.angle_to_point(pos)}
	w.combat_stats.player_shots += 1
	return true


static func _arrival(w,r: Dictionary,radius: float) -> Dictionary:
	var best := {}
	var first := INF
	var nearest := INF
	var current := {}
	for e in w.active_enemies:
		if not e.alive or e.domain!="ground" or e.has("watch_delay"): continue
		var pos: Vector2 = e.pos
		current[e.id] = pos
		var d := pos.distance_to(r.zone_point)
		if d>radius or _claim(w,"chase_uid",e.id): continue
		var old: Vector2 = r.get("last",{}).get(e.id,pos)
		var entry := 0.0
		if old.distance_to(r.zone_point)>radius:
			entry = Geometry2D.segment_intersects_circle(old,pos,r.zone_point,radius)
		if entry<first or (entry==first and (d<nearest or (d==nearest and e.id<best.id))):
			first = entry
			nearest = d
			best = e
	r.last = current
	return best


static func _guard(w,t: Dictionary,dt: float) -> void:
	var r: Dictionary = t.rail
	if not r.has("zone_point"): return
	var p: Dictionary = t.params
	if r.has("travel_left"):
		if _tick(r,"travel_left",dt):
			r.fly = r.start.lerp(r.zone_point,1.0-r.travel_left/p.travel_sec)
			return
		r.zone_left = p.watch_sec
	elif r.has("chase_uid"):
		var target := _find(w,r.chase_uid)
		if not target.is_empty() and r.zone_point.distance_to(target.pos)<=p.radius_u:
			if _tick(r,"commit_left",dt):
				r.heading = r.start.angle_to_point(target.pos)
				r.fly = r.start.lerp(target.pos,1.0-r.commit_left/p.commit_sec)
				return
			t.world_angle = r.heading
			_strike(w,t,target,target.pos)
		t.cooldown = p.committed_reload_sec
		r.clear()
		return
	elif not _tick(r,"zone_left",dt):
		t.cooldown = p.wait_only_reload_sec
		r.clear()
		return
	var angle: float = 2.0*(p.watch_sec-r.zone_left)
	r.fly = r.zone_point + Vector2.from_angle(angle)*48.0
	r.heading = angle+PI*0.5
	var en := _arrival(w,r,p.radius_u)
	if not en.is_empty():
		r.chase_uid = en.id
		r.commit_left = p.commit_sec
		r.start = r.fly
		r.erase("last")


# Post actions are bound to an existing live building core and its firing event.
# Facility actors on wheels, nearby roofs and ordinary garrisons are ineligible.
static func _post(w,idx: int) -> Dictionary:
	if idx>=0 and idx<w.structures.parts.size():
		var b: Dictionary = w.structures.parts[idx]
		if b.hp>0 and b.core and w.structures.sites[b.site].kind=="post":
			return b
	return {}


static func post_fired(w,idx: int,shot_id: int) -> void:
	var b := _post(w,idx)
	if b.is_empty() or not w.is_visible(b.pos): return
	# A waiting craft reserves a patrol area, not the eventual target. A more
	# distant post firing first can claim it; an existing dive is never displaced.
	var waiting := {}
	var best := INF
	for c in w.player.cars:
		if c.hp<=0: continue
		for t in c.get("turrets",[]):
			if t.get("effect","")!="arm_xf8" or not t.get("rail",{}).has("post_uid"): continue
			var r: Dictionary = t.rail
			var assigned: bool = int(r.post_uid)==idx
			if not r.has("watch_left"):
				if assigned: return
				continue
			var d := _origin(c,t).distance_to(b.pos)
			if d>t.params.lock_range_u: continue
			if assigned: d = -1.0
			if d < best:
				best = d
				waiting = t
	if waiting.is_empty(): return
	var r: Dictionary = waiting.rail
	r.post_uid = idx
	r.erase("watch_left")
	r.commit_left = waiting.params.commit_sec
	r.start = r.fly
	r.source_round = shot_id
	r.heading = r.fly.angle_to_point(b.pos)


static func _counter(w,t: Dictionary,origin: Vector2,dt: float) -> void:
	var r: Dictionary = t.rail
	if not r.has("post_uid"):
		if t.cooldown>0: return
		if _tick(r,"scan",dt): return
		var best := float(t.range)
		for post in w.garrisons._posts:
			var b: Dictionary = post.core
			if b.hp <= 0 or origin.distance_to(b.pos)>best: continue
			if not w.is_visible(b.pos) or _claim(w,"post_uid",b.id,t): continue
			best = origin.distance_to(b.pos)
			r.post_uid = b.id
			r.watch_left = t.params.watch_sec
			r.fly = origin
			r.start = origin
		if not r.has("post_uid"):
			r.scan = 0.15
			return
		w.combat_stats.player_shots += 1
		return
	var core := _post(w,int(r.post_uid))
	if not core.is_empty():
		if r.has("commit_left"):
			if _tick(r,"commit_left",dt):
				r.fly = r.start.lerp(core.pos,1.0-r.commit_left/t.params.commit_sec)
				return
			t.world_angle = r.heading
			w._impact(_payload(t,core.pos),core.pos,"building","ground",int(core.id))
		elif _tick(r,"watch_left",dt):
			var angle: float = 2.8*(t.params.watch_sec-r.watch_left)
			r.fly = r.start.lerp(core.pos,minf(0.7,angle*0.5))+Vector2.from_angle(angle)*42.0
			r.heading = angle+PI*0.5
			return
	r.clear()
	t.cooldown = t.reload_sec
