extends RefCounted
## Local +X is the bow. The carrier supplies the sprite's actual heading and
## world distance. No wall clock, particle state or transform changes here.
const PPU := 16.7
const SIDES := [-1.0, 1.0]
# Longitudinal pivot corrections from the centred Blender meshes, in model units.
# The sidecar is the sole asymmetric footprint in Y (Blender +Y points up).
const CENTRE := [0., 0.,0.,-.025,.009,.009,.010,.010,.095,
	-.006,.008,.007,.007,-.255,.007,.008,.007,
	0.,0.,0.,0.,0.,.186,.079,.047,
	.172,0.,0.,-.107,0.,.608,.114,.234,.448,.595,.471,.082,0.,.270,.135,.473]
const HULL := [0., 2.71,2.71,3.5,3.65,3.88,4.23,4.40,3.83,
	4.29,5.16,5.63,5.18,5.44,5.51,5.94,5.97,
	3.54,3.91,4.45,4.61,4.87,5.02,5.26,5.57,
	3.78,3.85,4.54,4.36,4.36,4.67,4.72,4.87,5.06,5.27,5.51,5.62,5.31,5.64,5.66,6.36]


static func _gauge(key: int) -> float:
	if key <= 2: return 0.0
	if key <= 8: return 0.74 if key < 6 else 0.86
	if key <= 16: return 0.92 if key < 14 else 1.05
	if key <= 24: return 0.93 + 0.037 * (key - 17)
	return 1.68 if key == 39 else 0.969 + 0.023 * (key - 25)


# Thin transverse glints on the exposed fraction of the tyre crown. A wheel
# is viewed from overhead, so only the outward shoulder clears the mudguard.
static func _tyre(lines: PackedVector2Array, origin: Vector2, x: float, y: float, radius: float,
		path: float, steer: float, side: float, covered: float = 0., clearance: float = .05) -> void:
	var p := origin + Vector2(x, y) * PPU
	var axis := Vector2.from_angle(steer * 0.105)
	var r := radius * PPU
	var a := fposmod(path / r, PI * 0.25)
	for j in range(-2,2):
		var theta := a + j * PI * 0.25
		var along := sin(theta)
		var at := p + axis * (r * 0.92 * along)
		if covered > 0.0 and absf(at.x-origin.x) <= covered*PPU: continue
		# Steering must not carry a bright cut across the baked fender.
		var room := clearance * PPU - absf(at.y - p.y)
		if room < .12: continue
		var half := axis.orthogonal() * (side * minf(room, 0.42 + 0.53 * cos(theta)))
		lines.append(at - half)
		lines.append(at + half)


static func _wheels(lines: PackedVector2Array, origin: Vector2, key: int, edge: float, w: float, path: float, turn: float, side: float) -> void:
	var y := (w + .13) * side
	if key <= 8:
		_tyre(lines, origin, edge-.56, y, .37, path, turn, side)
		if key != 7:
			_tyre(lines, origin, .52-edge, y, .37, path, 0.0, side)
	elif key <= 16:
		var rim := (w + .154) * side
		_tyre(lines, origin, edge-.65, rim, .44, path, turn, side, 0., .026)
		# The crane's outriggers cover its rear wheels. The tanker and
		# covered transport only expose the outer shoulders behind the cab.
		if key != 13:
			if key >= 15:
				_tyre(lines, origin, .61-edge, rim, .44, path, 0., side, 0., .026)
			else:
				_tyre(lines, origin, .61-edge, y, .44, path, 0., side)
		if key > 10:
			_tyre(lines, origin, 1.66-edge, y, .44, path, 0.0, side)
		if key >= 15:
			_tyre(lines, origin, edge-1.75, rim, .44, path, turn*.62, side, 0., .026)
	elif key == 29:
		_tyre(lines, origin, 1.54, y, .47, path, turn, side)
	elif key == 22:
		# Pontoons hide the two inner axles and most of the outer tyres.
		_tyre(lines, origin, edge-.56, y, .45, path, turn, side, 1.91)
		_tyre(lines, origin, .56-edge, y, .45, path, 0., side, 2.04)
	else:
		var count := 2 if key <= 18 else (3 if key <= 21 else 4)
		for j in count:
			var f := float(j) / (count-1)
			_tyre(lines, origin, (edge-.56)*(2.0*f-1.0), y, .45, path, turn if f>.56 else 0.0, side)


static func _links(c: Node2D, lines: PackedVector2Array, key: int, span: float, w: float,
		origin: Vector2, path: float, side: float, tint: Color) -> void:
	# Original belt pitch is length / int(length / .21). The top run travels
	# forward relative to the hull. Keep the lugs clear of the upper skirts.
	var middle := 0.0
	if key == 7:
		span = 2.48
		middle = -.73
	elif key == 29:
		span = 2.82
		middle = -.67
	var pitch := span * PPU / floorf(span / .21)
	var low := (middle - span * .5) * PPU + .76
	var high := (middle + span * .5) * PPU - .76
	var outer := w + (.217 if key <= 8 else (.31 if key >= 33 else .234))
	var inner := w + (.103 if key <= 8 else (.205 if key >= 33 else .112))
	if key == 29: outer = w + .217
	if key == 28:
		# The extra pontoons run along the outer track.
		inner = w + .120
		outer = 1.178
	if key == 39: inner = 1.834
	if key == 8: high -= .15 * PPU
	if key == 38: high = 2.40 * PPU # Clear the dozer blade.
	var mid := (inner + outer) * PPU * .5 * side
	var width := (outer-inner) * PPU
	var left := origin + Vector2(low, mid)
	var right := origin + Vector2(high, mid)
	if key == 40:
		# Only the ends are visible beyond the command vehicle's side pods.
		c.draw_line(left, left+Vector2(11,0), Color("#2523229a") * tint, width)
		c.draw_line(right-Vector2(11,0), right, Color("#2523229a") * tint, width)
	else:
		c.draw_line(left, right, Color("#2523229a") * tint, width)
	var u := low + fposmod(path + pitch * .5, pitch)
	while u < high:
		if key != 40 or absf(u) > 2.46 * PPU:
			var half := width * .5 * minf(1.0,minf(u-low,high-u))
			if half > .15:
				lines.append(origin + Vector2(u-.20, mid-half))
				lines.append(origin + Vector2(u+.20, mid+half))
		u += pitch


# Short contact trace only. It scrolls rearwards by exactly the distance
# travelled, fades out on bends and lives below both the hull and the wheels.
static func _wake(c: Node2D, p: Vector2, path: float, flow: float, turn: float,
		side: float, tracked: bool, arid: bool, reverse: bool, tint: Color) -> void:
	var trailing := 1.0 if reverse else -1.0
	var reach := minf(absf(path), (27.0 if tracked else 21.0) * (1.0 - .35*absf(turn)))
	if reach < 1.0: return
	var v := Vector2(trailing * reach, turn * reach * .13)
	var soil := Color("#675036") if arid else Color("#443a2b")
	var dust := Color("#dbc49a") if arid else Color("#b7a58b")
	var gain := flow * (.92 if arid else .70)
	c.draw_line(p, p+v*.55, Color(soil, gain*.19)*tint, 4.2 if tracked else 2.7, true)
	c.draw_line(p+v*.55, p+v, Color(soil, gain*.075)*tint, 3.6 if tracked else 2.2, true)
	var phase := -path * trailing
	for i in 3:
		var t := fposmod(phase / (27.0 if tracked else 21.0) + i*.3333333 + side*.128, 1.0)
		var spread := sin(PI*t)
		var at := p + v*t + Vector2(0, side*(1.0+4.5*t) + sin(t*7.0+i)*1.6)
		var radius := (2.6 + t * (7.8 if arid else 5.8)) * minf(1.0,reach*.25)
		c.draw_circle(at, radius, Color(dust, .108 * gain * spread) * tint, true, -1.0, true)
		c.draw_circle(at + Vector2(1,side*1.7), radius*.53, Color(dust, .091*gain*spread)*tint, true, -1.0, true)


static func _rider(c: Node2D, seat: Vector2, lean: float, size: float, tint: Color) -> void:
	# Cover only the existing helmet. The rider's hands stay on the handlebar.
	var head := seat + Vector2(.12,lean) * size
	var look := Vector2.from_angle(lean*.56)
	var rim := look.orthogonal() * (size*.67)
	c.draw_circle(head, size, Color("#37392f")*tint, true, -1.0, true)
	c.draw_circle(head - Vector2(.32,.48), size*.79, Color("#636346")*tint, true, -1.0, true)
	var visor := head + look * (size*.53)
	c.draw_line(visor-rim, visor+rim, Color("#1a2526")*tint, size*.48, true)
	c.draw_line(visor-rim*.69, visor+rim*.06, Color("#b1c4b1aa")*tint, .7, true)


static func draw(c: Node2D, key: int, travel: float, speed: float, turn: float, behind: bool, arid: bool, tint: Color) -> void:
	if key < 1 or key > 40: return
	var origin := Vector2(-float(CENTRE[key]), .473 if key == 2 else 0.) * PPU
	var span := float(HULL[key])
	var w := _gauge(key)
	var tracked := key == 7 or key == 8 or key >= 25
	var flow := smoothstep(.5, 46., absf(speed))
	if behind:
		if flow <= 0.0: return
		var reverse := speed < 0.0
		var tail := (span*.5-.19) * (1.0 if reverse else -1.0)
		if key == 7 and not reverse: tail = -1.83
		if key <= 2:
			_wake(c,origin+Vector2(tail,0)*PPU,travel,flow*.72,turn,1.,false,arid,reverse,tint)
			if key == 2:
				_wake(c,origin+Vector2(.03 if reverse else -.41,-1.37)*PPU,travel,flow*.5,turn,-1.,false,arid,reverse,tint)
			return
		for s: float in SIDES:
			_wake(c, origin+Vector2(tail,w*s)*PPU, travel, flow, turn, s, tracked, arid, reverse, tint)
		if tracked and not reverse:
			var p := origin + Vector2(tail-.31,w*.59)*PPU
			for j in 3:
				var t := fposmod(travel/37.0+j/3.0,1.0)
				var a := flow * sin(t*PI) * .116
				c.draw_circle(p+Vector2(-17.0*t,-4.5*t), 3.4+t*5.7, Color(.23,.24,.22,a)*tint, true, -1., true)
		return
	var lean := turn*.26 + sin(travel*.225)*.091
	if key <= 2:
		_rider(c,origin+Vector2(.06,0)*PPU,lean,4.11,tint)
		var grip := Vector2(.531,.453)*PPU
		var tread := Color("#9895828c") * tint
		for s: float in SIDES:
			# A narrow rolling highlight on the tip of each exposed bike tyre.
			var phase := fposmod(travel*s, 3.3) / 3.3
			var pad := origin + Vector2(s * (1.14*PPU + phase*3.3), 0.)
			c.draw_line(pad-Vector2(0,1.6), pad+Vector2(0,1.6), Color(tread, tread.a*sin(phase*PI)), 1.1, true)
			var hand := origin+Vector2(grip.x-turn*float(s)*.83,grip.y*s)
			c.draw_line(origin+Vector2(-.17,.31*s+lean*.13)*PPU, hand, Color("#57513f")*tint, 2.12, true)
			c.draw_circle(hand,1.18,Color("#2a2b26")*tint)
		if key == 2:
			var tyre := PackedVector2Array()
			_tyre(tyre, origin, -.19, -1.42, .334, travel, 0., 1.)
			c.draw_multiline(tyre, tread, 1.0, true)
		return
	if key <= 4:
		for s: float in SIDES:
			_rider(c,origin+Vector2(span*.5-1.45,s*.33)*PPU,lean,2.32,tint)
	var lines := PackedVector2Array()
	for s: float in SIDES:
		if tracked:
			_links(c,lines,key,span,w,origin,travel,s,tint)
		if not tracked or key == 7 or key == 29:
			_wheels(lines,origin,key,span*.5,w,travel,turn,s)
	if not lines.is_empty():
		c.draw_multiline(lines, Color("#93887577" if tracked else "#918a737a")*tint, 1.29 if tracked else 1.03, true)

