extends Control
const Doc:=preload("res://sim/mission/editor_doc.gd")
const Rail:=preload("res://view/editor/rail_tools.gd")
const Art:=preload("res://view/editor/map_art.gd")
const Free:=preload("res://sim/train/free_run.gd")
const World:=preload("res://view/editor/drive.gd")
const Kit:=preload("res://view/battle/field_kit.gd")
const DayColors:=preload("res://view/battle/day_colors.gd")
const HOUR_BAR:=Rect2(210,617,648,30)
const MAP:=Rect2(192,107,812,460)
const RADAR:=Rect2(14,107,164,104)
const TOOLS:=["选择与移动","画地形","铺轨","车站与道岔","建筑与景物","部署敌军","任务链","触发器","初始编组","剧本设置"]
const HINTS:=["拖动对象或选中轨道的控制点，双击轨道增加弯点","拖动涂抹    [ ] 改笔径    右键擦除","点起点后连续铺轨，Shift 加弯点，右键收笔","点轨道增设车站，接入第三条线自动成岔","点击放置    R 旋转    [ ] 调整大小","选下方单位部署，再设延时或触发组","点车站追加目标，按从左到右的顺序执行","条件满足时执行一次，可配合敌军分组使用","点击车厢改装，配发费用不扣开局军费","拖动色带预览日照，点时钟输入准确时刻。整日时长与剧本时限分开设置。"]
const INK:=Kit.INK
const PANEL:=Color("121c24")
const TILE:=Color("22323d")
const RULE:=Color("465764")
const TEXT:=Kit.PAPER
const MUTED:=Kit.MUTED
const GREEN:=Kit.LIME
const AMBER:=Kit.GOLD
const RED:=Kit.WARNING


const TEMPLATES:={"river":"安川防线    ·    交战教学","port":"浦口接驳    ·    接货卸货","blank":"空白地图    ·    自由铺轨","valley":"松川谷地    ·    24 站原路网","salt":"海津军港    ·    78 站原路网"}
var game
var catalog:Dictionary
var doc:Dictionary
const storage:=preload("res://sim/mission/editor_library.gd")
var slot:=""
var sheet:=Control.new()
var terrain_view:=Control.new()
var day_preview:=preload("res://view/battle/day_layer.gd").new()
var board:=Control.new()
var hud:=Control.new()
var edit:=LineEdit.new()
var graph:SimTrackGraph
var art:=Art.new()
var generator:=preload("res://view/editor/terrain_panel.gd").new()
var probe
var drive
var tools:=0
var terrain:="water"
var prop:="station"
var hostile:="enemy_jeep"
var rotation_deg:=0.0
var factor:=1.0
var brush:=180.0
var other_brush:=48.0
var group:=0
var selected:=""
var idx:=-1
var anchor:=""
var via:=[]
var center:=Vector2.ZERO
var zoom:=.135
var mouse:=Vector2.ZERO
var pan:=false
var drag:=""
var moving:=-1
var grid:=false
var magnet:=true
var hits:=[]
var issues:=[]
var page:=0
var undo:=[]
var redo:=[]
var previous:Dictionary
var dirty:=false
var message:=""
var note_time:=0.0
var popup:=""
var choices:=[]
var caption:=""
var callback:Callable
var page2:=0
var original_sheets:=[]
var atlas:SpriteAtlasCache
var last_stamp:=Vector2.INF
var saved_mode:int
var autosave_delay:=-1.0
var owns_draft:=false
var invalid_nodes:={}
var invalid_rails:={}
const Save:=preload("res://sim/mission/haul_save.gd")
const RECOVERY:="user://rail_workshop_recovery.json"

func _init()->void:
	sheet.add_child(terrain_view)
	sheet.add_child(day_preview)

func setup(host)->void:
	game=host
	atlas=game.atlas
	original_sheets=atlas.unit_sheets.keys()
	catalog=SimDataLoader.load_bundle()
	saved_mode=game.process_mode
	game.process_mode=PROCESS_MODE_DISABLED
	game.world.hide()
	game.cockpit_hud.hide()
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter=MOUSE_FILTER_STOP
	add_child(sheet)
	sheet.size=Vector2(1280,720)
	resized.connect(_layout)
	_layout()
	for layer in [terrain_view,day_preview]:
		layer.position=MAP.position
		layer.size=MAP.size
		layer.mouse_filter=MOUSE_FILTER_IGNORE
	terrain_view.clip_contents=true
	terrain_view.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	terrain_view.draw.connect(_terrain)
	day_preview.z_index=0
	sheet.add_child(board)
	board.position=MAP.position
	board.size=MAP.size
	board.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	board.clip_contents=true
	board.draw.connect(_map)
	sheet.add_child(hud)
	hud.size=sheet.size
	hud.draw.connect(_ui)
	sheet.add_child(edit)
	edit.hide()
	edit.position=Vector2(375,330)
	edit.size=Vector2(530,42)
	edit.add_theme_font_override("font",Kit.font())
	edit.add_theme_font_size_override("font_size",19)
	edit.placeholder_text="输入内容，按 Enter 确认"
	edit.text_submitted.connect(_submit)
	_replace(Doc.new_map("river"),"")
	if Save.recover(RECOVERY) and FileAccess.file_exists(RECOVERY):
		_ask("恢复草稿？跳过后再编辑，旧稿会另存至地图库。",_recover,"恢复草稿")

func _layout()->void:
	sheet.position=((size-sheet.size)*.5).round()
	queue_redraw()

func _draw()->void:
	draw_rect(Rect2(Vector2.ZERO,size),INK)

func _exit_tree()->void:
	generator.stop()
	if dirty:_backup()

func _exit()->void:
	if dirty:
		_ask("放弃未保存改动并返回主菜单？",_leave,"放弃改动")
	else:_leave()

func _leave()->void:
	dirty=false
	_clear_recovery()
	for id in atlas.unit_sheets.keys():
		if id not in original_sheets:atlas.unit_sheets.erase(id)
	game.process_mode=saved_mode
	game.world.visible=not game.in_garage
	game.cockpit_hud.show()
	game.show_title("editor")
	get_parent().queue_free()

func _process(dt:float)->void:
	generator.process(self,dt)
	if drive:return
	if autosave_delay>0 and drag=="":
		autosave_delay-=dt
		if autosave_delay<=0 and dirty and drag=="":
			_backup()
	if note_time>0:
		note_time-=dt
		if note_time<=0:hud.queue_redraw()
	if probe and probe.active and popup=="":
		probe.advance(dt,clampf(270.0/zoom,700,36000))
		if not probe.active:_say(probe.report,6)
		_refresh()

func _read_draft()->Dictionary:
	var dir:=DirAccess.open("user://")
	if not dir or dir.is_link(RECOVERY.get_file()):return {}
	var f:=FileAccess.open(RECOVERY,FileAccess.READ)
	if not f:return {}
	if f.get_length()>storage.MAX_MAP_BYTES:
		f.close()
		return {}
	var parser:=JSON.new()
	var result:=parser.parse(f.get_as_text())
	f.close()
	if result!=OK or not parser.data is Dictionary:return {}
	var data:Dictionary=parser.data
	return data if Doc.validate(data,catalog,art.ground.TERRAINS,art.ground.PROPS)=="" else {}

func _backup()->void:
	# A cancelled recovery prompt is not consent to discard the older draft.
	if not owns_draft and FileAccess.file_exists(RECOVERY):
		var older:=_read_draft()
		if older.is_empty():
			var damaged:=RECOVERY+".bad-"+str(Time.get_unix_time_from_system())
			if DirAccess.rename_absolute(RECOVERY,damaged)!=OK:
				_say("无法备份旧草稿，请按 Ctrl+S 保存当前地图",6)
				return
			_say("已单独保留损坏的旧草稿",5)
		else:
			older.title=("恢复 · "+str(older.title)).left(40)
			if not storage.save_map(older).ok:
				_say("旧草稿仍保留，请按 Ctrl+S 保存当前地图",6)
				return
			_say("旧草稿已存入地图库，按 Ctrl+O 查看",5)
		owns_draft=true
	# A close during a drag must preserve the last committed geometry.
	var current:=previous if drag!="" and not previous.is_empty() else doc
	var bytes:=JSON.stringify(current,"",false,true).to_utf8_buffer()
	var tmp:=RECOVERY+"."+str(OS.get_process_id())+".tmp"
	var folder:=DirAccess.open("user://")
	if not folder or folder.is_link(tmp.get_file()) or bytes.size()>storage.MAX_MAP_BYTES:
		_say("无法暂存，请按 Ctrl+S 保存地图",5)
		return
	var f:=FileAccess.open(tmp,FileAccess.WRITE)
	if f:
		f.store_buffer(bytes)
		f.flush()
		var status:=f.get_error()
		f.close()
		if status==OK and FileAccess.get_file_as_bytes(tmp)==bytes and Save.replace_file(tmp,RECOVERY):
			owns_draft=true
			return
		DirAccess.remove_absolute(tmp)
	_say("暂存失败，请按 Ctrl+S 手动保存",5)

func _clear_recovery()->void:
	if owns_draft and FileAccess.file_exists(RECOVERY):
		if DirAccess.remove_absolute(RECOVERY)!=OK:
			_say("草稿未清除，下次进入仍可恢复",5)
	owns_draft=false
	autosave_delay=-1

func _recover()->void:
	var backup:=_read_draft()
	if not backup.is_empty():
		_replace(backup,"")
		dirty=true
		owns_draft=true
	else:_say("草稿损坏，地图文件未受影响")

func _new(mode:String)->void:
	_clear_recovery()
	_replace(Doc.new_map(mode),"")

func _replace(data:Dictionary,id:String)->void:
	data.get_or_add("weather",0)
	data.get_or_add("fuel",100)
	doc=data
	slot=id
	dirty=false
	undo.clear()
	redo.clear()
	_tool(0)
	_fit()
	_rebuild()

func _save(as_copy:=false)->void:
	var invalid:=Doc.validate(doc,catalog,art.ground.TERRAINS,art.ground.PROPS)
	if invalid!="":_say(invalid);return
	var result:Dictionary=storage.save_map(doc,"" if as_copy else slot)
	if not result.ok:_say(result.error);return
	slot=result.id
	dirty=false
	_clear_recovery()
	_say("已保存    "+doc.title+"    ·    "+slot,4)

func _open(id:String)->void:
	var result:Dictionary=storage.read_map(id)
	if not result.ok:_say(result.error);return
	var reason:=Doc.validate(result.doc,catalog,art.ground.TERRAINS,art.ground.PROPS)
	if reason!="":_say(reason);return
	_replace(result.doc,id)
	_clear_recovery()
	_say("已打开    "+doc.title)

func _files()->void:
	var options:=[]
	for row:Dictionary in storage.list_maps():
		options.append([row.id,str(row.title).left(19)+"    ·    "+str(row.id).left(28)])
	if options.is_empty():_say("地图库为空。先保存，或把地图 JSON 放进地图目录。",5);return
	_select("打开地图和剧本",options,_open)

func _before()->void:
	previous=doc.duplicate(true)
	probe=null

func _commit()->void:
	drag=""
	moving=-1
	if doc==previous:return
	var error:=Doc.validate(doc,catalog,art.ground.TERRAINS,art.ground.PROPS)
	if error!="":
		doc=previous
		_say(error)
		_clear()
	else:
		undo.append(previous)
		if undo.size()>48:undo.pop_front()
		redo.clear()
		dirty=true
		autosave_delay=1.2
	_rebuild()

func _history(reverse:bool)->void:
	var src:=redo if reverse else undo
	if src.is_empty():return
	var other:=undo if reverse else redo
	other.append(doc)
	doc=src.pop_back()
	dirty=true
	autosave_delay=1
	_clear()
	page=0
	_rebuild()

func _clear()->void:
	anchor=""
	via=[]
	selected=""
	idx=-1
	drag=""
	moving=-1
	probe=null

func _tool(i:int)->void:
	_clear()
	tools=i
	page=0
	if i in [6,7,8]:
		selected=["tasks","events","cars"][i-6]
		idx=doc[selected].size()-1
		page=maxi(0,idx)/6
	_refresh()

func _rebuild()->void:
	graph=SimTrackGraph.new()
	graph.build_from_level(Doc.rail(doc))
	issues=Rail.check(doc,graph,catalog)
	invalid_nodes.clear()
	invalid_rails.clear()
	for problem in issues:
		if problem[1]=="nodes":invalid_nodes[problem[2]]=true
		if problem[1]=="edges":invalid_rails[problem[2]]=true
	_refresh()

func _refresh()->void:
	var scene:Dictionary=generator.preview if generator.showing() else doc
	day_preview.apply(float(doc.get("start_hour",12)),DayColors.editor_salt(scene),DayColors.editor_cloud(int(doc.get("weather",0))),true,true)
	terrain_view.queue_redraw()
	board.queue_redraw()
	hud.queue_redraw()

func _say(s:String,seconds:=3.0)->void:
	message=s
	note_time=seconds
	hud.queue_redraw()

func _fit()->void:
	center=Doc.vec(doc.map_size)*0.5
	zoom=minf((MAP.size.x-12)/doc.map_size[0],(MAP.size.y-10)/doc.map_size[1])
	_refresh()

func _point(pos:Vector2)->Vector2:
	return (pos-MAP.get_center())/zoom+center

func _screen(world:Vector2)->Vector2:
	return (world-center)*zoom+MAP.size*.5

func _zoom(mult:float,p:Vector2)->void:
	var fixed:=_point(p)
	zoom=clampf(zoom*mult,.006,2.5)
	center=(center+fixed-_point(p)).clamp(Vector2.ZERO,Doc.vec(doc.map_size))
	_refresh()

func _row()->Dictionary:
	if selected!="" and idx>=0 and idx<doc[selected].size():return doc[selected][idx]
	return {}

func _pick(key:String,i:int)->void:
	selected=key
	idx=i
	probe=null
	if key in ["events","tasks","cars"]:page=i/6
	_refresh()

func _mark(key:String,id:String)->void:
	var item:=Doc.find(doc[key],id)
	if not item.is_empty():_pick(key,doc[key].find(item))

func _error(i:int)->void:
	var info:Array=issues[i]
	var key:String=info[1]
	if key in ["nodes","edges"]:
		_tool(0)
		_mark(key,info[2])
		var row:=_row()
		if not row.is_empty():
			center=Doc.vec(row.pos if key=="nodes" else row.points[row.points.size()/2])
			zoom=maxf(zoom,.28)
	else:
		_tool(6+["tasks","events","cars"].find(key))
		if info[2] is int:_pick(key,info[2])
	_say(info[0])

func _inspect()->void:
	if issues.is_empty():_say("检查通过    ·    轨道连通，编组可出发",4);return
	var options:=[]
	for i in issues.size():options.append([i,issues[i][0]])
	_select("线路检查    ·    点击定位",options,_error)

func _test()->void:
	if probe and probe.active:probe=null;_refresh();return
	if not issues.is_empty():
		for i in issues.size():
			if issues[i][1] in ["nodes","edges","cars"]:_error(i);return
	var runner:=Rail.new()
	var error:=runner.run(doc,catalog)
	if error!="":_say(error);return
	probe=runner
	anchor=""
	via=[]
	_fit()
	_say("快速试车    ·    按当前岔向行驶    F6 停止")

func _play(inherit_train:=false)->void:
	var plan:Dictionary={}
	var reserve:=0
	if inherit_train:
		plan=Free.plan()
		if plan.is_empty():
			_say("海津军港正式胜利后，可带着整备库保存的编组和军费出战。",5)
			return
		reserve=Free.balance()
	if not issues.is_empty() and (not inherit_train or not Rail.check(doc,graph,catalog,true).is_empty()):
		_inspect()
		return
	probe=null
	if dirty:_backup()
	drive=World.new()
	add_child(drive)
	drive.finished.connect(_end_play)
	# Hand the trial the same terrain drawing state as the board, including
	# the settled water mask and the current hand bridges.
	var result:Dictionary=drive.setup(doc.duplicate(true),game,art,plan,reserve)
	if not result.ok:
		_end_play()
		_say(" / ".join(result.errors),6)
	else:sheet.hide()

func _end_play()->void:
	drive.queue_free()
	drive=null
	sheet.show()
	_refresh()

func _snap(pos:Vector2,skip:="")->Dictionary:
	var p:=pos.clamp(Vector2.ZERO,Doc.vec(doc.map_size))
	if magnet or tools in [0,3,6]:
		var matchp:=Rail.snap(graph,p,minf(20/zoom,300),skip)
		if matchp.node!="" or matchp.edge!="":return matchp
	if grid:p=p.snapped(Vector2(50,50)).clamp(Vector2.ZERO,Doc.vec(doc.map_size))
	return {"node":"","edge":"","pos":p}

func _lay(pos:Vector2,bend:bool)->void:
	var hit:=_snap(pos)
	if tools==2 and bend and anchor!="":
		if via.size()<64:via.append(Rail.coord(hit.pos))
		_refresh()
		return
	if tools==2 and anchor!="" and hit.node!="" and via.is_empty():
		for line in doc.edges:
			if line.points.size()==2 and anchor in [line.from,line.to] and hit.node in [line.from,line.to] and anchor!=hit.node:
				_say("两点间已有直轨。如需绕行，Shift 点击添加弯点。")
				return
	if tools==2 and anchor!="" and Doc.vec(graph_node(anchor).pos).distance_to(hit.pos)<90:
		_say("轨段太短，请离上一节点稍远一些");return
	_before()
	var id:=Rail.attach(doc,hit)
	if tools==2:
		if anchor!="" and anchor!=id:
			Rail.link(doc,anchor,id,via)
		anchor=id
		via=[]
	_mark("nodes",id)
	_commit()

func graph_node(id:String)->Dictionary:
	return Doc.find(doc.nodes,id)

func _stamp(point:Vector2,erase:bool)->void:
	if point.distance_to(last_stamp)<brush*.26:return
	var count:=1 if not last_stamp.is_finite() else clampi(ceili(last_stamp.distance_to(point)/(brush*.32)),1,128)
	for i in count:
		var p:=point if count==1 else last_stamp.lerp(point,(i+1.0)/count)
		if erase:
			doc.terrain=doc.terrain.filter(func(t):return Doc.vec(t.pos).distance_to(p)>brush)
		elif doc.terrain.size()<6000:
			doc.terrain.append({"kind":terrain,"pos":Rail.coord(p),"radius":brush})
	last_stamp=point
	_refresh()

func _select_map(p:Vector2,double:bool)->void:
	var hit:=_snap(p)
	var row:=_row()
	if selected=="edges" and not row.is_empty():
		for j in range(1,row.points.size()-1):
			if Doc.vec(row.points[j]).distance_to(p)*zoom<10:
				_before();drag="point";moving=j;return
	if hit.node!="":
		_mark("nodes",hit.node)
	elif hit.edge!="":
		_mark("edges",hit.edge)
		if double:
			var edge:=_row()
			_before()
			moving=Rail.nearest(Rail.controls(edge),p).index
			edge.points.insert(moving,Rail.coord(p))
			drag="point"
			_rebuild()
		return
	else:
		for k in ["enemies","props"]:
			for i in range(doc[k].size()-1,-1,-1):
				var obj:Dictionary=doc[k][i]
				var dist:=Doc.vec(obj.pos).distance_to(p)
				var r:=80.0 if k=="enemies" else minf(160,art.ground.prop_size(obj.kind,obj.scale).length()*.4)
				if dist<maxf(r,12/zoom):
					_pick(k,i)
					_before();drag="item";return
		_clear();_refresh();return
	_before()
	drag="node"

func _map_click(p:Vector2,ev:InputEventMouseButton)->void:
	if not Rect2(Vector2.ZERO,Doc.vec(doc.map_size)).has_point(p):return
	probe=null
	match tools:
		0:_select_map(p,ev.double_click)
		1:
			_before()
			drag="ink" if ev.button_index==1 else "erase"
			last_stamp=Vector2.INF
			_stamp(p,drag=="erase")
		2,3:_lay(p,ev.shift_pressed)
		4,5:
			_before()
			if tools==4:
				doc.props.append(Doc.prop(prop,p.x,p.y,rotation_deg,factor))
				_pick("props",doc.props.size()-1)
			else:
				var unit:=Doc.enemy(doc,hostile,Rail.coord(p))
				unit.group=group
				doc.enemies.append(unit)
				_pick("enemies",doc.enemies.size()-1)
			_commit()
		6:
			var n:String=_snap(p).node
			if n=="":_say("点击站点圆标，将它加入任务链");return
			_add_task(n)
		_:
			_tool(0)
			_select_map(p,ev.double_click)

func _drag()->void:
	var p:=_point(mouse).clamp(Vector2.ZERO,Doc.vec(doc.map_size))
	match drag:
		"hour":
			var fraction:=clampf((mouse.x-HOUR_BAR.position.x)/HOUR_BAR.size.x,0,1)
			doc.start_hour=mini(1439,5*roundi(fraction*288))/60.0
		"ink","erase":_stamp(p,drag=="erase")
		"item":_row().pos=Rail.coord(p)
		"node":
			Rail.move_node(doc,_row(),p)
			_rebuild()
		"point":
			_row().points[moving]=Rail.coord(p)
			_rebuild()
	_refresh()

func _release()->void:
	if drag=="node" and magnet and not _row().is_empty() and doc!=previous:
		var row:=_row()
		var hit:=Rail.snap(graph,Doc.vec(row.pos),minf(18/zoom,250),row.id)
		if hit.node!="" or hit.edge!="":
			var id:=Rail.attach(doc,hit)
			Rail.merge(doc,row.id,id)
			_mark("nodes",id)
	_commit()

func _delete()->void:
	if _row().is_empty():return
	_before()
	if selected=="nodes":
		var id:String=_row().id
		doc.edges=doc.edges.filter(func(e):return id not in [e.from,e.to])
		if doc.start==id:doc.start=""
	doc[selected].remove_at(idx)
	_clear()
	page=0
	_commit()

func _key(ev:InputEventKey)->void:
	var key:=ev.keycode
	if popup!="":
		if key==KEY_ESCAPE:_cancel()
		elif key==KEY_ENTER and popup=="ask":_choose(0)
		elif key==KEY_PAGEDOWN:_page_popup(1)
		elif key==KEY_PAGEUP:_page_popup(-1)
		return
	if generator.active:
		match key:
			KEY_ESCAPE:generator.close(self)
			KEY_ENTER,KEY_KP_ENTER:generator.action(self,"apply")
			KEY_R:generator.action(self,"roll")
			KEY_HOME:_fit()
		return
	if drag!="":
		if key==KEY_ESCAPE:doc=previous;_clear();_rebuild()
		return
	if ev.ctrl_pressed:
		match key:
			KEY_Z:_history(ev.shift_pressed)
			KEY_Y:_history(true)
			KEY_N:_action("new")
			KEY_O:_action("open")
			KEY_S:_save(ev.shift_pressed)
		return
	if key>=KEY_0 and key<=KEY_9:
		_tool(posmod(key-KEY_1,10));return
	match key:
		KEY_ESCAPE:
			if anchor!="" or selected!="" or tools!=0 or probe:_tool(0)
			else:_exit()
		KEY_F4:generator.begin(self)
		KEY_F5:_play()
		KEY_F6:_test()
		KEY_F7:_play(true)
		KEY_F1:_action("help")
		KEY_HOME:_fit()
		KEY_DELETE,KEY_BACKSPACE:_delete()
		KEY_G:grid=not grid
		KEY_R:_action("rotate")
		KEY_BRACKETLEFT:_action("minus")
		KEY_BRACKETRIGHT:_action("plus")
		KEY_Q:if selected=="nodes":_action("branch")
		KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN:
			var direction:=Vector2(int(key==KEY_RIGHT)-int(key==KEY_LEFT),int(key==KEY_DOWN)-int(key==KEY_UP))
			center=(center+direction*80/zoom).clamp(Vector2.ZERO,Doc.vec(doc.map_size))
	_refresh()

func _input(ev:InputEvent)->void:
	if drive or not is_visible_in_tree():return
	if ev is InputEventKey:
		if edit.visible and ev.keycode!=KEY_ESCAPE:return
		get_viewport().set_input_as_handled()
		if ev.pressed and (not ev.echo or ev.keycode in [KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN]):_key(ev)
		return
	if not ev is InputEventMouse:return
	mouse=ev.position-sheet.position
	if edit.visible and edit.get_rect().has_point(mouse):return
	get_viewport().set_input_as_handled()
	if ev is InputEventMouseMotion:
		if generator.slider!="":
			generator.slide(mouse.x)
		elif pan:
			center=(center-ev.relative/zoom).clamp(Vector2.ZERO,Doc.vec(doc.map_size))
		elif drag!="":_drag()
		_refresh()
		return
	if not ev is InputEventMouseButton:return
	var b:int=ev.button_index
	if drag=="hour":
		if b==1 and not ev.pressed:_release()
		return
	if not ev.pressed:
		if b==1:generator.slider=""
		if b in [2,3]:pan=false
		if b in [1,2] and drag!="":_release()
		return
	if b in [4,5]:
		if popup=="list":_page_popup(-1 if b==4 else 1)
		elif popup=="" and MAP.has_point(mouse):_zoom(1.18 if b==4 else 1.0/1.18,mouse)
		elif popup=="" and not generator.active and mouse.y>567:_action("prev" if b==4 else "next")
		return
	if b==1:
		for i in range(hits.size()-1,-1,-1):
			if hits[i][0].has_point(mouse):
				_action(hits[i][1]);_refresh();return
	if popup!="":
		if b==2:_cancel()
		return
	if b==1 and RADAR.has_point(mouse):
		center=(mouse-RADAR.position)/RADAR.size*Doc.vec(doc.map_size)
	elif MAP.has_point(mouse):
		if b==3:pan=true
		elif generator.active:return
		elif b==2 and tools==2 and anchor!="":
			if via.size()>0:via.pop_back()
			else:anchor=""
		elif b==2 and tools!=1:pan=true
		elif b in [1,2]:_map_click(_point(mouse),ev)
	_refresh()

func _ask(prompt:String,fn:Callable,confirm:String)->void:
	popup="ask";caption=prompt;choices=[[null,confirm]];callback=fn;_refresh()

func _select(prompt:String,options:Array,fn:Callable)->void:
	if options.is_empty():_say("没有可选项");return
	popup="list";caption=prompt;choices=options;callback=fn;page2=0;_refresh()

func _text_box(prompt:String,value:Variant,fn:Callable,limit:=40)->void:
	caption=prompt
	popup="text"
	callback=fn
	edit.max_length=limit
	edit.text=str(value)
	edit.show()
	edit.grab_focus()
	edit.select_all()
	_refresh()

func _cancel()->void:
	popup="";edit.hide();callback=Callable();_refresh()

func _choose(i:int)->void:
	if i>=choices.size() or popup=="":return
	var fn:=callback
	var kind:=popup
	var value:Variant=choices[i][0]
	_cancel()
	if kind=="ask":fn.call()
	else:fn.call(value)
	_refresh()

func _submit(value:String)->void:
	var fn:=callback
	_cancel()
	fn.call(value.strip_edges())
	_refresh()

func _page_popup(d:int)->void:
	page2=clampi(page2+d,0,maxi(0,choices.size()-1)/9)
	hud.queue_redraw()

func _change(value:Variant,key:String,is_doc:bool)->void:
	var row:=doc if is_doc else _row()
	if row.is_empty():return
	if key=="day_seconds" or row.get(key) is float or row.get(key) is int:
		if value is String and not value.is_valid_int():_say("请输入整数");return
		value=int(value)
	if key=="day_seconds" and (value<0 or value>604800):
		_say("整日时长可填 1 至 604800 秒，填 0 固定时刻")
		return
	if key in ["title","label"] and str(value).is_empty():_say("名称不能为空");return
	_before()
	if key in ["node","kind"] and selected=="tasks":
		var old:=str(graph_node(row.node).get("label",""))
		if row.label in [Doc.TASKS[row.kind],"抵达"+old,Doc.TASKS[row.kind]+" · "+old]:
			var target:=str(graph_node(value if key=="node" else row.node).get("label",""))
			var k:String=value if key=="kind" else row.kind
			row.label=Doc.TASKS[k]+(" · "+target if k!="kill" else "")
	row[key]=value
	if key=="action" and value=="weather":row.value=0
	if key=="action" and row.text in ["前方出现武装卡车，注意北线。","注意沿线敌情。"]:row.text=""
	if key=="when" and value=="station":row["station"]=doc.start
	if key=="group":group=value
	if key=="trunk":row.default_branch=0
	_commit()

func _options(data:Dictionary)->Array:
	var rows:=[]
	for k in data:
		rows.append([k,str(data[k])])
	return rows

func _stations(ends:=false)->Array:
	var rows:=[]
	for n in doc.nodes:
		if not ends or Doc.incident(doc,n.id).size()==1:
			rows.append([n.id,n.label+"    ·    "+n.id])
	return rows

func _edit_field(key:String)->void:
	var global:=key in ["cash","title","time_limit","loco","base","weather","fuel","briefing","difficulty","start","rear"]
	var row:=doc if global else _row()
	var fn:=_change.bind(key,global)
	var names:={"fuel":"开局能源百分比    1 – 100","cash":"开局军费    0 – 9999999","title":"剧本名称","briefing":"任务简报","time_limit":"限时（秒）   0 为不限时","label":"名称","text":"无线电内容","group":"敌群编号    0 直接部署，1 – 99 等待增援指令","delay":"部署延时（秒）","at":"触发阈值","reward":"完成后奖励军费","value":"数量 / 秒数"}
	match key:
		"start","node","station":_select("选择端站" if key=="start" else "选择目标站",_stations(key=="start"),fn)
		"base":
			var ground_opts:={"grass":"谷地草甸","sand":"盐滩荒漠"}
			if Doc.vec(doc.map_size)==Vector2(63000,30240):ground_opts.salt_original="海津军港原貌"
			_select("基础地形",_options(ground_opts),fn)
		"weather":_select("天气",_options({0:"晴朗",1:"降雨 · 制动距离增加",2:"雾气 · 缩短视野",3:"扬沙 · 缩短视野"}),fn)
		"when":_select("触发条件",_options(Doc.WHEN),fn)
		"action":_select("执行动作",_options(Doc.ACTIONS),fn)
		"difficulty":_select("敌军强度",[[0,"简单"],[1,"标准"],[2,"困难"]],fn)
		"kind":_select("任务类型",_options(Doc.TASKS),fn)
		"trunk":
			var options:=[]
			for id in Doc.incident(doc,row.id):options.append([id,_edge_name(id,row.id)])
			_select("指定道岔主干",options,fn)
		"loco":
			var options:=[]
			for id in catalog.locos:options.append([id,catalog.locos[id].name+"    ·    牵引 %d"%catalog.locos[id].max_traction_weight])
			_select("配发机车",options,fn)
		"rear":fn.call(not doc.rear)
		_:
			if key=="value" and selected=="events" and row.action=="weather":
				_select("更改天气",_options({0:"放晴",1:"降雨",2:"雾气",3:"扬沙"}),fn)
				return
			if key=="value" and selected=="events":names.value="变化数量，增援填敌群编号"
			_text_box(names.get(key,key),row[key],fn,160 if key=="briefing" else (120 if key=="text" else 40))

func _size(s:String,n:int)->void:
	if not s.is_valid_int():_say("请输入地图尺寸");return
	_before()
	doc.map_size[n]=int(s)
	if doc.base=="salt_original" and Doc.vec(doc.map_size)!=Vector2(63000,30240):
		doc.base="sand"
		_say("已调整尺寸，原貌底图切换为盐沙，撤销可恢复。",5)
	_commit()
	_fit()

func _add_task(id:String)->void:
	_before()
	var title:="消灭敌军" if id=="" else "抵达"+str(graph_node(id).label)
	doc.tasks.append(Doc.task("kill" if id=="" else "reach",id,title))
	_pick("tasks",doc.tasks.size()-1)
	_commit()

func _add_car(id:String)->void:
	_before()
	doc.cars.append({"wagon_id":id,"turrets":[]})
	_pick("cars",doc.cars.size()-1)
	_commit()

func _mount(id:String,j:int)->void:
	_before()
	var mounts:Array=_row().turrets
	while mounts.size()<=j:mounts.append("")
	for k in mounts.size():
		var x:String=mounts[k]
		if x=="" :continue
		if k<=j and k+int(catalog.turrets[x].slots_required)>j:mounts[k]=""
	if id!="":
		for k in range(j,mini(mounts.size(),j+int(catalog.turrets[id].slots_required))):mounts[k]=""
	mounts[j]=id
	_commit()

func _palette()->Array:
	match tools:
		1:return art.ground.TERRAINS.keys()
		4:return art.ground.PROPS.keys()
		5:return catalog.enemies.keys()
		6:return doc.tasks
		7:return doc.events
		8:return doc.cars
	return doc.nodes

func _action(a:String)->void:
	if generator.active and popup=="":
		generator.action(self,a)
		return
	var key:=a.get_slice(":",0)
	var arg:=a.get_slice(":",1)
	var value:=int(arg)
	var r:=_row()
	match key:
		"cancel":_cancel()
		"ok":_submit(edit.text)
		"popup":_choose(value)
		"pages":_page_popup(value)
		"exit":_exit()
		"save","copy":_save(key=="copy")
		"open","new":
			var fn:=_files if key=="open" else _templates
			if dirty:_ask("当前地图有未保存改动，继续切换？",fn,"继续")
			else:fn.call()
		"dir":
			DirAccess.make_dir_recursive_absolute(storage.DIR)
			OS.shell_open(ProjectSettings.globalize_path(storage.DIR))
		"help":popup="help"
		"generate":generator.begin(self)
		"undo","redo":_history(key=="redo")
		"check":_inspect()
		"probe":_test()
		"play":_play()
		"inherit":_play(true)
		"fit":_fit()
		"zoom":_zoom(1.3 if value>0 else 1/1.3,MAP.get_center())
		"snap":magnet=not magnet
		"grid":grid=not grid
		"tool":_tool(value)
		"clock":
			_before()
			drag="hour"
			_drag()
		"hour":
			_before()
			doc.start_hour=float(value)
			_commit()
		"clock_text":_text_box("出发时刻    00:00 – 23:59",_hour_label(),_set_hour,5)
		"period":_change(value,"day_seconds",true)
		"cycle":
			if doc.get("day_seconds",0)==0:_change(600,"day_seconds",true)
		"period_text":_text_box("整日时长（秒）    0 为固定时刻",int(doc.get("day_seconds",0)),_change.bind("day_seconds",true))
		"prev","next":page=clampi(page+(-1 if key=="prev" else 1),0,maxi(0,_palette().size()-1)/6)
		"card":
			var items:=_palette()
			if value>=items.size():return
			match tools:
				1:
					if (terrain=="road")!=(items[value]=="road"):
						var last:=brush
						brush=other_brush
						other_brush=last
					terrain=items[value]
				4:prop=items[value];selected="";idx=-1
				5:hostile=items[value];selected="";idx=-1
				6,7,8:_pick(["tasks","events","cars"][tools-6],value)
				_:
					_pick("nodes",value)
					center=Doc.vec(_row().pos)
					if tools==2:anchor=_row().id
		"field":_edit_field(arg)
		"size":_text_box("地图宽度    1200 – 100000" if value==0 else "地图高度    800 – 50000",doc.map_size[value],_size.bind(value))
		"start":_change(r.id,"start",true)
		"branch":
			if graph.nodes[r.id].type=="junction":_change((int(r.default_branch)+1)%graph.nodes[r.id].branches.size(),"default_branch",false)
		"delete":_delete()
		"straight":
			_before()
			r.points=[r.points.front(),r.points.back()]
			_commit()
		"end":anchor="";via=[]
		"draw":tools=2;anchor=r.id;via=[]
		"rotate":
			if selected=="props":
				_before();r.rotation=fposmod(float(r.rotation)+45,360);rotation_deg=r.rotation;_commit()
			else:rotation_deg=fposmod(rotation_deg+45,360)
		"minus","plus":
			var signum:=1 if key=="plus" else -1
			if tools==1:brush=clampf(brush+signum*30,30,1500)
			elif selected=="props":
				_before();r.scale=clampf(r.scale+signum*.15,.3,5);factor=r.scale;_commit()
			else:factor=clampf(factor+signum*.15,.3,5)
		"goal":_tool(6);_add_task(r.id)
		"add":
			if tools==6:_select("选择目标位置",[["","累计歼敌    ·    不限位置"]]+_stations(),_add_task)
			elif tools==7:
				_before()
				doc.events.append({"when":"time","at":10,"action":"message","value":1,"text":"注意沿线敌情。"})
				_pick("events",doc.events.size()-1)
				_commit()
			elif tools==8:
				var options:=[]
				for id in catalog.wagons:
					var car:Dictionary=catalog.wagons[id]
					if car.role in ["combat","support","supply","freight","bounty","special","armor"]:
						options.append([id,"%s    ·    %d t    %d 炮位"%[car.name,car.weight,car.get("turret_slots",0)]])
				_select("加挂车厢",options,_add_car)
		"mount":
			var room:=int(catalog.wagons[r.wagon_id].turret_slots)-value
			var options:=[["","卸下此位"]]
			for id in catalog.turrets:
				var gun:Dictionary=catalog.turrets[id]
				if gun.slots_required<=room:options.append([id,"%s    ·    %d 炮位"%[gun.name,gun.slots_required]])
			_select("选择炮塔",options,_mount.bind(value))
		"move":
			var target:=idx+value
			if idx>=0 and target>=0 and target<doc[selected].size():
				_before()
				doc[selected].remove_at(idx)
				doc[selected].insert(target,r)
				_pick(selected,target)
				_commit()

func _templates()->void:
	_select("新建剧本    ·    样例或空白底图",_options(TEMPLATES),_new)

func _edge_name(id:String,nid:String)->String:
	var e:Dictionary=graph.edges[id]
	return id+"   "+graph.nodes[e.from if nid==e.to else e.to].label

func _label(c:CanvasItem,s:String,p:Vector2,px:int,col:Color,w:float,align:=HORIZONTAL_ALIGNMENT_LEFT,bold:=false)->void:
	c.draw_string(Kit.font(bold),p,s,align,w,px,col)

func _tag(p:Vector2,s:String,col:Color)->void:
	var w:=minf(162,Kit.font(true).get_string_size(s,0,-1,14).x+18)
	var rect:=Rect2(Vector2(clampf(p.x-w/2,2,MAP.size.x-w-2),clampf(p.y-35,2,MAP.size.y-25)),Vector2(w,23))
	board.draw_rect(rect,Color("09141def"))
	board.draw_rect(Rect2(rect.position,Vector2(3,23)),col)
	_label(board,s,rect.position+Vector2(5,17),14,col,w-8,HORIZONTAL_ALIGNMENT_CENTER,true)

func _unit(c:CanvasItem,id:String,rect:Rect2,angle:=0.0)->void:
	var sprite:=atlas.unit_sheet(id)
	if sprite.get("body")!=null:
		var cut:=atlas.get_region_rect(id,angle)
		var extent:=cut.size*minf(rect.size.x/cut.size.x,rect.size.y/cut.size.y)
		c.draw_texture_rect_region(sprite.body,Rect2(rect.get_center()-extent*.5,extent),cut)

func _terrain()->void:
	if graph==null:return
	var bounds:=Rect2(center-MAP.size*.5/zoom,MAP.size/zoom)
	terrain_view.draw_rect(Rect2(Vector2.ZERO,MAP.size),INK)
	terrain_view.draw_set_transform(_screen(Vector2.ZERO),0,Vector2.ONE*zoom)
	art.ground.editing = drag!="" and drag!="hour"
	if generator.showing():
		generator.art.draw(terrain_view,generator.preview,graph,bounds,zoom)
	else:
		art.draw(terrain_view,doc,graph,bounds,zoom,probe==null)

# Selection handles, route errors, live signals and labels stay above the grade.
func _map()->void:
	if graph==null:return
	var bounds:=Rect2(center-MAP.size*.5/zoom,MAP.size/zoom)
	board.draw_set_transform(_screen(Vector2.ZERO),0,Vector2.ONE*zoom)
	if probe and not generator.showing():art.ground.wayside.live(board,bounds,zoom,probe.test_graph,probe.train,probe.distance/270.0)
	for eid in invalid_rails:
		if graph.edges.has(eid):board.draw_polyline(graph.edges[eid].pts,RED,3/zoom,true)
	var r:=_row()
	if not r.is_empty() and selected=="edges":
		board.draw_polyline(graph.edges[r.id].pts,Color("97eb97a8"),3.2/zoom,true)
	if probe and probe.route.size()>1:board.draw_polyline(probe.route,Color("c6ff97"),3.1/zoom,true)
	board.draw_set_transform(Vector2.ZERO)
	if grid:
		var pitch:=50.0
		while pitch*zoom<23:pitch*=2
		var offset:=_screen(Vector2.ZERO).posmod(pitch*zoom)
		for j in range(ceilf(MAP.size.x/(pitch*zoom)) as int):
			var x:=offset.x+j*pitch*zoom
			board.draw_line(Vector2(x,0),Vector2(x,MAP.size.y),Color("efffdf30"))
		for j in range(ceilf(MAP.size.y/(pitch*zoom)) as int):
			var y:=offset.y+j*pitch*zoom
			board.draw_line(Vector2(0,y),Vector2(MAP.size.x,y),Color("efffdf30"))
	for unit in doc.enemies:
		var p:=_screen(Doc.vec(unit.pos))
		if not Rect2(Vector2.ZERO,MAP.size).grow(64).has_point(p):continue
		var w:=clampf(zoom*150,35,170)
		var col:=AMBER if unit.group>0 else RED
		board.draw_circle(p,13,Color("36171899"))
		_unit(board,unit.kind,Rect2(p-Vector2.ONE*w/2,Vector2.ONE*w))
		board.draw_arc(p,15,0,TAU,16,col,1.6,true)
		board.draw_colored_polygon([p+Vector2(-4,-20),p+Vector2(4,-20),p+Vector2(0,-15)],col)
		if unit.group>0:_label(board,str(int(unit.group)),p+Vector2(18,6),15,col,30,0,true)
	if selected in ["enemies","props"] and not r.is_empty():board.draw_arc(_screen(Doc.vec(r.pos)),23,0,TAU,30,GREEN,2,true)
	if selected=="edges" and not r.is_empty():
		for i in range(1,r.points.size()-1):
			var p:=_screen(Doc.vec(r.points[i]))
			board.draw_rect(Rect2(p-Vector2(4,4),Vector2(8,8)),GREEN)
	for n:Dictionary in graph.nodes.values():
		var p:=_screen(n.pos)
		if not Rect2(Vector2.ZERO,MAP.size).has_point(p):continue
		var first:bool=n.id==doc.start
		var chosen:bool=selected=="nodes" and r.get("id")==n.id
		var order:int=doc.tasks.find_custom(func(t):return t.kind!="kill" and t.node==n.id)
		var col:=RED if invalid_nodes.has(n.id) else (GREEN if first else (AMBER if order!=-1 else TEXT))
		var dot:=7.0 if zoom>.055 or chosen or first or order>=0 else 3.0
		if chosen or n.id==anchor:board.draw_arc(p,14,0,TAU,24,GREEN,2,true)
		if n.type=="junction" and zoom>.035:
			var e:Dictionary=graph.edges[n.branches[n.switch_index]]
			var tip:=_screen(graph.sample_directed(e.id,minf(e.length*.67,36/zoom),1 if e.from==n.id else -1).pos)
			board.draw_line(p,tip,GREEN,3,true)
			board.draw_circle(tip,3,GREEN)
		board.draw_circle(p,dot+1,INK,true,-1,true)
		board.draw_circle(p,dot-1,col,false,minf(2,dot-1),true)
		if dot>5 or chosen or (p-(mouse-MAP.position)).length()<11:
			var prefix:="始发  " if first else ("%02d  "%(order+1) if order!=-1 else "")
			_tag(p,prefix+str(n.label),col)
	if probe:
		for car in probe.train.cars:
			var p:=_screen(car.pos)
			var w:=clampf(car.length*zoom*1.8,16,270)
			board.draw_circle(p,5,GREEN)
			_unit(board,car.id,Rect2(p-Vector2.ONE*w/2,Vector2.ONE*w),car.angle)
		var pos:=_screen(probe.train.cars[0].pos)
		board.draw_arc(pos,13,0,TAU,24,GREEN,2,true)
		_tag(pos+Vector2(0,62),"试车  %d u"%probe.distance,GREEN)
	if popup=="" and not generator.active and MAP.has_point(mouse):
		var point:=mouse-MAP.position
		if tools==1:
			board.draw_circle(point,brush*zoom,Color("eaffff23"))
			board.draw_arc(point,brush*zoom,0,TAU,50,TEXT,1.5,true)
		elif tools in [2,3] or drag=="node":
			var hit:=_snap(_point(mouse),r.get("id","") if drag=="node" else "")
			var p:=_screen(hit.pos)
			if anchor!="":
				var path:=PackedVector2Array([_screen(graph.nodes[anchor].pos)])
				for q in via:path.append(_screen(Doc.vec(q)))
				path.append(p)
				board.draw_polyline(path,GREEN,2,true)
			board.draw_arc(p,10,0,TAU,24,GREEN,2,true)
			if hit.node!="" or hit.edge!="":_tag(p+Vector2(0,65),"吸附节点" if hit.node!="" else "接入轨道",GREEN)
		elif tools==4:
			art.ground.thumbnail(board,prop,Rect2(point-Vector2(29,26),Vector2(58,52)),true)
		elif tools==5:_unit(board,hostile,Rect2(point-Vector2(32,32),Vector2(64,64)))

func _txt(s:String,x:float,y:float,px:=15,col:=TEXT,w:=220.0,align:=HORIZONTAL_ALIGNMENT_LEFT,bold:=false)->void:
	_label(hud,s,Vector2(x,y),px,col,w,align,bold)

func _box(x:float,y:float,w:float,h:float,col:Color)->void:
	hud.draw_rect(Rect2(x,y,w,h),col)

func _btn(key:String,s:String,x:float,y:float,w:float,h:=32.0,active:=false,px:=15)->void:
	var rect:=Rect2(x,y,w,h)
	var over:=rect.has_point(mouse)
	hits.append([rect,key])
	var main:=key=="play" or key=="ok" or key=="apply"
	var status:=key=="check" and active
	var tone:=GREEN if status else Kit.AMBER
	var selected:=active and not main
	var fill:=Color("203b36") if status else Color("413024")
	var bg:=tone if active and main else (fill if selected else TILE)
	var trim:=tone if active or over else Color.TRANSPARENT
	var fg:=INK if main and active else (tone if active else TEXT)
	Kit.tab_plate(hud,rect,bg.lightened(.11) if over else bg,trim,6.0)
	_txt(s,x+3,y+h/2+px*.36,px,fg,w-6,HORIZONTAL_ALIGNMENT_CENTER,true)

# Small rail-drafting symbols share the tools' existing full-row hit regions.
func _tool_mark(index:int,at:Vector2,tone:Color)->void:
	hud.draw_set_transform(at)
	match index:
		0:
			hud.draw_polyline(PackedVector2Array([Vector2(-6,-8),Vector2(7,0),Vector2(1,1),Vector2(-3,7),Vector2(-6,-8)]),tone,1.8,true)
		1:
			hud.draw_line(Vector2(6,-7),Vector2(-2,1),tone,3,true)
			hud.draw_arc(Vector2(-4,4),3,0,TAU,14,tone,1.8,true)
		2:
			for side in [-1,1]:hud.draw_line(Vector2(4*side,-8),Vector2(5*side,8),tone,1.8,true)
			for dy in [-5,0,5]:hud.draw_line(Vector2(-7,dy),Vector2(7,dy),tone,1.4,true)
		3:
			hud.draw_line(Vector2(-5,8),Vector2(-5,-7),tone,2,true)
			hud.draw_line(Vector2(-5,3),Vector2(6,-7),tone,2,true)
			hud.draw_circle(Vector2(-5,3),3,tone)
		4:
			hud.draw_polyline(PackedVector2Array([Vector2(-8,-1),Vector2(0,-8),Vector2(8,-1)]),tone,1.8,true)
			hud.draw_rect(Rect2(-5,-1,10,8),tone,false,1.7)
		5:
			hud.draw_arc(Vector2.ZERO,5.5,0,TAU,20,tone,1.7,true)
			for v in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:hud.draw_line(v*3,v*9,tone,1.7,true)
		6:
			for dy in [-5,0,5]:
				hud.draw_circle(Vector2(-6,dy),1.6,tone)
				hud.draw_line(Vector2(-2,dy),Vector2(7,dy),tone,1.7,true)
		7:
			hud.draw_polyline(PackedVector2Array([Vector2(3,-8),Vector2(-5,1),Vector2(1,1),Vector2(-2,8),Vector2(6,-2),Vector2(1,-2),Vector2(3,-8)]),tone,1.6,true)
		8:
			hud.draw_rect(Rect2(-7,-6,14,9),tone,false,1.7)
			for side in [-1,1]:hud.draw_circle(Vector2(4*side,6),2,tone)
		9:
			for dy in [-4,4]:
				hud.draw_line(Vector2(-8,dy),Vector2(8,dy),tone,1.6,true)
				hud.draw_circle(Vector2(dy,dy),2.7,tone)
	hud.draw_set_transform(Vector2.ZERO)


func _radar()->void:
	hud.draw_rect(RADAR,Color("574e3b") if doc.base!="grass" else Color("233f32"))
	var layer=generator.art.ground if generator.showing() else art.ground
	if (generator.showing() or doc.has("landform")) and layer.backdrop:
		hud.draw_texture_rect(layer.backdrop,RADAR,false,Color("b1c6ba"))
	var scale_xy:=RADAR.size/Doc.vec(doc.map_size)
	for edge in graph.edges.values():
		var line:=PackedVector2Array()
		for j in range(0,edge.pts.size(),8):line.append(RADAR.position+edge.pts[j]*scale_xy)
		line.append(RADAR.position+edge.pts[-1]*scale_xy)
		hud.draw_polyline(line,Color("b1caae"),1.25,true)
	for unit in doc.enemies:hud.draw_circle(RADAR.position+Doc.vec(unit.pos)*scale_xy,2,RED)
	for n in graph.nodes.values():hud.draw_circle(RADAR.position+n.pos*scale_xy,2.5 if n.type!="pass" else 1.5,GREEN if n.id==doc.start else AMBER)
	var dims:=MAP.size*scale_xy/zoom
	hud.draw_rect(RADAR.intersection(Rect2(RADAR.position+center*scale_xy-dims*.5,dims)),GREEN,false,1.1)

func _ui()->void:
	hits.clear()
	if graph==null:return
	if generator.active:
		generator.ui(self)
		if popup!="":_dialog()
		return
	_box(0,0,1280,107,INK)
	_box(0,107,192,460,PANEL)
	_box(1004,107,276,460,PANEL)
	_box(0,567,1280,153,INK)
	Kit.beam(hud,Rect2(0,0,1280,55))
	_box(0,54,1280,1,RULE)
	_btn("exit","‹  主菜单",12,11,91)
	_txt("地图与剧本",123,35,21,TEXT,142,0,true)
	_box(260,16,1,23,RULE)
	_txt(("•  " if dirty else "")+str(doc.title),278,34,17,AMBER,201,0,true)
	for i in 4:_btn(["new","open","save","copy"][i],["新建","打开","保存","另存为"][i],493+i*74,11,69)
	_btn("dir","地图目录",793,11,94)
	_btn("help","F1",892,11,46)
	_btn("probe","停止试车" if probe and probe.active else "F6  试车",948,9,87,36,probe!=null and probe.active)
	_btn("inherit","F7  继承出战",1041,9,111,36)
	_btn("play","F5  试玩剧本",1158,9,108,36,true)
	_box(0,55,192,52,PANEL)
	_txt("导航图",15,89,17,TEXT,120,0,true)
	_radar()
	for j in 10:
		var y:=225+33*j
		var rect:=Rect2(12,y,168,31)
		var active:=tools==j
		hits.append([rect,"tool:"+str(j)])
		if active or rect.has_point(mouse):
			Kit.tab_plate(hud,rect,Color("432f20") if active else TILE,Kit.AMBER if active else RULE,7.0)
		if active:_box(12,y,4,31,Kit.AMBER)
		_tool_mark(j,Vector2(34,y+15),Kit.AMBER if active else MUTED)
		_txt(TOOLS[j],55,y+21,16,Kit.FOCUS if active else TEXT,94,0,true)
		_txt(str((j+1)%10),151,y+21,14,Kit.AMBER if active else MUTED,19,HORIZONTAL_ALIGNMENT_CENTER,true)
	for i in 2:_btn("undo" if not i else "redo",("撤销 %d"%undo.size()) if i==0 else ("重做 %d"%redo.size()),197+i*81,66,76,31,false,14)
	_btn("snap","自动吸附",369,66,90,31,magnet)
	_btn("grid","网格",465,66,66,31,grid)
	_btn("fit","全图",543,66,61,31)
	_btn("zoom:-1","−",610,66,36,31)
	_txt("%d%%"%roundi(zoom*100),648,87,15,TEXT,55,HORIZONTAL_ALIGNMENT_CENTER,true)
	_btn("zoom:1","+",705,66,36,31)
	_btn("generate","F4  自动地形",752,66,112,31,doc.has("landform"),14)
	_txt("轨段 %d  岔 %d"%[doc.edges.size(),graph.nodes.values().filter(func(n):return n.type=="junction").size()],867,87,14,MUTED,125,HORIZONTAL_ALIGNMENT_RIGHT)
	hud.draw_rect(MAP,RULE,false,1.5)
	_box(1004,55,276,52,PANEL)
	_txt("属性检查",1021,87,19,TEXT,114,0,true)
	_btn("check","检查通过" if issues.is_empty() else "%d 处待修"%issues.size(),1157,66,104,31,issues.is_empty(),14)
	_box(1020,106,243,1,RULE)
	_inspector()
	_strip()
	_box(0,684,1280,36,PANEL)
	_txt(message if note_time>0 else (issues[0][0]+"    ·    点击右上角检查定位" if not issues.is_empty() else HINTS[tools]),16,707,15,AMBER if note_time>0 or not issues.is_empty() else TEXT,797,0,true)
	if not issues.is_empty():_box(1157,95,104,2,RED)
	var p:=_point(mouse)
	var position_note:="X %d   Y %d      |      "%[p.x,p.y] if MAP.has_point(mouse) else ""
	_txt(position_note+"滚轮缩放    中键平移    F1 帮助",814,707,14,MUTED,448,HORIZONTAL_ALIGNMENT_RIGHT)
	if popup!="":_dialog()

func _hour_label()->String:
	var minutes:=clampi(roundi(float(doc.get("start_hour",12))*60),0,1439)
	return "%02d:%02d"%[minutes/60,minutes%60]

func _set_hour(value:String)->void:
	var parts:=value.replace("：",":").split(":")
	if parts.size()!=2 or parts[1].length()!=2 or not parts[0].is_valid_int() or not parts[1].is_valid_int() or int(parts[0]) not in range(24) or int(parts[1]) not in range(60):
		_say("请填写 00:00 到 23:59 之间的时刻")
		return
	_before()
	doc.start_hour=int(parts[0])+int(parts[1])/60.0
	_commit()

func _clock_strip()->void:
	var hour:=float(doc.get("start_hour",12))
	var period:=int(doc.get("day_seconds",0))
	_box(0,568,1280,1,RULE)
	_txt("出发时刻",18,605,17,MUTED,148,0,true)
	_btn("clock_text",_hour_label(),18,615,152,48,false,25)
	_box(188,585,1,79,RULE)
	for i in 4:
		var h:=i*6
		_btn("hour:"+str(h),["深夜    00:00","黎明    06:00","正午    12:00","黄昏    18:00"][i],198+169*i,580,161,31,is_equal_approx(hour,float(h)),15)
	hits.append([HOUR_BAR.grow(6),"clock"])
	var left:=HOUR_BAR.position.x
	var pitch:=HOUR_BAR.size.x/24.0
	for i in 48:
		var tint:=DayColors.editor_tint(doc,i*0.5,int(doc.weather))
		_box(left+pitch*i*0.5,628,pitch*0.5+0.5,8,Color("d5cfaa").blend(tint))
	for i in range(0,25,3):
		var x:=left+pitch*i
		_box(x,638,1,5,RULE)
		_txt("%02d"%i,x-14,662,13,MUTED,28,HORIZONTAL_ALIGNMENT_CENTER)
	var dial:=Vector2(left+hour*pitch,632)
	hud.draw_circle(dial,9,INK,true,-1,true)
	hud.draw_circle(dial,6,GREEN,true,-1,true)
	_box(888,585,1,79,RULE)
	_btn("period:0","固定时刻",908,580,174,31,period==0)
	_btn("cycle","昼夜循环",1090,580,174,31,period>0)
	_txt("整日时长",908,649,14,MUTED,64)
	for i in 3:
		var n:int=[120,600,1200][i]
		_btn("period:"+str(n),"%d 秒"%n,978+66*i,628,61,31,period==n,14)
	var custom:=period not in [0,120,600,1200]
	_btn("period_text","%d 秒"%period if custom else "自定",1176,628,88,31,custom,14)

func _strip()->void:
	if tools==9:
		_clock_strip()
		return
	var list:=_palette()
	var title:String={1:"地表材质",4:"场景素材",5:"敌军单位",6:"目标顺序",7:"条件与动作",8:"车列编组"}.get(tools,"线路站点")
	_box(0,568,1280,1,RULE)
	_txt(title,18,607,18,TEXT,154,0,true)
	_txt("%d 项    %d / %d"%[list.size(),page+1,maxi(1,ceili(list.size()/6.0))],18,633,14,MUTED,166)
	_btn("prev","‹",18,642,70,28)
	_btn("next","›",95,642,70,28)
	for j in range(page*6,mini(page*6+6,list.size())):
		var x:=194+179*(j%6)
		var rect:=Rect2(x,582,172,88)
		var item:Variant=list[j]
		var chosen:=false
		var title2:=""
		var sub:=""
		match tools:
			1:title2=art.ground.TERRAINS[item];chosen=terrain==item
			4:title2=art.ground.PROPS[item];chosen=prop==item
			5:title2=catalog.enemies[item].name;chosen=hostile==item
			6:title2=item.label;sub=Doc.TASKS[item.kind];chosen=idx==j
			7:title2=Doc.ACTIONS[item.action];sub=Doc.WHEN[item.when]+(" ≥ "+str(int(item.at)) if item.when!="station" else "");chosen=idx==j
			8:title2=catalog.wagons[item.wagon_id].name;sub="%d 炮位"%catalog.wagons[item.wagon_id].get("turret_slots",0);chosen=idx==j
			_:
				title2=item.label
				sub="出发站" if item.id==doc.start else ("道岔" if graph.nodes[item.id].type=="junction" else "车站")
				chosen=selected=="nodes" and idx==j
		hits.append([rect,"card:"+str(j)])
		Kit.tab_plate(hud,rect,Color("403124") if chosen else (TILE if rect.has_point(mouse) else PANEL),Kit.AMBER if chosen else Color.TRANSPARENT,8.0)
		if tools in [1,4]:art.ground.thumbnail(hud,item,Rect2(x+4,585,164,52),tools==4)
		elif tools==5:_unit(hud,item,Rect2(x+35,574,102,76))
		else:
			_txt("%02d"%(j+1),x+12,611,20,Kit.AMBER if chosen else MUTED,38,0,true)
			_txt(sub,x+50,610,14,MUTED,119,HORIZONTAL_ALIGNMENT_RIGHT)
			_box(x+12,624,148,1,RULE)
		_txt(title2,x+5,659,15,Kit.FOCUS if chosen else TEXT,162,HORIZONTAL_ALIGNMENT_CENTER,true)
		if chosen:_box(x,rect.position.y,4,rect.size.y,Kit.AMBER)

func _field(id:String,label:String,value:Variant,y:float)->void:
	_txt(label,1021,y+21,14,MUTED,86)
	_btn(id,str(value),1105,y,157,31,false,14)

func _inspector()->void:
	var row:=_row()
	var has:=not row.is_empty()
	var y:=165
	_txt(TOOLS[tools] if not has or tools in [6,7,8,9] else {"nodes":"节点设置","edges":"轨道设置","enemies":"敌军设置","props":"景物设置"}.get(selected,TOOLS[tools]),1021,142,18,Kit.FOCUS,232,0,true)
	if tools==9:
		_field("field:title","名称",doc.title,y)
		_field("field:briefing","任务简报",doc.briefing if doc.briefing!="" else "点击填写",y+38)
		_field("field:cash","开局军费","$ %d"%doc.cash,y+76)
		_field("field:time_limit","剧本时限","不限" if not doc.time_limit else "%d 秒"%doc.time_limit,y+114)
		_field("field:difficulty","敌军强度",["简单","标准","困难"][int(doc.difficulty)],y+152)
		if doc.has("landform"):_field("generate","自动地形",generator.Gen.NAMES[doc.landform.preset],y+190)
		else:_field("field:base","地表",{"grass":"谷地草甸","sand":"盐滩荒漠","salt_original":"海津军港原貌"}[doc.base],y+190)
		_field("size:0","地图宽度",int(doc.map_size[0]),y+228)
		_field("size:1","地图高度",int(doc.map_size[1]),y+266)
		_field("field:start","出发站",graph_node(doc.start).get("label","未设"),y+304)
		_btn("field:weather",Doc.WEATHER[int(doc.weather)],1020,514,116)
		_btn("field:fuel","能源 %d%%"%doc.fuel,1143,514,119)
		return
	if tools in [6,7,8]:
		_btn("add",["+  追加任务","+  新增触发器","+  加挂车厢"][tools-6],1020,157,242,33,true)
		y=201
		if tools==8:
			_field("field:loco","机车",catalog.locos[doc.loco].name,y)
			_field("field:rear","反向尾机","已加挂" if doc.rear else "无",y+36)
			y+=74
		if not has:return
		if tools==6:
			_field("field:label","目标名称",row.label,y)
			_field("field:kind","类型",Doc.TASKS[row.kind],y+38)
			if row.kind!="kill":_field("field:node","目标站",graph_node(row.node).get("label","请选择"),y+76)
			if row.kind in ["kill","hold"]:_field("field:value","秒数" if row.kind=="hold" else "累计击杀",int(row.value),y+114)
			_field("field:reward","完成奖励","$ %d"%row.reward,y+152)
			_txt("按顺序完成全部目标即胜利",1021,432,14,MUTED,242)
		elif tools==7:
			_field("field:when","当",Doc.WHEN[row.when],y)
			if row.when=="station":_field("field:station","目标站",graph_node(row.get("station","")).get("label","选择车站"),y+38)
			else:_field("field:at","达到",int(row.at),y+38)
			_field("field:action","执行",Doc.ACTIONS[row.action],y+86)
			if row.action=="weather":_field("field:value","调整为",Doc.WEATHER[int(row.value)],y+124)
			if row.action in ["attack","fuel","cash"]:_field("field:value","敌群编号" if row.action=="attack" else "变化量",int(row.value),y+124)
			_field("field:text","通报",row.text if row.text!="" else "编辑内容",y+162)
			_txt("每条规则只触发一次",1021,431,14,MUTED)
		else:
			var wagon:Dictionary=catalog.wagons[row.wagon_id]
			_txt(wagon.name,1021,y+24,17,TEXT,232,0,true)
			for j in int(wagon.get("turret_slots",0)):
				var tid:String=row.turrets[j] if j<row.turrets.size() else ""
				var free:="空炮位"
				for k in mini(j,row.turrets.size()):
					if row.turrets[k]!="" and k+catalog.turrets[row.turrets[k]].slots_required>j:free="跨槽占用"
				_field("mount:"+str(j),"%d 号炮位"%(j+1),free if tid=="" else catalog.turrets[tid].name,y+35+j*36)
			_txt("编组配发，军费单独计算",1021,449,14,MUTED)
		_btn("move:-1","‹  前移",1020,465,117)
		_btn("move:1","后移  ›",1144,465,118)
	elif tools==1:
		art.ground.thumbnail(hud,terrain,Rect2(1021,165,240,122),false)
		_txt(art.ground.TERRAINS[terrain],1021,318,19,TEXT)
		_txt("笔刷半径   %d u"%brush,1021,354,16,MUTED)
		_btn("minus","−",1020,369,117)
		_btn("plus","+",1144,369,118)
		_txt("按住左键涂抹，右键擦除",1021,440,15,TEXT)
		_txt("土路横穿轨道可设道闸" if terrain=="road" else "每一笔均可单独撤销",1021,469,15,MUTED)
		_btn("generate","F4   自动生成地形",1020,508,242,36,true)
		return
	elif selected=="nodes" and has:
		var n:Dictionary=graph.nodes[row.id]
		_field("field:label","站名",row.label,y)
		_txt("X   %d     Y   %d"%[n.pos.x,n.pos.y],1021,y+64,15,MUTED)
		if n.type=="junction":
			_field("field:trunk","主干",_edge_name(n.trunk,n.id),y+83)
			_field("branch","默认岔向",_edge_name(n.branches[n.switch_index],n.id),y+125)
			_txt("点击岔向切换    ·    Q",1021,y+188,14,MUTED)
		elif n.type=="buffer":_btn("start","已设为出发站" if row.id==doc.start else "设为出发站",1021,y+90,241,32,row.id==doc.start)
		else:_txt("通过站    ·    2 条接轨",1021,y+116,15,MUTED)
		_btn("draw" if anchor=="" else "end","从此处铺轨" if anchor=="" else "结束连续铺轨",1021,387,241,35)
		_btn("goal","设为任务目标",1021,430,241,35)
	elif selected=="edges" and has:
		_txt(_edge_name(row.id,row.to),1021,189,15,TEXT)
		_txt("至    "+str(graph.nodes[row.to].label),1021,224,15,TEXT)
		_txt("距离   %d u"%graph.edges[row.id].length,1021,271,18,GREEN)
		_txt("%d 个弯点    ·    拖动方块调弯"%(row.points.size()-2),1021,309,14,MUTED,236)
		_btn("straight","拉直轨道",1021,350,241)
	elif selected=="props" or tools==4:
		var kind:String=row.kind if has else prop
		art.ground.thumbnail(hud,kind,Rect2(1022,159,234,136),true)
		_txt(art.ground.PROPS[kind],1021,321,18,TEXT)
		_field("rotate","转动 45°","%d°"%row.get("rotation",rotation_deg),340)
		_txt("比例    %.2f"%row.get("scale",factor),1021,405,16,TEXT)
		_btn("minus","−",1020,419,117)
		_btn("plus","+",1144,419,118)
	elif selected=="enemies" or tools==5:
		var id:String=row.kind if has else hostile
		var unit:Dictionary=catalog.enemies[id]
		_unit(hud,id,Rect2(1053,147,165,158))
		_txt(unit.name,1021,317,19,TEXT,240)
		_txt("耐久  %d     火力间隔  %.1f s"%[unit.max_hp,unit.reload_sec],1021,346,15,MUTED,240)
		if has:
			_field("field:group","敌群编号",int(row.group),365)
			_field("field:delay","延迟部署","%d 秒"%row.delay,403)
		var inactive:bool=has and row.group>0 and not doc.events.any(func(ev):return ev.action=="attack" and ev.value==row.group)
		_txt("本组缺少派出敌群触发器" if inactive else "0 直接部署，其他组等待触发",1021,474,14,AMBER if inactive else MUTED,242)
	else:
		if tools in [2,3]:
			_txt("01   点击起点或已有轨道",1021,194,16,TEXT,240)
			_txt("02   Shift 点选弯道控制点",1021,231,16,TEXT,240)
			_txt("03   点击下一站接通线路",1021,268,16,TEXT,240)
			_txt("接入轨道中段自动分割",1021,329,15,MUTED)
			_txt("接通第三条线自动设岔",1021,357,15,MUTED)
		else:
			_field("tool:9","开局军费","$ %d"%doc.cash,y)
			_field("tool:8","机车",catalog.locos[doc.loco].name,y+39)
			_field("tool:6","目标","%d 项"%doc.tasks.size(),y+78)
			_field("tool:7","触发器","%d 条"%doc.events.size(),y+117)
			_field("tool:5","敌军","%d 个单位"%doc.enemies.size(),y+156)
			_field("tool:9","出发时刻",_hour_label()+("    循环" if doc.get("day_seconds",0)>0 else "    固定"),y+195)
			_txt("始发    "+str(graph_node(doc.start).get("label","尚未设置")),1021,405,15,GREEN,232)
			for i in 3:_txt(str(doc.briefing).substr(i*15,15),1021,440+23*i,15,MUTED,236)
		_btn("check","检查轨道和任务",1020,514,242)
		return
	if has:_btn("delete","删除选中项    Del",1020,514,242)

func _dialog()->void:
	hits.clear()
	_box(0,0,1280,720,Color("03090fc4"))
	var h:=504 if popup in ["list","help"] else 216
	var top:=360-h/2
	_box(350,top,580,h,PANEL)
	hud.draw_rect(Rect2(350,top,580,h),RULE,false,2)
	_box(350,top,4,54,Kit.AMBER)
	_txt("操作速查" if popup=="help" else caption,375,top+35,19,TEXT,520,0,true)
	if popup=="list":
		for i in range(9*page2,mini(9*page2+9,choices.size())):
			_btn("popup:"+str(i),choices[i][1],375,top+56+42*(i%9),530,38)
		_btn("pages:-1","‹",375,top+450,67)
		_txt("%d / %d"%[page2+1,ceili(choices.size()/9.0)],452,top+472,16,TEXT,95,HORIZONTAL_ALIGNMENT_CENTER)
		_btn("pages:1","›",560,top+450,67)
	elif popup=="help":
		var lines:=["1–0    切换工具    ·    滚轮缩放    ·    中键平移    ·    Home 全图","2    拖动绘制，右键擦除。方括号调整笔刷大小。","F4    自动地形与道口。点道口或道岔数量定位。","3    点击连续铺轨，Shift 点击加弯点，右键收笔。","4    点击轨道增站。接第三条轨道成岔，Q 切换默认岔向。","1    拖动站点，双击轨道加弯点。拖至其他轨道可吸附。","5 / 6    建筑与敌军。选择敌群编号，在触发器派出该组。","7 / 8    顺序目标与触发器。停车任务需在站点附近停稳。","9 / 0    开局编组、军费、天气、出发时刻与昼夜循环。","F5 剧本试玩，F6 快速试车，F7 继承编组和军费出战。","Ctrl + Z / Y    撤销与重做。Ctrl + S 保存，Ctrl + O 打开。","将地图目录中的 JSON 交给其他玩家，放到同一目录即可打开。"]
		for i in lines.size():_txt(lines[i],375,top+79+32*i,15,TEXT if i%2==0 else MUTED,539)
	elif popup=="ask":_btn("popup:0",choices[0][1],375,top+h-54,250,34,true)
	else:_btn("ok","确认    Enter",375,top+h-54,250,34,true)
	_btn("cancel","关闭    Esc",681,top+h-54,224)
