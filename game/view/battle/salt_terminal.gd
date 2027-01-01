extends Node2D

# 龙浦库。坐标原点是二道实际轨端，栈桥、罐区和道路共用这一套坐标。
const WORKS := preload("res://assets/salt/terminal_works.png")
const Crew := preload("res://view/battle/field_crew.gd")
const Art := preload("res://view/battle/field_sites.gd")
const PARTS := [
	Rect2(20,40,378,374), Rect2(441,40,371,376), Rect2(859,41,374,374),
	Rect2(17,516,378,264), Rect2(427,518,400,260), Rect2(854,474,391,307),
	Rect2(18,940,382,204), Rect2(431,955,395,161), Rect2(844,936,399,193)
]
const DARK := Color("#312c26")
const EDGE := Color("#c6ba9a")
const SHADOW := Color("#22190e80")
const MARK := Color("#e8c483ae")
const PIER := Color("#5b594f")
var spacing: float
var gate: Vector2


static func place(host, entrance: Vector2) -> void:
	var yard := new()
	yard.name = "OilTerminal"
	yard.position = host.stations["21"]
	yard.spacing = host.stations["24"].y-yard.position.y
	yard.gate = entrance-yard.position+Vector2(-235,438)
	yard.z_index = -1
	host.reserve(yard.position+Vector2(828,209),Vector2(2260,1330))
	host.reserve(yard.position+Vector2(2260,530),Vector2(1560,730))
	host.apron(Rect2(yard.position+Vector2(-208,-329),Vector2(1715,1082)))
	host.apron(Rect2(yard.position+Vector2(1430,425),Vector2(506,328)))
	host.add_child(yard)
	var crew := Crew.new()
	yard.add_child(crew)
	crew.draw.connect(yard._attendants.bind(crew))


func _attendants(crew: Crew) -> void:
	for point in [Vector2(94,-83),Vector2(84,spacing+94),Vector2(527,112),Vector2(782,spacing-64),Vector2(1248,spacing+275)]:
		crew._person(point,point.y*.074,Crew.VEST if point.y>100 else Crew.RAIL,Crew.HELMET,.32)
	crew._person(gate+Vector2(-65,88),-.64,Crew.KHAKI,Crew.HELMET,.25,Crew.Task.POINT,.72)


static func part(c: CanvasItem, idx: int, p: Vector2, w: float, tint := Color.WHITE) -> void:
	var crop: Rect2 = PARTS[idx]
	var size := crop.size*w/crop.size.x
	var box := Rect2(p-size*.5,size)
	var cast:Vector3 = c.solar_cast if "solar_cast" in c else Art.Lighting.ORIGINAL
	if cast.z<0.:
		c.draw_texture_rect_region(WORKS,Rect2(box.position+Vector2(.045,.071)*w,size),crop,Color("#1b130ba6"))
	else:
		c.draw_texture_rect_region(WORKS,box.grow(2.),crop,Color("#15161578"))
		if cast.z>0.:
			var reach := Vector2(cast.x,cast.y)*minf(w*.12,21.)
			for i in range(1,6):
				c.draw_texture_rect_region(WORKS,Rect2(box.position+reach*(i*.2),size),crop,Color(.06,.08,.10,(.21-.017*i)*cast.z))
	c.draw_texture_rect_region(WORKS,box,crop,tint)


# Positive local X always points into the track. The beam at x=0 coincides
# with the simulated stop, including the mirrored stop at the mountain gate.
static func stop(c: CanvasItem, p: Vector2, inward: float) -> void:
	c.draw_set_transform(p,inward)
	c.draw_rect(Rect2(-43,-23,55,52),SHADOW)
	c.draw_rect(Rect2(-46,-26,51,52),DARK)
	c.draw_rect(Rect2(-44,-24,48,48),PIER)
	for y in [-14,14]:
		var a := Vector2(-42,y)
		var b := Vector2(4,y)
		c.draw_line(a,b,DARK,10)
		c.draw_line(a,b,Color("#a39379"),5)
		c.draw_line(a,Vector2(-6,-y),DARK,6,true)
		c.draw_line(a,Vector2(-6,-y),Color("#887765"),3,true)
		c.draw_rect(Rect2(-5,y-6,10,12),Color("#211e19"))
		c.draw_circle(Vector2(-39,y),2,EDGE)
	c.draw_rect(Rect2(-15,-28,15,56),Color("#1f1d18"))
	for j in 4:
		c.draw_line(Vector2(-13,-24+j*13),Vector2(-2,-18+j*13),Color("#eab653"),6,true)
	c.draw_rect(Rect2(-38,-11,10,22),DARK)
	c.draw_rect(Rect2(-37,-9,8,18),Color("#ce4e37"))
	c.draw_rect(Rect2(-35,-7,4,14),Color("#f4ddbd"))
	c.draw_circle(Vector2(-20,0),6,DARK)
	c.draw_circle(Vector2(-20,0),3.8,Color("#ff5e34"))
	c.draw_circle(Vector2(-21,-1),1.8,Color("#ffdea4"))
	c.draw_set_transform(Vector2.ZERO)


func _pave(area: Rect2) -> void:
	draw_rect(area,Color("#6b6257cc"))
	var count := Vector2i(ceilf(area.size.x/72),ceilf(area.size.y/62))
	var cell := area.size/Vector2(count)
	for i in count.x:
		for j in count.y:
			var at := area.position+Vector2(i,j)*cell
			var col := Color("#b6aa92").lerp(Color("#928b7f"),.45+.43*sin(7*i+3*j))
			draw_rect(Rect2(at+Vector2.ONE,cell-Vector2.ONE),Color(col,.6))
			draw_line(at,at+Vector2(cell.x,0),Color("#dfd1b32e"),1)


func _road(points: PackedVector2Array, wide := 68.0) -> void:
	for layer in [[wide+21,"#46382720"],[wide+10,"#423c3575"],[wide,"#777064b8"],[wide-7,"#958b79ac"]]:
		draw_polyline(points,Color(layer[1]),layer[0],true)
	for i in range(1,points.size()):
		var a := points[i-1]
		var b := points[i]
		var dir := a.direction_to(b)
		for side in [-1,1]:
			var shoulder: Vector2 = dir.orthogonal()*side*(wide*.5-4)
			draw_line(a+shoulder,b+shoulder,Color("#e1d0a76b"),2,true)
			draw_line(a+shoulder*.5,b+shoulder*.5,Color("#3b31241d"),9,true)
		if a.distance_to(b)>180:
			draw_dashed_line(a+dir*23,b-dir*23,MARK,2.4,19,true)


func _wall(a: Vector2, b: Vector2, step := 65.0) -> void:
	draw_line(a+Vector2(5,8),b+Vector2(5,8),SHADOW,11)
	draw_line(a,b,DARK,10)
	draw_line(a,b,Color("#978b73"),7)
	draw_line(a-Vector2(1,1),b-Vector2(1,1),EDGE,2)
	var n := ceili(a.distance_to(b)/step)
	for i in n+1:
		var q := a.lerp(b,float(i)/n)
		draw_rect(Rect2(q-Vector2(6,6),Vector2(12,12)),DARK)
		draw_rect(Rect2(q-Vector2(5,5),Vector2(9,9)),Color("#aea288"))


func _pipe(a: Vector2, b: Vector2, tint: Color) -> void:
	var up := (b-a).normalized().orthogonal()
	draw_line(a+Vector2(4,5),b+Vector2(4,5),SHADOW,14)
	draw_line(a,b,DARK,12)
	draw_line(a,b,tint,9)
	draw_line(a+up*2,b+up*2,EDGE,2)
	var count := ceili(a.distance_to(b)/63)
	for i in count:
		var q := a.lerp(b,(i+.5)/count)
		draw_line(q-up*6,q+up*6,DARK,5)
		draw_line(q-up*5,q+up*5,Color("#b7a180"),2)


func _valve(q: Vector2) -> void:
	draw_circle(q,11,DARK)
	draw_arc(q,8,0,TAU,16,Color("#ad543f"),3,true)
	for v in [Vector2(0,8),Vector2(8,0)]:
		draw_line(q-v,q+v,Color("#cf895d"),2,true)
	draw_circle(q,3,EDGE)


func _bank(y: float, side: int, count: int) -> void:
	var pipe := Color("#628480") if side<0 else Color("#a57c4e")
	var base := Vector2(0,y)
	var span := count*222
	var curb := y+side*90
	var back := y+side*314
	var start := Vector2(454,curb)
	var end := Vector2(454+span,back)
	_pave(Rect2(start,end-start).abs())
	_wall(start,Vector2(start.x,back))
	_wall(Vector2(start.x,back),end)
	_wall(end,Vector2(end.x,curb))
	_wall(start,Vector2(end.x,curb))
	for i in count:
		var x := 565+i*222
		var center := Vector2(x,y+side*202)
		draw_circle(center,104,Color("#423b2ea0"))
		draw_circle(center,100,Color("#caba9a8c"))
		Art.paint(self,"spill",center+Vector2(-63,side*38),217,Color("#39261298"))
		_pipe(Vector2(x,y+side*60),center,pipe)
		part(self,([0,1,1,0] if side<0 else [2,2,0])[i],center,189,Color("#ede6d8"))
	var run := Vector2(0,y+side*66)
	for off in [-9,9]:
		_pipe(run+Vector2(400,off),run+Vector2(565+(count-1)*222,off),pipe)
	for i in count:
		_valve(run+Vector2(565+i*222,side*9))
	# Both lines turn into the loading platform and run below the pump motors.
	for off in [-9,9]:
		var joint := Vector2(400+off,y+side*158)
		_pipe(Vector2(400+off,run.y+off),joint,pipe)
		_pipe(joint,Vector2(271,joint.y),pipe)
	_pave(Rect2(base+Vector2(64,-268 if side<0 else 44),Vector2(345,224)))
	Art.paint(self,"spill",base+Vector2(215,side*148),296,Color("#352a20aa"))
	part(self,6,base+Vector2(237,side*110),319)
	part(self,7,base+Vector2(393,side*172),122)
	for x in [90,398]:
		var drain := base+Vector2(x,side*91)
		draw_rect(Rect2(drain-Vector2(8,42),Vector2(16,84)),DARK)
		for j in 13:
			draw_line(drain+Vector2(-6,-38+6*j),drain+Vector2(6,-38+6*j),PIER,3)
	# Wheel-side containment channel and painted limit of the operating area.
	for j in [-1,1]:
		var at := base+Vector2(12,j*31)
		draw_line(at,at+Vector2(431,0),DARK,6)
		draw_line(at,at+Vector2(431,0),Color("#978871"),3)
		draw_dashed_line(at+Vector2(0,j*8),at+Vector2(431,j*8),MARK,3,18,true)


func _roundabout(q: Vector2, radius: float, road: float) -> void:
	draw_circle(q,radius+road*.5+5,Color("#40372e85"),true,-1,true)
	draw_circle(q,radius+road*.5,Color("#978b79dc"),true,-1,true)
	Art.paint(self,"cracks",q,169,Color("#7566548a"))
	for d in [-10,9]: draw_arc(q,radius+d,-PI*.9,PI*.9,54,Color("#49392232"),7,true)
	draw_circle(q,radius-road*.5,Color("#665d4d"),true,-1,true)
	for i in 11: draw_circle(q+Vector2.from_angle(i*.572)*27,5,Color("#b7a88b"))
	draw_arc(q,radius-road*.5+3,0,TAU,48,MARK,2.5,true)
	draw_arc(q,radius+road*.5-4,-PI+.34,PI-.34,48,Color("#e6d5ae66"),2,true)
	_lamp(q)


func _lamp(q: Vector2) -> void:
	Art.Lighting.pole(self,q,Vector2(25,28),SHADOW,5,solar_cast)
	if solar_cast.z<0.:draw_circle(q+Vector2(26,31),8,SHADOW)
	draw_circle(q,8,DARK)
	draw_circle(q,6,Color("#84745a"))
	draw_line(q,q+Vector2(-8,9),DARK,4,true)
	draw_circle(q+Vector2(-8,9),6,DARK)
	draw_circle(q+Vector2(-8,9),4,Color("#f1d79e"))


func _dispatch() -> void:
	# The road to the northern tank house crosses the *straight* headshunt
	# beyond the furthest occupied position. Keep the grid clear of the switch.
	var f := gate+Vector2(235,-438)
	draw_set_transform(f)
	_road([Vector2(893,438),Vector2(1257,438),Vector2(1324,419),
		Vector2(1362,366),Vector2(1362,-92),Vector2(1338,-174),
		Vector2(1290,-207),Vector2(475,-207),Vector2(425,-155),
		Vector2(398,-143),Vector2(-957,-143)],49)
	for j in [-1,1]:
		var post := Vector2(1362+j*41,j*72)
		draw_rect(Rect2(post-Vector2(9,9),Vector2(18,18)),DARK)
		for flip in [-1,1]:
			var d := Vector2(12,12*flip)
			draw_line(post-d,post+d,Color("#f4ddbe"),5,true)
			draw_line(post-d*.65,post+d*.65,Color("#ad5333"),4,true)
		var plank := Vector2(1362,j*32)
		draw_rect(Rect2(plank-Vector2(31,15),Vector2(62,30)),DARK)
		for i in 5:
			draw_line(plank+Vector2(-29,i*6-13),plank+Vector2(29,i*6-13),Color("#917d5d"),4)
		draw_line(Vector2(1339,j*84),Vector2(1385,j*84),MARK,4)
	# The northern hydrant now shares a pipe gallery with the boiler house.
	for dy in [-7,7]:
		_pipe(Vector2(-655,-353+dy),Vector2(342,-353+dy),Color("#827661"))
	_pave(Rect2(-1084,-169,162,75))
	part(self,8,Vector2(-1003,-132),103)
	_wall(Vector2(495,-279),Vector2(975,-279))
	_wall(Vector2(1190,-279),Vector2(1297,-279))
	_road([Vector2(1100,-207),Vector2(1100,-355)],49)
	_wall(Vector2(1015,375),Vector2(1280,375))
	_pave(Rect2(551,-435,642,143))
	part(self,4,Vector2(664,-371),196)
	part(self,5,Vector2(880,-373),178)
	_pipe(Vector2(696,-364),Vector2(875,-364),Color("#958269"))
	part(self,7,Vector2(774,-364),103)
	part(self,8,Vector2(1100,-354),103)
	part(self,8,Vector2(1027,425),103)
	_pave(Rect2(-265,176,394,68))
	_road([Vector2(-235,219),Vector2(14,219),Vector2(107,205),Vector2(253,205)],39)
	_wall(Vector2(-251,176),Vector2(104,176))
	Art.paint(self,"crates",Vector2(-176,211),41)
	Art.paint(self,"lift",Vector2(-97,209),69)
	for pos in [Vector2(1277,378),Vector2(1285,-233),Vector2(472,-287),Vector2(-261,205)]: _lamp(pos)
	draw_set_transform(Vector2.ZERO)


var solar_cast := Art.Lighting.ORIGINAL

func _process(_dt:float) -> void:
	Art.Lighting.sync_site(self,get_parent().sun,3100.)

	for child in get_children():
		if child is Crew and child.solar_cast != solar_cast:
			child.solar_cast = solar_cast
			child.queue_redraw()

func _draw() -> void:
	# Trucks enter below the relay house, circle the buffers and turn on
	# the island. No road or pipe crosses the shunting fan.
	_dispatch()
	var middle := spacing*.5
	var south := spacing+405
	_road([Vector2(-136,-155),Vector2(-136,south-68),Vector2(-112,south-19),
		Vector2(-60,south),Vector2(gate.x-165,south),gate+Vector2(-66,762),
		gate+Vector2(0,662),gate])
	_wall(gate+Vector2(-58,300),gate+Vector2(-58,598))
	_wall(Vector2(gate.x+58,gate.y+151),Vector2(gate.x+58,gate.y+598))
	_pave(Rect2(gate+Vector2(-248,150),Vector2(209,161)))
	part(self,4,gate+Vector2(-147,221),141)
	part(self,8,Vector2(2180,south),102)
	for post in [gate+Vector2(-61,132),gate+Vector2(61,132)]: _lamp(post)
	_road([Vector2(-136,middle),Vector2(1086,middle)],59)
	_roundabout(Vector2(1148,middle),61,59)
	_road([Vector2(-136,-104),Vector2(-101,-169),Vector2(-48,-190),Vector2(113,-190)],54)
	_pave(Rect2(-45,-251,195,118))
	_pave(Rect2(-54,453,181,207))
	_road([Vector2(-136,569),Vector2(62,569)],51)
	_road([Vector2(1232,south),Vector2(1315,spacing+313),Vector2(1729,spacing+313),Vector2(1810,south)],59)
	_wall(Vector2(-195,-220),Vector2(-195,676))
	_wall(Vector2(-98,804),Vector2(1241,804))
	_wall(Vector2(1400,804),Vector2(1910,804))
	_bank(0,-1,4)
	_bank(spacing,1,3)
	# Dispatch office, sheltered meter skid and a second truck loading bay.
	part(self,4,Vector2(33,-196),141)
	part(self,4,Vector2(45,505),142)
	part(self,8,Vector2(26,581),101)
	part(self,8,Vector2(1375,spacing+313),108)
	part(self,4,Vector2(1725,spacing+176),222)
	part(self,5,Vector2(1377,spacing+172),221)
	for dy in [-9,9]:
		_pipe(Vector2(1094,spacing+173+dy),Vector2(1307,spacing+173+dy),Color("#997a5c"))
		_pipe(Vector2(1459,spacing+173+dy),Vector2(1660,spacing+173+dy),Color("#997a5c"))
	part(self,7,Vector2(1190,spacing+174),134)
	for q in [Vector2(-9,99),Vector2(932,242),Vector2(119,645),Vector2(1740,spacing+301)]:
		Art.paint(self,"fuel",q,62)
	for pos in [Vector2(155,90),Vector2(476,243),Vector2(1353,64),Vector2(550,south-49),Vector2(2500,south)]:
		Art.paint(self,"cracks",pos,216,Color("#6f604a7a"))
	for post in [Vector2(-86,63),Vector2(-86,406),Vector2(832,89),Vector2(1475,spacing+266),Vector2(2357,south+43)]:
		_lamp(post)
	for i in [0,1]:
		var row: int = 85+166*i
		_pave(Rect2(305,row-28,403,56))
		for j in 4:
			var q := Vector2(367+j*91,row)
			draw_line(q+Vector2(-37,-21),q+Vector2(-37,21),MARK,3)
			if i==0:
				if j==2: continue
				Art.paint(self,["ties","crates","bags","crates"][j],q,58)
			elif j==0: part(self,8,q,99)
			elif j==2: Art.paint(self,"lift",q,65)
			elif j==3: Art.paint(self,"ties",q,56)
		Art.paint(self,"cracks",Vector2(471,row),154,Color("#66574e66"))
