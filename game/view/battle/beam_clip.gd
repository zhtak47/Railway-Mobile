extends RefCounted
## R06-D1/D2 local front-light beam clipping. Static API; no scene state.
##
## build() works in the draw_set_transform(origin, direction.angle()) frame:
## local beam rectangle = [0,length] x [-half_width,+half_width]. No R05
## dependency and no class_name are used, so the caller may copy/preload this
## file directly next to the renderer. UVs are normalized as required by
## CanvasItem.draw_colored_polygon, independent of texture resolution.
##
## Hard mode returns exact, convex visible pieces (weight 1). An empty Array
## means draw the untouched original cone; a single empty-point layer means
## the whole beam is occluded. Soft mode returns at most five nested contour
## bands (uniform weights 0.2) and is always derived from the exact geometry.

const HALF_PI := 1.5707963267948966
const ANGLE_EPS := 1.0e-9
const DIST_EPS := 1.0e-5
## World-coordinate float32 noise scale at hundreds of pixels. A lamp within
## this depth of a face is treated as sitting on that face, not buried in it.
const SURFACE_EPS := 2.0e-4
const AREA_EPS := 1.0e-4
const CONVEX_EPS := 1.0e-6
## Vector2 stores float32 components. Points produced on the same wall face can
## differ by a few millionths of a pixel; collapse only such sub-pixel needles
## before convex grouping (never a real corner or a radial shadow jump).
const BOUNDARY_FLAT_EPS := 2.0e-5
## Near-coincident boundary points are merged at this distance. At a few 1e-5
## pixels they cannot carry visible area, but can hide a concave turn.
const BOUNDARY_POINT_EPS := 2.0e-4
const TURN_TOLERANCE := 0.02
## Bounded work guards for a malformed caller. The intended near-field input
## is much smaller (a handful of walls), not a level-wide obstacle list.
const MAX_WALLS := 64
const MAX_EVENTS := 8192
## Soft shadow: symmetric contour bands over an inset range of [-radius,+radius].
## Inset > 0 shrinks solid walls (moves the umbra edge inward); inset < 0 grows
## them. Only object-space clipping is done: no screen buffer, grid or sampling.
const SOFT_LAYERS := 5
const SOFT_RADIUS_FRACTION := 0.02
const SOFT_RADIUS_MIN := 1.5
const SOFT_RADIUS_MAX := 8.0


static func build(origin: Vector2, direction: Vector2, length: float, half_width: float, walls: Array, soft: bool) -> Array:
	if walls.is_empty():
		return []
	# Empty walls always means the untouched original cone. With non-empty
	# walls, malformed numeric input is a conservative no-draw failure mode.
	if not is_finite(origin.x) or not is_finite(origin.y):
		return [_empty_layer()]
	if not is_finite(direction.x) or not is_finite(direction.y):
		return [_empty_layer()]
	if not is_finite(length) or not is_finite(half_width):
		return [_empty_layer()]
	if length <= 0.0 or half_width <= 0.0 or direction.length_squared() <= 1.0e-12:
		return [_empty_layer()]
	if walls.size() > MAX_WALLS:
		# Conservative failure mode: omit the overdrawn beam rather than leak.
		return [_empty_layer()]
	var dir: Vector2 = direction.normalized()
	var base: Dictionary = _solve_region(origin, dir, length, half_width, walls, 0.0)
	if not soft:
		return _solution_to_layers(base, length, half_width, 1.0)
	if String(base.get("kind", "none")) != "partial":
		return _solution_to_layers(base, length, half_width, 1.0)
	var pieces: Array = base.pieces
	if pieces.is_empty():
		return [_empty_layer()]
	var layers: Array = []
	var radius: float = _soft_radius(length, half_width)
	var weight: float = 1.0 / float(SOFT_LAYERS)
	for band in range(SOFT_LAYERS):
		var t: float = 0.0 if SOFT_LAYERS <= 1 else float(band) / float(SOFT_LAYERS - 1)
		var inset: float = -radius + radius * 2.0 * t
		var solution: Dictionary = base if absf(inset) <= 1.0e-12 else _solve_region(origin, dir, length, half_width, walls, inset)
		var kind: String = String(solution.get("kind", "none"))
		if kind == "blocked":
			continue
		var band_pieces: Array = [_full_cone(length, half_width)] if kind == "none" else solution.pieces
		for piece in band_pieces:
			_append_piece(layers, piece, length, half_width, weight)
	return layers


static func _soft_radius(length: float, half_width: float) -> float:
	var proposed: float = minf(length, half_width * 4.0) * SOFT_RADIUS_FRACTION
	var cap: float = minf(SOFT_RADIUS_MAX, minf(half_width * 0.5, length * 0.1))
	var lower: float = minf(SOFT_RADIUS_MIN, cap)
	return clampf(proposed, lower, cap)


static func _empty_layer() -> Dictionary:
	return {"points": PackedVector2Array(), "uv": PackedVector2Array(), "weight": 0.0}


static func _full_cone(length: float, half_width: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(0.0, -half_width), Vector2(length, -half_width), Vector2(length, half_width), Vector2(0.0, half_width)])


static func _solution_to_layers(solution: Dictionary, length: float, half_width: float, weight: float) -> Array:
	var kind: String = String(solution.get("kind", "none"))
	if kind == "none":
		return []
	if kind == "blocked":
		return [_empty_layer()]
	var layers: Array = []
	for piece in solution.pieces:
		_append_piece(layers, piece, length, half_width, weight)
	if layers.is_empty():
		return [_empty_layer()]
	return layers


static func _append_piece(layers: Array, piece: PackedVector2Array, length: float, half_width: float, weight: float) -> void:
	var points: PackedVector2Array = _clean_convex(piece)
	if points.size() < 3 or _area2(points) <= AREA_EPS:
		return
	var uvs: PackedVector2Array = PackedVector2Array()
	uvs.resize(points.size())
	for i in range(points.size()):
		var p: Vector2 = points[i]
		var u: float = clampf(p.x / length, 0.0, 1.0)
		var v: float = clampf((p.y + half_width) / (half_width * 2.0), 0.0, 1.0)
		uvs[i] = Vector2(u, v)
	layers.append({"points": points, "uv": uvs, "weight": weight})


## inset > 0 shrinks each world-space wall rectangle; inset < 0 grows it.
static func _solve_region(origin: Vector2, dir: Vector2, length: float, half_width: float, walls: Array, inset: float) -> Dictionary:
	var perp: Vector2 = Vector2(-dir.y, dir.x)
	var blockers: Array = []
	var x0: float = -1.0e-7
	var x1: float = length + 1.0e-7
	var y0: float = -half_width - 1.0e-7
	var y1: float = half_width + 1.0e-7
	for value in walls:
		if not (value is Rect2):
			continue
		var wall: Rect2 = value
		if not is_finite(wall.position.x) or not is_finite(wall.position.y) or not is_finite(wall.size.x) or not is_finite(wall.size.y):
			continue
		var grown: Rect2 = wall.abs().grow(-inset)
		if grown.size.x <= 1.0e-9 or grown.size.y <= 1.0e-9:
			continue
		if origin.x > grown.position.x + SURFACE_EPS and origin.x < grown.end.x - SURFACE_EPS and origin.y > grown.position.y + SURFACE_EPS and origin.y < grown.end.y - SURFACE_EPS:
			return {"kind": "blocked", "pieces": []}
		var world_corners: Array = [
			Vector2(grown.position.x, grown.position.y),
			Vector2(grown.end.x, grown.position.y),
			Vector2(grown.end.x, grown.end.y),
			Vector2(grown.position.x, grown.end.y),
		]
		var local: PackedVector2Array = PackedVector2Array()
		for corner in world_corners:
			var rel: Vector2 = (corner as Vector2) - origin
			local.append(Vector2(rel.dot(dir), rel.dot(perp)))
		var clipped: PackedVector2Array = _clip_to_cone(local, length, half_width)
		if clipped.size() < 3:
			continue
		var signed: float = _area2(clipped)
		if absf(signed) <= AREA_EPS * 2.0:
			continue
		if signed < 0.0:
			clipped.reverse()
		blockers.append(clipped)
		if blockers.size() > MAX_WALLS:
			return {"kind": "blocked", "pieces": []}
	if blockers.is_empty():
		return {"kind": "none", "pieces": []}
	return _sweep_visible(blockers, length, half_width)


static func _clip_to_cone(poly: PackedVector2Array, length: float, half_width: float) -> PackedVector2Array:
	var result: PackedVector2Array = poly
	# Keep x >= 0.
	result = _clip_halfplane(result, Vector2(1.0, 0.0), 0.0)
	if result.size() < 3:
		return PackedVector2Array()
	# Keep x <= length.
	result = _clip_halfplane(result, Vector2(-1.0, 0.0), -length)
	if result.size() < 3:
		return PackedVector2Array()
	# Keep y >= -half_width.
	result = _clip_halfplane(result, Vector2(0.0, 1.0), -half_width)
	if result.size() < 3:
		return PackedVector2Array()
	# Keep y <= half_width.
	result = _clip_halfplane(result, Vector2(0.0, -1.0), -half_width)
	if result.size() < 3:
		return PackedVector2Array()
	var cleaned: PackedVector2Array = PackedVector2Array()
	for i in range(result.size()):
		var p: Vector2 = result[i]
		p.x = clampf(p.x, 0.0, length)
		p.y = clampf(p.y, -half_width, half_width)
		if cleaned.is_empty() or cleaned[cleaned.size() - 1].distance_squared_to(p) > 1.0e-12:
			cleaned.append(p)
	if cleaned.size() > 1 and cleaned[0].distance_squared_to(cleaned[cleaned.size() - 1]) <= 1.0e-12:
		cleaned.remove_at(cleaned.size() - 1)
	if cleaned.size() < 3:
		return PackedVector2Array()
	if absf(_area2(cleaned)) <= AREA_EPS * 2.0:
		return PackedVector2Array()
	return cleaned


## Sutherland-Hodgman against n.dot(p) >= c, using a tiny inward tolerance.
static func _clip_halfplane(poly: PackedVector2Array, normal: Vector2, c: float) -> PackedVector2Array:
	var count: int = poly.size()
	if count < 3:
		return PackedVector2Array()
	var out: PackedVector2Array = PackedVector2Array()
	var prev: Vector2 = poly[count - 1]
	var prev_d: float = normal.dot(prev) - c
	var prev_in: bool = prev_d >= -1.0e-7
	for i in range(count):
		var cur: Vector2 = poly[i]
		var cur_d: float = normal.dot(cur) - c
		var cur_in: bool = cur_d >= -1.0e-7
		if cur_in != prev_in:
			var denom: float = prev_d - cur_d
			if absf(denom) > 1.0e-14:
				var t: float = clampf(prev_d / denom, 0.0, 1.0)
				var hit: Vector2 = prev.lerp(cur, t)
				if out.is_empty() or out[out.size() - 1].distance_squared_to(hit) > 1.0e-12:
					out.append(hit)
		if cur_in:
			if out.is_empty() or out[out.size() - 1].distance_squared_to(cur) > 1.0e-12:
				out.append(cur)
		prev = cur
		prev_d = cur_d
		prev_in = cur_in
	if out.size() > 1 and out[0].distance_squared_to(out[out.size() - 1]) <= 1.0e-12:
		out.remove_at(out.size() - 1)
	return out


static func _collect_event_angles(blockers: Array, length: float, half_width: float) -> Array:
	var events: Array = [-HALF_PI, HALF_PI, -atan2(half_width, length), atan2(half_width, length)]
	var points: Array = []
	for poly in blockers:
		for p in poly:
			_add_event_point(events, points, p)
	# The union boundary of overlapping solids also has vertices where two
	# polygon edges cross. Those points are not original rectangle corners.
	for a_idx in range(blockers.size()):
		var a: PackedVector2Array = blockers[a_idx]
		for b_idx in range(a_idx + 1, blockers.size()):
			var b: PackedVector2Array = blockers[b_idx]
			for i in range(a.size()):
				var a0: Vector2 = a[i]
				var a1: Vector2 = a[(i + 1) % a.size()]
				for j in range(b.size()):
					var b0: Vector2 = b[j]
					var b1: Vector2 = b[(j + 1) % b.size()]
					var hit: Variant = _segment_hit(a0, a1, b0, b1)
					if hit != null:
						_add_event_point(events, points, hit as Vector2)
						if events.size() > MAX_EVENTS:
							return []
	events.sort()
	var unique: Array = []
	for angle in events:
		var a_value: float = float(angle)
		if unique.is_empty() or absf(a_value - float(unique[unique.size() - 1])) > ANGLE_EPS:
			unique.append(a_value)
	return unique


static func _add_event_point(events: Array, points: Array, p: Vector2) -> void:
	if p.length_squared() <= 1.0e-18 or p.x < -DIST_EPS:
		return
	# Avoid duplicating the same union vertex from several edge pairs.
	for old in points:
		if (old as Vector2).distance_squared_to(p) <= 1.0e-12:
			return
	points.append(p)
	var angle: float = clampf(atan2(p.y, maxf(p.x, 0.0)), -HALF_PI, HALF_PI)
	events.append(angle)


static func _segment_hit(a0: Vector2, a1: Vector2, b0: Vector2, b1: Vector2) -> Variant:
	var r: Vector2 = a1 - a0
	var s: Vector2 = b1 - b0
	var denom: float = r.cross(s)
	if absf(denom) <= 1.0e-12:
		return null
	var qp: Vector2 = b0 - a0
	var t: float = qp.cross(s) / denom
	var u: float = qp.cross(r) / denom
	if t < -1.0e-9 or t > 1.0 + 1.0e-9 or u < -1.0e-9 or u > 1.0 + 1.0e-9:
		return null
	return a0 + r * clampf(t, 0.0, 1.0)


static func _sweep_visible(blockers: Array, length: float, half_width: float) -> Dictionary:
	var events: Array = _collect_event_angles(blockers, length, half_width)
	if events.size() > MAX_EVENTS:
		return {"kind": "blocked", "pieces": []}
	var pieces: Array = []
	var run: PackedVector2Array = PackedVector2Array()
	var run_open: bool = false
	var blocker_won: bool = false
	for k in range(events.size() - 1):
		var a: float = float(events[k])
		var b: float = float(events[k + 1])
		if b - a <= ANGLE_EPS:
			continue
		var mid: float = (a + b) * 0.5
		var near: Dictionary = _nearest_at(mid, blockers, length, half_width)
		var t: float = float(near.t)
		var t_rect: float = float(near.t_rect)
		if t < t_rect - 1.0e-6 and (int(near.poly) >= 0 or int(near.edge) < 0):
			blocker_won = true
		if t <= DIST_EPS:
			if run_open:
				_emit_run(run, pieces)
				run = PackedVector2Array()
				run_open = false
			continue
		var pair: Array = _source_hits(near, a, b, blockers, length, half_width)
		if pair.is_empty():
			if run_open:
				_emit_run(run, pieces)
				run = PackedVector2Array()
				run_open = false
			continue
		var hit_a: Vector2 = pair[0]
		var hit_b: Vector2 = pair[1]
		if not run_open:
			run = PackedVector2Array()
			run.append(Vector2.ZERO)
			run_open = true
		_append_unique(run, hit_a)
		_append_unique(run, hit_b)
	if run_open:
		_emit_run(run, pieces)
	if pieces.is_empty():
		return {"kind": "blocked", "pieces": []}
	if not blocker_won:
		return {"kind": "none", "pieces": []}
	var area: float = 0.0
	for piece in pieces:
		area += absf(_area2(piece)) * 0.5
	var full_area: float = length * half_width * 4.0
	if area >= full_area - maxf(AREA_EPS, full_area * 1.0e-8):
		return {"kind": "none", "pieces": []}
	return {"kind": "partial", "pieces": pieces}


## Earliest solid entry at direction angle. A zero-length boundary touch is not
## a hit, so grazing a face or the origin does not invent an occluding wedge.
static func _nearest_at(angle: float, blockers: Array, length: float, half_width: float) -> Dictionary:
	var dir: Vector2 = Vector2(cos(angle), sin(angle))
	var best_t: float = minf(length / maxf(dir.x, 1.0e-15), half_width / maxf(absf(dir.y), 1.0e-15))
	var t_rect: float = best_t
	var best_poly: int = -1
	var best_edge: int = -1
	if absf(best_t - length / maxf(dir.x, 1.0e-15)) <= 1.0e-7:
		best_edge = 1
	elif dir.y < 0.0:
		best_edge = 0
	else:
		best_edge = 2
	for pi_idx in range(blockers.size()):
		var poly: PackedVector2Array = blockers[pi_idx]
		var hit: Dictionary = _ray_entry(poly, dir)
		if not bool(hit.get("hit", false)):
			continue
		var entry_t: float = float(hit.t)
		if entry_t < best_t - 1.0e-7:
			best_t = entry_t
			best_poly = pi_idx
			best_edge = int(hit.edge)
			if best_t <= DIST_EPS:
				break
	if best_poly < 0:
		best_t = t_rect
	return {"t": best_t, "t_rect": t_rect, "poly": best_poly, "edge": best_edge}


static func _ray_entry(poly: PackedVector2Array, dir: Vector2) -> Dictionary:
	var count: int = poly.size()
	var t_min: float = 0.0
	var t_max: float = INF
	var entry_edge: int = -1
	for i in range(count):
		var p: Vector2 = poly[i]
		var q: Vector2 = poly[(i + 1) % count]
		var edge: Vector2 = q - p
		var edge_len: float = edge.length()
		if edge_len <= 1.0e-10:
			continue
		var a: float = edge.cross(dir)
		var b: float = edge.cross(p)
		var angle_eps: float = 1.0e-11 * edge_len
		var offset_eps: float = 1.0e-7 * edge_len
		if absf(a) <= angle_eps:
			if b > offset_eps:
				return {"hit": false}
		elif a > 0.0:
			var t_enter: float = b / a
			if t_enter > t_min + 1.0e-12:
				t_min = t_enter
				entry_edge = i
		else:
			var t_exit: float = b / a
			if t_exit < t_max:
				t_max = t_exit
	# Require a positive-length overlap with the solid. This rejects a mere
	# boundary/vertex contact and outward grazing from the origin.
	if t_max <= t_min + 1.0e-8 or t_max <= SURFACE_EPS:
		return {"hit": false}
	if t_min < 0.0:
		t_min = 0.0
	if t_min > DIST_EPS:
		if entry_edge < 0:
			return {"hit": false}
	else:
		entry_edge = -1
	return {"hit": true, "t": t_min, "edge": entry_edge}


static func _source_hits(near: Dictionary, a: float, b: float, blockers: Array, length: float, half_width: float) -> Array:
	var p0: Vector2
	var p1: Vector2
	if int(near.poly) < 0:
		match int(near.edge):
			0:
				p0 = Vector2(0.0, -half_width)
				p1 = Vector2(length, -half_width)
			1:
				p0 = Vector2(length, -half_width)
				p1 = Vector2(length, half_width)
			2:
				p0 = Vector2(0.0, half_width)
				p1 = Vector2(length, half_width)
			_:
				return []
	else:
		if int(near.edge) < 0:
			return []
		var poly: PackedVector2Array = blockers[int(near.poly)]
		p0 = poly[int(near.edge)]
		p1 = poly[(int(near.edge) + 1) % poly.size()]
	var t_a: float = _ray_line_t(a, p0, p1)
	var t_b: float = _ray_line_t(b, p0, p1)
	if not is_finite(t_a) or not is_finite(t_b) or t_a < -DIST_EPS or t_b < -DIST_EPS:
		return []
	var hit_a: Vector2 = Vector2(cos(a), sin(a)) * maxf(t_a, 0.0)
	var hit_b: Vector2 = Vector2(cos(b), sin(b)) * maxf(t_b, 0.0)
	# Keep fp noise inside the local cone; a valid nearest edge never really
	# leaves the cone between two consecutive candidate angles.
	hit_a.x = clampf(hit_a.x, 0.0, length)
	hit_a.y = clampf(hit_a.y, -half_width, half_width)
	hit_b.x = clampf(hit_b.x, 0.0, length)
	hit_b.y = clampf(hit_b.y, -half_width, half_width)
	return [hit_a, hit_b]


static func _ray_line_t(angle: float, p: Vector2, q: Vector2) -> float:
	var edge: Vector2 = q - p
	var ray: Vector2 = Vector2(cos(angle), sin(angle))
	var denom: float = ray.cross(edge)
	if absf(denom) <= 1.0e-14:
		return NAN
	return p.cross(edge) / denom


static func _append_unique(points: PackedVector2Array, p: Vector2) -> void:
	if not points.is_empty() and points[points.size() - 1].distance_squared_to(p) <= BOUNDARY_POINT_EPS * BOUNDARY_POINT_EPS:
		return
	if p.length_squared() <= 1.0e-12:
		if points.is_empty() or points[points.size() - 1].length_squared() > 1.0e-12:
			points.append(Vector2.ZERO)
		return
	points.append(p)


static func _emit_run(run: PackedVector2Array, pieces: Array) -> void:
	if run.size() < 3:
		return
	# run = origin + radial-monotone boundary chain (a wedge may have just two
	# boundary hits). Triangulate as a fan about
	# the origin, greedily merging neighbouring triangles while convex.
	var boundary: PackedVector2Array = PackedVector2Array()
	for i in range(1, run.size()):
		var p: Vector2 = run[i]
		if p.length_squared() <= 1.0e-12:
			continue
		if boundary.is_empty() or boundary[boundary.size() - 1].distance_squared_to(p) > BOUNDARY_POINT_EPS * BOUNDARY_POINT_EPS:
			boundary.append(p)
	boundary = _simplify_boundary(boundary)
	var m: int = boundary.size()
	if m < 2:
		return
	var i_start: int = 0
	while i_start < m - 1:
		var piece: Array = [Vector2.ZERO, boundary[i_start]]
		var j: int = i_start + 1
		while j < m:
			var candidate: Array = piece.duplicate()
			candidate.append(boundary[j])
			var candidate_points: PackedVector2Array = PackedVector2Array(candidate)
			var a2: float = _area2(candidate_points)
			if a2 <= 0.0:
				break
			if _is_convex(candidate_points):
				piece = candidate
				j += 1
			else:
				break
		if j <= i_start + 1:
			i_start += 1
			continue
		var clean: PackedVector2Array = _clean_convex(PackedVector2Array(piece))
		if clean.size() >= 3 and _area2(clean) > AREA_EPS:
			pieces.append(clean)
		i_start = j - 1


## Open-chain collinearity cleanup. Endpoints are never removed because they
## are the two closure points beside the beam origin.
static func _simplify_boundary(poly: PackedVector2Array) -> PackedVector2Array:
	var clean: PackedVector2Array = poly.duplicate()
	var changed: bool = true
	while changed and clean.size() > 2:
		changed = false
		for i in range(1, clean.size() - 1):
			var prev: Vector2 = clean[i - 1]
			var cur: Vector2 = clean[i]
			var next: Vector2 = clean[i + 1]
			if cur.distance_squared_to(prev) <= BOUNDARY_POINT_EPS * BOUNDARY_POINT_EPS or cur.distance_squared_to(next) <= BOUNDARY_POINT_EPS * BOUNDARY_POINT_EPS:
				clean.remove_at(i)
				changed = true
				break
			var chord: Vector2 = next - prev
			var chord_len: float = chord.length()
			if chord_len <= 1.0e-10:
				clean.remove_at(i)
				changed = true
				break
			var deviation: float = absf((cur - prev).cross(chord)) / chord_len
			var along: float = (cur - prev).dot(chord)
			if deviation <= BOUNDARY_FLAT_EPS and along >= -1.0e-8 and along <= chord_len * chord_len + 1.0e-8:
				clean.remove_at(i)
				changed = true
				break
	return clean


static func _clean_convex(poly: PackedVector2Array) -> PackedVector2Array:
	var cleaned: PackedVector2Array = PackedVector2Array()
	for p in poly:
		if cleaned.is_empty() or cleaned[cleaned.size() - 1].distance_squared_to(p) > 1.0e-10:
			cleaned.append(p)
	if cleaned.size() > 1 and cleaned[0].distance_squared_to(cleaned[cleaned.size() - 1]) <= 1.0e-10:
		cleaned.remove_at(cleaned.size() - 1)
	if cleaned.size() < 3:
		return PackedVector2Array()
	var changed: bool = true
	while changed and cleaned.size() > 3:
		changed = false
		for i in range(cleaned.size()):
			var prev: Vector2 = cleaned[(i - 1 + cleaned.size()) % cleaned.size()]
			var cur: Vector2 = cleaned[i]
			var next: Vector2 = cleaned[(i + 1) % cleaned.size()]
			var u: Vector2 = cur - prev
			var v: Vector2 = next - cur
			if absf(u.cross(v)) <= CONVEX_EPS * maxf(1.0, maxf(u.length(), v.length())) and u.dot(v) >= 0.0:
				cleaned.remove_at(i)
				changed = true
				break
	return cleaned


static func _is_convex(poly: PackedVector2Array) -> bool:
	var n: int = poly.size()
	if n < 3:
		return false
	var total_turn: float = 0.0
	for i in range(n):
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % n]
		var c: Vector2 = poly[(i + 2) % n]
		var u: Vector2 = b - a
		var v: Vector2 = c - b
		var turn: float = u.cross(v)
		if turn < -CONVEX_EPS * maxf(1.0, maxf(u.length(), v.length())):
			return false
		# Near-180 degree foldback: a tiny reverse edge can otherwise hide an
		# inward notch while every raw cross product still looks non-negative.
		if turn <= 0.0 and u.dot(v) < 0.0:
			return false
		total_turn += atan2(turn, u.dot(v))
	# Local left turns alone can hide a two-winding needle made from two nearly
	# coincident boundary points. A simple convex CCW ring turns exactly once.
	return absf(total_turn - TAU) <= TURN_TOLERANCE


static func _area2(poly: PackedVector2Array) -> float:
	var total: float = 0.0
	var n: int = poly.size()
	for i in range(n):
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % n]
		total += a.x * b.y - a.y * b.x
	return total
