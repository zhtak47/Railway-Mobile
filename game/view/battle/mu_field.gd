extends RefCounted
## The atlas faces left. Work in factory order so turning the train cannot
## exchange two vehicle rows or move any of the mounted equipment.
const MU := preload("res://sim/train/mu.gd")
const Mounts := preload("res://view/battle/battle_mounts.gd")
const Kit := preload("res://view/battle/field_kit.gd")
const Stock := preload("res://view/battle/salt_stock.gd")
const TOP := preload("res://assets/mu/fleet_top.png")
const PODS := preload("res://assets/mu/pods.png")
const SLOT := Vector2(320,80)
const PAD := 4.0
# Row order is shared with the depot side atlas: left-facing cab, then car.
const SERIES_ROWS := ["PA2","CRH2A","ED4M","VT642","E200","E301","VOY","B82500","C395","ICE","KTX","CRH5"]
# Active headlights in the left-facing cab's local space, in SERIES_ROWS order.
const LAMPS := [
	[Vector2(-55,0)],                          # PA2
	[Vector2(-47,-4.4),Vector2(-47,6.9)],     # CRH2A
	[Vector2(-54.7,-7.2),Vector2(-54.7,7.7)], # ED4M
	[Vector2(-53,-7.1),Vector2(-53,7.4)],     # VT642
	[Vector2(-56,-9.7),Vector2(-56,10.6)],    # E200
	[Vector2(-57,-4.4),Vector2(-57,4.9)],     # E301
	[Vector2(-52,-8.5),Vector2(-52,8.8)],     # VOY
	[Vector2(-55,-7.6),Vector2(-55,7.6)],     # B82500
	[Vector2(-55.5,-4),Vector2(-55.5,4)],     # C395
	[Vector2(-55.8,-5.1),Vector2(-55.8,5.5)], # ICE
	[Vector2(-53.5,-6.6),Vector2(-53.5,7.1)], # KTX
	[Vector2(-56.4,-6.6),Vector2(-56.4,6.8)]  # CRH5
]
const CASES := [Rect2(40,229,575,313), Rect2(638,229,580,313),
	Rect2(40,720,575,330), Rect2(638,755,580,295)]
const COLORS := [Color("#8ad6f2"), Color("#f4b965"), Color("#97e2ad"), Color("#dcafff")]
const SELECT := Rect2(403,37,93,23)


static func label(car: Dictionary) -> String:
	return "%s%02d" % ["ABCD"[int(car.mu_group)], int(car.mu_index)+1]


static func active_cab(sim) -> String:
	return sim.combat_stats.get("mu_cab",label(sim.player.driving_loco()))


static func row_of(series: String) -> int:
	return maxi(0,SERIES_ROWS.find(series))


static func _rim(c: CanvasItem, box: Rect2, tint: Color, sun: Vector3, angle: float) -> void:
	if sun.z <= 0.0:
		return
	var toward := Vector2(-sun.x,-sun.y).rotated(-angle)
	var side := signf(toward.y)
	if is_zero_approx(side):
		return
	var glow: Color = Color("#fff0d2") * tint
	glow.a *= .14 * clampf(sun.z,0.0,1.0) * clampf(absf(toward.y),0.0,1.0)
	# Alpha-tight art: stay just inside a straight mid-body flank and clear
	# of either nose and the rounded end caps.
	var left := box.position.x + box.size.x*.40
	var right := box.end.x - box.size.x*.10
	var y := box.get_center().y + side*(box.size.y*.5-1.1)
	c.draw_line(Vector2(left,y),Vector2(right,y),glow,1.1,true)


static func overhead(c: CanvasItem, car: Dictionary, sim, shade: bool, tint: Color, sun: Vector3) -> void:
	var j := int(car.mu_index)
	var cab := j == 0 or j == 5
	var row := row_of(car.mu_series)
	var src := Rect2((0.0 if cab else SLOT.x)+PAD,row*SLOT.y+PAD,SLOT.x-2.0*PAD,SLOT.y-2.0*PAD)
	var height := 29.0
	var box := Rect2(-float(car.length)*0.5,-height*0.5,float(car.length),height)
	var reversed := bool(car.get("faces_back",false)) != bool(car.mu_reverse)
	var body := float(car.angle) + (0.0 if reversed else PI)
	var angle := body + (PI if j == 5 else 0.0)
	if shade:
		if sun.z > 0.0:
			c.draw_set_transform(car.pos+Vector2(sun.x,sun.y)*9.0,angle)
			c.draw_texture_rect_region(TOP,box,src,Color(0.04,0.035,0.05,0.42*sun.z))
		c.draw_set_transform(car.pos+Vector2(0.8,1.5),angle)
		c.draw_texture_rect_region(TOP,box.grow(1.25),src,Color("#090a10bf"))
		c.draw_set_transform(Vector2.ZERO)
		return
	c.draw_set_transform(car.pos,angle)
	c.draw_texture_rect_region(TOP,box,src,tint)
	_rim(c,box,tint,sun,angle)
	for side in [-1.0,1.0]:
		c.draw_rect(Rect2(44,side*10.5-1,6,2),COLORS[car.mu_group]*tint)
	if cab and car.hp > 0:
		var active := active_cab(sim)==label(car)
		if active:
			for lamp: Vector2 in LAMPS[row]:
				c.draw_circle(lamp,4.3,Color("#ffe4a64d"))
				c.draw_circle(lamp,1.6,Color("#fff7cb"))
			c.draw_polyline(PackedVector2Array([Vector2(-62,-5),Vector2(-66,0),Vector2(-62,5)]),Kit.LIME,2.1,true)
		elif car.kind == "loco":
			for lamp: Vector2 in LAMPS[row]:
				c.draw_circle(lamp,1.65,Color("#e95845"))
	c.draw_set_transform(car.pos,body)
	var used := 0
	for gun: Dictionary in car.turrets:
		var count := int(sim.bundle.turrets[gun.turret_id].slots_required)
		used |= ((1 << count)-1) << int(gun.slot_index)
	var step := 28.0 if cab else 34.0
	var center := 10.0 if j==0 else (-10.0 if j==5 else 0.0)
	for pod: Dictionary in car.mu_pods:
		var pos := int(pod.p)%3
		used |= 1 << pos
		var x := center+(pos-1)*step
		var item := MU.item(pod.id)
		var frame := 3
		match item.role:
			"supply": frame=0
			"bounty","freight": frame=1
			"support","special": frame=2
		var bed := Rect2(x-11,-7,22,14)
		var paint := tint if pod.get("condition",1.0)>0 else tint*Color("#4f443c")
		c.draw_rect(bed,Mounts.INK*paint)
		c.draw_texture_rect_region(PODS,bed,CASES[frame],paint)
		if frame==0:
			c.draw_rect(Rect2(x+7,-4,2,8), (Kit.GOLD if item.feeds=="oil" else Kit.LIME)*paint)
	for i in 3:
		if used & (1 << i): continue
		var x := center+(i-1)*step
		c.draw_texture_rect_region(Mounts.Gun.TOP,Rect2(x-4,-4,8,8),Mounts.LID,tint*Color("#d1d1c986"))
	var fraction := float(car.hp)/float(car.max_hp)
	if fraction < 0.65:
		for i in (4 if fraction < 0.3 else 2):
			var p := Vector2(-41+24*i,-7 if i%2 else 7)
			c.draw_circle(p,3.3,Color("#1e16149a"))
			c.draw_line(p-Vector2(3,1),p+Vector2(2,1),Color("#482721"),2.0)
			c.draw_circle(p,1.2,Color("#f0793d") if fraction>0 else Kit.INK)
	c.draw_set_transform(Vector2.ZERO)


static func cab_style(sim) -> String:
	var group := maxi(0,"ABCD".find(active_cab(sim).left(1)))
	var u := MU.unit(sim.combat_stats.mu_power[group].series)
	return "diesel" if u.oil > 0 else "electric"


static func cab_button(sim) -> String:
	var action := "K 换端" if is_zero_approx(sim.player.speed_kmh) else "K 停稳换端"
	for car in sim.player.cars:
		if car.kind == "loco" and car.get("faces_back",false) != sim.player.rear_cab and car.hp <= 0:
			action = "备用端失效"
	return "%s %s   %s" % ["◀" if sim.player.rear_cab else "▶",active_cab(sim),action]


static func _energy(g: Dictionary) -> String:
	var u := MU.unit(g.series)
	var s := ""
	if u.oil > 0: s = "油%d%%" % ceili(100.0*g.oil/u.oil)
	if u.elec > 0: s += " 电%d%%" % ceili(100.0*g.elec/u.elec)
	return s.strip_edges()


static func _equipment(c: Control, sim, car: Dictionary, box: Rect2) -> String:
	var detail := PackedStringArray()
	var colors := [Kit.EDGE,Kit.EDGE,Kit.EDGE]
	for gun in car.turrets:
		var weapon: Dictionary = sim.bundle.turrets[gun.turret_id]
		detail.append(weapon.name.get_slice(" ",0))
		for i in int(weapon.slots_required):
			colors[gun.slot_index+i] = Kit.PAPER
	for pod in car.mu_pods:
		var x := MU.item(pod.id)
		detail.append(x.name.get_slice(" ",0))
		colors[int(pod.p)%3] = Kit.GOLD if x.reward>0 else Kit.LIME
	var step := (box.size.x-7)/3.0
	for i in 3:
		c.draw_rect(Rect2(box.position.x+4+i*step,82,step-1,3),colors[i if car.mu_reverse else 2-i])
	return " / ".join(detail)


static func group_at(pos:Vector2, count:int) -> int:
	if count<=2 or not Rect2(10,37,391,23).has_point(pos): return -1
	return clampi(floori((pos.x-10)*count/392.0),0,count-1)


static func consist(c: Control, sim, ctrl, group_hint: int=-1) -> void:
	var powers: Array = sim.combat_stats.mu_power
	var dual := powers.size() > 1
	var compact := powers.size() > 2
	var width := 392.0/powers.size()-1 if dual else 486.0
	var mouse := c.get_local_mouse_position()
	var cab := active_cab(sim)
	var selected := int(sim.combat_stats.mu_repair_target)
	var focus := group_hint if group_hint in range(powers.size()) else (selected if selected>=0 else maxi(0,"ABCD".find(cab.left(1))))
	var train:Array=sim.player.cars
	# Always retain the externally coupled mission cars. Only the selected
	# six-car unit takes up detail space during triple or quadruple running.
	var count: int = train.size() - (6*(powers.size()-1) if compact else 0)
	var cell := 489.0/count
	var target := ""
	var alarm := ""
	if sim.has_method("next_oil"):
		if sim.distance < 1200.0 and not sim.done(sim.approach):
			target = Stock.TARGET.get(sim.approach,"")
		if ctrl.alarm_end > sim.sim_time: alarm=ctrl.alarm_id
	var hover := ""
	var drawn := 0
	var weakest := [1.0,1.0,1.0,1.0]
	for i in train.size():
		var car: Dictionary = train[train.size()-i-1]
		if compact and car.has("mu_group"):
			weakest[car.mu_group]=minf(weakest[car.mu_group],car.hp/float(car.max_hp))
			if car.mu_group!=focus: continue
		var box := Rect2(roundf(10+drawn*cell),62,floorf(cell-3),36)
		drawn+=1
		var hp := clampf(car.hp / float(car.max_hp),0,1)
		var ink := Kit.PAPER
		var nameplate: String = Stock.LABEL.get(car.instance_id,car.name)
		var code := nameplate.get_slice(" ",0)
		if not car.has("mu_group") and not Stock.LABEL.has(car.instance_id):
			if car.role=="mission_passenger": code="客车"
			elif car.role in ["mission_oil","mission_cargo"]: code="油车"
			else: code=code.left(3)
		var parts := ""
		Kit.plate(c,box,true)
		if car.has("mu_group"):
			ink = COLORS[car.mu_group]
			code = label(car)
			parts = _equipment(c,sim,car,box)
			if code == cab:
				c.draw_rect(box.grow(-1),Kit.LIME,false,1.5)
				ink = Kit.LIME
		if hp<=0.0: ink=Kit.WARNING
		c.draw_string(Kit.font(true),Vector2(box.position.x,78 if car.has("mu_group") else 82),code,HORIZONTAL_ALIGNMENT_CENTER,box.size.x,11 if cell<35 else 13,ink)
		var bar := Rect2(box.position.x+4,89,box.size.x-8,5)
		c.draw_rect(bar,Color("#394550"))
		bar.size.x *= hp
		c.draw_rect(bar,Kit.condition_color(hp))
		if box.has_point(mouse):
			hover = "%s    耐久 %d / %d    %s" % [nameplate,car.hp,car.max_hp,parts]
			c.draw_rect(box,Kit.PAPER,false,1.0)
		if car.instance_id == target: c.draw_rect(box.grow(-1),Kit.GOLD,false,1.6)
		if car.instance_id == alarm: c.draw_rect(box,Kit.WARNING,false,2.0)
	if dual:
		Kit.button(c,SELECT,selected>=0,SELECT.has_point(mouse))
		var text := "U 自动选组" if selected<0 else "U 目标 %s组" % "ABCD"[selected]
		c.draw_string(Kit.font(true),Vector2(403,53),text,HORIZONTAL_ALIGNMENT_CENTER,93,13,Kit.INK if selected>=0 else Kit.GOLD)
	if hover:
		Kit.plate(c,Rect2(10,37,391 if dual else 486,23),true)
		c.draw_string(Kit.font(),Vector2(15,53),hover,HORIZONTAL_ALIGNMENT_LEFT,381 if dual else 476,12,Kit.PAPER)
		return
	for k in powers.size():
		var g: Dictionary = powers[k]
		var plate := Rect2(10+k*(width+1),37,width,23)
		Kit.plate(c,plate,true)
		var color: Color = COLORS[k] if g.pct>=15.0 else Kit.WARNING
		if compact:
			var on := k==focus
			if on or plate.has_point(mouse): c.draw_rect(plate.grow(-1),color,false,1.5 if on else 1.0)
			var u:=MU.unit(g.series)
			var kind:="双" if u.oil>0 and u.elec>0 else ("油" if u.oil>0 else "电")
			var caption:="%s  %s%d%%"%["ABCD"[k],kind,ceili(g.pct)]
			c.draw_string(Kit.font(true),plate.position+Vector2(4,16),caption,HORIZONTAL_ALIGNMENT_CENTER,width-19,13,color)
			c.draw_circle(plate.position+Vector2(width-11,11),3.6,Kit.condition_color(weakest[k]))
			continue
		var text := "%s  %s   %s" % ["ABCD"[k],g.series,_energy(g)]
		if not dual:
			text += "    ·    牵引 %d kW    ·    抢修余量 %d" % [g.kw,sim.combat_stats.mu_repair_left[k]]
		elif plate.has_point(mouse):
			text = "%s  %d kW    抢修余量 %d" % ["ABCD"[k],g.kw,sim.combat_stats.mu_repair_left[k]]
		c.draw_string(Kit.font(true),plate.position+Vector2(7,15),text,HORIZONTAL_ALIGNMENT_LEFT,width-12,13,color)
		c.draw_rect(Rect2(plate.position.x+4,55,(width-8)*clampf(g.pct/100.0,0,1),2),color)
