extends RefCounted
## Version 1 is saved as a small recipe. Sampling uses map coordinates and a
## local seed only. Zoom, frame times and the player's RNG cannot change it.
const NAMES := {"valley":"安川平原","ridge":"山岭峡谷","coast":"盐滩海岸","basin":"湖盆湿地"}
const CONTROLS := {"water":"水域","relief":"山势","forest":"林木","scale":"地貌尺度"}
const VALUES := {"valley":[32,35,54,52], "ridge":[27,92,62,40], "coast":[55,53,13,62], "basin":[44,22,68,47]}
const WATER_MAX := {"valley":0.28,"ridge":0.24,"coast":0.57,"basin":0.49}

static func defaults(preset: String) -> Dictionary:
	var v: Array = VALUES[preset]
	return {"version":1,"preset":preset,"seed":38027,"water":v[0],"relief":v[1],"forest":v[2],"scale":v[3]}

static func valid(config: Variant) -> bool:
	if not config is Dictionary or not config.get("preset") is String or not NAMES.has(config.preset):
		return false
	if config.size()!=7+int(config.has("auto_crossings")) or not config.get("auto_crossings",true) is bool:
		return false
	for key in ["version","seed","water","relief","forest","scale"]:
		var n: Variant = config.get(key)
		if not (n is int or n is float) or not is_finite(n) or n!=floorf(n) or n<0 or n>(999999999 if key=="seed" else 100):
			return false
	return config.version==1

static func _noise(id: int, freq: float, octaves: int) -> FastNoiseLite:
	var field := FastNoiseLite.new()
	field.seed = id
	field.frequency = freq
	field.fractal_octaves = octaves
	field.fractal_gain = 0.5
	field.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	return field

# The river has a continuous bed, even on a map with little relief. A
# tributary runs into it from the far bank. Changing water floods the same
# valley instead of rerolling the neighbouring hills.
static func bake(config: Dictionary, extent: Vector2) -> Dictionary:
	var unit := maxf(extent.length()/810.0,maxf(extent.x,extent.y)/960.0)
	var width := maxi(8,roundi(extent.x/unit))
	var height := maxi(8,roundi(extent.y/unit))
	var count := width*height
	var id := int(config.seed)
	var rugged := float(config.relief)*0.01
	var canopy := float(config.forest)*0.01
	var coast: bool = config.preset=="coast"
	var lake: bool = config.preset=="basin"
	var alpine: bool = config.preset=="ridge"
	var length := maxf(56.0,minf(width,height)) * (0.16 + 0.0068*float(config.scale))
	var broad := _noise(id,1.0/length,5)
	var ridge := _noise(id+137,1.42/length,4)
	var fine := _noise(id+319,4.2/length,3)
	var moisture := _noise(id+277,2.36/length,4)
	var phase := float((id*353+650)%919) * (TAU/919)
	var heights := PackedFloat32Array()
	var foliage := PackedFloat32Array()
	var detail := PackedFloat32Array()
	heights.resize(count)
	foliage.resize(count)
	detail.resize(count)
	var river := not lake and not coast
	var along_x := width>=height
	var span := float(maxi(width,height))
	var run := float(mini(width,height))
	var winding := 0.135 if alpine else 0.195
	var softness := 0.4+float(config.scale)*0.012
	for y in height:
		for x in width:
			var i := y*width+x
			var u := (x if along_x else y)/span
			var v := (y if along_x else x)/run
			var a := broad.get_noise_2d(x,y)
			var b := ridge.get_noise_2d(x,y)
			var grit := fine.get_noise_2d(x,y)
			var high := 1.0-absf(b)
			var h := a*0.67 + grit*0.048
			if river:
				var bend := 0.50 + winding*sin(phase+v*5.6/softness) + 0.047*sin(v*14.1/softness-phase)
				var delta := u-bend+0.058*a+0.014*grit
				var dist := absf(delta)
				var fork := absf(delta-(v-0.49)*0.7+0.027*b)
				if v>0.49:dist=minf(dist,fork*2.2)
				var side := smoothstep(0.016,0.33,dist)
				h = 0.44*side+a*(0.18+0.32*side) - 0.67*exp(-dist*26.0) + grit*0.035
				if alpine:
					h += 0.29*side+0.12*b
			elif coast:
				h += (0.68-v)*1.62 + 0.23*sin(u*8.1+phase) + b*0.19
			else:
				h += 0.28*b + 0.48*absf(v-0.55) + 0.15*absf(u-0.5)
			var mountain := smoothstep(-0.08,0.64,h)
			heights[i] = h+mountain*rugged*(high*high*0.49+0.16*grit-0.15)
			foliage[i] = moisture.get_noise_2d(x,y)
			detail[i] = grit
	# Quantile rather than an absolute cutoff keeps water coverage stable
	# across seeds. The shoreline and the gameplay mask use the same datum.
	var sorted := heights.duplicate()
	sorted.sort()
	var fraction := float(config.water)*0.01*float(WATER_MAX[config.preset])
	var level := sorted[int(fraction*count)] if fraction>0 else sorted[0]-0.07
	var peak := maxf(0.12,sorted[int(0.98*count)]-level)
	var grass := Color("96a867") if not lake else Color("8ca861")
	var top := Color("b7ac83") if alpine else Color("c6b177")
	var woods := Color("254d3c") if not alpine else Color("27473b")
	var cliff := Color("897b6e")
	var beach := Color("cec69e")
	var shelf := Color("4c9595")
	var channel := Color("1c465a")
	if coast:
		grass = Color("d5b07b")
		top = Color("be8459")
		woods = Color("626944")
		cliff = Color("9c6550")
		beach = Color("efe0bb")
		shelf = Color("50a4a0")
		channel = Color("194c67")
	var wet_count := 0
	var rgb := Image.create(width,height,false,Image.FORMAT_RGBA8)
	var mask := Image.create(width,height,false,Image.FORMAT_RGB8)
	for y in height:
		var lo := maxi(y-1,0)*width
		var hi := mini(y+1,height-1)*width
		for x in width:
			var i := y*width+x
			var z := heights[i]-level
			var grit := detail[i]
			var wet := foliage[i]
			var color: Color
			if z<0:
				wet_count += 1
				color = shelf.lerp(channel,smoothstep(0.0,0.36,-z))
				color = color.lerp(Color("b5d4be"),0.43*(1.0-smoothstep(0.0,0.042,-z)))
				var ripple := fine.get_noise_2d(x*0.85,y*9.0)
				color *= 1.0+0.063*grit+0.031*wet+0.09*ripple
				color.a = 1.0
				mask.set_pixel(x,y,Color(0,0,1))
			else:
				var dzx := heights[i+int(x<width-1)]-heights[i-int(x>0)]
				var dzy := heights[hi+x]-heights[lo+x]
				var slope := (absf(dzx)+absf(dzy))*length*0.032
				var alt := clampf(z/peak,0,1.22)
				var stone := smoothstep(0.47,1.04,alt*0.83+slope*0.55+0.18*grit)*rugged
				var shore := smoothstep(0.0,0.085 if coast else 0.06,z)
				var trees := smoothstep(0.52-1.32*canopy,0.94-1.32*canopy,wet-0.18*grit+0.11-0.23*alt)
				trees *= (1.0-stone)*shore*minf(canopy*6.0,1.0)
				color = grass.lerp(top,clampf(0.43*alt+0.32*grit-0.33*wet,0,1))
				color = color.lerp(woods,trees*0.91)
				color = color.lerp(cliff,stone)
				if alpine:color=color.lerp(Color("ded8c3"),smoothstep(0.95,1.22,alt)*stone)
				color = beach.lerp(color,shore)
				var light := clampf((dzx+dzy)*length*0.041,-0.43,0.4)
				color *= 1.0 + (0.25+0.94*rugged)*light + 0.096*grit
				color.a = 0.84
				mask.set_pixel(x,y,Color(trees,stone*shore*0.36,0))
			# Blend through damp sand at the waterline while retaining the
			# exact binary mask for the bridge survey and the forest pass.
			if absf(z)<0.032 and fraction>0:
				var edge:=smoothstep(-0.032,0.032,z)
				var wash:=shelf.lerp(Color("b5d4be"),0.28).lerp(beach,edge)
				wash.a=lerpf(1.0,0.84,edge)
				color=color.lerp(wash,1.0-smoothstep(0,0.032,absf(z)))
			rgb.set_pixel(x,y,color)
	return {"image":rgb,"mask":mask,"wet":wet_count}

# Protect wide yards and very long approaches on regional maps. Keep the
# underlying seed field immutable so that moving a yard restores the old bay.
static func _bank(field: Image, xy: Vector2, radius: float) -> void:
	for y in range(maxi(0,floori(xy.y-radius)),mini(field.get_height(),ceili(xy.y+radius))):
		for x in range(maxi(0,floori(xy.x-radius)),mini(field.get_width(),ceili(xy.x+radius))):
			var weight := 1.0-xy.distance_to(Vector2(x,y)+Vector2(0.5,0.5))/radius
			if weight>field.get_pixel(x,y).r:
				field.set_pixel(x,y,Color(weight,0,0))

static func settle(data: Dictionary, config: Dictionary, extent: Vector2, graph: SimTrackGraph) -> Dictionary:
	if minf(extent.x,extent.y)<8000 or config.water==0 or graph.nodes.is_empty():return data
	var source: Image = data.mask
	var scale := Vector2(source.get_size())/extent
	var corner := source.get_size()-Vector2i.ONE
	var cell := maxf(160.0,extent.length()/184.0)
	var field := Image.create(ceili(extent.x/cell),ceili(extent.y/cell),false,Image.FORMAT_L8)
	var grid := Vector2(field.get_size())/extent
	var reach := minf(3300.0,minf(extent.x,extent.y)*0.12)
	var any_water := false
	for node: Dictionary in graph.nodes.values():
		if source.get_pixelv(Vector2i(node.pos*scale).clamp(Vector2i.ZERO,corner)).b>0.5:
			_bank(field,node.pos*grid,reach/cell)
			any_water = true
	for edge: Dictionary in graph.edges.values():
		var path: PackedVector2Array = edge.pts
		var start := -1
		for i in path.size():
			var wet := source.get_pixelv(Vector2i(path[i]*scale).clamp(Vector2i.ZERO,corner)).b>0.5
			if wet and start<0:start=i
			if start>=0 and (not wet or i==path.size()-1):
				if edge.cum[i]-edge.cum[start]>3900.0:
					var next: float = edge.cum[start]+840.0
					for j in range(start,i):
						if edge.cum[j]>=next and edge.cum[i]-edge.cum[j]>790.0:
							_bank(field,path[j]*grid,reach*0.73/cell)
							any_water = true
							next+=1300.0
				start=-1
	if not any_water:return data
	var mask := source.duplicate() as Image
	var pixels := data.image.duplicate() as Image
	var wet_count := int(data.wet)
	var rough := _noise(int(config.seed)+881,0.00068,3)
	var dry: bool = config.preset=="coast"
	var beach := Color("eddcb5") if dry else Color("cfc9a0")
	var low := Color("dbb881") if dry else Color("98aa69")
	var high := Color("bf865c") if dry else Color("657744")
	field.resize(source.get_width(),source.get_height(),Image.INTERPOLATE_BILINEAR)
	for y in source.get_height():
		for x in source.get_width():
			var weight := field.get_pixel(x,y).r
			if weight<0.12 or source.get_pixel(x,y).b<0.5:continue
			var f := rough.get_noise_2d(x/scale.x,y/scale.y)
			var value := weight+0.31*f
			if value<0.27:continue
			var base := pixels.get_pixel(x,y)
			var land := low.lerp(high,clampf(0.52+f,0,1))
			land.a = 0.84
			land = beach.lerp(land,smoothstep(0.44,0.59,value))
			pixels.set_pixel(x,y,base.lerp(land,smoothstep(0.27,0.46,value)))
			if value>=0.42:
				wet_count -= 1
				mask.set_pixel(x,y,Color(smoothstep(0.5,0.82,value)*config.forest*0.009,0,0))
	return {"image":pixels,"mask":mask,"wet":wet_count}
