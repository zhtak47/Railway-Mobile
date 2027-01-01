extends RefCounted
const Ground := preload("res://view/editor/landscape.gd")
const Finish := preload("res://view/editor/rail_finish.gd")
var ground := Ground.new()
var checks := preload("res://view/editor/check_rails.gd").new()
var _revision := -1
var cached_graph: SimTrackGraph
var pieces := []
var terminals := []
const VERGE := preload("res://assets/salt/salt_outcrops.png")

# Cull chunks independently, but use the complete curve for both the
# tangent and the texture phase on either side of a chunk boundary.
func _survey(graph: SimTrackGraph) -> void:
	cached_graph = graph
	pieces.clear()
	terminals.clear()
	for edge: Dictionary in graph.edges.values():
		var pts: PackedVector2Array = edge.pts
		var head: bool = graph.nodes.has(edge.from) and graph.nodes[edge.from].type=="buffer"
		var tail: bool = graph.nodes.has(edge.to) and graph.nodes[edge.to].type=="buffer"
		for start in range(0,pts.size()-1,80):
			var path := pts.slice(start,mini(pts.size(),start+81))
			var box := Rect2(path[0],Vector2.ZERO)
			for p in path:box = box.expand(p)
			pieces.append({"path":path,"bounds":box.grow(85),"edge":edge,"start":start,"head":head,"tail":tail})
		if pts.size()<2:continue
		for back: bool in [false,true]:
			if (tail if back else head):
				var p := pts[-1] if back else pts[0]
				var into := p.direction_to(pts[-2] if back else pts[1])
				terminals.append(Transform2D(into.angle(),p))

func draw(c: CanvasItem, doc: Dictionary, graph: SimTrackGraph, visible_world: Rect2, zoom: float, static_lights := true) -> void:
	if c.texture_repeat!=CanvasItem.TEXTURE_REPEAT_ENABLED:c.texture_repeat=CanvasItem.TEXTURE_REPEAT_ENABLED
	if c.texture_filter!=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS:c.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	ground.draw(c,doc,visible_world,zoom,graph)
	if graph!=cached_graph:_survey(graph)
	var spans=ground.crossings
	if _revision!=ground.crossing_id:
		checks.build(graph,spans)
		_revision=ground.crossing_id
	var active := []
	for section: Dictionary in pieces:
		if section.bounds.intersects(visible_world):active.append(section)
	if zoom<0.105:
		ground.draw_bridges(c,visible_world,zoom)
		for section: Dictionary in active:
			c.draw_polyline(section.path,Color("292925e5"),maxf(45,4.8/zoom),true)
		for section: Dictionary in active:
			c.draw_polyline(section.path,Color("c7bfac"),maxf(15,1.85/zoom),true)
		return
	Finish.prepare()
	var dry: bool = doc.landform.preset=="coast" if doc.has("landform") else doc.base!="grass"
	var tint := Color("ffefd3") if dry else Color("eae7d7")
	for s: Dictionary in active:
		if not s.has("bed") or s.get("revision",-1)!=ground.crossing_id:
			_detail(s,spans.beds.get(s.edge.id,PackedFloat32Array()))
			s.revision=ground.crossing_id
		c.draw_mesh(s.bed,Finish.shoulder,Transform2D.IDENTITY,tint)
		if zoom>0.24:
			for patch in s.scrub:
				c.draw_texture_rect_region(VERGE,patch[0],patch[1],Color("d1b692c2") if dry else Color("bdbd9edb"))
	for end:Transform2D in terminals:
		if visible_world.grow(70).has_point(end.origin):
			c.draw_texture_rect(Finish.endcap,Rect2(end.origin-Vector2.ONE*60,Vector2.ONE*120),false,tint)
	checks.draw_bed(c,visible_world,zoom)
	ground.draw_bridges(c,visible_world,zoom)
	for s: Dictionary in active:
		c.draw_mesh(s.track,Finish.sleepers)
	ground.wayside.panels(c,visible_world)
	for s: Dictionary in active:
		c.draw_mesh(s.track,Finish.steel)
	checks.draw_rails(c,visible_world,zoom)
	if static_lights:ground.wayside.live(c,visible_world,zoom,graph)
	if zoom<0.23:
		var blend:=1.0-smoothstep(0.105,0.23,zoom)
		for section: Dictionary in active:
			c.draw_polyline(section.path,Color(0.92,0.88,0.78,blend*0.7),1.5/zoom,true)
	else:
		for end:Transform2D in terminals:
			if visible_world.grow(70).has_point(end.origin):_bumper(c,end)

func _detail(section: Dictionary, weights: PackedFloat32Array) -> void:
	var pts: PackedVector2Array = section.edge.pts
	var cum: PackedFloat64Array = section.edge.cum
	var base:=PackedVector2Array()
	var running:=PackedVector2Array()
	var uv:=PackedVector2Array()
	var ink:=PackedColorArray()
	var tris:=PackedInt32Array()
	section.scrub=[]
	for j: int in section.path.size():
		var i: int = section.start+j
		var p:=pts[i]
		var normal:=pts[maxi(0,i-1)].direction_to(pts[mini(pts.size()-1,i+1)]).orthogonal()
		var along:=cum[i]
		var v:=0.93+0.075*sin(p.x*0.021+p.y*0.013)
		var tone:=Color(v,v,v,1.0 if weights.size()!=pts.size() else weights[i])
		if section.head:tone.a*=smoothstep(0,36,along)
		if section.tail:tone.a*=smoothstep(0,36,cum[-1]-along)
		for side: int in [-1,1]:
			var spread:=0.94+0.06*sin(along*0.03+side*0.94)+0.038*cos(along*0.079+0.74*side)
			if j and tone.a>0.99 and along>96 and along<cum[-1]-96:
				var roll:=posmod(hash([section.edge.id,i,side]),5011)
				if roll<480:
					var half:=float(7+roll%11)
					var pos:=p+normal*side*(40.0+roll%28)
					var crop:=Rect2(1028,4,504,504) if roll%3 else Rect2(4,516,504,504)
					if ground.crossings.dry_at(pos) and ground.crossings.dry_at(pos+normal*side*half) and not ground.wayside.on_approach(pos,half) and ground.crossings.brush_at(pos)!="road":
						section.scrub.append([Rect2(pos-Vector2.ONE*half,Vector2.ONE*half*2.0),crop])
			base.append(p+normal*(side*Finish.BED*0.5*spread))
			running.append(p+normal*(side*Finish.SLEEPER*0.5))
			ink.append(tone)
			uv.append(Vector2(along/Finish.PERIOD,0.0 if side==1 else 1.0))
		if j>0:
			var n:=j*2
			tris.append_array(PackedInt32Array([n-2,n-1,n,n-1,n+1,n]))
	var arrays:=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_TEX_UV]=uv
	arrays[Mesh.ARRAY_INDEX]=tris
	arrays[Mesh.ARRAY_VERTEX]=running
	section.track=ArrayMesh.new()
	section.track.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	arrays[Mesh.ARRAY_VERTEX]=base
	arrays[Mesh.ARRAY_COLOR]=ink
	section.bed=ArrayMesh.new()
	section.bed.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)

static func _bumper(c: CanvasItem, xf: Transform2D) -> void:
	# A low timber baulk tied to both rails, with iron end plates.
	for side:int in [-1,1]:
		var p:=xf*Vector2(0,side*9)
		c.draw_line(p-xf.x*8,p+xf.x*19,Color("26231ed4"),6)
		c.draw_line(p-xf.x*7,p+xf.x*17,Color("78573e"),3)
	for style in [[6,11,"211b19a6"],[0,10,"211c18"],[0,7,"775337"],[-2,1.4,"c09565"]]:
		var mid:=xf.origin+xf.x*float(style[0])
		c.draw_line(mid-xf.y*18,mid+xf.y*18,Color(style[2]),float(style[1]),true)
	for side: int in [-1,1]:
		var tip:=xf*Vector2(0,side*11)
		c.draw_line(tip-xf.y*2,tip+xf.y*2,Color("252320"),9)
		c.draw_circle(tip,1.3,Color("c7b698"))
