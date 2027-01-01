extends Node2D

# Local +Y points away from the nearest running rail. All dimensions stay in world units.
const Art := preload("res://view/battle/field_sites.gd")
const LOT := Rect2(-224,-119,448,238)
const PLANS := {
	"village": [
		["chapel",-131,7,134],["tiles",31,43,119],["cottage",157,34,105],
		["fence",45,98,119],["car",-10,-59,46],["crates",185,-53,41]],
	"orchard": [
		["farmhouse",-124,6,151],["hut",30,45,106],["sacks",-7,-21,49],
		["fence",149,-53,114],["fence",-151,87,113],["van",60,-55,69]],
	"timber": [
		["mill",-116,20,167],["logs",44,58,91],["logs",147,58,91],
		["crane",100,-31,125],["van",-118,-73,82],["ties",184,-44,44]],
	"freight": [
		["shed",-119,15,170],["stores",29,47,87],["crates",113,59,59],
		["crates",175,59,59],["truck",147,-42,84],["lift",13,-47,48],["fuel",-188,-69,42]],
	"workshop": [
		["roof",28,21,166],["water",-145,13,105],["cistern",165,33,91],
		["coal",-64,-59,65],["ties",89,-63,69],["junk",167,-61,57]],
	"relief": [
		["medic",19,22,108],["tent",-96,31,90],["tent",133,31,90],
		["truck",-118,-55,79],["net",150,-54,88],["crates",-26,-57,49],["fuel",-177,56,44]],
	"evacuated": [
		["shell",-117,24,145],["ruin",44,32,141],["brick",161,32,100],
		["looted",-75,-66,82],["scrap",89,-58,71],["pit",175,-51,58]],
	"salvage": [
		["wreck",-111,18,170],["junk",39,62,89],["scrap",146,32,111],
		["crane",29,-39,116],["ties",171,-61,68],["deadwood",-122,-74,90]],
	"relay": [
		["radio",-89,21,137],["cabin",101,27,130],["fuel",-181,-39,50],
		["van",96,-68,76],["crates",188,69,45],["fence",20,104,126]]
}
const WEST := ["orchard","village","timber","freight","workshop","relay","relief"]
const EAST := ["evacuated","workshop","salvage","relief","freight","relay","village"]
var plots: Array[Dictionary] = []


func setup(land: Node2D) -> void:
	if not land.level.get("grand",false):
		return
	var initial_reservations: int = land.reserved.size()
	var rng := RandomNumberGenerator.new()
	for edge: Dictionary in land.graph.edges.values():
		if edge.id.begins_with("e_yard") or edge.length<1300:
			continue
		rng.seed = hash(edge.id)+7163
		var count := maxi(1,roundi(edge.length/1870.0))
		var previous := ""
		for j in count:
			var s: float = edge.length*(j+rng.randf_range(0.4,0.6))/count
			var settled := false
			var sign_side := -1 if rng.randi()%2==0 else 1
			for offset in [0.0,-317.0,317.0]:
				var d: float = s+offset
				if d<408 or d>edge.length-408:
					continue
				var rail: Dictionary = land.graph.sample_raw_edge(edge.id,d)
				var side := sign_side
				for attempt in 2:
					var angle: float = rail.angle + (PI if side<0 else 0.0)
					var center: Vector2 = rail.pos + Vector2.DOWN.rotated(angle)*rng.randf_range(231,266)
					var tf := Transform2D(angle,center)
					var area: Rect2 = (tf*LOT).grow(80)
					if _fits(land,tf,area):
						var pool := WEST if center.x<land.bounds.x*0.45 else EAST
						var choice := rng.randi_range(0,pool.size()-1)
						if pool[choice]==previous:
							choice=(choice+1)%pool.size()
						previous=pool[choice]
						plots.append({"edge_id":edge.id,"s":d,"center":center,"kind":previous,"angle":angle,"area":area})
						land.reserved.append(area)
						_build(land,tf,previous,rng.randi())
						settled = true
						break
					side = -side
				if settled:
					break
	assert(land.reserved.size()==initial_reservations+plots.size())


func _fits(land: Node2D, tf: Transform2D, area: Rect2) -> bool:
	if not Rect2(Vector2.ZERO,land.bounds).encloses(area):
		return false
	for y in [area.position.y,tf.origin.y,area.end.y]:
		if not land._dry(Vector2(tf.origin.x,y),area.size.x/2):
			return false
	for other: Rect2 in land.reserved:
		if area.grow(72).intersects(other):
			return false
	for mark: Dictionary in land.level.landmarks:
		# Beyond the short crossing apron the highway continues north and south of the rails.
		if mark.kind=="crossing" and absf(mark.pos[0]-tf.origin.x)<area.size.x*0.5+435:
			return false
		if area.grow(395).has_point(Vector2(mark.pos[0],mark.pos[1])):
			return false
	# Cover the rotated lot and track shoulder with three overlapping discs, including on bends.
	for x in [-152,0,152]:
		if not land._clear(tf*Vector2(x,0),209):
			return false
	return true


func _build(land: Node2D, tf: Transform2D, kind: String, key: int) -> void:
	var side := 1 if key%2 else -1
	var industrial := kind in ["workshop","freight","timber","salvage"]
	if industrial:
		land._strip(3,land.APRON,[tf*Vector2(-224,0),tf*Vector2(224,0)],231)
		land._strip(4,land.PIER,[tf*Vector2(-191,-109),tf*Vector2(190,-109)],27)
	elif kind=="orchard":
		land._strip(2,land.FURROWS,[tf*Vector2(78*side,29),tf*Vector2(221*side,29)],152,Color("#c2a859"))
	land._strip(4,land.RUTS,[tf*Vector2(91*side,-49),tf*Vector2(-59*side,-51),
		tf*Vector2(-201*side,-66),tf*Vector2(-266*side,46)],55)
	var props: Array = []
	for item: Array in PLANS[kind]:
		if not land.building(item[0],tf*Vector2(item[1]*side,item[2]),item[3],tf.get_rotation()):
			props.append(item)
	land._part(6,_paint.bind(tf,kind,side,key,props),tf.origin)


func _paint(d: Node2D, tf: Transform2D, kind: String, side: int, key: int, props: Array) -> void:
	var angle := tf.get_rotation()
	var burnt := kind in ["evacuated","salvage"]
	for x in [-121,63,174]:
		var floor_art := ("ash" if burnt else "mud") if x<80 else "cracks"
		Art.paint(d,floor_art,tf*Vector2(x,17),163 if x<80 else 105,Color("#d2c7b6a4"),angle+x+key%15)
	if kind=="workshop":
		for x in [-138,142]:
			var line := PackedVector2Array([tf*Vector2(x*side,22),tf*Vector2(17*side,22)])
			d.draw_polyline(line,Color("#272319"),8,true)
			d.draw_polyline(line,Color("#a58f6a"),3,true)
	if kind=="relief":
		for i in range(-3,4):
			d.draw_line(tf*Vector2(i*25,-95),tf*Vector2(i*25+14,-95),Color("#f2dbab99"),2)
	for item: Array in props:
		var p := tf*Vector2(item[1]*side,item[2])
		var tint := Color("#e6daca") if burnt else Color.WHITE
		var rotation := angle
		if item[0] in ["car","van","truck","lift","crane"] and side<0:
			rotation+=PI
		Art.paint(d,item[0],p,item[3],tint,rotation,d.get_parent().solar)
