extends RefCounted

# Each variant inherits its mount's drive. Peak degrees/s and seconds to reach it.
const DRIVES := {
	"turret_mg": Vector2(420, 0.067),
	"turret_flak": Vector2(360, 0.08),
	"turret_cannon": Vector2(240, 0.11),
	"turret_twin_cannon": Vector2(210, 0.13),
	"turret_bunker_buster": Vector2(165, 0.16),
	"turret_heavy_howitzer": Vector2(135, 0.20),
}


static func limits(spec: Dictionary) -> Vector2:
	var drive: Vector2 = DRIVES.get(spec.get("art_base",spec.id), DRIVES.turret_cannon)
	return Vector2(deg_to_rad(drive.x), deg_to_rad(drive.x) / drive.y)


# Aim ahead only along the aircraft's current flight segment, never past a turn.
static func air_aim(target: Dictionary, origin: Vector2, speed: float) -> Vector2:
	var pos: Vector2 = target.pos
	if target.has("watch_delay") or target.wp_index >= target.waypoints.size():
		return pos
	var goal: Vector2 = target.waypoints[target.wp_index]
	var velocity := pos.direction_to(goal) * float(target.move_speed)
	if target.has("slowed"):
		velocity *= 0.5
	var closing := speed - velocity.dot(origin.direction_to(pos))
	var flight := maxf(0.0, origin.distance_to(pos) - 20.0) / maxf(1.0, closing)
	return pos.move_toward(goal, velocity.length() * flight)


static func step(t: Dictionary, hull: float, direction: Vector2, dt: float) -> bool:
	# The hull carries the ring. Its motor speed is measured relative to the car.
	var bearing := float(t.world_angle) + angle_difference(t.get("hull_angle", hull), hull)
	t.hull_angle = hull
	var drive: Vector2 = t.traverse
	var dv := drive.y * dt
	var tracking := not direction.is_zero_approx()
	var goal := direction.angle() if tracking else bearing
	var error := angle_difference(bearing, goal)
	# Sum the braking ticks v, v-dv, ... so the final fractional step lands on target.
	var ticks := maxf(1.0, ceilf(sqrt(2.0 * absf(error) / (dv * dt) + 0.25) - 0.5))
	var brake_speed := absf(error) / (ticks * dt) + 0.5 * (ticks - 1.0) * dv
	var desired := signf(error) * minf(drive.x, brake_speed)
	t.turn_speed = move_toward(float(t.turn_speed), desired, dv)
	t.world_angle = wrapf(bearing + float(t.turn_speed) * dt, -PI, PI)
	# Evaluate after moving. Keep lateral error under four units at long range.
	var tolerance := minf(deg_to_rad(4.0), 4.0 / maxf(1.0, direction.length()))
	return tracking and absf(angle_difference(t.world_angle, goal)) <= tolerance
