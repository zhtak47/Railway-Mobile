extends RefCounted
## Draw into the actor's current transform. XY are local +X nose / +Y starboard.
## No frame history or global clock: pauses, fast-forward and re-entry use the
## same rotor phase. Shaft speeds are optically slowed for small 30 Hz sprites.
const PPU := 16.7
const SIDES := [-1.0, 1.0]
# Offset from the original centred bake to the Blender origin. Keep the asymmetric
# rotor/fin bounds used for the static body and gun ports even on bladeless sheets.
const DATUM := [
	Vector2.ZERO, Vector2.ZERO, Vector2(.001, 0), Vector2(.002, -.549),
	Vector2(.002, 0), Vector2(-.051, -.178), Vector2(0, .276), Vector2(.003, 0),
	Vector2(.033, 0), Vector2(.033, 0), Vector2(.136, 0), Vector2(.137, 0),
	Vector2(.137, 0), Vector2(.019, 0), Vector2(-.588, 0), Vector2(.136, 0),
]
# Trailing tip of the main wing. These are the uncentred half-planforms.
const TIPS := [
	Vector2(.29, 2.99), Vector2(.16, 3.18), Vector2(.24, 3.36), Vector2(-.18, 3.57),
	Vector2(-1.47, 3.17), Vector2(-1.99, 2.96), Vector2(-1.04, 3.89), Vector2(-.10, 4.65),
]


# The same altitude datum is used for flak and for the first frame of a fall.
static func cast_offset(sun: Vector3, height := 36.0) -> Vector2:
	return Vector2(34,38) if sun.z < 0.0 else Vector2(sun.x,sun.y) * height


static func draw(c: Node2D, key: int, time: float, speed: float, turn: float,
		shadow: bool, behind: bool, tint: Color, rotor_cast := Vector2(3,4)) -> void:
	if key < 49 or key > 64:
		return
	var base: Vector2 = DATUM[key-49] * PPU
	if behind:
		if not shadow and key >= 57 and speed > 35.0:
			_wake(c, base, key, time, speed, clampf(turn, -1., 1.), tint)
		return
	if key < 57:
		_rotors(c, base, key, time, speed, turn, shadow, tint, rotor_cast)
	elif key in [57, 58]:
		var x := 2.412 if key == 57 else 2.692
		_prop(c, base + Vector2(x * PPU, 0), 1.03 * PPU, time * 31.3, false, shadow, tint)
	elif key in [59, 64]:
		for s: float in SIDES:
			# Match the offsets on the swept leading edge, including outer nacelles.
			if key == 59:
				_prop(c, base + Vector2(2.0475, s*1.34)*PPU, .655*PPU, s*time*33.7, false, shadow, tint)
			else:
				_prop(c, base + Vector2(2.1541, s*1.37)*PPU, .655*PPU, s*time*31.2, false, shadow, tint)
				_prop(c, base + Vector2(1.8610, s*2.88)*PPU, .655*PPU, s*time*31.2+.78, false, shadow, tint)


static func _rotors(c: Node2D, base: Vector2, key: int, time: float,
		speed: float, turn: float, shadow: bool, tint: Color, rotor_cast: Vector2) -> void:
	# The silhouette of a closed duct already includes its entire disc.
	if shadow:
		if key <= 50:
			return
		base += rotor_cast
	if key == 49:
		for s: float in SIDES:
			for j: float in SIDES:
				var hub := base + Vector2(s*1.09, j*1.06)*PPU
				_disc(c, hub, .65*PPU, 3, -.63-s*.65, s*j*28.3, time, 1., false, tint)
	elif key == 50:
		for s: float in SIDES:
			var hub := base + Vector2(-.19, s*1.72)*PPU
			_disc(c, hub, .94*PPU, 4, s*.27, s*20.35, time, 1., false, tint)
	elif key <= 54:
		var hub := base + Vector2((.48 if key == 51 else .66)*PPU, 0)
		var radius: float = [2.35, 2.62, 3.14, 3.14][key-51]
		var rate: float = [22.3, 17.6, 14.3, 11.7][key-51]
		var phase: float = [-1.19, -.59, -.59, -.83][key-51]
		_disc(c, hub, radius*PPU, key-49, phase, rate, time, 1., shadow, tint)
		var tail: float = [-2.36, -2.615, -2.915, -3.025][key-51]
		_prop(c, base + Vector2(tail*PPU, 0), .50*PPU, time*36.5, true, shadow, tint)
	elif key == 55:
		for s: float in SIDES:
			_disc(c, base + Vector2(s*2.16*PPU, 0), 2.32*PPU, 3, -PI/2.-s*.27, s*16.72, time, 1., shadow, tint)
	else:
		# Nacelles tilt forward in cruise. Project their rotor discs along X.
		for s: float in SIDES:
			var cruise := smoothstep(42., 165., speed)
			var pitch := clampf(1. - cruise * .56 + s*turn*.06, .36, 1.)
			_disc(c, base + Vector2(.45, s*2.83)*PPU, 1.86*PPU, 3, -PI/3.+s*.56, s*19.3, time, pitch, shadow, tint)


static func _disc(c: Node2D, hub: Vector2, radius: float, count: int, phase: float,
		rate: float, time: float, pitch: float, shadow: bool, tint: Color) -> void:
	# Batch by layer for each shaft. A translucent sweep behind the spar gives
	# the blade a soft trailing edge without a stack of opaque duplicate blades.
	var duct := radius < PPU
	var width := maxf(1.22, .057 * radius)
	var spar := PackedVector2Array()
	var smear := PackedVector2Array()
	var trim := PackedVector2Array()
	var plane := Vector2(pitch, 1.)
	var root := 1.45 if duct else 2.74
	for i in count:
		var angle := phase + time*rate + TAU*i/count
		var axis := Vector2.from_angle(angle)*plane
		spar.append(hub + axis*root)
		spar.append(hub + axis*radius)
		if not shadow:
			var lag := Vector2.from_angle(angle-rate*.005)*plane
			smear.append(hub + lag*radius*.24)
			smear.append(hub + lag*radius*.96)
			trim.append(hub + axis*radius*.875)
			trim.append(hub + axis*radius*.984)
	if shadow:
		c.draw_multiline(spar, Color(.05, .065, .09, .15*tint.a), 1.45*width, true)
		return
	c.draw_multiline(smear, Color(.17, .20, .22, .22)*tint, 2.1*width, true)
	var metal := Color(.47,.52,.53,.75) if duct else Color(.12,.15,.16,.77)
	c.draw_multiline(spar, metal*tint, width, true)
	c.draw_multiline(trim, Color(.80,.76,.55,.69)*tint, width*.88, true)
	if not duct:
		c.draw_circle(hub, 2.45, Color(.17,.19,.20)*tint, true, -1., true)
		c.draw_circle(hub-Vector2(.39,.59), 1.29, Color(.54,.56,.52)*tint, true, -1., true)


static func _prop(c: Node2D, hub: Vector2, radius: float, angle: float,
		tail: bool, shadow: bool, tint: Color) -> void:
	# Fore prop discs are edge-on; a tail rotor spins lengthwise along the boom.
	var axis := Vector2(.14 * sin(angle), cos(angle)) * radius
	if tail:
		axis = Vector2(axis.y, axis.x)
	if shadow:
		c.draw_line(hub-axis, hub+axis, Color(.07,.08,.09,.18*tint.a), 1.9, true)
		return
	var span := Vector2.RIGHT if tail else Vector2.DOWN
	c.draw_line(hub-span*radius, hub+span*radius, Color(.21,.25,.29,.21)*tint, 2.65, true)
	c.draw_line(hub-axis, hub+axis, Color(.08,.11,.12,.83)*tint, 1.53, true)
	c.draw_circle(hub, 1.27, Color(.61,.59,.48)*tint, true, -1., true)


static func _wake(c: Node2D, base: Vector2, key: int, time: float, speed: float,
		turn: float, tint: Color) -> void:
	var lift := smoothstep(.15, .88, absf(turn)) * smoothstep(65., 170., speed)
	if lift > .025:
		var tip: Vector2 = TIPS[key-57] * PPU
		for s: float in SIDES:
			var start := base + Vector2(tip.x, s*tip.y)
			var length := minf(speed*.24, 62.) * (.5 + lift*.5) * (1. - turn*s*.14)
			var end := start + Vector2(-length, length*turn*.20 + s*1.7)
			var middle := start.lerp(end,.5) + Vector2(0,-turn*length*.064)
			var vapour := Color(.83,.88,.90,.32*lift) * tint
			c.draw_polyline_colors([start,middle,end], [vapour, Color(vapour,vapour.a*.5), Color(vapour,0.)], 1.42, true)
	# A short fading heat trail follows the jet nozzles only, underneath the wing.
	if key < 60 or key > 63:
		return
	var power := smoothstep(65., 255., speed)
	var plume := Color(.68,.73,.74,.148*power)*tint
	for s: float in SIDES:
		var nozzle := Vector2(-2.73, s*.48)
		if key == 60:
			nozzle = Vector2(-.254, s*1.34)
		elif key == 63:
			nozzle = Vector2(-1.06, s*.13)
		var at := base + nozzle*PPU
		var reach := (11. + 16.*power) * (1. + .08*sin(18.*time+s))
		var edge := at + Vector2(-reach, reach*.11*turn)
		c.draw_polyline_colors([at, edge], [plume, Color(plume, 0.)], 3.15, true)

