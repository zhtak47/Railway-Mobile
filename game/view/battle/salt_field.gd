extends Node2D

const Kit := preload("res://view/battle/field_kit.gd")
const TILE := Vector2(12600,10080)
const PANEL := Color("#0e1c24ea")
const GOOD := Color("#8ef6cd")
const AMBER := Color("#ffc15f")
const CRANE := preload("res://assets/salt/crane.svg")
var s
var tiles := {}
var _ground := preload("res://view/battle/salt_ground.gd").new()
var visible_rect := Rect2()
var yard_overlay:=Rect2()
var rail_sets := {}
var stops := {}
const Siding := preload("res://view/battle/salt_sidings.gd")
const Terminal := preload("res://view/battle/salt_terminal.gd")
const ESCORT_END := Vector2(733,-105)
var scenery := preload("res://view/battle/salt_wayside.gd").new()
var pennants := preload("res://view/battle/salt_signals.gd").new()
var soil := ShaderMaterial.new()
const Signals := preload("res://view/battle/west_rail_marks.gd")
const CACHE := preload("res://assets/salt/cache.svg")
var blades := {}
var weather := ColorRect.new()
var sky := ShaderMaterial.new()
var day_layer := preload("res://view/battle/day_layer.gd").new()
var _day_cloud := 0.5
var _day_cloud_ready := false
var climate := "晴间云"
const Surface := preload("res://view/battle/salt_surface.gd")
const DayColors := preload("res://view/battle/day_colors.gd")
var ambience := preload("res://view/battle/salt_ambience.gd").new()
var local_weather := Vector4.ZERO
var _effect_policy = null
var _legacy_reduced := false

func setup(sim) -> void:
	s = sim
	z_index = 25
	add_child(scenery)
	scenery.setup(sim)
	scenery.tracks = rail_sets
	add_child(pennants)
	pennants.setup(sim)
	soil.shader = preload("res://view/battle/salt_grain.gdshader")
	soil.set_shader_parameter("earth",preload("res://assets/field/earth.png"))
	var noise := FastNoiseLite.new()
	noise.frequency = 0.036
	noise.fractal_octaves = 5
	noise.seed = 7324
	sky.shader = preload("res://view/battle/salt_sky.gdshader")
	var grain := ImageTexture.create_from_image(noise.get_seamless_image(256,256))
	sky.set_shader_parameter("noise_map",grain)
	soil.set_shader_parameter("grain",grain)
	soil.set_shader_parameter("meadow",preload("res://assets/field/meadow.png"))
	soil.set_shader_parameter("pad_edges",ImageTexture.create_from_image(scenery.surface.pad_edges))
	var pans := ImageTexture.create_from_image(scenery.surface.pans)
	var exposure := ImageTexture.create_from_image(Surface.exposure)
	for material in [soil,sky]:
		material.set_shader_parameter("pans",pans)
		material.set_shader_parameter("biomes",Surface.HABITAT)
		material.set_shader_parameter("exposure",exposure)
	add_child(ambience)
	weather.mouse_filter = Control.MOUSE_FILTER_IGNORE
	weather.size = Vector2(63000,30240)
	weather.material = sky
	weather.z_index = 45
	add_child(weather)
	day_layer.size = weather.size
	add_child(day_layer)
	var bed := ShaderMaterial.new()
	bed.shader = preload("res://view/battle/field_rails.gdshader")
	bed.set_shader_parameter("ballast_tex",preload("res://assets/terrain/ground_ballast.png"))
	bed.set_shader_parameter("layer",1)
	bed.set_shader_parameter("coast",true)
	var finish:=preload("res://view/battle/rail_verge.gd").new(sim,scenery.surface)
	var steel := bed.duplicate()
	steel.set_shader_parameter("layer",2)
	for e in sim.graph.edges.values():
		rail_sets[e.id] = _rail(e.pts,bed,steel)
		finish.mount(rail_sets[e.id],e,sim.graph)
		if sim.graph.nodes[e.from].type in ["end","buffer"]:
			stops[e.from] = e.pts[0].angle_to_point(e.pts[1])
		if sim.graph.nodes[e.to].type in ["end","buffer"]:
			stops[e.to] = e.pts[-1].angle_to_point(e.pts[-2])
	for id: String in sim.depots:
		var depot: Dictionary = sim.depots[id]
		Siding.mount(rail_sets[depot.edge],id,depot)
	preload("res://view/battle/home_points.gd").lay(self,sim.graph.yard,finish,bed,steel)
	# E's inspection siding is worked by station staff, outside player routing.
	var station: Vector2 = sim.graph.nodes.E.pos
	var branch := PackedVector2Array()
	for i in 41:
		var t := i/40.0
		branch.append(station+Vector2(-1240+635*t,-105*smoothstep(0,1,t)))
	branch.append(station+ESCORT_END)
	_rail(branch,bed,steel)


func _rail(pts: PackedVector2Array, bed: Material, steel: Material) -> Line2D:
	var line := Line2D.new()
	line.width = 48
	line.points = pts
	line.texture = preload("res://assets/field/earth.png")
	line.texture_mode = Line2D.LINE_TEXTURE_TILE
	line.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	line.material = bed
	line.z_index = -5
	add_child(line)
	var top := line.duplicate() as Line2D
	top.material = steel
	top.z_index = 1
	line.add_child(top)
	return line


func _exit_tree() -> void:
	_ground.close()


func update_view(camera: Camera2D) -> void:
	var size := get_viewport_rect().size/camera.zoom
	visible_rect = Rect2(camera.position-size*0.5,size).grow(550)
	scenery.watch(visible_rect)
	pennants.watch(camera)
	var keep := visible_rect.grow(900)
	var approach := keep.grow(850)
	var upcoming: Array[Vector2i] = []
	for x in 5:
		for y in 3:
			var key := Vector2i(x,y)
			var origin := Vector2(key)*TILE
			if Rect2(origin,TILE).intersects(keep):
				if not tiles.has(key):
					var land := Sprite2D.new()
					land.texture = _ground.take(key)
					land.material = soil
					land.centered = false
					land.position = origin
					land.scale = TILE/land.texture.get_size()
					land.z_index = -25
					add_child(land)
					tiles[key] = land
			elif Rect2(origin,TILE).intersects(approach):
				if not tiles.has(key):
					upcoming.append(key)
			elif tiles.has(key):
				tiles[key].queue_free()
				tiles.erase(key)
	_ground.anticipate(upcoming)
	for key: String in rail_sets:
		if key.ends_with("!"):
			if rail_sets[key].visible != s.dispatch.seen.has(key):
				rail_sets[key].visible = s.dispatch.seen.has(key)
				scenery.queue_redraw()
	_weather(s.player.find_loco().pos,s.sim_time)
	queue_redraw()


func _weather(p: Vector2,t: float) -> void:
	var state := Surface.conditions(t)
	_day_cloud = clampf(float(state.w),0.0,1.0)
	_day_cloud_ready = true
	var offset := Surface.drift(t)
	var damp := maxf(state.x,maxf(Surface.conditions(t-14).x*.75,Surface.conditions(t-27).x*.42))
	local_weather = scenery.surface.weather_at(p,t)
	climate = "潮雾" if local_weather.y>.17 else ("盐尘" if local_weather.z>.25 else ("港区阵雨" if local_weather.x>.18 else "晴间云"))
	scenery.surface.wind = Vector2(28+8*sin(.025*t),-7+3*sin(.02*t))
	soil.set_shader_parameter("drift",offset)
	soil.set_shader_parameter("wetness",damp)
	scenery.brushes[preload("res://view/battle/grand_landscape.gd").APRON].set_shader_parameter("wetness",damp)
	sky.set_shader_parameter("drift",offset)
	sky.set_shader_parameter("weather",state)
	sky.set_shader_parameter("clock",t)
	_refresh_day_views(float(state.w))


func set_reduced(enabled: bool) -> void:
	_legacy_reduced = enabled
	_apply_effect_policy_view()


func bind_effect_policy(policy) -> void:
	if _effect_policy == policy:
		_apply_effect_policy_view()
		return
	if _effect_policy != null and _effect_policy.changed.is_connected(_on_effect_policy_changed):
		_effect_policy.changed.disconnect(_on_effect_policy_changed)
	_effect_policy = policy
	if policy != null and not policy.changed.is_connected(_on_effect_policy_changed):
		policy.changed.connect(_on_effect_policy_changed)
	_apply_effect_policy_view()


func _on_effect_policy_changed() -> void:
	_apply_effect_policy_view()


func _allows(feature: String) -> bool:
	return _effect_policy == null or _effect_policy.allows(feature)


func _apply_effect_policy_view() -> void:
	if weather == null:
		return
	weather.visible = true
	var reduced: bool = _legacy_reduced or not _allows("materials")
	soil.set_shader_parameter("reduced", reduced)
	sky.set_shader_parameter("reduced", reduced)
	_refresh_day_views()
	queue_redraw()


func _safe_day_hour() -> float:
	if s != null and is_instance_valid(s) and s.has_method("day_hour"):
		var current: float = float(s.day_hour())
		if is_finite(current):
			return fposmod(current,24.0)
	return 12.0


func _refresh_day_views(cloud: float = -1.0) -> void:
	var hour: float = _safe_day_hour()
	var cover: float = _day_cloud
	if cloud >= 0.0:
		cover = clampf(cloud,0.0,1.0)
	elif not _day_cloud_ready:
		var t := 0.0
		if s != null and is_instance_valid(s):
			t = float(s.sim_time)
		if not is_finite(t) or t < 0.0:
			t = 0.0
		cover = clampf(float(Surface.conditions(t).w),0.0,1.0)
	var enabled: bool = _effect_policy != null and _effect_policy.master and _effect_policy.daylight
	if _effect_policy != null:
		_effect_policy.solar_cover = cover
	var cast := preload("res://view/battle/light_geometry.gd").sun(hour,_effect_policy)
	if cast != scenery.bridge_sun or _allows("materials") != scenery.bridge_materials:
		scenery.bridge_sun = cast
		scenery.bridge_materials = _allows("materials")
		for span in scenery.bridge_spans:
			span.set_sun(cast,scenery.bridge_materials)
	if cast!=scenery.sun:
		scenery.sun=cast
		scenery.queue_redraw()
		queue_redraw()
	day_layer.apply(hour,true,cover,enabled,_allows("lights"))
	var color_state: Dictionary = DayColors.sample(hour,true,cover)
	var sun: float = float(color_state.get("sun",0.0)) if enabled else 0.0
	var night: float = float(color_state.get("night",0.0)) if enabled else 0.0
	var lighting_enabled: bool = enabled and not is_equal_approx(hour,12.0)
	var sky_dir := preload("res://view/battle/light_geometry.gd").axis(hour)
	soil.set_shader_parameter("day_axis",sky_dir)
	for material in [soil,sky]:
		material.set_shader_parameter("day_enabled", lighting_enabled)
		material.set_shader_parameter("day_sun", sun)
		material.set_shader_parameter("day_night", night)
		material.set_shader_parameter("day_hour", hour)
		material.set_shader_parameter("day_cloud", cover)


func soundscape(sound,active: bool) -> void:
	ambience.update(s,scenery.surface,local_weather,sound,active and not sound.muted)


func switch_hit(pos: Vector2) -> bool:
	if s.can_take_nine():
		var nine: Vector2 = s.graph.nodes["09"].pos
		return pos.distance_to(nine)<90 or _sign_box(nine+Vector2(0,-110),_nine_text()).has_point(pos)
	if s.facing.is_empty() or s.facing_distance>2600.0: return false
	var p: Vector2 = s.graph.nodes[s.facing].pos
	return pos.distance_to(p)<85 or Rect2(p+Vector2(-140,-141),Vector2(280,62)).has_point(pos)



func _nine_text() -> String:
	return "Q   恢复正线" if s.shunting_nine() else "Q   停车并开通 09 倒车线"


func _sign_box(p: Vector2, txt: String) -> Rect2:
	var width := Kit.font(true).get_string_size(txt,HORIZONTAL_ALIGNMENT_LEFT,-1,24).x+38
	return Rect2(p-Vector2(width*0.5,22),Vector2(width,44))


func _sign(p: Vector2, txt: String, col: Color) -> void:
	var r := _sign_box(p,txt)
	if yard_overlay.has_area() and yard_overlay.grow(4).intersects(get_global_transform_with_canvas()*r): return
	pennants.station_plates.append([r,txt,col])


func _draw() -> void:
	pennants.station_plates.clear()
	if yard_overlay.has_area():
		var stop:Dictionary=s.graph.sample_raw_edge("F-p",s.YARD_CLEAR)
		var across:=Vector2.from_angle(stop.angle).orthogonal()
		for side in [-1,1]:
			var mark:Vector2=stop.pos+side*across*53
			var tip:Vector2=mark+side*across*45
			draw_line(mark,tip,PANEL,15,true)
			draw_line(mark,tip,AMBER,8,true)
			draw_circle(tip,10,PANEL)
			draw_circle(tip,6,AMBER)
	for id: String in s.depots:
		var cache: Dictionary = s.depots[id]
		if not s.dispatch.seen.has(cache.edge): continue
		var q: Vector2 = cache.pose.pos
		if not visible_rect.has_point(q): continue
		var side := Vector2.from_angle(cache.pose.angle).orthogonal()
		var base := q+side*162
		var taken: bool = s.collected_bonuses.has(id)
		draw_set_transform(base,cache.pose.angle)
		draw_texture_rect(CACHE,Rect2(-102,-76,204,153),false,Color("#898580") if taken else Color.WHITE)
		draw_set_transform(Vector2.ZERO)
		draw_arc(q,45,0,TAU,40,PANEL,10,true)
		draw_arc(q,45,0,TAU,40,GOOD if taken else AMBER,4,true)
		_sign(q-side*104,id+("  已领" if taken else ("  抢修补给" if cache.kind=="repair" else "  军需补贴")),GOOD if taken else AMBER)
	for id: String in s.graph.nodes:
		var n: Dictionary = s.graph.nodes[id]
		var p: Vector2 = n.pos
		if not visible_rect.has_point(p):
			continue
		if id == "C":
			var rig := Rect2(p-Vector2(388,388),Vector2(776,776))
			# Restrict long casts to the raised steelwork, not the baked apron.
			if scenery.sun.z>0:
				var projected := Vector2(scenery.sun.x,scenery.sun.y)
				for x in [119,332]:
					var clip := Rect2(x,106,61,300)
					var start := rig.position+clip.position*(776./512.)
					for i in range(1,6):
						var sh := Rect2(start+projected*(4.*i),clip.size*(776./512.))
						draw_texture_rect_region(CRANE,sh,clip,Color(.06,.08,.12,scenery.sun.z*(.12-.010*i)))
			draw_texture_rect(CRANE,rig,false)
		if n.type=="junction":
			if id.is_valid_int() and not s.dispatch.seen.has(id+"-"+id+"!"): continue
			Signals.draw_switch(self,s,id,0.0,blades)
			var edge: Dictionary = s.graph.edges[n.branches[n.switch_index]]
			var dir := 1 if edge.from==id else -1
			var pts := PackedVector2Array()
			for k in 17:
				pts.append(s.graph.sample_directed(edge.id,k*15,dir).pos)
			draw_polyline(pts,Color("#131d2380"),6.5,true)
			draw_polyline(pts,Color(AMBER if n.locked_by!="" else GOOD,.88),3.1,true)
			if id=="09" and s.can_take_nine():
				_sign(p+Vector2(0,-110),_nine_text(),AMBER)
				continue
			if s.facing==id and s.facing_distance<=2600:
				var from_name := (String(n.label)+"  ·  ") if s.bundle.level.names.has(id) else ""
				_sign(p+Vector2(0,-110),from_name+"当前  →  "+s.direction_name(n),AMBER)
				continue
		if id=="E": Terminal.stop(self,p+ESCORT_END,PI)
		if stops.has(id):
			if id.ends_with("!") and not s.dispatch.seen.has(id.left(2)+"-"+id): continue
			Terminal.stop(self,p,stops[id])
		if not s.bundle.level.names.has(id): continue
		var service: bool = id in ["B","C","D","E"]
		var active: bool = id==s.approach and not s.done(id)
		var tint := GOOD if s.done(id) else (AMBER if active else Color("#fff0c9"))
		if service and active:
			var berth: Dictionary = s.station_alignment()
			var center: Vector2 = berth.get("center",p)
			var radius := float(berth.get("tolerance",156.0))
			if berth.get("ready",false): tint = GOOD
			for dx in [-1,1]:
				for dy in [-1,1]:
					var arm := Vector2(dx*radius,dy*59)
					var bracket := PackedVector2Array([center+arm-Vector2(dx*52,0),center+arm,center+arm+Vector2(0,dy*18)])
					draw_polyline(bracket,PANEL,7,true)
					draw_polyline(bracket,tint,3.4,true)
		var offset := Vector2(0,-177 if service else -100)
		if id=="C": offset = Vector2(-335,-170)
		if id in ["B","D"] and s.dispatch.get("operations",false): offset.x = s.BERTHS[id].offset
		if id=="M": offset = Vector2(205,-106)
		if id=="24": offset.y = 105
		if id=="yard" or id=="F": offset.y = 140
		_sign(p+offset,("%s  ·  " % id if id.length()==1 else "")+n.label+("  ✓" if s.done(id) else ""),tint)
