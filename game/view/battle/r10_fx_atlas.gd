extends RefCounted
## Original smoke and fire atlas. The generator below doubles as a fallback
## and a byte-exact reference. Rows are full cells with transparent padding so
## bilinear sampling at a cell edge cannot leak a neighbour or a hard cut.

const CELL := 112
const FRAMES := 6
const SMOKE_ROWS := 4
const FIRE_ROWS := 3
const ROWS := SMOKE_ROWS + FIRE_ROWS
const SEED := 7319
const FIRE_ROW_SHOT := SMOKE_ROWS
const FIRE_ROW_BLAST := SMOKE_ROWS + 1
const FIRE_ROW_HIT := SMOKE_ROWS + 2

static var _shared: Dictionary = {}
static var build_count := 0


static func shared() -> Dictionary:
	if _shared.is_empty():
		var start := Time.get_ticks_usec()
		var path := "res://assets/terrain/r10_ordnance.png"
		var tex: Texture2D = load(path) if ResourceLoader.exists(path) else null
		_shared = _describe(tex.get_image(),tex,start) if tex else _build_atlas()
	return _shared


static func smoke_row(kind: String) -> int:
	match kind:
		"soot", "flak": return 0
		"coal", "light", "ash": return 1
		"dust", "salt", "brine": return 2
		"steam": return 3
		_: return 1


static func source_rect(row: int, frame: int) -> Rect2:
	return Rect2(Vector2(float(frame * CELL), float(row * CELL)), Vector2(CELL, CELL))


static func _build_atlas() -> Dictionary:
	var started := Time.get_ticks_usec()
	var image := Image.create(CELL * FRAMES, CELL * ROWS, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	var noise := FastNoiseLite.new()
	noise.seed = SEED
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 1.0
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 3
	noise.fractal_lacunarity = 2.0
	noise.fractal_gain = 0.5
	for row in ROWS:
		for frame in FRAMES:
			var phase := float(frame) / float(FRAMES - 1)
			for y in CELL:
				for x in CELL:
					var edge_px := float(mini(mini(x, CELL - 1 - x), mini(y, CELL - 1 - y)))
					if edge_px < 4.0:
						continue
					var window := smoothstep(4.0, 12.0, edge_px)
					var u := (float(x) + 0.5) * 2.0 / float(CELL) - 1.0
					var v := (float(y) + 0.5) * 2.0 / float(CELL) - 1.0
					var colour: Color
					if row < SMOKE_ROWS:
						colour = _smoke_pixel(noise, row, frame, phase, u, v, window)
					else:
						colour = _fire_pixel(noise, row - SMOKE_ROWS, frame, phase, u, v, window)
					if colour.a > 0.0:
						image.set_pixel(frame * CELL + x, row * CELL + y, colour)
	return _describe(image, ImageTexture.create_from_image(image), started)


static func _describe(image: Image, texture: Texture2D, started: int) -> Dictionary:
	build_count += 1
	return {
		"texture": texture, "image": image, "cell": CELL, "frames": FRAMES,
		"rows": ROWS, "smoke_rows": SMOKE_ROWS, "fire_rows": FIRE_ROWS,
		"seed": SEED, "build_usec": Time.get_ticks_usec() - started,
		"build_number": build_count,
	}


static func _smoke_pixel(noise: FastNoiseLite, row: int, frame: int, phase: float,
		u: float, v: float, window: float) -> Color:
	var rx := 0.44 + 0.25 * phase
	var ry := 0.38 + 0.30 * phase
	var cy := 0.10 - 0.14 * phase
	var density := 0.94
	var ragged := 0.34
	match row:
		0:
			rx *= 1.02
			ry *= 1.02
			density = 0.98
			ragged = 0.32
		1:
			rx *= 1.05
			ry *= 0.95
			density = 0.86
			ragged = 0.38
		2:
			rx *= 0.88
			ry *= 1.07
			density = 0.64
			ragged = 0.55
		_:
			rx *= 0.72
			ry *= 1.10
			density = 0.62
			ragged = 0.48
	var nx := u / rx
	var ny := (v - cy) / ry
	var radius := sqrt(nx * nx + ny * ny)
	var big := noise.get_noise_3d(u * 1.55 + row * 17.0, v * 1.55 - row * 3.0, frame * 0.23 + row * 4.1)
	var fine := noise.get_noise_3d(u * 4.7 + row * 5.3, v * 4.7, frame * 0.58 + row * 9.0)
	var edge := radius + big * ragged + fine * 0.10
	var volume := 1.0 - smoothstep(0.58, 0.96, edge)
	if volume <= 0.0:
		return Color(0, 0, 0, 0)
	var tear := clampf(smoothstep(-0.15, 0.35, big + fine * 0.35), 0.0, 1.0)
	var alpha := volume * (0.72 + 0.28 * tear) * density
	alpha *= lerpf(1.0, 0.68, phase) * window
	if alpha <= 0.0005:
		return Color(0, 0, 0, 0)
	# RGB stays bright all the way through the alpha fringe: normal alpha
	# blending can never pull a black premultiplied rim into the smoke.
	var shade := clampf(0.76 - v * 0.16 - u * 0.08 + big * 0.20 + fine * 0.07, 0.48, 1.0)
	return Color(shade, shade * 0.985, shade * 0.955, clampf(alpha, 0.0, 1.0))


static func _fire_pixel(noise: FastNoiseLite, row: int, frame: int, phase: float,
		u: float, v: float, window: float) -> Color:
	var big := noise.get_noise_3d(u * 2.6 + row * 13.0, v * 2.6, frame * 0.36 + row * 5.0)
	var fine := noise.get_noise_3d(u * 5.6 + row * 7.0, v * 5.6, frame * 0.70 + row * 2.0)
	var rx := 0.66
	var ry := 0.62
	var ragged := 0.32
	match row:
		0:
			rx = 0.80
			ry = 0.42
			ragged = 0.26
		1:
			rx = 0.66 + 0.08 * phase
			ry = 0.60 + 0.10 * phase
		2:
			rx = 0.54 + 0.05 * phase
			ry = 0.50 + 0.04 * phase
	var nx := u / rx
	var ny := v / ry
	var radius := sqrt(nx * nx + ny * ny)
	var edge := radius + big * ragged + fine * 0.09
	var density := 1.0 - smoothstep(0.34, 0.94, edge)
	if density <= 0.0:
		return Color(0, 0, 0, 0)
	var erosion := clampf(smoothstep(-0.25, 0.50, big + fine * 0.50), 0.0, 1.0)
	density *= lerpf(1.0, 0.45 + 0.35 * erosion, phase)
	var heat := clampf(density * (1.18 - phase * 0.30) + fine * 0.08, 0.0, 1.0)
	var ember := Color(0.92, 0.28, 0.045)
	var warm := Color(1.0, 0.66, 0.25)
	var core := Color(1.0, 0.92, 0.64)
	var rgb := ember.lerp(warm, smoothstep(0.22, 0.62, heat))
	rgb = rgb.lerp(core, smoothstep(0.68, 0.96, heat))
	var energy := density * lerpf(1.0, 0.62, phase) * window
	var alpha := clampf(energy, 0.0, 1.0)
	if alpha <= 0.0005:
		return Color(0, 0, 0, 0)
	# The fire is drawn only by the additive child. Its RGB edge melts to
	# zero together with alpha, so it can never darken a bright target.
	return Color(rgb.r * energy, rgb.g * energy, rgb.b * energy, alpha)
