extends RefCounted
## R05-D1/D2: shared active-end train lamp pose and draw helpers.
## Pure static geometry; draw() only issues CanvasItem draw commands into the
## caller's canvas. No scene nodes are created, no sim fields are written and
## no TIME/real clock is used. Intended to be called from CanvasItem._draw().

const DEFAULT_CAR_LENGTH := 120.0
const BEAM_LENGTH_FACTOR := 2.65
const BEAM_HALF_WIDTH_FACTOR := 0.29

static var _cone_texture: ImageTexture = null
static var _glow_texture: ImageTexture = null


static func _member(obj, key: String, fallback = null):
	if obj == null:
		return fallback
	if obj is Dictionary:
		return obj.get(key, fallback)
	if not is_instance_valid(obj):
		return fallback
	var value: Variant = obj.get(key)
	return fallback if value == null else value


static func _fallback_loco(player, cars: Array) -> Dictionary:
	if cars.is_empty():
		return {}
	if bool(_member(player, "rear_cab", false)):
		for car in cars:
			if car is Dictionary and bool(car.get("faces_back", false)):
				return car
	for car in cars:
		if car is Dictionary and String(car.get("kind", "")) == "loco":
			return car
	return {}


static func _active_loco(player) -> Dictionary:
	if player == null:
		return {}
	if player is Dictionary:
		var cars_value: Variant = player.get("cars", [])
		if not (cars_value is Array):
			return {}
		return _fallback_loco(player, cars_value)
	if not is_instance_valid(player):
		return {}
	if player.has_method("driving_loco"):
		var driving: Variant = player.driving_loco()
		if driving is Dictionary and not (driving as Dictionary).is_empty():
			return driving
	var cars: Variant = _member(player, "cars", [])
	if not (cars is Array):
		return {}
	return _fallback_loco(player, cars)


static func _locate(player, graph, u_value: float, fallback: Vector2) -> Vector2:
	if graph != null and is_instance_valid(player) and player.has_method("locate_u") and is_finite(u_value):
		var located: Variant = player.locate_u(graph, u_value)
		if located is Dictionary:
			var point: Variant = located.get("pos")
			if point is Vector2:
				return point
	return fallback


static func _total_length(cars: Array) -> float:
	var total := 0.0
	for i in range(cars.size()):
		var car: Dictionary = cars[i]
		total += maxf(0.0, float(car.get("length", 0.0)))
		if i < cars.size() - 1:
			total += maxf(0.0, float(car.get("coupler_gap", 10.0)))
	return total


## Returns {} when there is no valid locomotive/pose. No sim state is changed.
## direction is unit length, origin is the active cab nose rail point, tail is
## the opposite extreme of the whole player consist (for the dark-red marker).
static func pose(sim) -> Dictionary:
	if sim == null:
		return {}
	var player: Variant = _member(sim, "player")
	if player == null:
		return {}
	var cars_value: Variant = _member(player, "cars", [])
	if not (cars_value is Array) or (cars_value as Array).is_empty():
		return {}
	var cars: Array = cars_value
	var loco: Dictionary = _active_loco(player)
	if loco.is_empty():
		return {}
	var length: float = float(loco.get("length", DEFAULT_CAR_LENGTH))
	if not is_finite(length) or length <= 0.0:
		return {}
	var angle_value: Variant = loco.get("angle", 0.0)
	if not (angle_value is float or angle_value is int) or not is_finite(float(angle_value)):
		return {}
	var direction: Vector2 = Vector2.from_angle(float(angle_value))
	if direction.length_squared() < 0.000001:
		return {}
	direction = direction.normalized()
	var facing_back: bool = bool(loco.get("faces_back", false))
	var center: Vector2 = loco.get("pos", Vector2.ZERO)
	if not (center is Vector2) or not is_finite(center.x) or not is_finite(center.y):
		return {}

	var graph: Variant = _member(sim, "graph")
	var has_rail_u: bool = loco.has("front_u") and loco.has("rear_u")
	var nose_u: float = float(loco.get("rear_u", 0.0)) if facing_back else float(loco.get("front_u", 0.0))
	var fallback_origin: Vector2 = center + direction * (length * 0.5)
	var origin: Vector2 = _locate(player, graph, nose_u, fallback_origin) if has_rail_u else fallback_origin
	if not is_finite(origin.x) or not is_finite(origin.y):
		return {}

	# The opposite end of the entire occupied train, not the other end of the
	# driving locomotive. This is the only position used for the tail marker.
	var total_length: float = _total_length(cars)
	var front_u: float = float(_member(player, "front_bumper_u", 0.0))
	var rear_u: float = front_u - total_length
	if not (player is Dictionary) and is_instance_valid(player) and player.has_method("rear_bumper_u"):
		rear_u = float(player.rear_bumper_u())
	var tail_u: float = front_u if facing_back else rear_u
	var tail_fallback: Vector2 = origin - direction * total_length if facing_back else center - direction * (length * 0.5 + maxf(0.0, total_length - length))
	var tail: Vector2 = _locate(player, graph, tail_u, tail_fallback) if not (player is Dictionary) and is_instance_valid(player) and player.has_method("rear_bumper_u") else tail_fallback
	if not is_finite(tail.x) or not is_finite(tail.y):
		return {}

	var active_id: String = String(loco.get("instance_id", ""))
	if active_id.is_empty():
		active_id = String(loco.get("catalog_id", "loco"))
	return {
		"active_id": active_id,
		"origin": origin,
		"direction": direction,
		"tail": tail,
		"length": length,
		"rear_cab": bool(_member(player, "rear_cab", false)),
		"total_length": total_length,
		"faces_back": facing_back,
	}


static func _cone_image() -> ImageTexture:
	if _cone_texture != null:
		return _cone_texture
	var width := 128
	var height := 64
	var image := Image.create(width, height, false, Image.FORMAT_RGBA8)
	for y in height:
		var across: float = (float(y) + 0.5) / float(height) * 2.0 - 1.0
		for x in width:
			var along: float = (float(x) + 0.5) / float(width)
			var half_width: float = 0.041 + 0.95 * pow(along, 0.84)
			var lateral: float = clampf(1.0 - absf(across) / half_width, 0.0, 1.0)
			var alpha: float = (1.0 - smoothstep(0.04, 1.0, along)) * smoothstep(0.0, 0.035, along) * smoothstep(0.0, 0.92, lateral)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(alpha, 0.0, 1.0)))
	_cone_texture = ImageTexture.create_from_image(image)
	return _cone_texture


static func glow_texture() -> ImageTexture:
	if _glow_texture != null:
		return _glow_texture
	var size := 64
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		var v: float = (float(y) + 0.5) / float(size) * 2.0 - 1.0
		for x in size:
			var u: float = (float(x) + 0.5) / float(size) * 2.0 - 1.0
			var radius: float = sqrt(u * u + v * v)
			var alpha: float = pow(clampf(1.0 - radius, 0.0, 1.0), 2.2)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	_glow_texture = ImageTexture.create_from_image(image)
	return _glow_texture


## Pure render plan: lets callers/tests verify zero draws and inspect the one
## beam without a GPU. draw() consumes exactly this plan.
static func draw_plan(sim, intensity: float, reduced: bool = false) -> Array:
	if sim == null or not is_finite(intensity) or intensity <= 0.0:
		return []
	if String(_member(sim, "phase", "")) != "playing":
		return []
	var pose_data: Dictionary = pose(sim)
	if pose_data.is_empty():
		return []
	var level: float = clampf(intensity, 0.0, 1.0)
	if level <= 0.0:
		return []
	var origin: Vector2 = pose_data.origin
	var direction: Vector2 = pose_data.direction
	var tail: Vector2 = pose_data.tail
	var length: float = maxf(40.0, float(pose_data.get("length", DEFAULT_CAR_LENGTH)))
	var beam_length: float = clampf(length * BEAM_LENGTH_FACTOR, 230.0, 480.0)
	if reduced:
		beam_length *= 0.78
	var half_height: float = maxf(18.0, beam_length * BEAM_HALF_WIDTH_FACTOR)
	var core_radius: float = clampf(length * 0.105, 9.0, 19.0)
	var tail_radius: float = clampf(length * 0.095, 9.0, 17.0)
	var plan: Array = []
	if not reduced:
		var halo_radius: float = tail_radius * 3.1
		plan.append({"kind":"tail_glow", "texture":"glow", "origin":tail, "rotation":0.0,
			"rect":Rect2(-halo_radius, -halo_radius, halo_radius * 2.0, halo_radius * 2.0),
			"color":Color(0.58, 0.045, 0.032, 0.30 * level)})
	plan.append({"kind":"tail_core", "texture":"glow", "origin":tail, "rotation":0.0,
		"rect":Rect2(-tail_radius, -tail_radius, tail_radius * 2.0, tail_radius * 2.0),
		"color":Color(0.43, 0.028, 0.022, 0.72 * level)})
	if not reduced:
		var halo: float = core_radius * 2.65
		plan.append({"kind":"core_halo", "texture":"glow", "origin":origin, "rotation":0.0,
			"rect":Rect2(-halo, -halo, halo * 2.0, halo * 2.0),
			"color":Color(1.0, 0.76, 0.43, 0.24 * level)})
	plan.append({"kind":"beam", "texture":"cone", "origin":origin, "rotation":direction.angle(),
		"rect":Rect2(0.0, -half_height, beam_length, half_height * 2.0),
		"color":Color(1.0, 0.795, 0.485, (0.39 if reduced else 0.54) * level)})
	plan.append({"kind":"core_hot", "texture":"glow", "origin":origin, "rotation":0.0,
		"rect":Rect2(-core_radius, -core_radius, core_radius * 2.0, core_radius * 2.0),
		"color":Color(1.0, 0.93, 0.69, (0.56 if reduced else 0.70) * level)})
	return plan


## Must be called inside CanvasItem._draw() (or another draw-notification
## callback). The canvas is expected to own the additive blend material; this
## function never changes material, blend mode, visibility or tree structure.
static func draw(canvas: Node2D, sim, intensity: float, reduced: bool = false, campaign = null, soft := false) -> void:
	if canvas == null or not is_instance_valid(canvas):
		return
	var plan: Array = draw_plan(sim, intensity, reduced)
	if plan.is_empty():
		return
	var cone: Texture2D = _cone_image()
	var glow: Texture2D = glow_texture()
	for item: Dictionary in plan:
		var texture: Texture2D = cone if String(item.get("texture", "")) == "cone" else glow
		var at: Vector2 = item.get("origin", Vector2.ZERO)
		var angle: float = float(item.get("rotation", 0.0))
		var rectangle: Rect2 = item.get("rect", Rect2())
		var color: Color = item.get("color", Color.WHITE)
		canvas.draw_set_transform(at, angle, Vector2.ONE)
		if campaign!=null and item.kind=="beam":
			var axis := Vector2.from_angle(angle)
			var walls := preload("res://view/battle/light_geometry.gd").near(campaign,at,axis,rectangle.size.x)
			if not walls.is_empty():
				var layers := preload("res://view/battle/beam_clip.gd").build(at,axis,rectangle.size.x,rectangle.size.y*.5,walls,soft and walls.size()<=3)
				if not layers.is_empty():
					for layer:Dictionary in layers:
						if layer.points.size()>=3:
							canvas.draw_colored_polygon(layer.points,Color(color,color.a*layer.weight),layer.uv,cone)
					continue
		canvas.draw_texture_rect(texture, rectangle, false, color)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
