extends RefCounted
## R03-D day clock. Pure, static, scene-free; no autoload and no view code.

const DEFAULT_START_HOUR := 12.0
const DEFAULT_DAY_SECONDS := 0.0
const MIN_DAY_SECONDS := 1.0
const MAX_DAY_SECONDS := 604800.0
const BOUNDARY_HOURS := [0.0, 6.0, 12.0, 18.0]
const MAX_PHASE_EVENTS := 4096


static func _finite_number(value: Variant) -> bool:
	return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and is_finite(float(value))


static func validate_start_hour(value: Variant) -> String:
	if not _finite_number(value):
		return "start_hour 必须是有限数字（0<=h<24）"
	var hour: float = float(value)
	if hour < 0.0 or hour >= 24.0:
		return "start_hour 超出范围，必须满足 0<=h<24"
	return ""


static func validate_day_seconds(value: Variant) -> String:
	if not _finite_number(value):
		return "day_seconds 必须是有限数字（0 或 1..604800）"
	var seconds: float = float(value)
	if seconds == 0.0:
		return ""
	if seconds < MIN_DAY_SECONDS or seconds > MAX_DAY_SECONDS:
		return "day_seconds 超出范围，必须为 0（固定）或 1..604800 秒/日"
	return ""


static func validate_sim_time(value: Variant) -> String:
	if not _finite_number(value):
		return "sim_time 必须是有限且非负的数字"
	if float(value) < 0.0:
		return "sim_time 不能为负"
	return ""


static func validate_config(start_hour: Variant, day_seconds: Variant) -> String:
	var start_error := validate_start_hour(start_hour)
	if not start_error.is_empty():
		return start_error
	return validate_day_seconds(day_seconds)


## Returns the day fraction in hours. Invalid input is rejected as NAN, never
## divided by zero and never looped over. day_seconds == 0 is a fixed clock.
static func hour_at(start_hour: Variant, day_seconds: Variant, sim_time: Variant) -> float:
	if not validate_config(start_hour, day_seconds).is_empty():
		return NAN
	if not validate_sim_time(sim_time).is_empty():
		return NAN
	if float(day_seconds) == 0.0:
		return float(start_hour)
	var value: float = fposmod(float(start_hour) + fposmod(float(sim_time),float(day_seconds)) * 24.0 / float(day_seconds), 24.0)
	if not is_finite(value):
		return NAN
	return value


static func phase_name(boundary_hour: Variant) -> String:
	var hour: float = float(boundary_hour)
	if hour == 0.0:
		return "midnight"
	if hour == 6.0:
		return "morning"
	if hour == 12.0:
		return "noon"
	if hour == 18.0:
		return "evening"
	return ""


# Quarter-day index, with the same endpoint convention on either side of a tick.
# 60 Hz accumulation can land a few nanoseconds short of an exact boundary.
static func quarter(start: float, period: float, seconds: float) -> int:
	return floori(start / 6.0 + (seconds + 1.0e-8) * 4.0 / period)

static func phase_events_between(start_hour: Variant, day_seconds: Variant, from_time: Variant, to_time: Variant) -> Array:
	if not validate_config(start_hour,day_seconds).is_empty() or float(day_seconds)==0.0:
		return []
	if not validate_sim_time(from_time).is_empty() or not validate_sim_time(to_time).is_empty():
		return []
	var period := float(day_seconds)
	var start := float(start_hour)
	if to_time <= from_time or (to_time - from_time) / period > MAX_PHASE_EVENTS/4 or to_time/period>1.0e12:
		return []
	var first := quarter(start, period, from_time)
	var last := quarter(start, period, to_time)
	var out := []
	for index in range(first+1, last+1):
		var hour: float = BOUNDARY_HOURS[index%4]
		out.append({"time":(index*6.0-start)*period/24.0, "hour":hour,
			"phase":phase_name(hour),"day_index":floori(index/4.0)})
	return out
