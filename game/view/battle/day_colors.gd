extends RefCounted
## Scene colour cues, in display RGB. Hours are simulation hours, never wall time.
## Alpha is the tint strength for the small map preview. Grade the world before UI.
const HOURS := [0.0, 4.0, 6.0, 8.5, 12.0, 15.5, 18.0, 20.0, 22.0, 24.0]
const VALLEY := [
	Color("10294c91"), Color("182e5091"), Color("f59a6248"), Color("ffe8bb14"),
	Color("ffeed000"), Color("ffedb70e"), Color("ef722c57"), Color("4a375872"),
	Color("10294c91"), Color("10294c91")]
const SALT := [
	Color("0c284781"), Color("15345283"), Color("ffb06948"), Color("ffd69711"),
	Color("fff6da00"), Color("ffe9aa10"), Color("fc803453"), Color("5636516c"),
	Color("0c284781"), Color("0c284781")]
const NIGHT := [1.0, 0.95, 0.28, 0.0, 0.0, 0.0, 0.22, 0.77, 1.0, 1.0]
const SUN := [0.0, 0.0, 0.81, 0.21, 0.0, 0.12, 1.0, 0.20, 0.0, 0.0]

static func sample(hour: float, salt := false, cloud := 0.0) -> Dictionary:
	var h := fposmod(hour,24.0)
	var i := 0
	while h >= HOURS[i+1]:
		i += 1
	var f := smoothstep(HOURS[i],HOURS[i+1],h)
	var night := lerpf(NIGHT[i],NIGHT[i+1],f)
	var overcast := clampf(cloud,0.0,1.0)
	var sun := lerpf(SUN[i],SUN[i+1],f) * (1.0-0.72*overcast)
	var palette := SALT if salt else VALLEY
	var wash: Color = palette[i].lerp(palette[i+1],f)
	wash = wash.lerp(Color(0.36,0.43,0.52,wash.a),overcast*0.48*(1.0-night))
	var shadow := Color("223e60") if salt else Color("263857")
	var reflection := Color("ffb976") if salt else Color("ffb597")
	reflection = Color("b8d8ed").lerp(reflection,sun).lerp(Color("799cc2"),night)
	return {"tint":wash,"shadow":shadow,"sky":reflection,"sun":sun,"night":night,
		"window":clampf(night*1.08+sun*0.12,0.0,1.0)}

static func tint(hour: float, salt := false, cloud := 0.0) -> Color:
	return sample(hour,salt,cloud).tint

static func editor_salt(doc: Dictionary) -> bool:
	var land: Dictionary = doc.get("landform",{})
	if not land.is_empty():
		return land.get("preset","")=="coast"
	return doc.get("base","grass") in ["sand","salt_original"]

static func editor_cloud(weather: int) -> float:
	return [0.0,0.85,0.65,0.4][clampi(weather,0,3)]

static func editor_tint(doc: Dictionary, hour: float, weather: int) -> Color:
	return tint(hour,editor_salt(doc),editor_cloud(weather))

