extends RefCounted
const Finish := preload("res://view/editor/rail_finish.gd")
const Solar := preload("res://view/battle/bridge_solar.gd")
const HALF := 44.0
const PERIOD := 432.0
static var deck: Texture2D
const SCREE := preload("res://assets/salt/salt_outcrops.png")

# Timber cross beams, inspection walk, riveted bracing and weathered cap
# strips. Leave the centre open for the same sleepers and rails as on land.
static func prepare() -> void:
	if deck:return
	var plate := Image.create(864,176,false,Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed=2182
	var rust := FastNoiseLite.new()
	rust.seed=49
	rust.frequency=0.04
	var timber:=Color("574638")
	for x in 864:
		if x%24==0:timber=Color("5c5042").lerp(Color("473f35"),rng.randf())
		var u:=x%144
		var grain := rng.randf_range(0.85,1.08)
		for y in 176:
			var side:=mini(y,175-y)
			var joint:=mini(u,143-u)
			var chip:=rust.get_noise_2d(x,y)
			var col:=timber*grain
			if x%24<2:col=Color("1e201f")
			elif x%24==2:col=Color("877257")
			if side<50:
				col=Color("574e3e") if side%9>1 else Color("242220")
				if side%9==2:col=Color("84745d")
				if side>43:col=Color("332f27") if side<48 else Color("a08a66")
				if side<35:
					col=Color("272b28").lerp(Color("504735"),chip+0.22)
					# Diagonal members meet between vertical stiffeners.
					var brace:=absf(float(side)-7.0-joint*0.34)
					if brace<6:col=Color("161817")
					if brace<3.5:col=Color("695d48")
					if brace<1.4:col=Color("958569")
					if joint<8 or (abs(u-72)<5):col=Color("595c50")
					if joint==8 or joint==9:col=Color("191e1c")
					if side<9 or side>=26:col=Color("4f5b55")
					if side in [3,4,26,27]:col=Color("9a9d85")
					if side in [8,9,10,32,33,34]:col=Color("1a211e")
					if joint<11 and (side<9 or side>=26):col=Color("797565")
					if side<3:col=Color("242522")
					if (x+4)%18<3 and side in [5,6,7,29,30,31]:
						col=Color("c6bca1") if side in [5,29] else Color("1e231f")
					if side<3 and joint>6:continue
				if y>87:col*=0.81
			col=col.lerp(Color("954e28"),smoothstep(0.03,0.59,chip)*0.56)
			col*=rng.randf_range(0.79,1.17)
			col.a=1.0
			plate.set_pixel(x,y,col)
	deck=Finish.texture(plate)

static func pier(c:CanvasItem, a:Vector2, b:Vector2, wet_a:bool, wet_b:bool, solar:Solar) -> void:
	var xf:=Transform2D((a-b).angle()+PI*0.5,(a+b)*0.5)
	# All cutwaters sit *beneath* the steel, with only the bevels visible.
	var cut:=PackedVector2Array([Vector2(-11,-39),Vector2(-8,-48),Vector2(0,-56),Vector2(8,-48),Vector2(11,-39),Vector2(11,39),Vector2(8,48),Vector2(0,56),Vector2(-8,48),Vector2(-11,39)])
	if solar.sun.z < 0.0:
		c.draw_colored_polygon(Transform2D(xf.x,xf.y,xf.origin+Vector2(6,9))*cut,Color("121e2387"))
	elif solar.sun.z > 0.0:
		var cast := solar.offset(8.0)
		c.draw_colored_polygon(Transform2D(xf.x,xf.y,xf.origin+cast)*cut,solar.shadow(.46))
	c.draw_colored_polygon(xf*cut,Color("2d312e"))
	c.draw_colored_polygon(xf.scaled_local(Vector2(0.83,0.95))*cut,Color("766f5e"))
	for side:int in [-1,1]:
		var tip:=xf*Vector2(0,51*side)
		var left := Color("c2b498")
		var right := Color("514c3d")
		if solar.materials:
			left = solar.face(Color("908871"),(xf.y*side-xf.x).normalized())
			right = solar.face(Color("908871"),(xf.y*side+xf.x).normalized())
		c.draw_line(xf*Vector2(-7,side*44),tip,left,1.5,true)
		c.draw_line(tip,xf*Vector2(7,side*44),right,1.8,true)
		c.draw_line(xf*Vector2(-13,side*42),xf*Vector2(13,side*42),Color("353732"),6)
		c.draw_line(xf*Vector2(-12,side*43),xf*Vector2(12,side*43),Color("a8a08c"),2)
		if not (wet_a if side>0 else wet_b):continue
		var wake:=tip-xf.y*side*4
		var angle:=(xf.y*side).angle()
		c.draw_arc(wake,10,angle-1.3,angle+1.35,11,Color("bdd0bc55"),1.8,true)
		c.draw_arc(wake+xf.x*2,14,angle-1.2,angle+0.55,10,Color("c5dcca35"),1.1,true)
		c.draw_arc(wake-xf.x*2,17,angle+0.34,angle+1.15,8,Color("b7d3c52b"),1.5,true)

static func bank(c:CanvasItem, p:Vector2, axis:Vector2, solar:Solar) -> void:
	var xf:=Transform2D(axis.angle(),p)
	var fill:=Color("8a7f68")
	var bed:=Finish.endcap
	if bed:
		c.draw_texture_rect(bed,Rect2(p-axis*26.0-Vector2.ONE*79,Vector2.ONE*158),false,fill)
	for side:int in [-1,1]:
		var start:=xf*Vector2(-34,side*47)
		var end:=xf*Vector2(4,side*34)
		if bed:c.draw_texture_rect(bed,Rect2(start-Vector2.ONE*33,Vector2.ONE*66),false,Color("cab997bb"))
		if solar.sun.z < 0.0:
			c.draw_line(start+Vector2(4,6),end+Vector2(4,6),Color("1b191878"),12,true)
		elif solar.sun.z > 0.0:
			var cast := solar.offset(4.0)
			c.draw_line(start+cast,end+cast,solar.shadow(.42),12,true)
		c.draw_line(start,end,Color("403c33"),10,true)
		c.draw_line(start,end,Color("766b5b"),7,true)
		if solar.materials:
			solar.bevel(c,start,end,fill,7.0)
		else:
			c.draw_line(start-Vector2.ONE*2,end-Vector2.ONE*2,Color("ada187"),1.8,true)
		for j in 4:
			var center:=start.lerp(end,j/4.0)
			c.draw_line(center-xf.y*3.3,center+xf.y*3.3,Color("383531ad"),1.2,true)
		for j in 4:
			var spot:=xf*Vector2(-36.0+j*6,side*(47.0+j%2*6))
			var radius:=6.0+float(posmod(hash(Vector2i(spot)),8))
			var cut:=Rect2(1028,4,504,504) if j==0 else Rect2(516,4,504,504)
			c.draw_texture_rect_region(SCREE,Rect2(spot-Vector2.ONE*radius,Vector2.ONE*radius*2),cut,Color("a69983be"))
	var edge:=xf.y*46.0
	c.draw_line(p-edge,p+edge,Color("37342f"),19,true)
	c.draw_line(p-edge+xf.y,p+edge-xf.y,fill,15,true)
	if solar.materials:
		solar.bevel(c,p-edge,p+edge,fill,14.0)
	else:
		c.draw_line(p-edge-xf.x*6,p+edge-xf.x*6,Color("aea081"),1.6,true)
	for side:int in [-1,1]:
		var tip:=xf*Vector2(-1,side*40)
		c.draw_line(tip-xf.y*7,tip+xf.y*7,Color("36372e"),17,true)
		c.draw_line(tip-xf.y*6,tip+xf.y*6,Color("776c59"),14,true)
		c.draw_line(tip-xf.y*5-Vector2.ONE,tip+xf.y*5-Vector2.ONE,Color("97886c"),11,true)
