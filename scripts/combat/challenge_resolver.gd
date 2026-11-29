# res://scripts/combat/challenge_resolver.gd
# Pure logic probability evaluator & attempt resolver for Project Star Squad (GDD v1.1).
# Keeps math deterministic, UI-transparent, and easy to unit-test with seeded RNG.
class_name ChallengeResolver
extends RefCounted

const MIN_CHANCE: int = 10
const MAX_CHANCE: int = 98
const BASE_CHANCE: float = 40.0
const ATTR_MULTIPLIER: float = 3.0
const OFF_APPROACH_PENALTY: int = 20

## Difficulty tier modifiers from GDD Section 8.
const DIFFICULTY_MODIFIERS: Dictionary = {
	"cadet": 0,
	"commander": 10,
	"hero": 20,
	"legend": 30,
}

var _data: Node
var _rng: RandomNumberGenerator


func _init(game_data: Node = null, rng: RandomNumberGenerator = null) -> void:
	_data = game_data
	if rng != null:
		_rng = rng
	else:
		_rng = RandomNumberGenerator.new()
		_rng.randomize()


## Evaluates every equipped skill of a soldier against a tile challenge.
## Expected soldier dictionary shape:
## {
##   "id": String,
##   "hp": int,
##   "attributes": { "brawn": int, "aim": int, "reflex": int, "tech": int, "tactics": int, "charm": int },
##   "equipped_skills": Array[String],      # up to 4 skill IDs
##   "weapon_id": String,                   # optional manufacturable ID
##   "armor_id": String,                    # optional manufacturable ID
##   "mission_charges": Dictionary,         # skill_id -> remaining charges (0..3)
## }
func evaluate_soldier_skills(
	soldier: Dictionary,
	challenge: Dictionary,
	tile_failed_attempts: int = 0,
	difficulty_tier: String = "cadet"
) -> Array[Dictionary]:
	var previews: Array[Dictionary] = []
	for raw_skill_id: Variant in soldier.get("equipped_skills", []):
		var skill_id: String = str(raw_skill_id)
		var skill: Dictionary = _get_skill(skill_id)
		if skill.is_empty():
			continue
		previews.append(evaluate_skill_for_challenge(
			soldier, skill, challenge, tile_failed_attempts, difficulty_tier
		))
	return previews


## Evaluates a single skill against a challenge by selecting its best matching approach.
## If no approach matches the skill's attributes/tags, returns a clearly flagged "Poor Match" preview.
func evaluate_skill_for_challenge(
	soldier: Dictionary,
	skill: Dictionary,
	challenge: Dictionary,
	tile_failed_attempts: int = 0,
	difficulty_tier: String = "cadet"
) -> Dictionary:
	var skill_id: String = str(skill["id"])
	var usable_info: Dictionary = _check_consumable_availability(soldier, skill)
	var approaches: Array = challenge.get("approaches", [])

	var best_eval: Dictionary = {}
	for raw_approach: Variant in approaches:
		var approach: Dictionary = raw_approach as Dictionary
		if not _skill_matches_approach(skill, approach):
			continue
		var candidate: Dictionary = evaluate_skill_against_approach(
			soldier, skill, challenge, approach, tile_failed_attempts, difficulty_tier, false
		)
		if best_eval.is_empty() or int(candidate["chance"]) > int(best_eval["chance"]):
			best_eval = candidate

	# Off-approach fallback so the player is never soft-locked, but gets clear UI feedback
	if best_eval.is_empty():
		var fallback_approach: Dictionary = approaches[0] if not approaches.is_empty() else {}
		best_eval = evaluate_skill_against_approach(
			soldier, skill, challenge, fallback_approach, tile_failed_attempts, difficulty_tier, true
		)

	best_eval["skill_id"] = skill_id
	best_eval["skill_name"] = str(skill.get("name", skill_id))
	best_eval["can_use"] = bool(usable_info["can_use"])
	best_eval["unavailable_reason"] = str(usable_info["reason"])
	best_eval["charges_remaining"] = int(usable_info["charges_remaining"])
	best_eval["uses_consumable"] = bool(usable_info["uses_consumable"])
	return best_eval


## Exact transparent breakdown for a specific (soldier, skill, challenge, approach) combination.
## Formula (GDD v1.1):
##   Chance = Clamp(10, 98, 40 + (EffectiveAttr * 3) + SkillBonus + GearBonus + GreatMatchBonus + AnalyzedBonus - EffectiveDifficulty)
func evaluate_skill_against_approach(
	soldier: Dictionary,
	skill: Dictionary,
	challenge: Dictionary,
	approach: Dictionary,
	tile_failed_attempts: int = 0,
	difficulty_tier: String = "cadet",
	is_off_approach: bool = false
) -> Dictionary:
	var effective_attr: float = _compute_effective_attribute(soldier, skill)
	var skill_bonus: int = int(skill.get("skill_bonus", 0))
	var gear_bonus: int = _compute_weapon_gear_bonus(soldier, skill)
	var analyzed_bonus: int = _get_retry_analyzed_bonus() if tile_failed_attempts > 0 else 0

	var is_great_match: bool = false
	var great_match_bonus: int = 0
	if not is_off_approach and not approach.is_empty():
		is_great_match = _tags_overlap(
			skill.get("action_tags", []),
			approach.get("great_match_tags", [])
		)
		if is_great_match:
			great_match_bonus = int(approach.get("great_match_bonus", 0))

	var base_diff: int = int(challenge.get("base_difficulty", 20))
	var approach_diff_mod: int = int(approach.get("difficulty_modifier", 0)) if not approach.is_empty() else 0
	var tier_diff_mod: int = int(DIFFICULTY_MODIFIERS.get(difficulty_tier, 0))
	var mismatch_penalty: int = OFF_APPROACH_PENALTY if is_off_approach else 0
	var effective_difficulty: int = base_diff + approach_diff_mod + tier_diff_mod + mismatch_penalty

	var raw_chance: float = (
		BASE_CHANCE
		+ (effective_attr * ATTR_MULTIPLIER)
		+ float(skill_bonus)
		+ float(gear_bonus)
		+ float(great_match_bonus)
		+ float(analyzed_bonus)
		- float(effective_difficulty)
	)
	var final_chance: int = clampi(roundi(raw_chance), MIN_CHANCE, MAX_CHANCE)

	return {
		"approach_id": str(approach.get("id", "")),
		"approach_label": str(approach.get("label", "Improvise")) if not is_off_approach else "Poor Match (Off-Approach)",
		"chance": final_chance,
		"color_band": get_chance_color_band(final_chance),
		"is_great_match": is_great_match,
		"is_bad_match": is_off_approach,
		"breakdown": {
			"base": int(BASE_CHANCE),
			"attribute_value": effective_attr,
			"attribute_bonus": roundi(effective_attr * ATTR_MULTIPLIER),
			"skill_bonus": skill_bonus,
			"gear_bonus": gear_bonus,
			"great_match_bonus": great_match_bonus,
			"analyzed_bonus": analyzed_bonus,
			"effective_difficulty": effective_difficulty,
		},
	}


## Executes a challenge attempt, updates consumable charges & HP on the soldier dictionary,
## and returns a full outcome payload for UI animation and mission state updates.
func resolve_attempt(
	soldier: Dictionary,
	skill: Dictionary,
	challenge: Dictionary,
	tile_failed_attempts: int = 0,
	difficulty_tier: String = "cadet",
	obtained_alien_tech_ids: Array = []
) -> Dictionary:
	var preview: Dictionary = evaluate_skill_for_challenge(
		soldier, skill, challenge, tile_failed_attempts, difficulty_tier
	)
	if not bool(preview.get("can_use", false)):
		return {
			"executed": false,
			"reason": str(preview.get("unavailable_reason", "Skill unavailable")),
		}

	# Spend consumable charge if applicable
	var skill_id: String = str(skill["id"])
	var consumable: Variant = skill.get("consumable", null)
	var spent_charge: bool = false
	if consumable != null and typeof(consumable) == TYPE_DICTIONARY and bool(consumable.get("consume_on_attempt", true)):
		var charges: Dictionary = soldier.get("mission_charges", {})
		charges[skill_id] = maxi(0, int(charges.get(skill_id, 0)) - 1)
		soldier["mission_charges"] = charges
		spent_charge = true

	var roll: int = _rng.randi_range(1, 100)
	var chance: int = int(preview["chance"])
	var success: bool = roll <= chance

	if success:
		return _build_success_outcome(skill, challenge, preview, roll, spent_charge, obtained_alien_tech_ids)
	return _build_failure_outcome(soldier, challenge, preview, roll, spent_charge, tile_failed_attempts)


## Color coding for UI badges (GDD Section 3): Green >= 80%, Yellow 50-79%, Red < 50%.
static func get_chance_color_band(chance: int) -> String:
	if chance >= 80:
		return "green"
	elif chance >= 50:
		return "yellow"
	return "red"


# ------------------------------------------------------------------------------
# Internal Helpers
# ------------------------------------------------------------------------------

func _build_success_outcome(
	skill: Dictionary,
	challenge: Dictionary,
	preview: Dictionary,
	roll: int,
	spent_charge: bool,
	obtained_alien_tech_ids: Array
) -> Dictionary:
	var rewards: Dictionary = challenge.get("rewards", {})
	var approach: Dictionary = _find_approach(challenge, str(preview["approach_id"]))
	var approach_impact: Dictionary = approach.get("victory_path_impact", {}) if not bool(preview["is_bad_match"]) else {}
	var skill_bonus_vp: Dictionary = skill.get("victory_path_bonus", {})

	# Combine approach + skill victory path deltas
	var victory_deltas: Dictionary = {
		"alien_exhaustion": int(approach_impact.get("alien_exhaustion", 0)) + int(skill_bonus_vp.get("alien_exhaustion", 0)),
		"diplomatic_trust": int(approach_impact.get("diplomatic_trust", 0)) + int(skill_bonus_vp.get("diplomatic_trust", 0)),
		"alien_control": int(approach_impact.get("alien_control", 0)),
	}

	# Roll optional binary Alien Tech drop (auto-converting duplicates to Credits)
	var alien_tech_loot: Dictionary = {}
	var drop_pool: Array = rewards.get("alien_tech_drop_pool", [])
	var drop_chance: float = float(rewards.get("alien_tech_drop_chance", 0.0))
	if not drop_pool.is_empty() and _rng.randf() <= drop_chance:
		var picked_id: String = str(drop_pool[_rng.randi_range(0, drop_pool.size() - 1)])
		if _data != null and _data.has_method("resolve_alien_tech_loot"):
			alien_tech_loot = _data.resolve_alien_tech_loot(picked_id, obtained_alien_tech_ids)
		else:
			alien_tech_loot = {"item_id": picked_id, "is_duplicate": obtained_alien_tech_ids.has(picked_id), "credits_awarded": 0}

	var total_credits: int = int(rewards.get("credits", 0)) + int(alien_tech_loot.get("credits_awarded", 0))

	return {
		"executed": true,
		"success": true,
		"tile_cleared": true,
		"roll": roll,
		"chance": int(preview["chance"]),
		"spent_charge": spent_charge,
		"approach_id": str(preview["approach_id"]),
		"xp_gained": int(rewards.get("xp", 0)),
		"credits_gained": total_credits,
		"resources_gained": rewards.get("resources", {}).duplicate(true),
		"alien_tech_loot": alien_tech_loot,
		"victory_path_deltas": victory_deltas,
	}


func _build_failure_outcome(
	soldier: Dictionary,
	challenge: Dictionary,
	preview: Dictionary,
	roll: int,
	spent_charge: bool,
	tile_failed_attempts: int
) -> Dictionary:
	var base_damage: int = int(challenge.get("fail_hp_damage", 2))
	var armor_dr: int = _get_armor_damage_reduction(soldier)
	var final_damage: int = maxi(1, base_damage - armor_dr)

	var new_hp: int = maxi(0, int(soldier.get("hp", 0)) - final_damage)
	soldier["hp"] = new_hp

	return {
		"executed": true,
		"success": false,
		"tile_cleared": false,
		"roll": roll,
		"chance": int(preview["chance"]),
		"spent_charge": spent_charge,
		"damage_taken": final_damage,
		"remaining_hp": new_hp,
		"knocked_out_for_run": new_hp <= 0,
		"new_tile_failed_attempts": tile_failed_attempts + 1,
		"next_attempt_analyzed_bonus": _get_retry_analyzed_bonus(),
	}


func _compute_effective_attribute(soldier: Dictionary, skill: Dictionary) -> float:
	var attrs: Dictionary = soldier.get("attributes", {})
	var primary_key: String = str(skill.get("primary_attribute", "brawn"))
	var primary_val: float = float(attrs.get(primary_key, 1))
	var secondary_var: Variant = skill.get("secondary_attribute", null)
	var mode: String = str(skill.get("scaling_mode", "primary_only"))

	if secondary_var == null or mode == "primary_only":
		return primary_val

	var secondary_val: float = float(attrs.get(str(secondary_var), 1))
	match mode:
		"average_pair":
			return (primary_val + secondary_val) * 0.5
		"highest_of_pair":
			return maxf(primary_val, secondary_val)
		_:
			return primary_val


func _compute_weapon_gear_bonus(soldier: Dictionary, skill: Dictionary) -> int:
	var weapon_id: String = str(soldier.get("weapon_id", ""))
	if weapon_id.is_empty():
		return 0
	var weapon: Dictionary = _get_manufacturable(weapon_id)
	if weapon.is_empty():
		return 0
	var stats: Dictionary = weapon.get("stats", {})
	var applies_to: Array = stats.get("applies_to_tags", [])
	if applies_to.is_empty() or _tags_overlap(skill.get("action_tags", []), applies_to):
		return int(stats.get("gear_bonus", 0))
	return 0


func _get_armor_damage_reduction(soldier: Dictionary) -> int:
	var armor_id: String = str(soldier.get("armor_id", ""))
	if armor_id.is_empty():
		return 0
	var armor: Dictionary = _get_manufacturable(armor_id)
	var stats: Dictionary = armor.get("stats", {})
	return int(stats.get("fail_damage_reduction", 0))


func _check_consumable_availability(soldier: Dictionary, skill: Dictionary) -> Dictionary:
	var consumable: Variant = skill.get("consumable", null)
	if consumable == null or typeof(consumable) != TYPE_DICTIONARY:
		return {"can_use": true, "reason": "", "charges_remaining": -1, "uses_consumable": false}

	var skill_id: String = str(skill["id"])
	var charges: Dictionary = soldier.get("mission_charges", {})
	var remaining: int = int(charges.get(skill_id, 0))
	if remaining <= 0:
		return {
			"can_use": false,
			"reason": "Requires %s (0 charges left)" % str(consumable.get("consumable_id", "consumable")),
			"charges_remaining": 0,
			"uses_consumable": true,
		}
	return {"can_use": true, "reason": "", "charges_remaining": remaining, "uses_consumable": true}


func _skill_matches_approach(skill: Dictionary, approach: Dictionary) -> bool:
	var accepted: Array = approach.get("accepted_attributes", [])
	var primary_attr: String = str(skill.get("primary_attribute", ""))
	var secondary_attr: Variant = skill.get("secondary_attribute", null)
	if accepted.has(primary_attr):
		return true
	if secondary_attr != null and accepted.has(str(secondary_attr)):
		return true
	return _tags_overlap(skill.get("action_tags", []), approach.get("great_match_tags", []))


func _find_approach(challenge: Dictionary, approach_id: String) -> Dictionary:
	for raw_approach: Variant in challenge.get("approaches", []):
		var approach: Dictionary = raw_approach as Dictionary
		if str(approach.get("id", "")) == approach_id:
			return approach
	return {}


func _tags_overlap(tags_a: Array, tags_b: Array) -> bool:
	for tag: Variant in tags_a:
		if tags_b.has(tag):
			return true
	return false


func _get_skill(skill_id: String) -> Dictionary:
	if _data != null and _data.has_method("get_skill"):
		return _data.get_skill(skill_id)
	return {}


func _get_manufacturable(item_id: String) -> Dictionary:
	if _data != null and _data.has_method("get_manufacturable"):
		return _data.get_manufacturable(item_id)
	return {}


func _get_retry_analyzed_bonus() -> int:
	if _data != null and "retry_analyzed_bonus" in _data:
		return int(_data.retry_analyzed_bonus)
	return 10
