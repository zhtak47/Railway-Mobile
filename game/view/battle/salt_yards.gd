extends Node2D

# 第二关七大作业场区（A/B/C/D/E/F/H）的独立静态层。
# 只用工程里首关自有的 field 图集与矢量笔法；站台、吊机轨道、检测沟、给水管、
# A 继电器以及全部正线/道岔/站界牌仍由 salt_wayside / salt_field 保留并绘制在上层。
# 本层挂在 salt_wayside 之下（相对 z=-1），因此永远低于站台和正线，只高于 apron 底纹。
# 每站一个 Node2D，由 draw 信号一次性产出并缓存；_process 只做 7 次矩形相交判断，
# 只有可见性改变时才重绘，动效层按 10 Hz 刷新少量光点。

const Sites := preload("res://view/battle/field_sites.gd")
const Kit := preload("res://view/battle/field_kit.gd")
const Crew := preload("res://view/battle/field_crew.gd")
const SHEET := preload("res://assets/field/field_yard.png")
const CUT := [
	[14, 111, 284, 138], [328, 116, 286, 132], [648, 106, 263, 149], [950, 105, 293, 150],
	[17, 354, 282, 250], [325, 349, 294, 259], [639, 374, 283, 211], [951, 362, 293, 235],
	[25, 650, 265, 272], [311, 663, 322, 239], [636, 659, 301, 250], [949, 661, 298, 249],
	[4, 1005, 306, 195], [316, 1002, 305, 206], [669, 964, 227, 253], [943, 987, 307, 229]]
const HUBS := ["A", "B", "C", "D", "E", "F", "H"]
const PAD := 180.0
const INK := Color("#16150f")
const OCHRE := Color("#e9c874a0")
const PALE := Color("#efe2bdaa")
const RUST := Color("#7a4f33")
const A_RELAY := Vector2(-21,-373)
const A_RELAY_WIDTH := 218.0
const A_WELD := Vector2(168,347)

var buildings := {}
var _sun := preload("res://view/battle/light_geometry.gd").ORIGINAL
var _p := {}
var _cells := {}
var _rect := {}
var _life: Node2D
var _shown := {}
var _view := Rect2()
var _clock := 0.0
var _tick := -1
var _live := 0
var _ready_view := false


func setup(anchors: Dictionary, _stock: SpriteAtlasCache) -> void:
	_p = anchors
	z_index = -1
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	for id: String in HUBS:
		var a: Vector2 = anchors[id]
		var cell := Node2D.new()
		# Bake each yard about its own origin. Tiny paint marks must not be
		# triangulated at world positions tens of thousands of units away.
		cell.position = a
		cell.name = "Yard" + id
		cell.z_index = 0
		cell.visible = false
		cell.draw.connect(_paint_cell.bind(cell, id))
		add_child(cell)
		_cells[id] = cell
		_shown[id] = false
		match id:
			"F":
				_rect[id] = Rect2(a + Vector2(-1180, -560), Vector2(2160, 1060))
			"H":
				# 西侧道口需早于电杆、灌木与岩石的散布，预留双向车宽。
				get_parent().reserve(a+Vector2(-1065,-15),Vector2(860,1218))
				_rect[id] = Rect2(a + Vector2(-1600, -1050), Vector2(2470, 2130))
			_:
				_rect[id] = Rect2(a + Vector2(-1970, -1880), Vector2(3940, 3760))
	_life = Node2D.new()
	_life.name = "YardLife"
	_life.z_index = 0
	_life.visible = false
	_life.draw.connect(_paint_life.bind(_life))
	add_child(_life)


func _process(_delta: float) -> void:
	if _life == null or not is_visible_in_tree():
		return
	# Station lights, welding and working gear share the mission pause clock.
	_clock = get_parent().surface.world.sim_time
	if _sun != get_parent().sun:
		_sun = get_parent().sun
		_life.queue_redraw()
		for cell in _cells.values():
			if cell.visible: cell.queue_redraw()
	var xf := get_global_transform_with_canvas().affine_inverse()
	var vp := get_viewport_rect()
	var a: Vector2 = xf * vp.position
	var b: Vector2 = xf * vp.end
	var view := Rect2(a, b - a).abs().grow(PAD)
	if not _ready_view or view != _view:
		_view = view
		_ready_view = true
		var live := 0
		for id: String in HUBS:
			var on: bool = _rect[id].intersects(_view)
			if on:
				live += 1
			if _shown[id] != on:
				_shown[id] = on
				_cells[id].visible = on
				if on:_cells[id].queue_redraw()
				_life.queue_redraw()
		_live = live
		_life.visible = live > 0
	if _live > 0:
		var tick := int(_clock * 10.0)
		if tick != _tick:
			_tick = tick
			_life.queue_redraw()


# ---------------------------------------------------------------------------
# 图集与笔刷
# ---------------------------------------------------------------------------

func _tex(c: CanvasItem, kind: String, pos: Vector2, w: float, tint := Color.WHITE, angle := 0.0) -> void:
	if kind in Sites.Lighting.SOLID:
		var centre := (c as Node2D).position+pos
		buildings[centre] = Sites.wall(kind,centre,w,angle)
	Sites.paint(c, kind, pos, w, tint, angle,_sun)


func _yc(c: CanvasItem, kind: int, pos: Vector2, w: float, angle := 0.0, tint := Color("#efecdf")) -> void:
	var cell: Array = CUT[kind]
	var clip := Rect2(cell[0], cell[1], cell[2], cell[3])
	var size: Vector2 = clip.size * (w / clip.size.x)
	var step := Vector2(1.2,1.8) if _sun.z<0. else Vector2(_sun.x,_sun.y)*2.3
	for i in 3:
		c.draw_set_transform(pos + step * float(i + 1), angle)
		c.draw_texture_rect_region(SHEET, Rect2(-size * 0.5, size), clip, Color("#13150d3c") if _sun.z<0. else Color(.06,.08,.11,.23*_sun.z))
	c.draw_set_transform(pos, angle)
	c.draw_texture_rect_region(SHEET, Rect2(-size * 0.5, size), clip, tint)
	c.draw_set_transform(Vector2.ZERO)


func _area(c: CanvasItem, x: float, y: float, w: float, h: float, col: Color) -> void:
	c.draw_rect(Rect2(x, y, w, h), col)


func _spot(c: CanvasItem, pos: Vector2, rx: float, ry: float, col: Color, rot := 0.0) -> void:
	c.draw_set_transform(pos, rot, Vector2(rx, ry))
	c.draw_circle(Vector2.ZERO, 1.0, col)
	c.draw_set_transform(Vector2.ZERO)


func _offset(pts, dist: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n: int = pts.size()
	for i in n:
		var qa: Vector2 = pts[maxi(i - 1, 0)]
		var qb: Vector2 = pts[mini(i + 1, n - 1)]
		var dir := (qb - qa).normalized()
		out.append((pts[i] as Vector2) + dir.orthogonal() * dist)
	return out


func _bar(c: CanvasItem, center: Vector2, along: Vector2, across: Vector2, hl: float, hw: float, col: Color) -> void:
	c.draw_colored_polygon(PackedVector2Array([
		center - along * hl - across * hw, center + along * hl - across * hw,
		center + along * hl + across * hw, center - along * hl + across * hw]), col)


func _zebra(c: CanvasItem, center: Vector2, across: Vector2, n: int, bar_len: float, bar_w: float, pitch: float, col: Color) -> void:
	var along := across.orthogonal()
	for i in n:
		var off := (float(i) - float(n - 1) * 0.5) * pitch
		_bar(c, center + across * off, along, across, bar_len * 0.5, bar_w * 0.5, col)


func _hazard(c: CanvasItem, r: Rect2, col_a: Color, col_b: Color, band := 13.0) -> void:
	c.draw_rect(r, col_a)
	var h := r.size.y
	var step := band * 2.0
	var x := r.position.x - h
	while x < r.end.x:
		var b0 := maxf(x, r.position.x)
		var b1 := minf(x + band, r.end.x)
		var t0 := maxf(x + h, r.position.x)
		var t1 := minf(x + h + band, r.end.x)
		if b1 > b0 and t1 > t0:
			c.draw_colored_polygon(PackedVector2Array([Vector2(b0, r.end.y), Vector2(b1, r.end.y),
				Vector2(t1, r.position.y), Vector2(t0, r.position.y)]), col_b)
		x += step


func _pave(c: CanvasItem, r: Rect2, col: Color) -> void:
	c.draw_rect(r, col)
	c.draw_rect(r, Color(col, col.a * 0.4), false, 1.5)


func _pave_grid(c: CanvasItem, r: Rect2, cell: float, col: Color) -> void:
	var x := r.position.x + cell
	while x < r.end.x:
		c.draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), col, 1.4, true)
		x += cell
	var y := r.position.y + cell
	while y < r.end.y:
		c.draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), col, 1.4, true)
		y += cell


func _slab(c: CanvasItem, r: Rect2, col: Color) -> void:
	c.draw_rect(Rect2(r.position + Vector2(3.0, 4.0), r.size), Color("#15140f42"))
	c.draw_rect(r, col)
	c.draw_rect(r, Color("#1e1c17a8"), false, 1.6)
	c.draw_line(r.position + Vector2(1.0, 1.0), Vector2(r.end.x - 1.0, r.position.y + 1.0), Color("#e5dcc04e"), 1.0, true)


func _road(c: CanvasItem, pts: Array, width: float) -> void:
	var line := PackedVector2Array(pts)
	c.draw_polyline(line, Color("#422e1c46"), width + 8.0, true)
	c.draw_polyline(line, Color("#987b504b"), width, true)
	c.draw_polyline(line, Color("#71685472"), maxf(4.0, width - 9.0), true)
	for side in [-1.0, 1.0]:
		c.draw_polyline(_offset(pts, side * width * 0.235), Color("#302d2350"), maxf(2.6, width * 0.085), true)
	c.draw_polyline(_offset(pts, -width * 0.40), Color("#6d675350"), 1.6, true)
	c.draw_polyline(_offset(pts, width * 0.40), Color("#6d675340"), 1.6, true)


func _dash(c: CanvasItem, a: Vector2, b: Vector2, col: Color, w := 2.6, dash := 16.0) -> void:
	c.draw_dashed_line(a, b, col, w, dash, true, true)

func _road_dash(c: CanvasItem, a: Vector2, b: Vector2, col := Color("#d9c17f70")) -> void:
	c.draw_dashed_line(a, b, col, 2.4, 14.0, true, true)


func _gravel(c: CanvasItem, r: Rect2, n: int, seed_v: int) -> void:
	var rr := RandomNumberGenerator.new()
	rr.seed = seed_v
	for i in n:
		var q := Vector2(rr.randf_range(r.position.x, r.end.x), rr.randf_range(r.position.y, r.end.y))
		var s := rr.randf_range(0.8, 2.4)
		var al := rr.randf_range(0.10, 0.30)
		if i % 4 == 0:
			c.draw_circle(q, s, Color(0.70, 0.64, 0.48, al * 0.8))
		elif i % 5 == 0:
			c.draw_line(q, q + Vector2(rr.randf_range(3.0, 8.0), rr.randf_range(-1.5, 0.8)), Color(0.16, 0.14, 0.10, al), 1.3, true)
		else:
			c.draw_circle(q, s, Color(0.14, 0.12, 0.09, al))


func _fence(c: CanvasItem, a: Vector2, b: Vector2, col := Color("#2a2a24")) -> void:
	var cast := Vector2(4.5, 6.0) if _sun.z<0. else Vector2(_sun.x,_sun.y)*6.
	var light := 1. if _sun.z<0. else _sun.z
	c.draw_line(a + cast, b + cast, Color("#15160f55")*Color(1,1,1,light), 3.4, true)
	c.draw_line(a, b, col, 3.4, true)
	c.draw_line(a - Vector2(0.8, 0.8), b - Vector2(0.8, 0.8), Color("#9c957f"), 1.1, true)
	var n := maxi(1, int(a.distance_to(b) / 24.0))
	for i in range(n + 1):
		var q := a.lerp(b, float(i) / float(n))
		c.draw_line(q, q + cast, Color("#1a191470")*Color(1,1,1,light), 2.6, true)
		c.draw_rect(Rect2(q - Vector2(3.2, 3.2), Vector2(6.4, 6.4)), Color("#26251f"))
		c.draw_rect(Rect2(q - Vector2(2.2, 2.2), Vector2(4.4, 4.4)), Color("#a7a28b"))


func _low_wall(c: CanvasItem, a: Vector2, b: Vector2, w := 10.0) -> void:
	var shift := Vector2(3.,4.) if _sun.z<0. else Vector2(_sun.x,_sun.y)*5.
	c.draw_line(a+shift,b+shift,Color("#15140f60") if _sun.z<0. else Color(.08,.08,.07,.38*_sun.z),w+3.,true)
	c.draw_line(a, b, Color("#77715f"), w, true)
	c.draw_line(a - Vector2(0.0, w * 0.28), b - Vector2(0.0, w * 0.28), Color("#b1a98d"), 1.4, true)
	c.draw_line(a + Vector2(0.0, w * 0.34), b + Vector2(0.0, w * 0.34), Color("#39352c"), 1.8, true)


func _pipe(c: CanvasItem, pts: Array, w := 11.0, tint := Color("#5c8d92")) -> void:
	var line := PackedVector2Array(pts)
	c.draw_polyline(line, Color("#191713"), w + 4.0, true)
	c.draw_polyline(line, tint.darkened(0.25), w, true)
	c.draw_polyline(_offset(pts, -w * 0.20), tint.lightened(0.28), maxf(1.2, w * 0.15), true)


func _grating_line(c: CanvasItem, a: Vector2, b: Vector2) -> void:
	var d := a.distance_to(b)
	var dir := (b - a).normalized()
	var n := int(d / 34.0)
	for i in range(n + 1):
		var q := a + dir * (float(i) * 34.0)
		c.draw_rect(Rect2(q - Vector2(13.0, 8.0), Vector2(26.0, 16.0)), Color("#211f1a"))
		c.draw_rect(Rect2(q - Vector2(12.0, 7.0), Vector2(24.0, 14.0)), Color("#555244"))
		for j in 5:
			c.draw_line(q + Vector2(-10.0 + float(j) * 5.0, -6.0), q + Vector2(-10.0 + float(j) * 5.0, 6.0), Color("#29261f"), 1.6)


func _stencil(c: CanvasItem, pos: Vector2, code: String, sub := "", col := Color("#f0dcabae"), center := false) -> void:
	var f := Kit.font(true)
	var fs := 22
	var tw := f.get_string_size(code, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var sw := 0.0
	if sub != "":
		sw = f.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	var w := maxf(maxf(tw, sw) + 24.0, 86.0)
	var h := 30.0 if sub == "" else 44.0
	var r := Rect2(pos - Vector2(w * 0.5, h * 0.5) if center else pos, Vector2(w, h))
	c.draw_rect(r, Color("#38352636"))
	c.draw_rect(r.grow(-0.5), Color(col, 0.36), false, 1.6)
	c.draw_string(f, r.position + Vector2(9.0, 21.0), code, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
	if sub != "":
		c.draw_string(Kit.font(false), r.position + Vector2(9.0, 37.0), sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(col, 0.86))
	for i in 5:
		var q := Vector2(r.end.x - 15.0 + float(i) * 1.8, r.position.y + 7.0 + float(i) * 5.0)
		c.draw_line(q, q + Vector2(9.0, -3.0), Color(col, 0.30), 1.6, true)


func _zones(c: CanvasItem, r: Rect2, col: Color, corner := 24.0) -> void:
	for q: Vector2 in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
		var dx := 1.0 if q.x == r.position.x else -1.0
		var dy := 1.0 if q.y == r.position.y else -1.0
		c.draw_polyline(PackedVector2Array([q + Vector2(corner * dx, 0.0), q, q + Vector2(0.0, corner * dy)]), col, 2.6, true)
	for i in 4:
		var q2 := Vector2(r.position.x + 12.0 + float(i) * 9.0, r.end.y)
		c.draw_line(q2, q2 + Vector2(5.0, -8.0), col, 3.2, true)


# Internal roads are for plant traffic. Corners are rounded so the
# paired tyre marks follow one continuous turn right into the bay.
func _lane(c: CanvasItem, control: Array, width := 60.0, dirt := false) -> void:
	var points := PackedVector2Array([control.front()])
	for i in range(1, control.size()-1):
		var q: Vector2 = control[i]
		var back: Vector2 = control[i-1]-q
		var ahead: Vector2 = control[i+1]-q
		var reach := minf(width*1.4, minf(back.length(),ahead.length())*0.49)
		var start := q+back.normalized()*reach
		var finish := q+ahead.normalized()*reach
		for j in 9:
			var t := j/8.0
			points.append(start.lerp(q,t).lerp(q.lerp(finish,t),t))
	points.append(control.back())
	c.draw_polyline(points,Color("#54412c49") if dirt else Color("#3a342869"),width+5,true)
	c.draw_polyline(points,Color("#baa27d5b") if dirt else Color("#6a6151a0"),width,true)
	for side in [-1,1]:
		c.draw_polyline(_offset(points,side*width*.45),Color("#eed5ac44") if dirt else Color("#d9c59855"),2.0,true)
		c.draw_polyline(_offset(points,side*width*.21),Color("#2a241e4e"),width*.13,true)
		c.draw_polyline(_offset(points,side*width*.21),Color("#9c876931"),width*.062,true)


# 门外接底图里的道路、码头和工厂。最后一段车辙融入既有砂土路面。
func _ruts(c: CanvasItem, gate: Vector2, outward: Vector2, length: float, width := 78.0) -> void:
	var normal := outward.orthogonal()
	for i in 10:
		var t := i*.1
		var q := gate+outward*length*t
		var end := q+outward*(length*.1+1.0)
		c.draw_line(q,end,Color(.52,.43,.32,.36*(1-t)),width,true)
		for side in [-1,1]:
			var off: Vector2 = normal*(side*width*.21)
			c.draw_line(q+off, end+off,Color(.17,.14,.11,.29*(1-t)),width*.12,true)


func _entry(c: CanvasItem, gate: Vector2, outward: Vector2) -> void:
	var normal := outward.orthogonal()
	for side in [-1,1]:
		var foot: Vector2 = gate+normal*(side*40)
		c.draw_rect(Rect2(foot-Vector2(6,4),Vector2(17,17)),Color("#211b1688"))
		c.draw_rect(Rect2(foot-Vector2(7,7),Vector2(14,14)),INK)
		c.draw_rect(Rect2(foot-Vector2(5,5),Vector2(10,10)),Color("#bdae88"))
		c.draw_line(foot,foot-outward*54,INK,6,true)
		c.draw_dashed_line(foot,foot-outward*54,Color("#d6a54b"),4,7,true,true)
	_bar(c,gate-outward*24,normal,outward,30,2,PALE)


# 厂外使用低对比的碎石路，宽度留双向交会。厂房和码头前设倒车位。
func _access(c: CanvasItem, path: Array) -> void:
	_lane(c,path,78,true)


func _turnout(c: CanvasItem, tip: Vector2, side: int, cargo: String) -> void:
	var pad := Rect2(tip-Vector2(101,48),Vector2(202,96))
	_pave(c,pad,Color("#6c614e60"))
	_zones(c,pad,Color("#ead29e73"))
	_dock(c,tip+Vector2(0,60*side),176,-side)
	_tex(c,cargo,tip+Vector2(29,60*side),58)


func _dock(c: CanvasItem, center: Vector2, width: float, side: int) -> void:
	var r := Rect2(center-Vector2(width*.5,24), Vector2(width,48))
	_slab(c,r,Color("#8a7e68"))
	_hazard(c,Rect2(r.position.x,center.y+side*20-3,width,6),INK,Color("#cda351"),10)
	for dx in [-.4,-.21,.21,.4]:
		c.draw_rect(Rect2(center+Vector2(width*dx-6,side*24-4),Vector2(12,8)),INK)


func _lamp(c: CanvasItem, pos: Vector2, dir := Vector2(0.8, 1.0), warm := true, power := 1.0) -> void:
	_spot(c, pos + dir * 84.0, 158.0, 54.0, Color(1.0, 0.90, 0.62, 0.030 * power), dir.angle())
	_spot(c, pos + dir * 46.0, 86.0, 36.0, Color(1.0, 0.90, 0.62, 0.040 * power), dir.angle())
	if _sun.z<0.:
		c.draw_line(pos + Vector2(4.0, 6.0), pos + dir.normalized() * 62.0, Color("#16140f66"), 7.0, true)
	else:
		Sites.Lighting.pole(c,pos,dir.normalized()*52.,Color("#16140f66"),7.,_sun)
	c.draw_circle(pos + Vector2(2.0, 3.0), 13.0, Color("#16140f70"))
	c.draw_circle(pos, 11.5, Color("#24231e"))
	c.draw_circle(pos, 9.5, Color("#4b483e"))
	c.draw_arc(pos, 7.0, 0.2, 2.6, 12, Color("#8d8975"), 2.0, true)
	c.draw_set_transform(pos, 0.78)
	c.draw_rect(Rect2(-15.0, -7.0, 30.0, 14.0), INK)
	c.draw_rect(Rect2(-14.0, -6.0, 28.0, 12.0), Color("#6a685a"))
	for i in 4:
		var q := Vector2(-10.5 + float(i) * 7.0, 0.0)
		c.draw_circle(q, 3.3, INK)
		c.draw_circle(q, 2.5, Color("#ffe4a3") if warm else Color("#d9f3ea"))
		c.draw_circle(q + Vector2(-0.7, -0.7), 1.1, Color("#fffbe6"))
	c.draw_set_transform(Vector2.ZERO)


func _cone(c: CanvasItem, pos: Vector2) -> void:
	# Triangulate the tiny reflective stripe in local coordinates. At the
	# mountain gate the map coordinates are already past 58,000.
	c.draw_set_transform(pos)
	c.draw_circle(Vector2(2.5,3.5),7,Color("#16140f55"))
	c.draw_colored_polygon(PackedVector2Array([Vector2(0,-9),Vector2(6,6),Vector2(-6,6)]),Color("#c9522d"))
	c.draw_rect(Rect2(-2.7,-2,5.4,4),Color("#ece3c8"))
	c.draw_set_transform(Vector2.ZERO)


func _sandbox(c: CanvasItem, pos: Vector2, w := 52.0) -> void:
	c.draw_rect(Rect2(pos.x - w * 0.5 + 3.0, pos.y - 20.0 + 4.0, w, 40.0), Color("#15130f66"))
	c.draw_rect(Rect2(pos.x - w * 0.5, pos.y - 20.0, w, 40.0), Color("#181510"))
	c.draw_rect(Rect2(pos.x - w * 0.5 + 2.0, pos.y - 18.0, w - 4.0, 36.0), Color("#7b5a36"))
	c.draw_rect(Rect2(pos.x - w * 0.5 + 6.0, pos.y - 14.0, w - 12.0, 28.0), Color("#c2a25f"))
	for i in 10:
		c.draw_circle(Vector2(pos.x - w * 0.3 + float((i * 23) % int(w - 16)), pos.y - 10.0 + float((i * 17) % 20)), 1.2, Color("#8d6f3f"))
	c.draw_rect(Rect2(pos.x - w * 0.5, pos.y - 20.0, w, 40.0), Color("#2a2118"), false, 2.0)


func _bench(c: CanvasItem, pos: Vector2, angle := 0.0) -> void:
	c.draw_set_transform(pos, angle)
	c.draw_rect(Rect2(-22.0, -5.0, 44.0, 10.0), Color("#1b1814"))
	c.draw_rect(Rect2(-21.0, -4.0, 42.0, 8.0), Color("#7a6a4d"))
	c.draw_line(Vector2(-21.0, -2.0), Vector2(21.0, -2.0), Color("#b7a47e"), 1.4, true)
	c.draw_line(Vector2(-21.0, 1.0), Vector2(21.0, 1.0), Color("#4a3d2b"), 1.4, true)
	for x in [-18.0, 18.0]:
		c.draw_rect(Rect2(x - 2.0, -6.0, 4.0, 12.0), Color("#22201b"))
	c.draw_set_transform(Vector2.ZERO)


func _stall(c: CanvasItem, pos: Vector2, w: float, angle := 0.0, a := Color("#8a4a33"), b := Color("#d8cba4")) -> void:
	c.draw_set_transform(pos, angle)
	c.draw_rect(Rect2(-w * 0.5 + 4.0, -w * 0.28 + 6.0, w, w * 0.56), Color("#16141055"))
	for i in 6:
		c.draw_rect(Rect2(-w * 0.5 + float(i) * w / 6.0, -w * 0.28, w / 6.0, w * 0.56), a if i % 2 == 0 else b)
	c.draw_rect(Rect2(-w * 0.5, -w * 0.28, w, w * 0.56), Color("#201d18a8"), false, 1.5)
	c.draw_line(Vector2(-w * 0.5 + 3.0, w * 0.31), Vector2(w * 0.5 - 2.0, w * 0.31), Color("#17150f80"), 2.0, true)
	c.draw_rect(Rect2(-w * 0.28, -w * 0.12, w * 0.2, w * 0.24), Color("#7a5a3a"))
	c.draw_rect(Rect2(w * 0.05, -w * 0.1, w * 0.18, w * 0.22), Color("#5c6a49"))
	c.draw_set_transform(Vector2.ZERO)


func _hurdle(c: CanvasItem, pos: Vector2, angle := 0.0) -> void:
	c.draw_set_transform(pos, angle)
	c.draw_line(Vector2(-18.0, 4.0), Vector2(22.0, 8.0), Color("#15130f55"), 4.0, true)
	c.draw_line(Vector2(-16.0, 0.0), Vector2(16.0, 0.0), Color("#c5b38d"), 3.2, true)
	c.draw_line(Vector2(-16.0, -1.2), Vector2(16.0, -1.2), Color("#f1e5c2"), 1.2, true)
	for x in [-15.0, 15.0]:
		c.draw_line(Vector2(x, -6.0), Vector2(x + 3.0, 7.0), Color("#2b261e"), 3.0, true)
	c.draw_set_transform(Vector2.ZERO)


func _beam_stack(c: CanvasItem, pos: Vector2, w: float) -> void:
	c.draw_set_transform(pos, 0.0)
	for i in 4:
		var y := -15.0 + float(i) * 9.0
		c.draw_line(Vector2(-w * 0.5 + 4.0, y + 3.5), Vector2(w * 0.5 + 4.0, y + 3.5), Color("#14130f66"), 6.5, true)
		c.draw_line(Vector2(-w * 0.5, y), Vector2(w * 0.5, y), Color("#2c241b"), 6.6, true)
		c.draw_line(Vector2(-w * 0.5 + 2.0, y - 1.6), Vector2(w * 0.5 - 2.0, y - 1.6), Color("#7c6c54"), 1.8, true)
		c.draw_line(Vector2(-w * 0.5 + 2.0, y + 2.0), Vector2(w * 0.5 - 2.0, y + 2.0), Color("#4c3f31"), 1.2, true)
	c.draw_set_transform(Vector2.ZERO)


func _tie_pile(c: CanvasItem, pos: Vector2) -> void:
	c.draw_set_transform(pos, 0.0)
	c.draw_rect(Rect2(-74.0, -25.0, 152.0, 58.0), Color("#15130f44"))
	for i in 5:
		var y := -20.0 + float(i) * 9.0
		c.draw_line(Vector2(-70.0, y + 4.0), Vector2(70.0, y + 4.0), Color("#14130f80"), 7.0, true)
		c.draw_line(Vector2(-70.0, y), Vector2(70.0, y), Color("#4a3323"), 7.4, true)
		c.draw_line(Vector2(-68.0, y - 2.2), Vector2(68.0, y - 2.2), Color("#9a7650"), 1.8, true)
		for x in [-40.0, 40.0]:
			c.draw_line(Vector2(x, y - 3.6), Vector2(x, y + 3.6), Color("#26221b"), 3.2, true)
	c.draw_set_transform(Vector2.ZERO)


func _pool(c: CanvasItem, pos: Vector2, rx: float) -> void:
	c.draw_set_transform(pos + Vector2(4.0, 6.0), 0.0, Vector2(1.0, 0.62))
	c.draw_circle(Vector2.ZERO, rx + 6.0, Color("#16140f70"))
	c.draw_set_transform(pos, 0.0, Vector2(1.0, 0.62))
	c.draw_circle(Vector2.ZERO, rx, Color("#263434"))
	c.draw_arc(Vector2.ZERO, rx, 0.0, TAU, 40, Color("#6b6656"), 2.2, true)
	c.draw_arc(Vector2.ZERO, rx - 3.0, 0.2, PI * 0.9, 20, Color("#9fb0a670"), 1.6, true)
	c.draw_circle(Vector2(-rx * 0.3, -rx * 0.1), rx * 0.42, Color("#405b5955"))
	c.draw_circle(Vector2(rx * 0.2, rx * 0.25), rx * 0.24, Color("#7c8c8255"))
	c.draw_circle(Vector2(-rx * 0.4, rx * 0.22), rx * 0.16, Color("#b7a15a30"))
	c.draw_set_transform(Vector2.ZERO)


func _med_sign(c: CanvasItem, pos: Vector2) -> void:
	if _sun.z<0.:
		c.draw_line(pos, pos + Vector2(5.0, 7.0), Color("#16140f66"), 5.0, true)
	else:
		Sites.Lighting.pole(c,pos,Vector2(5,7),Color("#16140f66"),5.,_sun)
	c.draw_rect(Rect2(pos.x - 13.0, pos.y - 13.0, 26.0, 26.0), INK)
	c.draw_rect(Rect2(pos.x - 11.0, pos.y - 11.0, 22.0, 22.0), Color("#e8e2cd"))
	c.draw_rect(Rect2(pos.x - 3.0, pos.y - 8.0, 6.0, 16.0), Color("#3d7a52"))
	c.draw_rect(Rect2(pos.x - 8.0, pos.y - 3.0, 16.0, 6.0), Color("#3d7a52"))


func _warn_sign(c: CanvasItem, pos: Vector2, col := Color("#c9a23a")) -> void:
	if _sun.z<0.:
		c.draw_line(pos, pos + Vector2(5.0, 8.0), Color("#16140f66"), 5.0, true)
	else:
		Sites.Lighting.pole(c,pos,Vector2(5,8),Color("#16140f66"),5.,_sun)
	c.draw_rect(Rect2(pos.x - 12.0, pos.y - 12.0, 24.0, 24.0), INK)
	c.draw_set_transform(pos, PI * 0.25)
	c.draw_rect(Rect2(-8.0, -8.0, 16.0, 16.0), col)
	c.draw_set_transform(Vector2.ZERO)
	c.draw_rect(Rect2(pos.x - 1.6, pos.y - 6.0, 3.2, 8.0), INK)
	c.draw_circle(pos + Vector2(0.0, 4.6), 1.8, INK)


func _switch_stand(c: CanvasItem, pos: Vector2) -> void:
	if _sun.z<0.:
		c.draw_line(pos + Vector2(3.0, 5.0), pos + Vector2(20.0, 30.0), Color("#16140f55"), 5.0, true)
	else:
		Sites.Lighting.pole(c,pos,Vector2(20,30),Color("#16140f55"),5.,_sun)
	c.draw_line(pos + Vector2(-16.0, 5.0), pos + Vector2(16.0, 3.0), Color("#1d1b16"), 4.2, true)
	c.draw_line(pos + Vector2(-16.0, 4.4), pos + Vector2(16.0, 2.4), Color("#9a9380"), 1.4, true)
	c.draw_circle(pos, 8.0, Color("#25231c"))
	c.draw_circle(pos, 5.6, Color("#c9a23a"))
	c.draw_circle(pos, 2.4, Color("#1a1813"))
	c.draw_arc(pos, 6.4, 3.4, 5.4, 8, Color("#f5e6b6"), 1.2, true)


func _person(c: CanvasItem, pos: Vector2, angle: float, coat: Color, cap: Color, stride := 0.35, pose := 0) -> void:
	if _sun.z<0.:
		c.draw_line(pos + Vector2(0.0, 1.0), pos + Vector2(7.0, 8.0), Color("#17191858"), 7.0, true)
		c.draw_circle(pos + Vector2(8.5, 8.0), 3.2, Color("#17191848"))
	else:
		Sites.Lighting.person(c,pos,_sun,7.)
	c.draw_set_transform(pos, angle)
	for side in [-1.0, 1.0]:
		var foot := Vector2(4.2 * stride * side, side * 2.7)
		c.draw_line(foot - Vector2(3.0, 0.0), foot + Vector2(2.8, 0.0), Color("#181c1c"), 3.4, true)
		c.draw_line(foot - Vector2(2.0, 0.0), foot + Vector2(2.0, 0.0), Color("#4c463a"), 2.2, true)
		var shoulder := Vector2(0.0, 5.0 * side)
		var hand := Vector2(3.0 - 4.4 * stride * side, side * 6.3)
		if pose == 1 and side > 0.0:
			hand = Vector2(9.0, 4.5)
		elif pose == 2 and side > 0.0:
			hand = Vector2(7.5, 4.5)
		c.draw_line(shoulder, hand, Color("#162021"), 3.6, true)
		c.draw_line(shoulder, hand, coat, 2.4, true)
		c.draw_circle(hand, 1.5, Color("#caa977"))
	c.draw_line(Vector2(0.0, -5.0), Vector2(0.0, 5.0), Color("#162021"), 7.6, true)
	c.draw_line(Vector2(0.0, -4.6), Vector2(0.0, 4.6), coat, 5.8, true)
	c.draw_line(Vector2(-2.0, -4.2), Vector2(-2.0, 4.2), coat.darkened(0.35), 1.6, true)
	if coat == Crew.VEST:
		for side in [-1.0, 1.0]:
			c.draw_line(Vector2(-2.4, side * 3.8), Vector2(2.0, side * 3.8), Color("#efe6c9"), 1.1, true)
	c.draw_circle(Vector2(0.6, 0.0), 3.9, Color("#162021"))
	c.draw_circle(Vector2(0.6, 0.0), 3.1, cap.darkened(0.22))
	c.draw_circle(Vector2(-0.2, -0.6), 2.2, cap)
	c.draw_circle(Vector2(-0.9, -1.1), 1.0, cap.lightened(0.28))
	c.draw_set_transform(Vector2.ZERO)


# ---------------------------------------------------------------------------
# 每站静态绘制
# ---------------------------------------------------------------------------

func _paint_cell(cell: Node2D, id: String) -> void:
	match id:
		"A": _yard_a(cell)
		"B": _yard_b(cell, Vector2.ZERO, 0.0)
		"C": _yard_c(cell, Vector2.ZERO, 0.0)
		"D": _yard_d(cell, Vector2.ZERO, 0.0)
		"E": _yard_e(cell, Vector2.ZERO, 0.0)
		"F": _yard_f(cell, Vector2.ZERO, 0.0)
		"H": _yard_h(cell, Vector2.ZERO, 0.0)


# A 海津机务段。西侧绕过三道车挡，北通工厂，南通码头。东端只留道岔。
func _yard_a(c: CanvasItem) -> void:
	_access(c,[Vector2(-900,-619),Vector2(-900,-1046),Vector2(770,-1046),Vector2(770,-1266)])
	_turnout(c,Vector2(770,-1266),-1,"crates")
	_ruts(c,Vector2(-890,-1046),Vector2.LEFT,236)
	_access(c,[Vector2(-372,-1046),Vector2(-372,-1240)])
	_turnout(c,Vector2(-372,-1240),-1,"ties")
	_access(c,[Vector2(700,565),Vector2(700,810),Vector2(1296,810),Vector2(1296,1127)])
	_turnout(c,Vector2(1296,1127),1,"crates")
	_pave(c,Rect2(-802,-503,926,294),Color("#2a241b38"))
	_pave(c,Rect2(-802,193,1092,264),Color("#28241d3b"))
	_tex(c,"spill",Vector2(-510,352),244,Color("#382b1f63"))
	_tex(c,"cracks",Vector2(-460,-420),340,Color("#bcb6a654"))
	_gravel(c,Rect2(-805,-496,920,284),160,37)

	# 两区各有一条绕库循环道，支路都在装卸车位或门房前结束。
	_lane(c,[Vector2(-900,-619),Vector2(-900,501),Vector2(933,501),
		Vector2(933,220),Vector2(341,220),Vector2(341,470)],66)
	_lane(c,[Vector2(700,532),Vector2(700,565)],66)
	_lane(c,[Vector2(-869,-550),Vector2(918,-550),Vector2(918,-241),
		Vector2(185,-241),Vector2(185,-519)],66)
	_bar(c,Vector2(-855,-550),Vector2.DOWN,Vector2.RIGHT,29,2,PALE)
	_bar(c,Vector2(185,-508),Vector2.RIGHT,Vector2.DOWN,29,2,PALE)
	_bar(c,Vector2(341,458),Vector2.RIGHT,Vector2.DOWN,29,2,PALE)
	_fence(c,Vector2(-983,-619),Vector2(-983,565))
	_fence(c,Vector2(-983,-619),Vector2(-944,-619))
	_fence(c,Vector2(-855,-619),Vector2(978,-619))
	_fence(c,Vector2(978,-619),Vector2(978,-211))
	_fence(c,Vector2(-983,565),Vector2(656,565))
	_fence(c,Vector2(744,565),Vector2(984,565))
	_fence(c,Vector2(984,565),Vector2(984,203))
	_entry(c,Vector2(-900,-619),Vector2.UP)
	_entry(c,Vector2(700,565),Vector2.DOWN)
	_tex(c,"cabin",Vector2(-804,-663),88)
	_tex(c,"cabin",Vector2(793,609),88)
	_tex(c,"station",Vector2(-803,28),146,Color.WHITE,-PI*.5)
	_person(c,Vector2(-731,68),.5,Crew.STEWARD,Crew.WHITE)
	for q: Vector2 in [Vector2(-712,-550),Vector2(535,-550),Vector2(-89,501),Vector2(806,501)]:
		_zebra(c,q,Vector2.RIGHT,5,57,5,10,PALE)
	_yc(c,0,Vector2(-900,-350),108,PI*.5)
	_yc(c,1,Vector2(-504,501),106)
	_yc(c,3,Vector2(328,-550),66,PI)

	# 北股的两跨锯齿顶厂房共用转运台。绞盘的出缆口朝南，导轮止于北股外肩。
	_tex(c,"factory",Vector2(-625,-374),283)
	_tex(c,"factory",Vector2(-321,-374),283,Color("#eee8d9"))
	_dock(c,Vector2(-472,-235),619,1)
	_beam_stack(c,Vector2(-676,-234),120)
	_tex(c,"crates",Vector2(-326,-235),51)
	_stencil(c,Vector2(-535,-260),"A-01","海津机务")
	_pave(c,Rect2(-147,-493,253,232),Color("#39352c7a"))
	_fence(c,Vector2(-147,-493),Vector2(-147,-260))
	_fence(c,Vector2(106,-493),Vector2(106,-260))
	_fence(c,Vector2(-147,-260),Vector2(-32,-260))
	_fence(c,Vector2(58,-260),Vector2(106,-260))
	_hazard(c,Rect2(-147,-492,253,8),INK,Color("#cea552"),10)
	_warn_sign(c,Vector2(-113,-228))

	# 北仓设三处倒车位，南端的回车道只供卡车，不穿越咽喉。
	_pave(c,Rect2(259,-490,270,199),Color("#54493675"))
	_zones(c,Rect2(265,-484,258,187),OCHRE)
	_dock(c,Vector2(394,-457),254,1)
	for x in [351,437]:
		c.draw_line(Vector2(x,-425),Vector2(x,-301),PALE,2)
	_tex(c,"ties",Vector2(305,-458),57)
	_tex(c,"crates",Vector2(438,-458),54)
	_yc(c,0,Vector2(306,-364),108,PI*.5)
	_yc(c,3,Vector2(447,-385),69,-PI*.43)
	_tex(c,"wharf",Vector2(716,-401),267)
	_stencil(c,Vector2(599,-193),"A-02","海运仓")
	_cone(c,Vector2(519,-302))

	# 中间两道站台。北台面由 salt_wayside 绘制，南侧为开放式检车作业台。
	_slab(c,Rect2(-588,46,702,56),Color("#736e5e"))
	for x in [-540,-316,-92]:
		_grating_line(c,Vector2(x,71),Vector2(x+102,71))
	for x in [-564,114]:
		c.draw_set_transform(Vector2(x,46),PI*.5)
		_hazard(c,Rect2(0,0,56,24),INK,Color("#c99b49"),7)
		c.draw_set_transform(Vector2.ZERO)
	_dash(c,Vector2(-549,53),Vector2(75,53),PALE,2,23)
	_dash(c,Vector2(-549,95),Vector2(75,95),OCHRE,2,23)
	_bench(c,Vector2(-378,65))
	_bench(c,Vector2(-154,65))
	_tex(c,"crates",Vector2(58,72),43)

	# 南股并列给水、锅炉和港修库，轮对在库外起吊、焊补。
	_pipe(c,[Vector2(-697,289),Vector2(-697,213),Vector2(-479,213),Vector2(-479,296)],9)
	_pipe(c,[Vector2(-414,350),Vector2(-299,350)],11)
	_tex(c,"water",Vector2(-706,328),170)
	_tex(c,"boiler",Vector2(-473,342),204)
	_tex(c,"shed",Vector2(-183,350),280)
	_dock(c,Vector2(-187,218),299,-1)
	_tex(c,"junk",Vector2(-251,221),59)
	_tex(c,"crates",Vector2(-115,221),47)
	_pave(c,Rect2(10,222,268,214),Color("#4940326a"))
	_pave_grid(c,Rect2(10,222,268,214),45,Color("#201f1b32"))
	_zones(c,Rect2(10,222,268,214),OCHRE)
	_stencil(c,Vector2(153,232),"A-03","港修库")
	_tex(c,"junk",Vector2(193,352),92)
	_tex(c,"crane",Vector2(104,305),176,Color.WHITE,.28)
	_beam_stack(c,Vector2(105,407),125)
	_cone(c,Vector2(266,385))

	# 海侧高货台紧靠码头入口，车辆从后环道倒入分格装车位。
	_pave(c,Rect2(411,266,450,187),Color("#5a524674"))
	_zones(c,Rect2(418,272,436,174),OCHRE)
	_dock(c,Vector2(636,302),426,1)
	for i in 5:
		var x := 463+i*86
		if i>0: c.draw_line(Vector2(x-43,334),Vector2(x-43,445),PALE,2)
		if i!=2: _tex(c,"crates" if i<2 else "sacks",Vector2(x,301),54)
		if i==0 or i==3: _yc(c,0 if i==0 else 1,Vector2(x,390),102,PI*.5)
	_yc(c,3,Vector2(588,377),64,-PI*.41)
	_stencil(c,Vector2(755,133),"A-04","港区货位")

	for q: Vector2 in LAMP_OFFSETS["A"]:
		_lamp(c,q)
	_person(c,Vector2(-579,-235),.2,Crew.RAIL,Crew.HELMET)
	_person(c,Vector2(-218,-234),2.6,Crew.VEST,Crew.HELMET,.3,2)
	_person(c,Vector2(384,-418),1.2,Crew.VEST,Crew.HELMET,.5,1)
	_person(c,Vector2(-407,83),-.7,Crew.STEWARD,Crew.WHITE)
	_person(c,Vector2(-185,82),2.5,Crew.RAIL,Crew.HELMET,.3,1)
	_person(c,Vector2(-121,68),.5,Crew.RAIL,Crew.HELMET)
	_person(c,Vector2(148,352),-.2,Crew.VEST,Crew.HELMET,.4,2)
	_person(c,Vector2(239,313),2.3,Crew.RAIL,Crew.HELMET)
	_person(c,Vector2(650,346),.8,Crew.VEST,Crew.HELMET,.5,1)


# B 渔浦：北侧站前街市，南侧接站带、站前路、货栈、蓝顶仓库、停车与货场。
func _yard_b(c: CanvasItem, p: Vector2, _t: float) -> void:
	# 站前街通往北货栈与两侧公路。南门分别接集装码头和蓝顶库。
	_access(c,[Vector2(-4,-505),Vector2(-4,-726)])
	_access(c,[Vector2(-1640,-726),Vector2(1352,-726),Vector2(1560,-864)])
	_ruts(c,Vector2(-1640,-726),Vector2.LEFT,252)
	_ruts(c,Vector2(1560,-864),Vector2(.89,-.46),233)
	_access(c,[Vector2(-141,-726),Vector2(-141,-914)])
	_turnout(c,Vector2(-141,-914),-1,"sacks")
	_access(c,[Vector2(-995,430),Vector2(-995,775),Vector2(-643,775),
		Vector2(-643,1192),Vector2(-1031,1192)])
	_access(c,[Vector2(986,430),Vector2(986,496),Vector2(470,496),Vector2(470,970)])
	_turnout(c,Vector2(470,970),1,"crates")
	# ---------- 北带
	_pave(c, Rect2(p + Vector2(-420, -424), Vector2(560, 258)), Color("#37342b2c"))
	_pave_grid(c, Rect2(p + Vector2(-420, -424), Vector2(560, 258)), 44.0, Color("#6a63502e"))
	_tex(c, "spill", p + Vector2(240, -300), 305, Color("#28231e60"))
	_tex(c, "cracks", p + Vector2(-700, -250), 340, Color("#c3bbaa48"))
	# 与下车旅客横移、进站两段路径对齐。货车从外圈进出，不穿站台。
	_slab(c,Rect2(136,-265,101,117),Color("#837d6d"))
	for dy in range(-253,-153,20):
		c.draw_line(Vector2(138,dy),Vector2(235,dy),Color("#3f39335e"),1.4)
	for x in [149,224]:
		c.draw_line(Vector2(x,-217),Vector2(x,-157),Color("#dbc78b8a"),3)
	_lane(c,[Vector2(-513,-336),Vector2(-393,-336),Vector2(-393,-444),Vector2(682,-444),Vector2(682,-282),Vector2(768,-282)],53)
	_lane(c,[Vector2(-4,-441),Vector2(-4,-505)],54)
	_entry(c,Vector2(-4,-505),Vector2.UP)
	_fence(c,Vector2(52,-481),Vector2(716,-481))
	_fence(c,Vector2(-895,-481),Vector2(-76,-481))
	_yc(c,1,Vector2(487,-444),87)
	_tex(c, "station", p + Vector2(250, -318), 238)
	_tex(c, "shops", p + Vector2(-560, -310), 245)
	_tex(c, "hut", p + Vector2(-800, -330), 165)
	_tex(c, "water", p + Vector2(560, -330), 100)
	_yc(c, 0, p + Vector2(760, -300), 110)
	_tex(c, "crates", p + Vector2(-800, -230), 85)
	_tex(c, "fuel", p + Vector2(-935, -300), 68)
	_tex(c, "sacks", p + Vector2(-600, -186), 68)
	_tex(c, "crates", p + Vector2(450, -360), 72)
	_tex(c, "ties", p + Vector2(450, -245), 86)
	_tex(c, "crates", p + Vector2(900, -270), 85)
	_tex(c, "tent", p + Vector2(-170, -350), 112)
	_tex(c, "crates", p + Vector2(-290, -270), 72)
	_tex(c, "crates", p + Vector2(-30, -320), 70)
	_stall(c, p + Vector2(-335, -318), 62, 0.04)
	_stall(c, p + Vector2(-105, -258), 58, -0.1, Color("#5c6a55"), Color("#d6c391"))
	_stall(c, p + Vector2(40, -250), 56, 0.08, Color("#7a5236"), Color("#cfc09a"))
	_bench(c, p + Vector2(-430, -215))
	_bench(c, p + Vector2(-40, -185))
	_lamp(c, p + Vector2(-352, -188), Vector2(0.7, 1.0))
	_lamp(c, p + Vector2(92, -192), Vector2(0.9, 1.0))
	_stencil(c, p + Vector2(-320, -212), "B-01", "渔浦站前")
	_person(c, p + Vector2(-255, -315), 1.2, Crew.STEWARD, Crew.WHITE, 0.3)
	_person(c, p + Vector2(-385, -240), -0.8, Crew.KHAKI, Crew.HELMET, 0.4)
	_person(c, p + Vector2(-210, -232), 0.4, Crew.STEWARD, Crew.HELMET, 0.35)
	_person(c, p + Vector2(-70, -220), 2.6, Crew.RAIL, Crew.HELMET, 0.3)
	_person(c, p + Vector2(-520, -205), 1.7, Crew.VEST, Crew.HELMET, 0.4)
	_person(c, p + Vector2(520, -220), 0.5, Crew.VEST, Crew.WHITE, 0.4)
	_person(c, p + Vector2(690, -250), 0.2, Crew.KHAKI, Crew.HELMET, 0.3)
	# ---------- 南带
	_tex(c, "spill", p + Vector2(201, 297), 373, Color("#211e1853"))
	_tex(c, "cracks", p + Vector2(-800, 340), 380, Color("#c0b8a648"))
	_slab(c, Rect2(p + Vector2(-900, 64), Vector2(1740, 34)), Color("#857f6d55"))
	var wx := -900
	while wx < 840:
		c.draw_line(p + Vector2(float(wx), 64), p + Vector2(float(wx), 98), Color("#5a554830"), 1.2)
		wx += 50
	c.draw_line(p + Vector2(-900, 98), p + Vector2(840, 98), Color("#d5c9a65e"), 2.0, true)
	# 接站带两端随大车转弯出场，沿路通往货栈和停靠位。
	_lane(c,[Vector2(-995,430),Vector2(-995,164),Vector2(986,164),Vector2(986,430)],60)
	for x in [-995,986]:
		_entry(c,Vector2(x,430),Vector2.DOWN)
	for x in [-300,374]:
		_zebra(c,Vector2(x,165),Vector2.RIGHT,6,54,5.0,10.0,PALE)
	_yc(c,1,Vector2(-585,129),91)
	_yc(c,2,Vector2(598,129),79)
	_bench(c, p + Vector2(-760, 80))
	_bench(c, p + Vector2(-200, 80))
	_bench(c, p + Vector2(250, 80))
	_lamp(c, p + Vector2(-820, 82), Vector2(0.6, 0.9))
	_lamp(c, p + Vector2(-450, 80), Vector2(0.5, 0.8))
	_lamp(c, p + Vector2(60, 80), Vector2(0.5, 0.8))
	_lamp(c, p + Vector2(450, 82), Vector2(0.6, 0.9))
	_dock(c,Vector2(-740,226),220,-1)
	_tex(c,"crates",Vector2(-790,229),54)
	_tex(c,"sacks",Vector2(-690,229),50)
	_tex(c, "wharf", p + Vector2(-740, 342), 215)
	_yc(c, 0, p + Vector2(-908, 322), 85,PI*.5)
	_tex(c, "fuel", p + Vector2(-896, 247), 52)
	_tex(c, "hut", p + Vector2(-430, 300), 230)
	_tex(c, "crates", p + Vector2(-235, 238), 88)
	_tex(c, "sacks", p + Vector2(-125, 290), 72)
	_tex(c, "ties", p + Vector2(-220, 360), 105)
	_tex(c, "fuel", p + Vector2(-150, 236), 60)
	_dock(c,Vector2(35,226),230,-1)
	_tex(c,"crates",Vector2(20,226),48)
	_tex(c,"sacks",Vector2(-40,226),48)
	_tex(c, "shed", p + Vector2(40, 336), 227)
	for i in 4:
		c.draw_line(p + Vector2(170.0 + float(i) * 67.0, 246.0), p + Vector2(170.0 + float(i) * 67.0, 368.0), Color("#e2d2a082"), 2.6, true)
	c.draw_line(p + Vector2(170, 368), p + Vector2(371, 368), Color("#e2d2a082"), 2.6, true)
	_yc(c, 2, p + Vector2(203, 305), 70, PI * 0.5)
	_yc(c, 1, p + Vector2(270, 305), 78, PI * 0.5)
	_yc(c, 0, p + Vector2(337, 305), 84, PI * 0.5)
	_tex(c, "crates", p + Vector2(575, 250), 105)
	_tex(c, "sacks", p + Vector2(720, 246), 85)
	_tex(c, "crates", p + Vector2(680, 365), 95)
	_tex(c, "tent", p + Vector2(545, 372), 120)
	_tex(c, "fuel", p + Vector2(810, 245), 62)
	_tex(c, "ties", p + Vector2(890, 360), 95)
	_yc(c, 0, p + Vector2(850, 285), 85)
	_fence(c, p + Vector2(1030, 195), p + Vector2(1030, 400))
	_fence(c, p + Vector2(470, 427), p + Vector2(740, 427))
	_stencil(c, p + Vector2(-930, 360), "B-02", "渔浦货栈")
	_stencil(c, p + Vector2(700, 298), "B-03", "", Color("#f0dcabae"), true)
	_lamp(c, p + Vector2(-643, 103), Vector2(0.7, 0.9))
	_lamp(c, p + Vector2(430, 105), Vector2(0.8, 0.9))
	_lamp(c, p + Vector2(901, 107), Vector2(0.8, 0.9))
	_cone(c, p + Vector2(-655, 180))
	_cone(c, p + Vector2(380, 180))
	_person(c, p + Vector2(-785, 88), 1.4, Crew.STEWARD, Crew.WHITE, 0.15)
	_person(c, p + Vector2(-715, 90), 1.5, Crew.KHAKI, Crew.HELMET, 0.15)
	_person(c, p + Vector2(-170, 86), -0.4, Crew.STEWARD, Crew.HELMET, 0.2)
	_person(c, p + Vector2(30, 88), 2.6, Crew.STEWARD, Crew.WHITE, 0.3)
	_person(c, p + Vector2(282, 88), 0.9, Crew.KHAKI, Crew.HELMET, 0.2)
	_person(c, p + Vector2(-905, 250), 0.4, Crew.VEST, Crew.HELMET, 0.4)
	_person(c, p + Vector2(-605, 250), 2.2, Crew.RAIL, Crew.HELMET, 0.35, 1)
	_person(c, p + Vector2(-430, 208), 0.8, Crew.VEST, Crew.HELMET, 0.4)
	_person(c, p + Vector2(80, 172), 2.8, Crew.KHAKI, Crew.HELMET, 0.4)
	_person(c, p + Vector2(655, 298), 0.2, Crew.VEST, Crew.WHITE, 0.4, 2)
	_person(c, p + Vector2(760, 340), 1.6, Crew.RAIL, Crew.HELMET, 0.35)



# C 三号门吊：中央 ±388 留给 salt_field 的吊机贴图、salt_wayside 的 ±290 吊机轨，
# 新层只做四周的港机车间、拆解工位、装货棚与库区，并加吊机轨外的警示带。
func _yard_c(c: CanvasItem, p: Vector2, _t: float) -> void:
	# 北厂接东北公路，南库从厂房东侧绕至钢料堆场。
	_access(c,[Vector2(-958,-460),Vector2(-958,-911),Vector2(1593,-911),Vector2(1593,-1696),Vector2(1710,-1696)])
	_ruts(c,Vector2(1710,-1696),Vector2.RIGHT,238)
	_access(c,[Vector2(972,-471),Vector2(972,-911)])
	_access(c,[Vector2(-516,-911),Vector2(-516,-1289)])
	_turnout(c,Vector2(-516,-1289),-1,"fuel")
	_access(c,[Vector2(433,-911),Vector2(433,-1076)])
	_turnout(c,Vector2(433,-1076),-1,"crates")
	_access(c,[Vector2(-962,457),Vector2(-962,629),Vector2(1167,629),
		Vector2(1167,1172),Vector2(-686,1172),Vector2(-686,1525)])
	_access(c,[Vector2(970,451),Vector2(970,629)])
	_ruts(c,Vector2(-686,1525),Vector2(.15,.989),207)
	_tex(c, "spill", p + Vector2(-636, -330), 276, Color("#2a262070"))
	_tex(c, "ash", p + Vector2(680, 296), 269, Color("#1e1c1860"))
	_tex(c, "cracks", p + Vector2(-650, 220), 330, Color("#c2baaa48"))
	_tex(c, "spill", p + Vector2(650, -300), 300, Color("#3a2a204c"))
	_hazard(c, Rect2(p + Vector2(-400, -222), Vector2(800, 8)), Color("#2a261f"), Color("#d5aa3e"), 11.0)
	_hazard(c, Rect2(p + Vector2(-400, 214), Vector2(800, 8)), Color("#2a261f"), Color("#d5aa3e"), 11.0)
	# 钢料由两侧货门送入，叉车走吊架支腿外侧。横移台只到工位。
	_lane(c,[Vector2(-958,-460),Vector2(-958,-174),Vector2(-570,-174),Vector2(-570,-310),Vector2(-733,-310)],56)
	_entry(c,Vector2(-958,-460),Vector2.UP)
	_lane(c,[Vector2(972,-471),Vector2(972,-367),Vector2(420,-367),Vector2(420,-195),Vector2(512,-195)],54)
	_entry(c,Vector2(972,-471),Vector2.UP)
	_low_wall(c,Vector2(-880,-468),Vector2(916,-468))
	_fence(c,Vector2(-998,-430),Vector2(-998,-173))
	_fence(c,Vector2(1018,-430),Vector2(1018,-169))
	_lane(c,[Vector2(-760,267),Vector2(-962,267),Vector2(-962,457)],58)
	_entry(c,Vector2(-962,457),Vector2.DOWN)
	_lane(c,[Vector2(970,451),Vector2(970,306),Vector2(775,306)],58)
	_entry(c,Vector2(970,451),Vector2.DOWN)
	_yc(c,0,Vector2(713,-369),100,PI)
	_zones(c,Rect2(485,-327,461,165),OCHRE)
	_zones(c,Rect2(-642,193,150,187),PALE)
	_zones(c,Rect2(494,187,177,187),PALE)
	_beam_stack(c, p + Vector2(-140, -432), 380.0)
	_beam_stack(c, p + Vector2(250, -432), 200.0)
	_tex(c, "hangar", p + Vector2(-740, -310), 235)
	_yc(c, 3, p + Vector2(-560, -176), 68)
	# 横移台与两端车位对齐。无枕木的导槽埋于混凝土基座内。
	_slab(c, Rect2(p + Vector2(-1100,99),Vector2(2200,56)),Color("#493f35a0"))
	for dy in [106,148]:
		c.draw_line(p+Vector2(-1093,dy),p+Vector2(1093,dy),Color("#211d19"),8)
		c.draw_line(p+Vector2(-1093,dy-1),p+Vector2(1093,dy-1),Color("#887c6b"),4)
		c.draw_line(p+Vector2(-1093,dy-2),p+Vector2(1093,dy-2),Color("#d8bf98"),1.5)
		for x in range(-1050,1051,42):
			c.draw_rect(Rect2(p+Vector2(x,dy-4),Vector2(6,8)),Color("#443b35"))
	for side in [-1,1]:
		var cap := Vector2(side*1079,127)
		c.draw_rect(Rect2(cap-Vector2(12,25),Vector2(24,50)),INK)
		for i in 3:
			var end := cap+Vector2(9,-21+i*15)
			c.draw_line(end,end+Vector2(-18,12),Color("#d5aa3e"),6,true)
	_tex(c, "shed", p + Vector2(-750, 280), 236)
	_tex(c, "ties", p + Vector2(-570, 230), 100)
	_tex(c, "crates", p + Vector2(-560, 330), 82)
	_tex(c, "hut", p + Vector2(790, 300), 195)
	_yc(c, 3, p + Vector2(625, 230), 78)
	_tex(c, "crates", p + Vector2(640, 365), 80)
	_tex(c, "fuel", p + Vector2(920, 212), 58)
	_tex(c, "scrap", p + Vector2(572, -244), 120)
	_tex(c, "ties", p + Vector2(770, -262), 115)
	_tex(c, "coal", p + Vector2(905, -280), 90)
	_tex(c, "roof", p + Vector2(880, -122), 115)
	_tex(c, "ties", p + Vector2(-470, -424), 120)
	_tex(c, "ties", p + Vector2(470, -424), 120)
	_pave(c, Rect2(p + Vector2(-620, 398), Vector2(1240, 26)), Color("#8a837044"))
	var gx := -610
	while gx < 620:
		c.draw_line(p + Vector2(float(gx), 398), p + Vector2(float(gx), 424), Color("#57503f30"), 1.2)
		gx += 50
	_cone(c, p + Vector2(-560, 382))
	_cone(c, p + Vector2(-40, 382))
	_cone(c, p + Vector2(330, 382))
	_fence(c, p + Vector2(-888, 396), p + Vector2(-640, 396))
	_fence(c, p + Vector2(640, 396), p + Vector2(892, 396))
	_stencil(c, p + Vector2(-852, -145), "C-01", "港机车间")
	_stencil(c, p + Vector2(647, -438), "C-02", "", Color("#f0dcabae"), true)
	_stencil(c, p + Vector2(470, 404), "C-03", "门吊工位", Color("#f0dcabae"), true)
	_lamp(c, p + Vector2(-891, -385), Vector2(0.9, 1.0))
	_lamp(c, p + Vector2(-883, 191), Vector2(0.9, 1.0))
	_lamp(c, p + Vector2(972, 198), Vector2(0.7, 1.0))
	_lamp(c, p + Vector2(921, -317), Vector2(0.8, 1.0))
	_person(c, p + Vector2(-660, -170), 0.2, Crew.VEST, Crew.HELMET, 0.4)
	_person(c, p + Vector2(-525, -165), 1.8, Crew.KHAKI, Crew.HELMET, 0.3)
	_person(c, p + Vector2(455, 181), -0.4, Crew.VEST, Crew.HELMET, 0.35, 1)
	_person(c, p + Vector2(760, 220), 2.6, Crew.RAIL, Crew.HELMET, 0.4)
	_person(c, p + Vector2(-470, 180), 0.6, Crew.STEWARD, Crew.WHITE, 0.3)
	_person(c, p + Vector2(90, 404), 1.5, Crew.KHAKI, Crew.HELMET, 0.5)


# 洗检车道共享集水沟，门架的水管接在北、南两侧喷头上。
func _wash_bay(c: CanvasItem, center: Vector2) -> void:
	_slab(c,Rect2(center-Vector2(150,41),Vector2(300,82)),Color("#696657"))
	_spot(c,center,140,37,Color("#303c418a"))
	for side in [-1,1]:
		var end := center+Vector2(132*side,0)
		_grating_line(c,end+Vector2(0,-33),end+Vector2(0,33))
		var ledge := center+Vector2(-120,side*39-4)
		_hazard(c,Rect2(ledge,Vector2(240,8)),INK,Color("#c9943f"),13)
		for x in [-108,108]:
			var base := center+Vector2(x,side*33)
			c.draw_rect(Rect2(base-Vector2(13,7),Vector2(26,14)),INK)
			c.draw_rect(Rect2(base-Vector2(11,5),Vector2(22,10)),Color("#786d57"))
			c.draw_circle(base,4.0,Color("#7ea7ab"))
		c.draw_line(center+Vector2(-116,side*15),center+Vector2(116,side*15),Color("#161e216e"),8,true)


# D 洗车所。北棚走备件，南侧洗检车道经门架接回收池。
func _yard_d(c: CanvasItem, p: Vector2, _t: float) -> void:
	# 北侧备料路从管廊西端绕行。南侧洗检出口在场外车列间接通干道。
	_access(c,[Vector2(-823,-460),Vector2(-823,-1288),Vector2(1668,-1288),Vector2(1668,-1432)])
	_access(c,[Vector2(802,-454),Vector2(802,-765),Vector2(-823,-765)])
	_access(c,[Vector2(-823,-1288),Vector2(-1294,-1288),Vector2(-1294,-1378)])
	_turnout(c,Vector2(-1294,-1378),-1,"crates")
	_access(c,[Vector2(615,462),Vector2(615,934),Vector2(949,934),Vector2(949,1513)])
	_access(c,[Vector2(615,934),Vector2(-1102,934),Vector2(-1102,1153)])
	_ruts(c,Vector2(949,1513),Vector2.DOWN,218)
	_tex(c, "spill", p + Vector2(-150, 300), 341, Color("#23201b67"))
	_tex(c, "spill", p + Vector2(520, -275), 238, Color("#2a272169"))
	_tex(c, "cracks", p + Vector2(-720, 240), 330, Color("#bfb7a64c"))
	_tex(c, "cracks", p + Vector2(640, 120), 300, Color("#bfb7a64c"))
	_lane(c,[Vector2(-823,-460),Vector2(-823,-302),Vector2(-516,-302)],66)
	_entry(c,Vector2(-823,-460),Vector2.UP)
	_lane(c,[Vector2(-823,-349),Vector2(-823,-180),Vector2(-296,-180),Vector2(-296,-280),Vector2(0,-280)],49)
	_lane(c,[Vector2(0,-238),Vector2(802,-214),Vector2(802,-454)],56)
	_entry(c,Vector2(802,-454),Vector2.UP)
	_fence(c,Vector2(-763,-469),Vector2(-247,-469))
	_fence(c,Vector2(191,-469),Vector2(734,-469))
	_tex(c,"ties",Vector2(-694,-400),115)
	_yc(c,0,Vector2(-708,-302),119,PI)
	_dock(c,Vector2(-486,-410),252,1)
	_tex(c,"crates",Vector2(-510,-410),64)
	_tex(c, "shed", p + Vector2(-500, -300), 255)
	_tex(c, "garage", p + Vector2(0, -322), 310)
	_tex(c, "boiler", p + Vector2(330, -316), 165)
	_tex(c, "tanks", p + Vector2(525, -316), 128)
	_tex(c, "crates", p + Vector2(682, -320), 88)
	_tex(c, "fuel", p + Vector2(911, -313), 64)
	_yc(c, 3, p + Vector2(-270, -280), 90)
	_tex(c,"crates",Vector2(-344,-370),66)
	_pipe(c,[Vector2(-213,-294),Vector2(-213,-144)],9,Color("#547b7e"))
	_pipe(c, [p + Vector2(414, -316), p + Vector2(460, -316)], 9.0, Color("#6a5138"))
	_pipe(c, [p + Vector2(525, -342), p + Vector2(525, -410), p + Vector2(330, -410), p + Vector2(330, -360)], 7.0, Color("#6a5138"))
	for i in 4:
		c.draw_rect(Rect2(p + Vector2(-22.0, -160.0 + float(i) * 7.0), Vector2(44.0, 5.0)), Color("#767060"))
		c.draw_rect(Rect2(p + Vector2(-22.0, -160.0 + float(i) * 7.0), Vector2(44.0, 2.0)), Color("#b7ac91"))
	_pave(c,Rect2(-691,132,1246,297),Color("#4e4d4448"))
	_lane(c,[Vector2(615,462),Vector2(615,211),Vector2(-655,211),
		Vector2(-655,352),Vector2(615,352)],63)
	_entry(c,Vector2(615,462),Vector2.DOWN)
	_grating_line(c,Vector2(-607,281),Vector2(577,281))
	_pipe(c,[Vector2(-846,219),Vector2(-782,219),Vector2(-782,357),Vector2(-846,357)],10,Color("#4c7f86"))
	_tex(c,"cistern",Vector2(-850,219),139)
	_tex(c,"water",Vector2(-850,357),117)
	_pipe(c,[Vector2(-782,282),Vector2(-717,282),Vector2(-717,145),Vector2(-378,145),Vector2(-378,182)],9)
	_pipe(c,[Vector2(-782,302),Vector2(-712,302),Vector2(-712,418),Vector2(-378,418),Vector2(-378,382)],9)
	_low_wall(c,Vector2(-953,136),Vector2(-953,429))
	_fence(c,Vector2(-954,429),Vector2(-752,429))
	_fence(c,Vector2(-292,442),Vector2(551,442))
	for row in [211,352]:
		var bay := Vector2(-270,row)
		_wash_bay(c,bay)
		_wash_bay(c,Vector2(244,row))
		var sy := 1 if row==211 else -1
		var nozzle := Vector2(352,row+sy*32)
		_pipe(c,[Vector2(352,281),nozzle],7)
		_pipe(c,[Vector2(-161,281),Vector2(-161,row+sy*32)],7)
		_yc(c, 0 if sy==1 else 1, Vector2(234,row), 123, PI if sy==1 else 0.0)
		_yc(c,3,Vector2(-498 if sy==1 else 440,row),83,0.0 if sy==1 else PI)
		for dx in [-378,-162,136,352]:
			c.draw_line(Vector2(dx,row-33),Vector2(dx,row+33),INK,12)
			c.draw_line(Vector2(dx,row-32),Vector2(dx,row+32),Color("#ac8a48"),8)
			c.draw_line(Vector2(dx-2,row-33),Vector2(dx-2,row+33),Color("#e6c172"),2)
	_pipe(c,[Vector2(731,369),Vector2(690,369),Vector2(690,286),Vector2(665,286)],9)
	_grating_line(c,Vector2(575,281),Vector2(670,281))
	_tex(c, "hut", p + Vector2(780, 250), 185)
	_pool(c, p + Vector2(780, 372), 72.0)
	_pipe(c, [p + Vector2(769, 254), p + Vector2(769, 365)], 8.0, Color("#4c7f86"))
	_stencil(c, p + Vector2(-260, 147), "D-01", "冲洗")
	_stencil(c, p + Vector2(590, 150), "D-02", "验车位")
	_stencil(c, p + Vector2(-203, 421), "D-03", "回收")
	_lamp(c, p + Vector2(-600, 135), Vector2(0.7, 1.0))
	_lamp(c, p + Vector2(470, 150), Vector2(0.8, 1.0))
	_lamp(c, p + Vector2(-700, 280), Vector2(0.6, 1.0))
	_cone(c, p + Vector2(-300, 170))
	_cone(c, p + Vector2(48, 170))
	_cone(c, p + Vector2(-300, 300))
	_cone(c, p + Vector2(48, 300))
	_person(c, p + Vector2(-223, 269), 0.6, Crew.VEST, Crew.HELMET, 0.4, 2)
	_person(c, p + Vector2(-110, 298), -0.4, Crew.RAIL, Crew.HELMET, 0.35)
	_person(c, p + Vector2(-560, 152), 1.4, Crew.VEST, Crew.WHITE, 0.4)
	_person(c, p + Vector2(-360, -220), 0.5, Crew.KHAKI, Crew.HELMET, 0.4)
	_person(c, p + Vector2(718, 315), 2.0, Crew.STEWARD, Crew.WHITE, 0.3)
	_person(c, p + Vector2(420, 140), 1.0, Crew.KHAKI, Crew.HELMET, 0.4)



# E 清泉站：两股正线与给水管格局仍由 salt_wayside / salt_field 负责，
# 这里只补湿渍、南带车道、斑马线、围栏、补货位与灯。
func _yard_e(c: CanvasItem, p: Vector2, _t: float) -> void:
	# 供水厂北路接蓄水池西侧的原有土路，南门可达机具库和维修库。
	_access(c,[Vector2(533,-500),Vector2(533,-786),Vector2(-1210,-786),
		Vector2(-1210,-1281),Vector2(-1456,-1475)])
	_ruts(c,Vector2(-1456,-1475),Vector2(-.70,-.714),225)
	_access(c,[Vector2(329,477),Vector2(329,785),Vector2(-675,785),Vector2(-675,891)])
	_access(c,[Vector2(329,785),Vector2(485,785),Vector2(485,867)])
	_turnout(c,Vector2(485,867),1,"ties")
	_tex(c, "spill", p + Vector2(300, 372), 420, Color("#31474b74"))
	_tex(c, "spill", p + Vector2(-560, 360), 260, Color("#31474b60"))
	_tex(c, "spill", p + Vector2(940, 380), 240, Color("#31474b50"))
	_tex(c, "cracks", p + Vector2(640, -230), 330, Color("#c2bbab44"))
	# 两侧供水管分别接进塔和泵组。绕行的车道从站后直接进入装水位。
	_lane(c,[Vector2(-480,-347),Vector2(-480,-444),Vector2(808,-444),Vector2(808,-320)],54)
	_lane(c,[Vector2(533,-436),Vector2(533,-500)],54)
	_entry(c,Vector2(533,-500),Vector2.UP)
	_pipe(c,[Vector2(-481,-340),Vector2(-242,-340),Vector2(-60,-344)],9)
	_pipe(c,[Vector2(-536,-324),Vector2(-536,-221),Vector2(-233,-221),Vector2(-233,-276)],7,Color("#886e4c"))
	_pipe(c,[Vector2(-400,285),Vector2(-174,285),Vector2(-174,246),Vector2(98,246),Vector2(98,107)],10,Color("#557b81"))
	_pipe(c,[Vector2(-403,258),Vector2(-403,165),Vector2(101,165)],7)
	_lane(c,[Vector2(-542,275),Vector2(-542,402),Vector2(1112,402),Vector2(1112,131),Vector2(869,131),Vector2(869,209)],60)
	_lane(c,[Vector2(329,477),Vector2(329,217)],57)
	_entry(c,Vector2(329,477),Vector2.DOWN)
	_dock(c,Vector2(722,347),214,1)
	_fence(c,Vector2(-592,451),Vector2(242,451))
	_fence(c,Vector2(396,451),Vector2(1146,451))
	_low_wall(c,Vector2(222,148),Vector2(222,331))
	_low_wall(c,Vector2(-446,140),Vector2(-285,140))
	_zebra(c,Vector2(508,400),Vector2.RIGHT,5,52,4.8,8.4,PALE)
	_gravel(c, Rect2(p + Vector2(-640, 170), Vector2(820, 60)), 70, 303)
	_fence(c, p + Vector2(-640, -472), p + Vector2(430, -472))
	_fence(c, p + Vector2(640, -472), p + Vector2(1100, -472))
	_lamp(c, p + Vector2(-610, 360), Vector2(0.7, 0.9))
	_lamp(c, p + Vector2(470, 356), Vector2(0.8, 0.9))
	_lamp(c, p + Vector2(-610, -350), Vector2(0.7, 0.9))
	_lamp(c, p + Vector2(1080, 340), Vector2(-0.6, 0.9))
	_tex(c, "crates", p + Vector2(-554, 272), 85)
	_tex(c, "sacks", p + Vector2(-560, 212), 72)
	_stencil(c, p + Vector2(547, 334), "E-01", "供水所", Color("#f0dcabae"), true)
	_stencil(c, p + Vector2(-100, 104), "E-02", "清泉", Color("#f0dcabae"), true)
	_stencil(c, p + Vector2(950, 352), "E-03", "", Color("#f0dcabae"), true)
	_person(c, p + Vector2(269, 349), 0.5, Crew.VEST, Crew.HELMET, 0.4)
	_person(c, p + Vector2(-300, 370), 2.2, Crew.RAIL, Crew.HELMET, 0.3)
	_person(c, p + Vector2(660, 345), -0.6, Crew.KHAKI, Crew.HELMET, 0.4, 1)
	_person(c, p + Vector2(-610, -280), 0.4, Crew.STEWARD, Crew.WHITE, 0.3)
	_cone(c, p + Vector2(210, 380))
	_cone(c, p + Vector2(-60, 378))


# F 龙浦库：油罐、油桶、泵房与继电器由 salt_wayside 保留；补南带车道、
# 罐区北堤、管沟、消防沙箱、泵房与灯。
func _yard_f(c: CanvasItem, p: Vector2, _t: float) -> void:
	_tex(c, "spill", p + Vector2(-600, -140), 520, Color("#2a241d70"))
	_tex(c, "spill", p + Vector2(300, 436), 420, Color("#2a241d70"))
	_tex(c, "spill", p + Vector2(-700, 200), 360, Color("#2a241d54"))
	_tex(c, "cracks", p + Vector2(700, 200), 300, Color("#c1b9a844"))
	_road(c, [p + Vector2(-260, 438), p + Vector2(900, 438)], 42.0)
	_road(c, [p + Vector2(-235, 205), p + Vector2(-235, 442)], 38.0)
	_road_dash(c, p + Vector2(250, 438), p + Vector2(900, 438))
	_road_dash(c, p + Vector2(-235, 216), p + Vector2(-235, 420))
	_zebra(c, p + Vector2(-235, 250), Vector2(1, 0), 5, 22, 4.4, 7.8, Color("#e8d9ad84"))
	_low_wall(c, p + Vector2(-1010, -395), p + Vector2(-520, -395), 11.0)
	_low_wall(c, p + Vector2(-420, -395), p + Vector2(-60, -395), 11.0)
	_hazard(c, Rect2(p + Vector2(-520, -408), Vector2(100, 9)), Color("#2a261f"), Color("#d5aa3e"), 12.0)
	_grating_line(c, p + Vector2(520, -108), p + Vector2(30, -108))
	_pipe(c, [p + Vector2(330, -306), p + Vector2(330, -180), p + Vector2(130, -180)], 9.0, Color("#6a5138"))
	_tex(c, "hut", p + Vector2(330, -360), 170)
	_tex(c, "hut", p + Vector2(-1030, -330), 84)
	_sandbox(c, p + Vector2(-1045, -215), 54.0)
	_sandbox(c, p + Vector2(600, 150), 44.0)
	_tex(c, "fuel", p + Vector2(120, 372), 60)
	_tex(c, "crates", p + Vector2(850, 360), 78)
	_stencil(c, p + Vector2(-900, -425), "F-01", "", Color("#f0dcabae"))
	_stencil(c, p + Vector2(40, 390), "F-02", "卸油台", Color("#f0dcabae"), true)
	_stencil(c, p + Vector2(500, 426), "F-03", "", Color("#e5d6a9a0"), true)
	_lamp(c, p + Vector2(-1040, -160), Vector2(0.9, 1.0))
	_lamp(c, p + Vector2(430, 150), Vector2(0.7, 1.0))
	_lamp(c, p + Vector2(760, 215), Vector2(0.7, 1.0))
	_cone(c, p + Vector2(-60, 120))
	_cone(c, p + Vector2(470, 120))
	_cone(c, p + Vector2(880, 418))
	_person(c, p + Vector2(-630, -100), 0.4, Crew.VEST, Crew.HELMET, 0.4)
	_person(c, p + Vector2(300, -150), 1.6, Crew.RAIL, Crew.HELMET, 0.35)
	_person(c, p + Vector2(-200, 420), 0.6, Crew.KHAKI, Crew.HELMET, 0.4)
	_person(c, p + Vector2(660, 200), 2.4, Crew.VEST, Crew.WHITE, 0.35, 1)


# 虎岭收油端。卸油软管收在栈台内侧，主线旁没有第二条装饰轨。
func _receiving_bay(c: CanvasItem) -> void:
	_pave(c, Rect2(-1121, 51, 834, 340), Color("#544d4194"))
	_tex(c, "cracks", Vector2(-653, 213), 347, Color("#c0b8a643"))
	_slab(c, Rect2(-1102, 59, 798, 85), Color("#626057"))
	_hazard(c, Rect2(-1098, 61, 790, 6), INK, Color("#d3aa54"), 14)
	_grating_line(c, Vector2(-1075, 129), Vector2(-329, 129))
	# 分路阀、共用集油管和围堰内的两组罐体。
	_pipe(c, [Vector2(-1054, 101), Vector2(-363, 101)], 12, Color("#a4824c"))
	_pipe(c, [Vector2(-545, 101), Vector2(-545, 252), Vector2(-994, 252)], 10, Color("#ae915c"))
	for x in [-1054, -916, -797, -658, -511, -363]:
		var p := Vector2(x, 86)
		_pipe(c, [p, p+Vector2.DOWN*15], 8, Color("#8d8169"))
		c.draw_arc(p+Vector2(23,3), 17, .15, PI*1.94, 18, INK, 7, true)
		c.draw_arc(p+Vector2(23,1), 17, .15, PI*1.94, 18, Color("#544b3e"), 3, true)
		c.draw_circle(p, 12, INK)
		c.draw_circle(p, 9, Color("#976333"))
		c.draw_circle(p, 6, Color("#393833"))
		c.draw_line(p-Vector2(8,0), p+Vector2(8,0), Color("#d3b070"), 2.6)
		c.draw_line(p-Vector2(0,8), p+Vector2(0,8), Color("#d3b070"), 2.6)
	_pave(c, Rect2(-1105, 174, 528, 192), Color("#453d34a4"))
	_low_wall(c, Vector2(-1105,174), Vector2(-1105,366))
	_low_wall(c, Vector2(-1105,174), Vector2(-577,174))
	_low_wall(c, Vector2(-1105,366), Vector2(-577,366))
	_low_wall(c, Vector2(-577,174), Vector2(-577,366))
	_pipe(c,[Vector2(-962,286),Vector2(-772,286)],9,Color("#9f8455"))
	_tex(c, "tanks", Vector2(-742,272), 175)
	_tex(c, "tanks", Vector2(-1003,263), 172,Color.WHITE,PI)
	_tex(c, "cistern", Vector2(-622,248), 90)
	_pipe(c, [Vector2(-545,216), Vector2(-442,216)], 10, Color("#ae915c"))
	_tex(c, "boiler", Vector2(-434,218), 135)
	_tex(c, "fuel", Vector2(-338,220), 58)
	_dock(c, Vector2(-423,304), 191, 1)
	_tex(c, "fuel", Vector2(-463,303), 49)
	_tex(c, "crates", Vector2(-385,302), 53)
	_yc(c, 1, Vector2(-391,388), 105, PI*.5)
	_person(c, Vector2(-590,83), .6, Crew.VEST, Crew.HELMET, .2, 1)
	_person(c, Vector2(-379,159), -.4, Crew.KHAKI, Crew.HELMET, .4)
	_warn_sign(c, Vector2(-506,174), Color("#b9573a"))
	_fence(c, Vector2(-1154,108), Vector2(-1154,408))
	_fence(c, Vector2(-1154,408), Vector2(-541,408))


# 西侧山道从交接车列尾部绕行，在直线段垂直过轨。
func _pass_crossing(c: CanvasItem) -> void:
	var pos := Vector2(-1360,0)
	var along := Vector2.UP
	var normal := Vector2.RIGHT
	c.draw_line(pos-along*123,pos+along*123,Color("#6a583b5f"),115,true)
	for i in range(-5,6):
		var p := pos+Vector2(0,10*i)
		c.draw_rect(Rect2(p-Vector2(59,5),Vector2(118,10)),Color("#382b20"))
		c.draw_rect(Rect2(p-Vector2(58,4),Vector2(116,8)),Color("#8d785a"))
		c.draw_line(p-Vector2(57,3),p+Vector2(57,-3),Color("#c5ad7f"),1.5)
		for dx in [-50,50]:
			c.draw_circle(p+Vector2(dx,0),1.7,INK)
	for side in [-1,1]:
		var end: Vector2 = pos+along*side*108
		c.draw_line(end-normal*48,end+normal*48,PALE,5,true)
		var foot: Vector2 = end-normal*side*72
		c.draw_line(foot,foot+Vector2(15,21),Color("#2921148a"),7,true)
		c.draw_circle(foot,13,INK)
		for dx in [-1,1]:
			var beam := Vector2(dx*11,12)
			c.draw_line(foot-beam,foot+beam,INK,10,true)
			c.draw_line(foot-beam,foot+beam,Color("#e2d7b5"),7,true)
			c.draw_line(foot-beam*.42,foot+beam*.42,Color("#a34a32"),7,true)


# H 虎岭军营。北侧帐篷，东侧营门与操场，南侧卸油和补给。
func _yard_h(c: CanvasItem, p: Vector2, _t: float) -> void:
	_tex(c, "mud", p + Vector2(-520, -230), 430, Color("#4a3d2c80"))
	_tex(c, "ash", p + Vector2(300, 260), 320, Color("#25211c80"))
	_tex(c, "mud", p + Vector2(330, 400), 260, Color("#4a3d2c66"))
	_tex(c, "cracks", p + Vector2(300, -180), 360, Color("#c0b8a648"))
	_pave(c, Rect2(p + Vector2(120, -300), Vector2(360, 210)), Color("#6f685436"))
	_pave_grid(c, Rect2(p + Vector2(120, -300), Vector2(360, 210)), 46.0, Color("#8a806a2c"))
	_gravel(c, Rect2(p + Vector2(40, 72), Vector2(252, 244)), 170, 707)
	# 南北两头分别接既有山道，站坪边缘为军营货门。
	_lane(c,[Vector2(-677,-735),Vector2(-758,-532),Vector2(-1360,-532),
		Vector2(-1360,499),Vector2(-1095,499),Vector2(-1160,727)],111,true)
	_ruts(c,Vector2(-677,-735),Vector2(.33,-.944),160,111)
	_ruts(c,Vector2(-1160,727),Vector2(-.31,.951),160,111)
	_pass_crossing(c)
	_lane(c, [Vector2(-853,-532), Vector2(330,-532), Vector2(330,499),
		Vector2(-1195,499)], 66)
	for gate in [Vector2(-581,-532),Vector2(-942,499)]:
		_entry(c,gate,Vector2.LEFT)
	_lane(c, [Vector2(330,-103), Vector2(100,-103), Vector2(100,-315),
		Vector2(-358,-315), Vector2(-358,-200)], 55)
	_lane(c, [Vector2(333,112), Vector2(234,112), Vector2(234,192), Vector2(-30,192)], 59)
	_lane(c, [Vector2(-391,493), Vector2(-391,363)], 56)
	_fence(c, Vector2(-824,-416), Vector2(-824,-106))
	_fence(c, Vector2(-824,-416), Vector2(-394,-416))
	_fence(c, Vector2(528,-390), Vector2(528,310))
	_fence(c, Vector2(-122,395), Vector2(126,395))
	_receiving_bay(c)
	_slab(c,Rect2(-274,139,172,106),Color("#69604e"))
	_hazard(c,Rect2(-274,139,172,7),INK,Color("#d7af5d"),12)
	_tex(c,"truck",Vector2(-24,190),128)
	_tex(c,"crates",Vector2(-173,203),91)
	_tex(c,"bags",Vector2(-64,337),145)
	_zebra(c,Vector2(330,65),Vector2.DOWN,5,58,5,10,PALE)
	_zones(c,Rect2(-84,145,203,89),OCHRE)
	_dock(c,Vector2(-596,-354),245,1)
	_tex(c,"crates",Vector2(-637,-354),63)
	_tex(c,"fuel",Vector2(-535,-354),56)
	_yc(c,1,Vector2(-62,-313),95,PI)
	for i in 3:
		c.draw_line(p + Vector2(92.0, 252.0 + float(i) * 18.0), p + Vector2(262.0, 252.0 + float(i) * 18.0), Color("#e4d6ac70"), 2.2, true)
	c.draw_line(p + Vector2(92, 252), p + Vector2(92, 288), Color("#e4d6ac70"), 2.2, true)
	c.draw_line(p + Vector2(262, 252), p + Vector2(262, 288), Color("#e4d6ac70"), 2.2, true)
	_hurdle(c, p + Vector2(128, 88))
	_hurdle(c, p + Vector2(128, 111))
	_hurdle(c, p + Vector2(128, 134))
	_fence(c, p + Vector2(-330, -455), p + Vector2(-80, -455))
	_tex(c, "gate", p + Vector2(330, -20), 230)
	_tex(c, "radio", p + Vector2(477, -225), 117)
	_tex(c, "block", p + Vector2(180, -380), 135)
	_tex(c, "wall", p + Vector2(-25, -415), 190)
	_tex(c, "tents", p + Vector2(-520, -230), 180)
	_tex(c, "tents", p + Vector2(-700, -220), 165)
	_tex(c, "medic", p + Vector2(-350, -210), 130)
	_tex(c, "tent", p + Vector2(-215, -211), 110)
	_tex(c, "stores", p + Vector2(-520, -100), 140)
	_yc(c, 0, p + Vector2(-330, -101), 115)
	_tex(c, "tent", p + Vector2(-640, -95), 100)
	_tex(c, "crates", p + Vector2(-770, -85), 70)
	_yc(c, 1, p + Vector2(420, 150), 95)
	_tex(c, "crates", p + Vector2(470, 300), 85)
	_tex(c, "hut", p + Vector2(455, 385), 140)
	_tex(c, "bags", p + Vector2(-80, 380), 110)
	_tex(c, "bags", p + Vector2(140, 0), 130)
	_tex(c, "net", p + Vector2(-233, 392), 116)
	c.draw_arc(p + Vector2(-120, -92), 16.0, 0.0, TAU, 20, Color("#4a4438"), 5.0, true)
	for i in 6:
		var fa := float(i) * 1.05
		c.draw_line(p + Vector2(-120, -92) + Vector2.from_angle(fa) * 13.0, p + Vector2(-120, -92) + Vector2.from_angle(fa) * 3.0, Color("#2b241c"), 3.0, true)
	c.draw_circle(p + Vector2(-120, -92), 8.0, Color("#3a1f12"))
	c.draw_circle(p + Vector2(-118, -90), 4.6, Color("#b45a1e"))
	_med_sign(c, p + Vector2(-439, -272))
	_warn_sign(c, p + Vector2(170, 52), Color("#b9573a"))
	_stencil(c, p + Vector2(315, 330), "H-01", "虎岭营", Color("#f0dcabae"), true)
	_lamp(c, p + Vector2(-427, -343), Vector2(0.7, 1.0))
	_lamp(c, p + Vector2(40, -210), Vector2(0.8, 1.0))
	_lamp(c, p + Vector2(480, -120), Vector2(0.7, 1.0))
	_cone(c, p + Vector2(282, 58))
	_cone(c, p + Vector2(378, 58))
	_person(c, p + Vector2(432, 64), -PI * 0.5, Crew.KHAKI, Crew.HELMET, 0.1)
	_person(c, p + Vector2(96, 288), 0.0, Crew.KHAKI, Crew.HELMET, 0.3)
	_person(c, p + Vector2(96, 252), 0.0, Crew.KHAKI, Crew.HELMET, 0.3)
	_person(c, p + Vector2(186, 270), 0.0, Crew.KHAKI, Crew.HELMET, 0.3, 1)
	_person(c, p + Vector2(-420, -128), 0.7, Crew.KHAKI, Crew.HELMET, 0.4)
	_person(c, p + Vector2(-300, -130), 2.2, Crew.STEWARD, Crew.WHITE, 0.3)
	_person(c, p + Vector2(-110, -70), 1.2, Crew.VEST, Crew.WHITE, 0.35, 2)
	_person(c, p + Vector2(400, 300), 0.8, Crew.KHAKI, Crew.HELMET, 0.4)
	_person(c, p + Vector2(-60, 350), 2.8, Crew.KHAKI, Crew.HELMET, 0.3, 1)


# ---------------------------------------------------------------------------
# 少量动效（10 Hz）：灯光呼吸、两处焊花、炊事篝火、两处罐顶排气。
# ---------------------------------------------------------------------------

const LAMP_OFFSETS := {
	"A": [Vector2(-802,-241),Vector2(-401,-239),Vector2(113,-216),Vector2(853,-294),Vector2(50,-81),
		Vector2(-626,74),Vector2(-351,218),Vector2(265,248),Vector2(875,282)],
	"B": [Vector2(-352, -188), Vector2(92, -192), Vector2(-643, 103), Vector2(430, 105), Vector2(901, 107),
			Vector2(-820, 82), Vector2(-450, 80), Vector2(60, 80), Vector2(450, 82)],
	"C": [Vector2(-891, -385), Vector2(-883, 191), Vector2(972, 198), Vector2(921, -317)],
	"D": [Vector2(-600, 135), Vector2(470, 150), Vector2(-700, 280)],
	"E": [Vector2(-610, 360), Vector2(470, 356), Vector2(-610, -350), Vector2(1080, 340)],
	"F": [Vector2(-1040, -160), Vector2(430, 150), Vector2(760, 215)],
	"H": [Vector2(-427, -343), Vector2(40, -210), Vector2(480, -120)],
}

func lamp_positions(view: Rect2) -> PackedVector2Array:
	var points := PackedVector2Array()
	for id: String in LAMP_OFFSETS:
		if not _shown.get(id, false):
			continue
		for delta: Vector2 in LAMP_OFFSETS[id]:
			var position_world: Vector2 = _p[id] + delta
			if view.has_point(position_world):
				points.append(position_world)
	return points


func _paint_life(c: CanvasItem) -> void:
	var t := _clock
	if _shown.get("A", false):
		var ya: Vector2 = _p["A"]
		_glints(c, ya, LAMP_OFFSETS["A"], t, 0.0)
		_weld(c, ya + A_WELD, t, 0.0)
	if _shown.get("B", false):
		var yb: Vector2 = _p["B"]
		_glints(c, yb, LAMP_OFFSETS["B"], t, 1.1)
	if _shown.get("C", false):
		var yc: Vector2 = _p["C"]
		_glints(c, yc, LAMP_OFFSETS["C"], t, 2.3)
		_weld(c, yc + Vector2(470, 183), t, 0.3)
		_weld(c, yc + Vector2(650, -150), t, 0.8)
	if _shown.get("D", false):
		var yd: Vector2 = _p["D"]
		_glints(c, yd, LAMP_OFFSETS["D"], t, 3.7)
	if _shown.get("E", false):
		var ye: Vector2 = _p["E"]
		_glints(c, ye, LAMP_OFFSETS["E"], t, 4.2)
	if _shown.get("F", false):
		var yf: Vector2 = _p["F"]
		_glints(c, yf, LAMP_OFFSETS["F"], t, 5.1)
		_vent(c, yf + Vector2(31, -300), t, 0.0)
		_vent(c, yf + Vector2(330, -416), t, 0.45)
	if _shown.get("H", false):
		var yh: Vector2 = _p["H"]
		Sites.Lighting.flag(c, yh+Vector2(278,-240), _sun, t, Color("#a14532"), Sites.Lighting.Flag.GOLD)
		_glints(c, yh, LAMP_OFFSETS["H"], t, 6.4)
		_fire_glow(c, yh + Vector2(-120, -92), t)


func _glints(c: CanvasItem, p: Vector2, pts: Array, t: float, phase: float) -> void:
	var i := 0
	for q: Vector2 in pts:
		_lamp_glint(c, p + q, t, phase + float(i) * 1.37, 1.0)
		i += 1


func _lamp_glint(c: CanvasItem, pos: Vector2, t: float, phase: float, power: float) -> void:
	var f := 0.5 + 0.5 * sin(t * 1.15 + phase)
	c.draw_circle(pos, 22.0 + 7.0 * f, Color(1.0, 0.88, 0.58, 0.028 * power * (0.5 + 0.5 * f)))
	c.draw_circle(pos, 10.0 + 2.0 * f, Color(1.0, 0.91, 0.66, 0.06 * power * (0.4 + 0.6 * f)))
	_spot(c, pos + Vector2(67.0, 84.0), 152.0, 52.0, Color(1.0, 0.90, 0.62, 0.016 * power * f), 0.90)


func _weld(c: CanvasItem, pos: Vector2, t: float, phase: float) -> void:
	var f := fmod(t * 0.7 + phase, 1.0)
	if f > 0.6:
		return
	var k := f / 0.6
	c.draw_circle(pos, 26.0 - 12.0 * k, Color(1.0, 0.72, 0.30, 0.10 * (1.0 - k)))
	for i in 5:
		var a := float(i) * 1.37 + phase - 2.3
		var d := 6.0 + 26.0 * k * (0.6 + 0.1 * float(i))
		var q := pos + Vector2.from_angle(a) * d + Vector2(0.0, 22.0 * k * k)
		c.draw_circle(q, 2.6 - 1.4 * k, Color(1.0, 0.86 - 0.3 * k, 0.45, 0.85 * (1.0 - k)))
	c.draw_circle(pos, 2.2 + 1.6 * sin(t * 24.0 + phase), Color(1.0, 0.96, 0.78, 0.8 * (1.0 - k)))


func _fire_glow(c: CanvasItem, pos: Vector2, t: float) -> void:
	var f := 0.72 + 0.28 * sin(t * 5.3) + 0.08 * sin(t * 13.1)
	c.draw_circle(pos, 70.0, Color(1.0, 0.55, 0.20, 0.04 * f))
	c.draw_circle(pos, 36.0, Color(1.0, 0.62, 0.26, 0.06 * f))
	_spot(c, pos + Vector2(4.0, 8.0), 120.0, 46.0, Color(1.0, 0.56, 0.22, 0.035 * f))
	c.draw_set_transform(pos)
	for i in 3:
		var hgt := 10.0 + 6.0 * sin(t * 7.0 + float(i) * 2.1)
		c.draw_colored_polygon(PackedVector2Array([Vector2(-6.0 + float(i) * 5.0, 4.0),
			Vector2(-1.0 + float(i) * 5.0, -hgt), Vector2(3.0 + float(i) * 5.0, 4.0)]),
			Color(1.0, 0.55 + 0.12 * float(i), 0.16, 0.75))
	c.draw_set_transform(Vector2.ZERO)
	for i in 3:
		var age := fmod(t * 0.45 + float(i) * 0.33, 1.0)
		var q := pos + Vector2(-14.0 + float(i) * 13.0 + 6.0 * sin(t * 2.0 + float(i)), -18.0 - 46.0 * age)
		c.draw_circle(q, 2.2 * (1.0 - age), Color(1.0, 0.66, 0.28, 0.8 * (1.0 - age)))


func _vent(c: CanvasItem, pos: Vector2, t: float, phase: float) -> void:
	for i in 3:
		var age := fmod(t * 0.35 + phase + float(i) * 0.33, 1.0)
		var q := pos + Vector2(10.0 * age + 8.0 * sin(t + float(i)), -34.0 * age)
		c.draw_circle(q, 5.0 + 16.0 * age, Color(0.86, 0.84, 0.76, 0.10 * (1.0 - age)))
