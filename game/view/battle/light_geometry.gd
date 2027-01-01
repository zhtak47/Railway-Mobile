extends RefCounted
## Occlusion is visual only. Build footprints from the same atlas, angles
## and positions used by the renderers. Never query enemies or train cars.
const SOLID := ["station","hangar","garage","farmhouse","shops","hut","cottage",
		"chapel","bunker","tower","depot","shed","stores","cabin","tiles",
		"mill","factory","mine","silo","boiler","wharf","tanks","cistern","roof"]

# XY is the projected offset per unit of height. Z is the light strength;
# a negative value reserves the unchanged artwork for fixed-noon maps and F9.
const ORIGINAL := Vector3(0,0,-1)
static func sun(hour:float, policy) -> Vector3:
	if policy == null or not policy.master or not policy.daylight:
		return ORIGINAL
	if not policy.cast_shadows:
		return Vector3.ZERO
	return project(hour,policy.solar_cover)


# Map east is 25 degrees above +X, oblique to the main east-west lines. A low
# horizon is softened so a tall structure never covers a whole station.
const EAST := -25.*PI/180.
static func phase(hour:float) -> float:
	var t := fposmod(hour-5.35,24.)
	return PI*(t/13.3 if t<=13.3 else 1.+(t-13.3)/10.7)


static func axis(hour:float) -> Vector2:
	var arc := phase(hour)
	return Vector2(-cos(arc),.527*sin(arc)).rotated(EAST)


static func project(hour:float, cover:=0.) -> Vector3:
	var h := snappedf(fposmod(hour,24.),.005)
	if h <= 5.35 or h >= 18.65:
		return Vector3.ZERO
	var planar := axis(h)
	var lift := sin(phase(h))
	var height := .85*lift
	var reach := 1.0/sqrt(height*height+.065)
	var strength := smoothstep(0.,.32,lift)*(1.-.78*clampf(cover,0.,1.))
	return Vector3(planar.x*reach,planar.y*reach,strength)


static func pole(c:CanvasItem,p:Vector2,old:Vector2,tint:Color,width:float,cast:Vector3) -> void:
	if cast.z<0.:
		c.draw_line(p,p+old,tint,width,true)
	elif cast.z>0.:
		var end := p+Vector2(cast.x,cast.y)*old.length()*.73
		tint.a *= cast.z
		c.draw_line(p,end,tint,width,true)
		c.draw_line(end-Vector2(6,0),end+Vector2(6,0),tint,width*.6,true)


# The hoist is foreshortened from above. Its height on the ground plane
# still drives the cast of both the pole and the billowing cloth.
enum Flag { STRIPE, DIAMOND, SLASHES, GOLD }
const CLOTH_STEPS := 20
static var _flag_faces := _weave()

# Three vertices per column, stitched once for every visible mast.
static func _weave() -> PackedInt32Array:
	var indices := PackedInt32Array()
	for i in range(1,CLOTH_STEPS+1):
		var j := 3*i
		indices.append_array(PackedInt32Array([j-3,j-2,j,j,j-2,j+1,j-2,j-1,j+1,j+1,j-1,j+2]))
	return indices


static func flag(c:CanvasItem, foot:Vector2, cast:Vector3, t:float,
		dye:Color, mark:Flag, weather:=Vector4.ZERO) -> void:
	var size := .73 if mark==Flag.SLASHES else 1.
	var head := foot+Vector2(-1.9,-17.4)*size
	var wet := weather.x
	var wind := .89+.08*sin(t*2.6)+.11*weather.z-.10*wet
	var fly := Vector2(40*wind,-10+4*sin(t*1.3)+7*wet)*size
	var direct := 1. if cast.z<0. else cast.z
	var light := Vector2(.62,.91) if cast.z<0. else Vector2(cast.x,cast.y)
	var paint := dye.darkened(.19*wet)
	var thread := Color("#d3c6a6").darkened(.26*wet)
	var trim := Color("#c49767") if mark==Flag.GOLD else thread
	var upper := PackedVector2Array()
	var lower := PackedVector2Array()
	var stripe := PackedVector2Array()
	var colors_trim := PackedColorArray()
	var shade := PackedVector2Array()
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	for i in CLOTH_STEPS+1:
		var u := float(i)/CLOTH_STEPS
		var phase := u*9.8-t*4.4
		var ripple := sin(phase)+.35*sin(2.*phase+1.)
		var drift := fly*u+Vector2(0,ripple*(.9+2.6*u)*u)*size
		var a := head+drift+Vector2(1.5,.6)*size
		var b := a+Vector2(1.6+1.4*u,12.5+1.5*u*sin(phase+.9)+.2*sin(i*2.))*size
		upper.append(a)
		lower.append(b)
		stripe.append(a.lerp(b,.48 if mark==Flag.STRIPE else .81))
		shade.append(foot+light*size*(30.+1.2*ripple*u)+drift)
		# A wide fold and a narrower return crease. Ink and fabric use the
		# same folds, so the insignia bends with the wind.
		var ridge := cos(phase-.25*light.x)+.52*cos(2.*phase+.6)+.09*sin(i*2.)
		var tone := .91+ridge*(.23+.13*direct)*(.65+.35*u)
		var crease := Color(tone,tone,tone,1)
		var color := paint*crease
		var mid := a.lerp(b,.53)
		points.append(a)
		points.append(mid)
		points.append(b)
		colors.append(color.lightened(.055))
		colors.append(color)
		colors.append(paint.darkened(.32).lerp(color,.32))
		colors_trim.append(trim*crease.lerp(Color("#d7d7d7"),.56))

	if direct>0.:
		var shadow := Color(.08,.07,.09,.35*direct)
		c.draw_line(foot,foot+light*38.*size,shadow,2.7*size,true)
		var depth := clampf(absf(fly.normalized().cross(light))*14.*size,1.,16.)
		c.draw_polyline(shade,Color(.07,.08,.11,.24*direct),depth,true)

	# Concrete shoe, steel collar and the two exposed fixing bolts.
	c.draw_rect(Rect2(foot+Vector2(-5,-2),Vector2(12,8)),Color("#211e19a0"))
	c.draw_rect(Rect2(foot+Vector2(-5,-4),Vector2(10,8)),Color("#736f62"))
	c.draw_line(foot+Vector2(-5,-3.8),foot+Vector2(4,-3.8),Color("#928974"),1.,true)
	c.draw_rect(Rect2(foot+Vector2(-4,-3),Vector2(8,5)),Color("#383736"))
	c.draw_circle(foot,2.6,Color("#201f1e"),true,-1,true)
	for x:float in [-3.2,3.2]:
		c.draw_circle(foot+Vector2(x,-.6),.72,Color("#aa9d82"),true,-1,true)
	c.draw_line(foot,head,Color("#2f2c26"),2.7,true)
	c.draw_line(foot+Vector2(-.5,0),head+Vector2(-.5,0),Color("#a09788"),1.1,true)
	c.draw_circle(head,1.6,Color("#a98757"),true,-1,true)
	RenderingServer.canvas_item_add_triangle_array(c.get_canvas_item(),_flag_faces,points,colors)
	c.draw_polyline(upper,Color("#c3af9164"),.8,true)
	c.draw_polyline(lower,Color("#1f191aac"),1.1,true)
	c.draw_line(upper[-1],lower[-1],Color("#352b2870"),.9,true)
	c.draw_line(upper[0],lower[0],Color("#948563"),1.2,true)
	match mark:
		Flag.STRIPE,Flag.DIAMOND,Flag.GOLD:
			c.draw_polyline_colors(stripe,colors_trim,2.1 if mark==Flag.STRIPE else 1.3,true)
			if mark==Flag.DIAMOND:
				c.draw_polygon(PackedVector2Array([upper[8].lerp(lower[8],.10),upper[11].lerp(lower[11],.42),
					upper[8].lerp(lower[8],.76),upper[5].lerp(lower[5],.42)]),
					PackedColorArray([colors_trim[8],colors_trim[11],colors_trim[8],colors_trim[5]]))
		Flag.SLASHES:
			for i in [7,11]:
				c.draw_line(upper[i].lerp(lower[i],.15),upper[i-2].lerp(lower[i-2],.82),colors_trim[i],1.7,true)


static func person(c:CanvasItem,p:Vector2,cast:Vector3,width:float) -> void:
	if cast.z<=0.:return
	var dir := Vector2(cast.x,cast.y)*9.
	var shade := Color(.07,.08,.10,.32*cast.z)
	c.draw_line(p,p+dir*.85,shade,width,true)
	c.draw_circle(p+dir,width*.44,shade)


# Worksites can be rotated relative to the map. A cached site outside the
# camera updates once when it reenters, including after an F9 toggle.
static func sync_site(site, light:Vector3, radius:float) -> void:
	if site.solar_cast == light and site.rotation==0.:return
	if not site.is_visible_in_tree():return
	var area:Rect2 = site.get_canvas_transform().affine_inverse()*site.get_viewport_rect()
	if not area.grow(radius).has_point(site.global_position):return
	var v := Vector2(light.x,light.y).rotated(-site.global_rotation)
	var local := Vector3(v.x,v.y,light.z)
	if local!=site.solar_cast:
		site.solar_cast = local
		site.queue_redraw()


# Work in map coordinates. A canvas notifier can also see the overview
# viewport, which would invalidate distant stations on every solar step.
class Patch:
	var tile:Node2D
	var area:Rect2
	var painted:=Vector3.INF
	func _init(node:Node2D, rect:Rect2) -> void:
		tile=node
		area=rect
	func update(view:Rect2,cast:Vector3) -> void:
		if cast!=painted and area.intersects(view):
			painted=cast
			tile.queue_redraw()


static func footprint(p:Vector2, size:Vector2, angle:float) -> Rect2:
	# Inset the roof overhang before making the axis-aligned facade bounds.
	var half := size*.384
	return Transform2D(angle,p)*Rect2(-half,half*2.)

static func near(campaign, origin:Vector2, direction:Vector2, length:float) -> Array:
	var walls := []
	var sim = campaign.sim
	var across := direction.orthogonal()*length*.30
	var extent := Rect2(origin-across,Vector2.ZERO).expand(origin+across)
	extent = extent.merge(Rect2(extent.position+direction*length,extent.size))
	var centre := extent.get_center()
	var radius := maxf(extent.size.x,extent.size.y)*.5+235.
	for id in sim.structures._near(centre,radius):
		var b:Dictionary = sim.structures.parts[id]
		if b.hp<=0 or b.kind not in SOLID or (b.site>=0 and not sim.is_visible(b.pos)): continue
		var box := footprint(b.pos,b.size,b.angle)
		if extent.intersects(box): walls.append(box)
	if sim.bundle.level.id=="level_02_salt":
		var scenery = campaign.field.scenery
		var yards = scenery.get_node_or_null("SaltYards")
		if yards!=null:
			for box:Rect2 in yards.buildings.values():
				if extent.intersects(box):
					walls.append(box)
		var cells := extent.grow(224)
		var lo:Vector2i = scenery._bin(cells.position,scenery.BLOCK)
		var hi:Vector2i = scenery._bin(cells.end,scenery.BLOCK)
		for y in range(lo.y,hi.y+1):
			for x in range(lo.x,hi.x+1):
				for item in scenery.table.get(Vector2i(x,y),[]):
					if item[1] not in SOLID: continue
					var box:Rect2 = scenery.Assets.wall(item[1],item[0],item[2],item[3])
					if extent.intersects(box): walls.append(box)
		# Only the feet of the overhead gantry block the cone.
		var crane:Vector2 = sim.graph.nodes.C.pos
		for side in [-1,1]:
			for end in [-1,1]:
				var foot := Rect2(crane+Vector2(side*161-49,end*286-29),Vector2(98,58))
				if extent.intersects(foot): walls.append(foot)
	# Reject walls wholly outside either sloped edge before choosing the
	# soft/hard budget. Pad the two half planes for the widest penumbra.
	for i in range(walls.size()-1,-1,-1):
		var box:Rect2 = walls[i]
		var rel := box.get_center()-origin
		for edge:float in [-1.,1.]:
			var axis := direction.orthogonal()*edge-direction*.30
			if axis.dot(rel)>axis.abs().dot(box.size*.5)+10.:
				walls.remove_at(i)
				break
	return walls

