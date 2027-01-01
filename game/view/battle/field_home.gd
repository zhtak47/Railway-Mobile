extends Node2D

const KIT := preload("res://view/battle/field_kit.gd")
const Sites := preload("res://view/battle/field_sites.gd")
const FLOODLIGHTS := [[98,223],[530,232],[744,194],[1148,235],[1384,296],
		[67,488],[850,549],[103,650],[696,651],[1063,767],[1383,644]]
const PLATFORM_LIGHTS := [[449,358],[519,360],[589,362],[659,364],[729,366],[799,368],[869,370],[939,372]]
const WINDOWS := [[153,386],[252,386],[837,202],[997,202],[1280,208],[1121,751],[1280,751]]
const CAMP := Rect2(-160,0,1600,864)
var _ctrl: Node2D
var _life := preload("res://view/battle/field_home_life.gd").new()
var _freight := preload("res://view/battle/field_home_freight.gd").new()
var _moving := Node2D.new()
var _lorry := Node2D.new()
var _road := Curve2D.new()
var _tick := -1
var _sun := Sites.Lighting.ORIGINAL
var _backdrop := SubViewport.new()
var _art := YardArt.new()
var stock := Node2D.new()


func setup(ctrl: Node2D, land: Node2D) -> void:
	_ctrl = ctrl
	z_index = 12
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	for site: Dictionary in land.level.landmarks:
		if site.id == "home":
			position = Vector2(site.pos[0],site.pos[1])-Vector2(704,450)
			break
	# One road around the buffer stops links both covered truck bays to the west gate.
	_road.add_point(Vector2(1280,157))
	_road.add_point(Vector2(1280,139),Vector2.ZERO,Vector2.UP*45)
	_road.add_point(Vector2(1198,57),Vector2.RIGHT*45)
	_road.add_point(Vector2(98,57),Vector2.ZERO,Vector2.LEFT*52)
	_road.add_point(Vector2(4,151),Vector2.UP*52)
	_road.add_point(Vector2(4,733),Vector2.ZERO,Vector2.DOWN*44)
	_road.add_point(Vector2(84,813),Vector2.LEFT*44)
	_road.add_point(Vector2(1198,813),Vector2.ZERO,Vector2.RIGHT*45)
	_road.add_point(Vector2(1280,731),Vector2.DOWN*45)
	_road.add_point(Vector2(1280,706))
	_strip(land,_road.get_baked_points(),88,land.ROAD)
	_strip(land,[Vector2(-193,360),Vector2(125,360)],93,land.ROAD)
	for end in [Vector2(122,235),Vector2(152,525),Vector2(137,668)]:
		_strip(land,[Vector2(4,end.y),end],54,land.RUTS)
	_strip(land,[Vector2(105,235),Vector2(500,235)],35,land.PLATFORM)
	_strip(land,[Vector2(131,527),Vector2(859,527)],68,land.PLATFORM)
	_strip(land,[Vector2(905,229),Vector2(1135,229)],42,land.PLATFORM)
	_strip(land,[Vector2(108,669),Vector2(702,669)],57,land.PLATFORM)
	# Keep roads, trucks, staff and loading equipment on their original layers.
	_backdrop.disable_3d = true
	_backdrop.size = Vector2i(1728,960)
	_backdrop.transparent_bg = true
	_backdrop.render_target_update_mode = SubViewport.UPDATE_ONCE
	_art.position = Vector2(192,48)
	_art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_backdrop)
	_backdrop.add_child(_art)
	var painted := Sprite2D.new()
	painted.centered = false
	painted.texture = _backdrop.get_texture()
	painted.position = -_art.position
	painted.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var blend := CanvasItemMaterial.new()
	blend.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	painted.material = blend
	add_child(painted)
	_lorry.z_index = -1
	stock.z_index = 14
	_freight.z_index = 16
	for node in [_lorry,stock,_moving,_life,_freight]:
		add_child(node)
	stock.draw.connect(_parked)
	_lorry.draw.connect(_drive)
	_moving.draw.connect(_work)


func _strip(land: Node2D,pts: PackedVector2Array,w: float,style: int) -> void:
	var strip := Line2D.new()
	strip.z_index = -2
	strip.points = pts
	strip.width = w
	strip.texture = land.earth
	strip.material = land.brushes[style]
	strip.texture_mode = Line2D.LINE_TEXTURE_STRETCH
	add_child(strip)


func _process(_dt: float) -> void:
	if _ctrl.in_garage or not CAMP.intersects(get_global_transform_with_canvas().affine_inverse()*get_viewport_rect()):
		return
	var tick := floori(_ctrl.sim.sim_time*30.0)
	var cast := Sites.Lighting.sun(_ctrl.sim.day_hour(),_ctrl.effect_policy)
	if cast != _sun:
		_sun = cast
		_freight.sun = cast
		_life.solar_cast = cast
		stock.queue_redraw()
		if _art._sun.distance_to(cast) > 0.06 or (_art._sun.z < 0.) != (cast.z < 0.):
			_art._sun = cast
			_art.queue_redraw()
			_backdrop.render_target_update_mode = SubViewport.UPDATE_ONCE
	elif tick == _tick:
		return
	_tick = tick
	_life.clock = tick/30.0
	_freight.clock = 33.0-absf(fmod(_life.clock,66.0)-33.0)
	_life.freight_time = _freight.clock
	var player: SimConsist = _ctrl.sim.player
	var loco := player.find_loco()
	var distance := to_local(loco.pos).distance_to(Vector2(750,450)) if not loco.is_empty() else INF
	_life.departure = smoothstep(0,8,absf(player.speed_kmh))*(1.0-smoothstep(320,770,distance))
	_life.queue_redraw()
	_freight.queue_redraw()
	_moving.queue_redraw()
	_lorry.queue_redraw()


func _stock(c: Node2D,uid: String,p: Vector2) -> void:
	var atlas: SpriteAtlasCache = _ctrl.atlas
	var entry := atlas.unit_sheet(uid)
	var region := atlas.get_region_rect(uid,0.0)
	var rect := Rect2(p-region.size/2,region.size)
	if _sun.z<0.:
		c.draw_texture_rect_region(entry.shadow,rect,region,Color("#d6cfbb"))
	else:
		c.draw_texture_rect_region(entry.body,rect.grow(1.6),region,Color("#19171985"))
		if _sun.z>0.:
			var shift := Vector2(_sun.x,_sun.y)
			for h in [3.,6.,9.]:
				c.draw_texture_rect_region(entry.body,Rect2(rect.position+shift*h,region.size),region,Color(.05,.08,.11,.21*_sun.z))
	c.draw_texture_rect_region(entry.body,rect,region,Color("#d6cfbb"))


func _parked() -> void:
	_stock(stock,"wagon_repair",Vector2(243,181))
	_stock(stock,"wagon_1slot",Vector2(347,181))
	_stock(stock,"wagon_1slot",Vector2(442,735))
	_stock(stock,"wagon_1slot",Vector2(536,735))
	for p in [Vector2(347,181),Vector2(442,735),Vector2(536,735)]:
		stock.draw_rect(Rect2(p-Vector2(42,16),Vector2(84,32)),Color("#312c25"))
		for i in 16:
			stock.draw_rect(Rect2(p+Vector2(-40+5*i,-14),Vector2(4.5,28)),Color("#98846a").darkened((7*i)%13*0.015))
		if p.x != 536:
			for x in [-19,19]:
				Sites.paint(stock,"ties" if p.y<200 else "crates",p+Vector2(x,0),37,Color.WHITE,0.,_sun)


func _drive() -> void:
	# The vehicle changes ends under cover, out of sight.
	var phase := fmod(_life.clock+18.0,88.0)/44.0
	var distance := (1.0-absf(phase-1.0))*_road.get_baked_length()
	var pose := _road.sample_baked_with_rotation(distance)
	Sites.paint(_lorry,"van" if phase<1.0 else "truck",pose.origin,76,Color.WHITE,
			pose.get_rotation() + (0.0 if phase<1.0 else PI),_sun)


func _work() -> void:
	var t := _life.clock
	Sites.paint(_moving,"lift",Vector2(968+62*sin(t*0.63),531),48,Color.WHITE,0.,_sun)
	for i in 9:
		var age := fmod(t+0.22*i,1.98)
		var p := Vector2(802,106)+Vector2(-28*age,-6*age+3*sin(t*2-age*2))
		_moving.draw_circle(p,4+8*age,Color(.80,.78,.72,.11*(1-age/1.98)),true,-1,true)
	Sites.Lighting.flag(_moving, Vector2(729,342), _sun, t, Color("#436682"), Sites.Lighting.Flag.DIAMOND)


class YardArt:
	extends Node2D
	var _sun := Sites.Lighting.ORIGINAL

	func _fence(a: Vector2,b: Vector2) -> void:
		var cast := Vector2(6,8) if _sun.z<0. else Vector2(_sun.x,_sun.y)*7.
		var light := 1. if _sun.z<0. else _sun.z
		draw_line(a+cast,b+cast,Color("#18191056")*Color(1,1,1,light),4,true)
		draw_line(a,b,Color("#25251f"),4,true)
		draw_line(a-Vector2.ONE,b-Vector2.ONE,Color("#aea58c"),1.5,true)
		for i in range(0,int(a.distance_to(b))+1,22):
			var p := a+i*a.direction_to(b)
			draw_line(p,p+cast,Color("#201e1980")*Color(1,1,1,light),3,true)
			draw_rect(Rect2(p-Vector2(3.5,3.5),Vector2(7,7)),Color("#262622"))
			draw_rect(Rect2(p-Vector2(2.5,2.5),Vector2(4,4)),Color("#aaa78e"))


	func _stencil(x: int,y: int,code: String) -> void:
		var r := Rect2(x,y,84,35)
		draw_rect(r,Color("#4643303d"))
		draw_rect(r,Color("#e4d4a678"),false,2)
		draw_string(KIT.font(true),Vector2(x+6,y+27),code,HORIZONTAL_ALIGNMENT_LEFT,-1,25,Color("#fff1c3af"))
		for i in 6:
			var p := Vector2(x+68,y+4+5*i)
			draw_line(p,p+Vector2(12,-3),Color("#e6b56699"),2,true)
		for i in 19:
			var p := Vector2(x+(i*23)%81,y+(i*13+x)%35)
			draw_line(p,p+Vector2(5,-0.7),Color("#4c463c83"),1.5,true)


	func _draw() -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = 3782
		for i in 210:
			var p := Vector2(rng.randf_range(50,1290),rng.randf_range(109,780))
			draw_set_transform(p,rng.randf_range(-0.34,0.34),Vector2(1,0.34))
			draw_circle(Vector2.ZERO,rng.randf_range(5,32),Color("#271e1617"),true,-1,true)
		draw_set_transform(Vector2.ZERO)
		for seg in [[-54,18,-54,318],[-54,404,-54,855],[-54,18,1400,18],[1400,18,1400,318],
				[-54,855,1400,855],[1400,855,1400,625],[36,264,36,323],[36,398,36,478]]:
			_fence(Vector2(seg[0],seg[1]),Vector2(seg[2],seg[3]))
		for y in [323,397]:
			draw_rect(Rect2(-65,y-5,20,10),Color("#282620"))
			for j in 3:
				draw_line(Vector2(-65+6*j,y+4),Vector2(-61+6*j,y-4),Color("#ecb663"),3,true)
		# The only road entrances are on the west side of the sidings.
		for x in [181,817]:
			for i in 7:
				draw_line(Vector2(x+4*i,504),Vector2(x+4*i,549),Color("#dbca8f75"),2)
		for x in [152,384,610,824]:
			for y in [495,559]:
				draw_rect(Rect2(x-6,y-2,12,4),Color("#453e32"))
		for x in [873,1046,1172]:
			draw_line(Vector2(x,499),Vector2(x,562),Color("#dac79372"),2)
		for y in [499,562]:
			draw_dashed_line(Vector2(873,y),Vector2(1172,y),Color("#d1be87a0"),1.8,9)
		_stencil(550,325,"M-1")
		_stencil(669,104,"W-2")
		_stencil(1235,286,"C-3")
		_shops()
		_lamps()


	func _shops() -> void:
		for x in [422,953]:
			for j in 6:
				draw_rect(Rect2(x+j*4,354 if x==422 else 379,3,26),Color("#b0a78b"))
		for bay in [Vector2(105,360),Vector2(1267,93),Vector2(1271,759)]:
			draw_set_transform(bay,PI*0.5 if bay.x<200 else 0.0)
			for side in [-1,1]:
				draw_rect(Rect2(side*29-6,-4,12,8),Color("#342d25"))
				for j in 2:
					draw_line(Vector2(side*29-5+6*j,3),Vector2(side*29-1+6*j,-3),Color("#dcb05d"),2.6,true)
		draw_set_transform(Vector2.ZERO)
		# Steam and water service at the workshop end. Keep the curved throats unobstructed.
		for path in [[[540,125],[591,125],[591,152]],[[584,148],[662,148],[662,101]]]:
			var pts := PackedVector2Array()
			for p in path:
				pts.append(Vector2(p[0],p[1]))
			draw_polyline(pts,Color("#201c18c8"),6,true)
			draw_polyline(pts,Color("#9e8c76"),2,true)
			draw_circle(pts[1],4,Color("#473b2d"))
			draw_circle(pts[1],2,Color("#b5a087"))
		for item in [["cabin",-95,305,58],["hut",150,117,85],["hut",236,117,85],["ties",324,119,53],["ties",383,119,53],
				["coal",457,116,68],["boiler",541,117,81],["cistern",622,127,80],
				["factory",837,148,153],["shed",997,149,163],["block",1130,147,102],["hut",1280,151,189],
				["crates",162,235,42],["ties",208,235,40],["crates",375,235,42],["crates",419,235,42],
				["roof",153,358,100],["roof",252,358,100],["station",368,359,93],
				["cabin",127,524,83],["crates",1082,530,52],["ties",1140,530,56],
				["wharf",173,669,77],["ties",240,669,54],["crates",290,669,42],["crates",661,669,47],
				["tent",912,746,67],["medic",991,733,90],["shed",1121,704,154],["hut",1280,705,166]]:
			Sites.paint(self,item[0],Vector2(item[1],item[2]),item[3],Color.WHITE,0.,_sun)
		# Covered bays open onto the back road. White lines mark the truck stands.
		for x in [1188,1240,1292,1344]:
			draw_line(Vector2(x,217),Vector2(x,281),Color("#d9cfaa85"),2)
		for i in 3:
			Sites.paint(self,"van" if i==0 else "truck",Vector2(1214+i*52,249),65,Color.WHITE,PI/2,_sun)
		for y in [488,561]:
			for i in 6:
				draw_line(Vector2(102+i*7,y+4),Vector2(106+i*7,y-4),Color("#d7b461b0"),3,true)
		for x in [912,991]:
			for j in 4:
				draw_rect(Rect2(x-12,775+j*3,24,3),Color("#96705094"))


	func _lamps() -> void:
		for light in PLATFORM_LIGHTS:
			draw_rect(Rect2(light[0]-3,light[1]-2,6,6),Color("#342b20"))
			draw_rect(Rect2(light[0]-2,light[1]-2,4,4),Color("#dba658"))
		for window in WINDOWS:
			var p := Vector2(window[0],window[1])
			draw_rect(Rect2(p-Vector2(17,3),Vector2(34,6)),Color("#435e70"))
			for dx in [-8,0,8]:
				draw_rect(Rect2(p+Vector2(dx-3,-1.5),Vector2(6,3)),Color("#eddfbfb6"))
		for a in FLOODLIGHTS:
			var p := Vector2(a[0],a[1])
			Sites.Lighting.pole(self,p,Vector2(29,42),Color("#15190e70"),3,_sun)
			if _sun.z<0.:
				draw_line(p+Vector2(21,42),p+Vector2(37,42),Color("#15190e70"),5,true)
			draw_circle(p,6,Color("#322e24"))
			for i in [-1,0,1]:
				draw_rect(Rect2(p+Vector2(7*i-3,-4),Vector2(6,9)),Color("#24261f"))
				draw_rect(Rect2(p+Vector2(7*i-2,-3),Vector2(4,5)),Color("#d3ceb0"))


