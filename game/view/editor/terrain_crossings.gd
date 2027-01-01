extends RefCounted

const Finish := preload("res://view/editor/bridge_finish.gd")
const Solar := preload("res://view/battle/bridge_solar.gd")
const HALF := Finish.HALF
const CELL := 512.0
enum Cover { LAND, WATER, DECK, PAINT }
const FADE := 40.0
var spans := []
var manual := []
var beds := {}
var _marks := {}
var _water: Image
var _ratio := Vector2.ZERO
const Survey := preload("res://view/battle/salt_surface.gd")
var survey: RefCounted
var solar := Solar.new()

func set_sun(cast: Vector3, materials: bool = true) -> bool:
	# Landscape props use the same sun even if the current view has no bridge.
	return solar.update(cast,materials)

func _tidal(p:Vector2) -> bool:
	return survey.kind(p) in [Survey.SEA,Survey.BRINE]

# Keep new verge vegetation off both generated and painted water.
func brush_at(p: Vector2) -> String:
	var cell:=Vector2i((p/CELL).floor())
	if not _marks.has(cell):return ""
	var row: Array=_marks[cell]
	for i in range(row.size()-1,-1,-1):
		var mark: Dictionary=row[i]
		if mark.has("kind") and p.distance_squared_to(mark.p)<=mark.r2:return mark.kind
	return ""

# Return the same cover the renderer uses: generated/painted water wins unless
# a later dry dab, or a hand bridge, sits above it. "under_bridge" is used by
# pier/verge queries that deliberately look through the deck.
func cover_at(p: Vector2, under_bridge := false) -> int:
	var cover := Cover.LAND
	if _water:
		var pixel := Vector2i(p*_ratio).clamp(Vector2i.ZERO,_water.get_size()-Vector2i.ONE)
		if _water.get_pixelv(pixel).b>=0.5:cover=Cover.WATER
	elif survey and _tidal(p):cover=Cover.WATER
	var cell := Vector2i((p/CELL).floor())
	if _marks.has(cell):cover=_painted(p,_marks[cell],cover,under_bridge)
	return cover


func dry_at(p: Vector2, under_bridge := false) -> bool:
	return cover_at(p, under_bridge) in [Cover.LAND,Cover.PAINT]

# Test the surveyed track at its native sample spacing. A hand-placed deck
# has precedence over a painted river, which in turn overrides the base.
func build(mask: Image, extent: Vector2, graph: SimTrackGraph, doc: Dictionary) -> void:
	spans.clear()
	manual.clear()
	beds.clear()
	_marks.clear()
	_water=null
	if extent.x <= 0 or extent.y <= 0:
		return
	var bins := _marks
	for dab: Dictionary in doc.get("terrain",[]):
		var p := Vector2(dab.pos[0],dab.pos[1])
		var radius: float = dab.radius * (0.88 if dab.kind == "road" else 0.73)
		_index(bins,p,radius,{"p":p,"r2":radius*radius,"kind":dab.kind,"wet":dab.kind=="water"})
	for prop: Dictionary in doc.get("props",[]):
		if prop.kind != "bridge":
			continue
		var p := Vector2(prop.pos[0],prop.pos[1])
		var half := Vector2(448*float(prop.get("scale",1.0)),HALF)
		var axis := Vector2.from_angle(deg_to_rad(float(prop.get("rotation",0.0))))
		var path:=PackedVector2Array([p-axis*half.x,p+axis*half.x])
		manual.append({"path":path,"bounds":Rect2(path[0],Vector2.ZERO).expand(path[1]).grow(110.0)})
		_index(bins,p,half.length(),{"p":p,"axis":axis,"half":half})
	var sampled := mask != null and not mask.is_empty()
	# The original port survey is a base layer. Build spans against the
	# editor's current track, respecting later paint and any rerouting.
	if not sampled and doc.get("base","")=="salt_original" and extent==Survey.MAP:
		if not survey:survey=Survey.new(null)
	else:survey=null
	if not sampled and not survey and bins.is_empty():
		return
	var size := mask.get_size() if sampled else Vector2i.ZERO
	var ratio := Vector2(size) / extent
	_ratio=ratio
	_water=mask if sampled else null
	var end := size - Vector2i.ONE
	for edge: Dictionary in graph.edges.values():
		var pts: PackedVector2Array = edge.pts
		var weights := PackedFloat32Array()
		var cover_line:=PackedByteArray()
		cover_line.resize(pts.size())
		var last_water:=-1
		for i in range(1,pts.size()):
			var p := (pts[i-1]+pts[i])*0.5
			var cover := Cover.LAND
			if sampled:
				# Check both shoulders as well as the centre. A shoreline
				# grazing a bend can otherwise cut the girder into stubs.
				var cross:=pts[i-1].direction_to(pts[i]).orthogonal()*21.0
				for k in range(-1,2):
					if mask.get_pixelv(Vector2i((p+cross*k)*ratio).clamp(Vector2i.ZERO,end)).b>=0.5:
						cover=Cover.WATER
						break
			elif survey and _tidal(p):cover=Cover.WATER
			if not bins.is_empty():
				var cell := Vector2i((p/CELL).floor())
				if bins.has(cell):
					cover = _painted(p,bins[cell],cover)
			cover_line[i]=cover
			if cover==Cover.WATER:
				if last_water>=0 and edge.cum[i-1]-edge.cum[last_water]<108.0:
					for j in range(last_water+1,i):cover_line[j]=Cover.WATER
				last_water=i
			elif cover!=Cover.LAND:last_water=-1
		var start:=-1
		for i in range(1,pts.size()):
			var cover:=cover_line[i]
			if cover in [Cover.WATER,Cover.DECK]:
				if weights.is_empty():
					weights.resize(pts.size())
					weights.fill(1.0)
				weights[i-1] = 0.0
				weights[i] = 0.0
			var wet := cover == Cover.WATER
			if wet and start < 0:
				start = i-1
			if start >= 0 and (not wet or i == pts.size()-1):
				_span(pts.slice(start,i+1 if wet else i),start>0 and cover_line[start]!=Cover.DECK,not wet and cover!=Cover.DECK)
				start = -1
		if not weights.is_empty():
			_fade(pts,weights)
			beds[edge.id] = weights

# Samples get closer near turnouts. Fade by travelled distance on both banks.
static func _fade(pts: PackedVector2Array, weights: PackedFloat32Array) -> void:
	for step: int in [1,-1]:
		var distance := FADE
		for i in range(0 if step > 0 else pts.size()-1,pts.size() if step > 0 else -1,step):
			if weights[i] == 0.0:
				distance = 0.0
			elif distance < FADE:
				distance += pts[i].distance_to(pts[i-step])
				weights[i] = minf(weights[i],smoothstep(0,FADE,distance))

static func _index(bins: Dictionary, p: Vector2, r: float, mark: Dictionary) -> void:
	for y in range(floori((p.y-r)/CELL),floori((p.y+r)/CELL)+1):
		for x in range(floori((p.x-r)/CELL),floori((p.x+r)/CELL)+1):
			bins.get_or_add(Vector2i(x,y),[]).append(mark)

static func _painted(p: Vector2, marks: Array, cover: Cover, under_bridge := false) -> Cover:
	for i in range(marks.size()-1,-1,-1):
		var item: Dictionary = marks[i]
		var delta: Vector2 = p-item.p
		if item.has("axis"):
			if under_bridge:continue
			if absf(delta.dot(item.axis)) <= item.half.x and absf(delta.cross(item.axis)) <= item.half.y:
				return Cover.DECK
		elif delta.length_squared() <= item.r2:
			return Cover.WATER if item.wet else Cover.PAINT
	return cover

func _span(path: PackedVector2Array, first: bool, last: bool) -> void:
	var box := Rect2(path[0],Vector2.ZERO)
	for p in path:
		box = box.expand(p)
	if box.size.length_squared() > 0.01:
		# Same vertices for the rendered deck and impacts. End caps are
		# square, so a shell on the approach never scores the bridge.
		var rim:=PackedVector2Array()
		rim.resize(2*path.size())
		for i in path.size():
			var cross:=_normal(path,i)*HALF
			rim[i]=path[i]+cross
			rim[-1-i]=path[i]-cross
		spans.append({"path":path,"rim":rim,"bounds":box.grow(110.0),"first":first,"last":last})

static func _normal(path:PackedVector2Array,i:int) -> Vector2:
	return path[maxi(0,i-1)].direction_to(path[mini(path.size()-1,i+1)]).orthogonal()

static func _detail(span: Dictionary) -> void:
	var path: PackedVector2Array = span.path
	var points := PackedVector2Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var piers := PackedVector2Array()
	var length := 0.0
	for i in range(1,path.size()):length+=path[i-1].distance_to(path[i])
	var spacing:=length/maxi(1,roundi(length/224.0))
	var distance := 0.0
	var next := spacing
	for i in path.size():
		var normal := _normal(path,i)
		if i>0:
			var step:=path[i-1].distance_to(path[i])
			distance+=step
			var n := points.size()
			indices.append_array(PackedInt32Array([n-2,n-1,n,n-1,n+1,n]))
			while next<=distance and next<length-8 and step>0.001:
				var at:=path[i].lerp(path[i-1],(distance-next)/step)
				piers.append(at+normal*HALF)
				piers.append(at-normal*HALF)
				next+=spacing
		points.append(path[i]+normal*HALF)
		points.append(path[i]-normal*HALF)
		uvs.append(Vector2(distance/Finish.PERIOD,0))
		uvs.append(Vector2(distance/Finish.PERIOD,1))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	span.deck = ArrayMesh.new()
	span.deck.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	span.piers = piers
	span.length = length

# Match the texture's twelve diagonal members per repeat, interpolating the
# edge normals as the mesh does. A hand-placed bridge has only two vertices.
static func _members(span: Dictionary) -> void:
	var path: PackedVector2Array = span.path
	var normals := PackedVector2Array()
	for i in path.size():
		normals.append(_normal(path,i))
	span.normals = normals
	span.rims = []
	span.braces = []
	for side: int in [-1,1]:
		var rim := PackedVector2Array()
		var braces := PackedVector2Array()
		var distance := 0.0
		var joint := 0
		var pitch := Finish.PERIOD/12.0
		for i in path.size():
			rim.append(path[i]+normals[i]*side*(HALF-2.5))
			if i == 0: continue
			var step := path[i-1].distance_to(path[i])
			while step > 0.0 and joint*pitch <= distance+step:
				var t := (joint*pitch-distance)/step
				var at := path[i-1].lerp(path[i],t)
				var n := normals[i-1].lerp(normals[i],t)
				braces.append(at+n*side*(HALF-3.5-pitch*.34*(joint%2)))
				joint += 1
			distance += step
		var tail := fposmod(distance,pitch*2.0)
		if braces.is_empty() or distance-(joint-1)*pitch > .1:
			var inset := 3.5+.34*minf(tail,pitch*2.0-tail)
			braces.append(path[-1]+normals[-1]*side*(HALF-inset))
		span.rims.append(rim)
		span.braces.append(braces)

func _girders(c: CanvasItem, span: Dictionary, area: Rect2) -> void:
	if not span.has("braces"): _members(span)
	var cast := solar.offset(1.6)
	for k in 2:
		var braces: PackedVector2Array = span.braces[k]
		for i in range(1,braces.size()):
			var a := braces[i-1]
			if not area.has_point(a): continue
			var b := braces[i]
			if solar.sun.z > 0.0:
				c.draw_line(a+cast,b+cast,solar.shadow(.44),3.0,true)
			if solar.materials:
				solar.bevel(c,a,b,Color("#756c5bd0"),3.5)
		if solar.materials:
			solar.rim(c,span.rims[k],span.normals,k*2-1,Color("#888b7bdf"),2.5)

func draw(c: CanvasItem, area: Rect2, zoom: float) -> void:
	for span: Dictionary in spans+manual:
		if not span.bounds.intersects(area):continue
		var path: PackedVector2Array = span.path
		if zoom<0.105:
			c.draw_polyline(path,Color("292e2f"),maxf(86,8.0/zoom),true)
			c.draw_polyline(path,Color("929383"),maxf(72,6.8/zoom),true)
			continue
		if not span.has("deck"):_detail(span)
		Finish.prepare()
		if solar.sun.z < 0.0:
			c.draw_mesh(span.deck,Finish.deck,Transform2D(0,Vector2(10,16)),Color("1523254f"))
			c.draw_mesh(span.deck,Finish.deck,Transform2D(0,Vector2(6,10)),Color("15191792"))
		elif solar.sun.z > 0.0:
			var cast := solar.offset(16.0)
			c.draw_mesh(span.deck,Finish.deck,Transform2D(0,cast),solar.shadow(.28))
			c.draw_mesh(span.deck,Finish.deck,Transform2D(0,cast*.90),solar.shadow(.38))
		for i in range(0,span.piers.size(),2):
			if area.grow(105).has_point(span.piers[i]):
				Finish.pier(c,span.piers[i],span.piers[i+1],not dry_at(span.piers[i],true),not dry_at(span.piers[i+1],true),solar)
		if span.length>54.0:
			if span.get("first",true):Finish.bank(c,path[0],path[0].direction_to(path[1]),solar)
			if span.get("last",true):Finish.bank(c,path[-1],path[-1].direction_to(path[-2]),solar)
		c.draw_mesh(span.deck,Finish.deck)
		if solar.sun.z > 0.0 and zoom > .24:
			_girders(c,span,area.grow(64.0))
