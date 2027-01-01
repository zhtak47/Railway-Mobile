extends RefCounted

# Only the mission clock and the locomotive's position drive the weather.
# Both already belong to the checkpoint, including saves predating this module.
const PERIOD := 300.0
const OUTLOOK := "出库晴间云 · 5 分后转雨 · 河岸有雾"
var _stamp := -1.0
var _pos := Vector2.INF
var _sky := Vector4.ZERO


func sample(sim) -> Vector4:
	if sim.bundle.is_empty() or not sim.bundle.level.get("grand", false):
		return Vector4.ZERO
	var pos: Vector2 = sim.player.find_loco().pos
	var clock: float = sim.sim_time
	if clock == _stamp and pos == _pos:
		return _sky
	_stamp = clock
	_pos = pos
	var mist := 0.0
	for river: Dictionary in sim.bundle.level.terrain.rivers:
		var shore := absf(river_at(river.points, pos.y).x - pos.x)
		mist = maxf(mist, 1.0 - smoothstep(320.0, 1240.0, shore))
	var t := fposmod(clock, PERIOD * 3.0)
	var rain := smoothstep(PERIOD - 5.0, PERIOD + 5.0, t) * (1.0 - smoothstep(PERIOD * 2.0 - 5.0, PERIOD * 2.0 + 5.0, t))
	var dust := 1.0 - smoothstep(2250.0, 6900.0, absf(pos.x - sim.graph.nodes.sw_east_split.pos.x))
	var overcast := smoothstep(PERIOD * 2.0 - 5.0, PERIOD * 2.0 + 5.0, t)
	overcast *= 1.0 - smoothstep(PERIOD * 3.0 - 10.0, PERIOD * 3.0, t)
	var clouds := maxf(rain, 0.27 + 0.50 * overcast - 0.15 * cos(clock * 0.195))
	_sky = Vector4(rain, mist, dust * (1.0 - mist) * (1.0 - rain), clouds)
	return _sky


func stop_factor(sim) -> float:
	return 1.0 if sim.difficulty_index == 0 or sim.has_skill("E02") else 1.0 + 0.06 * sample(sim).x


func sight_factor(sim) -> float:
	return 0.85 if sim.difficulty_index != 0 and sample(sim).y >= 0.53 else 1.0


func forecast(sim) -> String:
	if not sim.bundle.level.get("grand", false):
		return ""
	var t := fposmod(sim.sim_time, PERIOD * 3.0)
	for i in [1, 2, 3]:
		var left: float = i * PERIOD - t
		if left > 0 and left <= 30.0:
			return "%d秒后%s" % [ceili(left), ["转雨", "雨停", "放晴"][i - 1]]
	return ""


static func river_at(points: Array, y: float) -> Vector2:
	for i in range(1, points.size()):
		if points[i][1] >= y or i == points.size() - 1:
			var t := inverse_lerp(float(points[i - 1][1]), float(points[i][1]), y)
			return Vector2(lerpf(points[i - 1][0], points[i][0], t), y)
	return Vector2.ZERO
