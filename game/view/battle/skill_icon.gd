extends RefCounted

# Stencils are drawn in a 24-unit box. The lower right cutout belongs to the
# action or source of the benefit. Selection, focus and availability are left
# to the surrounding button so a diagram never acts like a status control.
const Marks := preload("res://view/battle/skill_marks.gd")
const BODIES := [
	"policy","ledger","crate","plate","consist","wagon","coach","loco",
	"tank","can","pump","bridge","turnout","crossing","station","ridge",
	"cloud","wind","clock","toolbox","vest","wheel","coupler","gauge",
	"antenna","fieldglass","plane","chute","bend","signal","route","hook",
]
const DETAILS := [
	"coin","half","coupon","wrench","drop","cell","rain","mist",
	"motion","clamp","pair","triple","tag","seal","timer","rotor",
	"wing","sling","radio","bearing","rail","flag","eye","hose",
]


static func draw(canvas: CanvasItem, rect: Rect2, id: String, ink: Color, accent: Color, ground: Color) -> void:
	var pair: Array = Marks.MARKS.get(id, [])
	if pair.size() != 2:
		return
	var stamp := Stencil.new()
	stamp.c = canvas
	stamp.unit = minf(rect.size.x,rect.size.y) / 24.0
	stamp.origin = rect.get_center() - Vector2(12,12) * stamp.unit
	stamp.body(pair[0],ink,ground)
	stamp.origin += Vector2(18,18) * stamp.unit
	stamp.detail(pair[1],accent,ground)


# Work in local coordinates without touching a parent CanvasItem's transform.
class Stencil:
	var c: CanvasItem
	var unit: float
	var origin: Vector2

	func v(x: float,y: float) -> Vector2:
		return origin + Vector2(x,y) * unit

	func points(xy: Array) -> PackedVector2Array:
		var path := PackedVector2Array()
		for i in range(0,xy.size(),2):
			path.append(v(xy[i],xy[i+1]))
		return path

	func box(x: float,y: float,w: float,h: float,col: Color) -> void:
		c.draw_rect(Rect2(v(x,y), Vector2(w,h)*unit), col)

	func fill(xy: Array,col: Color) -> void:
		c.draw_colored_polygon(points(xy),col)

	func line(xy: Array,col: Color,width := 2.0) -> void:
		c.draw_polyline(points(xy),col,width*unit,true)

	func disc(x: float,y: float,r: float,col: Color) -> void:
		c.draw_circle(v(x,y),r*unit,col,true,-1.0,true)

	func ring(x: float,y: float,r: float,col: Color,width := 2.0) -> void:
		c.draw_circle(v(x,y),r*unit,col,false,width*unit,true)

	func arc(x: float,y: float,r: float,start: float,finish: float,col: Color,width := 2.0) -> void:
		c.draw_arc(v(x,y),r*unit,deg_to_rad(start),deg_to_rad(finish),22,col,width*unit,true)

	func body(key: String, ink: Color, bg: Color) -> void:
		match key:
			"policy":
				fill([3,1,13,1,19,7,19,21,3,21],ink)
				fill([12,2,12,8,18,8],bg)
				box(6,5,4,2,bg)
				box(6,10,10,2,bg)
				box(6,14,6,2,bg)
			"ledger":
				fill([1,3,6,3,10,5,10,21,6,19,1,19],ink)
				fill([12,5,16,3,21,3,21,19,16,19,12,21],ink)
				for y in [7,11]:
					line([3,y,8,y+1],bg,1.7)
					line([14,y+1,19,y],bg,1.7)
			"crate":
				fill([1,5.5,10.5,1,20,5.5,20,16.5,10.5,21,1,16.5],ink)
				line([1,5.5,10.5,10,20,5.5],bg,1.8)
				line([10.5,10,10.5,21],bg,1.8)
				line([5.8,3.1,15.5,7.7],bg,1.7)
			"plate":
				fill([1,6,5,2,16,2,21,7,21,15,16,20,5,20,1,16],ink)
				for x in [5,16.5]:
					for y in [6,16]:
						disc(x,y,1.25,bg)
				line([7,14,13,8],bg,1.8)
			"consist":
				# Three different cars seen side on, all on a single drawbar.
				box(1,12,21,2,ink)
				for x in [1,8,15]:
					disc(x+2.5,15.4,1.8,ink)
				box(1,6,5,5,ink)
				box(8,3,5,8,ink)
				disc(17.5,8.5,2.7,ink)
				box(3,18.4,9,1.8,ink)
			"wagon":
				fill([1,4,21,4,18,14,4,14],ink)
				box(2,15,18,2,ink)
				for x in [6,10,14]:
					box(x,6,1.8,6,bg)
				for x in [5,16]:
					disc(x,18.5,2.1,ink)
			"coach":
				fill([1,6,4,3,18,3,21,6,21,17,1,17],ink)
				for x in [3,8.5,14]:
					box(x,6,3.7,5,bg)
				box(1,13,20,1.5,bg)
				disc(5,18.3,2.0,ink)
				disc(17,18.3,2.0,ink)
			"loco":
				fill([6,1,15,1,19,5,19,17,2,17,2,5],ink)
				box(5,5,4.5,5,bg)
				box(11.5,5,4.5,5,bg)
				disc(6,13.5,1.5,bg)
				disc(15,13.5,1.5,bg)
				line([6,17,3,21],ink,2.4)
				line([15,17,18,21],ink,2.4)
				box(4,19,12,1.5,ink)
			"tank":
				box(8,1,5,3,ink)
				fill([3,6,7,3,14,3,18,6,18,19,3,19],ink)
				box(3,7,15,1.8,bg)
				box(3,14,15,1.8,bg)
				box(2,19,17,2,ink)
				box(5,10,2,3,bg)
			"can":
				fill([2,7,8,2,17,2,19,4,19,20,2,20],ink)
				box(9,3.7,7,2.5,bg)
				line([2,4,5,1.5],ink,2.4)
				line([5,9,10,13,15,9],bg,1.8)
				line([5,17,10,13],bg,1.8)
			"pump":
				box(2,2,12,17,ink)
				box(1,19,14,2,ink)
				box(4.5,4.5,7,5,bg)
				line([13,10,16.5,10,16.5,15,20,15,20,7,16,3],ink,2)
				box(17.4,5.5,3.4,3.5,ink)
			"bridge":
				box(1,13,21,2.5,ink)
				box(2,15,3.5,5,ink)
				box(17,15,3.5,5,ink)
				line([1.6,12,7,4,15.5,4,21,12],ink,2.6)
				line([6.5,14,6.5,5,12,13,16,5],ink,1.9)
				box(1,19,6,1.8,ink)
			"turnout":
				box(2.5,1,2.2,20,ink)
				box(7.6,1,2.2,20,ink)
				for y in [3,11,17]:
					box(1,y,10,1.8,ink)
				line([4,15,7,10,14,1.5],ink,2.1)
				line([8.7,16,11,12,20.5,1.5],ink,2.2)
				line([10.5,3,16.5,8],ink,1.9)
			"crossing":
				box(3,11,4,9,ink)
				box(1,19,8,2,ink)
				line([4,13,20,3],ink,5.0)
				for x in [8,13,18]:
					var y: float = 13.0 - (x - 4.0) * 0.625
					line([x-1.5,y-2.2,x+1.5,y+2.2],bg,1.8)
				disc(5,12,4,ink)
				disc(5,12,1.5,bg)
			"station":
				fill([1,8,11,1,21,8,21,10,1,10],ink)
				disc(11,6.3,1.7,bg)
				box(3,11,16,8,ink)
				box(6,13,4.3,6,bg)
				box(13,13,3,3,bg)
				box(1,19,19,2,ink)
			"ridge":
				fill([1,19,7,7,10,11,15,2,23,19],ink)
				fill([11,10,15,4.8,19,10,16,9,14,11,13,9],bg)
				fill([5,14,7,10,9.5,14,7,13],bg)
			"cloud":
				disc(6,10,4.8,ink)
				disc(11,7.3,6.1,ink)
				disc(17,10,4.8,ink)
				box(6,9,11,5.8,ink)
				line([6,16.5,4,20.5],ink,2.2)
				line([11,16.5,9,20.5],ink,2.2)
			"wind":
				line([2,8,11,8],ink,2.5)
				arc(11,5,3,190,450,ink,2.5)
				line([1,12,17,12],ink,2.5)
				arc(17,9,3,246,450,ink,2.5)
				line([4,16,9,16],ink,2.4)
				arc(9,18,2,270,450,ink,2.4)
			"clock":
				box(7,1,7,2.4,ink)
				box(9,3,3,2,ink)
				line([16,6,18.5,3.5],ink,2.3)
				ring(10.5,12.5,7.8,ink,2.5)
				line([10.5,7,10.5,12.5,6.5,14],ink,2.0)
				disc(10.5,12.5,1.5,ink)
			"toolbox":
				line([7,4,7,1.5,13,1.5,13,4],ink,1.8)
				line([3,9,2,4.5,18,4.5,19,9],ink,2.3)
				fill([1,10,21,10,19,20,3,20],ink)
				box(2,12.5,16,1.8,bg)
				box(7,12,3.5,4,bg)
			"vest":
				fill([1,9,4,3,8,1,11,8,14,1,18,3,21,9,19,11,19,20,3,20,3,11],ink)
				line([6,3,6,10,16,10,16,3],bg,1.8)
				box(3,14,16,2,bg)
				box(10,7,1.7,13,bg)
			"wheel":
				ring(11.5,11,8,ink,2.5)
				disc(11.5,11,2.8,ink)
				for i in 6:
					var end := Vector2(11.5,11) + Vector2.from_angle(i*PI/3.0)*7.5
					line([11.5,11,end.x,end.y],ink,1.9)
				arc(11.5,11,10.6,135,225,ink,1.5)
			"coupler":
				arc(6.5,15,4.3,45,225,ink,2.8)
				line([3.4,12,6.5,8.9],ink,2.8)
				line([9.5,18.1,12.5,15.1],ink,2.8)
				arc(15,6.5,4.3,225,405,ink,2.8)
				line([12,3.4,8.9,6.5],ink,2.8)
				line([18,9.5,15,12.5],ink,2.8)
				line([7,14.5,14.5,7],ink,3.1)
			"gauge":
				arc(11,14,9,155,385,ink,2.6)
				for i in 5:
					var ray := Vector2.from_angle(PI + i*PI/4.0)
					var a := Vector2(11,14) + ray*6.0
					var b := Vector2(11,14) + ray*9.0
					line([a.x,a.y,b.x,b.y],ink,1.7)
				disc(11,14,2.3,ink)
				line([11,14,14,9],ink,2.0)
				box(3,18,15,2.3,ink)
			"antenna":
				disc(11,8,2.2,ink)
				line([6.8,21,11,8.5,15.2,21],ink,2.4)
				box(8,16,6,1.8,ink)
				for r in [5.2,9]:
					arc(11,8,r,136,224,ink,1.9)
					arc(11,8,r,-44,44,ink,1.9)
			"fieldglass":
				for x in [5.8,16.2]:
					var shift := 2.2 if x < 10 else -2.2
					box(x+shift-2.3,2,4.6,4,ink)
					fill([x-4.4,13,x+shift-3.2,6,x+shift+3.2,6,x+4.4,13],ink)
					disc(x,14,5.2,ink)
					disc(x,14,2.8,bg)
				box(9,8,4,3,ink)
			"plane":
				fill([9,2.5,10,1,11.5,1,12.5,2.5,12.5,7,21,11,21,13.3,12.5,11.5,
					12,17,16,19,16,21,10.7,20,5,21,5,19,9,17,8.5,11.5,0.7,13.3,
					0.7,11,9,7],ink)
			"chute":
				fill([1,10,2,6,5,3,9,1.5,13,1.5,17,3,20,6,21,10],ink)
				for x in [7,15]:
					line([x,10,x,7,11,2],bg,1.6)
				line([2,10,8,17,11,10,14,17,20,10],ink,1.7)
				box(7,16,8,5,ink)
			"bend":
				for r in [5,9]:
					arc(11,11,r,180,360,ink,2)
					box(10-r,10.5,2,10,ink)
					box(10+r,10.5,2,10,ink)
				for i in 5:
					var spoke := Vector2.from_angle(PI+i*PI/4.0)
					var a := Vector2(11,11)+spoke*3.7
					var b := Vector2(11,11)+spoke*10.5
					line([a.x,a.y,b.x,b.y],ink,1.7)
				for y in [14,18]:
					box(1,y,7.5,1.8,ink)
			"signal":
				fill([5,4,8,1,14,1,17,4,17,13,14,16,8,16,5,13],ink)
				disc(11,5.3,2.2,bg)
				disc(11,11.5,2.2,bg)
				box(9.5,15,3,6,ink)
				box(5,19,11,2,ink)
				line([3,3,3,14],ink,1.9)
			"route":
				line([4,17,4,11,17,11,17,5],ink,2.5)
				for p in [Vector2(4,17),Vector2(10.5,11),Vector2(17,5)]:
					disc(p.x,p.y,3.6,ink)
					disc(p.x,p.y,1.45,bg)
			"hook":
				box(4,2,13,3,ink)
				fill([4,4,17,4,14,9,7,9],ink)
				line([10.5,8,10.5,11,7,12],ink,2.7)
				arc(9,15.5,4.8,2,277,ink,2.8)
				fill([12,16,15,15,15,10],ink)

	func detail(key: String, ink: Color, bg: Color) -> void:
		# Knock out a little more than the inked area so the silhouette still
		# reads on the one-colour, selected and low-contrast paper versions.
		disc(0,0,5.9,bg)
		match key:
			"coin":
				disc(0,0,4.9,ink)
				box(-1.35,-1.35,2.7,2.7,bg)
			"half":
				ring(0,0,4.2,ink,1.5)
				fill([0,-4,0,4,-3,3,-4,0,-3,-3],ink)
			"coupon":
				box(-5,-3.3,10,6.6,ink)
				for x in [-5,5]:
					disc(x,0,1.45,bg)
				box(0.5,-3.3,1.4,2.3,bg)
				box(0.5,1,1.4,2.3,bg)
			"wrench":
				line([-3.3,3.3,2,-2],ink,2.7)
				disc(-3,3,1.7,ink)
				disc(1.9,-1.9,3.05,ink)
				fill([1,-2.2,4.5,-5.7,5.5,-1.6,2.8,-0.4],bg)
			"drop":
				disc(0,1.3,3.8,ink)
				fill([-3.3,-0.6,0,-5.2,3.3,-0.6],ink)
				line([-1.9,1,-1.2,3],bg,1.2)
			"cell":
				box(-5,-3.2,8.7,6.4,ink)
				box(3.5,-1.4,1.7,2.8,ink)
				box(-3.3,-1.6,1.8,3.2,bg)
				box(0,-1.6,1.8,3.2,bg)
			"rain":
				for x in [-3,0,3]:
					var y := -1.4 if x == 0 else 0.4
					line([x+1.1,y-2.9,x-1.1,y+2.9],ink,1.85)
			"mist":
				box(-4.8,-3.8,8,1.9,ink)
				box(-3.2,-0.9,8,1.9,ink)
				box(-4.8,2,8,1.9,ink)
			"motion":
				fill([-5,-2.5,5,-3.2,3,-0.5,-5,-0.5],ink)
				fill([-4,1,3,1,1,3.5,-4,3],ink)
			"clamp":
				line([-1.4,-3.6,-4,-3.6,-4,3.6,-1.4,3.6],ink,2.0)
				line([1.4,-3.6,4,-3.6,4,3.6,1.4,3.6],ink,2.0)
			"pair":
				box(-5,-3.6,4.2,5.4,ink)
				box(0.8,-1.8,4.2,5.4,ink)
			"triple":
				for x in [-3.3,0,3.3]:
					box(x-1,-3.7,2,7.4,ink)
			"tag":
				fill([-4.8,-4.6,0,-4.6,5,0.4,0.5,4.8,-4.8,-0.5],ink)
				disc(-2.1,-2,1.25,bg)
			"seal":
				for i in 8:
					var spoke := Vector2.from_angle(i * TAU / 8)*3.5
					disc(spoke.x,spoke.y,1.55,ink)
				ring(0,0,2.85,ink,2.0)
			"timer":
				disc(0,0,4.9,ink)
				line([0,-3.3,0,0,2.6,1.3],bg,1.6)
			"rotor":
				for i in 3:
					var ray := Vector2.from_angle(i*TAU/3.0-PI*0.5)
					line([0,0,ray.x*5,ray.y*5],ink,2.6)
				disc(0,0,1.9,ink)
			"wing":
				fill([-5,2,-5,-1,5,-4,3,-0.5],ink)
				fill([-4,3,2,0.9,0,3.7,-4,4.5],ink)
			"sling":
				box(-4.7,-4.6,9.4,1.6,ink)
				line([-3.6,-3.5,-2.7,1],ink,1.6)
				line([3.6,-3.5,2.7,1],ink,1.6)
				box(-4.5,0,9,4.6,ink)
				box(-0.8,0,1.6,2.8,bg)
			"radio":
				disc(-3.4,3.4,1.55,ink)
				arc(-3.4,3.4,4.2,-90,0,ink,1.8)
				arc(-3.4,3.4,7.5,-90,0,ink,1.9)
			"bearing":
				fill([-4.1,4.1,-1.6,-1.6,4.1,-4.1,1.7,1.7],ink)
				disc(0,0,1.2,bg)
				disc(-3.5,-3.5,1.0,ink)
				disc(3.5,3.5,1.0,ink)
			"rail":
				for x in [-3,1.2]:
					box(x,-4.7,1.8,9.4,ink)
				for y in [-3,1.2]:
					box(-4.7,y,9.4,1.8,ink)
			"flag":
				box(-4,-4.5,1.9,9.5,ink)
				fill([-3,-4.5,5,-1.5,-3,1.7],ink)
			"eye":
				fill([-5.5,0,-2.2,-3.2,0,-3.7,2.2,-3.2,5.5,0,2.2,3.2,0,3.7,-2.2,3.2],ink)
				disc(0,0,2.1,bg)
			"hose":
				line([-4,4,-4,-2],ink,2.0)
				arc(-1,-2,3,180,360,ink,2.0)
				line([2,-2,2,2.5,4.5,2.5],ink,2.0)
				box(3.7,0.6,1.6,4,ink)
