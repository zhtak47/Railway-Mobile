extends RefCounted
const DayClock := preload("res://sim/mission/day_clock.gd")
## 玩家地图本地库：只访问 user://maps 下的简单 .json 文件名。 JSON 仅作数据解析，不加载资源、不执行脚本。

const DIR := "user://maps"
const VERSION := 1
const MAX_MAP_BYTES := 8 * 1024 * 1024
const MAX_MAPS := 200
const MAX_SCAN_ENTRIES := 4096
const MAX_ID_CHARS := 96
const MAX_ID_BYTES := 200
const MAX_JSON_DEPTH := 64
const TITLE_PREFIX_BYTES := 64 * 1024
const _TEMP_PREFIX := ".rw050_"
const _TEMP_SUFFIX := ".tmp"
const _RESERVED_NAMES := ["CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$", "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9", "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9"]

static var _io_lock: Mutex = Mutex.new()


static func list_maps() -> Array:
	_io_lock.lock()
	var result := _list_maps_locked()
	_io_lock.unlock()
	return result


static func save_map(doc: Dictionary, id: String = "") -> Dictionary:
	_io_lock.lock()
	var result := _save_map_locked(doc, id)
	_io_lock.unlock()
	return result


static func read_map(id: String) -> Dictionary:
	_io_lock.lock()
	var result := _read_map_locked(id)
	_io_lock.unlock()
	return result


static func _list_maps_locked() -> Array:
	var out: Array = []
	var maps_dir := _safe_maps_dir(false)
	if maps_dir == null:
		return out
	var rows: Array = []
	var scanned := 0
	maps_dir.list_dir_begin()
	while scanned < MAX_SCAN_ENTRIES:
		var name := maps_dir.get_next()
		if name.is_empty():
			break
		if name == "." or name == "..":
			continue
		scanned += 1
		var is_directory := maps_dir.current_is_dir()
		if is_directory or maps_dir.is_link(name):
			continue
		if not name.ends_with(".json") or not _valid_id(name):
			continue
		var path := DIR.path_join(name)
		if not FileAccess.file_exists(path):
			continue
		rows.append({"id": name, "modified": int(FileAccess.get_modified_time(path))})
	maps_dir.list_dir_end()
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a.get("modified", 0)) == int(b.get("modified", 0)):
			return String(a.get("id", "")) < String(b.get("id", ""))
		return int(a.get("modified", 0)) > int(b.get("modified", 0))
	)
	var total: int = mini(rows.size(), MAX_MAPS)
	for index in total:
		var row: Dictionary = rows[index]
		var id := String(row.get("id", ""))
		out.append({"id": id, "title": _listing_title(id), "modified": int(row.get("modified", 0))})
	return out


static func _save_map_locked(doc: Dictionary, requested_id: String) -> Dictionary:
	var document_error := _document_error(doc)
	if not document_error.is_empty():
		return _save_error(requested_id, document_error)
	if not requested_id.is_empty() and not _valid_id(requested_id):
		return _save_error(requested_id, "地图文件名无效")
	var text := _serialize_doc(doc)
	var bytes := text.to_utf8_buffer()
	if bytes.size() > MAX_MAP_BYTES:
		return _save_error(requested_id, "地图超过单档 %d MB 上限，未保存" % (MAX_MAP_BYTES / (1024 * 1024)))
	if not requested_id.is_empty():
		return _replace_map(bytes, requested_id)
	for attempt in 8:
		var maps_dir := _safe_maps_dir(true)
		if maps_dir == null:
			return _save_error("", "地图目录不可用")
		var candidate := _new_id()
		var target := DIR.path_join(candidate)
		if maps_dir.is_link(candidate) or FileAccess.file_exists(target) or DirAccess.dir_exists_absolute(target):
			continue
		maps_dir = null
		var temp := _write_temp(bytes)
		if not temp.get("ok", false):
			return _save_error("", String(temp.get("error", "临时地图文件写入失败")))
		maps_dir = _safe_maps_dir(false)
		if maps_dir == null or maps_dir.is_link(candidate) or FileAccess.file_exists(target) or DirAccess.dir_exists_absolute(target):
			_discard_temp(String(temp.get("id", "")))
			continue
		maps_dir = null
		var moved := DirAccess.rename_absolute(String(temp.get("path", "")), target)
		if moved == OK:
			return {"ok": true, "id": candidate, "error": ""}
		_discard_temp(String(temp.get("id", "")))
		return _save_error("", "保存失败，未覆盖已有地图")
	return _save_error("", "无法生成唯一的地图编号")


static func _replace_map(bytes: PackedByteArray, id: String) -> Dictionary:
	var maps_dir := _safe_maps_dir(true)
	if maps_dir == null:
		return _save_error(id, "地图目录不可用")
	var target := DIR.path_join(id)
	if maps_dir.is_link(id):
		return _save_error(id, "地图文件是链接，已拒绝保存")
	if DirAccess.dir_exists_absolute(target):
		return _save_error(id, "该地图编号被目录占用，未保存")
	maps_dir = null
	var temp := _write_temp(bytes)
	if not temp.get("ok", false):
		return _save_error(id, String(temp.get("error", "临时地图文件写入失败")))
	maps_dir = _safe_maps_dir(false)
	if maps_dir == null or maps_dir.is_link(id) or DirAccess.dir_exists_absolute(target):
		_discard_temp(String(temp.get("id", "")))
		return _save_error(id, "地图目录或目标已变化，未保存")
	maps_dir = null
	var moved := DirAccess.rename_absolute(String(temp.get("path", "")), target)
	if moved != OK:
		_discard_temp(String(temp.get("id", "")))
		return _save_error(id, "保存失败，上次版本未改动")
	return {"ok": true, "id": id, "error": ""}


static func _write_temp(bytes: PackedByteArray) -> Dictionary:
	var maps_dir := _safe_maps_dir(true)
	if maps_dir == null:
		return {"ok": false, "id": "", "path": "", "error": "地图目录不可用"}
	for attempt in 6:
		var temp_id := _new_temp_id()
		var path := DIR.path_join(temp_id)
		if maps_dir.is_link(temp_id) or FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
			continue
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			return {"ok": false, "id": "", "path": "", "error": "无法创建临时地图文件"}
		file.store_buffer(bytes)
		file.flush()
		var write_error := file.get_error()
		file.close()
		if write_error != OK:
			_discard_temp(temp_id)
			return {"ok": false, "id": "", "path": "", "error": "无法写入临时地图文件"}
		var verify := FileAccess.open(path, FileAccess.READ)
		if verify == null:
			_discard_temp(temp_id)
			return {"ok": false, "id": "", "path": "", "error": "无法校验临时地图文件"}
		var verify_length := verify.get_length()
		var copied := verify.get_buffer(verify_length) if verify_length == bytes.size() else PackedByteArray()
		verify.close()
		if verify_length != bytes.size() or copied != bytes:
			_discard_temp(temp_id)
			return {"ok": false, "id": "", "path": "", "error": "临时地图文件校验失败"}
		return {"ok": true, "id": temp_id, "path": path, "error": ""}
	return {"ok": false, "id": "", "path": "", "error": "无法创建唯一临时地图文件"}


static func _read_map_locked(id: String) -> Dictionary:
	if not _valid_id(id):
		return _read_error("地图文件名无效")
	var path := DIR.path_join(id)
	var maps_dir := _safe_maps_dir(false)
	if maps_dir == null:
		return _read_error("地图目录不可用")
	if maps_dir.is_link(id):
		return _read_error("地图文件是链接，已拒绝读取")
	if DirAccess.dir_exists_absolute(path):
		return _read_error("该地图编号不是文件")
	maps_dir = null
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _read_error("地图文件不存在或无法读取")
	var check_dir := _safe_maps_dir(false)
	if check_dir == null or check_dir.is_link(id):
		file.close()
		return _read_error("地图目录或目标已变化，已拒绝读取")
	check_dir = null
	var file_length := file.get_length()
	if file_length <= 0:
		file.close()
		return _read_error("地图文件为空")
	if file_length > MAX_MAP_BYTES:
		file.close()
		return _read_error("地图文件超过单档 %d MB 上限" % (MAX_MAP_BYTES / (1024 * 1024)))
	var bytes := file.get_buffer(file_length)
	var after_length := file.get_length()
	file.close()
	if bytes.size() != file_length or after_length != file_length:
		return _read_error("地图文件在读取时发生变化")
	if bytes.size() >= 3 and bytes[0] == 0xEF and bytes[1] == 0xBB and bytes[2] == 0xBF:
		bytes = bytes.slice(3)
	if bytes.is_empty():
		return _read_error("地图文件为空")
	if _utf8_valid_length(bytes, false) != bytes.size():
		return _read_error("地图文件不是有效的 UTF-8 文本")
	var text := bytes.get_string_from_utf8()
	var parser := JSON.new()
	var parse_error := parser.parse(text)
	if parse_error != OK:
		return _read_error("地图 JSON 损坏（第 %d 行）" % parser.get_error_line())
	var parsed = parser.data
	if not (parsed is Dictionary):
		return _read_error("地图顶层必须是字典")
	var doc: Dictionary = parsed
	var document_error := _document_error(doc)
	if not document_error.is_empty():
		return _read_error(document_error)
	if not doc.has("start_hour"):
		doc["start_hour"] = DayClock.DEFAULT_START_HOUR
	if not doc.has("day_seconds"):
		doc["day_seconds"] = DayClock.DEFAULT_DAY_SECONDS
	return {"ok": true, "doc": doc, "error": ""}


static func _listing_title(id: String) -> String:
	var fallback := id.substr(0, id.length() - 5)
	var maps_dir := _safe_maps_dir(false)
	if maps_dir == null or maps_dir.is_link(id):
		return fallback
	var path := DIR.path_join(id)
	maps_dir = null
	if DirAccess.dir_exists_absolute(path):
		return fallback
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return fallback
	var file_length := file.get_length()
	if file_length <= 0 or file_length > MAX_MAP_BYTES:
		file.close()
		return fallback
	var take: int = mini(file_length, TITLE_PREFIX_BYTES)
	var bytes := file.get_buffer(take)
	file.close()
	if bytes.size() != take:
		return fallback
	if bytes.size() >= 3 and bytes[0] == 0xEF and bytes[1] == 0xBB and bytes[2] == 0xBF:
		bytes = bytes.slice(3)
	var valid_length := _utf8_valid_length(bytes, true)
	if valid_length <= 0:
		return fallback
	var title := _extract_title_prefix(bytes.slice(0, valid_length).get_string_from_utf8())
	if title.strip_edges().is_empty():
		return fallback
	return title


static func _serialize_doc(doc: Dictionary) -> String:
	# 让版本和图名始终位于档头，列表只需读取有界前缀也能取得图名。
	var ordered: Dictionary = {"version": doc.get("version"), "title": doc.get("title")}
	for key in doc:
		if key != "version" and key != "title":
			ordered[key] = doc[key]
	return JSON.stringify(ordered, "", false, true)


static func _document_error(doc: Dictionary) -> String:
	if not _is_v1(doc.get("version")):
		return "地图版本不受支持（仅支持 version 1）"
	var title = doc.get("title")
	if not (title is String) or String(title).strip_edges().is_empty():
		return "地图标题无效"
	var day_error := DayClock.validate_config(doc.get("start_hour", DayClock.DEFAULT_START_HOUR), doc.get("day_seconds", DayClock.DEFAULT_DAY_SECONDS))
	if not day_error.is_empty():
		return "地图日时设置无效：" + day_error
	if not _valid_json_value(doc, 0, []):
		return "地图包含超出限制或无法保存的内容"
	return ""


static func _is_v1(value: Variant) -> bool:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return false
	return is_finite(float(value)) and float(value) == float(VERSION)


static func _valid_json_value(value: Variant, depth: int, ancestors: Array) -> bool:
	if depth > MAX_JSON_DEPTH:
		return false
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_STRING:
			return true
		TYPE_FLOAT:
			return is_finite(float(value))
		TYPE_ARRAY:
			for ancestor in ancestors:
				if is_same(ancestor, value):
					return false
			ancestors.append(value)
			var ok := true
			for item in value:
				if not _valid_json_value(item, depth + 1, ancestors):
					ok = false
					break
			ancestors.pop_back()
			return ok
		TYPE_DICTIONARY:
			for ancestor in ancestors:
				if is_same(ancestor, value):
					return false
			ancestors.append(value)
			var ok := true
			for key in value:
				if typeof(key) != TYPE_STRING or not _valid_json_value(value[key], depth + 1, ancestors):
					ok = false
					break
			ancestors.pop_back()
			return ok
		_:
			return false


static func _safe_maps_dir(create: bool) -> DirAccess:
	var user_dir := DirAccess.open("user://")
	if user_dir == null or user_dir.is_link("maps"):
		return null
	if not DirAccess.dir_exists_absolute(DIR):
		if not create:
			return null
		DirAccess.make_dir_absolute(DIR)
		if not DirAccess.dir_exists_absolute(DIR):
			return null
	var maps_dir := DirAccess.open(DIR)
	if maps_dir == null or maps_dir.is_link("."):
		return null
	return maps_dir


static func _valid_id(id: String) -> bool:
	if id.length() < 6 or id.length() > MAX_ID_CHARS:
		return false
	if id.to_utf8_buffer().size() > MAX_ID_BYTES:
		return false
	if not id.ends_with(".json") or id != id.strip_edges():
		return false
	if id.begins_with(".") or id.contains(".."):
		return false
	for index in id.length():
		var code := id.unicode_at(index)
		if code < 0x20 or code == 0x7F:
			return false
		if code == 0x2F or code == 0x5C or code == 0x3A or code == 0x2A or code == 0x3F or code == 0x22 or code == 0x3C or code == 0x3E or code == 0x7C:
			return false
		if (code >= 0x202A and code <= 0x202E) or (code >= 0x2066 and code <= 0x2069) or code == 0x200E or code == 0x200F:
			return false
	var stem := id.substr(0, id.length() - 5)
	if stem.is_empty() or stem.begins_with(".") or stem.ends_with(".") or stem.ends_with(" "):
		return false
	var base := stem.get_slice(".", 0).strip_edges().to_upper()
	if base in _RESERVED_NAMES:
		return false
	return true


static func _new_id() -> String:
	return "map%d%d%s.json" % [Time.get_ticks_usec(), OS.get_process_id(), Crypto.new().generate_random_bytes(8).hex_encode()]


static func _new_temp_id() -> String:
	return "%s%d_%d_%s%s" % [_TEMP_PREFIX, OS.get_process_id(), Time.get_ticks_usec(), Crypto.new().generate_random_bytes(6).hex_encode(), _TEMP_SUFFIX]


static func _discard_temp(temp_id: String) -> void:
	if temp_id.begins_with(_TEMP_PREFIX) and temp_id.ends_with(_TEMP_SUFFIX) and not temp_id.contains("/") and not temp_id.contains("\\"):
		DirAccess.remove_absolute(DIR.path_join(temp_id))


static func _save_error(id: String, message: String) -> Dictionary:
	return {"ok": false, "id": id, "error": message}


static func _read_error(message: String) -> Dictionary:
	return {"ok": false, "doc": {}, "error": message}


static func _utf8_continuation(byte: int) -> bool:
	return byte >= 0x80 and byte <= 0xBF


static func _utf8_step(data: PackedByteArray, index: int) -> int:
	var length := data.size()
	var first := data[index]
	if first <= 0x7F:
		return 1
	if first >= 0xC2 and first <= 0xDF:
		if index + 1 >= length:
			return 0
		return 2 if _utf8_continuation(data[index + 1]) else -1
	if first >= 0xE0 and first <= 0xEF:
		if index + 1 >= length:
			return 0
		var second := data[index + 1]
		if first == 0xE0:
			if second < 0xA0 or second > 0xBF:
				return -1
		elif first == 0xED:
			if second < 0x80 or second > 0x9F:
				return -1
		elif not _utf8_continuation(second):
			return -1
		if index + 2 >= length:
			return 0
		return 3 if _utf8_continuation(data[index + 2]) else -1
	if first >= 0xF0 and first <= 0xF4:
		if index + 1 >= length:
			return 0
		var second := data[index + 1]
		if first == 0xF0:
			if second < 0x90 or second > 0xBF:
				return -1
		elif first == 0xF4:
			if second < 0x80 or second > 0x8F:
				return -1
		elif not _utf8_continuation(second):
			return -1
		if index + 2 >= length:
			return 0
		if not _utf8_continuation(data[index + 2]):
			return -1
		if index + 3 >= length:
			return 0
		return 4 if _utf8_continuation(data[index + 3]) else -1
	return -1


static func _utf8_valid_length(data: PackedByteArray, allow_incomplete_tail: bool) -> int:
	var index := 0
	var length := data.size()
	while index < length:
		var step := _utf8_step(data, index)
		if step > 0:
			index += step
		elif step == 0 and allow_incomplete_tail:
			return index
		else:
			return -1
	return index


static func _skip_json_space(text: String, start: int) -> int:
	var length := text.length()
	var index := start
	while index < length:
		var code := text.unicode_at(index)
		if code == 0x20 or code == 0x09 or code == 0x0A or code == 0x0D:
			index += 1
		else:
			break
	return index


static func _scan_json_string(text: String, start: int) -> int:
	var length := text.length()
	if start < 0 or start >= length or text.unicode_at(start) != 0x22:
		return -1
	var index := start + 1
	while index < length:
		var code := text.unicode_at(index)
		if code == 0x22:
			return index + 1
		if code == 0x5C:
			index += 1
			if index >= length:
				return -1
			var escape := text.unicode_at(index)
			if escape == 0x75:
				if index + 4 >= length:
					return -1
				for offset in range(1, 5):
					var hex := text.unicode_at(index + offset)
					if not ((hex >= 0x30 and hex <= 0x39) or (hex >= 0x41 and hex <= 0x46) or (hex >= 0x61 and hex <= 0x66)):
						return -1
				index += 5
				continue
			if escape == 0x22 or escape == 0x5C or escape == 0x2F or escape == 0x62 or escape == 0x66 or escape == 0x6E or escape == 0x72 or escape == 0x74:
				index += 1
				continue
			return -1
		if code < 0x20:
			return -1
		index += 1
	return -1


static func _skip_json_value(text: String, start: int) -> int:
	var length := text.length()
	var index := _skip_json_space(text, start)
	if index >= length:
		return -1
	var code := text.unicode_at(index)
	if code == 0x22:
		return _scan_json_string(text, index)
	if code == 0x7B or code == 0x5B:
		var closers: Array[int] = []
		while index < length:
			var current := text.unicode_at(index)
			if current == 0x22:
				index = _scan_json_string(text, index)
				if index < 0:
					return -1
				continue
			if current == 0x7B:
				closers.append(0x7D)
			elif current == 0x5B:
				closers.append(0x5D)
			elif current == 0x7D or current == 0x5D:
				if closers.is_empty() or closers[closers.size() - 1] != current:
					return -1
				closers.pop_back()
				if closers.is_empty():
					return index + 1
			index += 1
		return -1
	while index < length:
		var current := text.unicode_at(index)
		if current == 0x20 or current == 0x09 or current == 0x0A or current == 0x0D or current == 0x2C or current == 0x7D or current == 0x5D:
			break
		index += 1
	return index if index > start else -1


static func _extract_title_prefix(text: String) -> String:
	var length := text.length()
	var index := _skip_json_space(text, 0)
	if index >= length or text.unicode_at(index) != 0x7B:
		return ""
	index += 1
	while index < length:
		index = _skip_json_space(text, index)
		if index >= length:
			return ""
		var code := text.unicode_at(index)
		if code == 0x7D:
			return ""
		if code != 0x22:
			return ""
		var key_end := _scan_json_string(text, index)
		if key_end < 0:
			return ""
		var key = JSON.parse_string(text.substr(index, key_end - index))
		if not (key is String):
			return ""
		index = _skip_json_space(text, key_end)
		if index >= length or text.unicode_at(index) != 0x3A:
			return ""
		index = _skip_json_space(text, index + 1)
		if index >= length:
			return ""
		if key == "title" and text.unicode_at(index) == 0x22:
			var value_end := _scan_json_string(text, index)
			if value_end < 0:
				return ""
			var value = JSON.parse_string(text.substr(index, value_end - index))
			if value is String:
				return String(value)
			return ""
		index = _skip_json_value(text, index)
		if index < 0:
			return ""
		index = _skip_json_space(text, index)
		if index >= length:
			return ""
		code = text.unicode_at(index)
		if code == 0x2C:
			index += 1
			continue
		if code == 0x7D:
			return ""
		return ""
	return ""
