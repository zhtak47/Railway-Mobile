extends RefCounted
## Pure JSON document. Gameplay, hit testing and preview use a single rail topology.
const VERSION := 1
const Generator := preload("res://view/editor/terrain_generator.gd")
const DayClock := preload("res://sim/mission/day_clock.gd")
const TASKS := {"reach":"抵达车站", "stop":"停车待命", "pickup":"接挂货车", "drop":"卸下货车", "kill":"消灭敌军", "hold":"驻守车站"}
const WEATHER := ["晴朗","降雨","雾气","扬沙"]
const WHEN := {"time":"开局秒数", "task":"完成目标数", "kills":"击毁敌人数","station":"到达车站"}
const ACTIONS := {"message":"无线电通报", "attack":"派出敌群", "cash":"增减军费", "fuel":"增减燃料", "weather":"天气变化", "win":"任务胜利", "lose":"任务失败"}
const GROUPS := ["nodes","edges","enemies","terrain","props","tasks","events","cars"]
const LIMITS := [350,500,160,6000,1400,80,120,18]

static func vec(point: Array) -> Vector2:
	return Vector2(point[0],point[1])

static func find(rows: Array, id: String) -> Dictionary:
	for item: Dictionary in rows:
		if item.id == id:
			return item
	return {}

static func incident(doc: Dictionary, id: String) -> Array:
	var out := []
	for e: Dictionary in doc.edges:
		if e.from == id or e.to == id:
			out.append(e.id)
	return out

static func rail(doc: Dictionary) -> Dictionary:
	var nodes := []
	for nd: Dictionary in doc.nodes:
		var n := {"id":nd.id, "label":nd.get("label",nd.id), "pos":nd.pos, "trunk":nd.get("trunk",""), "default_branch":nd.get("default_branch",0)}
		var links := incident(doc,n.id)
		n.type = "buffer" if links.size() < 2 else ("pass" if links.size()==2 else "junction")
		if links.size() >= 3:
			n.trunk = n.get("trunk","") if n.get("trunk","") in links else links[0]
			links.erase(n.trunk)
			n.branches = links
			n.default_branch = clampi(int(n.get("default_branch",0)),0,links.size()-1)
		nodes.append(n)
	return {"nodes":nodes, "edges":doc.edges, "snap_endpoints":true,
		"start_hour":float(doc.get("start_hour", DayClock.DEFAULT_START_HOUR)),
		"day_seconds":float(doc.get("day_seconds", DayClock.DEFAULT_DAY_SECONDS))}

static func new_map(template: String) -> Dictionary:
	var salt := template in ["salt","port"]
	var doc := {"version":VERSION,"title":"未命名线路","briefing":"","base":"sand" if salt else "grass",
		"map_size":[6000,3400],"cash":4800,"weather":0,"fuel":100,"time_limit":0,"difficulty":1,"start_hour":12.0,"day_seconds":0.0,"start":"","loco":"loco_saddle","rear":false,
		"nodes":[],"edges":[],"tasks":[],"events":[],"terrain":[],"props":[],"enemies":[],
		"cars":[{"wagon_id":"wagon_1slot","turrets":["turret_cannon"]},{"wagon_id":"wagon_1slot","turrets":["turret_flak"]}]}
	if template=="blank":
		return doc
	if template in ["salt","valley"]:
		var path := "res://data/levels/level_02_salt.json" if salt else "res://data/levels/level_01_grand.json"
		var src: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		doc.title = "海津军港 · 路网" if salt else "松川谷地 · 路网"
		doc.briefing = "原关卡路网，自定义敌情与运输目标。"
		doc.map_size = src.map_size
		if salt:doc.base="salt_original"
		doc.start = "A" if salt else "n_start"
		for n: Dictionary in src.nodes:
			doc.nodes.append({"id":n.id,"label":n.get("label",n.id),"pos":n.pos,"trunk":n.get("trunk",""),"default_branch":0})
		for e: Dictionary in src.edges:
			var pts: Array = e.points
			pts[0] = find(doc.nodes,e.from).pos.duplicate()
			pts[-1] = find(doc.nodes,e.to).pos.duplicate()
			doc.edges.append({"id":e.id,"from":e.from,"to":e.to,"points":pts})
		for n: Dictionary in src.nodes:
			if n.type=="junction":
				var b := incident(doc,n.id)
				b.erase(n.trunk)
				find(doc.nodes,n.id).default_branch = maxi(0,b.find(n.branches[int(n.get("default_branch",0))]))
		for goal in (["B","E","H"] if salt else ["sw_river_split","n_fort_buf"]):
			var n := find(doc.nodes,goal)
			doc.tasks.append(task("reach",goal,"抵达"+str(n.label)))
			doc.props.append(prop("station",n.pos[0],n.pos[1]-160))
		if not salt:_valley(doc,src)
		for unit: Dictionary in src.enemies:
			if unit.has("pos") and not unit.has("trigger_x"):
				doc.enemies.append(enemy(doc,unit.enemy_id,unit.pos))
		return doc
	doc.title = "浦口接驳" if salt else "安川防线"
	doc.briefing = "在中转站停车接货，驶入北线卸货。" if salt else "驶过松河大桥，经北线向前哨运送补给。"
	doc.start = "N1"
	var labels := ["浦口机务段","白盐转运站","北岸货栈","南湾码头"] if salt else ["西川机务段","安川桥头","北岳前哨","南谷铁矿"]
	var positions := [[370,1800],[2520,1800],[5520,930],[5450,2610]]
	for i in 4:
		doc.nodes.append({"id":"N%d"%(i+1),"pos":positions[i],"label":labels[i],"trunk":"E1" if i==1 else "","default_branch":0})
	doc.edges = [{"id":"E1","from":"N1","to":"N2","points":[[370,1800],[2520,1800]]},
		{"id":"E2","from":"N2","to":"N3","points":[[2520,1800],[3040,1620],[3990,1010],[4640,930],[5520,930]]},
		{"id":"E3","from":"N2","to":"N4","points":[[2520,1800],[3150,1980],[4130,2530],[4670,2610],[5450,2610]]}]
	var rng := RandomNumberGenerator.new()
	rng.seed = 317
	for i in range(20):
		var x := rng.randi_range(100,5900)
		var y := rng.randi_range(100,3150)
		doc.terrain.append({"kind":"salt" if salt else "earth","pos":[x,y],"radius":rng.randi_range(180,510)})
	for i in range(26):
		var y := i*136
		doc.terrain.append({"kind":"water","pos":[int(1710+sin(y*.002)*160),y],"radius":225 if salt else 155})
	for site in [[750,1810],[4920,930],[4880,2600],[2430,1810]]:
		for j in range(-2,3):
			doc.terrain.append({"kind":"concrete" if salt else "ballast","pos":[site[0]+j*130,site[1]],"radius":253})
	for i in 52:
		var x := rng.randi_range(135,5870)
		var y := rng.randi_range(90,3270)
		if x<1410 or x>2030:
			if (x<3100 and abs(y-1800)>430) or (x>=3100 and (y<570 or y>2990)):
				doc.props.append(prop("rock" if salt else "grove",x,y,rng.randi_range(0,359),rng.randf_range(0.8,1.5)))
	for item in [["bridge",1645,1800],["station",760,1640],["shed",485,2020],["tanks",1110,1990],["warehouse",2390,1610],["crates",2660,1990],["truck",2780,1990],["radio",4900,655],["platform",4970,1070],["warehouse",5300,730],["crane",4890,2400],["factory" if salt else "mine",5200,2850],["tanks",4760,2840],["bunker",3700,795]]:
		doc.props.append(prop(item[0],item[1],item[2]))
	for item in [["enemy_jeep",[3060,1440]],["enemy_gun_truck",[4150,1400]],["enemy_bunker",[4260,2200]]]:
		doc.enemies.append(enemy(doc,item[0],item[1]))
	doc.enemies[1].group = 1
	doc.tasks = [task("pickup" if salt else "reach","N2",("停车接货" if salt else "通过安川桥头")),task("drop" if salt else "reach","N3","北岸卸货" if salt else "抵达北岳前哨")]
	doc.events = [{"when":"task","at":1,"action":"attack","value":1,"text":"前方出现武装卡车，注意北线。"}]
	return doc

static func next_id(rows: Array, prefix: String) -> String:
	var i := rows.size()+1
	while not find(rows,prefix+str(i)).is_empty():
		i += 1
	return prefix+str(i)

static func prop(kind:String,x:float,y:float,rotation:=0.0,scale:=1.0) -> Dictionary:
	return {"kind":kind,"pos":[x,y],"rotation":rotation,"scale":scale}

static func enemy(doc:Dictionary,kind:String,point:Array) -> Dictionary:
	return {"kind":kind,"id":next_id(doc.enemies,"U"),"pos":point,"delay":0,"group":0}

static func task(kind:String,id:String,label:String) -> Dictionary:
	return {"kind":kind,"node":id,"label":label,"value":5 if kind=="hold" else 1,"reward":300}

# Project the authored valley survey into editable stamps and individual buildings.
static func _valley(doc:Dictionary,src:Dictionary)->void:
	var extent:=vec(doc.map_size)
	var rng:=RandomNumberGenerator.new()
	rng.seed=23186
	for region in src.terrain.patches:
		var ellipse:Array=region.ellipse
		var kind:String={"forest":"woods","rocky_crater":"rock","sand_hill":"sand"}[region.kind]
		for i in 22:
			var v:=Vector2.from_angle(rng.randf_range(0,TAU))*sqrt(rng.randf())
			var p:Vector2=Vector2(ellipse[0],ellipse[1])+v*Vector2(ellipse[2],ellipse[3])
			if not Rect2(Vector2.ZERO,extent).has_point(p):continue
			doc.terrain.append({"kind":kind,"pos":[p.x,p.y],"radius":rng.randi_range(230,600)})
			if kind!="sand" and i%2==0:
				doc.props.append(prop("grove" if kind=="woods" else "rock",p.x,p.y,rng.randi_range(0,359),1.5))
	for water in src.terrain.rivers:
		for j in range(1,water.points.size()):
			var a:=vec(water.points[j-1])
			var b:=vec(water.points[j])
			var count:=ceili(a.distance_to(b)/(water.width*.15))
			for step in count+1:
				var point:=a.lerp(b,float(step)/count)
				doc.terrain.append({"kind":"water","pos":[point.x,point.y],"radius":water.width*.63})
	var survey:=SimTrackGraph.new()
	survey.build_from_level(rail(doc))
	for span in src.terrain.bridges:
		var s:Array=span.s_range
		var point:=survey.sample_raw_edge(span.edge_id,(s[0]+s[1])*.5)
		doc.props.append(prop("bridge",point.pos.x,point.pos.y,rad_to_deg(point.angle),(s[1]-s[0])/850.0))
	var landmarks:={"camp":"tents","station":"station","depot":"warehouse","fort":"bunker","yard":"tanks","mill":"silo","mine":"mine","dock":"wharf","tower":"tower","factory":"factory","farm":"farmhouse","airfield":"hangar"}
	for site in src.landmarks:
		if not landmarks.has(site.kind):continue
		var at:=survey.sample_raw_edge(site.edge_id,site.s)
		var side:=Vector2.from_angle(at.angle+PI/2)*float(site.side)
		var place:Vector2=(at.pos+side*205).clamp(Vector2.ZERO,extent)
		doc.props.append(prop(landmarks[site.kind],place.x,place.y,rad_to_deg(at.angle),1.28))

# Check external data before accessing typed fields or constructing splines.
static func _n(v: Variant,lo: float,hi: float) -> bool:
	return (v is float or v is int) and is_finite(v) and v>=lo and v<=hi

static func _str(v: Variant,limit:=64) -> bool:
	return v is String and v.length()<=limit and not v.contains("\n") and not v.contains("\r")

static func _point(p: Variant,extent: Array) -> bool:
	return p is Array and p.size()==2 and _n(p[0],0,extent[0]) and _n(p[1],0,extent[1])

static func validate(d: Dictionary,bundle: Dictionary,terrains: Dictionary,scenery: Dictionary) -> String:
	if not _n(d.get("version"),VERSION,VERSION) or not _str(d.get("title"),40) or not _str(d.get("briefing"),160) or not _str(d.get("start")):
		return "地图版本或标题无效"
	if d.has("landform") and not Generator.valid(d.landform):
		return "自动地形的种子、版本或参数无效"
	var extent: Variant = d.get("map_size")
	if not _point(extent,[100000,50000]) or extent[0]<1200 or extent[1]<800 or not _str(d.get("base")) or d.base not in ["grass","sand","salt_original"]:
		return "地图尺寸或地表无效"
	if not _n(d.get("cash"),0,9999999) or not _n(d.get("difficulty"),0,2) or not _n(d.get("time_limit"),0,86400) or not d.get("rear") is bool or not _str(d.get("loco")) or not bundle.locos.has(d.loco):
		return "开局参数错误"
	if not _n(d.get("weather",0),0,3) or not _n(d.get("fuel",100),1,100):return "天气或能源设置无效"
	var day_error := DayClock.validate_config(d.get("start_hour", DayClock.DEFAULT_START_HOUR), d.get("day_seconds", DayClock.DEFAULT_DAY_SECONDS))
	if not day_error.is_empty():return "日时设置无效：" + day_error
	for i in GROUPS.size():
		var key: String = GROUPS[i]
		if not d.get(key) is Array or d[key].size()>LIMITS[i]:
			return "缺少数据或超出数量上限 · "+key
		var ids := {}
		for item in d[key]:
			if not item is Dictionary:
				return "记录无效 · "+key
			if key in ["nodes","edges","enemies"]:
				if not _str(item.get("id")) or item.id.is_empty() or ids.has(item.id):
					return "编号为空或重复 · "+key
				ids[item.id] = true
			if key in ["nodes","terrain","props","enemies"] and not _point(item.get("pos"),extent):
				return "坐标超出地图 · "+key
			if key in ["tasks","terrain","props","enemies"] and not _str(item.get("kind")):
				return "未知项目类型"
	for n in d.nodes:
		if not _str(n.get("label")) or not _str(n.get("trunk")) or not _n(n.get("default_branch"),0,20):
			return "站点数据不全"
	var distance := 0.0
	for e in d.edges:
		if not _str(e.get("from")) or not _str(e.get("to")) or e.from==e.to or not e.get("points") is Array or e.points.size()<2 or e.points.size()>512:
			return "轨道端点或控制点无效"
		var a := find(d.nodes,e.from)
		var b := find(d.nodes,e.to)
		if a.is_empty() or b.is_empty():
			return "找不到轨道两端车站"
		for j in e.points.size():
			if not _point(e.points[j],extent):
				return "轨道坐标越界"
			if j:
				distance += vec(e.points[j-1]).distance_to(vec(e.points[j]))
		if not vec(e.points[0]).is_equal_approx(vec(a.pos)) or not vec(e.points[-1]).is_equal_approx(vec(b.pos)) or distance>1500000:
			return "轨道端点错位或路网过长"
	for item in d.terrain:
		if not terrains.has(item.kind) or not _n(item.get("radius"),10,2000):
			return "地形笔刷无效"
	for item in d.props:
		if not scenery.has(item.kind) or not _n(item.get("rotation"),-360,360) or not _n(item.get("scale"),0.15,6):
			return "场景素材无效"
	for e in d.enemies:
		if not bundle.enemies.has(e.kind) or not _n(e.get("delay"),0,86400) or not _n(e.get("group"),0,99):
			return "敌军型号或出场条件无效"
	for car in d.cars:
		if not _str(car.get("wagon_id")) or not bundle.wagons.has(car.wagon_id) or not car.get("turrets") is Array or car.turrets.size()>3:
			return "车厢数据不全"
		for t in car.turrets:
			if not _str(t) or (t!="" and not bundle.turrets.has(t)):
				return "未知炮塔型号"
	for task_row in d.tasks:
		if not TASKS.has(task_row.kind) or not _str(task_row.get("node")) or not _str(task_row.get("label")) or not _n(task_row.get("value"),1,86400) or not _n(task_row.get("reward"),0,9999999):
			return "任务数据无效"
	for event in d.events:
		if not _str(event.get("when")) or not WHEN.has(event.when) or not _str(event.get("action")) or not ACTIONS.has(event.action) or not _n(event.get("at"),0,86400) or not _n(event.get("value"),-9999999,9999999) or not _str(event.get("text"),120):
			return "触发器数据无效"
		if not _str(event.get("station","")):return "触发车站无效"
		if event.action=="weather" and not _n(event.value,0,3):return "天气超出范围"
	return ""
