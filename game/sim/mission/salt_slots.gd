extends RefCounted
## A restored train stays in its own slot. A new departure rotates the last
## dispatch only on its first real save, never while browsing the briefing.
const Save := preload("res://sim/mission/haul_save.gd")
const TrackRestore := preload("res://sim/mission/salt_track_restore.gd")
const CURRENT := "user://salt02.dispatch"
const PREVIOUS := "user://salt02.previous"
var paths: Array[String] = [CURRENT, PREVIOUS]
var records: Array[Dictionary] = [{}, {}]
var stamps: Array[String] = ["", ""]
var active := 0
var fresh := true
var warning := ""
var _blocked := false


func _init(current := CURRENT, previous := PREVIOUS) -> void:
	paths.assign([current, previous])
	if not Save.recover(current) or not Save.recover(previous) or not _recover_rotation():
		warning = "上次续行未写完，原件已保留。请检查存档目录。"
		_blocked = true
		return
	for i in 2:
		stamps[i] = _stamp(i)
		if stamps[i].is_empty(): continue
		var row := Save.read_record(paths[i])
		if valid(row): records[i] = row
		else: warning = "续行文件异常，已保护原件。可在本趟内重试。"


static func valid(row: Dictionary) -> bool:
	if row.get("version") != 1 or not row.get("snap") is Dictionary: return false
	var s: Dictionary = row.snap
	if s.get("salt_track_revision",TrackRestore.REVISION) != TrackRestore.REVISION: return false
	if not Save.valid_checkpoint(s) or not s.has_all(["difficulty_index","fuel_pct"]) or not s.combat_stats.get("dispatch") is Dictionary: return false
	var d: Dictionary = s.combat_stats.dispatch
	return preload("res://sim/train/mu_stock.gd").valid_snapshot(s) and d.get("route",-1) in range(4) and s.difficulty_index in range(4) and s.get("variant",0) in range(8) and d.get("guns",[]) is Array


func _stamp(i: int) -> String:
	return FileAccess.get_sha256(paths[i]) if FileAccess.file_exists(paths[i]) else ""


func begin(index: int) -> void:
	fresh = index < 0
	active = maxi(index,0)


func _unchanged(i: int) -> bool:
	if _blocked: return false
	if stamps[i] != _stamp(i) or (records[i].is_empty() and FileAccess.file_exists(paths[i])) or DirAccess.dir_exists_absolute(paths[i]):
		warning = "续行文件异常或已由别处更新。已保留原件，本趟仍可重试。"
		return false
	return true


func _put(i: int, row: Dictionary) -> bool:
	if not _unchanged(i): return false
	if not Save.write(paths[i],row):
		warning = "写入续行失败，检查磁盘空间。本趟仍可重试。"
		return false
	records[i] = row
	stamps[i] = _stamp(i)
	return true


# During a new departure the former previous trip is parked until *both*
# renames have succeeded. Resume an interrupted shift in reverse order.
func _recover_rotation() -> bool:
	var parked := paths[1]+".rotating"
	if not FileAccess.file_exists(parked): return true
	if not FileAccess.file_exists(paths[0]) and DirAccess.rename_absolute(paths[1],paths[0])!=OK:
		return false
	return FileAccess.file_exists(paths[1]) or DirAccess.rename_absolute(parked,paths[1])==OK


func _rotate(temp: String) -> bool:
	var parked := paths[1]+".rotating"
	# Both slots present with the parked file means the last shift finished.
	if FileAccess.file_exists(parked) and DirAccess.remove_absolute(parked)!=OK: return false
	if not records[1].is_empty() and DirAccess.rename_absolute(paths[1],parked)!=OK: return false
	if DirAccess.rename_absolute(paths[0],paths[1])!=OK:
		_blocked = not _recover_rotation()
		return false
	if DirAccess.rename_absolute(temp,paths[0])!=OK:
		_blocked = DirAccess.rename_absolute(paths[1],paths[0])!=OK or not _recover_rotation()
		return false
	if FileAccess.file_exists(parked): DirAccess.remove_absolute(parked)
	return true


func checkpoint(snap: Dictionary) -> bool:
	var row := {"version":1, "snap":snap}
	if not valid(row):
		warning = "本次检查点不完整，保留原有续行。"
		return false
	if fresh and not records[0].is_empty():
		var temp := Save.stage(paths[0],row)
		if not _unchanged(0) or not _unchanged(1):
			if not temp.is_empty(): DirAccess.remove_absolute(temp)
			return false
		if temp.is_empty() or not valid(Save.read_record(temp)) or not _rotate(temp):
			if not temp.is_empty(): DirAccess.remove_absolute(temp)
			warning = "写入续行失败，请检查存档目录和磁盘空间。"
			return false
		records[1] = records[0]
		stamps[1] = stamps[0]
		records[0] = row
		stamps[0] = _stamp(0)
	elif not _put(active,row): return false
	fresh = false
	warning = ""
	return true


func finish() -> bool:
	if fresh or not valid(records[active]): return false
	var row := records[active].duplicate()
	row["finished"] = true
	return _put(active,row)
