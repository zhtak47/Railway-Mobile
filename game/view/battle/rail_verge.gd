extends RefCounted
## Construction follows the same sampled centreline as the vehicle tape.
## The underlay and check rails inherit visibility from their parent track.
const Finish := preload("res://view/editor/rail_finish.gd")
const Check := preload("res://view/editor/check_rails.gd")
const Strip := preload("res://view/battle/ballast.gdshader")
var beds := {}
var intervals := {}
var coastal: bool
var brush := ShaderMaterial.new()

func _init(sim, surface = null) -> void:
	coastal = surface != null
	Finish.prepare()
	brush.shader = Strip
	brush.set_shader_parameter("coast",coastal)
	if not coastal:
		for b:Dictionary in sim.bundle.level.terrain.get("bridges",[]):
			if not intervals.has(b.edge_id): intervals[b.edge_id]=[]
			intervals[b.edge_id].append(Vector2(b.s_range[0],b.s_range[1]))
	else:
		# Use the exact chainage recorded by the bridge survey, including
		# connections that have not yet been revealed.
		var spans := {}
		for part in surface.bridge:
			var key:String=part[3]
			if not spans.has(key): spans[key]=[]
			spans[key].append(part[4])
		for key in spans:
			spans[key].sort()
			var groups: Array[Vector2]=[]
			for x:float in spans[key]:
				if groups.is_empty() or x>groups[-1].y+19.:
					groups.append(Vector2(x-18.,x+18.))
				else:
					groups[-1].y=x+18.
			intervals[key]=groups

func dry_at(_point: Vector2) -> bool:
	# Water clearance is sampled in beds before making any curve runs.
	# Loose stone is drawn with the main strip instead of editor stamps.
	return false

func mount(line:Line2D, edge:Dictionary, graph:SimTrackGraph) -> void:
	var pts:PackedVector2Array=edge.pts
	var limits:Array=intervals.get(edge.id,[])
	var mask:=PackedFloat32Array()
	mask.resize(pts.size())
	mask.fill(1.)
	var shoulders:=PackedVector2Array()
	for i in pts.size():
		var distance:float=edge.cum[i]
		var on_bridge:=false
		for span:Vector2 in limits:
			if distance>=span.x-68 and distance<=span.y+68: mask[i]=0.
			if distance>=span.x and distance<=span.y: on_bridge=true
		if on_bridge:
			if shoulders.size()>1: _verge(line,shoulders)
			shoulders=PackedVector2Array()
		else:
			shoulders.append(pts[i])
	if shoulders.size()>1: _verge(line,shoulders)
	beds[edge.id]=mask
	var margin:=Vector2(265 if graph.nodes[edge.from].type=="junction" else 55,
			265 if graph.nodes[edge.to].type=="junction" else 55)
	var checks:=Check.new()
	checks._curves(edge,margin,self)
	beds.erase(edge.id)
	for run:Dictionary in checks.guards:
		var guard:=Node2D.new()
		guard.name="CurveGuard"
		guard.z_index=3
		guard.draw.connect(_steel.bind(guard,run.line))
		line.add_child(guard,true)

func _verge(line:Line2D, pts:PackedVector2Array) -> void:
	var strip:=Line2D.new()
	strip.name="Ballast"
	strip.points=pts
	strip.width=110
	strip.texture=Finish.shoulder
	strip.texture_mode=Line2D.LINE_TEXTURE_TILE
	strip.texture_repeat=CanvasItem.TEXTURE_REPEAT_ENABLED
	strip.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	strip.material=brush
	strip.z_index=-1
	line.add_child(strip,true)

static func _steel(c:Node2D, line:PackedVector2Array) -> void:
	c.draw_polyline(line,Color("#201b19"),3.35,true)
	c.draw_polyline(line,Color("#825d43"),2.1,true)
	c.draw_polyline(line,Color("#bcae99"),.94,true)
