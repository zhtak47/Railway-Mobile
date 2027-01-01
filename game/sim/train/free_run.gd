extends RefCounted
## Official dispatches share a high-water mark. Scenarios only read it.
const Save := preload("res://sim/mission/haul_save.gd")
const Record := preload("res://sim/train/salt_record.gd")
const MU := preload("res://sim/train/mu.gd")
const PLAN := "user://campaign.free_train"

static func unlocked() -> bool:
	return not Record.read_routes().is_empty()

static func balance() -> int:
	return Record.balance()

static func valid_plan(row:Dictionary) -> bool:
	if row.has("mu"): return MU.valid_groups(row.mu)
	if not row.get("loco") is String or not row.get("cars") is Array or not row.get("rear_loco",false) is bool: return false
	for c in row.cars:
		if not c is Dictionary or not c.get("wagon_id") is String or not c.get("turrets",[]) is Array: return false
		for gun in c.get("turrets",[]):
			if not gun is String: return false
	return true

static func plan() -> Dictionary:
	if not unlocked(): return {}
	var row := Save.read_record(PLAN)
	if row.get("version")==1 and valid_plan(row): return row
	return {"mu":[MU.preset("CRH2A","ref")],"loco":"loco_frog","cars":[],"rear_loco":false}

static func save_plan(row: Dictionary) -> bool:
	if not unlocked() or not valid_plan(row): return false
	if FileAccess.file_exists(PLAN):
		var old := Save.read_record(PLAN)
		if old.get("version")!=1 or not valid_plan(old): return false
	var out := row.duplicate(true)
	out.version=1
	if out.has("mu"):
		out.cars=[]
		out.rear_loco=false
		out.loco="loco_frog"
	return Save.write(PLAN,out)

