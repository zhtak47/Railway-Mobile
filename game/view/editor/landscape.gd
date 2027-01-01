extends RefCounted

# Coordinates are the simulation's world units. The caller owns the map
# transform; even rotated sprites must leave it intact for tracks and trains.
const Sites := preload("res://view/battle/field_sites.gd")
const Valley := preload("res://view/battle/grand_landscape.gd")
const MEADOW := preload("res://assets/field/meadow.png")
const EARTH := preload("res://assets/field/earth.png")
const BOULDERS := preload("res://assets/salt/salt_outcrops.png")
const WORKS := preload("res://assets/salt/terminal_works.png")
const PLATFORM := preload("res://assets/salt/platform.svg")
const TERRAINS := {
	"grass":"草甸", "sand":"盐沙", "water":"水面", "road":"土路", "earth":"裸土",
	"woods":"密林", "rock":"岩地", "ballast":"道砟", "concrete":"水泥地", "salt":"盐田"
}
const PROPS := {
	"tree":"乔木", "grove":"灌木丛", "rock":"岩丘", "station":"站房", "shed":"货棚",
	"bridge":"钢桥", "platform":"站台", "tanks":"储油罐", "crane":"吊机", "wharf":"栈桥",
	"boat":"驳船", "warehouse":"补给库", "silo":"筒仓", "mine":"矿井", "factory":"工厂",
	"radio":"电台", "tower":"哨塔", "bunker":"碉堡", "hangar":"机库", "truck":"卡车",
	"plane":"飞机", "crates":"货箱", "farmhouse":"农庄", "cottage":"民居", "tents":"营地",
	"wall":"防护墙", "ruin":"残垣", "crater":"弹坑"
}
const WIDTHS := {
	"tree":126, "grove":183, "rock":222, "station":248, "shed":206, "bridge":896,
	"platform":720, "tanks":197, "crane":166, "wharf":239, "boat":214, "warehouse":203,
	"silo":167, "mine":233, "factory":287, "radio":144, "tower":142, "bunker":173,
	"hangar":282, "truck":109, "plane":168, "crates":82, "farmhouse":164,
	"cottage":158, "tents":171, "wall":151, "ruin":161, "crater":121
}
const SOIL := {
	"grass":Color("#758447"), "sand":Color("#e3bd8a"), "water":Color("#225262"),
	"road":Color("#b8a186"), "earth":Color("#95674c"), "woods":Color("#324932"),
	"rock":Color("#81766f"), "ballast":Color("#5a5553"), "concrete":Color("#a7a297"),
	"salt":Color("#e3dfc5")
}
# Store a sharp road shoulder, a mineral shore and a soft vegetation edge.
# The pigment is applied at draw time so all land brushes share one mask.
const TIP := 192
const BAND := {"water":1, "road":2}
const COUNT := 6
static var _tips: Texture2D
var _parts := []
var _revision := 0
static var _light: Texture2D
var _cuts := {}
const SALT_MAP := Vector2(63000,30240)
const SALT_TILE := Vector2(12600,10080)
var _salt := {}

func _init() -> void:
	_cuts = Sites.CUTS.duplicate()
	_cuts.warehouse = _cuts.depot
	_cuts.grove = [BOULDERS, Rect2(4,516,504,504), 9]
	_cuts.rock = [BOULDERS, Rect2(4,4,504,504), 13]
	_cuts.platform = [PLATFORM, Rect2(Vector2.ZERO,PLATFORM.get_size()), 5]
	_cuts.tanks = [WORKS, Rect2(441,40,371,376), 17]
	_cuts.crater = [null, Rect2(4,945,305,296), 0]
	_cuts.tree = [null, Rect2(2,2,319,330), 16]

func prop_size(kind: String, scale: float = 1.0) -> Vector2:
	if not WIDTHS.has(kind):
		return Vector2.ZERO
	if kind=="bridge":return Vector2(WIDTHS.bridge*scale,Crossings.HALF*2)
	var crop: Rect2 = _cuts[kind][1]
	return crop.size * (float(WIDTHS[kind]) * scale / crop.size.x)

static func _prepare_tips() -> void:
	if _tips:
		return
	var sheet := Image.create(TIP*COUNT,TIP,false,Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = 5104
	noise.frequency = 0.057
	for y in TIP:
		for x in TIP:
			var grain := noise.get_noise_2d(x,y) + 0.5
			var r := (Vector2(x,y) + Vector2(0.5,0.5)).distance_to(Vector2.ONE*TIP/2.0) * (2.0/TIP)
			var soft := r + grain*0.095
			sheet.set_pixel(x,y,Color(1,1,1,1.0 - smoothstep(0.52,1.0,soft)))
			sheet.set_pixel(x+TIP,y,Color(1,1,1,1.0 - smoothstep(0.72,1.0,soft)))
			sheet.set_pixel(x+TIP*2,y,Color(1,1,1,1.0 - smoothstep(0.82,1.0,r+grain*0.025)))
	# Include two canopy shapes and a rock on the same sheet so a forest
	# remains one terrain draw, and laying a road can cover it correctly.
	if not Valley.grove:
		Valley.grove = Valley._cutouts()
	var trees := Valley.grove.get_image()
	var pieces := [trees.get_region(Rect2i(2,2,319,330)),trees.get_region(Rect2i(344,2,259,330)),BOULDERS.get_image().get_region(Rect2i(4,4,504,504))]
	for i in pieces.size():
		var cut: Image = pieces[i]
		cut.convert(Image.FORMAT_RGBA8)
		cut.resize(TIP-4,TIP-4,Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(cut,Rect2i(Vector2i.ZERO,cut.get_size()),Vector2i(TIP*(i+3)+2,2))
	sheet.generate_mipmaps()
	_tips = ImageTexture.create_from_image(sheet)

# Mirroring joins the painted sheets without a hard seam. Draw only tiles
# intersecting the camera, even when editing the entire salt basin.
static func _tile(c: CanvasItem, tex: Texture2D, area: Rect2, pitch: float, tint: Color, mirror := true) -> void:
	var span := Vector2.ONE * pitch
	for y in range(floori(area.position.y/pitch),ceili(area.end.y/pitch)):
		for x in range(floori(area.position.x/pitch),ceili(area.end.x/pitch)):
			var corner := Vector2(x,y) * pitch
			var dst := Rect2(corner,span).intersection(area)
			var src := Rect2((dst.position-corner)/pitch,dst.size/pitch)
			if mirror and x % 2:
				src.position.x = 1.0 - src.position.x
				src.size.x *= -1
			if mirror and y % 2:
				src.position.y = 1.0 - src.position.y
				src.size.y *= -1
			c.draw_primitive(_corners(dst),PackedColorArray([tint]),_corners(src),tex)

static func _corners(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([rect.position,Vector2(rect.end.x,rect.position.y),rect.end,Vector2(rect.position.x,rect.end.y)])

static func _grain(c: CanvasItem, area: Rect2, dry: bool, zoom: float, original: bool, generated: bool) -> void:
	if not _light:
		var noise := FastNoiseLite.new()
		noise.seed = 7324
		noise.frequency = 0.018
		noise.fractal_octaves = 5
		var img := noise.get_seamless_image(448,448)
		img.generate_mipmaps()
		_light = ImageTexture.create_from_image(img)
	# Colour and grain are separate. Texture stays anchored in world space
	# along a painted river instead of repeating once per pointer event.
	var pitch := 944.0 if zoom > 0.16 else (2056.0 if zoom > 0.058 else 5920.0)
	var strength := 0.20 if generated else (0.32 if original and zoom < 0.12 else 1.0)
	_tile(c,EARTH if dry else MEADOW,area,pitch,Color(1,1,1,0.32*strength))
	_tile(c,_light,area,pitch*2.39,Color(1,1,1,0.16*strength),false)

# The campaign survey is already a clean overview. For detail, retain only
# the full-resolution plates under the viewport, never all fifteen at once.
func _salt_base(c: CanvasItem, area: Rect2, zoom: float) -> void:
	if zoom < 0.12 or area.size.x > SALT_TILE.x or area.size.y > SALT_TILE.y:
		if not _salt.has("overview"):
			_salt = {"overview":load("res://assets/salt/survey.webp")}
		c.draw_texture_rect(_salt.overview,Rect2(Vector2.ZERO,SALT_MAP),false)
		return
	var visible := {}
	for y in range(maxi(0,floori(area.position.y/SALT_TILE.y)),mini(3,ceili(area.end.y/SALT_TILE.y))):
		for x in range(maxi(0,floori(area.position.x/SALT_TILE.x)),mini(5,ceili(area.end.x/SALT_TILE.x))):
			var key := Vector2i(x,y)
			if not _salt.has(key):
				_salt[key] = preload("res://view/battle/salt_ground.gd").texture(key)
			visible[key] = _salt[key]
			c.draw_texture_rect(visible[key],Rect2(Vector2(key)*SALT_TILE,SALT_TILE),false)
	_salt = visible

const Generator := preload("res://view/editor/terrain_generator.gd")
const Scatter := preload("res://view/editor/terrain_scatter.gd")
const Crossings := preload("res://view/editor/terrain_crossings.gd")
var crossings := Crossings.new()
var wayside := preload("res://view/editor/wayside.gd").new()
var _plants := []
var backdrop: Texture2D
var water_percent := 0
var editing := false
var _mask: Image
var _recipe := {}
var _extent := Vector2.ZERO
var _raw := {}
var _network := -1
var _survey: SimTrackGraph
var _canopies: ArrayMesh
var _nature: ArrayMesh
var _sites: ArrayMesh
var _ink := -1
var _pose := -1
var crossing_id := 0
var _bridge_graph: SimTrackGraph

# Only CPU images cross the preview thread boundary. All GPU resources
# are created and used on the main thread, also for a loaded save.
func install(recipe: Dictionary, extent: Vector2, result: Dictionary) -> void:
	_recipe = recipe.duplicate()
	_extent = extent
	_raw = result
	_network = -1
	_survey = null

func _generate(doc: Dictionary, bounds: Rect2, graph: SimTrackGraph) -> void:
	if doc.landform!=_recipe or bounds.size!=_extent:
		install(doc.landform,bounds.size,Generator.bake(doc.landform,bounds.size))
	# Rebuild clearance and bridges on release, not on every mouse move.
	if editing and _survey!=null:return
	var changed := _survey!=graph
	if changed:
		var network := hash([doc.nodes,doc.edges])
		if _network!=network:
			_network=network
			var fitted := Generator.settle(_raw,_recipe,_extent,graph)
			_mask = fitted.mask
			water_percent = roundi(fitted.wet*100.0/(_mask.get_width()*_mask.get_height()))
			var pixels: Image = fitted.image
			pixels.generate_mipmaps()
			backdrop = ImageTexture.create_from_image(pixels)
		_prepare_tips()
		_survey = graph
		_plants = Scatter.sample(_mask,_extent,int(_recipe.seed),graph,doc)
		# A station or a building placed on shallows needs firm ground.
		var pads := []
		var soil := "sand" if _recipe.preset=="coast" else "earth"
		for group in ["nodes","props","enemies"]:
			for obj: Dictionary in doc[group]:
				var kind: String = obj.get("kind","")
				if kind in ["bridge","boat","wharf"]:continue
				var pos := Vector2(obj.pos[0],obj.pos[1])
				var point := Vector2i(pos/_extent*Vector2(_mask.get_size())).clamp(Vector2i.ZERO,_mask.get_size()-Vector2i.ONE)
				if _mask.get_pixelv(point).b<0.5 and group!="nodes":continue
				var radius := 170.0 if group=="nodes" else 121.0
				if group=="props":radius=maxf(radius,prop_size(kind,obj.scale).length()*0.72)
				pads.append({"kind":soil,"pos":obj.pos,"radius":radius})
		_sites = null if pads.is_empty() else _bake(pads,bounds,[])
		_bridge_graph = null

func _update_layout(doc: Dictionary, graph: SimTrackGraph, revision: int, bounds: Rect2, generated: bool) -> void:
	var pose := 0
	for part: Dictionary in doc.props:
		if part.kind=="bridge":pose=hash([pose,part])
	if pose!=_pose or (not editing and (_bridge_graph!=graph or revision!=_ink)):
		_pose=pose
		crossings.build(_mask if generated else null,bounds.size,graph,doc)
		_bridge_graph=graph
		_ink=revision
		crossing_id+=1
		wayside.build(graph,doc,self)
		if generated:
			var plants:=_plants.filter(func(d):return not wayside.on_approach(Vector2(d.pos[0],d.pos[1]),d.radius))
			_nature=null if plants.is_empty() else _bake(plants,bounds,[],true)
			_canopies=null if plants.is_empty() else _bake(plants,bounds,[],true,true)

# A gated service road connects a loading shed to its supply yard.
func _access(c: CanvasItem, area: Rect2, zoom: float, bounds: Rect2) -> void:
	for gate: Dictionary in wayside.gates:
		if not gate.auto or not area.grow(380).has_point(gate.pos):continue
		var axis: Vector2=gate.dir.orthogonal()
		wayside.Art.road(c,gate.pos,gate.dir)
		for signum: int in [-1,1]:
			var yard: Vector2=gate.pos+axis*signum*wayside.REACH
			var kind:="shed" if signum==1 else "truck"
			_object(c,kind,yard+axis*signum*12,prop_size(kind,0.68 if signum==1 else 0.87),gate.dir.angle(),bounds,zoom)
			if signum<0:
				_object(c,"crates",yard+gate.dir*51+axis*31,prop_size("crates",0.66),gate.dir.angle(),bounds,zoom)

func draw(c: CanvasItem, doc: Dictionary, visible_world: Rect2, zoom: float, graph: SimTrackGraph) -> void:
	var bounds := Rect2(0,0,doc.map_size[0],doc.map_size[1])
	var area := bounds.intersection(visible_world)
	if not area.has_area():
		return
	var base: String = doc.get("base","grass")
	var generated := doc.has("landform")
	var dry: bool = doc.landform.preset=="coast" if generated else base in ["sand","salt_original"]
	var original := not generated and base == "salt_original" and bounds.size == SALT_MAP
	var revision := hash([doc.map_size,doc.terrain])
	if generated:
		_salt.clear()
		_generate(doc,bounds,graph)
	_update_layout(doc,graph,revision,bounds,generated)
	if generated:
		# The generated shoreline is opaque on water. Soil grain comes
		# through the land pixels only, under the hand-painted layer.
		_tile(c,EARTH if dry else MEADOW,area,944.0 if zoom>0.16 else (2056.0 if zoom>0.058 else 5920.0),Color.WHITE)
		c.draw_texture_rect(backdrop,bounds,false)
		var sun := crossings.solar.sun
		if _canopies and sun.z!=0.:
			var drift := Vector2.ZERO if sun.z<0. else Vector2(sun.x,sun.y)*12.-Vector2(9,12)
			c.draw_mesh(_canopies,_tips,Transform2D(0.,drift),Color(1,1,1,1. if sun.z<0. else sun.z))
		if _nature:c.draw_mesh(_nature,_tips)
		if _sites:c.draw_mesh(_sites,_tips)
	elif original:
		_salt_base(c,area,zoom)
	else:
		_salt.clear()
		c.draw_rect(area,SOIL.sand if base == "salt_original" else SOIL.get(base,SOIL.grass))
	if not doc.terrain.is_empty():
		if _parts.is_empty() or revision != _revision:
			_prepare_tips()
			_batch(doc.terrain,bounds)
			_revision = revision
		for part: Array in _parts:
			c.draw_mesh(part[1],_tips)
	_grain(c,area,dry,zoom,original,generated)
	_access(c,area,zoom,bounds)
	for part: Dictionary in doc.props:
		if part.kind=="bridge":continue
		var pos := Vector2(part.pos[0],part.pos[1])
		var size := prop_size(part.kind,float(part.get("scale",1.0)))
		if size.x*zoom < 0.5 or not area.grow(size.length()*0.64).has_point(pos):
			continue
		var angle := deg_to_rad(float(part.get("rotation",0.0)))
		_object(c,part.kind,pos,size,angle,bounds,zoom)

# The deck and abutments cover the roadbed, but sleepers run over the bridge.
func draw_bridges(c: CanvasItem, area: Rect2, zoom: float) -> void:
	crossings.draw(c,area,zoom)

# Keep completed brush batches when dragging on a dense map. When a long
# road/river crosses a batch boundary, paint *all* shoulders before its fill.
const BATCH := 256

func _batch(dabs: Array, bounds: Rect2) -> void:
	var fresh := []
	var first := 0
	while first < dabs.size():
		var last := mini(first+BATCH,dabs.size())
		var kind: String = dabs[last-1].kind
		if last < dabs.size() and BAND.has(kind) and dabs[last].kind==kind:
			while last > first and dabs[last-1].kind==kind:
				last -= 1
			if last == first:
				while last < dabs.size() and dabs[last].kind==kind:
					last += 1
				for layer in _layers(kind):
					for i in range(first,last,BATCH):
						_cache(fresh,dabs.slice(i,mini(i+BATCH,last)),bounds,layer)
				first = last
				continue
		_cache(fresh,dabs.slice(first,last),bounds,[])
		first = last
	_parts = fresh

func _cache(fresh: Array, group: Array, bounds: Rect2, layer: Array) -> void:
	var key := hash([bounds,group,layer])
	var i := fresh.size()
	if i < _parts.size() and _parts[i][0] == key:
		fresh.append(_parts[i])
	else:
		fresh.append([key,_bake(group,bounds,layer)])

static func _layers(kind: String) -> Array:
	if kind == "water":
		return [[Color("#c0b486"),1.0],[Color("#5f9490"),0.91],[SOIL.water,0.77]]
	if kind == "road":
		return [[Color("#796854"),1.0],[SOIL.road,0.89]]
	return [[SOIL[kind],1.0]]

static func _bake(dabs: Array, bounds: Rect2, only: Array, natural := false, shadows := false) -> ArrayMesh:
	var points := PackedVector2Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var index := 0
	while index < dabs.size():
		var kind: String = dabs[index].kind
		var end := index+1
		while end < dabs.size() and dabs[end].kind == kind:
			end += 1
		var band := float(BAND.get(kind,0))
		var layers := [] if natural else (_layers(kind) if only.is_empty() else [only])
		for layer in layers:
			for i in range(index,end):
				var dab: Dictionary = dabs[i]
				var center := Vector2(dab.pos[0],dab.pos[1])
				_quad(points,uvs,colors,indices,bounds,center,dab.radius*layer[1],band,layer[0])
		if kind == "woods" or kind == "rock":
			# Fixed world scale and stable jitter prevent tree growth on zoom.
			var seen := {}
			var forest := kind == "woods"
			var spacing := 94.0 if forest else 148.0
			for i in range(index,end):
				var dab: Dictionary = dabs[i]
				var p := Vector2(dab.pos[0],dab.pos[1])
				var reach: float = dab.radius*0.7
				if reach < 29:
					continue
				var count := clampi(roundi(PI*pow(reach/spacing,2)),1,9)
				for j in count:
					var pt := p + Vector2.from_angle(j*2.4+float(hash(p)%123)) * (reach*sqrt(float(j)/count))
					var key := Vector2i((pt/spacing).floor())
					if seen.has(key):
						continue
					seen[key] = true
					var seed_val := hash(key)
					var radius := minf(reach,spacing*(0.46 + float(seed_val%31)/100.0))
					var ink := 0.86 + float(seed_val%29)/100.0
					var tile := (3+seed_val%2) if forest else 5
					if shadows:
						_quad(points,uvs,colors,indices,bounds,pt+Vector2(0.16,0.21)*radius,radius,tile,Color("1519168c"))
						continue
					if natural and not forest:ink *= 0.77+0.24*float(seed_val%19)/18.0
					_quad(points,uvs,colors,indices,bounds,pt,radius,tile,Color(ink,ink,ink))
		index = end
	if points.is_empty():return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh

static func _quad(points: PackedVector2Array, uvs: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array, bounds: Rect2, p: Vector2, r: float, band: float, color: Color) -> void:
	var stamp := Rect2(p-Vector2.ONE*r,Vector2.ONE*2.0*r)
	var dst := stamp.intersection(bounds)
	if not dst.has_area():
		return
	var uv := Rect2((dst.position-stamp.position)/stamp.size,dst.size/stamp.size)
	uv.position.x = (uv.position.x+band)/COUNT
	uv.size.x /= COUNT
	var n := points.size()
	points.append_array(_corners(dst))
	uvs.append_array(_corners(uv))
	for j in 4:
		colors.append(color)
	indices.append_array(PackedInt32Array([n,n+1,n+2,n,n+2,n+3]))

func thumbnail(c: CanvasItem, kind: String, rect: Rect2, is_prop: bool) -> void:
	if is_prop and kind=="bridge":
		Crossings.Finish.prepare()
		var width := minf(rect.size.x,rect.size.y*4.9)
		var strip := Vector2(width,width/4.9)
		c.draw_texture_rect(Crossings.Finish.deck,Rect2(rect.get_center()-strip*0.5,strip),false)
	elif is_prop:
		var size := prop_size(kind)
		if not size.x:
			return
		size *= minf(rect.size.x/size.x,rect.size.y/size.y)
		_object(c,kind,rect.get_center(),size,0,rect,0.0)
	elif kind == "salt_original":
		c.draw_rect(rect,SOIL.sand)
	elif SOIL.has(kind):
		c.draw_rect(rect,SOIL[kind])
		c.draw_texture_rect_region(MEADOW if kind in ["grass","woods"] else EARTH,rect,Rect2(0,0,420,300),Color(1,1,1,0.26))

func _object(c: CanvasItem, kind: String, pos: Vector2, size: Vector2, angle: float, bounds: Rect2, zoom: float) -> void:
	var info: Array = _cuts[kind]
	if not info[0]:
		if not Valley.grove:
			Valley.grove = Valley._cutouts()
		info[0] = Valley.grove
	var cast: Vector2 = Vector2(0.62,0.86) * float(info[2]) * size.x / WIDTHS[kind]
	var sun := crossings.solar.sun
	if sun.z>=0. and cast.length()*zoom > .38:
		_layer(c,info,pos,size*1.025,angle,bounds,Color("#15192365"))
		var delta := (Vector2(sun.x,sun.y)*float(info[2])*size.x/float(WIDTHS[kind])).limit_length(70.)
		if sun.z>0.:
			for i in range(1,5):
				_layer(c,info,pos+delta*(i*.25),size,angle,bounds,Color(.06,.08,.11,(.23-.022*i)*sun.z))
	elif cast.length()*zoom > 0.38:
		_layer(c,info,pos+cast,size,angle,bounds,Color("#1b170e7a"))
		if zoom > 0.19:
			_layer(c,info,pos+0.19*cast,size*1.02,angle,bounds,Color("#1c1c0e72"))
	_layer(c,info,pos,size,angle,bounds,Color("#f5f3e7"))

static func _layer(c: CanvasItem, info: Array, pos: Vector2, size: Vector2, angle: float, bounds: Rect2, tint: Color) -> void:
	var tex: Texture2D = info[0]
	var crop: Rect2 = info[1]
	if angle == 0.0:
		var box := Rect2(pos-size*0.5,size)
		var clipped := box.intersection(bounds)
		if clipped.has_area():
			var ratio := crop.size/size
			var src := Rect2(crop.position+(clipped.position-box.position)*ratio,clipped.size*ratio)
			c.draw_texture_rect_region(tex,clipped,src,tint)
		return
	# Clipping in world space keeps UVs correct at a corner of the map.
	var xf := Transform2D(angle,pos)
	var half := size * 0.5
	var points := xf * _corners(Rect2(-half,size))
	if not bounds.encloses(Rect2(pos-Vector2.ONE*half.length(),Vector2.ONE*size.length())):
		var border := _corners(bounds)
		var overlap := Geometry2D.intersect_polygons(points,border)
		if overlap.is_empty():
			return
		points = overlap[0]
	var uv := xf.inverse() * points
	for i in uv.size():
		uv[i] = (crop.position+crop.size*(uv[i]/size+Vector2(0.5,0.5))) / tex.get_size()
	if points.size() == 4:
		c.draw_primitive(points,PackedColorArray([tint]),uv,tex)
	else:
		c.draw_colored_polygon(points,tint,uv,tex)
