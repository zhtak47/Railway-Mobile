extends Node2D

# The camera only submits the visible sectors. Foliage and shadow draws stay cached.
class Section extends Node2D:
	var paint: Callable
	func _draw() -> void:
		paint.call(self)

const SECTOR := 1400
const BANK_SPAN := 32
const CELL := 144.0
const BASE_SHADER := preload("res://view/battle/grand_landscape.gdshader")
const SURFACE_SHADER := preload("res://view/battle/grand_surface.gdshader")
enum { BALLAST, RIVER, ROAD, RUTS, FURROWS, APRON, RUNWAY, PLATFORM, PIER }
var graph: SimTrackGraph
var level: Dictionary
var bounds: Vector2
var rails := {}
var pier_anchor := Vector2.ZERO
var hamlets: Node2D
var buildings: Array = []
const BUILDINGS := ["bunker","hide","hangar","tower","depot","garage","roof","tanks","stores","tents","net",
	"tiles","chapel","cottage","farmhouse","hut","shops","station","water","silo","mill","factory","mine",
	"boiler","radio","wharf","yard","block","cistern","shed","cabin","tent","medic","crane"]
var outpost_areas: Array[Rect2] = []
var reserved: Array[Rect2] = []
var rng := RandomNumberGenerator.new()
var grain: Texture2D
var earth: Texture2D
static var grove: Texture2D
# Sheet boundaries follow the painted tree crowns and roots.
const CELLS := [
	[2,332, 2,321, 344,603, 623,935, 945,1251],
	[347,613, 2,321, 326,619, 623,938, 944,1251],
	[644,917, 2,310, 321,611, 623,935, 941,1251],
	[941,1244, 2,312, 316,623, 630,935, 940,1251]
]
var brushes: Array[ShaderMaterial] = []
const Lighting := preload("res://view/battle/light_geometry.gd")
var village_props: Array[Lighting.Patch] = []
var canopy := ShaderMaterial.new()
var solar := Lighting.ORIGINAL
var _ctrl: Node2D


func setup(ctrl: Node2D) -> void:
	canopy.shader = preload("res://view/battle/canopy_sun.gdshader")
	_ctrl = ctrl
	graph = ctrl.sim.graph
	level = ctrl.sim.bundle.level
	bounds = _v(level.map_size)
	var noise := FastNoiseLite.new()
	noise.seed = 813
	noise.frequency = 0.022
	noise.fractal_octaves = 5
	grain = ImageTexture.create_from_image(noise.get_seamless_image(384,384))
	earth = preload("res://assets/field/earth.png")
	if grove == null:
		grove = _cutouts()
	for style in PIER + 1:
		var brush := _material(SURFACE_SHADER)
		brush.set_shader_parameter("surface", style)
		brushes.append(brush)
	var ground := Sprite2D.new()
	ground.texture = preload("res://assets/field/meadow.png")
	ground.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	ground.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	ground.centered = false
	ground.region_enabled = true
	ground.region_rect = Rect2(Vector2.ZERO, bounds + Vector2(0, 260))
	var base := _material(BASE_SHADER)
	base.set_shader_parameter("regions",_regions())
	base.set_shader_parameter("extent",bounds)
	ground.material = base
	add_child(ground)

	for edge: Dictionary in graph.edges.values():
		for p: Vector2 in edge.pts:
			var cell := Vector2i((p / CELL).floor())
			if not rails.has(cell):
				rails[cell] = []
			rails[cell].append(p)
		_strip(3, BALLAST, edge.pts, 116)
	for mark: Dictionary in level.get("landmarks",[]):
		var pos := _v(mark.pos)
		var loc := graph.sample_raw_edge(mark.edge_id,mark.s)
		var centre: Vector2 = loc.pos + Vector2(0,mark.side*181).rotated(loc.angle)
		if mark.kind == "crossing":
			reserved.append(Rect2(pos - Vector2(85, 520), Vector2(170, 1040)))
			_crossing(pos)
		else:
			_landmark(mark, centre)
	if level.get("grand", false):
		# Yard slabs stay building-sized even when the distance between stations grows.
		for spot: Dictionary in level.landmarks:
			var centre := _v(spot.pos)
			match spot.id:
				"home": _apron(Rect2(centre-Vector2(704,366),Vector2(1450,750)))
				"fort": _apron(Rect2(centre-Vector2(779,362),Vector2(1300,700)))
				"yard":
					_apron(Rect2(centre-Vector2(1140,480),Vector2(1630,980)))
					for edge_id in ["e_yard_t1","e_yard_t3"]:
						var end: Vector2 = graph.edges[edge_id].pts[-1]
						_apron(Rect2(end-Vector2(1200,240),Vector2(1260,480)))
		for river: Dictionary in level.terrain.rivers:
			_river(river)
	else:
		for patch: Dictionary in level.terrain.patches:
			if patch.has("rect"):
				var area := Rect2(_v(patch.rect),Vector2(patch.rect[2],patch.rect[3]))
				if patch.kind == "airstrip":
					_runway(area)
				else:
					_apron(area)
		for road: Dictionary in level.terrain.roads:
			var paved: bool = road.kind == "paved"
			_strip(3, ROAD if paved else RUTS, SimTrackGraph.sample_catmull_rom(road.points), 107 if paved else 78)
		var water: Dictionary = level.terrain.river
		_river({"id":"classic","width":water.width,"points":[[water.top_x,0],[water.bottom_x,bounds.y]]})
	preload("res://view/battle/field_outposts.gd").plan(self)
	if level.get("grand",false):
		hamlets = preload("res://view/battle/field_hamlets.gd").new()
		add_child(hamlets)
		hamlets.setup(self)
	for offset in range(0, int(bounds.x), SECTOR):
		_country(offset)


func _process(_delta: float) -> void:
	var light := Lighting.sun(_ctrl.sim.day_hour(),_ctrl.effect_policy)
	if solar != light:
		solar = light
		canopy.set_shader_parameter("solar",solar)
	var view := get_canvas_transform().affine_inverse()*get_viewport_rect()
	_stream_canopy(view)
	for tile in village_props:
		tile.update(view,solar)
	brushes[RIVER].set_shader_parameter("river_clock",_ctrl.sim.sim_time)


# Remove the residual white matte once, before filtering the small trees.
static func _cutouts() -> ImageTexture:
	var sheet: Image = preload("res://assets/field/grove.png").get_image()
	assert(sheet.get_size() == Vector2i(1254,1254), "Update CELLS for the new foliage sheet")
	sheet.convert(Image.FORMAT_RGBA8)
	var pixels := sheet.get_data()
	for i in range(0,pixels.size(),4):
		var k := mini(pixels[i],mini(pixels[i+1],pixels[i+2]))
		if k >= 224:
			pixels[i+3] = 0
		elif k > 165:
			var cover := 1.0 - smoothstep(165,224,k)
			pixels[i+3] = roundi(pixels[i+3] * cover)
			var shade := 0.57 + 0.43 * cover
			pixels[i] = roundi(pixels[i] * shade)
			pixels[i+1] = roundi(pixels[i+1] * shade)
			pixels[i+2] = roundi(pixels[i+2] * shade)
	sheet.set_data(sheet.get_width(),sheet.get_height(),false,Image.FORMAT_RGBA8,pixels)
	sheet.fix_alpha_edges()
	sheet.generate_mipmaps()
	return ImageTexture.create_from_image(sheet)


func _material(shader: Shader) -> ShaderMaterial:
	var result := ShaderMaterial.new()
	result.shader = shader
	result.set_shader_parameter("grain",grain)
	result.set_shader_parameter("earth",earth)
	return result


# One low-resolution mask carries the sand, woodland and crater zones.
func _regions() -> ImageTexture:
	var size := Vector2i((bounds / 24.0).ceil())
	var mask := Image.create(size.x,size.y,false,Image.FORMAT_RGB8)
	for patch: Dictionary in level.terrain.patches:
		if not patch.has("ellipse"):
			continue
		var p := _v(patch.ellipse) / 24.0
		var r := Vector2(patch.ellipse[2],patch.ellipse[3]) / 24.0
		var channel: int = {"sand_hill":0,"forest":1,"rocky_crater":2}[patch.kind]
		for y in range(maxi(0,floori(p.y-r.y)),mini(size.y,ceili(p.y+r.y))):
			for x in range(maxi(0,floori(p.x-r.x)),mini(size.x,ceili(p.x+r.x))):
				var colour := mask.get_pixel(x,y)
				var dist := ((Vector2(x+0.5,y+0.5)-p) / r).length()
				colour[channel] = maxf(colour[channel],1.0-smoothstep(0.39,1.0,dist))
				mask.set_pixel(x,y,colour)
	return ImageTexture.create_from_image(mask)


func _strip(z: int, style: int, pts: PackedVector2Array, width: float, tint := Color.WHITE) -> void:
	var strip := Line2D.new()
	strip.points = pts
	strip.width = width
	strip.z_index = z
	strip.texture = earth
	strip.default_color = tint
	strip.texture_mode = Line2D.LINE_TEXTURE_STRETCH
	strip.material = brushes[style]
	add_child(strip)


func _part(z: int, paint: Callable, centre := Vector2.ZERO) -> void:
	var section := Section.new()
	section.z_index = z
	section.paint = paint
	if z == 6:
		village_props.append(Lighting.Patch.new(section,Rect2(centre-Vector2(500,500),Vector2(1000,1000))))
	else:
		section.material = canopy
	section.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(section)


static func _v(pair: Array) -> Vector2:
	return Vector2(pair[0], pair[1])


func _point(centre: Vector2, radius: Vector2) -> Vector2:
	return centre + Vector2.from_angle(rng.randf() * TAU) * radius * sqrt(rng.randf())


func _clear(p: Vector2, radius: float) -> bool:
	if p.x < 0 or p.x > bounds.x or p.y < 0 or p.y > bounds.y:
		return false
	var base := Vector2i((p / CELL).floor())
	var cells := ceili(radius / CELL)
	for x in range(-cells, cells + 1):
		for y in range(-cells, cells + 1):
			var key := base + Vector2i(x,y)
			if rails.has(key):
				for sample: Vector2 in rails[key]:
					if p.distance_squared_to(sample) <= radius * radius:
						return false
	return true


func _dry(p: Vector2, margin: float) -> bool:
	if level.get("grand",false):
		for stream: Dictionary in level.terrain.rivers:
			var x := preload("res://view/battle/grand_atmosphere.gd").river_at(stream.points,p.y).x
			if absf(x-p.x) < stream.width * 0.5 + margin:
				return false
		return true
	var river: Dictionary = level.terrain.river
	var bank := lerpf(float(river.top_x),float(river.bottom_x),p.y/bounds.y)
	return absf(p.x-bank) > river.width * 0.5 + margin


func in_outpost(p: Vector2, margin: float) -> bool:
	if hamlets:
		for plot: Dictionary in hamlets.plots:
			if plot.area.grow(margin).has_point(p):
				return true
	for area in outpost_areas:
		if area.grow(margin).has_point(p):
			return true
	return false


func _rural(p: Vector2) -> bool:
	for rect in reserved:
		if rect.has_point(p):
			return false
	return true


func _country(offset: int) -> void:
	rng.seed = offset + 18433
	var plots: Array[Rect2] = []
	var hedges: Array[PackedVector2Array] = []
	for i in (33 if hamlets else 14):
		var p := Vector2(offset + rng.randf_range(153,SECTOR-153),rng.randf_range(86,bounds.y-86))
		var area := Rect2(p-Vector2(159,117),Vector2(318,234))
		if not _rural(p) or not _dry(p, 150) or not _clear(p,228.0) or plots.any(func(q: Rect2): return area.intersects(q)):
			continue
		plots.append(area)
		var axis := Vector2.from_angle(rng.randf_range(-0.44,0.44))
		var wing := axis.orthogonal()
		var half := rng.randf_range(114,179)
		var dx := axis * half
		var dy := wing * rng.randf_range(61,112)
		var tint := Color("#b19760").lerp(Color("#535c35"),rng.randf())
		_strip(1,FURROWS,[p-dx,p+dx],dy.length()*2.0,tint)
		hedges.append(PackedVector2Array([p-dx+dy,p+dx+dy,p+dx-dy]))
	_foliage(self,offset,hedges)


func _foliage(d: Node2D, offset: int, hedges: Array[PackedVector2Array]) -> void:
	rng.seed = offset + 29718
	for corners in hedges:
		for i in 2:
			_hedge(d,corners[i],corners[i+1],0.70)
	for patch: Dictionary in level.terrain.patches:
		if not patch.has("ellipse"):
			continue
		var p := _v(patch.ellipse)
		if p.x < offset or p.x >= offset + SECTOR:
			continue
		var radius := Vector2(patch.ellipse[2],patch.ellipse[3])
		match patch.kind:
			"forest":
				_cluster(d,p,radius,clampi(int(radius.x * radius.y / 1640.0),55,1240),0)
			"sand_hill":
				_cluster(d,p,radius,31,2)
			"rocky_crater":
				_cluster(d,p,radius,clampi(int(radius.x * radius.y / 7000.0),14,247),3)
				_cluster(d,p,radius,44,2)
	for i in (132 if hamlets else 65):
		var p := Vector2(offset+rng.randf()*SECTOR, rng.randf()*bounds.y)
		var group := rng.randf()
		var family := 0 if group < 0.4 else (1 if group < 0.76 else (2 if group < 0.92 else 3))
		_cluster(d,p,Vector2(rng.randf_range(45,177),rng.randf_range(31,96)),rng.randi_range(3,10),family)
	# Broken runs of scrub make the railway embankment readable without a painted outline.
	for edge: Dictionary in graph.edges.values():
		var points: PackedVector2Array = edge.pts
		for i in range(1,points.size(),3):
			var p := points[i]
			if p.x < offset or p.x >= offset + SECTOR or rng.randf() > 0.36:
				continue
			p += points[i-1].direction_to(p).orthogonal() * rng.randf_range(72,133) * (1 if rng.randi()%2 else -1)
			_cluster(d,p,Vector2(43,19),rng.randi_range(1,5),1)


func _cluster(d: Node2D, centre: Vector2, radius: Vector2, n: int, family: int) -> void:
	var minmax: Vector2 = [Vector2(61,149),Vector2(17,62),Vector2(17,72),Vector2(44,143)][family]
	for i in n:
		var p := _point(centre,radius)
		var w := rng.randf_range(minmax.x,minmax.y)
		if _rural(p) and _clear(p, 39+w*0.49):
			_stamp(d,p,family,w)


func _hedge(d: Node2D, a: Vector2, b: Vector2, cover: float) -> void:
	for i in ceili(a.distance_to(b)/17.0):
		if rng.randf() > cover:
			continue
		var p := _point(a + a.direction_to(b) * i * 17.0,Vector2(7,8))
		if _clear(p,74) and _rural(p):
			_stamp(d,p,1,rng.randf_range(28,49))
			if rng.randf()<0.12 and _clear(p,100):
				_stamp(d,p,0,rng.randf_range(66,111))


func _stamp(d: Node2D, p: Vector2, family: int, w: float) -> void:
	var row: Array = CELLS[family]
	var col := rng.randi()%4
	if family == 1 and col == 3 and rng.randf()<0.83:
		col = rng.randi()%3
	var j := 2+col*2
	var region := Rect2(row[j],row[0],row[j+1]-row[j],row[1]-row[0])
	var size := Vector2(w,w*region.size.y/region.size.x*rng.randf_range(0.86,1.04))
	var box := Rect2(p-size*0.5,size)
	var lit := rng.randf_range(0.71,0.98)
	if d == null:
		return
	if d==self:
		if family < 3: _cache_tree(box,region,Color(1.,0.,1.,minf(1.,w/255.)))
		_cache_tree(box,region,Color(lit,lit,lit * 0.95 + 0.06))
		return
	if family < 3:
		d.draw_texture_rect_region(grove,box,region,Color(1.,0.,1.,minf(1.,w/255.)))
	d.draw_texture_rect_region(grove,box,region,Color(lit,lit,lit * 0.95 + 0.06))


func _river(river: Dictionary) -> void:
	var points := SimTrackGraph.sample_catmull_rom(river.points, 23.0)
	# Extend both ends past the camera. A slanted cap must not expose grass at y=0.
	points.insert(0,points[0]+points[1].direction_to(points[0])*260)
	points.append(points[-1]+points[-2].direction_to(points[-1])*260)
	_strip(4,RIVER,points,river.width * 1.66)
	# A single canvas item for both banks submitted reeds along the entire river.
	# Keep the original sample order and seed even on redraws after a camera jump.
	var states := {}
	for first in range(2,points.size()-1,BANK_SPAN):
		_part(5,_banks.bind(points,river.width*0.5,hash(river.id),first,states))


func _banks(d: Node2D, line: PackedVector2Array, half: float, seed_value: int, first: int, states: Dictionary) -> void:
	var start := first
	if states.has(first):
		rng.state = states[first]
	else:
		# A section may be drawn before its predecessor on first load.
		rng.seed = seed_value
		start = 2
	var end := mini(first+BANK_SPAN,line.size()-1)
	for i in range(start,end):
		if (i-2) % BANK_SPAN == 0:
			states[i] = rng.state
		var normal := line[i-1].direction_to(line[i]).orthogonal()
		for side in [-1,1]:
			var p: Vector2 = line[i]+normal*side*(half+rng.randf_range(-3,39))
			if not _clear(p,77) or not _rural(p):
				continue
			if rng.randf() < 0.7:
				_stamp(d if i >= first else null,p,2 if rng.randf()<0.59 else 1,rng.randf_range(21,59))
			if rng.randf() < 0.68:
				for j in rng.randi_range(5,16):
					var foot := _point(p,Vector2(16,12))
					var tip := foot + Vector2(rng.randf_range(-6,8),-rng.randf_range(3,18))
					if i >= first:
						d.draw_line(foot,tip,Color("#36371eba"),2.1,true)
						d.draw_line(foot.lerp(tip,0.32),tip,Color("#b6ab68af"),1.05,true)
	states[end] = rng.state


func _crossing(p: Vector2) -> void:
	var road := SimTrackGraph.sample_catmull_rom([[p.x-345,-350],[p.x-186,p.y-766],
		[p.x,p.y-455],[p.x,p.y-211],[p.x,p.y+225],[p.x,p.y+423],
		[p.x+192,p.y+777],[p.x+294,bounds.y+270]],30.0)
	_strip(3,ROAD,road,124)
	_part(3,_hedgerows.bind(road,p))


func _hedgerows(d: Node2D, road: PackedVector2Array, p: Vector2) -> void:
	rng.seed = int(p.x)
	for i in range(1,road.size()):
		if absf(road[i].y-p.y)<103 or rng.randf()<0.28:
			continue
		var shift := Vector2(-1 if i%11<5 else 1,0)*rng.randf_range(92,111)
		_hedge(d,road[i-1]+shift,road[i]+shift,0.75)


func _apron(area: Rect2) -> void:
	reserved.append(area.grow(22))
	var p := area.get_center()
	var radius := Vector2(area.size.x*0.5+18,0)
	_strip(3,APRON,[p-radius,p+radius],area.size.y+36)


func _runway(area: Rect2) -> void:
	reserved.append(area.grow(18))
	var p := area.get_center()
	var radius := Vector2(area.size.x*0.5,0)
	_strip(3,RUNWAY,[p-radius,p+radius],area.size.y)


func _landmark(m: Dictionary,p: Vector2) -> void:
	var k: String = m.kind
	if k not in ["fort","camp","yard"]:
		var angle: float = graph.sample_raw_edge(m.edge_id,m.s).angle
		var along := Vector2.from_angle(angle)*354
		reserved.append(Transform2D(angle,p)*Rect2(-368,-141,736,282))
		_strip(3,APRON,[p-along,p+along],271)
		var away: float = m.side
		var direction := 1.0 if m.id in ["passenger","pilot","survey","relay","grain","silo"] else -1.0
		var exit := p + Vector2(-191 * direction,0).rotated(angle)
		var path := SimTrackGraph.sample_catmull_rom([
			[exit.x,exit.y],[exit.x+38*direction,exit.y+away*168],[exit.x+274*direction,exit.y+away*257],
			[exit.x+475*direction,exit.y+away*454],[exit.x+334*direction,exit.y+away*888]],22)
		_strip(2,RUTS,path,61)
	var pts := PackedVector2Array()
	for x in range(-264,265,12):
		var loc := graph.sample_raw_edge(m.edge_id, m.s+x)
		pts.append(loc.pos+Vector2.DOWN.rotated(loc.angle) * m.side * 65)
	_strip(5,PLATFORM,pts,52)
	match k:
		"airfield":
			_runway(Rect2(p-Vector2(649,263),Vector2(1134,126)))
		"farm":
			for i in [-1,1]:
				var c := p + Vector2(i*195,223)
				_strip(2,FURROWS,[c-Vector2(174,0),c+Vector2(174,0)],193,Color("#c69f58"))
		"dock":
			var river: Dictionary=level.terrain.rivers[0]
			var dock_y := p.y - 155.0
			var water_x: float=preload("res://view/battle/grand_atmosphere.gd").river_at(river.points,dock_y).x
			var dock := Vector2(water_x+river.width*0.5-72,dock_y)
			pier_anchor=dock
			var approach := p-Vector2(215,0)
			reserved.append(Rect2(dock-Vector2(25,202),Vector2(approach.x-dock.x+110,410+p.y-dock_y)))
			_strip(4,ROAD,[dock+Vector2(142,0),approach],102)
			for i in [-1,1]:
				var a := dock+Vector2(0,i*58)
				_strip(5,PIER,[a,a+Vector2(236,0)],39)
			_part(5,_pilings.bind(dock+Vector2(460,0)))
		"mine":
			_part(3,_cluster.bind(p+Vector2(90,-215),Vector2(325,83),42,2))


func _pilings(d: Node2D,p: Vector2) -> void:
	for i in [-1,1]:
		for j in 7:
			for y in [-17,17]:
				var a := p + Vector2(-456+j*38,i*58+y)
				d.draw_circle(a+Vector2(2,3),5,Color("#211e1988"))
				d.draw_circle(a,4.0,Color("#332b22"))
				d.draw_circle(a+Vector2(-1,-1),2.6,Color("#a08b65"))

# Record the same accepted footprints used by the art. Mission and station triggers stay on the rails.
func building(kind: String, p: Vector2, width: float, angle: float, site := -1) -> bool:
	if kind not in BUILDINGS:
		return false
	var cut: Rect2 = preload("res://view/battle/field_sites.gd").CUTS[kind][1]
	buildings.append([kind,p.x,p.y,width,width*cut.size.y/cut.size.x,angle,site])
	return true

# Each canopy tile retains the original texture rectangles, light and shadows.
# Give the renderer local bounds instead of a strip spanning the entire map.
class _GroveTile extends Node2D:
	var sprites: Texture2D
	var stamps: Array[Rect2] = []
	var colors := PackedColorArray()

	func _draw() -> void:
		for i in colors.size():
			draw_texture_rect_region(sprites,stamps[2*i],stamps[2*i+1],colors[i])

var _groves := {}
var _active_tiles := Rect2i()

func _stream_canopy(view: Rect2) -> void:
	# The padding covers the largest crown, displaced shadow and camera motion.
	var padded := view.grow(256.0)
	var first := Vector2i((padded.position/512.0).floor())
	var area := Rect2i(first,Vector2i((padded.end/512.0).ceil())-first)
	if area == _active_tiles: return
	for y in range(_active_tiles.position.y,_active_tiles.end.y):
		for x in range(_active_tiles.position.x,_active_tiles.end.x):
			var key := Vector2i(x,y)
			if not area.has_point(key) and _groves.has(key):
				_groves[key].hide()
				_groves[key].queue_redraw()
	for y in range(area.position.y,area.end.y):
		for x in range(area.position.x,area.end.x):
			var key := Vector2i(x,y)
			if not _active_tiles.has_point(key) and _groves.has(key):
				_groves[key].show()
	_active_tiles = area

func _cache_tree(box: Rect2, region: Rect2, tint: Color) -> void:
	var key := Vector2i((box.get_center()/512.0).floor())
	var tile: _GroveTile = _groves.get(key)
	if not tile:
		tile = _GroveTile.new()
		tile.z_index = 2
		tile.material = canopy
		tile.sprites = grove
		tile.visible = false
		tile.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_groves[key] = tile
		add_child(tile)
	tile.stamps.append(box)
	tile.stamps.append(region)
	tile.colors.append(tint)

