extends RefCounted
## Draw sortie state in world coordinates. No FX clocks, extra shots or targets on the view side.
const AIR := {
	"arm_wr6": [preload("res://assets/ui/arm64/wr6.png"),24.0],
	"arm_wr9": [preload("res://assets/ui/arm64/wr9.png"),28.0],
	"arm_wr2": [preload("res://assets/ui/arm64/wr2.png"),25.0],
	"arm_wr3": [preload("res://assets/ui/arm64/wr3.png"),26.0],
	"arm_wj2": [preload("res://assets/ui/arm64/wj2.png"),35.0],
	"arm_xf2": [preload("res://assets/ui/arm64/xf2.png"),26.0],
	"arm_xf6": [preload("res://assets/ui/arm64/xf6.png"),34.0],
	"arm_xf8": [preload("res://assets/ui/arm64/xf8.png"),26.0]
}
const WARM := Color("#ffcf77")
const WHITE := Color("#fff8d5")
const ICE := Color("#8cd8eb")
const DARK := Color("#12141ab0")

static func _plane(c: CanvasItem, key: String, point: Vector2, angle: float, low: bool) -> void:
	var tex: Texture2D = AIR[key][0]
	var size := tex.get_size() * (float(AIR[key][1]) / tex.get_width())
	var box := Rect2(size * -0.5,size)
	var fwd := Vector2.from_angle(angle)
	if not low:
		c.draw_set_transform(point + Vector2(5,8),angle)
		c.draw_texture_rect(tex,box,false,Color(0.06,0.05,0.08,0.44))
		c.draw_set_transform(Vector2.ZERO)
		if key.begins_with("arm_x") or key=="arm_wj2":
			c.draw_line(point-fwd*10.0,point-fwd*29.0,Color(0.94,0.91,0.71,0.43),1.6,true)
	c.draw_set_transform(point,angle)
	c.draw_texture_rect(tex,box,false,Color(1.12,1.11,1.09))
	c.draw_circle(Vector2(-size.x*0.32,0),1.45,ICE if key!="arm_wr9" else WARM,true,-1,true)
	c.draw_set_transform(Vector2.ZERO)


static func _zone(c: CanvasItem, t: Dictionary, r: Dictionary, low: bool) -> void:
	var at: Vector2 = r.zone_point
	var left: float = r.get("zone_left",0.0)
	if t.effect == "arm_xf6":
		var radius: float = t.params.radius_u
		var remain := 6.0 if r.has("travel_left") else left
		for i in 6:
			var a := -PI*0.5 + TAU*i/6.0
			var end := a+TAU/6.0-0.055
			c.draw_arc(at,radius,a,end,16,DARK,3.0,true)
			c.draw_arc(at,radius,a,end,16,Color(0.99,0.78,0.42,0.68 if i<remain else 0.13),1.5,true)
		c.draw_circle(at,5.0,WARM,false,1.4,true)
	elif t.effect == "arm_pk3":
		var radius: float = t.params.air_radius_u
		for i in 3:
			var p := at+Vector2.from_angle(TAU*i/3.0)*(radius*0.39)
			var density := clampf(left / t.params.zone_sec,0.0,1.0)
			for j in (2 if low else 5):
				var spot := p + Vector2.from_angle(j*2.4+i) * (10.0+7.0*(1.0-density))
				c.draw_circle(spot,18.0+9.0*(1.0-density),Color(0.15,0.14,0.14,0.31*density),true,-1,true)
			if density>0.75: c.draw_circle(p,3.0,WARM)


static func _effects(c: CanvasItem, t: Dictionary, r: Dictionary, pivot: Vector2, low: bool) -> void:
	if r.has("zone_point"): _zone(c,t,r,low)
	if r.has("beam"):
		var focused: bool = r.focus_elapsed >= t.params.ramp_sec
		if focused:
			c.draw_line(pivot,r.beam,Color("#78d3ff68"),4.2,true)
			c.draw_line(pivot,r.beam,Color("#ebfbff"),1.35,true)
		else:
			c.draw_dashed_line(pivot,r.beam,Color("#b8ddedbd"),1.35,9.0,true,true)
		c.draw_circle(r.beam,2.7 if focused else 1.5,WHITE)
	if r.has("intercept"):
		c.draw_line(pivot,r.intercept,WARM,1.35,true)
		c.draw_circle(r.intercept,5.5,WHITE,false,1.6,true)
	if r.has("pulse"):
		var alpha := clampf(float(r.pulse_left)/0.44,0.0,1.0)
		var reach := float(t.range)*(1.0-alpha)
		var arc := deg_to_rad(float(t.params.sector_width_deg)*0.5)
		c.draw_arc(pivot,reach,r.pulse-arc,r.pulse+arc,40,Color(0.75,0.88,0.99,alpha*0.71),2.5,true)
		if not low:
			c.draw_arc(pivot,reach*0.93,r.pulse-arc,r.pulse+arc,40,Color(0.81,0.92,1.0,alpha*0.22),6.5,true)
	if r.has("fly") and AIR.has(t.effect):
		_plane(c,t.effect,r.fly,r.get("heading",0.0),low)
		if r.has("fly2"): _plane(c,t.effect,r.fly2,r.get("heading",0.0),low)


static func _gun(c: CanvasItem, car: Dictionary, t: Dictionary, pivot: Vector2) -> void:
	var r: Dictionary = t.rg
	if t.effect == "arm_tl3":
		var fraction := clampf(float(r.get("deployed_time",0.0))/t.params.deploy_sec,0,1)
		if fraction>0:
			var along := Vector2.from_angle(car.angle)
			for side in [-1,1]:
				for end in [-1,1]:
					var start: Vector2 = pivot + along*(end*31.0)
					var tip: Vector2 = start + along.orthogonal()*side*(13.0+fraction*18.0)
					c.draw_line(start+along.orthogonal()*side*12,tip,Color("#252827"),5.5,true)
					c.draw_line(tip-along*5,tip+along*5,Color("#96886e"),4.5,true)
					c.draw_line(tip-along*2,tip+along*2,WARM,1.25,true)
	elif t.effect == "arm_pc3":
		var normal := Vector2.from_angle(t.world_angle)
		for i in 3:
			var p := pivot+normal*(i-1)*3.8-normal.orthogonal()*7
			c.draw_circle(p,1.7,WARM if i<r.get("charges",1) else DARK)
	elif r.get("stored_round",false) or r.get("revenge_left",0)>0 or r.get("reversal_left",0)>0:
		c.draw_circle(pivot,3.0,DARK)
		c.draw_circle(pivot,2.0,WARM)


static func draw(c: CanvasItem, w, low: bool) -> void:
	for car: Dictionary in w.player.cars:
		if car.hp<=0: continue
		var smoke := float(car.get("rail",{}).get("smoke_left",0))
		if smoke>0:
			var along := Vector2.from_angle(car.angle)
			for side in [-1,1]:
				for i in (4 if low else 8):
					var point: Vector2 = car.pos + along*(i-3.5)*(car.length*0.12) + along.orthogonal()*side*(24.0+6*sin(i+w.sim_time))
					c.draw_circle(point,16.0+5.0*cos(i*1.9),Color(.83,.81,.76,minf(.33,smoke*.42)),true,-1,true)
		for t: Dictionary in car.turrets:
			if not t.has("rail") and not t.has("rg"): continue
			var pivot: Vector2 = car.pos+Vector2.from_angle(car.angle)*t.longitudinal_offset
			if t.has("rail"): _effects(c,t,t.rail,pivot,low)
			if t.has("rg"): _gun(c,car,t,pivot)
	for p: Dictionary in w.projectiles:
		if p.has("rg_land") and p.rg_left>0.0:
			c.draw_arc(p.rg_land,8.0,-PI*.5,TAU*clampf(p.rg_left/p.rg_flight,0.01,1.0)-PI*.5,20,WARM,1.25,true)
	for en: Dictionary in w.active_enemies:
		if not en.alive or not en.has("rail"): continue
		if en.rail.get("cease_fire_left",0)<=0 and en.rail.get("block_link_left",0)<=0: continue
		if not w.is_visible(en.pos): continue
		var p: Vector2 = en.pos+Vector2(0,-float(en.radius)-8.0)
		c.draw_circle(p,6,DARK)
		c.draw_circle(p,4.5,ICE,false,1.35,true)
		c.draw_line(p+Vector2(-3,3),p+Vector2(3,-3),ICE,1.6,true)
