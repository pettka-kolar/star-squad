# res://scripts/geoscape/run_state.gd
# Partitioned save-state model for Project Star Squad (GDD v1.1 Sections 5, 6, 7, 10).
# Clearly separates PersistentProfile (soldiers & pilots surviving run resets)
# from ActiveRunState (bases, globe, economy, tech, and Alien Control reset each run).
class_name RunState
extends RefCounted

const NEW_BASE_CREDITS_COST: int = 300
const NEW_BASE_STEELITE_COST: int = 6
const RECRUIT_SOLDIER_COST: int = 200
const PILOT_HIRE_COST: int = 200
const SCIENTIST_HIRE_COST: int = 120
const TECHNICIAN_HIRE_COST: int = 120
const SCIENTISTS_PER_LAB: int = 8
const TECHNICIANS_PER_WORKSHOP: int = 8
const SOLDIERS_PER_QUARTERS: int = 12
const PILOTS_PER_HANGAR: int = 6
const BASE_RADAR_RANGE: float = 0.23
const BASE_FIGHTER_SPEED: float = 0.065
const DEFAULT_EXHAUSTION_TARGET: int = 580
const DEFAULT_TRUST_TARGET: int = 500

const RESOURCE_IDS: Array[String] = [
	"steelite",
	"titan_alloy",
	"volt_cells",
	"xeno_shell",
	"star_crystal",
	"plasma_core",
]

const FACILITY_SPECS: Dictionary = {
	"radar_array": {
		"credits": 150,
		"steelite": 3,
		"volt_cells": 2,
		"hours": 12.0,
	},
	"pilot_hangar": {
		"credits": 200,
		"steelite": 4,
		"volt_cells": 0,
		"hours": 16.0,
	},
	"medbay": {
		"credits": 140,
		"steelite": 3,
		"volt_cells": 0,
		"hours": 10.0,
	},
	"research_lab": {
		"credits": 180,
		"steelite": 4,
		"volt_cells": 1,
		"hours": 14.0,
	},
	"workshop": {
		"credits": 180,
		"steelite": 4,
		"volt_cells": 1,
		"hours": 14.0,
	},
	"training_gym": {
		"credits": 160,
		"steelite": 3,
		"volt_cells": 1,
		"hours": 12.0,
		"required_tech": "terran_field_gadgets",
	},
	"advanced_medbay": {
		"credits": 240,
		"steelite": 2,
		"titan_alloy": 2,
		"xeno_shell": 2,
		"volt_cells": 0,
		"hours": 18.0,
		"required_tech": "alien_materials_analysis",
	},
	"hyper_radar": {
		"credits": 260,
		"steelite": 0,
		"titan_alloy": 2,
		"volt_cells": 4,
		"hours": 18.0,
		"required_tech": "emp_countermeasures",
	},
}

const CONTINENT_IDS: Array[String] = [
	"north_america",
	"south_america",
	"europe",
	"africa",
	"asia",
	"australia",
]

const CONTINENT_CENTERS: Dictionary = {
	"north_america": Vector2(0.20, 0.30),
	"south_america": Vector2(0.29, 0.67),
	"europe": Vector2(0.51, 0.27),
	"africa": Vector2(0.53, 0.56),
	"asia": Vector2(0.73, 0.32),
	"australia": Vector2(0.83, 0.72),
}

const CONTINENT_BASE_INCOME: Dictionary = {
	"north_america": 110,
	"south_america": 65,
	"europe": 105,
	"africa": 70,
	"asia": 115,
	"australia": 55,
}

# Low-detail stylized Earth continent polygons in normalized [0..1] map coordinates.
const CONTINENT_POLYGONS: Dictionary = {
	"north_america": [
		Vector2(0.06, 0.14), Vector2(0.22, 0.12), Vector2(0.32, 0.17),
		Vector2(0.33, 0.28), Vector2(0.26, 0.38), Vector2(0.24, 0.48),
		Vector2(0.20, 0.49), Vector2(0.16, 0.41), Vector2(0.11, 0.32),
		Vector2(0.05, 0.23),
	],
	"south_america": [
		Vector2(0.22, 0.50), Vector2(0.31, 0.50), Vector2(0.37, 0.60),
		Vector2(0.34, 0.74), Vector2(0.28, 0.87), Vector2(0.24, 0.85),
		Vector2(0.23, 0.68), Vector2(0.20, 0.57),
	],
	"europe": [
		Vector2(0.43, 0.18), Vector2(0.55, 0.15), Vector2(0.60, 0.21),
		Vector2(0.58, 0.34), Vector2(0.50, 0.36), Vector2(0.44, 0.34),
		Vector2(0.42, 0.26),
	],
	"africa": [
		Vector2(0.44, 0.38), Vector2(0.57, 0.38), Vector2(0.62, 0.49),
		Vector2(0.59, 0.66), Vector2(0.53, 0.77), Vector2(0.48, 0.73),
		Vector2(0.45, 0.57), Vector2(0.41, 0.47),
	],
	"asia": [
		Vector2(0.58, 0.14), Vector2(0.79, 0.13), Vector2(0.92, 0.21),
		Vector2(0.90, 0.36), Vector2(0.83, 0.47), Vector2(0.74, 0.52),
		Vector2(0.66, 0.47), Vector2(0.61, 0.38), Vector2(0.57, 0.26),
	],
	"australia": [
		Vector2(0.76, 0.63), Vector2(0.88, 0.62), Vector2(0.92, 0.72),
		Vector2(0.88, 0.82), Vector2(0.78, 0.81), Vector2(0.74, 0.72),
	],
}

# --- PersistentProfile (survives run resets) ---
var persistent_soldiers: Array[Dictionary] = []
var persistent_pilots: Array[Dictionary] = []
var unlocked_difficulties: Array[String] = ["cadet", "commander", "hero", "legend"]
var discovered_endings: Array[String] = []

# --- ActiveRunState (wiped every run) ---
var difficulty_tier: String = "cadet"
var game_hours: float = 0.0
var funding_cycle_interval_hours: float = 72.0
var funding_cycle_hours: float = 0.0
var next_ufo_spawn_hours: float = 14.0

var credits: int = 600
var extra_upkeep: int = 0
var resources: Dictionary = {}
var storage: Dictionary = {}
var scientists: int = 5
var technicians: int = 5

var obtained_alien_tech_ids: Array[String] = []
var researched_tech_ids: Array[String] = []
var active_research: Dictionary = {} # tech_id -> { "scientists": int, "hours_spent": float }
var manufacturing_queue: Array[Dictionary] = [] # [{ "order_id", "manuf_id", "remaining_qty", "total_qty", "technicians", "progress_hours", "work_hours" }]
var active_global_effects: Array[String] = []
var built_special_craft: Array[String] = []

var alien_control: int = 0
var alien_war_exhaustion: int = 0
var diplomatic_trust: int = 0
var revealed_meters: Dictionary = {
	"alien_exhaustion": false,
	"diplomatic_trust": false,
}
var run_status: String = "active" # active | victory_military | victory_exhaustion | victory_diplomatic | defeat_control | defeat_bankrupt | defeat_squad
var run_stats: Dictionary = {}

# Base-bound & world arrays
var bases: Array[Dictionary] = []
var soldiers: Array[Dictionary] = []
var pilots: Array[Dictionary] = []
var fighters: Array[Dictionary] = []
var transports: Array[Dictionary] = []
var transfers: Array[Dictionary] = []
var ufos: Array[Dictionary] = []
var mission_sites: Array[Dictionary] = []

var _next_base_num: int = 2
var _next_fighter_num: int = 2
var _next_transport_num: int = 2
var _next_soldier_num: int = 4
var _next_pilot_num: int = 3
var _next_ufo_num: int = 1
var _next_site_num: int = 1
var _next_order_num: int = 1
var _next_transfer_num: int = 1


func _init() -> void:
	_ensure_default_persistent_roster()


func init_new_run(difficulty: String = "cadet", game_data: Node = null) -> void:
	_ensure_default_persistent_roster()
	difficulty_tier = difficulty if ["cadet", "commander", "hero", "legend"].has(difficulty) else "cadet"
	game_hours = 0.0
	if game_data != null and game_data.has_method("get_balance_value"):
		funding_cycle_interval_hours = float(game_data.call("get_balance_value", "economy.funding_cycle_interval_hours", 168.0))
	else:
		funding_cycle_interval_hours = 168.0
	funding_cycle_hours = 0.0
	next_ufo_spawn_hours = _get_initial_ufo_delay()
	run_status = "active"
	extra_upkeep = 0

	match difficulty_tier:
		"cadet":
			credits = 650
		"commander":
			credits = 550
		"hero":
			credits = 450
		"legend":
			credits = 380
		_:
			credits = 600

	resources = {
		"steelite": 12,
		"titan_alloy": 2,
		"volt_cells": 6,
		"xeno_shell": 0,
		"star_crystal": 0,
		"plasma_core": 0,
	}
	storage = {
		"volt_carbine": 1,
		"xeno_vest": 1,
		"flash_dash_pack": 3,
	}
	scientists = 5
	technicians = 5

	obtained_alien_tech_ids.clear()
	researched_tech_ids.clear()
	active_research.clear()
	manufacturing_queue.clear()
	active_global_effects.clear()
	built_special_craft.clear()

	alien_control = 0
	alien_war_exhaustion = 0
	diplomatic_trust = 0
	revealed_meters = {
		"alien_exhaustion": false,
		"diplomatic_trust": false,
	}
	run_stats = _default_run_stats()

	bases.clear()
	soldiers.clear()
	pilots.clear()
	fighters.clear()
	transports.clear()
	transfers.clear()
	ufos.clear()
	mission_sites.clear()

	_next_base_num = 2
	_next_fighter_num = 4
	_next_transport_num = 2
	_next_soldier_num = persistent_soldiers.size() + 1
	_next_pilot_num = persistent_pilots.size() + 1
	_next_ufo_num = 1
	_next_site_num = 1
	_next_order_num = 1
	_next_transfer_num = 1

	# Starting HQ in Central Europe with all 6 core facilities (GDD Section 6.2)
	bases.append({
		"id": "base_hq",
		"name": "Star HQ",
		"name_key": "geoscape.base.hq_name",
		"continent_id": "europe",
		"pos": CONTINENT_CENTERS["europe"] as Vector2,
		"facilities": [
			"soldier_quarters",
			"pilot_hangar",
			"research_lab",
			"workshop",
			"storage",
			"radar_array",
		],
		"facility_queue": [],
	})

	# Spawn healthy full-HP active copies of persistent soldiers & pilots at base_hq
	for p_soldier: Dictionary in persistent_soldiers:
		var s: Dictionary = p_soldier.duplicate(true)
		var max_hp: int = _compute_soldier_max_hp(s, game_data)
		s["base_id"] = "base_hq"
		s["max_hp"] = max_hp
		s["hp"] = max_hp
		s["heal_accum"] = 0.0
		s["xp_accum"] = 0.0
		s["assignment"] = "duty"
		s["knocked_out_for_run"] = false
		s["mission_charges"] = {}
		if not s.has("equipped_passives"):
			s["equipped_passives"] = []
		soldiers.append(s)

	for p_pilot: Dictionary in persistent_pilots:
		var p: Dictionary = p_pilot.duplicate(true)
		_hydrate_pilot_skills(p)
		p["base_id"] = "base_hq"
		p["hp"] = 10
		p["max_hp"] = 10
		p["xp_accum"] = 0.0
		p["assignment"] = "duty"
		p["knocked_out_for_run"] = false
		p["assigned_fighter_id"] = ""
		p["sortie_charges"] = {}
		p["interception_cooldowns"] = {}
		pilots.append(p)

	# Starter craft stationed at base_hq (3 Sky-Dart Mk.I interceptors by default)
	var hq_pos: Vector2 = CONTINENT_CENTERS["europe"] as Vector2
	for f_idx: int in range(1, 4):
		var f_dict: Dictionary = create_fighter_from_hull("sky_dart_mk1", "base_hq", "fighter_%d" % f_idx, game_data, hq_pos)
		f_dict["name"] = "Star Dart %d" % f_idx
		f_dict["name_key"] = "geoscape.craft.fighter_default" if f_idx == 1 else ""
		fighters.append(f_dict)

	transports.append({
		"id": "transport_1",
		"name": "Comet Shuttle 1",
		"name_key": "geoscape.craft.transport_default",
		"base_id": "base_hq",
		"status": "ready", # ready | in_flight | returning
		"pos": CONTINENT_CENTERS["europe"] as Vector2,
		"target_pos": CONTINENT_CENTERS["europe"] as Vector2,
		"speed": 0.055,
		"target_site_id": "",
		"squad_ids": [],
	})


## Preserves veteran soldier/pilot progression (XP, attributes, unlocked skills)
## and resets all active run state for a fresh campaign attempt (GDD Section 3 Loop C).
func start_new_run_with_veterans(difficulty: String = "cadet", game_data: Node = null) -> void:
	for s: Dictionary in soldiers:
		sync_unit_to_persistent(s, false)
	for p: Dictionary in pilots:
		sync_unit_to_persistent(p, true)
	init_new_run(difficulty, game_data)


static func create_new_run(profile: Dictionary, difficulty: String = "cadet", game_data: Node = null) -> RunState:
	var rs := RunState.new()
	rs.discovered_endings.clear()
	for e: Variant in profile.get("discovered_endings", []):
		rs.discovered_endings.append(str(e))

	var p_soldiers: Array = profile.get("persistent_soldiers", []) as Array
	if not p_soldiers.is_empty():
		rs.persistent_soldiers.clear()
		for raw_s: Variant in p_soldiers:
			if typeof(raw_s) == TYPE_DICTIONARY:
				var sd: Dictionary = (raw_s as Dictionary).duplicate(true)
				# Strip run-only gear/status; global storage still holds starter gear for equipping in Base Manager
				sd["weapon_id"] = ""
				sd["armor_id"] = ""
				sd.erase("hp")
				sd.erase("max_hp")
				sd.erase("knocked_out_for_run")
				sd.erase("mission_charges")
				rs.persistent_soldiers.append(sd)

	var p_pilots: Array = profile.get("persistent_pilots", []) as Array
	if not p_pilots.is_empty():
		rs.persistent_pilots.clear()
		for raw_p: Variant in p_pilots:
			if typeof(raw_p) == TYPE_DICTIONARY:
				var pd: Dictionary = (raw_p as Dictionary).duplicate(true)
				_hydrate_pilot_skills(pd)
				pd.erase("knocked_out_for_run")
				pd.erase("assigned_fighter_id")
				pd.erase("sortie_charges")
				pd.erase("interception_cooldowns")
				rs.persistent_pilots.append(pd)

	rs.init_new_run(difficulty, game_data)
	return rs


func to_save_dict() -> Dictionary:
	return {
		"difficulty_tier": difficulty_tier,
		"game_hours": game_hours,
		"funding_cycle_interval_hours": funding_cycle_interval_hours,
		"funding_cycle_hours": funding_cycle_hours,
		"next_ufo_spawn_hours": next_ufo_spawn_hours,
		"credits": credits,
		"extra_upkeep": extra_upkeep,
		"resources": resources.duplicate(true),
		"storage": storage.duplicate(true),
		"scientists": scientists,
		"technicians": technicians,
		"obtained_alien_tech_ids": obtained_alien_tech_ids.duplicate(),
		"researched_tech_ids": researched_tech_ids.duplicate(),
		"active_research": active_research.duplicate(true),
		"manufacturing_queue": manufacturing_queue.duplicate(true),
		"active_global_effects": active_global_effects.duplicate(),
		"built_special_craft": built_special_craft.duplicate(),
		"alien_control": alien_control,
		"alien_war_exhaustion": alien_war_exhaustion,
		"diplomatic_trust": diplomatic_trust,
		"revealed_meters": revealed_meters.duplicate(true),
		"run_status": run_status,
		"run_stats": run_stats.duplicate(true),
		"bases": _serialize_entities(bases),
		"soldiers": _serialize_entities(soldiers),
		"pilots": _serialize_entities(pilots),
		"fighters": _serialize_entities(fighters),
		"transports": _serialize_entities(transports),
		"transfers": transfers.duplicate(true),
		"ufos": _serialize_entities(ufos),
		"mission_sites": _serialize_entities(mission_sites),
		"_next_base_num": _next_base_num,
		"_next_fighter_num": _next_fighter_num,
		"_next_transport_num": _next_transport_num,
		"_next_soldier_num": _next_soldier_num,
		"_next_pilot_num": _next_pilot_num,
		"_next_ufo_num": _next_ufo_num,
		"_next_site_num": _next_site_num,
		"_next_order_num": _next_order_num,
		"_next_transfer_num": _next_transfer_num,
	}


static func from_save_dict(data: Dictionary, profile: Dictionary = {}, _game_data: Node = null) -> RunState:
	var rs := RunState.new()
	rs.discovered_endings.clear()
	for e: Variant in profile.get("discovered_endings", []):
		rs.discovered_endings.append(str(e))
	var p_soldiers: Array = profile.get("persistent_soldiers", []) as Array
	if not p_soldiers.is_empty():
		rs.persistent_soldiers.clear()
		for raw_s: Variant in p_soldiers:
			if typeof(raw_s) == TYPE_DICTIONARY:
				rs.persistent_soldiers.append((raw_s as Dictionary).duplicate(true))
	var p_pilots: Array = profile.get("persistent_pilots", []) as Array
	if not p_pilots.is_empty():
		rs.persistent_pilots.clear()
		for raw_p: Variant in p_pilots:
			if typeof(raw_p) == TYPE_DICTIONARY:
				rs.persistent_pilots.append((raw_p as Dictionary).duplicate(true))

	rs.difficulty_tier = str(data.get("difficulty_tier", "cadet"))
	rs.game_hours = float(data.get("game_hours", 0.0))
	rs.funding_cycle_interval_hours = float(data.get("funding_cycle_interval_hours", 168.0))
	rs.funding_cycle_hours = float(data.get("funding_cycle_hours", 0.0))
	rs.next_ufo_spawn_hours = float(data.get("next_ufo_spawn_hours", 14.0))

	rs.credits = int(data.get("credits", 600))
	rs.extra_upkeep = int(data.get("extra_upkeep", 0))
	rs.resources = _int_dict(data.get("resources", {}) as Dictionary)
	rs.storage = _int_dict(data.get("storage", {}) as Dictionary)
	rs.scientists = int(data.get("scientists", 5))
	rs.technicians = int(data.get("technicians", 5))

	rs.obtained_alien_tech_ids = _str_array(data.get("obtained_alien_tech_ids", []) as Array)
	rs.researched_tech_ids = _str_array(data.get("researched_tech_ids", []) as Array)
	rs.active_global_effects = _str_array(data.get("active_global_effects", []) as Array)
	rs.built_special_craft = _str_array(data.get("built_special_craft", []) as Array)

	rs.active_research.clear()
	var raw_res: Dictionary = data.get("active_research", {}) as Dictionary
	for tk: Variant in raw_res:
		var entry: Dictionary = raw_res[tk] as Dictionary
		rs.active_research[str(tk)] = {
			"scientists": int(entry.get("scientists", 0)),
			"hours_spent": float(entry.get("hours_spent", 0.0)),
		}

	rs.manufacturing_queue.clear()
	for raw_ord: Variant in data.get("manufacturing_queue", []):
		if typeof(raw_ord) == TYPE_DICTIONARY:
			var od: Dictionary = (raw_ord as Dictionary).duplicate(true)
			od["remaining_qty"] = int(od.get("remaining_qty", 0))
			od["total_qty"] = int(od.get("total_qty", 0))
			od["technicians"] = int(od.get("technicians", 0))
			od["progress_hours"] = float(od.get("progress_hours", 0.0))
			od["work_hours"] = float(od.get("work_hours", 1.0))
			rs.manufacturing_queue.append(od)

	rs.alien_control = int(data.get("alien_control", 0))
	rs.alien_war_exhaustion = int(data.get("alien_war_exhaustion", 0))
	rs.diplomatic_trust = int(data.get("diplomatic_trust", 0))
	var raw_rev: Dictionary = data.get("revealed_meters", {}) as Dictionary
	rs.revealed_meters = {
		"alien_exhaustion": bool(raw_rev.get("alien_exhaustion", false)),
		"diplomatic_trust": bool(raw_rev.get("diplomatic_trust", false)),
	}
	rs.run_status = str(data.get("run_status", "active"))
	var base_stats: Dictionary = _default_run_stats()
	var raw_stats: Dictionary = data.get("run_stats", {}) as Dictionary
	for sk: Variant in raw_stats:
		base_stats[str(sk)] = int(raw_stats[sk])
	rs.run_stats = base_stats

	rs.bases = _deserialize_entities(data.get("bases", []) as Array)
	rs.soldiers = _deserialize_soldiers(data.get("soldiers", []) as Array)
	rs.pilots = _deserialize_pilots(data.get("pilots", []) as Array)
	rs.fighters = _deserialize_fighters(data.get("fighters", []) as Array, _game_data)
	rs.transports = _deserialize_entities(data.get("transports", []) as Array)
	rs.transfers.clear()
	for raw_xf: Variant in data.get("transfers", []):
		if typeof(raw_xf) == TYPE_DICTIONARY:
			var xd: Dictionary = (raw_xf as Dictionary).duplicate(true)
			xd["hours_remaining"] = float(xd.get("hours_remaining", 0.0))
			xd["total_hours"] = float(xd.get("total_hours", xd["hours_remaining"]))
			rs.transfers.append(xd)
	rs.ufos = _deserialize_ufos(data.get("ufos", []) as Array)
	rs.mission_sites = _deserialize_sites(data.get("mission_sites", []) as Array)

	rs._next_base_num = int(data.get("_next_base_num", 2))
	rs._next_fighter_num = int(data.get("_next_fighter_num", 2))
	rs._next_transport_num = int(data.get("_next_transport_num", 2))
	rs._next_soldier_num = int(data.get("_next_soldier_num", rs.soldiers.size() + 1))
	rs._next_pilot_num = int(data.get("_next_pilot_num", rs.pilots.size() + 1))
	rs._next_ufo_num = int(data.get("_next_ufo_num", 1))
	rs._next_site_num = int(data.get("_next_site_num", 1))
	rs._next_order_num = int(data.get("_next_order_num", 1))
	rs._next_transfer_num = int(data.get("_next_transfer_num", 1))
	rs._reconcile_pilot_fighter_links()
	return rs


func _reconcile_pilot_fighter_links() -> void:
	var pilot_to_fighter: Dictionary = {}
	for f: Dictionary in fighters:
		var fid: String = str(f.get("id", ""))
		if str(f.get("status", "ready")) == "destroyed" or int(f.get("hp", 0)) <= 0:
			f["pilot_id"] = ""
			continue
		var pid: String = str(f.get("pilot_id", ""))
		if pid.is_empty():
			continue
		var p: Dictionary = get_pilot(pid)
		if p.is_empty() or bool(p.get("knocked_out_for_run", false)):
			f["pilot_id"] = ""
			continue
		if pilot_to_fighter.has(pid):
			# Duplicate claim on the same pilot: keep the first fighter
			f["pilot_id"] = ""
		else:
			pilot_to_fighter[pid] = fid

	for p: Dictionary in pilots:
		var pid: String = str(p.get("id", ""))
		if bool(p.get("knocked_out_for_run", false)):
			p["assigned_fighter_id"] = ""
			continue
		if pilot_to_fighter.has(pid):
			p["assigned_fighter_id"] = str(pilot_to_fighter[pid])
			continue
		var cur_fid: String = str(p.get("assigned_fighter_id", ""))
		if cur_fid.is_empty():
			continue
		var f: Dictionary = get_fighter(cur_fid)
		if not f.is_empty() and str(f.get("status", "ready")) != "destroyed" and int(f.get("hp", 0)) > 0 and str(f.get("pilot_id", "")).is_empty():
			f["pilot_id"] = pid
		else:
			p["assigned_fighter_id"] = ""


static func _default_run_stats() -> Dictionary:
	return {
		"missions_won": 0,
		"missions_retreated": 0,
		"missions_ko": 0,
		"ufos_crashed": 0,
		"ufos_destroyed": 0,
		"techs_researched": 0,
		"alien_techs_collected": 0,
		"peak_alien_control": 0,
	}


static func _serialize_entities(list: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for item: Dictionary in list:
		var copy: Dictionary = item.duplicate(true)
		for vec_key: String in ["pos", "target_pos"]:
			if copy.has(vec_key) and copy[vec_key] is Vector2:
				var v: Vector2 = copy[vec_key] as Vector2
				copy[vec_key] = {"x": v.x, "y": v.y}
		out.append(copy)
	return out


static func _deserialize_entities(raw_list: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw: Variant in raw_list:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var copy: Dictionary = (raw as Dictionary).duplicate(true)
		for vec_key: String in ["pos", "target_pos"]:
			if copy.has(vec_key):
				if typeof(copy[vec_key]) == TYPE_DICTIONARY:
					var vd: Dictionary = copy[vec_key] as Dictionary
					copy[vec_key] = Vector2(float(vd.get("x", 0.0)), float(vd.get("y", 0.0)))
				elif typeof(copy[vec_key]) == TYPE_ARRAY and (copy[vec_key] as Array).size() >= 2:
					var va: Array = copy[vec_key] as Array
					copy[vec_key] = Vector2(float(va[0]), float(va[1]))
		out.append(copy)
	return out


static func _deserialize_soldiers(raw_list: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = _deserialize_entities(raw_list)
	for s: Dictionary in out:
		s["hp"] = int(s.get("hp", 10))
		s["max_hp"] = int(s.get("max_hp", 10))
		s["xp"] = int(s.get("xp", 0))
		s["attributes"] = _int_dict(s.get("attributes", {}) as Dictionary)
		s["mission_charges"] = _int_dict(s.get("mission_charges", {}) as Dictionary)
		if not s.has("equipped_passives"):
			s["equipped_passives"] = []
		else:
			s["equipped_passives"] = _str_array(s.get("equipped_passives", []) as Array)
	return out


static func _deserialize_pilots(raw_list: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = _deserialize_entities(raw_list)
	for p: Dictionary in out:
		p["hp"] = int(p.get("hp", 10))
		p["max_hp"] = int(p.get("max_hp", 10))
		p["xp"] = int(p.get("xp", 0))
		p["attributes"] = _int_dict(p.get("attributes", {}) as Dictionary)
		_hydrate_pilot_skills(p)
		p["sortie_charges"] = _int_dict(p.get("sortie_charges", {}) as Dictionary)
		p["interception_cooldowns"] = _int_dict(p.get("interception_cooldowns", {}) as Dictionary)
	return out


const LEGACY_PILOT_SKILL_MAP: Dictionary = {
	"overcharge_laser": "pilot_laser_burst",
	"barrel_roll_strike": "pilot_evasive_pass",
	"emp_lock": "pilot_sensor_lock",
}


static func _hydrate_pilot_skills(p: Dictionary) -> void:
	var unlocked: Array[String] = []
	for raw_sk: Variant in p.get("unlocked_skills", []):
		var sid: String = str(raw_sk)
		var mapped: String = str(LEGACY_PILOT_SKILL_MAP.get(sid, sid))
		if not unlocked.has(mapped):
			unlocked.append(mapped)
	for def_sk: String in ["pilot_laser_burst", "pilot_evasive_pass", "pilot_sensor_lock"]:
		if not unlocked.has(def_sk):
			unlocked.append(def_sk)
	p["unlocked_skills"] = unlocked

	if not p.has("equipped_skills") or (p["equipped_skills"] as Array).is_empty():
		p["equipped_skills"] = ["pilot_laser_burst", "pilot_evasive_pass", "pilot_sensor_lock"]
	else:
		var eq: Array[String] = []
		for raw_eq: Variant in p.get("equipped_skills", []):
			var esid: String = str(raw_eq)
			var emapped: String = str(LEGACY_PILOT_SKILL_MAP.get(esid, esid))
			if not eq.has(emapped):
				eq.append(emapped)
		p["equipped_skills"] = eq

	if not p.has("equipped_passives"):
		p["equipped_passives"] = []
	else:
		p["equipped_passives"] = _str_array(p.get("equipped_passives", []) as Array)


static func _deserialize_fighters(raw_list: Array, game_data: Node = null) -> Array[Dictionary]:
	var out: Array[Dictionary] = _deserialize_entities(raw_list)
	for f: Dictionary in out:
		f["hp"] = int(f.get("hp", 10))
		f["max_hp"] = int(f.get("max_hp", 10))
		var hid: String = str(f.get("hull_id", ""))
		if hid.is_empty():
			hid = "sky_dart_mk1"
		f["hull_id"] = hid
		var hull: Dictionary = game_data.call("get_interceptor_hull", hid) as Dictionary if (game_data != null and game_data.has_method("get_interceptor_hull")) else {}
		if not f.has("upgrade_slots"):
			f["upgrade_slots"] = maxi(1, int(hull.get("upgrade_slots", 1)))
		if not f.has("speed"):
			f["speed"] = BASE_FIGHTER_SPEED * float(hull.get("speed_multiplier", 1.0))
		var upgs: Array[String] = []
		if f.has("upgrades") and typeof(f["upgrades"]) == TYPE_ARRAY:
			for ru: Variant in f["upgrades"]:
				var us: String = str(ru)
				if not us.is_empty() and not upgs.has(us):
					upgs.append(us)
		if f.has("upgrade_id"):
			var leg_u: String = str(f.get("upgrade_id", ""))
			if not leg_u.is_empty() and not upgs.has(leg_u):
				upgs.append(leg_u)
			f.erase("upgrade_id")
		f["upgrades"] = upgs
		f["repair_accum"] = float(f.get("repair_accum", 0.0))
	return out


static func _deserialize_ufos(raw_list: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = _deserialize_entities(raw_list)
	for u: Dictionary in out:
		u["tier"] = int(u.get("tier", 1))
		if str(u.get("ufo_class_id", "")).is_empty():
			u["ufo_class_id"] = "ufo_scout"
		if int(u.get("grid_size", 0)) < 5:
			u["grid_size"] = 5
		if int(u.get("max_challenge_tier", 0)) < 1:
			u["max_challenge_tier"] = clampi(int(u.get("tier", 1)), 1, 3)
	return out


static func _deserialize_sites(raw_list: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = _deserialize_entities(raw_list)
	for st: Dictionary in out:
		st["max_tier"] = int(st.get("max_tier", 2))
		st["expire_penalty"] = int(st.get("expire_penalty", 4))
	return out


static func _int_dict(raw: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k: Variant in raw:
		out[str(k)] = int(raw[k])
	return out


static func _str_array(raw: Array) -> Array[String]:
	var out: Array[String] = []
	for item: Variant in raw:
		out.append(str(item))
	return out


func sync_unit_to_persistent(unit_dict: Dictionary, is_pilot: bool) -> void:
	var uid: String = str(unit_dict.get("id", ""))
	if uid.is_empty():
		return
	var target_list: Array[Dictionary] = persistent_pilots if is_pilot else persistent_soldiers
	var found_idx: int = -1
	for i: int in range(target_list.size()):
		if str(target_list[i].get("id", "")) == uid:
			found_idx = i
			break

	if found_idx == -1:
		var saved: Dictionary = unit_dict.duplicate(true)
		saved.erase("knocked_out_for_run")
		saved.erase("heal_accum")
		saved.erase("mission_charges")
		saved.erase("assigned_fighter_id")
		target_list.append(saved)
		return

	var dest: Dictionary = target_list[found_idx]
	dest["xp"] = maxi(int(dest.get("xp", 0)), int(unit_dict.get("xp", 0)))

	var src_attrs: Dictionary = unit_dict.get("attributes", {}) as Dictionary
	var dst_attrs: Dictionary = dest.get("attributes", {}) as Dictionary
	for k: Variant in src_attrs:
		var key_str: String = str(k)
		dst_attrs[key_str] = maxi(int(dst_attrs.get(key_str, 1)), int(src_attrs[k]))
	dest["attributes"] = dst_attrs

	var dst_skills: Array = dest.get("unlocked_skills", []) as Array
	for sk: Variant in unit_dict.get("unlocked_skills", []):
		var sid: String = str(sk)
		if not dst_skills.has(sid):
			dst_skills.append(sid)
	dest["unlocked_skills"] = dst_skills

	if unit_dict.has("equipped_skills"):
		dest["equipped_skills"] = (unit_dict["equipped_skills"] as Array).duplicate()
	if unit_dict.has("equipped_passives"):
		dest["equipped_passives"] = (unit_dict["equipped_passives"] as Array).duplicate()
	if unit_dict.has("weapon_id"):
		dest["weapon_id"] = str(unit_dict["weapon_id"])
	if unit_dict.has("armor_id"):
		dest["armor_id"] = str(unit_dict["armor_id"])


# ------------------------------------------------------------------------------
# Lookup Helpers (return direct mutable Dictionary references)
# ------------------------------------------------------------------------------

func get_base(base_id: String) -> Dictionary:
	for b: Dictionary in bases:
		if str(b.get("id", "")) == base_id:
			return b
	return {}


func get_soldier(soldier_id: String) -> Dictionary:
	for s: Dictionary in soldiers:
		if str(s.get("id", "")) == soldier_id:
			return s
	return {}


func get_pilot(pilot_id: String) -> Dictionary:
	for p: Dictionary in pilots:
		if str(p.get("id", "")) == pilot_id:
			return p
	return {}


func get_fighter(fighter_id: String) -> Dictionary:
	for f: Dictionary in fighters:
		if str(f.get("id", "")) == fighter_id:
			return f
	return {}


func get_transport(transport_id: String) -> Dictionary:
	for t: Dictionary in transports:
		if str(t.get("id", "")) == transport_id:
			return t
	return {}


func get_ufo(ufo_id: String) -> Dictionary:
	for u: Dictionary in ufos:
		if str(u.get("id", "")) == ufo_id:
			return u
	return {}


func get_mission_site(site_id: String) -> Dictionary:
	for s: Dictionary in mission_sites:
		if str(s.get("id", "")) == site_id:
			return s
	return {}


func get_active_soldiers(base_id: String = "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s: Dictionary in soldiers:
		if bool(s.get("knocked_out_for_run", false)) or int(s.get("hp", 0)) <= 0:
			continue
		if bool(s.get("in_transit", false)):
			continue
		if not base_id.is_empty() and str(s.get("base_id", "")) != base_id:
			continue
		out.append(s)
	return out


func get_active_pilots(base_id: String = "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p: Dictionary in pilots:
		if bool(p.get("knocked_out_for_run", false)):
			continue
		if bool(p.get("in_transit", false)):
			continue
		if not base_id.is_empty() and str(p.get("base_id", "")) != base_id:
			continue
		out.append(p)
	return out


func get_operational_fighters() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for f: Dictionary in fighters:
		var st: String = str(f.get("status", "ready"))
		if st != "destroyed" and st != "transferring" and int(f.get("hp", 0)) > 0:
			out.append(f)
	return out


func get_base_radar_range(base: Dictionary) -> float:
	if base.is_empty():
		return 0.0
	var facs: Array = base.get("facilities", []) as Array
	var has_hyper: bool = facs.has("hyper_radar")
	var has_basic: bool = facs.has("radar_array")
	if not has_basic and not has_hyper:
		return 0.0
	var mult: float = 1.45 if has_hyper else 1.0
	if researched_tech_ids.has("emp_countermeasures") or active_global_effects.has("radar_range_plus_25_pct"):
		mult *= 1.25
	return BASE_RADAR_RANGE * mult


func allocate_order_id() -> String:
	var id_str: String = "order_%d" % _next_order_num
	_next_order_num += 1
	return id_str


func allocate_pilot_num() -> int:
	var n: int = _next_pilot_num
	_next_pilot_num += 1
	return n


func allocate_ufo_id() -> String:
	var id_str: String = "ufo_%d" % _next_ufo_num
	_next_ufo_num += 1
	return id_str


func allocate_site_id() -> String:
	var id_str: String = "site_%d" % _next_site_num
	_next_site_num += 1
	return id_str


func allocate_fighter_id() -> String:
	var id_str: String = "fighter_%d" % _next_fighter_num
	_next_fighter_num += 1
	return id_str


func allocate_transport_id() -> String:
	var id_str: String = "transport_%d" % _next_transport_num
	_next_transport_num += 1
	return id_str


func allocate_transfer_id() -> String:
	var id_str: String = "xfer_%d" % _next_transfer_num
	_next_transfer_num += 1
	return id_str


func add_transport(base_id: String = "base_hq") -> Dictionary:
	var base: Dictionary = get_base(base_id)
	var b_pos: Vector2 = base.get("pos", CONTINENT_CENTERS["europe"] as Vector2) as Vector2
	var idx: int = _next_transport_num
	var tid: String = allocate_transport_id()
	var tr: Dictionary = {
		"id": tid,
		"name": "Comet Shuttle %d" % idx,
		"name_key": "",
		"base_id": base_id,
		"status": "ready",
		"pos": b_pos,
		"target_pos": b_pos,
		"speed": 0.055,
		"target_site_id": "",
		"squad_ids": [],
	}
	transports.append(tr)
	return tr


func get_exhaustion_target(game_data: Node = null) -> int:
	if game_data != null and game_data.has_method("get_balance_value"):
		return maxi(1, int(game_data.call("get_balance_value", "victory_meters.alien_war_exhaustion_target", DEFAULT_EXHAUSTION_TARGET)))
	return DEFAULT_EXHAUSTION_TARGET


func get_diplomatic_trust_target(game_data: Node = null) -> int:
	if game_data != null and game_data.has_method("get_balance_value"):
		return maxi(1, int(game_data.call("get_balance_value", "victory_meters.diplomatic_trust_target", DEFAULT_TRUST_TARGET)))
	return DEFAULT_TRUST_TARGET


func get_exhaustion_pct(game_data: Node = null) -> int:
	var tgt: int = get_exhaustion_target(game_data)
	return clampi(roundi((float(alien_war_exhaustion) / float(tgt)) * 100.0), 0, 100)


func get_diplomatic_trust_pct(game_data: Node = null) -> int:
	var tgt: int = get_diplomatic_trust_target(game_data)
	return clampi(roundi((float(diplomatic_trust) / float(tgt)) * 100.0), 0, 100)


static func create_fighter_from_hull(
	hull_id: String,
	base_id: String,
	fighter_id: String,
	game_data: Node = null,
	start_pos: Vector2 = Vector2(0.51, 0.27)
) -> Dictionary:
	var resolved_hid: String = hull_id if not hull_id.is_empty() else "sky_dart_mk1"
	var hull: Dictionary = {}
	if game_data != null and game_data.has_method("get_interceptor_hull"):
		hull = game_data.call("get_interceptor_hull", resolved_hid) as Dictionary
	var max_hp: int = maxi(1, int(hull.get("max_hp", 10)))
	var spd: float = BASE_FIGHTER_SPEED * float(hull.get("speed_multiplier", 1.0))
	var slots: int = maxi(1, int(hull.get("upgrade_slots", 1)))
	var hull_name: String = str(hull.get("name", resolved_hid))
	return {
		"id": fighter_id,
		"hull_id": resolved_hid,
		"name": hull_name,
		"name_key": "",
		"base_id": base_id,
		"hp": max_hp,
		"max_hp": max_hp,
		"upgrade_slots": slots,
		"repair_accum": 0.0,
		"upgrades": [],
		"status": "ready", # ready | intercepting | engaged | returning | destroyed
		"pos": start_pos,
		"target_pos": start_pos,
		"speed": spd,
		"pilot_id": "",
		"target_ufo_id": "",
	}


func add_fighter_from_hull(hull_id: String, base_id: String = "base_hq", game_data: Node = null) -> Dictionary:
	var base: Dictionary = get_base(base_id)
	var b_pos: Vector2 = base.get("pos", CONTINENT_CENTERS["europe"] as Vector2) as Vector2
	var f_id: String = allocate_fighter_id()
	var f: Dictionary = create_fighter_from_hull(hull_id, base_id, f_id, game_data, b_pos)
	fighters.append(f)
	return f


# ------------------------------------------------------------------------------
# Base Construction & Recruitment
# ------------------------------------------------------------------------------

func build_new_base(continent_id: String, pos: Vector2, custom_name: String = "") -> Dictionary:
	if not CONTINENT_IDS.has(continent_id):
		return {"ok": false, "reason_key": "geoscape.error.invalid_continent"}
	if credits < NEW_BASE_CREDITS_COST:
		return {"ok": false, "reason_key": "geoscape.error.not_enough_credits"}
	if int(resources.get("steelite", 0)) < NEW_BASE_STEELITE_COST:
		return {"ok": false, "reason_key": "geoscape.error.not_enough_steelite"}

	credits -= NEW_BASE_CREDITS_COST
	resources["steelite"] = int(resources.get("steelite", 0)) - NEW_BASE_STEELITE_COST

	var base_id: String = "base_%d" % _next_base_num
	var num: int = _next_base_num
	_next_base_num += 1
	var clamped_pos := Vector2(clampf(pos.x, 0.03, 0.97), clampf(pos.y, 0.05, 0.95))

	# Newly built bases start strictly with soldier_quarters and storage ONLY (GDD Section 6.2)
	var new_base: Dictionary = {
		"id": base_id,
		"name": custom_name if not custom_name.is_empty() else "Outpost %d" % num,
		"name_key": "geoscape.base.outpost_name" if custom_name.is_empty() else "",
		"name_num": num,
		"continent_id": continent_id,
		"pos": clamped_pos,
		"facilities": ["soldier_quarters", "storage"],
		"facility_queue": [],
	}
	bases.append(new_base)
	return {"ok": true, "base": new_base}


func start_facility_construction(base_id: String, facility_id: String) -> Dictionary:
	var base: Dictionary = get_base(base_id)
	if base.is_empty():
		return {"ok": false, "reason_key": "geoscape.error.base_not_found"}
	if not FACILITY_SPECS.has(facility_id):
		return {"ok": false, "reason_key": "geoscape.error.invalid_facility"}

	var facs: Array = base.get("facilities", []) as Array
	if facs.has(facility_id):
		return {"ok": false, "reason_key": "geoscape.error.facility_exists"}

	var queue: Array = base.get("facility_queue", []) as Array
	for item: Variant in queue:
		if str((item as Dictionary).get("facility_id", "")) == facility_id:
			return {"ok": false, "reason_key": "geoscape.error.facility_queued"}

	var spec: Dictionary = FACILITY_SPECS[facility_id] as Dictionary
	var cr_cost: int = int(spec.get("credits", 0))
	var st_cost: int = int(spec.get("steelite", 0))
	var vc_cost: int = int(spec.get("volt_cells", 0))
	var build_hours: float = float(spec.get("hours", 12.0))

	if credits < cr_cost:
		return {"ok": false, "reason_key": "geoscape.error.not_enough_credits"}
	if int(resources.get("steelite", 0)) < st_cost:
		return {"ok": false, "reason_key": "geoscape.error.not_enough_steelite"}
	if int(resources.get("volt_cells", 0)) < vc_cost:
		return {"ok": false, "reason_key": "geoscape.error.not_enough_volt_cells"}

	credits -= cr_cost
	resources["steelite"] = int(resources.get("steelite", 0)) - st_cost
	resources["volt_cells"] = int(resources.get("volt_cells", 0)) - vc_cost

	queue.append({
		"facility_id": facility_id,
		"hours_remaining": build_hours,
		"total_hours": build_hours,
	})
	base["facility_queue"] = queue
	return {"ok": true, "facility_id": facility_id, "hours": build_hours}


func recruit_rookie_soldier(base_id: String = "base_hq") -> Dictionary:
	var base: Dictionary = get_base(base_id)
	if base.is_empty():
		return {"ok": false, "reason_key": "geoscape.error.base_not_found"}
	if credits < RECRUIT_SOLDIER_COST:
		return {"ok": false, "reason_key": "geoscape.error.not_enough_credits"}

	credits -= RECRUIT_SOLDIER_COST
	var num: int = _next_soldier_num
	_next_soldier_num += 1
	var sid: String = "rookie_%d" % num
	var rookie: Dictionary = {
		"id": sid,
		"name": "Cadet %d" % num,
		"gender": "m" if num % 2 == 0 else "f",
		"role": "assault",
		"role_key": "",
		"base_id": base_id,
		"xp": 0,
		"hp": 10,
		"max_hp": 10,
		"heal_accum": 0.0,
		"knocked_out_for_run": false,
		"attributes": {
			"brawn": 7,
			"aim": 7,
			"reflex": 7,
			"tech": 6,
			"tactics": 6,
			"charm": 6,
		},
		"unlocked_skills": ["power_breach", "pinpoint_shot", "quick_hack", "friendly_wave"],
		"equipped_skills": ["power_breach", "pinpoint_shot", "quick_hack", "friendly_wave"],
		"weapon_id": "",
		"armor_id": "",
		"mission_charges": {},
	}
	soldiers.append(rookie)
	sync_unit_to_persistent(rookie, false)
	return {"ok": true, "soldier": rookie}


func prepare_mission_squad(soldier_ids: Array, game_data: Node = null) -> Array[Dictionary]:
	var squad: Array[Dictionary] = []
	for raw_sid: Variant in soldier_ids:
		var sid: String = str(raw_sid)
		var src: Dictionary = get_soldier(sid)
		if src.is_empty():
			continue
		if bool(src.get("knocked_out_for_run", false)) or int(src.get("hp", 0)) <= 0:
			continue
		# Strictly top up missing charges from real global storage (never grant free charges when empty)
		var src_charges: Dictionary = src.get("mission_charges", {}) as Dictionary
		for raw_sk: Variant in src.get("equipped_skills", []):
			var skill_id: String = str(raw_sk)
			if game_data == null or not game_data.has_method("get_skill"):
				continue
			var skill_def: Dictionary = game_data.get_skill(skill_id)
			var cons: Variant = skill_def.get("consumable", null)
			if cons != null and typeof(cons) == TYPE_DICTIONARY:
				var cons_dict: Dictionary = cons as Dictionary
				var cid: String = str(cons_dict.get("consumable_id", ""))
				var max_c: int = int(cons_dict.get("max_charges_per_mission", 3))
				var current_c: int = clampi(int(src_charges.get(skill_id, 0)), 0, max_c)
				var need: int = maxi(0, max_c - current_c)
				var avail: int = maxi(0, int(storage.get(cid, 0)))
				var pulled: int = mini(need, avail)
				if pulled > 0:
					storage[cid] = avail - pulled
				src_charges[skill_id] = current_c + pulled
		src["mission_charges"] = src_charges
		var copy: Dictionary = src.duplicate(true)
		squad.append(copy)
	return squad


# ------------------------------------------------------------------------------
# Continent Hit Testing (Static)
# ------------------------------------------------------------------------------

static func find_continent_at(norm_pos: Vector2) -> String:
	for cid: String in CONTINENT_IDS:
		var poly_arr: Array = CONTINENT_POLYGONS[cid] as Array
		var packed := PackedVector2Array()
		for pt: Variant in poly_arr:
			packed.append(pt as Vector2)
		if Geometry2D.is_point_in_polygon(norm_pos, packed):
			return cid
	# Coastline forgiveness fallback
	var best_id: String = ""
	var best_dist: float = 0.08
	for cid: String in CONTINENT_IDS:
		var center: Vector2 = CONTINENT_CENTERS[cid] as Vector2
		var d: float = norm_pos.distance_to(center)
		if d < best_dist:
			best_dist = d
			best_id = cid
	return best_id


# ------------------------------------------------------------------------------
# Internal Starter Roster Setup
# ------------------------------------------------------------------------------

func _ensure_default_persistent_roster() -> void:
	if persistent_soldiers.is_empty():
		persistent_soldiers = [
			{
				"id": "rex",
				"name": "Rex",
				"gender": "m",
				"role": "assault",
				"role_key": "",
				"xp": 0,
				"attributes": {
					"brawn": 10,
					"aim": 6,
					"reflex": 9,
					"tech": 4,
					"tactics": 5,
					"charm": 4,
				},
				"unlocked_skills": ["power_breach", "blitz_rush", "plasma_grenade", "acrobatic_vault"],
				"equipped_skills": ["power_breach", "blitz_rush", "plasma_grenade", "acrobatic_vault"],
				"equipped_passives": [],
				"weapon_id": "volt_carbine",
				"armor_id": "xeno_vest",
			},
			{
				"id": "nova",
				"name": "Nova",
				"gender": "f",
				"role": "sniper",
				"role_key": "",
				"xp": 0,
				"attributes": {
					"brawn": 5,
					"aim": 10,
					"reflex": 9,
					"tech": 5,
					"tactics": 6,
					"charm": 4,
				},
				"unlocked_skills": ["pinpoint_shot", "acrobatic_vault", "snap_ambush", "flash_dash"],
				"equipped_skills": ["pinpoint_shot", "acrobatic_vault", "snap_ambush", "flash_dash"],
				"equipped_passives": [],
				"weapon_id": "volt_carbine",
				"armor_id": "",
			},
			{
				"id": "pip",
				"name": "Pip",
				"gender": "m",
				"role": "tech",
				"role_key": "term.role.tech_envoy",
				"xp": 0,
				"attributes": {
					"brawn": 4,
					"aim": 5,
					"reflex": 6,
					"tech": 10,
					"tactics": 9,
					"charm": 9,
				},
				"unlocked_skills": ["quick_hack", "tactical_scan", "friendly_wave", "emp_charge"],
				"equipped_skills": ["quick_hack", "tactical_scan", "friendly_wave", "emp_charge"],
				"equipped_passives": [],
				"weapon_id": "",
				"armor_id": "",
			},
		]

	if persistent_pilots.is_empty():
		persistent_pilots = [
			{
				"id": "vega",
				"name": "Vega",
				"gender": "f",
				"xp": 0,
				"attributes": {
					"gunnery": 10,
					"evasion": 9,
					"systems": 7,
				},
				"unlocked_skills": ["pilot_laser_burst", "pilot_evasive_pass", "pilot_sensor_lock"],
				"equipped_skills": ["pilot_laser_burst", "pilot_evasive_pass", "pilot_sensor_lock"],
				"equipped_passives": [],
			},
			{
				"id": "buzz",
				"name": "Buzz",
				"gender": "m",
				"xp": 0,
				"attributes": {
					"gunnery": 7,
					"evasion": 10,
					"systems": 10,
				},
				"unlocked_skills": ["pilot_laser_burst", "pilot_evasive_pass", "pilot_sensor_lock"],
				"equipped_skills": ["pilot_laser_burst", "pilot_evasive_pass", "pilot_sensor_lock"],
				"equipped_passives": [],
			},
			{
				"id": "kora",
				"name": "Kora",
				"gender": "f",
				"xp": 0,
				"attributes": {
					"gunnery": 9,
					"evasion": 8,
					"systems": 9,
				},
				"unlocked_skills": ["pilot_laser_burst", "pilot_evasive_pass", "pilot_sensor_lock"],
				"equipped_skills": ["pilot_laser_burst", "pilot_evasive_pass", "pilot_sensor_lock"],
				"equipped_passives": [],
			},
		]


func _compute_soldier_max_hp(soldier: Dictionary, game_data: Node) -> int:
	var sid: String = str(soldier.get("id", ""))
	var base_hp: int = 10
	if sid == "rex":
		base_hp = 10
	var armor_id: String = str(soldier.get("armor_id", ""))
	if not armor_id.is_empty():
		if game_data != null and game_data.has_method("get_manufacturable"):
			var armor: Dictionary = game_data.get_manufacturable(armor_id)
			var stats: Dictionary = armor.get("stats", {}) as Dictionary
			base_hp += int(stats.get("max_hp_bonus", 0))
		elif armor_id == "xeno_vest":
			base_hp += 4
	return base_hp


func _get_initial_ufo_delay() -> float:
	match difficulty_tier:
		"cadet":
			return 14.0
		"commander":
			return 11.0
		"hero":
			return 9.0
		"legend":
			return 7.0
		_:
			return 14.0
