extends RefCounted
# R07: one vocabulary shared by BattleFx, SaltSurface and the editor trial.
# Keep the older "land" response as a compatibility alias at the call sites
# that still drive sound effects and the pre-R07 tests.

const DECK := "deck"
const WATER := "water"
const SOIL := "soil"
const DRY_SALT := "dry_salt"
const WET_SALT := "wet_salt"
const ALL := [DECK, WATER, SOIL, DRY_SALT, WET_SALT]


static func legacy(kind: String) -> String:
	return "land" if kind in [SOIL, DRY_SALT, WET_SALT] else kind


static func from_legacy(kind: String) -> String:
	return SOIL if kind == "land" else kind


static func is_ground(kind: String) -> bool:
	return kind in [SOIL, DRY_SALT, WET_SALT]


static func label(kind: String) -> String:
	match kind:
		DECK: return "桥面"
		WATER: return "水面"
		SOIL: return "土壤"
		DRY_SALT: return "干盐"
		WET_SALT: return "湿盐"
	return kind
