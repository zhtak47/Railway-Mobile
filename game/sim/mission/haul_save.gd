extends RefCounted

# One local long-haul slot, separate from campaign unlocks and crew progression.
const HEADER := "ROW5"
const DayClock = preload("res://sim/mission/day_clock.gd")
const MAX_BYTES := 32 * 1024 * 1024


static func _digest(raw: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(raw)
	return ctx.finish()


# On Windows replacing a file by rename can unlink the old file before the
# new one is in place. Park it first so a failed or interrupted save can retry.
static func recover(path: String) -> bool:
	var parked := path + ".recover"
	if not FileAccess.file_exists(parked):
		return true
	if FileAccess.file_exists(path):
		# A completed replacement must not resurrect its predecessor after victory.
		return DirAccess.rename_absolute(parked,_bad_path(path)) == OK
	return DirAccess.rename_absolute(parked,path) == OK


static func _bad_path(path: String) -> String:
	var backup := path + ".bad"
	var i := 0
	while FileAccess.file_exists(backup) or DirAccess.dir_exists_absolute(backup):
		i += 1
		backup = path + ".bad." + str(i)
	return backup


static func replace_file(temp: String, path: String, damaged := false) -> bool:
	if not recover(path): return false
	var existing := FileAccess.file_exists(path)
	var parked := _bad_path(path) if damaged else path + ".recover"
	if existing and DirAccess.rename_absolute(path,parked) != OK:
		return false
	if DirAccess.rename_absolute(temp,path) != OK:
		if existing: DirAccess.rename_absolute(parked,path)
		return false
	if existing and not damaged: DirAccess.remove_absolute(parked)
	return true


static func stage(path: String, record: Dictionary) -> String:
	var raw := var_to_bytes(record)
	if raw.is_empty() or raw.size() > MAX_BYTES: return ""
	var temp := "%s.%d.tmp" % [path, OS.get_process_id()]
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null: return ""
	var ok := file.store_buffer(HEADER.to_ascii_buffer()) and file.store_buffer(_digest(raw)) and file.store_buffer(raw)
	file.flush()
	ok = ok and file.get_error() == OK and file.get_length() == raw.size() + 36
	file.close()
	if ok: return temp
	DirAccess.remove_absolute(temp)
	return ""


static func write(path: String, record: Dictionary) -> bool:
	var temp := stage(path,record)
	if temp.is_empty(): return false
	var haul := path.ends_with(".haul")
	var damaged := haul and read(path).is_empty() and FileAccess.file_exists(path)
	if (haul and read(temp).is_empty()) or not replace_file(temp,path,damaged):
		DirAccess.remove_absolute(temp)
		return false
	return true


static func read_record(path: String) -> Dictionary:
	if not recover(path) or not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() <= 36 or file.get_length() > MAX_BYTES + 36:
		return {}
	if file.get_buffer(4).get_string_from_ascii() != HEADER:
		return {}
	var sha := file.get_buffer(32)
	var raw := file.get_buffer(file.get_length() - 36)
	if sha != _digest(raw):
		return {}
	# bytes_to_var never instantiates scripted objects.
	var record: Variant = bytes_to_var(raw)
	return record if record is Dictionary else {}


static func _rows(value: Variant) -> bool:
	if not value is Array: return false
	for row in value:
		if not row is Dictionary: return false
	return true


# Keep optional old fields optional. These are dereferenced by the shared
# checkpoint loader before it can reject an inconsistent consist.
static func valid_checkpoint(snap: Dictionary) -> bool:
	if not snap.has_all(["tag","cash","max_player_x","buffer_retry_needed","buffer_retract_anchor_u","next_uid"]):
		return false
	if not DayClock.validate_config(snap.get("start_hour",DayClock.DEFAULT_START_HOUR),
			snap.get("day_seconds",DayClock.DEFAULT_DAY_SECONDS)).is_empty() or not DayClock.validate_sim_time(snap.get("sim_time")).is_empty():
		return false
	for key in ["switches","combat_stats","collected_bonuses","fired_triggers","player"]:
		if not snap.get(key) is Dictionary: return false
	for key in ["manifest_state","static_consists","active_enemies"]:
		if not _rows(snap.get(key)): return false
	if not _rows(snap.get("rail_rounds",[])): return false
	var ids := {}
	var locomotive := false
	for train in [snap.player] + snap.static_consists:
		if not train.has_all(["id","is_player","no_auto_couple","front_bumper_u","speed_kmh","target_speed_kmh","throttle_index"]):
			return false
		if not _rows(train.get("cars")) or not _rows(train.get("tape")) or train.tape.is_empty():
			return false
		for seg in train.tape:
			if not seg.has_all(["edge_id","dir","start_u","end_u"]): return false
		for car in train.cars:
			if not car.has_all(["instance_id","catalog_id","kind","length"]) or ids.has(car.instance_id): return false
			if not _rows(car.get("turrets")): return false
			ids[car.instance_id] = true
			if train.is_player and car.kind=="loco": locomotive = true
	return locomotive and snap.player.is_player


static func read(path: String) -> Dictionary:
	var record := read_record(path)
	if not record.has_all(["loco", "loadout", "snap", "marks", "falling", "clock"]):
		return {}
	if not (record.loco is String and record.loadout is Array and record.snap is Dictionary and record.marks is Dictionary and record.falling is Array):
		return {}
	var snap: Dictionary = record.snap
	if not valid_checkpoint(snap) or not snap.get("long_haul",false) or not snap.has_all(["crew","difficulty_index","variant"]):
		return {}
	if not snap.crew is Dictionary or not snap.crew.get("run","") or not _rows(record.get("projectiles",[])):
		return {}
	# Earlier long hauls only know the four post modes.
	var ids: Variant = snap.crew.get("members", [])
	var levels: Variant = snap.crew.get("levels", [])
	var roles: Variant = snap.crew.get("roles", [])
	if not (ids is Array and levels is Array and roles is Array):
		return {}
	if roles.size() not in [0,4]:
		return {}
	for role in roles:
		if not role is int or role not in [0,1]:
			return {}
	if snap.crew.has("members") or snap.crew.has("levels") or snap.crew.has("talent_state"):
		if roles.size() != 4 or not preload("res://sim/train/crew_shift.gd").valid_team(ids,levels):
			return {}
		var state: Variant = snap.crew.get("talent_state",{})
		if not state is Dictionary:
			return {}
		if not state.get("last_target", "") is String or not state.get("repairs",0) is int or state.get("repairs",0) not in range(4):
			return {}
		for flag in ["m_drop_pax","m_pick_oil","rebate"]:
			if state.has(flag) and not is_same(state[flag],true):
				return {}
	if not snap.combat_stats.has("return_lines") or snap.difficulty_index not in range(4) or snap.variant not in range(8):
		return {}
	if not preload("res://sim/mission/transport_agreements.gd").valid_snapshot(snap.combat_stats):
		return {}
	if not preload("res://sim/mission/story_run.gd").valid_snapshot(snap.combat_stats):
		return {}
	if snap.combat_stats.has("story") and snap.combat_stats.story.chapter != 7:
		return {}
	return record
