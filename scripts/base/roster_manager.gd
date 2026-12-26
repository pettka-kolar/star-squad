# res://scripts/base/roster_manager.gd
# Pure manager for Soldier & Pilot XP progression, skill learning/loadouts,
# veteran consumable gating, global-storage equipment swaps, and assignments (GDD v1.1).
class_name RosterManager
extends RefCounted

const MIN_ATTR: int = 1
const MAX_ATTR: int = 24
const MAX_EQUIPPED_SKILLS: int = 4
const MAX_EQUIPPED_PASSIVES: int = 2
const MAX_PILOT_EQUIPPED_SKILLS: int = 3
const MAX_PILOT_EQUIPPED_PASSIVES: int = 1

const SOLDIER_ATTRS: Array[String] = ["brawn", "aim", "reflex", "tech", "tactics", "charm"]
const PILOT_ATTRS: Array[String] = ["gunnery", "evasion", "systems"]

const ROLE_STARTER_ATTRS: Dictionary = {
	"assault": {"brawn": 9, "aim": 5, "reflex": 8, "tech": 4, "tactics": 5, "charm": 4},
	"sniper": {"brawn": 5, "aim": 9, "reflex": 8, "tech": 4, "tactics": 6, "charm": 4},
	"tech": {"brawn": 4, "aim": 5, "reflex": 5, "tech": 9, "tactics": 8, "charm": 5},
	"envoy": {"brawn": 4, "aim": 4, "reflex": 5, "tech": 6, "tactics": 8, "charm": 9},
}

const ROLE_STARTER_SKILLS: Dictionary = {
	"assault": ["power_breach", "blitz_rush"],
	"sniper": ["pinpoint_shot", "acrobatic_vault"],
	"tech": ["quick_hack", "tactical_scan"],
	"envoy": ["friendly_wave", "tactical_scan"],
}

## Curated 40-soldier recruit pool (10 unique recruits per role; uses role portraits).
const RECRUIT_POOL: Dictionary = {
	"assault": [
		{"id": "rec_assault_01", "name": "Jax", "gender": "m"},
		{"id": "rec_assault_02", "name": "Zara", "gender": "f"},
		{"id": "rec_assault_03", "name": "Bram", "gender": "m"},
		{"id": "rec_assault_04", "name": "Tessa", "gender": "f"},
		{"id": "rec_assault_05", "name": "Kade", "gender": "m"},
		{"id": "rec_assault_06", "name": "Rhea", "gender": "f"},
		{"id": "rec_assault_07", "name": "Milo", "gender": "m"},
		{"id": "rec_assault_08", "name": "Nyx", "gender": "f"},
		{"id": "rec_assault_09", "name": "Cole", "gender": "m"},
		{"id": "rec_assault_10", "name": "Val", "gender": "f"},
	],
	"sniper": [
		{"id": "rec_sniper_01", "name": "Lyra", "gender": "f"},
		{"id": "rec_sniper_02", "name": "Aero", "gender": "m"},
		{"id": "rec_sniper_03", "name": "Sable", "gender": "f"},
		{"id": "rec_sniper_04", "name": "Jett", "gender": "m"},
		{"id": "rec_sniper_05", "name": "Kira", "gender": "f"},
		{"id": "rec_sniper_06", "name": "Vance", "gender": "m"},
		{"id": "rec_sniper_07", "name": "Wren", "gender": "f"},
		{"id": "rec_sniper_08", "name": "Orion", "gender": "m"},
		{"id": "rec_sniper_09", "name": "Iris", "gender": "f"},
		{"id": "rec_sniper_10", "name": "Zane", "gender": "m"},
	],
	"tech": [
		{"id": "rec_tech_01", "name": "Toby", "gender": "m"},
		{"id": "rec_tech_02", "name": "Mina", "gender": "f"},
		{"id": "rec_tech_03", "name": "Chip", "gender": "m"},
		{"id": "rec_tech_04", "name": "Bree", "gender": "f"},
		{"id": "rec_tech_05", "name": "Dex", "gender": "m"},
		{"id": "rec_tech_06", "name": "Sora", "gender": "f"},
		{"id": "rec_tech_07", "name": "Gizmo", "gender": "m"},
		{"id": "rec_tech_08", "name": "Vivi", "gender": "f"},
		{"id": "rec_tech_09", "name": "Otto", "gender": "m"},
		{"id": "rec_tech_10", "name": "Ada", "gender": "f"},
	],
	"envoy": [
		{"id": "rec_envoy_01", "name": "Luna", "gender": "f"},
		{"id": "rec_envoy_02", "name": "Nico", "gender": "m"},
		{"id": "rec_envoy_03", "name": "Clio", "gender": "f"},
		{"id": "rec_envoy_04", "name": "Theo", "gender": "m"},
		{"id": "rec_envoy_05", "name": "Maya", "gender": "f"},
		{"id": "rec_envoy_06", "name": "Leo", "gender": "m"},
		{"id": "rec_envoy_07", "name": "Nora", "gender": "f"},
		{"id": "rec_envoy_08", "name": "Arlo", "gender": "m"},
		{"id": "rec_envoy_09", "name": "Cleo", "gender": "f"},
		{"id": "rec_envoy_10", "name": "Hugo", "gender": "m"},
	],
}

var _data: Node


func _init(game_data: Node = null) -> void:
	_data = game_data


# ------------------------------------------------------------------------------
# Non-Linear Attribute Upgrades (Range 1–24)
# ------------------------------------------------------------------------------

static func get_attribute_upgrade_cost(current_level: int) -> int:
	return roundi(20.0 * pow(float(maxi(1, current_level)), 1.4))


func upgrade_soldier_attribute(soldier: Dictionary, attr_key: String, state: RunState = null) -> Dictionary:
	if not SOLDIER_ATTRS.has(attr_key):
		return {"ok": false, "reason_key": "base.error.invalid_attribute"}
	var attrs: Dictionary = soldier.get("attributes", {}) as Dictionary
	var current: int = int(attrs.get(attr_key, 1))
	if current >= MAX_ATTR:
		return {"ok": false, "reason_key": "base.error.attr_maxed"}
	var cost: int = get_attribute_upgrade_cost(current)
	var xp: int = int(soldier.get("xp", 0))
	if xp < cost:
		return {"ok": false, "reason_key": "base.error.not_enough_xp"}

	soldier["xp"] = xp - cost
	attrs[attr_key] = current + 1
	soldier["attributes"] = attrs

	if attr_key == "brawn":
		soldier["max_hp"] = int(soldier.get("max_hp", 10)) + 1
		if int(soldier.get("hp", 0)) > 0:
			soldier["hp"] = mini(int(soldier["max_hp"]), int(soldier["hp"]) + 1)

	if state != null:
		state.sync_unit_to_persistent(soldier, false)
	return {"ok": true, "new_level": current + 1, "cost": cost}


func upgrade_pilot_attribute(pilot: Dictionary, attr_key: String, state: RunState = null) -> Dictionary:
	if not PILOT_ATTRS.has(attr_key):
		return {"ok": false, "reason_key": "base.error.invalid_attribute"}
	var attrs: Dictionary = pilot.get("attributes", {}) as Dictionary
	var current: int = int(attrs.get(attr_key, 1))
	if current >= MAX_ATTR:
		return {"ok": false, "reason_key": "base.error.attr_maxed"}
	var cost: int = get_attribute_upgrade_cost(current)
	var xp: int = int(pilot.get("xp", 0))
	if xp < cost:
		return {"ok": false, "reason_key": "base.error.not_enough_xp"}

	pilot["xp"] = xp - cost
	attrs[attr_key] = current + 1
	pilot["attributes"] = attrs

	if state != null:
		state.sync_unit_to_persistent(pilot, true)
	return {"ok": true, "new_level": current + 1, "cost": cost}


# ------------------------------------------------------------------------------
# Soldier Skill Learning, 4-Slot Loadout & Veteran Consumable Gating
# ------------------------------------------------------------------------------

func can_learn_skill(soldier: Dictionary, skill_id: String) -> Dictionary:
	if _data == null or not _data.has_method("get_skill"):
		return {"ok": false, "reason_key": "base.error.skill_not_found"}
	var skill: Dictionary = _data.call("get_skill", skill_id) as Dictionary
	if skill.is_empty():
		return {"ok": false, "reason_key": "base.error.skill_not_found"}
	if (soldier.get("unlocked_skills", []) as Array).has(skill_id):
		return {"ok": false, "reason_key": "base.error.skill_already_learned"}

	var attrs: Dictionary = soldier.get("attributes", {}) as Dictionary
	var reqs: Dictionary = skill.get("attribute_requirements", {}) as Dictionary
	for req_key: Variant in reqs:
		var k: String = str(req_key)
		if int(attrs.get(k, 1)) < int(reqs[req_key]):
			return {"ok": false, "reason_key": "base.error.attr_req_unmet", "attribute": k, "required": int(reqs[req_key])}

	var xp_cost: int = int(skill.get("xp_cost", 40))
	if int(soldier.get("xp", 0)) < xp_cost:
		return {"ok": false, "reason_key": "base.error.not_enough_xp"}

	return {"ok": true, "xp_cost": xp_cost}


func learn_skill(soldier: Dictionary, skill_id: String, state: RunState = null) -> Dictionary:
	var check: Dictionary = can_learn_skill(soldier, skill_id)
	if not bool(check.get("ok", false)):
		return check
	var cost: int = int(check["xp_cost"])
	soldier["xp"] = int(soldier.get("xp", 0)) - cost
	var unlocked: Array = soldier.get("unlocked_skills", []) as Array
	if not unlocked.has(skill_id):
		unlocked.append(skill_id)
	soldier["unlocked_skills"] = unlocked

	var skill: Dictionary = _data.call("get_skill", skill_id) as Dictionary
	var is_passive: bool = (str(skill.get("skill_tier", "basic")) == "passive")
	if is_passive:
		var eq_p: Array = soldier.get("equipped_passives", []) as Array
		if eq_p.size() < MAX_EQUIPPED_PASSIVES and not eq_p.has(skill_id):
			eq_p.append(skill_id)
			soldier["equipped_passives"] = eq_p
	else:
		var equipped: Array = soldier.get("equipped_skills", []) as Array
		if equipped.size() < MAX_EQUIPPED_SKILLS and not equipped.has(skill_id):
			equipped.append(skill_id)
			soldier["equipped_skills"] = equipped

	if state != null:
		state.sync_unit_to_persistent(soldier, false)
	return {"ok": true, "skill_id": skill_id, "cost": cost}


func equip_skill(soldier: Dictionary, skill_id: String, state: RunState = null) -> Dictionary:
	if not (soldier.get("unlocked_skills", []) as Array).has(skill_id):
		return {"ok": false, "reason_key": "base.error.skill_not_learned"}
	var skill: Dictionary = _data.call("get_skill", skill_id) as Dictionary if (_data != null and _data.has_method("get_skill")) else {}
	if str(skill.get("skill_tier", "basic")) == "passive":
		return equip_passive(soldier, skill_id, state)
	var equipped: Array = soldier.get("equipped_skills", []) as Array
	if equipped.has(skill_id):
		return {"ok": true, "skill_id": skill_id}
	if equipped.size() >= MAX_EQUIPPED_SKILLS:
		return {"ok": false, "reason_key": "base.error.loadout_full"}
	equipped.append(skill_id)
	soldier["equipped_skills"] = equipped
	if state != null:
		refill_soldier_consumables(state, soldier)
		state.sync_unit_to_persistent(soldier, false)
	return {"ok": true, "skill_id": skill_id}


func equip_passive(soldier: Dictionary, skill_id: String, state: RunState = null) -> Dictionary:
	if not (soldier.get("unlocked_skills", []) as Array).has(skill_id):
		return {"ok": false, "reason_key": "base.error.skill_not_learned"}
	var eq_p: Array = soldier.get("equipped_passives", []) as Array
	if eq_p.has(skill_id):
		return {"ok": true, "skill_id": skill_id}
	if eq_p.size() >= MAX_EQUIPPED_PASSIVES:
		return {"ok": false, "reason_key": "base.error.passive_slots_full"}
	eq_p.append(skill_id)
	soldier["equipped_passives"] = eq_p
	if state != null:
		state.sync_unit_to_persistent(soldier, false)
	return {"ok": true, "skill_id": skill_id}


func unequip_passive(soldier: Dictionary, skill_id: String, state: RunState = null) -> Dictionary:
	var eq_p: Array = soldier.get("equipped_passives", []) as Array
	eq_p.erase(skill_id)
	soldier["equipped_passives"] = eq_p
	if state != null:
		state.sync_unit_to_persistent(soldier, false)
	return {"ok": true, "skill_id": skill_id}


func unequip_skill(soldier: Dictionary, skill_id: String, state: RunState = null) -> Dictionary:
	var eq_p: Array = soldier.get("equipped_passives", []) as Array
	if eq_p.has(skill_id):
		return unequip_passive(soldier, skill_id, state)
	var equipped: Array = soldier.get("equipped_skills", []) as Array
	equipped.erase(skill_id)
	soldier["equipped_skills"] = equipped
	if state != null:
		# Return any unused consumable charges back to global storage
		var charges: Dictionary = soldier.get("mission_charges", {}) as Dictionary
		var rem: int = int(charges.get(skill_id, 0))
		if rem > 0 and _data != null and _data.has_method("get_skill"):
			var skill: Dictionary = _data.call("get_skill", skill_id) as Dictionary
			var cons_var: Variant = skill.get("consumable", null)
			if cons_var != null and typeof(cons_var) == TYPE_DICTIONARY:
				var cid: String = str((cons_var as Dictionary).get("consumable_id", ""))
				if not cid.is_empty():
					state.storage[cid] = int(state.storage.get(cid, 0)) + rem
					charges[skill_id] = 0
					soldier["mission_charges"] = charges
		state.sync_unit_to_persistent(soldier, false)
	return {"ok": true, "skill_id": skill_id}


func refill_soldier_consumables(state: RunState, soldier: Dictionary) -> Array[Dictionary]:
	var warnings: Array[Dictionary] = []
	if _data == null:
		return warnings
	var charges: Dictionary = soldier.get("mission_charges", {}) as Dictionary
	for raw_sid: Variant in soldier.get("equipped_skills", []):
		var skill_id: String = str(raw_sid)
		var skill: Dictionary = _data.call("get_skill", skill_id) as Dictionary
		var cons_var: Variant = skill.get("consumable", null)
		if cons_var == null or typeof(cons_var) != TYPE_DICTIONARY:
			continue
		var cons: Dictionary = cons_var as Dictionary
		var cid: String = str(cons.get("consumable_id", ""))
		var max_c: int = int(cons.get("max_charges_per_mission", 3))
		var current_c: int = int(charges.get(skill_id, 0))
		var need: int = maxi(0, max_c - current_c)
		var avail: int = maxi(0, int(state.storage.get(cid, 0)))
		var pulled: int = mini(need, avail)
		if pulled > 0:
			state.storage[cid] = avail - pulled
		charges[skill_id] = current_c + pulled
		if int(charges[skill_id]) < max_c:
			warnings.append({
				"type": "consumable_low_stock",
				"soldier_id": str(soldier.get("id", "")),
				"soldier_name": str(soldier.get("name", "")),
				"skill_id": skill_id,
				"consumable_id": cid,
				"charges": int(charges[skill_id]),
				"max_charges": max_c,
			})
	soldier["mission_charges"] = charges
	return warnings


## Checks veteran consumable gating without deleting carried-over skills:
## returns { "status": "ready" | "locked_needs_research" | "out_of_stock", "consumable_id": String, "stock": int }
func get_equipped_skill_status(state: RunState, _soldier: Dictionary, skill_id: String) -> Dictionary:
	if _data == null or not _data.has_method("get_skill"):
		return {"status": "ready", "consumable_id": "", "stock": -1}
	var skill: Dictionary = _data.call("get_skill", skill_id) as Dictionary
	var cons_var: Variant = skill.get("consumable", null)
	if cons_var == null or typeof(cons_var) != TYPE_DICTIONARY:
		return {"status": "ready", "consumable_id": "", "stock": -1}

	var cid: String = str((cons_var as Dictionary).get("consumable_id", ""))
	var stock: int = int(state.storage.get(cid, 0))
	var unlocked_by_research: bool = _is_consumable_unlocked(state, cid)
	if not unlocked_by_research and stock <= 0:
		return {"status": "locked_needs_research", "consumable_id": cid, "stock": 0}
	if stock <= 0:
		return {"status": "out_of_stock", "consumable_id": cid, "stock": 0}
	return {"status": "ready", "consumable_id": cid, "stock": stock}


func _is_consumable_unlocked(state: RunState, manuf_id: String) -> bool:
	if _data == null:
		return false
	if _data.has_method("get_manufacturable"):
		var mdef: Dictionary = _data.call("get_manufacturable", manuf_id) as Dictionary
		if bool(mdef.get("starter_unlocked", false)):
			return true
	for tech_id: String in state.researched_tech_ids:
		var tech: Dictionary = _data.call("get_technology", tech_id) as Dictionary
		var unlocks: Dictionary = tech.get("unlocks", {}) as Dictionary
		if (unlocks.get("manufacturables", []) as Array).has(manuf_id):
			return true
	return false


# ------------------------------------------------------------------------------
# Global Storage Equipment & Fighter Upgrades
# ------------------------------------------------------------------------------

func equip_soldier_weapon(state: RunState, soldier: Dictionary, weapon_id: String) -> Dictionary:
	var old_weapon: String = str(soldier.get("weapon_id", ""))
	if old_weapon == weapon_id:
		return {"ok": true}
	if not weapon_id.is_empty():
		if int(state.storage.get(weapon_id, 0)) <= 0:
			return {"ok": false, "reason_key": "base.error.item_not_in_storage"}
		state.storage[weapon_id] = int(state.storage[weapon_id]) - 1
	if not old_weapon.is_empty():
		state.storage[old_weapon] = int(state.storage.get(old_weapon, 0)) + 1
	soldier["weapon_id"] = weapon_id
	state.sync_unit_to_persistent(soldier, false)
	return {"ok": true}


func equip_soldier_armor(state: RunState, soldier: Dictionary, armor_id: String) -> Dictionary:
	var old_armor: String = str(soldier.get("armor_id", ""))
	if old_armor == armor_id:
		return {"ok": true}
	if not armor_id.is_empty():
		if int(state.storage.get(armor_id, 0)) <= 0:
			return {"ok": false, "reason_key": "base.error.item_not_in_storage"}
		state.storage[armor_id] = int(state.storage[armor_id]) - 1
	if not old_armor.is_empty():
		state.storage[old_armor] = int(state.storage.get(old_armor, 0)) + 1
		var old_bonus: int = _get_armor_hp_bonus(old_armor)
		soldier["max_hp"] = maxi(1, int(soldier.get("max_hp", 10)) - old_bonus)
		soldier["hp"] = mini(int(soldier["hp"]), int(soldier["max_hp"]))
	soldier["armor_id"] = armor_id
	if not armor_id.is_empty():
		var new_bonus: int = _get_armor_hp_bonus(armor_id)
		soldier["max_hp"] = int(soldier.get("max_hp", 10)) + new_bonus
		if int(soldier.get("hp", 0)) > 0:
			soldier["hp"] = mini(int(soldier["max_hp"]), int(soldier["hp"]) + new_bonus)
	state.sync_unit_to_persistent(soldier, false)
	return {"ok": true}


func get_fighter_upgrade_slots(fighter: Dictionary) -> int:
	var hid: String = str(fighter.get("hull_id", "sky_dart_mk1"))
	if _data != null and _data.has_method("get_interceptor_hull"):
		var hull: Dictionary = _data.call("get_interceptor_hull", hid) as Dictionary
		if not hull.is_empty():
			return maxi(1, int(hull.get("upgrade_slots", 1)))
	return maxi(1, int(fighter.get("upgrade_slots", 1)))


func install_fighter_upgrade(state: RunState, fighter: Dictionary, upgrade_id: String) -> Dictionary:
	var upgrades: Array = fighter.get("upgrades", []) as Array
	var max_slots: int = get_fighter_upgrade_slots(fighter)
	if upgrades.size() >= max_slots:
		return {"ok": false, "reason_key": "base.error.pod_slots_full"}
	if upgrades.has(upgrade_id):
		return {"ok": false, "reason_key": "base.error.upgrade_already_installed"}
	if int(state.storage.get(upgrade_id, 0)) <= 0:
		return {"ok": false, "reason_key": "base.error.item_not_in_storage"}
	state.storage[upgrade_id] = int(state.storage[upgrade_id]) - 1
	upgrades.append(upgrade_id)
	fighter["upgrades"] = upgrades
	return {"ok": true}


func remove_fighter_upgrade(state: RunState, fighter: Dictionary, upgrade_id: String) -> Dictionary:
	var upgrades: Array = fighter.get("upgrades", []) as Array
	if not upgrades.has(upgrade_id):
		return {"ok": false, "reason_key": "base.error.item_not_in_storage"}
	upgrades.erase(upgrade_id)
	fighter["upgrades"] = upgrades
	state.storage[upgrade_id] = int(state.storage.get(upgrade_id, 0)) + 1
	return {"ok": true}


func assign_pilot_to_fighter(state: RunState, fighter: Dictionary, pilot_id: String) -> Dictionary:
	var f_id: String = str(fighter.get("id", ""))
	var f_status: String = str(fighter.get("status", "ready"))
	if f_status in ["intercepting", "engaged", "returning", "destroyed"]:
		return {"ok": false, "reason_key": "base.error.fighter_in_flight"}

	var old_pilot_id: String = str(fighter.get("pilot_id", ""))
	if old_pilot_id == pilot_id:
		return {"ok": true, "fighter_id": f_id, "pilot_id": pilot_id}

	# Unassign case
	if pilot_id.is_empty():
		if not old_pilot_id.is_empty():
			var old_p: Dictionary = state.get_pilot(old_pilot_id)
			if not old_p.is_empty() and str(old_p.get("assigned_fighter_id", "")) == f_id:
				old_p["assigned_fighter_id"] = ""
		fighter["pilot_id"] = ""
		return {"ok": true, "fighter_id": f_id, "pilot_id": ""}

	var new_pilot: Dictionary = state.get_pilot(pilot_id)
	if new_pilot.is_empty():
		return {"ok": false, "reason_key": "geoscape.error.invalid_dispatch"}
	if bool(new_pilot.get("knocked_out_for_run", false)):
		return {"ok": false, "reason_key": "geoscape.error.pilot_ko"}

	var prev_f_id: String = str(new_pilot.get("assigned_fighter_id", ""))
	if not prev_f_id.is_empty() and prev_f_id != f_id:
		var prev_f: Dictionary = state.get_fighter(prev_f_id)
		if not prev_f.is_empty():
			var prev_st: String = str(prev_f.get("status", "ready"))
			if prev_st in ["intercepting", "engaged", "returning"]:
				return {"ok": false, "reason_key": "base.error.pilot_in_flight"}
			prev_f["pilot_id"] = ""

	if not old_pilot_id.is_empty():
		var old_p: Dictionary = state.get_pilot(old_pilot_id)
		if not old_p.is_empty() and str(old_p.get("assigned_fighter_id", "")) == f_id:
			old_p["assigned_fighter_id"] = ""

	fighter["pilot_id"] = pilot_id
	new_pilot["assigned_fighter_id"] = f_id
	return {"ok": true, "fighter_id": f_id, "pilot_id": pilot_id}


func get_base_fighter_capacity(state: RunState, base_id: String) -> int:
	var base: Dictionary = state.get_base(base_id)
	if base.is_empty():
		return 0
	return RunState.PILOTS_PER_HANGAR if (base.get("facilities", []) as Array).has("pilot_hangar") else 0


func get_base_fighter_count(state: RunState, base_id: String, include_destroyed: bool = false) -> int:
	var count: int = 0
	for f: Dictionary in state.fighters:
		if str(f.get("base_id", "")) != base_id:
			continue
		if not include_destroyed and str(f.get("status", "ready")) == "destroyed":
			continue
		count += 1
	return count


func get_fighter_salvage_value(fighter: Dictionary) -> int:
	if str(fighter.get("status", "ready")) == "destroyed" or int(fighter.get("hp", 0)) <= 0:
		return 0
	var hid: String = str(fighter.get("hull_id", "sky_dart_mk1"))
	var manuf_id: String = "craft_" + hid
	if _data != null and _data.has_method("get_manufacturable"):
		var mdef: Dictionary = _data.call("get_manufacturable", manuf_id) as Dictionary
		if not mdef.is_empty():
			var cost: Dictionary = mdef.get("cost", {}) as Dictionary
			var cr: int = int(cost.get("credits", 0))
			if cr > 0:
				return maxi(1, roundi(float(cr) * 0.5))
	return 100


func decommission_fighter(state: RunState, fighter_id: String) -> Dictionary:
	var idx: int = -1
	for i: int in range(state.fighters.size()):
		if str(state.fighters[i].get("id", "")) == fighter_id:
			idx = i
			break
	if idx == -1:
		return {"ok": false, "reason_key": "base.error.fighter_not_found"}

	var fighter: Dictionary = state.fighters[idx]
	var status: String = str(fighter.get("status", "ready"))
	if status in ["intercepting", "engaged", "returning"]:
		return {"ok": false, "reason_key": "base.error.fighter_in_flight"}

	var refund: int = get_fighter_salvage_value(fighter)
	var was_destroyed: bool = (status == "destroyed" or int(fighter.get("hp", 0)) <= 0)

	# Detach assigned pilot (both via fighter.pilot_id and defensively across all pilots)
	var pid: String = str(fighter.get("pilot_id", ""))
	if not pid.is_empty():
		var p: Dictionary = state.get_pilot(pid)
		if not p.is_empty() and str(p.get("assigned_fighter_id", "")) == fighter_id:
			p["assigned_fighter_id"] = ""
	for p_item: Dictionary in state.pilots:
		if str(p_item.get("assigned_fighter_id", "")) == fighter_id:
			p_item["assigned_fighter_id"] = ""

	# Return all installed upgrade pods safely back to global storage
	var returned_upgrades: Array[String] = []
	for raw_uid: Variant in fighter.get("upgrades", []):
		var uid: String = str(raw_uid)
		if not uid.is_empty():
			state.storage[uid] = int(state.storage.get(uid, 0)) + 1
			returned_upgrades.append(uid)

	state.credits += refund
	state.fighters.remove_at(idx)
	return {
		"ok": true,
		"fighter_id": fighter_id,
		"refund_credits": refund,
		"returned_upgrades": returned_upgrades,
		"was_destroyed": was_destroyed,
	}


func refill_squad_consumables(state: RunState, squad: Array) -> Array[Dictionary]:
	var warnings: Array[Dictionary] = []
	if _data == null:
		return warnings
	for raw_s: Variant in squad:
		var soldier: Dictionary = raw_s as Dictionary
		var charges: Dictionary = soldier.get("mission_charges", {}) as Dictionary
		for raw_sid: Variant in soldier.get("equipped_skills", []):
			var skill_id: String = str(raw_sid)
			var skill: Dictionary = _data.call("get_skill", skill_id) as Dictionary
			var cons_var: Variant = skill.get("consumable", null)
			if cons_var == null or typeof(cons_var) != TYPE_DICTIONARY:
				continue
			var cons: Dictionary = cons_var as Dictionary
			var cid: String = str(cons.get("consumable_id", ""))
			var max_c: int = int(cons.get("max_charges_per_mission", 3))
			var current_c: int = int(charges.get(skill_id, 0))
			var need: int = maxi(0, max_c - current_c)
			var avail: int = int(state.storage.get(cid, 0))
			var pulled: int = mini(need, maxi(0, avail))
			if pulled > 0:
				state.storage[cid] = avail - pulled
			charges[skill_id] = current_c + pulled
			if charges[skill_id] < max_c:
				warnings.append({
					"type": "consumable_low_stock",
					"soldier_id": str(soldier.get("id", "")),
					"soldier_name": str(soldier.get("name", "")),
					"skill_id": skill_id,
					"consumable_id": cid,
					"charges": int(charges[skill_id]),
					"max_charges": max_c,
				})
		soldier["mission_charges"] = charges
	return warnings


func _get_armor_hp_bonus(armor_id: String) -> int:
	if _data != null and _data.has_method("get_manufacturable"):
		var a: Dictionary = _data.call("get_manufacturable", armor_id) as Dictionary
		var stats: Dictionary = a.get("stats", {}) as Dictionary
		return int(stats.get("max_hp_bonus", 0))
	return 4 if armor_id == "xeno_vest" else 0


# ------------------------------------------------------------------------------
# Assignments & Recruitment
# ------------------------------------------------------------------------------

func set_soldier_assignment(state: RunState, soldier: Dictionary, assignment: String) -> Dictionary:
	if not ["duty", "medbay", "training_gym"].has(assignment):
		return {"ok": false, "reason_key": "base.error.invalid_assignment"}
	var base: Dictionary = state.get_base(str(soldier.get("base_id", "base_hq")))
	var facs: Array = base.get("facilities", []) as Array
	if assignment == "medbay" and not (facs.has("medbay") or facs.has("advanced_medbay")):
		return {"ok": false, "reason_key": "base.error.facility_required"}
	if assignment == "training_gym" and not facs.has("training_gym"):
		return {"ok": false, "reason_key": "base.error.facility_required"}
	var prev: String = str(soldier.get("assignment", "duty"))
	if assignment == "medbay" and prev != "medbay":
		soldier["pre_medbay_assignment"] = prev if prev in ["duty", "training_gym"] else "duty"
	soldier["assignment"] = assignment
	return {"ok": true, "assignment": assignment}


func set_pilot_assignment(state: RunState, pilot: Dictionary, assignment: String) -> Dictionary:
	if not ["duty", "training_gym"].has(assignment):
		return {"ok": false, "reason_key": "base.error.invalid_assignment"}
	var base: Dictionary = state.get_base(str(pilot.get("base_id", "base_hq")))
	var facs: Array = base.get("facilities", []) as Array
	if assignment == "training_gym" and not facs.has("training_gym"):
		return {"ok": false, "reason_key": "base.error.facility_required"}
	pilot["assignment"] = assignment
	return {"ok": true, "assignment": assignment}


func get_base_soldier_capacity(state: RunState, base_id: String) -> int:
	var base: Dictionary = state.get_base(base_id)
	if base.is_empty():
		return 0
	return RunState.SOLDIERS_PER_QUARTERS if (base.get("facilities", []) as Array).has("soldier_quarters") else 0


func get_base_pilot_capacity(state: RunState, base_id: String) -> int:
	var base: Dictionary = state.get_base(base_id)
	if base.is_empty():
		return 0
	return RunState.PILOTS_PER_HANGAR if (base.get("facilities", []) as Array).has("pilot_hangar") else 0


func recruit_soldier(state: RunState, base_id: String, role_id: String = "assault") -> Dictionary:
	var res: Dictionary = state.recruit_rookie_soldier(base_id)
	if not bool(res.get("ok", false)):
		return res
	var soldier: Dictionary = res["soldier"] as Dictionary
	var valid_role: String = role_id if ROLE_STARTER_ATTRS.has(role_id) else "assault"

	# Pick first unrecruited named entry from RECRUIT_POOL[valid_role]
	var used_ids: Dictionary = {}
	for existing_s: Dictionary in state.soldiers:
		used_ids[str(existing_s.get("id", ""))] = true
	for existing_ps: Dictionary in state.persistent_soldiers:
		used_ids[str(existing_ps.get("id", ""))] = true

	var pool_list: Array = RECRUIT_POOL.get(valid_role, []) as Array
	for raw_entry: Variant in pool_list:
		var entry: Dictionary = raw_entry as Dictionary
		var cand_id: String = str(entry.get("id", ""))
		if not cand_id.is_empty() and not used_ids.has(cand_id):
			soldier["id"] = cand_id
			soldier["name"] = str(entry.get("name", soldier.get("name", "Recruit")))
			soldier["gender"] = str(entry.get("gender", "m"))
			break

	soldier["role"] = valid_role
	soldier["attributes"] = (ROLE_STARTER_ATTRS[valid_role] as Dictionary).duplicate(true)
	var skills: Array = (ROLE_STARTER_SKILLS[valid_role] as Array).duplicate()
	soldier["unlocked_skills"] = skills.duplicate()
	soldier["equipped_skills"] = skills.duplicate()
	soldier["equipped_passives"] = []
	soldier["assignment"] = "duty"
	soldier["xp_accum"] = 0.0
	state.sync_unit_to_persistent(soldier, false)
	return {"ok": true, "soldier": soldier}


func recruit_pilot(state: RunState, base_id: String) -> Dictionary:
	var base: Dictionary = state.get_base(base_id)
	if base.is_empty():
		return {"ok": false, "reason_key": "geoscape.error.base_not_found"}
	var count_at_base: int = 0
	for p: Dictionary in state.pilots:
		if str(p.get("base_id", "")) == base_id:
			count_at_base += 1
	if count_at_base >= get_base_pilot_capacity(state, base_id):
		return {"ok": false, "reason_key": "base.error.pilot_cap"}
	if state.credits < RunState.PILOT_HIRE_COST:
		return {"ok": false, "reason_key": "geoscape.error.not_enough_credits"}

	state.credits -= RunState.PILOT_HIRE_COST
	var pnum: int = state.allocate_pilot_num()
	var pilot: Dictionary = {
		"id": "pilot_%d" % pnum,
		"name": "Ace %d" % pnum,
		"gender": "f" if pnum % 2 == 1 else "m",
		"base_id": base_id,
		"xp": 0,
		"xp_accum": 0.0,
		"hp": 10,
		"max_hp": 10,
		"assignment": "duty",
		"attributes": {"gunnery": 7, "evasion": 7, "systems": 7},
		"unlocked_skills": ["pilot_laser_burst", "pilot_evasive_pass", "pilot_sensor_lock"],
		"equipped_skills": ["pilot_laser_burst", "pilot_evasive_pass", "pilot_sensor_lock"],
		"equipped_passives": [],
		"sortie_charges": {},
		"interception_cooldowns": {},
		"knocked_out_for_run": false,
		"assigned_fighter_id": "",
	}
	state.pilots.append(pilot)
	state.sync_unit_to_persistent(pilot, true)
	return {"ok": true, "pilot": pilot}


# ------------------------------------------------------------------------------
# Pilot Skill Learning, Loadouts (3 Active + 1 Passive) & Ordnance Refill (v1.4)
# ------------------------------------------------------------------------------

func can_learn_pilot_skill(pilot: Dictionary, skill_id: String) -> Dictionary:
	if _data == null or not _data.has_method("get_pilot_skill"):
		return {"ok": false, "reason_key": "base.error.skill_not_found"}
	var psk: Dictionary = _data.call("get_pilot_skill", skill_id) as Dictionary
	if psk.is_empty():
		return {"ok": false, "reason_key": "base.error.skill_not_found"}
	if (pilot.get("unlocked_skills", []) as Array).has(skill_id):
		return {"ok": false, "reason_key": "base.error.skill_already_learned"}
	var cost: int = int(psk.get("xp_cost", 90))
	if int(pilot.get("xp", 0)) < cost:
		return {"ok": false, "reason_key": "base.error.not_enough_xp"}
	return {"ok": true, "xp_cost": cost}


func learn_pilot_skill(pilot: Dictionary, skill_id: String, state: RunState = null) -> Dictionary:
	var check: Dictionary = can_learn_pilot_skill(pilot, skill_id)
	if not bool(check.get("ok", false)):
		return check
	var cost: int = int(check["xp_cost"])
	pilot["xp"] = int(pilot.get("xp", 0)) - cost
	var unlocked: Array = pilot.get("unlocked_skills", []) as Array
	if not unlocked.has(skill_id):
		unlocked.append(skill_id)
	pilot["unlocked_skills"] = unlocked
	var psk: Dictionary = _data.call("get_pilot_skill", skill_id) as Dictionary
	if str(psk.get("skill_tier", "basic")) == "passive":
		var eq_p: Array = pilot.get("equipped_passives", []) as Array
		if eq_p.size() < MAX_PILOT_EQUIPPED_PASSIVES and not eq_p.has(skill_id):
			eq_p.append(skill_id)
			pilot["equipped_passives"] = eq_p
	else:
		var eq: Array = pilot.get("equipped_skills", []) as Array
		if eq.size() < MAX_PILOT_EQUIPPED_SKILLS and not eq.has(skill_id):
			eq.append(skill_id)
			pilot["equipped_skills"] = eq
	if state != null:
		refill_pilot_ordnance(state, pilot)
		state.sync_unit_to_persistent(pilot, true)
	return {"ok": true, "skill_id": skill_id, "cost": cost}


func equip_pilot_skill(pilot: Dictionary, skill_id: String, state: RunState = null) -> Dictionary:
	if not (pilot.get("unlocked_skills", []) as Array).has(skill_id):
		return {"ok": false, "reason_key": "base.error.skill_not_learned"}
	var psk: Dictionary = _data.call("get_pilot_skill", skill_id) as Dictionary if (_data != null and _data.has_method("get_pilot_skill")) else {}
	if str(psk.get("skill_tier", "basic")) == "passive":
		var eq_p: Array = pilot.get("equipped_passives", []) as Array
		if eq_p.has(skill_id):
			return {"ok": true, "skill_id": skill_id}
		if eq_p.size() >= MAX_PILOT_EQUIPPED_PASSIVES:
			return {"ok": false, "reason_key": "base.error.passive_slots_full"}
		eq_p.append(skill_id)
		pilot["equipped_passives"] = eq_p
	else:
		var eq: Array = pilot.get("equipped_skills", []) as Array
		if eq.has(skill_id):
			return {"ok": true, "skill_id": skill_id}
		if eq.size() >= MAX_PILOT_EQUIPPED_SKILLS:
			return {"ok": false, "reason_key": "base.error.loadout_full"}
		eq.append(skill_id)
		pilot["equipped_skills"] = eq
	if state != null:
		refill_pilot_ordnance(state, pilot)
		state.sync_unit_to_persistent(pilot, true)
	return {"ok": true, "skill_id": skill_id}


func unequip_pilot_skill(pilot: Dictionary, skill_id: String, state: RunState = null) -> Dictionary:
	var eq_p: Array = pilot.get("equipped_passives", []) as Array
	if eq_p.has(skill_id):
		eq_p.erase(skill_id)
		pilot["equipped_passives"] = eq_p
	else:
		var eq: Array = pilot.get("equipped_skills", []) as Array
		eq.erase(skill_id)
		pilot["equipped_skills"] = eq
		if state != null:
			var charges: Dictionary = pilot.get("sortie_charges", {}) as Dictionary
			var rem: int = int(charges.get(skill_id, 0))
			if rem > 0 and _data != null and _data.has_method("get_pilot_skill"):
				var psk: Dictionary = _data.call("get_pilot_skill", skill_id) as Dictionary
				var cons_var: Variant = psk.get("consumable", null)
				if cons_var != null and typeof(cons_var) == TYPE_DICTIONARY:
					var cid: String = str((cons_var as Dictionary).get("consumable_id", ""))
					if not cid.is_empty():
						state.storage[cid] = int(state.storage.get(cid, 0)) + rem
						charges[skill_id] = 0
						pilot["sortie_charges"] = charges
	if state != null:
		state.sync_unit_to_persistent(pilot, true)
	return {"ok": true, "skill_id": skill_id}


func refill_pilot_ordnance(state: RunState, pilot: Dictionary) -> void:
	if _data == null or not _data.has_method("get_pilot_skill"):
		return
	var charges: Dictionary = pilot.get("sortie_charges", {}) as Dictionary
	for raw_sid: Variant in pilot.get("equipped_skills", []):
		var sid: String = str(raw_sid)
		var psk: Dictionary = _data.call("get_pilot_skill", sid) as Dictionary
		var cons_var: Variant = psk.get("consumable", null)
		if cons_var == null or typeof(cons_var) != TYPE_DICTIONARY:
			continue
		var cons: Dictionary = cons_var as Dictionary
		var cid: String = str(cons.get("consumable_id", ""))
		var max_c: int = int(cons.get("max_charges_per_sortie", 3))
		var cur_c: int = clampi(int(charges.get(sid, 0)), 0, max_c)
		var need: int = maxi(0, max_c - cur_c)
		var avail: int = maxi(0, int(state.storage.get(cid, 0)))
		var pulled: int = mini(need, avail)
		if pulled > 0:
			state.storage[cid] = avail - pulled
		charges[sid] = cur_c + pulled
	pilot["sortie_charges"] = charges


func get_equipped_pilot_skill_status(state: RunState, _pilot: Dictionary, skill_id: String) -> Dictionary:
	if _data == null or not _data.has_method("get_pilot_skill"):
		return {"status": "ready", "consumable_id": "", "stock": -1}
	var psk: Dictionary = _data.call("get_pilot_skill", skill_id) as Dictionary
	var cons_var: Variant = psk.get("consumable", null)
	if cons_var == null or typeof(cons_var) != TYPE_DICTIONARY:
		return {"status": "ready", "consumable_id": "", "stock": -1}
	var cid: String = str((cons_var as Dictionary).get("consumable_id", ""))
	var stock: int = int(state.storage.get(cid, 0))
	var unlocked: bool = _is_consumable_unlocked(state, cid)
	if not unlocked and stock <= 0:
		return {"status": "locked_needs_research", "consumable_id": cid, "stock": 0}
	if stock <= 0:
		return {"status": "out_of_stock", "consumable_id": cid, "stock": 0}
	return {"status": "ready", "consumable_id": cid, "stock": stock}


# ------------------------------------------------------------------------------
# Base-to-Base Timed Transfers (GDD Section 6.1)
# ------------------------------------------------------------------------------

func get_transfer_hours(state: RunState, from_base_id: String, to_base_id: String) -> float:
	var fb: Dictionary = state.get_base(from_base_id)
	var tb: Dictionary = state.get_base(to_base_id)
	if fb.is_empty() or tb.is_empty():
		return 8.0
	var fp: Vector2 = fb.get("pos", Vector2(0.5, 0.3)) as Vector2
	var tp: Vector2 = tb.get("pos", Vector2(0.5, 0.3)) as Vector2
	return clampf(roundf(fp.distance_to(tp) * 36.0), 4.0, 24.0)


func is_entity_in_transit(state: RunState, entity_kind: String, entity_id: String) -> bool:
	for xf: Dictionary in state.transfers:
		if str(xf.get("entity_kind", "")) == entity_kind and str(xf.get("entity_id", "")) == entity_id:
			return true
	return false


func get_entity_transfer(state: RunState, entity_kind: String, entity_id: String) -> Dictionary:
	for xf: Dictionary in state.transfers:
		if str(xf.get("entity_kind", "")) == entity_kind and str(xf.get("entity_id", "")) == entity_id:
			return xf
	return {}


func get_inbound_count(state: RunState, entity_kind: String, base_id: String) -> int:
	var count: int = 0
	for xf: Dictionary in state.transfers:
		if str(xf.get("entity_kind", "")) == entity_kind and str(xf.get("to_base_id", "")) == base_id:
			count += 1
	return count


func start_transfer(state: RunState, entity_kind: String, entity_id: String, to_base_id: String) -> Dictionary:
	var to_base: Dictionary = state.get_base(to_base_id)
	if to_base.is_empty():
		return {"ok": false, "reason_key": "geoscape.error.base_not_found"}
	if is_entity_in_transit(state, entity_kind, entity_id):
		return {"ok": false, "reason_key": "base.error.already_in_transit"}
	var to_facs: Array = to_base.get("facilities", []) as Array
	var from_base_id: String = ""

	match entity_kind:
		"soldier":
			var s: Dictionary = state.get_soldier(entity_id)
			if s.is_empty() or bool(s.get("knocked_out_for_run", false)):
				return {"ok": false, "reason_key": "geoscape.error.unit_unavailable"}
			from_base_id = str(s.get("base_id", "base_hq"))
			if from_base_id == to_base_id:
				return {"ok": false, "reason_key": "base.error.same_base"}
			var s_count: int = 0
			for u: Dictionary in state.soldiers:
				if str(u.get("base_id", "")) == to_base_id:
					s_count += 1
			if s_count + get_inbound_count(state, "soldier", to_base_id) >= get_base_soldier_capacity(state, to_base_id):
				return {"ok": false, "reason_key": "base.error.quarters_full"}
			s["in_transit"] = true
			s["assignment"] = "duty"
			s.erase("pre_medbay_assignment")
		"pilot":
			var p: Dictionary = state.get_pilot(entity_id)
			if p.is_empty() or bool(p.get("knocked_out_for_run", false)):
				return {"ok": false, "reason_key": "geoscape.error.pilot_ko"}
			from_base_id = str(p.get("base_id", "base_hq"))
			if from_base_id == to_base_id:
				return {"ok": false, "reason_key": "base.error.same_base"}
			if not to_facs.has("pilot_hangar"):
				return {"ok": false, "reason_key": "base.error.target_base_needs_hangar"}
			var p_count: int = 0
			for u: Dictionary in state.pilots:
				if str(u.get("base_id", "")) == to_base_id:
					p_count += 1
			if p_count + get_inbound_count(state, "pilot", to_base_id) >= get_base_pilot_capacity(state, to_base_id):
				return {"ok": false, "reason_key": "base.error.hangar_full"}
			var old_fid: String = str(p.get("assigned_fighter_id", ""))
			if not old_fid.is_empty():
				var old_f: Dictionary = state.get_fighter(old_fid)
				if not old_f.is_empty() and str(old_f.get("pilot_id", "")) == entity_id:
					old_f["pilot_id"] = ""
			p["assigned_fighter_id"] = ""
			p["in_transit"] = true
			p["assignment"] = "duty"
		"fighter":
			var f: Dictionary = state.get_fighter(entity_id)
			if f.is_empty() or str(f.get("status", "ready")) != "ready":
				return {"ok": false, "reason_key": "base.error.craft_busy"}
			from_base_id = str(f.get("base_id", "base_hq"))
			if from_base_id == to_base_id:
				return {"ok": false, "reason_key": "base.error.same_base"}
			if not to_facs.has("pilot_hangar"):
				return {"ok": false, "reason_key": "base.error.target_base_needs_hangar"}
			if get_base_fighter_count(state, to_base_id, false) + get_inbound_count(state, "fighter", to_base_id) >= get_base_fighter_capacity(state, to_base_id):
				return {"ok": false, "reason_key": "base.error.hangar_full"}
			var old_pid: String = str(f.get("pilot_id", ""))
			if not old_pid.is_empty():
				var old_p: Dictionary = state.get_pilot(old_pid)
				if not old_p.is_empty() and str(old_p.get("assigned_fighter_id", "")) == entity_id:
					old_p["assigned_fighter_id"] = ""
			f["pilot_id"] = ""
			f["status"] = "transferring"
		"transport":
			var tr: Dictionary = state.get_transport(entity_id)
			if tr.is_empty() or str(tr.get("status", "ready")) != "ready":
				return {"ok": false, "reason_key": "base.error.craft_busy"}
			from_base_id = str(tr.get("base_id", "base_hq"))
			if from_base_id == to_base_id:
				return {"ok": false, "reason_key": "base.error.same_base"}
			if not to_facs.has("pilot_hangar"):
				return {"ok": false, "reason_key": "base.error.target_base_needs_hangar"}
			tr["status"] = "transferring"
		_:
			return {"ok": false, "reason_key": "geoscape.error.invalid_dispatch"}

	var hrs: float = get_transfer_hours(state, from_base_id, to_base_id)
	var xid: String = state.allocate_transfer_id()
	state.transfers.append({
		"id": xid,
		"entity_kind": entity_kind,
		"entity_id": entity_id,
		"from_base_id": from_base_id,
		"to_base_id": to_base_id,
		"hours_remaining": hrs,
		"total_hours": hrs,
	})
	return {"ok": true, "transfer_id": xid, "hours": hrs}
