extends Node2D

# Atlas, alpha-safe source rectangle and cast length in world units.
const TOWN := preload("res://assets/field/field_town.png")
const TRADE := preload("res://assets/field/field_trade.png")
const MILITARY := preload("res://assets/field/field_military.png")
const YARD := preload("res://assets/field/field_yard.png")
const DAMAGE := preload("res://assets/field/field_damage.png")
const CUTS := {
	"mud": [DAMAGE,Rect2(4,9,406,399),0],
	"cracks": [DAMAGE,Rect2(419,10,415,400),0],
	"ash": [DAMAGE,Rect2(843,12,405,400),0],
	"gouge": [DAMAGE,Rect2(5,423,390,395),0],
	"brick": [DAMAGE,Rect2(399,425,430,392),0],
	"deadwood": [DAMAGE,Rect2(833,418,414,404),0],
	"crash": [DAMAGE,Rect2(4,822,405,424),0],
	"looted": [DAMAGE,Rect2(412,823,418,421),0],
	"spill": [DAMAGE,Rect2(839,825,411,410),0],
	"station": [TOWN,Rect2(11,65,294,214),17],
	"shed": [TOWN,Rect2(325,73,290,205),16],
	"cabin": [TOWN,Rect2(673,88,220,193),12],
	"mill": [TOWN,Rect2(953,68,287,227),16],
	"mine": [TOWN,Rect2(7,346,296,266),19],
	"factory": [TOWN,Rect2(319,356,303,251),23],
	"silo": [TOWN,Rect2(662,334,243,278),24],
	"wharf": [TOWN,Rect2(938,369,312,230),12],
	"farmhouse": [TOWN,Rect2(22,675,273,218),10],
	"shops": [TOWN,Rect2(324,675,290,215),13],
	"chapel": [TOWN,Rect2(642,654,282,264),17],
	"boiler": [TOWN,Rect2(952,682,288,202),15],
	"ruin": [TOWN,Rect2(19,978,274,226),5],
	"cottage": [TOWN,Rect2(321,993,280,204),11],
	"yard": [TOWN,Rect2(628,1011,311,180),14],
	"gate": [TOWN,Rect2(944,1001,303,170),10],
	"boat": [TRADE,Rect2(4,88,305,146),2],
	"crane": [TRADE,Rect2(319,81,303,169),12],
	"logs": [TRADE,Rect2(633,61,301,212),4],
	"sacks": [TRADE,Rect2(950,43,296,238),3],
	"water": [TRADE,Rect2(13,320,294,307),19],
	"fuel": [TRADE,Rect2(319,350,303,258),4],
	"radio": [TRADE,Rect2(645,329,278,285),26],
	"mast": [TRADE,Rect2(955,329,286,288),14],
	"shell": [TRADE,Rect2(4,637,306,291),4],
	"fence": [TRADE,Rect2(316,738,306,84),4],
	"junk": [TRADE,Rect2(946,665,303,204),2],
	"barrier": [TRADE,Rect2(629,1008,312,184),6],
	"scrap": [TRADE,Rect2(946,972,303,259),3],
	"bunker": [MILITARY,Rect2(13,19,290,293),11],
	"hangar": [MILITARY,Rect2(321,18,290,294),19],
	"depot": [MILITARY,Rect2(629,55,304,244),12],
	"garage": [MILITARY,Rect2(949,25,295,288),17],
	"tower": [MILITARY,Rect2(6,341,296,252),17],
	"plane": [MILITARY,Rect2(319,316,298,309),6],
	"hide": [MILITARY,Rect2(946,334,302,286),5],
	"stores": [MILITARY,Rect2(5,663,300,267),4],
	"tanks": [MILITARY,Rect2(319,633,299,316),16],
	"tents": [MILITARY,Rect2(632,635,302,313),9],
	"wreck": [MILITARY,Rect2(946,650,301,277),6],
	"bags": [MILITARY,Rect2(3,1049,306,99),3],
	"wall": [MILITARY,Rect2(320,1043,297,113),7],
	"pit": [MILITARY,Rect2(945,952,302,283),0],
	"truck": [YARD,Rect2(14,111,284,138),5],
	"van": [YARD,Rect2(328,116,286,132),5],
	"car": [YARD,Rect2(648,106,263,149),4],
	"lift": [YARD,Rect2(950,105,293,150),3],
	"tent": [YARD,Rect2(17,354,282,250),7],
	"medic": [YARD,Rect2(325,349,294,259),7],
	"crates": [YARD,Rect2(639,374,283,211),3],
	"ties": [YARD,Rect2(951,362,293,235),4],
	"cistern": [YARD,Rect2(312,663,320,239),10],
	"coal": [YARD,Rect2(636,659,301,250),2],
	"net": [YARD,Rect2(949,661,298,249),6],
	"hut": [YARD,Rect2(4,1005,306,195),11],
	"roof": [YARD,Rect2(316,1002,305,206),16],
	"block": [YARD,Rect2(669,964,227,253),14],
	"tiles": [YARD,Rect2(943,987,307,229),12],
}
const CIVIL := ["farmhouse","cottage","shops","hut","tiles"]
const SIDINGS := {
	"passenger": ["station", "shops", "crates", "sacks"],
	"stone": ["shed", "cistern", "fuel", "truck"],
	"silo": ["shed", "silo", "crates", "sacks"],
	"timber": ["mill", "boiler", "logs", "logs"],
	"survey": ["mine", "shed", "crates", "truck"],
	"reed": ["cabin", "farmhouse", "sacks", "crates"],
	"pilot": ["wharf", "shops", "crane", "crates"],
	"relay": ["radio", "block", "tents", "bags"],
	"steel": ["factory", "boiler", "crane", "truck"],
	"grain": ["farmhouse", "silo", "sacks", "sacks"],
	"airmail": ["roof", "cabin", "fuel", "truck"],
}
const COMPOUNDS := {
	"yard": [["yard",-910,-302,196],["fuel",-775,-262,57],["boiler",-544,-300,188],
		["cistern",-343,-290,132],["yard",-112,-292,231],["yard",150,-290,180],
		["crane",-717,-123,105],["truck",-514,-128,96],["crates",-271,-115,67],
		["cistern",-159,-124,113],["fuel",-65,-103,53],["cabin",145,-123,116],
		["junk",-483,128,121],["coal",-828,-116,106],["fuel",-268,153,67],["yard",-148,147,160],["yard",145,148,172],
		["shed",-482,366,200],["yard",-221,364,197],["crates",-79,384,65],
		["cistern",59,357,148],["truck",211,359,92]],
	"fort": [["hut",-592,-173,185],["cabin",-398,-165,126],["bags",-305,-125,116],
		["gate",-126,-170,263],["medic",137,-161,164],["crates",241,-108,77],
		["pit",-303,-207,95],["scrap",23,97,206],["roof",376,-157,178],["bags",-551,101,143],["truck",-369,112,99],
		["tent",-220,151,161],["shed",10,168,208],["fuel",157,177,72],
		["water",252,138,79],["cabin",409,163,148]],
}

var land: Node2D
var _tiles := {}
var _visible_tiles := {}
var _sun := Lighting.ORIGINAL

# A tile keeps its draw commands while off camera. Resync on reentry.
func _process(_dt:float) -> void:
	var area := (get_canvas_transform().affine_inverse()*get_viewport_rect()).grow(360.)
	_sun = land.solar
	var lo := Vector2i((area.position/1024.).floor())
	var hi := Vector2i((area.end/1024.).floor())
	for y in range(lo.y,hi.y+1):
		for x in range(lo.x,hi.x+1):
			var pair:Array = _visible_tiles.get(Vector2i(x,y),[])
			if not pair.is_empty() and pair[1]!=_sun:
				pair[1]=_sun
				pair[0].queue_redraw()


var shown := 0
var vents: Dictionary = {}
var placed: Array[Rect2] = []


func setup(surface: Node2D) -> void:
	land = surface
	z_index = 8
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if land.level.get("grand", false):
		for m: Dictionary in land.level.landmarks:
			var p := Vector2(m.pos[0],m.pos[1])
			if m.id == "home":
				continue
			if m.kind == "crossing":
				_crossing(p)
			elif COMPOUNDS.has(m.id):
				_batch(p,_compound_floor.bind(p,m.id))
				for piece in COMPOUNDS[m.id]:
					var origin := p+Vector2(piece[1],piece[2])
					if _place(piece[0],origin,piece[3],true) and piece[0]=="boiler":
						vents[m.id] = [origin+Vector2(0.277,-0.017)*piece[3]]
				_wall(p,m.id)
				if m.id=="yard": _oil_spurs()
			else:
				_siding(m)
	else:
		_classic()
	for edge: Dictionary in land.graph.edges.values():
		_wayside(edge)
	# Freeze the layout once. Separate canvas items let Godot cull distant poles and yards.
	for key in _tiles:
		var tasks: Array = _tiles[key]
		var tile := Node2D.new()
		_visible_tiles[key] = [tile,_sun]
		tile.draw.connect(_paint_tile.bind(tile,tasks))
		add_child(tile)
	_tiles.clear()


func _batch(p: Vector2, task: Callable) -> void:
	var key := Vector2i((p/1024.0).floor())
	if not _tiles.has(key):
		_tiles[key] = []
	_tiles[key].append(task)


func _paint_tile(tile: Node2D, tasks: Array) -> void:
	for task: Callable in tasks:
		task.call(tile)


func _stamp(kind: String, p: Vector2, width: float, tint: Color, angle: float) -> void:
	_batch(p,_prop.bind(kind,p,width,tint,angle))

func _prop(d: Node2D, kind:String, p:Vector2, width:float, tint:Color, angle:float) -> void:
	paint(d,kind,p,width,tint,angle,_sun)


const Lighting := preload("res://view/battle/light_geometry.gd")

static func wall(kind:String, p:Vector2, width:float, angle:float) -> Rect2:
	var src:Rect2 = CUTS[kind][1]
	return Lighting.footprint(p,src.size*(width/src.size.x),angle)

static func paint(c: CanvasItem, kind: String, p: Vector2, width: float, tint := Color.WHITE, angle := 0.0, sun := Lighting.ORIGINAL) -> void:
	var entry: Array = CUTS[kind]
	var src: Rect2 = entry[1]
	var size := src.size * (width / src.size.x)
	var cast := Vector2(0.62,0.86).rotated(-angle) * float(entry[2])
	var box := Rect2(-size*0.5,size)
	c.draw_set_transform(p,angle)
	if entry[2] > 0:
		# Roof height controls reach. The contact pass stays at the footprint even on curves.
		c.draw_texture_rect_region(entry[0], box.grow(1.7),src,Color("#17150e77"))
		if sun.z>=0.:
			# Keep the original contact pass. Displace the same roof alpha,
			# replacing the three old offsets, never layering two directions.
			cast = (Vector2(sun.x,sun.y).rotated(-angle)*float(entry[2])).limit_length(66.)
			# Only the sunward lip of a roof catches the low, warm light.
			if sun.z>0. and kind in Lighting.SOLID:
				var edge := box.position-cast.normalized()*1.45
				c.draw_texture_rect_region(entry[0],Rect2(edge,size),src,Color(1.95,1.66,1.36,.63*sun.z))
			for i in range(1,7 if sun.z>0 else 1):
				var offset := cast*(i/6.)
				c.draw_texture_rect_region(entry[0],Rect2(box.position+offset,size),src,Color(.075,.09,.12,(.193-.017*i)*sun.z))
		else:
			for i in [0.42,0.78,1.0]:
				c.draw_texture_rect_region(entry[0],Rect2(box.position+cast*i,size),src,Color("#16191138"))
	c.draw_texture_rect_region(entry[0],box,src,tint * Color("#efecdf"))
	c.draw_set_transform(Vector2.ZERO)


func _place(key: String, pos: Vector2, width: float, optional := false, angle := 0.0) -> bool:
	var crop: Rect2 = CUTS[key][1]
	var h := width * crop.size.y / crop.size.x
	var size := Vector2(width,h)
	var rect := Transform2D(angle,pos) * Rect2(-size/2,size)
	if land.in_outpost(pos,maxf(rect.size.x,rect.size.y)*0.53) or not land._dry(pos,rect.size.x*0.47):
		return false
	if optional and placed.any(func(box: Rect2): return box.intersects(rect.grow(2))):
		return false
	for dx in [-0.38,0.0,0.38]:
		if not land._clear(pos+Vector2(dx*width,0).rotated(angle), h * 0.46 + 32):
			return false
	if not land.building(key,pos,width,angle):
		_stamp(key,pos,width,Color.WHITE,angle)
	placed.append(rect)
	shown += 1
	return true


func _siding(m: Dictionary) -> void:
	var pieces: Array = SIDINGS[m.id]
	if m.kind=="dock":
		var bank: Vector2=land.pier_anchor+Vector2(72,0)
		_place("crane",bank+Vector2(137,-112),130,true,PI)
		_place("stores",bank+Vector2(243,103),91,true)
		_place("wharf",bank+Vector2(377,126),158,true)
	# Each facade follows the local tangent, including the outer side of a bend.
	for i in 2:
		var rail: Dictionary = land.graph.sample_raw_edge(m.edge_id,m.s+(-131 if i==0 else 121))
		var normal := Vector2.DOWN.rotated(rail.angle)*float(m.side)
		_stamp("cracks" if i==0 else "mud",rail.pos+normal*224,202,Color("#b9b9ab87"),rail.angle)
		var key: String = pieces[i]
		var w := 186.0 if i == 0 else 156.0
		if key in ["radio","cabin","silo"]: w = 124.0
		for step in 4:
			var point: Vector2 = rail.pos+normal*(186+step*27)
			if _place(key,point,w,true,rail.angle):
				if key=="factory":
					vents[m.id]=[point+Vector2(-0.215,-0.328).rotated(rail.angle)*w,point+Vector2(0.191,-0.330).rotated(rail.angle)*w]
				elif key=="boiler" and m.kind=="mill":
					vents[m.id]=[point+Vector2(0.277,-0.017).rotated(rail.angle)*w]
				break
		var side: Dictionary=land.graph.sample_raw_edge(m.edge_id,m.s+(-278 if i==0 else 268))
		for j in 2:
			var kind: String = pieces[i+2] if j==0 else ("ties" if i==0 else "crates")
			var far: Vector2=side.pos+Vector2(0,m.side*(140+j*79)).rotated(side.angle)
			_place(kind,far,78 if j==0 else 60,true,side.angle)
	var center: Dictionary = land.graph.sample_raw_edge(m.edge_id,m.s)
	var plot: Vector2 = center.pos + Vector2(0,307*m.side).rotated(center.angle)
	var detail: String = {"mill":"logs","mine":"coal","factory":"junk","farm":"fence",
		"station":"car","dock":"boat","depot":"lift","airfield":"plane","tower":"net"}[m.kind]
	if m.kind!="dock":
		_place(detail,plot,98 if m.kind!="station" else 53,true,center.angle)
	if m.id in ["passenger","reed","grain","silo"]:
		for j in 3:
			var house: Vector2 = center.pos + Vector2(-256+j*234,m.side*(411+32*(j%2))).rotated(center.angle)
			_place(["cottage","chapel","farmhouse"][j],house,136,true,center.angle)


func _crossing(p: Vector2) -> void:
	for side in [-1,1]:
		_place("cabin" if side > 0 else "cottage",p+Vector2(side*155,side*166),125)
		_place("barrier",p+Vector2(side*86,side*116),53,true,side*PI/2)
		_place("ties",p+Vector2(side*194,side*263),67,true)
		_place("van" if p.x<15000 else "scrap",p+Vector2(-side*193,side*147),81,true,side*PI/2)
		_place("shops" if p.x<15000 else "ruin",p+Vector2(side*347,side*201),171,true)


func _oil_spurs() -> void:
	# The two outer sidings lie well beyond the central loading pad on the long map.
	for lane in ["e_yard_t1","e_yard_t3"]:
		var finish: Vector2 = land.graph.edges[lane].pts[-1]
		var upper: bool = lane=="e_yard_t1"
		var row := ["shed","crane","ties","roof","crates","car"] if upper else ["yard","cistern","fuel","hut","van","stores"]
		for i in row.size():
			var p := finish+Vector2(-1040+165*i,-133 if upper else 133)
			var w := 142 if i in [0,3] else 81
			_stamp("cracks" if upper else "spill",p,151,Color("#c3bda894"),i*1.13)
			_place(row[i],p,w,true)
			_place("wall",finish+Vector2(-1051+i*154,206 if upper else -206),118,true)
		for j in 3:
			_place("lift" if j==1 else "truck",finish+Vector2(-730+j*154,111 if upper else -115),64,true)


func _compound_floor(d: Node2D, p: Vector2, key: String) -> void:
	if key=="yard":
		for i in [-1,1]:
			var offset := p + Vector2(-220,i*154)
			for j in range(-6,5,2):
				var a := offset + Vector2(108*j+sin(j*52+i)*33,cos(j*8+i)*34)
				if land._clear(a,92):
					paint(d,"spill" if j%3==0 else "cracks",a,112+sin(j*7)*31,Color("#d0c6b385"),j*1.77)
			for j in range(-4,3):
				var a := offset+Vector2(j*145,-i*64)
				if not land._clear(a,69): continue
				d.draw_line(a,a+Vector2(0,i*77),Color("#292720ad"),7)
				d.draw_line(a,a+Vector2(0,i*77),Color("#9f7855"),3)
				d.draw_circle(a,5,Color("#623720"))
				d.draw_dashed_line(a+Vector2(-75,0),a+Vector2(70,0),Color("#e2b560ac"),2.2,9)
	else:
		for i in range(-3,4):
			var a := p+Vector2(i*193,-180 if i%2 else 187)
			paint(d,"mud" if i%2 else "cracks",a,191,Color("#cec9bb9e"),1.5*i)
		for x in [-446,-131,206]:
			for y in [98,-104]:
				var a := p+Vector2(x,y)
				d.draw_dashed_line(a-Vector2(107,0),a+Vector2(107,0),Color("#f1d28b77"),2.0,12)


func _wall(rail: Vector2, key: String) -> void:
	var start := -739 if key != "yard" else -1087
	for edge_y in [-304,295] if key!="yard" else [-431,447]:
		for i in 13:
			if i in [3,8]: continue
			var p := rail+Vector2(start+74+109*i,edge_y)
			_place("wall" if key!="fort" else "bags",p,105,true)


func _pole(d: Node2D, p: Vector2, normal: Vector2, last_pole: Vector2) -> void:
	Lighting.pole(d,p,Vector2(19,26),Color("#221d1a61"),3,_sun)
	if _sun.z<0.:
		var tip := p+Vector2(19,26)
		d.draw_line(tip-normal*10,tip+normal*10,Color("#221d1a5a"),2,true)
	d.draw_circle(p,4.5,Color("#33291d"))
	d.draw_line(p-normal*11,p+normal*11,Color("#4d3b2c"),4,true)
	for end in [-1,1]:
		d.draw_circle(p+end*normal*9,2.2,Color("#c6bc9f"))
	if not last_pole.is_zero_approx() and p.distance_to(last_pole)<348:
		for dy in [-8,8]:
			d.draw_line(last_pole+normal*dy,p+normal*dy,Color("#201f1980"),1.0,true)


func _wayside(edge: Dictionary) -> void:
	var index := 0
	var last_pole := Vector2.ZERO
	var side := -1 if hash(edge.id)%2 == 0 else 1
	for s in range(365,int(edge.length)-275,297):
		var rail: Dictionary = land.graph.sample_raw_edge(edge.id,s)
		var normal := Vector2.DOWN.rotated(rail.angle)*side
		var p: Vector2 = rail.pos + normal*89
		if land._rural(p) and land._clear(p,64) and land._dry(p,24):
			_batch(p,_pole.bind(p,normal,last_pole))
			last_pole = p
		else:
			last_pole = Vector2.ZERO
		if index % 3 == 1:
			var q: Vector2 = rail.pos+normal*171
			if land._rural(q):
				var piece: String = ["ties","fence","junk","logs"][absi(hash(str(edge.id,index)))%4]
				_place(piece,q,112 if piece=="fence" else 75,true,rail.angle)
		if index % 6 == 2:
			var house: Vector2 = rail.pos-normal*228
			if land.level.get("grand",false) and land._rural(house) and land._dry(house,146):
				var id := absi(hash(str(edge.id,s)))%5
				var kind: String = CIVIL[id]
				if house.x>34800 and id%2==0:
					kind = "ruin" if id==0 else "shell"
				_place(kind,house,126+id*4,true,rail.angle)
		index += 1


func _classic() -> void:
	var types := {"prop_house_terracotta":"farmhouse","prop_barracks_concrete":"block",
		"prop_depot":"shed","prop_tankfarm":"yard","prop_airstrip_hangar":"roof"}
	var scenery: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/levels/level_01_scenery.json"))
	for item: Dictionary in scenery.items:
		var p := Vector2(item.x,item.y)
		if types.has(item.prop_id):
			_place(types[item.prop_id],p,144*item.scale,true)
	_place("gate",Vector2(9100,150),207,true)
	_place("station",Vector2(1300,1046),182,true)
	for item in [["coal",204,377,107],["water",457,268,72],["tent",48,132,87],
			["crates",413,365,69],["scrap",365,547,80],["ties",624,372,62],
			["yard",9221,833,112],["fuel",9355,835,54],["cistern",9045,883,97],
			["truck",9205,988,79],["junk",9360,992,94],["yard",9402,1154,91],
			["coal",9032,1129,98],["crane",9723,849,101],["pit",9328,372,80]]:
		_place(item[0],Vector2(item[1],item[2]),item[3],true)