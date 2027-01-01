extends RefCounted
## Shared by the campaign's drawn spans and the editor's textured decks.
const Lighting := preload("res://view/battle/light_geometry.gd")
const BEVELS := true
const MAX_REACH := 56.0
var sun := Lighting.ORIGINAL
var materials := false
var light := Vector2.ZERO


func update(cast: Vector3, detail: bool) -> bool:
	detail = detail and BEVELS and cast.z >= 0.0
	if cast == sun and detail == materials:
		return false
	sun = cast
	materials = detail
	# Project the unit 3D light direction onto each member's local side normal.
	var incident := Vector3(-cast.x,-cast.y,1.0).normalized()
	light = Vector2(incident.x,incident.y)*maxf(cast.z,0.0) if detail else Vector2.ZERO
	return true


func offset(height: float) -> Vector2:
	return (Vector2(sun.x,sun.y)*height).limit_length(MAX_REACH)


func shadow(alpha: float) -> Color:
	return Color(.064,.094,.123,alpha*maxf(0.0,sun.z))


func face(color: Color, normal: Vector2) -> Color:
	var amount := light.dot(normal)
	if amount < 0.0:
		return color.darkened(-amount*.31)
	return color.lerp(Color(1.0,.86,.63,color.a),amount*.32)


func bevel(c: CanvasItem, a: Vector2, b: Vector2, color: Color, width: float) -> void:
	var normal := a.direction_to(b).orthogonal()
	var edge := normal*(width*.5-.65)
	c.draw_line(a-edge,b-edge,face(color,-normal),1.35,true)
	c.draw_line(a+edge,b+edge,face(color,normal),1.35,true)


func rim(c: CanvasItem, path: PackedVector2Array, normals: PackedVector2Array, side: int, color: Color, width: float) -> void:
	var tones := PackedColorArray()
	for n in normals:
		tones.append(face(color,n*side))
	c.draw_polyline_colors(path,tones,width,true)
