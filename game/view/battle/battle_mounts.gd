extends RefCounted

# A battle fitting is in coach space. Only the original painted upper part
# tracks aim and recoil. Neither bit of art owns a simulation slot.
const Profile := preload("res://view/battle/mount_profiles.gd")
const Gun := preload("res://view/battle/turret_livery.gd")
const COACH := "mission_armed_passenger"
const CAB_SCALE := 0.78
# Raised collectors limit the gun housing and its mounting plate together.
# Aiming and muzzle effects use the same factor as the artwork.
const ELECTRIC_CAB := {
	"loco_express": 0.60, "loco_harrier": 0.61,
	"loco_ce68": 0.54, "loco_ss1": 0.59, "loco_ef81": 0.57, "loco_bb7200": 0.56,
	"loco_br103": 0.61, "loco_gg1": 0.54, "loco_ss4g": 0.61, "loco_ep20": 0.60,
	"loco_taurus": 0.57, "loco_dm3": 0.55,
}
const PANEL := Rect2(1324, 553, 92, 109)
const GRILLE := Rect2(536, 62, 28, 69)
const LID := Rect2(60, 61, 78, 78)
const METAL := Color("#626261")
const EDGE := Color("#b4a184")
const INK := Color("#17191a")


static func pitch(spec: Dictionary) -> float:
	var offsets: Array = spec.slot_offsets
	if offsets.size() > 1:
		return float(offsets[1]) - float(offsets[0])
	# Leave the command car's observation roofs and the flatcar end platforms clear.
	return 37.0 if spec.id == "wagon_command" else minf(68.0, float(spec.length) - 24.0)


# Read actual slot spacing, not the separation of the guns currently present.
# An adjacent gun being removed must not make a surviving one grow.
static func factor(host: String, id: String, data: Dictionary) -> float:
	if host == COACH or data.locos.has(host):
		return ELECTRIC_CAB.get(host, CAB_SCALE)
	if not Gun.PARTS.has(id) or not data.wagons.has(host):
		return 1.0
	var spec: Dictionary = data.wagons[host]
	var span := int(data.turrets[id].slots_required)
	var transverse := (32.0 if spec.role == "armor" else 29.0) + 3.0 * (span - 1)
	var width := minf(transverse, pitch(spec) * span * 0.78)
	return fitted_factor(id, width, pitch(spec)*span)


static func seat(atlas, car: Dictionary, gun: Dictionary) -> Vector2:
	# Converted cars carry their own roof coordinates, independent of the donor atlas.
	if car.has("mu_group"):
		return Vector2.from_angle(car.angle) * float(gun.longitudinal_offset)
	return atlas.get_turret_mount_offset(car.catalog_id, car.angle, gun.slot_index, gun.longitudinal_offset)


static func size_for(car: Dictionary, id: String, data: Dictionary) -> float:
	if car.has("mu_group") and Gun.PARTS.has(id):
		var span := int(data.turrets[id].slots_required)
		var room := 28.0 if int(car.mu_index) in [0,5] else 34.0
		return fitted_factor(id,float([0,14,17,20][span]),room*span)
	return factor(car.catalog_id, id, data)


static func occupied(spec: Dictionary, guns: Array, data: Dictionary) -> int:
	# The simulation stores slot_index = -1 on a spanning weapon. Its centre
	# lies halfway between two seats for a 2+1 or 1+2 arrangement.
	var mask := 0
	var offsets: Array = spec.slot_offsets
	for t: Dictionary in guns:
		var half := pitch(spec) * int(data.turrets[t.turret_id].slots_required) * 0.5
		for i in offsets.size():
			if absf(float(offsets[i]) - float(t.longitudinal_offset)) < half:
				mask |= 1 << i
	return mask


# Adapt the bearing to the roof instead of putting a whole wagon plate
# on each socket. The seat centre remains the simulation's offset.
static func _saddle(c: CanvasItem, x: float, span: int, tint: Color) -> void:
	var half: float = [0.0,8.0,16.0,24.0][span]
	var h := 5.0 + span
	var p := Vector2(x,0)
	var edge := Color("#373a37")*tint
	for side in [-1.0,1.0]:
		var u: float = x+side*half
		preload("res://view/battle/field_kit.gd").stroke(c,Vector2(u,-8),Vector2(u,8),Color("#473e34a8")*tint,2.6,true)
		preload("res://view/battle/field_kit.gd").stroke(c,Vector2(u-1,-7.5),Vector2(u-1,7.5),Color("#e1d4b7ce")*tint,1.05,true)
	c.draw_rect(Rect2(x-half,-h,2*half,2*h+1),edge)
	c.draw_rect(Rect2(x-half+1,-h+1,2*half-2,2*h-2),Color("#6c6a60")*tint)
	if span>1:
		for side in [-1.0,1.0]:
			var a: float = x+side*(half-4.5)
			c.draw_texture_rect_region(Gun.TOP,Rect2(a-3,-5,6,10),GRILLE, tint)
			preload("res://view/battle/field_kit.gd").stroke(c,Vector2(a-3,-5.6),Vector2(a+3,-5.6),EDGE*tint,1,true)
	preload("res://view/battle/field_kit.gd").spot(c,p,h+1.35,INK*tint,true,-1,true)
	preload("res://view/battle/field_kit.gd").spot(c,p,h,Color("#62625b")*tint,true,-1,true)
	c.draw_arc(p,h,PI*1.1,PI*1.78,10,Color("#c5b79e")*tint,.9,true)


static func draw(c: CanvasItem, car: Dictionary, data: Dictionary, tint: Color) -> void:
	if car.has("mu_group"):
		c.draw_set_transform(car.pos, car.angle)
		for gun: Dictionary in car.turrets:
			var span := int(data.turrets[gun.turret_id].slots_required)
			if Profile.ADAPTERS.has(gun.turret_id):
				_coach_frame(c,car,gun,span,tint)
			else:
				_saddle(c,float(gun.longitudinal_offset),span,tint)
		c.draw_set_transform(Vector2.ZERO)
		return
	var host: String = car.catalog_id
	var spec: Dictionary = data.wagons.get(host, {})
	var slots := int(spec.get("turret_slots", 0))
	if slots == 0 and car.turrets.is_empty():
		return
	c.draw_set_transform(car.pos, car.angle)
	if slots > 0 and car.turrets.size() < slots:
		var mask := occupied(spec, car.turrets, data)
		for i in slots:
			if (mask & (1 << i)) == 0:
				_cover(c, float(spec.slot_offsets[i]), tint)
	for t: Dictionary in car.turrets:
		var id: String = t.turret_id
		var x := float(t.longitudinal_offset)
		if slots > 0 and Gun.PARTS.has(id):
			var span := int(data.turrets[id].slots_required)
			# Extend full-length guns towards the buffers, leaving 2+1 beds separate.
			var width := float(spec.length)-30.0 if span == 3 and slots == 3 else pitch(spec)*span
			_platform(c, host, id, x, width, factor(host, id, data), tint)
		elif host == COACH or data.locos.has(host):
			var zoom := factor(host, id, data) / CAB_SCALE
			var pivot: Vector2 = car.pos + Vector2.from_angle(car.angle) * x
			c.draw_set_transform(pivot, car.angle, Vector2.ONE * zoom)
			_roof(c, 0.0, host == COACH, tint)
	c.draw_set_transform(Vector2.ZERO)


static func draw_delivery(c: CanvasItem, id: String, p: Vector2, angle: float, data: Dictionary) -> float:
	const HOST := "wagon_1slot"
	var scale := factor(HOST, id, data)
	c.draw_set_transform(p, angle)
	if Gun.PARTS.has(id):
		_platform(c, HOST, id, 0, pitch(data.wagons[HOST]), scale, Color.WHITE)
	c.draw_set_transform(Vector2.ZERO)
	return scale


static func waiting_coach(c: CanvasItem, p: Vector2) -> void:
	c.draw_set_transform(p)
	_roof(c, 0, true, Color.WHITE)
	c.draw_set_transform(Vector2.ZERO)


static func _cover(c: CanvasItem, x: float, tint: Color) -> void:
	var p := Vector2(x, 0)
	preload("res://view/battle/field_kit.gd").spot(c,p, 12.5, INK * tint)
	preload("res://view/battle/field_kit.gd").spot(c,p, 11.5, METAL * tint)
	c.draw_texture_rect_region(Gun.TOP, Rect2(x-10,-10,20,20), LID, tint)
	c.draw_rect(Rect2(x-10,-3,2,6), EDGE * tint)
	c.draw_rect(Rect2(x+7,-2,3,4), INK * tint)


static func _roof(c: CanvasItem, x: float, coach: bool, tint: Color) -> void:
	var h := 13.0 if coach else 14.0
	c.draw_rect(Rect2(x-14,-h,28,2*h), INK * tint)
	c.draw_texture_rect_region(Gun.TOP,Rect2(x-13,-h+1,26,2*h-2),PANEL,tint)
	for sign_y in [-1,1]:
		c.draw_rect(Rect2(x-13,sign_y*(h-1)-0.5,26,1), (EDGE if coach else METAL) * tint)
	_ring(c, Vector2(x,0), h+0.5, tint)


static func _ring(c: CanvasItem, p: Vector2, r: float, tint: Color) -> void:
	preload("res://view/battle/field_kit.gd").spot(c,p, r, INK * tint)
	preload("res://view/battle/field_kit.gd").spot(c,p, r-1, METAL * tint)
	c.draw_arc(p, r-1, PI, TAU*0.92, 18, EDGE * tint, 1.0)
	preload("res://view/battle/field_kit.gd").spot(c,p, r-2, Color("#353636") * tint)


static func _platform(c: CanvasItem, host: String, id: String, x: float, width: float, scale: float, tint: Color) -> void:
	var kind := Profile.kind(id)
	var open := kind == "flak" or kind == "guard"
	var long := kind == "heavy"
	if kind == "guard":
		width = minf(width, 43.0)
	var half := width * 0.5 - 0.7
	var h := 12.5 if kind == "guard" else (16.5 if long else 15.5)
	var radius := minf(half - 0.4, float(Gun.PARTS[id][2])*scale*.54)
	var bevel := 1.5 if open else (5.0 if kind == "casemate" else 3.0)
	var left := x - half
	var right := x + half
	var plate := PackedVector2Array([Vector2(left,-h+bevel),Vector2(left+bevel,-h),Vector2(right-bevel,-h),
		Vector2(right,-h+bevel),Vector2(right,h-bevel),Vector2(right-bevel,h),Vector2(left+bevel,h),Vector2(left,h-bevel)])
	c.draw_colored_polygon(plate, INK * tint)
	# Use the gun's weathered steel and cooling fins on the non-rotating fittings.
	var enamel := Color("#c2c7c9") if open else Color("#e4e3cd")
	if long or host == "wagon_bastion" or host == "wagon_fort":
		enamel = Color("#b5bbc3")
	c.draw_texture_rect_region(Gun.TOP,Rect2(left+bevel,-h+1,width-2*bevel-1.4,2*h-2),PANEL,enamel * tint)
	# Recessed central channel: long barrels must read over the equipment cases.
	c.draw_rect(Rect2(left+1,-5,width-3.4,10), Color("#12161c6a") * tint)
	for y: float in [-h+1,h-1]:
		var lip := EDGE if y < 0 else METAL
		c.draw_rect(Rect2(left+bevel,y-0.6,2*(half-bevel),1.2), lip * tint)
		if long:
			c.draw_rect(Rect2(left+bevel,y-2.5*signf(y),2*(half-bevel),1.5), INK * tint)
			for s: int in [-1,1]:
				for fraction: float in [0.53,0.76]:
					var brace := Vector2(x + s*half*fraction, y-signf(y)*1.5)
					c.draw_rect(Rect2(brace-Vector2(1,2),Vector2(2,4)), METAL * tint)
		elif kind == "flak":
			c.draw_rect(Rect2(x-8,y-1,16,2), INK * tint)
		elif kind == "service":
			for i in 2:
				c.draw_rect(Rect2(left+bevel+i*4,y-1.5,2.5,3), Color("#d69740") * tint)
		elif kind == "sensor":
			c.draw_rect(Rect2(left+bevel,y-0.8,5,1.6), Color("#6e9fab") * tint)
	for s: int in [-1,1]:
		var reach := half - radius - 2.0
		if reach < 3.0:
			continue
		var block := minf(15, reach)
		var l := left+1 if s < 0 else right-block-1
		# Banks of lockers flank the open AA platform. Casemates have a
		# continuous bevel around the ring; heavy guns have outboard catwalks.
		var depth := 7.5 if kind == "flak" else (4.5 if long else 6.0)
		var face := GRILLE if kind == "sensor" or long else LID
		# Keep the access grille below the barrels, recessed between lockers.
		if block >= 5.0:
			c.draw_rect(Rect2(l,-4.1,block,8.2),INK*tint)
			c.draw_texture_rect_region(Gun.TOP, Rect2(l+.65,-3.55,block-1.3,7.1), GRILLE, tint)
		for side: int in [-1,1]:
			var y := -depth-5.0 if side < 0 else 5.0
			c.draw_rect(Rect2(l,y,block,depth), INK * tint)
			c.draw_texture_rect_region(Gun.TOP, Rect2(l+0.7,y+0.7,block-1.4,depth-1.4), face, Color("#d6d4c6") * tint)
			if kind == "flak":
				c.draw_rect(Rect2(l,y,block,1.0), EDGE * tint)
				c.draw_rect(Rect2(l+block*.5,y,1.1,depth), METAL * tint)
			if block >= 5.0:
				preload("res://view/battle/field_kit.gd").stroke(c,Vector2(l+.8,y+.6),Vector2(l+block-.8,y+.6),Color("#9d8c76ba")*tint,.5,true)
				for stud: float in [l+1.1,l+block-1.1]:
					preload("res://view/battle/field_kit.gd").spot(c,Vector2(stud,y+depth-1.1),.45,EDGE*tint,true,-1,true)
			if kind == "casemate":
				var origin := Vector2(x+s*radius,side*8)
				var end := Vector2(x+s*(half-4),side*13)
				preload("res://view/battle/field_kit.gd").stroke(c,origin,end,INK*tint,1.6,true)
				preload("res://view/battle/field_kit.gd").stroke(c,origin-Vector2(0,.3),end-Vector2(0,.3),METAL*tint,.74,true)
		if reach > block+3:
			var brace := x + s*(radius + (reach-block)*.5)
			for iy: float in [-h+2,5]:
				c.draw_rect(Rect2(brace-1.5,iy,3,h-7), INK * tint)
				c.draw_rect(Rect2(brace-1,iy,1,h-7), EDGE * tint)
	_ring(c, Vector2(x,0), radius, tint)

# Nominal cross-section alone cannot bound a long case or a barrel whose
# bearing is a quarter of the way down the painting. Limit the half-length
# about that bearing, accounting for the actual roof pitch in both depots.
static func fitted_factor(id: String, width: float, room: float) -> float:
	var part: Array = Gun.PARTS[id]
	var art: Rect2 = part[0]
	var k := minf(1.0,width/float(part[2]))
	if Profile.ADAPTERS.has(id):
		var sides := maxf(float(part[3])-art.position.y,art.end.y-float(part[3]))
		var reach := maxf(float(part[1])-art.position.x,art.end.x-float(part[1]))
		k = minf(k, minf(width*.5/sides,room*.48/reach)*art.size.y/float(part[2]))
	return k


# The two end cars face opposite ways. A rear driving cab already has its
# angle reversed, whereas a fifth car at an interior coupling does not.
static func deck_angle(car: Dictionary) -> float:
	var a := float(car.angle)
	if car.has("mu_group"):
		var reverse := bool(car.get("faces_back",false)) != bool(car.mu_reverse)
		if reverse != (int(car.mu_index)==5):
			a += PI
	return a


static func _coach_frame(c: CanvasItem, car: Dictionary, gun: Dictionary, span: int, tint: Color) -> void:
	var colour: Array = Profile.COACH[car.mu_series]
	var x := float(gun.longitudinal_offset)
	var pitch_u := 28.0 if int(car.mu_index) in [0,5] else 34.0
	var half := (span-1)*pitch_u*.5 + 9.7
	var h := 7.2 + span
	var left := x-half
	var right := x+half
	var bevel := 2.25 if Profile.fixed(gun.turret_id) else 4.25
	var plate := PackedVector2Array([Vector2(left,-h+bevel),Vector2(left+bevel,-h),Vector2(right-bevel,-h),
		Vector2(right,-h+bevel),Vector2(right,h-bevel),Vector2(right-bevel,h),Vector2(left+bevel,h),Vector2(left,h-bevel)])
	c.draw_colored_polygon(plate,INK*tint)
	c.draw_texture_rect_region(Gun.TOP,Rect2(left+bevel,-h+1,2*(half-bevel),2*h-2),PANEL,Color.WHITE.lerp(colour[2],.32)*tint)
	for side: float in [-1,1]:
		var y := (h-1.15)*side
		preload("res://view/battle/field_kit.gd").stroke(c,Vector2(left+bevel,y),Vector2(right-bevel,y),colour[0]*tint,1.6,true)
		preload("res://view/battle/field_kit.gd").stroke(c,Vector2(left+bevel,y-.72),Vector2(right-bevel,y-.72),colour[2]*tint,.64,true)
		var foot := x+side*(half-3.1)
		c.draw_rect(Rect2(foot-1.9,-h+3.5,3.8,2*h-7),INK*tint)
		c.draw_texture_rect_region(Gun.TOP,Rect2(foot-1.4,-h+4,2.8,2*h-8),GRILLE,tint)
		preload("res://view/battle/field_kit.gd").stroke(c,Vector2(foot-side*1.8,y),Vector2(foot-side*4.8,y),colour[1]*tint,1.4,true)
	if Profile.fixed(gun.turret_id) or Profile.split(gun.turret_id):
		c.draw_rect(Rect2(x-half+4,-4,2*half-8,8),Color("#1d1c19bd")*tint)
	else:
		_ring(c,Vector2(x,0),h-.35,tint)


# The two double mounts are painted on a shared fixed platform. Clip only
# their revolving upper works using UVs on the same atlas. Art is not baked
# per heading, vehicle or shot.
const QC := "turret_qc2"
const PH := "turret_ph2"
const SIEGE := "turret_tl3"
const SECTIONS := {
	QC:[
		[Vector2(121,71),Vector2(318,71),[Vector2(52,55),Vector2(75,29),Vector2(155,29),Vector2(183,51),Vector2(320,53),Vector2(320,88),Vector2(182,89),Vector2(157,114),Vector2(76,114),Vector2(52,90)]],
		[Vector2(121,255),Vector2(318,255),[Vector2(52,238),Vector2(75,213),Vector2(155,213),Vector2(183,235),Vector2(320,237),Vector2(320,272),Vector2(182,273),Vector2(157,298),Vector2(76,298),Vector2(52,274)]]],
	PH:[
		[Vector2(287,123),Vector2(467,17),[Vector2(214,94),Vector2(253,54),Vector2(318,54),Vector2(332,66),Vector2(435,2),Vector2(466,2),Vector2(477,31),Vector2(361,109),Vector2(361,152),Vector2(318,192),Vector2(252,192),Vector2(214,153)]],
		[Vector2(106,182),Vector2(286,290),[Vector2(36,148),Vector2(77,109),Vector2(140,109),Vector2(178,149),Vector2(178,190),Vector2(298,266),Vector2(295,305),Vector2(253,305),Vector2(148,241),Vector2(136,253),Vector2(78,253),Vector2(36,215)]]],
	SIEGE:[[Vector2(186,87),Vector2(474,87),[Vector2(75,48),Vector2(212,48),Vector2(273,53),Vector2(325,65),Vector2(477,60),Vector2(477,115),Vector2(326,111),Vector2(274,122),Vector2(211,127),Vector2(75,127)]]]
}
static var _clips := {}


static func _clip(id: String, tube: int) -> Dictionary:
	var key := id+str(tube)
	if not _clips.has(key):
		var data: Array = SECTIONS[id][tube]
		var xy := PackedVector2Array()
		var uv := PackedVector2Array()
		var atlas: Rect2 = Gun.PARTS[id][0]
		for v: Vector2 in data[2]:
			xy.append(v-data[0])
			uv.append((atlas.position+v)/Gun.RAIL_TOP.get_size())
		_clips[key] = {"xy":xy,"uv":uv,"base":(data[1]-data[0]).angle()}
	return _clips[key]


static func split_pose(car: Dictionary, t: Dictionary, scale: float, tube: int) -> Dictionary:
	var id: String = t.turret_id
	var section: Array = SECTIONS[id][tube]
	var part: Array = Gun.PARTS[id]
	var datum: Vector2 = Vector2(part[1],part[3])-part[0].position
	var k: float = float(part[2])*scale/part[0].size.y
	var heading := deck_angle(car)
	var state: Dictionary = t.get("rg",{})
	var angle := float(t.world_angle)
	if id == QC:
		angle = float(state.get("left_angle" if tube==0 else "right_angle",heading))
	elif id == PH and tube == 1:
		angle = float(state.get("mirror_angle",heading*2.0-angle))
	elif id == SIEGE and float(state.get("deployed_time",0.0)) < 2.0:
		angle = heading
	var centre: Vector2 = section[0]
	# The factory left/right of an intermediate facing cab can be
	# opposite to the combat solver's local sides.
	if id==QC and cos(heading-float(car.angle)) < 0:
		centre = SECTIONS[id][1-tube][0]
	return {"offset":((centre-datum)*k).rotated(heading), "angle":angle, "length":section[0].distance_to(section[1])*k, "k":k}


static func _draw_assemblies(c: CanvasItem, car: Dictionary, t: Dictionary, p: Vector2, scale: float, tint: Color, kick: float) -> void:
	var id: String = t.turret_id
	var part: Array = Gun.PARTS[id]
	var art: Rect2 = part[0]
	var k: float = float(part[2])*scale/art.size.y
	var origin := art.position-Vector2(part[1],part[3])
	c.draw_set_transform(p,deck_angle(car),Vector2.ONE*k)
	var bed := Rect2(origin+Vector2(5,30),Vector2(374,243))
	if id == QC:
		bed = Rect2(origin+Vector2(4,6),Vector2(265,313))
	elif id == SIEGE:
		bed = Rect2(origin+Vector2(4,13),Vector2(444,149))
	c.draw_rect(bed.grow(4),INK*tint)
	c.draw_texture_rect_region(Gun.TOP,bed,PANEL,tint)
	if id == QC:
		c.draw_texture_rect_region(Gun.RAIL_TOP,Rect2(origin+Vector2(3,130),Vector2(262,64)),Rect2(art.position+Vector2(3,130),Vector2(262,64)),tint)
	elif id == SIEGE:
		for strip in [Rect2(4,4,444,41),Rect2(4,131,444,41),Rect2(4,45,70,86)]:
			c.draw_texture_rect_region(Gun.RAIL_TOP,Rect2(origin+strip.position,strip.size),Rect2(art.position+strip.position,strip.size),tint)
	var number := 1 if id==SIEGE else 2
	for tube in number:
		var pose := split_pose(car,t,scale,tube)
		var clip := _clip(id,tube)
		var center: Vector2 = p+pose.offset
		c.draw_set_transform(center)
		_ring(c,Vector2.ZERO,maxf(2.45,k*(63 if id==QC else 83)),tint)
		var at := center-Vector2.from_angle(pose.angle)*kick*scale
		c.draw_set_transform(at,pose.angle-clip.base,Vector2.ONE*k)
		c.draw_polygon(clip.xy,PackedColorArray([tint]),clip.uv,Gun.RAIL_TOP)
	c.draw_set_transform(Vector2.ZERO)


static func draw_fitted(c: CanvasItem, atlas, car: Dictionary, t: Dictionary, data: Dictionary, tint: Color, kick: float, sun: Vector3, materials: bool) -> bool:
	var id: String = t.turret_id
	if not Profile.ADAPTERS.has(id):
		return false
	var size := size_for(car,id,data)
	var p: Vector2 = car.pos+seat(atlas,car,t)
	if car.has("mu_group"):
		tint *= Color.WHITE.lerp(Profile.COACH[car.mu_series][2],.10)
	if in_flight(t):
		_vacant(c,id,p,deck_angle(car),size,tint)
	elif SECTIONS.has(id):
		_draw_assemblies(c,car,t,p,size,tint,kick)
	else:
		var fixed := Profile.fixed(id)
		atlas.draw_turret(c,id,p,deck_angle(car) if fixed else float(t.world_angle),tint,size,"",0.0 if fixed else kick,sun,materials)
	return true

# Open wells are drawn instead of the loaded top, so neither the airframe
# nor its shadow can be left on the host. The cut lines preserve the actual
# painted winch, deck edge, crane or sliding-door rails around each well.
const WELLS := {
	"turret_wr6":[Rect2(135,45,93,78),Rect2(257,45,91,78)],
	"turret_wr2":[Rect2(49,21,263,224)],
	"turret_wr3":[Rect2(29,0,254,261)],
	"turret_wr9":[Rect2(125,0,293,203)],
	"turret_wj2":[Rect2(119,18,295,146)],
	"turret_xf6":[Rect2(130,46,265,84)],
	"turret_xf8":[Rect2(106,73,309,178)],
	"turret_xf2":[Rect2(62,16,363,137)]
}


static func in_flight(t: Dictionary) -> bool:
	return WELLS.has(t.turret_id) and (t.get("rail",{}).has("fly") or (
		t.turret_id in ["turret_xf6","turret_xf8","turret_xf2","turret_wr9"] and t.get("cooldown",0.0)>0))


static func _rim_piece(c: CanvasItem, atlas: Rect2, rect: Rect2, tint: Color) -> void:
	if rect.has_area():
		c.draw_texture_rect_region(Gun.RAIL_TOP,rect,Rect2(atlas.position+rect.position,rect.size),tint)


static func _vacant(c: CanvasItem, id: String, p: Vector2, heading: float, scale: float, tint: Color) -> void:
	var part: Array = Gun.PARTS[id]
	var art: Rect2 = part[0]
	var k: float = float(part[2])*scale/art.size.y
	var shift := (art.position-Vector2(part[1],part[3]))*k
	c.draw_set_transform(p+shift.rotated(heading),heading,Vector2.ONE*k)
	var x := 0.0
	for well: Rect2 in WELLS[id]:
		_rim_piece(c,art,Rect2(x,0,well.position.x-x,art.size.y),tint)
		_rim_piece(c,art,Rect2(well.position.x,0,well.size.x,well.position.y),tint)
		_rim_piece(c,art,Rect2(well.position.x,well.end.y,well.size.x,art.size.y-well.end.y),tint)
		x = well.end.x
		var dock := well
		if id=="turret_wr3" or id=="turret_wr9":
			dock = dock.grow_individual(0,-22,-4 if id=="turret_wr3" else -70,-22)
		c.draw_rect(dock,Color("#201e1b")*tint)
		var width := dock.size.y
		c.draw_texture_rect_region(Gun.TOP,dock.grow(-width*.053),GRILLE,Color("#9a978b")*tint)
		if id in ["turret_wr2","turret_wr3","turret_wr6"]:
			var r := width*.36
			var center := dock.get_center()
			preload("res://view/battle/field_kit.gd").spot(c,center,r,Color("#363633")*tint,true,-1,true)
			c.draw_arc(center,r,0,TAU,20,Color("#cfbf96")*tint,width*.067,true)
			preload("res://view/battle/field_kit.gd").stroke(c,center-Vector2(r*.57,0),center+Vector2(r*.57,0),EDGE*tint,width*.083,true)
		else:
			for side in [-1,1]:
				var y: float = dock.get_center().y+width*.28*side
				preload("res://view/battle/field_kit.gd").stroke(c,Vector2(dock.position.x+6,y),Vector2(dock.end.x-6,y),EDGE*tint,width*.055,true)
		for side in [-1,1]:
			var clip := Vector2(dock.position.x,dock.get_center().y+width*.38*side)
			preload("res://view/battle/field_kit.gd").stroke(c,clip,clip+Vector2(width*.16,0),Color("#d89940")*tint,width*.10)
	_rim_piece(c,art,Rect2(x,0,art.size.x-x,art.size.y),tint)
	c.draw_set_transform(Vector2.ZERO)
