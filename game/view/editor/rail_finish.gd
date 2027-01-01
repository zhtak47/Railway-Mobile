extends RefCounted
## Baked in world units, once per game. The three ribbons have independent
## draw order so a second branch cannot bury its neighbour's rail heads.
const PERIOD := 672
const BED := 132
const SLEEPER := 48
const GRAVEL := preload("res://assets/terrain/ground_ballast.png")
static var shoulder: Texture2D
static var endcap: Texture2D
static var sleepers: Texture2D
static var steel: Texture2D

static func texture(image: Image) -> Texture2D:
	image.fix_alpha_edges()
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

static func prepare() -> void:
	if shoulder:return
	var rng:=RandomNumberGenerator.new()
	rng.seed=81664
	var gravel:=GRAVEL.get_image()
	var bed:=Image.create(PERIOD,BED,false,Image.FORMAT_RGBA8)
	var rough:=FastNoiseLite.new()
	rough.seed=986
	rough.frequency=0.052
	var sand:=Color("99866e")
	var soil:=Color("746b5e")
	var core:=Color("514f4a")
	for x in PERIOD:
		var loop:=Vector2.from_angle(TAU*x/PERIOD)*(PERIOD/TAU)
		var north:=rough.get_noise_2dv(loop)
		var south:=rough.get_noise_2dv(-loop)
		for y in BED:
			var offset:=y-BED*0.5+0.5
			var grit:=gravel.get_pixel(x%gravel.get_width(),y).r
			var drift:=north if offset<0 else south
			var chip:=rng.randf()-0.5
			var d:=absf(offset)+drift*7.0+chip*3.1
			var col:=core.lerp(soil,smoothstep(13,23,d))
			col=col.lerp(sand,smoothstep(24,43,d))
			var light:=0.59+grit*1.72+chip*0.29
			light*=1.0+(-0.235 if offset>0.0 else 0.085)*smoothstep(17,25,d)
			col*=light
			col.a = (1.0-0.62*smoothstep(19,33,d))*(1.0-smoothstep(26,53,d+chip*6.0))
			bed.set_pixel(x,y,col)
	# Angular pieces of loose stone, with smaller fragments at the toe.
	for j in 4380:
		var x:=rng.randi_range(0,PERIOD-1)
		var y:=roundi(66+rng.randf_range(-1.0,1.0)*rng.randf_range(25,56))
		var d:=absf(y-66)
		var c:=Color("848076").lerp(Color("4a4642"),rng.randf())
		c*=rng.randf_range(0.69,1.42)
		c.a=1.0-smoothstep(25,50,d)
		var xx:=(x+1)%PERIOD
		bed.set_pixel(x,y,bed.get_pixel(x,y).lerp(c,c.a*0.82))
		if j%3==0:
			var shade:=Color("231e1b")
			bed.set_pixel(xx,y+1,bed.get_pixel(xx,y+1).lerp(shade,c.a*0.55))
			bed.set_pixel(xx,y,bed.get_pixel(xx,y).lerp(c.lightened(0.13),c.a*0.79))
	var cap:=bed.get_region(Rect2i(4,6,120,120))
	for y in 120:
		for x in 120:
			var col:=cap.get_pixel(x,y)
			var r:=Vector2(x-60,y-60).length()+rng.randf_range(-6,6)
			col.a*=1.0-smoothstep(21.0,52.0,r)
			cap.set_pixel(x,y,col)
	endcap=texture(cap)
	shoulder=texture(bed)
	var wood:=Image.create(PERIOD*2,SLEEPER*2,false,Image.FORMAT_RGBA8)
	var rails:=Image.create(PERIOD*2,SLEEPER*2,false,Image.FORMAT_RGBA8)
	for plank in PERIOD/12:
		var pitch:=rng.randf_range(-0.75,0.75)
		var w:=rng.randf_range(4.2,5.2)
		var len:=rng.randf_range(16.2,17.9)
		var timber:=Color("534236").lerp(Color("8d7156"),rng.randf())
		for j in 24:
			var x:=plank*24+j
			var t:=j*0.5-5.75+pitch
			var grain:=rng.randf_range(0.78,1.14)
			for i in 88:
				var y:=(i-43.5)*0.5
				var dy:=absf(y)
				var rail:=absf(dy-9.0)
				var col:=Color(0,0,0,0)
				var shade:=(1.0-smoothstep(2.1,4.9,absf(t-1.2)))*(1.0-smoothstep(len,len+3.1,absf(y-1.4)))
				if shade>0.0:col=Color(0.07,0.058,0.045,shade*0.71)
				if absf(t)<w*0.5 and dy<len+rng.randf_range(-0.42,0.42):
					col=timber*grain*rng.randf_range(0.84,1.13)
					if t>w*0.5-0.95 or dy>len-0.92:col*=0.57
					elif t<0.87-w*0.5:col=col.lightened(0.21)
					col.a=1.0
				if absf(t)<2.16 and rail<4.5:
					col=Color("342f2c") if t>1.4 else Color("584c42")
					if absf(t)<1.05 and absf(rail-3.3)<0.85:
						col=Color("ac9980") if t<0 else Color("302925")
				wood.set_pixel(x,i+4,col)
				var metal:=Color(0,0,0,0)
				var side:=absf(absf(y-1.22)-9.0)
				if side<3.65:metal=Color(0.08,0.066,0.053,0.64*(1.0-smoothstep(1.6,3.65,side)))
				if rail<2.22:
					metal=Color("362b24")
					if rail<1.62:metal=Color("84644d")
					var crown:=absf(absf(y+0.35)-9.0)
					if crown<0.94:metal=Color("b8b0a0")
					if absf(absf(y+0.88)-9.0)<0.31:metal=Color("eee6cb")
					metal*=0.93+0.052*sin(0.065*x)+rng.randf_range(-0.05,0.05)
					if x%336 in [15,16]:metal*=0.53
					metal.a=1.0
				rails.set_pixel(x,i+4,metal)
	sleepers=texture(wood)
	steel=texture(rails)
