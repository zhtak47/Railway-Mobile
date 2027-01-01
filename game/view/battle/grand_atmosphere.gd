extends Node2D

const Sites := preload("res://view/battle/field_sites.gd")
const Weather := preload("res://sim/mission/route_weather.gd")
const SHADOW := Color("#120f146e")
const BLACK := Color("#1a2327")
const STEEL := Color("#657173")
const PALE := Color("#d6d1b6")
const RED := Color("#a6402a")
const COPPER := Color("#c99c53")

var _ctrl: Node2D
var _level: Dictionary
var _vents: Dictionary
var _clock := 0.0
var _weather := Vector4.ZERO
var _sky := ShaderMaterial.new()
var _mist := ShaderMaterial.new()
var _mist_rect: ColorRect
var _water := Node2D.new()
var _soft := GradientTexture2D.new()
var _sky_rect: ColorRect
var _effect_policy = null
var day_layer := preload("res://view/battle/day_layer.gd").new()
var river_material: ShaderMaterial
const DayColors := preload("res://view/battle/day_colors.gd")


func setup(ctrl: Node2D, vents: Dictionary = {}) -> void:
	_ctrl = ctrl
	_vents = vents
	_level = ctrl.sim.bundle.level
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	z_index = 52
	_water.z_as_relative = false
	_water.z_index = 16
	add_child(_water)
	_water.draw.connect(_draw_water)

	_soft.gradient = Gradient.new()
	_soft.gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0)])
	_soft.fill = GradientTexture2D.FILL_RADIAL
	_soft.fill_from = Vector2(0.5, 0.5)
	_soft.fill_to = Vector2(1, 0.5)
	var noise := FastNoiseLite.new()
	noise.frequency = 0.036
	noise.fractal_octaves = 5
	noise.seed = 7324
	_sky.shader = preload("res://view/battle/grand_atmosphere.gdshader")
	_sky.set_shader_parameter("noise_map", ImageTexture.create_from_image(noise.get_seamless_image(256, 256)))
	var sky := ColorRect.new()
	sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sky.size = Vector2(_level.map_size[0], _level.map_size[1]+260)
	sky.material = _sky
	sky.z_index = 18
	add_child(sky)
	_sky_rect = sky
	day_layer.size = sky.size
	add_child(day_layer)
	# Two river centre lines sampled in world coordinates. Pack high and low
	# bytes separately to keep sub-tile accuracy with filtered RGBA8 on GL.
	var rivers: Array = _level.terrain.rivers
	if rivers.size() == 2:
		var path := Image.create(1,257,false,Image.FORMAT_RGBA8)
		for i in 257:
			var y := sky.size.y * i/256.0
			var banks := Color()
			for j in 2:
				var x := clampf(river_at(rivers[j].points,y).x/sky.size.x,0.0,1.0)*255.0
				banks[j*2] = floorf(x)/255.0
				banks[j*2+1] = x-floorf(x)
			path.set_pixel(0,i,banks)
		var cloud:Image = _sky.get_shader_parameter("noise_map").get_image()
		cloud.generate_mipmaps()
		_mist.shader = preload("res://view/battle/river_mist.gdshader")
		_mist.set_shader_parameter("cloud",ImageTexture.create_from_image(cloud))
		_mist.set_shader_parameter("river_x",ImageTexture.create_from_image(path))
		_mist.set_shader_parameter("river_scale",Vector4(sky.size.x,sky.size.y,rivers[0].width*0.5,rivers[1].width*0.5))
		_mist_rect = ColorRect.new()
		_mist_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_mist_rect.z_as_relative = false
		_mist_rect.z_index = 17
		_mist_rect.size = sky.size
		_mist_rect.material = _mist
		add_child(_mist_rect)
	advance(0.0)


func weather_label() -> String:
	if _weather.y >= 0.53:
		return "河谷雨雾" if _weather.x >= 0.5 else "河谷浓雾"
	if _weather.x >= 0.75:
		return "雷阵雨"
	if _weather.x >= 0.28:
		return "阵雨"
	if _weather.z >= 0.52:
		return "扬沙"
	if _weather.z >= 0.25:
		return "阵风"
	return "多云" if _weather.w > 0.52 else "晴间云"


func status_label() -> String:
	var sim: SimulationWorld = _ctrl.sim
	var forecast := sim.weather.forecast(sim)
	if not forecast.is_empty():
		return forecast
	if sim.difficulty_index == 0:
		return weather_label()
	var wet := sim.weather.stop_factor(sim) > 1.0
	if sim.player_sight_factor() < 1.0:
		return "湿轨 · 视距85%" if wet else "雾 · 视距85%"
	# A full rain sample has a 1.06 weather factor, but the MU and the
	# conventional consist have different braking curves and build-up times.
	return "湿轨 · 提前制动" if wet else weather_label()


func advance(_dt: float) -> void:
	var sim: SimulationWorld = _ctrl.sim
	_clock = sim.sim_time
	_weather = sim.weather.sample(sim)
	var pulse := fposmod(_clock - Weather.PERIOD, 74.0)
	var flash := 1.0 - smoothstep(0.0, 0.36, minf(absf(pulse - 36.8), absf(pulse - 48.1)))
	var reduced: bool = _legacy_low() or not _allows("materials")
	var enabled: bool = _effect_policy != null and _effect_policy.master and _effect_policy.daylight
	var hour := sim.day_hour()
	if _effect_policy != null:
		_effect_policy.solar_cover = _weather.w
	day_layer.apply(hour,false,_weather.w,enabled,_allows("lights"))
	if _mist_rect != null:
		_mist_rect.visible = _weather.y > 0.001
		if _mist_rect.visible:
			_mist.set_shader_parameter("amount", _weather.y)
			_mist.set_shader_parameter("clock", _clock)
			_mist.set_shader_parameter("reduced", reduced)
			_mist.set_shader_parameter("warmth", DayColors.sample(hour,false,_weather.w).sun if enabled else 0.0)
	if river_material:
		var gleam := Vector3.ZERO
		if day_layer.visible and not reduced:
			var cue := DayColors.sample(hour,false,_weather.w)
			gleam = Vector3(cue.sun,cue.night,-preload("res://view/battle/light_geometry.gd").axis(hour).x)
		river_material.set_shader_parameter("day_glint",gleam)
	_sky.set_shader_parameter("clock", _clock)
	_sky.set_shader_parameter("weather", _weather)
	_sky.set_shader_parameter("reduced", reduced)
	_sky.set_shader_parameter("flash", 0.0 if reduced or not _allows("lights") else 0.23 * flash * _weather.x)
	_water.queue_redraw()
	queue_redraw()


func bind_effect_policy(policy) -> void:
	if _effect_policy == policy:
		if _sky_rect != null:
			advance(0.0)
		return
	if _effect_policy != null and _effect_policy.changed.is_connected(_on_effect_policy_changed):
		_effect_policy.changed.disconnect(_on_effect_policy_changed)
	_effect_policy = policy
	if policy != null and not policy.changed.is_connected(_on_effect_policy_changed):
		policy.changed.connect(_on_effect_policy_changed)
	if _sky_rect != null:
		advance(0.0)


func _on_effect_policy_changed() -> void:
	advance(0.0)


func _legacy_low() -> bool:
	return "battle_fx" in _ctrl and _ctrl.battle_fx != null and _ctrl.battle_fx.low_effects


func _allows(feature: String) -> bool:
	return _effect_policy == null or _effect_policy.allows(feature)


static func river_at(points: Array, y: float) -> Vector2:
	return Weather.river_at(points, y)


func _draw_water() -> void:
	var view := (get_canvas_transform().affine_inverse() * get_viewport_rect()).grow(120)
	var height := float(_level.map_size[1])
	for river: Dictionary in _level.terrain.rivers:
		for i in 6:
			var downstream := 1.0 if i % 2 == 0 else -1.0
			var y := fposmod(_clock * (29 + i) * downstream + i * 647, height + 240) - 120
			var p := river_at(river.points, y) + Vector2(river.width * 0.135 * downstream, 0)
			if not view.has_point(p):
				continue
			var tangent := river_at(river.points, y + 42) - river_at(river.points, y - 42)
			_water.draw_set_transform(p, (tangent * downstream).angle())
			for sign_side in [-1, 1]:
				for j in 6:
					var t := fposmod(_clock * 0.54 + j / 6.0, 1.0)
					var a := Vector2(-25.0 - t * 72, sign_side * (10 + t * 18))
					_water.draw_line(a, a + Vector2(10, sign_side * -3), Color(0.83, 0.92, 0.9, 0.56 * (1 - t)), 2, true)
			_water.draw_set_transform(Vector2.ZERO)
			Sites.paint(_water,"boat",p,87,Color.WHITE,(tangent*downstream).angle())
	_water.draw_set_transform(Vector2.ZERO)


func _draw() -> void:
	if _level.is_empty():
		return
	var view := (get_canvas_transform().affine_inverse() * get_viewport_rect()).grow(355)
	var sim: SimulationWorld = _ctrl.sim
	for site: Dictionary in _level.landmarks:
		var rail := Vector2(site.pos[0], site.pos[1])
		if site.id=="home" or not view.has_point(rail):
			continue
		var visited := bool(sim.fired_triggers.get("landmark_" + site.id, false))
		if site.kind == "crossing":
			_crossing(rail, visited)
			continue
		var at := sim.graph.sample_raw_edge(site.edge_id,site.s)
		var centre: Vector2 = at.pos + Vector2(0,169*site.side).rotated(at.angle)
		if _allows("smoke"):
			for vent: Vector2 in _vents.get(site.id, []):
				if sim.structures.trace(vent,vent)>=0:
					_exhaust(vent)
		draw_set_transform(centre)
		match site.kind:
			"farm", "mill":
				_windmill(centre)
			"factory", "mine", "yard":
				_light(Vector2(8,0),Color("#e8b35d") if visited else Color("#ff7637"))
				draw_line(Vector2(8,2),Vector2(8,29),BLACK,3.5,true)
				draw_line(Vector2(7,2),Vector2(7,29),PALE,1,true)
			"tower", "dock", "airfield":
				_beacon(visited)
			_:
				_flag(visited)
		draw_set_transform(Vector2.ZERO)


func _light(p: Vector2, color: Color) -> void:
	if _allows("lights"):
		if _effect_policy != null:
			var strength:float = _effect_policy.lamp_strength(_ctrl.sim)
			if strength>0.0:
				draw_texture_rect(_soft,Rect2(p-Vector2.ONE*28,Vector2.ONE*56),false,Color(color,.36*strength))
		draw_texture_rect(_soft, Rect2(p - Vector2(13, 13), Vector2(26, 26)), false, Color(color, 0.5))
	draw_circle(p, 3.6, color)
	draw_circle(p - Vector2(0.65, 0.65), 1.5, PALE)


func _flag(visited: bool) -> void:
	var cast := Sites.Lighting.sun(_ctrl.sim.day_hour(), _effect_policy)
	var dye := Color("#398370") if visited else Color("#466886")
	Sites.Lighting.flag(self, Vector2.ZERO, cast, _clock, dye, Sites.Lighting.Flag.STRIPE, _weather)


func _windmill(centre: Vector2) -> void:
	draw_line(Vector2(0, 19), Vector2(40, 37), SHADOW, 25)
	Sites.paint(self,"mast",centre,54)
	draw_set_transform(centre)
	var hub := Vector2.ZERO
	var angle := _clock * 1.1 + 0.20 * sin(_clock * 1.76)
	for i in 6:
		var axis := Vector2.from_angle(angle + i * TAU / 6.0)
		var n := axis.orthogonal()
		draw_line(hub, hub + axis * 37, BLACK, 3, true)
		var vane := PackedVector2Array([hub + axis * 12, hub + axis * 42, hub + axis * 40 + n * 11, hub + axis * 14 + n * 4, hub + axis * 12])
		draw_colored_polygon(vane, PALE if i % 2 == 0 else STEEL)
		draw_polyline(vane, BLACK, 1.6, true)
		draw_line(hub + axis * 39, hub + axis * 38 + n * 9, RED, 4)
	draw_circle(hub, 8, BLACK)
	draw_circle(hub, 5, COPPER)


func _exhaust(p: Vector2) -> void:
	for i in 15:
		var t := fposmod(_clock * 0.23 + p.x*0.04 + i/15.0, 1.0)
		var q := p+Vector2((75+_weather.z*85)*t + t*12*cos(_clock+t*5), -99*t)
		var r := 9.0+t*36
		draw_texture_rect(_soft, Rect2(q-Vector2.ONE*r,Vector2.ONE*r*2), false, Color(0.15,0.155,0.138,0.69*(1-t)))


func _beacon(visited: bool) -> void:
	draw_line(Vector2(0, 14), Vector2(42, 39), SHADOW, 18)
	draw_line(Vector2(0, 18), Vector2(0, -24), BLACK, 27)
	draw_line(Vector2(0, 18), Vector2(0, -24), STEEL, 22)
	draw_line(Vector2(-7, 18), Vector2(-7, -24), PALE, 3)
	var pivot := Vector2(0, -24)
	draw_circle(pivot, 19, BLACK)
	draw_circle(pivot, 16, RED)
	var axis := Vector2.from_angle(_clock * 1.85)
	var glow := Color("#91efc3") if visited else Color("#ffe892")
	var beam := PackedVector2Array([pivot, pivot + axis.rotated(-0.26) * 77, pivot + axis.rotated(0.26) * 77])
	draw_polygon(beam, PackedColorArray([Color(glow, 0.58), Color(glow, 0), Color(glow, 0)]))
	draw_line(pivot - axis * 9, pivot + axis * 12, STEEL, 13, true)
	_light(pivot + axis * 12, glow)


func _crossing(rail: Vector2, visited: bool) -> void:
	var distance := INF
	for car: Dictionary in _ctrl.sim.player.cars:
		distance = minf(distance, rail.distance_to(car.pos))
	var closed := 1.0 - smoothstep(225, 465, distance)
	for lane: int in [-1, 1]:
		var p := rail + Vector2(-29, 60) * lane
		var gate := Vector2.from_angle((1.0 - closed) * PI * 0.5) * lane * 56
		draw_line(p, p + gate, BLACK, 7, true)
		draw_line(p, p + gate, PALE, 4, true)
		for j in range(0, 8, 2):
			draw_line(p + gate * (j / 8.0), p + gate * ((j + 1) / 8.0), RED, 4, true)
		draw_circle(p, 7, BLACK)
		if closed < 0.01:
			_light(p, Color("#7dbc94"))
		elif sin(_clock * 7.7) * lane > 0:
			_light(p, Color("#ff5836"))
		var truck_y := 106.0
		if visited:
			truck_y -= smoothstep(465.0, 945.0, distance) * 430.0
		else:
			truck_y += smoothstep(285.0, 890.0, distance) * 215.0
		Sites.paint(self,"truck" if lane>0 else "van",rail+Vector2(17,truck_y)*lane,68,
			Color.WHITE if lane > 0 else Color("#bebcac"),PI*0.5 if lane < 0 else -PI*0.5)
		draw_set_transform(Vector2.ZERO)
