extends RefCounted

# Derived scenery only. Survey once per edited map, animate from the live
# train and switch graph without changing the document or rail simulation.
const Art := preload("res://view/editor/wayside_art.gd")
const CELL := 192.0
const REACH := 258.0
var gates := []
var lights := []
var junctions := []
var light_strength := 0.0
var _tracks := {}
var _sites := []
var _extent := Rect2()
var _ground
var _graph: SimTrackGraph

func build(graph: SimTrackGraph, doc: Dictionary, ground) -> void:
	_graph=graph
	_extent=Rect2(0,0,doc.map_size[0],doc.map_size[1])
	_tracks.clear()
	_sites.clear()
	gates.clear()
	lights.clear()
	junctions.clear()
	var roads: bool=doc.terrain.any(func(d):return d.kind=="road")
	var auto: bool=doc.has("landform") and doc.landform.get("auto_crossings",true)
	if not roads and not auto and not graph.nodes.values().any(func(n):return n.type=="junction"):return
	_ground=ground
	for prop: Dictionary in doc.props:
		if prop.kind=="bridge":continue
		var radius: float=ground.prop_size(prop.kind,prop.get("scale",1.0)).length()*0.44
		_sites.append([Vector2(prop.pos[0],prop.pos[1]),radius])
	for edge: Dictionary in graph.edges.values():
		var pts: PackedVector2Array=edge.pts
		for i in range(1,pts.size()):
			var cell:=Vector2i(((pts[i-1]+pts[i])/(2*CELL)).floor())
			_tracks.get_or_add(cell,[]).append([edge.id,i])
	for node: Dictionary in graph.nodes.values():
		if node.type=="junction":_signals(node)
	if roads:_painted_roads(doc.terrain)
	if auto:
		for unit: Dictionary in doc.enemies:
			_sites.append([Vector2(unit.pos[0],unit.pos[1]),44.0])
		_service_roads(int(doc.landform.seed))
	_tracks.clear()
	_sites.clear()
	_ground=null

func _clear(p: Vector2, radius: float, skip := "") -> bool:
	if not _extent.grow(-radius).has_point(p) or not _ground.crossings.dry_at(p):return false
	for site: Array in _sites:
		if p.distance_squared_to(site[0])<pow(radius+site[1],2):return false
	var cell:=Vector2i((p/CELL).floor())
	for y in range(cell.y-1,cell.y+2):
		for x in range(cell.x-1,cell.x+2):
			for pair: Array in _tracks.get(Vector2i(x,y),[]):
				if pair[0]==skip:continue
				var pts: PackedVector2Array=_graph.edges[pair[0]].pts
				var i: int=pair[1]
				if p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p,pts[i-1],pts[i]))<pow(radius+30,2):return false
	return true

func _signals(node: Dictionary) -> void:
	junctions.append(node.pos)
	for id: String in node.branches:
		if not _graph.edges.has(id):continue
		var edge: Dictionary=_graph.edges[id]
		var dir:=1 if edge.from==node.id else -1
		# Put each head on the outside of its branch, clear of the adjacent
		# line. A wet throat can push the signal further up the approach.
		for d: int in [185,245,125,310,390,475]:
			if d>edge.length*0.65:continue
			var at: Dictionary=_graph.sample_directed(id,d,dir)
			var heading:=Vector2.from_angle(at.angle)
			var placed:=false
			for side: int in [-1,1]:
				var p: Vector2=at.pos+heading.orthogonal()*(side*62)
				if not _clear(p,23) or not _ground.crossings.dry_at(at.pos):continue
				if not _ground.crossings.dry_at(p+heading.orthogonal()*side*18):continue
				if _ground.crossings.brush_at(p)=="road":continue
				lights.append({"pos":p,"dir":heading,"node":node.id,"branch":id})
				_sites.append([p,35.0])
				placed=true
				break
			if placed:break

# Use the stroke centre line, not a single broad dab or a road running
# parallel to a rail. Later terrain strokes can erase a crossing.
func _painted_roads(terrain: Array) -> void:
	for k in range(1,terrain.size()):
		var a: Dictionary=terrain[k-1]
		var b: Dictionary=terrain[k]
		if a.kind!="road" or b.kind!="road":continue
		var p:=Vector2(a.pos[0],a.pos[1])
		var q:=Vector2(b.pos[0],b.pos[1])
		if p.distance_to(q)>0.88*(a.radius+b.radius) or p==q:continue
		var low:=Vector2i(((p.min(q)-Vector2.ONE*20)/CELL).floor())
		var high:=Vector2i(((p.max(q)+Vector2.ONE*20)/CELL).floor())
		for y in range(low.y,high.y+1):
			for x in range(low.x,high.x+1):
				for pair: Array in _tracks.get(Vector2i(x,y),[]):
					var e: Dictionary=_graph.edges[pair[0]]
					var i: int=pair[1]
					var u: Vector2=e.pts[i-1]
					var v: Vector2=e.pts[i]
					var hit=Geometry2D.segment_intersects_segment(p,q,u,v)
					if hit==null or absf(u.direction_to(v).cross(p.direction_to(q)))<0.78:continue
					var s: float=e.cum[i-1]+u.distance_to(hit)
					if _ground.crossings.brush_at(hit)=="road":
						_try_gate(e,s,false)

func _service_roads(seed_value: int) -> void:
	# Bounded density on regional maps. Search several dry, straight
	# stretches rather than forcing a road across a bridge or a turnout.
	var remaining:=clampi(roundi(_extent.size.length()/2950),1,18)
	for edge: Dictionary in _graph.edges.values():
		if edge.length<720:continue
		var count:=clampi(ceili(edge.length/115),4,60)
		var phase:=posmod(hash([seed_value,edge.id]),count)
		for j in count:
			var s: float=320+(edge.length-640)*((phase+j)%count+0.5)/count
			if _try_gate(edge,s,true):
				remaining-=1
				if remaining<=0:return
				break

func _try_gate(edge: Dictionary, s: float, auto: bool) -> bool:
	if s<135 or s>edge.length-135:return false
	# A short spit can be bridged even when its centre pixel is dry.
	var weights: PackedFloat32Array=_ground.crossings.beds.get(edge.id,PackedFloat32Array())
	if not weights.is_empty():
		for i in range(maxi(0,edge.cum.bsearch(s-52)-1),mini(weights.size(),edge.cum.bsearch(s+52)+1)):
			if weights[i]<1.0:return false
	var sample: Dictionary=_graph.sample_raw_edge(edge.id,s)
	var p: Vector2=sample.pos
	var along:=Vector2.from_angle(sample.angle)
	var normal:=along.orthogonal()
	for gate: Dictionary in gates:
		if p.distance_to(gate.pos)<(1580 if auto else 210):return false
	for node: Dictionary in _graph.nodes.values():
		if node.type=="junction" and node.pos.distance_to(p)<340:return false
	for signum: int in [-1,1]:
		var end: Dictionary=_graph.sample_raw_edge(edge.id,s+signum*64)
		if absf((end.pos-p).dot(normal))>3 or not _ground.crossings.dry_at(end.pos):return false
	if not _clear(p,75,edge.id):return false
	for signum: int in [-1,1]:
		var axis:=normal*signum
		if not auto and _ground.crossings.brush_at(p+axis*53)!="road":return false
		for dist in range(60,271 if auto else 101,40):
			var at:=p+axis*dist
			var half:=90 if dist>=180 else 53
			if not _clear(at,half,edge.id):return false
			for side: int in [-1,0,1]:
				var test:=at+along*half*side
				if not _ground.crossings.dry_at(test):return false
				if auto and _ground.crossings.brush_at(test) in ["woods","rock","road","water"]:return false
		if auto and not _ground.crossings.dry_at(p+axis*330):return false
	gates.append({"pos":p,"dir":along,"auto":auto,"edge":edge.id,"s":s})
	return true

func on_approach(p: Vector2, radius: float) -> bool:
	for gate: Dictionary in gates:
		if not gate.auto and p.distance_to(gate.pos)<radius+92:return true
		if not gate.auto:continue
		var axis: Vector2=gate.dir
		var delta: Vector2=p-gate.pos
		if absf(delta.dot(axis))<radius+98 and absf(delta.cross(axis))<REACH+radius+72:return true
	return false

func panels(c: CanvasItem, area: Rect2) -> void:
	for gate: Dictionary in gates:
		if area.grow(80).has_point(gate.pos):Art.panels(c,gate.pos,gate.dir)

static func aspect(light: Dictionary, graph: SimTrackGraph) -> String:
	var node: Dictionary=graph.nodes[light.node]
	if node.branches[node.switch_index]!=light.branch:return "red"
	return "amber" if node.locked_by!="" else "green"

# The tape knows the actual route through a facing turnout. A train
# passing on a neighbouring siding must not operate this barrier.
static func closure(gate: Dictionary, graph: SimTrackGraph, train: SimConsist) -> float:
	if not train:return 0
	var nearest:=INF
	for car: Dictionary in train.cars:
		if car.edge_id==gate.edge:
			nearest=minf(nearest,absf(gate.s-car.raw_s)-car.length*0.5)
	if nearest>155:
		for signum: int in [1,-1]:
			nearest=minf(nearest,train.distance_ahead(graph,signum,gate.edge,gate.s,395))
	return 1.0-smoothstep(155,395,nearest)

func live(c: CanvasItem, area: Rect2, zoom: float, graph: SimTrackGraph, train: SimConsist=null, clock:=0.0) -> void:
	if zoom<0.105:return
	var strength:=clampf(light_strength,0.0,1.0)
	for light: Dictionary in lights:
		if area.grow(46).has_point(light.pos):
			Art.signal_head(c,light.pos,light.dir,aspect(light,graph),zoom,strength)
	for gate: Dictionary in gates:
		if area.grow(116).has_point(gate.pos):
			Art.crossing(c,gate.pos,gate.dir,closure(gate,graph,train),clock,zoom,strength)
