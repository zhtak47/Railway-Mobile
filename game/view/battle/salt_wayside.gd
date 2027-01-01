extends Node2D

# All positions are in train units. Only the neighbour cells of the camera are submitted.
const Land := preload("res://view/battle/grand_landscape.gd")
const Assets := preload("res://view/battle/field_sites.gd")
const Places := preload("res://view/battle/salt_landmarks.gd")
const Kit := preload("res://view/battle/field_kit.gd")
const Battle := preload("res://sim/mission/salt_battle.gd")
const Span := preload("res://view/battle/bridge_span.gd")
const Surface := preload("res://view/battle/salt_surface.gd")
const OUTCROPS := preload("res://assets/salt/salt_outcrops.png")
const EARTH := preload("res://assets/field/earth.png")
const RELAY := "res://assets/salt/relay.svg"
const BLOCK := 720.0
const CLEAR := 160.0
const DEPOTS := ["hut","tent","ties","shed","logs","bags","fence","scrap","tents","crates"]
const DAMAGE := ["ash","cracks","gouge","deadwood","spill","brick","mud"]
var rng := RandomNumberGenerator.new()
var sun := preload("res://view/battle/light_geometry.gd").ORIGINAL
var table := {}
var solar_cast: Vector3:
	get:return sun
var bridge_spans: Array[Span] = []
var bridge_sun := preload("res://view/battle/light_geometry.gd").ORIGINAL
var bridge_materials := true
var poles := {}
var clearance := {}
var reserved := {}
var bounds := Rect2i()
var stations := {}
var bays := []
var stains := []
var winches := []
var bridge := []
var tracks := {}
var stock: SpriteAtlasCache
var brushes := {}
var surface: Surface
var habitats: Image
var platform: Texture2D
var bridges_mounted := false
var relay: Texture2D
var pumps := {"oil21":3, "oil24":5}
var limits := []


func _bin(p: Vector2, pitch: float) -> Vector2i:
	return Vector2i((p/pitch).floor())


func _clear(p: Vector2, radius: float) -> bool:
	var lo := _bin(p-Vector2.ONE*radius,CLEAR)
	var hi := _bin(p+Vector2.ONE*radius,CLEAR)
	for i in range(lo.x,hi.x+1):
		for j in range(lo.y,hi.y+1):
			var cell := Vector2i(i,j)
			if clearance.has(cell):
				for q: Vector2 in clearance[cell]:
					if q.distance_squared_to(p) < radius*radius: return false
	return true


func reserve(p: Vector2, span: Vector2) -> void:
	# Include pads in adjacent cells so a single lookup covers the largest random prop.
	var area := Rect2(p-span*0.5,span)
	var lo := _bin(area.position-Vector2(180,180),BLOCK)
	var hi := _bin(area.end+Vector2(180,180),BLOCK)
	for x in range(lo.x,hi.x+1):
		for y in range(lo.y,hi.y+1):
			var cell := Vector2i(x,y)
			if not reserved.has(cell): reserved[cell] = []
			reserved[cell].append(area)


func _dry(p: Vector2) -> bool:
	return Rect2(Vector2.ZERO,Surface.MAP).has_point(p) and surface.kind(p) in [Surface.GROUND,Surface.SHORE]


func _room(p: Vector2, half: float) -> bool:
	for area: Rect2 in reserved.get(_bin(p,BLOCK),[]):
		if area.grow(half).has_point(p): return false
	if not _dry(p) or not _clear(p,half+39):
		return false
	if half>42:
		for d in [Vector2.LEFT,Vector2.RIGHT,Vector2.DOWN,Vector2.UP]:
			if not _dry(p+d*half): return false
	return true


func _add(p: Vector2, id: String, w: float, rot := 0.0, col := 0, lit := 1.0) -> void:
	var cell := _bin(p,BLOCK)
	if not table.has(cell): table[cell] = []
	table[cell].append([p,id,w,rot,col,lit])


func fixture(p: Vector2,id: String,w: float) -> void:
	# The two horizontal loading sheds are twice as long as they are deep.
	# Test the long footprint, not a 300-unit disc that would mask the north shed.
	if id in ["oil21","oil24"]:
		for dx in [-108,0,108]:
			if not _clear(p+Vector2(dx,0),121): return
		_add(p,id,w)
		return
	if _clear(p,w*0.52+35):
		_add(p,id,w)


func stain(p: Vector2, mark: String, w: float) -> void:
	stains.append([p,mark,w])


func bay(p: Vector2, span: Vector2) -> void:
	bays.append(Rect2(p-span*0.5,span))


func _strip(style: int, pts: PackedVector2Array, width: float) -> void:
	var path := Line2D.new()
	path.points = pts
	path.width = width
	path.texture = EARTH
	path.texture_mode = Line2D.LINE_TEXTURE_STRETCH
	path.material = brushes[style]
	path.z_index = -1 if style==Land.BALLAST else -2
	add_child(path)


func apron(area: Rect2) -> void:
	surface.apron(area)
	var mid := Vector2(0,area.size.y*0.5)
	_strip(Land.APRON,[area.position+mid,area.end-mid],area.size.y)


func ruts(start: Vector2, finish: Vector2, width: float) -> void:
	_strip(Land.RUTS,[start,finish],width)


func setup(s) -> void:
	z_index = -8
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if Land.grove == null: Land.grove = Land._cutouts()
	platform = load("res://assets/salt/platform.svg")
	if ResourceLoader.exists(RELAY): relay = load(RELAY)
	surface = Surface.new(s)
	habitats = surface.habitats
	var noise := FastNoiseLite.new()
	noise.seed = 813
	noise.frequency = 0.022
	var grain := ImageTexture.create_from_image(noise.get_seamless_image(256,256))
	for style in [Land.APRON,Land.RUTS,Land.BALLAST]:
		var brush := ShaderMaterial.new()
		brush.shader = preload("res://view/battle/salt_apron.gdshader") if style==Land.APRON else Land.SURFACE_SHADER
		if style!=Land.APRON: brush.set_shader_parameter("surface",style)
		brush.set_shader_parameter("grain",grain)
		brush.set_shader_parameter("earth",EARTH)
		brushes[style] = brush
	for e in s.graph.edges.values():
		var pts := PackedVector2Array()
		for i in range(0,e.pts.size(),3):
			var p: Vector2 = e.pts[i]
			var cell := _bin(p,CLEAR)
			if not clearance.has(cell): clearance[cell] = []
			clearance[cell].append(p)
			pts.append(p)
		if pts[-1]!=e.pts[-1]: pts.append(e.pts[-1])
		# Leave no visible ballast or poles to give away the hidden branch.
		if not e.id.ends_with("!"):
			_strip(Land.BALLAST,pts,109)
	if "depots" in s:
		for depot: Dictionary in s.depots.values():
			reserve(depot.pose.pos,Vector2(940,940))
	for b: Dictionary in s.structures.parts:
		reserve(b.pos,Vector2.ONE*(b.size.length()+52))
	Places.place(self,s)
	_station_limits(s.graph)
	bridge = surface.bridge
	for piece in bridge:
		if not piece[3].ends_with("!"): reserve(piece[0],Vector2(168,168))
	for e in s.graph.edges.values():
		if e.id.ends_with("!"): continue
		rng.seed = hash(e.id)+346923
		_corridor(s.graph,e)
	# The GPU retains the shared pigment texture. The placement indices are setup-only.
	reserved.clear()
	clearance.clear()
	habitats = null


func _station_limits(graph: SimTrackGraph) -> void:
	# Use the same radii and yard exemption as SaltBattle._in_safe. At forks the
	# far shoulder of the neighbouring track may also be inside the same limit.
	for id: String in Battle.SAFE_NODES:
		var center: Vector2 = graph.nodes[id].pos
		var radius := float(Battle.SAFE_NODES[id])
		for edge: Dictionary in graph.edges.values():
			if String(edge.id).contains("yard"): continue
			var pts: PackedVector2Array = edge.pts
			if pts[0].distance_to(center) > radius+edge.length: continue
			var was_in := pts[0].distance_squared_to(center)<=radius*radius
			for i in range(1,pts.size()):
				var inside := pts[i].distance_squared_to(center)<=radius*radius
				if was_in == inside: continue
				was_in = inside
				var a := pts[i-1] if inside else pts[i]
				var b := pts[i] if inside else pts[i-1]
				var at := Geometry2D.segment_intersects_circle(a,b,center,radius)
				if at<0.0: continue
				var axis := a.direction_to(b)
				var point := a.lerp(b,at)
				for side: int in [-1,1]:
					# Keep the sign off the active platform, trolley or hose guide.
					var offset: Vector2 = axis.orthogonal()*side
					# A 站咽喉的南侧有调车线，北牌沿真实站界退到弯线外。
					if id=="A" and offset.y>0: continue
					if id in ["B","D"] and offset.y<0: continue
					if id=="C" and offset.y>0: continue
					var reach := 86 if id in ["B","C","D"] else 66
					if id=="A": reach = 112
					var post := point+offset*reach
					if not _clear(post,51): continue
					# Parallel approaches at X and F share a centre board.
					if limits.any(func(other): return post.distance_squared_to(other.post)<64*64): continue
					limits.append({"edge":edge.id,"station":id,"at":point,"post":post,"axis":axis})
					reserve(post,Vector2(96,96))


func _corridor(graph: SimTrackGraph, e: Dictionary) -> void:
	# Break the wire at roads, protected areas and crossings. Do not carry it across
	# the inside of a tight curve just because both pole positions are clear.
	var last := Vector2.ZERO
	var side := 1 if rng.randi()%2 else -1
	for at in range(230,int(e.length)-180,286):
		var sample := graph.sample_raw_edge(e.id,at)
		var normal := Vector2.DOWN.rotated(sample.angle)*side
		var foot: Vector2 = sample.pos+normal*96
		if not _room(foot,19):
			last = Vector2.ZERO
			continue
		if last!=Vector2.ZERO and not _room((foot+last)*0.5,17):
			last = Vector2.ZERO
		var cell := _bin(foot,BLOCK)
		if not poles.has(cell): poles[cell] = []
		poles[cell].append([foot,normal,last])
		last = foot
	var at := 50.0
	while at<e.length:
		var loc := graph.sample_raw_edge(e.id,at)
		var tangent := Vector2.from_angle(loc.angle)
		var normal := tangent.orthogonal()*(1 if rng.randi()%2 else -1)
		var spot: Vector2 = loc.pos
		var base := spot+normal*rng.randf_range(185,668)
		at += rng.randf_range(94,216)
		var roll := rng.randf()
		var district := surface.exposure_at(spot)
		var salt := district.b>.32
		var wet := district.g>.25
		if salt:
			if roll<.57: _scree(base,tangent)
		elif wet:
			if roll<.15: _scree(base,tangent)
			elif roll<.90: _copse(base,tangent)
		elif roll<0.12:
			_shed(base,tangent)
		elif roll<.23:
			_craters(base,tangent)
		elif roll<(.91 if district.a>.42 else .66):
			_scree(base,tangent)
		else:
			_copse(base,tangent)
		# Grass and shale occur in ragged runs along both ballast shoulders.
		for direction: int in [-1,1]:
			var verge := spot+normal*rng.randf_range(75,164)*direction
			for j in (1 if salt else rng.randi_range(2,5)):
				var p := verge + tangent*rng.randf_range(-67,67)+normal*rng.randf_range(-27,27)
				var w := rng.randf_range(21,57)
				if _room(p,w*.51):
					_add(p,"1" if rng.randf()<.78 else "2",w,0,rng.randi()%3,rng.randf_range(.72,1.0))


func _shed(p: Vector2, tangent: Vector2) -> void:
	var w := rng.randf_range(105,164)
	if not _room(p,w*.69): return
	var a := tangent.angle()
	var kind: String = DEPOTS[rng.randi()%DEPOTS.size()]
	_add(p,"mud",w*1.44,a,0,.9)
	_add(p,kind,w,a)
	reserve(p,Vector2.ONE*w*1.21)
	var q := p+tangent*(w*.51+70)
	if _room(q,44):
		_add(q,"crates" if rng.randf()<.5 else "sacks",74,a)
		reserve(q,Vector2(75,75))


func _craters(p: Vector2,tangent: Vector2) -> void:
	if not _room(p,108): return
	_add(p,DAMAGE[rng.randi()%DAMAGE.size()],213,tangent.angle())
	for j in rng.randi_range(3,6):
		var q := p+tangent*rng.randf_range(-136,136)+tangent.orthogonal()*rng.randf_range(-66,66)
		var width := rng.randf_range(47,127)
		if _room(q,width*.52):
			_add(q,"3",width,0,0 if j%2==0 else 3,rng.randf_range(.72,.99))
	if rng.randf()<.31:
		_add(p,"wreck" if p.x>37000 else "scrap",104,tangent.angle()+.51)
		reserve(p,Vector2(120,120))


# Grow groups along the local bedding plane. Reserve a yard footprint only
# for the main pile, so gravel fans and small scrub can overlap each other.
func _scree(p: Vector2, tangent: Vector2) -> void:
	var texel := Vector2i(p/31.5)
	if not Rect2i(Vector2i.ZERO,habitats.get_size()).has_point(texel): return
	var region := habitats.get_pixelv(texel)
	var brine := surface.exposure_at(p).b>.32
	var rocky := region.g>.17 or p.y<9600 or p.x>53000
	var crown := 2
	if brine:
		crown = 5 if rng.randf()<.19 else 1
	elif rocky:
		crown = 4 if rng.randf()<.51 else 0
	elif region.r>.26 or region.b>.28:
		crown = 3
	var width := rng.randf_range(131,244) if crown!=2 else rng.randf_range(87,156)
	if not _room(p,width*.53): return
	var angle := rng.randf_range(-.55,.55)
	var axis := Vector2.from_angle(angle-.74) if rocky else tangent
	var light := rng.randf_range(.79,.98)
	if crown==3:
		_add(p,"0",width*.88,angle,posmod(int(p.x/31.0),4),light)
	else:
		_add(p,"scree",width,0.0 if crown==5 else angle,crown,light)
	for j in rng.randi_range(2,6):
		var q := p + axis*rng.randfn(0,width*.77) + axis.orthogonal()*rng.randfn(0,width*.26)
		var w := rng.randf_range(35,107)
		if q.distance_to(p)<width*.39 or not _room(q,w*.53): continue
		var kind := (0 if crown==4 else 4) if rocky else (1 if brine else 2)
		_add(q,"scree",w,angle+rng.randf_range(-.5,.5),kind,rng.randf_range(.76,.94))
	reserve(p,Vector2.ONE*width*.81)


func _copse(p: Vector2, tangent: Vector2) -> void:
	var cell := Vector2i(p/31.5).clamp(Vector2i.ZERO,habitats.get_size()-Vector2i.ONE)
	var sheltered := habitats.get_pixelv(cell).r>.25 or surface.exposure_at(p).g>.25
	var rocky := p.y<9000 or p.x>53000
	var count := rng.randi_range(6,15) if sheltered else rng.randi_range(4,10)
	for j in count:
		var q := p+tangent*rng.randfn(0,104)+tangent.orthogonal()*rng.randfn(0,71)
		var family := 1
		var col := rng.randi()%3
		var w := rng.randf_range(39,87)
		if j < 3 and (sheltered or rng.randf()<.25):
			family = 0
			w = rng.randf_range(87,164)
		elif rocky and rng.randf()<.58:
			family = 2
			col = rng.randi()%4
		if _room(q,w*.53):
			_add(q,str(family),w,0,col,rng.randf_range(.77,1.02))


func _in_water(p: Vector2) -> bool:
	return surface.kind(p) in [Surface.SEA,Surface.BRINE]


# Surface records stay authoritative for terrain, damage and hidden sidings.
func _mount_bridges() -> void:
	var runs := []
	for piece: Array in bridge:
		var tail: Array = [] if runs.is_empty() else runs[-1][-1]
		var through_m: bool = not tail.is_empty() and tail[3] == "N-M" and piece[3] == "M-05"
		if tail.is_empty() or (tail[3] != piece[3] and not through_m) or tail[0].distance_to(piece[0]) > 40.0:
			runs.append([])
		runs[-1].append(piece)
	for run: Array in runs:
		var points := PackedVector2Array()
		points.append(run[0][0] - Vector2.from_angle(run[0][1])*18.0)
		points.append(run[0][0])
		for i in range(1,run.size()):
			var a: Vector2 = run[i-1][0]
			var b: Vector2 = run[i][0]
			var d := a.distance_to(b) / 3.0
			var start := a + Vector2.from_angle(run[i-1][1])*d
			var end := b - Vector2.from_angle(run[i][1])*d
			for t: float in [1.0/3.0, 2.0/3.0]:
				points.append(a.bezier_interpolate(start, end, b, t))
			points.append(b)
		points.append(run[-1][0] + Vector2.from_angle(run[-1][1])*18.0)
		# As a child of the rail bed, a secret crossing follows its visibility.
		var span := Span.new(points, "port", 24)
		span.in_water = _in_water
		tracks[run[0][3]].add_child(span)
		bridge_spans.append(span)
		span.set_sun(bridge_sun,bridge_materials)
	bridges_mounted = true


func watch(r: Rect2) -> void:
	if not bridges_mounted:
		_mount_bridges()
	var lo := _bin(r.position,BLOCK)
	var next := Rect2i(lo,_bin(r.end,BLOCK)-lo+Vector2i.ONE)
	if bounds != next:
		bounds = next
		queue_redraw()


func _draw() -> void:
	_apron_marks()
	for x in range(bounds.position.x,bounds.end.x):
		for y in range(bounds.position.y,bounds.end.y):
			var cell := Vector2i(x,y)
			for item in table.get(cell,[]):
				_stamp(item[0],item[1],item[2],item[3],item[4],item[5])
			for wire in poles.get(cell,[]):
				_pole(wire[0],wire[1],wire[2])
	for id in stations:
		var pos: Vector2 = stations[id]
		if not bounds.grow(2).has_point(_bin(pos,BLOCK)): continue
		_station_detail(id,pos)
	for mark in limits:
		if bounds.has_point(_bin(mark.post,BLOCK)) and tracks[mark.edge].visible:
			_limit_board(mark.post,mark.axis)


func _limit_board(p: Vector2, inward: Vector2) -> void:
	# Reflectors straddle the track at the exact crossing. The green arrow
	# points into the station, independent of the train's current direction.
	var flip := -1 if inward.x<0 else 1
	draw_set_transform(p,(inward*flip).angle())
	draw_rect(Rect2(-39,-12,85,32),Color("#271c18a6"))
	draw_rect(Rect2(-42,-16,84,32),Color("#162b29"))
	draw_rect(Rect2(-40,-14,80,28),Color("#ffedbb"),false,2)
	for i in 3:
		draw_rect(Rect2(-40*flip,-14+10*i,9*flip,8).abs(),Color("#f9b537" if i!=1 else "#fff8de"))
	draw_polyline([Vector2(22*flip,-9),Vector2(31*flip,0),Vector2(22*flip,9)],Color("#80f4ac"),5,true)
	draw_string(Kit.font(true),Vector2(-26-5*flip,8),"站界",HORIZONTAL_ALIGNMENT_CENTER,51,21,Color("#fff8de"))
	draw_set_transform(Vector2.ZERO)


func _station_detail(id: String, p: Vector2) -> void:
	match id:
		"21","24":
			_loading_zone(id,p)
		"A","B":
			# Only passenger/freight platforms use the long stone coping.
			var platform_box := Rect2(p+Vector2(-1160,-155),Vector2(1680,106))
			if id=="A": platform_box = Rect2(p+Vector2(-575,-119),Vector2(590,63))
			draw_rect(Rect2(platform_box.position+Vector2(12,9),platform_box.size),Color("#392d23a0"))
			if platform: draw_texture_rect(platform,platform_box,false)
			if id=="B":
				for x in range(-786,804,148):
					draw_line(p+Vector2(x,104),p+Vector2(x,141),Color("#f4d793b5"),5,true)
					draw_line(p+Vector2(x,104),p+Vector2(x+118,104),Color("#f4d793b5"),5,true)
		"C":
			# Gantry running rails follow the SVG wheel bogies, at y = +/- 290.
			for side: int in [-1,1]:
				var q := p+Vector2(0,290*side)
				draw_rect(Rect2(q+Vector2(-391,-39),Vector2(800,99)),Color("#261e1c80"))
				draw_rect(Rect2(q+Vector2(-398,-49),Vector2(796,98)),Color("#857f6d"))
				for dy in [-30,30]:
					draw_line(q+Vector2(-394,dy),q+Vector2(394,dy),Color("#372f29"),11)
					draw_line(q+Vector2(-394,dy-2),q+Vector2(394,dy-2),Color("#d4c8ab"),3)
				for x in [-363,363]:
					draw_rect(Rect2(q+Vector2(x-15,-41),Vector2(30,82)),Color("#362f28"))
					for dy in [-36,-16,4,24]:
						draw_line(q+Vector2(x-13,dy),q+Vector2(x+13,dy+12),Color("#f4c450"),7,true)
		"D":
			# Grated inspection walkway with striped ends and a workshop safety line.
			draw_rect(Rect2(p+Vector2(-1100,-147),Vector2(2200,93)),Color("#403d37"))
			for x in range(-1096,1090,14):
				draw_line(p+Vector2(x,-142),p+Vector2(x,-60),Color("#77756b"),8)
				draw_line(p+Vector2(x-4,-142),p+Vector2(x-4,-60),Color("#9d998a"),1)
			for j in [-139,-102,-62]:
				draw_line(p+Vector2(-1098,j),p+Vector2(1098,j),Color("#292825"),7)
				draw_line(p+Vector2(-1098,j-2),p+Vector2(1098,j-2),Color("#847c68"),3)
			for x in [-1099,958]:
				for k in 6:
					draw_line(p+Vector2(x+17*k,-61),p+Vector2(x+17*k+44,-141),Color("#c99f4bcc"),9,true)
			draw_dashed_line(p+Vector2(-1090,112),p+Vector2(1090,112),Color("#edbb4ec8"),6,33)
		"E":
			# The crew calls this yellow tank out on the approach.
			var tower := p+Vector2(310,-220)
			var feed := PackedVector2Array([p+Vector2(-210,-288),p+Vector2(-210,-204),Vector2(tower.x,p.y-204),tower])
			draw_polyline(feed,Color("#322d27"),16,true)
			draw_polyline(feed,Color("#8c785a"),11,true)
			draw_polyline(feed,Color("#c5b499"),3,true)
			for i in range(-166,286,58):
				draw_line(p+Vector2(i,-213),p+Vector2(i,-195),Color("#524939"),6)
			draw_circle(tower+Vector2(10,13),60,Color("#201e1980"))
			Assets.paint(self,"water",tower,134,Color("#dfcb91"),0.,sun)
			draw_arc(tower,54,0,TAU,40,Color("#b69a64"),5,true)
			for j in 8:
				draw_circle(tower+Vector2.from_angle(j*PI/4)*54,4,Color("#46311d"))
			# Two hydrants on a blue water main fed from the rail-side tower.
			var pipe := PackedVector2Array([p+Vector2(98,110),p+Vector2(98,88),p+Vector2(690,88),p+Vector2(690,176)])
			for i in range(132,685,100):
				var support := p+Vector2(i,88)
				draw_rect(Rect2(support-Vector2(7,14),Vector2(18,33)),Color("#201f1ea1"))
				draw_rect(Rect2(support-Vector2(9,16),Vector2(14,31)),Color("#736961"))
			draw_polyline(pipe,Color("#282d2c"),17,true)
			draw_polyline(pipe,Color("#637f82"),11,true)
			draw_polyline(pipe,Color("#aebeb4"),3,true)
			for x in [220,620]:
				var q := p+Vector2(x,88)
				draw_circle(q,19,Color("#2e3434"))
				draw_arc(q,13,0,TAU,20,Color("#d1ae76"),4,true)
				draw_line(q-Vector2(11,0),q+Vector2(11,0),Color("#d1ae76"),4)
				draw_line(q-Vector2(0,11),q+Vector2(0,11),Color("#d1ae76"),4)


func _loading_zone(id: String, p: Vector2) -> void:
	var side := -1 if id=="21" else 1
	var tint := Color("#b0e1d7cc") if side<0 else Color("#ffe1a7de")
	var stripe := p+Vector2(119,63*side)
	draw_string(Kit.font(true),stripe+Vector2(4,9),id,HORIZONTAL_ALIGNMENT_CENTER,45,26,tint)
	for i in 6:
		var base := stripe+Vector2(57+i*14,9)
		draw_line(base,base+Vector2(10,-18),tint,5,true)


func _apron_marks() -> void:
	for spot in stains:
		if bounds.has_point(_bin(spot[0],BLOCK)):
			Assets.paint(self,spot[1],spot[0],spot[2],Color("#78614e77"),spot[0].x*.05)
	var ochre := Color("#e9c8749d")
	for box: Rect2 in bays:
		if not bounds.has_point(_bin(box.get_center(),BLOCK)): continue
		for corner: Vector2 in [box.position,box.end]:
			var d := (box.get_center()-corner).sign()
			draw_polyline([corner+Vector2(d.x*28,0),corner,corner+Vector2(0,d.y*21)],ochre,3.2,true)
		for i in 5:
			var a := box.position+Vector2(13+i*10,box.size.y)
			draw_line(a,a+Vector2(6,-9),ochre,4.0,true)
	if relay==null: return
	# Guide rollers terminate at the shoulder, outside the running rails.
	for motor in winches:
		var p: Vector2 = motor[0]
		if not bounds.has_point(_bin(p,BLOCK)): continue
		# The two fairleads in relay.svg face south at (234,312) and (320,312).
		var scale_factor := Places.Yards.A_RELAY_WIDTH / 420.0
		var end := Vector2(p.x+67*scale_factor,motor[1])
		draw_rect(Rect2(end-Vector2(34,11),Vector2(68,22)),Color("#252d30"))
		for side: int in [-1,1]:
			var wheel := end+Vector2(side*43*scale_factor,0)
			var outlet := Vector2(wheel.x,p.y+142*scale_factor)
			draw_line(wheel,outlet,Color("#211e1c"),4.7,true)
			draw_line(wheel,outlet,Color("#a5a6a1"),1.6,true)
			draw_circle(wheel,8,Color("#b37f31"))
			draw_circle(wheel,5,Color("#333635"))
			draw_circle(wheel,2,Color("#dad1ac"))


func _pole(p: Vector2, normal: Vector2, last: Vector2) -> void:
	Assets.Lighting.pole(self,p,Vector2(18,26),Color("#261b1369"),4,sun)
	draw_circle(p,5,Color("#332a1b"))
	draw_line(p-normal*13,p+normal*13,Color("#533c28"),4,true)
	for i: int in [-1,1]:
		var side := normal*9*i
		if last!=Vector2.ZERO:
			draw_line(last+side,p+side,Color("#211f1b93"),1.3,true)
		draw_circle(p+side,2.5,Color("#e0d1ad"))


func _stamp(pos: Vector2,id: String,w: float,angle: float,col: int,lit: float) -> void:
	if id=="scree":
		if col==2: lit *= .84
		var src := Rect2(Vector2(col%3,floori(col/3.0))*512.0+Vector2(4,4),Vector2(504,504))
		var rect := Rect2(-w*.5,-w*.5,w,w)
		draw_set_transform(pos,angle)
		var drift := Vector2(.031,.046) if sun.z<0. else Vector2(sun.x,sun.y).rotated(-angle)*.052
		draw_texture_rect_region(OUTCROPS,Rect2(rect.position+drift*w,rect.size),src,Color("#25160c65") if sun.z<0. else Color(.09,.07,.06,.4*sun.z))
		draw_texture_rect_region(OUTCROPS,rect,src,Color(lit,lit,lit))
		draw_set_transform(Vector2.ZERO)
		return
	if pumps.has(id):
		Places.Terminal.part(self,pumps[id],pos,w*.64)
		return
	if id=="relay":
		if relay:
			var size := Vector2(w,w*340.0/420.0)
			var shift := Vector2(8,10) if sun.z<0. else Vector2(sun.x,sun.y)*13.
			draw_texture_rect(relay,Rect2(pos-size*.5+shift,size),false,Color("#1d120e7c") if sun.z<0. else Color(.1,.07,.06,.49*sun.z))
			draw_texture_rect(relay,Rect2(pos-size*.5,size),false)
		else:
			Assets.paint(self,"boiler",pos,w,Color.WHITE,0.,sun)
		return
	if not id.is_valid_int():
		Assets.paint(self,id,pos,w,Color(lit,lit,lit),angle,sun)
		return
	var row: Array = Land.CELLS[int(id)]
	var j := 2+col*2
	var src := Rect2(row[j],row[0],row[j+1]-row[j],row[1]-row[0])
	var size := Vector2(w,w*src.size.y/src.size.x)
	var r := Rect2(pos-size*.5,size)
	if id!="3":
		var drift := Vector2(.10,.14)*w if sun.z<0. else Vector2(sun.x,sun.y)*minf(19.,w*.195)
		draw_texture_rect_region(Land.grove,Rect2(r.position+drift,size),src,Color("#16171587") if sun.z<0. else Color(.062,.081,.094,.50*sun.z))
	draw_texture_rect_region(Land.grove,r,src,Color(lit,lit,lit*.95+.05))
