extends Node2D

# The painted terrain is behind rolling stock. Keep these pennants above it and
# the weather, in screen pixels so the tactical zoom never shrinks their type.
const Kit := preload("res://view/battle/field_kit.gd")
const RIBBON := "res://assets/salt/ribbon.svg"
var ribbon: Texture2D
var sim
var mini_open := false
var ticket_box := Rect2()
var _last_seen := {}
var _awards: Array[Dictionary] = []
var camera: Camera2D
var station_plates: Array = []
var shift := preload("res://view/battle/salt_shift.gd").new()


func setup(world) -> void:
	sim = world
	z_index = 48
	shift.z_index = -12 # z 61, above vehicles and below weather and pennants
	add_child(shift)
	if ResourceLoader.exists(RIBBON): ribbon = load(RIBBON)


func watch(cam: Camera2D) -> void:
	camera = cam
	shift.watch(sim,cam)
	queue_redraw()


func clear_feedback() -> void:
	_last_seen.clear()
	_awards.clear()


# The director removes destroyed enemies before it emits the next frame.
# Keep the actual unit from the last painted frame, never a map-wide marker.
func accept_intercept(ev: Dictionary) -> void:
	var key: String = ev.seg
	if not _last_seen.has(key): return
	var unit: Dictionary = _last_seen[key]
	_last_seen.erase(key)
	if unit.get("exit_reason","") != "destroyed" or not sim.is_visible(unit.pos): return
	_awards.append({"pos":unit.pos, "when":sim.sim_time, "cash":ev.cash})


const AIRFIELD := "守队"
const DARK := Color("#10191ef5")
const BRASS := Color("#ffd073")
const VERMILION := Color("#ff7659")


static func target_label(world, enemy: Dictionary, view: Rect2) -> String:
	if not enemy.alive or enemy.hp<=0 or not view.has_point(enemy.pos): return ""
	var label := String(enemy.get("priority_target",""))
	var battle: Dictionary = world.combat_stats.get("salt",{}).get("battle",{})
	var track: Dictionary = battle.get("track",{}).get(enemy.get("id",""),{})
	if track.get("dead",false): return ""
	if label.is_empty():
		# Only the northern squad actually tied to the alternative contract.
		if track.get("seg","")!="north_o": return ""
		var ticket: Dictionary = world.dispatch.get("contract",{})
		if ticket.get("route")!=2 or ticket.get("state")!="open": return ""
		var north: Dictionary = battle.segments.get("north_o",{})
		if north.get("ended",true) or enemy.id not in north.units: return ""
		label = AIRFIELD
	elif track.get("special","")=="red_final":
		label = "回援车"
	if not world.is_visible(enemy.pos): return ""
	return label


# Solid inward points indicate a ready manual gun with sufficient reach and a
# clear line through the terrain. They don't predict other moving units.
static func gun_ready(world, target: Dictionary) -> bool:
	for car: Dictionary in world.player.cars:
		if car.hp<=0: continue
		for gun: Dictionary in car.get("turrets",[]):
			if gun.control!="manual" or gun.cooldown>0 or gun.stagger_delay>0: continue
			var origin: Vector2 = car.pos+Vector2(gun.longitudinal_offset,0).rotated(car.angle)
			var muzzle := origin + 20.0*origin.direction_to(target.pos)
			var rim := muzzle.move_toward(target.pos,maxf(0,muzzle.distance_to(target.pos)-target.radius))
			if muzzle.distance_to(rim)<=gun.range and world.structures.trace(muzzle,rim)<0:
				return true
	return false


static func marker_position(target: Vector2, viewport: Vector2, rise: float, drop: float) -> Vector2:
	# Last resort when both close positions collide with cockpit elements.
	var floor_y := 188.0 if absf(target.x-viewport.x*0.5)<295.0 else 146.0
	var y := target.y-rise if target.y-rise>=floor_y else target.y+drop
	return Vector2(clampf(target.x,52,viewport.x-46),clampf(y,floor_y,viewport.y-132))


static func badge_at(target: Vector2, viewport: Vector2, rise: float, drop: float, aim: Vector2, busy: Array[Rect2]) -> Vector2:
	var center := marker_position(target,viewport,rise,drop)
	for y: float in [target.y-rise,target.y+drop,center.y]:
		if y<78 or y>viewport.y-130 or absf(y-target.y)<44.0: continue
		for x: float in [center.x,center.x-81,center.x+81]:
			if x<52 or x>viewport.x-46: continue
			var box := Rect2(x-43,y-16,86,32)
			if box.grow(23).has_point(aim): continue
			var taken := false
			for rect in busy:
				if box.intersects(rect):
					taken = true
					break
			if not taken:
				busy.append(box.grow(3))
				return Vector2(x,y)
	return Vector2.INF


func _draw() -> void:
	if camera==null: return
	for plate in station_plates:
		var r:Rect2 = plate[0]
		draw_rect(r,Color("#0e1c24ea"))
		draw_rect(r,plate[2],false,2)
		draw_string(Kit.font(true),Vector2(r.position.x,r.get_center().y+9),plate[1],HORIZONTAL_ALIGNMENT_CENTER,r.size.x,24,plate[2])
	var viewport := get_viewport_rect().size
	var size := viewport/camera.zoom
	var view := Rect2(camera.get_screen_center_position()-size*0.5,size)
	if mini_open: viewport.y -= 82.0
	# Discard contacts behind the cockpit. Offscreen arrows belong to the
	# shared threat display, never to the mission markers.
	var play := Rect2(view.position+Vector2(0,54)/camera.zoom, (viewport-Vector2(0,158))/camera.zoom)
	var aim := (get_global_mouse_position()-view.position)*camera.zoom
	var placed: Array[Rect2] = []
	if ticket_box.has_area(): placed.append(ticket_box.grow(3))
	var battle: Dictionary = sim.combat_stats.salt.battle
	_last_seen.clear()
	for en: Dictionary in sim.active_enemies:
		var label := target_label(sim,en,play)
		if label.is_empty(): continue
		var p: Vector2 = (en.pos-view.position)*camera.zoom
		if ticket_box.has_point(p): continue
		var radius := maxf(25.0,maxf(36.0,en.radius)*camera.zoom.x+5.0)
		draw_set_transform(en.pos,0,Vector2.ONE/camera.zoom)
		if label==AIRFIELD:
			# A wing under each defender, no extra text or duplicated health.
			var y := maxf(24,radius*0.84)
			if (p+Vector2(0,y)-aim).length()<30: continue
			_stroke([Vector2(-9,y),Vector2(0,y+4),Vector2(9,y)],Color("#8ad8ff"))
			continue
		var key: String = battle.track.get(en.id,{}).get("seg","")
		if key!="": _last_seen[key]=en
		var red := label in ["红布车","回援车"]
		var tint := VERMILION if red else BRASS
		_sight(radius,tint,gun_ready(sim,en),en.hit_flash>0.0,p-aim)
		var marked := en.has("marked") or en.has("slowed") or en.has("jammed") or en.has("snared")
		var rise := (50 if en.domain=="air" else 44)*camera.zoom.y + (35 if marked else 21)
		var mark := badge_at(p,viewport,maxf(rise, radius+23.0),radius+23.0,aim,placed)
		if mark==Vector2.INF: continue
		draw_set_transform(view.position+mark/camera.zoom,0,Vector2.ONE/camera.zoom)
		var offset := p-mark
		var finish := offset-offset.normalized()*radius
		var stem := offset*(13.0/absf(offset.y))
		if stem.length()+4.0<finish.length() and Geometry2D.get_closest_point_to_segment(aim-mark,stem,finish).distance_to(aim-mark)>21:
			_stroke([stem,finish],tint,1.3)
		_badge(label,tint,red)
	_rewards(play,view.position,viewport,aim,placed)
	draw_set_transform(Vector2.ZERO)


func _stroke(line: PackedVector2Array, tint: Color, width := 2.0) -> void:
	draw_polyline(line,DARK,width+2.5,true)
	draw_polyline(line,tint,width,true)


func _sight(r: float, tint: Color, ready: bool, flash: bool, delta: Vector2) -> void:
	for side in [-1,1]:
		var x: float = side*r
		if (delta+Vector2(x,0)).length_squared()<24*24: continue
		_stroke([Vector2(x-side*4,-10),Vector2(x,-6),Vector2(x,6),Vector2(x-side*4,10)],Color.WHITE if flash else tint)
		if ready:
			draw_colored_polygon([Vector2(x+8*side,-5),Vector2(x+8*side,5),Vector2(x+2*side,0)],Color("#fff2bc"))


func _badge(label: String, tint: Color, red: bool) -> void:
	draw_rect(Rect2(-40,-13,80,26),DARK)
	draw_rect(Rect2(-40,-13,80,26),tint,false,1.3)
	draw_string(Kit.font(true),Vector2(-16,6),label,HORIZONTAL_ALIGNMENT_CENTER,54,16,Color("#fff1d5"))
	if red and ribbon:
		draw_texture_rect(ribbon,Rect2(-46,-14,34,24),false)
		if label=="回援车":
			draw_polyline([Vector2(-23,-2),Vector2(-27,2),Vector2(-23,6)],BRASS,2.0,true)
	elif label=="炮位":
		draw_arc(Vector2(-29,3),6,PI,TAU,10,tint,3,true)
		draw_line(Vector2(-29,0),Vector2(-21,-9),tint,3,true)
	elif label=="通信车":
		draw_circle(Vector2(-29,-2),2,tint)
		for side in [-1,1]:
			var a := PI if side<0 else 0.0
			for r in [5,8]: draw_arc(Vector2(-29,-2),r,a-.85,a+.85,8,tint,1.8,true)
	else:
		for y in [-5,1]:
			draw_polyline([Vector2(-36,y+3),Vector2(-29,y-1),Vector2(-22,y+3)],tint,2.5,true)


func _rewards(play: Rect2, origin: Vector2, viewport: Vector2, aim: Vector2, placed: Array[Rect2]) -> void:
	for i in range(_awards.size()-1,-1,-1):
		var item := _awards[i]
		var age: float = sim.sim_time-item.when
		var pos: Vector2 = (item.pos-origin)*camera.zoom
		if age<0 or age>1.65 or not play.has_point(item.pos) or not sim.is_visible(item.pos) or ticket_box.has_point(pos):
			_awards.remove_at(i)
			continue
		var mark := badge_at(pos,viewport,48+12*age,46,aim,placed)
		if mark==Vector2.INF: continue
		draw_set_transform(origin+mark/camera.zoom,0,Vector2.ONE/camera.zoom)
		draw_rect(Rect2(-37,-13,74,26),DARK)
		draw_polyline([Vector2(-31,0),Vector2(-27,4),Vector2(-19,-5)],Kit.LIME,2.5,true)
		draw_string(Kit.font(true),Vector2(-15,5),"+$%d"%item.cash,HORIZONTAL_ALIGNMENT_CENTER,51,16,Kit.LIME)
