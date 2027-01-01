extends RefCounted

# 第二关场区布置入口：站锚点与 A 画面中心（节点东 685）只在这里定义。
# 辅助场区沿可见线路朝向布置。主站保留原有轨道与建筑，交接状态由 salt_shift 绘制。
const Terminal := preload("res://view/battle/salt_terminal.gd")
const District := preload("res://view/battle/salt_industry.gd")
const Yards := preload("res://view/battle/salt_yards.gd")
const SITES := {
	"W": [138,346,"gate","water","boiler","barrier"],
	"Y": [-46,-316,"silo","stores","sacks","lift"],
	"X": [46,314,"radio","tower","van","barrier"],
	"L": [-274,-274,"cabin","shed","logs","ties"],
	"K": [0,310,"mine","shed","coal","truck"],
	"T": [334,-91,"mast","cabin","car","crates"],
	"I": [333,46,"shed","yard","lift","bags"],
	"O": [46,316,"garage","boiler","scrap","ties"],
	"J": [0,-316,"tower","radio","tent","van"],
	"U": [-91,326,"boiler","water","cistern","truck"],
	"G": [274,274,"farmhouse","cottage","logs","sacks"],
	"g": [0,321,"shops","tiles","car","sacks"],
	"o": [-91,-326,"bunker","tower","bags","tent"],
	"f": [0,310,"hangar","plane","fuel","mast"],
	"R": [334,-46,"block","roof","truck","crates"],
	"B2": [46,318,"wharf","crane","ties","logs"],
	"z": [138,329,"gate","block","barrier","van"],
	"Q": [0,-311,"stores","crane","crates","lift"]
}

const LOADERS := {
	"21": [["oil21",278,-169,300]],
	"24": [["oil24",264,170,300]]
}


# 仍由 salt_wayside 绘制设备的站（E 清泉站 / F 龙浦库）。
# E 的 water 南罐从 238 缩到 200，让出给水管下沿；其余条目保持原值。
const YARDS := {
	"E": [
		["boiler",-478,-352,178],["water",-258,-340,183],["cistern",-63,-344,131],
		["station",177,-352,215],["crates",387,-312,87],["medic",563,-337,156],
		["van",795,-324,126],["fuel",992,-337,123],["water",-398,281,163],
		["cistern",-176,245,176],["water",99,240,200],["truck",339,218,141],
		["sacks",484,245,90],["station",705,240,211],["medic",930,251,155]
	],
	"F": [
		["silo",-887,-278,183],["tanks",-645,-274,199],["tanks",-402,-274,199],
		["cistern",-163,-236,164],["fuel",31,-245,122],["truck",223,-261,133],
		["boiler",-107,307,168],["fuel",75,264,113],["relay",323,290,255],
		["cistern",578,287,162],["crates",756,312,108]
	]
}

# 场地铺装范围（站锚点相对坐标）。F 另有一块南带，见 place。
const SLABS := {
	"A": Rect2(-1040,-656,2060,1260),
	"B": Rect2(-1040,-476,2060,904),
	"C": Rect2(-1040,-476,2060,904),
	"D": Rect2(-1040,-476,2060,904),
	"E": Rect2(-646,-497,1820,935),
	"F": Rect2(-1096,-457,1535,399),
	"H": Rect2(-1250,-552,1784,1098)
}
const HUBS := ["A","B","C","D","E","F","H"]


static func place(host, sim) -> void:
	for id: String in LOADERS:
		var end: Vector2 = sim.graph.nodes[id].pos
		host.stations[id] = end
		for part: Array in LOADERS[id]:
			var center := end+Vector2(part[1],part[2])
			host.stain(center,"spill",part[3]*1.12)
			host.fixture(center,part[0],part[3])
	Terminal.place(host,sim.graph.nodes.F.pos)
	# 七大站（A/B/C/D/E/F/H）的铺装与预留：必须放在 salt_wayside 生成植被和电杆之前。
	var anchors := {}
	for id: String in HUBS:
		var p: Vector2 = sim.graph.nodes[id].pos
		if id == "A":
			p.x += 685.0
		anchors[id] = p
		if id in ["A","B","C","D","E"]:
			host.stations[id] = p
		var slab: Rect2 = SLABS[id]
		host.apron(Rect2(p+slab.position,slab.size))
		if id == "F":
			host.apron(Rect2(p+Vector2(-260,114),Vector2(1160,351)))
			host.ruts(p+Vector2(-1118,-133),p+Vector2(305,-153),66)
			host.reserve(p+Vector2(951,27),Vector2(1194,1190))
		if id == "A":
			# 两道门外的转角也避开随机灌木、电杆和碎石。
			host.reserve(p, Vector2(2440,1340))
			host.reserve(p + Vector2(-900,-845),Vector2(126,460))
			host.reserve(p + Vector2(700,742),Vector2(130,245))
		else:
			host.reserve(p,Vector2(2440,1060))
	# E/F 的既有设备仍由 salt_wayside 绘制（污渍、车位、图集）；A/B/C/D/H 不再走这里。
	for id: String in YARDS:
		var base: Vector2 = anchors[id]
		for piece: Array in YARDS[id]:
			var q := base+Vector2(piece[1],piece[2])
			if piece[0] in ["garage","tanks","cistern","boiler","coal","water","scrap"]:
				host.stain(q,"spill" if piece[0] in ["tanks","cistern","boiler"] else "ash",piece[3]*1.42)
			if piece[0] in ["truck","van","lift","car","medic","ties"]:
				host.bay(q,Vector2(piece[3]+21,153 if piece[0]=="medic" else 99))
		for piece: Array in YARDS[id]:
			host.fixture(base+Vector2(piece[1],piece[2]),piece[0],piece[3])
	# A 的继电器机身和导向钢缆线由 salt_wayside 保留；salt_yards 只在四周做围护。
	var relay: Vector2 = anchors["A"]+Yards.A_RELAY
	host.fixture(relay,"relay",Yards.A_RELAY_WIDTH)
	host.winches.append([relay, anchors["A"].y-226.0])
	for id: String in SITES:
		var cell := District.new()
		cell.name = "District_"+id
		cell.z_index = -1
		cell.setup(host,sim.graph,id,SITES[id])
		host.add_child(cell)
	# 最后挂载新层：salt_yards.setup 挂到 host 下（相对 z=-1），自己创建每站静态块与动效块。
	var yards := Yards.new()
	yards.name = "SaltYards"
	host.add_child(yards)
	yards.setup(anchors,host.stock)
