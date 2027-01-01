extends RefCounted
## A fan of workshop tracks sharing the last part of one departure lead.
## Mileage counts *backwards* from the points. The west stops are placed
## by arc length so no couplers, checkpoints or downstream markers move.
const NAMES := ["正线","北机库","南机库"]
var edge := ""
var coastal := false
var choice := 0
var roads: Array[Dictionary] = []
var workshop: Array[PackedVector2Array] = []
var clearance := 0.
var tip := Vector2.ZERO

func setup(graph,level:Dictionary) -> void:
	coastal = level.get("id","")=="level_02_salt"
	if not coastal and not (level.get("id","")=="level_01_beginning" and level.get("grand",false)):
		return
	edge="A-a" if coastal else "e_start"
	if not graph.edges.has(edge):
		edge=""
		return
	var start:Vector2 = graph.edges[edge].pts[0]
	# x is relative to the headshunt stop, y to the tangent of the yard.
	var specs := [[615,-169,1234],[830,150,1450]] if coastal else [[874,-146,1500],[1110,168,1740]]
	for spec in specs:
		var joint:float=spec[2]
		var toe:Dictionary=graph.sample_raw_edge(edge,joint)
		var heel:=start+Vector2(spec[0],spec[1])
		var arc:=_fan(heel,toe.pos,toe.angle)
		var chain:=PackedFloat64Array()
		chain.resize(arc.size())
		chain[-1]=joint
		for i in range(arc.size()-2,-1,-1):
			chain[i]=chain[i+1]-arc[i].distance_to(arc[i+1])
		arc.insert(0,heel-Vector2(chain[0],0))
		chain.insert(0,0.)
		roads.append({"pts":arc,"cum":chain,"joint":joint,"toe":toe.pos,"angle":toe.angle})
		clearance=joint+maxf(70.,graph.clearance_radius)
		tip=toe.pos
	if not coastal:
		for spec in [[3,-254,405,840,-146],[35,300,595,1040,168]]:
			var stub:=_fan(start+Vector2(spec[2],spec[1]),start+Vector2(spec[3],spec[4]),0.)
			stub.insert(0,start+Vector2(spec[0],spec[1]))
			workshop.append(stub)

static func _fan(heel:Vector2, toe:Vector2, angle:float) -> PackedVector2Array:
	var arm:float=(toe.x-heel.x)*.355
	var p:=PackedVector2Array()
	for i in 65:
		p.append(heel.bezier_interpolate(heel+Vector2.RIGHT*arm,toe-Vector2.from_angle(angle)*arm,toe,i/64.))
	return p

func can_reach(train) -> bool:
	if edge.is_empty(): return false
	for car:Dictionary in train.cars:
		if car.pos.distance_squared_to(tip)<2450.*2450.: return true
	return false

func occupied(train) -> bool:
	for s:Dictionary in train.tape:
		if s.edge_id!=edge: continue
		var rear:float=maxf(s.start_u,train.rear_bumper_u())
		var front:float=minf(s.end_u,train.front_bumper_u)
		if front>=rear and (rear-s.start_u if s.dir>0 else s.end_u-front)<=clearance:
			return true
	return false

func select(train) -> String:
	if not can_reach(train): return "已驶离机务段"
	if occupied(train): return "库岔锁闭 · 整列驶过道岔后再按 Y"
	choice=(choice+1)%3
	return "回库 · "+NAMES[choice]+"　低速倒入"

# Only the train follows the selected approach. The through road retains
# its immutable geometry for route planners, station assets and objectives.
func locate(sample:Dictionary, dir:int) -> void:
	var road:Dictionary=roads[choice-1]
	var s:float=sample.raw_s
	if s>=road.joint: return
	var chain:PackedFloat64Array=road.cum
	var pts:PackedVector2Array=road.pts
	var hi:=maxi(1,chain.bsearch(s))
	var t:=inverse_lerp(chain[hi-1],chain[hi],s)
	sample.pos=pts[hi-1].lerp(pts[hi],t)
	sample.angle=(pts[hi]-pts[hi-1]).angle() if dir>0 else (pts[hi-1]-pts[hi]).angle()

