extends RefCounted

const CLASSIC := preload("res://assets/ui/foundry/engines_top1.png")
const MODERN := preload("res://assets/ui/foundry/engines_top2.png")
const FOUNDRY := preload("res://assets/ui/foundry/steam_diesel_top.png")
const ELECTRIC := preload("res://assets/ui/foundry/electric_top.png")

# Painted roof bounds, followed by the original frame-zero body footprint (in world pixels).
# Match the baked shadows, cab centre and coupler positions at each of the 64 headings.
const PARTS := {
	"loco_saddle": [CLASSIC, Rect2(34, 81, 616, 170), Vector2(98, 34)],
	"loco_frog": [CLASSIC, Rect2(725, 79, 773, 173), Vector2(122, 36)],
	"loco_rhino": [CLASSIC, Rect2(30, 325, 629, 181), Vector2(130, 44)],
	"loco_express": [ELECTRIC, Rect2(8, 728, 438, 99), Vector2(146, 33)],
	"loco_wren": [CLASSIC, Rect2(49, 569, 495, 169), Vector2(78, 36)],
	"loco_foundry": [CLASSIC, Rect2(623, 570, 865, 170), Vector2(120, 40)],
	"loco_merlin": [CLASSIC, Rect2(25, 811, 566, 170), Vector2(130, 38)],
	"loco_titan": [CLASSIC, Rect2(636, 810, 868, 168), Vector2(164, 40)],
	"loco_badger": [MODERN, Rect2(65, 55, 595, 201), Vector2(92, 38)],
	"loco_pine": [MODERN, Rect2(749, 72, 767, 180), Vector2(128, 40)],
	"loco_comet": [MODERN, Rect2(15, 325, 722, 168), Vector2(110, 38)],
	"loco_arrow": [MODERN, Rect2(747, 327, 779, 163), Vector2(136, 38)],
	"loco_harrier": [ELECTRIC, Rect2(552, 728, 450, 120), Vector2(150, 40)],
	"loco_tide": [MODERN, Rect2(747, 560, 770, 157), Vector2(118, 38)],
	"loco_basalt": [MODERN, Rect2(11, 787, 719, 171), Vector2(140, 41)],
	"loco_stride": [MODERN, Rect2(747, 788, 778, 169), Vector2(146, 40)],
	"loco_c11": [FOUNDRY, Rect2(8, 8, 264, 108), Vector2(88, 36)],
	"loco_js": [FOUNDRY, Rect2(552, 8, 390, 114), Vector2(130, 38)],
	"loco_d51": [FOUNDRY, Rect2(8, 152, 354, 111), Vector2(118, 37)],
	"loco_br52": [FOUNDRY, Rect2(552, 152, 396, 114), Vector2(132, 38)],
	"loco_p36": [FOUNDRY, Rect2(8, 296, 417, 117), Vector2(139, 39)],
	"loco_j611": [FOUNDRY, Rect2(552, 296, 453, 117), Vector2(151, 39)],
	"loco_ad60": [FOUNDRY, Rect2(8, 440, 462, 123), Vector2(154, 41)],
	"loco_bigboy": [FOUNDRY, Rect2(552, 440, 522, 126), Vector2(174, 42)],
	"loco_tem18": [FOUNDRY, Rect2(8, 584, 294, 111), Vector2(98, 37)],
	"loco_dd51": [FOUNDRY, Rect2(552, 584, 324, 111), Vector2(108, 37)],
	"loco_f7": [FOUNDRY, Rect2(8, 728, 321, 114), Vector2(107, 38)],
	"loco_v200": [FOUNDRY, Rect2(552, 728, 363, 114), Vector2(121, 38)],
	"loco_df11": [FOUNDRY, Rect2(8, 872, 417, 114), Vector2(139, 38)],
	"loco_class66": [FOUNDRY, Rect2(552, 872, 414, 117), Vector2(138, 39)],
	"loco_es44": [FOUNDRY, Rect2(8, 1016, 450, 123), Vector2(150, 41)],
	"loco_te116": [FOUNDRY, Rect2(552, 1016, 516, 120), Vector2(172, 40)],
	"loco_ce68": [ELECTRIC, Rect2(8, 8, 402, 114), Vector2(134, 38)],
	"loco_ss1": [ELECTRIC, Rect2(552, 8, 393, 117), Vector2(131, 39)],
	"loco_ef81": [ELECTRIC, Rect2(8, 152, 369, 111), Vector2(123, 37)],
	"loco_bb7200": [ELECTRIC, Rect2(552, 152, 345, 114), Vector2(115, 38)],
	"loco_br103": [ELECTRIC, Rect2(8, 296, 417, 117), Vector2(139, 39)],
	"loco_gg1": [ELECTRIC, Rect2(552, 296, 447, 120), Vector2(149, 40)],
	"loco_ss4g": [ELECTRIC, Rect2(8, 440, 501, 123), Vector2(167, 41)],
	"loco_ep20": [ELECTRIC, Rect2(552, 440, 432, 117), Vector2(144, 39)],
	"loco_taurus": [ELECTRIC, Rect2(8, 584, 393, 114), Vector2(131, 38)],
	"loco_dm3": [ELECTRIC, Rect2(552, 584, 528, 126), Vector2(176, 42)],
}


static func draw(c: CanvasItem, id: String, pos: Vector2, angle: float, tint: Color, factor: float) -> void:
	var part: Array = PARTS[id]
	var size: Vector2 = part[2] * factor
	c.draw_set_transform(pos, angle)
	c.draw_texture_rect_region(part[0], Rect2(-size * 0.5, size), part[1], tint)
	c.draw_set_transform(Vector2.ZERO)
