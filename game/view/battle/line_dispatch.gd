extends RefCounted
## One depot, two working consists. The saved plans are departure lists, never live trains.
const Depot := preload("res://sim/mission/salt_depot.gd")
const Slots := preload("res://sim/mission/salt_slots.gd")
const Record := preload("res://sim/train/salt_record.gd")
const Save := preload("res://sim/mission/haul_save.gd")
const MU := preload("res://sim/train/mu.gd")
const Free := preload("res://sim/train/free_run.gd")
var free_mode := false
var inherit := true
var reserve := 0
var base_frog := {}
var host
var salt := false
var route := 0
var note := ""
var plans := {}
var drafts := {}
var preview: SimulationWorld
var saves := [{},{}]
var history := {}
var error := ""

func bind(game) -> void:
	host = game
	base_frog=host.sim.bundle.locos.get("loco_frog",{}).duplicate(true)
	sync_routes()
	if host.get_tree().current_scene.game != host:
		return
	var list := Save.read_record(_path())
	if list.get("version") == 1 and list.get("plans") is Dictionary:
		plans = list.plans
	elif FileAccess.file_exists(_path()):
		error = "编组记录异常，已保留原件"
	var first: Variant = plans.get(1)
	if _valid(first, host.sim):
		_apply(first)

func _path() -> String:
	return host.progress._path.get_basename()+".consists"

func sync_routes() -> void:
	history = Record.read_routes()
	free_mode=not history.is_empty()
	reserve=Free.balance() if free_mode else 0
	saves = Slots.new().records
	host.sim.salt_stock_level = Record.level(history)
	if preview:
		preview.salt_stock_level = host.sim.salt_stock_level

func funds() -> int:
	if not free_mode or not inherit or host.planned_chapter!=0: return 0
	var panel=host.cockpit_hud.garage_panel
	return 0 if panel.sim.all_stock else reserve


func toggle_funds() -> void:
	if not free_mode: return
	var panel=host.cockpit_hud.garage_panel
	if panel.sim.all_stock or host.planned_chapter!=0:
		host._show_toast("试用和经典战役使用独立拨款。",2.0)
		return
	inherit=not inherit
	panel.refresh()
	if panel.terminal.visible: panel.terminal.queue_redraw()


func save_free_plan() -> bool:
	var garage=host.cockpit_hud.garage_panel
	if not free_mode or garage.sim.all_stock or not garage.quote.can_depart: return false
	return Free.save_plan(current())


func unlocked() -> bool:
	return host.sim.unlocked_level >= 2 or not history.is_empty()

func resume_label() -> String:
	for i in 2:
		if not saves[i].is_empty() and not saves[i].get("finished",false):
			return "C  续行" if i == 0 else "L  上一趟"
	return ""

func resume() -> void:
	brief(0 if resume_label().begins_with("C") else 1)

func _valid(entry: Variant, world: SimulationWorld) -> bool:
	if not (entry is Dictionary and entry.get("loco") is String and entry.get("cars") is Array
			and entry.get("rear_loco", false) is bool):
		return false
	for car in entry.cars:
		if not (car is Dictionary and car.get("wagon_id") is String and car.get("turrets") is Array):
			return false
	var b := world.bundle
	var level:Dictionary=b.level.duplicate()
	level.carry=reserve if inherit else 0
	return SimGarageValidator.evaluate_loadout(entry.loco,entry.cars,level,b.locos,b.wagons,b.turrets,
			world.stock_level,world.all_stock,entry.get("rear_loco",false)).can_depart

func _plan_int(row: Dictionary, key: String, fallback: int, low: int, high: int) -> int:
	var raw: Variant = row.get(key, fallback)
	if not (raw is int or raw is float) or not is_finite(float(raw)):
		return fallback
	return clampi(int(raw), low, high)


func restore_first_controls() -> void:
	var first: Variant = plans.get(1)
	if not _valid(first, host.sim) and not (free_mode and first is Dictionary and MU.valid_groups(first.get("mu"))):
		return
	var garage = host.cockpit_hud.garage_panel
	garage.difficulty_index = _plan_int(first, "difficulty", 1, 0, 3)
	garage.variant = _plan_int(first, "wave", 0, 0, 7)


func current() -> Dictionary:
	var garage = host.cockpit_hud.garage_panel
	var entry := {"loco":host.starter_loco,"rear_loco":host.starter_rear_loco,"cars":host.starter_loadout.duplicate(true),
			"difficulty":garage.difficulty_index,"wave":garage.variant,"route":route}
	if garage.mu.active:
		entry.mu = garage.mu.groups.duplicate(true)
	return entry

func record_departure() -> bool:
	if host.get_tree().current_scene.game!=host or host.cockpit_hud.garage_panel.sim.all_stock:
		return true
	var leg := 2 if salt else 1
	plans[leg] = current()
	if not error.is_empty():
		return false
	var old := Save.read_record(_path())
	if FileAccess.file_exists(_path()) and (old.get("version")!=1 or not old.get("plans") is Dictionary):
		error = "编组记录异常，已保留原件"
		return false
	var merged: Dictionary = old.get("plans",{}).duplicate()
	merged[leg] = plans[leg]
	if not Save.write(_path(),{"version":1,"plans":merged}):
		return false
	return true

func _prepare() -> void:
	if preview == null:
		preview = SimulationWorld.new()
		preview.bundle = Depot.prepare_bundle(SimDataLoader.load_bundle(Depot.LEVEL))
	preview.all_stock = false
	preview.unlocked_level = host.sim.unlocked_level
	preview.salt_stock_level = host.sim.salt_stock_level

func _apply(row: Dictionary) -> void:
	host.starter_loco = row.loco
	host.starter_rear_loco = row.get("rear_loco", false)
	host.starter_loadout = row.cars.duplicate(true)

func _transfer() -> void:
	# F2 uses the train the player just left in 01, including unsent changes.
	var first: Dictionary = drafts[1]
	_apply(first)
	var quote := Depot.fleet_quote(preview.bundle,first.loco,first.cars,preview.stock_level,preview.all_stock,first.get("rear_loco",false))
	note = "沿用 01 编组   ·   加挂客12、工03、平37" if quote.can_depart else "保留 01 原车   ·   按 E 调整编组"

func recover_first() -> void:
	if not salt: return
	host.cockpit_hud.garage_panel.mu.active = false
	_transfer()
	host.cockpit_hud.garage_panel.reset_for_leg()

func toggle() -> void:
	if not salt and not unlocked():
		brief()
		return
	select_leg(not salt)

func select_leg(second: bool) -> void:
	var garage = host.cockpit_hud.garage_panel
	host._close_tutorial()
	if salt == second:
		garage.show()
		garage.refresh()
		return
	# Opening 02 directly on an older profile need not inherit the unedited
	# starter train that was built behind the title screen.
	var carry_first: bool = garage.visible or not garage.history.is_empty() or drafts.has(1) or _valid(plans.get(1),host.sim)
	drafts[2 if salt else 1] = current()
	garage.mu.active = false
	garage.mu.large = false
	salt = second
	note = ""
	garage.show()
	if salt:
		_prepare()
		garage.sim = preview
		host.planned_chapter = 0
		host.planned_order = ""
		var chosen: Variant = drafts.get(2, plans.get(2))
		var has_mu: bool = free_mode and chosen is Dictionary and MU.valid_groups(chosen.get("mu"))
		# A working draft can still need funds or track space. Keep it editable.
		var ordinary := drafts.has(2) or _valid(chosen,preview)
		if ordinary:
			_apply(chosen)
			note = "沿用上次海津编组   ·   可点简报更换线路"
		elif carry_first:
			_transfer()
		else:
			var level: Dictionary = preview.bundle.level
			_apply({"loco":level.default_loco,"cars":level.get("suggested_starter_loadout",[])})
			note = "海津初始编组   ·   按 E 改装"
		if has_mu:
			garage.mu.open(chosen.mu)
		if ordinary or has_mu:
			route = clampi(int(chosen.get("route",0)),0,3)
			garage.difficulty_index = clampi(int(chosen.get("difficulty",1)),0,3)
			garage.variant = clampi(int(chosen.get("wave",0)),0,7)
	else:
		garage.sim = host.sim
		var first: Dictionary = drafts[1]
		_apply(first)
		if free_mode and MU.valid_groups(first.get("mu")): garage.mu.open(first.mu)
		garage.difficulty_index = first.difficulty
		garage.variant = first.wave
	garage.reset_for_leg()

func brief(action := -2) -> void:
	var garage = host.cockpit_hud.garage_panel
	host._close_tutorial()
	var page = load("res://view/battle/salt_controller.gd").new()
	page.host = host
	page.process_mode = Node.PROCESS_MODE_ALWAYS
	page.route = route
	page.difficulty = garage.difficulty_index
	page.wave = garage.variant
	host.depot_idle(false)
	host.world.hide()
	host.cockpit_hud.hide()
	host.process_mode = Node.PROCESS_MODE_DISABLED
	host.add_child(page)
	host.get_tree().current_scene.salt = page
	if action >= -1:
		page.depart(action >= 0, maxi(0,action))

func back(page) -> void:
	sync_routes()
	var garage = host.cockpit_hud.garage_panel
	if not salt and not unlocked():
		if not garage.visible:
			host.show_title("salt")
		else:
			garage.refresh()
		return
	if not salt: select_leg(true)
	route = page.route
	garage.difficulty_index = page.difficulty
	garage.variant = page.wave
	if page.settlement.get("ok",false):
		var count := history.size()
		note = "虎岭已签收   ·   自由选关已开放  %d / 4" % count
	garage.show()
	garage.refresh()
