extends RefCounted

# Railhead to the top of the painted vehicle, in metres. Raised collectors
# count, equipped guns do not. Never use these dimensions for simulation.
const PERSON := 1.75
const HEIGHT := {
	"loco_saddle": 4.25, "loco_frog": 4.20, "loco_rhino": 4.30, "loco_express": 5.45,
	"loco_wren": 4.165, "loco_foundry": 4.780, "loco_merlin": 3.988, "loco_titan": 4.94,
	"loco_badger": 4.275, "loco_pine": 4.755, "loco_comet": 4.553, "loco_arrow": 4.369,
	"loco_harrier": 5.72, "loco_tide": 4.81, "loco_basalt": 5.33, "loco_stride": 5.32,
	"loco_c11": 3.95, "loco_js": 4.72, "loco_d51": 3.98, "loco_br52": 4.55,
	"loco_p36": 5.05, "loco_j611": 4.84, "loco_ad60": 4.34, "loco_bigboy": 4.95,
	"loco_tem18": 4.59, "loco_dd51": 3.95, "loco_f7": 4.56, "loco_v200": 4.18,
	"loco_df11": 4.74, "loco_class66": 3.92, "loco_es44": 4.83, "loco_te116": 5.06,
	# Electric: rail to raised pantograph, in metres.
	"loco_ce68": 5.50, "loco_ss1": 5.50, "loco_ef81": 5.20, "loco_bb7200": 5.30,
	"loco_br103": 5.40, "loco_gg1": 5.50, "loco_ss4g": 5.50, "loco_ep20": 5.90,
	"loco_taurus": 5.30, "loco_dm3": 5.50,
	"mission_passenger": 4.15, "mission_armed_passenger": 4.19,
	"mission_oil_tank": 4.20, "mission_tank_carrier": 3.97,
	"flat37": 3.53, "wash03": 4.22, "guard06": 4.19, "oil21": 4.12, "oil24": 3.94,
	"wagon_1slot": 1.55, "wagon_2slot": 1.95, "wagon_3slot": 1.77, "wagon_repair": 4.14,
	"wagon_coal": 3.46, "wagon_tender": 3.97, "wagon_condense": 4.18,
	"wagon_diesel": 3.76, "wagon_bowser": 3.90, "wagon_pump": 4.05,
	"wagon_generator": 4.02, "wagon_battery": 3.62, "wagon_turbine": 4.29,
	"wagon_grain": 4.25, "wagon_timber": 3.64, "wagon_ore": 3.43, "wagon_steel": 3.51,
	"wagon_reefer": 4.08, "wagon_cement": 4.03, "wagon_pipe": 3.38, "wagon_mail": 4.10,
	"wagon_transformer": 4.31, "wagon_parcel": 4.03, "wagon_milk": 3.94,
	"wagon_fruit": 4.02, "wagon_textile": 4.10, "wagon_copper": 3.72,
	"wagon_glass": 4.06, "wagon_vehicle": 3.62, "wagon_container": 4.22,
	"wagon_vault": 4.11, "wagon_workshop": 4.32, "wagon_crane": 4.54,
	"wagon_medic": 4.12, "wagon_tractor": 4.28, "wagon_brake": 4.10,
	"wagon_radio": 5.09, "wagon_scout": 4.23, "wagon_depot": 4.07, "wagon_recovery": 4.32,
	"wagon_guard": 2.77, "wagon_escort": 2.62, "wagon_citadel": 2.93,
	"wagon_twin": 2.75, "wagon_bastion": 2.99, "wagon_line": 2.34,
	"wagon_shield": 3.33, "wagon_command": 3.88, "wagon_fort": 2.40,
}


# Transparent scanlines above the roof and below the wheels in the source
# atlas. Keep the two-pixel sampling gutter, but exclude it from the gauge.
static func margins(id: String) -> Vector2:
	match id:
		"flat37", "oil21", "oil24", "wash03":
			return Vector2(2,1)
		"guard06":
			return Vector2(3,1)
		"loco_basalt", "loco_merlin", "loco_saddle":
			return Vector2(3,2)
		"loco_titan":
			return Vector2(2,3)
		# The electric and recent side crops are tight to the painted top and wheel base;
		# excluding a gutter here would shrink the measured height against PERSON.
		"loco_c11", "loco_js", "loco_d51", "loco_br52", \
			"loco_p36", "loco_j611", "loco_ad60", "loco_bigboy", \
			"loco_tem18", "loco_dd51", "loco_f7", "loco_v200", \
			"loco_df11", "loco_class66", "loco_es44", "loco_te116", \
			"loco_express", "loco_harrier", "loco_ce68", "loco_ss1", "loco_ef81", "loco_bb7200", "loco_br103", \
			"loco_gg1", "loco_ss4g", "loco_ep20", "loco_taurus", "loco_dm3":
			return Vector2(0,0)
		"mission_oil_tank", "wagon_bowser", "wagon_reefer":
			return Vector2(5,4)
		"mission_passenger", "wagon_bastion", "wagon_citadel", "wagon_command", "wagon_container", "wagon_crane", "wagon_depot", "wagon_pipe", "wagon_timber", "wagon_transformer", "wagon_turbine", "wagon_vehicle":
			return Vector2(4,4)
		"wagon_1slot":
			return Vector2(4,3)
		"wagon_3slot", "wagon_repair":
			return Vector2(4,5)
		"wagon_brake":
			return Vector2(7,6)
		"wagon_coal":
			return Vector2(14,6)
		"wagon_condense":
			return Vector2(7,4)
		"wagon_diesel", "wagon_guard", "wagon_parcel", "wagon_scout":
			return Vector2(6,6)
		"wagon_fort", "wagon_line":
			return Vector2(3,3)
		"wagon_ore":
			return Vector2(12,5)
		"wagon_shield":
			return Vector2(7,7)
		"wagon_tender":
			return Vector2(11,5)
		"wagon_textile":
			return Vector2(6,5)
	return Vector2(2,2) if id.begins_with("loco_") else Vector2(5,5)


static func dimensions(id: String, crop: Vector2) -> Vector2:
	var empty := margins(id)
	return crop * (float(HEIGHT[id]) / (crop.y - empty.x - empty.y))
