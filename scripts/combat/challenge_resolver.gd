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
const CONSUMABLE_CHANCE_BONUS: int = 6
const DEFAULT_PROMINENT_BONUS: int = 15

const TIER_SORT_ORDER: Dictionary = {
	"consumable": 0,
	"advanced": 1,
	"basic": 2,
	"passive": 3,
}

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
	difficulty_tier: String = "cadet",
	squad: Array = [],
	mission_state: Dictionary = {}
) -> Array[Dictionary]:
	var previews: Array[Dictionary] = []
	for raw_skill_id: Variant in soldier.get("equipped_skills", []):
		var skill_id: String = str(raw_skill_id)
		var skill: Dictionary = _get_skill(skill_id)
		if skill.is_empty():
			continue
		if str(skill.get("skill_tier", "basic")) == "passive":
			continue
		previews.append(evaluate_skill_for_challenge(
			soldier, skill, challenge, tile_failed_attempts, difficulty_tier, squad, mission_state
		))
	previews.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var oa: int = int(TIER_SORT_ORDER.get(str(a.get("skill_tier", "basic")), 2))
		var ob: int = int(TIER_SORT_ORDER.get(str(b.get("skill_tier", "basic")), 2))
		if oa != ob:
			return oa < ob
		return int(b.get("chance", 0)) < int(a.get("chance", 0))
	)
	return previews


## Evaluates a single skill against a challenge by selecting its best matching approach.
## If no approach matches the skill's attributes/tags, returns a clearly flagged "Poor Match" preview.
func evaluate_skill_for_challenge(
	soldier: Dictionary,
	skill: Dictionary,
	challenge: Dictionary,
	tile_failed_attempts: int = 0,
	difficulty_tier: String = "cadet",
	squad: Array = [],
	mission_state: Dictionary = {}
) -> Dictionary:
	var skill_id: String = str(skill["id"])
	var skill_tier: String = str(skill.get("skill_tier", "basic"))
	var role_affinity: String = str(skill.get("role_affinity", "assault"))
	var usable_info: Dictionary = _check_skill_availability(soldier, skill, mission_state)
	var approaches: Array = challenge.get("approaches", [])

	var best_eval: Dictionary = {}
	for raw_approach: Variant in approaches:
		var approach: Dictionary = raw_approach as Dictionary
		if not _skill_matches_approach(skill, approach):
			continue
		var candidate: Dictionary = evaluate_skill_against_approach(
			soldier, skill, challenge, approach, tile_failed_attempts, difficulty_tier, false, squad, mission_state
		)
		if best_eval.is_empty() or int(candidate["chance"]) > int(best_eval["chance"]):
			best_eval = candidate

	# Off-approach fallback so the player is never soft-locked, but gets clear UI feedback
	if best_eval.is_empty():
		var fallback_approach: Dictionary = approaches[0] if not approaches.is_empty() else {}
		best_eval = evaluate_skill_against_approach(
			soldier, skill, challenge, fallback_approach, tile_failed_attempts, difficulty_tier, true, squad, mission_state
		)

	best_eval["skill_id"] = skill_id
	best_eval["skill_name"] = _loc_data_str("skill", skill_id, "name", str(skill.get("name", skill_id)))
	best_eval["skill_tier"] = skill_tier
	best_eval["role_affinity"] = role_affinity
	best_eval["cooldown_max"] = int(skill.get("cooldown", 0))
	best_eval["cooldown_remaining"] = int(usable_info["cooldown_remaining"])
	best_eval["can_use"] = bool(usable_info["can_use"])
	best_eval["unavailable_reason"] = str(usable_info["reason"])
	best_eval["unavailable_reason_code"] = str(usable_info["reason_code"])
	best_eval["charges_remaining"] = int(usable_info["charges_remaining"])
	best_eval["uses_consumable"] = bool(usable_info["uses_consumable"])
	return best_eval


## Exact transparent breakdown for a specific (soldier, skill, challenge, approach) combination.
## Formula (GDD v1.4):
##   Chance = Clamp(10, 98, 40 + (EffectiveAttr * 3) + SkillBonus + ConsumableBonus + GearBonus + GreatMatchBonus + ProminentBonus + PassiveBonus + AnalyzedBonus - EffectiveDifficulty)
func evaluate_skill_against_approach(
	soldier: Dictionary,
	skill: Dictionary,
	challenge: Dictionary,
	approach: Dictionary,
	tile_failed_attempts: int = 0,
	difficulty_tier: String = "cadet",
	is_off_approach: bool = false,
	squad: Array = [],
	mission_state: Dictionary = {}
) -> Dictionary:
	var effective_attr: float = _compute_effective_attribute(soldier, skill)
	var attr_bonus: int = _compute_attribute_bonus(effective_attr)
	var skill_bonus: int = int(skill.get("skill_bonus", 0))
	var consumable_bonus: int = _get_consumable_chance_bonus() if (skill.get("consumable", null) is Dictionary) else 0
	var gear_bonus: int = _compute_gear_bonus(soldier, skill)

	var passive_info: Dictionary = evaluate_squad_passives(soldier, challenge, approach, squad, mission_state)
	var passive_chance_bonus: int = int(passive_info["chance_bonus"])
	var passive_dr: int = int(passive_info["fail_damage_reduction"])
	var analyzed_add: int = int(passive_info["analyzed_retry_bonus_add"])
	var analyzed_bonus: int = (_get_retry_analyzed_bonus() + analyzed_add) if tile_failed_attempts > 0 else 0

	var is_great_match: bool = false
	var great_match_bonus: int = 0
	if not is_off_approach and not approach.is_empty():
		is_great_match = _tags_overlap(
			skill.get("action_tags", []),
			approach.get("great_match_tags", [])
		)
		if is_great_match:
			great_match_bonus = int(approach.get("great_match_bonus", 0))

	var is_prominent: bool = false
	var prominent_bonus: int = 0
	var ch_prom_tags: Array = challenge.get("prominent_tags", []) as Array
	var sk_counter_tags: Array = skill.get("counter_tags", []) as Array
	if not ch_prom_tags.is_empty() and _tags_overlap(sk_counter_tags, ch_prom_tags):
		is_prominent = true
		prominent_bonus = int(challenge.get("prominent_bonus", _get_default_prominent_bonus()))

	var base_diff: int = int(challenge.get("base_difficulty", 20))
	var approach_diff_mod: int = int(approach.get("difficulty_modifier", 0)) if not approach.is_empty() else 0
	var tier_diff_mod: int = int(DIFFICULTY_MODIFIERS.get(difficulty_tier, 0))
	if _data != null and _data.has_method("get_difficulty_config"):
		var dcfg: Dictionary = _data.call("get_difficulty_config", difficulty_tier) as Dictionary
		if dcfg.has("challenge_diff_mod"):
			tier_diff_mod = int(dcfg["challenge_diff_mod"])
	var mismatch_penalty: int = OFF_APPROACH_PENALTY if is_off_approach else 0
	var effective_difficulty: int = base_diff + approach_diff_mod + tier_diff_mod + mismatch_penalty

	var raw_chance: float = (
		BASE_CHANCE
		+ float(attr_bonus)
		+ float(skill_bonus)
		+ float(consumable_bonus)
		+ float(gear_bonus)
		+ float(great_match_bonus)
		+ float(prominent_bonus)
		+ float(passive_chance_bonus)
		+ float(analyzed_bonus)
		- float(effective_difficulty)
	)
	var final_chance: int = clampi(roundi(raw_chance), MIN_CHANCE, MAX_CHANCE)

	var approach_id: String = str(approach.get("id", ""))
	var approach_label: String = ""
	if is_off_approach:
		approach_label = _loc_t("challenge.poor_match_approach", {}, "badge", "Poor Match (Off-Approach)")
	elif approach.is_empty():
		approach_label = _loc_t("challenge.approach_improvise", {}, "", "Improvise")
	else:
		var challenge_id: String = str(challenge.get("id", ""))
		approach_label = _loc_data_str(
			"approach",
			"%s.%s" % [challenge_id, approach_id],
			"label",
			str(approach.get("label", "Improvise"))
		)

	return {
		"approach_id": approach_id,
		"approach_label": approach_label,
		"chance": final_chance,
		"color_band": get_chance_color_band(final_chance),
		"is_great_match": is_great_match,
		"is_bad_match": is_off_approach,
		"is_prominent_counter": is_prominent,
		"prominent_bonus": prominent_bonus,
		"passive_chance_bonus": passive_chance_bonus,
		"passive_damage_reduction": passive_dr,
		"passive_sources": passive_info["sources"],
		"breakdown": {
			"base": int(BASE_CHANCE),
			"attribute_value": effective_attr,
			"attribute_bonus": attr_bonus,
			"skill_bonus": skill_bonus,
			"consumable_bonus": consumable_bonus,
			"gear_bonus": gear_bonus,
			"great_match_bonus": great_match_bonus,
			"prominent_bonus": prominent_bonus,
			"passive_bonus": passive_chance_bonus,
			"analyzed_bonus": analyzed_bonus,
			"effective_difficulty": effective_difficulty,
		},
	}


## Evaluates active passive skills from all non-KO squadmates for a target soldier & challenge.
func evaluate_squad_passives(
	target_soldier: Dictionary,
	challenge: Dictionary,
	approach: Dictionary,
	squad: Array,
	mission_state: Dictionary = {}
) -> Dictionary:
	var target_id: String = str(target_soldier.get("id", ""))
	var tile_type: String = str(challenge.get("tile_type", ""))
	var approach_cats: Array[String] = _classify_approach_categories(approach)
	var chance_bonus: int = 0
	var fail_dr: int = 0
	var analyzed_add: int = 0
	var first_fail_dr: int = 0
	var sources: Array[Dictionary] = []

	for raw_ally: Variant in squad:
		if typeof(raw_ally) != TYPE_DICTIONARY:
			continue
		var ally: Dictionary = raw_ally as Dictionary
		if int(ally.get("hp", 0)) <= 0 or bool(ally.get("knocked_out_for_run", false)):
			continue
		var ally_id: String = str(ally.get("id", ""))
		var ally_name: String = str(ally.get("name", ally_id))
		for raw_pid: Variant in ally.get("equipped_passives", []):
			var pid: String = str(raw_pid)
			var pdef: Dictionary = _get_skill(pid)
			if pdef.is_empty():
				continue
			var eff: Dictionary = pdef.get("passive_effect", {}) as Dictionary
			if eff.is_empty():
				continue
			var tgt_mode: String = str(eff.get("target", "other_soldiers"))
			if tgt_mode == "other_soldiers" and ally_id == target_id:
				continue
			if tgt_mode == "self" and ally_id != target_id:
				continue
			if not _passive_matches_context(eff, approach_cats, tile_type):
				continue

			var cb: int = int(eff.get("chance_bonus", 0))
			var dr: int = int(eff.get("fail_damage_reduction", 0))
			var aa: int = int(eff.get("analyzed_retry_bonus_add", 0))
			var fdr: int = int(eff.get("first_ally_fail_reduction", 0))
			if fdr > 0 and bool(mission_state.get("first_ally_fail_used", false)):
				fdr = 0
			if cb > 0 or dr > 0 or aa > 0 or fdr > 0:
				chance_bonus += cb
				fail_dr += dr
				analyzed_add += aa
				first_fail_dr += fdr
				sources.append({
					"soldier_id": ally_id,
					"soldier_name": ally_name,
					"skill_id": pid,
					"skill_name": _loc_data_str("skill", pid, "name", str(pdef.get("name", pid))),
					"chance_bonus": cb,
					"fail_damage_reduction": dr + fdr,
					"analyzed_retry_bonus_add": aa,
				})

	# Check queued breach_momentum bonus
	var mom_bonus: int = int(mission_state.get("momentum_bonus", 0))
	var mom_src: String = str(mission_state.get("momentum_source", ""))
	if mom_bonus > 0 and (mom_src.is_empty() or mom_src != target_id):
		chance_bonus += mom_bonus
		sources.append({
			"soldier_id": mom_src,
			"soldier_name": str(mission_state.get("momentum_source_name", mom_src)),
			"skill_id": "breach_momentum",
			"skill_name": _loc_data_str("skill", "breach_momentum", "name", "Breach Momentum"),
			"chance_bonus": mom_bonus,
			"fail_damage_reduction": 0,
			"analyzed_retry_bonus_add": 0,
		})

	return {
		"chance_bonus": chance_bonus,
		"fail_damage_reduction": fail_dr,
		"first_ally_fail_reduction": first_fail_dr,
		"analyzed_retry_bonus_add": analyzed_add,
		"sources": sources,
	}


## Executes a challenge attempt, updates consumable charges, cooldowns, momentum & HP,
## and returns a full outcome payload for UI animation and mission state updates.
func resolve_attempt(
	soldier: Dictionary,
	skill: Dictionary,
	challenge: Dictionary,
	tile_failed_attempts: int = 0,
	difficulty_tier: String = "cadet",
	obtained_alien_tech_ids: Array = [],
	squad: Array = [],
	mission_state: Dictionary = {}
) -> Dictionary:
	var preview: Dictionary = evaluate_skill_for_challenge(
		soldier, skill, challenge, tile_failed_attempts, difficulty_tier, squad, mission_state
	)
	if not bool(preview.get("can_use", false)):
		return {
			"executed": false,
			"reason": str(preview.get("unavailable_reason", _loc_t("skill.unavailable_default", {}, "", "Skill unavailable"))),
			"reason_code": str(preview.get("unavailable_reason_code", "")),
		}

	var soldier_id: String = str(soldier.get("id", ""))
	var skill_id: String = str(skill["id"])

	# Spend consumable charge if applicable
	var consumable: Variant = skill.get("consumable", null)
	var spent_charge: bool = false
	if consumable != null and typeof(consumable) == TYPE_DICTIONARY and bool(consumable.get("consume_on_attempt", true)):
		var charges: Dictionary = soldier.get("mission_charges", {})
		charges[skill_id] = maxi(0, int(charges.get(skill_id, 0)) - 1)
		soldier["mission_charges"] = charges
		spent_charge = true

	# Consume momentum bonus if it applied to this soldier
	var mom_bonus: int = int(mission_state.get("momentum_bonus", 0))
	var mom_src: String = str(mission_state.get("momentum_source", ""))
	if mom_bonus > 0 and (mom_src.is_empty() or mom_src != soldier_id):
		mission_state["momentum_bonus"] = 0
		mission_state["momentum_source"] = ""
		mission_state["momentum_source_name"] = ""

	var roll: int = _rng.randi_range(1, 100)
	var chance: int = int(preview["chance"])
	var success: bool = roll <= chance
	var skill_cd: int = int(skill.get("cooldown", 0))

	if success:
		# Tick down existing cooldowns across squad BEFORE applying newly used skill's cooldown
		_tick_squad_cooldowns_on_clear(soldier, squad, mission_state)
		if skill_cd > 0:
			_set_skill_cooldown(mission_state, soldier_id, skill_id, skill_cd)
		_trigger_clear_passives(soldier, mission_state)
		return _build_success_outcome(skill, challenge, preview, roll, spent_charge, obtained_alien_tech_ids, squad, mission_state)

	# Failure: still apply cooldown for the used advanced skill
	if skill_cd > 0:
		_set_skill_cooldown(mission_state, soldier_id, skill_id, skill_cd)
	return _build_failure_outcome(soldier, challenge, preview, roll, spent_charge, tile_failed_attempts, squad, mission_state)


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
	obtained_alien_tech_ids: Array,
	_squad: Array = [],
	_mission_state: Dictionary = {}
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
	tile_failed_attempts: int,
	squad: Array = [],
	mission_state: Dictionary = {}
) -> Dictionary:
	var base_damage: int = int(challenge.get("fail_hp_damage", 2))
	var armor_dr: int = _get_armor_damage_reduction(soldier)
	var approach: Dictionary = _find_approach(challenge, str(preview.get("approach_id", "")))
	var passive_info: Dictionary = evaluate_squad_passives(soldier, challenge, approach, squad, mission_state)
	var passive_dr: int = int(passive_info["fail_damage_reduction"])
	var first_fail_dr: int = int(passive_info["first_ally_fail_reduction"])
	if first_fail_dr > 0 and not bool(mission_state.get("first_ally_fail_used", false)):
		mission_state["first_ally_fail_used"] = true
	var final_damage: int = maxi(1, base_damage - armor_dr - passive_dr - first_fail_dr)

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
		"next_attempt_analyzed_bonus": _get_retry_analyzed_bonus() + int(passive_info["analyzed_retry_bonus_add"]),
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


func _compute_gear_bonus(soldier: Dictionary, skill: Dictionary) -> int:
	var total: int = 0
	var skill_tags: Array = skill.get("action_tags", [])
	for slot_key: String in ["weapon_id", "armor_id"]:
		var item_id: String = str(soldier.get(slot_key, ""))
		if item_id.is_empty():
			continue
		var item: Dictionary = _get_manufacturable(item_id)
		if item.is_empty():
			continue
		var stats: Dictionary = item.get("stats", {})
		var item_bonus: int = int(stats.get("gear_bonus", 0))
		if item_bonus <= 0:
			continue
		var applies_to: Array = stats.get("applies_to_tags", [])
		if applies_to.is_empty() or _tags_overlap(skill_tags, applies_to):
			total += item_bonus
	return total


func _get_armor_damage_reduction(soldier: Dictionary) -> int:
	var armor_id: String = str(soldier.get("armor_id", ""))
	if armor_id.is_empty():
		return 0
	var armor: Dictionary = _get_manufacturable(armor_id)
	var stats: Dictionary = armor.get("stats", {})
	return int(stats.get("fail_damage_reduction", 0))


func _check_skill_availability(soldier: Dictionary, skill: Dictionary, mission_state: Dictionary = {}) -> Dictionary:
	var skill_id: String = str(skill["id"])
	var soldier_id: String = str(soldier.get("id", ""))
	var cd_rem: int = get_skill_cooldown(mission_state, soldier_id, skill_id)
	var consumable: Variant = skill.get("consumable", null)
	var uses_cons: bool = (consumable != null and typeof(consumable) == TYPE_DICTIONARY)
	var rem_charges: int = -1
	if uses_cons:
		rem_charges = int((soldier.get("mission_charges", {}) as Dictionary).get(skill_id, 0))
	if cd_rem > 0:
		return {
			"can_use": false,
			"reason": _loc_t("skill.unavailable_cooldown", {"count": cd_rem}, "cooldown", "Ready in %d tiles" % cd_rem),
			"reason_code": "on_cooldown",
			"cooldown_remaining": cd_rem,
			"charges_remaining": rem_charges,
			"uses_consumable": uses_cons,
		}
	if uses_cons and rem_charges <= 0:
		var cid: String = str((consumable as Dictionary).get("consumable_id", "consumable"))
		var manuf: Dictionary = _get_manufacturable(cid)
		var item_name: String = _loc_data_str("manufacturable", cid, "name", str(manuf.get("name", cid)))
		return {
			"can_use": false,
			"reason": _loc_t(
				"skill.unavailable_no_charges",
				{"item": item_name},
				"consumable_charge",
				"Requires %s (0 charges left)" % item_name
			),
			"reason_code": "no_charges",
			"cooldown_remaining": 0,
			"charges_remaining": 0,
			"uses_consumable": true,
		}
	return {
		"can_use": true,
		"reason": "",
		"reason_code": "",
		"cooldown_remaining": 0,
		"charges_remaining": rem_charges,
		"uses_consumable": uses_cons,
	}


func get_skill_cooldown(mission_state: Dictionary, soldier_id: String, skill_id: String) -> int:
	var all_cd: Dictionary = mission_state.get("skill_cooldowns", {}) as Dictionary
	var unit_cd: Dictionary = all_cd.get(soldier_id, {}) as Dictionary
	return maxi(0, int(unit_cd.get(skill_id, 0)))


func _set_skill_cooldown(mission_state: Dictionary, soldier_id: String, skill_id: String, cd: int) -> void:
	if not mission_state.has("skill_cooldowns"):
		mission_state["skill_cooldowns"] = {}
	var all_cd: Dictionary = mission_state["skill_cooldowns"] as Dictionary
	if not all_cd.has(soldier_id):
		all_cd[soldier_id] = {}
	var unit_cd: Dictionary = all_cd[soldier_id] as Dictionary
	unit_cd[skill_id] = maxi(0, cd)


func _tick_squad_cooldowns_on_clear(clearing_soldier: Dictionary, _squad: Array, mission_state: Dictionary) -> void:
	var all_cd: Dictionary = mission_state.get("skill_cooldowns", {}) as Dictionary
	if all_cd.is_empty():
		return
	var clear_id: String = str(clearing_soldier.get("id", ""))
	var extra_ally_cd: int = 0
	for raw_pid: Variant in clearing_soldier.get("equipped_passives", []):
		var pdef: Dictionary = _get_skill(str(raw_pid))
		var eff: Dictionary = pdef.get("passive_effect", {}) as Dictionary
		extra_ally_cd += int(eff.get("cooldown_reduction_on_clear", 0))
	for uid_var: Variant in all_cd.keys():
		var uid: String = str(uid_var)
		var unit_cd: Dictionary = all_cd[uid] as Dictionary
		var tick: int = 1 + (extra_ally_cd if uid != clear_id else 0)
		for sid_var: Variant in unit_cd.keys():
			var sid: String = str(sid_var)
			unit_cd[sid] = maxi(0, int(unit_cd[sid]) - tick)


func _trigger_clear_passives(clearing_soldier: Dictionary, mission_state: Dictionary) -> void:
	var clear_id: String = str(clearing_soldier.get("id", ""))
	var clear_name: String = str(clearing_soldier.get("name", clear_id))
	for raw_pid: Variant in clearing_soldier.get("equipped_passives", []):
		var pdef: Dictionary = _get_skill(str(raw_pid))
		var eff: Dictionary = pdef.get("passive_effect", {}) as Dictionary
		var mom: int = int(eff.get("next_ally_chance_on_clear", 0))
		if mom > 0:
			mission_state["momentum_bonus"] = mom
			mission_state["momentum_source"] = clear_id
			mission_state["momentum_source_name"] = clear_name


func _classify_approach_categories(approach: Dictionary) -> Array[String]:
	var cats: Array[String] = []
	for raw_a: Variant in approach.get("accepted_attributes", []):
		var attr: String = str(raw_a)
		if (attr == "brawn" or attr == "aim") and not cats.has("combat"):
			cats.append("combat")
		elif attr == "reflex" and not cats.has("agility"):
			cats.append("agility")
		elif (attr == "tech" or attr == "tactics") and not cats.has("tech"):
			cats.append("tech")
		elif attr == "charm" and not cats.has("diplomacy"):
			cats.append("diplomacy")
	return cats


func _passive_matches_context(eff: Dictionary, approach_cats: Array[String], tile_type: String) -> bool:
	var req_apps: Array = eff.get("applies_to_approaches", []) as Array
	var req_tiles: Array = eff.get("applies_to_tile_types", []) as Array
	if req_apps.is_empty() and req_tiles.is_empty():
		return true
	var app_ok: bool = false
	for cat: String in approach_cats:
		if req_apps.has(cat):
			app_ok = true
			break
	var tile_ok: bool = (not req_tiles.is_empty() and req_tiles.has(tile_type))
	return app_ok or tile_ok


func _get_default_prominent_bonus() -> int:
	if _data != null and _data.has_method("get_balance_value"):
		return int(_data.call("get_balance_value", "tactics.prominent_counter_bonus", DEFAULT_PROMINENT_BONUS))
	return DEFAULT_PROMINENT_BONUS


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


func _get_consumable_chance_bonus() -> int:
	if _data != null and _data.has_method("get_balance_value"):
		return int(_data.call("get_balance_value", "tactics.consumable_chance_bonus", CONSUMABLE_CHANCE_BONUS))
	return CONSUMABLE_CHANCE_BONUS


## Soft diminishing returns for veteran attributes (GDD v1.5):
##   1..14  -> +3% per point (max 42)
##   15..20 -> +2% per point (+12, max 54)
##   21..24 -> +1% per point (+4, max 58)
func _compute_attribute_bonus(effective_attr: float) -> int:
	var a: float = maxf(0.0, effective_attr)
	if a <= 14.0:
		return roundi(a * ATTR_MULTIPLIER)
	if a <= 20.0:
		return roundi(14.0 * ATTR_MULTIPLIER + (a - 14.0) * 2.0)
	return roundi(14.0 * ATTR_MULTIPLIER + 6.0 * 2.0 + (a - 20.0) * 1.0)


func _get_loc() -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("Loc")
	return null


func _loc_t(key: String, params: Dictionary = {}, context: String = "", fallback: String = "") -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("t"):
		return str(loc.call("t", key, params, context))
	return fallback if not fallback.is_empty() else key


func _loc_data_str(domain: String, record_id: String, field: String, fallback_wip: String) -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("data_str"):
		return str(loc.call("data_str", domain, record_id, field, fallback_wip))
	return fallback_wip
