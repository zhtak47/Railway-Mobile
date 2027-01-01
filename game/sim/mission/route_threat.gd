extends RefCounted

const BANDS := [0, 8, 20, 38, 58, 80]
const STATIONS := {"m_drop_pax":"D 站卸客", "m_pick_oil":"P 站接油", "m_deliver_fort":"F 站签收"}
const WINDOW := 5.0
const EPS := 0.000001

var score := 0
var level := 0
var peak := 0
var last_change := "沿线平静"
var reports := {}
var delivered := 0
var interrupted := 0
var ledger := {}
var next_cooling := 33.0


func snapshot() -> Dictionary:
	return {"score":score, "peak":peak, "last_change":last_change, "reports":reports.duplicate(true),
		"next_cooling":next_cooling, "delivered":delivered, "interrupted":interrupted, "ledger":ledger.duplicate(true)}


func restore(state: Dictionary) -> void:
	for key in state:
		if key in ["reports","ledger"]:
			set(key, state[key].duplicate(true))
		elif key in ["score","peak","last_change","next_cooling","delivered","interrupted"]:
			set(key, state[key])
	_adjust(0)


func _adjust(delta: int) -> void:
	score = clampi(score + delta, 0, 100)
	peak = maxi(peak,score)
	level = BANDS.bsearch(score, false) - 1


func noise(now: float) -> void:
	next_cooling = now + 33.0


func add(id: String, points: int, title: String, now: float) -> void:
	if ledger.has(id):
		return
	var previous := score
	_adjust(points)
	ledger[id] = {"at":now, "points":score-previous, "reason":title}
	last_change = "%s %+d" % [title,score-previous]
	noise(now)


func job(id: String, title: String, now: float, pass_used := false) -> void:
	add("job:"+id, 1 if pass_used else 2, title, now)


func contract(id: String, now: float) -> void:
	add("contract:"+id, 20, "加急条款", now)


func contact(en: Dictionary, now: float) -> void:
	var area: String = en.source_id
	if ledger.has("radio:"+area):
		return
	if not reports.has(area):
		reports[area] = {"deadline":now+WINDOW, "members":[]}
		noise(now)
	var members: Array = reports[area].members
	if not en.id in members:
		members.append(en.id)


# Check survivors after damage in this simulation tick. A later tick must not undo
# a report which was already complete before the last participant disappeared.
func step(now: float, actors: Array) -> void:
	if not reports.is_empty():
		var living := {}
		for en in actors:
			if en.alive and reports.has(en.source_id):
				living[en.id] = true
		for key: String in reports.keys():
			var report: Dictionary = reports[key]
			var overdue: bool = now > report.deadline + EPS
			if not overdue:
				var members: Array = report.members
				for i in range(members.size()-1,-1,-1):
					if not living.has(members[i]):
						members.remove_at(i)
			if report.members.is_empty():
				interrupted += 1
				add("radio:"+key, 0, "通报中断", now)
			elif now >= report.deadline - EPS:
				delivered += 1
				add("radio:"+key, 15, "通报已发", now)
			else:
				continue
			reports.erase(key)
	if score > 0 and reports.is_empty() and now >= next_cooling - EPS:
		var fall := mini(score, 1 + floori((now-next_cooling+EPS)/3.0))
		next_cooling += fall * 3.0
		_adjust(-fall)
		last_change = "静默降温  -%d" % fall

