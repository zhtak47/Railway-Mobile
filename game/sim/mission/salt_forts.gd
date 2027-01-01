extends RefCounted

# Sites are [name, edge, distance fraction, signed lateral offset, profile].
# Parts are [sprite, along, outwards, width, height]. Keep rows in save order:
# checkpoint damage and post cooldowns use the original numeric part indices.
const PLAN := "res://data/levels/salt_forts.json"


static func install(sim: SimulationWorld) -> void:
	var plan: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PLAN))
	var layout := {"plots":[], "parts":[]}
	var signs := []
	for row: Array in plan.sites:
		var edge := String(row[1])
		var s: float = sim.graph.get_edge_length(edge) * row[2]
		var point := sim.graph.sample_raw_edge(edge, s)
		var tangent := Vector2.from_angle(point.angle)
		var outward := Vector2(-tangent.y,tangent.x) * signf(row[3])
		var origin: Vector2 = point.pos + outward * absf(row[3])
		var angle := tangent.angle()
		var index: int = layout.plots.size()
		# A post has one gun. Its two support buildings can be destroyed separately.
		layout.plots.append(["post", origin.x, origin.y, angle])
		signs.append({"name":row[0], "edge":edge, "s":s, "outward":outward})
		for item: Array in plan.profiles[row[4]]:
			var pos: Vector2 = origin + tangent * item[1] + outward * item[2]
			layout.parts.append([item[0], pos.x, pos.y, item[3], item[4], angle, index])
	sim.structures.setup(false, layout)
	for i in signs.size():
		sim.structures.sites[i].merge(signs[i])
	sim.garrisons.setup(sim)
