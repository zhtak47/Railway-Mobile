extends RefCounted
## Shared, data-only catalogue and validator for the six-car military conversions.
const GROUPS := "ABCD"
const LIMITS := [2600,4500,9000,12000,18000,24000,30000,36000,48000,80400]
static var _db := {}
static var _series := {}
static var _parts := {}

static func _ensure() -> void:
	if not _db.is_empty(): return
	_db = JSON.parse_string(FileAccess.get_file_as_string("res://data/mu.json"))
	for u in _db.units:
		_series[u.id] = u
	for part in _db.items:
		_parts[part.id] = part

static func units() -> Array:
	_ensure()
	return _db.units

static func items() -> Array:
	_ensure()
	return _db.items

static func unit(id:String) -> Dictionary:
	_ensure()
	return _series.get(id, {})

static func item(id:String) -> Dictionary:
	_ensure()
	return _parts.get(id, {})

static func tier(record:Dictionary,trial:bool) -> int:
	if trial: return 9
	for i in 4:
		var r = record.get(str(i))
		if r is Dictionary and r.get("stars",0) in [1,2,3] and r.get("difficulty",-1) in range(4) and r.get("contract") is bool and r.get("escort") is bool:
			return 9
	return 0

static func preset(series:String, plan:String="starter") -> Dictionary:
	var parts := []
	var source := "w_generator" if unit(series).get("elec",0)>0 else "w_diesel"
	match plan:
		"starter": parts = ["cannon","flak",source,"w_glass","w_depot","wren","cannon"]
		"ref": parts = ["cannon","","cannon","heavy_howitzer","","",source,"","w_glass","w_glass","",source,"heavy_howitzer","","","cannon","","cannon"]
		"paired":
			for i in 6: parts.append_array(["twin_cannon","","wren"])
		"empty": pass
		_:
			var x := item(plan)
			if not x.is_empty():
				for i in 6:
					parts.append_array([plan,plan,plan] if x.size==1 else [plan,"",""])
	var group := {"train":series,"mounts":[]}
	for p in parts.size():
		if parts[p]!="": group.mounts.append({"id":parts[p],"p":p})
	return group

static func at(group:Dictionary,p:int) -> Dictionary:
	for m in group.mounts:
		if p>=int(m.p) and p<int(m.p)+int(item(m.id).size): return m
	return {}

static func remove_at(group:Dictionary,p:int) -> bool:
	var m := at(group,p)
	if m.is_empty(): return false
	group.mounts.erase(m)
	return true

static func place(group:Dictionary,id:String,p:int) -> bool:
	var x := item(id)
	if x.is_empty() or p<0 or p>=18: return false
	var span := int(x.size)
	var best := -1
	var best_cost := 1000
	for i in 18:
		if i%3+span>3: continue
		var distance := absi(2*i+span-1-2*p)
		if distance>=best_cost: continue
		var free := true
		for j in span:
			if not at(group,i+j).is_empty(): free=false
		if free:
			best=i
			best_cost=distance
	if best<0: return false
	group.mounts.append({"id":id,"p":best})
	return true

static func quote(groups:Array,tier_id:int) -> Dictionary:
	var pair := groups.size()>1
	var fee := 6000 if pair else 4800
	var budget := 0
	var errors := []
	var vs := []
	var q := {"can_depart":false,"errors":errors,"vs":vs,"remaining_budget":6300-fee,
		"total_cost":fee,"depart_weight":7600.0,"max_traction_weight":7600.0+36000.0*groups.size(),
		"head_s":1437.0 if pair else 1187.0,"loadout":[],"assist":0.0,"price":0,"fee":fee,"budget":0,
		"face":0,"insured":0,"bonusMax":0,"slots":18*groups.size(),"used":0,"guns":0}
	if groups.is_empty() or groups.size()>GROUPS.length() or tier_id<0 or tier_id>9:
		errors.append("动车编组或许可无效")
		return q
	if pair and tier_id<5: errors.append("正式通关海津后开放重联")
	budget=maxi(0,LIMITS[tier_id]-12000) if pair else mini(36000,LIMITS[tier_id])
	if tier_id==9 and groups.size()>2: budget+=34200*(groups.size()-2)
	q.budget=budget
	var stock := mini(4,2+tier_id)
	for i in groups.size():
		var g=groups[i]
		var name := GROUPS[i]+" 组"
		if not g is Dictionary or not g.get("train") is String or unit(g.train).is_empty() or not g.get("mounts") is Array or g.mounts.size()>18:
			errors.append(name+" 车系或装配单损坏")
			return q
		var u := unit(g.train)
		if u.level>tier_id: errors.append(name+" 需首次正式通关海津")
		var mask := 0
		var v := {"u":u,"stock":0,"used":0,"price":0,"claim":0,"guns":0,"generators":0.0,"misplaced":[],"booster":0,"brake":0}
		var locked := false
		for m in g.mounts:
			if not m is Dictionary or not m.get("id") is String or item(m.id).is_empty() or not (m.get("p") is int or m.get("p") is float) or m.p!=int(m.p):
				errors.append(name+" 装备或位置无效")
				return q
			var x := item(m.id)
			var p := int(m.p)
			var span := int(x.size)
			if p<0 or p>=18 or p%3+span>3 or (mask&(((1<<span)-1)<<p))!=0:
				errors.append(name+" 有重叠或跨车的炮位")
				return q
			mask |= ((1<<span)-1)<<p
			locked = locked or x.stock>stock
			v.stock+=int(x.weight)
			v.price+=int(x.cost)
			v.used+=span
			v.guns+=int(x.gun)
			v.claim+=int(x.get("reward",0))
			var feeds := String(x.get("feeds",""))
			if feeds!="":
				if u[feeds]<=0: v.misplaced.append(x.name)
				else: v.generators+=x.capacity*u[feeds]/100.0
			if m.id=="w_tractor": v.booster=int(x.power)
			if m.id=="w_brake": v.brake=int(x.power)
		if v.stock>36000: errors.append(name+" 超载 %d"%(v.stock-36000))
		if locked: errors.append(name+" 含未解锁器材")
		if not v.misplaced.is_empty(): errors.append(name+" 供能不匹配，请换掉"+str(v.misplaced[0]))
		vs.append(v)
		q.depart_weight+=v.stock
		q.price+=v.price
		q.face+=v.claim
		q.used+=v.used
		q.guns+=v.guns
	q.insured=mini(3000,q.face)
	q.bonusMax=600 if q.face>0 else 0
	if q.price>budget: errors.append("编装点不足，差 %d 点"%(q.price-budget))
	q.can_depart=errors.is_empty()
	return q

static func valid_groups(groups:Variant) -> bool:
	return groups is Array and bool(quote(groups,9).can_depart)
