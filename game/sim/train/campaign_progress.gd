class_name CampaignProgress
extends RefCounted

const LAST_LEVEL := 3
const Save := preload("res://sim/mission/haul_save.gd")
var unlocked_level: int = 1
var _path: String
var _invalid := false


func _init(path: String = "user://campaign.json") -> void:
	_path = path


func load_progress() -> int:
	unlocked_level = 1
	_invalid = false
	if not Save.recover(_path) or not FileAccess.file_exists(_path):
		return unlocked_level
	_invalid = true
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(_path)) != OK or not json.data is Dictionary:
		return unlocked_level
	var level: Variant = json.data.get("unlocked_level")
	if (level is float or level is int) and level >= 1 and level <= LAST_LEVEL + 1 and level == int(level):
		unlocked_level = int(level)
		_invalid = false
	return unlocked_level


func complete_level(level: int) -> bool:
	# A replay in an older window must not overwrite newer progress.
	load_progress()
	if level < 1 or level > LAST_LEVEL or level > unlocked_level:
		return false
	if level < unlocked_level:
		return true
	var temp := "%s.%d.tmp" % [_path, OS.get_process_id()]
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return false
	var content := JSON.stringify({"unlocked_level": level + 1})
	file.store_string(content)
	file.flush()
	var success := file.get_error() == OK
	file.close()
	if not success or FileAccess.get_file_as_string(temp) != content or not Save.replace_file(temp,_path,_invalid):
		DirAccess.remove_absolute(temp)
		return false
	unlocked_level = level + 1
	return true
