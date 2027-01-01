extends Node2D
## Static rail construction uses the same points as the vehicle bogies.
## The two occupied workshop pockets have fixed points to the inner roads.
const Kit := preload("res://view/battle/field_kit.gd")
const Head := preload("res://view/editor/wayside_art.gd")
const Stop := preload("res://view/battle/salt_terminal.gd")
const Ink := Color("#19191a")
var ctrl:Node2D
var yard:
	get: return ctrl.sim.graph.yard
var area:Rect2

static func lay(parent:Node2D, service, finish, bed:Material, steel:Material) -> void:
	if service.edge.is_empty(): return
	var lines:Array = service.workshop.duplicate()
	for route in service.roads:
		lines.append(route.pts)
	for pts:PackedVector2Array in lines:
		var rail := Line2D.new()
		rail.name="ServiceRoad"
		rail.z_as_relative=false
		rail.z_index=20
		rail.points=pts
		rail.width=48.
		rail.texture=preload("res://assets/field/earth.png")
		rail.texture_mode=Line2D.LINE_TEXTURE_TILE
		rail.texture_repeat=TEXTURE_REPEAT_ENABLED
		rail.material=bed
		parent.add_child(rail,true)
		var top:=rail.duplicate() as Line2D
		top.z_as_relative=true
		top.z_index=1 if service.coastal else 2
		top.material=steel
		rail.add_child(top)
		finish._verge(rail,pts)

func setup(host:Node2D) -> void:
	ctrl=host
	name="YardPoints"
	z_index=24
	area=Rect2(yard.tip-Vector2(2000,400),Vector2(2500,850))
	var fixed:=Node2D.new()
	fixed.draw.connect(_build.bind(fixed))
	add_child(fixed)

func _build(c:Node2D) -> void:
	if not yard.coastal:
		Stop.stop(c,ctrl.sim.graph.edges[yard.edge].pts[0],0.)
	for pts:PackedVector2Array in yard.workshop:
		Stop.stop(c,pts[0],0.)
		_frog(c,pts,pts[0].y<pts[-1].y)
	for i in 2:
		var pts:PackedVector2Array=yard.roads[i].pts
		Stop.stop(c,pts[0],0.)
		_frog(c,pts,i==0)

func _frog(c:Node2D,pts:PackedVector2Array,north:bool) -> void:
	var sign_y:= -1. if north else 1.
	var check:=PackedVector2Array()
	# Locate the frog from gauge separation, independent of the lead's length.
	for i in range(pts.size()-2,2,-1):
		var gap:=absf(pts[i].y-pts[-1].y)
		if gap>=9. and gap<=33.:
			var dir:=pts[i-1].direction_to(pts[i+1])
			var spread:=2.+3.*smoothstep(0.,5.,minf(gap-9.,33.-gap))
			check.append(pts[i]+dir.rotated(PI/2.)*spread*sign_y)
	if check.size()>1:
		c.draw_polyline(check,Ink,4.,true)
		c.draw_polyline(check,Color("#a69776"),1.6,true)
	var motor:=pts[-7]+Vector2(0,sign_y*33)
	c.draw_line(pts[-7],motor,Ink,5.,true)
	c.draw_line(pts[-7],motor,Color("#b09d79"),1.5,true)
	c.draw_rect(Rect2(motor-Vector2(14,7),Vector2(28,14)),Ink)
	c.draw_rect(Rect2(motor-Vector2(12,5),Vector2(24,10)),Color("#544938"))
	for x in [-8,0,8]:
		c.draw_line(motor+Vector2(x-2,4),motor+Vector2(x+2,-4),Color("#e2b958"),3.,true)

func _process(_delta:float) -> void:
	if ctrl.in_garage: return
	var view:=get_canvas_transform().affine_inverse()*get_viewport_rect()
	if view.intersects(area):queue_redraw()

func _draw() -> void:
	if ctrl.in_garage or yard.roads.is_empty():return
	var sim=ctrl.sim
	var zoom:float=ctrl.camera.zoom.x
	var locked:bool=yard.occupied(sim.player)
	for i in 2:
		var route:Dictionary=yard.roads[i]
		var side:float= -1. if i==0 else 1.
		var selected:bool=yard.choice==i+1
		var pos:Vector2=route.toe+Vector2(56,side*74)
		var axis:=Vector2.from_angle(route.angle)
		var colour:="amber" if locked and selected else ("green" if selected else "red")
		Head.signal_head(self,pos,-axis,colour,zoom,ctrl.effect_policy.lamp_strength(sim),true)
		var blade:=PackedVector2Array()
		for j in range(49,64):
			var p:Vector2=route.pts[j]
			blade.append(p if selected else route.toe+axis*(p.x-route.toe.x))
		draw_polyline(blade,Color("#171915bc"),5.,true)
		draw_polyline(blade,Color("#aadebd") if selected else Color("#c6b999"),2.,true)
	if not yard.can_reach(sim.player):return
	var label:Vector2=yard.tip+Vector2(-170,123)
	var size:=clampf(.81/zoom,.81,1.45)
	draw_set_transform(label,0,Vector2.ONE*size)
	var code:Color=Color("#f1c879") if locked else Color("#9fe2c2")
	draw_rect(Rect2(-76,-16,152,32),Color("#0f1b1dec"))
	draw_rect(Rect2(-76,-16,152,32),Color("#9da892ad"),false,1.)
	draw_rect(Rect2(-68,-10,21,20),code,false,1.)
	draw_string(Kit.font(true),Vector2(-62,6),"Y",HORIZONTAL_ALIGNMENT_LEFT,-1,15,code)
	draw_string(Kit.font(true),Vector2(-39,6),"回库 · "+yard.NAMES[yard.choice],HORIZONTAL_ALIGNMENT_LEFT,-1,17,Color("#f0ead6"))
	draw_circle(Vector2(61,0),4,code)
	draw_set_transform(Vector2.ZERO)

