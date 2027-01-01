extends RefCounted

const STOPS := {"D":1, "P":2, "F":4}
const DUTY_XP := {"D":5, "P":10, "F":15}
const LEVELS := [0, 30, 90, 180, 300]
const MAX_XP := 9007199254740991  # JSON integers must survive a double round trip.
const VERSION := 2
const ORIGINAL := [0, 0, 0, 0]
const UNTRAINED := [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]

var xp := 0
var roles: Array = ORIGINAL.duplicate()
var members: Array = ORIGINAL.duplicate()
var member_xp: Array = UNTRAINED.duplicate()
var error := ""
var _path: String
var _awards := {}
var _saved_roles := ORIGINAL.duplicate()
var _saved_members := ORIGINAL.duplicate()


func _init(path: String = "") -> void:
	_path = path


static func level_for(points: int) -> int:
	var level := 1
	while level < LEVELS.size() and points >= LEVELS[level]:
		level += 1
	return level


func active_levels() -> Array:
	var levels := []
	for post in 4:
		levels.append(level_for(member_xp[post * 3 + members[post]]))
	return levels


static func _integer(value: Variant, low: int, high: int) -> bool:
	return (value is int or value is float) and value >= low and value <= high and value == int(value)


static func _valid_list(value: Variant, count: int, high: int) -> bool:
	if not value is Array or value.size() != count:
		return false
	for item in value:
		if not _integer(item, 0, high):
			return false
	return true


static func _valid_record(data: Variant) -> bool:
	if not data is Dictionary or not _integer(data.get("version"), 1, VERSION):
		return false
	if not _integer(data.get("xp"), 0, MAX_XP) or not _valid_list(data.get("roles"), 4, 1):
		return false
	if data.version == 2 and (not _valid_list(data.get("members"), 4, 2) or not _valid_list(data.get("member_xp"), 12, LEVELS[-1])):
		return false
	if not data.get("awards") is Dictionary:
		return false
	for run in data.awards:
		if not run is String or run.strip_edges().is_empty() or not _integer(data.awards[run], 1, 7):
			return false
	return true


static func _migrate(data: Dictionary) -> void:
	var credit := 0
	for mask in data.awards.values():
		for stop in STOPS:
			if int(mask) & STOPS[stop]:
				credit += DUTY_XP[stop]
		if credit >= LEVELS[1]:
			break
	data.version = VERSION
	data.members = ORIGINAL.duplicate()
	data.member_xp = UNTRAINED.duplicate()
	for post in 4:
		data.member_xp[post * 3] = mini(credit, LEVELS[1])


func load_record() -> bool:
	return _transaction()


func save_record() -> bool:
	if not _valid_list(roles, 4, 1) or not _valid_list(members, 4, 2) or not _valid_list(member_xp, 12, LEVELS[-1]) or not _integer(xp, 0, MAX_XP):
		error = "乘务组数据无效"
		return false
	# Legacy callers edit the arrays directly. Merge only their local changes.
	return _transaction(func(data: Dictionary) -> bool:
		for post in 4:
			if roles[post] != _saved_roles[post]:
				data.roles[post] = roles[post]
			if members[post] != _saved_members[post]:
				data.members[post] = members[post]
		data.xp = maxi(xp, data.xp)
		for id in 12:
			data.member_xp[id] = maxi(member_xp[id], data.member_xp[id])
		return true
	)


func assign(post: int, member: int, mode: int) -> bool:
	if post not in range(4) or member not in range(3) or mode not in range(2):
		error = "无效的岗位、人员或专长"
		return false
	return _transaction(func(data: Dictionary) -> bool:
		data.members[post] = member
		data.roles[post] = mode
		return true
	)


func award(run_id: String, stop: String, onboard: Array = []) -> bool:
	run_id = run_id.strip_edges()
	if onboard.is_empty():
		onboard = ORIGINAL
	if run_id.is_empty() or not STOPS.has(stop) or not _valid_list(onboard, 4, 2):
		error = "无效的车次、车站或随车班组"
		return false
	return _transaction(func(data: Dictionary) -> bool:
		var bit: int = STOPS[stop]
		var done := int(data.awards.get(run_id, 0))
		if done & bit:
			return false
		data.awards[run_id] = done | bit
		data.xp += 10
		for post in 4:
			for member in 3:
				var id := post * 3 + member
				var points: int = data.member_xp[id]
				if member == onboard[post]:
					data.member_xp[id] = mini(points + DUTY_XP[stop], LEVELS[-1])
				elif stop == "F" and points < LEVELS[1]:
					data.member_xp[id] = mini(points + 5, LEVELS[1])
		return true
	)


# Publish a nonempty owner directory in a single rename. Independent windows
# serialize the whole read/modify/write, not just the final file replacement.
func _lock(lock: String, owner: String) -> bool:
	var candidate := "%s.%d.%d" % [lock, OS.get_process_id(), get_instance_id()]
	if DirAccess.make_dir_absolute(candidate) != OK:
		return false
	if DirAccess.make_dir_absolute(candidate.path_join(owner)) != OK:
		DirAccess.remove_absolute(candidate)
		return false
	for attempt in 64:
		if FileAccess.file_exists(lock):
			break
		if DirAccess.rename_absolute(candidate, lock) == OK:
			return true
		# Only inspect a long-lived lock. It may disappear before open().
		var held := DirAccess.open(lock) if attempt == 8 else null
		if held != null:
			var owners := held.get_directories()
			# OS.is_process_running only knows processes launched by this
			# window on Windows. Use an expiry instead of guessing by PID.
			if owners.size() == 1 and owners[0].is_valid_int() and int(owners[0]) < Time.get_unix_time_from_system() - 120:
				DirAccess.remove_absolute(lock.path_join(owners[0]))
			# An empty lock may remain after an interrupted release. A live
			# lock is nonempty and cannot be removed by this operation.
			DirAccess.remove_absolute(lock)
		OS.delay_msec(1)
	DirAccess.remove_absolute(candidate.path_join(owner))
	DirAccess.remove_absolute(candidate)
	return false


func _transaction(change: Callable = Callable()) -> bool:
	error = ""
	if _path.is_empty():
		return _apply(change)
	if DirAccess.dir_exists_absolute(_path):
		error = "乘务组存档位置是文件夹"
		return false
	var lock := _path + ".lock"
	var owner := str(int(Time.get_unix_time_from_system()))
	if not _lock(lock, owner):
		error = "乘务组档案正忙或不可写，请稍后重试"
		return false
	var ok := _apply(change, lock.path_join(owner))
	DirAccess.remove_absolute(lock.path_join(owner))
	DirAccess.remove_absolute(lock)
	return ok


func _apply(change: Callable, marker: String = "") -> bool:
	var data := _read(not change.is_valid())
	if data.is_empty():
		return false
	var changed: bool = change.is_valid() and change.call(data)
	if changed and not _commit(data, marker):
		return false
	# A duplicate receipt still refreshes a stale window's view.
	xp = int(data.xp)
	roles = data.roles
	members = data.members
	member_xp = data.member_xp
	_awards = data.awards
	_saved_roles = roles.duplicate()
	_saved_members = members.duplicate()
	return changed or not change.is_valid()


func _read(reset_corrupt: bool) -> Dictionary:
	# On Windows replacing an existing target may unlink it before the move.
	# Recover an interrupted two-step replacement before treating it as a new save.
	if not _path.is_empty() and not FileAccess.file_exists(_path) and FileAccess.file_exists(_path + ".previous"):
		if DirAccess.rename_absolute(_path + ".previous", _path) != OK:
			error = "乘务组档案恢复失败，已保留上次记录"
			return {}
	if _path.is_empty() or not FileAccess.file_exists(_path):
		return {"version":VERSION, "xp":xp, "roles":roles.duplicate(), "awards":_awards.duplicate(),
			"members":members.duplicate(), "member_xp":member_xp.duplicate()}
	var file := FileAccess.open(_path, FileAccess.READ)
	if file == null:
		error = "乘务组档案无法打开"
		return {}
	var contents := file.get_as_text()
	var status := file.get_error()
	file.close()
	if status != OK and status != ERR_FILE_EOF:
		error = "乘务组档案读取失败"
		return {}
	var json := JSON.new()
	var parsed := json.parse(contents) == OK
	if parsed and json.data is Dictionary and _integer(json.data.get("version"), VERSION + 1, MAX_XP):
		error = "乘务组档案来自新版游戏，已保留原文件"
		return {}
	if not parsed or not _valid_record(json.data):
		var bad := _path + ".bad"
		if FileAccess.file_exists(bad):
			bad += ".%d" % Time.get_ticks_usec()
		if DirAccess.rename_absolute(_path, bad) != OK:
			error = "损坏的乘务组档案无法备份，已保留原文件"
			return {}
		if reset_corrupt:
			xp = 0
			roles = ORIGINAL.duplicate()
			members = ORIGINAL.duplicate()
			member_xp = UNTRAINED.duplicate()
			_saved_roles = roles.duplicate()
			_saved_members = members.duplicate()
			_awards = {}
		error = "乘务组档案损坏，已备份并恢复基础班组" if reset_corrupt else "乘务组档案损坏，已备份并保留当前班组"
		return {}
	var data: Dictionary = json.data
	if data.version == 1:
		_migrate(data)
	data.xp = int(data.xp)
	for key in ["roles", "members", "member_xp"]:
		data[key] = data[key].map(func(n): return int(n))
	return data


func _commit(data: Dictionary, marker: String) -> bool:
	if not _valid_record(data):
		error = "乘务组数据无效"
		return false
	if _path.is_empty():
		return true
	var tmp := "%s.%d.%d.tmp" % [_path, OS.get_process_id(), get_instance_id()]
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		error = "无法创建乘务组临时档案"
		return false
	var contents := JSON.stringify(data)
	file.store_string(contents)
	file.flush()
	var ok := file.get_error() == OK
	file.close()
	var previous := _path + ".previous"
	var replacing := FileAccess.file_exists(_path)
	# A suspended process must not overwrite a newer owner's save on resume.
	if not ok or FileAccess.get_file_as_string(tmp) != contents or not DirAccess.dir_exists_absolute(marker):
		DirAccess.remove_absolute(tmp)
		error = "乘务组档案写入失败"
		return false
	if replacing and DirAccess.rename_absolute(_path, previous) != OK:
		DirAccess.remove_absolute(tmp)
		error = "无法保留上次乘务组档案"
		return false
	if DirAccess.rename_absolute(tmp, _path) != OK:
		if replacing:
			DirAccess.rename_absolute(previous, _path)
		DirAccess.remove_absolute(tmp)
		error = "乘务组档案替换失败，已保留上次记录"
		return false
	if replacing:
		DirAccess.remove_absolute(previous)
	return true
