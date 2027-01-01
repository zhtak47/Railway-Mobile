class_name SimDataLoader
extends RefCounted


static func _read_json(path: String, errors: Array[String]) -> Dictionary:
	if not FileAccess.file_exists(path):
		errors.append("Missing JSON file: %s" % path)
		return {}
	var raw := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		errors.append("Invalid JSON dictionary in: %s" % path)
		return {}
	return parsed


static func load_bundle(level_path: String = "res://data/levels/level_01_beginning.json", data_root: String = "res://data") -> Dictionary:
	var errors: Array[String] = []
	var scale_doc := _read_json("%s/world_scale.json" % data_root, errors)
	var loco_doc := _read_json("%s/locomotives.json" % data_root, errors)
	var wagon_doc := _read_json("%s/wagons.json" % data_root, errors)
	var turret_doc := _read_json("%s/turrets.json" % data_root, errors)
	var enemy_doc := _read_json("%s/enemies.json" % data_root, errors)
	var audio_doc := _read_json("%s/audio_manifest.json" % data_root, errors)
	var level_doc := _read_json(level_path, errors)

	var locos: Dictionary = {}
	for item: Dictionary in loco_doc.get("locomotives", []):
		locos[String(item.get("id", ""))] = item

	var wagons: Dictionary = {}
	for item: Dictionary in wagon_doc.get("wagons", []):
		wagons[String(item.get("id", ""))] = item

	var turrets: Dictionary = {}
	for item: Dictionary in turret_doc.get("turrets", []):
		turrets[String(item.get("id", ""))] = item

	for loco: Dictionary in locos.values():
		var builtin: Variant = loco.get("builtin_turret_id")
		if builtin == null or builtin == "":
			continue
		if not turrets.has(builtin):
			errors.append("Unknown built-in turret %s on %s" % [builtin, loco.id])
		if loco.has("tractive_kn"):
			if float(loco.tractive_kn) <= 0.0 or float(loco.get("mount_reload",0)) <= 0.0 or float(loco.get("mount_range",0)) <= 0.0:
				errors.append("Invalid locomotive or mount ratings on %s" % loco.id)
			var recovery := float(loco.get("regen_fraction",0.0))
			if recovery < 0.0 or recovery > 0.5 or (recovery > 0.0 and loco.propulsion != "electric"):
				errors.append("Invalid brake recovery on %s" % loco.id)
		var offset: Variant = loco.get("builtin_offset", 0.0)
		if not (offset is float or offset is int) or absf(float(offset)) > float(loco.length) * 0.5:
			errors.append("Invalid built-in turret offset on %s" % loco.id)

	var enemies: Dictionary = {}
	for item: Dictionary in enemy_doc.get("enemies", []):
		var id := String(item.get("id", ""))
		if id.is_empty() or enemies.has(id):
			errors.append("Missing or duplicate enemy id: " + id)
		if item.get("domain") not in ["ground", "air", "facility"] or item.get("max_hp", 0) <= 0 or item.get("reload_sec", 0) <= 0:
			errors.append("Invalid enemy stats: " + id)
		enemies[id] = item

	if not level_doc.is_empty():
		if level_doc.get("id") == "level_01_beginning":
			for number in range(1, 65):
				var id := "enemy_c%02d" % number
				var unit: Dictionary = enemies.get(id, {})
				if unit.get("maneuver") not in ["straight", "hook", "cross", "hold", "orbit", "sweep", "pass"] \
						or unit.get("target") not in ["near", "head", "tail", "loco", "cargo", "weak"] \
						or unit.get("trait", "") not in ["", "link", "repair", "rush", "rage"] \
						or unit.get("burst_count", 0) < 1:
					errors.append("Missing or invalid reinforcement: " + id)
		var def_loco := String(level_doc.get("default_loco", ""))
		if not locos.has(def_loco):
			errors.append("Level references unknown default_loco: %s" % def_loco)

		var node_ids: Dictionary = {}
		for n: Dictionary in level_doc.get("nodes", []):
			var nid := String(n.get("id", ""))
			if node_ids.has(nid):
				errors.append("Duplicate node id: %s" % nid)
			node_ids[nid] = n

		var edge_ids: Dictionary = {}
		for e: Dictionary in level_doc.get("edges", []):
			var eid := String(e.get("id", ""))
			if edge_ids.has(eid):
				errors.append("Duplicate edge id: %s" % eid)
			edge_ids[eid] = e
			if not node_ids.has(String(e.get("from", ""))):
				errors.append("Edge %s missing from-node %s" % [eid, e.get("from", "")])
			if not node_ids.has(String(e.get("to", ""))):
				errors.append("Edge %s missing to-node %s" % [eid, e.get("to", "")])

		for nid: String in node_ids.keys():
			var n: Dictionary = node_ids[nid]
			if String(n.get("type", "")) == "junction":
				var trunk := String(n.get("trunk", ""))
				if not edge_ids.has(trunk):
					errors.append("Junction %s missing trunk edge %s" % [nid, trunk])
				var branches: Array = n.get("branches", [])
				if branches.size() != 2:
					errors.append("Junction %s must have 2 branches" % nid)
				for b in branches:
					if not edge_ids.has(String(b)):
						errors.append("Junction %s missing branch edge %s" % [nid, b])

		for item: Dictionary in level_doc.get("mandatory_start_cars", []):
			var wid := String(item.get("wagon_id", ""))
			if not wagons.has(wid):
				errors.append("Mandatory car references unknown wagon_id: %s" % wid)

		for sc: Dictionary in level_doc.get("static_consists", []):
			var se := String(sc.get("edge_id", ""))
			if not edge_ids.has(se):
				errors.append("Static consist %s unknown edge_id: %s" % [sc.get("id", ""), se])
			for c: Dictionary in sc.get("cars", []):
				var wid := String(c.get("wagon_id", ""))
				if not wagons.has(wid):
					errors.append("Static consist car unknown wagon_id: %s" % wid)

		for en: Dictionary in level_doc.get("enemies", []):
			var eid_ref := String(en.get("enemy_id", ""))
			if not enemies.has(eid_ref):
				errors.append("Level enemy %s unknown enemy_id: %s" % [en.get("id", ""), eid_ref])

	return {
		"ok": errors.is_empty(),
		"errors": errors,
		"scale": scale_doc,
		"locos": locos,
		"wagons": wagons,
		"turrets": turrets,
		"enemies": enemies,
		"audio": audio_doc,
		"level": level_doc,
	}
