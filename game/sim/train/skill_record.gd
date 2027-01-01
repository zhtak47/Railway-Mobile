extends RefCounted
## 第五期技能独立档案。
## 保存个人配装、按车次已领奖励和额外经验。基础 XP 只由 crew_record.gd 提供，本档不回写它。

const RECORD_VERSION: int = 1
const MAX_XP: int = 9007199254740991
const MAX_LEVEL: int = 30
const MAX_POINTS: int = 30
const REWARD_POINTS: Dictionary = {
	"timber": 5,
	"survey": 5,
	"reed": 5,
	"pilot": 5,
	"relay": 5,
	"steel": 5,
	"grain": 5,
	"airmail": 5,
	"bounty": 10,
	"haul": 10,
}

var picks: Array = []
var extra_xp: int = 0
var error: String = ""

var _path: String = ""
var _awards: Dictionary = {}


func _init(path: String = "") -> void:
	_path = path


static func threshold(level: int) -> int:
	if level <= 1:
		return 0
	var target: int = mini(level, MAX_LEVEL)
	var total: int = 0
	var current: int = 1
	while current < target:
		var block: int = int(floor(float(current - 1) / 5.0))
		total += 10 + 5 * block
		current += 1
	return total


static func level_for(xp: int) -> int:
	var safe_xp: int = maxi(xp, 0)
	if safe_xp >= threshold(MAX_LEVEL):
		return MAX_LEVEL
	var level: int = 1
	while level < MAX_LEVEL and safe_xp >= threshold(level + 1):
		level += 1
	return level


func load_record() -> bool:
	error = ""
	if _path.is_empty():
		return true
	var state: Dictionary = _read_disk()
	var status: String = String(state["status"])
	if status == "ok":
		picks = state["picks"]
		extra_xp = int(state["extra_xp"])
		_awards = state["awards"]
		return true
	picks = []
	extra_xp = 0
	_awards = {}
	if status == "missing":
		return true
	if error.is_empty():
		error = "技能存档读取失败"
	return false


func save_picks(ids: Array, base_xp: int) -> bool:
	error = ""
	var normalized: Array = []
	var seen: Dictionary = {}
	for item in ids:
		if not _valid_skill(item):
			error = "技能选择包含无效编号"
			return false
		var skill: String = item
		if seen.has(skill):
			error = "技能选择包含重复编号"
			return false
		seen[skill] = true
		normalized.append(skill)
	if not _integer(base_xp, 0, MAX_XP):
		error = "基础经验无效"
		return false
	if _path.is_empty():
		if normalized.size() > level_for(base_xp + extra_xp):
			error = "技能点数超出可用点数"
			return false
		picks = normalized
		error = ""
		return true
	var state: Dictionary = _read_disk()
	var status: String = String(state["status"])
	if status == "error":
		if error.is_empty():
			error = "技能存档读取失败"
		return false
	var disk_extra: int = 0
	var disk_awards: Dictionary = {}
	if status == "ok":
		disk_extra = int(state["extra_xp"])
		disk_awards = state["awards"]
	if normalized.size() > level_for(base_xp + disk_extra):
		error = "技能点数超出可用点数"
		return false
	if not _write_state(normalized, disk_extra, disk_awards):
		return false
	picks = normalized
	extra_xp = disk_extra
	_awards = disk_awards
	error = ""
	return true


func award(run: String, key: String) -> bool:
	error = ""
	var clean_run: String = run.strip_edges()
	if clean_run.is_empty():
		error = "无效车次"
		return false
	if not REWARD_POINTS.has(key):
		error = "无效奖励键"
		return false
	var points: int = int(REWARD_POINTS[key])
	if _path.is_empty():
		if _has_award(_awards, clean_run, key):
			return false
		var memory_awards: Dictionary = _awards.duplicate(true)
		var memory_entries: Array = []
		if memory_awards.has(clean_run):
			memory_entries = _copy_strings(memory_awards[clean_run])
		memory_entries.append(key)
		memory_awards[clean_run] = memory_entries
		_awards = memory_awards
		extra_xp += points
		return true
	var state: Dictionary = _read_disk()
	var status: String = String(state["status"])
	if status == "error":
		if error.is_empty():
			error = "技能存档读取失败"
		return false
	var disk_picks: Array = []
	var disk_extra: int = 0
	var disk_awards: Dictionary = {}
	if status == "ok":
		disk_picks = state["picks"]
		disk_extra = int(state["extra_xp"])
		disk_awards = state["awards"]
	if _has_award(disk_awards, clean_run, key):
		return false
	var next_awards: Dictionary = disk_awards.duplicate(true)
	var entries: Array = []
	if next_awards.has(clean_run):
		entries = _copy_strings(next_awards[clean_run])
	entries.append(key)
	next_awards[clean_run] = entries
	var next_extra: int = disk_extra + points
	if not _write_state(disk_picks, next_extra, next_awards):
		return false
	picks = disk_picks
	extra_xp = next_extra
	_awards = next_awards
	error = ""
	return true


func _read_disk() -> Dictionary:
	var result: Dictionary = {"status": "error", "picks": [], "extra_xp": 0, "awards": {}}
	if _path.is_empty():
		result["status"] = "missing"
		return result
	if DirAccess.dir_exists_absolute(_path):
		error = "技能存档位置是文件夹"
		return result
	if not FileAccess.file_exists(_path):
		result["status"] = "missing"
		return result
	var file: FileAccess = FileAccess.open(_path, FileAccess.READ)
	if file == null:
		error = "技能存档无法打开"
		return result
	var contents: String = file.get_as_text()
	var read_status: Error = file.get_error()
	file.close()
	if read_status != OK and read_status != ERR_FILE_EOF:
		error = "技能存档读取失败"
		return result
	var json: JSON = JSON.new()
	var parse_status: Error = json.parse(contents)
	if parse_status != OK or not _valid_record(json.data):
		var bad: String = _path + ".bad"
		if FileAccess.file_exists(bad):
			bad += ".%d" % Time.get_ticks_usec()
		if DirAccess.rename_absolute(_path, bad) != OK:
			error = "损坏的技能存档无法备份，已保留原文件"
			return result
		error = "技能存档损坏，已备份并恢复为空技能"
		return result
	var data: Dictionary = json.data
	result["status"] = "ok"
	result["picks"] = _copy_strings(data["picks"])
	result["extra_xp"] = int(data["extra_xp"])
	result["awards"] = _copy_awards(data["awards"])
	return result


func _write_state(target_picks: Array, target_extra: int, target_awards: Dictionary) -> bool:
	var record: Dictionary = {
		"version": RECORD_VERSION,
		"picks": target_picks.duplicate(),
		"awards": target_awards.duplicate(true),
		"extra_xp": target_extra,
	}
	if not _valid_record(record):
		error = "技能存档数据无效"
		return false
	if _path.is_empty():
		return true
	var tmp: String = "%s.%d.%d.tmp" % [_path, OS.get_process_id(), get_instance_id()]
	var file: FileAccess = FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		error = "无法创建技能临时档案"
		return false
	file.store_string(JSON.stringify(record))
	file.flush()
	var ok: bool = file.get_error() == OK
	file.close()
	if not ok:
		DirAccess.remove_absolute(tmp)
		error = "技能临时档案写入失败"
		return false
	var check_file: FileAccess = FileAccess.open(tmp, FileAccess.READ)
	if check_file == null:
		DirAccess.remove_absolute(tmp)
		error = "技能临时档案无法回读"
		return false
	var text: String = check_file.get_as_text()
	var read_status: Error = check_file.get_error()
	check_file.close()
	if read_status != OK and read_status != ERR_FILE_EOF:
		DirAccess.remove_absolute(tmp)
		error = "技能临时档案回读失败"
		return false
	var json: JSON = JSON.new()
	if json.parse(text) != OK or not _valid_record(json.data):
		DirAccess.remove_absolute(tmp)
		error = "技能临时档案校验失败"
		return false
	if DirAccess.rename_absolute(tmp, _path) != OK:
		DirAccess.remove_absolute(tmp)
		error = "技能档案替换失败"
		return false
	return true


func _has_award(awards: Dictionary, run: String, key: String) -> bool:
	if not awards.has(run):
		return false
	var entries: Array = awards[run]
	return entries.has(key)


func _copy_strings(source: Variant) -> Array:
	var out: Array = []
	var items: Array = source
	for item in items:
		out.append(String(item))
	return out


func _copy_awards(source: Variant) -> Dictionary:
	var out: Dictionary = {}
	var awards: Dictionary = source
	for run_value in awards.keys():
		var run: String = String(run_value)
		out[run] = _copy_strings(awards[run_value])
	return out


static func _integer(value: Variant, low: int, high: int) -> bool:
	if not (value is int or value is float):
		return false
	if value < low or value > high:
		return false
	return value == int(value)


static func _valid_skill(id: Variant) -> bool:
	if not id is String:
		return false
	var text: String = id
	if text.length() != 3:
		return false
	if "BEJMST".find(text.substr(0, 1)) < 0:
		return false
	var d1: int = text.unicode_at(1)
	var d2: int = text.unicode_at(2)
	if d1 < 48 or d1 > 57 or d2 < 48 or d2 > 57:
		return false
	var number: int = (d1 - 48) * 10 + (d2 - 48)
	return number >= 1 and number <= 15


static func _valid_reward(key: Variant) -> bool:
	if not key is String:
		return false
	var text: String = key
	return REWARD_POINTS.has(text)


static func _valid_run(run: Variant) -> bool:
	if not run is String:
		return false
	var text: String = run
	return not text.is_empty() and text.strip_edges() == text


static func _valid_record(data: Variant) -> bool:
	if not data is Dictionary:
		return false
	var record: Dictionary = data
	if not _integer(record.get("version"), RECORD_VERSION, RECORD_VERSION):
		return false
	if not _integer(record.get("extra_xp"), 0, MAX_XP):
		return false
	var picks_value: Variant = record.get("picks")
	if not picks_value is Array:
		return false
	var skills: Array = picks_value
	if skills.size() > MAX_POINTS:
		return false
	var seen: Dictionary = {}
	for item in skills:
		if not _valid_skill(item):
			return false
		var skill: String = item
		if seen.has(skill):
			return false
		seen[skill] = true
	var awards_value: Variant = record.get("awards")
	if not awards_value is Dictionary:
		return false
	var awards: Dictionary = awards_value
	var total_points: int = 0
	for run_value in awards.keys():
		if not _valid_run(run_value):
			return false
		var run: String = run_value
		var entries_value: Variant = awards[run]
		if not entries_value is Array:
			return false
		var entries: Array = entries_value
		if entries.is_empty():
			return false
		var seen_keys: Dictionary = {}
		for key_value in entries:
			if not _valid_reward(key_value):
				return false
			var key: String = key_value
			if seen_keys.has(key):
				return false
			seen_keys[key] = true
			total_points += int(REWARD_POINTS[key])
	return total_points == int(record["extra_xp"])
