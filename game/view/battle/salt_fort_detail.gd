extends Node2D

# Static, non-targetable groundwork. The local X axis follows the actual track,
# positive Y points away from it. Each post owns one cached canvas item.
const Art := preload("res://view/battle/field_sites.gd")
const Kit := preload("res://view/battle/field_kit.gd")
const PAINT := Color("#edcf8b9a")
var frame := Transform2D.IDENTITY
var serial := 0
var wing := ""


func setup(site: Dictionary, index: int, kind: String) -> void:
	position = site.pos
	z_index = -4 # Above the roadside scatter but below both running rails.
	frame = Transform2D(Vector2.from_angle(site.angle),site.outward,Vector2.ZERO)
	serial = index+1
	wing = kind


func _stamp(key: String, x: float, y: float, width: float, turn := 0.0, tint := Color.WHITE) -> void:
	# Shadow projection stays in world coordinates on both flanks.
	Art.paint(self,key,frame*Vector2(x,y),width,tint,frame.x.angle()+turn*frame.determinant(),solar_cast)


var solar_cast := Art.Lighting.ORIGINAL

func _process(_dt:float) -> void:
	Art.Lighting.sync_site(self,get_parent()._sun,1100.)

func _draw() -> void:
	for side: int in [-1,0,1]:
		var compact := wing=="truck" and side<0
		_stamp("mud",side*122,23,165 if compact else 212,serial*0.6+side,Color("#b8a180ae"))
	_stamp("ash" if wing in ["mine","pit"] else "cracks",0,22,216,serial,Color("#c9ba9cb0"))
	# The roadblock west of the mountain pass has a second running line
	# across its rear left corner. Keep the service entrance on the right.
	match wing:
		"truck": _checkpoint()
		"mine":
			_stamp("ash",-132,66,193,0.4,Color("#5e544bbb"))
			_stamp("ties",105,143,90,-0.08)
			_stamp("ties",186,145,67,0.06)
			_stamp("scrap",-41,128,70,0.31)
		"radio": _signal_camp()
		"crane": _freight()
		"tanks": _pipe_yard()
		"pit":
			_cut([Vector2(-214,-46),Vector2(-214,84),Vector2(-181,128),
				Vector2(-97,127),Vector2(-66,99),Vector2(-38,99)])
			_stamp("wall",214,27,111,PI/2)
			_stamp("stores",102,125,62)
			_stamp("crates",164,113,51,0.12)
		"plane": _hardstand()
	for side: int in [-1,1]:
		# Leave the firing slit clear. The sandbag lip sits on the spoil side.
		var depth := 7 if (serial+side)%3==0 else 0
		_cut([Vector2(side*46,-27),Vector2(side*87,-53),Vector2(side*113,-53),
			Vector2(side*135,-38-depth),Vector2(side*186,-38-depth),Vector2(side*214,-59)])
		_stamp("bags",side*93,-70,79,side*-0.14,Color("#d7c59d"))
		_stamp("bags",side*173,-57-depth,72,side*-0.07,Color("#ead4b3"))
		if wing in ["pit","truck"]:
			_iron_cross(frame*Vector2(side*155,-103))
			_iron_cross(frame*Vector2(side*202,-96))
		elif wing != "plane":
			_wire(side)
	_plate()


func _cut(path: PackedVector2Array) -> void:
	# Off-centre highlights on the bank, a deep inner cut and short timber
	# duckboards. Terrain shows between the boards and through the spoil.
	var edge := frame*path
	draw_polyline(edge,Color("#4d34227d"),38,true)
	draw_polyline(edge,Color("#b99666ad"),30,true)
	draw_polyline(edge,Color("#493322"),22,true)
	draw_polyline(edge,Color("#2e231b"),15,true)
	for i in range(1,edge.size()):
		var a := edge[i-1]
		var b := edge[i]
		var axis := a.direction_to(b)
		var crossbar := axis.orthogonal()
		if crossbar.dot(Vector2(1,1))>0: crossbar = -crossbar
		draw_line(a+crossbar*13,b+crossbar*13,Color("#ebc7889c"),2,true)
		for j in range(5,int(a.distance_to(b)),8):
			var p := a+axis*j
			var slat := crossbar*(5.0+sin(j*4.1))
			draw_line(p-slat,p+slat,Color("#756048"),5,true)
			draw_line(p-slat-axis*2,p+slat-axis*2,Color("#ac895e"),1.4,true)
			var dirt := p+crossbar*(17+4*sin(j*0.41))
			draw_circle(dirt,2.3+sin(j),Color("#644a32aa"))


func _iron_cross(p: Vector2) -> void:
	for dir: Vector2 in [Vector2(12,8),Vector2(-10,11),Vector2(2,13)]:
		draw_line(p-dir+Vector2(4,6),p+dir+Vector2(4,6),Color("#20180872"),5,true)
		draw_line(p-dir,p+dir,Color("#2a231f"),5,true)
		draw_line(p-dir-Vector2.ONE,p+dir-Vector2.ONE,Color("#92806a"),1.6,true)
	draw_circle(p,3.4,Color("#453d31"))
	draw_circle(p-Vector2.ONE,1.5,Color("#c5ab84"))


func _wire(side: int) -> void:
	var start := frame*Vector2(104*side,-108)
	var end := frame*Vector2(219*side,-84)
	for shift: int in [-3,3]:
		var offset := frame.y*shift
		draw_line(start+offset,end+offset,Color("#4b3828ce"),1.8,true)
	for j in 9:
		var post := start.lerp(end,j/8.0)
		if j%2==0:
			draw_line(post,post+Vector2(6,9),Color("#291f1699"),3,true)
			draw_circle(post,3.2,Color("#322920"))
			draw_circle(post-Vector2.ONE,1.8,Color("#b4a992"))
		else:
			draw_line(post+frame*Vector2(3,-6),post+frame*Vector2(-3,6),Color("#33291dcc"),2,true)


func _plate() -> void:
	var a := frame.x.angle()
	if frame.x.x<0: a += PI
	draw_set_transform(frame*Vector2(0,93),a)
	draw_rect(Rect2(-29,-15,58,30),Color("#332f26dc"))
	draw_rect(Rect2(-28,-14,56,28),Color("#b19b78"),false,1.5)
	draw_string(Kit.font(true),Vector2(-22,8),"%02d" % serial,HORIZONTAL_ALIGNMENT_CENTER,44,23,Color("#eadcb6"))
	for x in [-24,24]:
		draw_line(Vector2(x,-8),Vector2(x,8),Color("#b74f34"),4)
	draw_set_transform(Vector2.ZERO)


func _checkpoint() -> void:
	for y in [-11,11]:
		var rut := frame*PackedVector2Array([Vector2(-147,51+y),Vector2(-93,121+y),
			Vector2(135,121+y),Vector2(240,93+y)])
		draw_polyline(rut,Color("#3b2d216a"),10,true)
		draw_polyline(rut,Color("#bca37e85"),5,true)
	for j in 8:
		var p := frame*Vector2(93+10*j,81)
		draw_line(p,p+frame*Vector2(7,17),PAINT,4,true)
	_stamp("stores",-47,143,47)
	_stamp("fuel",206,46,43,0.16)


func _signal_camp() -> void:
	for tip: Vector2 in [Vector2(-211,7),Vector2(-169,136),Vector2(-59,109)]:
		var pin := frame*tip
		var tower := frame*Vector2(-130,47)
		draw_line(pin,tower+Vector2(16,20),Color("#221b1668"),2,true)
		draw_line(pin,tower,Color("#201e1b"),1.8,true)
		draw_circle(pin,4.0,Color("#383129"))
		draw_circle(pin-Vector2.ONE,2.3,Color("#ebd6a6"))
	_stamp("net",65,122,74,-0.11)
	_stamp("crates",148,133,58,0.1)


func _freight() -> void:
	draw_set_transform_matrix(frame)
	draw_rect(Rect2(-199,97,395,61),Color("#362a20b0"))
	for j in 39:
		var ink := Color("#957754") if (j*7)%5<2 else Color("#785c42")
		draw_rect(Rect2(-196+j*10,98,9,55),ink)
		draw_rect(Rect2(-196+j*10,98,1,55),Color("#c7a379"))
	for y in [101,145]:
		draw_line(Vector2(-197,y),Vector2(194,y),Color("#342a24"),3)
	draw_set_transform(Vector2.ZERO)
	_stamp("logs",-128,125,112)
	_stamp("sacks",91,127,61)
	_stamp("crates",155,127,60)


func _pipe_yard() -> void:
	_stamp("spill",122,61,188,0.17,Color("#8f7766d4"))
	for y in [112,126]:
		var pipe := frame*PackedVector2Array([Vector2(-129,35),Vector2(-129,y),
			Vector2(143,y),Vector2(143,53)])
		draw_polyline(pipe,Color("#2d2724"),12,true)
		draw_polyline(pipe,Color("#846f57"),8,true)
		draw_polyline(pipe,Color("#c2a679"),2,true)
		for x in [-104,-51,48,101]:
			var p := frame*Vector2(x,y)
			draw_line(p-frame.y*5,p+frame.y*5,Color("#453e33"),4,true)
	_stamp("fuel",-206,42,50)


func _hardstand() -> void:
	draw_set_transform_matrix(frame)
	for i in 4:
		for j in 3:
			var plate := Rect2(66+i*43,-29+j*51,42,50)
			draw_rect(plate,Color("#82796ae8") if (i+j)%3 else Color("#756f64ed"))
	draw_rect(Rect2(71,-25,161,143),PAINT,false,2.6)
	draw_dashed_line(Vector2(151,42),Vector2(151,166),PAINT,4,13)
	for side: int in [-1,1]:
		draw_line(Vector2(151,129),Vector2(151+side*17,144),PAINT,4,true)
	draw_set_transform(Vector2.ZERO)
	_stamp("cracks",141,53,177,0.07,Color("#c5bda3cb"))
	_stamp("fuel",-74,128,51)
	_stamp("stores",-152,127,56)
