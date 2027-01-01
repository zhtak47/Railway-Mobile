extends RefCounted

const CLASSIC := preload("res://assets/ui/foundry/engines_1.png")
const MODERN := preload("res://assets/ui/foundry/engines_2.png")
const FOUNDRY := preload("res://assets/ui/foundry/steam_diesel_side.png")
const ELECTRIC := preload("res://assets/ui/foundry/electric_side.png")

# Atlas, silhouette (legacy crops include a two-pixel gutter), and the painted roof mount in atlas pixels.
const PARTS := {
	"loco_saddle": [CLASSIC, Rect2(42, 10, 617, 241), Vector2(155, 26)],
	"loco_frog": [CLASSIC, Rect2(724, 13, 787, 234), Vector2(1161, 45)],
	"loco_rhino": [CLASSIC, Rect2(28, 300, 653, 212), Vector2(481, 335)],
	"loco_express": [ELECTRIC, Rect2(8, 2088, 1492, 422), Vector2(1060, 2181)],
	"loco_wren": [CLASSIC, Rect2(97, 529, 451, 232), Vector2(182, 555)],
	"loco_foundry": [CLASSIC, Rect2(656, 543, 852, 213), Vector2(947, 569)],
	"loco_merlin": [CLASSIC, Rect2(9, 800, 615, 211), Vector2(89, 811)],
	"loco_titan": [CLASSIC, Rect2(643, 805, 888, 204), Vector2(728, 823)],
	"loco_badger": [MODERN, Rect2(108, 2, 534, 255), Vector2(520, 73)],
	"loco_pine": [MODERN, Rect2(762, 34, 759, 218), Vector2(1231, 39)],
	"loco_comet": [MODERN, Rect2(11, 284, 734, 226), Vector2(447, 291)],
	"loco_arrow": [MODERN, Rect2(764, 289, 762, 219), Vector2(1269, 294)],
	"loco_harrier": [ELECTRIC, Rect2(1544, 2088, 1508, 447), Vector2(2705, 2198)],
	"loco_tide": [MODERN, Rect2(773, 532, 753, 228), Vector2(1261, 563)],
	"loco_basalt": [MODERN, Rect2(7, 778, 729, 240), Vector2(460, 820)],
	"loco_stride": [MODERN, Rect2(758, 781, 769, 237), Vector2(1223, 818)],
	"loco_c11": [FOUNDRY, Rect2(8, 8, 669, 253), Vector2(176, 17)],
	"loco_js": [FOUNDRY, Rect2(1288, 8, 856, 252), Vector2(1592, 30)],
	"loco_d51": [FOUNDRY, Rect2(8, 312, 808, 234), Vector2(284, 328)],
	"loco_br52": [FOUNDRY, Rect2(1288, 312, 890, 234), Vector2(1605, 323)],
	"loco_p36": [FOUNDRY, Rect2(8, 616, 1240, 256), Vector2(451, 623)],
	"loco_j611": [FOUNDRY, Rect2(1288, 616, 1246, 237), Vector2(1741, 624)],
	"loco_ad60": [FOUNDRY, Rect2(8, 920, 1226, 245), Vector2(426, 938)],
	"loco_bigboy": [FOUNDRY, Rect2(1288, 920, 1245, 238), Vector2(1658, 943)],
	"loco_tem18": [FOUNDRY, Rect2(8, 1224, 702, 284), Vector2(194, 1239)],
	"loco_dd51": [FOUNDRY, Rect2(1288, 1224, 749, 277), Vector2(1663, 1233)],
	"loco_f7": [FOUNDRY, Rect2(8, 1528, 696, 251), Vector2(506, 1550)],
	"loco_v200": [FOUNDRY, Rect2(1288, 1528, 767, 253), Vector2(1940, 1551)],
	"loco_df11": [FOUNDRY, Rect2(8, 1832, 1229, 275), Vector2(1088, 1852)],
	"loco_class66": [FOUNDRY, Rect2(1288, 1832, 1229, 261), Vector2(2405, 1841)],
	"loco_es44": [FOUNDRY, Rect2(8, 2136, 1231, 267), Vector2(1040, 2146)],
	"loco_te116": [FOUNDRY, Rect2(1288, 2136, 1228, 228), Vector2(2411, 2155)],
	"loco_ce68": [ELECTRIC, Rect2(8, 8, 1168, 314), Vector2(590, 71)],
	"loco_ss1": [ELECTRIC, Rect2(1544, 8, 1169, 317), Vector2(2607, 86)],
	"loco_ef81": [ELECTRIC, Rect2(8, 424, 1158, 300), Vector2(1057, 502)],
	"loco_bb7200": [ELECTRIC, Rect2(1544, 424, 1166, 264), Vector2(2591, 492)],
	"loco_br103": [ELECTRIC, Rect2(8, 840, 1190, 317), Vector2(1036, 925)],
	"loco_gg1": [ELECTRIC, Rect2(1544, 840, 1218, 294), Vector2(2154, 897)],
	"loco_ss4g": [ELECTRIC, Rect2(8, 1256, 1237, 262), Vector2(1145, 1326)],
	"loco_ep20": [ELECTRIC, Rect2(1544, 1256, 1210, 264), Vector2(2617, 1321)],
	"loco_taurus": [ELECTRIC, Rect2(8, 1672, 1118, 397), Vector2(941, 1795)],
	"loco_dm3": [ELECTRIC, Rect2(1544, 1672, 1500, 351), Vector2(2844, 1766)],
}


static func seat(id: String) -> Vector2:
	var row: Array = PARTS[id]
	var src: Rect2 = row[1]
	var mount: Vector2 = row[2]
	return (mount - src.position) / src.size


static func draw(c: CanvasItem, id: String, box: Rect2, tint: Color, floor_align: bool) -> Rect2:
	var row: Array = PARTS[id]
	var src: Rect2 = row[1]
	var size := src.size * minf(box.size.x / src.size.x, box.size.y / src.size.y)
	var dest := Rect2(box.get_center() - size * 0.5, size)
	if floor_align:
		dest.position.y = box.end.y - size.y
	c.draw_texture_rect_region(row[0], dest, src, tint)
	return dest
