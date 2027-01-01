extends RefCounted

# One high-resolution side and one roof per task car. The roof rotates about
# the coupler midpoint so both reference angles and intermediate bends line up.
const LENGTH := {"flat37":116.0,"guard06":112.0,"wash03":128.0,"oil21":128.0,"oil24":128.0}
const ROW := {"flat37":0,"guard06":1,"wash03":2,"oil21":3,"oil24":4}
const TARGET := {"B":"pax12","C":"flat37","D":"wash03"}
const LABEL := {"pax12":"客12 通勤客车","flat37":"平37 轮对平车","wash03":"工03 冲洗罐车","guard06":"护06 警卫客车","oil21":"油21 二道","oil24":"油24 四道"}
const ART := "res://assets/salt/working_stock.svg"
const SIDE_ART := preload("res://assets/salt/work_wagons.png")
const SIDE := {
	"flat37": Rect2(10,37,1004,287), "wash03": Rect2(9,352,1005,302),
	"guard06": Rect2(13,666,997,309), "oil21": Rect2(11,990,1002,276),
	"oil24": Rect2(12,1278,1000,256),
}
static var _sheet: Texture2D


static func sheet() -> Texture2D:
	if _sheet == null and ResourceLoader.exists(ART):
		_sheet = load(ART)
	return _sheet


static func side(c: CanvasItem, id: String, box: Rect2, tint := Color.WHITE, floor_align := false) -> Rect2:
	var size: Vector2 = SIDE[id].size
	size *= minf(box.size.x / size.x, box.size.y / size.y)
	var dest := Rect2(box.get_center() - size * 0.5, size)
	if floor_align:
		dest.position.y = box.end.y - size.y
	c.draw_texture_rect_region(SIDE_ART, dest, region(id,false), tint)
	return dest


static func region(id: String, overhead: bool) -> Rect2:
	if not overhead:
		return SIDE[id]
	var span: float = LENGTH[id]
	return Rect2((64.0 - span * 0.5) * 4, (ROW[id] * 96 + 52) * 4, span * 4, 160)


static func overhead(c: CanvasItem, id: String, pos: Vector2, angle: float, shade: bool, tint := Color.WHITE) -> void:
	if sheet() == null: return
	var offset := Vector2(3.7,4.1) if shade else Vector2.ZERO
	var size := Vector2(LENGTH[id],40)
	c.draw_set_transform(pos+offset, angle)
	c.draw_texture_rect_region(_sheet, Rect2(-size*0.5,size),region(id,true), Color("#1818239f") if shade else tint)
	if id == "guard06" and not shade:
		for side_y in [-1,1]:
			for side_x in [-1,1]:
				var q := Vector2(28*side_x,12*side_y)
				c.draw_rect(Rect2(q-Vector2(15,3),Vector2(30,6)),Color("#19292a")*tint)
				for j in 5:
					c.draw_rect(Rect2(q+Vector2(j*6-14,-2),Vector2(4.5,4)),Color("#c6dcc5")*tint)
				c.draw_line(q+Vector2(-15,3*side_y),q+Vector2(15,3*side_y),Color("#c59c5b")*tint,1.3,true)
	c.draw_set_transform(Vector2.ZERO)
