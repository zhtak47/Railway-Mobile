extends ColorRect

const Colors = preload("res://view/battle/day_colors.gd")
var _grade := ShaderMaterial.new()

func _init() -> void:
	name = "Daylight"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_as_relative = false
	z_index = 71
	_grade.shader = preload("res://view/battle/day_grade.gdshader")
	material = _grade
	hide()

func apply(hour: float, salt: bool, cloud: float, enabled: bool, lights: bool) -> void:
	visible = enabled and not is_equal_approx(hour,12.0)
	if not visible:
		return
	var c := Colors.sample(hour,salt,cloud)
	_grade.set_shader_parameter("night",c.night)
	_grade.set_shader_parameter("sun",c.sun)
	_grade.set_shader_parameter("lit",c.window if lights else 0.0)
	_grade.set_shader_parameter("coast",1.0 if salt else 0.0)
	_grade.set_shader_parameter("shade_rgb",_rgb(c.shadow))
	_grade.set_shader_parameter("sky_rgb",_rgb(c.sky))
	_grade.set_shader_parameter("warm_rgb",_rgb(c.tint))

static func _rgb(color: Color) -> Vector3:
	return Vector3(color.r,color.g,color.b)

