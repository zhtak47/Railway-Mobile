extends Node2D

var clock := 0.0

const INK := Color("#162021")
const BOOT := Color("#292721")
const GLOVE := Color("#cbaa7a")
const KHAKI := Color("#62694b")
const RAIL := Color("#415465")
const VEST := Color("#bd6c31")
const STEWARD := Color("#283b4d")
const HELMET := Color("#e6bf62")
const WHITE := Color("#d7d4b6")
const SHADOW := Color("#17191861")
const UP := -PI * 0.5

enum Task { FREE, SALUTE, POINT, BOARD, PUSH, FLAG, LIFT }


func _stroke(a: Vector2, b: Vector2, c: Color, w: float) -> void:
	preload("res://view/battle/field_kit.gd").stroke(self,a, b, c, w, true)


# Reuse one soft-edged disk for the crew instead of tessellating every dot.
var _dot: GradientTexture2D

func _spot(p: Vector2, radius: float, c: Color) -> void:
	preload("res://view/battle/field_kit.gd").spot(self,p, radius, c, true, -1, true)


const Light := preload("res://view/battle/light_geometry.gd")
var solar_cast := Light.ORIGINAL

func _person(p: Vector2, angle: float, coat: Color, cap: Color, stride: float,
		job: Task = Task.FREE, action: float = 0.0) -> void:
	# Local +X is forward. Feet, free hands and shoulders counter-rotate about the spine.
	var breath := sin(clock * 2.45 + p.x * 0.17 + p.y * 0.12) * 0.32
	var turn := 0.085 * stride + 0.14 * breath
	if solar_cast.z<0.:
		_stroke(p + Vector2(0, 1), p + Vector2(8, 8), SHADOW, 9.0)
		_spot(p + Vector2(9.5, 9), 3.6, SHADOW)
	else:
		Light.person(self,p,solar_cast,8.)
	_spot(p + Vector2(1, 1), 6.4, Color("#191e214c"))
	draw_set_transform(p, angle)
	for side in [-1, 1]:
		var foot := Vector2(4.5 * stride * side, side * 2.7)
		_stroke(foot - Vector2(3, 0), foot + Vector2(2.8, 0), INK, 3.6)
		_stroke(foot - Vector2(2, 0), foot + Vector2(2.1, 0), BOOT.lightened(0.14), 2.3)
		_spot(foot + Vector2(2.1, 0), 1.15, BOOT)
	draw_set_transform(p, angle + turn)
	var front_hand := Vector2.ZERO
	for side in [-1, 1]:
		var shoulder := Vector2(0, 5.1 * side)
		var elbow := Vector2(-0.8 - 2.3 * stride * side, side * 6.3)
		var hand := Vector2(3.1 - 4.6 * stride * side, side * 6.45 + breath)
		var target := hand
		match job:
			Task.PUSH, Task.LIFT, Task.BOARD:
				target = Vector2(7.5, side * 4.5)
			Task.SALUTE:
				if side == 1:
					target = Vector2(3.9, 3.2)
					elbow.y += action * 2.5
			Task.POINT:
				if side == 1:
					target = Vector2(10.1, 4.5 + sin(clock * 5) * 1.5)
			Task.FLAG:
				if side == 1:
					target = Vector2(4.3 + 2.8 * sin(clock * 5.2), 8.8)
		hand = hand.lerp(target, action)
		elbow.x = lerpf(elbow.x, hand.x * 0.52, action)
		_stroke(shoulder, elbow, INK, 4.1)
		_stroke(elbow, hand, INK, 3.2)
		_stroke(shoulder, elbow, coat, 2.85)
		_stroke(elbow, hand, RAIL if coat == VEST else coat.lightened(0.14), 2.0)
		_spot(hand, 1.65, INK)
		_spot(hand, 1.13, WHITE if job == Task.FLAG else GLOVE)
		if side == 1:
			front_hand = hand
	_stroke(Vector2(0, -5.25), Vector2(0, 5.25), INK, 7.8)
	_stroke(Vector2(0, -5.0), Vector2(0, 5.0), coat, 6.25)
	_stroke(Vector2(-2.25, -4.9), Vector2(-2.25, 4.9), coat.darkened(0.38), 1.7)
	for side in [-1, 1]:
		var y: float = 4.35 * side
		_stroke(Vector2(-2.6, y), Vector2(2.3, y), WHITE if coat == VEST else coat.lightened(0.36), 1.15)
	if coat == KHAKI:
		preload("res://view/battle/field_kit.gd").block(self,Rect2(-5.3, -3.9, 3.8, 7.8), INK)
		preload("res://view/battle/field_kit.gd").block(self,Rect2(-4.6, -3.2, 2.5, 6.4), Color("#897d59"))
		_stroke(Vector2(-4, -2.7), Vector2(-4, 2.7), Color("#afa27c"), 0.8)
	if job == Task.BOARD:
		preload("res://view/battle/field_kit.gd").block(self,Rect2(4.7, -4.8, 6.2, 9.6), BOOT)
		preload("res://view/battle/field_kit.gd").block(self,Rect2(5.4, -4, 4.8, 8), WHITE)
		for row in [6.7, 8.1, 9.3]:
			_stroke(Vector2(row, -2.6), Vector2(row, 2.2), Color("#736e5c"), 0.6)
	# Brim, neck shadow and a small upper-left highlight preserve the top view on turns.
	var head := Vector2(0.65 + breath, -stride * 0.36)
	_spot(head, 4.0, INK)
	_spot(head + Vector2(2, 0), 2.6, GLOVE.darkened(0.2))
	_stroke(head + Vector2(3.65, -2.25), head + Vector2(3.65, 2.25), INK, 2.0)
	_spot(head, 3.32, cap.darkened(0.3))
	_spot(head + Vector2(-0.45, -0.45).rotated(-angle), 2.92, cap)
	_spot(head + Vector2(-1.2, -1.2).rotated(-angle), 1.38, cap.lightened(0.3))
	if coat == STEWARD:
		_stroke(head + Vector2(2, -2.5), head + Vector2(2, 2.5), Color("#c54b35"), 1.15)
	if job == Task.FLAG and action > 0.01:
		_flag(front_hand, action)
	draw_set_transform(Vector2.ZERO)


func _flag(hand: Vector2, lift: float) -> void:
	var wave := sin(clock * 5.2)
	var along := Vector2.from_angle(lerpf(1.75, 1.34 + wave * 0.63, lift))
	var tip := hand + 13.0 * along
	var edge := hand + 5.3 * along
	var flutter := Vector2(-7.6 + 0.9 * sin(clock * 11), 1.8 * cos(clock * 8))
	_stroke(hand - 2 * along, tip + along, INK, 2.1)
	_stroke(hand - 2 * along, tip + along, Color("#e4c88b"), 1.15)
	var fold := (edge + tip) * 0.5 + flutter + Vector2(1.7, 0.3)
	var cloth := PackedVector2Array([edge, tip, tip + flutter, fold, edge + flutter])
	draw_colored_polygon(cloth, Color("#299354"))
	_stroke(edge, tip, Color("#8eda75"), 1.45)
	_stroke(edge + flutter, fold, Color("#11583f"), 1.25)
	_stroke(tip, tip + flutter, Color("#5ebf63"), 1.05)
