extends Node2D

# Decals are built once per map. Only embers and drifting smoke use the mission clock.
const Art := preload("res://view/battle/field_sites.gd")
const SCARS := preload("res://view/battle/field_scars.gdshader")
const STOCK := preload("res://assets/field/field_yard.png")
const REAR := Rect2(337,120,178,124)
const CAB := Rect2(512,119,101,129)
var _ctrl: Node2D
var _fires := PackedVector2Array()
var _visible := PackedVector2Array()
var _clock := -1.0
var _view := Rect2()
var _dirty: Array[Vector2] = []


func setup(ctrl: Node2D, land: Node2D) -> void:
	_ctrl = ctrl
	assert(ctrl.battle_fx._smudge != null, "Set up the battle FX before drawing the landscape scars")
	z_index = 7
	var rng := RandomNumberGenerator.new()
	var brush: ShaderMaterial = land._material(SCARS)
	var reserves: Array[Rect2] = land.reserved.duplicate()
	for mark: Dictionary in land.level.get("landmarks", []):
		var m := Vector2(mark.pos[0],mark.pos[1])
		reserves.append(Rect2(m-Vector2(430,406), Vector2(860,812)))
	for road: Dictionary in land.level.terrain.get("roads", []):
		var points := SimTrackGraph.sample_catmull_rom(road.points, 82.0)
		for p: Vector2 in points:
			reserves.append(Rect2(p-Vector2(74,74), Vector2(148,148)))
	for edge: Dictionary in land.graph.edges.values():
		if edge.id in ["e_start", "e_west_loop", "e_west_outer", "e_yard_t1", "e_yard_t2", "e_yard_t3"]:
			continue
		# On the big map the river approaches still have intact countryside between scars.
		var front: bool = edge.pts[-1].x > land.bounds.x * 0.47 or edge.id == "e_crater_arc"
		rng.seed = hash(edge.id) + 41789
		var spacing := 440 if front else 916
		for s in range(rng.randi_range(114,312), int(edge.length)-79, spacing):
			var rail: Dictionary = land.graph.sample_raw_edge(edge.id, s+rng.randf_range(-66,66))
			var across := Vector2.DOWN.rotated(rail.angle)
			var side := 1.0 if rng.randf()<0.5 else -1.0
			for i in 4:
				var center: Vector2 = rail.pos + across * side * rng.randf_range(154,301)
				side = -side
				if not _clear(land, reserves, center, 96) or _dirty.any(func(other: Vector2): return other.distance_squared_to(center) < 247*247):
					continue
				_dirty.append(center)
				_group(land, reserves, brush, center, rail.angle, rng, front)
				break
	assert(_fires.size() <= _dirty.size() and get_child_count() == 2*_dirty.size())


func _clear(land: Node2D, reserves: Array[Rect2], p: Vector2, r: float) -> bool:
	if not land._clear(p,r+63) or not land._dry(p,r+58) or not Rect2(Vector2.ZERO, land.bounds).grow(-r).has_point(p):
		return false
	for area in reserves:
		if area.grow(r).has_point(p):
			return false
	return true


func _group(land: Node2D, reserves: Array[Rect2], brush: ShaderMaterial, p: Vector2, angle: float,
		rng: RandomNumberGenerator, front: bool) -> void:
	var pits: Array[Rect2] = []
	var axis := Vector2.from_angle(angle + rng.randf_range(-0.44, 0.44))
	var n := rng.randi_range(4,8) if front else rng.randi_range(2,5)
	for j in n:
		var q := Vector2.ZERO
		var w := rng.randf_range(93,165) if front else rng.randf_range(63,114)
		if j > 0:
			q = axis * rng.randf_range(-159,159) + axis.orthogonal() * rng.randf_range(-100,100)
			w *= rng.randf_range(0.32,0.77)
			if q.length()<40 or not _clear(land,reserves,p+q,w*0.53):
				continue
		var size := Vector2(w,w*rng.randf_range(0.75,0.98))
		pits.append(Rect2(q-size/2,size))
	var burned := front and (rng.randf() < 0.36 or absf(p.x/land.bounds.x - 0.495) < 0.025)
	if burned:
		for ember in _fires:
			if ember.distance_squared_to(p)<605*605:
				burned = false
				break
	if burned:
		_fires.append(p)
		var start := p - axis * 196
		if _clear(land,reserves,start,41) and _clear(land,reserves,p-axis*98,44):
			land._strip(2, land.RUTS, [p,p-axis*98+axis.orthogonal()*16,start],48)
	var paint := Node2D.new()
	paint.position = p
	paint.z_index = -5
	paint.material = brush
	paint.draw.connect(func():
		for rect in pits:
			paint.draw_texture_rect(land.earth,rect,false,Color(1,1,1,0.98 if front else 0.72)))
	add_child(paint)
	var scraps := Node2D.new()
	scraps.position = p
	scraps.z_index = -1
	scraps.draw.connect(_debris.bind(scraps,pits,axis.angle(),burned,rng.randi()))
	add_child(scraps)


func _debris(d: Node2D, pits: Array[Rect2], angle: float, burned: bool, key: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = key
	if burned:
		Art.paint(d,"ash",Vector2.ZERO,169,Color("#d8d2bcb2"),angle+key%5)
		for i in 9:
			var at := Vector2.from_angle(i*2.53)*(i*5)
			_ctrl.battle_fx._stamp(d,_ctrl.battle_fx._smudge,at,Vector2(148,94),i*1.57,Color("#15131069"))
	for pit in pits:
		for j in int(pit.size.x*0.23):
			var ray := Vector2.from_angle(rng.randf()*TAU)
			var origin := pit.get_center() + ray*pit.size*rng.randf_range(0.22,0.54)
			var tip := origin + ray.rotated(rng.randf_range(-0.86,0.86)) * rng.randf_range(1.2,7.4)
			var w := rng.randf_range(1.1,4.1)
			d.draw_line(origin+Vector2(1,2),tip+Vector2(1,2),Color("#1514109a"),w+0.8,true)
			var tint := Color("#372c21").lerp(Color("#b0997c"),rng.randf())
			d.draw_line(origin,tip,tint,w,true)
	if not burned:
		if key%4==0:
			Art.paint(d,"deadwood" if key%8==0 else "gouge",Vector2(19,0),96,Color("#cac4ada7"),angle)
		return
	if key%7==2:
		Art.paint(d,"crash",Vector2.ZERO,167,Color("#dddbcddd"),angle)
		return
	if key%5==0:
		Art.paint(d,"looted",Vector2.ZERO,112,Color("#bfbdadd9"),angle)
		return
	# The cab, cargo bed and loose wheel settle at different angles on the same patch of mud.
	for i in 12:
		var q := Vector2.from_angle(rng.randf()*TAU)*rng.randf_range(17,59)
		var b := q+Vector2.from_angle(rng.randf()*TAU)*rng.randf_range(6,24)
		d.draw_line(q+Vector2.ONE,b+Vector2.ONE,Color("#17150f"),4.0,true)
		d.draw_line(q,b,Color("#764732") if i%2 else Color("#8d8370"),2.2,true)
	if key%3==0:
		for i in 3:
			d.draw_set_transform(Vector2(-i*10,i*9).rotated(angle),angle+sin(i*5.0))
			d.draw_texture_rect_region(STOCK,Rect2(-16,-10,34,25),Rect2(639,374,283,211),Color("#767166"))
		return
	for i in 2:
		var source := CAB if i == 0 else (REAR if key%2==0 else Rect2(18,116,183,130))
		var off := Vector2(15,-2) if i == 0 else Vector2(-23,4)
		var size := source.size * 0.247
		d.draw_set_transform(off.rotated(angle),angle + (0.23 if i==0 else -0.17))
		d.draw_texture_rect_region(STOCK,Rect2(-size/2+Vector2(2,4),size),source,Color("#13130fde"))
		d.draw_texture_rect_region(STOCK,Rect2(-size/2,size),source,Color("#746460"))
	d.draw_set_transform(Vector2.ZERO)
	var wheel := Vector2(32,24).rotated(angle)
	d.draw_circle(wheel,6.3,Color("#1b1b18"))
	d.draw_circle(wheel,3.3,Color("#8b735d"))
	d.draw_circle(wheel,1.6,Color("#322e29"))


func _process(_dt: float) -> void:
	if not _policy_allows("scars"):
		return
	var view := (get_canvas_transform().affine_inverse() * get_viewport_rect()).grow(204)
	var time: float = _ctrl.sim.sim_time
	var had_effects := not _visible.is_empty()
	if view != _view:
		_view = view
		_visible.clear()
		for p in _fires:
			if view.has_point(p):
				_visible.append(p)
	elif time == _clock:
		return
	if _visible.is_empty() and not had_effects:
		return
	_clock = time
	queue_redraw()


func _draw() -> void:
	var fx: Node2D = _ctrl.battle_fx
	for p in _visible:
		var t := _clock * (0.93 + 0.15 * sin(p.x)) + p.x*0.19
		var flicker := 0.68 + 0.22 * sin(t*8.6) + 0.12 * cos(t*21.0)
		var flare := 1.0 - smoothstep(0.0,0.38,absf(fposmod(t,9.1)-1.0))
		fx._stamp(self,fx._glare,p,Vector2(88,68)*(1+flare),0,Color(1.0,0.35,0.075,0.68*flicker))
		for j in 6:
			var q := p+Vector2.from_angle(j*3.69)*(4+j*2)
			fx._stamp(self,fx._ember,q,Vector2(9+4*flare,14+6*cos(t*8+j*2)),0.4,Color(1,0.79,0.44,flicker))
		if _policy_allows("smoke"):
			for i in 18:
				var u := fposmod(t*0.275+i/18.0,1.0)
				var pos := p + Vector2(u*(93+sin(p.y)*22)+sin(t+u*6)*u*26,-u*(109+cos(p.y)*16))
				var size := Vector2(1.18,1.0)*(20+u*96)
				var tint := Color("#302d29").lerp(Color("#aea497"),u)
				fx._stamp(self,fx._smudge,pos,size,2.53*i+u,Color(tint,(1-u)*0.62))
				if i%5==0:
					var dust := p + Vector2(139*u,8*sin(t+i))
					fx._stamp(self,fx._smudge,dust,Vector2(97,42),0.08,Color(0.81,0.71,0.60,0.19*sin(PI*u)))
				if i%3==0:
					var speck := p+Vector2(55*u+sin(t+i)*8, -63*u)
					draw_line(speck,speck+Vector2(1,-2),Color(1,0.60,0.19,1-u),1.4,true)
func _policy_allows(feature: String) -> bool:
	if not ("effect_policy" in _ctrl) or _ctrl.effect_policy == null:
		return true
	return _ctrl.effect_policy.allows(feature)
