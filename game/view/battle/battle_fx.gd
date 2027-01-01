extends Node2D

# Scars and drifting haze sit below the rails. Only fresh smoke and debris cross the train.
# Longitudinal offsets from each painted roof centre. Alternate twin vents
# at the usual cadence to retain the same particle budget.
const STACKS := {
	"loco_c11": [30.9], "loco_js": [48.6], "loco_d51": [44.3], "loco_br52": [51.1],
	"loco_p36": [50.8], "loco_j611": [58.5], "loco_ad60": [25.3], "loco_bigboy": [51.9, 60.8],
	"loco_tem18": [-8.8], "loco_dd51": [-15.6, 12.9], "loco_f7": [-11.7], "loco_v200": [-5.6, 5.3],
	"loco_df11": [-3.9], "loco_class66": [-13.8], "loco_es44": [-33.4], "loco_te116": [-32.3, 32.1],
}
const SHOT := {"player": Color("#ffce5c"), "ally": Color("#a5e5ff"), "enemy": Color("#ff683f")}
const SMOKE := {
	"flak": Color("#222224"), "steam": Color("#ebeff2"), "coal": Color("#555656"), "light": Color("#8b8b83"),
	"soot": Color("#3c3b3b"), "dust": Color("#ad936b"), "ash": Color("#d5c4a8"),
	"salt": Color("#e8e1cd"), "brine": Color("#8fb6b0")
}
const Art := preload("res://view/battle/field_sites.gd")
const Ordnance := preload("res://view/battle/ordnance.gd")
const Ports := preload("res://view/battle/gun_ports.gd")
const Air := preload("res://view/battle/enemy_air_motion.gd")
var solar_cast := Vector3(0,0,-1)
var enemies := preload("res://view/battle/enemy_motion.gd").new()
const R10Atlas := preload("res://view/battle/r10_fx_atlas.gd")
var _traces := {}
const Kind := preload("res://view/battle/surface_kind.gd")
const WHEELS := preload("res://assets/sprites/enemy_c10_body.png")
const TRACKS := preload("res://assets/sprites/enemy_c31_body.png")
const HEAVY_PIT := 64.0
const CHUNK := 576
const MARK_CELL := 24.0
# R08: a repeated hit in one cell accumulates bounded extra wear. Keep CHUNK
# and MARK_CELL together: ground cells are Vector2i, R07 steel cells Vector3i.
const SCAR_WEAR_CAP := 48.0
const HEAT_LIFE := 5.0
const HEAT_STAGES := 8
var terrain_marks := {}
var _tiles := {}
var _saved_marks := {}
var _saved_falling: Array[Dictionary] = []
var _pending_landings: Array[Dictionary] = []
var _checkpoint_count := 0
# R08 heat lives outside the copy-on-write scar map. It cools on its own clock;
# static chunk canvases never redraw just because an ember is cooling.
var _heat := {}
var _saved_heat := {}
var _landing_seq := 0
const MAX_MARKS := 100
const MAX_WRECKS := 42
const MAX_FRAGMENTS := 200
const MAX_SMOKE := 128
const MAX_FLASHES := 48

var wrecks: Array[Dictionary] = []
var marks: Array[Dictionary] = []
var smoke: Array[Dictionary] = []
var flashes: Array[Dictionary] = []
var fragments: Array[Dictionary] = []
var warnings := {}
var camera_kick := Vector2.ZERO
var _rng := RandomNumberGenerator.new()
var _sim: SimulationWorld
var _unseen := {}
var _fog := ColorRect.new()
var _smudge: Texture2D
var _ember: Texture2D
var _pit: Texture2D
var _glare: Texture2D
const Atmosphere := preload("res://view/battle/grand_atmosphere.gd")
var salt_surface: RefCounted
var _rivers: Array
var _decks: Array[Dictionary] = []
var _clock := 0.0
var _wind_tick := 0.0
var _stack_tick := 0.0
var _stack_index := 0
var low_effects := false:
	set(value):
		var changed := low_effects != value
		low_effects = value
		if changed:
			_r10_update_fire_state(true)
		queue_redraw()
var _saved_clock := 0.0
var _last_wake := Vector2.INF
var _wet_pits: Array[Dictionary] = []
var _effect_policy = null
# R07: a trial or campaign installer may provide the same classifier the
# landscape uses. Decks and rivers are re-read from the current sim on reset.
var surface_provider = null
var _surface_sim = null
const R10_FIRE_Z := 61
var _r10_atlas: Dictionary = {}
var _r10_fire: Node2D
var _r10_seen_live := false
var _r10_had_core := false
var _r10_last_fire_draws := 0
var _r10_last_smoke_draws := 0
var _r10_last_smoke_mode := ""


func _read_rivers(level: Dictionary) -> void:
	var terrain: Dictionary = level.get("terrain", {})
	_rivers = terrain.get("rivers", [])
	if terrain.has("river"):
		var river: Dictionary = terrain.river
		_rivers = [{"points":[[river.top_x, 0], [river.bottom_x, float(level.map_size[1])]], "width": river.width}]


func setup(level: Dictionary) -> void:
	z_index = 19
	_read_rivers(level)
	var noise := FastNoiseLite.new()
	noise.seed = 3642
	noise.frequency = 0.038
	noise.fractal_octaves = 5
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://view/battle/battle_fog.gdshader")
	mat.set_shader_parameter("cloud", ImageTexture.create_from_image(noise.get_seamless_image(256, 256)))
	_fog.size = Vector2(level.map_size[0], level.map_size[1])
	_fog.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fog.z_index = 48
	_fog.material = mat
	_fog.visible = false
	add_child(_fog)
	_bake_brushes(noise)
	_r10_atlas = R10Atlas.shared()
	_r10_ensure_fire_layer()


# Bake once. Broken contours, chipped rims and bands of graphite give each brush
# a lit edge at the game's normal scale, without a particle shader per burst.
func _bake_brushes(noise: FastNoiseLite) -> void:
	const SIZE := 112
	var smoke_img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var fire_img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var pit_img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var glow_img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	for y in SIZE:
		for x in SIZE:
			var p := Vector2(x + 0.5, y + 0.5) * (2.0 / SIZE) - Vector2.ONE
			var r := p.length()
			var f := noise.get_noise_2d(x, y)
			var grit := noise.get_noise_2d(x * 7.5, y * 7.5)
			var dist := r + f * 0.28 + grit * 0.09
			var falloff := 1.0 - smoothstep(0.75, 1.0, r)
			var edge := (1.0 - smoothstep(0.45, 0.86, dist)) * falloff
			var shade := clampf(0.63 - p.y * 0.26 + f * 0.52 + grit * 0.32, 0.12, 1.0)
			shade = snappedf(shade, 0.083) * (0.60 + 0.4 * edge)
			smoke_img.set_pixel(x, y, Color(shade, shade, shade, edge * (0.81 + f * 0.25)))
			var flame := Color("#fff6bf").lerp(Color("#ffb028"), smoothstep(0.12, 0.50, dist))
			flame = flame.lerp(Color("#a63316"), smoothstep(0.43, 0.77, dist))
			fire_img.set_pixel(x, y, Color(flame, (1.0 - smoothstep(0.51, 0.83, dist)) * falloff))
			glow_img.set_pixel(x, y, Color(Color.WHITE, pow(maxf(0.0, 1.0 - r), 2.5)))
			var ray := noise.get_noise_2d(p.normalized().x * 600.0, p.normalized().y * 600.0)
			var rim := dist + ray * 0.10
			var earth := Color("#171819").lerp(Color("#564c43"), smoothstep(0.25, 0.46, rim))
			earth = earth.lerp(Color("#b79c75"), (1.0 - smoothstep(0.0, 0.09, absf(rim - 0.51))) * (0.57 - p.y * 0.60))
			earth = earth.lerp(Color("#272322"), smoothstep(0.53, 0.64, rim))
			var alpha := (1.0 - smoothstep(0.52, 0.92, rim + ray * 0.26)) * falloff
			pit_img.set_pixel(x, y, Color(earth * (1.0 + grit * 0.75), alpha))
	_smudge = ImageTexture.create_from_image(smoke_img)
	_ember = ImageTexture.create_from_image(fire_img)
	_pit = ImageTexture.create_from_image(pit_img)
	_glare = ImageTexture.create_from_image(glow_img)


func _r10_ensure_fire_layer() -> void:
	if _r10_fire != null and is_instance_valid(_r10_fire):
		return
	_r10_fire = preload("res://view/battle/r10_fx_fire.gd").new()
	_r10_fire.name = "R10AdditiveFire"
	_r10_fire.fx = self
	_r10_fire.z_as_relative = false
	_r10_fire.z_index = R10_FIRE_Z
	_r10_fire.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_r10_fire.material = additive
	add_child(_r10_fire)
	_r10_fire.visible = false
	_r10_update_fire_state(true)
	_r10_atlas = R10Atlas.shared()
	_r10_fire.queue_redraw()


func _r10_host_blocked() -> bool:
	if _sim != null and String(_sim.phase) != "playing":
		return true
	var node := get_parent()
	while node != null:
		# Trials and the port live below an inactive campaign garage.
		if _sim != null and is_same(node.get("sim"),_sim):
			return node.get("in_garage") == true
		node = node.get_parent()
	return false


func _r10_window_live() -> bool:
	return is_inside_tree() and is_visible_in_tree() and not _r10_host_blocked()


func _r10_purge_transient() -> void:
	enemies.active.clear()
	enemies.fallen.clear()
	_traces.clear()
	camera_kick = Vector2.ZERO
	_r10_last_fire_draws = 0
	_r10_last_smoke_draws = 0
	smoke.clear()
	flashes.clear()
	fragments.clear()
	warnings.clear()
	_wet_pits.clear()
	_r10_had_core = false
	queue_redraw()


func _r10_update_fire_state(dirty := true) -> void:
	if _r10_fire == null or not is_instance_valid(_r10_fire):
		return
	var can_draw: bool = not low_effects and _allows("lights") and _r10_window_live()
	if _r10_fire.visible != can_draw:
		_r10_fire.visible = can_draw
		dirty = true
	if dirty and can_draw:
		_r10_fire.queue_redraw()


func _r10_window_poll() -> void:
	if _r10_fire == null or not is_instance_valid(_r10_fire):
		return
	var live := _r10_window_live()
	if _r10_seen_live and not live:
		_r10_purge_transient()
	_r10_seen_live = live
	_r10_update_fire_state(false)


func _process(_delta: float) -> void:
	_r10_window_poll()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_r10_window_poll()


func sync_checkpoint(sim, index := -1) -> void:
	# Only the latest save can be restored, including when two saves share a frame.
	if _checkpoint_count == sim.checkpoints.size() or (index >= 0 and index != sim.checkpoints.size()):
		return
	_checkpoint_count = sim.checkpoints.size()
	_saved_clock = _clock
	# Marks are immutable. Detach only the first edited cell group after each save.
	_saved_marks = terrain_marks.duplicate()
	_saved_falling = wrecks.filter(func(w): return w.falling).duplicate(true)
	_saved_falling.append_array(_pending_landings.duplicate(true))
	_saved_heat = _heat.duplicate(true)


func restore_checkpoint(sim, pending_fx: Array = []) -> void:
	if _checkpoint_count != sim.checkpoints.size():
		for ev in pending_fx:
			match ev.type:
				"PROJECTILE_IMPACT":
					impact(ev)
				"ENEMY_KILLED":
					killed(ev, ev.pos)
		sync_checkpoint(sim)
	var saved := _saved_marks
	var falling := _saved_falling
	var saved_time := _saved_clock
	var saved_heat := _saved_heat
	reset(sim)
	_clock = saved_time
	terrain_marks = saved
	_heat = saved_heat.duplicate(true)
	# Haul save files carry marks/clock but no heat payload. Rebuild age from
	# born when that happens; the result is identical to the explicit snapshot.
	if _heat.is_empty():
		for key in terrain_marks:
			var heat_cells := {}
			for cell in terrain_marks[key]:
				var m: Dictionary = terrain_marks[key][cell]
				var age_at_save := float(saved_time) - float(m.get("born", -1.0e20))
				if age_at_save >= 0.0 and age_at_save < HEAT_LIFE:
					var h := {"age": age_at_save, "life": HEAT_LIFE, "stage": 1, "shown": false}
					h["stage"] = _heat_stage(h)
					heat_cells[cell] = h
			if not heat_cells.is_empty():
				_heat[key] = heat_cells
	for key in _heat:
		for h: Dictionary in _heat[key].values():
			h["shown"] = false
	# A landing belongs to exactly one restored record even across stacked saves.
	var restored: Array[Dictionary] = []
	var seen := {}
	for w: Dictionary in falling:
		var lid := int(w.get("landing_id", -1))
		if lid >= 0:
			if seen.has(lid):
				continue
			seen[lid] = true
		var copy: Dictionary = w.duplicate(true)
		copy["falling"] = true
		copy["landed"] = false
		restored.append(copy)
	wrecks = restored.slice(0, MAX_WRECKS)
	_pending_landings = restored.slice(MAX_WRECKS)
	for key in terrain_marks:
		for m: Dictionary in terrain_marks[key].values():
			if not sim.is_visible(m.pos):
				_unseen[m.pos] = key
		_dirty_tile(key)
	_checkpoint_count = -1
	sync_checkpoint(sim)
	_sync_heat_view(sim)
	queue_redraw()


func bind_effect_policy(policy) -> void:
	if _effect_policy == policy:
		_on_effect_policy_changed()
		return
	if _effect_policy != null and _effect_policy.changed.is_connected(_on_effect_policy_changed):
		_effect_policy.changed.disconnect(_on_effect_policy_changed)
	_effect_policy = policy
	if policy != null and not policy.changed.is_connected(_on_effect_policy_changed):
		policy.changed.connect(_on_effect_policy_changed)
	_on_effect_policy_changed()


func _allows(feature: String) -> bool:
	return _effect_policy == null or _effect_policy.allows(feature)


func _on_effect_policy_changed() -> void:
	if not _allows("smoke"):
		smoke.clear()
	for tile in _tiles.values():
		if is_instance_valid(tile):
			tile.visible = _allows("scars")
	if _sim != null:
		_sync_heat_view(_sim)
	_r10_update_fire_state(true)
	queue_redraw()


## Non-mutating probe used by the R02 recorder and tests. Counts only entries
## the active gate would expose; invisibility is the existing simulation rule.
func visible_effect_counts(sim) -> Dictionary:
	var out := {"lights": 0, "fragments": 0, "scars": 0, "smoke": 0, "wrecks": 0}
	if _allows("lights"):
		for f in flashes:
			if sim.is_visible(f.pos):
				out.lights += 1
	for part in fragments:
		if sim.is_visible(part.pos):
			out.fragments += 1
	if _allows("scars"):
		for key in terrain_marks:
			for m: Dictionary in terrain_marks[key].values():
				if not _unseen.has(m.pos) and sim.is_visible(m.pos):
					out.scars += 1
	if _allows("smoke"):
		for puff in smoke:
			if sim.is_visible(puff.pos):
				out.smoke += 1
	for w in wrecks:
		if sim.is_visible(w.pos):
			out.wrecks += 1
	return out


## R08 probe: heat is only reported when its scar is already exposed and the
## exact same visibility/lights predicates used by the draw are true.
func visible_heat_count(sim) -> int:
	if not _allows("lights") or not _allows("scars"):
		return 0
	var out := 0
	for key in _heat:
		var chunk: Dictionary = terrain_marks.get(key, {})
		for cell in _heat[key]:
			var m: Dictionary = chunk.get(cell, {})
			if m.is_empty() or _unseen.has(m.pos) or not sim.is_visible(m.pos):
				continue
			if int(_heat[key][cell].get("stage", 0)) > 0:
				out += 1
	return out


func _dirty_tile(key: Vector2i) -> void:
	if not _tiles.has(key):
		var tile := Node2D.new()
		tile.show_behind_parent = true
		tile.position = Vector2(key) * CHUNK
		tile.draw.connect(_draw_tile.bind(tile, key))
		add_child(tile)
		_tiles[key] = tile
	var terrain:Node2D=_tiles[key]
	terrain.visible = _allows("scars")
	terrain.queue_redraw()
	# The bed and deck occlude the terrain tile. Raise *only* steel scars.
	# The child inherits reveal/quality switches and the tile's lifetime.
	if not terrain.get_child_count():
		for m in terrain_marks[key].values():
			if m.deck:
				var steel:=Node2D.new()
				steel.z_index=9
				steel.draw.connect(_draw_steel.bind(steel,key))
				terrain.add_child(steel)
				break
	if terrain.get_child_count():
		terrain.get_child(0).queue_redraw()

func _draw_steel(steel:Node2D,key:Vector2i) -> void:
	if not _allows("scars"):return
	for m in terrain_marks.get(key,{}).values():
		if m.deck and not _unseen.has(m.pos):
			_draw_deck_scar(steel, m.pos-steel.get_parent().position, float(m.width)+float(m.get("wear", 0.0)), float(m.angle), float(m.depth))


func _draw_tile(tile: Node2D, key: Vector2i) -> void:
	if not _allows("scars"):
		return
	for m: Dictionary in terrain_marks[key].values():
		if _unseen.has(m.pos):
			continue
		var p: Vector2 = m.pos - tile.position
		var w := float(m.width) + float(m.get("wear", 0.0))
		var kind: String = String(m.get("kind", "deck" if m.deck else "soil"))
		if m.deck:
			continue
		if kind == Kind.DRY_SALT or kind == Kind.WET_SALT:
			_draw_salt_scar(tile, p, w, float(m.angle), kind == Kind.DRY_SALT)
			if m.hulk == "brick":
				Art.paint(tile, "brick", p, w * 0.76, Color("#c6bfb0"), m.heading)
			elif m.hulk == "crash":
				Art.paint(tile, "crash", p, w * 0.81, Color("#d9d3c4"), m.heading - PI * 0.25)
			elif m.hulk != "":
				_draw_hull(tile, p, w, m.heading, m.hulk == "tracked")
			continue
		if m.hulk == "" and float(m.depth) + float(m.get("wear", 0.0)) < HEAVY_PIT:
			_stamp(tile, _pit, p, Vector2(w, w * 0.72), m.angle, Color("#dbd2c297"))
			continue
		Art.paint(tile, "ash", p, w * 1.09, Color("#ccc6bca1"), m.angle)
		if m.hulk == "":
			Art.paint(tile, "pit", p, w * 0.79, Color("#dccbb9ec"), m.angle)
		elif m.hulk == "crash":
			# Stop the dragged earth at the bank, even if the final impact is on dry land.
			for i in range(1, _wreck_drag_steps(m, w) + 1):
				var offset := -Vector2.from_angle(m.heading) * (w * i * 0.22)
				_stamp(tile, _pit, p + offset, Vector2(w * 0.63, w * (0.37 - i * 0.046)),
					m.heading, Color(1, 0.89, 0.76, 0.95 - i * 0.12))
			Art.paint(tile, "crash", p, w * 0.81, Color("#d4c4b5"), m.heading - PI * 0.25)
		elif m.hulk == "brick":
			Art.paint(tile, "brick", p, w * 0.76, Color("#bab3a5"), m.heading)
		else:
			_draw_hull(tile, p, w, m.heading, m.hulk == "tracked")


## R08: the number of land-only drag stamps behind a crash. The bank sample is
## repeated on every redraw, so a tile can never smear a trail onto deck/water.
func _wreck_drag_steps(m: Dictionary, w: float) -> int:
	if String(m.get("hulk", "")) != "crash":
		return 0
	var back := -Vector2.from_angle(float(m.heading))
	var steps := 0
	for i in range(1, 5):
		if _surface(m.pos + back * (w * i * 0.22)) != "land":
			break
		steps = i
	return steps


func _draw_deck_scar(tile: Node2D, p: Vector2, w: float, angle: float, _depth: float) -> void:
	# Scored metal, with narrow glints along the lip of the gouge. The tile
	# can be redrawn at any time, so never consume the particle RNG here.
	var phase := p.dot(Vector2(.271,.163))
	var axis := Vector2.from_angle(angle + sin(phase)*.17)
	var side := axis.orthogonal()
	var reach := clampf(w * .42, 13., 32.)
	_stamp(tile, _smudge, p, Vector2(1.,.69)*minf(w,69.), axis.angle(), Color("#211f1c9d"))
	for i in 6:
		var t := phase + i*2.27
		var edge := p + side * (i-2.5) * 2.3
		var a := edge - axis * reach*(.43 + .40*cos(t))
		var b := edge + axis * reach*(.21 + .18*sin(t)) + side*sin(t)*2.6
		tile.draw_line(a,b,Color("#131416b8"),2.5,true)
		tile.draw_line(a.lerp(b,.38)+side,b+side,Color("#dfd1b5ae"),1.15,true)
		var chip := b + axis*(3.+i*1.6) + side*cos(t)*6.
		tile.draw_line(chip,chip+axis*(1.+absf(sin(t))*2.),Color("#fbecbf90"),1.25,true)


func _draw_salt_scar(tile: Node2D, p: Vector2, w: float, angle: float, dry: bool) -> void:
	# Broken crust and shallow brine follow irregular, offset rims.
	var r := clampf(w*.45,14.,38.)
	var phase := p.x*.37+p.y*.21
	var rim := PackedVector2Array()
	var fills := [Color("#ede4c278"),Color("#b4a78880"),Color("#756d5c96")] if dry else [Color("#2938398a"),Color("#4666639b"),Color("#102c33a8")]
	tile.draw_set_transform(p,angle,Vector2(1.,.71))
	for k in 3:
		rim.clear()
		for j in 24:
			var rad:=TAU*j/24.
			var noise:=.13*sin(phase+rad*7.+k)+.09*cos(rad*5.-phase)
			rim.append(Vector2.from_angle(rad)*r*(1.-.32*k)*(1.+noise)+Vector2(1.3*k,-k))
		tile.draw_colored_polygon(rim,fills[k])
		if k==0:
			for j in [0,5,13,18]:
				tile.draw_polyline(rim.slice(j,j+3),Color("#fff3d5ba" if dry else "#b6d7d387"),1.6,true)
				var chip:=rim[j]*1.25
				tile.draw_line(chip,chip+Vector2(2.,1.),fills[0],2.,true)
	if dry:
		for j in range(0,24,5):
			tile.draw_line(rim[j]*.35,rim[j]*1.94,Color("#5c54418d"),1.3,true)
	else:
		tile.draw_line(Vector2(-.34,-.16)*r,Vector2(.14,-.23)*r,Color("#c6ece395"),1.4,true)
	tile.draw_set_transform(Vector2.ZERO)


func _draw_hull(tile: Node2D, p: Vector2, width: float, heading: float, tracked: bool) -> void:
	# Split the first top-down frame at the torn tread or the gap behind the cab.
	var sheet := TRACKS if tracked else WHEELS
	var body := Rect2(21, 49, 82, 39) if tracked else Rect2(18, 43, 53, 42)
	var remnant := Rect2(21, 39, 82, 10) if tracked else Rect2(71, 43, 39, 42)
	var scale_xy := Vector2.ONE * clampf(width / 134.0, 0.6, 1.15)
	var offset := Vector2(-5, -30) if tracked else Vector2(32, 6)
	tile.draw_set_transform(p, heading, scale_xy)
	tile.draw_texture_rect_region(sheet, Rect2(body.position - Vector2(64,64), body.size), body, Color("#938878"))
	if not tracked:
		tile.draw_texture_rect_region(Art.TRADE, Rect2(-22, 22, 15, 15), Rect2(954, 671, 106, 103), Color("#b9ac9a"))
	tile.draw_set_transform(p + (offset * scale_xy).rotated(heading), heading + (0.21 if tracked else -0.39), scale_xy)
	tile.draw_texture_rect_region(sheet, Rect2(-remnant.size * 0.5, remnant.size), remnant, Color("#b89e83"))
	tile.draw_set_transform(Vector2.ZERO)
	Art.paint(tile, "wreck", p, width * 0.32, Color("#c3ae98"), heading - 0.12)
	Art.paint(tile, "ash", p, width * 0.44, Color("#9f958b9a"), heading)


func reset(sim) -> void:
	enemies.active.clear()
	enemies.fallen.clear()
	# A reset can land on another map in the same FX instance. Never keep the
	# old graph's decks, rivers, or an editor provider bound to another sim.
	if _surface_sim != null and _surface_sim != sim:
		surface_provider = null
		_surface_sim = null
	var level: Dictionary = sim.bundle.get("level", {}) if sim != null else {}
	_read_rivers(level)
	_cache_decks(sim)
	for tile: Node2D in _tiles.values():
		tile.free()
	_tiles.clear()
	_traces.clear()
	_unseen.clear()
	terrain_marks = {}
	_saved_marks = {}
	_saved_falling = []
	_pending_landings = []
	_checkpoint_count = sim.checkpoints.size()
	for pool: Array in [wrecks, marks, smoke, flashes, fragments]:
		pool.clear()
	warnings.clear()
	camera_kick = Vector2.ZERO
	_rng.seed = 3642
	_clock = 0.0
	_saved_clock = 0.0
	_last_wake = Vector2.INF
	_wet_pits.clear()
	_heat.clear()
	_saved_heat = {}
	_landing_seq = 0
	_wind_tick = 0.0
	_stack_tick = 0.0
	_stack_index = 0
	_update_fog(sim)
	_r10_last_fire_draws = 0
	_r10_last_smoke_mode = ""
	_r10_seen_live = _r10_window_live()
	_r10_had_core = false
	_r10_update_fire_state(true)
	queue_redraw()


func _update_fog(sim) -> void:
	_sim = sim
	# Translucent fog would reveal new marks before first contact.
	for pos: Vector2 in _unseen.keys():
		if sim.is_visible(pos):
			_dirty_tile(_unseen[pos])
			_unseen.erase(pos)
	_sync_heat_view(sim)
	var centres := PackedVector2Array()
	for car in sim.player.cars:
		if car.hp > 0.0:
			centres.append(car.pos)
	var mat: ShaderMaterial = _fog.material
	mat.set_shader_parameter("observer_count", mini(32, centres.size()))
	centres.resize(32)
	mat.set_shader_parameter("observers", centres)
	mat.set_shader_parameter("sight", sim.sight_radius())
	var scout: Dictionary = sim.combat_stats.get("rail_scout",{})
	mat.set_shader_parameter("scout",Vector3(scout.point.x,scout.point.y,scout.radius) if scout.has("point") else Vector3.ZERO)
	mat.set_shader_parameter("clock", _clock)
	_fog.visible = true


## R08 heat is a separate clock keyed like the scar cells. Stage changes are the
## only reason the root light canvas is asked to redraw; static tiles are not.
func _heat_stage(h: Dictionary) -> int:
	if float(h.age) >= float(h.life):
		return 0
	return clampi(ceili((1.0 - float(h.age) / float(h.life)) * HEAT_STAGES), 1, HEAT_STAGES)


func _touch_scar_heat(key: Vector2i, cell: Variant, pos: Vector2) -> void:
	if not _heat.has(key):
		_heat[key] = {}
	_heat[key][cell] = {"age": 0.0, "life": HEAT_LIFE, "stage": HEAT_STAGES, "shown": false}
	var h: Dictionary = _heat[key][cell]
	h["shown"] = _sim != null and _allows("lights") and _allows("scars") and not _unseen.has(pos) and _sim.is_visible(pos)
	if h["shown"]:
		queue_redraw()


func _sync_heat_view(sim) -> void:
	if _heat.is_empty():
		return
	var lit: bool = _allows("lights") and _allows("scars")
	var changed := false
	for key in _heat:
		var chunk: Dictionary = terrain_marks.get(key, {})
		for cell in _heat[key]:
			var h: Dictionary = _heat[key][cell]
			var m: Dictionary = chunk.get(cell, {})
			var shown: bool = lit and not m.is_empty() and not _unseen.has(m.pos) and sim != null and sim.is_visible(m.pos)
			if bool(h.get("shown", false)) != shown:
				h["shown"] = shown
				changed = true
	if changed:
		queue_redraw()


func _step_scar_heat(dt: float) -> void:
	if _heat.is_empty():
		return
	var changed := false
	for key in _heat.keys():
		for cell in _heat[key].keys():
			var h: Dictionary = _heat[key][cell]
			h["age"] = float(h.age) + dt
			if float(h.age) >= float(h.life):
				_heat[key].erase(cell)
				if bool(h.get("shown", false)):
					changed = true
				continue
			var stage := _heat_stage(h)
			if stage != int(h.stage):
				h["stage"] = stage
				if bool(h.get("shown", false)):
					changed = true
		if _heat[key].is_empty():
			_heat.erase(key)
	if changed:
		queue_redraw()


func _hide_distant_smoke() -> bool:
	if _effect_policy == null or _effect_policy.distant_smoke:
		return false
	var camera := get_viewport().get_camera_2d()
	return camera != null and camera.zoom.x < 0.74


func _draw_scar_heat() -> void:
	if _effect_policy != null and not _effect_policy.embers:
		return
	if _sim == null or not _allows("lights") or not _allows("scars"):
		return
	for key in _heat:
		var chunk: Dictionary = terrain_marks.get(key, {})
		for cell in _heat[key]:
			var h: Dictionary = _heat[key][cell]
			var phase := float(h.get("stage", 0)) / float(HEAT_STAGES)
			var m: Dictionary = chunk.get(cell, {})
			if phase <= 0.0 or m.is_empty():
				continue
			# Same gate as the probe: never expose a hidden or restored-hidden ember.
			if _unseen.has(m.pos) or not _sim.is_visible(m.pos):
				continue
			var w := clampf(float(m.width) + float(m.get("wear", 0.0)), 20.0, 240.0)
			_stamp(self, _glare, m.pos, Vector2.ONE * w * (0.58 + 0.62 * phase), 0.0,
				Color(1.0, 0.34, 0.09, 0.22 * phase))
			# Localized hot debris. Keep its position stable as the ash cools.
			var az := float(m.angle) + float(m.pos.x) * 0.031
			for j in (4 if low_effects else 11):
				var a := az + j * 0.49 + sin(az + 5.21 * j) * 1.5
				var r := (0.05 + 0.18 * absf(sin(az * 3.0 + j * 4.75))) * w
				var at: Vector2 = m.pos + Vector2.from_angle(a) * r
				var heat := maxf(0.0, phase - 0.54 * absf(sin(a * 2.2)))
				var scale := minf(w, 115.0) * (0.35 + heat * 0.65)
				_stamp(self, _glare, at, Vector2.ONE * scale * 0.31, a, Color(1, 0.30, 0.04, heat * 0.46))
				var extent := Vector2(0.038, 0.084) * scale
				_stamp(self, _ember, at, extent, a * 3.5, Color(1.0, 0.66, 0.32, 0.91 * heat))


# When a full smoke pool rejects a cheap puff, the minimum stays valid
# until another insert or the next simulation tick.
var _smoke_floor := -INF


func _store(pool: Array, limit: int, item: Dictionary) -> void:
	item.age = 0.0
	if pool.size() >= limit:
		if is_same(pool, marks):
			pool.pop_front()
		else:
			var incoming := _r10_pool_score(item)
			if is_same(pool,smoke) and incoming < _smoke_floor:
				return
			var victim := _r10_evict_index(pool)
			var minimum := _r10_pool_score(pool[victim])
			if incoming < minimum:
				if is_same(pool,smoke):
					_smoke_floor = minimum
				return
			pool.remove_at(victim)
	if is_same(pool,smoke):
		_smoke_floor = -INF
	pool.append(item)


func _r10_evict_index(pool: Array) -> int:
	var worst := -1
	var worst_score := INF
	var worst_age := -INF
	for i in range(pool.size()):
		var part: Dictionary = pool[i]
		var score := _r10_pool_score(part)
		var age := float(part.get("age", 0.0))
		if score < worst_score - 0.0001 or (absf(score - worst_score) <= 0.0001 and age > worst_age):
			worst = i
			worst_score = score
			worst_age = age
	return worst


## Invisible and expired samples leave first, then old/low-priority visible
## ones. Major blast smoke and player-contact flashes carry a higher r10_prio;
## haze is deliberately the first visible class to go. Marks keep the R09 FIFO
## path by array identity, so scar rollover is bit-for-bit unchanged.
func _r10_pool_score(part: Dictionary) -> float:
	var pos: Vector2 = part.get("pos", Vector2.ZERO)
	var age := float(part.get("age", 0.0))
	var life := maxf(float(part.get("life", 1.0)), 0.001)
	var t := clampf(age / life, 0.0, 1.0)
	var travel = part.get("travel", null)
	if travel is Vector2:
		var flight := maxf(float(part.get("flight", life)), 0.001)
		pos += (travel as Vector2) * (1.0 - pow(1.0 - clampf(age / flight, 0.0, 1.0), 2.0))
	var visible: bool = _sim == null or _sim.is_visible(pos)
	var priority := float(part.get("r10_prio", 1.0))
	if part.get("haze", false):
		priority -= 0.8
	if not visible:
		return -100.0 - t
	if age >= life:
		return -50.0 + t
	return priority * 10.0 + (1.0 - t) * 4.0
func _puff(pos: Vector2, kind: String, width: float, life: float, velocity: Vector2, blast := false, haze := false) -> void:
	if not _allows("smoke"):
		return
	_store(smoke, MAX_SMOKE, {"pos": pos, "blast":blast, "haze":haze, "vel": velocity, "width": width, "life": life,
		"angle": _rng.randf_range(-PI, PI), "color": SMOKE[kind], "r10_kind": kind,
		"r10_prio": 0 if haze else (2 if blast else 1)})


func _flash(pos: Vector2, kind: String, width: float, life: float, angle: float, tint: Color, style := "") -> Dictionary:
	var item := {"pos": pos, "kind": kind, "life": life, "width": width,
		"angle": angle, "color": tint, "style":style,
		"r10_prio": 5 if style == "player_contact" else (3 if kind == "blast" else 2)}
	_store(flashes, MAX_FLASHES, item)
	if is_same(item,flashes.back()):
		_r10_update_fire_state(true)
	return item


func _cache_decks(sim) -> void:
	# Rebuild on every reset. Match BridgeSpan's real girder width: 35 for the
	# land/valley bridges and 67 for the port bridges. Sample every 11 units
	# along the current graph so bends and bank ends follow the drawn deck.
	_decks.clear()
	if sim == null or sim.get("graph") == null:
		return
	var level: Dictionary = sim.bundle.get("level", {}) if sim.bundle is Dictionary else {}
	var terrain: Dictionary = level.get("terrain", {})
	for bridge: Dictionary in terrain.get("bridges", []):
		if not sim.graph.edges.has(bridge.edge_id):
			continue
		var lo := float(bridge.s_range[0])
		var hi := float(bridge.s_range[1])
		if hi <= lo:
			continue
		var radius := 67.0 if String(bridge.get("style", "")) == "port" else 35.0
		var n := ceili((hi - lo) / 11.0)
		var outline := PackedVector2Array()
		outline.resize(2 * (n + 1))
		for i in n + 1:
			var point: Dictionary = sim.graph.sample_raw_edge(bridge.edge_id, lerpf(lo, hi, float(i) / n))
			var normal := Vector2.DOWN.rotated(point.angle) * radius
			outline[i] = point.pos + normal
			outline[-1-i] = point.pos - normal
		var bounds := Rect2(outline[0], Vector2.ZERO)
		for p in outline:
			bounds = bounds.expand(p)
		_decks.append({"bounds": bounds.grow(0.1), "outline": outline})


func bind_surface(provider, sim = null) -> void:
	# The provider is optional and deliberately scoped to one simulation. The
	# editor binds its live drawing surface; campaign controllers need no hook.
	surface_provider = provider
	_surface_sim = sim


# R07 five-way surface classification: deck / water / soil / dry_salt / wet_salt.
# Precedence mirrors the artwork: an explicit provider (editor trial) uses the
# exact generated mask and hand-bridge polygons it is currently drawing;
# otherwise campaign salt works, then campaign bridge decks, then rivers.
func surface_kind(pos: Vector2) -> String:
	if surface_provider != null and surface_provider.has_method("surface_kind"):
		return String(surface_provider.surface_kind(pos))
	if salt_surface != null:
		if salt_surface.has_method("surface_kind"):
			return String(salt_surface.surface_kind(pos))
		return Kind.from_legacy(String(salt_surface.response(pos)))
	for span in _decks:
		if span.bounds.has_point(pos) and Geometry2D.is_point_in_polygon(pos, span.outline):
			return Kind.DECK
	for river: Dictionary in _rivers:
		if absf(pos.x - Atmosphere.river_at(river.points, pos.y).x) < float(river.width) * 0.5:
			return Kind.WATER
	return Kind.SOIL


# Compatibility classifier kept for sound routing and pre-R07 callers/tests.
func _surface(pos: Vector2) -> String:
	return Kind.legacy(surface_kind(pos))


func _mark(pos: Vector2, width: float, hulk := "", heading := 0.0, angle := NAN) -> bool:
	var surface := surface_kind(pos)
	if surface == Kind.WATER:
		return false
	var deck := surface == Kind.DECK
	_store(marks, MAX_MARKS, {"pos": pos, "width": width * _rng.randf_range(0.77, 1.09),
		"angle": _rng.randf_range(-PI, PI) if is_nan(angle) else angle, "depth": width,
		"deck": deck, "kind": surface, "hulk": "" if deck else hulk, "heading": heading,
		"born": _clock, "wear": 0.0})
	var hit: Dictionary = marks.back()
	hit.make_read_only()
	var key := Vector2i((pos / CHUNK).floor())
	# A tile can straddle a girder and its bank. Keep the original ground key
	# (including wreck priority) and a separate R07 steel slot in one 24u square.
	var xy := Vector2i((pos / MARK_CELL).floor())
	var cell: Variant = Vector3i(xy.x, xy.y, 1) if deck else xy
	if not terrain_marks.has(key):
		terrain_marks[key] = {}
	var prev: Dictionary = terrain_marks[key].get(cell, {})
	# The first wreck owns its cell: its dictionary and silhouette stay identical.
	if not prev.is_empty() and String(prev.hulk) != "":
		return true
	# Copy the key group only at the first write after a save. Individual scar
	# dictionaries stay read-only; _saved_marks keeps the old group intact.
	if is_same(terrain_marks[key], _saved_marks.get(key)):
		terrain_marks[key] = terrain_marks[key].duplicate()
	var m: Dictionary = hit.duplicate()
	if not prev.is_empty():
		# Every follow-up hit wears a soil/salt/steel cell a little deeper.
		# Wear is separate from raw depth so R07 snapshots keep their raw depth;
		# drawing uses width + wear and depth + wear. Both are bounded and keep
		# the deepest pit / first wreck (a new wreck may replace a plain pit).
		m["width"] = maxf(float(prev.width), float(hit.width))
		m["depth"] = maxf(float(prev.depth), width)
		m["wear"] = minf(SCAR_WEAR_CAP, float(prev.get("wear", 0.0))
			+ clampf(minf(float(prev.depth), width) * 0.08, 1.5, 9.0))
		_unseen.erase(prev.pos)
	m.make_read_only()
	terrain_marks[key][cell] = m
	if not _sim.is_visible(m.pos):
		_unseen[m.pos] = key
	_dirty_tile(key)
	_touch_scar_heat(key, cell, m.pos)
	return true


func _scatter(pos: Vector2, count: int, width: float, heading: float, spread: float, color: Color, kind := "spark", scale := 1.0) -> void:
	if low_effects and kind == "scrap":
		return
	for i in (mini(count, 4) if low_effects else count):
		var flight := _rng.randf_range(0.27, 0.54)
		var ray := Vector2.from_angle(heading + _rng.randf_range(-spread, spread))
		var travel := ray * width * _rng.randf_range(0.43, 1.35)
		_store(fragments, MAX_FRAGMENTS, {"pos": pos, "travel": travel, "color": color,
			"turn": _rng.randf_range(-12.0, 12.0), "kind": kind, "flight": flight,
			"scale":scale, "height": _rng.randf_range(8.0, 22.0), "life": flight if kind in ["spark", "brine", "grit", "shrapnel"] else 6.0,
			"r10_prio": 0})


func recoil(mount: Dictionary) -> float:
	for i in range(flashes.size() - 1, -1, -1):
		var f := flashes[i]
		if is_same(f.get("mount"), mount):
			var t := float(f.age) / float(f.life)
			return float(f.width) * 0.105 * smoothstep(0.0, 0.13, t) * (1.0 - smoothstep(0.13, 1.0, t))
	return 0.0


func fired(ev: Dictionary, style := "", atlas: SpriteAtlasCache = null) -> void:
	var port := Ports.solve(_sim, atlas, ev)
	if ev.side == "enemy":
		port = enemies.fire(_sim,atlas,ev,port,Ordnance.calibre(ev))
	var pos: Vector2 = port.pos
	var angle := float(ev.angle)
	var forward := Vector2.from_angle(angle)
	var bore := Ordnance.calibre(ev)
	var rapid := bore < 0.81 or style == "manual_rapid"
	var heavy := bore > 1.19 or style == "manual_heavy"
	var serial := int(ev.get("shot_id", 0))
	if serial > 0:
		_traces[serial] = pos
	var life := 0.32 if heavy else (0.115 if rapid else 0.205)
	var flash := _flash(pos, "shot", 39.0 * bore, life, angle, SHOT[ev.side], style)
	flash.merge({"side":ev.side, "mount":port.get("mount",{}), "port":port, "phase":serial*2.4, "shot_id":serial})
	var wind := _wind()
	var spread := (26.0 if rapid else 55.0) * bore
	_puff(pos + forward * 5.0, "steam", spread, 0.37 if rapid else 0.82, forward * 32.0 + wind)
	if not low_effects and not rapid:
		for sign_x: float in [-1.0, 1.0]:
			var drift := forward * 19.0 + forward.orthogonal() * sign_x * (52.0 if heavy else 26.0)
			_puff(pos + forward * 6.0, "ash", spread * 0.94, 1.14 if heavy else 0.68, drift + wind)
		_scatter(pos, 4 if heavy else 2, 32.0 * bore, angle, 0.44, Color("#ffc774"))
	if ev.side != "enemy":
		_scatter(ev.get("origin", ev.pos - forward * 20.0), 1, 42.0 * bore, angle + 1.88, 0.39, Color("#d49c4d"), "brass", minf(1.0, bore * 0.84))


func _wind() -> Vector2:
	return salt_surface.wind + Vector2.UP * 14.0 if salt_surface != null else Vector2(-12, -16)


func _water_splash(pos: Vector2, size: float, angle: float) -> void:
	_flash(pos, "splash", size * 1.25, 0.58, angle, Color("#bbecff"))
	_puff(pos, "steam", size * 1.55, 0.7, Vector2(-8, -37))


func impact(ev: Dictionary) -> void:
	var pos: Vector2 = ev.get("contact", ev.pos)
	var serial := int(ev.get("shot_id", 0))
	var start: Vector2 = _traces.get(serial, pos)
	_traces.erase(serial)
	if ev.has("contact") and ev.hit != "ground" and _sim != null and not _sim.is_visible(ev.pos):
		return
	var angle := float(ev.angle)
	var axis := Vector2.from_angle(angle)
	var air: bool = ev.domain == "air"
	var shell := float(ev.splash_radius) >= 8.0 or air
	var size := clampf(18.0 + float(ev.splash_radius) * 0.84, 19.0, 78.0)
	var wind := _wind()
	var kind := "hit"
	var style := ""
	var tint := Color("#ffd385")
	var terrain: bool = ev.hit == "ground" and not air
	var ground := surface_kind(pos) if terrain else ""
	if ground == Kind.WATER:
		_water_splash(pos, size, angle)
		return
	# Natural surfaces have their own plume. Black smoke would bury the spray.
	if shell and not air and (not terrain or ground == Kind.DECK) and not low_effects:
		for i in 3:
			var ray := Vector2.from_angle(serial * 2.4 + i * 2.095)
			_puff(pos + ray * size * 0.11, "soot" if i != 1 else "ash", size * (1.06 + i * 0.14),
				0.8 + i * 0.19, ray * size * 0.46 + wind + Vector2.UP * 12.0, true)
	if terrain:
		if ground == Kind.DECK:
			_mark(pos, size * 1.3, "", 0.0, angle)
			kind = "deck_hit"
			_scatter(pos, 10, size * 1.9, angle, 0.78, Color("#ffd787"))
			_scatter(pos, 3, size * 0.9, angle + PI, 0.9, Color("#b8c9c4"), "grit")
			_puff(pos, "ash", size * 0.9, 0.46, wind)
		else:
			_mark(pos, size * 1.3)
			match ground:
				Kind.DRY_SALT:
					tint = Color("#fff0ce")
					_scatter(pos, 8, size * 1.12, angle + PI, 1.3, Color("#f0e4c4"), "grit")
					_puff(pos, "salt", size * 1.85, 1.12, wind)
				Kind.WET_SALT:
					tint = Color("#bfe7df")
					_scatter(pos, 8, size * 1.25, angle + PI, 1.35, Color("#86aaa4"), "brine")
					_scatter(pos, 4, size * 0.95, angle + PI, 1.1, Color("#4e6562"), "mud")
					_puff(pos, "brine", size * 1.6, 0.82, wind + Vector2.UP * 7.0)
				_:
					_scatter(pos, 9, size * 1.35, angle, 1.24, Color("#654630"), "grit")
					_puff(pos, "dust", size * 2.0, 1.25, wind)
	elif air:
		kind = "airburst"
		# Compact drifting flak puffs, with space between them for the target.
		for i in (2 if low_effects else 7):
			var ray := Vector2.from_angle(serial * 1.71 + i * 2.4)
			var spread := .53 + .46 * sin(serial * .6 + i * 1.9)
			# One dense core trails asymmetric wisps rather than a ring.
			if i == 0:
				_puff(pos, "flak", size*2.24, 1.39, wind + Vector2.UP*19., true)
			else:
				_puff(pos + ray*size*.19*spread, "flak", size*(.86+.78*spread),
					.94+.48*spread, wind+Vector2.UP*(14.+13.*spread)+ray*size*spread, true)
		_scatter(pos, 9, size * 1.66, angle, PI, Color("#ffeacb"), "shrapnel")
	elif ev.hit == "building":
		kind = "masonry"
		_puff(pos, "dust", size * 1.6, 0.76, wind - axis * 23.0)
		_scatter(pos, 7, size * 0.92, angle + PI, 1.34, Color("#b99a79"), "grit")
	else:
		kind = "strike"
		# Deflected fragments run along the plate, not into the vehicle.
		var glance := 0.88 if serial % 2 == 0 else -0.88
		_scatter(pos, 8, size * 1.67, angle + PI + glance, 0.62, tint)
		_scatter(pos, 4, size * 0.91, angle + PI - glance, 0.7, Color("#ffad63"))
		_puff(pos, "light", size * 1.08, 0.51, wind - axis * 18.0)
	if ev.hit == "enemy" and ev.side == "player":
		if not air:kind = "strike"
		style = "player_contact"
	var hit := _flash(pos, kind, size, 0.36 if shell else 0.20, angle, tint, style)
	hit.merge({"phase":serial * 2.4, "he":shell, "shot_id":serial,
		"incoming":clampf(axis.dot(pos - start), 0.0, 29.0)})


func car_hit(ev: Dictionary, cars: Array) -> void:
	if ev.damage <= 0.0:
		return
	for car in cars:
		if car.instance_id == ev.car_instance_id:
			var cargo: bool = String(car.role).begins_with("mission_") or car.role == "freight"
			var prior: Dictionary = warnings.get(car.instance_id, {})
			var loss := float(prior.get("loss", 0.0)) + float(ev.damage)
			var tag := SimulationWorld.cargo_label(car) if cargo else ""
			if SimulationWorld.CARGO_LABELS.has(car.instance_id):
				tag = tag.rsplit(" ", true, 1)[0]
			warnings[car.instance_id] = {"loss": loss, "cargo":cargo, "tag": tag, "left": 1.1 if cargo else 0.32}
			break


func killed(ev: Dictionary, camera_pos: Vector2) -> void:
	var air: bool = ev.domain == "air"
	var size := clampf(float(ev.radius) * 4.9, 78.0, 168.0)
	var actor_id = ev.get("id","")
	var pose = enemies.fallen.get(actor_id,enemies.active.get(actor_id))
	enemies.fallen.erase(actor_id)
	if pose and pose.actor.catalog_id != ev.catalog_id:
		pose = null
	var angle := float(pose.hull if pose else ev.angle)
	var pos: Vector2 = ev.pos
	var hulk := "crash" if air else ("brick" if ev.domain == "facility" else "wreck")
	var id := String(ev.catalog_id)
	var model := id.trim_prefix("enemy_c").to_int() if id.begins_with("enemy_c") else 0
	if hulk == "wreck" and (id == "enemy_light_tank" or model in [7, 8] or (model >= 25 and model <= 40)):
		hulk = "tracked"
	if _explode(pos, size * 0.68 if air else size, not air, hulk, angle):
		# Landed wrecks already have decals. A falling one still owes a ground or water impact.
		if wrecks.size() >= MAX_WRECKS:
			var spent := wrecks.find_custom(func(w): return not w.falling)
			if spent >= 0:
				wrecks.remove_at(spent)
		var wreck := {"catalog_id": ev.catalog_id, "pos": pos, "angle": angle, "aim":pose.aim if pose else angle, "age": 0.0,
			"start": pos, "heading": angle, "width": size, "falling": air,
			"landing_id": _landing_seq, "landed": not air,
			"spilled": not air and pose != null and pose.animated and _surface(pos) != "deck"}
		_landing_seq += 1
		if wrecks.size() < MAX_WRECKS:
			wrecks.append(wreck)
		elif air:
			_pending_landings.append(wreck)
	var proximity := clampf(1.0 - camera_pos.distance_to(pos) / 840.0, 0.0, 1.0)
	if not low_effects and _sim.is_visible(pos):
		camera_kick = Vector2.from_angle(angle) * (proximity * 3.6)


## R08: one landing path for both capped pending planes and live falling
## wrecks. Clearing falling before the mark/heat makes a second call a no-op;
## water returns false so the caller drops the record without a scar.
func _land_wreck(w: Dictionary) -> bool:
	if not bool(w.get("falling", false)) or bool(w.get("landed", false)):
		return false
	w["falling"] = false
	w["landed"] = true
	w["age"] = 0.0
	return _explode(w.pos, float(w.width), true, "crash", w.start.angle_to_point(w.pos))


func _explode(pos: Vector2, width: float, grounded: bool, hulk := "", heading := 0.0) -> bool:
	var kind: String = surface_kind(pos) if grounded else Kind.SOIL
	if grounded and hulk == "":
		# BUILDING_LOST is wired through the controllers as _explode(..., true)
		# with no hulk. It is a masonry blast, not a shell hitting open soil:
		# keep the blast and debris but do not stamp a crater at the foot.
		_flash(pos, "blast", width, 0.64, _rng.randf_range(-PI, PI), Color("#fa9036"))
		_scatter(pos, 14 if not low_effects else 5, width * 0.82, 0.0, PI, Color("#ffae42"))
		for k in (2 if low_effects else 6):
			var dir := Vector2.from_angle(k * TAU / 6 + _rng.randf_range(-0.27, 0.27))
			_puff(pos + dir * width * 0.15, "dust" if k % 3 == 1 else "ash",
				width * _rng.randf_range(0.55, 0.85), 1.2,
				dir * _rng.randf_range(11.0, 29.0) + Vector2(-15, -23), true)
		return true
	if grounded and not _mark(pos, width * 1.12, hulk, heading):
		_flash(pos, "splash", width, 0.72, heading, Color("#abdbf5"))
		for i in (2 if low_effects else 6):
			_puff(pos, "steam", width * 0.63, 1.25, Vector2.from_angle(i * TAU / 6) * 39.0 + Vector2.UP * 32.0)
		return false
	_flash(pos, "blast", width, 0.64, _rng.randf_range(-PI, PI), Color("#fa9036"))
	var deck: bool = grounded and kind == Kind.DECK
	_scatter(pos, 19, width * (1.2 if deck else 0.93), 0.0, PI, Color("#ffe097" if deck else "#ffae42"))
	if not deck:
		_scatter(pos, 7, width * 0.74, 0.0, PI, Color("#65615b"), "scrap")
	var count := 2 if low_effects else (4 if deck else 8)
	for k in count:
		var dir := Vector2.from_angle(k * TAU / count + _rng.randf_range(-0.27, 0.27))
		# Reuse two of the eight land puffs for the slow layer, without growing the pool.
		var haze := grounded and count == 8 and k in [0, 3]
		var smoke := "soot"
		if grounded and not deck:
			if kind == Kind.DRY_SALT:
				smoke = "salt"
			elif kind == Kind.WET_SALT:
				smoke = "brine" if k % 2 else "soot"
			elif k % 3 == 1:
				smoke = "dust"
		_puff(pos + dir * width * 0.15, smoke,
			width * _rng.randf_range(0.68, 1.06), 1.3 if deck or low_effects else _rng.randf_range(1.3, 2.8) + (3.0 if haze else 0.0),
			dir * _rng.randf_range(11.0, 33.0) + Vector2(-15, -23), true, haze)
	return true


func emit_train_smoke(dt: float, sim, propulsion: String) -> void:
	var loco: Dictionary = sim.player.driving_loco()
	if not loco.is_empty() and propulsion != "electric":
		var steam := propulsion == "steam"
		var speed := absf(sim.player.speed_kmh)
		_stack_tick += dt
		if _stack_tick >= (lerpf(0.28, 0.068, minf(speed / 85.0, 1.0)) if steam else 0.45):
			_stack_tick = 0.0
			var dir := Vector2.from_angle(loco.angle)
			var vent := 16.0 if steam else -14.0
			if STACKS.has(loco.catalog_id):
				var ports: Array = STACKS[loco.catalog_id]
				vent = ports[_stack_index % ports.size()]
				_stack_index += 1
			var source: Vector2 = loco.pos + dir * vent
			var drift := Vector2(-10, -33) - dir * (speed * 0.33)
			if salt_surface != null:
				drift = salt_surface.wind + Vector2.UP*22 - dir * (speed*.33)
			_puff(source, "steam" if steam and speed < 1.0 else "coal", 45.0 if steam else 27.0, 0.92, drift)
	_wind_tick += dt
	if _wind_tick < 0.11:
		return
	_wind_tick = 0.0
	if sim.bundle.level.get("grand", false) and not loco.is_empty():
		_pass_scars(sim, loco)
	for car in sim.player.cars:
		if car.smoke_level > 0:
			_puff(car.pos, "soot" if car.smoke_level >= 2 else "light", 42.0, 1.16, Vector2(-12, -28))
	for w in wrecks:
		if not low_effects and w.age < 21.0 and sim.is_visible(w.pos) and _surface(w.pos) != "deck" and _rng.randf() < 0.5:
			_puff(w.pos + Vector2(_rng.randf_range(-9, 9), 0), "soot",
				_rng.randf_range(55, 92), 2.65, Vector2(_rng.randf_range(-32, -20), -41), false, true)


func _pass_scars(sim, loco: Dictionary) -> void:
	if not _wet_pits.is_empty():
		_wet_pits.clear()
		queue_redraw()
	var pos: Vector2 = loco.pos
	if _last_wake.distance_squared_to(pos) > 144.0 * 144.0:
		_last_wake = Vector2.INF
	if low_effects or terrain_marks.is_empty():
		return
	var camera := get_viewport().get_camera_2d()
	if camera != null and camera.zoom.x < 0.74:
		return
	var wet: bool = sim.weather.sample(sim).x >= 0.5
	var passing := absf(sim.player.speed_kmh) >= 14.0 and _last_wake == Vector2.INF
	if not wet and not passing:
		return
	# Inspect at most four nearby chunks at the smoke cadence, never the whole battlefield.
	var lo := Vector2i(((pos - Vector2.ONE * 265.0) / CHUNK).floor())
	var hi := Vector2i(((pos + Vector2.ONE * 265.0) / CHUNK).floor())
	var nearest := 84.0 * 84.0
	var pit := Vector2.INF
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			var key := Vector2i(x, y)
			if not terrain_marks.has(key):
				continue
			for m: Dictionary in terrain_marks[key].values():
				if m.deck or m.hulk != "" or _clock - m.born < 1.2:
					continue
				var d := pos.distance_squared_to(m.pos)
				if wet and d < 265.0 * 265.0 and _wet_pits.size() < 12:
					_wet_pits.append(m)
				if d < nearest:
					nearest = d
					pit = m.pos
	if not _wet_pits.is_empty():
		queue_redraw()
	if not passing or pit == Vector2.INF or _surface(pos) != "land":
		return
	_last_wake = pos
	var back := Vector2.from_angle(loco.angle) * -signf(sim.player.speed_kmh)
	if wet:
		_scatter(pit, 6, 27.0, back.angle(), 1.4, Color("#786047"), "mud")
	else:
		_puff(pit, "dust", 50.0, 0.83, back * 36.0 + Vector2(-8, -17))
		_puff(pit + back * 6.0, "ash", 36.0, 0.65, back * 62.0 + Vector2(-8, -36))


func _draw() -> void:
	if not is_visible_in_tree() or _r10_host_blocked():
		return
	_draw_scar_heat()
	if not low_effects and not _hide_distant_smoke():
		for puff in smoke:
			if not puff.haze or not _sim.is_visible(puff.pos):
				continue
			var age: float = puff.age
			var t: float = age / puff.life
			var drift := Vector2(-32.0, -18.0 + 7.0 * sin(_clock * 1.6 + puff.angle))
			if salt_surface != null: drift = salt_surface.wind
			var center: Vector2 = puff.pos + puff.vel * (1.0 - exp(-age)) + drift * age * smoothstep(0.0, 1.8, age)
			if not _sim.is_visible(center):
				continue
			var size: float = puff.width * (0.56 + 1.25 * sqrt(t))
			var alpha := smoothstep(0.0, 0.48, age) * (1.0 - smoothstep(0.15, 1.0, t))
			_stamp(self, _smudge, center, Vector2(size * 1.28, size * 0.86), 0.36 + 0.19 * sin(puff.angle + age),
				Color(puff.color, alpha * (0.48 if puff.blast else 0.34)))
	for m in _wet_pits:
		var r := clampf(m.width * 0.16, 3.0, 17.0)
		_stamp(self, _glare, m.pos, Vector2(r * 3.4, r * 1.65), -0.14, Color("#162128c4"))
		draw_set_transform(m.pos, -0.14, Vector2(1, 0.43))
		draw_circle(Vector2.ZERO, r, Color("#3a51584a"))
		draw_arc(Vector2.ZERO, r * 0.83, 1.74, 2.62, 6, Color("#b3c7c797"), 2.3, true)
		draw_arc(Vector2.ZERO, r * 0.72, 0.5, 1.18, 5, Color("#bbd6d691"), 1.8, true)
		draw_arc(Vector2(-r * 0.18, 0), r * 0.42, 3.63, 5.57, 8, Color("#94aeb578"), 1.8, true)
		draw_set_transform(Vector2.ZERO)


func step(dt: float, sim) -> void:
	_smoke_floor = -INF
	enemies.step(dt,sim)
	_clock += dt
	_update_fog(sim)
	_step_scar_heat(dt)
	if not smoke.is_empty() and not low_effects:
		queue_redraw()
	camera_kick = camera_kick.rotated(dt * 72.0) * exp(-dt * 20.0)
	if low_effects or camera_kick.length_squared() < 0.002:
		camera_kick = Vector2.ZERO
	for key in warnings.keys():
		warnings[key].left -= dt
		if warnings[key].left <= 0.0:
			warnings.erase(key)
	for pool: Array in [smoke, flashes, fragments]:
		for i in range(pool.size() - 1, -1, -1):
			var part: Dictionary = pool[i]
			part.age += dt
			if part.get("kind", "") in ["brass", "scrap"] and not part.get("settled", false) and part.age >= part.flight:
				part.settled = true
				if surface_kind(part.pos + part.travel) == Kind.WATER:
					part.age = part.life
			if part.age >= part.life:
				pool.remove_at(i)
	for i in range(_pending_landings.size() - 1, -1, -1):
		var pending := _pending_landings[i]
		pending.age += dt
		if pending.age >= 0.88:
			_fall_pose(pending, 1.0)
			_land_wreck(pending)
			_pending_landings.remove_at(i)
	for i in range(wrecks.size() - 1, -1, -1):
		var w: Dictionary = wrecks[i]
		w.age += dt
		if not w.falling and w.age >= 21.0:
			wrecks.remove_at(i)
			continue
		if w.falling:
			var t := minf(1.0, w.age / 0.88)
			_fall_pose(w, t)
			if t >= 1.0:
				if not _land_wreck(w):
					wrecks.remove_at(i)
			elif int(w.age * 30.0) != int((w.age - dt) * 30.0):
				_puff(w.pos, "soot", 47.0, 0.82, Vector2(-15, -24))
	var has_core := not flashes.is_empty()
	if has_core or _r10_had_core:
		_r10_update_fire_state(true)
	else:
		_r10_update_fire_state(false)
	_r10_had_core = has_core


func _fall_pose(w: Dictionary, t: float) -> void:
	w.pos = w.start + Vector2.from_angle(w.heading) * (120.0 * t) + Vector2(28, 43) * t * t
	w.angle = w.heading + t * t * 2.1


func _stamp(canvas: Node2D, tex: Texture2D, pos: Vector2, extent: Vector2, angle: float, tint: Color) -> void:
	if tex == _glare and not _allows("lights"):
		return
	canvas.draw_set_transform(pos, angle)
	canvas.draw_texture_rect(tex, Rect2(-extent * 0.5, extent), false, tint)
	canvas.draw_set_transform(Vector2.ZERO)


func draw_wrecks(canvas, falling: bool) -> void:
	if not _r10_window_live():return
	# Spent cases and settled metal go under the next car, including when reversing.
	if not falling:
		for f in fragments:
			if f.get("settled", false) and _sim.is_visible(f.pos + f.travel):
				_draw_particle(canvas, f)
	for w in wrecks:
		if w.falling != falling or not _sim.is_visible(w.pos):
			continue
		var pos: Vector2 = w.pos
		var age := float(w.age)
		if falling:
			if solar_cast.z != 0.0:
				var shadow := Air.cast_offset(solar_cast) * (1.0 - pow(age / 0.88, 2.0))
				var tint := Color.WHITE if solar_cast.z < 0.0 else Color(.05,.06,.08,.25*solar_cast.z)
				canvas._draw_unit_sheet(w.catalog_id, pos + shadow, w.angle, solar_cast.z < 0.0, tint)
			canvas._draw_unit_sheet(w.catalog_id, pos, w.angle, false, Color(0.62, 0.53, 0.42))
		elif not low_effects and (age < 0.95 or (w.get("spilled",false) and age < 7.0)):
			enemies.breakup(canvas,canvas.ctrl.atlas,w,solar_cast)
		if age < 14.0 and (_effect_policy == null or _effect_policy.embers) and (falling or _surface(pos) != "deck"):
			var heat := (1.0 - age / 14.0) * (0.79 + 0.12 * sin(age * 17.0))
			var hot := pos + Vector2.from_angle(w.angle) * 8.0
			_stamp(canvas, _glare, hot, Vector2.ONE * 46, 0, Color(1, 0.34, 0.08, heat))
			for j in 3:
				var ember := hot + Vector2.from_angle(j * 2.19) * (j + 1) * 3.0
				_stamp(canvas, _ember, ember, Vector2(10, 16 + 6 * sin(age * 13 + j)), -0.37, Color(1, 0.76, 0.41, heat))


func draw_zone(canvas: Node2D, sim) -> void:
	if not _r10_window_live():return
	var p = sim.pursuit
	var pending: bool = p.warning_until > sim.sim_time
	if not pending and p._remaining <= 0:
		return
	var pulse: float = 0.75 + 0.2 * cos(sim.sim_time * TAU) if pending and not low_effects else 0.88
	var tone := Color("#ffc460") if pending else Color("#ff7852")
	for i in 32:
		var a := i * TAU / 32.0
		canvas.draw_arc(p.warning_pos, p.warning_radius, a, a + 0.128, 4, Color(0.12,0.07,0.03,0.78), 5.0, true)
		canvas.draw_arc(p.warning_pos, p.warning_radius, a, a + 0.128, 4, Color(tone,pulse), 2.5, true)


func draw_warning(canvas: Node2D, car: Dictionary) -> void:
	if not _r10_window_live():return
	if not warnings.has(car.instance_id):
		return
	var warning: Dictionary = warnings[car.instance_id]
	var alpha := minf(1.0, warning.left * 4.0)
	var pos: Vector2 = car.pos
	for s: float in [-1.0, 1.0]:
		var tip: Vector2 = pos + Vector2.from_angle(car.angle) * (car.length * 0.4 * s)
		var along := Vector2.from_angle(car.angle) * s * 9.0
		var across := Vector2.from_angle(car.angle + PI * 0.5) * 21.0
		if not warning.cargo:
			canvas.draw_line(tip - across * 0.65, tip + across * 0.65, Color(1, 0.78, 0.33, alpha), 3.0, true)
			continue
		var corners := PackedVector2Array([tip - along + across, tip + across, tip - across, tip - along - across])
		canvas.draw_polyline(corners, Color(0.08, 0.05, 0.02, alpha), 4.0, true)
		canvas.draw_polyline(corners, Color(1, 0.35, 0.18, alpha), 2.0, true)
	if not warning.cargo:
		return
	var label := "%s  −%d" % [warning.tag, maxi(1, roundi(warning.loss))]
	var font := ThemeDB.fallback_font
	var width := ceilf(font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x) + 14.0
	var baseline := pos - Vector2(width * 0.5, 51)
	canvas.draw_rect(Rect2(baseline-Vector2(0,19),Vector2(width,25)), Color(0.12,0.06,0.03,0.92*alpha))
	canvas.draw_string(font,baseline,label,HORIZONTAL_ALIGNMENT_CENTER,width,17,Color(1,0.77,0.52,alpha))


func draw_airborne(canvas: Node2D, sim) -> void:
	_r10_last_smoke_draws = 0
	if not is_visible_in_tree() or _r10_host_blocked():
		_r10_last_smoke_mode = "off"
		return
	_r10_last_smoke_mode = "legacy" if low_effects else "atlas"
	var speed := smoothstep(0.0, 85.0, absf(sim.player.speed_kmh))
	var leading: Vector2 = sim.player.cars[-1 if sim.player.speed_kmh < 0 else 0].pos if not sim.player.cars.is_empty() else Vector2.INF
	var hide_distant := _hide_distant_smoke()
	for puff in smoke:
		if puff.haze or (hide_distant and not puff.blast) or not sim.is_visible(puff.pos):
			continue
		var t := float(puff.age) / float(puff.life)
		var center: Vector2 = puff.pos + puff.vel * (puff.age * (1.0 - 0.22 * t))
		var size := float(puff.width) * (0.28 + sqrt(t) * 0.91)
		var opacity := pow(1.0 - t, 1.15) * 0.95
		if puff.get("r10_kind","") == "flak":
			# Same sun displacement as aircraft. Leave clear air between flak and its shadow.
			opacity *= smoothstep(0.,.082,puff.age)
			if not low_effects and solar_cast.z != 0.0:
				var power := 1.0 if solar_cast.z < 0.0 else solar_cast.z
				_stamp(canvas,_smudge,center+Air.cast_offset(solar_cast),Vector2(.91,.73)*size,puff.angle,Color(.04,.04,.05,opacity*.118*power))
			opacity *= 1.54
		elif puff.blast:
			opacity *= smoothstep(0.0, 0.21, puff.age) * (0.37 if low_effects else 0.86)
			var clear := 105.0 + speed * 140.0
			opacity *= lerpf(0.21, 1.0, smoothstep(clear * 0.45, clear, center.distance_to(leading)))
		if low_effects:
			_stamp(canvas, _smudge, center, Vector2(size, size * 0.85), puff.angle + t * 0.72,
				Color(puff.color, opacity))
		else:
			_r10_draw_smoke(canvas, puff, center, size, opacity)
	for p in sim.projectiles:
		if not sim.is_visible(p.pos):
			continue
		_draw_flight(canvas, p)
	for flash in flashes:
		if flash.style != "player_contact" and sim.is_visible(flash.pos):
			_draw_flash(canvas, flash)
	for f in fragments:
		if not f.get("settled", false) and sim.is_visible(f.pos):
			_draw_particle(canvas, f)
	# Direct contacts must stay legible over same-frame explosions.
	for flash in flashes:
		if flash.style == "player_contact" and sim.is_visible(flash.pos):
			_draw_flash(canvas, flash)


# Track only visible launches. Older saves have neither a serial nor a launch point.
func _start(p: Dictionary) -> Vector2:
	return _traces.get(p.get("shot_id", 0), p.get("launch", p.pos - Vector2.from_angle(p.angle) * 64.0))


func _flight_length(p: Dictionary) -> float:
	var span := clampf(float(p.get("speed", 660.0)) * 0.054, 24.0, 51.0)
	return clampf(Vector2.from_angle(p.angle).dot(p.pos - _start(p)), 0.0, span)


func _draw_flight(canvas: Node2D, p: Dictionary) -> void:
	Ordnance.flight(self, canvas, p, _start(p), _flight_length(p))


func _r10_draw_smoke(canvas: Node2D, puff: Dictionary, center: Vector2, size: float, opacity: float) -> void:
	if _r10_atlas.is_empty():
		return
	var t := clampf(float(puff.age) / maxf(float(puff.life), 0.0001), 0.0, 0.99999)
	var frame := mini(R10Atlas.FRAMES - 1, int(t * R10Atlas.FRAMES))
	var row := R10Atlas.smoke_row(String(puff.get("r10_kind", "soot")))
	var extent := Vector2(size * 1.04, size * 0.94)
	canvas.draw_set_transform(center, float(puff.angle) + t * 0.72)
	canvas.draw_texture_rect_region(_r10_atlas["texture"], Rect2(-extent * 0.5, extent),
		R10Atlas.source_rect(row, frame), Color(puff.color, clampf(opacity, 0.0, 1.0)))
	canvas.draw_set_transform(Vector2.ZERO)
	_r10_last_smoke_draws += 1


func _draw_r10_fire(canvas: Node2D) -> void:
	_r10_last_fire_draws = 0
	if low_effects or not _allows("lights") or not is_visible_in_tree() or _r10_host_blocked():
		return
	if _sim == null or _r10_atlas.is_empty():
		return
	# Same ordering as the R09 pass: direct player contacts draw last on top.
	for contact_pass in 2:
		for f in flashes:
			if (String(f.get("style", "")) == "player_contact") != (contact_pass == 1):
				continue
			if not _sim.is_visible(f.pos):
				continue
			if Ordnance.r10_core(self, canvas, f):
				_r10_last_fire_draws += 1


func _draw_flash(canvas: Node2D, f: Dictionary) -> void:
	if f.kind != "splash":
		# The legacy burst contains its own glow. Reserve it for F8.
		# With lighting disabled, smoke, fragments and tracers still play.
		if low_effects:
			if f.kind == "shot":
				Ordnance.muzzle(self, canvas, f)
			else:
				Ordnance.burst(self, canvas, f)
		return
	var t := float(f.age) / float(f.life)
	var width := float(f.width)
	var tint := Color(f.color, 1.0 - t)
	var pos: Vector2 = f.pos
	# A tilted crown, broken wavelets, then droplets falling back.
	# Stable per strike, including paused redraws.
	var phase := pos.x*.21+pos.y*.37
	var radius := width*(.08+.56*sqrt(t))
	var foam := Color(.82,.92,.91,tint.a*.72)
	_stamp(canvas,_glare,pos,Vector2(1.,.72)*radius*2.5,0.,Color(.6,.79,.82,tint.a*.5))
	# Interference between a broad receding wake and shorter torn foam.
	for band in (1 if low_effects else 2):
		var points := PackedVector2Array()
		var colors := PackedColorArray()
		var steps := 32 if low_effects else 62
		var fade := tint.a * (.57 if band==0 else .34)
		for j in range(steps+1):
			var a := TAU*j/steps
			var r := radius*(1.0-.31*band+.054*sin(3.*a+phase)+.036*cos(7.*a-phase+band))
			var edge := Vector2(cos(a),.84*sin(a))*r
			var chop := sin(5.*a+phase+band)*.25+cos(11.*a+phase)*.15
			points.append(pos+edge+Vector2(-.12,-.035)*radius*t)
			colors.append(Color(foam,fade*maxf(0.,.43+chop+.2*sin(a))))
		canvas.draw_polyline_colors(points,colors,1.28+band*.65,true)
	if not low_effects:
		_stamp(canvas,_smudge,pos+Vector2.UP*width*.36*sin(t*PI),Vector2(.5,1.)*width*(.65+t*.44),.17,Color(.81,.92,.94,.58*tint.a))
	for i in (5 if low_effects else 19):
		var ray:=Vector2.from_angle(phase+2.4*i)
		var spread:=ray*width*(.37+.26*cos(i+phase))
		var rise:=Vector2.UP*width*(1.16+.86*sin(7.4*i+phase))
		var tip:=pos+spread*t+rise*t*(1.-t)
		var streak:=(spread+rise*(1.-2.*t))*(.095*(1.-t))
		canvas.draw_line(tip-streak,tip,foam,1.+1.3*absf(ray.x),true)
		canvas.draw_circle(tip+streak*.45,1.+.47*ray.y,Color(.94,.97,.96,tint.a),true,-1.,true)


func _draw_particle(canvas: Node2D, f: Dictionary) -> void:
	var t := float(f.age) / float(f.flight)
	var ground: Vector2 = f.pos + f.travel * (1.0 - pow(1.0 - minf(1.0, t), 2.0))
	var height := 4.0 * float(f.height) * t * (1.0 - t)
	if t >= 1.0:
		height = maxf(0.0, sin((t - 1.0) * PI * 2)) * 3.0 if t < 1.5 else 0.0
	var tip := ground + Vector2.UP * height
	if f.kind == "brass" and t < 0.23:
		return # Case is still behind the breech.
	if f.kind == "shrapnel":
		var v: Vector2 = f.travel * (1.-t)
		var gain := pow(maxf(0.,1.-t),2.)
		canvas.draw_line(tip-v*.25,tip,Color(.065,.052,.043,gain*.81),1.7,true)
		canvas.draw_line(tip-v*.105,tip,Color(f.color,gain),.85,true)
		return
	if f.kind == "spark":
		var streak := ((f.travel as Vector2) * (2.0 - 2.0 * t) + Vector2.UP * float(f.height) * 4.0 * (1.0 - 2.0 * t)) * minf(t, 0.052)
		if streak.length_squared() < 0.08:
			return
		canvas.draw_line(tip - streak, tip, Color(f.color, 1.0 - t), 1.45, true)
		canvas.draw_line(tip - streak * 0.24, tip, Color(1, 0.96, 0.76, 1.0 - t), 1.4, true)
		return
	var alpha := minf(1.0, f.life - f.age)
	if f.kind == "brine":
		if t < 1.0:
			var trail := (f.travel as Vector2) * (0.13 * (1.0 - t)) - Vector2(0, 5.0 * (1.0 - 2.0 * t))
			canvas.draw_line(tip, tip - trail, Color(0.57, 0.77, 0.75, 0.72 * (1.0 - 0.5 * t)), 2.0, true)
		canvas.draw_circle(tip, 2.1, Color(f.color, alpha * 0.92))
		canvas.draw_circle(tip - Vector2(0.6, 0.9), 0.9, Color(0.95, 0.99, 0.96, alpha * 0.8))
		return
	if f.kind == "grit":
		if t < 1.0:
			canvas.draw_line(tip, tip - Vector2(0, 3.0 * (1.0 - t)), Color(f.color, alpha * 0.5), 1.2, true)
		canvas.draw_circle(tip, 1.8, Color(f.color, alpha * 0.9))
		return
	if f.kind == "mud":
		if low_effects:
			return
		if t < 1.0:
			var trail := (f.travel as Vector2) * (0.16 * (1.0 - t)) - Vector2(0, 4.0 * (1.0 - 2.0*t))
			canvas.draw_line(tip, tip - trail, Color("#5e4a36c7"), 2.5, true)
		canvas.draw_circle(tip, 1.9, Color(f.color, alpha))
		canvas.draw_circle(tip - Vector2(0.5, 1.0), 1.1, Color(0.68, 0.64, 0.55, 0.78 * alpha))
		return
	var axis := Vector2.from_angle(f.turn * minf(1.5, t)) * (3.4 * float(f.get("scale", 1.0)))
	canvas.draw_line(ground - axis, ground + axis, Color(0.06, 0.06, 0.07, 0.61 * alpha), 3.4, true)
	if f.kind == "scrap":
		var side := axis.orthogonal() * (0.35 + absf(f.turn) * 0.043)
		# Tiny triangles lose precision far down the expanded map. Triangulate at the local origin.
		canvas.draw_set_transform(tip)
		var chunk := PackedVector2Array([-axis, side, axis * 1.5, -side * 0.5])
		canvas.draw_colored_polygon(chunk, Color(0.16, 0.14, 0.12, alpha))
		canvas.draw_line(chunk[1], chunk[2], Color(0.58, 0.46, 0.36, alpha), 1.0, true)
		canvas.draw_set_transform(Vector2.ZERO)
		return
	canvas.draw_line(tip - axis, tip + axis, Color(0.10, 0.08, 0.05, alpha), 3.4, true)
	canvas.draw_line(tip - axis, tip + axis, Color(f.color, alpha), 1.8, true)
	canvas.draw_line(tip, tip + axis * 0.6, Color(1.0, 0.91, 0.63, 0.8 * alpha), 1.0, true)
