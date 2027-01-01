extends Node2D
## One additive draw pass, after world grading and before instruments.
const Lamps := preload("res://view/battle/train_lights.gd")
var sim
var campaign: Node2D
const AMBER := Color(1.0,.65,.28)
const WARM := Color(1.0,.84,.53)
var _add := CanvasItemMaterial.new()
var _mask:ShaderMaterial
var strength := 0.0
var reduced := false

func _init() -> void:
	name = "CabLights"
	z_as_relative = false
	z_index = 72
	_add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = _add
	hide()

func refresh(world, amount:float, low:bool) -> void:
	sim = world
	strength = amount
	reduced = low
	visible = strength > 0.0
	if visible:
		var pass_material:Material = _add
		if campaign!=null and sim.bundle.level.id=="level_02_salt":
			var centre:Vector2 = sim.graph.nodes.C.pos
			var rig := get_canvas_transform()*Rect2(centre-Vector2(388,388),Vector2(776,776))
			if rig.intersects(get_viewport_rect()):
				if _mask==null:
					_mask = ShaderMaterial.new()
					_mask.shader = preload("res://view/battle/gantry_light.gdshader")
					_mask.set_shader_parameter("gantry",preload("res://assets/salt/crane.svg"))
				_mask.set_shader_parameter("corner",rig.position)
				_mask.set_shader_parameter("extent",rig.size)
				pass_material = _mask
		if material!=pass_material: material=pass_material
		queue_redraw()

func _draw() -> void:
	if campaign != null:
		var view := (get_canvas_transform().affine_inverse()*get_viewport_rect()).grow(100)
		if sim.bundle.level.get("grand",false):
			_valley(view)
		elif sim.bundle.level.id=="level_02_salt":
			_port(view)
		if sim.phase=="playing":
			for car:Dictionary in sim.player.cars:
				if car.catalog_id=="mission_passenger" and car.hp>0 and view.has_point(car.pos):
					_coach(car)
	var soft:bool = campaign!=null and not reduced and campaign.effect_policy.soft_beams
	Lamps.draw(self,sim,strength,reduced,campaign,soft)

# The coach has a continuous roof with two narrow rows of recessed windows.
func _coach(car:Dictionary) -> void:
	draw_set_transform(car.pos,car.angle)
	for side in [-1,1]:
		for i in 10:
			var at := Vector2((i-4.5)*10.0,side*14.0)
			var power := .18 if (i+side+2)%4==0 else .47
			draw_rect(Rect2(at-Vector2(3,1),Vector2(6,2)),Color(AMBER,strength*power))
			if not reduced:
				_glow(at+Vector2(0,side*3),AMBER,13,power*.32)
	draw_set_transform(Vector2.ZERO)

func _glow(p:Vector2, col:Color, radius:float, power:float) -> void:
	if reduced:
		radius *= .54
	draw_texture_rect(Lamps.glow_texture(), Rect2(p-Vector2.ONE*radius,Vector2.ONE*radius*2),false,
			Color(col,power*strength))

func _lamp(p:Vector2,col:Color,span:=60.) -> void:
	_glow(p,col,span,.34)
	_glow(p,col,15,.8)
	draw_rect(Rect2(p-Vector2(2.4,1.7),Vector2(4.8,3.4)),Color(col,.96*strength))

func _valley(view:Rect2) -> void:
	for site:Dictionary in sim.bundle.level.landmarks:
		var p := Vector2(site.pos[0],site.pos[1])
		if site.id=="home":
			var yard := p - Vector2(704,450)
			if not view.intersects(Rect2(yard-Vector2(160,0),Vector2(1600,864))):
				continue
			for mast in preload("res://view/battle/field_home.gd").FLOODLIGHTS:
				var mount := yard+Vector2(mast[0],mast[1])
				if not view.has_point(mount):
					continue
				_glow(mount+Vector2(0,20),AMBER,121,.32)
				for dx in [-7,0,7]:
					_lamp(mount+Vector2(dx,0),WARM,36)
			for pt in preload("res://view/battle/field_home.gd").PLATFORM_LIGHTS:
				_lamp(yard+Vector2(pt[0],pt[1]),AMBER,30)
			# Two workshop skylights on the painted apron.
			for pt in preload("res://view/battle/field_home.gd").WINDOWS:
				var pane := yard+Vector2(pt[0],pt[1])
				_glow(pane,AMBER,55,.40)
				for dx in [-8,0,8]:
					draw_rect(Rect2(pane+Vector2(dx-3,-1.5),Vector2(6,3)),Color(WARM,strength*.84))
	for key in campaign.signbox_positions:
		var point:Vector2=campaign.signbox_positions[key]
		if view.has_point(point) and sim.is_visible(point):
			var n:Dictionary=sim.graph.nodes[key]
			if n.get("return_closed",false):
				continue
			var col:=Color("#ffe87c") if campaign.switch_flash_timers.get(key,0.0)>0 else (Color("#ffba34") if n.locked_by!="" else Color("#92e593"))
			_glow(point,col,32,.35)

func _port(view:Rect2) -> void:
	# The existing platform luminaires use displaced yard origins, especially at A.
	var yards = campaign.field.scenery.get_node_or_null("SaltYards")
	if yards != null:
		for mount: Vector2 in yards.lamp_positions(view):
			if sim.is_visible(mount):
				_lamp(mount,AMBER,96)

