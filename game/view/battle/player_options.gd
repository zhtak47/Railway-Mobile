extends Control

signal dismissed

const Kit := preload("res://view/battle/field_kit.gd")
const Save := preload("res://sim/mission/haul_save.gd")
const FILE := "user://player_options.json"
const BUSES := [&"RailMix", &"RailScore", &"RailVehicle", &"RailEffects"]
const TRACKS := ["总音量","音乐","机车与环境","战斗与提示"]
const KEYS := ["volume","music","vehicle","effects"]
const ACTIONS := ["静音","驾驶台","恢复默认","返回主菜单"]
const W := 632
const RULE := Color("#536671")
var controls: Array[Control] = []
var muted := false
var fullscreen := false
var failed := false
var dirty := false
var save_timer := Timer.new()


func setup(sound: SoundController) -> void:
	hide()
	size = Vector2(W,477)
	# Keep Master's limiter intact. The two existing pan buses must sit after
	# RailEffects, since Godot sends each bus to the left.
	for i in BUSES.size():
		if AudioServer.get_bus_index(BUSES[i]) < 0:
			AudioServer.add_bus(i+1)
			AudioServer.set_bus_name(i+1,BUSES[i])
		if i > 0:
			AudioServer.set_bus_send(AudioServer.get_bus_index(BUSES[i]),BUSES[0])
	for side in [&"FieldLeft",&"FieldRight"]:
		var idx := AudioServer.get_bus_index(side)
		if idx >= 0:
			AudioServer.set_bus_send(idx,BUSES[3])
	sound.route_mix(BUSES[1],BUSES[2],BUSES[3])
	for i in TRACKS.size():
		var fader := HSlider.new()
		fader.step = 5
		fader.value = 100
		fader.add_theme_stylebox_override("slider",_track(Kit.INK))
		fader.add_theme_stylebox_override("grabber_area",_track(Kit.LIME))
		fader.add_theme_stylebox_override("grabber_area_highlight",_track(Kit.AMBER))
		fader.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		_add(fader,TRACKS[i],Rect2(186,78+52*i,335,40))
		fader.value_changed.connect(_adjusted.bind(i))
	for i in ACTIONS.size():
		var b := Button.new()
		for state in ["normal","hover","pressed","hover_pressed","focus"]:
			b.add_theme_stylebox_override(state,StyleBoxEmpty.new())
		_add(b,ACTIONS[i],Rect2(28+296*(i%2),303 if i<2 else 397,280,51))
		b.pressed.connect(_press.bind(i))
	save_timer.one_shot = true
	save_timer.wait_time = 0.25
	save_timer.timeout.connect(_save)
	add_child(save_timer)
	_load_settings()


func _add(item: Control,label: String,box: Rect2) -> void:
	item.accessibility_name = label
	item.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for event in [item.focus_entered,item.focus_exited,item.mouse_entered,item.mouse_exited]:
		event.connect(queue_redraw)
	add_child(item)
	item.position = box.position
	item.size = box.size
	controls.append(item)


func _track(ink: Color) -> StyleBoxFlat:
	var line := StyleBoxFlat.new()
	line.bg_color = ink
	line.content_margin_top = 4
	line.content_margin_bottom = 4
	line.set_corner_radius_all(2)
	return line


func _load_settings() -> void:
	var prefs := {}
	if Save.recover(FILE) and FileAccess.file_exists(FILE):
		var parsed:=JSON.new()
		if parsed.parse(FileAccess.get_file_as_string(FILE))==OK and parsed.data is Dictionary:
			prefs=parsed.data
	muted = prefs.get("mute") is bool and prefs.mute
	for i in KEYS.size():
		var gain = prefs.get(KEYS[i])
		var slider := controls[i] as HSlider
		if (gain is float or gain is int) and is_finite(gain):
			slider.set_value_no_signal(clampf(gain,0,100))
		_volume(i,slider.value)
	fullscreen = false
	if prefs.get("fullscreen") is bool and not OS.get_cmdline_args().has("--windowed"):
		_display(prefs.fullscreen)
	_labels()


func _save() -> void:
	if not dirty: return
	save_timer.stop()
	var prefs := {"mute":muted,"fullscreen":fullscreen}
	for i in KEYS.size():
		prefs[KEYS[i]] = int((controls[i] as HSlider).value)
	var tmp := "%s.%d.tmp"%[FILE,OS.get_process_id()]
	var text:=JSON.stringify(prefs)
	var handle := FileAccess.open(tmp,FileAccess.WRITE)
	failed = handle == null
	if handle:
		handle.store_string(text)
		handle.flush()
		failed = handle.get_error() != OK
		handle.close()
		if not failed: failed = FileAccess.get_file_as_string(tmp)!=text or not Save.replace_file(tmp,FILE)
		if failed: DirAccess.remove_absolute(tmp)
	dirty = failed
	queue_redraw()


func _exit_tree() -> void:
	_save()


func _volume(i: int,gain: float) -> void:
	var idx := AudioServer.get_bus_index(BUSES[i])
	AudioServer.set_bus_volume_db(idx,linear_to_db(gain / 100.0) if gain > 0 else -80.0)
	AudioServer.set_bus_mute(idx, gain <= 0.0 or (i == 0 and muted))


func _adjusted(value: float,i: int) -> void:
	_volume(i,value)
	dirty = true
	save_timer.start()
	queue_redraw()


func _display(on: bool) -> void:
	fullscreen = on
	get_tree().current_scene.left_pad = on


func _labels() -> void:
	controls[4].accessibility_name = "静音已开启" if muted else "静音已关闭"
	controls[5].accessibility_name = "驾驶台，左侧" if fullscreen else "驾驶台，右侧"


func _press(action: int) -> void:
	match action:
		0: muted = not muted
		1: _display(not fullscreen)
		2:
			muted = false
			for i in KEYS.size():
				(controls[i] as HSlider).value = 100
			_display(false)
		3:
			_save()
			hide()
			dismissed.emit()
			return
	_volume(0,(controls[0] as HSlider).value)
	_labels()
	dirty = true
	_save()


func open() -> void:
	show()
	controls[0].grab_focus()
	queue_redraw()


func handle(event: InputEvent) -> void:
	if not event.is_pressed(): return
	var index := maxi(0,controls.find(get_viewport().gui_get_focus_owner()))
	var dx := int(event.is_action_pressed("ui_right",true))-int(event.is_action_pressed("ui_left",true))
	if dx and index < KEYS.size():
		var slider := controls[index] as HSlider
		slider.value += dx * slider.step
		return
	if event.is_echo(): return
	if event.is_action_pressed("ui_cancel"):
		_press(3)
	elif event.is_action_pressed("ui_accept") and index >= KEYS.size():
		_press(index - KEYS.size())
	elif dx and index >= KEYS.size():
		controls[index ^ 1].grab_focus()
	elif event.is_action_pressed("ui_up") or event.is_action_pressed("ui_focus_prev"):
		controls[posmod(index-1,controls.size())].grab_focus()
	elif event.is_action_pressed("ui_down") or event.is_action_pressed("ui_focus_next"):
		controls[(index+1)%controls.size()].grab_focus()


func _text(label: String, x: float, y: float, px: int, color: Color, bold := false, width := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(Kit.font(bold),Vector2(x,y),label,align,width,px,color)


func _draw() -> void:
	Kit.tab_plate(self,Rect2(Vector2.ZERO,size),Color("#0b151ef5"),RULE,15)
	Kit.beam(self,Rect2(1,1,W-2,57))
	Kit.screw(self,Vector2(15,28))
	Kit.screw(self,Vector2(W-15,28))
	_text("游戏设置",32,39,25,Kit.PAPER,true)
	_text("无法保存，仅本次有效" if failed else "更改自动保存",280,36,16,Kit.WARNING if failed else Kit.MUTED,false,W-315,HORIZONTAL_ALIGNMENT_RIGHT)
	for i in TRACKS.size():
		var slider := controls[i] as HSlider
		var y := slider.get_rect().get_center().y
		var focused := slider.has_focus() or slider.get_rect().has_point(get_local_mouse_position())
		if focused:
			Kit.tab_plate(self,Rect2(23,y-23,W-46,46),Color("#22323c"),Color.TRANSPARENT)
			draw_rect(Rect2(23,y-23,3,46),Kit.AMBER)
		var color := Kit.AMBER if focused else Kit.PAPER
		_text(TRACKS[i],39,y+7,18,color,true)
		_text("%d%%"%slider.value,524,y+7,18,color,true,66,HORIZONTAL_ALIGNMENT_RIGHT)
	draw_line(Vector2(28,285),Vector2(W-28,285),RULE)
	draw_line(Vector2(28,375),Vector2(W-28,375),RULE)
	for i in ACTIONS.size():
		var b := controls[i+4] as Button
		var box := b.get_rect()
		var y := box.get_center().y
		var hot := b.has_focus() or b.is_hovered()
		var dark := i==3
		if dark:
			Kit.departure(self,box,hot,true)
		else:
			Kit.tab_plate(self,box,Color("#3b352c") if hot else Color("#182831"),Kit.AMBER if hot else RULE,9)
		var ink := Kit.INK if dark else (Kit.AMBER if hot else Kit.PAPER)
		if i < 2:
			var on := muted if i==0 else fullscreen
			Kit.lamp(self,Vector2(box.position.x+19,y),5,Kit.AMBER if i==0 else Kit.LIME,on)
			_text(ACTIONS[i],box.position.x+35,y+7,18,ink,true)
			var value := ("开" if muted else "关") if i==0 else ("左侧" if fullscreen else "右侧")
			_text(value,box.end.x-86,y+7,18,ink,true,64,HORIZONTAL_ALIGNMENT_RIGHT)
		else:
			_text(ACTIONS[i],box.position.x,y+7,18,ink,true,box.size.x,HORIZONTAL_ALIGNMENT_CENTER)
