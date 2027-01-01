extends BattleController

const SaltWorld := preload("res://sim/mission/salt_expedition.gd")
const Field := preload("res://view/battle/salt_field.gd")
const Ticket := preload("res://view/battle/salt_ticket.gd")
const Instruments := preload("res://view/battle/salt_panel.gd")
const Slots := preload("res://sim/mission/salt_slots.gd")
const Record := preload("res://sim/train/salt_record.gd")
const SLOT := Slots.CURRENT
var slots := Slots.new()
var history := Record.read_routes()
var settlement := {}
var dispatch_text: Dictionary
var alarm := ""
var alarm_id := ""
var alarm_end := 0.0
var banner_priority := 0
var points_reply := ""
var host: BattleController
var run := SaltWorld.new()
var helm
var mini_open := false
var repair_price := -1
var repair_group := -1
var repair_until := 0
var paid_once := false
var telegrams: Array[Dictionary] = []
var page_index := 0
var map_layer := 0
var selected_stop := -1
var dispatch_hint := ""
var hint_until := 0
var _seen_radio := ""
var _seen_task := ""
var ticket_flash_end := 0.0

var trial := false
var earned_xp := 0
var _credited := {}
var guns: Array = ["turret_cannon"]
var wave := 0
var chatter := {}
var field
var panel
var mode := "briefing"
var route := 0
var difficulty := 1
var orders: Dictionary
var radio: Dictionary
var resume := {}
var banner := ""
var banner_end := 0.0
var _save_count := 0
var _returning := false

func _ready() -> void:
	sim = run
	sound = host.sound
	sound.process_mode = Node.PROCESS_MODE_ALWAYS
	atlas = host.atlas
	cockpit_hud = host.cockpit_hud
	grand_map = false
	starter_loco = host.starter_loco
	starter_rear_loco = host.starter_rear_loco
	roster = host.roster
	skills = host.skills
	trial = host.line.salt and host.cockpit_hud.garage_panel.sim.all_stock
	dispatch_text = JSON.parse_string(FileAccess.get_file_as_string("res://data/levels/g15_radio.json"))
	chatter = JSON.parse_string(FileAccess.get_file_as_string("res://data/levels/salt_cache_radio.json"))
	orders = JSON.parse_string(FileAccess.get_file_as_string(SaltWorld.LEVEL))
	radio = JSON.parse_string(FileAccess.get_file_as_string("res://data/levels/salt_radio.json"))
	world = Node2D.new()
	add_child(world)
	world.hide()
	world.add_child(battle_fx)
	battle_fx.setup(orders)
	_install_effect_policy()
	resume = slots.records[0].get("snap",{})
	var ui := CanvasLayer.new()
	ui.layer = 70
	add_child(ui)
	panel = Instruments.new()
	panel.ctrl = self
	panel.error = slots.warning
	ui.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.resized.connect(panel.queue_redraw)


func depart(restore := false, slot := 0) -> void:
	if mode not in ["briefing","confirm"]: return
	if not restore and not host.line.salt:
		leave()
		return
	if not restore and not trial and mode == "briefing" and not resume.is_empty() and not host.line.resume_label().is_empty():
		set_mode("confirm")
		return
	var saved: Dictionary = slots.records[slot].get("snap",{})
	if restore:
		if saved.is_empty(): return
		route = saved.combat_stats.dispatch.route
		difficulty = saved.difficulty_index
	set_mode("briefing")
	var id := starter_loco
	var chosen := guns
	if restore:
		var train: Dictionary = saved.combat_stats.dispatch
		id = train.get("loco","loco_frog")
		chosen = train.get("guns",["turret_cannon"])
		wave = int(saved.get("variant",0))
	var profile: Dictionary
	if restore:
		profile = saved.combat_stats.dispatch.get("fleet",{})
		trial = false
	else:
		var bay := host.cockpit_hud.garage_panel
		if not trial and not host.line.unlocked():
			panel.error = "请先完成 01 三峰油料抢运。"
			return
		profile = {"loadout":host.starter_loadout.duplicate(true),"stock":bay.sim.stock_level,
			"rear_loco":starter_rear_loco,
			"trial":trial,"roles":roster.roles,"members":roster.members,"levels":roster.active_levels(),
			"skills":skills.picks.slice(0,skill_level()),
			"run_id":"" if trial else Crypto.new().generate_random_bytes(12).hex_encode()}
		profile.carry=host.line.funds()
		if bay.mu.active:
			if not trial and not host.line.free_mode:
				panel.error="请先正式签收海津任一线路。"
				return
			id = "loco_frog"
			profile.loadout = []
			profile.rear_loco = false
			profile.mu = bay.mu.groups.duplicate(true)
			profile.mu_tier = bay.mu.MU.tier(host.line.history,trial)
	var result := run.start(route,difficulty,id,chosen,wave,profile,restore)
	if not result.ok:
		panel.error = str(result.errors)
		panel.queue_redraw()
		return
	if restore:
		run.checkpoints.assign([saved])
		if not run.retry_from_checkpoint(true):
			panel.error = "检查点无法恢复，原文件已保留。"
			panel.queue_redraw()
			return
	if not restore and not trial:
		var bay := host.cockpit_hud.garage_panel
		bay.difficulty_index = difficulty
		bay.variant = wave
		host.line.route = route
		if not host.line.record_departure(): slots.warning = "出车编组未能保存，续行及战绩独立记录。"
	slots.begin(slot if restore else -1)
	prev_loco_angle = run.player.find_loco().angle
	starter_loco = run.player.find_loco().catalog_id
	starter_rear_loco = run.player.has_rear_loco()
	guns = run.dispatch.get("guns",chosen)
	_save_count = run.checkpoints.size()
	in_garage = false
	set_mode("drive")
	var booked: Array[String] = ["wagon_steel"]
	for car in run.player.cars:
		if car.role not in ["combat","support","locomotive"] and not booked.has(car.catalog_id):
			if not String(car.catalog_id).begins_with("mission_"): booked.append(car.catalog_id)
	atlas.warm_cars(run.player.cars)
	atlas.set_extra_stock(booked)
	world.show()
	field = Field.new()
	field.scenery.stock = atlas
	world.add_child(field)
	field.setup(run)
	effect_policy.begin_day(sim)
	field.bind_effect_policy(effect_policy)
	battle_fx.salt_surface = field.scenery.surface
	var forts := preload("res://view/battle/salt_forts_view.gd").new()
	world.add_child(forts)
	forts.setup(self)
	combat_clock.remainder = 0.0
	battle_fx.reset(run)
	dynamic_canvas = _DynamicWorldDrawer.new(self)
	dynamic_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	dynamic_canvas.z_index = 60
	world.add_child(dynamic_canvas)
	camera = Camera2D.new()
	camera.zoom = Vector2.ONE * 0.71
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = 63000
	camera.limit_bottom = 30240
	world.add_child(camera)
	camera.make_current()
	var rail_signals := preload("res://view/battle/rail_signals.gd").new()
	rail_signals.name = "RailSignals"
	world.add_child(rail_signals)
	rail_signals.setup(self)
	if not sim.graph.yard.roads.is_empty():
		var yard_points:=preload("res://view/battle/home_points.gd").new()
		world.add_child(yard_points)
		yard_points.setup(self)
	helm = load("res://view/battle/salt_console.gd").new()
	add_child(helm)
	helm.mount(self)
	_track_camera(1)
	sound.set_menu_music(false)
	sound.reset_battle_audio()
	sound.set_muted(false)
	sound.play_sfx("train_whistle")
	_events()
	panel.queue_redraw()


func leave() -> void:
	if _returning: return
	_returning = true
	if camera != null:
		_apply_camera_shake(false)
	_release_fire()
	sound.update_train_loops(0,100,0,false,true)
	sound.reset_battle_audio()
	sound.process_mode = Node.PROCESS_MODE_INHERIT
	atlas.release_trip()
	host.process_mode = Node.PROCESS_MODE_INHERIT
	host.world.visible = not host.in_garage
	host.depot_idle(host.in_garage)
	host.camera.make_current()
	host.cockpit_hud.show()
	host.line.back(self)
	sound.set_menu_music(true)
	queue_free()


func _log_line(message: String) -> void:
	if message.is_empty() or (not telegrams.is_empty() and telegrams[0].text == message): return
	telegrams.push_front({"time":run.sim_time,"text":message})
	if telegrams.size()>48: telegrams.pop_back()


func _radio() -> void:
	var state: Dictionary = run.combat_stats.salt
	if run.dispatch.line_end > run.sim_time and _seen_radio != run.dispatch.line:
		_seen_radio = run.dispatch.line
		_log_line(_seen_radio)
	if state.until > run.sim_time and _seen_task != state.note:
		_seen_task = state.note
		_log_line(_seen_task)


func _note(message: String, duration := 4.0, priority := 1) -> void:
	_log_line(message)
	if message.is_empty() or (banner_end>run.sim_time and priority<banner_priority): return
	banner_priority = priority
	hint_until = Time.get_ticks_msec() + int(1000.0 * clampf(duration,2.3,4.8))
	dispatch_hint = message
	banner = message
	banner_end = run.sim_time + duration


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and mode=="drive" and run.phase=="playing":
		set_mode("pause")


func set_mode(id: String) -> void:
	mode = id
	panel.log_offset = 0
	page_index = 0
	repair_price = -1
	if helm: helm.visible = mode=="drive"
	paused_manual = id != "drive"
	_release_fire()
	panel.queue_redraw()


func _unhandled_input(_event: InputEvent) -> void:
	pass


func _input(event: InputEvent) -> void:
	if _returning or not panel: return
	if event is InputEventMouseMotion:
		if mode=="drive" and peek_mode>0 and event.relative.length_squared()>4.0:
			_observe_mouse(event.position,get_viewport_rect().size)
		panel.queue_redraw()
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			_release_fire()
			return
		if mode=="drive" and event.position.y >= get_viewport_rect().size.y-104:
			return # Native first-level controls receive this event through _gui_input.
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and panel.click(event.position):
				get_viewport().set_input_as_handled()
				return
			if mode=="drive" and event.pressed and field.switch_hit(world_target(event.position)):
				key(KEY_Q)
				get_viewport().set_input_as_handled()
				return
			if mode=="drive":
				run.apply_command({"action":"set_firing","held":event.pressed,"pos":world_target(event.position)})
		elif event.pressed and mode=="drive":
			if event.button_index == MOUSE_BUTTON_RIGHT:
				# Hit-test the same HUD as left-click without activating its buttons.
				if panel.click(event.position,false): return
				if SimulationWorld.Sorties.ready(run):
					if not run.apply_command({"action":"designate","pos":world_target(event.position)}).ok:
						_note("选近些，避开已有守区",1.4)
				return
			if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
				camera.zoom = Vector2.ONE*clampf(camera.zoom.x+(0.08 if event.button_index==MOUSE_BUTTON_WHEEL_UP else -0.08),0.47,1.03)
		return
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	get_viewport().set_input_as_handled()
	key(event.keycode if event.keycode else event.physical_keycode)


func key(k: int) -> void:
	if mode=="confirm":
		match k:
			KEY_ENTER,KEY_KP_ENTER: depart()
			KEY_C: depart(true)
			KEY_L: depart(true,1)
			KEY_ESCAPE: set_mode("briefing")
		return
	if mode=="preview":
		selected_stop = -1
		match k:
			KEY_1,KEY_2,KEY_3,KEY_4: route = k-KEY_1
			KEY_LEFT,KEY_A: route = posmod(route-1,4)
			KEY_RIGHT,KEY_D: route = (route+1)%4
			KEY_M,KEY_ESCAPE,KEY_ENTER: set_mode("briefing")
		panel.queue_redraw()
		return
	if mode=="briefing":
		if k in [KEY_1,KEY_2,KEY_3,KEY_4,KEY_LEFT,KEY_RIGHT,KEY_A,KEY_D]: selected_stop = -1
		if k>=KEY_F1 and k<=KEY_F7:
			selected_stop = k-KEY_F1
		match k:
			KEY_TAB,KEY_Z: leave()
			KEY_V: wave = (wave+1)%8
			KEY_1,KEY_2,KEY_3,KEY_4: route = k-KEY_1
			KEY_LEFT,KEY_A: route = posmod(route-1,4)
			KEY_RIGHT,KEY_D: route = (route+1)%4
			KEY_UP,KEY_DOWN,KEY_Q: difficulty = (difficulty+1)%4
			KEY_ENTER,KEY_KP_ENTER,KEY_SPACE: leave()
			KEY_C: depart(true)
			KEY_L: depart(true,1)
			KEY_M: set_mode("preview")
			KEY_ESCAPE: leave()
		panel.queue_redraw()
		return
	if mode=="orders":
		if k in [KEY_LEFT,KEY_RIGHT,KEY_1,KEY_2]:
			page_index = 1-page_index if k in [KEY_LEFT,KEY_RIGHT] else k-KEY_1
			panel.log_offset = 0
			panel.queue_redraw()
		if page_index==1 and k in [KEY_UP,KEY_DOWN,KEY_PAGEUP,KEY_PAGEDOWN]:
			panel.log_offset = clampi(panel.log_offset+(6 if k in [KEY_DOWN,KEY_PAGEDOWN] else -6),0,maxi(0,((telegrams.size()-1)/6)*6))
			panel.queue_redraw()
		points_reply = ""
		if k in [KEY_J,KEY_B,KEY_ESCAPE,KEY_ENTER]: set_mode("drive")
		if k in [KEY_M,KEY_TAB]: set_mode("map")
		return
	if mode=="map":
		if k in [KEY_1,KEY_2,KEY_3,KEY_4,KEY_LEFT,KEY_RIGHT]:
			if k in [KEY_LEFT,KEY_RIGHT]: map_layer = posmod(map_layer+(-1 if k==KEY_LEFT else 1),4)
			else: map_layer = k-KEY_1
			panel.queue_redraw()
			return
		if k in [KEY_J,KEY_B]: set_mode("orders")
		if k in [KEY_TAB,KEY_M,KEY_ESCAPE,KEY_ENTER]: set_mode("drive")
		if k==KEY_Q:
			points_reply = run.change_points()
			_note(points_reply)
			panel.queue_redraw()
		return
	if mode=="pause" or mode=="result":
		if k in [KEY_LEFT,KEY_RIGHT,KEY_1,KEY_2,KEY_3,KEY_4]:
			if k in [KEY_LEFT,KEY_RIGHT]: page_index = posmod(page_index+(-1 if k==KEY_LEFT else 1),4)
			else: page_index = k-KEY_1
			panel.queue_redraw()
			return
		if k==KEY_T and run.phase!="won":
			if run.retry_from_checkpoint():
				set_mode("drive")
				_reset_peek()
				_track_camera(1)
				_events()
				_note("已恢复最近检查点。")
		elif mode=="pause" and k in [KEY_ESCAPE,KEY_P,KEY_ENTER]:
			set_mode("drive")
		elif k==KEY_B or (mode=="result" and k in [KEY_ESCAPE,KEY_ENTER]):
			leave()
		return
	match k:
		KEY_ESCAPE,KEY_P: set_mode("pause")
		KEY_M:
			mini_open = not mini_open
			panel.queue_redraw()
			if helm: helm.refresh_salt(0)
		KEY_TAB:
			points_reply = ""
			set_mode("map")
		KEY_J,KEY_B: set_mode("orders")
		KEY_C:
			if run.apply_command({"action":"coast"}).ok: _note("切入惰行，换挡可恢复牵引。" if run.coasting else "恢复牵引。")
		KEY_V:
			peek_mode = (peek_mode+1)%3
			_reset_peek()
			_note(["探视已关","轻度探视","宽幅探视"][peek_mode],2.0)
		KEY_F9:
			_note(effect_policy.toggle_day(sim),2.0)
		KEY_F8:
			battle_fx.low_effects = not battle_fx.low_effects
			_apply_camera_shake(false)
			field.set_reduced(battle_fx.low_effects)
			_note("精简特效" if battle_fx.low_effects else "完整特效",2.0)
		KEY_0,KEY_KP_0: run.apply_command({"action":"set_speed_kmh","speed_kmh":0.0})
		KEY_SPACE,KEY_S: run.apply_command({"action":"brake"})
		KEY_K: request_cab_change()
		KEY_R:
			if run.shunting_nine() and (absf(run.player.speed_kmh)>0.01 or run.collected_bonuses.has("09")):
				_note("已领料，按 G 牵出。" if run.collected_bonuses.has("09") else "09 调车中，请等停稳。",2.5,3)
			elif yard_active() and not ready_to_reverse():
				_note("等列尾清岔并停稳，再按 R。",2.5,3)
			else: run.apply_command({"action":"reverse"})
		KEY_D,KEY_RIGHT,KEY_UP: run.apply_command({"action":"throttle_up"})
		KEY_A,KEY_LEFT,KEY_DOWN: run.apply_command({"action":"throttle_down"})
		KEY_G: run.apply_command({"action":"set_speed_kmh","line_forward":true,"speed_kmh":minf(73.0,run.player.find_loco().max_speed_kmh)})
		KEY_Q: _note(run.change_points())
		KEY_Y: _note(run.graph.yard.select(run.player))
		KEY_E:
			var handoff := run.service()
			_note(handoff,3.5,3)
			_events()
			helm.refresh_salt(0)
			panel.queue_redraw()
			dynamic_canvas.queue_redraw()
		KEY_X:
			if Ticket.current(run).get("key",0)==KEY_X:
				run.apply_command({"action":"set_speed_kmh","line_forward":true,"speed_kmh":Ticket.SLOW_KMH})
				panel.queue_redraw()
		KEY_W:
			sound.play_sfx("train_whistle")
			_note(run.contract_whistle(),3.5,3)
			_events()
			panel.queue_redraw()
		KEY_U:
			if run.combat_stats.get("mu_power",[]).size()<2: return
			var target:int = (int(run.combat_stats.mu_repair_target)+2)%(run.combat_stats.mu_power.size()+1)-1
			run.combat_stats.mu_repair_target = target
			repair_price = -1
			helm.refresh_salt(0)
			_note("抢修目标   %s" % ["自动选组","A 组","B 组","C 组","D 组"][target+1],2.4,4)
		KEY_H:
			var price := run.field_repair_cost()
			if not paid_once and price>0 and run.repair_wait()<=0 and run.available_cash()>=price and helm._repair_needed(run):
				if not armed_repair():
					repair_group = run.mu_repair_group() if run.combat_stats.has("mu_power") else -1
					repair_price = price
					repair_until = Time.get_ticks_msec()+5000
					helm.refresh_salt(0)
					return
			repair_price = -1
			var energy := run.fuel_pct
			var group := run.mu_repair_group() if run.combat_stats.has("mu_power") else -1
			if group>=0: energy = run.combat_stats.mu_power[group].pct
			var charge := run.cash
			var r := run.apply_command({"action":"buy_field_repair"})
			if r.ok:
				if charge>run.cash: paid_once = true
				_events()
				alarm_end = 0.0
				if group>=0:
					_note("%s 组抢修 −$%d   能源 +%.1f%%" % ["ABCD"[group],charge-run.cash,run.combat_stats.mu_power[group].pct-energy],4.0,4)
				else:
					_note("抢修 −$%d   能源 +%.1f%%" % [charge-run.cash,run.fuel_pct-energy],4.0,4)
			elif r.reason=="RELOADING":
				_note("抢修班正在整理器材，%d 秒后可再次出动。" % ceili(run.repair_wait()),1.2,4)
			elif group>=0 and r.reason=="FULL_HP":
				_note("%s 组无需补能，当前无可修复项目，未扣款。" % "ABCD"[group],2.6,4)
			else:
				_note("全列完好，能源高于 85%，未扣款。" if r.reason=="FULL_HP" else "战地抢修资金不足。",2.6,4)
		KEY_F: fast = 3-fast


func armed_repair() -> bool:
	if repair_price<0: return false
	# Auto can select a different group between presses even at the same price.
	var current := run.mu_repair_group() if run.combat_stats.has("mu_power") else -1
	if current != repair_group or Time.get_ticks_msec()>repair_until or repair_price!=run.field_repair_cost() or run.repair_wait()>0 or run.available_cash()<repair_price or not helm._repair_needed(run):
		repair_price = -1
	return repair_price>=0


func request_cab_change() -> void:
	if mode != "drive":
		return
	if not run.player.has_rear_loco():
		_note("在车库按 K 加挂尾机即可换端。")
		return
	if run.combat_stats.has("mu_power") and not is_zero_approx(run.player.speed_kmh):
		_note("先按空格停稳，再按 K 换端。",2.5,4)
		return
	if not run.player.rear_cab:
		if run.shunting_nine() and (absf(run.player.speed_kmh)>0.01 or run.collected_bonuses.has("09")):
			_note("已领料，按 G 牵出。" if run.collected_bonuses.has("09") else "09 调车中，请等停稳。")
			return
		if yard_active() and not (ready_to_reverse() or run.dispatch.backing):
			_note("等列尾清岔停稳后再换端。")
			return
	var reply := run.apply_command({"action":"switch_cab"})
	if run.combat_stats.has("mu_power"):
		if reply.ok:
			_looking_back = run.player.rear_cab
			_note("已换至 %s 端，当前为零档。" % run.combat_stats.mu_cab,2.4,4)
		else: _note("备用驾驶端已损毁，无法换端。",2.5,4)


func yard_active() -> bool:
	return run.done("E") and not run.both() and run.approach=="F" and (run.distance<1300 or run.dispatch.backing)


func ready_to_reverse() -> bool:
	return run.dispatch.backing and absf(run.player.speed_kmh)<=0.01 and run.player.target_speed_kmh==0 and run.player.get_rear_bumper_loc(run.graph).edge_id=="F-p"


func _camera_hud_y_shift() -> float:
	return (66.0 if mini_open else 25.0) / camera.zoom.y


func _track_camera(dt: float) -> void:
	_advance_view(dt)
	var goal := _driving_focus()
	if run.combat_stats.has("mu_power") and run.approach in ["B","C","D"] and run.distance<1050.0:
		# The work car may be over 1,450 units behind the driver. Follow it
		# only for the final approach, keeping the normal forward view en route.
		var berth := run.station_alignment()
		if not berth.is_empty():
			var work := run.player.get_car_by_instance(berth.car)
			if not work.is_empty():
				var focus: Vector2 = work.pos.lerp(berth.center,0.4)
				focus += Vector2(0,_camera_hud_y_shift()) + _peek*0.5/camera.zoom
				var weight := 1.0-smoothstep(320.0,1050.0,run.distance)
				goal = goal.lerp(focus,weight)
	camera.position = camera.position.lerp(goal, minf(1,dt*7.0))
	field.yard_overlay = Instruments.Cab.YARD_RECT if yard_active() else Rect2()
	field.pennants.mini_open = mini_open
	field.pennants.ticket_box = panel.ticket_box if panel else Rect2()
	field.update_view(camera)


func _process(dt: float) -> void:
	if _returning or in_garage: return
	if helm and mode=="drive": helm.refresh_salt(dt)
	var active := mode=="drive" and sim.phase=="playing"
	if active:
		sim.apply_command({"action":"aim","pos":world_target(get_viewport().get_mouse_position())})
		var elapsed := combat_clock.advance(sim, dt, fast, battle_fx, _events)
		atlas.prepare_contacts(sim)
		_events()
		_radio()
		if alarm_end > sim.sim_time:
			var hurt := sim.player.get_car_by_instance(alarm_id)
			if hurt.is_empty() or hurt.hp >= 0.5*hurt.max_hp: alarm_end = 0.0
			else: alarm = "%s  ·  耐久 %d%%" % [SimulationWorld.cargo_label(hurt),ceili(100.0*hurt.hp/hurt.max_hp)]
		_track_camera(dt)
		_apply_camera_shake(sim.phase=="playing" and mode=="drive")
		_emit_loco_chug_and_damage_smoke(elapsed)
		dynamic_canvas.queue_redraw()
		if sim.phase!="playing":
			if sim.phase=="won" and not trial:
				_credit_leg()
				settlement = Record.settle(run)
				if settlement.get("ok",false):
					host.sim.salt_stock_level = settlement.level
					host.line.sync_routes()
					slots.finish()
			set_mode("result")
			if sim.phase=="won": sound.set_victory_music(true)
		panel.queue_redraw()
	var loco := sim.player.find_loco()
	if loco.is_empty(): return
	var rate := absf(angle_difference(prev_loco_angle,loco.angle)) / maxf(dt*fast,0.001)
	prev_loco_angle = loco.angle
	sound.update_train_state(sim,active and sim.phase=="playing",rate,dt)
	field.soundscape(sound,active and sim.phase=="playing")


func _credit_leg() -> void:
	if trial or run.crew.run_id.is_empty(): return
	# The existing crew record has three idempotent milestones per run.
	var reached := {"D":run.done("B"),"P":run.done("C") and run.done("D"),"F":run.phase=="won"}
	for tag in reached:
		if not reached[tag] or _credited.has(tag): continue
		var before := roster.xp
		_credit_crew(tag)
		earned_xp += roster.xp-before
		_credited[tag] = true
		if not roster_warning.is_empty(): slots.warning = roster_warning


func _events() -> void:
	for ev in run.pop_events():
		match ev.type:
			"NORTH_RESERVE_USED":
				_note("三峰补给车已送到，能源 +20%。",3.6,2)
			"G15_NOTICE":
				var msg := String(ev.message)
				if msg.begins_with("【订单完成") or msg.begins_with("【订单错过"):
					ticket_flash_end = run.sim_time + 6.0
				var major := msg.begins_with("【订单") or msg.contains("红布车") or msg.contains("检修班支援")
				_note(msg,5.2 if major else 3.0,3 if major else 2)
			"BUILDING_LOST":
				sound.field_sound("explosion_heavy",ev.pos,sim)
				battle_fx._explode(ev.pos,clampf(ev.size*1.13,76,196),true)
				if ev.disabled: _note(run.structures.sites[ev.site].name+" 已停火。",2.8)
			"SIDING_FOUND":
				if ev.siding=="09":
					_note("发现 09 反向支线。列尾清岔后按 Q 停车，再按 R 倒入。",6.0,3)
				else:
					_note("发现 "+ev.siding+" 号补给线，按 Q 进岔。原路倒出可回正线。",3.6)
			"BONUS_COLLECTED":
				var gain := ("补贴 $%d" % ev.amount) if ev.kind=="cash" else ("修复 %d" % roundi(ev.repaired))
				_note("%s   %s   能源 +%d%%" % [chatter[ev.bonus_id],gain,roundi(ev.fuel)],5.0)
				sound.play_sfx("notice")
			"NINE_CLEAR": _note("09 号支线已清岔，正线开通。")
			"WEAPON_FIRED":
				var style := ""
				if ev.side=="player":
					style = _manual_style(ev.get("catalog_id",""))
					sound.manual_action(style, run.sim_time)
				else:
					sound.field_sound("near_"+ev.side,ev.pos,sim)
				if ev.side=="player" or sim.is_visible(ev.pos):
					battle_fx.fired(ev,style,atlas)
			"PROJECTILE_IMPACT":
				battle_fx.impact(ev)
				BlastCamera.impact(battle_fx, sim, ev, camera.get_screen_center_position() - camera.offset)
				if ev.hit == "ground" and ev.domain != "air":
					var surface := battle_fx._surface(ev.pos)
					sound.field_sound("earth_hit" if surface == "land" else surface + "_hit",ev.pos,sim)
				if ev.side=="player" and ev.hit in ["enemy","building"] and sim.is_visible(ev.pos): sound.manual_contact(ev.hit,run.sim_time)
			"PLAYER_CAR_HIT":
				sound.car_strike(ev,sim)
				battle_fx.car_hit(ev,sim.player.cars)
				for car in sim.player.cars:
					if car.instance_id != ev.car_instance_id: continue
					var ratio: float = car.hp / car.max_hp
					if ratio < 0.50:
						alarm_id = car.instance_id
						alarm = "%s  ·  耐久 %d%%" % [SimulationWorld.cargo_label(car),ceili(ratio*100)]
						alarm_end = run.sim_time + 3.8
					break
			"ENEMY_KILLED":
				var hunt: Dictionary = run.combat_stats.salt.battle.track.get(ev.id,{})
				if hunt.get("special","") == "red": _note(dispatch_text.red_kill,4.8,3)
				if hunt.get("special","") == "red_final": _note("虎岭来电，回援的红布车已击毁。",4.0,3)
				sound.field_sound("explosion_heavy",ev.pos,sim)
				battle_fx.killed(ev,camera.get_screen_center_position() - camera.offset)
			"CAR_DROPPED","CAR_COUPLED":
				sound.play_sfx("couple_clank")
				if ev.type=="CAR_COUPLED" and ev.car_instance_id.begins_with("oil"):
					_note("双罐接妥。按 G 出场，准备突围！" if run.both() else "油罐接妥。按 G 牵出，清岔后再按 R。")
			"SWITCH_THROWN","SWITCH_REALIGNED": sound.play_sfx("switch_throw")
			"SPUR_CLEAR": _note("全列清岔，主线已开通。按 G 前进。")
			"RADIO": sound.play_sfx("notice")
			"ENEMY_SPAWNED":
				if ev.get("domain")=="air" and sim.sim_time>=_next_air_alert:
					_next_air_alert = sim.sim_time+7.0
					sound.play_sfx("enemy_plane_pass")
					_note("空袭警报！保持车速，尽快通过。",3.0)
			"CHECKPOINT_SAVED":
				battle_fx.sync_checkpoint(sim,ev.index)
				_credit_leg()
				if not trial and _save_count < ev.index:
					if slots.checkpoint(sim.checkpoints[ev.index-1]):
						_save_count = ev.index
					else: _note(slots.warning,6.0,5)
			"SALT_INTERCEPT":
				if field: field.pennants.accept_intercept(ev)
			"CHECKPOINT_RESTORED":
				starter_rear_loco = run.player.has_rear_loco()
				if field: field.pennants.clear_feedback()
				ticket_flash_end = 0.0
				alarm_end = 0.0
				dispatch_hint = ""
				repair_price = -1
				telegrams.clear()
				_seen_task = ""
				_seen_radio = ""
				banner_end = 0.0
				prev_loco_angle = sim.player.find_loco().angle
				sound.reset_battle_audio()
				battle_fx.restore_checkpoint(sim,ev.get("pending_fx",[]))
				_apply_camera_shake(false)
				_next_air_alert = 0.0
