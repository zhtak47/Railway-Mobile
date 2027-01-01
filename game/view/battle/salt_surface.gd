extends RefCounted

# The survey's blue height channel has no man-made pans. Rasterize the source
# basin geometry on the same grid, keeping the exact causeways between cells.
const Kind := preload("res://view/battle/surface_kind.gd")
const HABITAT := preload("res://assets/salt/biomes.png")
const PITCH := 31.5
const MAP := Vector2(63000,30240)
const BIN := 240.0
enum { GROUND, APRON, LEVEE, CRYSTAL, BRINE, SEA, SHORE }
# Basin sheet units. Origin, extent, columns, rows, rotation and crystallizer.
const PANS := [
	[879,23,85,78,3,3,.064,false],
	[868,107,30,31,1,2,.064,false],
	[1024,20,108,34,3,2,.03,true],
	[980,161,131,31,4,2,-.018,false],
	[969,253,41,82,2,3,-.18,true],
	[1023,234,100,89,4,3,-.04,false],
	[880,280,51,113,2,4,-.146,false],
	[909,398,49,53,2,2,-.06,false],
	[1172,255,75,136,3,4,.152,true],
	[974,445,174,43,6,2,-.036,true],
]
# Existing painted industrial pads in 工业.js, before buildings are placed.
const PADS := [
	[24,285,80,37],[130,316,33,22],[191,330,68,32],[106,-86,79,29],[101,-37,60,24],
	[126,113,36,23],[153,185,54,32],[286,7,38,46],[381,39,36,34],[448,44,23,34],[464,39,113,40],
	[466,104,111,21],[474,264,104,36],[465,322,116,19],[479,159,34,27],
	[670,-96,58,27],[535,390,72,34],[530,497,64,29],[741,475,34,22],[768,520,34,17],
	[768,174,97,42],[750,242,104,21],[991,398,117,34],[1027,354,60,25],
	[1241,175,101,31],[1283,293,111,56],[1267,379,35,39],[1428,77,40,23],
	[1135,-72,40,44],[1133,6,39,27],[1301,48,37,28]
]
var pad_edges: Image
var habitats: Image
var pans: Image
var decks := {}
var bridge := []
var world
var wind := Vector2(28,-7)
static var exposure: Image


func _init(sim) -> void:
	world = sim
	habitats = HABITAT.get_image()
	if habitats.is_compressed(): habitats.decompress()
	pans = Image.create(habitats.get_width(),habitats.get_height(),false,Image.FORMAT_L8)
	for basin in PANS:
		_paint_basin(basin)
	pad_edges = Image.create(1000,480,false,Image.FORMAT_L8)
	for spec in PADS:
		var rect := Rect2(Vector2(spec[0],spec[1]+130)*42,Vector2(spec[2],spec[3])*42)
		apron(rect)
		# Blend the painted edge into rubble, leaving the center intact.
		var box := Rect2i((rect.position/63).round(),(rect.size/63).round())
		for j in range(4,-1,-1):
			var ring := box.grow(j)
			var weight := Color8(255-j*56,0,0)
			for side in [ring.position, ring.end-Vector2i.ONE]:
				pad_edges.fill_rect(Rect2i(ring.position.x,side.y,ring.size.x,1),weight)
				pad_edges.fill_rect(Rect2i(side.x,ring.position.y,1,ring.size.y),weight)
	if world != null: _span_rails()
	if not exposure: _districts()


func _paint_basin(spec: Array) -> void:
	var origin := Vector2(spec[0],spec[1]+130)
	var extent := Vector2(spec[2],spec[3])
	var tile := extent / Vector2(spec[4],spec[5])
	var a: float = spec[6]
	var shift := Vector2.from_angle(a)
	var normal := Vector2(-shift.y,shift.x)
	var area := Rect2(origin,Vector2.ZERO)
	for corner in [Vector2(extent.x,0),Vector2(0,extent.y),extent]:
		area = area.expand(origin+corner.rotated(a))
	area = area.grow(2.3)
	var cell := Rect2(Vector2(1.3,1.38),tile-Vector2(2.8,2.8))
	var rim := Rect2(-2,-2,extent.x+3.7,extent.y+3.6)
	var fill := Color8(CRYSTAL if spec[7] else BRINE,0,0)
	for y in range(floori(area.position.y/.75),ceili(area.end.y/.75)):
		for x in range(floori(area.position.x/.75),ceili(area.end.x/.75)):
			var delta := (Vector2(x,y)+Vector2(.5,.5))*.75-origin
			var local := Vector2(delta.dot(shift),delta.dot(normal))
			if not rim.has_point(local): continue
			var pool := local.clamp(Vector2.ZERO,extent)==local and cell.has_point(local.posmodv(tile))
			pans.set_pixel(x,y,fill if pool else Color8(LEVEE,0,0))


func apron(area: Rect2) -> void:
	var pixels := Rect2i((area.position/PITCH).round(),(area.size/PITCH).round())
	# Pads may meet levees. Do not turn a pond into paved ground.
	for y in range(pixels.position.y,pixels.end.y):
		for x in range(pixels.position.x,pixels.end.x):
			if pans.get_pixel(x,y).r8==GROUND and habitats.get_pixel(x,y).b8<=128:
				pans.set_pixel(x,y,Color8(APRON,0,0))


func kind(p: Vector2) -> int:
	var q := Vector2i(p/PITCH)
	if not Rect2i(Vector2i.ZERO,pans.get_size()).has_point(q): return GROUND
	var cell := pans.get_pixelv(q).r8
	if cell!=GROUND: return cell
	var shore := habitats.get_pixelv(q).b8
	if shore>128: return SEA
	return SHORE if shore>105 else GROUND


func _span_rails() -> void:
	# Each joint is a single shared record for both the drawn steel and impacts.
	for id in ["N-M","M-05","b-T","s-m","G-m","05-05!","11-11!"]:
		if not world.graph.edges.has(id): continue
		var sections := ceili(world.graph.edges[id].length/36.0)
		var spans := {}
		for i in sections:
			var near_m: bool = (sections-1-i if id=="N-M" else i)<32 and id in ["M-05","N-M"]
			var sample: Dictionary = world.graph.sample_raw_edge(id,i*36.0+18.0)
			if near_m or kind(sample.pos) in [SEA,BRINE]:
				for j in range(maxi(0,i-3),mini(sections,i+4)):
					spans[j] = true
		for j: int in spans:
			var f: Dictionary = world.graph.sample_raw_edge(id,j*36.0+18.0)
			var piece := [f.pos,f.angle,j%32,id,j*36.0+18.0]
			bridge.append(piece)
			var lo := Vector2i(((f.pos-Vector2(82,82))/BIN).floor())
			var hi := Vector2i(((f.pos+Vector2(82,82))/BIN).floor())
			for y in range(lo.y,hi.y+1):
				for x in range(lo.x,hi.x+1):
					var key := Vector2i(x,y)
					if not decks.has(key): decks[key] = []
					decks[key].append(piece)


func _on_bridge(p: Vector2) -> bool:
	for piece in decks.get(Vector2i((p/BIN).floor()),[]):
		if piece[3].ends_with("!"):
			var dispatch = world.get("dispatch")
			if dispatch == null or not dispatch.seen.has(piece[3]): continue
		# local.x runs along the rail (21 units of each 36-unit span);
		# local.y is the girder: 67 for the port spans drawn by BridgeSpan.
		var local := (p-Vector2(piece[0])).rotated(-piece[1]).abs()
		if local.x<=21 and local.y<=67:
			return true
	return false


# R07 fine classification. Brine and sea share the legacy "water" bucket;
# crystallizers and salt-bleached ground are dry salt, tidal / damp banks are
# wet salt. Industrial aprons and causeway earth stay in the soil bucket.
func surface_kind(p: Vector2) -> String:
	if _on_bridge(p): return Kind.DECK
	var ground_kind := kind(p)
	match ground_kind:
		BRINE, SEA:
			return Kind.WATER
		CRYSTAL:
			return Kind.DRY_SALT
		SHORE:
			return Kind.WET_SALT
		GROUND:
			# Match the salt-grain shader: the survey's exposed-salt district
			# bleaches the ground only where zone.b is strong.
			return Kind.DRY_SALT if exposure_at(p).b >= 0.35 else Kind.SOIL
	return Kind.SOIL


# Compatibility response used by sound and the pre-R07 surface regression.
func response(p: Vector2) -> String:
	return Kind.legacy(surface_kind(p))


# A slow, line-independent weather clock. The integral keeps gusts in phase
# after seeking a checkpoint, even at double speed.
static func conditions(t: float) -> Vector4:
	var cloud := .5+.25*sin(.018*t+1.6)+.25*sin(.039*t-.7)
	var rain := .63*smoothstep(.74,.97,cloud)
	var fog := .53*smoothstep(.14,.91,.5+.5*sin(.025*t-2.65))
	var dust := .65*smoothstep(.29,.96,.5+.5*sin(.036*t-1.76))
	return Vector4(rain,fog,dust,cloud)


static func drift(t: float) -> Vector2:
	return Vector2(28*t-320*cos(.025*t)+320,-7*t-150*cos(.02*t)+150)


static func _patch(p: Vector2, center: Vector2, radius: Vector2) -> float:
	return 1.0-smoothstep(.28,1.0,((p-center)/radius).length_squared())


# R = marine shower, G = moist air, B = exposed salt works, A = rock.
# A coarse map is interpolated by both view and audio. It contains no track data.
static func _districts() -> void:
	exposure = Image.create(250,120,false,Image.FORMAT_RGBA8)
	for y in 120:
		for x in 250:
			var p := (Vector2(x,y)+Vector2(.5,.5))*252.
			var port := _patch(p,Vector2(5500,20200),Vector2(12400,7200))
			var river := _patch(p,Vector2(26700,13900),Vector2(3800,6700))
			var lake := _patch(p,Vector2(25000,25600),Vector2(13100,6300))
			var shore := maxf(river,maxf(lake*.8,port*.3))
			var salt := _patch(p,Vector2(43700,15300),Vector2(10700,11100))
			var shelter := _patch(p,Vector2(44200,8460),Vector2(6800,2200))
			shelter = maxf(shelter,_patch(p,Vector2(48000,22700),Vector2(8500,2900)))
			var rock := maxf(_patch(p,Vector2(7400,3850),Vector2(11500,9000)),_patch(p,Vector2(61500,9900),Vector2(7800,12600)))
			exposure.set_pixel(x,y,Color(port,shore,salt*(1.0-shelter),rock))


static func exposure_at(p: Vector2) -> Color:
	var pixel := (p/252.-Vector2(.5,.5)).clamp(Vector2.ZERO,Vector2(248.99,118.99))
	var x := int(pixel.x)
	var y := int(pixel.y)
	var a := exposure.get_pixel(x,y).lerp(exposure.get_pixel(x+1,y),pixel.x-x)
	var b := exposure.get_pixel(x,y+1).lerp(exposure.get_pixel(x+1,y+1),pixel.x-x)
	return a.lerp(b,pixel.y-y)


func weather_at(p: Vector2, t: float) -> Vector4:
	var zone := exposure_at(p)
	var state := conditions(t)
	var land := kind(p)
	var wet := land in [SEA,SHORE,BRINE]
	var fog := zone.g*state.y*(1.0 if wet else .42)
	var dust := zone.b*state.z if land in [GROUND,LEVEE] else 0.0
	return Vector4(zone.r*state.x,fog,dust,state.w)
