# res://scripts/autoload/game_data.gd
# Register as an Autoload singleton named "GameData" in Project Settings -> Autoload.
# Matches Project Star Squad GDD v1.1 and JSON schemas in res://data/schemas/.
extends Node

signal data_loaded(success: bool)

@export var data_dir: String = "res://data"

var is_loaded: bool = false

# Global formula parameters loaded from JSON
var retry_analyzed_bonus: int = 10
var scientist_exponent: float = 0.7
var hourly_linear_factor: float = 0.05

# Indexed lookup dictionaries (id -> Dictionary)
var roles_by_id: Dictionary = {}
var skills_by_id: Dictionary = {}
var challenges_by_id: Dictionary = {}
var challenges_by_tile_type: Dictionary = {}
var alien_tech_by_id: Dictionary = {}
var manufacturables_by_id: Dictionary = {}
var technologies_by_id: Dictionary = {}
var interceptor_hulls_by_id: Dictionary = {}
var ufo_classes_by_id: Dictionary = {}
var pilot_skills_by_id: Dictionary = {}
var balance_config: Dictionary = {}


func _ready() -> void:
	load_all_data()


func load_all_data() -> bool:
	_clear_tables()

	var skills_doc: Dictionary = _load_json_file(data_dir.path_join("skills.json"))
	var challenges_doc: Dictionary = _load_json_file(data_dir.path_join("challenges.json"))
	var tech_doc: Dictionary = _load_json_file(data_dir.path_join("tech_tree.json"))
	var interceptors_doc: Dictionary = _load_json_file(data_dir.path_join("interceptors.json"))
	var balance_doc: Dictionary = _load_json_file(data_dir.path_join("balance.json"))

	if skills_doc.is_empty() or challenges_doc.is_empty() or tech_doc.is_empty() or interceptors_doc.is_empty() or balance_doc.is_empty():
		push_error("GameData: Failed to load one or more required JSON data files from '%s'." % data_dir)
		is_loaded = false
		data_loaded.emit(false)
		return false

	# 1. Index roles & skills
	for role: Dictionary in skills_doc.get("roles", []):
		roles_by_id[str(role["id"])] = role

	for skill: Dictionary in skills_doc.get("skills", []):
		skills_by_id[str(skill["id"])] = skill

	# 2. Index challenges & tile-type buckets
	retry_analyzed_bonus = int(challenges_doc.get("retry_analyzed_bonus", 10))
	for challenge: Dictionary in challenges_doc.get("challenges", []):
		var cid: String = str(challenge["id"])
		var tile_type: String = str(challenge["tile_type"])
		challenges_by_id[cid] = challenge
		if not challenges_by_tile_type.has(tile_type):
			challenges_by_tile_type[tile_type] = []
		challenges_by_tile_type[tile_type].append(challenge)

	# 3. Index tech tree, alien tech, and manufacturables
	var params: Dictionary = tech_doc.get("breakthrough_formula_params", {})
	scientist_exponent = float(params.get("scientist_exponent", 0.7))
	hourly_linear_factor = float(params.get("hourly_linear_factor", 0.05))

	for item: Dictionary in tech_doc.get("alien_tech_items", []):
		alien_tech_by_id[str(item["id"])] = item

	for manuf: Dictionary in tech_doc.get("manufacturables", []):
		manufacturables_by_id[str(manuf["id"])] = manuf

	for tech: Dictionary in tech_doc.get("technologies", []):
		technologies_by_id[str(tech["id"])] = tech

	# 4. Index interceptor hulls, UFO classes, pilot skills, and centralized balance config (GDD v1.3/v1.4)
	for hull: Dictionary in interceptors_doc.get("interceptor_hulls", []):
		interceptor_hulls_by_id[str(hull["id"])] = hull
	for ufo_cls: Dictionary in interceptors_doc.get("ufo_classes", []):
		ufo_classes_by_id[str(ufo_cls["id"])] = ufo_cls
	for psk: Dictionary in interceptors_doc.get("pilot_skills", []):
		pilot_skills_by_id[str(psk["id"])] = psk
	balance_config = balance_doc.duplicate(true)

	var integrity_ok: bool = _run_runtime_integrity_checks()
	is_loaded = integrity_ok
	data_loaded.emit(is_loaded)
	return is_loaded


func _clear_tables() -> void:
	roles_by_id.clear()
	skills_by_id.clear()
	challenges_by_id.clear()
	challenges_by_tile_type.clear()
	alien_tech_by_id.clear()
	manufacturables_by_id.clear()
	technologies_by_id.clear()
	interceptor_hulls_by_id.clear()
	ufo_classes_by_id.clear()
	pilot_skills_by_id.clear()
	balance_config.clear()


func _load_json_file(file_path: String) -> Dictionary:
	if not FileAccess.file_exists(file_path):
		push_error("GameData: Missing file '%s'." % file_path)
		return {}

	var file: FileAccess = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		push_error("GameData: Cannot open '%s' (err %d)." % [file_path, FileAccess.get_open_error()])
		return {}

	var raw_text: String = file.get_as_text()
	var json: JSON = JSON.new()
	var parse_err: Error = json.parse(raw_text)
	if parse_err != OK:
		push_error("GameData: JSON parse error in '%s' at line %d: %s" % [
			file_path, json.get_error_line(), json.get_error_message()
		])
		return {}

	if typeof(json.data) != TYPE_DICTIONARY:
		push_error("GameData: Root of '%s' must be a JSON object." % file_path)
		return {}

	return json.data as Dictionary


func _run_runtime_integrity_checks() -> bool:
	var ok: bool = true

	# Verify every skill consumable references a known manufacturable
	for skill_id: String in skills_by_id:
		var skill: Dictionary = skills_by_id[skill_id]
		var consumable: Variant = skill.get("consumable", null)
		if consumable != null and typeof(consumable) == TYPE_DICTIONARY:
			var cid: String = str(consumable.get("consumable_id", ""))
			if not manufacturables_by_id.has(cid):
				push_error("GameData: Skill '%s' references missing consumable '%s'." % [skill_id, cid])
				ok = false

	# Verify every pilot skill consumable references a known manufacturable
	for ps_id: String in pilot_skills_by_id:
		var psk: Dictionary = pilot_skills_by_id[ps_id]
		var pcons: Variant = psk.get("consumable", null)
		if pcons != null and typeof(pcons) == TYPE_DICTIONARY:
			var pcid: String = str((pcons as Dictionary).get("consumable_id", ""))
			if not manufacturables_by_id.has(pcid):
				push_error("GameData: Pilot skill '%s' references missing ordnance '%s'." % [ps_id, pcid])
				ok = false

	# Verify every challenge alien tech drop references a known alien tech item
	for challenge_id: String in challenges_by_id:
		var challenge: Dictionary = challenges_by_id[challenge_id]
		var rewards: Dictionary = challenge.get("rewards", {})
		for drop_id: Variant in rewards.get("alien_tech_drop_pool", []):
			if not alien_tech_by_id.has(str(drop_id)):
				push_error("GameData: Challenge '%s' drops unknown alien tech '%s'." % [challenge_id, str(drop_id)])
				ok = false

	return ok


# ------------------------------------------------------------------------------
# Lookup Helpers
# ------------------------------------------------------------------------------

func get_role(role_id: String) -> Dictionary:
	return roles_by_id.get(role_id, {})


func get_skill(skill_id: String) -> Dictionary:
	return skills_by_id.get(skill_id, {})


func get_challenge(challenge_id: String) -> Dictionary:
	return challenges_by_id.get(challenge_id, {})


func get_alien_tech(item_id: String) -> Dictionary:
	return alien_tech_by_id.get(item_id, {})


func get_manufacturable(item_id: String) -> Dictionary:
	return manufacturables_by_id.get(item_id, {})


func get_technology(tech_id: String) -> Dictionary:
	return technologies_by_id.get(tech_id, {})


func get_interceptor_hull(hull_id: String) -> Dictionary:
	return interceptor_hulls_by_id.get(hull_id, {})


func get_all_interceptor_hulls() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for hid: String in interceptor_hulls_by_id:
		out.append(interceptor_hulls_by_id[hid] as Dictionary)
	return out


func get_ufo_class(ufo_class_id: String) -> Dictionary:
	return ufo_classes_by_id.get(ufo_class_id, {})


func get_all_ufo_classes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for uid: String in ufo_classes_by_id:
		out.append(ufo_classes_by_id[uid] as Dictionary)
	return out


func get_pilot_skill(skill_id: String) -> Dictionary:
	return pilot_skills_by_id.get(skill_id, {})


func get_all_pilot_skills() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for psid: String in pilot_skills_by_id:
		out.append(pilot_skills_by_id[psid] as Dictionary)
	return out


func get_balance_value(path: String, default_val: Variant = null) -> Variant:
	var parts: PackedStringArray = path.split(".")
	var cursor: Variant = balance_config
	for part: String in parts:
		if typeof(cursor) == TYPE_DICTIONARY and (cursor as Dictionary).has(part):
			cursor = (cursor as Dictionary)[part]
		else:
			return default_val
	return cursor


func get_difficulty_config(difficulty_tier: String) -> Dictionary:
	var diffs: Dictionary = balance_config.get("difficulties", {}) as Dictionary
	if diffs.has(difficulty_tier):
		return diffs[difficulty_tier] as Dictionary
	return diffs.get("cadet", {}) as Dictionary


## Returns all challenges matching a tile type, optionally filtered by mission_type and max tier.
func get_challenges_for_tile(tile_type: String, mission_type: String = "", max_tier: int = 4) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	var bucket: Array = challenges_by_tile_type.get(tile_type, [])
	for raw_item: Variant in bucket:
		var challenge: Dictionary = raw_item as Dictionary
		if int(challenge.get("tier", 1)) > max_tier:
			continue
		if not mission_type.is_empty():
			var allowed_missions: Array = challenge.get("mission_types", [])
			if not allowed_missions.has(mission_type):
				continue
		results.append(challenge)
	return results


# ------------------------------------------------------------------------------
# Geoscape & Economy Helpers (GDD v1.1 Rules)
# ------------------------------------------------------------------------------

## Returns technologies whose prerequisites (researched techs + binary alien tech unlocks) are satisfied.
func get_available_technologies(researched_tech_ids: Array, obtained_alien_tech_ids: Array) -> Array[Dictionary]:
	var available: Array[Dictionary] = []
	for tech_id: String in technologies_by_id:
		if researched_tech_ids.has(tech_id):
			continue
		var tech: Dictionary = technologies_by_id[tech_id]
		if (
			_has_all(researched_tech_ids, tech.get("prerequisite_techs", []))
			and _has_all(obtained_alien_tech_ids, tech.get("prerequisite_alien_tech", []))
		):
			available.append(tech)
	return available


## Hourly research breakthrough chance:
## P_hourly = (Scientists^0.7 * (1 + 0.05 * HoursSpent)) / complexity
func calculate_hourly_breakthrough_chance(tech_id: String, scientists: int, hours_spent: float) -> float:
	if scientists <= 0 or not technologies_by_id.has(tech_id):
		return 0.0
	var complexity: float = maxf(1.0, float(technologies_by_id[tech_id].get("complexity", 50.0)))
	var raw_prob: float = (pow(float(scientists), scientist_exponent) * (1.0 + hourly_linear_factor * maxf(0.0, hours_spent))) / complexity
	return clampf(raw_prob, 0.0, 1.0)


## Friendly UI indicator for breakthrough probability rather than raw decimals (GDD Section 5).
func get_breakthrough_label(hourly_chance: float) -> String:
	if hourly_chance >= 0.25:
		return "Imminent Breakthrough"
	elif hourly_chance >= 0.12:
		return "High"
	elif hourly_chance >= 0.05:
		return "Good"
	return "Low"


## Handles binary Alien Tech unlock vs. automatic duplicate Credit conversion (GDD v1.1 Section 6).
## Returns: { "item_id": String, "name": String, "is_duplicate": bool, "credits_awarded": int }
func resolve_alien_tech_loot(item_id: String, obtained_alien_tech_ids: Array) -> Dictionary:
	var item: Dictionary = get_alien_tech(item_id)
	if item.is_empty():
		push_warning("GameData: Attempted to resolve unknown alien tech loot '%s'." % item_id)
		return {}

	var already_obtained: bool = obtained_alien_tech_ids.has(item_id)
	return {
		"item_id": item_id,
		"name": str(item.get("name", item_id)),
		"is_duplicate": already_obtained,
		"credits_awarded": int(item.get("duplicate_credit_value", 0)) if already_obtained else 0,
	}


func _has_all(owned: Array, required: Array) -> bool:
	for req: Variant in required:
		if not owned.has(req):
			return false
	return true
