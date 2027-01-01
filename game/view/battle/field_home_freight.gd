extends Node2D

# The bridge travels east along both runways. The hoist moves across the outer siding.
var clock: float = 0.0
const INK := Color("#24221b")
const STEEL := Color("#777b6d")
const GILT := Color("#d69e40")
const HIGHLIGHT := Color("#efd189")
const REDOX := Color("#854c2a")
const SHADOW := Color("#15150f73")
const DECK_Y := 735.0
const DOCK_Y := 671.0
const NORTH := 651
const SOUTH := 777
const LOAD_X := [512.0,536.0,560.0]


var sun := preload("res://view/battle/light_geometry.gd").ORIGINAL

func _draw() -> void:
	var cycle := clampi(floori(clock/11.0),0,2)
	var t := clock-11.0*cycle
	var hoist_x: float = LOAD_X[cycle]
	var x := hoist_x
	if cycle == 0:
		x = lerpf(490,hoist_x,smoothstep(0.05,1.15,t))
	x += 24.0*smoothstep(7.55,10.65,t)
	var y := lerpf(DOCK_Y,DECK_Y,smoothstep(2.50,6.05,t))
	y += (DOCK_Y-DECK_Y)*smoothstep(7.8,10.45,t)
	var raised := smoothstep(1.32,2.42,t)-smoothstep(6.13,7.33,t)
	# Rails sit outside the loading gauge. Their moving shoes stay on the ground.
	for rail_y in [NORTH,SOUTH]:
		_runway(rail_y)
	for i in 3:
		var age := clock-11*i
		var h := raised if i==cycle else 0.0
		var p := Vector2(LOAD_X[i],lerpf(DOCK_Y,DECK_Y,smoothstep(2.50,6.05,age)))
		_crate(p,h,i)
	if sun.z!=0.:
		var cast := Vector2(12,12) if sun.z<0. else Vector2(sun.x,sun.y)*18.
		var shade := SHADOW if sun.z<0. else Color(SHADOW,SHADOW.a*sun.z)
		for dx in [-12,12]:
			var axis: float = x+dx
			preload("res://view/battle/field_kit.gd").stroke(self,Vector2(axis,NORTH)+cast,Vector2(axis,SOUTH)+cast,shade,6,true)
		preload("res://view/battle/field_kit.gd").block(self,Rect2(Vector2(x-9,y-6)+cast,Vector2(21,12)),shade)
	for rail_y in [NORTH,SOUTH]:
		_shoe(Vector2(x,rail_y))
	for dx in [-12,12]:
		_girder(x+dx)
	# The open lifting head reveals the load moving underneath the two beams.
	var hub := Vector2(x,y-6)
	preload("res://view/battle/field_kit.gd").block(self,Rect2(hub-Vector2(15,6),Vector2(30,12)),INK)
	preload("res://view/battle/field_kit.gd").block(self,Rect2(hub-Vector2(14,5),Vector2(28,10)),STEEL)
	preload("res://view/battle/field_kit.gd").block(self,Rect2(hub-Vector2(9,5),Vector2(18,10)),Color("#47483c"))
	for dx in [-11,11]:
		var seat := hub+Vector2(dx,0)
		preload("res://view/battle/field_kit.gd").block(self,Rect2(seat-Vector2(3,7),Vector2(6,14)),INK)
		preload("res://view/battle/field_kit.gd").block(self,Rect2(seat-Vector2(2,6),Vector2(4,11)),GILT)
		preload("res://view/battle/field_kit.gd").spot(self,seat,1.4,Color("#6e441f"))
	for i in 7:
		var line := hub+Vector2(i*2-6,-3)
		var winding := (i+floori(raised*8))%3
		preload("res://view/battle/field_kit.gd").stroke(self,line,line+Vector2(0,6),Color("#abae96") if winding else Color("#777566"),1.25)
	var attached := t>1.2 and t<7.46
	if attached:
		for side in [-1,1]:
			var lead := hub+Vector2(6*side,2)
			preload("res://view/battle/field_kit.gd").stroke(self,lead,Vector2(hoist_x+8*side,y+8-raised*4),INK,1.45,true)
		_beacon(hub+Vector2(11,-4))


func _crate(p: Vector2, height: float, index: int) -> void:
	var size := Vector2(20,22)
	var a := p - size*0.5
	var shadow := a + Vector2(2.5,3.5) + (Vector2(12,11) if sun.z<0. else Vector2(sun.x,sun.y)*16.)*height
	var intensity := 1. if sun.z<0. else sun.z
	preload("res://view/battle/field_kit.gd").block(self,Rect2(shadow-Vector2.ONE, size+Vector2(2,2)),Color("#19170d29")*Color(1,1,1,intensity))
	preload("res://view/battle/field_kit.gd").block(self,Rect2(shadow,size),Color("#18140887")*Color(1,1,1,intensity))
	a.y -= height*4
	preload("res://view/battle/field_kit.gd").block(self,Rect2(a,size),INK)
	var paint: Color = [Color("#967044"),Color("#687043"),Color("#98633c")][index]
	for i in 4:
		preload("res://view/battle/field_kit.gd").block(self,Rect2(a+Vector2(1,1+i*5),Vector2(18,4.75)),paint.lightened(0.055*((i+index)%3)))
		preload("res://view/battle/field_kit.gd").stroke(self,a+Vector2(1,1+i*5),a+Vector2(18,1+i*5),Color("#efdb9466"),1)
	for dx in [3,15]:
		preload("res://view/battle/field_kit.gd").block(self,Rect2(a+Vector2(dx,0),Vector2(2,22)),Color("#403b2a"))
		preload("res://view/battle/field_kit.gd").stroke(self,a+Vector2(dx,1),a+Vector2(dx,20),Color("#bcb28a"),0.85)
		for dy in [3,18]:
			preload("res://view/battle/field_kit.gd").block(self,Rect2(a+Vector2(dx,dy),Vector2(2,2)),INK)
	preload("res://view/battle/field_kit.gd").block(self,Rect2(a+Vector2(7,7),Vector2(6,4)),Color("#dad2a3"))
	preload("res://view/battle/field_kit.gd").stroke(self,a+Vector2(8,9),a+Vector2(12,9),Color("#776b49"))


func _runway(y: float) -> void:
	preload("res://view/battle/field_kit.gd").block(self,Rect2(475,y-3,123,8),SHADOW)
	for i in 16:
		var x := 476+i*8
		preload("res://view/battle/field_kit.gd").block(self,Rect2(x,y-5,3,10),Color("#403e32"))
		preload("res://view/battle/field_kit.gd").block(self,Rect2(x,y-5,2,1),Color("#b0a793"))
	preload("res://view/battle/field_kit.gd").block(self,Rect2(475,y-2,124,5),INK)
	preload("res://view/battle/field_kit.gd").block(self,Rect2(475,y-1,124,2),Color("#aba99a"))
	for x in [475,597]:
		preload("res://view/battle/field_kit.gd").block(self,Rect2(x-1,y-6,4,12),INK)
		preload("res://view/battle/field_kit.gd").block(self,Rect2(x,y-5,2,8),Color("#ce683b"))


func _shoe(p: Vector2) -> void:
	preload("res://view/battle/field_kit.gd").block(self,Rect2(p-Vector2(16,4),Vector2(35,13)),SHADOW)
	preload("res://view/battle/field_kit.gd").block(self,Rect2(p-Vector2(16,6),Vector2(32,12)),INK)
	preload("res://view/battle/field_kit.gd").block(self,Rect2(p-Vector2(15,5),Vector2(30,9)),Color("#515445"))
	for dx in [-12,12]:
		preload("res://view/battle/field_kit.gd").stroke(self,p+Vector2(dx,1),p+Vector2(dx,-5),Color("#a19c7d"),5)
	preload("res://view/battle/field_kit.gd").block(self,Rect2(p-Vector2(10,4),Vector2(20,7)),GILT)
	for dx in [-9,-4,1,6]:
		preload("res://view/battle/field_kit.gd").stroke(self,p+Vector2(dx,2),p+Vector2(dx+3,-3),INK,2.6,true)


func _girder(x: float) -> void:
	var foot := Vector2(x,SOUTH-5)
	var top := Vector2(x,NORTH-5)
	preload("res://view/battle/field_kit.gd").stroke(self,top,foot,INK,7)
	preload("res://view/battle/field_kit.gd").stroke(self,top,foot,Color("#96702d"),5)
	for j in 12:
		var p := top+Vector2(0,j*10)
		preload("res://view/battle/field_kit.gd").stroke(self,p+Vector2(-2,0),p+Vector2(2,8),Color("#473d26"),2.2,true)
		preload("res://view/battle/field_kit.gd").stroke(self,p+Vector2(1,0),p+Vector2(-2,8),GILT,1.45,true)
		preload("res://view/battle/field_kit.gd").stroke(self,p+Vector2(-2,0),p+Vector2(2,0),HIGHLIGHT,1)
		preload("res://view/battle/field_kit.gd").spot(self,p,0.92,INK)
		if j%3==1:
			preload("res://view/battle/field_kit.gd").stroke(self,p+Vector2(1,1),p+Vector2(2,4),REDOX,1.4,true)
	preload("res://view/battle/field_kit.gd").stroke(self,top-Vector2(2,0),foot-Vector2(2,0),HIGHLIGHT,1)
	preload("res://view/battle/field_kit.gd").stroke(self,top+Vector2(2,0),foot+Vector2(2,0),GILT,1.45)


func _beacon(p: Vector2) -> void:
	var glow := 0.5+0.5*cos(clock*10.2)
	preload("res://view/battle/field_kit.gd").spot(self,p,5.0,Color(1.0,0.62,0.06,0.26*glow))
	preload("res://view/battle/field_kit.gd").spot(self,p,2.4,INK)
	preload("res://view/battle/field_kit.gd").spot(self,p,1.8,Color("#e06717").lerp(Color("#ffef9e"),glow))
