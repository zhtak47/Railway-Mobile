extends Node2D

# Small works belong to the road and riverbank, not an evenly spaced grid.
# Cache once per visible yard using CanvasItem's ordinary bounds culling.
const Sites := preload("res://view/battle/field_sites.gd")
const INK := Color("#302a23")
const TIMBER := Color("#816044")
const SHADE := Color("#221e196b")
const BRASS := Color("#af8550")
const STONE := Color("#817866")
const PALE := Color("#d4c399")
const BLUE := Color("#4a6665")
const IRON := Color("#4b4942")
const WASH := Color("#9a947c86")

# The first four entries vary by settlement and refer to its own inventory.
# Extra items use common station props and share their footprint checks.
const PARCELS := {
	"W":[[0,-137,-2,156],[1,138,28,119],[2,280,31,106],[3,-216,112,106],["crates",-78,108,68]],
	"T":[[0,-185,-8,134],[1,154,12,160],[2,220,-104,76],[3,25,-55,62]],
	"U":[[0,72,46,153],[1,-198,33,159],[2,-75,-68,110],[3,248,-56,107],["fuel",242,49,86]],
	"G":[[0,-202,33,162],[1,-65,-52,117],[2,-43,58,97],[3,-209,-87,71]],
	"B2":[[0,-156,19,202],[1,181,28,196],[2,26,70,99],[3,23,-29,106],["boat",-262,142,113]],
	"Q":[[0,166,-2,196],[1,-138,-44,184],[2,19,-58,86],[3,-50,88,77],["crates",190,132,81]],
	"K":[[0,-134,15,207],[1,194,-68,155],[2,171,89,152],[3,-295,-64,104],["coal",-305,61,92]],
	"f":[[0,-181,36,169],[1,34,58,136,0.4],[2,-51,92,51],[3,197,66,99],["truck",-323,5,95]],
	"Y":[[0,-147,-30,159],[1,102,27,181],[2,-43,87,75],[3,256,-37,96],["silo",-270,61,115]],
	"X":[[0,-138,4,146],[1,26,-54,118],[2,94,72,97],[3,212,9,101],["hut",-261,81,88]],
	"L":[[0,118,-28,138],[1,232,66,143],[2,-159,31,158],[3,-15,54,104],["logs",-254,-64,107]],
	"I":[[0,-176,-45,162],[1,97,-21,158],[2,231,-62,95],[3,74,91,143],["truck",-192,73,107]],
	"O":[[0,8,38,185],[1,-191,-5,142],[2,177,-40,130],[3,-145,110,105],["garage",249,76,109]],
	"J":[[0,0,39,179],[1,-163,-42,128],[2,177,36,129],[3,-181,96,103],["bags",83,-93,122]],
	"o":[[0,-134,36,191],[1,90,75,151],[2,20,-58,117],[3,216,-33,100],["bunker",256,93,89]],
	"g":[[0,-133,-64,159],[1,63,56,153],[2,203,-64,83],[3,-253,72,71],["cottage",-113,89,112],["hut",234,57,95]],
	"R":[[0,-197,26,136],[1,11,52,151],[2,130,-77,107],[3,177,59,97],["hut",282,70,93]],
	"z":[[0,42,-36,161],[1,-196,-41,150],[2,178,64,132],[3,-62,83,94],["tower",274,-65,100]]
}
var key: String
var across: Vector2
var out: Vector2
var parts: Array = []


func setup(host, graph, id: String, spec: Array) -> void:
	key = id
	var station: Vector2 = graph.nodes[id].pos
	var offset := Vector2(spec[0],spec[1])
	position = station+offset
	var normal := offset.normalized()
	across = normal.orthogonal()
	for edge in graph.edges.values():
		if edge.id.ends_with("!") or (edge.from != id and edge.to != id): continue
		var tangent: Vector2 = edge.pts[1] - edge.pts[0] if edge.from == id else edge.pts[-1] - edge.pts[-2]
		if absf(tangent.normalized().dot(across))>.85:
			across = tangent.normalized()
			break
	if across.x < 0.0: across = -across
	out = across.orthogonal()
	if out.dot(normal)<0.0: out = -out
	var length := 980.0 if key=="f" else 710.0
	var span := across.abs()*length + out.abs()*376.0
	host.reserve(position,span+Vector2(44,42))
	if key not in ["G","L","B2"]:
		host.apron(Rect2(position-span*.40,span*.80))
	var lane := position+out*100
	host.ruts(lane,station + normal*48,60)
	host.stain(position,_scar(),384)
	for part: Array in PARCELS[key]:
		var pos := v(part[1],part[2])
		var kind: String = part[0] if part[0] is String else spec[int(part[0])+2]
		var width := float(part[3])
		var angle := across.angle()+(float(part[4]) if part.size()>4 else 0.0)
		if not host._clear(position+pos,width*.56+37): continue
		parts.append([kind,pos,width,angle])
		if kind in ["mine","garage","coal","silo","water","tanks","hangar"]:
			host.stain(position+pos,"ash" if kind in ["mine","coal"] else "spill",width*1.38)


func _scar() -> String:
	match key:
		"G","T","W","B2","U": return "mud"
		"K","I","J","o": return "ash"
	return "cracks"


func v(x: float,y: float) -> Vector2:
	return across*x+out*y


func _line(x: float,y: float,u: float,w: float,tint: Color,width: float) -> void:
	draw_line(v(x,y),v(u,w),tint,width,true)


func _beam(x: float,y: float,u: float,w: float,tint: Color,width: float) -> void:
	draw_line(v(x,y)+Vector2(4,6),v(u,w)+Vector2(4,6),SHADE,width+4,true)
	_line(x,y,u,w,INK,width+3)
	_line(x,y,u,w,tint,width)
	_line(x,y-2,u,w-2,Color("#d8c3a77d"),width*.18)


func _channel(start: float, end: float, y: float, width: float) -> void:
	_line(start,y,end,y,Color("#4d493dc0"),width+16)
	_line(start,y,end,y,STONE,width+8)
	_line(start,y,end,y,Color("#374e4c"),width)
	_line(start,y+5,end,y+5,Color("#75867c"),width*.6)
	for x in range(int(start)+14,int(end)-20,35):
		if float(x)<end-18:
			var wobble := y+sin(x*1.73)*width*.35
			_line(x,wobble,x+17,wobble,Color("#c5d3b883"),1.75)


var solar_cast := Sites.Lighting.ORIGINAL

func _process(_dt:float) -> void:
	Sites.Lighting.sync_site(self,get_parent().sun,1600.)

func _draw() -> void:
	match key:
		"K":
			for x in [-325,-239,99,202]:
				Sites.paint(self,"ash",v(x,50),174,Color("#352e21a3"))
			# Conveyor from the headframe to the coal grading screens.
			_beam(-116,13,175,82,IRON,31)
			for i in range(2,16):
				_line(i*18-116,i*4.3-2,i*18-120,i*4.3+27,INK,4)
			_beam(-116,-3,176,66,BRASS,5)
			_beam(-120,29,170,98,BRASS,5)
			_beam(-257,113,-49,113,IRON,7)
			for i in 9:
				_line(-253+i*24,102,-253+i*24,119,STONE,4)
		"f":
			# A weathered runway is distinct from the thin twin rail heads.
			_line(-453,-69,453,-69,Color("#4e514967"),129)
			_line(-437,-69,439,-69,Color("#55544d99"),112)
			for j in [-116,-21]:
				_line(-428,j,430,j,WASH,3.2)
			for x in range(-391,405,66):
				if x!=-127: _line(x,-69,x+32,-69,Color("#e8d6aab0"),5.0)
			for i in 7:
				for side in [-1,1]:
					_line(359*side,-104+i*12,402*side,-104+i*12,Color("#c7c297a9"),5.5)
			Sites.paint(self,"cracks",v(223,-67),114,Color("#7568597d"))
			Sites.paint(self,"mud",v(-238,-64),128,Color("#766e5197"))
			_beam(42,-10,42,26,STONE,40)
		"W","T":
			_channel(-294,301,90 if key=="T" else -104,38)
			var y := 90 if key=="T" else -104
			for x in [-72,43]:
				_beam(x,y-49,x,y+50,IRON,17)
				for j in 5: _line(x-6,y-42+j*18,x+6,y-32+j*18,BRASS,5)
			_beam(-72,y-6,43,y-6,TIMBER,9)
			if key=="T":
				_beam(-95,-52,-95,121,PALE,14)
				for j in 10: _line(-101,-43+j*16,-88,-43+j*16,Color("#a94e38"),7)
			else:
				_beam(-40,-86,-40,130,STONE,16)
				_beam(7,-86,7,130,STONE,16)
		"G":
			_channel(37,327,-49,48)
			for x in range(128,180,7):
				_line(x,-100,x,55,TIMBER,6)
			for y in [-76,-22]:
				for j in 36:
					var x := 41 + j*8
					if x<120 or x>186:
						var h := 10.0 + sin(j*.81+y)*5
						_line(x,y+sin(j)*5,x+h*.85,y-h,Color("#525733"),4)
						_line(x+1,y-2,x+h*.92,y-h-2,Color("#a89551"),2)
		"U":
			_channel(-315,295,120,30)
			for j in [0,23]:
				_beam(-184,22+j,89,22+j,BLUE,12)
				_beam(89,22+j,206,122+j,BLUE,12)
		"Q","B2":
			_line(-306,111,309,111,Color("#554733ad"),96)
			for j in range(-304,310,12):
				_line(j,74,j,152,Color("#847156bf"),9)
			for y in [78,146]: _beam(-305,y,307,y,IRON,7)
			for j in range(-293,305,74):
				draw_circle(v(j,158),9,INK)
				draw_circle(v(j,158)-Vector2(1,2),6,STONE)
		"o","J","z":
			var yo := 103 if key=="z" else -119
			for i in range(-297,276,85):
				if key=="z" and abs(i)<90: continue
				Sites.paint(self,"bags",v(i,yo+cos(i*.04)*12),86,Color("#a4926f"),across.angle())
			for i in [-1,1]: _beam(304*i,-84,304*i,64,IRON,7)
		"R":
			_beam(-50,-79,272,-79,IRON,74)
			for y in [-108,-50]: _line(-49,y,272,y,BRASS,6)
			for j in range(-44,266,18): _line(j,-104,j,-53,Color("#c1b0828b"),4)
		"Y":
			_beam(-162,49,149,87,TIMBER,21)
			for j in 4: Sites.paint(self,"sacks",v(168+j*39,106),51,Color("#e2cfa3"))
		"L":
			for j in range(-285,0,24):
				_beam(j,103,j+8,147,TIMBER,14)
		"I":
			for x in [-63,40,120]:
				draw_circle(v(x,92)+Vector2(3,6),54,Color("#59463373"))
				draw_circle(v(x,92),53,Color("#ae9267b0"))
				draw_circle(v(x-5,84),36,Color("#e1c89666"))
		"O":
			_beam(-292,-100,293,-100,IRON,27)
			for j in range(-285,295,18): _line(j,-111,j,-89,STONE,3.2)
		"X":
			_beam(-279,-95,195,-95,IRON,11)
			_beam(-46,-95,-46,126,IRON,11)
		"g":
			_line(-337,0,328,0,Color("#5a493ea6"),49)
			draw_dashed_line(v(-334,0),v(330,0),Color("#d4bb7598"),3,21)
			for j in 4:
				_line(36+j*12,-26,36+j*12,27,WASH,6)
	for part: Array in parts:
		Sites.paint(self,part[0],part[1],part[2],Color.WHITE,part[3],solar_cast)
	if key=="f":
		var sock := v(287,45)
		draw_line(sock,sock+Vector2(32,35),SHADE,6,true)
		draw_circle(sock,9,INK)
		for i in 6:
			var d := Vector2(9,-2)
			draw_line(sock+d*i,sock+d*(i+1),Color("#be6446") if i%2==0 else PALE,16-i*1.8,true)

