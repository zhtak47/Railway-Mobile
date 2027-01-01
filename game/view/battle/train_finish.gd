extends RefCounted

# Shared by the two campaigns and the editor. Car.pos and angle are the
# physical bogie chord. All draft travel below is local to the end fittings.
const Light := preload("res://view/battle/light_geometry.gd")
const Metal := preload("res://view/battle/metal_response.gd")
const TANK := ["mission_oil_tank", "wagon_diesel", "wagon_milk", "wagon_bowser", "wagon_cement"]
const COACH := ["mission_passenger", "mission_armed_passenger"]
const LOW := ["wagon_1slot","wagon_2slot","wagon_3slot","wagon_steel","wagon_shield","wagon_pipe"]
const DARK := Color("#141517")
const RUST := Color("#58463a")
const STEEL := Color("#86847b")
var sun := Light.ORIGINAL
var detail := true
var reduced := false
var distant := false
var view: Rect2

# Cached, mipmapped overlays for the native low-resolution wagons. Generate
# once per process, never per car, and keep all material inside the body.
static var penumbra: ImageTexture
static var patina: ImageTexture
static var coal: ImageTexture

static func _surfaces() -> void:
	if penumbra != null: return
	var rng := RandomNumberGenerator.new()
	rng.seed = 194804
	var mask := Image.create(128,48,false,Image.FORMAT_RGBA8)
	for y in 48:
		for x in 128:
			var edge := Vector2(maxf(0.,absf(x-63.5)-51.), maxf(0.,absf(y-23.5)-12.))
			mask.set_pixel(x,y,Color(1,1,1,1.-smoothstep(2.,11.5,edge.length())))
	penumbra = ImageTexture.create_from_image(mask)
	var surface := Image.create(224,72,false,Image.FORMAT_RGBA8)
	for y in 72:
		var streak := rng.randf_range(-0.045,0.045)
		for x in 224:
			var light := rng.randf()+streak
			var rust := sin(x*.18+y*.17)+sin(y*.62-x*.13)+cos(y*.41-x*.08)
			var shade := Color(.16,.13,.11,.28)
			if light > .82: shade = Color(.74,.69,.58,.25)
			if rust>1.63: shade = Color(.35,.19,.09,.48)
			shade.a *= rng.randf_range(.23,.63)
			surface.set_pixel(x,y,shade)
	surface.generate_mipmaps()
	patina = ImageTexture.create_from_image(surface)
	# Shattered faces with a glancing highlight, a darker leeward side and
	# crushed coal in the gaps. Three overlapping grades avoid a regular grid.
	var load_image := Image.create(168,112,false,Image.FORMAT_RGB8)
	load_image.fill(Color("#17161a"))
	for r: float in [2.2,4.7,7.1]:
		for i in int(15700/(r*r)):
			var cx := rng.randi_range(0,167)
			var cy := rng.randi_range(0,111)
			var u := Vector2.from_angle(rng.randf()*PI)
			var v := u.orthogonal()*rng.randf_range(.72,1.65)
			var value := rng.randf_range(.08,.19)
			var clip := int(1.5*r)
			for j in range(maxi(0,cy-clip),mini(112,cy+clip)):
				for k in range(maxi(0,cx-clip),mini(168,cx+clip)):
					var delta := Vector2(k-cx,j-cy)/r
					var d1 := delta.dot(u)
					var d2 := delta.dot(v)
					if maxf(absf(d1),absf(d2))>.84 or absf(d1+.77*d2)>1.07: continue
					var a := value + rng.randf_range(-.025,.025)
					if d2>.52 or d1<-.58: a *= .57
					elif d2<-.5 or d1>.58: a *= 1.68
					load_image.set_pixel(k,j,Color(a,a*1.02,a*1.1))
	load_image.generate_mipmaps()
	coal = ImageTexture.create_from_image(load_image)

static func _tender(c: CanvasItem, half: float, tint: Color) -> void:
	var bed := Rect2(-5,-12.4,half+0.6,24.8)
	var lid := Rect2(-half+4,-12.4,half-10,24.8)
	c.draw_rect(lid,Color("#44483b")*tint)
	c.draw_texture_rect(coal,bed,false,tint)
	c.draw_rect(bed,Color("#16171a")*tint,false,1.4)
	c.draw_rect(lid.grow(-1.6),Color("#7c705e")*tint,false,.48)
	var p := lid.get_center()
	preload("res://view/battle/field_kit.gd").spot(c,p+Vector2(.7,.7),6.0,DARK,true,-1,true)
	preload("res://view/battle/field_kit.gd").spot(c,p,5.3,STEEL*tint,true,-1,true)
	preload("res://view/battle/field_kit.gd").spot(c,p,4.7,Color("#373737")*tint,true,-1,true)
	preload("res://view/battle/field_kit.gd").stroke(c,p-Vector2(2.5,0),p+Vector2(2.5,0),STEEL*tint,1.2,true)
	for y: float in [-12.9,12.9]:
		preload("res://view/battle/field_kit.gd").stroke(c,Vector2(-half+4,y),Vector2(half-4,y),Color("#877768")*tint,1.,true)
		for x: float in [-half+5,-6.,half-5]:
			c.draw_rect(Rect2(x-1,y-1.4,2,2.8),Color("#433b32")*tint)
			preload("res://view/battle/field_kit.gd").spot(c,Vector2(x,y),.53,STEEL*tint,true,-1,true)

func prepare(sim, policy, low: bool, canvas: CanvasItem) -> void:
	_surfaces()
	var transform := canvas.get_global_transform_with_canvas()
	distant = low or transform.x.length() < 1.22
	# Include the longest half-car, projecting barrels, and the low sun shadow.
	view = (transform.affine_inverse() * canvas.get_viewport_rect()).grow(172.)
	sun = Light.sun(sim.day_hour(),policy)
	detail = policy == null or policy.allows("materials")
	reduced = low

static func axis(car: Dictionary) -> Vector2:
	return Vector2.from_angle(car.angle) * (-1.0 if car.get("faces_back",false) else 1.0)

static func endpoints(front: Dictionary, back: Dictionary) -> PackedVector2Array:
	var f := axis(front)
	var b := axis(back)
	return PackedVector2Array([front.pos - f*(0.5*front.length-1.0), back.pos + b*(0.5*back.length-1.0)])

func links(c: CanvasItem, cars: Array, player = null) -> void:
	if cars.size() < 2: return
	var effort := 0.0
	if player != null:
		var engine: Dictionary = player.find_loco()
		effort = player.coupler_load(engine.get("drive_effort",0.0),engine.get("brake_effort",0.0))
	for i in range(1,cars.size()):
		var a: Dictionary = cars[i-1]
		var b: Dictionary = cars[i]
		if not view.has_point(a.pos) and not view.has_point(b.pos): continue
		var ends := endpoints(a,b)
		var p := ends[0]
		var q := ends[1]
		var u := axis(a)
		var v := axis(b)
		var d := q.direction_to(p)
		if d == Vector2.ZERO: d = u
		var side := Vector2(-d.y,d.x)
		var center := (p+q)*0.5
		var slack := clampf(0.52-0.52*effort,0.0,1.0)
		if a.has("mu_group") and b.has("mu_group"):
			if a.mu_group == b.mu_group:
				preload("res://view/battle/field_kit.gd").stroke(c,p+u*2.0,q-v*2.0,DARK,13.0)
				if not distant:
					for rib: float in [0.23,0.5,0.77]:
						var mid := p.lerp(q,rib)
						preload("res://view/battle/field_kit.gd").stroke(c,mid-side*6.0,mid+side*6.0,Color("#575658"),0.8,true)
			else:
				preload("res://view/battle/field_kit.gd").stroke(c,p+u*3.0,q-v*3.0,DARK,6.0)
				preload("res://view/battle/field_kit.gd").stroke(c,p,q,STEEL,2.5)
				preload("res://view/battle/field_kit.gd").stroke(c,center-side*3.5,center+side*3.5,Color("#dfa652"),3.5)
			continue
		if distant:
			# At map scale the hose, spindle and both shanks share very few
			# pixels. Retain two separate buffers and the central drawbar.
			if a.catalog_id in COACH and b.catalog_id in COACH:
				preload("res://view/battle/field_kit.gd").stroke(c,p,q,DARK,14.)
				continue
			var across := side*9.6
			var bars := PackedVector2Array([p-across,q-across,p+across,q+across,p,q])
			c.draw_multiline(bars,DARK,3.65)
			c.draw_multiline(bars,RUST.lerp(STEEL,.27+.18*effort),1.65)
			continue
		# Draw the brake hose below the link. Its loop tightens under tension.
		var elbow := center+side*(5.0+1.9*slack)-d*1.5
		preload("res://view/battle/field_kit.gd").stroke(c,q+Vector2(1.2,1.8),p+Vector2(1.2,1.8),Color("#070911a7"),6.0,true)
		var hose := PackedVector2Array([q+side*3.3,q.lerp(elbow,0.62)+side*0.9,elbow,p.lerp(elbow,0.62)+side*0.9,p+side*3.3])
		c.draw_polyline(hose,Color("#101112"),1.75,true)
		c.draw_polyline(hose,Color("#504b42"),0.72,true)
		preload("res://view/battle/field_kit.gd").stroke(c,elbow-d*0.7,elbow+d*0.7,RUST,2.3,true)
		for s in [-1.0,1.0]:
			var l: Vector2 = p + Vector2(-u.y,u.x)*s*9.6
			var r: Vector2 = q + Vector2(-v.y,v.x)*s*9.6
			# Each plunger follows its own headstock. On the inside of a
			# curve the plungers run in; the outside pair may part slightly.
			var span := maxf(0.0,(l-r).dot(d))
			var reach := maxf(0.0,minf(span*0.5-0.33,5.6)+0.37*slack)
			_buffer(c,l,-u,reach)
			_buffer(c,r,v,reach)
		var nut := center + side*(slack*1.1)
		c.draw_polyline(PackedVector2Array([q,nut,p]),DARK,4.1,true)
		c.draw_polyline(PackedVector2Array([q,nut,p]),RUST.lerp(STEEL,0.32+0.18*effort),2.3,true)
		# Triangulate in local coordinates. At the far end of a large map
		# the shoelace products of 32-bit world positions lose this area.
		c.draw_set_transform(nut,d.angle())
		var lock := PackedVector2Array([Vector2(-2,-1),Vector2(.35,-1.8),Vector2(2,1),Vector2(-.35,1.8)])
		c.draw_colored_polygon(lock,Color("#55473a"))
		preload("res://view/battle/field_kit.gd").stroke(c,lock[0],lock[1],Color("#b19c7c"),.84,true)
		preload("res://view/battle/field_kit.gd").stroke(c,lock[1],lock[3],DARK,.64,true)
		preload("res://view/battle/field_kit.gd").spot(c,Vector2(.63,0),.54,STEEL,true,-1,true)
		c.draw_set_transform(Vector2.ZERO)
		if a.catalog_id in COACH and b.catalog_id in COACH:
			preload("res://view/battle/field_kit.gd").stroke(c,q,p,DARK,14.0,true)
			for k in range(1,7):
				var rib := q.lerp(p,k/7.0)
				preload("res://view/battle/field_kit.gd").stroke(c,rib-side*6.9,rib+side*6.9,Color("#4c4944"),0.95,true)

static func _buffer(c: CanvasItem, origin: Vector2, dir: Vector2, reach: float) -> void:
	var n := Vector2(-dir.y,dir.x)
	var tip := origin+dir*reach
	preload("res://view/battle/field_kit.gd").stroke(c,origin,tip,DARK,4.0,true)
	preload("res://view/battle/field_kit.gd").stroke(c,origin,tip,STEEL,2.25,true)
	preload("res://view/battle/field_kit.gd").stroke(c,origin,origin.lerp(tip,0.54),Color("#3c3531"),4.25,true)
	preload("res://view/battle/field_kit.gd").stroke(c,tip-n*2.85,tip+n*2.85,DARK,1.6,true)
	preload("res://view/battle/field_kit.gd").stroke(c,tip-n*2.55-dir*0.35,tip+n*2.55-dir*0.35,Color("#786b5c"),0.83,true)

# The baked shadow stays for legacy lighting. With the daylight enabled,
# a short dark contact and a wider, displaced penumbra share the world's sun.
# Metal.train_shadow_plan owns the offset/length and keeps it world-space, so the
# shadow does not rotate with the car's heading.
func underframe(c: CanvasItem, car: Dictionary) -> void:
	for item: Dictionary in Metal.train_shadow_plan(car, sun, reduced):
		c.draw_set_transform(car.pos + item.offset, float(item.angle))
		c.draw_texture_rect(penumbra, item.rect, false, item.color)
	c.draw_set_transform(Vector2.ZERO)

func dress(c: CanvasItem, car: Dictionary, tint: Color) -> void:
	var id: String = car.catalog_id
	var half := 0.5*float(car.length)
	var engine := id.begins_with("loco_")
	var tanker := id in TANK
	var narrow := id in LOW
	var w := 12.65 if tanker else (13.0 if narrow else 14.0)
	c.draw_set_transform(car.pos,car.angle)
	if detail and not reduced:
		if id == "wagon_coal": _tender(c,half,tint)
		if not engine:
			var deck := Rect2(-half+3,-w,2*half-6,w*2)
			if tanker or id=="mission_tank_carrier":
				c.draw_rect(deck,Color("#1f21203b")*tint)
			c.draw_texture_rect(patina,deck,false,tint)
	# Riveted end plates. Keep the roof and the original painted cab clear.
	for s in [-1.0,1.0]:
		var x: float = s*(half-2.8)
		if not engine:
			c.draw_rect(Rect2(x-1.35,-w,2.7,2*w),Color("#29272ae4")*tint)
			c.draw_rect(Rect2(x-0.52,-w,1.04,2*w),Color("#635744")*tint)
			if not distant:
				for y in [-10.,-5.,5.,10.]:
					c.draw_rect(Rect2(x-.5,y-.5,1.,1.),STEEL)
		if detail and not distant and not engine:
			# Non-directional rivets only. Directional side light now comes from
			# Metal.train_plan(), so no whole-car highlight line is baked here.
			var y: float = w*s
			var run := half*.88
			for k in 5:
				var stud := Vector2(run*(k*0.48-0.96),y)
				c.draw_rect(Rect2(stud-Vector2(.65,.65),Vector2(1.3,1.3)),Color("#141517c0"))
				c.draw_rect(Rect2(stud-Vector2(.55,.6),Vector2(.68,.68)),Color("#d6b98ab0"))
	# The old longitudinal colour bands are deliberately gone. The replacement
	# follows each asset's curved or flat local geometry, stays soft over the
	# original painting, and disappears when materials/low-detail or the whitelist
	# says so. half+1.0 is the measured native top-view footprint (length+2).
	if detail and not reduced and not distant and Metal.is_enabled(id):
		Metal.draw_plan(c, Metal.train_plan(id, half + 1.0, float(car.angle), sun, true),
			car.pos, float(car.angle), 1.0, tint)
	c.draw_set_transform(Vector2.ZERO)

