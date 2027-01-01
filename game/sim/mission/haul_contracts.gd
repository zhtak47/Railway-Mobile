extends RefCounted

# Only the long-haul simulation owns these records. combat_stats is snapshotted
# with the consist, orders, crew and threat ledger.
const OFFERS := {
	"timber":["免河西空车押金，标出联络线入口","工具箱送到南岸，下一次吊运省 $150"],
	"survey":["查看采石场道岔占用及验线停车点","入线挂轨检车，平安通过验线点加 $210"],
	"reed":["下一份普通订单只增加 1 点威胁","南岸斜坡取第 4 袋，领一次免费抢修"],
	"pilot":["提前获知天气变化和候车地点","重返码头，再赶一次 48 秒夜渡加 $240"],
	"relay":["核对已发现的驻军类型","把仪表交到新仓，获得本趟另一项机务专长"],
	"steel":["获得一次免费改约机会","挂工程物资车送往新仓，加 $260"],
	"grain":["预估下一段天气下的停车距离","载重满 55%，最重车按耐久最多加 $300"],
	"airmail":["下次吊运多留 6 秒等候时间","进油库前交出加急件，加 $320"]
}
const LIMITS := {"timber":"停稳 3 秒","survey":"限速 32 km/h","reed":"收齐 3 袋","pilot":"每程 48 秒",
	"relay":"通过 3 哨","steel":"停稳 4 秒","grain":"限速 25 km/h","airmail":"进线起 93 秒"}
const LABELS := {"":"待选","active":"执行中","done":"已兑现","void":"已撤销","failed":"未达成"}
const EXTRA := {"survey":"contract_survey","steel":"contract_steel"}


static func _has(sim, key: String) -> bool:
	return sim.long_haul and sim.combat_stats.get("haul",{}).get(key,false)


static func deposit_free(sim) -> bool:
	return _has(sim,"deposit")


static func repair_free(sim) -> bool:
	return _has(sim,"repair")


static func consume_repair(sim) -> void:
	if repair_free(sim):
		sim.combat_stats.haul.erase("repair")


static func air_discount(sim) -> int:
	return 150 if _has(sim,"discount") else 0


static func window_ready(sim) -> bool:
	return _has(sim,"window")


static func consume_air(sim, order: Dictionary) -> void:
	if order.get("discount",0)>0 and air_discount(sim)>0:
		sim.combat_stats.haul.erase("discount")
	if order.get("priority",false) and window_ready(sim):
		sim.combat_stats.haul.erase("window")


static func _job(sim, id: String) -> Dictionary:
	for job in sim.bundle.level.get("jobs",[]):
		if job.id == id:
			return job
	return {}


static func sprint_seconds(sim, job: Dictionary) -> int:
	if not sim.combat_stats.has("operations"):
		return int(job.seconds)
	# Keep the timetable unless this locomotive would need nearly full speed all the way.
	var cruise: float = sim.player.find_loco().max_speed_kmh * sim.units_per_kmh
	return maxi(job.seconds, ceili(job.s / cruise + 5.0))


static func requirement(sim, job: Dictionary) -> String:
	if not sim.combat_stats.has("operations"):
		return job.detail
	match job.kind:
		"slow": return "两标间全程 ≤%d km/h" % job.limit
		"collect": return "三处标区各按 W 鸣笛"
		"sprint": return "进线起 %d 秒内送达" % sprint_seconds(sim,job)
	return job.detail


static func describe(sim, id: String) -> Dictionary:
	var job := _job(sim,id)
	var state: Dictionary = sim.combat_stats.get("jobs",{}).get(id,{})
	var code: String = state.get("contract","")
	var mode: String = state.get("mode","")
	var reserve := int(sim.player.find_loco().max_traction_weight - sim.player.total_weight())
	var unloaded := reserve
	var pickup := 0
	for m in sim.manifest_state:
		if m.kind == "dropoff_car" and not m.done:
			unloaded += int(SimConsist.car_weight(sim.player.get_car_by_instance(m.car_instance_id)))
		elif m.kind == "couple_car" and not m.done:
			pickup = int(sim.bundle.level.expected_pickup_weight)
	var after := int(sim.projected_oil_margin(reserve))
	var allowed: bool = sim.long_haul and sim.phase=="playing" and not state.is_empty() and OFFERS.has(id)
	var can_sign: bool = allowed and code=="" and not state.get("done",false)
	var change: bool = allowed and code=="active" and not state.done and _has(sim,"amend") and not state.get("attached",false)
	var offers: Array = OFFERS.get(id,["",""])
	var hint: String = state.get("hint","完成订单即可领取基础报酬。")
	if mode=="quiet" and (code=="done" or code=="active" and id in ["survey","pilot","relay","grain"]):
		hint = _intel(sim,id,state)
	elif code=="done" and mode=="pressure":
		if id=="timber" and air_discount(sim)==0:
			hint = "吊运抵扣已用。"
		elif id=="reed" and not repair_free(sim):
			hint = "全列抢修券已用。"
	elif code=="active" and state.has("second_deadline"):
		hint = "第二程还剩 %d 秒。" % maxi(0,ceili(state.second_deadline-sim.sim_time))
	elif code=="" and state.get("done",false):
		hint = "基础单已结清，不能补签。"
	elif change:
		hint = "可改签一次。改签不降低威胁。"
	var limit: String = LIMITS.get(id,"")
	var quiet: String = offers[0]
	var pressure: String = offers[1]
	var detail: String = job.get("detail","")
	if sim.combat_stats.has("operations") and not job.is_empty():
		detail = requirement(sim,job)
		limit = detail
		if id=="pilot":
			pressure = pressure.replace("48 秒","%d 秒" % sprint_seconds(sim,job))
		elif id=="survey":
			quiet = "查看采石场道岔占用及验线区间"
	return {"title":job.get("title",""),"detail":detail,"quiet":quiet,"pressure":pressure,
		"time":limit,"reserve":reserve,"unloaded":unloaded,"after_pickup":after,"status":LABELS[code] if code!="" or not state.get("done",false) else "主单已结",
		"risk":"威胁 +20（撤约不退）","hint":hint,"mode":mode,
		"can_sign":can_sign,"can_cancel":allowed and code=="active","can_change":change}


static func choose(sim, cmd: Dictionary) -> Dictionary:
	var id := str(cmd.get("job_id",""))
	var mode := str(cmd.get("mode",""))
	if not sim.long_haul or not OFFERS.has(id) or not sim.combat_stats.get("jobs",{}).has(id) or not mode in ["quiet","pressure","cancel"]:
		return {"ok":false,"message":"本趟没有这份附加条款。"}
	var info := describe(sim,id)
	var state: Dictionary = sim.combat_stats.jobs[id]
	if mode=="cancel" and info.can_cancel:
		_close(sim,id,state,"void","附加条款已撤，不能重签。基础报酬不受影响。")
		return {"ok":true,"message":"已放弃附加条款，不能重签。"}
	if mode=="cancel" or not (info.can_sign or info.can_change and info.mode!=mode):
		return {"ok":false,"message":"当前无法签约或改约。"}
	# These wagons leave at the survey marker or east throat, before the oil pickup.
	if mode=="pressure" and EXTRA.has(id) and info.unloaded < int(sim.bundle.wagons.wagon_1slot.weight):
		return {"ok":false,"message":"卸客后牵引余量仍不足，无法增挂。"}
	if info.can_change:
		sim.combat_stats.haul.erase("amend")
	state.mode = mode
	state.contract = "active"
	state.hint = info.quiet if mode=="quiet" else info.pressure
	if mode=="pressure":
		sim.threat.contract(id,sim.sim_time)
	return {"ok":true,"message":info.title+"已签"+("稳健条款" if mode=="quiet" else "加急条款")}


static func _close(sim, id: String, state: Dictionary, code: String, hint: String) -> void:
	if state.get("attached",false):
		sim.release_contract_car(EXTRA[id])
		state.attached = false
	state.contract = code
	state.hint = hint


static func finish(sim) -> void:
	for id in sim.combat_stats.jobs:
		var state: Dictionary = sim.combat_stats.jobs[id]
		if state.get("contract")=="active":
			_close(sim,id,state,"failed","附加条款未完成，不影响基础报酬。")

static func extra_fast(sim) -> bool:
	return _has(sim,"fast") and not sim.crew.fast_used


static func _notice(sim, text: String) -> void:
	sim._emit("GRAND_NOTICE",{"message":text,"bell":true})


static func _settle(sim, id: String, state: Dictionary, note: String, cash := 0) -> void:
	if state.get("contract") != "active":
		return
	_close(sim,id,state,"done",note)
	state.paid = cash
	if cash > 0:
		sim.cash += cash
		sim.combat_stats.cash_earned += cash
		sim.combat_stats.job_cash += cash
	_notice(sim,_job(sim,id).title+"  /  "+note)


static func _forecast(sim, braking: bool) -> String:
	var period: float = sim.weather.PERIOD
	var slot := floori(sim.sim_time / period)%3
	var left := ceili(period-fposmod(sim.sim_time,period))
	var next: String = ["转雨","雨停","放晴"][slot]
	if not braking:
		return "%d 秒后%s，砾山整备站可停车候车。" % [left,next]
	var wet := 1.06 if slot==0 and sim.difficulty_index>0 and not sim.has_skill("E02") else 1.0
	var dist := ceili(sim.stopping_distance_u(false,wet))
	return "%d 秒后%s，按当前车速约需 %du 停稳。" % [left,next,dist]


static func _intel(sim, id: String, state: Dictionary) -> String:
	match id:
		"survey":
			var lock: String = sim.graph.nodes.sw_north_join.locked_by
			if sim.combat_stats.has("operations"):
				var job := _job(sim,id)
				return "石场 %d±%du 验线，北岸汇合岔%s。" % [job.s,job.radius,"空闲" if lock.is_empty() else "占用中"]
			return "石场 %du 验线，北岸汇合岔%s。" % [_job(sim,id).s,"空闲" if lock.is_empty() else "正占用"]
		"relay":
			return "已确认驻军  " + "、".join(state.get("seen",[])) if not state.get("seen",[]).is_empty() else "尚未确认驻军，沿途继续记录。"
		"pilot","grain":
			return _forecast(sim,id=="grain")
		"reed":
			return "下一笔普通支线只记 1 点威胁。" if _has(sim,"ticket") else "通行票已用。"
		"steel":
			return "可免费改签一次尚未达成的附加条款。" if _has(sim,"amend") else "免费改约已用。"
		"airmail":
			return state.hint if window_ready(sim) else "吊运优先权已用。"
	return state.hint


static func _heavy_car(sim) -> Dictionary:
	if sim.player.total_weight() < sim.player.find_loco().max_traction_weight * 0.55:
		return {}
	var best := {}
	for car in sim.player.cars:
		if car.kind!="loco" and car.role!="contract" and car.hp>0 and SimConsist.car_weight(car)>SimConsist.car_weight(best):
			best = car
	return best


static func on_base_paid(sim, job: Dictionary, state: Dictionary) -> void:
	if state.get("contract")!="active":
		return
	var id: String = job.id
	var haul: Dictionary = sim.combat_stats.haul
	if state.mode=="quiet":
		match id:
			"timber":
				haul.deposit = true
				state.hint = "北岸或南岸汇合后选河西联络线，空车免押金。"
			"steel": haul.amend = true
			"reed": haul.ticket = true
			"airmail":
				if window_ready(sim):
					_settle(sim,id,state,"已有优先权，改付 $120，仍多等 6 秒。",120)
					return
				haul.window = true
				state.hint = "下次吊运可多等 6 秒，取消保留优先权。"
		_settle(sim,id,state,_intel(sim,id,state))
		return
	match id:
		"survey":
			if state.get("attached",false) and sim.player.get_car_by_instance(EXTRA[id]).get("hp",0)>0:
				_settle(sim,id,state,"轨检车通过验线，加 $210。",210)
			else:
				_close(sim,id,state,"failed","未带完好的轨检车通过，保留验线报酬。")
		"steel":
			_load(sim,id,state)
		"grain":
			var car := _heavy_car(sim)
			if car.is_empty():
				_close(sim,id,state,"failed","载重不足 55% 或无可用车，保留基础报酬。")
			else:
				state.load_id = car.instance_id
				state.hint = car.name+"过磅，新仓按剩余耐久结算。"
		"pilot":
			state.hint = "首程已到。离线后重进码头线，%d 秒再赶一程。" % sprint_seconds(sim,job)
		"reed": state.hint = "第 4 袋在南岸斜坡 800u，经过即可领取。"
		"timber": state.hint = "工具箱已装，经河西联络线送往南岸。"
	if state.contract=="active":
		_notice(sim,state.hint)


static func _load(sim,id: String,state: Dictionary) -> void:
	if state.get("attached",false) or sim.sim_time < state.get("next_attempt",0.0):
		return
	state.next_attempt = sim.sim_time + 0.2
	if sim.player.get_rear_bumper_loc(sim.graph).edge_id != sim.player.find_loco().edge_id:
		state.hint = "车尾通过岔道后接车。"
		return
	if sim.add_contract_car(EXTRA[id]):
		state.attached = true
		state.hint = "轨检车已挂，低速通过验线点。" if id=="survey" else "工程物资车已挂，新仓交接。"
	else:
		state.hint = "等候接车。确认车尾净空、牵引余量和吊运状态。"


static func _handoff(sim,id: String,state: Dictionary) -> void:
	match id:
		"relay":
			if sim.crew.roles.size()==4 and sim.crew.roles[3]==0:
				sim.combat_stats.haul.patch = true
				_settle(sim,id,state,"仪表已交，本趟增加一次紧急抢修。")
			else:
				sim.combat_stats.haul.fast = true
				_settle(sim,id,state,"仪表已交，本趟增加一次优先吊装。")
		"steel":
			if state.get("attached",false) and sim.player.get_car_by_instance(EXTRA[id]).get("hp",0)>0:
				_settle(sim,id,state,"工程物资车已送抵，加 $260。",260)
			else:
				_close(sim,id,state,"failed","工程物资车未交到新仓，保留基础报酬。")
		"grain":
			var car: Dictionary = sim.player.get_car_by_instance(state.load_id)
			if car.get("hp",0)>0:
				var pay := floori(300.0*clampf(car.hp/car.max_hp,0,1))
				_settle(sim,id,state,"重车已交，按车况加 $%d。" % pay,pay)
			else:
				_close(sim,id,state,"failed","过磅车丢失，保留基础报酬。")


static func step(sim, loco: Dictionary) -> void:
	var haul: Dictionary = sim.combat_stats.haul
	if haul.has("patch") and not sim.crew.patch_used and loco.hp>0 and loco.hp<=loco.max_hp*0.5:
		sim.crew.patch_used = true
		loco.hp += loco.max_hp*0.1
		_notice(sim,"烽山机械师已恢复机车 10% 耐久。")
	var edge: String = loco.edge_id
	var s: float = loco.raw_s
	var forward: bool = sim.player.speed_kmh>0
	for id in sim.combat_stats.jobs:
		var state: Dictionary = sim.combat_stats.jobs[id]
		if state.get("mode")=="quiet" and id=="relay" and state.contract in ["active","done"] and sim.sim_time>=state.get("review_at",0.0):
			state.review_at = sim.sim_time+0.5
			if not state.has("seen"):
				state.seen = []
			for en in sim.visible_enemies():
				var family: String = sim.bundle.enemies[en.catalog_id].get("family","")
				if en.source=="resident" and family!="" and not family in state.seen and state.seen.size()<4:
					state.seen.append(family)
		if state.get("contract")!="active" or state.mode!="pressure":
			continue
		if not state.done:
			if id=="survey" and edge=="e_quarry" and s>sim.graph.clearance_radius and s<_job(sim,id).s:
				_load(sim,id,state)
			elif id=="survey" and state.get("attached",false) and edge!="e_quarry":
				_close(sim,id,state,"failed","轨检车已摘下，错过验线点仍可补做基础单。")
			continue
		match id:
			"timber":
				if forward and edge in ["e_river_south","e_wharf","e_reed"]:
					haul.discount = true
					_settle(sim,id,state,"工具箱送达，下一次吊运抵 $150。")
			"reed":
				if edge=="e_south_bank" and absf(s-800)<=102:
					haul.repair = true
					_settle(sim,id,state,"第 4 袋已收，下一次全列抢修免费。")
			"pilot":
				if edge!="e_wharf":
					state.left = true
				elif state.get("left",false) and not state.has("second_deadline") and forward and s<=150:
					state.second_deadline = sim.sim_time+sprint_seconds(sim,_job(sim,id))
				if state.has("second_deadline"):
					if sim.sim_time>state.second_deadline:
						_close(sim,id,state,"failed","夜渡第二程超时，首程报酬保留。")
					elif edge=="e_wharf" and s>=_job(sim,id).s and forward:
						_settle(sim,id,state,"二次赶点成功，加 $240。",240)
			"relay","steel","grain":
				if id=="steel" and edge=="e_foundry":
					_load(sim,id,state)
				if edge=="e_east_neck" and forward:
					_handoff(sim,id,state)
			"airmail":
				if forward and edge=="e_yard_entry" and not sim.player.has_car_instance("car_oil_01"):
					_settle(sim,id,state,"加急件已交油库，加 $320。",320)
