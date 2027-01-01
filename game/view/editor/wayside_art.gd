extends RefCounted

const IRON := Color("242621")
const RUST := Color("73583b")
const SHADOW := Color("17171389")
const PALE := Color("e0d5b8")
const RED := Color("a23d2c")
const LENSES := {"red":Color("ff4730"),"amber":Color("ffba34"),"green":Color("4bef95")}
static var _halos := {}

# One reusable radial stamp per lens colour, with the core in the same pass.
static func _halo(c: CanvasItem, p: Vector2, ink: Color, r: float, strength: float) -> void:
	if not _halos.has(ink):
		var ramp:=Gradient.new()
		ramp.colors=PackedColorArray([ink.lightened(0.96),ink.lightened(0.78),Color(ink,0.82),
			Color(ink,0.38),Color(ink,0.10),Color(ink,0.0)])
		ramp.offsets=PackedFloat32Array([0.0,0.09,0.19,0.31,0.57,1.0])
		var tex:=GradientTexture2D.new()
		tex.width=64
		tex.height=64
		tex.fill=GradientTexture2D.FILL_RADIAL
		tex.fill_from=Vector2(0.5,0.5)
		tex.fill_to=Vector2(1,0.5)
		tex.gradient=ramp
		_halos[ink]=tex
	var half:=Vector2.ONE*r*4.5
	c.draw_texture_rect(_halos[ink],Rect2(p-half,half*2),false,Color(Color.WHITE,strength))

# A small cast lip, recessed glass, and the reflection of the sky. Only
# the active lamp lights the metal around its lens.
static func _lamp(c: CanvasItem, p: Vector2, ink: Color, on: bool, r: float, strength: float) -> void:
	c.draw_circle(p,r*1.28,Color("10130f"),true,-1,true)
	c.draw_arc(p,r*1.23,3.2,4.95,6,Color("988768"),1.0,true)
	c.draw_circle(p,r,ink.darkened(0.83) if not on else ink,true,-1,true)
	if on:
		if strength<1.0:
			c.draw_circle(p,r*2.9,Color(ink,0.09*(1.0-strength)))
			c.draw_circle(p,r*1.65,Color(ink,0.19*(1.0-strength)))
		c.draw_circle(p-Vector2.ONE*r*0.14,r*0.53,ink.lightened(0.67),true,-1,true)
		if strength>0.0:_halo(c,p,ink,r,strength)
	else:
		c.draw_circle(p-Vector2.ONE*r*0.34,r*0.23,Color("d1c6ab76"))

static func signal_head(c: CanvasItem, pos: Vector2, heading: Vector2, aspect: String, zoom: float, strength:=0.0, mast:=false) -> void:
	if zoom<0.13:return
	if zoom<0.52:
		var r:=minf(10.0,2.5/zoom)
		c.draw_circle(pos,r*1.45,IRON,true,-1,true)
		c.draw_circle(pos,r,LENSES[aspect],true,-1,true)
		if strength>0.0:_halo(c,pos,LENSES[aspect],r,strength)
		return
	var normal:=heading.orthogonal()
	var foot:=pos-heading*(23.0 if mast else 12.0)
	var half:=normal*17.5
	var cast:=Vector2(9,13) if mast else Vector2(5,7)
	c.draw_line(pos-half+cast,pos+half+cast,SHADOW,18,true)
	c.draw_line(foot+cast,cast+pos,SHADOW,15,true)
	c.draw_line(foot-normal*8,foot+normal*8,IRON,14,true)
	c.draw_line(foot-normal*7,foot+normal*7,Color("89816c"),11,true)
	c.draw_line(foot-heading*4,pos,IRON,7,true)
	c.draw_line(foot-heading*4,pos,Color("ada07f"),3,true)
	if mast:
		# A concrete footing, tapered iron standard and two joining bands.
		var edge := foot-heading*4.
		c.draw_line(edge-normal*7,edge+normal*7,Color("ae9d7e"),2,true)
		for side in [-1,1]:
			c.draw_circle(foot+normal*7.*side,1.4,IRON,true,-1,true)
		c.draw_line(foot+normal*1.7,pos+normal*1.7,Color("68594c"),2,true)
		c.draw_line(foot-normal*1.6,pos-normal*1.6,Color("ded2b6"),1.15,true)
		for span in [5.,11.]:
			var band:Vector2 = foot+heading*span
			c.draw_line(band-normal*3.,band+normal*3.,IRON,2.3,true)
		c.draw_line(pos-half+heading*2.,pos+half+heading*2.,Color("151818"),19,true)
	# A transverse bank of hooded lenses reads from either direction.
	c.draw_line(pos-half,pos+half,IRON,17,true)
	c.draw_line(pos-half+normal,pos+half-normal,Color("797663"),15,true)
	c.draw_line(pos-half+normal*2,pos+half-normal*2,Color("323632"),13,true)
	for i in 3:
		var key: String=["red","amber","green"][i]
		var center:=pos+normal*(i-1)*10.4
		var lip:=center-heading*5.1
		c.draw_line(lip-normal*4.4,lip+normal*4.4,Color("161b18"),3.4,true)
		c.draw_line(lip-normal*4.4-heading,lip+normal*4.4-heading,Color("908976"),1.1,true)
		_lamp(c,center+heading,LENSES[key],key==aspect,3.9,strength)

# This pass sits above sleepers but below the continuous running rails.
static func panels(c: CanvasItem, pos: Vector2, along: Vector2) -> void:
	var normal:=along.orthogonal()
	var half:=along*41
	c.draw_line(pos-half,pos+half,Color("231f1a"),62,true)
	for side: int in [-1,1]:
		var outer:=pos+normal*side*27.0
		c.draw_line(outer-half,outer+half,Color("827d6e"),7,true)
		c.draw_line(outer-half-normal*2,outer+half-normal*2,Color("b3ad97"),1.1,true)
		for k in [-20,0,20]:
			var joint: Vector2=outer+along*k
			c.draw_line(joint-normal*3,joint+normal*3,Color("444038"),1,true)
	for offset: int in [-20,-14,-3,3,14,20]:
		var p:=pos+normal*offset
		var grain:=Color("806647") if absi(offset)==14 else Color("705941")
		c.draw_line(p-half,p+half,grain,5.4,true)
		c.draw_line(p-half+normal*2,p+half+normal*2,Color("b19971"),1.0,true)
		c.draw_line(p-half*0.94-normal,p+half*0.68-normal,Color("483427a8"),0.8,true)
		for j:int in [-37,-12,13,37]:
			var bolt:=p+along*j
			c.draw_circle(bolt,1.3,IRON)
			c.draw_circle(bolt-Vector2.ONE*0.4,0.75,Color("c8b99b"))

static func crossing(c: CanvasItem, pos: Vector2, along: Vector2, closed: float, clock: float, zoom: float, strength:=0.0) -> void:
	if zoom<0.13:return
	var angle:=clampf(closed,0,1)*PI*0.5
	for side:int in [-1,1]:
		var x:=along*side
		var y:=x.orthogonal()
		var pivot:=pos-x*42+y*62
		# Project the raised arm away from the tracks. The cast shadow
		# shortens as the arm comes down across the carriageway.
		var lift:=cos(angle)
		var arm:=x*82.0*sin(angle)+y*27.0*lift
		var shadow:=Vector2(3,5)
		c.draw_line(pivot+shadow,pivot+arm+shadow*(1+lift*5.0),SHADOW,6,true)
		c.draw_line(pivot,pivot+arm,Color("462f24"),6.5,true)
		c.draw_line(pivot,pivot+arm,PALE,4.8,true)
		for stripe in range(1,10,2):
			c.draw_line(pivot+arm*(stripe*0.1),pivot+arm*((stripe+1)*0.1),RED,4.8,true)
		if zoom>0.42:
			c.draw_line(pivot-x*8+shadow,pivot+x*8+shadow,SHADOW,15,true)
			c.draw_line(pivot-x*8,pivot+x*8,IRON,14,true)
			c.draw_line(pivot-x*7,pivot+x*7,RUST,11,true)
			c.draw_line(pivot-x*7-y*4,pivot+x*7-y*4,Color("cfab72"),1.4,true)
			# Crossbuck at the outside edge of the road.
			var sign:=pivot-x*13+y*13
			for d:int in [-1,1]:
				var bar:=x*7+y*d*5
				c.draw_line(sign-bar+shadow,sign+bar+shadow,SHADOW,4,true)
				c.draw_line(sign-bar,sign+bar,IRON,5,true)
				c.draw_line(sign-bar,sign+bar,PALE,3.2,true)
				for k:int in [-1,1]:
					c.draw_line(sign+bar*k*0.62,sign+bar*k,RED,3.3,true)
		var lit:=closed>0.01 and sin(clock*8.0)*side>=0
		_lamp(c,pivot,LENSES.red,lit,3.6 if zoom>0.42 else 5.5,strength)

# Reuse the campaign gravel in the compacted shoulders. The service track
# widens into two worn aprons, with tyre marks fading among loose stones.
const LANE := preload("res://assets/terrain/service_lane.png")

static func road(c: CanvasItem, centre: Vector2, along: Vector2) -> void:
	var a:=along*112.0
	var b:=along.orthogonal()*356.0
	c.draw_primitive(PackedVector2Array([centre-a-b,centre+a-b,centre+a+b,centre-a+b]),PackedColorArray([Color.WHITE]),PackedVector2Array([Vector2.ZERO,Vector2.RIGHT,Vector2.ONE,Vector2.DOWN]),LANE)
