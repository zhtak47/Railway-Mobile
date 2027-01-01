extends RefCounted

# The skill board's stencil draws in local units, so the caller's transform
# (including the scroll offset on the receipt) is never changed.
const Icon := preload("res://view/battle/skill_icon.gd")
const ENAMEL := [Color("#17607d"),Color("#176758"),Color("#914c32"),Color("#554981")]
const FACETS := [64,8,6,12]


static func badge(canvas: CanvasItem, center: Vector2, radius: float, index: int, lit: bool) -> void:
	if index < 0 or index >= 24 or radius <= 0:
		return
	var p := Icon.Stencil.new()
	p.c = canvas
	p.origin = center
	p.unit = radius / 50.0
	var group := floori(index / 6.0)
	var face: Color = ENAMEL[group] if lit else Color("#263845")
	var brass := Color("#ffcc6e") if lit else Color("#8299a5")
	var ivory := Color("#fffae2") if lit else Color("#a4b5bc")
	var shade := Color("#8d5629") if lit else Color("#30454f")
	# A single die per series, with the lip catching light from the upper left.
	var shape := PackedVector2Array()
	var n: int = FACETS[group]
	for i in n:
		var angle := (i + (0.0 if n == 6 else 0.5)) * TAU / n - PI / 2.0
		shape.append(Vector2.from_angle(angle) * radius)
	for layer in [[1.0,2.0,Color("#070f19b0")],[0.99,0.0,shade],[0.955,-0.8,brass],
			[0.89,0.0,face.darkened(0.42)],[0.84,0.6,face]]:
		var points := PackedVector2Array()
		for v in shape:
			points.append(p.v(0,layer[1]) + v * layer[0])
		canvas.draw_colored_polygon(points,layer[2])
		points.append(points[0])
		canvas.draw_polyline(points,layer[2],0.85,true)
		if lit and layer[0] == 0.955:
			canvas.draw_polyline(points.slice(n - ceili(n * 0.2)),ivory,p.unit*1.65,true)
	match group:
		0: _driving(p,index,face,ivory,brass)
		1: _freight(p,index,face,ivory,brass)
		2: _route(p,index,face,ivory,brass)
		3: _service(p,index,face,ivory,brass)


static func _star(p: Icon.Stencil, x: float, y: float, r: float, color: Color) -> void:
	var points := PackedVector2Array()
	for i in 10:
		points.append(p.v(x,y) + Vector2.from_angle(i*PI/5.0-PI/2.0)*p.unit*r*(0.47 if i%2 else 1.0))
	p.c.draw_colored_polygon(points,color)


static func _driving(p: Icon.Stencil, index: int, face: Color, ink: Color, trim: Color) -> void:
	match index:
		0: # Headlights over converging rails.
			p.line([-22,27,-11,10,11,10,22,27],trim,5)
			p.box(-17,20,34,4,trim)
			p.fill([-21,10,-21,-16,-14,-24,14,-24,21,-16,21,10,16,15,-16,15],ink)
			p.box(-9,-30,18,6,trim)
			for x in [-15,3]:
				p.box(x,-15,12,12,face)
				p.disc(x+6,7,3.7,face)
		1:
			p.arc(0,3,27,145,395,ink,6)
			for a in [155,212,270,328,385]:
				var d := Vector2.from_angle(deg_to_rad(a))
				p.line([d.x*24,3+d.y*24,d.x*17,3+d.y*17],ink,4)
			p.fill([-18,-10,-3,9,6,0],trim)
			p.disc(0,3,6,trim)
			p.line([-16,22,16,22],trim,5)
		2: # Twin trestles and the waterline.
			p.line([-30,-4,30,-4],trim,5)
			for x in [-19,19]:
				p.box(x-3,-21,6,33,ink)
				p.box(x-6,-22,12,4,trim)
			p.arc(0,14,20,180,360,ink,4)
			p.line([-24,19,-16,15,-8,19,0,15,8,19,16,15,24,19],trim,4)
		3:
			p.fill([-25,-15,-9,-21,8,-15,24,-21,24,14,8,21,-9,15,-25,21],ink)
			p.line([-9,-21,-9,15],face,4)
			p.line([8,-16,8,20],face,4)
			p.disc(5,-13,15,face)
			p.fill([-7,-10,5,10,17,-10],face)
			p.disc(5,-13,11,trim)
			p.fill([-5,-9,5,6,15,-9],trim)
			p.disc(5,-13,4,face)
		4:
			_star(p,0,-18,13,trim)
			for y in [-1,10,21]:
				p.line([-19,y-6,0,y+2,19,y-6],ink if y != 21 else trim,6)
		5: # A driver wheel and a section of its connecting rod.
			p.ring(0,0,25,ink,6)
			for i in 4:
				var v := Vector2.from_angle(i*PI/4.0)*24
				p.line([-v.x,-v.y,v.x,v.y],ink,4)
			p.disc(0,0,9,face)
			p.disc(0,0,6,trim)
			p.line([-28,14,10,14],face,10)
			p.line([-28,14,10,14],trim,5)
			p.disc(10,14,5,trim)


static func _freight(p: Icon.Stencil, index: int, face: Color, ink: Color, trim: Color) -> void:
	match index:
		6:
			p.fill([-25,-15,0,-27,25,-15,25,14,0,27,-25,14],ink)
			p.fill([-25,-15,0,-27,25,-15,0,-3],trim)
			p.line([-25,-15,0,-3,25,-15],face,4)
			p.line([0,-3,0,27],face,4)
			p.line([-12,-21,13,-9,13,4],face,4)
		7:
			p.fill([0,-29,23,-20,21,5,15,17,0,29,-15,17,-21,5,-23,-20],ink)
			p.fill([0,-22,16,-16,15,3,10,12,0,21,-10,12,-15,3,-16,-16],face)
			_star(p,0,-2,14,trim)
		8:
			p.box(-28,-17,25,24,ink)
			p.box(-22,-12,13,4,face)
			p.disc(15,-4,12,trim)
			p.box(10,-21,10,6,trim)
			p.box(-29,10,58,4,ink)
			for x in [-17,16]:
				p.disc(x,17,5,ink)
		9:
			p.fill([-27,-6,-15,-19,15,-19,27,-6,0,24],ink)
			p.line([-27,-6,27,-6],face,4)
			p.line([0,22,-10,-6,0,-18,10,-6,0,22],face,3)
			for x in [-21,21]:
				p.fill([x,-31,x+2,-25,x+8,-23,x+2,-21,x,-15,x-2,-21,x-8,-23,x-2,-25],trim)
		10:
			for x in [-21,0,21]:
				p.box(x-8,-10,16,17,trim if x == 0 else ink)
				p.disc(x,13,4,ink)
			p.line([-26,21,26,21],trim,4)
			p.line([-20,-20,20,-20],ink,4)
			p.line([11,-27,21,-20,11,-13],ink,4)
		11: # A suspended load held by the yard crane.
			p.box(-12,-27,24,6,ink)
			p.arc(0,-16,7,-30,270,trim,4)
			p.line([-21,4,0,-9,21,4],ink,4)
			p.box(-23,4,46,18,trim)
			for x in [-13,0,13]:
				p.box(x-2,6,4,14,face)


static func _route(p: Icon.Stencil, index: int, face: Color, ink: Color, trim: Color) -> void:
	match index:
		12:
			for x in [-18,18]:
				p.line([0,22,0,4,x,-10,x,-20],ink,5)
				p.disc(x,-17,7,trim)
			p.disc(0,23,6,trim)
		13: # Eight stations and a central dispatch office.
			p.ring(0,0,23,ink,3)
			for i in 8:
				var v := Vector2.from_angle(i * PI/4.0)*23
				p.disc(v.x,v.y,5,trim)
			_star(p,0,1,14,ink)
		14:
			p.line([-17,22,12,22,21,13,14,5,-13,5,-21,-3,-15,-11,-4,-11],ink,5)
			p.disc(-16,22,6,trim)
			p.box(-1,-28,4,26,trim)
			p.fill([2,-28,25,-20,2,-12],trim)
		15:
			for d in [1,-1]:
				p.arc(-13*d,0,15,55 if d>0 else 235,305 if d>0 else 485,ink,5)
				p.line([-5*d,13*d,5*d,-13*d],trim,5)
				p.fill([-13*d,-22*d,0,-9*d,-17*d,-7*d],trim)
		16:
			p.fill([-21,-24,7,-24,19,-12,19,24,-21,24],ink)
			p.fill([6,-24,19,-11,6,-11],face)
			for y in [-13,-4,5]:
				p.box(-15,y,14,4,face)
			p.disc(13,13,15,face)
			p.line([3,12,10,19,25,4],trim,6)
		17:
			p.box(-28,-15,22,25,ink)
			p.box(-30,-20,26,6,ink)
			p.box(-22,-10,10,10,face)
			p.fill([-5,-7,22,-7,27,9,-5,9],trim)
			p.fill([10,-7,8,-21,20,-21,18,-7],ink)
			p.disc(9,-28,4,trim)
			p.disc(-1,-31,3,trim)
			for x in [-18,0,18]:
				p.disc(x,15,7,ink)
				p.disc(x,15,3,face)
			p.line([-18,15,17,15],trim,3)


static func _service(p: Icon.Stencil, index: int, face: Color, ink: Color, trim: Color) -> void:
	match index:
		18:
			p.line([-30,-3,0,-27,30,-3],trim,6)
			p.fill([-20,-6,0,-20,20,-6,20,15,-20,15],ink)
			p.box(-5,0,10,16,face)
			p.line([-23,20,0,26,23,20],trim,4)
		19:
			p.ring(0,0,23,trim,3)
			for i in 4:
				var a := Vector2.from_angle(i*PI/2)
				p.line([a.x*20,a.y*20,a.x*32,a.y*32],trim,4)
			p.fill([0,-19,4,-14,4,-6,18,3,18,7,4,4,3,11,8,15,8,18,0,16,-8,18,-8,15,-3,11,-4,4,-18,7,-18,3,-4,-6,-4,-14],ink)
		20: # A train breaking through a striped barrier.
			for side in [-1,1]:
				p.box(side*20-8,-8,16,16,ink)
				p.line([side*20-5,8,side*20+5,-8],face,5)
				p.box(side*23-2,8,4,12,trim)
			p.fill([0,-29,14,-12,5,-12,5,24,-5,24,-5,-12,-14,-12],trim)
		21:
			for x in [-1,1]:
				p.fill([x*3,5,x*14,5,x*19,28,x*11,24,x*5,30],trim)
			p.disc(0,-7,23,ink)
			p.disc(0,-7,18,face)
			p.line([-11,-7,-3,1,11,-14],trim,6)
		22:
			for side in [-1,1]:
				p.fill([0,side*32,12,side*19,0,side*7,-12,side*19],ink)
				p.fill([side*32,0,side*19,12,side*7,0,side*19,-12],trim)
			p.disc(0,0,5,ink)
		23:
			for d in [-1,1]:
				for i in 3:
					var y := -9+i*8
					p.fill([d*13,y,d*(34-i*4),y-4,d*(29-i*4),y+3,d*13,y+6],ink)
			p.disc(0,0,20,face)
			_star(p,0,0,20,trim)
			p.arc(0,0,26,45,135,trim,4)
			p.arc(0,0,26,225,315,trim,4)
