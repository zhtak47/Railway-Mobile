extends RefCounted
## Derived only from surveyed track. No new objects in a saved map.
const Finish := preload("res://view/editor/rail_finish.gd")
const GAUGE := 18.0
const CURVE_RADIUS := 2050.0
var guards := []
var machines: Array[Transform2D] = []

func build(graph: SimTrackGraph, crossings) -> void:
	guards.clear()
	machines.clear()
	var throat := {}
	for node: Dictionary in graph.nodes.values():
		if node.type!="junction" or not graph.edges.has(node.trunk) or not graph.edges.has_all(node.branches):continue
		var trunk: Dictionary = graph.edges[node.trunk]
		if trunk.length<52 or node.branches.size()<2:continue
		var facing := 1 if trunk.from==node.id else -1
		var stem := graph.sample_directed(node.trunk,14,facing)
		var xf := Transform2D(stem.angle+PI,stem.pos)
		for side: int in [1,-1]:
			if _land(stem,trunk,crossings) and crossings.dry_at(xf*Vector2(0,44*side)):
				machines.append(Transform2D(xf.x,xf.y*side,xf.origin))
				break
		# The two outermost paths carry the checks opposite the frog.
		var arms := []
		for id: String in node.branches:
			var e: Dictionary = graph.edges[id]
			if e.length<65:continue
			var dir := 1 if e.from==node.id else -1
			var at: Vector2 = graph.sample_directed(id,minf(180,e.length),dir).pos
			arms.append({"id":id,"dir":dir,"angle":xf.x.angle_to(at-node.pos)})
		if arms.size()<2:continue
		arms.sort_custom(func(a,b):return a.angle<b.angle)
		var left: Dictionary = arms[0]
		var right: Dictionary = arms[-1]
		var frog := _divergence(graph,left,right)
		if frog<30:continue
		for arm: Dictionary in [left,right]:
			var edge: Dictionary = graph.edges[arm.id]
			var margin: Vector2 = throat.get(arm.id,Vector2.ZERO)
			margin[0 if arm.dir==1 else 1]=frog+75.0
			throat[arm.id]=margin
			var path := PackedVector2Array()
			for j in range(-5,6):
				var d := frog+8.0*j
				if d<16 or d>edge.length-18:continue
				var sample := graph.sample_directed(arm.id,d,arm.dir)
				if not _land(sample,edge,crossings):
					path.clear()
					break
				path.append(sample.pos)
			if path.size()>=7:_add(path,1 if arm==left else -1,true,crossings)
	for edge: Dictionary in graph.edges.values():
		_curves(edge,throat.get(edge.id,Vector2(55,55)),crossings)

# Short stretches between shoals may form part of the same deck.
static func _land(sample: Dictionary, edge: Dictionary, crossings) -> bool:
	var weights: PackedFloat32Array = crossings.beds.get(edge.id,PackedFloat32Array())
	if not weights.is_empty() and weights.size()==edge.cum.size():
		var i := mini(edge.cum.bsearch(sample.raw_s),weights.size()-1)
		if weights[i]<1.0 or weights[maxi(i-1,0)]<1.0:return false
	return crossings.dry_at(sample.pos)

# Where the diverging centrelines are one gauge apart the inner running
# rails meet. Use the lateral gap, not the saved mileage difference.
static func _divergence(g: SimTrackGraph, a: Dictionary, b: Dictionary) -> float:
	var limit := minf(580,minf(g.edges[a.id].length,g.edges[b.id].length))
	var prior := 0.0
	for d in range(10,floori(limit),10):
		var pa := g.sample_directed(a.id,d,a.dir)
		var pb := g.sample_directed(b.id,d,b.dir)
		var tangent := Vector2.from_angle(lerp_angle(pa.angle,pb.angle,0.5))
		var spread := absf(tangent.cross(pb.pos-pa.pos))
		if spread>=GAUGE:return d-10+10*(GAUGE-prior)/(spread-prior)
		prior=spread
	return 0

func _curves(edge: Dictionary, margin: Vector2, crossings) -> void:
	var pts: PackedVector2Array = edge.pts
	var cum: PackedFloat64Array = edge.cum
	var weights: PackedFloat32Array = crossings.beds.get(edge.id,PackedFloat32Array())
	# The editor can retain the previous water survey while dragging.
	if weights.size()!=pts.size():weights=PackedFloat32Array()
	var start := 0
	var side := 0
	for i in range(2,pts.size()-1):
		var bend := 0
		if i+2<pts.size() and cum[i]>=maxf(55,margin.x) and edge.length-cum[i]>=maxf(55,margin.y) and (weights.is_empty() or weights[i]>=1):
			var enter := pts[i]-pts[i-2]
			var leave := pts[i+2]-pts[i]
			var span := enter.length()+leave.length()
			# Curvature from two chords. Ignore kinks on incomplete drawings.
			if span>4 and enter.dot(leave)>0:
				var turn := enter.normalized().cross(leave.normalized())
				if absf(turn)*2*CURVE_RADIUS>span:bend=1 if turn<0 else -1
		if bend==side:continue
		if side!=0 and cum[i-1]-cum[start]>86:
			_add(pts.slice(start,i),side,false,crossings)
		start=i
		side=bend

func _add(path: PackedVector2Array, side: int, frog: bool, crossings) -> void:
	var line := PackedVector2Array()
	var stones := PackedVector2Array()
	var bounds := Rect2(path[0],Vector2.ZERO)
	for i in path.size():
		var p := path[i]
		var n := path[maxi(0,i-1)].direction_to(path[mini(path.size()-1,i+1)]).orthogonal()*side
		var tip := minf(p.distance_to(path[0]),p.distance_to(path[-1]))
		line.append(p+n*(2.3+2.45*smoothstep(0,15,tip)))
		bounds=bounds.expand(p)
		# Extra ballast on the outside shoulder and under long turnout ties.
		var toe := p+n*(19.0 if frog else -22.0)
		if (stones.is_empty() or stones[-1].distance_squared_to(toe)>930) and crossings.dry_at(toe) and crossings.dry_at(2*toe-p):
			stones.append(toe)
	guards.append({"line":line,"stones":stones,"bounds":bounds.grow(76),"frog":frog})

func draw_bed(c: CanvasItem, area: Rect2, zoom: float) -> void:
	if zoom<0.16 or not Finish.endcap:return
	for run: Dictionary in guards:
		if not run.bounds.intersects(area):continue
		for p: Vector2 in run.stones:
			var size := 95.0+posmod(hash(p),17)
			c.draw_texture_rect(Finish.endcap,Rect2(p-Vector2.ONE*size*0.5,Vector2.ONE*size),false,Color("dbcfb89a"))

func draw_rails(c: CanvasItem, area: Rect2, zoom: float) -> void:
	if zoom<0.32:return
	for run: Dictionary in guards:
		if not run.bounds.intersects(area):continue
		c.draw_polyline(run.line,Color("211b16"),3.8,true)
		c.draw_polyline(run.line,Color("876247"),2.3,true)
		c.draw_polyline(run.line,Color("dfd2af") if run.frog else Color("b9ad99"),1.05,true)
	for xf: Transform2D in machines:
		if area.grow(60).has_point(xf.origin):_machine(c,xf)

static func _machine(c: CanvasItem, xf: Transform2D) -> void:
	# Two extension timbers carry a compact geared motor and throw rod.
	for dx: int in [-8,8]:
		c.draw_line(xf*Vector2(dx,12),xf*Vector2(dx,45),Color("231e19"),6,true)
		c.draw_line(xf*Vector2(dx,13),xf*Vector2(dx,44),Color("745940"),3.8,true)
	c.draw_line(xf*Vector2(0,10),xf*Vector2(0,33),Color("211b17"),4,true)
	c.draw_line(xf*Vector2(0,11),xf*Vector2(0,33),Color("b4a28c"),1.7,true)
	for row in [[2,38,26,18,"1b160eb2"],[0,35,24,16,"26211c"],[0,35,21,13,"716044"],[0,34,19,10,"424846"],[0,30,19,1.4,"a6a18d"],[-5,34,6,8,"c18b40"],[4,34,7,7,"2d3232"]]:
		var mid := xf*Vector2(row[0],row[1])
		var half := xf.x*(float(row[2])*0.5)
		c.draw_line(mid-half,mid+half,Color(row[4]),row[3],true)
	for dx: int in [2,4,6]:
		c.draw_line(xf*Vector2(dx,32),xf*Vector2(dx,36),Color("797566"),1,true)
