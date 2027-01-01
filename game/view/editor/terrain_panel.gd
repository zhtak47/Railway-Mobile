extends RefCounted
const Gen := preload("res://view/editor/terrain_generator.gd")
const Art := preload("res://view/editor/map_art.gd")
const Doc := preload("res://sim/mission/editor_doc.gd")
const GUIDES := ["曲流与林带","峡谷与裸岩","干旱海湾","湖泊与浅滩"]
const TRACK := 1032.0
const WIDTH := 218.0
var active := false
var config := {}
var preview := {}
var art
var keep := true
var compare := false
var slider := ""
var saved_center: Vector2
var saved_zoom: float
var _worker := Thread.new()
var _requested := {}
var _bounds: Vector2
var _dirty := false
var _gate := 0
var _junction := 0
var _delay := 0.0
var _failed := false
var _random := RandomNumberGenerator.new()

func begin(host) -> void:
	saved_center = host.center
	saved_zoom = host.zoom
	host.pan = false
	host.probe = null
	host._fit()
	keep = true
	compare = false
	active = true
	art = Art.new()
	preview = {}
	config = host.doc.get("landform",Gen.defaults("valley" if host.doc.base=="grass" else "coast")).duplicate()
	_request()

func _request() -> void:
	_gate=0
	_junction=0
	compare = false
	_dirty = true
	_failed = false
	_delay = 0.10 if slider!="" else 0.0

# Coalesce quick changes. A finished preview only becomes visible if it
# still matches the controls, including when a map was closed mid-bake.
func process(host, dt: float) -> void:
	if _worker.is_started() and not _worker.is_alive():
		var result: Variant = _worker.wait_to_finish()
		if active and _requested==config and _bounds==Doc.vec(host.doc.map_size):
			_dirty = false
			if result is Dictionary and result.has("image"):
				art.ground.install(config,_bounds,result)
				preview = host.doc.duplicate()
				preview["landform"] = config.duplicate()
				preview.terrain = host.doc.terrain if keep else []
			else:
				_failed = true
			host._refresh()
	if not active or not _dirty or _worker.is_started():return
	_delay -= dt
	if _delay>0:return
	_requested = config.duplicate()
	_bounds = Doc.vec(host.doc.map_size)
	if OS.has_feature("web") and not OS.has_feature("threads"):
		_dirty = false
		var baked: Variant = Gen.bake(_requested,_bounds)
		if baked is Dictionary and baked.has("image"):
			art.ground.install(config,_bounds,baked)
			preview = host.doc.duplicate()
			preview["landform"] = config.duplicate()
			preview.terrain = host.doc.terrain if keep else []
		else:
			_failed = true
		host._refresh()
	elif _worker.start(Gen.bake.bind(_requested,_bounds))!=OK:
		_failed = true
		_dirty = false
		host._refresh()

func stop() -> void:
	if _worker.is_started():_worker.wait_to_finish()

func showing() -> bool:
	return active and not compare and not preview.is_empty()

func close(host) -> void:
	host.pan = false
	host.center = saved_center
	host.zoom = saved_zoom
	active = false
	_dirty = false
	preview = {}
	art = null
	slider = ""
	host._refresh()

func _apply(host) -> void:
	if _dirty or _failed or not showing():return
	host._before()
	host.doc["landform"] = config.duplicate()
	if not keep:host.doc.terrain = []
	host.art = art
	close(host)
	host._commit()
	host._say("已应用  %s    ·    种子 %d    ·    Ctrl + Z 撤销" % [Gen.NAMES[config.preset],config.seed],4)

func _remove(host) -> void:
	host._before()
	host.doc.erase("landform")
	close(host)
	host._commit()
	host._say("已移除生成层，恢复基础地表")

func _seed(value: String,host) -> void:
	if not value.is_valid_int() or int(value)<0 or int(value)>999999999:
		host._text_box("请输入 0 至 999999999 的整数",config.seed,_seed.bind(host),9)
		return
	config.seed = int(value)
	_request()

func slide(x: float) -> void:
	var value := clampi(roundi((x-TRACK)/WIDTH*100.0),0,100)
	if config[slider]!=value:
		config[slider]=value
		_request()

func action(host, token: String) -> void:
	var arg := token.get_slice(":",1)
	match token.get_slice(":",0):
		"preset","reset":
			var id := int(config.seed)
			var auto: bool=config.get("auto_crossings",true)
			config = Gen.defaults(arg if arg!="" else config.preset)
			config.seed = id
			if not auto:config["auto_crossings"]=false
			_request()
		"roll":
			config.seed = _random.randi_range(0,999999999)
			_request()
		"seed":host._text_box("地图种子    ·    0 至 999999999",config.seed,_seed.bind(host),9)
		"slide":
			slider = arg
			slide(host.mouse.x)
		"crossings":
			if config.get("auto_crossings",true):config["auto_crossings"]=false
			else:config.erase("auto_crossings")
			_request()
		"gate","junction":
			if not showing() or _dirty:return
			var signs=art.ground.wayside
			if token=="gate" and not signs.gates.is_empty():
				host.center=signs.gates[_gate%signs.gates.size()].pos
				host.zoom=0.67
				_gate+=1
			if token=="junction" and not signs.junctions.is_empty():
				host.center=signs.junctions[_junction%signs.junctions.size()]
				host.zoom=1.08
				_junction+=1
		"keep":
			keep = not keep
			compare = false
			if not preview.is_empty():preview.terrain = host.doc.terrain if keep else []
		"compare":compare = not compare
		"cancel":close(host)
		"fit":host._fit()
		"zoom":host._zoom(1.3 if int(arg)>0 else 1/1.3,host.MAP.get_center())
		"remove":host._ask("移除生成层，恢复原底图？手绘笔触会保留。",_remove.bind(host),"恢复原底图")
		"apply":
			if compare:
				compare = false
			elif not keep and not host.doc.terrain.is_empty() and not _dirty:
				host._ask("应用新地形并清除 %d 笔手绘地形？" % host.doc.terrain.size(),_apply.bind(host),"清除笔触并应用")
			else:_apply(host)
	host._refresh()

func ui(h) -> void:
	h._box(0,0,1280,107,h.INK)
	h._box(0,0,1280,55,h.PANEL)
	h._box(0,55,192,512,h.PANEL)
	h._box(1004,55,276,512,h.PANEL)
	h._box(0,567,1280,153,h.INK)
	h._box(0,54,1280,1,h.RULE)
	h._box(0,568,1280,1,h.RULE)
	h._btn("cancel","‹  编辑器",12,11,91)
	h._txt("自动地形",123,35,21,h.TEXT,121,0,true)
	h._box(241,15,1,25,h.RULE)
	h._txt(h.doc.title,261,34,17,h.AMBER,403,0,true)
	h._txt("%d × %d    /    %d 轨段    %d 站点" % [h.doc.map_size[0],h.doc.map_size[1],h.doc.edges.size(),h.doc.nodes.size()],815,34,15,h.MUTED,444,2)
	h._txt("地貌类型",15,89,18,h.TEXT,160,0,true)
	h._radar()
	var i:=0
	for key in Gen.NAMES:
		var y:=232+i*80
		var on:bool = key==config.preset
		var rect:=Rect2(12,y,168,71)
		h.hits.append([rect,"preset:"+key])
		h.hud.draw_rect(rect,Color("423226") if on or rect.has_point(h.mouse) else h.TILE)
		h._box(12,y,4,71,h.AMBER if on else h.RULE)
		h._txt("0"+str(i+1),24,y+27,14,h.AMBER if on else h.MUTED,26,0,true)
		h._txt(Gen.NAMES[key],57,y+27,17,h.AMBER if on else h.TEXT,117,0,true)
		h._txt(GUIDES[i],57,y+53,14,h.MUTED,117)
		i+=1
	h._txt("原图对照" if compare else ("生成中…" if _dirty else "地形预览"),207,89,17,h.AMBER if compare or _dirty else h.GREEN,117,0,true)
	h._btn("compare","返回预览" if compare else "对比原图",328,66,100,31,compare)
	if showing() and not _dirty and art.ground.backdrop:
		h._txt("水面约 %d%%" % art.ground.water_percent,446,87,15,h.MUTED,109)
		var signs=art.ground.wayside
		for item in [["gate","道口",signs.gates.size(),555],["junction","道岔",signs.junctions.size(),666]]:
			if item[2]:h._btn(item[0],"%s  %d  ›" % [item[1],item[2]],item[3],66,101,31,false,15)
			else:h._txt("%s  0" % item[1],item[3],87,15,h.MUTED,101,1)
	h._btn("fit","全图",790,66,60,31)
	h._btn("zoom:-1","−",856,66,36,31)
	h._txt("%d%%"%roundi(h.zoom*100),894,87,15,h.TEXT,55,1,true)
	h._btn("zoom:1","+",951,66,36,31)
	h.hud.draw_rect(h.MAP,h.RULE,false,1.5)
	h._txt("地形参数",1021,89,18,h.TEXT,140,0,true)
	h._btn("reset","重置",1190,66,71,31)
	h._box(1020,106,241,1,h.RULE)
	h._txt("地图种子",1022,140,15,h.MUTED)
	h._btn("seed",str(int(config.seed)),1021,152,143,35)
	h._btn("roll","随机",1171,152,90,35,false,16)
	i=0
	for key in Gen.CONTROLS:
		var y:=225.0+i*67
		var v:=int(config[key])
		var box:=Rect2(TRACK-10,y+6,WIDTH+20,32)
		var hot:bool = slider==key or box.has_point(h.mouse)
		h.hits.append([box,"slide:"+key])
		h._txt(Gen.CONTROLS[key],1021,y,16,h.TEXT,137,0,true)
		h._txt(str(v),1190,y,16,h.AMBER,70,2,true)
		h._box(TRACK,y+20,WIDTH,4,h.RULE)
		var dx:=WIDTH*v/100.0
		h._box(TRACK,y+20,dx,4,h.AMBER)
		h.hud.draw_circle(Vector2(TRACK+dx,y+22),8 if hot else 6,h.TEXT if hot else h.AMBER,true,-1,true)
		i+=1
	h._box(1020,475,241,1,h.RULE)
	var auto: bool=config.get("auto_crossings",true)
	h._btn("crossings","✓  自动布置道口" if auto else "仅保留手绘道口",1021,486,240,33,auto)
	if not h.doc.terrain.is_empty():
		h._btn("keep",("✓  保留手绘地形" if keep else "清除手绘地形") + "    %d 笔"%h.doc.terrain.size(),1021,528,240,32,keep)
	else:h._txt("手绘笔刷可继续覆盖底图",1021,550,15,h.MUTED,244)
	h._txt(Gen.NAMES[config.preset],21,611,22,h.TEXT,166,0,true)
	h._txt("种子   %d"%config.seed,21,643,15,h.MUTED,190)
	h._box(204,590,1,62,h.RULE)
	h._txt("生成失败，请重试" if _failed else "铁轨、车站、建筑与剧本保持原位",227,610,17,h.RED if _failed else h.TEXT,458,0,true)
	h._txt("点道口或道岔数量定位，Home 回到全图" if keep else "应用后清除手绘笔触，可撤销",227,643,15,h.MUTED if keep else h.AMBER,462)
	if h.doc.has("landform"):h._btn("remove","恢复原底图",689,600,128,44)
	h._btn("cancel","取消    Esc",833,600,150,44)
	if _dirty or _failed:
		h._box(1000,600,261,44,h.TILE)
		h._txt("计算中…" if _dirty else "请调整参数",1000,628,17,h.MUTED,261,1,true)
	else:h._btn("apply","返回预览" if compare else "应用地形    Enter",1000,600,261,44,true,17)
	h._box(0,684,1280,36,h.PANEL)
	h._txt("拖动滑杆预览    ·    点击种子输入数字    ·    R 随机",16,707,15,h.MUTED,695)
	h._txt("滚轮缩放    中键平移    Home 全图",818,707,14,h.MUTED,444,2)
