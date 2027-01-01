extends RefCounted

const Kit := preload("res://view/battle/field_kit.gd")
const METAL := Color("#78878f")
const BLACK := Color("#080d10")
const START := PI*5.0/6.0
const SWEEP := PI*4.0/3.0
const SCALE := 160.0
const HUB := Vector2(559,49)
const TONES := {"steam":Color("#ffc27d"), "diesel":Color("#f0ab6b"), "electric":Color("#76dfd1"),
	"express":Color("#a1e1ff"), "armored":Color("#d5db9a")}
const NAMES := {"steam":"蒸汽","diesel":"内燃","electric":"电力","express":"高速","armored":"装甲"}


static func family(spec: Dictionary) -> String:
	match spec.id:
		"loco_express": return "express"
		"loco_rhino": return "armored"
	return "electric" if spec.propulsion == "dual" else spec.propulsion


static func ink(kind: String) -> Color:
	return TONES[kind]


# Raised copper pipe with a cool reflected edge and heat-darkened underside.
static func _pipe(c: CanvasItem, a: Vector2, b: Vector2, copper: bool) -> void:
	var n := Vector2.DOWN if a.y == b.y else Vector2.RIGHT
	c.draw_line(a+n,b+n,Color("#00070ada"),10)
	c.draw_line(a,b,Color("#321b12") if copper else BLACK,8)
	c.draw_line(a-n*0.5,b-n*0.5,Color("#814c2b") if copper else Color("#465962"),6)
	c.draw_line(a-n*1.6,b-n*1.6,Color("#ce8951") if copper else Color("#a4b6b6"),2.9)
	c.draw_line(a-n*2,b-n*2,Color("#efc18d") if copper else Color("#d7deda"),1)
	c.draw_line(a+n*2,b+n*2,Color("#583323") if copper else Color("#1e2b34"),1.4)


static func _joint(c: CanvasItem, p: Vector2, vertical := false) -> void:
	var n := Vector2.DOWN if vertical else Vector2.RIGHT
	var across := Vector2(12,10) if vertical else Vector2(10,12)
	var r := Rect2(p-across*0.5,across)
	c.draw_rect(r.grow(1), BLACK)
	Kit.gradient(c,r,Color("#a8926d"),Color("#30261e"))
	for s in [-3,3]:
		var o: Vector2 = n*s
		var up := n.orthogonal()*5.5
		c.draw_line(p+o-up,p+o+up,Color("#2a211a"),1.5)
		c.draw_line(p+o-up-n,p+o+up-n,Color("#efcf9d"),1)


static func _fins(c: CanvasItem, x: float, y: float, width: int) -> void:
	c.draw_rect(Rect2(x-2,y-1,width+4,8),BLACK)
	for i in range(0,width-3,5):
		var a := Vector2(x+i,y+6)
		c.draw_line(a,a+Vector2(3,-6),Color("#4b5557"),2,true)
		c.draw_line(a+Vector2.RIGHT,a+Vector2(4,-6),Color("#a9afb0"),0.8,true)


# A continuous joint between the route glass and the driving desk.
static func sill(c: CanvasItem, x: float, end: float, kind: String) -> void:
	var length := end-x
	var a := Vector2(x,4)
	var b := Vector2(end,4)
	c.draw_rect(Rect2(x,0,length,8),BLACK)
	match kind:
		"steam":
			_pipe(c,a,b,true)
			for f in [0.03,0.37,0.94]:
				_joint(c,a.lerp(b,f))
			# Mill scale and soot collect behind the collars. Keep the reflections
			# on the pipe, never across the instrument glass.
			c.draw_texture_rect_region(Kit.STEEL_SHEET,Rect2(x,0,length,8),Rect2(74,4,1106,69),Color(0.50,0.40,0.31,0.26))
			for f in [0.03,0.37,0.94]:
				var clamp_at := a.lerp(b,f)
				for side in [-1,1]:
					var dab := Rect2(clamp_at.x+6 if side>0 else clamp_at.x-25,0,19,8)
					c.draw_texture_rect_region(Kit.STEEL_SHEET,dab,Rect2(943,8,149,96),Color(0.43,0.27,0.19,0.48))
		"diesel":
			Kit.gradient(c,Rect2(x,1,length,6),METAL,Color("#212522"))
			_fins(c,x+11,1,83)
			_fins(c,end-133,1,120)
			c.draw_line(a+Vector2(101,0),b-Vector2(139,0),Color("#c48146"),2)
		"electric":
			_pipe(c,a,b,false)
			c.draw_line(a+Vector2.DOWN,b+Vector2.DOWN,Color("#398b86"),2)
			for f in [0.06,0.84]:
				var pin := a.lerp(b,f)
				for i in 4:
					var r := Rect2(pin+Vector2(i*5,-4),Vector2(4,9))
					r.position.x = roundf(r.position.x)
					c.draw_rect(r.grow(1),BLACK)
					Kit.gradient(c,r,Color("#e2e7df"),Color("#477677"))
		"express":
			Kit.gradient(c,Rect2(x,0,length,7),Color("#e4ebee"),Color("#657783"))
			c.draw_line(a+Vector2(2,1),b+Vector2(-2,1),Color("#12558c"),2)
			for i in 3:
				var p := b-Vector2(23+i*14,-3)
				c.draw_line(p,p+Vector2(9,-7),Color("#143e58"),5,true)
		"armored":
			for i in 4:
				var r := Rect2(x+i*length/4,0,length/4-3,8)
				Kit.gradient(c,r,Color("#768071"),Color("#283128"))
				c.draw_line(r.position,r.end-Vector2(0,8),Color("#aeba9d"),1)
				Kit.screw(c,r.position+Vector2(9,4))


static func _octagon(c: CanvasItem, a: float, cut: float, color: Color) -> void:
	var b := a-cut
	var pts := PackedVector2Array([Vector2(-b,-a),Vector2(b,-a),Vector2(a,-b),Vector2(a,b),
		Vector2(b,a),Vector2(-b,a),Vector2(-a,b),Vector2(-a,-b)])
	c.draw_colored_polygon(Transform2D(0,HUB)*pts,color)


static func _ring(c: CanvasItem, r: float, tint: Color) -> void:
	c.draw_circle(HUB,r,tint,true,-1,true)
	c.draw_arc(HUB,r-1,PI*0.93,PI*1.7,48,tint.lightened(0.42),1.7,true)
	c.draw_arc(HUB,r-1,0.02,PI*0.84,48,tint.darkened(0.45),2.0,true)


static func bezel(c: CanvasItem, kind: String) -> void:
	var accent := ink(kind)
	var steam := kind == "steam"
	var face := Color("#e2d5af") if steam else Color("#0a141a")
	c.draw_rect(Rect2(506,0,106,104),BLACK)
	match kind:
		"steam":
			Kit.steel(c,Rect2(507,1,104,102),0,0.72)
			for x in [512,606]:
				_pipe(c,Vector2(x,1),Vector2(x,103),true)
				_joint(c,Vector2(x,20),true)
				_joint(c,Vector2(x,85),true)
			_ring(c,48,Color("#342013"))
			_ring(c,46,Color("#ac7440"))
			_ring(c,43,Color("#e7c393"))
		"diesel":
			Kit.steel(c,Rect2(507,0,104,103),1,0.68)
			c.draw_rect(Rect2(510,4,98,96),Color("#242b2f"))
			for x in [512,598]:
				for i in 9:
					c.draw_rect(Rect2(x,12+i*9,8,6),BLACK)
					c.draw_rect(Rect2(x,12+i*9,8,2),METAL)
			_ring(c,45,Color("#040b10"))
			_ring(c,43,Color("#646563"))
		"electric":
			_octagon(c,49,25,Color("#3c6669"))
			_octagon(c,47,24,Color("#203539"))
			for s in [-1,1]:
				for i in 4:
					var x: float = HUB.x+s*(47-i%2)
					Kit.gradient(c,Rect2(x-4,29+i*12,8,6),Color("#e5f1ed"),Color("#609590"))
			_ring(c,45,Color("#0a151b"))
			_ring(c,43,Color("#58b6a7"))
		"express":
			_octagon(c,49,15,Color("#dce3e4"))
			_octagon(c,46,15,Color("#657986"))
			_octagon(c,44,17,Color("#102c3f"))
			for x in [514,599]:
				for i in 2:
					var p := Vector2(x,45+i*10)
					c.draw_line(p,p+Vector2(5,-6),accent,2,true)
		"armored":
			_octagon(c,50,13,Color("#89917a"))
			_octagon(c,48,13,Color("#414a3e"))
			_octagon(c,43,20,Color("#141b15"))
			for dx in [-1,1]:
				for dy in [-1,1]:
					var p := HUB+Vector2(dx*34,dy*34)
					c.draw_circle(p,5,BLACK)
					Kit.screw(c,p)
	c.draw_circle(HUB,41,BLACK,true,-1,true)
	c.draw_circle(HUB,39,face,true,-1,true)
	c.draw_arc(HUB,38,PI,1.9*PI,48,Color("#01071270"),2.8,true)


static func dial(c: CanvasItem, kind: String, top: float) -> void:
	bezel(c,kind)
	var steam := kind == "steam"
	var accent := ink(kind)
	var marking := Color("#291f1b") if steam else Kit.PAPER
	var marks := Color("#87452b") if steam else accent
	for i in 33:
		var a := START+SWEEP*i/32
		var d := Vector2.from_angle(a)
		c.draw_line(HUB+d*(29 if i%4==0 else 33), HUB+d*36, marking if i%4==0 else marks,1.9 if i%4==0 else 1.15,true)
		if kind == "electric" and i < 32:
			c.draw_arc(HUB,37.5,a,a+SWEEP/45,4,accent,1.6,true)
	for i in range(1,4):
		var p := HUB+Vector2.from_angle(START+SWEEP*i/4)*22
		c.draw_string(Kit.font(true),p+Vector2(-10,4),str(40*i),HORIZONTAL_ALIGNMENT_CENTER,20,10,marking)
	var line := START+SWEEP*minf(top/SCALE,1.0)
	c.draw_arc(HUB,37.5,line,START+SWEEP,40,Color("#b44830") if steam else Color("#e67a55"),2,true)
	var limit := Vector2.from_angle(line)
	c.draw_line(HUB+limit*29,HUB+limit*38,Color("#cc482b"),2.3,true)


static func needle(c: CanvasItem, speed: float, kind: String) -> void:
	var d := Vector2.from_angle(START+SWEEP*minf(1.0,absf(speed)/SCALE))
	var n := d.orthogonal()
	var tip := HUB+d*35
	c.draw_line(HUB-d*6+Vector2.DOWN*2,tip+Vector2.DOWN*2,Color("#00000092"),3,true)
	c.draw_colored_polygon(PackedVector2Array([HUB-d*6+n*2,HUB-d*6-n*2,tip]),Color("#ad2917") if kind=="steam" else Color("#fa9a51"))
	c.draw_circle(HUB,5.5,BLACK,true,-1,true)
	c.draw_circle(HUB,4,Color("#b7aa8d"),true,-1,true)
	c.draw_circle(HUB+Vector2.UP,2.6,Color("#59462e"),true,-1,true)
	c.draw_arc(HUB,3.6,3.45,5.5,9,Kit.PAPER,1,true)
	var r := Rect2(524,58,70,23)
	c.draw_rect(r.grow(1),Color("#556264"))
	c.draw_rect(r,BLACK)
	var v := floorf(absf(speed)*10)*0.1*signf(speed)
	c.draw_string(Kit.font(true),Vector2(524,76),"%+.1f" % v,HORIZONTAL_ALIGNMENT_CENTER,70,20,Kit.PAPER if v >= 0 else Kit.WARNING)
	c.draw_rect(Rect2(540,81,38,16),BLACK)
	c.draw_string(Kit.font(true),Vector2(531,95),"km/h",HORIZONTAL_ALIGNMENT_CENTER,56,11,Kit.PAPER)


# Keep full labels on Button.text for accessibility and inspection. The
# instrument strip uses a pictogram, a short legend and the actual binding.
static func command(c: Control, which: int, coast: bool, tint: Color, hot: bool) -> void:
	var name: String = ["小图","增挂抢修","摘尾车","扳岔","换向","恢复" if coast else "惰行"][which]
	var key: String = ["M","H","","Q","R","C"][which]
	var a := Kit.WARNING if which == 2 and hot else tint
	var x := 7.0
	var y := floorf(c.size.y*0.5)
	var pos := Vector2(x,y)
	match which:
		0:
			c.draw_polyline([pos+Vector2(0,6),pos+Vector2(0,-4),pos+Vector2(5,-6),pos+Vector2(10,-4),pos+Vector2(14,-6),pos+Vector2(14,4),pos+Vector2(10,6),pos+Vector2(5,4),pos+Vector2(0,6)],a,1.35,true)
			for dx in [5,10]:
				c.draw_line(pos+Vector2(dx,-5),pos+Vector2(dx,4),a,1)
		1:
			c.draw_arc(pos+Vector2(4,-3),4,-1.6,3.4,15,a,2,true)
			c.draw_line(pos+Vector2(7,0),pos+Vector2(13,6),a,3,true)
		2:
			for dx in [0,10]:
				c.draw_rect(Rect2(pos+Vector2(dx,-3),Vector2(5,6)),a,false,1)
			c.draw_line(pos+Vector2(10,-7),pos+Vector2(5,7),a,1.7,true)
		3:
			c.draw_line(pos+Vector2(7,7),pos+Vector2(7,-7),a,2,true)
			c.draw_line(pos+Vector2(7,2),pos+Vector2(14,-6),a,2,true)
		4,5:
			for i in 2:
				var side := -1 if which == 4 else 1
				var p := pos+Vector2(7+i*5,0)
				c.draw_polyline([p+Vector2(-side*5,-5),p,p+Vector2(-side*5,5)],a,1.8,true)
	c.draw_string(Kit.font(true),Vector2(25,y+5),name,HORIZONTAL_ALIGNMENT_LEFT,c.size.x-26,13,a)
	if key:
		c.draw_string(Kit.font(true),Vector2(c.size.x-20,y+5),key,HORIZONTAL_ALIGNMENT_CENTER,16,13,Kit.GOLD if tint==Kit.PAPER else tint)
