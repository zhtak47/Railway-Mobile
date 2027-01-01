extends Node2D

# Keep the small moving foreground independent of the catalogue's draw list.
const ART := preload("res://assets/ui/foundry/crew.png")
const FITTER := Rect2(36, 4, 536, 577)
const WELDER := Rect2(738, 105, 777, 470)
const STAND := Rect2(10, 620, 1519, 218)
var standing_height := 42.0
var rail_y := 460.0
var left := 70.0
var right := 1210.0
var _elapsed := 0.0
var _parallax := 0.0


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_elapsed += delta
	if _elapsed < 1.0 / 30.0:
		return
	var offset := clampf(get_local_mouse_position().x / 640.0 - 1.0, -1, 1)
	_parallax = lerpf(_parallax, offset, 1.0 - exp(-5.0 * _elapsed))
	_elapsed = 0
	queue_redraw()


func _worker(src: Rect2, feet: Vector2, k: float, flipped := false) -> void:
	var wh := src.size * k
	var r := Rect2(feet - Vector2(wh.x * 0.5, wh.y), wh)
	draw_set_transform(feet, 0, Vector2(1, 0.095))
	draw_circle(Vector2.ZERO, wh.x * 0.5, Color("#020608a6"), true, -1, true)
	draw_set_transform(Vector2.ZERO)
	if flipped:
		draw_set_transform(Vector2(2 * feet.x,0),0,Vector2(-1,1))
	draw_texture_rect_region(ART, r, src, Color(1.16,1.17,1.20))
	draw_set_transform(Vector2.ZERO)


func _draw() -> void:
	var t := Time.get_ticks_msec() * 0.001
	var k := standing_height / 565.0
	var level := rail_y + 83 * k
	var drift := _parallax * 17 * k
	# Dust in the slant of the high left windows.
	for i in 46:
		var phase := fposmod(i * 0.38196 + t * (0.042 + 0.004 * (i % 6)), 1.0)
		var pt := Vector2(87 + (i * 137) % 310 + 125 * phase + 7 * sin(t * 0.32 + i), 93 + phase * (rail_y - 125))
		draw_circle(pt, 0.55 + (i % 3) * 0.24, Color(0.86, 0.93, 1.0, 0.44 * sin(phase * PI)), true, -1, true)
	# Keep the fitters beside the end buffers, never over the moving consist.
	var tail_here := left > 505*k
	var head_here := right < 1280-600*k
	if tail_here:
		_worker(FITTER, Vector2(left-285*k-drift,level), k)
	elif head_here:
		_worker(FITTER, Vector2(right+285*k-drift,level), k, true)
	if not (tail_here and head_here):
		return
	var welder := Vector2(right+269*k-drift,level)
	_worker(WELDER, welder, k)
	var arc := welder + Vector2(-337, -73) * k
	var power := smoothstep(0.12, 0.5, sin(2.7 * t) + 0.35 * sin(t * 4.6))
	for i in 7:
		draw_circle(arc, k * (132 - i * 17), Color(0.52, 0.78, 1.0, 0.09 * power), true, -1, true)
	for i in 13:
		var age := fposmod(t * (1.8 + i * 0.07) + i * 0.19, 1.0)
		var velocity := Vector2(-175 + i * 17, -65 - (i * 91) % 213)
		var point := arc + k * age * (velocity + Vector2(0, 292 * age))
		if point.y < level:
			draw_line(point, point - k * 0.09 * (velocity + Vector2(0, 584 * age)), Color(1.0, 0.77, 0.4, power * (1 - age)), 1.3, true)
