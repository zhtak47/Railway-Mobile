extends RefCounted

# ROW-G15 松川盐滩四线可选订单。
# 全部状态落在 sim.combat_stats.dispatch：
#   dispatch["contract"]     给界面读的 {name,goal,reward,state,reply,route}
#   dispatch["contract_mem"] 订单内部的累计量（低速秒数、基线和终局抢修次数）
# 不新增接受键：开局/进入该路线即开放，按实际行车操作结算。
# 不改主线清单、检查点策略和战斗段；只在既有窗口内读状态并给物资/维修后果。

const QING_NINE := "09-09!"
const RED_EDGE := "a-c"
const K_RADIUS := 700.0
const WHISTLE_RADIUS := K_RADIUS + 50.0
const K_LOW_KMH := 20.0
const K_LOW_TIME := 3.0
const K_Z_MISS := 1600.0
const F_RADIUS := 1100.0
const F_LOW_KMH := 25.0
const F_LOW_TIME := 3.0
const F_Q_MISS := 1500.0
const NINE_MISS_DIST := 900.0
const AFTER_NINE := ["X-X2", "X2-10", "10-u", "u-F", "F-p", "F-yard", "yard-21", "yard-24", "p-h", "p-z", "z-h", "h-H"]
const MOVING_KMH := 0.5
const Z_RADIUS := 700.0
const Z_LOW_KMH := 20.0
const Z_LOW_TIME := 3.0
const NORTH_RECON_RADIUS := 700.0
const NORTH_RECON_KMH := 25.0
const NORTH_RECON_TIME := 2.0
const X_STOP_RADIUS := 700.0
const X_STOP_KMH := 0.5
const X_STOP_TIME := 1.0
const X_WARN_RADIUS := 1800.0

const TEMPLATES := {
	0: {"name": "港堤红布车", "goal": "港外击毁红布机枪卡车", "reward": "免去回援、补油修车",
		"reply": "港外红布车出现，击毁后再进渔浦。"},
	1: {"name": "铁山矿站", "goal": "矿站按 W 或时速不超 20 行车 3 秒", "reward": "道班随车检修",
		"reply": "铁山矿站按 W，或时速不超 20 行车 3 秒。"},
	2: {"name": "松岛机场", "goal": "时速不超 25 侦察 3 秒，或击溃鹰堡守队", "reward": "补充能源并修车",
		"reply": "松岛机场压到 25 以内 3 秒，或击溃鹰堡守队。"},
	3: {"name": "09道班", "goal": "经09支线领料后跟车", "reward": "终局自动抢修一次",
		"reply": "经09反向支线领料，检修班随车。"},
}


static func preview(route: int) -> Dictionary:
	if not TEMPLATES.has(route):
		return {}
	var out: Dictionary = (TEMPLATES[route] as Dictionary).duplicate(true)
	out["state"] = "open"
	out["route"] = route
	return out


# Mission.begin 调用：本趟开始即建单；09 线路只在探索版把补给点装上以后才建单。
static func begin(s) -> void:
	var d := _disp(s)
	if d.is_empty():
		return
	var route := int(d.get("route", -1))
	if not TEMPLATES.has(route):
		return
	if _valid(d.get("contract")) and _mem_route(d.get("contract_mem")) == route:
		return
	if not _activated(s, route):
		return
	d["contract"] = preview(route)
	d["contract_mem"] = _blank_mem(route)
	if _operations(s):
		_ops_begin(s, d["contract"], d["contract_mem"], route)
	_announce_open(s, d["contract"])


# 从 Mission.step 每帧调用；dt=0 表示只补状态不累计。
static func step(s, dt: float) -> void:
	if s == null or String(s.phase) != "playing":
		return
	var d := _disp(s)
	if d.is_empty():
		return
	var route := int(d.get("route", -1))
	if not TEMPLATES.has(route):
		return
	if not _valid(d.get("contract")):
		if not _activated(s, route):
			return
		d["contract"] = preview(route)
		d["contract_mem"] = _blank_mem(route)
		if _operations(s):
			_ops_begin(s, d["contract"], d["contract_mem"], route)
			_announce_open(s, d["contract"])
		elif _past_window(s, route):
			d.contract.state = "missed"
			d.contract.legacy = true
			d.contract.reply = "旧车次已过委托区段，本趟只结算主单与护送。"
			s._emit("G15_NOTICE", {"message":d.contract.reply})
		else:
			_announce_open(s, d["contract"])
		return
	if _mem_route(d.get("contract_mem")) != route:
		# 契约状态还在（done/missed 不重发），只补内部累计量。
		d["contract_mem"] = _blank_mem(route)
	var c: Dictionary = d["contract"]
	var mem: Dictionary = d["contract_mem"]
	if _operations(s) and String(c.get("state", "")) == "open" and not bool(mem.get("ops_ready", false)):
		_ops_begin(s, c, mem, route)
	if String(c.get("state", "")) == "open":
		if _operations(s):
			match route:
				0: _ops_open_0(s, d, c, mem, dt)
				1: _ops_open_1(s, d, c, mem, dt)
				2: _ops_open_2(s, d, c, mem, dt)
				3: _ops_open_3(s, d, c, mem, dt)
		else:
			match route:
				0: _open_0(s, d, c, mem, dt)
				1: _open_1(s, d, c, mem, dt)
				2: _open_2(s, d, c, mem, dt)
				3: _open_3(s, d, c, mem, dt)
	elif String(c.get("state", "")) == "done":
		_done_step(s, c, mem)


# W 键 → run.contract_whistle()。只对 1 号线“铁山矿站”的鸣笛分支生效。
static func whistle(s) -> String:
	if s == null or String(s.phase) != "playing":
		return ""
	var d := _disp(s)
	if int(d.get("route", -1)) != 1 or not _valid(d.get("contract")) or not (d.get("contract_mem") is Dictionary):
		return "本趟订单不需要鸣笛。"
	var c: Dictionary = d["contract"]
	var mem: Dictionary = d["contract_mem"]
	if String(c.state) == "done":
		return "铁山矿站信号已确认。"
	if String(c.state) != "open":
		return "已过铁山矿站，本趟订单不再受理。"
	var loco: Dictionary = s.player.find_loco()
	if loco.is_empty():
		return ""
	if _operations(s):
		if (loco.get("pos", Vector2.ZERO) as Vector2).distance_to(_pos(s, "K")) <= WHISTLE_RADIUS:
			if int(mem.get("stage", 0)) == 0:
				_ops_route1_stage1(s, c, mem)
				return String(c.reply)
			return "道班已应答；到Z前保持低速行进。"
		return "铁山矿站不在鸣笛范围内，先开到K站附近。"
	if (loco.get("pos", Vector2.ZERO) as Vector2).distance_to(_pos(s, "K")) <= WHISTLE_RADIUS:
		_finish(s, d, c, mem, "whistle", "铁山矿站应答：鸣笛收到，道班随车复紧。", 60.0, 0.0)
		return String(c.reply)
	return "铁山矿站不在鸣笛范围内，先开到K站附近。"


# ---------------------------------------------------------------- 二期运营支线
# 新总开关在 dispatch.operations；旧车次不写这个键，永远仍走上面的旧单步规则。
# 二阶段只记在 contract_mem.stage 与既有 low_t/charge 中，随检查点一起回滚；
# 阶段推进、完成和错过都在 step 中，不依赖新的按钮或新的存档槽。

static func _operations(s) -> bool:
	if s == null:
		return false
	var stats = s.combat_stats
	if not (stats is Dictionary):
		return false
	var d = stats.get("dispatch", {})
	return d is Dictionary and bool(d.get("operations", false))


static func _ops_set(s, c: Dictionary, mem: Dictionary, stage: int, goal: String, reply: String, message := "") -> void:
	mem["stage"] = stage
	c["goal"] = _clip(goal, 24)
	c["reply"] = _clip(reply, 30)
	if message != "":
		s._emit("G15_NOTICE", {"message": "【订单进度】" + message})


static func _ops_reply(c: Dictionary, text: String) -> void:
	c["reply"] = _clip(text, 30)


static func _ops_miss(s, d: Dictionary, c: Dictionary, mem: Dictionary, text: String) -> void:
	_miss(s, d, c, mem, text)
	c["goal"] = _clip("本单已错过", 24)


static func _ops_begin(s, c: Dictionary, mem: Dictionary, route: int) -> void:
	mem["ops_ready"] = true
	mem["stage"] = 0
	mem["low_t"] = 0.0
	mem["x_warned"] = false
	mem["north_clear"] = false
	match route:
		0: _ops_set(s, c, mem, 0, "先击毁红布车，再交客12", "红布车得手后回渔浦交客12；失手不补星。")
		1: _ops_set(s, c, mem, 0, "K站鸣笛或慢行，再到Z前低速护送", "先K站W鸣笛或低速行进3秒，再到Z前低速行进3秒。")
		2: _ops_set(s, c, mem, 0, "鹰堡清哨或慢行，再到松岛机场侦察", "先鹰堡清哨或在侦察点慢行2秒，再到松岛机场行进3秒。")
		3: _ops_set(s, c, mem, 0, "09接班后到X前停稳接应", "经09支线接班，再到东场口X附近停稳1秒。")


static func _ops_open_0(s, d: Dictionary, c: Dictionary, mem: Dictionary, _dt: float) -> void:
	var b := _battle(s)
	if b.is_empty():
		return
	var stage := int(mem.get("stage", 0))
	if stage == 1:
		if s.done("B"):
			_finish(s, d, c, mem, "intercept", "红布车已截停，客12交妥，本单结清。", 55.0, 12.0)
		return
	var loco: Dictionary = s.player.find_loco()
	if loco.is_empty():
		return
	var edge := String(loco.get("edge_id", ""))
	var red: Dictionary = b.get("red", {}) if b.get("red") is Dictionary else {}
	var segs: Dictionary = b.get("segments", {}) if b.get("segments") is Dictionary else {}
	var dep: Dictionary = segs.get("depart", {}) if segs.get("depart") is Dictionary else {}
	var dep_active := not dep.is_empty() and not bool(dep.get("ended", false))
	if edge == RED_EDGE:
		mem["seen_ac"] = true
	if dep_active:
		mem["dep_seen"] = true
	# 只有靠实际击毁才会设置 red.destroyed；被系统撤走/脱逃不会设置。
	if not s.done("B") and bool(red.get("destroyed", false)) and not bool(b.get("final_fired", false)):
		_ops_set(s, c, mem, 1, "回渔浦交客12，完成本单", "红布车已击毁；回渔浦交客12结单。", "红布车已实击毁；回渔浦交客12后结单。")
		return
	if s.done("B"):
		_ops_miss(s, d, c, mem, "先交客12，未在港外截停，不补本单星。")
		return
	if dep_active:
		return
	if bool(mem.get("dep_seen", false)) or (bool(mem.get("seen_ac", false)) and edge != RED_EDGE):
		_ops_miss(s, d, c, mem, "红布车已脱逃，虎岭可再拦，不补本单星。")
		return
	if s.done("C") or s.done("D") or s.done("E") or s.done("H") or (edge not in [RED_EDGE, "A-a"] and (loco.get("pos", Vector2.ZERO) as Vector2).distance_to(_pos(s, "a")) > 2600.0):
		_ops_miss(s, d, c, mem, "已绕过港外红布车，本单错过。")


static func _ops_route1_stage1(s, c: Dictionary, mem: Dictionary) -> void:
	mem["low_t"] = 0.0
	_ops_set(s, c, mem, 1, "到Z前保持<=20km/h行进3秒", "道班随车；到Z前保持<=20km/h行进3秒。", "道班已随车，去Z前低速护送。")


static func _ops_open_1(s, d: Dictionary, c: Dictionary, mem: Dictionary, dt: float) -> void:
	var loco: Dictionary = s.player.find_loco()
	if loco.is_empty():
		return
	var pos: Vector2 = loco.get("pos", Vector2.ZERO)
	var speed := absf(float(s.player.speed_kmh))
	var edge := String(loco.get("edge_id", ""))
	var stage := int(mem.get("stage", 0))
	var dist_k := pos.distance_to(_pos(s, "K"))
	var at_k := dist_k <= K_RADIUS
	if at_k:
		mem["seen_k"] = true
	var passed: bool = s.done("B") or s.done("C") or s.done("D") or s.done("E") or s.done("H")
	if stage == 0:
		if at_k and speed > MOVING_KMH and speed <= K_LOW_KMH:
			mem["low_t"] = float(mem.get("low_t", 0.0)) + dt
		else:
			mem["low_t"] = 0.0
		if at_k and float(mem.get("low_t", 0.0)) + 0.000001 >= K_LOW_TIME:
			_ops_route1_stage1(s, c, mem)
			return
		if passed or (bool(mem.get("seen_k", false)) and not at_k and (dist_k > K_RADIUS + 800.0 or edge not in ["L-K", "K-Z"])):
			_ops_miss(s, d, c, mem, "未在K站完成道班接应，本单错过。")
			return
		_ops_reply(c, "K站应保持<=20km/h行进3秒或按W鸣笛。")
		return
	var at_z := edge == "K-Z" and pos.distance_to(_pos(s, "Z")) <= Z_RADIUS
	if at_z and speed > MOVING_KMH and speed <= Z_LOW_KMH:
		mem["low_t"] = float(mem.get("low_t", 0.0)) + dt
	else:
		mem["low_t"] = 0.0
	if at_z and float(mem.get("low_t", 0.0)) + 0.000001 >= Z_LOW_TIME:
		_finish(s, d, c, mem, "slow", "铁山矿站：护送完成，道班复紧。", 60.0, 0.0)
		return
	if passed or edge not in ["L-K", "K-Z"]:
		_ops_miss(s, d, c, mem, "未在Z前完成低速护送，本单错过。")
		return
	_ops_reply(c, "Z前应继续保持<=20km/h行进 %.1f/3秒。" % minf(float(mem.get("low_t", 0.0)), Z_LOW_TIME))


static func _ops_route2_stage1(s, c: Dictionary, mem: Dictionary, cleared: bool) -> void:
	mem["low_t"] = 0.0
	mem["north_clear"] = cleared
	_ops_set(s, c, mem, 1, "到松岛机场<=25km/h行进侦察3秒", "鹰堡已通过；到松岛机场保持<=25km/h行进3秒。", "鹰堡已通过，去松岛机场低速侦察。")


static func _ops_past_north_airport(s, loco: Dictionary) -> bool:
	if s.done("21") or s.done("24") or s.done("H"):
		return true
	var edge := String(loco.get("edge_id", ""))
	if edge == "f-q" and float(loco.get("raw_s", 0.0)) > F_Q_MISS:
		return true
	if edge in ["q-x", "y-x", "08-q", "X2-R", "R-11", "B2-v", "v-u", "u-F", "F-p", "F-yard", "yard-21", "yard-24", "p-h", "p-z", "z-h", "h-H"]:
		return true
	return _past_nine(s, loco)


static func _ops_open_2(s, d: Dictionary, c: Dictionary, mem: Dictionary, dt: float) -> void:
	var loco: Dictionary = s.player.find_loco()
	if loco.is_empty():
		return
	var b := _battle(s)
	var pos: Vector2 = loco.get("pos", Vector2.ZERO)
	var speed := absf(float(s.player.speed_kmh))
	var edge := String(loco.get("edge_id", ""))
	var stage := int(mem.get("stage", 0))
	var at_air := pos.distance_to(_pos(s, "f")) <= F_RADIUS
	if stage == 0:
		var north: Dictionary = {}
		var segs: Dictionary = b.get("segments", {}) if b.get("segments") is Dictionary else {}
		if segs.get("north_o") is Dictionary:
			north = segs["north_o"]
		if _north_cleared(b, north):
			_ops_route2_stage1(s, c, mem, true)
			return
		var at_recon := edge == "k-o" and pos.distance_to(_pos(s, "o")) <= NORTH_RECON_RADIUS
		if at_recon and speed > MOVING_KMH and speed <= NORTH_RECON_KMH:
			mem["low_t"] = float(mem.get("low_t", 0.0)) + dt
		else:
			mem["low_t"] = 0.0
		if at_recon and float(mem.get("low_t", 0.0)) + 0.000001 >= NORTH_RECON_TIME:
			_ops_route2_stage1(s, c, mem, false)
			return
		if _ops_past_north_airport(s, loco):
			_ops_miss(s, d, c, mem, "未在鹰堡清哨或慢行侦察，本单错过。")
			return
		if at_air:
			_ops_reply(c, "先回鹰堡清哨或慢行侦察，机场不作数。")
		else:
			_ops_reply(c, "鹰堡清哨，或在鹰堡侦察点<=25km/h行进2秒。")
		return
	if at_air and speed > MOVING_KMH and speed <= F_LOW_KMH:
		mem["low_t"] = float(mem.get("low_t", 0.0)) + dt
	else:
		mem["low_t"] = 0.0
	if at_air and float(mem.get("low_t", 0.0)) + 0.000001 >= F_LOW_TIME:
		if bool(mem.get("north_clear", false)):
			_finish(s, d, c, mem, "clear", "鹰堡清哨、松岛机场补给搬妥。", 85.0, 20.0)
		else:
			_finish(s, d, c, mem, "scout", "鹰堡侦察通过，机场补给搬妥。", 45.0, 25.0)
		return
	if _ops_past_north_airport(s, loco):
		_ops_miss(s, d, c, mem, "未在松岛机场完成低速侦察，本单错过。")
		return
	_ops_reply(c, "松岛机场应继续保持<=25km/h行进 %.1f/3秒。" % minf(float(mem.get("low_t", 0.0)), F_LOW_TIME))


static func _ops_open_3(s, d: Dictionary, c: Dictionary, mem: Dictionary, dt: float) -> void:
	var stage := int(mem.get("stage", 0))
	if stage == 0:
		if s.collected_bonuses.has("09"):
			mem["low_t"] = 0.0
			mem["x_warned"] = false
			_ops_set(s, c, mem, 1, "到X前停稳1秒接应检修班", "检修班已接班；到东场口X附近停稳1秒。", "检修班已接班；到X前停稳1秒接应。")
			return
		var loco: Dictionary = s.player.find_loco()
		if loco.is_empty():
			return
		if _past_nine(s, loco) or s.done("21") or s.done("24") or s.done("H"):
			_ops_miss(s, d, c, mem, "未在09支线接班，本单错过。")
			return
		_ops_reply(c, "到09反向支线接班，再往X前停稳1秒接应。")
		return
	var loco2: Dictionary = s.player.find_loco()
	if loco2.is_empty():
		return
	var pos: Vector2 = loco2.get("pos", Vector2.ZERO)
	var edge := String(loco2.get("edge_id", ""))
	var near_x := pos.distance_to(_pos(s, "X")) <= X_STOP_RADIUS
	var at_x := near_x and edge in ["09-X", "X-X2", "x-X"]
	if not bool(mem.get("x_warned", false)) and pos.distance_to(_pos(s, "X")) <= X_WARN_RADIUS and edge in ["09-X", "X-X2", "x-X"]:
		mem["x_warned"] = true
		s._emit("G15_NOTICE", {"message": "【订单进度】前方X是检修班接应点，停稳1秒即可。"})
	if at_x and absf(float(s.player.speed_kmh)) <= X_STOP_KMH:
		mem["low_t"] = float(mem.get("low_t", 0.0)) + dt
	else:
		mem["low_t"] = 0.0
	if at_x and float(mem.get("low_t", 0.0)) + 0.000001 >= X_STOP_TIME:
		c["state"] = "done"
		c["goal"] = _clip("接应完成，终局自动抢修一次", 24)
		c["reply"] = _clip("检修班已接应：终局自动抢修一次。", 30)
		mem["outcome"] = "crew"
		mem["charge"] = int(mem.get("charge", 0)) + 1
		s._emit("G15_NOTICE", {"message": "【订单完成】%s：%s（%s）" % [String(c.name), String(c.reply), String(c.reward)]})
		return
	if s.done("21") or s.done("24") or s.done("H") or (edge not in ["09-09!", "g-09", "09-X", "X-X2", "x-X"] and not at_x):
		_ops_miss(s, d, c, mem, "未在X附近停稳接应，本单错过。")
		return
	if at_x:
		_ops_reply(c, "X接应：停稳 %.1f/1秒。" % minf(float(mem.get("low_t", 0.0)), X_STOP_TIME))
	else:
		_ops_reply(c, "到东场口X附近停稳1秒接应。")



# ---------------------------------------------------------------- 四条订单

static func _open_0(s, d, c, mem, dt: float) -> void:
	var loco: Dictionary = s.player.find_loco()
	var b := _battle(s)
	if loco.is_empty() or b.is_empty():
		return
	var eid := String(loco.get("edge_id", ""))
	var red: Dictionary = b.get("red", {}) if b.get("red") is Dictionary else {}
	var segs: Dictionary = b.get("segments", {}) if b.get("segments") is Dictionary else {}
	var dep: Dictionary = segs.get("depart", {}) if segs.get("depart") is Dictionary else {}
	var dep_active: bool = not dep.is_empty() and not bool(dep.get("ended", false))
	if eid == RED_EDGE:
		mem["seen_ac"] = true
	if dep_active:
		mem["dep_seen"] = true
	# 只在港外段里击毁才算；虎岭终局即使把 destroyed 置真也不补交。
	if bool(mem.get("dep_seen", false)) and bool(red.get("destroyed", false)) and not bool(b.get("final_fired", false)):
		_finish(s, d, c, mem, "intercept", "红布车已毁，虎岭不再回援。", 55.0, 12.0)
		return
	if dep_active:
		return
	if bool(mem.get("dep_seen", false)) or (bool(mem.get("seen_ac", false)) and eid != RED_EDGE):
		_miss(s, d, c, mem, "红布车已脱逃，虎岭可能回援。")
		return
	# 兜底：交了客、或从海津岔口绕去别线，都算错过，不能一路 open 到虎岭。
	if s.done("B") or s.done("C") or s.done("D") or s.done("E") or s.done("H"):
		_miss(s, d, c, mem, "已绕过港外红布车，本趟订单作废。")
		return
	if eid not in [RED_EDGE, "A-a"] and (loco.get("pos", Vector2.ZERO) as Vector2).distance_to(_pos(s, "a")) > 2600.0:
		_miss(s, d, c, mem, "已绕过港外红布车，本趟订单作废。")


static func _open_1(s, d, c, mem, dt: float) -> void:
	var loco: Dictionary = s.player.find_loco()
	if loco.is_empty():
		return
	var pos: Vector2 = loco.get("pos", Vector2.ZERO)
	var dist := pos.distance_to(_pos(s, "K"))
	var speed := absf(float(s.player.speed_kmh))
	if dist <= K_RADIUS:
		mem["seen_k"] = true
		if speed <= K_LOW_KMH:
			mem["low_t"] = float(mem.get("low_t", 0.0)) + dt
			if float(mem.low_t) >= K_LOW_TIME:
				_finish(s, d, c, mem, "slow", "铁山矿站应答：低速短停，道班随车复紧。", 60.0, 0.0)
		else:
			mem["low_t"] = 0.0
		return
	mem["low_t"] = 0.0
	var eid := String(loco.get("edge_id", ""))
	var missed := (eid == "K-Z" and float(loco.get("raw_s", 0.0)) > K_Z_MISS)
	missed = missed or (bool(mem.get("seen_k", false)) and (dist > 1500.0 or (eid not in ["L-K", "K-Z"] and dist > 1400.0)))
	# 绕路/已过站的兜底：交了渔浦客或走上 K 之后的下游边，都算错过。
	missed = missed or s.done("B") or s.done("C") or s.done("D") or s.done("E") or s.done("H")
	missed = missed or eid in ["Z-02", "02-V", "V-c", "c-B", "b-T", "T-w"]
	if missed:
		_miss(s, d, c, mem, "已过铁山矿站，道班未能确认。")


static func _open_2(s, d, c, mem, dt: float) -> void:
	var loco: Dictionary = s.player.find_loco()
	var b := _battle(s)
	if loco.is_empty() or b.is_empty():
		return
	var segs: Dictionary = b.get("segments", {}) if b.get("segments") is Dictionary else {}
	var north: Dictionary = segs.get("north_o", {}) if segs.get("north_o") is Dictionary else {}
	var eid := String(loco.get("edge_id", ""))
	var pos: Vector2 = loco.get("pos", Vector2.ZERO)
	var dist := pos.distance_to(_pos(s, "f"))
	# 击溃守队在每一帧先判（段内自己的全部单位被击毁），不需要等车进入机场 1100u；
	# 一旦冲过窗口还没打完，下面的 missed 分支会把订单结掉。
	if _north_cleared(b, north):
		_finish(s, d, c, mem, "clear", "鹰堡守队已击溃，机场补给已缴获。", 85.0, 20.0)
		return
	if dist <= F_RADIUS:
		mem["seen_f"] = true
		var speed := absf(float(s.player.speed_kmh))
		if speed <= F_LOW_KMH:
			mem["low_t"] = float(mem.get("low_t", 0.0)) + dt
			if float(mem.low_t) >= F_LOW_TIME:
				_finish(s, d, c, mem, "scout", "松岛机场低速侦察完毕，补给已搬上车。", 45.0, 25.0)
		else:
			mem["low_t"] = 0.0
		return
	mem["low_t"] = 0.0
	var missed := (eid == "f-q" and float(loco.get("raw_s", 0.0)) > F_Q_MISS)
	missed = missed or (bool(mem.get("seen_f", false)) and (dist > 1800.0 or (eid not in ["o-f", "f-q"] and dist > 1500.0)))
	# 绕路（从 Y 直接走 y-x）或已接完油罐：已过松岛机场，不再到虎岭还 open。
	missed = missed or s.done("21") or s.done("24") or s.done("H")
	missed = missed or _past_nine(s, loco) or eid in ["y-x", "q-x", "08-q"]
	if missed:
		_miss(s, d, c, mem, "已过松岛机场，本趟订单无法补办。")


# _track_units records actual exit reasons before expired units are compacted.
# Pending, withdrawn and escaped defenders never count as kills.
static func _north_cleared(b: Dictionary, north: Dictionary) -> bool:
	var units: Array = north.get("units",[])
	if units.is_empty(): return false
	for uid in units:
		if b.track.get(uid,{}).get("dead_reason","") != "destroyed": return false
	return true


static func _open_3(s, d, c, mem, dt: float) -> void:
	# 必须实际在 09! 支线上领到补给点（BONUS_COLLECTED 的 collected_bonuses["09"]）。
	if s.collected_bonuses.has("09"):
		var extra := 1
		c["state"] = "done"
		c["reply"] = _clip("检修班领料上车，终局自动抢修一次。", 30)
		mem["outcome"] = "crew"
		mem["charge"] = int(mem.get("charge", 0)) + extra
		s._emit("G15_NOTICE", {"message": "【订单完成】%s：%s（%s）" % [String(c.name), String(c.reply), String(c.reward)]})
		return
	var loco: Dictionary = s.player.find_loco()
	if loco.is_empty():
		return
	if _past_nine(s, loco) or s.done("21") or s.done("24") or s.done("H"):
		_miss(s, d, c, mem, "已过东场口，09道班本趟不再待命。")


# 检修班随车后的实质支援：终局战里第一次有存活车掉到 55% 以下时自动抢修一次。
static func _done_step(s, c, mem: Dictionary) -> void:
	if int(mem.get("route", -1)) != 3:
		return
	if int(mem.get("charge", 0)) <= 0:
		return
	var b := _battle(s)
	if b.is_empty():
		return
	var segs: Dictionary = b.get("segments", {}) if b.get("segments") is Dictionary else {}
	var final_on: bool = bool(b.get("final_fired", false)) or segs.has("final")
	if not final_on:
		return
	var hurt := false
	for car in s.player.cars:
		var hp := float(car.get("hp", 0.0))
		if hp > 0.0 and hp < float(car.get("max_hp", 0.0)) * 0.55:
			hurt = true
			break
	if not hurt:
		return
	var healed := _repair_train(s, 75.0)
	mem["charge"] = int(mem.get("charge", 1)) - 1
	mem["support_t"] = float(s.sim_time)
	if healed > 0.0:
		c["reply"] = _clip("检修班抢修：终局支援已用，全列复紧。", 30)
		s._emit("G15_NOTICE", {"message": "【检修班支援】终局自动抢修：全列修回 %d。" % int(round(healed))})


# ---------------------------------------------------------------- 结算与后果

static func _finish(s, d: Dictionary, c: Dictionary, mem: Dictionary, outcome: String, reply: String, repair: float, fuel: float) -> void:
	if String(c.get("state", "")) != "open":
		return
	c["state"] = "done"
	c["reply"] = _clip(reply, 30)
	mem["outcome"] = outcome
	var repaired := _repair_train(s, repair)
	var added := _add_fuel(s, fuel)
	var parts: Array = []
	if repaired > 0.0:
		parts.append("全列修回%d" % int(round(repaired)))
	if added > 0.0:
		parts.append("燃料+%d" % int(round(added)))
	var tail := "" if parts.is_empty() else "（%s）" % "，".join(parts)
	s._emit("G15_NOTICE", {"message": "【订单完成】%s：%s%s" % [String(c.name), String(c.reply), tail]})


static func _miss(s, d: Dictionary, c: Dictionary, mem: Dictionary, reply: String) -> void:
	if String(c.get("state", "")) != "open":
		return
	c["state"] = "missed"
	c["reply"] = _clip(reply, 30)
	mem["outcome"] = "missed"
	s._emit("G15_NOTICE", {"message": "【订单错过】%s：%s" % [String(c.name), String(c.reply)]})


static func _repair_train(s, amount: float) -> float:
	if amount <= 0.0:
		return 0.0
	var total := 0.0
	for car in s.player.cars:
		var hp := float(car.get("hp", 0.0))
		var mx := float(car.get("max_hp", 0.0))
		if hp > 0.0 and hp < mx:
			var before := hp
			car["hp"] = minf(mx, hp + amount)
			total += float(car.hp) - before
	return total


static func _add_fuel(s, amount: float) -> float:
	if amount <= 0.0:
		return 0.0
	var before := float(s.fuel_pct)
	s.fuel_pct = clampf(before + amount, 0.0, 100.0)
	return float(s.fuel_pct) - before


# ---------------------------------------------------------------- 辅助

static func _disp(s) -> Dictionary:
	if s == null:
		return {}
	var stats = s.combat_stats
	if stats is Dictionary and stats.get("dispatch") is Dictionary:
		return stats["dispatch"]
	return {}


static func _battle(s) -> Dictionary:
	if not (s.combat_stats.get("salt") is Dictionary):
		return {}
	var st: Dictionary = s.combat_stats["salt"]
	if st.get("battle") is Dictionary:
		return st["battle"]
	return {}


static func _valid(c) -> bool:
	if not (c is Dictionary):
		return false
	for key in ["name", "goal", "reward", "state", "reply"]:
		if not (c.get(key) is String):
			return false
	return String(c.get("state", "")) in ["open", "done", "missed"]


static func _mem_route(m) -> int:
	return int(m.get("route", -1)) if m is Dictionary else -1


static func _blank_mem(route: int) -> Dictionary:
	return {"route": route, "low_t": 0.0, "seen_ac": false, "dep_seen": false,
		"seen_k": false, "seen_f": false, "charge": 0, "outcome": ""}


static func _pos(s, id: String) -> Vector2:
	var nd = s.graph.nodes.get(id, {})
	return nd.get("pos", Vector2.ZERO) if nd is Dictionary else Vector2.ZERO


static func _has_nine(s) -> bool:
	if s.collected_bonuses.has("09") or s.dispatch.get("seen", {}).has(QING_NINE):
		return true
	var bonuses = s.bundle.get("level", {}).get("bonuses", [])
	if bonuses is Array:
		for b in bonuses:
			if b is Dictionary and String(b.get("id", "")) == "09" and String(b.get("edge_id", "")) == QING_NINE:
				return true
	return false


static func _activated(s, route: int) -> bool:
	return _has_nine(s) if route == 3 else TEMPLATES.has(route)


static func _past_nine(s, loco: Dictionary) -> bool:
	var eid := String(loco.get("edge_id", ""))
	if AFTER_NINE.has(eid):
		return true
	return (loco.get("pos", Vector2.ZERO) as Vector2).distance_to(_pos(s, "X")) <= NINE_MISS_DIST


static func _past_window(s, route: int) -> bool:
	# 清单键是 salt_world.JOBS 的 B/C/D/E/21/24/H（不是 m_pax 之类的 manifest id）。
	var loco: Dictionary = s.player.find_loco()
	if loco.is_empty():
		return false
	var eid := String(loco.get("edge_id", ""))
	if s.done("H"):
		return true
	match route:
		0:
			if s.done("B"):
				return true
			if eid == RED_EDGE:
				var b := _battle(s)
				var segs: Dictionary = b.get("segments", {}) if b.get("segments") is Dictionary else {}
				var dep = segs.get("depart", {})
				return not (dep is Dictionary) or dep.is_empty() or bool(dep.get("ended", false))
			return eid != "A-a"
		1:
			return s.done("B") or s.done("C") or s.done("D") or (eid == "K-Z" and float(loco.get("raw_s", 0.0)) > K_Z_MISS) or eid in ["Z-02", "02-V", "V-c", "c-B", "b-T", "T-w"]
		2:
			# 接护 06（E）时还没到松岛机场：不能因为 done(E) 判过站；只有接完油罐或走上松岛机场之后的边才算。
			return s.done("21") or s.done("24") or (eid == "f-q" and float(loco.get("raw_s", 0.0)) > F_Q_MISS) or eid in ["y-x", "q-x", "08-q", "x-X"] or _past_nine(s, loco)
		3:
			return _past_nine(s, loco) or s.done("21") or s.done("24")
	return false


static func _announce_open(s, c: Dictionary) -> void:
	s._emit("G15_NOTICE", {"message": "【可选订单】%s：%s（%s）" % [String(c.name), String(c.goal), String(c.reward)]})


static func _clip(text: String, max_len: int) -> String:
	var out := text
	while out.length() > max_len:
		out = out.substr(0, out.length() - 1)
	return out
