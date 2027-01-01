extends RefCounted
const Doc := preload("res://sim/mission/editor_doc.gd")

static func coord(p: Vector2) -> Array:
	return [snappedf(p.x,0.1),snappedf(p.y,0.1)]

static func nearest(pts: Variant, pos: Vector2) -> Dictionary:
	var result := {"d":INF,"index":0,"pos":pos}
	for j in range(1,pts.size()):
		var point := Geometry2D.get_closest_point_to_segment(pos,pts[j-1],pts[j])
		var d := pos.distance_to(point)
		if d < result.d:
			result = {"d":d,"index":j,"pos":point}
	return result

static func controls(edge: Dictionary) -> PackedVector2Array:
	var line := PackedVector2Array()
	for point in edge.points:
		line.append(Doc.vec(point))
	return line

static func snap(graph: SimTrackGraph, p: Vector2, radius: float, skip:="") -> Dictionary:
	var result := {"node":"","edge":"","pos":p}
	var best := radius
	for n: Dictionary in graph.nodes.values():
		if n.id == skip:
			continue
		var d := p.distance_to(n.pos)
		if d<best:
			best = d
			result = {"node":n.id,"edge":"","pos":n.pos}
	if result.node == "":
		for edge: Dictionary in graph.edges.values():
			if skip in [edge.from,edge.to]:
				continue
			var hit := nearest(edge.pts,p)
			if hit.d<best*.80:
				best = hit.d/.80
				result = {"node":"","edge":edge.id,"pos":hit.pos}
	return result

static func add_node(doc: Dictionary,p: Vector2) -> String:
	var id := Doc.next_id(doc.nodes,"N")
	doc.nodes.append({"id":id,"label":"站点 %02d"%(doc.nodes.size()+1),"pos":coord(p),"trunk":"","default_branch":0})
	if doc.start=="":
		doc.start=id
	return id

static func link(doc: Dictionary,a: String,b: String,via: Array=[]) -> String:
	var eid := Doc.next_id(doc.edges,"E")
	var points := [Doc.find(doc.nodes,a).pos.duplicate()]
	points.append_array(via)
	points.append(Doc.find(doc.nodes,b).pos.duplicate())
	doc.edges.append({"id":eid,"from":a,"to":b,"points":points})
	return eid

static func attach(doc: Dictionary,point: Dictionary) -> String:
	if point.node!="":
		return point.node
	if point.edge=="":
		return add_node(doc,point.pos)
	var edge := Doc.find(doc.edges,point.edge)
	for end in [edge.from,edge.to]:
		if Doc.vec(Doc.find(doc.nodes,end).pos).distance_to(point.pos)<85:
			return end
	var p := add_node(doc,point.pos)
	var j: int = nearest(controls(edge),point.pos).index
	var old: String = edge.to
	var rest: Array = edge.points.slice(j,-1)
	if not rest.is_empty() and Doc.vec(rest[0]).distance_to(point.pos)<45:
		rest.pop_front()
	edge.to = p
	edge.points = edge.points.slice(0,j)
	if edge.points.size()>1 and Doc.vec(edge.points.back()).distance_to(point.pos)<45:
		edge.points.pop_back()
	edge.points.append(coord(point.pos))
	var right := link(doc,p,old,rest)
	var far := Doc.find(doc.nodes,old)
	if far.trunk==edge.id:
		far.trunk=right
	Doc.find(doc.nodes,p).trunk=edge.id
	return p

static func move_node(doc:Dictionary,n:Dictionary,pos:Vector2) -> void:
	n.pos=coord(pos)
	for e:Dictionary in doc.edges:
		if e.from==n.id:
			e.points[0]=n.pos.duplicate()
		if e.to==n.id:
			e.points[-1]=n.pos.duplicate()

static func merge(doc:Dictionary,source:String,target:String) -> void:
	if source==target:
		return
	var node := Doc.find(doc.nodes,target)
	for e:Dictionary in doc.edges:
		if e.from==source:
			e.from=target
			e.points[0]=node.pos.duplicate()
		if e.to==source:
			e.to=target
			e.points[-1]=node.pos.duplicate()
	doc.edges=doc.edges.filter(func(e):return e.from!=e.to)
	for t in doc.tasks:
		if t.node==source:
			t.node=target
	if doc.start==source:
		doc.start=target
	doc.nodes.erase(Doc.find(doc.nodes,source))

static func check(doc:Dictionary,g:SimTrackGraph,bundle:Dictionary,inherit_train:=false) -> Array:
	var issues: Array = []
	var begin := Doc.incident(doc,doc.start)
	if begin.size()!=1:
		issues.append(["起点需要一条出站轨","nodes",doc.start])
	var seen := {}
	var pending := [doc.start] if begin.size()==1 else []
	while not pending.is_empty():
		var node: String = pending.pop_back()
		if seen.has(node):
			continue
		seen[node]=true
		for eid in Doc.incident(doc,node):
			var edge: Dictionary = g.edges[eid]
			pending.append(edge.to if edge.from==node else edge.from)
	for node in g.nodes.values():
		if not seen.has(node.id):
			issues.append(["未接通 · "+str(node.label),"nodes",node.id])
	for edge:Dictionary in g.edges.values():
		if edge.length<85:
			issues.append(["轨道太短 · "+str(edge.id),"edges",edge.id])
		var last:Vector2 = edge.pts[0]
		var heading := Vector2.ZERO
		var inside := Rect2(Vector2.ZERO,Doc.vec(doc.map_size)).grow(1)
		for point in edge.pts:
			if not inside.has_point(point):
				issues.append(["曲线越界 · "+str(edge.id),"edges",edge.id])
				break
			if last.distance_to(point)<42:
				continue
			var v := last.direction_to(point)
			if not heading.is_zero_approx() and v.dot(heading)<0.5:
				issues.append(["曲线急折 · "+str(edge.id),"edges",edge.id])
				break
			last=point
			heading=v
	for n:Dictionary in g.nodes.values():
		if n.type=="pass":
			var dirs := []
			for eid in Doc.incident(doc,n.id):
				var e:Dictionary = g.edges[eid]
				dirs.append(n.pos.direction_to(g.sample_directed(eid,minf(e.length,80),1 if e.from==n.id else -1).pos))
			if dirs[0].dot(dirs[1])>0.1:
				issues.append(["站口急折 · "+n.label,"nodes",n.id])
	if not inherit_train:
		var quote:=SimGarageValidator.evaluate_loadout(doc.loco,doc.cars,{"budget":100000000},bundle.locos,bundle.wagons,bundle.turrets,999,true,doc.rear)
		if not quote.can_depart:
			issues.append([str(quote.errors[0]),"cars",""])
		elif begin.size()==1 and g.edges[begin[0]].length < quote.train_length + 80:
			issues.append(["出站轨不足 %d u"%ceili(quote.train_length+80),"edges",begin[0]])
	var cargo:=0
	for i in doc.tasks.size():
		var goal:Dictionary=doc.tasks[i]
		if goal.kind!="kill" and not seen.has(goal.node):
			issues.append(["目标 %d 未接通"%(i+1),"tasks",i])
		if goal.kind=="kill":
			var available := {}
			var groups := {0:true}
			for unit in doc.enemies:
				if int(unit.group)==0:available[unit.id]=true
			for step in doc.events.size():
				var count:=available.size()
				for ev in doc.events:
					if ev.action!="attack" or groups.has(int(ev.value)):continue
					if ev.when=="task" and ev.at>i:continue
					if ev.when=="kills" and ev.at>available.size():continue
					groups[int(ev.value)]=true
					for unit in doc.enemies:
						if int(unit.group)==int(ev.value):available[unit.id]=true
				if count==available.size():break
			if goal.value>available.size():
				issues.append(["目标 %d 可用敌军不足"%(i+1),"tasks",i])
		if goal.kind=="pickup":
			cargo+=1
		if goal.kind=="drop":
			cargo-=1
			if cargo<0:
				issues.append(["目标 %d 缺少接货"%(i+1),"tasks",i])
	for i in doc.events.size():
		var event:Dictionary=doc.events[i]
		if event.when=="station" and not seen.has(event.get("station","")):
			issues.append(["触发 %d 未指定车站"%(i+1),"events",i])
		if event.when=="task" and event.at>doc.tasks.size():
			issues.append(["触发 %d 目标数过大"%(i+1),"events",i])
		if event.action=="attack" and (event.value<1 or not doc.enemies.any(func(e):return e.group==event.value)):
			issues.append(["触发 %d 缺少敌群"%(i+1),"events",i])
	return issues

# A rehearsal uses its own tape and spring switches. No scene, combat or player save is involved.
var train: SimConsist
var test_graph: SimTrackGraph
var visited := {}
var distance := 0.0
var passes:={}
var last_edge:=""
var active := false
var report := ""
var route := PackedVector2Array()

func run(doc:Dictionary,bundle:Dictionary) -> String:
	var links := Doc.incident(doc,doc.start)
	if links.size()!=1:
		return "先选择只有一条轨道的出发站"
	var quote := SimGarageValidator.evaluate_loadout(doc.loco,doc.cars,{"budget":100000000},bundle.locos,bundle.wagons,bundle.turrets,999,true,doc.rear)
	if not quote.can_depart:
		return str(quote.errors[0])
	test_graph=SimTrackGraph.new()
	test_graph.build_from_level(Doc.rail(doc))
	var edge:Dictionary=test_graph.edges[links[0]]
	if edge.length < quote.train_length + 80:
		return "出发轨道太短，请延长至 %d u"%ceili(quote.train_length + 80)
	var cars:Array[Dictionary]=[bundle.locos[doc.loco]]
	for car in doc.cars:
		cars.append(bundle.wagons[car.wagon_id])
	if doc.rear:
		cars.append(bundle.locos[doc.loco])
	train=SimConsist.new()
	train.initialize_on_edge("probe",test_graph,edge.id,quote.train_length+16-cars[0].length*0.5,1 if edge.from==doc.start else -1,cars)
	visited={edge.id:true}
	passes.clear()
	last_edge=""
	active=true
	distance=0
	route=PackedVector2Array([train.cars[0].pos])
	return ""

func advance(delta:float,speed:float) -> void:
	if not active:
		return
	var remain:=minf(0.12,delta)*speed
	while remain>0.0001:
		var d:=minf(remain,32)
		remain-=d
		var before := train.front_bumper_u
		var result:=train.advance_distance(test_graph,d)
		distance+=train.front_bumper_u-before
		var nose:Dictionary=train.cars[0]
		visited[nose.edge_id]=true
		if nose.edge_id!=last_edge:
			last_edge=nose.edge_id
			var section:=[last_edge,nose.dir,hash(test_graph.snapshot_switches())]
			if passes.has(section):
				report="重复岔向形成环线    ·    已通过 %d 段"%visited.size()
				active=false
				return
			passes[section]=true
		for car in train.cars:
			if not car.pos.is_finite():
				report="通过失败 · "+str(car.edge_id)
				active=false
				return
		if route[-1].distance_to(nose.pos)>36:
			route.append(nose.pos)
		if not result.blocked.is_empty():
			var stop:Dictionary=test_graph.nodes[result.blocked.node_id]
			report="通过 %d 段  ·  到达 %s"%[visited.size(),stop.label]
			active=false
			return
		if distance>1500000 or train.front_bumper_u==before:
			report="已巡行 %d 段 · 检查环线"%visited.size()
			active=false
			return
