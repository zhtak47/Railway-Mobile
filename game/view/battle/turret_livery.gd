extends RefCounted

# The rack uses these enamel colours for its family index.
const COLORS := {
	"护卫":Color("#d8b352"),"主炮":Color("#c28656"),"防空":Color("#73bbcb"),
	"重炮":Color("#bf735e"),"攻坚":Color("#ebca86"),"控场":Color("#ae9acc"),
	"勤务":Color("#89c09c"),"追击":Color("#d29861")
}
const TOP := preload("res://assets/ui/foundry/turrets_top.png")
const RAIL_TOP := preload("res://assets/ui/arm64/top.png")
const Metal := preload("res://view/battle/metal_response.gd")
# One overhead painting per model: art bounds, bearing centre X in the sheet,
# transverse size in world units. Rotation is around the bearing, not the muzzle.
const PARTS := {
	"turret_mg": [Rect2(17, 30, 226, 139), 99, 34],
	"turret_cannon": [Rect2(273, 28, 222, 141), 355, 39],
	"turret_flak": [Rect2(526, 28, 227, 140), 610, 36],
	"turret_twin_cannon": [Rect2(780, 32, 239, 130), 863, 39],
	"turret_bunker_buster": [Rect2(1052, 31, 193, 137), 1126, 41],
	"turret_heavy_howitzer": [Rect2(1282, 15, 248, 166), 1384, 47],
	"turret_wren": [Rect2(10, 201, 233, 143), 99, 30],
	"turret_escort": [Rect2(265, 201, 234, 138), 358, 36],
	"turret_tail": [Rect2(515, 206, 238, 130), 602, 34],
	"turret_shard": [Rect2(770, 216, 262, 110), 868, 34],
	"turret_star": [Rect2(1043, 198, 214, 145), 1125, 43],
	"turret_kite": [Rect2(1281, 200, 246, 140), 1376, 35],
	"turret_wind": [Rect2(10, 373, 234, 136), 103, 36],
	"turret_cloud": [Rect2(267, 364, 221, 155), 356, 39],
	"turret_anvil": [Rect2(516, 363, 249, 150), 611, 43],
	"turret_hammer": [Rect2(785, 370, 221, 141), 872, 45],
	"turret_echo": [Rect2(1030, 373, 229, 137), 1118, 42],
	"turret_demolisher": [Rect2(1283, 363, 245, 158), 1373, 42],
	"turret_quarry": [Rect2(10, 551, 236, 127), 103, 39],
	"turret_breaker": [Rect2(268, 544, 232, 140), 365, 43],
	"turret_beacon": [Rect2(527, 545, 232, 139), 621, 37],
	"turret_signal": [Rect2(780, 549, 226, 134), 871, 33],
	"turret_jam": [Rect2(1030, 546, 236, 140), 1118, 37],
	"turret_shunt": [Rect2(1286, 544, 241, 140), 1379, 37],
	"turret_link": [Rect2(10, 704, 240, 141), 101, 40],
	"turret_medic": [Rect2(1030, 881, 230, 119), 1125, 32],
	"turret_patch": [Rect2(514, 715, 243, 124), 606, 37],
	"turret_dynamo": [Rect2(771, 710, 245, 129), 875, 37],
	"turret_rescue": [Rect2(1031, 714, 237, 124), 1126, 38],
	"turret_drum": [Rect2(1286, 709, 240, 136), 1379, 34],
	"turret_rivet": [Rect2(9, 870, 235, 142), 97, 38],
	"turret_pace": [Rect2(265, 875, 231, 132), 354, 40],
	"turret_hunter": [Rect2(514, 884, 243, 114), 609, 33],
	"turret_bell": [Rect2(769, 873, 241, 139), 858, 33],
	"turret_wr6": [Rect2(4, 4, 474, 161), 237, 38, 85],
	"turret_jf1": [Rect2(556, 4, 430, 326), 719, 29, 167],
	"turret_qc2": [Rect2(1108, 4, 321, 327), 1244.33, 35, 167],
	"turret_qy2": [Rect2(1660, 4, 478, 319), 1819.1, 29, 163.1],
	"turret_pt9": [Rect2(2212, 4, 478, 225), 2335.66, 29, 116.06],
	"turret_pc3": [Rect2(4, 356, 467, 326), 159.32, 29, 511.32],
	"turret_ph2": [Rect2(556, 356, 478, 306), 753.87, 35, 508.97],
	"turret_ps6": [Rect2(1108, 356, 397, 326), 1258.72, 29, 510.15],
	"turret_wj2": [Rect2(1660, 356, 473, 186), 1889, 35, 447],
	"turret_pg16": [Rect2(2212, 356, 455, 326), 2375, 29, 519],
	"turret_pk3": [Rect2(4, 708, 381, 326), 167, 35, 871],
	"turret_jg4": [Rect2(556, 708, 325, 254), 710, 35, 835],
	"turret_tl3": [Rect2(1108, 708, 478, 175), 1333.6, 38, 795.49],
	"turret_hj4": [Rect2(1660, 708, 478, 284), 1899, 35, 844.02],
	"turret_pm8": [Rect2(2212, 708, 326, 326), 2375, 29, 871],
	"turret_xf6": [Rect2(4, 1060, 473, 176), 239, 38, 1148],
	"turret_xf2": [Rect2(556, 1060, 478, 312), 795, 35, 1215.8],
	"turret_xf8": [Rect2(1108, 1060, 474, 327), 1344.6, 35, 1223],
	"turret_pz7": [Rect2(1660, 1060, 478, 269), 1792, 29, 1194.31],
	"turret_pj6": [Rect2(2212, 1060, 455, 226), 2340, 35, 1171],
	"turret_wb6": [Rect2(4, 1412, 469, 196), 234, 35, 1510],
	"turret_wd2": [Rect2(556, 1412, 340, 212), 729, 29, 1515],
	"turret_wr9": [Rect2(1108, 1412, 418, 203), 1282, 29, 1516],
	"turret_wr2": [Rect2(1660, 1412, 350, 269), 1838, 29, 1545],
	"turret_wr3": [Rect2(2212, 1412, 423, 261), 2419, 35, 1542],
	"turret_qd4": [Rect2(4, 1764, 417, 191), 117, 29, 1837],
	"turret_qz5": [Rect2(556, 1764, 426, 207), 686, 29, 1866],
	"turret_pf2": [Rect2(1108, 1764, 409, 243), 1263, 29, 1883],
	"turret_pd2": [Rect2(1660, 1764, 458, 224), 1813, 29, 1874],
	"turret_zd7": [Rect2(2212, 1764, 462, 212), 2369, 35, 1874],
}


# Enamel at the cab, independent of the model on the workshop rack.
const CAB := {
	"loco_saddle":"44474d", "loco_frog":"42596b", "loco_rhino":"646443", "loco_express":"63a4b3",
	"loco_wren":"414e3b", "loco_foundry":"414347", "loco_merlin":"354d64", "loco_titan":"43474c",
	"loco_badger":"883e36", "loco_pine":"31493b", "loco_comet":"944534", "loco_arrow":"44546a",
	"loco_harrier":"2d4663", "loco_tide":"365777", "loco_basalt":"344e67", "loco_stride":"99938e",
	# New steam: main enamel of the cab/casing; brass, red rims and lining stay
	# protected by the warm-pixel skip in cab_texture().
	"loco_c11":"344c40", "loco_js":"3a3d42", "loco_d51":"3e4145", "loco_br52":"606a67",
	"loco_p36":"47685a", "loco_j611":"34363c", "loco_ad60":"3c3d40", "loco_bigboy":"484e57",
	# New diesel: cab enamel to match the fitted gunhouse.
	"loco_tem18":"2e5c9c", "loco_dd51":"b2483f", "loco_f7":"c7773d", "loco_v200":"74343e",
	"loco_df11":"d5d6cf", "loco_class66":"27466f", "loco_es44":"c47a32", "loco_te116":"3e8078",
	# New electric: cab enamel keyed to each locomotive's primary livery.
	"loco_ce68":"4d5534", "loco_ss1":"214e3d", "loco_ef81":"a12e3a", "loco_bb7200":"9da2a3",
	"loco_br103":"d9caa8", "loco_gg1":"5e2231", "loco_ss4g":"2b5a8d", "loco_ep20":"888e93",
	"loco_taurus":"bc3b2d", "loco_dm3":"7b4730",
}
static var _painted := {}
static var _blanks := {}


# Only the small fitted part is cached. Preserve original alpha, brass and bare steel.
static func cab_texture(host: String, sheet: Texture2D, src: Rect2, pivot_x: float) -> Texture2D:
	if not CAB.has(host):
		return sheet
	var key := [sheet, src]
	if _painted.has(key) and _painted[key].has(host):
		return _painted[key][host]
	if not _blanks.has(key):
		var atlas := sheet.get_image()
		if atlas == null or (atlas.is_compressed() and atlas.decompress() != OK):
			return sheet
		_blanks[key] = atlas.get_region(Rect2i(src))
		_painted[key] = {}
	var surface: Image = _blanks[key].duplicate()
	var paint := Color.from_string(CAB[host], Color.WHITE)
	var strength := clampf(paint.get_luminance() / 0.33, 0.84, 1.24)
	# The top sheets catch a broader skylight than the side panels.
	if sheet == TOP and host in ["loco_harrier", "loco_comet", "loco_merlin", "loco_frog", "loco_tide"]:
		strength *= 0.84
	var tone := paint * (strength / paint.get_luminance())
	var edge := pivot_x - src.position.x + src.size.y * (0.52 if sheet == TOP else 0.73)
	for x in mini(ceili(edge + 12.0), surface.get_width()):
		var mask := 1.0 - smoothstep(edge - 8.0, edge + 12.0, x)
		for y in surface.get_height():
			var c := surface.get_pixel(x, y)
			if c.a < 0.03 or (c.r > c.g * 1.22 and c.g > c.b * 1.16):
				continue
			var light := c.get_luminance()
			var weight := mask * smoothstep(0.055, 0.17, light) * (1.0 - smoothstep(0.44, 0.83, light))
			var enamel := tone * light
			enamel.a = c.a
			surface.set_pixel(x, y, c.lerp(enamel, weight * 0.93))
	surface.generate_mipmaps()
	var variant := ImageTexture.create_from_image(surface)
	_painted[key][host] = variant
	return variant


static func make(id: String) -> Dictionary:
	var part: Array = PARTS[id]
	var bounds: Rect2 = part[0]
	var source := bounds.grow(2.0)
	var pivot := Vector2(float(part[1]), float(part[3]) if part.size() > 3 else bounds.get_center().y)
	var ratio := float(part[2]) / bounds.size.y
	var dest := Rect2((source.position - pivot) * ratio, source.size * ratio)
	return {"id":id, "sheet":RAIL_TOP if part.size() > 3 else TOP, "source":source, "dest":dest, "radius":float(part[2])*0.46, "pivot_x":pivot.x}


# At driving scale the original brass dome reads as a round vent. Show
# the folded shield, receiver and muzzle on the same moving pivot.
static func _roof_mg(c: CanvasItem, trim: Dictionary, tint: Color) -> void:
	var lip: float = trim.dest.end.x - 2.0*trim.dest.size.x/trim.source.size.x
	var black := Color("#161b1e")*tint
	c.draw_texture_rect_region(TOP,Rect2(-9,-9,17,18),Rect2(49,224,103,100),Color("#949eac")*tint)
	c.draw_rect(Rect2(1,-2,lip-1,4.6),black)
	c.draw_rect(Rect2(3,-1.3,lip-4,1.7),Color("#9ba4a0")*tint)
	c.draw_rect(Rect2(lip-5,-2.5,5,5.5),black)
	c.draw_rect(Rect2(lip-4,-2.5,3,1.5),Color("#bcb89d")*tint)
	c.draw_rect(Rect2(-7,-4,15,9),black)
	c.draw_rect(Rect2(-6,-3,12,5),Color("#7e8175")*tint)
	c.draw_rect(Rect2(-7,4,9,4),Color("#484332")*tint)
	preload("res://view/battle/field_kit.gd").stroke(c,Vector2(5,-8),Vector2(9,-4),Color("#d3bb8c")*tint,2.3,true)
	preload("res://view/battle/field_kit.gd").stroke(c,Vector2(5,8),Vector2(9,4),Color("#a3906c")*tint,2.3,true)


static func draw_top(c: CanvasItem, trim: Dictionary, p: Vector2, heading: float, scale: float, tint: Color, host := "", kick := 0.0, sun := Vector3(0,0,-1), materials := true) -> void:
	var sheet: Texture2D = trim.get("sheet",TOP)
	var radius := float(trim.radius) * scale
	# The contact footprint stays seated at the bearing. When there is sun,
	# the upper assembly gets a separate displaced shadow; F9 keeps the legacy
	# offset/alpha so the original painting is unchanged.
	var shadows := Metal.turret_shadow_plan(trim, sun, scale)
	for sh: Dictionary in shadows:
		if bool(sh.get("silhouette", false)):
			continue
		var shade: Color = sh.color
		preload("res://view/battle/field_kit.gd").spot(c,p + sh.offset, float(sh.radius),
			Color(shade.r, shade.g, shade.b, shade.a * tint.a), true, -1.0, true)
	# The bearing stays on the deck while the upper painting settles.
	if kick > 0.0:
		preload("res://view/battle/field_kit.gd").spot(c,p, radius * 0.93, Color(0.18, 0.17, 0.14, tint.a), true, -1.0, true)
		c.draw_arc(p, radius * 0.88, PI, TAU * 0.94, 20, Color(0.67, 0.60, 0.46, tint.a * 0.72), 1.4, true)
		p -= Vector2.from_angle(heading) * kick * scale
	for sh: Dictionary in shadows:
		if not bool(sh.get("silhouette", false)):
			continue
		var art_shade: Color = sh.color
		c.draw_set_transform(p + sh.offset, heading, Vector2.ONE * scale)
		c.draw_texture_rect_region(sheet, trim.dest, trim.source,
			Color(art_shade.r, art_shade.g, art_shade.b, art_shade.a * tint.a))
	c.draw_set_transform(p, heading, Vector2.ONE * scale)
	var skin := cab_texture(host, sheet, trim.source, trim.pivot_x)
	if host == "mu" and trim.id == "turret_wren":
		_roof_mg(c,trim,tint)
	elif skin == sheet:
		c.draw_texture_rect_region(sheet, trim.dest, trim.source, tint)
	else:
		c.draw_texture_rect(skin, trim.dest, false, tint)
	# Directional metal response is a soft rim overlay in turret-local space.
	# The revocable asset whitelist omits it without touching the gunhouse art.
	Metal.draw_plan(c, Metal.turret_plan(trim, heading, sun, materials), p, heading, scale, tint)
	c.draw_set_transform(Vector2.ZERO)
