extends RefCounted
const Multiple := preload("res://sim/train/mu_drive.gd")

# kg-equivalent game load points stay separate from the locomotive's own mass.
# Forces in kN, speed in m/s, mass in t, work in kJ. Timings are compressed for play.
const TONNES_PER_POINT := 0.025
const TIME_RATE := 8.0
const RATE := 3.6 * TIME_RATE
const AUX_KW := 0.30

# R11: the drive builds pressure over play time. Values are seconds in the
# existing compressed physics clock, not real-world locomotive timings.
const TRACTION_BUILD_SEC := {"steam":0.95, "diesel":0.62, "electric":0.28, "dual":0.45}
const SERVICE_BUILD_SEC := {"steam":0.42, "diesel":0.34, "electric":0.26, "dual":0.30}
const EMERGENCY_BUILD_SEC := {"steam":0.11, "diesel":0.09, "electric":0.06, "dual":0.08}
const TRACTION_RELEASE_RATE := 2.4
const BRAKE_RELEASE_RATE := 3.2


static func mass(spec: Dictionary, load_weight: float) -> float:
	return float(spec.mass_t) + load_weight * TONNES_PER_POINT


static func resistance(mass_t: float, v: float) -> float:
	# Davis rolling, speed-dependent bearing losses and aerodynamic drag.
	return mass_t * (0.033 + 0.00048 * v) + 0.008 * v * v


# The campaign compresses the Taurus boost into a passing-speed band.
static func boost_kw(spec: Dictionary, speed: float) -> float:
	return 600.0 if spec.get("trait","") == "booster" and speed >= 60.0 and speed < 120.0 else 0.0


static func low_speed_pull(ability: String, ratio: float, reverse: bool) -> float:
	match ability:
		"tank": return 1.12 if reverse else 1.0
		"pit": return 1.10
		"gear": return 1.08
		"drivers": return 1.12 if ratio >= 0.75 else 1.0
		"equalize", "compensate": return 1.10 if ratio >= 0.75 else 1.0
		"ore": return 1.12 if ratio >= 0.90 else 1.0
	return 1.0


static func pull(spec: Dictionary, mass_t: float, speed: float, auxiliary: float, ratio: float, reverse: bool) -> float:
	var v := speed / 3.6
	var nominal := mass(spec, 0.70 * float(spec.get("nominal_limit",spec.max_traction_weight)))
	var adhesion: float = nominal * spec.base_accel / RATE + auxiliary * 0.026
	var power: float = spec.power_kw + auxiliary * AUX_KW
	var force := minf(adhesion, power / maxf(7.0, v))
	if spec.has("tractive_kn"):
		# Apply starting aid to the driven axles only, then cap by available power.
		var factor := low_speed_pull(spec.trait,ratio,reverse) if speed <= 25.0 else 1.0
		adhesion = float(spec.tractive_kn) * factor + auxiliary * 0.026
		force = minf(adhesion, (power + boost_kw(spec,speed)) / maxf(1.0,v))
	var rate := maxf(0.0, force - resistance(mass_t, v)) * RATE / mass_t
	match spec.get("trait",""):
		"yard":
			if reverse: rate *= 1.30
		"haul":
			if ratio >= 0.75: rate *= 1.25
		"sprint":
			if speed >= 60.0: rate *= 1.25
		"boost":
			if speed <= 25.0: rate *= 1.40
	return rate


static func service(spec: Dictionary, mass_t: float, speed: float, auxiliary: float, brake_bonus: float) -> float:
	# The automatic train brake includes the wagons. Motor braking assists powered axles.
	var nominal := mass(spec, 0.70 * float(spec.get("nominal_limit",spec.max_traction_weight)))
	var force: float = (0.72 * nominal + 0.28 * mass_t) * spec.base_brake * 0.52 / RATE
	if spec.propulsion != "steam":
		force += spec.power_kw * (0.013 if spec.propulsion == "diesel" else 0.020)
	force += auxiliary * AUX_KW * 0.013
	if spec.get("trait","") == "dock" and speed <= 30.0:
		force *= 1.50
	elif spec.get("trait","") == "resistor" and speed > 30.0:
		force *= 1.08
	elif spec.get("trait","") == "mixed" and speed <= 30.0:
		force *= 1.10
	return force * RATE / mass_t * (1.0 + brake_bonus * 0.01)


static func preview(spec: Dictionary, load_weight: float, auxiliary: float, brake_bonus: float, rear_loco := false) -> Dictionary:
	var mass_t := mass(spec, load_weight) + (float(spec.mass_t) if rear_loco else 0.0)
	var ratio: float = load_weight / (spec.max_traction_weight + auxiliary)
	return {"power_kw":spec.power_kw + auxiliary * AUX_KW, "mass_t":mass_t,
		"accel":pull(spec,mass_t,0.0,auxiliary,ratio,false),
		"brake":service(spec,mass_t,0.0,auxiliary,brake_bonus)}


static func _propulsion(spec: Dictionary) -> String:
	var kind := String(spec.get("propulsion", "steam"))
	return kind if TRACTION_BUILD_SEC.has(kind) else "steam"


static func _car_count(sim) -> int:
	return maxi(1, sim.player.cars.size())


static func traction_build_time(sim, loco: Dictionary, spec: Dictionary, ratio: float) -> float:
	# Steam needs boiler pressure; electric drive is quickest; diesel and the
	# dual-mode unit sit between them. A fuller train lengthens the build.
	var base: float = float(TRACTION_BUILD_SEC.get(_propulsion(spec), 0.95))
	var load := clampf(ratio, 0.0, 1.25)
	if loco.trait == "fluid" or (loco.trait == "artic" and load >= 0.75):
		base *= 0.85
	return maxf(0.08, base * (1.0 + 0.35 * load))


static func brake_build_time(sim, loco: Dictionary, spec: Dictionary, emergency: bool) -> float:
	if loco.has("mu_group"):
		return Multiple.brake_delay(sim, emergency)
	# Brake pressure travels through the consist. Extra cars lengthen the brief
	# service build; an emergency application uses the fast auxiliary reservoir.
	var kind := _propulsion(spec)
	var extra := float(_car_count(sim) - 1)
	if emergency:
		var fast: float = float(EMERGENCY_BUILD_SEC.get(kind, 0.10))
		return clampf(fast + 0.006 * extra, 0.04, 0.45)
	var normal: float = float(SERVICE_BUILD_SEC.get(kind, 0.42))
	return clampf(normal + 0.028 * extra, 0.12, 1.25)


static func full_brake_rate(sim, loco: Dictionary, speed: float, emergency: bool, wet: float) -> float:
	if loco.has("mu_group"):
		return Multiple.brake(sim, speed, emergency, wet) * (float(sim.STOP_BOOST) if emergency else 1.0)
	# Steady full-pressure deceleration for a given forecast wetness, including
	# crew and emergency factors. Distance prediction and Drive.step share it.
	var mass_t: float = sim.train_mass_t()
	var aux := float(sim._special.get("tractor", 0.0))
	var bonus := float(sim._special.get("brake", 0.0))
	var rate: float = service(loco, mass_t, speed, aux, bonus) * sim.crew.brake_factor(speed, emergency, wet)
	return rate * (float(sim.STOP_BOOST) if emergency else 1.0)


static func _ramp_time_to_speed(s0: float, build: float, decel: float, build_sec: float, target: float) -> float:
	# During the linear build: s(t) = s0 - c*(b*t + t*t/(2*T)).
	# Use the cancellation-safe positive root.
	var gap := s0 - target
	if gap <= 0.0 or decel <= 0.0:
		return 0.0
	var linear := decel * build
	var disc := linear * linear + 2.0 * decel / build_sec * gap
	var denom := linear + sqrt(maxf(0.0, disc))
	if denom <= 1e-9:
		return 0.0
	return 2.0 * gap / denom


static func _ramp_distance(s0: float, decel: float, build: float, build_sec: float, t: float) -> float:
	# Integral of s(t) from 0 to t: km/h seconds, multiply by units_per_kmh.
	return s0 * t - decel * (0.5 * build * t * t + t * t * t / (6.0 * build_sec))


static func _build_state(loco: Dictionary, key: String, moving: bool) -> float:
	# New steps always write both build keys. A pre-R11 snapshot has neither:
	# resume legacy traction while moving. Never assume an application
	# of the brakes just because a train is moving.
	if loco.has(key):
		return clampf(float(loco.get(key, 0.0)), 0.0, 1.0)
	return 1.0 if moving and key == "drive_build" else 0.0


static func stopping_distance_u(sim, loco: Dictionary, emergency := false, forecast_wet := -1.0) -> float:
	var s := absf(sim.player.speed_kmh)
	if s <= 0.0 or loco.is_empty():
		return 0.0
	var specs: Dictionary = sim.bundle.get("locos", {})
	if not specs.has(loco.catalog_id):
		return 0.0
	var spec: Dictionary = specs[loco.catalog_id]
	var wet: float = sim.weather.stop_factor(sim) if forecast_wet < 0.0 else forecast_wet
	var build_sec := brake_build_time(sim, loco, spec, emergency)
	var build := _build_state(loco, "brake_build", s > 0.0)
	var distance := 0.0
	var guard := 0
	while s > 1e-5 and guard < 16:
		guard += 1
		var c := full_brake_rate(sim, loco, s, emergency, wet)
		if c <= 1e-6:
			break
		if build < 1.0 - 1e-9:
			var t_one := (1.0 - build) * build_sec
			var t_leave := minf(t_one, _ramp_time_to_speed(s, build, c, build_sec, 0.0))
			var crossed_30 := false
			if s > 30.0:
				var t_30 := _ramp_time_to_speed(s, build, c, build_sec, 30.0)
				if t_30 > 0.0 and t_30 < t_leave:
					t_leave = t_30
					crossed_30 = true
			distance += _ramp_distance(s, c, build, build_sec, t_leave)
			var after_ramp := s - c * (build * t_leave + t_leave * t_leave / (2.0 * build_sec))
			build = minf(1.0, build + t_leave / build_sec)
			s = 30.0 if crossed_30 else maxf(0.0, after_ramp)
		else:
			if s > 30.0:
				var t_30 := (s - 30.0) / c
				distance += s * t_30 - 0.5 * c * t_30 * t_30
				s = 30.0
			else:
				distance += s * s / (2.0 * c)
				s = 0.0
	# A pending reversal pause keeps the train rolling before the brake applies.
	if sim.shift_delay > 0.0:
		distance += absf(sim.player.speed_kmh) * minf(sim.shift_delay, 10.0)
	return distance * sim.units_per_kmh


static func step(sim, loco: Dictionary, dt: float) -> void:
	if loco.has("mu_group"):
		Multiple.step(sim, loco, dt)
		return
	var train: SimConsist = sim.player
	var spec: Dictionary = sim.bundle.locos[loco.catalog_id]
	var weight := train.total_weight()
	var mass_t: float = sim.train_mass_t()
	var initial := train.speed_kmh
	var speed := absf(initial)
	var v0 := speed / 3.6
	var drag := resistance(mass_t,v0)
	var drag_rate := drag * RATE / maxf(mass_t, 0.001)
	var sign_dir := train.cab_sign()
	var target := sign_dir * clampf(train.target_speed_kmh * sign_dir, sim.throttle_notches[0], loco.max_speed_kmh)
	if weight > loco.max_traction_weight:
		target = clampf(target, -15.0, 15.0)
		if sim.has_skill("M12") and target != train.target_speed_kmh:
			train.target_speed_kmh = target
			train.throttle_index = sim._nearest_notch(target)
			sim.skill_note("M12","目标限速")
	var reversing := initial * target < 0
	var braking := reversing or absf(target) < speed
	var coast: bool = sim.coasting or (sim.fuel_pct <= 0 and not braking)
	var previous: float = sim.fuel_pct
	var drive_build := _build_state(loco, "drive_build", speed > 0.0)
	var brake_build := _build_state(loco, "brake_build", speed > 0.0)
	var drive_fraction := 0.0
	var brake_fraction := 0.0
	var full_drive := 0.0
	var aligned := is_zero_approx(initial) or signf(initial) == signf(target)
	var can_drive := not coast and not braking and absf(target) > 0.0001 and previous > 0.0 and aligned
	if sim.shift_delay > 0.0:
		sim.shift_delay = maxf(0.0, sim.shift_delay - dt)
		drive_build = 0.0
		brake_build = 0.0
	elif coast:
		drive_build = maxf(0.0, drive_build - TRACTION_RELEASE_RATE * dt)
		brake_build = maxf(0.0, brake_build - BRAKE_RELEASE_RATE * dt)
		train.speed_kmh = move_toward(initial, 0.0, drag * RATE / mass_t * dt)
	elif braking:
		drive_build = maxf(0.0, drive_build - TRACTION_RELEASE_RATE * dt)
		# Integrate the linear pressure ramp across this tick. Using only the
		# post-increment value would bias a full build one half tick early and
		# make the closed-form stopping point disagree with the sampled drive.
		var previous_build := brake_build
		brake_build = minf(1.0, brake_build + dt / brake_build_time(sim, loco, spec, sim.emergency_braking))
		var applied_build := 0.5 * (previous_build + brake_build)
		var rate: float = sim.current_effective_accel_kmh_s(true, applied_build)
		if sim.emergency_braking:
			rate *= sim.STOP_BOOST
		train.speed_kmh = move_toward(initial, 0.0 if reversing else target, rate * dt)
		if train.speed_kmh == 0.0:
			brake_build = 0.0
		if reversing and train.speed_kmh == 0.0:
			if sim.has_skill("M04"):
				sim.skill_note("M04","已换向")
			else:
				sim.shift_delay = 0.08 if not sim.crew.roles.is_empty() and sim.crew.roles[1] == 0 else 0.15
	elif can_drive:
		brake_build = maxf(0.0, brake_build - BRAKE_RELEASE_RATE * dt)
		var ratio := weight / maxf(1.0, loco.max_traction_weight)
		var build_sec := traction_build_time(sim, loco, spec, ratio)
		drive_build = minf(1.0, drive_build + dt / maxf(0.001, build_sec))
		full_drive = sim.current_effective_accel_kmh_s(false)
		var rate := maxf(0.0, full_drive) * drive_build
		if rate > 0.0:
			train.speed_kmh = move_toward(initial, target, rate * dt)
	elif speed == 0.0:
		# Resting at neutral clears both build states, including after a retry
		# restores a snapshot taken during acceleration or braking.
		drive_build = 0.0
		brake_build = 0.0
	else:
		drive_build = maxf(0.0, drive_build - TRACTION_RELEASE_RATE * dt)
		brake_build = maxf(0.0, brake_build - BRAKE_RELEASE_RATE * dt)

	var v1 := absf(train.speed_kmh) / 3.6
	var kinetic := 0.5 * mass_t * (v1*v1 - v0*v0)
	var work := drag * (v0+v1) * 0.5 * TIME_RATE * dt
	var per_point: float = spec.usable_kwh * 36.0
	var credit: float = loco.get("regen_credit",0.0)
	var gain := 0.0
	var cost := 0.0
	sim.power_kw = 0.0
	if kinetic < 0.0:
		# Only the paid share of lost kinetic energy is eligible. Coasting never deposits energy.
		var released := credit * (1.0 - v1*v1/(v0*v0))
		credit = maxf(0.0, credit - released)
		if not coast:
			var mechanical := maxf(0.0, -kinetic - work)
			if not sim.emergency_braking or sim.has_skill("M05"):
				var efficiency := 0.50 if loco.trait=="regen" else float(spec.get("regen_fraction",0.24 if spec.propulsion=="electric" else 0.0))
				if sim.emergency_braking:
					efficiency = 0.18
					if released > 0.0 and not sim.skill_state.get("counts",{}).has("M05"):
						sim.skill_note("M05","回收中")
				var recoverable := minf(mechanical, sim.rated_power_kw() * TIME_RATE * dt)
				gain = minf(released, recoverable / per_point) * efficiency
				sim.power_kw = -gain * per_point / (TIME_RATE * dt)
			# Refilling the brake system costs much less than pulling away again.
			cost = mechanical * (0.055 if sim.emergency_braking else 0.012) / per_point
	elif not coast and v1 > 0.0:
		var factor := 0.7 if loco.trait == "economy" else (0.50 if loco.trait == "cruise" and speed >= 70.0 else 1.0)
		if loco.trait == "gevo" or (loco.trait == "chopper" and speed <= 25.0):
			factor = 0.92
		# Charge acceleration and distance separately. Cruise savings never create brake credit.
		var distance_factor := factor
		if is_zero_approx(kinetic):
			if loco.trait == "feed":
				distance_factor = 0.92
			elif speed >= 70.0 and (loco.trait == "stream" or (loco.trait == "passenger" and weight <= 0.5 * loco.max_traction_weight)):
				distance_factor = 0.88
		var cruise: float = work * distance_factor / sim.route_scale
		var available: float = maxf(0.0, previous * per_point - cruise) / factor
		if kinetic > available:
			kinetic = available
			train.speed_kmh = signf(train.speed_kmh) * 3.6 * sqrt(v0*v0 + 2.0*kinetic/mass_t)
		var paid := kinetic * factor / per_point
		credit += paid
		cost = paid + cruise / per_point
		sim.power_kw = minf((work + kinetic) / (TIME_RATE * dt), (sim.rated_power_kw() + boost_kw(loco,speed)) * (1.25 if loco.trait=="sprint" and speed >= 60.0 else 1.0))
	
	# Publish actual delivery after the energy cap, not just the requested notch.
	if absf(train.speed_kmh) <= 1e-9:
		train.speed_kmh = 0.0
		drive_fraction = 0.0
		brake_fraction = 0.0
	elif not coast and braking:
		var real_full: float = sim.current_effective_accel_kmh_s(true)
		if sim.emergency_braking:
			real_full *= sim.STOP_BOOST
		if real_full > 0.0:
			brake_fraction = clampf(((speed - absf(train.speed_kmh)) / dt) / real_full, 0.0, 1.0)
	elif not coast and can_drive and full_drive > 0.0:
		var net := maxf(0.0, (absf(train.speed_kmh) - speed) / dt)
		var gross_full := full_drive + drag_rate
		if gross_full > 1e-6:
			if net > 1e-5:
				drive_fraction = clampf((net + drag_rate) / gross_full, 0.0, 1.0)
			elif absf(absf(train.speed_kmh) - absf(target)) <= 1e-4 and sim.fuel_pct > 0.0:
				# At the selected speed the engine balances drag rather than producing acceleration.
				drive_fraction = clampf(drag_rate / gross_full, 0.0, 1.0)
	loco["drive_build"] = clampf(drive_build, 0.0, 1.0)
	loco["brake_build"] = clampf(brake_build, 0.0, 1.0)
	loco["drive_effort"] = clampf(drive_fraction, 0.0, 1.0)
	loco["brake_effort"] = clampf(brake_fraction, 0.0, 1.0)
	loco.regen_credit = credit if train.speed_kmh != 0.0 else 0.0
	sim.fuel_pct = clampf(previous - cost + gain, 0.0, 100.0)
	sim.burn_per_sec = (previous - sim.fuel_pct) / dt
	sim._feed_engine(loco, dt)
	if previous > 15.0 and sim.fuel_pct <= 15.0:
		sim._emit("ENERGY_LOW")
	if previous > 0.0 and sim.fuel_pct == 0.0:
		sim._emit("ENERGY_EMPTY")
	if train.speed_kmh == 0.0 and (sim.coasting or sim.fuel_pct == 0.0):
		sim.coasting = false
		train.target_speed_kmh = 0.0
		train.throttle_index = sim._zero_notch_index()
