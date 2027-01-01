extends RefCounted
## Shared presentation driver for both campaigns and editor trial runs.
## Accumulate fractional display frames here. Do not round up a substep or
## advance a full second of effects when the simulation clamps a dropped frame.
const TICK := 1.0 / 60.0
var remainder := 0.0


func advance(sim, dt: float, rate: int, fx, consume: Callable) -> float:
	remainder += clampf(dt, 0.0, 0.25) * rate
	var elapsed := 0.0
	var pending := 0.0
	while remainder + 1e-9 >= TICK and sim.phase == "playing":
		remainder -= TICK
		var before := float(sim.sim_time)
		sim.tick(TICK)
		var delta := maxf(0.0, float(sim.sim_time) - before)
		elapsed += delta
		pending += delta
		# Dispatch at the actual firing pose. Age old particles first, then let
		# the next simulation tick move the new ones, even at fast-forward.
		if not sim.events.is_empty():
			fx.step(pending, sim)
			pending = 0.0
			consume.call()
	if pending > 0.0:
		fx.step(pending, sim)
	if sim.phase != "playing":
		remainder = 0.0
	return elapsed
