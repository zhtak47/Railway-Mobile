extends Node2D

# Static art is culled with the camera. Redraw only a local patch for hit flashes and embers.
const Art := preload("res://view/battle/field_sites.gd")
const Kit := preload("res://view/battle/field_kit.gd")
const LABEL := {"hangar":"战机掩库","garage":"装甲修理厂","depot":"军需库","bunker":"火力堡","hide":"隐蔽所","tower":"警戒塔"}
var ctrl: Node2D
var _region := Rect2()
var _sun := preload("res://view/battle/light_geometry.gd").ORIGINAL
var _revision := -1
var _hover := -1
var _moving := false
var _frame := -1


func setup(game: Node2D) -> void:
	ctrl=game
	z_index=10
	texture_filter=TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func _process(_dt: float) -> void:
	if ctrl.in_garage: return
	var sim: SimulationWorld = ctrl.sim
	var view := get_canvas_transform().affine_inverse()*get_viewport_rect()
	var light := Art.Lighting.sun(sim.day_hour(),ctrl.effect_policy)
	var tick := int(sim.sim_time*18.0)
	var mouse: Vector2 = ctrl.world_target(get_viewport().get_mouse_position())
	var hover := sim.structures.trace(mouse,mouse)
	if light!=_sun or not _region.encloses(view) or _revision!=sim.structures.revision or hover!=_hover or (_moving and tick!=_frame):
		_sun=light
		_region=view.grow(165)
		_revision=sim.structures.revision
		_frame=tick
		_hover=hover
		queue_redraw()


func _draw() -> void:
	if ctrl==null: return
	var sim: SimulationWorld = ctrl.sim
	var view := _region.grow(180)
	_moving=false
	for id in sim.structures._near(view.get_center(),view.size[view.size.max_axis_index()]*0.5):
		var b := sim.structures.parts[id]
		if not view.has_point(b.pos): continue
		var hp: float=b.hp/b.max_hp
		var elapsed: float=sim.sim_time-b.last_hit
		var w: float=b.size.x
		var p: Vector2=b.pos
		if hp<=0.0:
			Art.paint(self,"ash",p,w*1.48,Color("#e6c4a6d9"),b.angle)
			var ruin := "ruin" if b.kind in ["farmhouse","chapel","cottage","hut","tiles","shops","cabin"] else "shell"
			if b.kind in ["tower","tents","stores","tent","net","crane","radio","medic"]: ruin="scrap"
			Art.paint(self,ruin,p,w*0.97,Color("#ae9b8d"),b.angle)
			Art.paint(self,"brick",p+Vector2(0.16,0.14)*w,w*0.67,Color("#ccbea5be"),b.angle+2.3)
			if elapsed<13.0 and b.last_hit>=0.0:
				_smoulder(p,w,elapsed)
			continue
		var tint := Color("#ede9db") if b.site>=0 else Color.WHITE
		tint=tint.lerp(Color("#937d6c"),1.0-hp)
		if elapsed<0.14:
			tint=tint.lightened(0.48)
			_moving=true
		Art.paint(self,b.kind,p,w,tint,b.angle,_sun)
		if hp<0.78:
			Art.paint(self,"gouge",p,w*0.68,Color("#9b806bce"),b.angle+1.0)
		if hp<0.42:
			Art.paint(self,"ash",p,w*0.78,Color("#b39f87bd"),b.angle)
			_smoulder(p,w*0.68,sim.sim_time)
		if b.id==_hover or hp<1.0 or b.core:
			_sign(sim,b,p,hp)


func _sign(sim: SimulationWorld,b: Dictionary,p: Vector2,hp: float) -> void:
	var focus: bool = _hover==b.id
	var fort: bool = b.core and sim.garrisons.forts.has(b.site)
	var ink := Color("#e47752") if b.site>=0 else Color("#efcc83")
	var above := p-Vector2(0,b.bounds.size.y*0.48+12)
	if fort or focus or hp<1.0:
		draw_rect(Rect2(above-Vector2(27,3),Vector2(54,6)),Color("#151613ef"))
		draw_rect(Rect2(above-Vector2(25,1.5),Vector2(50*hp,3)),ink)
	if focus or fort:
		var label: String=sim.garrisons.forts[b.site] if fort else LABEL.get(b.kind,"敌方设施" if b.site>=0 else "民用建筑")
		if focus: label+="  %d / %d"%[ceili(b.hp),int(b.max_hp)]
		var width := Kit.font(true).get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x+18
		draw_rect(Rect2(above-Vector2(width/2,29),Vector2(width,23)),Color("#171813ed"))
		draw_string(Kit.font(true),above+Vector2(9-width/2,-12),label,HORIZONTAL_ALIGNMENT_LEFT,-1,14,ink)


func _smoulder(p: Vector2,width: float,t: float) -> void:
	_moving=true
	var fx=ctrl.battle_fx
	for i in 3:
		var origin := p+Vector2(cos(i*4.1),sin(i*3.9))*width*0.17
		fx._stamp(self,fx._ember,origin,Vector2.ONE*width*(0.15+0.035*sin(t*12+i)),t+i,Color("#ed863ac0"))
		for n in 4:
			var phase := fposmod(t*0.38+n*0.25+i*0.3,1.0)
			var at := origin+Vector2(-45*phase+sin(phase*7+i)*8,-76*phase)
			fx._stamp(self,fx._smudge,at,Vector2.ONE*width*(0.19+phase*0.48),t*0.2+i,Color(0.17,0.16,0.15,0.65*(1.0-phase)))

