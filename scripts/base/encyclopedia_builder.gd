# res://scripts/base/encyclopedia_builder.gd
# Pure data builder for the Star-Pedia Encyclopedia (UX Phase 3).
# Strictly enforces zero-spoiler masking for hidden technologies until prerequisites
# are satisfied or the technology is already researched.
class_name EncyclopediaBuilder
extends RefCounted

const CATEGORIES: Array[String] = ["equipment", "technologies", "buildings", "interceptors", "skills"]

const ALL_BUILDING_IDS: Array[String] = [
	"soldier_quarters",
	"storage",
	"radar_array",
	"pilot_hangar",
	"medbay",
	"research_lab",
	"workshop",
	"training_gym",
	"advanced_medbay",
	"hyper_radar",
]

var _data: Node


func _init(game_data: Node = null) -> void:
	_data = game_data


func build_entries(category: String, state: RunState) -> Array[Dictionary]:
	match category:
		"equipment":
			return _build_equipment_entries(state)
		"technologies":
			return _build_technology_entries(state)
		"buildings":
			return _build_building_entries(state)
		"interceptors":
			return _build_interceptor_entries(state)
		"skills":
			return _build_skill_entries()
		_:
			return []


func get_classified_tech_count(state: RunState) -> int:
	if _data == null:
		return 0
	var tech_map: Dictionary = _data.get("technologies_by_id") as Dictionary
	var count: int = 0
	for raw_tid: Variant in tech_map:
		var tech: Dictionary = tech_map[raw_tid] as Dictionary
		if not _is_tech_visible(tech, state):
			count += 1
	return count


func _is_tech_visible(tech: Dictionary, state: RunState) -> bool:
	var tid: String = str(tech.get("id", ""))
	if state != null and state.researched_tech_ids.has(tid):
		return true
	var is_hidden: bool = bool(tech.get("is_hidden_until_prereqs", false))
	if not is_hidden:
		return true
	if state == null:
		return false
	for raw_t: Variant in tech.get("prerequisite_techs", []):
		if not state.researched_tech_ids.has(str(raw_t)):
			return false
	for raw_a: Variant in tech.get("prerequisite_alien_tech", []):
		if not state.obtained_alien_tech_ids.has(str(raw_a)):
			return false
	return true


func _build_equipment_entries(state: RunState) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _data == null:
		return out
	var m_map: Dictionary = _data.get("manufacturables_by_id") as Dictionary
	var unlocked_ids: Array[String] = _collect_unlocked_manuf_ids(state)
	for raw_mid: Variant in m_map:
		var m_def: Dictionary = m_map[raw_mid] as Dictionary
		var cat: String = str(m_def.get("category", ""))
		if not ["material", "consumable", "weapon", "armor"].has(cat):
			continue
		var mid: String = str(m_def.get("id", ""))
		var is_unlocked: bool = unlocked_ids.has(mid)
		var stats: Dictionary = m_def.get("stats", {}) as Dictionary
		var stat_lines: Array[String] = []
		if stats.has("gear_bonus"):
			var loc_tags: Array[String] = []
			for tg: String in _to_str_array(stats.get("applies_to_tags", [])):
				loc_tags.append(_t("term.tag." + tg, {}, "action_tag"))
			stat_lines.append(_t("base.gear_stat.bonus_tags", {"bonus": int(stats["gear_bonus"]), "tags": "/".join(loc_tags)}))
		if stats.has("max_hp_bonus"):
			stat_lines.append(_t("base.gear_stat.max_hp", {"val": int(stats["max_hp_bonus"])}))
		if stats.has("fail_damage_reduction"):
			stat_lines.append(_t("base.gear_stat.fail_dr", {"val": int(stats["fail_damage_reduction"])}))
		if stats.has("yields_resource"):
			var yr: String = str(stats["yields_resource"])
			stat_lines.append(_t("pedia.stat.yields", {
				"resource": _t("term.resource." + yr, {}, "resource"),
				"qty": maxi(1, int(m_def.get("batch_quantity", 1))),
			}))
		if stats.has("linked_skill_id"):
			var lid: String = str(stats["linked_skill_id"])
			var linked_label: String = lid
			var sk_def: Dictionary = _data.call("get_skill", lid) as Dictionary if _data.has_method("get_skill") else {}
			if not sk_def.is_empty():
				linked_label = _data_str("skill", lid, "name", str(sk_def.get("name", lid)))
			elif _data.has_method("get_pilot_skill"):
				var psk_def: Dictionary = _data.call("get_pilot_skill", lid) as Dictionary
				if not psk_def.is_empty():
					linked_label = _data_str("pilot_skill", lid, "name", str(psk_def.get("name", lid)))
			stat_lines.append(linked_label)
		out.append({
			"id": mid,
			"category": "equipment",
			"sub_category": cat,
			"name": str(m_def.get("name", mid)),
			"description": str(m_def.get("description", "")),
			"unlocked": is_unlocked,
			"status_key": "pedia.status.unlocked" if is_unlocked else "pedia.status.locked",
			"stats": stat_lines,
			"work_hours": int(m_def.get("work_hours", 8)),
			"cost": (m_def.get("cost", {}) as Dictionary).duplicate(true),
			"batch_quantity": maxi(1, int(m_def.get("batch_quantity", 1))),
			"raw": m_def,
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if str(a["sub_category"]) != str(b["sub_category"]):
			return str(a["sub_category"]) < str(b["sub_category"])
		return str(a["name"]) < str(b["name"])
	)
	return out


func _build_technology_entries(state: RunState) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _data == null:
		return out
	var tech_map: Dictionary = _data.get("technologies_by_id") as Dictionary
	for raw_tid: Variant in tech_map:
		var tech: Dictionary = tech_map[raw_tid] as Dictionary
		if not _is_tech_visible(tech, state):
			continue
		var tid: String = str(tech.get("id", ""))
		var is_done: bool = (state != null and state.researched_tech_ids.has(tid))
		var is_active: bool = (state != null and state.active_research.has(tid))
		var status_key: String = "pedia.status.researched" if is_done else ("pedia.status.active" if is_active else "pedia.status.available")
		var prereqs_t: Array[String] = _to_str_array(tech.get("prerequisite_techs", []))
		var prereqs_a: Array[String] = _to_str_array(tech.get("prerequisite_alien_tech", []))
		var unlocks: Dictionary = tech.get("unlocks", {}) as Dictionary
		var unlock_items: Array[String] = _to_str_array(unlocks.get("manufacturables", []))
		for eff: Variant in unlocks.get("global_effects", []):
			unlock_items.append(str(eff))
		out.append({
			"id": tid,
			"category": "technologies",
			"sub_category": str(tech.get("branch", "core")),
			"name": str(tech.get("name", tid)),
			"description": str(tech.get("description", "")),
			"unlocked": is_done or is_active,
			"status_key": status_key,
			"complexity": int(tech.get("complexity", 50)),
			"prerequisite_techs": prereqs_t,
			"prerequisite_alien_tech": prereqs_a,
			"unlock_items": unlock_items,
			"raw": tech,
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["complexity"]) < int(b["complexity"])
	)
	return out


func _build_building_entries(state: RunState) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for fid: String in ALL_BUILDING_IDS:
		var is_core: bool = (fid == "soldier_quarters" or fid == "storage")
		var spec: Dictionary = RunState.FACILITY_SPECS.get(fid, {}) as Dictionary
		var req_tech: String = str(spec.get("required_tech", ""))
		var is_unlocked: bool = is_core or req_tech.is_empty() or (state != null and state.researched_tech_ids.has(req_tech))
		var built_count: int = 0
		if state != null:
			for b: Dictionary in state.bases:
				if (b.get("facilities", []) as Array).has(fid):
					built_count += 1
		out.append({
			"id": fid,
			"category": "buildings",
			"sub_category": "core" if is_core else "facility",
			"name_key": "geoscape.facility." + fid,
			"name_ctx": "facility",
			"desc_key": "bld.facility_bonus." + fid,
			"details_key": "bld.facility_details." + fid,
			"unlocked": is_unlocked,
			"built_count": built_count,
			"required_tech": req_tech,
			"status_key": "pedia.status.unlocked" if is_unlocked else "pedia.status.locked",
			"cost": spec.duplicate(true),
		})
	return out


func _build_interceptor_entries(state: RunState) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	# 1. All 5 Earth Interceptor Hull Classes from data/interceptors.json
	if _data != null and _data.has_method("get_all_interceptor_hulls"):
		for hull: Dictionary in _data.call("get_all_interceptor_hulls"):
			var hid: String = str(hull.get("id", ""))
			var req_tech: Variant = hull.get("unlock_tech", null)
			var is_unlocked: bool = (req_tech == null or str(req_tech).is_empty()) or (state != null and state.researched_tech_ids.has(str(req_tech)))
			var b: Dictionary = hull.get("bonuses", {}) as Dictionary
			var stats_lines: Array[String] = [
				_t("pedia.stat.hp", {"val": int(hull.get("max_hp", 10))}),
				_t("pedia.stat.speed", {"val": "%.2f" % float(hull.get("speed_multiplier", 1.0))}),
				_t("pedia.stat.pods", {"val": int(hull.get("upgrade_slots", 1))}),
			]
			if int(hull.get("damage_reduction", 0)) > 0:
				stats_lines.append(_t("pedia.stat.armor_dr", {"val": int(hull["damage_reduction"])}))
			if int(b.get("gunnery", 0)) != 0:
				stats_lines.append(_t("pedia.stat.gun", {"val": "%+d" % int(b["gunnery"])}))
			if int(b.get("evasion", 0)) != 0:
				stats_lines.append(_t("pedia.stat.eva", {"val": "%+d" % int(b["evasion"])}))
			if int(b.get("systems", 0)) != 0:
				stats_lines.append(_t("pedia.stat.sys", {"val": "%+d" % int(b["systems"])}))
			out.append({
				"id": hid,
				"category": "interceptors",
				"sub_category": "hull",
				"name": str(hull.get("name", hid)),
				"description": str(hull.get("description", "")),
				"unlocked": is_unlocked,
				"status_key": "pedia.status.unlocked" if is_unlocked else "pedia.status.locked",
				"stats": stats_lines,
				"cost": {},
				"hull_id": hid,
			})
	# 2. All 4 Escalating UFO Classes from data/interceptors.json
	if _data != null and _data.has_method("get_all_ufo_classes"):
		for ufo_cls: Dictionary in _data.call("get_all_ufo_classes"):
			var uid: String = str(ufo_cls.get("id", ""))
			var day: float = (state.game_hours / 24.0) if state != null else 0.0
			var won: int = int(state.run_stats.get("missions_won", 0)) if state != null else 0
			var seen: bool = (day >= float(ufo_cls.get("unlock_day", 0)) or won >= int(ufo_cls.get("unlock_missions_won", 0)))
			var u_stats: Array[String] = [
				_t("pedia.stat.diff", {"val": int(ufo_cls.get("interception_difficulty", 24))}),
				_t("pedia.stat.dmg", {"val": int(ufo_cls.get("fail_damage", 2))}),
				_t("pedia.stat.grid", {"w": int(ufo_cls.get("grid_size", 5)), "h": int(ufo_cls.get("grid_size", 5))}),
				_t("pedia.stat.exh", {"val": int(ufo_cls.get("destroy_exhaustion", 10))}),
			]
			var ptags: Array = ufo_cls.get("prominent_tags", []) as Array
			if not ptags.is_empty():
				var loc_ptags: Array[String] = []
				for pt: Variant in ptags:
					loc_ptags.append(_t("term.pilot_tag." + str(pt), {}, "pilot_tag"))
				u_stats.append(_t("pedia.stat.weak", {"tags": ", ".join(loc_ptags)}))
			out.append({
				"id": uid,
				"category": "interceptors",
				"sub_category": "ufo_class",
				"name": str(ufo_cls.get("name", uid)),
				"description": str(ufo_cls.get("description", "")),
				"unlocked": seen,
				"status_key": "pedia.status.unlocked" if seen else "pedia.status.locked",
				"stats": u_stats,
				"cost": {},
				"ufo_class_id": uid,
			})
	# 3. Fighter upgrade pods & special craft blueprints
	if _data != null:
		var m_map: Dictionary = _data.get("manufacturables_by_id") as Dictionary
		var unlocked_ids: Array[String] = _collect_unlocked_manuf_ids(state)
		for raw_mid: Variant in m_map:
			var m_def: Dictionary = m_map[raw_mid] as Dictionary
			var cat: String = str(m_def.get("category", ""))
			if cat != "fighter_upgrade" and cat != "craft":
				continue
			var mid: String = str(m_def.get("id", ""))
			var is_unlocked: bool = unlocked_ids.has(mid)
			var stats: Dictionary = m_def.get("stats", {}) as Dictionary
			var stat_lines: Array[String] = []
			if stats.has("attack_bonus"):
				stat_lines.append(_t("pedia.stat.atk_pct", {"val": int(stats["attack_bonus"])}))
			if stats.has("evasion_bonus"):
				stat_lines.append(_t("pedia.stat.eva_pct", {"val": int(stats["evasion_bonus"])}))
			if int(stats.get("interception_gunnery_bonus", 0)) > 0:
				stat_lines.append(_t("base.gear_stat.gunnery", {"val": int(stats["interception_gunnery_bonus"])}))
			if int(stats.get("interception_systems_bonus", 0)) > 0:
				stat_lines.append(_t("base.gear_stat.systems", {"val": int(stats["interception_systems_bonus"])}))
			if int(stats.get("interception_crash_bonus", 0)) > 0:
				stat_lines.append(_t("base.gear_stat.crash", {"val": int(stats["interception_crash_bonus"])}))
			if int(stats.get("interception_exhaustion_bonus", 0)) > 0:
				stat_lines.append(_t("base.gear_stat.exhaustion", {"val": int(stats["interception_exhaustion_bonus"])}))
			if stats.has("max_hp_bonus"):
				stat_lines.append(_t("base.gear_stat.max_hp", {"val": int(stats["max_hp_bonus"])}))
			out.append({
				"id": mid,
				"category": "interceptors",
				"sub_category": cat,
				"name": str(m_def.get("name", mid)),
				"description": str(m_def.get("description", "")),
				"unlocked": is_unlocked,
				"status_key": "pedia.status.unlocked" if is_unlocked else "pedia.status.locked",
				"stats": stat_lines,
				"work_hours": int(m_def.get("work_hours", 12)),
				"cost": (m_def.get("cost", {}) as Dictionary).duplicate(true),
				"raw": m_def,
			})
	return out


func _build_skill_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _data == null:
		return out
	var s_map: Dictionary = _data.get("skills_by_id") as Dictionary
	for raw_sid: Variant in s_map:
		var sk: Dictionary = s_map[raw_sid] as Dictionary
		var sid: String = str(sk.get("id", raw_sid))
		var tier: String = str(sk.get("skill_tier", "basic"))
		var role_aff: String = str(sk.get("role_affinity", "assault"))
		var cd: int = int(sk.get("cooldown", 0))
		var role_def: Dictionary = _data.call("get_role", role_aff) as Dictionary if _data.has_method("get_role") else {}
		var role_label: String = _data_str("role", role_aff, "name", str(role_def.get("name", role_aff)))
		var stats: Array[String] = [
			role_label,
			_t("skill.tier." + tier),
		]
		if int(sk.get("skill_bonus", 0)) > 0:
			stats.append("+%d%%" % int(sk["skill_bonus"]))
		if cd > 0:
			stats.append(_t("pedia.stat.cd", {"val": cd}))
		var ctags: Array = sk.get("counter_tags", []) as Array
		if not ctags.is_empty():
			var loc_ctags: Array[String] = []
			for ct: Variant in ctags:
				loc_ctags.append(_t("term.tag." + str(ct), {}, "action_tag"))
			stats.append(_t("pedia.stat.tags", {"tags": ", ".join(loc_ctags)}))
		out.append({
			"id": sid,
			"category": "skills",
			"sub_category": tier,
			"name": str(sk.get("name", sid)),
			"description": str(sk.get("description", "")),
			"unlocked": true,
			"status_key": "pedia.status.unlocked",
			"stats": stats,
			"cost": {},
			"skill_id": sid,
		})
	if _data.has_method("get_all_pilot_skills"):
		for psk: Dictionary in _data.call("get_all_pilot_skills"):
			var psid: String = str(psk.get("id", ""))
			var ptier: String = str(psk.get("skill_tier", "basic"))
			var pcd: int = int(psk.get("cooldown", 0))
			var p_attr: String = str(psk.get("attribute", ""))
			var pstats: Array[String] = [
				_t("pedia.stat.pilot_badge"),
				_t("geoscape.pilot_attr." + p_attr, {}, "pilot_attr"),
				_t("skill.tier." + ptier),
			]
			if int(psk.get("skill_bonus", 0)) > 0:
				pstats.append("+%d%%" % int(psk["skill_bonus"]))
			if pcd > 0:
				pstats.append(_t("pedia.stat.cd", {"val": pcd}))
			var pctags: Array = psk.get("counter_tags", []) as Array
			if not pctags.is_empty():
				var loc_pctags: Array[String] = []
				for pctg: Variant in pctags:
					loc_pctags.append(_t("term.pilot_tag." + str(pctg), {}, "pilot_tag"))
				pstats.append(_t("pedia.stat.tags", {"tags": ", ".join(loc_pctags)}))
			out.append({
				"id": psid,
				"category": "skills",
				"sub_category": ptier,
				"name": str(psk.get("name", psid)),
				"description": str(psk.get("description", "")),
				"unlocked": true,
				"status_key": "pedia.status.unlocked",
				"stats": pstats,
				"cost": {},
				"pilot_skill_id": psid,
			})
	return out


func _collect_unlocked_manuf_ids(state: RunState) -> Array[String]:
	var ids: Array[String] = []
	if _data == null:
		return ids
	var m_map: Dictionary = _data.get("manufacturables_by_id") as Dictionary
	for raw_mid: Variant in m_map:
		var m_def: Dictionary = m_map[raw_mid] as Dictionary
		if bool(m_def.get("starter_unlocked", false)):
			ids.append(str(m_def.get("id", "")))
	if state != null:
		for tid: String in state.researched_tech_ids:
			var tech: Dictionary = _data.call("get_technology", tid) as Dictionary
			var unlocks: Dictionary = tech.get("unlocks", {}) as Dictionary
			for raw_mid: Variant in unlocks.get("manufacturables", []):
				var mid: String = str(raw_mid)
				if not ids.has(mid):
					ids.append(mid)
	return ids


func _to_str_array(raw: Variant) -> Array[String]:
	var out: Array[String] = []
	if typeof(raw) == TYPE_ARRAY:
		for item: Variant in raw:
			out.append(str(item))
	return out


func _t(key: String, params: Dictionary = {}, context: String = "") -> String:
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		var loc: Node = (ml as SceneTree).root.get_node_or_null("Loc")
		if loc != null and loc.has_method("t"):
			return str(loc.call("t", key, params, context))
	return key


func _data_str(category: String, id: String, field: String, fallback: String = "") -> String:
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		var loc: Node = (ml as SceneTree).root.get_node_or_null("Loc")
		if loc != null and loc.has_method("data_str"):
			return str(loc.call("data_str", category, id, field, fallback))
	return fallback
