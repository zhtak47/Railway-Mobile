extends RefCounted

# DF4C 巡航估时，含龙浦，两处线路选择共用一把尺。
const MINUTES := [12,25,18,27]
const Kit := preload("res://view/battle/field_kit.gd")
const MARKS := ["签收", "委托", "护送"]
const ACTIONS := [
	"港外击毁红布车，再到渔浦交客",
	"铁山鸣笛 W，Z 前慢行 X 满 3 秒",
	"鹰堡清哨或慢行，再到机场慢行 3 秒",
	"倒入 09 领料，再到东场口停 1 秒"
]


# 只读历史。两项曾分别完成时，勾选数不能替代一次行程的最高星数。
static func marks(row: Dictionary) -> Array:
	return [not row.is_empty(),row.get("contract",false),row.get("escort",false)]


static func split_run(row: Dictionary) -> bool:
	return row.get("stars",0)<3 and row.get("contract",false) and row.get("escort",false)


static func route_hint(route: int, row: Dictionary, trial: bool) -> String:
	if trial:
		return "演练　" + ACTIONS[route]
	if row.get("stars",0)==3:
		return "本线已获三星"
	if split_run(row):
		return "分趟达成　·　同趟完成委托和护送可得三星"
	if row.get("contract",false):
		return "争护送星　·　可拦截 2 组或手瞄命中 18 次"
	return ("可选　" if row.is_empty() else "争委托星　") + ACTIONS[route]


static func route_help(route: int, name: String, row: Dictionary) -> String:
	var record := "未签收"
	if not row.is_empty():
		record = "单趟最佳 %d 星" % row.stars
		if split_run(row):
			record += "　委托与护送分趟达成"
		elif row.stars<3:
			record += "　未获" + ("护送星" if row.contract else "委托星" if row.escort else "委托星和护送星")
	return "\n".join([
		"%d  %s　·　DF4C 约 %d 分　·　%s" % [route+1,name,MINUTES[route],record],
		"委托　" + ACTIONS[route],
		"护送　手瞄命中 18 次，或拦截 2 组，或全列耐久均达 65% 且抢修未超限",
		"同趟签收并完成委托和护送得三星　·　I 简报"
	])


static func first_stop(via: Array) -> String:
	return "D" if via.find("D") < via.find("C") else "C"


static func bar(canvas: CanvasItem, box: Rect2, weight: int, limit: int, axis: int) -> void:
	canvas.draw_rect(box,Color("#405260"))
	var full := box.size.x * weight / axis
	var cap := box.size.x * limit / axis
	canvas.draw_rect(Rect2(box.position,Vector2(minf(full,cap),box.size.y)),Kit.LIME)
	if full > cap:
		var start := box.position.x+cap
		canvas.draw_rect(Rect2(start,box.position.y,full-cap,box.size.y),Kit.WARNING)
		for dx in range(5,int(full-cap),7):
			var p := Vector2(start+dx,box.position.y)
			canvas.draw_line(p,p+Vector2(-4,box.size.y),Color("#522d20"),1.5)
	canvas.draw_rect(Rect2(box.position.x+cap-1,box.position.y-3,2,box.size.y+6),Color.WHITE)


static func stages(bundle: Dictionary, quote: Dictionary, route: int) -> Array:
	var level: Dictionary = bundle.level
	var total := int(quote.depart_weight)
	var end := int(quote.post_dropoff_pickup_weight)
	var empty := end-int(level.expected_pickup_weight)
	if not level.id=="level_02_salt":
		return [["出库",total],["D  卸客",empty],["P  接油",end]]
	var rows := [["出库",total]]
	var first := first_stop(level.routes[route].via)
	var order := [0,1,2] if first=="D" else [0,2,1]
	for i in order:
		var car: Dictionary = bundle.wagons[level.mandatory_start_cars[i].wagon_id]
		total -= int(car.weight)
		rows.append([["B  客12","D  工03","C  平37"][i],total])
	var tank := int(bundle.wagons.mission_oil_tank.weight)
	rows.append(["E  护06",end-tank*2])
	rows.append(["F  一罐",end-tank])
	rows.append(["F  双罐",end])
	return rows
