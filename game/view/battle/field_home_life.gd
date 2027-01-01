extends "res://view/battle/field_crew.gd"

# The drill and the crane run on separate cycles. The dispatcher watches the player.
var freight_time := 0.0
var departure := 0.0


func _draw() -> void:
	var t := fmod(clock, 34.0)
	_muster(t)
	_platform(t)
	_transshipment(freight_time)
	_inspection(t)


func _window(t: float, start: float, end: float, fade: float = 0.55) -> float:
	return smoothstep(start, start + fade, t) - smoothstep(end - fade, end, t)


func _platform(t: float) -> void:
	# The checker walks to the coupler, confirms the stop and walks back clear.
	var approach := smoothstep(6.0, 14.7, t)
	var leave := smoothstep(18.0, 27.3, t)
	var progress := approach - leave
	var x := 556.0 + 158.0 * progress
	var walk := _window(t, 6, 14.7, 1.3) - _window(t, 18, 27.3, 1.4)
	var look := smoothstep(13.6, 14.9, t) + smoothstep(17.5, 18.75, t) - 2.0 * smoothstep(26.3, 28.1, t)
	_person(Vector2(x, 536 - 21 * progress), UP * look, VEST, HELMET, sin(x * 0.29) * walk,
			Task.POINT, _window(t, 15.1, 17.9))
	# A moving train in view gets the green flag.
	var flag_lift := departure
	var face := UP + 0.38 * departure
	_person(Vector2(752, 525), face, STEWARD, WHITE, 0, Task.FLAG, flag_lift)
	# Two relief crew walk up to the clerk, wait for the manifest, then move on.
	var travel := smoothstep(0.7, 11.6, t) - smoothstep(22.0, 33.1, t)
	var crew_x := 247.0 + 179.0 * travel
	var direction := PI * _window(t, 20.5, 33.95, 0.8)
	var moving := _window(t, 0.7, 11.6, 1.5) - _window(t, 22.0, 33.1, 1.5)
	for i in range(2):
		var pos := Vector2(crew_x - 23.0 * i, 521.0 + i * 9.0)
		_person(pos, direction - 0.17 * i, RAIL, HELMET if i else RAIL.lightened(0.16),
				sin(crew_x * 0.295 + i * 2) * moving, Task.SALUTE, _window(t, 12.3 + i, 14.3 + i))
	_person(Vector2(452, 520), PI + 0.18 * sin(t * 1.2), STEWARD, WHITE, 0, Task.BOARD, 1.0)
	_person(Vector2(495, 534), UP + 0.28 * sin(t * 0.91), KHAKI, KHAKI.lightened(0.15), 0)


func _inspection(t: float) -> void:
	# The fitter stays on the narrow service platform beside the repair wagon.
	var x := 319.0-65.0*_window(t,2,19,5.8)
	var gait := _window(t,2,7.8)-_window(t,13.2,19)
	var angle := -PI*_window(t,0.2,8.5,1.8)+UP*_window(t,6.7,13.7,1.8)
	_person(Vector2(x,235),angle,VEST,HELMET,sin(x*.31)*gait,Task.POINT,_window(t,9,11))
	_person(Vector2(337,236),PI,RAIL,WHITE,0,Task.BOARD,1.0)
	var patrol := _window(t,3,33,11)
	x = 483+198*patrol
	_person(Vector2(x,380+6*patrol),PI*_window(t,17,33.9,1.8),RAIL,HELMET,
			sin(x*.28)*(_window(t,3,14)-_window(t,22,33)))


func _muster(t: float) -> void:
	var arrival := smoothstep(0.7, 9.1, t)
	var release := smoothstep(21.7, 33.2, t)
	var march := _window(t, 0.7, 9.1, 1.2) - _window(t, 21.7, 33.2, 1.4)
	for col in range(3):
		for row in range(2):
			var k := col * 2 + row
			var x := 974.0 + 87.0 * (arrival - release) - 23.0 * col
			var pos := Vector2(x, 220.0 + 18.5 * row)
			var heading := PI * _window(t, 20.55 + 0.04 * k, 33.99, 0.75)
			var gait := march * sin(x * 0.3 + 0.61 * col + 0.12 * row)
			_person(pos, heading, KHAKI, Color("#82855b"), gait, Task.SALUTE,
					_window(t, 10.0 + 0.09 * k, 12.7 + 0.06 * k))
	_person(Vector2(1090, 229), PI, STEWARD, WHITE, 0, Task.SALUTE, _window(t, 10.7, 13.0))
	_person(Vector2(1121, 228), 1.5 + 0.4 * sin(t * 0.64), KHAKI, KHAKI, 0)


func _box(center: Vector2) -> void:
	preload("res://view/battle/field_kit.gd").block(self,Rect2(center - Vector2(6.5, 5.5), Vector2(13, 11)), INK)
	preload("res://view/battle/field_kit.gd").block(self,Rect2(center - Vector2(5.5, 4.5), Vector2(11, 9)), Color("#956336"))
	for y in [-3, 0, 3]:
		_stroke(center + Vector2(-5, y), center + Vector2(5, y), Color("#bc9156"), 1.7)
	for x in [-3, 3]:
		_stroke(center + Vector2(x, -5), center + Vector2(x, 5), Color("#584832"), 1.5)


func _transshipment(t: float) -> void:
	# Each crane cycle is fed by one loaded trip and one empty return. The same porter
	# stays at the drawbar as he walks backwards, so nobody swaps ends on a standing cart.
	var cycle := t - 11.0 * clampi(floori(t / 11.0), 0, 2)
	var progress := smoothstep(1.35, 5.55, cycle) - smoothstep(6.8, 10.95, cycle)
	var cart := Vector2(350 + 80 * progress, 669)
	var walking := _window(cycle, 1.35, 5.55) - _window(cycle, 6.8, 10.95)
	var push := sin(cart.x * 0.33) * walking
	preload("res://view/battle/field_kit.gd").block(self,Rect2(cart + Vector2(-9, -4), Vector2(23, 16)), SHADOW)
	for side in [-1, 1]:
		preload("res://view/battle/field_kit.gd").block(self,Rect2(cart + Vector2(-4, side * 7.6 - 1.45), Vector2(8, 2.9)), INK)
		_stroke(cart + Vector2(-16, side * 4.5), cart + Vector2(9, side * 4.5), INK, 2.8)
		_stroke(cart + Vector2(-16, side * 4.5), cart + Vector2(9, side * 4.5), Color("#a99570"), 1.2)
	preload("res://view/battle/field_kit.gd").block(self,Rect2(cart - Vector2(10, 7), Vector2(20, 14)), INK)
	preload("res://view/battle/field_kit.gd").block(self,Rect2(cart - Vector2(9, 6), Vector2(18, 12)), Color("#717569"))
	for x in [-7, -2, 3, 8]:
		_stroke(cart + Vector2(x, -5), cart + Vector2(x, 5), Color("#454a41"), 1.2)
	_person(cart - Vector2(22.0, 0), 0, RAIL, HELMET, push, Task.PUSH, 1)
	var lift := smoothstep(0.1, 1.25, cycle)
	var unload := smoothstep(5.6, 6.78, cycle)
	var left := Vector2(350, 656)
	var right := Vector2(443, 669)
	_box(Vector2(324, 656))
	_box(Vector2(457, 656))
	_person(left, PI * (1.0 - 0.5 * lift + 0.5 * smoothstep(1.5, 3.1, cycle)), VEST, HELMET, 0, Task.LIFT,
			_window(cycle, 0, 1.75, 0.3))
	_person(right, PI * (1.0 + 0.5 * (unload - smoothstep(7.6, 9.1, cycle))), VEST, WHITE, 0, Task.LIFT,
			_window(cycle, 5.2, 7.65, 0.3))
	if cycle < 1.25:
		_box(left + Vector2.from_angle(PI * (1.0 - 0.5 * lift)) * 12)
	elif cycle < 5.6:
		_box(cart)
	elif cycle < 7.3:
		_box(right + Vector2.from_angle(PI * (1.0 + 0.5 * unload)) * 13)
	_person(Vector2(618, 673), PI + 0.36, RAIL, HELMET, 0, Task.POINT, _window(cycle, 6.6, 9.8))
