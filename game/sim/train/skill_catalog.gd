extends RefCounted

const GROUPS := {"B":"押运与清障", "E":"气象与路况", "J":"沿线联运", "M":"海津机务", "S":"能源与空运", "T":"车列防护"}
const PRESETS := {
	"干线货运":["J12","T04","M01","M14","J01","J09","J10","J15","J08","J13",
		"J05","J02","J03","J04","J06","J11","J14","M04","M11","J07",
		"S01","S02","S04","M07","M09","M15","T01","T09","E11","M06"],
	"押运保价":["B01","T02","B05","B02","S05","B08","T01","B04","S06","B14",
		"B03","B06","B07","B09","B10","B11","B12","B13","M13","B15",
		"S09","S10","S11","S12","S13","S14","S15","T06","T11","T12"],
	"恶劣气象":["E08","M02","E03","E01","E02","E04","E05","E09","M05","E10",
		"E06","E07","E11","E12","E13","E14","M03","M04","T03","E15",
		"M08","M10","M12","T05","T07","T08","T14","S07","S08","S03"]
}

static var _items: Dictionary = {}

static func items() -> Dictionary:
	if _items.is_empty():
		for section in ["map", "rail", "field"]:
			var path := "res://data/%s_skills.json" % section
			var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if data is Dictionary:
				_items.merge(data)
	return _items

