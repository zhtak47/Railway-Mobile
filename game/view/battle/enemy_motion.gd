extends RefCounted

# Visual state belongs to the combat clock, never to a saved actor or a render frame.
const Air := preload("res://view/battle/enemy_air_motion.gd")
const Ground := preload("res://view/battle/enemy_ground_motion.gd")
const Ports := preload("res://view/battle/gun_ports.gd")
const Light := preload("res://view/battle/light_geometry.gd")
const LEGACY := {"enemy_jeep":3,"enemy_gun_truck":9,"enemy_light_tank":25,"enemy_bunker":41,"enemy_fighter":61}
var active := {}
# A tick removes dead actors before its event queue is consumed.
var fallen := {}


class Pose:
	static func head_count(joint: Dictionary) -> int:
		return 2 if joint.twin else 1 + joint.get("aux",[]).size()


	static func head(joint: Dictionary, side: int) -> Dictionary:
		return joint.aux[side-1] if side > 0 and joint.has("aux") else joint


	static func head_row(joint: Dictionary, side: int) -> int:
		return 2 if side > 0 and joint.has("aux") else 1


	static func offset(joint: Dictionary, side: int) -> Vector2:
		var v: Array = head(joint,side).pivot
		return Vector2(v[0], -v[1] if joint.twin and side==1 else v[1])

	var actor: Dictionary
	var key: int
	var last: Vector2
	var hull: float
	var aim: float
	var heading: float
	var speed := 0.0
	var turn := 0.0
	var travel := 0.0
	var gap := 0.0
	var age := 1.0
	var recoil := 0.0
	var impulse := 0.0
	var shot := 0
	var barrel := 0
	var fixed: bool
	var air: bool
	var joint: Dictionary
	var pintle := false
	var socket := Vector2.ZERO
	var slew := 0.0
	var target := {}
	var animated := false

	func _init(en: Dictionary, entry: Dictionary):
		actor = en
		var id: String = en.catalog_id
		key = LEGACY.get(id, id.right(2).to_int())
		fixed = Ports.WALLS.has(id)
		air = Ports.AIR.has(id)
		last = en.pos
		hull = 0.0 if fixed else en.angle
		heading = hull
		aim = en.angle
		joint = entry.get("joint",{})
		animated = joint.has("pivot")
		pintle = not animated and not air and not fixed and key >= 3 and key <= 40
		if pintle:
			socket = Ports.GROUND.get(id,Vector2.ZERO) - Vector2(9,0)

	func step(dt: float, sim) -> void:
		var move: Vector2 = actor.pos - last
		last = actor.pos
		age += dt
		gap += dt
		var moved := move.length()
		# Warp/retry is not travel. Never draw a cross-map dust streak.
		if moved > maxf(96.,float(actor.get("move_speed",0.))*dt*2.5):
			moved = 0.
			hull = 0.0 if fixed else actor.angle
		var sign_move := 1.
		if moved > .0001:
			heading = move.angle()
			if not air and absf(angle_difference(hull,heading)) > 2.46:
				sign_move = -1.
				heading += PI
		elif not animated and not pintle and not fixed:
			heading = actor.angle
		travel += moved * sign_move
		speed = sign_move*moved/dt
		if not fixed:
			var rate := 3.3 if air or key >= 25 else 5.6
			var delta := angle_difference(hull,heading)
			var spin := clampf(delta,-dt*rate,dt*rate)
			hull = wrapf(hull + spin,-PI,PI)
			turn = lerpf(turn,spin/(rate*dt),1.0-exp(-dt*11.0))
		if animated or pintle:
			slew -= dt
			if slew <= 0.0:
				slew = .12
				var spec: Dictionary = sim.bundle.enemies.get(actor.catalog_id,{})
				target = sim._choose_car(actor, spec.get("target","near")) if actor.has("range") and not actor.has("watch_delay") else {}
			if age > .11:
				var toward := hull
				if not target.is_empty() and target.hp > 0:
					toward = last.angle_to_point(target.pos)
				elif fixed:
					toward = actor.angle
				aim = rotate_toward(aim,toward,dt * (4.1 if key < 25 else 2.75))
		recoil = impulse * smoothstep(0.,.036,age) * (1.-smoothstep(.036,.25,age))

	func pivot_at(side: int) -> Vector2:
		if pintle:
			return socket.rotated(hull)
		return offset(joint,side).rotated(hull)

	func kick() -> Vector2:
		return Vector2.ZERO if fixed or air else -Vector2.from_angle(aim)*recoil*(.19 if animated else .46)

	func center(side: int) -> Vector2:
		var at: Vector2 = actor.pos + kick() + pivot_at(side)
		if side == barrel:
			at -= Vector2.from_angle(aim)*recoil
		return at

	func valid_flash(port: Dictionary) -> bool:
		if not actor.alive:
			return false
		return absf(angle_difference(port.angle,aim if animated or pintle else hull)) < PI/10.

	func mouth(port: Dictionary) -> Vector2:
		if animated or pintle:
			return center(port.side) + (port.tip as Vector2).rotated(aim)
		return actor.pos + kick() + (port.tip as Vector2).rotated(hull)

	func fire(event: Dictionary, fallback: Dictionary, bore: float) -> Dictionary:
		age = 0.0
		recoil = 0.0
		shot += 1
		aim = event.angle
		impulse = clampf(bore*bore*1.95,0.42,3.9)
		var index := int(event.get("barrel_index",0))
		var tip := Vector2.ZERO
		if animated:
			var count := head_count(joint)
			barrel = index % count
			var mount := head(joint,barrel)
			tip = Vector2(mount.muzzle,(-2.2545 if (index / count)%2==0 else 2.2545) if mount.dual else 0.)
		elif pintle:
			tip = Vector2(12,0)
			impulse = minf(impulse,1.1)
		elif fixed:
			return fallback
		else:
			var dir := Vector2.from_angle(aim-hull)
			tip = Ports.AIR.get(actor.catalog_id,Ports.GROUND.get(actor.catalog_id,Vector2.ZERO))
			if not air and dir.x < .94:
				tip = dir*(5. if key <= 2 else 11.)
			elif air and absf(dir.y) > .34:
				tip.y = absf(tip.y)*signf(dir.y)
			elif tip.y > 0 and index % 2 == 0:
				tip.y *= -1
			if key == 52:
				tip.y -= 9.17
		var port := {"pose":self, "mount":{}, "angle":aim if animated or pintle else hull,
			"tip":tip, "serial":shot, "side":barrel, "enemy":actor}
		port.pos = mouth(port)
		return port


func pose(actor: Dictionary, entry: Dictionary) -> Pose:
	var p: Pose = active.get(actor.id)
	if p == null or not is_same(p.actor,actor):
		p = Pose.new(actor,entry)
		active[actor.id] = p
	p.gap = 0.0
	return p


func step(dt: float, sim) -> void:
	if dt <= 0.:
		return
	fallen.clear()
	for id in active.keys():
		var p: Pose = active[id]
		if not p.actor.alive:
			fallen[id] = p
		if not p.actor.alive or p.gap > 1.0:
			active.erase(id)
		else:
			p.step(dt,sim)


func fire(sim, atlas, ev: Dictionary, fallback: Dictionary, bore: float) -> Dictionary:
	if sim == null or atlas == null or ev.get("source","") == "structure":
		return fallback
	for en: Dictionary in sim.active_enemies:
		if en.id == ev.get("actor_id","") and en.catalog_id == ev.get("catalog_id",""):
			return pose(en,atlas.unit_sheet(en.catalog_id)).fire(ev,fallback,bore)
	return fallback


static func _edge(tint: Color, gain: float) -> Color:
	return tint * Color(1.0+gain,1.0+.79*gain,1.0+.49*gain)


# Tint the existing quad, preserving the transparent silhouette and hit flash.
# Only undo the residual rotation. The atlas frame itself is already oriented.
static func lit_region(c: CanvasItem, tex: Texture2D, dst: Rect2, src: Rect2,
		tint: Color, residual: float, sun: Vector3) -> void:
	if sun.z <= 0.0:
		c.draw_texture_rect_region(tex,dst,src,tint)
		return
	var d := Vector2(sun.x,sun.y).rotated(-residual) * (.096*sun.z)
	var a := d.x + d.y
	var b := d.y - d.x
	var top := Vector2(dst.size.x,0)
	var uv := src.position / tex.get_size()
	var end := src.end / tex.get_size()
	c.draw_primitive([dst.position,dst.position+top,dst.end,dst.end-top],
		[_edge(tint,a),_edge(tint,b),_edge(tint,-a),_edge(tint,-b)],
		[uv,Vector2(end.x,uv.y),end,Vector2(uv.x,end.y)],tex)


func _part(c: Node2D, tex: Texture2D, radius: int, row: int, pos: Vector2,
		angle: float, color: Color, sun := Light.ORIGINAL, scale := 1.0) -> void:
	var cols := 1 if tex.get_width()==2*radius else 8
	var x := SpriteAtlasCache.angle_to_frame(angle,cols)
	var residual := SpriteAtlasCache.frame_residual(angle,cols) if cols>1 else 0.
	c.draw_set_transform(pos, residual, Vector2.ONE*scale)
	var cell := tex.get_width()/cols
	lit_region(c,tex,Rect2(-radius*.5,-radius*.5,radius,radius),Rect2(x*cell,row*cell,cell,cell),color,residual,sun)


# Use the actual articulated silhouette through destruction. A turret can tumble
# off its ring. The hull never breaks along the square edges of an atlas cell.
func breakup(c: Node2D, atlas: SpriteAtlasCache, w: Dictionary, sun := Light.ORIGINAL) -> void:
	var entry := atlas.unit_sheet(w.catalog_id)
	if entry.is_empty():
		return
	var tex: Texture2D = entry.get("parts")
	var size := int(entry.cell_size[0])
	var a := float(w.angle)
	var t := clampf(w.age/.74,0.,1.)
	var alpha := 1.0 - smoothstep(.39,.95,w.age)
	var tint := Color(.69-.32*t,.56-.24*t,.47-.19*t,alpha)
	var pos: Vector2 = w.pos
	if tex:
		if alpha>0.:
			_part(c,tex,size,0,pos,a,tint,sun)
		var joint: Dictionary = entry.joint
		if joint.has("pivot"):
			var density := 1.-smoothstep(3.,7.,w.age) if w.get("spilled",false) else alpha
			var bounce := clampf((float(w.age)-.74)/.22,0.,1.)
			var height := 72.*t*(1.-t) + 11.*bounce*(1.-bounce)
			var metal := Color(tint,density)
			for j in Pose.head_count(joint):
				var pivot := Pose.offset(joint,j)
				var row := Pose.head_row(joint,j)
				var side := -1.0 if j%2==0 else 1.0
				var v := Vector2(-.35,side).rotated(a + j*.54)
				var ground: Vector2 = pos + pivot.rotated(a) + v * (w.width * (.32 * t * (1.62-.62*t) + .032*bounce))
				var ang := float(w.get("aim",a)) + side * (1.45*t+.15*bounce)
				var cast := Vector2(2,3) if sun.z < 0.0 else Vector2(sun.x,sun.y)*(height+1.3)
				var shade := 0.6 if sun.z < 0.0 else .42*sun.z + .18*(1.-smoothstep(0.,3.,height))
				if shade > 0.0:
					_part(c,tex,size,row,ground+cast,ang,Color(.06,.04,.03,shade*density))
				_part(c,tex,size,row,ground+Vector2.UP*height,ang,metal,sun)
	else:
		var region := atlas.get_region_rect(w.catalog_id,a)
		c.draw_set_transform(pos,SpriteAtlasCache.frame_residual(a,entry.directions) if entry.directions>1 else 0.0)
		c.draw_texture_rect_region(entry.body,Rect2(-region.size*.5,region.size),region,tint)
	c.draw_set_transform(Vector2.ZERO)


func _hull(c: Node2D, atlas: SpriteAtlasCache, entry: Dictionary, p: Pose, pos: Vector2,
		tint: Color, baked_shadow: bool, sun := Light.ORIGINAL, scale := 1.0) -> void:
	var parts: Texture2D = entry.get("parts")
	if parts:
		var row := 3 if p.joint.has("aux") else (2 if p.animated else 1)
		_part(c,parts,int(entry.cell_size[0]),row if baked_shadow else 0,pos,p.hull,tint,sun,scale)
	else:
		var region := atlas.get_region_rect(p.actor.catalog_id,p.hull)
		var tex: Texture2D = entry.get("shadow" if baked_shadow else "body")
		if tex:
			var residual := SpriteAtlasCache.frame_residual(p.hull,entry.directions)
			c.draw_set_transform(pos,residual,Vector2.ONE*scale)
			lit_region(c,tex,Rect2(-region.size*.5,region.size),region,tint,residual,sun)


func draw(c: Node2D, sim, atlas: SpriteAtlasCache, en: Dictionary, shadow: bool,
		tint: Color, low: bool, sun := Light.ORIGINAL) -> void:
	var entry := atlas.unit_sheet(en.catalog_id)
	if entry.is_empty():
		return
	var p := pose(en,entry)
	var pos: Vector2 = en.pos + p.kick()
	var time := float(sim.sim_time)
	var key := p.key
	if shadow and sun.z >= 0.0:
		# The baked row includes a permanent offset. Reuse the moving body mask
		# for a centred contact and a separate cast on the actual sun vector.
		if not p.air:
			_hull(c,atlas,entry,p,pos,Color(.04,.04,.05,.52*tint.a),false,Light.ORIGINAL,1.046)
		if sun.z > 0.0:
			var height := 6.4 if p.fixed else clampf(float(entry.cell_size[0])*.035,2.,5.)
			if p.air:
				height = 36.0 + sin(time*1.42+key)*1.5
			var cast := Air.cast_offset(sun,height)
			var alpha := tint.a*sun.z
			_hull(c,atlas,entry,p,pos+cast,Color(.05,.06,.08,alpha*(.29 if p.air else .39)),false)
			if p.air:
				c.draw_set_transform(pos+cast,p.hull)
				Air.draw(c,key,time,p.speed,p.turn,true,false,Color(tint,alpha),Vector2(sun.x,sun.y).rotated(-p.hull)*1.3)
		c.draw_set_transform(Vector2.ZERO)
		return
	if p.air and shadow:
		pos += Air.cast_offset(sun) + Vector2.ONE*sin(time*1.42+key)*2.3
	var arid: bool = sim.bundle.level.get("id","") == "level_02_salt"
	c.draw_set_transform(pos,p.hull)
	if p.air:
		if not low:
			Air.draw(c,key,time,p.speed,p.turn,shadow,true,tint)
	elif not shadow and not low:
		Ground.draw(c,key,p.travel,p.speed,p.turn,true,arid,tint)
	_hull(c,atlas,entry,p,pos,tint,shadow,sun)
	if not shadow and p.animated:
		var parts: Texture2D = entry.parts
		var size := int(entry.cell_size[0])
		var offset := Vector2(1.7,2.6) if sun.z < 0.0 else Vector2(sun.x,sun.y)*1.9
		var shade := .42 if sun.z < 0.0 else .42*sun.z
		for i in range(Pose.head_count(p.joint)-1,-1,-1):
			var row := Pose.head_row(p.joint,i)
			var at := p.center(i)
			if shade > 0.0:
				_part(c,parts,size,row,at+offset,p.aim,Color(.03,.025,.018,shade))
			_part(c,parts,size,row,at,p.aim,tint,sun)
	if not shadow and p.pintle:
		c.draw_set_transform(p.center(0),p.aim)
		c.draw_circle(Vector2.ZERO,3.1,Color("#232629")*tint,true,-1.,true)
		c.draw_line(Vector2.ZERO,Vector2(12,0),Color("#171a1d")*tint,2.1,true)
		c.draw_line(Vector2(4,-.5),Vector2(11,-.5),Color("#939386")*tint,.72,true)
		c.draw_rect(Rect2(-3,-1.8,8,3.6),Color("#51534a")*tint)
		c.draw_line(Vector2(-3,-1.6),Vector2(5,-1.6),Color("#949281")*tint,.62,true)
	c.draw_set_transform(pos,p.hull)
	if p.air:
		Air.draw(c,key,time,p.speed,p.turn,shadow,false,tint)
	elif not shadow:
		Ground.draw(c,key,p.travel,p.speed,p.turn,false,arid,tint)
	c.draw_set_transform(Vector2.ZERO)

