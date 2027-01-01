extends RefCounted
## Per-scene visual policy for R02. It only gates existing render branches; it
## never calls simulation code, touches saves, or changes HUD/signal output.
## Defaults are deliberately the legacy path: master off means every allows()
## check returns true, including when an individual flag is false.

signal changed

const FEATURES: Array[String] = ["daylight", "lights", "scars", "smoke", "materials"]

var master := false:
	set(value):
		if master == value:
			return
		master = value
		changed.emit()
# Renderer fallbacks are independent of saved mission and player settings.
var solar_cover := 0.0:
	set(value):
		solar_cover = snappedf(clampf(value,0.,1.),.01)
var cast_shadows := true
var soft_beams := true
var distant_smoke := true
var embers := true
var daylight := true:
	set(value):
		if daylight == value:
			return
		daylight = value
		changed.emit()
var lights := true:
	set(value):
		if lights == value:
			return
		lights = value
		changed.emit()
var scars := true:
	set(value):
		if scars == value:
			return
		scars = value
		changed.emit()
var smoke := true:
	set(value):
		if smoke == value:
			return
		smoke = value
		changed.emit()
var materials := true:
	set(value):
		if materials == value:
			return
		materials = value
		changed.emit()


func set_master(value: bool) -> void:
	master = value


func set_feature(name: String, value: bool) -> bool:
	match name:
		"daylight":
			daylight = value
		"lights":
			lights = value
		"scars":
			scars = value
		"smoke":
			smoke = value
		"materials":
			materials = value
		_:
			return false
	return true


func feature(name: String) -> bool:
	match name:
		"daylight":
			return daylight
		"lights":
			return lights
		"scars":
			return scars
		"smoke":
			return smoke
		"materials":
			return materials
	return false


## A feature runs only when the opt-in master is on and its own switch is on.
## With master off the legacy path is untouched, whatever the individual flags say.
func allows(name: String) -> bool:
	if not master:
		return true
	return feature(name)


func lamp_strength(sim) -> float:
	if not master or not daylight or not lights:
		return 0.0
	var night:float = preload("res://view/battle/day_colors.gd").sample(sim.day_hour()).night
	return smoothstep(.03,.84,night)


func begin_day(sim) -> void:
	daylight = true
	master = sim.day_seconds > 0.0 or sim.start_hour != 12.0


func toggle_day(sim) -> String:
	if sim.day_seconds == 0.0 and sim.start_hour == 12.0:
		return "本图固定正午"
	daylight = not daylight if master else true
	master = true
	if not daylight:
		return "原画日色  /  F9 恢复"
	var minute := floori(sim.day_hour()*60.0)
	return "日照  %02d:%02d  /  F9 原画" % [minute/60,minute%60]


func reset() -> void:
	master = false
	solar_cover = 0.
	cast_shadows = true
	soft_beams = true
	distant_smoke = true
	embers = true
	daylight = true
	lights = true
	scars = true
	smoke = true
	materials = true


func snapshot() -> Dictionary:
	return {
		"master": master,
		"flags": {
			"daylight": daylight,
			"lights": lights,
			"scars": scars,
			"smoke": smoke,
			"materials": materials,
		},
		"allowed": {
			"daylight": allows("daylight"),
			"lights": allows("lights"),
			"scars": allows("scars"),
			"smoke": allows("smoke"),
			"materials": allows("materials"),
		},
	}
