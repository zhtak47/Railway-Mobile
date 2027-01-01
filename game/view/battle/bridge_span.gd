extends Node2D

# The running rails remain the track shader's own.
const Solar := preload("res://view/battle/bridge_solar.gd")
const GRAIN := preload("res://assets/field/earth.png")
const SOOT := Color("#252725")
# Camera-facing thickness, not a cast-shadow direction.
const DEPTH := Vector2(4, 9)
var solar := Solar.new()
var _detail := true
var bevels_enabled := true:
	set(value):
		bevels_enabled = value
		set_sun(solar.sun,_detail)
var _bounds := Rect2()
var bank: Node2D
var line: PackedVector2Array
var normals := PackedVector2Array()
var timber: bool
var port: bool
var radius: float
var stride: int
var in_water: Callable


func _init(points: PackedVector2Array, style: String, spacing: int) -> void:
	line = points
	port = style == "port"
	timber = not port and style != "concrete"
	radius = 67.0 if port else 35.0
	stride = spacing
	for i in line.size():
		var tangent := line[mini(i+1,line.size()-1)] - line[maxi(0,i-1)]
		normals.append(-tangent.normalized().orthogonal())
	z_as_relative = false
	z_index = 20 if port else 21
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var guards := Node2D.new()
	guards.z_as_relative = false
	guards.z_index = 23
	guards.draw.connect(_guards.bind(guards))
	add_child(guards)
	var box := Rect2(line[0],Vector2.ZERO)
	for p in line:
		box = box.expand(p)
	_bounds = box.grow(radius+Solar.MAX_REACH+48.)


func set_sun(cast: Vector3, materials: bool = true) -> void:
	_detail = materials
	if solar.update(cast,materials and bevels_enabled):
		set_process(true)


func _process(_dt:float) -> void:
	if not is_visible_in_tree():return
	var view := get_global_transform_with_canvas().affine_inverse()*get_viewport_rect()
	if not _bounds.intersects(view):return
	queue_redraw()
	if bank:bank.queue_redraw()
	set_process(false)


func _offset(distance: float, shift := Vector2.ZERO) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in line.size():
		points.append(line[i] + normals[i]*distance + shift)
	return points


func _guards(c: Node2D) -> void:
	for side: int in [-1,1]:
		var rail := _offset(4.55*side)
		# Both rails turn away from the wheel flanges as they leave the deck.
		for k in [0,-1]:
			var n := normals[k]
			var outward := n.orthogonal() * (-1 if k == 0 else 1)
			for bend in [Vector2(13,4.55), Vector2(24,3.8), Vector2(51,0.95)]:
				var p: Vector2 = line[k] + outward*bend.x + n*side*bend.y
				if k == 0:
					rail.insert(0,p)
				else:
					rail.append(p)
		c.draw_polyline(rail,Color("#211f1c"),3.5,true)
		c.draw_polyline(rail,Color("#83624a"),2.05,true)
		c.draw_polyline(rail,Color("#c3ae8f"),0.95,true)


func _draw() -> void:
	var width := radius*2
	var girder := Color("#4d605f") if port else (Color("#65472f") if timber else Color("#60665c"))
	if solar.sun.z < 0.0:
		draw_polyline(_offset(0,Vector2(11,21)), Color("#14212332"), width+15, true)
		draw_polyline(_offset(0,Vector2(10,19)), Color("#141e2260"), width+5, true)
	elif solar.sun.z > 0.0:
		var cast := solar.offset(19.0 if port else (13.0 if timber else 16.0))
		draw_polyline(_offset(0,cast),solar.shadow(.17),width+12,true)
		draw_polyline(_offset(0,cast*.94),solar.shadow(.36),width+4,true)
	for i in range(stride >> 1,line.size()-3,stride):
		_pier(line[i],normals[i])
	for i in [0,-1]:
		_abutment(line[i],normals[i],-1 if i == 0 else 1)
	draw_polyline(_offset(0,DEPTH), SOOT, width+3, true)
	draw_polyline(_offset(0,DEPTH*0.67), girder.darkened(.43), width+2, true)
	draw_polyline(line, SOOT, width+3, true)
	draw_polyline(line, Color("#4a3b32") if timber else Color("#454541"), width, true)
	for side: int in [-1,1]:
		_walkway(side,girder)
	draw_polyline(line,Color("#2d2a23"),40,true)
	# Deep transverse ties seat the running rails and the inner guards together.
	for i in range(1,line.size()-1):
		var p := line[i]
		var n := normals[i]
		var a := p - n*19
		var b := p + n*19
		var t := n.orthogonal()
		var tone := Color("#5f4935").lightened(.065*sin(i*14.7)+.03)
		draw_line(a,b,tone,7.5,true)
		draw_line(a-t*3,b-t*3,Color("#c2a278a4"),1.2,true)
		for side: int in [-1,1]:
			draw_line(p+n*side*7,p+n*side*14,Color("#292824"),5.6,true)
			draw_line(p+n*side*12.3,p+n*side*13.5,Color("#b2a282"),1.8,true)
	_grain()


func _walkway(side: int, girder: Color) -> void:
	var edge := radius-2.5
	var walk := 36.0 if port else edge
	var plank := Color("#816447") if timber or port else Color("#898777")
	var flange := Color("#805c39") if timber else girder
	var walk_line := _offset(side*(walk+18)*.5)
	if solar.materials:
		solar.rim(self,walk_line,normals,side,plank,walk-18)
	else:
		draw_polyline(walk_line, plank, walk-18, true)
	for i in range(1,line.size()-1):
		var p := line[i]
		var n := normals[i]*side
		var t := normals[i].orthogonal()
		if timber or port or i%5 == 0:
			draw_line(p+n*20,p+n*walk,Color("#302922a3"),1.7,true)
			draw_line(p+n*20+t*1.4,p+n*walk+t*1.4,Color("#dfc99b75"),1.0,true)
		if i%5 == 0:
			if solar.sun.z > 0.0:
				var cast := solar.offset(1.8)
				draw_line(p+n*28+cast,p+n*(radius+3)+cast,solar.shadow(.43),4.5,true)
			draw_line(p+n*28,p+n*(radius+3),SOOT,5.3,true)
			draw_line(p+n*28,p+n*(radius+3),girder.lightened(.12),3.1,true)
			if solar.materials:
				solar.bevel(self,p+n*28,p+n*(radius+3),girder,3.1)
	if port:
		draw_polyline(_offset(side*49),Color("#263335"),23,true)
		draw_polyline(_offset(side*51),Color("#394847"),9,true)
		for i in range(0,line.size()-3,3):
			var inner := i%2 == 0
			var a := line[i] + normals[i]*side*(39 if inner else 60)
			var b := line[i+3] + normals[i+3]*side*(60 if inner else 39)
			if solar.sun.z > 0.0:
				var cast := solar.offset(2.6)
				draw_line(a+cast,b+cast,solar.shadow(.58),5.3,true)
			_beam(a,b,girder,4.3)
			var t := normals[i].orthogonal()
			draw_line(a-t*4,a+t*4,Color("#78644e") if i%4 == 0 else Color("#51605c"),5,true)
		draw_polyline(_offset(side*37),Color("#312d27"),6,true)
		for i in range(0,line.size()-1,2):
			var p := line[i] + normals[i]*side*37
			var t := normals[i].orthogonal()
			draw_line(p-t*4-normals[i]*2,p+t*4+normals[i]*2,Color("#c09449"),3.5,true)
	draw_polyline(_offset(side*21),SOOT,4.3,true)
	draw_polyline(_offset(side*21),flange.lightened(.12),2.1,true)
	draw_polyline(_offset(side*edge),SOOT,7.5,true)
	draw_polyline(_offset(side*edge),flange,5.0,true)
	if solar.materials:
		solar.rim(self,_offset(side*(edge+1.5)),normals,side,flange.lightened(.09),1.5)
		solar.rim(self,_offset(side*(edge-1.5)),normals,-side,flange.lightened(.09),1.5)
	else:
		draw_polyline(_offset(side*edge,-Vector2.ONE),flange.lightened(.36),1.3,true)
	for i in range(0,line.size(),5):
		var p := line[i] + normals[i]*side*edge
		draw_line(p-DEPTH*.52,p+DEPTH*.16,SOOT,3.7,true)
		var post := solar.face(flange,normals[i]*side) if solar.materials else flange.lightened(.22)
		draw_line(p-DEPTH*.52,p,post,1.9,true)
	draw_polyline(_offset(side*edge,-DEPTH*.52),SOOT,2.7,true)
	if solar.materials:
		solar.rim(self,_offset(side*edge,-DEPTH*.52),normals,side,flange.lightened(.12),1.3)
	else:
		draw_polyline(_offset(side*edge,-DEPTH*.52),flange.lightened(.35),1.1,true)


# UVs use the same weathering texture as the track bed. Each quad shares its
# end with the next one, even where the salt bridge changes edge at the jetty.
func _grain() -> void:
	var a := _offset(-radius)
	var b := _offset(radius)
	for i in line.size()-1:
		var quad := PackedVector2Array([a[i],a[i+1],b[i+1],b[i]])
		_weather(quad,Color("#b4a78a42"))


func _weather(face: PackedVector2Array, tint: Color) -> void:
	var uv := PackedVector2Array()
	for p in face:
		uv.append(p/73.0)
	draw_colored_polygon(face,tint,uv,GRAIN)


func _beam(a: Vector2, b: Vector2, color: Color, w: float) -> void:
	draw_line(a,b,SOOT,w+3,true)
	draw_line(a,b,color,w,true)
	if solar.materials:
		solar.bevel(self,a,b,color.lightened(.04),w)
	else:
		draw_line(a-Vector2.ONE,b-Vector2.ONE,color.lightened(.24),1.4,true)


func _pier(p: Vector2, n: Vector2) -> void:
	var t := n.orthogonal()
	for side: int in [-1,1]:
		var out := n*side
		var base := p+out*(radius-3)
		if timber:
			var pile := base + out*10
			if solar.sun.z > 0.0:
				draw_line(pile,pile+solar.offset(7.0),solar.shadow(.42),9,true)
			_beam(base-out*9,pile,Color("#655139"),8)
			_beam(base-t*22,pile,Color("#624a34"),4)
			_beam(base+t*22,pile,Color("#694b30"),4)
			draw_line(pile+DEPTH,pile,Color("#3e3529"),8,true)
			draw_line(pile-t*4,pile+t*4,solar.face(Color("#a08964"),out),5,true)
			continue
		var stone := Color("#857c66") if port else Color("#848274")
		var tip := base + out*(33 if port else 26)
		if port and in_water.call(tip):
			_ripples(tip, t, out)
		var a := base-t*21
		var b := base+t*21
		var c := tip+t*15-out*10
		var d := tip-t*15-out*10
		if solar.sun.z > 0.0:
			var cast := solar.offset(11.0 if port else 9.0)
			draw_colored_polygon(PackedVector2Array([a+cast,b+cast,c+cast,tip+cast,d+cast]),solar.shadow(.42))
		for shift in [DEPTH*1.7, DEPTH, Vector2.ZERO]:
			if shift == DEPTH*1.7 and solar.sun.z >= 0.0: continue
			var color := Color("#16232763") if shift == DEPTH*1.7 else (solar.face(stone,out) if shift == Vector2.ZERO else stone.darkened(.55))
			var face := PackedVector2Array([a+shift,b+shift,c+shift,tip+shift,d+shift,a+shift])
			draw_colored_polygon(face,color)
			draw_polyline(face,Color("#292824bd"),2.1,true)
		_weather(PackedVector2Array([a,b,c,tip,d]),Color("#d5cbb08c"))
		if solar.materials:
			var rim := PackedVector2Array([a,d,tip,c,b])
			for i in 4:
				var normal := -rim[i].direction_to(rim[i+1]).orthogonal()*side
				draw_line(rim[i],rim[i+1],solar.face(stone.lightened(.06),normal),2.2,true)
		else:
			draw_polyline(PackedVector2Array([a,d,tip,c]),stone.lightened(.35),2.1,true)
		for i in 3:
			var q := base+out*(i+1)*5
			draw_line(q-t*(18-i),q+t*(18-i),Color("#38373394"),1.1,true)
			var joint := q+t*(10 if i%2 else -10)
			draw_line(joint,joint+out*5,Color("#383733ac"),1.4,true)
		_beam(base-out*8,base+out*14,Color("#60523e"),19)
		_beam(base-out*5-t*11,base-out*5+t*11,Color("#525550"),10)


func _ripples(tip: Vector2, t: Vector2, out: Vector2) -> void:
	var foot := tip + (DEPTH if DEPTH.dot(out) > 0 else Vector2.ZERO)
	for side: int in [-1,1]:
		var edge := t*side*15 - out*10
		for i in 2:
			var jitter := sin(tip.x + side*tip.y + i*7.1)
			var a := foot + out*(3.2+i*5+jitter) + edge*(.14+.13*jitter+i*.18)
			var b := a + edge*(.43+jitter*.14)
			if in_water.call(a) and in_water.call(b):
				draw_line(a,b,Color("#d4efe46e") if i == 0 else Color("#d6f4f13a"),1.4,true)


func _abutment(p: Vector2, n: Vector2, side: int) -> void:
	var t := n.orthogonal()*side
	var stone := Color("#897e69") if timber else Color("#938e7d")
	for sign_y: int in [-1,1]:
		var out := n*sign_y
		var a := p+out*16
		var b := p+out*(radius+10)
		var c := b+t*34-out*(18 if port else 10)
		# Sloped return walls retain the fill on both sides of the approach.
		if solar.sun.z < 0.0:
			draw_line(a+DEPTH,b+DEPTH,Color("#24201c95"),35,true)
			draw_line(b+DEPTH,c+DEPTH,Color("#2929218c"),17,true)
		elif solar.sun.z > 0.0:
			var cast := solar.offset(5.5)
			draw_line(a+cast,b+cast,solar.shadow(.46),30,true)
			draw_line(b+cast,c+cast,solar.shadow(.40),15,true)
		var toe := a+t*47+out*2
		var shoulder := PackedVector2Array([a,b,c,toe])
		var shade := Color("#514c40dc")
		var fade := Color("#514c4000")
		draw_polygon(shoulder,PackedColorArray([shade,shade,fade,fade]))
		# Seed the two embankments independently. Leave the game's RNG untouched.
		var stones := RandomNumberGenerator.new()
		stones.seed = hash([p,sign_y])
		for i in (78 if port else 36):
			var u := stones.randf_range(.03,.91)
			var q := a.lerp(b,u).lerp(toe.lerp(c,u),stones.randf_range(.16,1.16))
			var size := stones.randf_range(.6,1.65)
			var end := q+Vector2.from_angle(stones.randf()*TAU)*size
			draw_line(q+Vector2.ONE,end+Vector2.ONE,Color("#28242283"),size+.35,true)
			draw_line(q,end,stone.darkened(stones.randf_range(.0,.5)),size,true)
		_beam(a,b,stone,24)
		_beam(b,c,stone.darkened(.1),11)
		for i in range(1,4):
			var joint := b.lerp(c,i*.25)
			draw_line(joint-out*6,joint+out*6,Color("#302b248e"),1.2,true)
		for i in range(0,int(radius)-7,9):
			var q := a+out*i
			draw_line(q-t*12,q+t*12,Color("#3d3b357c"),1.4,true)
		var shoe := b-out*11
		_beam(shoe-t*11,shoe+t*7,Color("#534c3d"),10)
		for k in 2:
			var mark := shoe+t*(k*8-6)
			draw_line(mark-out*4,mark+out*4+t*3,Color("#e2bc75"),3,true)
