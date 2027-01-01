extends Node2D
# Plot indices identify the corresponding simulation sites.
const Art := preload("res://view/battle/field_sites.gd")
# Kind, site centre, yard bearing, existing encounter sector.
const GRAND := [
	["post",10522,4258,0.25,2],
	["garage",15348,5430,-0.16,5],
	["store",19032,4430,-0.28,6],
	["post",23124,3523,0.05,7],
	["ruins",22953,6764,-0.21,7],
	["post",23601,8986,0.28,7],
	["store",35188,2887,0.20,8],
	["garage",34716,7288,-0.29,8],
	["post",38797,3405,-0.62,9],
	["ruins",42619,2571,0.19,9],
	["garage",45423,4793,0.39,10],
	["post",49487,4364,-0.45,11],
	["store",52516,3822,0.18,12],
	["post",54829,1534,-0.19,12],
	["garage",57360,4925,0.06,12],
	["field",56458,9196,0.0,12],
	["ruins",63531,1082,0.01,13],
	["store",65252,4530,-0.14,13],
	["post",71776,3728,0.38,14],
	["ruins",71899,6618,-0.36,14],
	["garage",75627,4938,0.0,15],
	["post",79104,4996,0.0,15],
	["store",81404,4248,-0.45,16],
	["post",83915,2032,-0.16,17],
	["post",6881,2406,-0.405,1],
	["store",9144,5113,2.84,2],
	["ruins",4307,9501,0.206,3],
	["garage",10787,8423,-0.341,4],
	["post",11802,3044,0.564,2],
	["store",18876,6841,0.564,6],
	["post",26499,791,-0.02,7],
	["garage",31117,3576,-0.43,7],
	["post",29784,5604,-0.067,7],
	["store",31691,8714,-0.568,7],
	["post",43120,3731,0.658,9],
	["garage",50061,7459,0.244,11],
	["garage",58009,1360,0.06,12],
	["post",64601,411,-0.06,13],
	["store",68474,2427,0.652,13],
	["post",58039,3058,-0.085,12],
	["garage",63019,4373,-0.126,13],
	["post",54925,6859,0.09,12],
	["store",59408,5974,-0.136,12],
	["post",67931,6974,0.347,13],
	["store",53071,9071,0.5,12],
	["post",62882,9796,0.086,13],
	["garage",67458,8750,-0.36,13],
	["post",81251,6702,0.707,15],
	["garage",85004,2495,-0.076,17]
]
const CLASSIC := [
	["post",2592,430,0.03,1], ["ruins",3081,492,-0.27,4],
	["post",4290,452,0.06,5], ["store",4920,660,0.23,6],
	["strip",6465,669,0.0,7], ["garage",6992,596,-0.06,8],
	["post",8200,342,0,9]
]
const SIZE := {"post":Vector2(306,176),"store":Vector2(466,239),"garage":Vector2(444,234),
	"field":Vector2(1034,393),"strip":Vector2(478,167),"ruins":Vector2(372,205)}
const ROWS := {
	"post":[["bunker",-47,-7,104],["net",66,-27,76],["stores",52,38,44],["bags",-91,61,90],["bags",102,51,61],["car",125,-17,48,1.57]],
	"store":[["depot",-99,-37,165],["tanks",135,-28,107],["stores",30,-52,65],["fuel",34,10,43],["van",-125,64,78],["lift",-46,65,45],["wall",-169,-125,97],["wall",161,106,104]],
	"garage":[["garage",-116,-16,157],["roof",81,-51,129],["ties",181,-46,51],["truck",27,35,69,1.57],["truck",71,35,69,1.57],["van",115,35,69,1.57],["car",162,44,49,1.57],["fuel",-183,82,36],["junk",-56,88,62]],
	"field":[["hangar",-376,-61,213],["hangar",-149,-62,198],["tower",324,-89,128],["plane",38,-69,149],["plane",171,-67,119],["tanks",452,-91,96],["truck",442,4,77],["crates",369,5,44],["net",301,9,73]],
	"strip":[["hangar",-148,0,131],["tower",130,-12,114],["plane",-5,-3,114],["fuel",208,23,44]],
	"ruins":[["wreck",-97,0,143],["shell",55,-19,106],["pit",133,35,82],["scrap",1,54,66],["bags",118,-66,88]]
}
const STAFF := {"post":Vector2(15,-35),"store":Vector2(63,39),"garage":Vector2(-10,-59),
	"field":Vector2(237,-136),"strip":Vector2(74,36)}
var plots: Array
var _ctrl: Node2D
var _clock := -1.0
const Crew := preload("res://view/battle/field_crew.gd")
var _active := Crew.new()
var _lit_tiles: Array[Art.Lighting.Patch] = []
var _visible: Array = []
var footprints: Array[Rect2] = []

static func frame(plot: Array) -> Transform2D:
	return Transform2D(plot[3],Vector2(plot[1],plot[2]))


static func plan(land: Node2D) -> void:
	var plots_for_level: Array = GRAND if land.level.get("grand",false) else CLASSIC
	for plot: Array in plots_for_level:
		var tf := frame(plot)
		var size: Vector2 = SIZE[plot[0]]
		var area: Rect2 = tf * Rect2(-size*0.5,size)
		if plot[0]=="field":
			# Keep other props away from the apron wreck and its scatter.
			area.size.y += 123
		land.outpost_areas.append(area)
		land.reserved.append(area.grow(25))
		var half := tf.x*size.x*0.52
		if plot[0] not in ["post","ruins"]:
			land._strip(3,land.APRON,[tf.origin-half,tf.origin+half],size.y+12)
		if plot[0]=="field":
			land._runway(Rect2(tf.origin+Vector2(-552,64),Vector2(1104,113)))
		if plot[0]!="strip":
			var sy := 1.0 if plot[1]%2==0 else -1.0
			var start := Vector2(0,46) if plot[0]=="post" else Vector2(30,65)
			land._strip(4,land.RUTS,[tf*start,tf*(start+Vector2(size.x*0.48*sy,0)),tf*(start+Vector2(size.x*0.70*sy,51)),tf*(start+Vector2(size.x*0.86*sy,106))],43)


func setup(ctrl: Node2D,land: Node2D) -> void:
	_ctrl = ctrl
	z_index = 9
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	plots = GRAND if land.level.get("grand",false) else CLASSIC
	for plot: Array in plots:
		_build_plot(plot)
	_active.draw.connect(_animate)
	add_child(_active)


func _edge(d: Node2D, tf: Transform2D, a: Vector2,b: Vector2) -> void:
	var start := tf*a
	var end := tf*b
	var n := ceili(start.distance_to(end)/24.0)
	var light := _active.solar_cast
	var cast := Vector2(4,6) if light.z<0. else Vector2(light.x,light.y)*5.
	var strength := Color(1,1,1,1. if light.z<0. else light.z)
	d.draw_line(start+cast,end+cast,Color("#201c1b67")*strength,2,true)
	d.draw_line(start,end,Color("#25211a"),2.7,true)
	d.draw_line(start-Vector2(0,1),end-Vector2(0,1),Color("#938e7a"),1,true)
	for j in n+1:
		var q := start.lerp(end,float(j)/n)
		d.draw_line(q,q+cast,Color("#211e1672")*strength,3,true)
		d.draw_circle(q,2.9,Color("#1a1b19"))
		d.draw_circle(q-Vector2(0.5,0.5),1.85,Color("#aaa288"))


func _ground(d: Node2D, tf: Transform2D,kind: String) -> void:
	var half: Vector2 = SIZE[kind]*0.5
	var seed_angle := tf.origin.x*2.1
	if kind=="ruins":
		Art.paint(d,"ash",tf.origin,254,Color("#ded5c5ca"),seed_angle)
		Art.paint(d,"brick",tf*Vector2(-35,62),117,Color("#c7bbadce"))
		Art.paint(d,"deadwood",tf*Vector2(-168,-42),117,Color("#d1ccbbda"),seed_angle)
		return
	if kind=="post":
		Art.paint(d,"mud",tf*Vector2(-27,0),198,Color("#baaf97a5"),seed_angle)
		Art.paint(d,"gouge",tf*Vector2(98,4),145,Color("#ded4c2b5"),seed_angle*0.5)
		return
	for side in [1,-1]:
		var spot := tf*Vector2(half.x*side*0.84,-half.y*0.65)
		Art.paint(d,"cracks" if side>0 else "mud",spot,161,Color("#d4d1c2a5"),seed_angle)
		Art.paint(d,"spill" if side>0 else "cracks",tf*Vector2(side*half.x*0.63,half.y*0.35),122,Color("#cdc4abb5"),seed_angle)
	var y := -half.y-4
	if kind!="strip":
		_edge(d,tf,Vector2(-half.x,y),Vector2(-half.x*0.36,y))
		_edge(d,tf,Vector2(-half.x*0.19,y),Vector2(half.x,y))
		for side in [1,-1]:
			_edge(d,tf,Vector2(half.x*side,y),Vector2(half.x*side,y*0.06))
		Art.paint(d,"barrier",tf*Vector2(-half.x*0.27,y),half.x*0.16,Color.WHITE,tf.get_rotation())
		for i in range(5):
			var a := tf*Vector2(-half.x*0.33+7*i,y+16)
			d.draw_line(a,a+tf.y*12,Color("#e7cf9187"),2,true)
	if kind=="field":
		Art.paint(d,"crash",tf*Vector2(-383,236),156,Color("#d8d0c1e6"),0.1)
		Art.paint(d,"ash",tf*Vector2(415,168),104,Color("#a49c8692"),1.2)


func _build_plot(plot: Array) -> void:
	var tf := frame(plot)
	var kind: String = plot[0]
	var pieces := []
	if kind=="post" and plot[1]%2==0:
		tf = tf.rotated_local(PI)
	for piece: Array in ROWS[kind]:
		var key: String = piece[0]
		if key=="roof" and plot[1] in [45423,75627]:
			key="wreck"
		if key=="tanks" and plot[1]==52516:
			key="tents"
		if key=="bunker" and plot[1]%3==0:
			key="hide"
		var angle := tf.get_rotation() + (float(piece[4]) if piece.size()>4 else 0.0)
		var p := tf*Vector2(piece[1],piece[2])
		var src: Rect2 = Art.CUTS[key][1]
		var size: Vector2 = src.size*piece[3]/src.size.x
		footprints.append(Transform2D(angle,p)*Rect2(-size/2,size))
		if not _ctrl.sites.land.building(key,p,piece[3],angle,plots.find(plot)):
			pieces.append([key,p,piece[3],angle])
	var tile := Node2D.new()
	tile.draw.connect(_paint_plot.bind(tile,plot,pieces,tf))
	var extent:Vector2 = SIZE[plot[0]]
	_lit_tiles.append(Art.Lighting.Patch.new(tile,(tf*Rect2(-extent*.5,extent)).grow(300)))
	add_child(tile)


func _paint_plot(d: Node2D, plot: Array, pieces: Array, tf: Transform2D) -> void:
	var kind: String = plot[0]
	_ground(d,frame(plot),kind)
	if _ctrl.sim.garrisons.forts.has(plots.find(plot)):
		# Keep the reinforced perimeter inside the existing plot reservation.
		for x in [-101,0,101]:
			Art.paint(d,"bags",tf*Vector2(x,-76),96,Color("#a9ab8b"),tf.get_rotation(),_active.solar_cast)
		for x in [-145,145]:
			Art.paint(d,"wall",tf*Vector2(x,-9),111,Color("#c7b29d"),tf.get_rotation()+PI*0.5,_active.solar_cast)
		Art.paint(d,"barrier",tf*Vector2(0,74),84,Color.WHITE,tf.get_rotation())
	if kind=="garage":
		for i in range(5):
			var x := 5+44*i
			d.draw_line(tf*Vector2(x,-5),tf*Vector2(x,81),Color("#d7c79782"),1.4,true)
	if kind=="field":
		for x in range(-426,221,90):
			d.draw_dashed_line(tf*Vector2(x,-154),tf*Vector2(x,34),Color("#e8ce9694"),1.5,7)
	for piece: Array in pieces:
		Art.paint(d,piece[0],piece[1],piece[2],Color("#ede9db"),piece[3],_active.solar_cast)


func _process(_delta: float) -> void:
	if _ctrl.in_garage:
		return
	if _active.solar_cast != _ctrl.sites.land.solar:
		_active.solar_cast = _ctrl.sites.land.solar
		_active.queue_redraw()
	var view := (get_canvas_transform().affine_inverse()*get_viewport_rect()).grow(70)
	for area in _lit_tiles:
		area.update(view,_active.solar_cast)
	var next: Array = []
	for plot: Array in plots:
		var half: Vector2 = SIZE[plot[0]]*0.55
		if plot[0]!="ruins" and view.intersects(Rect2(Vector2(plot[1],plot[2])-half,half*2)):
			next.append(plot)
	var t: float = _ctrl.sim.sim_time
	if next!=_visible or (not next.is_empty() and int(t*25)!=int(_clock*25)):
		_visible=next
		_clock=t
		_active.queue_redraw()


func _animate() -> void:
	var c := _active
	c.clock = _clock
	for plot: Array in _visible:
		var id := plots.find(plot)
		if not _ctrl.sim.structures.sites[id].alive:
			continue
		var kind: String = plot[0]
		var tf := frame(plot)
		if kind=="post" and plot[1]%2==0:
			tf = tf.rotated_local(PI)
		var p: Vector2 = tf * STAFF[kind]
		var phase := _clock*4.6+tf.origin.x
		var called: bool = _ctrl.sim.fired_triggers.has("wave_%02d"%plot[4])
		Art.Lighting.flag(c, p, _active.solar_cast, _clock+tf.origin.x*.001, Color("#ad412c"), Art.Lighting.Flag.SLASHES)
		var coat := Color("#605547")
		var cap := Color("#ac6741")
		if kind in ["garage","store","field"]:
			var walk := _clock * (0.53 if called else 0.36)+float(plot[1])
			var span := 96 if kind=="field" else (72 if kind=="garage" else 29)
			var center := Vector2(76,95) if kind=="garage" else (Vector2(135,47) if kind=="store" else Vector2(-154,9))
			# The air crew cross the open apron below the hangars.
			if kind=="field": center=Vector2(-237,63)
			var pos := tf*(center+Vector2(span*sin(walk),0))
			c._person(pos,tf.get_rotation()+(PI if cos(walk)<0 else 0.0),coat,cap,sin(walk*15)*clampf(absf(cos(walk))*3,0,1))
			if kind=="field":
				c._person(tf*Vector2(96,-23),0.6,coat,cap,0,Crew.Task.POINT,0.7+0.3*sin(phase))
		var alert := called and sin(phase*1.48)>0
		var lamp := Color("#ff5027") if alert else Color("#bf8d49")
		c.draw_circle(p,3,lamp)
		if alert:
			c.draw_circle(p,8,Color(lamp,0.2))
		if kind=="field" or kind=="strip":
			var half := 519 if kind=="field" else 202
			var y := 120 if kind=="field" else 136
			for sign_y in [-1,1]:
				for i in 11:
					var x := lerpf(-half,half,i/10.0)
					var q := tf*Vector2(x,y+sign_y*47)
					var lit := (i+int(_clock*5))%11==0
					c.draw_circle(q,2.3,Color("#fff0b3") if lit else Color("#bb8654"))
					if lit: c.draw_circle(q,7,Color("#ffd47848"))
			if kind=="field":
				var travel := 0.5-0.5*cos(_clock*0.24)
				Art.paint(c,"van",tf*Vector2(-405+616*travel,36),71,Color("#c6b79d"))
		if kind=="store":
			var pos := tf*Vector2(18+38*cos(phase*0.15),92)
			Art.paint(c,"car",pos,46,Color("#cfc2a2"),tf.get_rotation())
