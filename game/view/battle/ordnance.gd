extends RefCounted
## Transient ordnance only. Drawing is a pure function of the shot and its simulation age.
## All lengths are world units. No frame history, no random calls or gameplay callbacks.
const Ports := preload("res://view/battle/gun_ports.gd")
const R10Atlas := preload("res://view/battle/r10_fx_atlas.gd")


static func calibre(e: Dictionary) -> float:
	# A support shell's effect radius is not its bore. Keep the rapid guns compact.
	var power := float(e.get("damage", 10.0))
	if e.get("side", "") == "enemy":
		power *= 2.05
	return clampf(0.36 + sqrt(maxf(power, 0.0)) * 0.1, 0.56, 1.58)


static func muzzle(fx, c: Node2D, f: Dictionary) -> void:
	var heavy: bool = f.width >= 47.0
	var burn := 1.0 - smoothstep(0.014, 0.092 if heavy else 0.054, f.age)
	if burn <= 0.0:
		return
	if not f.has("port"):
		fx._stamp(c, fx._ember, f.pos, Vector2(f.width, f.width * 0.36), f.angle, Color(1, 0.95, 0.77, burn))
		return
	if not Ports.visible(f.port):
		return
	var pos := Ports.follow(f.port, fx.recoil(f.mount))
	if not fx._sim.is_visible(pos):
		return
	var axis := Vector2.from_angle(f.angle)
	var reach := float(f.width) * (0.40 + 0.39 * burn)
	var breadth := reach * (0.52 if heavy else 0.34)
	var heat := Color(1.0, 0.78, 0.43, burn)
	# The cold side of the tube stays readable. Side vents open just after the core.
	if not fx.low_effects:
		fx._stamp(c, fx._glare, pos + axis * reach * 0.26, Vector2(2.7, 2.0) * reach, f.angle, Color(heat, burn * 0.71))
		for i in (6 if heavy else 3):
			var az := float(f.angle) + sin(i * 2.76 + f.phase) * (0.55 if i > 1 else 1.34)
			var plume := Vector2.from_angle(az)
			var offset := 0.19 + 0.12 * sin(i * 7.53 + f.phase) + 0.37 * (1.0 - burn)
			var lobe := Vector2(reach * (0.66 if i > 1 else 0.48), breadth * 0.53)
			fx._stamp(c, fx._ember, pos + plume * reach * offset, lobe, az, Color(heat, burn * 0.73))
	fx._stamp(c, fx._ember, pos + axis * reach * 0.46, Vector2(reach * 1.28, breadth), f.angle, Color(1, 0.97, 0.82, burn))
	fx._stamp(c, fx._glare, pos + axis * reach * 0.25, Vector2(reach, breadth * 1.22), f.angle, Color(1, 1, 0.91, burn))
	c.draw_line(pos, pos + axis * reach * burn * 0.48, Color(1, 1, 0.89, burn), breadth * 0.16, true)


static func tip(p: Dictionary, start: Vector2) -> Vector2:
	# Blend from the exact barrel into the unchanged collision ray with a positive
	# forward velocity. Even a long howitzer must not show a round inside its tube.
	var pos: Vector2 = p.pos
	if not p.has("launch"):
		return pos
	var launch: Vector2 = p.launch
	var d := pos.distance_to(launch)
	return pos + (start - launch) * (1.0 - smoothstep(0.0, maxf(86.0, start.distance_to(launch)*2.0), d))


static func flight(fx, c: Node2D, p: Dictionary, start: Vector2, span: float) -> void:
	var pos := tip(p, start)
	if not fx._sim.is_visible(pos):
		return
	var dir := Vector2.from_angle(p.angle)
	var head := calibre(p)
	var shell := head >= 0.93
	var tracer := shell or int(p.get("shot_id",0)) % 3 == 1
	var length := minf(maxf(0.0, (pos - start).dot(dir)), span * (0.89 if tracer else 0.46))
	if length <= 0.1:
		return
	var warm := Color("#ff8943") if p.side == "enemy" else Color("#ffc777")
	var core := Color("#fff6d8") if p.side != "enemy" else Color("#ffdfa3")
	var rear := pos - dir * length
	if not fx._sim.is_visible(rear):
		length *= 0.25
		rear = pos - dir * length
	if not fx.low_effects:
		# Heat haze, incandescent base and short cast shadow under solid rounds.
		if shell and not p.get("air_target", false):
			var shadow := pos + Vector2(3.0, 5.5) * head
			fx._stamp(c, fx._glare, shadow, Vector2(15, 6) * head, p.angle, Color(0.08, 0.05, 0.02, 0.64))
			fx._stamp(c, fx._smudge, rear.lerp(pos, 0.32), Vector2(length * 0.92, 4.2 * head), p.angle, Color(0.96, 0.93, 0.84, 0.24))
		if tracer:
			fx._stamp(c, fx._glare, rear.lerp(pos, 0.68), Vector2(length * 1.37, head * 10), p.angle, Color(warm, 0.88))
	# Short graduated persistence, not a beam spanning the distance to the target.
	c.draw_line(rear, pos, Color(warm, 0.30 if tracer else 0.18), 1.05 * head, true)
	c.draw_line(rear.lerp(pos, 0.32), pos, Color(warm, 0.84 if tracer else 0.53), 1.66 * head, true)
	c.draw_line(rear.lerp(pos, 0.64), pos, core, 1.12 * head, true)
	if shell and length >= 6.0:
		var skirt := pos - dir * (4.8 * head)
		c.draw_line(skirt, pos, Color("#372922"), head * 2.33, true)
		c.draw_line(skirt - dir.orthogonal()*0.45, pos, Color("#ebc490"), 1.03 * head, true)
		fx._stamp(c, fx._ember, skirt, Vector2(8, 3) * head, p.angle, core)
	else:
		c.draw_circle(pos, head * 1.46, core, true, -1, true)


static func burst(fx, c: Node2D, f: Dictionary) -> void:
	var pos: Vector2 = f.pos
	var t := float(f.age) / float(f.life)
	var phase := float(f.get("phase", f.angle))
	var spread := sqrt(t)
	var large: bool = f.kind == "blast"
	var explosive: bool = large or f.get("he", false)
	var width := float(f.width) * (1.0 if explosive else 0.65)
	var hot := 1.0 - smoothstep(0.012, 0.28 if large else 0.37, t)
	var axis := Vector2.from_angle(f.angle)
	var tail := float(f.get("incoming", 0.0)) * (1.0 - smoothstep(0.0, 0.046, f.age))
	if tail > 0.2 and fx._sim.is_visible(pos - axis * tail):
		c.draw_line(pos - axis * tail, pos, Color(1, 0.75, 0.39, hot * 0.66), 1.5, true)
	if not fx.low_effects:
		fx._stamp(c, fx._glare, pos, Vector2.ONE * width * (2.2 + spread), phase, Color(1, 0.57, 0.2, hot * 0.95))
	if explosive:
		# Turbulent lobes separate and shed their incandescent skin. Smoke is a
		# separate world-space population and persists after the flame dies.
		var rise := Vector2.UP * width * t * 0.20
		for i in (3 if fx.low_effects else (11 if large else 7)):
			var a := phase + 2.39996 * i
			var size := 0.46 + 0.19 * sin(phase + i * 6.92)
			var ray := Vector2.from_angle(a)
			var centre := pos + ray * width * spread * (0.74 - size * 0.91) + rise
			var diameter := width * size * (0.68 + spread * 0.81) * (1.0 - t * t)
			var tint := Color(1.0 - 0.44*t, 0.98 - 0.61*t, 0.89 - 0.74*t, 1.0 - t*t)
			fx._stamp(c, fx._ember, centre, Vector2(1.12,0.86) * diameter, a + t * 0.85, tint)
	if hot > 0.0:
		var footprint := Vector2.ONE if explosive else Vector2(1.28, 0.68)
		fx._stamp(c, fx._ember, pos, footprint * width * (0.38 + 0.43 * spread), f.angle, Color(1, 0.96, 0.84, hot))
		fx._stamp(c, fx._glare, pos, Vector2.ONE * width * 1.3, phase, Color(1, 0.96, 0.78, hot))


## R10: the additive fire core is a short-lived, pure function of the existing
## flash sample. It never edits the flash, the cannon's life, a shot id, a ray
## or a contact. Smoke keeps its own, longer age/life population.
static func r10_core_life(f: Dictionary) -> float:
	var life := maxf(float(f.get("life", 0.0)), 0.001)
	if f.get("kind", "") == "shot":
		return minf(life, 0.16 if float(f.get("width", 0.0)) >= 47.0 else 0.11)
	if f.get("kind", "") == "blast":
		return minf(life, 0.34)
	return minf(life, 0.24)


static func r10_fire_row(f: Dictionary) -> int:
	match f.get("kind", ""):
		"shot": return R10Atlas.FIRE_ROW_SHOT
		"blast": return R10Atlas.FIRE_ROW_BLAST
		_: return R10Atlas.FIRE_ROW_HIT


## Called only from r10_fx_fire.gd's _draw(). `c` is that isolated additive
## node, so no blend switch touches the rolling-stock, rails, smoke, debris or
## warning canvas. Returns true only when a texture rect was actually queued.
static func r10_core(fx, c: Node2D, f: Dictionary) -> bool:
	if fx == null or fx.low_effects or not fx._allows("lights"):
		return false
	if f.get("kind", "") == "splash":
		return false
	var core_life := r10_core_life(f)
	if core_life <= 0.0:
		return false
	var age := float(f.get("age", 0.0))
	if age >= core_life:
		return false
	var t := clampf(age / core_life, 0.0, 0.99999)
	var atlas: Dictionary = fx._r10_atlas
	if atlas.is_empty():
		return false
	var row := r10_fire_row(f)
	var frame := mini(R10Atlas.FRAMES - 1, int(t * R10Atlas.FRAMES))
	var texture: Texture2D = atlas["texture"]
	var src := R10Atlas.source_rect(row, frame)
	var pos: Vector2 = f.pos
	var width := float(f.width)
	if f.get("kind", "") == "shot":
		if f.has("port"):
			if not Ports.visible(f.port):
				return false
			pos = Ports.follow(f.port, fx.recoil(f.mount))
	if fx._sim != null and not fx._sim.is_visible(pos):
		return false
	var fade := pow(1.0 - t, 1.18)
	if fade <= 0.0:
		return false
	var extent: Vector2
	var centre := pos
	var rotation := float(f.angle)
	var opacity := 0.86
	if row == R10Atlas.FIRE_ROW_SHOT:
		var heavy := width >= 47.0
		var reach := width * (0.55 + 0.35 * (1.0 - t))
		extent = Vector2(reach * (1.35 if heavy else 1.18), reach * (0.72 if heavy else 0.58))
		centre = pos + Vector2.from_angle(f.angle) * reach * 0.32
		rotation = float(f.angle)
		opacity = 0.89
	elif row == R10Atlas.FIRE_ROW_BLAST:
		var size := width * (0.52 + 0.72 * sqrt(t))
		extent = Vector2(size * 1.15, size * 0.98)
		centre = pos + Vector2.UP * width * 0.045 * t
		rotation = float(f.get("phase", f.angle)) + t * 0.46
		opacity = 0.80
	else:
		var size := width * (0.62 + 0.64 * sqrt(t))
		extent = Vector2(size * 1.14, size * 0.88)
		rotation = float(f.get("phase", f.angle)) + t * 0.22
		opacity = 0.86 if f.get("style", "") == "player_contact" else 0.82
	var air: bool = f.kind == "airburst"
	var heat := Color(1.,1.25,1.72) if air else Color.WHITE
	if f.kind == "hit":
		if f.color==Color("#bfe7df"):
			heat = Color(.63,1.14,1.8)
		elif f.color==Color("#fff0ce"):
			heat = Color(1.,1.23,1.49)
	c.draw_set_transform(centre, rotation)
	c.draw_texture_rect_region(texture, Rect2(-extent * 0.5, extent), src, Color(heat, opacity * fade))
	if t < .52:
		var white := extent * (.47 - .22*t)
		c.draw_texture_rect_region(texture,Rect2(-white*.5,white),src,Color(1.,1.5,2.25,.94*(1.-t/.52)))
	c.draw_set_transform(Vector2.ZERO)
	return true
