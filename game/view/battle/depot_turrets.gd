extends RefCounted

# The side elevations have independent silhouettes. Each entry stores the sheet,
# unpadded art bounds, bearing centre X and contact width in sheet pixels.
const SHEETS := [
	preload("res://assets/ui/foundry/turrets_01.png"),
	preload("res://assets/ui/foundry/turrets_02.png"),
	preload("res://assets/ui/foundry/turrets_03.png"),
	preload("res://assets/ui/arm64/side.png"),
]
const PARTS := {
	"turret_mg": [0, Rect2(105, 73, 284, 151), 205, 142],
	"turret_cannon": [0, Rect2(560, 79, 440, 145), 719, 148],
	"turret_flak": [0, Rect2(1172, 25, 268, 199), 1252, 148],
	"turret_twin_cannon": [0, Rect2(25, 323, 460, 173), 204, 184],
	"turret_bunker_buster": [0, Rect2(563, 288, 320, 208), 692, 184],
	"turret_heavy_howitzer": [0, Rect2(1012, 267, 495, 228), 1207, 274],
	"turret_wren": [0, Rect2(117, 579, 251, 155), 210, 141],
	"turret_escort": [0, Rect2(584, 560, 322, 174), 711, 145],
	"turret_tail": [0, Rect2(1082, 583, 395, 150), 1223, 136],
	"turret_shard": [0, Rect2(45, 808, 457, 180), 194, 163],
	"turret_star": [0, Rect2(586, 798, 296, 190), 694, 145],
	"turret_kite": [0, Rect2(1101, 803, 355, 185), 1207, 139],
	"turret_wind": [1, Rect2(116, 6, 306, 237), 239, 152],
	"turret_cloud": [1, Rect2(622, 7, 295, 236), 734, 150],
	"turret_anvil": [1, Rect2(1088, 56, 424, 186), 1238, 162],
	"turret_hammer": [1, Rect2(61, 284, 424, 209), 210, 171],
	"turret_echo": [1, Rect2(568, 269, 417, 227), 720, 134],
	"turret_demolisher": [1, Rect2(1116, 284, 344, 212), 1263, 146],
	"turret_quarry": [1, Rect2(68, 519, 395, 235), 231, 197],
	"turret_breaker": [1, Rect2(561, 537, 426, 217), 721, 167],
	"turret_beacon": [1, Rect2(1123, 520, 354, 234), 1251, 162],
	"turret_signal": [1, Rect2(100, 796, 305, 212), 230, 172],
	"turret_jam": [1, Rect2(613, 775, 295, 233), 725, 167],
	"turret_shunt": [1, Rect2(1129, 796, 320, 212), 1245, 176],
	"turret_link": [2, Rect2(125, 15, 321, 229), 239, 167],
	"turret_medic": [2, Rect2(607, 841, 339, 166), 736, 159],
	"turret_patch": [2, Rect2(1120, 71, 370, 173), 1252, 169],
	"turret_dynamo": [2, Rect2(98, 316, 360, 188), 245, 166],
	"turret_rescue": [2, Rect2(582, 295, 348, 208), 717, 167],
	"turret_drum": [2, Rect2(1107, 314, 365, 189), 1248, 165],
	"turret_rivet": [2, Rect2(82, 577, 399, 176), 219, 174],
	"turret_pace": [2, Rect2(568, 586, 400, 167), 731, 174],
	"turret_hunter": [2, Rect2(1139, 530, 300, 223), 1250, 171],
	"turret_bell": [2, Rect2(111, 802, 301, 205), 236, 159],
	"turret_wr6": [3, Rect2(4, 4, 486, 119), 247, 479, 115],
	"turret_jf1": [3, Rect2(556, 4, 478, 309), 737.12, 354, 305.8],
	"turret_qc2": [3, Rect2(1108, 4, 478, 231), 1310.88, 391, 227.86],
	"turret_qy2": [3, Rect2(1660, 4, 478, 236), 1819.1, 309, 232.35],
	"turret_pt9": [3, Rect2(2212, 4, 478, 152), 2335.66, 218, 148.02],
	"turret_pc3": [3, Rect2(4, 356, 479, 214), 162.99, 310, 210.44],
	"turret_ph2": [3, Rect2(556, 356, 478, 156), 753.87, 385, 152.09],
	"turret_ps6": [3, Rect2(1108, 356, 478, 257), 1289.44, 354, 253.73],
	"turret_wj2": [3, Rect2(1660, 356, 475, 153), 1890, 468, 149],
	"turret_pg16": [3, Rect2(2212, 356, 323, 327), 2327.89, 225, 323],
	"turret_pk3": [3, Rect2(4, 708, 310, 327), 136.62, 259, 323],
	"turret_jg4": [3, Rect2(556, 708, 305, 265), 706, 216, 261],
	"turret_tl3": [3, Rect2(1108, 708, 478, 157), 1333.6, 442, 153.62],
	"turret_hj4": [3, Rect2(1660, 708, 478, 223), 1899, 465, 220],
	"turret_pm8": [3, Rect2(2212, 708, 263, 326), 2343.36, 256, 323],
	"turret_xf6": [3, Rect2(4, 1060, 488, 166), 250, 481, 162],
	"turret_xf2": [3, Rect2(556, 1060, 478, 296), 795, 464, 292.7],
	"turret_xf8": [3, Rect2(1108, 1060, 478, 204), 1347, 465, 200.99],
	"turret_pz7": [3, Rect2(1660, 1060, 478, 165), 1792, 257, 161.89],
	"turret_pj6": [3, Rect2(2212, 1060, 503, 235), 2376, 205, 231],
	"turret_wb6": [3, Rect2(4, 1412, 398, 272), 195, 390, 268],
	"turret_wd2": [3, Rect2(556, 1412, 373, 217), 738, 235, 213],
	"turret_wr9": [3, Rect2(1108, 1412, 419, 219), 1296, 367, 215],
	"turret_wr2": [3, Rect2(1660, 1412, 389, 216), 1852, 382, 212],
	"turret_wr3": [3, Rect2(2212, 1412, 410, 276), 2409, 373, 272],
	"turret_qd4": [3, Rect2(4, 1764, 411, 238), 133, 293, 234],
	"turret_qz5": [3, Rect2(556, 1764, 435, 238), 711, 232, 234],
	"turret_pf2": [3, Rect2(1108, 1764, 415, 248), 1274, 244, 244],
	"turret_pd2": [3, Rect2(1660, 1764, 475, 251), 1810, 297, 247],
	"turret_zd7": [3, Rect2(2212, 1764, 468, 221), 2382, 344, 217],
}


static func draw(c: CanvasItem, id: String, box: Rect2, tint: Color, floor_align: bool) -> Rect2:
	if not PARTS.has(id) or not box.has_area():
		return Rect2()
	var part: Array = PARTS[id]
	var source: Rect2 = part[1].grow(2.0)
	var size := source.size * minf(box.size.x / source.size.x, box.size.y / source.size.y)
	var dest := Rect2(box.get_center() - size * 0.5, size)
	if floor_align:
		dest.position.y = box.end.y - size.y
	c.draw_texture_rect_region(SHEETS[part[0]], dest, source, tint)
	return dest


# A side view has more overhang in front of the pivot than behind it.
static func fitted_height(id: String, left: float, right: float, desired: float) -> float:
	var part: Array = PARTS[id]
	var src: Rect2 = part[1]
	var pivot := float(part[2])
	return minf(desired, src.size.y * minf(left / (pivot - src.position.x), right / (src.end.x - pivot)))


static func mount(c: CanvasItem, id: String, anchor: Vector2, height: float, tint: Color, host := "") -> void:
	if not PARTS.has(id) or height <= 0.0:
		return
	var part: Array = PARTS[id]
	var bounds: Rect2 = part[1]
	var source := bounds.grow(2.0)
	var k := height / bounds.size.y
	var datum := float(part[4]) + bounds.position.y if part.size() > 4 else bounds.end.y
	var origin := Vector2(float(part[2]) - source.position.x, datum - source.position.y)
	var dest := Rect2(anchor - origin * k, source.size * k)
	var sheet: Texture2D = SHEETS[part[0]]
	# Contact under the bearing and a cast shadow to the right seat the art
	# on the roof. Both disappear with the car during transitions.
	var depth := maxf(1.0, height * 0.055)
	var span := float(part[3]) * k
	var shadow := Color(0.02, 0.03, 0.035, 0.53 * tint.a)
	c.draw_rect(Rect2(anchor - Vector2(span * 0.5, depth * 0.4), Vector2(span, depth)), shadow)
	var cast := Rect2(dest.position + Vector2(depth, depth * 0.55), dest.size)
	c.draw_texture_rect_region(sheet, cast, source, shadow)
	var skin := preload("res://view/battle/turret_livery.gd").cab_texture(host, sheet, source, part[2])
	if skin == sheet:
		c.draw_texture_rect_region(sheet, dest, source, tint)
	else:
		c.draw_texture_rect(skin, dest, false, tint)


const Fittings := preload("res://view/battle/depot_fittings.gd")
const Plate := preload("res://assets/ui/foundry/depot_fittings.png")
const Profiles := preload("res://view/battle/mount_profiles.gd")


static func _layer(c: CanvasItem, key: String, axis: Vector2, zoom: float, tint: Color) -> void:
	var part: Array = Fittings.REGIONS[key]
	var src := Rect2(part[0],part[1],part[2],part[3])
	var dest := Rect2(axis + Vector2(part[4],part[5])*zoom, src.size*(zoom*.5))
	c.draw_texture_rect_region(Plate,dest,src,tint)


# Factory guns have a low collar that mirrors with the entire cab. No extra vehicle slot.
static func roof(c: CanvasItem, host: String, id: String, axis: Vector2, height: float, tint: Color) -> void:
	var part: Array = PARTS[id]
	var foot: float = float(part[3])*height/part[1].size.y
	var zoom := foot/52.0
	var seat := axis - Vector2(0,4*zoom)
	_layer(c,"cab",axis,zoom,tint)
	mount(c,id,seat,height,tint,host)
	c.draw_rect(Rect2(seat.x-foot*.56,seat.y-zoom,foot*1.12,zoom*2),Color("#343334")*tint)


static func stations(body: Rect2, spec: Dictionary, mounts: Array, guns: Dictionary) -> Array:
	var seats := []
	var count := int(spec.turret_slots)
	if count == 0 or not body.has_area():
		return seats
	var deck: Array = Fittings.DECK[spec.id]
	var zoom := body.size.x/float(deck[0])
	var pitch := float(deck[2])*zoom
	var y := body.position.y+float(deck[1])*zoom
	var i := 0
	while i < count:
		var id := String(mounts[i]) if i < mounts.size() else ""
		var span := int(guns[id].slots_required) if id else 1
		var x := body.get_center().x + pitch*(i+(span-count)*.5)
		var axis := Vector2(x,y)
		var key := ""
		if spec.role == "armor":
			key = "%s/%d/%s" % [spec.id,span,Profiles.kind(id) if id else "empty"]
		elif id:
			key = spec.id + "/" + Profiles.adapter(id)
		var rise := float(Fittings.REGIONS[key+"/0"][6])*zoom if key else 0.0
		var seat := axis - Vector2(0,rise)
		var height := 0.0
		var bounds := Rect2(axis-Vector2(0,rise+5*zoom),Vector2(0,rise+5*zoom))
		if id:
			# Split the interval off-centre to preserve the barrel overhang.
			var left := minf(x-body.position.x,pitch*(span*.5-.1))-2*zoom
			var right := minf(body.end.x-x,pitch*(span*.5+.1))-2*zoom
			var desired := minf(84*zoom, body.size.x/float(spec.length)*(15+5*span))
			height = fitted_height(id,left,right,desired)
			var part: Array = PARTS[id]
			var crop: Rect2 = part[1]
			var scale := height/crop.size.y
			var rise_px := float(part[4]) if part.size() > 4 else crop.size.y
			bounds = Rect2(seat+Vector2((crop.position.x-part[2])*scale,-rise_px*scale),crop.size*scale)
		seats.append({"key":key,"id":id,"zoom":zoom,"axis":axis,"seat":seat,"height":height,"bounds":bounds})
		i += span
	return seats


static func extent(body: Rect2, seats: Array) -> Rect2:
	for s: Dictionary in seats:
		body = body.merge(s.bounds)
	return body


static func paint(c: CanvasItem, seats: Array, tint := Color.WHITE) -> void:
	for s: Dictionary in seats:
		if s.key.is_empty():
			_layer(c,"lid",s.axis,s.zoom,tint)
			continue
		_layer(c,s.key+"/0",s.axis,s.zoom,tint)
		if not s.id.is_empty():
			mount(c,s.id,s.seat,s.height,tint)
		_layer(c,s.key+"/1",s.axis,s.zoom,tint)

# Thin continuous girders on a passenger roof. The deck takes the whole
# fitting, while its two load paths land at the outside seat centres.
# Nothing in this draw path changes the factory slot or order of a consist.
static func mu_geometry(id: String, pitch: float, scale: float, room: float) -> Dictionary:
	var n := int(Profiles.ADAPTERS[id][1])
	var key := "wagon_3slot/" + Profiles.adapter(id)
	var plate: Array = Fittings.REGIONS[key+"/0"]
	var half := n * pitch * 0.475
	var limit := float([0,96,118,146][n]) * scale
	var width := minf(half*2.0, float([0,223,449,714][n])*scale)
	# On the small workshop preview a tall radar must stay under the title.
	var z := minf(width/(0.5*float(plate[2])),room*0.27/float(plate[6]))
	var rise := float(plate[6])*z
	var height := fitted_height(id,half,half,minf(limit,room-rise))
	var a: Array = PARTS[id]
	var foot: float = height*float(a[3])/a[1].size.y
	# The plate lip in front of a low hangar must not hide its hinges.
	if Profiles.fixed(id):
		z = minf(z, (foot+scale*60.0)/(0.5*float(plate[2])))
		rise = float(plate[6])*z
	width = 0.5*float(plate[2])*z
	return {"key":key, "zoom":z, "rise":rise, "width":width, "height":height, "feet":n}


static func mu_adapter(c: CanvasItem, id: String, axis: Vector2, pitch: float, scale: float, flip: int, room: float, series: String) -> bool:
	if not Profiles.ADAPTERS.has(id):
		return false
	var geo := mu_geometry(id,pitch,scale,room)
	var colour: Array = Profiles.COACH[series]
	var half: float = geo.width*0.48
	var depth := 7.0*scale
	# Bond the flanged steel beam to the roof and let the front apron wrap
	# over it, retaining the door stripe of the host set.
	var edge := Color("#282727")
	var lip: Color = colour[2]
	c.draw_rect(Rect2(axis + Vector2(-half,-depth),Vector2(2*half,depth*1.6)),edge)
	_layer(c,geo.key+"/0",axis,geo.zoom,Color.WHITE)
	c.draw_set_transform(axis-Vector2(0,geo.rise),0.0,Vector2(-flip,1))
	mount(c,id,Vector2.ZERO,geo.height,Color.WHITE.lerp(lip,0.10))
	c.draw_set_transform(Vector2.ZERO)
	_layer(c,geo.key+"/1",axis,geo.zoom,Color.WHITE.lerp(lip,0.16))
	var y := axis.y - 2.0*scale
	var left := axis.x - half + 2*scale
	var right := axis.x + half - 2*scale
	c.draw_line(Vector2(left,y-depth*.8),Vector2(right,y-depth*.8),lip.lightened(.23),scale,true)
	c.draw_line(Vector2(left,y-depth*.35),Vector2(right,y-depth*.35),colour[0],depth*.68,true)
	for side in [-1.0,1.0]:
		var x: float = axis.x + side*(half-10*scale)
		var brace := Rect2(x-4*scale,y-depth*1.46,8*scale,depth*1.9)
		c.draw_rect(brace,edge)
		c.draw_rect(brace.grow(-scale),lip.darkened(.14))
		c.draw_circle(brace.get_center(),1.5*scale,lip.lightened(.52),true,-1,true)
		var tick := Vector2(x-side*8*scale,y-depth*.32)
		c.draw_line(tick,tick-Vector2(side*10*scale,0),colour[1],depth*.51)
	return true
