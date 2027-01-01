class_name BattleController
extends Node2D

const Kit := preload("res://view/battle/field_kit.gd")
const EffectPolicy := preload("res://view/battle/effect_policy.gd")
const BlastCamera := preload("res://view/battle/blast_camera.gd")
const CLASSIC := "res://data/levels/level_01_beginning.json"
const GRAND := "res://data/levels/level_01_grand.json"
const AirDeliveryView := preload("res://view/battle/air_delivery_view.gd")
var grand_map := true
var _had_lead := false
var line := preload("res://view/battle/line_dispatch.gd").new()
var fast := 1
var combat_clock := preload("res://view/battle/combat_clock.gd").new()
var atmosphere
var world: Node2D
var sim: SimulationWorld
var atlas: SpriteAtlasCache
var sound: SoundController
var cockpit_hud: CockpitHud

var camera: Camera2D
var track_root: Node2D
var track_overlay: Node2D
var sites: Node2D
var outposts: Node2D
var scars: Node2D
var dynamic_canvas: Node2D

var progress := preload("res://sim/train/campaign_progress.gd").new()
const HaulSave := preload("res://sim/mission/haul_save.gd")
const CrewIdentity := preload("res://view/battle/crew_identity.gd")
const CrewRecord := preload("res://sim/train/crew_record.gd")
const SkillRecord := preload("res://sim/train/skill_record.gd")
const CareerRecord := preload("res://sim/train/career_record.gd")
const Agreements := preload("res://sim/mission/transport_agreements.gd")
var career := CareerRecord.new()
var career_board: Control
var career_from_title := false
var planned_pledge := ""
var skills := SkillRecord.new()
var skill_update := ""
var duty_update := ""
var skill_update_until := 0.0
var roster := CrewRecord.new()
var roster_warning := ""
var starter_rear_loco := false
var starter_loco := "loco_saddle"
var starter_loadout: Array = []
var _missed_drop_hint := ""
var in_garage: bool = true
const Chapters := preload("res://sim/mission/story_chapters.gd")
const Orders := preload("res://sim/mission/side_orders.gd")
var planned_chapter := 0
var planned_order := ""
var story_board: Control
var story_guide: Control
var story_from_title := false
var title_screen: Control
var tutorial: Control
var paused_manual: bool = false:
	set(value):
		paused_manual = value
		if value and camera != null:
			_apply_camera_shake(false)
var toast_timer: float = 0.0
var prev_loco_angle: float = 0.0

var switch_flash_timers: Dictionary = {}
var signbox_positions: Dictionary = {}
var battle_fx := preload("res://view/battle/battle_fx.gd").new()
var effect_policy = null
var _next_air_alert := 0.0
const Advice := preload("res://view/battle/turnout_advice.gd")
var peek_mode := 2
var _peek := Vector2.ZERO
var _peek_goal := Vector2.ZERO
var _idle := 1.0
var _rear_weight := 0.0
var _looking_back := false
var _shown_switch := ""


func _ready() -> void:
	if get_tree().current_scene.game == self:
		get_window().title = "%s    |    %s 测试版" % [ProjectSettings.get_setting("application/config/name"), ProjectSettings.get_setting("application/config/version")]
		get_tree().auto_accept_quit = false
		get_window().close_requested.connect(close_game, CONNECT_ONE_SHOT)
	sim = SimulationWorld.new()
	sim.unlocked_level = progress.load_progress()
	sim.salt_stock_level = preload("res://sim/train/salt_record.gd").stock()
	# Test scenes and previews stay in memory unless they provide an isolated roster.
	if get_tree().current_scene.game == self:
		_load_roster()
	var init_bundle := SimDataLoader.load_bundle()
	atlas = SpriteAtlasCache.new()
	atlas.set_loco_whitelist(init_bundle.locos.keys())
	atlas.load_all([],init_bundle.turrets)

	sound = SoundController.new()
	add_child(sound)

	starter_loco = init_bundle.level.default_loco
	starter_loadout = init_bundle["level"].get("suggested_starter_loadout", []).duplicate(true)
	sim.load_level(GRAND if grand_map else CLASSIC, starter_loadout, starter_loco)

	line.bind(self)
	_build_world_nodes()

	cockpit_hud = CockpitHud.new()
	add_child(cockpit_hud)
	cockpit_hud.setup(self)
	line.restore_first_controls()
	var first = line.plans.get(1)
	if line.free_mode and first is Dictionary and preload("res://sim/train/mu.gd").valid_groups(first.get("mu")):
		cockpit_hud.garage_panel.mu.open(first.mu)
	story_guide = preload("res://view/battle/story_guide.gd").new()
	cockpit_hud.add_child(story_guide)
	story_guide.setup(self)
	cockpit_hud.refresh_garage_ui()

	_snap_camera_immediately()
	if get_tree().current_scene.game == self:
		var garage := cockpit_hud.garage_panel
		title_screen = preload("res://view/battle/title_screen.gd").new()
		cockpit_hud.add_child(title_screen)
		title_screen.setup(self)
		tutorial = preload("res://view/battle/garage_tutorial.gd").new()
		garage.add_child(tutorial)
		tutorial.setup(self)
		for key in garage.buttons:
			if key != "tutorial":
				garage.buttons[key].button_down.connect(_close_tutorial)
		show_title("")


# A depot page fully covers the map. Keep the camera and simulation state intact
# for the next departure, and restore the caller's frame limit on handoff.
var _prior_fps := -1

func depot_idle(active: bool) -> void:
	if get_tree().current_scene.game != self:
		return
	if active:
		world.hide()
		if _prior_fps < 0 and (Engine.max_fps == 0 or Engine.max_fps > 60):
			_prior_fps = Engine.max_fps
			Engine.max_fps = 60
	elif _prior_fps >= 0:
		if Engine.max_fps == 60:
			Engine.max_fps = _prior_fps
		_prior_fps = -1


func show_title(prefer: String) -> void:
	if not in_garage or not title_screen:
		return
	_close_tutorial()
	cockpit_hud.garage_panel.hide()
	depot_idle(true)
	title_screen.open(prefer)
	sound.set_menu_music(true)


func enter_from_title(key: String) -> void:
	if key == "editor":
		depot_idle(false)
		sound.set_menu_music(false)
		var surface := CanvasLayer.new()
		surface.layer = 72
		surface.process_mode = PROCESS_MODE_ALWAYS
		add_child(surface)
		var desk := preload("res://view/editor/workbench.gd").new()
		surface.add_child(desk)
		desk.setup(self)
		get_tree().current_scene.desk = desk
		return
	if key == "salt":
		if line.unlocked():
			line.select_leg(true)
			cockpit_hud.garage_panel.open_terminal()
		else:
			line.brief()
		return
	if key in ["garage","resume"] and line.salt:
		line.select_leg(false)
	var garage := cockpit_hud.garage_panel
	garage.show()
	garage.from_title = key in ["crew","skills"]
	match key:
		"story":
			open_story(true)
		"career":
			open_career(true)
		"crew":
			garage.show_crew(true)
		"skills":
			garage._open_skills()
		"resume":
			resume_haul()
			if in_garage:
				show_title("garage")
		"garage":
			garage.open_terminal()


func entered_depot() -> void:
	if line.salt or progress.unlocked_level != 1:
		return
	var seen := progress._path.get_basename() + ".garage_seen"
	if not FileAccess.file_exists(seen) and not FileAccess.file_exists(haul_path()):
		toggle_tutorial()
		var marker := FileAccess.open(seen,FileAccess.WRITE)
		if marker:
			marker.store_8(1)
			marker.close()
		else:
			push_warning("无法记录教程已读状态，下次进整备库将再次显示。")


func open_story(from_title := false, preview := 0) -> void:
	if not in_garage:
		return
	_close_tutorial()
	story_from_title = from_title
	cockpit_hud.garage_panel.hide()
	if not story_board:
		story_board = preload("res://view/battle/story_board.gd").new()
		cockpit_hud.add_child(story_board)
		story_board.setup(self)
	career.load_record()
	if preview == 0:
		preview = planned_chapter if planned_chapter else career.story_next()
	story_board.open(from_title, preview)


func close_story() -> void:
	story_board.hide()
	if story_from_title and title_screen:
		show_title("story")
	else:
		cockpit_hud.garage_panel.show()
		cockpit_hud.refresh_garage_ui()


func stage_chapter(n: int, order_kind := "") -> void:
	if not in_garage or (n and career.story_plan(n).is_empty()):
		return
	if line.salt: line.select_leg(false)
	var garage := cockpit_hud.garage_panel
	planned_chapter = n
	planned_order = order_kind if n and order_kind in ["favor","hunt"] else ""
	if n:
		var chapter := Chapters.chapter(n)
		sim.all_stock = false
		garage.mu.active=false
		grand_map = chapter.grand
		garage._choose_corridor(garage.full_corridor or chapter.long, chapter.long)
	story_from_title = false
	garage.from_title = false
	garage.set_outfitting(false)
	close_story()


func chapter_active() -> bool:
	if not planned_chapter or sim.all_stock or not career.error.is_empty():
		return false
	var chapter := Chapters.chapter(planned_chapter)
	return chapter.grand == grand_map and chapter.long == (grand_map and cockpit_hud.garage_panel.long_haul)


func open_career(from_title := false) -> void:
	if not in_garage:
		return
	_close_tutorial()
	career_from_title = from_title
	cockpit_hud.garage_panel.hide()
	if not career_board:
		career_board = preload("res://view/battle/career_board.gd").new()
		cockpit_hud.add_child(career_board)
		career_board.setup(self)
	career.load_record()
	career_board.open(from_title)


func close_career() -> void:
	career_board.hide()
	if career_from_title and title_screen:
		show_title("career")
	else:
		cockpit_hud.garage_panel.show()
		cockpit_hud.refresh_garage_ui()


func pledge_block(id: String) -> String:
	if id.is_empty():
		return ""
	if sim.all_stock:
		return "试用不计声望与成就"
	if not career.error.is_empty():
		return "请检查车队档案"
	var item := Agreements.offer(id)
	if item.is_empty():
		return "约定不可用"
	if career.score < item.need:
		return "还需 %d 点声望" % (item.need-career.score)
	match id:
		"escort":
			for car: Dictionary in starter_loadout:
				if sim.bundle.wagons.get(car.wagon_id,{}).get("role","") == "bounty":
					return ""
			return "需加挂押运车"
		"local":
			if not grand_map:
				return "仅限松川谷地"
		"loops":
			if not grand_map or not cockpit_hud.garage_panel.long_haul:
				return "需选择长途联运"
	return ""


func _close_tutorial() -> void:
	if tutorial and tutorial.visible:
		toggle_tutorial()


func toggle_tutorial() -> void:
	var garage := cockpit_hud.garage_panel
	if not tutorial or garage.drag_car >= 0:
		return
	if not tutorial.visible:
		garage.set_outfitting(false)
	tutorial.visible = not tutorial.visible
	garage._finish("tutorial",tutorial.visible)
	garage.queue_redraw()


func _load_roster() -> void:
	career = CareerRecord.new(progress._path.get_basename() + ".career.json")
	career.load_record()
	var crew_path := progress._path.get_basename() + ".crew.json"
	if FileAccess.file_exists(progress._path) and not FileAccess.file_exists(crew_path):
		var backup := progress._path + ".precrew"
		if not FileAccess.file_exists(backup) and DirAccess.copy_absolute(progress._path, backup) != OK:
			roster_warning = "旧进度备份失败，原档保持不变。"
	roster = CrewRecord.new(crew_path)
	if not roster.load_record():
		roster_warning = roster.error
	skills = SkillRecord.new(progress._path.get_basename() + ".skills.json")
	if not skills.load_record():
		roster_warning = skills.error


func skill_xp() -> int:
	return roster.xp + skills.extra_xp


func skill_level() -> int:
	return SkillRecord.level_for(skill_xp())


func haul_path() -> String:
	return progress._path.get_basename() + ".haul"


func save_haul() -> bool:
	if in_garage or not sim.long_haul or sim.phase != "playing":
		return false
	sim.save_checkpoint("联运交班")
	_consume_sim_events()
	return HaulSave.write(haul_path(), {"loco":starter_loco, "rear_loco":starter_rear_loco, "loadout":starter_loadout, "all_stock":sim.all_stock, "snap":sim.checkpoints.back(),
		"projectiles":sim.projectiles, "emergency":sim.emergency_braking, "shift":sim.shift_delay,
		"marks":battle_fx._saved_marks, "falling":battle_fx._saved_falling, "clock":battle_fx._saved_clock})


func resume_haul() -> void:
	if not in_garage:
		return
	var data := HaulSave.read(haul_path())
	var garage := cockpit_hud.garage_panel
	if data.is_empty() or not sim.bundle.locos.has(data.loco):
		garage.buttons.brief_resume.text = "存档已损坏"
		return
	var snap: Dictionary = data.snap
	sim.all_stock = is_same(data.get("all_stock"), true)
	starter_loco = data.loco
	starter_rear_loco = is_same(data.get("rear_loco"),true)
	starter_loadout = data.loadout
	grand_map = true
	garage.difficulty_index = snap.difficulty_index
	garage.variant = snap.variant
	garage._choose_corridor(true,true)
	garage.mu.active=false
	if snap.combat_stats.has("mu_power"):
		if not line.free_mode or not preload("res://sim/train/mu.gd").valid_groups(snap.combat_stats.get("mu_manifest")):
			_show_toast("联运编组无法恢复，原档已保留。",3.0)
			return
		garage.mu.open(snap.combat_stats.mu_manifest)
	garage.show_briefing(false)
	# The saved departure, including an old departure with no agreement, wins.
	planned_chapter = 0
	planned_order = ""
	planned_pledge = ""
	_depart_from_garage(int(snap.combat_stats.get("carry",0)))
	if in_garage:
		return
	sim.checkpoints.assign([snap])
	battle_fx._checkpoint_count = 1
	battle_fx._saved_marks = data.marks
	battle_fx._saved_falling.assign(data.falling)
	battle_fx._saved_clock = data.clock
	sim.retry_from_checkpoint(true)
	effect_policy.begin_day(sim)
	story_guide.depart()
	_consume_sim_events()
	# Keep the actual speed on resumption. A normal retry still starts in neutral.
	sim.player.speed_kmh = snap.player.speed_kmh
	sim.player.target_speed_kmh = snap.player.target_speed_kmh
	sim.player.throttle_index = snap.player.throttle_index
	sim.projectiles.assign(data.get("projectiles",[]))
	for round_data in sim.projectiles:
		sim.shot_serial = maxi(sim.shot_serial, int(round_data.get("shot_id", 0)))
	sim.emergency_braking = data.get("emergency",false)
	sim.shift_delay = data.get("shift",0.0)
	atlas.warm_cars(sim.player.cars)
	atlas.prepare_contacts(sim)
	paused_manual = true
	var active := Agreements.current(sim.combat_stats)
	_show_toast("已恢复联运    点「继续」行车\n" + (active if active else CrewIdentity.shift_text(sim.crew,roster)), 6.0)


func close_game(exit_code: int = 0) -> void:
	if get_tree().current_scene.game == self and sim.long_haul and not in_garage and sim.phase == "playing":
		if not save_haul():
			push_warning("无法写入联运存档，保留上次存档。")
	process_mode = Node.PROCESS_MODE_DISABLED
	atlas.finish_warmup()
	await sound.stop_and_clear()
	get_tree().quit(exit_code)


func _build_world_nodes() -> void:
	var mw := float(sim.bundle["level"]["map_size"][0])
	var mh := float(sim.bundle["level"]["map_size"][1])

	if world != null:
		world.free()
		battle_fx = preload("res://view/battle/battle_fx.gd").new()
		atmosphere = null
	world = Node2D.new()
	add_child(world)
	var land := preload("res://view/battle/grand_landscape.gd").new()
	world.add_child(land)
	land.setup(self)
	sites = preload("res://view/battle/field_sites.gd").new()
	world.add_child(sites)
	sites.setup(land)
	outposts = preload("res://view/battle/field_outposts.gd").new()
	world.add_child(outposts)
	outposts.setup(self,land)
	var buildings := preload("res://view/battle/field_buildings.gd").new()
	world.add_child(buildings)
	buildings.setup(self)
	if grand_map:
		var home := preload("res://view/battle/field_home.gd").new()
		world.add_child(home)
		home.setup(self,land)
	var bridges := preload("res://view/battle/field_bridge.gd").new()
	world.add_child(bridges)
	bridges.setup(self)
	track_root = Node2D.new()
	track_root.z_index = 20
	world.add_child(track_root)
	# Lay both branches' sleepers before either railhead, including at merging turnouts.
	var bed := ShaderMaterial.new()
	bed.shader = preload("res://view/battle/field_rails.gdshader")
	bed.set_shader_parameter("ballast_tex",preload("res://assets/terrain/ground_ballast.png"))
	bed.set_shader_parameter("layer", 1)
	var steel := ShaderMaterial.new()
	steel.shader = bed.shader
	steel.set_shader_parameter("layer", 2)
	var finish := preload("res://view/battle/rail_verge.gd").new(sim)
	for edge: Dictionary in sim.graph.edges.values():
		var line := Line2D.new()
		line.points = edge.pts
		line.width = 48.0
		line.joint_mode = Line2D.LINE_JOINT_SHARP
		line.texture = land.earth
		line.material = bed
		line.texture_mode = Line2D.LINE_TEXTURE_TILE
		line.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		track_root.add_child(line)
		var heads := line.duplicate() as Line2D
		heads.z_index = 2
		heads.material = steel
		line.add_child(heads)
		finish.mount(line,edge,sim.graph)

	preload("res://view/battle/home_points.gd").lay(track_root,sim.graph.yard,finish,bed,steel)
	# Turnout indicators and signs sit between rails and trains.
	_precompute_signbox_positions()
	track_overlay = _TrackOverlayDrawer.new(self)
	track_overlay.z_index = 26
	world.add_child(track_overlay)

	# Ground scars, rolling stock and the fog overlay share the game clock.
	world.add_child(battle_fx)
	battle_fx.setup(sim.bundle["level"])
	scars = preload("res://view/battle/field_scars.gd").new()
	world.add_child(scars)
	scars.setup(self,land)
	dynamic_canvas = _DynamicWorldDrawer.new(self)
	dynamic_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	dynamic_canvas.z_index = 60
	world.add_child(dynamic_canvas)

	# Leave room for the HUD at the southern boundary.
	camera = Camera2D.new()
	camera.zoom = Vector2(0.94, 0.94)
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = int(mw)
	camera.limit_bottom = int(mh + 260.0)
	world.add_child(camera)
	camera.make_current()
	# An outgoing Camera2D can relinquish the viewport at frame end.
	camera.make_current.call_deferred()
	var rail_signals := preload("res://view/battle/rail_signals.gd").new()
	rail_signals.name = "RailSignals"
	world.add_child(rail_signals)
	rail_signals.setup(self)
	if not sim.graph.yard.roads.is_empty():
		var yard_points:=preload("res://view/battle/home_points.gd").new()
		world.add_child(yard_points)
		yard_points.setup(self)

	if grand_map:
		atmosphere = preload("res://view/battle/grand_atmosphere.gd").new()
		world.add_child(atmosphere)
		atmosphere.river_material = land.brushes[land.RIVER]
		atmosphere.setup(self,sites.vents)
	_install_effect_policy()


func _install_effect_policy() -> void:
	effect_policy = EffectPolicy.new()
	if battle_fx != null:
		battle_fx.bind_effect_policy(effect_policy)
	if atmosphere != null:
		atmosphere.bind_effect_policy(effect_policy)
	effect_policy.changed.connect(_refresh_effect_policy)
	_refresh_effect_policy()


func _reset_effect_policy() -> void:
	if battle_fx != null:
		battle_fx.low_effects = false
	_install_effect_policy()


func _refresh_effect_policy() -> void:
	if scars != null and is_instance_valid(scars):
		scars.visible = effect_policy != null and effect_policy.allows("scars")


func _outward_junction_tangent(eid: String, nid: String) -> Vector2:
	var e: Dictionary = sim.graph.edges[eid]
	var elen := float(e["length"])
	if String(e["from"]) == nid:
		var p0: Vector2 = sim.graph.sample_raw_edge(eid, 0.0)["pos"]
		var p1: Vector2 = sim.graph.sample_raw_edge(eid, minf(32.0, elen))["pos"]
		var d := p1 - p0
		return d.normalized() if d.length_squared() > 1e-4 else Vector2.RIGHT
	var p_end: Vector2 = sim.graph.sample_raw_edge(eid, elen)["pos"]
	var p_in: Vector2 = sim.graph.sample_raw_edge(eid, maxf(0.0, elen - 32.0))["pos"]
	var d2 := p_in - p_end
	return d2.normalized() if d2.length_squared() > 1e-4 else Vector2.LEFT


func _branch_visual_direction(eid: String, nid: String) -> Vector2:
	# Sample 250u along the branch so tangent-aligned turnout curves show clear [→] vs [↘] separation!
	var e: Dictionary = sim.graph.edges[eid]
	var elen := float(e["length"])
	var probe := minf(250.0, elen * 0.55)
	if String(e["from"]) == nid:
		var p0: Vector2 = sim.graph.sample_raw_edge(eid, 0.0)["pos"]
		var p1: Vector2 = sim.graph.sample_raw_edge(eid, probe)["pos"]
		var d := p1 - p0
		return d.normalized() if d.length_squared() > 1e-4 else Vector2.RIGHT
	var p_end: Vector2 = sim.graph.sample_raw_edge(eid, elen)["pos"]
	var p_in: Vector2 = sim.graph.sample_raw_edge(eid, maxf(0.0, elen - probe))["pos"]
	var d2 := p_in - p_end
	return d2.normalized() if d2.length_squared() > 1e-4 else Vector2.LEFT


func _friendly_edge_name(eid: String) -> String:
	if sim.graph.edges.has(eid) and sim.graph.edges[eid].label != "":
		return sim.graph.edges[eid].label
	return String({
		"e_west_outer": "北侧外绕直通线",
		"e_west_loop": "西南客车回环线 [D]",
		"e_west_neck": "西咽喉主干线",
		"e_river_north": "北路混凝土大桥",
		"e_river_south": "南路木栈桥线",
		"e_crater_arc": "乱石高地弧线",
		"e_depot_north": "北线补给站道",
		"e_depot_south": "南线跑道兵站道",
		"e_east_neck": "新仓咽喉调车牵出线",
		"e_fort_line": "三峰要塞终点线",
		"e_yard_entry": "浦山储油站进库线",
		"e_yard_t1": "油库 1 道 [补给金 B]",
		"e_yard_lead_2": "油库 2/3 道咽喉",
		"e_yard_t2": "油库 2 道 [油罐车 P]",
		"e_yard_t3": "油库 3 道尽头线",
	}.get(eid, eid))


func _precompute_signbox_positions() -> void:
	signbox_positions.clear()
	var mh := float(sim.bundle["level"]["map_size"][1])
	for nid: String in sim.graph.nodes.keys():
		var n: Dictionary = sim.graph.nodes[nid]
		if String(n["type"]) != "junction":
			continue
		var npos: Vector2 = n["pos"]
		var trunk_eid := String(n["trunk"])
		var branches: Array = n["branches"]
		var t_in := -_outward_junction_tangent(trunk_eid, nid)
		var t_b0 := _outward_junction_tangent(String(branches[0]), nid)
		var t_b1 := _outward_junction_tangent(String(branches[mini(1, branches.size() - 1)]), nid)
		var avg_b := (t_b0 + t_b1).normalized()
		var n_right := Vector2(-t_in.y, t_in.x)
		# Place upright [↘] signal box on the outer/clear side of the turnout (never covering the rails!)
		var side_sign := -1.0 if avg_b.dot(n_right) > 0.08 else 1.0
		var cand := npos + n_right * (side_sign * 56.0)
		if cand.y < 52.0 or cand.y > mh - 52.0:
			cand = npos - n_right * (side_sign * 56.0)
		signbox_positions[nid] = cand


func _depart_from_garage(saved_credit: int = -1) -> void:
	var garage := cockpit_hud.garage_panel
	if garage.terminal.visible or garage.briefing or garage.crew_open or garage.skills_open or (title_screen and title_screen.visible) or (career_board and career_board.visible) or (story_board and story_board.visible):
		return
	_close_tutorial()
	if line.salt:
		if garage.quote.can_depart:
			line.brief(-1)
		return
	var change_map := bool(sim.bundle.level.get("grand", false)) != grand_map or sim.long_haul != (grand_map and garage.long_haul)
	var active := planned_pledge if pledge_block(planned_pledge).is_empty() else ""
	var plan := career.story_plan(planned_chapter) if chapter_active() else {}
	if not plan.is_empty() and not planned_order.is_empty():
		plan["order"] = planned_order
	var use_mu:bool=garage.mu.active and garage._mu_available()
	var extra:int=line.funds() if saved_credit<0 else saved_credit
	var res := sim.load_level(GRAND if grand_map else CLASSIC, [] if use_mu else starter_loadout, "loco_frog" if use_mu else starter_loco,
		garage.difficulty_index, garage.variant, roster.roles, Crypto.new().generate_random_bytes(12).hex_encode(), garage.full_corridor, garage.long_haul,
		skills.picks.slice(0, skill_level()), roster.members, roster.active_levels(), active, plan, false if use_mu else starter_rear_loco, garage.mu.groups if use_mu else [], 9 if use_mu else 0, extra)
	if not bool(res.get("ok", false)):
		_show_toast("发车未通过检查：" + str(res.get("errors",[])), 4.0)
		return
	fast = 1
	var plan_stored := saved_credit>=0 or line.record_departure()
	planned_pledge = ""
	planned_order = ""
	if not plan.is_empty():
		planned_chapter = 0
	story_guide.depart()
	var has_lead:bool=sim.graph.edges.has("_mu_lead_track")
	if change_map or has_lead or _had_lead:
		_build_world_nodes()
	_had_lead=has_lead
	switch_flash_timers.clear()
	cockpit_hud.minimap_pan_active = false
	var booked: Array[String] = []
	for entry: Dictionary in starter_loadout:
		var id := String(entry.wagon_id)
		if sim.bundle.wagons[id].role not in ["combat", "support"] and id not in booked:
			booked.append(id)
	atlas.warm_cars(sim.player.cars)
	atlas.set_extra_stock(booked)
	atlas.set_enemy_pack(garage.enemy_pack())
	cockpit_hud.reset_field_shop()
	paused_manual = false
	_missed_drop_hint = ""
	skill_update_until = 0.0
	in_garage = false
	depot_idle(false)
	world.show()
	effect_policy.begin_day(sim)
	cockpit_hud.dispatch.refresh()
	_reset_battle_fx()
	switch_flash_timers.clear()
	cockpit_hud.garage_panel.visible = false
	cockpit_hud.outcome_panel.visible = false
	sound.set_menu_music(false)
	sound.set_muted(false)
	sound.play_sfx("train_whistle", 0.02)
	var first := "开往 D 站，留意客车停车标。" if sim.combat_stats.has("operations") else "前往西南折返线 D 站卸客。鼠标瞄准，按住左键连续开火。"
	if not active.is_empty():
		first += "\n" + Agreements.current(sim.combat_stats)
	elif sim.all_stock:
		first += "\n试用发车，本趟不计声望与成就。"
	if not plan_stored: first += "\n未能保存本次编组，进度独立记录。"
	_show_toast(first, 5.0)
	_snap_camera_immediately()


func _camera_hud_y_shift() -> float:
	if camera == null or cockpit_hud == null:
		return 0.0
	return (cockpit_hud.get_bottom_hud_height() * 0.5) / maxf(0.2, camera.zoom.y)


# Camera2D applies offset in world units after clamping and following. Invert
# the real canvas first, then remove only that cosmetic displacement.
func world_target(pixel: Vector2) -> Vector2:
	return get_canvas_transform().affine_inverse() * pixel - camera.offset


func _apply_camera_shake(active: bool) -> void:
	if battle_fx.camera_kick == Vector2.ZERO and camera.offset == Vector2.ZERO:
		return
	var view := get_canvas_transform().affine_inverse() * get_viewport_rect()
	view.position -= camera.offset
	var bounds := Rect2(camera.limit_left, camera.limit_top,
		camera.limit_right - camera.limit_left, camera.limit_bottom - camera.limit_top)
	var kick := BlastCamera.offset(battle_fx, active, camera.zoom.x, view, bounds)
	if camera.offset != kick:
		camera.offset = kick


func _reset_peek() -> void:
	_peek_goal = Vector2.ZERO
	_peek = Vector2.ZERO
	_idle = 1.0


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_reset_peek()
		_release_fire()
		# Salt inherits this callback but borrows the host HUD and handles its own pause.
		if process_mode == Node.PROCESS_MODE_DISABLED or in_garage or paused_manual:
			return
		if not is_instance_valid(cockpit_hud) or cockpit_hud.ctrl != self:
			return
		if sim.phase == "playing" and not cockpit_hud.dispatch.opened and not cockpit_hud.field_shop_open:
			paused_manual = true
			_show_toast("切出窗口，行车已暂停。点「继续」行车。", 5.0)


func _observe_mouse(point: Vector2, area: Vector2) -> void:
	_idle = 0.0
	var uv := point / area
	var edge := (uv - Vector2(0.5, 0.5)) * 2.0
	var pressure := ((edge.abs() - Vector2.ONE * 0.56) / 0.44).clamp(Vector2.ZERO, Vector2.ONE)
	_peek_goal = edge.sign() * pressure * area * Vector2(0.22, 0.16) * (0.5 * peek_mode)


func _advance_view(dt: float) -> void:
	_idle += dt
	if _idle <= 0.65:
		_peek = _peek.lerp(_peek_goal, 1.0 - exp(-10.5 * dt))
	else:
		_peek *= exp(-1.151293 * dt)
		if _peek.length_squared() < 0.04:
			_peek = Vector2.ZERO
	# Only actual motion commits the new end. Shifting through neutral must leave the view alone.
	if absf(sim.player.speed_kmh) > 0.5:
		_looking_back = sim.player.speed_kmh < 0.0
	_rear_weight = move_toward(_rear_weight, 1.0 if _looking_back else 0.0, dt / 0.78)


func _driving_focus() -> Vector2:
	var t := smoothstep(0.0, 1.0, _rear_weight)
	var focus: Vector2
	if t <= 0.0:
		focus = _end_focus(1)
	elif t >= 1.0:
		focus = _end_focus(-1)
	else:
		focus = _end_focus(1).lerp(_end_focus(-1), t)
	# Frame the designated coach and the stop line together. Start panning
	# earlier on a long consist so the track never appears to run backwards.
	if sim.combat_stats.has("operations") and not sim.manifest_state[0].done:
		var op: Dictionary = sim.combat_stats.operations
		var coach := sim.player.get_car_by_instance(sim.Valley.PASSENGER)
		if coach.get("edge_id","") == op.edge and coach.hp > 0.0:
			var gap: float = absf(coach.raw_s - (op.start+op.end)*0.5)
			var blend := 1.0 - smoothstep(1050.0, 1900.0+sim.player.total_length()*1.8, gap)
			if blend > 0.0:
				var platform: Vector2 = sim.graph.sample_raw_edge(op.edge,(op.start+op.end)*0.5).pos
				var aim: Vector2 = coach.pos + (platform - (coach.pos as Vector2)).limit_length(530.0 / camera.zoom.x)*0.5
				focus = focus.lerp(aim + Vector2(0,_camera_hud_y_shift()),blend)
	if not sim.air_order.is_empty():
		var landing := sim.air_drop_pose()
		if not landing.is_empty():
			var t_air := float(sim.air_order.elapsed)
			var follow := smoothstep(0.0, 1.5, t_air) * (1.0 - smoothstep(8.0, 10.0, t_air))
			focus = focus.lerp(landing.pos + Vector2(0, _camera_hud_y_shift() - 46.0), follow)
	return focus + _peek / camera.zoom


func _end_focus(sign_dir: int) -> Vector2:
	var tip := sim.player.get_rear_bumper_loc(sim.graph) if sign_dir < 0 else sim.player.get_front_bumper_loc(sim.graph)
	var tangent := Vector2.RIGHT.rotated(tip.angle) * sign_dir
	var inset := minf(sim.player.total_length() * 0.32, 200.0 / camera.zoom.x)
	var look := clampf(absf(sim.player.speed_kmh) * 2.1, 30.0, 165.0)
	return (tip.pos as Vector2) + tangent * (look - inset) + Vector2(0.0, _camera_hud_y_shift())


func _snap_camera_immediately() -> void:
	var loco := sim.player.find_loco()
	if not loco.is_empty() and camera != null:
		# A replaced world can leave the viewport with no active Camera2D.
		# Rebind our driving camera before framing the train after a handoff.
		if camera.is_inside_tree() and not camera.is_current():
			camera.make_current()
		cockpit_hud.minimap_pan_active = false
		_reset_peek()
		_looking_back = sim.get_active_travel_sign() < 0
		_rear_weight = 1.0 if _looking_back else 0.0
		_shown_switch = sim.find_nearest_unlocked_or_ahead_junction()
		camera.position = _driving_focus()


func key(k:int) -> void:
	if in_garage or paused_manual or sim.phase!="playing": return
	if k==KEY_K:
		request_cab_change()
	elif k==KEY_U and sim.combat_stats.get("mu_power",[]).size()>1:
		var count:int=sim.combat_stats.mu_power.size()
		var target:=(int(sim.combat_stats.mu_repair_target)+2)%(count+1)-1
		sim.combat_stats.mu_repair_target=target
		_show_toast("抢修目标   "+["自动分配","A 组","B 组","C 组","D 组"][target+1],2.5)
	elif k==KEY_H:
		cockpit_hud._open_field_shop()


func request_cab_change() -> void:
	if paused_manual or in_garage or cockpit_hud.field_shop_open:
		return
	if sim.combat_stats.has("mu_power") and not is_zero_approx(sim.player.speed_kmh):
		_show_toast("停稳后按 K 换端。",2.0)
		return
	var result := sim.apply_command({"action":"switch_cab"})
	if sim.combat_stats.has("mu_power"):
		if result.ok:
			cockpit_hud.minimap_pan_active = false
			_reset_peek()
			_looking_back = sim.player.rear_cab
		_show_toast("已切至 %s 端，当前为零档。"%sim.combat_stats.mu_cab if result.ok else "另一端不可用。",2.0)
		return
	if result.get("reason") == "NO_REAR_LOCO":
		_show_toast("在车库按 K 加挂尾机即可换端。", 2.0)


func _send_cmd(cmd: Dictionary) -> void:
	if in_garage or cockpit_hud.field_shop_open:
		return
	if paused_manual and sim.combat_stats.has("operations") and cmd.action in ["job_whistle","couple_manual"]:
		return
	if String(cmd.get("action", "")) == "brake":
		cockpit_hud.minimap_pan_active = false
	if cmd.get("action") == "toggle_switch" and not cmd.has("node_id"):
		var current := sim.find_nearest_unlocked_or_ahead_junction()
		if current.is_empty():
			_show_toast("附近没有可切换的道岔", 1.6)
			return
		# The yard panel follows return_switch directly, even before the next map redraw.
		if current != _shown_switch and current != sim.return_switch:
			_shown_switch = current
			_show_toast("已换到%s，再按 Q 确认" % sim.graph.nodes[current].label, 2.2)
			return
		cmd = {"action":"toggle_switch","node_id":current}
	var result := sim.apply_command(cmd)
	if cmd.action == "job_whistle":
		sound.play_sfx("train_whistle")
		if not result.ok:
			_show_toast("驶入邮袋或哨岗两侧标线后，按 W 鸣笛。", 2.2)
	if result.get("reason") == "MISSION_CAR":
		_show_toast("专车辆不能摘下。到 D 站卸客，把油罐车送到三峰基地。", 4.0)


func _release_fire() -> void:
	if sim != null and sim.firing_held:
		sim.apply_command({"action":"set_firing", "held":false})


func _input(event: InputEvent) -> void:
	if story_board and story_board.visible:
		if event is InputEventKey or event is InputEventJoypadButton or event is InputEventAction:
			get_viewport().set_input_as_handled()
			story_board.handle(event)
		return
	if career_board and career_board.visible:
		if event is InputEventKey or event is InputEventJoypadButton or event is InputEventAction:
			get_viewport().set_input_as_handled()
			career_board.handle(event)
		return
	if title_screen and title_screen.visible:
		if event is InputEventKey or event is InputEventJoypadButton or event is InputEventAction:
			get_viewport().set_input_as_handled()
			title_screen.handle(event)
		return
	if not in_garage and cockpit_hud and cockpit_hud.outcome_panel.visible and event is InputEventKey:
		if event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_ESCAPE, KEY_T]:
			get_viewport().set_input_as_handled()
			if event.pressed and not event.echo:
				var retry := cockpit_hud.outcome_retry
				if not retry.disabled and (event.keycode==KEY_T or (event.keycode!=KEY_ESCAPE and retry.primary)):
					retry.pressed.emit()
				elif event.keycode!=KEY_T:
					cockpit_hud.outcome_return.pressed.emit()
		return
	if in_garage and cockpit_hud and cockpit_hud.garage_panel.terminal.visible:
		return
	if in_garage and event.is_pressed():
		if event.is_echo() and event is InputEventKey and event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_ESCAPE, KEY_SPACE]:
			get_viewport().set_input_as_handled()
			return
		if tutorial and tutorial.visible and (event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_cancel")):
			get_viewport().set_input_as_handled()
			_close_tutorial()
			return
	# A release over the HUD or while paused never reaches the world click handler.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_release_fire()
	if event is InputEventMouseMotion and not in_garage and not paused_manual and cockpit_hud != null:
		var area := get_viewport_rect().size - Vector2(0, cockpit_hud.get_bottom_hud_height())
		if cockpit_hud.minimap_pan_active or event.position.y >= area.y or get_viewport().gui_get_hovered_control() != null:
			_peek_goal = Vector2.ZERO
			_idle = 0.0
		elif event.relative.length_squared() > 4.0 and peek_mode > 0 and sim.phase == "playing":
			_observe_mouse(event.position, area)
	if event is InputEventKey and cockpit_hud != null and cockpit_hud.dispatch.handle(event):
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if story_board and story_board.visible:
		return
	if career_board and career_board.visible:
		return
	if title_screen and title_screen.visible:
		return
	if cockpit_hud.dispatch.opened:
		return
	if cockpit_hud.field_shop_open:
		if event.is_action_pressed("station_action"):
			cockpit_hud._couple_nearby()
		elif event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel") or (event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_H or event.physical_keycode == KEY_H)):
			cockpit_hud.close_field_shop()
		return
	if in_garage:
		if cockpit_hud.garage_panel.terminal.visible or cockpit_hud.garage_panel.skills_open:
			return
		if cockpit_hud.garage_panel.crew_open:
			if event.is_action_pressed("ui_cancel"):
				cockpit_hud.garage_panel.show_crew(false)
			return
		if cockpit_hud.garage_panel.briefing:
			if event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_accept"):
				cockpit_hud.garage_panel.back_briefing()
			return
		var garage := cockpit_hud.garage_panel
		if event.is_action_pressed("ui_cancel"):
			if not garage.back_step():
				garage.open_terminal()
		elif event is InputEventKey and event.pressed and not event.echo and not garage.outfitting and event.keycode == KEY_Q:
			garage.open_terminal()
		elif event is InputEventKey and event.pressed and not event.echo and not garage.outfitting and event.keycode == KEY_I:
			if line.salt: line.brief()
			else: garage.show_briefing(true)
		elif event is InputEventKey and event.pressed and not event.echo and line.salt and not garage.outfitting and event.keycode in [KEY_C,KEY_L]:
			var slot := int(event.keycode==KEY_L)
			if not line.saves[slot].is_empty(): line.brief(slot)
		elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_E:
			garage._toggle_bench()
		elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_G and not garage.outfitting:
			open_career(false)
		elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_B and not garage.outfitting and not line.salt:
			open_story()
		elif event.is_action_pressed("ui_accept"):
			if not garage.back_step() and not cockpit_hud.depart_btn.disabled:
				_depart_from_garage()
		return

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F and sim.phase=="playing":
		toggle_fast()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F9:
		_show_toast(effect_policy.toggle_day(sim),2.2)
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F8:
		battle_fx.low_effects = not battle_fx.low_effects
		_apply_camera_shake(false)
		_show_toast("减少环境特效  /  F8 恢复" if battle_fx.low_effects else "完整环境特效  /  F8 精简", 2.2)
		return
	if paused_manual and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_B:
		return_to_depot()
		return
	if event.is_action_pressed("toggle_map"):
		cockpit_hud.toggle_minimap()
		return
	if event.is_action_pressed("pause"):
		paused_manual = not paused_manual
		fast = 1
		_release_fire()
		var pause_note := "暂停    P 继续\n" + CrewIdentity.shift_text(sim.crew,roster)
		if sim.combat_stats.has("pledge"):
			pause_note += "\n" + Agreements.current(sim.combat_stats)
		_show_toast(pause_note if paused_manual else "恢复行车", 5.0 if paused_manual else 2.2)
		return

	if sim.phase != "playing":
		return

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_W and sim.combat_stats.has("operations"):
		_send_cmd({"action":"job_whistle"})
		return
	if event is InputEventKey and event.pressed and not event.echo and sim.combat_stats.has("story"):
		if event.keycode == KEY_B:
			story_guide.toggle()
			return
		if event.keycode == KEY_W:
			story_guide.whistle()
			return
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_V or event.physical_keycode == KEY_V):
		peek_mode = (peek_mode + 1) % 3
		_reset_peek()
		_show_toast(Advice.camera_mode(peek_mode), 1.9)
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_U and sim.combat_stats.has("mu_power"):
		key(KEY_U)
		return
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_H or event.physical_keycode == KEY_H):
		cockpit_hud._open_field_shop()
		return
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode==KEY_Y or event.physical_keycode==KEY_Y) and not sim.graph.yard.roads.is_empty():
		_show_toast(sim.graph.yard.select(sim.player),2.)
		return
	if event.is_action_pressed("station_action"):
		_send_cmd({"action":"couple_manual"})
		return
	# Allow throwing switches even while paused!
	if event.is_action_pressed("switch_track"):
		_send_cmd({"action": "toggle_switch"})
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			camera.zoom = (camera.zoom * 1.08).clamp(Vector2(0.58, 0.58), Vector2(1.32, 1.32))
			return
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			camera.zoom = (camera.zoom / 1.08).clamp(Vector2(0.58, 0.58), Vector2(1.32, 1.32))
			return
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			var room := get_viewport_rect().size - Vector2(0,cockpit_hud.get_bottom_hud_height())
			if paused_manual or not Rect2(Vector2.ZERO,room).has_point(mb.position) or mb.position.y < 54.0: return
			if cockpit_hud.minimap_pan_active or get_viewport().gui_get_hovered_control() != null: return
			if SimulationWorld.Sorties.ready(sim):
				if not sim.apply_command({"action":"designate","pos":world_target(mb.position)}).ok:
					_show_toast("选近些，避开已有守区",1.4)
			return
		elif mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var wpos := world_target(mb.position)
			if _try_click_world_junction(wpos):
				sim.apply_command({"action": "set_firing", "held": false})
				return
			if not paused_manual:
				sim.apply_command({"action": "set_firing", "held": true, "pos": wpos})
			return

	if paused_manual:
		return

	if event is InputEventKey and event.pressed and not event.echo and (event.keycode in [KEY_0, KEY_KP_0] or event.physical_keycode in [KEY_0, KEY_KP_0]):
		_send_cmd({"action":"set_speed_kmh","speed_kmh":0.0})
	elif event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_C or event.physical_keycode == KEY_C):
		_send_cmd({"action":"coast"})
	elif event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_K or event.physical_keycode == KEY_K):
		request_cab_change()
	elif event.is_action_pressed("throttle_up"):
		_send_cmd({"action": "throttle_up"})
	elif event.is_action_pressed("throttle_down"):
		_send_cmd({"action": "throttle_down"})
	elif event.is_action_pressed("brake"):
		_send_cmd({"action": "brake"})
	elif event.is_action_pressed("reverse"):
		_send_cmd({"action": "reverse"})


func _try_click_world_junction(wpos: Vector2) -> bool:
	var best_id := ""
	var best_d := 1e9
	for nid: String in sim.graph.nodes.keys():
		var n: Dictionary = sim.graph.nodes[nid]
		if String(n["type"]) != "junction":
			continue
		if n.get("return_closed",false):
			continue
		var d_rail := wpos.distance_to(n["pos"])
		var sb_pos: Vector2 = signbox_positions.get(nid, n["pos"])
		var d_sign := wpos.distance_to(sb_pos)
		var eff_d := minf(d_rail, d_sign)
		if (d_rail <= 54.0 or d_sign <= 38.0) and eff_d < best_d:
			best_d = eff_d
			best_id = nid
	if best_id != "":
		sim.apply_command({"action": "toggle_switch", "node_id": best_id})
		return true
	return false


func return_to_depot() -> void:
	if in_garage or not paused_manual or sim.phase!="playing": return
	if sim.long_haul and not save_haul():
		_show_toast("联运续行未能保存，请留在本趟重试。")
		return
	_release_fire()
	fast = 1
	in_garage = true
	depot_idle(true)
	atlas.release_trip()
	paused_manual = false
	_reset_effect_policy()
	sound.set_muted(true)
	sound.set_menu_music(true)
	cockpit_hud.set_toast_text("")
	cockpit_hud.garage_panel.show()
	cockpit_hud.refresh_garage_ui()


func toggle_fast() -> void:
	if in_garage or paused_manual or sim.phase != "playing": return
	fast = 3 - fast
	_show_toast("行车  ×%d     ·     F 切换倍速" % fast, 1.8)


func _process(dt: float) -> void:
	if toast_timer > 0.0:
		toast_timer = maxf(0.0, toast_timer - dt)
		if toast_timer <= 0.0:
			cockpit_hud.set_toast_text("")

	for nid: String in switch_flash_timers.keys():
		var rem := float(switch_flash_timers[nid]) - dt
		if rem <= 0.0:
			switch_flash_timers.erase(nid)
		else:
			switch_flash_timers[nid] = rem

	var active_sim := (not in_garage) and (not paused_manual) and sim.phase == "playing"
	var ang_rate := 0.0
	if not active_sim or cockpit_hud.minimap_pan_active:
		_reset_peek()
	if active_sim:
		sim.apply_command({"action": "aim", "pos": world_target(get_viewport().get_mouse_position())})
		var elapsed := combat_clock.advance(sim, dt, fast, battle_fx, _consume_sim_events)
		atlas.prepare_contacts(sim)
		var loco := sim.player.find_loco()
		if not loco.is_empty():
			var cur_a := float(loco["angle"])
			ang_rate = absf(angle_difference(prev_loco_angle, cur_a)) / maxf(elapsed, 0.001)
			prev_loco_angle = cur_a
			var target_cam: Vector2
			if cockpit_hud.minimap_pan_active:
				target_cam = cockpit_hud.minimap_pan_world + Vector2(0.0, _camera_hud_y_shift())
			else:
				_advance_view(dt)
				target_cam = _driving_focus()
			camera.position = camera.position.lerp(target_cam, 1.0 - exp(-5.8 * dt))
		_emit_loco_chug_and_damage_smoke(elapsed)
	elif not in_garage and cockpit_hud.minimap_pan_active:
		var target_pan := cockpit_hud.minimap_pan_world + Vector2(0.0, _camera_hud_y_shift())
		camera.position = camera.position.lerp(target_pan, clampf(dt * 7.5, 0.0, 1.0))

	_consume_sim_events()
	_apply_camera_shake(active_sim and sim.phase == "playing")

	var loco_ref := sim.player.find_loco()
	if active_sim and sim.phase == "playing" and sim.player.has_car_instance("car_pax_01"):
		_hint_passenger_route(loco_ref)
	sound.update_train_state(sim, active_sim and sim.phase == "playing", ang_rate, dt)

	if atmosphere != null and not in_garage:
		atmosphere.advance(dt if active_sim else 0.0)
	if not in_garage:
		_shown_switch = sim.find_nearest_unlocked_or_ahead_junction()
	cockpit_hud.refresh_all(dt)
	if not in_garage:
		track_overlay.queue_redraw()
		dynamic_canvas.queue_redraw()


func _hint_passenger_route(loco: Dictionary) -> void:
	var edge := String(loco.edge_id)
	if edge == _missed_drop_hint:
		return
	if edge == "e_west_outer":
		_missed_drop_hint = edge
		_show_toast("已驶入外绕线。倒回西侧岔口，退清后转往 D 站。", 7.0)
	elif edge == "e_west_neck":
		_missed_drop_hint = edge
		_show_toast("尚未卸客。整列通过道岔后转向西南折返线，倒车进入 D 站。", 7.0)
	elif edge == "e_west_loop" and sim.combat_stats.has("operations"):
		var op: Dictionary = sim.combat_stats.operations
		var coach := sim.player.get_car_by_instance("car_pax_01")
		if coach.get("edge_id","") == op.edge and coach.raw_s >= op.start - maxf(1750.0,sim.stopping_distance_u()+750.0):
			_missed_drop_hint = edge
			_show_toast("D 站 · 对准客车中心，停稳后 E 交客。", 3.1)
	elif edge == "e_west_loop" and sim.player.speed_kmh > 95.0:
		_missed_drop_hint = edge
		_show_toast("前方 D 站，请减速至 95 km/h 以下，让列尾客车通过卸客标。", 6.0)


func _credit_crew(stop: String) -> void:
	if sim.all_stock or sim.crew.run_id.is_empty():
		return
	var before := skill_xp()
	var base := stop in ["D","P","F"]
	var prev_xp := roster.member_xp.duplicate() if base else []
	var credited := roster.award(sim.crew.run_id, stop, sim.crew.members) if base else skills.award(sim.crew.run_id, stop)
	if not credited:
		var reason: String = roster.error if base else skills.error
		if not reason.is_empty():
			roster_warning = reason
			_show_toast(reason, 6.0)
		return
	skill_update = "车队 Lv.%02d   +%d XP" % [skill_level(),skill_xp()-before]
	if skill_level() > SkillRecord.level_for(before):
		skill_update += "   升级"
	duty_update = ""
	if base and sim.crew.members.size()==4:
		var gains: Array[int] = []
		for post in 4:
			var id: int = post * 3 + sim.crew.members[post]
			gains.append(roster.member_xp[id] - prev_xp[id])
		if gains.min() == gains.max():
			duty_update = "当班各 +%d XP" % gains[0] if gains[0] else "当班已全部满级"
		else:
			duty_update = "当班合计 +%d XP" % gains.reduce(func(a,b): return a+b, 0)
	skill_update_until = sim.sim_time + 5.0


func _manual_style(id: String) -> String:
	return SoundController.manual_style(sim.bundle.turrets.get(id, {}))


func _consume_sim_events() -> void:
	for ev in sim.pop_events():
		var t := String(ev["type"])
		match t:
			"JOB_PAID":
				_credit_crew(ev.job_id)
			"SWITCH_THROWN", "SWITCH_REALIGNED":
				sound.play_sfx("switch_throw", 0.04)
				var snid := String(ev.get("node_id", ""))
				if snid != "":
					switch_flash_timers[snid] = 0.65
					if t == "SWITCH_THROWN" and sim.graph.nodes.has(snid):
						var nd: Dictionary = sim.graph.nodes[snid]
						var b_eid := String((nd["branches"] as Array)[int(nd["switch_index"])])
						_show_toast(Advice.thrown(nd.label, _friendly_edge_name(b_eid)), 2.4)
			"SWITCH_LOCKED_REJECT":
				_show_toast(Advice.locked_text(), 2.8)
			"TURNOUT_CLEARED":
				sound.play_sfx("notice", 0.02)
				_show_toast(Advice.cleared(sim.graph.nodes[ev.node_id].label), 3.5)
			"CROSSING_BELL":
				sound.play_sfx("crossing_bell", 0.018)
			"GRAND_NOTICE":
				if ev.get("bell", false):
					sound.play_sfx("notice", 0.025)
				_show_toast(ev.message, 4.0)
			"CAR_DROPPED":
				sound.play_sfx("couple_clank", 0.06)
				if ev.zone_id == "z_pax_drop":
					_credit_crew("D")
					cockpit_hud.offer_field_wagon(int(ev.get("transport_bonus", 0)))
				else:
					_show_toast("已摘车，当前载重 %d。" % int(ev.new_weight), 3.0)
			"FIELD_ORDER_CANCELLED":
				_show_toast(cockpit_hud.order_reason(ev.reason) + "　已解除预留。", 3.5)
			"CAR_COUPLED":
				sound.play_sfx("couple_clank", 0.03)
				if bool(ev.get("field_purchase", false)):
					_show_toast("列尾接妥。可用资金 $%d。" % ev.cash, 3.0)
				else:
					var end_name := "列首" if ev.at_front else "列尾"
					if ev.car_instance_id == "car_oil_01":
						_credit_crew("P")
						var support: String = sim.combat_stats.get("operations",{}).get("support_note","")
						_show_toast(("%s接油 · 退清道岔后转往三峰。" % end_name) + ("\n"+support if not support.is_empty() else ""), 6.0)
					else:
						_show_toast("车辆已重新接入%s。已取消的押运不会恢复。" % end_name, 3.0)
			"COUPLE_MISSED":
				_show_toast("未接上车辆。沿同一股道靠近，停稳后按 E 接挂。", 4.0)
			"ESCORT_RETURNED":
				_show_toast("接油完毕，护送车已归还。按 R 倒车，退清道岔。", 4.0)
			"COUPLE_NO_SPACE":
				_show_toast("止挡前空间不足。退车后重新接挂。", 4.0)
			"COUPLE_SLOW_FIRST":
				_show_toast("先降至 %.0f km/h 以内，再按 E 接挂。" % ev.limit_kmh, 3.0)
			"COUPLE_TOO_FAST":
				sound.play_sfx("buffer_thud", 0.04)
				_show_toast("接挂超速，车辆受损（%.1f km/h）。挂最低档靠近。" % (ceilf(ev.speed_kmh * 10.0) / 10.0), 4.0)
			"SUPPLY_STARTED":
				_show_toast("%s开始补给，储备 %.1f%%。" % [ev.name, sim.supply_remaining()], 2.5)
			"SUPPLY_EMPTY":
				_show_toast("%s耗尽，剩余储备 %.1f%%。" % [ev.name, sim.supply_remaining()], 2.5)
			"EMERGENCY_REPAIR":
				_show_toast("抢救车已出动，机车恢复 %d 点耐久。本趟救援已用完。" % ev.amount, 3.0)
			"BOUNTY_LOST":
				_show_toast("%s%s，这笔押运订单取消。其余货单继续有效。" % [ev.name, "已摘下" if ev.reason == "dropped" else "报废"], 4.0)
			"ENERGY_LOW":
				if sim.fuel_pct > 15.0:
					continue
				_show_toast("能源不足 15%。按 C 惰行，按 H 抢修补能。",4.0)
			"ENERGY_EMPTY":
				if sim.fuel_pct > 0.0:
					continue
				_show_toast("能源耗尽，仍可制动。按 H 抢修补能。",6.0)
			"TRAIN_OVERLOADED":
				_show_toast("列车超载！限速 15 km/h。检查牵引余量。", 5.0)
			"BONUS_COLLECTED":
				sound.play_sfx("notice", 0.04)
				var bkind := String(ev.get("kind", ""))
				var summary := "拾取抢修包，修复 %d 点耐久" % roundi(ev.repaired) if bkind == "repair" else "领取补给，资金 +$%d" % ev.amount
				if ev.get("fuel",0) > 0:
					summary += "，能源 +%.1f%%" % ev.fuel
				_show_toast(summary, 3.5)
			"AREA_WARNING", "RED_ALERT_OPEN":
				sound.play_sfx("dispatch_alert", 0.0)
			"GARRISON_ALERT":
				cockpit_hud.alerts.announce("%s    /    守军出动" % ev.title, sim.sim_time + 3.0)
			"BUILDING_LOST":
				sound.field_sound("explosion_heavy", ev.pos, sim)
				battle_fx._explode(ev.pos,clampf(ev.size*1.13,76,196),true)
				if ev.disabled:
					var site: Dictionary=sim.structures.sites[ev.site]
					var nameplate: String=sim.garrisons.forts.get(ev.site,{"field":"敌军机场","strip":"简易机场","garage":"敌军车厂","store":"敌军补给站","post":"敌军碉堡"}.get(site.kind,"敌军据点"))
					var production: bool=site.kind in ["field","strip","garage"] or sim.garrisons.forts.has(ev.site)
					_show_toast(nameplate+("不再增援。守军仍在作战。" if production else "已失守。"),3.3)
				elif ev.kind=="hangar":
					_show_toast("机库已毁  ·  机场还剩 %d 座机库。" % sim.structures.sites[ev.site].cores,2.7)
			"ENEMY_SPAWNED", "RESERVE_ACTIVATED":
				if ev.get("domain") == "air" and sim.sim_time >= _next_air_alert:
					_next_air_alert = sim.sim_time + 9.0
					sound.play_sfx("enemy_plane_pass", 0.05)
					cockpit_hud.alerts.announce("空袭警报！敌机逼近", sim.sim_time + 2.4)
			"WEAPON_FIRED":
				var style := ""
				if ev.side == "player":
					style = _manual_style(ev.get("catalog_id", ""))
					sound.manual_action(style, sim.sim_time)
				elif ev.side in ["ally", "enemy"]:
					var area := get_viewport_rect()
					area.size.y -= cockpit_hud.get_bottom_hud_height()
					var view := get_canvas_transform().affine_inverse() * area
					sound.field_sound("near_" + String(ev.side), ev.pos, sim, view)
				if ev.side == "player" or sim.is_visible(ev.pos):
					battle_fx.fired(ev, style, atlas)
			"PROJECTILE_IMPACT":
				battle_fx.impact(ev)
				BlastCamera.impact(battle_fx, sim, ev, camera.get_screen_center_position() - camera.offset)
				if ev.side == "player" and ev.hit in ["enemy", "building"] and sim.is_visible(ev.pos):
					sound.manual_contact(ev.hit, sim.sim_time)
				elif ev.hit == "ground" and ev.domain != "air":
					var surface := battle_fx._surface(ev.pos)
					sound.field_sound("earth_hit" if surface == "land" else surface + "_hit", ev.pos, sim)
			"ENEMY_KILLED":
				sound.field_sound("explosion_heavy", ev.pos, sim)
				battle_fx.killed(ev, camera.get_screen_center_position() - camera.offset)
			"PLAYER_CAR_HIT":
				sound.car_strike(ev, sim)
				battle_fx.car_hit(ev, sim.player.cars)
			"CHECKPOINT_SAVED":
				battle_fx.sync_checkpoint(sim, int(ev.index))
			"CHECKPOINT_RESTORED":
				skill_update_until = 0.0
				cockpit_hud.reset_field_shop()
				_missed_drop_hint = ""
				sound.reset_battle_audio()
				battle_fx.restore_checkpoint(sim, ev.get("pending_fx", []))
				_next_air_alert = 0.0
				cockpit_hud.alerts.announce("", 0.0)
				_apply_camera_shake(false)
				_snap_camera_immediately()
			"BUFFER_CONTACT":
				if ev.node_id != "n_fort_buf" and sim.phase == "playing":
					var stop: Dictionary = sim.graph.nodes[ev.node_id]
					var warning := "撞挡受损" if ev.speed_kmh > stop.max_arrival_kmh else "已停车"
					_show_toast("%s  ·  %s（%.1f km/h）。%s" % [stop.label, warning, ev.speed_kmh, "按 R 退清道岔。" if ev.node_id != "n_start" else "挂正档驶出。"], 3.5)
			"MANIFEST_INCOMPLETE":
				sound.play_sfx("notice", 0.02)
				var reason := "缺少专车车辆，请从检查点重试。"
				if sim.player.has_car_instance("car_pax_01"):
					reason = "尚未卸客，须回西南 D 站留置客车。"
				elif not sim.player.has_car_instance("car_oil_01"):
					reason = "未带油罐。按 R 退出要塞线，再按 Q 转向油库 2 道。"
				_show_toast("要塞拒收  ·  " + reason, 5.0)
			"BUFFER_REJECTED":
				sound.play_sfx("buffer_thud", 0.02)
				if ev["code"] == "RETRACT_REQUIRED":
					_show_toast("继续倒车。退离止挡至少 %d u 后再靠挡。" % SimulationWorld.BUFFER_RETRACT_U, 5.5)
				else:
					_show_toast("靠挡过快（%.1f km/h）。请退离止挡 %du，再以低于 %s km/h 的速度靠挡。" % [
						ev["speed_kmh"], SimulationWorld.BUFFER_RETRACT_U, String.num(ev["limit_kmh"])
					], 5.5)
			"BUFFER_REARMED":
				_show_toast("列车已退清。重新靠挡。", 3.5)
			"MISSION_WON":
				_credit_crew("F")
				if ev.get("bounty_count",0) > 0:
					_credit_crew("bounty")
				ev.career = career.settle(sim,ev)
				if ev.career.has("story"):
					ev.career.story.previous = career.story_total()-career.story_best(8)
				if sim.long_haul:
					_credit_crew("haul")
					var old := HaulSave.read(haul_path())
					if ev.career.state != "error" and not old.is_empty() and old.snap.crew.run == sim.crew.run_id:
						DirAccess.remove_absolute(haul_path())
				cockpit_hud.set_toast_text("")
				sound.play_sfx("train_whistle", 0.0)
				var first_clear := sim.unlocked_level == 1
				var note := ""
				if sim.all_stock:
					note = "试用车次   ·   不计解锁、经验与战绩，正式编组已保留。"
				elif progress.complete_level(1):
					sim.unlocked_level = maxi(sim.unlocked_level, progress.unlocked_level)
					if first_clear:
						note = "海津军港已开放。回库整备 02，查看新机车和武装。"
					elif not ev.has("story") and not sim.combat_stats.has("story"):
						note = "三峰已签收这批油。海津调车，港区三处工区等你接班。下趟军费另拨。"
				else:
					note = "解锁进度未能保存，请检查存档目录。"
				if line.free_mode and not sim.all_stock and sim.combat_stats.get("carry",0)>0:
					var amount:=preload("res://sim/train/salt_record.gd").retain(sim)
					if amount>0:
						line.reserve=amount
						note="自由选关   ·   下次可继承 $%d"%amount
					else: note="继承余额未能保存，原记录已保留。"
				cockpit_hud.show_outcome(ev, note)
				sound.set_victory_music(true)
			"MISSION_FAILED":
				sound.play_sfx("explosion_heavy", 0.0)
				cockpit_hud.set_toast_text("")
				cockpit_hud.show_outcome(ev)


func _reset_battle_fx() -> void:
	sound.reset_battle_audio()
	combat_clock.remainder = 0.0
	battle_fx.reset(sim)
	_next_air_alert = 0.0
	cockpit_hud.alerts.announce("", 0.0)
	_apply_camera_shake(false)


func _emit_loco_chug_and_damage_smoke(dt: float) -> void:
	battle_fx.emit_train_smoke(dt, sim, sim.bundle.locos[starter_loco].propulsion)


func _step_visual_fx(dt: float) -> void:
	battle_fx.step(dt, sim)
	_apply_camera_shake(not paused_manual and not in_garage and sim.phase == "playing")


func _show_toast(msg: String, duration: float = 3.5) -> void:
	cockpit_hud.set_toast_text(msg)
	toast_timer = duration


# ===========================================================================
# Layer z=26: Authentic Turnout Switch Blades, On-Rail Rings & Upright [↘] Signboxes
# ===========================================================================
class _TrackOverlayDrawer extends Node2D:
	const West = preload("res://view/battle/west_rail_marks.gd")
	var blades := {}
	var ctrl: BattleController

	func _init(c: BattleController) -> void:
		ctrl = c

	func _stamp(p: Vector2, code: String, radius: float, ink: Color, pulse: float) -> void:
		draw_circle(p, radius, Color("#16170fd4"), true, -1, true)
		for i in 4:
			var angle := PI * 0.5 * i
			draw_arc(p, radius-2, angle+0.1, angle+1.47, 14, Color(ink,pulse), 3, true)
		draw_circle(p, radius-7, Color("#c0b280a1"), false, 1, true)
		draw_string(Kit.font(true),p+Vector2(-radius,8),code,HORIZONTAL_ALIGNMENT_CENTER,radius*2,24,ink)

	func _draw() -> void:
		var sim := ctrl.sim
		var half_gauge := float(sim.bundle["scale"]["track_visuals"]["rail_gauge_px"]) * 0.5
		var pulse := 0.86 + 0.14 * sin(float(Time.get_ticks_msec()) * 0.0045)

		var view := (get_canvas_transform().affine_inverse() * get_viewport_rect()).grow(520)
		if not sim.skill_ids.is_empty():
			preload("res://view/battle/map_skill_view.gd").draw(self,sim)
		# 1. On-Rail Segmented Zone & Bonus Rings (drawn flat on track beneath train wheels!)
		for z: Dictionary in sim.bundle["level"].get("zones", []):
			if not z.has("edge_id"):
				continue
			var sr: Array = z["s_range"]
			var mpos: Vector2 = sim.graph.sample_raw_edge(String(z["edge_id"]), 0.5 * (float(sr[0]) + float(sr[1])))["pos"]
			if not view.has_point(mpos):
				continue
			var is_drop: bool = z.type == "dropoff"
			if is_drop and sim.combat_stats.has("operations"):
				continue
			_stamp(mpos, "D" if is_drop else "P", 34.0, Kit.GOLD if is_drop else Kit.LIME, pulse)

		for b: Dictionary in sim.bundle["level"].get("bonuses", []):
			var bid := String(b["id"])
			if sim.collected_bonuses.has(bid):
				continue
			var bpos: Vector2 = sim.graph.sample_raw_edge(String(b["edge_id"]), float(b["s"]))["pos"]
			if not view.has_point(bpos):
				continue
			var repair: bool = b.get("kind", "") == "repair"
			_stamp(bpos, "+" if repair else "$", 23.0, Kit.LIME if repair else Kit.GOLD, pulse)

		# 2. Buffer Stopblocks & Authentic Turnout Switch Blades + Upright [↘] Signal Signboxes
		var ahead_id := ctrl._shown_switch
		var font := Kit.font(true)
		for lane in ["e_yard_t1", "e_yard_t2", "e_yard_t3"]:
			if not sim.graph.edges.has(lane):
				continue
			var label := "1   补给金" if lane == "e_yard_t1" else ("2   接油 P" if lane == "e_yard_t2" else "3   尽头线")
			var flag: Vector2 = sim.graph.sample_raw_edge(lane, sim.graph.get_edge_length(lane) - 81.0).pos
			if not view.has_point(flag):
				continue
			var ink := Color("#f9c663") if lane == "e_yard_t2" else Kit.PAPER
			draw_line(flag - Vector2(0, 18), flag - Vector2(0, 53), Kit.INK, 4.0)
			draw_rect(Rect2(flag - Vector2(48, 68), Vector2(96, 28)), Kit.INK)
			draw_rect(Rect2(flag - Vector2(48, 68), Vector2(96, 28)), ink, false, 1.0)
			draw_string(font, flag - Vector2(47, 48), label, HORIZONTAL_ALIGNMENT_CENTER, 94.0, 15, ink)

		for nid: String in sim.graph.nodes.keys():
			var n: Dictionary = sim.graph.nodes[nid]
			var npos: Vector2 = n["pos"]
			if not view.has_point(npos):
				continue
			var ntype := String(n["type"])

			if ntype == "buffer":
				var in_eid := ""
				for eid: String in sim.graph.edges.keys():
					var ed: Dictionary = sim.graph.edges[eid]
					if String(ed["from"]) == nid or String(ed["to"]) == nid:
						in_eid = eid
						break
				var out_t := ctrl._outward_junction_tangent(in_eid, nid) if in_eid != "" else Vector2.LEFT
				var buf_ang := (-out_t).angle()
				draw_set_transform(npos, buf_ang, Vector2.ONE)
				draw_rect(Rect2(-10, -21, 20, 42), Color("#10161F"), true)
				draw_rect(Rect2(-8, -19, 16, 38), Color("#B83228"), true)
				draw_rect(Rect2(-8, -9, 16, 6), Color("#E8D89A"), true)
				draw_rect(Rect2(-8, 3, 16, 6), Color("#E8D89A"), true)
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
				continue

			if ntype != "junction" or n.get("return_closed",false):
				continue

			var branches: Array = n["branches"]
			if branches.size() < 2:
				continue
			var sw_idx := clampi(int(n["switch_index"]), 0, branches.size() - 1)
			var act_eid := String(branches[sw_idx])
			var inact_eid := String(branches[1 - sw_idx])
			var locked := String(n["locked_by"]) != ""
			var flash_t := float(ctrl.switch_flash_timers.get(nid, 0.0))

			var b_dir := 1 if String(sim.graph.edges[act_eid]["from"]) == nid else -1
			var inact_dir := 1 if String(sim.graph.edges[inact_eid]["from"]) == nid else -1
			var act_len := sim.graph.get_edge_length(act_eid)
			var inact_len := sim.graph.get_edge_length(inact_eid)
			if West.handles(sim, nid):
				West.draw_switch(self, sim, nid, flash_t, blades)
			else:
				# Mark the routes only once the two track beds have separated.
				var key := nid + "/" + act_eid
				if not blades.has(key):
					var left := PackedVector2Array()
					var right := PackedVector2Array()
					var d := 0.0
					while d < minf(420.0, minf(act_len, inact_len) * 0.8):
						var path := sim.graph.sample_directed(act_eid, d, b_dir)
						var other := sim.graph.sample_directed(inact_eid, d, inact_dir)
						var side := Vector2.UP.rotated(path.angle) * half_gauge
						left.append(path.pos - side)
						right.append(path.pos + side)
						if path.pos.distance_to(other.pos) >= 36.0:
							break
						d += 6.0
					blades[key] = {"rails": [left, right], "split": d}
				var split: float = blades[key].split
				for points in blades[key].rails:
					draw_polyline(points, Color("#40392e"), 3.6, true)
					draw_polyline(points, Color("#ffe87c") if flash_t > 0.0 else Color("#cec6ae"), 1.65, true)
				if inact_len > split + 10.0:
					var cut_smp := sim.graph.sample_directed(inact_eid, split, inact_dir)
					var cut_p: Vector2 = cut_smp["pos"]
					var cut_n := Vector2.UP.rotated(float(cut_smp["angle"]))
					draw_line(cut_p - cut_n * 13.0, cut_p + cut_n * 13.0, Color("#10161F"), 6.0)
					draw_line(cut_p - cut_n * 11.0, cut_p + cut_n * 11.0, Color(0.82, 0.28, 0.24, 0.85), 3.0)

				var chev_col := Color(1.0, 0.92, 0.48, 0.96) if flash_t > 0.0 else Color(Kit.LIME, 0.88)
				if locked:
					chev_col = Color("#ffba34")
				for step_d: float in [split + 8.0, split + 57.0]:
					if step_d >= act_len - 15.0:
						continue
					var smp := sim.graph.sample_directed(act_eid, step_d, b_dir)
					var cp: Vector2 = smp["pos"]
					var ca := float(smp["angle"])
					var cf := Vector2.RIGHT.rotated(ca)
					var cn := Vector2(-cf.y, cf.x)
					var chev := PackedVector2Array([cp - cf * 6.0 - cn * 7.0, cp + cf * 5.0, cp - cf * 6.0 + cn * 7.0])
					draw_polyline(chev, Color("#10161F"), 4.6, true)
					draw_polyline(chev, chev_col, 2.2, true)

			# E) Upright Square [↘] Signal Signbox beside the turnout (uses 250u diverging branch angle!)
			var sb_pos: Vector2 = ctrl.signbox_positions.get(nid, npos + Vector2(0, -54))
			draw_line(npos, sb_pos, Color("#10161F"), 4.0)
			draw_line(npos, sb_pos, Color("#566676"), 1.8)

			var box := Rect2(sb_pos-Vector2(22,22),Vector2(44,44))
			Kit.plate(self,box)
			Kit.plate(self,box.grow(-5),true)

			var sign_dir := ctrl._branch_visual_direction(act_eid, nid)
			var arr_col := Color("#FFE87C") if flash_t > 0.0 else (Color("#ffba34") if locked else Kit.LIME)
			var tip := sb_pos + sign_dir * 13.0
			var tail := sb_pos - sign_dir * 12.0
			var wing_n := Vector2(-sign_dir.y, sign_dir.x)
			draw_line(tail, tip, Color("#10161F"), 6.5)
			draw_line(tail, tip, arr_col, 3.4)
			var head_poly := PackedVector2Array([
				tip + sign_dir * 2.0,
				tip - sign_dir * 8.5 + wing_n * 6.5,
				tip - sign_dir * 8.5 - wing_n * 6.5,
			])
			draw_colored_polygon(head_poly, arr_col)
			draw_polyline(PackedVector2Array([head_poly[0], head_poly[1], head_poly[2], head_poly[0]]), Color("#10161F"), 1.4)

			# Highlight badge if this is the active [Q] next-switch-ahead target!
			if nid == ahead_id:
				var hrect := Rect2(sb_pos - Vector2(25, 25), Vector2(50, 50))
				draw_rect(hrect, Color(0.98, 0.84, 0.36, pulse), false, 2.0)
				var qrect := Rect2(sb_pos + Vector2(12, -31), Vector2(22, 16))
				draw_rect(qrect, Color("#10161F"), true)
				draw_rect(qrect, Color("#F0B832"), false, 1.2)
				draw_string(font, qrect.position + Vector2(3, 12), "Q", HORIZONTAL_ALIGNMENT_CENTER, 16.0, 11, Color("#FFF0A6"))
				if sim.bundle.level.get("grand", false) and not locked:
					var plate := Rect2(sb_pos + Vector2(36, -13), Vector2(152, 26))
					draw_rect(plate, Kit.INK)
					draw_rect(plate, Color("#bc985c"), false)
					draw_string(font, plate.position + Vector2(0, 18), ctrl._friendly_edge_name(act_eid),
						HORIZONTAL_ALIGNMENT_CENTER, plate.size.x, 14, Color("#ffd991"))
				elif nid in ["sw_river_split", "sw_east_split"] and not locked:
					var choices := ["北桥  集中交火", "南桥  抢修空档"] if nid == "sw_river_split" else ["龙岩  空中增援", "南坪  地面增援"]
					var tag := Rect2(sb_pos + Vector2(35, -13), Vector2(118, 26))
					draw_rect(tag, Kit.INK)
					draw_rect(tag, Color("#bc985c"), false)
					draw_string(font, tag.position + Vector2(0, 18), choices[sw_idx], HORIZONTAL_ALIGNMENT_CENTER, tag.size.x, 14, Color("#ffd991"))




# ===========================================================================
# Layer z=60: Wrecks, Shadows, Dynamic Couplers, 90-deg Inked Rolling Stock & VFX
# ===========================================================================
class _DynamicWorldDrawer extends Node2D:
	const Stock := preload("res://view/battle/salt_stock.gd")
	const Mounts := preload("res://view/battle/battle_mounts.gd")
	var ctrl: BattleController

	var finish := preload("res://view/battle/train_finish.gd").new()
	var lamps := preload("res://view/battle/cab_light_layer.gd").new()
	var marks := _BattleReadouts.new()

	func _init(c: BattleController) -> void:
		ctrl = c
		lamps.campaign = c
		add_child(lamps)
		marks.ctrl = c
		marks.z_as_relative = false
		marks.z_index = 75
		add_child(marks)

	func _process(_delta:float) -> void:
		if ctrl.in_garage or not is_visible_in_tree() or ctrl.effect_policy == null:
			lamps.hide()
			marks.hide()
			return
		lamps.refresh(ctrl.sim,ctrl.effect_policy.lamp_strength(ctrl.sim),ctrl.battle_fx.low_effects)
		marks.show()
		marks.queue_redraw()

	func _draw() -> void:
		var sim := ctrl.sim
		var atlas := ctrl.atlas

		if ctrl.in_garage:
			return
		ctrl.battle_fx.draw_zone(self, sim)
		finish.prepare(sim,ctrl.effect_policy,ctrl.battle_fx.low_effects,self)
		ctrl.battle_fx.solar_cast = finish.sun
		ctrl.battle_fx.draw_wrecks(self, false)
		for sc in sim.static_consists:
			for c in sc.cars:
				_draw_car(c, true)
		for c in sim.player.cars:
			_draw_car(c, true)
		var contacts := sim.visible_enemies()
		marks.contacts = contacts
		for en in contacts:
			if en.domain != "air":
				ctrl.battle_fx.enemies.draw(self,sim,atlas,en,true,Color.WHITE,ctrl.battle_fx.low_effects,finish.sun)

		# Only pairs on the same consist share a draw hook.
		for sc in sim.static_consists:
			finish.links(self,sc.cars)
		finish.links(self,sim.player.cars,sim.player)

		# 4. Rolling stock, fixed fittings, then independently aimed weapons.
		for en in contacts:
			if en.domain == "air":
				continue
			var flash_mod := Color.WHITE.lerp(Color(1.28, 1.16, 1.05), minf(1.0, en.hit_flash * 14.0))
			ctrl.battle_fx.enemies.draw(self,sim,atlas,en,false,flash_mod,ctrl.battle_fx.low_effects,finish.sun)

		for sc in sim.static_consists:
			for c in sc.cars:
				_draw_car(c, false)

		# Retain the roof detail of the active consist against dark bridge steel.
		# A hit still takes precedence over the night tint.
		var body := Color.WHITE
		if ctrl.effect_policy != null and ctrl.effect_policy.master and ctrl.effect_policy.daylight:
			var night: float = preload("res://view/battle/day_colors.gd").sample(sim.day_hour()).night
			body = body.lerp(Color(1.72,1.59,1.38),smoothstep(.30,.96,night))
		for c in sim.player.cars:
			# Canvas covers already have a bright orange albedo. Steel's rim boost
			# would push them into the night grade's emissive range.
			var base := Color.WHITE if c.catalog_id in ["wagon_parcel","wagon_brake"] else body
			var mod := base.lerp(Color(1.27, 1.11, 1.04), minf(1.0, c.hit_flash * 14.0))
			_draw_car(c, false, mod)

		AirDeliveryView.draw(self, sim, atlas, finish.sun, finish.detail and not finish.reduced)
		ctrl.battle_fx.draw_airborne(self, sim)
		ctrl.battle_fx.draw_wrecks(self, true)
		preload("res://view/battle/rail_flights.gd").draw(self,sim,ctrl.battle_fx.low_effects)

		# 6. Air Units (elevated cool slate shadow + inked aircraft body)
		for en in contacts:
			if en.domain != "air":
				continue
			ctrl.battle_fx.enemies.draw(self,sim,atlas,en,true,Color(1,1,1,.78),ctrl.battle_fx.low_effects,finish.sun)
			var amod := Color.WHITE.lerp(Color(1.28, 1.16, 1.05), minf(1.0, en.hit_flash * 14.0))
			ctrl.battle_fx.enemies.draw(self,sim,atlas,en,false,amod,ctrl.battle_fx.low_effects,finish.sun)

	func _draw_car(car: Dictionary, shade: bool, tint := Color.WHITE) -> void:
		const MuField := preload("res://view/battle/mu_field.gd")
		if not finish.view.has_point(car.pos): return
		var converted := car.has("mu_group")
		if converted:
			if car.hp <= 0.0:
				tint *= Color("#5a4540")
			MuField.overhead(self,car,ctrl.sim,shade,tint,finish.sun)
		elif shade and finish.sun.z >= 0.0:
			finish.underframe(self,car)
			return
		elif Stock.ROW.has(car.instance_id) and ctrl.sim.bundle.level.id == "level_02_salt":
			Stock.overhead(self, car.instance_id, car.pos, car.angle, shade, tint)
		else:
			_draw_unit_sheet(car.catalog_id, car.pos, car.angle, shade, tint)
		if shade:
			return
		if not converted:
			finish.dress(self,car,tint)
		# An uncoupled gun carriage keeps its equipment when parked.
		Mounts.draw(self, car, ctrl.sim.bundle, tint)
		for t: Dictionary in car.turrets:
			if Mounts.draw_fitted(self, ctrl.atlas, car, t, ctrl.sim.bundle, tint, ctrl.battle_fx.recoil(t), finish.sun, finish.detail and not finish.reduced): continue
			var off := Mounts.seat(ctrl.atlas,car,t)
			var size := Mounts.size_for(car,t.turret_id,ctrl.sim.bundle)
			ctrl.atlas.draw_turret(self, t.turret_id, car.pos + off, t.world_angle, tint,
				size, "mu" if converted else car.catalog_id, ctrl.battle_fx.recoil(t), finish.sun, finish.detail and not finish.reduced)

	func _draw_unit_sheet(uid: String, wpos: Vector2, ang: float, is_shadow: bool, modulate_col: Color, size_factor := 1.0) -> void:
		const EngineLivery := preload("res://view/battle/engine_livery.gd")
		if not is_shadow and EngineLivery.PARTS.has(uid):
			EngineLivery.draw(self, uid, wpos, ang, modulate_col, size_factor)
			return
		var entry: Dictionary = ctrl.atlas.unit_sheet(uid)
		var tex: Texture2D = entry.get("shadow" if is_shadow else "body")
		if tex == null:
			return
		var reg := ctrl.atlas.get_region_rect(uid, ang)
		var extent := reg.size * size_factor
		if uid.begins_with("enemy_"):
			draw_texture_rect_region(tex, Rect2(wpos - extent * 0.5, extent), reg, modulate_col)
			return
		draw_set_transform(wpos, SpriteAtlasCache.frame_residual(ang, int(entry.directions)))
		draw_texture_rect_region(tex, Rect2(-extent * 0.5, extent), reg, modulate_col)
		draw_set_transform(Vector2.ZERO)

# Keep warnings and labels in original UI colours, after both post effects.
class _BattleReadouts extends Node2D:
	var ctrl: BattleController
	var contacts: Array[Dictionary] = []

	func _draw() -> void:
		if ctrl.in_garage:
			return
		var sim := ctrl.sim
		if sim.bundle.level.get("grand",false):
			_draw_job_markers(sim,(get_canvas_transform().affine_inverse()*get_viewport_rect()).grow(520))
		for c in sim.player.cars:
			var integrity := float(c.hp)/maxf(1.0,float(c.max_hp))
			_draw_hp_bar(c.pos+Vector2(0,-30),integrity,48.0,Kit.condition_color(integrity))
			ctrl.battle_fx.draw_warning(self,c)
		for en in contacts:
			var air_unit:bool = en.domain=="air"
			_draw_hp_bar(en.pos+Vector2(0,-40 if air_unit else -34),float(en.hp)/maxf(1.0,float(en.max_hp)),
				40.0 if air_unit else 38.0,Color("#F04E78") if air_unit else Color("#E84838"))

		# The bounty emblem follows the same visibility rules as the enemy sprite.
		var story: Dictionary = sim.combat_stats.get("story",{})
		var order: Dictionary = story.get("order",{})
		var wanted := ""
		if order.get("kind") == "hunt" and not order.paid and not order.missed:
			wanted = Orders.offer(story.chapter,"hunt").target
		for en in contacts:
			var tagged: bool = en.has("marked") or en.has("jammed") or en.has("slowed") or en.has("snared")
			if en.id == wanted:
				var center: Vector2 = en.pos + Vector2.UP * (50 if en.domain=="air" else 44)
				center.y -= (33 if tagged else 18) / ctrl.camera.zoom.y
				draw_set_transform(center,0,Vector2.ONE / ctrl.camera.zoom)
				draw_colored_polygon([Vector2(-6,11),Vector2(6,11),Vector2(0,17)],Kit.GOLD)
				draw_rect(Rect2(-22,-13,44,25),Kit.INK)
				draw_rect(Rect2(-22,-13,44,25),Kit.GOLD,false,1.5)
				draw_string(Kit.font(true),Vector2(-22,5),"赏金",HORIZONTAL_ALIGNMENT_CENTER,44,15,Kit.GOLD)
				draw_set_transform(Vector2.ZERO)
			if tagged:
				var tags := ("标 " if en.has("marked") else "")+("扰 " if en.has("jammed") else "")
				tags+="停" if en.has("snared") else ("缓" if en.has("slowed") else "")
				var top: Vector2=en.pos+Vector2(-26,-51 if en.domain=="air" else -44)
				draw_string(Kit.font(true),top+Vector2(1,2),tags,HORIZONTAL_ALIGNMENT_CENTER,52,13,Color.BLACK)
				draw_string(Kit.font(true),top,tags,HORIZONTAL_ALIGNMENT_CENTER,52,13,Kit.GOLD)

		if not ctrl.in_garage and not sim.skill_ids.is_empty():
			preload("res://view/battle/field_skill_view.gd").draw(self,sim)
		# 7. Offscreen Threat Arrows (clamped above bottom cockpit HUD!) & Mouse Crosshair
		if not ctrl.in_garage:
			var vp_px := get_viewport_rect().size
			var hud_h := ctrl.cockpit_hud.get_bottom_hud_height()
			var vis_center_w := ctrl.camera.get_screen_center_position() - Vector2(0.0, (hud_h * 0.5) / ctrl.camera.zoom.y)
			var half_ext := Vector2(vp_px.x, vp_px.y - hud_h) * 0.46 / ctrl.camera.zoom
			if not ctrl.cockpit_hud.minimap_pan_active and not ctrl.paused_manual:
				# At rest the selected cab, not the previous move, defines the leading end.
				var stopped := absf(sim.player.speed_kmh) <= 0.5 and absf(sim.player.target_speed_kmh) <= 0.5
				var reverse := (sim.player.cab_sign() if stopped and sim.player.has_rear_loco() else sim.get_active_travel_sign()) < 0
				var end_loc := sim.player.get_rear_bumper_loc(sim.graph) if reverse else sim.player.get_front_bumper_loc(sim.graph)
				var offset: Vector2 = end_loc.pos - vis_center_w
				var fraction := (offset / half_ext).abs()
				var extent := maxf(fraction.x, fraction.y)
				if extent > 1.0:
					var badge := vis_center_w + offset * (0.965 / extent)
					var dir := offset.normalized()
					badge += Vector2(0, -38.0 / ctrl.camera.zoom.y) * absf(dir.x)
					draw_set_transform(badge, 0, Vector2.ONE / ctrl.camera.zoom)
					var tip := dir * (36.0 if absf(dir.x) > 0.7 else 21.0)
					var arrow := PackedVector2Array([tip-dir*6.0-dir.orthogonal()*5.0,tip,tip-dir*6.0+dir.orthogonal()*5.0])
					Kit.plate(self,Rect2(-25,-11,50,22),true)
					draw_string(Kit.font(true),Vector2(-25,5),"倒车端" if reverse else "前进端",HORIZONTAL_ALIGNMENT_CENTER,50,13,Kit.GOLD)
					draw_polyline(arrow,Kit.INK,5.0,true)
					draw_polyline(arrow,Kit.GOLD,2.5,true)
					draw_set_transform(Vector2.ZERO)
			for th in sim.get_offscreen_threats(vis_center_w, half_ext):
				var dir_v: Vector2 = th["dir"]
				var edge_pos := vis_center_w + Vector2(
					clampf(dir_v.x * half_ext.x * 1.2, -half_ext.x + 34.0, half_ext.x - 34.0),
					clampf(dir_v.y * half_ext.y * 1.2, -half_ext.y + 34.0, half_ext.y - 34.0)
				)
				var hud := ctrl.cockpit_hud
				var top := 94 if hud._flight.visible else (56 if not hud.alerts.secondary.is_empty() else 34)
				if not hud.alerts.headline.is_empty() and absf(edge_pos.x - vis_center_w.x) * ctrl.camera.zoom.x < 251:
					edge_pos.y = maxf(edge_pos.y,vis_center_w.y + (top - (vp_px.y-hud_h)*0.5) / ctrl.camera.zoom.y + 18)
				draw_set_transform(edge_pos, dir_v.angle())
				var air: bool = th.domain == "air"
				var chevron := PackedVector2Array([Vector2(-8,-10),Vector2(5,0),Vector2(-8,10)])
				draw_circle(Vector2.ZERO,15,Color("#191811b9"),true,-1,true)
				draw_polyline(chevron,Kit.INK,7,true)
				draw_polyline(chevron,Kit.GOLD if air else Kit.WARNING,4,true)
				if air:
					draw_line(Vector2(-6,0),Vector2(10,0),Kit.GOLD,2,true)
				draw_set_transform(Vector2.ZERO)

			if get_viewport().get_mouse_position().y < vp_px.y - hud_h:
				var mp := get_global_mouse_position()
				draw_circle(mp,15,Kit.INK,false,3,true)
				draw_circle(mp,15,Kit.PAPER,false,1.2,true)
				for i in 4:
					var axis := Vector2.RIGHT.rotated(i*PI/2)
					draw_line(mp+axis*8,mp+axis*20,Kit.INK,4)
					draw_line(mp+axis*9,mp+axis*19,Kit.GOLD,2)
				draw_circle(mp,2,Kit.WARNING)

	func _draw_hp_bar(center_top: Vector2, ratio: float, w: float, fill_col: Color) -> void:
		if ratio >= 0.999:
			return
		var r := Rect2(center_top - Vector2(w * 0.5, 0.0), Vector2(w, 5.0))
		draw_rect(Rect2(r.position - Vector2(1, 1), r.size + Vector2(2, 2)), Color("#10161F"), true)
		draw_rect(r, Color(0.08, 0.10, 0.13, 0.92), true)
		draw_rect(Rect2(r.position, Vector2(w * clampf(ratio, 0.0, 1.0), 5.0)), fill_col, true)

	func _draw_platform(sim: SimulationWorld, view: Rect2) -> void:
		if not sim.combat_stats.has("operations"):
			return
		var op: Dictionary = sim.combat_stats.operations
		var centre: Vector2 = sim.graph.sample_raw_edge(op.edge, (op.start+op.end)*0.5).pos
		if sim.manifest_state[0].done:
			if view.has_point(centre):
				var cleared := Rect2(centre-Vector2(77,86),Vector2(154,30))
				Kit.plate(self,cleared,true)
				draw_string(Kit.font(true),cleared.position+Vector2(0,21),"D   ·   客车已留站",HORIZONTAL_ALIGNMENT_CENTER,154,16,Kit.LIME)
			return
		var coach: Dictionary = sim.player.get_car_by_instance("car_pax_01")
		# Clip against the whole platform, including the ticks. Keep the
		# centre cue on a visible approaching coach even on a long train.
		var near_platform := view.grow((op.end-op.start)*0.5+48.0).has_point(centre)
		var on_track: bool = coach.get("edge_id","")==op.edge
		if not near_platform and not (on_track and view.has_point(coach.pos)): return
		var ready := sim.Valley.ready(sim)
		var tone := Kit.LIME if ready else Kit.GOLD
		# 范围画在股道旁的站台边。只要曲线有一截在视野里就画，不拿站台中点或整车中心做整组开关。
		var edge_pts := PackedVector2Array()
		var edge_visible := false
		for i in (33 if near_platform else 0):
			var line_pose := sim.graph.sample_raw_edge(op.edge, lerpf(op.start, op.end, i/32.0))
			var edge_point: Vector2 = line_pose.pos + Vector2.DOWN.rotated(line_pose.angle) * 31.0
			edge_pts.append(edge_point)
			edge_visible = edge_visible or view.has_point(edge_point)
		if edge_visible:
			draw_polyline(edge_pts, Kit.INK, 5.0, true)
			draw_polyline(edge_pts, tone, 2.2, true)
		for raw_s in [float(op.start), float(op.end)]:
			var end_pose := sim.graph.sample_raw_edge(op.edge, raw_s)
			if not view.grow(46.0).has_point(end_pose.pos):
				continue
			var normal: Vector2 = Vector2.DOWN.rotated(end_pose.angle)
			for side in [-1, 1]:
				var tick_in: Vector2 = end_pose.pos + normal * 17.0 * side
				var tick_out: Vector2 = end_pose.pos + normal * 41.0 * side
				draw_line(tick_in, tick_out, Kit.INK, 6.0, true)
				draw_line(tick_in, tick_out, tone, 3.0, true)
		if view.has_point(centre):
			var sign_box := Rect2(centre+Vector2(-15,-49), Vector2(30,24))
			Kit.plate(self, sign_box, true)
			draw_string(Kit.font(true), sign_box.position+Vector2(0,18), "D", HORIZONTAL_ALIGNMENT_CENTER, 30, 16, tone)
		if not on_track: return
		var car_pos: Vector2 = coach.pos
		if view.has_point(car_pos):
			# The bearing is in track coordinates, independent of the driving cab.
			var axis: Vector2 = Vector2.RIGHT.rotated(coach.angle)
			for side in [-1.0, 1.0]:
				var notch_in: Vector2 = car_pos + axis * 3.5 * side
				var notch_out: Vector2 = car_pos + axis * 11.0 * side
				draw_line(notch_in, notch_out, Kit.INK, 5.0, true)
				draw_line(notch_in, notch_out, tone, 2.4, true)
			var delta: float = clampf(coach.raw_s,op.start,op.end)-coach.raw_s
			if absf(delta)>0.0 and absf(delta)<2100 and coach.hp>0:
				var aim := Vector2.RIGHT.rotated(sim.graph.sample_raw_edge(op.edge,coach.raw_s).angle)*signf(delta)
				var end_at := car_pos+aim*27
				var fins := PackedVector2Array([end_at-aim*7+aim.orthogonal()*6,end_at,end_at-aim*7-aim.orthogonal()*6])
				draw_polyline(fins,Kit.INK,5,true)
				draw_polyline(fins,tone,2.5,true)
		# The culling rectangle includes an off-screen guard band. Anchor the
		# label to the real viewport instead, even with a long train on a bend.
		var frame := get_canvas_transform().affine_inverse() * get_viewport_rect().grow(-5.0)
		if not frame.has_point(car_pos) or car_pos.y - 80.0 < frame.position.y:
			return
		var tag: String = sim.Valley.car_tag(sim)
		if tag.is_empty():
			return
		var font := Kit.font(true)
		var tag_w := maxf(66.0, ceilf(font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x) + 22.0)
		var left := clampf(car_pos.x-tag_w*0.5, frame.position.x, frame.end.x-tag_w)
		var box := Rect2(left, car_pos.y-80.0, tag_w, 28.0)
		var hook := Vector2(clampf(car_pos.x, left+7, left+tag_w-7), box.end.y)
		draw_line(hook, car_pos-Vector2(0,25), tone, 2.0, true)
		Kit.plate(self, box, true)
		draw_string(font, box.position+Vector2(0,19), tag, HORIZONTAL_ALIGNMENT_CENTER, tag_w, 15, tone)

	func _draw_job_markers(sim: SimulationWorld, view: Rect2) -> void:
		_draw_platform(sim,view)
		var font := Kit.font(true)
		var ink := Kit.INK
		for idx in sim.bundle.level.jobs.size():
			var job: Dictionary = sim.bundle.level.jobs[idx]
			var state: Dictionary = sim.combat_stats.jobs[job.id]
			var points: Array = job.get("points", [job])
			for i in points.size():
				var mark: Dictionary = points[i]
				var p := Vector2(mark.pos[0], mark.pos[1])
				if not view.has_point(p):
					continue
				var paid: bool = state.done or i in state.collected
				var accent := Kit.LIME if paid else Kit.GOLD
				if not paid:
					for end in [-1, 1]:
						var edge := sim.graph.sample_raw_edge(mark.edge_id, mark.s + job.radius * end)
						var across := Vector2.DOWN.rotated(edge.angle)
						for side in [-1, 1]:
							var start: Vector2 = edge.pos + across * 19 * side
							var finish: Vector2 = start + across * 16 * side
							draw_line(start, finish, ink, 7)
							draw_line(start, finish, accent, 3)
					draw_arc(p, 30, 0, TAU, 32, ink, 7.0, true)
					draw_arc(p, 30, -PI * 0.5, TAU * (0.06 + state.progress * 0.94) - PI * 0.5, 32, accent, 4.0, true)
				var side := -1
				for site: Dictionary in sim.bundle.level.landmarks:
					if site.id == job.id:
						side = -int(site.side)
						break
				var label := "%02d   %s" % [idx + 1, job.title]
				if job.kind == "collect":
					label += ("  W  %d/3" if sim.combat_stats.has("operations") else "   %d/3") % (i + 1)
				elif job.kind == "stop":
					label += "   停 %d 秒" % job.hold
				elif job.kind == "slow":
					label += "   ≤ %d" % job.limit
				if paid:
					label = job.title + ("   已收" if job.kind == "collect" else "   已结清")
				var center := p + Vector2(0, side * 96)
				var box := Rect2(center - Vector2(91, 15), Vector2(182, 30))
				draw_line(p + Vector2(0, side * 33), center, ink, 5)
				draw_line(p + Vector2(0, side * 33), center, accent, 1.5)
				Kit.plate(self,box.grow(3))
				Kit.plate(self,box,true)
				Kit.lamp(self,box.position + Vector2(9,15),3,accent)
				draw_string(font, box.position + Vector2(1,20), label, HORIZONTAL_ALIGNMENT_CENTER, 180, 15, accent)
