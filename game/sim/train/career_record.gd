extends RefCounted

# One transaction per signed trip. Checkpoints only carry the facts of a trip,
# never its career rewards or the list of receipts already honoured.
const CrewRecord := preload("res://sim/train/crew_record.gd")
const Agreements := preload("res://sim/mission/transport_agreements.gd")
const VERSION := 1
const JOBS := ["timber","survey","reed","pilot","relay","steel","grain","airmail"]
const SETS := {
	"bridges":["north","south"], "maps":["grand","classic"], "levels":["0","1","2","3"],
	"jobs":JOBS, "pledges":["steady","escort","local","loops"]
}
# Stable save ID, short name, condition, target. The order matches the artwork.
const BADGES := [
	["first","首趟签收","首次将油罐车送到三峰基地。",1],
	["gentle","轻靠止挡","在 F 站以不超过 20 km/h 的速度靠挡签收。",1],
	["bridges","南北通行","分别通过北桥和南桥并签收，可分趟完成。",2],
	["maps","两线贯通","在鹤原支线和松川谷地各签收一趟。",2],
	["levels","四档全通","在四种难度下各完成一次签收。",4],
	["ten","十趟运输","累计完成十趟运输。",10],
	["freight","首笔运费","签收时交付至少一节额外专车。",1],
	["escort","首次押运","签收时交付至少一节押运车。",1],
	["mixed","混编运输","同一趟交付专车和押运车两种车辆。",2],
	["intact","完好交付","带上押运车，签收时所有押运车均完好。",1],
	["consist","长编货列","单趟交付至少三节专车或押运车，可混装。",3],
	["heavy","接近满载","在 P 站接油后载重达到 90% 且未超载，随后签收。",1],
	["two_jobs","顺路两单","单趟完成至少两份支线订单并签收。",2],
	["jobs","沿线八单","完成八种不同的支线订单并签收，可分趟完成。",8],
	["haul","长途首运","首次完成长途联运。",1],
	["loops","两次绕行","同一趟走完河西和新仓两条联络线并签收。",2],
	["contract","履行附约","在长途联运中兑现至少一份附加条款并签收。",1],
	["steam","蒸汽远行","驾驶蒸汽机车完成长途联运。",1],
	["civil","沿线无损","完成一趟运输，我方未损毁民用设施。",1],
	["intercept","空中拦截","单趟击落至少五架敌机并签收。",5],
	["blockade","突破封锁","在全面封锁难度下签收。",1],
	["promise","首次履约","选择一份运输约定并按约签收。",1],
	["pledges","四份约定","四种运输约定各兑现至少一次。",4],
	["reputation","金牌车队","车队声望达到 100。",100],
]

var _path: String
var _data := {"version":VERSION, "score":0, "runs":{}, "earned":{}, "counts":{}, "seen":{}, "last":{}}
var error := ""
var score: int:
	get: return _data.score
var trips: int:
	get: return _data.runs.size()
var peak: int:
	get: return _data.counts.get("reputation",0)
var earned: Dictionary:
	get: return _data.earned
var last: Dictionary:
	get: return _data.last


func _init(path: String = "") -> void:
	_path = path
	for key in SETS:
		_data.seen[key] = []


func rank_name() -> String:
	if score >= 100: return "特等车队"
	if score >= 55: return "重点专运"
	if score >= 30: return "骨干车队"
	if score >= 12: return "合格承运"
	return "新编车队"


func badge(index: int) -> Dictionary:
	if index < 0 or index >= BADGES.size():
		return {}
	var row: Array = BADGES[index]
	return {"name":row[1], "desc":row[2], "done":earned.has(row[0]),
		"now":_data.counts.get(row[0],0), "goal":row[3], "stamp":earned.get(row[0],"")}


# A contiguous list of signed chapters. Never piece two separate runs together.
func _chapters() -> Array:
	return _data.get("story",{}).get("chapters",[])


func story_best(n: int) -> int:
	var chapters := _chapters()
	return chapters[n-1].stars if n >= 1 and n <= chapters.size() else 0


func story_route(n: int) -> String:
	var chapters := _chapters()
	return chapters[n-1].route if n >= 1 and n <= chapters.size() else ""


func story_next() -> int:
	return mini(_chapters().size()+1,8)


func story_total() -> int:
	var total := 0
	for chapter: Dictionary in _chapters():
		total += chapter.stars
	return total


func story_endings() -> Array:
	return _data.get("story",{}).get("endings",[]).duplicate()


func story_plan(n: int) -> Dictionary:
	if n < 1 or n > story_next() or not error.is_empty():
		return {}
	var aid := ""
	if story_best(n-1) >= 2:
		aid = "fuel" if n in [4,7] or (n == 2 and story_route(1) == "south") else "repair"
	return {"chapter":n, "aid":aid}


static func _valid_route(n: int, route) -> bool:
	if not route is String: return false
	if route == "": return true
	if n in [1,6]: return route in ["north","south"]
	return n == 5 and route in ["mail","port"]


static func _passenger_service(chapters: Array) -> bool:
	if chapters.size() != 8 or chapters[7].stars != 3:
		return false
	var total := 0
	for i in 7:
		total += chapters[i].stars
	return total >= 12


func _sign_story(data: Dictionary, sim, report: Dictionary) -> void:
	var trip = sim.combat_stats.get("story")
	if not trip is Dictionary or not trip.get("chapter") is int:
		return
	var n: int = trip.chapter
	if n < 1 or n > story_next() or sim.long_haul != (n == 7):
		return
	if bool(sim.bundle.level.get("grand",false)) != (n not in [1,6,8]):
		return
	if not trip.get("a") is bool or not trip.get("b") is bool or not _valid_route(n,trip.get("route")):
		return
	var book: Dictionary = data.get_or_add("story",{"chapters":[], "endings":[]})
	var chapters: Array = book.chapters
	var stars := 1 + int(trip.a) + int(trip.b)
	var result := {"stars":stars, "route":trip.route}
	if n > chapters.size():
		chapters.append(result)
	elif stars > chapters[n-1].stars:
		chapters[n-1] = result
	var ending := 0
	var postscript := false
	if n == 8:
		ending = 1 if stars == 1 else (3 if stars == 3 and _passenger_service(chapters) else 2)
		if ending not in book.endings:
			book.endings.append(ending)
	elif 3 not in book.endings and _passenger_service(chapters):
		# Improving an earlier chapter can reopen the line without another finale.
		book.endings.append(3)
		postscript = true
	report.story = {"chapter":n, "stars":stars, "best":chapters[n-1].stars,
		"ending":ending, "postscript":postscript}


func _report(state: String, message: String) -> Dictionary:
	var lines: Array[String] = []
	var unlocked: Array[Dictionary] = []
	return {"state":state, "message":message, "before":score, "after":score,
		"delta":0, "raw":0, "lines":lines, "unlocked":unlocked, "pledge":"未选约定"}


func load_record() -> bool:
	return _transaction(null,{}).state == "loaded"


func settle(sim, ev: Dictionary) -> Dictionary:
	error = ""
	if ev.get("type") != "MISSION_WON" or sim.phase != "won":
		return _report("trial","本趟未签收，不计入档案。")
	if sim.all_stock:
		return _report("trial","试用全部装备，本趟不计成就和声望。")
	if sim.crew.run_id.strip_edges().is_empty():
		error = "缺少车次编号，本趟未入档。"
		return _report("error",error)
	return _transaction(sim,ev)


func _transaction(sim, ev: Dictionary) -> Dictionary:
	error = ""
	if _path.is_empty():
		return _apply(sim,ev,"")
	var lock := _path + ".lock"
	var owner := str(int(Time.get_unix_time_from_system()))
	if DirAccess.dir_exists_absolute(_path) or not CrewRecord.new()._lock(lock,owner):
		error = "车队档案正忙或无法写入。"
		return _report("error",error)
	var result := _apply(sim,ev,lock.path_join(owner))
	DirAccess.remove_absolute(lock.path_join(owner))
	DirAccess.remove_absolute(lock)
	return result


func _apply(sim, ev: Dictionary, marker: String) -> Dictionary:
	# Always refresh under the same lock as the write, even on a duplicate.
	if not _path.is_empty() and not _read():
		return _report("error",error)
	if sim == null:
		return _report("loaded","")
	var run: String = sim.crew.run_id.strip_edges()
	if _data.runs.has(run):
		return _report("duplicate","本车次已签收，重试不重复入档。")
	var data := _data.duplicate(true)
	data.runs[run] = true
	var stats: Dictionary = sim.combat_stats
	var grand: bool = sim.bundle.level.get("grand",false)
	var map_name := "松川谷地" if grand else "鹤原支线"
	var loco: Dictionary = sim.bundle.locos[sim.player.find_loco().catalog_id]
	var stamp := "第 %d 趟 · %s · %s" % [data.runs.size(),map_name,loco.name]
	var report := _report("posted","第 %d 趟 · %s" % [data.runs.size(),map_name])
	var seen: Dictionary = data.seen
	for bridge in stats.get("crossings",[]):
		_remember(seen,"bridges",bridge)
	_remember(seen,"maps","grand" if grand else "classic")
	_remember(seen,"levels",str(sim.difficulty_index))
	var jobs := 0
	var contract := false
	for id in stats.get("jobs",{}):
		var job: Dictionary = stats.jobs[id]
		if job.get("done",false) and id in JOBS:
			jobs += 1
			_remember(seen,"jobs",id)
		if job.get("contract") == "done":
			contract = true
	var loops := 0
	if sim.long_haul:
		for key in ["a","b"]:
			loops += int(stats.get("return_lines",{}).get(key) == "done")
	var freight := int(ev.get("freight_count",0))
	var escorted := int(ev.get("bounty_count",0))
	var lost := int(ev.get("bounty_lost",0))
	var intact := 0
	for order in ev.get("orders",[]):
		if order.role == "bounty" and order.status == "intact":
			intact += 1
	var safe := escorted > 0 and lost == 0
	var gentle := float(ev.get("arrival_speed_kmh",INF)) <= 20.0
	var civil: bool = stats.get("civil_player",-1) == 0
	_add(report,"主线签收",3)
	if sim.difficulty_index >= 2:
		_add(report,"高难度运输",sim.difficulty_index-1)
	if civil:
		_add(report,"我方无民损",1)
	if jobs > 0:
		_add(report,"支线订单",mini(2,jobs))
	if lost > 0:
		_add(report,"押运车丢失",-3)
	elif safe:
		_add(report,"押运全交",1)
	var offer := Agreements.offer(stats.get("pledge",{}).get("id",""))
	if not offer.is_empty():
		var reason := ""
		match offer.id:
			"steady":
				if not gentle: reason = "高于约定的 20 km/h"
			"escort":
				if not safe: reason = "押运车未全部交付"
			"local":
				if jobs < 2: reason = "支线订单不足两份"
			"loops":
				if loops < 2: reason = "未走完两条联络线"
		if reason.is_empty():
			_remember(seen,"pledges",offer.id)
			report.pledge = offer.name + " · 已兑现"
			_add(report,"兑现约定",offer.reward)
		else:
			report.pledge = offer.name + " · 失约（" + reason + "）"
			_add(report,"未兑现约定",-5)
	data.score = clampi(score + clampi(report.raw,-4,12),0,100)
	report.after = data.score
	report.delta = data.score - score
	var values := {
		"first":1, "gentle":int(gentle), "ten":data.runs.size(),
		"freight":freight, "escort":escorted, "mixed":int(freight>0)+int(escorted>0),
		"intact":int(safe and intact==escorted), "consist":freight+escorted,
		"heavy":int(stats.get("heavy_pickup",false)), "two_jobs":jobs,
		"haul":int(sim.long_haul), "loops":loops, "contract":int(sim.long_haul and contract),
		"steam":int(sim.long_haul and loco.propulsion=="steam"), "civil":int(civil),
		"intercept":int(stats.get("air_kills",0)), "blockade":int(sim.difficulty_index==3),
		"promise":int(not seen.pledges.is_empty()), "reputation":data.score,
	}
	for key in SETS:
		values[key] = seen[key].size()
	for i in BADGES.size():
		var row: Array = BADGES[i]
		var key: String = row[0]
		var best := mini(row[3],maxi(data.counts.get(key,0),values[key]))
		data.counts[key] = best
		if best == row[3] and not data.earned.has(key):
			data.earned[key] = stamp
			report.unlocked.append({"index":i, "name":row[1]})
	_sign_story(data,sim,report)
	data.last = report.duplicate(true)
	if not _path.is_empty() and not _commit(data,marker):
		return _report("error",error)
	_data = data
	return report


static func _remember(seen: Dictionary, group: String, value) -> void:
	if value in SETS[group] and not seen[group].has(value):
		seen[group].append(value)


static func _add(report: Dictionary, reason: String, amount: int) -> void:
	report.raw += amount
	report.lines.append("%s  %+d" % [reason,amount])


static func _integer(value, low: int, high: int) -> bool:
	return (value is float or value is int) and value >= low and value <= high and value == int(value)


static func _valid_story(data: Dictionary) -> bool:
	if not data.has("story"):
		return not data.last.has("story")
	var book = data.story
	if not book is Dictionary or not book.get("chapters") is Array or not book.get("endings") is Array:
		return false
	var chapters: Array = book.chapters
	if chapters.is_empty() or chapters.size() > mini(8,data.runs.size()):
		return false
	for i in chapters.size():
		var row = chapters[i]
		if not row is Dictionary or not _integer(row.get("stars"),1,3) or not _valid_route(i+1,row.get("route")):
			return false
		row.stars = int(row.stars)
	var endings: Array = book.endings
	if (chapters.size() < 8) != endings.is_empty() or endings.size() > 3:
		return false
	for i in endings.size():
		if not _integer(endings[i],1,3) or endings.count(endings[i]) != 1:
			return false
		endings[i] = int(endings[i])
	if (3 in endings) != _passenger_service(chapters):
		return false
	if chapters.size() == 8 and 3 not in endings and (2 in endings) != (chapters[7].stars >= 2):
		return false
	if not data.last.has("story"):
		return true
	var receipt = data.last.story
	if not receipt is Dictionary or not _integer(receipt.get("chapter"),1,chapters.size()):
		return false
	var n := int(receipt.chapter)
	var best: int = chapters[n-1].stars
	if not _integer(receipt.get("best"),best,best) or not _integer(receipt.get("stars"),1,best):
		return false
	if not _integer(receipt.get("ending"),0,3) or not receipt.get("postscript") is bool:
		return false
	for key in ["chapter","stars","best","ending"]:
		receipt[key] = int(receipt[key])
	if n == 8:
		var expected := 1 if receipt.stars == 1 else (3 if receipt.stars == 3 and 3 in endings else 2)
		return receipt.ending == expected and expected in endings and not receipt.postscript
	return receipt.ending == 0 and (not receipt.postscript or 3 in endings)


static func _valid(data) -> bool:
	if not data is Dictionary or data.get("version") != VERSION or not _integer(data.get("score"),0,100):
		return false
	for key in ["runs","counts","earned","seen","last"]:
		if not data.get(key) is Dictionary:
			return false
	if not _valid_story(data):
		return false
	if data.runs.is_empty() or data.counts.size()!=BADGES.size():
		return false
	for run in data.runs:
		if run.strip_edges().is_empty() or not is_same(data.runs[run],true):
			return false
	for key in SETS:
		var items = data.seen.get(key)
		if not items is Array or items.size()!=data.counts.get(key):
			return false
		for item in items:
			if item not in SETS[key] or items.count(item)>1:
				return false
	var unlocked := 0
	for row in BADGES:
		var key: String = row[0]
		if not _integer(data.counts.get(key),0,row[3]):
			return false
		data.counts[key] = int(data.counts[key])
		if data.counts[key] == row[3]:
			if not data.earned.get(key) is String or data.earned[key].is_empty():
				return false
			unlocked += 1
	if data.earned.size()!=unlocked or data.counts.ten!=mini(10,data.runs.size()) or data.counts.reputation<data.score:
		return false
	var receipt: Dictionary = data.last
	if receipt.get("state")!="posted" or not receipt.get("message") is String or not receipt.get("pledge") is String:
		return false
	if not receipt.get("lines") is Array or not receipt.get("unlocked") is Array or receipt.lines.size()>6:
		return false
	for line in receipt.lines:
		if not line is String:
			return false
	for item in receipt.unlocked:
		if not item is Dictionary or not _integer(item.get("index"),0,BADGES.size()-1) or not item.get("name") is String:
			return false
		item.index = int(item.index)
	for key in ["before","after","delta","raw"]:
		if not _integer(receipt.get(key),-5,100):
			return false
		receipt[key] = int(receipt[key])
	data.score = int(data.score)
	return receipt.after == data.score and receipt.delta == receipt.after-receipt.before and receipt.before>=0 \
		and data.score == clampi(receipt.before+clampi(receipt.raw,-4,12),0,100)


func _read() -> bool:
	if not FileAccess.file_exists(_path):
		if not FileAccess.file_exists(_path+".previous"):
			return true
		if DirAccess.rename_absolute(_path+".previous",_path)!=OK:
			error = "无法恢复上次车队档案，已保留备份。"
			return false
	var file := FileAccess.open(_path,FileAccess.READ)
	if not file:
		error = "车队档案无法读取，已保留原文件。"
		return false
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not _valid(json.data):
		error = "车队档案损坏或版本不兼容，已保留原文件。"
		return false
	_data = json.data
	return true


func _commit(data: Dictionary, marker: String) -> bool:
	var tmp := "%s.%d.%d.tmp" % [_path,OS.get_process_id(),get_instance_id()]
	var file := FileAccess.open(tmp,FileAccess.WRITE)
	if not file:
		error = "无法创建临时车队档案。"
		return false
	var content := JSON.stringify(data)
	file.store_string(content)
	file.flush()
	var ok := file.get_error()==OK
	file.close()
	var previous := _path + ".previous"
	var replacing := FileAccess.file_exists(_path)
	if not ok or FileAccess.get_file_as_string(tmp)!=content or not DirAccess.dir_exists_absolute(marker) \
			or (replacing and DirAccess.rename_absolute(_path,previous)!=OK):
		DirAccess.remove_absolute(tmp)
		error = "车队档案未能写入，已保留上次记录。"
		return false
	if DirAccess.rename_absolute(tmp,_path)!=OK:
		if replacing:
			DirAccess.rename_absolute(previous,_path)
		DirAccess.remove_absolute(tmp)
		error = "车队档案未能替换，已保留上次记录。"
		return false
	if replacing:
		DirAccess.remove_absolute(previous)
	return true
