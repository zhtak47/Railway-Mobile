extends RefCounted

# The preview follows the map selected in the garage. The live simulation
# still refers to the last trip until the player actually departs.
const Kit := preload("res://view/battle/field_kit.gd")
const HORIZON := preload("res://assets/field/mission_valley.png")
const MAP := Rect2(55,286,609,138)
const TRACK := Rect2(76,301,566,106)
const INK := Color("#101d29")
const PAPER := Color("#f8f6ed")
const MUTED := Color("#b0c5cf")
const SKY := Color("#82c6e2")
const GOLD := Kit.GOLD
const AREAS := ["西段警戒","全线布防","长途联运"]
const CODES := ["D","P","F"]
const STOPS := ["西南折返线","浦山储油站","三峰基地"]
const SECTIONS := [["e_west_loop"],["e_yard_entry","e_yard_lead_2","e_yard_t2"],["e_fort_line"]]
const LOOP_COLOR := Color("#72d4b3")

var stop := 0
var _source := ""
var _lines := {}
var _rivers: Array[PackedVector2Array] = []
var _pins: Array[Vector2] = []


func setup(c: Control) -> void:
	c._button("brief_west",AREAS[0],Rect2(744,443,151,43),c._choose_corridor.bind(false))
	c._button("brief_all",AREAS[1],Rect2(904,443,151,43),c._choose_corridor.bind(true))
	c._button("brief_long",AREAS[2],Rect2(1064,443,151,43),c._choose_corridor.bind(true,true))
	c._button("brief_resume","继续联运",Rect2(795,651,167,45),c.ctrl.resume_haul)
	c._button("brief_done","返回整备库",Rect2(1009,651,206,45),c.show_briefing.bind(false))
	c._button("brief_intel","查看敌情    ›",Rect2(1039,555,176,48),c._brief_page.bind(true))
	c.buttons.brief_intel.tooltip_text = "查看与切换敌情编组    I"
	c._button("brief_overview","‹    返回任务简报",Rect2(1034,18,190,46),c._brief_page.bind(false))
	for i in 4:
		c._button("brief_diff%d" % i,SimulationWorld.DIFFICULTIES[i].name,Rect2(744+i*120,286,111,43),c._choose_difficulty.bind(i))
	for i in 8:
		c._button("brief_pack%d" % i,"%02d" % (i+1),Rect2(320+i*81,73,70,40),c._choose_pack.bind(i))
	for i in 3:
		var b: Button = c._button("brief_stop%d"%i,"",Rect2(55,439+i*57,609,54),stop_at.bind(c,i))
		b.accessibility_name = CODES[i]+"  "+STOPS[i]
		var marker: Button = c._button("brief_pin%d"%i,"",Rect2(0,0,36,36),stop_at.bind(c,i))
		marker.accessibility_name = "地图  "+STOPS[i]
		marker.tooltip_text = STOPS[i]


func stop_at(c: Control, index: int) -> void:
	stop = index
	c.queue_redraw()


func prepare(c: Control) -> void:
	stop = 0
	var source: String = c.ctrl.GRAND if c.ctrl.grand_map else c.ctrl.CLASSIC
	if source != _source:
		_build_route(source)
	for i in 3:
		c.buttons["brief_pin%d"%i].position = _pins[i]-Vector2(18,18)
		c.buttons["brief_stop%d"%i].accessibility_description = _action(c,i)


func _build_route(source: String) -> void:
	_source = source
	_lines.clear()
	_rivers.clear()
	var level: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(source))
	var factor := TRACK.size / Vector2(level.map_size[0],level.map_size[1])
	var graph := SimTrackGraph.new()
	graph.build_from_level(level)
	if level.get("grand",false):
		# Build both branches in the private preview graph. Selecting a mode only
		# changes their visibility and does not touch live turnouts or job state.
		SimulationWorld.ReturnLines.install({"graph":graph,"bundle":{"level":level},"combat_stats":{}})
	for edge: Dictionary in graph.edges.values():
		var points := PackedVector2Array()
		for point: Vector2 in edge.pts:
			var projected := TRACK.position + point * factor
			if points.is_empty() or points[-1].distance_squared_to(projected)>6.0:
				points.append(projected)
		var endpoint: Vector2 = TRACK.position + edge.pts[-1] * factor
		if not points[-1].is_equal_approx(endpoint):
			points.append(endpoint)
		_lines[edge.id] = points
	var streams: Array = level.terrain.get("rivers",[])
	if streams.is_empty():
		var river: Dictionary = level.terrain.river
		streams = [{"points":[[river.top_x,0],[river.bottom_x,level.map_size[1]]]}]
	for river in streams:
		var path := PackedVector2Array()
		for xy in river.points:
			path.append(TRACK.position + Vector2(xy[0],xy[1]) * factor)
		path[0].y = MAP.position.y
		path[-1].y = MAP.end.y
		_rivers.append(path)
	# The west loop and oil siding can be approached in either direction.
	# Use a point along each ordered zone, not the train's current position.
	_pins = [_lines.e_west_loop[0],_lines.e_yard_t2[0],_lines.e_fort_line[-1]]
	for zone: Dictionary in level.zones:
		if zone.id not in ["z_pax_drop","z_oil_yard"]:
			continue
		var midpoint: float = (zone.s_range[0]+zone.s_range[1])*0.5
		var location: Vector2 = graph.sample_raw_edge(zone.edge_id,midpoint).pos
		_pins[0 if zone.id == "z_pax_drop" else 1] = TRACK.position + location * factor


static func _action(c: Control, i: int) -> String:
	match i:
		0: return "提前制动，客车中心停在标线内，按 E 交客。" if c.ctrl.grand_map and not c.ctrl.chapter_active() else "驶入站区，客车会自动摘下。"
		1: return "在油库 2 道接挂油罐车，不超过 %d km/h。" % c._pickup_limit()
		_: return "带上油罐车，以低于 50 km/h 的速度靠上止挡。"


func draw(c: Control) -> void:
	if c.brief_intel:
		_intel(c)
		return
	_header(c)
	_route(c)
	_choices(c)
	Kit.beam(c,Rect2(0,635,1280,85))
	c._text(_tip(),55,680,17,MUTED)
	if c.buttons.brief_resume.visible:
		c.draw_rect(c.buttons.brief_resume.get_rect(),Color("#25465a"))


func _header(c: Control) -> void:
	var panorama := Rect2(0,0,1280,229)
	var crop := HORIZON.get_size()
	crop.y = crop.x * panorama.size.y / panorama.size.x
	c.draw_texture_rect_region(HORIZON,panorama,Rect2(Vector2(0,HORIZON.get_height()*0.49-crop.y*0.5),crop))
	Kit.gradient(c,Rect2(0,0,1280,80),Color("#07121cc9"),Color("#07121c00"))
	Kit.gradient(c,Rect2(0,117,1280,112),Color("#10192200"),Color("#101922"))
	c._text("任务简报",55,46,19,PAPER,-1,HORIZONTAL_ALIGNMENT_LEFT,true)
	var chosen: String = c.ctrl.planned_pledge
	if not chosen.is_empty():
		var why: String = c.ctrl.pledge_block(chosen)
		var offer: Dictionary = c.ctrl.Agreements.offer(chosen)
		var line := "%s    %s" % [offer.name, offer.goal] if why.is_empty() else "约定暂停    "+why
		c._text(line,211,46,17,PAPER,690,HORIZONTAL_ALIGNMENT_CENTER,true)
	else:
		c._text("亚洲同盟（中俄朝）    /    敌军  太平洋阵线（美日韩）",211,46,17,PAPER,690,HORIZONTAL_ALIGNMENT_CENTER,true)
	c._text("松川谷地" if c.ctrl.grand_map else "鹤原支线",966,46,19,PAPER,249,HORIZONTAL_ALIGNMENT_RIGHT,true)
	var active: bool = c.ctrl.chapter_active()
	var chapter: Dictionary = c.ctrl.Chapters.chapter(c.ctrl.planned_chapter)
	var name := "三峰油料抢运" if not active else "第 %d 章    %s" % [c.ctrl.planned_chapter,chapter.title]
	var task := "先把乘客送到西南折返线，再从储油站接上油罐车，送往三峰基地。"
	if active:
		task = chapter.a + "   /   " + chapter.b
	elif c.ctrl.planned_chapter:
		task = "战役暂停。回整备库按 B 重新选择章节，或按当前配置自由运输。"
	c._text(name,54,184,35,PAPER,-1,HORIZONTAL_ALIGNMENT_LEFT,true)
	c._text(task,56,216,16 if active else 17,PAPER,820 if active else 660)
	if c.ctrl.grand_map and not active:
		c._text(c.sim.weather.OUTLOOK,719,216,16,MUTED,495,HORIZONTAL_ALIGNMENT_RIGHT)


func _route(c: Control) -> void:
	c._text("行车路线",55,269,22,PAPER,-1,HORIZONTAL_ALIGNMENT_LEFT,true)
	c._text("点选站点查看提示",412,268,15,MUTED,250,HORIZONTAL_ALIGNMENT_RIGHT)
	c.draw_rect(MAP,Color("#1b3040"))
	for river in _rivers:
		c.draw_polyline(river,Color("#315b73"),9,true)
	if c.ctrl.grand_map and c.long_haul:
		c.draw_line(Vector2(188,261),Vector2(214,261),LOOP_COLOR,2.5,true)
		c._text("联络线",223,267,15,LOOP_COLOR)
	for key: String in _lines:
		if key.begins_with("e_return_"):
			if c.long_haul:
				c.draw_polyline(_lines[key],LOOP_COLOR,2.2,true)
			continue
		var focus: bool = key in SECTIONS[stop]
		c.draw_polyline(_lines[key],GOLD if focus else Color("#7a9eb2"),3.4 if focus else 1.8,true)
	var origin: Vector2 = _lines.e_start[0]
	c.draw_circle(origin,5,PAPER,true,-1,true)
	c._text("出发",65,origin.y-11,13,MUTED)
	for i in 3:
		var active := i == stop
		var marker: Button = c.buttons["brief_pin%d"%i]
		var row: Button = c.buttons["brief_stop%d"%i]
		var box := row.get_rect()
		var hot := marker.is_hovered() or row.is_hovered()
		var tint := GOLD if active else (PAPER if hot else SKY)
		c.draw_circle(_pins[i],19 if active else 16,INK,true,-1,true)
		c.draw_circle(_pins[i],15 if active else 12,tint,true,-1,true)
		c._text(CODES[i],_pins[i].x-15,_pins[i].y+6,16,INK,30,HORIZONTAL_ALIGNMENT_CENTER,true)
		if active:
			c.draw_rect(box,Color("#1c303d"))
			c.draw_rect(Rect2(box.position.x,box.position.y,3,box.size.y),GOLD)
		var y := box.position.y+33
		c._text(CODES[i],73,y,18,tint,-1,HORIZONTAL_ALIGNMENT_LEFT,true)
		c._text(STOPS[i],111,y,18,PAPER,-1,HORIZONTAL_ALIGNMENT_LEFT,true)
		c._text(_action(c,i),252,y,16,PAPER if active else MUTED,409)


func _tip() -> String:
	return ["看客车位置。卸客后可按 H 增挂车辆。","停车后按 E 接挂。按 R 倒出储油站，退过道岔后改线。","大图轻挂与签收均 ≤22，油罐耐久 ≥75% 奖 $360。"][stop]


func _choices(c: Control) -> void:
	c._text("任务难度",744,269,22,PAPER,-1,HORIZONTAL_ALIGNMENT_LEFT,true)
	var diff: Dictionary = SimulationWorld.DIFFICULTIES[c.difficulty_index]
	c._text("每批增援 %d 个单位，间隔 %s 秒。" % [diff.size,String.num(diff.interval,2)],744,360,16,MUTED)
	if c.ctrl.grand_map:
		c._text("沿线部署",744,425,22,PAPER,-1,HORIZONTAL_ALIGNMENT_LEFT,true)
		var desc := "只有西段预先部署了守军。"
		if c.long_haul:
			desc = "按 Tab 查看联络线和附加条款。退出时只保留一份联运存档。"
		elif c.full_corridor:
			desc = "沿线均有守军。侦察车发现列车 5 秒后发出警报。"
		c._text(desc,744,518,16,MUTED,478)
	else:
		c._text("过河路线",744,425,22,PAPER,-1,HORIZONTAL_ALIGNMENT_LEFT,true)
		c._text("北桥守军密集，走南桥可在途中抢修。",744,467,17,MUTED)
	c.draw_line(Vector2(744,540),Vector2(1215,540),Color("#314451"),1)
	c._text("敌情编组    %02d" % (c.variant+1),745,586,18,PAPER)
	c.draw_rect(c.buttons.brief_intel.get_rect(),Color("#25465a"))


func _intel(c: Control) -> void:
	c._text("敌情编组",55,49,28,PAPER,-1,HORIZONTAL_ALIGNMENT_LEFT,true)
	c._text("滚轮或 ← → 切换编组",55,101,16,MUTED)
	c.draw_rect(c.buttons.brief_overview.get_rect(),Color("#25465a"))
	var ids: Array = c.enemy_pack()
	for i in ids.size():
		c._draw_enemy_card(ids[i],94+(i%2)*619,121+(i/2)*128)
	var diff: Dictionary = SimulationWorld.DIFFICULTIES[c.difficulty_index]
	Kit.beam(c,Rect2(0,653,1280,67))
	c._text("%s    ·    每批增援 %d 个单位    ·    增援间隔 %s 秒    ·    开火间隔 ×%s" % [diff.name,diff.size,String.num(diff.interval,2),String.num(diff.reload,2)],55,693,17,PAPER)
	c._text("Esc  返回简报",970,693,16,MUTED,245,HORIZONTAL_ALIGNMENT_RIGHT)

