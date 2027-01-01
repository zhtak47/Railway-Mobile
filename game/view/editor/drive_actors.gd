extends Node2D

# The editor has its own camera and simulation. Reuse the railway's sprite
# pivots, vehicle liveries, fitted mounts and combat effects in world space.
const EngineArt := preload("res://view/battle/engine_livery.gd")
const Mounts := preload("res://view/battle/battle_mounts.gd")
const Kit := preload("res://view/battle/field_kit.gd")
var sim: SimulationWorld
var ctrl
var atlas: SpriteAtlasCache:
	get: return ctrl.atlas
var fx
var wayside
var bounds: Rect2
var policy
var finish := preload("res://view/battle/train_finish.gd").new()


# The battle effects renderer also draws falling aircraft through this call.
func _draw_unit_sheet(id: String,p: Vector2,a: float,shadow: bool,tint: Color) -> void:
	if not shadow and EngineArt.PARTS.has(id):
		EngineArt.draw(self,id,p,a,tint,1.0)
	else:
		var sheet := atlas.unit_sheet(id)
		var img: Texture2D = sheet.get("shadow" if shadow else "body")
		if img:
			var area := atlas.get_region_rect(id,a)
			var residual := 0.0 if id.begins_with("enemy_") else SpriteAtlasCache.frame_residual(a,sheet.directions)
			draw_set_transform(p,residual)
			draw_texture_rect_region(img,Rect2(-area.size*0.5,area.size),area,tint)
			draw_set_transform(Vector2.ZERO)


func _unit(u: Dictionary, shadow: bool) -> void:
	var id: String = u.catalog_id
	var p: Vector2 = u.pos
	var a: float = u.angle
	var air: bool = u.get("domain","") == "air"
	var tint := Color.WHITE if shadow else Color.WHITE.lerp(Color(1.28,1.16,1.05),minf(1.0,u.hit_flash*14.0))
	var converted := u.has("mu_group")
	if converted:
		if u.hp<=0.0: tint *= Color("#5a4540")
		preload("res://view/battle/mu_field.gd").overhead(self,u,sim,shadow,tint,finish.sun)
	elif u.has("domain"):
		fx.enemies.draw(self,sim,atlas,u,shadow,tint,fx.low_effects,finish.sun)
	else:
		if shadow and finish.sun.z >= 0.0:
			finish.underframe(self,u)
		else:
			_draw_unit_sheet(id,p,a,shadow,tint)
	if shadow:
		return
	if not u.has("domain"):
		if not converted: finish.dress(self,u,tint)
		Mounts.draw(self,u,sim.bundle,tint)
		for mount: Dictionary in u.turrets:
			var offset := Mounts.seat(atlas,u,mount)
			var scale_factor := Mounts.size_for(u,mount.turret_id,sim.bundle)
			atlas.draw_turret(self,mount.turret_id,p+offset,mount.world_angle,tint,scale_factor,"" if converted else id,fx.recoil(mount),finish.sun,finish.detail and not finish.reduced)
	var hp := clampf(u.hp/maxf(1.0,u.max_hp),0,1)
	if u.has("domain") or hp < 0.999:
		var col := Kit.WARNING if u.has("domain") else Kit.condition_color(hp)
		var bar := Rect2(p+Vector2(-20,-40 if air else -33),Vector2(40,4))
		draw_rect(bar.grow(1),Kit.INK)
		bar.size.x *= hp
		draw_rect(bar,col)


func _draw() -> void:
	var contacts := sim.visible_enemies()
	var stock := sim.player.cars
	finish.prepare(sim,policy,fx.low_effects,self)
	wayside.live(self,bounds,scale.x,sim.graph,sim.player,sim.sim_time)
	fx.solar_cast = finish.sun
	fx.draw_wrecks(self,false)
	for car in stock:
		if bounds.has_point(car.pos): _unit(car,true)
	for en in contacts:
		if bounds.has_point(en.pos):
			_unit(en,true)
	for en in contacts:
		if en.domain != "air" and bounds.has_point(en.pos):
			_unit(en,false)
	finish.links(self,stock,sim.player)
	for car in stock:
		if bounds.has_point(car.pos): _unit(car,false)
	fx.draw_airborne(self,sim)
	fx.draw_wrecks(self,true)
	for car in stock:
		fx.draw_warning(self,car)
	for en in contacts:
		if en.domain == "air" and bounds.has_point(en.pos):
			_unit(en,false)
