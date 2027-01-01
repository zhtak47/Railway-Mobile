extends RefCounted

# Common painted steel and recessed glass, drawn at the game's logical resolution.
const INK := Color("#081015")
const PAPER := Color("#f5f3e6")
const MUTED := Color("#b5c5cb")
const LIME := Color("#88dfc3")
const GOLD := Color("#ffcc73")
const WARNING := Color("#ff886c")
const EDGE := Color("#657780")
const STEEL_SHEET := preload("res://assets/ui/foundry/steel.png")
const ENAMEL := preload("res://assets/field/enamel.png")
static var _font: Font
static var _bold: Font


const CRITICAL_HP := 0.28


static func condition_color(hp:float) -> Color:
	return LIME if hp>0.55 else (GOLD if hp>CRITICAL_HP else WARNING)


static func font(strong := false) -> Font:
	if not _font:
		_font = preload("res://mobile/rail.ttf")
		var emphasized := FontVariation.new()
		emphasized.base_font = _font
		emphasized.variation_embolden = 0.38
		_bold = emphasized
	return _bold if strong else _font


static func _sheet(c: CanvasItem, r: Rect2, base: Color, opacity: float) -> void:
	c.draw_rect(r, base)
	var crop := ENAMEL.get_size().min(r.size)
	var span := ENAMEL.get_size() - crop
	var origin := Vector2(fposmod(r.position.x, span.x + 1), fposmod(r.position.y, span.y + 1))
	c.draw_texture_rect_region(ENAMEL, r, Rect2(origin, crop), Color(1,1,1,opacity))


static func _lip(c: CanvasItem, box: Rect2, hi: Color, lo: Color) -> void:
	var a := box.position
	var b := box.end
	c.draw_rect(Rect2(a, Vector2(box.size.x, 1)), hi)
	c.draw_rect(Rect2(a, Vector2(1, box.size.y)), hi)
	c.draw_rect(Rect2(a.x, b.y-1, box.size.x, 1), lo)
	c.draw_rect(Rect2(b.x-1, a.y, 1, box.size.y), lo)


static func screw(c: CanvasItem, p: Vector2) -> void:
	c.draw_circle(p + Vector2.DOWN, 3.6, Color("#bbcbd965"), true, -1, true)
	c.draw_circle(p, 3.5, Color("#081015"), true, -1, true)
	c.draw_circle(p, 2.5, Color("#819299"), true, -1, true)
	c.draw_arc(p, 2.1, PI, 1.8*PI, 8, Color("#e0e7eb"), 1, true)
	var s := Vector2(1.65, -0.9 if int(p.x+p.y) % 2 else 0.9)
	c.draw_line(p-s, p+s, INK, 1.05, true)


# The foundry sheet holds three castings. Keep their fasteners and rolled
# edges at constant scale on wide bars, even when the viewport expands.
static func steel(c: CanvasItem, r: Rect2, row := 0, opacity := 1.0) -> void:
	var src := Rect2(1, 418*row+1, 1252, 416)
	var tint := Color(1,1,1,opacity)
	if r.size.y >= 100 and r.size.x/r.size.y < 4.6:
		c.draw_texture_rect_region(STEEL_SHEET,r,src,tint)
		return
	var margin := 109.0 if row == 0 else 24.0
	var edge := minf(minf(r.size.x,r.size.y)*0.42, clampf(r.size.y*0.16,9,19) if row == 0 else 5.0)
	edge = floorf(edge)
	var dst := [Vector2.ZERO,Vector2.ONE*edge,r.size-Vector2.ONE*edge,r.size]
	var uv := [Vector2.ZERO,Vector2.ONE*margin,src.size-Vector2.ONE*margin,src.size]
	for j in 3:
		for i in 3:
			var box := Rect2(r.position+Vector2(dst[i].x,dst[j].y),Vector2(dst[i+1].x-dst[i].x,dst[j+1].y-dst[j].y))
			var cut := Rect2(src.position+Vector2(uv[i].x,uv[j].y),Vector2(uv[i+1].x-uv[i].x,uv[j+1].y-uv[j].y))
			c.draw_texture_rect_region(STEEL_SHEET,box,cut,tint)


static func beam(c: CanvasItem, r: Rect2) -> void:
	c.draw_rect(r,INK)
	steel(c,r,0,0.85)
	gradient(c,r,Color("#0a151d52"),Color("#061019a3"))
	_lip(c,r,Color("#9fb5c153"),Color("#02080b"))


static func plate(c: CanvasItem, rect: Rect2, inset: bool = false) -> void:
	var r := Rect2(rect.position.round(), rect.size.round())
	c.draw_rect(r, INK)
	if inset:
		gradient(c,r.grow(-1),Color("#0b141b"),Color("#14222a"))
		_lip(c,r,Color("#030609"),Color("#56646a"))
		return
	steel(c,r)
	gradient(c,r.grow(-2),Color("#0e1a2430"),Color("#04090e86"))


static func button(c: CanvasItem, rect: Rect2, active: bool, hover := false, disabled := false, primary := false) -> void:
	var r := Rect2(rect.position.round(), rect.size.round())
	var tone := Color("#354753")
	if disabled:
		tone = Color("#1a242c")
	elif primary:
		tone = Color("#883729")
	elif active:
		tone = GOLD
	if hover and not disabled:
		tone = tone.lightened(0.14)
	var inner := r.grow(-2)
	c.draw_rect(r, INK)
	c.draw_rect(inner,tone)
	c.draw_texture_rect_region(STEEL_SHEET,inner,Rect2(37,445,1160,355),Color(1,1,1,0.10 if active else 0.19))
	gradient(c,inner,Color("#ebf4ff12"),Color("#00071044"))
	_lip(c,r.grow(-1), PAPER if hover and not disabled else tone.lightened(0.31), tone.darkened(0.48))
	if active and not disabled:
		c.draw_rect(Rect2(inner.position.x, inner.end.y-3, inner.size.x, 3), Color("#c16a45") if primary else Color("#b97729"))


static func lamp(c: CanvasItem, p: Vector2, radius: float, col: Color, lit := true) -> void:
	c.draw_circle(p + Vector2.DOWN, radius+2, Color("#8296a0"), true, -1, true)
	c.draw_circle(p, radius+2, Color("#060a0c"), true, -1, true)
	c.draw_circle(p, radius, col.darkened(0.4), true, -1, true)
	if lit:
		c.draw_circle(p, radius+3, Color(col,0.15), true, -1, true)
		c.draw_circle(p, radius * 0.76, col, true, -1, true)
	c.draw_arc(p, radius * 0.6, 3.65, 4.9, 8, Color("#fffceb94" if lit else "#fffceb40"), 1.25, true)



static func paper(c: CanvasItem, r: Rect2) -> void:
	_sheet(c,r,Color("#d7cba6"),0.22)
	_lip(c,r,Color("#f4edce"),Color("#837b5d"))
	for i in range(1,4):
		var x := roundf(r.position.x + r.size.x*i/4)
		c.draw_rect(Rect2(x,r.position.y,2,r.size.y),Color("#43391819"))
		c.draw_rect(Rect2(x+2,r.position.y,1,r.size.y),Color("#fff7d035"))


static func gradient(c: CanvasItem, r: Rect2, top: Color, bottom: Color) -> void:
	var v := Vector2(r.size.x, 0)
	c.draw_polygon(PackedVector2Array([r.position, r.position + v, r.end, r.end - v]),
		PackedColorArray([top, top, bottom, bottom]))


# Shared depot signwork. A clipped corner is a visual detail, not a smaller hit area.
const AMBER := Color("#ffac55")
const FOCUS := Color("#ffbb6d")


static func tab_plate(c: CanvasItem, r: Rect2, fill: Color, trim: Color, cut := 9.0) -> void:
	var a := r.position
	var z := r.end
	var path := PackedVector2Array([a,Vector2(z.x,a.y),z-Vector2(0,cut),z-Vector2(cut,0),Vector2(a.x,z.y),a])
	c.draw_colored_polygon(path.slice(0,5),fill)
	if trim.a > 0.0:
		c.draw_polyline(path,trim,1.0,true)


static func departure(c: CanvasItem, r: Rect2, hot: bool, enabled := true) -> void:
	var paint := (Color("#ffca82") if hot else AMBER) if enabled else Color("#342d2b")
	tab_plate(c,r,paint,Color("#ffe3b180") if enabled else Color("#93766580"),13)
	if enabled:
		var p := Vector2(r.end.x-27,r.get_center().y)
		c.draw_polyline(PackedVector2Array([p+Vector2(-13,0),p+Vector2(6,0)]),INK,2.3,true)
		c.draw_polyline(PackedVector2Array([p+Vector2(-1,-7),p+Vector2(6,0),p+Vector2(-1,7)]),INK,2.3,true)


static func line_number(c: CanvasItem, at: Vector2, number: String, active: bool) -> void:
	var ink := INK if active else PAPER
	var paint := AMBER if active else Color("#2a3840")
	tab_plate(c,Rect2(at-Vector2(18,13),Vector2(36,26)),paint,Color("#ffce8b") if active else Color("#79888c"),5)
	c.draw_string(font(true),at+Vector2(-18,6),number,HORIZONTAL_ALIGNMENT_CENTER,36,17,ink)

# Pack tiny moving strokes, rivets and circles into one primitive batch.
# Solid fills use the opaque centre of the same radial texture.
static var _disk: GradientTexture2D
static var _solid_uv := PackedVector2Array([Vector2(.5,.5),Vector2(.5,.5),Vector2(.5,.5),Vector2(.5,.5)])
static var _disk_uv := PackedVector2Array([Vector2.ZERO,Vector2.RIGHT,Vector2.ONE,Vector2.DOWN])

static func _quad(c: CanvasItem, corners: PackedVector2Array, tint: Color, disk := false) -> void:
	if _disk == null:
		_disk = GradientTexture2D.new()
		_disk.width = 32
		_disk.height = 32
		_disk.fill = GradientTexture2D.FILL_RADIAL
		_disk.fill_from = Vector2(.5,.5)
		_disk.fill_to = Vector2(1.,.5)
		_disk.gradient = Gradient.new()
		_disk.gradient.offsets = PackedFloat32Array([.84,1.])
		_disk.gradient.colors = PackedColorArray([Color.WHITE,Color(1,1,1,0)])
	c.draw_primitive(corners,PackedColorArray([tint,tint,tint,tint]),_disk_uv if disk else _solid_uv,_disk)

static func stroke(c: CanvasItem, a: Vector2, b: Vector2, col: Color, w := 1.0, _aa := false) -> void:
	var v := (b-a).orthogonal().normalized()*maxf(1.0,w)*.5
	_quad(c,[a+v,b+v,b-v,a-v],col)

static func spot(c: CanvasItem, p: Vector2, r: float, col: Color, _fill := true, _width := -1., _aa := false) -> void:
	var h := Vector2.ONE*r
	_quad(c,[p-h,p+Vector2(r,-r),p+h,p+Vector2(-r,r)],col,true)

static func block(c: CanvasItem, rect: Rect2, col: Color) -> void:
	_quad(c,[rect.position,Vector2(rect.end.x,rect.position.y),rect.end,Vector2(rect.position.x,rect.end.y)],col)

