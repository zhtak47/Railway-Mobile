extends RefCounted

const Kit := preload("res://view/battle/field_kit.gd")
const Mounts := preload("res://view/battle/battle_mounts.gd")
const Motion := preload("res://view/battle/enemy_motion.gd")
const Light := preload("res://view/battle/light_geometry.gd")
# Only the fuselage of our tandem-rotor model. The rotors turn independently.
const HULL := preload("res://assets/sprites/enemy_c55_body.png")
const BODY := Rect2(38, 84, 121, 33)
const DECK := Rect2(-60, -16, 121, 33)


static func draw(canvas, sim, atlas: SpriteAtlasCache, sun := Light.ORIGINAL, materials := true) -> void:
	var order: Dictionary = sim.air_order
	if order.is_empty():
		return
	var landing: Dictionary = sim.air_drop_pose()
	if landing.is_empty():
		return
	var outbound: bool = order.stage == "outbound"
	var angle: float = landing.angle
	var target: Vector2 = landing.pos
	if not outbound:
		var accent := Kit.LIME if order.stage == "lowering" else Kit.GOLD
		_brackets(canvas, target, angle, Kit.WARNING if order.reason != "" else accent)
	if order.stage == "reserved":
		return
	var pose := _pose(target, angle, order, sim.sim_time)
	var air: Vector2 = pose.air
	var cargo: Vector2 = pose.cargo
	var axis := Vector2.RIGHT.rotated(angle)
	var lift := Vector2.UP.rotated(angle)
	var ground: Vector2 = pose.ground
	var strength := 1.0 if sun.z < 0.0 else sun.z
	if strength > 0.0:
		var cast := Motion.Air.cast_offset(sun,air.distance_to(ground)*.4)
		canvas.draw_set_transform(ground + cast, angle)
		canvas.draw_texture_rect_region(HULL, DECK, BODY, Color(0, 0, 0, 0.31*strength))
		for end: int in [-1, 1]:
			canvas.draw_circle(Vector2(36 * end, 0), 44, Color("#0b0e141a")*Color(1,1,1,strength))
		canvas.draw_set_transform(Vector2.ZERO)
	if not outbound:
		if sun.z < 0.0:
			canvas._draw_unit_sheet("wagon_1slot", ground + Vector2(15,17)*pose.height, angle, true, Color.WHITE)
		else:
			# Approach the low wagon's underframe height at the attachment frame.
			var contact := 1.0 - smoothstep(0.,.14,pose.height)
			if contact > 0.0:
				canvas._draw_unit_sheet("wagon_1slot",ground,angle,false,Color(.04,.04,.05,.54*contact))
			if strength > 0.0:
				var cast: Vector2 = Vector2(sun.x,sun.y)*(2.75+16.0*pose.height)
				canvas._draw_unit_sheet("wagon_1slot",ground+cast,angle,false,Color(.05,.06,.08,.36*strength))
		canvas._draw_unit_sheet("wagon_1slot", cargo, angle, false, Color.WHITE)
		var scale := Mounts.draw_delivery(canvas, order.turret_id, cargo, angle, sim.bundle)
		atlas.draw_turret(canvas, order.turret_id, cargo, angle, Color.WHITE, scale, "", 0.0, sun, materials)
		for end: int in [-1, 1]:
			var anchor := air + axis * end * 22.0
			for side: int in [-1, 1]:
				var hook := cargo + axis * end * 33.0 + lift * side * 14.0
				canvas.draw_line(anchor, hook, Color("#101616"), 2.8, true)
				canvas.draw_line(anchor, hook, Color("#c6bd98"), 1.0, true)
				canvas.draw_circle(hook, 2.5, Kit.GOLD, true, -1, true)
	_carrier(canvas, air, angle, sim.sim_time, sun)


# The winch can wait over a blocked track. Aircraft motion still uses the simulation
# clock, while only the order's progress controls landing and departure.
static func _pose(target: Vector2, angle: float, order: Dictionary, clock: float) -> Dictionary:
	var t: float = order.elapsed
	# Start and finish outside the widest normal view (0.58 zoom).
	var approach := clampf((5.0 - t) * 0.25, 0.0, 1.0)
	var leaving := (t - 8.0) * 0.5 if order.stage == "outbound" else 0.0
	approach *= approach
	leaving *= leaving
	var height := 1.0 - smoothstep(6.0, 8.0, t)
	var ground := target + Vector2(1660.0 * (leaving - approach), -426.0 * (leaving + approach)).rotated(angle)
	var sway := Vector2(4.5 * sin(clock * 3.0), -48.0 + 2.0 * cos(clock * 4.0))
	var air := ground + Vector2(0, -89 - 20 * approach + 2.0 * sin(clock * 3.2)).rotated(angle)
	return {"ground":ground, "air":air, "cargo":ground + sway.rotated(angle) * height, "height":height}


static func _brackets(c: CanvasItem, target: Vector2, angle: float, accent: Color) -> void:
	c.draw_set_transform(target, angle)
	for x: int in [-1, 1]:
		for y: int in [-1, 1]:
			var corner := PackedVector2Array([Vector2(32*x, 24*y), Vector2(44*x, 24*y), Vector2(44*x, 14*y)])
			c.draw_polyline(corner, Kit.INK, 5.0, true)
			c.draw_polyline(corner, accent, 2.0, true)
	c.draw_set_transform(Vector2.ZERO)


static func _carrier(c: CanvasItem, pos: Vector2, angle: float, clock: float, sun: Vector3) -> void:
	c.draw_set_transform(pos, angle)
	Motion.lit_region(c, HULL, DECK, BODY, Color(0.64, 1.14, 0.94), angle, sun)
	Motion.lit_region(c, HULL, Rect2(-27, -12, 51, 24), Rect2(71, 88, 51, 24), Color.WHITE, angle, sun)
	c.draw_rect(Rect2(43, -8, 12, 16), Color("#283640b5"))
	c.draw_line(Vector2(44, -7), Vector2(53,-7), Color("#c4d3ca"), 1.0, true)
	for end: int in [-1, 1]:
		# Ivory ID bands and amber navigation lamps distinguish the friendly lift.
		c.draw_rect(Rect2(28 * end - 2, -15, 4, 30), Color("#e7e2bfcb"))
		c.draw_rect(Rect2(-22, 16 * end - 2, 44, 4), Kit.INK)
		c.draw_rect(Rect2(-21, 16 * end - 1, 42, 2), Color("#969676"))
		c.draw_circle(Vector2(0, 16 * end), 2.0, Kit.GOLD, true, -1, true)
		var hub := Vector2(-38 if end < 0 else 34, 0)
		c.draw_circle(hub, 6.5, Color("#32352b"), true, -1, true)
		c.draw_circle(hub, 44.0, Color("#101a1e22"), true, -1, true)
		for i in 3:
			var phase := end * clock * 22.4 + i * TAU / 3.0
			var blade := Vector2.RIGHT.rotated(phase)
			c.draw_arc(hub, 42.0, phase - 0.44 * end, phase, 7, Color("#d6cda45c"), 3.0, true)
			c.draw_line(hub, hub + blade * 43.0, Color("#12191fd4"), 3.1, true)
			c.draw_line(hub + blade * 37.0, hub + blade * 43.0, Color("#efdd99d9"), 2.0, true)
		Kit.screw(c, hub)
	c.draw_set_transform(Vector2.ZERO)
