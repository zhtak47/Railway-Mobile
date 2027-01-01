extends RefCounted

# An optional order is local to one departure. Only its progress is saved.
const FAVORS := [
	{"title":"榆亭捎药","client":"尹姨","cash":180,"target":"",
	"quote":"老全的胃药落在窗口了。替我捎给他。",
	"goal":"在榆亭黄线内停稳 3 秒",
	"reply":"老全拿到药了，还问我吃过饭没。","miss":"药我收好了。下趟还得托你。"},
	{"title":"四根枕木","client":"邵工","cash":260,"target":"",
	"quote":"木材厂多锯了四根，砾山正好缺这几根。",
	"goal":"办完木材厂停靠，再在砾山停稳 2 秒",
	"reply":"四根都垫上了，泵座不打晃了。","miss":"砾山那边还在拆旧料。"},
	{"title":"磅房接人","client":"瑞谷粮仓","cash":240,"target":"",
	"quote":"老曹不肯走。等你们查过线，他才放心。",
	"goal":"完成采石场验线，再在粮仓磅房停稳 2 秒",
	"reply":"老曹上车了。磅房的灯总算关了。","miss":"老曹留在磅房，等明早的粮车。"},
	{"title":"三张签收单","client":"芦浦邮所","cash":220,"target":"",
	"quote":"三袋都得有签字。砾山有人来取收条。",
	"goal":"芦浦收齐三袋，再正向 1～25 km/h 过砾山",
	"reply":"三张都收到了。村里可以销账了。","miss":"砾山没收到条子，邮所还得挨家问。"},
	{"title":"药箱换冰","client":"海津医院","cash":280,"target":"",
	"quote":"药箱里还有一层冰。给东边那箱换上。",
	"goal":"芦浦收齐三袋或赶上渡船，东岘整备所停稳 2 秒",
	"reply":"冰换好了。两只药箱都能撑到天亮。","miss":"东边改用冰柜了，今晚得多烧点油。"},
	{"title":"信号灯罩","client":"南桥道班","cash":200,"target":"",
	"quote":"灯罩刚粘好。过榆亭慢点，别给颠裂了。",
	"goal":"先过南桥，再正向 1～20 km/h 过榆亭",
	"reply":"罩子没裂。榆亭的信号又看得清了。","miss":"榆亭今晚还得有人出来摇灯。"},
	{"title":"接替夜班","client":"新仓值班室","cash":320,"target":"",
	"quote":"小范在砾山等车。新仓老安已经熬了两宿。",
	"goal":"先在砾山、再在东岘整备所各停稳 2 秒",
	"reply":"小范接班了。老安趴在桌上就睡着了。","miss":"新仓又排了一轮短班。"},
	{"title":"首次验灯","client":"验线员","cash":300,"target":"",
	"quote":"复验能交差，第一遍的读数才好做对照。",
	"goal":"榆亭接上验线员，首次验灯就连过三灯",
	"reply":"头一遍就齐了。这张表留给明早的车。","miss":"头一遍没记全。正单照常验收。"}
]
const HUNTS := [
	{"title":"北桥东口","client":"桥梁队","cash":300,"target":"e_river_north_aa",
	"quote":"桥工在桥底等着。上面一响，谁也上不来。",
	"goal":"击毁北桥东头的地堡",
	"reply":"桥工上来了，今晚能换掉那段护栏。","miss":"桥头还有动静，工班先撤了。"},
	{"title":"旧采坑","client":"鹤原工务段","cash":260,"target":"old_quarry",
	"quote":"旧采坑还有一车碎石。卡在出库那段了。",
	"goal":"击毁鹤原出库线旁的旧采坑地堡",
	"reply":"料车出来了，今晚先补西岗。","miss":"碎石还在旧场里。"},
	{"title":"东岘道岔","client":"油库调车班","cash":280,"target":"east_guard",
	"quote":"东岘的扳道工躲到沟里去了。",
	"goal":"击毁东岘通往油库的岔口地堡",
	"reply":"扳道工回来了，夜班车可以进库了。","miss":"东岘还在打，夜班车先等着。"},
	{"title":"砾山隘口","client":"砾山整备站","cash":300,"target":"crater_post",
	"quote":"坡上那座地堡一开火，送水车就得掉头。",
	"goal":"击毁砾山整备站东侧的地堡",
	"reply":"水车刚过坡口。有热水喝了。","miss":"送水车停在坡下了。"},
	{"title":"西岗公路","client":"柳津车站","cash":240,"target":"west_road",
	"quote":"西边路上那辆炮车，追着接站的车跑。",
	"goal":"击毁柳津站西岗公路的炮车",
	"reply":"接站车到门口了，一趟没少。","miss":"接站车得从老街绕过去了。"},
	{"title":"南坪跑道","client":"机场地勤","cash":360,"target":"e_south_airstrip_tank",
	"quote":"那辆坦克守着南坪跑道。卸货车过不来。",
	"goal":"击毁东岔南线跑道旁的坦克",
	"reply":"卸货车过来了。头一箱是轮胎。","miss":"跑道还封着，先在库里卸吧。"},
	{"title":"新仓巡逻车","client":"新仓调车班","cash":380,"target":"depot_patrol",
	"quote":"那辆坦克来回转，空车全压在场里了。",
	"goal":"击毁东岘整备所附近的巡逻坦克",
	"reply":"新仓放出了第一排空车。","miss":"新仓的空车还得再压一班。"},
	{"title":"浦山库门","client":"油库值班室","cash":340,"target":"e_yard_guard_tank",
	"quote":"油库大门那辆坦克还在，油管接不上。",
	"goal":"击毁油库尽头的守备坦克",
	"reply":"油管接上了，明早的车也有油了。","miss":"油库改走后门，接管还得等。"}
]


static func offer(chapter: int, kind: String) -> Dictionary:
	if chapter < 1 or chapter > FAVORS.size():
		return {}
	match kind:
		"favor": return FAVORS[chapter-1]
		"hunt": return HUNTS[chapter-1]
	return {}


static func begin(st: Dictionary, kind: Variant) -> void:
	if kind is String and not offer(st.chapter,kind).is_empty():
		st.order = {"kind":kind,"paid":false,"missed":false,"ready":false,"hold":0.0}


static func valid_snapshot(st: Dictionary) -> bool:
	if not st.has("order"):
		return true
	if not st.order is Dictionary:
		return false
	var o: Dictionary = st.order
	if not o.get("kind") is String or offer(st.chapter,o.kind).is_empty():
		return false
	for key in ["paid","missed","ready"]:
		if not o.get(key) is bool:
			return false
	if not o.get("hold") is float or not is_finite(o.hold) or o.hold < 0.0 or o.hold > (3.0 if st.chapter == 1 else 2.0):
		return false
	if o.kind == "hunt" and (o.ready or o.hold != 0.0):
		return false
	return not (o.paid and o.missed)


static func hint(st: Dictionary) -> String:
	if not st.has("order"):
		return ""
	var o: Dictionary = st.order
	var info := offer(st.chapter,o.kind)
	if o.paid:
		return "%s  已收 $%d" % [info.title,info.cash]
	if o.missed:
		return "%s  已错过" % info.title
	if o.kind == "hunt":
		return info.goal
	if o.hold > 0.0:
		return "%s  停稳 %.1f / %d 秒" % [info.title,o.hold,3 if st.chapter == 1 else 2]
	match st.chapter:
		1: return "榆亭黄线内停稳 3 秒"
		2: return "砾山停稳 2 秒交枕木" if o.ready else "先在青松木材厂停稳 3 秒"
		3: return "粮仓磅房停稳 2 秒接人" if o.ready else "先到石泉采石场验线"
		4: return "砾山正向 1～25 km/h" if o.ready else "先在芦浦收齐三袋信"
		5: return "东岘整备所停稳 2 秒" if o.ready else "芦浦收齐三袋或赶渡船"
		6: return "榆亭正向 1～20 km/h" if o.ready else "首座桥走南桥"
		7: return "东岘整备所停稳 2 秒送人" if o.ready else "砾山停稳 2 秒接小范"
		8: return "一次验灯  %d / 3" % st.lamps if st.a else "榆亭停稳 4 秒接验线员"
	return ""


# Long-haul return lines split the original edges and move the local origin.
# Resolve the live station marker for both the HUD and the actual hand-off.
static func stop(sim, st: Dictionary) -> Dictionary:
	if not st.has("order") or not sim.manifest_state[0].done or sim.manifest_state[1].done:
		return {}
	var o: Dictionary = st.order
	if o.kind != "favor" or o.paid or o.missed or st.chapter == 8:
		return {}
	if st.chapter not in [1,7] and not o.ready:
		return {}
	if st.chapter in [1,6]:
		return {"edge_id":"e_crater_arc","s":520.0,"radius":180.0,"label":"榆亭","seconds":3.0 if st.chapter == 1 else 0.0}
	var point := "stone"
	var radius := 130.0
	if st.chapter == 3:
		point = "grain"
		radius = 102.0
	elif st.chapter == 5 or (st.chapter == 7 and o.ready):
		point = "silo"
		radius = 210.0
	for mark: Dictionary in sim.bundle.level.landmarks:
		if mark.id == point:
			return {"edge_id":mark.edge_id,"s":float(mark.s),"radius":radius,"label":mark.label,"seconds":0.0 if st.chapter == 4 else 2.0}
	return {}


static func _pay(sim, st: Dictionary) -> void:
	var info := offer(st.chapter,st.order.kind)
	st.order.paid = true
	st.order.hold = 0.0
	# Use the income bucket, but don't emit JOB_PAID: that's a separate job,
	# with its own skills, achievements and long-haul contracts.
	sim.skill_cash(info.cash)
	sim.combat_stats.job_cash = int(sim.combat_stats.get("job_cash",0)) + info.cash
	sim._emit("GRAND_NOTICE",{"message":"%s  ·  已收 $%d" % [info.title,info.cash],"bell":true})


static func _miss(sim, st: Dictionary, reason: String) -> void:
	st.order.missed = true
	st.order.hold = 0.0
	sim._emit("GRAND_NOTICE",{"message":reason,"bell":false})


static func on_event(sim, st: Dictionary, ev: Dictionary) -> void:
	var o: Dictionary = st.order
	if o.paid or o.missed:
		return
	if ev.type == "MISSION_WON":
		o.missed = true
		o.hold = 0.0
	elif o.kind == "hunt" and ev.type == "ENEMY_KILLED" and sim.phase == "playing" and ev.get("id","") == HUNTS[st.chapter-1].target:
		_pay(sim,st)
	elif o.kind == "favor" and ev.get("manifest_id","") == "m_pick_oil":
		_miss(sim,st,"油罐已接，沿线委托已错过。")


static func tick(sim, st: Dictionary, dt: float) -> void:
	var o: Dictionary = st.order
	if o.kind != "favor" or o.paid or o.missed:
		return
	match st.chapter:
		2,3,4:
			o.ready = st.a
		5:
			o.ready = sim.combat_stats.jobs.reed.done or sim.combat_stats.jobs.pilot.done
		6:
			if st.route == "north":
				_miss(sim,st,"首过北桥，南桥的灯罩改由下趟车捎。")
				return
			o.ready = st.route == "south"
		8:
			if st.lamp_miss or (st.lamps > 0 and not st.a):
				_miss(sim,st,"首次验灯没记全。仍可复验拿星。")
			elif st.a and st.b:
				_pay(sim,st)
			return
	var place := stop(sim,st)
	if place.is_empty():
		return
	var loco: Dictionary = sim.player.find_loco()
	var inside: bool = loco.edge_id == place.edge_id and absf(loco.raw_s-place.s) <= place.radius
	var speed: float = sim.player.speed_kmh
	if place.seconds == 0.0:
		if inside and speed >= 1.0 and speed <= (20.0 if st.chapter == 6 else 25.0):
			_pay(sim,st)
		return
	o.hold = minf(place.seconds,o.hold+dt) if inside and is_zero_approx(speed) else 0.0
	if o.hold + 0.000001 < place.seconds:
		return
	if st.chapter == 7 and not o.ready:
		o.ready = true
		o.hold = 0.0
		sim._emit("GRAND_NOTICE",{"message":"小范上车了。到东岘整备所停稳 2 秒。","bell":true})
	else:
		_pay(sim,st)
