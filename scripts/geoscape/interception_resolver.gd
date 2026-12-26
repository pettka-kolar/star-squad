# res://scripts/geoscape/interception_resolver.gd
# Deterministic Fighter vs. UFO Interception Resolver (GDD v1.1 Section 5.4).
# Uses Pilot attributes (gunnery, evasion, systems) + GameData fighter upgrade modules.
class_name InterceptionResolver
extends RefCounted

const MIN_CHANCE: int = 10
const MAX_CHANCE: int = 98
const BASE_CHANCE: int = 42
const ATTR_MULTIPLIER: int = 3

const DIFFICULTY_MODIFIERS: Dictionary = {
	"cadet": 0,
	"commander": 10,
	"hero": 20,
	"legend": 30,
}

const DEFAULT_INTERCEPTION_PROMINENT_BONUS: int = 15

const TIER_SORT_ORDER: Dictionary = {
	"consumable": 0,
	"advanced": 1,
	"basic": 2,
	"passive": 3,
}

const LEGACY_PILOT_SKILL_ALIAS: Dictionary = {
	"overcharge_laser": "pilot_laser_burst",
	"barrel_roll_strike": "pilot_evasive_pass",
	"emp_lock": "pilot_sensor_lock",
}

const PILOT_SKILL_DEFS: Array[Dictionary] = [
	{
		"id": "overcharge_laser",
		"attribute": "gunnery",
		"skill_bonus": 8,
		"crash_bonus": 14,
		"fail_damage_mod": 0,
		"exhaustion_on_win": 5,
		"name_key": "intercept.skill.overcharge_laser.name",
		"desc_key": "intercept.skill.overcharge_laser.desc",
		"fallback_name": "Overcharge Laser",
		"fallback_desc": "Heavy burst targeting engines for a higher crash-land chance.",
	},
	{
		"id": "barrel_roll_strike",
		"attribute": "evasion",
		"skill_bonus": 10,
		"crash_bonus": 0,
		"fail_damage_mod": -1,
		"exhaustion_on_win": 4,
		"name_key": "intercept.skill.barrel_roll_strike.name",
		"desc_key": "intercept.skill.barrel_roll_strike.desc",
		"fallback_name": "Barrel Roll Strike",
		"fallback_desc": "Evasive pass that reduces fighter damage taken on failure by 1.",
	},
	{
		"id": "emp_lock",
		"attribute": "systems",
		"skill_bonus": 8,
		"crash_bonus": 6,
		"fail_damage_mod": 0,
		"exhaustion_on_win": 9,
		"name_key": "intercept.skill.emp_lock.name",
		"desc_key": "intercept.skill.emp_lock.desc",
		"fallback_name": "EMP Lock",
		"fallback_desc": "Scrambles alien electronics for heavy Alien War Exhaustion on success.",
	},
]

var _data: Node
var _rng: RandomNumberGenerator


func _init(game_data: Node = null, rng: RandomNumberGenerator = null) -> void:
	_data = game_data
	if rng != null:
		_rng = rng
	else:
		_rng = RandomNumberGenerator.new()
		_rng.randomize()


func evaluate_pilot_skills(
	pilot: Dictionary,
	fighter: Dictionary,
	ufo: Dictionary,
	difficulty_tier: String = "cadet",
	global_effects: Array = [],
	wingman_count: int = 0
) -> Array[Dictionary]:
	var previews: Array[Dictionary] = []
	var use_v14: bool = (pilot.has("equipped_skills") and _data != null and _data.has_method("get_pilot_skill"))
	if use_v14:
		for raw_sid: Variant in pilot.get("equipped_skills", []):
			var sid: String = str(raw_sid)
			var pdef: Dictionary = _data.call("get_pilot_skill", sid) as Dictionary
			if pdef.is_empty():
				var mapped: String = str(LEGACY_PILOT_SKILL_ALIAS.get(sid, ""))
				if not mapped.is_empty():
					pdef = _data.call("get_pilot_skill", mapped) as Dictionary
			if pdef.is_empty() or str(pdef.get("skill_tier", "basic")) == "passive":
				continue
			previews.append(evaluate_interception_skill(pilot, fighter, ufo, pdef, difficulty_tier, global_effects, wingman_count))
		previews.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var oa: int = int(TIER_SORT_ORDER.get(str(a.get("skill_tier", "basic")), 2))
			var ob: int = int(TIER_SORT_ORDER.get(str(b.get("skill_tier", "basic")), 2))
			if oa != ob:
				return oa < ob
			return int(b.get("success_chance", 0)) < int(a.get("success_chance", 0))
		)
	else:
		for skill_def: Dictionary in PILOT_SKILL_DEFS:
			previews.append(evaluate_interception_skill(pilot, fighter, ufo, skill_def, difficulty_tier, global_effects, wingman_count))
	return previews


func evaluate_interception_skill(
	pilot: Dictionary,
	fighter: Dictionary,
	ufo: Dictionary,
	skill_def: Dictionary,
	difficulty_tier: String = "cadet",
	global_effects: Array = [],
	wingman_count: int = 0
) -> Dictionary:
	var skill_id: String = str(skill_def.get("id", "pilot_laser_burst"))
	var attr_id: String = str(skill_def.get("attribute", "gunnery"))
	var skill_tier: String = str(skill_def.get("skill_tier", "basic"))
	var attrs: Dictionary = pilot.get("attributes", {}) as Dictionary
	var attr_val: int = int(attrs.get(attr_id, 5))
	var skill_bonus: int = int(skill_def.get("skill_bonus", 0))

	var upgrade_bonuses: Dictionary = _compute_upgrade_bonuses(fighter, attr_id)
	var hull_spec: Dictionary = _get_hull_spec(fighter)
	var hull_bonuses: Dictionary = hull_spec.get("bonuses", {}) as Dictionary
	var hull_attr_bonus: int = int(hull_bonuses.get(attr_id, 0))
	var hull_dr: int = int(hull_spec.get("damage_reduction", 0))
	var gear_bonus: int = int(upgrade_bonuses["chance_bonus"]) + hull_attr_bonus
	var global_bonus: int = 10 if global_effects.has("interception_evasion_plus_10_pct") else 0
	var exhaustion_bonus: int = int(upgrade_bonuses["exhaustion_bonus"]) + int(hull_bonuses.get("exhaustion_bonus", 0)) + int(skill_def.get("exhaustion_bonus", 0))

	var ufo_class: Dictionary = _get_ufo_class_spec(ufo)
	var ufo_tier: int = maxi(1, int(ufo.get("tier", 1)))
	var effective_diff: int = 0
	if not ufo_class.is_empty():
		var run_diff_mod: int = _get_difficulty_mod(difficulty_tier)
		effective_diff = int(ufo_class.get("interception_difficulty", 24)) + run_diff_mod
	else:
		var ufo_type_id: String = str(ufo.get("ufo_type", ""))
		var type_spec: Dictionary = GeoscapeSim.UFO_TYPES.get(ufo_type_id, {}) as Dictionary
		var type_diff_mod: int = int(type_spec.get("diff_mod", 0))
		var tier_diff: int = 12 + (ufo_tier * 10) + type_diff_mod
		effective_diff = tier_diff + _get_difficulty_mod(difficulty_tier)

	# Prominent Counter vs UFO class prominent_tags
	var is_prominent: bool = false
	var prominent_bonus: int = 0
	var ufo_prom: Array = ufo_class.get("prominent_tags", []) as Array
	var sk_ctags: Array = skill_def.get("counter_tags", []) as Array
	if not ufo_prom.is_empty() and not sk_ctags.is_empty():
		for tg: Variant in sk_ctags:
			if ufo_prom.has(tg):
				is_prominent = true
				prominent_bonus = _get_prominent_bonus()
				break

	# Pilot Passives
	var p_eff: Dictionary = _evaluate_pilot_passives(pilot, wingman_count)
	var wingman_bonus: int = int(p_eff["wingman_chance_bonus"])
	var passive_dr: int = int(p_eff["fail_damage_reduction"])
	var passive_crash: int = int(p_eff["crash_bonus"])
	var passive_salvage_pct: int = int(p_eff["salvage_credits_pct"])

	var raw_chance: int = BASE_CHANCE + (attr_val * ATTR_MULTIPLIER) + skill_bonus + gear_bonus + global_bonus + prominent_bonus + wingman_bonus - effective_diff
	var success_chance: int = clampi(raw_chance, MIN_CHANCE, MAX_CHANCE)

	var crash_bonus: int = int(skill_def.get("crash_bonus", 0)) + int(upgrade_bonuses["crash_bonus"]) + int(hull_bonuses.get("crash_bonus", 0)) + passive_crash
	var crash_land_chance: int = clampi(roundi(float(success_chance) * 0.65) + crash_bonus, 5, success_chance)

	var base_fail_dmg: int = int(ufo_class.get("fail_damage", clampi(1 + ufo_tier, 2, 5))) if not ufo_class.is_empty() else clampi(1 + ufo_tier, 2, 5)
	var fail_dmg_mod: int = int(skill_def.get("fail_damage_mod", -int(skill_def.get("fail_damage_reduction", 0))))
	var fail_dmg_preview: int = maxi(1, base_fail_dmg + fail_dmg_mod - hull_dr - passive_dr)
	var base_exh: int = int(ufo_class.get("destroy_exhaustion", int(skill_def.get("exhaustion_on_win", 4)))) if not ufo_class.is_empty() else int(skill_def.get("exhaustion_on_win", 4))
	var exhaustion_on_win: int = maxi(0, base_exh + exhaustion_bonus)

	var cd_map: Dictionary = pilot.get("interception_cooldowns", {}) as Dictionary
	var cd_rem: int = maxi(0, int(cd_map.get(skill_id, 0)))
	var cons_var: Variant = skill_def.get("consumable", null)
	var uses_cons: bool = (cons_var != null and typeof(cons_var) == TYPE_DICTIONARY)
	var charges_rem: int = -1
	if uses_cons:
		charges_rem = int((pilot.get("sortie_charges", {}) as Dictionary).get(skill_id, 0))

	var pilot_ok: bool = (
		not bool(pilot.get("knocked_out_for_run", false))
		and int(fighter.get("hp", 0)) > 0
		and str(fighter.get("status", "ready")) != "destroyed"
	)
	var can_use: bool = pilot_ok and cd_rem <= 0 and ((not uses_cons) or charges_rem > 0)
	var unavail_code: String = ""
	if not pilot_ok:
		unavail_code = "unavailable"
	elif cd_rem > 0:
		unavail_code = "on_cooldown"
	elif uses_cons and charges_rem <= 0:
		unavail_code = "no_charges"

	var s_name: String = ""
	var s_desc: String = ""
	if skill_def.has("name_key"):
		s_name = _loc_t(str(skill_def["name_key"]), {}, "", str(skill_def.get("fallback_name", skill_id)))
		s_desc = _loc_t(str(skill_def["desc_key"]), {}, "", str(skill_def.get("fallback_desc", "")))
	else:
		s_name = _loc_data_str("pilot_skill", skill_id, "name", str(skill_def.get("name", skill_id)))
		s_desc = _loc_data_str("pilot_skill", skill_id, "description", str(skill_def.get("description", "")))

	return {
		"skill_id": skill_id,
		"skill_name": s_name,
		"skill_desc": s_desc,
		"skill_tier": skill_tier,
		"attribute": attr_id,
		"attribute_value": attr_val,
		"success_chance": success_chance,
		"crash_land_chance": crash_land_chance,
		"color_band": ChallengeResolver.get_chance_color_band(success_chance),
		"fail_damage_preview": fail_dmg_preview,
		"exhaustion_on_win": exhaustion_on_win,
		"is_prominent_counter": is_prominent,
		"prominent_bonus": prominent_bonus,
		"wingman_bonus": wingman_bonus,
		"passive_salvage_pct": passive_salvage_pct,
		"cooldown_max": int(skill_def.get("cooldown", 0)),
		"cooldown_remaining": cd_rem,
		"uses_consumable": uses_cons,
		"charges_remaining": charges_rem,
		"can_use": can_use,
		"unavailable_reason_code": unavail_code,
		"breakdown": {
			"base": BASE_CHANCE,
			"attribute_bonus": attr_val * ATTR_MULTIPLIER,
			"skill_bonus": skill_bonus,
			"gear_bonus": gear_bonus,
			"global_bonus": global_bonus,
			"prominent_bonus": prominent_bonus,
			"wingman_bonus": wingman_bonus,
			"effective_difficulty": effective_diff,
		},
	}


func resolve_interception(
	pilot: Dictionary,
	fighter: Dictionary,
	ufo: Dictionary,
	skill_id: String,
	difficulty_tier: String = "cadet",
	global_effects: Array = [],
	wingman_count: int = 0
) -> Dictionary:
	var skill_def: Dictionary = _find_skill_def(skill_id)
	if skill_def.is_empty():
		return {"executed": false, "reason": "unknown_skill"}
	var resolved_id: String = str(skill_def.get("id", skill_id))

	var preview: Dictionary = evaluate_interception_skill(pilot, fighter, ufo, skill_def, difficulty_tier, global_effects, wingman_count)
	if not bool(preview.get("can_use", false)):
		return {
			"executed": false,
			"reason": _loc_t("intercept.error.unavailable", {}, "", "Pilot or Fighter unavailable"),
			"reason_code": str(preview.get("unavailable_reason_code", "")),
		}

	# Spend sortie charge if consumable ordnance
	var cons_var: Variant = skill_def.get("consumable", null)
	if cons_var != null and typeof(cons_var) == TYPE_DICTIONARY:
		var charges: Dictionary = pilot.get("sortie_charges", {}) as Dictionary
		charges[resolved_id] = maxi(0, int(charges.get(resolved_id, 0)) - 1)
		pilot["sortie_charges"] = charges

	# Tick down existing pilot cooldowns BEFORE applying the used skill's cooldown
	var cd_map: Dictionary = pilot.get("interception_cooldowns", {}) as Dictionary
	for ck_var: Variant in cd_map.keys():
		var ck: String = str(ck_var)
		cd_map[ck] = maxi(0, int(cd_map[ck]) - 1)
	var skill_cd: int = int(skill_def.get("cooldown", 0))
	if skill_cd > 0:
		cd_map[resolved_id] = skill_cd
	pilot["interception_cooldowns"] = cd_map

	var roll: int = _rng.randi_range(1, 100)
	var success_chance: int = int(preview["success_chance"])
	var crash_chance: int = int(preview["crash_land_chance"])
	var ufo_class: Dictionary = _get_ufo_class_spec(ufo)
	var ufo_tier: int = maxi(1, int(ufo.get("tier", 1)))
	var ufo_type_id: String = str(ufo.get("ufo_type", ""))
	var type_spec: Dictionary = GeoscapeSim.UFO_TYPES.get(ufo_type_id, {}) as Dictionary
	var salvage_mult: float = float(type_spec.get("salvage_mult", 1.0))
	var base_salvage: int = int(ufo_class.get("salvage_credits", roundi(90.0 * float(ufo_tier) * salvage_mult))) if not ufo_class.is_empty() else roundi(90.0 * float(ufo_tier) * salvage_mult)
	var salvage_pct: int = int(preview.get("passive_salvage_pct", 0))
	var class_salvage: int = roundi(float(base_salvage) * (1.0 + float(salvage_pct) / 100.0))

	if roll <= crash_chance:
		var xp_crit: int = 35 + (ufo_tier * 15)
		pilot["xp"] = int(pilot.get("xp", 0)) + xp_crit
		return {
			"executed": true,
			"success": true,
			"critical": true,
			"outcome_type": "crash_landed",
			"roll": roll,
			"success_chance": success_chance,
			"crash_land_chance": crash_chance,
			"ufo_removed": true,
			"spawn_crashed_ufo": true,
			"credits_gained": maxi(30, roundi(float(class_salvage) * 0.45)),
			"resources_gained": {},
			"exhaustion_gained": int(preview["exhaustion_on_win"]),
			"pilot_xp_gained": xp_crit,
			"fighter_damage_taken": 0,
			"fighter_remaining_hp": int(fighter.get("hp", 10)),
			"craft_destroyed": false,
			"pilot_knocked_out_for_run": false,
			"skill_id": skill_id,
		}

	if roll <= success_chance:
		var xp_std: int = 25 + (ufo_tier * 12)
		pilot["xp"] = int(pilot.get("xp", 0)) + xp_std
		var salvage_res: Dictionary = {
			"xeno_shell": ufo_tier,
			"volt_cells": 1,
		}
		if ufo_tier >= 2:
			salvage_res["plasma_core"] = 1
		return {
			"executed": true,
			"success": true,
			"critical": false,
			"outcome_type": "destroyed",
			"roll": roll,
			"success_chance": success_chance,
			"crash_land_chance": crash_chance,
			"ufo_removed": true,
			"spawn_crashed_ufo": false,
			"credits_gained": class_salvage,
			"resources_gained": salvage_res,
			"exhaustion_gained": int(preview["exhaustion_on_win"]),
			"pilot_xp_gained": xp_std,
			"fighter_damage_taken": 0,
			"fighter_remaining_hp": int(fighter.get("hp", 10)),
			"craft_destroyed": false,
			"pilot_knocked_out_for_run": false,
			"skill_id": skill_id,
		}

	# Failure -> fighter takes damage; at 0 HP craft is destroyed and pilot KO for current run
	var dmg: int = int(preview["fail_damage_preview"])
	var rem_hp: int = maxi(0, int(fighter.get("hp", 0)) - dmg)
	fighter["hp"] = rem_hp
	var destroyed: bool = (rem_hp <= 0)
	if destroyed:
		fighter["status"] = "destroyed"
		pilot["hp"] = 0
		pilot["knocked_out_for_run"] = true

	return {
		"executed": true,
		"success": false,
		"critical": false,
		"outcome_type": "failed",
		"roll": roll,
		"success_chance": success_chance,
		"crash_land_chance": crash_chance,
		"ufo_removed": false,
		"spawn_crashed_ufo": false,
		"credits_gained": 0,
		"resources_gained": {},
		"exhaustion_gained": 0,
		"pilot_xp_gained": 5,
		"fighter_damage_taken": dmg,
		"fighter_remaining_hp": rem_hp,
		"craft_destroyed": destroyed,
		"pilot_knocked_out_for_run": destroyed,
		"skill_id": skill_id,
	}


func _find_skill_def(skill_id: String) -> Dictionary:
	if _data != null and _data.has_method("get_pilot_skill"):
		var direct: Dictionary = _data.call("get_pilot_skill", skill_id) as Dictionary
		if not direct.is_empty():
			return direct
	for sdef: Dictionary in PILOT_SKILL_DEFS:
		if str(sdef.get("id", "")) == skill_id:
			return sdef
	var mapped: String = str(LEGACY_PILOT_SKILL_ALIAS.get(skill_id, ""))
	if not mapped.is_empty() and _data != null and _data.has_method("get_pilot_skill"):
		return _data.call("get_pilot_skill", mapped) as Dictionary
	return {}


func _evaluate_pilot_passives(pilot: Dictionary, wingman_count: int) -> Dictionary:
	var wing_bonus: int = 0
	var dr: int = 0
	var crash_b: int = 0
	var salvage_pct: int = 0
	if _data == null or not _data.has_method("get_pilot_skill"):
		return {"wingman_chance_bonus": 0, "fail_damage_reduction": 0, "crash_bonus": 0, "salvage_credits_pct": 0}
	for raw_pid: Variant in pilot.get("equipped_passives", []):
		var pdef: Dictionary = _data.call("get_pilot_skill", str(raw_pid)) as Dictionary
		var eff: Dictionary = pdef.get("passive_effect", {}) as Dictionary
		if eff.is_empty():
			continue
		if wingman_count > 0:
			wing_bonus += int(eff.get("wingman_chance_bonus", 0))
		dr += int(eff.get("fail_damage_reduction", 0))
		crash_b += int(eff.get("crash_bonus", 0))
		salvage_pct += int(eff.get("salvage_credits_pct", 0))
	return {
		"wingman_chance_bonus": wing_bonus,
		"fail_damage_reduction": dr,
		"crash_bonus": crash_b,
		"salvage_credits_pct": salvage_pct,
	}


func _get_prominent_bonus() -> int:
	if _data != null and _data.has_method("get_balance_value"):
		return int(_data.call("get_balance_value", "tactics.interception_prominent_bonus", DEFAULT_INTERCEPTION_PROMINENT_BONUS))
	return DEFAULT_INTERCEPTION_PROMINENT_BONUS


func _loc_data_str(domain: String, record_id: String, field: String, fallback_wip: String) -> String:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		var loc: Node = (loop as SceneTree).root.get_node_or_null("Loc")
		if loc != null and loc.has_method("data_str"):
			return str(loc.call("data_str", domain, record_id, field, fallback_wip))
	return fallback_wip


func _compute_upgrade_bonuses(fighter: Dictionary, attr_id: String) -> Dictionary:
	var chance_bonus: int = 0
	var crash_bonus: int = 0
	var exhaustion_bonus: int = 0
	for raw_uid: Variant in fighter.get("upgrades", []):
		var uid: String = str(raw_uid)
		var stats: Dictionary = _get_upgrade_stats(uid)
		if stats.is_empty():
			continue
		if attr_id == "gunnery":
			chance_bonus += int(stats.get("interception_gunnery_bonus", 0))
		elif attr_id == "systems" or attr_id == "evasion":
			chance_bonus += int(stats.get("interception_systems_bonus", 0))
		crash_bonus += int(stats.get("interception_crash_bonus", 0))
		exhaustion_bonus += int(stats.get("interception_exhaustion_bonus", 0))
	return {"chance_bonus": chance_bonus, "crash_bonus": crash_bonus, "exhaustion_bonus": exhaustion_bonus}


func _get_hull_spec(fighter: Dictionary) -> Dictionary:
	var hid: String = str(fighter.get("hull_id", "sky_dart_mk1"))
	if _data != null and _data.has_method("get_interceptor_hull"):
		return _data.call("get_interceptor_hull", hid) as Dictionary
	return {}


func _get_ufo_class_spec(ufo: Dictionary) -> Dictionary:
	var ucid: String = str(ufo.get("ufo_class_id", ""))
	if ucid.is_empty():
		return {}
	if _data != null and _data.has_method("get_ufo_class"):
		return _data.call("get_ufo_class", ucid) as Dictionary
	return {}


func _get_difficulty_mod(difficulty_tier: String) -> int:
	if _data != null and _data.has_method("get_difficulty_config"):
		var dcfg: Dictionary = _data.call("get_difficulty_config", difficulty_tier) as Dictionary
		if dcfg.has("interception_diff_mod"):
			return int(dcfg["interception_diff_mod"])
	return int(DIFFICULTY_MODIFIERS.get(difficulty_tier, 0))


func _get_upgrade_stats(upgrade_id: String) -> Dictionary:
	if _data != null and _data.has_method("get_manufacturable"):
		var item: Dictionary = _data.get_manufacturable(upgrade_id)
		return item.get("stats", {}) as Dictionary
	if upgrade_id == "fighter_laser_pod":
		return {"interception_gunnery_bonus": 12}
	if upgrade_id == "fighter_jammer_pod":
		return {"interception_systems_bonus": 12, "interception_exhaustion_bonus": 4}
	if upgrade_id == "fighter_plasma_torpedo":
		return {"interception_gunnery_bonus": 16, "interception_crash_bonus": 10}
	return {}


func _loc_t(key: String, params: Dictionary = {}, context: String = "", fallback: String = "") -> String:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		var loc: Node = (loop as SceneTree).root.get_node_or_null("Loc")
		if loc != null and loc.has_method("t"):
			return str(loc.call("t", key, params, context))
	return fallback if not fallback.is_empty() else key
