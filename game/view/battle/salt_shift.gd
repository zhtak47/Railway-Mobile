extends Node2D

# A completed job owns its appearance. Only motion between two witnessed
# states uses local history. Loading an already serviced station is silent.
const Stock := preload("res://view/battle/salt_stock.gd")
const Gun := preload("res://view/battle/turret_livery.gd")
const Mounts := preload("res://view/battle/battle_mounts.gd")
const CRANE := preload("res://assets/salt/crane.svg")
const GOLD := Color("#ffcd72")
const INK := Color("#1d2226")
const LIT := Color("#9eceb6")
const SHADOW := Color("#241b1978")
const METAL := Color("#7f8277")
const TAGS := {"pax12":"客 12","flat37":"平 37","wash03":"工 03","oil21":"油 21","oil24":"油 24"}
var sim
var camera: Camera2D
var last := -1.0
var stamp := {}
var old := {}
# Snapshot the wagon before service() removes it and packs the consist again.
var pickups := {}
const BED := Vector2(12,127)
const CART_RANGE := 1050.0
const OFFLOAD_TIME := 2.65
const WASH_REEL := Vector2(-212,-97)
var gun := Gun.make("turret_mg")
var valves := {}


func watch(world, cam: Camera2D) -> void:
	var now: float = world.sim_time
	if sim != world or now < last:
		old.clear()
		valves.clear()
		stamp.clear()
		pickups.clear()
	sim = world
	camera = cam
	for k in ["B","C","D","E","21","24","H"]:
		var done: bool = sim.done(k)
		if done and not old.get(k,true):
			stamp[k] = now
		if not done: stamp.erase(k)
		old[k] = done
	# Store the two socket transforms while the wagons are stationary. A
	# retraction must stay at the stand after shunting removes the consist.
	for train in sim.static_consists:
		for wagon in train.cars:
			if wagon.instance_id in ["oil21","oil24"]:
				valves[wagon.instance_id.right(2)] = Transform2D(wagon.angle,wagon.pos)
	# Do not replace a witnessed pickup with the pose of the new occupant.
	# Restored stations without a stamp go straight to the settled position.
	for id in ["B","C","D"]:
		if old[id]: continue
		var car: Dictionary = sim.player.get_car_by_instance(Stock.TARGET[id])
		if not car.is_empty():
			pickups[id] = Transform2D(car.angle,car.pos)
	last = now
	queue_redraw()


func _phase(k: String, duration: float) -> float:
	return smoothstep(0.0,duration,last-float(stamp[k])) if stamp.has(k) else float(old[k])


func _draw() -> void:
	if camera == null: return
	var span := get_viewport_rect().size/camera.zoom
	var view := Rect2(camera.get_screen_center_position()-span*.5,span)
	for k in ["B","C","D","E","21","24","H"]:
		var p: Vector2 = sim.graph.nodes[k].pos
		if not view.grow(1450.0 if k in ["B","C","D","H"] else 760.0).has_point(p): continue
		match k:
			"B": _shift(p)
			"C": _crane(p)
			"D": _wash(p)
			"E": _escort(p)
			"21","24": _arm(p,k)
			"H": _gate(p)
	var focus: String = Stock.TARGET.get(sim.approach,"")
	if not focus.is_empty() and not sim.done(sim.approach) and sim.distance < 1200.0:
		_outline(sim.player.get_car_by_instance(focus))
	elif sim.approach == "E" and sim.dispatch.get("operations",false) and sim.distance < 1200.0:
		_outline(sim.player.cars[0],"前端")
	if sim.approach == "F" and sim.done("E") and not sim.both():
		for train in sim.static_consists:
			for car in train.cars:
				if car.instance_id == "oil"+sim.next_oil() and view.has_point(car.pos):
					_outline(car)


func _outline(car: Dictionary, title := "") -> void:
	if car.is_empty(): return
	var zoom := camera.zoom.x
	var wide: float = car.length*.5+5.0
	draw_set_transform(car.pos,car.angle)
	for i in [-1,1]:
		for j in [-1,1]:
			var corner := Vector2(i*wide,j*21)
			var bracket := PackedVector2Array([corner-Vector2(i*16,0),corner,corner-Vector2(0,j*10)])
			draw_polyline(bracket,INK,4.0/zoom,true)
			draw_polyline(bracket,GOLD,2.0/zoom,true)
	var label: String = title if not title.is_empty() else TAGS[car.instance_id]
	var label_y := 29.0+absf(sin(car.angle))*wide
	# Keep the temporary oil tag on the side opposite the painted bay ID.
	if car.instance_id=="oil24": label_y = -label_y-21.0/zoom
	draw_set_transform(car.pos+Vector2(0,label_y),0,Vector2.ONE/zoom)
	draw_rect(Rect2(-24,0,48,21),Color("#18232bec"))
	draw_string(preload("res://view/battle/field_kit.gd").font(true),Vector2(-23,16),label,HORIZONTAL_ALIGNMENT_CENTER,46,14,GOLD)
	draw_set_transform(Vector2.ZERO)


func _lamp(p: Vector2, ready: bool) -> void:
	draw_circle(p,10,INK)
	draw_circle(p,7,Color("#688577") if ready else Color("#906534"))
	draw_circle(p-Vector2.ONE,5,LIT if ready else GOLD)
	draw_circle(p-Vector2(2,2),2,Color("#faf4d7"))


func _bar(a: Vector2,b: Vector2,tint: Color,w: float) -> void:
	draw_line(a+Vector2(4,6),b+Vector2(4,6),SHADOW,w+3,true)
	draw_line(a,b,INK,w+3,true)
	draw_line(a,b,tint,w,true)
	draw_line(a-Vector2(1,1),b-Vector2(1,1),Color("#dbc8a68a"),w*.25,true)


func _shift(p: Vector2) -> void:
	var f := _phase("B",2.8)
	_lamp(p+Vector2(177,-83),old.B)
	if f>=1.0: return
	var fixed_berth: bool = sim.dispatch.get("operations",false)
	var door := float(sim.BERTHS.B.offset) if fixed_berth else -147.0
	if pickups.has("B") and (f>0 or (not fixed_berth and sim.approach=="B" and sim.distance<430)):
		var actual := clampf(pickups.B.origin.x-p.x,-1030.0,390.0)
		door = lerpf(door,actual,smoothstep(0.0,0.24,f)) if fixed_berth else actual
	for j in 12:
		var a := p+Vector2(door-98+j*18,-61-j%2*16)
		var b := p+Vector2(166+j%3*16,-262-j*8)
		var t := clampf(f*1.38-j*.034,0.0,1.0)
		if t>=.98: continue
		var q := a.lerp(Vector2(b.x,a.y),minf(1.0,t*1.7)).lerp(b,smoothstep(.46,1,t))
		var coat := Color("#ab8041") if j%3 else Color("#495e69")
		draw_line(q+Vector2(2,5),q+Vector2(9,10),SHADOW,9,true)
		draw_line(q+Vector2(-5,0),q+Vector2(5,0),INK,9,true)
		draw_line(q+Vector2(-5,0),q+Vector2(5,0),coat,6,true)
		draw_circle(q,4.5,INK)
		draw_circle(q-Vector2(1,1),3.8,Color("#dec798") if j%2 else METAL)


# The gantry can lift only within its two girders. Overspan wagons
# unload sideways onto the chain-driven trolley on the lower runner.
static func transfer_pose(source: Transform2D, p: Vector2, t: float) -> Transform2D:
	var rack := p+BED
	var start := source.origin
	var angle := wrapf(source.get_rotation(),-PI*.5,PI*.5)
	if start.distance_to(p)<95.0:
		return Transform2D(angle*(1-t),start.lerp(rack,t))
	var lift := smoothstep(0.0,.39,t)
	var along := smoothstep(.39,1.0,t)
	var cradle := Vector2(clampf(start.x,p.x-CART_RANGE,p.x+CART_RANGE),rack.y)
	var center := start.lerp(cradle,lift).lerp(rack,along)
	return Transform2D(angle*(1-lift),center)


func _carrier(q: Vector2, raised: bool) -> void:
	draw_rect(Rect2(q-Vector2(61,12),Vector2(130,42)),SHADOW)
	draw_rect(Rect2(q-Vector2(64,19),Vector2(128,38)),INK)
	draw_rect(Rect2(q-Vector2(62,17),Vector2(124,34)),Color("#685b46"))
	for dx in [-55,55]:
		_bar(q+Vector2(dx,-14),q+Vector2(dx,14),Color("#be8d3f"),8)
		for dy in [-17,17]:
			var a := q+Vector2(dx*.72,dy)
			draw_rect(Rect2(a-Vector2(9,5),Vector2(18,10)),INK)
			draw_line(a-Vector2(6,1),a+Vector2(6,-1),METAL,3,true)
	if raised:
		for dy in [-8,8]: draw_line(q+Vector2(-43,dy),q+Vector2(43,dy),Color("#332821"),4,true)


func _at_dock(id: String) -> bool:
	return old.B and not old[id] and pickups.has(id) and sim.approach==id and sim.station_ready()


func _crane(p: Vector2) -> void:
	var rack := p+BED
	var t := _phase("C",OFFLOAD_TIME)
	var source: Transform2D = pickups.get("C", Transform2D(0.0,rack))
	var under := source.origin.distance_to(p)<95.0
	var ready := _at_dock("C")
	var active: bool = ready or (old.C and t<1.0)
	var pose := transfer_pose(source,p,t)
	var cart := rack
	if active and not under:
		cart.x = clampf(pose.origin.x,p.x-CART_RANGE,p.x+CART_RANGE)
	var lifting := active and not under and t<.39
	_carrier(cart,lifting)
	if lifting:
		for dx: int in [-33,33]:
			# The forks stop at the sill until the wagon is handed over.
			var end := pose*Vector2(dx,22 if ready else 0)
			_bar(cart+Vector2(dx,-12),end,Color("#ae7f39"),6)
			draw_circle(end,4,INK)
	elif active and under:
		for dx in [-33,33]:
			var end := pose*Vector2(dx,-10)
			draw_line(p+Vector2(0,-84),end,INK,3.5,true)
			draw_line(p+Vector2(-1,-84),end-Vector2(1,0),METAL,1.4,true)
	for dy in [-17,17]:
		_bar(rack+Vector2(-76,dy),rack+Vector2(76,dy),Color("#835a3b"),7)
	for dx in [-74,74]:
		_bar(rack+Vector2(dx,-21),rack+Vector2(dx,21),METAL,6)
	_lamp(rack+Vector2(93,0),old.C and t>=1.0)
	if old.C:
		# Carry the same four constrained wheelsets as the roof of flat37.
		var clip := Stock.region("flat37",true).grow_individual(-28,-26,-28,-26)
		draw_set_transform(pose.origin,pose.get_rotation())
		for y in [-7,7]: _bar(Vector2(-55,y),Vector2(55,y),Color("#976b44"),5)
		if Stock.sheet() != null:
			draw_texture_rect_region(Stock.sheet(),Rect2(-clip.size*.125,clip.size*.25),clip)
		draw_set_transform(Vector2.ZERO)
	# The trolley and the train pass below the two open trusses.
	for x in [119,332]:
		var cut := Rect2(x,228,61,132 if active and not under else 56)
		var dest := Rect2(p+(cut.position-Vector2(256,256))*(776.0/512.0),cut.size*(776.0/512.0))
		draw_texture_rect_region(CRANE,dest,cut,Color(1,1,1,.78))


func _wash(p: Vector2) -> void:
	var q := p+WASH_REEL
	var t := _phase("D",1.8)
	var docked := _at_dock("D")
	var source: Transform2D = pickups.get("D",Transform2D(0.0,q))
	var axis := source.x if source.x.x>0 else -source.x
	if docked or (old.D and t<1):
		q.x = lerpf(clampf(source.origin.x,p.x-1010,p.x+1010),q.x,smoothstep(.44,1.0,t))
	if old.D:
		for j in 13:
			var b := q+Vector2(j*17-146,10+cos(j*2.1)*10)
			draw_circle(b,12.0+9.0*sin(j*1.7),Color("#334d5195"))
			draw_line(b-Vector2(6,1),b+Vector2(7,0),Color("#aec9ba80"),1.8)
	_bar(q-Vector2(68,14),q+Vector2(68,-14),Color("#4f7b75"),8)
	for side: int in [-1,1]:
		var reel := q+Vector2(side*30,0)
		var home := reel+Vector2(15,16 if old.D else 40)
		var end := home
		if docked or (old.D and t<1):
			# Disconnect from the two old roof ports before winding along the grating.
			var tap: Vector2 = source.origin+axis*10*side
			var guide := Vector2(tap.x,p.y-71+side*6)
			end = tap.lerp(guide,smoothstep(0.0,.44,t)).lerp(home,smoothstep(.44,1.0,t))
			var bend := Vector2(end.x,guide.y).lerp(home,smoothstep(.70,1.0,t))
			var hose := PackedVector2Array([reel,Vector2(reel.x,guide.y),bend,end])
			draw_polyline(hose,INK,7,true)
			draw_polyline(hose,Color("#62857b"),4,true)
			if old.D and t<.5:
				for j in 4:
					draw_circle(end+Vector2(sin(j*13+t*30)*8,t*19+j*3),2.1,Color("#b4dacdba"))
		else:
			_bar(reel,end,Color("#ae8d59"),4)
		draw_circle(reel,19,INK)
		draw_circle(reel,16,Color("#6e8b7f"))
		for r in [6,10,14]: draw_arc(reel,r,0,TAU,20,INK,2,true)
		var spoke := Vector2.from_angle(t*TAU*2.5*side)*13
		draw_line(reel-spoke,reel+spoke,Color("#d7b77b"),3,true)
		draw_circle(end,6,INK)
		draw_circle(end,4,Color("#cfb175"))
	_lamp(q+Vector2(83,-12),old.D and t>=1)


func _escort(p: Vector2) -> void:
	var q := p+Vector2(542,-105)
	# Armoured passenger car at the inspection siding. Keep the platform
	# and stop blocks in place when the coach joins the moving train.
	var pad := q+Vector2(-102,-65)
	draw_rect(Rect2(pad+Vector2(6,8),Vector2(204,42)),SHADOW)
	draw_rect(Rect2(pad,Vector2(204,42)),INK)
	for i in 10:
		draw_rect(Rect2(pad+Vector2(2+i*20,2),Vector2(19,37)),Color("#84796a") if i%3 else Color("#766d64"))
		draw_line(pad+Vector2(2+i*20,35),pad+Vector2(21+i*20,35),Color("#dbba75"),3)
	for x in [-68,62]:
		_bar(q+Vector2(x-18,-48),q+Vector2(x+18,-48),Color("#704d35"),9)
		_bar(q+Vector2(x-17,-54),q+Vector2(x+17,-54),Color("#998163"),4)
	draw_rect(Rect2(pad+Vector2(76,6),Vector2(52,24)),INK)
	draw_string(preload("res://view/battle/field_kit.gd").font(true),pad+Vector2(76,25),"护 06",HORIZONTAL_ALIGNMENT_CENTER,52,18,LIT)
	# Folding chocks release with the catch. The coach itself belongs to the
	# train from the first coupled frame, so never draw a second rolling car.
	var t := _phase("E",1.5)
	for side: int in [-1,1]:
		var pin := q+Vector2(65*side,18)
		var wedge := Vector2(0,-31).rotated(t*side*PI*.5)
		_bar(pin,pin+wedge,Color("#a27238"),6)
		for mark in [0.2,0.66]: draw_line(pin+wedge*mark,pin+wedge*(mark+.2),GOLD,5,true)
		draw_circle(pin,5,INK)
		draw_circle(pin,3,METAL)
	_lamp(q+Vector2(-113,0),old.E)
	if old.E and t<1.0:
		var coach: Dictionary = sim.player.get_car_by_instance("guard06")
		if not coach.is_empty():
			# A momentary coupling signal at the attached coach, clear of its gun.
			var tr := Transform2D(coach.angle,coach.pos)
			var joint := tr*Vector2(coach.length*.45,0)
			var close := smoothstep(0,.4,t)
			for side: int in [-1,1]:
				var a := tr*Vector2(-40,side*22)
				var b := tr*Vector2(40,side*22)
				draw_line(a,b,Color(INK,1.0-t),6,true)
				draw_line(a,b,Color(LIT,1.0-t),4,true)
				var jaw := joint+tr.y*side*lerpf(17,4,close)
				draw_line(jaw-tr.x*7,jaw+tr.x*7,Color(INK,1.0-t),8,true)
				draw_line(jaw-tr.x*6,jaw+tr.x*6,Color(GOLD.lerp(LIT,close),1.0-t),5,true)
	if not old.E and not sim.player.has_car_instance("guard06"):
		Stock.overhead(self,"guard06",q,0,true)
		Stock.overhead(self,"guard06",q,0,false)
		Mounts.waiting_coach(self, q)
		Gun.draw_top(self,gun,q,.77,Mounts.CAB_SCALE,Color.WHITE)


# Route the jib round the far edge of the painted zone. The nozzle folds
# first, the vertical carriage follows, then both nest over the pump.
static func arm_points(p: Vector2, side: int, tap: Vector2, t: float) -> PackedVector2Array:
	var base := p+Vector2(294,side*128)
	var truck := p+Vector2(391,side*116)
	var bend := p+Vector2(391,side*27)
	var tip := tap.lerp(bend,smoothstep(0.0,.42,t))
	bend = bend.lerp(truck,smoothstep(.42,.77,t))
	if t>.42: tip=bend
	var fold := smoothstep(.77,1,t)
	return PackedVector2Array([base,truck.lerp(base+Vector2(68,side*41),fold),
		bend.lerp(base+Vector2(-13,side*41),fold),tip.lerp(base+Vector2(-48,side*11),fold)])


func _arm(p: Vector2,id: String) -> void:
	var sign_y := -1 if id=="21" else 1
	var color := Color("#72b6b2") if sign_y<0 else Color("#ce9b53")
	var valve: Transform2D = valves.get(id,Transform2D(0.0,p))
	# Withdraw before impact. At the coupling event the valve disappears from
	# the parked consist and the arm must already be clear of the leading car.
	var t := 1.0 if old[id] else 0.0
	if not old[id] and sim.dispatch.backing and sim.next_oil()==id:
		var rear: Dictionary = sim.player.get_rear_bumper_loc(sim.graph)
		if rear.edge_id=="yard-"+id:
			t = 1.0-smoothstep(135.0,400.0,rear.pos.distance_to(valve.origin))
	var path := arm_points(p,sign_y,valve.origin,t)
	var end := path[-1]
	var axis := valve.x.lerp(Vector2.RIGHT,t)
	for i in 3:
		if path[i].distance_squared_to(path[i+1])<1.0: continue
		_bar(path[i],path[i+1],color if i==0 else METAL,10 if i==0 else 7)
		var guide := path[i].lerp(path[i+1],.16)
		draw_line(guide,path[i].lerp(path[i+1],.39),color,6,true)
	for q in path:
		draw_circle(q,10.5,INK)
		draw_circle(q,8,color)
		draw_circle(q-Vector2.ONE,4,METAL)
	if sign_y>0:
		_bar(end-axis*8,end+axis*8,color,5)
		for dx in [-8,8]:
			draw_circle(end+axis*dx,7,INK)
			draw_circle(end+axis*dx,5,color)
	_lamp(path[0]+Vector2(28,0),old[id])


func _gate(p: Vector2) -> void:
	var accepted: bool = old.H or sim.both()
	# Keep the crossing closed while any part of the consist is on the approach.
	var occupied := false
	for car in sim.player.cars:
		var delta: Vector2 = car.pos-p
		if absf(delta.y)>30: continue
		if absf(delta.x+1360)<car.length*.5+115: occupied = true
		if not old.H or car.instance_id not in ["oil21","oil24"]: continue
		var closest := -1054.0
		for port: float in [-916.,-797.,-658.,-511.,-363.]:
			if absf(port-delta.x)<absf(closest-delta.x): closest=port
		var nozzle := p+Vector2(closest,86)
		var bend := Vector2(car.pos.x,nozzle.y-29)
		_bar(nozzle,bend,Color("#886941"),6)
		_bar(bend,car.pos,Color("#57625f"),6)
		draw_circle(car.pos,6,INK)
		draw_circle(car.pos,4,GOLD)

	for sign_y in [-1,1]:
		var foot := p+Vector2(-1360+sign_y*44,sign_y*77)
		draw_rect(Rect2(foot-Vector2(19,17),Vector2(38,34)),INK)
		draw_rect(Rect2(foot-Vector2(16,14),Vector2(32,28)),METAL)
		var arm := Vector2(-sign_y*83,0) if occupied else Vector2(0,sign_y*65)
		_bar(foot,foot+arm,Color("#a05637"),9)
		for j in 3:
			draw_line(foot+arm*(j*.30+.08),foot+arm*(j*.30+.21),Color("#d3c4a3"),8,true)
		_lamp(foot,accepted and not occupied)
