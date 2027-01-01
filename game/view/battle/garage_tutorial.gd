extends Control

const Kit := preload("res://view/battle/field_kit.gd")
const Portraits := preload("res://assets/field/crew_portraits.png")


func setup(game) -> void:
	position = Vector2(364, 122)
	size = Vector2(468, 90)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var close := Button.new()
	close.position = Vector2(365,6)
	close.size = Vector2(97,34)
	close.focus_mode = Control.FOCUS_NONE
	close.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close.text = "收起  Enter"
	close.add_theme_font_override("font", Kit.font())
	close.add_theme_font_size_override("font_size", 14)
	close.add_theme_color_override("font_color", Color("#ff973f"))
	close.add_theme_color_override("font_hover_color", Color("#ffd0a0"))
	close.add_theme_color_override("font_pressed_color", Color("#ffb15c"))
	for state in ["normal","hover","pressed"]:
		close.add_theme_stylebox_override(state,StyleBoxEmpty.new())
	close.pressed.connect(game.toggle_tutorial)
	add_child(close)
	hide()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("#0e1820f5"))
	draw_rect(Rect2(0,0,3,90),Color("#ff973f"))
	draw_texture_rect_region(Portraits,Rect2(8,7,76,76),Rect2(Vector2.ZERO,Portraits.get_size()*0.5))
	var ready: bool = get_parent().quote.can_depart
	draw_string(Kit.font(true),Vector2(98,31),"车已编好，点右下角「出发」。" if ready else "请先检查编组。",HORIZONTAL_ALIGNMENT_LEFT,-1,17,Kit.PAPER)
	if not ready:
		draw_string(Kit.font(),Vector2(98,65),"按 E 进军备库，检查牵引和军费。",HORIZONTAL_ALIGNMENT_LEFT,-1,17,Kit.MUTED)
		return
	_key(98,"D","加挡")
	_key(181,"A","减挡")
	_key(264,"0","制动")
	_key(347,"空格","急停")


func _key(x: int, key: String, action: String) -> void:
	var width := 46 if key == "空格" else 25
	Kit.tab_plate(self, Rect2(x,49,width,24), Color(Kit.GOLD,.08), Color(Kit.GOLD,.65), 4)
	draw_string(Kit.font(true),Vector2(x,66),key,HORIZONTAL_ALIGNMENT_CENTER,width,14,Kit.GOLD)
	draw_string(Kit.font(),Vector2(x+width+6,67),action,HORIZONTAL_ALIGNMENT_LEFT,-1,16,Kit.PAPER)
