extends RefCounted

# Mono PCM, built once. Use a private noise source so audio never advances the game's RNG.
const RATE := 22050
static var bank := {}


static func samples() -> Dictionary:
	if bank.is_empty():
		bank = {
			"exhaust": _make("exhaust", 0.285),
			"exhaust_return": _make("exhaust_return", 0.24),
			"wheel": _make("wheel", 0.115),
			"release": _make("release", 0.43),
			"shoes": _make("shoes", 1.0, true),
			"motor": _make("motor", 1.0, true),
		}
	return bank


static func _make(kind: String, seconds: float, loop := false) -> AudioStreamWAV:
	var clip := AudioStreamWAV.new()
	clip.mix_rate = RATE
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	var count := roundi(seconds * RATE)
	var data := PackedByteArray()
	data.resize(2 * count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2407 if kind == "exhaust_return" else 1138
	var low := 0.0
	var mid := 0.0
	for i in count:
		var t := float(i) / RATE
		var a := TAU * t
		var white := rng.randf_range(-1.0, 1.0)
		mid += 0.39 * (white - mid)
		low += 0.085 * (mid - low)
		var x := 0.0
		match kind:
			"exhaust", "exhaust_return":
				# Low pressure knock, then a wider, longer breath.
				x = (1.20 * low + 0.16 * sin(a * (85.0 - 102.0*t))) * exp(-14.0*t)
				x += (mid - low) * (0.43 + 0.12*sin(a*11.0)) * exp(-7.0*t)
				x += 0.078 * sin(a * (191.0 + 23.0*cos(a*1.7))) * exp(-9.0*t)
				x *= smoothstep(0.0, 0.043 if kind == "exhaust" else 0.028, t)
			"wheel":
				x = (0.4 * white + 0.28 * sin(a * 1463.0)) * exp(-103.0*t)
				x += (0.52 * sin(a * 167.0) + 0.29 * sin(a * 441.0)) * exp(-36.0*t)
			"release":
				x = (white - mid) * 0.51 + (mid - low) * 0.72
				x *= smoothstep(0.0, 0.023, t) * exp(-7.5*t)
			"shoes":
				x = 0.32 * (mid - low) + 0.07 * (white - mid)
				x += (0.15 * sin(a*903.0 + 0.6*sin(a*7.0)) + 0.08 * sin(a*1571.0)) * (0.57 + 0.43*sin(a*9.0))
				x *= 0.79 + 0.14 * cos(a*3.0) + 0.07 * sin(a*11.0)
			"motor":
				# Whole cycles across the loop, with gear mesh and sidebands.
				x = 0.25 * sin(a*116.0) + 0.22 * sin(a*232.0)
				x += (0.16 * sin(a*464.0) + 0.084 * sin(a*696.0)) * (0.8 + 0.2*cos(a*13.0))
				x += 0.068 * sin(a*1053.0 + 0.12*sin(a*23.0)) + 0.055 * sin(a*249.0)
		if kind != "motor":
			x *= smoothstep(0.0, 0.0009 if kind == "wheel" else 0.006, minf(t, seconds-t))
		data.encode_s16(2*i, clampi(roundi(25800.0*x), -32767, 32767))
	clip.data = data
	if loop:
		clip.loop_mode = AudioStreamWAV.LOOP_FORWARD
		clip.loop_end = count
	return clip
