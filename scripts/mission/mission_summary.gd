# res://scripts/mission/mission_summary.gd
# Pure telemetry & reward accumulator for the Post-Mission Debrief & Stats Screen (GDD v1.1).
# Decoupled from UI so every tally, tie-breaker, and hidden-meter rule is unit-testable headlessly.
class_name MissionSummary
extends RefCounted

enum Outcome {
	VICTORY,
	RETREAT,
	SQUAD_KO,
}

const RESOURCE_IDS: Array[String] = [
	"steelite",
	"titan_alloy",
	"volt_cells",
	"xeno_shell",
	"star_crystal",
	"plasma_core",
]

var _mission_type: String = "landed_ufo"
var _difficulty_tier: String = "cadet"
var _total_non_start_tiles: int = 24
var _revealed_meters: Dictionary = {
	"alien_exhaustion": false,
	"diplomatic_trust": false,
}

# Mission-wide counters
var _tiles_cleared: int = 0
var _loot_caches_cleared: int = 0
var _total_attempts: int = 0
var _successful_attempts: int = 0
var _failed_attempts: int = 0
var _total_consumables_spent: int = 0

# Economy & loot
var _xp_earned: int = 0
var _base_credits_earned: int = 0
var _duplicate_tech_credits_earned: int = 0
var _total_credits_earned: int = 0
var _resources_earned: Dictionary = {}
var _alien_tech_discoveries: Array[Dictionary] = []

# Geoscape / victory-path deltas
var _alien_control_delta: int = 0
var _alien_exhaustion_delta: int = 0
var _diplomatic_trust_delta: int = 0

# Per-soldier stats in roster order
var _soldier_order: Array[String] = []
var _soldier_stats_by_id: Dictionary = {}


func _init(
	mission_type: String = "landed_ufo",
	difficulty_tier: String = "cadet",
	total_non_start_tiles: int = 24,
	squad: Array[Dictionary] = [],
	revealed_meters: Dictionary = {"alien_exhaustion": false, "diplomatic_trust": false}
) -> void:
	_mission_type = mission_type
	_difficulty_tier = difficulty_tier
	_total_non_start_tiles = maxi(0, total_non_start_tiles)
	set_revealed_meters(revealed_meters)

	for soldier: Dictionary in squad:
		_ensure_soldier_entry(soldier)


func set_revealed_meters(meters: Dictionary) -> void:
	_revealed_meters = {
		"alien_exhaustion": bool(meters.get("alien_exhaustion", false)),
		"diplomatic_trust": bool(meters.get("diplomatic_trust", false)),
	}


## Records one ChallengeResolver.resolve_attempt() result into mission & per-soldier telemetry.
func record_attempt(
	soldier: Dictionary,
	_challenge: Dictionary,
	tile_type: String,
	outcome: Dictionary
) -> void:
	if not bool(outcome.get("executed", false)):
		return

	var sid: String = _ensure_soldier_entry(soldier)
	var s_stat: Dictionary = _soldier_stats_by_id[sid] as Dictionary

	_total_attempts += 1
	s_stat["attempts"] = int(s_stat["attempts"]) + 1
	s_stat["hp"] = int(soldier.get("hp", s_stat["hp"]))
	s_stat["max_hp"] = int(soldier.get("max_hp", s_stat["max_hp"]))
	if soldier.has("mission_charges") and typeof(soldier["mission_charges"]) == TYPE_DICTIONARY:
		s_stat["remaining_charges"] = (soldier["mission_charges"] as Dictionary).duplicate(true)

	if bool(outcome.get("spent_charge", false)):
		_total_consumables_spent += 1
		s_stat["consumables_used"] = int(s_stat["consumables_used"]) + 1

	if bool(outcome.get("success", false)):
		_successful_attempts += 1
		_tiles_cleared += 1
		s_stat["clears"] = int(s_stat["clears"]) + 1

		if tile_type == "loot_cache":
			_loot_caches_cleared += 1

		var xp: int = int(outcome.get("xp_gained", 0))
		_xp_earned += xp
		s_stat["xp_earned"] = int(s_stat["xp_earned"]) + xp

		var alien_tech_loot: Dictionary = outcome.get("alien_tech_loot", {}) as Dictionary
		var dup_credits: int = 0
		if not alien_tech_loot.is_empty():
			var is_dup: bool = bool(alien_tech_loot.get("is_duplicate", false))
			dup_credits = int(alien_tech_loot.get("credits_awarded", 0)) if is_dup else 0
			_alien_tech_discoveries.append({
				"item_id": str(alien_tech_loot.get("item_id", "")),
				"name": str(alien_tech_loot.get("name", "")),
				"is_duplicate": is_dup,
				"credits_awarded": dup_credits,
			})

		var total_cr: int = int(outcome.get("credits_gained", 0))
		var base_cr: int = maxi(0, total_cr - dup_credits)
		_base_credits_earned += base_cr
		_duplicate_tech_credits_earned += dup_credits
		_total_credits_earned += total_cr

		var res_gained: Dictionary = outcome.get("resources_gained", {}) as Dictionary
		for res_id: String in RESOURCE_IDS:
			var amt: int = int(res_gained.get(res_id, 0))
			if amt > 0:
				_resources_earned[res_id] = int(_resources_earned.get(res_id, 0)) + amt

		var vp: Dictionary = outcome.get("victory_path_deltas", {}) as Dictionary
		_alien_control_delta += int(vp.get("alien_control", 0))
		_alien_exhaustion_delta += int(vp.get("alien_exhaustion", 0))
		_diplomatic_trust_delta += int(vp.get("diplomatic_trust", 0))
	else:
		_failed_attempts += 1
		s_stat["fails"] = int(s_stat["fails"]) + 1
		var dmg: int = int(outcome.get("damage_taken", 0))
		s_stat["damage_taken"] = int(s_stat["damage_taken"]) + dmg
		if outcome.has("remaining_hp"):
			s_stat["hp"] = int(outcome["remaining_hp"])


## Produces an immutable summary Dictionary snapshot for the Post-Mission Debrief screen.
func finalize(end_outcome: Outcome, current_squad: Array[Dictionary] = []) -> Dictionary:
	for soldier: Dictionary in current_squad:
		var sid: String = _ensure_soldier_entry(soldier)
		var s_stat: Dictionary = _soldier_stats_by_id[sid] as Dictionary
		s_stat["hp"] = int(soldier.get("hp", s_stat["hp"]))
		s_stat["max_hp"] = int(soldier.get("max_hp", s_stat["max_hp"]))
		if soldier.has("mission_charges") and typeof(soldier["mission_charges"]) == TYPE_DICTIONARY:
			s_stat["remaining_charges"] = (soldier["mission_charges"] as Dictionary).duplicate(true)

	var mission_accuracy: int = 0
	if _total_attempts > 0:
		mission_accuracy = roundi((float(_successful_attempts) * 100.0) / float(_total_attempts))

	var soldier_stats_out: Array[Dictionary] = []
	for sid: String in _soldier_order:
		var raw: Dictionary = _soldier_stats_by_id[sid] as Dictionary
		var hp: int = int(raw["hp"])
		var max_hp: int = maxi(1, int(raw["max_hp"]))
		var attempts: int = int(raw["attempts"])
		var clears: int = int(raw["clears"])
		var rate: int = roundi((float(clears) * 100.0) / float(attempts)) if attempts > 0 else 0

		var status_str: String = "ready"
		if hp <= 0:
			status_str = "knocked_out"
		elif hp < max_hp:
			status_str = "wounded"

		soldier_stats_out.append({
			"id": sid,
			"name": str(raw["name"]),
			"role": str(raw["role"]),
			"role_key": str(raw["role_key"]),
			"gender": str(raw["gender"]),
			"hp": hp,
			"max_hp": max_hp,
			"status": status_str,
			"attempts": attempts,
			"clears": clears,
			"fails": int(raw["fails"]),
			"success_rate_pct": rate,
			"damage_taken": int(raw["damage_taken"]),
			"consumables_used": int(raw["consumables_used"]),
			"xp_earned": int(raw["xp_earned"]),
			"remaining_charges": (raw.get("remaining_charges", {}) as Dictionary).duplicate(true),
		})

	var mvp_id: String = _compute_mvp_soldier_id(soldier_stats_out)

	var non_zero_resources: Dictionary = {}
	for res_id: String in RESOURCE_IDS:
		var qty: int = int(_resources_earned.get(res_id, 0))
		if qty > 0:
			non_zero_resources[res_id] = qty

	var visible_meters: Array[Dictionary] = [
		{"id": "alien_control", "delta": _alien_control_delta},
	]
	if bool(_revealed_meters.get("alien_exhaustion", false)):
		visible_meters.append({"id": "alien_exhaustion", "delta": _alien_exhaustion_delta})
	if bool(_revealed_meters.get("diplomatic_trust", false)):
		visible_meters.append({"id": "diplomatic_trust", "delta": _diplomatic_trust_delta})

	var discoveries_copy: Array[Dictionary] = []
	for item: Dictionary in _alien_tech_discoveries:
		discoveries_copy.append(item.duplicate(true))

	return {
		"outcome": end_outcome,
		"mission_type": _mission_type,
		"difficulty_tier": _difficulty_tier,
		"total_non_start_tiles": _total_non_start_tiles,
		"tiles_cleared": _tiles_cleared,
		"loot_caches_cleared": _loot_caches_cleared,
		"total_attempts": _total_attempts,
		"successful_attempts": _successful_attempts,
		"failed_attempts": _failed_attempts,
		"success_rate_pct": mission_accuracy,
		"total_consumables_spent": _total_consumables_spent,
		"xp_earned": _xp_earned,
		"base_credits_earned": _base_credits_earned,
		"duplicate_tech_credits_earned": _duplicate_tech_credits_earned,
		"total_credits_earned": _total_credits_earned,
		"resources_earned": non_zero_resources,
		"alien_tech_discoveries": discoveries_copy,
		"alien_control_delta": _alien_control_delta,
		"alien_exhaustion_delta": _alien_exhaustion_delta,
		"diplomatic_trust_delta": _diplomatic_trust_delta,
		"revealed_meters": _revealed_meters.duplicate(true),
		"visible_impact_meters": visible_meters,
		"et_completed_goal": end_outcome != Outcome.VICTORY,
		"soldier_stats": soldier_stats_out,
		"mvp_soldier_id": mvp_id,
	}


func _ensure_soldier_entry(soldier: Dictionary) -> String:
	var sid: String = str(soldier.get("id", "unknown"))
	if not _soldier_stats_by_id.has(sid):
		_soldier_order.append(sid)
		_soldier_stats_by_id[sid] = {
			"id": sid,
			"name": str(soldier.get("name", sid.capitalize())),
			"role": str(soldier.get("role", "assault")),
			"role_key": str(soldier.get("role_key", "")),
			"gender": str(soldier.get("gender", "m")),
			"hp": int(soldier.get("hp", 10)),
			"max_hp": int(soldier.get("max_hp", 10)),
			"attempts": 0,
			"clears": 0,
			"fails": 0,
			"damage_taken": 0,
			"consumables_used": 0,
			"xp_earned": 0,
		}
	return sid


func _compute_mvp_soldier_id(soldier_stats: Array[Dictionary]) -> String:
	if _tiles_cleared <= 0 or soldier_stats.is_empty():
		return ""

	var best_id: String = ""
	var best_clears: int = -1
	var best_xp: int = -1
	var best_dmg: int = 999999

	for st: Dictionary in soldier_stats:
		var clears: int = int(st["clears"])
		var xp: int = int(st["xp_earned"])
		var dmg: int = int(st["damage_taken"])
		var is_better: bool = false
		if clears > best_clears:
			is_better = true
		elif clears == best_clears and xp > best_xp:
			is_better = true
		elif clears == best_clears and xp == best_xp and dmg < best_dmg:
			is_better = true
		if is_better:
			best_clears = clears
			best_xp = xp
			best_dmg = dmg
			best_id = str(st["id"])

	return best_id
