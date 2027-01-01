extends RefCounted
## The train is immutable between departures. The actual mission cars stay outside it.
const MU := preload("res://sim/train/mu.gd")
const LIMIT_HP := 240.0

static func prepare(bundle:Dictionary, groups:Array, q:Dictionary) -> void:
	var spec:Dictionary=bundle.locos.loco_frog.duplicate(true)
	var top := INF
	var names := PackedStringArray()
	for g in groups:
		var u := MU.unit(g.train)
		top=minf(top,u.vmax)
		names.append(u.name)
	spec.max_speed_kmh=top
	spec.name=" ＋ ".join(names)
	spec.trait="mu"
	spec.max_traction_weight=q.max_traction_weight
	spec.builtin_turret_id=null
	bundle.locos.loco_frog=spec
	var level:Dictionary=bundle.level
	q.train_length=730.0*groups.size()-10.0
	for mc in level.get("mandatory_start_cars",[]):
		var wagon:Dictionary=bundle.wagons[mc.wagon_id]
		q.train_length+=10.0+float(wagon.length)
	if level.id=="level_02_salt":
		# Keep the original two-set siding identical for old occupied tapes.
		if groups.size()>=2:
			var length:=480.0+730.0*(groups.size()-2)
			_add_lead(level,"A","A0","A0-A",Vector2.LEFT,length)
	else:
		q.head_s=minf(q.train_length+40.0, float(level.player_spawn.get("max_head_s",q.head_s))) if not level.get("grand",false) else q.train_length+40.0
		approach(level,q)

# Add a private lead *behind* the original origin. No coordinates, distances,
# tasks or switch identities from the authored level move.
static func _add_lead(level:Dictionary, origin:String, node_id:String, edge_id:String, back:Vector2, length:float) -> void:
	for nd in level.nodes:
		if nd.id!=origin: continue
		nd.type="pass"
		var start:=Vector2(nd.pos[0],nd.pos[1])
		var rear:=start+back*length
		var mid:=(start+rear)*0.5
		level.nodes.append({"id":node_id,"pos":[rear.x,rear.y],"type":"end","label":"联运引线"})
		level.edges=level.edges.duplicate()
		level.edges.append({"id":edge_id,"from":node_id,"to":origin,"points":[[rear.x,rear.y],[mid.x,mid.y],nd.pos]})
		return

static func approach(level:Dictionary,q:Dictionary) -> void:
	var spawn:Dictionary=level.player_spawn
	var reverse:bool=spawn.get("dir",1)<0
	for edge in level.edges:
		if edge.id!=spawn.edge_id: continue
		var points:=SimTrackGraph.sample_catmull_rom(edge.points)
		if reverse: points.reverse()
		var span:=0.0
		var back:=Vector2.ZERO
		for i in range(1,points.size()):
			span+=points[i-1].distance_to(points[i])
			if back==Vector2.ZERO: back=points[i].direction_to(points[0])
		var editor:bool=level.id=="editor"
		# Editor tasks accept any occupied bumper within 120 u. The longest
		# engine extends 81 u ahead of its centre. A very short first track
		# therefore starts the train on the approach, not inside the next stop.
		q.head_s=minf(minf(q.head_s,350.0),span-240.0) if editor else minf(q.head_s,span-180.0)
		var length:=float(q.train_length)-float(q.head_s)+40.0
		if length<=0.0: return
		var node_id:="_mu_lead"
		while level.nodes.any(func(n): return n.id==node_id): node_id+="_"
		var edge_id:=node_id+"_track"
		while level.edges.any(func(e): return e.id==edge_id): edge_id+="_"
		if back==Vector2.ZERO: back=Vector2.LEFT
		_add_lead(level,edge.to if reverse else edge.from,node_id,edge_id,back,length)
		if q.head_s<0.0:
			q.head_s+=length
			spawn.edge_id=edge_id
			spawn.dir=1
		spawn.head_s=q.head_s
		return

static func caption(c:Dictionary) -> String:
	return "%s%02d %s"%[MU.GROUPS[int(c.mu_group)],int(c.mu_index)+1,MU.unit(c.mu_series).name]

static func cars(s,groups:Array,q:Dictionary) -> Array[Dictionary]:
	var result:Array[Dictionary]=[]
	var priced := 0
	s.combat_stats.mu_limit=q.max_traction_weight
	s.combat_stats.mu_repair_left=[]
	for k in groups.size(): s.combat_stats.mu_repair_left.append(LIMIT_HP)
	s.combat_stats.mu_repair_target=-1
	for k in groups.size():
		var g:Dictionary=groups[k]
		for j in 6:
			var first := k==0 and j==0
			var last := k==groups.size()-1 and j==5
			var c:Dictionary
			if first or last:
				c=s._make_loco_instance("loco_frog")
				if last: c.instance_id="loco_rear"
				c.faces_back=last
				c.turrets.clear()
			else:
				c=s._make_wagon_instance("wagon_1slot","mu_%s%02d"%[MU.GROUPS[k],j+1],[])
			c.mu_group=k
			c.mu_index=j
			c.mu_series=g.train
			c.mu_reverse=false
			c.mu_pods=[]
			c.mu_armor=0.0
			c.mu_shield=0.0
			c.name=caption(c)
			var end_car := j==0 or j==5
			c.length=118.0 if end_car else 116.0
			c.coupler_gap=10.0 if j==5 else 4.0
			c.max_hp=180.0 if end_car else 150.0
			c.hp=c.max_hp
			c.weight=0.0
			for p in range(3*j,3*j+3):
				var m := MU.at(g,p)
				if m.is_empty() or int(m.p)!=p: continue
				var x := MU.item(m.id)
				if x.gun:
					var offset := (1.0-p%3-(float(x.size)-1.0)*0.5)*(28.0 if end_car else 34.0)
					offset+= -10.0 if j==0 else (10.0 if j==5 else 0.0)
					var gun:Dictionary=s._make_turret("turret_"+m.id,p%3,-offset if last else offset)
					c.turrets.append(gun)
				else:
					var pod := {"id":m.id,"p":p}
					c.weight+=float(x.weight)
					c.mu_armor=maxf(c.mu_armor,x.get("armor",0))
					c.mu_shield=maxf(c.mu_shield,x.get("shield",0))
					if x.reward>0:
						# Cumulative integer allocation fixes the denominator even if the cargo is lost.
						var before := floori(float(q.insured)*priced/q.face)
						priced+=int(x.reward)
						pod.cover=floori(float(q.insured)*priced/q.face)-before
						pod.condition=1.0
					c.mu_pods.append(pod)
			result.append(c)
	return result

static func turn(s) -> void:
	var cars:Array=s.player.cars
	# Cars are already reversed. A gap belongs to the original pair, not its former first car.
	for i in cars.size():
		var c:Dictionary=cars[i]
		c.coupler_gap=cars[i+1].coupler_gap if i+1<cars.size() else 10.0
		if c.has("mu_group"):
			c.mu_reverse=not c.mu_reverse
			if c.kind!="loco":
				for gun in c.turrets: gun.longitudinal_offset*=-1.0

static func refresh(s) -> void:
	var repair := 0
	for c in s.player.cars:
		if not c.has("mu_group"): continue
		if c.kind=="loco":
			var unit := MU.unit(c.mu_series)
			c.mass_t=unit.mass
			c.power_kw=unit.kw
			c.propulsion="electric" if unit.oil==0 else ("dual" if unit.elec>0 else "diesel")
			c.nominal_limit=s.combat_stats.mu_limit
			c.max_traction_weight=c.nominal_limit
		if c.hp<=0: continue
		for p in c.mu_pods:
			if p.id=="w_repair": repair+=1
			var x := MU.item(p.id)
			if x.role=="special" and p.id!="w_recovery":
				s._special[String(p.id).trim_prefix("w_")]=x.power
	if repair>0: s._special.mu_rate=[0.0,8.0,12.0,14.0][mini(repair,3)]

static func damage(s,c:Dictionary) -> void:
	for pod in c.mu_pods:
		if pod.has("cover"): pod.condition=minf(pod.condition,c.hp/c.max_hp)
	if c.hp<=0:
		for t in c.turrets:
			t.erase("volley_aim")
			t.burst_left=0
			t.stagger_delay=0.0
		s._refresh_equipment()
		return
	if c.hp>=c.max_hp*0.5 or (not c.mu_motor and c.kind!="loco"): return
	var key := "mu_rescue_%d"%c.mu_group
	if s.combat_stats.get(key,false): return
	for other in s.player.cars:
		if other.get("mu_group",-1)!=c.mu_group or other.hp<=0: continue
		for p in other.mu_pods:
			if p.id=="w_recovery":
				var amount := minf(60.0,c.max_hp-c.hp)
				s.combat_stats[key]=true
				c.hp+=amount
				s._emit("EMERGENCY_REPAIR",{"amount":amount})
				return

static func targets(s,group:int) -> Array:
	var choices := [[],[],[],[]]
	var tail_group := 0
	for car in s.player.cars:
		if car.has("mu_group"): tail_group=car.mu_group
	for car in s.player.cars:
		if car.hp<=0 or car.hp>=car.max_hp: continue
		if not car.has("mu_group"):
			if group<0 or tail_group==group:
				choices[0].append(car)
		elif group<0 or car.mu_group==group:
			choices[1 if car.kind=="loco" else (2 if car.mu_motor else 3)].append(car)
	return choices[0]+choices[1]+choices[2]+choices[3]

static func heal(s,group:int,amount:float) -> float:
	var remaining := amount
	for c in targets(s,group):
		var add := minf(remaining,c.max_hp-c.hp)
		c.hp+=add
		remaining-=add
		if remaining<=0: break
	return amount-remaining

static func quote_cargo(s,receipt:Dictionary) -> void:
	for c in s.player.cars:
		for pod in c.get("mu_pods",[]):
			if not pod.has("cover"): continue
			var x := MU.item(pod.id)
			var ratio := float(pod.condition)
			var intact := ratio>=1
			var status := "destroyed" if c.hp<=0 else ("intact" if intact else "damaged")
			var paid := 0
			if c.hp>0:
				paid=int(pod.cover) if x.role=="freight" else floori(pod.cover*ratio)
				receipt[x.role+"_count"]+=1
				receipt[x.role+"_reward"]+=paid
			elif x.role=="bounty": receipt.bounty_lost+=1
			receipt.orders.append({"instance_id":c.instance_id,"catalog_id":"wagon_"+String(pod.id).trim_prefix("w_"),
				"name":x.name,"role":x.role,"status":status,"hp":ratio*c.max_hp,"max_hp":c.max_hp,
				"reward":pod.cover,"payout":paid,"mu_basis":paid})

static func cap_awards(receipt:Dictionary) -> void:
	var remaining := 600
	var freight_extra := 0
	var bounty_extra := 0
	for row in receipt.orders:
		var bonus := maxi(0,row.payout-int(row.mu_basis))
		var excess := maxi(0,bonus-remaining)
		row.payout-=excess
		receipt[row.role+"_reward"]-=excess
		remaining-=bonus-excess
		if row.role=="freight": freight_extra+=bonus-excess
		else: bounty_extra+=bonus-excess
	if receipt.has("full_bonus"): receipt.full_bonus=freight_extra
	var awards:Dictionary=receipt.get("contract_awards",{})
	for id in awards.keys():
		awards[id]=mini(awards[id],bounty_extra)
		bounty_extra-=awards[id]
		if awards[id]==0: awards.erase(id)
	if receipt.has("crew_recovery"): receipt.crew_recovery=bounty_extra


# Old trains have neither a distributed supply nor a multiple-unit manifest.
static func valid_snapshot(snap:Dictionary) -> bool:
	var stats = snap.get("combat_stats")
	if not stats is Dictionary or not stats.get("dispatch",{}) is Dictionary: return false
	var fleet = stats.get("dispatch",{}).get("fleet",{})
	if not fleet is Dictionary: return false
	if not fleet.has("mu"):
		if stats.has("mu_power"): return false
		for car in snap.get("player",{}).get("cars",[]):
			if car is Dictionary and car.has("mu_group"): return false
		return true
	if not stats.has_all(["mu_limit","mu_cab","mu_last_pct","mu_speed_limit","mu_warning"]): return false
	var groups = fleet.mu
	if not MU.valid_groups(groups) or not stats.get("mu_power") is Array or stats.mu_power.size()!=groups.size(): return false
	if not stats.get("mu_repair_left") is Array or stats.get("mu_repair_target",-1) not in range(-1,groups.size()): return false
	# Version 1 wrote a spare second repair quota on single runs.
	if stats.mu_repair_left.size()!=groups.size() and not (groups.size()==1 and stats.mu_repair_left.size()==2): return false
	for k in groups.size():
		var g = stats.mu_power[k]
		if not g is Dictionary or g.get("series")!=groups[k].train: return false
		var spec:=MU.unit(g.series)
		for key in ["oil","elec","capacity","stock","pct","kw","build","credit"]:
			if not (g.get(key) is float or g.get(key) is int) or not is_finite(g[key]): return false
		if g.capacity!=spec.oil+spec.elec or g.oil<0 or g.oil>spec.oil or g.elec<0 or g.elec>spec.elec: return false
		if not g.get("hold_charge") is bool or not g.get("shifted") is bool: return false
		var hp = stats.mu_repair_left[k]
		if not (hp is int or hp is float) or not (hp>=0 and hp<=LIMIT_HP): return false
	if not snap.get("player") is Dictionary or not snap.player.get("cars") is Array: return false
	var idx:=0
	var reverse:bool=stats.dispatch.get("turned",false)
	for c in snap.player.cars:
		if not c is Dictionary: return false
		if not c.has("mu_group"): continue
		var n:int=groups.size()*6-1-idx if reverse else idx
		idx+=1
		if n<0 or n>=6*groups.size() or c.mu_group!=floori(n/6.0) or c.get("mu_index")!=n%6: return false
		var group:Dictionary=groups[int(c.mu_group)]
		var j:=n%6
		var uid:="mu_%s%02d"%[MU.GROUPS[int(c.mu_group)],j+1]
		if n==0: uid="loco_main"
		elif n==groups.size()*6-1: uid="loco_rear"
		if c.get("instance_id")!=uid or c.get("mu_series")!=group.train or c.get("mu_reverse")!=reverse: return false
		if c.get("max_hp")!=(180.0 if j in [0,5] else 150.0) or not (c.get("hp") is float or c.get("hp") is int) or not (c.hp>=0 and c.hp<=c.max_hp): return false
		if not c.get("mu_pods") is Array or not c.get("turrets") is Array or not c.get("mu_motor") is bool: return false
		var mounted:={}
		for m in group.mounts:
			if floori(m.p/3.0)==j: mounted[int(m.p)]=m.id
		for t in c.turrets:
			if not t is Dictionary or t.get("slot_index") not in [0,1,2]: return false
			var p:=3*j+int(t.slot_index)
			if not mounted.has(p) or t.get("turret_id")!="turret_"+mounted[p]: return false
			mounted.erase(p)
		for pod in c.mu_pods:
			if not pod is Dictionary or not mounted.has(pod.get("p")) or mounted[pod.p]!=pod.get("id"): return false
			var x:=MU.item(pod.id)
			if x.gun: return false
			if x.reward>0 and (not pod.get("cover") is int or not pod.get("condition") is float or not (pod.condition>=0 and pod.condition<=1)): return false
			if not x.feeds.is_empty() and (not pod.get("reserve") is float or pod.reserve<0): return false
			mounted.erase(pod.p)
		if not mounted.is_empty(): return false
	return idx==6*groups.size()
