extends Control
## A private test drive. Never calls the campaign's dispatch or result functions.
signal finished

const Kit := preload("res://view/battle/field_kit.gd")
const MuField := preload("res://view/battle/mu_field.gd")
const Trial := preload("res://sim/mission/editor_world.gd")
const Art := preload("res://view/editor/map_art.gd")
const Actors := preload("res://view/editor/drive_actors.gd")
const Effects := preload("res://view/battle/battle_fx.gd")
const BlastCamera := preload("res://view/battle/blast_camera.gd")
const EditorSurface := preload("res://view/editor/editor_surface.gd")
const Lighting := preload("res://view/battle/light_geometry.gd")
const EffectPolicy := preload("res://view/battle/effect_policy.gd")
const Doc := preload("res://sim/mission/editor_doc.gd")
const PANEL := Color("#121c24")
const INK := Kit.INK
const TEXT := Kit.PAPER
const MINT := Kit.LIME
const FAINT := Kit.MUTED
const RULE := Color("#465764")
const GOLD := Kit.GOLD
const RED := Kit.WARNING


const TOP := 61.0
const BOTTOM := 102.0
const KEYS := {KEY_D:"throttle_up",KEY_RIGHT:"throttle_up",KEY_A:"throttle_down",KEY_LEFT:"throttle_down",
	KEY_SPACE:"brake",KEY_S:"brake",KEY_Q:"toggle_switch",KEY_R:"reverse",KEY_K:"switch_cab",
	KEY_U:"repair_group",KEY_H:"buy_field_repair",KEY_C:"coast",KEY_P:"pause",KEY_F:"fast",KEY_M:"map",KEY_TAB:"map",KEY_T:"retry",KEY_ESCAPE:"exit",KEY_F8:"effects",KEY_F9:"daylight"}

var sim := Trial.new()
var doc: Dictionary
var _art := Art.new()
var _ground: Node2D
var _actors: Actors
var _fx: Effects
var _surface_provider: RefCounted
var effect_policy = null
var _hud: Node2D
const DayColors := preload("res://view/battle/day_colors.gd")
var _lamps: Node2D
var _day := preload("res://view/battle/day_layer.gd").new()
var _sound: SoundController
var _muted: bool
var _original_sheets: Array
var _propulsion: String
var _playing := false
var _paused := false
var _overview := false
var _fast := 1
var _combat_clock := preload("res://view/battle/combat_clock.gd").new()
var _zoom := 1.0
var _camera := Vector2.ZERO
var _shake := Vector2.ZERO
var _cursor := Vector2.ZERO
var _scene := Rect2()
var _limits := Rect2()
var _drawn := Rect2()
var _drawn_zoom := -1.0
var _hot := {}
var _route := PackedVector2Array()
var _message := ""
var _message_s := 0.0


func setup(scenario: Dictionary, game, art = null, preset: Dictionary = {}, reserve := 0) -> Dictionary:
	doc = scenario.duplicate(true)
	var outcome := sim.start(doc,preset,reserve)
	if not outcome.ok:
		return outcome
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	_limits = Rect2(Vector2.ZERO,Doc.vec(doc.map_size))
	if not preset.is_empty():
		for nd in sim.graph.nodes.values():
			if not _limits.has_point(nd.pos):
				_limits = _limits.merge(Rect2(nd.pos-Vector2.ONE*96,Vector2.ONE*192))
	_propulsion = sim.player.find_loco().propulsion
	_sound = game.sound
	_muted = _sound.muted
	_sound.set_muted(false)
	_ground = Node2D.new()
	add_child(_ground)
	_ground.draw.connect(_land)
	_fx = Effects.new()
	add_child(_fx)
	_fx.setup(sim.bundle.level)
	# EditorSim deliberately has no campaign terrain dictionary. Bind the
	# actual terrain drawing state (generated mask, hand bridges, dabs) so a
	# trial shell on the bridge hits the deck instead of falling back to land.
	# Workbench passes its live MapArt; headless/legacy callers that omit it
	# still get a freshly generated surface instead of the old all-land fallback.
	if art != null:
		_art = art
	_install_effect_policy()
	_actors = Actors.new()
	_actors.z_index = 72
	_fx._r10_fire.z_index = _actors.z_index + 1
	add_child(_actors)
	_lamps = preload("res://view/battle/cab_light_layer.gd").new()
	_lamps.z_index = 71
	_actors.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_actors.sim = sim
	_actors.wayside = _art.ground.wayside
	_actors.fx = _fx
	_actors.ctrl = game
	_actors.policy = effect_policy
	_actors.atlas.finish_warmup()
	_original_sheets = _actors.atlas.unit_sheets.keys()
	for car in sim.player.cars:
		if car.catalog_id not in _original_sheets and not _actors.atlas.unit_sheets.has(car.catalog_id):
			_actors.atlas._load_units([car.catalog_id])
	add_child(_day)
	add_child(_lamps)
	_hud = Node2D.new()
	_hud.z_index = 80
	_hud.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(_hud)
	_hud.draw.connect(_instruments)
	resized.connect(_resize)
	_cursor = get_local_mouse_position()
	_playing = true
	_restart_view()
	return outcome


func _install_effect_policy() -> void:
	effect_policy = EffectPolicy.new()
	effect_policy.changed.connect(_on_effect_policy_changed)
	_fx.bind_effect_policy(effect_policy)
	_on_effect_policy_changed()


func _on_effect_policy_changed() -> void:
	if _hud != null:
		_refresh_day()
		_hud.queue_redraw()


func _refresh_day() -> void:
	effect_policy.solar_cover = DayColors.editor_cloud(sim.weather.kind)
	var cast := Lighting.ORIGINAL if _overview else Lighting.sun(sim.day_hour(),effect_policy)
	if _art.ground.crossings.set_sun(cast,effect_policy.allows("materials")):
		_ground.queue_redraw()
	var strength:float = 0.0 if _overview else effect_policy.lamp_strength(sim)
	_lamps.refresh(sim,strength,_fx.low_effects)
	if _art.ground.wayside.light_strength != strength:
		_art.ground.wayside.light_strength = strength
		_actors.queue_redraw()
	_day.position = _scene.position
	_day.size = _scene.size
	_day.apply(sim.day_hour(),DayColors.editor_salt(doc),DayColors.editor_cloud(sim.weather.kind),
		not _overview and effect_policy.master and effect_policy.daylight,effect_policy.allows("lights"))


func _restart_view() -> void:
	_paused = false
	_fast = 1
	_overview = false
	_message_s = 0
	_drawn_zoom = -1
	effect_policy.reset()
	effect_policy.begin_day(sim)
	_fx.low_effects = false
	_surface_provider = EditorSurface.create(_art, doc, sim)
	_fx.bind_surface(_surface_provider, sim)
	_combat_clock.remainder = 0.0
	_fx.reset(sim)
	_sound.reset_battle_audio()
	_sound.play_sfx("train_whistle",0.02)
	_resize()


func _exit_tree() -> void:
	if not _playing:
		return
	_playing = false
	_art.ground.crossings.set_sun(Lighting.ORIGINAL)
	_sound.set_muted(true)
	_sound.set_muted(_muted)
	# Only release textures first acquired by this trial.
	for key in _actors.atlas.unit_sheets.keys():
		if key not in _original_sheets:
			_actors.atlas.unit_sheets.erase(key)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _playing and sim.phase == "playing":
		_release()
		_paused = true
		_settle_camera()
		_fast = 1


func _resize() -> void:
	_scene = Rect2(0,TOP,size.x,maxf(1,size.y-TOP-BOTTOM))
	_follow(0.0)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),INK)


func _world_target() -> Vector2:
	return _ground.transform.affine_inverse() * _cursor - _shake


func _settle_camera() -> void:
	_fx.camera_kick = Vector2.ZERO
	if _shake != Vector2.ZERO:
		_place_camera(_ground.scale.x)


func _follow(dt: float) -> void:
	# The campaign fog shader assumes a Camera2D. This workbench has a local
	# transform and shows the whole terrain. Contacts still respect sight.
	_fx._fog.hide()
	var z := _zoom
	if _overview:
		var fit := (_scene.size-Vector2(64,50)) / _limits.size
		z = maxf(0.001,minf(fit.x,fit.y))
		_camera = _limits.get_center()
	else:
		var focus: Vector2 = sim.player.cars[-1 if sim.get_active_travel_sign()<0 else 0].pos
		var half := (_scene.size*0.5)/z
		var margin := half.min(_limits.size*0.5)
		var target := focus.clamp(_limits.position+margin,_limits.end-margin)
		_camera = target if dt == 0.0 else _camera.lerp(target,1.0-exp(-8.0*dt))
	_place_camera(z)


func _place_camera(z: float) -> void:
	var area := Rect2(_camera - _scene.size * 0.5 / z, _scene.size / z)
	_shake = BlastCamera.offset(_fx, not _overview and not _paused and sim.phase=="playing",
		z, area, _limits)
	var shift := _scene.get_center()-(_camera+_shake)*z
	for layer: Node2D in [_ground,_fx,_actors,_lamps]:
		layer.position = shift
		layer.scale = Vector2.ONE*z
	var view := _ground.transform.affine_inverse()*_scene
	_actors.bounds = view.grow(160)
	if _drawn_zoom != z or not _drawn.encloses(view):
		_drawn_zoom = z
		_drawn = view.grow(380.0/z)
		_ground.queue_redraw()
	_actors.queue_redraw()
	_refresh_day()
	_hud.queue_redraw()


func _land() -> void:
	# Fill the off-map approach under the track without enlarging the authored terrain.
	if _limits != Rect2(Vector2.ZERO,Doc.vec(doc.map_size)):
		const Ground := preload("res://view/editor/landscape.gd")
		var area := _drawn.intersection(_limits)
		var dry:bool = doc.base in ["sand","salt_original"]
		_ground.draw_rect(area,Ground.SOIL.sand if dry else Ground.SOIL.grass)
		Ground._grain(_ground,area,dry,_drawn_zoom,false,false)
	_art.draw(_ground,doc,sim.graph,_drawn,_drawn_zoom,false)


func _process(dt: float) -> void:
	if not _playing or not is_visible_in_tree():
		return
	_message_s = maxf(0.0,_message_s-dt)
	var active := not _paused and sim.phase == "playing"
	var curve_rate := 0.0
	if active:
		if not _overview:
			sim.apply_command({"action":"aim","pos":_world_target()})
		var previous := float(sim.player.find_loco().angle)
		var elapsed := _combat_clock.advance(sim, dt, _fast, _fx, _events)
		curve_rate = absf(angle_difference(previous,sim.player.find_loco().angle))/maxf(elapsed,0.001)
		_fx.emit_train_smoke(elapsed,sim,_propulsion)
	_events()
	_sound.update_train_state(sim,active and sim.phase=="playing",curve_rate,dt)
	_follow(dt)


func _events() -> void:
	for e in sim.pop_events():
		match e.type:
			"WEAPON_FIRED":
				var style := ""
				if e.side == "player":
					style = SoundController.manual_style(sim.bundle.turrets.get(e.get("catalog_id",""),{}))
					_sound.manual_action(style,sim.sim_time)
				else:
					_sound.field_sound("near_"+str(e.side),e.pos,sim,_actors.bounds)
				if sim.is_visible(e.pos) or e.side=="player":
					_fx.fired(e,style,_actors.atlas)
			"PROJECTILE_IMPACT":
				_fx.impact(e)
				BlastCamera.impact(_fx, sim, e, _camera)
				if e.side=="player" and e.hit in ["enemy","building"] and sim.is_visible(e.pos):
					_sound.manual_contact(e.hit,sim.sim_time)
				elif e.hit=="ground" and e.domain!="air":
					var surface := _fx._surface(e.pos)
					_sound.field_sound("earth_hit" if surface=="land" else surface+"_hit",e.pos,sim)
			"ENEMY_KILLED":
				_sound.field_sound("explosion_heavy",e.pos,sim)
				_fx.killed(e,_camera)
			"PLAYER_CAR_HIT":
				_sound.car_strike(e,sim)
				_fx.car_hit(e,sim.player.cars)
			"SWITCH_THROWN","SWITCH_REALIGNED": _sound.play_sfx("switch_throw")
			"BUFFER_CONTACT":
				_sound.play_sfx("buffer_thud")
				_hint("已抵达止挡    R  倒车退出" if e.node_id!=doc.start else "已到起点    D  向前发车")
			"EDITOR_TASK": _sound.play_sfx("couple_clank")
			"EDITOR_MESSAGE": _sound.play_sfx("notice")
			"MISSION_WON":
				_sound.play_sfx("train_whistle")
				_sound.set_victory_music(true)

func _hint(line: String) -> void:
	_message = line
	_message_s = 2.3


func _release() -> void:
	if sim.firing_held:
		sim.apply_command({"action":"set_firing","held":false})


func _action(id: String) -> void:
	if id=="exit":
		_release()
		set_process_input(false)
		finished.emit()
		return
	if id=="retry":
		if sim.retry_from_checkpoint():
			_restart_view()
		return
	if id=="daylight":
		_hint(effect_policy.toggle_day(sim))
		return
	if id=="effects":
		_fx.low_effects = not _fx.low_effects
		_settle_camera()
		_hint("精简特效  /  F8 恢复" if _fx.low_effects else "完整特效  /  F8 精简")
		return
	if sim.phase!="playing":
		return
	if id=="repair_group" or id.begins_with("group:"):
		if not sim.combat_stats.has("mu_power"): return
		var count:int = sim.combat_stats.mu_power.size()
		var target:int = sim.combat_stats.mu_repair_target
		if id=="repair_group":
			target = -1 if target+1>=count else target+1
		else:
			var k:=int(id.get_slice(":",1))
			target = -1 if target==k else k
		sim.combat_stats.mu_repair_target=target
		_hint("抢修目标    "+("自动选择" if target<0 else "ABCD"[target]+" 组"))
		return
	match id:
		"pause":
			_paused = not _paused
			_settle_camera()
			_fast = 1
			_release()
		"map":
			_overview = not _overview
			_release()
			_follow(0.0)
		"fast":
			_fast = 1 if _fast==4 else _fast*2
			_paused = false
		_:
			var cmd := {"action":id}
			if id.begins_with("switch:"):
				cmd = {"action":"toggle_switch","node_id":id.trim_prefix("switch:")}
			if _paused and cmd.action!="toggle_switch":
				_hint("已暂停    P  继续")
				return
			var res := sim.apply_command(cmd)
			if cmd.action == "toggle_switch":
				if res.ok:
					_hint(_branch_text(sim.graph.nodes[res.node_id]))
				else:
					_hint("列车占用道岔，退清后再切换" if res.get("reason","")=="LOCKED" else "附近没有可切换的道岔")
			elif id=="switch_cab":
				if sim.combat_stats.has("mu_power"):
					_hint("已切至 "+MuField.active_cab(sim)+" 端，当前为零档。" if res.ok else "请先停稳，并检查备用驾驶端。")
				else:
					_hint(("尾机接管" if sim.player.rear_cab else "前机接管") if res.ok else "此编组没有尾机")
			elif id=="buy_field_repair":
				var note := "按组抢修与补能完成" if sim.combat_stats.has("mu_power") else "全列抢修完毕，能源已补充"
				_hint(note if res.ok else ("军费不足" if res.get("reason","")=="NO_CASH" else "当前无需抢修或额度已用完"))


func _input(e: InputEvent) -> void:
	if not _playing or not is_visible_in_tree():
		return
	get_viewport().set_input_as_handled()
	if e is InputEventKey:
		if e.pressed and not e.echo:
			var key: int = e.keycode if e.keycode!=KEY_NONE else e.physical_keycode
			if key in KEYS:
				_action(KEYS[key])
			elif key==KEY_B and _paused:
				_action("exit")
			elif key in [KEY_ENTER,KEY_KP_ENTER] and sim.phase!="playing":
				_action("exit")
		return
	if e is not InputEventMouse:
		return
	_cursor = get_global_transform_with_canvas().affine_inverse()*e.position
	if e is InputEventMouseMotion:
		if not _scene.has_point(_cursor):
			_release()
		return
	if e is not InputEventMouseButton:
		return
	if not e.pressed:
		if e.button_index==MOUSE_BUTTON_LEFT:
			_release()
		return
	if e.button_index==MOUSE_BUTTON_LEFT:
		for id: String in _hot:
			if _hot[id].has_point(_cursor):
				_action(id)
				return
	if not _scene.has_point(_cursor) or sim.phase!="playing":
		return
	if e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		if not _overview:
			_zoom = clampf(_zoom*(1.12 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1/1.12),0.35,1.65)
			_follow(0.0)
	elif e.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
		var nearest := ""
		var distance := 22.0
		for nd: Dictionary in sim.graph.nodes.values():
			if nd.type=="junction":
				var gap := _cursor.distance_to(_ground.transform*(nd.pos+_shake))
				if gap < distance:
					nearest = nd.id
					distance = gap
		if nearest!="":
			_action("switch:"+nearest)
		elif e.button_index==MOUSE_BUTTON_LEFT and not _overview and not _paused:
			sim.apply_command({"action":"set_firing","held":true,"pos":_world_target()})


func _branch_text(nd: Dictionary) -> String:
	var branch: String = nd.branches[nd.switch_index]
	var edge: Dictionary = sim.graph.edges[branch]
	var next: Dictionary = sim.graph.nodes[edge.to if edge.from==nd.id else edge.from]
	return "%s   →   %s" % [nd.label,next.label]


func _text(x: float,y: float,w: float,line: String,px:=16,col:=TEXT,bold:=true,align:=HORIZONTAL_ALIGNMENT_LEFT) -> void:
	_hud.draw_string(Kit.font(bold),Vector2(x,y),line,align,w,px,col)


func _button(key: String,r: Rect2,line: String,accent:=false,tone:=MINT) -> void:
	_hot[key] = r
	var hover := r.has_point(_cursor)
	var paint:=Kit.AMBER if tone==MINT else tone
	Kit.tab_plate(_hud,r,paint if accent or hover else Color("#22323d"),paint if accent or hover else RULE,6.0)
	_text(r.position.x,r.get_center().y+6,r.size.x,line,16,INK if accent or hover else TEXT,true,HORIZONTAL_ALIGNMENT_CENTER)


func _chip(p: Vector2,line: String,tone: Color,maximum:=240.0) -> void:
	var w := minf(maximum,Kit.font(true).get_string_size(line,0,-1,15).x+26)
	var ctr := p.clamp(_scene.position+Vector2(w/2+8,18),_scene.end-Vector2(w/2+8,18))
	var r := Rect2(ctr-Vector2(w/2,15),Vector2(w,30))
	_hud.draw_rect(r,Color("#081015f0"))
	_hud.draw_rect(r,tone,false,1)
	_text(r.position.x+6,ctr.y+5,w-12,line,15,tone,true,HORIZONTAL_ALIGNMENT_CENTER)


# Use the same directed crossings as the consist. Looking at the route must
# never realign a spring switch or commit the driver's choice.
func _trace_route(current: String) -> float:
	_route.clear()
	var direction := sim.get_active_travel_sign()
	var tip := sim.player.get_front_bumper_loc(sim.graph) if direction>0 else sim.player.get_rear_bumper_loc(sim.graph)
	var id: String = tip.edge_id
	var seen := {}
	direction *= int(tip.dir)
	var raw: float = tip.raw_s
	var travelled := 0.0
	var distance := INF
	if _overview:
		_route.append(tip.pos)
	while not seen.has([id,direction]):
		seen[[id,direction]] = true
		var edge: Dictionary = sim.graph.edges[id]
		if _overview:
			var at := int(edge.cum.bsearch(raw))
			var segment: PackedVector2Array = edge.pts.slice(at) if direction>0 else edge.pts.slice(0,at)
			if direction<0:
				segment.reverse()
			_route.append_array(segment)
		travelled += float(edge.length)-raw if direction>0 else raw
		var node := sim.graph.get_exit_node(id,direction)
		if node==current and distance==INF:
			distance = travelled
			if not _overview:
				break
		var next := sim.graph.step_across_node(node,id,false)
		if next.blocked:
			break
		id = next.edge_id
		direction = next.dir
		raw = 0.0 if direction>0 else sim.graph.get_edge_length(id)
	if _route.size()>1:
		_hud.draw_polyline(_ground.transform*_route,MINT,3,true)
	return distance


func _switch_caption(pt:Vector2,line:String,tone:Color) -> void:
	var center := pt + Vector2(0,44)
	if not _overview:
		var half := minf(240.0,Kit.font(true).get_string_size(line,0,-1,15).x+26)*.5
		var margin := Vector2(half+8,18)
		for shift in [Vector2.ZERO,Vector2(-40,0),Vector2(40,0),Vector2(0,-88),Vector2(-76,0),Vector2(76,0),Vector2(0,54)]:
			var candidate := (center+Vector2(shift)).clamp(_scene.position+margin,_scene.end-margin)
			var occupied := Rect2(candidate-Vector2(half,15),Vector2(half*2,30)).grow(17)
			var clear := true
			for lens:Dictionary in _art.ground.wayside.lights:
				if occupied.has_point(_ground.transform*lens.pos):
					clear = false
					break
			if clear:
				center = candidate
				break
	_chip(center,line,tone)


# Once the nose passes the points, Q may have no target. The trailing axles
# still own the lock. Keep that indication until clearance, without ever
# overriding a different valid Q target or changing the simulation.
func _switch_indicator() -> String:
	var ahead := sim.find_nearest_unlocked_or_ahead_junction()
	if ahead!="":
		return ahead
	for nd:Dictionary in sim.graph.nodes.values():
		if nd.type=="junction" and nd.locked_by==sim.player.id:
			return nd.id
	return ""


func _signs(ahead: String) -> void:
	var current := ""
	var objective_kind := ""
	if sim.task_index<doc.tasks.size():
		var job: Dictionary = doc.tasks[sim.task_index]
		objective_kind = job.kind
		if job.kind!="kill":
			current = job.node
	var remaining := _trace_route(current) if _overview or current!="" else INF
	var hover := ""
	for nd: Dictionary in sim.graph.nodes.values():
		var pt: Vector2 = _ground.transform*nd.pos
		if not _scene.has_point(pt):
			continue
		if _overview and pt.distance_to(_cursor)<16.0:
			hover = nd.id
		if nd.type=="junction":
			var branch: String = nd.branches[nd.switch_index]
			var edge: Dictionary = sim.graph.edges[branch]
			var forward := 1 if edge.from==nd.id else -1
			var path := PackedVector2Array([pt])
			var length := minf(edge.length,clampf(176.0/_drawn_zoom,100,520))
			for i in range(1,14):
				path.append(_ground.transform*sim.graph.sample_directed(branch,length*i/13.0,forward).pos)
			var tint := GOLD if nd.locked_by!="" else MINT
			_hud.draw_polyline(path,INK,5.0,true)
			_hud.draw_polyline(path,tint,2.5,true)
			_hud.draw_circle(pt,10,INK,true,-1,true)
			_hud.draw_circle(pt,7,tint,false,2,true)
			_hud.draw_circle(pt,3,tint)
			if nd.id==ahead and (current!=nd.id or not _overview):
				var caption := ("占用锁岔   →   "+str(sim.graph.nodes[edge.to if edge.from==nd.id else edge.from].label)) if nd.locked_by!="" else ("Q   "+_branch_text(nd))
				_switch_caption(pt,caption,tint)
		elif nd.id!=current and (nd.type=="buffer" or _overview):
			_hud.draw_circle(pt,6,INK)
			_hud.draw_circle(pt,3,FAINT)
			if not _overview or sim.graph.nodes.size()<22:
				_chip(pt+Vector2(0,46),nd.label,FAINT,140)
	if _overview:
		var lead: Vector2 = _ground.transform*sim.player.driving_loco().pos
		_hud.draw_circle(lead,11,TEXT,false,2,true)
		_hud.draw_circle(lead,5,MINT)
	if current!="":
		var station: Dictionary = sim.graph.nodes[current]
		var dest: Vector2 = _ground.transform*station.pos
		var stop := objective_kind!="reach"
		var hint := "停稳" if stop else "抵达"
		var near := sim.player.overlaps_node_clearance(sim.graph,current,Trial.STOP_RADIUS)
		if stop and near:
			hint = "空格  制动" if absf(sim.player.speed_kmh)>0.1 else "到位"
		elif remaining==INF:
			hint = "检查岔道或倒车"
		elif stop and not _overview:
			hint = "空格  制动" if remaining<=sim.stopping_distance_u(true) else "停车  %d u" % ceili(remaining)
		var delta := dest-_scene.get_center()
		var border := _scene.size*0.5-Vector2(28,45)
		var ratio := (delta/border).abs()
		var distance := maxf(ratio.x,ratio.y)
		if distance>1.0:
			var direction := delta.normalized()
			var tip := _scene.get_center()+delta/distance
			var base := tip-direction*18.0
			var side := direction.orthogonal()*10.0
			var arrow := PackedVector2Array([tip,base+side,base-side])
			_hud.draw_colored_polygon(arrow,GOLD)
			_hud.draw_polyline(PackedVector2Array([tip,base+side,base-side,tip]),INK,2,true)
			_chip(tip-direction*123,station.label+"   "+hint,GOLD,202)
		else:
			_hud.draw_circle(dest,16,INK,false,5,true)
			_hud.draw_circle(dest,16,GOLD,false,2.5,true)
			_chip(dest+Vector2(0,-58),station.label+"  ·  "+hint,GOLD)
	if hover!="":
		var nd: Dictionary = sim.graph.nodes[hover]
		var occupied: bool = nd.type=="junction" and nd.locked_by!=""
		var label := (("占用锁岔    " if occupied else "点击改道    ")+_branch_text(nd)) if nd.type=="junction" else str(nd.label)
		_chip(_cursor+Vector2(0,-33),label,GOLD if occupied else MINT,310)
	if sim.firing_held and not _overview:
		_hud.draw_circle(_cursor,14,INK,false,4,true)
		_hud.draw_circle(_cursor,14,GOLD,false,2,true)
		_hud.draw_circle(_cursor,3,RED)

func _clock(seconds: float) -> String:
	return "%02d:%02d" % [floori(seconds/60.0),int(seconds)%60]


func _message_box(line: String) -> void:
	if line=="":
		return
	var w := minf(680,Kit.font(true).get_string_size(line,0,-1,17).x+38)
	var rows := ceili(Kit.font(true).get_string_size(line,0,-1,17).x/(w-36))
	var box := Rect2((size.x-w)/2,TOP+15,w,20+26*rows)
	_hud.draw_rect(box,Color("#111b24ec"))
	_hud.draw_rect(Rect2(box.position,Vector2(3,box.size.y)),GOLD)
	_hud.draw_multiline_string(Kit.font(true),box.position+Vector2(18,29),line,HORIZONTAL_ALIGNMENT_CENTER,w-36,17,-1,TEXT)


func _sky() -> void:
	if _overview or sim.weather.kind==0:return
	var kind:int=sim.weather.kind
	var surface_detail: bool = effect_policy == null or effect_policy.allows("materials")
	var tint:Color=[Color.TRANSPARENT,Color("203c5550"),Color("c8d9d861"),Color("ad7c415d")][kind]
	_hud.draw_rect(_scene,tint)
	if surface_detail and kind in [1,3]:
		var rain:=kind==1
		var speed:=Vector2(-130,600) if rain else Vector2(290,-17)
		var delta:=Vector2(-4,16) if rain else Vector2(32,-2)
		for i in (190 if rain else 65):
			var point:=Vector2(i*479.31,i*i*123.81)+speed*sim.sim_time
			var p:=Vector2(fposmod(point.x,_scene.size.x),fposmod(point.y,_scene.size.y))+_scene.position
			_hud.draw_line(p,p+delta,Color("c6ecff67") if rain else Color("ffe7af65"),1,true)
	_chip(_scene.position+Vector2(64,34),Doc.WEATHER[kind],GOLD)

func _groups(y: float) -> void:
	var powers: Array = sim.combat_stats.mu_power
	var hp := [1.0,1.0,1.0,1.0]
	for c in sim.player.cars:
		var i:int=c.get("mu_group",powers.size()-1)
		hp[i]=minf(hp[i],c.hp/c.max_hp)
	var selected:int = sim.combat_stats.mu_repair_target
	_text(325,y+23,264,"最低耐久 / 能源 %     U  "+("自动" if selected<0 else "ABCD"[selected]+" 组"),15,FAINT)
	for i in powers.size():
		var pct:float=powers[i].pct
		var box:=Rect2(325+(i%2)*134,y+31+(i/2)*32,128,28)
		var line:="%s   %d / %d"%["ABCD"[i],roundi(hp[i]*100),roundi(pct)]
		_button("group:"+str(i),box,line,selected==i,RED if hp[i]<0.3 or pct<=15 else MuField.COLORS[i])

func _title() -> String:
	return ("继承出战" if sim.bundle.level.get("editor_inherit",false) else "剧本试跑")+"    /    "+str(doc.title)

func _instruments() -> void:
	_hot.clear()
	var w := size.x
	_sky()
	var ahead := _switch_indicator()
	var locked: bool = ahead!="" and sim.graph.nodes[ahead].locked_by!=""
	_signs(ahead)
	_hud.draw_rect(Rect2(0,0,w,TOP),PANEL)
	_hud.draw_line(Vector2(0,TOP),Vector2(w,TOP),RULE,2)
	var count: int = doc.tasks.size()
	var title := _title()
	var phase := "%d / %d" % [mini(sim.task_index+1,count),count] if count else "自由行车"
	_text(23,21,w-740,title,14,FAINT)
	_text(23,48,w-727,sim.objective(),21)
	_text(w-697,37,98,phase,17,MINT)
	var limited: bool = doc.time_limit>0
	var shown := maxf(0,ceilf(doc.time_limit-sim.sim_time)) if limited else sim.sim_time
	_text(w-601,21,84,"剩余时间" if limited else "用时",14,FAINT)
	_text(w-601,46,90,_clock(shown),20,RED if limited and shown<=30 else TEXT)
	_text(w-500,21,114,"军费",14,FAINT)
	_text(w-500,46,130,"$ %d"%sim.cash,20,GOLD)
	_button("map",Rect2(w-377,11,89,39),"M  跟车" if _overview else "M  全图",_overview)
	_button("fast",Rect2(w-281,11,67,39),"F  ×%d"%_fast,_fast>1)
	_button("pause",Rect2(w-207,11,85,39),"P  继续" if _paused else "P  暂停",_paused)
	_button("exit",Rect2(w-115,11,98,39),"Esc  返回")
	var y := _scene.end.y
	_hud.draw_rect(Rect2(0,y,w,BOTTOM),PANEL)
	_hud.draw_line(Vector2(0,y),Vector2(w,y),RULE,2)
	var cab := sim.player.cab_sign()
	var v := sim.player.speed_kmh*cab
	var vset := sim.player.target_speed_kmh*cab
	var mu := sim.combat_stats.has("mu_power")
	var cab_title := "尾机当值" if sim.player.rear_cab else "前机当值"
	if mu: cab_title = "%s  %d 组联运"%[MuField.active_cab(sim),sim.combat_stats.mu_power.size()]
	_text(21,y+27,196,cab_title,15,FAINT)
	_text(20,y+68,103,"%+.1f"%v,30,MINT)
	_text(126,y+65,75,"km/h",16,FAINT)
	_text(223,y+27,120,"目标速度",15,FAINT)
	_text(221,y+65,102,"惰行" if sim.coasting else "%+d"%roundi(vset),26,GOLD if vset<0 else TEXT)
	if mu:
		_groups(y)
	else:
		var hp := 1.0
		for car in sim.player.cars:
			hp = minf(hp,car.hp/car.max_hp)
		for j in 2:
			var fraction := hp if j==0 else sim.fuel_pct/100.0
			var x := 332.0+138*j
			_text(x,y+27,128,"最低耐久" if j==0 else "能源",15,FAINT)
			_text(x,y+62,128,"%d%%"%roundi(fraction*100),22,RED if fraction<0.3 else TEXT)
			_hud.draw_rect(Rect2(x,y+73,105,4),RULE)
			_hud.draw_rect(Rect2(x,y+73,105*fraction,4),Kit.condition_color(fraction))
	var x0 := 602.0
	var step := (w-x0-15)*0.2
	for j in 5:
		var cmd: String = ["throttle_down","throttle_up","brake","reverse","toggle_switch"][j]
		var label: String = ["A  减档","D  加档","空格  急停","R  倒车","Q  切岔"][j]
		if cmd=="toggle_switch" and locked:
			_button(cmd,Rect2(x0+j*step,y+14,step-7,42),"Q  已锁岔",true,GOLD)
		else:
			_button(cmd,Rect2(x0+j*step,y+14,step-7,42),label,j==2,RED if j==2 else MINT)
	var detail := "左键开火      滚轮缩放      H 抢修 $%d      C 惰行      T 重试"%sim.field_repair_cost()
	if mu:
		detail = "左键开火    K 换端    U 选组    H 抢修 $%d    C 惰行    T 重试"%sim.field_repair_cost()
	elif sim.player.has_rear_loco():
		detail += "      K 换端"
	if _overview:
		detail = "绿色线路  预计走向       点击道岔改线       M  返回跟车"
	_text(x0,y+83,w-x0-18,detail,15,FAINT,false)
	if sim.phase!="playing":
		_result()
		return
	if _paused:
		_message_box("已暂停     "+("道岔占用" if locked else "Q  切换道岔")+"     P  继续     T  重试     Esc  返回编辑器")
	elif _message_s>0.0:
		_message_box(_message)
	elif sim.sim_time<sim.notice_until and sim.notice!="":
		_message_box(sim.notice)
	elif sim.sim_time<4.5 and not _overview:
		_message_box(doc.get("briefing",""))


func _result() -> void:
	_hot.clear()
	_hud.draw_rect(Rect2(Vector2.ZERO,size),Color("#03090fbf"))
	var won := sim.phase=="won"
	var tone := MINT if won else RED
	var p := size*0.5-Vector2(270,149)
	_hud.draw_rect(Rect2(p,Vector2(540,298)),PANEL)
	_hud.draw_rect(Rect2(p,Vector2(540,298)),RULE,false,1)
	_hud.draw_rect(Rect2(p,Vector2(540,4)),tone)
	_text(p.x+25,p.y+38,485,_title(),16,FAINT)
	_text(p.x+24,p.y+84,480,"任务完成" if won else "任务失败",30,tone)
	var result_line := "已完成所有目标。" if won else sim.failure_reason
	if won and sim.task_index<doc.tasks.size():
		result_line = "已触发胜利条件。"
	_hud.draw_multiline_string(Kit.font(),p+Vector2(25,118),result_line,HORIZONTAL_ALIGNMENT_LEFT,488,16,3,TEXT)
	var stats := "用时  %s     完成  %d / %d     击毁  %d     军费  $%d" % [_clock(sim.sim_time),sim.task_index,doc.tasks.size(),sim.kills,sim.cash]
	_text(p.x+25,p.y+199,500,stats,16,FAINT)
	_button("retry",Rect2(p+Vector2(25,230),Vector2(199,45)),"T   重新试跑")
	_button("exit",Rect2(p+Vector2(237,230),Vector2(278,45)),"Esc   返回编辑器",true)
