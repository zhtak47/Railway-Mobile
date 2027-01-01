extends Node2D

const WEST := preload("res://view/battle/west_rail_marks.gd")
const Art := preload("res://view/battle/field_sites.gd")
const Span := preload("res://view/battle/bridge_span.gd")
const Solar := preload("res://view/battle/bridge_solar.gd")
const SUPPORT_GAP := {"e_mill": 16, "e_quarry": 19, "e_reed": 12, "e_wharf": 11}
var _ctrl: Node2D
var _solar := Solar.new()


func setup(ctrl: Node2D) -> void:
	_ctrl = ctrl
	z_index = 18
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if ctrl.sim.bundle.level.get("grand", false):
		var marks := WEST.new()
		add_child(marks)
		marks.setup(ctrl)
	var graph: SimTrackGraph = ctrl.sim.graph
	for bridge: Dictionary in ctrl.sim.bundle.level.terrain.bridges:
		var lo: float = bridge.s_range[0]
		var hi: float = bridge.s_range[1]
		var edge: String = bridge.edge_id
		# Match the 11-unit sampling used by BattleFX for deck impacts.
		var count := ceili((hi - lo) / 11.0)
		var line := PackedVector2Array()
		for i in count + 1:
			line.append(graph.sample_raw_edge(edge, lerpf(lo, hi, float(i)/count)).pos)
		var stride: int = SUPPORT_GAP.get(edge, 18)
		var span := Span.new(line, bridge.style, stride)
		add_child(span)
		if edge in ["e_mill", "e_reed", "e_wharf"]:
			var bank := Node2D.new()
			bank.draw.connect(_bank.bind(bank, span, edge, stride))
			span.bank = bank
			add_child(bank)


func _process(_dt: float) -> void:
	if _ctrl == null or _ctrl.in_garage: return
	var policy = _ctrl.effect_policy
	var cast := Solar.Lighting.sun(_ctrl.sim.day_hour(),policy)
	if not _solar.update(cast,policy != null and policy.materials): return
	for child in get_children():
		if child is Span:
			child.set_sun(cast,_solar.materials)


func _bank(c: Node2D, span: Span, edge: String, stride: int) -> void:
	for i in range(stride >> 1, span.line.size()-3, stride):
		var normal := span.normals[i]
		for side: int in [-1,1]:
			_landmark(c, edge, span.line[i], normal.orthogonal(), normal, floori(float(i)/stride), side)


func _landmark(c: Node2D, edge: String, p: Vector2, tangent: Vector2, normal: Vector2, marker: int, side: int) -> void:
	var n := normal * side
	var base := p + n * 34.0
	var brass := Color("#c2a282")
	var tar := Color("#302b21")
	match edge:
		"e_mill":
			if (marker + side + 2) % 3 != 0:
				return
			for k: int in [-1,1]:
				var foot := base + tangent * 28 * k
				_beam(c, foot, foot+n*28, Color("#594332"), 6.0)
				_beam(c, foot+n*23, base+tangent*51*k, Color("#786049"), 4.0)
			Art.paint(c, "logs", base+n*13, 59, Color("#ddcfb8"), tangent.angle(),_solar.sun)
			for k: int in [-1,1]:
				var a := base + tangent*(19*k)
				c.draw_line(a + n*2, a + n*26, tar, 2.3, true)
		"e_reed":
			var pile := base + n * (4.0 + marker % 3 * 3.5)
			_post(c, pile, 3.4, Color("#897757"))
			if (marker + side * 2) % 5 == 0 or (marker - side) % 5 == 0:
				return
			var root := pile + n * (7 + 2 * (marker % 5))
			var drift := cos(float(marker*5+side)) * 9.0
			var count := 12 + (marker * 7 + side + 2) % 13
			for i in count:
				var spread := i - count * 0.5
				var stem := root + tangent * (spread*2.8 + drift) + n * sin(i*2.17) * 5.0
				var tip := stem + n * (5.0 + (i*7 + marker*3) % 23) + tangent * (spread * 0.9 + 6.0 * sin(i*3.7) + drift)
				if _solar.sun.z < 0.0:
					c.draw_line(stem,tip+Vector2(3,5),Color("#172c246b"),3.0,true)
				elif _solar.sun.z > 0.0:
					c.draw_line(stem,tip+_solar.offset(3.2),_solar.shadow(.35),3.0,true)
				c.draw_line(stem, tip,Color("#585225"),2.7,true)
				c.draw_line(stem.lerp(tip,0.3), tip, Color("#c4ac61") if i%2 else Color("#837c42"), 1.4,true)
				if i%3 == 1:
					c.draw_line(stem.lerp(tip,0.72),tip,Color("#80552f"),2.8,true)
		"e_wharf":
			if (marker+side+2) % 3 != 0:
				_beam(c, base + n*7 - tangent*28, base + n*7 + tangent*28, Color("#8a7153"), 4.0)
				return
			var outer := base + n * 49.0
			var shadow := Vector2(5.0,8.0) if _solar.sun.z < 0.0 else _solar.offset(6.0)
			for i in 11:
				var start := base + tangent * (i-5) * 6.0
				var end := start + n * 47.0
				if _solar.sun.z != 0.0:
					c.draw_line(start+shadow,end+shadow,Color("#1c1c147a") if _solar.sun.z < 0.0 else _solar.shadow(.47),6.4,true)
				c.draw_line(start,end,tar,6.5,true)
				c.draw_line(start,end,Color("#82674c").lightened(0.08 * ((marker + i) % 3)),5.0,true)
			_beam(c,outer-tangent*35,outer+tangent*35, Color("#695539"), 5.0)
			for k in [-1,1]:
				var cleat: Vector2 = outer + tangent * 26*k
				_post(c,cleat,4.8,brass)
				_post(c,cleat - n*4,3.2,Color("#545652"))
			var middle := outer - n*20.0 + tangent * 7 * side
			if (marker+side) % 4 == 0:
				Art.paint(c, "crates", middle, 39, Color.WHITE, tangent.angle(),_solar.sun)
			elif marker % 2:
				for radius in [6,10]:
					c.draw_arc(middle,radius,0,TAU,24,tar,5.5,true)
					c.draw_arc(middle,radius,0,TAU,24,Color("#cab489"),2.8,true)
				c.draw_line(middle+tangent*10,outer+tangent*26,Color("#beb18e"),2.0,true)
			else:
				c.draw_polyline(PackedVector2Array([outer-tangent*26,middle,outer+tangent*26]),tar,3.6,true)
				c.draw_polyline(PackedVector2Array([outer-tangent*26,middle,outer+tangent*26]),brass,1.5,true)


func _beam(c: Node2D, a: Vector2, b: Vector2, color: Color, width: float) -> void:
	c.draw_line(a, b, Color("#211e19"), width + 3, true)
	c.draw_line(a, b, color, width, true)
	if _solar.materials:
		_solar.bevel(c,a,b,color,width)
	else:
		c.draw_line(a - Vector2.ONE, b - Vector2.ONE, color.lightened(0.36), 1.2, true)


func _post(c: Node2D, p: Vector2, r: float, tone: Color) -> void:
	if _solar.sun.z < 0.0:
		c.draw_circle(p + Vector2(2,3), r + 1, Color("#1d221982"))
	elif _solar.sun.z > 0.0:
		c.draw_line(p,p+_solar.offset(3.6),_solar.shadow(.5),2.0*r,true)
	c.draw_circle(p, r + 1, Color("#191814"))
	c.draw_circle(p - Vector2.ONE, r - 0.6, tone)
	if not _solar.materials:
		c.draw_arc(p - Vector2.ONE, r-1, PI, 1.5*PI, 8, tone.lightened(0.45), 1.5, true)
	elif _solar.sun.z > 0.0:
		var angle := _solar.light.angle()
		c.draw_arc(p - Vector2.ONE,r-1,angle-PI*.25,angle+PI*.25,8,tone.lightened(.45*_solar.sun.z),1.5,true)
