extends RefCounted

# New carriage guns use the world's shot, armour and reward pipelines. Per-mount
# state lives on the mount; a group only shares contact and credit bookkeeping.
const Traverse := preload("res://sim/mission/turret_traverse.gd")
const AUTO := ["arm_qc2", "arm_qy2", "arm_qd4", "arm_pf2"]
const MANUAL := ["arm_pt9", "arm_pc3", "arm_ph2", "arm_ps6", "arm_tl3", "arm_hj4",
	"arm_pm8", "arm_pz7", "arm_pj6", "arm_qz5", "arm_pd2", "arm_zd7"]
const EPS := 0.000001


static func _state(obj: Dictionary) -> Dictionary:
	if not obj.has("rg"):
		obj.rg = {}
	return obj.rg


# Haijin reverses the rail tape after both handoffs. The new leading cab
# then reads rear_cab=false even if the old cab was also the leading one.
static func _cab_key(w) -> int:
	return int(w.player.rear_cab) + 2*int(w.combat_stats.get("dispatch",{}).get("turned",false))


# This is called immediately after advancing along the tape, before coupling,
# scripted stops, transfers of cargo or collision handling can change the speed.
static func drive(w, previous: float, du: float, blocked: bool) -> void:
	for c: Dictionary in w.player.cars:
		if c.hp <= 0.0: continue
		for t: Dictionary in c.turrets:
			if t.get("effect","") not in ["arm_pf2", "arm_zd7"]: continue
			var s := _state(t)
			var cab := _cab_key(w)
			var changed: bool = s.get("cab",cab) != cab
			s.cab = cab
			var speed: float = w.player.speed_kmh
			if t.effect == "arm_pf2":
				if changed:
					s.leg = 0.0
					s.leg_sign = 0.0
					s.reversal_left = 0.0
				if blocked or absf(speed) <= t.params.minimum_motion_kmh or du * speed <= 0.0:
					continue
				if s.get("leg_sign",0.0) != signf(speed):
					s.reversal_left = t.params.time_after_reverse_sec if s.get("leg",0.0) >= t.params.travel_u else 0.0
					s.leg_sign = signf(speed)
					s.leg = 0.0
				s.leg = s.get("leg",0.0) + absf(du)
				continue
			var initial := absf(previous)
			var loss := initial-absf(speed)
			var loco: Dictionary = w.player.find_loco()
			var applied: bool = loco.get("brake_effort",0.0)>0.0 or loco.get("brake_build",0.0)>0.0
			# Pressure resets to zero on the final braking tick. A forced standstill
			# without an active service interval must never earn a charge.
			var final_tick := is_zero_approx(speed) and s.has("service_start")
			if changed or blocked or w.coasting or w.emergency_braking or loss <= 0.0 or not (applied or final_tick):
				s.erase("service_start")
				s.awarded = false
				continue
			if not s.has("service_start"):
				s.service_start = initial
			if not s.get("awarded",false) and s.service_start - absf(speed) >= t.params.speed_loss_kmh - EPS:
				s.stored_round = true
				s.awarded = true
			if is_zero_approx(speed):
				s.erase("service_start")
				s.awarded = false


static func before_step(w, dt: float) -> void:
	var train: Dictionary = w.combat_stats.get("rg",{})
	if train.has("priority_uid") and train.priority_until <= w.sim_time:
		train.erase("priority_uid")
	if train.has("batches"):
		for group in train.batches.keys():
			if train.batches[group].expires <= w.sim_time:
				train.batches.erase(group)
	# Resolve feeders first, independent of installation order. Multipliers change
	# only the remaining reload; neither a burst spacing nor a flight is shortened.
	for c: Dictionary in w.player.cars:
		if c.hp <= 0.0: continue
		var factor := 1.0
		for t: Dictionary in c.turrets:
			if t.get("effect","") != "arm_qd4": continue
			var o: Vector2 = c.pos + Vector2.from_angle(c.angle)*float(t.longitudinal_offset)
			var s := _state(t)
			s.quiet_elapsed = s.get("quiet_elapsed",0.0)+dt
			_auto(w,c,t,o,dt)
			if s.quiet_elapsed + EPS >= t.params.idle_sec:
				factor = t.params.progress_factor
		for t: Dictionary in c.turrets:
			if t.control != "manual" or t.burst_left > 0: continue
			if t.get("effect","") == "arm_pc3":
				var s := _state(t)
				var cfg: Dictionary = t.params
				if not s.has("charges"):
					s.charges = int(cfg.initial_charges)
					s.progress = 0.0
				if s.charges < cfg.capacity:
					s.progress += dt*factor
					if s.progress + EPS >= cfg.refill_sec:
						s.charges += 1
						s.progress = maxf(0.0,s.progress-cfg.refill_sec) if s.charges < cfg.capacity else 0.0
				t.cooldown = 0.0 if s.charges > 0 else cfg.refill_sec-s.progress
			elif factor > 1.0:
				t.cooldown = maxf(0.0,t.cooldown-dt*(factor-1.0))


static func locked(t: Dictionary) -> bool:
	return t.get("rail_kind","") == "cannon" and (t.burst_left>0 or t.effect in ["arm_pm8","arm_tl3"])


static func step(w,c: Dictionary,t: Dictionary,origin: Vector2,dt: float) -> bool:
	if t.effect in MANUAL:
		_manual(w,c,t,origin,dt)
	elif t.effect in AUTO:
		if t.effect != "arm_qd4":
			_auto(w,c,t,origin,dt)
	else:
		return false
	return true


static func _target(w, uid: String, origin: Vector2, reach: float) -> Dictionary:
	if uid == "": return {}
	for en: Dictionary in w.active_enemies:
		if en.id == uid and en.alive and en.domain == "ground" and origin.distance_squared_to(en.pos) <= reach*reach and w.is_visible(en.pos):
			return en
	return {}


static func priority(w,origin: Vector2,reach: float) -> Dictionary:
	var train: Dictionary = w.combat_stats.get("rg",{})
	if not train.has("priority_uid") or train.priority_until <= w.sim_time:
		return {}
	return _target(w,train.priority_uid,origin,reach)


static func attacked(w, car: Dictionary, p: Dictionary) -> void:
	var uid: String = p.get("actor_id","")
	if p.side != "enemy" or uid == "": return
	var i: int = w.player.cars.find(car)
	if i<0: return
	for j in [i-1,i+1]:
		if j<0 or j>=w.player.cars.size(): continue
		var c: Dictionary = w.player.cars[j]
		if c.hp<=0: continue
		for t: Dictionary in c.turrets:
			if t.get("effect","") != "arm_qy2": continue
			var origin: Vector2 = c.pos + Vector2.from_angle(c.angle)*float(t.longitudinal_offset)
			if not _target(w,uid,origin,t.range).is_empty():
				var s := _state(t)
				s.revenge_left = t.params.retarget_sec
				s.attacker_uid = uid


static func _side(c: Dictionary, origin: Vector2, pos: Vector2) -> int:
	return -1 if Vector2.from_angle(c.angle).cross(pos-origin) <= 0.001 else 1


static func _nearest(w,c: Dictionary,t: Dictionary,origin: Vector2,side := 0, ahead := false) -> Dictionary:
	var lead: Dictionary = {}
	var axis := Vector2.ZERO
	if ahead:
		var forward: bool = t.rg.leg_sign>0
		lead = w.player.cars[0 if forward else -1]
		axis = Vector2.from_angle(lead.angle)*float(t.rg.leg_sign)*(-1.0 if lead.get("faces_back",false) else 1.0)
	var best := {}
	var score := INF
	for en: Dictionary in w.active_enemies:
		if not en.alive or en.domain == "air": continue
		if en.domain != "ground" and (t.effect in ["arm_qy2","arm_qc2"] or ahead): continue
		var d := origin.distance_squared_to(en.pos)
		if d > t.range*t.range or not w.is_visible(en.pos): continue
		if side != 0 and _side(c,origin,en.pos) != side: continue
		if ahead:
			d = axis.dot(en.pos-lead.pos)
			if d <= 0.0: continue
		if d < score:
			score = d
			best = en
	return best


static func _pair(w,c: Dictionary,t: Dictionary,origin: Vector2,dt: float,focus: Dictionary) -> void:
	var s := _state(t)
	for side in [-1,1]:
		var tag := "left" if side < 0 else "right"
		var target := focus
		if target.is_empty() or _side(c,origin,target.pos) != side:
			target = _nearest(w,c,t,origin,side)
		var dir: Vector2 = target.pos-origin if not target.is_empty() else Vector2.ZERO
		var mount := {"world_angle":s.get(tag+"_angle",c.angle),"traverse":t.traverse,
			"hull_angle":s.get("hull",c.angle),"turn_speed":s.get(tag+"_speed",0.0)}
		var aligned := Traverse.step(mount,c.angle,dir,dt)
		s[tag+"_angle"] = mount.world_angle
		s[tag+"_speed"] = mount.turn_speed
		s[tag+"_target"] = target.get("id","")
		s[tag+"_reload"] = maxf(0.0,s.get(tag+"_reload",0.0)-dt)
		if aligned and s[tag+"_reload"] <= EPS:
			s[tag+"_reload"] = t.reload_sec
			t.world_angle = mount.world_angle
			_launch(w,c,t,origin,t.world_angle,0 if side < 0 else 1)
	s.hull = c.angle
	t.cooldown = minf(s.left_reload,s.right_reload)


static func _auto(w,c: Dictionary,t: Dictionary,origin: Vector2,dt: float) -> void:
	var target := priority(w,origin,t.range)
	if t.effect == "arm_qc2":
		_pair(w,c,t,origin,dt,target)
		return
	var s := _state(t)
	t.cooldown = maxf(0.0,t.cooldown-dt)
	var charged := false
	if t.effect == "arm_qy2" and s.has("attacker_uid"):
		s.revenge_left -= dt
		var attacker := _target(w,s.attacker_uid,origin,t.range)
		if s.revenge_left <= EPS or attacker.is_empty():
			s.erase("attacker_uid")
			s.revenge_left = 0.0
		elif target.is_empty():
			target = attacker
	if t.effect == "arm_pf2":
		s.reversal_left = maxf(0.0,s.get("reversal_left",0.0)-dt)
		if t.burst_left > 0:
			target = _target(w,s.burst_target_uid,origin,t.range)
			if target.is_empty():
				t.burst_left = 0
				s.burst_delay = 0.0
		elif s.reversal_left>EPS:
			var first := _nearest(w,c,t,origin,0,true)
			if not first.is_empty() and (target.is_empty() or first.id == target.id):
				target = first
				charged = true
	if target.is_empty():
		target = _nearest(w,c,t,origin)
	t.tracking_id = target.get("id","")
	var aim: Vector2 = target.pos-origin if not target.is_empty() else Vector2.ZERO
	var aligned := Traverse.step(t,c.angle,aim,dt)
	if t.burst_left > 0:
		s.burst_delay = maxf(0.0,s.burst_delay-dt)
		if not aligned or s.burst_delay>EPS: return
		t.burst_left -= 1
	else:
		if not aligned or t.cooldown>EPS: return
		t.cooldown = t.reload_sec
		if charged:
			s.burst_target_uid = target.id
			s.reversal_left = 0.0
			t.burst_left = int(t.params.charged_count)-1
	if t.burst_left > 0: s.burst_delay = t.burst_interval
	if t.effect == "arm_qd4": s.quiet_elapsed = 0.0
	_launch(w,c,t,origin,t.world_angle)


# Fire direction can differ from the primary sight (opposite sponson, mirror
# barrel, canister, delayed follow-up). Reuse the real mount for crew state.
static func _launch(w,c: Dictionary,t: Dictionary,origin: Vector2,angle: float,barrel := -1) -> Dictionary:
	var old_angle: float = t.world_angle
	t.world_angle = angle
	if barrel >= 0: t.round_index = barrel
	w._spawn_projectile(origin,origin+Vector2.from_angle(angle)*float(t.range),
		"player" if t.control=="manual" else "ally",t,c.instance_id)
	t.world_angle = old_angle
	var p: Dictionary = w.projectiles.back()
	p.rg_ground = true
	p.rg_host = c.instance_id
	p.rg_slot = t.slot_index
	p.remaining = maxf(0.0,t.range-origin.distance_to(p.pos))
	if t.control == "manual" and t.rg.has("group"):
		p.rg_group = t.rg.group
	return p


static func _new_group(w, s: Dictionary) -> void:
	var train := _state(w.combat_stats)
	if not train.has("batches"): train.batches = {}
	train.group_serial = int(train.get("group_serial",0))+1
	s.group = str(train.group_serial)
	train.batches[s.group] = {"expires":w.sim_time+4.0,"hits":{},"credited":false}


static func _aligned(w,c: Dictionary,t: Dictionary,origin: Vector2,aim: Vector2,dt: float) -> bool:
	if t.effect != "arm_pd2":
		return Traverse.step(t,c.angle,aim,dt)
	var s: Dictionary = t.rg
	var cab := _cab_key(w)
	var reset: bool = s.get("cab",cab)!=cab or origin.distance_to(s.get("last_pos",origin)) > 64.0
	s.cab = cab
	s.last_pos = origin
	if reset:
		t.hull_angle = c.angle
		t.turn_speed = 0.0
	var hull_step := angle_difference(t.get("hull_angle",c.angle),c.angle)
	var limit := deg_to_rad(t.params.compensation_cap_deg_per_sec)*dt
	var compensation := clampf(hull_step,-limit,limit)
	var drive: Vector2 = t.traverse
	var budget := maxf(0.0,deg_to_rad(t.params.max_target_traverse_deg_per_sec)-absf(compensation)/dt)
	t.traverse = Vector2(budget,drive.y)
	t.turn_speed = clampf(t.turn_speed,-budget,budget)
	t.world_angle -= compensation
	var aligned := Traverse.step(t,c.angle,aim,dt)
	t.traverse = drive
	return aligned


static func _manual(w,c: Dictionary,t: Dictionary,origin: Vector2,dt: float) -> void:
	var s := _state(t)
	var cfg: Dictionary = t.params
	if t.effect != "arm_pc3": t.cooldown = maxf(0.0,t.cooldown-dt)
	if t.effect == "arm_tl3":
		if absf(w.player.speed_kmh)>cfg.stationary_speed_max_kmh:
			s.deployed_time = 0.0
			t.erase("volley_aim")
			t.stagger_delay = 0.0
		else:
			s.deployed_time = minf(cfg.deploy_sec,s.get("deployed_time",0.0)+dt)
	if t.effect == "arm_pj6" and s.has("follow_left"):
		s.follow_left -= dt
		if s.follow_left<=EPS:
			s.erase("follow_left")
			var follow := _launch(w,c,t,origin,s.first_heading,1)
			follow.rg_follow = true
			follow.g15_manual = false
	var pending := t.has("volley_aim")
	var dir := Vector2.ZERO
	if pending or w._has_aim: dir = t.get("volley_aim",w.aim_world)-origin
	var length := dir.length()
	if pending and (length < float(cfg.get("minimum_u",0)) or length > float(t.range)+EPS) and t.burst_left==0:
		t.erase("volley_aim")
		t.stagger_delay = 0.0
		pending = false
	if pending and dir.is_zero_approx(): dir = Vector2.from_angle(t.world_angle)
	var aligned := _aligned(w,c,t,origin,dir,dt)
	if t.effect == "arm_ph2":
		s.mirror_angle = wrapf(2.0*c.angle-t.world_angle,-PI,PI)
	if not pending: return
	if t.effect == "arm_tl3" and s.deployed_time+EPS<cfg.deploy_sec: return
	if t.burst_left>0:
		t.stagger_delay = maxf(0.0,t.stagger_delay-dt)
		if t.stagger_delay<=EPS: _burst(w,c,t,origin)
		return
	if not aligned or t.cooldown>EPS: return
	t.stagger_delay = maxf(0.0,t.stagger_delay-dt)
	if t.stagger_delay>EPS: return
	t.cooldown = t.reload_sec
	if t.effect in ["arm_pc3","arm_ph2","arm_ps6","arm_hj4","arm_pt9","arm_zd7","arm_pj6"]:
		_new_group(w,s)
	match t.effect:
		"arm_pc3", "arm_zd7":
			if t.effect == "arm_pc3":
				t.burst_left = s.charges
				s.charges = 0
				s.progress = 0.0
			else:
				t.burst_left = int(cfg.charged_count if s.get("stored_round",false) else cfg.normal_count)
				s.stored_round = false
			_burst(w,c,t,origin)
			return
		"arm_ph2":
			_launch(w,c,t,origin,t.world_angle,0)
			if absf(angle_difference(t.world_angle,s.mirror_angle))+EPS >= deg_to_rad(cfg.angle_floor_deg):
				_launch(w,c,t,origin,s.mirror_angle,1)
		"arm_ps6":
			if length <= cfg.range_switch_u:
				# Fire the centre first for opening bonuses. The world steps shots
				# backwards, so place it last for tie-breaking direct-hit credit.
				var old_damage: float = t.damage
				var old_ap: float = t.armor_pierce
				var old_range: float = t.range
				t.damage = cfg.near.damage
				t.armor_pierce = cfg.near.armor_pierce
				t.range = cfg.near.range_u
				var first: int = w.projectiles.size()
				for index in [2,1,3,0,4]:
					var p := _launch(w,c,t,origin,t.world_angle+deg_to_rad(cfg.near.offsets_deg[index]))
					p.rg_cap = int(cfg.near.max_hits_per_actor)
				for k in 2:
					var pellet: Dictionary = w.projectiles[first+k]
					w.projectiles[first+k] = w.projectiles[first+4-k]
					w.projectiles[first+4-k] = pellet
				t.damage = old_damage
				t.armor_pierce = old_ap
				t.range = old_range
			else:
				_launch(w,c,t,origin,t.world_angle)
		"arm_hj4":
			var axis := Vector2.from_angle(c.angle)
			for i in cfg.impact_offsets_u.size():
				var point: Vector2 = t.volley_aim + axis*float(cfg.impact_offsets_u[i])
				_arc(w,c,t,origin,point,cfg.first_impact_sec+i*cfg.spacing_sec,i)
		"arm_pm8":
			_arc(w,c,t,origin,t.volley_aim,cfg.flight_sec,0)
		"arm_tl3":
			var p := _launch(w,c,t,origin,t.world_angle)
			p.remaining = maxf(0.0,length-origin.distance_to(p.pos))
			p.rg_min = cfg.minimum_u-origin.distance_to(p.pos)
		"arm_pj6":
			var p := _launch(w,c,t,origin,t.world_angle,0)
			s.first = p.shot_id
			s.first_heading = p.angle
		_:
			_launch(w,c,t,origin,t.world_angle)
	t.erase("volley_aim")


static func _burst(w,c: Dictionary,t: Dictionary,origin: Vector2) -> void:
	t.burst_left -= 1
	_launch(w,c,t,origin,t.world_angle)
	if t.burst_left>0:
		t.stagger_delay = t.burst_interval
	else:
		if t.effect == "arm_pc3": t.cooldown = t.reload_sec
		t.erase("volley_aim")


static func _arc(w,c: Dictionary,t: Dictionary,origin: Vector2,point: Vector2,flight: float,index: int) -> void:
	var p := _launch(w,c,t,origin,origin.angle_to_point(point),index)
	p.rg_land = point
	p.rg_left = flight
	p.rg_flight = flight


static func direct_credit(w,p: Dictionary) -> bool:
	if p.get("rg_follow",false): return false
	if not p.has("rg_group"): return true
	var batch: Dictionary = w.combat_stats.rg.batches.get(p.rg_group,{})
	if batch.get("credited",false):
		p.g15_manual = false
		return false
	batch.credited = true
	return true


static func _allowed(w,p: Dictionary,uid: String) -> bool:
	if not p.has("rg_cap") and p.effect!="arm_ph2": return true
	var seen: Dictionary = w.combat_stats.rg.batches[p.rg_group].hits
	if seen.get(uid,0) >= p.get("rg_cap",1): return false
	seen[uid] = seen.get(uid,0)+1
	return true


static func _building(w,p: Dictionary,at: Vector2,id: int) -> void:
	if p.has("rg_through") or not _allowed(w,p,"b:"+str(id)): return
	var part: Dictionary = w.structures.parts[id]
	w._impact(p,at,"building","ground",id)
	if p.splash_radius>0.0:
		w._apply_player_hit(at,p,{})
	if p.effect=="arm_pz7" and part.core and part.hp>0.0 and w.structures.sites[part.site].kind=="post":
		var train := _state(w.combat_stats)
		if not train.has("post_lock"): train.post_lock = {}
		if train.post_lock.get(id,0.0)>w.sim_time+EPS: return
		var cfg: Dictionary = w.bundle.turrets[p.catalog_id].params
		var delays: Dictionary = w.garrisons.post_cooldowns
		delays[id] = maxf(w.sim_time,delays.get(id,0.0)) + cfg.delay_sec
		train.post_lock[id] = w.sim_time+cfg.shared_refractory_sec
	if p.effect=="arm_pj6" and part.site>=0 and part.hp<=0 and not p.get("rg_follow",false):
		var car: Dictionary = w.player.get_car_by_instance(p.rg_host)
		if car.is_empty() or car.hp<=0: return
		for t: Dictionary in car.turrets:
			if t.slot_index == p.rg_slot and t.effect==p.effect and t.get("rg",{}).get("first",-1)==p.shot_id:
				t.rg.follow_left = t.params.second_delay_after_destroy_sec
				t.rg.erase("first")
				break


static func _first(w,p: Dictionary,a: Vector2,b: Vector2) -> Dictionary:
	var best := {}
	var nearest := INF
	for en: Dictionary in w.active_enemies:
		if not en.alive or en.domain=="air" or en.id==p.get("rg_through",""): continue
		if p.effect in ["arm_qc2","arm_qy2"] and en.domain!="ground": continue
		if not w._segment_hits_circle(a,b,en.pos,en.radius): continue
		var where: Vector2 = w._entry(a,b,en.pos,en.radius)
		var score := where.distance_squared_to(a)
		if score < nearest:
			nearest = score
			best = en
	return best


static func _explosion(w,p: Dictionary,at: Vector2) -> void:
	var house: int = w.structures.trace(at,at)
	if house>=0:
		_building(w,p,at,house)
		return
	var direct := _first(w,p,at,at)
	w._impact(p,at,"ground" if direct.is_empty() else "enemy")
	w._apply_player_hit(at,p,direct)


# Only rg_ground shots enter here. True retires a shot, false keeps it in flight.
static func projectile(w,p: Dictionary,dt: float) -> bool:
	if p.has("rg_land"):
		p.rg_left = maxf(0.0,p.rg_left-dt)
		p.pos = Vector2(p.launch).lerp(p.rg_land,1.0-p.rg_left/p.rg_flight)
		if p.rg_left>EPS: return false
		_explosion(w,p,p.rg_land)
		return true
	var distance := minf(p.remaining,p.speed*dt)
	var start: Vector2 = p.pos
	var stop := start+Vector2.from_angle(p.angle)*distance
	p.remaining -= distance
	p.pos = stop
	if p.get("rg_min",0.0)>0.0:
		var skip := minf(p.rg_min,distance)
		start = start.move_toward(stop,skip)
		p.rg_min -= skip
		if p.rg_min > EPS: return false
	for _contact in 2:
		var en := _first(w,p,start,stop)
		var where: Vector2 = stop if en.is_empty() else w._entry(start,stop,en.pos,en.radius)
		var house: int = w.structures.trace(start,where)
		if house>=0:
			_building(w,p,where,house)
			return true
		if en.is_empty(): break
		if p.has("rg_through") and en.domain!="ground": return true
		if not _allowed(w,p,"e:"+str(en.id)): return true
		w._impact(p,where,"enemy",en.domain)
		w._apply_player_hit(where,p,en)
		if p.effect=="arm_qz5" and en.domain=="ground":
			var train := _state(w.combat_stats)
			train.priority_uid = en.id if en.alive else ""
			train.priority_until = w.sim_time+w.bundle.turrets[p.catalog_id].params.focus_sec
		if p.effect!="arm_pt9" or en.domain!="ground" or p.has("rg_through"): return true
		p.rg_through = en.id
		p.damage *= w.bundle.turrets[p.catalog_id].params.damage_factors[1]
		start = where
	if p.remaining>EPS: return false
	if p.effect=="arm_tl3":
		_explosion(w,p,stop)
	else:
		w._impact(p,stop,"ground")
	return true
