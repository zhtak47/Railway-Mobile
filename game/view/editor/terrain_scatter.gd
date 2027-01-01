extends RefCounted
## Deterministic terrain dressing for the editor overview.
##
## One jittered world-space cell yields at most one brush. The grid depends only
## on extent; jitter and sampling rolls depend only on the seed and cell
## coordinates. Changing the mask can remove or add a brush without moving the
## surviving candidates. Track and site indexes keep candidate checks local.

const TRACK_CLEARANCE := 100.0
const SITE_CLEARANCE := 220.0
const MAX_STROKES := 2200
const BASE_SPACING := 132.0
const TARGET_CELLS := 1500.0
const JITTER_LOW := 0.18
const JITTER_HIGH := 0.82
const WOODS_RADIUS := Vector2(65.0, 100.0)
const ROCK_RADIUS := Vector2(82.0, 128.0)
const WATER_BYTE := 128
const HAZARD_CELL := 512.0
const WATER_RING := 8
const DENSE_BUCKET_LIMIT := 64


static func sample(mask: Image, extent: Vector2, seed_value: int, graph: SimTrackGraph, doc: Dictionary) -> Array:
	if mask == null or mask.is_empty() or not _valid_extent(extent):
		return []
	var work := mask.duplicate() as Image
	if work == null:
		return []
	if work.is_compressed():
		work.decompress()
	if work.get_format() != Image.FORMAT_RGB8:
		work.convert(Image.FORMAT_RGB8)
	if work.get_format() != Image.FORMAT_RGB8:
		return []
	var width := work.get_width()
	var height := work.get_height()
	if width <= 0 or height <= 0:
		return []
	var pixels := work.get_data()
	if pixels.size() < width * height * 3:
		return []
	var grid := _grid_size(extent)
	if grid.x <= 0 or grid.y <= 0 or grid.x * grid.y > MAX_STROKES:
		return []
	var spans := Vector2(extent.x / float(grid.x), extent.y / float(grid.y))
	var track_index := _build_track_index(graph)
	var segments: Array = track_index.segments
	var track_buckets: Dictionary = track_index.buckets
	var long_segments: Array = track_index.long
	var sites := _collect_sites(doc)
	var site_buckets := _build_site_index(sites)
	var seen_tracks := PackedInt32Array()
	seen_tracks.resize(segments.size())
	seen_tracks.fill(0)
	var seen_sites := PackedInt32Array()
	seen_sites.resize(sites.size())
	seen_sites.fill(0)
	var max_radius := maxf(WOODS_RADIUS.y, ROCK_RADIUS.y)
	var track_ring := maxi(1, ceili((TRACK_CLEARANCE + max_radius) / HAZARD_CELL))
	var site_ring := maxi(1, ceili((SITE_CLEARANCE + max_radius) / HAZARD_CELL))
	var woods: Array = []
	var rocks: Array = []
	var stamp := 0
	for row in grid.y:
		for column in grid.x:
			stamp += 1
			var position := Vector2(
				(float(column) + lerpf(JITTER_LOW, JITTER_HIGH, _roll(seed_value, column, row, 0))) * spans.x,
				(float(row) + lerpf(JITTER_LOW, JITTER_HIGH, _roll(seed_value, column, row, 1))) * spans.y
			)
			position = Vector2(clampf(position.x, 0.0, extent.x), clampf(position.y, 0.0, extent.y))
			var offset := _pixel_offset(width, height, extent, position)
			if pixels[offset + 2] >= WATER_BYTE:
				continue
			var woods_chance := float(pixels[offset]) / 255.0
			var rock_chance := float(pixels[offset + 1]) / 255.0
			var suitability := maxf(woods_chance, rock_chance)
			if suitability <= 0.0 or _roll(seed_value, column, row, 2) >= suitability:
				continue
			var total := woods_chance + rock_chance
			if total <= 0.0:
				continue
			var forest := _roll(seed_value, column, row, 3) * total < woods_chance
			var radius_range: Vector2 = WOODS_RADIUS if forest else ROCK_RADIUS
			var radius := lerpf(radius_range.x, radius_range.y, _roll(seed_value, column, row, 4))
			if _water_footprint(pixels, width, height, extent, position, radius):
				continue
			if _blocked_by_track(position, radius, segments, track_buckets, long_segments, seen_tracks, stamp, track_ring):
				continue
			if _blocked_by_site(position, radius, sites, site_buckets, seen_sites, stamp, site_ring):
				continue
			var item := {
				"kind": "woods" if forest else "rock",
				"pos": [position.x, position.y],
				"radius": radius,
			}
			if forest:
				woods.append(item)
			else:
				rocks.append(item)
	var result: Array = []
	result.append_array(woods)
	result.append_array(rocks)
	return result


static func _valid_extent(extent: Vector2) -> bool:
	return is_finite(extent.x) and is_finite(extent.y) and extent.x > 0.0 and extent.y > 0.0


static func _grid_size(extent: Vector2) -> Vector2i:
	var area := extent.x * extent.y
	if not is_finite(area) or area <= 0.0:
		return Vector2i.ZERO
	var cell := maxf(BASE_SPACING, sqrt(area / TARGET_CELLS))
	var columns := maxf(1.0, ceil(extent.x / cell))
	var rows := maxf(1.0, ceil(extent.y / cell))
	var guard := 0
	while columns * rows > float(MAX_STROKES) and guard < 12:
		var scale := sqrt(columns * rows / float(MAX_STROKES))
		cell *= maxf(1.01, scale) * 1.001
		columns = maxf(1.0, ceil(extent.x / cell))
		rows = maxf(1.0, ceil(extent.y / cell))
		guard += 1
	if columns * rows > float(MAX_STROKES):
		return Vector2i.ZERO
	return Vector2i(int(columns), int(rows))


static func _roll(seed_value: int, column: int, row: int, channel: int) -> float:
	var value := posmod(hash([seed_value, column, row, channel]), 1000003)
	return float(value) / 1000003.0


static func _pixel_offset(width: int, height: int, extent: Vector2, position: Vector2) -> int:
	var px := clampi(floori(position.x / extent.x * float(width)), 0, width - 1)
	var py := clampi(floori(position.y / extent.y * float(height)), 0, height - 1)
	return (py * width + px) * 3


static func _water_footprint(pixels: PackedByteArray, width: int, height: int, extent: Vector2, position: Vector2, radius: float) -> bool:
	var reach := radius * 0.7
	for i in WATER_RING:
		var point := position + Vector2.from_angle(TAU * float(i) / float(WATER_RING)) * reach
		if point.x < 0.0 or point.y < 0.0 or point.x > extent.x or point.y > extent.y:
			continue
		if pixels[_pixel_offset(width, height, extent, point) + 2] >= WATER_BYTE:
			return true
	return false


static func _finite_point(point: Vector2) -> bool:
	return is_finite(point.x) and is_finite(point.y)


static func _as_point(raw: Variant) -> Vector2:
	if raw is Vector2 or raw is Vector2i:
		var direct := Vector2(raw)
		if _finite_point(direct):
			return direct
	elif raw is Array and raw.size() >= 2:
		var x: Variant = raw[0]
		var y: Variant = raw[1]
		if (x is int or x is float) and (y is int or y is float):
			var point := Vector2(float(x), float(y))
			if _finite_point(point):
				return point
	return Vector2(NAN, NAN)


static func _sanitize_points(raw: Variant) -> PackedVector2Array:
	var points := PackedVector2Array()
	if raw is PackedVector2Array:
		for point in (raw as PackedVector2Array):
			if _finite_point(point):
				points.append(point)
	elif raw is Array:
		for value in (raw as Array):
			var point := _as_point(value)
			if _finite_point(point):
				points.append(point)
	return points


static func _bucket_key(position: Vector2) -> Vector2i:
	return Vector2i(floori(position.x / HAZARD_CELL), floori(position.y / HAZARD_CELL))


static func _add_bucket(buckets: Dictionary, key: Vector2i, value: int) -> void:
	if buckets.has(key):
		var bucket: Array = buckets[key]
		bucket.append(value)
	else:
		buckets[key] = [value]


static func _index_segment(segments: Array, buckets: Dictionary, long_segments: Array, a: Vector2, b: Vector2) -> void:
	var index := segments.size()
	segments.append([a, b])
	var low := Vector2(minf(a.x, b.x), minf(a.y, b.y))
	var high := Vector2(maxf(a.x, b.x), maxf(a.y, b.y))
	var first := _bucket_key(low)
	var last := _bucket_key(high)
	var span_count: int = (last.x - first.x + 1) * (last.y - first.y + 1)
	if span_count > DENSE_BUCKET_LIMIT:
		long_segments.append(index)
		return
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			_add_bucket(buckets, Vector2i(x, y), index)


static func _build_track_index(graph: SimTrackGraph) -> Dictionary:
	var segments: Array = []
	var buckets: Dictionary = {}
	var long_segments: Array = []
	var result := {"segments": segments, "buckets": buckets, "long": long_segments}
	if graph == null:
		return result
	var raw_edges: Variant = graph.edges
	if not raw_edges is Dictionary:
		return result
	for edge in (raw_edges as Dictionary).values():
		if not edge is Dictionary:
			continue
		var row: Dictionary = edge
		var points := _sanitize_points(row.get("pts"))
		if points.is_empty():
			continue
		if points.size() == 1:
			_index_segment(segments, buckets, long_segments, points[0], points[0])
			continue
		for i in range(1, points.size()):
			_index_segment(segments, buckets, long_segments, points[i - 1], points[i])
	return result


static func _add_site_rows(rows: Variant, sites: Array) -> void:
	if not rows is Array:
		return
	for raw in (rows as Array):
		if not raw is Dictionary:
			continue
		var row: Dictionary = raw
		var point := _as_point(row.get("pos"))
		if _finite_point(point):
			sites.append(point)


static func _collect_sites(doc: Dictionary) -> Array:
	var sites: Array = []
	if doc == null:
		return sites
	_add_site_rows(doc.get("props"), sites)
	_add_site_rows(doc.get("enemies"), sites)
	return sites


static func _build_site_index(sites: Array) -> Dictionary:
	var buckets := {}
	for i in sites.size():
		var point: Vector2 = sites[i]
		_add_bucket(buckets, _bucket_key(point), i)
	return buckets


static func _segment_distance_sq(point: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var length_sq := ab.length_squared()
	if length_sq <= 0.0:
		return point.distance_squared_to(a)
	var t := clampf((point - a).dot(ab) / length_sq, 0.0, 1.0)
	return point.distance_squared_to(a + ab * t)


static func _blocked_by_track(position: Vector2, radius: float, segments: Array, buckets: Dictionary, long_segments: Array, seen: PackedInt32Array, stamp: int, ring: int) -> bool:
	var clearance := TRACK_CLEARANCE + radius
	var clearance_sq := clearance * clearance
	var cell := _bucket_key(position)
	for oy in range(-ring, ring + 1):
		for ox in range(-ring, ring + 1):
			var bucket: Variant = buckets.get(Vector2i(cell.x + ox, cell.y + oy))
			if bucket == null:
				continue
			for value in bucket:
				var index: int = value
				if seen[index] == stamp:
					continue
				seen[index] = stamp
				var segment: Array = segments[index]
				if _segment_distance_sq(position, segment[0], segment[1]) < clearance_sq:
					return true
	for value in long_segments:
		var index: int = value
		if seen[index] == stamp:
			continue
		seen[index] = stamp
		var segment: Array = segments[index]
		if _segment_distance_sq(position, segment[0], segment[1]) < clearance_sq:
			return true
	return false


static func _blocked_by_site(position: Vector2, radius: float, sites: Array, buckets: Dictionary, seen: PackedInt32Array, stamp: int, ring: int) -> bool:
	var clearance := SITE_CLEARANCE + radius
	var clearance_sq := clearance * clearance
	var cell := _bucket_key(position)
	for oy in range(-ring, ring + 1):
		for ox in range(-ring, ring + 1):
			var bucket: Variant = buckets.get(Vector2i(cell.x + ox, cell.y + oy))
			if bucket == null:
				continue
			for value in bucket:
				var index: int = value
				if seen[index] == stamp:
					continue
				seen[index] = stamp
				var site: Vector2 = sites[index]
				if position.distance_squared_to(site) < clearance_sq:
					return true
	return false
