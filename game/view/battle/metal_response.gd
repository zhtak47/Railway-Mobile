extends RefCounted
## RW050 R12: local metal response and sun shadow plans.
##
## Pure, stateless render geometry lives here. The only retained state is the
## process-local whitelist below. Nothing is written to the simulation, save
## files or assets. sun(hour, policy) keeps its R03 contract:
##   xy = shadow offset per unit height, z = direct strength (<0 original art,
##   0 no sun). Heading is the same angle passed to draw_set_transform().

const HIGHLIGHT := Color(1.0, 0.88, 0.66)
const SHADE := Color(0.035, 0.042, 0.058)
const LOW := ["wagon_1slot", "wagon_2slot", "wagon_3slot", "wagon_steel", "wagon_shield", "wagon_pipe"]
const TURRET_SHADOW_HEIGHT := 0.46

const ENGINES := [
	"loco_saddle", "loco_frog", "loco_rhino", "loco_express",
	"loco_wren", "loco_foundry", "loco_merlin", "loco_titan",
	"loco_badger", "loco_pine", "loco_comet", "loco_arrow",
	"loco_harrier", "loco_tide", "loco_basalt", "loco_stride",
	"loco_c11", "loco_js", "loco_d51", "loco_br52",
	"loco_p36", "loco_j611", "loco_ad60", "loco_bigboy",
	"loco_tem18", "loco_dd51", "loco_f7", "loco_v200",
	"loco_df11", "loco_class66", "loco_es44", "loco_te116",
	"loco_ce68", "loco_ss1", "loco_ef81", "loco_bb7200", "loco_br103",
	"loco_gg1", "loco_ss4g", "loco_ep20", "loco_taurus", "loco_dm3"
]

const WAGONS := [
	"wagon_1slot", "wagon_2slot", "wagon_3slot", "wagon_repair",
	"mission_passenger", "mission_armed_passenger", "mission_oil_tank", "mission_tank_carrier",
	"wagon_coal", "wagon_tender", "wagon_condense", "wagon_diesel", "wagon_bowser",
	"wagon_pump", "wagon_generator", "wagon_battery", "wagon_turbine", "wagon_grain",
	"wagon_timber", "wagon_ore", "wagon_steel", "wagon_reefer", "wagon_cement", "wagon_pipe",
	"wagon_mail", "wagon_transformer", "wagon_parcel", "wagon_milk", "wagon_fruit",
	"wagon_textile", "wagon_copper", "wagon_glass", "wagon_vehicle", "wagon_container",
	"wagon_vault", "wagon_workshop", "wagon_crane", "wagon_medic", "wagon_tractor",
	"wagon_brake", "wagon_radio", "wagon_scout", "wagon_depot", "wagon_recovery",
	"wagon_guard", "wagon_escort", "wagon_citadel", "wagon_twin", "wagon_bastion",
	"wagon_line", "wagon_shield", "wagon_command", "wagon_fort"
]

const TURRETS := [
	"turret_mg", "turret_cannon", "turret_flak", "turret_twin_cannon",
	"turret_bunker_buster", "turret_heavy_howitzer", "turret_wren", "turret_escort",
	"turret_tail", "turret_shard", "turret_star", "turret_kite", "turret_wind",
	"turret_cloud", "turret_anvil", "turret_hammer", "turret_echo", "turret_demolisher",
	"turret_quarry", "turret_breaker", "turret_beacon", "turret_signal", "turret_jam",
	"turret_shunt", "turret_link", "turret_medic", "turret_patch", "turret_dynamo",
	"turret_rescue", "turret_drum", "turret_rivet", "turret_pace", "turret_hunter", "turret_bell"
]

# Half of the visible top-view width in world units. These follow the native
# painted footprint (the atlas cell is padded); fallback is the 38 px wagon.
const WIDTHS := {
	"loco_saddle": 17.0, "loco_frog": 18.0, "loco_rhino": 22.0, "loco_express": 16.5,
	"loco_wren": 18.0, "loco_foundry": 20.0, "loco_merlin": 19.0, "loco_titan": 20.0,
	"loco_badger": 19.0, "loco_pine": 20.0, "loco_comet": 19.0, "loco_arrow": 19.0,
	"loco_harrier": 20.0, "loco_tide": 19.0, "loco_basalt": 20.5, "loco_stride": 20.5,
	"loco_c11": 18.0, "loco_js": 19.0, "loco_d51": 18.5, "loco_br52": 19.0,
	"loco_p36": 19.5, "loco_j611": 19.5, "loco_ad60": 20.5, "loco_bigboy": 21.0,
	"loco_tem18": 18.5, "loco_dd51": 18.5, "loco_f7": 19.0, "loco_v200": 19.0,
	"loco_df11": 19.0, "loco_class66": 19.5, "loco_es44": 20.5, "loco_te116": 20.0,
	# New electric roof footprints: half of the specified full width, flat roofs.
	"loco_ce68": 19.0, "loco_ss1": 19.5, "loco_ef81": 18.5, "loco_bb7200": 19.0,
	"loco_br103": 19.5, "loco_gg1": 20.0, "loco_ss4g": 20.5, "loco_ep20": 19.5,
	"loco_taurus": 19.0, "loco_dm3": 21.0,
	"wagon_1slot": 17.0, "wagon_2slot": 19.0, "wagon_3slot": 20.0,
	"mission_passenger": 18.0, "mission_armed_passenger": 18.0,
	"mission_oil_tank": 15.0, "mission_tank_carrier": 19.0,
	"wagon_coal": 19.0, "wagon_crane": 21.0
}

# Curved longitudinal bodies, as fractions of the native half-length:
# [start, end]. Boiler ranges stop at the cab; tank ranges stop short of
# their end saddles. Everything else uses a flat, bevel-lit roof.
const CURVED := {
	"loco_saddle": [-0.46, 0.88],
	"loco_wren": [-0.44, 0.88],
	"loco_foundry": [-0.15, 0.91],
	"loco_merlin": [-0.80, 0.91],
	"loco_titan": [-0.58, 0.88],
	# New steam. Ranges cover the boiler/casing only: the rear cab and tender,
	# and the Garratt front water tank, stay on the flat roof treatment.
	"loco_c11": [-0.28, 0.81],
	"loco_js": [-0.10, 0.88],
	"loco_d51": [-0.12, 0.89],
	"loco_br52": [-0.05, 0.88],
	"loco_p36": [-0.14, 0.91],
	"loco_j611": [-0.13, 0.92],
	"loco_ad60": [-0.21, 0.42],
	"loco_bigboy": [-0.27, 0.79],
	"mission_oil_tank": [-0.90, 0.90],
	"wagon_diesel": [-0.82, 0.82],
	"wagon_milk": [-0.88, 0.88],
	"wagon_bowser": [-0.86, 0.86],
	"wagon_cement": [-0.84, 0.84]
}

static var _known: Dictionary = {}
static var _revoked: Dictionary = {}
static var _band: ImageTexture = null


static func _ensure_known() -> void:
	if not _known.is_empty():
		return
	for id: String in ENGINES:
		_known[id] = true
	for id: String in WAGONS:
		_known[id] = true
	for id: String in TURRETS:
		_known[id] = true


static func is_known(id: String) -> bool:
	_ensure_known()
	return _known.has(id)


## A closed whitelist: modded or misspelled IDs never receive dynamic light.
static func is_enabled(id: String) -> bool:
	_ensure_known()
	return _known.has(id) and not _revoked.has(id)


## Revoke one asset's dynamic metal material. The base artwork is untouched
## by this module, so the caller's normal texture draw keeps working.
static func revoke(id: String) -> bool:
	_ensure_known()
	if not _known.has(id):
		return false
	_revoked[id] = true
	return true


static func restore(id: String) -> bool:
	_ensure_known()
	if not _known.has(id):
		return false
	_revoked.erase(id)
	return true


static func set_enabled(id: String, enabled: bool) -> bool:
	return restore(id) if enabled else revoke(id)


static func reset_whitelist() -> void:
	_revoked.clear()


static func revoked_ids() -> PackedStringArray:
	var keys: Array = _revoked.keys()
	keys.sort()
	return PackedStringArray(keys)


static func known_ids() -> PackedStringArray:
	_ensure_known()
	return PackedStringArray(_known.keys())


## Local-space vector pointing toward the sun. The shadow travel is sun.xy,
## hence the minus sign; z is kept as one unit of height for N.L math.
static func light_local(sun: Vector3, heading: float) -> Vector3:
	var toward := Vector2(-sun.x, -sun.y).rotated(-heading)
	return Vector3(toward.x, toward.y, 1.0)


static func _live(sun: Vector3, enabled: bool) -> bool:
	return enabled and sun.z > 0.0 and is_finite(sun.x) and is_finite(sun.y) and is_finite(sun.z)


static func _entry(kind: String, center: Vector2, rotation: float, size: Vector2, color: Color) -> Dictionary:
	return {"kind": kind, "shape": "band", "center": center, "rotation": rotation, "size": size, "color": color}


static func _tone(base: Color, alpha: float) -> Color:
	var color := base
	color.a = alpha
	return color


## Return a small draw plan in the car's local space. At most three soft bands:
## one lit ridge, one narrow sheen, one cool leeward shade. No assets or large
## textures are generated per car.
static func train_plan(id: String, half_length: float, heading: float, sun: Vector3, enabled: bool = true) -> Array:
	if not _live(sun, enabled) or not is_enabled(id):
		return []
	if not is_finite(half_length) or not is_finite(heading) or half_length <= 0.0:
		return []
	var power := clampf(sun.z, 0.0, 1.0)
	var light := light_local(sun, heading)
	if CURVED.has(id):
		return _curved_plan(id, half_length, light, power)
	return _roof_plan(id, half_length, light, power)


static func _curved_plan(id: String, half_length: float, light: Vector3, power: float) -> Array:
	var span: Array = CURVED[id]
	var radius := maxf(3.0, float(WIDTHS.get(id, 19.0)) - 1.8)
	var plane := sqrt(light.y * light.y + light.z * light.z)
	var total := sqrt(light.x * light.x + plane * plane)
	var facing := plane / maxf(0.0001, total)
	# A cylinder's cross-section can be edge-on to the sun. Keep a modest
	# top-facing floor so the lit ridge never disappears completely.
	var lit := clampf(0.36 + 0.64 * facing, 0.0, 1.0)
	var shift := clampf(light.y / maxf(0.0001, plane), -0.68, 0.68)
	var x0 := float(span[0]) * half_length
	var x1 := float(span[1]) * half_length
	if x1 <= x0:
		x0 = -half_length * 0.86
		x1 = half_length * 0.86
	var center_x := (x0 + x1) * 0.5
	var length := maxf(6.0, x1 - x0)
	var ridge_y := shift * radius
	var out: Array = []
	out.append(_entry("highlight", Vector2(center_x, ridge_y), 0.0,
		Vector2(length * 0.96, clampf(radius * 0.64, 4.8, 10.0)),
		_tone(HIGHLIGHT, 0.17 * lit * power)))
	out.append(_entry("sheen", Vector2(center_x, ridge_y), 0.0,
		Vector2(length * 0.82, clampf(radius * 0.28, 2.8, 4.6)),
		_tone(HIGHLIGHT, 0.055 * lit * power)))
	# When the sun is aligned with the train axis both sides are equally lit;
	# skip an invented shade there instead of putting dark over the ridge.
	if absf(shift) > 0.06:
		out.append(_entry("shade", Vector2(center_x, -ridge_y * 0.86), 0.0,
			Vector2(length * 0.98, clampf(radius * 0.58, 4.4, 9.0)),
			_tone(SHADE, 0.19 * lit * power)))
	return out


static func _roof_plan(id: String, half_length: float, light: Vector3, power: float) -> Array:
	var half_x := maxf(6.0, half_length - 1.4)
	var half_y := maxf(7.0, float(WIDTHS.get(id, 19.0)) - 1.0)
	var ax := absf(light.x)
	var ay := absf(light.y)
	var total_xy := ax + ay
	if total_xy < 0.00001:
		return []
	var use_y := ay >= ax
	var component := light.y if use_y else light.x
	var side := 1.0 if component >= 0.0 else -1.0
	var weight := (ay if use_y else ax) / total_xy
	var roof_facing := light.z / maxf(0.0001, sqrt(light.x * light.x + light.y * light.y + light.z * light.z))
	var lit := clampf(0.52 + 0.48 * roof_facing, 0.0, 1.0) * (0.72 + 0.28 * weight)
	var out: Array = []
	# Inset both the strip and its length. The painted ends and corners are
	# rounded, so keeping the strip in the central bevel prevents light from
	# leaking past the original contour.
	if use_y:
		var edge := half_y - 2.2
		var along := maxf(4.0, half_x - 3.2)
		out.append(_entry("highlight", Vector2(0.0, side * edge), 0.0,
			Vector2(maxf(7.0, along * 2.0), 4.2), _tone(HIGHLIGHT, 0.145 * lit * power)))
		out.append(_entry("shade", Vector2(0.0, -side * edge), 0.0,
			Vector2(maxf(6.0, along * 2.0 - 1.0), 4.4), _tone(SHADE, 0.16 * lit * power)))
	else:
		var edge_x := half_x - 3.0
		var across := maxf(6.0, half_y * 0.52)
		out.append(_entry("highlight", Vector2(side * edge_x, 0.0), PI * 0.5,
			Vector2(across * 2.0, 3.8), _tone(HIGHLIGHT, 0.145 * lit * power)))
		out.append(_entry("shade", Vector2(-side * edge_x, 0.0), PI * 0.5,
			Vector2(maxf(6.0, across * 2.0 - 1.2), 4.0), _tone(SHADE, 0.16 * lit * power)))
	return out


## Gunhouse plan. trim is the dictionary returned by turret_livery.make().
## The two soft lobes sit on the lit/leeward rim and deliberately leave the
## central aiming mark clear. At most two bands are emitted.
static func turret_plan(trim: Dictionary, heading: float, sun: Vector3, enabled: bool = true) -> Array:
	var id := String(trim.get("id", ""))
	if not _live(sun, enabled) or not is_enabled(id) or not is_finite(heading):
		return []
	var radius := float(trim.get("radius", 0.0))
	if radius <= 0.0 or not is_finite(radius):
		return []
	var light := light_local(sun, heading)
	var flat := Vector2(light.x, light.y)
	var flat_length := flat.length()
	if flat_length < 0.00001:
		return []
	var direction := flat / flat_length
	var total := sqrt(flat_length * flat_length + light.z * light.z)
	var lit := clampf(0.50 + 0.50 * (light.z / maxf(0.0001, total)), 0.0, 1.0)
	var power := clampf(sun.z, 0.0, 1.0)
	var dome := radius * 0.72
	# Rotate with the local sun. Both lobes stay inside the dome and stop
	# more than 0.17 R from the pivot, protecting the original sight/aim point.
	var angle := direction.angle()
	var out: Array = []
	out.append(_entry("highlight", direction * dome * 0.60, angle,
		Vector2(dome * 0.72, dome * 0.44), _tone(HIGHLIGHT, 0.18 * lit * power)))
	out.append(_entry("shade", -direction * dome * 0.58, angle,
		Vector2(dome * 0.68, dome * 0.40), _tone(SHADE, 0.16 * lit * power)))
	return out


## Sun shadows for the car. Offsets are world-space (xy is per unit height);
## only the texture rectangle rotates with the car. Kind "cast" is absent at
## night, and F9 (negative z) returns the legacy contact footprint only.
static func shadow_height(id: String) -> float:
	if id.begins_with("loco_"):
		return 5.1
	if id in LOW:
		return 2.75
	return 4.3


static func train_shadow_plan(car: Dictionary, sun: Vector3, reduced: bool = false) -> Array:
	var id := String(car.get("catalog_id", ""))
	var half := float(car.get("length", 0.0)) * 0.5
	var angle := float(car.get("angle", 0.0))
	var width := 13.7 if id in LOW else 15.2
	var out: Array = []
	if sun.z > 0.0 and is_finite(sun.x) and is_finite(sun.y) and is_finite(sun.z):
		var cast := Vector2(sun.x, sun.y) * shadow_height(id)
		var power := clampf(sun.z, 0.0, 1.0)
		if not reduced:
			var soft_color := Color(0.044, 0.038, 0.046, 0.27 * power)
			out.append({"kind": "cast_soft", "offset": cast * 0.64, "angle": angle,
				"rect": Rect2(-half - 5.0, -width - 6.0, half * 2.0 + 10.0, width * 2.0 + 12.0),
				"color": soft_color})
		var cast_color := Color(0.037, 0.035, 0.049, 0.38 * power)
		out.append({"kind": "cast", "offset": cast, "angle": angle,
			"rect": Rect2(-half - 4.0, -width - 4.0, half * 2.0 + 8.0, width * 2.0 + 8.0),
			"color": cast_color})
	# The contact footprint stays under the body and never disappears.
	out.append({"kind": "contact", "offset": Vector2.ZERO, "angle": angle,
		"rect": Rect2(-half - 3.0, -width - 5.0, half * 2.0 + 6.0, width * 2.0 + 10.0),
		"color": Color("#0b0c10c8")})
	for side: float in [-1.0, 1.0]:
		out.append({"kind": "axle", "offset": Vector2(half * 0.64 * side, 0.0).rotated(angle), "angle": angle,
			"rect": Rect2(-11.0, -width - 3.4, 22.0, width * 2.0 + 6.8),
			"color": Color("#0c0b0acc")})
	return out


## Turret base contact plus displaced upper assembly. F9 keeps the exact
## legacy offset/alpha. For daylight the cast length is xy * height, not
## xy * strength: z only scales opacity.
static func turret_shadow_plan(trim: Dictionary, sun: Vector3, scale: float = 1.0) -> Array:
	var radius := maxf(1.0, float(trim.get("radius", 12.0)) * maxf(0.001, scale))
	var seat := Vector2(0.16, 0.25) * radius
	var contact_color := Color(0.028, 0.036, 0.04, 0.62)
	var out: Array = []
	if sun.z < 0.0 or not is_finite(sun.x) or not is_finite(sun.y) or not is_finite(sun.z):
		out.append({"kind": "legacy_contact", "offset": seat * 0.5, "radius": radius * 1.1, "color": contact_color, "silhouette": false})
		out.append({"kind": "legacy_art", "offset": seat, "color": contact_color, "silhouette": true})
		return out
	out.append({"kind": "contact", "offset": seat, "radius": radius * 1.1,
		"color": Color(0.028, 0.036, 0.04, 0.54), "silhouette": false})
	if sun.z > 0.0:
		var cast := Vector2(sun.x, sun.y) * radius * TURRET_SHADOW_HEIGHT
		var power := clampf(sun.z, 0.0, 1.0)
		out.append({"kind": "cast", "offset": cast, "radius": radius * 1.1,
			"color": Color(0.028, 0.036, 0.04, 0.32 * power), "silhouette": false})
		out.append({"kind": "cast_art", "offset": cast,
			"color": Color(0.028, 0.036, 0.04, 0.20 + 0.34 * power), "silhouette": true})
	return out


## One shared 64x16 soft capsule, generated once per process. It is the only
## dynamic surface; the source body/turret atlases remain shared originals.
static func band_texture() -> ImageTexture:
	if _band != null:
		return _band
	var image := Image.create(64, 16, false, Image.FORMAT_RGBA8)
	for y in 16:
		var v := ((float(y) + 0.5) / 16.0) * 2.0 - 1.0
		var across := pow(maxf(0.0, 1.0 - v * v), 1.6)
		for x in 64:
			var u := ((float(x) + 0.5) / 64.0) * 2.0 - 1.0
			var along := smoothstep(-1.0, -0.72, u) * (1.0 - smoothstep(0.72, 1.0, u))
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(across * along, 0.0, 1.0)))
	_band = ImageTexture.create_from_image(image)
	return _band


## Consume a plan. origin/heading/scale are the caller's base canvas transform.
## The helper resets the canvas transform when it finishes.
static func draw_plan(c: CanvasItem, plan: Array, origin: Vector2, heading: float, scale: float, tint: Color = Color.WHITE) -> void:
	if c == null or plan.is_empty():
		return
	var texture := band_texture()
	for item: Dictionary in plan:
		var color: Color = item.color
		color.r *= tint.r
		color.g *= tint.g
		color.b *= tint.b
		color.a *= tint.a
		if color.a <= 0.0001:
			continue
		var center: Vector2 = item.center
		var size: Vector2 = item.size
		c.draw_set_transform(origin + center.rotated(heading) * scale,
			heading + float(item.rotation), Vector2.ONE * scale)
		c.draw_texture_rect(texture, Rect2(-size * 0.5, size), false, color)
	c.draw_set_transform(Vector2.ZERO)
