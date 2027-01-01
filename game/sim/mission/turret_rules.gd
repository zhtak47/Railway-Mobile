extends RefCounted

# Only primitive values cross into projectiles. Enemies carry short-lived effects,
# so saved volleys and retries never retain a reference to the previous world.
const FREIGHT := ["mission_passenger", "mission_cargo", "freight", "bounty"]


static func prepare(proj: Dictionary, spec: Dictionary, sim) -> void:
	if proj.side == "enemy":
		return
	var effect := String(spec.get("effect", ""))
	if effect.is_empty():
		return
	proj.effect = effect
	match effect:
		"last":
			if spec.burst_left == 0:
				proj.damage *= 2.0
		"pace":
			if absf(sim.player.speed_kmh) >= 60.0:
				proj.damage *= 1.5
		"escort":
			for car in sim.player.cars:
				if car.role in FREIGHT and car.hp > 0 and car.hp < car.max_hp:
					proj.damage *= 1.6
					break
		"tail":
			var loco: Dictionary = sim.player.find_loco()
			if Vector2.from_angle(proj.angle).dot(Vector2.from_angle(loco.angle)) < 0.0:
				proj.damage *= 1.8
		"echo":
			if spec.burst_left == 0:
				proj.splash_radius += 22.0


static func structure_multiplier(proj: Dictionary) -> float:
	match proj.get("effect", ""):
		"siege", "siege_auto": return 2.0
		"quarry": return 3.0
		"breaker": return 1.8
	return 1.0


static func multiplier(proj: Dictionary, en: Dictionary) -> float:
	var boost := 1.3 if en.get("marked", 0.0) > 0.0 else 1.0
	match proj.get("effect", ""):
		"light":
			if en.max_hp <= 50.0: boost *= 2.0
		"heavy":
			if en.armor >= 0.2: boost *= 1.7
		"opener":
			if en.hp >= en.max_hp: boost *= 1.6
		"air":
			if en.domain == "air": boost *= 2.0
		"skyburst":
			if en.domain == "air": boost *= 1.2
		"hunter":
			if en.move_speed >= 90.0: boost *= 1.7
		"finish":
			if en.hp < en.max_hp * 0.4: boost *= 2.0
		"drum":
			if en.get("drum", 0) == 2: boost *= 2.0
		"rivet":
			if en.get("rivet", 0) == 1: boost *= 1.6
	return boost


static func _mend(cars: Array, amount: float, freight_only: bool) -> void:
	var chosen := {}
	var lowest := 1.0
	for car in cars:
		if car.hp <= 0.0 or (freight_only and car.role not in FREIGHT):
			continue
		var fraction: float = car.hp / float(car.max_hp)
		if fraction < lowest:
			lowest = fraction
			chosen = car
	if not chosen.is_empty():
		chosen.hp = minf(chosen.max_hp, chosen.hp + amount)


static func on_hit(sim, proj: Dictionary, en: Dictionary, direct: bool) -> void:
	var effect := String(proj.get("effect", ""))
	match effect:
		"rescue":
			if en.hp <= 0.0:
				_mend(sim.player.cars, 3.0, false)
		"medic":
			if direct:
				_mend(sim.player.cars, 1.5, true)
		"patch":
			if direct:
				_mend([sim.player.find_loco()], 4.0 if absf(sim.player.speed_kmh) <= 20.0 else 2.0, false)
		"dynamo":
			if direct:
				sim.fuel_pct = minf(100.0, sim.fuel_pct + 0.18)
		"drum", "rivet":
			if direct:
				en[effect] = (int(en.get(effect, 0)) + 1) % (3 if effect == "drum" else 2)
				en[effect + "_time"] = 2.0
		"stagger":
			en.cooldown = minf(en.cooldown + 0.48, en.reload_sec + 0.48)
		"mark", "link":
			en.marked = 2.0
		"wind":
			if en.domain == "air": en.slowed = 2.0
		"slow":
			en.slowed = 2.0
		"jam":
			en.jammed = 2.0
		"shunt":
			if direct and en.domain == "ground" and absf(sim.player.speed_kmh) <= 20.0 and not en.has("snare_wait"):
				en.snared = 1.0
				en.snare_wait = 3.0


# X controls movement, Y controls the rate at which the attack clock ticks.
static func tick_enemy(en: Dictionary, dt: float) -> Vector2:
	var pace := Vector2.ONE
	if en.has("snared"):
		pace.x = 0.0
	elif en.has("slowed"):
		pace.x = 0.5
	if en.has("jammed"):
		pace.y = 0.5
	for key in ["marked", "slowed", "jammed", "snared", "snare_wait", "drum_time", "rivet_time"]:
		if en.has(key):
			en[key] -= dt
			if en[key] <= 0.0:
				en.erase(key)
				if key == "drum_time": en.erase("drum")
				if key == "rivet_time": en.erase("rivet")
	return pace

