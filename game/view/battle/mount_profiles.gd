extends RefCounted

# Visual fittings only. Slot occupancy and gun behaviour come from the loadout.
const KINDS := {
	"turret_mg": "guard",
	"turret_wren": "guard",
	"turret_escort": "guard",
	"turret_tail": "guard",
	"turret_drum": "guard",
	"turret_rivet": "guard",
	"turret_pace": "guard",
	"turret_bell": "guard",
	"turret_cannon": "casemate",
	"turret_twin_cannon": "casemate",
	"turret_shard": "casemate",
	"turret_star": "casemate",
	"turret_anvil": "casemate",
	"turret_bunker_buster": "casemate",
	"turret_flak": "flak",
	"turret_kite": "flak",
	"turret_wind": "flak",
	"turret_cloud": "flak",
	"turret_hunter": "flak",
	"turret_hammer": "heavy",
	"turret_heavy_howitzer": "heavy",
	"turret_echo": "heavy",
	"turret_breaker": "heavy",
	"turret_demolisher": "service",
	"turret_quarry": "service",
	"turret_medic": "service",
	"turret_patch": "service",
	"turret_dynamo": "service",
	"turret_rescue": "service",
	"turret_beacon": "sensor",
	"turret_signal": "sensor",
	"turret_jam": "sensor",
	"turret_shunt": "sensor",
	"turret_link": "sensor",
}


# The compatible existing shoe, seat count and upper mechanism. A shoe owns no slot.
const ADAPTERS := {
	"turret_wr6": ["turret_heavy_howitzer", 3, "fixed"],
	"turret_jf1": ["turret_flak", 1, "swivel"],
	"turret_qc2": ["turret_twin_cannon", 2, "split"],
	"turret_qy2": ["turret_mg", 1, "swivel"],
	"turret_pt9": ["turret_cannon", 1, "swivel"],
	"turret_pc3": ["turret_star", 1, "swivel"],
	"turret_ph2": ["turret_twin_cannon", 2, "split"],
	"turret_ps6": ["turret_cannon", 1, "swivel"],
	"turret_wj2": ["turret_link", 2, "fixed"],
	"turret_pg16": ["turret_flak", 1, "swivel"],
	"turret_pk3": ["turret_cloud", 2, "swivel"],
	"turret_jg4": ["turret_cloud", 2, "swivel"],
	"turret_tl3": ["turret_heavy_howitzer", 3, "fixed"],
	"turret_hj4": ["turret_hammer", 2, "fixed"],
	"turret_pm8": ["turret_flak", 1, "swivel"],
	"turret_xf6": ["turret_heavy_howitzer", 3, "fixed"],
	"turret_xf2": ["turret_hammer", 2, "fixed"],
	"turret_xf8": ["turret_link", 2, "fixed"],
	"turret_pz7": ["turret_bunker_buster", 1, "swivel"],
	"turret_pj6": ["turret_breaker", 2, "swivel"],
	"turret_wb6": ["turret_link", 2, "swivel"],
	"turret_wd2": ["turret_jam", 1, "fixed"],
	"turret_wr9": ["turret_signal", 1, "fixed"],
	"turret_wr2": ["turret_jam", 1, "fixed"],
	"turret_wr3": ["turret_link", 2, "fixed"],
	"turret_qd4": ["turret_mg", 1, "swivel"],
	"turret_qz5": ["turret_wren", 1, "swivel"],
	"turret_pf2": ["turret_cannon", 1, "swivel"],
	"turret_pd2": ["turret_star", 1, "swivel"],
	"turret_zd7": ["turret_twin_cannon", 2, "swivel"],
}

# Side apron, line on the roof and the steel behind the bearing. The steel
# varies with the coach finish without tinting the lens or the whole weapon.
const COACH := {
	"PA2":    [Color("#9c4331"), Color("#d3bfa9"), Color("#897c6b")],
	"CRH2A":  [Color("#315494"), Color("#f5e4bf"), Color("#acb1b6")],
	"ED4M":   [Color("#304f40"), Color("#d6a634"), Color("#776f5e")],
	"VT642":  [Color("#95312c"), Color("#b7b9af"), Color("#747272")],
	"E200":   [Color("#187050"), Color("#3dadb0"), Color("#a6a9a4")],
	"E301":   [Color("#96ac32"), Color("#47502c"), Color("#a2a59e")],
	"VOY":    [Color("#702934"), Color("#db9b29"), Color("#635853")],
	"B82500": [Color("#624979"), Color("#ba5844"), Color("#aaa5a1")],
	"C395":   [Color("#253876"), Color("#deb03d"), Color("#525f73")],
	"ICE":    [Color("#af362f"), Color("#ede3c7"), Color("#bbbbaf")],
	"KTX":    [Color("#3c5190"), Color("#f2e6c4"), Color("#828491")],
	"CRH5":   [Color("#285576"), Color("#e59f42"), Color("#808d95")]
}


static func adapter(id: String) -> String:
	return ADAPTERS[id][0] if ADAPTERS.has(id) else id


static func kind(id: String) -> String:
	return KINDS.get(adapter(id), "")


static func fixed(id: String) -> bool:
	return ADAPTERS.has(id) and ADAPTERS[id][2] == "fixed"


static func split(id: String) -> bool:
	return id == "turret_qc2" or id == "turret_ph2"
