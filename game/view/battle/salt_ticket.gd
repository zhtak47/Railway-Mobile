extends RefCounted
## Read-only observation. The mission owns timers, rewards, contacts and switch locks.
const Contracts := preload("res://sim/mission/salt_contracts.gd")
const SLOW_KMH := 19.0
const APPROACH_U := 4500.0

static func _cue(name:String,detail:String,fraction:float,key:=0,action:="",good:=false) -> Dictionary:
	return {"name":name,"detail":detail,"fraction":clampf(fraction,0,1),"key":key,"action":action,"good":good}


static func _reverse(s) -> Dictionary:
	if not s.dispatch.seen.has(Contracts.QING_NINE): return {}
	var p=s.player
	if s.shunting_nine():
		if s.collected_bonuses.has("09"):
			if p.target_speed_kmh>0: return _cue("检修班上车","驶离支线，等待清岔",1.0,0,"",true)
			return _cue("检修班上车","到东场口停稳接应" if s.dispatch.get("operations",false) else "虎岭保留一次抢修",1.0,KEY_G,"G  牵出",true)
		if p.target_speed_kmh<0: return _cue("09 领料","倒入中，等待装车",0.7)
		if absf(p.speed_kmh)>0.01: return _cue("09 制动","停稳后再倒车",0.4)
		return _cue("09 已对道","倒入支线接检修班",0.5,KEY_R,"R  倒入")
	if s.collected_bonuses.has("09"): return {}
	if s.can_take_nine():
		var rear: Dictionary=p.get_rear_bumper_loc(s.graph)
		var left:=maxf(0.0,s.NINE_END-float(rear.raw_s))
		# A long consist may reach the rendezvous deadline before its tail clears the siding.
		if s.combat_stats.has("mu_power"):
			var to_x:float=p.find_loco().pos.distance_to(s.graph.nodes.X.pos)
			left=minf(left,maxf(0.0,to_x-Contracts.NINE_MISS_DIST))
		return _cue("09 已清岔","选道停车  余 %d u" % ceili(left),left/(s.NINE_END-s.NINE_CLEAR),KEY_Q,"Q  对道")
	var edge:String=p.find_loco().edge_id
	if edge=="g-09" or (edge=="09-X" and p.get_rear_bumper_loc(s.graph).edge_id!="09-X"):
		return _cue("发现 09","继续牵出，等车尾过岔",0.16)
	return {}


static func _slow(s, node:String) -> Dictionary:
	var loco:Dictionary = s.player.find_loco()
	var name:String = {"K":"铁山矿站","Z":"道班护送","o":"鹰堡侦察","f":"松岛机场"}[node]
	var radius:float = {"K":Contracts.K_RADIUS,"Z":Contracts.Z_RADIUS,"o":Contracts.NORTH_RECON_RADIUS,"f":Contracts.F_RADIUS}[node]
	var max_speed:float = {"K":Contracts.K_LOW_KMH,"Z":Contracts.Z_LOW_KMH,"o":Contracts.NORTH_RECON_KMH,"f":Contracts.F_LOW_KMH}[node]
	var need:float = {"K":Contracts.K_LOW_TIME,"Z":Contracts.Z_LOW_TIME,"o":Contracts.NORTH_RECON_TIME,"f":Contracts.F_LOW_TIME}[node]
	var dist:float=loco.pos.distance_to(s.graph.nodes[node].pos)
	var gap:=dist-radius
	var inbound:bool=loco.edge_id=={"K":"L-K","Z":"K-Z","o":"k-o","f":"o-f"}[node] and int(loco.dir)>0
	var whistle:bool=node=="K" and dist<=Contracts.WHISTLE_RADIUS
	var p=s.player
	if node in ["Z","o"] and not inbound: return {}
	if not whistle and gap>0:
		if not inbound or gap>APPROACH_U or p.target_speed_kmh<0:return {}
		var info:String={"K":"%d u 后可鸣笛","Z":"%d u 后慢行 3 秒","o":"%d u 后清哨或慢行","f":"%d u 后开始侦察"}[node]
		var key:=KEY_X if p.target_speed_kmh>max_speed or p.target_speed_kmh==0 else 0
		return _cue(name,info % ceili(dist-Contracts.WHISTLE_RADIUS if node=="K" else gap),1.0-gap/APPROACH_U,key,"X  慢行" if key else "")
	var elapsed:float=s.dispatch.get("contract_mem",{}).get("low_t",0.0)
	var progress:=elapsed/need
	var stopped:bool=s.dispatch.get("operations",false) and absf(p.speed_kmh)<=Contracts.MOVING_KMH
	var met:bool=gap<=0 and absf(p.speed_kmh)<=max_speed and not stopped
	var detail:="慢行  %.1f / %d 秒" % [floorf(elapsed*10.0)/10.0,int(need)] if met else "降至 %d km/h 以内" % int(max_speed)
	if whistle:
		return _cue(name,detail if met else "鸣笛应答，或慢行 3 秒",progress,KEY_W,"W  鸣笛")
	if stopped: detail = "须行进，停车不计时"
	if p.target_speed_kmh>max_speed or stopped:
		return _cue(name,detail,progress,KEY_X,"X  慢行")
	return _cue(name,detail,progress)


static func _meeting(s) -> Dictionary:
	var loco:Dictionary = s.player.find_loco()
	if loco.edge_id not in ["09-X","X-X2","x-X"]: return {}
	var dist:float=loco.pos.distance_to(s.graph.nodes.X.pos)
	if dist>Contracts.X_WARN_RADIUS: return {}
	if dist>Contracts.X_STOP_RADIUS:
		if loco.edge_id=="X-X2":
			var gap := ceili(dist-Contracts.X_STOP_RADIUS)
			if not s.dispatch.get("operations",false):
				return _cue("东场口","已过接应点，倒回 %d u" % ceili(dist),0.0)
			if s.player.target_speed_kmh<0 and s.player.speed_kmh<=0:
				return _cue("东场口","倒回中 · 距接应区 %d u" % gap,0.0)
			if not is_zero_approx(s.player.speed_kmh) or not is_zero_approx(s.player.target_speed_kmh):
				return _cue("东场口","已越接应点 · 空格刹车",0.0,KEY_SPACE,"空格 刹车")
			if s.player.rear_cab:
				return _cue("东场口","后端驾驶 · 加挡退回 %d u" % gap,0.0,KEY_D,"D  加挡")
			return _cue("东场口","停稳 · R 倒回 %d u 入区" % gap,0.0,KEY_R,"R  倒回")
		return _cue("东场口","再行 %d u 后停稳" % ceili(dist-Contracts.X_STOP_RADIUS),0.0,KEY_X,"X  慢行")
	var elapsed:float=s.dispatch.contract_mem.low_t
	if absf(s.player.speed_kmh)>Contracts.X_STOP_KMH or s.player.target_speed_kmh!=0:
		return _cue("检修班接应","空格停车，等候 1 秒",0.0,KEY_SPACE,"停车")
	return _cue("检修班接应","停稳  %.1f / 1 秒"%elapsed,elapsed/Contracts.X_STOP_TIME)


static func current(s) -> Dictionary:
	if s.phase!="playing":return {}
	var ticket:Dictionary=s.dispatch.get("contract",{})
	if ticket.is_empty() or ticket.get("legacy",false): return {}
	var route:int=s.dispatch.route
	if route==3 and s.shunting_nine(): return _reverse(s)
	if ticket.state!="open":return {}
	var staged:bool=s.dispatch.get("operations",false)
	var second:bool=staged and int(s.dispatch.get("contract_mem",{}).get("stage",0))==1
	if route==3:return _meeting(s) if second else _reverse(s)
	if route==0:
		if second: return _cue("已截停","渔浦停稳交客 12 结单",0.5)
		var red:Dictionary=s.combat_stats.salt.battle.red
		if not red.get("alive",false) or red.get("returned",false) or red.get("returning",false):return {}
		if red.get("max_hp",0)<=0 or red.get("hp",0)<=0:return {}
		var ratio:float=red.hp/red.max_hp
		var segment:Dictionary=s.combat_stats.salt.battle.segments.get("depart",{})
		var detail:="驶离港外即脱逃"
		if segment.has("fired") and segment.has("ttl"):
			var limit:=maxf(0.0,float(segment.fired)+float(segment.ttl)-s.sim_time)
			detail="离港前截停  最多 %d 秒" % ceili(limit)
		return _cue("红布车  %d%%" % ceili(100*ratio),detail,ratio)
	if route==1:return _slow(s,"Z" if second else "K")
	return _slow(s,"o" if staged and not second else "f")

