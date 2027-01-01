extends RefCounted
# R07 editor trial surface. The trial must hit-test the terrain the workbench
# is drawing now, including the generated mask settled around the rails and
# the hand-painted bridge / water / land dabs. Nothing here reads the campaign
# level's "terrain" dictionary, which is deliberately empty in editor_world.

const Kind := preload("res://view/battle/surface_kind.gd")
const Crossing := preload("res://view/editor/terrain_crossings.gd")

var doc: Dictionary
var ground: RefCounted
var crossings: RefCounted
var salt: RefCounted
var _base_dry_salt := false
var _extent := Vector2.ZERO


static func create(art, scenario: Dictionary, sim = null):
	var out = new()
	out.doc = scenario
	out._extent = Vector2(scenario.map_size[0], scenario.map_size[1])
	var landform: bool = scenario.has("landform")
	out._base_dry_salt = scenario.landform.preset == "coast" if landform else scenario.get("base","grass") in ["sand","salt_original"]
	if art != null and art.ground != null:
		out.ground = art.ground
		out.crossings = out.ground.crossings
		if sim != null:
			# Rebuild from this trial's graph, not from an earlier preview graph.
			if landform:
				out.ground._generate(scenario, Rect2(Vector2.ZERO, out._extent), sim.graph)
			out.ground._update_layout(scenario, sim.graph, hash([scenario.map_size, scenario.terrain]),
				Rect2(Vector2.ZERO, out._extent), landform)
		out.salt = out.crossings.survey
	return out


# Generated / hand-water bridges are drawn as the Crossing spans themselves
# (44 units either side of the surveyed rail). They are not terrain dabs, so
# cover_at alone would still say "water" under the drawn deck.
func _on_auto_span(p: Vector2) -> bool:
	for span: Dictionary in crossings.spans:
		if span.bounds.has_point(p) and Geometry2D.is_point_in_polygon(p,span.rim):
			return true
	return false


func surface_kind(p: Vector2) -> String:
	if crossings != null:
		var cover: int = crossings.cover_at(p)
		if cover == Crossing.Cover.DECK or _on_auto_span(p):
			return Kind.DECK
		if cover == Crossing.Cover.WATER:
			return Kind.WATER
		var brush := String(crossings.brush_at(p))
		if brush != "":
			if brush == "water":
				return Kind.WATER
			if brush in ["salt", "sand"]:
				return Kind.DRY_SALT
			# Earth, stone, ballast, concrete, grass and roads are soil.
			return Kind.SOIL
	if salt != null:
		return salt.surface_kind(p)
	return Kind.DRY_SALT if _base_dry_salt else Kind.SOIL
