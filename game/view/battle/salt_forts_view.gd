extends "res://view/battle/field_buildings.gd"

const Detail := preload("res://view/battle/salt_fort_detail.gd")
const Garrisons := preload("res://sim/mission/front_garrisons.gd")

# Use the same destructible sprites, hover test, damage flashes and ruins as the first map.
func setup(game: Node2D) -> void:
	super.setup(game)
	z_index = 23
	# Each layout has one of these seven distinctive support parts. Leave the
	# part list (including its save indices) entirely under simulation control.
	for part: Dictionary in game.sim.structures.parts:
		if part.kind in ["truck","mine","radio","crane","tanks","pit","plane"]:
			var detail := Detail.new()
			detail.setup(game.sim.structures.sites[part.site],part.site,part.kind)
			add_child(detail)


func _roof_gun(sim: SimulationWorld, b: Dictionary, site: Dictionary, hp: float) -> void:
	# The parent calls _sign only for intact roofs. The painted gun rolls
	# with the actual post's target choice and disappears with its core.
	var p: Vector2 = b.pos
	var aim: Vector2 = -site.outward
	if _region.has_point(p):
		var target := sim._choose_car({"pos":p,"range":Garrisons.POST_RANGE},"near")
		if not target.is_empty():
			aim = p.direction_to(target.pos)
		_moving = true
	var tint := Color("#956c58").lerp(Color("#f1c8ae"),hp)
	if sim.sim_time-b.last_hit < 0.14:
		tint = tint.lightened(0.48)
	ctrl.atlas.draw_turret(self,"turret_mg",p,aim.angle(),tint,b.size.x/89.0,"",0.,_sun,
		ctrl.effect_policy.allows("materials") and not ctrl.battle_fx.low_effects)


func _sign(sim: SimulationWorld, b: Dictionary, p: Vector2, hp: float) -> void:
	var damaged := hp < 1.0
	var ink := Color("#ff6546") if hp<=0.35 else Color("#ffbd62")
	if not b.core:
		if b.id==_hover: super._sign(sim,b,p,hp)
		if damaged:
			var at := p-Vector2(40,b.bounds.size.y*0.48+17)
			draw_rect(Rect2(at,Vector2(80,11)),Color("#231918ef"))
			draw_rect(Rect2(at+Vector2(2,2),Vector2(76,7)),Color("#64483e"))
			draw_rect(Rect2(at+Vector2(2,2),Vector2(maxf(1,76*hp),7)),ink)
		return
	var site: Dictionary = sim.structures.sites[b.site]
	_roof_gun(sim,b,site,hp)
	var label := String(site.name)
	var show_hp: bool = damaged or b.id==_hover
	var font := Kit.font(true)
	var width := font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,21).x+26
	# A wide, single-line health readout covered the gun on vertical approaches.
	var size := Vector2(width,62 if show_hp else 42)
	var normal: Vector2 = site.outward
	var gap := maxf(115.0,b.size.x*0.49+normal.abs().dot(size*0.5)+9.0)
	var box := Rect2(p-normal*gap-size*0.5,size)
	draw_rect(Rect2(box.position+Vector2(3,4),box.size),Color("#150f0c78"))
	draw_rect(box,Color("#251d19ee"))
	draw_rect(box,Color("#a58868"),false,1.5)
	draw_rect(Rect2(box.position,Vector2(6,size.y)),Color("#cd5136"))
	for y in [5,size.y-6]:
		draw_circle(box.position+Vector2(3,y),1.8,Color("#fcd89d"))
	draw_rect(Rect2(box.position+Vector2(8,size.y-11),Vector2(width-12,8)),Color("#61453a"))
	draw_rect(Rect2(box.position+Vector2(8,size.y-11),Vector2(maxf(1,(width-12)*hp),8)),ink)
	draw_string(font,box.position+Vector2(15,24),label,HORIZONTAL_ALIGNMENT_LEFT,-1,21,Color("#ffe2bd"))
	if show_hp:
		var numbers := "%d / %d" % [ceili(b.hp),int(b.max_hp)]
		draw_string(font,box.position+Vector2(7,45),numbers,HORIZONTAL_ALIGNMENT_CENTER,width-9,18,ink)
