extends RefCounted

# Derived from actual placed artwork by tests/test_structure_layout.gd -- --bake.
# The simulation does not require a renderer, and checkpoints only store damaged buildings.
const LAYOUT := "res://data/levels/level_01_structures.json"
const CORES := ["garage","hangar","depot","bunker","hide"]
const CELL := 320.0
var sites := {}
var parts: Array[Dictionary] = []
var _grid := {}
var _changed := {}
var revision := 0


func setup(grand: bool, data: Dictionary = {}) -> void:
	parts.clear()
	sites.clear()
	_grid.clear()
	_changed.clear()
	revision += 1
	if data.is_empty():
		var layouts: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LAYOUT))
		data = layouts["grand" if grand else "classic"]
	for row: Array in data.plots:
		sites[sites.size()] = {"kind":row[0],"pos":Vector2(row[1],row[2]),"angle":row[3],
			"alive":false,"cores":0,"total":0}
	for row: Array in data.parts:
		var pos := Vector2(row[1],row[2])
		var size := Vector2(row[3],row[4])
		var kind: String = row[0]
		var site := int(row[6])
		var core := site>=0 and kind in CORES
		var hp := 145.0 if core else (70.0 if site>=0 else 46.0)
		if core:
			sites[site].total += 1
			sites[site].cores += 1
			sites[site].alive = true
		var id := parts.size()
		var half := size * 0.40
		var bounds := Transform2D(row[5],pos) * Rect2(-half,half*2)
		parts.append({"id":id,"kind":kind,"pos":pos,"size":size,"angle":row[5],"half":half,
			"site":site,"core":core,"hp":hp,"max_hp":hp,"bounds":bounds,"last_hit":-10.0})
		var lo := _cell(bounds.position)
		var hi := _cell(bounds.end)
		for x in range(lo.x,hi.x+1):
			for y in range(lo.y,hi.y+1):
				var key := Vector2i(x,y)
				if not _grid.has(key): _grid[key] = []
				_grid[key].append(id)


static func _cell(p: Vector2) -> Vector2i:
	return Vector2i((p/CELL).floor())


func snapshot() -> Dictionary:
	return _changed.duplicate(true)


func restore(data: Dictionary) -> void:
	for site: Dictionary in sites.values():
		site.cores = site.total
		site.alive = site.total>0
	_changed = data.duplicate(true)
	for b: Dictionary in parts:
		b.hp = _changed.get(b.id,b.max_hp)
		b.last_hit = -10.0
		if b.core and b.hp<=0.0:
			_lose_core(b.site)
	revision += 1


func _lose_core(id: int) -> void:
	sites[id].cores -= 1
	sites[id].alive = sites[id].cores>0


func _near(p: Vector2, radius: float) -> Array:
	var lo := _cell(p-Vector2.ONE*radius)
	var hi := _cell(p+Vector2.ONE*radius)
	if lo==hi:
		return _grid.get(lo,[])
	var unique := {}
	for x in range(lo.x,hi.x+1):
		for y in range(lo.y,hi.y+1):
			for id in _grid.get(Vector2i(x,y),[]):
				unique[id]=true
	return unique.keys()


func target(sim, origin: Vector2, reach: float) -> Dictionary:
	var best := {}
	var score := INF
	for id in _near(origin,reach):
		var b := parts[id]
		if b.site<0 or b.hp<=0: continue
		var d := origin.distance_to(b.pos)
		if d>reach or not sim.is_visible(b.pos): continue
		var rank := d + (0.0 if b.core else reach)
		if rank<score:
			score=rank
			best=b
	return best


# Find the first roof touched by this tick's segment in the building's local axes.
func trace(a: Vector2, b: Vector2) -> int:
	var closest := 2.0
	var hit := -1
	for id: int in _near((a+b)*0.5,a.distance_to(b)*0.5):
		var house := parts[id]
		if house.hp<=0 or not house.bounds.grow(a.distance_to(b)+0.1).has_point(a): continue
		var q := (a-Vector2(house.pos)).rotated(-house.angle)
		var v := (b-a).rotated(-house.angle)
		var half: Vector2 = house.half
		var entry := 0.0
		var leave := minf(1.0,closest)
		for axis in 2:
			if absf(v[axis])<0.00001:
				if absf(q[axis])>half[axis]: leave=-1.0
				continue
			var start := (-half[axis]-q[axis])/v[axis]
			var end := (half[axis]-q[axis])/v[axis]
			entry=maxf(entry,minf(start,end))
			leave=minf(leave,maxf(start,end))
		if entry<=leave and entry<closest:
			closest=entry
			hit=id
	return hit


func damage(sim, pos: Vector2, p: Dictionary, direct: int, bonus: float) -> void:
	var splash := float(p.get("splash_radius",0))
	var ids := _near(pos,splash).duplicate() if splash>0 else []
	if direct>=0 and direct not in ids: ids.append(direct)
	for id: int in ids:
		var b := parts[id]
		if b.hp<=0: continue
		var scale := 1.0
		if direct!=id:
			var offset := (pos-Vector2(b.pos)).rotated(-b.angle).abs()-Vector2(b.half)
			var d := offset.max(Vector2.ZERO).length()
			if d>splash: continue
			scale=lerpf(0.80,0.22,d/splash)
		b.hp=maxf(0.0,b.hp-float(p.damage)*scale*bonus)
		b.last_hit=sim.sim_time
		_changed[id]=b.hp
		revision+=1
		if b.hp>0: continue
		if b.core: _lose_core(b.site)
		var enemy: bool = p.side=="enemy"
		var stat := ("friendly_loss" if enemy else "enemy_buildings") if b.site>=0 else ("civil_enemy" if enemy else "civil_player")
		sim.combat_stats[stat]+=1
		sim._emit("BUILDING_LOST",{"id":id,"pos":b.pos,"kind":b.kind,"site":b.site,
			"side":p.side,"size":b.size.x,"disabled":b.core and not sites[b.site].alive})

