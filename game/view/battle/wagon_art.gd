extends RefCounted

# Cache side elevations as the player visits each shelf.
static var _sides := {}


static func side_texture(id: String) -> Texture2D:
	if not _sides.has(id):
		var path := "res://assets/ui/wagons/%s.png" % id
		if not ResourceLoader.exists(path):
			return null
		_sides[id] = load(path)
	return _sides[id]


static func draw_side(canvas: CanvasItem, id: String, box: Rect2, tint: Color, floor_align: bool) -> Rect2:
	var art := side_texture(id)
	if art == null:
		return box
	var size := art.get_size()
	size *= minf(box.size.x / size.x, box.size.y / size.y)
	var dest := Rect2(box.get_center() - size * 0.5, size)
	if floor_align:
		dest.position.y = box.end.y - size.y
	canvas.draw_texture_rect(art, dest, false, tint)
	return dest
