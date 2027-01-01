extends Node2D

# Child of the corresponding rail: track, pavement and equipment are revealed
# together. The supply counter at 61% and terminal worksite have separate poses.
const Art := preload("res://view/battle/field_sites.gd")
const Terminal := preload("res://view/battle/salt_terminal.gd")
const DARK := Color("#29251f")
const PAINT := Color("#ead09bba")
const YARDS := {
	"01":["garage","ties","lift"], "02":["tower","bags","truck"],
	"03":["depot","logs","truck"], "04":["stores","sacks","van"],
	"05":["shed","scrap","lift"], "06":["stores","fuel","truck"],
	"07":["boiler","water","cistern"], "08":["bunker","barrier","truck"],
	"09":["garage","ties","van"], "10":["shed","boiler","lift"],
	"11":["wharf","crane","boat"]
}
var location: String
var handoff := false
var flank := 1


static func mount(rail: Line2D, id: String, depot: Dictionary) -> void:
	for counter in [false,true]:
		var pad := new()
		pad.name = "Supply" if counter else "Terminal"
		pad.location = id
		pad.handoff = counter
		pad.z_index = -1
		pad.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		if counter:
			pad.position = depot.pose.pos
			pad.rotation = depot.pose.angle
		else:
			pad.position = rail.points[-1]
			pad.rotation = rail.points[-1].angle_to_point(rail.points[-2])
			if id in ["01","04","06","08"]: pad.flank = -1
		rail.add_child(pad)


func _deck(rect: Rect2, timber: bool) -> void:
	draw_rect(Rect2(rect.position+Vector2(8,11),rect.size),Color("#291e1566"))
	draw_rect(rect,DARK)
	var span := 17 if timber else 52
	var n := ceili(rect.size.x/span)
	var w := (rect.size.x-6)/n
	for i in n:
		var color := Color("#7d634b") if timber else Color("#99917f")
		var start := rect.position+Vector2(3+w*i,3)
		draw_rect(Rect2(start,Vector2(w-1,rect.size.y-6)),color.darkened(.06+.06*cos(i*5.0)))
		draw_line(start,start+Vector2(0,rect.size.y-6),Color("#e7d7b55c"),1)
	for offset in [8,rect.size.y-9]:
		var start := rect.position+Vector2(6,offset)
		draw_line(start,start+Vector2(rect.size.x-12,0),DARK,6)
		draw_dashed_line(start,start+Vector2(rect.size.x-12,0),PAINT,3,13,true)


func _access(side: int, end: float) -> void:
	# Keep wagon access clear. Loading takes place on the track side and
	# vehicles use the back apron. The tire marks fade into the local soil.
	var entry := Vector2(end-95,side*179)
	var road := PackedVector2Array([entry,Vector2(end-95,side*275),
		Vector2(end-122,side*316),Vector2(end-192,side*342),Vector2(14,side*342),
		Vector2(-72,side*324),Vector2(-123,side*261),Vector2(-123,side*137)])
	if location=="10":
		road = PackedVector2Array([entry,Vector2(end-95,222),Vector2(422,272),Vector2(610,272)])
	if location=="04" or location=="08":
		road = PackedVector2Array([entry,Vector2(end-95,-306),Vector2(end-166,-323),Vector2(-127,-323),Vector2(-209,-305)])
	for stripe in [[77,"#4c402a37"],[61,"#8a7864ad"],[49,"#b29e8288"]]:
		draw_polyline(road,Color(stripe[1]),stripe[0],true)
	for i in range(1,road.size()):
		var axis := road[i-1].direction_to(road[i])
		for j in [-1,1]:
			var d: Vector2 = axis.orthogonal()*j*12.0
			draw_line(road[i-1]+d,road[i]+d,Color("#43372554"),5,true)
	if location not in ["04","08","10"]:
		Art.paint(self,"hut",Vector2(-125,side*91),108,Color.WHITE,0.,solar_cast)
		Art.paint(self,"fuel",Vector2(-57,side*276),55,Color.WHITE,0.,solar_cast)
		for i in 4:
			draw_circle(Vector2(57+58*i,side*290),4,DARK)
			draw_circle(Vector2(56+58*i,side*289),2.5,PAINT)
	else:
		Art.paint(self,"mud",road[-1],179,Color("#684d3082"))


var solar_cast := Art.Lighting.ORIGINAL

func _process(_dt:float) -> void:
	Art.Lighting.sync_site(self,get_parent().get_parent().scenery.sun,1150.)

func _draw() -> void:
	var quay := location=="11"
	if handoff:
		_deck(Rect2(-177,45,354,214),quay)
		for x in [-137,137]:
			draw_rect(Rect2(x-19,61,38,32),DARK)
			for j in 5:
				draw_line(Vector2(x-16,65+6*j),Vector2(x+16,65+6*j),PAINT,3)
			Art.paint(self,"crates" if x<0 else "bags",Vector2(x,164),60,Color.WHITE,0.,solar_cast)
		return
	var parts: Array = YARDS[location]
	if quay:
		_deck(Rect2(-107,-99,972,334),true)
		for x in range(-76,870,91):
			for y in [-91,228]:
				draw_circle(Vector2(x,y),12,DARK)
				draw_circle(Vector2(x,y),8,Color("#a88b67"))
		Art.paint(self,"boat",Vector2(330,317),231,Color.WHITE,0.,solar_cast)
		Art.paint(self,"wharf",Vector2(92,154),171,Color.WHITE,0.,solar_cast)
		Art.paint(self,"crane",Vector2(271,150),140,Color.WHITE,0.,solar_cast)
		for x in [463,560,657,754]: Art.paint(self,"crates",Vector2(x,156),78,Color.WHITE,0.,solar_cast)
		return
	var side := flank
	var width := 685 if location=="09" else 511
	var pad := Rect2(-81,39*side,width,229*side).abs()
	for i in 4:
		draw_rect(pad.grow(10+10*i),Color("#4a42391d"))
	_access(side,width-81)
	_deck(pad,false)
	Art.paint(self,"cracks",Vector2(190,side*168),230,Color("#6f5b45ae"))
	Art.paint(self,"spill" if location in ["05","07","10"] else "mud",Vector2(110,side*132),191,Color("#533d2a65"))
	if location=="07":
		for y in [145,170]:
			draw_line(Vector2(67,y),Vector2(339,y),DARK,12)
			draw_line(Vector2(67,y),Vector2(339,y),Color("#748e87"),7)
	Art.paint(self,parts[0],Vector2(33,side*165),163,Color.WHITE,0.,solar_cast)
	Art.paint(self,parts[1],Vector2(187,side*167),103,Color.WHITE,0.,solar_cast)
	Art.paint(self,parts[2],Vector2(345,side*153),113,Color.WHITE,0.,solar_cast)
	if location=="09":
		Terminal.part(self,4,Vector2(494,side*167),169)
		Terminal.part(self,6,Vector2(512,side*66),116)
	for x in [0,128,273,412]:
		var at := Vector2(x,side*51)
		draw_rect(Rect2(at-Vector2(8,7),Vector2(16,14)),DARK)
		draw_circle(at,5,Color("#dca54f"))
	for i in 6:
		var at := Vector2(136+16*i,side*60)
		draw_line(at,at+Vector2(10,side*17),PAINT,6,true)
