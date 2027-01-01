extends RefCounted
## Salt's route medals are independent of the campaign's chapter and crew files.
const Save := preload("res://sim/mission/haul_save.gd")
const GRANT := 50000
const FILE := "user://salt02.routes"


static func read_routes(path := FILE) -> Dictionary:
	var doc := Save.read_record(path)
	if doc.get("version") != 1 or not doc.get("routes") is Dictionary:
		return {}
	var out := {}
	for i in range(4):
		var row = doc.routes.get(str(i))
		if row is Dictionary and row.get("stars",0) in [1,2,3] and row.get("difficulty",-1) in range(4):
			if row.get("contract") is bool and row.get("escort") is bool:
				out[str(i)] = row.duplicate(true)
	return out


static func level(routes: Dictionary) -> int:
	return 4 if not routes.is_empty() else 1


static func stock() -> int:
	return level(read_routes())


static func rating(sim) -> Dictionary:
	var d: Dictionary = sim.dispatch
	var contract: bool = d.get("contract",{}).get("state","") == "done"
	var repairs := int(sim.combat_stats.account.get("repairs",0))
	var hits := int(d.get("manual_hits",0))
	var cuts := int(d.get("intercepts",0))
	var limit := [250,500,1000,2250][int(sim.difficulty_index)] as int
	var protected := true
	for car in sim.player.cars:
		if car.hp < car.max_hp * 0.65:
			protected = false
	var escort := hits >= 18 or cuts >= 2 or (protected and repairs <= limit)
	return {"stars":1 + int(contract) + int(escort),"contract":contract,"escort":escort,
		"repairs":repairs,"limit":limit,"hits":hits,"cuts":cuts,"intact":protected}


static func balance(path := FILE) -> int:
	if read_routes(path).is_empty(): return 0
	var v = Save.read_record(path).get("reserve",GRANT)
	return v if v is int and v>=GRANT else 0


# One high-water mark. A retry may improve a result, never add it twice.
static func retain(sim, path := FILE) -> int:
	if sim.phase!="won" or sim.all_stock or sim.combat_stats.get("carry",0)<=0: return 0
	var old:=balance(path)
	if old==0: return 0
	if sim.cash<=old: return old
	var file:=Save.read_record(path)
	if file.routes!=read_routes(path): return 0
	file.reserve=sim.cash
	return int(sim.cash) if Save.write(path,file) else 0


static func settle(sim, path := FILE) -> Dictionary:
	if sim.phase != "won" or not sim.both() or sim.manifest_state.size() != 7 or not sim.manifest_state.all(func(m):return m.done):
		return {"ok":false}
	if sim.dispatch.get("fleet",{}).get("trial",false): return {"ok":false}
	var route := int(sim.dispatch.route)
	if route not in range(4): return {"ok":false}
	var file := Save.read_record(path)
	if FileAccess.file_exists(path) and (file.get("version") != 1 or not file.get("routes") is Dictionary):
		return {"ok":false}
	var routes := read_routes(path)
	if not file.is_empty() and file.routes.size()!=routes.size(): return {"ok":false}
	var key := str(route)
	var old_level := level(routes)
	var row: Dictionary = routes.get(key, {})
	var grade := rating(sim)
	var best := {"stars":maxi(row.get("stars",0),grade.stars),
		"difficulty":maxi(row.get("difficulty",-1),sim.difficulty_index),
		"contract":row.get("contract",false) or grade.contract,
		"escort":row.get("escort",false) or grade.escort}
	var first:=routes.is_empty()
	var bank:=GRANT if first else balance(path)
	if bank==0: return {"ok":false}
	var closing:=int(sim.get("cash")) if sim.get("cash")!=null else 0
	if first: bank+=maxi(0,closing)
	elif sim.combat_stats.get("carry",0)>0: bank=maxi(bank,closing)
	if row!=best or bank!=file.get("reserve",0):
		routes[key]=best
		file.merge({"version":1,"routes":routes,"reserve":bank},true)
		if not Save.write(path,file): return {"ok":false}
	return {"ok":true,"level":level(routes),"old":old_level,"best":best,"count":routes.size(),"balance":bank,"first":first}

