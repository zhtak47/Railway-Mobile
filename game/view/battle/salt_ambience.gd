extends Node

# Two short seamless ambient layers. They live with the salt field only.
static var bank: Array[AudioStreamWAV] = []
var beds: Array[AudioStreamPlayer] = []
var last_span := -1


static func _loop(pump: bool) -> AudioStreamWAV:
	var clip := AudioStreamWAV.new()
	clip.mix_rate = 11025
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	var n := clip.mix_rate*3
	var bytes := PackedByteArray()
	bytes.resize(n*2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1174
	var swell := 0.
	var bass := 0.
	for i in n:
		var t := float(i)/clip.mix_rate
		var envelope := .78+.17*sin(TAU*t/3.)+.05*sin(TAU*t)
		var wave: float
		if pump:
			var pulse := .72+.25*cos(TAU*t*1.333333)+.03*sin(TAU*t*8.)
			wave = (.39*sin(TAU*t*78.)+.22*sin(TAU*t*156.)+.09*cos(TAU*t*203.))*pulse
		else:
			swell = lerpf(swell,rng.randf_range(-1.,1.),.21)
			bass = lerpf(bass,swell,.05)
			wave = (swell-bass)*1.17
		envelope *= smoothstep(0.,.046,minf(t,3.-t))
		bytes.encode_s16(i*2,clampi(roundi(21000.*wave*envelope),-32767,32767))
	clip.loop_mode = AudioStreamWAV.LOOP_FORWARD
	clip.loop_end = n
	clip.data = bytes
	return clip


func _ready() -> void:
	if bank.is_empty(): bank.assign([_loop(false),_loop(true)])
	for clip in bank:
		var bed := AudioStreamPlayer.new()
		if AudioServer.get_bus_index(&"RailVehicle") >= 0:
			bed.bus = &"RailVehicle"
		bed.stream = clip
		bed.volume_db = -60.
		add_child(bed)
		beds.append(bed)


func _bed(bed: AudioStreamPlayer, gain: float, pitch: float) -> void:
	if gain<.001:
		if bed.playing: bed.stop()
		return
	bed.pitch_scale = pitch
	bed.volume_db = linear_to_db(gain)
	if not bed.playing: bed.play()


func update(s,surface,weather: Vector4,sound,active: bool) -> void:
	if not active:
		for bed in beds:
			if bed.playing: bed.stop()
		last_span = -1
		return
	var loco: Dictionary = s.player.find_loco()
	var p: Vector2 = loco.pos
	var zone: Color = surface.exposure_at(p)
	var works := maxf(1.-smoothstep(300.,2100.,p.distance_to(s.graph.nodes.E.pos)),1.-smoothstep(300.,1950.,p.distance_to(s.graph.nodes.U.pos)))
	var air := zone.r*.11+zone.g*.07+zone.b*.095+zone.a*.075+weather.x*.09
	# Keep the shunting signals audible throughout both sidings and the headshunt.
	var yard := 1.0 if String(loco.edge_id).contains("yard") else 1.0-smoothstep(1550.,2380.,p.distance_to(s.graph.nodes.F.pos))
	air *= 1.0-.65*yard
	works *= 1.0-yard
	var wind: Vector2 = surface.wind
	_bed(beds[0],air,.54+wind.x*.009+weather.x*.58-zone.r*.20)
	_bed(beds[1],works*(.042 if absf(s.player.speed_kmh)<15 else .104),.92)
	var span := floori(loco.raw_s/144.) if surface.response(p)=="deck" else -1
	if last_span>=0 and span>=0 and span!=last_span and absf(s.player.speed_kmh)>2.:
		sound.play_rail_joint("deck_hit",.67 if span%2 else .75,-12.)
	last_span = span
