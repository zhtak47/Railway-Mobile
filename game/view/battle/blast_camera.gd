extends RefCounted
## One short impulse. BattleFx owns decay and clears the impulse on restore.
## Shots near the edge must never reveal the unpainted area outside the map.

static func impact(fx, sim, event: Dictionary, center: Vector2) -> void:
	if fx.low_effects:
		return
	var power := smoothstep(18.0, 78.0, float(event.get("splash_radius",0.0))) * 2.35
	if event.hit == "train":
		power = maxf(power, smoothstep(6.0, 26.0, float(event.get("damage",0.0))) * 1.2)
	if power <= 0.0 or not sim.is_visible(event.pos):
		return
	var distance := center.distance_to(event.pos)
	power *= 1.0 - smoothstep(100.0, 810.0, distance)
	if event.domain == "air":
		power *= 0.45
	# Several simultaneous hits should not stack into a hard cut.
	if power > fx.camera_kick.length():
		fx.camera_kick = Vector2.from_angle(event.angle) * power


static func offset(fx, active: bool, zoom: float, view: Rect2, bounds: Rect2) -> Vector2:
	if not active or fx.low_effects:
		fx.camera_kick = Vector2.ZERO
		return Vector2.ZERO
	var kick: Vector2 = fx.camera_kick.limit_length(3.0 / zoom)
	return kick.clamp((bounds.position - view.position).min(Vector2.ZERO),
		(bounds.end - view.end).max(Vector2.ZERO))
