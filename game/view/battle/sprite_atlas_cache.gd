class_name SpriteAtlasCache
extends RefCounted

# Base vehicles/mission cars/turrets and legacy enemies that are always available.
# release_trip() keeps these while clearing per-trip cargo, enemy packs and lazy locomotives.
const CORE_UNITS := [
	"wagon_1slot", "wagon_2slot", "mission_passenger", "mission_oil_tank",
	"turret_cannon", "turret_flak", "turret_mg",
	"wagon_repair", "turret_twin_cannon",
	"wagon_3slot", "turret_bunker_buster", "turret_heavy_howitzer",
	"enemy_jeep", "enemy_gun_truck", "enemy_light_tank", "enemy_bunker", "enemy_fighter"
]

var unit_sheets: Dictionary = {}
var extra_stock: Array[String] = []
var _warming: Dictionary = {}
var _loco_whitelist: Dictionary = {}


# One sheet pair at a time. Keep the synchronous fallback for a first-frame encounter.
func prepare_contacts(sim: SimulationWorld) -> void:
	if not _warming.is_empty():
		for path: String in _warming.paths:
			if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				return
		finish_warmup()
	for wave in sim.reinforcements:
		if _start_sheet(wave.enemy_id):
			return
	for enemy in sim.active_enemies:
		if enemy.alive and _start_sheet(enemy.catalog_id):
			return


func finish_warmup() -> void:
	if _warming.is_empty():
		return
	for path: String in _warming.paths:
		_warming.keep.append(ResourceLoader.load_threaded_get(path))
	unit_sheet(_warming.id)
	_warming = {}


func _start_sheet(uid: String) -> bool:
	if unit_sheets.has(uid) or not uid.begins_with("enemy_c"):
		return false
	if DisplayServer.get_name() == "headless":
		# Dummy texture storage can race when loading in parallel (Godot #124139).
		if not ResourceLoader.exists("res://assets/sprites/%s_body.png" % uid):
			return false
		_load_units([uid])
		return true
	var paths: Array[String] = []
	for suffix in ["body", "shadow"]:
		var path := "res://assets/sprites/%s_%s.png" % [uid, suffix]
		if ResourceLoader.exists(path) and ResourceLoader.load_threaded_request(path) == OK:
			paths.append(path)
	if paths.is_empty():
		return false
	var extra := "res://assets/sprites/%s_parts.png" % uid
	if ResourceLoader.exists(extra) and ResourceLoader.load_threaded_request(extra) == OK:
		paths.append(extra)
	_warming = {"id":uid, "paths":paths, "keep":[]}
	return true


# Keep the eight sheets in the selected briefing ready before the first encounter.
func set_enemy_pack(ids: Array) -> void:
	finish_warmup()
	for uid: String in unit_sheets.keys():
		if uid.begins_with("enemy_c") and uid not in ids:
			unit_sheets.erase(uid)
	_load_units(ids.filter(func(id): return not unit_sheets.has(id)))


func unit_sheet(uid: String) -> Dictionary:
	_ensure_loco(uid)
	if not unit_sheets.has(uid) and uid.begins_with("enemy_c"):
		_load_units([uid])
	return unit_sheets.get(uid, {})


# A 64-direction color/shadow pair is about 18 MiB unpacked. Only load booked wagons.
func set_extra_stock(ids: Array[String]) -> void:
	for id in extra_stock:
		if id not in ids and id not in CORE_UNITS:
			unit_sheets.erase(id)
	_load_units(ids.filter(func(id): return not unit_sheets.has(id)))
	extra_stock = ids.duplicate()


func set_loco_whitelist(ids: Array) -> void:
	_loco_whitelist.clear()
	for id in ids:
		var uid := String(id)
		if not uid.is_empty():
			_loco_whitelist[uid] = true


# Explicit pre-warm: only actual locomotive catalog ids from the consist.
func warm_cars(cars: Array) -> void:
	var missing: Array = []
	var seen := {}
	for car in cars:
		if not car is Dictionary:
			continue
		var uid := String(car.get("catalog_id", ""))
		if uid.is_empty() or seen.has(uid):
			continue
		seen[uid] = true
		if _loco_whitelist.has(uid) and not unit_sheets.has(uid):
			missing.append(uid)
	if not missing.is_empty():
		_load_units(missing)


func _ensure_loco(uid: String) -> void:
	# Hot path is dictionary-only once the whitelisted sheet is loaded.
	if not unit_sheets.has(uid) and _loco_whitelist.has(uid):
		_load_units([uid])


# End of trip / back to depot: finish pending work, drop transient sheets, keep core.
func release_trip() -> void:
	finish_warmup()
	set_extra_stock([])
	for uid in unit_sheets.keys():
		var name := String(uid)
		if name.begins_with("enemy_c") or _loco_whitelist.has(name) or name in ["mission_armed_passenger", "mission_tank_carrier"]:
			unit_sheets.erase(uid)


func _load_units(unit_ids: Array) -> void:
	for uid in unit_ids:
		var meta_path := "res://assets/sprites/%s_meta.json" % uid
		var body_path := "res://assets/sprites/%s_body.png" % uid
		var shad_path := "res://assets/sprites/%s_shadow.png" % uid
		var meta: Dictionary = {}
		if FileAccess.file_exists(meta_path):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(meta_path))
			if typeof(parsed) == TYPE_DICTIONARY:
				meta = parsed
		var joint: Dictionary = meta.get("animation", {})
		var parts: Texture2D
		if joint.has("file"):
			var path := "res://assets/sprites/" + String(joint.file)
			if ResourceLoader.exists(path):
				parts = load(path)
		unit_sheets[uid] = {
			"parts":parts, "joint":joint if parts else {},
			"body": load(body_path) if ResourceLoader.exists(body_path) else null,
			"shadow": load(shad_path) if ResourceLoader.exists(shad_path) else null,
			"directions": int(meta.get("directions", 64)),
			"grid": meta.get("grid", [8, 8]),
			"cell_size": meta.get("cell_size", [192, 192]),
			"turret_mount_offsets": meta.get("turret_mount_offsets", []),
		}


const LIVERY := preload("res://view/battle/turret_livery.gd")
var turret_trim := {}


func load_all(loco_ids: Array, turrets: Dictionary = {}) -> void:
	var unit_ids: Array = CORE_UNITS.duplicate()
	unit_ids.append_array(loco_ids)
	_load_units(unit_ids)
	# Keep directional base sheets for old catalogues and modded equipment.
	# The 34 painted mounts have their own overhead silhouette and visual pivot.
	turret_trim.clear()
	for id: String in turrets:
		var base := String(turrets[id].get("art_base", id))
		if base != id and unit_sheets.has(base):
			unit_sheets[id] = unit_sheets[base]
		if LIVERY.PARTS.has(id):
			turret_trim[id] = LIVERY.make(id)


func draw_turret(canvas: CanvasItem, id: String, pos: Vector2, angle: float, tint: Color, factor: float, host := "", kick := 0.0, sun := Vector3(0,0,-1), materials := true) -> void:
	if turret_trim.has(id):
		LIVERY.draw_top(canvas, turret_trim[id], pos, angle, factor, tint, host, kick, sun, materials)
		return
	var entry := unit_sheet(id)
	if entry.is_empty() or entry.body == null:
		return
	var region := get_region_rect(id, angle)
	var extent := region.size * factor
	canvas.draw_set_transform(pos - Vector2.from_angle(angle)*kick*factor, frame_residual(angle, int(entry.directions)))
	canvas.draw_texture_rect_region(entry.body, Rect2(-extent * 0.5, extent), region, tint)
	canvas.draw_set_transform(Vector2.ZERO)


static func angle_to_frame(angle_rad: float, directions: int) -> int:
	if directions <= 1:
		return 0
	var wrapped := fposmod(angle_rad, TAU)
	return int(round(wrapped / TAU * float(directions))) % directions


# Keep baked shading, but rotate the selected frame through the remaining fraction of a turn.
static func frame_residual(angle: float, directions: int) -> float:
	var frame := angle_to_frame(angle, directions)
	return angle_difference(frame * TAU / maxi(1, directions), angle)


func get_region_rect(unit_id: String, angle_rad: float) -> Rect2:
	_ensure_loco(unit_id)
	var entry: Dictionary = unit_sheets.get(unit_id, {})
	if entry.is_empty():
		return Rect2(0, 0, 128, 128)
	var dirs: int = int(entry.get("directions", 1))
	var grid: Array = entry.get("grid", [1, 1])
	var cell: Array = entry.get("cell_size", [128, 128])
	var cols: int = max(1, int(grid[0]))
	var cw: float = float(cell[0])
	var ch: float = float(cell[1])
	var fi := angle_to_frame(angle_rad, dirs)
	var r := int(fi / cols)
	var c := fi % cols
	return Rect2(float(c) * cw, float(r) * ch, cw, ch)


func get_turret_mount_offset(wagon_id: String, angle_rad: float, slot_idx: int, fallback_longitudinal: float) -> Vector2:
	_ensure_loco(wagon_id)
	var entry: Dictionary = unit_sheets.get(wagon_id, {})
	if not entry.is_empty():
		var dirs: int = int(entry.get("directions", 64))
		var offsets: Array = entry.get("turret_mount_offsets", [])
		var fi := angle_to_frame(angle_rad, dirs)
		if fi < offsets.size():
			var frame_slots: Array = offsets[fi]
			if slot_idx >= 0 and slot_idx < frame_slots.size():
				var pair: Array = frame_slots[slot_idx]
				return Vector2(float(pair[0]), float(pair[1])).rotated(frame_residual(angle_rad, dirs))
	# Analytical 90-deg vertical top-down fallback (X:Y = 1:1)
	var ca := cos(angle_rad)
	var sa := sin(angle_rad)
	return Vector2(fallback_longitudinal * ca, fallback_longitudinal * sa)
